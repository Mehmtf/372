from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError, IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.dependencies import require_role
from app.routers.isletme import _like_deseni
from app.schemas.admin_hesap import (
    AktiflikRequest, HesapListesiResponse, HesapOlusturRequest, HesapResponse, Rol,
)
from app.schemas.katalog import INT4_MAX
from app.utils.auth import hash_password
from app.utils.is_kurali import is_kurali_hatasi

# Admin hesap yönetimi (rapor 5.3): müşteri, kurye ve admin listeleme; kurye/admin hesabı
# açma; aktif/pasif yapma. Router'daki her endpoint yalnız ADMIN rolüne açıktır.
# Tek bağımlılık nesnesi: FastAPI aynı istekte sonucu bir kez hesaplar (oturum sorgusu tekrar çalışmaz)
admin_gerekli = require_role("ADMIN")
AdminOturumu = Annotated[dict, Depends(admin_gerekli)]
router = APIRouter(dependencies=[Depends(admin_gerekli)])

Veritabani = Annotated[AsyncSession, Depends(get_db)]
KullaniciKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]

# Her kullanıcının tam olarak bir alt sınıf satırı vardır (ISA); LEFT JOIN'lerden yalnız
# rolüne uyan dolu gelir. sifre_hash seçilmez.
HESAP_SEC = """
    SELECT k.kullanici_id, k.ad, k.soyad, k.email, k.telefon, k.rol, k.kayit_tarihi, k.aktif_mi,
           m.sadakat_puani, kr.arac_tipi, kr.plaka, kr.calisma_durumu, a.yetki_seviyesi
    FROM kullanici k
    LEFT JOIN musteri m ON m.kullanici_id = k.kullanici_id
    LEFT JOIN kurye kr ON kr.kullanici_id = k.kullanici_id
    LEFT JOIN admin a ON a.kullanici_id = k.kullanici_id
"""


async def _hesap_oku(db: AsyncSession, kullanici_id: int) -> HesapResponse:
    result = await db.execute(text(HESAP_SEC + " WHERE k.kullanici_id = :kullanici_id"),
                              {"kullanici_id": kullanici_id})
    hesap = result.mappings().one_or_none()
    if hesap is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "HESAP_BULUNAMADI"})
    return HesapResponse.model_validate(hesap)


@router.get("/hesaplar", response_model=HesapListesiResponse)
async def hesaplari_listele(
    db: Veritabani,
    rol: Rol | None = None,
    aktif_mi: bool | None = None,
    arama: Annotated[str | None, Query(max_length=100)] = None,
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    offset: Annotated[int, Query(ge=0, le=9_223_372_036_854_775_807)] = 0,
):
    # WHERE yalnız SABİT SQL parçalarından kurulur; kullanıcı değerleri her zaman :parametre
    kosullar = ["TRUE"]
    params: dict = {"satir_siniri": limit + 1, "offset": offset}
    if rol:
        kosullar.append("k.rol = :rol")
        params["rol"] = rol
    if aktif_mi is not None:
        kosullar.append("k.aktif_mi = :aktif_mi")
        params["aktif_mi"] = aktif_mi
    arama = (arama or "").strip()
    if arama:
        # Ad, soyad, "ad soyad" veya e-posta içinde geçen (harf duyarsız)
        kosullar.append("""(
            k.ad || ' ' || k.soyad ILIKE :desen ESCAPE '\\'
            OR k.email ILIKE :desen ESCAPE '\\'
        )""")
        params["desen"] = _like_deseni(arama)

    result = await db.execute(text(
        HESAP_SEC + " WHERE " + " AND ".join(kosullar)
        + " ORDER BY k.kayit_tarihi DESC, k.kullanici_id DESC LIMIT :satir_siniri OFFSET :offset"
    ), params)
    hesaplar = result.mappings().all()
    return {
        "hesaplar": hesaplar[:limit],
        "sonraki_offset": offset + limit if len(hesaplar) > limit else None,
    }


@router.post("/hesaplar", response_model=HesapResponse, status_code=status.HTTP_201_CREATED)
async def hesap_olustur(payload: HesapOlusturRequest, db: Veritabani):
    # kullanici ve alt sınıf satırı aynı transaction içinde eklenir; ertelenmiş ISA
    # tetikleyicisi COMMIT anında rolle alt tablonun uyduğunu denetler.
    try:
        result = await db.execute(text("""
            INSERT INTO kullanici (ad, soyad, email, telefon, sifre_hash, rol)
            VALUES (:ad, :soyad, :email, :telefon, :sifre_hash, :rol)
            RETURNING kullanici_id
        """), {
            "ad": payload.ad,
            "soyad": payload.soyad,
            "email": payload.email.lower(),  # e-posta küçük harf saklanır
            "telefon": payload.telefon,
            "sifre_hash": hash_password(payload.sifre),
            "rol": payload.rol,
        })
        kullanici_id = result.scalar_one()

        if payload.rol == "KURYE":
            # INSERT ... SELECT'te parametre tipi bağlamdan çıkmaz; CAST ile açıkça verilir.
            # Eski kayıtlarda plaka boşluklu/küçük harf olabilir; karşılaştırma normalize edilerek
            # yapılır (kurye.py ile aynı). Satır eklenmezse plaka kullanımdadır.
            result = await db.execute(text("""
                INSERT INTO kurye (kullanici_id, arac_tipi, plaka)
                SELECT CAST(:kullanici_id AS int), CAST(:arac_tipi AS varchar), CAST(:plaka AS varchar)
                WHERE CAST(:plaka AS varchar) IS NULL OR NOT EXISTS (
                    SELECT 1 FROM kurye diger
                    WHERE regexp_replace(UPPER(diger.plaka), '[[:space:]]+', '', 'g') = CAST(:plaka AS varchar)
                )
                RETURNING kullanici_id
            """), {"kullanici_id": kullanici_id, "arac_tipi": payload.arac_tipi, "plaka": payload.plaka})
            if result.scalar_one_or_none() is None:
                raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail={"kod": "PLAKA_KULLANIMDA"})
        else:
            await db.execute(text("""
                INSERT INTO admin (kullanici_id, yetki_seviyesi) VALUES (:kullanici_id, :yetki_seviyesi)
            """), {"kullanici_id": kullanici_id, "yetki_seviyesi": payload.yetki_seviyesi})

        yanit = await _hesap_oku(db, kullanici_id)
        await db.commit()
        return yanit
    except IntegrityError as e:
        await db.rollback()
        mesaj = str(e.orig)
        # Ön kontrol yerine UNIQUE kısıtı yakalanır: aynı anda gelen iki istek de doğru reddedilir
        if "kullanici_email_key" in mesaj:
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail={"kod": "EMAIL_KULLANIMDA"}) from e
        if "kurye_plaka_key" in mesaj:
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail={"kod": "PLAKA_KULLANIMDA"}) from e
        raise
    except Exception:
        await db.rollback()
        raise


@router.patch("/hesaplar/{kullanici_id}/aktiflik", response_model=HesapResponse)
async def hesap_aktiflik(kullanici_id: KullaniciKimligi, payload: AktiflikRequest, admin: AdminOturumu, db: Veritabani):
    try:
        await db.execute(
            text("SELECT admin_hesap_aktiflik(:admin_id, :kullanici_id, :aktif_mi)"),
            {"admin_id": admin["kullanici_id"], "kullanici_id": kullanici_id, "aktif_mi": payload.aktif_mi},
        )
        yanit = await _hesap_oku(db, kullanici_id)
        await db.commit()
        return yanit
    except DBAPIError as e:
        await db.rollback()
        hata = is_kurali_hatasi(e)
        if hata is None:
            raise
        raise hata from e
    except Exception:
        await db.rollback()
        raise

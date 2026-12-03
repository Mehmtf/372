from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.dependencies import require_role
from app.schemas.admin_siparis import (
    AdminSiparisListesiResponse, AdminSiparisResponse, DurumFiltresi, KuryeAtaRequest, MusaitKuryeResponse,
)
from app.schemas.katalog import INT4_MAX
from app.utils.is_kurali import is_kurali_hatasi

# Admin sipariş yönetimi (rapor 5.3): HAZIRLANIYOR -> HAZIR, uygun kurye atama ve izin verilen
# iptal. Bütün kurallar veritabanı işlevlerindedir; burası yalnız çağırır, COMMIT eder ve
# hatayı HTTP'ye çevirir. Router'daki her endpoint yalnız ADMIN rolüne açıktır.
router = APIRouter(dependencies=[Depends(require_role("ADMIN"))])

Veritabani = Annotated[AsyncSession, Depends(get_db)]
SiparisKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]

AKTIF_DURUMLAR = ["HAZIRLANIYOR", "HAZIR", "YOLDA"]

# Liste ve tek satır aynı sütunları döner. Adres siparişin arşivlenmiş adresidir.
SIPARIS_SEC = """
    SELECT s.siparis_id, s.durum, s.olusturma_zamani, s.teslim_zamani,
           s.isletme_id, i.ad AS isletme_adi,
           s.musteri_id, mk.ad || ' ' || mk.soyad AS musteri_adi,
           a.il, a.ilce, s.toplam_tutar,
           o.yontem AS odeme_yontem, o.durum AS odeme_durumu,
           s.kurye_id, kk.ad || ' ' || kk.soyad AS kurye_adi
    FROM siparis s
    JOIN isletme i ON i.isletme_id = s.isletme_id
    JOIN kullanici mk ON mk.kullanici_id = s.musteri_id
    JOIN adres a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
    JOIN odeme o ON o.siparis_id = s.siparis_id
    LEFT JOIN kullanici kk ON kk.kullanici_id = s.kurye_id
"""

# Aktif kuyrukta en eski sipariş önce gelir (önce gelen önce hazırlanır); geçmişte en yeni önce.
# Sıralama sabit metinlerden seçilir; kullanıcı girdisi SQL'e eklenmez.
SIRALAMA = {
    True: "ORDER BY s.olusturma_zamani ASC, s.siparis_id ASC",
    False: "ORDER BY s.olusturma_zamani DESC, s.siparis_id DESC",
}


@router.get("/siparisler", response_model=AdminSiparisListesiResponse)
async def siparisleri_listele(
    db: Veritabani,
    durum: DurumFiltresi = "AKTIF",
    limit: Annotated[int, Query(ge=1, le=100)] = 20,
    offset: Annotated[int, Query(ge=0, le=9_223_372_036_854_775_807)] = 0,
):
    aktif = durum == "AKTIF"
    result = await db.execute(
        text(SIPARIS_SEC + " WHERE s.durum = ANY(:durumlar) " + SIRALAMA[aktif]
             + " LIMIT :satir_siniri OFFSET :offset"),
        {"durumlar": AKTIF_DURUMLAR if aktif else [durum], "satir_siniri": limit + 1, "offset": offset},
    )
    siparisler = result.mappings().all()
    return {
        "siparisler": siparisler[:limit],
        "sonraki_offset": offset + limit if len(siparisler) > limit else None,
    }


@router.get("/musait-kuryeler", response_model=list[MusaitKuryeResponse])
async def musait_kuryeler(db: Veritabani):
    # Atama formu için öneri listesi. Seçilen kurye atama anında veritabanında yeniden doğrulanır.
    result = await db.execute(text("""
        SELECT k.kullanici_id, k.ad, k.soyad, kr.arac_tipi
        FROM kurye kr
        JOIN kullanici k ON k.kullanici_id = kr.kullanici_id
        WHERE k.rol = 'KURYE' AND k.aktif_mi AND kr.calisma_durumu = 'MUSAIT'
          AND NOT EXISTS (
              SELECT 1 FROM siparis s
              WHERE s.kurye_id = kr.kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')
          )
        ORDER BY k.ad, k.soyad, k.kullanici_id
    """))
    return result.mappings().all()


async def _islem_yap(db: AsyncSession, sql: str, params: dict) -> AdminSiparisResponse:
    try:
        await db.execute(text(sql), params)
        # Yanıt, işlemle aynı transaction içinde okunur: COMMIT edilen hâli gösterir.
        result = await db.execute(text(SIPARIS_SEC + " WHERE s.siparis_id = :siparis_id"),
                                  {"siparis_id": params["siparis_id"]})
        siparis = result.mappings().one_or_none()
        if siparis is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "SIPARIS_BULUNAMADI"})
        yanit = AdminSiparisResponse.model_validate(siparis)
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


@router.post("/siparisler/{siparis_id}/hazir", response_model=AdminSiparisResponse)
async def siparisi_hazirla(siparis_id: SiparisKimligi, db: Veritabani):
    return await _islem_yap(db, "SELECT admin_siparis_hazirla(:siparis_id)", {"siparis_id": siparis_id})


@router.post("/siparisler/{siparis_id}/kurye", response_model=AdminSiparisResponse)
async def kurye_ata(siparis_id: SiparisKimligi, payload: KuryeAtaRequest, db: Veritabani):
    return await _islem_yap(
        db, "SELECT admin_kurye_ata(:siparis_id, :kurye_id)",
        {"siparis_id": siparis_id, "kurye_id": payload.kurye_id},
    )


@router.post("/siparisler/{siparis_id}/iptal", response_model=AdminSiparisResponse)
async def siparisi_iptal_et(siparis_id: SiparisKimligi, db: Veritabani):
    return await _islem_yap(db, "SELECT admin_siparis_iptal(:siparis_id)", {"siparis_id": siparis_id})

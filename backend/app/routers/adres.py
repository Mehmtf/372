from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, status
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import require_role
from app.schemas.adres import AdresRequest, AdresResponse
from app.schemas.katalog import INT4_MAX

# Müşteri: Adreslerim (rapor 5.2, 3.5). Bütün sorgular musteri_id = oturum sahibi
# ile filtrelenir; başka müşterinin adresi "yok" (404) gibi davranır, varlığı bile sızmaz.
router = APIRouter()
# adres_id INTEGER: sınır dışı değer veritabanına gitmeden 422 olur (yoksa asyncpg taşma hatası, 500).
AdresKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]

ICERIK_ALANLARI = ("baslik", "il", "ilce", "mahalle", "acik_adres")

ADRES_EKLE_SQL = text("""
    INSERT INTO adres (musteri_id, baslik, il, ilce, mahalle, acik_adres)
    VALUES (:musteri_id, :baslik, :il, :ilce, :mahalle, :acik_adres)
    RETURNING adres_id, baslik, il, ilce, mahalle, acik_adres, FALSE AS kullanildi_mi
""")


def _bulunamadi() -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Address not found")


@router.get("", response_model=list[AdresResponse])
async def adreslerim(
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    # Pasife alınmış adresler listede görünmez; geçmiş siparişler onları kullanmaya devam eder.
    # kullanildi_mi: arayüz, düzenlemenin yeni kayıt açacağını önceden söyleyebilsin diye.
    result = await db.execute(
        text("""
            SELECT a.adres_id, a.baslik, a.il, a.ilce, a.mahalle, a.acik_adres,
                   EXISTS (SELECT 1 FROM siparis s WHERE s.adres_id = a.adres_id) AS kullanildi_mi
            FROM adres a
            WHERE a.musteri_id = :musteri_id AND a.aktif_mi
            ORDER BY a.adres_id
        """),
        {"musteri_id": kullanici["kullanici_id"]},
    )
    return result.mappings().all()


@router.post("", response_model=AdresResponse, status_code=status.HTTP_201_CREATED)
async def adres_ekle(
    payload: AdresRequest,
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    # musteri_id istekten değil token'dan gelir: kimse başkası adına adres ekleyemez
    result = await db.execute(ADRES_EKLE_SQL, {"musteri_id": kullanici["kullanici_id"], **payload.model_dump()})
    adres = result.mappings().one()
    await db.commit()
    return adres


@router.put("/{adres_id}", response_model=AdresResponse)
async def adres_duzenle(
    adres_id: AdresKimligi,
    payload: AdresRequest,
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    """Kullanılmamış adres yerinde güncellenir. Siparişte kullanılmış adresin içeriği
    değişmez (rapor 3.5): yeni kayıt açılır, eskisi pasife alınır. O durumda yanıttaki
    adres_id yeni kaydınkidir.
    """
    params = {"adres_id": adres_id, "musteri_id": kullanici["kullanici_id"]}

    # 1) Satır kilitlenir (FOR UPDATE). Neden: siparis tablosuna bu adresle kayıt eklenirken
    #    FK kontrolü adres satırına FOR KEY SHARE kilidi koyar ve bu kilit FOR UPDATE ile
    #    çakışır. Yani aynı anda verilmekte olan bir sipariş varsa burada onun bitmesini
    #    bekleriz; biz kilidi tutarken de yeni sipariş bu adrese bağlanamaz. Böylece
    #    kontrol (2) ile güncelleme (3) arasında adres "kullanılmış" hale gelemez.
    result = await db.execute(
        text("""
            SELECT adres_id, baslik, il, ilce, mahalle, acik_adres
            FROM adres
            WHERE adres_id = :adres_id AND musteri_id = :musteri_id AND aktif_mi
            FOR UPDATE
        """),
        params,
    )
    mevcut = result.mappings().first()
    if not mevcut:
        raise _bulunamadi()

    # 2) Kontrol kilitten SONRA yapılır: READ COMMITTED'da her sorgu kendi başladığı ana
    #    kadar COMMIT edilmiş veriyi görür, yani beklediğimiz sipariş artık görünür.
    result = await db.execute(
        text("SELECT EXISTS (SELECT 1 FROM siparis WHERE adres_id = :adres_id)"), params
    )
    kullanildi = result.scalar_one()

    yeni = payload.model_dump()
    if all(mevcut[alan] == yeni[alan] for alan in ICERIK_ALANLARI):
        # Hiçbir alan değişmediyse gereksiz yeni kayıt açılmaz; kilit bırakılır
        await db.rollback()
        return {**mevcut, "kullanildi_mi": kullanildi}

    # 3) Güncelleme
    if not kullanildi:
        result = await db.execute(
            text("""
                UPDATE adres
                SET baslik = :baslik, il = :il, ilce = :ilce,
                    mahalle = :mahalle, acik_adres = :acik_adres
                WHERE adres_id = :adres_id AND musteri_id = :musteri_id
                RETURNING adres_id, baslik, il, ilce, mahalle, acik_adres, FALSE AS kullanildi_mi
            """),
            {**params, **yeni},
        )
    else:
        # Eski kayıt yeni sipariş seçiminden çıkar; geçmiş siparişler onu göstermeye devam eder.
        # İkisi aynı transaction'da: biri olup diğeri olmazsa adres kaybolur veya çiftlenir.
        await db.execute(
            text("UPDATE adres SET aktif_mi = FALSE WHERE adres_id = :adres_id AND musteri_id = :musteri_id"),
            params,
        )
        result = await db.execute(ADRES_EKLE_SQL, {"musteri_id": kullanici["kullanici_id"], **yeni})

    adres = result.mappings().one()
    await db.commit()
    return adres


@router.patch("/{adres_id}/pasif", status_code=status.HTTP_204_NO_CONTENT)
async def adres_pasife_al(
    adres_id: AdresKimligi,
    kullanici: dict = Depends(require_role("MUSTERI")),
    db: AsyncSession = Depends(get_db),
):
    # Fiziksel silme yok (AGENTS.md); adres yeni siparişlerde seçilemez hale gelir.
    # Siparişte kullanılmış olsa da pasife alınabilir: sipariş FK'si satıra bağlı kalır.
    result = await db.execute(
        text("""
            UPDATE adres SET aktif_mi = FALSE
            WHERE adres_id = :adres_id AND musteri_id = :musteri_id AND aktif_mi
            RETURNING adres_id
        """),
        {"adres_id": adres_id, "musteri_id": kullanici["kullanici_id"]},
    )
    if not result.first():
        raise _bulunamadi()
    await db.commit()

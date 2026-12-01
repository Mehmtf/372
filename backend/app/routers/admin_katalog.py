from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import require_role
from app.schemas.katalog import (
    INT4_MAX, AktiflikRequest, IsletmeRequest, IsletmeResponse, KategoriRequest, KategoriResponse,
    StokRequest, UrunEkleRequest, UrunGuncelleRequest, UrunResponse,
)

# Admin katalog (rapor 5.3): işletme, kategori ve ürün yönetimi.
# Router'daki her endpoint yalnız ADMIN rolüne açıktır (token yoksa 401, rol uymuyorsa 403).
router = APIRouter(dependencies=[Depends(require_role("ADMIN"))])

KimlikYolu = Annotated[int, Path(ge=1, le=INT4_MAX)]

# Kuralları veritabanı uygular (UNIQUE, FK, CHECK); Python önceden "var mı?" diye bakmaz.
# Önceden bakmak yarışa açıktır: iki istek aynı anda kontrolü geçip ikisi de ekleyebilirdi.
# Veritabanının reddi, kısıt adına göre anlamlı bir HTTP hatasına çevrilir.
KISIT_HATALARI = {
    "kategori_ad_key": (status.HTTP_409_CONFLICT, "Category already exists"),
    "uq_kategori_ad_kucuk": (status.HTTP_409_CONFLICT, "Category already exists"),
    "fk_urun_isletme": (status.HTTP_422_UNPROCESSABLE_ENTITY, "Business not found"),
    "fk_urun_kategori": (status.HTTP_422_UNPROCESSABLE_ENTITY, "Category not found"),
    "ck_urun_stok": (status.HTTP_409_CONFLICT, "Stock cannot be negative"),
}


def _bulunamadi(detail: str) -> HTTPException:
    return HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail=detail)


async def _degistir(db: AsyncSession, sql, params: dict) -> int | None:
    """Tek bir INSERT/UPDATE ... RETURNING <kimlik> komutunu çalıştırıp COMMIT eder.

    Etkilenen satır yoksa None döner (çağıran 404 verir). Kısıt ihlali KISIT_HATALARI'ndaysa
    anlamlı HTTP hatasına çevrilir, değilse olduğu gibi yükselir (500: beklenmeyen durum).
    """
    try:
        result = await db.execute(sql, params)
        kimlik = result.scalar_one_or_none()
        await db.commit()
    except IntegrityError as e:
        await db.rollback()
        mesaj = str(e.orig)
        for kisit, (kod, detay) in KISIT_HATALARI.items():
            if kisit in mesaj:
                raise HTTPException(status_code=kod, detail=detay) from e
        raise
    return kimlik


# =====================================================================  İşletme

# Liste ve tek kayıt aynı sütunları döner. urun_sayisi ilişkili (correlated) alt sorguyla,
# her işletme satırı için o işletmenin ürünleri sayılarak bulunur.
ISLETME_SEC = """
    SELECT i.isletme_id, i.ad, i.tur, i.telefon, i.il, i.ilce, i.min_sepet_tutari, i.aktif_mi,
           (SELECT COUNT(*) FROM urun u WHERE u.isletme_id = i.isletme_id) AS urun_sayisi
    FROM isletme i
"""
ISLETME_LISTE_SQL = text(ISLETME_SEC + " ORDER BY i.isletme_id")
ISLETME_GETIR_SQL = text(ISLETME_SEC + " WHERE i.isletme_id = :isletme_id")


async def _isletme_getir(db: AsyncSession, isletme_id: int):
    result = await db.execute(ISLETME_GETIR_SQL, {"isletme_id": isletme_id})
    return result.mappings().one()


@router.get("/isletmeler", response_model=list[IsletmeResponse])
async def isletmeler(db: AsyncSession = Depends(get_db)):
    # Admin pasif işletmeleri de görür (tekrar aktif yapabilmek için)
    result = await db.execute(ISLETME_LISTE_SQL)
    return result.mappings().all()


@router.post("/isletmeler", response_model=IsletmeResponse, status_code=status.HTTP_201_CREATED)
async def isletme_ekle(payload: IsletmeRequest, db: AsyncSession = Depends(get_db)):
    isletme_id = await _degistir(
        db,
        text("""
            INSERT INTO isletme (ad, tur, telefon, il, ilce, min_sepet_tutari)
            VALUES (:ad, :tur, :telefon, :il, :ilce, :min_sepet_tutari)
            RETURNING isletme_id
        """),
        payload.model_dump(),
    )
    return await _isletme_getir(db, isletme_id)


@router.put("/isletmeler/{isletme_id}", response_model=IsletmeResponse)
async def isletme_duzenle(isletme_id: KimlikYolu, payload: IsletmeRequest, db: AsyncSession = Depends(get_db)):
    # Geçmiş siparişler işletmeye kimliğiyle bağlıdır; ad/telefon/konum değişikliği onları bozmaz.
    isletme_id = await _degistir(
        db,
        text("""
            UPDATE isletme
            SET ad = :ad, tur = :tur, telefon = :telefon, il = :il, ilce = :ilce,
                min_sepet_tutari = :min_sepet_tutari
            WHERE isletme_id = :isletme_id
            RETURNING isletme_id
        """),
        {"isletme_id": isletme_id, **payload.model_dump()},
    )
    if isletme_id is None:
        raise _bulunamadi("Business not found")
    return await _isletme_getir(db, isletme_id)


@router.patch("/isletmeler/{isletme_id}/aktif", response_model=IsletmeResponse)
async def isletme_aktiflik(isletme_id: KimlikYolu, payload: AktiflikRequest, db: AsyncSession = Depends(get_db)):
    # Pasif işletme müşteriye listelenmez ve yeni sipariş alamaz; ürünleri ayrıca pasife
    # alınmaz (işletme tekrar açılınca ürünler eski haliyle döner). Süren siparişler etkilenmez.
    isletme_id = await _degistir(
        db,
        text("UPDATE isletme SET aktif_mi = :aktif_mi WHERE isletme_id = :isletme_id RETURNING isletme_id"),
        {"isletme_id": isletme_id, "aktif_mi": payload.aktif_mi},
    )
    if isletme_id is None:
        raise _bulunamadi("Business not found")
    return await _isletme_getir(db, isletme_id)


# =====================================================================  Kategori
# Kategori tablosunda aktif_mi yok (rapor 3.6): kategori eklenir ve yeniden adlandırılır.
# Ad harf büyüklüğünden bağımsız tekildir (uq_kategori_ad_kucuk, migration 002).

# GROUP BY k.kategori_id yeterli: PK'ye göre gruplanınca k.ad da gruba bağımlıdır
# (fonksiyonel bağımlılık), SELECT'te ayrıca gruplamadan kullanılabilir.
KATEGORI_SEC = """
    SELECT k.kategori_id, k.ad, COUNT(u.urun_id) AS urun_sayisi
    FROM kategori k
    LEFT JOIN urun u ON u.kategori_id = k.kategori_id
"""
KATEGORI_LISTE_SQL = text(KATEGORI_SEC + " GROUP BY k.kategori_id ORDER BY k.ad")
KATEGORI_GETIR_SQL = text(KATEGORI_SEC + " WHERE k.kategori_id = :kategori_id GROUP BY k.kategori_id")


async def _kategori_getir(db: AsyncSession, kategori_id: int):
    result = await db.execute(KATEGORI_GETIR_SQL, {"kategori_id": kategori_id})
    return result.mappings().one()


@router.get("/kategoriler", response_model=list[KategoriResponse])
async def kategoriler(db: AsyncSession = Depends(get_db)):
    result = await db.execute(KATEGORI_LISTE_SQL)
    return result.mappings().all()


@router.post("/kategoriler", response_model=KategoriResponse, status_code=status.HTTP_201_CREATED)
async def kategori_ekle(payload: KategoriRequest, db: AsyncSession = Depends(get_db)):
    kategori_id = await _degistir(
        db,
        text("INSERT INTO kategori (ad) VALUES (:ad) RETURNING kategori_id"),
        payload.model_dump(),
    )
    return await _kategori_getir(db, kategori_id)


@router.put("/kategoriler/{kategori_id}", response_model=KategoriResponse)
async def kategori_duzenle(kategori_id: KimlikYolu, payload: KategoriRequest, db: AsyncSession = Depends(get_db)):
    # Ürünler kategoriye kimliğiyle bağlı; yeniden adlandırma bütün ürünlerine yansır
    kategori_id = await _degistir(
        db,
        text("UPDATE kategori SET ad = :ad WHERE kategori_id = :kategori_id RETURNING kategori_id"),
        {"kategori_id": kategori_id, **payload.model_dump()},
    )
    if kategori_id is None:
        raise _bulunamadi("Category not found")
    return await _kategori_getir(db, kategori_id)


# =====================================================================  Ürün

URUN_SEC = """
    SELECT u.urun_id, u.isletme_id, u.kategori_id, k.ad AS kategori_adi,
           u.ad, u.fiyat, u.stok, u.aktif_mi
    FROM urun u
    JOIN kategori k ON k.kategori_id = u.kategori_id
"""
# idx_urun_isletme_aktif (isletme_id, aktif_mi) indeksinin ilk sütunu bu filtreye uyar
URUN_LISTE_SQL = text(URUN_SEC + " WHERE u.isletme_id = :isletme_id ORDER BY k.ad, u.ad")
URUN_GETIR_SQL = text(URUN_SEC + " WHERE u.urun_id = :urun_id")


async def _urun_getir(db: AsyncSession, urun_id: int):
    result = await db.execute(URUN_GETIR_SQL, {"urun_id": urun_id})
    return result.mappings().one()


@router.get("/urunler", response_model=list[UrunResponse])
async def urunler(
    isletme_id: Annotated[int, Query(ge=1, le=INT4_MAX)],
    db: AsyncSession = Depends(get_db),
):
    # Ürünler hep bir işletme içinde listelenir (final verisinde tüm ürünleri tek seferde
    # döndürmek gereksiz büyük olur). Olmayan işletme boş liste değil 404 döner.
    result = await db.execute(
        text("SELECT EXISTS (SELECT 1 FROM isletme WHERE isletme_id = :isletme_id)"),
        {"isletme_id": isletme_id},
    )
    if not result.scalar_one():
        raise _bulunamadi("Business not found")

    result = await db.execute(URUN_LISTE_SQL, {"isletme_id": isletme_id})
    return result.mappings().all()


@router.post("/urunler", response_model=UrunResponse, status_code=status.HTTP_201_CREATED)
async def urun_ekle(payload: UrunEkleRequest, db: AsyncSession = Depends(get_db)):
    # Olmayan işletme/kategori FK ile reddedilir (fk_urun_isletme / fk_urun_kategori -> 422)
    urun_id = await _degistir(
        db,
        text("""
            INSERT INTO urun (isletme_id, kategori_id, ad, fiyat, stok)
            VALUES (:isletme_id, :kategori_id, :ad, :fiyat, :stok)
            RETURNING urun_id
        """),
        payload.model_dump(),
    )
    return await _urun_getir(db, urun_id)


@router.put("/urunler/{urun_id}", response_model=UrunResponse)
async def urun_duzenle(urun_id: KimlikYolu, payload: UrunGuncelleRequest, db: AsyncSession = Depends(get_db)):
    # Fiyat değişikliği geçmiş siparişleri etkilemez: siparis_kalemi.birim_fiyat sipariş
    # anındaki fiyatı saklar (rapor 3.8). isletme_id burada hiç yazılmaz.
    urun_id = await _degistir(
        db,
        text("""
            UPDATE urun SET kategori_id = :kategori_id, ad = :ad, fiyat = :fiyat
            WHERE urun_id = :urun_id
            RETURNING urun_id
        """),
        {"urun_id": urun_id, **payload.model_dump()},
    )
    if urun_id is None:
        raise _bulunamadi("Product not found")
    return await _urun_getir(db, urun_id)


@router.patch("/urunler/{urun_id}/stok", response_model=UrunResponse)
async def urun_stok(urun_id: KimlikYolu, payload: StokRequest, db: AsyncSession = Depends(get_db)):
    # Okuma ve yazma tek komutta: "stok = stok + :fark" satırı UPDATE anındaki güncel değerle
    # hesaplar ve satırı kilitler. Aynı anda stoğu düşüren bir sipariş varsa biri diğerini
    # bekler, ikisinin etkisi de korunur. Sonuç negatif olursa ck_urun_stok reddeder (409).
    urun_id = await _degistir(
        db,
        text("UPDATE urun SET stok = stok + :fark WHERE urun_id = :urun_id RETURNING urun_id"),
        {"urun_id": urun_id, "fark": payload.fark},
    )
    if urun_id is None:
        raise _bulunamadi("Product not found")
    return await _urun_getir(db, urun_id)


@router.patch("/urunler/{urun_id}/aktif", response_model=UrunResponse)
async def urun_aktiflik(urun_id: KimlikYolu, payload: AktiflikRequest, db: AsyncSession = Depends(get_db)):
    # Pasif ürün müşteriye listelenmez ve sepete eklenemez; geçmiş sipariş kalemleri korunur
    urun_id = await _degistir(
        db,
        text("UPDATE urun SET aktif_mi = :aktif_mi WHERE urun_id = :urun_id RETURNING urun_id"),
        {"urun_id": urun_id, "aktif_mi": payload.aktif_mi},
    )
    if urun_id is None:
        raise _bulunamadi("Product not found")
    return await _urun_getir(db, urun_id)

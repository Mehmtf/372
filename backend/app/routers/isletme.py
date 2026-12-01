from typing import Annotated, Literal
from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import require_role
from app.schemas.isletme import IsletmeDetay, IsletmeKarti
from app.schemas.katalog import INT4_MAX
from app.utils.konum import il_gecerli_mi, il_ilce_gecerli_mi

# Müşteri: İşletmeler ve ürünler (rapor 5.2). Yalnız aktif işletmeler ve aktif ürünleri görünür;
# pasif kayıtlar müşteri için "yok"tur (404). Puan saklanmaz, v_isletme_puan view'ından gelir.
router = APIRouter(dependencies=[Depends(require_role("MUSTERI"))])

# Liste ve detay aynı sütunları kullanır. v_isletme_puan her işletme için bir satır döner
# (yorumu olmayan işletmede ortalama_puan NULL, yorum_sayisi 0), bu yüzden düz JOIN yeterli.
ISLETME_SEC = """
    SELECT i.isletme_id, i.ad, i.tur, i.il, i.ilce, i.min_sepet_tutari,
           p.ortalama_puan, p.yorum_sayisi
    FROM isletme i
    JOIN v_isletme_puan p ON p.isletme_id = i.isletme_id
"""


def _like_deseni(metin: str) -> str:
    """Kullanıcının yazdığı metni "içinde geçer" desenine çevirir.

    LIKE'ta % (herhangi bir dizi) ve _ (tek karakter) jokerdir; aranan metindeki % ve _
    kaçışlanmazsa "%" araması her şeyi bulur. Kaçış karakteri \\ (SQL'de ESCAPE '\\').
    """
    kacisli = metin.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{kacisli}%"


@router.get("", response_model=list[IsletmeKarti])
async def isletmeler(
    il: Annotated[str | None, Query(max_length=40)] = None,
    ilce: Annotated[str | None, Query(max_length=40)] = None,
    tur: Annotated[Literal["RESTORAN", "MARKET"] | None, Query()] = None,
    arama: Annotated[str | None, Query(max_length=100)] = None,
    db: AsyncSession = Depends(get_db),
):
    il = (il or "").strip() or None
    ilce = (ilce or "").strip() or None
    arama = (arama or "").strip() or None

    # İl/ilçe adresle aynı listeden gelir; listede olmayan değerle "sonuç yok" yerine 422 döner
    if ilce and not il:
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="ilce requires il")
    if (il and not il_gecerli_mi(il)) or (ilce and not il_ilce_gecerli_mi(il, ilce)):
        raise HTTPException(status_code=status.HTTP_422_UNPROCESSABLE_ENTITY, detail="Invalid il/ilce")

    # WHERE yalnız SABİT SQL parçalarından kurulur; kullanıcı değerleri her zaman :parametre
    # olarak gider (SQL injection olmaz). Neden "(:il IS NULL OR i.il = :il)" değil: asyncpg
    # sorguları prepared statement olarak çalıştırır ve PostgreSQL birkaç çalıştırmadan sonra
    # tek bir genel plan seçebilir; o plan, filtre verilmiş olsa bile idx_isletme_il_ilce_tur
    # indeksini kullanamayabilir. Her filtre bileşimine kendi sorgusu, kendi planı.
    kosullar = ["i.aktif_mi"]
    params: dict = {}
    if il:
        kosullar.append("i.il = :il")
        params["il"] = il
    if ilce:
        kosullar.append("i.ilce = :ilce")
        params["ilce"] = ilce
    if tur:
        kosullar.append("i.tur = :tur")
        params["tur"] = tur
    if arama:
        # İşletme adında ya da işletmenin AKTİF bir ürününün adında geçiyorsa (rapor 1.2:
        # işletme ve ürün arama). ILIKE: büyük/küçük harf duyarsız LIKE.
        kosullar.append("""(
            i.ad ILIKE :desen ESCAPE '\\'
            OR EXISTS (SELECT 1 FROM urun u
                       WHERE u.isletme_id = i.isletme_id AND u.aktif_mi
                         AND u.ad ILIKE :desen ESCAPE '\\')
        )""")
        params["desen"] = _like_deseni(arama)

    # Puanı yüksek olan önce; puansızlar (NULL) en sonda, kendi aralarında ada göre
    sql = ISLETME_SEC + " WHERE " + " AND ".join(kosullar) + " ORDER BY p.ortalama_puan DESC NULLS LAST, i.ad"
    result = await db.execute(text(sql), params)
    return result.mappings().all()


@router.get("/{isletme_id}", response_model=IsletmeDetay)
async def isletme_detay(
    isletme_id: Annotated[int, Path(ge=1, le=INT4_MAX)],
    db: AsyncSession = Depends(get_db),
):
    result = await db.execute(
        text("""
            SELECT i.isletme_id, i.ad, i.tur, i.telefon, i.il, i.ilce, i.min_sepet_tutari,
                   p.ortalama_puan, p.yorum_sayisi
            FROM isletme i
            JOIN v_isletme_puan p ON p.isletme_id = i.isletme_id
            WHERE i.isletme_id = :isletme_id AND i.aktif_mi
        """),
        {"isletme_id": isletme_id},
    )
    isletme = result.mappings().first()
    if not isletme:
        # Olmayan ve pasif işletme aynı yanıtı alır: pasif işletmenin varlığı müşteriye sızmaz
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Business not found")

    # Yalnız aktif ürünler. Stoğu 0 olan ürün de gösterilir (arayüz "Tükendi" yazar).
    # WHERE (isletme_id, aktif_mi) idx_urun_isletme_aktif indeksine tam uyar.
    result = await db.execute(
        text("""
            SELECT u.urun_id, u.kategori_id, k.ad AS kategori_adi, u.ad, u.fiyat, u.stok
            FROM urun u
            JOIN kategori k ON k.kategori_id = u.kategori_id
            WHERE u.isletme_id = :isletme_id AND u.aktif_mi
            ORDER BY k.ad, u.ad
        """),
        {"isletme_id": isletme_id},
    )
    return {**isletme, "urunler": result.mappings().all()}

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, status
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.dependencies import require_role
from app.schemas.admin_kupon import KuponEkleRequest, KuponGuncelleRequest, KuponResponse
from app.schemas.katalog import INT4_MAX, AktiflikRequest

# Admin kupon yönetimi (rapor 3.6, 5.3): oluşturma, güncelleme, pasife alma. Fiziksel silme yok.
# Kupon kuralları (tarih, kalan hak, alt tutar) siparişte kupon_dogrula ile uygulanır.
router = APIRouter(dependencies=[Depends(require_role("ADMIN"))])

Veritabani = Annotated[AsyncSession, Depends(get_db)]
KuponKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]

# suresi_doldu: kupon_dogrula ile aynı ölçü (Türkiye tarihi; Supabase oturumu UTC).
# kullanim_sayisi: ilişkili (correlated) alt sorgu; iptal edilen siparişin hakkı geri verildiği
# için o siparişler sayılmaz.
KUPON_SEC = """
    SELECT k.kupon_id, k.kod, k.indirim_orani, k.min_tutar, k.son_kullanma_tarihi,
           k.kullanim_limiti, k.aktif_mi,
           k.son_kullanma_tarihi < CAST(now() AT TIME ZONE 'Europe/Istanbul' AS date) AS suresi_doldu,
           (SELECT COUNT(*) FROM siparis s
             WHERE s.kupon_id = k.kupon_id AND s.durum <> 'IPTAL') AS kullanim_sayisi
    FROM kupon k
"""


async def _kupon_oku(db: AsyncSession, kupon_id: int) -> KuponResponse:
    result = await db.execute(text(KUPON_SEC + " WHERE k.kupon_id = :kupon_id"), {"kupon_id": kupon_id})
    kupon = result.mappings().one_or_none()
    if kupon is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "KUPON_BULUNAMADI"})
    return KuponResponse.model_validate(kupon)


async def _degistir_ve_oku(db: AsyncSession, sql: str, params: dict) -> KuponResponse:
    """Tek INSERT/UPDATE ... RETURNING kupon_id çalıştırır, güncel satırı okuyup COMMIT eder."""
    try:
        result = await db.execute(text(sql), params)
        kupon_id = result.scalar_one_or_none()
        if kupon_id is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail={"kod": "KUPON_BULUNAMADI"})
        yanit = await _kupon_oku(db, kupon_id)
        await db.commit()
        return yanit
    except IntegrityError as e:
        await db.rollback()
        # Ön kontrol yerine kısıt yakalanır: aynı kodla gelen eşzamanlı iki istek de doğru reddedilir
        mesaj = str(e.orig)
        if "uq_kupon_kod_buyuk" in mesaj or "kupon_kod_key" in mesaj:
            raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail={"kod": "KUPON_KOD_KULLANIMDA"}) from e
        raise
    except Exception:
        await db.rollback()
        raise


@router.get("/kuponlar", response_model=list[KuponResponse])
async def kuponlar(db: Veritabani):
    # Kupon sayısı azdır; sayfalama yok. Aktifler önce, sonra en son eklenen.
    result = await db.execute(text(KUPON_SEC + " ORDER BY k.aktif_mi DESC, k.kupon_id DESC"))
    return result.mappings().all()


@router.post("/kuponlar", response_model=KuponResponse, status_code=status.HTTP_201_CREATED)
async def kupon_ekle(payload: KuponEkleRequest, db: Veritabani):
    return await _degistir_ve_oku(db, """
        INSERT INTO kupon (kod, indirim_orani, min_tutar, son_kullanma_tarihi, kullanim_limiti)
        VALUES (:kod, :indirim_orani, :min_tutar, :son_kullanma_tarihi, :kullanim_limiti)
        RETURNING kupon_id
    """, payload.model_dump())


@router.put("/kuponlar/{kupon_id}", response_model=KuponResponse)
async def kupon_duzenle(kupon_id: KuponKimligi, payload: KuponGuncelleRequest, db: Veritabani):
    # kullanim_limiti KALAN haktır ve doğrudan yazılır. Eşzamanlı bir sipariş satırı kilitliyse
    # bu UPDATE onun bitmesini bekler; sonuç admin'in girdiği değerdir.
    return await _degistir_ve_oku(db, """
        UPDATE kupon
        SET indirim_orani = :indirim_orani, min_tutar = :min_tutar,
            son_kullanma_tarihi = :son_kullanma_tarihi, kullanim_limiti = :kullanim_limiti
        WHERE kupon_id = :kupon_id
        RETURNING kupon_id
    """, {"kupon_id": kupon_id, **payload.model_dump()})


@router.patch("/kuponlar/{kupon_id}/aktif", response_model=KuponResponse)
async def kupon_aktiflik(kupon_id: KuponKimligi, payload: AktiflikRequest, db: Veritabani):
    return await _degistir_ve_oku(db, """
        UPDATE kupon SET aktif_mi = :aktif_mi WHERE kupon_id = :kupon_id RETURNING kupon_id
    """, {"kupon_id": kupon_id, "aktif_mi": payload.aktif_mi})

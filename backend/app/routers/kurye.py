from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Path, Query, status
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError, IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.sql.elements import TextClause

from app.database import get_db
from app.dependencies import require_role
from app.schemas.katalog import INT4_MAX
from app.schemas.kurye import (
    AktifTeslimatResponse,
    HazirSiparisListesiResponse,
    KuryeDurumRequest,
    KuryeDurumResponse,
    KuryeGecmisResponse,
    KuryeIslemResponse,
)
from app.utils.is_kurali import is_kurali_hatasi
from app.utils.konum import il_gecerli_mi, il_ilce_gecerli_mi

router = APIRouter()
KuryeOturumu = Annotated[dict, Depends(require_role("KURYE"))]
Veritabani = Annotated[AsyncSession, Depends(get_db)]
SiparisKimligi = Annotated[int, Path(ge=1, le=INT4_MAX)]
SayfaLimiti = Annotated[int, Query(ge=1, le=100)]
SayfaBaslangici = Annotated[int, Query(ge=0, le=9_223_372_036_854_775_807)]
BolgeSorgusu = Annotated[str | None, Query(max_length=40)]


async def _kurye_durumunu_oku(db: AsyncSession, kurye_id: int):
    result = await db.execute(text("""
        SELECT kr.arac_tipi, kr.plaka, kr.calisma_durumu,
               EXISTS (
                   SELECT 1 FROM siparis s
                   WHERE s.kurye_id = kr.kullanici_id AND s.durum IN ('HAZIR', 'YOLDA')
               ) AS aktif_teslimat_var
        FROM kurye kr
        JOIN kullanici k ON k.kullanici_id = kr.kullanici_id
        WHERE kr.kullanici_id = :kurye_id AND k.rol = 'KURYE' AND k.aktif_mi
    """), {"kurye_id": kurye_id})
    durum = result.mappings().one_or_none()
    if durum is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail={"kod": "KURYE_HESAP_GECERSIZ"},
            headers={"WWW-Authenticate": "Bearer"},
        )
    return durum


@router.get("/durum", response_model=KuryeDurumResponse)
async def kurye_durumu(kullanici: KuryeOturumu, db: Veritabani):
    return await _kurye_durumunu_oku(db, kullanici["kullanici_id"])


@router.put("/durum", response_model=KuryeDurumResponse)
async def kurye_durumu_guncelle(payload: KuryeDurumRequest, kullanici: KuryeOturumu, db: Veritabani):
    kurye_id = kullanici["kullanici_id"]
    try:
        # Sipariş işlemleri önce siparişi, sonra kuryeyi kilitler. Profil işlemi yalnız
        # kurye satırını kilitler ve beklemiş atamaları ayrı SELECT ile görür.
        await db.execute(text("""
            SELECT kullanici_id FROM kurye WHERE kullanici_id = :kurye_id FOR UPDATE
        """), {"kurye_id": kurye_id})
        onceki = await _kurye_durumunu_oku(db, kurye_id)
        if onceki["aktif_teslimat_var"] and payload.calisma_durumu != "MESGUL":
            raise HTTPException(status_code=409, detail={"kod": "KURYE_AKTIF_TESLIMAT_VAR"})

        result = await db.execute(text("""
            UPDATE kurye kr
            SET arac_tipi = :arac_tipi, plaka = :plaka, calisma_durumu = :calisma_durumu
            WHERE kr.kullanici_id = :kurye_id
              AND NOT EXISTS (
                  SELECT 1 FROM kurye diger
                  WHERE diger.kullanici_id <> kr.kullanici_id
                    AND regexp_replace(UPPER(diger.plaka), '[[:space:]]+', '', 'g') = :plaka
              )
            RETURNING arac_tipi, plaka, calisma_durumu
        """), {"kurye_id": kurye_id, **payload.model_dump()})
        guncel = result.mappings().one_or_none()
        if guncel is None:
            raise HTTPException(status_code=409, detail={"kod": "KURYE_PLAKA_KULLANIMDA"})

        yanit = KuryeDurumResponse(**guncel, aktif_teslimat_var=onceki["aktif_teslimat_var"])
        await db.commit()
        return yanit
    except IntegrityError as hata:
        await db.rollback()
        if getattr(hata.orig, "sqlstate", None) == "23505":
            raise HTTPException(status_code=409, detail={"kod": "KURYE_PLAKA_KULLANIMDA"}) from None
        raise
    except Exception:
        await db.rollback()
        raise


@router.get("/hazir", response_model=HazirSiparisListesiResponse)
async def hazir_siparisler(
    _kullanici: KuryeOturumu,
    db: Veritabani,
    limit: SayfaLimiti = 20,
    offset: SayfaBaslangici = 0,
    il: BolgeSorgusu = None,
    ilce: BolgeSorgusu = None,
):
    il = (il or "").strip()
    ilce = (ilce or "").strip()
    if ilce and not il:
        raise HTTPException(status_code=422, detail="İlçe filtresi için il seçilmelidir.")
    if (il and not il_gecerli_mi(il)) or (ilce and not il_ilce_gecerli_mi(il, ilce)):
        raise HTTPException(status_code=422, detail="Geçersiz il veya ilçe.")

    sql = """
        SELECT s.siparis_id, i.ad AS isletme_adi, a.il, a.ilce, s.olusturma_zamani
        FROM siparis s
        JOIN isletme i ON i.isletme_id = s.isletme_id
        JOIN adres a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
        WHERE s.durum = 'HAZIR' AND s.kurye_id IS NULL
    """
    params = {"satir_siniri": limit + 1, "offset": offset}
    if il:
        sql += " AND a.il = :il"
        params["il"] = il
    if ilce:
        sql += " AND a.ilce = :ilce"
        params["ilce"] = ilce
    sql += " ORDER BY s.olusturma_zamani, s.siparis_id LIMIT :satir_siniri OFFSET :offset"
    result = await db.execute(text(sql), params)
    siparisler = result.mappings().all()
    return {
        "siparisler": siparisler[:limit],
        "sonraki_offset": offset + limit if len(siparisler) > limit else None,
    }


@router.get("/aktif", response_model=AktifTeslimatResponse | None)
async def aktif_teslimat(kullanici: KuryeOturumu, db: Veritabani):
    result = await db.execute(text("""
        SELECT s.siparis_id, i.ad AS isletme_adi, s.durum, s.olusturma_zamani, s.toplam_tutar,
               jsonb_build_object(
                   'il', a.il, 'ilce', a.ilce, 'mahalle', a.mahalle, 'acik_adres', a.acik_adres
               ) AS adres,
               COALESCE((
                   SELECT jsonb_agg(jsonb_build_object(
                       'urun_id', sk.urun_id, 'ad', u.ad, 'adet', sk.adet
                   ) ORDER BY sk.urun_id)
                   FROM siparis_kalemi sk
                   JOIN urun u ON u.urun_id = sk.urun_id
                   WHERE sk.siparis_id = s.siparis_id
               ), CAST('[]' AS jsonb)) AS kalemler,
               o.yontem AS odeme_yontem, o.durum AS odeme_durumu
        FROM siparis s
        JOIN isletme i ON i.isletme_id = s.isletme_id
        JOIN adres a ON a.adres_id = s.adres_id AND a.musteri_id = s.musteri_id
        JOIN odeme o ON o.siparis_id = s.siparis_id
        WHERE s.kurye_id = :kurye_id AND s.durum IN ('HAZIR', 'YOLDA')
        ORDER BY (s.durum = 'YOLDA') DESC, s.olusturma_zamani, s.siparis_id
        LIMIT 1
    """), {"kurye_id": kullanici["kullanici_id"]})
    return result.mappings().one_or_none()


@router.get("/gecmis", response_model=KuryeGecmisResponse)
async def teslimat_gecmisi(
    kullanici: KuryeOturumu,
    db: Veritabani,
    limit: SayfaLimiti = 20,
    offset: SayfaBaslangici = 0,
):
    result = await db.execute(text("""
        SELECT s.siparis_id, i.ad AS isletme_adi, s.teslim_zamani,
               ROUND(EXTRACT(EPOCH FROM (s.teslim_zamani - yolda.degisim_zamani)) / 60, 2)
                   AS teslimat_suresi_dakika
        FROM siparis s
        JOIN isletme i ON i.isletme_id = s.isletme_id
        LEFT JOIN LATERAL (
            SELECT l.degisim_zamani
            FROM siparis_durum_log l
            WHERE l.siparis_id = s.siparis_id AND l.eski_durum = 'HAZIR' AND l.yeni_durum = 'YOLDA'
              AND l.degisim_zamani BETWEEN s.olusturma_zamani AND s.teslim_zamani
            ORDER BY l.log_id DESC
            LIMIT 1
        ) yolda ON TRUE
        WHERE s.kurye_id = :kurye_id AND s.durum = 'TESLIM_EDILDI'
        ORDER BY s.teslim_zamani DESC, s.siparis_id DESC
        LIMIT :satir_siniri OFFSET :offset
    """), {"kurye_id": kullanici["kullanici_id"], "satir_siniri": limit + 1, "offset": offset})
    siparisler = result.mappings().all()
    return {
        "siparisler": siparisler[:limit],
        "sonraki_offset": offset + limit if len(siparisler) > limit else None,
    }


async def _siparis_islemini_yap(db: AsyncSession, sorgu: TextClause, siparis_id: int, kurye_id: int):
    try:
        result = await db.execute(sorgu, {"siparis_id": siparis_id, "kurye_id": kurye_id})
        yanit = KuryeIslemResponse(siparis_id=siparis_id, durum=result.scalar_one())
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


@router.post("/hazir/{siparis_id}/ustlen", response_model=KuryeIslemResponse)
async def siparisi_ustlen(siparis_id: SiparisKimligi, kullanici: KuryeOturumu, db: Veritabani):
    return await _siparis_islemini_yap(
        db, text("SELECT kurye_siparis_ustlen(:siparis_id, :kurye_id)"), siparis_id, kullanici["kullanici_id"],
    )


@router.post("/aktif/{siparis_id}/yola-cik", response_model=KuryeIslemResponse)
async def yola_cik(siparis_id: SiparisKimligi, kullanici: KuryeOturumu, db: Veritabani):
    return await _siparis_islemini_yap(
        db, text("SELECT kurye_teslimata_basla(:siparis_id, :kurye_id)"), siparis_id, kullanici["kullanici_id"],
    )


@router.post("/aktif/{siparis_id}/teslim-et", response_model=KuryeIslemResponse)
async def siparisi_teslim_et(siparis_id: SiparisKimligi, kullanici: KuryeOturumu, db: Veritabani):
    return await _siparis_islemini_yap(
        db, text("SELECT kurye_siparis_teslim_et(:siparis_id, :kurye_id)"), siparis_id, kullanici["kullanici_id"],
    )

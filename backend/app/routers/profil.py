from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, Response, status
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.dependencies import get_current_user
from app.schemas.profil import ProfilGuncelleRequest, ProfilGuncelleResponse, ProfilResponse, SifreDegistirRequest
from app.utils.auth import create_access_token, hash_password, verify_password

# Profilim (rapor 5.2): her rol yalnız KENDİ profilini görür ve günceller. Kullanıcı kimliği
# istekten değil token'dan gelir; kullanici_id, rol ve e-posta bu ekrandan değişmez.
router = APIRouter()

Oturum = Annotated[dict, Depends(get_current_user)]
Veritabani = Annotated[AsyncSession, Depends(get_db)]

# sifre_hash seçilmez. Müşteri değilse LEFT JOIN'den sadakat_puani NULL gelir.
PROFIL_SEC = """
    SELECT k.kullanici_id, k.ad, k.soyad, k.email, k.telefon, k.rol, k.kayit_tarihi, m.sadakat_puani
    FROM kullanici k
    LEFT JOIN musteri m ON m.kullanici_id = k.kullanici_id
    WHERE k.kullanici_id = :kullanici_id
"""


async def _profil_oku(db: AsyncSession, kullanici_id: int) -> ProfilResponse:
    result = await db.execute(text(PROFIL_SEC), {"kullanici_id": kullanici_id})
    return ProfilResponse.model_validate(result.mappings().one())


@router.get("", response_model=ProfilResponse)
async def profilim(kullanici: Oturum, db: Veritabani):
    return await _profil_oku(db, kullanici["kullanici_id"])


@router.put("", response_model=ProfilGuncelleResponse)
async def profili_guncelle(payload: ProfilGuncelleRequest, kullanici: Oturum, db: Veritabani):
    try:
        await db.execute(text("""
            UPDATE kullanici SET ad = :ad, soyad = :soyad, telefon = :telefon
            WHERE kullanici_id = :kullanici_id
        """), {"kullanici_id": kullanici["kullanici_id"], **payload.model_dump()})
        profil = await _profil_oku(db, kullanici["kullanici_id"])
        await db.commit()
    except Exception:
        await db.rollback()
        raise
    token = create_access_token({"sub": str(profil.kullanici_id), "ad": profil.ad, "rol": profil.rol})
    return {"profil": profil, "access_token": token}


@router.put("/sifre", status_code=status.HTTP_204_NO_CONTENT)
async def sifre_degistir(payload: SifreDegistirRequest, kullanici: Oturum, db: Veritabani):
    try:
        # Satır kilitlenir: aynı anda iki şifre değişikliği, ikisi de eski şifreyi doğrulayıp
        # birbirinin üstüne yazamaz; ikincisi birincinin COMMIT'ini bekler ve yeni hash'i görür.
        result = await db.execute(text("""
            SELECT sifre_hash FROM kullanici WHERE kullanici_id = :kullanici_id FOR UPDATE
        """), {"kullanici_id": kullanici["kullanici_id"]})
        if not verify_password(payload.mevcut_sifre, result.scalar_one()):
            # 401 değil 400: 401 arayüzde oturumu kapatır, burada yalnız girilen şifre yanlış
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail={"kod": "MEVCUT_SIFRE_YANLIS"})
        await db.execute(text("""
            UPDATE kullanici SET sifre_hash = :sifre_hash WHERE kullanici_id = :kullanici_id
        """), {"kullanici_id": kullanici["kullanici_id"], "sifre_hash": hash_password(payload.yeni_sifre)})
        await db.commit()
    except Exception:
        await db.rollback()
        raise
    return Response(status_code=status.HTTP_204_NO_CONTENT)

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.dependencies import get_current_user
from app.schemas.auth import RegisterRequest, LoginRequest, TokenResponse, UserResponse, CurrentUserResponse
from app.utils.auth import hash_password, verify_password, create_access_token

router = APIRouter()


@router.post("/register", response_model=UserResponse, status_code=status.HTTP_201_CREATED)
async def register(payload: RegisterRequest, db: AsyncSession = Depends(get_db)):
    # E-posta harf duyarsız tutulur (rapor 3.1: uygulamada doğrulanır)
    email = payload.email.lower()

    result = await db.execute(
        text("SELECT 1 FROM kullanici WHERE email = :email"),
        {"email": email},
    )
    if result.first():
        raise HTTPException(status_code=400, detail="Email already registered")

    # kullanici ve musteri aynı transaction içinde eklenir. ISA tetikleyicisi
    # COMMIT anında her kullanıcının rolüne uyan tek bir alt sınıf kaydını arar.
    try:
        result = await db.execute(
            text("""
                INSERT INTO kullanici (ad, soyad, email, telefon, sifre_hash, rol)
                VALUES (:ad, :soyad, :email, :telefon, :sifre_hash, 'MUSTERI')
                RETURNING kullanici_id, ad, soyad, email, rol
            """),
            {
                "ad": payload.ad.strip(),
                "soyad": payload.soyad.strip(),
                "email": email,
                "telefon": payload.telefon or None,
                "sifre_hash": hash_password(payload.sifre),
            },
        )
        kullanici = result.mappings().one()

        await db.execute(
            text("INSERT INTO musteri (kullanici_id) VALUES (:kullanici_id)"),
            {"kullanici_id": kullanici["kullanici_id"]},
        )
        await db.commit()
    except IntegrityError as e:
        await db.rollback()
        # Aynı anda iki kayıt isteği ön kontrolü geçerse UNIQUE kısıtı yakalar
        if "kullanici_email_key" in str(e.orig):
            raise HTTPException(status_code=400, detail="Email already registered")
        raise

    return kullanici


@router.post("/login", response_model=TokenResponse)
async def login(payload: LoginRequest, db: AsyncSession = Depends(get_db)):
    result = await db.execute(
        text("""
            SELECT kullanici_id, ad, sifre_hash, rol, aktif_mi
            FROM kullanici
            WHERE email = :email
        """),
        {"email": payload.email.lower()},
    )
    kullanici = result.mappings().first()

    if not kullanici or not verify_password(payload.sifre, kullanici["sifre_hash"]):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password",
        )

    # Pasif hesap oturum açamaz (rapor 3.1)
    if not kullanici["aktif_mi"]:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account is inactive")

    token = create_access_token({
        "sub": str(kullanici["kullanici_id"]),
        "ad": kullanici["ad"],
        "rol": kullanici["rol"],
    })
    return {"access_token": token, "token_type": "bearer"}


@router.get("/me", response_model=CurrentUserResponse)
async def me(kullanici: dict = Depends(get_current_user)):
    # Token geçerli ve hesap aktifse oturum sahibini döner; değilse 401
    return kullanici

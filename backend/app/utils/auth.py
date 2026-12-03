from datetime import datetime, timedelta, timezone
# pyrefly: ignore [missing-import]
import bcrypt
from jose import jwt
from app.config import settings


def hash_password(password: str) -> str:
    salt = bcrypt.gensalt()
    return bcrypt.hashpw(password.encode("utf-8"), salt).decode("utf-8")


def verify_password(plain_password: str, hashed_password: str) -> bool:
    girilen = plain_password.encode("utf-8")
    # bcrypt 5, 72 bayttan uzun girdide ValueError fırlatır (500). Kayıtlı şifreler en fazla
    # 72 bayt olduğundan daha uzun bir girdi zaten yanlıştır.
    if len(girilen) > 72:
        return False
    return bcrypt.checkpw(girilen, hashed_password.encode("utf-8"))


def create_access_token(data: dict) -> str:
    to_encode = data.copy()
    expire = datetime.now(timezone.utc) + timedelta(
        minutes=settings.ACCESS_TOKEN_EXPIRE_MINUTES
    )
    to_encode.update({"exp": expire})
    return jwt.encode(to_encode, settings.SECRET_KEY, algorithm=settings.ALGORITHM)


def decode_access_token(token: str) -> dict:
    # İmzayı ve exp süresini doğrular; geçersizse jose.JWTError fırlatır
    # (süresi dolmuş token için ExpiredSignatureError, o da JWTError'dır).
    return jwt.decode(token, settings.SECRET_KEY, algorithms=[settings.ALGORITHM])

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession
from app.database import get_db
from app.utils.auth import decode_access_token

# "Authorization: Bearer <token>" başlığını okur. auto_error=False: başlık yoksa
# FastAPI kendi 403'ünü vermesin, aşağıda 401 dönelim (arayüz 401'de oturumu kapatır).
bearer_scheme = HTTPBearer(auto_error=False)


def _unauthorized(detail: str) -> HTTPException:
    return HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail=detail,
        headers={"WWW-Authenticate": "Bearer"},
    )


async def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    db: AsyncSession = Depends(get_db),
) -> dict:
    """Token'ı doğrular ve oturum sahibini { kullanici_id, ad, rol } olarak döner.

    Token geçerli olsa bile kullanıcı veritabanından tekrar okunur: admin hesabı
    pasife aldıysa token süresi dolmadan da erişim kesilir (rapor 3.1: pasif
    hesap oturum açamaz).
    """
    if credentials is None:
        raise _unauthorized("Not authenticated")

    try:
        payload = decode_access_token(credentials.credentials)
        kullanici_id = int(payload["sub"])
    except (JWTError, KeyError, ValueError):
        raise _unauthorized("Invalid or expired token")

    result = await db.execute(
        text("""
            SELECT kullanici_id, ad, rol, aktif_mi
            FROM kullanici
            WHERE kullanici_id = :kullanici_id
        """),
        {"kullanici_id": kullanici_id},
    )
    kullanici = result.mappings().first()

    if not kullanici or not kullanici["aktif_mi"]:
        raise _unauthorized("Account is inactive")

    return {"kullanici_id": kullanici["kullanici_id"], "ad": kullanici["ad"], "rol": kullanici["rol"]}


def require_role(*roles: str):
    """Yalnız verilen rollerin erişebildiği endpoint'ler için bağımlılık üretir.

    Kullanım: kullanici: dict = Depends(require_role("MUSTERI"))
    """
    async def checker(kullanici: dict = Depends(get_current_user)) -> dict:
        if kullanici["rol"] not in roles:
            # 401 değil 403: kim olduğu belli, ama bu işe yetkisi yok
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Insufficient permissions")
        return kullanici

    return checker

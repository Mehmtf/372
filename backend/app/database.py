from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker, AsyncSession
from app.config import settings

# SQLAlchemy yalnız bağlantı havuzu ve parametreli sorgu için kullanılır.
# Sorgular routers içinde text("...") ile doğrudan SQL olarak yazılır.
engine = create_async_engine(settings.DATABASE_URL, echo=False)

AsyncSessionLocal = async_sessionmaker(
    engine, class_=AsyncSession, expire_on_commit=False
)


async def get_db():
    async with AsyncSessionLocal() as session:
        yield session

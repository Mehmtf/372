from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.routers import admin_hesap, admin_katalog, admin_kupon, admin_rapor, admin_siparis, adres, auth, isletme, konum, kurye, profil, siparis

app = FastAPI(title="372 Project API", version="0.1.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://localhost:5173"],  # Vite dev server
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router, prefix="/auth", tags=["auth"])
app.include_router(adres.router, prefix="/adresler", tags=["adres"])
app.include_router(konum.router, prefix="/konum", tags=["konum"])
app.include_router(isletme.router, prefix="/isletmeler", tags=["isletme"])
app.include_router(siparis.siparis_router, prefix="/siparisler", tags=["siparis"])
app.include_router(siparis.kupon_router, prefix="/kuponlar", tags=["kupon"])
app.include_router(admin_katalog.router, prefix="/admin", tags=["admin-katalog"])
app.include_router(admin_siparis.router, prefix="/admin", tags=["admin-siparis"])
app.include_router(admin_hesap.router, prefix="/admin", tags=["admin-hesap"])
app.include_router(admin_kupon.router, prefix="/admin", tags=["admin-kupon"])
app.include_router(admin_rapor.router, prefix="/admin", tags=["admin-rapor"])
app.include_router(kurye.router, prefix="/kurye", tags=["kurye"])
app.include_router(profil.router, prefix="/profil", tags=["profil"])


@app.get("/")
async def root():
    return {"message": "API is running"}

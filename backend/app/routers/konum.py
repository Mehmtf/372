from fastapi import APIRouter
from app.utils.konum import IL_ILCE

router = APIRouter()


# Herkese açık sabit liste (oturum gerekmez). Liste biçiminde döner ki sıra korunsun.
@router.get("/il-ilce")
async def il_ilce_listesi():
    return [{"il": il, "ilceler": ilceler} for il, ilceler in IL_ILCE.items()]

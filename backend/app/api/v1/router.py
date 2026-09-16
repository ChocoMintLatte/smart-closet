from fastapi import APIRouter

from app.api.v1.endpoints import auth, clothes, outfits, weather, recommendations

api_router = APIRouter()

api_router.include_router(auth.router, prefix="/auth", tags=["인증 (Auth)"])
api_router.include_router(clothes.router, prefix="/clothes", tags=["의류 관리 (Clothes)"])
api_router.include_router(outfits.router, prefix="/outfits", tags=["코디 아카이빙 (Outfits)"])
api_router.include_router(weather.router, prefix="/weather", tags=["날씨 및 날씨 코디 (Weather)"])
api_router.include_router(recommendations.router, prefix="/recommendations", tags=["코디 추천 (Recommendations)"])

from fastapi import APIRouter

from app.api.v1.endpoints import ai, weather, auth, clothes, outfits, recommendations

api_router = APIRouter()

# 1. Stateless AI Worker Router (Core in Hybrid Local-First Architecture)
api_router.include_router(ai.router, prefix="/ai", tags=["AI 비전 파이프라인 (AI Worker)"])

# 2. Weather Proxy Router
api_router.include_router(weather.router, prefix="/weather", tags=["날씨 프록시 (Weather Proxy)"])

# 3. Optional / Legacy routers (kept for backward compatibility and testing)
api_router.include_router(auth.router, prefix="/auth", tags=["인증 (Auth)"])
api_router.include_router(clothes.router, prefix="/clothes", tags=["의류 관리 (Clothes)"])
api_router.include_router(outfits.router, prefix="/outfits", tags=["코디 아카이빙 (Outfits)"])
api_router.include_router(recommendations.router, prefix="/recommendations", tags=["코디 추천 (Recommendations)"])

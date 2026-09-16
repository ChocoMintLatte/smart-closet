from typing import Any, List, Optional
from fastapi import APIRouter, Depends, Query
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, and_
from sqlalchemy.orm import selectinload

from app.core.database import get_db
from app.api.v1.endpoints.auth import get_current_user
from app.api.v1.endpoints.outfits import _build_outfit_response
from app.models.user import User
from app.models.outfit import Outfit, OutfitClothes
from app.models.weather import OutfitWeather
from app.schemas.weather import WeatherCurrentResponse
from app.schemas.outfit import OutfitResponse
from app.services.weather_service import weather_service

router = APIRouter()


@router.get("/current", response_model=WeatherCurrentResponse)
async def get_current_weather(
    lat: float = Query(37.5665, description="위도 (기본값: 서울 37.5665)"),
    lon: float = Query(126.9780, description="경도 (기본값: 서울 126.9780)"),
) -> Any:
    """
    현재 위치의 실시간 날씨, 체감온도 및 기온 구간(브라켓)별 적정 옷차림 안내를 반환합니다.
    """
    return await weather_service.fetch_current_weather(lat=lat, lon=lon)


@router.get("/matching-outfits", response_model=List[OutfitResponse])
async def get_weather_matching_outfits(
    temperature: float = Query(..., description="기준 기온 (섭씨)"),
    temp_tolerance: float = Query(3.5, description="온도 오차 허용 범위 (±℃)"),
    weather_condition: Optional[str] = Query(None, description="기상 조건 필터 (Clear, Rain 등)"),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    사용자가 과거에 기록한 코디 중, 현재 기온 구간(±3.5℃)과 기상 조건에 부합하는 코디를 선별하여 제공합니다.
    """
    min_temp = temperature - temp_tolerance
    max_temp = temperature + temp_tolerance

    conditions = [
        Outfit.user_id == current_user.user_id,
        OutfitWeather.temperature >= min_temp,
        OutfitWeather.temperature <= max_temp,
    ]
    if weather_condition:
        conditions.append(OutfitWeather.weather_condition == weather_condition)

    query = (
        select(Outfit)
        .join(OutfitWeather, Outfit.outfit_id == OutfitWeather.outfit_id)
        .options(
            selectinload(Outfit.items).joinedload(OutfitClothes.clothes),
            selectinload(Outfit.weather),
        )
        .where(and_(*conditions))
        .order_by(Outfit.rating.desc(), Outfit.outfit_id.desc())
    )

    result = await db.execute(query)
    outfits = result.scalars().all()
    return [_build_outfit_response(o) for o in outfits]

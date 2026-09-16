from typing import Any, List
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select

from app.core.database import get_db
from app.api.v1.endpoints.auth import get_current_user
from app.models.user import User
from app.models.clothes import Clothes
from app.schemas.recommendation import (
    TodayRecommendationRequest,
    RecommendedOutfit,
    PairRecommendationRequest,
    PairRecommendationResponse,
)
from app.services.recommendation_engine import recommendation_engine

router = APIRouter()


@router.post("/today", response_model=List[RecommendedOutfit])
async def recommend_today_looks(
    request: TodayRecommendationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    현재 날씨(기온, 날씨 상태)와 사용자 옷장 데이터를 결합하여 색상 조화와 계절감이 최적화된 착장을 추천합니다.
    """
    result = await db.execute(select(Clothes).where(Clothes.user_id == current_user.user_id))
    closet = result.scalars().all()

    if len(closet) < 2:
        return []

    temp = request.feels_like if request.feels_like is not None else request.temperature
    recommendations = recommendation_engine.recommend_today_outfits(
        clothes_list=list(closet),
        temp=temp,
        weather_condition=request.weather_condition or "Clear",
    )
    return recommendations


@router.post("/pair", response_model=PairRecommendationResponse)
async def recommend_matching_pairs(
    request: PairRecommendationRequest,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    특정 의류를 선택했을 때, 옷장 속 다른 옷 중 색상 조화(톤온톤, 보색 등)와 스타일이 가장 잘 어울리는 아이템을 추천합니다.
    """
    # Fetch target item
    result = await db.execute(
        select(Clothes).where(
            Clothes.clothes_id == request.clothes_id,
            Clothes.user_id == current_user.user_id,
        )
    )
    target = result.scalars().first()
    if not target:
        raise HTTPException(status_code=404, detail="Selected clothing item not found")

    # Fetch closet
    all_items_result = await db.execute(
        select(Clothes).where(Clothes.user_id == current_user.user_id)
    )
    closet = all_items_result.scalars().all()

    return recommendation_engine.recommend_pairs_for_item(target, list(closet))

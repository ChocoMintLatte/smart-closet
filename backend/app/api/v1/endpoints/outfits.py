from typing import Any, List
from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, and_
from sqlalchemy.orm import selectinload

from app.core.database import get_db
from app.api.v1.endpoints.auth import get_current_user
from app.models.user import User
from app.models.outfit import Outfit, OutfitClothes
from app.models.weather import OutfitWeather
from app.models.clothes import Clothes
from app.schemas.outfit import OutfitCreate, OutfitResponse, OutfitItemResponse
from app.schemas.clothes import ClothesResponse
from app.schemas.weather import OutfitWeatherResponse

router = APIRouter()


def _build_outfit_response(outfit: Outfit) -> OutfitResponse:
    item_responses = []
    for mapping in outfit.items:
        if mapping.clothes:
            item_responses.append(
                OutfitItemResponse(
                    clothes=ClothesResponse.model_validate(mapping.clothes),
                    layer_role=mapping.layer_role,
                    z_index=mapping.z_index,
                )
            )
    
    weather_resp = None
    if outfit.weather:
        weather_resp = OutfitWeatherResponse.model_validate(outfit.weather)

    return OutfitResponse(
        outfit_id=outfit.outfit_id,
        user_id=outfit.user_id,
        name=outfit.name,
        description=outfit.description,
        rating=outfit.rating or 5,
        created_at=outfit.created_at,
        items=item_responses,
        weather=weather_resp,
    )


@router.post("", response_model=OutfitResponse)
async def create_outfit(
    outfit_in: OutfitCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    코디 세트를 등록하고, 선택된 의류 매핑 및 착용 당시의 날씨 정보를 함께 저장합니다.
    """
    outfit = Outfit(
        user_id=current_user.user_id,
        name=outfit_in.name,
        description=outfit_in.description,
        rating=outfit_in.rating or 5,
    )
    db.add(outfit)
    await db.flush()

    # Add items
    for item in outfit_in.items:
        mapping = OutfitClothes(
            outfit_id=outfit.outfit_id,
            clothes_id=item.clothes_id,
            layer_role=item.layer_role,
            z_index=item.z_index,
        )
        db.add(mapping)

    # Add weather if provided
    if outfit_in.weather:
        weather = OutfitWeather(
            outfit_id=outfit.outfit_id,
            temperature=outfit_in.weather.temperature,
            feels_like=outfit_in.weather.feels_like,
            weather_condition=outfit_in.weather.weather_condition,
            humidity=outfit_in.weather.humidity,
            wind_speed=outfit_in.weather.wind_speed,
            recorded_date=outfit_in.weather.recorded_date,
        )
        db.add(weather)

    await db.commit()

    # Re-query with eager load
    query = (
        select(Outfit)
        .options(
            selectinload(Outfit.items).joinedload(OutfitClothes.clothes),
            selectinload(Outfit.weather),
        )
        .where(Outfit.outfit_id == outfit.outfit_id)
    )
    result = await db.execute(query)
    outfit_loaded = result.scalar_one()
    return _build_outfit_response(outfit_loaded)


@router.get("", response_model=List[OutfitResponse])
async def list_outfits(
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    query = (
        select(Outfit)
        .options(
            selectinload(Outfit.items).joinedload(OutfitClothes.clothes),
            selectinload(Outfit.weather),
        )
        .where(Outfit.user_id == current_user.user_id)
        .order_by(Outfit.outfit_id.desc())
    )
    result = await db.execute(query)
    outfits = result.scalars().all()
    return [_build_outfit_response(o) for o in outfits]


@router.get("/{outfit_id}", response_model=OutfitResponse)
async def get_outfit(
    outfit_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    query = (
        select(Outfit)
        .options(
            selectinload(Outfit.items).joinedload(OutfitClothes.clothes),
            selectinload(Outfit.weather),
        )
        .where(and_(Outfit.outfit_id == outfit_id, Outfit.user_id == current_user.user_id))
    )
    result = await db.execute(query)
    outfit = result.scalars().first()
    if not outfit:
        raise HTTPException(status_code=404, detail="Outfit not found")
    return _build_outfit_response(outfit)


@router.delete("/{outfit_id}")
async def delete_outfit(
    outfit_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    result = await db.execute(
        select(Outfit).where(
            and_(Outfit.outfit_id == outfit_id, Outfit.user_id == current_user.user_id)
        )
    )
    outfit = result.scalars().first()
    if not outfit:
        raise HTTPException(status_code=404, detail="Outfit not found")

    await db.delete(outfit)
    await db.commit()
    return {"message": "Outfit successfully deleted"}

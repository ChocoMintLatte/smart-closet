from datetime import datetime
from typing import Optional, List
from pydantic import BaseModel, ConfigDict

from app.schemas.clothes import ClothesResponse
from app.schemas.weather import OutfitWeatherCreate, OutfitWeatherResponse


class OutfitItemInput(BaseModel):
    clothes_id: int
    layer_role: Optional[str] = "top"  # "outer", "top", "bottom", "shoes", "acc"
    z_index: int = 0


class OutfitItemResponse(BaseModel):
    clothes: ClothesResponse
    layer_role: Optional[str] = None
    z_index: int = 0


class OutfitCreate(BaseModel):
    name: str
    description: Optional[str] = None
    rating: Optional[int] = 5
    items: List[OutfitItemInput]
    weather: Optional[OutfitWeatherCreate] = None


class OutfitResponse(BaseModel):
    outfit_id: int
    user_id: int
    name: str
    description: Optional[str] = None
    rating: int
    created_at: datetime
    items: List[OutfitItemResponse] = []
    weather: Optional[OutfitWeatherResponse] = None

    model_config = ConfigDict(from_attributes=True)

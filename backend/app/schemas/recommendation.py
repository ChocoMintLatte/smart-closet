from typing import Optional, List
from pydantic import BaseModel

from app.schemas.clothes import ClothesResponse


class TodayRecommendationRequest(BaseModel):
    temperature: float
    feels_like: Optional[float] = None
    weather_condition: Optional[str] = "Clear"
    preferred_style: Optional[str] = None


class RecommendedOutfit(BaseModel):
    title: str
    match_score: int  # 0 ~ 100
    color_harmony: str
    temperature_advice: str
    top: Optional[ClothesResponse] = None
    bottom: Optional[ClothesResponse] = None
    outer: Optional[ClothesResponse] = None
    shoes: Optional[ClothesResponse] = None


class PairRecommendationRequest(BaseModel):
    clothes_id: int


class RecommendedPairItem(BaseModel):
    item: ClothesResponse
    harmony_type: str  # e.g., "Tone-on-tone (톤온톤)", "Complementary (보색)", "Monochromatic (모노크롬)"
    score: int
    reason: str


class PairRecommendationResponse(BaseModel):
    target_item: ClothesResponse
    recommended_items: List[RecommendedPairItem]

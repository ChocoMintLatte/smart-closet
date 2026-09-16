from app.schemas.user import UserCreate, UserLogin, UserResponse, Token
from app.schemas.clothes import (
    ClothesCreate,
    ClothesUpdate,
    ClothesResponse,
    DetectedAttributes,
    ImageUploadResponse,
)
from app.schemas.weather import (
    WeatherCurrentResponse,
    OutfitWeatherCreate,
    OutfitWeatherResponse,
)
from app.schemas.outfit import OutfitCreate, OutfitResponse, OutfitItemInput, OutfitItemResponse
from app.schemas.recommendation import (
    TodayRecommendationRequest,
    RecommendedOutfit,
    PairRecommendationRequest,
    RecommendedPairItem,
    PairRecommendationResponse,
)

__all__ = [
    "UserCreate",
    "UserLogin",
    "UserResponse",
    "Token",
    "ClothesCreate",
    "ClothesUpdate",
    "ClothesResponse",
    "DetectedAttributes",
    "ImageUploadResponse",
    "WeatherCurrentResponse",
    "OutfitWeatherCreate",
    "OutfitWeatherResponse",
    "OutfitCreate",
    "OutfitResponse",
    "OutfitItemInput",
    "OutfitItemResponse",
    "TodayRecommendationRequest",
    "RecommendedOutfit",
    "PairRecommendationRequest",
    "RecommendedPairItem",
    "PairRecommendationResponse",
]

from datetime import datetime
from typing import Optional
from pydantic import BaseModel, ConfigDict


class ClothesBase(BaseModel):
    category: str
    sub_category: Optional[str] = None
    color: Optional[str] = None
    season: Optional[str] = None
    material: Optional[str] = None
    pattern: Optional[str] = None
    style_tags: Optional[str] = None


class ClothesCreate(ClothesBase):
    image_url: str
    clean_image_url: Optional[str] = None


class ClothesUpdate(BaseModel):
    category: Optional[str] = None
    sub_category: Optional[str] = None
    color: Optional[str] = None
    season: Optional[str] = None
    material: Optional[str] = None
    pattern: Optional[str] = None
    style_tags: Optional[str] = None


class ClothesResponse(ClothesBase):
    clothes_id: int
    user_id: int
    image_url: str
    clean_image_url: Optional[str] = None
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)


class DetectedAttributes(BaseModel):
    category: Optional[str] = None
    sub_category: Optional[str] = None
    color: Optional[str] = None
    color_hex: Optional[str] = None
    season: Optional[str] = None
    pattern: Optional[str] = None
    confidence: float = 0.0
    category_source: Optional[str] = "unavailable"


class ImageUploadResponse(BaseModel):
    original_url: str
    clean_url: str
    detected_attributes: DetectedAttributes

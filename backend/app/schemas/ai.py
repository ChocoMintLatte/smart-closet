from pydantic import BaseModel
from typing import Optional
from app.schemas.clothes import DetectedAttributes


class SegmentAndTagResponse(BaseModel):
    clean_image_base64: str
    detected_attributes: DetectedAttributes


class HealthResponse(BaseModel):
    status: str
    service: str
    version: str
    rembg_available: bool

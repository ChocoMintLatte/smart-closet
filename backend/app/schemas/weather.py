from datetime import date, datetime
from typing import Optional
from pydantic import BaseModel, ConfigDict


class WeatherCurrentResponse(BaseModel):
    temperature: float
    feels_like: float
    weather_condition: str
    description: str
    humidity: int
    wind_speed: float
    temperature_bracket: str
    recommended_categories: list[str]
    observed_at: str
    fetched_at: str
    cache_expires_at: str
    cached: bool = False
    location_name: Optional[str] = None


class OutfitWeatherBase(BaseModel):
    temperature: float
    feels_like: float
    weather_condition: str
    humidity: Optional[int] = None
    wind_speed: Optional[float] = None
    recorded_date: Optional[date] = None


class OutfitWeatherCreate(OutfitWeatherBase):
    pass


class OutfitWeatherResponse(OutfitWeatherBase):
    weather_id: int
    outfit_id: int
    created_at: datetime

    model_config = ConfigDict(from_attributes=True)

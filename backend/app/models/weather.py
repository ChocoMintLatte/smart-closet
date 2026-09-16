from datetime import datetime, date
from sqlalchemy import Column, Integer, String, Float, Date, DateTime, ForeignKey
from sqlalchemy.orm import relationship

from app.core.database import Base


class OutfitWeather(Base):
    __tablename__ = "outfit_weather"

    weather_id = Column(Integer, primary_key=True, index=True, autoincrement=True)
    outfit_id = Column(Integer, ForeignKey("outfits.outfit_id", ondelete="CASCADE"), unique=True, nullable=False)
    
    temperature = Column(Float, nullable=False)           # 실제 기온 (섭씨)
    feels_like = Column(Float, nullable=False)            # 체감 기온 (섭씨)
    weather_condition = Column(String(50), nullable=False) # Clear, Clouds, Rain, Snow 등
    humidity = Column(Integer, nullable=True)             # 습도 (%)
    wind_speed = Column(Float, nullable=True)             # 풍속 (m/s)
    recorded_date = Column(Date, default=date.today)      # 착용 일자
    created_at = Column(DateTime, default=datetime.utcnow)

    # Relationships
    outfit = relationship("Outfit", back_populates="weather")

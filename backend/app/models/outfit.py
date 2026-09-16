from datetime import datetime
from sqlalchemy import Column, Integer, String, DateTime, ForeignKey, Text
from sqlalchemy.orm import relationship

from app.core.database import Base


class Outfit(Base):
    __tablename__ = "outfits"

    outfit_id = Column(Integer, primary_key=True, index=True, autoincrement=True)
    user_id = Column(Integer, ForeignKey("users.user_id", ondelete="CASCADE"), nullable=False, index=True)
    name = Column(String(150), nullable=False)
    description = Column(Text, nullable=True)
    rating = Column(Integer, default=5)  # 1 to 5
    created_at = Column(DateTime, default=datetime.utcnow)

    # Relationships
    user = relationship("User", back_populates="outfits")
    items = relationship("OutfitClothes", back_populates="outfit", cascade="all, delete-orphan")
    weather = relationship("OutfitWeather", back_populates="outfit", uselist=False, cascade="all, delete-orphan")


class OutfitClothes(Base):
    __tablename__ = "outfit_clothes"

    outfit_id = Column(Integer, ForeignKey("outfits.outfit_id", ondelete="CASCADE"), primary_key=True)
    clothes_id = Column(Integer, ForeignKey("clothes.clothes_id", ondelete="CASCADE"), primary_key=True)
    layer_role = Column(String(50), nullable=True)  # "outer", "top", "bottom", "shoes", "acc"
    z_index = Column(Integer, default=0)

    # Relationships
    outfit = relationship("Outfit", back_populates="items")
    clothes = relationship("Clothes", back_populates="outfit_mappings")

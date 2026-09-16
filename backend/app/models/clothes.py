from datetime import datetime
from sqlalchemy import Column, Integer, String, DateTime, ForeignKey, Text
from sqlalchemy.orm import relationship

from app.core.database import Base


class Clothes(Base):
    __tablename__ = "clothes"

    clothes_id = Column(Integer, primary_key=True, index=True, autoincrement=True)
    user_id = Column(Integer, ForeignKey("users.user_id", ondelete="CASCADE"), nullable=False, index=True)
    
    # Images
    image_url = Column(String(500), nullable=False)
    clean_image_url = Column(String(500), nullable=True)  # rembg 누끼 제거 이미지
    
    # Categories & Attributes
    category = Column(String(50), nullable=False, index=True)        # 상의, 하의, 아우터, 신발, 악세서리 등
    sub_category = Column(String(100), nullable=True)                # 셔츠, 슬랙스, 패딩, 후드티 등
    color = Column(String(50), nullable=True, index=True)            # 대표 색상 (Black, Navy, White, #1A2B3C)
    season = Column(String(50), nullable=True, index=True)           # 봄, 여름, 가을, 겨울, 사계절
    material = Column(String(50), nullable=True)                     # 면, 데님, 울, 린넨, 가죽 등
    pattern = Column(String(50), nullable=True)                      # 단색, 스트라이프, 체크, 그래픽 등
    style_tags = Column(String(255), nullable=True)                  # 캐주얼, 미니멀, 스트릿 (콤마 분리)
    
    created_at = Column(DateTime, default=datetime.utcnow)

    # Relationships
    user = relationship("User", back_populates="clothes")
    outfit_mappings = relationship("OutfitClothes", back_populates="clothes", cascade="all, delete-orphan")

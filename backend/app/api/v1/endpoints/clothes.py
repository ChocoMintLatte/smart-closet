from typing import Any, List, Optional
from fastapi import APIRouter, Depends, HTTPException, UploadFile, File, Query
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy import select, and_

from app.core.database import get_db
from app.api.v1.endpoints.auth import get_current_user
from app.models.user import User
from app.models.clothes import Clothes
from app.schemas.clothes import (
    ClothesCreate,
    ClothesUpdate,
    ClothesResponse,
    ImageUploadResponse,
)
from app.services.storage import storage_service
from app.services.background_removal import background_removal_service
from app.services.vision_tagger import vision_tagger_service

router = APIRouter()


@router.post("/upload-image", response_model=ImageUploadResponse)
async def upload_clothes_image(
    file: UploadFile = File(...),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    1. 사진 업로드
    2. rembg 누끼 분리 (배경 투명화)
    3. AI 의류 속성(색상, 카테고리, 계절 등) 1차 자동 분석
    4. 원본 및 누끼 이미지 URL과 추출된 속성 정보 반환
    """
    content = await file.read()
    if not content:
        raise HTTPException(status_code=400, detail="Empty file uploaded")

    # 1. Save original image
    original_rel_url = await storage_service.save_upload_file(file, prefix="orig")

    # 2. Remove background
    clean_bytes = background_removal_service.remove_background(content)
    clean_rel_url = await storage_service.save_bytes(clean_bytes, extension=".png", prefix="clean")

    # 3. Vision Tagging
    detected = vision_tagger_service.analyze_garment(clean_bytes)

    return ImageUploadResponse(
        original_url=storage_service.get_full_url(original_rel_url),
        clean_url=storage_service.get_full_url(clean_rel_url),
        detected_attributes=detected,
    )


@router.post("", response_model=ClothesResponse)
async def create_clothes(
    clothes_in: ClothesCreate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    사용자가 검토/수정한 최종 의류 메타데이터를 옷장에 등록합니다.
    """
    clothes = Clothes(
        user_id=current_user.user_id,
        image_url=clothes_in.image_url,
        clean_image_url=clothes_in.clean_image_url,
        category=clothes_in.category,
        sub_category=clothes_in.sub_category,
        color=clothes_in.color,
        season=clothes_in.season,
        material=clothes_in.material,
        pattern=clothes_in.pattern,
        style_tags=clothes_in.style_tags,
    )
    db.add(clothes)
    await db.commit()
    await db.refresh(clothes)
    return clothes


@router.get("", response_model=List[ClothesResponse])
async def list_clothes(
    category: Optional[str] = Query(None, description="대분류 필터 (상의, 하의, 아우터 등)"),
    season: Optional[str] = Query(None, description="계절 필터 (봄, 여름, 가을, 겨울)"),
    color: Optional[str] = Query(None, description="색상 필터"),
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    """
    사용자의 옷장 목록을 카테고리/계절/색상별로 필터링하여 조회합니다.
    """
    conditions = [Clothes.user_id == current_user.user_id]
    if category:
        conditions.append(Clothes.category == category)
    if season:
        conditions.append(Clothes.season.like(f"%{season}%"))
    if color:
        conditions.append(Clothes.color == color)

    query = select(Clothes).where(and_(*conditions)).order_by(Clothes.clothes_id.desc())
    result = await db.execute(query)
    return result.scalars().all()


@router.get("/{clothes_id}", response_model=ClothesResponse)
async def get_clothes(
    clothes_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    result = await db.execute(
        select(Clothes).where(
            and_(Clothes.clothes_id == clothes_id, Clothes.user_id == current_user.user_id)
        )
    )
    clothes = result.scalars().first()
    if not clothes:
        raise HTTPException(status_code=404, detail="Clothes item not found")
    return clothes


@router.put("/{clothes_id}", response_model=ClothesResponse)
async def update_clothes(
    clothes_id: int,
    clothes_in: ClothesUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    result = await db.execute(
        select(Clothes).where(
            and_(Clothes.clothes_id == clothes_id, Clothes.user_id == current_user.user_id)
        )
    )
    clothes = result.scalars().first()
    if not clothes:
        raise HTTPException(status_code=404, detail="Clothes item not found")

    update_data = clothes_in.model_dump(exclude_unset=True)
    for field, val in update_data.items():
        setattr(clothes, field, val)

    await db.commit()
    await db.refresh(clothes)
    return clothes


@router.delete("/{clothes_id}")
async def delete_clothes(
    clothes_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User = Depends(get_current_user),
) -> Any:
    result = await db.execute(
        select(Clothes).where(
            and_(Clothes.clothes_id == clothes_id, Clothes.user_id == current_user.user_id)
        )
    )
    clothes = result.scalars().first()
    if not clothes:
        raise HTTPException(status_code=404, detail="Clothes item not found")

    await db.delete(clothes)
    await db.commit()
    return {"message": "Clothes successfully deleted"}

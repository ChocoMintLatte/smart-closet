import base64
from typing import Any
from fastapi import APIRouter, HTTPException, UploadFile, File, Response

from app.schemas.ai import SegmentAndTagResponse
from app.services.background_removal import background_removal_service
from app.services.vision_tagger import vision_tagger_service

router = APIRouter()


@router.post("/segment-and-tag", response_model=SegmentAndTagResponse)
async def segment_and_tag(
    file: UploadFile = File(...),
) -> Any:
    """
    무상태(Stateless) 원스톱 AI 누끼 제거 및 의류 속성 분석 엔드포인트:
    1. 클라이언트(모바일)에서 업로드한 이미지 수신
    2. rembg (U-Net) 비전 모델로 배경을 투명하게 분리한 PNG 생성
    3. 의류 전경 영역의 K-Means 분석을 통한 대표 색상 및 카테고리/계절감 자동 추출
    4. Base64 인코딩된 투명 PNG 및 감지된 속성 JSON 반환 (서버 디스크 미보존)
    """
    content = await file.read()
    if not content or len(content) == 0:
        raise HTTPException(status_code=400, detail="Empty or invalid image file uploaded")

    # 1. Background removal using rembg
    clean_bytes = background_removal_service.remove_background(content)

    # 2. Convert transparent PNG to Base64
    clean_base64 = base64.b64encode(clean_bytes).decode("utf-8")

    # 3. Vision Tagging (dominant color, category, season heuristics)
    detected = vision_tagger_service.analyze_garment(clean_bytes)

    return SegmentAndTagResponse(
        clean_image_base64=clean_base64,
        detected_attributes=detected,
    )


@router.post("/remove-bg")
async def remove_background_only(
    file: UploadFile = File(...),
) -> Response:
    """
    순수 배경 제거 전용 엔드포인트:
    - 투명 PNG 바이너리 스트림(image/png)을 즉각 반환합니다.
    """
    content = await file.read()
    if not content or len(content) == 0:
        raise HTTPException(status_code=400, detail="Empty or invalid image file uploaded")

    clean_bytes = background_removal_service.remove_background(content)

    return Response(
        content=clean_bytes,
        media_type="image/png",
    )

from typing import Any
from fastapi import APIRouter, UploadFile, File, Response

from app.schemas.ai import SegmentAndTagResponse
from app.services.image_pipeline import image_pipeline_service
from app.services.background_removal import background_removal_service

router = APIRouter()


@router.post("/segment-and-tag", response_model=SegmentAndTagResponse)
async def segment_and_tag(
    file: UploadFile = File(...),
) -> Any:
    """
    무상태(Stateless) AI 누끼 제거 및 의류 속성 분석 엔드포인트:
    - 슬롯 획득 후 worker 스레드에서 전체 CPU 파이프라인(검증/전처리/누끼/K-Means/인코딩) 수행
    - 프로세스당 1개 슬롯 제한 및 rembg 세션 재사용
    - 바쁜 요청(503)은 무거운 이미지 디코딩 전에 조기 거절
    - 서버 디스크/DB에 사진을 영구 저장하지 않음
    """
    try:
        content = await file.read()
    finally:
        await file.close()

    clean_base64, detected = await background_removal_service.execute_in_slot(
        image_pipeline_service.process_segment_and_tag,
        content,
    )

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
    - 투명 PNG 바이너리 스트림(image/png) 반환
    - segment-and-tag와 동일한 입력 제한/오류 계약/슬롯 제약 적용
    """
    try:
        content = await file.read()
    finally:
        await file.close()

    clean_png_bytes = await background_removal_service.execute_in_slot(
        image_pipeline_service.process_remove_bg,
        content,
    )

    return Response(
        content=clean_png_bytes,
        media_type="image/png",
    )

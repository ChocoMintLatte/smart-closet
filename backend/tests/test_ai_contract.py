import io
import asyncio
import pytest
from httpx import AsyncClient, ASGITransport
from PIL import Image, ImageDraw

from app.main import app
from app.core.config import settings
from app.core.exceptions import AIException
from app.services.background_removal import background_removal_service
from app.services.image_pipeline import image_pipeline_service


def make_valid_image_bytes(width=200, height=200, bg_color=(255, 255, 255), fg_rect=(40, 40, 160, 160), fg_color=(40, 100, 200), fmt="PNG"):
    img = Image.new("RGB", (width, height), bg_color)
    draw = ImageDraw.Draw(img)
    draw.rectangle(fg_rect, fill=fg_color)
    buf = io.BytesIO()
    img.save(buf, format=fmt)
    return buf.getvalue()


@pytest.fixture(autouse=True)
def setup_ai_ready():
    # Ensure background removal service is initialized for tests
    background_removal_service.initialize()
    yield
    # Ensure slot is released after test
    background_removal_service.slot_manager.release()


@pytest.mark.asyncio
async def test_health_ready():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert data["ai_ready"] is True
    assert data["rembg_available"] is True
    assert data["model"] == settings.REMBG_MODEL


@pytest.mark.asyncio
async def test_health_degraded():
    # Simulate unready AI
    prev_ready = background_removal_service._ai_ready
    try:
        background_removal_service._ai_ready = False
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
            response = await ac.get("/health")
        assert response.status_code == 200
        data = response.json()
        assert data["status"] == "degraded"
        assert data["ai_ready"] is False
    finally:
        background_removal_service._ai_ready = prev_ready


@pytest.mark.asyncio
async def test_ai_not_ready_returns_503():
    prev_ready = background_removal_service._ai_ready
    try:
        background_removal_service._ai_ready = False
        img_bytes = make_valid_image_bytes()
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
            response = await ac.post(
                "/api/v1/ai/segment-and-tag",
                files={"file": ("test.png", img_bytes, "image/png")},
            )
        assert response.status_code == 503
        data = response.json()
        assert data["detail"]["code"] == "AI_NOT_READY"
    finally:
        background_removal_service._ai_ready = prev_ready


@pytest.mark.asyncio
async def test_ai_busy_returns_503_with_retry_after():
    # Acquire slot artificially
    acquired = background_removal_service.slot_manager.try_acquire()
    assert acquired is True
    try:
        img_bytes = make_valid_image_bytes()
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
            response = await ac.post(
                "/api/v1/ai/segment-and-tag",
                files={"file": ("test.png", img_bytes, "image/png")},
            )
        assert response.status_code == 503
        assert response.headers.get("retry-after") == "2"
        data = response.json()
        assert data["detail"]["code"] == "AI_BUSY"
    finally:
        background_removal_service.slot_manager.release()


@pytest.mark.asyncio
async def test_empty_image_returns_400():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("empty.png", b"", "image/png")},
        )
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["code"] == "INVALID_IMAGE"


@pytest.mark.asyncio
async def test_corrupted_image_returns_400():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("corrupt.png", b"not-an-image-data-at-all", "image/png")},
        )
    assert response.status_code == 400
    data = response.json()
    assert data["detail"]["code"] == "INVALID_IMAGE"


@pytest.mark.asyncio
async def test_oversized_file_returns_413():
    # Simulate file > 15MB
    fake_huge_data = b"0" * (15 * 1024 * 1024 + 10)
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("huge.png", fake_huge_data, "image/png")},
        )
    assert response.status_code == 413
    data = response.json()
    assert data["detail"]["code"] == "IMAGE_TOO_LARGE"


@pytest.mark.asyncio
async def test_unsupported_format_returns_415():
    # Create BMP
    img = Image.new("RGB", (50, 50), (255, 0, 0))
    buf = io.BytesIO()
    img.save(buf, format="BMP")
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("test.bmp", buf.getvalue(), "image/bmp")},
        )
    assert response.status_code == 415
    data = response.json()
    assert data["detail"]["code"] == "UNSUPPORTED_IMAGE"


@pytest.mark.asyncio
async def test_heic_magic_bytes_returns_415():
    # FTYP heic magic header
    heic_bytes = b"\x00\x00\x00\x18ftypheic\x00\x00\x00\x00mif1"
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("test.heic", heic_bytes, "application/octet-stream")},
        )
    assert response.status_code == 415
    data = response.json()
    assert data["detail"]["code"] == "UNSUPPORTED_IMAGE"


@pytest.mark.asyncio
async def test_animated_gif_returns_415():
    # Animated multi-frame GIF
    frame1 = Image.new("RGB", (50, 50), (255, 0, 0))
    frame2 = Image.new("RGB", (50, 50), (0, 255, 0))
    buf = io.BytesIO()
    frame1.save(buf, format="GIF", save_all=True, append_images=[frame2])
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("anim.gif", buf.getvalue(), "image/gif")},
        )
    assert response.status_code == 415
    data = response.json()
    assert data["detail"]["code"] == "UNSUPPORTED_IMAGE"


@pytest.mark.asyncio
async def test_no_foreground_returns_422():
    # Completely transparent PNG has 0 foreground pixels
    transparent_img = Image.new("RGBA", (100, 100), (0, 0, 0, 0))
    buf = io.BytesIO()
    transparent_img.save(buf, format="PNG")
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post(
            "/api/v1/ai/segment-and-tag",
            files={"file": ("empty_fg.png", buf.getvalue(), "image/png")},
        )
    assert response.status_code == 422
    data = response.json()
    assert data["detail"]["code"] == "NO_FOREGROUND"


@pytest.mark.asyncio
async def test_validation_error_normalized_for_ai_endpoint():
    # Request missing 'file' field
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.post("/api/v1/ai/segment-and-tag", data={"not_file": "123"})
    assert response.status_code == 422
    data = response.json()
    assert "detail" in data
    assert data["detail"]["code"] == "VALIDATION_ERROR"


@pytest.mark.asyncio
async def test_remove_bg_binary_and_segment_and_tag_error_consistency():
    # Both endpoints should return the same 400 for corrupt files
    corrupt = b"bad-bytes"
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        res1 = await ac.post("/api/v1/ai/segment-and-tag", files={"file": ("a.png", corrupt, "image/png")})
        res2 = await ac.post("/api/v1/ai/remove-bg", files={"file": ("a.png", corrupt, "image/png")})
    assert res1.status_code == 400
    assert res2.status_code == 400
    assert res1.json()["detail"]["code"] == res2.json()["detail"]["code"] == "INVALID_IMAGE"


def test_rembg_failure_raises_exception_not_rgba_fallback():
    # Test that rembg failure in remove_background raises AIException(500), does not return fallback RGBA
    class FailingRembg:
        def remove(self, *args, **kwargs):
            raise RuntimeError("ONNX inference failed")

    prev_rembg = background_removal_service._rembg
    try:
        background_removal_service._rembg = FailingRembg()
        img = Image.new("RGB", (64, 64), (100, 100, 100))
        with pytest.raises(AIException) as exc_info:
            background_removal_service.remove_background(img)
        assert exc_info.value.status_code == 500
        assert exc_info.value.code == "AI_PROCESSING_FAILED"
    finally:
        background_removal_service._rembg = prev_rembg

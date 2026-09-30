import io
import pytest
from httpx import AsyncClient, ASGITransport
from PIL import Image

from app.main import app


@pytest.fixture
def sample_image_bytes():
    # Create a simple 100x100 RGB image for testing
    img = Image.new("RGB", (100, 100), color=(73, 109, 137))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


@pytest.mark.asyncio
async def test_health_endpoint():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        response = await ac.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert data["service"] == "smart-closet-ai-worker"
    assert "rembg_available" in data


@pytest.mark.asyncio
async def test_ai_segment_and_tag(sample_image_bytes):
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        files = {"file": ("test.png", sample_image_bytes, "image/png")}
        response = await ac.post("/api/v1/ai/segment-and-tag", files=files)
    
    assert response.status_code == 200
    data = response.json()
    assert "clean_image_base64" in data
    assert len(data["clean_image_base64"]) > 0
    assert "detected_attributes" in data
    assert "color" in data["detected_attributes"]
    assert "color_hex" in data["detected_attributes"]


@pytest.mark.asyncio
async def test_ai_remove_bg_binary(sample_image_bytes):
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        files = {"file": ("test.png", sample_image_bytes, "image/png")}
        response = await ac.post("/api/v1/ai/remove-bg", files=files)
    
    assert response.status_code == 200
    assert response.headers["content-type"] == "image/png"
    assert len(response.content) > 0


@pytest.mark.asyncio
async def test_ai_empty_file_error():
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        files = {"file": ("empty.png", b"", "image/png")}
        response = await ac.post("/api/v1/ai/segment-and-tag", files=files)
    assert response.status_code == 400

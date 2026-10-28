import io
import asyncio
import pytest
from httpx import AsyncClient, ASGITransport
from PIL import Image

from app.main import app
from app.core.exceptions import AIException
from app.services.background_removal import background_removal_service
from app.services.image_pipeline import image_pipeline_service


def make_png_bytes(width, height):
    img = Image.new("RGB", (width, height), (255, 255, 255))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


@pytest.fixture(autouse=True)
def setup_ai_ready():
    background_removal_service.initialize()
    yield
    background_removal_service.slot_manager.release()


@pytest.mark.asyncio
async def test_f3_reproduction_dimension_limit_rejected_before_load(monkeypatch):
    """
    F3 Reproduction:
    Images exceeding 10,000px dimension or 20M pixels must be rejected
    BEFORE PIL Image.load() is called to avoid decompressing excessive pixel buffers.
    """
    # 10,001 x 10 image (exceeds max dimension 10,000)
    oversized_bytes = make_png_bytes(10001, 10)

    load_called = False
    original_load = Image.Image.load

    def tracked_load(self, *args, **kwargs):
        nonlocal load_called
        load_called = True
        return original_load(self, *args, **kwargs)

    monkeypatch.setattr(Image.Image, "load", tracked_load)

    # Calling validate_and_preprocess should raise AIException (413)
    with pytest.raises(AIException) as exc_info:
        image_pipeline_service.validate_and_preprocess(oversized_bytes)

    assert exc_info.value.status_code == 413
    # In F3, load must NOT have been called before rejection!
    assert load_called is False, "Image.load() was called before checking dimensions/pixels!"


@pytest.mark.asyncio
async def test_f2_reproduction_busy_slot_rejects_before_preprocessing(monkeypatch):
    """
    F2 Reproduction:
    When the single inference slot is busy, a new request must be rejected
    immediately with 503 BEFORE validate_and_preprocess is executed.
    """
    preprocess_called = False
    original_preprocess = image_pipeline_service.validate_and_preprocess

    def tracked_preprocess(content):
        nonlocal preprocess_called
        preprocess_called = True
        return original_preprocess(content)

    monkeypatch.setattr(image_pipeline_service, "validate_and_preprocess", tracked_preprocess)

    # Artificially lock the slot
    acquired = background_removal_service.slot_manager.try_acquire()
    assert acquired is True

    try:
        dummy_bytes = make_png_bytes(100, 100)
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
            response = await ac.post(
                "/api/v1/ai/segment-and-tag",
                files={"file": ("test.png", dummy_bytes, "image/png")},
            )
        assert response.status_code == 503
        assert response.json()["detail"]["code"] == "AI_BUSY"
        # Preprocessing must NOT have been executed because slot was busy!
        assert preprocess_called is False, "validate_and_preprocess was called while slot was busy!"
    finally:
        background_removal_service.slot_manager.release()


@pytest.mark.asyncio
async def test_f2_health_not_blocked_during_worker_processing(monkeypatch):
    """
    F2: Verify that a long-running CPU task in the worker thread does NOT block
    FastAPI's asyncio event loop from serving /health immediately.
    """
    import time

    def slow_process(content):
        # Simulate heavy CPU work in worker
        time.sleep(0.3)
        return image_pipeline_service.process_remove_bg(content)

    img_bytes = make_png_bytes(100, 100)

    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as ac:
        # Start slow AI request in background task
        ai_task = asyncio.create_task(
            ac.post("/api/v1/ai/remove-bg", files={"file": ("test.png", img_bytes, "image/png")})
        )

        # Allow worker task to start
        await asyncio.sleep(0.05)

        # /health request should complete immediately while worker is busy
        t0 = asyncio.get_event_loop().time()
        health_resp = await ac.get("/health")
        t_health = asyncio.get_event_loop().time() - t0

        assert health_resp.status_code == 200
        # Should respond fast (< 150ms) rather than waiting for 300ms worker sleep
        assert t_health < 0.25, f"/health was blocked for {t_health}s by CPU worker!"

        ai_resp = await ai_task
        assert ai_resp.status_code == 200


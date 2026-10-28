import io
import logging
import asyncio
import threading
from typing import Any, Dict, Optional, Callable
from PIL import Image

from app.core.config import settings
from app.core.exceptions import AIException

logger = logging.getLogger(__name__)


class InferenceSlotManager:
    """
    Manages process-level inference slot to limit concurrent ONNX inference to 1.
    """
    def __init__(self):
        self._busy = False
        self._lock = threading.Lock()

    def try_acquire(self) -> bool:
        with self._lock:
            if self._busy:
                return False
            self._busy = True
            return True

    def release(self) -> None:
        with self._lock:
            self._busy = False

    @property
    def is_busy(self) -> bool:
        with self._lock:
            return self._busy


class BackgroundRemovalService:
    def __init__(self):
        self._session: Optional[Any] = None
        self._rembg: Optional[Any] = None
        self._rembg_available: bool = False
        self._ai_ready: bool = False
        self._model_name: str = settings.REMBG_MODEL
        self._init_error: Optional[str] = None
        self.slot_manager = InferenceSlotManager()

        try:
            import rembg
            self._rembg = rembg
            self._rembg_available = True
        except Exception as e:
            logger.warning(f"rembg module import failed: {e}")
            self._rembg_available = False

    def initialize(self) -> bool:
        """
        Loads the rembg session and runs a warmup inference once at startup.
        Safe to call during lifespan.
        """
        if not self._rembg_available:
            try:
                import rembg
                self._rembg = rembg
                self._rembg_available = True
            except Exception as e:
                logger.error(f"Cannot initialize rembg, import failed: {e}")
                self._ai_ready = False
                self._init_error = str(e)
                return False

        try:
            logger.info(f"Initializing rembg session with model '{self._model_name}'...")
            self._session = self._rembg.new_session(self._model_name)

            # Warmup with small 64x64 dummy image
            dummy = Image.new("RGB", (64, 64), (200, 200, 200))
            self._rembg.remove(dummy, session=self._session)

            self._ai_ready = True
            self._init_error = None
            logger.info(f"rembg model '{self._model_name}' initialized and warmed up successfully.")
            return True
        except Exception as e:
            logger.error(f"Failed to initialize and warm up rembg session: {e}")
            self._ai_ready = False
            self._init_error = str(e)
            return False

    def remove_background(self, image: Image.Image) -> Image.Image:
        """
        Synchronously removes background using the cached session.
        Never falls back to converting original image to RGBA.
        """
        if not self._ai_ready or self._session is None:
            raise AIException(
                status_code=503,
                code="AI_NOT_READY",
                message="AI 모델이 아직 준비되지 않았습니다. 잠시 후 다시 시도해 주세요.",
            )

        try:
            # rembg.remove with PIL Image and session
            result = self._rembg.remove(image, session=self._session)
            if not isinstance(result, Image.Image):
                result = Image.open(io.BytesIO(result))
            return result.convert("RGBA")
        except Exception as e:
            logger.error(f"rembg processing error: {e}")
            raise AIException(
                status_code=500,
                code="AI_PROCESSING_FAILED",
                message="배경 제거 처리에 실패했습니다. 다른 사진을 사용하거나 잠시 후 다시 시도해 주세요.",
            )

    async def execute_in_slot(self, fn: Callable[..., Any], *args: Any, **kwargs: Any) -> Any:
        """
        Executes CPU-bound inference in a threadpool worker with strict single-slot concurrency.
        The slot is only released after the worker thread finishes, preventing slot leak or race conditions.
        """
        if not self._ai_ready:
            raise AIException(
                status_code=503,
                code="AI_NOT_READY",
                message="AI 모델이 아직 준비되지 않았습니다. 잠시 후 다시 시도해 주세요.",
            )

        if not self.slot_manager.try_acquire():
            raise AIException(
                status_code=503,
                code="AI_BUSY",
                message="분석 요청이 많습니다. 잠시 후 다시 시도해 주세요.",
                headers={"Retry-After": "2"},
            )

        loop = asyncio.get_running_loop()

        def worker():
            try:
                return fn(*args, **kwargs)
            finally:
                self.slot_manager.release()

        return await loop.run_in_executor(None, worker)

    def get_health_status(self) -> Dict[str, Any]:
        return {
            "status": "healthy" if self._ai_ready else "degraded",
            "service": "smart-closet-ai-worker",
            "version": "2.0.0",
            "rembg_available": self._rembg_available,
            "ai_ready": self._ai_ready,
            "model": self._model_name,
        }


background_removal_service = BackgroundRemovalService()

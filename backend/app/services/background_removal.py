import io
import logging
from PIL import Image

logger = logging.getLogger(__name__)

class BackgroundRemovalService:
    def __init__(self):
        self._rembg_available = False
        try:
            import rembg
            self._rembg = rembg
            self._rembg_available = True
            logger.info("rembg successfully loaded.")
        except Exception as e:
            logger.warning(f"rembg not available, using fallback mode: {e}")

    def remove_background(self, image_bytes: bytes) -> bytes:
        """
        Removes image background using rembg U-Net model and returns PNG bytes with transparent alpha channel.
        Falls back to raw image if rembg fails or is unavailable.
        """
        if self._rembg_available:
            try:
                # rembg.remove returns transparent PNG bytes
                output_bytes = self._rembg.remove(image_bytes)
                return output_bytes
            except Exception as e:
                logger.error(f"Error during rembg processing: {e}")

        # Fallback: open image and convert to RGBA PNG
        try:
            img = Image.open(io.BytesIO(image_bytes))
            if img.mode != "RGBA":
                img = img.convert("RGBA")
            buf = io.BytesIO()
            img.save(buf, format="PNG")
            return buf.getvalue()
        except Exception as e:
            logger.error(f"Fallback image conversion failed: {e}")
            return image_bytes


background_removal_service = BackgroundRemovalService()

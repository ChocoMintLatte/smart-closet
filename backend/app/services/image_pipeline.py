import io
import base64
import logging
from typing import Tuple, Optional
from PIL import Image, ImageOps
import numpy as np

from app.core.config import settings
from app.core.exceptions import AIException
from app.schemas.ai import DetectedAttributes
from app.services.background_removal import background_removal_service
from app.services.vision_tagger import vision_tagger_service

logger = logging.getLogger(__name__)


class ImagePipelineService:
    def validate_and_preprocess(self, content: bytes) -> Tuple[Image.Image, Optional[Image.Image]]:
        """
        Validates uploaded file bytes and preprocesses the image:
        - Rejects empty, corrupted, and oversized files
        - Rejects unsupported formats (HEIC, animated/multi-frame, etc.)
        - Transposes EXIF orientation
        - Resizes down to max 1080px (no upscaling)
        - Preserves original alpha channel if present
        """
        if not content or len(content) == 0:
            raise AIException(
                status_code=400,
                code="INVALID_IMAGE",
                message="이미지 데이터가 비어 있습니다. 올바른 사진을 업로드해 주세요.",
            )

        if len(content) > settings.AI_MAX_FILE_SIZE:
            raise AIException(
                status_code=413,
                code="IMAGE_TOO_LARGE",
                message=f"이미지 파일 크기가 제한({settings.AI_MAX_FILE_SIZE // (1024*1024)}MB)을 초과했습니다.",
            )

        # Check for HEIC / HEIF magic bytes early
        if len(content) >= 12:
            header = content[:16]
            if (
                b"ftypheic" in header
                or b"ftypmif1" in header
                or b"ftypmsf1" in header
                or b"ftypheix" in header
                or b"ftyphevc" in header
            ):
                raise AIException(
                    status_code=415,
                    code="UNSUPPORTED_IMAGE",
                    message="HEIC 형식은 현재 지원하지 않습니다. JPEG, PNG, WebP 이미지를 사용해 주세요.",
                )

        Image.MAX_IMAGE_PIXELS = settings.AI_MAX_PIXELS
        try:
            img = Image.open(io.BytesIO(content))
        except Image.DecompressionBombError:
            raise AIException(
                status_code=413,
                code="IMAGE_TOO_LARGE",
                message="이미지 해상도가 허용 범위를 초과했습니다.",
            )
        except Exception as e:
            logger.warning(f"Image open failed: {e}")
            raise AIException(
                status_code=400,
                code="INVALID_IMAGE",
                message="유효하지 않거나 손상된 이미지 파일입니다.",
            )

        fmt = (img.format or "").upper()
        if fmt in ("HEIF", "HEIC", "AVIF"):
            raise AIException(
                status_code=415,
                code="UNSUPPORTED_IMAGE",
                message="HEIC 형식은 현재 지원하지 않습니다. JPEG, PNG, WebP 이미지를 사용해 주세요.",
            )

        if fmt not in ("JPEG", "PNG", "WEBP"):
            raise AIException(
                status_code=415,
                code="UNSUPPORTED_IMAGE",
                message=f"지원하지 않는 이미지 형식입니다 ({fmt}). JPEG, PNG, WebP 이미지를 사용해 주세요.",
            )

        # Disallow animated / multi-frame images
        if getattr(img, "is_animated", False) or getattr(img, "n_frames", 1) > 1:
            raise AIException(
                status_code=415,
                code="UNSUPPORTED_IMAGE",
                message="애니메이션 이미지는 지원하지 않습니다. 정지 이미지를 사용해 주세요.",
            )

        # Check dimensions and pixel count BEFORE calling img.load() to avoid allocating pixel buffer
        w, h = img.size
        if w <= 0 or h <= 0:
            raise AIException(
                status_code=400,
                code="INVALID_IMAGE",
                message="유효하지 않은 이미지 크기입니다.",
            )

        if w * h > settings.AI_MAX_PIXELS or w > settings.AI_MAX_DIMENSION or h > settings.AI_MAX_DIMENSION:
            raise AIException(
                status_code=413,
                code="IMAGE_TOO_LARGE",
                message="이미지 해상도가 허용 범위를 초과했습니다.",
            )

        try:
            img.load()
        except Image.DecompressionBombError:
            raise AIException(
                status_code=413,
                code="IMAGE_TOO_LARGE",
                message="이미지 해상도가 허용 범위를 초과했습니다.",
            )
        except Exception as e:
            logger.warning(f"Image load failed: {e}")
            raise AIException(
                status_code=400,
                code="INVALID_IMAGE",
                message="유효하지 않거나 손상된 이미지 파일입니다.",
            )

        # EXIF orientation correction
        try:
            img = ImageOps.exif_transpose(img)
        except Exception:
            pass

        # Check if original image has alpha channel
        orig_alpha = None
        if img.mode in ("RGBA", "LA") or (img.mode == "P" and "transparency" in img.info):
            rgba = img.convert("RGBA")
            orig_alpha = rgba.split()[-1]

        # Convert to RGB for model processing
        img_rgb = img.convert("RGB")

        # Downscale if longer edge exceeds 1080px (no upscaling)
        max_dim = max(img_rgb.width, img_rgb.height)
        if max_dim > 1080:
            scale = 1080.0 / max_dim
            new_w = max(1, int(round(img_rgb.width * scale)))
            new_h = max(1, int(round(img_rgb.height * scale)))
            img_rgb = img_rgb.resize((new_w, new_h), Image.Resampling.LANCZOS)
            if orig_alpha is not None:
                orig_alpha = orig_alpha.resize((new_w, new_h), Image.Resampling.LANCZOS)

        return img_rgb, orig_alpha

    def remove_background_and_validate(
        self,
        img_rgb: Image.Image,
        orig_alpha: Optional[Image.Image],
    ) -> Tuple[bytes, Image.Image]:
        """
        Applies rembg background removal, blends original transparency, validates foreground,
        and returns clean PNG bytes (stripped of metadata) along with the PIL RGBA image.
        """
        clean_img = background_removal_service.remove_background(img_rgb)

        # Synthesize original transparency if the source image had alpha
        if orig_alpha is not None:
            model_alpha = np.array(clean_img.split()[-1])
            orig_alpha_arr = np.array(orig_alpha)
            combined_alpha = np.minimum(model_alpha, orig_alpha_arr)
            clean_img.putalpha(Image.fromarray(combined_alpha.astype(np.uint8)))

        # Validate foreground pixel count (alpha >= 128)
        alpha_arr = np.array(clean_img.split()[-1])
        fg_count = int(np.sum(alpha_arr >= 128))
        if fg_count < settings.AI_MIN_FOREGROUND_PIXELS:
            raise AIException(
                status_code=422,
                code="NO_FOREGROUND",
                message="의류 전경을 감지할 수 없습니다. 옷이 잘 보이는 사진을 사용해 주세요.",
            )

        # Strip metadata by constructing a clean Image and encoding to PNG
        stripped_img = Image.new("RGBA", clean_img.size)
        stripped_img.paste(clean_img)

        buf = io.BytesIO()
        stripped_img.save(buf, format="PNG", optimize=True)
        clean_png_bytes = buf.getvalue()

        return clean_png_bytes, clean_img

    def process_segment_and_tag(self, content: bytes) -> Tuple[str, DetectedAttributes]:
        """
        Executes full CPU-bound pipeline inside worker thread:
        validation -> preprocessing -> rembg -> K-Means / BBox -> base64 encode.
        """
        img_rgb, orig_alpha = self.validate_and_preprocess(content)
        clean_png_bytes, clean_img = self.remove_background_and_validate(img_rgb, orig_alpha)
        clean_base64 = base64.b64encode(clean_png_bytes).decode("utf-8")
        detected = vision_tagger_service.analyze_garment_image(clean_img)
        return clean_base64, detected

    def process_remove_bg(self, content: bytes) -> bytes:
        """
        Executes background-removal-only pipeline inside worker thread.
        """
        img_rgb, orig_alpha = self.validate_and_preprocess(content)
        clean_png_bytes, _ = self.remove_background_and_validate(img_rgb, orig_alpha)
        return clean_png_bytes


image_pipeline_service = ImagePipelineService()

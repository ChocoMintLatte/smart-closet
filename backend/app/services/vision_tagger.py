import io
from typing import Tuple, Dict, Any
from PIL import Image
import numpy as np

from app.schemas.clothes import DetectedAttributes


COLOR_PALETTE = {
    "Black": (30, 30, 30),
    "White": (245, 245, 245),
    "Gray": (128, 128, 128),
    "Navy": (20, 30, 70),
    "Blue": (40, 100, 200),
    "SkyBlue": (135, 206, 235),
    "Beige": (225, 205, 170),
    "Brown": (120, 70, 40),
    "Khaki": (107, 122, 60),
    "Green": (34, 139, 34),
    "Red": (200, 40, 40),
    "Pink": (255, 182, 193),
    "Yellow": (255, 215, 0),
    "Charcoal": (60, 60, 65),
}


class VisionTaggerService:
    def extract_dominant_color(self, img: Image.Image) -> Tuple[str, str]:
        """
        Extracts dominant color from non-transparent foreground pixels.
        Returns (Color Name, Hex Code).
        """
        if img.mode != "RGBA":
            img = img.convert("RGBA")

        # Resize for fast color analysis
        small_img = img.resize((100, 100))
        data = np.array(small_img)

        # Mask out transparent background (Alpha < 50)
        alpha = data[:, :, 3]
        foreground_pixels = data[alpha > 50][:, :3]

        if len(foreground_pixels) == 0:
            return "White", "#FFFFFF"

        # Calculate mean RGB of foreground
        mean_rgb = foreground_pixels.mean(axis=0)
        r, g, b = int(mean_rgb[0]), int(mean_rgb[1]), int(mean_rgb[2])
        hex_code = f"#{r:02X}{g:02X}{b:02X}"

        # Find closest named color
        closest_color = "Black"
        min_dist = float("inf")

        for name, ref_rgb in COLOR_PALETTE.items():
            dist = (
                (r - ref_rgb[0]) ** 2 +
                (g - ref_rgb[1]) ** 2 +
                (b - ref_rgb[2]) ** 2
            )
            if dist < min_dist:
                min_dist = dist
                closest_color = name

        return closest_color, hex_code

    def estimate_category_by_geometry(self, width: int, height: int) -> Tuple[str, str]:
        """
        Heuristic classification based on garment bounding box / aspect ratio.
        Can be upgraded to YOLOv8-clothing or Fashion-CLIP.
        """
        ratio = height / max(width, 1)
        if ratio > 1.6:
            return "하의", "슬랙스/팬츠"
        elif 0.8 <= ratio <= 1.4:
            return "상의", "티셔츠/셔츠"
        elif ratio < 0.8:
            return "신발", "스니커즈"
        else:
            return "아우터", "자켓/코트"

    def analyze_garment(self, image_bytes: bytes) -> DetectedAttributes:
        """
        Analyzes the uploaded clothing image and returns automatically detected attributes.
        """
        try:
            img = Image.open(io.BytesIO(image_bytes))
            color_name, hex_code = self.extract_dominant_color(img)
            category, sub_category = self.estimate_category_by_geometry(img.width, img.height)

            # Heuristic season based on color & category
            season = "사계절"
            if color_name in ["Navy", "Black", "Charcoal", "Brown"] and category == "아우터":
                season = "겨울"
            elif color_name in ["Beige", "SkyBlue", "White", "Pink"]:
                season = "봄/여름"
            elif color_name in ["Khaki", "Brown"]:
                season = "가을"

            return DetectedAttributes(
                category=category,
                sub_category=sub_category,
                color=color_name,
                color_hex=hex_code,
                season=season,
                pattern="단색",
                confidence=0.85,
            )
        except Exception:
            return DetectedAttributes(
                category="상의",
                sub_category="티셔츠",
                color="Black",
                color_hex="#000000",
                season="사계절",
                pattern="단색",
                confidence=0.5,
            )


vision_tagger_service = VisionTaggerService()

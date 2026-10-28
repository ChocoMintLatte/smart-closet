import io
import logging
from typing import Tuple, Optional
from PIL import Image
import numpy as np

from app.core.config import settings
from app.core.exceptions import AIException
from app.schemas.clothes import DetectedAttributes

logger = logging.getLogger(__name__)

# Exact 12 colors and order specified in WEEK4_DESIGN.md section 4.3
PALETTE_ORDER = [
    "Black",
    "White",
    "Gray",
    "Navy",
    "Blue",
    "Beige",
    "Brown",
    "Khaki",
    "Green",
    "Red",
    "Pink",
    "Yellow",
]

COLOR_PALETTE = {
    "Black": (30, 30, 30),      # #1E1E1E
    "White": (245, 245, 245),   # #F5F5F5
    "Gray": (128, 128, 128),    # #808080
    "Navy": (20, 30, 70),       # #141E46
    "Blue": (40, 100, 200),     # #2864C8
    "Beige": (225, 205, 170),   # #E1CDAA
    "Brown": (120, 70, 40),     # #784628
    "Khaki": (107, 122, 60),    # #6B7A3C
    "Green": (34, 139, 34),     # #228B22
    "Red": (200, 40, 40),       # #C82828
    "Pink": (255, 182, 193),    # #FFB6C1
    "Yellow": (255, 215, 0),    # #FFD700
}


def get_nearest_color_name(r: int, g: int, b: int) -> str:
    """
    Finds the closest named color in the 12-color palette using Euclidean RGB distance.
    Ties are broken in the exact order specified by PALETTE_ORDER.
    """
    best_name = PALETTE_ORDER[0]
    min_dist = float("inf")
    for name in PALETTE_ORDER:
        ref_r, ref_g, ref_b = COLOR_PALETTE[name]
        dist = (r - ref_r) ** 2 + (g - ref_g) ** 2 + (b - ref_b) ** 2
        if dist < min_dist:
            min_dist = dist
            best_name = name
    return best_name


class VisionTaggerService:
    def extract_dominant_color(self, img_rgba: Image.Image) -> Tuple[str, str]:
        """
        Extracts dominant color from non-transparent foreground pixels (alpha >= 128) using K-Means.
        Returns (Color Name, Hex Code).
        """
        data = np.array(img_rgba)
        alpha = data[:, :, 3]
        fg_pixels = data[alpha >= 128][:, :3]

        if len(fg_pixels) < settings.AI_MIN_FOREGROUND_PIXELS:
            raise AIException(
                status_code=422,
                code="NO_FOREGROUND",
                message="의류 전경을 감지할 수 없습니다. 옷이 잘 보이는 사진을 사용해 주세요.",
            )

        # Sample at most 10,000 pixels with fixed seed to avoid background mixing and speed up K-Means
        if len(fg_pixels) > 10000:
            rng = np.random.RandomState(42)
            indices = rng.choice(len(fg_pixels), size=10000, replace=False)
            samples = fg_pixels[indices]
        else:
            samples = fg_pixels

        unique_colors = np.unique(samples, axis=0)
        k = min(3, len(unique_colors))
        if k <= 1:
            mean_rgb = np.mean(samples, axis=0)
            r = int(round(np.clip(mean_rgb[0], 0, 255)))
            g = int(round(np.clip(mean_rgb[1], 0, 255)))
            b = int(round(np.clip(mean_rgb[2], 0, 255)))
            hex_code = f"#{r:02X}{g:02X}{b:02X}"
            color_name = get_nearest_color_name(r, g, b)
            return color_name, hex_code

        # NumPy K-Means with fixed seed, max 20 iterations, center delta < 1 threshold
        rng = np.random.RandomState(42)
        init_idx = rng.choice(len(samples), size=k, replace=False)
        centers = samples[init_idx].astype(np.float64)

        for _ in range(20):
            # dists: (N, K)
            dists = np.sum((samples[:, np.newaxis, :] - centers[np.newaxis, :, :]) ** 2, axis=2)
            labels = np.argmin(dists, axis=1)

            new_centers = np.empty_like(centers)
            converged = True
            for i in range(k):
                cluster_points = samples[labels == i]
                if len(cluster_points) == 0:
                    new_centers[i] = centers[i]
                else:
                    new_centers[i] = np.mean(cluster_points, axis=0)

                if np.linalg.norm(new_centers[i] - centers[i]) >= 1.0:
                    converged = False

            centers = new_centers
            if converged:
                break

        # Count cluster assignments
        counts = np.bincount(labels, minlength=k)
        clusters = []
        for i in range(k):
            c_rgb = (
                int(round(np.clip(centers[i][0], 0, 255))),
                int(round(np.clip(centers[i][1], 0, 255))),
                int(round(np.clip(centers[i][2], 0, 255))),
            )
            clusters.append((counts[i], c_rgb))

        # Sort: largest cluster first; if tied, sort by center RGB lexicographically
        clusters.sort(key=lambda item: (-item[0], item[1][0], item[1][1], item[1][2]))
        _, (best_r, best_g, best_b) = clusters[0]

        hex_code = f"#{best_r:02X}{best_g:02X}{best_b:02X}"
        color_name = get_nearest_color_name(best_r, best_g, best_b)
        return color_name, hex_code

    def estimate_category_by_foreground_bbox(self, img_rgba: Image.Image) -> Tuple[Optional[str], str]:
        """
        Suggests category based on foreground (alpha >= 128) bounding box aspect ratio:
        - 0.8 <= height/width <= 1.4: "상의"
        - height/width > 1.6: "하의"
        - other aspect ratios: None
        Returns (category, category_source).
        """
        data = np.array(img_rgba)
        alpha = data[:, :, 3]
        y_indices, x_indices = np.where(alpha >= 128)

        if len(y_indices) == 0:
            return None, "unavailable"

        min_y, max_y = np.min(y_indices), np.max(y_indices)
        min_x, max_x = np.min(x_indices), np.max(x_indices)

        bbox_w = max(1, max_x - min_x + 1)
        bbox_h = max(1, max_y - min_y + 1)
        ratio = bbox_h / bbox_w

        if 0.8 <= ratio <= 1.4:
            return "상의", "heuristic"
        elif ratio > 1.6:
            return "하의", "heuristic"
        else:
            return None, "unavailable"

    def analyze_garment_image(self, clean_img: Image.Image) -> DetectedAttributes:
        """
        Analyzes clean foreground RGBA image:
        - Dominant color via K-Means
        - Category suggestion via foreground bbox
        - sub_category, season, pattern are set to None
        - confidence is 0.0 (uncalibrated)
        """
        if clean_img.mode != "RGBA":
            clean_img = clean_img.convert("RGBA")

        color_name, hex_code = self.extract_dominant_color(clean_img)
        category, category_source = self.estimate_category_by_foreground_bbox(clean_img)

        return DetectedAttributes(
            category=category,
            sub_category=None,
            color=color_name,
            color_hex=hex_code,
            season=None,
            pattern=None,
            confidence=0.0,
            category_source=category_source,
        )

    def analyze_garment(self, image_bytes: bytes) -> DetectedAttributes:
        """
        Backwards-compatible helper taking image bytes.
        """
        img = Image.open(io.BytesIO(image_bytes))
        return self.analyze_garment_image(img)


vision_tagger_service = VisionTaggerService()

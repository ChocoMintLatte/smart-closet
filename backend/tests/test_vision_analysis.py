import io
import base64
import pytest
from PIL import Image, ImageDraw
import numpy as np

from app.services.vision_tagger import vision_tagger_service, COLOR_PALETTE, PALETTE_ORDER
from app.services.image_pipeline import image_pipeline_service
from app.services.background_removal import background_removal_service
from app.core.exceptions import AIException


def create_rgba_image(size=(100, 100), bg_rgba=(0, 0, 0, 0)):
    return Image.new("RGBA", size, bg_rgba)


def test_transparent_background_rgb_ignored():
    # Background has bright Green (0, 255, 0, 0) but alpha is 0
    # Foreground is a Red rectangle with alpha 255
    arr = np.zeros((100, 100, 4), dtype=np.uint8)
    arr[:, :] = [0, 255, 0, 0]  # Fully transparent green background
    arr[20:80, 20:80] = [200, 40, 40, 255]  # Opaque Red foreground

    img = Image.fromarray(arr, "RGBA")
    color_name, hex_code = vision_tagger_service.extract_dominant_color(img)

    assert color_name == "Red"
    assert hex_code == "#C82828"


def test_monochrome_red():
    # Solid red foreground with transparent border
    arr = np.zeros((100, 100, 4), dtype=np.uint8)
    arr[10:90, 10:90] = [200, 40, 40, 255]

    img = Image.fromarray(arr, "RGBA")
    color_name, hex_code = vision_tagger_service.extract_dominant_color(img)

    assert color_name == "Red"
    assert hex_code == "#C82828"


def test_monochrome_navy():
    # Solid navy foreground
    arr = np.zeros((100, 100, 4), dtype=np.uint8)
    arr[10:90, 10:90] = [20, 30, 70, 255]

    img = Image.fromarray(arr, "RGBA")
    color_name, hex_code = vision_tagger_service.extract_dominant_color(img)

    assert color_name == "Navy"
    assert hex_code == "#141E46"


def test_multicolor_red_70_blue_30_not_purple_mean():
    # 70% Red, 30% Blue.
    # A simple average would yield a muddy purple/gray ((200*0.7 + 40*0.3, ...)),
    # but K-Means dominant cluster must pick Red!
    arr = np.zeros((100, 100, 4), dtype=np.uint8)
    # 70 rows red (7000 pixels)
    arr[0:70, :] = [200, 40, 40, 255]
    # 30 rows blue (3000 pixels)
    arr[70:100, :] = [40, 100, 200, 255]

    img = Image.fromarray(arr, "RGBA")
    color_name, hex_code = vision_tagger_service.extract_dominant_color(img)

    assert color_name == "Red"
    # Hex should be close to Red center, not purple
    r = int(hex_code[1:3], 16)
    b = int(hex_code[5:7], 16)
    assert r > 150
    assert b < 80


def test_fixed_seed_reproducibility():
    # Generate noisy foreground
    rng = np.random.RandomState(1234)
    arr = np.zeros((150, 150, 4), dtype=np.uint8)
    random_colors = rng.randint(0, 256, size=(100, 100, 3), dtype=np.uint8)
    arr[25:125, 25:125, :3] = random_colors
    arr[25:125, 25:125, 3] = 255

    img = Image.fromarray(arr, "RGBA")
    color1, hex1 = vision_tagger_service.extract_dominant_color(img)
    color2, hex2 = vision_tagger_service.extract_dominant_color(img)

    assert color1 == color2
    assert hex1 == hex2


def test_bbox_heuristic_top():
    # Foreground with aspect ratio 1.0 (h/w = 60/60 = 1.0) -> '상의'
    arr = np.zeros((200, 200, 4), dtype=np.uint8)
    arr[20:80, 50:110] = [200, 40, 40, 255]  # h=60, w=60, ratio=1.0

    img = Image.fromarray(arr, "RGBA")
    category, source = vision_tagger_service.estimate_category_by_foreground_bbox(img)

    assert category == "상의"
    assert source == "heuristic"


def test_bbox_heuristic_bottom():
    # Foreground with aspect ratio 2.0 (h/w = 120/60 = 2.0) -> '하의'
    arr = np.zeros((200, 200, 4), dtype=np.uint8)
    arr[20:140, 50:110] = [200, 40, 40, 255]  # h=120, w=60, ratio=2.0

    img = Image.fromarray(arr, "RGBA")
    category, source = vision_tagger_service.estimate_category_by_foreground_bbox(img)

    assert category == "하의"
    assert source == "heuristic"


def test_bbox_heuristic_margin_invariant():
    # Adding padding around the foreground does NOT change the foreground bbox ratio!
    # Image 1: 150x150, foreground [30:90, 30:90] (h=60, w=60)
    arr1 = np.zeros((150, 150, 4), dtype=np.uint8)
    arr1[30:90, 30:90] = [200, 40, 40, 255]
    img1 = Image.fromarray(arr1, "RGBA")

    # Image 2: 300x300 (extra padding), same foreground size [100:160, 50:110] (h=60, w=60)
    arr2 = np.zeros((300, 300, 4), dtype=np.uint8)
    arr2[100:160, 50:110] = [200, 40, 40, 255]
    img2 = Image.fromarray(arr2, "RGBA")

    cat1, src1 = vision_tagger_service.estimate_category_by_foreground_bbox(img1)
    cat2, src2 = vision_tagger_service.estimate_category_by_foreground_bbox(img2)

    assert cat1 == cat2 == "상의"
    assert src1 == src2 == "heuristic"


def test_bbox_heuristic_unclassified():
    # Ratio < 0.8 (wide rectangle, e.g. h=30, w=100, ratio=0.3) -> None
    arr = np.zeros((200, 200, 4), dtype=np.uint8)
    arr[50:80, 20:120] = [200, 40, 40, 255]  # h=30, w=100
    img = Image.fromarray(arr, "RGBA")

    cat, src = vision_tagger_service.estimate_category_by_foreground_bbox(img)
    assert cat is None
    assert src == "unavailable"


def test_detected_attributes_contract():
    # Verify DetectedAttributes contract fields: confidence=0.0, season=None, sub_category=None, pattern=None
    arr = np.zeros((100, 100, 4), dtype=np.uint8)
    arr[20:80, 20:80] = [20, 30, 70, 255]
    img = Image.fromarray(arr, "RGBA")

    attrs = vision_tagger_service.analyze_garment_image(img)
    assert attrs.confidence == 0.0
    assert attrs.season is None
    assert attrs.sub_category is None
    assert attrs.pattern is None
    assert attrs.category == "상의"
    assert attrs.category_source == "heuristic"
    assert attrs.color == "Navy"
    assert attrs.color_hex == "#141E46"


def test_real_rembg_model_smoke():
    # Smoke test using the actual loaded rembg session
    background_removal_service.initialize()
    assert background_removal_service._ai_ready is True

    # Create realistic test image: blue garment shape with white background
    img = Image.new("RGB", (300, 300), (240, 240, 240))
    draw = ImageDraw.Draw(img)
    # Body
    draw.rectangle([80, 80, 220, 260], fill=(40, 100, 200))
    # Sleeves
    draw.polygon([(80, 80), (40, 140), (70, 150), (80, 110)], fill=(40, 100, 200))
    draw.polygon([(220, 80), (260, 140), (230, 150), (220, 110)], fill=(40, 100, 200))

    clean_png_bytes, clean_img = image_pipeline_service.remove_background_and_validate(img, None)

    # Validate output PNG format and signature
    assert clean_png_bytes.startswith(b"\x89PNG\r\n\x1a\n")
    assert clean_img.mode == "RGBA"

    # Validate transparency: both transparent and opaque pixels exist
    alpha = np.array(clean_img)[:, :, 3]
    assert np.any(alpha == 0)
    assert np.any(alpha >= 128)

    # Analyze attributes
    attrs = vision_tagger_service.analyze_garment_image(clean_img)
    assert attrs.color == "Blue"
    assert attrs.color_hex.startswith("#")
    assert attrs.category in ("상의", "하의", None)

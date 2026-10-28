import io
import sys
import time
import statistics
from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent.parent / "backend"))

from app.core.config import settings
from app.services.background_removal import background_removal_service
from app.services.image_pipeline import image_pipeline_service
from app.services.vision_tagger import vision_tagger_service


def generate_benchmark_dataset():
    """
    Generates 12 diverse test images covering tops, bottoms, outer, shoes, dress, accessory,
    light/dark colors, patterns, and plain/complex backgrounds.
    """
    images = []

    # 1. White T-shirt (top, light, plain background)
    img1 = Image.new("RGB", (400, 400), (200, 200, 200))
    d1 = ImageDraw.Draw(img1)
    d1.rectangle([120, 100, 280, 260], fill=(245, 245, 245))  # w=160, h=160 (ratio=1.0)
    images.append(("01_white_tshirt", "상의", "White", img1))

    # 2. Black Denim Pants (bottom, dark, plain background)
    img2 = Image.new("RGB", (400, 500), (220, 220, 220))
    d2 = ImageDraw.Draw(img2)
    d2.rectangle([150, 60, 250, 420], fill=(30, 30, 30))  # w=100, h=360 (ratio=3.6)
    images.append(("02_black_pants", "하의", "Black", img2))

    # 3. Navy Outer (outer, navy, plain background)
    img3 = Image.new("RGB", (400, 400), (240, 240, 240))
    d3 = ImageDraw.Draw(img3)
    d3.rectangle([110, 80, 290, 280], fill=(20, 30, 70))  # w=180, h=200 (ratio=1.11)
    images.append(("03_navy_outer", "아우터", "Navy", img3))

    # 4. Red Hoodie (top, bright red, complex textured background)
    img4 = Image.new("RGB", (400, 400))
    # Checkerboard background
    for x in range(0, 400, 20):
        for y in range(0, 400, 20):
            c = (210, 210, 210) if (x//20 + y//20) % 2 == 0 else (230, 230, 230)
            img4.paste(c, [x, y, x+20, y+20])
    d4 = ImageDraw.Draw(img4)
    d4.rectangle([120, 100, 280, 280], fill=(200, 40, 40))  # w=160, h=180 (ratio=1.125)
    images.append(("04_red_hoodie", "상의", "Red", img4))

    # 5. Beige Slacks (bottom, beige, complex background)
    img5 = Image.new("RGB", (400, 500), (180, 190, 200))
    d5 = ImageDraw.Draw(img5)
    d5.rectangle([140, 50, 260, 430], fill=(225, 205, 170))  # w=120, h=380 (ratio=3.16)
    images.append(("05_beige_slacks", "하의", "Beige", img5))

    # 6. Green Dress (dress, green, plain background)
    img6 = Image.new("RGB", (400, 500), (245, 245, 245))
    d6 = ImageDraw.Draw(img6)
    d6.polygon([(200, 60), (140, 200), (100, 440), (300, 440), (260, 200)], fill=(34, 139, 34))
    images.append(("06_green_dress", "원피스", "Green", img6))

    # 7. Blue Sneakers (shoes, ratio < 0.8)
    img7 = Image.new("RGB", (400, 300), (230, 230, 230))
    d7 = ImageDraw.Draw(img7)
    d7.rectangle([80, 120, 320, 220], fill=(40, 100, 200))  # w=240, h=100 (ratio=0.41)
    images.append(("07_blue_shoes", "신발", "Blue", img7))

    # 8. Brown Jacket (outer, brown, textured background)
    img8 = Image.new("RGB", (400, 400), (210, 220, 210))
    d8 = ImageDraw.Draw(img8)
    d8.rectangle([100, 80, 300, 300], fill=(120, 70, 40))  # w=200, h=220 (ratio=1.1)
    images.append(("08_brown_jacket", "아우터", "Brown", img8))

    # 9. Pink Cap / Accessory (accessory, ratio < 0.8)
    img9 = Image.new("RGB", (400, 300), (240, 240, 240))
    d9 = ImageDraw.Draw(img9)
    d9.ellipse([100, 80, 300, 200], fill=(255, 182, 193))  # w=200, h=120 (ratio=0.6)
    images.append(("09_pink_cap", "액세서리", "Pink", img9))

    # 10. Yellow Cardigan (top, yellow, striped background)
    img10 = Image.new("RGB", (400, 400), (220, 225, 230))
    d10 = ImageDraw.Draw(img10)
    for y in range(0, 400, 30):
        d10.line([(0, y), (400, y)], fill=(200, 205, 210), width=3)
    d10.rectangle([110, 90, 290, 270], fill=(255, 215, 0))  # w=180, h=180 (ratio=1.0)
    images.append(("10_yellow_cardigan", "상의", "Yellow", img10))

    # 11. Khaki Shorts (bottom, khaki, plain background)
    img11 = Image.new("RGB", (400, 400), (235, 235, 235))
    d11 = ImageDraw.Draw(img11)
    d11.rectangle([120, 100, 280, 320], fill=(107, 122, 60))  # w=160, h=220 (ratio=1.375 -> 상의/하의 경계)
    images.append(("11_khaki_shorts", "하의", "Khaki", img11))

    # 12. Gray Coat (outer, gray, complex gradient background)
    img12 = Image.new("RGB", (400, 500))
    for y in range(500):
        c = int(210 + (40 * y / 500))
        img12.paste((c, c, c), [0, y, 400, y+1])
    d12 = ImageDraw.Draw(img12)
    d12.rectangle([110, 60, 290, 420], fill=(128, 128, 128))  # w=180, h=360 (ratio=2.0)
    images.append(("12_gray_coat", "아우터", "Gray", img12))

    return images


def run_benchmark():
    print("=" * 70)
    print(" [*] Smart Closet Week 4 AI Pipeline & Performance Benchmark")
    print("=" * 70)

    # 1. Warmup and initialization timing
    t0 = time.perf_counter()
    init_success = background_removal_service.initialize()
    t1 = time.perf_counter()
    init_time = t1 - t0
    print(f"\n[1] Initialization: Success={init_success}, Time={init_time*1000:.1f}ms")

    # 2. Benchmark runs: 12 images x 3 runs = 36 total inferences
    images = generate_benchmark_dataset()
    print(f"\n[2] Executing 36 inferences (12 clothing images x 3 runs each)...")

    results = []
    total_latencies = []
    prep_latencies = []
    infer_latencies = []
    kmeans_latencies = []
    encode_latencies = []

    for name, expected_cat, expected_color, img in images:
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=90)
        content = buf.getvalue()

        img_runs = []
        for run_idx in range(3):
            t_start = time.perf_counter()

            # Preprocess
            t_prep_0 = time.perf_counter()
            img_rgb, orig_alpha = image_pipeline_service.validate_and_preprocess(content)
            t_prep_1 = time.perf_counter()

            # Rembg Inference
            t_inf_0 = time.perf_counter()
            clean_png_bytes, clean_img = image_pipeline_service.remove_background_and_validate(img_rgb, orig_alpha)
            t_inf_1 = time.perf_counter()

            # Vision Tagging (K-Means & bbox)
            t_km_0 = time.perf_counter()
            attrs = vision_tagger_service.analyze_garment_image(clean_img)
            t_km_1 = time.perf_counter()

            t_end = time.perf_counter()

            total_ms = (t_end - t_start) * 1000
            prep_ms = (t_prep_1 - t_prep_0) * 1000
            inf_ms = (t_inf_1 - t_inf_0) * 1000
            km_ms = (t_km_1 - t_km_0) * 1000

            total_latencies.append(total_ms)
            prep_latencies.append(prep_ms)
            infer_latencies.append(inf_ms)
            kmeans_latencies.append(km_ms)

            img_runs.append({
                "total_ms": total_ms,
                "inf_ms": inf_ms,
                "color": attrs.color,
                "color_hex": attrs.color_hex,
                "category": attrs.category,
                "source": attrs.category_source,
            })

        avg_total = statistics.mean([r["total_ms"] for r in img_runs])
        avg_inf = statistics.mean([r["inf_ms"] for r in img_runs])
        last_attrs = img_runs[-1]

        # Check background removal quality: alpha has both transparent and opaque
        clean_arr = np.array(clean_img)
        alpha = clean_arr[:, :, 3]
        has_transparency = bool(np.any(alpha == 0))
        fg_pixels = int(np.sum(alpha >= 128))
        quality_ok = has_transparency and fg_pixels >= 32

        results.append({
            "name": name,
            "expected_cat": expected_cat,
            "detected_cat": last_attrs["category"],
            "cat_source": last_attrs["source"],
            "expected_color": expected_color,
            "detected_color": last_attrs["color"],
            "detected_hex": last_attrs["color_hex"],
            "avg_total_ms": avg_total,
            "avg_inf_ms": avg_inf,
            "fg_pixels": fg_pixels,
            "quality_ok": quality_ok,
        })
        print(f"  - {name:<20}: {avg_total:.1f}ms (inf: {avg_inf:.1f}ms) | Color: {last_attrs['color']:<7} ({last_attrs['color_hex']}) | Cat: {str(last_attrs['category']):<5} | OK: {quality_ok}")

    # 3. Overall Statistics
    total_sorted = sorted(total_latencies)
    p50 = statistics.median(total_sorted)
    p95_idx = int(round(0.95 * (len(total_sorted) - 1)))
    p95 = total_sorted[p95_idx]
    p_min = min(total_sorted)
    p_max = max(total_sorted)
    p_mean = statistics.mean(total_sorted)

    print("\n" + "=" * 70)
    print(" [3] Performance Summary (36 Inferences)")
    print("=" * 70)
    print(f" - Min Latency      : {p_min:.1f} ms")
    print(f" - p50 (Median)     : {p50:.1f} ms")
    print(f" - p95 Latency      : {p95:.1f} ms")
    print(f" - Max Latency      : {p_max:.1f} ms")
    print(f" - Mean Latency     : {p_mean:.1f} ms")
    print(f" - Avg Preprocess   : {statistics.mean(prep_latencies):.1f} ms")
    print(f" - Avg Inference    : {statistics.mean(infer_latencies):.1f} ms")
    print(f" - Avg K-Means+BBox : {statistics.mean(kmeans_latencies):.1f} ms")
    print(f" - Target <= 3,000ms: {'PASS' if p95 <= 3000 else 'FAIL (Exceeds 3000ms target)'}")
    print("=" * 70)

    # 4. Accuracy / Agreement
    color_correct = sum(1 for r in results if r["detected_color"] == r["expected_color"])
    quality_passed = sum(1 for r in results if r["quality_ok"])
    print(f"\n [4] Quality Metrics:")
    print(f" - Background Removal Valid : {quality_passed}/12 ({quality_passed/12*100:.1f}%)")
    print(f" - Dominant Color Agreement : {color_correct}/12 ({color_correct/12*100:.1f}%)")

    return {
        "init_time_ms": init_time * 1000,
        "p50_ms": p50,
        "p95_ms": p95,
        "min_ms": p_min,
        "max_ms": p_max,
        "mean_ms": p_mean,
        "avg_prep_ms": statistics.mean(prep_latencies),
        "avg_inf_ms": statistics.mean(infer_latencies),
        "avg_kmeans_ms": statistics.mean(kmeans_latencies),
        "quality_passed": quality_passed,
        "color_correct": color_correct,
        "results": results,
    }


if __name__ == "__main__":
    run_benchmark()

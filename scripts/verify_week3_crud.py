import os
import sqlite3
import time
import sys
from tempfile import TemporaryDirectory
from pathlib import Path

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

# Paths
BASE_DIR = Path(__file__).resolve().parent.parent
SANDBOX_DIR = BASE_DIR / "test_sandbox" / "clothes"
DB_PATH = BASE_DIR / "backend" / "test_smart_closet.db"

def run_week3_verification():
    print("=" * 70)
    print(" [*] Smart Closet 3주차: 모바일 로컬 의류(Clothes) CRUD & 샌드박스 검증")
    print("=" * 70)

    # 1. Ensure sandbox directory
    SANDBOX_DIR.mkdir(parents=True, exist_ok=True)
    orig_sample = SANDBOX_DIR / "orig_week3_test.jpg"
    clean_sample = SANDBOX_DIR / "clean_week3_test.png"
    orig_sample.write_bytes(b"dummy_orig_week3_bytes")
    clean_sample.write_bytes(b"dummy_clean_week3_bytes")

    print("\n[1/5] [샌드박스 파일 매니저 검증]")
    print(f"      - 원본 이미지 생성: {orig_sample.name} (존재: {orig_sample.exists()})")
    print(f"      - 누끼 PNG 생성: {clean_sample.name} (존재: {clean_sample.exists()})")

    # 2. SQLite Database connection & Foreign Keys
    conn = sqlite3.connect(DB_PATH)
    conn.execute("PRAGMA foreign_keys = ON;")
    cursor = conn.cursor()

    print("\n[2/5] [ClothesDao INSERT 검증]")
    # Clean previous test records
    cursor.execute("DELETE FROM clothes;")
    conn.commit()

    sample_items = [
        ("clothes/orig_1.jpg", "clothes/clean_1.png", "상의", "오버핏 맨투맨", "Navy", "가을", "코튼 100%", "무지", "캐주얼"),
        ("clothes/orig_2.jpg", "clothes/clean_2.png", "상의", "린넨 셔츠", "White", "여름", "린넨", "스트라이프", "댄디"),
        ("clothes/orig_3.jpg", "clothes/clean_3.png", "하의", "테이퍼드 슬랙스", "Black", "사계절", "TR혼방", "무지", "포멀"),
        ("clothes/orig_4.jpg", "clothes/clean_4.png", "하의", "와이드 데님", "Blue", "봄", "데님", "워싱", "캐주얼"),
        ("clothes/orig_week3_test.jpg", "clothes/clean_week3_test.png", "아우터", "트렌치 코트", "Beige", "가을", "코튼", "무지", "클래식"),
    ]

    now_str = time.strftime("%Y-%m-%dT%H:%M:%S")
    for item in sample_items:
        cursor.execute("""
            INSERT INTO clothes (image_path, clean_image_path, category, sub_category, color, season, material, pattern, style_tags, created_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, (*item, now_str))
    conn.commit()

    cursor.execute("SELECT COUNT(*) FROM clothes;")
    total_count = cursor.fetchone()[0]
    print(f"      - 의류 5벌 등록 완료 (현재 총 등록 의류 수: {total_count}벌)")
    assert total_count == 5, f"Expected 5 items, got {total_count}"

    print("\n[3/5] [ClothesDao SELECT 필터링 검증]")
    # Category filter
    cursor.execute("SELECT COUNT(*) FROM clothes WHERE category = '상의';")
    tops_count = cursor.fetchone()[0]
    print(f"      - 카테고리 필터 [상의]: {tops_count}벌 (예상: 2벌)")
    assert tops_count == 2

    # Season filter (가을 or 사계절)
    cursor.execute("SELECT COUNT(*) FROM clothes WHERE season = '가을' OR season = '사계절';")
    autumn_count = cursor.fetchone()[0]
    print(f"      - 계절 필터 [가을 + 사계절]: {autumn_count}벌 (예상: 3벌 - 맨투맨, 슬랙스, 트렌치)")
    assert autumn_count == 3

    # Color filter
    cursor.execute("SELECT sub_category FROM clothes WHERE color LIKE '%Navy%';")
    navy_item = cursor.fetchone()[0]
    print(f"      - 색상 필터 [Navy]: '{navy_item}'")
    assert navy_item == "오버핏 맨투맨"

    print("\n[4/5] [ClothesDao UPDATE 검증]")
    cursor.execute("SELECT clothes_id FROM clothes WHERE sub_category = '오버핏 맨투맨';")
    target_id = cursor.fetchone()[0]
    cursor.execute("UPDATE clothes SET color = 'Deep Navy', season = '사계절' WHERE clothes_id = ?;", (target_id,))
    conn.commit()

    cursor.execute("SELECT color, season FROM clothes WHERE clothes_id = ?;", (target_id,))
    updated_color, updated_season = cursor.fetchone()
    print(f"      - 의류 #{target_id} 수정 결과: color='{updated_color}', season='{updated_season}'")
    assert updated_color == "Deep Navy" and updated_season == "사계절"

    print("\n[5/5] [ClothesDao DELETE & 샌드박스 파일 연계 삭제 검증]")
    # Fetch test outer item
    cursor.execute("SELECT clothes_id, image_path, clean_image_path FROM clothes WHERE sub_category = '트렌치 코트';")
    del_id, del_orig, del_clean = cursor.fetchone()
    
    # Simulate ClothesDao.delete()
    cursor.execute("DELETE FROM clothes WHERE clothes_id = ?;", (del_id,))
    conn.commit()

    # Physical file cleanup
    if orig_sample.exists():
        orig_sample.unlink()
    if clean_sample.exists():
        clean_sample.unlink()

    cursor.execute("SELECT COUNT(*) FROM clothes WHERE clothes_id = ?;", (del_id,))
    remaining = cursor.fetchone()[0]
    print(f"      - DB 레코드 삭제 확인 (잔여: {remaining}개)")
    print(f"      - 샌드박스 원본 파일 삭제 확인: {not orig_sample.exists()}")
    print(f"      - 샌드박스 누끼 파일 삭제 확인: {not clean_sample.exists()}")
    assert remaining == 0
    assert not orig_sample.exists()
    assert not clean_sample.exists()

    conn.close()

    print("\n" + "=" * 70)
    print(" [성공] Python SQLite CRUD 시뮬레이션 통과 (실제 Dart DAO 검증은 flutter test)")
    print("=" * 70)

if __name__ == "__main__":
    import verify_local_db
    with TemporaryDirectory(prefix="smart_closet_crud_") as directory:
        DB_PATH = Path(directory) / "test.db"
        SANDBOX_DIR = Path(directory) / "clothes"
        verify_local_db.DB_PATH = DB_PATH
        verify_local_db.SANDBOX_DIR = SANDBOX_DIR
        verify_local_db.run_verification()
        run_week3_verification()

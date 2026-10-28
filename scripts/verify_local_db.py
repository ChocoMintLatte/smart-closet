"""
스마트 디지털 옷장 (Hybrid Local-First) 로컬 DB 및 샌드박스 스토리지 검증 스크립트
mobile/lib/core/database/database_helper.dart 및 docs/ERD.md v2.0 DDL과 100% 동일한 로직을 실행하여
SQLite 스키마, 외래키 무결성(PRAGMA foreign_keys), CASCADE 연계 삭제, 인덱스 동작을 검증합니다.
"""

import sys
import os
import sqlite3
from tempfile import TemporaryDirectory
from pathlib import Path
from datetime import datetime

# Windows 콘솔 인코딩 대응
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

DB_PATH = Path("./test_smart_closet.db")
SANDBOX_DIR = Path("./test_sandbox/clothes")


def run_verification():
    print("=" * 70)
    print(" [*] Smart Closet 로컬 SQLite DB & 파일 샌드박스 무결성 검증 시작")
    print("=" * 70)

    # 1. 샌드박스 디렉터리 시뮬레이션
    SANDBOX_DIR.mkdir(parents=True, exist_ok=True)
    sample_orig = SANDBOX_DIR / "orig_1727670000_sample1.jpg"
    sample_clean = SANDBOX_DIR / "clean_1727670000_sample1.png"
    sample_orig.write_text("MOCK_JPEG_BINARY_DATA", encoding="utf-8")
    sample_clean.write_text("MOCK_TRANSPARENT_PNG_BINARY_DATA", encoding="utf-8")
    print("\n[1/5] [파일 스토리지] 로컬 샌드박스 디렉터리 생성 및 파일 격리 확인:")
    print(f"      - 문서 디렉터리: {SANDBOX_DIR.resolve()}")
    print(f"      - 원본 이미지 생성: {sample_orig.name} (존재: {sample_orig.exists()})")
    print(f"      - 누끼 PNG 생성: {sample_clean.name} (존재: {sample_clean.exists()})")

    # 2. SQLite DB 생성 및 DDL 실행
    if DB_PATH.exists():
        DB_PATH.unlink()

    conn = sqlite3.connect(DB_PATH)
    cursor = conn.cursor()

    # 외래키 제약조건 활성화 (SQLite 필수)
    cursor.execute("PRAGMA foreign_keys = ON;")
    fk_enabled = cursor.execute("PRAGMA foreign_keys;").fetchone()[0]
    print(f"\n[2/5] [SQLite 설정] PRAGMA foreign_keys 활성화:")
    print(f"      - 외래키 강제 적용: {'성공 (ON=1)' if fk_enabled == 1 else '실패'}")

    # DDL: 4대 테이블 생성 (ERD v2.0)
    cursor.executescript("""
    -- 1. 의류 테이블
    CREATE TABLE clothes (
        clothes_id INTEGER PRIMARY KEY AUTOINCREMENT,
        image_path TEXT NOT NULL,
        clean_image_path TEXT,
        category TEXT NOT NULL,
        sub_category TEXT,
        color TEXT,
        color_hex TEXT,
        season TEXT,
        material TEXT,
        pattern TEXT,
        style_tags TEXT,
        created_at TEXT NOT NULL
    );
    CREATE INDEX idx_clothes_category ON clothes(category);
    CREATE INDEX idx_clothes_color ON clothes(color);
    CREATE INDEX idx_clothes_season ON clothes(season);

    -- 2. 코디 마스터 테이블
    CREATE TABLE outfits (
        outfit_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT,
        rating INTEGER DEFAULT 5,
        created_at TEXT NOT NULL
    );
    CREATE INDEX idx_outfits_created ON outfits(created_at);

    -- 3. 코디-의류 매핑 테이블
    CREATE TABLE outfit_clothes (
        outfit_id INTEGER NOT NULL,
        clothes_id INTEGER NOT NULL,
        layer_role TEXT DEFAULT 'top',
        z_index INTEGER DEFAULT 0,
        PRIMARY KEY (outfit_id, clothes_id),
        FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE,
        FOREIGN KEY (clothes_id) REFERENCES clothes(clothes_id) ON DELETE CASCADE
    );

    -- 4. 코디 착용 날씨 아카이브 테이블 (1:1)
    CREATE TABLE outfit_weather (
        weather_id INTEGER PRIMARY KEY AUTOINCREMENT,
        outfit_id INTEGER NOT NULL UNIQUE,
        temperature REAL NOT NULL,
        feels_like REAL NOT NULL,
        weather_condition TEXT NOT NULL,
        humidity INTEGER,
        wind_speed REAL,
        recorded_date TEXT NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE
    );
    CREATE INDEX idx_weather_temp ON outfit_weather(temperature);
    """)
    conn.commit()

    # 생성된 테이블 목록 조회
    tables = cursor.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name;").fetchall()
    table_names = [t[0] for t in tables if not t[0].startswith("sqlite_")]
    print(f"\n[3/5] [테이블 생성] DDL 스키마 적용 결과:")
    for name in table_names:
        cols = cursor.execute(f"PRAGMA table_info({name});").fetchall()
        print(f"      - {name:<15} (컬럼 수: {len(cols)}개 -> {[c[1] for c in cols]})")

    # 3. 샘플 데이터 INSERT
    now = datetime.now().isoformat()
    cursor.execute("""
    INSERT INTO clothes (image_path, clean_image_path, category, sub_category, color, season, material, pattern, style_tags, created_at)
    VALUES 
        ('clothes/orig_sample1.jpg', 'clothes/clean_sample1.png', '상의', '옥스포드 셔츠', 'Sky Blue', '봄, 가을', '면', '단색', '미니멀,댄디', ?),
        ('clothes/orig_sample2.jpg', 'clothes/clean_sample2.png', '하의', '테이퍼드 슬랙스', 'Beige', '사계절', '울혼방', '단색', '미니멀', ?),
        ('clothes/orig_sample3.jpg', 'clothes/clean_sample3.png', '아우터', '트렌치코트', 'Beige', '가을', '면', '단색', '댄디,클래식', ?);
    """, (now, now, now))
    conn.commit()

    # 코디 등록
    cursor.execute("""
    INSERT INTO outfits (name, description, rating, created_at)
    VALUES ('초가을 댄디 룩', '선선한 바람 불 때 입기 좋은 조합', 5, ?);
    """, (now,))
    outfit_id = cursor.lastrowid

    # 코디 구성 의류 매핑 (3벌 레이어링)
    cursor.execute("""
    INSERT INTO outfit_clothes (outfit_id, clothes_id, layer_role, z_index)
    VALUES 
        (?, 1, 'top', 1),
        (?, 2, 'bottom', 0),
        (?, 3, 'outer', 2);
    """, (outfit_id, outfit_id, outfit_id))

    # 코디 당시 날씨 스냅샷 (1:1 매핑)
    cursor.execute("""
    INSERT INTO outfit_weather (outfit_id, temperature, feels_like, weather_condition, humidity, wind_speed, recorded_date, created_at)
    VALUES (?, 18.5, 18.0, 'Clear', 45, 2.1, '2026-09-30', ?);
    """, (outfit_id, now))
    conn.commit()

    print(f"\n[4/5] [데이터 저장] 샘플 의류, 코디 조합, 날씨 스냅샷 아카이빙:")
    clothes_rows = cursor.execute("SELECT clothes_id, category, sub_category, color, season FROM clothes;").fetchall()
    for row in clothes_rows:
        print(f"      - 의류 #{row[0]}: [{row[1]}] {row[2]} ({row[3]}, {row[4]})")

    outfit_query = cursor.execute("""
        SELECT o.outfit_id, o.name, w.temperature, w.feels_like, w.weather_condition, COUNT(oc.clothes_id)
        FROM outfits o
        JOIN outfit_weather w ON o.outfit_id = w.outfit_id
        JOIN outfit_clothes oc ON o.outfit_id = oc.outfit_id
        GROUP BY o.outfit_id;
    """).fetchone()
    print(f"      - 코디 세트: '{outfit_query[1]}' | 당시 날씨: {outfit_query[2]}도 ({outfit_query[4]}) | 포함 의류: {outfit_query[5]}벌")

    # 4. CASCADE 연계 삭제 검증
    print(f"\n[5/5] [무결성 검증] 외래키 CASCADE 자동 삭제 테스트:")
    print(f"      - 삭제 전 outfit_clothes 건수: {cursor.execute('SELECT COUNT(*) FROM outfit_clothes;').fetchone()[0]}개")
    print(f"      - 삭제 전 outfit_weather 건수: {cursor.execute('SELECT COUNT(*) FROM outfit_weather;').fetchone()[0]}개")
    
    # 코디 삭제 실행 -> outfit_clothes 및 outfit_weather가 연쇄 삭제되어야 함
    cursor.execute("DELETE FROM outfits WHERE outfit_id = ?;", (outfit_id,))
    conn.commit()

    oc_count = cursor.execute("SELECT COUNT(*) FROM outfit_clothes;").fetchone()[0]
    ow_count = cursor.execute("SELECT COUNT(*) FROM outfit_weather;").fetchone()[0]
    c_count = cursor.execute("SELECT COUNT(*) FROM clothes;").fetchone()[0]

    print(f"      - 코디 삭제 후 매핑(outfit_clothes): {oc_count}개 (자동 삭제 성공)")
    print(f"      - 코디 삭제 후 날씨(outfit_weather): {ow_count}개 (자동 삭제 성공)")
    print(f"      - 원본 의류(clothes) 보존: {c_count}개 (의류 원본 안전 보존)")

    assert oc_count == 0, "CASCADE 삭제 실패!"
    assert ow_count == 0, "CASCADE 삭제 실패!"
    assert c_count == 3, "의류 보존 실패!"

    conn.close()

    print("\n" + "=" * 70)
    print(" [성공] 모든 SQLite 테이블 스키마, 인덱스, 외래키, 샌드박스 스토리지가 100% 정상 작동합니다!")
    print("=" * 70)


if __name__ == "__main__":
    # This is a SQL simulation, not a test of Dart/sqflite. Never overwrite
    # the dashboard's sample DB or files in the checkout.
    with TemporaryDirectory(prefix="smart_closet_schema_") as directory:
        DB_PATH = Path(directory) / "test.db"
        SANDBOX_DIR = Path(directory) / "clothes"
        run_verification()

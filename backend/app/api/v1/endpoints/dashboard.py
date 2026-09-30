import os
import io
import sys
import sqlite3
import subprocess
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List
from fastapi import APIRouter, Response
from fastapi.responses import HTMLResponse

router = APIRouter()

DB_PATH = Path("./test_smart_closet.db")


def get_db_connection():
    conn = sqlite3.connect(DB_PATH)
    conn.execute("PRAGMA foreign_keys = ON;")
    conn.row_factory = sqlite3.Row
    return conn


def init_test_db():
    conn = get_db_connection()
    cursor = conn.cursor()
    cursor.executescript("""
    CREATE TABLE IF NOT EXISTS clothes (
        clothes_id INTEGER PRIMARY KEY AUTOINCREMENT,
        image_path TEXT NOT NULL,
        clean_image_path TEXT,
        category TEXT NOT NULL,
        sub_category TEXT,
        color TEXT,
        season TEXT,
        material TEXT,
        pattern TEXT,
        style_tags TEXT,
        created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS outfits (
        outfit_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT,
        rating INTEGER DEFAULT 5,
        created_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS outfit_clothes (
        outfit_id INTEGER NOT NULL,
        clothes_id INTEGER NOT NULL,
        layer_role TEXT DEFAULT 'top',
        z_index INTEGER DEFAULT 0,
        PRIMARY KEY (outfit_id, clothes_id),
        FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE,
        FOREIGN KEY (clothes_id) REFERENCES clothes(clothes_id) ON DELETE CASCADE
    );
    CREATE TABLE IF NOT EXISTS outfit_weather (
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
    """)
    conn.commit()
    conn.close()


@router.post("/run-tests")
async def run_all_tests() -> Dict[str, Any]:
    """
    Runs pytest test suites and returns parsed results for visual dashboard.
    """
    python_exe = sys.executable
    current_file = Path(__file__).resolve()
    
    # Dynamically find the backend directory containing 'tests'
    backend_dir = None
    for p in current_file.parents:
        if (p / "tests").is_dir():
            backend_dir = p
            break
    if not backend_dir:
        backend_dir = current_file.parents[4]

    tests_dir = backend_dir / "tests"
    env = os.environ.copy()
    env["PYTHONPATH"] = str(backend_dir)

    result = subprocess.run(
        [python_exe, "-m", "pytest", str(tests_dir), "-v", "--tb=short"],
        cwd=str(backend_dir),
        env=env,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
    )

    lines = result.stdout.split("\n")
    test_items = []
    summary = "테스트 완료"

    for line in lines:
        if "::" in line and ("PASSED" in line or "FAILED" in line or "SKIPPED" in line):
            parts = line.split()
            status = "PASS" if "PASSED" in line else ("FAIL" if "FAILED" in line else "SKIP")
            name = parts[0] if parts else line
            test_items.append({"name": name, "status": status, "raw": line.strip()})
        elif "passed in" in line or "failed in" in line:
            summary = line.strip()

    return {
        "success": (result.returncode == 0),
        "summary": summary,
        "total_tests": len(test_items),
        "tests": test_items,
        "stdout": result.stdout,
        "stderr": result.stderr,
        "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
    }


@router.get("/db-records")
async def get_db_records() -> Dict[str, Any]:
    """
    Fetches real-time records from all 4 SQLite tables for visual DB Explorer.
    """
    init_test_db()
    conn = get_db_connection()
    cursor = conn.cursor()

    def fetch_all(table_name: str) -> List[Dict[str, Any]]:
        try:
            rows = cursor.execute(f"SELECT * FROM {table_name}").fetchall()
            return [dict(row) for row in rows]
        except Exception:
            return []

    clothes = fetch_all("clothes")
    outfits = fetch_all("outfits")
    outfit_clothes = fetch_all("outfit_clothes")
    outfit_weather = fetch_all("outfit_weather")
    conn.close()

    return {
        "clothes": clothes,
        "outfits": outfits,
        "outfit_clothes": outfit_clothes,
        "outfit_weather": outfit_weather,
        "counts": {
            "clothes": len(clothes),
            "outfits": len(outfits),
            "outfit_clothes": len(outfit_clothes),
            "outfit_weather": len(outfit_weather),
        }
    }


@router.post("/db-seed")
async def seed_sample_db_records() -> Dict[str, Any]:
    """
    Seeds rich sample data into the test SQLite database.
    """
    init_test_db()
    conn = get_db_connection()
    cursor = conn.cursor()
    now = datetime.now().isoformat()

    # Clear existing
    cursor.execute("DELETE FROM outfits;")
    cursor.execute("DELETE FROM clothes;")

    # Seed clothes
    clothes_data = [
        ("clothes/orig_1.jpg", "clothes/clean_1.png", "상의", "옥스포드 셔츠", "Sky Blue", "봄, 가을", "면", "단색", "미니멀,댄디", now),
        ("clothes/orig_2.jpg", "clothes/clean_2.png", "하의", "테이퍼드 슬랙스", "Beige", "사계절", "울혼방", "단색", "미니멀", now),
        ("clothes/orig_3.jpg", "clothes/clean_3.png", "아우터", "트렌치코트", "Beige", "가을", "면", "단색", "클래식,댄디", now),
        ("clothes/orig_4.jpg", "clothes/clean_4.png", "상의", "오버핏 맨투맨", "Navy", "가을, 겨울", "면", "단색", "캐주얼,스트릿", now),
        ("clothes/orig_5.jpg", "clothes/clean_5.png", "하의", "와이드 데님팬츠", "Blue", "사계절", "데님", "워싱", "캐주얼", now),
    ]
    cursor.executemany("""
    INSERT INTO clothes (image_path, clean_image_path, category, sub_category, color, season, material, pattern, style_tags, created_at)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
    """, clothes_data)

    # Seed outfits
    cursor.execute("""
    INSERT INTO outfits (name, description, rating, created_at)
    VALUES ('초가을 댄디 룩', '가을 출근 및 데이트용 깔끔한 코디', 5, ?);
    """, (now,))
    outfit1_id = cursor.lastrowid

    cursor.execute("""
    INSERT INTO outfits (name, description, rating, created_at)
    VALUES ('주말 캐주얼 룩', '편안한 주말 나들이용 코디', 4, ?);
    """, (now,))
    outfit2_id = cursor.lastrowid

    # Seed outfit_clothes
    cursor.executemany("""
    INSERT INTO outfit_clothes (outfit_id, clothes_id, layer_role, z_index)
    VALUES (?, ?, ?, ?);
    """, [
        (outfit1_id, 1, "top", 1),
        (outfit1_id, 2, "bottom", 0),
        (outfit1_id, 3, "outer", 2),
        (outfit2_id, 4, "top", 1),
        (outfit2_id, 5, "bottom", 0),
    ])

    # Seed outfit_weather (1:1)
    cursor.executemany("""
    INSERT INTO outfit_weather (outfit_id, temperature, feels_like, weather_condition, humidity, wind_speed, recorded_date, created_at)
    VALUES (?, ?, ?, ?, ?, ?, ?, ?);
    """, [
        (outfit1_id, 18.5, 18.0, "Clear", 45, 2.1, "2026-09-30", now),
        (outfit2_id, 21.0, 20.5, "Clouds", 55, 1.8, "2026-09-28", now),
    ])

    conn.commit()
    conn.close()

    return {"status": "success", "message": "샘플 의류 5건, 코디 2건, 날씨 스냅샷 2건이 로컬 DB에 주입되었습니다."}


@router.post("/db-reset")
async def reset_db_records() -> Dict[str, Any]:
    """
    Clears all tables in the test SQLite database.
    """
    init_test_db()
    conn = get_db_connection()
    cursor = conn.cursor()
    cursor.execute("DELETE FROM outfits;")
    cursor.execute("DELETE FROM clothes;")
    conn.commit()
    conn.close()
    return {"status": "success", "message": "로컬 SQLite DB의 모든 테이블이 초기화되었습니다."}

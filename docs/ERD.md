# 모바일 로컬 데이터베이스 모델링 및 ERD 명세 (SQLite)

- **프로젝트명**: 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템
- **데이터베이스 엔진**: 모바일 온디바이스 SQLite (`sqflite` / `drift`)
- **아키텍처 유형**: 하이브리드 반 로컬 (Local-First Single User)
- **문서 버전**: v2.1 (5주차 로컬 `OutfitDao` 트랜잭션·스냅샷·삭제 및 조회 정책 반영)
- **최종 갱신일**: 2026-10-28

---

## 1. 모바일 로컬 ERD 다이어그램 (Mermaid)

스마트폰 기기 자체가 단일 사용자의 개인 옷장이므로, 불필요한 `users` 테이블과 `user_id` 외래키를 완전히 제거하여 극도로 가볍고 빠른 로컬 릴레이션으로 설계되었습니다.

```mermaid
erDiagram
    CLOTHES ||--o{ OUTFIT_CLOTHES : "코디에 포함 (1:N)"
    OUTFIT ||--|{ OUTFIT_CLOTHES : "의류 구성 (1:N)"
    OUTFIT ||--o| OUTFIT_WEATHER : "착용 당시 날씨 (1:1)"

    CLOTHES {
        int clothes_id PK "자동 증가 기본키 (AUTOINCREMENT)"
        string image_path "스마트폰 로컬 원본 사진 파일 경로"
        string clean_image_path "스마트폰 로컬 누끼 투명 PNG 경로"
        string category "대분류 (상의, 하의, 아우터, 신발, 액세서리, 원피스)"
        string sub_category "소분류 (반팔티, 셔츠, 슬랙스, 패딩 등)"
        string color "대표 색상명 (12색 표준 팔레트 또는 사용자 자유명)"
        string color_hex "대표 색상 16진수 코드 (#RRGGBB, v2 추가)"
        string season "착용 가능 계절 (봄, 여름, 가을, 겨울, 사계절)"
        string material "원단 소재 (면, 데님, 울, 린넨, 가죽 등)"
        string pattern "무늬 (단색, 스트라이프, 체크, 그래픽 등)"
        string style_tags "스타일 태그 (콤마 구분 문자열)"
        string created_at "등록 일시 (ISO-8601 문자열)"
    }

    OUTFIT {
        int outfit_id PK "자동 증가 기본키 (AUTOINCREMENT)"
        string name "코디 세트 이름"
        string description "코디 메모 및 착용 소감"
        int rating "착용 만족도 (1~5점)"
        string created_at "코디 등록 일시 (ISO-8601 문자열)"
    }

    OUTFIT_CLOTHES {
        int outfit_id PK, FK "코디 ID (outfits.outfit_id)"
        int clothes_id PK, FK "의류 ID (clothes.clothes_id)"
        string layer_role "착용 레이어 역할 (outer, top, bottom, shoes, acc)"
        int z_index "캔버스 렌더링 중첩 순서"
    }

    OUTFIT_WEATHER {
        int weather_id PK "기상 기록 기본키 (AUTOINCREMENT)"
        int outfit_id FK "매핑 코디 ID (outfits.outfit_id, 1:1 고유)"
        float temperature "실제 기온 (℃)"
        float feels_like "체감 기온 (℃)"
        string weather_condition "기상 상태 (Clear, Clouds, Rain, Snow 등)"
        int humidity "상대 습도 (%)"
        float wind_speed "풍속 (m/s)"
        string recorded_date "착용 일자 (YYYY-MM-DD)"
        string created_at "날씨 기록 생성 일시"
    }
```

---

## 2. 테이블 상세 정의 (SQLite Data Types)

### 2.1. `clothes` (로컬 의류 카탈로그)
| 컬럼명 | 데이터 타입 | 제약 조건 | 설명 |
|:---|:---|:---:|:---|
| `clothes_id` | `INTEGER` | `PRIMARY KEY AUTOINCREMENT` | 의류 고유 번호 |
| `image_path` | `TEXT` | `NOT NULL` | 앱 내부 로컬 원본 이미지 파일 경로 |
| `clean_image_path` | `TEXT` | `NULL` | 앱 내부 로컬 배경 제거 투명 PNG 경로 |
| `category` | `TEXT` | `NOT NULL` | 대분류 (`상의`, `하의`, `아우터`, `신발`, `악세서리`, `원피스`) |
| `sub_category` | `TEXT` | `NULL` | 소분류 (예: `옥스포드 셔츠`, `테이퍼드 슬랙스`) |
| `color` | `TEXT` | `NULL` | 대표 색상 (예: `Sky Blue`, `Navy`, `Black`) |
| `color_hex` | `TEXT` | `NULL` | 대표 색상 16진수 코드 (예: `#1F2937`, v2 추가) |
| `season` | `TEXT` | `NULL` | 권장 계절 (`봄`, `여름`, `가을`, `겨울`, `사계절`) |
| `material` | `TEXT` | `NULL` | 소재 (예: `면`, `울`, `데님`) |
| `pattern` | `TEXT` | `NULL` | 무늬 (예: `단색`, `스트라이프`, `체크`) |
| `style_tags` | `TEXT` | `NULL` | 스타일 태그 (콤마 분리, 예: `캐주얼, 미니멀`) |
| `created_at` | `TEXT` | `NOT NULL` | 생성 일시 (UTC ISO-8601) |

---

### 2.2. `outfits` (로컬 코디 조합 세트)
| 컬럼명 | 데이터 타입 | 제약 조건 | 설명 |
|:---|:---|:---:|:---|
| `outfit_id` | `INTEGER` | `PRIMARY KEY AUTOINCREMENT` | 코디 고유 번호 |
| `name` | `TEXT` | `NOT NULL` | 코디 이름 (예: `초가을 댄디 룩`) |
| `description` | `TEXT` | `NULL` | 코디 메모 및 착용 후기 |
| `rating` | `INTEGER` | `DEFAULT 5` | 착용 만족도 (1~5점 정수) |
| `created_at` | `TEXT` | `NOT NULL` | 코디 생성 일시 (UTC ISO-8601) |

---

### 2.3. `outfit_clothes` (코디 - 의류 N:M 관계 및 레이어)
| 컬럼명 | 데이터 타입 | 제약 조건 | 설명 |
|:---|:---|:---:|:---|
| `outfit_id` | `INTEGER` | `NOT NULL, REFERENCES outfits(outfit_id) ON DELETE CASCADE` | 코디 외래키 |
| `clothes_id` | `INTEGER` | `NOT NULL, REFERENCES clothes(clothes_id) ON DELETE CASCADE` | 의류 외래키 |
| `layer_role` | `TEXT` | `DEFAULT 'top'` | 착용 부위 (`outer`, `top`, `bottom`, `shoes`, `acc`) |
| `z_index` | `INTEGER` | `DEFAULT 0` | 캔버스 상 중첩 깊이 (클수록 전면) |

- **복합 기본키(Composite PK)**: `PRIMARY KEY (outfit_id, clothes_id)`

---

### 2.4. `outfit_weather` (코디 당시 날씨 스냅샷 아카이브)
| 컬럼명 | 데이터 타입 | 제약 조건 | 설명 |
|:---|:---|:---:|:---|
| `weather_id` | `INTEGER` | `PRIMARY KEY AUTOINCREMENT` | 날씨 기록 고유 식별자 |
| `outfit_id` | `INTEGER` | `NOT NULL UNIQUE, REFERENCES outfits(outfit_id) ON DELETE CASCADE` | 1:1 매핑 코디 외래키 |
| `temperature` | `REAL` | `NOT NULL` | 당시 기온 (섭씨 ℃) |
| `feels_like` | `REAL` | `NOT NULL` | 당시 체감 기온 (섭씨 ℃) |
| `weather_condition` | `TEXT` | `NOT NULL` | 날씨 상태 (`Clear`, `Clouds`, `Rain`, `Snow` 등) |
| `humidity` | `INTEGER` | `NULL` | 상대 습도 (%) |
| `wind_speed` | `REAL` | `NULL` | 풍속 (m/s) |
| `recorded_date` | `TEXT` | `NOT NULL` | 착용 일자 (`YYYY-MM-DD`) |
| `created_at` | `TEXT` | `NOT NULL` | 기록 생성 일시 (UTC ISO-8601) |

---

## 3. Flutter `sqflite` 데이터베이스 초기화 DDL

모바일 앱 초기 기동 시 자동으로 실행되는 SQLite 스키마 생성 쿼리입니다:

```sql
-- 1. 의류 테이블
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

-- 검색 성능 향상을 위한 인덱스
CREATE INDEX IF NOT EXISTS idx_clothes_category ON clothes(category);
CREATE INDEX IF NOT EXISTS idx_clothes_color ON clothes(color);
CREATE INDEX IF NOT EXISTS idx_clothes_season ON clothes(season);

-- 2. 코디 마스터 테이블
CREATE TABLE IF NOT EXISTS outfits (
    outfit_id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    description TEXT,
    rating INTEGER DEFAULT 5,
    created_at TEXT NOT NULL
);

-- 3. 코디-의류 매핑 테이블
CREATE TABLE IF NOT EXISTS outfit_clothes (
    outfit_id INTEGER NOT NULL,
    clothes_id INTEGER NOT NULL,
    layer_role TEXT DEFAULT 'top',
    z_index INTEGER DEFAULT 0,
    PRIMARY KEY (outfit_id, clothes_id),
    FOREIGN KEY (outfit_id) REFERENCES outfits(outfit_id) ON DELETE CASCADE,
    FOREIGN KEY (clothes_id) REFERENCES clothes(clothes_id) ON DELETE CASCADE
);

-- 4. 코디 착용 날씨 아카이브 테이블 (1:1)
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

CREATE INDEX IF NOT EXISTS idx_weather_temp ON outfit_weather(temperature);
```

---

## 4. `OutfitDao` 트랜잭션, 스냅샷 불변성 및 삭제·조회 정책 (5주차 확정)

### 4.1. 원자적 트랜잭션 및 검증
- **저장(`insertOutfit`)**: `outfits`, `outfit_clothes`, 선택적 `outfit_weather`를 단일 SQLite 트랜잭션(`db.transaction`)으로 저장합니다. 중간 실패 시 전체 롤백되어 부분 레코드가 남지 않습니다.
- **검증 규칙**: 공백이 아닌 이름(`name.trim().isNotEmpty`), 만족도 `1~5`, 최소 1개 이상의 의류, 중복 `clothes_id` 거부, `clothes` 테이블 내 실제 존재 여부를 검증합니다.
- **수정(`updateOutfit`)**: `outfits` 메타데이터와 `outfit_clothes` 구성 변경을 단일 트랜잭션으로 처리하며, **이름·메모·만족도·의류 구성을 수정하더라도 기존 `outfit_weather` 스냅샷은 현재 날씨로 바꾸지 않고 원본을 보존**합니다.

### 4.2. 날씨 스냅샷 및 시각 규칙
- **스냅샷 불변성**: 코디 저장 당시 유효한 현재 날씨 값을 복사하여 `outfit_weather`에 박제하며, 이후 날씨가 새로고침되어도 과거 스냅샷은 변경되지 않습니다.
- **날씨 없이 저장**: 사용자가 ‘날씨 없이 저장’을 선택하거나 유효한 최신 날씨(30분 이내)가 없는 경우 `outfit_weather` 행을 생성하지 않습니다(0℃나 모의값 저장 금지).
- **시각 구분**: `outfits.created_at` 및 `outfit_weather.created_at`은 **UTC ISO-8601 문자열**로 저장하고, `outfit_weather.recorded_date`는 **사용자 현지 날짜(`YYYY-MM-DD`)**로 저장합니다. 현재 날씨는 오늘 착용 기록에만 저장합니다.

### 4.3. 삭제 및 외래키 정책
- **코디 삭제**: `outfits` 삭제 시 `ON DELETE CASCADE`로 `outfit_clothes` 매핑과 `outfit_weather` 날씨 기록만 삭제되며, **`clothes` 의류 레코드와 로컬 샌드박스의 원본·누끼 사진은 보존**됩니다.
- **의류 삭제**: `clothes` 삭제 시 `ON DELETE CASCADE`로 `outfit_clothes` 매핑에서만 제거되고, **남은 `outfits` 코디와 `outfit_weather` 날씨 기록은 유지**됩니다. 모든 구성 의류가 삭제된 코디 기록(`items.isEmpty`)도 화면에서 오류 없이 `"구성 의류가 옷장에서 삭제되었습니다."`로 안내됩니다.

### 4.4. 기온별 과거 코디 조회 및 정렬 기준
- **기온 범위 검색**: `outfit_weather.temperature BETWEEN (target - 3.5) AND (target + 3.5)`로 **양 끝 경계(`±3.5℃`)를 포함**하여 검색합니다.
- **날씨 없는 코디 분리**: 날씨 스냅샷이 없는 코디는 기온 검색에서 제외되고, 일반 전체 코디 목록(`getAllOutfits`)에서는 정상 표시됩니다.
- **일관된 정렬 기준**:
  - 일반 코디 목록: `outfits.created_at DESC, outfits.outfit_id DESC`
  - 기온별 과거 코디: `outfits.rating DESC, outfits.created_at DESC, outfits.outfit_id DESC`
  - 코디 구성 의류: `outfit_clothes.z_index DESC, outfit_clothes.clothes_id ASC`

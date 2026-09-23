# 데이터베이스 모델링 및 ERD 명세

- **프로젝트명**: 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템
- **문서 버전**: v1.0.0
- **최종 검증일**: 2026-09-23 (1주차 상호 정합성 검증 완료)
- **DB 엔진**: PostgreSQL 15 (개발 환경: SQLite 지원)

---

## 1. ERD 다이어그램 (Mermaid)

```mermaid
erDiagram
    USERS ||--o{ CLOTHES : "소유 (1:N)"
    USERS ||--o{ OUTFIT : "작성 (1:N)"
    OUTFIT ||--|{ OUTFIT_CLOTHES : "의류 매핑 (1:N)"
    CLOTHES ||--o{ OUTFIT_CLOTHES : "코디 포함 (1:N)"
    OUTFIT ||--o| OUTFIT_WEATHER : "착용 날씨 (1:1)"

    USERS {
        int user_id PK "자동 증가 기본키"
        string email UK "로그인 이메일 (고유 인덱스)"
        string password_hash "bcrypt 암호화 해시"
        string nickname "사용자 닉네임"
        datetime created_at "계정 생성 일시"
        datetime updated_at "정보 수정 일시"
    }

    CLOTHES {
        int clothes_id PK "의류 고유 식별자"
        int user_id FK "소유자 ID (users.user_id)"
        string image_url "촬영 원본 이미지 URL"
        string clean_image_url "rembg 누끼 투명 PNG URL"
        string category "대분류 (상의, 하의, 아우터, 신발, 악세서리, 원피스)"
        string sub_category "소분류 (반팔티, 셔츠, 슬랙스, 패딩 등)"
        string color "대표 색상 (Hex 또는 영문 색상명)"
        string season "착용 계절 (봄, 여름, 가을, 겨울, 사계절)"
        string material "소재 (면, 데님, 울, 린넨, 가죽 등)"
        string pattern "무늬 (단색, 스트라이프, 체크, 그래픽 등)"
        string style_tags "스타일 태그 (캐주얼, 미니멀, 포멀 등)"
        datetime created_at "등록 일시"
    }

    OUTFIT {
        int outfit_id PK "코디 고유 식별자"
        int user_id FK "작성자 ID (users.user_id)"
        string name "코디 세트 이름"
        string description "코디 메모"
        int rating "착용 만족도 (1~5점)"
        datetime created_at "등록 일시"
    }

    OUTFIT_CLOTHES {
        int outfit_id PK, FK "코디 ID (outfits.outfit_id)"
        int clothes_id PK, FK "의류 ID (clothes.clothes_id)"
        string layer_role "착용 레이어 역할 (outer, top, bottom, shoes, acc)"
        int z_index "캔버스 렌더링 순서 (0, 1, 2...)"
    }

    OUTFIT_WEATHER {
        int weather_id PK "기상 기록 고유 식별자"
        int outfit_id FK "매핑 코디 ID (outfits.outfit_id, 1:1 고유)"
        float temperature "실제 기온 (℃)"
        float feels_like "체감 온도 (℃)"
        string weather_condition "기상 상태 (Clear, Clouds, Rain, Snow 등)"
        int humidity "습도 (%)"
        float wind_speed "풍속 (m/s)"
        date recorded_date "착용 일자 (YYYY-MM-DD)"
        datetime created_at "날씨 기록 생성 일시"
    }
```

---

## 2. 테이블 상세 정의 및 스키마 명세

### 2.1. `users` (사용자 계정)
- **목적**: 시스템 사용자 계정 및 인증 정보 관리
- **테이블 제약 조건**: `email` 컬럼 Unique Index, `user_id` Primary Key
| 컬럼명 | 데이터 타입 | 제약 조건 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `user_id` | Integer | PK, Auto Increment | - | 고유 식별자 |
| `email` | String(255) | Unique, Not Null, Index | - | 로그인 이메일 |
| `password_hash` | String(255) | Not Null | - | bcrypt 단방향 암호화 해시 |
| `nickname` | String(100) | Nullable | null | 사용자 표시 닉네임 |
| `created_at` | DateTime | Not Null | UTC Now | 계정 생성 일시 |
| `updated_at` | DateTime | Nullable | UTC Now | 계정 정보 수정 일시 |

---

### 2.2. `clothes` (디지털 옷장 보유 의류)
- **목적**: 사용자가 등록한 개별 의류의 메타데이터 및 이미지 경로 보관
- **외래키 제약**: `user_id` -> `users.user_id` (`ON DELETE CASCADE`)
- **인덱스 구성**: `user_id`, `category`, `color`, `season`
| 컬럼명 | 데이터 타입 | 제약 조건 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `clothes_id` | Integer | PK, Auto Increment | - | 의류 고유 식별자 |
| `user_id` | Integer | FK, Not Null, Index | - | 소유자 ID (`users.user_id`) |
| `image_url` | String(500) | Not Null | - | 원본 촬영 사진 경로 |
| `clean_image_url` | String(500) | Nullable | null | `rembg` 배경 제거 투명 PNG 경로 |
| `category` | String(50) | Not Null, Index | - | 대분류 (`상의`, `하의`, `아우터`, `신발`, `악세서리`, `원피스`) |
| `sub_category` | String(100) | Nullable | null | 소분류 (예: `셔츠/블라우스`, `슬랙스`, `패딩`) |
| `color` | String(50) | Nullable, Index | null | 대표 색상 (`Navy`, `Sky Blue`, `#87CEEB` 등) |
| `season` | String(50) | Nullable, Index | null | 착용 가능 계절 (`봄`, `여름`, `가을`, `겨울`, `사계절`) |
| `material` | String(50) | Nullable | null | 원단 소재 (`면`, `데님`, `울`, `린넨`, `가죽` 등) |
| `pattern` | String(50) | Nullable | null | 무늬 (`단색`, `스트라이프`, `체크`, `그래픽` 등) |
| `style_tags` | String(255) | Nullable | null | 스타일 태그 (콤마 구분 문자열, 예: `캐주얼, 미니멀`) |
| `created_at` | DateTime | Not Null | UTC Now | 등록 일시 |

---

### 2.3. `outfits` (코디 조합 세트)
- **목적**: 사용자가 캔버스에서 조합한 OOTD 착장 세트 마스터 정보
- **외래키 제약**: `user_id` -> `users.user_id` (`ON DELETE CASCADE`)
| 컬럼명 | 데이터 타입 | 제약 조건 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `outfit_id` | Integer | PK, Auto Increment | - | 코디 고유 식별자 |
| `user_id` | Integer | FK, Not Null, Index | - | 작성자 ID (`users.user_id`) |
| `name` | String(150) | Not Null | - | 코디 이름 (예: `초가을 댄디 룩`) |
| `description` | Text | Nullable | null | 코디 메모 및 착용 소감 |
| `rating` | Integer | Nullable | 5 | 착용 만족도 (1~5점 정수) |
| `created_at` | DateTime | Not Null | UTC Now | 코디 등록 일시 |

---

### 2.4. `outfit_clothes` (코디 - 의류 N:M 매핑)
- **목적**: 하나의 코디에 포함된 의류들과 캔버스 상의 레이어/중첩 순서 매핑
- **외래키 제약**: 
  - `outfit_id` -> `outfits.outfit_id` (`ON DELETE CASCADE`)
  - `clothes_id` -> `clothes.clothes_id` (`ON DELETE CASCADE`)
- **복합 기본키(Composite PK)**: `(outfit_id, clothes_id)`
| 컬럼명 | 데이터 타입 | 제약 조건 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `outfit_id` | Integer | PK, FK | - | 코디 ID |
| `clothes_id` | Integer | PK, FK | - | 의류 ID |
| `layer_role` | String(50) | Nullable | `top` | 착용 부위 역할 (`outer`, `top`, `bottom`, `shoes`, `acc`) |
| `z_index` | Integer | Not Null | 0 | 캔버스 상 렌더링 중첩 순서 (클수록 상위 레이어) |

---

### 2.5. `outfit_weather` (코디 착용 당시 기상 기록)
- **목적**: 코디 등록 시점의 위치 기반 실시간 날씨 데이터 1:1 아카이빙
- **외래키 제약**: `outfit_id` -> `outfits.outfit_id` (`ON DELETE CASCADE`, Unique 1:1 제약)
| 컬럼명 | 데이터 타입 | 제약 조건 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `weather_id` | Integer | PK, Auto Increment | - | 기상 기록 고유 식별자 |
| `outfit_id` | Integer | FK, Unique, Not Null | - | 매핑된 코디 ID (1:1 관계 보장) |
| `temperature` | Float | Not Null | - | 실제 기온 (℃) |
| `feels_like` | Float | Not Null | - | 체감 기온 (℃) |
| `weather_condition` | String(50) | Not Null | - | 기상 상태 (`Clear`, `Clouds`, `Rain`, `Snow` 등) |
| `humidity` | Integer | Nullable | null | 상대 습도 (%) |
| `wind_speed` | Float | Nullable | null | 풍속 (m/s) |
| `recorded_date` | Date | Not Null | 당일 날짜 | 착용 및 기록 일자 (YYYY-MM-DD) |
| `created_at` | DateTime | Not Null | UTC Now | 날씨 기록 생성 일시 |

---

## 3. 엔티티 관계 및 무결성 보장 규칙 (Integrity Rules)
1. **사용자 삭제 시 (User Deletion)**: 사용자가 탈퇴하면 연관된 모든 의류(`clothes`)와 코디(`outfits`)가 연쇄 삭제(CASCADE)됩니다.
2. **의류 삭제 시 (Clothes Deletion)**: 의류가 삭제되면 이를 참조하던 `outfit_clothes` 레코드가 CASCADE 삭제되어 고아 레코드(Orphan record) 발생을 방지합니다.
3. **코디 세트 삭제 시 (Outfit Deletion)**: 코디가 삭제되면 해당 코디의 의류 매핑(`outfit_clothes`)과 당시 날씨 기록(`outfit_weather`)이 함께 CASCADE 삭제됩니다.
4. **1:1 날씨 무결성**: 한 코디 세트는 단 하나의 착용 날씨 레코드만 가질 수 있도록 `outfit_weather.outfit_id`에 Unique 제약조건을 강제합니다.

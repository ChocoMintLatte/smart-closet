# 데이터베이스 모델링 및 ERD 명세

## 1. ERD 다이어그램 (Mermaid)

```mermaid
erDiagram
    USERS ||--o{ CLOTHES : "has"
    USERS ||--o{ OUTFIT : "creates"
    OUTFIT ||--|{ OUTFIT_CLOTHES : "contains"
    CLOTHES ||--o{ OUTFIT_CLOTHES : "included in"
    OUTFIT ||--o| OUTFIT_WEATHER : "recorded with"

    USERS {
        int user_id PK
        string email UK
        string password_hash
        string nickname
        datetime created_at
        datetime updated_at
    }

    CLOTHES {
        int clothes_id PK
        int user_id FK
        string image_url
        string clean_image_url
        string category "상의, 하의, 아우터, 신발, 액세서리"
        string sub_category "반팔티, 셔츠, 슬랙스, 패딩 등"
        string color "대표 색상 (Hex 또는 색상명)"
        string season "봄, 여름, 가을, 겨울, 사계절"
        string material "면, 데님, 울, 린넨, 가죽 등"
        string pattern "단색, 스트라이프, 체크, 그래픽 등"
        string style_tags "캐주얼, 미니멀, 스트릿, 포멀 등"
        datetime created_at
    }

    OUTFIT {
        int outfit_id PK
        int user_id FK
        string name "코디 세트 이름"
        string description "코디 메모"
        int rating "만족도 점수 (1~5점)"
        datetime created_at
    }

    OUTFIT_CLOTHES {
        int outfit_id PK, FK
        int clothes_id PK, FK
        string layer_role "outer, top, bottom, shoes, accessory"
        int z_index "캔버스 렌더링 순서"
    }

    OUTFIT_WEATHER {
        int weather_id PK
        int outfit_id FK
        float temperature "기온 (℃)"
        float feels_like "체감온도 (℃)"
        string weather_condition "맑음, 구름, 비, 눈 등"
        int humidity "습도 (%)"
        float wind_speed "풍속 (m/s)"
        date recorded_date "착용 날짜"
    }
```

## 2. 테이블 상세 정의

### 2.1. `users` (사용자)
- `user_id`: 고유 식별자 (Auto Increment, Primary Key)
- `email`: 로그인 이메일 (Unique Index)
- `password_hash`: bcrypt 암호화된 비밀번호
- `nickname`: 사용자 닉네임
- `created_at` / `updated_at`: 생성 및 수정 타임스탬프

### 2.2. `clothes` (의류)
- `clothes_id`: 의류 고유 식별자 (Primary Key)
- `user_id`: 소유자 ID (Foreign Key -> `users.user_id`, On Delete Cascade)
- `image_url`: 원본 촬영 이미지 경로
- `clean_image_url`: rembg 배경 제거 투명 PNG 경로
- `category`: 대분류 (`TOP`, `BOTTOM`, `OUTER`, `SHOES`, `ACC`, `ONEPIECE`)
- `sub_category`: 소분류 (예: `티셔츠`, `셔츠/블라우스`, `슬랙스`, `청바지`, `코트`, `패딩`)
- `color`: 대표 색상 이름 및 16진수 코드
- `season`: 착용 가능 계절 (`SPRING`, `SUMMER`, `FALL`, `WINTER`, `ALL`)
- `material`: 원단 소재
- `pattern`: 무늬
- `style_tags`: 콤마 또는 JSON 배열 형태의 스타일 태그

### 2.3. `outfits` (코디 조합)
- `outfit_id`: 코디 고유 식별자 (Primary Key)
- `user_id`: 코디 작성자 ID (Foreign Key -> `users.user_id`)
- `name`: 코디 이름 (예: "비 오는 날 출근룩", "초가을 데이트룩")
- `description`: 코디 메모
- `rating`: 착용 만족도 (1~5점)
- `created_at`: 등록 일시

### 2.4. `outfit_clothes` (코디 - 의류 N:M 관계)
- `outfit_id`: 코디 ID (PK, FK)
- `clothes_id`: 의류 ID (PK, FK)
- `layer_role`: 착용 부위 역할
- `z_index`: 캔버스 상 중첩 순서

### 2.5. `outfit_weather` (코디 착용 당시 날씨)
- `weather_id`: 날씨 기록 고유 식별자
- `outfit_id`: 매핑된 코디 ID (Unique Foreign Key)
- `temperature`: 당시 기온 (섭씨)
- `feels_like`: 체감온도
- `weather_condition`: 날씨 상태 (`CLEAR`, `CLOUDY`, `RAIN`, `SNOW`, `WIND`)
- `recorded_date`: 착용 및 기록 일자

# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 REST API 규격서

- **기본 Base URL**: `http://localhost:8000/api/v1`
- **버전**: v1.0.0
- **인증 방식**: HTTP Bearer JWT Access Token (`Authorization: Bearer <token>`)
- **공통 응답 형식**: JSON (`Content-Type: application/json; charset=utf-8`)

---

## 📌 목차
1. [공통 규격 및 에러 코드](#1-공통-규격-및-에러-코드)
2. [공통 도메인 열거형 (Enums)](#2-공통-도메인-열거형-enums)
3. [1. 사용자 인증 (Authentication)](#3-사용자-인증-authentication)
   - [POST /auth/register](#post-authregister)
   - [POST /auth/login](#post-authlogin)
   - [GET /auth/me](#get-authme)
4. [2. 의류 관리 및 AI 분석 (Clothes)](#4-의류-관리-및-ai-분석-clothes)
   - [POST /clothes/upload-image](#post-clothesupload-image)
   - [POST /clothes](#post-clothes)
   - [GET /clothes](#get-clothes)
   - [GET /clothes/{clothes_id}](#get-clothesclothes_id)
   - [PUT /clothes/{clothes_id}](#put-clothesclothes_id)
   - [DELETE /clothes/{clothes_id}](#delete-clothesclothes_id)
5. [3. 코디 아카이빙 (Outfits)](#5-코디-아카이빙-outfits)
   - [POST /outfits](#post-outfits)
   - [GET /outfits](#get-outfits)
   - [GET /outfits/{outfit_id}](#get-outfitsoutfit_id)
   - [DELETE /outfits/{outfit_id}](#delete-outfitsoutfit_id)
6. [4. 실시간 날씨 및 날씨 뷰어 (Weather)](#6-실시간-날씨-및-날씨-뷰어-weather)
   - [GET /weather/current](#get-weathercurrent)
   - [GET /weather/matching-outfits](#get-weathermatching-outfits)
7. [5. 지능형 코디 추천 엔진 (Recommendations)](#7-지능형-코디-추천-엔진-recommendations)
   - [POST /recommendations/today](#post-recommendationstoday)
   - [POST /recommendations/pair](#post-recommendationspair)

---

## 1. 공통 규격 및 에러 코드

### 1.1. 표준 에러 응답 형식
```json
{
  "detail": "에러 상세 메시지"
}
```

### 1.2. 주요 HTTP 상태 코드
| 상태 코드 | 명칭 | 설명 |
|:---:|:---|:---|
| `200` | OK | 요청 성공 및 정상 응답 |
| `201` | Created | 신규 리소스 생성 성공 (회원가입, 의류 등록, 코디 생성 등) |
| `400` | Bad Request | 잘못된 요청 문법, 중복 이메일, 빈 파일 업로드 등 |
| `401` | Unauthorized | 유효하지 않거나 만료된 JWT 토큰, 로그인 비밀번호 불일치 |
| `404` | Not Found | 요청한 리소스(의류, 코디 등)가 존재하지 않음 |
| `422` | Unprocessable Entity | Pydantic 스키마 유효성 검증 실패 (필수 필드 누락, 자료형 불일치) |
| `500` | Internal Server Error | 서버 내부 로직 또는 AI 처리 실패 |

---

## 2. 공통 도메인 열거형 (Enums)

- **의류 대분류 (`category`)**: `상의`, `하의`, `아우터`, `신발`, `악세서리`, `원피스`
- **착용 계절 (`season`)**: `봄`, `여름`, `가을`, `겨울`, `사계절`
- **레이어 역할 (`layer_role`)**: `outer`, `top`, `bottom`, `shoes`, `acc`
- **날씨 상태 (`weather_condition`)**: `Clear`, `Clouds`, `Rain`, `Snow`, `Drizzle`, `Thunderstorm`, `Wind`
- **8대 기온 브라켓 (`temperature_bracket`)**:
  - `28℃ 이상` (한여름 민소매, 반팔, 반바지, 린넨)
  - `23~27℃` (초여름 반팔, 얇은 셔츠, 면바지)
  - `20~22℃` (초가을/늦봄 얇은 가디건, 롱슬리브, 청바지)
  - `17~19℃` (봄/가을 맨투맨, 후드티, 바람막이, 슬랙스)
  - `12~16℃` (쌀쌀한 가을 재킷, 셔츠 레이어드, 가디건)
  - `9~11℃` (늦가을 트렌치코트, 야상, 기모 바지)
  - `5~8℃` (초겨울 울 코트, 가죽 자켓, 히트텍)
  - `4℃ 이하` (한겨울 패딩, 두꺼운 코트, 목도리)

---

## 3. 사용자 인증 (Authentication)

### POST `/auth/register`
- **설명**: 신규 회원 가입을 처리합니다.
- **인증 필요**: 없음

#### 요청 (Request)
- **Headers**: `Content-Type: application/json`
- **Body**:
```json
{
  "email": "user@closet.app",
  "password": "SecurePassword123!",
  "nickname": "스타일리스트"
}
```
| 필드명 | 타입 | 필수 여부 | 설명 |
|:---|:---|:---:|:---|
| `email` | String (EmailStr) | 필수 | 사용자 로그인 계정 이메일 |
| `password` | String | 필수 | 비밀번호 (서버에서 bcrypt 해싱) |
| `nickname` | String | 선택 | 사용자 표시 닉네임 (기본값: null) |

#### 응답 (Response)
- **Status `201 Created`**:
```json
{
  "email": "user@closet.app",
  "nickname": "스타일리스트",
  "user_id": 1,
  "created_at": "2026-09-23T14:40:00"
}
```
- **Status `400 Bad Request`**:
```json
{
  "detail": "The user with this email already exists in the system."
}
```

---

### POST `/auth/login`
- **설명**: 이메일/비밀번호 검증 후 JWT Access Token을 발급합니다.
- **인증 필요**: 없음

#### 요청 (Request)
- **Headers**: `Content-Type: application/x-www-form-urlencoded`
- **Body**:
```text
username=user@closet.app&password=SecurePassword123!
```
*(OAuth2PasswordRequestForm 표준 규격으로 `username` 필드에 이메일을 전달합니다)*

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "access_token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "token_type": "bearer"
}
```
- **Status `400 Bad Request`**:
```json
{
  "detail": "Incorrect email or password"
}
```

---

### GET `/auth/me`
- **설명**: 현재 로그인된 사용자의 프로필 정보를 조회합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Authorization: Bearer <access_token>`

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "email": "user@closet.app",
  "nickname": "스타일리스트",
  "user_id": 1,
  "created_at": "2026-09-23T14:40:00"
}
```
- **Status `401 Unauthorized`**:
```json
{
  "detail": "Could not validate credentials"
}
```

---

## 4. 의류 관리 및 AI 분석 (Clothes)

### POST `/clothes/upload-image`
- **설명**: 의류 사진을 업로드하여 `rembg` 배경 제거(누끼 분리)를 수행하고, AI 기반 색상/카테고리/계절감을 1차 감지하여 임시 URL과 분석 결과를 반환합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Content-Type: multipart/form-data`, `Authorization: Bearer <access_token>`
- **Body**:
  - `file`: `UploadFile` (바이너리 이미지 파일 - JPG, PNG, WEBP 권장, 최대 10MB)

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "original_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
  "clean_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
  "detected_attributes": {
    "category": "상의",
    "sub_category": "셔츠/블라우스",
    "color": "Sky Blue",
    "color_hex": "#87CEEB",
    "season": "봄, 가을",
    "pattern": "단색",
    "confidence": 0.88
  }
}
```

---

### POST `/clothes`
- **설명**: 사용자가 검토 및 수정한 최종 의류 메타데이터를 디지털 옷장에 영구 저장합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Content-Type: application/json`, `Authorization: Bearer <access_token>`
- **Body**:
```json
{
  "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
  "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
  "category": "상의",
  "sub_category": "옥스포드 셔츠",
  "color": "Sky Blue",
  "season": "봄, 가을",
  "material": "면 (Cotton)",
  "pattern": "단색",
  "style_tags": "캐주얼, 미니멀, 오피스"
}
```

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "clothes_id": 101,
  "user_id": 1,
  "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
  "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
  "category": "상의",
  "sub_category": "옥스포드 셔츠",
  "color": "Sky Blue",
  "season": "봄, 가을",
  "material": "면 (Cotton)",
  "pattern": "단색",
  "style_tags": "캐주얼, 미니멀, 오피스",
  "created_at": "2026-09-23T14:45:10"
}
```

---

### GET `/clothes`
- **설명**: 현재 사용자의 보유 의류 목록을 필터 조건에 따라 최신순으로 조회합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Query Parameters**:
| 파라미터명 | 타입 | 필수 여부 | 설명 및 예시 |
|:---|:---|:---:|:---|
| `category` | String | 선택 | 대분류 필터 (예: `상의`, `하의`, `아우터`) |
| `season` | String | 선택 | 계절 필터 (예: `봄`, `여름`, `가을`, `겨울`) |
| `color` | String | 선택 | 대표 색상 필터 (예: `Navy`, `Sky Blue`, `Black`) |

#### 응답 (Response)
- **Status `200 OK`**:
```json
[
  {
    "clothes_id": 101,
    "user_id": 1,
    "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
    "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
    "category": "상의",
    "sub_category": "옥스포드 셔츠",
    "color": "Sky Blue",
    "season": "봄, 가을",
    "material": "면 (Cotton)",
    "pattern": "단색",
    "style_tags": "캐주얼, 미니멀",
    "created_at": "2026-09-23T14:45:10"
  },
  {
    "clothes_id": 102,
    "user_id": 1,
    "image_url": "http://localhost:8000/uploads/orig_3c2d1e0f.jpg",
    "clean_image_url": "http://localhost:8000/uploads/clean_3c2d1e0f.png",
    "category": "하의",
    "sub_category": "테이퍼드 슬랙스",
    "color": "Navy",
    "season": "봄, 가을, 사계절",
    "material": "폴리에스터",
    "pattern": "단색",
    "style_tags": "포멀, 미니멀",
    "created_at": "2026-09-23T14:42:00"
  }
]
```

---

### GET `/clothes/{clothes_id}`
- **설명**: 특정 의류의 상세 정보를 조회합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Path Parameter**: `clothes_id` (Integer, 필수)

#### 응답 (Response)
- **Status `200 OK`**: `ClothesResponse` 단일 객체 반환
- **Status `404 Not Found`**:
```json
{
  "detail": "Clothes item not found"
}
```

---

### PUT `/clothes/{clothes_id}`
- **설명**: 특정 의류의 메타데이터(속성, 태그 등)를 수정합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Path Parameter**: `clothes_id` (Integer, 필수)
- **Body**: (수정하려는 필드만 부분 전달 가능)
```json
{
  "color": "Light Blue",
  "season": "봄, 가을",
  "style_tags": "캐주얼, 댄디"
}
```

#### 응답 (Response)
- **Status `200 OK`**: 수정이 반영된 `ClothesResponse` 반환

---

### DELETE `/clothes/{clothes_id}`
- **설명**: 의류를 옷장에서 영구 삭제합니다. (매핑된 코디 테이블에서도 안전하게 제거됨)
- **인증 필요**: `Bearer <token>`

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "message": "Clothes successfully deleted"
}
```

---

## 5. 코디 아카이빙 (Outfits)

### POST `/outfits`
- **설명**: OOTD 코디 세트를 생성하고, 착용 날씨(기온, 체감온도, 날씨상태 등)를 함께 원자적(Atomic)으로 저장합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Content-Type: application/json`, `Authorization: Bearer <access_token>`
- **Body**:
```json
{
  "name": "초가을 댄디 룩",
  "description": "트렌치코트와 옥스포드 셔츠의 깔끔한 조합",
  "rating": 5,
  "items": [
    { "clothes_id": 101, "layer_role": "top", "z_index": 1 },
    { "clothes_id": 102, "layer_role": "bottom", "z_index": 1 },
    { "clothes_id": 105, "layer_role": "outer", "z_index": 2 },
    { "clothes_id": 108, "layer_role": "shoes", "z_index": 0 }
  ],
  "weather": {
    "temperature": 18.5,
    "feels_like": 17.8,
    "weather_condition": "Clear",
    "humidity": 55,
    "wind_speed": 2.1,
    "recorded_date": "2026-09-23"
  }
}
```

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "outfit_id": 501,
  "user_id": 1,
  "name": "초가을 댄디 룩",
  "description": "트렌치코트와 옥스포드 셔츠의 깔끔한 조합",
  "rating": 5,
  "created_at": "2026-09-23T14:48:00",
  "items": [
    {
      "clothes": {
        "clothes_id": 101,
        "user_id": 1,
        "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
        "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
        "category": "상의",
        "sub_category": "옥스포드 셔츠",
        "color": "Sky Blue",
        "season": "봄, 가을",
        "material": "면 (Cotton)",
        "pattern": "단색",
        "style_tags": "캐주얼, 미니멀",
        "created_at": "2026-09-23T14:45:10"
      },
      "layer_role": "top",
      "z_index": 1
    }
  ],
  "weather": {
    "weather_id": 901,
    "outfit_id": 501,
    "temperature": 18.5,
    "feels_like": 17.8,
    "weather_condition": "Clear",
    "humidity": 55,
    "wind_speed": 2.1,
    "recorded_date": "2026-09-23",
    "created_at": "2026-09-23T14:48:00"
  }
}
```

---

### GET `/outfits`
- **설명**: 사용자가 저장한 전체 코디 목록을 최신순으로 조회합니다. (구성 의류 및 날씨 포함)
- **인증 필요**: `Bearer <token>`

#### 응답 (Response)
- **Status `200 OK`**: `List[OutfitResponse]` 반환

---

### GET `/outfits/{outfit_id}`
- **설명**: 특정 코디의 상세 정보 및 당시 날씨 카드를 조회합니다.
- **인증 필요**: `Bearer <token>`

#### 응답 (Response)
- **Status `200 OK`**: `OutfitResponse` 단일 객체 반환
- **Status `404 Not Found`**:
```json
{
  "detail": "Outfit not found"
}
```

---

### DELETE `/outfits/{outfit_id}`
- **설명**: 특정 코디를 삭제합니다. (매핑 테이블 및 날씨 기록도 CASCADE 삭제됨)
- **인증 필요**: `Bearer <token>`

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "message": "Outfit successfully deleted"
}
```

---

## 6. 실시간 날씨 및 날씨 뷰어 (Weather)

### GET `/weather/current`
- **설명**: 위도/경도를 기반으로 실시간 기온, 체감온도 및 한국 기후에 맞춘 기온 브라켓별 의류 카테고리 권장 사항을 응답합니다.
- **인증 필요**: 없음 (또는 옵셔널 토큰)

#### 요청 (Request)
- **Query Parameters**:
| 파라미터명 | 타입 | 기본값 | 설명 |
|:---|:---|:---:|:---|
| `lat` | Float | 37.5665 | GPS 위도 (기본값: 서울시청) |
| `lon` | Float | 126.9780 | GPS 경도 (기본값: 서울시청) |

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "temperature": 18.2,
  "feels_like": 17.5,
  "weather_condition": "Clear",
  "description": "맑고 쾌청한 가을 날씨",
  "humidity": 52,
  "wind_speed": 1.9,
  "temperature_bracket": "17~19℃",
  "recommended_categories": ["맨투맨", "후드티", "얇은 니트", "가디건", "청바지", "슬랙스"]
}
```

---

### GET `/weather/matching-outfits`
- **설명**: 특정 기준 기온(±오차 범위) 및 날씨 조건과 일치하는 과거 착용 코디 세트 목록을 추천/조회합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Query Parameters**:
| 파라미터명 | 타입 | 필수 여부 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `temperature` | Float | 필수 | - | 기준 기온 (섭씨 ℃, 예: 18.0) |
| `temp_tolerance` | Float | 선택 | 3.5 | 기온 오차 허용 범위 (±℃) |
| `weather_condition` | String | 선택 | null | 특정 기상 상태 필터링 (예: `Rain`, `Clear`) |

#### 응답 (Response)
- **Status `200 OK`**: `List[OutfitResponse]` (만족도 rating 높은 순 정렬)

---

## 7. 지능형 코디 추천 엔진 (Recommendations)

### POST `/recommendations/today`
- **설명**: 오늘 날씨(기온, 체감온도, 날씨상태)와 사용자의 보유 의류 목록을 분석하여, 색상 조화 이론과 기온 적합도를 결합한 최적의 풀코디(상의, 하의, 아우터, 신발) 상위 3세트를 제안합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Content-Type: application/json`, `Authorization: Bearer <access_token>`
- **Body**:
```json
{
  "temperature": 18.0,
  "feels_like": 17.2,
  "weather_condition": "Clear",
  "preferred_style": "미니멀"
}
```

#### 응답 (Response)
- **Status `200 OK`**:
```json
[
  {
    "title": "내추럴 톤온톤 데일리 룩",
    "match_score": 94,
    "color_harmony": "Tone-on-tone (톤온톤)",
    "temperature_advice": "18℃ 기온에 알맞은 가벼운 셔츠와 슬랙스 조합입니다.",
    "top": {
      "clothes_id": 101,
      "user_id": 1,
      "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
      "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
      "category": "상의",
      "sub_category": "옥스포드 셔츠",
      "color": "Sky Blue",
      "season": "봄, 가을",
      "material": "면",
      "pattern": "단색",
      "style_tags": "캐주얼, 미니멀",
      "created_at": "2026-09-23T14:45:10"
    },
    "bottom": {
      "clothes_id": 102,
      "user_id": 1,
      "image_url": "http://localhost:8000/uploads/orig_3c2d1e0f.jpg",
      "clean_image_url": "http://localhost:8000/uploads/clean_3c2d1e0f.png",
      "category": "하의",
      "sub_category": "테이퍼드 슬랙스",
      "color": "Navy",
      "season": "봄, 가을",
      "material": "폴리에스터",
      "pattern": "단색",
      "style_tags": "포멀, 미니멀",
      "created_at": "2026-09-23T14:42:00"
    },
    "outer": null,
    "shoes": {
      "clothes_id": 108,
      "user_id": 1,
      "image_url": "http://localhost:8000/uploads/orig_8d9e0f1a.jpg",
      "clean_image_url": "http://localhost:8000/uploads/clean_8d9e0f1a.png",
      "category": "신발",
      "sub_category": "페니 로퍼",
      "color": "Black",
      "season": "사계절",
      "material": "가죽",
      "pattern": "단색",
      "style_tags": "클래식",
      "created_at": "2026-09-23T14:44:00"
    }
  }
]
```

---

### POST `/recommendations/pair`
- **설명**: 사용자가 선택한 특정 의류(`clothes_id`)를 기준으로, 옷장 내 다른 카테고리 옷 중 색상환 이론(보색, 톤온톤, 무채색 매칭)에 가장 잘 어울리는 아이템들을 매칭 점수와 함께 제안합니다.
- **인증 필요**: `Bearer <token>`

#### 요청 (Request)
- **Headers**: `Content-Type: application/json`, `Authorization: Bearer <access_token>`
- **Body**:
```json
{
  "clothes_id": 101
}
```

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "target_item": {
    "clothes_id": 101,
    "user_id": 1,
    "image_url": "http://localhost:8000/uploads/orig_7a8f9c1b.jpg",
    "clean_image_url": "http://localhost:8000/uploads/clean_7a8f9c1b.png",
    "category": "상의",
    "sub_category": "옥스포드 셔츠",
    "color": "Sky Blue",
    "season": "봄, 가을",
    "material": "면",
    "pattern": "단색",
    "style_tags": "캐주얼, 미니멀",
    "created_at": "2026-09-23T14:45:10"
  },
  "recommended_items": [
    {
      "item": {
        "clothes_id": 102,
        "user_id": 1,
        "image_url": "http://localhost:8000/uploads/orig_3c2d1e0f.jpg",
        "clean_image_url": "http://localhost:8000/uploads/clean_3c2d1e0f.png",
        "category": "하의",
        "sub_category": "테이퍼드 슬랙스",
        "color": "Navy",
        "season": "봄, 가을",
        "material": "폴리에스터",
        "pattern": "단색",
        "style_tags": "포멀, 미니멀",
        "created_at": "2026-09-23T14:42:00"
      },
      "harmony_type": "Tone-on-tone (톤온톤)",
      "score": 95,
      "reason": "스카이블루 상의와 네이비 하의의 블루 계열 톤온톤 매칭으로 안정감 있고 세련된 무드를 연출합니다."
    },
    {
      "item": {
        "clothes_id": 106,
        "user_id": 1,
        "image_url": "http://localhost:8000/uploads/orig_4f5e6d7c.jpg",
        "clean_image_url": "http://localhost:8000/uploads/clean_4f5e6d7c.png",
        "category": "하의",
        "sub_category": "크림 와이드 치노 팬츠",
        "color": "Beige",
        "season": "사계절",
        "material": "면",
        "pattern": "단색",
        "style_tags": "캐주얼",
        "created_at": "2026-09-23T14:43:10"
      },
      "harmony_type": "Neutral Balance (뉴트럴 조화)",
      "score": 90,
      "reason": "밝은 파스텔 블루와 소프트 베이지의 부드럽고 화사한 뉴트럴 밸런스입니다."
    }
  ]
}
```
- **Status `404 Not Found`**:
```json
{
  "detail": "Selected clothing item not found"
}
```

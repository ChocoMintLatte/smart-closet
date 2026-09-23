# 스마트 디지털 옷장 무상태(Stateless) AI & 날씨 백엔드 API 규격서

- **기본 Base URL**: `http://localhost:8000/api/v1`
- **아키텍처 모델**: 하이브리드 반 로컬 (Stateless Backend AI Worker)
- **인증 필요 여부**: 없음 (서버 측 회원가입/로그인 불필요, 누구나 즉시 호출 가능)
- **데이터 보존 원칙**: **Zero Data Retention** (개인 사진 및 메타데이터를 서버에 영구 저장하지 않음)
- **문서 버전**: v2.0

> 💡 **안내**: 사용자의 옷장 목록, 코디 조합(OOTD), 착용 일기 등의 모든 CRUD는 **스마트폰 로컬 SQLite**에서 처리되므로 서버 API를 호출하지 않습니다.  
> 백엔드 API는 오직 모바일에서 처리하기 무거운 **[AI 배경 제거 / 비전 분석]**과 **[날씨 API 키 보안 프록시]**만을 전담합니다.

---

## 📌 엔드포인트 목록 요약

| Method | Endpoint | 설명 | 요청 형식 | 응답 형식 |
|---|---|---|---|---|
| `POST` | `/ai/segment-and-tag` | **[핵심]** 원스톱 누끼 제거(PNG) + 대표 색상/속성 자동 분석 | `multipart/form-data` | `application/json` |
| `POST` | `/ai/remove-bg` | 순수 배경 제거 전용 (투명 PNG 바이너리 스트림 반환) | `multipart/form-data` | `image/png` |
| `GET` | `/weather/current` | GPS 위경도 기반 실시간 날씨 및 8대 기온 브라켓 정보 조회 | Query Params | `application/json` |
| `GET` | `/health` | 서버 헬스체크 및 AI 모델 로딩 상태 확인 | None | `application/json` |

---

## 1. AI 비전 파이프라인 (AI Worker)

### POST `/ai/segment-and-tag`
- **설명**: 모바일에서 촬영한 옷 사진을 받아 `rembg` (U-Net) 엔진으로 배경을 투명하게 제거하고, 유효 의류 영역 픽셀을 분석하여 대표 색상 및 1차 카테고리/계절감을 원스톱으로 반환합니다.
- **처리 시간**: 평균 1.5 ~ 3.0초
- **프라이버시 보장**: 연산 완료 즉시 서버 메모리 및 임시 버퍼에서 파기됩니다.

#### 요청 (Request)
- **Headers**: `Content-Type: multipart/form-data`
- **Form Data**:
  - `file`: `UploadFile` (바이너리 이미지 - JPG, PNG, WEBP, HEIC 지원 / 최대 15MB)

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "clean_image_base64": "iVBORw0KGgoAAAANSUhEUgAA...",
  "detected_attributes": {
    "category": "상의",
    "sub_category": "셔츠/블라우스",
    "color": "Sky Blue",
    "color_hex": "#87CEEB",
    "season": "봄, 가을",
    "pattern": "단색",
    "confidence": 0.91
  }
}
```
| 필드명 | 타입 | 설명 |
|:---|:---|:---|
| `clean_image_base64` | String | 배경이 투명하게 제거된 PNG 이미지의 Base64 인코딩 문자열 (모바일에서 로컬 파일로 디코딩 저장) |
| `detected_attributes.category` | String | 추론된 대분류 (`상의`, `하의`, `아우터`, `신발`, `악세서리`) |
| `detected_attributes.sub_category` | String | 추론된 소분류 (예: `셔츠/블라우스`, `슬랙스`, `패딩`) |
| `detected_attributes.color` | String | 대표 색상 영문명 (예: `Sky Blue`, `Navy`, `Beige`, `Black`) |
| `detected_attributes.color_hex` | String | 대표 색상 16진수 코드 (예: `#87CEEB`) |
| `detected_attributes.season` | String | 추천 계절 (예: `봄, 가을`, `여름`, `겨울`, `사계절`) |
| `detected_attributes.pattern` | String | 패턴 무늬 (`단색`, `스트라이프`, `체크`, `그래픽`) |
| `detected_attributes.confidence` | Float | AI 예측 신뢰도 (0.0 ~ 1.0) |

- **Status `400 Bad Request`**:
```json
{
  "detail": "Empty or invalid image file uploaded"
}
```

---

### POST `/ai/remove-bg`
- **설명**: 메타데이터 분석 없이 투명 PNG 바이너리 스트림만 초고속으로 수신하고 싶을 때 사용하는 전용 엔드포인트입니다.

#### 요청 (Request)
- **Headers**: `Content-Type: multipart/form-data`
- **Form Data**: `file` (바이너리 이미지)

#### 응답 (Response)
- **Status `200 OK`**: `Content-Type: image/png` (순수 바이너리 스트림 반환)

---

## 2. 날씨 프록시 & 브라켓 가공 (Weather Proxy)

### GET `/weather/current`
- **설명**: 모바일 GPS의 위도/경도를 수신하여, 서버에 안전하게 보관된 OpenWeatherMap API Key로 기상 데이터를 조회하고 한국형 8대 기온 브라켓 및 옷차림 가이드를 반환합니다.
- **캐싱(Cache)**: 반경 5km 내 동일 지역은 서버 메모리에 30분간 캐싱되어 외부 API 호출을 최소화합니다.

#### 요청 (Request)
- **Query Parameters**:
| 파라미터명 | 타입 | 필수 여부 | 기본값 | 설명 |
|:---|:---|:---:|:---:|:---|
| `lat` | Float | 선택 | 37.5665 | GPS 위도 (기본값: 서울시청) |
| `lon` | Float | 선택 | 126.9780 | GPS 경도 (기본값: 서울시청) |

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
  "recommended_categories": ["맨투맨", "후드티", "바람막이", "가디건", "청바지", "슬랙스"]
}
```

---

## 3. 시스템 헬스체크 (System)

### GET `/health`
- **설명**: 백엔드 서버 및 `rembg` AI 모델 인스턴스 정상 로딩 여부를 확인합니다.

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "status": "healthy",
  "ai_engine": "rembg (u2net)",
  "version": "1.0.0"
}
```

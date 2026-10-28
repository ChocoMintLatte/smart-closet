# 스마트 디지털 옷장 무상태(Stateless) AI & 날씨 백엔드 API 규격서

- **기본 Base URL**: `http://localhost:8000/api/v1`
- **아키텍처 모델**: 하이브리드 반 로컬 (Stateless Backend AI Worker)
- **인증 필요 여부**: 없음 (서버 측 회원가입/로그인 불필요, 누구나 즉시 호출 가능)
- **데이터 보존 원칙**: **Zero Data Retention** (개인 사진 및 메타데이터를 서버에 영구 저장하지 않음)
- **문서 버전**: v2.2 (4~5주차 실측 및 날씨 프록시·캐시·오류 계약 반영)

> 💡 **안내**: 사용자의 옷장 목록, 코디 조합(OOTD), 착용 일기 등의 모든 CRUD는 **스마트폰 로컬 SQLite**에서 처리되므로 서버 API를 호출하지 않습니다.  
> 백엔드 API는 오직 모바일에서 처리하기 무거운 **[AI 배경 제거 / 비전 분석]**과 **[날씨 API 키 보안 프록시]**만을 전담합니다.

---

## 📌 엔드포인트 목록 요약

| Method | Endpoint | 설명 | 요청 형식 | 응답 형식 |
|---|---|---|---|---|
| `POST` | `/api/v1/ai/segment-and-tag` | **[핵심]** 원스톱 누끼 제거(PNG Base64) + 전경 K-Means 대표 색상/참고 카테고리 제안 | `multipart/form-data` | `application/json` |
| `POST` | `/api/v1/ai/remove-bg` | 순수 배경 제거 전용 (투명 PNG 바이너리 스트림 반환) | `multipart/form-data` | `image/png` |
| `GET` | `/api/v1/weather/current` | GPS 위경도 기반 실시간 날씨 및 8대 기온 브라켓 정보 조회 | Query Params | `application/json` |
| `GET` | `/health` | 서버 프로세스 및 AI 세션 준비 상태 확인 (루트 경로) | None | `application/json` |

---

## 1. AI 비전 파이프라인 (AI Worker)

### 공통 입력 계약 및 제한
- **지원 형식**: 단일 정지 이미지 (`JPEG`, `PNG`, `WebP`). HEIC/AVIF는 415 미지원 반환. 애니메이션/다중 프레임 GIF/WebP는 415 미지원 반환.
- **크기 제한**:
  - 단일 이미지 파일 본문: 최대 **15 MiB** (초과 시 413 `IMAGE_TOO_LARGE`)
  - 전체 multipart 요청: 최대 **16 MiB** (초과 시 413 `IMAGE_TOO_LARGE`)
  - 디코딩 해상도: 최대 **20,000,000 픽셀** (한 변 최대 10,000px, DecompressionBomb 방지)
- **전처리 규약**:
  - EXIF 촬영 방향 자동 회전 (`ImageOps.exif_transpose`)
  - 긴 변 기준 최대 1080px 축소 (작은 이미지 불필요 확대 없음)
  - 원본 입력에 알파 채널이 있는 경우 모델 투명도와 합성하여 투명 영역 보존
  - 결과 PNG에서 EXIF/GPS 메타데이터 제거
  - 유효 전경(alpha >= 128) 픽셀이 32개 미만인 경우 422 `NO_FOREGROUND` 반환

### 동시성 및 세션 규약
- 프로세스당 활성 추론 슬롯: **1개** (U-Net 메모리 경합 방지)
- 작업 중 중복 요청 인입 시: 즉시 **HTTP 503 `AI_BUSY`** 및 `Retry-After: 2` 헤더 반환
- 모델 실패 시 원본 이미지를 변환하여 성공인 것처럼 가장하는 폴백을 금지하며 명시적 500 에러 반환

---

### POST `/api/v1/ai/segment-and-tag`
- **설명**: 모바일에서 촬영한 옷 사진을 받아 `rembg` (u2net) 엔진으로 배경을 투명하게 제거하고, 전경 픽셀의 K-Means 분석을 통해 대표 색상 및 bbox 비율 기반 참고용 카테고리를 반환합니다.
- **처리 시간**: 실측 p50: 530.1ms, p95: 585.7ms (목표 3초 이내 충족)
- **프라이버시 보장**: 연산 완료 즉시 임시 디스크 버퍼 close 및 메모리 파기 (Zero Data Retention)

#### 요청 (Request)
- **Headers**: `Content-Type: multipart/form-data`
- **Form Data**:
  - `file`: `UploadFile` (바이너리 이미지 - JPEG, PNG, WebP)

#### 정상 응답 (200 OK)
```json
{
  "clean_image_base64": "iVBORw0KGgoAAAANSUhEUgAA...",
  "detected_attributes": {
    "category": "상의",
    "sub_category": null,
    "color": "Blue",
    "color_hex": "#2864C8",
    "season": null,
    "pattern": null,
    "confidence": 0.0,
    "category_source": "heuristic"
  }
}
```

| 필드명 | 타입 | 설명 |
|:---|:---|:---|
| `clean_image_base64` | String | 배경이 투명하게 제거된 순수 PNG 이미지의 Base64 인코딩 문자열 (data URI prefix 미포함, 8MB 이하) |
| `detected_attributes.category` | String \| null | 전경 bbox 종횡비 기반 참고 제안 (`상의`: 0.8~1.4, `하의`: >1.6, 그 외: `null`) |
| `detected_attributes.sub_category` | null | 4주차 범위에서는 미추론 고정값 `null` |
| `detected_attributes.color` | String | 12색 표준 팔레트 중 가장 가까운 색상명 (`Black`, `White`, `Gray`, `Navy`, `Blue`, `Beige`, `Brown`, `Khaki`, `Green`, `Red`, `Pink`, `Yellow`) |
| `detected_attributes.color_hex` | String | K-Means 1위 클러스터 중심 RGB의 16진수 코드 (`#RRGGBB`) |
| `detected_attributes.season` | null | 색상 기반 임의 추측을 배제한 정직한 `null` (모바일 사용자 기본값 '사계절' 선택) |
| `detected_attributes.pattern` | null | 4주차 범위에서는 미추론 고정값 `null` |
| `detected_attributes.confidence` | Float | 미보정 기본값 `0.0` (UI 퍼센트 환산 표시 금지) |
| `detected_attributes.category_source` | String | 카테고리 제안 출처 (`heuristic` 또는 `unavailable`) |

---

### POST `/api/v1/ai/remove-bg`
- **설명**: 메타데이터 분석 없이 투명 PNG 바이너리 스트림만 수신하는 전용 엔드포인트입니다.
- **동일 규약**: `/api/v1/ai/segment-and-tag`와 동일한 크기/형식 검증, 전경 검사 및 1-슬롯 동시성 제어가 적용됩니다.

#### 요청 (Request)
- **Headers**: `Content-Type: multipart/form-data`
- **Form Data**: `file` (바이너리 이미지)

#### 응답 (Response)
- **Status `200 OK`**: `Content-Type: image/png` (순수 RGBA PNG 스트림 반환)

---

### 공통 AI 오류 계약 (Error Responses)
AI 파이프라인의 모든 에러는 통일된 JSON 구조로 반환됩니다:
`{"detail": {"code": "ERROR_CODE", "message": "사용자 안내 메시지"}}`

| HTTP 상태코드 | code | 설명 및 앱 동작 |
|:---|:---|:---|
| `400 Bad Request` | `INVALID_IMAGE` | 빈 파일 또는 디코딩 불가 이미지 (다른 사진 선택 안내) |
| `413 Payload Too Large` | `IMAGE_TOO_LARGE` | 파일 > 15MB, 요청 > 16MB 또는 2천만 픽셀 초과 |
| `415 Unsupported Media Type` | `UNSUPPORTED_IMAGE` | HEIC/AVIF 또는 애니메이션 GIF (JPEG/PNG/WebP 안내) |
| `422 Unprocessable Entity` | `NO_FOREGROUND` | 전경(alpha >= 128) 픽셀이 32개 미만 (수동 등록 전환) |
| `422 Unprocessable Entity` | `VALIDATION_ERROR` | `file` 멀티파트 필드 누락 등 요청 스키마 위반 |
| `503 Service Unavailable` | `AI_BUSY` | 다른 추론이 실행 중 (헤더 `Retry-After: 2`) |
| `503 Service Unavailable` | `AI_NOT_READY` | AI 모델 세션이 초기화 중이거나 실패한 상태 |
| `500 Internal Server Error` | `AI_PROCESSING_FAILED` | ONNX 연산 중 처리 실패 (수동 등록 지원) |

---

## 2. 날씨 프록시 & 브라켓 가공 (Weather Proxy)

### GET `/api/v1/weather/current`
- **설명**: 모바일 GPS의 위도/경도를 수신하여, 서버 환경변수(`OPENWEATHER_API_KEY`)에만 보관된 OpenWeatherMap API Key로 실시간 기상 데이터를 조회하고 연속적인 한국형 8대 기온 브라켓 및 일반 옷차림 안내 문구를 반환합니다.
- **30분 메모리 캐싱 및 동시 요청 병합(Single-Flight)**:
  - **캐시 키 및 반올림 정책**: 위도(`lat`)·경도(`lon`)를 소수점 둘째 자리(`round(lat, 2)`, `round(lon, 2)`, 약 1.1km 격자, `-0.0`은 `0.0`으로 정규화)로 반올림한 `(lat_r, lon_r)` 튜플을 캐시 키로 사용합니다.
  - **TTL 및 성공 전용 캐싱**: 유효시간(TTL)은 **30분(1,800초)**이며, 성공(`200 OK`) 응답만 캐싱하고 오류 응답은 절대 캐싱하지 않습니다.
  - **최대 크기 제한**: 최대 **128개 지역 엔트리**를 유지하며, 초과 시 만료된 항목을 먼저 정리한 뒤 가장 오래된(LRU) 항목부터 제거합니다.
  - **동시 요청 중복 방지**: 동일 격자 키에 대한 동시 요청은 키별 비동기 락(`asyncio.Lock`)으로 병합하여 외부 OpenWeatherMap 호출을 단 1회만 수행합니다.
  - **시각 보존 및 재시작 초기화**: 기상 관측 시각(`observed_at`)과 서버 최초 조회 시각(`fetched_at`)을 구분하며, 캐시 응답(`cached: true`)에서도 원래의 `observed_at`과 `fetched_at`을 그대로 보존합니다. 프로세스 인메모리 캐시이므로 **서버 재시작 시 캐시는 초기화**됩니다.

#### 요청 (Request)
- **Query Parameters**:
| 파라미터명 | 타입 | 필수 여부 | 기본값 | 검증 규칙 및 설명 |
|:---|:---|:---:|:---:|:---|
| `lat` | Float | 선택 | `37.5665` | GPS 위도 (`-90.0 <= lat <= 90.0`, 유한한 숫자 필수, 기본값: 서울시청) |
| `lon` | Float | 선택 | `126.9780` | GPS 경도 (`-180.0 <= lon <= 180.0`, 유한한 숫자 필수, 기본값: 서울시청) |

#### 정상 응답 (Response `200 OK`)
```json
{
  "temperature": 18.2,
  "feels_like": 17.5,
  "weather_condition": "Clear",
  "description": "맑음",
  "humidity": 52,
  "wind_speed": 1.9,
  "temperature_bracket": "17℃ ~ 19℃ (가을/봄)",
  "recommended_categories": ["얇은 니트", "맨투맨", "가디건", "청바지"],
  "observed_at": "2026-10-28T04:50:00Z",
  "fetched_at": "2026-10-28T05:00:00Z",
  "cache_expires_at": "2026-10-28T05:30:00Z",
  "cached": false,
  "location_name": "Seoul"
}
```

| 필드명 | 타입 | 설명 |
|:---|:---|:---|
| `temperature` | Float | 실제 기온(℃). 8개 기온 구간 분류의 기준값 |
| `feels_like` | Float | 체감 기온(℃). 실제 기온과 별도로 표시 |
| `weather_condition` | String | 기상 상태 요약 (`Clear`, `Clouds`, `Rain`, `Snow` 등) |
| `description` | String | 한국어 기상 상태 설명 |
| `humidity` | Integer | 상대 습도 (`0 ~ 100` %) |
| `wind_speed` | Float | 풍속 (`m/s`, `>= 0.0`) |
| `temperature_bracket` | String | 연속적인 8개 기온 구간 라벨 |
| `recommended_categories` | Array\<String\> | 기온 구간별 일반 옷차림 안내 문구 (6주차 온디바이스 추천 엔진과 구분) |
| `observed_at` | String | 외부 기상 데이터 관측 시각 (UTC ISO-8601) |
| `fetched_at` | String | 서버가 외부 API로부터 데이터를 조회한 시각 (UTC ISO-8601, 캐시 응답 시에도 최초 조회 시각 유지) |
| `cache_expires_at` | String | 서버 캐시 및 날씨 유효기간 만료 시각 (`fetched_at + 30분`, UTC ISO-8601) |
| `cached` | Boolean | 메모리 캐시 적중 여부 (`false`: 신규 외부 조회, `true`: 캐시 응답) |
| `location_name` | String \| null | 관측 지역명 (선택) |

#### 연속적인 8개 기온 구간 (8 Temperature Brackets)
모든 유한 실수 기온(`temperature`)이 빈 구간 없이 정확히 하나의 구간에 속하도록 반열린 구간(`[low, high)`)으로 분류합니다:

| 구간 | 조건 (실제 기온 `t`) | `temperature_bracket` | `recommended_categories` |
|:---:|:---|:---|:---|
| 1 | `t >= 28℃` | `28℃ 이상 (한여름)` | `["반팔", "민소매", "반바지", "린넨 셔츠", "샌들"]` |
| 2 | `23℃ <= t < 28℃` | `23℃ ~ 27℃ (초여름/늦봄)` | `["반팔", "얇은 셔츠", "면바지", "반바지"]` |
| 3 | `20℃ <= t < 23℃` | `20℃ ~ 22℃ (선선한 봄/가을)` | `["긴팔 티", "블라우스", "슬랙스", "얇은 가디건"]` |
| 4 | `17℃ <= t < 20℃` | `17℃ ~ 19℃ (가을/봄)` | `["얇은 니트", "맨투맨", "가디건", "청바지"]` |
| 5 | `12℃ <= t < 17℃` | `12℃ ~ 16℃ (환절기 쌀쌀함)` | `["자켓", "가디건", "야상", "청바지", "슬랙스"]` |
| 6 | `9℃ <= t < 12℃` | `9℃ ~ 11℃ (초겨울/늦가을)` | `["트렌치코트", "자켓", "도톰한 니트", "기모바지"]` |
| 7 | `5℃ <= t < 9℃` | `5℃ ~ 8℃ (겨울 시작)` | `["울 코트", "가죽 자켓", "히트텍", "니트"]` |
| 8 | `t < 5℃` | `4℃ 이하 (한겨울 추위)` | `["롱패딩", "숏패딩", "두꺼운 코트", "목도리", "기모 의류"]` |

#### 날씨 프록시 오류 계약 (Error Responses)
실패를 고정 모의 날씨의 정상 응답(`200 OK`)으로 바꾸지 않으며, `{"detail": {"code": "ERROR_CODE", "message": "사용자 안내 메시지"}}` 형식을 반환합니다. API 키는 응답 및 로그에 절대 노출되지 않습니다.

| HTTP 상태코드 | `code` | 설명 및 앱 동작 |
|:---|:---|:---|
| `422 Unprocessable Entity` | `INVALID_COORDINATES` | 위도(`-90~90`)·경도(`-180~180`) 범위 초과, `NaN`/`Inf`, 숫자 파싱 불가 |
| `503 Service Unavailable` | `WEATHER_API_KEY_MISSING` | 서버 환경변수 `OPENWEATHER_API_KEY` 미설정 |
| `502 Bad Gateway` | `WEATHER_UPSTREAM_AUTH_ERROR` | 외부 OpenWeatherMap 인증 실패 (`401`/`403`) |
| `429 Too Many Requests` | `WEATHER_RATE_LIMITED` | 외부 OpenWeatherMap 호출 한도 초과 (`429`) |
| `504 Gateway Timeout` | `WEATHER_UPSTREAM_TIMEOUT` | 외부 기상 서비스 요청 타임아웃 (`5.0초`) |
| `502 Bad Gateway` | `WEATHER_UPSTREAM_ERROR` | 외부 서버 오류, 네트워크 단절, 비정상 JSON 또는 필수 기상 필드 누락/손상 |

---

## 3. 시스템 헬스체크 (System)

### GET `/health`
- **설명**: 백엔드 프로세스 활성 상태 및 `rembg` AI 모델 세션의 로딩/워밍업 완료 상태를 분리 확인합니다.

#### 응답 (Response)
- **Status `200 OK`**:
```json
{
  "status": "healthy",
  "service": "smart-closet-ai-worker",
  "version": "2.0.0",
  "rembg_available": true,
  "ai_ready": true,
  "model": "u2net"
}
```
> ※ 모델 로딩 실패 시에도 프로세스 모니터링을 위해 HTTP 200을 반환하며, `status: "degraded"`, `ai_ready: false`로 표시됩니다.

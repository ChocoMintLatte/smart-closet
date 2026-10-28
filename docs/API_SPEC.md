# 스마트 디지털 옷장 무상태(Stateless) AI & 날씨 백엔드 API 규격서

- **기본 Base URL**: `http://localhost:8000/api/v1`
- **아키텍처 모델**: 하이브리드 반 로컬 (Stateless Backend AI Worker)
- **인증 필요 여부**: 없음 (서버 측 회원가입/로그인 불필요, 누구나 즉시 호출 가능)
- **데이터 보존 원칙**: **Zero Data Retention** (개인 사진 및 메타데이터를 서버에 영구 저장하지 않음)
- **문서 버전**: v2.1 (4주차 실측 및 계약 반영)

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
- **설명**: 모바일 GPS의 위도/경도를 수신하여, 서버에 안전하게 보관된 OpenWeatherMap API Key로 기상 데이터를 조회하고 한국형 8대 기온 브라켓 및 옷차림 가이드를 반환합니다.
- **캐싱(Cache)**: 동일 지역 좌표는 서버 메모리에 30분간 캐싱되어 외부 API 호출을 최소화합니다.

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

# 5주차 설계: 실시간 날씨 프록시·캐싱 및 OOTD 로컬 아카이빙

- **작성일**: 2026-10-28
- **문서 버전**: v1.0 (5주차 구현 기준 설계)
- **근거 문서**: `docs/IMPLEMENTATION_PLAN_10WEEKS.md`, `docs/ARCHITECTURE.md`, `docs/REQUIREMENTS.md`, `docs/API_SPEC.md`, `docs/ERD.md`, `docs/WEEK4_REVIEW.md`, `docs/WEEK4_REPORT.md`

---

## 1. 기준과 작업 범위 및 4주차 상태 대조

### 1.1. 작업 기준 및 보존 원칙
- 기존 작업 트리의 사용자 변경, 로컬 의류 데이터(`clothes`), 원본 및 누끼 사진(`test_sandbox/clothes/` 등)을 모두 보존한다.
- **이번 주(5주차) 구현 범위**:
  1. 실제 OpenWeatherMap 연동 날씨 프록시(`GET /api/v1/weather/current`) 및 30분 메모리 캐싱
  2. 빈틈 없는 연속 8개 기온 구간 분류(`temperature` 실제 기온 기준, `feels_like` 별도 표시)
  3. 모바일 GPS 위치 획득·권한/타임아웃 예외 처리·서울 기본 위치 폴백 및 날씨 상태 관리(추천 API 호출과 분리)
  4. 모바일 로컬 SQLite `OutfitDao` (`outfits`, `outfit_clothes`, `outfit_weather` 원자적 트랜잭션 CRUD)
  5. 저장 당시 날씨 스냅샷 보존 및 ‘날씨 없이 저장’ 지원
  6. 기준 기온 `±3.5℃`(양 끝 포함) 과거 코디 로컬 조회 및 날씨 상태 필터
  7. 옷장 다중 선택 → 코디 저장 모달/캔버스 → 코디 목록·상세·수정·삭제 → 기온별 과거 코디 조회 최소 UI 및 자동화 테스트
- **범위 외(제외 항목)**:
  - 6주차 온디바이스(Dart) 색상 조화 및 가중치 코디 추천 알고리즘
  - 7주차 홈 대시보드 디자인 고도화
  - 8주차 자유 드래그&드롭 배치 캔버스 고도화

### 1.2. 4주차 검수(`WEEK4_REVIEW.md`) 및 보고서(`WEEK4_REPORT.md`) 코드 대조 결과
현재 코드와 테스트를 직접 대조한 결과는 다음과 같다:
- **F1 (PNG 구조 및 응답 크기 상한)**: `mobile/lib/models/ai_analysis_result.dart`의 `validatePngStructure`(8바이트 시그니처, `IHDR` 1080px 상한, `IDAT`, `IEND` 청크 및 후행 바이트 검사)와 `mobile/lib/core/network/api_service.dart`의 12MiB 제한이 구현되어 있으며 `mobile/test/reproduction_f1_f4_f5_test.dart`에서 검증된다.
- **F2 (CPU 파이프라인 워커 분리 및 조기 503)**: `backend/app/api/v1/endpoints/ai.py` 및 `image_pipeline.py`에서 슬롯 획득 후 워커 스레드 내에서 전처리·추론·색상 분석·인코딩을 수행하도록 수정되어 있으며 `backend/tests/test_reproduction_f2_f3.py`에서 검증된다.
- **F3 (디코딩 전 화소/차원 제한)**: `Image.open` 직후 `img.load()` 호출 전에 `10,000px` 및 `20,000,000px`, 다중 프레임을 차단하며 `413 IMAGE_TOO_LARGE` / `415 UNSUPPORTED_IMAGE`를 반환한다.
- **F4 (카테고리 명시적 확인)**: `mobile/lib/screens/clothes_add_screen.dart`에서 신규 등록 시 `_categoryConfirmed`가 `true`여야 저장 가능하도록 반영되어 있다.
- **F5 (파일 핸들 정리)**: `mobile/lib/core/storage/local_file_manager.dart`의 `saveCleanImageFromBase64`에서 `RandomAccessFile`을 `finally`에서 닫도록 구현되어 있다. 단, 쓰기/플러시 중 예외 발생 시 임시 파일(`tempFile`) 삭제가 누락될 수 있는 경로가 있어 이번 작업에서 안전하게 정리되도록 보완한다.
- **F6 (위젯 상태 전이 테스트 및 미검증 분리)**: `mobile/test/clothes_add_screen_test.dart`에 8개 상태 전이 테스트가 존재한다. 실사진 12장 품질 평가와 물리 기기 E2E 3초 측정은 환경 제약상 미검증 항목으로 별도 유지한다.

---

## 2. 단계 0 — 현재 구현 분석 및 데이터 계약 확정

### 2.1. 전환 대상 현황
| 파일 | 현재 문제점 | 5주차 전환 설계 |
|---|---|---|
| `backend/app/services/weather_service.py` | API 키 누락·외부 호출 실패 시 고정 모의 날씨(18.5℃)를 200 OK로 반환, 30분 캐시 없음, 상한이 `27.9` 등으로 되어 있어 `27.95℃` 같은 소수점 경계에 빈 구간 발생 | 환경변수 키 검증, 구분 가능한 명시적 오류(`AIException`/공통 에러 포맷), 30분 메모리 캐시 및 동시 요청 병합(Single-Flight), 반열린 구간 `[low, high)` 8개 기온 브라켓 적용 |
| `mobile/lib/providers/weather_provider.dart` | 날씨 조회 직후 서버 추천 API(`/recommendations/today`)를 연쇄 호출하여 추천 실패 시 날씨 상태까지 영향받음, 위치 권한/기본 위치/만료·오래된(stale) 상태 구분 없음 | 위치 서비스 연동, 추천 API 호출 분리, `loading`/`success`/`stale`/`error` 구분, 조회 시각(`fetchedAt`)·유효기간(30분)·기본 위치(서울) 여부 표시, 세대 번호(`_requestId`)로 늦은 응답 무시 |
| `mobile/lib/providers/outfit_provider.dart` | 코디 저장·목록 조회·기온별 조회가 레거시 서버 API(`/outfits`)에 의존함 | 로컬 SQLite `OutfitDao` 기반으로 전면 전환, 비동기 조회 세대 번호 적용, 중복 저장 방지 |
| `mobile/lib/models/outfit.dart` | 서버 모델의 필수 `userId` 의존성이 남아 있고 SQLite 직렬화/입력 모델이 부족함 | `userId` 필수 의존성 제거(로컬 단일 사용자), `OutfitItemInput`, `OutfitWeatherInfo`, `Outfit` 로컬 매핑 정비 |
| `mobile/lib/core/database/database_helper.dart` | DB 버전 2에 `outfits`, `outfit_clothes`, `outfit_weather` 테이블과 `idx_weather_temp` 인덱스가 존재하나, `v1 -> v2` 업그레이드 시 코디 테이블 보장 로직 보완 가능, `OutfitDao` 미구현 | `v1 -> v2` 마이그레이션 시 코디 관련 테이블/인덱스 `IF NOT EXISTS` 보장, `mobile/lib/core/database/outfit_dao.dart` 신규 구현 |

---

### 2.2. 백엔드 날씨 프록시 계약 (`GET /api/v1/weather/current`)

#### 1) 요청 파라미터 및 검증
- `lat` (Query, float, 기본값 `37.5665`): 위도. 유한한 실수(`math.isfinite`)이며 `-90.0 <= lat <= 90.0`이어야 한다.
- `lon` (Query, float, 기본값 `126.9780`): 경도. 유한한 실수(`math.isfinite`)이며 `-180.0 <= lon <= 180.0`이어야 한다.
- 범위 밖이거나 숫자가 아닌 값, `NaN`/`Inf` 입력 시 HTTP `422` 및 `{"detail": {"code": "INVALID_COORDINATES", "message": "..."}}`를 반환한다.

#### 2) 정상 응답 (`200 OK`, `WeatherCurrentResponse`)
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
- `observed_at`: 외부 기상청/OpenWeatherMap의 기상 관측 시각(`dt` Unix timestamp → UTC ISO-8601). 외부 응답에 유효한 `dt`가 없으면 `fetched_at`을 사용한다.
- `fetched_at`: 서버가 외부 API로부터 응답을 수신한 시각(UTC ISO-8601). **캐시 적중 시에도 최초 조회 시점의 `fetched_at`과 `observed_at`을 그대로 보존**한다.
- `cache_expires_at`: 캐시 만료 시각(`fetched_at + 30분`, UTC ISO-8601).
- `cached`: 최초 외부 조회 시 `false`, 메모리 캐시 적중 시 `true`.

#### 3) 오류 응답 계약
기존 `detail.code` / `detail.message` 형식(`{"detail": {"code": "...", "message": "..."}}`)을 일관되게 유지하며, 실패를 고정 모의 날씨의 정상 응답(200 OK)으로 위장하지 않는다. API 키는 응답 본문이나 로그에 절대 노출하지 않는다.

| HTTP 상태 | `detail.code` | 발생 조건 | 사용자/클라이언트 의미 |
|:---:|:---|:---|:---|
| `422` | `INVALID_COORDINATES` | 위도(`-90~90`)·경도(`-180~180`) 범위 초과, `NaN`/`Inf`, 숫자 파싱 불가 | 좌표 입력 오류 안내 |
| `503` | `WEATHER_API_KEY_MISSING` | 서버 환경변수 `OPENWEATHER_API_KEY` 미설정(빈 값 또는 예시 플레이스홀더) | 서버 기상 키 미설정 안내 (날씨 없이 코디 저장 가능) |
| `502` | `WEATHER_UPSTREAM_AUTH_ERROR` | OpenWeatherMap `401` 또는 `403` 응답 | 외부 기상 API 인증 실패 |
| `429` | `WEATHER_RATE_LIMITED` | OpenWeatherMap `429` 호출 한도 초과 | 잠시 후 재시도 안내 |
| `504` | `WEATHER_UPSTREAM_TIMEOUT` | 외부 요청 타임아웃(`5.0초` 기본값) | 기상 서버 응답 지연 |
| `502` | `WEATHER_UPSTREAM_ERROR` | 외부 5xx/기타 4xx, 네트워크 연결 실패, 비정상 JSON, 필수 필드(`main.temp`, `main.feels_like`, `weather[0].main` 등) 누락/비유한 값 | 외부 기상 서비스 일시 오류 |

---

### 2.3. 30분 메모리 캐시 및 동시 요청 제어 정책
1. **좌표 반올림 및 캐시 키**:
   - 위도·경도를 소수점 둘째 자리로 반올림(`round(lat, 2)`, `round(lon, 2)`, `-0.0`은 `0.0`으로 정규화)하여 `(lat_r, lon_r)` 튜플을 캐시 키로 사용한다(약 1.1km 반경 격자).
2. **TTL 및 성공 응답 전용 캐싱**:
   - TTL은 **30분(1,800초)**이다.
   - 성공(`200 OK`) 응답만 캐시에 저장하며, 모든 예외/오류 응답은 캐싱하지 않는다.
3. **최대 크기 제한**:
   - 캐시 최대 크기는 **128개 지역 엔트리**로 제한한다.
   - 새 엔트리 저장 시 만료된 엔트리를 먼저 제거하고, 여전히 128개를 초과하면 가장 먼저 저장/조회된(LRU/FIFO) 엔트리를 제거한다.
4. **동시 요청 중복 방지 (Single-Flight)**:
   - 동일 캐시 키에 대해 동시에 여러 요청이 도착하면 키별 비동기 락(`asyncio.Lock`)을 통해 첫 요청만 외부 API를 호출하고, 대기 중인 요청은 첫 요청이 채운 캐시 결과를 즉시 공유한다.
5. **시각 보존 및 서버 재시작 초기화**:
   - 캐시 엔트리는 최초 조회 시의 `observed_at`, `fetched_at`, `cache_expires_at`을 보관하며, 캐시 응답 시 `cached: true`로 설정하되 시각 필드는 최초 값을 그대로 반환한다.
   - 본 캐시는 프로세스 메모리 기반이므로 **서버 재시작 시 캐시가 초기화되는 구조**이다.

---

### 2.4. 연속적인 8개 기온 구간 분류
실제 기온(`temperature`)을 기준으로 모든 유한 실수 기온이 정확히 하나의 구간에 속하도록 반열린 구간(`[하한, 상한)`)으로 정의한다. 체감온도(`feels_like`)는 분류 기준이 아닌 별도 표시 정보로 제공한다. `recommended_categories`는 기상 브리핑용 일반 옷차림 안내 문구이며 6주차 온디바이스 추천 엔진과 분리된다.

| 구간 | 조건 (실제 기온 `t`) | `temperature_bracket` | `recommended_categories` (옷차림 안내 문구) |
|:---:|:---|:---|:---|
| 1 | $t \ge 28.0\text{℃}$ | `28℃ 이상 (한여름)` | `["반팔", "민소매", "반바지", "린넨 셔츠", "샌들"]` |
| 2 | $23.0\text{℃} \le t < 28.0\text{℃}$ | `23℃ ~ 27℃ (초여름/늦봄)` | `["반팔", "얇은 셔츠", "면바지", "반바지"]` |
| 3 | $20.0\text{℃} \le t < 23.0\text{℃}$ | `20℃ ~ 22℃ (선선한 봄/가을)` | `["긴팔 티", "블라우스", "슬랙스", "얇은 가디건"]` |
| 4 | $17.0\text{℃} \le t < 20.0\text{℃}$ | `17℃ ~ 19℃ (가을/봄)` | `["얇은 니트", "맨투맨", "가디건", "청바지"]` |
| 5 | $12.0\text{℃} \le t < 17.0\text{℃}$ | `12℃ ~ 16℃ (환절기 쌀쌀함)` | `["자켓", "가디건", "야상", "청바지", "슬랙스"]` |
| 6 | $9.0\text{℃} \le t < 12.0\text{℃}$ | `9℃ ~ 11℃ (초겨울/늦가을)` | `["트렌치코트", "자켓", "도톰한 니트", "기모바지"]` |
| 7 | $5.0\text{℃} \le t < 9.0\text{℃}$ | `5℃ ~ 8℃ (겨울 시작)` | `["울 코트", "가죽 자켓", "히트텍", "니트"]` |
| 8 | $t < 5.0\text{℃}$ | `4℃ 이하 (한겨울 추위)` | `["롱패딩", "숏패딩", "두꺼운 코트", "목도리", "기모 의류"]` |

---

### 2.5. 모바일 위치·날씨 상태 및 유효기간 정책
1. **위치 획득 및 예외 처리**:
   - `LocationService` 래퍼를 통해 GPS 위치를 조회(기본 타임아웃 8초)한다.
   - 위치 서비스 꺼짐(`serviceDisabled`), 권한 거부(`denied`), 권한 영구 거부(`deniedForever`), 위치 조회 시간 초과(`timeout`)를 구분하여 상태와 안내 메시지를 기록한다.
   - 위치를 얻지 못한 경우 사용자가 **서울 기본 위치(`37.5665, 126.9780`)**로 조회할 수 있도록 지원하며(초기 자동 폴백 조회 및 수동 버튼 모두 제공), 화면에 **`기본 위치(서울) 기준`**임을 명확히 표시한다.
2. **날씨 상태 구분 및 오래된 데이터(Stale) 표시**:
   - 날씨 조회는 서버 추천 API 호출과 완전히 분리한다.
   - 상태는 `loading`, `success`, `stale`(갱신 실패 시 이전 날씨 유지), `error`(이전 날씨도 없는 상태에서 실패)로 구분한다.
   - 갱신 실패 시 이전 날씨가 존재하면 이를 유지하되, **조회 시각(`fetchedAt`)**과 **`오래된 날씨 데이터입니다 (갱신 실패)`** 안내를 함께 표시한다.
3. **날씨 유효기간(30분) 및 스냅샷 자동 첨부 제한**:
   - 날씨 데이터의 유효기간은 서버 조회 시각(`fetchedAt`, 없을 경우 클라이언트 수신 시각)으로부터 **30분**이다.
   - **유효한 최신 날씨(`!isStale && isFresh(30분 이내)`)**일 때만 새 코디 저장 시 현재 날씨 스냅샷 첨부가 기본 활성화된다.
   - 만료된 날씨(30분 경과)이거나 갱신 실패 상태(`isStale`)의 날씨는 새 착용 기록의 현재 날씨로 자동 저장하지 않으며, 기본값을 ‘날씨 없이 저장’으로 두거나 날씨를 새로고침하도록 안내한다.
4. **경쟁 상태 방지**:
   - 위치 변경·연속 새로고침 시 요청 세대 번호(`_requestId`)를 증가시켜 늦게 도착한 이전 응답이 최신 날씨 상태를 덮어쓰지 않도록 한다.

---

### 2.6. 로컬 SQLite 저장 구조 및 삭제·스냅샷 정책

#### 1) 테이블 및 마이그레이션 정책
- 기존 SQLite v2 스키마(`clothes`, `outfits`, `outfit_clothes`, `outfit_weather`, `idx_outfits_created`, `idx_weather_temp`)를 그대로 재사용한다.
- `DatabaseHelper._onUpgrade`에서 `oldVersion < 2`일 때 `clothes.color_hex` 추가뿐 아니라 `outfits`, `outfit_clothes`, `outfit_weather` 테이블 및 인덱스에 대해 `CREATE TABLE/INDEX IF NOT EXISTS`를 수행하여, 최소 스키마로 생성된 v1 DB에서도 v2 업그레이드 후 모든 코디 기능이 비파괴적으로 동작하도록 보장한다.

#### 2) `OutfitDao` 검증 및 트랜잭션 규칙
- **입력 검증 (`OutfitValidationException`)**:
  - 코디 이름: `name.trim().isNotEmpty` (공백만 있는 이름 거부)
  - 만족도: `1 <= rating <= 5`
  - 구성 의류: 최소 1개 이상(`items.isNotEmpty`), 중복 `clothes_id` 거부, `clothes` 테이블에 실제로 존재하는 `clothes_id`인지 검증
- **원자적 트랜잭션**:
  - **저장(`insertOutfit`)**: `outfits` INSERT → `outfit_clothes` INSERT → (날씨 스냅샷 선택 시) `outfit_weather` INSERT를 단일 `db.transaction`으로 처리한다. 중간 실패 시 전체 롤백되어 부분 레코드가 남지 않는다.
  - **수정(`updateOutfit`)**: `outfits` UPDATE(`name`, `description`, `rating`) 및 `outfit_clothes` 재구성을 단일 `db.transaction`으로 처리한다. **코디 이름·메모·별점·의류 구성을 수정하더라도 기존 `outfit_weather` 스냅샷은 현재 날씨로 덮어쓰지 않고 그대로 보존**한다.
- **날씨 스냅샷 및 시각 규칙**:
  - 날씨와 함께 저장 시 당시 날씨 값을 `outfit_weather`에 복사하여 박제하며, 이후 `weatherProvider`가 새로고침되어도 과거 `outfit_weather` 행은 절대 변경되지 않는다.
  - ‘날씨 없이 저장’ 선택 시 `outfit_weather` 행을 생성하지 않는다(0℃나 모의값 저장 금지).
  - 생성 시각(`outfits.created_at`, `outfit_weather.created_at`)은 **UTC ISO-8601 문자열**로 저장하고, 착용 일자(`outfit_weather.recorded_date`)는 **사용자 현지 날짜(`YYYY-MM-DD`)**로 저장한다.
  - 이번 주 UI는 오늘 착용 기록을 기준으로 하며, 현재 날씨를 과거 날짜의 날씨로 저장하지 않는다.

#### 3) 삭제 및 외래키 정책
- **코디 삭제 (`deleteOutfit`)**:
  - `outfits` 행 삭제 시 `ON DELETE CASCADE`에 의해 `outfit_clothes` 매핑과 `outfit_weather` 날씨 스냅샷만 삭제되며, **`clothes` 테이블의 의류 레코드와 로컬 샌드박스의 원본·누끼 사진 파일은 100% 보존**된다.
- **의류 삭제 시 코디 처리 (`ClothesDao.delete`)**:
  - 의류 삭제 시 기존 외래키 정책(`outfit_clothes.clothes_id ON DELETE CASCADE`)에 따라 해당 의류만 코디 구성(`outfit_clothes`)에서 제거되고, **남은 `outfits` 마스터 레코드와 `outfit_weather` 날씨 기록은 그대로 유지**된다.
  - 구성 의류가 모두 삭제되어 `outfit.items`가 빈 리스트(`[]`)가 된 코디 기록도 목록·상세 화면에서 오류 없이 조회되며 `"구성 의류가 옷장에서 삭제되었습니다"` 안내를 표시한다.

#### 4) 과거 코디 조회 및 정렬 기준
- **기온 범위 검색 (`getOutfitsByTemperature`)**:
  - `outfit_weather`를 `INNER JOIN`하여 `temperature BETWEEN (target - 3.5) AND (target + 3.5)` 조건으로 **양 끝 경계(`±3.5℃`)를 포함**해 조회한다.
  - 날씨 스냅샷이 없는 코디(`outfit_weather` 행 없음)는 기온 검색 결과에서 제외되고, 일반 전체 코디 목록(`getAllOutfits`)에서는 정상 표시된다.
  - 선택적 `weatherCondition` 필터(`Clear`, `Clouds`, `Rain`, `Snow` 등)가 지정되면 `AND outfit_weather.weather_condition = ?` 조건으로 함께 필터링한다.
- **일관된 정렬 기준 (Deterministic Ordering)**:
  - 일반 코디 목록(`getAllOutfits`): `outfits.created_at DESC, outfits.outfit_id DESC` (최신 등록순, 동일 시각 시 ID 역순)
  - 기온별 과거 코디(`getOutfitsByTemperature`): `outfits.rating DESC, outfits.created_at DESC, outfits.outfit_id DESC` (만족도 높은 순 → 최신 등록순 → ID 역순)
  - 코디 내부 의류(`Outfit.items`): `outfit_clothes.z_index DESC, outfit_clothes.clothes_id ASC`

---

## 3. 단계별 구현 및 검증 계획

1. **단계 1 — 백엔드 날씨 프록시와 30분 캐싱**:
   - `backend/app/schemas/weather.py`, `backend/app/services/weather_service.py`, `backend/app/api/v1/endpoints/weather.py`, `backend/app/main.py` 보완
   - `backend/tests/test_weather_service.py` 작성 및 실행 (주입 가능한 시계와 HTTP MockTransport 대역 사용)
2. **단계 2 — 모바일 위치 및 날씨 상태**:
   - `mobile/lib/models/weather_data.dart`, `mobile/lib/core/location/location_service.dart`, `mobile/lib/providers/weather_provider.dart`, `mobile/lib/screens/home_screen.dart` 보완
   - 위치 권한/타임아웃/서울 기본 위치/stale/연속 요청 무시 단위 테스트 작성 및 실행
3. **단계 3 — 로컬 `OutfitDao` 구현**:
   - `mobile/lib/models/outfit.dart`, `mobile/lib/core/database/database_helper.dart`, `mobile/lib/core/database/outfit_dao.dart` 구현
   - SQLite FFI 기반 실제 `OutfitDao` 단위/통합 테스트 작성 및 실행
4. **단계 4 — 과거 코디 조회와 최소 UI**:
   - `mobile/lib/providers/outfit_provider.dart`, `mobile/lib/screens/closet_screen.dart`, `mobile/lib/screens/outfit_canvas_screen.dart`, `mobile/lib/screens/weather_outfit_screen.dart` 연동
   - 위젯 및 프로바이더 테스트 작성 및 실행
5. **단계 5 & 8 — 통합 테스트, 문서 동기화 및 최종 보고서**:
   - `run_tests.ps1`, `flutter analyze`, Python SQL 시뮬레이션, 문서(`API_SPEC.md`, `ERD.md`, `README.md`, `docs/WEEK5_REPORT.md`) 업데이트

# 5주차 구현 및 검증 완료 보고서 (실시간 날씨 연동 및 OOTD 로컬 아카이빙)

- **기준일**: 2026-10-28
- **구현 범위**:
  - 백엔드 실시간 날씨 프록시(`GET /api/v1/weather/current`), 30분 인메모리 캐시(좌표 반올림·LRU·Single-flight), 8개 연속 기온 구간 분류, 오류 계약 정규화 및 모의 날씨 폴백 제거
  - 모바일 GPS 위치·날씨 상태 머신(`WeatherNotifier`, `LocationService`), 서울 기본 위치 폴백, 날씨 조회와 추천 API 호출 분리, 만료/오래된 날씨 보호, 세대 번호(`_requestId`) 경합 방지
  - 로컬 SQLite 기반 코디 아카이빙(`OutfitDao`), 다중 테이블 원자적 트랜잭션(`outfits` + `outfit_clothes` + 선택적 `outfit_weather`), 날씨 스냅샷 불변성, 날씨 없는 저장(`outfit_weather` 행 미생성), UTC/현지 날짜 분리, 의류/코디 삭제 시 데이터 보존 정책, v1→v2 비파괴 마이그레이션 보강
  - 기준 기온 `±3.5℃`(양 끝 포함) 과거 코디 조회, 선택적 날씨 상태 필터, 결정론적 정렬, 최소 UI 흐름(옷장 다중 선택 → 저장 모달 → 코디 목록/상세/수정/삭제 → 날씨별 코디 조회)
- **문서 기준**: `docs/WEEK5_DESIGN.md`, `docs/API_SPEC.md`, `docs/ERD.md`, `README.md`

---

## 1. 단계별 구현 및 검증 요약

### 단계 0 — 현재 구현 점검, 4주차 잔여 이슈 처리, 데이터 계약 확정
- **변경 사항**:
  - `docs/WEEK5_DESIGN.md` 작성: 날씨 API 응답/오류 계약, 30분 캐시 및 좌표 반올림 정책, 연속 8개 기온 구간, 모바일 위치/날씨 상태 전이, 로컬 SQLite 저장/수정/삭제 및 외래키 정책, 결정론적 정렬 기준 확정.
  - `mobile/lib/core/storage/local_file_manager.dart`: 4주차 검수 문서(`docs/WEEK4_REVIEW.md` F5) 잔여 경계 케이스였던 `saveCleanImageFromBase64`에서 `renameSync` 이전에 `writeFromSync`/`flushSync` 예외가 발생하더라도 `finally` 블록에서 임시 파일(`tempFile`)을 즉시 정리하도록 보완.
- **실행 검증**: `mobile/test/reproduction_f1_f4_f5_test.dart` 통과.

### 단계 1 — 백엔드 날씨 프록시, 30분 캐싱, 8개 연속 기온 구간
- **변경 사항**:
  - `backend/app/schemas/weather.py`: `WeatherCurrentResponse`에 `observed_at`, `fetched_at`, `cache_expires_at`, `cached`, `location_name` 필드 추가.
  - `backend/app/services/weather_service.py`:
    - OpenWeatherMap API 키를 서버 환경변수(`OPENWEATHER_API_KEY`)에서만 읽고, 로그 출력 전 `_redact_secrets`로 `appid`/API 키 마스킹 처리.
    - 위도(`-90 <= lat <= 90`)·경도(`-180 <= lon <= 180`) 유한 숫자(`math.isfinite`) 검증.
    - 모의 날씨(`_get_mock_weather`) 정상 응답 폴백을 완전히 제거하고, 실패 원인별 `AIException`(`INVALID_COORDINATES` 422, `WEATHER_API_KEY_MISSING` 503, `WEATHER_UPSTREAM_AUTH_ERROR` 502, `WEATHER_RATE_LIMITED` 429, `WEATHER_UPSTREAM_TIMEOUT` 504, `WEATHER_UPSTREAM_ERROR` 502) 발생.
    - 30분(`1800초`) TTL 인메모리 캐시: 소수점 둘째 자리 반올림 키 `(round(lat, 2), round(lon, 2))`(`-0.0 → 0.0` 정규화), 최대 128개 엔트리 LRU 축출, 키별 `asyncio.Lock` Single-flight 동시 요청 중복 호출 방지, 캐시 적중 시 원래 `observed_at`/`fetched_at` 보존 및 `cached=True` 반환.
    - 실제 기온(`temperature`) 기준 반열린 구간 `[low, high)`으로 모든 유한 실수가 빈틈없이 1~8구간에 속하도록 구현(`27.95℃ → 2구간`, `22.95℃ → 3구간`, `4.95℃ → 8구간`). 체감온도(`feels_like`)는 별도 필드로 반환.
  - `backend/app/main.py`: `/api/v1/weather/current` 쿼리 파라미터 검증 실패(`RequestValidationError`) 시에도 `detail.code = "INVALID_COORDINATES"` 형식으로 일관되게 응답하도록 핸들러 보강.
- **실행 검증**: `backend/tests/test_weather_service.py` (주입 가능한 시계 `clock` 및 `httpx.MockTransport` 대역 사용, **102개 테스트 통과**).

### 단계 2 — 모바일 위치 및 날씨 상태 머신
- **변경 사항**:
  - `mobile/lib/core/location/location_service.dart`: GPS 서비스 비활성화(`serviceDisabled`), 권한 거부(`permissionDenied`), 영구 거부(`permissionDeniedForever`), 위치 조회 타임아웃(`timeout`)을 구분 처리하고 서울 시청 기본 좌표(`37.5665, 126.9780`, `isDefaultSeoul: true`) 폴백 제공.
  - `mobile/lib/models/weather_data.dart`: `observedAt`, `fetchedAt`, `cacheExpiresAt`, `cached`, `isDefaultLocation`, `isExpired()`(30분 유효기간 판별) 및 `OutfitWeatherInfo` 스냅샷 변환(`fromWeatherData`) 구현.
  - `mobile/lib/providers/weather_provider.dart`:
    - 날씨 조회(`fetchWeather`)와 추천 API 호출을 완전히 분리하여 추천 API가 실패하거나 호출되지 않아도 날씨 상태에 영향이 없도록 수정.
    - 상태(`initial`, `loading`, `success`, `stale`, `error`)를 명확히 분리하고, 갱신 실패 시 이전 날씨를 유지하되 `status = WeatherLoadStatus.stale`로 전환하여 조회 시각 및 오래된 데이터 경고를 표시.
    - `usableWeatherForNewOutfit()`을 통해 만료되었거나(30분 경과) `stale` 상태인 날씨는 새 코디의 현재 날씨로 자동 저장되지 않도록 차단.
    - 세대 카운터(`_requestId`)를 적용하여 위치 변경·연속 새로고침 시 늦게 도착한 이전 응답이 최신 상태를 덮어쓰지 않도록 보장.
- **실행 검증**: `mobile/test/weather_and_ootd_flow_test.dart` 내 위치/날씨 상태 및 경합 테스트 통과.

### 단계 3 — 로컬 SQLite `OutfitDao` 및 데이터 무결성
- **변경 사항**:
  - `mobile/lib/models/outfit.dart`: 서버 모델 의존성이었던 필수 `userId` 제거(선택적 하위 호환 필드로만 유지), `OutfitItemInput`, `hasNoRemainingClothes` 추가.
  - `mobile/lib/core/database/database_helper.dart`: DB 버전 2 스키마를 유지하면서 v1→v2 업그레이드 시 `color_hex` 컬럼 존재 여부를 확인 후 추가하고, `outfits`, `outfit_clothes`, `outfit_weather` 테이블 및 기온 인덱스(`idx_weather_temp`)를 비파괴적으로 보장.
  - `mobile/lib/core/database/outfit_dao.dart`:
    - 입력 검증(`OutfitValidationException`): 공백이 아닌 코디 이름, 만족도 `1~5`, 최소 1개 의류, 중복 `clothes_id` 거부, `clothes` 테이블에 실제 존재하는 `clothes_id`인지 검증.
    - `insertOutfit` / `updateOutfit` 모두 단일 `db.transaction`으로 처리하여 중간 실패 시 부분 레코드가 남지 않도록 보장.
    - 코디 이름·메모·만족도·구성 의류 수정(`updateOutfit`) 시 기존 `outfit_weather` 스냅샷을 절대 변경하거나 덮어쓰지 않음.
    - 날씨 없이 저장(`weather == null`) 시 `outfit_weather` 행을 생성하지 않으며 `0℃`나 모의값으로 채우지 않음.
    - 생성 시각(`created_at`)은 UTC ISO-8601, 착용 일자(`recorded_date`)는 현지 날짜(`YYYY-MM-DD`)로 구분하고 미래 착용 일자 저장을 거부.
    - 코디 삭제 시 `ON DELETE CASCADE`로 `outfit_clothes`와 `outfit_weather`만 삭제하고 원본 의류(`clothes`)와 로컬 사진 파일은 보존.
    - 의류 삭제 시 `outfit_clothes` 매핑만 제거되고 코디 마스터(`outfits`)와 날씨 스냅샷(`outfit_weather`)은 유지.
- **실행 검증**: `mobile/test/outfit_dao_and_provider_test.dart` 및 `mobile/test/weather_and_ootd_flow_test.dart` 통과.

### 단계 4 — 과거 코디 조회(`±3.5℃`) 및 최소 UI 흐름
- **변경 사항**:
  - `mobile/lib/providers/outfit_provider.dart`: 서버 API 의존성을 제거하고 `OutfitDao` 기반으로 전환. `_savingLock`으로 연속 탭 중복 저장을 방지하고, `_listRequestId`/`_matchingRequestId`로 빠른 필터 변경 시 이전 조회 결과가 최신 화면을 덮지 않도록 보장.
  - `mobile/lib/screens/closet_screen.dart`: 옷장 다중 선택 모드(`코디 선택` 토글) 및 하단 `코디 저장 모달 열기` 바 추가.
  - `mobile/lib/screens/outfit_canvas_screen.dart`: 재사용 가능한 `OutfitSaveModalSheet`(코디 이름·메모·만족도 입력, 현재 날씨 및 조회 시각 표시, `날씨 없이 저장` 체크박스, 저장 실패 시 입력값 유지, 연속 탭 방지) 및 슬롯 기반 코디 생성/수정 화면 연동.
  - `mobile/lib/screens/home_screen.dart`: GPS 오류/권한 거부 배너 및 `서울 기본 위치로 조회` 버튼, 기본 위치 배지, 조회 시각, 갱신 실패(`stale`) 경고 배지, 체감온도 별도 표시, 최근 코디 목록 및 코디 상세/수정/삭제 바텀시트 제공.
  - `mobile/lib/screens/weather_outfit_screen.dart`: 기준 기온 `±3.5℃`(양 끝 경계 포함) 및 선택적 날씨 상태(`Clear`, `Clouds`, `Rain`, `Snow` 등) 필터 조회, 전체 코디 목록 탭(날씨 없는 코디 포함), 구성 의류가 모두 삭제된 코디의 안내 문구(`구성 의류가 옷장에서 삭제되었습니다.`) 표시.
- **실행 검증**: `mobile/test/weather_and_ootd_flow_test.dart` 내 위젯 테스트 통과.

### 단계 5 — 코드 리뷰 지적 사항(P1 1건, P2 3건) 재현 테스트 및 보완
- **변경 사항**:
  1. **`[P1]` 현재 날씨와 코디 검색 기준 동기화 (`mobile/lib/screens/weather_outfit_screen.dart`, `mobile/lib/providers/outfit_provider.dart`)**:
     - `_currentTargetTemp()`가 `"현재 날씨"` 탭에서 `currentWeather == null`일 때 임의 기온(`20.0℃`)을 반환하지 않고 `null`을 반환하도록 수정했습니다.
     - 날씨가 없을 때는 `clearMatchingOutfits()`로 기온 검색 결과를 비우고 안내 문구(`현재 날씨 정보가 없습니다. 날씨를 먼저 조회하거나 기온 구간을 선택해 주세요.`)를 표시합니다.
     - `ref.listen<WeatherState>(weatherProvider, ...)`를 통해 날씨가 최초 수신되거나 기온이 변경될 때 `"현재 날씨"` 탭의 검색을 즉시 재실행하도록 수정했습니다.
  2. **`[P2]` 불완전·손상 날씨 응답 검증 강화 (`mobile/lib/models/weather_data.dart`)**:
     - `WeatherData.fromJson`에서 `weather_condition`, `description`, `humidity`(`0..100`), `wind_speed`(`>= 0`, 유한수), `temperature_bracket`, `recommended_categories`, `observed_at`, `fetched_at`(및 비어 있지 않은 `cache_expires_at`)을 모두 필수/유효 형식으로 검증하고, 누락·공백·범위 초과·시각 파싱 실패 시 기본값(`Clear`, `50`, `DateTime.now()`)으로 대체하지 않고 즉시 `FormatException`을 던지도록 수정했습니다.
     - `OutfitWeatherInfo.fromMap` / `OutfitWeatherInfo.fromJson`에서도 필수 필드(`temperature`, `feels_like`, `weather_condition`) 누락 및 잘못된 `created_at` 시각을 거부하도록 강화했습니다.
  3. **`[P2]` 좌표별 인플라이트 잠금(`_inflight_locks`) 참조 카운팅 정리 (`backend/app/services/weather_service.py`)**:
     - `_KeyLockEntry(lock, waiters)` 및 `_acquire_key_lock(key)` 비동기 컨텍스트 매니저를 도입하여, 동일 좌표에 대기 중인 요청(`waiters > 0`)이 있는 동안에는 동일 잠금을 공유하고 마지막 요청이 종료(정상 완료·예외·취소 포함)되는 즉시 `_inflight_locks`에서 키를 제거하도록 수정했습니다.
  4. **`[P2]` 의류 수정·삭제 후 코디 목록 및 `IndexedStack` 화면 즉시 갱신 (`mobile/lib/providers/closet_provider.dart`, `mobile/lib/providers/outfit_provider.dart`, `mobile/lib/screens/weather_outfit_screen.dart`)**:
     - `ClosetNotifier`의 `_mutate` 성공 시 `mutationVersion` 증가 및 `onClothesChanged` 콜백(`outfitProvider.notifier.refreshAfterClothesChanged`)을 호출하고, `IndexedStack`으로 유지되는 `WeatherOutfitScreen`에서도 `ref.listen<ClosetState>(closetProvider, ...)`로 감지하여 전체 코디 목록과 기온별 코디 검색 결과를 즉시 재조회하도록 수정했습니다.
- **실행 검증**: `backend/tests/test_weather_service.py` (신규 재현 테스트 3개 추가, 총 138개 통과) 및 `mobile/test/reproduction_week5_review_test.dart` (신규 재현 테스트 5개 추가, 총 58개 통과).

---

## 2. 자동화 테스트 및 정적 분석 결과 (구분 보고)

### A. 통합 검증 스크립트 (`.\run_tests.ps1`) 실행 결과

| 검증 항목 | 실행 도구 / 방식 | 결과 | 상세 내용 |
|---|---|:---:|---|
| **백엔드 단위/계약 테스트** | `pytest tests/ -q --tb=short` (대역/주입 시계 포함) | **PASS** | **138 passed** (기존 33개 + 5주차 날씨/캐시/경계값/잠금정리 105개) |
| **SQL 스키마 시뮬레이션** | `python scripts/verify_local_db.py` (임시 SQLite DB) | **PASS** | 4개 테이블, 인덱스, `PRAGMA foreign_keys = ON`, CASCADE 무결성 통과 |
| **SQL CRUD 시뮬레이션** | `python scripts/verify_week3_crud.py` (임시 SQLite DB) | **PASS** | 의류/코디/날씨 스냅샷 저장 및 CASCADE 삭제 시 원본 의류 보존 통과 |
| **Flutter 정적 분석** | `flutter analyze --no-pub` | **PASS** | **0 issues** (`No issues found!`) |
| **Flutter 단위/DAO/위젯 테스트** | `flutter test --no-pub` (`sqflite_common_ffi` 실제 SQLite DB) | **PASS** | **58 passed** (기존 39개 + 5주차 DAO/Provider/UI/리뷰재현 테스트 19개) |

### B. 5주차 신규 테스트 커버리지 요약

1. **`backend/tests/test_weather_service.py` (105개 통과 — HTTP 대역 및 주입 시계 사용)**:
   - 정상 응답 변환(`observed_at`, `fetched_at`, `cache_expires_at`, `cached`, `location_name`, `condition_Icon`) 및 좌표 범위/유한성(`NaN`, `inf`, 범위 초과 → `422 INVALID_COORDINATES`) 검증
   - API 키 미설정(`503`), 외부 401/403(`502`), 429 한도 초과(`429`), 타임아웃(`504`), 비정상 JSON/필드 누락(`502`) 구분 및 오류 응답에서 API 키 비노출 검증
   - 고정 모의 날씨(`18.5℃`)가 실패 시 절대 반환되지 않음 검증
   - 30분(1800초) 캐시 적중(`cached=True`, 원래 시각 보존), 1800초 만료 후 재조회, 소수점 둘째 자리 반올림 키 구분, 최대 크기(128) LRU 축출, 동시 요청 Single-flight 중복 호출 방지, 오류 응답 비캐싱 검증
   - 200개 서로 다른 좌표 호출·오류 발생·동시 대기 요청 종료 후 `_inflight_locks`가 `0`개로 정리되는지 검증 (`[P2]` 재현 테스트 3개)
   - 8개 연속 기온 구간 경계값(`28.0`, `23.0`, `20.0`, `17.0`, `12.0`, `9.0`, `5.0`) 및 소수점(`27.95`, `22.95`, `19.95`, `16.95`, `11.95`, `8.95`, `4.95`) 전수 검증, 실제 기온 기준 분류(체감온도 분리) 검증
2. **`mobile/test/outfit_dao_and_provider_test.dart` (7개 통과 — 실제 SQLite FFI 사용)**:
   - 코디 생성·목록·상세·수정·삭제 및 수정 시 기존 날씨 스냅샷 불변성 검증
   - 빈 이름, 만족도 범위 위반(`0`, `6`), 빈 의류 목록, 중복 의류 ID, 존재하지 않는 의류 ID 거부 및 실패 시 부분 레코드가 남지 않는 롤백 검증
   - 날씨 없는 저장 시 `outfit_weather` 행 미생성 검증
   - 기준 기온 `±3.5℃` 양 끝 경계(`16.5℃`, `23.5℃`) 포함, 범위 밖(`16.4℃`, `23.6℃`) 및 날씨 없는 코디 제외, 선택적 날씨 상태 필터, 결정론적 정렬(`rating DESC, recorded_date DESC, created_at DESC, outfit_id DESC`) 검증
   - 코디 삭제 시 의류·로컬 사진 파일 보존 및 모든 구성 의류 삭제 후 `hasNoRemainingClothes` 상태 유지 검증
   - `OutfitNotifier` 중복 저장 방지(`_savingLock`) 및 연속 필터 조회 시 이전 요청 결과 무시 검증
   - DB v1 → v2 비파괴 마이그레이션 검증
3. **`mobile/test/weather_and_ootd_flow_test.dart` (7개 통과 — 실제 SQLite FFI 및 위젯 테스트)**:
   - 다중 테이블 저장 중 `outfit_weather` 트리거 강제 오류 발생 시 `outfits`·`outfit_clothes` 전체 롤백 검증
   - 앱 재시작(DB 재연결) 및 오프라인 상태에서 코디 저장·조회·삭제 영속성 검증
   - 위치 권한 거부/영구 거부/위치 서비스 꺼짐/타임아웃 처리, 서울 기본 위치 폴백, 추천 API 분리, 갱신 실패 시 `stale` 상태 전환, 30분 만료 날씨의 새 코디 자동 저장 차단 검증
   - 위치 변경·연속 새로고침 시 늦게 도착한 이전 응답 무시 검증
   - `HomeScreen`(기본 위치 배지, 조회 시각, 오래된 날씨 경고), `ClosetScreen`(다중 의류 선택, 코디 저장 모달, 검증 실패 시 입력 보존, 코디 저장), `WeatherOutfitScreen`(`±3.5℃` 매칭 탭, 전체 코디 탭의 날씨 없는 코디 표시, 삭제된 의류 안내 문구) 위젯 흐름 검증
4. **`mobile/test/reproduction_week5_review_test.dart` (5개 통과 — 리뷰 지적 사항 P1·P2 재현 및 검증)**:
   - `[P1]`: 날씨가 없을 때 `WeatherOutfitScreen`의 `"현재 날씨"` 탭이 임의 `20.0℃`로 검색하지 않고, 이후 날씨가 도착(`20.0℃`)하거나 변경(`8.0℃`)될 때 자동으로 코디 검색 결과를 갱신하는지 검증
   - `[P2]`: `WeatherData.fromJson`, `OutfitWeatherInfo.fromJson`, `WeatherNotifier.fetchWeather`에서 필수 필드(`weather_condition`, `description`, `humidity`, `wind_speed`, `temperature_bracket`, `recommended_categories`) 누락 또는 `observed_at`/`fetched_at`/`cache_expires_at` 시각 오류 응답을 정상 데이터로 저장하지 않고 즉시 오류(`FormatException` / `WeatherLoadStatus.error`)로 처리하는지 검증
   - `[P2]`: `IndexedStack`으로 유지되는 화면 구조에서 `ClosetNotifier`로 의류를 수정·삭제했을 때 `OutfitNotifier`의 전체 목록과 날씨별 검색 결과 및 `WeatherOutfitScreen` 화면이 즉시 갱신되는지 검증

---

## 3. 구분 보고: 대역 테스트 vs 실외부 API 호출 vs 기기 E2E 및 미검증 항목

| 구분 | 상태 | 비고 및 사유 |
|---|:---:|---|
| **백엔드 대역(MockTransport) 및 주입 시계 테스트** | **검증 완료 (통과)** | `backend/tests/test_weather_service.py` 105개 테스트 통과 (기존 33개 포함 백엔드 총 138개 통과) |
| **모바일 SQLite FFI 실제 DB 및 위젯 테스트** | **검증 완료 (통과)** | `outfit_dao_and_provider_test.dart`, `weather_and_ootd_flow_test.dart`, `reproduction_week5_review_test.dart` 포함 58개 테스트 통과 |
| **실제 OpenWeatherMap 외부 API 호출** | **미검증 (환경 제약)** | 현재 작업 환경에 `backend/.env` 파일 및 `OPENWEATHER_API_KEY` 환경변수가 설정되어 있지 않아(`HAS_OWM_KEY=False`) 실제 OpenWeatherMap 서버 호출은 수행하지 못함. 실제 API 키가 주입된 환경에서 `GET /api/v1/weather/current?lat=37.5665&lon=126.9780` 별도 확인 필요 |
| **Android 에뮬레이터 / 실기기 E2E 확인** | **미검증 (환경 제약)** | 현재 실행 환경에서 활성화된 Android 에뮬레이터 또는 실기기 연결이 확인되지 않아, 앱 프로세스 종료 후 재실행 및 비행기 모드(네트워크 차단) 수동 UI 조작 E2E는 SQLite 파일 재연결 단위 테스트(`App restart persistence`) 및 오프라인 DAO/위젯 테스트로 대체 검증함 |
| **4주차 실사진 배경 제거/색상 품질 평가** | **미검증 (이관 유지)** | 4주차에서 남겨둔 다양한 조명·복잡 배경의 실제 촬영 사진 품질 평가는 이번 5주차 작업 범위에 영향을 주지 않으므로 미검증 항목으로 유지 |

---

## 4. 기존 데이터 보존 확인

- `test_sandbox/clothes/` 내 기존 샘플 원본·누끼 이미지(`orig_1727670000_sample1.jpg`, `clean_1727670000_sample1.png`) 및 기존 사용자 변경 사항이 손실 없이 그대로 보존되었음을 확인했습니다.

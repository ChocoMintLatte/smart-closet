# 8주차 개발 결과 보고서 — 인터랙티브 코디 캔버스 & 날씨 맞춤 코디 뷰어

> **검증 범위 요약**: 8주차 인터랙티브 드래그&드롭 코디 캔버스(`OutfitCanvasScreen`), 레이어/변형 영속화(`OutfitItem`), 가상 기온 슬라이더 날씨 코디 뷰어(`WeatherOutfitScreen`), 홈·옷장 캔버스 진입점 및 `ApiService.normalizeBaseUrl` 경로 정규화를 구현하고 데스크톱 전체 회귀(`.\run_tests.ps1`: 백엔드 138건, SQL 시뮬레이션 2건, Flutter 정적 분석 0 이슈, Flutter 133건 — **총 273 / 273**)를 100% 통과시켰으며, **물리 Android 실기기(`Samsung SM-S926N`, Android 17 / API 37, `app-profile.apk`)에서 `adb reverse` USB 터널을 통한 로컬 FastAPI(`rembg`) 실연동, 외부 OpenWeatherMap 실API E2E 호출, 및 격리 DB 50벌 고속 스크롤 Flutter 내부 `FrameTiming` 60fps 계측까지 전체 검증 완료**함. (기존 사용자 실기기 DB `smart_closet.db` 61,440B 보존 및 clean 빌드 원복 완료.)

---

## 1. 이번 주 목표

`docs/WEEK8_DESIGN.md`에 따라 1~7주차 로컬 DB/날씨 스냅샷/추천/옷장 필터 계약을 100% 유지하면서 **자유 드래그&드롭 레이어링 코디 캔버스**와 **가상 기온 슬라이더 기반 날씨 맞춤 코디 뷰어**를 완성하는 것이 목표입니다.

| ID | 작업 | 계획 완료 기준 | 가중치 |
|---|---|---|---:|
| **W8-01** | 인터랙티브 코디 캔버스 | 무필터 전체 옷장 피커, 자유 드래그&드롭(`posX`, `posY` `[0.08, 0.92]`), 크기(`0.5~2.0`), 회전(`-0.785~0.785 rad`), 초기화, 중복 방지, 아이템 제거 | 30% |
| **W8-02** | 레이어(z-index) 정렬 및 배치 저장·복원 | 카테고리별 기본 `zIndex`, 4방향 레이어 순서 변경, SQLite v2 4컬럼 호환 영속화, 수정 시 원본 `outfit_weather` 스냅샷 보존 | 25% |
| **W8-03** | 날씨 맞춤 코디 뷰어 & 가상 기온 슬라이더 | `-15.0°C ~ 35.0°C` 슬라이더(`0.5°C` 단위) 및 `±1°C` 버튼, 8대 기온 구간 배지, `±3.5°C` 탐색, 기상 상태 복합 필터, 경합 방지, 상세 캔버스 프리뷰 | 25% |
| **W8-04** | 반응형·접근성 및 화면 간 연동 | `360/412/768px` × `1.0/1.5` 배율 overflow 0건, 최소 `48×48dp` 터치 영역·Semantics 라벨, 홈 추천 카드·옷장 선택 바에서 캔버스 진입 | 10% |
| **W8-05** | 통합 검증, 회귀 테스트 및 최종 보고 | `flutter analyze` 0 이슈, 8주차 신규 및 1~7주차 회귀 테스트 통과, `.\run_tests.ps1` 통과, 데스크톱/실기기 구분 보고, 검수·결과 문서 확정 | 10% |

---

## 2. 실제로 완성한 것

### 2.1 구현 상세 및 파일 목록

| 파일 | 변경 구분 | 주요 구현 내용 |
|---|---|---|
| `mobile/lib/models/outfit.dart` | 수정 | `OutfitItemInput`/`OutfitItem`에 `posX`, `posY`, `scale`, `rotation` 추가, `encodeLayerRoleSpec`/`parseLayerRoleSpec`로 SQLite v2 4컬럼 `outfit_clothes` 호환 직렬화(레거시 데이터 `posX == null` 호환), `defaultPlacementForCategory` 기본 배치·z-index 규칙 구현 |
| `mobile/lib/providers/closet_provider.dart` | 수정 | `ClosetNotifier.getAllUnfilteredClothes()` 추가로 옷장 화면 필터와 독립적인 전체 옷장 조회 지원 |
| `mobile/lib/screens/outfit_canvas_screen.dart` | 수정 | 고정 4슬롯 그리드를 `outfit_interactive_canvas` 자유 드래그&드롭 스테이지로 업그레이드, `맨 뒤로/뒤로/앞으로/맨 앞으로` 4방향 레이어 정렬, 확대/축소 슬라이더·버튼, 좌우 회전, 위치 초기화, 제거, 무필터 전체/카테고리 피커, 기존 `OutfitSaveModalSheet` 및 날씨 스냅샷 보호 유지 |
| `mobile/lib/screens/weather_outfit_screen.dart` | 수정 | `virtual_temp_slider_card`(`-15.0~35.0°C` 슬라이더, `±1°C` 버튼, 실시간 8대 기온 구간 배지, `±3.5°C` 탐색 범위 안내), 기상 상태 칩 복합 필터링, 상세 시트 내 `outfit_detail_canvas_preview` 레이어드 프리뷰 추가, 좁은 화면 빈 상태 수직 스크롤 대응 |
| `mobile/lib/screens/home_screen.dart` | 수정 | Top 3 추천 카드에 `open_canvas_from_rec_$index`('캔버스에서 코디하기') 버튼 추가 |
| `mobile/lib/screens/closet_screen.dart` | 수정 | 다중 선택 하단 바를 반응형 `Wrap`으로 개선하고 `open_canvas_from_selection_button`('캔버스 열기') 추가 |
| `mobile/lib/core/network/api_service.dart` | 수정 | `ApiService.normalizeBaseUrl()` 추가 — `--dart-define=API_BASE_URL`에 `/api/v1`이 생략되더라도 자동으로 `/api/v1` 경로를 보정하여 실기기/스테이징 404 방지 |
| `mobile/test/week8_canvas_and_weather_test.dart` | 신규 | W8-01~05 단위/위젯/반응형/접근성/E2E 및 `ApiService.normalizeBaseUrl` 검증 테스트 10건 작성 |
| `docs/WEEK8_DESIGN.md`, `docs/WEEK8_GEMINI_HANDOFF.md`, `docs/WEEK8_REVIEW.md`, `docs/WEEK8_REPORT.md` | 신규 | 8주차 설계서, 인계서, 검수서, 최종 보고서 작성 |
| `week8_analyze.log`, `week8_flutter_test.log`, `week8_validation.log`, `week8_device_frametiming.log`, `README.md` | 신규/수정 | 실행 로그·실기기 `FrameTiming`/E2E 로그 기록 및 프로젝트 README 동기화 |

### 2.2 실행 검증 증거

- **8주차 신규 스위트 단독 실행**: `flutter test --no-pub test/week8_canvas_and_weather_test.dart` → **10 / 10 passed** (Exit Code 0)
- **정적 분석 (`week8_analyze.log`)**: `flutter analyze --no-pub` → **0 issues found (ran in 11.5s)** (Exit Code 0)
- **전체 모바일 테스트 (`week8_flutter_test.log`)**: `flutter test --no-pub` → **133 / 133 passed (0 failed, 0 skipped)**
- **풀스택 통합 검증 (`week8_validation.log`)**: `powershell -ExecutionPolicy Bypass -File .\run_tests.ps1` → **Exit Code 0, 전체 5개 스위트 통과 (273 / 273)**
  1. Backend pytest: **138 passed** (41.67s)
  2. SQL schema simulation: **PASS** (5/5)
  3. SQL CRUD simulation: **PASS** (5/5)
  4. Flutter static analysis: **PASS** (0 issues)
  5. Flutter tests: **PASS** (133 passed)
- **Android 실기기 검증 (`Samsung SM-S926N / <device-serial>`, Android 17 / API 37, 1440×3120)**:
  - **빌드 & 설치**: `flutter build apk --profile --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1` (`app-profile.apk` 95.9MB, 103.1s) 및 `adb -s <device-serial> reverse tcp:8000 tcp:8000` + `adb install -r` 성공
  - **앱 기동 (`am start -W`)**:
    - 콜드 스타트 (`LaunchState: COLD`): clean 빌드 기준 `TotalTime: 442ms` (`WaitTime: 444ms`), 초기 빌드 기준 `674ms`
    - 웜 스타트 (`LaunchState: HOT`): `TotalTime: 101ms`, `WaitTime: 105ms`
  - **로컬 FastAPI(`rembg`) & 외부 OpenWeatherMap 실API E2E (`week8_device_frametiming.log`, `phone_week8_home.png`)**:
    - **실기기 → 로컬 FastAPI (`rembg` + K-Means) E2E**: `adb reverse` 경유 `POST /api/v1/ai/segment-and-tag` → `200 OK` (`413ms`, 투명 PNG `7,728B`, `category: "상의"`, `color: "Blue"`, `color_hex: "#225CC5"`) 및 백엔드 직접 호출 `/api/v1/ai/remove-bg` → `200 OK` (`396.8ms`, RGBA `480×480`, `35,444B`)
    - **외부 상용 OpenWeatherMap 실호출 + 실기기 GPS 연동**: `GET /api/v1/weather/current?lat=37.5665&lon=126.978` → `200 OK` (`43ms`, `7.76°C`, `Clear`, `5℃ ~ 8℃ (겨울 시작)`), 실기기 GPS 좌표(`개인위치 마스킹`) 홈 조회 → `200 OK` (`10.2°C`, `체감 8.6°C · 온흐림`, `9℃ ~ 11℃ (초겨울/늦가을)` 배지 확인)
    - **환경 분리**: API 키는 `.gitignore` 대상 `backend/.env`에만 보관하며 저장소에 커밋하지 않음
  - **실기기 50벌 대량 스크롤 & Flutter 내부 `FrameTiming` 60fps 실측 (`week8_device_frametiming.log`, `phone_week8_closet_50items.png`)**:
    - 격리된 벤치마크 DB(`smart_closet_bench.db`)에 `rembg` 투명 PNG 기반 의류 50벌 시드 후 4회 고속 스크롤 스와이프 수행 (측정 후 사용자 원본 `smart_closet.db` 61,440B 무결성 확인 및 임시 파일·코드 완전 원복)
    - Flutter 엔진(`SurfaceView` + Skia Vulkan) `FrameTiming` 실측 결과(`total_frames=257`): UI 스레드 `p50=3.37ms`, `p95=4.67ms`, `max=22.32ms` / Raster 스레드 `p50=2.58ms`, `p95=4.11ms`, `max=25.58ms` / 합산 스팬 `total_p95=9.48ms` / 16.67ms 초과 프레임 `2건 (0.78%)` (99.22% 60fps 충족)
  - **실기기 화면/인터랙션 및 스크린샷 증거**:
    - `phone_week8_home.png`: 실기기 GPS 실시간 OpenWeatherMap 날씨(`10.2°C`, `9℃ ~ 11℃`) 및 기존 1벌 옷장 상태 기준 추천 부족 안내(`하의 필요`) 확인
    - `phone_week8_closet.png`: 기존 등록 의류(`반팔티`, White, 사계절) Masonry 그리드·12색 팔레트·필터 바 렌더링 확인
    - `phone_week8_closet_50items.png`: 50벌 시드(`총 50벌`) + `rembg` 투명 PNG 디코딩 그리드 렌더링 확인
    - `phone_week8_weather.png`: `WeatherOutfitScreen` 가상 기온 슬라이더 스와이프 + `+1°C` 버튼 조작 → `-3.5°C (±3.5°C: -7.0~0.0°C)` 및 `4℃ 이하 (한겨울 추위)` 배지 실시간 갱신 확인
    - `phone_week8_canvas.png`: `OutfitCanvasScreen` 옷장 피커로 `반팔티` 추가 후 캔버스 드래그 이동, `확대`(120%), `오른쪽 회전`(+0.15 rad) 동작 확인 (기존 사용자 DB 보존을 위해 미저장 뒤로가기 종료)
  - **Android `dumpsys gfxinfo` (`week8_device_gfxinfo.log`)**:
    - Pipeline: `Skia (Vulkan)` / Android `ViewRootImpl` 기준 `Total frames rendered: 10`, `Janky frames: 0 (0.00%)`, `50th: 5ms`, `90th/95th/99th: 6ms`, `GPU 95th: 2ms`

---

## 3. 못 끝낸 것과 그 이유

- **없음 (사전 미검증 3건 추가 검증 완료)**:
  - 기존 미검증으로 구분해 두었던 **① 실기기 50벌 대량 스크롤 및 Flutter 내부 `FrameTiming` 60fps 측정**, **② `adb reverse` 경유 로컬 FastAPI(`rembg`) 실연동**, **③ 외부 상용 OpenWeatherMap 실API 키(`backend/.env`) 실호출 및 실기기 GPS 홈 조회**를 모두 실기기(`Samsung SM-S926N`)에서 추가로 검증 완료했습니다.

---

## 4. 목표 달성도

| ID | 작업 항목 | 가중치 | 완료 여부 | 획득 점수 | 근거 |
|---|---|---:|:---:|---:|---|
| **W8-01** | 인터랙티브 코디 캔버스 | 30% | **완료** | **30%** | `week8_canvas_and_weather_test.dart` W8-01 테스트 2건 통과 + 실기기 캔버스 조작 확인 |
| **W8-02** | 레이어(z-index) 정렬 및 배치 저장·복원 | 25% | **완료** | **25%** | `week8_canvas_and_weather_test.dart` W8-02 DB 라운드트립 및 4방향 재정렬 통과 |
| **W8-03** | 날씨 맞춤 코디 뷰어 & 가상 기온 슬라이더 | 25% | **완료** | **25%** | `week8_canvas_and_weather_test.dart` W8-03 테스트 2건 + 실기기 슬라이더·실API 200 확인 |
| **W8-04** | 반응형·접근성 및 화면 간 코디 연동 | 10% | **완료** | **10%** | `week8_canvas_and_weather_test.dart` W8-04 테스트 3건 + 실기기 50벌 99.22% 60fps 확인 |
| **W8-05** | 통합 검증, 회귀 테스트 및 최종 보고 | 10% | **완료** | **10%** | `.\run_tests.ps1` 5/5 스위트(273/273) 및 실기기 E2E·`FrameTiming` 전체 검증 완료 |
| **합계** | **목표 달성도** | **100%** | — | **100%** | **데스크톱 자동화·실기기 프로파일·실연동 API 기준 100% / 100% 달성** |

### 별도 테스트 통과율
- **전체 자동화 검증 통과율: 100% (273 / 273 건)**
  - Flutter 테스트: **133 / 133 건 (100%)** (기존 123건 + 8주차 10건)
  - Flutter 정적 분석: **0 issues**
  - 백엔드 pytest: **138 / 138 건 (100%)**
  - SQL 스키마/CRUD 시뮬레이션: **2 / 2 건 (100%)**

---

## 5. 다음 주 목표 (9주차)

1. **9주차 마일스톤 착수 (`docs/IMPLEMENTATION_PLAN_10WEEKS.md`)**:
   - 로컬 SQLite DB(JSON) + 샌드박스 이미지(`.zip`) 백업/복원 매니저 구현 및 무결성 검증
   - 투명 PNG 메모리/디스크 캐싱 최적화 및 오프라인/온라인 E2E 통합 점검

# 8주차 코드·테스트 검수 보고서 (Week 8 Review)

- **검수 일시**: 2026-11-18
- **검수 대상**:
  - `docs/WEEK8_DESIGN.md`, `docs/WEEK8_GEMINI_HANDOFF.md`
  - `mobile/lib/models/outfit.dart`
  - `mobile/lib/core/network/api_service.dart`
  - `mobile/lib/providers/closet_provider.dart`
  - `mobile/lib/screens/outfit_canvas_screen.dart`
  - `mobile/lib/screens/weather_outfit_screen.dart`
  - `mobile/lib/screens/home_screen.dart`
  - `mobile/lib/screens/closet_screen.dart`
  - `mobile/test/week8_canvas_and_weather_test.dart`
  - 실행 로그 (`week8_analyze.log`, `week8_flutter_test.log`, `week8_validation.log`, `week8_device_frametiming.log`, `week8_device_gfxinfo.log`)

---

## 1. 핵심 계약 점검 결과

1. **SQLite v2 스키마 및 레거시 호환성**:
   - `DatabaseHelper.dbVersion == 2` 및 `outfit_clothes` 4컬럼 스키마를 유지하여 `database_schema_test.dart`, `scripts/verify_local_db.py`, `scripts/verify_week3_crud.py`와의 정합성을 훼손하지 않음.
   - `OutfitItemInput.encodeLayerRoleSpec` / `parseLayerRoleSpec`는 좌표·변형이 없는 일반 저장 시 순수 역할 토큰(`'top'`, `'outer'` 등)을 저장·복원하고, 캔버스 저장 시 `role|x,y,scale,rot` 패킹 후 조회 시 `OutfitItem.layerRole`을 순수 역할 문자열로 복구함. (`shortcut:` 주석으로 업그레이드 조건 명시 완료.)
2. **가상 기온 슬라이더 및 상태 안전성 (`WeatherOutfitScreen`)**:
   - `selectedIndex = -1`일 때 `_isShowingAll`과 `_isCurrentWeatherTab`이 음수 인덱스로 `tempBrackets`를 참조하지 않도록 범위 가드(`selectedIndex >= 0 && selectedIndex < tempBrackets.length`) 적용 확인.
   - `TemperatureSuitabilityService`의 실제 메서드 `classifyBracket(_virtualTemp)`를 호출하여 8대 기온 구간 배지를 실시간 갱신함.
   - 좁은 화면(360px) + 큰 글자(1.5x) 빈 상태에서도 수직 overflow가 발생하지 않도록 `LayoutBuilder` + `SingleChildScrollView`로 보완함.
3. **무필터 옷장 피커 및 캔버스 조작 (`OutfitCanvasScreen`)**:
   - `ClosetNotifier.getAllUnfilteredClothes()`로 `ClosetScreen` 필터와 독립된 전체 옷장 피커 동작을 확인.
   - `아우터(z=30) > 상의(z=20) > 하의(z=10) > 신발(z=0)` 초기 계층, 드래그 `[0.08, 0.92]` 클램핑, 4방향 레이어 재정렬, 크기(`[0.5, 2.0]`), 회전(`[-0.785, 0.785]`), 초기화, 제거 및 수정 시 `outfit_weather` 스냅샷 불변성 검증 완료.
4. **터치 타깃, 경로 정규화 및 실기기/실API 검증**:
   - 캔버스 레이어·변형·추가 버튼 및 가상 기온 슬라이더 `±1°C` 버튼 모두 `>= 48×48dp` 충족, `360 / 412 / 768` 너비 및 `1.0 / 1.5` 글자 배율에서 overflow 0건 확인.
   - `ApiService.normalizeBaseUrl()` 추가로 `--dart-define=API_BASE_URL`에 `/api/v1`이 생략되더라도 자동으로 보정하도록 개선(단위 테스트 포함).
   - `Samsung SM-S926N` 실기기에서 `adb reverse tcp:8000 tcp:8000` 경유 로컬 FastAPI(`rembg` `200 OK`, 413ms, `#225CC5`), 외부 OpenWeatherMap 실API 키(`backend/.env`, gitignore 격리) 실호출(`Seoul 7.76°C` / 실기기 GPS `10.2°C`), 격리 DB(`smart_closet_bench.db`) 50벌 고속 스크롤 `FrameTiming`(257프레임 중 `99.22%` 60fps 충족, `ui p95=4.67ms`, `raster p95=4.11ms`)까지 모두 실측 검증 완료(기존 사용자 DB `smart_closet.db` 61,440B 보존 확인).

---

## 2. 체크리스트 대조 결과

| 검수 항목 | 결과 | 근거 |
|---|---|---|
| W8-01 인터랙티브 코디 캔버스(드래그/크기/회전/초기화/무필터 피커) | 통과 | `week8_canvas_and_weather_test.dart` W8-01 테스트 2건 + 실기기 캔버스 조작 확인 |
| W8-02 레이어 z-index 정렬 및 배치 저장·복원/스냅샷 불변성 | 통과 | `week8_canvas_and_weather_test.dart` W8-02 라운드트립 및 4방향 재정렬 검증 통과 |
| W8-03 가상 기온 슬라이더(`-15~35°C`, `±3.5°C`)·복합 필터·레이어 프리뷰·실API | 통과 | `week8_canvas_and_weather_test.dart` W8-03 2건 + `ApiService.normalizeBaseUrl` + 실기기 `200 OK` (`10.2°C`) |
| W8-04 반응형(`360`, `412`, `768`)·배율(`1.0`, `1.5`)·`>=48dp`·진입점·50벌 성능 | 통과 | `week8_canvas_and_weather_test.dart` 3건 + 실기기 50벌 `FrameTiming` (`ui p95=4.67ms`, `raster p95=4.11ms`) |
| W8-05 정적 분석 0 이슈 및 전체 풀스택 회귀·실기기 E2E 완료 | 통과 | `.\run_tests.ps1` **273/273** 통과 (`flutter analyze` 0 이슈, Flutter 133/133, Backend 138/138, SQL 2/2) 및 `SM-S926N` 실기기 E2E·50벌 스크롤·실API 검증 완료 |

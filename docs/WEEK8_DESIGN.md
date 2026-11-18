# 8주차 개발 계획 및 상세 설계서 — 인터랙티브 코디 캔버스 & 날씨 맞춤 코디 뷰어

- **작성일**: 2026-11-18
- **상태**: 개발 계획 확정 및 구현 착수 (`docs/IMPLEMENTATION_PLAN_10WEEKS.md` 8주차 마일스톤 기준)
- **출발점 기준**:
  - 7주차 최종 커밋(`1025162`): 백엔드 `138 passed`, SQL 시뮬레이션 `2 PASS`, Flutter 정적 분석 `0 issues`, Flutter 전체 테스트 `123 passed` (`.\run_tests.ps1` 전체 5개 스위트 통과).
  - 물리 Android 기기 / 에뮬레이터 미연결 및 외부 상용 OpenWeatherMap 키 미주입 상태는 7주차까지와 동일하게 분리 기록함.

---

## 1. 이번 주 목표

**목표**: 1~7주차까지 구축된 로컬 SQLite DB(v2 스키마), 무상태 날씨 스냅샷/만료 정책, 온디바이스 추천 엔진, 옷장 필터·선택 계약을 100% 보존하면서, **자유 드래그&드롭 의류 레이어링 캔버스(`OutfitCanvasScreen`)**와 **가상 기온 슬라이더 기반 날씨 맞춤형 코디 뷰어(`WeatherOutfitScreen`)**를 완성한다.

### 작업 항목 및 완료 기준 (가중치)

| ID | 작업 | 구현 및 완료 기준 | 가중치 |
|---|---|---|---:|
| **W8-01** | 인터랙티브 코디 캔버스 (`OutfitCanvasScreen`) | 무필터 전체 옷장 아이템 피커, 자유 드래그&드롭 이동(`posX`, `posY` 정규화 `[0.08, 0.92]`), 크기 조절(`scale` `0.5~2.0`), 회전(`rotation` `-0.785~0.785 rad`), 변형 초기화, 중복 아이템 방지, 캔버스 아이템 제거 | 30% |
| **W8-02** | 레이어(z-index) 정렬 및 배치 저장·복원 (`OutfitItem` / `OutfitDao`) | 카테고리별 기본 `zIndex`(`shoes < bottom < top < outer < acc`), 4방향 레이어 순서 조작(`맨 앞으로`, `앞으로`, `뒤로`, `맨 뒤로`), SQLite v2 4컬럼 `outfit_clothes` 호환 캔버스 배치 영속화, 기존 코디 수정 시 원본 `outfit_weather` 스냅샷 불변 보존 | 25% |
| **W8-03** | 날씨 맞춤 코디 뷰어 & 가상 기온 슬라이더 (`WeatherOutfitScreen`) | 가상 기온 슬라이더(`-15.0°C ~ 35.0°C`, `0.5°C` 단위, `±1°C` 증감 버튼), 실시간 8대 기온 구간 배지 및 `±3.5°C` 검색 범위 표시, 기상 상태(`Clear`, `Clouds`, `Rain`, `Snow`) 복합 필터링, `_matchingRequestId` 경합 차단, 상세 시트 내 캔버스 레이어 미리보기 | 25% |
| **W8-04** | 반응형·접근성 및 화면 간 코디 연동 | `OutfitCanvasScreen` 및 `WeatherOutfitScreen`의 `360`, `412`, `768` 논리 픽셀 너비 및 `1.0`, `1.5` 글자 배율 overflow 0건, 모든 인터랙티브 컨트롤 최소 `48×48dp` 터치 영역 및 `Semantics` 라벨 준수, `HomeScreen` 추천 카드 및 `ClosetScreen` 다중 선택 바에서 캔버스 직접 진입 | 10% |
| **W8-05** | 통합 검증, 회귀 테스트 및 최종 보고 | `flutter analyze` 0 이슈, 8주차 신규 단위/위젯/통합 테스트 및 1~7주차 회귀 테스트 전원 통과, `.\run_tests.ps1` 전체 5개 스위트 통과, 데스크톱 자동 검증과 실기기 미검증 정직 구분, `WEEK8_REVIEW.md` 및 `WEEK8_REPORT.md` 확정 | 10% |

---

## 2. 데이터 계약 및 하위 호환 설계

### 2.1 `OutfitItemInput` / `OutfitItem` 캔버스 배치 직렬화 (`mobile/lib/models/outfit.dart`)

- **기존 SQLite v2 스키마(`DatabaseHelper.dbVersion == 2`) 유지**:
  - `outfit_clothes` 테이블은 `(outfit_id, clothes_id, layer_role, z_index)` 4컬럼 구조를 유지하여 `database_schema_test.dart`, `scripts/verify_local_db.py`, `scripts/verify_week3_crud.py`와의 정합성을 100% 보존한다.
- **확장 필드**:
  - `posX` (`double?`, 정규화 `[0.0, 1.0]`, 캔버스 배치가 없는 일반 모달 저장 시 `null`)
  - `posY` (`double?`, 정규화 `[0.0, 1.0]`, 캔버스 배치가 없는 일반 모달 저장 시 `null`)
  - `scale` (`double`, 기본값 `1.0`, `[0.5, 2.0]` 범위)
  - `rotation` (`double`, 라디안 기본값 `0.0`, `[-3.1416, 3.1416]` 범위)
  - `hasCanvasTransform` (`posX != null && posY != null`)
- **직렬화 포맷 (`encodeLayerRoleSpec` / `parseLayerRoleSpec`)**:
  - 좌표/변형이 없는 경우(`posX == null && posY == null && |scale - 1.0| < 1e-4 && |rotation| < 1e-4`) 순수 역할 문자열(`'top'`, `'outer'`, `'bottom'`, `'shoes'`, `'acc'`)을 그대로 저장해 기존 5~7주차 테스트와 100% 호환된다.
  - 캔버스 배치 정보가 있는 경우 `layer_role` 컬럼에 `'$cleanRole|$x,$y,$scale,$rotation'`(소수점 4자리) 형식으로 패킹하고, 조회 시 `OutfitItem.layerRole`은 항상 순수 역할 토큰(`'outer'`, `'top'` 등)으로 복원되며 `posX`, `posY`, `scale`, `rotation`이 별도 필드로 복구된다.
- **카테고리별 기본 배치 및 레이어 규칙 (`defaultPlacementForCategory`)**:
  - `아우터`: `role: 'outer'`, `x: 0.56`, `y: 0.30`, `baseZ: 30`
  - `상의` / `원피스`: `role: 'top'`, `x: 0.44`, `y: 0.28`, `baseZ: 20`
  - `하의`: `role: 'bottom'`, `x: 0.50`, `y: 0.62`, `baseZ: 10`
  - `신발`: `role: 'shoes'`, `x: 0.50`, `y: 0.85`, `baseZ: 0`
  - `액세서리` / 기타: `role: 'acc'`, `x/y` 분산 배치, `baseZ: 40 + index`

### 2.2 무필터 옷장 조회 (`ClosetNotifier.getAllUnfilteredClothes`)

- `ClosetScreen`에서 카테고리/계절/색상 필터가 활성화되어 있더라도, `OutfitCanvasScreen`에서 의류 피커를 열면 `closetProvider.notifier.getAllUnfilteredClothes()` (`_dao.getAll()`)를 통해 전체 옷장을 조회한다.

---

## 3. UI 및 인터랙션 계약

### 3.1 `OutfitCanvasScreen` (`mobile/lib/screens/outfit_canvas_screen.dart`)
- **무대 영역 (`ValueKey('outfit_interactive_canvas')`)**:
  - `zIndex` 오름차순(동률 시 `clothesId` 오름차순)으로 정렬된 `Stack` 렌더링.
  - 각 아이템(`ValueKey('canvas_item_${clothesId}')`)은 탭 또는 드래그 시작(`onPanStart`) 시 선택되고, 드래그(`onPanUpdate`) 시 `posX`, `posY`를 `[0.08, 0.92]` 범위로 클램핑해 이동한다.
- **레이어 & 변형 제어 패널 (`ValueKey('canvas_transform_controls')`)**:
  - 4방향 레이어 순서 버튼(`>= 48×48dp`):
    - `ValueKey('layer_send_to_back_button')` ('맨 뒤로')
    - `ValueKey('layer_send_backward_button')` ('뒤로')
    - `ValueKey('layer_bring_forward_button')` ('앞으로')
    - `ValueKey('layer_bring_to_front_button')` ('맨 앞으로')
  - 크기/회전/초기화/삭제 컨트롤(`>= 48×48dp`):
    - `ValueKey('scale_down_button')`, `ValueKey('scale_slider')`, `ValueKey('scale_up_button')`
    - `ValueKey('rotate_left_button')`, `ValueKey('rotate_right_button')` (`±0.15 rad`, `[-0.785, 0.785]` 클램프)
    - `ValueKey('reset_transform_button')`, `ValueKey('remove_canvas_item_button')`
- **빠른 추가 바**:
  - 카테고리별 빠른 추가 버튼(`아우터 추가`, `상의 추가`, `하의 추가`, `신발 추가`, `액세서리 추가`) + `옷장에서 추가`(`ValueKey('open_closet_picker_button')`).
- **날씨 스냅샷 계약 보존**:
  - 신규 저장 시 30분 이내 유효한 최신 날씨만 첨부하며 만료/실패 날씨는 자동 첨부하지 않고 `'날씨 없이 저장'` 옵션을 제공한다.
  - 기존 코디 수정(`_isEditing`) 시 레이아웃/구성/메모/별점을 변경해도 기존 `outfit_weather` 스냅샷을 유지한다.

### 3.2 `WeatherOutfitScreen` (`mobile/lib/screens/weather_outfit_screen.dart`)
- 기존 `tempBrackets` 칩(`전체 코디`, `현재 날씨`, 8개 기온 구간) 및 `_conditionFilters`(`전체`, `Clear`, `Clouds`, `Rain`, `Snow`) 계약을 그대로 보존한다.
- **가상 기온 슬라이더 카드 (`ValueKey('virtual_temp_slider_card')`)**:
  - `ValueKey('virtual_temp_minus_button')` (`-1.0°C`, `>= 48×48dp`)
  - `ValueKey('virtual_temp_slider')` (`-15.0 ~ 35.0°C`, `divisions: 100`, `0.5°C` 단위)
  - `ValueKey('virtual_temp_plus_button')` (`+1.0°C`, `>= 48×48dp`)
  - `ValueKey('virtual_temp_label')`: 활성 상태 시 `가상 X.X°C (±3.5°C: Y.Y~Z.Z°C)` 및 `TemperatureSuitabilityService.classifyTemperature(_virtualTemp).label` 표시.
  - 슬라이더/버튼 조작 시 `_useVirtualSlider = true`, `selectedIndex = -1`로 전환하고 현재 기상 상태 필터(`_selectedCondition`)와 결합해 `outfitProvider.notifier.fetchMatchingOutfits(_virtualTemp, weatherCondition: conditionArg)`를 호출한다.
- **상세 바텀시트 캔버스 미리보기 (`ValueKey('outfit_detail_canvas_preview')`)**:
  - 구성 의류가 남은 코디 상세 시트에서 저장된/기본 `(posX, posY, scale, rotation, zIndex)` 순서대로 겹쳐진 코디 캔버스 프리뷰를 함께 렌더링한다.

### 3.3 `HomeScreen` & `ClosetScreen` 캔버스 진입점
- `HomeScreen._buildRecommendationCard`: `ValueKey('open_canvas_from_rec_$index')` (`캔버스에서 코디하기`, `>= 48×48dp`) 추가 → `OutfitCanvasScreen(initialItems: rec.items)`.
- `ClosetScreen` 선택 모드 하단 바: `ValueKey('open_canvas_from_selection_button')` (`캔버스 열기`, `>= 48×48dp`) 추가 → `OutfitCanvasScreen(initialItems: _selectedItems.values.toList())` (`Wrap`으로 360px/1.5x 배율 overflow 방지).

---

## 4. 검증 계획

1. **신규 8주차 테스트 (`mobile/test/week8_canvas_and_weather_test.dart`)**:
   - W8-02: `OutfitItemInput`/`OutfitItem` 변환 직렬화, `OutfitDao` 저장·조회·수정 라운드트립, 레거시 데이터 호환, `outfit_weather` 불변성.
   - W8-01/02: `OutfitCanvasScreen` 초기 아우터/상의 z-index 계층, 드래그 이동 및 경계 클램핑, 4방향 z-index 재정렬, 확대/축소/회전/초기화, 무필터 전체 옷장 피커.
   - W8-03: `WeatherOutfitScreen` 가상 기온 슬라이더 및 `±1°C` 버튼(`±3.5°C` 경계 포함), 기상 조건 복합 필터, `_matchingRequestId` 경합 방지, 상세 캔버스 프리뷰 및 캔버스 수정 복원.
   - W8-04: `360`/`412`/`768` 너비 × `1.0`/`1.5` 글자 배율 overflow 0건, 주요 컨트롤 `>= 48×48dp` 터치 영역, `HomeScreen`/`ClosetScreen` 캔버스 진입.
   - W8-05: `ClosetScreen` 다중 선택 → `OutfitCanvasScreen` 드래그/레이어/크기 편집 → 날씨 포함 저장 → `WeatherOutfitScreen` 슬라이더 탐색 → 수정 저장 E2E 시나리오.
2. **전체 회귀 검증**:
   - `flutter analyze --no-pub` (0 issues)
   - `flutter test --no-pub` (기존 123건 + 8주차 신규 테스트 전원 통과)
   - `.\run_tests.ps1` (백엔드 pytest + SQL 2건 + Flutter 분석 + Flutter 전체 테스트 통과)
3. **로그 및 보고**:
   - `week8_analyze.log`, `week8_flutter_test.log`, `week8_validation.log`, `docs/WEEK8_REVIEW.md`, `docs/WEEK8_REPORT.md`, `README.md`.

# 7주차 D5 아르곤 코드·테스트 검수 보고서 (Week 7 Review)

- **검수 일시**: 2026-11-11
- **검수 모델**: 아르곤 (`Gemini 4 Argon (High)`)
- **검수 대상**:
  - D1 산출물 (`app_colors.dart`, `clothes_dao.dart`, `app_theme.dart`, `tag_chip.dart`, `weather_badge.dart`, `cloth_card.dart`, `masonry_closet_grid.dart`, `color_palette_selector.dart`, `week7_common_ui_test.dart`)
  - D2~D3 플래시 구현 산출물 (`home_screen.dart`, `closet_screen.dart`, `clothes_add_screen.dart`, `main.dart`)
  - D4 플래시 테스트 및 보고 산출물 (`week7_screens_test.dart`, `week7_analyze.log`, `week7_flutter_test.log`, `week7_validation.log`, `docs/WEEK7_REPORT.md`, `README.md`)

---

## 1. 발견된 결함 및 수정 내역 (Findings & Fixes)

### [F1] `HomeScreen` 최소 터치 영역 위반 및 추천 에러 상태 UI 누락 (심각도: 중 / W7-01, W7-04)
- **파일 및 위치**: `mobile/lib/screens/home_screen.dart` (`manual_temp_button` 라인 878~887, 캐러셀 페이지 도트 라인 1085~1103, 추천 상태 분기 라인 905~913)
- **재현 조건**:
  1. `manual_temp_button`에 `minimumSize: Size(0, 36)` 및 `MaterialTapTargetSize.shrinkWrap`이 지정되어 높이 36dp로 렌더링됨 (W7-04 최소 48×48 논리 픽셀 기준 미달).
  2. 캐러셀 하단 페이지 도트(`GestureDetector` + 높이 8dp `AnimatedContainer`)의 터치 영역이 8dp였으며 스크린 리더용 `Semantics` 라벨이 없었음.
  3. `recommendationState.errorMessage != null`인 경우에도 에러 안내 대신 `insufficient_recommendations_container`("추천을 위해 상의와 하의가 각각 1벌 이상 필요합니다.")로 분기되어 재시도 행동(`refreshRecommendations`)이 노출되지 않았음.
- **수정 내용**:
  1. `manual_temp_button`의 `minimumSize`를 `const Size(48, 48)`, `tapTargetSize`를 `MaterialTapTargetSize.padded`로 수정.
  2. 캐러셀 도트를 `Semantics(button: true, selected: isActive, label: '추천 코디 ${i + 1}번 보기')`와 `ConstrainedBox(constraints: BoxConstraints(minWidth: 48, minHeight: 48))`로 감싸 최소 48×48dp 터치 영역과 접근성 라벨을 보장.
  3. `recommendationState.errorMessage != null`일 때 `ValueKey('recommendation_error_container')`와 `다시 추천받기`(`retry_recommendation_button`), `옷장 둘러보기` 버튼을 표시하도록 분기 추가.
- **회귀 테스트**: `mobile/test/week7_screens_test.dart` → `F1: HomeScreen manual_temp_button and carousel dots meet >=48x48dp touch targets and recommendation error shows retry UI` 추가 및 통과.

---

### [F2] `ClosetScreen` 필터 전환 시 다중 코디 선택 유실 및 색상 검색 포커스 충돌 (심각도: 고 / W7-02)
- **파일 및 위치**: `mobile/lib/screens/closet_screen.dart` (`_selectedIds` 및 `_openSaveOutfitModal` 라인 29~83, `_colorController` 동기화 라인 431~434, 529~559)
- **재현 조건**:
  1. 코디 선택 모드(`_selectionMode == true`)에서 카테고리 `'상의'` 필터로 셔츠를 선택한 뒤, `'하의'` 필터로 전환해 바지를 선택하고 `'코디 저장 모달 열기'`를 누르면 `_openSaveOutfitModal(state.items)`가 현재 필터링된 `state.items`만 조회하여 앞서 선택한 `'상의'` 아이템이 누락됨.
  2. `build()` 내부에서 포커스 여부와 무관하게 `_colorController.text = state.selectedColor ?? ''`를 대입하여, 사용자가 공백을 포함해 입력 중이거나 한글 조합 중일 때 250ms 디바운스 직후 커서 위치/조합 상태가 초기화될 수 있었음.
- **수정 내용**:
  1. 선택 상태를 `final Map<int, ClothesItem> _selectedItems`로 관리하여 필터가 바뀌어도 이미 선택된 `ClothesItem` 인스턴스를 보존하고, 의류 삭제 시 `_selectedItems.remove(item.clothesId)`로 정리하도록 수정.
  2. `_colorFocusNode`를 도입해 입력창이 포커스를 갖고 있지 않을 때(외부 칩 선택·필터 초기화 시)만 `_colorController.text`를 동기화하고, `ValueListenableBuilder<TextEditingValue>`로 지우기(`clear`) 아이콘이 즉시 갱신되도록 개선.
- **회귀 테스트**: `mobile/test/week7_screens_test.dart` → `F2: ClosetScreen selection mode preserves selected items across category filter switches` 추가 및 통과.

---

### [F3] `ClothesAddScreen` 수동 폴백 상태에서 저장 실패 시 상태 배너 오표시 (심각도: 저 / W7-03)
- **파일 및 위치**: `mobile/lib/screens/clothes_add_screen.dart` (`_save` 라인 355~397)
- **재현 조건**:
  - AI 분석 실패 또는 취소로 인해 `AddScreenState.manual`(`_cleanPath == null`, 배너 `'수동 등록 모드'`)에 진입한 상태에서 사용자가 카테고리 드롭다운을 선택해 저장을 시도했으나 DB 오류가 발생하면, 실패 처리 분기에서 무조건 `_state = AddScreenState.ready`로 덮어써 `'다시 분석'` 안내 영역이 사라지고 `'속성 확인 및 보정'` 배너로 바뀌는 문제가 있었음.
- **수정 내용**:
  - 저장 진입 전 `previousState`를 기록하고, 저장 실패 시 `previousState == AddScreenState.manual`이거나 `_cleanPath == null`이면 `AddScreenState.manual`을 유지하도록 수정.
- **회귀 테스트**: `mobile/test/week7_screens_test.dart` → `F3: ClothesAddScreen preserves manual fallback state when save fails without clean image` 추가 및 통과.

---

## 2. 체크리스트 대조 결과

| 검수 항목 | 결과 | 근거 |
|---|---|---|
| W7-01 홈 대시보드 상태 전환·Top 3 캐러셀·위치 배지·수동 기온 연동 | 통과 | `HomeScreen` 7개 상태 분기, `recommendation_page_indicator`, 스와이프/이전·다음/도트(48×48dp), 추천 에러 재시도 UI 검증 완료 |
| W7-02 옷장 카테고리 탭·색상/계절 칩·필터 요약·핀터레스트 가변 그리드 | 통과 | `MasonryClosetGrid`(2열/3열 반응형, PNG IHDR 비율/카테고리 폴백, `OrdinalSortKey`, 안정 키), 다중 필터 코디 선택 보존 검증 완료 |
| W7-03 촬영/등록 6단계 상태 배너·원본/누끼 토글·12색 팔레트·계절 칩·Draft 보호 | 통과 | `add_state_banner`, 12색 팔레트+직접 입력, 계절 원클릭 칩, 수동 속성 안내, 중복 저장 방지, 수정 취소 시 기존 사진 보존 검증 완료 |
| W7-04 반응형(`360`, `412`, `768`)·텍스트 배율(`1.0`, `1.5`) 오버플로우 0건·터치 48dp·접근성 | 통과 | 3개 핵심 화면 모두 6개 뷰포트×배율 조합에서 `tester.takeException() == null`, 모든 주요 인터랙티브 컨트롤 `>=48x48dp` 및 `Semantics` 검증 완료 |
| W7-05 정적 분석·전체 회귀 통과 및 실기기 미검증 정직성 | 통과 | `flutter analyze` 0 이슈, 전체 테스트 100% 통과, Android 실기기 미연결로 인해 W7-05 달성도 `0%`(전체 달성도 `85%`)로 정직하게 산정 |

# 7주차 개발 결과 보고서 — 모바일 코어 UI 고도화

> **상태: 최종 검수 완료 (D1 아르곤 공통 설계 → D2~D4 플래시 구현·검증 → D5 아르곤 코드·테스트 검수 및 결함 3건 수정 완료)**  
> **검증 범위 요약: 모바일 핵심 3대 화면(홈·옷장·등록) 고도화 및 공통 반응형/접근성 체계를 구현하고, 전체 회귀(백엔드 138건, SQL 2건, Flutter 123건, 정적 분석 0 이슈)를 100% 통과시켰으며, 물리 기기 미연결로 인한 실기기 렌더링 성능은 미검증으로 투명하게 분리함.**

---

## 1. 이번 주 목표

`docs/WEEK7_DESIGN.md`에 정의된 7주차 목표는 기존 6주간 구축된 SQLite 로컬 DB, 온디바이스 코디 추천 엔진, 날씨 프록시/캐시, AI 누끼/속성 감지 파이프라인의 데이터 계약과 기능을 100% 보존하면서, **홈 대시보드 → 옷장 카탈로그 탐색 → 촬영·등록·보정 흐름을 완성도 높은 모바일 UI로 연결하고 반응형/접근성 기준을 확립**하는 것입니다.

### 작업 항목 및 완료 기준 (계획 가중치)

| ID | 작업 | 계획 완료 기준 | 가중치 |
|---|---|---|---:|
| **W7-01** | 홈 대시보드 | 기온·체감온도·옷차림 안내·조회 시각·위치 출처 표시, Top 3 추천 캐러셀과 현재 페이지 표시, 등록/옷장 진입 제공. 로딩·오류·추천 부족·날씨 없음 상태에서 다음 행동 가능 | 25% |
| **W7-02** | 옷장 카탈로그 | 카테고리 탭, 색상/계절 칩, 적용 필터·결과 개수·초기화, 이미지 비율을 살린 핀터레스트형 가변 높이 그리드. 복합 필터·빈 옷장·검색 결과 없음·이미지 누락·기존 수정/삭제/코디 선택/페어링 정상 동작 | 25% |
| **W7-03** | 촬영·등록·보정 | 준비/AI 분석/저장 상태를 구분해 표시, 원본/누끼 프리뷰 전환, 카테고리 확인·색상 팔레트·계절 선택으로 빠른 보정. 실패 시 재시도/수동 등록, 중복 저장 방지, 취소 후 임시 파일 정리 및 기존 사진 보존 | 25% |
| **W7-04** | 공통 UI·접근성 | 공통 카드/간격/색상/버튼 상태 통일, 화면 너비 360·412·768 논리 픽셀과 글자 배율 1.0·1.5에서 overflow 없음. 터치 영역 최소 48 논리 픽셀, 색상 선택에 텍스트/선택 상태 제공, 주요 컨트롤 접근성 라벨 확인 | 10% |
| **W7-05** | 통합 검증·보고 | 정적 분석·전체 회귀 통과, Android 실제 데이터 흐름 확인, 변경 화면 증거와 실행 로그 확보, 최종 주간 보고 작성. 실행 불가능한 검증은 미검증과 사유로 명시 | 15% |

---

## 2. 실제로 완성한 것

### 2.1 기존 기능 보존 vs 이번 주 개선 사항 구분

| 영역 | 기존 유지 동작 (회귀 검증 완료) | 7주차 신규 개선 사항 |
|---|---|---|
| **홈 대시보드** | • 4대 기온 출처(`freshWeather`, `staleWeather`, `manualInput`, `none`) 분류<br>• 수동 기온 유지 및 현재 날씨 복귀<br>• 오래된 날씨(30분 초과/갱신 실패) OOTD 자동 첨부 방지<br>• 온디바이스 복합 추천 점수 계산 및 추천 사유 | • **비차단 로딩(`weather_loading_card`)**: 날씨 조회 지연 중에도 빠른 액션 버튼과 로컬 추천 즉시 조작 가능<br>• **날씨 없음 상태 안내**: 날씨 불러오기, 서울 기본 위치 조회, 기온 직접 입력 액션 제공<br>• **Top 3 추천 캐러셀**: 좌우 스와이프 및 이전/다음 버튼, 페이지 인디케이터(`${i+1} / ${outfits.length}`), 아이템 삭제 시 인덱스 동적 클램핑<br>• **추천 부족 상태 안내**: 부족 카테고리 배지 표시 및 '옷 등록하기', '옷장 둘러보기' 원클릭 연동 |
| **옷장 카탈로그** | • SQLite AND 결합 및 계절 규칙(사계절 포함)<br>• 의류 수정/삭제 및 코디 선택 모드<br>• 1:1 페어링 추천 바텀시트 실시간 구독<br>• 자유 텍스트 색상 검색 | • **표준 12색 팔레트 칩(`ColorPaletteSelector`)**: 한글명+영문 토큰+HEX 매핑, `ClothesDao` 동의어 교차 검색<br>• **필터 요약 바**: 현재 결과 수(`총 N벌`), 활성 필터 개별 해제 칩, 전체 필터 초기화 버튼<br>• **가변 높이 핀터레스트 그리드(`MasonryClosetGrid`)**: 외장 패키지 없이 순수 Flutter 구현, IHDR 실제 이미지 종횡비/카테고리 종횡비 반영, `OrdinalSortKey` 읽기 순서 보장<br>• **안전한 이미지 폴백**: 누락/손상 이미지 시 `Icons.checkroom_rounded` 안전 렌더링 |
| **촬영·등록·보정** | • AI 배경 제거(누끼) 및 카테고리/색상 추론<br>• SQLite v2 로컬 저장 및 트랜잭션<br>• 분석 실패 시 수동 직접 등록 전환 | • **6단계 상태 배너(`AddScreenState`)**: idle → preparing → analyzing → ready → manual → saving 상태 명확화<br>• **프리뷰 전환**: 원본 사진 / 누끼 이미지 `ChoiceChip` 즉시 전환<br>• **원클릭 빠른 보정**: 12색 팔레트 칩 및 5대 계절 칩 원클릭 선택<br>• **경합 차단**: 세대 번호(`_requestGeneration`)와 `_dirtyFields`로 늦은 AI 응답의 사용자 수동 입력 덮어쓰기 방지<br>• **파일 무결성**: `ClothesImageDraft`로 연속 사진 교체 시 이전 임시파일 자동 삭제, 편집 취소 시 기존 등록 사진 안전 보존, 저장 중 더블탭 차단 |
| **공통 반응형·접근성** | • AppTheme 기본 라이트 테마 | • **반응형 브레이크포인트(`AppBreakpoints`)**: 360/412/768px 너비 및 1.0/1.5 글자 배율에서 RenderFlex overflow 0건<br>• **터치 타깃 준수**: 모든 버튼, 필터 칩, 코디 선택 토글 최소 48×48dp 터치 영역 확보<br>• **접근성 시맨틱**: 색상 칩 명칭/선택 상태 및 스크린리더 `Semantics` 라벨 부여 |

### 2.2 변경 및 신규 파일 목록

```text
smart-closet/
├── docs/
│   ├── WEEK7_DESIGN.md                  # [신규] 7주차 상세 설계서 및 계약서
│   ├── WEEK7_REVIEW.md                  # [신규] D5 아르곤 코드·테스트 검수 보고서
│   └── WEEK7_REPORT.md                  # [신규] 7주차 개발 결과 보고서 (본 문서)
├── mobile/
│   ├── lib/
│   │   ├── core/
│   │   │   ├── constants/app_colors.dart        # [수정] 12색 표준 팔레트 토큰 및 동의어 매핑
│   │   │   ├── database/clothes_dao.dart        # [수정] 표준 토큰/동의어 교차 검색 지원
│   │   │   ├── storage/local_file_manager.dart  # [수정] 테스트 인스턴스 주입 인터페이스 추가
│   │   │   └── theme/app_theme.dart             # [수정] 반응형 브레이크포인트 및 48dp 터치 테마
│   │   ├── screens/
│   │   │   ├── home_screen.dart                 # [수정] 비차단 로딩, Top 3 캐러셀, 페이지네이션, 추천 오류 복구
│   │   │   ├── closet_screen.dart               # [수정] 복합 필터 바, 요약 칩, MasonryGrid, 다중 필터 코디 선택 보존
│   │   │   └── clothes_add_screen.dart          # [수정] 상태 배너, 프리뷰 전환, 경합 방지, 칩 보정
│   │   ├── widgets/
│   │   │   ├── cloth_card.dart                  # [수정] 종횡비 자동 계산, 48dp 선택 토글
│   │   │   ├── color_palette_selector.dart      # [신규] 12색 팔레트 선택 컴포넌트
│   │   │   ├── masonry_closet_grid.dart         # [신규] 2열/3열 가변 높이 핀터레스트 그리드
│   │   │   ├── tag_chip.dart                    # [수정] 48dp 터치 영역 및 Semantics 추가
│   │   │   └── weather_badge.dart               # [수정] 큰 글자 배율 줄바꿈 유연 레이아웃
│   │   └── main.dart                            # [수정] 탭 간 네비게이션 콜백 연동
│   └── test/
│       ├── week7_common_ui_test.dart            # [신규] 공통 토큰/반응형/터치영역 검증 (4건)
│       └── week7_screens_test.dart              # [신규] 7주차 화면 계약, 반응형, E2E, D5 회귀 검증 (20건)
├── week7_analyze.log                    # [신규] flutter analyze 실행 로그 (0 issues)
├── week7_flutter_test.log               # [신규] flutter test 실행 로그 (123/123 pass)
├── week7_validation.log                 # [신규] run_tests.ps1 전체 검증 로그 (전체 pass)
└── README.md                            # [수정] 7주차 구현 상태 및 아키텍처 업데이트
```

### 2.3 D5 아르곤 코드·테스트 검수 및 수정 요약 (`docs/WEEK7_REVIEW.md`)

1. **[F1] `HomeScreen` 최소 터치 영역 및 추천 에러 복구 UI 보완**:
   - `manual_temp_button`의 `minimumSize: Size(0, 36)`(`shrinkWrap`) 및 캐러셀 도트(8dp)가 W7-04 최소 48×48dp 기준에 미달하던 문제를 수정해 모두 `>=48x48dp` 터치 영역과 `Semantics` 라벨을 부여함.
   - `recommendationState.errorMessage != null`일 때 전용 에러 안내(`recommendation_error_container`)와 `다시 추천받기`(`retry_recommendation_button`) 액션을 표시하도록 보강.
2. **[F2] `ClosetScreen` 필터 전환 시 다중 코디 선택 보존 및 색상 입력창 포커스 보호**:
   - 코디 선택 모드에서 카테고리/색상 필터를 바꿔가며 의류를 선택할 때 기존에는 현재 화면의 `state.items`만 참조해 다른 필터에서 선택한 의류가 누락되던 문제를 `Map<int, ClothesItem> _selectedItems` 캐시로 해결.
   - 색상 검색 `TextField`가 포커스를 가진 동안에는 외부 상태 동기화가 커서/조합을 덮어쓰지 않도록 `_colorFocusNode` 및 `ValueListenableBuilder`를 적용.
3. **[F3] `ClothesAddScreen` 수동 폴백 상태 저장 실패 시 상태 배너 보존**:
   - AI 분석 실패/취소 후 `AddScreenState.manual`(`_cleanPath == null`) 상태에서 저장 실패 시 `AddScreenState.ready`로 잘못 전환되던 로직을 수정하여 `AddScreenState.manual` 상태와 재분석 액션을 유지.

### 2.4 실행 검증 증거

- **정적 분석 (`week7_analyze.log`)**:
  - 명령: `flutter analyze --no-pub`
  - 환경: Windows 10 x64 / Flutter 3.x
  - 결과: **Exit Code 0, 0 issues found (ran in 4.9s)**
- **모바일 단위·위젯·통합 테스트 (`week7_flutter_test.log`)**:
  - 명령: `flutter test --no-pub`
  - 환경: Windows 10 x64 / Flutter 3.x
  - 결과: **Exit Code 0, 123 / 123 통과 (0 실패, 0 스킵, 100% Pass)**
  - 신규 검증 24건 (`week7_screens_test.dart` 20건, `week7_common_ui_test.dart` 4건) 포함 전원 통과.
- **전체 풀스택 회귀 스위트 (`week7_validation.log`)**:
  - 명령: `powershell -ExecutionPolicy Bypass -File .\run_tests.ps1`
  - 환경: Windows 10 x64 / Python 3.12 / Flutter 3.x
  - 결과: **Exit Code 0, 전체 5개 스위트 통과**
    1. Backend pytest: **138 passed**
    2. SQL schema simulation: **PASS** (테이블 스키마, 인덱스, 외래키, 샌드박스 5/5단계 검증)
    3. SQL CRUD simulation: **PASS** (CRUD 트랜잭션 및 무결성 제약)
    4. Flutter static analysis: **PASS** (0 issues)
    5. Flutter tests: **PASS** (123 passed)

---

## 3. 못 끝낸 것과 그 이유

| 구분 | 항목 | 구체적 원인 | 영향 | 해결에 필요한 조건 | 후속 담당 |
|---|---|---|---|---|---|
| **부분 완료(실기기 기본 검증 추가)** | Android 실기기 profile 빌드 구동 및 50벌 스크롤 프레임 레이트/지연 시간 측정 | 2026-11-18에 `Samsung SM-S926N (<device-serial>, Android 17 / API 37)` 실기기를 연결해 `app-profile.apk`(76.7MB) 구동 검증을 완료함:<br>• 콜드 스타트: `TotalTime: 674ms`, `WaitTime: 681ms`<br>• 웜 스타트: `TotalTime: 101ms`, `WaitTime: 105ms`<br>• `dumpsys gfxinfo` (Android `ViewRootImpl`): `Total frames rendered: 10`, `Janky frames: 0 (0.00%)`, `p50=5ms`, `p95=6ms`, `GPU p95=2ms` (`Skia Vulkan`)<br>• 화면 캡처: `phone_week8_home.png`, `phone_week8_closet.png`<br>**남은 미검증**: 실기기 로컬 DB 내 기존 등록 의류가 1벌(`반팔티`)만 존재해 50벌 대량 스크롤 프로파일링 및 Flutter DevTools 내부 타임라인 측정은 미수행 | 기본 앱 기동, 홈/옷장 렌더링, 터치 반응성은 실기기에서 정상 확인되었으나 50벌 대량 스크롤 부하 성능은 미측정 | 실기기에 테스트용 50벌 시드 데이터 투입 후 `flutter run --profile` DevTools 프레임 타임라인 측정 | 9~10주차 통합 QA 단계 |
| **미검증** | 외부 상용 날씨 API(OpenWeatherMap) 및 원격 rembg 서버 실호출 | 외부 유료 API 비밀키 미주입 및 실기기 테스트 중 로컬 FastAPI 백엔드 서버 미기동 상태 | 실기기 홈 화면에 네트워크 연결 오류 안내 배너가 정상 노출됨은 확인했으나, 실제 API Key/rembg 서버 E2E는 로컬 Mock/테스트 대역으로만 검증됨 | 백엔드 서버 기동 + 유효 API Key 주입 환경에서 스테이징 E2E 확인 | 9~10주차 통합 QA 단계 |

> **원칙 준수**: 데스크톱 위젯 테스트 결과를 안드로이드 실기기 60fps나 UI 50ms 달성으로 둔갑시키지 않고, 실기기 미연결 사유를 명시하여 `미검증`으로 분리하였습니다.

---

## 4. 목표 달성도

`docs/WEEK7_DESIGN.md`의 완료 기준 규정("실기기 검증을 못 했다면 W7-05는 완료로 계산하지 않는다. 점수는 각 항목의 완료 기준과 검증 증거를 모두 충족한 경우에만 부여한다")에 따라 엄격히 산정하였습니다.

| ID | 작업 항목 | 가중치 | 완료 여부 | 획득 점수 | 충족된 완료 기준 및 검증 증거 |
|---|---|---:|:---:|---:|---|
| **W7-01** | 홈 대시보드 | 25% | **완료** | **25%** | • 기온/체감온도/옷차림안내/조회시각/출처 배지 표시<br>• Top 3 캐러셀, 페이지 인디케이터, 이전/다음 버튼<br>• 비차단 로딩(`weather_loading_card`), 오류, 추천 부족, 날씨 없음 안내<br>• 증거: `week7_screens_test.dart` 4건 통과 |
| **W7-02** | 옷장 카탈로그 | 25% | **완료** | **25%** | • 7 카테고리 탭, 6 계절 칩, 12색 팔레트 칩, 자유 색상 검색<br>• 필터 요약 바(`closet_result_count`), 개별 해제 칩, 전체 초기화<br>• `MasonryClosetGrid` 가변 높이 그리드, 종횡비 자동 계산, `OrdinalSortKey`<br>• 빈 옷장, 검색결과 없음, 누락 이미지 폴백, 수정/삭제/코디선택/페어링 보존<br>• 증거: `week7_screens_test.dart` 3건 + `week7_common_ui_test.dart` 2건 통과 |
| **W7-03** | 촬영·등록·보정 | 25% | **완료** | **25%** | • 6단계 상태 배너(`AddScreenState`), 원본/누끼 프리뷰 전환<br>• 카테고리 제안 확인 필수 계약, 12색 팔레트 및 계절 칩 원클릭 보정<br>• 수동 입력 안내 문구, 세대 번호/dirty 플래그 덮어쓰기 방지<br>• `ClothesImageDraft` 연속 사진 교체 정리, 편집 취소 보존, 저장 더블탭 차단, 키보드 스크롤 접근성<br>• 증거: `week7_screens_test.dart` 6건 통과 |
| **W7-04** | 공통 UI·접근성 | 10% | **완료** | **10%** | • 360·412·768 너비 및 1.0·1.5 글자 배율에서 overflow 0건 달성<br>• 주요 인터랙티브 요소 최소 48×48dp 터치 영역 준수<br>• 색상 칩 텍스트/체크마크/Semantics 라벨 제공<br>• 증거: `week7_screens_test.dart` 3건 + `week7_common_ui_test.dart` 2건 통과 |
| **W7-05** | 통합 검증·보고 | 15% | **미완료** | **0%** | • 정적 분석 0 이슈, 전체 회귀 스위트 100% 통과(123/123), 로그 3건 생성 완료<br>• 2026-11-18 `SM-S926N` 실기기 `app-profile.apk` 기동(Cold `674ms`, Warm `101ms`) 및 홈/옷장 스크린샷 확보<br>• **미달성 사유: 실기기 내 의류 1벌 상태로 50벌 대량 스크롤 프로파일링 미수행, 백엔드·외부 실제 날씨 API 실연동 미수행**<br>• 엄격 기준에 따라 부분 점수 없이 0점 처리 |
| **합계** | **목표 달성도** | **100%** | — | **85%** | **계획 가중치 합계: 85% / 100%** |

### 별도 테스트 통과율

- **전체 테스트 통과율: 100% (263 / 263 건)**
  - Flutter 테스트 (단위 / 위젯 / 통합): **123 / 123 건 (100%)**
  - Flutter 정적 분석: **0 issues (100%)**
  - 백엔드 pytest 스위트: **138 / 138 건 (100%)**
  - SQL 스키마 및 CRUD 시뮬레이션: **2 / 2 건 (100%)**

---

## 5. 다음 주 목표

1. **7주차 잔여 검증 환경 해소 (최우선)**:
   - 물리 Android 기기 또는 GPU 가속 에뮬레이터 환경 확보
   - `flutter run --profile`로 홈 진입 시간 및 50벌 옷장 스크롤 프레임 레이트 프로파일링 수행
   - 실기기 화면 스크린샷 증거 보강
2. **8주차 핵심 기능 착수 (자유 코디 캔버스 & 가상 기온 탐색)**:
   - 자유 드래그&드롭 의류 배치 캔버스 구현
   - 의류 레이어 순서(z-index) 및 크기/회전 조정 인터페이스
   - 캔버스 코디 세트 저장 및 기존 OOTD 데이터와 양방향 호환
   - 가상 기온 슬라이더 연동을 통한 기온별 과거 코디 즉시 탐색

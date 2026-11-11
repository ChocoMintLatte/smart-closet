# 6주차 실행 계획: 온디바이스 코디 추천

- 작성일: 2026-11-04
- 상태: 단계 0~4 구현 및 데스크톱 자동화/벤치마크 검증 완료 (상세 보고서: `docs/WEEK6_REPORT.md`, 실기기 profile/release 및 외부 날씨 실키 E2E는 미검증).
- 목표: 로컬 옷장과 OOTD 만족도를 사용해 Dart에서 오늘 코디 Top 3와 특정 의류 페어링을 계산하고, 최소 UI에서 오프라인으로 사용한다.
- 역할: 아르곤은 설계 확정·핵심 엔진·최종 검수, 플래시는 확정 계약에 따른 연결·검증·문서 작업을 담당한다. 모델 명칭은 사용자가 지정한 작업 담당 이름으로 사용한다.

## 1. 현재 상태와 범위

기준 문서는 `IMPLEMENTATION_PLAN_10WEEKS.md`, `REQUIREMENTS.md`, `WEEK5_DESIGN.md`, `WEEK5_REPORT.md`이며 실제 코드와 충돌하면 현재 코드를 확인하고 변경 이유를 남긴다.

현재 확인한 사항:

- `ClothesItem`에 category, subCategory, colorHex, color, season이 있고, 로컬 `OutfitDao`에 1~5 만족도와 의류 구성이 있다.
- `WeatherNotifier`는 날씨만 조회한다. `WeatherState.todayRecommendations`와 이를 읽는 `HomeScreen`은 남아 있지만 로컬 추천 엔진 연결이 없다.
- `ApiService`와 Python에 레거시 서버 추천 구현이 남아 있다. Python 구현은 색상명 매트릭스, 3단계 계절 판정, 첫 번째 아우터 선택, Top 5 방식이므로 그대로 이식하지 않는다.
- `closetProvider.items`는 화면 필터가 적용된 목록이다. 추천 입력으로 직접 쓰면 하의 탭 선택만으로 상의가 사라질 수 있다.
- 5주차 보고서에 실제 외부 날씨 API와 Android E2E 미검증이 남아 있다. 기존 테스트 통과 수는 과거 보고값이며 이번에 재실행한 결과와 구별한다.

이번 주 포함: 순수 Dart 색상/기온/선호 점수, 후보 생성과 정렬, 독립 추천 provider, 홈 Top 3 및 페어링 진입점, 테스트와 성능 측정.

이번 주 제외: 7주차 전체 UI 재설계, 8주차 드래그 캔버스·기온 슬라이더, 백업/복원, 계정/서버 추천 확장, AI 모델 재학습. DB 변경은 원칙적으로 필요 없다.

## 2. 담당과 순서

| 순서 | 담당 | 작업 | 다음 담당에게 전달할 결과 |
|---|---|---|---|
| 0 | 아르곤 | 현재 코드·기준 테스트 확인, 아래 계약 확정 | 확정 설계, 함수 시그니처, 변경 가능 파일 |
| 1 | 아르곤 | 순수 Dart 색상·기온·만족도 점수 및 두 추천 엔진 구현 | 엔진, 모델, 핵심 단위 테스트, 호출 예시 |
| 2 | 플래시 | 로컬 데이터 조회·provider·홈·페어링 연결 | 작동하는 최소 UI, 상태/오프라인 테스트 |
| 3 | 플래시 | 경계·회귀 테스트, 재현 가능한 벤치마크, 보고서 초안 | 실제 실행 명령·결과·미검증 목록 |
| 4 | 아르곤 | 계약/회귀/점수/성능 증거 검수, 필요한 수정과 재검증 | 최종 보고서와 잔여 이슈 |

동일 작업 폴더에서는 순차로 진행한다. 한 담당이 수정하는 동안 다른 담당에게 같은 파일 수정을 맡기지 않는다. 단계 완료 때 변경 파일, 공개 인터페이스, 검증 결과, 다음 할 일을 짧게 기록한다.

## 3. 엔진 계약

### 3.1 구조와 입력

권장 신규 파일(최종 경로는 단계 0에서 확정):

- `mobile/lib/services/recommendation/color_harmony_service.dart`
- `mobile/lib/services/recommendation/temperature_suitability.dart`
- `mobile/lib/services/recommendation/recommendation_engine.dart`
- `mobile/lib/providers/recommendation_provider.dart`

기존 `models/recommendation_result.dart`를 검토해 점수 breakdown, 추천 이유, 부족한 정보, 기온 출처를 표현한다. 서버 JSON의 기본 80점이 로컬 추천 결과를 대신하지 않게 한다.

엔진은 옷장 전체 목록, 기온 컨텍스트, 로컬 만족도 통계를 입력받는다. 네트워크·DB·파일 읽기·현재 시각 조회를 내부에서 직접 하지 않는다. 시각은 필요한 계층에 주입한다. 동일한 입력은 항상 동일한 결과를 반환하며 입력 목록을 변경하지 않는다.

### 3.2 점수 단위

각 부분점수 `weather`, `color`, `user`를 **0~100**으로 정규화한다.

`total = 0.4 * weather + 0.4 * color + 0.2 * user`

- 화면에 기온 기여도 0~40, 색상 기여도 0~40, 만족도 기여도 0~20을 제공할 수 있다.
- 0~40 색상 점수에 다시 0.4를 곱하는 이중 가중치를 금지한다.
- 정렬은 반올림 전 점수로 하고 표시할 때만 반올림한다. 모든 결과는 유한하고 0~100 범위다.
- 추천 점수는 규칙 기반 적합도이며 확률·정확도·AI 신뢰도로 표시하지 않는다.

### 3.3 색상 조화

1. 유효한 `#RRGGBB`를 우선 사용한다. 없거나 잘못되면 현재 저장되는 색상명의 명시적 팔레트 매핑을 사용하고, 그것도 없으면 unknown으로 처리한다. 임의 검정색으로 바꾸지 않는다.
2. RGB→HSL을 직접 계산하며 hue 차이는 `min(abs(h1-h2), 360-abs(h1-h2))`로 계산한다.
3. 뉴트럴(낮은 채도·흑백), 모노크롬, 톤온톤, 유사색, 보색, 그 외 조합을 구분한다. 임계값·판정 우선순위·점수표를 아르곤이 단계 0에서 확정하고 테스트 예시와 함께 이 문서에 추가한다.
4. 색상 A/B 순서에 대해 대칭이어야 한다. 무채색 hue를 유채색처럼 해석하지 않는다.
5. 정보가 없으면 중립 50점과 '색상 정보 부족'을 반환한다. 착장 전체 색상 점수는 포함된 의류의 모든 서로 다른 쌍 점수 평균으로 정의한다.

### 3.4 기온 적합도와 아우터

실제 기온 기준 8구간을 그대로 사용한다: `t >= 28`, `[23,28)`, `[20,23)`, `[17,20)`, `[12,17)`, `[9,12)`, `[5,9)`, `t < 5`.

- 계절/세부 카테고리별 8구간 적합도 표를 단계 0에서 확정한다. 의류별 점수 평균을 착장 기온 점수로 사용하고, 아우터 누락 시 적용할 상한/감점도 표에 명시한다.
- 현재 데이터는 '봄/여름/가을/겨울/사계절' 중심이다. 기존 복합 문자열은 알려진 토큰만 정규화하고 null·알 수 없는 값은 정보 부족으로 다룬다.
- 등록 정보가 없는 보온성·소재를 색상에서 추측하지 않는다. 범용 계절 태그의 한계를 설명한다.
- 제안 기본 정책: 17℃ 미만은 아우터 포함 후보를 우선 생성하고 없으면 부족 안내와 감점, 17~23℃ 미만은 아우터 유무 모두 평가, 23℃ 이상은 아우터 없는 후보를 생성한다. 최종 임계값은 단계 0에서 확정한다.
- 보유 아우터를 모두 점수화한다. 목록 첫 번째 항목을 무조건 선택하지 않는다.
- NaN/Infinity는 명시적 입력 오류로 처리한다. 정상 범위의 음수 기온은 허용한다.

### 3.5 사용자 만족도

초기 규칙은 단순하게 고정한다:

- 유효한 로컬 OOTD 별점 1~5를 `(rating - 1) / 4 * 100`으로 변환한다.
- 각 의류가 포함된 기록들의 변환 점수 평균을 그 의류의 선호 점수로 사용한다. 기록이 없으면 50점이다.
- 착장 선호 점수는 구성 의류 선호 점수 평균이다. 여러 벌이 포함된 한 기록은 의류별로 한 번씩만 반영한다.
- 삭제된 의류·빈 코디·잘못된 별점은 통계에서 제외한다. 코디 수정/삭제 시 통계를 갱신한다.
- 기존 저장 기본 별점이 5인 점은 제한 사항으로 남긴다. 별도의 사용자 평가를 받은 것으로 과장하지 않는다.
- 후보마다 DB를 재조회하지 않고 한 번 읽은 기록으로 집계한다.

### 3.6 Top 3 및 페어링

- 풀착장 최소 구성은 상의 1 + 하의 1이며 아우터는 기온 정책을 따른다. 신발·원피스 전용 코디 확장은 이번 주 필수 범위에서 제외한다.
- 보유 의류 ID만 사용하고 한 착장에서 중복 ID를 허용하지 않는다. 동일한 ID 집합은 한 번만 반환한다.
- 상의나 하의가 없으면 빈 결과와 구체적인 부족 사유를 반환한다. 후보가 1~2개이면 실제 개수만 반환한다.
- 전체 점수 내림차순, 동점이면 구성 ID의 정렬된 튜플 오름차순으로 순서를 고정한다. 입력 순서가 바뀌어도 결과가 같다.
- 페어링은 상의→하의/아우터, 하의→상의/아우터, 아우터→상의/하의를 기본 호환표로 한다. 미지원 카테고리는 지원 범위 안내를 반환한다.
- 페어링은 대상 자신을 제외하고 두 의류 조합의 동일한 점수식을 적용해 최대 8개를 반환한다. 대상이 삭제됐으면 이전 결과를 지운다.
- 재현 가능한 완전 탐색을 먼저 구현한다. 50벌 측정에서 병목이 확인되면 최적화하되, 가지치기가 정확한 Top 3를 놓치지 않는지 작은 데이터 완전 탐색 결과와 비교한다.

## 4. 오프라인 및 상태 연결

| 기온 상태 | 추천 동작 | 표시/저장 규칙 |
|---|---|---|
| 최신 날씨 있음 | 실제 기온으로 추천 | 기존 최신 날씨 표시 |
| stale/만료 날씨만 있음 | 마지막 알려진 기온으로 추천 가능 | 조회 시각과 '마지막 날씨 기준' 표시. 현재 날씨로 자동 저장 금지 |
| 날씨 없음 | 사용자가 숫자로 입력한 기온으로 추천 | '입력 기온 기준' 표시. 실제 관측 날씨 스냅샷으로 저장 금지 |
| 날씨·입력 기온 모두 없음 | 색상/선호 기반 추천 제공 | weather=50으로 중립 처리, '기온 미반영' 표시 |

수동 기온은 최소 숫자 입력만 구현하며 8주차 슬라이더를 선행하지 않는다. 입력 기온이 선택돼 있으면 날씨 갱신으로 조용히 덮어쓰지 않고 '현재 날씨 사용'으로 명시적으로 전환한다. 날씨 캐시 영속화를 이번 주 필수로 추가하지 않아도, 앱 재시작 후 날씨가 없는 상태에서 추천이 가능해야 한다.

- `recommendationProvider`를 날씨 상태와 분리한다. 추천 실패가 날씨 성공 상태를 덮어쓰지 않게 한다.
- 옷장은 필터 없는 `ClothesDao` 조회로 읽고, UI 필터 상태를 변경하지 않는다.
- 의류 등록/수정/삭제와 OOTD 별점 수정/삭제를 구독해 재계산한다. 관련 provider의 기존 mutation 알림 방식을 재사용한다.
- 비동기 데이터 로드에는 세대 번호/취소 정책을 적용해 이전 결과가 최신 삭제·변경을 덮어쓰지 않게 한다.
- 홈은 기존 카드 구조를 활용해 Top 3, 부분점수/이유, 부족 상태를 표시한다. '2벌 이상' 안내를 '상의와 하의가 필요합니다' 등 실제 조건으로 고친다.
- 옷장 선택 항목에서 페어링 바텀시트/간단 화면으로 진입한다. 추천 저장을 연결한다면 기존 `OutfitDao`와 날씨 첨부 정책을 그대로 사용한다.
- 앱 추천 경로는 서버 `/recommendations/today`, `/recommendations/pair`를 호출하지 않는다. 레거시 API 전체 삭제는 요구하지 않는다.

## 5. 검증과 성능 완료 기준

| 영역 | 필수 검증 |
|---|---|
| 색상 | RGB/HSL 알려진 값, hue 359°/1°, 흑백·회색, 대칭성, 잘못된 hex, 팔레트/unknown 폴백 |
| 기온 | 7개 경계의 직전/정확/직후, 음수, NaN/Infinity, 계절 누락, 아우터 유무 |
| 점수 | 40/40/20 기여도, 기록 없음 50, 별점 변경으로 순위 변화, 유한값/범위 |
| 후보 | 빈 옷장, 한 카테고리뿐, Top 1/2/3, 중복 제거, 동점, 입력 순서 변경, 대상 삭제 |
| 데이터/상태 | UI 필터와 전체 추천 독립, 의류/별점 변경 반영, 이전 비동기 응답 무시 |
| 오프라인 | 추천 관련 네트워크 호출 0회, 기온 없음/수동/stale, 앱 재시작 후 로컬 추천 |
| 회귀 | 기존 날씨 TTL·스냅샷 보호, OOTD 저장/삭제, 로컬 옷장 CRUD |

권장 테스트 파일은 `mobile/test/color_harmony_service_test.dart`, `temperature_suitability_test.dart`, `recommendation_engine_test.dart`, `recommendation_provider_test.dart`, `recommendation_flow_test.dart`다. 구현을 복제한 기대값보다 알려진 예시·경계·불변조건을 검증한다.

성능 문서에 15벌/50벌, 계산/렌더링 기준이 혼재한다. 다음처럼 분리해 측정한다:

1. 엔진 계산: 15벌과 50벌 고정 데이터 각각, 예열 20회 후 200회 측정, median/p95/max 및 후보 수 기록. **50벌 p95 50ms 이하**를 엔진 목표로 삼는다.
2. 화면 지연: 로컬 입력 준비부터 추천 카드 첫 프레임까지 별도 측정한다. DB 읽기와 이미지 표시 포함 여부를 명시한다. WBS의 15벌 화면 50ms 목표도 별도 판정한다.
3. 벤치마크 데이터의 상의/하의/아우터 수, 시드, 기기/OS, Flutter/Dart 버전, debug/profile/release 모드, 명령을 남긴다. 실기기 profile/release 측정을 우선한다.
4. 데스크톱 단위 테스트 시간만으로 모바일 50ms 달성을 선언하지 않는다. 미달하면 수치·원인·개선안, 기기 부재면 미검증으로 기록한다. 0ms/0.01초 문구를 검증된 성과로 쓰지 않는다.

검증 명령(해당 작업 디렉터리에서 실행):

```powershell
# mobile 디렉터리
flutter analyze --no-pub
flutter test --no-pub

# 저장소 루트: 최종 회귀 확인
.\run_tests.ps1
```

벤치마크 실행 명령은 구현한 도구에 맞춰 보고서에 추가한다. 단계별 관련 테스트 후 최종 전체 검증을 수행하며, 환경 실패와 코드 실패를 구별한다.

## 6. 산출물과 완료 조건

- 순수 Dart 엔진·독립 provider·Top 3/페어링 최소 UI와 관련 테스트.
- `docs/WEEK6_REPORT.md`: 변경 파일, 명령/종료 코드/결과, 오프라인 확인, 성능 표, 한계와 미검증 항목.
- README와 필요한 요구사항/설계 문서만 실제 동작에 맞춰 갱신. DB/API 변경이 없다면 명세를 불필요하게 바꾸지 않는다.
- 필수 기능·회귀 검증과 실기기/성능 검증의 완료 여부를 따로 기록한다. 기기 검증이 남으면 '구현 완료, 기기/성능 미검증'으로 보고한다.
- 사용자 DB·사진·기존 변경을 보존한다. 현재 추적되지 않는 `phone_screen.png`도 삭제/덮어쓰지 않는다.
- 각 단계의 완료는 실행 증거로 판단한다. 계획서 작성만으로 구현 완료 표시하지 않는다.

## 7. 단계 0 확정 계약 상세 (아르곤 확정)

### 7.1 변경 및 생성 가능 파일 목록

- **단계 1 (아르곤 담당)**:
  - `docs/WEEK6_DESIGN.md` (계약 확정)
  - `mobile/lib/models/recommendation_result.dart` (로컬 점수 breakdown·기온 출처·부족 정보·하위 호환 JSON 모델)
  - `mobile/lib/services/recommendation/color_harmony_service.dart` (순수 Dart RGB/HSL 변환 및 색상 조화 계산)
  - `mobile/lib/services/recommendation/temperature_suitability.dart` (순수 Dart 8구간 기온 적합도 및 아우터 정책 계산)
  - `mobile/lib/services/recommendation/recommendation_engine.dart` (순수 Dart OOTD 만족도 집계, Top 3 풀착장 추천, 1:1 페어링 추천)
  - `mobile/test/color_harmony_service_test.dart`
  - `mobile/test/temperature_suitability_test.dart`
  - `mobile/test/recommendation_engine_test.dart`
- **단계 2 (플래시 담당)**:
  - `mobile/lib/providers/recommendation_provider.dart` (신규 독립 provider)
  - `mobile/lib/providers/closet_provider.dart`, `mobile/lib/providers/outfit_provider.dart` (필요 시 추천 갱신 훅 연결만 최소 수정, 기존 동작 보존)
  - `mobile/lib/screens/home_screen.dart` (Top 3 카드, 기온 상태/수동 기온 입력, 부족 안내 연결)
  - `mobile/lib/screens/closet_screen.dart` (선택 의류 페어링 바텀시트/화면 진입점 추가)
  - `mobile/test/recommendation_provider_test.dart`
  - `mobile/test/recommendation_flow_test.dart`
- **단계 3 (플래시 담당)**:
  - `mobile/test/recommendation_benchmark_test.dart` (또는 `scripts/` 내 재현 가능한 벤치마크)
  - `docs/WEEK6_REPORT.md`, `README.md`

### 7.2 색상 HSL 임계값·판정 우선순위·점수표

#### 1) 색상 해석 순서 (`resolveColor`)
1. `colorHex`: 공백 제거 후 `^#?[0-9A-Fa-f]{6}$` 정규식을 만족하면 `#RRGGBB`로 파싱한다 (`#FFF`, `#AARRGGBB`, 잘못된 문자는 거부하고 2단계로 폴백).
2. `color`: 공백 제거 및 대소문자 무시 매칭으로 아래 명시적 팔레트에서 조회한다.
   - 12대 기본 팔레트 (`ClothesAddScreen` / `vision_tagger.py` 기준):
     - `Black`(`검정`, `검은색`, `블랙`): `#1E1E1E`
     - `White`(`흰색`, `백색`, `화이트`): `#F5F5F5`
     - `Gray`(`Grey`, `회색`, `그레이`): `#808080`
     - `Navy`(`남색`, `네이비`): `#141E46`
     - `Blue`(`파랑`, `파란색`, `블루`): `#2864C8`
     - `Beige`(`베이지`): `#E1CDAA`
     - `Brown`(`갈색`, `브라운`): `#784628`
     - `Khaki`(`카키`): `#6B7A3C`
     - `Green`(`초록`, `초록색`, `그린`): `#228B22`
     - `Red`(`빨강`, `빨간색`, `레드`): `#C82828`
     - `Pink`(`분홍`, `분홍색`, `핑크`): `#FFB6C1`
     - `Yellow`(`노랑`, `노란색`, `옐로우`): `#FFD700`
   - 보조 별칭:
     - `Charcoal`(`차콜`): `#36454F`
     - `SkyBlue`(`Sky Blue`, `하늘색`, `스카이블루`): `#87CEEB`
     - `Ivory`(`Cream`, `아이보리`, `크림`): `#F5F5DC`
3. 위 둘 모두 실패하거나 null/빈 문자열이면 `isUnknown = true`로 반환한다(절대 `#000000`으로 대체하지 않는다).

#### 2) RGB → HSL 및 무채색(뉴트럴) 판정
- $r, g, b \in [0, 255] \to r', g', b' \in [0, 1]$, $L = (c_{\max} + c_{\min}) / 2 \in [0, 1]$.
- $S = 0$ ($\Delta = 0$일 때) 또는 $\Delta / (1 - |2L - 1|) \in [0, 1]$.
- $H \in [0, 360)$: 표준 6분할 공식으로 계산 후 모듈로 정규화.
- **무채색(Neutral) 판정 조건**: $S < 0.12$ 또는 $L \le 0.12$ (초저명도 흑색 계열) 또는 $L \ge 0.92$ (초고명도 백색 계열).
- 무채색으로 판정된 색상은 $H$ 각도 비교에 사용하지 않는다.
- 유채색 간 색상환 각도 차이: $\Delta H = \min(|h_1 - h_2|, 360 - |h_1 - h_2|) \in [0, 180]$.
- 명도 차이: $\Delta L = |L_1 - L_2| \in [0, 1]$.

#### 3) 두 색상 쌍 `(A, B)` 판정 우선순위 및 점수표 (0~100, 대칭 보장)

| 우선순위 | 분류 (`ColorHarmonyType`) | 판정 조건 | 점수 (0~100) | 대표 테스트 예시 |
|:---:|---|---|:---:|---|
| 1 | `unknown` (`색상 정보 부족`) | `A.isUnknown \|\| B.isUnknown` | **50.0** | `(null, #141E46)` → 50.0 |
| 2a | `neutral` (`뉴트럴 포인트 조화`) | 두 색상 중 정확히 하나만 무채색(`isNeutral`) | **92.0** | `White(#F5F5F5) + Navy(#141E46)` → 92.0 |
| 2b | `neutral` (`뉴트럴 대비 조화`) | 둘 다 무채색이고 $\Delta L \ge 0.25$ | **90.0** | `Black(#1E1E1E) + White(#F5F5F5)` → 90.0 |
| 2c | `neutral` (`뉴트럴 모노크롬 조화`) | 둘 다 무채색이고 $\Delta L < 0.25$ | **84.0** | `Black(#1E1E1E) + Black(#1E1E1E)` → 84.0 |
| 3 | `toneOnTone` (`톤온톤 조화`) | 둘 다 유채색, $\Delta H \le 18^\circ$ 이고 $\Delta L \ge 0.15$ | **95.0** | `Navy(#141E46) + Blue(#2864C8)` ($\Delta H \approx 10.5^\circ, \Delta L \approx 0.29$) → 95.0 |
| 4 | `monochrome` (`모노크롬 조화`) | 둘 다 유채색, $\Delta H \le 18^\circ$ 이고 $\Delta L < 0.15$ | **80.0** | `Navy(#141E46) + Navy(#141E46)` ($\Delta H = 0^\circ, \Delta L = 0$) → 80.0 |
| 5 | `analogous` (`유사색 조화`) | 둘 다 유채색, $18^\circ < \Delta H \le 45^\circ$ | **86.0** | `Beige(#E1CDAA) + Khaki(#6B7A3C)` ($\Delta H \approx 35.6^\circ$) → 86.0 |
| 6a | `complementary` (`보색 조화`) | 둘 다 유채색, $145^\circ \le \Delta H \le 180^\circ$, 적어도 한쪽이 중저채도/명암 안정($S \le 0.65$ 또는 $L \le 0.30$ 또는 $L \ge 0.70$) | **88.0** | `Navy(#141E46) + Beige(#E1CDAA)` ($\Delta H \approx 170.2^\circ$) → 88.0 |
| 6b | `complementary` (`고채도 보색 대비`) | 둘 다 유채색, $145^\circ \le \Delta H \le 180^\circ$, 양쪽 모두 고채도($S > 0.65$ 및 $0.30 < L < 0.70$) | **74.0** | `#FF0000 + #00FF00` ($\Delta H = 120^\circ$는 7b, `#FF0000 + #00FFFF` $\Delta H = 180^\circ$) → 74.0 |
| 7a | `other` (`완화된 이질 조합`) | 둘 다 유채색, $45^\circ < \Delta H < 145^\circ$, 적어도 한쪽이 $S \le 0.45$ | **68.0** | `Beige(#E1CDAA, S=0.49)` 외 저채도 조합 (`#C2B280 + #2864C8`) → 68.0 |
| 7b | `other` (`대비 강한 조합`) | 둘 다 유채색, $45^\circ < \Delta H < 145^\circ$, 양쪽 모두 $S > 0.45$ | **55.0** | `Red(#C82828) + Blue(#2864C8)` ($\Delta H \approx 142.5^\circ$) → 55.0 |

- **다중 의류(착장) 색상 점수**:
  - 2벌 `(top, bottom)`: `pair(top, bottom)` 점수.
  - 3벌 `(top, bottom, outer)`: 서로 다른 3쌍 `(top, bottom)`, `(top, outer)`, `(bottom, outer)` 점수의 산술 평균.
  - 의류 중 하나라도 `isUnknown`이면 부족 정보에 `'색상 정보 부족'`을 포함한다.

### 7.3 8구간 기온 적합도 표 및 아우터 정책

#### 1) 8대 기온 구간 정의 (실제 기온 `t` 기준)
- `B1` ($t \ge 28.0$): `28℃ 이상 (한여름)`
- `B2` ($23.0 \le t < 28.0$): `23℃ ~ 27℃ (초여름/늦봄)`
- `B3` ($20.0 \le t < 23.0$): `20℃ ~ 22℃ (선선한 봄/가을)`
- `B4` ($17.0 \le t < 20.0$): `17℃ ~ 19℃ (가을/봄)`
- `B5` ($12.0 \le t < 17.0$): `12℃ ~ 16℃ (환절기 쌀쌀함)`
- `B6` ($9.0 \le t < 12.0$): `9℃ ~ 11℃ (초겨울/늦가을)`
- `B7` ($5.0 \le t < 9.0$): `5℃ ~ 8℃ (겨울 시작)`
- `B8` ($t < 5.0$): `4℃ 이하 (한겨울 추위)`

#### 2) 계절 토큰별 8구간 기본 점수표 (0~100)

| 계절 토큰 | B1 ($\ge 28$) | B2 ($[23,28)$) | B3 ($[20,23)$) | B4 ($[17,20)$) | B5 ($[12,17)$) | B6 ($[9,12)$) | B7 ($[5,9)$) | B8 ($<5$) |
|---|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| `여름` (`summer`) | 100 | 92 | 60 | 35 | 15 | 8 | 5 | 0 |
| `봄` (`spring`) | 35 | 72 | 96 | 96 | 82 | 55 | 30 | 15 |
| `가을` (`autumn`, `fall`) | 25 | 62 | 92 | 96 | 90 | 72 | 45 | 25 |
| `겨울` (`winter`) | 0 | 5 | 18 | 35 | 62 | 85 | 96 | 100 |
| `사계절` (`all`) | 70 | 78 | 84 | 84 | 80 | 72 | 64 | 55 |
| 미상 (`unknown`) | 50 | 50 | 50 | 50 | 50 | 50 | 50 | 50 |

- 복합 문자열(예: `'봄, 가을'`, `'가을/겨울'`)은 포함된 알려진 토큰들의 해당 구간 점수 중 **최댓값**을 기본 점수로 사용한다(`'사계절'`이 단독이면 `사계절` 행 사용, 특정 계절과 함께 있으면 최댓값).
- 알려진 토큰이 하나도 없으면 미상(`50.0`)으로 처리하고 부족 정보에 `'계절 정보 부족'`을 기록한다.
- **세부 카테고리(`subCategory`) 보정 (0~100 클램프)**:
  - 경량 여름 키워드(`반팔`, `민소매`, `반바지`, `린넨`, `숏팬츠`): B1~B2에서 `+8`, B5~B8에서 `-20`.
  - 간절기/미드레이어 키워드(`맨투맨`, `후드`, `가디건`, `자켓`, `트렌치`, `야상`, `바람막이`): B3~B6에서 `+6`, B1에서 `-15`.
  - 한겨울 보온 키워드(`패딩`, `롱패딩`, `숏패딩`, `두꺼운 코트`, `울 코트`, `기모`, `히트텍`): B7~B8에서 `+8`, B1~B3에서 `-25`.

#### 3) 아우터 포함/제외 정책 및 누락 감점·상한표

| 기온 구간 | Top 3 후보 생성 정책 | 아우터 누락 시 감점 / 상한 (`weatherScore`) | 아우터 과잉 착용 감점 |
|---|---|---|---|
| $t \ge 23.0^\circ\text{C}$ (B1~B2) | 아우터 없는 `(상의 + 하의)` 후보만 생성 | 감점 없음 | 페어링 등에서 아우터 포함 평가 시 `-25` |
| $17.0^\circ\text{C} \le t < 23.0^\circ\text{C}$ (B3~B4) | `(상의 + 하의)` 및 모든 보유 아우터에 대한 `(상의 + 하의 + 아우터)` 후보를 모두 생성·경쟁 | 감점 없음 | 감점 없음 |
| $12.0^\circ\text{C} \le t < 17.0^\circ\text{C}$ (B5) | 아우터 보유 시 `(상의 + 하의 + 아우터)` 생성, 아우터 미보유 시 `(상의 + 하의)` 폴백 생성 + `'아우터 부족'` 기록 | 평균 점수에서 **`-15` 감점 및 상한 `75.0`** | 없음 |
| $9.0^\circ\text{C} \le t < 12.0^\circ\text{C}$ (B6) | 위와 동일 | 평균 점수에서 **`-25` 감점 및 상한 `65.0`** | 없음 |
| $5.0^\circ\text{C} \le t < 9.0^\circ\text{C}$ (B7) | 위와 동일 | 평균 점수에서 **`-35` 감점 및 상한 `50.0`** | 없음 |
| $t < 5.0^\circ\text{C}$ (B8) | 위와 동일 | 평균 점수에서 **`-45` 감점 및 상한 `40.0`** | 없음 |
| 기온 없음 (`temperature == null`) | `(상의 + 하의)` 및 `(상의 + 하의 + 아우터)` 모두 생성 | `weatherScore = 50.0` 고정 (`'기온 미반영'`) | 없음 |

### 7.4 결과 모델 및 엔진 공개 시그니처

#### 1) `mobile/lib/models/recommendation_result.dart`
- `enum TemperatureSource { freshWeather, staleWeather, manualInput, none }`
- `enum RecommendationStatus { ready, insufficientCategories }`
- `enum PairingStatus { ready, targetNotFound, unsupportedCategory, noCandidates }`
- `class ScoreBreakdown`:
  - `final double weatherScore;` (0~100)
  - `final double colorScore;` (0~100)
  - `final double userScore;` (0~100)
  - `double get weatherContribution => 0.4 * weatherScore;` (0~40)
  - `double get colorContribution => 0.4 * colorScore;` (0~40)
  - `double get userContribution => 0.2 * userScore;` (0~20)
  - `double get rawTotalScore => weatherContribution + colorContribution + userContribution;` (0~100)
  - `int get matchScore => rawTotalScore.round().clamp(0, 100);`
- `class RecommendedOutfit`:
  - 기존 필드 유지: `title`, `matchScore`, `colorHarmony`, `temperatureAdvice`, `top`, `bottom`, `outer`, `shoes`
  - 신규 필드: `rawTotalScore`, `breakdown` (`ScoreBreakdown`), `reasons` (`List<String>`), `missingInfo` (`List<String>`), `temperatureSource` (`TemperatureSource`), `sortedClothesIds` (`List<int>`)
- `class TodayRecommendationResult`:
  - `final RecommendationStatus status;`
  - `final List<RecommendedOutfit> outfits;` (최대 3개)
  - `final List<String> missingCategories;`
  - `final List<String> warnings;`
  - `final String message;`
  - `final TemperatureSource temperatureSource;`
  - `final double? referenceTemperature;`
  - `final int candidateCount;`
- `class RecommendedPairItem`:
  - 기존 필드 유지: `item`, `harmonyType`, `score`, `reason`
  - 신규 필드: `rawTotalScore`, `breakdown` (`ScoreBreakdown`), `missingInfo` (`List<String>`)
- `class PairRecommendationResult`:
  - `final PairingStatus status;`
  - `final ClothesItem? targetItem;`
  - `final List<RecommendedPairItem> pairs;` (최대 8개)
  - `final String message;`
  - `final TemperatureSource temperatureSource;`
  - `final double? referenceTemperature;`

#### 2) 서비스 시그니처
- `ColorHarmonyService`:
  - `ResolvedColor resolveItemColor(ClothesItem item)`
  - `ColorHarmonyEvaluation evaluatePair(ClothesItem a, ClothesItem b)`
  - `OutfitColorEvaluation evaluateOutfit(List<ClothesItem> items)`
- `TemperatureSuitabilityService`:
  - `TemperatureBracket classifyBracket(double temperature)`
  - `ItemTemperatureEvaluation evaluateItem(ClothesItem item, double temperature)`
  - `OutfitTemperatureEvaluation evaluateOutfit(List<ClothesItem> items, {double? temperature, TemperatureSource source = TemperatureSource.freshWeather, bool enforceOuterPolicy = true})`
- `RecommendationEngine`:
  - `Map<int, double> computeItemPreferenceScores({required List<ClothesItem> closetItems, required List<Outfit> outfits})`
  - `TodayRecommendationResult recommendToday({required List<ClothesItem> closetItems, List<Outfit> outfits = const [], double? temperature, TemperatureSource temperatureSource = TemperatureSource.freshWeather, int limit = 3})`
  - `PairRecommendationResult recommendPairs({required int targetClothesId, required List<ClothesItem> closetItems, List<Outfit> outfits = const [], double? temperature, TemperatureSource temperatureSource = TemperatureSource.freshWeather, int limit = 8})`


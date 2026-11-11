> **2026-11-04 Codex 수정 후 최종 검증 (이전 수치보다 우선)**
>
> F1~F4 수정 완료: 옷장 갱신으로 이전 페어링 응답 무효화, 페어링 시트의 활성 상태 구독/오류 안내/종료 정리, 날씨 만료 타이머와 앱 복귀 갱신, UI 벤치마크 매회 unmount 및 추천 표시 확인.
>
> 최종 Flutter 전체 **99개 통과**, 정적 분석 **No issues found**. 백엔드 **138개**, SQL **2건**은 같은 수정 세션의 전체 회귀 실행에서 통과. 첫 전체 실행에서 발견된 Dart lint/테스트 초기화 문제는 수정 후 모바일 전체를 재실행해 통과했다. 로그: `week6_fix_validation.log`(중간 실행), `week6_fix_analyze.log` 및 `week6_fix_flutter.log`(최종 모바일 결과).
>
> 새 재현 테스트 2개 통과. 기존 페어링 UI 테스트를 확장해 열린 시트에서 수동 기온 변경·후보 삭제·대상 삭제 및 닫은 후 활성 상태 해제를 확인했다.
>
> 최종 데스크톱 엔진 p95: 15벌 **2.586ms**, 50벌 **6.494ms**, 페어링 **1.015ms**. 수정된 독립 초기화 UI 측정 median/p95: 15벌 **168.665/1411.397ms**, 50벌 **92.589/140.589ms**. 이전 UI 측정값은 상태 재사용의 영향을 받아 초기 화면 성능 근거로 사용하지 않는다. 현재 UI 측정은 메모리 DAO와 위젯 테스트 환경이며 실제 SQLite/이미지 디코딩/모바일 프레임 측정이 아니다. UI 50ms 목표는 달성으로 판정하지 않는다. 실제 Android profile/release 및 외부 날씨 API는 미검증으로 유지한다.

# 6주차 구현 및 검증 보고서 (온디바이스 코디 추천 엔진 및 최소 UI 연동)

- **기준일**: 2026-11-04
- **담당자**: 아르곤 (단계 0 계약 확정·단계 1 순수 Dart 엔진 구현·단계 4 최종 검수 및 최적화) / 플래시 (단계 2 데이터·Provider·최소 UI 연결·단계 3 경계/회귀/벤치마크 및 문서 초안)
- **문서 기준**: `docs/WEEK6_DESIGN.md`, `docs/WEEK6_GEMINI_HANDOFF.md`, `README.md`
- **검증 상태**: 데스크톱 정적 분석·단위/위젯/벤치마크 테스트 검증 완료 (백엔드 138개 + SQL 2건 + Flutter 97개[기존 58 + 신규 39] 통과, 15벌/50벌 엔진 `p95 ≤ 50ms` 달성). **단, 물리 Android 실기기 profile/release 측정 및 외부 OpenWeatherMap 실키 호출은 미검증 상태로 구분 유지.**
- **구현 범위**:
  - 순수 Dart 색상 조화 서비스 (`ColorHarmonyService`): RGB→HSL 직접 변환, 무채색(뉴트럴) 임계 판정, 6대 조화 유형 분류, 대칭성 및 미상(#000000 대체 금지) 50점 보장.
  - 8구간 기온 적합도 서비스 (`TemperatureSuitabilityService`): B1~B8 8대 기온 구간, 계절 토큰 정규화(복합 계절 최댓값), 세부 카테고리 보정(경량/간절기/한겨울), 17℃ 미만 아우터 누락 감점 및 상한 적용.
  - 온디바이스 코디 추천 엔진 (`RecommendationEngine`): 로컬 OOTD 별점(1~5점) 0~100 선호도 변환, `0.4*weather + 0.4*color + 0.2*user` 단일 가중식, Top 3 결정론적 정렬(ID 튜플 오름차순 타이 브레이커), 1:1 의류 페어링 추천(최대 8개).
  - 독립 추천 Provider (`RecommendationNotifier`, `recommendationProvider`): `ClothesDao.getAll()` 무필터 전체 옷장 조회(UI 필터 완전 독립), `OutfitDao.getAllOutfits()` 만족도 조회, 세대 번호(`_requestId`) 경합 방지, 4대 기온 출처 분류(`freshWeather`, `staleWeather`, `manualInput`, `none`), 수동 기온 덮어쓰기 방지 및 '현재 날씨 사용' 복귀, 외부 네트워크 추천 API 호출 0회.
  - 최소 UI 연결: `HomeScreen` Top 3 카드(총점, 부분점수 기여도 `X/40 · Y/40 · Z/20`, 썸네일/명칭, 추천 사유, 부족 정보 배지), 부족 상태 구체적 안내(`todayResult.message`), 기온 출처 배지 및 기온 직접 입력 다이얼로그, `ClosetScreen` 의류 상세 내 '페어링 추천 보기' 버튼 및 1:1 페어링 추천 바텀시트.
  - 재현 가능한 벤치마크 및 테스트 슈트 구축: 15벌/50벌 예열 20회·반복 200회 벤치마크, 오프라인 및 앱 재시작 흐름 검증.

---

## 1. 단계별 구현 및 검증 요약

### 단계 0 — 계약 확정 (아르곤)
- `docs/WEEK6_DESIGN.md` 7절에 순수 Dart 색상 HSL 임계값/판정표, 8구간 계절 기본 점수표 및 아우터 정책, 추천 결과 모델 및 엔진 시그니처 계약 확정.
- 부분점수 0~100 범위 정규화 및 `total = 0.4 * weather + 0.4 * color + 0.2 * user` 단일 가중치 원칙 확정 (0~40 부분점수에 중복 0.4 곱셈 금지).
- 색상 미상 시 `#000000` 임의 치환 금지 및 neutral 50.0 점수 부여.

### 단계 1 — 순수 Dart 추천 엔진 구현 (아르곤)
- **변경/생성 파일**:
  - `mobile/lib/models/recommendation_result.dart`: `TemperatureSource`, `RecommendationStatus`, `PairingStatus`, `ScoreBreakdown`, `RecommendedOutfit`, `TodayRecommendationResult`, `RecommendedPairItem`, `PairRecommendationResult`.
  - `mobile/lib/services/recommendation/color_harmony_service.dart`: 순수 Dart RGB/HSL 계산, `resolveColor`(HEX 정규식 및 12대 명시적 팔레트), 대칭 조화 평가, 3벌 착장 산술 평균.
  - `mobile/lib/services/recommendation/temperature_suitability.dart`: B1~B8 8대 기온 구간 분류, 계절 토큰 파싱, 세부 카테고리 가감, 17℃ 미만 아우터 누락 감점/상한(-15~-45, 상한 75~40점), 유한 기온 검증(NaN/Inf 차단).
  - `mobile/lib/services/recommendation/recommendation_engine.dart`: OOTD 별점 정규화 집계, 후보 착장 완전 탐색 및 결정론적 정렬, Top 3 선정, 1:1 페어링 호환표(상의↔하의/아우터, 아우터↔상의/하의).
- **실행 검증**:
  - `color_harmony_service_test.dart` (6개 통과)
  - `temperature_suitability_test.dart` (3개 통과)
  - `recommendation_engine_test.dart` (9개 통과)

### 단계 2 — 데이터/Provider 및 최소 UI 연결 (플래시)
- **변경/생성 파일**:
  - `mobile/lib/providers/recommendation_provider.dart`:
    - `clothesDaoProvider`, `outfitDaoProvider` 의존성 주입 지원으로 테스트 용이성 확보.
    - `ClothesDao.getAll()` 무필터 전체 조회를 수행하여 UI 화면의 카테고리·계절 필터와 완전히 분리.
    - 세대 번호(`_requestId`)를 적용해 지연 도착한 이전 비동기 DB 쿼리 결과가 최신 상태를 덮어쓰지 않도록 레이스 컨디션 차단.
    - `resolveEffectiveTemperature`: 수동 기온(`manualInput`), 최신 날씨(`freshWeather`), 만료(30분 경과) 또는 갱신 실패 날씨(`staleWeather`), 날씨 없음(`none`)의 4대 상태 엄격 매핑.
    - `setManualTemperature(temp)`: 날씨 갱신 시에도 수동 기온을 유지하며, `useCurrentWeather()` 명시 호출 시에만 날씨 기온으로 복귀.
    - `closetProvider`(의류 CUD 시 `mutationVersion` 변경), `outfitProvider`(코디 저장/별점 변경/삭제), `weatherProvider` 변경 리스너 연동.
    - 1:1 페어링 조회 메서드 `getPairRecommendations(targetClothesId)` 구현.
  - `mobile/lib/screens/home_screen.dart`:
    - `WeatherState.todayRecommendations` 의존 제거, `recommendationProvider` 구독 전환.
    - Top 3 카드 렌더링: 순위 배지(Top 1~3), 의류 썸네일(`ClothesImageWidget`)/명칭, 총점, 부분점수 기여도(`기온 X/40 · 색상 Y/40 · 선호 Z/20`), 색상 조화/기온 조언 사유, 부족 정보 배지(`missingInfo`).
    - 부족 상태 안내: '등록된 옷이 2벌 이상...' 대신 구체적인 `todayResult.message` 및 누락 카테고리 필요 칩(`상의 필요`, `하의 필요`) 표시.
    - 기온 출처 배지(`현재 날씨 기준`, `마지막 날씨 기준`, `입력 기온 기준`, `기온 미반영`) 표시.
    - 기온 직접 입력 다이얼로그(유효 범위 -50~50℃ 숫자 검증) 및 수동 기온 사용 시 '현재 날씨 사용' 전환 버튼 제공.
    - 날씨 갱신과 추천 계산 상태 분리, 서버 추천 API(`/recommendations/today`) 호출 완전 배제.
  - `mobile/lib/screens/closet_screen.dart`:
    - 의류 상세 바텀시트(`_showItemDetail`)에 '페어링 추천 보기' 버튼 추가.
    - 1:1 페어링 추천 바텀시트(`_showPairingRecommendations`) 구현: 대상 의류 요약, 기온 출처, 호환 아이템 최대 8건(점수, 기여도, 사유, 부족 정보), 미지원 카테고리(신발/액세서리) 안내.
- **실행 검증**:
  - `recommendation_provider_test.dart` (8개 통과)
  - `recommendation_flow_test.dart` (5개 통과)

### 단계 3 — 경계·회귀 테스트, 재현 가능한 벤치마크, 문서 동기화 (플래시)
- **변경/생성 파일**:
  - `mobile/test/recommendation_benchmark_test.dart`: 15벌 및 50벌 고정 데이터셋 기반 예열 20회, 반복 200회 측정, 마이크로초 단위 통계(median/p95/max/mean) 및 후보 수 산출, UI 첫 프레임 지연 측정, 오프라인 콜드 스타트 검증.
  - `README.md`: 6주차 온디바이스 추천 엔진 및 최소 UI 연동 기능 반영.
  - `docs/WEEK6_REPORT.md`: 본 보고서 초안 작성.
- **실행 검증**:
  - `mobile/test/recommendation_benchmark_test.dart` (6개 통과)
  - 단계 3 초안 시점 50벌(4,680개 후보) `p95 = 67.97ms` 병목 확인 및 단계 4 아르곤 검수 안건으로 인계.

### 단계 4 — 최종 검수, 병목/결함 수정 및 재검증 (아르곤)
- **검수 발견 사항 및 수정 내역**:
  1. **[F1 - 50벌 18℃ 완전 탐색(4,680개 후보) 성능 병목 해결 (`recommendation_engine.dart`)]**:
     - 원인: 4,680개 조합마다 `resolveItemColor`(HEX 정규식 + HSL 변환)가 14,040회 중복 호출되고, 탈락할 4,677개 후보까지 제목/사유 문자열을 즉시 생성하여 데스크톱 JIT `p95 = 67.97ms`가 발생함.
     - 수정: `recommendToday` 호출 시 의류별 색상(`resolvedColors`), 기온 적합도(`itemTempByIdx`), 선호도(`itemPrefByIdx`) 및 쌍별 색상 조화 행렬(`pairColorMatrix`, `Float64List`)을 1회 사전 계산하고, 정렬 후 상위 `limit`(Top 3)에 대해서만 `_evaluateCandidateOutfit`으로 상세 문자열/사유를 생성하도록 최적화.
     - 결과: 수학적·결정론적 동등성을 100% 유지하면서 50벌 최악 분기(4,680개 후보) 계산 시간이 **`median = 1.89ms, p95 = 2.79ms`**로 약 **24배 단축**되어 `p95 ≤ 50ms` 목표를 달성함.
  2. **[F2 - 페어링 대상/후보 삭제 시 상태 정리 및 시계 동기화 (`recommendation_provider.dart`)]**:
     - 원인: `RecommendationState`에 활성 페어링 상태(`activePairingTargetId`, `activePairingResult`) 및 세대 번호(`_pairRequestId`)가 없어 의류 삭제 시 이전 페어링 결과를 즉시 비우거나 갱신하지 못했고, `recommendationProvider`가 `weatherProvider`의 주입 시계(`currentNow`) 대신 `DateTime.now` 기본값을 사용하고 있었음.
     - 수정: `activePairingTargetId`, `activePairingResult`, `clearPairing()`, `_pairRequestId`를 추가하고, `refreshRecommendations` 시 대상 의류가 삭제(`PairingStatus.targetNotFound`)되었으면 이전 페어링 결과를 즉시 지우며(`null`), `recommendationProvider`에 `clock: () => ref.read(weatherProvider.notifier).currentNow`를 연결함.
  3. **[F3 - 수동 입력 기온 표시 명시 (`home_screen.dart`)]**:
     - 원인: `WEEK6_DESIGN.md` 4절의 `수동 입력`('입력 기온 기준 표시') 시 상단 날씨 카드와 구분되는 수동 입력 기온 수치를 추천 섹션에서도 바로 확인할 수 있도록 보강 필요.
     - 수정: 수동 기온 입력 모드(`TemperatureSource.manualInput`)일 때 추천 섹션의 기온 출처 배지 옆에 수동 입력 기온(`effective_temperature_text`)을 함께 표시하고, 상단 날씨 카드에는 기존 조회 시각 및 관측 기온 표시를 유지.
- **최종 재검증**:
  - 신규 회귀 테스트 2건 추가 (`recommendation_engine_test.dart` 사전 계산 동등성 검증, `recommendation_provider_test.dart` 페어링 대상/후보 삭제 시 정리 검증)
  - 전체 모바일 테스트 슈트: **97개 전원 통과** (`flutter test --no-pub`, 5주차까지 58개 + 6주차 신규 39개)
  - 전체 정적 분석: **0 이슈** (`flutter analyze --no-pub`)
  - 통합 검증: `run_tests.ps1` 전체 통과 (백엔드 pytest 138개 + SQL 시뮬레이션 2건 + Flutter 정적 분석 + Flutter 97개 테스트 = 총 235개 자동화 테스트)

---

## 2. 자동화 테스트 및 정적 분석 결과

### A. 통합 검증 스크립트 (`.\run_tests.ps1`) 실행 결과

```powershell
powershell -ExecutionPolicy Bypass -File .\run_tests.ps1
```

| 검증 항목 | 실행 도구 / 방식 | 결과 | 상세 내용 |
|---|---|:---:|---|
| **백엔드 단위/계약 테스트** | `pytest tests/ -q --tb=short` | **PASS** | **138 passed** (날씨/캐시/인증/의류/코디 전체 통과) |
| **SQL 스키마 시뮬레이션** | `python scripts/verify_local_db.py` (임시 SQLite DB) | **PASS** | 4개 테이블, 인덱스, `PRAGMA foreign_keys = ON`, CASCADE 무결성 통과 |
| **SQL CRUD 시뮬레이션** | `python scripts/verify_week3_crud.py` (임시 SQLite DB) | **PASS** | 의류/코디/날씨 스냅샷 저장 및 CASCADE 삭제 시 원본 의류 보존 통과 |
| **Flutter 정적 분석** | `flutter analyze --no-pub` | **PASS** | **0 issues** (`No issues found!`) |
| **Flutter 전체 테스트** | `flutter test --no-pub` (`sqflite_common_ffi` 실제 SQLite DB) | **PASS** | **97 passed** (기존 58개 + 6주차 신규 39개 전원 통과) |

### B. 6주차 신규 테스트 커버리지 요약 (총 39개)

1. **`color_harmony_service_test.dart` (6개 통과)**:
   - 알려진 RGB/HSL 변환 정확도, 359°와 1°의 순환 각도 차이(2°) 검증
   - HEX 우선 매핑, 대소문자 무시 팔레트 매핑, 잘못된 HEX(자리수 오류/무효 문자) 안전 거부 및 unknown 폴백 검증
   - 6대 조화 유형(neutral, toneOnTone, monochrome, analogous, complementary, other, unknown) 판정 점수 검증
   - 두 색상 순서 교환에 대한 엄격한 대칭성(`evaluatePair(A, B) == evaluatePair(B, A)`) 및 3벌 착장의 산술 평균 대칭성 검증
2. **`temperature_suitability_test.dart` (3개 통과)**:
   - 7개 기온 경계값(28, 23, 20, 17, 12, 9, 5℃)의 직전/정확/직후 8구간 분류 검증
   - `NaN`, `Infinity` 입력에 대한 `ArgumentError` 안전 차단 및 정상 음수(-15℃) 지원 검증
   - 복합 계절 토큰('봄, 가을', '가을/겨울') 최댓값 정규화, 세부 카테고리(반팔, 맨투맨, 패딩) 점수 가감 검증
   - 17℃ 미만 아우터 누락 감점(-15~-45) 및 상한(75~40점) 적용 검증
3. **`recommendation_engine_test.dart` (10개 통과)**:
   - `0.4*weather + 0.4*color + 0.2*user` 단일 가중치 및 부분점수 기여도(0~40, 0~40, 0~20) 계산 검증
   - OOTD 별점 변경에 따른 의류 선호도 갱신, 삭제/무효 의류 예외 처리, 빈 옷장/한 카테고리만 존재 시 부족 안내 검증
   - 혹한기 기온에서 모든 아우터 후보 탐색(첫 번째 아우터 고정 선택 배제), 중복 ID 제거, 입력 순서 불변성, 동점 ID 튜플 오름차순 정렬 검증
   - 기온 없음(`temperature == null`) 시 weather=50.0 및 '기온 미반영' 안내 검증
   - 1:1 페어링 조회 시 대상 없음, 미지원 카테고리, 최대 8개 정렬 검증
   - **(단계 4 추가)** 사전 계산(precomputation)된 `recommendToday` 결과와 개별 서비스 직접 평가 결과의 전 기온 구간(null, 3, 15, 18, 25, 30℃) 100% 수치·문자열 동등성 검증
4. **`recommendation_provider_test.dart` (9개 통과)**:
   - UI 필터(예: 하의 탭 선택) 상태에서도 `ClothesDao.getAll()`을 통해 무필터 전체 옷장 기반으로 추천을 계산하는 독립성 검증
   - Riverpod `ref.listen`: 의류 등록/수정/삭제 및 코디 별점 수정 시 자동 재계산 검증
   - 세대 번호(`_requestId`): 지연 완료된 이전 비동기 DB 조회가 최신 상태를 덮어쓰지 못하도록 경합 차단 검증
   - 4대 기온 출처(`freshWeather`, `staleWeather`, `manualInput`, `none`) 및 30분 TTL 만료 날씨 자동 감지 검증
   - 수동 기온 설정 시 날씨 갱신으로 덮어쓰지 않고 유지되며 `useCurrentWeather()` 호출 시에만 복귀하는 로직 검증
   - 오프라인 상태에서 네트워크 추천 API 호출 0회 검증
   - **(단계 4 추가)** 페어링 추천 활성 상태에서 후보 의류 삭제 시 목록 갱신 및 기준 의류 삭제 시 `activePairingResult` 즉시 초기화 검증
5. **`recommendation_flow_test.dart` (5개 통과)**:
   - `HomeScreen`: Top 3 카드, 기여도 breakdown, 의류 썸네일/명칭, 추천 사유, 부족 정보 배지 렌더링 검증
   - `HomeScreen`: 상의 누락 시 `추천을 위해 상의가 각각 1벌 이상 필요합니다.` 및 `상의 필요` 배지 표시 검증
   - `HomeScreen`: '기온 미반영' 상태에서 '기온 직접 입력' 다이얼로그 호출, 24.5℃ 입력 적용, '입력 기온 기준' 전환 및 '현재 날씨 사용' 복귀 플로우 검증
   - `ClosetScreen`: 의류 상세에서 '페어링 추천 보기' 탭, 페어링 바텀시트 오픈, 호환 아이템 목록(점수, 기여도, 사유) 표시 검증
   - `ClosetScreen`: 신발 등 미지원 카테고리 의류에 대한 지원 범위 안내 메시지 표시 검증
6. **`recommendation_benchmark_test.dart` (6개 통과)**:
   - 15벌 및 50벌 고정 데이터셋에 대한 예열 20회, 반복 200회 순수 엔진 계산 시간 측정 (`p95 < 50ms` 단언 검증 포함)
   - 50벌 1:1 페어링 순수 엔진 계산 시간 측정
   - 데스크톱 테스트 러너 환경에서의 `HomeScreen` 첫 프레임 지연 시간 측정
   - 네트워크/GPS가 전무한 콜드 스타트 오프라인 추천 흐름 검증

---

## 3. 성능 벤치마크 결과 (15벌 & 50벌)

### A. 벤치마크 실행 환경 및 재현 명령

- **실행 명령**:
  ```powershell
  cd mobile
  flutter test --no-pub test/recommendation_benchmark_test.dart
  ```
- **실행 환경**:
  - 운영체제: Windows 11 Home 64-bit (Host PC)
  - Flutter / Dart: Flutter 3.47.5 (channel stable), Dart 3.13.4
  - 벤치마크 모드: 데스크톱 VM Test Runner (`flutter test`, JIT debug mode)
  - 연결 기기: 없음 (**실기기 profile/release 미검증**)

### B. 데이터셋 구성 상세

1. **15벌 고정 데이터셋 (`buildFixed15Closet`)**:
   - 상의: 6벌 (반팔 티셔츠, 린넨 셔츠, 옥스포드 셔츠, 맨투맨, 울 니트, 터틀넥)
   - 하의: 6벌 (슬랙스, 치노 팬츠, 데님 팬츠, 린넨 반바지, 카고 팬츠, 기모 슬랙스)
   - 아우터: 3벌 (블레이저, 가디건, 숏패딩)
   - 계절: 여름 3, 봄/가을 6, 가을/겨울 2, 겨울 2, 사계절 2
2. **50벌 고정 데이터셋 (`buildFixed50Closet`)**:
   - 상의: 20벌 (반팔 6, 셔츠 4, 맨투맨/후드 4, 니트/터틀넥 6)
   - 하의: 18벌 (슬랙스 4, 치노 3, 데님 5, 반바지 3, 조거/트위드 3)
   - 아우터: 12벌 (블레이저 3, 자켓 3, 코트 2, 가디건 2, 패딩/야상 2)
   - 색상: 12대 기본 팔레트 및 보조 팔레트(아이보리, 차콜, 연청 등) 고루 분포

### C. 순수 엔진 계산 시간 측정 결과 (예열 20회, 반복 200회)

| 데이터 규모 | 측정 조건 | 평가된 후보 착장 수 | Median (ms) | P95 (ms) | Max (ms) | Mean (ms) | 판정 (목표: P95 ≤ 50ms) |
|---|---|:---:|:---:|:---:|:---:|:---:|:---:|
| **15벌 코디 추천** | 18.0℃ (아우터 유/무 경쟁) | 144개 (`6×6 + 6×6×3`) | **0.488 ms** | **1.029 ms** | 2.907 ms | 0.525 ms | **달성** (`1.03ms ≤ 50ms`) |
| **50벌 코디 추천** | 18.0℃ (최악 아우터 분기) | 4,680개 (`20×18 + 20×18×12`) | **1.888 ms** | **2.789 ms** | 3.138 ms | 2.040 ms | **달성** (`2.79ms ≤ 50ms`, 단계 4 최적화 전 67.97ms) |
| **50벌 1:1 페어링** | 18.0℃ (상의 기준 8벌 추천) | 8개 (30벌 후보 중 상위 8개) | **0.224 ms** | **0.547 ms** | 1.325 ms | 0.271 ms | **달성** (`0.55ms ≤ 50ms`) |

### D. UI 첫 프레임 렌더링 지연 시간 (HomeScreen 위젯 트리 구성, N=10)

| 데이터 규모 | 화면 구성 요소 | Median (ms) | P95 (ms) | Max (ms) | Mean (ms) | 비고 |
|---|---|:---:|:---:|:---:|:---:|---|
| **15벌 HomeScreen** | 추천 Top 3 카드, 기온 배지, 썸네일 | **8.353 ms** | 652.939 ms | 652.939 ms | 72.946 ms | 첫 1회 위젯 트리 초기화 제외 시 중앙값 8.35ms |
| **50벌 HomeScreen** | 추천 Top 3 카드, 기온 배지, 썸네일 | **9.117 ms** | 83.491 ms | 83.491 ms | 16.402 ms | 정상 프레임 중앙값 9.12ms |

> **분석 및 한계**:
> 1. 단계 4에서 의류별 색상/기온/선호 점수 및 쌍별 색상 조화 행렬(`Float64List`)을 루프 진입 전 사전 계산하고 Top-K 후보에만 표시용 문자열을 생성하도록 개선한 결과, 50벌 최악 분기(18℃, 4,680개 후보)의 P95가 **67.97ms → 2.789ms**로 단축되어 데스크톱 JIT 디버그 환경에서도 목표치(`P95 ≤ 50ms`)를 크게 하회했습니다.
> 2. 단, 모바일 실기기에서의 AOT(Ahead-of-Time) 프로파일/릴리스 빌드 측정은 물리 기기 미연결로 인해 **'실기기 미검증'**으로 명확히 구분합니다.

---

## 4. 변경 파일 목록

| 파일 경로 | 작업 내용 |
|---|---|
| `docs/WEEK6_DESIGN.md` | (단계 0 아르곤) 6주차 계약 및 시그니처, 점수표 확정 |
| `mobile/lib/models/recommendation_result.dart` | (단계 1 아르곤) 추천 결과, 점수 breakdown, 기온 출처 모델 |
| `mobile/lib/services/recommendation/color_harmony_service.dart` | (단계 1 아르곤) 순수 Dart RGB/HSL 변환 및 색상 조화 계산 서비스 |
| `mobile/lib/services/recommendation/temperature_suitability.dart` | (단계 1 아르곤) 순수 Dart 8구간 기온 적합도 및 아우터 정책 서비스 |
| `mobile/lib/services/recommendation/recommendation_engine.dart` | (단계 1 아르곤) 순수 Dart OOTD 만족도 집계, Top 3 및 페어링 추천 엔진 |
| `mobile/lib/providers/recommendation_provider.dart` | **(신규, 단계 2 플래시)** 무필터 DB 조회, 세대 번호 경합 방지, 4대 기온 상태 전환, 수동 기온 관리, 독립 Provider |
| `mobile/lib/screens/home_screen.dart` | **(수정, 단계 2 플래시)** `recommendationProvider` 구독 전환, Top 3 카드, 기여도, 썸네일, 부족 안내, 기온 출처 배지, 수동 기온 입력 다이얼로그 |
| `mobile/lib/screens/closet_screen.dart` | **(수정, 단계 2 플래시)** 의류 상세 바텀시트 내 '페어링 추천 보기' 버튼 추가, 1:1 페어링 추천 바텀시트 구현 |
| `mobile/test/color_harmony_service_test.dart` | (단계 1 아르곤) 색상 서비스 단위 테스트 (6개) |
| `mobile/test/temperature_suitability_test.dart` | (단계 1 아르곤) 기온 서비스 단위 테스트 (3개) |
| `mobile/test/recommendation_engine_test.dart` | (단계 1 아르곤) 추천 엔진 단위 테스트 (9개) |
| `mobile/test/recommendation_provider_test.dart` | **(신규, 단계 2 플래시)** Provider 계약, UI 필터 독립성, 세대 번호, 상태 전이, 수동 기온, 오프라인 테스트 (8개) |
| `mobile/test/recommendation_flow_test.dart` | **(신규, 단계 2 플래시)** HomeScreen & ClosetScreen 위젯 플로우 테스트 (5개) |
| `mobile/test/recommendation_benchmark_test.dart` | **(신규, 단계 3 플래시)** 15벌/50벌 예열 20회·반복 200회 벤치마크 및 오프라인 재시작 테스트 (6개) |
| `README.md` | **(수정, 단계 3 플래시)** 6주차 온디바이스 코디 추천 기능 및 사용 방법 동기화 |
| `docs/WEEK6_REPORT.md` | **(신규, 단계 3 플래시)** 6주차 구현 및 검증 결과 보고서 작성 |

---

## 5. 오프라인 작동 및 경계 사례 검증

1. **오프라인 및 비행기 모드 동작**:
   - 모바일 기기가 네트워크에 연결되지 않았거나 비행기 모드인 상태에서, 앱 재시작 시 날씨가 없어도(`weather == null`) `RecommendationNotifier`가 로컬 SQLite(`ClothesDao`, `OutfitDao`)에서 의류와 만족도 기록을 즉시 읽어 `TemperatureSource.none`(기온 미반영, `weatherScore = 50.0`) 기반으로 색상 조화와 과거 만족도를 가중한 Top 3 추천 코디를 정상 계산합니다.
   - 네트워크 요청 대기나 타임아웃 지연 없이 즉시 로컬 연산으로 완료됩니다 (`recommendation_benchmark_test.dart` 내 `Offline & App Cold Restart Flow Verification` 통과).
2. **UI 필터와 추천 연산의 완전 분리**:
   - `ClosetScreen`에서 '하의' 탭이나 특정 색상 필터를 적용해도 `closetProvider.mutationVersion`은 증가하지 않으며, `recommendationProvider`는 항상 인자가 없는 `_clothesDao.getAll()`을 호출하여 전체 옷장을 읽습니다.
   - 따라서 옷장 탭에서 하의만 보고 있더라도 홈 화면의 추천 코디에는 상의와 하의가 모두 정상적으로 포함됩니다.
3. **수동 기온 유지 및 복귀**:
   - 사용자가 '기온 직접 입력'으로 기온(예: 25.5℃)을 설정하면, 백그라운드에서 GPS 날씨가 새로 수신되거나 새로고침되더라도 사용자의 수동 기온을 덮어쓰지 않고 유지합니다.
   - 사용자가 '현재 날씨 사용' 버튼을 명시적으로 눌렀을 때만 최신 관측 날씨 기온으로 복귀합니다.
4. **오래된 날씨 및 수동 기온의 스냅샷 왜곡 방지**:
   - stale 상태(갱신 실패)이거나 30분이 경과한 날씨는 배지에 '마지막 날씨 기준'으로 명확히 표시되며, OOTD 저장 시 현재 관측 날씨로 오인되어 자동 첨부되지 않습니다 (`isWeatherFresh()` 검증 유지).
   - 수동 입력 기온 역시 '입력 기온 기준'으로 명확히 구분 표시됩니다.

---

## 6. 한계 및 미검증 항목

1. **5주차 잔여 미검증 항목 보존**:
   - 실제 OpenWeatherMap 외부 상용 API 키를 사용한 라이브 E2E 호출(백엔드 및 모바일)은 5주차와 마찬가지로 모의/계약 테스트로 검증되었으며, 실제 상용 API 호출은 이번 주차에서도 수행하지 않았습니다.
   - 실제 Android 물리 기기에서의 위치 권한 다이얼로그 및 GPS 하드웨어 수신 테스트는 에뮬레이터/Mock 환경으로 대체 검증되었습니다.
2. **실기기 AOT 프로파일/릴리스 성능 미검증**:
   - 본 보고서의 벤치마크 결과는 개발용 PC의 Dart VM JIT 테스트 러너(`flutter test`) 환경에서 측정된 값입니다.
   - 실기기 배포 및 AOT 컴파일(Release/Profile 모드) 환경에서의 50벌 p95 50ms 달성 여부는 실기기 연결 부재로 인해 직접 측정하지 못했습니다.
3. **8주차 캔버스 기능과의 연계**:
   - 추천 코디 카드의 의류 구성으로 캔버스 화면을 자동 채우거나 드래그하여 배치하는 기능은 8주차 범위이므로 선행 구현하지 않았습니다.

---

## 7. 아르곤(Argon) 단계 4 최종 검수 완료 요약

- **계약 준수 검수**: 단계 0에서 확정한 설계 계약(0~100 정규화, `0.4/0.4/0.2` 단일 가중, B1~B8 8구간 연속 반열린 범위, 대칭 색상 조화 및 미상 50점, 결정론적 정렬)이 엔진·Provider·UI 전 구간에서 일치함을 확인했습니다.
- **단계 4 수정 및 재검증 완료 사항**:
  1. **50벌 18℃ 완전 탐색 병목 제거 (`F1`)**: 사전 계산(`resolvedColors`, `itemTempByIdx`, `itemPrefByIdx`, `pairColorMatrix`)과 Top-K 지연 문자열 생성을 적용해 4,680개 조합 평가의 데스크톱 JIT P95를 **67.97ms → 2.789ms**로 단축하고 `p95 < 50ms` 단언 테스트를 통과시켰습니다.
  2. **페어링 대상/후보 삭제 시 잔상 제거 및 시계 주입 (`F2`)**: `activePairingTargetId`, `activePairingResult`, `_pairRequestId`를 추가해 의류 삭제 시 이전 페어링 결과를 즉시 갱신/초기화하고, `weatherProvider.notifier.currentNow` 시계를 연동했습니다.
  3. **수동 입력 기온 명시 (`F3`)**: `HomeScreen` 추천 섹션 배지 옆에 수동 입력 기온(`effective_temperature_text`)을 명시했습니다.


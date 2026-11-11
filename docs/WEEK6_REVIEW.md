> **수정 후 상태 (2026-11-04): F1~F4 수정 완료. 재현 테스트 포함 Flutter 99개 및 정적 분석 통과. 상세 결과는 WEEK6_REPORT.md 상단 참조. 아래 내용은 수정 전 검수 기록이다.**

# 6주차 독립 검수 결과

- 검수일: 2026-11-04
- 판정: 기존 테스트는 통과하지만 상태 갱신 결함이 남아 있어 수정 후 재검증 필요.
- 이번 검수에서는 제품 코드를 변경하지 않고 이 문서와 재현 테스트만 추가했다.

## 실행 확인

- 루트 `run_tests.ps1`: 백엔드 138개 통과, SQL 검증 2건 통과, Flutter 정적 분석 통과, 기존 Flutter 테스트 97개 통과.
- 첫 샌드박스 실행은 Python 실행 권한 오류가 발생했다. 권한 승인 후 전체 검증을 재실행하여 위 결과를 확인했다.
- 전체 실행에서 기존 테스트 파일이 수집된 뒤 추가한 `mobile/test/week6_review_reproduction_test.dart`를 별도로 실행했으며 **2개 모두 실패**했다. 따라서 새 재현 테스트까지 포함한 현재 상태는 전체 통과가 아니다.
- 실제 Android profile/release 및 실제 외부 날씨 API는 이번 검수에서도 수행하지 않았다.

재현 명령(mobile 디렉터리):

```powershell
& 'flutter' test --no-pub test/week6_review_reproduction_test.dart
```

## F1 — [P2] 최신 옷장 갱신 이후 이전 페어링 응답이 삭제된 의류를 복구함

- 위치: `mobile/lib/providers/recommendation_provider.dart:236`, `:254`, `:124`.
- 재현: 대상 의류가 포함된 페어링 조회 A를 지연 → 대상을 삭제한 최신 옷장으로 refresh B 완료 → A 완료.
- 실제 결과: B에서는 대상이 사라졌는데 A가 `activePairingResult`와 대상 ID를 다시 채운다. 재현 테스트 첫 번째 항목에서 null 예상에 `PairRecommendationResult`가 반환됐다.
- 원인: 페어링 요청끼리는 `_pairRequestId`로 비교하지만 옷장/기온 갱신의 `_requestId`와 독립적이다. refresh가 실행돼도 진행 중인 페어링을 무효화하지 않는다.
- 수정 요구: 공통 데이터 버전 또는 요청 무효화로 최신 옷장/기온 이후 오래된 페어링 결과가 반영되지 않게 한다. 반환된 오래된 결과를 UI가 표시하는 경로도 함께 차단한다.

## F2 — [P2] 페어링 바텀시트가 활성 추천 상태를 구독하지 않음

- 위치: `mobile/lib/screens/closet_screen.dart:168`, `:180`.
- 코드 확인: `final result = await ...getPairRecommendations(...)` 값을 캡처한 일반 builder로 시트를 만든다. `activePairingResult`를 구독하는 Consumer/ref.watch가 없고, 종료 시 `clearPairing()` 호출도 없다.
- 영향: 시트를 연 뒤 날씨 응답 도착 등으로 provider가 결과를 갱신해도 화면에는 처음 받은 기온 출처·점수·후보가 남는다. provider의 삭제 처리만으로 화면 잔상이 해결됐다는 기존 보고는 충분하지 않다.
- 수정 요구: 시트에서 활성 페어링 상태를 구독하고 대상 삭제/로딩/오류 상태를 처리한다. 닫을 때 활성 상태를 정리한다. 조회 예외도 사용자에게 안내한다.
- 검증 요구: 시트가 열린 상태에서 날씨 도착·후보 변경·대상 삭제를 발생시켜 화면이 실제로 갱신되는 위젯 테스트를 추가한다. 기존 provider 테스트만으로 대체하지 않는다.

## F3 — [P2] 시간 경과만으로 날씨가 만료되면 추천 출처가 최신 상태에 머무름

- 위치: `mobile/lib/providers/recommendation_provider.dart:304`, `mobile/lib/screens/home_screen.dart:170`.
- 재현: 최신 날씨로 추천 생성 → 주입 시계를 31분 진행 → 데이터 변경 없이 프레임 진행.
- 실제 결과: `todayResult.temperatureSource`가 여전히 `freshWeather`다. 재현 테스트 두 번째 항목에서 `staleWeather` 예상에 `freshWeather`가 반환됐다.
- 원인: TTL은 재계산할 때만 판정하며 만료 타이머/앱 복귀 갱신이 없다. 홈도 저장된 `todayResult.temperatureSource`를 현재 시각에 따른 판정보다 우선한다.
- 수정 요구: 만료 시점 및 앱 복귀에서 출처 상태를 갱신하거나, UI가 현재 시각으로 출처를 재검증하도록 한다. 수동 입력 모드는 유지하고 기존 날씨 스냅샷 보호를 보존한다. 타이머를 추가한다면 dispose 시 해제한다.

## F4 — [P2] UI 첫 프레임 벤치마크가 반복 초기화를 보장하지 않음

- 위치: `mobile/test/recommendation_benchmark_test.dart:382`, `:422`.
- 동일한 위치·타입의 `ProviderScope`/`MaterialApp`을 unmount 또는 새 key 없이 반복 pump한다. 첫 실행 이후에는 상태가 유지된 위젯 갱신이 될 수 있어 10회의 독립적인 초기 추천 렌더링으로 해석할 수 없다.
- DAO도 메모리 대역이며 실제 SQLite/이미지 로딩 완료나 추천 카드 준비 상태를 측정 종료 조건으로 검증하지 않는다.
- 수정 요구: 매 회 독립 scope를 생성하거나 명시적으로 unmount하고, 데이터 준비부터 카드 표시까지 측정 경계와 종료 조건을 정한다. cold/warm 결과를 구분한다. 실제 모바일 첫 프레임 성능은 별도 profile/release 검증으로 남긴다.
- 엔진 자체 벤치마크의 통과와 이 UI 측정의 유효성은 별개다.

## Gemini에 전달할 수정 지시문

```text
docs/WEEK6_REVIEW.md의 F1~F4를 수정해줘.
현재 사용자 변경과 기존 구현을 보존하고, 새로 추가된
mobile/test/week6_review_reproduction_test.dart의 실패를 먼저 재현해줘.
테스트 기대값을 낮추거나 skip하지 말고 상태 경합/시간 만료를 해결해줘.
페어링 시트는 활성 상태를 실제 구독하고 열린 상태의 갱신 위젯 테스트를 추가해줘.
UI 벤치마크는 독립적인 초기 상태와 카드 표시 완료를 보장하도록 고쳐줘.
수정 후 관련 테스트 및 전체 run_tests.ps1을 실행하고 WEEK6_REPORT.md를
실제 검증 결과로 갱신해줘. Android 실기기 미검증은 그대로 구분해줘.
```


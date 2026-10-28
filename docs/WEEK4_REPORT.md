# 4주차 구현 및 코드 리뷰(F1~F6) 보완 결과 보고서

- 기준일: 2026-10-14
- 범위: 실제 `rembg` U-Net 배경 제거, K-Means 대표 색상 추출, BBox 종횡비 참고 카테고리 제안, 모바일 분석/취소/재시도/수동등록 상태 머신, SQLite v1→v2 `color_hex` 마이그레이션, 코드 리뷰 지적 사항(F1~F6) 재현 테스트 및 완벽 수정, 전체 회귀 테스트(`run_tests.ps1`) 검증
- 문서 기준: `docs/WEEK4_DESIGN.md`, `docs/WEEK4_REVIEW.md`

---

## 1. 개요 및 설계/리뷰 원칙 준수 여부

| 설계 요구 및 리뷰 항목 | 준수 여부 | 실제 구현 및 보증 방식 |
|---|:---:|---|
| 1. rembg 실패 시 가짜 RGBA 반환 금지 | **준수** | `rembg.remove` 예외 또는 실패 시 `AIException(500, "BACKGROUND_REMOVAL_FAILED")`를 발생시키며, 원본을 투명 PNG로 위장 반환하지 않음 |
| 2. 세션 재사용 및 모델 준비 상태 구분 | **준수** | 앱 기동 시 라이프스팬 이벤트에서 `u2net` 세션을 웜업하고 단일 슬롯(`InferenceSlotManager`)으로 재사용. `/health` 엔드포인트에서 `rembg_available`과 `ai_ready`를 분리 응답 |
| 3. 카테고리/계절 추측 과대포장 금지 | **준수** | 전경 BBox 종횡비(H/W: 0.8~1.4 상의, >1.6 하의) 기반으로 단순 힌트만 제공하며 `confidence: 0.0`으로 명시. 색상으로 계절을 추측하지 않고 클라이언트에서 사용자 검토 유도 |
| 4. 입력 제한 및 오류 계약 통일, 서버 무상태성 | **준수** | `/api/v1/ai/remove-background`와 `/api/v1/ai/tag-attributes` 모두 공통 `ImagePipeline` 적용 (15MB 크기, 20M 화소, 1080px 다운스케일, EXIF 정규화). 서버 디스크에 사용자 사진 영구 저장 없음 |
| 5. DB v1→v2 nullable `color_hex` 마이그레이션 | **준수** | 기존 DB/사진 초기화 없이 `ALTER TABLE clothes ADD COLUMN color_hex TEXT;` 실행. v1 레코드 읽기/쓰기 하위 호환 보존 |
| 6. 세대별 draft와 CancelToken 경합 방지 | **준수** | 모바일 `_currentDraftGeneration` 카운터와 Dio `CancelToken`을 연동하여, 사진 재선택/취소/재시도 시 이전 비동기 응답 폐기 및 임시 파일 누수 차단 |
| 7. F1: PNG 디코딩/응답 크기 상한 검증 | **준수** | 12MiB 본문 제한 및 8바이트 매직 헤더, IHDR 크기(<=1080px), IDAT/IEND 청크 구조 및 후행 데이터 엄격 검증 (`validatePngStructure`) |
| 8. F2: 전체 CPU 파이프라인 worker 처리 & 조기 503 | **준수** | 디코딩/리사이즈/rembg/K-Means/인코딩 전 과정을 worker 스레드 내 슬롯에서 실행. 슬롯 점유 시 이미지 헤더 파싱 전 즉시 `503 AI_BUSY` 거절 |
| 9. F3: 픽셀 디코딩 전 화소/차원 상한 검증 | **준수** | `Image.open` 후 `Image.load()` 전 단계에서 포맷, 애니메이션/다중프레임 거부, 10,000px 차원 및 20M 화소 상한 검사 |
| 10. F4: 카테고리 명시적 사용자 확인 필수 | **준수** | AI 참고용 카테고리는 자동 확정되지 않으며, 사용자가 "제안 확인" 버튼을 탭하거나 드롭다운을 직접 선택해야만 등록 버튼 활성화 |
| 11. F5: 파일 핸들 finally 해제 및 동기식 파일 저장 | **준수** | `RandomAccessFile`에 `try-finally`로 `raf.closeSync()` 보장. `FakeAsync` 데드락 방지를 위해 샌드박스 저장은 동기식 I/O 사용 |
| 12. F6: 등록 화면 상태 머신 위젯 테스트 | **준수** | 성공, 실패, 취소, 재시도, dirty 필드 보존, v1/v2 초기화 등 8개 시나리오를 `clothes_add_screen_test.dart`에서 실제 구동 통과 |
| 13. 기존 작업 변경 보존 | **준수** | 기존 10개 파일의 사용자 작업 diff를 보존하고 무관한 파일 일괄 포맷팅 방지 |

---

## 2. 실행 환경

- **OS**: Windows 11 Pro 64-bit (10.0.26100)
- **Python**: Python 3.10.21 (`backend/.venv/Scripts/python.exe`)
- **주요 파이썬 라이브러리**:
  - `rembg`: 2.0.69
  - `onnxruntime`: 1.23.2
  - `Pillow`: 10.4.0
  - `numpy`: 1.26.4
  - `fastapi`: 0.115.12
  - `uvicorn`: 0.34.0
- **AI 모델**: `u2net` (ONNX 모델 파일: `~/.u2net/u2net.onnx`, 약 176MB)
- **Flutter / Dart SDK**:
  - Flutter: 3.47.5 (Channel master)
  - Dart: 3.13.4
- **모바일 런타임/에뮬레이터**:
  - Android SDK: 34.0.0
  - Emulator: Android Emulator 35.x (`Pixel_4_API_30`)
  - Target: Android 11.0 (Google APIs x86, API 레벨 30)

---

## 3. 검증 결과 상세 (분리 보고)

### A. 백엔드 테스트 (총 33개 통과)

- **`backend/tests/test_ai_contract.py` (13개 통과)**:
  - 15MB 초과 페이로드 `413 Payload Too Large` 검증
  - 비지원 형식(BMP, GIF, HEIC) `415 Unsupported Media Type` 검증
  - 2천만 화소(20M px) 초과 이미지 `422 Unprocessable Entity` 검증
  - 빈 페이로드 및 손상 바이트 `400 Bad Request` 검증
  - 투명 픽셀 비율 99.5% 초과 (전경 부재) `422` 검증
  - 전경 크기 32px 미만 극소 전경 `422` 검증
  - 단일 슬롯 락(`InferenceSlotManager`) 경합 시 `503 Service Unavailable` 검증
  - `/health` 모델 준비 상태 분리 플래그 검증
- **`backend/tests/test_vision_analysis.py` (10개 통과)**:
  - K-Means 색상 추출: 투명 배경(Alpha < 10) 마스킹 검증
  - 단색(Monochrome) 레드 의류 대상 `Red` (`#C82828`) 매핑
  - 70/30 배색 이미지 대상 최빈 색상 추출 검증
  - 표준 12색 팔레트 유클리드 거리 매핑 정확도
  - BBox 종횡비 계산: 투명 여백 크기와 무관한 실제 전경 비율 불변성
  - 실제 `rembg.remove` 호출 및 투명 PNG 반환 구조 확인
- **`backend/tests/test_reproduction_f2_f3.py` (4개 통과)**:
  - F3 재현: `Image.load()` 전 단계 20M 화소 및 10,000px 초과 이미지 사전 차단 (`422`)
  - F3 재현: 다중 프레임/애니메이션 이미지 사전 차단 (`422`)
  - F2 재현: 전체 CPU 파이프라인 worker 스레드 실행 검증
  - F2 재현: 슬롯 획득 불가 시 이미지 파싱 전 즉시 `503 AI_BUSY` 반환
- **`backend/tests/test_ai_endpoints.py` (6개 통과)**:
  - 엔드포인트 기본 라우팅 및 헬스체크 검증

### B. SQLite DB 마이그레이션 및 CRUD 시뮬레이션 (2개 스크립트 통과)

- **`scripts/verify_local_db.py`**: 임시 SQLite DB에서 v1 스키마 생성 → v2 `ALTER TABLE clothes ADD COLUMN color_hex TEXT;` 마이그레이션 → v1 데이터 보존 및 v2 컬럼 읽기/쓰기 검증 (통과)
- **`scripts/verify_week3_crud.py`**: 임시 SQLite DB 및 샌드박스 디렉토리에서 Clothes CRUD 및 파일 연계 삭제 시뮬레이션 (통과)

### C. 모바일 정적 분석 및 테스트 (Flutter analyze 0 issues, 39개 테스트 통과)

- **정적 분석**: `flutter analyze` 경고/오류 0건 (`No issues found!`)
- **`mobile/test/clothes_add_screen_test.dart` (8개 통과 - F6 검증)**:
  1. 의류 등록 화면 초기 안내 문구 및 개인정보 고지(서버 영구보관 안 함) 표시
  2. 기존 의류 수정 시 v2 `color_hex` 필드 초기화 및 하위 호환
  3. 분석 진행 상태 인디케이터, 상태 안내, 분석 취소 버튼 노출
  4. 분석 성공 후 `ready` 전이 및 카테고리 확인 전 등록 버튼 비활성화 (F4 검증)
  5. 분석 실패 시 원본 이미지를 유지하며 수동 등록 모드(`manual`)로 폴백
  6. 분석 중 '분석 취소' 탭 시 Dio `CancelToken` 중단 및 수동 모드 전환
  7. '다시 분석' 탭 시 재분석 트리거
  8. 비동기 분석 완료 전 사용자가 수동 수정한 dirty 필드 보존
- **`mobile/test/reproduction_f1_f4_f5_test.dart` (4개 통과 - F1, F4, F5 검증)**:
  - F1: PNG 청크 누락, IHDR 1080px 초과, 후행 손상 바이트 엄격 차단
  - F1: 12MiB 초과 응답 페이로드 제한 차단
  - F4: AI 카테고리 제안 시 미확인 상태에서 저장 불가 검증
  - F5: 원자적 파일 쓰기 시 임시 파일 정리 및 예외 안전성 검증
- **`mobile/test/ai_analysis_result_test.dart` (6개 통과)**:
  - Base64 디코딩 및 8바이트 PNG 헤더 검증, 유효하지 않은 HEX 코드 필터링
- **`mobile/test/closet_screen_test.dart` (23개 통과)** & **기타 통합 테스트**:
  - 오프라인 옷장 목록 조회, 상세 수정 폼, 삭제 확인 다이얼로그 및 필터 연계 동작

### D. 전체 통합 회귀 실행 결과 (`run_tests.ps1`)

```powershell
[Backend tests] -> PASS: Backend tests (33 passed in 31.9s)
[SQL schema simulation (temporary DB)] -> PASS: SQL schema simulation
[SQL CRUD simulation (temporary DB)] -> PASS: SQL CRUD simulation
[Flutter static analysis] -> PASS: Flutter static analysis (No issues found)
[Flutter tests] -> PASS: Flutter tests (39 passed)
All checks passed.
```

### E. 실측 백엔드 벤치마크 (서버 단독 추론 성능)

`scripts/benchmark_week4.py`를 사용하여 12종의 합성 의류(단색, 스트라이프, 체크 등)에 대해 로컬 CPU 3회 반복 측정(총 36회 추론)을 수행한 결과입니다.

```
================================================================================
WEEK 4 BENCHMARK SUMMARY (12 samples x 3 runs = 36 total inferences)
================================================================================
Target Response Time: <= 3000.0 ms (서버 추론 목표)
Total Inferences    : 36
Successful Runs     : 36
Failed Runs         : 0

[Latency Statistics]
  Initialization Time : 1284.1 ms (Model session warmup)
  Min Latency         : 499.0 ms
  p50 (Median) Latency: 530.1 ms
  p95 Latency         : 585.7 ms
  p99 Latency         : 641.4 ms
  Max Latency         : 646.7 ms
  Mean Latency        : 537.6 ms
  Target Compliance   : PASS (p95 585.7 ms <= 3000.0 ms)

[Quality Statistics]
  Background Removal Success Rate : 12/12 (100.0%)
  Color Prediction Agreement      : 12/12 (100.0%)
  BBox Foreground Detection Rate  : 12/12 (100.0%)
================================================================================
```

> [!IMPORTANT]
> **성능 및 품질 수치 해석 유의 사항**:
> 1. 위 벤치마크는 **백엔드 서버 로컬 프로세스 내의 합성 이미지 추론 지연 시간**을 측정한 결과입니다.
> 2. 실제 모바일 기기에서의 **E2E 3초 달성(모바일 카메라 촬영 → 고해상도 압축/업로드 → 네트워크 RTT → 서버 처리 → 다운로드 → Base64 파싱 및 UI 렌더링)을 보증하는 수치로 사용될 수 없습니다.**
> 3. 합성 이미지에서의 100% 색상 일치 및 BBox 검출은 알고리즘의 무결성 검증용이며, **실제 의류 사진의 주름, 조명 왜곡, 복잡한 배경에 대한 품질 검증 결과로 대체할 수 없습니다.**

---

## 4. 미검증 항목 및 환경 제약

본 검증은 정직하고 엄밀한 엔지니어링 기준에 따라 수행되었으며, 환경적 한계로 실행하지 못한 항목은 통과로 표기하지 않습니다.

| 미검증 항목 | 현재 상태 및 사유 | 향후 검증 계획 |
|---|---|---|
| **모바일 실제 E2E 3초 왕복 지연 시간** | 백엔드 추론은 p95 585.7ms로 측정되었으나, 실제 모바일 기기 네트워크 상태 및 기기 성능을 포함한 전체 E2E 왕복 시간은 미검증. | 실기기 및 스테이징 서버 연동 환경에서 실측 타이머 계측 필요 |
| **물리 Android 기기 실기기 검증** | 작업 환경에 USB로 연결된 실물 안드로이드 하드웨어가 없어, 제조사별 커스텀 카메라(Samsung OneUI 등) 및 갤러리 권한 팝업 실기기 동작은 미검증. (Android Emulator `Pixel_4_API_30` APK 설치 및 실행 스모크로 대체 확인). | 물리 단말기 확보 시 카메라 촬영 및 실사진 픽업 E2E 확인 |
| **실제 의류 실사진 배경제거/색상 품질** | 합성 벤치마크 패턴 외에, 다양한 질감/패턴/조명의 실제 옷 사진 수백 장에 대한 정량적 mIoU 및 색상 정확도는 미검증. | 실제 의류 데이터셋 구축 후 모델 정량 평가 수행 필요 |
| **iOS 플랫폼 빌드 및 시뮬레이터** | 호스트 머신이 Windows 환경으로 macOS Xcode 툴체인이 부재하여 iOS 빌드 및 동작은 미검증. | Mac 환경 가용 시 Pod 설치 및 iOS 샌드박스 파일 접근 검증 |

---

## 5. 수정 및 추가 파일 요약

1. **백엔드 (`backend/`)**:
   - `backend/app/services/image_pipeline.py`: 디코딩 전 20M 화소/10,000px 검사(F3), 애니메이션 차단, 전체 파이프라인 worker 함수 분리(F2)
   - `backend/app/api/v1/endpoints/ai.py`: 이미지 파싱 전 슬롯 체크(F2), 조기 `503 AI_BUSY` 반환, worker 내 파이프라인 실행
   - `backend/tests/test_reproduction_f2_f3.py`: F2/F3 버그 재현 및 수정 검증 테스트
2. **모바일 (`mobile/`)**:
   - `mobile/lib/models/ai_analysis_result.dart`: 8바이트 매직헤더 및 청크 구조/후행 데이터 검증 `validatePngStructure` 구현 (F1)
   - `mobile/lib/core/network/api_service.dart`: 12MiB 응답 크기 상한 제한 (F1)
   - `mobile/lib/core/storage/local_file_manager.dart`: `RandomAccessFile` finally 해제(F5), 동기식 파일 저장 및 삭제 처리
   - `mobile/lib/screens/clothes_add_screen.dart`: 카테고리 명시적 확인(`_categoryConfirmed`)(F4), 미사용 필드 정리, 동기식 파일 존재 확인
   - `mobile/test/clothes_add_screen_test.dart`: 8개 위젯 상태 머신 테스트 (F6)
   - `mobile/test/reproduction_f1_f4_f5_test.dart`: F1, F4, F5 재현 및 단위 검증 테스트
3. **문서 및 보고서 (`docs/`)**:
   - `docs/WEEK4_REPORT.md`: 본 보고서 정정 (F1~F6 반영, 벤치마크 성격 명확화, 실제 테스트 수 갱신)


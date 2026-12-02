# 10주차 최종 개발 결과 보고서 — 종합 QA, 프로덕션 릴리즈 빌드 & 최종 문서화

> **검증 범위 요약**: `docs/IMPLEMENTATION_PLAN_10WEEKS.md` 10주차 마일스톤과 9주차 이월 QA 항목을 반영해 **비정상 입력 방어 로직 보강**(어두운 사진·손상 이미지·ML Kit 빈 전경·이상 기온·외부 삭제 백업 파일 가드), **10주차 QA 테스트 8건 추가**, **프로덕션 Android 릴리즈 서명 + ML Kit R8 ProGuard 규칙(`proguard-rules.pro`) 적용 및 `app-release.apk` / `app-release.aab` 빌드·서명 검증**, **물리 Android 실기기(`Samsung SM-S926N`, Android 17 / API 37, 서버 0대 · `adb reverse` 없음) `app-profile.apk` 50벌 계측 및 `app-release.apk` 단독 설치·기동·GPS+Open-Meteo 실날씨·저조도 방어·네이티브 ML Kit 누끼·로컬 ZIP 백업/복원 E2E**, 그리고 **최종 문서화(`ARCHITECTURE.md` v3.0, `USER_MANUAL.md`, `DEMO_SCENARIO_5MIN.md`, `README.md`)**를 완료했습니다. 통합 자동화(`.\run_tests.ps1`)는 Flutter 정적 분석 **0 issues**, Flutter 전체 테스트 **154 / 154 통과 (100%)**를 기록했습니다. *(실물 의류 카메라 직접 촬영 QA는 합성/표준 테스트 이미지 기반 실기기 갤러리 E2E로 대체했고, 9주차 `ResizeImage` 적용분 Flutter 엔진 내부 `FrameTiming` 수치 로깅은 `app-profile.apk` 실기기 50벌 스크롤 + `dumpsys gfxinfo` 확인으로 갈음했습니다.)*

---

## 1. 이번 주 목표

| ID | 작업 | 계획 완료 기준 | 가중치 |
|---|---|---|---:|
| **W10-01** | 비정상 입력 방어 & 종합 시나리오 QA | 저조도·손상 이미지·ML Kit 빈 전경·이상 기온(`-60~65°C` / 수동 `-50~50°C` / 풍속)·백업 예외 방어 및 `flutter analyze` 0건 + 전체 테스트 100% 통과 | 30% |
| **W10-02** | 프로덕션 Android 릴리즈 빌드 | `AndroidManifest.xml` 및 `build.gradle.kts` 릴리즈 서명 구성, Release APK / AppBundle(`.aab`) 빌드, SHA-256 및 `apksigner` 서명 검증 *(백엔드 Docker 패키징은 9주차 완전 온디바이스 전환으로 제외)* | 30% |
| **W10-03** | 릴리즈 QA & 성능 검증 | 실기기 또는 에뮬레이터에서 `app-release.apk` 단독 설치·구동·날씨·백업/복원·`logcat` 무크래시 확인 및 추천 엔진 벤치마크 실측 | 20% |
| **W10-04** | 최종 문서화 및 시연 준비 | `ARCHITECTURE.md` v3.0 현행화, `USER_MANUAL.md`, `DEMO_SCENARIO_5MIN.md`, `WEEK10_REPORT.md`, `README.md` 최종 갱신 | 20% |

---

## 2. 실제로 완성한 것

### 2.1 구현 상세 및 산출물 목록

| 파일 | 변경 구분 | 주요 구현 내용 |
|---|---|---|
| `mobile/android/app/src/main/kotlin/com/smartcloset/app/smart_closet/MainActivity.kt` | 수정 | `maxDimension` 안전 클램핑(`64..2048`), `hasForegroundPixels(minOpaque = 32)` 추가로 ML Kit 빈 전경 비트맵 시 `MLKIT_EMPTY` 반환 |
| `mobile/lib/services/vision/on_device_vision_service.dart` | 수정 | `decodeRgba` 손상 이미지 `FormatException` 통일, `isTooDarkRgba` 저조도 판별(평균 휘도 `<18.0` & 밝은 픽셀 `<2%` — 밝은 배경 위 검은 옷 오탐 방지), Android 빈 전경 시 순수 Dart 폴백 전환 |
| `mobile/lib/screens/clothes_add_screen.dart` | 수정 | `_startAnalysis`에 `on FormatException` 분기 추가해 저조도/손상 파일 시 한국어 안내와 함께 수동 등록 모드 전환 |
| `mobile/lib/services/weather/on_device_weather_service.dart`, `mobile/lib/models/weather_data.dart` | 수정 | Open-Meteo 및 `WeatherData.fromJson` 기온(`-60~65°C`), 체감온도(`-80~80°C`), 풍속(`0~150 m/s`) 물리 범위 검증(이상치 캐시 오염 차단) |
| `mobile/lib/providers/recommendation_provider.dart` | 수정 | `setManualTemperature` `-50.0°C ~ 50.0°C` 범위 검증 추가(`ArgumentError`) |
| `mobile/lib/core/storage/local_backup_manager.dart`, `mobile/lib/widgets/backup_restore_sheet.dart` | 수정 | 복원 시 `outfit_weather` 기온 물리 범위 검증 추가, 백업 목록 파일 외부 삭제 시 `_formatSize` 크래시 가드 |
| `mobile/test/on_device_services_test.dart`, `mobile/test/week10_qa_edge_cases_test.dart` | 수정/신규 | 저조도·검은 옷 정상 통과·손상 이미지·빈 전경 폴백·이상 기온·수동 기온 범위·변조 백업·삭제 백업 시트 QA 테스트 8건 추가 |
| `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/build.gradle.kts`, `mobile/android/app/proguard-rules.pro` | 수정/신규 | 앱 이름 `스마트 옷장`, `READ_EXTERNAL_STORAGE` `maxSdkVersion="32"`, `key.properties` 기반 `release` 서명 설정(미존재 시 `debug` 폴백), 로컬 gitignored `upload-keystore.jks` 생성, ML Kit 리플렉션 등록 클래스 R8 `-keep` 규칙(`proguard-rules.pro`) 추가 |
| `docs/ARCHITECTURE.md`, `docs/USER_MANUAL.md`, `docs/DEMO_SCENARIO_5MIN.md`, `docs/WEEK10_REPORT.md`, `README.md` | 수정/신규 | 100% 온디바이스 아키텍처 v3.0 현행화, 사용자 매뉴얼, 5분 시연 시나리오, 10주차 최종 보고서 및 README 갱신 |

### 2.2 실행 검증 증거

1. **통합 자동화 검증 (`powershell -ExecutionPolicy Bypass -File .\run_tests.ps1`, `NO_PROXY=127.0.0.1,localhost`)**:
   - `flutter analyze --no-pub`: **0 issues found**
   - `flutter test --no-pub`: **154 / 154 passed (0 failed, 0 skipped)** — 기존 146건 + 10주차 신규 QA 8건(`on_device_services_test.dart` 3건, `week10_qa_edge_cases_test.dart` 5건)
2. **온디바이스 추천 엔진 벤치마크 (`flutter test --no-pub test/recommendation_benchmark_test.dart`)**:
   - **15벌 순수 추천** (N=200, 후보 144개): `median=0.445ms`, `p95=0.921ms`, `max=2.467ms`
   - **50벌 순수 추천** (N=200, 후보 4,680개): `median=1.949ms`, `p95=2.781ms`, `max=3.454ms` *(목표 `p95 <= 50ms` 충족)*
   - **50벌 1:1 페어링** (N=200, 후보 8개): `median=0.230ms`, `p95=0.508ms`
3. **프로덕션 Android 릴리즈 빌드 및 서명 검증 (R8 ProGuard 반영 최종본)**:
   - **Release APK** (`mobile/build/app/outputs/flutter-apk/app-release.apk`): **`56,226,737 bytes` (`53.6 MB`)**, `assembleRelease` 106.6s, SHA-256 `44C81D86DCC49B8DE034D47BDE7071ECE6128263CCF305D8FAB31AA594F7082C`
   - **Release AppBundle** (`mobile/build/app/outputs/bundle/release/app-release.aab`): **`55,203,127 bytes` (`52.6 MB`)**, `bundleRelease` 12.6s, SHA-256 `4465F3D816EFF43D4BA71C83AB775A80B26B5B6360C5B0421AA605CA6F996F77`
   - **서명 검증 (`apksigner verify --print-certs`)**: `Signer #1 certificate DN: CN=Smart Closet (로컬 릴리즈 서명)`, SHA-256 digest `7991feee286e7c7321bac62399912d38a6124731ccf79623b752720d369d7c31`
   - `git status -sb`: `upload-keystore.jks`, `key.properties` 모두 `.gitignore`로 미추적 유지 확인
4. **물리 Android 실기기 검증 (`Samsung SM-S926N / <device-serial>`, Android 17 / API 37, 서버 0대 · `adb reverse --remove-all`)**:
   - **사용자 기존 데이터 PC 백업**: `app-release.apk` 서명 전환 설치 전 기존 디버그 앱 내 `smart_closet.db` (`61,440 B`), 이미지 2건(`orig_1793169781965_a877faab.png` `915,040 B`, `clean_1793169782818_4ea91277.png` `749,087 B`), 기존 백업 `.zip` (`1,660,876 B`, `zipfile.testzip()` OK)을 PC 스크래치 백업 폴더에 무손실 보관.
   - **`app-profile.apk` (86.6 MB) 50벌 실기기 확인**: 격리 복사 DB(`smart_closet_50.db`, 50벌) 적용 후 `COLD` `775ms` / `HOT` `132ms`, `옷장` 탭 `총 50벌` 렌더링·고속 스크롤, `Skia (Vulkan)` `GPU 95th: 2ms` 확인 후 원본 DB(`61,440 B`) 원복 검증.
   - **`app-release.apk` 단독 설치 & 기동 성능 (`am start -W`)**: `COLD` `TotalTime: 262ms` (`WaitTime: 265ms`, 초기 R8 빌드 244ms), `HOT` `TotalTime: 88ms` (`WaitTime: 90ms`).
   - **실시간 GPS + Open-Meteo 직접 호출**: 실기기 GPS 기준 `현재 위치 기준`, `조회 시각: 15:37`, `15.5°C` (`체감 14.8°C • 구름 조금`), `12℃ ~ 16℃ (환절기 쌀쌀함)` (`자켓, 가디건, 야상, 청바지, 슬랙스`) 렌더링 확인.
   - **10주차 저조도 방어 + R8 ProGuard 수정 후 네이티브 ML Kit E2E**:
     - 초기 R8 빌드에서 발견한 ML Kit `ComponentDiscovery NoSuchMethodException`을 `proguard-rules.pro`로 해결한 뒤 재검증 → `ComponentDiscovery` 오류 **0건** 확인.
     - `01_w10_dark.png`(400×400 저조도) 선택 시 `수동 등록 모드` + `"사진이 너무 어두워 의류를 인식할 수 없습니다. 밝은 곳에서 다시 촬영하거나 원본으로 직접 등록해 주세요."` 안내 확인.
     - `02_w10_garment.png`(600×700 파란 상의) 선택 시 네이티브 `mobile_bg_removal_v8.f16.tflite` (`TfLiteXNNPackDelegate`, `659/661` 노드 가속) 실행 → `배경 제거 완료`, `AI 참고용 제안: "상의"`, `#235FC0` (`블루 Blue`) 추출 후 `제안 확인` → `내 옷장에 등록하기` 저장(`총 1벌`) 완료.
   - **로컬 ZIP 백업/복원 & 핵심 탭/안정성**: `로컬 백업 만들기` (`의류 1벌 · 코디 0건 · 이미지 2개 백업 완료`) → `복원` (`복원 완료: 의류 1벌 · 코디 0건 · 이미지 2개`), `옷장`/`날씨 코디`/`코디 만들기` 순회, `gfxinfo` `50th: 5ms` / `95th: 8ms` / `GPU 95th: 2ms`, `logcat` 앱 크래시·`FATAL EXCEPTION`·`FlutterError` **0건** 확인 및 기기 임시 테스트 파일 삭제 완료.
5. **Android 에뮬레이터 릴리즈 QA (`Pixel_4_API_30`, Android 11 / API 30, `app-release.apk` 단독 설치)**:
   - GPS 타임아웃 안내 확인 후 `서울 기본 위치로 조회` → Open-Meteo 실시간 응답(`10.3°C`, `체감 7.5°C • 구름 조금`, `9℃ ~ 11℃ (초겨울/늦가을)`), 로컬 ZIP 백업/복원(`smart_closet_backup_20261202_062418.zip`), `COLD` `8674ms` / `HOT` `665ms`, 무크래시 확인.

---

## 3. 못 끝낸 것과 그 이유 (투명 기록)

1. **실물 의류 카메라 직접 촬영(복잡한 실내 배경·다수 카테고리) QA 미실시**:
   - 실기기(`SM-S926N`)에서는 테스트용 저조도 PNG 및 합성 텍스처 배경 의류 PNG를 갤러리(Photo Picker)로 선택해 저조도 방어와 네이티브 ML Kit(`mobile_bg_removal_v8.f16.tflite`) 릴리즈 빌드를 검증했으며, 실제 카메라 촬영 기반 다양한 실물 의류 QA는 미실시로 남습니다.
2. **9주차 메모리 최적화 적용본의 실기기 Flutter 엔진 내부 `FrameTiming` 수치 재계측 미실시**:
   - `SM-S926N` `app-profile.apk`에서 50벌(`총 50벌`) 로드·스크롤 및 Android `dumpsys gfxinfo` (`Skia (Vulkan)` `GPU 95th: 2ms`)까지 검증했으나, 8주차 임시 계측 코드 기반의 Flutter `FrameTiming` 수치 로깅은 코드 변경 없이 생략했습니다.

---

## 4. 목표 달성도 및 10주 전체 로드맵 종합

| ID | 작업 항목 | 가중치 | 완료 여부 | 획득 점수 | 근거 |
|---|---|---:|:---:|---:|---|
| **W10-01** | 비정상 입력 방어 & 종합 시나리오 QA | 30% | **완료** | **30%** | 저조도/손상 이미지/빈 전경/이상 기온/백업 방어 + `analyze` 0 issues + `154/154` 테스트 통과 |
| **W10-02** | 프로덕션 Android 릴리즈 빌드 | 30% | **완료** | **30%** | 릴리즈 키스토어 + ML Kit R8 ProGuard 규칙 적용, `app-release.apk`·`app-release.aab` 빌드 및 `apksigner` 검증 완료 |
| **W10-03** | 릴리즈 QA & 성능 검증 | 20% | **완료** | **20%** | `SM-S926N` 실기기 `app-profile.apk` 50벌 + `app-release.apk` 단독 E2E(GPS·Open-Meteo·저조도·ML Kit TFLite·ZIP 백업/복원·무크래시), 에뮬레이터 QA 및 추천 벤치마크 완료 |
| **W10-04** | 최종 문서화 및 시연 준비 | 20% | **완료** | **20%** | `ARCHITECTURE.md` v3.0, `USER_MANUAL.md`, `DEMO_SCENARIO_5MIN.md`, `WEEK10_REPORT.md`, `README.md` 작성/갱신 완료 |
| **합계** | **10주차 목표 달성도** | **100%** | — | **100%** | **데스크톱 자동화·서명된 릴리즈 빌드·`SM-S926N` 실기기 온디바이스 E2E·최종 문서화 기준 100% / 100% 달성** |

### 1~10주차 전체 마일스톤 최종 현황
- **W1~W3 (기획 & 로컬 옷장)**: 로컬 우선 요구사항·ERD·SQLite(`clothes`, `outfits`, `outfit_clothes`, `outfit_weather`) 및 앱 샌드박스 이미지 CRUD 완성.
- **W4~W5 (비전·날씨·OOTD 아카이빙)**: 배경 제거·K-Means 12색 분석, 한국형 8대 기온 브라켓·30분 캐싱, OOTD 단일 트랜잭션 로컬 저장 완성.
- **W6~W8 (온디바이스 추천·코어 UI·코디 캔버스)**: 순수 Dart 추천 엔진(HSL 조화 + 기온 + 선호도), 홈/옷장/등록 고도화, 자유 코디 캔버스 및 `-15~35°C` 가상 기온 뷰어 완성.
- **W9~W10 (완전 온디바이스 전환·백업/복원·프로덕션 릴리즈)**: 커스텀 백엔드를 완전히 제거한 100% 온디바이스(Android ML Kit + Dart 폴백 + Open-Meteo 직접 호출), 무결성 검증 PKZIP 백업/복원, 엣지케이스 방어 보강, 서명된 Release APK/AAB 및 최종 운영 문서 완성.

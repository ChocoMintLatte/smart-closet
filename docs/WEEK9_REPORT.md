# 9주차 개발 결과 보고서 — 로컬 백업/복원, 메모리 최적화, 경량화 리팩토링 & 완전 온디바이스 전환

> **검증 범위 요약**: 9주차 로컬 데이터 `.zip` 백업/복원(`ZipArchive`, `LocalBackupManager`, `BackupRestoreSheet`), 모바일 이미지 디코딩 다운샘플링·캐시 상한(`main.dart`, `ClothesImageWidget`, `ClothCard`, `MasonryClosetGrid`), 포니테일 경량화 리팩토링(미사용 Dart 패키지 21종 및 레거시 v1 API·샘플 파일 정리)을 완료하고 **커스텀 백엔드 서버를 완전히 제거한 100% 온디바이스 아키텍처**(`MainActivity.kt` Android ML Kit Subject Segmentation + 순수 Dart 플러드필 폴백·K-Means `OnDeviceVisionService`, Open-Meteo 직접 날씨 조회 `OnDeviceWeatherService`, 추적 중인 `backend/` 및 `docker-compose.yml` 제거)로 전환했습니다. 데스크톱 자동화(`.\run_tests.ps1`: Flutter 정적 분석 **0 issues**, Flutter 테스트 **146 / 146**), PKZIP 표준 Python `zipfile.testzip()` 상호운용성, Android Kotlin/APK 빌드 및 **물리 Android 실기기(`Samsung SM-S926N`, Android 17 / API 37, `app-debug.apk`, 서버 0대 · `adb reverse` 없음) E2E 검증**까지 통과했으며, 기존 사용자 실기기 DB(`smart_closet.db` 61,440B)는 무손실 보존했습니다. (`profile`/`release` APK 50벌 `FrameTiming` 재계측 및 실물 의류 카메라 촬영 QA는 10주차로 이월함.)

---

## 1. 이번 주 목표

`docs/IMPLEMENTATION_PLAN_10WEEKS.md`의 9주차 마일스톤(로컬 `.zip` 백업/복원, 모바일 이미지 메모리·렌더링 최적화, 네트워크/오프라인 회복력)에 더해, 사용자 요청에 따라 **포니테일 경량화 리팩토링**과 **서버 의존성을 제거한 100% 온디바이스 아키텍처 전환**까지 완수하는 것이 목표입니다.

| ID | 작업 | 계획 완료 기준 | 가중치 |
|---|---|---|---:|
| **W9-01** | 로컬 데이터 백업/복원 (`.zip`) | SQLite 4대 테이블(`manifest.json`) + `clothes/*` 이미지 단일 `.zip` 내보내기/복원, 상대경로 정규화, Zip Slip/Zip Bomb/CRC32 무결성 검증, 복원 실패 시 무손실 롤백, 홈 UI 연동 | 25% |
| **W9-02** | 모바일 이미지 메모리 최적화 | `imageCache` 상한(`120개 / 64MB`), 위젯 폭 기반 `cacheWidth` 다운샘플링(`ResizeImage`), PNG 헤더 종횡비 캐시, `RepaintBoundary` 적용 및 60fps 렌더링 유지 검증 | 20% |
| **W9-03** | 네트워크 예외 및 오프라인 회복력 | 오프라인/네트워크 오류 시 수동 등록 폴백, 온디바이스 추천·날씨 없는 코디 저장·로컬 백업/복원 E2E 검증 | 15% |
| **W9-04** | 포니테일 경량화 리팩토링 & 미사용 정리 | 미사용 Dart 패키지·레거시 v1 서버/모바일 API·불필요 샘플 디렉터리 정리 및 회귀 통과 | 15% |
| **W9-05** | 100% 온디바이스 전환 및 실기기 검증 | 서버 0대 구동(Android ML Kit Subject Segmentation + 순수 Dart 폴백·K-Means 12색, Open-Meteo 직접 날씨 조회), 백엔드·Docker·구 Python 스크립트 제거, `run_tests.ps1` 단일화 및 실기기(`SM-S926N`) 검증 | 25% |

---

## 2. 실제로 완성한 것

### 2.1 구현 상세 및 파일 목록

| 파일 | 변경 구분 | 주요 구현 내용 |
|---|---|---|
| `mobile/lib/core/storage/zip_archive.dart` | 신규 | 순수 Dart PKZIP 인코더/디코더 구현(`ZLibCodec(raw: true)` + IEEE CRC32, UTF-8 경로, Zip Slip·Zip Bomb·CRC32 검증) |
| `mobile/lib/core/storage/local_backup_manager.dart` | 신규 | SQLite 4대 테이블(`manifest.json`) 및 `clothes/*` 상대경로 원자적 `.zip` 백업 생성, 복원 전 사전 검증·실패 시 무손실 롤백 |
| `mobile/lib/core/storage/local_file_manager.dart` | 수정 | `getDocumentsDirectory()` 및 복원 후 캐시 정리용 `resetCache()` 추가(`init()` 기존 마이크로태스크 타이밍 유지) |
| `mobile/lib/widgets/backup_restore_sheet.dart`, `mobile/lib/screens/home_screen.dart` | 신규/수정 | 홈 AppBar `백업 및 복원` 버튼(`ValueKey('backup_restore_button')`), 백업 생성·목록 조회·확인 다이얼로그 복원 및 `closetProvider`/`outfitProvider`/`recommendationProvider` 일괄 갱신 |
| `mobile/lib/main.dart`, `mobile/lib/widgets/clothes_image_widget.dart`, `mobile/lib/widgets/cloth_card.dart`, `mobile/lib/widgets/masonry_closet_grid.dart` | 수정 | `PaintingBinding.instance.imageCache` 상한(`120개 / 64MB`), `ResizeImage` 위젯 폭 `cacheWidth` 다운샘플링(원본 비율 유지), 256엔트리 상한 PNG 헤더 종횡비 캐시, 카드별 `RepaintBoundary`, `CachedNetworkImage` 제거 후 기본 `Image.network` 대체 |
| `mobile/android/app/build.gradle.kts`, `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/main/kotlin/com/smartcloset/app/smart_closet/MainActivity.kt` | 수정 | `minSdk = maxOf(flutter.minSdkVersion, 24)`, `com.google.android.gms:play-services-mlkit-subject-segmentation:16.0.0-beta1`·`subject_segment` 메타데이터 추가, `usesCleartextTraffic="true"` 제거, `com.smartcloset.app/on_device_vision` MethodChannel(`segmentForeground`: 백그라운드 스레드, EXIF 회전, ≤1080px 축소, 기존 투명 누끼 PNG 보존, ML Kit 전경 비트맵 추출) 구현 |
| `mobile/lib/services/vision/on_device_vision_service.dart` | 신규 | Android ML Kit 채널 호출 및 비Android·모듈 미설치 시 순수 Dart 외곽 BFS 플러드필·RGBA PNG 인코더 폴백, 결정적 K-Means(`k≤3`, seed 42) 12색 매핑 및 전경 바운딩박스 종횡비 기반 카테고리 추론(`상의`/`하의`) |
| `mobile/lib/services/weather/on_device_weather_service.dart` | 신규 | Open-Meteo HTTPS 직접 호출(`https://api.open-meteo.com/v1/forecast`, API 키 불필요, `wind_speed_unit=ms`, `timezone=GMT`), 좌표 유효성 검사, 30분 LRU 캐시(최대 64건, 소수 2자리 ~1.1km 반올림), WMO 코드·연속 8대 한국형 기온 구간 매핑 |
| `mobile/lib/core/constants/api_constants.dart`, `mobile/lib/core/network/api_service.dart`, `mobile/lib/providers/weather_provider.dart`, `mobile/lib/screens/clothes_add_screen.dart` | 수정 | 온디바이스 비전/날씨 서비스 직접 연결, 온디바이스 프라이버시/로딩 문구 갱신, 미사용 v1 서버 API 메서드·상수 제거 |
| `mobile/pubspec.yaml`, `mobile/pubspec.lock` | 수정 | 미사용 직접 의존성 5종(`camera`, `intl`, `flutter_svg`, `cupertino_icons`, `cached_network_image`) 및 전이 의존성 포함 총 21개 패키지 제거 |
| `mobile/test/week9_backup_memory_e2e_test.dart`, `mobile/test/on_device_services_test.dart` | 신규 | 9주차 백업/복원·메모리·오프라인 E2E 테스트 8건 및 온디바이스 비전/날씨 단위 테스트 6건 작성 |
| `mobile/test/clothes_add_screen_test.dart`, `mobile/test/weather_and_ootd_flow_test.dart`, `mobile/test/week8_canvas_and_weather_test.dart` | 수정 | 온디바이스 문구 및 `ApiService` 시그니처 변경에 맞춘 회귀 테스트 동기화 |
| `backend/**`, `docker-compose.yml`, `scripts/benchmark_week4.py`, `scripts/verify_local_db.py`, `scripts/verify_week3_crud.py`, `test_sandbox/**` | 삭제 | 완전 온디바이스 전환·경량화에 따라 추적 중이던 FastAPI 서버 코드, Docker 설정, 구 Python 시뮬레이션 스크립트, 샘플 디렉터리 제거 *(로컬 미추적 `backend/.env`, `.venv` 등은 보존)* |
| `run_tests.ps1`, `README.md`, `docs/WEEK9_REPORT.md` | 수정/신규 | Flutter 단일 검증 스크립트(`flutter analyze` + `flutter test`) 전환, README 아키텍처/실행 안내 현행화, 9주차 결과 보고서 작성 |

### 2.2 실행 검증 증거

- **9주차 신규 스위트 단독 실행**:
  - `mobile/test/week9_backup_memory_e2e_test.dart`: **8 / 8 passed** (PKZIP 라운드트립/Zip Slip/Zip Bomb/CRC32 검증, 4대 테이블·이미지 백업 및 신규 경로 이식 복원, 복원 실패 시 기존 데이터 무손실 롤백, `imageCache` 상한·`ResizeImage` 다운샘플링·PNG 헤더 종횡비 캐시, 오프라인 수동 등록·코디 저장·백업/복원 E2E)
  - `mobile/test/on_device_services_test.dart`: **6 / 6 passed** (순수 Dart 플러드필 배경 제거·결정적 K-Means 12색 매핑·종횡비 카테고리 추론·Open-Meteo WMO/기온 구간 매핑·30분 캐시)
- **통합 자동화 검증 (`powershell -ExecutionPolicy Bypass -File .\run_tests.ps1`)**: **Exit Code 0, 전체 2개 스위트 통과 (146 / 146)**
  1. `flutter analyze --no-pub`: **0 issues found (ran in 4.8s)**
  2. `flutter test --no-pub`: **146 / 146 passed (0 failed, 0 skipped)** — 기존 회귀 132건 + 9주차 백업/메모리/오프라인 E2E 8건 + 온디바이스 비전/날씨 6건
- **PKZIP 표준 상호운용성 검증**: Dart `ZipArchive.encode()` 출력을 Python 표준 `zipfile.ZipFile.testzip()`으로 검사 → `PKZIP_INTEROP_OK`
- **Android 네이티브 컴파일 & APK 빌드**:
  - `.\gradlew.bat compileDebugKotlin --no-daemon` → **BUILD SUCCESSFUL** (1m 1s)
  - `flutter build apk --debug` → **Built `mobile/build/app/outputs/flutter-apk/app-debug.apk`** (120.2s)
- **Android 실기기 검증 (`Samsung SM-S926N / <device-serial>`, Android 17 / API 37, 서버 0대 · `adb reverse --remove-all`)**:
  - **설치 및 기존 데이터 보존**: `adb install -r` 후 기존 사용자 DB `smart_closet.db` (`61,440 B`) 및 기존 의류 이미지 2건(`orig_1793169781965_a877faab.png` `915,040 B`, `clean_1793169782818_4ea91277.png` `749,087 B`) 무손실 유지
  - **앱 기동 성능 (`am start -W`, `debug` APK 기준)**:
    - 콜드 스타트 (`LaunchState: COLD`): `TotalTime: 2002ms` (`WaitTime: 2050ms`)
    - 웜 스타트 (`LaunchState: HOT`): `TotalTime: 94ms` (`WaitTime: 98ms`)
  - **Open-Meteo 실날씨 직접 호출 (LTE망, API 키 없음)**:
    - 홈 화면 실시간 조회 → `현재 위치 기준`, `조회 시각: 14:33`, `5.8°C`, `체감 2.0°C • 구름 조금`, `5℃ ~ 8℃ (겨울 시작)` (`울 코트, 가죽 자켓, 히트텍, 니트`) 렌더링 확인
  - **로컬 ZIP 백업/복원 실기기 라운드트립**:
    - `백업 및 복원` 시트에서 `로컬 백업 만들기` 실행 → `app_flutter/backups/smart_closet_backup_20261125_143522.zip` (`1,660,876 B`, `의류 1벌 · 코디 0건 · 이미지 2개 백업 완료`) 생성
    - PC로 추출 후 Python `zipfile.ZipFile.testzip() is None` (`manifest.json` + `clothes/*` 2개) 무결성 통과
    - 실기기 `복원` → 확인 다이얼로그(`복원하기`) 실행 → `복원 완료: 의류 1벌 · 코디 0건 · 이미지 2개` 및 기존 옷장 데이터 복원 확인
  - **온디바이스 ML Kit Subject Segmentation & 비전 태깅**:
    - 합성 텍스처 배경 위 파란 티셔츠(`test_garment.png`, 600×700) 선택 시 1회차 실행에서 Google Play Services가 `mlkit.segmentation.subject` (`MlkitSubjectSegmentation.optional`) 모듈을 동적 다운로드하는 동안 순수 Dart 플러드필 폴백이 끊김 없이 동작해 누끼·태깅(`#235EC1`, `블루 Blue`, `상의`) 완료
    - 모듈 설치 완료 후 2회차 실행에서 네이티브 `mobile_bg_removal_v8.f16.tflite` (`TfLiteXNNPackDelegate` CPU 가속, ~1.8s) 실행 로그 및 투명 누끼 PNG·`AI 참고용 제안: "상의"`·`블루 Blue (#235EC2)` 추출 확인 *(테스트 사진 미저장 뒤로가기 및 기기 `/sdcard/Pictures/SmartClosetTest` 임시 파일 삭제 완료)*
  - **옷장·날씨 코디 탭 및 안정성**: `반팔티`(White, 사계절) 정상 렌더링 및 `날씨 맞춤 코디 뷰어` 실시간 `5.8°C (구름 조금)` 반영 확인, `logcat` 앱 크래시·예외 0건

---

## 3. 못 끝낸 것과 그 이유

1. **9주차 메모리 최적화 적용본의 `profile`/`release` APK 50벌 고속 스크롤 `FrameTiming` 및 콜드 스타트 재계측 미실시**:
   - 이번 실기기 검증은 `app-debug.apk` 및 기존 사용자 1벌 DB(`smart_closet.db`) 보존 상태에서 온디바이스 E2E·백업/복원 기능 확인에 집중했으며(`am start -W` 콜드 스타트 2002ms는 debug 빌드 기준, `dumpsys gfxinfo`는 정적 탭 전환만 관측됨), 8주차 `app-profile.apk` 50벌 99.22% 60fps 이후 9주차 변경분 재계측은 10주차 릴리즈 QA에서 수행할 예정입니다.
2. **실제 의류 카메라 촬영(복잡한 실내 배경·저조도) 대상 ML Kit 누끼·태깅 품질 QA 미실시**:
   - 실기기에서는 그라데이션 텍스처 배경 위 합성 이미지(`test_garment.png`)로 네이티브 TFLite 추론 경로와 Dart 폴백 경로의 정상 동작을 검증했으며, 실제 카메라 촬영 및 다양한 의류 카테고리(하의/아우터/신발) 실물 QA는 10주차 종합 시나리오 QA로 이월했습니다.
3. **앱 샌드박스 외부 OS 공유 시트/파일 피커를 통한 `.zip` 백업 반출·가져오기 UI 미구현**:
   - 현재 `app_flutter/backups/` 내부 저장소 기준 생성/목록/복원을 제공하며 표준 PKZIP 포맷 상호운용성을 확보했습니다. 기기 간 직접 파일 전달 UX 보강 여부는 10주차 최종 다듬기에서 검토합니다.
4. **iOS 네이티브 Vision 채널 미구현**:
   - Android만 네이티브 ML Kit Subject Segmentation 채널을 연결했으며, 비Android 환경은 순수 Dart 외곽 플러드필 폴백으로 동작합니다(현재 실기기 배포 타깃은 Android).

---

## 4. 목표 달성도

| ID | 작업 항목 | 가중치 | 완료 여부 | 획득 점수 | 근거 |
|---|---|---:|:---:|---:|---|
| **W9-01** | 로컬 데이터 백업/복원 (`.zip`) | 25% | **완료** | **25%** | `ZipArchive` + `LocalBackupManager` + `BackupRestoreSheet` 구현, 신규 경로 이식 E2E·Python `testzip`·실기기 백업/복원 완료 |
| **W9-02** | 모바일 이미지 메모리 최적화 | 20% | **부분 완료** | **17%** | `imageCache` 상한·`ResizeImage`·PNG 헤더 캐시·`RepaintBoundary` 구현/테스트 완료 (`profile` 빌드 50벌 `FrameTiming` 재계측 10주차 이월, -3%) |
| **W9-03** | 네트워크 예외 및 오프라인 회복력 | 15% | **완료** | **15%** | `week9_backup_memory_e2e_test.dart` 오프라인 수동 등록·추천·코디 저장·백업/복원 E2E 통과 |
| **W9-04** | 포니테일 경량화 리팩토링 & 미사용 정리 | 15% | **완료** | **15%** | 21개 패키지·레거시 v1 API·`backend/`·구 Python 스크립트·`test_sandbox/` 정리 후 `analyze` 0이슈·146/146 통과 |
| **W9-05** | 100% 온디바이스 전환 및 실기기 검증 | 25% | **부분 완료** | **23%** | 서버 0대 전환, Android ML Kit + Dart 폴백, Open-Meteo LTE 실호출·실기기 E2E 완료 (실물 카메라 촬영 QA 10주차 이월, -2%) |
| **합계** | **목표 달성도** | **100%** | — | **95%** | **데스크톱 자동화·실기기 온디바이스 E2E 기준 95% / 100% 달성 (미실시 2건 10주차 QA 이월)** |

### 별도 테스트 통과율
- **전체 자동화 검증 통과율: 100% (146 / 146 건)** *(100% 온디바이스 전환으로 FastAPI pytest·Python SQL 시뮬레이션 폐지, Flutter 단일 검증 체계 전환)*
  - Flutter 테스트: **146 / 146 건 (100%)** (기존 회귀 132건 + 9주차 백업/메모리/오프라인 E2E 8건 + 온디바이스 비전/날씨 6건)
  - Flutter 정적 분석: **0 issues**
  - Android 네이티브 컴파일 & APK 빌드: **PASS** (`compileDebugKotlin`, `flutter build apk --debug`)
  - PKZIP 표준 상호운용성 (`zipfile.testzip()`): **PASS** (데스크톱 단위 출력 및 실기기 추출 `.zip`)

---

## 5. 다음 주 목표 (10주차)

1. **종합 시나리오 QA (`docs/IMPLEMENTATION_PLAN_10WEEKS.md`)**:
   - 실제 의류 카메라 촬영(복잡한 배경·저조도·다양한 카테고리) 대상 온디바이스 ML Kit 누끼 및 색상/카테고리 제안 품질 점검
   - 비정상 입력(이상 기온·손상 ZIP·오프라인·위치/사진 권한 거부) 방어 로직 및 `profile`/`release` APK 50벌 `FrameTiming`·콜드 스타트 최종 재계측
2. **프로덕션 릴리즈 빌드**:
   - Android Release APK / AppBundle(`.aab`) 서명 빌드 및 실기기 단독 설치·구동 검증 *(기존 계획의 백엔드 Docker 이미지 패키징은 9주차 완전 온디바이스 전환으로 제외)*
3. **최종 문서화 및 시연 준비**:
   - 사용자 매뉴얼, 최종 산출물 정리 및 5분 시연 시나리오/영상 준비 (필요 시 `.zip` 외부 공유/가져오기 UI 보강 검토)

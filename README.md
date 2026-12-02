# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 (Smart Closet & Weather Outfit)

사용자가 보유한 옷을 스마트폰으로 촬영하여 디지털화하고, AI 기반 배경 제거 및 의류 속성 태깅을 거쳐 내 손안의 디지털 옷장을 구성합니다. 실시간 날씨 정보를 연동하여 착용 당시의 기상 상태를 코디와 함께 아카이빙하고, 색상 조화와 기온 구간에 최적화된 맞춤형 데일리 코디를 추천하는 풀스택 크로스 플랫폼 애플리케이션입니다.

---

## 현재 구현 상태 (2026-12-02, 10주차 최종 릴리즈 빌드 · 종합 QA · 문서화 완료)

- **10주차 최종 QA, 프로덕션 릴리즈 & 문서화**:
  - **비정상 입력 방어 보강**: `MainActivity.kt` 빈 전경(`MLKIT_EMPTY`) 및 `maxDimension` 클램핑, `OnDeviceVisionService` 손상 이미지 `FormatException` 통일 및 `isTooDarkRgba` 저조도 판별(밝은 배경 위 검은 옷 오탐 방지), `ClothesAddScreen` 한국어 수동 전환 안내, `OnDeviceWeatherService`/`WeatherData`/`LocalBackupManager`/`recommendationProvider` 물리 기온 범위(`-60~65°C`, 수동 `-50~50°C`, 풍속 `0~150 m/s`) 검증, `BackupRestoreSheet` 외부 파일 삭제 가드.
  - **Android 프로덕션 릴리즈 빌드**: `AndroidManifest.xml`(`스마트 옷장`, `READ_EXTERNAL_STORAGE` `maxSdkVersion="32"`), `build.gradle.kts` `key.properties` 릴리즈 서명 구성, `proguard-rules.pro` ML Kit R8 보존 규칙 적용, `app-release.apk` (`53.6 MB`) 및 `app-release.aab` (`52.6 MB`) 빌드·`apksigner` 서명 검증 완료.
  - **통합 & 실기기 QA 검증**: `.\run_tests.ps1` (`flutter analyze` **0 issues**, Flutter 전체 테스트 **154 / 154 통과**), 물리 실기기(`Samsung SM-S926N`, Android 17 / API 37) `app-profile.apk` 50벌 스크롤(`총 50벌`, Cold `775ms`/Hot `132ms`) 및 `app-release.apk` 단독 설치(Cold `262ms`/Hot `88ms`, GPS+Open-Meteo `15.5°C`, 저조도 방어, 네이티브 ML Kit `mobile_bg_removal_v8.f16.tflite`, ZIP 백업/복원, `logcat` 무크래시) 검증 완료. 상세 결과: [10주차 보고서](docs/WEEK10_REPORT.md), [아키텍처 v3.0](docs/ARCHITECTURE.md), [사용자 매뉴얼](docs/USER_MANUAL.md), [5분 시연 시나리오](docs/DEMO_SCENARIO_5MIN.md).
- **9주차 완전 온디바이스 전환 (Zero Backend Server)**:
  - **온디바이스 배경제거 & 비전 태깅 (`MainActivity.kt` + `OnDeviceVisionService`)**: Android 네이티브 Google ML Kit Subject Segmentation(`MethodChannel`) + 기존 투명 누끼 이미지 보존 + 비안드로이드/폴백용 순수 Dart 외곽 플러드필 배경 제거, 순수 Dart K-Means 12색 대표 색상 추출 및 바운딩 박스 종횡비 카테고리 제안.
  - **직접 날씨 연동 (`OnDeviceWeatherService`)**: Open-Meteo 공개 API 직접 호출(API 키·백엔드 프록시 불필요), WMO 날씨 코드 및 8대 기온 브라켓 매핑, 30분 인메모리 캐시.
  - **로컬 ZIP 백업/복원 (`ZipArchive`, `LocalBackupManager`, `BackupRestoreSheet`)**: 외부 패키지 없는 순수 Dart PKZIP 코덱(CRC32·Zip Slip·Zip Bomb 방어), 4대 SQLite 테이블(`manifest.json`) 및 `clothes/` 이미지 상대경로 정규화 내보내기, 복원 전 무결성·외래키 사전 검증 및 실패 시 기존 DB·이미지 무손실 롤백, 홈 AppBar 백업/복원 시트 연동.
  - **모바일 이미지 메모리 최적화**: `PaintingBinding.instance.imageCache` 상한(`120개 / 64MB`), `ClothesImageWidget` 위젯 크기 기반 `cacheWidth` 다운샘플링(종횡비 유지), `ClothCard` PNG 헤더 종횡비 캐시, `MasonryClosetGrid` `RepaintBoundary` 적용.
  - **경량화 정리**: 커스텀 백엔드(`backend/`, `docker-compose.yml`), 레거시 Python 스크립트, 모바일 미사용 패키지(`camera`, `intl`, `flutter_svg`, `cupertino_icons`, `cached_network_image`) 제거. 상세 결과: [9주차 보고서](docs/WEEK9_REPORT.md).
- **8주차 인터랙티브 코디 캔버스 & 날씨 맞춤 코디 뷰어**:
  - **자유 코디 캔버스 (`OutfitCanvasScreen`)**: 드래그&드롭 의류 자유 배치(`posX`, `posY` 정규화 클램핑), 4방향 레이어 순서(`맨 뒤로`/`뒤로`/`앞으로`/`맨 앞으로`, `z_index` 관리), 크기(`0.5~2.0x`)·회전·위치 초기화·개별 제거, `ClosetNotifier.getAllUnfilteredClothes()` 기반 무필터 전체/카테고리 피커, SQLite v2 `outfit_clothes` 하위 호환 배치 저장·복원 및 수정 시 기존 `outfit_weather` 스냅샷 불변 보존.
  - **날씨 맞춤 코디 뷰어 (`WeatherOutfitScreen`)**: `-15.0°C ~ 35.0°C` 가상 기온 슬라이더(`0.5°C` 단위) 및 `±1°C` 증감 버튼, 실시간 8대 기온 구간 배지 및 `±3.5°C` 범위 탐색, 기상 상태(`Clear`, `Clouds`, `Rain`, `Snow`) 복합 필터링, 상세 시트 내 캔버스 레이어 미리보기(`outfit_detail_canvas_preview`).
  - **화면 간 연동 및 반응형/접근성**: `HomeScreen` 추천 카드(`캔버스에서 코디하기`) 및 `ClosetScreen` 다중 선택 바(`캔버스 열기`) 진입점 연결, `360/412/768px` 너비 및 `1.0/1.5` 글자 배율 overflow 0건, 최소 `48×48dp` 터치 타깃 준수. 상세 결과: [8주차 설계서](docs/WEEK8_DESIGN.md), [8주차 검수서](docs/WEEK8_REVIEW.md), [8주차 보고서](docs/WEEK8_REPORT.md).
- **7주차 모바일 코어 UI 고도화**:
  - **홈 대시보드 (`HomeScreen`)**: 비차단 로딩(`weather_loading_card`)으로 날씨 지연 중에도 빠른 등록/탐색 액션과 로컬 추천 즉시 조작 가능, 날씨 정보 없음 상태 안내 및 3대 액션 제공, Top 3 추천 코디 캐러셀(스와이프/버튼/인디케이터 페이지 전환, 의류 삭제 시 인덱스 자동 클램핑), 추천 부족 안내 배지 및 빠른 옷 등록/옷장 탐색 연동.
  - **옷장 카탈로그 (`ClosetScreen`)**: 7대 카테고리 탭, 6대 계절 칩, 12색 표준 팔레트 칩(`ColorPaletteSelector`) 및 자유 텍스트 색상 검색(`ClothesDao` 동의어 교차 검색), 적용 필터 요약 바(`총 N벌`, 개별 필터 해제 칩, 전체 필터 초기화), 순수 Flutter 기반 핀터레스트형 가변 높이 그리드(`MasonryClosetGrid`, 읽기 순서 Semantics, 이미지/카테고리 종횡비 자동 계산, 누락 이미지 폴백), 의류 수정/삭제/코디 선택 모드 및 1:1 페어링 시트 실시간 구독 100% 보존.
  - **촬영·등록·보정 (`ClothesAddScreen`)**: 6단계 상태 배너(`AddScreenState`: idle/preparing/analyzing/ready/manual/saving), 원본/누끼 프리뷰 전환, 카테고리 제안 확인 필수 계약, 12색 팔레트 및 계절 칩 원클릭 보정, 수동 입력 속성 명시, 세대 번호/dirty 플래그 기반 AI 늦은 응답 덮어쓰기 차단, 중복 저장 방지, `ClothesImageDraft` 기반 임시파일 자동 정리 및 편집 취소 시 기존 등록 사진 안전 보존, 키보드 표시 시 스크롤 접근성.
  - **공통 반응형 및 접근성 (`W7-04`)**: 360/412/768px 너비 및 1.0/1.5 글자 배율에서 RenderFlex overflow 0건 보장, 최소 48×48dp 터치 타깃 준수, 색상 선택 텍스트/체크마크/Semantics 제공. 상세 결과: [7주차 설계서](docs/WEEK7_DESIGN.md), [7주차 검수서](docs/WEEK7_REVIEW.md), [7주차 보고서](docs/WEEK7_REPORT.md).
- **6주차 온디바이스 코디 추천 엔진**: 순수 Dart 기반 색상 조화 계산(`ColorHarmonyService`: RGB→HSL 직접 변환, 무채색 임계값, 대칭성 보장 6대 조화 유형, 미상 50점 보장), 8구간 기온 적합도(`TemperatureSuitabilityService`: B1~B8 기온 구간, 복합 계절 토큰 정규화, 세부 카테고리 보정, 17℃ 미만 아우터 누락 감점/상한), OOTD 만족도(1~5점) 0~100 정규화 선호도 반영, `0.4*weather + 0.4*color + 0.2*user` 단일 가중식 composite score, 결정론적 Top 3 풀착장 추천 및 1:1 의류 페어링 추천(최대 8개). 상세 결과: [6주차 설계서](docs/WEEK6_DESIGN.md), [6주차 보고서](docs/WEEK6_REPORT.md).
- **6주차 독립 Provider 및 최소 UI 연동**: `recommendationProvider`(`ClothesDao.getAll()` 무필터 전체 옷장 조회로 화면 필터와 완전 분리, 세대 번호 `_requestId` 경합 방지, 4대 기온 출처 `freshWeather/staleWeather/manualInput/none` 분류, 수동 기온 유지 및 '현재 날씨 사용' 복귀, 외부 추천 API 호출 0회), `HomeScreen` Top 3 카드(총점, 기여도 `X/40 · Y/40 · Z/20`, 썸네일/명칭, 추천 사유, 부족 정보 배지), 부족 상태 안내 메시지/배지, 기온 직접 입력 다이얼로그, `ClosetScreen` 의류 상세 내 '페어링 추천 보기' 버튼 및 1:1 페어링 바텀시트, 15벌/50벌 재현 벤치마크(`recommendation_benchmark_test.dart`).
- **5주차 날씨 프록시 및 30분 캐싱**: `GET /api/v1/weather/current` 위도·경도 유한성 및 범위(`-90~90`, `-180~180`) 검증, 구분 가능한 오류 코드(`INVALID_COORDINATES`, `WEATHER_API_KEY_MISSING`, `WEATHER_UPSTREAM_AUTH_ERROR`, `WEATHER_RATE_LIMITED`, `WEATHER_UPSTREAM_TIMEOUT`, `WEATHER_UPSTREAM_ERROR`), 소수점 둘째 자리 좌표 반올림 기반 30분(1,800초) 인메모리 캐시(최대 128개, 성공 응답 전용, 동시 요청 Single-Flight 병합, 관측 시각 `observed_at` 및 최초 조회 시각 `fetched_at` 보존, 서버 재시작 시 캐시 초기화), 빈틈없는 반열린 구간(`[low, high)`) 연속 8개 기온 브라켓 분류, 모의 날씨 폴백 제거 및 API 키 로그 노출 차단.
- **5주차 모바일 위치·날씨 및 OOTD 로컬 아카이빙**: `LocationService`(GPS 권한 거부/영구 거부/위치 서비스 꺼짐/타임아웃 처리 및 서울 기본 위치 조회·표시), 날씨 조회와 서버 추천 API 호출 분리, `stale`(갱신 실패 시 이전 데이터 표시)·30분 유효기간 만료 판정(만료/오래된 날씨 자동 저장 차단), `OutfitDao` 단일 트랜잭션 저장·수정·삭제, 날씨 스냅샷 불변성 및 ‘날씨 없이 저장’ 지원, 기준 기온 `±3.5℃`(양 끝 포함) 로컬 과거 코디 조회 및 날씨 상태 필터, 코디 삭제 시 의류·사진 보존 및 의류 삭제 시 코디 유지 안내. 상세 결과: [5주차 설계서](docs/WEEK5_DESIGN.md), [5주차 보고서](docs/WEEK5_REPORT.md).
- **4주차 AI 파이프라인 및 모바일 연동**: 실제 `rembg` (U-Net) 세션 사전 로드 및 단일 슬롯 추론 락(`InferenceSlotManager`), 입력 검증(최대 15MB, 20M px, 1080px 다운스케일, EXIF 회전 정규화), K-Means(k=3, seed=42) 12색 대표 색상 및 16진수 HEX 매핑, 바운딩 박스 종횡비 기반 참고 카테고리 제안, 통합 무상태 오류 계약(`400/413/415/422/500/503`), SQLite v1→v2 마이그레이션. 상세 결과: [4주차 보고서](docs/WEEK4_REPORT.md).
## 📌 최종 구현 기능 요약

1. **디지털 옷장 및 온디바이스 AI 누끼 분리 (Background Removal)**
   - 스마트폰 카메라 촬영 또는 갤러리 업로드
   - Android Google ML Kit Subject Segmentation + 순수 Dart 플러드필 폴백으로 서버 전송 없이 배경을 투명 PNG로 카탈로그화
   - 대분류(상의, 하의, 아우터, 신발 등) 및 다중 필터링·1:1 페어링 추천 제공
2. **AI 의류 속성 감지 및 간편 보정**
   - 카테고리, 대표 색상, 계절감, 원단 소재, 패턴 자동 감지
   - 사용자가 원클릭으로 수정 및 검토하여 등록
3. **코디 조합(OOTD 캔버스) 및 날씨 동기화**
   - 저장된 옷들을 자유롭게 매칭하여 코디 세트 생성
   - 착용 당시의 실시간 날씨(기온, 체감온도, 날씨 상태 등), 코디 메모, 만족도 평가 저장
4. **날씨 맞춤형 코디 뷰어**
   - 현재 위치 기반 실시간 날씨/일기예보 조회
   - 기온 구간대(예: 4℃ 브라켓 - 28℃+, 23~27℃, 20~22℃ 등) 및 비/눈 기상 조건에 맞는 과거 저장 코디 자동 추천
5. **의류 특징 기반 코디 추천 엔진**
   - 색상 조화 매트릭스 (톤온톤, 보색, 모노크롬, 뉴트럴 조화)
   - 기온 및 계절 적합도, 스타일 태그 유사도를 종합 스코어링하여 최적의 착장 제안

---

## 🛠️ 기술 스택

- **Mobile / On-Device**: Flutter 3.x (Dart), `flutter_riverpod`, `sqflite`, `dio`, `image_picker`, `geolocator`
- **On-Device AI & Weather**: Android Google ML Kit Subject Segmentation + 순수 Dart 플러드필/K-Means 비전 엔진, Open-Meteo Public API (API 키 불필요)
- **Database & Backup**: 모바일 온디바이스 SQLite (`sqflite`) + 순수 Dart PKZIP (`.zip`) 로컬 백업/복원

---

## 📂 프로젝트 디렉터리 구조

```text
smart-closet/
├── mobile/                   # 100% 온디바이스 Flutter 모바일 앱
│   ├── android/              # Android ML Kit Subject Segmentation 네이티브 채널
│   ├── lib/
│   │   ├── core/             # 로컬 SQLite DAO, ZIP 백업/복원, 위치, 테마, 상수
│   │   ├── models/           # 데이터 모델
│   │   ├── providers/        # Riverpod 상태 관리
│   │   ├── screens/          # 화면 UI (홈, 옷장, 촬영, 코디 캔버스, 날씨 뷰어)
│   │   ├── services/         # 온디바이스 비전, 추천 엔진, Open-Meteo 날씨 서비스
│   │   ├── widgets/          # 재사용 가능한 UI 컴포넌트
│   │   └── main.dart         # Flutter 진입점
│   ├── test/                 # 단위, 위젯, E2E 통합 테스트
│   └── pubspec.yaml
├── docs/                     # 시스템 설계 및 주차별 보고서
├── scripts/                  # Android 에뮬레이터 실행 스크립트
└── run_tests.ps1             # Flutter 정적 분석 및 전체 테스트 실행기
```

---

## 🚀 빠른 시작 가이드 (Quick Start)

### 1. 모바일 앱 (Flutter) 실행

```bash
cd mobile

# 의존성 패키지 다운로드
flutter pub get

# 정적 분석 및 테스트
flutter analyze
flutter test

# Android 에뮬레이터 또는 디바이스 실행 (별도 백엔드 서버 불필요)
flutter run -d <device_id>

# 프로덕션 Android 릴리즈 빌드 (APK / AppBundle)
flutter build apk --release
flutter build appbundle --release
```

### 2. Windows 통합 검증

프로젝트 루트에서 실행합니다.

```powershell
.\run_tests.bat
```

Flutter 정적 분석(`flutter analyze --no-pub`)과 전체 온디바이스/위젯/DAO 테스트(`flutter test --no-pub`)를 실행합니다. 실패가 하나라도 있으면 종료 코드 1을 반환합니다.

### 3. 최종 문서
- [시스템 아키텍처 (v3.0)](docs/ARCHITECTURE.md)
- [사용자 매뉴얼](docs/USER_MANUAL.md)
- [5분 최종 시연 시나리오](docs/DEMO_SCENARIO_5MIN.md)
- [10주차 최종 결과 보고서](docs/WEEK10_REPORT.md)

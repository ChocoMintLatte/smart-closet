# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 아키텍처

- **아키텍처 유형**: 100% 온디바이스 로컬 우선 (Zero-Backend On-Device Local-First Architecture)
- **문서 버전**: v3.0 (9~10주차 완전 온디바이스 전환 및 프로덕션 릴리즈 반영)
- **최종 갱신일**: 2026-12-02

---

## 1. 전체 시스템 구성도

```mermaid
flowchart TD
    subgraph MobileClient [Mobile Client - Flutter (100% On-Device)]
        UI[UI Screens: 홈, 옷장, 등록/보정, 코디 캔버스, 날씨 뷰어]
        Providers[Riverpod State Management]
        Sensors[GPS / Camera / ImagePicker]

        subgraph OnDeviceEngines [On-Device Engines]
            AndroidMLKit[Android Native MethodChannel\nML Kit Subject Segmentation]
            DartVision[Pure-Dart Vision Fallback\nBFS 플러드필 · K-Means 12색 · 종횡비 카테고리]
            RecEngine[온디바이스 추천 엔진\nHSL 색상 조화 · 8대 기온 적합도 · 선호도]
            WeatherSvc[OnDeviceWeatherService\n30분 LRU 캐시 · WMO & 8대 브라켓 매핑]
        end

        subgraph LocalStorage [Local On-Device Storage]
            LocalDB[(Local SQLite DB: sqflite v2\nclothes · outfits · outfit_clothes · outfit_weather)]
            LocalFiles[App Sandbox Storage\napp_flutter/clothes · app_flutter/backups (.zip)]
            ZipCodec[Pure-Dart PKZIP Codec\nZipArchive · LocalBackupManager]
        end

        UI <--> Providers
        Sensors --> Providers
        Providers <--> OnDeviceEngines
        Providers <--> LocalDB
        Providers <--> LocalFiles
        LocalDB <--> ZipCodec
        LocalFiles <--> ZipCodec
        AndroidMLKit -. 폴백 .-> DartVision
    end

    subgraph External [외부 공개 기상 API (선택/온라인 시)]
        OpenMeteo[Open-Meteo Public API\nhttps://api.open-meteo.com/v1/forecast]
    end

    WeatherSvc <-->|HTTPS GET (API Key 불필요)| OpenMeteo
```

---

## 2. 100% 온디바이스 아키텍처 핵심 원칙

1. **Zero-Backend 프라이버시 및 오프라인 완성도**:
   - 별도의 커스텀 백엔드 서버나 사용자 계정/로그인 없이 스마트폰 단일 기기에서 모든 핵심 기능(의류 등록, 누끼 분리, 색상/카테고리 추출, 옷장 관리, 코디 캔버스, 추천 엔진, 로컬 ZIP 백업/복원)이 동작합니다.
   - 사용자의 모든 의류 사진과 착용 기록은 스마트폰 내부 앱 샌드박스(`app_flutter/clothes/`)와 SQLite DB(`smart_closet.db`)에만 저장됩니다.
2. **하이브리드 온디바이스 비전 (`OnDeviceVisionService` + `MainActivity.kt`)**:
   - **Android 네이티브 경로**: `com.smartcloset.app/on_device_vision` MethodChannel을 통해 Google ML Kit Subject Segmentation(`enableForegroundBitmap`)을 백그라운드 스레드에서 실행하고, EXIF 회전 정규화 및 최대 1080px 다운스케일을 적용합니다.
   - **폴백 & 경량 분석 경로**: 기존 투명 누끼 PNG는 보존하고, 비Android 환경·ML Kit 모듈 미설치·빈 전경 시 순수 Dart 외곽 BFS 플러드필 배경 제거로 끊김 없이 전환됩니다. 또한 `isTooDarkRgba` 저조도 판별, 결정적 K-Means(`k<=3`, seed=42) 12색 매핑, 전경 바운딩 박스 종횡비 기반 카테고리 참고 제안을 수행합니다.
3. **온디바이스 초고속 추천 (`RecommendationEngine`)**:
   - `ColorHarmonyService`(HSL 색공간 6대 조화), `TemperatureSuitabilityService`(8대 한국형 기온 구간 및 아우터 누락 정책), 과거 OOTD 만족도(1~5점)를 `0.4 * weather + 0.4 * color + 0.2 * user` 단일 가중식으로 결합하여 50벌 기준 p95 `~3ms` 이내에 Top 3 착장 및 1:1 페어링을 산출합니다.
4. **직접 기상 연동 (`OnDeviceWeatherService`)**:
   - API 키가 불필요한 Open-Meteo 공개 API를 HTTPS로 직접 호출하고, 소수점 둘째 자리 좌표 반올림 기반 30분(1,800초) LRU 캐시와 물리적 유효 범위 검증(`-60~65°C`, 풍속 `0~150 m/s`)을 적용합니다. 네트워크 불가 시 수동 기온 입력 및 `stale` 직전 날씨 유지를 지원합니다.
5. **무결성 보장 로컬 PKZIP 백업/복원 (`ZipArchive`, `LocalBackupManager`)**:
   - 외부 압축 라이브러리 없이 RFC 1951 raw Deflate + IEEE CRC32로 4대 SQLite 테이블(`manifest.json`)과 의류 이미지를 단일 `.zip`으로 내보내고, Zip Slip/Zip Bomb/CRC32/외래키 사전 검증 및 스테이징 디렉터리 원자적 교체로 복원 실패 시 기존 데이터를 100% 보존합니다.

---

## 3. 주요 데이터 파이프라인

### 3.1 의류 사진 등록 및 온디바이스 AI 파이프라인
1. **사진 선택 (`ClothesAddScreen`)**: 카메라 촬영 또는 갤러리 선택 후 임시 드래프트(`ClothesImageDraft`)에 원본 복사.
2. **온디바이스 세그멘테이션 & 태깅**:
   - Android ML Kit 전경 분리(또는 Dart 플러드필 폴백) 수행, 손상 파일·칠흑 저조도 사진(`isTooDarkRgba`) 시 수동 등록 모드로 안전 폴백.
   - 투명 배경 제거 PNG(`clean_*.png`) 저장 및 K-Means 12색·참고 카테고리 제안 추출.
3. **사용자 확인 및 로컬 저장**: 사용자가 제안 카테고리를 확인(필수)하고 색상·계절·소재 등을 보정하면 `ClothesDao`를 통해 SQLite `clothes` 테이블에 영구 저장.

### 3.2 날씨 연동 · 코디 추천 · OOTD 아카이빙 파이프라인
1. **위치/날씨 조회**: `LocationService`(GPS 또는 서울 기본 위치 `37.5665, 126.9780`)로 좌표를 얻어 `OnDeviceWeatherService`에서 기온·체감온도·WMO 상태·8대 기온 브라켓을 산출.
2. **추천 렌더링 (`HomeScreen`)**: `recommendationProvider`가 무필터 전체 옷장과 OOTD 이력을 읽어 Top 3 코디 카드 표시(수동 기온 입력 지원).
3. **OOTD 캔버스 & 날씨 뷰어 (`OutfitCanvasScreen`, `WeatherOutfitScreen`)**: 캔버스에서 의류 배치(`posX`, `posY`, `scale`, `rotation`, `z_index`)를 편집하고 당시 날씨 스냅샷(만료 시 날씨 제외)과 함께 `OutfitDao` 단일 트랜잭션으로 저장·조회.

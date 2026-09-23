# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 아키텍처

- **아키텍처 유형**: 하이브리드 반 로컬 (Hybrid Local-First Architecture)
- **문서 버전**: v2.0 (하이브리드 로컬 전환 반영)
- **최종 갱신일**: 2026-09-23

---

## 1. 전체 시스템 구성도

```mermaid
flowchart TD
    subgraph MobileClient [Mobile Client - Flutter (Local-First)]
        UI[UI Screens: 홈, 옷장, 카메라, 코디 캔버스, 날씨 뷰어]
        Providers[Riverpod State Management]
        Sensors[GPS / Camera / ImagePicker]
        
        subgraph LocalEngine [On-Device Engines]
            RecEngine[온디바이스 추천 엔진: Dart 색상환 & 기온 매칭]
        end

        subgraph LocalStorage [Local On-Device Storage]
            LocalDB[(Local SQLite DB: sqflite)]
            LocalFiles[App Sandbox File Storage: 원본/누끼 이미지]
        end

        APIClient[Dio HTTP Client]

        UI <--> Providers
        Sensors --> Providers
        Providers <--> LocalEngine
        Providers <--> LocalDB
        Providers <--> LocalFiles
        Providers <--> APIClient
    end

    subgraph BackendWorker [FastAPI Stateless AI & Weather Worker]
        Router[API Router]
        
        subgraph Services [Stateless Microservices]
            RemBgService[배경 제거: rembg / U-Net]
            VisionTagger[의류 속성 감지: K-Means & CV]
            WeatherProxy[기상 API 프록시 & 8대 기온 브라켓 캐싱]
        end
        
        Router --> RemBgService
        Router --> VisionTagger
        Router --> WeatherProxy
    end

    subgraph External [외부 서비스]
        WeatherAPI[OpenWeatherMap API]
    end

    APIClient <-->|AI 누끼 요청 & 날씨 조회| Router
    WeatherProxy <-->|HTTP Request (API Key 보호)| WeatherAPI
```

---

## 2. 하이브리드 반 로컬 아키텍처 핵심 원칙

1. **로컬 우선 데이터 영속성 (Local-First Persistence)**:
   - 사용자의 모든 개인 데이터(의류 목록, 코디 조합, 착용 일기, 촬영 사진)는 **사용자 스마트폰 내부(SQLite + 로컬 샌드박스 디렉터리)**에 저장됩니다.
   - 중앙 서버 DB에 저장되지 않으므로 **완벽한 개인정보/사진 프라이버시가 보장**됩니다.
2. **무상태 AI 워커 (Stateless AI Worker)**:
   - 백엔드 서버(FastAPI)는 사용자 계정, 로그인 세션, 영구 데이터베이스를 보유하지 않습니다.
   - 모바일에서 처리하기에 무거운 **AI 배경 제거(`rembg`) 및 비전 색상 분석**만을 즉각 처리하여 결과를 반환하고 임시 데이터는 즉시 파기합니다.
3. **온디바이스 초고속 추천 (On-Device Local Intelligence)**:
   - 색상 조화(톤온톤, 보색 등) 계산 및 기온 적합도 산출 알고리즘을 모바일 앱(Dart) 내부에서 직접 수행합니다.
   - 네트워크 연결이 끊기거나 오프라인 상태에서도 0.01초 만에 옷장 코디 추천이 가능합니다.
4. **날씨 연동 및 API Key 보안 프록시**:
   - 백엔드는 외부 기상 API(OpenWeatherMap)의 API Key 노출을 방지하고 동일 지역 호출을 캐싱하는 가벼운 프록시 역할을 수행합니다.

---

## 3. 주요 데이터 파이프라인

### 3.1. 의류 사진 등록 및 AI 특징 추출 파이프라인
1. **사진 촬영/선택 (모바일)**: 카메라 또는 갤러리에서 옷 사진 선택
2. **무상태 AI 분석 요청**: `POST /api/v1/ai/segment-and-tag`
   - 모바일이 촬영 원본 이미지를 FastAPI AI 워커로 전송
   - 백엔드 `rembg`가 3초 이내에 배경을 투명 PNG로 분리
   - 투명 픽셀을 제외한 옷 영역의 K-Means 클러스터링으로 대표 색상(Hex, 색상명) 및 1차 카테고리 추출
   - 백엔드는 분리된 PNG 바이너리와 분석 메타데이터를 모바일로 반환하고 서버 메모리에서 즉시 해제
3. **로컬 영구 저장 (모바일)**:
   - 모바일 앱이 원본 사진과 누끼 PNG를 앱 샌드박스 폴더(`app_flutter/clothes/`)에 로컬 저장
   - 추출된 속성을 화면에 표시하여 사용자 확인/수정 후 **모바일 SQLite DB (`clothes` 테이블)**에 즉시 INSERT

### 3.2. 날씨 기반 코디 추천 및 OOTD 아카이빙 파이프라인
1. **위치 기반 실시간 날씨 수집**: 모바일 GPS로 획득한 위/경도를 전달하여 실시간 기온 및 한국형 8대 기온 브라켓 정보 수신 (캐시 활용)
2. **온디바이스 추천 엔진 실행 (모바일 로컬)**:
   - 모바일 내부 SQLite에서 사용자의 보유 의류 목록 로드
   - 현재 기온 브라켓에 맞는 계절감 의류 1차 필터링
   - Dart 기반 색상환 HSL 매트릭스로 상의-하의-아우터 간 색상 조화도 계산
   - 복합 스코어링 후 홈 화면에 즉시 추천 결과 렌더링
3. **OOTD 코디 캔버스 아카이빙**:
   - 사용자가 캔버스에서 옷을 배치하고 저장 시, **현재 기온/날씨 정보가 코디 세트와 함께 모바일 로컬 SQLite (`outfits`, `outfit_weather`)에 영구 박제**됨

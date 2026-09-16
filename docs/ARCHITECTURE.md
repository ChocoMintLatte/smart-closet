# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 아키텍처

## 1. 전체 시스템 구성도

```mermaid
flowchart TD
    subgraph MobileClient [Mobile Client - Flutter]
        UI[UI Screens: 옷장, 카메라, 코디 캔버스, 날씨 뷰어]
        Providers[Riverpod State Management]
        Sensors[GPS / Camera / ImagePicker]
        APIClient[Dio / HTTP API Client]
        
        UI <--> Providers
        Sensors --> Providers
        Providers <--> APIClient
    end

    subgraph BackendGateway [FastAPI Backend Service]
        Router[API Gateway / Router]
        Auth[JWT & OAuth2 Authentication]
        
        subgraph Services [Business & AI Services]
            RemBgService[배경 제거: rembg / U-Net]
            VisionTagger[의류 속성 감지: VLM / Fashion CLIP]
            RecEngine[코디 추천 엔진: 색상 조화 & 온도 매칭]
            WeatherSvc[날씨 서비스: OpenWeatherMap / 기상청]
            StorageSvc[스토리지 매니저: Local / S3]
        end
        
        Router --> Auth
        Router --> Services
    end

    subgraph External [외부 서비스]
        WeatherAPI[OpenWeatherMap / 기상청 단기예보 API]
        S3Storage[AWS S3 / Supabase Storage]
    end

    subgraph Database [데이터 저장소]
        PostgreSQL[(PostgreSQL 15)]
    end

    APIClient <-->|REST API / JSON| Router
    WeatherSvc <-->|HTTP Request| WeatherAPI
    StorageSvc <-->|Upload / Download| S3Storage
    BackendGateway <-->|SQLAlchemy ORM| PostgreSQL
```

## 2. 주요 데이터 파이프라인

### 2.1. 의류 사진 등록 및 AI 특징 추출 파이프라인
1. **사진 촬영/업로드**: 모바일 클라이언트에서 의류 사진 촬영 또는 갤러리 선택
2. **배경 제거 (누끼 분리)**: `POST /api/v1/clothes/upload-image`
   - `rembg` (U-Net 기반 경량화 모델)를 통과하여 배경이 투명한 PNG 생성
   - 원본 사진 및 배경 제거 사진을 스토리지에 저장
3. **의류 속성 자동 감지**:
   - VLM / 규칙 기반 컬러 분석을 통해 카테고리(상의/하의/아우터 등), 대표 색상(RGB/Hex/색상군), 계절감, 패턴 1차 추출
4. **사용자 확인 및 최종 등록**:
   - 클라이언트 화면에 감지된 속성 표시, 사용자가 필요시 수정 후 최종 DB 저장 (`POST /api/v1/clothes`)

### 2.2. 날씨 기반 코디 추천 파이프라인
1. **위치 기반 날씨 수집**: 모바일에서 획득한 위도/경도를 서버로 전달
2. **체감온도 및 기온 브라켓 분류**:
   - 4℃ 단위 기온 구간 (예: 28℃ 이상, 23~27℃, 20~22℃, 17~19℃, 12~16℃, 9~11℃, 5~8℃, 4℃ 이하)
   - 기상 조건(맑음, 비, 눈, 바람) 결합
3. **추천 알고리즘 수행**:
   - 1차 필터링: 현재 기온 구간 및 날씨에 적합한 의류 필터링
   - 2차 매칭: 사용자가 선택한 기준 옷(예: 셔츠) 또는 기본 상의를 바탕으로 하의/아우터와의 색상 조화(톤온톤, 보색, 유사색 매트릭스) 계산
   - 3차 스코어링: 계절 적합도(40%) + 색상 조화도(40%) + 최근 착용 만족도/빈도(20%)를 합산하여 상위 코디 세트 반환

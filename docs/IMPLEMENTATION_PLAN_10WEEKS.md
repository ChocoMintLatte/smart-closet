# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템: 10주 구현 계획서 (WBS)

## 1. 프로젝트 개요 및 목표

### 1.1. 프로젝트 개요
- **프로젝트명**: 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 (Smart Closet & Weather Outfit)
- **개발 기간**: 총 10주 (Week 1 ~ Week 10)
- **핵심 목표**:
  1. 스마트폰 촬영 사진으로부터 의류 영역을 정밀하게 추출(`rembg`)하고 속성(카테고리, 색상, 계절감)을 자동 태깅하는 디지털 옷장 구축
  2. 실시간 기상 데이터(기온, 체감온도, 강수 등)와 연동하여 착용 기록(OOTD)을 아카이빙하는 모바일 캔버스 인터페이스 개발
  3. 기온 구간 매칭(8대 온도 브라켓) 및 색상 조화 알고리즘 기반의 지능형 데일리 코디 추천 엔진 완성
  4. Flutter 크로스플랫폼 모바일 앱과 FastAPI 비동기 백엔드를 결합한 안정적이고 확장성 높은 풀스택 프로덕션 레벨 서비스 구현

### 1.2. 기술 스택
- **Mobile Client**: Flutter 3.x (Dart), flutter_riverpod, Dio, Camera, ImagePicker, Geolocator
- **Backend Service**: Python 3.10+, FastAPI, SQLAlchemy 2.0 (Async), Pydantic v2, Uvicorn, Alembic
- **AI / Computer Vision**: rembg (U-Net BiRefNet), OpenCV, Pillow, ColorThief / K-Means 클러스터링
- **Database & Storage**: PostgreSQL 15, Local/S3 Image Storage
- **External API & DevOps**: OpenWeatherMap / 기상청 단기예보 API, Docker, Docker Compose

---

## 2. 10주차 마일스톤 및 로드맵 요약

```mermaid
gantt
    title Smart Closet 10주 구현 로드맵
    dateFormat  YYYY-MM-DD
    axisFormat  W%W
    
    section Phase 1 기획 및 인프라
    W1 요구사항 정의 및 아키텍처 설계     :active, p1_1, 2026-09-21, 7d
    W2 개발환경 구축 및 베이스라인 세팅    :p1_2, after p1_1, 7d
    
    section Phase 2 백엔드 및 AI 파이프라인
    W3 인증 및 의류 CRUD/스토리지 개발    :p2_1, after p1_2, 7d
    W4 AI 배경제거 및 의류 속성추출 엔진    :p2_2, after p2_1, 7d
    
    section Phase 3 날씨 및 추천 엔진
    W5 실시간 날씨 연동 및 OOTD 아카이빙 :p3_1, after p2_2, 7d
    W6 색상조화 및 복합 추천 알고리즘 구현 :p3_2, after p3_1, 7d
    
    section Phase 4 모바일 앱(Flutter) 개발
    W7 모바일 코어 UI (옷장/촬영/속성보정) :p4_1, after p3_2, 7d
    W8 코디 캔버스 & 날씨 맞춤 뷰어 구현   :p4_2, after p4_1, 7d
    
    section Phase 5 통합, 최적화 및 배포
    W9 E2E 전구간 통합 및 성능 최적화      :p5_1, after p4_2, 7d
    W10 종합 QA, 문서화 및 최종 릴리즈     :p5_2, after p5_1, 7d
```

| 주차 | 단계(Phase) | 핵심 마일스톤 (Milestone) | 주요 산출물 |
|:---:|:---|:---|:---|
| **1주차** | 기획 & 설계 | 요구사항 명세, DB 모델링, REST API 스펙 정의 | 기능요구서, ERD v1.0, API 명세서 |
| **2주차** | 환경 구축 | Docker 인프라 구축, FastAPI & Flutter 기본 아키텍처 수립 | Docker Compose, Backend/Mobile 스켈레톤 |
| **3주차** | 코어 백엔드 | JWT 인증 및 의류(Clothes) 엔티티 CRUD, 이미지 스토리지 연동 | 인증/의류 REST API, DB 마이그레이션 |
| **4주차** | AI 파이프라인 | `rembg` 배경 제거 및 K-Means 대표 색상/속성 자동 태깅 엔진 구현 | 누끼 처리 파이프라인, AI 속성 분석 API |
| **5주차** | 날씨 & 코디 아카이브 | 기상 API 연동, 기온 브라켓 분류기, OOTD 코디 저장/조회 API | 날씨 서비스 모듈, 코디 아카이브 API |
| **6주차** | 코디 추천 엔진 | 색상 조화 매트릭스 및 계절/온도/만족도 가중치 추천 알고리즘 완성 | 추천 엔진 모듈, 맞춤 추천 API 2종 |
| **7주차** | 모바일 코어 UI | 대시보드 홈, 옷장 카탈로그 그리드, 카메라 촬영 & AI 등록 플로우 | 옷장 화면, 촬영/속성 보정 화면 |
| **8주차** | 모바일 코디 캔버스 | 드래그&드롭 코디 캔버스, 실시간 날씨 연동 저장, 날씨 뷰어 완성 | 코디 캔버스 UI, 날씨 맞춤 코디 화면 |
| **9주차** | E2E 통합 & 최적화 | 모바일-서버 전구간 통신 연동, 이미지 처리 캐싱, 비동기 렌더링 개선 | 통합 테스트 리포트, 성능 개선 패치 |
| **10주차** | QA & 배포 | 종합 시나리오 테스트, 도커 프로덕션 배포 구성, 최종 문서화/시연 | v1.0.0 태깅, 최종 보고서, 시연 데모 |

---

## 3. 주차별 상세 구현 계획 (Week 1 ~ Week 10)

### [1주차] 요구사항 정의, 서비스 기획 및 시스템 아키텍처 설계
- **주간 목표**: 스마트 클로젯의 핵심 가치 정의 및 전체 데이터 모델/시스템 아키텍처 확정
- **세부 개발 내용**:
  1. **요구사항 분석 및 유저 시나리오 도출**:
     - 사용자 관점의 핵심 플로우 정의: 의류 촬영 -> 배경 제거 확인 -> 속성 태깅 -> 옷장 분류 -> 코디 조합 -> 날씨 기록 -> 추천 받기
     - 기능적 요구사항(FR) 및 비기능적 요구사항(NFR, 예: 누끼 처리 3초 이내, 오프라인 UI 반응성 등) 도출
  2. **데이터베이스 모델링 및 ERD v1.0 확정**:
     - `users`, `clothes`, `outfits`, `outfit_clothes`, `outfit_weather` 테이블 릴레이션 및 인덱스 설계
     - 다대다(N:M) 코디-의류 관계 매핑 및 레이어 역할(`layer_role`, `z_index`) 정의
  3. **RESTful API 규격 초안 작성**:
     - Auth, Clothes, Outfits, Weather, Recommendations 총 5대 도메인 13개 엔드포인트 명세화
- **주요 산출물**:
  - `docs/ARCHITECTURE.md` (시스템 구성도 및 데이터 플로우)
  - `docs/ERD.md` (Mermaid 기반 DB 모델링)
  - `docs/API_SPEC.md` (OpenAPI 규격서)
- **완료 기준 (DoD)**: 팀 내 요구사항 리뷰 완료 및 DB 스키마/API 명세 상호 합의 완료

---

### [2주차] 개발 환경 구축, 인프라 셋업 및 공통 베이스라인 구성
- **주간 목표**: Docker 기반 로컬 인프라 구축 및 FastAPI/Flutter 프로젝트 기초 프레임워크 셋업
- **세부 개발 내용**:
  1. **인프라 및 컨테이너 환경 구성**:
     - `docker-compose.yml`을 활용하여 PostgreSQL 15 및 FastAPI 컨테이너 구성
     - 개발용 로컬 SQLite 및 프로덕션 PostgreSQL 듀얼 드라이버 지원 구조 마련
  2. **FastAPI 백엔드 보일러플레이트 구축**:
     - SQLAlchemy 2.0 Async Session 라이프사이클 관리 (`lifespan`)
     - Pydantic Settings 기반 중앙 집중식 환경 변수(`config.py`) 관리
     - CORS, 전역 예외 처리기, 정적 업로드 디렉터리(`uploads/`) 자동 생성 로직 세팅
  3. **Flutter 클라이언트 프로젝트 구조화**:
     - Riverpod 기반 상태 관리 패턴 및 레이어드 아키텍처(`core`, `models`, `providers`, `screens`, `widgets`) 셋업
     - 공통 테마(Color System, Typography) 및 Dio HTTP 클라이언트 싱글톤 구성
- **주요 산출물**:
  - `docker-compose.yml` (정상 구동 검증 완료)
  - 백엔드 진입점 (`backend/app/main.py`) 및 헬스체크 (`/health`) 엔드포인트
  - 모바일 라우팅 및 탭 네비게이션 스켈레톤
- **완료 기준 (DoD)**: `docker-compose up` 명령어로 백엔드와 DB가 에러 없이 기동되고, 모바일 앱이 에뮬레이터에서 정상 실행됨

---

### [3주차] 인증(Auth) 및 의류(Clothes) CRUD & 스토리지 파이프라인
- **주간 목표**: 사용자 인증 체계 완성 및 의류 데이터 등록/수정/삭제/필터링 REST API 개발
- **세부 개발 내용**:
  1. **사용자 인증 & 인가 (Security & JWT)**:
     - `passlib[bcrypt]`를 활용한 비밀번호 해싱 및 검증
     - `python-jose` 기반 Access Token 발급 및 OAuth2 Bearer 인증 디펜던시 (`get_current_user`)
     - 회원가입(`POST /auth/register`), 로그인(`POST /auth/login`), 내 정보 조회(`GET /auth/me`)
  2. **의류 메타데이터 CRUD API**:
     - 의류 등록(`POST /clothes`), 상세 조회, 수정(`PUT /clothes/{id}`), 삭제(`DELETE /clothes/{id}`)
     - 카테고리(상의/하의/아우터/신발 등), 계절(봄/여름/가을/겨울), 대표 색상 다중 쿼리 필터링 구현
  3. **미디어 파일 스토리지 매니저 구축**:
     - UUID 기반 파일명 난수화 및 로컬 정적 디렉터리(`uploads/`) 저장/다운로드 서비스 구현
     - 향후 S3 확장이 용이하도록 스토리지 추상화 인터페이스(`StorageService`) 설계
- **주요 산출물**:
  - `backend/app/core/security.py`, `backend/app/api/v1/endpoints/auth.py`
  - `backend/app/api/v1/endpoints/clothes.py`, `backend/app/services/storage.py`
- **완료 기준 (DoD)**: Swagger UI에서 회원가입 -> 로그인 -> 의류 등록 -> 필터 조회가 정상 동작하고 pytest 통과

---

### [4주차] AI 배경 제거(누끼 분리) 및 의류 속성 추출 파이프라인 구축
- **주간 목표**: 의류 사진에서 배경을 깔끔하게 제거하고 색상/속성을 자동 감지하는 AI 파이프라인 완성
- **세부 개발 내용**:
  1. **AI 배경 제거(Background Removal) 엔진**:
     - `rembg` (U-Net 기반 u2net/birefnet 모델) 세션 캐싱 및 비동기 처리 파이프라인 구현
     - 투명 PNG 알파 채널 보존 및 자동 트리밍(Crop & Centering) 알고리즘 적용
  2. **의류 대표 색상 및 특징 자동 추출 (Computer Vision)**:
     - 투명 픽셀을 제외한 유효 의류 영역 픽셀만 마스킹하여 K-Means 클러스터링 수행
     - 대표 색상(RGB/Hex) 및 12대 기본 컬러군(블랙, 화이트, 네이비, 베이지, 레드 등) 매핑
     - 휴리스틱/VLM 기반 카테고리(반팔, 긴팔, 슬랙스 등) 및 계절감 기본 추론 로직 구축
  3. **이미지 처리 원스톱 API 완성**:
     - `POST /api/v1/clothes/upload-image`: 이미지 수신 -> 누끼 제거 -> 속성 분석 -> 임시 파일 URL 반환
- **주요 산출물**:
  - `backend/app/services/background_removal.py`
  - `backend/app/services/vision_tagger.py`
  - 의류 이미지 업로드 및 AI 분석 엔드포인트
- **완료 기준 (DoD)**: 스마트폰 촬영 사진 업로드 시 3초 이내에 배경이 투명한 PNG와 대표 색상 코드가 JSON으로 반환됨

---

### [5주차] 실시간 날씨 데이터 연동 및 코디(OOTD) 아카이빙 시스템
- **주간 목표**: 기상청/OpenWeatherMap API 연동과 착용 날씨를 동기화하는 코디 세트 아카이빙 기능 구현
- **세부 개발 내용**:
  1. **실시간 기상 정보 조회 서비스**:
     - 위도/경도 기반 OpenWeatherMap OneCall 또는 기상청 단기예보 API 클라이언트 구현
     - 외부 API 호출 제한을 방지하기 위한 캐싱 레이어(위치 반경 5km, 1시간 유효) 구성
     - 한국 기후에 맞춘 **8대 기온 브라켓 분류기** 구현:
       - 28℃ 이상, 23~27℃, 20~22℃, 17~19℃, 12~16℃, 9~11℃, 5~8℃, 4℃ 이하
  2. **코디 세트(Outfit) 아카이빙 API**:
     - 코디 생성(`POST /outfits`): 여러 의류 ID와 레이어 역할(`top`, `bottom`, `outer` 등), z-index 매핑
     - 코디 착용 날씨(`outfit_weather`) 자동 기록 (기온, 체감온도, 날씨 상태, 습도)
     - 코디 상세 조회 시 포함된 의류의 투명 누끼 이미지 및 날씨 카드 함께 응답
  3. **날씨 맞춤 코디 조회 엔드포인트**:
     - 현재 기온과 유사한(±3℃) 과거 착용 코디 세트 목록 반환 (`GET /weather/matching-outfits`)
- **주요 산출물**:
  - `backend/app/services/weather_service.py`
  - `backend/app/api/v1/endpoints/outfits.py`, `backend/app/api/v1/endpoints/weather.py`
- **완료 기준 (DoD)**: 코디 생성 시 당일 날씨 데이터가 함께 트랜잭션으로 저장되고, 특정 기온 구간의 과거 코디가 정확히 필터링됨

---

### [6주차] 색상 조화 및 복합 가중치 코디 추천 엔진 개발
- **주간 목표**: 색상환 이론과 기온 적합도를 결합한 지능형 데일리 코디 추천 알고리즘 완성
- **세부 개발 내용**:
  1. **색상 조화 매트릭스 (Color Harmony Matrix)**:
     - HSL 색공간 변환 및 각도 차이 기반 조화 규칙 정의:
       - 톤온톤(Tone-on-tone), 보색(Complementary), 유사색(Analogous)
       - 모노크롬(Monochrome) 및 무채색(블랙/화이트/그레이/베이지) 매칭 가산점 부여
  2. **멀티 팩터 추천 스코어링 수식 구현**:
     $$\text{Total Score} = 0.4 \times S_{weather} + 0.4 \times S_{color} + 0.2 \times S_{user}$$
     - $S_{weather}$: 현재 기온 브라켓 및 계절 일치 점수 (0~100)
     - $S_{color}$: 상의-하의-아우터 간 색상 조화도 매트릭스 점수 (0~100)
     - $S_{user}$: 최근 14일 미착용 가산점(다양성 확보) 및 과거 사용자 평점(1~5점) 반영
  3. **추천 API 2종 개발**:
     - `POST /recommendations/today`: 오늘의 날씨에 가장 적합한 풀착장 조합 Top 3 추천
     - `POST /recommendations/pair`: 사용자가 선택한 특정 옷(예: 아우터)에 가장 잘 어울리는 상/하의 조합 제안
     - Cold Start 방지: 옷장에 등록된 의류 수가 적을 때 기본 단색 매칭 폴백 로직 내장
- **주요 산출물**:
  - `backend/app/services/recommendation_engine.py`
  - `backend/app/api/v1/endpoints/recommendations.py`
  - 추천 점수 산출 단위 테스트 코드 (`tests/test_recommendation.py`)
- **완료 기준 (DoD)**: 테스트 의류 데이터 15벌 입력 시, 기온 및 색상 조화도 기준 점수가 가장 높은 조합이 1순위로 산출됨

---

### [7주차] 모바일 클라이언트 코어 UI (홈, 디지털 옷장, AI 등록)
- **주간 목표**: Flutter 기반 대시보드 홈, 반응형 옷장 뷰, 카메라 촬영 및 AI 속성 등록 플로우 완성
- **세부 개발 내용**:
  1. **대시보드 홈 화면 (`HomeScreen`)**:
     - 현재 위치 기반 날씨 카드 위젯 (기온, 체감온도, 날씨 아이콘, 옷차림 가이드 텍스트)
     - 오늘의 날씨 추천 코디 미리보기 캐러셀 카드
     - 옷장 요약 통계 (총 등록 의류 수, 최근 등록 아이템)
  2. **디지털 옷장 카탈로그 화면 (`ClosetScreen`)**:
     - 상단 카테고리 탭 (전체, 상의, 하의, 아우터, 신발, 액세서리)
     - 계절/색상 칩 필터 및 검색 바
     - `flutter_staggered_grid_view`를 활용한 핀터레스트 스타일 반응형 카드 그리드
  3. **카메라 촬영 및 AI 속성 등록 화면 (`ClothesAddScreen`)**:
     - `image_picker` / `camera` 연동을 통한 카메라 촬영 및 갤러리 선택
     - 업로드 즉시 배경 제거 프로그레스 인디케이터 표시
     - 추출된 투명 누끼 이미지 프리뷰 및 자동 추출된 속성(카테고리, 대표색상, 계절) 원클릭 수정 폼
- **주요 산출물**:
  - `mobile/lib/screens/home_screen.dart`
  - `mobile/lib/screens/closet_screen.dart`
  - `mobile/lib/screens/clothes_add_screen.dart`
  - Riverpod 옷장 상태 프로바이더 (`clothes_provider.dart`)
- **완료 기준 (DoD)**: 실제 모바일 기기/에뮬레이터에서 옷 사진을 촬영하여 누끼 분리 결과를 확인하고 옷장에 등록/조회 가능

---

### [8주차] 모바일 코디 캔버스(OOTD) & 날씨 맞춤 뷰어 구현
- **주간 목표**: 자유롭게 옷을 조합하는 드래그&드롭 코디 캔버스와 기온별 과거 코디 뷰어 구현
- **세부 개발 내용**:
  1. **인터랙티브 OOTD 코디 캔버스 (`OutfitCanvasScreen`)**:
     - 내 옷장에서 옷을 선택하여 캔버스 위로 불러오기 (상의, 하의, 아우터, 신발 레이어링)
     - `Positioned` / `GestureDetector`를 활용한 아이템 위치 이동 및 크기 조절
     - 레이어 깊이(`z-index`) 순서 제어 (아우터가 상의 위로 오도록 정렬)
     - 캔버스 캡처 또는 합성 메타데이터 저장 플로우
  2. **착용 기록 및 날씨 동기화 모달**:
     - 저장 시 모바일 GPS 위치로부터 현재 날씨 자동 페칭
     - 코디 이름, 만족도 별점(1~5점), 메모 입력 후 서버 저장
  3. **날씨 맞춤형 코디 뷰어 화면 (`WeatherOutfitScreen`)**:
     - 현재 기온과 일치하는 과거 내 코디 카드 리스트 렌더링
     - 기온 조절 슬라이더(예: "만약 내일 15℃라면?")를 통한 가상 날씨별 코디 탐색 기능
     - 추천 코디 세트를 바로 코디 캔버스로 불러와 재구성하는 버튼 연동
- **주요 산출물**:
  - `mobile/lib/screens/outfit_canvas_screen.dart`
  - `mobile/lib/screens/weather_outfit_screen.dart`
  - 코디 상태 프로바이더 (`outfit_provider.dart`, `weather_provider.dart`)
- **완료 기준 (DoD)**: 캔버스 상에서 옷들을 배치하고 오늘의 날씨와 함께 코디 세트로 저장되며, 날씨 뷰어에서 확인 가능

---

### [9주차] E2E 전구간 시스템 통합, 성능 최적화 및 네트워크 예외 처리
- **주간 목표**: 모바일 앱과 백엔드 간 전구간(End-to-End) 연동 검증 및 사용자 체감 성능 최적화
- **세부 개발 내용**:
  1. **전구간 E2E 데이터 플로우 검증**:
     - 인증 토큰 만료 시 자동 로그아웃 및 토큰 재발급 핸들러 점검
     - 모바일 사진 업로드부터 추천 엔진 연산, 캔버스 렌더링까지 전 사이클 테스트
  2. **백엔드 AI 및 이미지 처리 성능 최적화**:
     - `rembg` 추론 처리 시 스레드 풀 격리 및 메모리 릭(Memory Leak) 방지
     - 썸네일(WebP/JPEG) 리사이징 파이프라인 추가를 통한 모바일 목록 렌더링 대역폭 70% 절감
  3. **모바일 앱 성능 및 반응성 개선**:
     - `cached_network_image` 패키지를 통한 투명 PNG 메모리/디스크 캐싱 적용
     - 네트워크 오프라인 상태 대응 및 Dio 타임아웃/재시도 정책 적용
     - 다크 모드 및 다양한 모바일 화면비(iOS/Android) 레이아웃 오버플로우 검증
- **주요 산출물**:
  - E2E 통합 테스트 시나리오 및 실행 결과 리포트
  - 이미지 썸네일 캐싱 모듈 및 최적화된 모바일 렌더링 코드
- **완료 기준 (DoD)**: 의류 50벌 목록 스크롤 시 60fps 유지, 이미지 업로드/배경제거 전과정 3초 미만 완료

---

### [10주차] 종합 QA, 보안 점검, 프로덕션 배포 및 최종 산출물 완성
- **주간 목표**: 종합 테스트 및 취약점 점검을 거쳐 프로덕션 환경에 배포하고 프로젝트 완료 산출물 납품
- **세부 개발 내용**:
  1. **종합 테스트(QA) 및 코드 품질 점검**:
     - 백엔드 pytest 단위/통합 테스트 커버리지 80% 이상 달성
     - Flutter `flutter analyze` 린트 경고 0건 및 위젯 렌더링 테스트 수행
     - 비정상 입력(손상된 이미지, 지원하지 않는 형식, 극단적인 기온 값 등) 예외 처리 점검
  2. **보안 및 환경 설정 점검**:
     - `.env` 시크릿 키(JWT SECRET, API KEY) 분리 및 하드코딩 제거 점검
     - API 레이트 리미트(Rate Limit) 및 CORS 정책 최종 점검
  3. **프로덕션 배포 파이프라인 구성**:
     - Docker Compose 프로덕션 환경 파일(`docker-compose.prod.yml`) 세팅
     - Nginx 리버스 프록시 및 SSL/TLS 인증서 연동 구성
     - 모바일 앱 릴리즈 빌드 (`flutter build apk / appbundle / ipa`)
  4. **문서화 및 프로젝트 마무리**:
     - 최종 API 명세서, 시스템 관리자 가이드, 사용자 매뉴얼 최신화
     - 최종 시연 영상 및 발표 자료(PPT) 제작
- **주요 산출물**:
  - v1.0.0 깃허브 태깅 및 릴리즈 바이너리
  - 최종 완료 보고서 및 시스템 운영 가이드
- **완료 기준 (DoD)**: 모든 기능이 프로덕션 도커 환경에서 결함 없이 시연 가능하며, 10주간의 마일스톤 산출물이 모두 완비됨

---

## 4. 역할 분담 매트릭스 (RACI & WBS)

| 작업 영역 (Domain) | 1~2주차 (설계/기반) | 3~4주차 (코어/AI) | 5~6주차 (날씨/추천) | 7~8주차 (모바일UI) | 9~10주차 (통합/배포) |
|:---|:---|:---|:---|:---|:---|
| **백엔드 (Backend)** | DB 스키마 & API 라우터 설계, 환경 세팅 | JWT Auth, 의류 CRUD, 스토리지 파이프라인 | 날씨 API 연동, 기온 브라켓 분류, OOTD API | API 피드백 반영, 성능 모니터링 | pytest 작성, Nginx/Docker 배포, 보안 점검 |
| **AI / 알고리즘** | 누끼/속성추출 오픈소스 조사 및 벤치마킹 | rembg 모델 서빙 최적화, K-Means 색상 추출 | 색상 조화 매트릭스 설계, 추천 스코어링 수식 | 추천 결과 다양성 튜닝, Cold-Start 예외 처리 | AI 추론 메모리 최적화, 알고리즘 검증서 작성 |
| **모바일 (Flutter)** | UI 와이어프레임 설계, Riverpod 구조 셋업 | Dio API 통신 모듈, 모델 직렬화(JSON) | 위치 권한(GPS), 날씨 위젯 컴포넌트 | 홈/옷장/등록 화면 구현, 코디 캔버스 UI 개발 | 모바일 캐싱 적용, 반응형 검증, 앱 릴리즈 빌드 |
| **기획 & QA (PM/DevOps)** | 요구사항 정의서, 유저 스토리, WBS 관리 | 주간 스프린트 회고, API 스펙 정합성 검증 | 추천 퀄리티 필드 테스트, 기상 예외 데이터 점검 | 사용자 사용성 테스트(UT), UX 플로우 개선 | 종합 E2E 테스트, 매뉴얼 작성, 최종 발표 준비 |

---

## 5. 핵심 리스크 관리 방안 (Risk Mitigation)

| 위험 요소 (Risk) | 영향도 | 발생 가능성 | 대응 전략 및 완화 방안 (Mitigation Strategy) |
|:---|:---:|:---:|:---|
| **1. AI 누끼 분리 서버 부하 및 메모리 병목** | 상 (High) | 중 (Mid) | - `rembg` 세션을 서버 기동 시 싱글톤으로 사전 로딩 (`lifespan`)<br>- 업로드 즉시 Pillow로 최대 1080px 리사이징 후 추론 실행<br>- 동시 요청 수 제어를 위해 비동기 Semaphore 적용 |
| **2. OpenWeatherMap API 호출 수 제한 (Rate Limit)** | 중 (Mid) | 상 (High) | - 동일 사용자/동일 좌표(반경 5km)에 대해 1시간 동안 인메모리/Redis 캐싱<br>- API 장애 시 최근 날씨 데이터 또는 기본 계절 평균 기온으로 안전하게 폴백(Fallback) |
| **3. 옷장 데이터 부족 시 추천 한계 (Cold Start)** | 중 (Mid) | 상 (High) | - 사용자 등록 의류가 3벌 미만일 경우, '기본 아이템(흰 티, 청바지 등)' 가상 프리셋 제안<br>- 점수 산출 불가 시 카테고리별 무작위 1벌 매칭 및 '옷을 더 등록해보세요' 가이드 툴팁 제공 |
| **4. 코디 캔버스 다중 이미지 렌더링 메모리 누수** | 중 (Mid) | 중 (Mid) | - 투명 PNG 고해상도 원본 대신 모바일 화면용으로 다운샘플링된 캔버스 전용 이미지 사용<br>- `RepaintBoundary`를 활용하여 불필요한 전체 캔버스 리드로잉(Re-drawing) 차단 |
| **5. 일정 지연 (Schedule Slip)** | 상 (High) | 중 (Mid) | - 6주차 종료 시점에 1차 미니 데모(핵심 기능 동작)를 진행하여 일정 중간 점검<br>- 우선순위 기반 Scope 관리: 필수 기능(Must-have: 누끼/옷장/추천) 우선 완성 후 부가 기능(Nice-to-have: 정밀 회전, 소셜 공유) 후순위 배치 |

---

## 6. 최종 산출물 체크리스트 (Verification & Deliverables)

- [ ] **소스 코드 저장소 (Git Repository)**
  - 클린 아키텍처 기반의 FastAPI 백엔드 (`/backend`)
  - Riverpod 상태 관리 기반의 Flutter 앱 (`/mobile`)
  - 컨테이너 오케스트레이션 구성 파일 (`docker-compose.yml`)
- [ ] **설계 및 개발 문서**
  - 시스템 아키텍처 명세서 (`docs/ARCHITECTURE.md`)
  - 데이터베이스 ERD 명세서 (`docs/ERD.md`)
  - RESTful API 명세서 (`docs/API_SPEC.md`)
  - 10주 구현 계획서 및 WBS (`docs/IMPLEMENTATION_PLAN_10WEEKS.md`)
- [ ] **테스트 및 품질 리포트**
  - 백엔드 pytest 테스트 결과 및 커버리지 보고서
  - 모바일 통합 시나리오 테스트 체크리스트
- [ ] **최종 배포 및 발표 산출물**
  - Android APK / iOS 빌드 산출물
  - 시연 영상 (핵심 시나리오 5분 데모)
  - 최종 프로젝트 결과 발표 자료 (PPT)

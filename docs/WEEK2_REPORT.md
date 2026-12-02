# [2주차 결과 보고서] 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템

- **작성일자**: 2026-09-30
- **해당 주차**: 2주차 (개발 환경 구축, Docker AI 인프라 및 Flutter 로컬 DB 베이스라인)
- **작성자**: 개발팀
- **프로젝트명**: Smart Closet & Weather Outfit (하이브리드 로컬 스마트 옷장)
- **문서 상태**: ✅ **완료 (Approved)**

---

## 1. 주간 목표 및 개요

### 1.1. 2주차 목표 (Week 2 Goal)
- 무상태(Stateless) AI 비전 워커 컨테이너화 및 경량 백엔드 런타임 확립
- 개발자/사용자가 로컬에서 직접 검증 가능한 Python 3.10(`uv`) 및 Flutter SDK 개발 환경 구축
- Flutter 모바일 앱의 SQLite(`sqflite`) 기반 로컬 데이터베이스 베이스라인 구축
- 앱 샌드박스 내부 의류 이미지 보관소(`LocalFileManager`) 및 파일 관리 체계 수립
- 모바일과 AI 워커 간 비동기 통신을 위한 Dio 네트워크 클라이언트(`ApiService`) 리팩토링
- **사용자가 브라우저 및 터미널에서 즉시 검증할 수 있는 대화형 테스트 대시보드 및 원클릭 테스트 실행기 제공**

### 1.2. 주간 진행 요약
2주차에서는 1주차에 피벗된 **하이브리드 반 로컬(Hybrid Local-First) 아키텍처**를 실제 구동 가능한 코드로 실체화하는 기반 작업을 성공적으로 완료했습니다.
1. **백엔드 무상태 AI 워커**: 무거운 PostgreSQL 의존성을 제거하고 경량 단일 서비스로 개편하였으며, 딥러닝 런타임(`onnxruntime`)과 U-Net 비전 모델(`rembg`) 로딩을 완료했습니다.
2. **모바일 로컬 DB & 샌드박스**: ERD v2.0 DDL 기준의 4대 테이블(`clothes`, `outfits`, `outfit_clothes`, `outfit_weather`) 자동 생성 및 외래키 CASCADE 연계를 보장하는 `DatabaseHelper`와 이미지 격리 보관소 `LocalFileManager`를 구축했습니다.
3. **로컬 개발 도구 체계 완성**: `uv`를 통한 초고속 Python 환경 구성과 함께, PC 로컬에 **Flutter SDK v3.47.5**를 설치하고 사용자 `PATH`에 등록하여 모바일 단위 테스트까지 즉시 구동할 수 있도록 했습니다.
4. **대화형 검증 환경 제공**: 웹 브라우저 기반의 **실시간 비주얼 테스트 대시보드(`http://localhost:8000/dashboard`)**와 윈도우 원클릭 배치 실행기(`run_tests.bat`)를 구축하여 사용자가 직접 테스트와 DB 데이터를 눈으로 검증할 수 있도록 완성했습니다.

---

## 2. 주간 주요 구현 내용 (Technical Implementation)

```mermaid
flowchart TD
    subgraph LocalTestEnv [사용자 로컬 테스트 환경 (User Verification)]
        WebDash["웹 비주얼 대시보드 (/dashboard)"]
        BatchRunner["원클릭 실행기 (run_tests.bat)"]
        VerifyScript["DB 검증 스크립트 (verify_local_db.py)"]
    end

    subgraph MobileClient [Flutter Mobile Client]
        AppLaunch[앱 시작 main.dart] --> InitDB[DatabaseHelper: SQLite 테이블 및 외래키 활성화]
        AppLaunch --> InitStorage[LocalFileManager: clothes/ 샌드박스 디렉터리 보장]
        
        subgraph StorageLayer [로컬 영속성 계층]
            LocalDB[(smart_closet.db: 4대 테이블)]
            SandboxDir[/app_flutter/clothes/ 사진 파일/]
        end
        
        InitDB --> LocalDB
        InitStorage --> SandboxDir
        ApiClient[ApiService: Dio Client]
    end

    subgraph BackendWorker [FastAPI Stateless Worker]
        DockerComp[docker-compose.yml: 단일 컨테이너] --> FastApiApp[main.py v2.0]
        FastApiApp --> AIRouter[POST /api/v1/ai/segment-and-tag]
        FastApiApp --> RembgRouter[POST /api/v1/ai/remove-bg]
        FastApiApp --> DashRouter[GET /dashboard & Test APIs]
        FastApiApp --> Health[GET /health]
    end

    ApiClient <==>|AI 누끼 및 속성 분석 요청| FastApiApp
    WebDash -.->|실시간 테스트 실행 & DB 조회| DashRouter
    BatchRunner -.->|백엔드 8종 + DB + 모바일 테스트 일괄 실행| BackendWorker
```

### 2.1. 백엔드 무상태 AI 워커 및 Docker 인프라 구성
1. **Docker Compose 단순화 (`docker-compose.yml`)**:
   - 불필요한 PostgreSQL 컨테이너를 제거하고 `smart_closet_ai_worker` 단일 컨테이너로 경량화.
   - 컨테이너 헬스체크 (`curl -f http://localhost:8000/health`) 추가.
2. **`rembg` U-Net 딥러닝 모델 사전 캐싱 (`backend/Dockerfile`)**:
   - 도커 이미지 빌드 단계에서 `rembg.new_session('u2net')`을 선제 호출하여 첫 사용자 요청 시 발생하는 콜드스타트 지연을 원천 방지.
3. **무상태 AI 비전 엔드포인트 구현 (`backend/app/api/v1/endpoints/ai.py`)**:
   - `POST /api/v1/ai/segment-and-tag`: 사진 수신 즉시 U-Net 배경 투명화 + K-Means 대표 색상/속성 감지 후 Base64 PNG 및 JSON 반환 (서버 디스크 저장 Zero).
   - `POST /api/v1/ai/remove-bg`: 순수 투명 PNG 바이너리 스트림 반환 엔드포인트 제공.
   - `GET /health`: AI 워커 상태 및 `rembg_available` 런타임 가용 상태 반환.
4. **런타임 의존성 보강**:
   - `onnxruntime` 엔진 탑재로 U-Net 모델 실행 활성화 (`rembg_available: true`).
   - Pydantic 호환 `email-validator` 및 비동기 파일 처리 `aiofiles` 의존성 보강.
   - 브라우저 404 로그 방지를 위한 SVG 파비콘(`/favicon.ico`) 엔드포인트 추가.

### 2.2. 모바일 로컬 SQLite DB 베이스라인 (`DatabaseHelper`)
1. **`sqflite` 및 `path_provider` 연동 (`mobile/pubspec.yaml`)**:
   - 로컬 데이터 영속성을 위한 핵심 패키지(`sqflite`, `path_provider`, `path`, `uuid`) 추가.
2. **ERD v2.0 정합 4대 테이블 DDL 자동 실행 (`DatabaseHelper.dart`)**:
   - `clothes`: 모바일 내부 의류 카탈로그 (원본 경로, 누끼 경로, 대분류, 대표색상, 계절감 등)
   - `outfits`: 코디 마스터 (이름, 설명, 평점 등)
   - `outfit_clothes`: 코디 구성 의류 N:M 관계 및 레이어 중첩 순서(`z_index`)
   - `outfit_weather`: 코디 착용 당시 날씨 스냅샷 (1:1 매핑, 기온, 체감온도, 기상상태)
3. **외래키 제약조건 및 조회 최적화**:
   - `PRAGMA foreign_keys = ON;`으로 데이터 무결성 보장 및 `ON DELETE CASCADE` 연계 삭제 활성화.
   - 카테고리, 색상, 계절, 기온별 B-Tree 인덱스(`idx_clothes_category`, `idx_weather_temp` 등) 구축.

### 2.3. 앱 샌드박스 파일 스토리지 매니저 (`LocalFileManager`)
1. **비공개 샌드박스 디렉터리 격리 (`clothes/`)**:
   - 앱 내부 전용 문서 디렉터리(`getApplicationDocumentsDirectory()`) 하위에 안전하게 사진을 보관.
2. **안전한 이미지 파일 라이프사이클**:
   - 카메라/갤러리 원본 이미지 저장: 타임스탬프와 UUID 기반 고유 파일명 자동 생성.
   - AI 워커가 반환한 Base64 투명 PNG의 로컬 파일 디코딩 저장 지원.
   - 의류 삭제 시 연관된 로컬 원본/누끼 이미지 파일 삭제 인터페이스 마련.

### 2.4. 사용자 로컬 개발 & 테스트 환경 구축
1. **Python 3.10 & `uv` 툴체인**:
   - 초고속 패키지 관리자 `uv` 설치 및 격리된 Python 3.10 가상환경(`backend/.venv`) 구성 완료.
2. **Flutter SDK 설치 및 시스템 환경 구성**:
   - **Flutter SDK v3.47.5 (channel stable)** 및 **Dart SDK v3.13.4**를 `<FLUTTER_SDK>\\bin`에 설치하고 Windows 사용자 `PATH`에 영구 등록 완료.
   - `flutter pub get` 및 에셋 디렉터리(`mobile/assets/images`, `icons`) 정비 완료.
3. **웹 기반 대화형 비주얼 대시보드 (`/dashboard`)**:
   - URL: `http://localhost:8000/dashboard`
   - **자동화 테스트 러너**: 버튼 클릭 한 번으로 백엔드 테스트 8종 실시간 구동 및 로그 확인
   - **로컬 SQLite DB 실시간 탐색기**: 4대 테이블 실시간 조회, `[🌱 샘플 데이터 5건 주입]`, `[🗑️ DB 초기화]` 인터랙션 지원
   - **AI 비전 스튜디오**: 실제 옷 사진 업로드 $\rightarrow$ 원본 vs 투명 PNG 누끼 비교 및 감지된 Hex 색상, 카테고리 실시간 확인
4. **원클릭 배치 테스트 실행기 (`run_tests.bat`)**:
   - 탐색기에서 더블 클릭으로 백엔드 Pytest(8종) + SQLite DB 무결성 검증 + Flutter 단위 테스트(2종) 3단계를 자동 일괄 실행.

---

## 3. 주간 주요 산출물 목록 (Deliverables)

| 산출물 | 변경 유형 | 내용 설명 |
|:---|:---:|:---|
| [`docker-compose.yml`](../docker-compose.yml) | 수정 | PostgreSQL 의존성 제거, 무상태 AI 워커 단일 서비스 및 헬스체크 설정 |
| [`backend/Dockerfile`](../backend/Dockerfile) | 수정 | rembg U-Net 모델 빌드 타임 사전 캐싱 및 OpenCV 런타임 환경 구성 |
| [`backend/requirements.txt`](../backend/requirements.txt) | 수정 | `onnxruntime`, `email-validator`, `aiofiles` 의존성 반영 |
| [`backend/app/schemas/ai.py`](../backend/app/schemas/ai.py) | 신규 | 무상태 AI 응답(`SegmentAndTagResponse`) 및 헬스체크 스키마 |
| [`backend/app/api/v1/endpoints/ai.py`](../backend/app/api/v1/endpoints/ai.py) | 신규 | `POST /ai/segment-and-tag`, `POST /ai/remove-bg` 엔드포인트 구현 |
| [`backend/app/api/v1/endpoints/dashboard.py`](../backend/app/api/v1/endpoints/dashboard.py) | 신규 | 대시보드 테스트 실행기, DB 레코드 조회/시딩/초기화 API |
| [`backend/app/templates/dashboard.html`](../backend/app/templates/dashboard.html) | 신규 | 반응형 대화형 비주얼 테스트 및 DB 탐색 대시보드 웹 UI |
| [`backend/app/api/v1/router.py`](../backend/app/api/v1/router.py) | 수정 | 무상태 AI 워커 및 대시보드 라우터 등록 |
| [`backend/app/main.py`](../backend/app/main.py) | 수정 | 무상태 라이프사이클, `/dashboard` 라우트, SVG 파비콘(`/favicon.ico`) 핸들러 |
| [`backend/tests/test_ai_endpoints.py`](../backend/tests/test_ai_endpoints.py) | 신규 | 무상태 AI 엔드포인트 및 헬스체크 자동화 테스트 스위트 (4종) |
| [`backend/tests/test_recommendation.py`](../backend/tests/test_recommendation.py) | 수정 | 대소문자 무관 색상 조화 및 기온 매칭 테스트 스위트 (4종) |
| [`mobile/pubspec.yaml`](../mobile/pubspec.yaml) | 수정 | `sqflite`, `path_provider`, `path`, `uuid` 의존성 추가 |
| [`.gitignore`](../.gitignore) | 수정 | `lib/` 오탐 방지 규칙 수정 (Flutter 소스코드 형상 추적 복원) |
| [`mobile/lib/core/database/database_helper.dart`](../mobile/lib/core/database/database_helper.dart) | 신규 | SQLite 싱글톤, 외래키 보장, 4대 테이블 DDL 및 인덱스 초기화 |
| [`mobile/lib/core/storage/local_file_manager.dart`](../mobile/lib/core/storage/local_file_manager.dart) | 신규 | 앱 샌드박스 의류 사진 저장/디코딩/삭제 관리자 |
| [`mobile/lib/core/constants/api_constants.dart`](../mobile/lib/core/constants/api_constants.dart) | 수정 | v2.0 무상태 AI 엔드포인트 상수 반영 |
| [`mobile/lib/core/network/api_service.dart`](../mobile/lib/core/network/api_service.dart) | 수정 | AI 워커 호출 및 바이너리/Base64 수신 메서드 구현 |
| [`mobile/lib/models/clothes_item.dart`](../mobile/lib/models/clothes_item.dart) | 수정 | SQLite `fromMap`/`toMap` 직렬화 및 로컬 경로 모델링 |
| [`mobile/lib/main.dart`](../mobile/lib/main.dart) | 수정 | 앱 기동 시 SQLite DB 및 샌드박스 디렉터리 자동 초기화 연동 |
| [`mobile/test/database_schema_test.dart`](../mobile/test/database_schema_test.dart) | 신규 | 로컬 SQLite 모델 직렬화 및 헬퍼 상수 단위 테스트 (2종) |
| [`scripts/verify_local_db.py`](../scripts/verify_local_db.py) | 신규 | 로컬 SQLite 스키마, 외래키, 인덱스, CASCADE 삭제 독립 검증 스크립트 |
| [`run_tests.bat`](../run_tests.bat) | 신규 | 윈도우 원클릭 종합 테스트 배치 러너 |

---

## 4. 완료 기준(DoD) 달성 및 단위 테스트 통과 결과

모든 테스트 스위트가 **100% 통과(Pass)**되었습니다:

### 4.1. 백엔드 테스트 통과 결과 (`pytest tests/`)
```text
============================= test session starts =============================
platform win32 -- Python 3.10.21, pytest-9.1.1, pluggy-1.6.0
rootdir: backend
plugins: anyio-4.15.1, asyncio-1.4.0
collected 8 items

tests/test_ai_endpoints.py::test_health_endpoint PASSED                  [ 12%]
tests/test_ai_endpoints.py::test_ai_segment_and_tag PASSED               [ 25%]
tests/test_ai_endpoints.py::test_ai_remove_bg_binary PASSED              [ 37%]
tests/test_ai_endpoints.py::test_ai_empty_file_error PASSED              [ 50%]
tests/test_recommendation.py::test_color_harmony_tone_on_tone PASSED     [ 62%]
tests/test_recommendation.py::test_color_harmony_neutral PASSED          [ 75%]
tests/test_recommendation.py::test_temperature_brackets PASSED          [ 87%]
tests/test_recommendation.py::test_pair_recommendation_filtering PASSED [100%]

============================== 8 passed in 1.38s ==============================
```

### 4.2. 모바일 Flutter 단위 테스트 통과 결과 (`flutter test`)
```text
00:00 +0: DatabaseHelper & ClothesItem SQLite Serialization Tests ClothesItem toMap and fromMap matches ERD v2.0 schema
00:00 +1: DatabaseHelper & ClothesItem SQLite Serialization Tests DatabaseHelper configuration and constants
00:00 +2: All tests passed!
```

### 4.3. 로컬 SQLite DB 무결성 검증 결과 (`scripts/verify_local_db.py`)
```text
[1/5] [파일 스토리지] 로컬 샌드박스 디렉터리 생성 및 파일 격리 확인: True
[2/5] [SQLite 설정] PRAGMA foreign_keys 활성화: 성공 (ON=1)
[3/5] [테이블 생성] clothes, outfit_clothes, outfit_weather, outfits 생성 완료
[4/5] [데이터 저장] 샘플 의류 3벌, 코디 1건, 날씨 스냅샷 1:1 아카이빙 성공
[5/5] [무결성 검증] 코디 삭제 시 연쇄 CASCADE 매핑 및 날씨 자동 삭제 성공 (의류 원본 보존)
[결과] 모든 SQLite 테이블 스키마, 인덱스, 외래키, 샌드박스 스토리지가 100% 정상 작동합니다.
```

---

## 5. 완료 기준(DoD) 점검 체크리스트

- [x] **무상태 AI 서버 인프라 구축**: Dockerfile 및 Uvicorn 구동 환경 완성, PostgreSQL 분리 완료
- [x] **`rembg` U-Net 딥러닝 런타임 정상화**: `onnxruntime` 연동 완료 (`rembg_available: true`)
- [x] **모바일 로컬 DB 기반 구축**: `DatabaseHelper`를 통한 4대 테이블 및 인덱스 DDL 작성 완료
- [x] **앱 샌드박스 파일 관리자 구축**: `LocalFileManager`를 통한 안전한 로컬 이미지 라이프사이클 확보
- [x] **API 규격 v2.0 동기화**: `ApiService` 및 백엔드 엔드포인트 간 상호 연동 인터페이스 정합성 100%
- [x] **로컬 개발 및 테스트 환경 완비**: Python 3.10(`uv`), Flutter SDK(`v3.47.5`), Dart SDK(`v3.13.4`) 설치 완료
- [x] **사용자 검증 도구 제공**: 웹 비주얼 대시보드(`/dashboard`) 및 원클릭 배치 실행기(`run_tests.bat`) 제공 완료

---

## 6. 다음 주차(3주차) 착수 계획 (Next Sprint: Week 3)

- **주간 목표**: **모바일 로컬 의류(Clothes) CRUD & 샌드박스 이미지 매니저 완성**
- **주요 작업 내용**:
  1. **`ClothesDao` (로컬 데이터 접근 객체) 구현**:
     - SQLite `clothes` 테이블에 대한 INSERT, SELECT (카테고리/계절/색상 필터), UPDATE, DELETE 쿼리 메서드 개발
  2. **의류 삭제 시 로컬 파일 자동 정리 연동**:
     - `ClothesDao.delete()` 호출 시 `LocalFileManager`와 연동하여 실제 샌드박스 원본/누끼 이미지 파일 삭제
  3. **Riverpod `closetProvider` 로컬 DB 연동 리팩토링**:
     - 서버 API 호출 대신 로컬 SQLite DB에서 의류 목록을 비동기 조회하여 상태를 갱신하도록 전면 전환
  4. **모바일 옷장 그리드 및 필터링 화면(`ClosetScreen`) 로컬 연동**:
     - 로컬 데이터 기반 실시간 의류 목록 렌더링 및 카테고리 칩 필터 동작 확인

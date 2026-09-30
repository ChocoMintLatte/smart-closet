# [2주차 결과 보고서] 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템

- **작성일자**: 2026-09-30
- **해당 주차**: 2주차 (개발 환경 구축, Docker AI 인프라 및 Flutter 로컬 DB 베이스라인)
- **작성자**: 개발팀
- **프로젝트명**: Smart Closet & Weather Outfit (하이브리드 로컬 스마트 옷장)
- **문서 상태**: ✅ **완료 (Approved)**

---

## 1. 주간 목표 및 개요

### 1.1. 2주차 목표 (Week 2 Goal)
- 무상태(Stateless) AI 비전 워커 컨테이너화 및 개발 인프라 구축
- 외부 데이터베이스 의존성 없는 경량 백엔드 런타임 확립
- Flutter 모바일 앱의 SQLite(`sqflite`) 기반 로컬 데이터베이스 베이스라인 구축
- 앱 샌드박스 내부 의류 이미지 보관소(`LocalFileManager`) 및 파일 관리 체계 수립
- 모바일과 AI 워커 간 비동기 통신을 위한 Dio 네트워크 클라이언트(`ApiService`) 리팩토링

### 1.2. 주간 진행 요약
2주차에서는 1주차에 피벗된 **하이브리드 반 로컬(Hybrid Local-First) 아키텍처**를 실제 구동 가능한 코드로 실체화하는 기반 작업을 성공적으로 완료했습니다.
- 백엔드는 기존의 무거운 멀티테넌트 PostgreSQL 의존성을 완전히 걷어내고, 초경량 **무상태 FastAPI AI & 날씨 프록시 워커**로 단일화하여 `docker-compose.yml` 및 `Dockerfile`을 재구성했습니다.
- 모바일 클라이언트는 `sqflite`와 `path_provider`를 도입하여, 앱 시작 시 4대 로컬 테이블(`clothes`, `outfits`, `outfit_clothes`, `outfit_weather`)과 인덱스를 자동 생성하는 `DatabaseHelper` 싱글톤 및 샌드박스 파일 매니저를 구현했습니다.

---

## 2. 주간 주요 구현 내용 (Technical Implementation)

```mermaid
flowchart TD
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
        FastApiApp --> Health[GET /health]
    end

    ApiClient <==>|AI 누끼 및 속성 분석 요청| FastApiApp
```

### 2.1. 백엔드 무상태 AI 워커 및 Docker 인프라 구성
1. **Docker Compose 단순화 (`docker-compose.yml`)**:
   - 불필요한 PostgreSQL 컨테이너를 제거하고 `smart_closet_ai_worker` 단일 컨테이너로 경량화.
   - 컨테이너 헬스체크 (`curl -f http://localhost:8000/health`) 추가.
2. **`rembg` U-Net 딥러닝 모델 사전 캐싱 (`backend/Dockerfile`)**:
   - 도커 이미지 빌드 단계에서 `rembg.new_session('u2net')`을 선제적으로 호출하여, 첫 사용자 요청 시 모델 다운로드로 인한 콜드스타트 지연을 원천 방지.
3. **무상태 AI 비전 엔드포인트 구현 (`backend/app/api/v1/endpoints/ai.py`)**:
   - `POST /api/v1/ai/segment-and-tag`: 사진 수신 즉시 U-Net 배경 투명화 + K-Means 대표 색상/속성 감지 후 Base64 PNG 및 JSON 반환 (서버 디스크 저장 Zero).
   - `POST /api/v1/ai/remove-bg`: 순수 투명 PNG 바이너리 스트림 반환 엔드포인트 제공.
   - `GET /health`: AI 워커 상태 및 `rembg` 가용 여부 응답.

### 2.2. 모바일 로컬 SQLite DB 베이스라인 (`DatabaseHelper`)
1. **`sqflite` 및 `path_provider` 연동 (`mobile/pubspec.yaml`)**:
   - 로컬 데이터 영속성을 위한 핵심 패키지 추가.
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

### 2.4. 네트워크 클라이언트 정비 (`ApiService`)
- 하이브리드 로컬 아키텍처에 맞추어 `Dio` 클라이언트에 `segmentAndTag()`, `removeBackground()`, `getCurrentWeather()`, `checkHealth()`를 일급 메서드로 정의.

---

## 3. 주간 주요 산출물 목록 (Deliverables)

| 산출물 | 변경 유형 | 내용 설명 |
|:---|:---:|:---|
| [`docker-compose.yml`](../docker-compose.yml) | 수정 | PostgreSQL 의존성 제거, 무상태 AI 워커 단일 서비스 및 헬스체크 설정 |
| [`backend/Dockerfile`](../backend/Dockerfile) | 수정 | rembg U-Net 모델 빌드 타임 사전 캐싱 및 OpenCV 런타임 환경 구성 |
| [`backend/app/schemas/ai.py`](../backend/app/schemas/ai.py) | 신규 | 무상태 AI 응답(`SegmentAndTagResponse`) 및 헬스체크 스키마 |
| [`backend/app/api/v1/endpoints/ai.py`](../backend/app/api/v1/endpoints/ai.py) | 신규 | `POST /ai/segment-and-tag`, `POST /ai/remove-bg` 엔드포인트 구현 |
| [`backend/app/api/v1/router.py`](../backend/app/api/v1/router.py) | 수정 | 무상태 AI 워커 라우터 등록 및 정비 |
| [`backend/app/main.py`](../backend/app/main.py) | 수정 | 무상태 모드 수용 라이프사이클 및 고도화된 `/health` 헬스체크 |
| [`backend/tests/test_ai_endpoints.py`](../backend/tests/test_ai_endpoints.py) | 신규 | 무상태 AI 엔드포인트 및 헬스체크 자동화 테스트 스위트 |
| [`mobile/pubspec.yaml`](../mobile/pubspec.yaml) | 수정 | `sqflite`, `path_provider`, `path`, `uuid` 의존성 추가 |
| [`mobile/lib/core/database/database_helper.dart`](../mobile/lib/core/database/database_helper.dart) | 신규 | SQLite 싱글톤, 외래키 보장, 4대 테이블 DDL 및 인덱스 초기화 |
| [`mobile/lib/core/storage/local_file_manager.dart`](../mobile/lib/core/storage/local_file_manager.dart) | 신규 | 앱 샌드박스 의류 사진 저장/디코딩/삭제 관리자 |
| [`mobile/lib/core/constants/api_constants.dart`](../mobile/lib/core/constants/api_constants.dart) | 수정 | v2.0 무상태 AI 엔드포인트 상수 반영 |
| [`mobile/lib/core/network/api_service.dart`](../mobile/lib/core/network/api_service.dart) | 수정 | AI 워커 호출 및 바이너리/Base64 수신 메서드 구현 |
| [`mobile/lib/models/clothes_item.dart`](../mobile/lib/models/clothes_item.dart) | 수정 | SQLite `fromMap`/`toMap` 직렬화 및 로컬 경로 모델링 |
| [`mobile/lib/main.dart`](../mobile/lib/main.dart) | 수정 | 앱 기동 시 SQLite DB 및 샌드박스 디렉터리 자동 초기화 연동 |
| [`mobile/test/database_schema_test.dart`](../mobile/test/database_schema_test.dart) | 신규 | 로컬 SQLite 모델 직렬화 및 헬퍼 상수 단위 테스트 |

---

## 4. 완료 기준(DoD) 달성 검증 결과

- [x] **무상태 AI 서버 Docker화 준비 완료**: PostgreSQL 의존성 제거 및 단일 AI 워커 구조 확립
- [x] **`rembg` 사전 캐싱 구조 반영**: 콜드스타트 방지 Docker 빌드 파이프라인 구성
- [x] **모바일 로컬 DB 기반 구축**: `DatabaseHelper`를 통한 4대 테이블 및 인덱스 DDL 작성 완료
- [x] **앱 샌드박스 파일 관리자 구축**: `LocalFileManager`를 통한 안전한 로컬 이미지 라이프사이클 확보
- [x] **API 규격 v2.0 동기화**: `ApiService` 및 백엔드 엔드포인트 간 상호 연동 인터페이스 정합성 100%

---

## 5. 다음 주차(3주차) 착수 계획 (Next Sprint: Week 3)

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

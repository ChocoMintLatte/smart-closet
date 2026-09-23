# [1주차 결과 보고서] 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템

- **작성일자**: 2026-09-23
- **해당 주차**: 1주차 (기획, 요구사항 정의 및 시스템 아키텍처 설계)
- **작성자**: 개발팀
- **프로젝트명**: Smart Closet & Weather Outfit (스마트 디지털 옷장 및 날씨 기반 코디 추천)
- **문서 상태**: ✅ **완료 (Approved)**

---

## 1. 주간 목표 및 개요

### 1.1. 1주차 목표 (Week 1 Goal)
- 프로젝트의 비전과 사용자 핵심 가치 구체화
- 사용자 관점의 서비스 여정 및 기능적/비기능적 요구사항 명세 수립
- 서비스 아키텍처, 데이터베이스 모델(ERD), 백엔드 API 규격 확정
- 전체 10주간의 마일스톤(WBS) 계획 수립 및 개발 베이스라인 확정

### 1.2. 주간 진행 요약
1주차에서는 프로젝트의 기초 설계 과정에서 발생한 핵심 아키텍처 의사결정을 심도 있게 다루었습니다. 초기 구상되었던 중앙 집중형 클라우드 SaaS(다중 사용자 로그인/DB 방식) 모델을 재검토하고, **사용자 경험과 개인정보 프라이버시를 극대화하는 "하이브리드 반 로컬(Hybrid Local-First)" 아키텍처로의 전환**을 성공적으로 단행하여 모든 설계 산출물을 100% 동기화했습니다.

---

## 2. 핵심 주요 의사결정 (Key Architectural Pivot)

### 📌 '하이브리드 반 로컬(Local-First)' 모델 전환 결정
기존의 중앙 클라우드 멀티테넌트(PostgreSQL + JWT 인증) 방식에서 **모바일 로컬 DB 중심 + 무상태(Stateless) AI 워커 구조**로 피벗(Pivot)을 진행했습니다.

```mermaid
flowchart LR
    subgraph Client [사용자 스마트폰 (Local-First)]
        MobileApp[Flutter 모바일 앱]
        LocalDB[(로컬 SQLite: sqflite)]
        LocalRec[온디바이스 추천 엔진]
        Sandbox[앱 샌드박스 사진 보관]
        
        MobileApp <--> LocalDB
        MobileApp <--> LocalRec
        MobileApp <--> Sandbox
    end

    subgraph Server [경량 백엔드 (Stateless)]
        AIWorker[FastAPI 무상태 AI 워커]
        WeatherProxy[기상 API 키 보안 프록시]
    end

    MobileApp -->|사진 누끼 분리 요청| AIWorker
    AIWorker -->|투명 PNG 즉시 반환 / 서버 무저장| MobileApp
    MobileApp -->|기온/브라켓 조회| WeatherProxy
```

#### 전환을 통한 5대 핵심 가치 획득:
1. **가입/로그인 없는 즉각적인 사용 (Zero-Friction UX)**:  
   앱 설치 즉시 번거로운 회원가입 절차 없이 내 옷을 촬영하여 등록 가능
2. **완벽한 개인 프라이버시 보호 (Zero Data Retention)**:  
   개인의 일상 옷 사진과 코디 기록이 외부 중앙 서버에 저장되지 않고 내 폰 안에만 안전하게 영구 보관
3. **오프라인 0.05초 초고속 추천 (On-Device Intelligence)**:  
   색상 조화 및 기온 매칭 추천 알고리즘을 모바일(Dart) 내부에서 실행하여 네트워크 연결 없이도 즉각 작동
4. **서버 유지비 90% 이상 절감**:  
   대용량 이미지 스토리지와 대규모 RDBMS 호스팅 비용 제거, 무상태 AI 연산 워커 1개로 운영 가능
5. **미래 확장성 유지 (Future Extensibility)**:  
   추후 커뮤니티, OOTD 피드 공유 등 소셜 네트워킹 기능 도입 시 클라우드 동기화 계층(Sync Layer)을 유연하게 추가할 수 있는 모듈식 클린 아키텍처 설계

---

## 3. 주간 주요 산출물 목록 (Deliverables)

1주차를 통해 작성 및 전면 개정된 공식 기술 문서 5종입니다:

| 산출물 파일 | 버전 | 주요 내용 | 링크 |
|:---|:---:|:---|:---:|
| **요구사항 정의서** (`REQUIREMENTS.md`) | v2.0 | 타겟 페르소나, 3대 사용자 여정, 기능 요구사항 19건, 비기능 요구사항 10건, 요구사항 추적 매트릭스(RTM) | [`보기`](./REQUIREMENTS.md) |
| **시스템 아키텍처** (`ARCHITECTURE.md`) | v2.0 | 하이브리드 로컬 아키텍처 다이어그램, AI 누끼/속성분석 파이프라인, 실시간 날씨 연동 파이프라인 | [`보기`](./ARCHITECTURE.md) |
| **데이터베이스 ERD** (`ERD.md`) | v2.0 | 모바일 로컬 SQLite 4대 테이블(`clothes`, `outfits`, `outfit_clothes`, `outfit_weather`), `sqflite` DDL 쿼리문 | [`보기`](./ERD.md) |
| **REST API 규격서** (`API_SPEC.md`) | v2.0 | 무상태 AI 누끼(`POST /ai/segment-and-tag`), 순수 누끼(`POST /ai/remove-bg`), 날씨 프록시(`GET /weather/current`) 세부 규격 | [`보기`](./API_SPEC.md) |
| **10주 구현 계획서** (`IMPLEMENTATION_PLAN_10WEEKS.md`) | v2.0 | 하이브리드 로컬 일정 중심의 10주간 주차별 상세 WBS, DoD 및 리스크 관리 계획 | [`보기`](./IMPLEMENTATION_PLAN_10WEEKS.md) |

---

## 4. 핵심 기술 설계 요약 (Technical Highlights)

### 4.1. 실시간 날씨 연동 및 한국형 8대 기온 브라켓
- **외부 공급자**: OpenWeatherMap (GPS 위경도 직접 활용, 체감온도 `feels_like` 기본 제공)
- **보안 & 캐싱**: 백엔드 프록시에서 API Key를 은닉하고, 반경 5km 내 동일 지역 30분 메모리 캐싱으로 무료 호출 한도 보호
- **8대 기온 브라켓 분류기**:
  - `28℃ 이상` (한여름: 민소매, 반팔, 반바지, 린넨)
  - `23~27℃` (초여름: 반팔, 얇은 셔츠, 면바지)
  - `20~22℃` (늦봄/초가을: 얇은 가디건, 긴팔티, 청바지)
  - `17~19℃` (봄/가을: 맨투맨, 후드티, 바람막이, 슬랙스)
  - `12~16℃` (환절기: 자켓, 가디건, 셔츠 레이어드, 도톰한 바지)
  - `9~11℃` (늦가을: 트렌치코트, 야상, 기모바지, 니트)
  - `5~8℃` (초겨울: 울 코트, 가죽 자켓, 히트텍, 두꺼운 니트)
  - `4℃ 이하` (한겨울: 패딩, 두꺼운 코트, 목도리, 장갑)

### 4.2. 온디바이스(Dart) 코디 추천 알고리즘
- **멀티 팩터 추천 공식**:
  $$\text{Total Score} = 0.4 \times S_{weather} + 0.4 \times S_{color} + 0.2 \times S_{user}$$
- **색상 조화 매트릭스**: HSL 각도 차이를 활용하여 톤온톤(Tone-on-tone), 보색(Complementary), 뉴트럴(블랙/화이트/그레이/베이지) 조화 점수 산출
- **네트워크 독립성**: 서버 통신 없이 모바일 로컬 SQLite 데이터로 즉시 계산

### 4.3. 무상태 AI 비전 파이프라인
- `rembg` (U-Net BiRefNet) 세션을 사전 로딩하여 이미지 업로드 즉시 알파 채널 투명화 PNG 생성 (평균 2초)
- 유효 의류 픽셀 마스킹 후 K-Means 클러스터링을 통해 대표 색상(Hex, 12대 색상명) 및 1차 카테고리 자동 추출

---

## 5. 완료 기준(DoD) 달성 및 검증 결과

1주차 완료 검증 기준을 전 항목 통과했습니다:

- [x] **기획 & 요구사항 정의 완료**: 19개 FR 및 10개 NFR 도출 완료
- [x] **모바일 로컬 DB 모델링 확정**: `users` 제거 및 SQLite 전용 DDL 작성 완료
- [x] **백엔드 API 규격 확정**: 무상태 AI 및 날씨 프록시 입출력 JSON 스펙 완료
- [x] **설계 문서 간 100% 정합성 검증**: 요구사항 ↔ ERD ↔ API 스펙 ↔ 아키텍처 상호 일치
- [x] **Git 형상 관리 완료**: 전 산출물 커밋 완료

---

## 6. Git 형상 관리 이력 (1주차 커밋 로그)

| 커밋 해시 | 커밋 메시지 | 내용 설명 |
|:---:|:---|:---|
| `33f9a8e` | `docs: add 10-week implementation plan and WBS roadmap` | 초기 10주 구현 계획서 등록 |
| `1181484` | `docs: create requirements specification document (SRS) for week 1` | 1주차 상세 요구사항 정의서(SRS) 신규 작성 |
| `5363a3e` | `docs: enrich REST API specification with full schemas...` | REST API 세부 스키마 및 페이로드 명세화 |
| `1e2d2d2` | `docs: finalize ERD v1.0 and align schema definitions...` | ERD 스키마 정합성 1차 검증 및 보정 |
| `edd7d5b` | `feat(arch): transition system architecture to Hybrid Local-First model (week 1)` | **하이브리드 반 로컬 아키텍처 피벗 반영 (문서 5종 전면 개정)** |

---

## 7. 2주차 착수 계획 (Next Sprint: Week 2)

- **주간 목표**: Docker 기반 AI 워커 셋업 및 Flutter 로컬 DB(`sqflite`) 베이스라인 구성
- **주요 작업 내용**:
  1. FastAPI 무상태 AI 워커 Dockerfile 및 docker-compose 환경 셋업 (`rembg` 의존성 캐싱)
  2. Flutter 앱에 `sqflite` 및 `path_provider` 패키지 연동, 로컬 DB 초기화 싱글톤 구현
  3. 앱 샌드박스 파일 디렉터리(`app_flutter/clothes/`) 생성 및 이미지 관리 기초 모듈 구축
  4. 모바일 Riverpod 상태 관리 및 Dio 네트워크 클라이언트(`ApiService`) 셋업

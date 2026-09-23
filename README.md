# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 (Smart Closet & Weather Outfit)

사용자가 보유한 옷을 스마트폰으로 촬영하여 디지털화하고, AI 기반 배경 제거 및 의류 속성 태깅을 거쳐 내 손안의 디지털 옷장을 구성합니다. 실시간 날씨 정보를 연동하여 착용 당시의 기상 상태를 코디와 함께 아카이빙하고, 색상 조화와 기온 구간에 최적화된 맞춤형 데일리 코디를 추천하는 풀스택 크로스 플랫폼 애플리케이션입니다.

---

## 📌 주요 기능

1. **디지털 옷장 및 AI 누끼 분리 (Background Removal)**
   - 스마트폰 카메라 촬영 또는 갤러리 업로드
   - `rembg` (U-Net) 기반으로 배경을 깔끔하게 제거하여 투명 PNG로 카탈로그화
   - 대분류(상의, 하의, 아우터, 신발 등) 및 상세 필터링 제공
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

- **Backend**: Python 3.10+, FastAPI, SQLAlchemy 2.0, Pydantic v2, Uvicorn
- **AI & CV**: rembg (Background removal), Pillow, OpenCV, NumPy
- **Database**: PostgreSQL 15 (로컬 개발용 SQLite 지원)
- **Frontend / Mobile**: Flutter 3.x (Dart), flutter_riverpod, dio, camera, image_picker, geolocator
- **인프라 & 배포**: Docker, Docker Compose

---

## 📂 프로젝트 디렉터리 구조

```text
smart-closet/
├── backend/                  # FastAPI 백엔드 서버
│   ├── app/
│   │   ├── api/v1/           # REST API 엔드포인트
│   │   ├── core/             # 환경 설정, DB 세션, 보안/JWT
│   │   ├── models/           # SQLAlchemy DB 테이블 모델
│   │   ├── schemas/          # Pydantic 요청/응답 스키마
│   │   ├── services/         # 배경제거, AI속성분석, 날씨, 추천 엔진
│   │   └── main.py           # FastAPI 진입점
│   ├── tests/                # 단위/통합 테스트
│   ├── Dockerfile
│   ├── requirements.txt
│   └── .env.example
├── mobile/                   # Flutter 크로스 플랫폼 모바일 앱
│   ├── lib/
│   │   ├── core/             # 네트워크, 테마, 상수
│   │   ├── models/           # 데이터 모델
│   │   ├── providers/        # Riverpod 상태 관리
│   │   ├── screens/          # 화면 UI (홈, 옷장, 촬영, 코디 캔버스, 날씨 뷰어)
│   │   ├── widgets/          # 재사용 가능한 UI 컴포넌트
│   │   └── main.dart         # Flutter 진입점
│   └── pubspec.yaml
├── docs/                     # 시스템 문서
│   ├── WEEK1_REPORT.md       # 1주차 구현 결과 보고서
│   ├── REQUIREMENTS.md       # 기능/비기능 요구사항 정의서
│   ├── ARCHITECTURE.md       # 아키텍처 및 파이프라인
│   ├── ERD.md                # 데이터베이스 ERD
│   ├── API_SPEC.md           # API 명세서
│   └── IMPLEMENTATION_PLAN_10WEEKS.md # 10주 구현 로드맵 (WBS)
├── docker-compose.yml        # Backend 컨테이너 환경
└── README.md
```

---

## 🚀 빠른 시작 가이드 (Quick Start)

### 1. 백엔드 (FastAPI) 로컬 실행

```bash
cd backend

# 가상환경 생성 및 활성화
python -m venv venv
# Windows:
venv\Scripts\activate
# macOS/Linux:
# source venv/bin/activate

# 필수 패키지 설치
pip install -r requirements.txt

# 환경 변수 설정
cp .env.example .env

# 로컬 개발 서버 구동 (기본 SQLite 연동)
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
- Swagger UI API 문서 확인: `http://localhost:8000/docs`
- Redoc API 문서 확인: `http://localhost:8000/redoc`

### 2. Docker Compose로 전체 인프라 실행

```bash
# 루트 디렉터리에서 실행
docker-compose up -d --build
```
- PostgreSQL: `localhost:5432`
- FastAPI 서버: `http://localhost:8000`

### 3. 모바일 앱 (Flutter) 실행

```bash
cd mobile

# 의존성 패키지 다운로드
flutter pub get

# 앱 실행 (에뮬레이터 또는 연결된 디바이스)
flutter run
```

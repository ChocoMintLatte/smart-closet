# 스마트 디지털 옷장 및 날씨 기반 코디 추천 시스템 (Smart Closet & Weather Outfit)

사용자가 보유한 옷을 스마트폰으로 촬영하여 디지털화하고, AI 기반 배경 제거 및 의류 속성 태깅을 거쳐 내 손안의 디지털 옷장을 구성합니다. 실시간 날씨 정보를 연동하여 착용 당시의 기상 상태를 코디와 함께 아카이빙하고, 색상 조화와 기온 구간에 최적화된 맞춤형 데일리 코디를 추천하는 풀스택 크로스 플랫폼 애플리케이션입니다.

---

## 현재 구현 상태 (2026-11-18, 8주차 인터랙티브 코디 캔버스 & 날씨 맞춤 코디 뷰어 완료)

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
- **범위 한정**: 9주차 로컬 데이터 백업/복원(JSON/ZIP) 및 이미지 메모리 최적화는 9주차 계획에 따라 진행됩니다. 물리 Android 기기(`Samsung SM-S926N`, Android 17 / API 37)에서 `app-profile.apk` 기동(Cold 674ms / Warm 101ms) 및 7~8주차 4개 핵심 화면·터치 조작·스크린샷(`phone_week8_*.png`)은 검증되었으나, 50벌 대량 스크롤 Flutter DevTools 타임라인 및 외부 상용 날씨 API·원격 `rembg` 실호출은 미검증 상태로 유지됩니다.

## 📌 최종 목표 기능 (미구현 항목 포함)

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
- **Database**: 모바일 SQLite (`sqflite`). 백엔드에 기존 서버 CRUD용 SQLAlchemy/SQLite 코드가 남아 있으며, Docker Compose에는 PostgreSQL 서비스가 없습니다.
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
- 헬스 체크 확인 (AI 모델 준비 상태):
  ```bash
  curl http://localhost:8000/health
  # 응답: {"status":"healthy","rembg_available":true,"ai_ready":true,"model":"u2net"}
  ```

### 2. Docker Compose로 전체 인프라 실행

```bash
# 루트 디렉터리에서 실행
docker-compose up -d --build
```
- FastAPI 서버: `http://localhost:8000`

### 3. 모바일 앱 (Flutter) 실행

```bash
cd mobile

# 의존성 패키지 다운로드
flutter pub get

# 정적 분석 및 테스트
flutter analyze
flutter test

# Android 에뮬레이터 또는 디바이스 실행 (에뮬레이터 호스트 주소 10.0.2.2)
flutter run -d <device_id> --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

> **참고**: 안드로이드 에뮬레이터에서 호스트 머신의 FastAPI(`localhost:8000`)에 접근할 때는 `http://10.0.2.2:8000`을 사용합니다. 실기기 연결 시에는 PC의 로컬 네트워크 IP(예: `http://192.168.x.x:8000`)를 지정합니다.

### 4. 4주차 AI 파이프라인 벤치마크 실행

서버 기동 후 12종 표준 의류 합성 이미지 및 실제 추론 성능/품질을 평가할 수 있습니다.

```powershell
python scripts/benchmark_week4.py --url http://127.0.0.1:8000 --runs 3
```

### 5. 6주차 온디바이스 추천 엔진 벤치마크 실행

15벌 및 50벌 고정 데이터셋에 대한 예열 20회, 반복 200회 순수 엔진 계산 시간과 UI 렌더링 지연을 측정합니다.

```powershell
cd mobile
flutter test --no-pub test/recommendation_benchmark_test.dart
```

### 6. Windows 통합 검증

백엔드 의존성과 Flutter 패키지를 설치한 뒤 프로젝트 루트에서 실행합니다.

```powershell
.\run_tests.bat
```

실행기는 `backend/.venv/Scripts/python.exe`가 있으면 사용하고, 없으면 PATH의 `python`을 사용합니다. 다른 가상환경은 `run_tests.bat -PythonCommand <python.exe 경로>`로 지정할 수 있습니다. Flutter와 Git은 PATH 또는 사용자 기본 설치 경로에서 찾습니다.

백엔드 테스트, 임시 DB의 Python SQL 시뮬레이션, Flutter 정적 분석, 실제 Dart DAO/파일/상태 관리/화면 테스트를 실행합니다. 실패가 하나라도 있으면 종료 코드 1을 반환합니다. Python 시뮬레이션은 모바일 앱 검증을 대체하지 않으며, 프로젝트의 기존 샘플 DB를 덮어쓰지 않습니다.

# 4주차 설계: AI 누끼·대표 색상 분석과 모바일 등록 연결

- 작성일: 2026-10-14
- 상태: 구현 전 설계. 소스 코드를 대조했으며 이번 설계 작업에서 테스트·성능 측정은 실행하지 않았다.
- 구현 담당: Antigravity의 Gemini. 이 문서는 기존 저장소의 4주차 구현 인계 기준이다.
- 근거: `IMPLEMENTATION_PLAN_10WEEKS.md`, `WEEK3_REPORT.md`, 현재 backend/mobile 코드.

## 1. 목표와 범위

사진 선택 → 원본 로컬 보관 → 서버 배경 제거·색상 분석 → 투명 PNG 미리보기 → 사용자 속성 확인 → SQLite 저장까지 완성한다. 서버 실패·오프라인에서도 원본으로 수동 등록할 수 있어야 한다.

필수 범위는 실제 누끼 처리, K-Means 대표 색상, 보수적인 카테고리 제안, 오류 계약, 취소·재시도, 파일 소유권, Android 검증이다. 날씨/OOTD는 5주차, 추천 엔진은 6주차로 유지한다. 신규 분류 모델 학습, 로그인, 서버 옷장 CRUD 재설계, 대규모 UI 개편은 포함하지 않는다.

원래의 3초 목표는 유지하되 측정 전 달성을 주장하지 않는다. 기능 완료, 품질 검증, 성능 달성, 실기기 검증을 각각 판정한다.

## 2. 현재 코드에서 확인한 출발점

| 위치 | 현재 동작 | 4주차 변경 |
|---|---|---|
| `backend/app/services/background_removal.py` | rembg import만 확인. 실패 시 원본을 RGBA로 바꿔 성공처럼 반환 | 세션 로딩·워밍업·재사용, 실패를 명시적 오류로 반환 |
| `backend/app/services/vision_tagger.py` | 평균 RGB, 14색 팔레트, 이미지 전체 종횡비, 고정 confidence | 전경 K-Means, 12색 계약, 전경 bbox 기반 참고 제안 |
| `backend/app/api/v1/endpoints/ai.py` | 전체 파일 읽기, 크기·디코딩 제한 없음, async 함수에서 동기 추론 | 입력 제한, 공통 처리 서비스, 제한된 동시 실행 |
| `backend/app/main.py` | `/health`는 항상 healthy, 레거시 DB 초기화·uploads 마운트 존재 | AI 준비 상태를 별도로 정확히 노출 |
| `mobile/lib/screens/clothes_add_screen.dart` | 업로드·수동 폴백·속성 보정 존재 | 단계별 상태, 취소·재시도, 오래된 결과 무시 |
| `mobile/lib/core/storage/clothes_image_draft.dart` | 저장 전 파일 추적 및 dispose 정리 존재 | 사진 세대별 소유권, 실패/경합 처리 유지·확장 |
| `mobile/lib/core/storage/local_file_manager.dart` | Base64를 바로 파일로 저장 | 유효 PNG 검증 및 부분 파일 정리 |
| `mobile/lib/core/constants/api_constants.dart` | 에뮬레이터 URL 고정, health는 API prefix와 충돌 가능 | 설정 가능한 URL, 루트 health URL 분리 |
| `mobile/lib/core/database/database_helper.dart` | DB v1, color만 존재 | v2 nullable color_hex 추가 |

현재 작업 트리에 여러 백엔드 수정이 존재한다. Gemini는 시작 시 diff를 확인하고 이를 보존해야 한다. `WEEK3_REPORT.md`의 기본 widget_test 설명은 과거 기록이며 현재 파일 목록에는 해당 파일이 없으므로 실제 파일을 재확인한다. 과거 테스트 개수를 현재 결과로 복사하지 않는다.

## 3. 사용자 흐름과 화면 상태

| 상태 | 표시·가능 동작 | 다음 상태 |
|---|---|---|
| idle | 카메라/갤러리 선택 | preparing |
| preparing | 사진 준비 중, 중복 선택 방지 | analyzing 또는 오류 후 이전 상태 |
| analyzing | 원본 미리보기 + 분석 중, 분석 취소 가능 | ready / manual / 화면 종료 |
| ready | 누끼/원본 전환, 색상 자동 입력, 카테고리 제안 확인, 수정·저장 | saving 또는 새 사진 준비 |
| manual | 원본 표시, 실패 사유, 재시도·수동 등록 | analyzing / saving |
| saving | 저장 중, 중복 저장·뒤로가기 방지 | 성공 시 목록 / 실패 시 편집 상태 |

- 최초 촬영 영역에 “배경 제거를 위해 사진을 서버로 전송합니다. 서버에 영구 보관하지 않습니다.”를 표시한다.
- 분석 취소는 원본을 유지하고 manual로 전환한다. 화면 종료는 저장되지 않은 원본/누끼를 정리한다.
- 재시도는 같은 원본을 사용하며 새 원본 파일을 만들지 않는다. 자동 재시도는 하지 않는다.
- 분석 중 속성 편집은 잠근다. 재시도 전에 이미 수정한 필드는 dirty 표시를 유지하여 응답으로 덮어쓰지 않는다.
- 새 사진의 로컬 복사가 성공한 뒤 이전 초안을 교체한다. 사진 선택 취소·복사 실패 시 이전 초안을 보존한다.
- 카테고리 제안은 “참고용 제안”으로 표시하고 사용자가 확인해야 저장된다. 미제안 시 직접 선택한다. 색상은 자동 입력하되 수정 가능하다.
- 계절·패턴·소재는 사진만으로 단정하지 않는다. 계절 기본값 사계절은 사용자 입력 기본값이며 AI 추론 결과로 표시하지 않는다.

## 4. 백엔드 처리 설계

### 4.1 입력 계약과 전처리

- 두 AI 엔드포인트가 동일한 전처리·배경 제거 함수를 사용한다.
- 기본 입력: 단일 JPEG/PNG/WebP. HEIC는 이번 주 필수 범위에서 제외하고 415로 안내한다. 기존 API_SPEC의 HEIC 지원 문구를 구현 시 수정한다.
- 파일 본문 최대 15 MiB(15 × 1024 × 1024 bytes), 디코딩 전 이미지 크기 최대 20,000,000 pixels, 한 변 최대 10,000px. 애니메이션/다중 프레임은 415.
- multipart 전체 요청은 헤더·경계 오버헤드를 포함해 16 MiB로 제한한다. ASGI 수신 단계에서 누적 제한하여 Content-Length가 없는 요청도 차단한다. 파일을 모두 읽은 뒤 길이만 확인하는 방식은 충분하지 않다.
- MIME·확장자를 신뢰하지 않고 Pillow가 실제 형식을 확인한다. 모바일이 octet-stream을 보내더라도 실제 지원 이미지면 수락한다.
- 손상/빈 이미지 400, 바이트·픽셀 제한 초과 413. Pillow decompression-bomb 오류도 413으로 매핑한다.
- EXIF 방향 보정 → RGB/RGBA 정규화 → 종횡비 유지, 긴 변 1080px 이하로 축소(작은 사진 확대 없음). 색상 프로파일이 있으면 가능한 범위에서 sRGB 정규화하고 결과 PNG에서 원본 EXIF/GPS 등 메타데이터를 제거한다.
- 출력은 최대 1080px RGBA PNG. 기존 투명 입력의 alpha는 모델 결과와 합성하여 투명 영역이 다시 불투명해지지 않도록 한다.

### 4.2 세션과 동시 실행

- 기본 모델은 기존 Docker 의도와 일치하는 `u2net`. `REMBG_MODEL` 설정으로 바꿀 수 있게 하되 성능 비교 없이 자동으로 품질을 낮추지 않는다.
- lifespan에서 세션 한 번 생성 → 작은 입력으로 워밍업 → ready. 요청마다 세션을 만들거나 모델을 다운로드하지 않는다.
- 프로세스당 추론 1개, 대기열 없이 바쁘면 503 `AI_BUSY`, `Retry-After: 2`. 최초 배포는 Uvicorn worker 1개로 제한하여 모델 메모리 중복을 피한다.
- 검증 이후 CPU 작업 전체를 worker thread에서 실행하여 이벤트 루프를 막지 않는다. 슬롯은 작업의 실제 종료 시 해제한다.
- 클라이언트 취소/타임아웃은 실행 중인 ONNX 작업 중단을 보장하지 않는다. HTTP 요청 종료만으로 슬롯을 풀거나 다음 추론을 겹쳐 실행하지 않는다. 강제 실행시간 제한이 필요하면 별도 프로세스 격리가 후속 과제다.
- 모델 로딩 실패 시 서버는 health를 제공하지만 AI 호출은 503. 원본 PNG 변환을 누끼 성공으로 반환하는 폴백을 제거한다.
- `GET /health`는 루트 경로에 유지한다. 기존 service/version/rembg_available 필드 유지, `ai_ready: bool`, `model: string`, `status: healthy|degraded` 추가. 프로세스 생존 확인이므로 HTTP 200, AI 사용 가능 여부는 ai_ready로 판단한다.

### 4.3 전경 분석

1. 색상용 전경은 alpha >= 128. 이미지 리사이즈로 배경 RGB가 섞이지 않도록 원본 전경 픽셀을 먼저 선택한 후 최대 10,000개를 고정 seed로 샘플링한다.
2. 유효 전경이 32픽셀 미만이면 422 `NO_FOREGROUND`. 임계치는 설정 상수로 두고 작은 물체 실사진으로 조정한다.
3. NumPy로 K-Means 구현: K=min(3, 고유 샘플 색 수), 고정 seed, 최대 20회, RGB 중심 변화 1 미만이면 종료. 빈 클러스터는 제거하고 단색 입력은 별도 처리한다. 대규모 새 의존성 추가는 피한다.
4. 가장 큰 클러스터의 RGB 중심을 반올림·clamp하여 `#RRGGBB`로 반환한다. 동일 비중일 때 중심 RGB 사전순으로 고정한다. 이는 대표색이며 모든 무늬를 표현하지 않는다.
5. 가장 가까운 RGB 팔레트 색을 색상명으로 반환한다. 동률은 아래 순서 사용. 이번 주 색상명은 Black, White, Gray, Navy, Blue, Beige, Brown, Khaki, Green, Red, Pink, Yellow의 12개다.

| Black | White | Gray | Navy | Blue | Beige |
|---|---|---|---|---|---|
| #1E1E1E | #F5F5F5 | #808080 | #141E46 | #2864C8 | #E1CDAA |

| Brown | Khaki | Green | Red | Pink | Yellow |
|---|---|---|---|---|---|
| #784628 | #6B7A3C | #228B22 | #C82828 | #FFB6C1 | #FFD700 |

6. bbox는 alpha >=128 전경으로 계산한다. 초기 규칙은 bbox 높이/너비 0.8~1.4이면 상의, 1.6 초과면 하의 제안, 나머지는 null. 신발·원피스·아우터를 종횡비만으로 확정하지 않는다. 이 규칙은 정확도가 검증된 분류기가 아니다.
7. sub_category/season/pattern은 null. confidence는 하위 호환용 0.0(미보정)이며 UI에 정확도 %로 표시하지 않는다. `category_source`로 heuristic/unavailable을 명시한다.
8. 알파가 전부 255라는 이유만으로 실패 처리하지 않는다(화면을 가득 채운 옷일 수 있음). 배경 제거 품질은 실제 사진으로 별도 판정한다.

### 4.4 무상태 범위

AI 경로에서는 사진·결과·메타데이터를 DB, uploads, 로그에 저장하지 않는다. 모델 가중치 캐시는 허용한다. UploadFile은 프레임워크에서 임시 디스크로 spool될 수 있으므로 성공/실패/취소 모두 close하고, “RAM만 사용” 또는 “메모리 즉시 완전 삭제”를 보장한다고 쓰지 않는다. 컨테이너 임시 공간은 필요 시 tmpfs로 구성한다.

레거시 DB 및 API가 남아 있으므로 서버 전체를 완전 무상태라고 부르지 않는다. 이번 주 무상태 보장은 두 AI 엔드포인트에 한정한다. 레거시 삭제나 기존 사용자 DB 초기화는 하지 않는다.

## 5. API 확정안

`POST /api/v1/ai/segment-and-tag`, multipart `file` 하나. 200은 실제 배경 제거 및 분석 결과 검증에 성공한 경우에만 반환한다.

```json
{
  "clean_image_base64": "<PNG bytes의 순수 Base64, data URI 제외>",
  "detected_attributes": {
    "category": "상의",
    "sub_category": null,
    "color": "Blue",
    "color_hex": "#4689C4",
    "season": null,
    "pattern": null,
    "confidence": 0.0,
    "category_source": "heuristic"
  }
}
```

예시 category는 참고 제안이다. 값이 없는 경우 category=null, category_source=unavailable. 카테고리 표준은 모바일과 맞춘 상의/하의/아우터/신발/액세서리/원피스이며 과거 악세서리는 읽기 시 액세서리로 정규화한다.

`POST /api/v1/ai/remove-bg`는 같은 유효성·전경 검사 후 PNG 바이너리를 반환한다. 색상 K-Means는 생략 가능하다. 오류는 JSON이다.

오류 응답 통일: `{"detail":{"code":"AI_BUSY","message":"분석 요청이 많습니다. 잠시 후 다시 시도해 주세요."}}`

| HTTP | code | 앱 동작 |
|---|---|---|
| 400 | INVALID_IMAGE | 다른 사진 선택 안내, 기존 원본 유지 |
| 413 | IMAGE_TOO_LARGE | 더 작은 사진 선택 안내 |
| 415 | UNSUPPORTED_IMAGE | JPEG/PNG/WebP 안내 |
| 422 | NO_FOREGROUND | 의류가 잘 보이는 사진 선택 또는 수동 등록 |
| 422 | VALIDATION_ERROR | 필수 file 누락 등 요청 오류 |
| 503 | AI_NOT_READY / AI_BUSY | 재시도·수동 등록 |
| 500 | AI_PROCESSING_FAILED | 원본 보존, 재시도·수동 등록 |

FastAPI 기본 validation 응답은 AI 경로에서만 위 형태로 정규화하고 레거시 계약은 유지한다. 내부 예외 문자열·경로는 응답에 넣지 않는다. 앱은 기존 detail 문자열/알 수 없는 오류도 일반 오류로 처리한다.

## 6. 모바일·로컬 데이터 설계

### 6.1 네트워크와 상태 소유권

- `ApiService`에 Dio 주입 가능 생성자, `segmentAndTag(..., CancelToken)` 지원. typed `AiAnalysisResult`를 추가하고 map parsing을 화면에서 분리한다.
- timeout 초깃값 connect=10s, send=15s, receive=30s. 3초는 제품 성능 목표이며 네트워크 타임아웃과 구분한다.
- API_BASE_URL을 dart-define으로 설정, 기본값은 Android 에뮬레이터의 `http://10.0.2.2:8000/api/v1`. health는 URL의 origin에 `/health`를 결합한다. 실제 폰은 PC LAN IP를 명시한다.
- 분석 컨트롤러/provider가 요청 세대 번호와 CancelToken을 소유한다. 취소·교체·dispose 시 번호 증가 및 요청 취소. 응답 검증 전과 파일 쓰기 완료 후 모두 현재 세대를 확인한다.
- 세대마다 독립 draft를 사용한다. 오래된 응답이 만든 파일은 그 세대에서 제거하며 현재 draft의 clear/commit 대상에 섞지 않는다.
- UI는 화면 상태와 폼 입력만 담당한다. 기존 `closetProvider`는 저장·목록 갱신에 재사용한다.

### 6.2 응답 검증·저장

- 응답에 clean_image_base64 및 detected_attributes 객체가 있어야 한다. Base64 문법, decoded size <=8 MiB, PNG signature 및 실제 이미지 디코딩, 1080px/변 제한을 확인한다. JSON 응답 수신 바이트도 12 MiB 상한으로 제한하여 파싱 전 과대 응답을 거절한다.
- 잘못된 PNG/응답은 분석 실패로 처리하고 원본을 보존한다. 색상명은 허용 목록, Hex는 `^#[0-9A-Fa-f]{6}$`, category_source는 허용 enum으로 검증한다.
- 누끼 쓰기는 고유 임시 파일 → 쓰기/flush → 같은 디렉터리 rename → draft 추적으로 진행한다. 모든 예외에서 부분 파일을 정리한다.
- 파일 준비가 끝난 뒤에만 DB insert. DB 성공 후 draft.commit. DB 실패 시 파일은 재시도용 초안으로 보존하며 종료 때 제거한다.
- DB 성공 후 목록 새로고침만 실패한 경우 저장 실패로 재시도하여 중복 insert하지 않는다. commit 여부와 refresh 오류를 구분한다.
- 저장된 사진에 대한 기존 공유 경로 보호 및 샌드박스 외부 삭제 방지는 유지한다. 강제 종료 중 생긴 고아 파일의 시작 시 회수는 9주차 후속 과제로 기록한다.

### 6.3 color_hex 영속화

6주차 HSL 계산에 실제 색을 전달하기 위해 DB v2에 nullable `color_hex TEXT`를 추가한다. color는 이름/기존 사용자 자유 입력을 유지한다.

- onCreate에 컬럼 추가, onUpgrade에서 oldVersion<2이면 `ALTER TABLE clothes ADD COLUMN color_hex TEXT`.
- ClothesItem의 필드·생성자·fromMap·toMap, DAO, 등록/수정 폼과 테스트를 함께 반영한다.
- 기존 v1 행의 Hex는 null로 둔다. DB 삭제/재생성이나 기존 color 일괄 변환 금지.
- 이름/Hex는 하나의 편집 상태로 관리: AI는 둘 다 적용, 팔레트 선택은 기준 Hex 적용, 자유 입력으로 이름을 바꾸면 기존 Hex를 지운다. 수동 Hex 입력은 유효성 검사 후 허용한다.
- 기존 의류 수정은 이미지를 재분석하지 않는다. 사진 변경/기존 사진 재분석은 이번 주 범위에서 제외한다.

## 7. 파일별 작업 지도

| 묶음 | 수정/추가 대상 | 책임 |
|---|---|---|
| B1 서버 기반 | `backend/app/core/config.py`, `main.py`, `services/background_removal.py` | 모델 준비·동시성·health |
| B2 파이프라인 | 신규 `services/image_pipeline.py`, `services/vision_tagger.py` | 입력 검사·전처리·K-Means·결과 검증 |
| B3 API | `api/v1/endpoints/ai.py`, `schemas/ai.py`, `schemas/clothes.py` | 공통 파이프라인·스키마·오류 |
| B4 실행환경 | `backend/requirements.txt`, `Dockerfile`, `.env.example`, 루트 compose | 검증된 버전 고정·모델 준비 |
| M1 계약 | `mobile/lib/core/network/api_service.dart`, `core/constants/api_constants.dart`, 신규 `models/ai_analysis_result.dart` | typed 응답·취소·URL·크기 제한 |
| M2 데이터 | `models/clothes_item.dart`, `core/database/database_helper.dart`, 필요 시 `clothes_dao.dart` | color_hex 마이그레이션 |
| M3 등록 흐름 | 신규 `providers/clothes_analysis_provider.dart`, `screens/clothes_add_screen.dart` | 상태·세대·재시도·수동 입력 |
| M4 파일 | `core/storage/local_file_manager.dart`, `clothes_image_draft.dart` | 검증·부분 파일·소유권 |
| Q 검증 | backend/tests, mobile/test, 신규 성능 기록 | 회귀·실모델·기기 결과 분리 |

새 파일명은 제안이며 기존 구조에 더 적합하면 같은 책임으로 합칠 수 있다. import 시 모델 다운로드를 일으키지 않고 테스트에서 모델·네트워크·파일 계층을 주입할 수 있어야 한다.

## 8. 구현 순서와 통과 조건

| 단계 | 내용 | 통과 조건 |
|---|---|---|
| 0 | diff·환경 버전 기록, 최신 기존 테스트 실행, 3주차 기기 검증 | 기존 실패와 신규 실패 구분, 미검증 기록 |
| 1 | 오류/응답 계약, 전처리·세션·health | rembg 실패가 200이 아님, 준비 상태 정확 |
| 2 | K-Means·전경 bbox·실모델 smoke | 단색/다색/투명 배경 테스트, 실제 PNG 확인 |
| 3 | DB v2·typed client·등록 상태·파일 처리 | v1 업그레이드 보존, 취소·재시도·수동 등록 |
| 4 | Android E2E·성능·문서 동기화 | 검증표와 실측 수치 작성 |

5일 배분 예시: 1일차 단계0~1, 2일차 단계2, 3일차 단계3 데이터/통신, 4일차 단계3 UI/회귀, 5일차 단계4. 환경 설치나 모델 다운로드 지연은 작업 결과에 별도로 기록한다.

## 9. 검증과 완료 기준

### 자동화

- 서버: 정상 JPEG/PNG/WebP, 잘못된 바이트/빈 파일, multipart 누락, MIME 위장, HEIC/애니메이션, 파일/픽셀/전체 요청 상한, EXIF 회전.
- 모델 대역: 요청 간 세션 재사용, 준비 실패 503, 추론 실패 500, 바쁜 경우 503, 처리 중 health 응답 가능, 클라이언트 취소 후 실제 종료까지 슬롯 유지.
- 색상: 투명 배경 RGB 무시, 단색 정확값, 빨강70%+파랑30%는 평균 보라가 아닌 빨강 계열, 전경 없음, 고정 seed 재현성, 여백을 바꿔도 bbox 제안 유지.
- API: Base64 해독 후 실제 RGBA PNG, 크기·응답 필드·오류 코드, 두 엔드포인트 오류 일관성. 실제 모델 테스트는 별도 표시하고 일반 unit test에서 다운로드하지 않는다.
- 모바일: 잘못된 응답/PNG, timeout, 분석 취소 후 수동 저장, 재시도 dirty 필드 보존, 화면 종료 후 늦은 결과, A 취소→B 선택→A 완료, 누끼 쓰기 실패, DB 실패, 중복 저장 방지.
- DB: 실제 v1 파일 생성 후 v2 업그레이드, 기존 의류/코디/관계/파일 유지, Hex CRUD, 자유 입력 색 변경 시 stale Hex 제거.
- 기존 테스트 실행기 `run_tests.ps1`/`.bat` 회귀 및 Flutter analyze. UI 대역 테스트를 실기기 결과로 기록하지 않는다.

### 실제 모델·Android

동의받은 옷 사진 12장 이상(상의/하의/아우터/신발/원피스/액세서리, 밝은 옷·어두운 옷·무늬·복잡 배경 포함)을 고정한다. 사진 식별자별 배경 잔존, 옷 손실, 가장자리 품질, 대표색 타당성, 카테고리 제안 오분류를 기록한다. 배경 제거 기준은 옷의 주요 부분이 보존되고 배경 대부분이 제거되어 옷장 카드로 사용할 수 있는지다. 기본 성공 기준은 12장 중 10장 이상, 실패 사례는 숨기지 않는다. 이는 이번 프로젝트의 제안 평가 기준이며 외부 모델 성능 보장이 아니다.

Android에서 카메라/갤러리 → 분석 → 속성 보정 → 저장 → 강제 종료/재시작, 오프라인 수동 등록, 취소/재시도, 삭제 및 실제 내부 파일 정리를 확인한다. 기기명·OS·서버 실행환경을 기록한다. 에뮬레이터와 실기기 결과를 분리한다.

### 성능 측정

- 대상 CPU/RAM, OS, Python·rembg·ONNX 버전, 모델, 입력 해상도/크기, LAN 조건, 앱 빌드 모드를 기록한다.
- 시작/모델 로딩/워밍업 시간과 준비 후 요청 시간을 분리한다.
- 고정 사진 12장 × 3회 = 준비 후 36회, 동시 요청 1개. p50/p95/max, 오류 수를 보고한다. 목표는 준비된 환경에서 E2E p95 <=3,000ms.
- E2E는 로컬 사진 준비 후 업로드 시작부터 누끼 파일 저장 및 첫 화면 표시까지 측정한다. 서버 처리시간은 검증·전처리·추론·색상·인코딩을 별도 기록한다. 네트워크/클라이언트 시간은 같은 시계의 E2E와 서버 duration을 비교하며 호스트 간 wall clock을 빼지 않는다.
- 3초 미달이면 기능 완료와 성능 미달을 함께 보고하고 병목별 후속 조치를 적는다. cold start를 숨기거나 정확도를 낮춰 완료 판정하지 않는다.

### 최종 체크

- [ ] 실제 rembg 성공 결과만 200, 실패 시 수동 등록 가능
- [ ] 전경 K-Means와 12색/Hex 계약, 참고 카테고리·사용자 확인
- [ ] 입력/출력 제한, 모델 준비·동시성, AI 경로 무영구저장
- [ ] DB v1→v2 데이터 보존, Hex 저장·수정, 기존 CRUD 회귀 없음
- [ ] 취소·교체·늦은 응답·DB/파일 실패에서 저장 데이터 보호
- [ ] 자동화/실모델/에뮬레이터/실기기 결과 각각 기록
- [ ] 품질·3초 목표를 실측으로 판정
- [ ] `API_SPEC.md`, `ERD.md`, 실행 README와 신규 `WEEK4_REPORT.md` 동기화

## 10. 구현 환경 참고

현재 저장소 Docker는 Python 3.10, rembg는 하한만 지정한다. 조사 시점 rembg 공식 README는 Python >=3.11,<3.14를 명시한다. 구현 기본 방향은 Python 3.11 기반에서 rembg/ONNX/Pillow/NumPy 호환 조합을 설치·검증하고 그 버전을 고정하는 것이다. 설치되지 않은 최신 버전을 임의로 적지 않는다. 모델 파일도 선택한 버전에서 실제 사용하는 캐시 경로를 확인한다.

공식 rembg 사용법의 세션 재사용 방식을 따른다. Docker의 현재 모델 캐시 RUN 문자열은 실행 가능 여부를 빌드로 확인하고 검증 가능한 명령/스크립트로 정리한다. 모델 준비 실패를 경고만 출력하고 성공 빌드로 숨기지 않는다.

참고: [rembg 공식 저장소 및 Python 요구사항](https://github.com/danielgatis/rembg), [rembg 공식 사용법](https://github.com/danielgatis/rembg/blob/main/USAGE.md). 라이브러리 버전별 API는 설치 버전과 대조한다.

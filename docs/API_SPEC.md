# REST API 엔드포인트 명세서

기본 Base URL: `http://localhost:8000/api/v1`

---

## 1. 인증 (Authentication)

| Method | Endpoint | 설명 | 인증 필요 |
|---|---|---|---|
| `POST` | `/auth/register` | 신규 회원 가입 | No |
| `POST` | `/auth/login` | 로그인 및 JWT Access Token 발급 | No |
| `GET` | `/auth/me` | 현재 로그인된 사용자 정보 조회 | Yes (Bearer) |

---

## 2. 의류 관리 (Clothes)

| Method | Endpoint | 설명 | 인증 필요 |
|---|---|---|---|
| `POST` | `/clothes/upload-image` | 의류 사진 업로드 및 rembg 배경 제거, AI 속성 자동 분석 | Yes |
| `POST` | `/clothes` | 의류 최종 메타데이터 등록 | Yes |
| `GET` | `/clothes` | 보유 의류 목록 조회 (카테고리, 계절, 색상 필터링) | Yes |
| `GET` | `/clothes/{id}` | 특정 의류 상세 조회 | Yes |
| `PUT` | `/clothes/{id}` | 의류 정보 수정 | Yes |
| `DELETE` | `/clothes/{id}` | 의류 삭제 | Yes |

---

## 3. 코디 아카이빙 (Outfits)

| Method | Endpoint | 설명 | 인증 필요 |
|---|---|---|---|
| `POST` | `/outfits` | 코디 세트 생성 (포함된 의류 목록 + 착용 날씨 함께 저장) | Yes |
| `GET` | `/outfits` | 등록된 코디 목록 조회 | Yes |
| `GET` | `/outfits/{id}` | 특정 코디 상세 정보 조회 (구성 의류 및 날씨 기록 포함) | Yes |
| `DELETE` | `/outfits/{id}` | 코디 삭제 | Yes |

---

## 4. 날씨 및 날씨 맞춤 뷰어 (Weather & Weather Viewer)

| Method | Endpoint | 설명 | 인증 필요 |
|---|---|---|---|
| `GET` | `/weather/current` | 위도/경도 기반 실시간 날씨 및 기온 브라켓 정보 조회 | Yes |
| `GET` | `/weather/matching-outfits` | 현재 또는 지정 기온/기상에 맞는 과거 저장 코디 목록 조회 | Yes |

---

## 5. 코디 추천 엔진 (Recommendations)

| Method | Endpoint | 설명 | 인증 필요 |
|---|---|---|---|
| `POST` | `/recommendations/today` | 당일 날씨에 맞춘 상/하의/아우터 조화 코디 조합 추천 | Yes |
| `POST` | `/recommendations/pair` | 특정 의류 선택 시 함께 어울리는 옷장 속 아이템 추천 | Yes |

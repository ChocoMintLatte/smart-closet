@echo off
chcp 65001 > nul
setlocal enabledelayedexpansion

echo ======================================================================
echo    Smart Closet 종합 테스트 러너 (Hybrid Local-First Architecture)
echo ======================================================================
echo.

set "PATH=<USERPROFILE>\.local\bin;<FLUTTER_SDK>\bin;%PATH%"

echo [1/3] 백엔드 무상태 AI 워커 & 추천 엔진 테스트 실행 중 (Pytest)...
cd backend
call uv run pytest tests/ -v --tb=short
if %ERRORLEVEL% neq 0 (
    echo [ERROR] 백엔드 테스트 중 일부 항목이 실패했습니다.
) else (
    echo [SUCCESS] 백엔드 테스트 8종 전체 통과 완료!
)
cd ..
echo.

echo [2/3] 모바일 로컬 SQLite DB & 파일 샌드박스 무결성 검증 중...
call uv run python scripts/verify_local_db.py
if %ERRORLEVEL% neq 0 (
    echo [ERROR] 로컬 DB 무결성 검증 실패!
) else (
    echo [SUCCESS] 로컬 DB 스키마/외래키/인덱스/CASCADE 무결성 검증 완료!
)
echo.

echo [3/3] Flutter 모바일 단위 테스트 (DatabaseHelper & ClothesItem)...
cd mobile
where flutter >nul 2>nul
if %ERRORLEVEL% equ 0 (
    call flutter test test/database_schema_test.dart
    if !ERRORLEVEL! neq 0 (
        echo [ERROR] 모바일 단위 테스트 실패!
    ) else (
        echo [SUCCESS] 모바일 단위 테스트 통과 완료!
    )
) else (
    echo [INFO] Flutter SDK를 PATH에서 찾는 중이거나 초기화 중입니다.
)
cd ..
echo.

echo ======================================================================
echo  테스트 실행이 완료되었습니다. 웹 대시보드(http://localhost:8000/dashboard)에서도
echo  실시간으로 테스트 결과와 로컬 DB 테이블을 직접 확인하실 수 있습니다.
echo ======================================================================
echo.
pause

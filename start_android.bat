@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\start_android.ps1" -Visible -RunApp %*
if errorlevel 1 pause
exit /b %ERRORLEVEL%

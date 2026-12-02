@echo off
setlocal
cd /d "%~dp0"
where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter SDK was not found in PATH.
  pause
  exit /b 1
)
set "PUB_CACHE=%CD%\.pub-cache"
call flutter clean
if errorlevel 1 exit /b 1
call flutter pub get
if errorlevel 1 exit /b 1
echo.
echo OX Video Maker Android dependencies are ready.
pause

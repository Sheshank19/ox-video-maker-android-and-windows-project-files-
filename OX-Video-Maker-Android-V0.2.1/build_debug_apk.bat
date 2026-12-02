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
if errorlevel 1 goto :fail
call flutter pub get
if errorlevel 1 goto :fail
call flutter build apk --debug
if errorlevel 1 goto :fail
echo.
echo APK created at:
echo build\app\outputs\flutter-apk\app-debug.apk
pause
exit /b 0
:fail
echo Build failed.
pause
exit /b 1

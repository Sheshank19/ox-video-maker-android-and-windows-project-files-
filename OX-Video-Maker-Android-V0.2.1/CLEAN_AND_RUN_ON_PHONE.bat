@echo off
setlocal
cd /d "%~dp0"

where flutter >nul 2>nul
if errorlevel 1 (
  echo Flutter was not found in PATH.
  echo Expected Flutter at C:\src\flutter\bin or another PATH location.
  pause
  exit /b 1
)

rem Put Pub packages on the same drive as this project. This avoids the
rem Windows/Kotlin "this and base files have different roots" build crash.
set "PUB_CACHE=%CD%\.pub-cache"

echo Cleaning old build caches...
call flutter clean
if errorlevel 1 goto :fail

echo Downloading project packages...
call flutter pub get
if errorlevel 1 goto :fail

echo.
echo Connected devices:
call flutter devices
if errorlevel 1 goto :fail

echo.
set /p DEVICE_ID=Enter the Android device ID shown above: 
if "%DEVICE_ID%"=="" goto :fail

echo.
echo Building and installing OX Video Maker...
call flutter run -d %DEVICE_ID%
exit /b %errorlevel%

:fail
echo.
echo The setup/build stopped because of an error.
pause
exit /b 1

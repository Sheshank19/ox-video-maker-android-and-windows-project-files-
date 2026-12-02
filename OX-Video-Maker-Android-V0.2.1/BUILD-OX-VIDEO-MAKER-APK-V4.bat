@echo off
setlocal EnableExtensions
cd /d "%~dp0"

set "LOG=%CD%\BUILD_APK_LOG.txt"
set "OUT=%CD%\OX-Video-Maker-Android-v0.2.1.apk"
set "SRC=%CD%\build\app\outputs\flutter-apk\app-release.apk"

> "%LOG%" echo OX Video Maker APK Build Log
>> "%LOG%" echo Started: %date% %time%
>> "%LOG%" echo Project: %CD%
>> "%LOG%" echo.

cls
echo ==============================================
echo   OX VIDEO MAKER - BUILD SHAREABLE APK V4
echo ==============================================
echo.
echo Project folder:
echo %CD%
echo.
echo Build log:
echo %LOG%
echo.

if not exist "%CD%\pubspec.yaml" (
  echo ERROR: pubspec.yaml was not found in this folder.
  echo Put this BAT file in the ROOT of the working Flutter project.
  >> "%LOG%" echo ERROR: pubspec.yaml not found.
  goto :failed
)

where flutter >nul 2>&1
if errorlevel 1 (
  echo ERROR: Flutter is not available in PATH.
  echo Open Android Studio or PowerShell where flutter --version works and run this BAT from there.
  >> "%LOG%" echo ERROR: Flutter not found in PATH.
  goto :failed
)

echo [1/4] Cleaning previous build...
>> "%LOG%" echo [1/4] flutter clean
call flutter clean >> "%LOG%" 2>&1
if errorlevel 1 goto :command_failed

echo [2/4] Getting Flutter packages...
>> "%LOG%" echo [2/4] flutter pub get
call flutter pub get >> "%LOG%" 2>&1
if errorlevel 1 goto :command_failed

echo [3/4] Building release APK...
echo This can take several minutes on the first build.
>> "%LOG%" echo [3/4] flutter build apk --release
call flutter build apk --release >> "%LOG%" 2>&1
if errorlevel 1 goto :command_failed

echo [4/4] Preparing shareable APK...
>> "%LOG%" echo [4/4] Copying APK
if not exist "%SRC%" (
  echo ERROR: Flutter reported success but app-release.apk was not found.
  >> "%LOG%" echo ERROR: Missing expected APK: %SRC%
  goto :failed
)

copy /Y "%SRC%" "%OUT%" >> "%LOG%" 2>&1
if errorlevel 1 goto :command_failed

echo.
echo ==============================================
echo BUILD SUCCESSFUL
echo ==============================================
echo.
echo Share this file:
echo %OUT%
echo.
echo Your friend can install this APK directly on Android.
echo.
>> "%LOG%" echo SUCCESS: %OUT%
start "" explorer.exe /select,"%OUT%"
pause
exit /b 0

:command_failed
set "ERR=%ERRORLEVEL%"
echo.
echo FAILED with error code %ERR%.
>> "%LOG%" echo FAILED with error code %ERR%.
goto :failed

:failed
echo.
echo ==============================================
echo BUILD FAILED
echo ==============================================
echo.
echo Full details are in:
echo %LOG%
echo.
echo ---------- LAST LOG LINES ----------
powershell -NoProfile -ExecutionPolicy Bypass -Command "if (Test-Path -LiteralPath '%LOG%') { Get-Content -LiteralPath '%LOG%' -Tail 35 }"
echo ------------------------------------
echo.
echo This window will stay open.
pause
exit /b 1

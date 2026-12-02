@echo off
setlocal
cd /d "%~dp0"
title OX Video Maker
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1"
if errorlevel 1 (
  echo.
  echo Setup could not finish. Read the message above, then press any key.
  pause >nul
  exit /b 1
)
start "OX Video Maker" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0OXVideoMaker.ps1"
exit /b 0

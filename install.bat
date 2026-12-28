@echo off
title NameRnd - Installation
if not exist "%~dp0app\NameRnd.ps1" (
  echo.
  echo   Bitte zuerst das ZIP komplett entpacken!
  echo   ^(Rechtsklick ^> "Alle extrahieren"^)
  echo.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0app\setup.ps1" -Mode install
pause

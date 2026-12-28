@echo off
title NameRnd
if not exist "%~dp0app\NameRnd.ps1" (
  echo.
  echo   Bitte zuerst das ZIP komplett entpacken!
  echo   ^(Rechtsklick ^> "Alle extrahieren"^)
  echo.
  pause
  exit /b 1
)
start "" conhost.exe powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0app\NameRnd.ps1"
exit /b 0

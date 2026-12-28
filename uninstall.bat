@echo off
title NameRnd - Deinstallation
set "SETUP=%~dp0app\setup.ps1"
if not exist "%SETUP%" set "SETUP=%LOCALAPPDATA%\Programs\NameRnd\setup.ps1"
if not exist "%SETUP%" (
  echo.
  echo   NameRnd ist nicht installiert.
  echo.
  pause
  exit /b 1
)
rem Aus dem Programmordner herausgehen und alles in EINER Zeile ausfuehren:
rem diese Datei kann sich dabei selbst loeschen.
cd /d "%TEMP%"
powershell -NoProfile -ExecutionPolicy Bypass -File "%SETUP%" -Mode uninstall & pause & exit /b

@echo off
rem Diagnostic de la VM Home Assistant (lecture seule, demande les droits administrateur).
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\diagnostic_home_assistant.ps1"
echo.
pause

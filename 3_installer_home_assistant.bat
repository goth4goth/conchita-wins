@echo off
rem Installe Home Assistant OS dans Hyper-V (demande les droits administrateur).
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\installer_home_assistant.ps1"
echo.
pause

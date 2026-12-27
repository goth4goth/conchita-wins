@echo off
rem Rend le cable Ethernet a Windows (jeux) et garde Home Assistant en marche a cote.
rem Relancable sans risque ; si Valorant est ouvert, fait seulement le bilan.
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
  exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\installer_home_assistant.ps1" -Reseau
echo.
pause

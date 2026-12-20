@echo off
rem Accelere le reseau de la VM Home Assistant (reversible : 5_accelerer_reseau_vm.bat annuler).
net session >nul 2>&1
if errorlevel 1 (
  powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0' -ArgumentList '%1'"
  exit /b
)
if /i "%1"=="annuler" (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\reglage_reseau_vm.ps1" -Annuler
) else (
  powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\reglage_reseau_vm.ps1"
)
echo.
pause

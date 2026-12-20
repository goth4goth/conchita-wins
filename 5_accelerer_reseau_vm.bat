@echo off
rem Accelere le reseau de la VM Home Assistant (reversible : 5_accelerer_reseau_vm.bat annuler).
net session >nul 2>&1
if not errorlevel 1 goto admin
if /i "%~1"=="annuler" goto elever_annuler
powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0'"
exit /b
:elever_annuler
powershell -NoProfile -Command "Start-Process -Verb RunAs -FilePath '%~f0' -ArgumentList 'annuler'"
exit /b
:admin
if /i "%~1"=="annuler" goto annuler
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\reglage_reseau_vm.ps1"
goto fin
:annuler
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\reglage_reseau_vm.ps1" -Annuler
:fin
echo.
pause

@echo off
rem Demarre la machine virtuelle Home Assistant en arriere-plan (sans fenetre).
rem A placer dans le Planificateur de taches : "Lorsque j'ouvre une session" (GUIDE etape 4).
setlocal
set "VBOX=%ProgramFiles%\Oracle\VirtualBox\VBoxManage.exe"
set "VM=Home Assistant"
set "LOG=%~dp0outils\demarrage_ha.log"
if not exist "%VBOX%" (
  echo %date% %time% ERREUR VirtualBox introuvable : "%VBOX%" >> "%LOG%"
  exit /b 1
)
"%VBOX%" showvminfo "%VM%" --machinereadable | findstr /i "VMState=\"running\"" >nul
if not errorlevel 1 (
  echo %date% %time% deja demarree >> "%LOG%"
  exit /b 0
)
timeout /t 30 /nobreak >nul
"%VBOX%" startvm "%VM%" --type headless >> "%LOG%" 2>&1
echo %date% %time% demarrage demande, code %errorlevel% >> "%LOG%"

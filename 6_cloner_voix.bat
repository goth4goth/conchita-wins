@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
echo === Conchita WINS : clonage de voix (accents) ===
echo.
echo Ce script genere les phrases creoles / baraki avec TA voix (ou celle d'une personne D'ACCORD)
echo a partir de enregistrements\modele_creole.m4a et enregistrements\modele_baraki.m4a (15 a 30 s).
echo Modele XTTS v2 de Coqui : licence NON COMMERCIALE (usage prive a la maison : OK).
echo Premiere fois : environ 2 Go a telecharger (une seule fois), puis quelques minutes.
echo Tout est note dans outils\clonage.log
echo.
if not exist "enregistrements" mkdir "enregistrements"

rem --- Python 3.12 (ou 3.11) dedie ; torch 2.8 (sans torchcodec, qui exige FFmpeg sous Windows) ---
set "PYC="
py -3.12 --version >nul 2>nul && set "PYC=py -3.12"
if not defined PYC py -3.11 --version >nul 2>nul && set "PYC=py -3.11"
if not defined PYC (
  echo Installation de Python 3.12 a cote de ta version actuelle ^(elle n'est pas modifiee^)...
  py install 3.12
  py -3.12 --version >nul 2>nul && set "PYC=py -3.12"
)
if not defined PYC (
  echo [ERREUR] Python 3.12 introuvable. Installe-le depuis https://www.python.org/downloads/release/python-3129/
  echo puis relance ce fichier.
  pause & exit /b 1
)
%PYC% --version

if not exist "outils\.venv_clone\Scripts\python.exe" (
  echo Preparation de l'environnement de clonage ^(une seule fois^)...
  %PYC% -m venv "outils\.venv_clone" || (echo [ERREUR] creation venv & pause & exit /b 1)
)
set "VPY=outils\.venv_clone\Scripts\python.exe"
"%VPY%" -c "import TTS, torch" >nul 2>nul
if errorlevel 1 (
  echo Installation du moteur de clonage ^(torch CPU + coqui-tts^), patience...
  "%VPY%" -m pip install -q --disable-pip-version-check --upgrade pip
  "%VPY%" -m pip install --disable-pip-version-check "torch==2.8.0" "torchaudio==2.8.0" --index-url https://download.pytorch.org/whl/cpu || (echo [ERREUR] installation de torch & pause & exit /b 1)
  "%VPY%" -m pip install --disable-pip-version-check coqui-tts pyyaml imageio-ffmpeg || (echo [ERREUR] installation de coqui-tts & pause & exit /b 1)
)
set "COQUI_TOS_AGREED=1"
"%VPY%" "outils\cloner_voix.py" %*
if %errorlevel% neq 0 (echo.& echo [ATTENTION] Le clonage ne s'est pas termine : envoie outils\clonage.log a Claude.)
echo.
echo Ensuite : lance 1_generer_sons.bat pour convertir les voix clonees, ecoute-les, puis dis-le a Claude.
pause

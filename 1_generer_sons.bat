@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
where py >nul 2>nul && (set "PY=py -3") || (set "PY=python")
%PY% --version >nul 2>nul
if errorlevel 1 (
  echo [ERREUR] Python n'est pas installe.
  echo Installe-le depuis https://www.python.org/downloads/ en cochant "Add python.exe to PATH", puis relance.
  pause & exit /b 1
)
if not exist "outils\.venv\Scripts\python.exe" (
  echo Premiere utilisation : preparation de l'environnement...
  %PY% -m venv "outils\.venv" || (echo [ERREUR] creation venv & pause & exit /b 1)
)
"outils\.venv\Scripts\python.exe" -m pip install -q --disable-pip-version-check -r "outils\requirements.txt" || (echo [ERREUR] installation des modules & pause & exit /b 1)
"outils\.venv\Scripts\python.exe" "outils\generer_sons.py" %*
echo.
echo Ecoute les sons dans le dossier docs\sons, puis lance 2_verifier_sons.bat
start "" "docs\sons"
pause

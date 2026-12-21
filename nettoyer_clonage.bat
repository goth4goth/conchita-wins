@echo off
chcp 65001 >nul
setlocal
cd /d "%~dp0"
set "LOG=outils\nettoyage.log"
echo === Conchita WINS : nettoyage de l'ancien clonage de voix (1.5.x) ===
echo Ne supprime QUE ce que 6_cloner_voix.bat avait installe. Le reste du PC n'est pas touche.
echo Tout est note dans %LOG%
echo.
echo [%date% %time%] debut du nettoyage>>"%LOG%"

call :supprimer "outils\.venv_clone" "environnement de clonage"
call :supprimer "outils\modeles_voix" "modele de voix"
call :supprimer "%LOCALAPPDATA%\tts\tts_models--multilingual--multi-dataset--xtts_v2" "modele XTTS (cache coqui)"
call :supprimer "%USERPROFILE%\.cache\huggingface\hub\models--coqui--XTTS-v2" "modele XTTS (cache Hugging Face)"
if exist "outils\clonage.log" del /q "outils\clonage.log"
if exist "outils\clonage_plantage.log" del /q "outils\clonage_plantage.log"

rem --- cache de pip : seulement des fichiers telecharges (torch...), retelechargeables si besoin ---
set "PIPMO=0"
for /f %%m in ('powershell -NoProfile -Command "[int]((Get-ChildItem -Recurse -Force -ErrorAction SilentlyContinue '%LOCALAPPDATA%\pip\cache' | Measure-Object Length -Sum).Sum/1MB)"') do set "PIPMO=%%m"
echo Cache de pip : %PIPMO% Mo
if not "%PIPMO%"=="0" (
  py -m pip cache purge >nul 2>nul
  if exist "%LOCALAPPDATA%\pip\cache" rmdir /s /q "%LOCALAPPDATA%\pip\cache" 2>nul
  echo   vide.
  echo cache pip : %PIPMO% Mo liberes>>"%LOG%"
)

rem --- Python 3.12 : installe par 6_cloner_voix.bat s'il n'existait pas avant. Le projet utilise Python 3.14. ---
py -3.12 --version >nul 2>nul
if errorlevel 1 goto fin
echo.
echo Python 3.12 est installe sur le PC. Le projet n'en a plus besoin ^(il utilise Python 3.14^).
echo Si TU l'utilises pour autre chose, reponds N.
choice /C ON /N /M "Desinstaller Python 3.12 ? [O/N] "
if errorlevel 2 (
  echo Python 3.12 garde.>>"%LOG%"
  goto fin
)
py uninstall 3.12
py -3.12 --version >nul 2>nul && (echo Python 3.12 toujours present.>>"%LOG%") || (echo Python 3.12 desinstalle.>>"%LOG%")

:fin
echo.
if exist "outils\.venv_clone" (
  echo [ATTENTION] Quelques fichiers de outils\.venv_clone sont encore verrouilles par Windows.
  echo Redemarre le PC puis relance ce fichier une fois.
  echo .venv_clone encore present ^(fichiers verrouilles^)>>"%LOG%"
) else (
  echo Nettoyage termine.
)
echo [%date% %time%] fin du nettoyage>>"%LOG%"
pause
exit /b 0

:supprimer
if not exist "%~1" exit /b 0
for /f %%m in ('powershell -NoProfile -Command "[int]((Get-ChildItem -Recurse -Force -ErrorAction SilentlyContinue '%~1' | Measure-Object Length -Sum).Sum/1MB)"') do set "MO=%%m"
rmdir /s /q "%~1" 2>nul
if exist "%~1" (
  echo %~2 : %MO% Mo, en partie verrouille
  echo %~2 ^(%~1^) : en partie verrouille>>"%LOG%"
) else (
  echo %~2 : %MO% Mo liberes
  echo %~2 ^(%~1^) : %MO% Mo liberes>>"%LOG%"
)
exit /b 0

@echo off
title Photo Sorter
cd /d "%~dp0"
rem No arguments: open the Photo Sorter app window. "PhotoSorter.bat menu" gives the old text menu.
rem With an action (start, stop, batch, ...): run it without any questions; used by the app window.
set "ACTION=%~1"
if "%ACTION%"=="" (
  start "" wscript.exe "%~dp0PhotoSorter.vbs"
  exit /b 0
)
set "NOPAUSE="
if /i not "%ACTION%"=="menu" set "NOPAUSE=1"
call "%~dp0_paths.bat" || goto fail
set /p APPVER=<"%~dp0VERSION"
if /i "%ACTION%"=="menu" goto menu
for %%A in (stopbestshot start stop update updateimmich update-immich batch apply undo rejects change restart find logs lowmem) do if /i "%ACTION%"=="%%A" goto %%A
echo Unknown action: %ACTION%
exit /b 1

:fail
if not defined NOPAUSE pause
exit /b 1

:menu
cls
echo ==========================================
echo   PHOTO SORTER %APPVER%   HDD: %HDD_ROOT%
echo   Photos folder:    %PHOTOS_PATH%
echo   Low-memory mode:  %LOWMEM%
echo ==========================================
echo   1. Start  (opens the Google Photos style view)
echo   2. Stop   (do this before unplugging the HDD)
echo   3. Update everything (Photo Sorter + Immich, keeps your settings and photos)
echo   4. Best shots: next batch of 100 photos (preview, moves nothing)
echo   5. Apply this batch (move the extra clicks to a rejects folder)
echo   6. Undo last Apply
echo   7. Open the rejects folder
echo   8. Change photos folder
echo   9. Best shots: start over from the first photo
echo  10. Best shots: check ALL photos in one long run
echo  11. Status and error log (saves logs.txt to send for help)
echo  12. Switch low-memory mode ON/OFF
echo   0. Exit
echo.
set "c="
set /p c=Choose a number: 
if "%c%"=="1" goto start
if "%c%"=="2" goto stop
if "%c%"=="3" goto update
if "%c%"=="4" goto batch
if "%c%"=="5" goto apply
if "%c%"=="6" goto undo
if "%c%"=="7" goto rejects
if "%c%"=="8" goto change
if "%c%"=="9" goto restart
if "%c%"=="10" goto find
if "%c%"=="11" goto logs
if "%c%"=="12" goto lowmem
if "%c%"=="0" exit /b 0
goto menu

:start
call :ensuredb || goto done
docker compose up -d immich-server immich-machine-learning redis database || goto done
> "%~dp0last-pc.txt" echo %COMPUTERNAME%
call :autojobs
echo Waiting for Immich to come up...
ping -n 21 127.0.0.1 >nul
start "" http://localhost:2283
echo Running at http://localhost:2283 . First time: create your account, then
echo Administration ^> External Libraries ^> Create ^> Import path: type exactly  /external/photos  ^> Scan.
echo Do not type E:\ or any drive letter there.
if defined WHOLE_DRIVE echo Your photos folder is the WHOLE HDD. In that External Library, open Exclusion patterns and add:  **/%APP_REL%/**
goto done

:stop
call :stopbestshot
docker exec immich_postgres pg_isready -U postgres >nul 2>&1
if not errorlevel 1 (
  echo Saving a backup of your library to the HDD so any PC can pick it up...
  docker exec immich_postgres sh /photosorter/db-tools.sh backup
)
docker compose --profile tools down
echo Stopped. Safe to unplug the HDD.
goto done

:update
echo Updating. Photo Sorter closes now and opens again by itself when the update is done...
copy /y "%~dp0_selfupdate.ps1" "%TEMP%\photosorter-selfupdate.ps1" >nul
start "Photo Sorter update" powershell -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\photosorter-selfupdate.ps1" -AppDir "%~dp0."
exit

:update-immich
:updateimmich
echo Downloading the newest Immich v3 and rebuilding the best-shot tool...
docker compose pull immich-server immich-machine-learning redis database || goto done
docker compose --profile tools build --pull bestshot
docker compose up -d immich-server immich-machine-learning redis database
call :autojobs
docker image prune -f >nul
echo Update done. Photo Sorter version: %APPVER%
rem Started by an older updater: open the new app window
if /i "%~2"=="" if /i "%ACTION%"=="update-immich" start "" wscript.exe "%~dp0PhotoSorter.vbs"
goto done
:batch
if not defined KEEP set "KEEP=1"
if not defined NOPAUSE set /p KEEP=Keep how many best shots per group? (1 or 2, Enter = %KEEP%): 
set "BATCH=100"
call :bestshotready || goto done
if not exist "%~dp0bestshot-data\photo-list.txt" call :listphotos || goto done
call :stopbestshot
docker compose --profile tools run --rm --name photosorter-bestshot -e BATCH=%BATCH% bestshot batch || goto done
if exist "%~dp0bestshot-data\report.html" start "" "%~dp0bestshot-data\report.html"
echo Check the report. Then press Apply, or Check next 100 again to skip this batch.
goto done

:stopbestshot
rem Stop any best-shot run that is still going (for example one that was cancelled)
for /f %%i in ('docker ps -aq --filter "ancestor=photosorter-bestshot" 2^>nul') do docker rm -f %%i >nul 2>&1
exit /b 0

:bestshotready
docker image inspect photosorter-bestshot >nul 2>&1 && exit /b 0
echo Setting up the best-shot tool (first time only, a few minutes)...
docker compose --profile tools build bestshot
exit /b %errorlevel%

:listphotos
rem Listing lakhs of files is much faster on Windows than through Docker, so do it here.
echo Making the list of all your photos (only after a fresh start, a few minutes for lakhs of files)...
if not exist "%~dp0bestshot-data" mkdir "%~dp0bestshot-data"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_listphotos.ps1" -Root "%PHOTOS_PATH%" -AppDir "%~dp0." -Out "%~dp0bestshot-data\photo-list-win.txt"
exit /b %errorlevel%

:restart
docker compose --profile tools run --rm bestshot restart
goto done

:find
if not defined KEEP set "KEEP=1"
if not defined NOPAUSE set /p KEEP=Keep how many best shots per group? (1 or 2, Enter = %KEEP%): 
echo Scanning. The first run on lakhs of photos takes hours; you can close this window
echo and run it again later, it continues where it stopped.
call :bestshotready || goto done
call :listphotos || goto done
call :stopbestshot
docker compose --profile tools run --rm --name photosorter-bestshot bestshot scan || goto done
if exist "%~dp0bestshot-data\report.html" start "" "%~dp0bestshot-data\report.html"
goto done

:apply
echo This MOVES the red-marked shots from the last report into bestshot-data\_similar_rejects.
echo Nothing is deleted. You can Undo.
if defined NOPAUSE goto applygo
set "ok="
set /p ok=Type YES to continue: 
if /i not "%ok%"=="YES" goto menu
:applygo
docker compose --profile tools run --rm --name photosorter-bestshot bestshot apply
echo If Immich is running, open its External Library and click Scan so it notices.
goto done

:undo
docker compose --profile tools run --rm bestshot undo
goto done

:rejects
if exist "%~dp0bestshot-data\_similar_rejects" (start "" "%~dp0bestshot-data\_similar_rejects") else echo No rejects yet.
goto done

:change
del "photos-folder.txt" 2>nul
call "%~dp0_paths.bat"
echo If Immich was running, choose 2 (Stop) then 1 (Start) to use the new folder.
goto done

:logs
echo Collecting status and the last 300 lines of each part's log...
> "%~dp0logs.txt" echo ===== STATUS =====
docker compose ps -a >> "%~dp0logs.txt" 2>&1
for %%S in (immich-server immich-machine-learning database redis) do (
  >> "%~dp0logs.txt" echo.
  >> "%~dp0logs.txt" echo ===== %%S =====
  docker compose logs --no-color --tail 300 %%S >> "%~dp0logs.txt" 2>&1
)
if not defined NOPAUSE start "" notepad "%~dp0logs.txt"
echo Saved to logs.txt in the PhotoSorter folder. Send a screenshot of the STATUS part and any red ERROR lines.
goto done

:lowmem
del "%~dp0lowmem.on" 2>nul
if exist "%~dp0lowmem.off" (del "%~dp0lowmem.off") else (> "%~dp0lowmem.off" echo off)
call "%~dp0_paths.bat"
echo Low-memory mode is now %LOWMEM%. Restarting Immich so it takes effect...
docker compose -f docker-compose.yml -f docker-compose.lowmem.yml down
docker compose up -d immich-server immich-machine-learning redis database
call :autojobs
goto done

:autojobs
rem Starts Immich's jobs by itself (library scan, thumbnails, metadata, then faces and search) so nothing
rem has to be clicked in Administration > Jobs. Runs hidden from TEMP and quits by itself after Stop.
if not exist "%~dp0_autojobs.ps1" exit /b 0
copy /y "%~dp0_autojobs.ps1" "%TEMP%\photosorter-autojobs.ps1" >nul
start "" /D "%TEMP%" /MIN powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%TEMP%\photosorter-autojobs.ps1" -AppDir "%~dp0."
echo Immich's jobs (scan, thumbnails, metadata, faces, search) start by themselves in a minute.
exit /b 0

:ensuredb
rem Moving between PCs: the database lives on each PC, its backups live on the HDD.
rem If this PC has no database yet, or the HDD was last used on another PC, load the newest backup from the HDD.
set "LASTPC="
if exist "%~dp0last-pc.txt" set /p LASTPC=<"%~dp0last-pc.txt"
set "NEWEST="
for /f "delims=" %%F in ('dir /b /a-d /o-d "%~dp0library\backups\*.sql.gz" 2^>nul') do if not defined NEWEST set "NEWEST=%%F"
docker volume inspect immich_pgdata >nul 2>&1
if errorlevel 1 (
  if defined NEWEST (
    echo New PC: loading your library from the HDD, nothing needs rescanning...
    goto restoredb
  )
  exit /b 0
)
if not defined LASTPC exit /b 0
if /i "%LASTPC%"=="%COMPUTERNAME%" exit /b 0
if not defined NEWEST exit /b 0
echo This HDD was last used on %LASTPC%. Loading the newer library from the HDD...
docker compose up -d database
call :waitdb || exit /b 1
echo Keeping a copy of this PC's older library first, just in case...
docker exec immich_postgres sh /photosorter/db-tools.sh backup stale-%COMPUTERNAME%
docker compose --profile tools down
docker volume rm immich_pgdata >nul
goto restoredb

:restoredb
echo Restoring from %NEWEST% (a few minutes)...
docker compose create immich-server immich-machine-learning redis database
docker compose start database
call :waitdb || exit /b 1
docker exec immich_postgres sh /photosorter/db-tools.sh restore "%NEWEST%"
if errorlevel 1 (
  echo.
  echo Restore failed. Nothing on the HDD was changed. Choose 11 and send logs.txt for help.
  docker compose down
  docker volume rm immich_pgdata >nul 2>&1
  exit /b 1
)
echo Library restored. Your albums, people and settings are back.
exit /b 0

:waitdb
for /l %%i in (1,1,60) do (
  docker exec immich_postgres pg_isready -U postgres >nul 2>&1 && exit /b 0
  ping -n 3 127.0.0.1 >nul
)
echo The database did not start in time.
exit /b 1

:done
if defined NOPAUSE exit /b 0
echo.
pause
goto menu

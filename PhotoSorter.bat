@echo off
title Photo Sorter
cd /d "%~dp0"
call "%~dp0_paths.bat" || (pause & exit /b 1)
set /p APPVER=<"%~dp0VERSION"
if /i "%~1"=="update-immich" goto updateimmich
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
docker compose up -d immich-server immich-machine-learning redis database || goto done
echo Waiting for Immich to come up...
timeout /t 20 >nul
start "" http://localhost:2283
echo Running at http://localhost:2283 . First time: create your account, then
echo Administration ^> External Libraries ^> Create ^> Import path: type exactly  /external/photos  ^> Scan.
echo Do not type E:\ or any drive letter there.
goto done

:stop
docker compose --profile tools down
echo Stopped. Safe to unplug the HDD.
goto done

:update
echo Updating. This window closes and a new one opens when done...
copy /y "%~dp0_selfupdate.ps1" "%TEMP%\photosorter-selfupdate.ps1" >nul
start "Photo Sorter update" powershell -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\photosorter-selfupdate.ps1" -AppDir "%~dp0."
exit

:updateimmich
echo Downloading the newest Immich v3 and rebuilding the best-shot tool...
docker compose pull immich-server immich-machine-learning redis database || goto done
docker compose --profile tools build --pull bestshot
docker compose up -d immich-server immich-machine-learning redis database
docker image prune -f >nul
echo Update done. Photo Sorter version: %APPVER%
goto done
:batch
if not defined KEEP set "KEEP=1"
set /p KEEP=Keep how many best shots per group? (1 or 2, Enter = %KEEP%): 
set "BATCH=100"
docker compose --profile tools run --rm -e BATCH=%BATCH% bestshot batch
if exist "%~dp0bestshot-data\report.html" start "" "%~dp0bestshot-data\report.html"
echo Check the report. Then choose 5 to apply, or 4 again to skip to the next batch.
goto done

:restart
docker compose --profile tools run --rm bestshot restart
goto done

:find
if not defined KEEP set "KEEP=1"
set /p KEEP=Keep how many best shots per group? (1 or 2, Enter = %KEEP%): 
echo Scanning. The first run on lakhs of photos takes hours; you can close this window
echo and run it again later, it continues where it stopped.
docker compose --profile tools run --rm bestshot scan
if exist "%~dp0bestshot-data\report.html" start "" "%~dp0bestshot-data\report.html"
goto done

:apply
echo This MOVES the red-marked shots from the last report into bestshot-data\_similar_rejects.
echo Nothing is deleted. You can Undo.
set "ok="
set /p ok=Type YES to continue: 
if /i not "%ok%"=="YES" goto menu
docker compose --profile tools run --rm bestshot apply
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
start "" notepad "%~dp0logs.txt"
echo Saved to logs.txt in the PhotoSorter folder. Send a screenshot of the STATUS part and any red ERROR lines.
goto done

:lowmem
del "%~dp0lowmem.on" 2>nul
if exist "%~dp0lowmem.off" (del "%~dp0lowmem.off") else (> "%~dp0lowmem.off" echo off)
call "%~dp0_paths.bat"
echo Low-memory mode is now %LOWMEM%. Restarting Immich so it takes effect...
docker compose -f docker-compose.yml -f docker-compose.lowmem.yml down
docker compose up -d immich-server immich-machine-learning redis database
goto done

:done
echo.
pause
goto menu

@echo off
title Photo Sorter - WSL memory settings
echo This gives Docker a fixed share of your RAM plus 8 GB of swap, so big scans don't crash.
for /f %%M in ('powershell -NoProfile -Command "[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory/1GB)"') do set RAM=%%M
set /a MEM=RAM*6/10
if %MEM% LSS 4 set MEM=4
if /i "%~1"=="quiet" if exist "%USERPROFILE%\.wslconfig" exit /b 0
echo This PC has about %RAM% GB RAM. Docker will get %MEM% GB + 8 GB swap.
if exist "%USERPROFILE%\.wslconfig" (
  copy /y "%USERPROFILE%\.wslconfig" "%USERPROFILE%\.wslconfig.bak" >nul
  echo Your old settings were saved as %USERPROFILE%\.wslconfig.bak
)
> "%USERPROFILE%\.wslconfig" echo [wsl2]
>> "%USERPROFILE%\.wslconfig" echo memory=%MEM%GB
>> "%USERPROFILE%\.wslconfig" echo swap=8GB
if /i "%~1"=="quiet" exit /b 0
echo.
echo Done. Now: quit Docker Desktop (right-click its tray icon ^> Quit), wait 10 seconds,
echo open Docker Desktop again, then use Photo Sorter option 1 (Start).
wsl --shutdown
pause

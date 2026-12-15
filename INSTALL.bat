@echo off
title Photo Sorter - Install
cd /d "%~dp0"
echo ===== Photo Sorter installer =====
rem Give Docker a safe share of RAM on this PC (only if not set already)
call "%~dp0SET-WSL-MEMORY.bat" quiet
rem Docker Desktop needs WSL (Windows Subsystem for Linux). Install it first if it is missing.
wsl --status >nul 2>&1
if errorlevel 1 (
  echo WSL is not installed. Installing it now - click YES on the admin prompt...
  powershell -NoProfile -Command "Start-Process wsl.exe -ArgumentList '--install','--no-distribution' -Verb RunAs -Wait"
  echo.
  echo WSL installed. RESTART the PC now, then double-click INSTALL.bat again to continue.
  echo If it said "virtualization is not enabled", turn on Virtualization ^(VT-x / SVM^) in your BIOS first.
  pause & exit /b 0
)
docker --version >nul 2>&1
if errorlevel 1 (
  echo Docker Desktop is not installed on this PC. Installing it now (needs admin, about 600 MB^)...
  winget install -e --id Docker.DockerDesktop --accept-package-agreements --accept-source-agreements
  if errorlevel 1 (
    echo Automatic install failed. Download it from https://www.docker.com/products/docker-desktop/ , install it, then run INSTALL.bat again.
    start "" https://www.docker.com/products/docker-desktop/
    pause & exit /b 1
  )
  echo.
  echo Docker Desktop is installed. RESTART the PC, open Docker Desktop once and accept its terms,
  echo then double-click INSTALL.bat again to finish.
  pause & exit /b 0
)
call "%~dp0_paths.bat" || (pause & exit /b 1)
echo Turning off Windows Search indexing for this HDD (it blocks safe unplug) - click YES if asked...
powershell -NoProfile -Command "Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File','%~dp0_noindex.ps1','-Drive','%~d0'"
echo Downloading Immich and building the best-shot tool (first time only, about 2-3 GB)...
docker compose pull immich-server immich-machine-learning redis database || (pause & exit /b 1)
docker compose --profile tools build bestshot || (pause & exit /b 1)
echo Creating a "Photo Sorter" shortcut on your desktop...
powershell -NoProfile -Command "$s=(New-Object -ComObject WScript.Shell).CreateShortcut([Environment]::GetFolderPath('Desktop')+'\Photo Sorter.lnk'); $s.TargetPath='wscript.exe'; $s.Arguments='\"%~dp0PhotoSorter.vbs\"'; $s.WorkingDirectory='%~dp0'; $s.IconLocation='%SystemRoot%\System32\imageres.dll,108'; $s.Save()"
echo.
echo Install finished. Starting Photo Sorter...
echo Opening the Photo Sorter app...
start "" wscript.exe "%~dp0PhotoSorter.vbs" start

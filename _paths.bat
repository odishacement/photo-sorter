@echo off
rem Works out every path from wherever this HDD is plugged in, so the drive letter can change freely.
cd /d "%~dp0"
set "HDD_ROOT=%~d0/"
set "APP_REL=%~p0"
set "APP_REL=%APP_REL:~1,-1%"
set "APP_REL=%APP_REL:\=/%"
set "WORK_REL=%APP_REL%/bestshot-data"
rem Low-memory mode is ON unless the file lowmem.off exists (menu option 12 switches it)
set "COMPOSE_FILE=docker-compose.yml;docker-compose.lowmem.yml"
set "LOWMEM=ON"
if exist "%~dp0lowmem.off" set "COMPOSE_FILE=docker-compose.yml"
if exist "%~dp0lowmem.off" set "LOWMEM=OFF"
rem First run: create the settings file with a random database password
if not exist "%~dp0.env" powershell -NoProfile -Command "$p=-join ((48..57)+(97..122) | Get-Random -Count 24 | %%{[char]$_}); (Get-Content '%~dp0env.template') -replace 'CHANGEME',$p | Set-Content -Encoding ascii '%~dp0.env'"
if not exist "photos-folder.txt" call :pick
if not exist "photos-folder.txt" (
  echo No folder selected. Run again and pick your photos folder.
  exit /b 1
)
set "PHOTOS_REL="
set /p PHOTOS_REL=<"photos-folder.txt"
if not defined PHOTOS_REL set "PHOTOS_REL=\"
set "PHOTOS_REL=%PHOTOS_REL:\=/%"
if "%PHOTOS_REL:~0,1%"=="/" set "PHOTOS_REL=%PHOTOS_REL:~1%"
rem Whole drive chosen as the photos folder: that works too
if not defined PHOTOS_REL set "PHOTOS_REL=."
set "WHOLE_DRIVE="
if "%PHOTOS_REL%"=="." set "WHOLE_DRIVE=1"
set "PHOTOS_PATH=%HDD_ROOT%%PHOTOS_REL%"
if defined WHOLE_DRIVE set "PHOTOS_PATH=%HDD_ROOT%"
set "UPLOAD_LOCATION=%~dp0library"
set "UPLOAD_LOCATION=%UPLOAD_LOCATION:\=/%"
docker info >nul 2>&1
if errorlevel 1 (
  echo.
  echo Docker Desktop is not running. Open Docker Desktop, wait for "Engine running", then try again.
  exit /b 1
)
exit /b 0

:pick
echo Pick the folder on this HDD that holds your photos and videos (not the whole drive)...
for /f "usebackq delims=" %%P in (`powershell -NoProfile -STA -Command "Add-Type -AssemblyName System.Windows.Forms; $f=New-Object System.Windows.Forms.FolderBrowserDialog; $f.Description='Select your photos folder on the external HDD'; if($f.ShowDialog() -eq 'OK'){ $f.SelectedPath.Substring(2) }"`) do (
  > "photos-folder.txt" echo %%P
)
exit /b 0

# Photo Sorter self-update: downloads the newest scripts from GitHub and copies them over this folder.
# Your settings and data (.env, photos-folder.txt, lowmem.off, github-token.txt, library\, bestshot-data\) are never touched.
param([string]$AppDir)
$ErrorActionPreference = 'Stop'
Start-Sleep -Seconds 2   # let the menu window close first
$repo = 'odishacement/photo-sorter'
$keep = @('.env', 'photos-folder.txt', 'lowmem.off', 'lowmem.on', 'github-token.txt', 'logs.txt')
try {
    $headers = @{ 'User-Agent' = 'photo-sorter-updater' }
    $tokFile = Join-Path $AppDir 'github-token.txt'
    if (Test-Path $tokFile) { $headers['Authorization'] = 'Bearer ' + (Get-Content $tokFile -Raw).Trim() }
    $tmp = Join-Path $env:TEMP ('photosorter-update-' + [guid]::NewGuid())
    New-Item -ItemType Directory $tmp | Out-Null
    Write-Host 'Downloading the newest Photo Sorter...'
    Invoke-WebRequest -Uri "https://api.github.com/repos/$repo/zipball/main" -Headers $headers -OutFile "$tmp\u.zip" -UseBasicParsing
    Expand-Archive "$tmp\u.zip" -DestinationPath "$tmp\x"
    $src = (Get-ChildItem "$tmp\x" -Directory | Select-Object -First 1).FullName
    $old = if (Test-Path "$AppDir\VERSION") { (Get-Content "$AppDir\VERSION" -Raw).Trim() } else { 'unknown' }
    $new = (Get-Content "$src\VERSION" -Raw).Trim()
    Get-ChildItem $src -Recurse -File | ForEach-Object {
        $rel = $_.FullName.Substring($src.Length + 1)
        if ($keep -contains $rel -or $rel -like 'library\*' -or $rel -like 'bestshot-data\*' -or $rel -like '.git*') { return }
        $dst = Join-Path $AppDir $rel
        New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
        Copy-Item $_.FullName $dst -Force
    }
    Remove-Item $tmp -Recurse -Force
    Write-Host "Photo Sorter updated: $old -> $new"
} catch {
    Write-Host "Could not update the Photo Sorter scripts: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Continuing with the Immich update anyway.'
}
# Point the desktop shortcut at the window launcher (no black console window)
try {
    $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Photo Sorter.lnk'
    if ((Test-Path $lnk) -and (Test-Path "$AppDir\PhotoSorter.vbs")) {
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
        $sc.TargetPath = 'wscript.exe'; $sc.Arguments = '"' + (Join-Path $AppDir 'PhotoSorter.vbs') + '"'
        $sc.WorkingDirectory = $AppDir; $sc.IconLocation = "$env:SystemRoot\System32\imageres.dll,108"; $sc.WindowStyle = 1
        $sc.Save()
    }
} catch {}
# Reopen Photo Sorter; it finishes the update (newest photo library) by itself
if (Test-Path "$AppDir\PhotoSorter.vbs") {
    Start-Process wscript.exe -WorkingDirectory $AppDir -ArgumentList ('"' + (Join-Path $AppDir 'PhotoSorter.vbs') + '"'), 'update-immich'
} else {
    Start-Process -FilePath "$AppDir\PhotoSorter.bat" -ArgumentList 'update-immich' -WorkingDirectory $AppDir
}

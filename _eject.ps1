# Safe unplug helper. Runs from %TEMP% (not from the HDD) after Photo Sorter has closed.
# Shuts down Docker and WSL (they keep the HDD open), closes Explorer windows on the HDD, then ejects it.
param([string]$Drive, [int]$WaitPid = 0)
Add-Type -AssemblyName System.Windows.Forms
Set-Location $env:TEMP
function Say($msg, $icon = 'Information') { [System.Windows.Forms.MessageBox]::Show($msg, 'Photo Sorter - safe unplug', 'OK', $icon) | Out-Null }

if ($WaitPid) { try { Wait-Process -Id $WaitPid -Timeout 30 -ErrorAction SilentlyContinue } catch {} }

# 1. Quit Docker Desktop and shut down WSL, which keep the HDD mounted
Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build', 'com.docker.proxy' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 3
& wsl.exe --shutdown 2>$null
Start-Sleep -Seconds 3

# 2. Close Explorer windows that show the HDD
$shell = New-Object -ComObject Shell.Application
$prefix = 'file:///' + $Drive.TrimEnd('\').Replace('\', '/')
foreach ($w in @($shell.Windows())) {
    try { if ($w.LocationURL -and $w.LocationURL.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $w.Quit() } } catch {}
}
Start-Sleep -Seconds 1

# 3. Eject, with a few tries
for ($i = 0; $i -lt 4; $i++) {
    try { $shell.Namespace(17).ParseName($Drive.TrimEnd('\')).InvokeVerb('Eject') } catch {}
    Start-Sleep -Seconds 4
    if (-not (Test-Path ($Drive.TrimEnd('\') + '\'))) {
        Say "You can unplug the HDD now.`r`n`r`nNext time, open Docker Desktop first or just press Start in Photo Sorter; it opens Docker for you."
        exit 0
    }
}
Say ("Windows still says the HDD ($Drive) is in use.`r`n`r`nClose any program that has a photo or folder from the HDD open (photo viewer, Explorer, antivirus scan), " +
     "then use 'Safely Remove Hardware' (the USB icon near the clock).`r`nIf it still refuses, shut down the PC and unplug the HDD after it is off - that is always safe.") 'Warning'

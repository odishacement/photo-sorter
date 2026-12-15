# Safe unplug helper. Runs from %TEMP% (not from the HDD) after Photo Sorter has closed.
# 1. Shuts down Docker and WSL (they keep the HDD mounted) and closes Explorer windows on the HDD.
# 2. Tries to eject. If Windows refuses, it reads Windows' own record of WHICH program blocked it
#    (System log, event 225) and offers to close that program, then tries again.
param([string]$Drive, [int]$WaitPid = 0)
Add-Type -AssemblyName System.Windows.Forms
Set-Location $env:TEMP
[Environment]::CurrentDirectory = $env:TEMP
$Drive = $Drive.TrimEnd('\')
$title = 'Photo Sorter - safe unplug'
function Say($msg, $icon = 'Information') { [System.Windows.Forms.MessageBox]::Show($msg, $title, 'OK', $icon) | Out-Null }
function Ask($msg) { [System.Windows.Forms.MessageBox]::Show($msg, $title, 'YesNo', 'Question') -eq 'Yes' }
function Gone { -not (Test-Path "$Drive\") }

if ($WaitPid) { try { Wait-Process -Id $WaitPid -Timeout 30 -ErrorAction SilentlyContinue } catch {} }
$started = Get-Date

# --- 0. Windows Search indexing keeps photos open; offer to switch it off for this HDD (once, needs admin) ---
try {
    $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$Drive'" -ErrorAction Stop
    if ($vol.IndexingEnabled) {
        if (Ask "Windows Search is indexing the HDD, which often keeps it 'in use'.`r`n`r`nTurn off indexing for this HDD? (Asks for admin once. Your photos are not affected.)") {
            $h = Join-Path $env:TEMP 'photosorter-noindex.ps1'
            $src = Join-Path (Split-Path -Parent $MyInvocation.MyCommand.Path) 'photosorter-noindex.ps1'
            if (Test-Path $src) { Start-Process powershell -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $h, '-Drive', $Drive }
            Get-Process SearchProtocolHost, SearchFilterHost -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        }
    }
} catch {}

# --- 1. release the usual holders ---
Get-Process -Name 'Docker Desktop', 'com.docker.backend', 'com.docker.build', 'com.docker.proxy', 'com.docker.dev-envs' -ErrorAction SilentlyContinue |
    Stop-Process -Force -ErrorAction SilentlyContinue
# Tally's Gateway Server keeps every drive in use; you asked for it to be closed automatically.
# (Only the background gateway, not TallyPrime itself. Tally starts it again next time it opens.)
$tg = Get-Process -Name 'tallygatewayserver' -ErrorAction SilentlyContinue
if ($tg) {
    $tg | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (Get-Process -Name 'tallygatewayserver' -ErrorAction SilentlyContinue) {
        Start-Process taskkill.exe -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '/IM', 'tallygatewayserver.exe', '/F' -ErrorAction SilentlyContinue
    }
}
Start-Sleep -Seconds 3
& wsl.exe --shutdown 2>$null
Start-Sleep -Seconds 3
$shell = New-Object -ComObject Shell.Application
$prefix = 'file:///' + $Drive.Replace('\', '/')
foreach ($w in @($shell.Windows())) {
    try { if ($w.LocationURL -and $w.LocationURL.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { $w.Quit() } } catch {}
}
Start-Sleep -Seconds 1

function Try-Eject {
    try { $shell.Namespace(17).ParseName($Drive).InvokeVerb('Eject') } catch {}
    for ($i = 0; $i -lt 6; $i++) { Start-Sleep -Seconds 1; if (Gone) { return $true } }
    return $false
}

function Blockers {
    # Windows writes event 225 ("The application ... with process id N stopped the removal or ejection") when an eject is refused
    $list = @()
    try {
        $ev = Get-WinEvent -FilterHashtable @{ LogName = 'System'; Id = 225; StartTime = $started } -ErrorAction Stop
        foreach ($e in $ev) {
            $pidVal = $null; $path = $null
            if ($e.Message -match 'process id (\d+)') { $pidVal = [int]$Matches[1] }
            if ($e.Message -match 'application (.+?) with process id') { $path = $Matches[1].Trim() }
            if ($pidVal -ne $null) { $list += [pscustomobject]@{ Id = $pidVal; Path = $path } }
        }
    } catch {}
    $list | Sort-Object Id -Unique
}

for ($round = 1; $round -le 4; $round++) {
    if (Try-Eject) {
        Say 'You can unplug the HDD now.'
        exit 0
    }
    $blockers = @(Blockers)
    if ($blockers.Count -eq 0) {
        if ($round -lt 4) { Start-Sleep -Seconds 5; continue }
        break
    }
    foreach ($b in $blockers) {
        $p = Get-Process -Id $b.Id -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $name = $p.ProcessName
        if ($b.Id -eq 4 -or $name -eq 'System') {
            # Windows itself (usually finishing a write or the search index); give it a moment
            Start-Sleep -Seconds 10
            continue
        }
        if ($name -eq 'explorer') {
            # Explorer keeps photo thumbnails open; restarting it is harmless (taskbar blinks)
            Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
            Start-Sleep -Seconds 2
            continue
        }
        $desc = if ($p.Description) { "$($p.Description) ($name)" } else { $name }
        if (Ask "Windows says '$desc' is still using the HDD.`r`n`r`nClose it now so the HDD can be ejected?`r`n(Save any work in it first. It will start again normally the next time you open it.)") {
            Stop-Process -Id $b.Id -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            if (Get-Process -Id $b.Id -ErrorAction SilentlyContinue) {
                # probably a Windows service: closing it needs admin
                Start-Process taskkill.exe -Verb RunAs -Wait -WindowStyle Hidden -ArgumentList '/PID', $b.Id, '/F' -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
            }
            if (Get-Process -Id $b.Id -ErrorAction SilentlyContinue) {
                Say "Could not close '$desc'. Open Task Manager > Details, right-click $name.exe > End task, then use 'Safely Remove Hardware' near the clock."
                exit 1
            }
        } else {
            Say "OK. Close '$desc' yourself, then eject the HDD with 'Safely Remove Hardware' near the clock."
            exit 1
        }
    }
}

$names = (@(Blockers) | ForEach-Object { $p = Get-Process -Id $_.Id -ErrorAction SilentlyContinue; if ($p) { $p.ProcessName } else { $_.Path } }) -join ', '
if (-not $names) { $names = 'not reported by Windows' }
Say ("Windows still won't release the HDD ($Drive).`r`nProgram holding it: $names`r`n`r`n" +
     "Wait a minute and try 'Safely Remove Hardware' near the clock. If it still refuses, shut down the PC and unplug the HDD once it is off; that is always safe.") 'Warning'
exit 1

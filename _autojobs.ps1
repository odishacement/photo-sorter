# Photo Sorter: starts Immich's jobs by itself after Start, so nothing has to be clicked in Administration > Jobs.
# Runs hidden from %TEMP% (never from the HDD, so it can't block ejecting) and quits by itself after Stop.
#  - Keeps Photo Sorter's own folder and the Recycle Bin out of the External Library.
#  - Scans each External Library once per Start (finds new photos), after thumbnails are done.
#  - Queues "Missing" for metadata and thumbnails, then, once those are done, for faces, smart search,
#    text search (OCR) and video conversion, then face grouping and duplicates. A queue that already has
#    work waiting is left to finish first, then only what is still missing is added.
#  - Un-pauses paused queues.
#  - With low-memory mode OFF, raises thumbnail and metadata concurrency to suit this PC's processor.
param([string]$AppDir, [int]$PollSeconds = 60)
$ErrorActionPreference = 'Stop'
Remove-TypeData System.Array -ErrorAction SilentlyContinue   # keeps arrays as plain JSON arrays in Windows PowerShell 5.1
Set-Location $env:TEMP
[Environment]::CurrentDirectory = $env:TEMP
$Url = 'http://localhost:2283/api'
$Log = Join-Path $env:TEMP 'photosorter-autojobs.log'
function Note($m) { try { Add-Content -Path $Log -Value ("{0:dd MMM HH:mm:ss}  {1}" -f (Get-Date), $m) } catch {} }

# Only one helper at a time: close the one from an earlier Start
$pidFile = Join-Path $env:TEMP 'photosorter-autojobs.pid'
if (Test-Path $pidFile) {
    $old = (Get-Content $pidFile -Raw).Trim()
    if ($old -and $old -ne "$PID") {
        $p = Get-Process -Id $old -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -like 'powershell*') { $p | Stop-Process -Force -ErrorAction SilentlyContinue }
    }
}
Set-Content -Path $pidFile -Value $PID
Set-Content -Path $Log -Value ("{0:dd MMM HH:mm:ss}  Auto-start of Immich jobs is running" -f (Get-Date))

function Up { try { (Invoke-RestMethod -Uri "$Url/server/ping" -TimeoutSec 5).res -eq 'pong' } catch { $false } }

# Wait up to 15 minutes for Immich to come up (a restore on a new PC takes a while)
$t0 = Get-Date
while (-not (Up)) {
    if (((Get-Date) - $t0).TotalMinutes -gt 15) { Note 'Immich did not come up; stopping.'; exit 0 }
    Start-Sleep -Seconds 10
}

$script:key = $null
function Get-Key {
    try {
        $out = & docker exec immich_postgres sh /photosorter/db-tools.sh apikey 2>$null
        $k = ($out | Where-Object { $_ } | Select-Object -Last 1)
        if ($k -and $k -ne 'NOADMIN' -and $k -match '^[0-9a-f]{64}$') { return $k.Trim() }
    } catch {}
    return $null
}
function Api([string]$method, [string]$path, $body = $null) {
    $h = @{ 'x-api-key' = $script:key; 'Accept' = 'application/json' }
    if ($null -ne $body) {
        $json = if ($body -is [string]) { $body } else { $body | ConvertTo-Json -Depth 30 -Compress }
        return Invoke-RestMethod -Method $method -Uri "$Url$path" -Headers $h -ContentType 'application/json' -Body ([System.Text.Encoding]::UTF8.GetBytes($json)) -TimeoutSec 60
    }
    return Invoke-RestMethod -Method $method -Uri "$Url$path" -Headers $h -TimeoutSec 60
}

# Current state of every queue: name -> @{ Busy = jobs waiting or running; Paused }
function Get-Queues {
    $r = @{}
    try {
        $q = Api 'GET' '/jobs'
        foreach ($p in $q.PSObject.Properties) {
            $c = $p.Value.jobCounts
            $r[$p.Name] = @{ Busy = ([int64]$c.active + [int64]$c.waiting + [int64]$c.delayed + [int64]$c.paused); Paused = [bool]$p.Value.queueStatus.isPaused }
        }
    } catch {
        $q = Api 'GET' '/queues'
        foreach ($x in $q) {
            $c = $x.statistics
            $r[$x.name] = @{ Busy = ([int64]$c.active + [int64]$c.waiting + [int64]$c.delayed + [int64]$c.paused); Paused = [bool]$x.isPaused }
        }
    }
    return $r
}
function Send-Command([string]$queue, [string]$command) {
    try { Api 'PUT' "/jobs/$queue" @{ command = $command; force = $false } | Out-Null; return $true }
    catch {
        if ($command -eq 'resume') { try { Api 'PUT' "/queues/$queue" @{ isPaused = $false } | Out-Null; return $true } catch {} }
        Note "Could not $command ${queue}: $($_.Exception.Message)"; return $false
    }
}

# Faster settings when low-memory mode is OFF (the low-memory settings file locks them otherwise)
function Tune-Speed {
    if (-not $AppDir -or -not (Test-Path "$AppDir\lowmem.off")) { return }
    try {
        $cores = [int]$env:NUMBER_OF_PROCESSORS; if ($cores -lt 2) { $cores = 2 }
        $want = @{ thumbnailGeneration = [math]::Min(8, [math]::Max(3, [int]($cores / 2)));
                   metadataExtraction  = [math]::Min(8, [math]::Max(5, [int]($cores / 2)));
                   library             = 3 }
        $cfg = Api 'GET' '/system-config'
        $changed = $false
        foreach ($n in $want.Keys) {
            $j = $cfg.job.$n
            if ($j -and [int]$j.concurrency -lt $want[$n]) { Note "Speed: $n $($j.concurrency) -> $($want[$n]) at a time"; $j.concurrency = $want[$n]; $changed = $true }
        }
        if ($changed) { Api 'PUT' '/system-config' $cfg | Out-Null }
    } catch { Note "Could not raise concurrency: $($_.Exception.Message)" }
}

# Folders that must never be imported as photos: Photo Sorter's own folder (thumbnails, backups, best-shot
# data) when the whole HDD is the photos folder, and Windows' Recycle Bin and system folder.
function Set-Exclusions($lib) {
    try {
        $want = @('**/$RECYCLE.BIN/**', '**/System Volume Information/**', '**/.Trash-*/**')
        if ($AppDir) {
            $rel = ([System.IO.Path]::GetFullPath($AppDir)).TrimEnd('\', '.')
            $rel = $rel.Substring((Split-Path -Qualifier $rel).Length).Trim('\').Replace('\', '/')
            if ($rel) { $want = @("**/$rel/**") + $want }
        }
        $have = @($lib.exclusionPatterns | Where-Object { $_ })
        $add = @($want | Where-Object { $have -notcontains $_ })
        if ($add.Count -eq 0) { return }
        Api 'PUT' "/libraries/$($lib.id)" @{ exclusionPatterns = @($have + $add) } | Out-Null
        Note "Library '$($lib.name)': now skipping $($add -join ', ')"
    } catch { Note "Could not set exclusions on library '$($lib.name)': $($_.Exception.Message)" }
}

# Each step runs once per Start, when the queues it depends on have finished.
$steps = @(
    @{ Queue = 'metadataExtraction'; After = @() },
    @{ Queue = 'thumbnailGeneration'; After = @() },
    @{ Queue = 'faceDetection'; After = @('library', 'metadataExtraction', 'thumbnailGeneration') },
    @{ Queue = 'smartSearch'; After = @('library', 'metadataExtraction', 'thumbnailGeneration') },
    @{ Queue = 'ocr'; After = @('library', 'metadataExtraction', 'thumbnailGeneration') },
    @{ Queue = 'videoConversion'; After = @('library', 'metadataExtraction', 'thumbnailGeneration') },
    @{ Queue = 'facialRecognition'; After = @('faceDetection') },
    @{ Queue = 'duplicateDetection'; After = @('smartSearch') }
)
$done = @{}
$waiting = @{}
$scanned = @{}
$excluded = @{}
$libs = @()
$scanQueuedBefore = $false
$tuned = $false
$fails = 0
$round = 0
while ($true) {
    if (-not (Up)) {
        $fails++
        if ($fails -ge 3) { Note 'Immich is off (Stop was pressed); auto-start finished.'; break }
        Start-Sleep -Seconds 20; continue
    }
    $fails = 0
    try {
        if (-not $script:key) {
            $script:key = Get-Key
            if (-not $script:key) { Note 'Waiting for the first Immich account to be created...'; Start-Sleep -Seconds $PollSeconds; continue }
            Note 'Connected to Immich.'
        }
        if (-not $tuned) { Tune-Speed; $tuned = $true }
        $round++
        $startedNow = @{}

        $q = Get-Queues
        foreach ($n in @($q.Keys)) {
            if ($q[$n].Paused) { if (Send-Command $n 'resume') { Note "Resumed paused queue $n" } }
        }
        foreach ($s in $steps) {
            $n = $s.Queue
            if ($done.ContainsKey($n) -or -not $q.ContainsKey($n)) { continue }
            $blocked = $false
            foreach ($a in $s.After) {
                if ($startedNow.ContainsKey($a) -or ($q.ContainsKey($a) -and $q[$a].Busy -gt 0)) { $blocked = $true }
                # wait for an earlier step to have been started (and finished) first
                if ($a -ne 'library' -and $q.ContainsKey($a) -and -not $done.ContainsKey($a)) { $blocked = $true }
            }
            # the library scan runs after thumbnails (see below); wait for it before what depends on it
            if ($s.After -contains 'library' -and -not $scanQueuedBefore) { $blocked = $true }
            if ($blocked) { continue }
            # leftover work from before: let it finish, then queue whatever is still missing
            if ($q[$n].Busy -gt 0) { if (-not $waiting.ContainsKey($n)) { $waiting[$n] = 1; Note "$n already has work queued; will add any missing items once it is done" }; continue }
            if (Send-Command $n 'start') { $done[$n] = 1; $startedNow[$n] = 1; Note "Started $n (missing items only)" }
        }
        # External Libraries: keep Photo Sorter's own files and the Recycle Bin out, then scan each once per
        # Start so new photos on the HDD show up. The scan reads every file on the HDD, which starves
        # thumbnails of the disk, so it waits until metadata and thumbnails have nothing left to do.
        $scanQueuedBefore = ($libs.Count -gt 0 -and $scanned.Count -ge $libs.Count)
        $libs = @(Api 'GET' '/libraries')
        foreach ($l in $libs) { if ($l.id -and -not $excluded.ContainsKey($l.id)) { Set-Exclusions $l; $excluded[$l.id] = 1 } }
        $diskBusy = $false
        foreach ($a in @('metadataExtraction', 'thumbnailGeneration')) { if ($startedNow.ContainsKey($a) -or ($q.ContainsKey($a) -and $q[$a].Busy -gt 0)) { $diskBusy = $true } }
        foreach ($l in $libs) {
            if ($l.id -and -not $diskBusy -and -not $scanned.ContainsKey($l.id)) {
                try { Api 'POST' "/libraries/$($l.id)/scan" '{}' | Out-Null; Note "Scanning library '$($l.name)' for new photos"; $scanned[$l.id] = 1 }
                catch { Note "Could not scan library '$($l.name)': $($_.Exception.Message)" }
            }
        }
        if ($libs.Count -eq 0) { Note 'No External Library yet. Create one with import path /external/photos.' }

    } catch {
        Note "Error: $($_.Exception.Message)"
        if ($_.Exception.Message -match '401|Unauthorized') { $script:key = $null }
    }
    Start-Sleep -Seconds $PollSeconds
}
Remove-Item $pidFile -ErrorAction SilentlyContinue

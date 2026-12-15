# Photo Sorter - app window.
# Every button runs the matching action of PhotoSorter.bat in the background and shows its output here.
param([string]$Action = '')

$ErrorActionPreference = 'Continue'
# If a console window was opened for us anyway, hide it (closing it would close Photo Sorter)
try {
    Add-Type -Name Win -Namespace PS -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int n);'
    $cw = [PS.Win]::GetConsoleWindow(); if ($cw -ne [System.IntPtr]::Zero) { [void][PS.Win]::ShowWindow($cw, 0) }
} catch {}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$AppDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Bat = Join-Path $AppDir 'PhotoSorter.bat'
$LogFile = Join-Path $env:TEMP 'photosorter-task.log'   # a new file per task, see Start-Task
$Version = if (Test-Path "$AppDir\VERSION") { (Get-Content "$AppDir\VERSION" -Raw).Trim() } else { '' }
$ImmichUrl = 'http://localhost:2283'

# ---------- colours and fonts ----------
$cBg = [System.Drawing.Color]::FromArgb(245, 246, 250)
$cHead = [System.Drawing.Color]::FromArgb(32, 41, 64)
$cCard = [System.Drawing.Color]::White
$cBlue = [System.Drawing.Color]::FromArgb(37, 99, 235)
$cGreen = [System.Drawing.Color]::FromArgb(22, 163, 74)
$cRed = [System.Drawing.Color]::FromArgb(220, 38, 38)
$cAmber = [System.Drawing.Color]::FromArgb(217, 119, 6)
$cGrey = [System.Drawing.Color]::FromArgb(107, 114, 128)
$cText = [System.Drawing.Color]::FromArgb(17, 24, 39)
$fTitle = New-Object System.Drawing.Font('Segoe UI Semibold', 18)
$fH = New-Object System.Drawing.Font('Segoe UI Semibold', 11)
$fN = New-Object System.Drawing.Font('Segoe UI', 10)
$fS = New-Object System.Drawing.Font('Segoe UI', 9)
$fBig = New-Object System.Drawing.Font('Segoe UI Semibold', 12)
$fMono = New-Object System.Drawing.Font('Consolas', 9)

# ---------- small helpers ----------
function Run-Quick([string]$exe, [string]$arguments, [int]$ms = 4000) {
    # Runs a short command with a time limit so the window never freezes. Returns output, or $null on failure.
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo($exe, $arguments)
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
        $p = [System.Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEndAsync()
        if (-not $p.WaitForExit($ms)) { try { $p.Kill() } catch {}; return $null }
        if ($p.ExitCode -ne 0) { return $null }
        return $out.Result
    } catch { return $null }
}

function New-Button($text, $x, $y, $w, $h, $color, $font = $fN) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y); $b.Size = New-Object System.Drawing.Size($w, $h)
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.Font = $font; $b.Cursor = 'Hand'
    $b.BackColor = $color; $b.ForeColor = [System.Drawing.Color]::White
    if ($color -eq $cCard) { $b.ForeColor = $cText; $b.FlatAppearance.BorderSize = 1; $b.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(209, 213, 219) }
    return $b
}

function New-Label($text, $x, $y, $w, $h, $font = $fN, $color = $cText) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text; $l.Location = New-Object System.Drawing.Point($x, $y); $l.Size = New-Object System.Drawing.Size($w, $h)
    $l.Font = $font; $l.ForeColor = $color; $l.BackColor = [System.Drawing.Color]::Transparent
    return $l
}

function New-Card($title, $x, $y, $w, $h) {
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($x, $y); $p.Size = New-Object System.Drawing.Size($w, $h); $p.BackColor = $cCard
    $p.Controls.Add((New-Label $title 14 10 ($w - 28) 24 $fH))
    return $p
}

# ---------- window ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = "Photo Sorter $Version"
$form.ClientSize = New-Object System.Drawing.Size(900, 720)
$form.StartPosition = 'CenterScreen'; $form.BackColor = $cBg; $form.Font = $fN
$form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false

$head = New-Object System.Windows.Forms.Panel
$head.Dock = 'Top'; $head.Height = 64; $head.BackColor = $cHead
$head.Controls.Add((New-Label 'Photo Sorter' 20 12 300 40 $fTitle ([System.Drawing.Color]::White)))
$lblHeadInfo = New-Label '' 330 22 550 24 $fS ([System.Drawing.Color]::FromArgb(203, 213, 225))
$lblHeadInfo.TextAlign = 'MiddleRight'
$head.Controls.Add($lblHeadInfo)
$form.Controls.Add($head)

# --- status card ---
$cardStatus = New-Card 'Status' 20 80 420 230
$form.Controls.Add($cardStatus)
$statusRows = @{}
$rowNames = @('Docker', 'Photo library', 'Low-memory mode', 'Photos folder', 'Best shots', 'Last backup')
for ($i = 0; $i -lt $rowNames.Count; $i++) {
    $y = 42 + $i * 30
    $dot = New-Label ([string][char]0x25CF) 14 $y 20 24 $fN $cGrey
    $name = New-Label $rowNames[$i] 34 $y 130 24 $fS $cGrey
    $val = New-Label '...' 165 $y 245 24 $fS $cText
    $val.AutoEllipsis = $true
    $cardStatus.Controls.AddRange(@($dot, $name, $val))
    $statusRows[$rowNames[$i]] = @{ Dot = $dot; Val = $val }
}
function Set-Row($name, $text, $color) { $statusRows[$name].Val.Text = $text; $statusRows[$name].Dot.ForeColor = $color }

# --- library card ---
$cardLib = New-Card 'Your photos' 460 80 420 230
$form.Controls.Add($cardLib)
$btnOpen = New-Button 'Open Photos' 14 44 392 52 $cBlue $fBig
$btnStart = New-Button 'Start' 14 106 190 44 $cGreen
$btnStop = New-Button 'Stop && safe unplug' 216 106 190 44 $cRed
$lblLibHint = New-Label 'Start turns the photo library on. Always press "Stop && safe unplug" before you unplug the HDD.' 14 160 392 60 $fS $cGrey
$cardLib.Controls.AddRange(@($btnOpen, $btnStart, $btnStop, $lblLibHint))

# --- best shots card ---
$cardBest = New-Card 'Best shots (keep the best of similar clicks)' 20 326 420 200
$form.Controls.Add($cardBest)
$cardBest.Controls.Add((New-Label 'Keep per group:' 14 44 110 24 $fS $cGrey))
$cmbKeep = New-Object System.Windows.Forms.ComboBox
$cmbKeep.DropDownStyle = 'DropDownList'; [void]$cmbKeep.Items.AddRange(@('1 best photo', '2 best photos')); $cmbKeep.SelectedIndex = 0
$cmbKeep.Location = New-Object System.Drawing.Point(126, 41); $cmbKeep.Size = New-Object System.Drawing.Size(130, 24)
$cardBest.Controls.Add($cmbKeep)
$btnBatch = New-Button 'Check next 100' 14 76 190 40 $cBlue
$btnApply = New-Button 'Apply this batch' 216 76 190 40 $cGreen
$btnUndo = New-Button 'Undo last apply' 14 124 124 32 $cCard $fS
$btnRejects = New-Button 'Open rejects' 148 124 124 32 $cCard $fS
$btnAll = New-Button 'Check all' 282 124 124 32 $cCard $fS
$btnRestart = New-Button 'Start over from first photo' 14 162 258 28 $cCard $fS
$cardBest.Controls.AddRange(@($btnBatch, $btnApply, $btnUndo, $btnRejects, $btnAll, $btnRestart))

# --- maintenance card ---
$cardMaint = New-Card 'Settings and help' 460 326 420 200
$form.Controls.Add($cardMaint)
$btnUpdate = New-Button 'Update everything' 14 44 190 40 $cBlue
$btnLowmem = New-Button 'Low-memory mode' 216 44 190 40 $cCard
$btnFolder = New-Button 'Change photos folder' 14 92 190 36 $cCard $fS
$btnLogs = New-Button 'Save error log' 216 92 190 36 $cCard $fS
$btnHelp = New-Button 'Help (README)' 14 136 190 36 $cCard $fS
$btnDocker = New-Button 'Open Docker Desktop' 216 136 190 36 $cCard $fS
$cardMaint.Controls.AddRange(@($btnUpdate, $btnLowmem, $btnFolder, $btnLogs, $btnHelp, $btnDocker))

# --- activity area ---
$lblTask = New-Label 'Ready.' 20 538 610 24 $fH
$form.Controls.Add($lblTask)
$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Location = New-Object System.Drawing.Point(730, 542); $progress.Size = New-Object System.Drawing.Size(150, 16)
$progress.Style = 'Marquee'; $progress.MarqueeAnimationSpeed = 30; $progress.Visible = $false
$form.Controls.Add($progress)
$btnCancel = New-Button 'Cancel' 640 536 80 26 $cCard $fS
$btnCancel.Visible = $false
$form.Controls.Add($btnCancel)
$txtLog = New-Object System.Windows.Forms.TextBox
$txtLog.Multiline = $true; $txtLog.ReadOnly = $true; $txtLog.ScrollBars = 'Vertical'; $txtLog.Font = $fMono
$txtLog.BackColor = [System.Drawing.Color]::FromArgb(17, 24, 39); $txtLog.ForeColor = [System.Drawing.Color]::FromArgb(209, 213, 219)
$txtLog.Location = New-Object System.Drawing.Point(20, 566); $txtLog.Size = New-Object System.Drawing.Size(860, 140)
$form.Controls.Add($txtLog)

$actionButtons = @($btnStart, $btnBatch, $btnApply, $btnUndo, $btnAll, $btnRestart, $btnUpdate, $btnLowmem, $btnFolder, $btnLogs)

# ---------- status ----------
$script:dockerUp = $false
$script:listStamp = $null
$script:listTotal = 0
$script:immichUp = $false
function Refresh-Status {
    $script:dockerUp = $null -ne (Run-Quick 'docker' 'info --format "{{.ServerVersion}}"' 5000)
    if ($script:dockerUp) { Set-Row 'Docker' 'Running' $cGreen } else { Set-Row 'Docker' 'Not running (Start opens it for you)' $cAmber }

    $script:immichUp = $false
    try {
        $r = Invoke-WebRequest -Uri "$ImmichUrl/api/server/ping" -UseBasicParsing -TimeoutSec 2
        $script:immichUp = $r.Content -match 'pong'
    } catch {}
    if ($script:immichUp) { Set-Row 'Photo library' "On - $ImmichUrl" $cGreen }
    elseif ($script:dockerUp -and (Run-Quick 'docker' 'ps -q --filter name=immich_server' 3000)) { Set-Row 'Photo library' 'Starting up...' $cAmber }
    else { Set-Row 'Photo library' 'Off' $cGrey }
    $btnOpen.Enabled = $script:immichUp

    if (Test-Path "$AppDir\lowmem.off") { Set-Row 'Low-memory mode' 'OFF (faster, needs more RAM)' $cAmber; $btnLowmem.Text = 'Turn low-memory ON' }
    else { Set-Row 'Low-memory mode' 'ON (safe for 8 GB PCs)' $cGreen; $btnLowmem.Text = 'Turn low-memory OFF' }

    $drive = Split-Path -Qualifier $AppDir
    if (Test-Path "$AppDir\photos-folder.txt") {
        $rel = (Get-Content "$AppDir\photos-folder.txt" -TotalCount 1).Trim()
        if ($rel -eq '' -or $rel -eq '\') { $rel = '\' }
        $full = $drive + $rel
        if ($rel -eq '\') { Set-Row 'Photos folder' "$full (whole HDD)" $cAmber }
        elseif (Test-Path -LiteralPath $full) { Set-Row 'Photos folder' $full $cGreen } else { Set-Row 'Photos folder' "$full (not found)" $cRed }
    } else { Set-Row 'Photos folder' 'Not chosen yet (asked on first Start)' $cAmber }

    $list = "$AppDir\bestshot-data\photo-list.txt"; $pos = "$AppDir\bestshot-data\batch-position.txt"
    if ((Test-Path $list) -and (Test-Path $pos)) {
        $stamp = (Get-Item $list).LastWriteTime
        if ($script:listStamp -ne $stamp) {   # count the list only when it changes (it can hold lakhs of lines)
            $script:listTotal = 0; foreach ($l in [System.IO.File]::ReadLines($list)) { if ($l) { $script:listTotal++ } }
            $script:listStamp = $stamp
        }
        $total = $script:listTotal
        $done = [int]((Get-Content $pos -Raw).Trim())
        $pct = if ($total) { [math]::Round(100 * $done / $total, 1) } else { 0 }
        Set-Row 'Best shots' ("{0:N0} of {1:N0} photos checked ({2}%)" -f $done, $total, $pct) $cBlue
    } else { Set-Row 'Best shots' 'Not started' $cGrey }

    $bk = Get-ChildItem "$AppDir\library\backups\*.sql.gz" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($bk) {
        $age = (Get-Date) - $bk.LastWriteTime
        $color = if ($age.TotalDays -gt 3) { $cAmber } else { $cGreen }
        Set-Row 'Last backup' ($bk.LastWriteTime.ToString('dd MMM yyyy, h:mm tt')) $color
    } else { Set-Row 'Last backup' 'None yet (made when you press Stop)' $cGrey }

    $lblHeadInfo.Text = "HDD $drive   |   version $Version   |   PC $env:COMPUTERNAME"
}

# ---------- running actions ----------
$script:proc = $null
$script:cancelled = $false
$script:taskTitle = ''
$script:logPos = 0
$script:onDone = $null

function Ensure-Docker {
    if ($null -ne (Run-Quick 'docker' 'info --format "{{.ServerVersion}}"' 5000)) { return $true }
    $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (-not (Test-Path $exe)) {
        [System.Windows.Forms.MessageBox]::Show('Docker Desktop is not installed on this PC. Run INSTALL.bat from the HDD first.', 'Photo Sorter', 'OK', 'Warning') | Out-Null
        return $false
    }
    $lblTask.Text = 'Opening Docker Desktop (can take a minute)...'; $progress.Visible = $true
    Start-Process $exe
    for ($i = 0; $i -lt 90; $i++) {
        for ($j = 0; $j -lt 20; $j++) { Start-Sleep -Milliseconds 100; [System.Windows.Forms.Application]::DoEvents() }
        if ($null -ne (Run-Quick 'docker' 'info --format "{{.ServerVersion}}"' 5000)) { $progress.Visible = $false; return $true }
    }
    $progress.Visible = $false
    [System.Windows.Forms.MessageBox]::Show('Docker Desktop did not start. Open it yourself, wait for "Engine running", then try again.', 'Photo Sorter', 'OK', 'Warning') | Out-Null
    return $false
}

function Start-Task([string]$batAction, [string]$title, $onDone = $null, [string]$keep = '1') {
    if ($script:proc -and -not $script:proc.HasExited) { return }
    if (-not (Ensure-Docker)) { $lblTask.Text = 'Ready.'; return }
    foreach ($b in $actionButtons) { $b.Enabled = $false }
    $btnStop.Enabled = ($batAction -ne 'stop')
    $lblTask.Text = $title; $lblTask.ForeColor = $cText; $progress.Visible = $true
    $progress.Style = 'Marquee'; $script:taskTitle = $title
    $btnCancel.Visible = $true; $btnCancel.Enabled = $true
    $txtLog.AppendText("`r`n===== $title =====`r`n")
    # every task gets its own log file, so an older task that is still running can't mix into it
    $script:LogFile = Join-Path $env:TEMP ('photosorter-task-' + [guid]::NewGuid().ToString('N') + '.log')
    Set-Content -Path $script:LogFile -Value '' -Encoding ascii
    $script:logPos = 0
    $script:onDone = $onDone
    $psi = New-Object System.Diagnostics.ProcessStartInfo('cmd.exe', "/c `"`"$Bat`" $batAction > `"$($script:LogFile)`" 2>&1`"")
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.WorkingDirectory = $AppDir
    $psi.EnvironmentVariables['KEEP'] = $keep
    $psi.EnvironmentVariables['NO_COLOR'] = '1'
    $psi.EnvironmentVariables['COMPOSE_ANSI'] = 'never'
    $psi.EnvironmentVariables['COMPOSE_PROGRESS'] = 'plain'
    $script:proc = [System.Diagnostics.Process]::Start($psi)
    $taskTimer.Start()
}

function Read-NewLog {
    try {
        $fs = [System.IO.File]::Open($script:LogFile, 'Open', 'Read', 'ReadWrite')
        if ($fs.Length -gt $script:logPos) {
            $fs.Position = $script:logPos
            $buf = New-Object byte[] ($fs.Length - $script:logPos)
            [void]$fs.Read($buf, 0, $buf.Length)
            $script:logPos = $fs.Length
            $text = [System.Text.Encoding]::Default.GetString($buf) -replace "$([char]27)\[[0-9;]*[A-Za-z]", '' -replace "(?<!`r)`n", "`r`n"
            $m = [regex]::Matches($text, 'PROGRESS (\d+)/(\d+)')
            if ($m.Count -gt 0) {
                $last = $m[$m.Count - 1]; $n = [int]$last.Groups[1].Value; $t = [int]$last.Groups[2].Value
                if ($t -gt 0) {
                    $progress.Style = 'Continuous'; $progress.Maximum = $t; $progress.Value = [math]::Min($n, $t)
                    $lblTask.Text = "$($script:taskTitle)  $n of $t"
                }
            }
            $text = $text -replace '(?m)^PROGRESS \d+/\d+\r?\n', ''
            $txtLog.AppendText($text)
        }
        $fs.Close()
    } catch {}
}

$taskTimer = New-Object System.Windows.Forms.Timer
$taskTimer.Interval = 500
$taskTimer.Add_Tick({
    Read-NewLog
    if ($script:proc -and $script:proc.HasExited) {
        $taskTimer.Stop()
        Read-NewLog
        $ok = $script:proc.ExitCode -eq 0
        $progress.Visible = $false; $btnCancel.Visible = $false
        foreach ($b in $actionButtons) { $b.Enabled = $true }
        $btnStop.Enabled = $true
        if ($script:cancelled) { $script:cancelled = $false; $lblTask.Text = 'Cancelled.'; $lblTask.ForeColor = $cAmber; Refresh-Status; return }
        if ($ok) { $lblTask.Text = 'Done.'; $lblTask.ForeColor = $cGreen } else { $lblTask.Text = 'Something went wrong - see the messages below.'; $lblTask.ForeColor = $cRed }
        Refresh-Status
        if ($script:onDone) { & $script:onDone $ok }
    }
})

$statusTimer = New-Object System.Windows.Forms.Timer
$statusTimer.Interval = 10000
$statusTimer.Add_Tick({ if (-not ($script:proc -and -not $script:proc.HasExited)) { Refresh-Status } })

function Keep-Count { if ($cmbKeep.SelectedIndex -eq 1) { '2' } else { '1' } }

# ---------- buttons ----------
$btnOpen.Add_Click({ Start-Process $ImmichUrl })

function Cancel-Task {
    if (-not ($script:proc -and -not $script:proc.HasExited)) { return }
    $btnCancel.Enabled = $false; $lblTask.Text = 'Cancelling...'
    $script:cancelled = $true
    Run-Quick 'taskkill.exe' "/PID $($script:proc.Id) /T /F" 10000 | Out-Null
    # the best-shot tool runs inside Docker, so stop it there too (it saves its work as it goes)
    Run-Quick 'cmd.exe' "/c `"`"$Bat`" stopbestshot`"" 20000 | Out-Null
    $txtLog.AppendText("`r`n(Cancelled. Photos already checked are remembered; the batch starts again next time.)`r`n")
    for ($i = 0; $i -lt 50 -and -not $script:proc.HasExited; $i++) { Start-Sleep -Milliseconds 100 }
}
$btnCancel.Add_Click({ Cancel-Task })

$btnStart.Add_Click({
    Start-Task 'start' 'Starting your photo library...' {
        param($ok)
        if ($ok) { $lblTask.Text = "Running. Photos open at $ImmichUrl" }
    }
})

$btnStop.Add_Click({
    # Stop always works: if something else is running, cancel it first
    if ($script:proc -and -not $script:proc.HasExited) {
        Cancel-Task
        $taskTimer.Stop(); $script:cancelled = $false; $progress.Visible = $false; $btnCancel.Visible = $false
        foreach ($b in $actionButtons) { $b.Enabled = $true }
    }
    Start-Task 'stop' 'Saving a backup to the HDD and stopping...' {
        param($ok)
        if (-not $ok) { return }
        $lblTask.Text = 'Stopped. Safe to unplug the HDD.'; $lblTask.ForeColor = $cGreen
        $drive = Split-Path -Qualifier $AppDir
        $ans = [System.Windows.Forms.MessageBox]::Show("Photo Sorter is stopped and your library is backed up.`r`n`r`nEject the HDD ($drive) now so you can unplug it safely?`r`n(Photo Sorter will close.)", 'Safe to unplug', 'YesNo', 'Information')
        if ($ans -eq 'Yes') {
            $form.Close()
            # Eject from outside the HDD, after this window has closed
            $cmd = "Set-Location `$env:TEMP; Start-Sleep 2; (New-Object -ComObject Shell.Application).Namespace(17).ParseName('$drive').InvokeVerb('Eject'); Start-Sleep 3; " +
                   "if (Test-Path '$drive\') { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show('Windows says the HDD is still in use. Quit Docker Desktop from its tray icon (right-click > Quit), then use Safely Remove Hardware in the taskbar.', 'Photo Sorter') } " +
                   "else { Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.MessageBox]::Show('You can unplug the HDD now.', 'Photo Sorter') }"
            Start-Process powershell -WorkingDirectory $env:TEMP -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', $cmd
        }
    }
})

$btnBatch.Add_Click({
    Start-Task 'batch' 'Checking the next 100 photos for similar clicks...' { param($ok) if ($ok) { $lblTask.Text = 'Report opened in your browser. Green = keep, red = would be moved. Press Apply if it looks right.' } } (Keep-Count)
})

$btnApply.Add_Click({
    $a = [System.Windows.Forms.MessageBox]::Show("Move the red-marked photos from the last report into the rejects folder?`r`nNothing is deleted, and Undo puts them back.", 'Apply best shots', 'YesNo', 'Question')
    if ($a -eq 'Yes') { Start-Task 'apply' 'Moving the extra clicks to the rejects folder...' }
})

$btnUndo.Add_Click({ Start-Task 'undo' 'Putting the moved photos back...' })
$btnRejects.Add_Click({
    $r = "$AppDir\bestshot-data\_similar_rejects"
    if (Test-Path $r) { Start-Process explorer.exe $r } else { [System.Windows.Forms.MessageBox]::Show('No rejects yet.', 'Photo Sorter') | Out-Null }
})
$btnAll.Add_Click({
    $a = [System.Windows.Forms.MessageBox]::Show("Check ALL photos in one long run? With lakhs of photos this takes many hours.`r`nYou can close Photo Sorter any time; it continues where it stopped next time.", 'Check all', 'YesNo', 'Question')
    if ($a -eq 'Yes') { Start-Task 'find' 'Checking all photos (long run)...' { param($ok) } (Keep-Count) }
})
$btnRestart.Add_Click({ Start-Task 'restart' 'Starting the best-shot check over...' })

$btnUpdate.Add_Click({
    $a = [System.Windows.Forms.MessageBox]::Show("Update Photo Sorter and the photo library to the newest version?`r`nYour photos, settings and data are kept. Photo Sorter closes and opens again by itself.", 'Update', 'YesNo', 'Question')
    if ($a -ne 'Yes') { return }
    Copy-Item "$AppDir\_selfupdate.ps1" "$env:TEMP\photosorter-selfupdate.ps1" -Force
    Start-Process powershell -WorkingDirectory $env:TEMP -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$env:TEMP\photosorter-selfupdate.ps1", '-AppDir', $AppDir
    $form.Close()
})

$btnLowmem.Add_Click({ Start-Task 'lowmem' 'Switching low-memory mode and restarting the library...' })
$btnFolder.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Select your photos folder on the external HDD (not the whole drive)'
    if ($dlg.ShowDialog() -ne 'OK') { return }
    $drive = Split-Path -Qualifier $AppDir
    if (-not $dlg.SelectedPath.StartsWith($drive, [System.StringComparison]::OrdinalIgnoreCase)) {
        [System.Windows.Forms.MessageBox]::Show("Please pick a folder on the HDD ($drive).", 'Photo Sorter') | Out-Null; return
    }
    $rel = $dlg.SelectedPath.Substring(2)
    if ($rel -eq '\' -or $rel -eq '') { [System.Windows.Forms.MessageBox]::Show('Please pick a folder, not the whole drive.', 'Photo Sorter') | Out-Null; return }
    Set-Content -Path "$AppDir\photos-folder.txt" -Value $rel -Encoding ascii
    Refresh-Status
    if ($script:immichUp) {
        $a = [System.Windows.Forms.MessageBox]::Show('Restart the photo library now so it uses the new folder?', 'Photo Sorter', 'YesNo', 'Question')
        if ($a -eq 'Yes') { Start-Task 'stop' 'Restarting with the new folder...' { param($ok) if ($ok) { $btnStart.PerformClick() } } }
    }
})
$btnLogs.Add_Click({ Start-Task 'logs' 'Saving the error log...' { param($ok) Start-Process notepad.exe "$AppDir\logs.txt" } })
$btnHelp.Add_Click({ Start-Process notepad.exe "$AppDir\README.txt" })
$btnDocker.Add_Click({
    $exe = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    if (Test-Path $exe) { Start-Process $exe } else { [System.Windows.Forms.MessageBox]::Show('Docker Desktop is not installed. Run INSTALL.bat first.', 'Photo Sorter') | Out-Null }
})

$form.Add_FormClosing({
    if ($script:proc -and -not $script:proc.HasExited -and $_.CloseReason -eq 'UserClosing') {
        $a = [System.Windows.Forms.MessageBox]::Show("A task is still running. Close anyway?`r`n(The photo library keeps running in the background until you press Stop.)", 'Photo Sorter', 'YesNo', 'Warning')
        if ($a -ne 'Yes') { $_.Cancel = $true }
    }
})

$form.Add_Shown({
    $form.Activate()
    Refresh-Status
    $statusTimer.Start()
    if ($Action -eq 'update-immich') { Start-Task 'update-immich gui' 'Finishing the update: downloading the newest photo library...' }
    elseif ($Action -eq 'start') { $btnStart.PerformClick() }
})

[void]$form.ShowDialog()

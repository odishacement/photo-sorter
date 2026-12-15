# Turns off Windows Search indexing for the HDD (indexing keeps files open and blocks ejecting). Needs admin.
param([string]$Drive)
$Drive = $Drive.TrimEnd('\')
$v = Get-CimInstance Win32_Volume -Filter "DriveLetter='$Drive'"
if ($v -and $v.IndexingEnabled) { Set-CimInstance -InputObject $v -Property @{ IndexingEnabled = $false } }

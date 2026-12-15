# Lists every file under the photos folder into a UTF-8 text file, fast, skipping system and app folders.
param([string]$Root, [string]$AppDir, [string]$Out)
$ErrorActionPreference = 'Continue'
$skip = @('System Volume Information', '$RECYCLE.BIN', '_similar_rejects', '@eaDir')
$app = [System.IO.Path]::GetFullPath($AppDir).TrimEnd('\')
$tmp = "$Out.tmp"
$w = New-Object System.IO.StreamWriter($tmp, $false, (New-Object System.Text.UTF8Encoding $false))
$stack = New-Object System.Collections.Stack
$stack.Push([System.IO.Path]::GetFullPath($Root))
$n = 0
while ($stack.Count -gt 0) {
    $dir = $stack.Pop()
    try {
        foreach ($f in [System.IO.Directory]::EnumerateFiles($dir)) {
            $w.WriteLine($f); $n++
            if ($n % 20000 -eq 0) { Write-Host ('  {0:N0} files listed...' -f $n) }
        }
        foreach ($d in [System.IO.Directory]::EnumerateDirectories($dir)) {
            $name = [System.IO.Path]::GetFileName($d)
            if ($skip -contains $name -or $name.StartsWith('.') -or $d.TrimEnd('\') -ieq $app) { continue }
            $stack.Push($d)
        }
    } catch {
        Write-Host "  skipped (cannot read): $dir"
    }
}
$w.Close()
Move-Item -Force $tmp $Out
Write-Host ('  {0:N0} files listed.' -f $n)

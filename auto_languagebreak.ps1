$ErrorActionPreference = "Continue"
$src = "g:\Kindle改造\extracted\LanguageBreak\LanguageBreak"

function Copy-LanguageBreak($drive, $passNum) {
  Write-Output "[$(Get-Date -Format 'HH:mm:ss')] === Pass $passNum : Kindle detected at $drive ==="
  Get-ChildItem -Force $drive -Filter "*.bin*" -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  robocopy $src $drive /E /IS /IT /R:2 /W:1 /NP /NFL /NDL | Out-Null
  $ok1 = Test-Path (Join-Path $drive "jb")
  $ok2 = Test-Path (Join-Path $drive "patchedUks.sqsh")
  $ok3 = Test-Path (Join-Path $drive ".demo\boot.flag")
  $ok4 = ((Get-ChildItem -Force (Join-Path $drive "documents\dictionaries") -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "a;*" }).Count -gt 0)
  Write-Output "[$(Get-Date -Format 'HH:mm:ss')] Verify Pass $passNum : jb=$ok1 patchedUks=$ok2 boot.flag=$ok3 payload=$ok4"
  if ($ok1 -and $ok2 -and $ok3 -and $ok4) {
    Write-Output ">>> PASS $passNum COMPLETE! Safe to eject and unplug! <<<"
    [console]::beep(1000, 200)
    Start-Sleep -Milliseconds 120
    [console]::beep(1400, 300)
    return $true
  }
  return $false
}

Write-Output "Watcher started. Waiting for Kindle (Pass 1)..."
$deadline = (Get-Date).AddMinutes(10)
$pass = 1

while ((Get-Date) -lt $deadline -and $pass -le 2) {
  $vol = Get-Volume | Where-Object { $_.FileSystemLabel -match 'Kindle' } | Select-Object -First 1
  if ($vol) {
    $drive = "$($vol.DriveLetter):\"
    Start-Sleep -Milliseconds 400
    if (Copy-LanguageBreak $drive $pass) {
      if ($pass -eq 2) {
        [console]::beep(1800, 400)
        Write-Output "BOTH PASSES DONE!"
        break
      }
      $pass++
      Write-Output "Waiting for Kindle to be unplugged before Pass 2..."
      while ((Get-Date) -lt $deadline) {
        $still = Get-Volume | Where-Object { $_.FileSystemLabel -match 'Kindle' } | Select-Object -First 1
        if (-not $still) {
          Write-Output "[$(Get-Date -Format 'HH:mm:ss')] Kindle unplugged! Ready for Pass 2 (plug in immediately at 'Press power button')..."
          break
        }
        Start-Sleep -Milliseconds 500
      }
    }
  }
  Start-Sleep -Milliseconds 400
}

param([int]$Port = 3030)
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'sim_server.py'
Write-Host "Starting PW3 OS Simulator at http://127.0.0.1:$Port ..." -ForegroundColor Cyan
Write-Host "In VS Code: Ctrl+Shift+P -> Simple Browser: Show -> http://127.0.0.1:$Port" -ForegroundColor Green
python $script $Port

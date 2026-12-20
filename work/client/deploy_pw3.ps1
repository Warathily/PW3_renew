[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$Target = 'root@192.168.1.41',
    [ValidateRange(1,65535)][int]$Port = 2222,
    [string]$KnownHosts = (Join-Path $PSScriptRoot '..\..\PW3_known_hosts'),
    [string]$IdentityFile
)
$ErrorActionPreference = 'Stop'
if ($Target -cnotmatch '^[a-zA-Z0-9_]+@[a-zA-Z0-9.-]+$') { throw 'Invalid SSH destination' }
$known = (Resolve-Path -LiteralPath $KnownHosts).Path.Replace('\','/')
$options = @('-o','StrictHostKeyChecking=yes','-o',('UserKnownHostsFile="' + $known + '"'))
if ($IdentityFile) { $options += @('-i',(Resolve-Path -LiteralPath $IdentityFile).Path) }
function Invoke-ReaderRemote([string]$Command) {
    & ssh @options -p $Port $Target $Command
    if ($LASTEXITCODE -ne 0) { throw "SSH failed ($LASTEXITCODE)" }
}
function Copy-ReaderFiles([string[]]$Files,[string]$Directory) {
    & scp -O @options -P $Port @Files ("${Target}:/mnt/us/" + $Directory + '/')
    if ($LASTEXITCODE -ne 0) { throw "SCP failed ($LASTEXITCODE)" }
}
if (!$PSCmdlet.ShouldProcess($Target,'Install PW3 Reader code and run read-only self-test')) { return }
Push-Location $PSScriptRoot
try {
    $scriptPath = (Resolve-Path 'pw3reader/pw3reader.sh').Path
    $content = [IO.File]::ReadAllText($scriptPath).Replace("`r`n","`n").Replace("`r","`n")
    [IO.File]::WriteAllText($scriptPath,$content,[Text.UTF8Encoding]::new($false))
    Invoke-ReaderRemote 'test ! -e /var/tmp/pw3reader.lock && mkdir -p /mnt/us/pw3reader/src /mnt/us/pw3reader/tests /mnt/us/extensions/pw3reader'
    $modules = @(Get-ChildItem -File 'pw3reader/src/*.lua' | ForEach-Object { 'pw3reader/src/' + $_.Name })
    Copy-ReaderFiles $modules 'pw3reader/src'
    Copy-ReaderFiles @('pw3reader/pw3reader.sh') 'pw3reader'
    Copy-ReaderFiles @('tests/run_tests.lua') 'pw3reader/tests'
    Invoke-ReaderRemote 'cd /mnt/us/pw3reader && chmod 755 pw3reader.sh && sh -n pw3reader.sh && /mnt/us/koreader/luajit tests/run_tests.lua && ./pw3reader.sh --self-test'
    Copy-ReaderFiles @('extensions/pw3reader/config.xml','extensions/pw3reader/menu.json') 'extensions/pw3reader'
} finally { Pop-Location }

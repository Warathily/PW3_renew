param([Parameter(Mandatory)][char]$DriveLetter)
$ErrorActionPreference = 'Stop'
$volume = Get-Volume -DriveLetter $DriveLetter
$partition = Get-Partition -DriveLetter $DriveLetter
$drive = Get-CimInstance Win32_DiskDrive -Filter "Index=$($partition.DiskNumber)"
if ($drive.Model -cne 'Kindle Internal Storage USB Device' -or $volume.FileSystemLabel -cne 'Kindle' -or $volume.FileSystem -cne 'FAT32') { throw 'Unexpected source' }
$source = "${DriveLetter}:\"
$folder = Join-Path $PSScriptRoot ('PW3_USB_' + (Get-Date -Format yyyyMMdd_HHmmss))
New-Item -ItemType Directory -Path $folder | Out-Null
$target = Join-Path $folder 'files'
$volume | Select-Object DriveLetter,FileSystemLabel,FileSystem,Size,SizeRemaining | Export-Csv (Join-Path $folder volume.csv) -NoTypeInformation
Write-Output $folder
& robocopy.exe $source $target /E /COPY:DAT /DCOPY:DAT /XJ /R:2 /W:1 /NP /BYTES "/UNILOG:$folder\copy.log"
$code = $LASTEXITCODE
if ($code -ge 8) { throw "Copy failed: $code. See copy.log" }
function Export-PW3Inventory([string]$Root,[string]$Name) {
    $prefix = $Root.TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $prefix -Force -Recurse | ForEach-Object {
        [pscustomobject]@{Path=$_.FullName.Substring($prefix.Length);Directory=$_.PSIsContainer;Bytes=if ($_.PSIsContainer) {0} else {$_.Length}}
    } | Export-Csv (Join-Path $folder $Name) -Encoding UTF8 -NoTypeInformation
}
Export-PW3Inventory $source 'source.csv'
Export-PW3Inventory $target 'saved.csv'
$original = Import-Csv (Join-Path $folder source.csv)
$saved = Import-Csv (Join-Path $folder saved.csv)
if (!$original -or !$saved) { throw 'Empty inventory' }
$diff = Compare-Object $original $saved -Property Path,Directory,Bytes -CaseSensitive
if ($diff) { $diff | Export-Csv (Join-Path $folder differences.csv) -Encoding UTF8 -NoTypeInformation; throw 'Inventory differences' }
$stats = $saved | Where-Object Directory -eq 'False' | Measure-Object Bytes -Sum
"USB visible files only. Files=$($stats.Count) Bytes=$($stats.Sum) Directories=$($saved.Count-$stats.Count) Robocopy=$code. Paths, types and lengths agree." | Tee-Object -FilePath (Join-Path $folder result.txt)

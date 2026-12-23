# Build one fit-check try and keep its reports. Usage: powershell -File tools/build.ps1 -Name 01-baseline
param(
    [Parameter(Mandatory=$true)][string]$Name,
    [string]$GowinShell = 'C:\Gowin\Gowin_V1.9.11.03_Education_x64\IDE\bin\gw_sh.exe',
    [string]$LogDir = ''
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
if ($LogDir -eq '') { $LogDir = Join-Path $root 'logs' }
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
# fx68k loads its ROMs by bare file name from the synthesis working directory
foreach ($dir in @($root, (Join-Path $root 'impl\gwsynthesis'))) {
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    foreach ($m in 'microrom.mem','nanorom.mem') { Copy-Item "rtl\mdtang\src\fx68k\$m" $dir -Force }
}
if (Test-Path impl\pnr) { Remove-Item impl\pnr -Recurse -Force }
if (Test-Path impl\gwsynthesis\*.vg) { Remove-Item impl\gwsynthesis\*.vg -Force }
$log = Join-Path $LogDir "build-$Name.log"
& $GowinShell build.tcl 2>&1 | Tee-Object -FilePath $log
$code = $LASTEXITCODE
$rep = Join-Path $LogDir "build-$Name"
New-Item -ItemType Directory -Force -Path $rep | Out-Null
foreach ($sub in 'gwsynthesis','pnr') {
    if (Test-Path "impl\$sub") {
        Get-ChildItem "impl\$sub" -File | Where-Object { $_.Extension -in '.rpt','.txt','.log','.tr','.html','.json' -or $_.Name -like '*.rpt.txt' } |
            Copy-Item -Destination $rep -Force
    }
}
Write-Host "gw_sh exit code $code; reports in $rep"
exit $code

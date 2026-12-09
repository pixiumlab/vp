# Build iyfvpn Windows release and zip for distribution.
# Prerequisites on Windows 10/11 x64:
#   - Flutter stable (flutter doctor shows Windows toolchain OK)
#   - Visual Studio 2022 with "Desktop development with C++" workload
# Run from PowerShell:
#   cd path\to\iyf_vpn
#   powershell -ExecutionPolicy Bypass -File .\scripts\build_windows_release.ps1

$ErrorActionPreference = 'Stop'

$projectRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
Set-Location $projectRoot

function Get-AppVersion {
    $line = Select-String -Path (Join-Path $projectRoot 'pubspec.yaml') -Pattern '^version:\s*(\S+)' |
        Select-Object -First 1
    if (-not $line) { return '0.0.0' }
    return $line.Matches[0].Groups[1].Value
}

Write-Host "==> iyfvpn Windows release build" -ForegroundColor Cyan
Write-Host "    Project: $projectRoot"

flutter --version
flutter pub get
flutter build windows --release

$releaseDir = Join-Path $projectRoot 'build\windows\x64\runner\Release'
$exePath = Join-Path $releaseDir 'iyfvpn.exe'

if (-not (Test-Path $exePath)) {
    throw "Build failed: $exePath not found"
}

$version = Get-AppVersion
$zipDir = Join-Path $projectRoot 'build\windows'
New-Item -ItemType Directory -Force -Path $zipDir | Out-Null
$zipPath = Join-Path $zipDir "iyfvpn-$version-windows-x64.zip"

if (Test-Path $zipPath) {
    Remove-Item $zipPath -Force
}

# Zip entire Release folder (exe + DLLs + data). Recipients unzip and run iyfvpn.exe.
Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $zipPath -CompressionLevel Optimal

Write-Host ""
Write-Host "Success." -ForegroundColor Green
Write-Host "  EXE:  $exePath"
Write-Host "  ZIP:  $zipPath  (share this — not the .exe alone)" -ForegroundColor Yellow
Write-Host ""
Write-Host "Release builds use https://admin.iyfvpn.com (flutter release mode)."
Write-Host "SmartScreen may warn on unsigned builds; choose More info -> Run anyway."
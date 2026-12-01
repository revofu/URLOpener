# Builds Windows distributables: creates an installer (setup.exe) and a portable zip in dist\.
#
#   powershell -ExecutionPolicy Bypass -File packaging\windows\build_windows.ps1
#   ... -Version 1.2.0     # set version (default: pubspec.yaml)
#   ... -SkipBuild         # package existing build only
#   ... -NoInstaller       # zip only (when Inno Setup is not installed)
param(
  [string]$Version,
  [switch]$SkipBuild,
  [switch]$NoInstaller
)
$ErrorActionPreference = 'Stop'

$Root = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $Root

if (-not $Version) {
  $line = Select-String -Path pubspec.yaml -Pattern '^version:\s*([^+\s]+)' | Select-Object -First 1
  $Version = $line.Matches[0].Groups[1].Value
}
$Version = $Version.TrimStart('v')

$Release = Join-Path $Root 'build\windows\x64\runner\Release'
$Dist = Join-Path $Root 'dist'
$Exe = 'URLOpener.exe'

if (-not $SkipBuild) {
  flutter build windows --release --build-name=$Version
  if ($LASTEXITCODE -ne 0) { throw 'flutter build windows failed' }
}
if (-not (Test-Path (Join-Path $Release $Exe))) { throw "Build output not found: $Release\$Exe" }

# Bundle the Visual C++ runtime DLLs in the app folder so it runs on PCs without the runtime.
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  $src = Join-Path $env:WINDIR "System32\$dll"
  if (Test-Path $src) { Copy-Item $src $Release -Force }
  else { Write-Warning "$dll not found. The target PC may need the VC++ Redistributable." }
}

New-Item -ItemType Directory -Force $Dist | Out-Null

# ---------- Portable zip ----------
$Zip = Join-Path $Dist "URLOpener-$Version-windows-x64.zip"
if (Test-Path $Zip) { Remove-Item $Zip }
$Stage = Join-Path ([IO.Path]::GetTempPath()) "URLOpener-$Version"
if (Test-Path $Stage) { Remove-Item $Stage -Recurse -Force }
Copy-Item $Release $Stage -Recurse
Compress-Archive -Path $Stage -DestinationPath $Zip
Remove-Item $Stage -Recurse -Force
Write-Host "Created: $Zip"

# ---------- Installer (Inno Setup) ----------
if ($NoInstaller) { return }
$Iscc = (Get-Command iscc.exe -ErrorAction SilentlyContinue).Source
if (-not $Iscc) {
  foreach ($p in "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe", "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") {
    if (Test-Path $p) { $Iscc = $p; break }
  }
}
if (-not $Iscc) { throw 'Inno Setup 6 (ISCC.exe) not found. Install it from https://jrsoftware.org/isdl.php or use -NoInstaller.' }

& $Iscc "/DAppVersion=$Version" "/DSourceDir=$Release" "/DOutputDir=$Dist" (Join-Path $PSScriptRoot 'installer.iss')
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup compilation failed' }
Write-Host "Created: $Dist\URLOpener-$Version-windows-x64-setup.exe"

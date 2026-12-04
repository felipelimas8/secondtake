# Gera o Second Take para Windows em dist\:
#   - SecondTake-<versão>-Windows-x64-Setup.exe   (instalador, Inno Setup)
#   - SecondTake-<versão>-Windows-x64-portatil.zip (sem instalar)
# Uso (PowerShell, na raiz do repositório):  .\scripts\build_windows.ps1
# Requisitos: Python 3.10+ e Inno Setup 6 (https://jrsoftware.org/isinfo.php) para o instalador.
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

# dependências travadas (versões + hashes): o CustomTkinter/PyInstaller não mudam sozinhos
python -m pip install -q --require-hashes -r requirements-build.txt
if ($LASTEXITCODE -ne 0) { throw "pip (requirements-build.txt) falhou" }
python -m pip install -q --no-deps -e .
if ($LASTEXITCODE -ne 0) { throw "pip install -e . falhou" }
$Version = (python -c "import secondtake; print(secondtake.__version__)").Trim()
Write-Host "Second Take $Version"

# versão do executável (aparece em Propriedades > Detalhes)
$parts = ($Version.Split('.') + @('0', '0', '0'))[0..3] -join ', '
New-Item -ItemType Directory -Force build | Out-Null
$vi = @"
VSVersionInfo(
  ffi=FixedFileInfo(filevers=($parts), prodvers=($parts)),
  kids=[StringFileInfo([StringTable('041604B0', [
    StringStruct('CompanyName', 'Super8 Produtora'),
    StringStruct('FileDescription', 'Second Take'),
    StringStruct('FileVersion', '$Version'),
    StringStruct('LegalCopyright', 'Copyright (C) 2026 Super8 Produtora - GPL v3'),
    StringStruct('ProductName', 'Second Take'),
    StringStruct('ProductVersion', '$Version')])]),
  VarFileInfo([VarStruct('Translation', [1046, 1200])])]
)
"@
# UTF-8 sem BOM (o PyInstaller não aceita BOM; o Windows PowerShell 5 grava BOM com -Encoding UTF8)
[IO.File]::WriteAllText((Join-Path (Get-Location) 'build\version_info.txt'), $vi)

python -m PyInstaller --windowed --noconfirm --clean `
  --name "Second Take" --paths src --collect-submodules secondtake `
  --collect-data customtkinter --collect-data secondtake --collect-all tkinterdnd2 `
  --hidden-import PIL._tkinter_finder `
  --icon assets\icon.ico --version-file build\version_info.txt `
  scripts\secondtake_app.py

$App = "dist\Second Take"
Copy-Item "installer\LEIA-ME.txt", "installer\README.txt" $App

# ffmpeg embutido (opcional): pasta com ffmpeg.exe e ffprobe.exe do build LGPL (scripts/build_ffmpeg.sh win64).
# Ficam ao lado do Second Take.exe; o app usa esses antes de procurar um ffmpeg instalado.
if ($env:SECONDTAKE_FFMPEG_DIR) {
  foreach ($b in 'ffmpeg.exe', 'ffprobe.exe') {
    $src = Join-Path $env:SECONDTAKE_FFMPEG_DIR $b
    if (-not (Test-Path $src)) { throw "falta $src" }
    Copy-Item $src $App
  }
  $lic = New-Item -ItemType Directory -Force (Join-Path $App 'ffmpeg')
  foreach ($f in 'LICENSE.md', 'COPYING.LGPLv2.1', 'BUILD.txt') {
    $src = Join-Path $env:SECONDTAKE_FFMPEG_DIR $f
    if (Test-Path $src) { Copy-Item $src $lic }
  }
  Write-Host "ffmpeg embutido: $((& (Join-Path $App 'ffmpeg.exe') -hide_banner -version | Select-Object -First 1))"
}

# portátil
$Zip = "dist\SecondTake-$Version-Windows-x64-portatil.zip"
if (Test-Path $Zip) { Remove-Item $Zip }
Compress-Archive -Path $App -DestinationPath $Zip

# instalador
$Iscc = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($Iscc) {
  & $Iscc /Qp "/DAppVersion=$Version" "installer\secondtake.iss"
  if ($LASTEXITCODE -ne 0) { throw "Inno Setup falhou" }
} else {
  Write-Warning "Inno Setup 6 não encontrado: gerado só o .zip portátil. Instale com: winget install JRSoftware.InnoSetup"
}

Get-ChildItem dist\SecondTake-* | ForEach-Object { Write-Host "OK: $($_.FullName)" }

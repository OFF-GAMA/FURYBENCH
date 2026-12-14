@echo off
chcp 65001 >nul
title FURYBENCH PRO - Baixar Ferramentas Portateis Oficiais (FurMark 2 + LibreHardwareMonitor)
set "KIT_ROOT=%~dp0"
set "FUR_DEST=%KIT_ROOT%ferramentas\FurMark"
set "LHM_DEST=%KIT_ROOT%ferramentas\LibreHardwareMonitor"

echo ============================================================================
echo   FURYBENCH PRO - INSTALADOR DE FERRAMENTAS PORTATEIS OFICIAIS
echo   1) Geeks3D FurMark 2.10.2 (Win64)  - Stress & Benchmark OpenGL/Vulkan GPU
echo   2) LibreHardwareMonitor v0.9.6     - Sensores Termicos CPU / GPU / NVMe (C)
echo ============================================================================
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;" ^
  "function Install-PortTool($Name, $Url, $Sha256, $Dest, $ExeCheck, $LicUrl) {" ^
  "  Write-Host ('[' + $Name + ']') -ForegroundColor Cyan;" ^
  "  if (Test-Path (Join-Path $Dest $ExeCheck)) {" ^
  "    Write-Host ('  [OK] Ja instalado em: ' + $Dest) -ForegroundColor Green;" ^
  "    return" ^
  "  }" ^
  "  $zip = Join-Path $env:TEMP ('fb_dl_' + [Guid]::NewGuid().ToString('N').Substring(0,8) + '.zip');" ^
  "  $tmp = Join-Path $env:TEMP ('fb_ex_' + [Guid]::NewGuid().ToString('N').Substring(0,8));" ^
  "  try {" ^
  "    Write-Host ('  [1/3] Baixando ' + $Name + '...') -ForegroundColor Gray;" ^
  "    Invoke-WebRequest -Uri $Url -OutFile $zip -UseBasicParsing -TimeoutSec 180;" ^
  "    Write-Host '  [2/3] Validando SHA-256...' -ForegroundColor Gray;" ^
  "    $h = (Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLowerInvariant();" ^
  "    if ($h -ne $Sha256.ToLowerInvariant()) { throw ('SHA-256 invalido para ' + $Name + ': ' + $h) };" ^
  "    Write-Host ('  [OK] SHA-256 conferido: ' + $h) -ForegroundColor Green;" ^
  "    Write-Host ('  [3/3] Extraindo para ' + $Dest + '...') -ForegroundColor Gray;" ^
  "    if (Test-Path $Dest) { Remove-Item $Dest -Recurse -Force };" ^
  "    New-Item -ItemType Directory -Path $Dest -Force | Out-Null;" ^
  "    Expand-Archive -Path $zip -DestinationPath $tmp -Force;" ^
  "    $top = @(Get-ChildItem $tmp);" ^
  "    if ($top.Count -eq 1 -and $top[0].PSIsContainer) { Copy-Item (Join-Path $top[0].FullName '*') -Destination $Dest -Recurse -Force } else { Copy-Item (Join-Path $tmp '*') -Destination $Dest -Recurse -Force };" ^
  "    if ($LicUrl) { try { Invoke-WebRequest -Uri $LicUrl -OutFile (Join-Path $Dest 'LICENSE') -UseBasicParsing -TimeoutSec 30 } catch { } };" ^
  "    Write-Host ('  [OK] ' + $Name + ' pronto para uso portatil!') -ForegroundColor Green;" ^
  "  } finally {" ^
  "    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue;" ^
  "    Remove-Item $zip -Force -ErrorAction SilentlyContinue;" ^
  "  }" ^
  "};" ^
  "Install-PortTool 'Geeks3D FurMark 2.10.2' 'https://gpumagick.com/downloads/files/2025/fm2/2_10_dbc69dd0a08da5ff09169a4fc759ddaa/FurMark_2.10.2_win64.zip' '27ab2e723e2e65df720bcafea681d2104744eda4a1e0a0374d7e61eaa820e63b' '%FUR_DEST%' 'furmark.exe' $null;" ^
  "Install-PortTool 'LibreHardwareMonitor v0.9.6' 'https://github.com/LibreHardwareMonitor/LibreHardwareMonitor/releases/download/v0.9.6/LibreHardwareMonitor.zip' '086d9f1b5a99e643edc2cfaaac16051685b551e4c5ac0b32a57c58c0e529c001' '%LHM_DEST%' 'LibreHardwareMonitorLib.dll' 'https://raw.githubusercontent.com/LibreHardwareMonitor/LibreHardwareMonitor/v0.9.6/LICENSE'"

if errorlevel 1 (
    echo.
    echo [ERRO] Nao foi possivel baixar todas as ferramentas. Verifique a internet ou use o ZIP completo da aba Releases.
) else (
    echo.
    echo [OK] Tudo pronto em ferramentas\FurMark e ferramentas\LibreHardwareMonitor!
)
echo.
pause

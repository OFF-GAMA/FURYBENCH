@echo off
chcp 65001 >nul
title FURYBENCH - Baixar FurMark 2 Portatil Oficial
set "DESTINO=%~dp0ferramentas\FurMark"
set "URL=https://gpumagick.com/downloads/files/2025/fm2/2_10_dbc69dd0a08da5ff09169a4fc759ddaa/FurMark_2.10.2_win64.zip"
set "HASH=27ab2e723e2e65df720bcafea681d2104744eda4a1e0a0374d7e61eaa820e63b"

echo ============================================================================
echo   FURYBENCH - INSTALADOR PORTATIL DO GEEKS3D FURMARK 2 (v2.10.2 WIN64)
echo ============================================================================
echo.
echo Destino : "%DESTINO%"
echo Origem  : FurMark 2.10.2 Oficial Portatil (~34 MB, validacao SHA-256)
echo.

if exist "%DESTINO%\furmark.exe" (
    echo [OK] O FurMark 2 oficial ja esta instalado em:
    echo      "%DESTINO%"
    echo.
    choice /C SN /N /M "Deseja baixar novamente e atualizar a pasta? [S/N]: "
    if errorlevel 2 goto :fim
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference='Stop';" ^
  "$url='%URL%'; $exp='%HASH%'; $dst='%DESTINO%';" ^
  "$zip=Join-Path $env:TEMP 'FurMark_2_download.zip';" ^
  "Write-Host '  [1/3] Baixando FurMark 2.10.2 (aguarde)...' -ForegroundColor Cyan;" ^
  "[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12;" ^
  "Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing -TimeoutSec 120;" ^
  "Write-Host '  [2/3] Verificando integridade SHA-256...' -ForegroundColor Cyan;" ^
  "$h=(Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLowerInvariant();" ^
  "if($h -ne $exp){ Remove-Item $zip -Force -ErrorAction SilentlyContinue; throw ('SHA-256 invalido: ' + $h) };" ^
  "Write-Host ('  [OK] SHA-256 conferido: ' + $h) -ForegroundColor Green;" ^
  "Write-Host '  [3/3] Extraindo para ferramentas\FurMark...' -ForegroundColor Cyan;" ^
  "if(Test-Path $dst){ Remove-Item $dst -Recurse -Force };" ^
  "New-Item -ItemType Directory -Path $dst -Force | Out-Null;" ^
  "$tmpExt=Join-Path $env:TEMP ('fm_ext_' + [Guid]::NewGuid().ToString('N').Substring(0,6));" ^
  "Expand-Archive -Path $zip -DestinationPath $tmpExt -Force;" ^
  "$top=@(Get-ChildItem $tmpExt);" ^
  "if($top.Count -eq 1 -and $top[0].PSIsContainer){ Copy-Item (Join-Path $top[0].FullName '*') -Destination $dst -Recurse -Force } else { Copy-Item (Join-Path $tmpExt '*') -Destination $dst -Recurse -Force };" ^
  "Remove-Item $tmpExt -Recurse -Force -ErrorAction SilentlyContinue;" ^
  "Remove-Item $zip -Force -ErrorAction SilentlyContinue;" ^
  "Write-Host '  [OK] FurMark 2 Portatil pronto para uso no kit e no pendrive!' -ForegroundColor Green"

if errorlevel 1 (
    echo.
    echo [ERRO] Nao foi possivel concluir o download automatico do FurMark 2.
    echo Verifique sua conexao com a internet ou baixe manualmente em:
    echo https://geeks3d.com/furmark/downloads/
) else (
    echo.
    echo Tudo pronto! Agora o FURYBENCH PRO executara o FurMark 2 automaticamente.
)

:fim
echo.
pause

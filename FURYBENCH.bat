@echo off
chcp 65001 >nul
title FURYBENCH PRO v3.1 - Hub Central

if "%~1"=="" (
    powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0scripts\launcher.ps1"
    if errorlevel 1 (
        echo [AVISO] Nao foi possivel abrir o Hub grafico. Iniciando no console...
        powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1"
        pause
    )
    exit /b 0
)

echo ============================================================================
echo   FURYBENCH PRO v3.1 - EXECUCAO DIRETA POR PARAMETROS (%*)
echo ============================================================================
echo.
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
    echo Concluido! Relatorio Dark Mode salvo em "resultados\".
) else (
    echo Execucao finalizada com codigo %EXIT_CODE%.
)
echo.
pause

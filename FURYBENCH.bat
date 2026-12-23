@echo off
chcp 65001 >nul
title FURYBENCH PRO v5.0 - Suite Corporativa de Diagnostico e Homologacao

if "%~1"=="" (
    if exist "%~dp0FURYBENCH.exe" (
        start "" "%~dp0FURYBENCH.exe"
        exit /b 0
    )
    powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0scripts\launcher.ps1"
    if errorlevel 1 (
        echo [AVISO] Interface grafica indisponivel neste ambiente. Executando em modo terminal...
        powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1"
        pause
    )
    exit /b 0
)

echo ============================================================================
echo   FURYBENCH PRO v5.0 - EXECUCAO VIA LINHA DE COMANDO (%*)
echo ============================================================================
echo.
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
    echo Execucao concluida com exito. Relatorio tecnico salvo em "resultados\".
) else (
    echo Execucao encerrada com codigo de retorno %EXIT_CODE%.
)
echo.
pause

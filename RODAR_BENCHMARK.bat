@echo off
chcp 65001 >nul
title FURYBENCH PRO v2.0 - Suite Corporativa + FurMark 2

if "%~1"=="" (
    echo ============================================================================
    echo   FURYBENCH PRO v2.0 - ABRINDO PAINEL NOTEBOOK / DESKTOP
    echo ============================================================================
    echo.
    echo Dica: clique com o botao direito ^> "Executar como administrador" se quiser
    echo limpar tambem C:\Windows\Temp antes do benchmark.
    echo.
    powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0scripts\launcher.ps1"
    if errorlevel 1 (
        echo [AVISO] Interface grafica indisponivel neste ambiente. Rodando no console...
        powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1"
        pause
    )
    exit /b 0
)

echo ============================================================================
echo   FURYBENCH PRO v2.0 - EXECUCAO DIRETA POR PARAMETROS (%*)
echo ============================================================================
echo.
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"

echo.
if "%EXIT_CODE%"=="0" (
    echo Benchmark concluido! Relatorio HTML Dark Mode aberto no navegador e salvo em "resultados\".
) else (
    echo Ocorreu um problema durante a execucao (codigo %EXIT_CODE%).
)
echo.
pause

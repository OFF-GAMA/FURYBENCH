@echo off
chcp 65001 >nul
title FURYBENCH PRO v3.0 - Raio-X Rapido (~5s)

echo ============================================================================
echo   FURYBENCH PRO v3.0 - MODO RAIO-X RAPIDO (~5 SEGUNDOS)
echo ============================================================================
echo.
echo Coletando inventario, saude SSD/Bateria, WHEA/BSOD 7d, Rede e Compliance...
echo (Zero estresse, zero limpeza e sem alterar plano de energia.)
echo.

powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1" -SomenteAuditoria %*
set "EXIT_CODE=%ERRORLEVEL%"

echo.
if "%EXIT_CODE%"=="0" (
    echo Raio-X concluido! Relatorio HTML Dark Mode (e Dashboard) atualizado em "resultados\".
) else (
    echo Ocorreu um problema durante o Raio-X (codigo %EXIT_CODE%).
)
echo.
pause

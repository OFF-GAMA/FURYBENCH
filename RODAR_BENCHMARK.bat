@echo off
chcp 65001 >nul
title FURYBENCH - Suite Corporativa de Homologacao + FurBench GPU (~5 min)
echo ============================================================================
echo   FURYBENCH - SUITE CORPORATIVA DE HOMOLOGACAO + FURBENCH GPU (~5 MIN)
echo ============================================================================
echo.
echo Tudo em um unico clique e um unico relatorio HTML:
echo   1) Limpeza segura de arquivos desnecessarios (Temp, CrashDumps, Cache Edge/Chrome)
echo      * Sem apagar Documentos, Downloads, Cookies, Senhas, Historico ou Lixeira!
echo   2) Ativa o modo ALTO DESEMPENHO (inclusive Melhor Desempenho no Windows 11)
echo   3) Bateria completa: CPU, Raytrace, 4K, Cripto, ERP, GPU 3D DirectX,
echo      FurBench OpenGL (estilo FurMark), RAM e Disco Interno
echo   4) Estresse combinado Full-System (CPU + GPU + RAM + Disco) com reducao
echo      automatica se a maquina engasgar, abrindo o relatorio HTML no navegador!
echo.
echo Dica: clique com o botao direito ^> "Executar como administrador" para limpar
echo tambem C:\Windows\Temp e caches de sistema antes do teste.
echo.

powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1"
set "EXIT_CODE=%ERRORLEVEL%"

echo.
if "%EXIT_CODE%"=="0" (
    echo Benchmark concluido! Relatorio HTML aberto no navegador e salvo em "resultados\".
) else (
    echo Ocorreu um problema durante a execucao (codigo %EXIT_CODE%).
)
echo.
pause

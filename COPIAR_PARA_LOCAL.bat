@echo off
chcp 65001 >nul
title Copiar Arquivos Pesados para Disco Local
set "ORIGEM=%~dp0arquivos_pesados"
set "DESTINO=C:\TesteMaquinas_Local"

echo ============================================================================
echo   COPIANDO ARQUIVOS DE TESTE PARA O DISCO LOCAL (%DESTINO%)
echo ============================================================================
echo.
echo Origem : "%ORIGEM%"
echo Destino: "%DESTINO%"
echo.
echo Isso evita lentidao do pendrive ou da rede ao abrir os arquivos nos programas
echo (Excel, Photoshop, Premiere, AutoCAD, Blender, VS Code, DBeaver, etc.).
echo.

if not exist "%ORIGEM%" (
    echo [ERRO] Pasta "arquivos_pesados" nao encontrada em "%~dp0".
    pause
    exit /b 1
)

if not exist "%DESTINO%" mkdir "%DESTINO%"

robocopy "%ORIGEM%" "%DESTINO%" /E /R:2 /W:2 /NP /ETA
set "RC=%ERRORLEVEL%"

echo.
if %RC% LSS 8 (
    echo ============================================================================
    echo   COPIA CONCLUIDA! Agora abra os arquivos a partir de:
    echo   %DESTINO%
    echo ============================================================================
) else (
    echo [AVISO] Robocopy retornou codigo %RC%. Verifique espaco livre ou permissoes em C:\.
)
echo.
pause

@echo off
chcp 65001 >nul
title Gerar Arquivos Pesados de Teste (1,53 GB)
echo ============================================================================
echo   GERADOR DOS ARQUIVOS PESADOS DO KIT DE TESTE DE MAQUINAS
echo ============================================================================
echo.
echo Este script recria os 12 arquivos pesados (~1,53 GB no total, todos ^< 500 MB)
echo dentro da pasta "arquivos_pesados\".
echo.

where python >nul 2>nul
if errorlevel 1 (
    echo [ERRO] Python 3 nao encontrado no PATH!
    echo Instale o Python 3.10+ em https://www.python.org/downloads/ ou baixe o pacote
    echo "arquivos_pesados_v1.zip" direto na aba Releases do GitHub.
    echo.
    pause
    exit /b 1
)

python -c "import numpy, pandas, xlsxwriter, PIL, cv2, pypdf" >nul 2>nul
if errorlevel 1 (
    echo [AVISO] Algumas bibliotecas Python nao estao instaladas.
    echo Instalando automaticamente via pip: numpy pandas xlsxwriter pillow opencv-python pypdf
    echo.
    pip install numpy pandas xlsxwriter pillow opencv-python pypdf
    if errorlevel 1 (
        echo [ERRO] Falha ao instalar dependencias Python.
        pause
        exit /b 1
    )
)

echo Iniciando geracao (leva cerca de 2 minutos)...
echo.
python "%~dp0scripts\gerar_arquivos.py"
set "RC=%ERRORLEVEL%"

echo.
if "%RC%"=="0" (
    echo ============================================================================
    echo   ARQUIVOS PESADOS GERADOS COM SUCESSO EM "arquivos_pesados\"!
    echo ============================================================================
) else (
    echo [ERRO] Falha na geracao (codigo %RC%).
)
echo.
pause

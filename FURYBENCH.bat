@echo off
chcp 65001 >nul
title FURYBENCH PRO v2.0 - Launcher Corporativo
powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0scripts\launcher.ps1"
if errorlevel 1 (
    echo [AVISO] Nao foi possivel abrir a interface grafica do Launcher. Iniciando modo console...
    powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\benchmark.ps1"
    pause
)

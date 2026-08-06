@echo off
:: 1. Force UTF-8 code page
chcp 65001 >nul
setlocal enabledelayedexpansion

:: 2. Lock current drive and path
pushd "%~dp0"

:: 3. Elevate and keep the path (core fix)
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo [*] Requesting administrator privileges...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process '%~f0' -WorkingDirectory '%~dp0' -Verb RunAs"
    exit /b
)

:: 4. Try to launch Windows Terminal
if not defined WT_SESSION (
    where wt.exe >nul 2>&1
    if !errorlevel! equ 0 (
        start wt.exe -p "Windows PowerShell" -d "%~dp0." powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\RE5_Fix_Wizard_EN.ps1"
        exit /b
    )
)

:: 5. Fallback: run in the current window
title RE5-Fix Wizard v1.4
powershell -NoProfile -ExecutionPolicy Bypass -File "scripts\RE5_Fix_Wizard_EN.ps1"

if %errorlevel% neq 0 (
    echo.
    echo [!] An error occurred. Check that scripts\RE5_Fix_Wizard_EN.ps1 exists.
    pause
)
popd

@echo off
:: 1. 强制 UTF-8 编码环境
chcp 65001 >nul
setlocal enabledelayedexpansion

:: 2. 锁定当前盘符与路径
pushd "%~dp0"

:: 3. 提权并强制保持路径 (核心修复)
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo [*] 正在请求管理员权限...
    powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process '%~f0' -WorkingDirectory '%~dp0' -Verb RunAs"
    exit /b
)

:: 4. 尝试拉起 Windows Terminal
if not defined WT_SESSION (
    where wt.exe >nul 2>&1
    if !errorlevel! equ 0 (
        start wt.exe -p "Windows PowerShell" -d "%~dp0." powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\RE5_Fix_Wizard.ps1"
        exit /b
    )
)

:: 5. 备选方案：直接在当前窗口运行
title RE5-修复向导 v1.4
powershell -NoProfile -ExecutionPolicy Bypass -File "scripts\RE5_Fix_Wizard.ps1"

if %errorlevel% neq 0 (
    echo.
    echo [!] 程序运行出错，请检查 scripts\RE5_Fix_Wizard.ps1 是否存在。
    pause
)
popd
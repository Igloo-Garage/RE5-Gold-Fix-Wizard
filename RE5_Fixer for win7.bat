@echo off
:: 锁定盘符与当前目录
pushd "%~dp0"

:: 绕过权限拉起 scripts 文件夹下的 PowerShell 脚本
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0scripts\RE5_Fix_Wizard.ps1"

if %errorlevel% neq 0 (
    echo.
    echo [!] 脚本运行出错，请检查 scripts 文件夹内是否存在 RE5_Fix_Wizard.ps1
)

pause
popd
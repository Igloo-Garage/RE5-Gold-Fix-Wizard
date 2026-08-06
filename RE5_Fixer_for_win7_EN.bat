@echo off
:: Lock drive and current directory
pushd "%~dp0"

:: Bypass execution policy and launch the PowerShell script
powershell -ExecutionPolicy Bypass -NoProfile -File "%~dp0scripts\RE5_Fix_Wizard_EN.ps1"

if %errorlevel% neq 0 (
    echo.
    echo [!] Script error. Check that RE5_Fix_Wizard_EN.ps1 exists in the scripts folder.
)

pause
popd

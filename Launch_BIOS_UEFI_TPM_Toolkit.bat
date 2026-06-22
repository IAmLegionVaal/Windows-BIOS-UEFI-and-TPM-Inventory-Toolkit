@echo off
setlocal
cd /d "%~dp0"

:menu
set "ACTION="
set "CHOICE="
cls
echo ============================================================
echo   BIOS UEFI AND TPM TOOLKIT
echo ============================================================
echo   1. Diagnose firmware and TPM state
echo   2. Run safe TPM repair workflow
echo   3. Start or restart TPM Base Services
echo   4. Enable TPM auto-provisioning
echo   5. Initialize TPM
echo   6. Open TPM Management
echo   7. Restart into UEFI or firmware settings
echo   0. Exit
echo ============================================================
set /p CHOICE=Select an option: 

if "%CHOICE%"=="1" set "ACTION=Diagnose"
if "%CHOICE%"=="2" set "ACTION=RepairAllSafe"
if "%CHOICE%"=="3" set "ACTION=StartTpmService"
if "%CHOICE%"=="4" set "ACTION=EnableTpmAutoProvisioning"
if "%CHOICE%"=="5" set "ACTION=InitializeTpm"
if "%CHOICE%"=="6" set "ACTION=OpenTpmManagement"
if "%CHOICE%"=="7" set "ACTION=RebootToFirmware"
if "%CHOICE%"=="0" goto end
if not defined ACTION goto menu

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Windows_BIOS_UEFI_TPM_Toolkit.ps1" -Action "%ACTION%"
echo.
pause
goto menu

:end
endlocal

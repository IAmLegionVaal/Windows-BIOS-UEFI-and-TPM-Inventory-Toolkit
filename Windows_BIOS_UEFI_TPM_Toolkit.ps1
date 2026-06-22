#requires -Version 5.1
<#
.SYNOPSIS
    Windows BIOS, UEFI, Secure Boot and TPM inventory and repair toolkit.
.DESCRIPTION
    Collects firmware and TPM evidence by default. Guarded repair actions can
    start TPM Base Services, enable TPM auto-provisioning, initialize the TPM,
    or restart the device into firmware settings.
.NOTES
    Created by Dewald Pretorius - L2 IT Support Engineer.
#>

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Diagnose','RepairAllSafe','StartTpmService','EnableTpmAutoProvisioning','InitializeTpm','OpenTpmManagement','RebootToFirmware')]
    [string]$Action = 'Diagnose',
    [string]$OutputPath,
    [switch]$DryRun,
    [switch]$Yes
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ScriptVersion = '1.0.1'
$Stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$ExitCode = 0
$RebootRequired = $false

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path ([Environment]::GetFolderPath('Desktop')) "BIOS_UEFI_TPM_$Stamp"
}
New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null
$LogPath = Join-Path $OutputPath 'toolkit.log'

function Write-Log {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('INFO','WARN','ERROR','SUCCESS','DRYRUN')][string]$Level = 'INFO'
    )
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    switch ($Level) {
        'WARN' { Write-Host $Message -ForegroundColor Yellow }
        'ERROR' { Write-Host $Message -ForegroundColor Red }
        'SUCCESS' { Write-Host $Message -ForegroundColor Green }
        'DRYRUN' { Write-Host "DRY RUN: $Message" -ForegroundColor Cyan }
        default { Write-Host $Message }
    }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Require-Administrator {
    if (-not (Test-IsAdministrator)) {
        throw 'This repair requires an elevated PowerShell session.'
    }
}

function Confirm-RepairAction {
    param(
        [Parameter(Mandatory)][string]$Message,
        [string]$Token = 'REPAIR'
    )
    if ($DryRun -or $Yes) { return $true }
    return (Read-Host "$Message Type $Token to continue") -eq $Token
}

function Get-FirmwareType {
    try {
        $value = (Get-ComputerInfo -Property BiosFirmwareType -ErrorAction Stop).BiosFirmwareType
        if ($value) { return [string]$value }
    } catch {}

    try {
        $peType = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction Stop).PEFirmwareType
        switch ([int]$peType) {
            1 { return 'BIOS' }
            2 { return 'UEFI' }
            default { return "Unknown ($peType)" }
        }
    } catch {}
    return 'Unknown'
}

function Get-SecureBootState {
    try {
        return [bool](Confirm-SecureBootUEFI -ErrorAction Stop)
    } catch {
        return $null
    }
}

function Get-TpmState {
    if (-not (Get-Command Get-Tpm -ErrorAction SilentlyContinue)) {
        return [pscustomobject]@{
            CmdletAvailable = $false
            TpmPresent = $null
            TpmReady = $null
            TpmEnabled = $null
            TpmActivated = $null
            TpmOwned = $null
            AutoProvisioning = $null
            LockedOut = $null
            RestartPending = $null
            ManufacturerIdTxt = $null
            ManufacturerVersion = $null
        }
    }

    $tpm = Get-Tpm
    return [pscustomobject]@{
        CmdletAvailable = $true
        TpmPresent = $tpm.TpmPresent
        TpmReady = $tpm.TpmReady
        TpmEnabled = $tpm.TpmEnabled
        TpmActivated = $tpm.TpmActivated
        TpmOwned = $tpm.TpmOwned
        AutoProvisioning = $tpm.AutoProvisioning
        LockedOut = $tpm.LockedOut
        RestartPending = $tpm.RestartPending
        ManufacturerIdTxt = $tpm.ManufacturerIdTxt
        ManufacturerVersion = $tpm.ManufacturerVersion
    }
}

function Save-State {
    param([Parameter(Mandatory)][string]$Stage)

    $bios = Get-CimInstance Win32_BIOS
    $baseboard = Get-CimInstance Win32_BaseBoard
    $computer = Get-CimInstance Win32_ComputerSystem
    $os = Get-CimInstance Win32_OperatingSystem
    $tpmService = Get-Service -Name TBS -ErrorAction SilentlyContinue
    $secureBoot = Get-SecureBootState
    $tpm = Get-TpmState

    $state = [ordered]@{
        Stage = $Stage
        Generated = (Get-Date).ToString('o')
        ScriptVersion = $ScriptVersion
        Computer = $env:COMPUTERNAME
        IsAdministrator = (Test-IsAdministrator)
        OperatingSystem = [ordered]@{
            Caption = $os.Caption
            Version = $os.Version
            BuildNumber = $os.BuildNumber
        }
        System = [ordered]@{
            Manufacturer = $computer.Manufacturer
            Model = $computer.Model
            SystemType = $computer.SystemType
            TotalPhysicalMemoryGB = [math]::Round([double]$computer.TotalPhysicalMemory / 1GB, 2)
        }
        BIOS = [ordered]@{
            Manufacturer = $bios.Manufacturer
            SMBIOSBIOSVersion = $bios.SMBIOSBIOSVersion
            Version = $bios.Version
            ReleaseDate = $bios.ReleaseDate
            SerialNumber = $bios.SerialNumber
            SMBIOSMajorVersion = $bios.SMBIOSMajorVersion
            SMBIOSMinorVersion = $bios.SMBIOSMinorVersion
        }
        BaseBoard = [ordered]@{
            Manufacturer = $baseboard.Manufacturer
            Product = $baseboard.Product
            Version = $baseboard.Version
            SerialNumber = $baseboard.SerialNumber
        }
        FirmwareType = Get-FirmwareType
        SecureBootEnabled = $secureBoot
        TpmService = if ($tpmService) {
            [ordered]@{ Name = $tpmService.Name; Status = [string]$tpmService.Status; StartType = [string]$tpmService.StartType }
        } else { $null }
        TPM = $tpm
    }

    $jsonPath = Join-Path $OutputPath "$Stage.json"
    $state | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $jsonPath -Encoding UTF8

    $summary = @(
        "Computer: $($state.Computer)"
        "System: $($state.System.Manufacturer) $($state.System.Model)"
        "BIOS: $($state.BIOS.Manufacturer) $($state.BIOS.SMBIOSBIOSVersion)"
        "Firmware Type: $($state.FirmwareType)"
        "Secure Boot Enabled: $($state.SecureBootEnabled)"
        "TPM Present: $($state.TPM.TpmPresent)"
        "TPM Ready: $($state.TPM.TpmReady)"
        "TPM Auto Provisioning: $($state.TPM.AutoProvisioning)"
    )
    $summary | Set-Content -LiteralPath (Join-Path $OutputPath "$Stage-summary.txt") -Encoding UTF8
    Write-Log "Saved $Stage firmware and TPM state." 'SUCCESS'
    return $state
}

function Invoke-StartTpmService {
    Require-Administrator
    $service = Get-Service -Name TBS -ErrorAction SilentlyContinue
    if (-not $service) {
        throw 'TPM Base Services (TBS) is not available on this system.'
    }
    if (-not (Confirm-RepairAction 'Start or restart TPM Base Services?')) { throw 'User cancelled.' }

    if ($DryRun) {
        Write-Log 'Would start or restart TPM Base Services.' 'DRYRUN'
        return
    }

    if ($service.Status -eq 'Running') {
        Restart-Service -Name TBS -Force -ErrorAction Stop
    } else {
        Start-Service -Name TBS -ErrorAction Stop
    }
    (Get-Service -Name TBS).WaitForStatus('Running', [TimeSpan]::FromSeconds(30))
    Write-Log 'TPM Base Services is running.' 'SUCCESS'
}

function Invoke-EnableTpmAutoProvisioning {
    Require-Administrator
    if (-not (Get-Command Enable-TpmAutoProvisioning -ErrorAction SilentlyContinue)) {
        throw 'Enable-TpmAutoProvisioning is not available on this Windows edition.'
    }
    if (-not (Confirm-RepairAction 'Enable Windows TPM auto-provisioning?')) { throw 'User cancelled.' }

    if ($DryRun) {
        Write-Log 'Would enable TPM auto-provisioning.' 'DRYRUN'
        return
    }

    $result = Enable-TpmAutoProvisioning
    $result | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $OutputPath 'enable-auto-provisioning-result.json') -Encoding UTF8
    $after = Get-TpmState
    if ($after.AutoProvisioning -notmatch 'Enabled') {
        Write-Log "TPM auto-provisioning returned state '$($after.AutoProvisioning)'. A restart or firmware action may still be required." 'WARN'
    } else {
        Write-Log 'TPM auto-provisioning is enabled.' 'SUCCESS'
    }
}

function Invoke-InitializeTpm {
    Require-Administrator
    if (-not (Get-Command Initialize-Tpm -ErrorAction SilentlyContinue)) {
        throw 'Initialize-Tpm is not available on this Windows edition.'
    }

    $current = Get-TpmState
    if ($current.TpmPresent -eq $false) { throw 'No compatible TPM was detected.' }
    if ($current.TpmReady -eq $true) {
        Write-Log 'The TPM already reports Ready. No initialization was required.' 'SUCCESS'
        return
    }

    if (-not (Confirm-RepairAction 'Initialize the TPM for Windows use without clearing it? Firmware confirmation or a restart may be required.')) {
        throw 'User cancelled.'
    }

    if ($DryRun) {
        Write-Log 'Would run Initialize-Tpm without allowing a TPM clear.' 'DRYRUN'
        return
    }

    $result = Initialize-Tpm
    $result | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $OutputPath 'initialize-tpm-result.json') -Encoding UTF8
    $after = Get-TpmState
    if ($after.RestartPending) {
        $script:RebootRequired = $true
        Write-Log 'TPM initialization started and reports a pending restart.' 'WARN'
    } elseif ($after.TpmReady) {
        Write-Log 'TPM initialization completed and the TPM reports Ready.' 'SUCCESS'
    } else {
        Write-Log 'TPM initialization could not complete automatically. Review initialize-tpm-result.json and firmware requirements. The toolkit did not clear the TPM.' 'WARN'
    }
}

function Invoke-OpenTpmManagement {
    if ($DryRun) {
        Write-Log 'Would open tpm.msc.' 'DRYRUN'
        return
    }
    Start-Process 'tpm.msc'
    Write-Log 'Opened TPM Management.' 'SUCCESS'
}

function Invoke-RebootToFirmware {
    Require-Administrator
    if (-not (Confirm-RepairAction 'Restart Windows directly into UEFI/firmware settings?' -Token 'REBOOT')) {
        throw 'User cancelled.'
    }
    if ($DryRun) {
        Write-Log 'Would restart Windows into firmware settings.' 'DRYRUN'
        return
    }
    Write-Log 'Restarting into firmware settings.' 'WARN'
    Start-Process -FilePath 'shutdown.exe' -ArgumentList '/r','/fw','/t','0' -Wait
}

Write-Log "BIOS UEFI TPM Toolkit $ScriptVersion started. Action=$Action DryRun=$DryRun"
$before = Save-State -Stage 'before'

try {
    switch ($Action) {
        'Diagnose' { }
        'RepairAllSafe' {
            Invoke-StartTpmService
            Invoke-EnableTpmAutoProvisioning
            Invoke-InitializeTpm
        }
        'StartTpmService' { Invoke-StartTpmService }
        'EnableTpmAutoProvisioning' { Invoke-EnableTpmAutoProvisioning }
        'InitializeTpm' { Invoke-InitializeTpm }
        'OpenTpmManagement' { Invoke-OpenTpmManagement }
        'RebootToFirmware' { Invoke-RebootToFirmware }
    }
} catch {
    if ($_.Exception.Message -eq 'User cancelled.') {
        $ExitCode = 10
        Write-Log 'Action cancelled by the user.' 'WARN'
    } elseif ($_.Exception.Message -match 'elevated') {
        $ExitCode = 4
        Write-Log $_.Exception.Message 'ERROR'
    } elseif ($_.Exception.Message -match 'not available|not detected|No compatible') {
        $ExitCode = 2
        Write-Log $_.Exception.Message 'ERROR'
    } else {
        $ExitCode = 20
        Write-Log $_.Exception.Message 'ERROR'
    }
} finally {
    try { [void](Save-State -Stage 'after') } catch { Write-Log "Post-action snapshot failed: $($_.Exception.Message)" 'WARN' }
}

if ($RebootRequired) {
    Write-Log 'A Windows restart is required to complete TPM provisioning.' 'WARN'
}
if ($ExitCode -eq 0) {
    Write-Log "Completed successfully. Output: $OutputPath" 'SUCCESS'
} else {
    Write-Log "Completed with exit code $ExitCode. Output: $OutputPath" 'ERROR'
}
exit $ExitCode

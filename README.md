# Windows BIOS, UEFI and TPM Inventory and Repair Toolkit

A PowerShell toolkit for firmware inventory, Secure Boot and TPM readiness checks, plus guarded TPM recovery actions, created by **Dewald Pretorius**.

## Files

- `Windows_BIOS_UEFI_TPM_Toolkit.ps1` — diagnostics and repair actions.
- `Launch_BIOS_UEFI_TPM_Toolkit.bat` — interactive technician menu.

## Diagnostic coverage

- BIOS manufacturer, version, release date and serial number
- Motherboard manufacturer, product and serial number
- System manufacturer, model and memory
- BIOS versus UEFI firmware mode
- Secure Boot state
- TPM presence, readiness, ownership and lockout state
- TPM manufacturer and firmware version
- TPM Base Services status

## Actual repair actions

The repository includes working remediation actions rather than only information collection:

- Start or restart TPM Base Services.
- Enable Windows TPM auto-provisioning.
- Initialize a detected TPM for Windows use.
- Open TPM Management.
- Restart directly into UEFI or firmware settings.
- Run the service, auto-provisioning and initialization actions as a combined guarded workflow.

The tool deliberately does not clear the TPM or erase TPM-backed keys.

## Usage

Diagnose only:

```powershell
.\Windows_BIOS_UEFI_TPM_Toolkit.ps1 -Action Diagnose
```

Preview the repair workflow:

```powershell
.\Windows_BIOS_UEFI_TPM_Toolkit.ps1 -Action RepairAllSafe -DryRun
```

Run TPM recovery:

```powershell
.\Windows_BIOS_UEFI_TPM_Toolkit.ps1 -Action RepairAllSafe
```

Restart into firmware settings:

```powershell
.\Windows_BIOS_UEFI_TPM_Toolkit.ps1 -Action RebootToFirmware
```

## Safety

- Diagnostics are the default.
- Repairs require administrator rights.
- Repairs require typing `REPAIR` unless `-Yes` is supplied.
- Firmware restart requires typing `REBOOT`.
- `-DryRun` previews actions.
- The toolkit never calls `Clear-Tpm`.
- TPM initialization may require firmware confirmation or a restart.
- Secure Boot cannot normally be enabled safely from a generic Windows script and is therefore reported rather than changed.

## Validation status

The original BIOS, UEFI and TPM information and launch actions were tested successfully by the author on his own Windows machines. This repository preserves those workflows and adds guarded TPM service, provisioning and initialization repair actions. Results vary by motherboard firmware, TPM version, Windows edition, organisation policy and physical-presence requirements.

## Output

Each run creates a timestamped desktop folder containing:

- `before.json` and `after.json`
- Before-and-after text summaries
- TPM command result JSON when applicable
- `toolkit.log`

## Exit codes

| Code | Meaning |
|---:|---|
| 0 | Completed successfully |
| 2 | TPM or required Windows capability unavailable |
| 4 | Elevation required |
| 10 | User cancelled |
| 20 | Repair or verification failed |

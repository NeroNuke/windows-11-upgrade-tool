# Windows 11 Upgrade Utility

A PowerShell utility for IT administrators to assess Windows 11 upgrade readiness and troubleshoot missing upgrade offers on remote Windows computers.

The utility brings Group Policy refresh, compatibility assessment, Windows Update scanning and upgrade status checks together in a single interactive menu.

## Features

- Refresh computer Group Policy and check for Windows 11 upgrade restrictions.
- Optionally purge computer Kerberos tickets and refresh policy again.
- Run the Microsoft Compatibility Appraiser and verify that a new run has completed.
- Display compatibility indicators, reported assessment timestamps and assessment age when available.
- Handle Appraiser `E_PENDING` results with an explicit warning when existing assessment data may be outdated.
- Scan for available updates and report whether a Windows 11 upgrade offer is detected.
- Check Windows 11 upgrade history and pending reboot indicators.
- Validate DNS resolution and WinRM connectivity before connecting to a computer.

## Requirements

- A Windows administration computer with Windows PowerShell 5.1 (recommended).
- Network access to the target Windows computer and working name resolution.
- PowerShell remoting (WinRM) configured and accessible on the target.
- Sufficient administrative permissions on the target computer.
- Access to the target computer's configured Windows Update infrastructure for online scans.

The upgrade refresh and compatibility checks are intended for Windows 10 targets. Update scanning and upgrade status checks can also be used on Windows 11 targets.

## Getting started

1. Download `Win11UpgradeUtility.ps1` from the [latest release](https://github.com/NeroNuke/windows-11-upgrade-tool/releases/latest).
2. Open Windows PowerShell with an account that has the required permissions on the target computer.
3. Navigate to the folder containing the script and run:

   ```powershell
   .\Win11UpgradeUtility.ps1
   ```

4. Enter the target computer name and select an action from the menu.

Your current Windows credentials are used for remote connections. Follow your organization's PowerShell execution policies and remote access requirements.

## Available actions

| Option | Action | Description |
| :---: | --- | --- |
| 1 | Full upgrade refresh | Check upgrade restrictions and refresh Group Policy if needed, run the Compatibility Appraiser, display compatibility results, scan for updates and check upgrade status. |
| 2 | Refresh Group Policy | Refresh computer policy and, if a restriction is detected, offer to purge computer Kerberos tickets and retry. |
| 3 | Run Compatibility Appraiser | Start the assessment and display its compatibility indicators. |
| 4 | Check Windows 11 compatibility | Read the existing compatibility indicators from the registry without starting a new assessment. |
| 5 | Search for available updates | Scan for missing, non-hidden updates and check for a Windows 11 upgrade offer on Windows 10. |
| 6 | Check upgrade and reboot status | Display upgrade history, the current Windows version and pending reboot indicators. |
| C | Change computer | Select another target computer. |
| 0 | Exit | Close the utility. |

## Important notes

- The utility does not install or download Windows 11, bypass hardware requirements, or forcibly remove upgrade restrictions or restart a computer.
- Refreshing computer Group Policy and purging computer Kerberos tickets can affect the target's active policies and authentication state. Only use these actions on computers you administer.
- A successful compatibility assessment does not guarantee that Windows Update will offer an upgrade immediately. Policies, update sources, safeguard holds and other factors may affect availability.
- If the Appraiser returns `E_PENDING` and you choose to continue, existing compatibility information may be outdated.
- Upgrade status is inferred from the current OS, Windows Update history and reboot indicators. Upgrade-title matching currently recognizes English and Slovenian title patterns; other display languages may not be recognized.
- Test the utility in your environment before using it broadly.
- If Group Policy refresh times out and you choose to continue, policy processing may still be in progress.

## License

This project is distributed under the [MIT License](LICENSE).

# Changelog

## [1.0.3]

- Fixed duplicate Group Policy messages.
- Improved console output spacing and consistency.

## [1.0.2]

- Optimized Group Policy refresh by skipping unnecessary updates when no upgrade restriction is detected.
- Retained forced Group Policy refresh as a separate menu action.

## [1.0.1]

- Fixed potential hangs during Group Policy refresh by adding timeout handling with optional continuation.
- Unified confirmation prompts and cancellation handling.
- Improved console feedback and code readability.

## [1.0.0]

First stable release.

- Added Compatibility Appraiser `E_PENDING` handling with optional continuation using existing assessment data.
- Added compatibility assessment timestamps and age indicators.
- Added detection of Windows 11 upgrade availability in scan results.
- Integrated upgrade and reboot status checks into the full refresh workflow.
- Improved computer information, console output and operation feedback.
- Added project documentation and MIT license.

## [0.3.0-beta]

- Introduced an interactive menu with individual actions.
- Added DNS and WinRM connectivity validation.
- Added upgrade history and pending reboot status checks.

## [0.2.0-alpha]

- Added Group Policy refresh, upgrade restriction checks and Kerberos ticket refresh.
- Improved compatibility assessment and update scan validation.

## [0.1.0-alpha]

- Initial remote compatibility assessment and Windows Update scan.

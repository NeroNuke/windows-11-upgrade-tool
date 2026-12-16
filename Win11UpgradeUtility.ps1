$ErrorActionPreference = "Stop"
$PC = ""

$RemoteScript = {
    param($Action)

    $ErrorActionPreference = "Stop"

    $TaskPath = "\Microsoft\Windows\Application Experience\"
    $TaskName = "Microsoft Compatibility Appraiser"
    $RegPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators"
    $WUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"

    # --------------------------------------------------
    # Group Policy
    # --------------------------------------------------

    function Update-ComputerPolicy {
        $GPResult = gpupdate.exe /force /target:computer /wait:120
        $GPExitCode = $LASTEXITCODE

        $GPResult | Where-Object { $_ -match '\S' } | ForEach-Object {
            Write-Host $_
        }

        if ($GPExitCode -ne 0) {
            throw "Group Policy update failed or timed out."
        }
    }

    function Test-UpgradeRestriction {
		if (-not (Test-Path $WUPath)) {
			return $false
		}

		$Policy = Get-ItemProperty $WUPath

		return (
			($Policy.TargetReleaseVersion -eq 1 -and
			 $Policy.ProductVersion -eq "Windows 10") -or
			$Policy.DisableOSUpgrade -eq 1
		)
	}

    function Invoke-PolicyRefresh {
		Update-ComputerPolicy

		Write-Host ""
		Write-Host "Checking Windows 11 upgrade policy..."

		if (Test-UpgradeRestriction) {
			Write-Host "Windows 11 upgrade restriction detected." -ForegroundColor Yellow
			Write-Host ""

			$Choice = (Read-Host "Refresh computer Kerberos tickets and retry? (Y/N)").Trim().ToUpper()

			if ($Choice -ne "Y") {
				throw "Windows 11 upgrade is restricted by policy."
			}

			Write-Host ""
			Write-Host "Refreshing computer Kerberos tickets..."

			$KlistResult = klist.exe -li 0x3e7 purge
			$KlistExitCode = $LASTEXITCODE

			if ($KlistExitCode -ne 0) {
				throw "Failed to purge computer Kerberos tickets."
			}

			Write-Host "Computer Kerberos tickets purged successfully." -ForegroundColor Green

			Write-Host ""
			Write-Host "Updating Group Policy again..."
			Update-ComputerPolicy

			Write-Host ""
			Write-Host "Rechecking Windows 11 upgrade policy..."

			if (Test-UpgradeRestriction) {
				throw "Windows 11 upgrade is still restricted by policy."
			}
		}

		Write-Host "No Windows 10 target or legacy upgrade restriction detected." -ForegroundColor Green
	}

    # --------------------------------------------------
    # Compatibility Appraiser
    # --------------------------------------------------

    function Invoke-CompatibilityAppraiser {
        $PreviousRun = (
            Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName
        ).LastRunTime

        Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
        Start-Sleep -Seconds 10

        $Deadline = (Get-Date).AddMinutes(5)

        do {
            $Task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
            $Info = Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName

            if ($Task.State -eq "Ready" -and $Info.LastRunTime -gt $PreviousRun) {
                break
            }

            Start-Sleep -Seconds 5

        } while ((Get-Date) -lt $Deadline)

        # Only accept a result from a newly completed run.
        if (
            $Task.State -ne "Ready" -or
            $Info.LastRunTime -le $PreviousRun
        ) {
            throw "Appraiser not completed successfully. State: $($Task.State), Result: $($Info.LastTaskResult)"
        }

        if ($Info.LastTaskResult -eq 0) {
            Write-Host "Compatibility Appraiser completed successfully." -ForegroundColor Green
            return "Success"
        }

        if ($Info.LastTaskResult -eq 2147483658) {
            Write-Host "WARNING: Appraiser returned 0x8000000A (E_PENDING)." -ForegroundColor Yellow
            Write-Host "A new compatibility assessment could not be confirmed." -ForegroundColor Yellow
            Write-Host "Existing compatibility data may be outdated." -ForegroundColor Yellow
            Write-Host ""

            do {
                $Continue = (Read-Host "Continue anyway? (Y/N, default: N)").Trim().ToUpper()

                if ($Continue -eq "Y") {
                    Write-Host "Continuing with existing compatibility data." -ForegroundColor Yellow
                    return "ContinueWithWarning"
                }

                if ($Continue -in @("N", "")) {
                    return "Cancelled"
                }

                Write-Host "Invalid option. Enter Y or N." -ForegroundColor Yellow
            } while ($true)
        }

        throw "Appraiser not completed successfully. State: $($Task.State), Result: $($Info.LastTaskResult)"
    }

    # --------------------------------------------------
    # Compatibility results
    # --------------------------------------------------

    function Get-CompatibilityResults {
        if (-not (Test-Path $RegPath)) {
            throw "Compatibility assessment registry path not found."
        }

        $Compatibility = Get-ChildItem $RegPath | ForEach-Object {
            $Data = Get-ItemProperty $_.PSPath
            $LastAssessment = "Unknown"
            $AssessmentAge = "Unknown"

            if ($Data.Timestamp -gt 0) {
                try {
                    $AssessmentTime = [DateTime]::FromFileTime([long]$Data.Timestamp)
                    $LastAssessment = $AssessmentTime.ToString("dd.MM.yyyy HH:mm:ss")
                    $Age = (Get-Date) - $AssessmentTime

                    if ($Age.Ticks -ge 0) {
                        $AssessmentAge = "{0}d {1}h {2}m" -f $Age.Days, $Age.Hours, $Age.Minutes
                    }
                }
                catch {
                    # Keep the upgrade indicators visible if the timestamp is invalid.
                }
            }

            [PSCustomObject]@{
                PSChildName    = $Data.PSChildName
                UpgEx          = $Data.UpgEx
                UpgExU         = $Data.UpgExU
                RedReason      = $Data.RedReason
                GatedBlockId   = $Data.GatedBlockId
                GatedBlockReason = $Data.GatedBlockReason
                LastAssessment = $LastAssessment
                AssessmentAge  = $AssessmentAge
            }
        }

        if (-not $Compatibility) {
            throw "No compatibility assessment data found."
        }

        Write-Host ($Compatibility |
            Format-Table -AutoSize |
            Out-String -Width 240).Trim()
    }

    # --------------------------------------------------
    # Windows Update scan
    # --------------------------------------------------

    function Search-AvailableUpdates {
        $Session = New-Object -ComObject Microsoft.Update.Session
        $Searcher = $Session.CreateUpdateSearcher()
        $Searcher.Online = $true

        $Result = $Searcher.Search("IsInstalled=0 and IsHidden=0")

        Write-Host "Scan result: $($Result.ResultCode)"
        Write-Host "Available updates: $($Result.Updates.Count)"

        if ($Result.ResultCode -ne 2) {
            throw "Windows Update scan did not complete successfully."
        }

        if ($Result.Updates.Count -gt 0) {
            Write-Host ""

            Write-Host ($Result.Updates |
                Select-Object Title, IsDownloaded |
                Format-Table -AutoSize |
                Out-String -Width 200).Trim()
        }
        else {
            Write-Host "No available updates found." -ForegroundColor Yellow
        }
		
		$Windows11Upgrade = $Result.Updates |
		Where-Object {
			$_.Title -match "^Windows 11$|^Windows 11,\s*(version|razli)|^(upgrade to|nadgradnja na) Windows 11\b"
		}

		Write-Host ""

		if ($OS.Caption -match "Windows 10" -and -not $Windows11Upgrade) {
			Write-Host "Windows 11 upgrade not currently offered." -ForegroundColor Yellow
		}
    }

    # --------------------------------------------------
    # Upgrade and reboot status
    # --------------------------------------------------

    function Get-UpgradeStatus {

        $OS = Get-CimInstance Win32_OperatingSystem

        $WURebootPending = Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired"
        $CBSRebootPending = Test-Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending"

        Write-Host "Last boot:          $($OS.LastBootUpTime.ToString('dd.MM.yyyy HH:mm:ss'))"
        Write-Host "WU reboot pending:  $WURebootPending"
        Write-Host "CBS reboot pending: $CBSRebootPending"

        Write-Host ""
        Write-Host "Windows 11 upgrade history..." -ForegroundColor Cyan
        Write-Host ""

        $Session = New-Object -ComObject Microsoft.Update.Session
        $Searcher = $Session.CreateUpdateSearcher()
        $Count = $Searcher.GetTotalHistoryCount()

        $Upgrade = $null

        if ($Count -gt 0) {
            $Upgrade = $Searcher.QueryHistory(0, [Math]::Min(200, $Count)) |
                Where-Object { $_.Title -match "Windows 11" -and $_.Operation -eq 1 } |
                Where-Object { $_.Title -match "Windows 11,\s*(version|razli)" -or $_.Title -match "^Windows 11$" -or $_.Title -match "upgrade to Windows 11|nadgradnja na Windows 11" } |
                Sort-Object Date -Descending |
                Select-Object -First 1
        }

        if ($Upgrade) {

            $UpgradeResult = switch ($Upgrade.ResultCode) {
                0 { "Not started" }
                1 { "In progress" }
                2 { "Succeeded" }
                3 { "Succeeded with errors" }
                4 { "Failed" }
                5 { "Aborted" }
                default { "Unknown" }
            }

            $ErrorCode = "0x{0:X8}" -f $Upgrade.HResult

            Write-Host "Title:      $($Upgrade.Title)"
            Write-Host "Date:       $($Upgrade.Date.ToLocalTime().ToString('dd.MM.yyyy HH:mm:ss'))"
            Write-Host "Result:     $UpgradeResult ($($Upgrade.ResultCode))"
            Write-Host "Error code: $ErrorCode"
        }
        else {
            Write-Host "No Windows 11 upgrade history found." -ForegroundColor Yellow
        }

        Write-Host ""

        if ($OS.Caption -match "Windows 11") {
            Write-Host "Upgrade status: Windows 11 installed" -ForegroundColor Green
        }
        elseif (
            $Upgrade -and
            $ErrorCode -eq "0x80242014" -and
            ($WURebootPending -or $CBSRebootPending)
        ) {
            Write-Host "Upgrade status: Pending restart" -ForegroundColor Yellow
        }
        elseif ($Upgrade -and $Upgrade.ResultCode -eq 4) {
            Write-Host "Upgrade status: Failed" -ForegroundColor Red
        }
        elseif ($Upgrade -and $Upgrade.ResultCode -eq 5) {
            Write-Host "Upgrade status: Aborted" -ForegroundColor Red
        }
        elseif ($WURebootPending -or $CBSRebootPending) {
            Write-Host "Upgrade status: Restart required (upgrade not confirmed)" -ForegroundColor Yellow
        }
        elseif ($Upgrade -and $Upgrade.ResultCode -eq 1) {
            Write-Host "Upgrade status: In progress (last recorded result)" -ForegroundColor Cyan
        }
        else {
            Write-Host "Upgrade status: Not confirmed" -ForegroundColor Yellow
        }
    }

    # --------------------------------------------------
    # Computer information
    # --------------------------------------------------

    $OS = Get-CimInstance Win32_OperatingSystem

	if ($Action -notin @("5", "6") -and $OS.Caption -notmatch "Windows 10") {
		throw "Computer is not running Windows 10."
	}

	Write-Host ""

    # --------------------------------------------------
    # Execute selected action
    # --------------------------------------------------

    $AppraiserResult = $null

    switch ($Action) {

        "1" {
            Write-Host "[1/5] Updating Group Policy..." -ForegroundColor Cyan
            Write-Host ""
            Invoke-PolicyRefresh

            Write-Host ""
            Write-Host "[2/5] Running Compatibility Appraiser..." -ForegroundColor Cyan
            Write-Host ""
            $AppraiserResult = Invoke-CompatibilityAppraiser

            if ($AppraiserResult -eq "Cancelled") {
                break
            }

            Write-Host ""
            Write-Host "[3/5] Checking Windows 11 compatibility..." -ForegroundColor Cyan
            Write-Host ""
            Get-CompatibilityResults

            Write-Host ""
            Write-Host "[4/5] Searching for available updates..." -ForegroundColor Cyan
            Write-Host ""
            Search-AvailableUpdates
			
			Write-Host ""
			Write-Host "[5/5] Checking upgrade and reboot status..." -ForegroundColor Cyan
			Write-Host ""
			Get-UpgradeStatus
        }

        "2" {
            Write-Host "Updating Group Policy..." -ForegroundColor Cyan
            Write-Host ""
            Invoke-PolicyRefresh
        }

        "3" {
            Write-Host "Running Compatibility Appraiser..." -ForegroundColor Cyan
            Write-Host ""
            $AppraiserResult = Invoke-CompatibilityAppraiser

            if ($AppraiserResult -eq "Cancelled") {
                break
            }

            Write-Host ""
            Write-Host "Checking Windows 11 compatibility..." -ForegroundColor Cyan
            Write-Host ""
            Get-CompatibilityResults
        }

        "4" {
            Write-Host "Checking Windows 11 compatibility..." -ForegroundColor Cyan
            Write-Host ""
            Get-CompatibilityResults
        }

        "5" {
            Write-Host "Searching for available updates..." -ForegroundColor Cyan
            Write-Host ""
            Search-AvailableUpdates
        }

        "6" {
			Write-Host "Checking upgrade and reboot status..." -ForegroundColor Cyan
			Write-Host ""
            Get-UpgradeStatus
        }

        default {
            throw "Invalid action selected."
        }
    }

    Write-Host ""

	if ($AppraiserResult -eq "Cancelled") {
		Write-Host "${env:COMPUTERNAME}: Operation cancelled by user." -ForegroundColor Yellow
	}
	elseif ($AppraiserResult -eq "ContinueWithWarning") {
		Write-Host "${env:COMPUTERNAME}: Operation completed with warnings." -ForegroundColor Yellow
	}
	else {
		Write-Host "${env:COMPUTERNAME}: Operation completed successfully." -ForegroundColor Green
	}
}

# --------------------------------------------------
# Interactive menu
# --------------------------------------------------

while ($true) {

    if ([string]::IsNullOrWhiteSpace($PC)) {
        Write-Host ""
        Write-Host "==================================================" -ForegroundColor Cyan
        Write-Host "Windows 11 Upgrade Utility" -ForegroundColor Cyan
        Write-Host "==================================================" -ForegroundColor Cyan
        Write-Host ""

        $PC = (Read-Host "Enter computer name (0 to exit)").Trim().ToUpper()

        if ($PC -eq "0") {
            break
        }

        if ([string]::IsNullOrWhiteSpace($PC)) {
            continue
        }

        Write-Host ""
        Write-Host "Checking computer availability..." -ForegroundColor Cyan

        try {
            Resolve-DnsName -Name $PC -ErrorAction Stop | Out-Null
            Write-Host "DNS resolution: OK" -ForegroundColor Green

            Test-WSMan -ComputerName $PC -ErrorAction Stop | Out-Null
            Write-Host "WinRM connection: OK" -ForegroundColor Green
			
			$ComputerInfo = Invoke-Command -ComputerName $PC -ScriptBlock {
			$OS = Get-CimInstance Win32_OperatingSystem
			$DisplayVersion = (Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue).DisplayVersion

			[PSCustomObject]@{
				OS    = "$($OS.Caption) $DisplayVersion".Trim()
				Build = $OS.BuildNumber
			}
		} -ErrorAction Stop
        }
        catch {
            Write-Host "Computer validation failed: $PC" -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Red

            $PC = ""
            continue
        }
    }

    Write-Host ""
	Write-Host "==================================================" -ForegroundColor Cyan
	Write-Host "Computer: $PC" -ForegroundColor Cyan
	Write-Host "OS: $($ComputerInfo.OS)" -ForegroundColor Cyan
	Write-Host "Build: $($ComputerInfo.Build)" -ForegroundColor Cyan
	Write-Host "==================================================" -ForegroundColor Cyan
	Write-Host ""
	
    Write-Host "SELECT ACTION" -ForegroundColor Cyan
    Write-Host "--------------------------------------------------"
    Write-Host "[1] Full upgrade refresh"
    Write-Host "[2] Refresh Group Policy and Kerberos tickets"
    Write-Host "[3] Run Compatibility Appraiser"
    Write-Host "[4] Check Windows 11 compatibility"
    Write-Host "[5] Search for available updates"
    Write-Host "[6] Check upgrade and reboot status"
    Write-Host ""
    Write-Host "[C] Change computer"
    Write-Host "[0] Exit"
    Write-Host ""

    $Choice = (Read-Host "Select option").Trim().ToUpper()

    if ($Choice -eq "0") {
        break
    }

    if ($Choice -eq "C") {
        $PC = ""
        continue
    }

    if ($Choice -notin @("1", "2", "3", "4", "5", "6")) {
        Write-Warning "Invalid option. Please try again."
        continue
    }

    try {
        Invoke-Command `
            -ComputerName $PC `
            -ScriptBlock $RemoteScript `
            -ArgumentList $Choice `
            -ErrorAction Stop
    }
    catch {
        Write-Host ""
        Write-Host "ERROR on ${PC}:" -ForegroundColor Red
        Write-Host $_.Exception.Message -ForegroundColor Red
        Write-Host ""
    }

    Write-Host ""
    Read-Host "Press Enter to return to menu" | Out-Null
}

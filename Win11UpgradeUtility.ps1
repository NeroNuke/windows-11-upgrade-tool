$PC = "COMPUTER_NAME"

Invoke-Command -ComputerName $PC -ScriptBlock {
	
	$ErrorActionPreference = "Stop"

    $TaskPath = "\Microsoft\Windows\Application Experience\"
	$TaskName = "Microsoft Compatibility Appraiser"
	$RegPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators"
	$WUPath = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"

	$OS = Get-CimInstance Win32_OperatingSystem

    Write-Host "`n==================================================" -ForegroundColor Cyan
    Write-Host "Computer: $env:COMPUTERNAME" -ForegroundColor Cyan
    Write-Host "OS: $($OS.Caption)" -ForegroundColor Cyan
	Write-Host "Build: $($OS.BuildNumber)" -ForegroundColor Cyan
    Write-Host "==================================================" -ForegroundColor Cyan
	
	if ($OS.Caption -notmatch "Windows 10") {
        Write-Warning "Computer is not running Windows 10."
        return
    }

        Write-Host "`n[1/4] Updating Group Policy..." -ForegroundColor Cyan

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

    Update-ComputerPolicy

	Write-Host "`nChecking Windows 11 upgrade policy..."

	if (Test-UpgradeRestriction) {
		Write-Host "Windows 11 upgrade restriction detected." -ForegroundColor Yellow
		Write-Host "`nRefreshing computer Kerberos tickets..."

		$KlistResult = klist.exe -li 0x3e7 purge
		$KlistExitCode = $LASTEXITCODE

		if ($KlistExitCode -ne 0) {
			Write-Warning "Failed to purge computer Kerberos tickets."
			return
		}

		Write-Host "Computer Kerberos tickets purged successfully." -ForegroundColor Green

		Write-Host ""
		Update-ComputerPolicy

		Write-Host "`nRechecking Windows 11 upgrade policy..."

		if (Test-UpgradeRestriction) {
			Write-Warning "Windows 11 upgrade is still restricted by policy."
			return
		}
	}

    Write-Host "No Windows 10 upgrade restriction detected." -ForegroundColor Green

    Write-Host "`n[2/4] Running Compatibility Appraiser..." -ForegroundColor Cyan

    $PreviousRun = (Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName).LastRunTime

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

    if (
        $Task.State -ne "Ready" -or
        $Info.LastTaskResult -ne 0 -or
        $Info.LastRunTime -le $PreviousRun
    ) {
        Write-Warning "Appraiser not completed successfully. State: $($Task.State), Result: $($Info.LastTaskResult)"
        return
    }

    Write-Host "Compatibility Appraiser completed successfully." -ForegroundColor Green

    Write-Host "`n[3/4] Checking Windows 11 compatibility..." -ForegroundColor Cyan

    $Compatibility = Get-ChildItem $RegPath | ForEach-Object {
        Get-ItemProperty $_.PSPath |
            Select-Object PSChildName, UpgEx, UpgExU,
                RedReason, GatedBlockId, GatedBlockReason
    }

    Write-Host ($Compatibility | Format-Table -AutoSize | Out-String -Width 200).Trim()

    Write-Host "`n[4/4] Searching for available updates..." -ForegroundColor Cyan

    $Session = New-Object -ComObject Microsoft.Update.Session
    $Searcher = $Session.CreateUpdateSearcher()
    $Searcher.Online = $true

    $Result = $Searcher.Search("IsInstalled=0 and IsHidden=0")

    Write-Host "Scan result: $($Result.ResultCode)"
    Write-Host "Available updates: $($Result.Updates.Count)"
	
	if ($Result.ResultCode -ne 2) {
		Write-Warning "Windows Update scan did not complete successfully."
		return
	}

    if ($Result.Updates.Count -gt 0) {
		Write-Host ""
		Write-Host ($Result.Updates |
			Select-Object Title, IsDownloaded |
			Format-Table -AutoSize | Out-String -Width 200).Trim()
	}

    Write-Host "`n==================================================" -ForegroundColor Cyan
    Write-Host "Finished: $env:COMPUTERNAME" -ForegroundColor Green
    Write-Host "==================================================`n" -ForegroundColor Cyan
}
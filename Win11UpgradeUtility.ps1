$PC = "COMPUTER_NAME"

Invoke-Command -ComputerName $PC -ScriptBlock {

    $TaskPath = "\Microsoft\Windows\Application Experience\"
    $TaskName = "Microsoft Compatibility Appraiser"
    $RegPath = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\TargetVersionUpgradeExperienceIndicators"

    Write-Host "`n[1/3] Running Compatibility Appraiser..." -ForegroundColor Cyan

    Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
    Start-Sleep -Seconds 10

    $Deadline = (Get-Date).AddMinutes(5)

    while (
        (Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName).State -eq "Running" -and
        (Get-Date) -lt $Deadline
    ) {
        Start-Sleep -Seconds 5
    }

    $Task = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
    $Info = Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName

    if ($Task.State -ne "Ready" -or $Info.LastTaskResult -ne 0) {
        Write-Warning "Appraiser not completed successfully. State: $($Task.State), Result: $($Info.LastTaskResult)"
        return
    }

    Write-Host "Compatibility Appraiser completed successfully." -ForegroundColor Green

    Write-Host "`n[2/3] Checking Windows 11 compatibility..." -ForegroundColor Cyan

    Get-ChildItem $RegPath | ForEach-Object {
        Get-ItemProperty $_.PSPath |
            Select-Object PSChildName, UpgEx, UpgExU,
                RedReason, GatedBlockId, GatedBlockReason
    } | Format-Table -AutoSize

    Write-Host "`n[3/3] Searching for available updates..." -ForegroundColor Cyan

    $Session = New-Object -ComObject Microsoft.Update.Session
    $Searcher = $Session.CreateUpdateSearcher()
    $Searcher.Online = $true

    $Result = $Searcher.Search("IsInstalled=0 and IsHidden=0")

    Write-Host "Scan result: $($Result.ResultCode)"
    Write-Host "Available updates: $($Result.Updates.Count)"

    $Result.Updates |
        Select-Object Title, IsDownloaded |
        Format-Table -AutoSize

    Write-Host "`nDone." -ForegroundColor Green
}
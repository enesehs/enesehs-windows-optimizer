# ==============================================================================
# 04-maintenance.ps1 - Safe Maintenance, Repair, Health & License Diagnostics
# ==============================================================================

function Invoke-ExternalCommand {
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,
        [string]$ArgumentList = "",
        [switch]$NoNewWindow
    )

    $params = @{
        FilePath    = $FilePath
        Wait        = $true
        PassThru    = $true
        ErrorAction = "Stop"
    }
    if (-not [string]::IsNullOrEmpty($ArgumentList)) {
        $params["ArgumentList"] = $ArgumentList
    }
    if ($NoNewWindow) {
        $params["NoNewWindow"] = $true
    }

    $proc = Start-Process @params
    return $proc.ExitCode
}

function Invoke-DiskCleanup {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Starting Safe Windows Disk Cleanup (Temp Files Only)..." -ForegroundColor Yellow }

    $regPath      = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches"
    # Strictly safe temp categories ONLY: never deletes Windows.old (Previous Installations),
    # Recycle Bin, or Update Cleanup during unattended/auto runs.
    $safeKeys     = @("Temporary Files", "Temporary Setup Files", "Old Chkdsk Files")
    $savedFlags   = @()

    try {
        Write-Log -Level Info -Message "Starting Safe Disk Cleanup (cleanmgr)"

        $cleanmgrCmd = Get-Command -Name "cleanmgr.exe" -ErrorAction SilentlyContinue
        if (-not $cleanmgrCmd) {
            Add-Result -Operation "Safe Disk Cleanup" -Status "Skipped" -Duration "00:00" -Details "cleanmgr.exe not present"
            Write-Host ("{0} cleanmgr.exe is not available on this Windows edition." -f $Script:GlyphWarn) -ForegroundColor Yellow
            if (-not $Silent) { Wait-KeyPress }
            return
        }

        # Snapshot existing StateFlags0001 values so finally restores them cleanly (even on Ctrl+C)
        foreach ($key in $safeKeys) {
            $path = Join-Path $regPath $key
            if (Test-Path -Path $path) {
                $prev = Get-RegistryValueState -Path $path -Name "StateFlags0001"
                $savedFlags += @{ Path = $path; Prev = $prev }
                Set-RegistryValueState -Path $path -Name "StateFlags0001" -Value 2 -ValueKind "DWord"
            }
        }

        $exitCode = Invoke-ExternalCommand -FilePath $cleanmgrCmd.Source -ArgumentList "/sagerun:1"
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)

        if ($exitCode -eq 0) {
            Add-Result -Operation "Safe Disk Cleanup" -Status "Success" -Duration $duration
            Write-Host ("{0} Safe Disk Cleanup completed (Windows.old and Recycle Bin untouched)!" -f $Script:GlyphCheck) -ForegroundColor Green
            Write-Log -Level Success -Message ("Safe Disk Cleanup completed in {0}" -f $duration)
        }
        else {
            Add-Result -Operation "Safe Disk Cleanup" -Status "Warning" -Duration $duration -Details ("ExitCode={0}" -f $exitCode)
            Write-Host ("{0} Disk Cleanup exited with code {1}." -f $Script:GlyphWarn, $exitCode) -ForegroundColor Yellow
            Write-Log -Level Warning -Message ("Disk Cleanup exited with code {0}" -f $exitCode)
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Safe Disk Cleanup" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Disk Cleanup failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("Disk Cleanup failed: {0}" -f $_.Exception.Message)
    }
    finally {
        foreach ($item in $savedFlags) {
            try {
                if ($item.Prev.State -eq "ValuePresent") {
                    Set-RegistryValueState -Path $item.Path -Name "StateFlags0001" -Value $item.Prev.Value -ValueKind $item.Prev.ValueKind
                }
                else {
                    Remove-RegistryValueState -Path $item.Path -Name "StateFlags0001"
                }
            }
            catch {
                $null = $_
            }
        }
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Invoke-DiskRepair {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Scanning System Volume for Errors..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Starting Disk Repair scan"
        $systemDrive = $env:SystemDrive.TrimEnd(":")

        $scanResult = $null
        try {
            $scanResult = Repair-Volume -DriveLetter $systemDrive -Scan -ErrorAction Stop
        }
        catch {
            $scanResult = $null
        }

        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)

        if ($null -ne $scanResult) {
            $resultText = [string]$scanResult
            Write-Host ("  Volume {0}: scan result -> {1}" -f $systemDrive, $resultText) -ForegroundColor Cyan

            if ($resultText -match "NoErrorsFound") {
                Add-Result -Operation "Disk Health Scan" -Status "Success" -Duration $duration
                Write-Host ("{0} No file system errors found!" -f $Script:GlyphCheck) -ForegroundColor Green
                Write-Log -Level Success -Message ("Repair-Volume scan clean on {0}:" -f $systemDrive)
            }
            else {
                Add-Result -Operation "Disk Health Scan" -Status "Warning" -Duration $duration -Details $resultText
                Write-Host ("{0} Volume errors detected ({1})." -f $Script:GlyphWarn, $resultText) -ForegroundColor Yellow
                Write-Log -Level Warning -Message ("Repair-Volume reported {0} on {1}:" -f $resultText, $systemDrive)

                if (-not $Silent -and (Confirm-Action "Attempt online SpotFix repair now?")) {
                    Repair-Volume -DriveLetter $systemDrive -SpotFix -ErrorAction Stop | Out-Null
                    Write-Host ("{0} SpotFix repair executed." -f $Script:GlyphCheck) -ForegroundColor Green
                }
            }
        }
        else {
            Write-Host "  Repair-Volume unavailable; running read-only chkdsk check..." -ForegroundColor DarkGray
            $exitCode = Invoke-ExternalCommand -FilePath "chkdsk.exe" -ArgumentList ("{0}:" -f $systemDrive) -NoNewWindow
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)

            if ($exitCode -eq 0) {
                Add-Result -Operation "Disk Health Scan" -Status "Success" -Duration $duration
                Write-Host ("{0} Read-only disk check completed cleanly!" -f $Script:GlyphCheck) -ForegroundColor Green
            }
            else {
                Add-Result -Operation "Disk Health Scan" -Status "Warning" -Duration $duration -Details ("chkdsk ExitCode={0}" -f $exitCode)
                Write-Host ("{0} chkdsk reported issues (code {1}). Run 'chkdsk {2}: /f' manually and reboot." -f $Script:GlyphWarn, $exitCode, $systemDrive) -ForegroundColor Yellow
            }
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Disk Health Scan" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Disk Repair failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("Disk Repair failed: {0}" -f $_.Exception.Message)
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Invoke-SystemFileRepair {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Starting System File Repair (DISM -> SFC)..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Starting System File Repair (DISM RestoreHealth -> SFC -> ComponentCleanup)"
        $hadWarning = $false

        # Microsoft recommended order: DISM RestoreHealth (covers CheckHealth/ScanHealth) BEFORE sfc /scannow
        Write-Host "`n[1/3] Running DISM RestoreHealth..." -ForegroundColor Cyan
        $c1 = Invoke-ExternalCommand -FilePath "DISM.exe" -ArgumentList "/Online /Cleanup-Image /RestoreHealth" -NoNewWindow
        if ($c1 -ne 0) { $hadWarning = $true }

        Write-Host "`n[2/3] Running System File Checker (sfc /scannow)..." -ForegroundColor Cyan
        $c2 = Invoke-ExternalCommand -FilePath "sfc.exe" -ArgumentList "/scannow" -NoNewWindow
        if ($c2 -ne 0) { $hadWarning = $true }

        Write-Host "`n[3/3] Running DISM StartComponentCleanup..." -ForegroundColor Cyan
        $c3 = Invoke-ExternalCommand -FilePath "DISM.exe" -ArgumentList "/Online /Cleanup-Image /StartComponentCleanup" -NoNewWindow
        if ($c3 -ne 0) { $hadWarning = $true }

        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        if (-not $hadWarning) {
            Add-Result -Operation "System File Repair" -Status "Success" -Duration $duration
            Write-Host ("`n{0} System File Repair (DISM -> SFC) completed cleanly!" -f $Script:GlyphCheck) -ForegroundColor Green
            Write-Log -Level Success -Message ("System File Repair completed cleanly in {0}" -f $duration)
        }
        else {
            $codes = "DISM=($c1,$c3) SFC=$c2"
            Add-Result -Operation "System File Repair" -Status "Warning" -Duration $duration -Details $codes
            Write-Host ("`n{0} System File Repair finished with non-zero status ({1}). Check CBS/DISM logs." -f $Script:GlyphWarn, $codes) -ForegroundColor Yellow
            Write-Log -Level Warning -Message ("System File Repair finished with warnings: {0}" -f $codes)
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "System File Repair" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} System File Repair failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("System File Repair failed: {0}" -f $_.Exception.Message)
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Invoke-WindowsUpdateCheck {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Checking for Windows Updates..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Starting Windows Update Check"

        $usoPath = Join-Path $env:SystemRoot "System32\UsoClient.exe"
        if (Test-Path -Path $usoPath) {
            $exitCode = Invoke-ExternalCommand -FilePath $usoPath -ArgumentList "StartScan" -NoNewWindow
            Write-Host "  Windows Update scan triggered (check Settings > Windows Update for results)." -ForegroundColor DarkGray
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
            if ($exitCode -eq 0) {
                Add-Result -Operation "Windows Update Check" -Status "Success" -Duration $duration
                Write-Host ("{0} Windows Update check initiated!" -f $Script:GlyphCheck) -ForegroundColor Green
            }
            else {
                Add-Result -Operation "Windows Update Check" -Status "Warning" -Duration $duration -Details ("UsoClient ExitCode={0}" -f $exitCode)
                Write-Host ("{0} UsoClient exited with code {1}." -f $Script:GlyphWarn, $exitCode) -ForegroundColor Yellow
            }
        }
        else {
            $au = New-Object -ComObject Microsoft.Update.AutoUpdate
            $au.DetectNow()
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
            Add-Result -Operation "Windows Update Check" -Status "Success" -Duration $duration
            Write-Host ("{0} Update detection triggered via COM." -f $Script:GlyphCheck) -ForegroundColor Green
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Windows Update Check" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Windows Update check failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("Windows Update check failed: {0}" -f $_.Exception.Message)
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Invoke-AntivirusScan {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Starting Microsoft Defender Quick Scan..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Starting Defender Quick Scan"
        $defenderPath = Join-Path $env:ProgramFiles "Windows Defender\MpCmdRun.exe"

        if (Test-Path -Path $defenderPath) {
            $exitCode = Invoke-ExternalCommand -FilePath $defenderPath -ArgumentList "-Scan -ScanType 1" -NoNewWindow
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
            if ($exitCode -eq 0) {
                Add-Result -Operation "Defender Quick Scan" -Status "Success" -Duration $duration
                Write-Host ("{0} Defender Quick Scan completed: no threats found!" -f $Script:GlyphCheck) -ForegroundColor Green
            }
            elseif ($exitCode -eq 2) {
                Add-Result -Operation "Defender Quick Scan" -Status "Warning" -Duration $duration -Details "Threats detected"
                Write-Host ("{0} Defender detected potential threats! Open Windows Security to review." -f $Script:GlyphWarn) -ForegroundColor Yellow
            }
            else {
                Add-Result -Operation "Defender Quick Scan" -Status "Warning" -Duration $duration -Details ("ExitCode={0}" -f $exitCode)
                Write-Host ("{0} Defender Quick Scan returned code {1} (another AV may be active)." -f $Script:GlyphWarn, $exitCode) -ForegroundColor Yellow
            }
        }
        elseif (Get-Command -Name "Start-MpScan" -ErrorAction SilentlyContinue) {
            Start-MpScan -ScanType QuickScan -ErrorAction Stop
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
            Add-Result -Operation "Defender Quick Scan" -Status "Success" -Duration $duration
            Write-Host ("{0} Defender Quick Scan completed!" -f $Script:GlyphCheck) -ForegroundColor Green
        }
        else {
            $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
            Add-Result -Operation "Defender Quick Scan" -Status "Skipped" -Duration $duration -Details "Defender unavailable"
            Write-Host ("{0} Microsoft Defender is not available on this system." -f $Script:GlyphWarn) -ForegroundColor Yellow
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Defender Quick Scan" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Antivirus scan failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("Antivirus scan failed: {0}" -f $_.Exception.Message)
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Show-RAMDiagnostics {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "RAM Usage & Memory Diagnostics" -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Checking RAM usage and diagnostics"

        $os          = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $freeMemGB   = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
        $totalMemGB  = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
        $usedMemGB   = [math]::Round([math]::Max(0, $totalMemGB - $freeMemGB), 2)
        $usedPercent = if ($os.TotalVisibleMemorySize -gt 0) { [math]::Round((1 - ($os.FreePhysicalMemory / $os.TotalVisibleMemorySize)) * 100, 1) } else { 0 }

        $memColor = if ($usedPercent -gt 85) { "Red" } elseif ($usedPercent -gt 70) { "Yellow" } else { "Green" }
        Write-Host ("  RAM Usage: {0}% ({1} GB used / {2} GB total, {3} GB free)" -f $usedPercent, $usedMemGB, $totalMemGB, $freeMemGB) -ForegroundColor $memColor

        $topProcs = Get-Process -ErrorAction SilentlyContinue | Sort-Object -Property WorkingSet64 -Descending | Select-Object -First 5
        if ($topProcs) {
            Write-Host "`n  Top 5 Memory Consumers:" -ForegroundColor Cyan
            foreach ($p in $topProcs) {
                $mb = [math]::Round($p.WorkingSet64 / 1MB, 1)
                Write-Host ("    {0} {1} - {2} MB" -f $Script:GlyphBullet, $p.ProcessName.PadRight(28), $mb) -ForegroundColor DarkGray
            }
        }

        if (-not $Silent) {
            Write-Host ""
            if (Confirm-Action "Launch Windows Memory Diagnostic (mdsched.exe) for hardware RAM check?") {
                Start-Process -FilePath "mdsched.exe"
                Write-Host "  Windows Memory Diagnostic launched." -ForegroundColor Cyan
            }
        }

        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "RAM Usage Report" -Status "Success" -Duration $duration -Details ("{0}% used" -f $usedPercent)
        Write-Host ("`n{0} RAM usage check completed!" -f $Script:GlyphCheck) -ForegroundColor Green
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "RAM Usage Report" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} RAM diagnostics failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("RAM diagnostics failed: {0}" -f $_.Exception.Message)
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Get-SystemTemperature {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Checking System Thermal Zones..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Checking System Temperature"
        $temps    = @(Get-CimInstance -Namespace "root/wmi" -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue)
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)

        if ($temps.Count -gt 0) {
            foreach ($zone in $temps) {
                $celsius = [math]::Round(($zone.CurrentTemperature - 2732) / 10, 1)
                $col = if ($celsius -gt 80) { "Red" } elseif ($celsius -gt 65) { "Yellow" } else { "Green" }
                Write-Host ("  Thermal Zone ({0}): {1}{2}C" -f $zone.InstanceName, $celsius, $Script:GlyphDeg) -ForegroundColor $col
            }
            Add-Result -Operation "Temperature Check" -Status "Success" -Duration $duration
            Write-Host ("{0} Temperature check completed!" -f $Script:GlyphCheck) -ForegroundColor Green
        }
        else {
            Write-Host "  ACPI thermal sensors are not exposed by this motherboard/VM." -ForegroundColor Yellow
            Add-Result -Operation "Temperature Check" -Status "Skipped" -Duration $duration -Details "Sensors unavailable"
        }
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Temperature Check" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Temperature check failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Get-DiskHealth {
    param([switch]$Silent)

    $startTime = Get-Date
    if (-not $Silent) { Show-Banner; Write-Host "Checking Physical Disk Health (S.M.A.R.T.)..." -ForegroundColor Yellow }

    try {
        Write-Log -Level Info -Message "Checking Disk Health"
        $disks   = @(Get-PhysicalDisk -ErrorAction Stop)
        $hasWarn = $false

        foreach ($disk in $disks) {
            $healthColor = switch ($disk.HealthStatus) {
                "Healthy" { "Green" }
                "Warning" { $hasWarn = $true; "Yellow" }
                default   { $hasWarn = $true; "Red" }
            }

            $sizeGB = [math]::Round($disk.Size / 1GB, 0)
            Write-Host ("  {0} {1}: {2} ({3}, {4} GB)" -f $Script:GlyphBullet, $disk.FriendlyName, $disk.HealthStatus, $disk.MediaType, $sizeGB) -ForegroundColor $healthColor

            try {
                $rel = $disk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
                if ($rel) {
                    $extras = @()
                    if ($null -ne $rel.Temperature -and $rel.Temperature -gt 0)           { $extras += ("Temp: {0}{1}C" -f $rel.Temperature, $Script:GlyphDeg) }
                    if ($null -ne $rel.Wear -and $rel.Wear -ge 0)                         { $extras += ("Wear: {0}%" -f $rel.Wear) }
                    if ($null -ne $rel.ReadErrorsTotal -and $rel.ReadErrorsTotal -gt 0)   { $extras += ("ReadErrors: {0}" -f $rel.ReadErrorsTotal); $hasWarn = $true }
                    if ($null -ne $rel.WriteErrorsTotal -and $rel.WriteErrorsTotal -gt 0) { $extras += ("WriteErrors: {0}" -f $rel.WriteErrorsTotal); $hasWarn = $true }
                    if ($extras.Count -gt 0) {
                        Write-Host ("      " + ($extras -join " | ")) -ForegroundColor DarkGray
                    }
                }
            }
            catch {
                $null = $_
            }
        }

        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        $status   = if ($hasWarn) { "Warning" } else { "Success" }
        Add-Result -Operation "Disk Health Check" -Status $status -Duration $duration
        Write-Host ("{0} Disk health check completed!" -f $Script:GlyphCheck) -ForegroundColor $(if ($hasWarn) { "Yellow" } else { "Green" })
    }
    catch {
        $duration = Format-ElapsedDuration -Elapsed ((Get-Date) - $startTime)
        Add-Result -Operation "Disk Health Check" -Status "Failed" -Duration $duration -Details $_.Exception.Message
        Write-Host ("{0} Disk health check failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    if (-not $Silent) { Wait-KeyPress }
}

function Invoke-AutomaticOptimization {
    Show-Banner
    Write-Host "Automatic System Optimization (Unattended Safe Sequence)" -ForegroundColor Yellow
    Write-Host "  1. Safe Temp Disk Cleanup (preserves Windows.old and Recycle Bin)" -ForegroundColor DarkGray
    Write-Host "  2. Online Volume Scan (read-only)" -ForegroundColor DarkGray
    Write-Host "  3. System File Repair (DISM RestoreHealth -> SFC -> ComponentCleanup)" -ForegroundColor DarkGray
    Write-Host "  4. Windows Update Check & Microsoft Defender Quick Scan" -ForegroundColor DarkGray
    Write-Host "  5. RAM Usage Report, Thermal & Physical Disk S.M.A.R.T. Health Check" -ForegroundColor DarkGray
    Write-Host ""

    if (-not (Confirm-Action "Begin Automatic System Optimization now?")) {
        return
    }

    Reset-Results
    $total = 8

    Show-Progress -Activity "System Optimization" -Status "Safe Disk Cleanup" -Step 1 -TotalSteps $total
    Invoke-DiskCleanup -Silent

    Show-Progress -Activity "System Optimization" -Status "Disk Health Scan" -Step 2 -TotalSteps $total
    Invoke-DiskRepair -Silent

    Show-Progress -Activity "System Optimization" -Status "System File Repair (DISM -> SFC)" -Step 3 -TotalSteps $total
    Invoke-SystemFileRepair -Silent

    Show-Progress -Activity "System Optimization" -Status "Windows Update Check" -Step 4 -TotalSteps $total
    Invoke-WindowsUpdateCheck -Silent

    Show-Progress -Activity "System Optimization" -Status "Defender Quick Scan" -Step 5 -TotalSteps $total
    Invoke-AntivirusScan -Silent

    Show-Progress -Activity "System Optimization" -Status "RAM Usage Report" -Step 6 -TotalSteps $total
    Show-RAMDiagnostics -Silent

    Show-Progress -Activity "System Optimization" -Status "Temperature Check" -Step 7 -TotalSteps $total
    Get-SystemTemperature -Silent

    Show-Progress -Activity "System Optimization" -Status "Physical Disk Health" -Step 8 -TotalSteps $total
    Get-DiskHealth -Silent

    Write-Progress -Activity "System Optimization" -Completed
    $Script:SystemInfo = Get-SystemInfoSummary
    Show-Summary
    Wait-KeyPress
}

function Show-ManualOptimizationMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "MANUAL SYSTEM OPTIMIZATION" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[1] Safe Disk Cleanup (cleanmgr temp only)" -InnerWidth $inner
        Write-BoxRow -Text "[2] Disk Health Scan & Repair" -InnerWidth $inner
        Write-BoxRow -Text "[3] System File Repair (DISM -> SFC)" -InnerWidth $inner
        Write-BoxRow -Text "[4] Windows Update Check" -InnerWidth $inner
        Write-BoxRow -Text "[5] Microsoft Defender Quick Scan" -InnerWidth $inner
        Write-BoxRow -Text "[6] RAM Usage & Memory Diagnostic (mdsched)" -InnerWidth $inner
        Write-BoxRow -Text "[7] System Temperature Check" -InnerWidth $inner
        Write-BoxRow -Text "[8] Physical Disk Health (S.M.A.R.T.)" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Return to Main Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        switch ($choice) {
            "1" { Invoke-DiskCleanup }
            "2" { Invoke-DiskRepair }
            "3" { Invoke-SystemFileRepair }
            "4" { Invoke-WindowsUpdateCheck }
            "5" { Invoke-AntivirusScan }
            "6" { Show-RAMDiagnostics }
            "7" { Get-SystemTemperature }
            "8" { Get-DiskHealth }
            "0" { return }
            default {
                Write-Host "Invalid selection. Please try again." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

function Get-WinSATStats {
    Show-Banner
    Write-Host "System Performance Scores (WinSAT)" -ForegroundColor Yellow
    Write-Host ""

    try {
        $winsat = Get-CimInstance -ClassName Win32_WinSAT -ErrorAction SilentlyContinue
        if ($winsat -and $winsat.WinSPRLevel -gt 0) {
            Write-Host ("  Processor Score:    {0}" -f $winsat.CPUScore) -ForegroundColor White
            Write-Host ("  Memory Score:       {0}" -f $winsat.MemoryScore) -ForegroundColor White
            Write-Host ("  Graphics Score:     {0}" -f $winsat.GraphicsScore) -ForegroundColor White
            Write-Host ("  D3D Score:          {0}" -f $winsat.D3DScore) -ForegroundColor White
            Write-Host ("  Disk Score:         {0}" -f $winsat.DiskScore) -ForegroundColor White
            Write-Host "  -----------------------------" -ForegroundColor DarkGray
            Write-Host ("  Overall Base Score: {0}" -f $winsat.WinSPRLevel) -ForegroundColor Cyan
        }
        else {
            Write-Host ("{0} Cached WinSAT scores are not available yet." -f $Script:GlyphWarn) -ForegroundColor Yellow
        }

        Write-Host ""
        if (Confirm-Action "Run fresh WinSAT benchmark now ('winsat formal' - takes 1-2 min)?") {
            $code = Invoke-ExternalCommand -FilePath "winsat.exe" -ArgumentList "formal" -NoNewWindow
            if ($code -eq 0) {
                Write-Host ("`n{0} WinSAT benchmark complete! Re-open this view to inspect updated scores." -f $Script:GlyphCheck) -ForegroundColor Green
            }
            else {
                Write-Host ("`n{0} WinSAT exited with code {1}." -f $Script:GlyphWarn, $code) -ForegroundColor Yellow
            }
        }
    }
    catch {
        Write-Host ("{0} Failed to retrieve WinSAT data: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-LicenseDiagnostics {
    Show-Banner
    Write-Host "Windows License Diagnostics (Read-Only)" -ForegroundColor Yellow
    Write-Host ""

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        Write-Host ("  OS Edition:   {0}" -f $os.Caption) -ForegroundColor White
        Write-Host ("  Build:        {0} ({1})" -f $os.BuildNumber, $os.OSArchitecture) -ForegroundColor White

        $licProducts = @(Get-CimInstance -ClassName SoftwareLicensingProduct -ErrorAction SilentlyContinue |
            Where-Object { $_.ApplicationID -eq "55c92734-d682-4d71-983e-d6ec3f16059f" -and $_.PartialProductKey })

        if ($licProducts.Count -gt 0) {
            foreach ($prod in $licProducts) {
                $statusText = switch ($prod.LicenseStatus) {
                    0 { "Unlicensed" }
                    1 { "Licensed" }
                    2 { "Out-of-Box Grace Period" }
                    3 { "Out-of-Tolerance Grace Period" }
                    4 { "Non-Genuine Grace Period" }
                    5 { "Notification Mode" }
                    6 { "Extended Grace Period" }
                    default { "Unknown ($($prod.LicenseStatus))" }
                }
                $col = if ($prod.LicenseStatus -eq 1) { "Green" } else { "Yellow" }
                Write-Host ("  Status:       {0}" -f $statusText) -ForegroundColor $col
                Write-Host ("  Channel:      {0}" -f $prod.Description) -ForegroundColor DarkGray
                Write-Host ("  Partial Key:  XXXXX-XXXXX-XXXXX-XXXXX-{0}" -f $prod.PartialProductKey) -ForegroundColor Cyan
            }
        }
        else {
            Write-Host ("  {0} No active Windows product key found." -f $Script:GlyphWarn) -ForegroundColor Yellow
        }

        $sls = Get-CimInstance -ClassName SoftwareLicensingService -ErrorAction SilentlyContinue
        if ($sls -and -not [string]::IsNullOrEmpty($sls.OA3xOriginalProductKey)) {
            $masked = "XXXXX-XXXXX-XXXXX-XXXXX-" + $sls.OA3xOriginalProductKey.Substring($sls.OA3xOriginalProductKey.Length - 5)
            Write-Host ("  OEM Firmware: Present ({0})" -f $masked) -ForegroundColor Green
        }
        else {
            Write-Host "  OEM Firmware: No embedded UEFI OA3 key detected" -ForegroundColor DarkGray
        }

        Write-Host ""
        if (Confirm-Action "Display detailed slmgr /dli and /xpr output?") {
            Write-Host ""
            $slmgr = Join-Path $env:SystemRoot "System32\slmgr.vbs"
            & cscript.exe //nologo $slmgr /dli
            & cscript.exe //nologo $slmgr /xpr
        }
    }
    catch {
        Write-Host ("{0} License diagnostics failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-HardwareOverview {
    Show-Banner
    Write-Host "Hardware & System Overview" -ForegroundColor Yellow
    Write-Host ""

    try {
        $os   = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
        $cpu  = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
        $gpus = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
        $cs   = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
        $plan = (powercfg /getactivescheme 2>$null) -join " "

        if ($os) {
            $uptime = (Get-Date) - $os.LastBootUpTime
            Write-Host ("  OS:           {0} (Build {1})" -f $os.Caption, $os.BuildNumber) -ForegroundColor White
            Write-Host ("  Uptime:       {0}d {1}h {2}m" -f $uptime.Days, $uptime.Hours, $uptime.Minutes) -ForegroundColor DarkGray
        }
        if ($cs) {
            $ramGB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1)
            Write-Host ("  Machine:      {0} {1} ({2} GB RAM)" -f $cs.Manufacturer, $cs.Model, $ramGB) -ForegroundColor White
        }
        if ($cpu) {
            Write-Host ("  CPU:          {0} ({1}C / {2}T)" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors) -ForegroundColor Cyan
        }
        foreach ($gpu in $gpus) {
            Write-Host ("  GPU:          {0} (Driver {1})" -f $gpu.Name, $gpu.DriverVersion) -ForegroundColor Cyan
        }
        if ($plan) {
            Write-Host ("  Power Plan:   {0}" -f $plan.Trim()) -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Host ("{0} Could not collect hardware overview: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-DiagnosticsMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "SYSTEM DIAGNOSTICS" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[1] Hardware & OS Overview" -InnerWidth $inner
        Write-BoxRow -Text "[2] PC Performance Scores (WinSAT)" -InnerWidth $inner
        Write-BoxRow -Text "[3] Windows License Diagnostics (Read-Only)" -InnerWidth $inner
        Write-BoxRow -Text "[4] Physical Disk Health (S.M.A.R.T.)" -InnerWidth $inner
        Write-BoxRow -Text "[5] System Temperature Check" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Return to Main Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        switch ($choice) {
            "1" { Show-HardwareOverview }
            "2" { Get-WinSATStats }
            "3" { Show-LicenseDiagnostics }
            "4" { Get-DiskHealth }
            "5" { Get-SystemTemperature }
            "0" { return }
            default {
                Write-Host "Invalid selection. Please try again." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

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

function Get-MicrosoftGenericKeys {
    # Official publicly documented Microsoft KMS Client Setup Keys (GVLK)
    # Require a valid digital license, Retail/MAK key, or authorized org KMS server to activate.
    return @(
        @{ Match = "Enterprise LTSC";       Edition = "Windows Enterprise LTSC";         Key = "M7XTQ-FN8P6-TTKYV-9D4CC-J462D" },
        @{ Match = "Enterprise N";          Edition = "Windows Enterprise N";            Key = "DPH2V-TTNVB-4X9Q3-TJR4H-KHJW4" },
        @{ Match = "Enterprise";            Edition = "Windows Enterprise";              Key = "NPPR9-FWDCX-D2C8J-H872K-2YT43" },
        @{ Match = "Education N";           Edition = "Windows Education N";             Key = "2WH4N-8QGBV-H22JP-CT43Q-MDWWJ" },
        @{ Match = "Education";             Edition = "Windows Education";               Key = "NW6C2-QMPVW-D7KKK-3GKT6-VCFB2" },
        @{ Match = "Pro for Workstations";  Edition = "Windows Pro for Workstations";    Key = "NRG8B-VKK3Q-CXVCJ-9G2XF-6Q84J" },
        @{ Match = "Pro N";                 Edition = "Windows Pro N";                   Key = "MH37W-N47XK-V7XM9-C7227-GCQG9" },
        @{ Match = "Pro";                   Edition = "Windows Pro";                     Key = "W269N-WFGWX-YVC9B-4J6C9-T83GX" },
        @{ Match = "Home Single Language";  Edition = "Windows Home Single Language";    Key = "7HNRX-D7KGG-3K4RQ-4WPJ4-YTDFH" },
        @{ Match = "Home N";                Edition = "Windows Home N";                  Key = "3KHY7-WNT83-DGQKR-F7HPR-844BM" },
        @{ Match = "Home";                  Edition = "Windows Home";                    Key = "TX9XD-98N7V-6WMQ6-BX7FG-H8Q99" }
    )
}

function Invoke-Slmgr {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $slmgr = Join-Path $env:SystemRoot "System32\slmgr.vbs"
    $out   = & cscript.exe //nologo $slmgr @Arguments 2>&1
    return [PSCustomObject]@{
        ExitCode = $LASTEXITCODE
        Output   = ($out -join "`n").Trim()
    }
}

function Install-UserProductKey {
    Show-Banner
    Write-Host "Activate Windows with Your Product Key" -ForegroundColor Yellow
    Write-Host "  Enter a valid 25-character Retail/OEM/MAK product key." -ForegroundColor DarkGray
    Write-Host ""

    $key = (Read-Host "Product key (XXXXX-XXXXX-XXXXX-XXXXX-XXXXX, or 0 to cancel)").Trim().ToUpperInvariant()
    if ($key -eq "0" -or [string]::IsNullOrEmpty($key)) { return }

    if ($key -notmatch "^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$") {
        Write-Host ("{0} Invalid product key format." -f $Script:GlyphCross) -ForegroundColor Red
        Wait-KeyPress
        return
    }

    try {
        Write-Host "  Installing product key..." -ForegroundColor DarkGray
        $r1 = Invoke-Slmgr -Arguments @("/ipk", $key)
        if ($r1.Output) { Write-Host ("  {0}" -f $r1.Output) -ForegroundColor Cyan }

        Write-Host "  Attempting online activation (/ato)..." -ForegroundColor DarkGray
        $r2 = Invoke-Slmgr -Arguments @("/ato")
        if ($r2.Output) { Write-Host ("  {0}" -f $r2.Output) -ForegroundColor $(if ($r2.ExitCode -eq 0) { "Green" } else { "Yellow" }) }
        Write-Log -Level Info -Message ("slmgr /ipk + /ato completed (exit={0}/{1})" -f $r1.ExitCode, $r2.ExitCode)
    }
    catch {
        Write-Host ("{0} Activation failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Install-GenericEditionKey {
    Show-Banner
    Write-Host "Install Official Microsoft Generic Edition Key (GVLK / Setup Key)" -ForegroundColor Yellow
    Write-Host "  Note: Generic keys set the edition / KMS client channel. They still require" -ForegroundColor DarkGray
    Write-Host "  a valid digital license or an authorized KMS/MAK server to activate." -ForegroundColor DarkGray
    Write-Host ""

    try {
        $os      = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $caption = [string]$os.Caption
        Write-Host ("  Detected Edition: {0}" -f $caption) -ForegroundColor Cyan

        $catalog = Get-MicrosoftGenericKeys
        $matched = $null
        foreach ($entry in $catalog) {
            if ($caption -match [regex]::Escape($entry.Match)) {
                $matched = $entry
                break
            }
        }

        if (-not $matched) {
            Write-Host ("{0} No automatic generic key match found for '{1}'." -f $Script:GlyphWarn, $caption) -ForegroundColor Yellow
            Wait-KeyPress
            return
        }

        Write-Host ("  Matched Key:      {0} ({1})" -f $matched.Key, $matched.Edition) -ForegroundColor White
        if (-not (Confirm-Action "Install this official generic key?")) { return }

        $res = Invoke-Slmgr -Arguments @("/ipk", $matched.Key)
        Write-Host ("  {0}" -f $res.Output) -ForegroundColor $(if ($res.ExitCode -eq 0) { "Green" } else { "Yellow" })
        Write-Log -Level Info -Message ("Installed generic key for {0} (exit={1})" -f $matched.Edition, $res.ExitCode)
    }
    catch {
        Write-Host ("{0} Failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Set-AuthorizedKmsServer {
    Show-Banner
    Write-Host "Configure Authorized / Corporate KMS Server" -ForegroundColor Yellow
    Write-Host "  Enter your organization's licensed KMS host (e.g., kms.corp.example.com or host:1688)." -ForegroundColor DarkGray
    Write-Host "  No unauthorized third-party KMS servers are bundled." -ForegroundColor DarkGray
    Write-Host ""

    $kmsHost = (Read-Host "KMS server hostname/IP (0 to cancel)").Trim()
    if ($kmsHost -eq "0" -or [string]::IsNullOrEmpty($kmsHost)) { return }

    if ($kmsHost -notmatch "^[A-Za-z0-9._-]+(:\d{1,5})?$") {
        Write-Host ("{0} Invalid hostname format." -f $Script:GlyphCross) -ForegroundColor Red
        Wait-KeyPress
        return
    }

    try {
        $r1 = Invoke-Slmgr -Arguments @("/skms", $kmsHost)
        Write-Host ("  {0}" -f $r1.Output) -ForegroundColor Cyan

        if (Confirm-Action "Run activation against this KMS server now (/ato)?") {
            $r2 = Invoke-Slmgr -Arguments @("/ato")
            Write-Host ("  {0}" -f $r2.Output) -ForegroundColor $(if ($r2.ExitCode -eq 0) { "Green" } else { "Yellow" })
        }
        Write-Log -Level Info -Message ("Configured custom KMS host: {0}" -f $kmsHost)
    }
    catch {
        Write-Host ("{0} KMS configuration failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Backup-AndRestoreLicenseTokens {
    Show-Banner
    Write-Host "Windows License Token Backup & Restore" -ForegroundColor Yellow
    Write-Host "  Backs up real activation files from System32\spp\store\2.0\ (+ slmgr /rilc)." -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "  [1] Backup current license tokens" -ForegroundColor White
    Write-Host "  [2] Restore license tokens from a previous backup" -ForegroundColor White
    Write-Host "  [0] Cancel" -ForegroundColor DarkGray
    Write-Host ""

    $opt      = (Read-Host "Enter selection").Trim()
    $storeDir = Join-Path $env:SystemRoot "System32\spp\store\2.0"

    if ($opt -eq "1") {
        try {
            if (-not (Test-Path -Path $storeDir)) {
                Write-Host ("{0} SPP store directory not found: {1}" -f $Script:GlyphCross, $storeDir) -ForegroundColor Red
                Wait-KeyPress
                return
            }

            $destDir = Join-Path $Script:BackupDir ("License_{0}" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
            New-Item -ItemType Directory -Path $destDir -Force | Out-Null

            $copied = 0
            foreach ($rel in @("tokens.dat", "data.dat", "cache\cache.dat")) {
                $src = Join-Path $storeDir $rel
                if (Test-Path -LiteralPath $src) {
                    $dst = Join-Path $destDir (Split-Path -Leaf $rel)
                    Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
                    $copied++
                }
            }

            $dlv = Invoke-Slmgr -Arguments @("/dlv")
            Set-Content -Path (Join-Path $destDir "slmgr_dlv.txt") -Value $dlv.Output -Encoding UTF8 -Force

            Write-Host ("{0} Backed up {1} license file(s) to:" -f $Script:GlyphCheck, $copied) -ForegroundColor Green
            Write-Host ("    {0}" -f $destDir) -ForegroundColor Cyan
            Write-Log -Level Success -Message ("Backed up {0} license token files to {1}" -f $copied, $destDir)
        }
        catch {
            Write-Host ("{0} Backup failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        }
        Wait-KeyPress
    }
    elseif ($opt -eq "2") {
        $backups = @(Get-ChildItem -Path $Script:BackupDir -Directory -Filter "License_*" -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
        if ($backups.Count -eq 0) {
            Write-Host ("{0} No license backups found in {1}" -f $Script:GlyphWarn, $Script:BackupDir) -ForegroundColor Yellow
            Wait-KeyPress
            return
        }

        for ($i = 0; $i -lt $backups.Count; $i++) {
            Write-Host ("  [{0}] {1}" -f ($i + 1), $backups[$i].Name) -ForegroundColor White
        }
        $sel = (Read-Host "`nSelect backup number to restore (0 to cancel)").Trim()
        if ($sel -match "^\d+$" -and [int]$sel -ge 1 -and [int]$sel -le $backups.Count) {
            $chosen = $backups[[int]$sel - 1]
            if (-not (Confirm-Action ("Restore license tokens from '{0}'?" -f $chosen.Name) -DefaultNo)) { return }

            try {
                Stop-Service -Name "sppsvc" -Force -ErrorAction SilentlyContinue
                foreach ($pair in @(
                    @{ File = "tokens.dat"; Rel = "tokens.dat" },
                    @{ File = "data.dat";   Rel = "data.dat" },
                    @{ File = "cache.dat";  Rel = "cache\cache.dat" }
                )) {
                    $src = Join-Path $chosen.FullName $pair.File
                    $dst = Join-Path $storeDir $pair.Rel
                    if (Test-Path -LiteralPath $src) {
                        Copy-Item -LiteralPath $src -Destination $dst -Force -ErrorAction Stop
                    }
                }
                Start-Service -Name "sppsvc" -ErrorAction SilentlyContinue
                $rilc = Invoke-Slmgr -Arguments @("/rilc")
                Write-Host ("{0} License tokens restored and re-installed! (slmgr /rilc exit={1})" -f $Script:GlyphCheck, $rilc.ExitCode) -ForegroundColor Green
                Write-Host "  Note: A reboot is recommended." -ForegroundColor Yellow
            }
            catch {
                Start-Service -Name "sppsvc" -ErrorAction SilentlyContinue
                Write-Host ("{0} Restore failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
            }
        }
        Wait-KeyPress
    }
}

function Reset-ActivationPeriod {
    Show-Banner
    Write-Host "Renew Windows Grace / Evaluation Period (slmgr /rearm)" -ForegroundColor Yellow
    Write-Host ""

    try {
        $sls = Get-CimInstance -ClassName SoftwareLicensingService -ErrorAction SilentlyContinue
        if ($sls) {
            Write-Host ("  Remaining Windows Rearms: {0}" -f $sls.RemainingWindowsReArmCount) -ForegroundColor Cyan
        }

        if (-not (Confirm-Action "Execute 'slmgr /rearm' (requires restart)?" -DefaultNo)) { return }
        $res = Invoke-Slmgr -Arguments @("/rearm")
        Write-Host ("  {0}" -f $res.Output) -ForegroundColor $(if ($res.ExitCode -eq 0) { "Green" } else { "Yellow" })
        Write-Host "  Note: Restart Windows to complete the rearm." -ForegroundColor Yellow
    }
    catch {
        Write-Host ("{0} Rearm failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Remove-ProductKey {
    Show-Banner
    Write-Host "Uninstall / Clear Windows Product Key" -ForegroundColor Yellow
    Write-Host ("  {0} This removes the active key from Windows and the registry." -f $Script:GlyphWarn) -ForegroundColor Yellow
    Write-Host ""

    if (-not (Confirm-Action "Uninstall and clear the current Windows product key?" -DefaultNo)) { return }

    try {
        $r1 = Invoke-Slmgr -Arguments @("/upk")
        Write-Host ("  /upk -> {0}" -f $r1.Output) -ForegroundColor Cyan
        $r2 = Invoke-Slmgr -Arguments @("/cpky")
        Write-Host ("  /cpky -> {0}" -f $r2.Output) -ForegroundColor Cyan
        Write-Host ("`n{0} Product key uninstalled and cleared." -f $Script:GlyphCheck) -ForegroundColor Green
    }
    catch {
        Write-Host ("{0} Removal failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Show-OfficeLicenseDiagnostics {
    Show-Banner
    Write-Host "Microsoft Office / 365 License Diagnostics (Read-Only)" -ForegroundColor Yellow
    Write-Host ""

    $candidates = @(
        (Join-Path $env:ProgramFiles "Microsoft Office\Office16\OSPP.VBS"),
        (Join-Path ${env:ProgramFiles(x86)} "Microsoft Office\Office16\OSPP.VBS"),
        (Join-Path $env:ProgramFiles "Microsoft Office\Office15\OSPP.VBS"),
        (Join-Path ${env:ProgramFiles(x86)} "Microsoft Office\Office15\OSPP.VBS")
    )

    $ospp = $null
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { $ospp = $c; break }
    }

    if (-not $ospp) {
        Write-Host ("{0} Local Office ospp.vbs was not found (Microsoft 365 Apps may use Click-to-Run/account licensing)." -f $Script:GlyphWarn) -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    try {
        Write-Host ("  Found: {0}`n" -f $ospp) -ForegroundColor DarkGray
        & cscript.exe //nologo $ospp /dstatus
    }
    catch {
        Write-Host ("{0} Office license query failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }
    Wait-KeyPress
}

function Show-LicenseMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "WINDOWS LICENSE & ACTIVATION MANAGER" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[1] Detailed License & Activation Status (OEM / Channel / Expiry)" -InnerWidth $inner
        Write-BoxRow -Text "[2] Activate Windows with Your Product Key (/ipk + /ato)" -InnerWidth $inner
        Write-BoxRow -Text "[3] Install Official Microsoft Generic Edition Key (GVLK)" -InnerWidth $inner
        Write-BoxRow -Text "[4] Configure Authorized / Corporate KMS Server (/skms + /ato)" -InnerWidth $inner
        Write-BoxRow -Text "[5] Backup & Restore License Tokens (tokens.dat + /rilc)" -InnerWidth $inner
        Write-BoxRow -Text "[6] Renew Grace / Evaluation Period (/rearm)" -InnerWidth $inner
        Write-BoxRow -Text "[7] Uninstall / Clear Product Key (/upk + /cpky)" -InnerWidth $inner
        Write-BoxRow -Text "[8] Microsoft Office License Status (Read-Only /dstatus)" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Return to Main Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        switch ($choice) {
            "1" { Show-LicenseDiagnostics }
            "2" { Install-UserProductKey }
            "3" { Install-GenericEditionKey }
            "4" { Set-AuthorizedKmsServer }
            "5" { Backup-AndRestoreLicenseTokens }
            "6" { Reset-ActivationPeriod }
            "7" { Remove-ProductKey }
            "8" { Show-OfficeLicenseDiagnostics }
            "0" { return }
            default {
                Write-Host "Invalid selection. Please try again." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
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

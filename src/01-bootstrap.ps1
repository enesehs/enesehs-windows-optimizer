# ==============================================================================
# 01-bootstrap.ps1 - Runtime Config, PS 5.1/UAC Guards, Logging & SysInfo
# ==============================================================================

$ErrorActionPreference = "Stop"

$Script:Version                 = "1.2"
# Pinned to immutable release tag (never mutable 'main' branch)
$Script:FallbackScriptUrl       = "https://raw.githubusercontent.com/enesehs/enesehs-windows-optimizer/v1.2/releases/Enesehs-Windows-Optimizer-v1.2.ps1"
$Script:AppRoot                 = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA "EnesehsWindowsOptimizer" } else { Join-Path ([System.IO.Path]::GetTempPath()) "EnesehsWindowsOptimizer" }
$Script:LogDir                  = Join-Path $Script:AppRoot "Logs"
$Script:BackupDir               = Join-Path $Script:AppRoot "Backups"
$Script:BaselinePath            = Join-Path $Script:BackupDir "baseline.json"
$Script:SessionStamp            = Get-Date -Format "yyyyMMdd_HHmmss"
$Script:LogPath                 = Join-Path $Script:LogDir ("Enesehs-Windows-Optimizer_{0}.log" -f $Script:SessionStamp)
$Script:EventLogPath            = Join-Path $Script:LogDir ("Enesehs-Windows-Optimizer_{0}.events.log" -f $Script:SessionStamp)
$Script:SuccessCount            = 0
$Script:ErrorCount              = 0
$Script:WarningCount            = 0
$Script:Results                 = @()
$Script:SystemInfo              = $null
$Script:SkipSplash              = $false
$Script:TranscriptStarted       = $false
$Script:IsCrossAccountElevation = $false
$Script:InteractiveUserSid      = $null
$Script:CurrentUserSid          = $null
$Script:RestorePointPrompted    = $false

function Test-IsAdministrator {
    try {
        $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
        $principal = New-Object Security.Principal.WindowsPrincipal($identity)
        return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    catch {
        return $false
    }
}

function Get-CurrentProcessUserSid {
    try {
        return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    }
    catch {
        return $null
    }
}

function Get-InteractiveExplorerOwnerSid {
    try {
        $exp = Get-CimInstance -ClassName Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Select-Object -First 1
        if ($exp) {
            $owner = Invoke-CimMethod -InputObject $exp -MethodName GetOwnerSid -ErrorAction Stop
            if ($owner -and $owner.ReturnValue -eq 0 -and -not [string]::IsNullOrWhiteSpace($owner.Sid)) {
                return [string]$owner.Sid
            }
        }
    }
    catch {
        $null = $_
    }
    return $null
}

function Test-CrossAccountElevation {
    $curSid = Get-CurrentProcessUserSid
    $expSid = Get-InteractiveExplorerOwnerSid
    $Script:CurrentUserSid     = $curSid
    $Script:InteractiveUserSid = $expSid

    if ([string]::IsNullOrEmpty($curSid) -or [string]::IsNullOrEmpty($expSid)) {
        return $false
    }
    return (-not $curSid.Equals($expSid, [System.StringComparison]::OrdinalIgnoreCase))
}

function Confirm-WindowsPowerShell51 {
    param(
        [string]$FallbackUrl = $Script:FallbackScriptUrl
    )

    if ($PSVersionTable.PSVersion.Major -lt 6) {
        return $true
    }

    Write-Host "PowerShell 7+ detected. Windows PowerShell 5.1 is required for full Checkpoint-Computer/Appx/WMI compatibility." -ForegroundColor Yellow
    $ps51 = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

    if (-not (Test-Path -Path $ps51)) {
        Write-Host "Windows PowerShell 5.1 (powershell.exe) was not found. Exiting safely." -ForegroundColor Red
        exit 1
    }

    Write-Host "Relaunching in Windows PowerShell 5.1..." -ForegroundColor Cyan
    $verbArgs = if (Test-IsAdministrator) { @{} } else { @{ Verb = "RunAs" } }

    if ([string]::IsNullOrEmpty($PSCommandPath)) {
        $cmd = "irm '{0}' | iex" -f $FallbackUrl
        Start-Process -FilePath $ps51 -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $cmd) @verbArgs
    }
    else {
        Start-Process -FilePath $ps51 -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"{0}"' -f $PSCommandPath)) @verbArgs
    }
    exit 0
}

function Confirm-Administrator {
    param(
        [string]$FallbackUrl = $Script:FallbackScriptUrl
    )

    if (Test-IsAdministrator) {
        return $true
    }

    Write-Host "Administrator privileges are required. Relaunching elevated..." -ForegroundColor Yellow
    $ps51 = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    $exe  = if (Test-Path -Path $ps51) { $ps51 } else { "powershell.exe" }

    if ([string]::IsNullOrEmpty($PSCommandPath)) {
        $cmd = "irm '{0}' | iex" -f $FallbackUrl
        Start-Process -FilePath $exe -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", $cmd) -Verb RunAs
    }
    else {
        Start-Process -FilePath $exe -ArgumentList @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", ('"{0}"' -f $PSCommandPath)) -Verb RunAs
    }

    exit 0
}

function Initialize-OptimizerEnvironment {
    foreach ($dir in @($Script:LogDir, $Script:BackupDir)) {
        if (-not (Test-Path -Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }
    }

    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $OutputEncoding = [System.Text.Encoding]::UTF8
    }
    catch {
        $null = $_
    }

    try {
        $Host.UI.RawUI.WindowTitle = "Enesehs's Windows Optimizer v$Script:Version"
    }
    catch {
        $null = $_
    }

    try {
        Start-Transcript -Path $Script:LogPath -Force | Out-Null
        $Script:TranscriptStarted = $true
    }
    catch {
        $Script:TranscriptStarted = $false
    }

    $Script:IsCrossAccountElevation = Test-CrossAccountElevation
    $Script:SystemInfo = Get-SystemInfoSummary

    Write-Log -Level Info -Message ("Initialized Enesehs's Windows Optimizer v{0} (PS {1}, Build {2}, CrossAccountUAC={3})" -f `
        $Script:Version, $Script:SystemInfo.PSVersion, $Script:SystemInfo.BuildNumber, $Script:IsCrossAccountElevation)
}

function Stop-OptimizerTranscriptSafely {
    if ($Script:TranscriptStarted) {
        try {
            Stop-Transcript -ErrorAction SilentlyContinue | Out-Null
        }
        catch {
            $null = $_
        }
        $Script:TranscriptStarted = $false
    }
}

function Get-SystemInfoSummary {
    $caption        = "Windows"
    $displayVersion = ""
    $buildNumber    = 0
    $totalRamGB     = 0.0
    $usedRamGB      = 0.0
    $freeDiskGB     = 0.0
    $sysDrive       = if ($env:SystemDrive) { $env:SystemDrive } else { "C:" }

    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $caption     = ($os.Caption -replace "^Microsoft\s+", "").Trim()
        $buildNumber = [int]$os.BuildNumber
        $totalRamGB  = [math]::Round(($os.TotalVisibleMemorySize / 1MB), 1)
        $freeRamGB   = [math]::Round(($os.FreePhysicalMemory / 1MB), 1)
        $usedRamGB   = [math]::Round([math]::Max(0, $totalRamGB - $freeRamGB), 1)
    }
    catch {
        try {
            $buildNumber = [System.Environment]::OSVersion.Version.Build
        }
        catch {
            $buildNumber = 0
        }
    }

    try {
        $cv = Get-ItemProperty -Path "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion" -ErrorAction SilentlyContinue
        if ($cv -and $cv.DisplayVersion) {
            $displayVersion = [string]$cv.DisplayVersion
        }
        elseif ($cv -and $cv.ReleaseId) {
            $displayVersion = [string]$cv.ReleaseId
        }
    }
    catch {
        $null = $_
    }

    try {
        $disk = Get-CimInstance -ClassName Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $sysDrive) -ErrorAction SilentlyContinue
        if ($disk) {
            $freeDiskGB = [math]::Round(($disk.FreeSpace / 1GB), 1)
        }
    }
    catch {
        $null = $_
    }

    $shortOs = if ($buildNumber -ge 22000) { "Win11" } elseif ($buildNumber -gt 0) { "Win10" } else { "Windows" }
    $osLabel = if ($displayVersion) { "{0} {1} ({2})" -f $shortOs, $displayVersion, $buildNumber } elseif ($buildNumber -gt 0) { "{0} ({1})" -f $shortOs, $buildNumber } else { $shortOs }

    return [PSCustomObject]@{
        Caption        = $caption
        ShortLabel     = $osLabel
        DisplayVersion = $displayVersion
        BuildNumber    = $buildNumber
        IsWin11        = ($buildNumber -ge 22000)
        UsedRamGB      = $usedRamGB
        TotalRamGB     = $totalRamGB
        FreeDiskGB     = $freeDiskGB
        SystemDrive    = $sysDrive
        PSVersion      = $PSVersionTable.PSVersion.ToString()
        IsAdmin        = (Test-IsAdministrator)
    }
}

function Format-ElapsedDuration {
    param(
        [Parameter(Mandatory = $true)]
        [TimeSpan]$Elapsed
    )

    if ($Elapsed.TotalHours -ge 1) {
        return ("{0:00}:{1:00}:{2:00}" -f [int][math]::Floor($Elapsed.TotalHours), $Elapsed.Minutes, $Elapsed.Seconds)
    }
    return ("{0:00}:{1:00}" -f $Elapsed.Minutes, $Elapsed.Seconds)
}

function Write-Log {
    param(
        [ValidateSet("Info", "Warning", "Error", "Success")]
        [string]$Level = "Info",
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [switch]$PassThruConsole
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line      = "{0} [{1}] {2}" -f $timestamp, $Level, $Message

    try {
        if (-not (Test-Path -Path $Script:LogDir)) {
            New-Item -ItemType Directory -Path $Script:LogDir -Force | Out-Null
        }
        Add-Content -Path $Script:EventLogPath -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    }
    catch {
        $null = $_
    }

    if ($PassThruConsole) {
        $color = switch ($Level) {
            "Success" { "Green" }
            "Warning" { "Yellow" }
            "Error"   { "Red" }
            default   { "DarkGray" }
        }
        Write-Host $line -ForegroundColor $color
    }
}

function Reset-Results {
    $Script:Results      = @()
    $Script:SuccessCount = 0
    $Script:ErrorCount   = 0
    $Script:WarningCount = 0
}

function Add-Result {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Operation,
        [ValidateSet("Success", "Warning", "Failed", "Skipped")]
        [string]$Status = "Success",
        [string]$Duration = "N/A",
        [string]$Details = ""
    )

    $Script:Results += [PSCustomObject]@{
        Operation = $Operation
        Status    = $Status
        Duration  = $Duration
        Details   = $Details
    }

    switch ($Status) {
        "Success" { $Script:SuccessCount++ }
        "Warning" { $Script:WarningCount++ }
        "Failed"  { $Script:ErrorCount++ }
        default   { }
    }
}

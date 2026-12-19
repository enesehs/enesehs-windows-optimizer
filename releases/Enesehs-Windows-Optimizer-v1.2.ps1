# ==============================================================================
# Enesehs's Windows Optimizer v1.2
# Auto-generated single-file distribution from src/*.ps1
# Repository: https://github.com/enesehs/enesehs-windows-optimizer
# License:    MIT License
# DO NOT EDIT DIRECTLY - edit src/*.ps1 and run scripts/build.ps1 or scripts/build.py
# ==============================================================================

#region 01-bootstrap.ps1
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
#endregion 01-bootstrap.ps1

#region 02-ui.ps1
# ==============================================================================
# 02-ui.ps1 - Adaptive Console, Retro ASCII Banner, Box Menus & Selection Input
# ==============================================================================

$Script:GlyphCheck  = [string][char]0x2713
$Script:GlyphCross  = [string][char]0x2717
$Script:GlyphWarn   = [string][char]0x26A0
$Script:GlyphBullet = [string][char]0x2022
$Script:GlyphDeg    = [string][char]0x00B0

$Script:BoxTL = [string][char]0x2554
$Script:BoxTR = [string][char]0x2557
$Script:BoxBL = [string][char]0x255A
$Script:BoxBR = [string][char]0x255D
$Script:BoxH  = [string][char]0x2550
$Script:BoxV  = [string][char]0x2551
$Script:BoxML = [string][char]0x2560
$Script:BoxMR = [string][char]0x2563

function Expand-RetroArt {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Template
    )

    $s = $Template
    $s = $s.Replace("1", ([string][char]0x2591))
    $s = $s.Replace("2", ([string][char]0x2592))
    $s = $s.Replace("3", ([string][char]0x2593))
    $s = $s.Replace("4", ([string][char]0x2588))
    $s = $s.Replace("^", ([string][char]0x2580))
    $s = $s.Replace("_", ([string][char]0x2584))
    return $s
}

function Initialize-ConsoleWindow {
    # Skip Win32 resizing inside Windows Terminal (ConPTY) or non-interactive hosts
    if (-not [string]::IsNullOrEmpty($env:WT_SESSION)) {
        return
    }
    if ($Host.Name -ne "ConsoleHost") {
        return
    }

    try {
        if (-not ("EnesehsWin32.ConsoleNative" -as [type])) {
            $signature = @"
[DllImport("user32.dll")]
public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
[DllImport("user32.dll")]
public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")]
public static extern int GetSystemMetrics(int nIndex);
"@
            Add-Type -MemberDefinition $signature -Name "ConsoleNative" -Namespace "EnesehsWin32" -ErrorAction Stop | Out-Null
        }

        $hwnd = [EnesehsWin32.ConsoleNative]::GetConsoleWindow()
        if ($hwnd -ne [IntPtr]::Zero) {
            $screenW = [EnesehsWin32.ConsoleNative]::GetSystemMetrics(0)
            $screenH = [EnesehsWin32.ConsoleNative]::GetSystemMetrics(1)
            if ($screenW -gt 640 -and $screenH -gt 480) {
                $targetW = [math]::Min(1200, [math]::Floor($screenW * 0.85))
                $targetH = [math]::Min(820, [math]::Floor($screenH * 0.85))
                $posX    = [math]::Max(0, [math]::Floor(($screenW - $targetW) / 2))
                $posY    = [math]::Max(0, [math]::Floor(($screenH - $targetH) / 2))

                # HWND_TOP (0) instead of HWND_TOPMOST (-1) so window never pins above UAC/other apps
                [void][EnesehsWin32.ConsoleNative]::SetWindowPos($hwnd, [IntPtr]::Zero, $posX, $posY, $targetW, $targetH, 0x0040)
            }
        }

        $maxW   = $Host.UI.RawUI.MaxWindowSize.Width
        $maxH   = $Host.UI.RawUI.MaxWindowSize.Height
        $wantW  = [math]::Min(120, $maxW)
        $wantH  = [math]::Min(40, $maxH)

        if ($wantW -ge 80 -and $wantH -ge 24) {
            $buf        = $Host.UI.RawUI.BufferSize
            $buf.Width  = [math]::Max($buf.Width, $wantW)
            $buf.Height = [math]::Max($buf.Height, 3000)
            $Host.UI.RawUI.BufferSize = $buf

            $win        = $Host.UI.RawUI.WindowSize
            $win.Width  = $wantW
            $win.Height = $wantH
            $Host.UI.RawUI.WindowSize = $win

            $buf.Width = $wantW
            $Host.UI.RawUI.BufferSize = $buf
        }

        $Host.UI.RawUI.BackgroundColor = "Black"
        $Host.UI.RawUI.ForegroundColor = "White"
        Clear-Host
    }
    catch {
        Write-Log -Level Warning -Message ("Adaptive console resize skipped: {0}" -f $_.Exception.Message)
    }
}

function Get-ConsoleWidth {
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        if ($w -ge 60) { return $w }
    }
    catch {
        $null = $_
    }
    return 100
}

function Get-MenuInnerWidth {
    $cw = Get-ConsoleWidth
    $target = [math]::Min(94, [math]::Max(68, $cw - 6))
    return $target
}

function Write-Centered {
    param(
        [string]$Text = "",
        [ConsoleColor]$ForegroundColor = "White"
    )

    $width = Get-ConsoleWidth
    $pad   = [math]::Max(0, [math]::Floor(($width - $Text.Length) / 2))
    Write-Host ((" " * $pad) + $Text) -ForegroundColor $ForegroundColor
}

function Write-BoxTop {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxTL + ($Script:BoxH * $InnerWidth) + $Script:BoxTR) -ForegroundColor $Color
}

function Write-BoxDivider {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxML + ($Script:BoxH * $InnerWidth) + $Script:BoxMR) -ForegroundColor $Color
}

function Write-BoxBottom {
    param([int]$InnerWidth = (Get-MenuInnerWidth), [ConsoleColor]$Color = "White")
    Write-Centered ($Script:BoxBL + ($Script:BoxH * $InnerWidth) + $Script:BoxBR) -ForegroundColor $Color
}

function Write-BoxTitle {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [int]$InnerWidth = (Get-MenuInnerWidth),
        [ConsoleColor]$BorderColor = "White",
        [ConsoleColor]$TitleColor = "Cyan"
    )

    $trimmed  = if ($Title.Length -gt ($InnerWidth - 2)) { $Title.Substring(0, $InnerWidth - 2) } else { $Title }
    $leftPad  = [math]::Floor(($InnerWidth - $trimmed.Length) / 2)
    $rightPad = $InnerWidth - $trimmed.Length - $leftPad
    $outerPad = [math]::Max(0, [math]::Floor(((Get-ConsoleWidth) - ($InnerWidth + 2)) / 2))

    Write-Host (" " * $outerPad) -NoNewline
    Write-Host $Script:BoxV -NoNewline -ForegroundColor $BorderColor
    Write-Host ((" " * $leftPad) + $trimmed + (" " * $rightPad)) -NoNewline -ForegroundColor $TitleColor
    Write-Host $Script:BoxV -ForegroundColor $BorderColor
}

function Write-BoxRow {
    param(
        [string]$Text = "",
        [string]$Badge = "",
        [ConsoleColor]$BadgeColor = "DarkGray",
        [ConsoleColor]$TextColor = "White",
        [ConsoleColor]$BorderColor = "White",
        [int]$InnerWidth = (Get-MenuInnerWidth)
    )

    $outerPad = [math]::Max(0, [math]::Floor(((Get-ConsoleWidth) - ($InnerWidth + 2)) / 2))
    $prefix   = "  "
    $suffix   = if ($Badge) { " " + $Badge + "  " } else { "  " }
    $avail    = [math]::Max(1, $InnerWidth - $prefix.Length - $suffix.Length)
    $shown    = if ($Text.Length -gt $avail) { $Text.Substring(0, [math]::Max(1, $avail - 3)) + "..." } else { $Text }
    $gap      = [math]::Max(0, $avail - $shown.Length)

    Write-Host (" " * $outerPad) -NoNewline
    Write-Host $Script:BoxV -NoNewline -ForegroundColor $BorderColor
    Write-Host ($prefix + $shown + (" " * $gap)) -NoNewline -ForegroundColor $TextColor
    if ($Badge) {
        Write-Host (" " + $Badge) -NoNewline -ForegroundColor $BadgeColor
        Write-Host "  " -NoNewline
    }
    else {
        Write-Host "  " -NoNewline
    }
    Write-Host $Script:BoxV -ForegroundColor $BorderColor
}

function Format-StateBadge {
    param([string]$State)

    switch ($State) {
        "Applied"     { return @{ Text = "[ON]";      Color = "Green" } }
        "NotApplied"  { return @{ Text = "[OFF]";     Color = "DarkGray" } }
        "Partial"     { return @{ Text = "[PARTIAL]"; Color = "Yellow" } }
        "Unsupported" { return @{ Text = "[N/A]";     Color = "DarkYellow" } }
        default       { return @{ Text = "[?]";       Color = "DarkGray" } }
    }
}

function Get-SkullFrames {
    return @(
        @'
                                              
                =+++*++++++==-                
             ++***######***+++=-:             
           +**######%#%####***++=-:           
          +*###%%%%%%%%%%%###**+==-:          
         +**##%%%%@@@@@@@%%###*++==-:         
        =+**##%%%@@@@@@@@@%%##*++=--:.        
        =+**##%%%@@@@@@@@@%%##*++=--:.        
        -=+*##%%%@@@@@@@@@%%##**+=-:..        
         -=#%%@+.  %@@@@@@*  .*#*+=..         
         :=+*+       -==.       =-:..         
         =*#%%       +--:       %#+=.         
         *#%@@@*    %    #    %@@%*=-         
         :==++=+*@%%%    #*#@#++==:..         
            ...=*#%%@@=+@%#*+=:...            
                ++**+-%%.=*=-:                
                -==*+***+==:..                
                 =++++++==-:.                 
                   ........                   
                                              
'@,
        @'
                                              
                =++++++++++==-                
             =+***######****++==-             
           =+*#############***++=-:           
          +**###%%%%%%%%%%###**++=-:.         
         +**##%%%%@@@@@@@%%%##**+==-:.        
        -+**##%%%@@@@@@@@@%%##**+==-:.        
        -+**##%%%@@@@@@@@@%%##*++==-:.        
        -+*##%%%%@@@@@@@@%%%##*+==-:..        
        -*#%*  .*@@@@@%.  :@%#*+-..:..        
         ==       ==-        ==-:....         
        *#%       =--        %#*+=..          
       +#%@@%    %    %   +%@@@#*=:           
        -====#@%#%   %%#@@++++==:..           
           .:+*#%%#+#@@%#**-...               
              +++*+.-:-#*+-.                  
               -=*+***+==-:.                  
               -=++++++==-..                  
                  .......                     
                                              
'@,
        @'
                                              
                 =+++*+++++==-                
             =+***######****++==-:            
           =+*######%%#####***++==-:          
          +**###%%%%%%%%%%###**++==-:         
         =**##%%%%@@@@@@@%%%##**++=-:.        
         +**##%%%@@@@@@@@@%%##**++=--:.       
        -+**##%%%@@@@@@@@@%%##*++==-::.       
        =**##%%%%@@@@@@@@%%##**+==--:..       
       +*#. *%%%%@+.  :@@%%#+=--=--:..        
        =     :=+:       +**==---::..         
       *%       --       %%#**=:....          
      +#%@#   ##   %   #%@@@#*=-..            
       -=++##*#   #%%@*==+++=-:.              
          .=+#%%#@@@@%%#=...                  
            ==+#*:**##*=-.                    
             -==%%+**+==-.                    
              -=++++++==:.                    
                ........                      
                                              
'@,
        @'
                                              
                 =++***+++++==-               
              +***######*****++==-            
            +*#####%%%######***++=-:          
          +**##%%%%%%%%%%%####**++=--.        
         =**##%%%%@@@@@@@%%%##**++==-:.       
         +**##%%%@@@@@@@@@%%%##*++==-:.       
        -+**##%%%@@@@@@@@@%%##**++=--:.       
        +**##%%%%@@@@@@@@%%##**++==-::.       
       +. ####%.. *@@@%%#*+=+++==--::..       
       =   .-=-=    .**##*+====--::...        
       #     ::+     %%%##*+-::::...          
      +#@    #  ## *%@@@@%*+-......           
      :-=+#+   %%%#-==+++--:...               
          =*#*%@@@@@*-...                     
          :=+=*#%%%#*+-..                     
            -++=**++++=:.                     
             -=++++++=-:.                     
               .......                        
                                              
'@,
        @'
                                              
                 =+++**+++++==-               
              +***######*****++==-            
            +*####%%%%%#####***++==-.         
          +**###%%%%%%%%%%%###**++==-:        
         =**##%%%%@@@@@@@@%%%##**++=-:.       
         +**##%%%@@@@@@@@@@%%##**++=--:       
        -+**##%%%@@@@@@@@@@%%##**+==-:..      
        +**###%%%@@@@@@@@%%%##**+==--:..      
       -+**#..:#%@@@%%######**++==--:..       
       : .-++    =#%%##****++===--::..        
       *    :    #%%%##*+===----:....         
      =#%     #-#%@@@@%*+-...:.....           
       -=+*  #%+-==+===-......                
         =*##%@@%#-.....                      
         :=#**#%%#*+=-.                       
           =++++****+=:                       
            -=++***+=-.                       
              .......                         
                                              
'@,
        @'
                                              
                 =+++***++++==-               
              +***#######****+++=-:           
            +**####%%%%%#####**+++=-:         
          +**###%%%%%%%%%%%###***++=-:        
         =**##%%%%@@@@@@@@%%%##**++==-:       
         +**##%%%@@@@@@@@@@%%%##*++==-:.      
        -+**##%%%@@@@@@@@@@%%##**++==-:.      
        =+*##%%%@@@@@@@@@%%%##**++==-:..      
       =++.-#%%@@@@%%%%%####**++==--:..       
        :=*  =**#@@%%%%****+++==--::..        
        =  - *#%%%###***++===---::...         
        #   =*%@@@@%#*-..:-::::....           
        -= #*-=++++=:........                 
         +##%#*-.......                       
         =+*##%##*+=-.                        
          -==+*##%#*=-                        
           :-=+****+-:                        
              ......                          
                                              
'@,
        @'
                                              
                 =++****++++==-               
              +***########***+++=-:           
            +**####%%%%%#####***++=-:         
          +**###%%%%%%%%%%%%###**++=-:        
         =**##%%%%@@@@@@@@@%%%##**+==-:       
         +**##%%%@@@@@@@@@@@%%##**+==-:.      
        -+**##%%%%@@@@@@@@@@%%##*++==-:.      
        =**##%%%@%%%@@@@@%%%%##*++==-:..      
       -.*##%@@@%%##%%%%%####**++==-:..       
        -*-+*%@@@@%%#******+++===-::...       
          :*#%%%%##%%*+++====---::...         
          *#%@@@@%*=::------:::....           
          :==+++-..::.......                  
         *##+.....--:..                       
         =**####**+=:.                        
          -=+*#%@%#*=.                        
           :=++***+=:.                        
              ......                          
                                              
'@,
        @'
                                              
                 =++***++++++=-               
              +***########***+++=-:           
            +*#####%%%%%%####***++=-:         
          +**###%%%%%%%%%%%%###**++=-:        
         =**##%%%%@@@@@@@@@%%%##**+==-:       
         +**##%%%@@@@@@@@@@@%%##**+==-:.      
        -+**###%%%@@@@@@@@@@%%##*++=--:.      
        +*#######%%%@@@@@@%%%##*++==-:..      
       -*#%%@%#*####%%%%%####**++==-:..       
        .+*#@@@%***********+++===-::..        
        =*#%%%%@@@#+++++++====--::...         
        *#%@@@@*+=----------::.....           
        :==++-..--:::.:......                 
         +=....-+++=-..                       
         =+*#####*+=-.                        
          :=+#%@@%#*=:                        
           :=+****+=:.                        
              ......                          
                                              
'@,
        @'
                                              
                 =++***+*+++==-               
              +***#######*****++=-            
            +**#####%%%%%####***++=-.         
          +**###%%%%%%%%%%%%###**++=-:        
         =**###%%%%@@@@@@@@%%%##**+==-.       
         +**###%%%@@@@@@@@@@%%##**+==-:       
        -+***##%%%@@@@@@@@@@%%##*++=--:.      
        +*****###%%%%@@@@@%%%##*++=--:..      
       +#%#*****#####%%%%####**++=--:..       
       -+#%%#*++***********+++===-::..        
       +##%%@@@#+=+++++++=====--::...         
      =*#%@@@%===---------::.......           
       -=+=:.:---::..:........                
         =...:=****+=:..                      
         :=**#%%%#*+=:.                       
           =+#%@@@%#+-:                       
            -+****++=:.                       
              .......                         
                                              
'@,
        @'
                                              
                 =++++**++++==-               
              +****######****++==-            
            +**####%%%%%#####**++==:          
          +**###%%%%%%%%%%%%##***+=--.        
         =+*###%%%%@@@@@@@@%%##**++=-:.       
         +**###%%%@@@@@@@@@@%%##*++=-:.       
        -++**##%%%@@@@@@@@@@%%##*+==-:.       
        +++***###%%%%@@@@@%%%##*++=-::.       
       *#+=++****####%%%%###**++==-:...       
       =*#*+=++++**********+++==--:...        
       *##%%%+====+++++++====--::...          
      +#%@@#*+=---------::.........           
      :==-:-==--:..............               
          ..-=*##%#*=:...                     
          :=+*#%%%%#+=-:.                     
            =*#@@@@%*+=-.                     
             =+**##++=-:.                     
               .......                        
                                              
'@,
        @'
                                              
                 +++++**++++=-                
             =+***#######****++=-:            
           =+**####%%%%#####***++=-:          
          +**###%%%%%%%%%%%###**++=-:         
         =+*###%%%%@@@@@@@%%%##**+==-.        
         +**###%%%@@@@@@@@@%%##**+==-:.       
        -++**##%%%@@@@@@@@@%%##*++=--:.       
        -=+***###%%%%@@@@%%%##*++==-:..       
       +=-=++****####%%%####**++=--:..        
        ++--=++++*********+++===-::..         
       *###+--====++++++=====--::...          
      +*#%#+=-::------::..........            
       ----===-:................              
          ..-=*#%%%#=-:.....                  
            =+*#%@@@#**+-.                    
             =*#@@@@%#**=:                    
              =+**##**+=:.                    
                ........                      
                                              
'@,
        @'
                                              
                -+++++*++++==-                
             =+***######****++==-             
           =***####%%%%#####**++==:           
          +**###%%%%%%%%%%###**++=--.         
         +**###%%%@@@@@@@@%%##**+==-:.        
        -+**##%%%@@@@@@@@@@%%#**++=-:.        
        =++**##%%%@@@@@@@@@%%#**+==-:.        
        -=+***###%%%@@@@@%%##**+==-::.        
        --=++***#####%%####**++==-::..        
         --==++++*********+++==--:...         
        +*+:--====+++++=====--::....          
       +*#*=-.:-----::.............           
        ---=--:.................::.           
           .:-+*#%##===-::-:...               
              =*#%%@@%%#*+-.                  
               +#%@@@@%%#+=.                  
               -+**####*+-:.                  
                  .......                     
                                              
'@,
        @'
                                              
                =+++++*++++==-                
             +****#####*****++==-             
           +**#####%%%#####***++=-:           
          +*###%%%%%%%%%%%###**++=-:          
         +**##%%%%@@@@@@@%%%#**++==-.         
        =+**##%%%@@@@@@@@@%%##*++==-:.        
        =+**###%%@@@@@@@@@%%##*++=--:.        
        -=+**###%%%%@@@@%%%##*++=--:..        
         ==++***####%%%####*++==--:..         
         :-==+++*********+++==--::...         
         ==:--===++++++====---::.....         
         **=.::-::::...............-:         
         :-=--:..................:-:.         
             .-=+***=====-===-...             
                +*#%@@@@%#*+-.                
                -*#%@@@@@%*+-.                
                 =+*#%%%#*=-.                 
                   ........                   
                                              
'@,
        @'
                                              
                +++++*++++==-:                
             +***######****+++=-:             
           +**####%%%######**++==-:           
         =**###%%%%%%%%%%###**++==-:          
        =+*###%%%@@@@@@@%%%##**++=--.         
        =**##%%%@@@@@@@@@%%%#**++=-::.        
        =+**##%%%@@@@@@@@%%##**+==-:..        
        =++**###%%%@@@@%%%##**+==--:..        
        -=+++**#####%%####**++==-::...        
         :-=++++********++++==--:....         
          .---===+++++=====--:::...:--        
           +.:::.........::::.....-=+-.       
           .---..................:---:        
               .:=++======***+=-:..           
                  +*#%%@@@%#*+-.              
                  +#%@@@@@@#*+:               
                  :++##%%#*+=:.               
                     .......                  
                                              
'@,
        @'
                                              
                +++++*++++==-                 
            =+***#####*****++==-.             
          +**####%%%%#####***++==-.           
         +*###%%%%%%%%%%%###**++==-.          
        +**##%%%%@@@@@@@%%%##**+==-:.         
       =+**##%%@@@@@@@@@@%%##**++=-:.         
       =+**##%%%@@@@@@@@@%%##*++==-:..        
       -=+**###%%%@@@@@%%%##*++==--:..        
        -=++***####%%%####**++==-::....       
         -==+++*********+++===--:...::        
          :--===++++++=====--::...:++=-       
            ........::::::::....:-+*#+-.      
              .................:--==--.       
                  .==----=#%##*+-:..          
                    +*#%%%@@%#*=-.            
                    +#%%@@@@%#+-.             
                    -+######+=-.              
                      ........                
                                              
'@,
        @'
                                              
               =++++**++++==-                 
            +***######*****++==-              
          +**####%%%%#####***++=--            
        =+*###%%%%%%%%%%%###**++==-.          
       -+*##%%%%@@@@@@@@%%###**+==-:.         
       =**##%%%@@@@@@@@@@%%##**+==-:.         
       =+**##%%@@@@@@@@@%%%##*++==-:..        
       =++**##%%%%@@@@%%%###*++==--:..        
       :=++***####%%%%###**+++==-::.-=-       
        :-=++++*********+++===--:.:==-.       
          :-====++++++=====--:::-*##*+-       
           ......:::::---:::..:-=*#%#+=:      
               ..............:--===---..      
                     :---*#%@##+=-..          
                     -**##%@%%#*+-:.          
                     =*##%@@@@#+=.            
                     :+****##+=-.             
                        .......               
                                              
'@,
        @'
                                              
               ++++++*++++==-                 
            +***#######****++==-              
         =+*####%%%%%#####***++==-            
        +*###%%%%%%%%%%%%###**++==-:          
       +**##%%%%@@@@@@@@%%###**++=-:.         
       +**##%%%@@@@@@@@@@%%##**++=-:.         
      -+**##%%%@@@@@@@@@%%%##*++==-:..        
      :=+**###%%%@@@@@%%%%##*++==----:        
       -=++***####%%%%####**++==--=++=:       
        -==+++**********+++===--=+**+:.       
         :--===+++++++=====---+%@%##+=:       
           .....::-------:::-=+*@@@%*+-.      
                ...........::-==---=-:.       
                      .:-+#%##*+-:...         
                       +**#%%%%#*=-..         
                       +*#%@@@@#+-.           
                       =+*****+=:.            
                         .......              
                                              
'@,
        @'
                                              
               +++**++++++==-                 
           =+***#######****++==-              
         +**#####%%%%%####***++==-            
        +*###%%%%%%%%%%%%###**++==-.          
       +*###%%%@@@@@@@@@%%%##**++=-:.         
      =+*###%%%@@@@@@@@@@%%##**++=--.         
      =+**##%%%@@@@@@@@@@%%##**+==-::.        
      -++**###%%%@@@@@@%%%##**++++==-.        
       ==++***####%%%%####**++++*%#*=-.       
        -==+++**********++++=+#%%%*=:.        
         :--====+++++++====*%@@%%#*+=.        
           ...::-----------=+*%@@%#*=-        
                 ........::-==-:===::.        
                       .=+*##*=:....:         
                        =*##%%%#*+=-.         
                        +#%@@@@#+-:.          
                        =+*****+-..           
                          ......              
                                              
'@,
        @'
                                              
               +++***+++++==-                 
           =+**########****++==-              
         +**#####%%%%%#####**++==-            
        +*###%%%%%%%%%%%%###**++==-:          
       +**##%%%@@@@@@@@@%%%##**++=-:.         
      =+*###%%%@@@@@@@@@@%%%##*++=--:         
      =+**##%%%@@@@@@@@@@%%##**++=--:.        
      =++**###%%%@@@@@@%%%#####**+==-.        
       ==++**#####%%%%####**#%@@%#+=-..       
       .-==+++************#%@@@%#=-.*.        
         :--====++++++++#%@@%%%#**=.          
           ..:---------===#%@@@@%*=-          
                  ..:..::---.=++=::.          
                       .=+++-....-==:         
                        =**#####*+=-.         
                        +#%%@@%*+-:.          
                        =+*##*+=-..           
                          ......              
                                              
'@,
        @'
                                              
               +++****++++==-                 
           =+**########****+++=-              
         +**####%%%%%%#####**++==-            
        +*###%%%%%%%%%%%%%###**++=-.          
       +**##%%%%@@@@@@@@%%%###*++=-:.         
      =+**##%%%@@@@@@@@@@@%%##*++=--.         
      =+**###%%%@@@@@@@@@@%%##**+==-..        
      -=+**###%%%%@@@@@%@@@%%##*++=-:.        
       ==++***####%%%%%##%@@@%#*++..-..       
        -==+++*********%@@@@@*+=:  #-.        
         :--===++++++#%%%%%%##*+- .  .        
           .:----------*%@@@@%#*-.   =        
                 .::..:::=+++=-:.== ..        
                       -==:...:=+*+=:         
                        +***####*+=:.         
                        *#%%%#*+=-..          
                        ++****+-:..           
                          ......              
                                              
'@,
        @'
                                              
               ++++***++++==-                 
            +***#######****++==-              
         =+**####%%%%%#####**+++=-            
        +**###%%%%%%%%%%%%###**+==-:          
       =**###%%%@@@@@@@@@%%%##**+=--.         
       +**###%%%@@@@@@@@@@%%##**+==-.         
      =+**###%%%@@@@@@@@@@%%##*++=--:.        
      -=+***###%%%%@@@@@@@%%##**++=-:.        
       -=++***#####%#%%@@@@%##=...+--:.       
        -==++++****#%%%%%%#*:    #+.. .       
         :--===+++*###%%%%#*+    .    -       
           .::----:=*%%@@@@#+=.=     #=.      
                ....:.+++==-:.:+*  --:.       
                      ::...:*#%#*+==.         
                       =+*#####*==#..         
                       *####*++=-:.           
                       =+***++=-:.            
                         .......              
                                              
'@,
        @'
                                              
               =+++***++++==-                 
            +***#######****++==-              
          +**####%%%%%#####**++==-            
        =**###%%%%%%%%%%%%###**+==-:          
       =+**##%%%%@@@@@@@@%%%##*++=-:.         
       =+*###%%%@@@@@@@@@@%%##**+=-:.         
       =+**###%%%@@@@@@@@@%%##*++=-:..        
       =++**###%%%@@@@@@%%%%##**++=--:        
       :=++****#####%@@%%%#= .:#++== .:       
        :-=++++**####%#*+.    *+-..   .       
          :-===+**##%%%##     +..     =       
           .::-:=*#%@@@@#+- **  =    %+:      
               ...=++++=-:.+###   :==-..      
                     ...-*@@@%%*-+-.          
                     -=+*##%##*=.-..          
                     =**#**+++.--.            
                     .=+***+==-:.             
                        .......               
                                              
'@,
        @'
                                              
                +++***++++==-                 
            =+***#######***+++=-:             
          +**#####%%%%#####***+==-.           
         +**###%%%%%%%%%%%###**+==-:          
        +**###%%%%@@@@@@@%%%##*++=-:.         
       =+**###%%%@@@@@@@@@%%##*++=--.         
       =+***##%%%@@@@@@@@@%%##*++=-:..        
       -=+***##%%%@@@@@@@@%%##**++==-.        
        -=++**+*##%%@@%.  .+%#***= .=-:       
         -==++****#*+       =--.     .        
          :--=+##%%%#       ::       *-       
            .-*#%@@@%#+   #   ++   %@*=:      
              -==+++=-:=#%%+   *=+*==-.       
                  ..:=%@@@@@%+*+=:..          
                    =+*#%%=*=+%+..            
                    ++**+**+#*.:.             
                    -=+++++==-:.              
                      ........                
                                              
'@,
        @'
                                              
                =++**+++++==-:                
             +***#######***+++=-:             
           +**#####%%######***+==-:           
         =+*###%%%%%%%%%%%###**+==-:          
        =+*###%%%%@@@@@@@%%%##*++=-:.         
        ++*###%%%@@@@@@@@@%%##*++=--..        
        =+**##%%%@@@@@@@@@%%##*++=-:..        
        =++**#%%%%@@@@@@@@%%##**++=-:.        
        -=++=*#%%@@.  .%@@%%%=.  ++=-.        
         :-==+**+        ==-       :.         
          .:*#%%%        -:.       #+-        
           +#%@@@%*-   %    #    @@%*=.       
           :==+++===%@%%*   #+*%*+=-:.        
               ..:+#%@@@@+=##*=-:..           
                  =*##*+.=.-*--:              
                  =+++++*++:=:.               
                  :=++++++=--..               
                     .......                  
                                              
'@
    )
}

function Set-BlackWhiteTheme {
    try {
        $Host.UI.RawUI.BackgroundColor = "Black"
        $Host.UI.RawUI.ForegroundColor = "White"
    }
    catch {
        $null = $_
    }
}

function Show-SplashScreen {
    if ($Script:SkipSplash) {
        return
    }

    Set-BlackWhiteTheme
    try { $Host.UI.RawUI.CursorSize = 0 } catch { $null = $_ }
    Clear-Host

    $frames  = Get-SkullFrames
    $frameW  = 46
    $frameH  = 20
    $winW    = Get-ConsoleWidth
    $winH    = 30
    try { $winH = $Host.UI.RawUI.WindowSize.Height } catch { $null = $_ }

    $padLeft = [math]::Max(0, [math]::Floor(($winW - $frameW) / 2))
    $padStr  = " " * $padLeft
    $topPad  = [math]::Max(1, [math]::Floor(($winH - $frameH - 5) / 2))
    $title   = "E N E S E H S   //   W I N D O W S   O P T I M I Z E R   v{0}" -f $Script:Version
    $sub     = "Trust, Safety & Modern Win11 Essentials"

    # Full smooth 360-degree rotation (plus closing front frame)
    $useCursorPos = $true
    try {
        [void][System.Console]::SetCursorPosition(0, 0)
    }
    catch {
        $useCursorPos = $false
    }

    $totalSteps = $frames.Count + 1
    for ($step = 0; $step -lt $totalSteps; $step++) {
        $f = $frames[$step % $frames.Count]
        $sb = New-Object System.Text.StringBuilder
        for ($r = 0; $r -lt $topPad; $r++) {
            [void]$sb.AppendLine()
        }
        foreach ($line in ($f -split "`r?`n")) {
            [void]$sb.Append($padStr)
            [void]$sb.AppendLine($line)
        }
        [void]$sb.AppendLine()
        $tPad = [math]::Max(0, [math]::Floor(($winW - $title.Length) / 2))
        [void]$sb.Append((" " * $tPad))
        [void]$sb.AppendLine($title)
        $sPad = [math]::Max(0, [math]::Floor(($winW - $sub.Length) / 2))
        [void]$sb.Append((" " * $sPad))
        [void]$sb.Append($sub)

        if ($useCursorPos) {
            try { [System.Console]::SetCursorPosition(0, 0) } catch { Clear-Host }
        }
        else {
            Clear-Host
        }

        Write-Host $sb.ToString() -ForegroundColor White -BackgroundColor Black -NoNewline
        Start-Sleep -Milliseconds 55
    }

    Start-Sleep -Milliseconds 300
    try { $Host.UI.RawUI.CursorSize = 25 } catch { $null = $_ }
    Clear-Host
}

function Show-Banner {
    Set-BlackWhiteTheme
    Clear-Host
    Write-Host ""

    $bannerLines = @(
        '  ______ _   _ ______  _____ ______ _    _  _____ ',
        ' |  ____| \ | |  ____|/ ____|  ____| |  | |/ ____|',
        ' | |__  |  \| | |__  | (___ | |__  | |__| | (___  ',
        ' |  __| | . ` |  __|  \___ \|  __| |  __  |\___ \ ',
        ' | |____| |\  | |____ ____) | |____| |  | |____) |',
        ' |______|_| \_|______|_____/|______|_|  |_|_____/ ',
        '',
        'W I N D O W S   O P T I M I Z E R'
    )
    foreach ($line in $bannerLines) {
        Write-Centered $line -ForegroundColor White
    }

    Write-Host ""
    Write-Centered ("v{0}  |  by Enesehs  |  enesehs.dev" -f $Script:Version) -ForegroundColor White

    if ($Script:SystemInfo) {
        $adminTag = if ($Script:SystemInfo.IsAdmin) { "Admin" } else { "Standard User" }
        $sysLine  = "{0}  |  RAM: {1}/{2} GB  |  {3} {4} GB free  |  {5}" -f `
            $Script:SystemInfo.ShortLabel,
            $Script:SystemInfo.UsedRamGB,
            $Script:SystemInfo.TotalRamGB,
            $Script:SystemInfo.SystemDrive,
            $Script:SystemInfo.FreeDiskGB,
            $adminTag
        Write-Centered $sysLine -ForegroundColor Gray
    }
    if ($Script:IsCrossAccountElevation) {
        Write-Centered ("{0} Cross-account UAC detected: HKCU (per-user) tweaks are blocked to protect the interactive user profile." -f $Script:GlyphWarn) -ForegroundColor Yellow
    }
    Write-Host ""
}

function Confirm-Action {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,
        [switch]$DefaultNo
    )

    $hint     = if ($DefaultNo) { "(y/N)" } else { "(Y/n)" }
    $response = (Read-Host ("{0} {1}" -f $Message, $hint)).Trim()

    if ([string]::IsNullOrEmpty($response)) {
        return (-not $DefaultNo)
    }

    if ($response -match "^(y|yes)$") { return $true }
    if ($response -match "^(n|no)$")  { return $false }
    return (-not $DefaultNo)
}

function Show-Progress {
    param(
        [string]$Activity,
        [string]$Status,
        [int]$Step,
        [int]$TotalSteps
    )

    $percent = if ($TotalSteps -gt 0) { [math]::Min(100, [math]::Round(($Step / $TotalSteps) * 100)) } else { 100 }
    Write-Progress -Activity $Activity -Status ("{0} ({1}/{2})" -f $Status, $Step, $TotalSteps) -PercentComplete $percent
}

function Show-Summary {
    Write-Host ""
    $inner = 64
    Write-BoxTop -InnerWidth $inner -Color Cyan
    Write-BoxTitle -Title "OPERATION SUMMARY" -InnerWidth $inner -BorderColor Cyan -TitleColor Cyan
    Write-BoxDivider -InnerWidth $inner -Color Cyan

    foreach ($item in $Script:Results) {
        $statusColor = switch ($item.Status) {
            "Success" { "Green" }
            "Warning" { "Yellow" }
            "Skipped" { "DarkGray" }
            default   { "Red" }
        }
        $icon = switch ($item.Status) {
            "Success" { $Script:GlyphCheck }
            "Warning" { $Script:GlyphWarn }
            "Skipped" { "-" }
            default   { $Script:GlyphCross }
        }

        $badgeText = "{0} ({1})" -f $item.Status, $item.Duration
        Write-BoxRow -Text ("{0} {1}" -f $icon, $item.Operation) -Badge $badgeText -BadgeColor $statusColor -TextColor White -BorderColor Cyan -InnerWidth $inner
    }

    Write-BoxDivider -InnerWidth $inner -Color Cyan
    $totals = "Successful: {0}  |  Warnings: {1}  |  Failed: {2}" -f $Script:SuccessCount, $Script:WarningCount, $Script:ErrorCount
    Write-BoxRow -Text $totals -TextColor White -BorderColor Cyan -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner -Color Cyan

    Write-Host ""
    Write-Centered ("Log saved to: {0}" -f $Script:LogPath) -ForegroundColor DarkGray
}

function Wait-KeyPress {
    Write-Host "`nPress any key to continue..." -ForegroundColor DarkGray
    try {
        $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
    }
    catch {
        $null = Read-Host "Press Enter to continue"
    }
}

function Read-MultiSelection {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$InputText,
        [Parameter(Mandatory = $true)]
        [int]$MaxIndex,
        [int[]]$SafeIndices = @()
    )

    $trimmed = $InputText.Trim()
    if ([string]::IsNullOrEmpty($trimmed) -or $trimmed -eq "0") {
        return [PSCustomObject]@{
            Cancelled     = $true
            Indices       = @()
            InvalidTokens = @()
        }
    }

    $lower = $trimmed.ToLowerInvariant()
    if ($lower -eq "all" -or $lower -eq "a") {
        $all = if ($MaxIndex -ge 1) { @(1..$MaxIndex) } else { @() }
        return [PSCustomObject]@{
            Cancelled     = $false
            Indices       = $all
            InvalidTokens = @()
        }
    }

    if ($lower -eq "safe" -or $lower -eq "s") {
        $safeValid = @($SafeIndices | Where-Object { $_ -ge 1 -and $_ -le $MaxIndex } | Sort-Object -Unique)
        return [PSCustomObject]@{
            Cancelled     = $false
            Indices       = $safeValid
            InvalidTokens = @()
        }
    }

    $selected = New-Object System.Collections.Generic.List[int]
    $invalid  = New-Object System.Collections.Generic.List[string]

    foreach ($rawToken in ($trimmed -split "[,\s]+")) {
        $token = $rawToken.Trim()
        if ([string]::IsNullOrEmpty($token)) { continue }

        if ($token -match "^(\d+)-(\d+)$") {
            $start = [int]$Matches[1]
            $end   = [int]$Matches[2]
            if ($start -ge 1 -and $end -ge $start -and $end -le $MaxIndex) {
                for ($n = $start; $n -le $end; $n++) {
                    if (-not $selected.Contains($n)) { $selected.Add($n) }
                }
            }
            else {
                $invalid.Add($token)
            }
        }
        elseif ($token -match "^\d+$") {
            $num = [int]$token
            if ($num -ge 1 -and $num -le $MaxIndex) {
                if (-not $selected.Contains($num)) { $selected.Add($num) }
            }
            else {
                $invalid.Add($token)
            }
        }
        else {
            $invalid.Add($token)
        }
    }

    $sorted = @($selected.ToArray() | Sort-Object -Unique)
    return [PSCustomObject]@{
        Cancelled     = $false
        Indices       = $sorted
        InvalidTokens = @($invalid.ToArray())
    }
}
#endregion 02-ui.ps1

#region 03-state-engine.ps1
# ==============================================================================
# 03-state-engine.ps1 - Write-Ahead 3-State Registry, Service & DNS Rollback Engine
# ==============================================================================

function ConvertTo-Hashtable {
    param([Parameter(ValueFromPipeline = $true)]$InputObject)

    if ($null -eq $InputObject) { return $null }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $dict = @{}
        foreach ($key in $InputObject.Keys) {
            $dict[$key] = ConvertTo-Hashtable -InputObject $InputObject[$key]
        }
        return $dict
    }

    if ($InputObject -is [PSCustomObject]) {
        $hash = @{}
        foreach ($prop in $InputObject.PSObject.Properties) {
            $hash[$prop.Name] = ConvertTo-Hashtable -InputObject $prop.Value
        }
        return $hash
    }

    if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
        $list = @()
        foreach ($item in $InputObject) {
            $list += ,(ConvertTo-Hashtable -InputObject $item)
        }
        return ,$list
    }

    return $InputObject
}

function Resolve-RegistryHiveAndSubKey {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $normalized = $Path.Trim()
    if ($normalized -match "^HKLM:\\(.+)$") {
        return [PSCustomObject]@{ Hive = [Microsoft.Win32.RegistryHive]::LocalMachine; SubKey = $Matches[1]; Prefix = "HKLM:"; NormalizedPath = "HKLM:\" + $Matches[1] }
    }
    elseif ($normalized -match "^HKCU:\\(.+)$") {
        return [PSCustomObject]@{ Hive = [Microsoft.Win32.RegistryHive]::CurrentUser; SubKey = $Matches[1]; Prefix = "HKCU:"; NormalizedPath = "HKCU:\" + $Matches[1] }
    }
    elseif ($normalized -match "^HKCR:\\(.+)$") {
        return [PSCustomObject]@{ Hive = [Microsoft.Win32.RegistryHive]::ClassesRoot; SubKey = $Matches[1]; Prefix = "HKCR:"; NormalizedPath = "HKCR:\" + $Matches[1] }
    }
    elseif ($normalized -match "^HKU:\\(.+)$") {
        return [PSCustomObject]@{ Hive = [Microsoft.Win32.RegistryHive]::Users; SubKey = $Matches[1]; Prefix = "HKU:"; NormalizedPath = "HKU:\" + $Matches[1] }
    }

    throw ("Unsupported registry path format: {0}" -f $Path)
}

function Get-RegistryValueState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Name
    )

    $parsed  = Resolve-RegistryHiveAndSubKey -Path $Path
    $regName = if ($Name -eq "(Default)") { "" } else { $Name }
    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($parsed.Hive, [Microsoft.Win32.RegistryView]::Default)
    $subKey  = $null

    try {
        $subKey = $baseKey.OpenSubKey($parsed.SubKey, $false)
        if ($null -eq $subKey) {
            return [PSCustomObject]@{
                State       = "KeyMissing"
                Value       = $null
                ValueKind   = $null
                Base64Value = $null
            }
        }

        $valueNames = $subKey.GetValueNames()
        $hasValue   = $false
        foreach ($vn in $valueNames) {
            if ($vn.Equals($regName, [System.StringComparison]::OrdinalIgnoreCase)) {
                $hasValue = $true
                break
            }
        }

        if (-not $hasValue) {
            return [PSCustomObject]@{
                State       = "ValueMissing"
                Value       = $null
                ValueKind   = $null
                Base64Value = $null
            }
        }

        $kind   = $subKey.GetValueKind($regName)
        $rawVal = $subKey.GetValue($regName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $b64    = $null

        if ($kind -eq [Microsoft.Win32.RegistryValueKind]::Binary -and $rawVal -is [byte[]]) {
            $b64 = [System.Convert]::ToBase64String($rawVal)
        }

        return [PSCustomObject]@{
            State       = "ValuePresent"
            Value       = $rawVal
            ValueKind   = $kind.ToString()
            Base64Value = $b64
        }
    }
    finally {
        if ($subKey) { $subKey.Dispose() }
        if ($baseKey) { $baseKey.Dispose() }
    }
}

function ConvertTo-RegistryDWordInt32 {
    param([Parameter(Mandatory = $true)]$Value)

    $i64 = [System.Convert]::ToInt64($Value)
    if ($i64 -lt [int32]::MinValue -or $i64 -gt [uint32]::MaxValue) {
        throw ("Registry DWord value out of 32-bit range: {0}" -f $Value)
    }
    if ($i64 -gt [int32]::MaxValue) {
        $u32 = [uint32]$i64
        return [System.BitConverter]::ToInt32([System.BitConverter]::GetBytes($u32), 0)
    }
    return [int32]$i64
}

function Set-RegistryValueState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Name,
        [AllowNull()]
        $Value,
        [string]$ValueKind = "DWord",
        [string]$Base64Value = $null
    )

    $parsed  = Resolve-RegistryHiveAndSubKey -Path $Path
    $regName = if ($Name -eq "(Default)") { "" } else { $Name }
    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($parsed.Hive, [Microsoft.Win32.RegistryView]::Default)
    $subKey  = $null

    try {
        $subKey = $baseKey.CreateSubKey($parsed.SubKey, $true)
        if ($null -eq $subKey) {
            throw ("Could not open or create registry key: {0}" -f $Path)
        }

        $kindEnum = [Microsoft.Win32.RegistryValueKind]::Parse([Microsoft.Win32.RegistryValueKind], $ValueKind, $true)
        $writeVal = $Value

        if ($kindEnum -eq [Microsoft.Win32.RegistryValueKind]::Binary) {
            if (-not [string]::IsNullOrEmpty($Base64Value)) {
                $writeVal = [System.Convert]::FromBase64String($Base64Value)
            }
            elseif ($Value -is [byte[]]) {
                $writeVal = $Value
            }
            else {
                $writeVal = [byte[]]$Value
            }
        }
        elseif ($kindEnum -eq [Microsoft.Win32.RegistryValueKind]::DWord) {
            $writeVal = ConvertTo-RegistryDWordInt32 -Value $Value
        }
        elseif ($kindEnum -eq [Microsoft.Win32.RegistryValueKind]::QWord) {
            $writeVal = [System.Convert]::ToInt64($Value)
        }
        elseif ($kindEnum -eq [Microsoft.Win32.RegistryValueKind]::String -or $kindEnum -eq [Microsoft.Win32.RegistryValueKind]::ExpandString) {
            $writeVal = if ($null -eq $Value) { "" } else { [string]$Value }
        }

        $subKey.SetValue($regName, $writeVal, $kindEnum)
    }
    finally {
        if ($subKey) { $subKey.Dispose() }
        if ($baseKey) { $baseKey.Dispose() }
    }
}

function Remove-RegistryValueState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Name
    )

    $parsed  = Resolve-RegistryHiveAndSubKey -Path $Path
    $regName = if ($Name -eq "(Default)") { "" } else { $Name }
    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($parsed.Hive, [Microsoft.Win32.RegistryView]::Default)
    $subKey  = $null

    try {
        $subKey = $baseKey.OpenSubKey($parsed.SubKey, $true)
        if ($null -ne $subKey) {
            $subKey.DeleteValue($regName, $false)
        }
    }
    finally {
        if ($subKey) { $subKey.Dispose() }
        if ($baseKey) { $baseKey.Dispose() }
    }
}

function Remove-RegistryKeyIfEmpty {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [int]$MaxAncestorDepth = 0
    )

    $parsed  = Resolve-RegistryHiveAndSubKey -Path $Path
    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($parsed.Hive, [Microsoft.Win32.RegistryView]::Default)
    $curSub  = $parsed.SubKey

    try {
        for ($step = 0; $step -le $MaxAncestorDepth; $step++) {
            if ([string]::IsNullOrWhiteSpace($curSub)) { break }
            $subKey = $baseKey.OpenSubKey($curSub, $false)
            if ($null -eq $subKey) { break }

            $isEmpty = ($subKey.SubKeyCount -eq 0 -and $subKey.ValueCount -eq 0)
            $subKey.Dispose()

            if (-not $isEmpty) { break }
            $baseKey.DeleteSubKey($curSub, $false)

            $lastSlash = $curSub.LastIndexOf("\")
            if ($lastSlash -le 0) { break }
            $curSub = $curSub.Substring(0, $lastSlash)
        }
    }
    finally {
        if ($baseKey) { $baseKey.Dispose() }
    }
}

function Get-ServiceStartupState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $svcPath  = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    $startReg = Get-RegistryValueState -Path $svcPath -Name "Start"
    if ($startReg.State -ne "ValuePresent") {
        return [PSCustomObject]@{
            Exists           = $false
            Status           = "Missing"
            StartCode        = -1
            DelayedAutostart = 0
            StartTypeLabel   = "Not Installed"
        }
    }

    $delayedReg = Get-RegistryValueState -Path $svcPath -Name "DelayedAutostart"
    $delayedVal = if ($delayedReg.State -eq "ValuePresent") { [int]$delayedReg.Value } else { 0 }
    $startCode  = [int]$startReg.Value

    $liveStatus = "Unknown"
    try {
        $svcObj = Get-Service -Name $Name -ErrorAction SilentlyContinue
        if ($svcObj) { $liveStatus = $svcObj.Status.ToString() }
    }
    catch {
        $null = $_
    }

    $label = switch ($startCode) {
        0 { "Boot" }
        1 { "System" }
        2 { if ($delayedVal -eq 1) { "Automatic (Delayed)" } else { "Automatic" } }
        3 { "Manual" }
        4 { "Disabled" }
        default { "Unknown($startCode)" }
    }

    return [PSCustomObject]@{
        Exists           = $true
        Status           = $liveStatus
        StartCode        = $startCode
        DelayedAutostart = $delayedVal
        StartTypeLabel   = $label
    }
}

function Set-ServiceStartupState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name,
        [Parameter(Mandatory = $true)]
        [int]$StartCode,
        [int]$DelayedAutostart = 0,
        [switch]$StopIfDisabled,
        [switch]$StartIfEnabled
    )

    $svcPath = "HKLM:\SYSTEM\CurrentControlSet\Services\$Name"
    if ($StopIfDisabled -and $StartCode -eq 4) {
        try {
            Stop-Service -Name $Name -Force -ErrorAction SilentlyContinue
        }
        catch {
            $null = $_
        }
    }

    Set-RegistryValueState -Path $svcPath -Name "Start" -Value $StartCode -ValueKind "DWord"
    if ($StartCode -eq 2 -and $DelayedAutostart -eq 1) {
        Set-RegistryValueState -Path $svcPath -Name "DelayedAutostart" -Value 1 -ValueKind "DWord"
    }
    else {
        $existingDelayed = Get-RegistryValueState -Path $svcPath -Name "DelayedAutostart"
        if ($existingDelayed.State -eq "ValuePresent") {
            Set-RegistryValueState -Path $svcPath -Name "DelayedAutostart" -Value 0 -ValueKind "DWord"
        }
    }

    if ($StartIfEnabled -and $StartCode -ne 4) {
        try {
            Start-Service -Name $Name -ErrorAction SilentlyContinue
        }
        catch {
            $null = $_
        }
    }
}

function Get-AdapterDnsState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InterfaceAlias
    )

    $v4 = @()
    $v6 = @()
    try {
        $c4 = Get-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue
        if ($c4 -and $c4.ServerAddresses) { $v4 = @($c4.ServerAddresses) }
    }
    catch { $null = $_ }

    try {
        $c6 = Get-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -AddressFamily IPv6 -ErrorAction SilentlyContinue
        if ($c6 -and $c6.ServerAddresses) { $v6 = @($c6.ServerAddresses) }
    }
    catch { $null = $_ }

    # Determine whether IPv4/IPv6 DNS came from DHCP by checking interface registry NameServer
    $v4Static = $false
    $v6Static = $false
    try {
        $nic = Get-NetAdapter -Name $InterfaceAlias -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($nic -and $nic.InterfaceGuid) {
            $reg4 = Get-RegistryValueState -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{0}" -f $nic.InterfaceGuid) -Name "NameServer"
            if ($reg4.State -eq "ValuePresent" -and -not [string]::IsNullOrWhiteSpace([string]$reg4.Value)) { $v4Static = $true }
            $reg6 = Get-RegistryValueState -Path ("HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip6\Parameters\Interfaces\{0}" -f $nic.InterfaceGuid) -Name "NameServer"
            if ($reg6.State -eq "ValuePresent" -and -not [string]::IsNullOrWhiteSpace([string]$reg6.Value)) { $v6Static = $true }
        }
    }
    catch { $null = $_ }

    return [PSCustomObject]@{
        InterfaceAlias = $InterfaceAlias
        IPv4Servers    = $v4
        IPv6Servers    = $v6
        IPv4Static     = $v4Static
        IPv6Static     = $v6Static
    }
}

function Set-AdapterDnsState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InterfaceAlias,
        [string[]]$IPv4Servers = @(),
        [string[]]$IPv6Servers = @(),
        [bool]$IPv4Static = $false,
        [bool]$IPv6Static = $false
    )

    if ($IPv4Static -and $IPv4Servers.Count -gt 0) {
        Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses $IPv4Servers -ErrorAction Stop
    }
    else {
        Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ResetServerAddresses -ErrorAction Stop
    }

    if ($IPv6Static -and $IPv6Servers.Count -gt 0) {
        try {
            Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses $IPv6Servers -ErrorAction SilentlyContinue
        }
        catch { $null = $_ }
    }
}

function Get-OptimizerBaseline {
    param([string]$BaselinePath = $Script:BaselinePath)

    if (-not (Test-Path -Path $BaselinePath)) {
        return @{
            SchemaVersion = 2
            Entries       = @{}
        }
    }

    try {
        $raw  = Get-Content -Path $BaselinePath -Raw -Encoding UTF8 -ErrorAction Stop
        $data = $raw | ConvertFrom-Json -ErrorAction Stop
        $hash = ConvertTo-Hashtable -InputObject $data
        if (-not ($hash -is [hashtable]) -or -not $hash.ContainsKey("Entries") -or $null -eq $hash["Entries"]) {
            throw "Baseline JSON is missing Entries object."
        }
        return $hash
    }
    catch {
        # Never silently destroy a corrupted baseline; preserve a timestamped .corrupt copy first
        $corruptPath = "{0}.corrupt.{1}" -f $BaselinePath, (Get-Date -Format "yyyyMMdd_HHmmss")
        try {
            Copy-Item -Path $BaselinePath -Destination $corruptPath -Force -ErrorAction Stop
            Write-Log -Level Warning -Message ("Corrupted baseline backed up to {0}: {1}" -f $corruptPath, $_.Exception.Message) -PassThruConsole
        }
        catch {
            Write-Log -Level Error -Message ("Corrupted baseline could not be backed up: {0}" -f $_.Exception.Message) -PassThruConsole
        }

        return @{
            SchemaVersion = 2
            Entries       = @{}
        }
    }
}

function Save-OptimizerBaseline {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Baseline,
        [string]$BaselinePath = $Script:BaselinePath
    )

    $dir = Split-Path -Path $BaselinePath -Parent
    if ($dir -and -not (Test-Path -Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    $json = $Baseline | ConvertTo-Json -Depth 10
    $tmp  = "{0}.{1}.tmp" -f $BaselinePath, $PID
    Set-Content -Path $tmp -Value $json -Encoding UTF8 -Force
    Move-Item -Path $tmp -Destination $BaselinePath -Force
}

function Get-TargetBaselineKey {
    param([Parameter(Mandatory = $true)][hashtable]$Target)

    if ($Target.Type -eq "Registry") {
        return ("reg|{0}|{1}" -f $Target.Path.ToLowerInvariant(), $Target.Name.ToLowerInvariant())
    }
    elseif ($Target.Type -eq "Service") {
        return ("svc|{0}" -f $Target.Name.ToLowerInvariant())
    }
    elseif ($Target.Type -eq "Dns") {
        return ("dns|{0}" -f $Target.InterfaceGuid.ToLowerInvariant())
    }
    return ("custom|{0}" -f $Target.Key)
}

function Save-TargetBaselineIfAbsent {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Baseline,
        [Parameter(Mandatory = $true)]
        [hashtable]$Target,
        [string]$TweakId = "",
        [string]$TweakName = ""
    )

    $key = Get-TargetBaselineKey -Target $Target
    if ($Baseline.Entries.ContainsKey($key)) {
        return $false
    }

    $stamp = (Get-Date).ToString("o")

    if ($Target.Type -eq "Registry") {
        $cur = Get-RegistryValueState -Path $Target.Path -Name $Target.Name
        $entryValue = if ($cur.ValueKind -eq "Binary") { $null } else { $cur.Value }
        $cleanDepth = if ($Target.ContainsKey("CleanupAncestorDepth")) { [int]$Target.CleanupAncestorDepth } else { 0 }
        $Baseline.Entries[$key] = @{
            Type                 = "Registry"
            TweakId              = $TweakId
            TweakName            = $TweakName
            Path                 = $Target.Path
            Name                 = $Target.Name
            State                = $cur.State
            Value                = $entryValue
            ValueKind            = $cur.ValueKind
            Base64Value          = $cur.Base64Value
            CleanupAncestorDepth = $cleanDepth
            CapturedAt           = $stamp
        }
        return $true
    }
    elseif ($Target.Type -eq "Service") {
        $curSvc = Get-ServiceStartupState -Name $Target.Name
        if ($curSvc.Exists) {
            $Baseline.Entries[$key] = @{
                Type             = "Service"
                TweakId          = $TweakId
                TweakName        = $TweakName
                Name             = $Target.Name
                StartCode        = $curSvc.StartCode
                DelayedAutostart = $curSvc.DelayedAutostart
                WasRunning       = ($curSvc.Status -eq "Running")
                StartTypeLabel   = $curSvc.StartTypeLabel
                CapturedAt       = $stamp
            }
            return $true
        }
    }
    elseif ($Target.Type -eq "Dns") {
        $curDns = Get-AdapterDnsState -InterfaceAlias $Target.InterfaceAlias
        $Baseline.Entries[$key] = @{
            Type           = "Dns"
            TweakId        = $TweakId
            TweakName      = $TweakName
            InterfaceGuid  = $Target.InterfaceGuid
            InterfaceAlias = $Target.InterfaceAlias
            IPv4Servers    = @($curDns.IPv4Servers)
            IPv6Servers    = @($curDns.IPv6Servers)
            IPv4Static     = [bool]$curDns.IPv4Static
            IPv6Static     = [bool]$curDns.IPv6Static
            CapturedAt     = $stamp
        }
        return $true
    }

    return $false
}

function Compare-RegistryTargetValue {
    param(
        [Parameter(Mandatory = $true)]
        $CurrentState,
        [Parameter(Mandatory = $true)]
        [hashtable]$Target
    )

    if ($CurrentState.State -ne "ValuePresent") {
        return $false
    }

    $kind = if ($Target.ContainsKey("ValueKind")) { $Target.ValueKind } else { "DWord" }

    if ($kind -eq "Binary") {
        $wantB64 = if ($Target.ContainsKey("Base64Value") -and $Target.Base64Value) {
            $Target.Base64Value
        }
        else {
            [System.Convert]::ToBase64String([byte[]]$Target.Value)
        }
        return ($CurrentState.Base64Value -eq $wantB64)
    }

    if ($kind -eq "DWord") {
        $wantI32 = ConvertTo-RegistryDWordInt32 -Value $Target.Value
        $curI32  = ConvertTo-RegistryDWordInt32 -Value $CurrentState.Value
        return ($curI32 -eq $wantI32)
    }

    if ($kind -eq "QWord") {
        return ([int64]$CurrentState.Value -eq [int64]$Target.Value)
    }

    return ([string]$CurrentState.Value -eq [string]$Target.Value)
}

function Test-TweakUsesHkcu {
    param([Parameter(Mandatory = $true)][hashtable]$Tweak)

    foreach ($t in @($Tweak.Targets)) {
        if ($t.Type -eq "Registry" -and $t.Path -match "^HKCU:\\") {
            return $true
        }
    }
    return $false
}

function Test-TweakSupported {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Tweak,
        [int]$OsBuild = 0
    )

    if ($OsBuild -le 0 -and $Script:SystemInfo) {
        $OsBuild = $Script:SystemInfo.BuildNumber
    }
    if ($OsBuild -le 0) {
        return $true
    }

    if ($Tweak.ContainsKey("MinBuild") -and $Tweak.MinBuild -gt 0 -and $OsBuild -lt $Tweak.MinBuild) {
        return $false
    }
    if ($Tweak.ContainsKey("MaxBuild") -and $Tweak.MaxBuild -gt 0 -and $OsBuild -gt $Tweak.MaxBuild) {
        return $false
    }

    return $true
}

function Get-TweakState {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Tweak,
        [int]$OsBuild = 0
    )

    if (-not (Test-TweakSupported -Tweak $Tweak -OsBuild $OsBuild)) {
        return "Unsupported"
    }

    if ($Tweak.ContainsKey("CustomTest") -and $Tweak.CustomTest -is [scriptblock]) {
        try {
            return (& $Tweak.CustomTest)
        }
        catch {
            Write-Log -Level Warning -Message ("CustomTest failed for '{0}': {1}" -f $Tweak.Id, $_.Exception.Message)
            return "NotApplied"
        }
    }

    $targets = @($Tweak.Targets)
    if ($targets.Count -eq 0) {
        return "NotApplied"
    }

    $matched = 0
    $checked = 0

    foreach ($t in $targets) {
        if ($t.Type -eq "Registry") {
            $checked++
            $cur = Get-RegistryValueState -Path $t.Path -Name $t.Name
            if (Compare-RegistryTargetValue -CurrentState $cur -Target $t) {
                $matched++
            }
        }
        elseif ($t.Type -eq "Service") {
            $curSvc = Get-ServiceStartupState -Name $t.Name
            if (-not $curSvc.Exists) { continue }
            $checked++
            $wantCode = if ($t.ContainsKey("TargetStartCode")) { [int]$t.TargetStartCode } else { 4 }
            if ($curSvc.StartCode -eq $wantCode) {
                $matched++
            }
        }
    }

    if ($checked -eq 0) { return "Unsupported" }
    if ($matched -eq $checked) { return "Applied" }
    if ($matched -gt 0) { return "Partial" }
    return "NotApplied"
}

function Invoke-TweakApply {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Tweak,
        [string]$BaselinePath = $Script:BaselinePath,
        [int]$OsBuild = 0
    )

    if (-not (Test-TweakSupported -Tweak $Tweak -OsBuild $OsBuild)) {
        return [PSCustomObject]@{ Success = $false; State = "Unsupported"; Message = "Not supported on this Windows build." }
    }

    if ($Script:IsCrossAccountElevation -and (Test-TweakUsesHkcu -Tweak $Tweak)) {
        $msg = "Blocked: elevated under a different admin account than interactive user (would modify wrong HKCU profile)."
        Write-Log -Level Warning -Message ("Tweak '{0}' blocked: {1}" -f $Tweak.Id, $msg)
        return [PSCustomObject]@{ Success = $false; State = (Get-TweakState -Tweak $Tweak -OsBuild $OsBuild); Message = $msg }
    }

    try {
        if ($Tweak.ContainsKey("CustomApply") -and $Tweak.CustomApply -is [scriptblock]) {
            return (& $Tweak.CustomApply $BaselinePath)
        }

        $targets  = @($Tweak.Targets)
        $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath

        # WRITE-AHEAD INVARIANT: Capture & durably persist ALL first-touch baselines BEFORE any mutation.
        $baselineDirty = $false
        $activeTargets = New-Object System.Collections.Generic.List[hashtable]

        foreach ($t in $targets) {
            if ($t.Type -eq "Registry") {
                if (Save-TargetBaselineIfAbsent -Baseline $baseline -Target $t -TweakId $Tweak.Id -TweakName $Tweak.Name) {
                    $baselineDirty = $true
                }
                $activeTargets.Add($t)
            }
            elseif ($t.Type -eq "Service") {
                $svcState = Get-ServiceStartupState -Name $t.Name
                if (-not $svcState.Exists) { continue }
                if (Save-TargetBaselineIfAbsent -Baseline $baseline -Target $t -TweakId $Tweak.Id -TweakName $Tweak.Name) {
                    $baselineDirty = $true
                }
                $activeTargets.Add($t)
            }
        }

        if ($baselineDirty) {
            Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
        }

        # Now apply mutations safely knowing originals are already committed to disk
        foreach ($t in $activeTargets) {
            if ($t.Type -eq "Registry") {
                $kind = if ($t.ContainsKey("ValueKind")) { $t.ValueKind } else { "DWord" }
                $b64  = if ($t.ContainsKey("Base64Value")) { $t.Base64Value } else { $null }
                Set-RegistryValueState -Path $t.Path -Name $t.Name -Value $t.Value -ValueKind $kind -Base64Value $b64
            }
            elseif ($t.Type -eq "Service") {
                $wantCode = if ($t.ContainsKey("TargetStartCode")) { [int]$t.TargetStartCode } else { 4 }
                Set-ServiceStartupState -Name $t.Name -StartCode $wantCode -StopIfDisabled
            }
        }

        $afterState = Get-TweakState -Tweak $Tweak -OsBuild $OsBuild
        $ok = ($afterState -eq "Applied")
        $msg = if ($ok) { "Applied and verified." } else { "Applied, but verification reported state: $afterState" }
        Write-Log -Level $(if ($ok) { "Success" } else { "Warning" }) -Message ("Tweak '{0}': {1}" -f $Tweak.Id, $msg)
        return [PSCustomObject]@{ Success = $ok; State = $afterState; Message = $msg }
    }
    catch {
        Write-Log -Level Error -Message ("Tweak '{0}' failed: {1}" -f $Tweak.Id, $_.Exception.Message)
        return [PSCustomObject]@{ Success = $false; State = (Get-TweakState -Tweak $Tweak -OsBuild $OsBuild); Message = $_.Exception.Message }
    }
}

function Restore-TargetFromBaselineEntry {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Entry
    )

    if ($Entry.Type -eq "Registry") {
        $depth = if ($Entry.ContainsKey("CleanupAncestorDepth")) { [int]$Entry.CleanupAncestorDepth } else { 0 }
        switch ($Entry.State) {
            "KeyMissing" {
                Remove-RegistryValueState -Path $Entry.Path -Name $Entry.Name
                Remove-RegistryKeyIfEmpty -Path $Entry.Path -MaxAncestorDepth $depth
            }
            "ValueMissing" {
                Remove-RegistryValueState -Path $Entry.Path -Name $Entry.Name
            }
            "ValuePresent" {
                Set-RegistryValueState -Path $Entry.Path -Name $Entry.Name -Value $Entry.Value -ValueKind $Entry.ValueKind -Base64Value $Entry.Base64Value
            }
            default {
                throw ("Unknown registry baseline state: {0}" -f $Entry.State)
            }
        }
    }
    elseif ($Entry.Type -eq "Service") {
        $delayed    = if ($Entry.ContainsKey("DelayedAutostart")) { [int]$Entry.DelayedAutostart } else { 0 }
        $wasRunning = if ($Entry.ContainsKey("WasRunning")) { [bool]$Entry.WasRunning } else { $false }
        Set-ServiceStartupState -Name $Entry.Name -StartCode ([int]$Entry.StartCode) -DelayedAutostart $delayed -StartIfEnabled:$wasRunning
    }
    elseif ($Entry.Type -eq "Dns") {
        $alias = $Entry.InterfaceAlias
        try {
            $nic = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceGuid -eq $Entry.InterfaceGuid } | Select-Object -First 1
            if ($nic) { $alias = $nic.Name }
        }
        catch { $null = $_ }
        Set-AdapterDnsState -InterfaceAlias $alias -IPv4Servers @($Entry.IPv4Servers) -IPv6Servers @($Entry.IPv6Servers) -IPv4Static ([bool]$Entry.IPv4Static) -IPv6Static ([bool]$Entry.IPv6Static)
        Clear-DnsClientCache -ErrorAction SilentlyContinue
    }
}

function Invoke-TweakRevert {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Tweak,
        [string]$BaselinePath = $Script:BaselinePath,
        [int]$OsBuild = 0
    )

    if ($Script:IsCrossAccountElevation -and (Test-TweakUsesHkcu -Tweak $Tweak)) {
        $msg = "Blocked: elevated under a different admin account than interactive user (cannot safely revert HKCU profile)."
        Write-Log -Level Warning -Message ("Revert '{0}' blocked: {1}" -f $Tweak.Id, $msg)
        return [PSCustomObject]@{ Success = $false; State = (Get-TweakState -Tweak $Tweak -OsBuild $OsBuild); Message = $msg }
    }

    $baseline = $null
    $modified = $false
    $restored = 0

    try {
        if ($Tweak.ContainsKey("CustomRevert") -and $Tweak.CustomRevert -is [scriptblock]) {
            return (& $Tweak.CustomRevert $BaselinePath)
        }

        $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath

        foreach ($t in @($Tweak.Targets)) {
            $key = Get-TargetBaselineKey -Target $t
            if ($baseline.Entries.ContainsKey($key)) {
                Restore-TargetFromBaselineEntry -Entry $baseline.Entries[$key]
                $baseline.Entries.Remove($key)
                $modified = $true
                $restored++
            }
            elseif ($t.Type -eq "Registry" -and $t.ContainsKey("RevertAction")) {
                $depth = if ($t.ContainsKey("CleanupAncestorDepth")) { [int]$t.CleanupAncestorDepth } else { 0 }
                if ($t.RevertAction -eq "RemoveValue") {
                    Remove-RegistryValueState -Path $t.Path -Name $t.Name
                    Remove-RegistryKeyIfEmpty -Path $t.Path -MaxAncestorDepth $depth
                    $restored++
                }
                elseif ($t.RevertAction -eq "SetValue" -and $t.ContainsKey("RevertValue")) {
                    $kind = if ($t.ContainsKey("ValueKind")) { $t.ValueKind } else { "DWord" }
                    Set-RegistryValueState -Path $t.Path -Name $t.Name -Value $t.RevertValue -ValueKind $kind
                    $restored++
                }
            }
            elseif ($t.Type -eq "Service" -and $t.ContainsKey("DefaultStartCode")) {
                Set-ServiceStartupState -Name $t.Name -StartCode ([int]$t.DefaultStartCode)
                $restored++
            }
        }

        $afterState = Get-TweakState -Tweak $Tweak -OsBuild $OsBuild
        $msg = if ($restored -gt 0) { "Reverted $restored target(s) to prior state." } else { "No recorded baseline or fallback revert action found." }
        Write-Log -Level Info -Message ("Revert '{0}': {1}" -f $Tweak.Id, $msg)
        return [PSCustomObject]@{ Success = ($restored -gt 0); State = $afterState; Message = $msg }
    }
    catch {
        Write-Log -Level Error -Message ("Revert '{0}' failed: {1}" -f $Tweak.Id, $_.Exception.Message)
        return [PSCustomObject]@{ Success = $false; State = (Get-TweakState -Tweak $Tweak -OsBuild $OsBuild); Message = $_.Exception.Message }
    }
    finally {
        if ($modified -and $null -ne $baseline) {
            Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
        }
    }
}

function Get-BaselineGroups {
    param([Parameter(Mandatory = $true)][hashtable]$Baseline)

    $groups = @{}
    foreach ($k in $Baseline.Entries.Keys) {
        $entry = $Baseline.Entries[$k]
        $gid   = if ($entry.ContainsKey("TweakId") -and -not [string]::IsNullOrEmpty($entry.TweakId)) { $entry.TweakId } else { $k }
        $gname = if ($entry.ContainsKey("TweakName") -and -not [string]::IsNullOrEmpty($entry.TweakName)) { $entry.TweakName } else { $k }
        if (-not $groups.ContainsKey($gid)) {
            $groups[$gid] = @{ Id = $gid; Name = $gname; Keys = New-Object System.Collections.Generic.List[string] }
        }
        $groups[$gid].Keys.Add($k)
    }

    return @($groups.Values | Sort-Object { $_.Name })
}

function Show-UndoMenu {
    while ($true) {
        Show-Banner
        $baseline      = Get-OptimizerBaseline
        $orderedGroups = Get-BaselineGroups -Baseline $baseline

        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "UNDO / RESTORE APPLIED TWEAKS" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner

        if ($orderedGroups.Count -eq 0) {
            Write-BoxRow -Text "No recorded changes in baseline yet." -TextColor DarkGray -InnerWidth $inner
            Write-BoxRow -Text ("Baseline path: {0}" -f $Script:BaselinePath) -TextColor DarkGray -InnerWidth $inner
        }
        else {
            $idx = 1
            foreach ($g in $orderedGroups) {
                $badge = "{0} target(s)" -f $g.Keys.Count
                Write-BoxRow -Text ("[{0}] {1}" -f $idx, $g.Name) -Badge $badge -BadgeColor Cyan -InnerWidth $inner
                $idx++
            }
            Write-BoxDivider -InnerWidth $inner
            Write-BoxRow -Text "[A] Restore ALL recorded changes" -TextColor Yellow -InnerWidth $inner
        }

        Write-BoxRow -Text "[R] Create System Restore Point" -TextColor Green -InnerWidth $inner
        Write-BoxRow -Text "[0] Return to Main Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        if ($choice -eq "0") { return }
        if ($choice -eq "R" -or $choice -eq "r") {
            New-SystemRestorePoint
            continue
        }

        if ($orderedGroups.Count -eq 0) { continue }

        if ($choice -eq "A" -or $choice -eq "a") {
            if (Confirm-Action "Restore ALL recorded changes to their pre-optimizer state?") {
                $okCount   = 0
                $failCount = 0
                foreach ($g in $orderedGroups) {
                    $tweakObj = if ($Script:Tweaks) { $Script:Tweaks | Where-Object { $_.Id -eq $g.Id } | Select-Object -First 1 } else { $null }
                    if ($tweakObj -and $tweakObj.ContainsKey("CustomRevert")) {
                        Save-OptimizerBaseline -Baseline $baseline
                        $res      = Invoke-TweakRevert -Tweak $tweakObj
                        $baseline = Get-OptimizerBaseline
                        if ($res.Success) { $okCount++ } else { $failCount++ }
                    }
                    else {
                        $groupFailed = $false
                        foreach ($ek in @($g.Keys)) {
                            if (-not $baseline.Entries.ContainsKey($ek)) { continue }
                            try {
                                Restore-TargetFromBaselineEntry -Entry $baseline.Entries[$ek]
                                $baseline.Entries.Remove($ek)
                            }
                            catch {
                                Write-Host ("  {0} Failed to restore {1}: {2}" -f $Script:GlyphCross, $ek, $_.Exception.Message) -ForegroundColor Red
                                $groupFailed = $true
                            }
                        }
                        if ($groupFailed) { $failCount++ } else { $okCount++ }
                    }
                }
                Save-OptimizerBaseline -Baseline $baseline
                Write-Host ("`n{0} Restored {1} tweak group(s). Failures: {2}" -f $Script:GlyphCheck, $okCount, $failCount) -ForegroundColor $(if ($failCount -eq 0) { "Green" } else { "Yellow" })
                Write-Host "  Note: Sign out or restart Explorer/Windows to see all changes take effect." -ForegroundColor Yellow
                Wait-KeyPress
            }
            continue
        }

        if ($choice -match "^\d+$") {
            $selIdx = [int]$choice
            if ($selIdx -ge 1 -and $selIdx -le $orderedGroups.Count) {
                $targetGroup = $orderedGroups[$selIdx - 1]
                if (Confirm-Action ("Restore '{0}' to its original pre-optimizer state?" -f $targetGroup.Name)) {
                    $tweakObj = if ($Script:Tweaks) { $Script:Tweaks | Where-Object { $_.Id -eq $targetGroup.Id } | Select-Object -First 1 } else { $null }
                    if ($tweakObj -and $tweakObj.ContainsKey("CustomRevert")) {
                        $res = Invoke-TweakRevert -Tweak $tweakObj
                        $col = if ($res.Success) { "Green" } else { "Red" }
                        Write-Host ("  {0}" -f $res.Message) -ForegroundColor $col
                    }
                    else {
                        $err = $false
                        foreach ($ek in @($targetGroup.Keys)) {
                            if (-not $baseline.Entries.ContainsKey($ek)) { continue }
                            try {
                                Restore-TargetFromBaselineEntry -Entry $baseline.Entries[$ek]
                                $baseline.Entries.Remove($ek)
                            }
                            catch {
                                Write-Host ("  {0} Failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
                                $err = $true
                            }
                        }
                        Save-OptimizerBaseline -Baseline $baseline
                        if (-not $err) {
                            Write-Host ("  {0} '{1}' restored successfully!" -f $Script:GlyphCheck, $targetGroup.Name) -ForegroundColor Green
                        }
                    }
                    Wait-KeyPress
                }
                continue
            }
        }

        Write-Host "Invalid selection. Please try again." -ForegroundColor Red
        Start-Sleep -Seconds 1
    }
}
#endregion 03-state-engine.ps1

#region 04-maintenance.ps1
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
#endregion 04-maintenance.ps1

#region 05-cleanup.ps1
# ==============================================================================
# 05-cleanup.ps1 - Safe, Deduplicated & Junction-Guarded File Cleanup
# ==============================================================================

function Resolve-UniquePaths {
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [AllowNull()]
        [string[]]$Paths
    )

    $seen   = New-Object System.Collections.Generic.HashSet[string]([System.StringComparer]::OrdinalIgnoreCase)
    $result = New-Object System.Collections.Generic.List[string]

    foreach ($raw in $Paths) {
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }

        $expanded = [System.Environment]::ExpandEnvironmentVariables($raw.Trim())
        if ([string]::IsNullOrWhiteSpace($expanded)) { continue }

        try {
            $full = [System.IO.Path]::GetFullPath($expanded).TrimEnd("\", "/")
        }
        catch {
            $full = $expanded.TrimEnd("\", "/")
        }

        if ($seen.Add($full)) {
            $result.Add($full)
        }
    }

    return @($result.ToArray())
}

function Test-IsReparsePoint {
    param(
        [Parameter(Mandatory = $true)]
        [System.IO.FileSystemInfo]$Item
    )

    return [bool](($Item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0)
}

function Get-SafeDirectoryEntries {
    param(
        [Parameter(Mandatory = $true)]
        [string]$RootPath
    )

    # Iterative traversal that NEVER descends into junctions/symlinks (ReparsePoints),
    # avoiding PowerShell 5.1 Remove-Item/Get-ChildItem -Recurse junction-following hazards.
    $files = New-Object System.Collections.Generic.List[System.IO.FileInfo]
    $dirs  = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]

    if (-not (Test-Path -LiteralPath $RootPath -ErrorAction SilentlyContinue)) {
        return [PSCustomObject]@{ Files = @(); Directories = @(); SkippedReparsePoints = 0 }
    }

    $rootInfo = Get-Item -LiteralPath $RootPath -Force -ErrorAction SilentlyContinue
    if (-not $rootInfo -or -not ($rootInfo -is [System.IO.DirectoryInfo]) -or (Test-IsReparsePoint -Item $rootInfo)) {
        $skipped = if ($rootInfo -and (Test-IsReparsePoint -Item $rootInfo)) { 1 } else { 0 }
        return [PSCustomObject]@{ Files = @(); Directories = @(); SkippedReparsePoints = $skipped }
    }

    $stack = New-Object System.Collections.Generic.Stack[System.IO.DirectoryInfo]
    $stack.Push($rootInfo)
    $skippedReparse = 0

    while ($stack.Count -gt 0) {
        $current = $stack.Pop()
        $children = @()
        try {
            $children = $current.GetFileSystemInfos()
        }
        catch {
            continue
        }

        foreach ($child in $children) {
            if (Test-IsReparsePoint -Item $child) {
                $skippedReparse++
                continue
            }

            if ($child -is [System.IO.DirectoryInfo]) {
                $dirs.Add($child)
                $stack.Push($child)
            }
            elseif ($child -is [System.IO.FileInfo]) {
                $files.Add($child)
            }
        }
    }

    return [PSCustomObject]@{
        Files                = @($files.ToArray())
        Directories          = @($dirs.ToArray())
        SkippedReparsePoints = $skippedReparse
    }
}

function Get-CleanupCategories {
    $sysDrive = if ($env:SystemDrive)  { $env:SystemDrive }  else { "C:" }
    $winDir   = if ($env:WINDIR)       { $env:WINDIR }       else { "$sysDrive\Windows" }
    $localApp = if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { "" }
    $progData = if ($env:ProgramData)  { $env:ProgramData }  else { "$sysDrive\ProgramData" }
    $userTemp = if ($env:TEMP)         { $env:TEMP }         else { "" }

    # Intentionally excludes:
    # - Prefetch & GPU shader caches (DXCache/GLCache) to prevent boot/game stutter
    # - Broad %USERPROFILE% *.log/*.bak/*.old wildcards to protect user data
    # - Windows.old / $WINDOWS.~BT (TrustedInstaller ACLs -> use Windows cleanmgr GUI instead)
    return @(
        @{
            Id            = "temp"
            Name          = "User & System Temp + Crash Dumps"
            SafeDefault   = $true
            IsRecycleBin  = $false
            PauseServices = @()
            Warning       = ""
            Paths         = Resolve-UniquePaths -Paths @(
                $userTemp,
                $(if ($localApp) { Join-Path $localApp "Temp" } else { "" }),
                (Join-Path $winDir "Temp"),
                $(if ($localApp) { Join-Path $localApp "CrashDumps" } else { "" }),
                (Join-Path $progData "Microsoft\Windows\WER"),
                $(if ($localApp) { Join-Path $localApp "Microsoft\Windows\INetCache" } else { "" })
            )
        },
        @{
            Id            = "winupdate"
            Name          = "Windows Update & Delivery Optimization Cache"
            SafeDefault   = $true
            IsRecycleBin  = $false
            PauseServices = @("wuauserv", "bits")
            Warning       = "Temporarily pauses Windows Update service during cleanup."
            Paths         = Resolve-UniquePaths -Paths @(
                (Join-Path $winDir "SoftwareDistribution\Download"),
                (Join-Path $progData "Microsoft\Windows\DeliveryOptimization\Cache")
            )
        },
        @{
            Id            = "recycle"
            Name          = "Empty Recycle Bin"
            SafeDefault   = $true
            IsRecycleBin  = $true
            PauseServices = @()
            Warning       = "Permanently deletes items currently in the Recycle Bin."
            Paths         = @()
        },
        @{
            Id            = "browsers"
            Name          = "Browser Caches (Edge, Chrome, Brave, Firefox)"
            SafeDefault   = $false
            IsRecycleBin  = $false
            PauseServices = @()
            Warning       = "Close open browsers first; cookies and logins are preserved."
            Paths         = Resolve-UniquePaths -Paths @(
                $(if ($localApp) { Join-Path $localApp "Microsoft\Edge\User Data\Default\Cache\Cache_Data" } else { "" }),
                $(if ($localApp) { Join-Path $localApp "Google\Chrome\User Data\Default\Cache\Cache_Data" } else { "" }),
                $(if ($localApp) { Join-Path $localApp "BraveSoftware\Brave-Browser\User Data\Default\Cache\Cache_Data" } else { "" }),
                $(if ($localApp) { Join-Path $localApp "Mozilla\Firefox\Profiles" } else { "" })
            )
            FirefoxMode   = $true
        },
        @{
            Id            = "nvidia_dl"
            Name          = "NVIDIA Driver Installer Cache"
            SafeDefault   = $false
            IsRecycleBin  = $false
            PauseServices = @()
            Warning       = "Removes downloaded NVIDIA installer archives (keeps active GPU shader caches untouched)."
            Paths         = Resolve-UniquePaths -Paths @(
                (Join-Path $progData "NVIDIA Corporation\Downloader")
            )
        }
    )
}

function Format-ByteSize {
    param([int64]$Bytes)

    if ($Bytes -ge 1GB) { return ("{0:N2} GB" -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ("{0:N2} MB" -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ("{0:N1} KB" -f ($Bytes / 1KB)) }
    return ("{0} B" -f $Bytes)
}

function Resolve-CategoryScanPaths {
    param([Parameter(Mandatory = $true)][hashtable]$Category)

    $targets = New-Object System.Collections.Generic.List[string]
    foreach ($p in @($Category.Paths)) {
        if (-not (Test-Path -LiteralPath $p -ErrorAction SilentlyContinue)) { continue }

        if ($Category.ContainsKey("FirefoxMode") -and $Category.FirefoxMode -and $p -like "*Mozilla\Firefox\Profiles") {
            $profiles = Get-ChildItem -LiteralPath $p -Directory -ErrorAction SilentlyContinue
            foreach ($prof in $profiles) {
                if (Test-IsReparsePoint -Item $prof) { continue }
                $cache2 = Join-Path $prof.FullName "cache2"
                if (Test-Path -LiteralPath $cache2 -ErrorAction SilentlyContinue) {
                    $targets.Add($cache2)
                }
            }
        }
        else {
            $targets.Add($p)
        }
    }

    return Resolve-UniquePaths -Paths @($targets.ToArray())
}

function Measure-CleanupCategory {
    param([Parameter(Mandatory = $true)][hashtable]$Category)

    if ($Category.IsRecycleBin) {
        return [PSCustomObject]@{
            FileCount     = 0
            TotalBytes    = [int64]0
            ExistingPaths = @()
            DisplaySize   = "System Managed"
        }
    }

    $scanPaths  = Resolve-CategoryScanPaths -Category $Category
    $fileCount  = 0
    $totalBytes = [int64]0

    foreach ($p in $scanPaths) {
        $entries = Get-SafeDirectoryEntries -RootPath $p
        foreach ($f in $entries.Files) {
            $fileCount++
            $totalBytes += $f.Length
        }
    }

    return [PSCustomObject]@{
        FileCount     = $fileCount
        TotalBytes    = $totalBytes
        ExistingPaths = $scanPaths
        DisplaySize   = (Format-ByteSize -Bytes $totalBytes)
    }
}

function Clear-PathContentsSafely {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Paths
    )

    $deletedFiles   = 0
    $reclaimed      = [int64]0
    $skippedFiles   = 0
    $skippedReparse = 0

    foreach ($root in $Paths) {
        if (-not (Test-Path -LiteralPath $root -ErrorAction SilentlyContinue)) { continue }

        $entries = Get-SafeDirectoryEntries -RootPath $root
        $skippedReparse += $entries.SkippedReparsePoints

        # Delete regular files first so reclaimed bytes reflect ONLY files actually deleted
        foreach ($file in $entries.Files) {
            $size = $file.Length
            try {
                Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
                $deletedFiles++
                $reclaimed += $size
            }
            catch {
                $skippedFiles++
            }
        }

        # Remove empty non-reparse subdirectories bottom-up without removing the root folder
        $sortedDirs = @($entries.Directories | Sort-Object { $_.FullName.Length } -Descending)
        foreach ($dir in $sortedDirs) {
            try {
                if (Test-IsReparsePoint -Item $dir) { continue }
                $remaining = @($dir.GetFileSystemInfos())
                if ($remaining.Count -eq 0) {
                    Remove-Item -LiteralPath $dir.FullName -Force -ErrorAction Stop
                }
            }
            catch {
                $null = $_
            }
        }
    }

    $essentialInputs = @()
    if ($env:TEMP)   { $essentialInputs += $env:TEMP }
    if ($env:WINDIR) { $essentialInputs += (Join-Path $env:WINDIR "Temp") }
    foreach ($essential in Resolve-UniquePaths -Paths $essentialInputs) {
        if (-not (Test-Path -LiteralPath $essential -ErrorAction SilentlyContinue)) {
            New-Item -Path $essential -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
        }
    }

    return [PSCustomObject]@{
        DeletedFiles         = $deletedFiles
        ReclaimedBytes       = $reclaimed
        SkippedFiles         = $skippedFiles
        SkippedReparsePoints = $skippedReparse
    }
}

function Invoke-FileCleanup {
    Show-Banner
    Write-Host "Analyzing cleanup categories (deduplicated, junction-guarded)..." -ForegroundColor Yellow

    $categories  = Get-CleanupCategories
    $measured    = @()
    $safeIndices = @()

    for ($i = 0; $i -lt $categories.Count; $i++) {
        $cat  = $categories[$i]
        $stat = Measure-CleanupCategory -Category $cat
        $measured += [PSCustomObject]@{
            Index    = ($i + 1)
            Category = $cat
            Stats    = $stat
        }
        if ($cat.SafeDefault) {
            $safeIndices += ($i + 1)
        }
    }

    Show-Banner
    $inner = Get-MenuInnerWidth
    Write-BoxTop -InnerWidth $inner
    Write-BoxTitle -Title "SAFE FILE CLEANUP" -InnerWidth $inner
    Write-BoxDivider -InnerWidth $inner

    foreach ($row in $measured) {
        $tag       = if ($row.Category.SafeDefault) { "[Safe]" } else { "[Optional]" }
        $tagColor  = if ($row.Category.SafeDefault) { "Green" } else { "Yellow" }
        $badgeText = "{0} {1}" -f $tag, $row.Stats.DisplaySize
        Write-BoxRow -Text ("[{0}] {1}" -f $row.Index, $row.Category.Name) -Badge $badgeText -BadgeColor $tagColor -InnerWidth $inner
    }

    Write-BoxDivider -InnerWidth $inner
    Write-BoxRow -Text "[W] Open Windows Disk Cleanup GUI (for Windows.old / TrustedInstaller files)" -TextColor Cyan -InnerWidth $inner
    Write-BoxRow -Text "Enter numbers (e.g. 1,2), 'safe' (1-3), 'all', 'W', or '0' to cancel" -TextColor DarkGray -InnerWidth $inner
    Write-BoxRow -Text "Protected: Prefetch, GPU Shaders, Junctions, Windows.old & user .log/.bak files." -TextColor DarkCyan -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner
    Write-Host ""

    $rawInput = (Read-Host "Select categories to clean").Trim()
    if ($rawInput -eq "W" -or $rawInput -eq "w") {
        if (Get-Command -Name "cleanmgr.exe" -ErrorAction SilentlyContinue) {
            Write-Host "Launching Windows Disk Cleanup (cleanmgr.exe)..." -ForegroundColor Cyan
            Start-Process -FilePath "cleanmgr.exe"
        }
        else {
            Write-Host ("{0} cleanmgr.exe is not available on this Windows edition." -f $Script:GlyphWarn) -ForegroundColor Yellow
        }
        Wait-KeyPress
        return
    }

    $selection = Read-MultiSelection -InputText $rawInput -MaxIndex $measured.Count -SafeIndices $safeIndices
    if ($selection.Cancelled -or $selection.Indices.Count -eq 0) {
        Write-Host "Cleanup cancelled." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    $chosenRows = @($selection.Indices | ForEach-Object { $measured[$_ - 1] })
    Write-Host "`nSelected categories:" -ForegroundColor Cyan
    foreach ($r in $chosenRows) {
        Write-Host ("  {0} {1} ({2})" -f $Script:GlyphBullet, $r.Category.Name, $r.Stats.DisplaySize) -ForegroundColor White
        if ($r.Category.Warning) {
            Write-Host ("      Note: {0}" -f $r.Category.Warning) -ForegroundColor Yellow
        }
    }

    Write-Host ""
    if (-not (Confirm-Action "Proceed with cleaning selected categories?")) {
        Write-Host "Cleanup cancelled." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    $totalDeleted   = 0
    $totalSkipped   = 0
    $totalReparse   = 0
    $totalReclaimed = [int64]0

    foreach ($r in $chosenRows) {
        $cat = $r.Category
        Write-Host ("`nCleaning: {0}..." -f $cat.Name) -ForegroundColor Cyan

        if ($cat.IsRecycleBin) {
            try {
                Clear-RecycleBin -Force -ErrorAction Stop
                Write-Host ("  {0} Recycle Bin emptied." -f $Script:GlyphCheck) -ForegroundColor Green
            }
            catch {
                Write-Host ("  {0} Recycle Bin cleanup skipped: {1}" -f $Script:GlyphWarn, $_.Exception.Message) -ForegroundColor Yellow
            }
            continue
        }

        $stoppedServices = @()
        try {
            foreach ($svcName in @($cat.PauseServices)) {
                $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
                if ($svc -and $svc.Status -eq "Running") {
                    Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
                    $stoppedServices += $svcName
                }
            }

            $res = Clear-PathContentsSafely -Paths $r.Stats.ExistingPaths
            $totalDeleted   += $res.DeletedFiles
            $totalSkipped   += $res.SkippedFiles
            $totalReparse   += $res.SkippedReparsePoints
            $totalReclaimed += $res.ReclaimedBytes

            Write-Host ("  {0} Removed {1} files ({2} reclaimed; {3} locked, {4} junctions skipped)." -f `
                $Script:GlyphCheck, $res.DeletedFiles, (Format-ByteSize -Bytes $res.ReclaimedBytes), $res.SkippedFiles, $res.SkippedReparsePoints) -ForegroundColor Green
        }
        finally {
            foreach ($svcName in $stoppedServices) {
                Start-Service -Name $svcName -ErrorAction SilentlyContinue
            }
        }
    }

    $reclaimedText = Format-ByteSize -Bytes $totalReclaimed
    Write-Host ("`n{0} Cleanup complete! Deleted {1} files, reclaimed {2} ({3} locked, {4} junctions skipped)." -f $Script:GlyphCheck, $totalDeleted, $reclaimedText, $totalSkipped, $totalReparse) -ForegroundColor Green
    Write-Log -Level Success -Message ("File cleanup completed: {0} files deleted, {1} reclaimed, {2} locked, {3} junctions skipped" -f $totalDeleted, $reclaimedText, $totalSkipped, $totalReparse)
    $Script:SystemInfo = Get-SystemInfoSummary
    Wait-KeyPress
}
#endregion 05-cleanup.ps1

#region 06-tweaks.ps1
# ==============================================================================
# 06-tweaks.ps1 - Hardened Tweaks, Win11 Essentials, DNS Baseline & System Tools
# ==============================================================================

$Script:UltimatePowerTemplateGuid = "e9a42b02-d5df-448d-aa00-03f14749eb61"
$Script:BalancedPowerPlanGuid     = "381b4222-f694-41f0-9685-ff5bb260df2e"

function Test-IsVirtualOrVpnAdapter {
    param(
        [Parameter(Mandatory = $true)]
        $Adapter
    )

    if ($Adapter.PSObject.Properties["Virtual"] -and [bool]$Adapter.Virtual) {
        return $true
    }

    $pattern = "Virtual|Hyper-V|vEthernet|TAP|TUN|VPN|WireGuard|Tailscale|ZeroTier|Loopback|WSL|VMware|VirtualBox|Bluetooth|Npcap|OpenVPN|Wintun|AnyConnect|Fortinet|Hamachi|Radmin|KM-TEST"
    $desc    = if ($Adapter.PSObject.Properties["InterfaceDescription"]) { [string]$Adapter.InterfaceDescription } else { "" }
    $name    = if ($Adapter.PSObject.Properties["Name"]) { [string]$Adapter.Name } else { "" }

    if ($desc -match $pattern -or $name -match $pattern) {
        return $true
    }
    return $false
}

function Get-PhysicalActiveAdapters {
    try {
        $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object {
            $_.Status -eq "Up" -and
            -not [string]::IsNullOrWhiteSpace($_.InterfaceGuid) -and
            -not (Test-IsVirtualOrVpnAdapter -Adapter $_)
        })
        return $adapters
    }
    catch {
        return @()
    }
}

function Get-ActiveNetworkInterfaceGuids {
    $adapters = @(Get-PhysicalActiveAdapters)
    return @($adapters | ForEach-Object { $_.InterfaceGuid })
}

function Get-StaticIpAdapters {
    $staticList = @()
    try {
        $ifaces = @(Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop | Where-Object { $_.Dhcp -eq "Disabled" -and $_.ConnectionState -eq "Connected" })
        foreach ($ifc in $ifaces) {
            if ($ifc.InterfaceAlias -notmatch "Loopback") {
                $staticList += $ifc.InterfaceAlias
            }
        }
    }
    catch {
        $null = $_
    }
    return @($staticList | Sort-Object -Unique)
}

function Get-PowerPlanGuidFromText {
    param([string]$Text)

    if ([string]::IsNullOrWhiteSpace($Text)) { return $null }
    if ($Text -match "([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})") {
        return $Matches[1].ToLowerInvariant()
    }
    return $null
}

function Get-AllPowerPlanGuids {
    $guids = New-Object System.Collections.Generic.List[string]
    try {
        $lines = @(powercfg /list 2>$null)
        foreach ($line in $lines) {
            $g = Get-PowerPlanGuidFromText -Text $line
            if ($g -and -not $guids.Contains($g)) {
                $guids.Add($g)
            }
        }
    }
    catch {
        $null = $_
    }
    return @($guids.ToArray())
}

function Get-ActivePowerPlanGuid {
    try {
        $out = (powercfg /getactivescheme 2>$null) -join " "
        return (Get-PowerPlanGuidFromText -Text $out)
    }
    catch {
        return $null
    }
}

function Get-SavedUltimatePowerPlanGuid {
    param([string]$BaselinePath = $Script:BaselinePath)

    $allGuids = @(Get-AllPowerPlanGuids)
    $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath
    $bKey     = "custom|perf.ultimate_power"

    # Locale-independent lookup: check persisted GUID in baseline first, then built-in template GUID
    if ($baseline.Entries.ContainsKey($bKey) -and $baseline.Entries[$bKey].ContainsKey("UltimatePlanGuid")) {
        $saved = [string]$baseline.Entries[$bKey].UltimatePlanGuid
        if (-not [string]::IsNullOrWhiteSpace($saved) -and ($allGuids -contains $saved.ToLowerInvariant())) {
            return $saved.ToLowerInvariant()
        }
    }

    if ($allGuids -contains $Script:UltimatePowerTemplateGuid) {
        return $Script:UltimatePowerTemplateGuid
    }

    return $null
}

function Get-NetworkLatencyTargets {
    $targets = @(
        @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile"; Name = "NetworkThrottlingIndex"; Value = 0xffffffff; ValueKind = "DWord" },
        @{ Type = "Registry"; Path = "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters"; Name = "MaxNegativeCacheTtl"; Value = 5; ValueKind = "DWord" }
    )
    foreach ($guid in @(Get-ActiveNetworkInterfaceGuids)) {
        $ifacePath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$guid"
        $targets += @{ Type = "Registry"; Path = $ifacePath; Name = "TcpAckFrequency"; Value = 1; ValueKind = "DWord" }
        $targets += @{ Type = "Registry"; Path = $ifacePath; Name = "TCPNoDelay";      Value = 1; ValueKind = "DWord" }
    }
    return $targets
}

function Get-DnsPresetCatalog {
    return @(
        @{ Id = "adguard";     Name = "AdGuard DNS (Ad & Tracker Blocking)"; Servers = @("94.140.14.14", "94.140.15.15") },
        @{ Id = "cloudflare";  Name = "Cloudflare DNS (Fast & Private)";     Servers = @("1.1.1.1", "1.0.0.1") },
        @{ Id = "cf-security"; Name = "Cloudflare Security (Malware Block)"; Servers = @("1.1.1.2", "1.0.0.2") },
        @{ Id = "quad9";       Name = "Quad9 DNS (Malware & Privacy)";       Servers = @("9.9.9.9", "149.112.112.112") },
        @{ Id = "google";      Name = "Google Public DNS";                   Servers = @("8.8.8.8", "8.8.4.4") }
    )
}

function Get-BloatwareCatalog {
    return @(
        @{ Name = "Microsoft.3DBuilder";                    DisplayName = "3D Builder";                  Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.BingNews";                     DisplayName = "Bing News";                   Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.BingWeather";                  DisplayName = "Bing Weather";                Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.GetHelp";                      DisplayName = "Get Help";                    Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.Getstarted";                   DisplayName = "Windows Tips";                Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.MicrosoftSolitaireCollection"; DisplayName = "Solitaire Collection";        Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.People";                       DisplayName = "People";                      Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.SkypeApp";                     DisplayName = "Skype";                       Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.WindowsFeedbackHub";           DisplayName = "Feedback Hub";                Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.ZuneMusic";                    DisplayName = "Groove / Legacy Music";       Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.ZuneVideo";                    DisplayName = "Movies & TV";                 Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "king.com.CandyCrushSaga";                DisplayName = "Candy Crush Saga";            Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "king.com.CandyCrushSodaSaga";            DisplayName = "Candy Crush Soda";            Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Clipchamp.Clipchamp";                    DisplayName = "Clipchamp";                   Group = "Bloatware"; SafeDefault = $true },
        @{ Name = "Microsoft.Copilot";                      DisplayName = "Microsoft Copilot App (24H2)"; Group = "Optional"; SafeDefault = $false },
        @{ Name = "Microsoft.Xbox.TCUI";                    DisplayName = "Xbox TCUI (Game Pass)";       Group = "Xbox";      SafeDefault = $false },
        @{ Name = "Microsoft.XboxApp";                      DisplayName = "Xbox Console Companion";      Group = "Xbox";      SafeDefault = $false },
        @{ Name = "Microsoft.XboxGameOverlay";              DisplayName = "Xbox Game Overlay";           Group = "Xbox";      SafeDefault = $false },
        @{ Name = "Microsoft.XboxSpeechToTextOverlay";      DisplayName = "Xbox Speech Overlay";         Group = "Xbox";      SafeDefault = $false }
    )
}

function Get-ServicesCatalog {
    return @(
        @{ Name = "Fax";                                      DisplayName = "Fax Service";                       Group = "Legacy"; SafeDefault = $true;  DefaultStartCode = 3 },
        @{ Name = "RemoteRegistry";                           DisplayName = "Remote Registry";                   Group = "Legacy"; SafeDefault = $true;  DefaultStartCode = 4 },
        @{ Name = "WMPNetworkSvc";                            DisplayName = "WMP Network Sharing";               Group = "Legacy"; SafeDefault = $true;  DefaultStartCode = 3 },
        @{ Name = "diagnosticshub.standardcollector.service"; DisplayName = "Diagnostics Hub Collector";         Group = "Legacy"; SafeDefault = $true;  DefaultStartCode = 3 },
        @{ Name = "XblAuthManager";                           DisplayName = "Xbox Live Auth (Game Pass)";        Group = "Xbox";   SafeDefault = $false; DefaultStartCode = 3 },
        @{ Name = "XblGameSave";                              DisplayName = "Xbox Live Game Save (Game Pass)";   Group = "Xbox";   SafeDefault = $false; DefaultStartCode = 3 },
        @{ Name = "XboxGipSvc";                               DisplayName = "Xbox Accessory Mgmt (Controllers)"; Group = "Xbox";   SafeDefault = $false; DefaultStartCode = 3 },
        @{ Name = "XboxNetApiSvc";                            DisplayName = "Xbox Live Networking (Game Pass)";  Group = "Xbox";   SafeDefault = $false; DefaultStartCode = 3 }
    )
}

$Script:Tweaks = @(
    # --- Privacy & Win11 Essentials ---
    @{
        Id          = "privacy.telemetry"
        Name        = "Disable Windows Telemetry"
        Category    = "Privacy"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Sets AllowTelemetry policy to 0 and disables DiagTrack & dmwappushservice."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection"; Name = "AllowTelemetry"; Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Service";  Name = "DiagTrack";        TargetStartCode = 4; DefaultStartCode = 2 },
            @{ Type = "Service";  Name = "dmwappushservice"; TargetStartCode = 4; DefaultStartCode = 3 }
        )
    },
    @{
        Id          = "privacy.tracking"
        Name        = "Disable Activity, Ads, Tailored & Typing Data"
        Category    = "Privacy"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Disables Activity History, Advertising ID, Tailored Experiences, and Typing telemetry (does not touch Location/Find My Device)."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System";                 Name = "EnableActivityFeed";    Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System";                 Name = "PublishUserActivities"; Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\System";                 Name = "UploadUserActivities";  Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\AdvertisingInfo";  Name = "Enabled";               Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Privacy";          Name = "TailoredExperiencesWithDiagnosticDataEnabled"; Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Input\TIPC";                              Name = "Enabled";               Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 }
        )
    },
    @{
        Id          = "privacy.location"
        Name        = "Disable Windows Location Services (Policy)"
        Category    = "Privacy"
        Risk        = "Moderate"
        MinBuild    = 10240
        Description = "Disables system-wide Location policy. Caution: also disables Find My Device and automatic time-zone updates."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\LocationAndSensors"; Name = "DisableLocation"; Value = 1; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },
    @{
        Id          = "win11.copilot"
        Name        = "Disable Integrated Windows Copilot (Policy)"
        Category    = "Privacy"
        Risk        = "Safe"
        MinBuild    = 22621
        Description = "Sets official TurnOffWindowsCopilot policy (disables legacy/integrated Copilot; on 24H2+, also remove standalone Microsoft Copilot app via Bloatware Manager)."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot"; Name = "TurnOffWindowsCopilot"; Value = 1; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot"; Name = "TurnOffWindowsCopilot"; Value = 1; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },
    @{
        Id          = "win11.widgets"
        Name        = "Disable Widgets / News & Interests (Policy)"
        Category    = "Privacy"
        Risk        = "Safe"
        MinBuild    = 22000
        Description = "Disables the Windows 11 Widgets board and News feed via official Dsh policy."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Dsh"; Name = "AllowNewsAndInterests"; Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },
    @{
        Id          = "win11.ads"
        Name        = "Disable Start Menu Ads, Tips & Consumer Apps"
        Category    = "Privacy"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Stops Windows Consumer Experience auto-installs, Start suggestions, and lock-screen/tips ads."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent";                  Name = "DisableWindowsConsumerFeatures";  Value = 1; ValueKind = "DWord"; RevertAction = "RemoveValue" },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager";  Name = "SystemPaneSuggestionsEnabled";    Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager";  Name = "SubscribedContent-338388Enabled"; Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager";  Name = "SubscribedContent-338389Enabled"; Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\ContentDeliveryManager";  Name = "SoftLandingEnabled";              Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 }
        )
    },
    @{
        Id                   = "privacy.bing_search"
        Name                 = "Disable Bing Web Search in Start Menu"
        Category             = "Privacy"
        Risk                 = "Safe"
        MinBuild             = 10240
        NeedsExplorerRestart = $true
        Description          = "Keeps Start Menu search local by disabling web/Bing search suggestions."
        Targets              = @(
            @{ Type = "Registry"; Path = "HKCU:\Software\Policies\Microsoft\Windows\Explorer"; Name = "DisableSearchBoxSuggestions"; Value = 1; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },
    @{
        Id          = "win10.cortana"
        Name        = "Disable Cortana (Windows 10 Only)"
        Category    = "Privacy"
        Risk        = "Safe"
        MaxBuild    = 21999
        Description = "Disables Cortana via Windows Search policy on Windows 10 systems."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Search"; Name = "AllowCortana"; Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },

    # --- Performance & Power ---
    @{
        Id          = "perf.ultimate_power"
        Name        = "Enable & Activate Ultimate Performance Power Plan"
        Category    = "Performance"
        Risk        = "Moderate"
        MinBuild    = 17134
        Description = "Creates (locale-safe, deduplicated via saved GUID) and activates Ultimate Performance. Caution: increases battery drain on laptops."
        CustomTest  = {
            $ultGuid = Get-SavedUltimatePowerPlanGuid
            if (-not $ultGuid) { return "NotApplied" }
            $activeGuid = Get-ActivePowerPlanGuid
            if ($activeGuid -and $activeGuid -eq $ultGuid) { return "Applied" }
            return "NotApplied"
        }
        CustomApply = {
            param($BaselinePath)
            $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath
            $bKey     = "custom|perf.ultimate_power"

            $prevGuid = Get-ActivePowerPlanGuid
            $ultGuid  = Get-SavedUltimatePowerPlanGuid -BaselinePath $BaselinePath

            if (-not $ultGuid) {
                $dupOut  = (powercfg -duplicatescheme $Script:UltimatePowerTemplateGuid 2>&1) -join " "
                $ultGuid = Get-PowerPlanGuidFromText -Text $dupOut
            }

            if (-not $ultGuid) {
                return [PSCustomObject]@{ Success = $false; State = "NotApplied"; Message = "Ultimate Performance plan is unavailable on this hardware (e.g., Modern Standby S0)." }
            }

            # Write-ahead: persist both PreviousPlanGuid and UltimatePlanGuid BEFORE switching active scheme
            if (-not $baseline.Entries.ContainsKey($bKey)) {
                $baseline.Entries[$bKey] = @{
                    Type             = "Custom"
                    TweakId          = "perf.ultimate_power"
                    TweakName        = "Enable & Activate Ultimate Performance Power Plan"
                    PreviousPlanGuid = if ($prevGuid) { $prevGuid } else { $Script:BalancedPowerPlanGuid }
                    UltimatePlanGuid = $ultGuid
                    CapturedAt       = (Get-Date).ToString("o")
                }
                Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
            }
            elseif ([string]$baseline.Entries[$bKey].UltimatePlanGuid -ne $ultGuid) {
                $baseline.Entries[$bKey].UltimatePlanGuid = $ultGuid
                Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
            }

            powercfg /setactive $ultGuid 2>$null
            $nowActive = Get-ActivePowerPlanGuid
            $ok  = ($nowActive -eq $ultGuid)
            $msg = if ($ok) { "Ultimate Performance plan activated ($ultGuid)." } else { "Plan exists ($ultGuid) but could not be set active." }
            return [PSCustomObject]@{ Success = $ok; State = $(if ($ok) { "Applied" } else { "NotApplied" }); Message = $msg }
        }
        CustomRevert = {
            param($BaselinePath)
            $baseline   = Get-OptimizerBaseline -BaselinePath $BaselinePath
            $bKey       = "custom|perf.ultimate_power"
            $targetGuid = $Script:BalancedPowerPlanGuid

            if ($baseline.Entries.ContainsKey($bKey) -and $baseline.Entries[$bKey].PreviousPlanGuid) {
                $targetGuid = [string]$baseline.Entries[$bKey].PreviousPlanGuid
            }

            powercfg /setactive $targetGuid 2>$null
            $nowActive = Get-ActivePowerPlanGuid
            $ok = ($nowActive -eq $targetGuid)

            if ($ok -and $baseline.Entries.ContainsKey($bKey)) {
                $baseline.Entries.Remove($bKey)
                Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
            }
            return [PSCustomObject]@{ Success = $ok; State = $(if ($ok) { "NotApplied" } else { "Applied" }); Message = $(if ($ok) { "Restored previous power plan ($targetGuid)." } else { "Failed to restore power plan ($targetGuid)." }) }
        }
    },
    @{
        Id          = "perf.visual_effects"
        Name        = "Optimize Visual Effects for Performance"
        Category    = "Performance"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Disables window animations, fade effects, and menu show delay for snappier UI."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects"; Name = "VisualFXSetting";     Value = 2;   ValueKind = "DWord";  RevertAction = "SetValue"; RevertValue = 0 },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Desktop";                                              Name = "DragFullWindows";     Value = "0"; ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "1" },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Desktop";                                              Name = "MenuShowDelay";       Value = "0"; ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "400" },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Desktop\WindowMetrics";                                Name = "MinAnimate";          Value = "0"; ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "1" },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Desktop";                                              Name = "UserPreferencesMask"; Value = ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00)); ValueKind = "Binary"; Base64Value = "kBIDgBAAAAA=" }
        )
    },
    @{
        Id          = "perf.search_indexing"
        Name        = "Disable Windows Search Indexing (WSearch)"
        Category    = "Performance"
        Risk        = "Moderate"
        MinBuild    = 10240
        Description = "Stops background disk indexing (useful on HDDs or if you use Everything Search)."
        Targets     = @(
            @{ Type = "Service"; Name = "WSearch"; TargetStartCode = 4; DefaultStartCode = 2 }
        )
    },

    # --- Gaming ---
    @{
        Id          = "gaming.mode"
        Name        = "Gaming Mode, Raw Mouse Input & MMCSS Priority"
        Category    = "Gaming"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Enables Auto Game Mode, disables mouse acceleration (Enhance Pointer Precision), and raises MMCSS Games priority (preserves VRR/Auto HDR)."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKCU:\Software\Microsoft\GameBar";                                                       Name = "AutoGameModeEnabled"; Value = 1;      ValueKind = "DWord";  RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Mouse";                                                              Name = "MouseSpeed";          Value = "0";    ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "1" },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Mouse";                                                              Name = "MouseThreshold1";     Value = "0";    ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "6" },
            @{ Type = "Registry"; Path = "HKCU:\Control Panel\Mouse";                                                              Name = "MouseThreshold2";     Value = "0";    ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "10" },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Priority";            Value = 6;      ValueKind = "DWord";  RevertAction = "SetValue"; RevertValue = 2 },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile\Tasks\Games"; Name = "Scheduling Category"; Value = "High"; ValueKind = "String"; RevertAction = "SetValue"; RevertValue = "Medium" }
        )
    },
    @{
        Id          = "gaming.gamedvr"
        Name        = "Disable Xbox Game DVR / Background Recording"
        Category    = "Gaming"
        Risk        = "Safe"
        MinBuild    = 10240
        Description = "Disables background screen capture recording overhead while gaming."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKCU:\System\GameConfigStore";                            Name = "GameDVR_Enabled";   Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR"; Name = "AppCaptureEnabled"; Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR";       Name = "AllowGameDVR";      Value = 0; ValueKind = "DWord"; RevertAction = "RemoveValue" }
        )
    },
    @{
        Id          = "gaming.fso"
        Name        = "Disable Fullscreen Optimizations (Optional)"
        Category    = "Gaming"
        Risk        = "Moderate"
        MinBuild    = 10240
        Description = "Forces legacy exclusive fullscreen. Note: on Win11, keeping FSO ON is usually better for VRR/Auto HDR."
        Targets     = @(
            @{ Type = "Registry"; Path = "HKCU:\System\GameConfigStore"; Name = "GameDVR_FSEBehaviorMode";               Value = 2; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 0 },
            @{ Type = "Registry"; Path = "HKCU:\System\GameConfigStore"; Name = "GameDVR_DXGIHonorFSEWindowsCompatible"; Value = 1; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 0 }
        )
    },

    # --- File Explorer & Shell UX ---
    @{
        Id                   = "explorer.classic_menu"
        Name                 = "Classic Right-Click Context Menu (Windows 11)"
        Category             = "Explorer"
        Risk                 = "Safe"
        MinBuild             = 22000
        NeedsExplorerRestart = $true
        Description          = "Restores the full classic right-click context menu in File Explorer on Windows 11 (cleans empty parent CLSID key on revert)."
        Targets              = @(
            @{ Type = "Registry"; Path = "HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"; Name = "(Default)"; Value = ""; ValueKind = "String"; RevertAction = "RemoveValue"; CleanupAncestorDepth = 1 }
        )
    },
    @{
        Id                   = "explorer.power_user"
        Name                 = "Explorer Power-User Tweaks (Extensions + This PC)"
        Category             = "Explorer"
        Risk                 = "Safe"
        MinBuild             = 10240
        NeedsExplorerRestart = $true
        Description          = "Shows known file extensions (HideFileExt=0) and opens File Explorer directly to 'This PC' (LaunchTo=1)."
        Targets              = @(
            @{ Type = "Registry"; Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name = "HideFileExt"; Value = 0; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 1 },
            @{ Type = "Registry"; Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name = "LaunchTo";    Value = 1; ValueKind = "DWord"; RevertAction = "SetValue"; RevertValue = 2 }
        )
    },

    # --- Network ---
    @{
        Id          = "network.latency"
        Name        = "Network Latency Tweaks (Throttling Off + TCP NoDelay)"
        Category    = "Network"
        Risk        = "Moderate"
        MinBuild    = 10240
        Description = "Disables multimedia network throttling, reduces negative DNS cache TTL, and sets TcpAckFrequency/TCPNoDelay on active physical NICs (modern game impact varies)."
        CustomTest  = {
            $targets = @(Get-NetworkLatencyTargets)
            if ($targets.Count -eq 0) { return "NotApplied" }
            $matched = 0
            foreach ($bt in $targets) {
                $cur = Get-RegistryValueState -Path $bt.Path -Name $bt.Name
                if (Compare-RegistryTargetValue -CurrentState $cur -Target $bt) { $matched++ }
            }
            if ($matched -eq $targets.Count) { return "Applied" }
            if ($matched -gt 0) { return "Partial" }
            return "NotApplied"
        }
        CustomApply = {
            param($BaselinePath)
            $targets  = @(Get-NetworkLatencyTargets)
            $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath
            $dirty    = $false

            # Write-ahead: persist ALL baselines before modifying any key
            foreach ($t in $targets) {
                if (Save-TargetBaselineIfAbsent -Baseline $baseline -Target $t -TweakId "network.latency" -TweakName "Network Latency Tweaks (Throttling Off + TCP NoDelay)") {
                    $dirty = $true
                }
            }
            if ($dirty) { Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath }

            foreach ($t in $targets) {
                Set-RegistryValueState -Path $t.Path -Name $t.Name -Value $t.Value -ValueKind $t.ValueKind
            }

            $nicCount = @(Get-ActiveNetworkInterfaceGuids).Count
            $msg      = "Network latency tweaks applied across {0} active physical adapter(s)." -f $nicCount
            return [PSCustomObject]@{ Success = $true; State = "Applied"; Message = $msg }
        }
        CustomRevert = {
            param($BaselinePath)
            $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath
            $keys     = @($baseline.Entries.Keys | Where-Object { $baseline.Entries[$_].TweakId -eq "network.latency" })
            $count    = 0
            try {
                foreach ($k in $keys) {
                    Restore-TargetFromBaselineEntry -Entry $baseline.Entries[$k]
                    $baseline.Entries.Remove($k)
                    $count++
                }
            }
            finally {
                if ($count -gt 0) { Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath }
            }
            return [PSCustomObject]@{ Success = ($count -gt 0); State = "NotApplied"; Message = "Restored $count network registry value(s)." }
        }
    }
)

function Invoke-PreTweakRestorePointPrompt {
    if ($Script:RestorePointPrompted) { return }
    $Script:RestorePointPrompted = $true

    Write-Host "  Tip: Creating a Windows System Restore Point before your first tweak adds an extra safety net." -ForegroundColor DarkCyan
    if (Confirm-Action "  Create a System Restore Point now before applying this tweak?") {
        New-SystemRestorePoint -NoPause
        Write-Host ""
    }
}

function Restart-ExplorerPrompt {
    if (Confirm-Action "Restart Windows Explorer now to apply visual/shell changes?") {
        try {
            Stop-Process -Name "explorer" -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 500
            if (-not (Get-Process -Name "explorer" -ErrorAction SilentlyContinue)) {
                Start-Process -FilePath "explorer.exe"
            }
            Write-Host ("  {0} Explorer restarted." -f $Script:GlyphCheck) -ForegroundColor Green
        }
        catch {
            Write-Host ("  {0} Could not restart Explorer automatically: {1}" -f $Script:GlyphWarn, $_.Exception.Message) -ForegroundColor Yellow
        }
    }
}

function Show-CategoryTweakMenu {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Title,
        [Parameter(Mandatory = $true)]
        [string]$Category,
        [array]$ExtraActions = @()
    )

    while ($true) {
        Show-Banner
        $catTweaks = @($Script:Tweaks | Where-Object { $_.Category -eq $Category })
        $inner     = Get-MenuInnerWidth

        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title $Title -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner

        $idx = 1
        foreach ($tw in $catTweaks) {
            $state = Get-TweakState -Tweak $tw
            $badge = Format-StateBadge -State $state
            Write-BoxRow -Text ("[{0}] {1}" -f $idx, $tw.Name) -Badge $badge.Text -BadgeColor $badge.Color -InnerWidth $inner
            $idx++
        }

        if ($ExtraActions.Count -gt 0) {
            Write-BoxDivider -InnerWidth $inner
            foreach ($act in $ExtraActions) {
                Write-BoxRow -Text ("[{0}] {1}" -f $idx, $act.Label) -Badge "[Tool]" -BadgeColor Cyan -InnerWidth $inner
                $idx++
            }
        }

        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Back to Tweaks Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Select item to inspect / toggle").Trim()
        if ($choice -eq "0") { return }

        if ($choice -match "^\d+$") {
            $num = [int]$choice
            if ($num -ge 1 -and $num -le $catTweaks.Count) {
                $selected = $catTweaks[$num - 1]
                $curState = Get-TweakState -Tweak $selected
                $badge    = Format-StateBadge -State $curState

                Show-Banner
                Write-Host ("  Tweak:       {0}" -f $selected.Name) -ForegroundColor Cyan
                Write-Host ("  Status:      {0}  |  Risk: {1}" -f $badge.Text, $selected.Risk) -ForegroundColor $badge.Color
                Write-Host ("  Description: {0}" -f $selected.Description) -ForegroundColor Gray
                Write-Host ""

                if ($curState -eq "Unsupported") {
                    Write-Host ("  {0} This tweak does not apply to your Windows build." -f $Script:GlyphWarn) -ForegroundColor Yellow
                    Wait-KeyPress
                    continue
                }

                if ($curState -eq "Partial") {
                    Write-Host "  This tweak is partially applied on this system." -ForegroundColor Yellow
                    Write-Host "  [1] Apply remaining targets (baseline saved write-ahead)" -ForegroundColor White
                    Write-Host "  [2] Revert recorded targets to original baseline" -ForegroundColor White
                    Write-Host "  [0] Cancel" -ForegroundColor DarkGray
                    Write-Host ""
                    $subChoice = (Read-Host "Choose action").Trim()
                    if ($subChoice -eq "1") {
                        Invoke-PreTweakRestorePointPrompt
                        $res = Invoke-TweakApply -Tweak $selected
                        $col = if ($res.Success) { "Green" } else { "Red" }
                        Write-Host ("`n  {0} {1}" -f $(if ($res.Success) { $Script:GlyphCheck } else { $Script:GlyphCross }), $res.Message) -ForegroundColor $col
                        if ($res.Success -and $selected.NeedsExplorerRestart) { Restart-ExplorerPrompt }
                        Wait-KeyPress
                    }
                    elseif ($subChoice -eq "2") {
                        $res = Invoke-TweakRevert -Tweak $selected
                        $col = if ($res.Success) { "Green" } else { "Red" }
                        Write-Host ("`n  {0} {1}" -f $(if ($res.Success) { $Script:GlyphCheck } else { $Script:GlyphCross }), $res.Message) -ForegroundColor $col
                        if ($res.Success -and $selected.NeedsExplorerRestart) { Restart-ExplorerPrompt }
                        Wait-KeyPress
                    }
                }
                elseif ($curState -eq "Applied") {
                    if (Confirm-Action "This tweak is currently [ON]. Revert it back to original state?") {
                        $res = Invoke-TweakRevert -Tweak $selected
                        $col = if ($res.Success) { "Green" } else { "Red" }
                        Write-Host ("`n  {0} {1}" -f $(if ($res.Success) { $Script:GlyphCheck } else { $Script:GlyphCross }), $res.Message) -ForegroundColor $col
                        if ($res.Success -and $selected.NeedsExplorerRestart) { Restart-ExplorerPrompt }
                        Wait-KeyPress
                    }
                }
                else {
                    if (Confirm-Action "Apply this tweak (original state will be saved write-ahead to baseline.json)?") {
                        Invoke-PreTweakRestorePointPrompt
                        $res = Invoke-TweakApply -Tweak $selected
                        $col = if ($res.Success) { "Green" } else { "Red" }
                        Write-Host ("`n  {0} {1}" -f $(if ($res.Success) { $Script:GlyphCheck } else { $Script:GlyphCross }), $res.Message) -ForegroundColor $col
                        if ($res.Success -and $selected.NeedsExplorerRestart) { Restart-ExplorerPrompt }
                        Wait-KeyPress
                    }
                }
                continue
            }

            $extraOffset = $num - $catTweaks.Count
            if ($extraOffset -ge 1 -and $extraOffset -le $ExtraActions.Count) {
                & $ExtraActions[$extraOffset - 1].Action
                continue
            }
        }

        Write-Host "Invalid selection. Please try again." -ForegroundColor Red
        Start-Sleep -Seconds 1
    }
}

function Show-VirtualMemoryTool {
    Show-Banner
    Write-Host "Virtual Memory (Pagefile) Inspector & Safe Reset" -ForegroundColor Yellow
    Write-Host "  Microsoft recommends keeping Windows System Managed (Automatic) pagefile sizing." -ForegroundColor DarkGray
    Write-Host ""

    try {
        $os      = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        $cs      = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
        $usages  = @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction SilentlyContinue)
        $totalGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)

        Write-Host ("  Installed RAM:  {0} GB" -f $totalGB) -ForegroundColor Cyan
        Write-Host ("  Pagefile Mode:  {0}" -f $(if ($cs.AutomaticManagedPagefile) { "System Managed (Recommended)" } else { "Custom / Manual" })) -ForegroundColor $(if ($cs.AutomaticManagedPagefile) { "Green" } else { "Yellow" })

        if ($usages.Count -gt 0) {
            Write-Host "`n  Active Pagefiles:" -ForegroundColor Cyan
            foreach ($pf in $usages) {
                Write-Host ("    {0} {1} - Allocated: {2} MB, Current Usage: {3} MB, Peak: {4} MB" -f `
                    $Script:GlyphBullet, $pf.Name, $pf.AllocatedBaseSize, $pf.CurrentUsage, $pf.PeakUsage) -ForegroundColor DarkGray
            }
        }

        Write-Host ""
        if ($cs.AutomaticManagedPagefile) {
            Write-Host ("  {0} Your system is already using Microsoft's recommended Automatic pagefile management." -f $Script:GlyphCheck) -ForegroundColor Green
        }
        else {
            if (Confirm-Action "Restore Windows System Managed (Automatic) pagefile sizing?") {
                $cs | Set-CimInstance -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop
                Write-Host ("`n{0} Restored System Managed (Automatic) pagefile. Restart required." -f $Script:GlyphCheck) -ForegroundColor Green
                Write-Log -Level Success -Message "Restored AutomaticManagedPagefile = true"
            }
        }
    }
    catch {
        Write-Host ("{0} Virtual memory check failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("Virtual memory check failed: {0}" -f $_.Exception.Message)
    }

    Wait-KeyPress
}

function Invoke-DiskOptimize {
    Show-Banner
    Write-Host "Disk Optimization (SSD TRIM / HDD Defrag)" -ForegroundColor Yellow
    Write-Host ""

    try {
        $volumes = @(Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter -and $_.DriveType -eq "Fixed" })
        foreach ($vol in $volumes) {
            $part      = Get-Partition -DriveLetter $vol.DriveLetter -ErrorAction SilentlyContinue | Select-Object -First 1
            $disk      = if ($part) { Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq $part.DiskNumber } | Select-Object -First 1 } else { $null }
            $mediaType = if ($disk) { $disk.MediaType } else { "Unknown" }

            Write-Host ("  Drive {0}: ({1})" -f $vol.DriveLetter, $mediaType) -ForegroundColor Cyan
            if ($mediaType -eq "SSD") {
                Optimize-Volume -DriveLetter $vol.DriveLetter -ReTrim -Verbose:$false -ErrorAction Stop
                Write-Host ("    {0} TRIM completed." -f $Script:GlyphCheck) -ForegroundColor Green
            }
            elseif ($mediaType -eq "HDD") {
                Optimize-Volume -DriveLetter $vol.DriveLetter -Defrag -Verbose:$false -ErrorAction Stop
                Write-Host ("    {0} Defragmentation completed." -f $Script:GlyphCheck) -ForegroundColor Green
            }
            else {
                Optimize-Volume -DriveLetter $vol.DriveLetter -Verbose:$false -ErrorAction SilentlyContinue
                Write-Host ("    {0} Optimization completed." -f $Script:GlyphCheck) -ForegroundColor Green
            }
        }
        Write-Host ("`n{0} All fixed volumes optimized!" -f $Script:GlyphCheck) -ForegroundColor Green
    }
    catch {
        Write-Host ("{0} Disk optimization failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Invoke-ApplyDnsPreset {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Preset,
        [string]$BaselinePath = $Script:BaselinePath
    )

    $adapters = @(Get-PhysicalActiveAdapters)
    if ($adapters.Count -eq 0) {
        return [PSCustomObject]@{ Success = $false; AppliedCount = 0; FailedCount = 0; Message = "No active physical network adapters found (VPN/virtual adapters are excluded)." }
    }

    # Write-ahead: capture & save original IPv4/IPv6 DNS settings for every physical NIC BEFORE changing DNS
    $baseline = Get-OptimizerBaseline -BaselinePath $BaselinePath
    $dirty    = $false
    foreach ($nic in $adapters) {
        $target = @{
            Type           = "Dns"
            InterfaceGuid  = $nic.InterfaceGuid
            InterfaceAlias = $nic.Name
        }
        if (Save-TargetBaselineIfAbsent -Baseline $baseline -Target $target -TweakId "network.dns" -TweakName "DNS Server Settings (Physical Adapters)") {
            $dirty = $true
        }
    }
    if ($dirty) {
        Save-OptimizerBaseline -Baseline $baseline -BaselinePath $BaselinePath
    }

    $applied = 0
    $failed  = 0
    foreach ($nic in $adapters) {
        try {
            Set-DnsClientServerAddress -InterfaceAlias $nic.Name -ServerAddresses $Preset.Servers -ErrorAction Stop
            Write-Host ("  {0} Set IPv4 DNS ({1}) on '{2}'" -f $Script:GlyphCheck, ($Preset.Servers -join ", "), $nic.Name) -ForegroundColor Green
            $applied++
        }
        catch {
            Write-Host ("  {0} Failed on '{1}': {2}" -f $Script:GlyphWarn, $nic.Name, $_.Exception.Message) -ForegroundColor Yellow
            $failed++
        }
    }

    Clear-DnsClientCache -ErrorAction SilentlyContinue
    Write-Log -Level Info -Message ("DNS preset '{0}': applied={1}, failed={2}" -f $Preset.Id, $applied, $failed)
    return [PSCustomObject]@{
        Success      = ($applied -gt 0 -and $failed -eq 0)
        AppliedCount = $applied
        FailedCount  = $failed
        Message      = ("Applied {0} to {1} physical adapter(s) ({2} failed). Note: IPv6 DNS unchanged; VPN/virtual NICs excluded." -f $Preset.Name, $applied, $failed)
    }
}

function Show-DnsPresetsMenu {
    while ($true) {
        Show-Banner
        $presets  = Get-DnsPresetCatalog
        $physNics = @(Get-PhysicalActiveAdapters)
        $inner    = Get-MenuInnerWidth

        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "DNS PRESET SELECTOR (REVERSIBLE, PHYSICAL NICS ONLY)" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner

        $nicNames = if ($physNics.Count -gt 0) { ($physNics | ForEach-Object { $_.Name }) -join ", " } else { "None detected" }
        Write-BoxRow -Text ("Target physical adapters: {0}" -f $nicNames) -TextColor DarkCyan -InnerWidth $inner
        Write-BoxRow -Text "VPN & virtual adapters are excluded; original DNS is saved write-ahead." -TextColor DarkGray -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner

        $i = 1
        foreach ($p in $presets) {
            $ips = $p.Servers -join " / "
            Write-BoxRow -Text ("[{0}] {1}" -f $i, $p.Name) -Badge $ips -BadgeColor Cyan -InnerWidth $inner
            $i++
        }

        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[U] Restore Original Pre-Optimizer DNS (from baseline.json)" -TextColor Green -InnerWidth $inner
        Write-BoxRow -Text "[R] Force Reset Physical Adapter DNS to DHCP + Flush Cache" -TextColor Yellow -InnerWidth $inner
        Write-BoxRow -Text "[0] Back" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Select DNS preset").Trim()
        if ($choice -eq "0") { return }

        if ($choice -eq "U" -or $choice -eq "u") {
            $baseline = Get-OptimizerBaseline
            $dnsKeys  = @($baseline.Entries.Keys | Where-Object { $baseline.Entries[$_].Type -eq "Dns" })
            if ($dnsKeys.Count -eq 0) {
                Write-Host "  No recorded DNS baseline entries found." -ForegroundColor Yellow
                Wait-KeyPress
                continue
            }

            $restored = 0
            $failed   = 0
            try {
                foreach ($dk in $dnsKeys) {
                    try {
                        Restore-TargetFromBaselineEntry -Entry $baseline.Entries[$dk]
                        $baseline.Entries.Remove($dk)
                        $restored++
                    }
                    catch {
                        Write-Host ("  {0} Could not restore {1}: {2}" -f $Script:GlyphWarn, $dk, $_.Exception.Message) -ForegroundColor Yellow
                        $failed++
                    }
                }
            }
            finally {
                if ($restored -gt 0) { Save-OptimizerBaseline -Baseline $baseline }
            }
            Write-Host ("`n{0} Restored DNS on {1} adapter(s) ({2} failed)." -f $Script:GlyphCheck, $restored, $failed) -ForegroundColor $(if ($failed -eq 0) { "Green" } else { "Yellow" })
            Wait-KeyPress
            continue
        }

        if ($choice -eq "R" -or $choice -eq "r") {
            if (-not (Confirm-Action "Force reset DNS to DHCP on active physical adapters (overwrites any custom static DNS)?")) {
                continue
            }
            $resetOk = 0
            $resetErr = 0
            foreach ($adapter in $physNics) {
                try {
                    Set-DnsClientServerAddress -InterfaceAlias $adapter.Name -ResetServerAddresses -ErrorAction Stop
                    Write-Host ("  {0} Reset DNS to DHCP on '{1}'" -f $Script:GlyphCheck, $adapter.Name) -ForegroundColor Green
                    $resetOk++
                }
                catch {
                    Write-Host ("  {0} Failed on '{1}': {2}" -f $Script:GlyphWarn, $adapter.Name, $_.Exception.Message) -ForegroundColor Yellow
                    $resetErr++
                }
            }
            Clear-DnsClientCache -ErrorAction SilentlyContinue
            Write-Host ("`n{0} DNS reset on {1} adapter(s) ({2} failed)." -f $Script:GlyphCheck, $resetOk, $resetErr) -ForegroundColor $(if ($resetErr -eq 0) { "Green" } else { "Yellow" })
            Wait-KeyPress
            continue
        }

        if ($choice -match "^\d+$") {
            $idx = [int]$choice
            if ($idx -ge 1 -and $idx -le $presets.Count) {
                $picked = $presets[$idx - 1]
                $res    = Invoke-ApplyDnsPreset -Preset $picked
                Write-Host ("`n{0}" -f $res.Message) -ForegroundColor $(if ($res.Success) { "Green" } else { "Yellow" })
                Wait-KeyPress
                continue
            }
        }

        Write-Host "Invalid selection." -ForegroundColor Red
        Start-Sleep -Seconds 1
    }
}

function Repair-InternetConnection {
    param(
        [string]$ProbeHost = "1.1.1.1"
    )

    Show-Banner
    Write-Host "Internet & Network Stack Repair" -ForegroundColor Yellow
    Write-Host ""

    $pingOk = $false
    try {
        $pingOk = Test-Connection -ComputerName $ProbeHost -Count 1 -Quiet -ErrorAction SilentlyContinue
    }
    catch {
        $pingOk = $false
    }

    if ($pingOk) {
        Write-Host ("  {0} ICMP ping to {1} succeeded." -f $Script:GlyphCheck, $ProbeHost) -ForegroundColor Green
    }
    else {
        Write-Host ("  {0} ICMP ping to {1} did not respond (note: some networks block ICMP even when online)." -f $Script:GlyphWarn, $ProbeHost) -ForegroundColor Yellow
    }

    $staticNics = @(Get-StaticIpAdapters)
    Write-Host ""
    Write-Host ("  {0} WARNING: Resetting the IP stack ('netsh int ip reset' + 'ipconfig /release'):" -f $Script:GlyphWarn) -ForegroundColor Yellow
    Write-Host "      - Resets TCP/IP & Winsock catalogs and CLEARS static IPv4 configurations." -ForegroundColor Yellow
    Write-Host "      - Immediately disconnects active RDP, SSH, and VPN sessions." -ForegroundColor Yellow
    if ($staticNics.Count -gt 0) {
        Write-Host ("      - STATIC IP DETECTED ON: {0}" -f ($staticNics -join ", ")) -ForegroundColor Red
    }
    Write-Host ""

    # ALWAYS require explicit user confirmation even if ICMP ping failed
    if (-not (Confirm-Action "Proceed with Winsock + TCP/IP reset and DHCP renew?")) {
        Write-Host "Network reset cancelled." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    try {
        Write-Host "  Resetting Winsock catalog..." -ForegroundColor DarkGray
        & netsh.exe winsock reset | Out-Null

        Write-Host "  Resetting IPv4/IPv6 stack..." -ForegroundColor DarkGray
        & netsh.exe int ip reset | Out-Null

        Write-Host "  Releasing & renewing DHCP lease..." -ForegroundColor DarkGray
        & ipconfig.exe /release | Out-Null
        & ipconfig.exe /renew   | Out-Null

        Write-Host "  Flushing DNS resolver cache..." -ForegroundColor DarkGray
        Clear-DnsClientCache -ErrorAction SilentlyContinue

        Write-Host ("`n{0} Network stack reset completed! A restart is recommended." -f $Script:GlyphCheck) -ForegroundColor Green
        Write-Log -Level Success -Message "Network stack reset completed"
    }
    catch {
        Write-Host ("{0} Network repair failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-BloatwareManager {
    Show-Banner
    Write-Host "Scanning installed pre-bundled Windows apps..." -ForegroundColor Yellow

    $catalog     = Get-BloatwareCatalog
    $installed   = @()
    $safeIndices = @()

    foreach ($app in $catalog) {
        $pkg = Get-AppxPackage -Name $app.Name -AllUsers -ErrorAction SilentlyContinue
        if ($pkg) {
            $installed += $app
            if ($app.SafeDefault) {
                $safeIndices += $installed.Count
            }
        }
    }

    Show-Banner
    $inner = Get-MenuInnerWidth
    Write-BoxTop -InnerWidth $inner
    Write-BoxTitle -Title "SELECTABLE BLOATWARE MANAGER" -InnerWidth $inner
    Write-BoxDivider -InnerWidth $inner

    if ($installed.Count -eq 0) {
        Write-BoxRow -Text "No cataloged bloatware apps are currently installed." -TextColor Green -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Wait-KeyPress
        return
    }

    for ($i = 0; $i -lt $installed.Count; $i++) {
        $item  = $installed[$i]
        $badge = if ($item.SafeDefault) { "[Safe]" } else { ("[{0} - Opt-in]" -f $item.Group) }
        $col   = if ($item.SafeDefault) { "Green" } else { "Yellow" }
        Write-BoxRow -Text ("[{0}] {1}" -f ($i + 1), $item.DisplayName) -Badge $badge -BadgeColor $col -InnerWidth $inner
    }

    Write-BoxDivider -InnerWidth $inner
    Write-BoxRow -Text "Enter numbers (e.g. 1,3,5-8), 'safe' (keeps Xbox/Copilot), 'all', or '0' to cancel" -TextColor DarkGray -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner
    Write-Host ""

    $rawInput  = Read-Host "Select apps to remove"
    $selection = Read-MultiSelection -InputText $rawInput -MaxIndex $installed.Count -SafeIndices $safeIndices

    if ($selection.Cancelled -or $selection.Indices.Count -eq 0) {
        Write-Host "No apps removed." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    $chosen = @($selection.Indices | ForEach-Object { $installed[$_ - 1] })
    Write-Host "`nWill remove:" -ForegroundColor Cyan
    foreach ($c in $chosen) {
        Write-Host ("  {0} {1} ({2})" -f $Script:GlyphBullet, $c.DisplayName, $c.Group) -ForegroundColor White
    }

    Write-Host ""
    if (-not (Confirm-Action ("Remove {0} selected app(s)?" -f $chosen.Count))) {
        Write-Host "Cancelled." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    $removed = 0
    foreach ($c in $chosen) {
        try {
            $pkgs = Get-AppxPackage -Name $c.Name -AllUsers -ErrorAction SilentlyContinue
            if ($pkgs) {
                $pkgs | Remove-AppxPackage -AllUsers -ErrorAction Stop
            }
            Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue |
                Where-Object { $_.PackageName -like "*$($c.Name)*" } |
                Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null

            Write-Host ("  {0} Removed: {1}" -f $Script:GlyphCheck, $c.DisplayName) -ForegroundColor Green
            $removed++
        }
        catch {
            Write-Host ("  {0} Could not remove {1}: {2}" -f $Script:GlyphWarn, $c.DisplayName, $_.Exception.Message) -ForegroundColor Yellow
        }
    }

    Write-Host ("`n{0} Removed {1} of {2} selected app(s)." -f $Script:GlyphCheck, $removed, $chosen.Count) -ForegroundColor Green
    Write-Log -Level Success -Message ("Removed {0} selected bloatware apps" -f $removed)
    Wait-KeyPress
}

function Show-ServicesManager {
    Show-Banner
    $catalog     = Get-ServicesCatalog
    $available   = @()
    $safeIndices = @()

    foreach ($svc in $catalog) {
        $st = Get-ServiceStartupState -Name $svc.Name
        if ($st.Exists) {
            $available += [PSCustomObject]@{ Info = $svc; State = $st }
            if ($svc.SafeDefault) {
                $safeIndices += $available.Count
            }
        }
    }

    $inner = Get-MenuInnerWidth
    Write-BoxTop -InnerWidth $inner
    Write-BoxTitle -Title "SELECTABLE SERVICES MANAGER (REVERSIBLE)" -InnerWidth $inner
    Write-BoxDivider -InnerWidth $inner

    for ($i = 0; $i -lt $available.Count; $i++) {
        $row   = $available[$i]
        $tag   = if ($row.Info.SafeDefault) { "Safe" } else { "Xbox" }
        $badge = "[{0} | {1}]" -f $tag, $row.State.StartTypeLabel
        $col   = if ($row.State.StartCode -eq 4) { "DarkGray" } elseif ($row.Info.SafeDefault) { "Green" } else { "Yellow" }
        Write-BoxRow -Text ("[{0}] {1}" -f ($i + 1), $row.Info.DisplayName) -Badge $badge -BadgeColor $col -InnerWidth $inner
    }

    Write-BoxDivider -InnerWidth $inner
    Write-BoxRow -Text "Enter numbers (e.g. 1,3), 'safe' (keeps Xbox services), 'all', or '0' to cancel" -TextColor DarkGray -InnerWidth $inner
    Write-BoxRow -Text "Original startup types & running states are saved write-ahead to baseline.json." -TextColor DarkCyan -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner
    Write-Host ""

    $rawInput  = Read-Host "Select services to disable"
    $selection = Read-MultiSelection -InputText $rawInput -MaxIndex $available.Count -SafeIndices $safeIndices

    if ($selection.Cancelled -or $selection.Indices.Count -eq 0) {
        Write-Host "No services modified." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    $chosen = @($selection.Indices | ForEach-Object { $available[$_ - 1] })
    if (-not (Confirm-Action ("Disable {0} selected service(s)?" -f $chosen.Count))) {
        Wait-KeyPress
        return
    }

    # Write-ahead: persist ALL service baselines BEFORE disabling any service
    $baseline = Get-OptimizerBaseline
    $dirty    = $false
    foreach ($row in $chosen) {
        $target = @{ Type = "Service"; Name = $row.Info.Name; TargetStartCode = 4 }
        if (Save-TargetBaselineIfAbsent -Baseline $baseline -Target $target -TweakId ("service.{0}" -f $row.Info.Name.ToLowerInvariant()) -TweakName ("Service: {0}" -f $row.Info.DisplayName)) {
            $dirty = $true
        }
    }
    if ($dirty) { Save-OptimizerBaseline -Baseline $baseline }

    $disabled = 0
    foreach ($row in $chosen) {
        try {
            Set-ServiceStartupState -Name $row.Info.Name -StartCode 4 -StopIfDisabled
            Write-Host ("  {0} Disabled: {1} (was {2})" -f $Script:GlyphCheck, $row.Info.DisplayName, $row.State.StartTypeLabel) -ForegroundColor Green
            $disabled++
        }
        catch {
            Write-Host ("  {0} Failed to disable {1}: {2}" -f $Script:GlyphWarn, $row.Info.DisplayName, $_.Exception.Message) -ForegroundColor Yellow
        }
    }

    Write-Host ("`n{0} Disabled {1} service(s). Use Undo menu to restore original startup types." -f $Script:GlyphCheck, $disabled) -ForegroundColor Green
    Wait-KeyPress
}

function New-SystemRestorePoint {
    param([switch]$NoPause)

    if (-not $NoPause) { Show-Banner }
    Write-Host "Creating Windows System Restore Point..." -ForegroundColor Yellow

    $desc    = "Enesehs Windows Optimizer v{0} - {1}" -f $Script:Version, (Get-Date -Format "yyyy-MM-dd HH:mm")
    $srKey   = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore"
    $prevFreq = $null
    $freqSet  = $false

    try {
        Enable-ComputerRestore -Drive ("{0}\" -f $env:SystemDrive) -ErrorAction SilentlyContinue

        if (Test-Path -Path $srKey) {
            $prevFreq = Get-RegistryValueState -Path $srKey -Name "SystemRestorePointCreationFrequency"
            Set-RegistryValueState -Path $srKey -Name "SystemRestorePointCreationFrequency" -Value 0 -ValueKind "DWord"
            $freqSet = $true
        }

        Checkpoint-Computer -Description $desc -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
        Write-Host ("{0} System Restore Point created successfully!" -f $Script:GlyphCheck) -ForegroundColor Green
        Write-Log -Level Success -Message ("System Restore Point created: {0}" -f $desc)
    }
    catch {
        if ($_.Exception.Message -match "1058|disabled") {
            Write-Host "  Volume Shadow Copy (VSS) service was disabled. Enabling and retrying once..." -ForegroundColor Yellow
            try {
                Set-Service -Name "VSS" -StartupType Manual -ErrorAction Stop
                Start-Service -Name "VSS" -ErrorAction Stop
                Checkpoint-Computer -Description $desc -RestorePointType "MODIFY_SETTINGS" -ErrorAction Stop
                Write-Host ("{0} System Restore Point created on retry!" -f $Script:GlyphCheck) -ForegroundColor Green
                Write-Log -Level Success -Message "System Restore Point created after enabling VSS"
            }
            catch {
                Write-Host ("{0} Retry failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
            }
        }
        else {
            Write-Host ("{0} Failed to create restore point: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
            Write-Log -Level Error -Message ("Restore point failed: {0}" -f $_.Exception.Message)
        }
    }
    finally {
        # Never leave SystemRestorePointCreationFrequency = 0 permanently in registry
        if ($freqSet -and $null -ne $prevFreq) {
            try {
                if ($prevFreq.State -eq "ValuePresent") {
                    Set-RegistryValueState -Path $srKey -Name "SystemRestorePointCreationFrequency" -Value $prevFreq.Value -ValueKind $prevFreq.ValueKind
                }
                else {
                    Remove-RegistryValueState -Path $srKey -Name "SystemRestorePointCreationFrequency"
                }
            }
            catch {
                $null = $_
            }
        }
    }

    if (-not $NoPause) { Wait-KeyPress }
}

function Invoke-IcaclsChecked {
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments
    )

    $output = & icacls.exe @Arguments 2>&1
    $code   = $LASTEXITCODE
    return [PSCustomObject]@{
        ExitCode = $code
        Output   = ($output -join "`n")
    }
}

function Repair-MSIInstaller {
    Show-Banner
    Write-Host "Repairing Windows Installer (MSI Errors 2502 / 2503)..." -ForegroundColor Yellow
    Write-Host "  Uses locale-independent SIDs (*S-1-5-18, *S-1-5-32-544, *S-1-5-32-545) with /grant:r." -ForegroundColor DarkGray
    Write-Host ""

    try {
        $winTemp  = Join-Path $env:SystemRoot "Temp"
        $userTemp = $env:TEMP
        $failures = @()

        if (Test-Path -Path $winTemp) {
            Write-Host ("  Applying standard least-privilege ACL on {0}..." -f $winTemp) -ForegroundColor DarkGray
            # Well-known SIDs work across ALL Windows display languages (TR, DE, EN, etc.)
            # /grant:r replaces any previous overly-broad Users ACE rather than appending
            $r1 = Invoke-IcaclsChecked -Arguments @(
                $winTemp,
                "/grant:r", "*S-1-5-18:(OI)(CI)F",
                "/grant:r", "*S-1-5-32-544:(OI)(CI)F",
                "/grant:r", "*S-1-3-0:(OI)(CI)(IO)F",
                "/grant:r", "*S-1-5-32-545:(CI)(S,WD,AD)"
            )
            if ($r1.ExitCode -ne 0) {
                $failures += ("icacls {0} exited with code {1}" -f $winTemp, $r1.ExitCode)
            }
        }

        if ($userTemp -and (Test-Path -Path $userTemp)) {
            $curSid = Get-CurrentProcessUserSid
            if ($curSid) {
                Write-Host ("  Ensuring current user SID owns/writes {0}..." -f $userTemp) -ForegroundColor DarkGray
                $r2 = Invoke-IcaclsChecked -Arguments @(
                    $userTemp,
                    "/grant:r", ("*{0}:(OI)(CI)F" -f $curSid),
                    "/grant:r", "*S-1-5-18:(OI)(CI)F",
                    "/grant:r", "*S-1-5-32-544:(OI)(CI)F"
                )
                if ($r2.ExitCode -ne 0) {
                    $failures += ("icacls {0} exited with code {1}" -f $userTemp, $r2.ExitCode)
                }
            }
        }

        Write-Host "  Checking Windows Installer service (msiserver) & re-registering msiexec..." -ForegroundColor DarkGray
        Set-Service -Name "msiserver" -StartupType Manual -ErrorAction SilentlyContinue

        $unreg = Invoke-ExternalCommand -FilePath "msiexec.exe" -ArgumentList "/unregister" -NoNewWindow
        $reg   = Invoke-ExternalCommand -FilePath "msiexec.exe" -ArgumentList "/regserver"  -NoNewWindow
        if ($unreg -ne 0) { $failures += ("msiexec /unregister exited with code {0}" -f $unreg) }
        if ($reg -ne 0)   { $failures += ("msiexec /regserver exited with code {0}" -f $reg) }

        if ($failures.Count -eq 0) {
            Write-Host ("`n{0} MSI Installer permissions and service registration repaired!" -f $Script:GlyphCheck) -ForegroundColor Green
            Write-Log -Level Success -Message "Repaired MSI Installer SID ACLs and msiexec registration"
        }
        else {
            Write-Host ("`n{0} MSI Installer repair finished with errors:" -f $Script:GlyphWarn) -ForegroundColor Yellow
            foreach ($f in $failures) {
                Write-Host ("    - {0}" -f $f) -ForegroundColor Red
            }
            Write-Log -Level Warning -Message ("MSI Installer repair partial errors: {0}" -f ($failures -join "; "))
        }
    }
    catch {
        Write-Host ("{0} MSI Installer repair failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("MSI Installer repair failed: {0}" -f $_.Exception.Message)
    }

    Wait-KeyPress
}

function Clear-AppSystemEventLogs {
    Show-Banner
    Write-Host "Archive & Clear Application / System Event Logs" -ForegroundColor Yellow
    Write-Host "  Exports .evtx backups first. Security & audit logs are NEVER cleared." -ForegroundColor DarkGray
    Write-Host ""

    if (-not (Confirm-Action "Export .evtx backups and clear ONLY Application and System logs?")) {
        Wait-KeyPress
        return
    }

    try {
        $exportDir = Join-Path $Script:BackupDir ("EventLogs_{0}" -f (Get-Date -Format "yyyyMMdd_HHmmss"))
        New-Item -ItemType Directory -Path $exportDir -Force | Out-Null

        # Strictly exclude Security log to preserve audit trail and avoid Event 1102 alarms
        $allowedLogs = @("Application", "System")
        $cleared     = 0

        foreach ($logName in $allowedLogs) {
            $outFile = Join-Path $exportDir ("{0}.evtx" -f $logName)
            & wevtutil.exe epl $logName $outFile 2>$null
            if ($LASTEXITCODE -ne 0) {
                Write-Host ("  {0} Could not export {1} log (exit {2}); skipping clear for safety." -f $Script:GlyphWarn, $logName, $LASTEXITCODE) -ForegroundColor Yellow
                continue
            }

            & wevtutil.exe cl $logName 2>$null
            if ($LASTEXITCODE -eq 0) {
                Write-Host ("  {0} Archived & cleared '{1}' -> {2}" -f $Script:GlyphCheck, $logName, $outFile) -ForegroundColor Green
                $cleared++
            }
            else {
                Write-Host ("  {0} Exported '{1}', but clear exited with code {2}." -f $Script:GlyphWarn, $logName, $LASTEXITCODE) -ForegroundColor Yellow
            }
        }

        Write-Host ("`n{0} Processed {1} of {2} logs (Security log untouched)." -f $Script:GlyphCheck, $cleared, $allowedLogs.Count) -ForegroundColor Green
        Write-Log -Level Info -Message ("Archived & cleared {0} event logs to {1}" -f $cleared, $exportDir)
    }
    catch {
        Write-Host ("{0} Failed to archive/clear event logs: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-StartupManager {
    Show-Banner
    Write-Host "Startup Programs Overview" -ForegroundColor Yellow
    Write-Host ""

    try {
        $items = @(Get-CimInstance -ClassName Win32_StartupCommand -ErrorAction Stop | Select-Object Name, Command, Location)
        if ($items.Count -gt 0) {
            $i = 1
            foreach ($item in $items) {
                Write-Host ("  [{0}] {1}" -f $i, $item.Name) -ForegroundColor White
                Write-Host ("      Command:  {0}" -f $item.Command) -ForegroundColor DarkGray
                Write-Host ("      Location: {0}" -f $item.Location) -ForegroundColor DarkGray
                $i++
            }
            Write-Host ""
            if (Confirm-Action "Open Task Manager Startup Apps tab to toggle items?") {
                Start-Process -FilePath "taskmgr.exe" -ArgumentList "/0 /startup"
            }
        }
        else {
            Write-Host "  No startup programs found." -ForegroundColor DarkGray
        }
    }
    catch {
        Write-Host ("{0} Failed to query startup items: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-SystemToolsMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "SYSTEM TOOLS & RECOVERY" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[1] Create System Restore Point" -Badge "[Recommended]" -BadgeColor Green -InnerWidth $inner
        Write-BoxRow -Text "[2] Undo / Restore Applied Tweaks" -Badge "[Safe]" -BadgeColor Cyan -InnerWidth $inner
        Write-BoxRow -Text "[3] Repair MSI Installer 2502/2503 Errors (SID ACL)" -InnerWidth $inner
        Write-BoxRow -Text "[4] Archive & Clear Application/System Event Logs" -Badge "No Security" -BadgeColor DarkCyan -InnerWidth $inner
        Write-BoxRow -Text "[5] Startup Programs Overview" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Back to Tweaks Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        switch ($choice) {
            "1" { New-SystemRestorePoint }
            "2" { Show-UndoMenu }
            "3" { Repair-MSIInstaller }
            "4" { Clear-AppSystemEventLogs }
            "5" { Show-StartupManager }
            "0" { return }
            default {
                Write-Host "Invalid selection." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}

function Show-TweaksMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "WINDOWS TWEAKS & WIN11 ESSENTIALS" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[1] Privacy & Win11 Essentials (Telemetry, Copilot, Widgets, Ads, Location)" -InnerWidth $inner
        Write-BoxRow -Text "[2] Performance & Power (Ultimate Plan, Visual FX, Pagefile Check, TRIM)" -InnerWidth $inner
        Write-BoxRow -Text "[3] Gaming Optimizations (Game Mode, Raw Mouse, DVR, Optional FSO)" -InnerWidth $inner
        Write-BoxRow -Text "[4] File Explorer & Shell UX (Classic Context Menu, Extensions, This PC)" -InnerWidth $inner
        Write-BoxRow -Text "[5] Network & DNS Presets (TCP Latency, Reversible Physical DNS, Repair)" -InnerWidth $inner
        Write-BoxRow -Text "[6] Selectable Bloatware Manager (Preserves Xbox/Game Pass by default)" -InnerWidth $inner
        Write-BoxRow -Text "[7] Selectable Services Manager (Write-Ahead Reversible)" -InnerWidth $inner
        Write-BoxRow -Text "[8] System Tools & Recovery (Restore Point, Undo, SID MSI Fix, Event Logs)" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[0] Return to Main Menu" -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $choice = (Read-Host "Enter selection").Trim()
        switch ($choice) {
            "1" { Show-CategoryTweakMenu -Title "PRIVACY & WIN11 ESSENTIALS" -Category "Privacy" }
            "2" {
                Show-CategoryTweakMenu -Title "PERFORMANCE & POWER" -Category "Performance" -ExtraActions @(
                    @{ Label = "Virtual Memory (Pagefile) Inspector & Automatic Reset"; Action = { Show-VirtualMemoryTool } },
                    @{ Label = "Disk Optimization (SSD TRIM / HDD Defrag)"; Action = { Invoke-DiskOptimize } }
                )
            }
            "3" { Show-CategoryTweakMenu -Title "GAMING OPTIMIZATIONS" -Category "Gaming" }
            "4" { Show-CategoryTweakMenu -Title "FILE EXPLORER & SHELL UX" -Category "Explorer" }
            "5" {
                Show-CategoryTweakMenu -Title "NETWORK & DNS PRESETS" -Category "Network" -ExtraActions @(
                    @{ Label = "DNS Preset Selector (Reversible, Physical NICs Only)"; Action = { Show-DnsPresetsMenu } },
                    @{ Label = "Repair Internet Connection (Confirmed Winsock/IP Reset)"; Action = { Repair-InternetConnection } }
                )
            }
            "6" { Show-BloatwareManager }
            "7" { Show-ServicesManager }
            "8" { Show-SystemToolsMenu }
            "0" { return }
            default {
                Write-Host "Invalid selection. Please try again." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    }
}
#endregion 06-tweaks.ps1

#region 07-apps.ps1
# ==============================================================================
# 07-apps.ps1 - Multi-Select Winget App Catalog & Application Updater
# ==============================================================================

$Script:AppCatalog = @(
    @{ Name = "NanaZip";               WingetId = "M2Team.NanaZip";                Type = "Winget"; Description = "Modern file archiver (7-Zip fork)" },
    @{ Name = "Nilesoft Shell";        WingetId = "Nilesoft.Shell";                Type = "Winget"; Description = "Context menu customizer" },
    @{ Name = "EarTrumpet";            WingetId = "File-New-Project.EarTrumpet";   Type = "Winget"; Description = "Per-app volume mixer" },
    @{ Name = "Everything";            WingetId = "voidtools.Everything";          Type = "Winget"; Description = "Instant local file search" },
    @{ Name = "ExplorerBlurMica";      WingetId = "Maplespe.ExplorerBlurMica";     Type = "Winget"; Description = "Blur/Mica effect for Explorer" },
    @{ Name = "PowerToys";             WingetId = "Microsoft.PowerToys";           Type = "Winget"; Description = "Microsoft power user utilities" },
    @{ Name = "QuickLook";             WingetId = "QL-Win.QuickLook";              Type = "Winget"; Description = "Spacebar instant file preview" },
    @{ Name = "UniGetUI";              WingetId = "MartiCliment.UniGetUI";         Type = "Winget"; Description = "GUI for Winget, Scoop & Choco" },
    @{ Name = "Windhawk";              WingetId = "RamenSoftware.Windhawk";        Type = "Winget"; Description = "Modular Windows customization" },
    @{ Name = "Bulk Crap Uninstaller"; WingetId = "Klocman.BulkCrapUninstaller";   Type = "Winget"; Description = "Bulk software uninstaller" },
    @{ Name = "Revo Uninstaller";      WingetId = "RevoUninstaller.RevoUninstaller"; Type = "Winget"; Description = "Deep uninstaller & cleaner" },
    @{ Name = "qBittorrent";           WingetId = "qBittorrent.qBittorrent";       Type = "Winget"; Description = "Open-source ad-free torrent client" },
    @{ Name = "Playnite";              WingetId = "Playnite.Playnite";             Type = "Winget"; Description = "Unified game library manager" },
    @{ Name = "Syncthing";             WingetId = "Syncthing.Syncthing";           Type = "Winget"; Description = "Private peer-to-peer file sync" },
    @{ Name = "Bulk Rename Utility";   WingetId = "TGRMN.BulkRenameUtility";       Type = "Winget"; Description = "Batch file renaming tool" },
    @{ Name = "AltSnap";               WingetId = "AltSnap.AltSnap";               Type = "Winget"; Description = "Alt-drag window move/snap tool" },
    @{ Name = "Deskflow";              WingetId = "deskflow.deskflow";             Type = "Winget"; Description = "Open-source KVM mouse/kb sharing" },
    @{ Name = "System Informer";       WingetId = "SystemInformer.SystemInformer"; Type = "Winget"; Description = "Advanced system & process monitor" },
    @{ Name = "LocalSend";             WingetId = "LocalSend.LocalSend";           Type = "Winget"; Description = "Cross-platform LAN file sharing" },
    @{ Name = "Flow Launcher";         WingetId = "Flow-Launcher.Flow-Launcher";   Type = "Winget"; Description = "Fast Spotlight-style launcher" },
    @{ Name = "Chrome Remote Desktop"; Url      = "https://remotedesktop.google.com/access"; Type = "Web"; Description = "Opens official web portal" }
)

function Test-WingetAvailable {
    return ($null -ne (Get-Command -Name "winget" -ErrorAction SilentlyContinue))
}

function Invoke-WingetInstall {
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$App
    )

    if ($App.Type -eq "Web") {
        Write-Host ("  Opening {0} ({1})..." -f $App.Name, $App.Url) -ForegroundColor Cyan
        Start-Process -FilePath $App.Url
        return $true
    }

    if (-not (Test-WingetAvailable)) {
        Write-Host ("  {0} winget is not installed. Install 'App Installer' from Microsoft Store first." -f $Script:GlyphCross) -ForegroundColor Red
        return $false
    }

    Write-Host ("`nInstalling {0} ({1})..." -f $App.Name, $App.WingetId) -ForegroundColor Yellow
    try {
        # Runs in-console so process exits cleanly without hanging on -NoExit
        & winget install --id $App.WingetId --exact --accept-package-agreements --accept-source-agreements
        $code = $LASTEXITCODE

        # 0 = success, -1978335189 (0x8A15002B) = already installed & up to date
        if ($code -eq 0) {
            Write-Host ("  {0} {1} installed successfully!" -f $Script:GlyphCheck, $App.Name) -ForegroundColor Green
            Write-Log -Level Success -Message ("Installed app via winget: {0}" -f $App.WingetId)
            return $true
        }
        elseif ($code -eq -1978335189) {
            Write-Host ("  {0} {1} is already installed and up to date." -f $Script:GlyphCheck, $App.Name) -ForegroundColor Cyan
            return $true
        }
        else {
            Write-Host ("  {0} {1} installation returned exit code {2}." -f $Script:GlyphCross, $App.Name, $code) -ForegroundColor Red
            Write-Log -Level Warning -Message ("winget install {0} exited with code {1}" -f $App.WingetId, $code)
            return $false
        }
    }
    catch {
        Write-Host ("  {0} Failed to install {1}: {2}" -f $Script:GlyphCross, $App.Name, $_.Exception.Message) -ForegroundColor Red
        Write-Log -Level Error -Message ("winget install {0} error: {1}" -f $App.WingetId, $_.Exception.Message)
        return $false
    }
}

function Update-AllApplications {
    Show-Banner
    Write-Host "Updating All Installed Applications via Winget..." -ForegroundColor Yellow
    Write-Host ""

    if (-not (Test-WingetAvailable)) {
        Write-Host ("{0} winget is not installed on this system." -f $Script:GlyphCross) -ForegroundColor Red
        Write-Host "  Install 'App Installer' from Microsoft Store to enable winget." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    if (-not (Confirm-Action "Upgrade all installed applications via 'winget upgrade --all'?")) {
        Write-Host "Update cancelled." -ForegroundColor Yellow
        Wait-KeyPress
        return
    }

    try {
        & winget upgrade --all --accept-package-agreements --accept-source-agreements
        $code = $LASTEXITCODE
        if ($code -eq 0 -or $code -eq -1978335189) {
            Write-Host ("`n{0} Application upgrade check completed!" -f $Script:GlyphCheck) -ForegroundColor Green
            Write-Log -Level Success -Message "winget upgrade --all completed"
        }
        else {
            Write-Host ("`n{0} winget upgrade finished with code {1} (some apps may have skipped)." -f $Script:GlyphWarn, $code) -ForegroundColor Yellow
            Write-Log -Level Warning -Message ("winget upgrade --all exited with code {0}" -f $code)
        }
    }
    catch {
        Write-Host ("{0} Update failed: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
    }

    Wait-KeyPress
}

function Show-TweakAppsMenu {
    while ($true) {
        Show-Banner
        $inner = Get-MenuInnerWidth
        Write-BoxTop -InnerWidth $inner
        Write-BoxTitle -Title "TWEAK APPS (MULTI-SELECT WINGET CATALOG)" -InnerWidth $inner
        Write-BoxDivider -InnerWidth $inner

        for ($i = 0; $i -lt $Script:AppCatalog.Count; $i++) {
            $app   = $Script:AppCatalog[$i]
            $label = "[{0}] {1} - {2}" -f ($i + 1).ToString().PadLeft(2), $app.Name.PadRight(21), $app.Description
            Write-BoxRow -Text $label -InnerWidth $inner
        }

        Write-BoxDivider -InnerWidth $inner
        Write-BoxRow -Text "[U] Update All Installed Applications (winget upgrade --all)" -TextColor Cyan -InnerWidth $inner
        Write-BoxRow -Text "Tip: Select multiple apps at once (e.g. 1,4,6 or 1-3), or '0' to return" -TextColor DarkGray -InnerWidth $inner
        Write-BoxBottom -InnerWidth $inner
        Write-Host ""

        $rawInput = (Read-Host "Enter selection").Trim()
        if ($rawInput -eq "0" -or [string]::IsNullOrEmpty($rawInput)) { return }

        if ($rawInput -eq "U" -or $rawInput -eq "u") {
            Update-AllApplications
            continue
        }

        $selection = Read-MultiSelection -InputText $rawInput -MaxIndex $Script:AppCatalog.Count
        if ($selection.Indices.Count -eq 0) {
            Write-Host "Invalid selection. Enter numbers like '1' or '1,4,6'." -ForegroundColor Red
            Start-Sleep -Seconds 1
            continue
        }

        Show-Banner
        $okCount   = 0
        $failCount = 0
        foreach ($idx in $selection.Indices) {
            $app = $Script:AppCatalog[$idx - 1]
            if (Invoke-WingetInstall -App $app) { $okCount++ } else { $failCount++ }
        }

        Write-Host ("`nCompleted: {0} succeeded, {1} failed." -f $okCount, $failCount) -ForegroundColor $(if ($failCount -eq 0) { "Green" } else { "Yellow" })
        Wait-KeyPress
    }
}
#endregion 07-apps.ps1

#region 08-main.ps1
# ==============================================================================
# 08-main.ps1 - Main Menu Router, About Screen & Top-Level Safety Boundary
# ==============================================================================

function Show-About {
    Show-Banner
    $inner = Get-MenuInnerWidth
    Write-BoxTop -InnerWidth $inner
    Write-BoxTitle -Title "ABOUT ENESEHS'S WINDOWS OPTIMIZER" -InnerWidth $inner
    Write-BoxDivider -InnerWidth $inner
    Write-BoxRow -Text ("Version: v{0} (Trust, Safety & Modern Win11 Essentials)" -f $Script:Version) -TextColor Cyan -InnerWidth $inner
    Write-BoxRow -Text "" -InnerWidth $inner
    Write-BoxRow -Text "An open-source Windows PowerShell 5.1 toolkit for optimizing Windows 10 & 11" -InnerWidth $inner
    Write-BoxRow -Text "with zero external dependencies and write-ahead 3-state rollback support." -InnerWidth $inner
    Write-BoxRow -Text "" -InnerWidth $inner
    Write-BoxRow -Text "Key Capabilities:" -TextColor Green -InnerWidth $inner
    Write-BoxRow -Text ("  {0} Write-ahead Registry, Service & DNS baseline with live [ON]/[OFF] badges" -f $Script:GlyphBullet) -InnerWidth $inner
    Write-BoxRow -Text ("  {0} Junction-safe cleanup protecting Prefetch, shaders, Windows.old & user data" -f $Script:GlyphBullet) -InnerWidth $inner
    Write-BoxRow -Text ("  {0} Policy-backed Win11 Essentials (Copilot, Widgets, Ads, Explorer UX)" -f $Script:GlyphBullet) -InnerWidth $inner
    Write-BoxRow -Text ("  {0} Selectable Bloatware & Services preserving Xbox/Game Pass by default" -f $Script:GlyphBullet) -InnerWidth $inner
    Write-BoxRow -Text ("  {0} Unattended DISM -> SFC maintenance, physical-NIC DNS presets & Winget catalog" -f $Script:GlyphBullet) -InnerWidth $inner
    Write-BoxDivider -InnerWidth $inner
    Write-BoxRow -Text "License:   MIT License" -InnerWidth $inner
    Write-BoxRow -Text "Copyright: (C) 2026 Enesehs" -InnerWidth $inner
    Write-BoxRow -Text "Logs:      %LOCALAPPDATA%\EnesehsWindowsOptimizer\Logs" -TextColor DarkGray -InnerWidth $inner
    Write-BoxRow -Text "Backups:   %LOCALAPPDATA%\EnesehsWindowsOptimizer\Backups\baseline.json" -TextColor DarkGray -InnerWidth $inner
    Write-BoxRow -Text "GitHub:    https://github.com/enesehs/enesehs-windows-optimizer" -TextColor Cyan -InnerWidth $inner
    Write-BoxRow -Text "Website:   https://enesehs.dev" -TextColor Cyan -InnerWidth $inner
    Write-BoxBottom -InnerWidth $inner
    Wait-KeyPress
}

function Show-MainMenu {
    while ($true) {
        try {
            Show-Banner

            $baseline   = Get-OptimizerBaseline
            $groupCount = (Get-BaselineGroups -Baseline $baseline).Count
            $undoBadge  = if ($groupCount -gt 0) { "{0} tweak(s) saved" -f $groupCount } else { "clean" }
            $undoColor  = if ($groupCount -gt 0) { "Yellow" } else { "DarkGray" }

            $inner = Get-MenuInnerWidth
            Write-BoxTop -InnerWidth $inner
            Write-BoxTitle -Title "MAIN MENU" -InnerWidth $inner
            Write-BoxDivider -InnerWidth $inner
            Write-BoxRow -Text "[1] Automatic System Optimization" -Badge "Unattended Safe" -BadgeColor DarkCyan -InnerWidth $inner
            Write-BoxRow -Text "[2] Manual System Optimization" -InnerWidth $inner
            Write-BoxRow -Text "[3] Clean Unnecessary Files" -Badge "Safe Categories" -BadgeColor Green -InnerWidth $inner
            Write-BoxRow -Text "[4] Windows Tweaks & Win11 Essentials" -Badge "[ON]/[OFF]" -BadgeColor Cyan -InnerWidth $inner
            Write-BoxRow -Text "[5] Undo / Restore Applied Tweaks" -Badge $undoBadge -BadgeColor $undoColor -InnerWidth $inner
            Write-BoxRow -Text "[6] Tweak Apps (Winget Catalog)" -InnerWidth $inner
            Write-BoxRow -Text "[7] System Diagnostics (Hardware, WinSAT & License)" -InnerWidth $inner
            Write-BoxRow -Text "[8] Windows License & Activation Manager" -InnerWidth $inner
            Write-BoxRow -Text "[9] About" -InnerWidth $inner
            Write-BoxDivider -InnerWidth $inner
            Write-BoxRow -Text "[0] Exit" -TextColor DarkGray -InnerWidth $inner
            Write-BoxBottom -InnerWidth $inner
            Write-Host ""

            $choice = (Read-Host "Enter selection").Trim()

            switch ($choice) {
                "1" { Invoke-AutomaticOptimization }
                "2" { Show-ManualOptimizationMenu }
                "3" { Invoke-FileCleanup }
                "4" { Show-TweaksMenu }
                "5" { Show-UndoMenu }
                "6" { Show-TweakAppsMenu }
                "7" { Show-DiagnosticsMenu }
                "8" { Show-LicenseMenu }
                "9" { Show-About }
                "0" { return }
                default {
                    Write-Host "Invalid selection. Please try again." -ForegroundColor Red
                    Start-Sleep -Seconds 1
                }
            }
        }
        catch {
            Write-Log -Level Error -Message ("Unhandled menu error: {0}" -f $_.Exception.Message)
            Write-Host ("`n{0} Unexpected error: {1}" -f $Script:GlyphCross, $_.Exception.Message) -ForegroundColor Red
            Write-Host ("  Details logged to: {0}" -f $Script:EventLogPath) -ForegroundColor DarkGray
            Wait-KeyPress
        }
    }
}

# Entrypoint (skipped when dot-sourced in automated Pester tests)
if ($env:ENESEHS_OPTIMIZER_TEST_MODE -ne "1") {
    Confirm-WindowsPowerShell51
    Confirm-Administrator

    try {
        Initialize-OptimizerEnvironment
        Initialize-ConsoleWindow
        Show-SplashScreen
        Show-MainMenu
    }
    catch {
        Write-Log -Level Error -Message ("Fatal error: {0}" -f $_.Exception.Message)
        Write-Host ("`nFatal error: {0}" -f $_.Exception.Message) -ForegroundColor Red
        Wait-KeyPress
    }
    finally {
        # Guarantees Stop-Transcript even on Ctrl+C (PipelineStoppedException)
        Stop-OptimizerTranscriptSafely
    }
}
#endregion 08-main.ps1

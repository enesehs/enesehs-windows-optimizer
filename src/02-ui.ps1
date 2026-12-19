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
        $Host.UI.RawUI.ForegroundColor = "Gray"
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

function Show-SplashScreen {
    if ($Script:SkipSplash) {
        return
    }

    try { $Host.UI.RawUI.CursorSize = 0 } catch { $null = $_ }
    Clear-Host

    $winH = 30
    try { $winH = $Host.UI.RawUI.WindowSize.Height } catch { $null = $_ }
    $topPad = [math]::Max(2, [math]::Floor($winH / 4))
    Write-Host ("`n" * $topPad) -NoNewline

    $logoTemplate = @"
123444444443211234444444321112344444444321112344444443211234444444432112343211123432111234444444321
1234321      123432112343211234321      1234321      1234321      1234321112343211234321
123444444321 12343211234321123444444321  123444444321123444444321 12344444444321123444444321
1234321      123432112343211234321             12343211234321      123432111234321      1234321
1234444444432112343211234321123444444443211234444444321123444444443211234321112343211234444444321
"@
    $logo = Expand-RetroArt -Template $logoTemplate
    foreach ($line in ($logo -split "`r?`n")) {
        Write-Centered $line -ForegroundColor Green
        Start-Sleep -Milliseconds 18
    }

    Write-Host ""
    $subTemplate = @"
14141^4^14^414^_14^4141414^^1114^414^41^4^1^4^14_41^4^1^^414^^14^_
14_4114114141414141414_41^^411141414^^11411141141411411_^114^^14^_
1^1^1^^^1^1^1^^11^^^1^1^1^^^111^^^1^1111^11^^^1^1^1^^^1^^^1^^^1^1^
"@
    $sub = Expand-RetroArt -Template $subTemplate
    foreach ($line in ($sub -split "`r?`n")) {
        Write-Centered $line -ForegroundColor DarkGreen
        Start-Sleep -Milliseconds 25
    }

    Write-Host ""
    Write-Centered ("v{0}  |  Trust, Safety & Win11 Essentials" -f $Script:Version) -ForegroundColor Gray
    Start-Sleep -Milliseconds 350

    try { $Host.UI.RawUI.CursorSize = 25 } catch { $null = $_ }
}

function Show-Banner {
    Clear-Host
    Write-Host ""

    $bannerTemplate = @"
                14^^14^414^^14^^14^^141414^^1^14^^
                14^^141414^^1^^414^^14^41^^4111^^4
                1^^^1^1^1^^^1^^^1^^^1^1^1^^^111^^^
14141^4^14^414^_14^4141414^^1114^414^41^4^1^4^14_41^4^1^^414^^14^_
14_4114114141414141414_41^^411141414^^11411141141411411_^114^^14^_
1^1^1^^^1^1^1^^11^^^1^1^1^^^111^^^1^1111^11^^^1^1^1^^^1^^^1^^^1^1^
"@
    $banner = Expand-RetroArt -Template $bannerTemplate
    foreach ($line in ($banner -split "`r?`n")) {
        Write-Centered $line -ForegroundColor Green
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
        Write-Centered $sysLine -ForegroundColor DarkCyan
    }
    if ($Script:IsCrossAccountElevation) {
        Write-Centered ("{0} Cross-account UAC detected: HKCU (per-user) tweaks are blocked to protect the interactive user profile." -f $Script:GlyphWarn) -ForegroundColor Yellow
    }
    Write-Host ""
}

function Confirm-Action {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message
    )

    $response = Read-Host ("{0} (Y/N)" -f $Message)
    return ($response -eq "Y" -or $response -eq "y")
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

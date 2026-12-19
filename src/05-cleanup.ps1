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

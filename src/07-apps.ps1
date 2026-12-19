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

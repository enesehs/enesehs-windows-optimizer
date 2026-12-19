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

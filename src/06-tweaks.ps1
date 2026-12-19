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

# ==============================================================================
# Optimizer.Tests.ps1 - Pester v5 Unit, Failure-Injection & Regression Tests
# ==============================================================================

BeforeAll {
    $env:ENESEHS_OPTIMIZER_TEST_MODE = "1"
    $script:RepoRoot    = Split-Path -Path $PSScriptRoot -Parent
    $script:ReleaseFile = Join-Path $script:RepoRoot "releases\Enesehs-Windows-Optimizer-v1.2.ps1"

    if (-not (Test-Path -Path $script:ReleaseFile)) {
        throw "Built release script not found at $script:ReleaseFile"
    }

    . $script:ReleaseFile
}

Describe "Write-Ahead Baseline, Corruption Backup & Error Boundaries" {
    BeforeEach {
        $script:FakeRegStore       = @{}
        $script:FakeKeyExists      = @{}
        $script:EmptyKeyCleanups   = New-Object System.Collections.Generic.List[object]
        $script:ServiceStartCalls  = New-Object System.Collections.Generic.List[object]
        $script:FakeServices       = @{
            "DiagTrack" = @{ Exists = $true; Status = "Running"; StartCode = 2; DelayedAutostart = 1; StartTypeLabel = "Automatic (Delayed)" }
        }
        $script:TestBaseline            = Join-Path $TestDrive ("baseline_{0}.json" -f [guid]::NewGuid().ToString("N"))
        $Script:IsCrossAccountElevation = $false

        Mock Get-RegistryValueState {
            $normPath = $Path.ToLowerInvariant()
            $k        = "$normPath|$($Name.ToLowerInvariant())"
            if (-not $script:FakeKeyExists.ContainsKey($normPath)) {
                return [PSCustomObject]@{ State = "KeyMissing"; Value = $null; ValueKind = $null; Base64Value = $null }
            }
            if (-not $script:FakeRegStore.ContainsKey($k)) {
                return [PSCustomObject]@{ State = "ValueMissing"; Value = $null; ValueKind = $null; Base64Value = $null }
            }
            return $script:FakeRegStore[$k]
        }

        Mock Set-RegistryValueState {
            $normPath = $Path.ToLowerInvariant()
            $k        = "$normPath|$($Name.ToLowerInvariant())"
            $script:FakeKeyExists[$normPath] = $true

            $storedVal = $Value
            $b64       = $Base64Value
            if ($ValueKind -eq "DWord") {
                $storedVal = ConvertTo-RegistryDWordInt32 -Value $Value
            }
            elseif ($ValueKind -eq "Binary") {
                if ([string]::IsNullOrEmpty($b64) -and $Value -is [byte[]]) {
                    $b64 = [System.Convert]::ToBase64String($Value)
                }
                $storedVal = $null
            }

            $script:FakeRegStore[$k] = [PSCustomObject]@{
                State       = "ValuePresent"
                Value       = $storedVal
                ValueKind   = $ValueKind
                Base64Value = $b64
            }
        }

        Mock Remove-RegistryValueState {
            $k = "$($Path.ToLowerInvariant())|$($Name.ToLowerInvariant())"
            if ($script:FakeRegStore.ContainsKey($k)) {
                $script:FakeRegStore.Remove($k)
            }
        }

        Mock Remove-RegistryKeyIfEmpty {
            $normPath = $Path.ToLowerInvariant()
            $script:EmptyKeyCleanups.Add([PSCustomObject]@{ Path = $normPath; Depth = $MaxAncestorDepth })
            $hasAny = $false
            foreach ($rk in $script:FakeRegStore.Keys) {
                if ($rk.StartsWith("$normPath|")) { $hasAny = $true; break }
            }
            if (-not $hasAny -and $script:FakeKeyExists.ContainsKey($normPath)) {
                $script:FakeKeyExists.Remove($normPath)
            }
        }

        Mock Get-ServiceStartupState {
            if ($script:FakeServices.ContainsKey($Name)) {
                return [PSCustomObject]$script:FakeServices[$Name]
            }
            return [PSCustomObject]@{ Exists = $false; Status = "Missing"; StartCode = -1; DelayedAutostart = 0; StartTypeLabel = "Not Installed" }
        }

        Mock Set-ServiceStartupState {
            $script:ServiceStartCalls.Add([PSCustomObject]@{
                Name             = $Name
                StartCode        = $StartCode
                DelayedAutostart = $DelayedAutostart
                StartIfEnabled   = [bool]$StartIfEnabled
            })
            if ($script:FakeServices.ContainsKey($Name)) {
                $script:FakeServices[$Name].StartCode        = $StartCode
                $script:FakeServices[$Name].DelayedAutostart = $DelayedAutostart
            }
        }
    }

    It "Persists baseline WRITE-AHEAD before any mutation even if target #2 throws mid-apply" {
        $script:WriteCalls = 0
        Mock Set-RegistryValueState {
            $script:WriteCalls++
            # Verify baseline.json is ALREADY on disk before the very first registry write!
            if (-not (Test-Path -Path $script:TestBaseline)) {
                throw "Write-ahead violated: baseline.json did not exist before mutation!"
            }
            if ($script:WriteCalls -eq 2) {
                throw "Simulated mid-apply failure / power loss"
            }
        }

        $tw = @{
            Id      = "test.writeahead"
            Name    = "Test WriteAhead"
            Targets = @(
                @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\TestWA"; Name = "A"; Value = 1; ValueKind = "DWord" },
                @{ Type = "Registry"; Path = "HKLM:\SOFTWARE\TestWA"; Name = "B"; Value = 2; ValueKind = "DWord" }
            )
        }

        $res = Invoke-TweakApply -Tweak $tw -BaselinePath $script:TestBaseline -OsBuild 26100
        $res.Success | Should -BeFalse
        $res.Message | Should -Match "Simulated mid-apply failure"

        (Test-Path -Path $script:TestBaseline) | Should -BeTrue
        $bl = Get-OptimizerBaseline -BaselinePath $script:TestBaseline
        $bl.Entries.ContainsKey("reg|hklm:\software\testwa|a") | Should -BeTrue
        $bl.Entries.ContainsKey("reg|hklm:\software\testwa|b") | Should -BeTrue
    }

    It "Backs up corrupted baseline.json as .corrupt.* instead of silently wiping it" {
        $corruptJson = "{ broken-json-not-valid"
        Set-Content -Path $script:TestBaseline -Value $corruptJson -Encoding UTF8 -NoNewline

        $bl = Get-OptimizerBaseline -BaselinePath $script:TestBaseline
        $bl.Entries.Count | Should -Be 0

        $backups = @(Get-ChildItem -Path $TestDrive -Filter ("{0}.corrupt.*" -f (Split-Path -Leaf $script:TestBaseline)))
        $backups.Count | Should -Be 1
        (Get-Content -Path $backups[0].FullName -Raw) | Should -Be $corruptJson
    }

    It "Catches exceptions thrown inside CustomApply and CustomRevert cleanly" {
        $throwingTweak = @{
            Id           = "test.customthrow"
            Name         = "Custom Throw"
            CustomApply  = { param($bp) throw "BoomApply" }
            CustomRevert = { param($bp) throw "BoomRevert" }
            CustomTest   = { return "NotApplied" }
        }

        $a = Invoke-TweakApply -Tweak $throwingTweak -BaselinePath $script:TestBaseline -OsBuild 26100
        $a.Success | Should -BeFalse
        $a.Message | Should -Match "BoomApply"

        $r = Invoke-TweakRevert -Tweak $throwingTweak -BaselinePath $script:TestBaseline -OsBuild 26100
        $r.Success | Should -BeFalse
        $r.Message | Should -Match "BoomRevert"
    }

    It "Blocks HKCU tweaks under cross-account UAC elevation while allowing HKLM tweaks" {
        $Script:IsCrossAccountElevation = $true

        $hkcuTweak = $Script:Tweaks | Where-Object { $_.Id -eq "explorer.power_user" } | Select-Object -First 1
        $resHkcu   = Invoke-TweakApply -Tweak $hkcuTweak -BaselinePath $script:TestBaseline -OsBuild 26100
        $resHkcu.Success | Should -BeFalse
        $resHkcu.Message | Should -Match "different admin account"
        Should -Invoke Set-RegistryValueState -Times 0

        $hklmTweak = $Script:Tweaks | Where-Object { $_.Id -eq "win11.widgets" } | Select-Object -First 1
        $resHklm   = Invoke-TweakApply -Tweak $hklmTweak -BaselinePath $script:TestBaseline -OsBuild 26100
        $resHklm.Success | Should -BeTrue
    }

    It "Handles KeyMissing, ValueMissing, ValuePresent (DWord+Binary) and ancestor CLSID cleanup" {
        # 1. Classic Menu KeyMissing with CleanupAncestorDepth = 1
        $classic = $Script:Tweaks | Where-Object { $_.Id -eq "explorer.classic_menu" } | Select-Object -First 1
        (Invoke-TweakApply -Tweak $classic -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        (Invoke-TweakRevert -Tweak $classic -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        ($script:EmptyKeyCleanups | Where-Object { $_.Depth -eq 1 }).Count | Should -BeGreaterOrEqual 1

        # 2. ValueMissing does NOT write 0 on revert
        $script:FakeKeyExists["hkcu:\software\testapp"] = $true
        $twMissing = @{
            Id      = "test.valmissing"
            Name    = "Test ValueMissing"
            Targets = @(
                @{ Type = "Registry"; Path = "HKCU:\Software\TestApp"; Name = "OptIn"; Value = 0; ValueKind = "DWord" }
            )
        }
        (Invoke-TweakApply -Tweak $twMissing -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        (Invoke-TweakRevert -Tweak $twMissing -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        (Get-RegistryValueState -Path "HKCU:\Software\TestApp" -Name "OptIn").State | Should -Be "ValueMissing"

        # 3. ValuePresent Binary + DWord preserves first-touch baseline across re-apply
        $origBytes = [byte[]](0x9E, 0x3E, 0x07, 0x80, 0x12, 0x00, 0x00, 0x00)
        $origB64   = [System.Convert]::ToBase64String($origBytes)
        Set-RegistryValueState -Path "HKCU:\Control Panel\Desktop" -Name "UserPreferencesMask" -Value $origBytes -ValueKind "Binary" -Base64Value $origB64
        Set-RegistryValueState -Path "HKCU:\Software\Test" -Name "HideFileExt" -Value 1 -ValueKind "DWord"

        $twPresent = @{
            Id      = "test.present"
            Name    = "Test Present"
            Targets = @(
                @{ Type = "Registry"; Path = "HKCU:\Software\Test"; Name = "HideFileExt"; Value = 0; ValueKind = "DWord" },
                @{ Type = "Registry"; Path = "HKCU:\Control Panel\Desktop"; Name = "UserPreferencesMask"; Value = ([byte[]](0x90, 0x12, 0x03, 0x80, 0x10, 0x00, 0x00, 0x00)); ValueKind = "Binary"; Base64Value = "kBIDgBAAAAA=" }
            )
        }

        (Invoke-TweakApply -Tweak $twPresent -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        (Invoke-TweakApply -Tweak $twPresent -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        (Invoke-TweakRevert -Tweak $twPresent -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue

        (Get-RegistryValueState -Path "HKCU:\Software\Test" -Name "HideFileExt").Value | Should -Be 1
        (Get-RegistryValueState -Path "HKCU:\Control Panel\Desktop" -Name "UserPreferencesMask").Base64Value | Should -Be $origB64
    }

    It "Saves and restores Service StartCode, DelayedAutostart, and restarts previously running service" {
        $tw = @{
            Id      = "test.service"
            Name    = "Test Service"
            Targets = @(
                @{ Type = "Service"; Name = "DiagTrack"; TargetStartCode = 4 }
            )
        }

        (Invoke-TweakApply -Tweak $tw -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        $script:FakeServices["DiagTrack"].StartCode | Should -Be 4

        (Invoke-TweakRevert -Tweak $tw -BaselinePath $script:TestBaseline -OsBuild 26100).Success | Should -BeTrue
        $script:FakeServices["DiagTrack"].StartCode        | Should -Be 2
        $script:FakeServices["DiagTrack"].DelayedAutostart | Should -Be 1
        $lastCall = $script:ServiceStartCalls[$script:ServiceStartCalls.Count - 1]
        $lastCall.StartIfEnabled | Should -BeTrue
    }

    It "Handles unsigned 0xffffffff DWord values without OverflowException" {
        (ConvertTo-RegistryDWordInt32 -Value 0xffffffff)          | Should -Be -1
        (ConvertTo-RegistryDWordInt32 -Value ([uint32]4294967295)) | Should -Be -1
        (ConvertTo-RegistryDWordInt32 -Value 5)                   | Should -Be 5
    }

    It "Counts Undo badge by tweak groups rather than raw target entries" {
        $bl = @{
            SchemaVersion = 2
            Entries       = @{
                "reg|a|1" = @{ TweakId = "privacy.tracking"; TweakName = "Tracking" }
                "reg|a|2" = @{ TweakId = "privacy.tracking"; TweakName = "Tracking" }
                "reg|b|1" = @{ TweakId = "explorer.power_user"; TweakName = "Explorer" }
            }
        }
        (Get-BaselineGroups -Baseline $bl).Count | Should -Be 2
    }

    It "Applies, verifies (including MaxNegativeCacheTtl), and reverts Network Latency via InterfaceGuid" {
        Mock Get-ActiveNetworkInterfaceGuids { return @("{11111111-2222-3333-4444-555555555555}") }
        $netTw = $Script:Tweaks | Where-Object { $_.Id -eq "network.latency" } | Select-Object -First 1

        $apply = Invoke-TweakApply -Tweak $netTw -BaselinePath $script:TestBaseline -OsBuild 26100
        $apply.Success | Should -BeTrue
        (Get-TweakState -Tweak $netTw -OsBuild 26100) | Should -Be "Applied"

        # Verify CustomTest detects missing/changed MaxNegativeCacheTtl (parity with CustomApply)
        Set-RegistryValueState -Path "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\Parameters" -Name "MaxNegativeCacheTtl" -Value 99 -ValueKind "DWord"
        (Get-TweakState -Tweak $netTw -OsBuild 26100) | Should -Be "Partial"

        $rev = Invoke-TweakRevert -Tweak $netTw -BaselinePath $script:TestBaseline -OsBuild 26100
        $rev.Success | Should -BeTrue
        $iface = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\{11111111-2222-3333-4444-555555555555}"
        (Get-RegistryValueState -Path $iface -Name "TCPNoDelay").State | Should -Be "KeyMissing"
    }
}

Describe "DNS Physical Filtering, Reversible DNS Baseline & Locale-Safe Power GUID" {
    It "Filters out VPN and virtual adapters while keeping physical Ethernet/Wi-Fi" {
        $vpn   = [PSCustomObject]@{ Name = "Tailscale"; InterfaceDescription = "Tailscale Tunnel"; Virtual = $false }
        $hv    = [PSCustomObject]@{ Name = "vEthernet (WSL)"; InterfaceDescription = "Hyper-V Virtual Ethernet Adapter"; Virtual = $true }
        $wg    = [PSCustomObject]@{ Name = "wg0"; InterfaceDescription = "WireGuard Tunnel"; Virtual = $false }
        $eth   = [PSCustomObject]@{ Name = "Ethernet"; InterfaceDescription = "Intel(R) Ethernet Controller I225-V"; Virtual = $false }

        (Test-IsVirtualOrVpnAdapter -Adapter $vpn) | Should -BeTrue
        (Test-IsVirtualOrVpnAdapter -Adapter $hv)  | Should -BeTrue
        (Test-IsVirtualOrVpnAdapter -Adapter $wg)  | Should -BeTrue
        (Test-IsVirtualOrVpnAdapter -Adapter $eth) | Should -BeFalse
    }

    It "Saves write-ahead Dns baseline and restores prior static IPv4 servers" {
        $testBl = Join-Path $TestDrive ("dns_bl_{0}.json" -f [guid]::NewGuid().ToString("N"))
        $script:RestoredDnsArgs = $null

        Mock Get-PhysicalActiveAdapters {
            return @([PSCustomObject]@{ Name = "Ethernet"; InterfaceGuid = "{AAAA-BBBB}" })
        }
        Mock Get-AdapterDnsState {
            return [PSCustomObject]@{
                InterfaceAlias = "Ethernet"
                IPv4Servers    = @("10.0.0.53")
                IPv6Servers    = @()
                IPv4Static     = $true
                IPv6Static     = $false
            }
        }
        Mock Set-DnsClientServerAddress { }
        Mock Clear-DnsClientCache { }
        Mock Set-AdapterDnsState {
            $script:RestoredDnsArgs = @{ Alias = $InterfaceAlias; IPv4 = $IPv4Servers; Static = $IPv4Static }
        }

        $preset = (Get-DnsPresetCatalog | Where-Object { $_.Id -eq "cloudflare" } | Select-Object -First 1)
        $res    = Invoke-ApplyDnsPreset -Preset $preset -BaselinePath $testBl
        $res.Success | Should -BeTrue

        $bl = Get-OptimizerBaseline -BaselinePath $testBl
        $entry = $bl.Entries["dns|{aaaa-bbbb}"]
        $entry.Type       | Should -Be "Dns"
        $entry.IPv4Static | Should -BeTrue
        $entry.IPv4Servers[0] | Should -Be "10.0.0.53"

        Restore-TargetFromBaselineEntry -Entry $entry
        $script:RestoredDnsArgs.Static  | Should -BeTrue
        $script:RestoredDnsArgs.IPv4[0] | Should -Be "10.0.0.53"
    }

    It "Resolves saved Ultimate Performance GUID independent of Windows display language" {
        $testBl = Join-Path $TestDrive ("pwr_bl_{0}.json" -f [guid]::NewGuid().ToString("N"))
        $fakeGuid = "12345678-1234-1234-1234-123456789abc"
        Save-OptimizerBaseline -BaselinePath $testBl -Baseline @{
            SchemaVersion = 2
            Entries       = @{
                "custom|perf.ultimate_power" = @{
                    Type             = "Custom"
                    TweakId          = "perf.ultimate_power"
                    TweakName        = "Ultimate"
                    PreviousPlanGuid = $Script:BalancedPowerPlanGuid
                    UltimatePlanGuid = $fakeGuid
                }
            }
        }

        Mock Get-AllPowerPlanGuids { return @($Script:BalancedPowerPlanGuid, $fakeGuid) }
        (Get-SavedUltimatePowerPlanGuid -BaselinePath $testBl) | Should -Be $fakeGuid
    }
}

Describe "Junction-Safe Deduplicated File Cleanup" {
    It "Deduplicates identical paths case-insensitively" {
        $p1 = Join-Path $TestDrive "DupFolder"
        $p2 = ($p1 + "\").ToLowerInvariant()
        $unique = Resolve-UniquePaths -Paths @($p1, $p2, "  ", "")
        $unique.Count | Should -Be 1
    }

    It "Never includes Prefetch, GPU shader caches, or Windows.old in cleanup categories" {
        $allPaths = @(Get-CleanupCategories | ForEach-Object { $_.Paths })
        foreach ($p in $allPaths) {
            $p | Should -Not -Match "Prefetch"
            $p | Should -Not -Match "DXCache"
            $p | Should -Not -Match "GLCache"
            $p | Should -Not -Match "DxCache"
            $p | Should -Not -Match "Windows\.old"
            $p | Should -Not -Match "WINDOWS\.~BT"
        }
    }

    It "Deletes regular files accurately and skips NTFS directory junctions without touching target files" {
        $cleanRoot  = Join-Path $TestDrive "CleanSandbox"
        $subDir     = Join-Path $cleanRoot "EmptySub"
        $outsideDir = Join-Path $TestDrive "ProtectedTarget"
        $junction   = Join-Path $cleanRoot "EvilJunction"

        New-Item -Path $subDir     -ItemType Directory -Force | Out-Null
        New-Item -Path $outsideDir -ItemType Directory -Force | Out-Null
        Set-Content -Path (Join-Path $cleanRoot "a.tmp")    -Value ("x" * 100) -NoNewline
        Set-Content -Path (Join-Path $subDir "b.tmp")       -Value ("y" * 200) -NoNewline
        Set-Content -Path (Join-Path $outsideDir "keep.txt") -Value "DO_NOT_DELETE" -NoNewline

        New-Item -ItemType Junction -Path $junction -Target $outsideDir | Out-Null

        $res = Clear-PathContentsSafely -Paths @($cleanRoot)
        $res.DeletedFiles         | Should -Be 2
        $res.ReclaimedBytes       | Should -BeGreaterOrEqual 300
        $res.SkippedReparsePoints | Should -BeGreaterOrEqual 1

        (Test-Path -Path (Join-Path $outsideDir "keep.txt")) | Should -BeTrue
        (Test-Path -Path $cleanRoot)                         | Should -BeTrue
        (Test-Path -Path $subDir)                            | Should -BeFalse
    }
}

Describe "Formatting, Categories, Selection Parser & Security Guards" {
    It "Formats elapsed duration above 1 hour without wrapping" {
        (Format-ElapsedDuration -Elapsed (New-TimeSpan -Minutes 4 -Seconds 22))              | Should -Be "04:22"
        (Format-ElapsedDuration -Elapsed (New-TimeSpan -Hours 1 -Minutes 5 -Seconds 9))      | Should -Be "01:05:09"
    }

    It "Separates Explorer tweaks from Gaming and marks Location as Moderate" {
        $classic  = $Script:Tweaks | Where-Object { $_.Id -eq "explorer.classic_menu" } | Select-Object -First 1
        $location = $Script:Tweaks | Where-Object { $_.Id -eq "privacy.location" }      | Select-Object -First 1
        $tracking = $Script:Tweaks | Where-Object { $_.Id -eq "privacy.tracking" }      | Select-Object -First 1

        $classic.Category | Should -Be "Explorer"
        $location.Risk    | Should -Be "Moderate"
        $tracking.Risk    | Should -Be "Safe"
        ($tracking.Targets | Where-Object { $_.Name -eq "DisableLocation" }).Count | Should -Be 0
    }

    It "Parses comma lists, ranges, safe, all, and cancel cleanly" {
        (Read-MultiSelection -InputText "0" -MaxIndex 10).Cancelled | Should -BeTrue
        (Read-MultiSelection -InputText "all" -MaxIndex 4).Indices  | Should -Be @(1, 2, 3, 4)
        (Read-MultiSelection -InputText "safe" -MaxIndex 10 -SafeIndices @(1, 2, 5)).Indices | Should -Be @(1, 2, 5)
        (Read-MultiSelection -InputText "1, 3, 5-7, 3" -MaxIndex 10).Indices | Should -Be @(1, 3, 5, 6, 7)
    }

    It "Keeps all Xbox items out of SafeDefault" {
        $xboxApps = @(Get-BloatwareCatalog | Where-Object { $_.Group -eq "Xbox" })
        $xboxApps.Count | Should -BeGreaterThan 0
        foreach ($a in $xboxApps) { $a.SafeDefault | Should -BeFalse }

        $xboxSvcs = @(Get-ServicesCatalog | Where-Object { $_.Group -eq "Xbox" })
        $xboxSvcs.Count | Should -BeGreaterThan 0
        foreach ($s in $xboxSvcs) { $s.SafeDefault | Should -BeFalse }
    }

    It "Enforces hardened release invariants (tag-pinned URL, SIDs, no KMS/hosts/Security log wipe)" {
        $raw = Get-Content -Path $script:ReleaseFile -Raw
        $raw | Should -Match "enesehs-windows-optimizer/v1\.2/releases/Enesehs-Windows-Optimizer-v1\.2\.ps1"
        $raw | Should -Match "\*S-1-5-32-544"
        $raw | Should -Match "\*S-1-5-32-545"
        $raw | Should -Not -Match "kms8\.msguides\.com"
        $raw | Should -Not -Match "a\.dove\.isdumb\.one"
        $raw | Should -Not -Match "Users:\(OI\)\(CI\)F"
        $raw | Should -Not -Match "\[IntPtr\]::new\(-1\)"
        $raw | Should -Not -Match "wevtutil\.exe el"
        $raw | Should -Not -Match '"Previous Installations"'
    }
}

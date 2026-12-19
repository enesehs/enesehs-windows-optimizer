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

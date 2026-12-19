<#
.SYNOPSIS
    Deterministic single-file bundler for Enesehs's Windows Optimizer.
.DESCRIPTION
    Concatenates src/*.ps1 in sorted order into releases/Enesehs-Windows-Optimizer-v<Version>.ps1
    and writes a companion .sha256 checksum file. Produces byte-for-byte identical output to scripts/build.py.
.PARAMETER Check
    Verify that the committed release file and .sha256 match src/*.ps1 without modifying files.
#>
param(
    [switch]$Check
)

$ErrorActionPreference = "Stop"

$repoRoot    = Split-Path -Path $PSScriptRoot -Parent
$srcDir      = Join-Path $repoRoot "src"
$releasesDir = Join-Path $repoRoot "releases"

$modulePaths = @(Get-ChildItem -Path $srcDir -Filter "*.ps1" -File | Sort-Object -Property Name)
if ($modulePaths.Count -eq 0) {
    throw ("No .ps1 modules found in {0}" -f $srcDir)
}

$bootstrapRaw = [System.IO.File]::ReadAllText($modulePaths[0].FullName, [System.Text.Encoding]::UTF8)
$verMatch     = [regex]::Match($bootstrapRaw, '(?m)^\$Script:Version\s*=\s*"([^"]+)"')
if (-not $verMatch.Success) {
    throw ("Could not find `$Script:Version in {0}" -f $modulePaths[0].FullName)
}
$version = $verMatch.Groups[1].Value

$headerLines = @(
    "# ==============================================================================",
    ("# Enesehs's Windows Optimizer v{0}" -f $version),
    "# Auto-generated single-file distribution from src/*.ps1",
    "# Repository: https://github.com/enesehs/enesehs-windows-optimizer",
    "# License:    MIT License",
    "# DO NOT EDIT DIRECTLY - edit src/*.ps1 and run scripts/build.ps1 or scripts/build.py",
    "# =============================================================================="
)

$parts = New-Object System.Collections.Generic.List[string]
$parts.Add(($headerLines -join "`n"))

foreach ($mod in $modulePaths) {
    $raw = [System.IO.File]::ReadAllText($mod.FullName, [System.Text.Encoding]::UTF8)
    $raw = $raw.Replace("`r`n", "`n").Replace("`r", "`n")

    for ($i = 0; $i -lt $raw.Length; $i++) {
        if ([int]$raw[$i] -gt 127) {
            throw ("Non-ASCII character U+{0:X4} found in {1} at offset {2}. Keep src/*.ps1 pure 7-bit ASCII." -f [int]$raw[$i], $mod.Name, ($i + 1))
        }
    }

    $body = $raw.TrimEnd("`n")
    $parts.Add(("`n#region {0}`n{1}`n#endregion {0}" -f $mod.Name, $body))
}

$bundleText  = ($parts -join "`n") + "`n"
$utf8NoBom   = New-Object System.Text.UTF8Encoding($false)
$bundleBytes = $utf8NoBom.GetBytes($bundleText)

$sha256 = [System.Security.Cryptography.SHA256]::Create()
try {
    $hashBytes = $sha256.ComputeHash($bundleBytes)
    $digest    = ([System.BitConverter]::ToString($hashBytes)).Replace("-", "").ToLowerInvariant()
}
finally {
    $sha256.Dispose()
}

$outName  = "Enesehs-Windows-Optimizer-v{0}.ps1" -f $version
$outPath  = Join-Path $releasesDir $outName
$shaPath  = Join-Path $releasesDir ($outName + ".sha256")
$shaText  = "{0}  {1}`n" -f $digest, $outName
$shaBytes = $utf8NoBom.GetBytes($shaText)

if ($Check) {
    if (-not (Test-Path -Path $outPath)) {
        throw ("DRIFT: Missing built artifact {0}" -f $outPath)
    }
    $actualBytes = [System.IO.File]::ReadAllBytes($outPath)
    $same = ($actualBytes.Length -eq $bundleBytes.Length)
    if ($same) {
        for ($i = 0; $i -lt $bundleBytes.Length; $i++) {
            if ($actualBytes[$i] -ne $bundleBytes[$i]) { $same = $false; break }
        }
    }
    if (-not $same) {
        throw ("DRIFT: {0} does not match src/*.ps1. Run scripts/build.ps1 or scripts/build.py." -f $outPath)
    }
    if (-not (Test-Path -Path $shaPath)) {
        throw ("DRIFT: Missing checksum file {0}" -f $shaPath)
    }
    $actualSha = [System.IO.File]::ReadAllText($shaPath, $utf8NoBom)
    if ($actualSha -ne $shaText) {
        throw ("DRIFT: {0} does not match computed SHA-256." -f $shaPath)
    }
    Write-Host ("OK: {0} matches src/*.ps1 ({1} modules, {2} bytes, sha256={3}...)" -f $outName, $modulePaths.Count, $bundleBytes.Length, $digest.Substring(0, 12)) -ForegroundColor Green
    exit 0
}

if (-not (Test-Path -Path $releasesDir)) {
    New-Item -ItemType Directory -Path $releasesDir -Force | Out-Null
}

[System.IO.File]::WriteAllBytes($outPath, $bundleBytes)
[System.IO.File]::WriteAllBytes($shaPath, $shaBytes)

Write-Host ("Built releases/{0} ({1} modules, {2} bytes)" -f $outName, $modulePaths.Count, $bundleBytes.Length) -ForegroundColor Green
Write-Host ("SHA256: {0}" -f $digest) -ForegroundColor Cyan

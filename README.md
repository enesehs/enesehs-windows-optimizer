<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="path/white.svg" />
    <source media="(prefers-color-scheme: light)" srcset="path/black.svg" />
    <img src="path/white.svg" alt="Enesehs Windows Optimizer" width="900" />
  </picture>
</p>
<p align="center">
  <a href="https://github.com/enesehs/enesehs-windows-optimizer/releases"><img src="https://img.shields.io/github/v/release/enesehs/enesehs-windows-optimizer?style=for-the-badge&logo=github&color=blue" alt="Release"></a>
  <a href="https://github.com/enesehs/enesehs-windows-optimizer/releases"><img src="https://img.shields.io/github/downloads/enesehs/enesehs-windows-optimizer/total?style=for-the-badge&logo=github&color=green" alt="Downloads"></a>
  <a href="https://github.com/enesehs/enesehs-windows-optimizer/stargazers"><img src="https://img.shields.io/github/stars/enesehs/enesehs-windows-optimizer?style=for-the-badge&logo=github&color=yellow" alt="Stars"></a>
  <a href="https://github.com/enesehs/enesehs-windows-optimizer/blob/main/LICENSE"><img src="https://img.shields.io/github/license/enesehs/enesehs-windows-optimizer?style=for-the-badge&color=purple" alt="License"></a>
</p>
<p align="center">
  <img src="https://img.shields.io/badge/Windows-10%20%7C%2011-0078D6?style=for-the-badge&logo=windows" alt="Windows">
  <img src="https://img.shields.io/badge/Windows%20PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell&logoColor=white" alt="Windows PowerShell 5.1">
</p>

<p align="center">
  A zero-dependency, retro-TUI Windows PowerShell optimization toolkit for Windows 10 &amp; 11 with live <code>[ON]/[OFF]</code> state inspection, write-ahead 3-state Registry, Service &amp; DNS rollback, junction-safe cleanup, and policy-backed Windows 11 essentials.
</p>

---

## Quick Start

Run the following command in PowerShell (automatically uses Windows PowerShell 5.1 and requests Administrator privileges):

```powershell
irm enesehs.dev/win | iex
```

Or download `Enesehs-Windows-Optimizer-v1.2.ps1` (and verify its `.sha256` checksum) from the [Releases](https://github.com/enesehs/enesehs-windows-optimizer/releases) page.

---

## What's New in v1.2

- **Write-Ahead 3-State Rollback Engine & Undo Menu:** Captures and atomically saves the original pre-optimizer state (`KeyMissing`, `ValueMissing`, `ValuePresent` + Base64 binary, Service `StartType`/`DelayedAutostart`/`WasRunning`, and Physical NIC IPv4/IPv6 DNS) to `%LOCALAPPDATA%\EnesehsWindowsOptimizer\Backups\baseline.json` **before** applying any change. Corrupted baseline files are backed up as `.corrupt.<timestamp>` rather than overwritten.
- **Cross-Account UAC & PowerShell 5.1 Guards:** Detects when elevated under a different administrator account than the interactive desktop user and blocks `HKCU` tweaks to avoid modifying the wrong profile; auto-relaunches into Windows PowerShell 5.1 if invoked from PowerShell 7+ so `Checkpoint-Computer`/Appx/WMI cmdlets behave reliably. Fallback elevation URL is pinned to release tag `v1.2`.
- **Policy-Backed Windows 11 Essentials & Dedicated Explorer Category:** Official Group Policy toggles for integrated Copilot (with standalone 24H2 Copilot app selectable in Bloatware Manager), Widgets, Start Menu Ads & Consumer Apps, Bing Search, plus a dedicated **File Explorer & Shell UX** category (Classic Context Menu with parent CLSID cleanup, File Extensions, Launch to This PC).
- **Selectable Bloatware & Services Managers:** Pick specific items (`1,3,5-8`) or use `safe` — **Xbox / Game Pass apps and services are preserved by default**.
- **Junction-Safe, Deduplicated Cleanup:** Never follows NTFS junctions/symlinks, deduplicates overlapping `%TEMP%` paths, protects `Prefetch`, GPU shader caches (`DXCache`/`GLCache`), `Windows.old`, and user `.log`/`.bak`/`.old` files, and offers a Windows Disk Cleanup (`cleanmgr.exe`) launcher for TrustedInstaller-owned system archives.
- **Locale-Independent & Verified Hardening:** Persisted GUID tracking for Ultimate Performance (works on Turkish & all non-English Windows without duplicating plans), SID-based `icacls` (`*S-1-5-32-544`/`*S-1-5-32-545`) with exit-code verification for MSI 2502/2503 repair, confirmed-only Network Stack Reset with static-IP/RDP warnings, Event Log archiving restricted strictly to `Application`/`System` (never touches `Security` log), and Microsoft-recommended Automatic Pagefile inspection/reset.
- **Modular Source + Deterministic Single-File Build & CI:** Clean pure-ASCII `src/*.ps1` modules compiled via `scripts/build.ps1` / `scripts/build.py` into an obfuscation-free single `.ps1` release verified by GitHub Actions (`PSScriptAnalyzer` + `Pester v5`).

---

## Screenshots

<p align="center">
  <img src="path/screenshots/screenshots1.png" alt="Main Menu" width="49%"/>
  <img src="path/screenshots/screenshots2.png" alt="Tweaks Menu" width="49%"/>
</p>

---

## Features

### System Maintenance & Diagnostics

| Feature | Description |
|---------|-------------|
| **Automatic System Optimization** | Unattended safe sequence: Temp-only Disk Cleanup (preserves `Windows.old` & Recycle Bin, restores `StateFlags0001`), Online Volume Scan, `DISM RestoreHealth -> SFC -> ComponentCleanup`, Update Check, Defender Quick Scan, RAM Usage & S.M.A.R.T. Disk Health |
| **System File Repair** | Runs `DISM /RestoreHealth` **before** `sfc /scannow` and `StartComponentCleanup`, checking real exit codes |
| **Disk Health & Repair** | Online `Repair-Volume -Scan` with read-only `chkdsk` fallback and S.M.A.R.T. reliability counters |
| **System Diagnostics** | Hardware & OS Overview, WinSAT Performance Scores (with optional refresh), and read-only Windows License Diagnostics |

### Safe File Cleanup

| Category | Default (`safe`) | Notes |
|----------|------------------|-------|
| **User & System Temp + Crash Dumps** | Included | Deduplicates `%TEMP%` and `%LOCALAPPDATA%\Temp`, skips NTFS junctions |
| **Windows Update & Delivery Optimization Cache** | Included | Safely pauses and restarts `wuauserv`/`bits` |
| **Recycle Bin** | Included | Empties Recycle Bin |
| **Browser Caches (Edge, Chrome, Brave, Firefox)** | Optional | Preserves logins/cookies; close browsers first |
| **NVIDIA Driver Installer Cache** | Optional | Cleans installer downloads only; active GPU shader caches untouched |
| **Windows Disk Cleanup GUI (`[W]`)** | Manual | Launches `cleanmgr.exe` so Windows safely handles `Windows.old` / TrustedInstaller files |

### Windows Tweaks & Win11 Essentials (Write-Ahead Reversible `[ON]/[OFF]`)

| Group | Included Tweaks & Tools |
|-------|-------------------------|
| **Privacy & Win11 Essentials** | Telemetry, Activity/Ads/Tailored/Typing Data (`Safe`), Windows Location Policy (`Moderate`), Integrated Copilot Policy, Widgets Policy, Start Menu Ads & Consumer Apps, Bing Search, Cortana (Win10 only) |
| **Performance & Power** | Ultimate Performance Power Plan (locale-safe GUID, `Moderate` for laptops), Visual Effects Optimizer, Search Indexing (`WSearch`), Virtual Memory Inspector & Automatic Reset, SSD TRIM / HDD Defrag |
| **Gaming Optimizations** | Gaming Mode / Raw Mouse / MMCSS Priority (preserves VRR/Auto HDR), Game DVR / Game Bar, Optional Fullscreen Optimizations |
| **File Explorer & Shell UX** | Classic Right-Click Context Menu (Win11, cleans empty parent CLSID key on revert), Explorer Power-User Tweaks (Show File Extensions + Launch to This PC) |
| **Network & DNS Presets** | Network Latency (`InterfaceGuid` physical NICs), Reversible Physical-NIC DNS Presets (**AdGuard**, **Cloudflare**, **Cloudflare Security**, **Quad9**, **Google**, **Restore Original DNS**, **Reset to DHCP** — VPN/virtual adapters excluded), Confirmed Internet Stack Repair (warns on static IPs & RDP/SSH) |
| **Selectable Bloatware & Services** | Multi-select (`1,3,5-8`, `safe`, `all`) preserving Xbox / Game Pass in `safe` mode, plus optional 24H2 Copilot app removal and write-ahead service rollback (restarts previously running services on revert) |
| **System Tools & Recovery** | System Restore Point (restores frequency policy in `finally`), Undo / Restore Applied Tweaks, SID-based MSI 2502/2503 Fix, Application/System Event Log Archive & Clear (excludes `Security`), Startup Overview |

### Tweak Apps (Multi-Select Winget Catalog)

Install one or multiple apps at once (`1,4,6` or `1-3`) or run confirmed `[U]` (`winget upgrade --all`) directly in-console with truthful exit-code reporting:

- **NanaZip**, **Nilesoft Shell**, **EarTrumpet**, **Everything**, **ExplorerBlurMica**, **PowerToys**, **QuickLook**, **UniGetUI**, **Windhawk**, **Bulk Crap Uninstaller**, **Revo Uninstaller**, **qBittorrent**, **Playnite**, **Syncthing**, **Bulk Rename Utility**, **AltSnap**, **Deskflow**, **System Informer**, **LocalSend**, **Flow Launcher**, and **Chrome Remote Desktop**.

---

## Requirements

- **Operating System**: Windows 10 (1803+) or Windows 11 (22H2 / 23H2 / 24H2 / 25H2)
- **PowerShell**: Windows PowerShell 5.1 (if launched from PowerShell 7+, the script automatically relaunches in Windows PowerShell 5.1 for full `Checkpoint-Computer`/Appx/WMI compatibility)
- **Permissions**: Administrator privileges (requested automatically on launch; elevating with the same interactive user account is recommended for `HKCU` tweaks)
- **Internet**: Required only for `irm | iex` launch and `winget` app installations

---

## Installation Methods

### Method 1: One-Line Command (Recommended)

```powershell
irm enesehs.dev/win | iex
```

### Method 2: Manual Download + Checksum Verification

1. Download `Enesehs-Windows-Optimizer-v1.2.ps1` and `Enesehs-Windows-Optimizer-v1.2.ps1.sha256` from [Releases](https://github.com/enesehs/enesehs-windows-optimizer/releases)
2. Verify the SHA-256 hash:
   ```powershell
   Get-FileHash .\Enesehs-Windows-Optimizer-v1.2.ps1 -Algorithm SHA256
   ```
3. Run via Windows PowerShell 5.1:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File ".\Enesehs-Windows-Optimizer-v1.2.ps1"
   ```

### Method 3: Clone Repository

```bash
git clone https://github.com/enesehs/enesehs-windows-optimizer.git
cd enesehs-windows-optimizer/releases
powershell -NoProfile -ExecutionPolicy Bypass -File "Enesehs-Windows-Optimizer-v1.2.ps1"
```

---

## Usage

1. Launch the optimizer using one of the methods above (Admin UAC prompt appears before logs or resizing).
2. Navigate using the numbered menu:
   - **[1]** Automatic System Optimization — Unattended safe maintenance & health checks
   - **[2]** Manual System Optimization — Run individual maintenance tasks
   - **[3]** Clean Unnecessary Files — Safe, deduplicated, junction-guarded cleanup
   - **[4]** Windows Tweaks & Win11 Essentials — Categorized tweaks with live `[ON]/[OFF]/[PARTIAL]` badges
   - **[5]** Undo / Restore Applied Tweaks — Revert individual or all recorded baseline tweak groups
   - **[6]** Tweak Apps — Multi-select `winget` catalog & confirmed `winget upgrade --all`
   - **[7]** System Diagnostics — Hardware overview, WinSAT scores, read-only Windows License info
   - **[8]** About — Version, paths, and license info
   - **[0]** Exit

---

## Safety, Logs & Rollback

> **Recommended:** Create a **System Restore Point** (prompted automatically before your first tweak, or anytime under `[4] Windows Tweaks -> [8] System Tools -> [1] Create System Restore Point`).

- **Session Logs & Event Logs:** `%LOCALAPPDATA%\EnesehsWindowsOptimizer\Logs\`
- **Write-Ahead Rollback Baseline:** `%LOCALAPPDATA%\EnesehsWindowsOptimizer\Backups\baseline.json`
- **Event Log `.evtx` Archives:** `%LOCALAPPDATA%\EnesehsWindowsOptimizer\Backups\EventLogs_<timestamp>\`
- Every Registry, Service, Power Plan, and DNS change records its original state before mutating the system and can be reverted via **[5] Undo / Restore Applied Tweaks**.

---

## Development, Testing & Release Checklist

Source modules live in `src/` and are deterministically bundled (zero minification or obfuscation) into `releases/Enesehs-Windows-Optimizer-v1.2.ps1`:

```powershell
# Windows / PowerShell
./scripts/build.ps1
./scripts/build.ps1 -Check
Invoke-Pester -Path ./tests/Optimizer.Tests.ps1
```

```bash
# Linux / macOS
python3 scripts/build.py
python3 scripts/build.py --check
```

### Recommended Manual Check Before Tagging (Non-English / Turkish Windows VM)
- Verify Ultimate Performance apply/revert twice creates **zero** duplicate plans in `powercfg /list`
- Verify `Repair-MSIInstaller` SID ACLs (`*S-1-5-32-544`/`*S-1-5-32-545`) exit with code `0` on non-English Windows
- Verify DNS preset excludes active VPN/virtual adapters and `[U]` restores original static/DHCP DNS
- Verify cross-account UAC warning blocks `HKCU` tweaks cleanly

---

## Troubleshooting

| Issue | Solution |
|-------|----------|
| Script won't elevate | Right-click Windows PowerShell, select **Run as Administrator** |
| Cross-account UAC warning | Sign in with an administrator account directly to apply per-user (`HKCU`) Explorer/mouse/visual tweaks |
| Execution policy error | Run `Set-ExecutionPolicy Bypass -Scope Process` first |
| Winget not found | Install **App Installer** from the Microsoft Store |
| Need to undo changes | Open **[5] Undo / Restore Applied Tweaks** or restore from your Windows System Restore Point |

---

## Contributing

Contributions are welcome! Please:

1. Fork the repository
2. Create a feature branch (`git checkout -b feature/new-feature`)
3. Edit files under `src/` (do not hand-edit `releases/Enesehs-Windows-Optimizer-v1.2.ps1`)
4. Rebuild with `scripts/build.ps1` or `scripts/build.py` and ensure CI (`PSScriptAnalyzer` + `Pester`) passes
5. Open a Pull Request

---

## Contact

- **Email**: [enesehs@protonmail.com](mailto:enesehs@protonmail.com)
- **Website**: [enesehs.dev](https://enesehs.dev)
- **GitHub**: [github.com/enesehs](https://github.com/enesehs)

---

## License

This project is licensed under the [MIT License](LICENSE).

---

<p align="center">
  Made with care by <a href="https://enesehs.dev">enesehs</a>
</p>

# SimLink

**English** | [简体中文](README.zh-CN.md)

[![CI](https://github.com/missuo/SimLink/actions/workflows/ci.yml/badge.svg)](https://github.com/missuo/SimLink/actions/workflows/ci.yml)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)

A simple native iOS tool to switch a SIM slot's carrier bundle symlink (`Carrier1Bundle.bundle` or `Carrier2Bundle.bundle`) to **CMCC**, **CMHK**, **CTM**, or **NonPublicNetwork**, with automatic backup and one-tap restore.

> **Disclaimer:** Made for foreign-SIM speed testing. Use at your own risk. SimLink does not bundle carrier files; it only changes symlinks already on your device.

## Screenshots

<table>
  <tr>
    <th width="25%">Switch</th>
    <th width="25%">Dark Mode</th>
    <th width="25%">Backups</th>
    <th width="25%">Diagnostics</th>
  </tr>
  <tr>
    <td align="center"><img src="Docs/switch-en.png" width="220" alt="Switch" /></td>
    <td align="center"><img src="Docs/switch-dark-en.png" width="220" alt="Dark Mode" /></td>
    <td align="center"><img src="Docs/backups-en.png" width="220" alt="Backups" /></td>
    <td align="center"><img src="Docs/diagnostics-en.png" width="220" alt="Diagnostics" /></td>
  </tr>
</table>

## Highlights

- **Pure Swift + UIKit (0% SwiftUI)** with native iOS 26/27 Liquid Glass styling, inset-grouped layout, and ProMotion 120Hz support.
- **iPhone Duo ready:** Adapts cleanly to vertical side bars, asymmetric safe areas, Split View, and fold-aware two-pane layouts (Book & Tabletop poses).
- **Clean 3-tab interface:** Switch, Backups, and Diagnostics each have their own screen, with full searchable access logs.
- **Clear runtime status:** Shows the actual active access mode (`worse_query`, `hotd0g`, `Direct / TrollStore`, or `Unavailable`).
- **Auto-update + LCSign handoff:** Automatically checks GitHub Releases and hands off `SimLink-unsigned.ipa` (with SHA-256 verification) to LCSign via `loadcontroller://import`.
- **Safe by default:** Automatically backs up the current symlink before switching, verifies the new link, rolls back on errors, and keeps one automatic backup per slot plus the original link (manual backups are never touched).
- **Multilingual:** Follows system language with English, Simplified Chinese, and Traditional Chinese.
- **Drop-in upgrade:** Keeps `com.aaron.carrierswitch` Bundle ID and existing backup naming for smooth upgrades from CarrierSwitch.

## Which Build to Install

Download the latest unsigned / ad-hoc arm64 packages from [GitHub Releases](https://github.com/missuo/SimLink/releases/latest):

| Package | When to use | How to install |
| --- | --- | --- |
| `SimLink.ipa` | Standard build (tries `worse_query`, falls back to `hotd0g`) | Sideload with AltStore / SideStore / Sideloadly with App Group enabled |
| `SimLink-hotd0g-only.ipa` | Sideloaders that cannot sign App Groups (`hotd0g` only) | Sideload normally |
| `SimLink-trollstore.tipa` | TrollStore devices (direct no-sandbox access) | Install with TrollStore only |
| `SimLink-unsigned.ipa` | Raw unsigned IPA (no `_CodeSignature`) | Sign with your own certificate / signing tool |

**Compatibility:** iOS 26–27 via `worse_query` / `hotd0g`; iOS 15–18 requires the TrollStore build. Minimum deployment target: iOS 15.0 (arm64).

## How to Use

1. In iOS **Settings → Cellular → Cellular Data**, pick the SIM you use for cellular data.
2. Open **SimLink**. It detects your active data SIM automatically (you can also switch between SIM 1 and SIM 2 manually) and shows the current access mode.
   - If file access isn't ready yet and `hotd0g` needs a relay folder, tap **Choose Relay Folder** and select any regular folder under **On My iPhone**.
3. Turn on **BundleLinks Writable**, select a target carrier:
   - **China Mobile (CMCC)** — `46000`
   - **CMHK** — `45412`
   - **CTM** — `45501`
   - **NonPublicNetwork** — generic config (recommended for Qualcomm modems)
4. Check the 3 confirmations, tap **Backup & Switch**, and confirm.
5. **Restart your iPhone** for the new carrier bundle to take effect.

To revert at any time, open the **Backups** tab, tap **Restore**, and restart your iPhone. If you have changed SIMs since the backup was made, use **Restore Default for Current SIM** instead.

## Build From Source

Requires Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (plus Python 3 + Pillow only if regenerating app icons).

```bash
xcodegen generate
./Scripts/test_host.sh
./Scripts/build_ipa.sh
```

Built packages are written to `dist/`:
- `dist/SimLink.ipa`
- `dist/SimLink-hotd0g-only.ipa`
- `dist/SimLink-trollstore.tipa`
- `dist/SimLink-unsigned.ipa`

## Credits & License

- Forked and rewritten in pure UIKit from [campsv/CarrierSwitch](https://github.com/campsv/CarrierSwitch).
- Embeds the sandbox access layer (`worse_query` / `hotd0g`) from WQ Files — see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
- Released under **GPL-3.0-or-later** ([LICENSE](LICENSE)). Not affiliated with Apple, China Mobile, CMHK, or CTM.

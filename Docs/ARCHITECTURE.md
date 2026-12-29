# Architecture

## Overview

`SimLink` is a pure Swift + UIKit (0% SwiftUI) rewrite of CarrierSwitch, keeping full backward compatibility with Bundle ID (`com.aaron.carrierswitch`), App Group (`group.com.aaron.carrierswitch`), UserDefaults records, and `.carrierswitch-` backup symlink names.

## Directory Layout

| Path | Responsibility |
| --- | --- |
| `SimLink/App/AppDelegate.swift`, `SceneDelegate.swift` | Native UIKit scene lifecycle (`UIWindow`, `RootTabBarController`) |
| `SimLink/App/RootTabBarController.swift` | 3-tab shell (`Switch`, `Backups`, `Diagnostics`) plus centralized alert, summary sheet, and `UIDocumentPickerViewController` handling |
| `SimLink/App/SwitchViewController.swift` | SIM slot switcher, live symlink status, target bundle selection, `BundleLinks` permissions, pre-switch checklist, primary action |
| `SimLink/App/BackupsViewController.swift` | Dedicated backup list per SIM slot, restore & delete confirmations, swipe-to-delete, old automatic backup cleanup |
| `SimLink/App/DiagnosticsViewController.swift` | Environment inspection, access channel details (`worse_query` / `hotd0g`), copy/share export, troubleshooting actions, access log |
| `SimLink/App/OperationSummaryViewController.swift` | Native `UISheetPresentationController` completion summary |
| `SimLink/App/SimLinkUI.swift` | Restrained semantic UIKit cells and Dynamic Type typography (zero gradients, zero rainbow accents) |
| `SimLink/App/HighRefresh.swift` | ProMotion 120Hz `CAFrameRateRange` animation helpers & native haptics (`CADisableMinimumFrameDurationOnPhone`) |
| `SimLink/App/SimLinkStore.swift` | Pure Foundation + UIKit + CoreTelephony state & operation orchestration |
| `SimLink/App/L10n.swift` & `SimLink/Resources/*.lproj/` | Localization for `en`, `zh-Hans`, and `zh-Hant` |
| `SimLink/Engine/CarrierEngine.m` | Localized Objective-C file engine (inspect, candidate resolution, atomic symlink switch, rollback, restore, lock/unlock, delete) |
| `SimLink/Engine/CarrierTelephony.m` | CoreTelephony subscription & descriptor probing for active cellular data slot detection |
| `Vendor/WQAccess/` | Unmodified WQ Files sandbox-access subset (`worse_query` / `hotd0g`) |
| `Tests/CarrierEngineTests.m` | Host filesystem engine tests (170 checks) |
| `Tests/UITests/SimLinkUITests.swift` | UIKit 3-tab and i18n XCUITests |

## Read Flow

`SimLinkStore.refresh()` runs on a background queue:

1. Calls `CSInspectWorkspace(path, Carrier1Bundle.bundle)` and `Carrier2Bundle.bundle` to inspect both slots, their backup symlinks, directory permissions, and access channel state.
2. Calls `CSDetectActiveDataSlot()` via `CoreTelephonyClient` and `CTTelephonyNetworkInfo.descriptors`.
3. Dispatches state updates to the main thread and notifies active UIKit observers.

## Write Invariants

Writes happen only after explicit user confirmation while `BundleLinks` is writable:

1. `canSwitch` requires ready access, symbolic link kind, all 3 checklist items checked, a target different from current, and an unlocked directory.
2. Engine verifies file identity before renaming the live link to a unique backup name.
3. Creates a staged symlink, atomically renames into place, and reads it back to verify.
4. Any failure triggers bounded rollback and reports rollback outcome.
5. After verified switch/restore, older automatic backups for that slot are pruned; manual backups are never automatically removed. The link iOS had set is kept separately as `.carrierswitch.original-*` until a newer system-set link replaces it.
6. Locking to `0555` probes chmod reversibility first to avoid stranding `hotd0g`-only devices.

## ProMotion 120Hz & Visual Restraint

- `Info.plist` enables `CADisableMinimumFrameDurationOnPhone = true`.
- Pure `UITableView(style: .insetGrouped)` scrolling runs natively at 120Hz without SwiftUI layout diff overhead, custom drop shadows, or blur layers.
- Strictly semantic system colors (`systemGroupedBackground`, `secondarySystemGroupedBackground`, `label`, `secondaryLabel`, single `systemBlue` accent) with generous cell margins and full Dynamic Type support.

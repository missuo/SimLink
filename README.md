# SimLink

[![CI](https://github.com/campsv/CarrierSwitch/actions/workflows/ci.yml/badge.svg)](https://github.com/campsv/CarrierSwitch/actions/workflows/ci.yml)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)

`SimLink` 是原 CarrierSwitch 的纯 **Swift + UIKit（0% SwiftUI）** 重写版本：简短名称、克制的原生 iOS 界面、ProMotion 120Hz 高刷支持，以及完整的 **简体中文 / 繁體中文 / English** 多语言本地化。

功能保持一致：**选择卡 1 或卡 2**，备份该卡的 `CarrierNBundle.bundle` 符号链接，切换指向 **CMCC、CMHK、CTM** 或 **NonPublicNetwork**，回读校验，并可选将 `BundleLinks` 目录锁定为 `0555`。重启 iPhone 后生效。

> **免责声明：外卡测速专项，出问题自己解决，别找任何人。**

## 界面预览

| 切换（浅色） | 切换（深色） | 备份 | 诊断 |
| --- | --- | --- | --- |
| ![切换](Docs/switch.png) | ![深色模式](Docs/switch-dark.png) | ![备份](Docs/backups.png) | ![诊断](Docs/diagnostics.png) |

| English | 切换确认与底部 | 切换完成 | 无权限引导 |
| --- | --- | --- | --- |
| ![English](Docs/switch-en.png) | ![切换底部](Docs/switch-bottom.png) | ![切换完成](Docs/summary.png) | ![无权限引导](Docs/needs-access.png) |

## 重写亮点

- **0% SwiftUI，纯 Swift + UIKit**：采用原生 `UITabBarController` + `UITableView(.insetGrouped)` 与 `UISheetPresentationController`，结构清晰、无 SwiftUI 视图树开销。
- **三栏分页，告别拥挤**：将「切换」「备份」「诊断」拆分为三个独立标签页，使用原生分组留白与完整 Dynamic Type 排版，信息层次清晰、不互相挤压。
- **去除过度装饰**：移除大面积渐变卡片、背景模糊光斑与五颜六色配饰，回归克制的 Apple 原生语义色彩（自动适配浅色与深色模式）。
- **高刷支持**：在 `Info.plist` 中开启 `CADisableMinimumFrameDurationOnPhone`，配合纯 UIKit 列表与 `CAFrameRateRange(80...120)` 动画，在 ProMotion 设备上保持流畅。
- **完整 i18n**：覆盖界面、确认弹窗、操作摘要与底层文件引擎提示，支持 `zh-Hans`、`zh-Hant` 与 `en`，随系统语言自动切换。
- **无缝兼容旧版**：保留 `com.aaron.carrierswitch` Bundle ID、`group.com.aaron.carrierswitch` App Group、历史偏好与 `.carrierswitch-` 备份命名，支持覆盖安装与直接识别旧备份。

## 构建产物

| 文件 | 用途 | 安装方式 |
| --- | --- | --- |
| `dist/SimLink.ipa` | 双通道版（App Group：`worse_query` 优先，`hotd0g` 回退） | AltStore / SideStore / Sideloadly 等保留 App Group 重签安装 |
| `dist/SimLink-hotd0g-only.ipa` | 无 App Group 备选版（仅 `hotd0g`） | 签名器无法授权 App Group 时使用 |
| `dist/SimLink-trollstore.tipa` | TrollStore 版（`no-sandbox` 直写） | 分享给 TrollStore 安装；不要普通自签 |

版本 **2.0.0 (11)**，Bundle ID `com.aaron.carrierswitch`，最低系统 iOS 15.0，arm64。

## 四个切换目标

| 目标 | 显示代码 | 候选路径（均位于 `/System/Library/Carrier Bundles/iPhone/` 下） |
| --- | --- | --- |
| 中国移动 CMCC | `46000` | `46000`、`CMCC_cn.bundle` |
| CMHK（中国移动香港） | `45412` | `45412`、`CMCC_hk.bundle` |
| CTM（澳门电讯） | `45501` | `45501`、`CTM_mo.bundle` |
| NonPublicNetwork | 通用配置 / Generic | `NonPublicNetwork.bundle` |

> 高通基带一般建议优先选择 `NonPublicNetwork`。

## 从源码构建

需要 Xcode、XcodeGen，以及 Python 3 + Pillow（仅重新生成图标时需要）。

```bash
xcodegen generate
./Scripts/test_host.sh
./Scripts/build_ipa.sh
```

重新生成图标：

```bash
python3 Scripts/make_icon.py
```

运行 UI 测试（需指定可用模拟器 UDID）：

```bash
xcodebuild test \
  -project SimLink.xcodeproj -scheme SimLink \
  -destination 'platform=iOS Simulator,id=<UDID>' \
  -derivedDataPath .build/DerivedData \
  CODE_SIGNING_ALLOWED=NO
```

## 目录结构

- `SimLink/App/`：纯 UIKit 界面（`Switch` / `Backups` / `Diagnostics` / `OperationSummary`）、状态存储与高刷辅助。
- `SimLink/Resources/`：`en.lproj`、`zh-Hans.lproj`、`zh-Hant.lproj` 本地化资源。
- `SimLink/Engine/`：Objective-C 文件引擎与 CoreTelephony 数据卡识别。
- `Vendor/WQAccess/`：未修改的 WQ Files 访问层子集（见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）。
- `Tests/`：主机文件引擎测试（170 项检查）与 UIKit XCUITest。
- `Scripts/`：主机测试、IPA 打包与图标生成脚本。

## 许可证

本项目以 **GPL-3.0-or-later** 发布，详见 [LICENSE](LICENSE) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。与 Apple、CMHK、中国移动、CTM 均无关联。

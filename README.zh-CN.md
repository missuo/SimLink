# SimLink

[English](README.md) | **简体中文**

[![CI](https://github.com/missuo/SimLink/actions/workflows/ci.yml/badge.svg)](https://github.com/missuo/SimLink/actions/workflows/ci.yml)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)

一个简洁的原生 iOS 工具：选择卡 1 或卡 2，自动备份当前 `CarrierNBundle.bundle` 符号链接并切换到 **中国移动（CMCC）**、**CMHK**、**CTM** 或 **NonPublicNetwork**，随时一键恢复。

> **免责声明：外卡测速专项，出问题自己解决，别找任何人。** 本工具不内置运营商文件，只修改设备上已有的符号链接。

## 界面预览

<table>
  <tr>
    <th width="25%">切换</th>
    <th width="25%">深色模式</th>
    <th width="25%">备份</th>
    <th width="25%">诊断</th>
  </tr>
  <tr>
    <td align="center"><img src="Docs/switch.png" width="220" alt="切换" /></td>
    <td align="center"><img src="Docs/switch-dark.png" width="220" alt="深色模式" /></td>
    <td align="center"><img src="Docs/backups.png" width="220" alt="备份" /></td>
    <td align="center"><img src="Docs/diagnostics.png" width="220" alt="诊断" /></td>
  </tr>
</table>

## 特点

- **纯 Swift + UIKit（0% SwiftUI）**：原生 iOS 26/27 Liquid Glass 液态玻璃质感与分组列表风格，支持 ProMotion 120Hz 高刷。
- **完整适配 iPhone Duo**：原生支持竖向侧边栏、非对称安全区、Split View 分屏，以及展开横屏 / 书本半折 / 桌面姿态的折痕避让双栏布局。
- **三栏分页，清晰不拥挤**：切换、备份、诊断各自独立成页，支持完整日志查看、搜索、复制与分享。
- **直白显示运行模式**：直接告诉你当前实际生效的是 `worse_query`、`hotd0g`、`无沙盒直写（TrollStore）`，还是当前均无法运行。
- **自动检测更新 + 跳转 LCSign 安装**：启动自动检查 GitHub Releases 新版本，一键通过 `loadcontroller://import` 携带 SHA-256 校验值跳转 LCSign 导入安装（也可在诊断页手动检查）。
- **安全可回退**：切换前自动备份原符号链接，写入后回读校验，失败自动回滚；每张卡保留最新一份自动备份和系统原始链接（不删手工备份）。
- **多语言支持**：自动跟随系统语言，支持 English、简体中文、繁體中文。
- **无缝覆盖升级**：沿用 `com.aaron.carrierswitch` Bundle ID 与原有备份命名，可直接覆盖旧版 CarrierSwitch 并识别旧备份。

## 安装版本怎么选

前往 [GitHub Releases](https://github.com/missuo/SimLink/releases/latest) 下载最新的未签名 / 自签用 arm64 安装包：

| 安装包 | 适用场景 | 安装方式 |
| --- | --- | --- |
| `SimLink.ipa` | 标准版（优先 `worse_query`，失败回退 `hotd0g`） | 用 AltStore / SideStore / Sideloadly 保留 App Group 签名安装 |
| `SimLink-hotd0g-only.ipa` | 签名器无法授权 App Group 时使用（仅走 `hotd0g`） | 普通自签安装 |
| `SimLink-trollstore.tipa` | TrollStore 设备（无沙盒直写） | 仅通过 TrollStore 安装，不要普通自签 |
| `SimLink-unsigned.ipa` | 纯未签名版（不含 `_CodeSignature`） | 适合配合自定义签名工具或自有证书手动签名 |

**系统兼容**：iOS 26–27 可用 `worse_query` / `hotd0g`；iOS 15–18 请使用 TrollStore 版。最低支持 iOS 15.0（arm64）。

## 使用步骤

1. 在系统 **设置 → 蜂窝网络 → 蜂窝数据** 中选好蜂窝数据卡。
2. 打开 **SimLink**，确认已选中的卡槽以及当前生效的运行模式。
   - 若提示尚未取得权限且需要 `hotd0g` 中转，点 **选择中转文件夹**，选一个「我的 iPhone」里的普通文件夹即可（App 不会读取或上传里面的内容）。
3. 打开 **BundleLinks 写入开关**，选择目标配置：
   - **中国移动（CMCC）** — `46000`
   - **CMHK** — `45412`
   - **CTM** — `45501`
   - **NonPublicNetwork** — 通用配置（高通基带建议优先选这个）
4. 勾选三条确认，点 **备份并切换** 并确认。
5. **重启 iPhone**，重启后新配置才会生效。

需要还原时，切到 **备份** 标签页点 **恢复**，然后重启 iPhone 即可。如果备份之后换过 SIM，请改用 **恢复当前 SIM 的默认配置**。

## 从源码构建

需要 Xcode 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（仅重新生成图标时需要 Python 3 + Pillow）。

```bash
xcodegen generate
./Scripts/test_host.sh
./Scripts/build_ipa.sh
```

打包产物位于 `dist/`：
- `dist/SimLink.ipa`
- `dist/SimLink-hotd0g-only.ipa`
- `dist/SimLink-trollstore.tipa`
- `dist/SimLink-unsigned.ipa`

## 致谢与许可证

- Fork 自 [campsv/CarrierSwitch](https://github.com/campsv/CarrierSwitch) 并使用纯 UIKit 重写。
- 访问层（`worse_query` / `hotd0g`）来自 WQ Files，详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
- 以 **GPL-3.0-or-later** 许可发布（见 [LICENSE](LICENSE)）。与 Apple、中国移动、CMHK、CTM 均无关联。

<p align="center">
  <img src="App/Resources/Assets.xcassets/TiebaArcMark.imageset/TiebaArcMark.png" width="116" alt="TiebaArc 图标">
</p>

<h1 align="center">TiebaArc</h1>

<p align="center">基于 SwiftUI 与 UIKit 构建的 iOS / iPadOS 原生第三方百度贴吧客户端</p>

<p align="center">
  <img alt="License" src="https://img.shields.io/badge/license-GPL--3.0-blue">
  <img alt="Platform" src="https://img.shields.io/badge/platform-iOS%20%7C%20iPadOS-4477E0">
  <img alt="Minimum OS" src="https://img.shields.io/badge/iOS-17%2B-555">
</p>

## 功能

- 原生 SwiftUI 页面与 UIKit 导航壳，支持发现、关注吧、通知、个人主页、收藏与多账号切换。
- 完整的贴吧阅读体验：支持推荐流、吧内动态、按发帖/回复时间排序、楼层与楼中楼、等级徽章、投票、搜索及站内/原生 Safari 外链跳转。
- 灵活的阅读排版：提供全局与单帖字号调节、首页可选吧名层级卡片、帖子大图/紧凑缩略图切换、相册式 UIKit 看图器与原生视频播放。
- 深度适配 Apple 平台：支持 iOS 26 / 27 Liquid Glass、深色外观、分层原生图标、ProMotion iPhone 可选强制 120Hz 刷新率，以及 iPad 与 iPhone Duo 的横竖屏多栏自定义。
- 便捷的首次设置向导与离线缓存，降低重复加载，开箱即可完成登录与阅读偏好配置。
- 一键签到支持前台自动补签，并提供可选的后台静音保活与静默完成通知。
- 内置安全模式与回帖风险提醒，可按需限制互动写操作。

## 截图

以下截图由模拟器运行 DEBUG 虚构数据场景生成，不含真实账号或贴吧内容。

### iPhone

<table>
  <tr>
    <td width="33%"><a href="docs/images/screenshots/iphone-feed.jpg"><img src="docs/images/screenshots/iphone-feed.jpg" alt="iPhone 发现流"></a><br><sub>紧凑缩略图发现流</sub></td>
    <td width="33%"><a href="docs/images/screenshots/iphone-thread.jpg"><img src="docs/images/screenshots/iphone-thread.jpg" alt="iPhone 帖子详情"></a><br><sub>楼层与等级徽章</sub></td>
    <td width="33%"><a href="docs/images/screenshots/iphone-forum.jpg"><img src="docs/images/screenshots/iphone-forum.jpg" alt="iPhone 吧页"></a><br><sub>吧内动态</sub></td>
  </tr>
</table>

### iPad

<table>
  <tr>
    <td width="50%"><a href="docs/images/screenshots/ipad-feed.jpg"><img src="docs/images/screenshots/ipad-feed.jpg" alt="iPad 多栏发现流"></a><br><sub>横屏三栏发现</sub></td>
    <td width="50%"><a href="docs/images/screenshots/ipad-thread.jpg"><img src="docs/images/screenshots/ipad-thread.jpg" alt="iPad 帖子阅读"></a><br><sub>宽屏楼层阅读</sub></td>
  </tr>
</table>

## 平台与分发

| 平台 | 最低版本 | 分发 |
| --- | --- | --- |
| iOS / iPadOS | iOS / iPadOS 17 及以上 | GitHub Releases 提供 adhoc IPA（Actions 同步提供 TiebaArc Build 产物） |

IPA 使用 ad-hoc 签名，不包含开发者描述文件，不能直接安装在普通设备上。使用者需通过自己的开发者签名或侧载工具重新签名。

### 通过 SideStore 安装

官方软件源地址：

```text
https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json
```

在已安装 SideStore 的设备上，任选一种方式添加：

- 在 App 内「我的 → 关于 → 软件源」点击「添加到 SideStore」，会自动打开 SideStore 并添加。
- 手动添加：在 SideStore 的 Sources 页左上角点「+」，粘贴上面的软件源地址。

也可以在浏览器地址栏直接打开下面这条一键添加链接（GitHub 页面内不可点击，需复制到浏览器）：

```text
sidestore://source?url=https://raw.githubusercontent.com/Tesget512/TiebaArc/main/docs/apps.json
```

添加后即可在软件源内看到 TiebaArc，直接安装或更新，无需手动下载 IPA 再签名。

注意事项：

- 需要先安装 SideStore。设备上未安装 SideStore 时，`sidestore://` 链接不会生效。
- 软件源只收录已发布到正式 GitHub Release 的版本，不包含开发构建。
- 每次安装或更新都需要 SideStore 重新签名，IPA 为 ad-hoc 签名，不含开发者描述文件。

### 通过 AltStore Classic 安装

AltStore Classic 没有稳定的一键添加协议，需手动添加：复制上面的软件源地址，在 AltStore Classic 的 Sources 页粘贴添加，随后即可安装或更新。

### 手动安装

从 [GitHub Releases](https://github.com/Tesget512/TiebaArc/releases) 下载 `TiebaArc-<版本号>-adhoc.ipa`，用任意支持 ad-hoc 的签名工具重新签名后安装。

## 构建与发布分工

日常开发、离线单测与基础模拟器验收在本地 macOS（Xcode 26+，如 Xcode 26.6 / iOS 26.5 SDK）配合 Python 3 完成，工程不依赖 Swift Package Manager：

```bash
python3 scripts/gen_project.py
./scripts/build_ipa.sh
```

构建会依据 App 版本输出 `build/TiebaArc-<版本号>-adhoc.ipa` 及对应的 `.sha256` 文件。本地构建和 CI 使用 `.sha256` 做完整性校验；GitHub Release 只上传 `.ipa`。

GitHub Actions 在 `xcode-27` 环境自动扫描并选用最新的非预览版 Xcode 27+，统一使用名为 `TiebaArc Build` 的工作流：

- `main` 推送（忽略 README、文档和许可证修改）、Pull Request 与手动触发均会构建。
- Artifact 直接使用营销版本号命名，为 `TiebaArc-<版本>-adhoc`，包含 IPA 与 SHA-256 校验文件。
- Tag 推送不再触发重复构建。构建成功后，由维护者下载并校验 Artifact，再推送纯版本号 Tag（如 `1.2.0`，无 `v` 前缀），通过 `gh` CLI 创建 GitHub Release 并只上传正式 `.ipa`。

工作流只执行工程生成、IPA 构建与产物校验，不运行离线测试；输出版本、Xcode、iOS SDK 与 SHA-256 摘要，并只申请只读仓库权限。

离线测试仅在本机运行，会通过 `simctl` 从当前可用设备中动态选择 iPhone Simulator：

```bash
./scripts/test_offline.sh
```

如需重新生成 Protobuf 源码，先运行 `./scripts/bootstrap_tools.sh`，再运行 `./scripts/generate_protos.sh`。

## 参考项目与致谢

- [Aur5411/TiebaApp](https://github.com/Aur5411/TiebaApp)：本项目最初从该仓库 Fork 并独立演进；贴吧协议、部分功能设计与离线表情资源参考其 Android 实现。
- [HuanCheng65/TiebaLite](https://github.com/HuanCheng65/TiebaLite) 与 [makise2060/FluxTie](https://github.com/makise2060/FluxTie)：贴吧客户端历史项目与设计参考。
- [n0099/tbclient.protobuf](https://github.com/n0099/tbclient.protobuf)：用于核对 Protobuf 协议结构。
- [infinityf4p/TiebaPure-iOS](https://github.com/infinityf4p/TiebaPure-iOS)：用于核对 iOS 端接口行为。
- [affaan-m/ECC](https://github.com/affaan-m/ECC) 的 `liquid-glass-design`：Liquid Glass 设计参考。
- [Kingfisher](https://github.com/onevcat/Kingfisher)：图片加载与缓存，许可证见 `ThirdParty/Kingfisher/LICENSE`。
- [SwiftProtobuf](https://github.com/apple/swift-protobuf)：生成的消息与 Protobuf 运行时；运行时许可证见 `ThirdParty/SwiftProtobufRuntime/LICENSE`。

## 贡献者（Contributors）

- [Tesget512](https://github.com/Tesget512) · 项目维护
- Codex · 开发协作

## 开源协议与免责声明

TiebaArc 以 GNU General Public License v3.0 发布，见根目录 [`LICENSE`](LICENSE)。上游与第三方组件的版权声明及许可证随源码保留。

TiebaArc 是非官方第三方客户端，仅用于技术学习与交流，不隶属于百度公司。贴吧服务、商标与协议归其各自权利人所有。

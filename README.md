<p align="center">
  <img src="App/Resources/Assets.xcassets/TiebaArcMark.imageset/TiebaArcMark.png" width="116" alt="TiebaArc 图标">
</p>

<h1 align="center">TiebaArc</h1>

<p align="center">基于 SwiftUI 与 UIKit 构建的 iOS / iPadOS 原生第三方百度贴吧客户端</p>

<p align="center">
  <a href="https://github.com/Tesget512/TiebaArc/actions/workflows/dev-build.yml"><img alt="TiebaArc Dev Build" src="https://github.com/Tesget512/TiebaArc/actions/workflows/dev-build.yml/badge.svg?branch=main"></a>
  <img alt="License" src="https://img.shields.io/badge/license-GPL--3.0-blue">
  <img alt="Platform" src="https://img.shields.io/badge/platform-iOS%20%7C%20iPadOS-4477E0">
  <img alt="Minimum OS" src="https://img.shields.io/badge/iOS-17%2B-555">
</p>

## 功能

- 原生 SwiftUI 页面与 UIKit 导航壳，支持发现、关注吧、通知、个人主页和多账号。
- 阅读贴吧推荐流、吧内帖子、楼层与楼中楼，支持图片查看、原生视频播放、投票和搜索。
- 图片查看器支持相册式翻页、缩放、保存与系统分享；视频使用系统 AVPlayer 播放。
- 离线快照、图片缓存、深色外观、iPad 与 iPhone Duo 自适应多栏（横/竖独立 1 / 2 / 3 栏自定义），以及适配 iOS 26 / 27 的系统 Liquid Glass。
- TiebaArc 原生图标提供浅色、深色与着色外观，并保留可编辑的分层源素材。
- 安全模式可限制互动写操作；回帖前提供第三方客户端风险提醒。
- 账号功能包括登录、收藏、关注管理、资料编辑与一键签到。

## 截图

以下截图由模拟器运行 DEBUG 虚构数据场景生成，不含真实账号或贴吧内容。

### iPhone

<table>
  <tr>
    <td width="33%"><a href="docs/images/screenshots/iphone-feed.jpg"><img src="docs/images/screenshots/iphone-feed.jpg" alt="iPhone 发现流"></a><br><sub>发现</sub></td>
    <td width="33%"><a href="docs/images/screenshots/iphone-thread.jpg"><img src="docs/images/screenshots/iphone-thread.jpg" alt="iPhone 帖子详情"></a><br><sub>帖子与回复</sub></td>
    <td width="33%"><a href="docs/images/screenshots/iphone-forum.jpg"><img src="docs/images/screenshots/iphone-forum.jpg" alt="iPhone 吧页"></a><br><sub>吧内动态</sub></td>
  </tr>
</table>

### iPad

<table>
  <tr>
    <td width="50%"><a href="docs/images/screenshots/ipad-feed.jpg"><img src="docs/images/screenshots/ipad-feed.jpg" alt="iPad 多栏发现流"></a><br><sub>多栏发现</sub></td>
    <td width="50%"><a href="docs/images/screenshots/ipad-thread.jpg"><img src="docs/images/screenshots/ipad-thread.jpg" alt="iPad 帖子阅读"></a><br><sub>帖子阅读</sub></td>
  </tr>
</table>

## 平台与分发

| 平台 | 最低版本 | 分发 |
| --- | --- | --- |
| iPhone / iPhone Duo | iOS 17 | GitHub Actions 的 Dev Build / `v*` Release Build 产出 adhoc IPA |
| iPad | iPadOS 17 | 自适应阅读布局与横/竖独立多栏信息流 |

IPA 使用 ad-hoc 签名，不包含开发者描述文件，不能直接安装在普通设备上。使用者需通过自己的开发者签名或侧载工具重新签名。

## 构建与发布分工

日常开发、离线单测与基础模拟器验收可在本地 macOS（Xcode 26+，如 Xcode 26.6 / iOS 26.5 SDK）配合 Python 3 完成，工程不依赖 Swift Package Manager：

```bash
python3 scripts/gen_project.py
./scripts/build_ipa.sh
```

构建会依据 App 版本输出 `build/TiebaArc-<版本号>-adhoc.ipa` 及对应的 `.sha256` 文件。把两个文件放在同一目录，可用 `shasum -a 256 -c <文件名>.sha256` 校验。

GitHub Actions 在 `xcode-27` 环境自动扫描并选用最新的非预览版 Xcode 27+：

- `dev-build.yml`（TiebaArc Dev Build）用于 `main` 推送、Pull Request 和手动验证。分支推送生成 `TiebaArc-dev-<版本>-<短 SHA>-adhoc` Artifact；PR 始终运行离线测试，手动触发可勾选是否运行测试。
- `release-build.yml`（TiebaArc Release Build）用于 `v*` Tag 和手动触发的正式版预检，始终运行全量离线测试。Tag 触发时要求 Tag 与 App 的 `CFBundleShortVersionString` 严格一致，Artifact 为干净的 `TiebaArc-<版本>-adhoc`。

两套工作流均输出版本、Xcode、iOS SDK 与 SHA-256 摘要，只申请只读仓库权限。正式版 Artifact 由维护者下载并校验后，手动上传至对应 Tag 的 GitHub Release。

离线测试会通过 `simctl` 从当前可用设备中动态选择 iPhone Simulator：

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

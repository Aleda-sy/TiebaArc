# TiebaArc 开发约定

- 这是独立的 SwiftUI/UIKit iOS 与 iPadOS 项目。源码、资源、测试和脚本位于仓库根目录。保留 GPL-3.0 及第三方版权声明，不引入 Android 工程、Swift Package Manager 或 Homebrew 依赖。
- 统一完成修改后运行 `python3 scripts/gen_project.py`，清理项目的 Release DerivedData，再用 `./scripts/build_ipa.sh` 和 `./scripts/test_offline.sh` 验收。Release 要求退出码 0 且零告警，离线测试动态选取可用 iPhone 模拟器，仅跳过 `NetworkSmokeTests`。
- UI 变更用模拟器点击关键路径快速确认。用 `simctl bootstatus` 等可检查退出码的方式等待就绪。常规界面验收不挂 LLDB、不写抽帧脚本。阶段改动与核心验收结论在 `docs/CHANGELOG.md` 用 10 行以内记录。
- Release 构建使用当前 Xcode 的 SDK，先禁用 Xcode 签名，再自内向外手动 ad-hoc 签名。脚本校验签名、包名 `com.tieba.arc`、版本、描述文件及测试视频，并输出版本化 IPA 和 SHA-256。测试媒体和虚构演示素材仅用于测试或 DEBUG。
- GitHub Actions Dev Build 使用 `xcode-27`，离线测试动态选择模拟器。CI 不依赖本机路径、SDK 版本或代理。正式发布从本地构建和上传，发布标签须与包内 `CFBundleShortVersionString` 一致。
- 本地 GitHub HTTP 请求显式使用 `http://127.0.0.1:7890`。仅在用户明确授权后修改远端。重写历史须先保留备份引用，再使用带预期远端提交的 `--force-with-lease`。
- 凭据、用户数据、录屏、产物、临时日志和本地 IDE 或 Agent 状态不进入 Git。机器专用说明可写入本地忽略的 `AGENTS.local.md`。

## 工程与协议

- `scripts/gen_project.py` 管理生成的 Xcode 工程。协议定义位于 `proto/`，用 `scripts/generate_protos.sh` 配合 SwiftProtobuf 1.28.2 生成，不手改 `Generated/`。Kingfisher 和 SwiftProtobuf 运行时位于 `ThirdParty/`，保留各自许可证。
- 最低部署目标为 iOS 17。iOS 26 专属 API 加版本判断和旧系统兜底。应用与测试标识分别为 `com.tieba.arc` 和 `com.tieba.arc.tests`，主深链为 `tiebaarc://`，兼容 `tblite://`。
- 根 `UITabBarController` 持有四个原生导航栈。SwiftUI 页面通过 `TiebaRouteLink` / `openTiebaRoute` 跳转。保留系统侧滑，compact 宽度随页面控制系统 Tab 栏显隐，regular 宽度常驻。玻璃 Tab 栏不使用 alpha 渐入。
- 贴吧签名将参数按名称排序，拼接 `name=value` 后加 `tiebaclient!!!`，再计算 MD5。JSON/Form 含 `_client_version` 时签名。Protobuf multipart 仅在该字段进入信封时签名。沿用现有客户端的字段名、排序和边界 `--------7da3d81520810*`，文件 part 名为 `data`，文件名为 `file`。
- 登录由 WKWebView 获得 BDUSS/STOKEN，随后经 `/c/s/login` 获取 UID/TBS。设备指纹变更须对照 `tests/TiebaArcTests/HeliosHasherTests.swift` 的固定向量。
- 图片查看使用 UIKit，保存和分享沿用 Kingfisher 原始数据，保留 GIF。协议、导航或缓存变更应覆盖原有用户路径及回归测试。

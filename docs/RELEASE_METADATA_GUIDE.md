# 发布元数据与 CDN 更新规范

本文档定义 App 内“检查更新”所依赖的发布元数据、CDN 回退规则和推荐发版流程。
可复制到其他采用 GitHub Releases 分发的项目，并替换仓库名、版本号与安装包名称。

## 术语

- **发布元数据**：指 `docs/latest-release.json`。后续发版清单统一使用该名称，
  不必反复书写具体文件名。
- **Release Note**：面向用户的完整更新日志。可以独立保存供审阅，但 App 内使用的
  完整正文必须同步到发布元数据的 `body`。
- **正式附件**：已上传到 GitHub Release 的安装包，例如
  `TiebaArc-1.2.0-adhoc.ipa`。
- **更新索引**：发布元数据中的 `tag_name`、`summary`、`body`、`html_url` 和
  `assets` 字段。

## 核心原则

1. 发布元数据必须与最高版本号的正式 GitHub Release 对应。
2. `assets[].browser_download_url` 保存 GitHub 官方附件地址，不保存镜像地址。
3. `assets[].size` 必须等于正式附件实际字节数，不得使用本机预检包大小代替。
4. 正式附件尚未上传时，如需预置发布元数据，`size` 必须保持 `null`，不得以本机预检包大小代替；
   正式附件上传后必须按 GitHub Release 返回的实际字节数补齐。
5. Release Tag 固定指向 App 发布提交；元数据可在附件上传后单独提交到 `main`，
   不移动 Release Tag。
6. 更新检查只有成功取得有效发布数据后才记录冷却时间。网络错误、超时、非 2xx、
   解码失败和任务取消都不能写入冷却时间。

## 发布元数据格式

文件位置：

```text
docs/latest-release.json
```

示例：

```json
{
  "tag_name": "1.2.0",
  "build_number": 12,
  "summary": "本次更新完善了大屏布局、下载体验并修复已知问题。",
  "body": "# AppName 1.2.0 Release Note\n\n## 新功能\n\n- 更新内容。",
  "html_url": "https://github.com/OWNER/REPO/releases/tag/1.2.0",
  "assets": [
    {
      "name": "AppName-1.2.0.ipa",
      "browser_download_url": "https://github.com/OWNER/REPO/releases/download/1.2.0/AppName-1.2.0.ipa",
      "size": 9517340
    }
  ]
}
```

字段规则：

- `tag_name`：纯版本号或项目约定的 Tag 格式，必须能被客户端版本解析器识别。
- `build_number`：同营销版本的 Hotfix 需要提供，对应 App 的 `CFBundleVersion`。
- `summary`：单段纯文本，不含 Markdown 标记，用于更新提醒卡片。
- `body`：完整 Release Note，可使用 Markdown；App 的“查看完整更新日志”读取该字段。
- `html_url`：GitHub Release 页面地址。
- `assets`：至少包含一个可下载安装包。
- `name`：正式附件完整文件名。
- `size`：GitHub Release API 返回的正式附件 `size`。

## 检查更新并发策略

客户端并发请求以下发布元数据来源，每个来源使用 6 秒硬超时：

1. jsDelivr Fastly
2. jsDelivr 主站
3. `ghfast.top` 代理的 GitHub Raw
4. `gh-proxy.com` 代理的 GitHub Raw
5. GitHub Releases API

示例 URL：

```text
https://fastly.jsdelivr.net/gh/OWNER/REPO@main/docs/latest-release.json
https://cdn.jsdelivr.net/gh/OWNER/REPO@main/docs/latest-release.json
https://ghfast.top/https://raw.githubusercontent.com/OWNER/REPO/main/docs/latest-release.json
https://gh-proxy.com/https://raw.githubusercontent.com/OWNER/REPO/main/docs/latest-release.json
https://api.github.com/repos/OWNER/REPO/releases/latest
```

Swift 核心实现：

```swift
struct RemoteRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let downloadURL: URL
        let size: Int64?

        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let buildNumber: Int?
    let summary: String?
    let body: String?
    let pageURL: URL
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case buildNumber = "build_number"
        case summary
        case body
        case pageURL = "html_url"
        case assets
    }

    var preferredAsset: Asset? {
        assets.first { $0.name.lowercased().hasSuffix(".ipa") }
    }
}

enum UpdateCDN {
    static func metadataURLs(owner: String, repo: String) -> [URL] {
        let jsonPath = "docs/latest-release.json"
        let raw = "https://raw.githubusercontent.com/\(owner)/\(repo)/main/\(jsonPath)"

        return [
            .init(string: "https://fastly.jsdelivr.net/gh/\(owner)/\(repo)@main/\(jsonPath)")!,
            .init(string: "https://cdn.jsdelivr.net/gh/\(owner)/\(repo)@main/\(jsonPath)")!,
            .init(string: "https://ghfast.top/\(raw)")!,
            .init(string: "https://gh-proxy.com/\(raw)")!,
            .init(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
        ]
    }
}
```

所有来源完成后汇总有效响应并选择最高版本；同一版本需合并镜像中的 `summary` 与 API 中的非空
附件大小。GitHub API 成功后可在合并已收到结果后提前结束并取消其余请求；若首个有效结果来自
CDN/镜像，则保留约 1.75 秒宽限窗口等待更快或更新的通道。全部来源失败或调用方取消时返回失败，
不得把本次冷启动标记为已成功检查。GitHub API 请求应设置：

```text
Accept: application/vnd.github+json
User-Agent: <AppName> iOS
```

成功返回需同时满足：

- HTTP 状态码在 `200..<300`。
- JSON 能解码为发布元数据模型。
- Tag 能解析为有效版本号。
- 同一营销版本的后续 Hotfix 必须能读到对应 `build_number`。
- 存在符合项目安装包规则的有效附件。

版本比较先比较营销版本；营销版本相同时再比较 `build_number`。GitHub Releases API 不提供
项目的自定义 `build_number`，因此同版本 API 响应应与 CDN 中的发布元数据合并，客户端不得在
仅拿到 API 的营销版本时立刻放弃同版本 manifest。同版本合并必须采用最高构建号的摘要、正文与
附件大小。两个响应都带构建号且不一致时，摘要、正文与附件只能取自较高构建号那一份，
不得跨构建号混用；缺少构建号的一方（如 GitHub Releases API）可在高构建号字段缺失时兜底。
忽略状态保存
`<营销版本>#<构建号>`，并按构建号单调比较。

## 自动检查策略

建议采用以下策略：

- 每次冷启动最多自动检查一次。
- 不设置 6 小时前台冷却。
- Onboarding 或首次设置未完成时暂缓弹窗，关闭后立即补检。
- 任意一次检查成功后仅在当前进程内标记已完成。
- 全部通道失败或任务取消时不标记完成，下次回前台继续重试。
- 用户选择“忽略此版本”后，同一版本不再自动弹窗；更高版本仍应提示。

推荐状态字段：

```text
updates.ignoredVersion
```

## IPA 下载线路

客户端从发布元数据取得官方附件地址后，运行时生成候选下载线路：

```text
https://ghfast.top/<GitHub 官方附件地址>
https://gh-proxy.com/<GitHub 官方附件地址>
<GitHub 官方附件地址>
```

Swift 拼接方式：

```swift
enum UpdateCDN {
    static func ipaURLs(for officialURL: URL) -> [URL] {
        [
            .init(string: "https://ghfast.top/\(officialURL.absoluteString)")!,
            .init(string: "https://gh-proxy.com/\(officialURL.absoluteString)")!,
            officialURL
        ]
    }
}
```

下载规则：

- 依次尝试三条线路，任一成功即停止。
- 用户主动取消时立即停止，不继续回退，不提示错误。
- 每条线路都必须校验 HTTP 2xx。
- 下载完成后校验文件头为 ZIP/IPA 魔数 `50 4B 03 04`，防止把 HTML 错误页当成 IPA。
- 全部线路失败后，才向用户提供备用直链或复制链接入口。
- 正常更新提示和下载进度中不显示“CDN”“镜像”等线路标签。

下载进度规则：

1. 优先使用 HTTP 响应提供的 `Content-Length`。
2. 响应未提供总大小时，使用发布元数据中的 `assets[].size`。
3. 两者都没有时展示不确定进度。
4. 下载成功后将临时文件移动到带版本号的正式文件名，再交给系统分享或安装流程。

`ghfast.top` 与 `gh-proxy.com` 是第三方公共转发服务，可用性和速度不由项目控制，
必须保留 GitHub 官方直链作为最终回退。

## 推荐自动同步脚本

为避免手工编辑 JSON，推荐提供：

```text
scripts/sync_release_metadata.py
```

推荐命令：

```bash
python3 scripts/sync_release_metadata.py 1.2.0 \
  --notes docs/RELEASE_NOTE_1.2.0.md \
  --summary "本次更新完善了大屏布局并修复若干问题。"
```

脚本职责：

1. 请求 `https://api.github.com/repos/OWNER/REPO/releases/tags/<version>`。
2. 确认 Release 已发布，而不是草稿或预发布状态，除非项目明确允许。
3. 找到符合规则的正式安装包附件。
4. 从 API 取得 `html_url`、`browser_download_url` 和实际 `size`。
5. 读取 `--notes` 文件作为 `body`。
6. 使用 `--summary` 作为纯文本摘要。
7. 对输出 JSON 做 schema 校验。
8. 原子替换 `docs/latest-release.json`。

失败条件：

- Release 或正式附件不存在。
- 附件名不符合项目约定。
- 摘要为空或包含 Markdown 标记。
- Release Note 文件为空。
- API 返回的附件大小小于等于 0。
- 输出 JSON 缺少必要字段。

脚本失败时不得推测附件大小。若项目明确允许在正式附件上传前预置元数据，`size` 保持 `null`；
正式附件上传后再运行脚本回填真实字节数。

本机通过代理访问 GitHub 时，可使用：

```bash
HTTPS_PROXY=http://127.0.0.1:7890 \
  python3 scripts/sync_release_metadata.py 1.2.0 \
  --notes docs/RELEASE_NOTE_1.2.0.md \
  --summary "本次更新摘要。"
```

代理地址只能出现在本机执行配置中，不应写死到 App、公开脚本或云端 CI。

## 推荐发版顺序

1. 更新版本号、CHANGELOG 和完整 Release Note。
2. 执行工程生成、零告警 Release 构建和全量本机离线测试。
3. 提交 App 发布代码并推送 `main`，等待 `TiebaArc Build` 成功。
4. 下载并校验版本化 Artifact。
5. 创建并推送纯版本号 Tag，使用 `gh release create` 创建 GitHub Release，
   只上传校验后的正式 IPA。
6. 确认 GitHub Release 正式附件状态为 `uploaded`。
7. 运行自动同步脚本更新发布元数据。
8. 校验 `tag_name`、`html_url`、附件名、官方下载 URL 和 `size`。
9. 提交并推送发布元数据到 `main`。
10. 下载同一正式 IPA，保存 GitHub Release API JSON，并运行
    `scripts/update_software_source.py` 更新 `docs/apps.json`。
11. 校验软件源中的版本、构建号、大小、官方下载地址与 SHA-256 均来自正式附件。
12. 提交并推送软件源到 `main`。
13. 确认元数据与软件源提交没有触发新的 `TiebaArc Build`；工作流忽略 `docs/**`，
    不应产生新的 Actions 运行。

元数据提交示例：

```text
发布：同步 1.2.0 发布元数据

GitHub Release 已发布，按正式安装包的实际文件名、下载地址和字节数同步更新发布元数据。
```

## Agent 执行约束

以下段落可直接加入项目的 `AGENTS.md`：

```markdown
## 发布元数据

- “发布元数据”统一指 `docs/latest-release.json`，后续发版清单只需写“同步发布元数据”。
- 正式附件上传到 GitHub Release 后，优先运行
  `scripts/sync_release_metadata.py <版本> --notes <Release Note> --summary <纯文本摘要>`。
  脚本不存在时，才允许手动更新发布元数据。
- `summary` 必须是纯文本；`body` 保留完整 Release Note；附件地址必须是 GitHub 官方地址。
- `assets[].size` 必须来自 GitHub Release 正式附件，不得使用本机预检包或 Actions Artifact 代替。
- Release 或正式附件不存在时，不得提前把发布元数据切换到新版本，也不得写入 `size: null`。
- 发布元数据在附件上传后单独提交到 `main`，不得移动已经对应 CI 构建提交的版本 Tag。
- 推送前校验 JSON、版本号、附件名、下载地址和实际字节数，并确认不会误触发 `TiebaArc Build`。
```

## 验收清单

- [ ] `tag_name` 是当前最高正式版本。
- [ ] 同营销版本 Hotfix 的 `build_number` 与 App 的 `CFBundleVersion` 一致。
- [ ] `summary` 是不含 Markdown 的单段纯文本。
- [ ] `body` 与审阅通过的完整 Release Note 一致。
- [ ] `html_url` 指向正式 Release。
- [ ] 附件名与 GitHub Release 完全一致。
- [ ] `browser_download_url` 是 GitHub 官方附件地址。
- [ ] `size` 与 GitHub Release API 返回值完全一致。
- [ ] `ghfast.top`、`gh-proxy.com` 和官方直链的拼接结果可解析。
- [ ] 全部 CDN 失败时仍会回退 GitHub API 和官方附件。
- [ ] 推送后按项目工作流规则确认没有误触发 `TiebaArc Build`。

## SideStore / AltStore 软件源

软件源文件固定为 `docs/apps.json`，公开地址为：

```text
https://raw.githubusercontent.com/OWNER/REPO/main/docs/apps.json
```

SideStore 支持使用 `sidestore://source?url=<百分号编码的软件源地址>` 一键添加。
AltStore Classic 没有已核实的稳定一键添加协议，客户端只提供复制软件源地址，由用户在
AltStore 中手动添加。

软件源只允许收录已经上传到正式 GitHub Release 的 IPA。更新时必须同时提供：

```bash
python3 scripts/update_software_source.py \
  --release build/Release-1.2.0.json \
  --ipa build/TiebaArc-1.2.0-adhoc.ipa
```

脚本从 IPA 读取营销版本、内部构建号和 SHA-256，并要求 GitHub Release API 中同名附件的
官方下载地址、字节数和 `digest` 与 IPA 完全一致。正式 IPA 尚未上传、附件大小缺失或 digest
不一致时必须失败，不得用本机预检包或 Actions Artifact 代替。`docs/apps.json` 与发布元数据
一样属于 `docs/**`，提交后不应触发新的 `TiebaArc Build`。

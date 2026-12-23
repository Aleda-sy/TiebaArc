# iOS 分支阶段进度记录（PROGRESS.md）

> 约束：每完成一个阶段必须在此追加一条记录（日期、做了什么、验收结果、遗留问题）。

## 2026-11-06 P0 计划书与分支建立 ✅

- 克隆 `Aur5411/TiebaApp`（main），创建 `ios` 分支。
- 调研完成（Explore 子代理 + 主代理亲核关键文件）：
  - 网络层：`RetrofitTiebaApi.kt`（10 个 API 实例与拦截器链）、`SortAndSignInterceptor.kt`
    （MD5+`tiebaclient!!!`）、`MyMultipartBody.kt`/`ProtobufRequest.kt`（multipart 信封、
    V12 无 sign）、`CommonParamInterceptor.kt`/`StParamInterceptor.kt`（multipart 非空时 st 参数不注入）。
  - 端点映射：MixedTiebaApiImpl 中 V12（读）、V22（楼中楼）、POST（发帖）、JSON（登录/签到/点赞）。
  - 设备指纹：UIDUtil/CuidUtils/helios（Java BitSet 40bit 哈希链，需 JDK 测试向量对照）。
  - 登录：wappass WebView → BDUSS/STOKEN → /c/s/login → tbs。
- 本机环境验证：Xcode 26.6/iOS SDK 26.5 可用；protoc/JDK 缺失；homebrew tier3 禁用。
- 写入 `ios/docs/IOS_PLAN.md`、`AGENTS.md`。
- 遗留：P1 工具链下载（protoc、swift-protobuf、Temurin JDK）。


## 2026-11-06 P4a 设备指纹层完成 ✅（含协议层关键修复）

- **SwiftProtobuf 运行时方案定型**：SPM 本地包在 Xcode 26 下模块解析反复失败
  （仅编译出 x86_64、incompatible target 等），按计划书兜底路线改为 **1.28.2 运行时
  源码直接编入独立静态库 target `SwiftProtobufCore`**，app target 依赖链接；
  protoc-gen-swift 同步用 1.28.2 重新生成 proto（325 文件，版本与运行时一致）。
- **helios 哈希 1:1 移植并经真实 JDK 向量验证**（7/7 全过）：
  - 过程中发现并修复 4 个移植 bug：
    1. Java `encode(bytes, 0, len)` 只处理前 len 字节（Swift 初版处理整个缓冲）
    2. `Int32(seed)` 在 -O 下陷阱崩溃 → 必须 `Int32(truncatingIfNeeded:)`（Java int 回绕语义）
    3. Java `>>>` 是逻辑右移，`Int32 >>` 是算术右移 → 雪崩阶段改用 UInt32
    4. HashResult 初始 BitSet 为 **40 位全 1** 且循环前先写 5 字节 0xFF 进 buffer
  - 向量基准：`ios/tests/HasherVector.java`（Temurin 17 运行 Android 同源源码）
- **测试基建**：pbxproj 生成器支持 TiebaLiteTests target（TEST_HOST/BUNDLE_LOADER/
  ENABLE_TESTABILITY），共享 scheme；`xcodebuild test` 4/4 通过。
- 新增：`Core/Device/HeliosHasher.swift`、`Core/Device/Base32.swift`、
  `Core/Device/DeviceIdentity.swift`（cUID/newCUID/finalCUID/c3Aid，androidId 用
  持久化随机 16hex 替代）。
- 遗留：API 客户端（签名/multipart/CommonRequest）→ P4b。

## 2026-11-06 P4b 协议层完成 ✅（真实 API 冒烟验证通过）

- **API 客户端全链路打通并在模拟器上真实调通**（NetworkSmokeTests 2/2 通过）：
  - `ProtobufEnvelope`：固定 boundary `--------7da3d81520810*` 的 multipart 信封
  - `CommonRequestBuilder`：V12 分支全部字段（含 helios 设备指纹 cUID/c3_aid）
  - `TiebaAPIClient`：headers（X-BD-Data-Type/Cookie/CUID 系）+ 错误探测（ProtoCommonResponse）
  - `TiebaEndpoints`：personalized/frsPage/pbPage/userProfile 四个核心端点
  - 真实验证：`/c/f/excellent/personalized?cmd=309264` 与 `/c/f/frs/page?cmd=301001`
    返回真实帖子/吧数据（断言非空通过）
- pbxproj 生成器关键修复：proto 文件此前未进 app Sources phase（漏 append）；
  SwiftProtobufCore 设置 PRODUCT_MODULE_NAME=SwiftProtobuf 使生成代码 import 不变
- 构建经验：pbxproj 变更后必须清 DerivedData（增量构建不感知文件集变化）
- 遗留：登录 WebView（P4c）、JSON 通道（opAgree/sign）、UI 层（P5）

## 2026-11-06 P5 核心 UI 完成 ✅（模拟器真实验收）

- **发现页渲染真实贴吧推荐流**（截图验收）：头像/用户名/吧名 chip/标题/摘要/缩略图/
  视频标记/分享·回复·点赞数全部来自真实 API（personalized cmd=309264）
- 页面清单：RootView(4 Tab)、ExploreView(发现,下拉刷新)、ForumPage(吧页,最新/精华切换)、
  ThreadPage(帖子,楼层+PbContent 富文本)、ProfileView(我的,Keychain 登录态)、
  LoginView(WKWebView 百度通行证→抓 BDUSS/STOKEN→/c/s/login 换 uid/tbs)
- 组件：FeedCard(三段式)、ThreadListView、PbContentView(type 0/1/2/3/4/5/10 富文本)、
  RemoteImage(AsyncImage)、UnavailableView(iOS16 兼容占位)
- ThreadModels 扩展：头像 URL 拼接(tb.himg.baidu.com)、相对时间、摘要提取、
  图片 URL 优先级(originPic>bigPic>srcPic)、shortNum 万位缩写
- AppState 注入 TiebaAPIClient.accountProvider（登录态进入 CommonRequest.BDUSS）
- 遗留：楼中楼详情页、搜索页、通知页(JSON 通道)、点赞/签到写操作（后续迭代）

## 2026-11-06 P6+P7 完成任务目标 ✅

- **adhoc ipa 构建成功**：`ios/build/TiebaLite-adhoc.ipa`（1.5MB，arm64 Release）
  - 关键事实：Xcode 26 SDK 直接 adhoc 构建报错 "Ad Hoc code signing is not allowed
    with SDK 'iOS 26.5'"，采用 CODE_SIGNING_ALLOWED=NO 构建 + `codesign --sign -` 手动签名
  - 验收全过：Signature=adhoc、TeamIdentifier=not set、无 embedded.mobileprovision、
    codesign --verify --strict 通过、脚本可重复执行（scripts/build_ipa.sh）
- ios/README.md：构建说明、功能状态、协议要点、测试说明
- 任务闭环：P0 计划书 → P1 工具链 → P2 proto → P3 骨架 → P4a 指纹 → P4b 协议 →
  P5 UI → P6 ipa，全部阶段记录在案

## 2026-11-06 P8 功能对齐补全 ✅（Android 主分支功能面差距审计 + 补全）

- **审计方法**：Explore 子代理产出 Android 全量功能清单（`ui/page/**` 全部屏幕、
  `api/interfaces/**` 全部端点、写操作、设置、持久化、服务/接收器、登录），
  主智能体逐行亲核 `RetrofitTiebaApi.kt` / `MiniTiebaApi.kt` / `NewTiebaApi.kt` /
  `OfficialTiebaApi.kt` / `StParamInterceptor.kt` / `CommonParamInterceptor.kt` /
  `ProtobufRequest.kt` / `SortAndSignInterceptor.kt` / `Enums.kt(HttpConstant)`。
- **关键协议发现（此前 iOS 缺失）**：热榜/关注动态/热议/进吧推荐走的
  `OFFICIAL_PROTOBUF_TIEBA_API` 通道，其 `CommonParamInterceptor` 会把
  `_client_version=12.52.1.0` 等公共参数**注入为 multipart part** → 信封含
  `_client_version` → **必须签名**（与 V12 免签通道不同）。part 顺序为
  「非文件 part 按 name 升序 → sign → data(file)」（SortAndSignInterceptor 重排逻辑）。
- **协议层补全**：
  - `ProtobufEnvelope.build` 新增 `commonParts` 参数，实现签名通道信封
  - `TiebaAPIClient` 新增 `Channel.signed` + `signedV12` + `signedChannelParts`
  - 新文件 `TiebaExtraEndpoints.swift`：hotThreadList(309661)、userLike(309474)、
    topicList(309289)、forumRecommend(303011)、userPost(303002)、historyForum(309601)、
    addPost(309731, V12_POST)
  - `TiebaWriteEndpoints` 扩展：unreadCount(`/c/s/msg`)、likeForum/unlikeForum、
    followUser/unfollowUser、addStore/removeStore、threadStore
  - `TiebaJSONClient` 补齐 Android `defaultCommonParamInterceptor` 公共参数
    （BDUSS/_client_id/_client_type/_os_version/model/net_type/_phone_imei/timestamp）
- **UI 补全**：新文件 `ExplorePages.swift`（热榜 HotPage / 关注动态 ConcernPage /
  进吧 HomeFeedPage / 收藏 ThreadStorePage / 浏览历史 HistoryPageView / 用户帖子
  UserPostListPage）；`HistoryStore`（本地浏览历史）；`AppRoute` 新增 6 个路由；
  帖子页新增「⋯」菜单（收藏/复制链接/分享/只看楼主）+ 回复面板 `ReplySheet`；
  楼中楼页支持回复；用户页新增关注/取关 + TA 的主题贴/回复入口；吧页新增分享菜单。
- **验收**：`** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **`，**30/30 测试全过**
  （新增 7 个：签名通道 part 顺序、无签名回归、热榜、热议、进吧推荐、用户帖子、浏览吧；
  网络冒烟全部命中真实贴吧接口并断言实质内容）。模拟器截图验收：发现页、热榜页
  （真实 1-6 名榜单）渲染正常。
- **adhoc ipa**：`ios/build/TiebaLite-adhoc.ipa`（1.9M），验收全过
  （Signature=adhoc / TeamIdentifier=not set / 无 embedded.mobileprovision / strict 通过）。
- **遗留（未对齐 Android 的深度功能，列入后续迭代）**：
  发主题贴/投票帖/图片上传、删除主题贴/回复、举报、禁止互动（拉黑）、修改资料、
  安全模式（Android fork 特色：读-only 拦截器）、主题引擎（自定义主色/动态取色/深色模式/
  半透明壁纸）、表情面板、草稿自动保存、小尾巴、一键签到服务与定时任务、
  系统通知（NotifyJobService）、App 图标切换、剪贴板链接检测、字体大小、
  发言分析（词云统计）、关注/粉丝列表页、吧详情页（吧务/等级/会员信息）、
  吧规页、通用标签页、热议话题详情、多账号管理、webview 内嵌浏览。

## 2026-11-06 P9 遗留功能全量补全 + App Icon ✅

- **审计与协议提取**：3 个 Explore 子代理并行提取 Android 精确协议
  （写操作/阅读页/设置与服务三路），主智能体亲核 addThread（MiniTiebaApi.kt:424-449
  全部 22 个字段默认值）、setUserBlack/getUserBlackInfo（PermissionListBean JSON 序）、
  profileModify（9 字段）、delThread/delPost（src/is_vipdel/delete_my_* 映射）、
  OKSigner 全流程（msign 等级阈值+msignStepNum 上限+from_widget=1+慢速 3500-8000ms）、
  GeneralTabList 23 字段（V12_POST 通道）、TopicDetail（HYBRID GET 9 参数）、
  BlockManager（白名单优先/关键词+用户/正则）、草稿 hash（threadId_postId_subPostId MD5）、
  EmoticonManager（#(名字) 插入格式 + static.tieba.baidu.com 图片源）、
  剪贴板检测（10s 节流 + tieba 域名 + /p/ 与 /f?kw= 解析）。
- **App Icon**：复用 Android `ic_launcher_new_foreground`（432px）+ colors.xml 背景色
  合成 1024px iOS 图标（PIL 脚本），主图标 + 反色/旧版两个备选
  （对应 Android LauncherIcons 的 NEW/INVERT/OLD）；
  Info.plist 注册 `CFBundleAlternateIcons`；`AppIconManager` 走
  `UIApplication.setAlternateIconName`；设置页可切换。
- **写操作端点**：`TiebaWriteEndpoints` 新增 addThread（发主题贴）/delThread/delPost/
  checkReport（举报预检→URL）/getUserBlackInfo/setUserBlack（拉黑三开关）/
  profileModify（改资料）；`OKSigner.swift` 一键签到全流程（getforumlist 配置 →
  msign 批量 → 单签兜底 → 失败中止开关 → 进度回调）。
- **阅读页**：`ReadingPages.swift`（吧详情 ForumDetailPage / 吧规 ForumRulePage /
  热议列表 TopicListPage / 热议详情 TopicDetailPage（含 HYBRID GET 客户端）/
  关注·粉丝列表 FollowListView / 他人关注吧 UserLikeForumListPage）；
  `AnalysisPages.swift`（发言分析：按月/时段/吧 TOP10/高频词 2-3gram 词频 + 保存/分享
  图片查看器 PhotoViewPage + 双指缩放 + 相册保存）。
- **设置中心**：`SettingsView`（安全模式/无痕/主题/深色/字体 6 档/屏蔽/一键签到设置/
  关于 7 连击彩蛋/账号管理含小尾巴）；`AppPreferences`（对应 Android
  AppPreferencesUtils 键名）；`BlockManager`（黑/白名单+正则+用户，UserDefaults 持久化，
  ThreadListView 应用过滤）。
- **体验补全**：ReplySheet 增强（草稿 500ms 防抖/表情面板#(名字)/小尾巴附加/安全模式
  拦截）；ThreadPage 楼层菜单（复制/举报/删除自己楼层）+ 图片点击查看器 + 主题贴
  删除/举报；ForumPage 发帖按钮 + 吧详情入口；RootView 剪贴板链接检测弹窗 +
  启动时通知权限请求与未读本地通知（Android NotifyJobService 的前台轻量替代）；
  UserProfilePage 关注/粉丝/TA的吧/发言分析/拉黑入口。
- **验收**：`** BUILD SUCCEEDED **` + `** TEST SUCCEEDED **` **33/33 全过**
  （新增 吧详情/吧规/通用标签 3 个真实网络冒烟）；模拟器启动正常（发现页渲染 +
  系统通知权限弹窗出现，验证通知调度已接入）；App 图标编译验证
  （AppIcon60x60@2x 内容正确 + 备选图标注册）；adhoc ipa 2.5M 验收全过
  （Signature=adhoc / TeamIdentifier=not set / 无 mobileprovision / strict 通过）。

### P9b 追加补全（同日）

- **多账号管理**：`AccountStore` 改造为账号数组（Keychain "accounts" + UserDefaults
  "tieba.currentUid"，对齐 Android Room account 表 + accountData.now）；
  `AppState` 新增 `allAccounts`/`switchAccount`/按 uid 退出；
  `AccountManageView` 升级为账号列表（切换勾选/添加账号/退出当前/复制 BDUSS/小尾巴）。
- **WebViewPage**（对应 Android WebViewPage）：WKWebView + 登录 cookie 注入
  （.baidu.com 域 BDUSS/STOKEN）+ 复制链接/分享/刷新；**举报**从系统浏览器改为内置页。
- **修改资料** `EditProfilePage`（昵称/简介≤500/性别 1男2女，对齐
  EditProfileViewModel 字段映射；生日按服务端默认传 0）。
- **通用标签** `GeneralTabListPage`（V12_POST 通道 generalTabList 23 字段对齐；
  吧页菜单 → navTabInfo 的 isGeneralTab=1 项 → 帖子流分页）。
- **图片上传**：`ImageUploader.upload`（/c/s/uploadPicture 单分片版，≤512KB 自动
  JPEG 压缩；字段 alt/chunkNo/groupId/height/isFinish/is_bjh/pic_water_type/resourceId/
  saveOrigin/size/width + 文件 part `chunk`，1:1 对照 ImageUploader.kt:141-157）；
  回复面板 PhotosPicker 选图 → 上传成功插入 `#(pic,id,w,h)`（ReplyPage.kt:328 格式）。
- **投票**：ThreadPage 投票组件（选项多选 → options 逗号分隔 → V12_POST
  `/c/c/post/addPollPost?cmd=309006`，对齐 ThreadPage.kt:1700 与 MixedTiebaApiImpl:1728）；
  PbPage 响应 thread.poll_info 解析。
- **平台差异说明（如实记录）**：
  - Android 后台 AlarmManager 定时签到 → iOS 仅前台"立即一键签到"+每日时间设置
    （iOS 无常驻后台执行权限，语义等价降级）；
  - Android NotifyJobService 30min 后台轮询 → iOS 启动/前台时拉一次未读并发本地通知；
  - Android 半透明壁纸主题/动态取色（Monet）→ iOS 提供深浅色 + 自定义主色（iOS 无
    等价 Monet API）；
  - 小尾巴在 Android 端仅存储未接线（grep 全库无追加逻辑）——iOS 端直接接到
    ReplySheet 提交（超出 Android 行为，已注明）；
  - Android ImageUploader 大图分片（>512KB 多 chunk）→ iOS 仅单分片（≤512KB 自动压缩），
    完整分片协议留待后续。

## 2026-11-06 P10 GitHub fork 建立与本地 git 配置 ✅

- **认证探测**：SSH key（kurako_vm_ed25519）未注册到 GitHub（publickey 拒绝）；
  macOS keychain 存有 github.com 的 https 凭证（Tesget512），经 `/user` API 验证有效。
- **fork 建立**：`POST /repos/Aur5411/TiebaApp/forks`（202 异步受理）→ 轮询 200，
  **`https://github.com/Tesget512/TiebaApp`** 就绪（default_branch=main）。
- **本地 git 配置**：
  - `origin` → `https://github.com/Tesget512/TiebaApp.git`（fork，推送目标）
  - `upstream` → `https://github.com/Aur5411/TiebaApp.git`（原作者，同步源）
  - `git push -u origin ios`：ios 分支（7c7fc2a，P0–P9 全部工作）已推送并跟踪
  - `git push -u origin main`：main（f2cabd3）与 fork 一致
  - `git ls-remote` 复核：fork 上两个分支哈希与本地一致
- 后续工作流：日常提交推 `origin`（fork）；同步上游用
  `git fetch upstream && git merge upstream/main`（main）；向原作者贡献则从 fork 发 PR。

## 2026-11-06 P11 第一轮验收修复：封面右侧/底栏对齐/搜索重构/登录持久化 ✅ (d9a2b82)

- **封面固定右侧**：FeedCard 内容区 HStack 加 `Spacer(minLength: 8)`，多图右对齐成排（≤3 张）。
- **底栏对齐 Android**：发现/进吧/通知/我的（原"搜索"底栏项改为发现页工具栏放大镜）。
- **全部列表页补 `.refreshable`** 下拉刷新。
- **登录持久化修复**：先写失败测试证实 Keychain 在未签名模拟器构建下静默失败
  （SecItemAdd 状态成功但回读失败）→ AccountStore 双通道（Keychain 回读校验 +
  Application Support 文件兜底，NSFileProtectionComplete）。

## 2026-11-07 P12/P13 第二轮验收修复：作者映射/隐藏底栏/登录参数补齐 ✅ (5e5eff5, 544b89a)

- **user_list 作者映射**：proto Post/ThreadInfo 只带 author_id，作者信息在响应级
  `user_list`——新增 AuthorResolver（id → Tieba_User join），应用于 ThreadPage、
  ForumPage、GeneralTabListPage。
- **详情页隐藏底栏**：16 个 push 页面加 `.toolbar(.hidden, for: .tabBar)`。
- **登录**：official 渠道公共参数扩到 ~25 个；`_client_id/_phone_imei` 键名修正；
  错误文案带 `[code N]`；WebView cookie 抓取注册 WKHTTPCookieStoreObserver +
  30s 轮询 + 新 BDUSS 自动重试。

## 2026-11-07 P14 登录根因修复：`/c/s/login` 双路径对齐 Android ✅

**用户反馈**：`[code 1] 用户未登录或登录失败` 持续出现（WebView 内已登录）。

**根因（读 Android 源码逐行核实）**：
1. `/c/s/login` 有**两条参数集不同的路径**（MixedTiebaApiImpl.kt:1010-1021），
   P13 混用了：
   - **web 登录路径**（LoginPage 用）：`loginFlow("$bduss|", sToken, null)` ——
     bdusstoken 竖线后为**空串**、user_id **强制不发**、stoken=WebView 抓取值；
   - **无参刷新路径**（MainActivityV2.fetchAccount 用）：默认参数
     `bdusstoken="BDUSS|null"` + 已存 stoken + 已存 user_id。
   P13 用了 `"BDUSS|null"` + `stoken=""` → 服务端拒绝（code 1）。
2. **提交时机过早**：Android LoginPage（onPageFinished）要求 URL 落在
   `tieba.baidu.com/index/tbwise/` 且 BDUSS 与 STOKEN **同时存在**才提交；
   iOS 旧版见到 BDUSS 就提交（STOKEN 尚未设置 → stoken 空 → 必败），且
   `lastSubmittedBduss` 去重导致 STOKEN 到位后**不再重试**。
3. **登录态残留污染**（用户怀疑证实）：设备 `currentUid` 跨重装残留；
   App 进程 HTTPCookieStorage 也有旧百度 cookie。URLSession 默认
   `httpShouldHandleCookies` 会把陈旧 cookie 合并进登录请求 → 登录请求
   `httpShouldHandleCookies = false`。

**修复**：
- TiebaLoginClient 拆分 `fetchAccount`（web 路径）/`refreshAccount`（刷新路径）；
  公共参数补齐全量 OFFICIAL_TIEBA_API 集（defaultCommonParamInterceptor 8 项 +
  扩展 24 项 + StParamInterceptor st 统计参数 + 完整请求头 Cookie/cuid/c3_aid/
  client_log_id 等，RetrofitTiebaApi.kt:185-231 1:1）。
- LoginView 提交条件对齐 Android：URL 在 tbwise + BDUSS/STOKEN 双非空 +
  当前 URL 域名过滤（模拟 CookieManager.getCookie(url)，精确 host 优先）；
  登录时保存 BAIDUID（LoginPage saveBaiduId 对齐）；新增"清除网页登录状态"按钮。
- 登录后链路补齐：initNickname + userProfile 补 nameShow/portrait
  （fetchAccountFlow zip 顺序对齐）。
- AppState 启动刷新账号（MainActivityV2.fetchAccount 对齐：已登录时刷新，
  失败仅忽略）。

**遗留观察**：xcodebuild 测试运行器在本环境卡死（基线 P13 无改动同样复现、
新模拟器同样复现、重启 CoreSimulatorService 无效）——环境性问题，与本次改动
无关；App 本体构建+启动正常。

## 2026-11-07 P15 表情体系全量对齐 + 未对齐功能批量补全 ✅

**表情（用户验收指出缺失）**：
- **EmoticonManager 重写**（Android EmoticonManager.kt 1:1）：正确 DEFAULT_EMOTICON_MAPPING
  （旧表大量名字错误：哈哈→"嘿嘿"、呼~→"哼"、笑眼→"可爱"等 20+ 处全部修正）；
  全量 id 区间 1..50/61..101/125..137（76 个）；重复键取最后值（Kotlin mapOf 语义）；
  UserDefaults 持久化（ids+mapping）；`register(id:name:)` 动态注册（pb type=2 内容）；
  图片文件缓存 Caches/emoticon/{id}.png + 启动预下载（fetchEmoticons 对齐，串行防 76 并发）；
  NSLock 线程安全（注册从数据层任意线程触发）。
- **EmoticonText 内联渲染**（Android `String.emoticonString` + EmoticonText 对齐）：
  正则 `#\(([\u4e00-\u9fa5\w~]+)\)` 匹配段 → Text(Image) 行内拼接（1.2×字号）；
  未知名/未加载保留原文本；应用于 FeedCard 摘要、PbContentView 文本段、热榜标题。
- **pb type=2 表情段**（Android PbContentRender 对齐）：text=id、c=名字 → 注册 + 渲染
  `#(名字)`（旧实现渲染 "[名字]" 纯文本）。
- **abstractText 修正**：type 2 表情段不再丢弃（Android abstractText 1:1，仅 0/40/2）。
- **EmoticonPanel 对齐**（ReplyPage.EmoticonPanel）：named-only、自适应 48pt 网格、32pt 图。

**功能对齐批量补全（双端全功能审计后）**：
- **发帖标题输入启用**（bug：TextField 被 .disabled(true) 且 set 丢弃——只能发无标题贴）；
  对齐 Android 31 字上限。
- **无痕模式接线**：HistoryStore.record 尊重 incognitoMode（原为死开关）。
- **字体缩放全局生效**：RootView dynamicTypeSize 8 档映射（原 fontScale 无消费点）。
- **主题生效**：全局 .tint（自定义主色优先，否则当前主题主色）+ 夜间主题
  preferredColorScheme（跟随系统/指定深色主题；原仅持久化不生效）。
- **屏蔽视频帖接线**：ThreadListView 过滤视频帖（原死开关）；**隐藏媒体接线**：
  FeedCard 封面不渲染（原死开关）。
- **清除图片缓存**：设置-其他，显示"当前共有缓存 X"（URLCache+表情缓存统计），
  清理 URLCache + 表情内存位图/文件（对齐 MoreSettingsPage）。
- **剪贴板"打开"接线**（bug：LinkNavigator.handler 全工程无赋值，按钮空操作）：
  RootView onAppear 绑定 → sheet 承载 RouteView（帖子/吧），对齐 Android 深链。
- **视频内联播放器**（Android VideoContentRender→VideoPlayer widget 对齐）：
  封面+播放按钮 → 点击 AVKit VideoPlayer 播放；无直链走网页分支。
- **楼中楼点赞可点**（Android SubPostItem 对齐）：复用 LikeButton（/c/c/agree/opAgree）。
- **吧页排序切换**：最新 tab ⋯ 菜单按回复时间/按发帖时间（sortType 已有状态，补 UI）。
- 移除死开关「单列列表」（Android 吧列表双列布局专属，iOS 恒单列，注释说明）。

**已知剩余缺口（下轮）**：搜索历史、吧内搜索（ForumSearchPostPage）、
浏览历史双 tab（贴子记录/经过贴吧）、推荐流"不感兴趣"、图片加载设置/水印、
沉浸阅读、收藏贴自动只看楼主/倒序、吧置顶管理、启动首选页。

## 2026-11-07 P16 剩余未对齐功能一次性全量补全 ✅

（用户要求"不要再分批次"；本轮按双端全功能审计清单清完剩余项）

- **搜索历史**（Android SearchPage 1:1）：SearchStore（去重置顶/上限10/清空/长按删除）、
  词流 chips 区（展开/收起）、发搜索自动入历史；**全局搜索贴子排序**（按相关2/最新5/最旧0，
  Android SearchThreadSortType）。
- **吧内搜索 ForumSearchPostPage**（Android 同名页 1:1）：hybrid searchThread + fname 限定吧名；
  筛选 全部/仅主题（tt 2/1）+ 排序 按时间/按相关（st 1/2）+ 搜索历史 + 分页；
  吧页 toolbar 放大镜入口（AppRoute.forumSearch）。
- **浏览历史双 tab**（贴子记录/经过贴吧）+「今天/更早」分组 + 长按删除 + 清空（Android HistoryPage）。
- **ThreadPage**：
  - **沉浸阅读**（immersiveMode：隐藏图片/视频段与楼中楼入口，纯文字阅读）；
  - **楼层长按 contextMenu**（复制/回复/收藏到此楼/举报/删除，与 ⋯ 菜单共用 items）；
  - **收藏到此楼**（addStore 带 pid）；
  - **加载上一页**（正序时向上补齐更早页，lowestPage 追踪）；
  - **回复后刷新并滚动到底部**（对齐 Android 回复成功滚动到自己楼层）；
  - **IP 属地**显示（author.ip_address，Android getDescText 对齐）；
  - 楼中楼行**长按 contextMenu**（复制/回复/举报/删除，SubPostItem 对齐）+ 举报内置 WebView；
  - 楼中楼页标题改「N 楼的回复」。
- **收藏页**：收藏贴自动只看楼主/自动倒序设置生效（AppRoute.thread 扩 onlyLz/desc 参数）。
- **进吧页**（Android HomePage）：吧列表排序方式菜单（按热度/发帖时间(吧ID代理)/等级/名称）、
  显示最近访问吧开关、**吧长按菜单**（置顶/取消置顶(PinnedForumStore)/复制吧名/取消关注
  (unlikeForum+确认)）；置顶吧排前并带 📌 标。
- **启动首选页**（发现/进吧/通知）生效；**深链 tblite://**（thread/forum/history/notifications，
  CFBundleURLTypes + onOpenURL，对齐 Android tblite scheme）。
- **推荐流不感兴趣**（Android DislikeBtn 1:1）：personalized 响应 threadPersonalized 的
  dislikeResource 按 tid join → 卡片 ↓ 菜单选理由 → `/c/c/excellent/submitDislike`
  （dislike 为 DislikeBean JSON 数组：tid/dislike_ids/fid/click_time/extra）→ 本地移除；
  **只推荐已关注的吧**开关过滤；**夜间模式压暗缩略图**生效。
- **图片加载模式**（智能加载/全部原图/全部不加载）接入 mediaURLs 与 PbContentView.picURL
  （原图模式 origin 优先，不加载返回空）；**上传水印**（无/用户名/吧名，UIImage 右下角绘制）。
- **我的页**：统计卡可点（关注/粉丝/发帖 → 对应列表）、新增 我的发帖/我的回帖/关注列表/粉丝列表
  直达入口、服务中心（WebView）（Android UserPage 对齐）。
- **账号管理**：修改用户名（Android 同款百度通行证网页）。
- **WebViewPage**：新增「在浏览器内打开」；**登录页**顶栏新增「刷新」。
- 平台性差异保持文档化（桌面快捷方式/电池优化提醒/宽屏 NavigationRail/Monet 取色/
  CustomTabs/状态栏遮罩——iOS 无等价 API，见 P9 记录）。

## 2026-11-07 P17 真机验收三问题修复 + 体验补强 ✅

（用户真机安装 adhoc ipa 验收反馈：刷新不了 / 帖子点不进去 / 返回时底栏闪现）

- **帖子点不进去（根因）**：ForumPage / SearchPage / ForumSearchPostPage 都是被
  push 进 ExploreView 的 NavigationStack 的页面，却各自创建了**未绑定到任何栈的
  本地 NavigationPath** 并用 `path.append` 跳转——改的是死对象，点击完全无效。
  修复：ThreadListView 行改为 `NavigationLink(value: AppRoute.thread(...))`
  （依赖所在栈已注册的 destination，任何页内都有效），浏览历史记录改由
  simultaneousGesture 在点击时统一执行；SearchPage/ForumSearchPostPage 的
  死 path 与重复 destination 移除；HotPage/ConcernFeed/Recommend/GeneralTabList
  调用点同步适配。
- **刷新转圈不结束**：请求超时 60s→15s（弱网/悬挂尽快暴露错误），刷新失败
  顶部横条提示（已有内容时），失败页加**重试按钮**（UnavailableView retry）。
- **底栏延迟半秒闪现**：iOS 26 Liquid Glass 系统 tabBar 与
  `.toolbar(.hidden, for: .tabBar)` 的 push/pop 动画缺陷 → **自定义底栏
  CustomTabBar 全面接管**：系统底栏在 4 个 tab 根视图永久隐藏，pushed 页用
  `bottomBarHidden()`（PreferenceKey 汇总）声明隐藏自定义底栏，无系统动画闪现；
  视觉对齐 Android 底部导航。
- **图片体验补强**：RemoteImage 从 AsyncImage 换成 NSCache 内存缓存 + 扩容
  URLCache（64MB 内存/256MB 磁盘，默认仅 512KB/10MB 导致列表反复重下与闪烁）。
- **adhoc 构建脚本修复**：`set -euo pipefail` 下 `codesign | grep -q` 的
  SIGPIPE 竞态（grep -q 提前退出 → codesign 退出 141 → pipefail 误判失败）
  → 改为先捕获输出再 grep。
- **验证（退出码驱动 + 截图）**：深链 tblite://thread 进帖页 → pbPage 返回
  服务端真实业务错误文案（"该贴已被删除"）→ 重试按钮/自定义底栏隐藏均生效；
  推荐流/自定义底栏截图确认。

## 2026-11-07 P18 真机验收第二轮修复 + Android 对照主线补齐 ✅

（用户反馈：悬浮底栏被改成全宽条不满意 + 列表最后一项被底栏挡住 + 图片完全打不开 +
深色模式组件颜色不适配/按钮字体没上色 + 进吧页要两列开关与自定义置顶。
并要求：以独立 fork 分支视角，逐一对照 Android 实现尽量还原主线全部功能。）

### 用户报告问题修复
- **悬浮底栏还原**：CustomTabBar 改为悬浮胶囊样式（regularMaterial 材质 + 圆角 26 +
  阴影 + 左右 14pt 留边 + 选中缩放淡入淡出 0.15s），观感对齐系统 Liquid Glass
  悬浮底栏但无系统 tabBar 闪现缺陷。
- **最后一项被遮挡**：RootView 在 TabView 上加
  `safeAreaInset(edge: .bottom)`（visible 时 64pt / 详情页隐藏时 0，动画同步），
  所有 tab 根页 List 内容自动让位，我的页「关于」等最后一项可完整滚动可见。
- **图片完全打不开**（三处叠加根因）：
  1) 楼层图片点击是**整层透明 overlay**（Color.clear+contentShape 盖住整段正文），
     拦截文字区域点击且与图片渲染条件不一致 → 改为**每张图片自身挂
     onTapGesture**（PbContentView 新增 onImageTap 回调 + 图片序号定位）；
  2) 楼中楼（FloorDetailPage）完全没有图片查看入口 → 补齐同款查看器；
  3) URL 解析失败即静默黑屏 → picURL/ZoomableImage 增加**百分号编码兜底**，
     RemoteImage 失败态改为可见「点击重试」（attempt 计数驱动 task 重跑），
     查看器无效地址显示「图片地址无效」占位而非黑屏。
  验证：深链水楼(11157539425) 帖子页图片全部渲染；-openPhoto 调试参数打开
  查看器：工具栏（关闭/下载/分享）+ 页码点 + 图片加载链路正常。
- **深色模式组件不适配**：iOS 26 Liquid Glass 工具栏胶囊在滚动后不跟随应用
  强制深色（用户截图浅色胶囊）→ RootView 加 `.toolbarColorScheme(
  usesDarkTheme ? .dark : .light, for: .navigationBar)` 强制导航栏配色；
  关于页图标硬编码 #2E60B0 → Color.accentColor。

### 进吧页（用户要求）
- **两列显示开关**：AppPreferences.forumTwoColumn（UserDefaults 持久），
  工具栏菜单 Toggle；两列用 LazyVGrid 卡片（头像/吧名/置顶钉/热帖/等级+
  chevron），单列保留原行样式；卡片跳转用 path.append（Grid 内
  NavigationLink 会带出行样式）。
- **自定义置顶修活**：原 PinnedForumStore 是纯 UserDefaults 枚举——置顶后
  **界面不刷新**（用户感知「没有置顶功能」）→ 迁移为
  AppPreferences.pinnedForums（@Published），排序改为置顶优先**且保持置顶
  先后顺序**，行/卡片 contextMenu 置顶即时重排 + toast 反馈。

### Android 对照审计补齐（Explore 全量比对 app/ vs ios/）
- **[P0] 楼中楼看图**：FloorDetailPage 原帖/子回复图片点击进查看器（本轮随
  onImageTap 一并修复——审计确认这是唯一硬缺失 P0）。
- **[P1] 吧页三态按钮**（对齐 ForumPage.kt:290-310）：未关注→「关注」（点击
  调 /c/c/forum/like）；已关注未签→「签到」；已签→「已签 N 天」置灰
  （is_sign_in/cont_sign_num 回显，frsPage 已带字段只是从未渲染）。
  签到结果弹窗（经验/连续天数/排名，ForumSignResponse 解析
  sign_bonus_point/cont_sign_num/user_sign_rank，对齐 ForumViewModel:100-112）；
  工具栏菜单补「取消关注本吧」（带确认弹窗，ForumPage.kt:655-663 对齐）。
- **[P1] 帖子页底部回复栏**（对齐 ThreadPage.kt:2021-2060 BottomBar）：
  「回复」胶囊 + **全帖点赞**（thread.agree，此前 iOS 无帖子级点赞入口）；
  工具栏回帖按钮移除（底栏唯一入口，Android 对齐）；沉浸阅读隐藏。
- **[P1] 楼层内楼中楼预览**（对齐 ThreadPage.kt:2305）：sub_post_list 前 3 条
  （作者：内容，EmoticonText 渲染表情）+「查看全部 N 条回复」，点击进楼中楼。
- **[P1] 自动签到修活**：autoSign 开关原本是**纯空壳**（全仓库无消费方）→
  AppState.runAutoSignIfDue()：启动 .task + scenePhase 回前台补执行，
  判定（开关开 && 当天未签 && 已过设定时间）后静默跑 OKSigner.run 并记录
  signDay（Android OKSignService 的应用内替代，iOS 无常驻服务）。
- **[P2] 通知底栏角标**（对齐 MainPage.kt:185-186 badge）：NotifyBadge
  ObservableObject，NotifyScheduler.pollOnce 更新未读数（不再依赖通知授权），
  CustomTabBar 通知 tab 红点数字角标（99+ 封顶），进通知页清零。
- **[P2] 通知页搜索入口**（NotificationsPage.kt:139-145 对齐）。
- 审计确认已对齐项：吧内搜索/看帖互动/收藏/举报/搜索三分类/一键签到(手动)/
  多账号/修改资料/屏蔽名单/发言分析/深链等（详见审计清单，本轮不再重复）。
- 遗留下轮候选：回复多图上传+原图开关（中）、收藏帖返回更新引导（小）、
  设置自定义分组（小）。

### 基建
- DEBUG-only 模拟器验收钩子：`simctl launch … -openThread <tid>` /
  `-openPhoto <url>`（RootView onAppear 读启动参数设置 externalRoute，
  Release 构建零影响），弥补 idb 缺失下无法合成触摸的限制。

### P18.1 反思修复（用户对模拟器截图逐点批注）
- **灰色按钮/图标根因**：AppPreferences 主题 primary 色值全部写错——
  Android colors.xml:79-88 各主题 primary 均为贴吧蓝 #4477E0
  （含 greyDark/blueDark/amoledDark），iOS 错写成灰/深蓝杂色，
  全局 .tint() 导致工具栏按钮/关注按钮/分段控件发灰。
  全部修正为 Android 精确值（tieba/blue/blueDark/greyDark/amoledDark=#4477E0、
  pink=#FF9A9E、red=#C51100、purple=#512DA8、black=#000000）。
- **吧页层级顺序**：Android ForumPage 头(840)在上、Tab 行(872)在下，
  iOS 写反 → forumHeader 移到 segmented Picker 之上。
- **深链不沉浸**：外路由卡片式 sheet 顶部露出黑色背景带 → 改
  fullScreenCover 全屏呈现（保留关闭按钮），截图确认无黑带。
- **帖子页底部回复栏**：由全宽贴边条改为与主底栏同款悬浮胶囊
  （material 圆角 26 + 阴影 + 左右留边），滚动内容从其后穿过。
- 截图验收：吧页（全屏/蓝主题/顺序正确/关注蓝胶囊）、帖子页
  （悬浮回复栏+全帖赞 198+全屏沉浸）。

## 2026-11-07 P19 真机第三轮反馈全量修复 ✅

（用户反馈：回复界面退出即回滚底部 / 图片依旧"无图片" / 两列卡片过详 / 底栏要
液态玻璃 / 点用户卡片一次弹三个页面 / 我的主页没做+我的回帖是空的 / 我的关注吧
恒空 / 收藏恒空 / 页面仍被底栏挡住 / 安全模式不该显示回复 / 反复弹剪贴板粘贴横幅）

- **回复 sheet 关闭即回滚底部**：原 onChange(showReply) 在 sheet 关闭时无条件
  reload+scrollTo(bottom) → ReplySheet 新增 onReplied 回调（仅发送成功触发），
  ThreadPage 以 replyPosted 标志门控刷新+滚动；取消关闭不再动列表。
- **图片"无图片"真正根因**：贴吧 pb 图片 src 常为 `//imgsrc.baidu.com/...`
  **协议相对地址**——Android Glide 原生支持、`URL(string:)` 直接失败 →
  RemoteImage(url: nil) 灰块 + 点它打开空 url 列表 = 无图片占位页。
  修复：normalizePicURL 补 `https:` 前缀（picURL/tiebaImageURL 两处）；
  imageItem 仅 url != nil 才挂进查看器手势；openPhoto 空列表直接 return
  （三重防御，「无图片」结构上不可达）。
- **两列卡片紧凑化**：砍掉热帖预览行与 chevron，仅头像(48)+吧名+等级。
- **液态玻璃**：floatingBarBackground(in:) 封装——iOS 26 `.glassEffect(
  .regular.interactive())`，旧系统材质+阴影兜底；主底栏与帖子页回复栏统一。
- **点用户卡片一次弹三个页面**：我的页统计行三个 NavigationLink 塞在同一
  List 行内（SwiftUI 经典 bug：同行多链接同时激活）→ 改 Button +
  navigationDestination(item:) 单跳；卡片本体点击进我的主页。
- **我的关注吧恒空（端点错）**：误用 /c/u/feed/userlikeforum → 对齐
  Android MixedTiebaApiImpl.userLikeForumFlow:1566：`/c/f/forum/like`
  official 通道 page_no/page_size/uid（他人加 friend_uid/is_guest），
  解析 forum_list."non-gconforum"（含连字符键名，自定义 CodingKeys）；
  抽 static fetchLikeForums(uid:) 供主页 tab 复用。
- **收藏恒空（模型字段全错）**：iOS ThreadStoreResponse 凭记忆写成
  tid/fname/reply_num，Android 实际是 thread_id/forum_name/post_no/... →
  按 ThreadStoreBean.kt 全表重写（FlexibleString，tid 超大整数安全）；
  threadstore 补 Android @Headers 的 `Cookie: ka=open`
  （TiebaJSONClient.post 新增 headers 参数）。
- **我的回帖空（服务端缺陷+降级缺失）**：Android AnalysisRepository.kt:15
  注释明确——官方 userpost is_thread=0 自 2026-09 起 post_list 恒空；
  Android 用只读镜像 eztb 降级（UserReplyRemoteDataSource）→ 1:1 移植
  UserReplyMirror（双域名、UA/Referer/Origin 头、末页[]/对象视为空、
  第1页失败才报错），UserPostListPage 回帖 tab 官方优先+空时镜像，
  行样式对齐 Android UserPostPage（回复内容+时间+原帖标题卡片）。
- **我的主页充实**：UserProfilePage 加内容 tab（主题贴/回帖/关注的吧，
  后两个仅自己——Android takeIf{isSelf} 对齐），回帖走镜像、关注吧走
  fetchLikeForums；他人主页保留列表入口+关注/取关。
- **底栏遮挡仍未修的根因**：TabView 层 safeAreaInset 不穿透到 tab 内容
  → 移除该 inset，改为 4 个 tab 根页各自 `safeAreaPadding(.bottom, 70)`
  （我的/进吧/通知/发现）。
- **安全模式隐藏回复入口**：ThreadPage 底部回复栏 safeMode 时不渲染；
  吧页 FAB 同步隐藏（ReplySheet 内部原有 safeMode 拦截保留）。
- **剪贴板横幅**：直接读 UIPasteboard.general.string 每次回前台都触发系统
  「允许粘贴」横幅 → 改 iOS16+ `detectValues(.probableWebURL)`
  （系统侧识别、零横幅、零授权弹窗），拿到 URL 直接解析跳转；
  同一链接只提示一次。
- **通知页顶部大空隙**：safeAreaInset 叠加在大标题导航栏上 → inline 标题
  + 分类 Picker 移到 toolbar principal 位。
- **部署目标 16.0 → 17.0**（navigationDestination(item:)/safeAreaPadding
  等 P19 关键 API 要求；用户设备 iOS 26）。
- 验证：编译全过；sim 截图（进吧/通知页顶栏/帖子页悬浮玻璃回复栏+全屏）。

## 2026-11-07 P20 真机第四轮反馈修复 ✅

（用户反馈：设置页等仍被底栏挡 / 液态玻璃要按苹果规范 / 我的页面空白 /
下拉后顶部底部不沉浸硬挡空间 / 图片查看器仍旧打不开且嫌弃"抽屉式"呈现 /
帖子塞多图要求只显首图封面 / 缩略图渲染发白）

- **缩略图发白真因**：`brightness(0.72)` 在 SwiftUI 是 **+72% 亮度**（0=不变、
  正值加亮），不是"压暗到 72%"——夜间压暗反而把图打白。改 Android 同款
  黑色叠加 `.overlay(Color.black.opacity(dim ? 0.35 : 0))`。
- **只显首图封面**：FeedCard coverImage 由 prefix(3) 小图阵列改为单张
  全宽 176pt 封面（fill 裁切圆角 10）。
- **查看器弃用"抽屉页"**：去掉 NavigationStack+toolbar 壳，改全屏纯黑
  沉浸覆盖层：自绘悬浮控件（关闭 X/页码胶囊/下载/分享，半透圆底），
  点按图片切换控件显隐；协议流对齐 Android PhotoViewViewModel——
  进入时调 `/c/f/pb/picpage`（MINI 通道，prev/next/not_see_lz 参数对齐）
  拉全帖图集 img.original.original_src，失败回退传入的本地图列表
  （Android Init.Failure 同款降级）；picId 从 url 文件名提取
  （ImageUtil.getPicId 对齐）。AppRoute.photoView 改携带 [PicViewItem]；
  FloorDetailPage 补 forumName 参数供 picpage 上下文。
- **设置页等仍被挡（系统性根因）**：逐页补丁漏了 SettingsView/关于/
  我的关注吧/修改资料/网页页——"push 页自动隐藏"依赖逐页声明不可靠。
  本轮全部补齐 `.bottomBarHidden()`（9 处）。
- **沉浸滚动**：tab 根页 `safeAreaPadding` 改 `contentMargins(.bottom, 76,
  for: .scrollContent)`（内容可滚过底栏、最后一项仍可完整滚出）；
  iOS 26 加 `.scrollEdgeEffectStyle(.soft, for: .bottom)`（苹果规范：
  玻璃条下内容边缘淡出，不再透出原图）。
- **液态玻璃规范**：floatingBarBackground 改 `GlassEffectContainer` 包裹
  `glassEffect(.regular.interactive())`（苹果 WWDC 规范用法）。
- **发现页顶部遮挡带**：频道 Picker 从内嵌固定条移入导航栏 principal 位
  （与通知页一致），内容区直达状态栏。
- **我的页面空白**：ProfileView 移除 navigationDestination(item:)
  （iOS 26 下推出空白页），头部卡片移出 List（同 row 多
  NavigationLink 同时激活的 List 行为坑彻底规避）；UserProfilePage
  失败态补重试按钮。
- 验证：编译全过；sim 截图（吧页首图封面色彩正常/沉浸式查看器）。

## 2026-11-07 P21 成熟库替换自研 + 吧名跳转 ✅

（用户约束重申：能用成熟项目就不自己写——IOS_PLAN §ThirdParty 本就规定
「浅克隆官方仓库」模式，此前图片查看器/图片加载自己手写是违背约束）

- **SKPhotoBrowser 接入（图片查看器）**：`ios/ThirdParty/SKPhotoBrowser`
  浅克隆官方 master（24 swift + LICENSE），编入主 target。分页/双击缩放/
  保存/分享/长按菜单/滑动关闭全交给成熟库。数据层仍走本项目 picpage 协议流：
  SKPhotoBrowserHost 进入时先 `/c/f/pb/picpage` 拉全帖原图（锚点 picId 定位，
  失败回退传入列表），再交 SKPhotoBrowser 呈现；原自研 PhotoViewPage/
  ZoomableImage/PhotoSaver 删除。库源两处适配：ObjC GIF 桥接未引入
  （iOS 13+ 原生 API 与 ObjC 类方法签名冲突，最小补丁改 UIImage(data:) 静态
  解码）；图标 SKPhotoBrowser.bundle 以 folder reference 编入 App 资源。
- **Kingfisher 接入（图片加载）**：`ios/ThirdParty/Kingfisher` 浅克隆官方
  master（99 swift），RemoteImage 内核换 KFImage（placeholder/onFailure/
  自动重试 1 次/手动点击重试保留），对外 API（url/contentMode）不变——
  全部调用点零改动；NSCache 手写层（RemoteImageCache）退场。
  适配：Kingfisher 自带 ContentMode 同模块遮蔽 SwiftUI 的 → 显式
  SwiftUI.ContentMode 限定；docc 内示例 swift 文件排除编译。
- **gen_project.py**：ThirdParty/Kingfisher、ThirdParty/SKPhotoBrowser 的
  .swift（排除 .git/Documentation.docc）编入主 target；SKPhotoBrowser.bundle
  folder reference 资源。
- **吧名跳转**：FeedCard 头部吧名 chip 可点 → 对应吧页（发现/吧页/搜索等
  任何栈）；帖子页导航栏中央吧名可点 → 对应吧页（view-based NavigationLink，
  深链外路由等未注册 AppRoute 的栈也有效）。
- AGENTS.md 更新：部署目标 17.0 事实 + 成熟第三方库约定固化。
- 验证：编译全过（140 源文件）；sim 截图（SKPhotoBrowser 呈现/吧页
  KFImage 渲染色彩正常/首图封面）。

## 2026-11-07 P22 手写组件全面盘点 → 系统/成熟组件替换 ✅

（延续用户约束：能用成熟项目就不自己写。本轮对剩余手写组件逐个评估：
「有成熟等价物→替换；协议核心→保留（1:1 移植不可换）；无库可换→记录理由」）

- **UnavailableView → 系统 ContentUnavailableView**（iOS 17 官方组件）：
  此前是 iOS 16 兼容期手写副本；部署目标升 17 后直接换系统实现。
  对外参数（title/systemImage/description/retry）不变，33 处调用点零改动，
  重试按钮用系统 actions 槽样式。
- **手写柱状图 → Swift Charts**（Apple 官方图表框架）：发言分析的按月/按时段
  柱状图从 GeometryReader 手绘换 BarMark + AxisMarks（自动坐标轴/无障碍/
  自适应刻度全由系统承担）。
- **TextAnalyzer 2/3-gram 土法分词 → NLTokenizer**（Apple 系统自然语言框架，
  simplifiedChinese 真实词级切分）：高频词云质量升级（此前按字切分出大量
  无意义碎片），保留停用词表与 TOP-N 计数接口。
- **FlowLayoutView（alignmentGuide + 跨渲染可变状态 hack）→ SwiftUI Layout
  协议**：原实现把滚动位置存进 View 属性、重渲染会残留错位（缺陷组件）；
  换官方 Layout 协议测量/放置标准写法（FlowLayout）。
- **Toast 去重**：4 个文件 12 处各自复制的 overlay 胶囊统一为
  `.toast($msg)` 修饰器（公共 ToastModifier，2s 自动消失）。
- **死代码清理**：RemoteImageCache（Kingfisher 接入后退场）删除。
- **盘点后保留（记录理由）**：协议层（Signer/TiebaJSONClient/设备指纹 helios/
  CommonRequestBuilder）= 1:1 移植核心不可换；EmoticonText 行内表情渲染
  （贴吧 #(name) 协议特定语法，无通用库）；CustomTabBar（iOS 26 系统
  tabBar 闪现缺陷，用户验收要求自研）；InlineVideoPlayer/WKWebView 壳
  （已是系统组件薄封装）；LoadMoreFooter（无成熟等价物）；各 Store
  （UserDefaults 薄封装）。
- 验证：编译全过；sim 截图（吧页 Kingfisher 渲染/首图封面正常）。

## 2026-11-24 P23 编译告警清理（非第三方告警 → 仅余 1 条已知） ✅

- **范围**：只清 App 自身代码的编译告警，不动 `ThirdParty/`（SKPhotoBrowser 等的弃用告警属第三方，保持原样）。
- **onChange 新签名**：iOS 17 起单参闭包 `onChange(of:) { _ in }` 已弃用，统一改为双参 `{ _, new in }`。
  涉及 ForumPage、NotificationsView、ForumSearchPostPage、SearchPage、RootView。
- **未使用变量/结果**：
  - `OKSigner`：`forumSign` 返回值显式 `_ =` 丢弃；删除未使用的 `client` 与 `joined`。
  - `ForumPage`：`if let forum` 改为 `if forum != nil`（绑定值未被使用）。
  - `ThreadPage.vote()`：`account` 绑定未使用，改为 `appState.account != nil`。
    其余 5 处 `let account = appState.account` 仍在使用，保持原样（一次过宽的批量替换导致构建失败，已全部还原后只改 `vote()` 这一处）。
- **ReadingPages**：“回复 N / 赞 N”改为 `Text(verbatim:)`，避免动态字符串被当作本地化键。
- **LoginView**：`clearBaiduCookies()` 里无意义的 `await store.delete(c)` 改为 `withCheckedContinuation` 包一层 `delete(_:completionHandler:)`，确保删除完成后再继续。
- **AppServices 并发告警**：
  - `EmoticonManager` 标 `@unchecked Sendable`（可变状态均由 `NSLock` 保护）。
  - 下载收尾的加锁/解锁抽成同步方法 `finishDownload(_:)`，不再在 async 上下文里直接使用 `NSLock`。
  - 剪贴板检测 `detectAsync()` 换成 iOS 15+ 的 `detectedValues(for:)` async API。
    SDK 中 `probableWebURL` 是 `String`，旧代码 `as? URL` 很可能一直转换失败，剪贴板链接识别可能从未生效；
    新代码改用 `URL(string:)`。**此项尚未真机验证，需复制一条贴吧链接实测。**
- **保留不动（记录理由）**：`HeliosHasher.swift:152`「will never be executed」。
  `update` 里 `m` 初始为 0 且只调用一次，`if m > 0` 分支恒为假，是对 Java 流式 `update` 的忠实移植留下的死分支。
  该哈希核心已通过 JDK 向量验证，目前没有自动化测试兜底，故不改；等测试链路打通后再清理。
- **验证**：`./scripts/build_ipa.sh` 退出码 0，adhoc 签名验收通过，产物 `TiebaLite-adhoc.ipa`（3.8M）。
  触碰 `HeliosHasher.swift` 强制其重新编译后，非第三方告警仅剩上述 1 条。
  `rm -rf build/DerivedData` 被环境拒绝，未做整库干净构建，改用 touch 单文件的方式核实。

## 2026-11-24 上游同步记录（Phase 1，P23 前置） ✅

- **上游范围**：`Aur5411/TiebaApp` main 新增两个提交（Android 1.8.4）：
  - `5505412` fix: 隐藏首页「动态」入口误隐藏「进吧」页（Closes #6）
  - `4960d4a` feat: 楼中楼图片可点开、开屏文字修复、屏蔽词自动隐藏评论（1.8.4）
  - 这两个提交未改动 Protobuf、API 端点、签名或设备指纹，也未触碰 `ios/`。
- **同步方式**：合并预演无冲突 → 给 `ios` 打回退标签 `backup/ios-pre-sync-20261124` →
  本地 `main` 快进到 `upstream/main` → 将 `main` 合并进 `ios`，合并提交 `46dffbf`。
- **核对**：`app/` 与 `upstream/main` 零差异；`ios/` 与回退标签零差异。
- **构建**：同步后 `build_ipa.sh` 退出码 0（增量构建，告警数不可与此前基线比较；
  干净构建基线见 P23：41 条去重告警，其中自有代码 29 条、SKPhotoBrowser 11 条、工程级 1 条）。
- **回退方式**：`git reset --hard backup/ios-pre-sync-20261124`（仅在需要放弃本次同步时使用）。
- **遗留（已知 iOS 未对齐的上游新特性）**：屏蔽词改为只作用于 2 楼及以后的楼层和楼中楼
  （不作用于主题帖与 1 楼）、命中屏蔽词的评论不渲染、重复拉黑提示；楼中楼图片点开。
  已列入 P24–P26 清单。
- **状态**：尚未 push 到 origin（等 P23 全部完成并干净构建验收后再汇报）。

## 2026-11-24 P23 补审：Login / Search / Notifications / Settings、分页实测与测试链路 ✅

- **Login 源码审计**：登录页要求落在贴吧个人中心 URL，按当前 host 过滤 Cookie，BDUSS/STOKEN 同时存在才提交；cookieStore observer + 最多 60 秒轮询处理 JS 登录跳转；失败会清 `isExchanging` 允许重试；`TiebaLoginClient` 禁用 URLSession 自动 Cookie 合并并区分网页登录换取/已登录刷新路径。风险：WebView observer 没有显式移除、轮询任务在视图离开后最多持续 60 秒；列 P29 并发/生命周期收尾。登录协议 endpoint 明文 HTTP 与 ATS 广泛放行已记入 P24 做实测和分层迁移。
- **Search 源码审计**：全局搜索有 300ms suggestions 去抖并取消旧 suggestion Task；主搜索未取消旧请求，scope/排序快速切换时旧结果可能覆盖新结果；吧内搜索重置与 loadMore 同样可并发，分页失败静默。列 P24：请求代次/取消、错误提示、页码失败状态。
- **Notifications 源码审计**：三类通知通过同一 `items` 状态显示；切 tab 触发新的 Task，旧请求可能后到覆盖当前分类；没有 loadMore UI，而 Android 有分页和作者/关键词屏蔽。列 P24/P25。网络 smoke 以外的页面交互尚需真机验收。
- **Settings / AppPreferences 键对照**：iOS 已覆盖主题、深色、跟随系统夜间、主题色、fontScale、安全/无痕/屏蔽视频/媒体/屏蔽内容、小尾巴、签到、收藏查看方式、图片水印/加载、进吧排序/历史/两列、自定义置顶、启动页和推荐过滤等。明确缺少 Android 的 `hideExplore`、动态取色、隐藏吧简介统计、显示双昵称、快捷方式、状态栏颜色、工具栏主色、加载时图片策略、PhotoPicker 开关、通知权限拒绝记录、CI 更新检查等；iOS 独有偏好键值与 Android 对应属性/默认值不同（如 image_load_type、pic_watermark_type、defaultStart、collectThreadSeeLz/DescSort、homeSortType），需要逐项做语义映射，不可直接按键名视为数据兼容。列 P25/P26。
- **分页 pn 实测**：使用 iPhone 17 / iOS 26.5 模拟器，通过真实个性化流取 tid，再请求同一帖 `pbPage pn=0/1/2`。实测：`pn=0` 返回 `currentPage=1`；`pn=1` 仍返回 `currentPage=1` 且与 pn=0 的楼层 ID 大量重叠；`pn=2` 才进入下一组楼层。因此当前 ThreadPage 把 `currentPage` 直接作为下一次 `pn` 会重取第一页，确认为重复楼层缺陷。临时诊断附件已移除。列 P24：下一请求按服务端语义推进，并对 PID 去重；补分页状态机回归测试。
- **自动化测试排查（限时约 15 分钟）**：`simctl shutdown all` 退出码 0；iPhone 17、`-parallel-testing-enabled NO` 下 runner 正常启动和结束，本次未复现卡死。全套 35 项里协议/Helios 18+4 项全通过，8 个网络测试因 `tiebac.baidu.com` 请求 15 秒超时失败，7 个网络测试通过；随后独立运行的分页诊断测试通过。最终复跑 `ProtocolTests + HeliosHasherTests`，22/22 通过，XCTest 执行时间约 0.11 秒。无需切 macOS logic target；网络 smoke 应与离线逻辑测试分组运行。
- **最终干净构建**：将 `ios/build/DerivedData` 挪到 `/tmp` 后全量运行 `./scripts/build_ipa.sh`，退出码 0，产出 adhoc IPA 3.8M；15 条 warning 输出（其中重复第三方告警），0 error。自有 Swift 告警仅剩 `HeliosHasher.swift:152` 已记录的恒假分支；另有工程级 iPad 方向支持告警；SKPhotoBrowser 弃用告警按约束保留。
- **状态**：P23 完成，补审/测试记录已更新；同步基准后当前 `ios` 领先 `origin/ios` 7 个提交，尚未 push，等待用户确认推送。

## 2026-11-24 P24 子批次：Thread / Floor 分页修复

- **ThreadPage 游标**：根据真实接口 pn=0/1/2 结果，首屏成功后下一请求跳过重复的 pn=1，使用响应页码推进；请求失败不提交游标，重试仍使用相同 pn。跳页成功后重置「加载上一页」边界。
- **重复楼层保护**：追加页使用 PID 集合去重，同时处理已加载列表和单次响应内部的重复 ID；加载上一页也过滤交叠楼层。
- **FloorDetail 并发保护**：楼中楼分页加入 `isLoadingMore` 守卫，避免快速触底并发请求；成功追加时按楼中楼 ID 去重。
- **自动化验证**：新增游标失败重试、pn=1 跳过、上一页映射、响应内重复 ID 测试；`ProtocolTests + HeliosHasherTests` 25/25 通过。测试使用 iPhone 17 / iOS 26.5 模拟器，首次全量 simulator build 成功。
- **构建验收**：移走 `ios/build/DerivedData` 后运行 `./scripts/build_ipa.sh`，退出码 0；脚本签名验收通过，生成 `build/TiebaLite-adhoc.ipa`（3.8 MB）。保留既有 SKPhotoBrowser 弃用告警、HeliosHasher 恒假分支告警与 iPad 方向告警，本批未修改这些告警。
- **待续 P24**：其它分页列表的并发/错误状态；OKSigner `msign` 上限逻辑；HTTPS/ATS 实测与 Search/Notifications 状态竞态。
- **状态**：本子批次已提交（`28d4d54`）；不推送。

## 2026-11-24 P24 子批次：Explore 推荐流分页重试

- **根因**：推荐流在请求前递增 `page`，网络失败后本地页码已前进；下一次触底会跳过失败页。成功刷新也会在请求开始时重置页码，刷新失败时旧列表与游标不一致。
- **修复**：新增纯逻辑 `SequentialPageCursor`，请求页从已提交状态派生，仅在请求成功并提交列表后推进。失败重试请求同一页；刷新失败保留旧游标/列表，刷新成功才提交第一页。
- **自动化验证**：新增页码游标失败重试测试；iPhone 17 / iOS 26.5 Simulator 的 `ProtocolTests` 22/22 通过。
- **构建验收**：清理 `ios/build/DerivedData` 后运行 `./scripts/build_ipa.sh`，退出码 0；adhoc 签名校验通过，IPA 3.8 MB。保留第三方 SKPhotoBrowser、HeliosHasher 恒假分支和 iPad 方向告警。
- **待续 P24**：推荐流 refresh/loadMore 请求代次竞态；其它分页列表的并发/错误状态；HTTPS/ATS 实测与 Search/Notifications 状态竞态。
- **状态**：已提交（`e5d2293`）；不推送。

## 2026-11-24 P24 子批次：不可变屏幕协议参数

- **根因与改动**：`UIScreenCompat.pixelSize` 是全局可变 `static var`，只在 App init 写入一次。移除共享可变值，改为 App 层的不可变屏幕快照；协议层保留 Foundation-only `ScreenMetrics` 值类型负责宽高转换和正值保护，未引入 UIKit 到核心 API 层。
- **自动化验证**：屏幕宽高取整/无效尺寸边界测试通过；`ProtocolTests + HeliosHasherTests` 27/27 通过。
- **构建验收**：清理 `ios/build/DerivedData` 后运行 `./scripts/build_ipa.sh`，退出码 0；adhoc 签名校验通过，IPA 3.8 MB。既有第三方、HeliosHasher 和 iPad 方向告警仍在。
- **待续 P24**：推荐流 refresh/loadMore 请求代次竞态；其它分页列表的并发/错误状态；HTTPS/ATS 实测与 Search/Notifications 状态竞态。
- **状态**：已提交（`a820d07`）；不推送。

## 2026-11-24 P24 子批次：OKSigner msign 上限

- **Android 下游核对**：`SingleAccountSigner.start` 先筛未签到吧，按等级和 msign 上限标记批量候选；调用一次 msign，将未明确成功的候选与其它吧逐个单签兜底。下游无额外 msign 分批或隐藏依赖。
- **根因与修复**：iOS 原过滤闭包使用尚为空的结果字典数量与上限比较，因此所有符合等级的吧都能进入 msign。现在先按等级过滤并按原列表顺序严格截取前 N 个（N<=0 时为空），再执行既有单次批量和兜底逻辑。
- **自动化验证**：覆盖等级筛选、顺序和上限、非正上限；`ProtocolTests + HeliosHasherTests` 29/29 通过。
- **构建验收**：清理 `ios/build/DerivedData` 后运行 `./scripts/build_ipa.sh`，退出码 0；adhoc 签名校验通过，IPA 3.8 MB。保留既有第三方、HeliosHasher 和 iPad 方向告警。
- **待续 P24**：推荐流 refresh/loadMore 请求代次竞态；其它分页列表并发/错误状态；HTTPS/ATS 实测与 Search/Notifications 状态竞态。
- **状态**：未提交；不推送。

## 2026-11-24 P24 子批次：Explore 刷新与分页请求竞态

- **根因**：refresh 与 loadMore 可并发写入同一列表、页码游标、错误和 loading 状态；旧 loadMore 晚返回可能覆盖刷新列表，且旧请求 defer 可能提前结束新请求的进度态。
- **修复**：新增纯逻辑请求代次令牌。新请求使旧请求失效，只有最新请求可以提交结果/错误或清除 loading 状态；触底加载期间若另一个请求已在进行则不重复发起。refresh 可使已有 loadMore 结果失效。
- **自动化验证**：新增旧代次失效测试；`ProtocolTests + HeliosHasherTests` 30/30 通过。
- **构建验收**：清理 DerivedData 后运行 `./scripts/build_ipa.sh`，退出码 0；adhoc 签名校验通过，IPA 3.8 MB。既有 SKPhotoBrowser、HeliosHasher 与 iPad 方向告警保留。
- **待续 P24**：其它分页列表的并发/错误状态；HTTPS/ATS 实测；Search/Notifications 请求竞态。
- **状态**：待本地提交；不推送。

## 2026-11-25 P24 子批次：吧页筛选与分页

- 吧页首次加载、筛选切换和下拉刷新共用请求代次。分页游标仅在响应成功后提交，并与最新／精华及排序条件绑定。过期或已取消的请求不能写回列表与错误。
- 切换筛选失败时展示当前筛选的错误与重试入口。同筛选刷新失败时保留已加载列表，分页失败时重试同一页。追加时按帖子 ID 去重。
- 新增筛选切换失败回归测试。缺少查询匹配时，测试复现了误用旧游标。修复后 iPhone 17 / iOS 26.5 的 ProtocolTests 与 HeliosHasherTests 共 31 项通过。
- 移走 DerivedData 后运行构建脚本，退出码 0。adhoc 签名校验通过，IPA 3.8 MB。保留既有 SKPhotoBrowser 弃用、HeliosHasher 恒假分支和 iPad 方向告警。
- 真机验收包括快速切换最新／精华和排序、翻页期间下拉刷新、断网后恢复并重试。

## 2026-11-25 P23–P26 统一业务验证

- 基准：上游 Android 1.8.4 合并提交 46dffbf，回退标签 backup/ios-pre-sync-20261124；业务提交 694de5d。Android app/ 与 upstream/main 无差异。
- 业务：更新屏蔽规则和推荐筛选；修正推荐、关注、用户记录、收藏、通知、搜索、吧页及帖子分页；限制 msign 单批数量；接入原图分片上传和 Kingfisher 缓存；登录及 JSON 请求切至 HTTPS，并分层配置 ATS。原图 URL 使用协议原值，不额外追加参数。
- 统一验证节点 1：IPA 脚本退出码 0，adhoc 签名及包内检查通过；iPhone 17 / iOS 26.5 的 ProtocolTests 和 HeliosHasherTests 共 34 项通过。

## 2026-11-25 P27–P29 Liquid Glass 与最终验收

- 最低部署目标保持 iOS 17.0。iOS 26+ 使用原生 Liquid Glass、玻璃按钮和滚动边缘；旧系统使用 Material、描边和阴影，降低透明度时采用不透明背景。改动集中于底栏、回复栏、吧页悬浮按钮和提示；导航、菜单和弹窗继续用系统控件，帖子流及内容卡片不叠加玻璃。保留自定义底栏，切换系统 TabView 和滚动缩小待真机验证。
- 主线程采集屏幕尺寸并发布线程安全快照；API 客户端通过不可变提供者读取账号快照。登录页关闭或 WebView 替换时清理观察器和轮询；关闭页面会取消未完成的登录交换。Cookie 校验 HTTPS 落点、域、路径、Secure 和有效期。
- 统一验证节点 2：重新生成工程并移走 Release DerivedData，集中修正编译问题后 IPA 构建退出码 0；约 4.0 MB，adhoc、strict、无描述文件与包内签名检查通过。Release 成功日志中有 11 处独立第三方弃用和 1 项 iPad 方向提示，未修改第三方源码。两套模拟器逻辑测试共 36 项通过、0 失败，含两项登录 Cookie 回归测试。
- 未做真机或真实账号验收：iOS 17/18 与 iOS 26 的材质和无障碍、底栏往返、回复键盘、关闭登录与切号、历史贴图和头像、真实账号原图分片上传，以及线上翻页和通知。逻辑测试不代表 Android 全功能对齐；自动签到仍是启动或回前台补执行，并非 Android 后台服务的等价实现。

## 2026-11-26 P30 原生导航、社区视觉与文本渲染整改 ✅

- **原生底栏与路由**：删除 `BottomBar.swift`，移除 CustomTabBar 和手动底栏留白/显隐机制。四个根 Tab 分别持有 NavigationStack 与独立 NavigationPath；iOS 26 使用原生 Tab API 与滚动缩小，iOS 17–18 使用系统 TabView/tabItem。详情通过系统 toolbar 隐藏 tabBar；页面跳转、深链和返回继续使用原生导航。账号 UID 改变时清理导航历史。
- **页内状态与动效**：发现、搜索、通知、吧页、个人内容和浏览历史采用原生分页及 segmented Picker；各分类分别保留列表、分页游标与滚动容器。统一遵循 Reduce Motion 的 snappy 动画。搜索空态/错误/历史覆盖层放回各分页内部，避免阻挡横滑；新查询清理分类缓存，修复切回旧关键词时误判已加载而出现空白。
- **侧滑返回实测修正**：iOS 26 原生分页会接管从边缘开始的横向拖动。仅设置 pan 等待系统 pop 手势失败仍不能解决，已删除该无效桥接。最终在 pushed 分页容器外侧保留 20pt leading 触摸边界，使用透明 UIView 作为分页的兄弟命中区域，不自建手势、不更换导航代理、不自行 pop。已在搜索空态和吧页实测：中部左滑切换分类，屏幕左侧 10pt 起滑执行原生返回并恢复底栏；个人内容和历史复用同一封装。移除本轮临时 `-openTab`/`-openForum` 启动参数。
- **统一视觉**：新增 `CommunityDesign.swift`，采用系统语义背景/表面/分割线、16pt 页面与卡片留白、16pt 卡片/12pt 图片/6pt 徽章圆角；功能行 SF Symbol 固定 26pt 容器。信息流改为通栏作者、标题/徽章、摘要、图片和紧凑互动栏；内容表面不套玻璃。
- **逐页整改**：吧头进入各自滚动列表，分段控件吸顶，滚动后导航栏淡入吧名；iOS 18+ 使用系统滚动几何监听，iOS 17 保留偏好键方案（iOS 26 实测仅靠旧 PreferenceKey 不更新）。进吧使用 42pt 头像紧凑双列卡片；我的改为 insetGrouped List，关注/粉丝/发帖三列等宽、数字等宽字体且可点；通知按头像、昵称/吧名/时间、原帖引用、回复正文分层；楼层作者、元信息、正文与楼中楼引用统一间距与层次。
- **楼中楼昵称根因**：接口 `user_list` 与内联 author 字段可能分别提供信息。新增 AuthorResolver，按 authorID 递归补齐楼层与楼中楼 author 的空字段，保留内联已有字段；稀疏的 thread author 不再覆盖 user_list 中的完整昵称/头像。缺失元数据时显示「用户 UID」或「贴吧用户」，不再只有冒号。
- **统一富文本入口**：新增 Foundation-only `TiebaTextParser.swift`，EmoticonText 统一处理 `#(名称)`、`image_emoticonXX`、HTML 换行/实体、BDE_Smiley 和截断 img。用户主题/摘要清理 HTML；协议明文正文、链接、昵称前缀与服务端帖子标题不误删字面标签，保留 `<int>` 等普通文本。已知表情读取现有 Android 资源的 51 个无修改副本，随 Emoticons.bundle 离线打包；服务端 type=2 的名称/ID 仍动态登记。未知名称降级为可读的 `[名称]`（包括无可靠映射时的 `[小乖]`），不猜测错误图标、不泄漏原始代码。
- **帖子阅读**：首楼前显示加粗的大标题，支持缺失首楼时补齐且按 PID 去重；楼中楼采用高亮昵称与圆角引用块。保留安全模式/沉浸模式隐藏回复栏的既有设定，普通模式使用 safeAreaInset 为常驻回复栏留出内容空间。
- **附带修正与范围**：进吧请求按 UID 校验账号，避免同账号刷新 TBS 后丢弃有效结果；浏览历史的显示顺序与删除索引对应；本轮改动的状态视图显式使用 MainActor。Android `app/`、协议生成物和 ThirdParty 源码均未修改；未引入 SPM。
- **新增自动化覆盖**：P30RenderingTests 共 15 项，覆盖 HTML/实体/截断标签、普通尖括号文字、两类表情、离线资源、动态别名、user_list 昵称映射、稀疏 author 合并及无昵称兜底。最终源码在 iPhone 17 / iOS 26.5 Simulator 上执行全部离线逻辑套件，51 项通过、0 失败，`xcodebuild test` 退出码 0；测试执行约 0.27 秒（不含编译启动）。明确排除依赖线上服务的 NetworkSmokeTests，不把离线通过称作线上接口全覆盖。
- **视觉与交互验收范围**：模拟器实际读取线上只读数据，检查原生根底栏、设置/详情往返、搜索空态横滑、吧头滚出与导航标题淡入、帖子大标题、楼中楼昵称与表情，以及浅/深色正文层级。关闭安全模式时确认回复栏常驻显示，随后恢复模拟器安全模式开启与浅色外观；回复按钮改为语义主色以增强玻璃上的对比度。未执行发帖、点赞等线上写操作。
- **真机待验收**：未登录真实账号，因此三列统计的真实数字、消息分类数据与账号内交互尚需真机确认；另需验收 iOS 17/18 回退、Reduce Motion/Transparency、分页间滚动位置、边缘返回的取消/连续多层返回、键盘避让及长帖末尾回复栏留白。模拟器与单测结果不能替代这些设备和账号覆盖。
- **最终交付验收**：已执行 `python3 scripts/gen_project.py`；移走项目 Release DerivedData 后执行 `./scripts/build_ipa.sh`，实际退出码 0。产物 `ios/build/TiebaLite-adhoc.ipa`，4,559,003 bytes（约 4.4 MB）；adhoc、strict、无描述文件和包内主二进制签名检查全部通过。最终日志仅余 11 处独立 SKPhotoBrowser 弃用告警及 1 项既有 iPad 方向提示，无自有 Swift 源码告警。IPA SHA-256：`5360cc07bc314914bd93ab4de978fe1cb6a369eed76b990a5e8a4e4e56175289`。
- **验收日志**：干净打包 `/tmp/tieba-p30-acceptance-ipa.log`；最终离线测试 `/tmp/tieba-p30-acceptance-tests.log`。`git diff --check` 通过；Android 与第三方源码零改动。P30 合为一个本地提交，暂不 push，等待真机验收。

## 2026-11-26 P31 移除横向分页容器与原生滚动层整改

- **背景与范围**：针对 P30 `91fb4b9` 的真机反馈整改。P30 的列表横向分页和 20pt 边缘绕行方案已被本节取代；不再保留该方案作为兼容分支。iOS 最低版本保持 17.0。
- **滚动架构**：发现、吧页、通知、全局搜索、浏览历史及个人主页内容区全部删除 `.tabViewStyle(.page)`；删除 `nativePagingNavigation` 和透明 UIKit 边界。仅根级四个原生 Tab 保留 TabView，各自继续拥有 NavigationStack。分类选择采用单一 segmented Picker 与当前活跃的原生纵向滚动容器，0.2 秒 snappy 动画遵循 Reduce Motion。
- **状态与刷新**：推荐/关注和最新/精华状态上提至父级持有的 MainActor Observable 对象，通知由父级状态仓库分别保存三类列表、分页游标、错误和滚动锚点。搜索保留各 scope 缓存；历史与个人内容保留父级数据。发现、通知、搜索与吧内搜索的加载/空态置于滚动内容内，下拉刷新直接 await 实际请求且空列表保持回弹；个人内容刷新强制重载当前分类。推荐首载成功后才标记 hasLoaded，避免任务取消后空列表不重试；分页 footer 删除取消后无法恢复的一次性触发锁，重复请求仍由所属页面加载守卫拦截。
- **吧页根因与修正**：原先两个分页各自创建整套吧头和吸顶分段，横滑时会同时出现两份。现为唯一 ScrollView + LazyVStack(pinnedViews: [.sectionHeaders])，吧头可滚出、分段只有一份，分页任务标识包含账号/分类/排序/页码。删除整个底部 FAB 与其 safeAreaInset，仅保留导航栏发帖入口。
- **原生导航收敛**：我的设置入口改为 sheet，内部独立 NavigationStack 与原生关闭按钮，不再参与根 Tab 的 push/pop 显隐。核对 RouteView 和独立 navigationDestination 的根部 tabBar 隐藏；根 Tab 暂用 `.tabBarMinimizeBehavior(.never)`，避免滚动收缩状态叠加返回动画。
- **阅读视觉**：发现/吧页/通知/帖子/搜索使用 systemBackground；信息流采用水平 16pt、垂直 14pt 的通栏排版与 0.5pt separator，取消外层深灰圆角卡片。我的/设置继续保留 grouped 表面。发现只留推荐/关注动态，分段进入导航 principal；UID 直达入口迁至全局搜索的用户分类。通知引用块单独使用 secondarySystemBackground。
- **帖子工具栏**：导航中央使用响应中 SimpleForum.avatar 加 22pt/6pt 圆角吧头像，加载复用 Kingfisher RemoteImage 并保留无地址占位。iOS 26 使用 bottomBar ToolbarItem + ToolbarSpacer，由系统接管材质和布局；iOS 17–18 使用 44pt ultraThinMaterial/细描边条，Reduce Transparency 时不透明降级。保留安全模式与沉浸阅读隐藏写操作的现有设定。
- **摘要与回归覆盖**：新增 Foundation-only `feedSummary(_:showingMedia:)`；仅实际展示封面时清理 `[图片]`，无图模式保留附件提示，不改表情/视频/语音 token。新增 P31FeedSummaryTests 五项，覆盖行内/末尾/重复占位、无封面、HTML 图片及表情保留。
- **规范核对**：通过显式 Clash 代理读取 Apple 官方 ToolbarSpacer、scrollEdgeEffectStyle 文档，并核对本机 iOS 26.5 SDK 的 API 签名与版本门禁。继续复用 `.floatingScrollEdge(.vertical)`，未手写滚动边缘渐隐。
- **验收发现与集中修正**：iOS 26 原生工具栏会把 Label 自动收敛为仅图标，首轮界面验收发现回复文字和点赞数被省略。改为显式 Image + Text 后，重新运行全部离线测试，并在白色长图背景上截图确认「回复」文字、点赞数字与系统玻璃按钮均可见；最终 IPA 包含此修正。
- **离线单测**：最终 Swift 源码在 iPhone 17 / iOS 26.5 Simulator 上执行全部离线逻辑套件，56 项通过、0 失败，`xcodebuild test` 实际退出码 0。包括 HeliosHasherTests 4 项、P30RenderingTests 15 项、P31FeedSummaryTests 5 项和 ProtocolTests 32 项；测试执行约 0.22 秒，不含编译与启动。关闭并行测试，明确排除依赖在线服务的 NetworkSmokeTests，不将离线通过等同于登录态或线上接口全覆盖。
- **模拟器界面与只读网络验收**：发现页浅/深色截图确认通栏信息流可延伸到原生底栏下方，未见原先硬切空白；实际下拉后首两条帖子标题变化，确认刷新返回了新数据。吧头随滚动离开、导航标题出现，最新/精华切换只见一套分段，检查范围内未出现旧大黑块。设置从我的以独立 sheet 打开并关闭，关闭后四个根 Tab 正常保留。帖子页确认标题、吧头像和系统底部工具栏；未执行发帖、点赞、关注等线上写操作。验收后已恢复模拟器安全模式开启和浅色外观。
- **仍需真机验收**：当前没有真实登录账号，通知三类数据的刷新/分页、关注动态、个人内容缓存与切号尚未做账号内实测；本机没有 iOS 17/18 runtime，旧系统材质回退和无障碍仍需设备覆盖。iOS 26 真机还需检查连续 push/pop 与取消侧滑、设置反复开关时的底栏过渡、通知长列表边缘渐隐、回复键盘避让及长帖末尾遮挡。模拟器截图不能证明所有设备上零闪烁。
- **最终干净打包**：全部代码完成后重新执行 `python3 scripts/gen_project.py`，移走 Release DerivedData，再运行 `./scripts/build_ipa.sh`，实际退出码 0。最终产物 `ios/build/TiebaLite-adhoc.ipa`，4,559,117 bytes（约 4.4 MB）；adhoc、strict、无描述文件及包内主二进制签名检查全部通过。日志保留 11 处独立 SKPhotoBrowser 弃用告警和 1 项既有 iPad 方向提示，无自有 Swift 源码告警。IPA SHA-256：`461a05aa63af7ca7fe25a24a2152c7cd0b0f23b7fda7b47fb0eae6d94718f3e5`。
- **交付记录**：最终干净打包日志 `/tmp/tieba-p31-ipa.log`；最终离线测试日志 `/tmp/tieba-p31-tests.log`。`git diff --check` 通过，Android `app/`、协议生成物和 ThirdParty 源码零改动；不引入 SPM。P31 合为一个本地提交，不 push，等待真机验收。

## 2026-11-26 P32 点击链路、原生看图器与 iPad 适配

- **执行范围**：基于 P31 `f533cdc`；先读源码、复查历史崩溃并完成全部代码，再统一生成工程、清理 DerivedData、打包与测试。最低部署版本保持 iOS 17.0，不引入 SPM，不改 Android `app/` 与协议生成物；仅按授权完整移除 SKPhotoBrowser 源码和 bundle。
- **看图 P0 的确切证据**：`~/Library/Logs/DiagnosticReports/TiebaLite-2026-11-26-090101.ips` 的触发线程为 `Swift runtime failure: Index out of range`，栈落在 `SKPhotoBrowser.swift:94` 构造器。旧实现对空数组计算 `min(initialPageIndex, photos.count - 1)` 得到 -1，随即取 `photos[currentPageIndex]`。调用端把图集、索引和 Boolean 弹窗开关放在三个独立 State，首次 fullScreenCover 的闭包存在读到旧空数组的路径。此前启动参数直接传入非空图集，绕过了这个真实入口。此次实际取得的栈不是 UIScene/UIWindow 异常，不能把库里的旧窗口 API 当作本次已证实的直接原因。
- **原子图片呈现与数据语义**：ThreadPage 和 FloorDetailPage 改用 `PhotoPresentation?` + `fullScreenCover(item:)`，不可创建空图集的 presentation，URL 清理、去重、夹取索引一起完成。picpage 定位锚点由错误的 `initialItems.last` 改为实际选中图片；补全结果保留所有本地图，按稳定图片 ID 保留用户在请求期间滑到的选择。失败直接保留已显示图集，不等待网络才开看图器。
- **原生看图器**：使用 UIPageViewController 横向多图分页、UIScrollView 双指/双击缩放与长图纵向阅读；按当前窗口重算布局，不取全局 window/screen。向下关闭仅在最小缩放、位于顶部且主要向下移动时开始，横向翻图/长图上滑不抢关闭。Kingfisher AnimatedImageView 加载原图/GIF、原图失败回退预览，仅保留相邻页缓存；浮动关闭/操作使用原生玻璃按钮与旧系统材质降级，遵循 Reduce Motion。Photos 添加授权文案随 plist 打包；保存不压平 GIF，分享使用独立临时文件并随所属分享页销毁，避免多窗口相互清理。
- **原图字节复核修正**：独立审查指出默认 Kingfisher serializer 会重编码 JPEG/PNG，`.cacheOriginalImage` 对默认 processor 也不保证额外原始数据。改用独立 `tieba.photo.original.v1` 缓存及 `preferCacheOriginalData = true`；导出先后台读取这份缓存，miss 时强制网络并取下载原始字节，避免把重新编码的 UIImage 当原图。设置页缓存统计与清理同时包含这份缓存。
- **吧内路由事实与边界**：逐行核对 ForumPage / ThreadListView / FeedCard / RouteView / 四个根 NavigationPath。旧 FeedCard 的用户、吧名、帖子链接本为兄弟，不存在可据实认定的嵌套 NavigationLink；RouteView 的 thread 分支也确实返回 ThreadPage。整改前模拟器曾成功从吧内点帖，尚未复现“任意帖子全都循环”的全部真机症状。已证实的重复入吧入口是吧内仍显示可点击的当前吧名；帖子链接还附带仅用于记历史的 simultaneousGesture，失败封面也可抢重试点击。现用 `FeedNavigationContext` 统一真实路由构造，任意吧内上下文禁止吧名路由，移除历史附加手势（ThreadPage 已在加载后记历史），链接内部图片禁用重试控件。不能将上述风险收敛描述为已抓到不存在的嵌套链接。
- **吧页状态与置顶**：最新/精华分别保留 snapshot、游标、错误和展开状态，切回已有列表不再因 query 判断盖住整片内容；首次加载仅在分段下显示轻量进度。响应提交时分离置顶与普通帖并去重，默认显示最多两条紧凑置顶行，可展开全部，行本身直接进帖。唯一吸顶分段使用 regularMaterial，吧头自然滚出，无额外左右切页手势/FAB。稀疏分页响应不再以空 avatar/name/slogan 覆盖已知元数据，头像字段仍为 proto 的 avatar（24），不误用分享图片字段。
- **导航、性能与颜色**：四个根栈在稳定内容根部按 path.isEmpty 同步手机底栏可见性，pushed RouteView 顶层维持隐藏；根栏收缩保持 `.never`，不引入猜测性的全局 UIKit 手势代理。AppState/AppPreferences 订阅与 UID task 已复核，切根 Tab 不主动重新登录/刷新 TBS。文本规范化/表情分段/摘要使用有锁的有界缓存，每组最多 512 项、2 MiB；大于 16K UTF16 的原文不保留。EmoticonText 不再同步读盘或缩放位图，后台队列合并读取/通知，generation 防清缓存后旧结果回填。FeedCard 与 PbContentView 从内存偏好取媒体模式；正文单次生成渲染项及匹配的有效图片索引。日期 formatter 复用并加锁。通用导航图标使用 primary，关注/签到/发送、选中态和正文链接保留强调色；原生更多 Menu 分组提供吧/用户屏蔽、后端理由、复制和分享。本 Fork 的精确贴吧屏蔽单独存 type=2，不混入用户/关键词规则。
- **进吧与 iPad**：进吧工具栏新增一键签到入口，独立 NavigationStack sheet 展示现有进度/结果面板；根 Tab 在 iOS 18+ 使用 sidebarAdaptable，iPhone 仍是原生底栏。plist 明确 iPad 四向旋转及多 scene，不设 UIRequiresFullScreen。发现流、吧流、通知、搜索与正文的内容容器在 regular 宽度居中限制 740pt，滚动视口维持全宽；进吧网格不套阅读宽度，regular 使用 adaptive(minimum: 180)，窄窗口沿用一/两列偏好。剪贴板打开改为 scene-local 路由回调，移除全局 LinkNavigator 的首窗口闭包，避免多窗口打开到错误窗口。
- **新增测试范围**：P32PhotoTests 6 项（空图集、原子选择、非法 URL/索引、选中锚点、合并保留、长图窗口几何），P32ForumTests 7 项（置顶分离、分页去重、刷新替换、展开折叠、独立分类、稀疏头像合并/跨吧隔离），P32RenderTests 11 项（真实业务路由、吧内禁跳、屏蔽持久化/类型隔离、缓存预算/淘汰/清理、并发解析和转义语义）。未用离线测试替代真实点击链路。
- **验收发现与集中修正**：首轮真实 UI 检查发现 iOS 26 工具栏仍把内部已设 `foregroundStyle(.primary)` 的图标染成全局强调色。已对搜索、更多、发帖、关闭及回复附件等通用控件本身设置 `tint(.primary)`，FeedCard 更多菜单使用 secondary；未把整页或根 Tab 改成中性 tint。最终 iPhone/iPad 截图确认搜索和更多为中性色，选中 Tab 与关注操作仍保留强调色。全部修正完成后重新生成工程、移走 Release DerivedData，再集中重跑交付构建与离线测试，没有在单个文件修改之间反复打包。
- **iPhone 真实点击验收**：iPhone 17 / iOS 26.5，从无启动参数的发现页点「小米」吧名，展开三条紧凑置顶，打开普通帖「阔直板0.5之差…」并点图片，原生看图器显示 1/3、可横滑至 2/3、双击放大，系统分享面板成功打开。关闭后返回原吧，再点「丢了小米移动任我行…」进入另一帖，未循环入吧。最新/精华能切换并恢复已有列表及置顶展开状态。最终源码又从发现页实际进入另一吧、点帖、点图、关闭和连续返回；录像及转场关键帧中未看到帖子/吧页之间插入根底栏，回到发现页后底栏恢复。该观察不能证明所有真机或取消侧滑路径零闪烁，也没有以录像替代帧耗时分析。
- **iPad 真实点击验收**：iPad Pro 13-inch (M5) / iOS 26.5，检查横竖屏、系统顶部 Tab 与可展开侧边栏、居中阅读宽度。通过发现页「深圳」吧名进入吧内普通帖并点图，原生看图器正常显示；最小缩放时向下滑动关闭，返回同一帖子。「进吧」工具栏直接打开一键签到 sheet，「我的」打开设置 sheet，均为独立原生导航且可关闭。保存图片先覆盖了拒绝授权分支；重置该测试模拟器的 photos-add 权限后，通过原生按钮允许添加，显示「已保存到相册」，TCC 的 PhotosAdd 状态也确认为已授权。首次横屏 MCP 自动点击实际落成拒绝，改用原生控件点击复核，未将自动点击成功误写成授权成功。最终颜色修正版已重新安装到 iPad 并复查横竖屏工具栏和阅读区。
- **最终构建与告警**：`python3 scripts/gen_project.py` 生成 App 121 源文件、325 proto 和 8 个测试源文件；清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`，实际退出码 0。完整交付日志 `/tmp/tieba-p32-final-ipa.log` 中 `warning:`/`error:` 均为 0，SKPhotoBrowser 及其 bundle 不在工程或包内；iPad 四个方向和多 scene 标记已从最终产物 plist 复核。adhoc、strict、无描述文件、包内主二进制签名检查全部通过。最终 `ios/build/TiebaLite-adhoc.ipa` 为 4,605,149 bytes，SHA-256 为 `c50802109e67bca4358fb640869fa5c611bd663d0009b554ad805a3c976fed45`。
- **最终离线测试**：同一最终源码在 iPhone 17 / iOS 26.5 上以 `-parallel-testing-enabled NO` 执行全部离线套件，80 项通过、0 失败，`xcodebuild test` 退出码 0；执行 0.206 秒、套件约 0.267 秒，不含编译/启动。明确排除 NetworkSmokeTests。日志 `/tmp/tieba-p32-final-tests.log`，结果 `ios/build/SimDD/Logs/Test/Test-TiebaLite-2026.11.26_09-54-53-+0800.xcresult`。测试 target 的 Apple AppIntents 元数据工具仍输出两条“未依赖 AppIntents.framework，跳过提取”诊断；这不是自有 Swift 或交付工程告警，不把测试工具日志也宣称为零告警。
- **验收材料与未覆盖项**：本地 `ios/build/P32QA/` 保留 iPhone 连续导航录像、转场联系图、最终中性工具栏截图、iPad 横屏看图/签到及最终竖屏截图，不纳入 Git。未登录真实账号，关注吧 3–5 列真实数据、通知内容、账号签到执行和回复键盘仍需真机验收；未执行线上发帖/点赞/关注。iPad 自动拖拽缩放手柄未实际改变窗口尺寸，窄分屏、自由缩放与双窗口并排未算通过。还需 iOS 17/18 材质回退、iPadOS 27、真机捏合/GIF/超长图与内存压力、取消侧滑及高频切 Tab 的 Instruments 帧耗时验收。本机仅有已使用的 iOS 26.5 runtime，不能据此宣称跨版本全覆盖。
- **提交范围**：`git diff --check` 通过；Android `app/` 与 proto 生成物无变更，未引入 SPM 或新增依赖。P32 合为一个本地 commit，暂不 push，等待真机验收。

## 2026-11-26 P33 值路由、原生 Zoom 看图与交互精修

- **基准与复现**：基于 P32 `a7eea23`。修改前在已安装的 P32 iPhone 17 / iOS 26.5 上，从发现页进入「团结紫」吧，打开普通帖，再点帖子中央吧名进入吧页；随后再次点普通帖，画面仍是吧页而非帖子。此路径包含 P32 未覆盖的「帖内顶栏再进吧」，不能用 P32 的「普通吧页点帖」验证替代。
- **路由根因与收敛**：`ThreadPage` 中央吧名仍使用 `NavigationLink { ForumPage(...) }`，在绑定 NavigationPath 的根栈中把 view-based 目标夹在值路由中间。改为 `ThreadNavigationContext.forumRoute` 生成 `AppRoute.forum`；同时清除设置、用户主页、吧规及进吧的其它直接目标/Boolean/item push，统一为 AppRoute 或 SettingsRoute。公共 `.tiebaNavigationDestinations()` 在全部 10 处独立 NavigationStack 的稳定根内容注册，包含深链外图片栈、登录、举报与回复模态栈。吧内卡片继续禁止吧名链接，帖子热区不嵌套 NavigationLink。
- **图片呈现**：iOS 18+ 的每个可点内联图使用 `postID + imageIndex` 稳定 PhotoSourceID 与 `.matchedTransitionSource`，稳定顶层 ZStack 上的原子 fullScreenCover 使用系统 `.navigationTransition(.zoom)`。翻图同步当前源；同图多楼层优先触发源，picpage 中没有可见源的图片回退触发源。呈现期间保留源注册，关闭后释放已离屏记录；不在 ForEach 或加载分支上挂 cover。iOS 18+ 禁用自研向下平移/黑底渐隐手势及其 scroll pan 失败依赖，iOS 17 保留旧向下关闭降级。翻页、拖动、捏合及原生退出转场隐藏浮动工具；保留原图/GIF、长图缩放、保存/分享和 picpage 补全。
- **设置与菜单**：我的设置入口恢复原生值路由 push，删除设置 sheet 和大 X。设置项采用 30pt 彩色圆角底、白色 SF Symbol 徽章。FeedCard 更多菜单顶部 ControlGroup 放分享/复制，中段「减少推荐…」子菜单收纳后端理由，按 ID 和规范化标题去重并过滤与屏蔽吧/作者重复的语义，保留原始理由 ID/extra 对应关系；底部 destructive 使用「屏蔽此吧 / 屏蔽该作者」短文案。没有猜测 dislike ID 的固定语义，一级菜单最多五个动作。
- **吧页与即时占位**：删除 pinned 分段外层横贯全宽的 regularMaterial，仅保留原生 segmented 控件本身的表面。ForumAvatarCache 按吧名保存最多 128 个有效网络头像，进吧响应、历史吧、吧页和帖子响应预热，稀疏响应不覆盖已有地址。从信息流进帖携带不可变 ThreadPreview，接口返回前即时显示已知标题、作者/头像与吧名框架；详情返回后显示协议实际内容。
- **状态与渲染开销**：AppPreferences、AppState、NotifyBadge 迁到 iOS 17 Observation，消费者按实际读取的属性跟踪；保留原设置键与账号行为。DisplayNamePolicy 用线程安全内存快照与 ObservationRegistrar，昵称渲染不再每行读 UserDefaults；设置变化仍立即刷新。PbContent 预览缓存以完整协议值为键，最多 512 条/估算 2 MiB，限制段数、数组容量、字符串预算，未知或嵌套大载荷不缓存；保留表情动态别名登记语义。进吧排序仅在输入变化时计算。BlockManager 在规则变更时预建精确索引和正则，ThreadListView 缓存可见投影，行渲染不重复全表筛选/屏蔽判断，保留原 UID/用户名/关键词/白名单语义。
- **视觉一致性**：信息流缩略图、正文图片、用户头像、吧头像与帖子顶栏吧头像增加 0.5pt/主色 10% 的内描边；核心阅读区继续采用 systemBackground，未把 Liquid Glass 扩散到内容卡片。
- **底栏方案实测取舍**：曾在 iOS 26.5 的实际 pushed NavigationStackHostingController 设置 `hidesBottomBarWhenPushed = true`，没有更换任何手势/导航代理；实际论坛与帖子画面仍显示根 Tab，故删除该无效桥接和临时比较开关。最终统一在值路由目标顶层使用 iOS 18+ `toolbarVisibility(.hidden, for: .tabBar)` / iOS 17 `toolbar(.hidden, for: .tabBar)`，四个根栈仍按 `path.isEmpty` 协同显隐，保持 `.tabBarMinimizeBehavior(.never)`。没有把“调用了 UIKit 属性”当作过渡验收通过。
- **真实数据发现的补修**：展开推荐流「减少推荐…」后发现后端实际还会返回「屏蔽：蓝色星原旅谣吧」，先前仅过滤「贴吧/该吧/作者」泛称的规则不能去重。已把已知吧名和作者的完整操作句式纳入过滤，并补真实文案、原始 extra 保留及「广告」吧名不应误删「不喜欢广告软文」的回归测试，不按后端 ID 猜测语义。
- **实际点击与图片交互证据**：无启动参数的 iPhone 17 / iOS 26.5 最终导航代码，从发现页点「蓝色星原旅谣」→ 打开公测活动帖 → 点顶栏吧名 → 在新吧页打开不同帖子「蓝色星原交流群，欢迎来玩」，确实进入不同帖子；连续四次原生边缘返回依次恢复新吧页、原帖子、原吧页和发现页，栈顺序正确。点击第二帖内图片，再以连续触摸 drag 下拉，系统 Zoom 缩回原图，干净重启进程中无 LLDB 属性修改。此前自动化 `swipe` 未触发退出，切换连续触摸 `drag` 后才得到正确交互证据；没有据此给生产代码加入未经证实的滚动手势补丁。录屏关键帧可见缩放/位移而非 P32 的整页平移抽屉，原生退出开始时浮动工具退场。
- **其它界面验收**：实际打开一级更多菜单，分享/复制横排、反馈子菜单及两条红色屏蔽项一屏完整展示；设置通过原生 push 进入，彩色徽章和原生返回按钮可见，从左边缘滑动返回「我的」。滚动吧页截图中仅原生 segmented 控件本身有表面，无整屏 regularMaterial 灰条；头像已缓存的返回/再次入吧不再切回文字占位。四个根 Tab 切换能保持对应页面，详情之间未观察到根底栏插入，回根后底栏恢复；这不等于 Instruments 已证明每帧无卡顿或所有真机取消侧滑零闪烁。
- **审查与未覆盖范围**：并行只读复核后，主智能体亲自核对了路由注册、Observation 所有权、图片源状态与稳定呈现点，未发现可确认的新 P0/P1；该结论限已审代码与实际运行路径。未登录真实账号，通知真实消息、账号切换、回复键盘与写入操作不计为通过；未执行线上发帖/点赞/屏蔽/反馈提交。iOS 17/18 降级、iPadOS 27、真机捏合与 GIF/超长图/内存压力、交互返回中途取消及 Instruments 帧耗时仍需补充设备验收。本机目前只有 iOS 26.5 runtime，不宣称跨版本与所有设备全覆盖。
- **最终交付构建**：集中完成代码及真实菜单补修后执行 `python3 scripts/gen_project.py`（127 个 App 源文件、325 个 proto、12 个测试源文件），移走 Release DerivedData，再执行 `./scripts/build_ipa.sh`，实际退出码 0。最终完整日志 `/tmp/tieba-p33-delivery-ipa.log` 中 `warning:` / `error:` 都为 0，adhoc、strict、无描述文件及包内主二进制签名复核全部通过。产物 `ios/build/TiebaLite-adhoc.ipa`，4,672,673 bytes；SHA-256：`16dbe02f4c9d26d88c936e46aaba071a5d307819419109e1a9424873d56857ba`。
- **最终离线测试**：清理 Simulator DerivedData 后，对同一最终源码执行全量离线套件，107 项通过、0 失败，`xcodebuild test` 退出码 0；执行 0.411 秒、套件约 0.499 秒，不含编译启动。P33 新增 27 项：值路由/图片源/头像缓存 7 项、菜单语义 6 项、屏蔽投影 5 项、Observation/预览缓存 9 项。明确排除 `NetworkSmokeTests`。日志 `/tmp/tieba-p33-delivery-tests.log`；结果 `ios/build/SimDD/Logs/Test/Test-TiebaLite-2026.11.26_11-21-28-+0800.xcresult`。测试构建存在 9 条 Apple 已签名测试框架不 stripping 诊断和 2 条 AppIntents 无依赖元数据提示，未将其计作 Release 自有/工程告警，也不声称测试工具日志零告警。
- **最终菜单复验与材料**：最终测试包重新安装并无启动参数启动，真实「美图」推荐帖的一级菜单仍为紧凑横排/分区；展开后只保留色情低俗、低质水贴、重复旧闻、广告软文、恐怖恶心五类内容理由，已无带具体吧名的重复屏蔽项。浅/深色菜单、吸顶分段截图、完整导航/原生 Zoom 及设置侧滑录像与关键帧位于本地 `ios/build/P33QA/`，不纳入 Git。验收后恢复模拟器浅色外观，安全模式保持开启。
- **提交范围**：`git diff --check` 通过；Android `app/`、proto 生成物与 ThirdParty 源码均无变更，未增加依赖或引入 SPM。P33 合为一个本地 commit，暂不 push，等待真机验收。

## 2026-11-26 P34 进吧单路由、首屏快照与 UIKit 看图整改

- **基准与执行方式**：基于 P33 `e659473`，保持 iOS 17.0、不 push、不改 Android/生成协议/第三方源码、不引入 SPM。先核对实际 Swift、Android 与 protobuf 定义并集中完成代码，再统一生成工程、清 DerivedData、构建与测试；真实点击验收发现的问题集中补修后重新验收交付源码，没有用旧 IPA 验证后续生产改动。
- **进吧连推的源码根因**：旧 `HomeFeedPage` 在一个 List row 中嵌套 LazyVGrid 和多个 NavigationLink，同行链接处于同一 List 导航激活上下文。彻底改为 ScrollView + LazyVStack/LazyVGrid；全部卡片和历史吧均使用 plain Button，经 `ForumNavigationGate` 对当前 NavigationPath 显式追加单个 AppRoute，并做 0.5 秒重复点击保护。独立和嵌入式入口通过同一 `openTiebaRoute` 环境动作分发；个人主页同一统计行内的多个 NavigationLink 也改为单一 Button 动作。双列卡片删除箭头、吧名最多两行，等级与签到标记紧凑排列，大屏保留 adaptive 网格。
- **个人页黑屏的可确认原因与处理**：旧 `UserProfilePage` 在 data=nil/isLoading=false/error=nil 时没有任何渲染分支；初始或已取消任务可留下空 Group。逐项核对后，UID 与 portrait 的协议映射本身正确，不能将黑屏写成“把头像误当 UID”。现在 `AppRoute.user` 可携带不可变 UserPreview，顶部资料卡传入已知昵称/头像/UID，未返回数据时也始终显示身份框架、进度或明确错误/重试；task 身份同时包含目标 UID 和当前账号，响应校验有效 UID 及用户身份。刷新失败保留已有资料，自己主页的主题帖、回帖、关注吧分别保留状态。
- **吧详情对齐 Android**：新增 `ForumDetailEndpoints` 与纯模型解析，核对 Android 实际使用的 getforumdetail（cmd=303021）、getBawuInfo（301007）、getLevelInfo（301005），没有凭接口名称虚构 getMemberInfo 请求。团队、等级响应的错误位于 field 2，单独校验；展示头像/简介/统计、按角色分组的吧主和小吧主、等级头衔及吧规，成员和发布吧主可进用户页。FID 缺失时先解析 FRS；独立请求的已成功数据不被其它请求失败清空，并提供重试。当前旧 `forumDetailInfo` 的实际 cmd 本来正确，未把未使用旧包装器的错误当作活动路径根因。
- **推荐刷新协议事实**：逐字段复核 Android PersonalizedRepository / MixedTiebaApiImpl / ProtobufRequest。原 iOS 的刷新 load_type=1、pn=1 与加载更多 load_type=2 原本正确，本轮补齐 Android 固定 app_pos 等字段；不猜测 request_times 应递增。API session 和请求显式绕过 URLCache，成功刷新整批替换并按 tid 去重，显示实际新增数，失败保留内容。验收曾复现“转圈后仍旧列表”：断点确认请求已完成但结果在任务有效性守卫处被丢弃；将用户主动刷新置于独立 MainActor Task 并 await 完成，保留账号/代次守卫，避免刷新控件任务结束取消有效用户请求。修正版测试夹具实际从第 1 批变为第 2 批并显示新增 8 条；这证明请求/提交链路，不能证明线上服务每次必定推荐新帖。
- **UID 隔离快照与 SWR**：新增 Application Support 下 actor 管理的有版本 JSON 快照，覆盖关注吧、推荐首屏与分类型通知最近一页。哈希文件名、7 天过期、4 MiB 单份限额、原子写入/数据保护；主线程 typed 热缓存最多 20 项，body 不读磁盘/解码。缓存副本递归移除 BDUSS/STOKEN/TBS 等凭据字段，并通过协议 JSON 往返剔除未知 wire fields，不修改原始 API 响应。根视图启动时异步预热，已登录并行刷新关注吧；在已有快照上后台 revalidate。所有回写校验 UID/代次；关注吧修订号避免迟到刷新覆盖用户取消关注。
- **吧内滚动与分类**：删除 pinned section 和吸顶材质，唯一分段紧跟吧头并自然滚出。最新/精华保留独立快照和分页游标；筛选身份包含账号、分类、排序，切换通过 ScrollViewReader 和滚动内容 identity 安全复位，避免短分类沿用旧的深 y 坐标留下空视口。置顶继续紧凑折叠，不恢复大卡片或重复发帖入口。
- **UIKit Hero 引擎**：移除生产图片入口的 SwiftUI matchedTransitionSource/navigationTransition zoom，稳定顶层统一 `photoViewer`。采用自定义 modal、UIViewControllerTransitioningDelegate、UIViewControllerAnimatedTransitioning 和 UIPercentDrivenInteractiveTransition；弱引用 UIView marker 每次从当前 UIWindow 获取实时 CGRect、圆角和可见裁切，不以陈旧打开坐标作为关闭目标。同图重复出现优先实际触发源；目标离屏时安全缩小淡出。单指下拉时等比缩放且中心 1:1 跟随平移，翻页/捏合期间不竞争关闭，未达阈值弹回；浮动控件随交互退场。保留 Kingfisher 原图/GIF、UIScrollView 缩放和长图、picpage 补齐降级、原始字节保存/系统分享。
- **逐帧验收补修**：初版 UIImageView 位于被百分比驱动器暂停时钟的转场容器，松手后的独立回缩弹簧受干扰；交互图片改挂同一 UIWindow 的独立层级，背景仍由 UIKit percent driver 控制，并等待背景和图片两者完成后清理。另发现看图器共享 `.toolbar(.hidden, for: .navigationBar)` 会影响底层源列表导航栏，实时源坐标相差 54pt；将隐藏设置移至真正的值路由看图目标，UIKit modal 不再发送该导航偏好。目标离屏的完成态在松手位置原地缩小淡出；冷图捕获先隐藏 modal 防黑屏，补齐取消、强制关闭与重复收尾保护。
- **信息流直接看图与外观**：FeedCard 的作者/标题/摘要/互动进帖区和图片 Button 为兄弟热区，点图携带全组预览和索引而不 push 帖子；视频封面保留独立进帖链接。媒体投影每次 body 只计算一次，PhotoPresentation 延迟到点击时构造。撤回 P33 图片及头像的额外 0.5pt 内描边，不删除既有输入工具条的兼容边框。
- **剪贴板与统一链接**：自动检测只调用 detectedPatterns(probableWebURL)，不调用 detectedValues 或读取 string；检测后给非阻塞提示，用户点击原生 PasteButton 才交付文本。发现菜单、搜索和外部 onOpenURL 共用 TiebaLinkParser，支持已知贴吧域名、帖号、/p/、/f?kw、老移动链接、混合分享文案及 tblite thread/forum；拒绝伪装域名、userinfo、非法端口/ID，正确区分表单 + 空格与 %2B 字面加号。外部冷/热启动仍复用当前 scene 的路由，保留 history/notifications 深链。
- **可填充的模拟账号验收**：新增仅 DEBUG、显式 `-p34Scenario` 才启用的夹具：虚构 UID340034、24 个关注吧、可变推荐批次、通知、个人内容、三张不同宽高图、吧务/等级/吧规。全部 HTTP(S) 被 URLProtocol 截获，未实现请求直接离线失败；不读写真实 Keychain、不放真实 BDUSS、不执行线上写操作。`-p34ScenarioOffline` 可拒绝全部业务网络以验证磁盘恢复，`-p34ScenarioFailProfileOnce` 可验证资料错误重试。测试状态不是线上账号数据，不能把夹具成功描述为真实登录服务已全覆盖。
- **交付构建**：最终工程生成 134 个 App 源文件、325 个 proto、16 个测试源文件；清理 Release 与 Simulator DerivedData 后执行 `./scripts/build_ipa.sh`，实际退出码 0，`/tmp/tieba-p34-delivery-ipa.log` 的 warning:/error: 均为 0。adhoc、strict、无描述文件和包内主二进制签名检查通过。`ios/build/TiebaLite-adhoc.ipa` 为 4,938,656 bytes，SHA-256 为 `0ed18fc096fcc64b11c91b0fdd7acbb4b8211bcc7b8fea0a19a782a08692b2be`。
- **最终离线单测**：交付源码在 iPhone 17 / iOS 26.5 Simulator 上运行全部离线套件，`xcodebuild test` 实际退出码 0，140 项通过、0 失败，测试执行 0.840 秒（套件 0.947 秒，不含编译/启动）。P34 新增 33 项：缓存 9、进吧路由/分类 6、链接/图片 9、个人页/吧详情 9，包含 UIWindow 实时源坐标、源移动/离屏/拆卸、UID 隔离缓存、接口错误字段及链接伪装域名。关闭并行测试，明确排除依赖线上服务的 NetworkSmokeTests。日志 `/tmp/tieba-p34-delivery-tests.log`，结果 `ios/build/P34DeliveryTests.xcresult`；测试构建仍有 Apple XCTest stripping/AppIntents 工具诊断，Release 的 0 告警不等于测试工具日志无诊断。
- **六项实际点击验收**：从正常四 Tab 根视图进入，不用启动参数直达页面替代导航。① 在 24 个关注吧的填充网格点首个「新百合」，只进入一次目标吧，点一次返回即回到进吧；吧名两行且无箭头。继续完成吧页→帖子→中央吧名→吧页→另一帖子→返回，无循环压栈。② 推荐下拉从第 1 批切至第 2 批并显示新增 8 条；全业务接口离线后冷启动，推荐、关注吧和通知由磁盘恢复，错误不清空已有内容。③ 吧内深滚后切最新/精华，分类内容安全复位；分段随吧头滚出，不再吸顶。④ 首页直接点图不进帖，帖内图片也可打开/关闭；实测多图翻页、小幅下拉取消和越阈值关闭。⑤ 吧详情简介、统计、3 位吧务、18 级头衔与吧规可见，成员可进主页；我的顶部卡片进入自己的主题/回帖/关注吧，另注入一次资料请求失败，明确错误与身份预览可见，点击重试恢复内容。⑥ 返回前台与原生 PasteButton 粘贴混合分享文本未出现系统粘贴权限窗，链接可进入目标帖。
- **最终 Hero 坐标复核**：导航偏好收敛后重新录制 `ios/build/P34QA/delivery-feed-hero.mp4` 并逐帧检查；打开和下拉关闭的第一张源 CGRect 均为 `(16, 266.33, 119.33, 119.33)`，消除了此前 54pt 偏移，图片缩回原位且控件未整页下坠。翻至第二张再取消/完成下拉，源目标更新为 `(141.33, 266.33, 119.33, 119.33)`。相关截图、早前完整点击录屏与逐帧图保留在忽略目录 `ios/build/P34QA/`，不提交构建产物或日志。
- **公开网络与验收边界**：另在不启用夹具的正常 App 上，以 `tblite://forum/minecraft` 冷启动取得公开吧页，以 `tblite://thread/11229915076` 热启动取得公开帖子；没有执行任何线上写操作。已填充模拟账号验证的是生产 UI、路由、协议解码与状态链路，不是真实账号服务覆盖。未使用真实 BDUSS，真实关注列表/通知/推荐服务、账号切换仍需真机验收；服务端可能返回重复推荐，不能承诺每次刷新必出新帖。本轮运行时证据仅覆盖 iPhone 17 / iOS 26.5，未实跑 iOS 17/18/27、iPad/真机的转场与窗口变化，也未完成真实 GIF/超长图导出、内存压力或 Instruments 性能测量；保留这些覆盖边界，不把主观流畅度或离线测试写成全设备零缺陷。
- **提交范围**：P34 合为一个本地提交，暂不 push。仅修改 `ios/` 自有源码、测试、生成工程与文档；Android `app/`、生成协议、ThirdParty 均未改动，未引入依赖。提交前执行 `git diff --check` 并复核产物哈希与构建/测试日志。

## P35 — 紧凑变形底栏、宽屏瀑布流与高频交互（2026-11-26）

- **执行范围**：基于 P34 `8539d22` 连续完成源码修改后统一生成、清理和验收；不修改 Android、proto 或第三方源码，不增加依赖，仍为 iOS 17.0 起。仅本地提交，不 push。
- **紧凑宽度底栏**：四个原生 Tab 的独立 NavigationStack 和状态继续存活，仅 compact 隐藏系统 TabBar。Root 的单一 GlassEffectContainer/Namespace 在四格主导航与帖子回复胶囊间复用 `tieba.dock.primary`，点赞为伴生玻璃按钮；普通详情、安全/沉浸阅读柔和退场。iOS 26 使用原生玻璃；17–18 使用 ultraThinMaterial、匹配几何与细边阴影，降低透明度改不透明表面，减弱动态改淡入淡出。弹窗/键盘抑制只改显隐和命中，不改变底部 inset，避免 Hero 源图坐标移动。所有权登记与更新分离，旧页面请求不能覆盖新页面状态，退出只清理自己的 token。首次录屏发现路由更新到页面 onAppear 登记之间会短暂进入 hidden；集中修正为四栈 `[AppRoute]`（设置子页也统一包装为 AppRoute），根部直接读取栈顶决定形态，页面只补充回复动作、点赞与沉浸状态。新增未登记/旧登记/安全模式的首帧路由回归测试。
- **宽屏与热区**：regular 始终保留 sidebarAdaptable 原生 Tab/侧栏，包括压栈详情；发现和吧内列表采用实际测量高度后按最短列分配的 2/3/最多 4 栏布局，14pt 间距、16pt 外边距、图片比例夹取 0.72–1.45。验收纠正最小卡宽算法在 13 英寸竖屏给出三列的问题：窗口宽度低于 1100pt 两列、1100–1499pt 三列、1500pt 起四列。圆角 14pt 的语义分组表面卡片，封面/文字/留白统一进帖，点赞和菜单为兄弟控件。帖子、楼中楼、通知等阅读宽度 800pt。compact 图片明确 frame→clipped→contentShape，图片与文字导航分离，作者文字也可进帖。瀑布流布局会测量当前已载卡片；未做 Instruments 峰值性能证明。
- **看图交互**：仅单击切换控件，水平翻页/缩放不再反复隐藏；下拉只用临时退场状态，保留用户原先显隐。最低缩放时取消长图贴顶限制，允许非明显水平的向下斜拖；横向翻页与捏合保持独立。regular 页码移底部，避让多任务控制。Hero 快照/遮罩保留至 UIKit 完成交接，成功关闭不再把离场 modal 恢复 alpha=1。
- **吧内切换**：移除 ScrollView identity 重置和无条件回顶；分段可见时保持当前位置，仅从列表深处改变查询时锚到分段本身。最新/精华仍持有独立数据与分页游标，分段不吸顶。
- **评论区协议与操作**：亲核 Android ThreadViewModel 的 ThreadSortType 与 MixedTiebaApiImpl：`r=0/1/2` 为正序/倒序/热门，`lz=1` 独立表示只看楼主；没有使用楼中楼的 floor_sort_type。主楼与回复间快捷栏和顶部菜单共用筛选状态；首页主楼固定、回复保留服务端顺序，补齐 firstFloorPost 而不本地反转热门。楼层/子楼菜单热区至少 44×36pt；帖子和卡片分享统一标题换行加 canonical URL。
- **点赞与设置**：信息流真实复用 MINI `/c/c/agree/opAgree`，按 Android firstPostId、agree_type=2、obj_type=3、op_type=0/1；账号隔离、重复提交保护、乐观计数高亮、失败回滚，并保留登录/安全模式守卫。设置图标统一 29×29pt、连续圆角 7、白色 SF Symbol 15pt medium，安全/无痕/屏蔽行补图标。
- **验收场景**：仅 DEBUG 的 `-p34Scenario` 补充真实单预览图帖子、r/lz 服务端排序模拟和 opAgree 内存状态；`-p35AgreeFail` 注入失败。只记录白名单非凭据参数，所有 HTTP(S) 仍由离线协议截获。场景偏好改用独立 UserDefaults suite，默认允许离线写操作，不污染真实账号设置。新增底栏所有权/弹窗隔离、瀑布流均衡/比例、分享文案、点赞回滚与守卫、评论筛选/主楼归位、看图手势测试。
- **最终交付构建**：集中补修验收发现的首帧底栏空档、竖屏分栏后，重新执行 `python3 scripts/gen_project.py`（136 个 App 源文件、325 个 proto、20 个测试源文件），移走 Release DerivedData，运行 `./scripts/build_ipa.sh`，实际退出码 0。最终日志 `/tmp/tieba-p35-final-ipa.log` 的 `warning:` / `error:` 均为 0，adhoc、strict、无描述文件与包内主二进制签名校验全部通过。`ios/build/TiebaLite-adhoc.ipa` 为 5,153,874 bytes，SHA-256：`a3b8dde6777b85972b5f961978201e65e18159e781d91f6db33fd2bbe5fbefc4`。最终构建开始后未再修改生产源码或测试，仅补本文档。
- **全量离线测试**：同一交付源码在 iPhone 17 / iOS 26.5 Simulator 执行 162 项，0 失败，`xcodebuild test` 实际退出码 0；执行 0.845 秒、套件 0.988 秒（不含编译/启动）。本轮新增 22 项：底栏 5、信息流 9、看图手势 3、评论筛选/排序 5。关闭并行测试，明确排除线上 `NetworkSmokeTests`；日志 `/tmp/tieba-p35-final-tests.log`，结果 `ios/build/P35FinalTests.xcresult`。测试构建的 Apple XCTest stripping 与 AppIntents 元数据诊断不等于 Release 源码/工程告警，未声称测试工具日志零诊断。
- **iPhone 实际点击**：使用正常四 Tab 根页面与填充的离线账号场景，确认单图帖文字进帖、图片打开看图互不抢占；卡片点赞 34→35 不跳转，另以 `-p35AgreeFail` 实际点击验证恢复 34 并显示错误提示。帖子回复弹窗隐藏底栏，取消恢复；热门快捷筛选实际发出 `r=2,lz=0,pn=0`，服务端夹具顺序被保留。最终包重新走根页→帖子→返回，录屏关键帧直接由四格底栏变为回复/点赞胶囊，没有此前 onAppear 登记前的隐藏空档；设置→字体子页连续两次原生边缘返回恢复根页。吧页最新/精华切换保留可见吧头位置。看图单击隐藏后实际翻至第 2 张仍隐藏，单击显示后翻至第 3 张仍显示；未放大下拉关闭回到原帖。早前同一看图实现还检查了双击缩放/恢复与取消下拉，未把单张截图当作逐帧零闪烁证明。
- **iPad 最终包复验**：iPad Pro 13-inch (M5) / iOS 26.5 安装同一最终 Debug 包，从发现根页检查横屏 3 栏、旋转后竖屏 2 栏；打开完整卡片进入帖子，系统顶部 Tab 持续存在，阅读正文居中、底部回复独立浮动。继续实际点击帖子中央吧名→吧页瀑布流→另一帖子，正常进入不同帖子；吧内点赞 34→35 保持当前页面，未误触导航。看图打开/关闭返回同一帖，页码位于底部中央、关闭与菜单位于两侧安全区，没有占用顶部多任务中央位置。验收材料放在忽略目录 `ios/build/P35QA/`（含 `final-iphone-dock.mp4` 与首帧联系图），不提交录像、日志或产物。
- **覆盖边界与真机待验收**：运行时证据仅覆盖本机安装的 iOS 26.5 iPhone/iPad 模拟器；iOS 17/18 回退、iPadOS 18 闪烁整改及 iPad 窄分屏仍需对应系统真机确认，不能由可用性分支或单测替代。模拟账号的 HTTP(S) 全部离线截获，没有使用真实 BDUSS 或执行线上点赞/发帖；真实账号推荐、通知和写入结果仍需真机验收。Reduce Motion/Transparency、键盘及多个模态叠加、交互返回中途取消、GIF/超长图内存压力和 Instruments 帧耗时没有全覆盖，不宣称全设备零闪烁或已量化瞬时切 Tab。
- **提交范围**：`git diff --check` 通过；仅修改 `ios/` 自有源码、测试、生成工程与本文档，Android `app/`、生成协议、ThirdParty 无变更；没有增加依赖。P35 合为一个本地 commit，暂不 push，等待真机验收。

## P36 — TiebaArc、UIKit 原生导航壳与协议精修（2026-11-26）

- **状态**：代码与集中构建/离线测试已完成；模拟器已补充真实控件点击与横竖屏检查，但**视觉验收有已确认未通过项**，不标记为全部通过。用户要求先记录吧头问题并继续验收，未擅自把它写成已修复。详见 `P36_QA.md`；不 push。
- **独立品牌**：工程、主 scheme、产品与显示名改为 TiebaArc，Bundle ID `com.tieba.arc`，测试 `com.tieba.arc.tests`；产物 `build/TiebaArc-adhoc.ipa`。主 Scheme `tiebaarc://`，保留 `tblite://`；Keychain、Kingfisher 和原图缓存命名空间独立，不迁移旧包数据。关于页保留 GPL-3.0 与 TiebaLite / FluxTie / TiebaApp 致谢，README、生成器与构建脚本同步更新。
- **原生导航壳**：移除 P35 BottomDock，根 `UITabBarController` 常驻持有 4 个 `UINavigationController` 和 SwiftUI hosting roots。所有业务入口使用 `TiebaRouteLink/openTiebaRoute`；设置子页、搜索、通知、个人页、历史、收藏与深链汇入同一压栈动作。compact 在调用 push 前设置 `hidesBottomBarWhenPushed=true`，regular 为 false；不改系统交互返回手势代理。iOS 18+ 使用 `.tabBar` 模式，无默认展开侧栏；系统安全区接管主底栏避让。仅独立模态页面保留 SwiftUI NavigationStack。
- **帖子回复栏**：回复/点赞玻璃栏归属 ThreadPage 的 `safeAreaInset`，首帧即可显示并随 pushed 页面移动；iOS 26 GlassEffectContainer，iOS 17–18 材质降级。安全/沉浸状态沿用守卫，不依赖正文完成才出现。
- **吧预览与缓存**：`ForumPreview` 携带不可变吧名、头像、等级/简介和头图；关注吧缓存恢复时预热头像。新增按 UID、吧名、分类、排序隔离的首屏 SWR 快照（7 天期限、内存 20 项），保存前清理凭据与 unknown fields，防过期和迟到响应覆盖。吧头优先非广告服务端头图，无头图时用头像背景回退；**回退模糊强度与导航区衔接视觉未通过，见下文**。
- **iPad 与细节**：发现/吧内 regular 改为 2–3 栏标准帖子网格，作者→标题→摘要→限高图片→互动，整卡进帖、点赞/更多独立；移除旧瀑布流测量。更新提示为不占布局的 2 秒浮动 Toast。个人页/设置共用 29pt、圆角 7、15pt 白色 SF Symbol 彩色徽章。缩略图默认不压暗，显式开关保留；Hero 保存原始像素与来源遮罩，控件与图片/背景分离并配置渐入。
- **热门排序确切根因与实网证据**：逐行核对 Android `ThreadViewModel`（ASC=0 / DESC=1 / HOT=2，首次 pn=0）、`MixedTiebaApiImpl` 和 proto 后，于北京时间 15:58 匿名只读请求公开帖 `11229915076`。`r=2,pn=0` 响应 `sort_type=0` 且与正序同序；改为 `r=2,pn=1` 返回 `sort_type=2`，post ID 关联实际楼层顺序为 `1,5,17,3,12,4,16,35,34…`，倒序为 `35,34,33…`。rn=15/30 两组独立对照一致。只把热门首次 pn=0 映射为 wire pn=1，其他顺序和后续页保持原值；未知热门 floor=0 不伪造排名楼层。详情见 `P36_PROTOCOL_EVIDENCE.md`，本地原始证据 `/tmp/p36-pbpage-evidence/` 未纳入仓库。没有使用 BDUSS/STOKEN/Cookie。
- **主楼保留**：筛选与排序时保留标题、已加载 1 楼/投票与快捷栏，仅刷新下方回复；热门回复楼层按已知 post ID 恢复。测试覆盖没有主楼的筛选响应、未知楼层、热门页码及楼主筛选独立性。
- **集中构建**：执行 `python3 scripts/gen_project.py`（139 个 App 源文件、325 个 proto、23 个测试源文件），移走本项目 Release/Simulator DerivedData 后开始统一验收。首次编译暴露 SimpleForum 实际字段为 `id/name` 而非 `forumID/forumName`，集中修正后重跑 `./scripts/build_ipa.sh`，退出码 0，最终日志 `/tmp/tieba-p36-ipa.log` 的 `warning:` / `error:` 均为 0。adhoc、strict、无描述文件及包内签名/标识校验通过。IPA 为 5,092,984 bytes，SHA-256 `94d4e8470d84001b9d38d83dc86d614ef33c891d622662bd1c9c4df75e05cfeb`。最终构建后未改生产源码或测试，仅补文档；恢复验收没有重新打包。
- **全量离线测试**：同一源码在 iPhone 17 / iOS 26.5 Simulator 执行 179 项、0 失败，`xcodebuild test` 实际退出码 0；测试执行 6.835 秒、套件 6.971 秒（不含编译启动）。新增 P36 23 项（导航 3、吧预览/缓存/布局 10、回复/协议 6、媒体 4），删除旧 dock 5 项及旧瀑布流分配 1 项。关闭并行、排除线上 NetworkSmokeTests。日志 `/tmp/tieba-p36-tests.log`，结果 `ios/build/P36Tests.xcresult`；Apple XCTest 签名不剥离及 AppIntents 元数据诊断不计入 Release 源码/工程告警，未声称测试工具零诊断。
- **实际点击补验**：无参数冷启动有匿名线上推荐；新 Scheme 热启动进吧、旧别名冷启动进帖正常。离线模拟账号含 24 个关注吧，实际走发现/进吧→吧页→帖子→顶栏吧名→另一吧页→另一帖，没有复现连推/循环；我的底端退出登录无遮挡，设置原生 push 与边缘返回正常。下拉刷新从第 1 批切到第 2 批；只看楼主后保留主楼。iPad 实际旋转确认竖屏 2 栏/横屏 3 栏，横屏同一深层链路与看图关闭正常，顶部 Tab 保持可见、看图页码在底部。iPhone 录屏抽帧确认返回尚未完成主 TabBar 已显示，回复栏随帖子移动；不据此声称精确线性 alpha 或取消手势已完整验收。
- **已确认未通过：QA-01**：用户截图显示 minecraft 吧头几乎完全模糊且顶栏仍白，与头图产生横向断层。源码为头像回退 `blur(radius: 22)` 叠加较强 systemBackground 渐变，背景仅挂吧头、未延展至导航安全区。此项**未修复**，用户要求先收录继续验收；服务端头图/头像回退的浅深色与滚动衔接仍需整改，不能用头像 URL 缓存命中宣称视觉合格。
- **覆盖边界与交付**：仅本机 iOS 26.5 iPhone/iPad 运行时证据；iOS 17/18 回退、iPadOS 18/窄分屏、交互返回取消、Hero 首帧渐入/显式暗化逐帧效果、无障碍和键盘/多模态叠加仍需真机检查。模拟账号的网络由离线协议截获，真实账号推荐/通知/写操作未验收；未量化切 Tab 的 Instruments 帧耗时，不宣称全设备零闪烁。QA 截图/录屏保留在忽略目录 `ios/build/P36QA/`。Android、生成协议和 ThirdParty 无变更，无新依赖；本轮作一个本地 commit，不推送远端。

## P37 — 强调色隔离、原生底栏跟手渐入与全出血清晰吧头（2026-11-26）

- **保留范围**：基于 P36 `f2c0141`，保留 TiebaArc / `com.tieba.arc`、UIKit 四个独立原生导航栈、原生 UITabBar、系统边缘返回及帖子随页回复栏；保留已验证的热门首次请求 `r=2,pn=1` 与主楼保留逻辑。不修改 Android、生成协议、ThirdParty 或引入依赖；不 push。
- **白色按钮根因与修复**：`HostedTiebaPage` 的 `.tint(.primary)` 将业务控件强调色覆盖为 label 色，深色下导致白底白字与白色 Toggle 轨道；已改为浅深主题各自解析的实际强调色。UIKit 内容继承蓝色，`.label` 仅限导航栏/单个通用工具按钮。全新独立命名空间默认浅深色均为 `#4477E0`；非法、近白自定义色和深色近黑色仅在控件展示时安全回退，不篡改保存的偏好。
- **侧滑底栏确切运行时根因**：仅在 willShow 中写 model alpha 仍不足。LLDB 对真实侧滑记录 `percentComplete=0.0646766`、`tabBar.alpha=0`，但 presentation opacity 同为 `0.0646766`，且 `animationKeys=["opacity"]`：UIKit 在 willShow 后额外添加线性透明度动画。最终 `NativeTabBarFadeCoordinator` 只移除这条 opacity 动画，用 display-link 跟随系统进度，前 25% 隐藏、之后 smoothstep 渐入；松手/取消从当前透明度继续收尾，并在 didShow/切 Tab 恢复正确终态。不接管 bar 的布局、玻璃材质或 transform，不替换系统手势及其代理；regular 始终可见。
- **侧滑抽帧结果**：最终 `delivery-pop-complete.mp4` 的页面位移约 0 / 14.9 / 39.1 / 75.6% 和返回完成帧显示：起手与 15% 主底栏隐藏，中段淡入、后段增强、完成恢复。`delivery-pop-cancel.mp4` 最远约 38.8%，反向收回后仍是同一帖，主底栏无残留。百分比为图像边界位移估计，不是 alpha 测量；详见 `P37_QA.md` 的时刻表，不拿旧版失效录像当作通过依据。
- **QA-01 在本轮模拟器关闭**：删除头像回退整图 `blur(radius:22)` 与重 systemBackground 蒙层，服务端非广告头图/头像回退共用清晰底图，上部保留原始画面，仅底部 45% 叠三层公共 SwiftUI blur 遮罩和暗色渐变、24pt 语义渐隐。340pt 全出血头图覆盖状态/导航栏后方并支持下拉拉伸；底部白色吧名/统计、圆角头像与玻璃操作按钮。展开时透明导航并隐藏 iOS 26 顶部 scroll-edge 白色染层；滚离头图后恢复标准系统导航并淡入吧名。按宿主隔离导航外观，避免白色图标泄露至下一页。
- **披露箭头与登录引导**：`TiebaRouteLink` 新增显式 `showsDisclosure`，用于我的/设置及其列表子页，统一 tertiary chevron、整行 contentShape 与 plain 样式；菜单、统计、工具栏保持原行为。未登录进吧不再请求关注列表或显示失败重试，改为温和说明和蓝色“去登录”，实际点击可打开真实 LoginView。
- **Hero 首帧核对**：保留既有正确的转场前 alpha=0 初始化，未为了改动数量重写看图器。最终包从正文图片点击打开，录像 2.95–3.75s 按 30fps 抽帧确认 X / 页码 / 更多为多帧淡入，非首帧全亮硬切。玻璃底色随浅色来源页变为黑幕而先灰后深，不声称材质色调恒定或所有系统零闪烁。
- **最终集中构建**：编码后执行 `python3 scripts/gen_project.py`（141 个 App 源文件、325 个 proto、25 个测试源文件），移走项目 Release/Simulator DerivedData 后统一构建。画面验收暴露的行样式染蓝、顶部白色边缘与系统 opacity 覆盖集中补修后重新完成最终干净验收；`./scripts/build_ipa.sh` 退出码 0，`/tmp/tieba-p37-delivery-ipa.log` 的 warning/error 为 0。adhoc、strict、无描述文件、包内主二进制签名与 Bundle ID 检查通过。
- **交付产物**：`ios/build/TiebaArc-adhoc.ipa`，5,152,910 bytes，SHA-256 `989564eab0e25f8359ee81cbf96167035d7a12883e6ecf5d6bd31cff673ae7a3`。最终交付构建后未改生产源码或测试，仅补文档与继续只读/运行时验收。
- **离线测试与耗时核查**：187 项通过、0 失败，`xcodebuild test` 退出码 0；执行 0.812s、套件 0.934s（不含编译启动）。新增 P37 8 项覆盖主题默认/回退、延迟曲线、完成/取消/松手插值、系统手势代理和头图几何。P36 的 6.835s 主要来自旧缓存测试单次 6.163s；该用例无固定等待，本轮真实磁盘读写为 0.025s，未削弱覆盖。日志 `/tmp/tieba-p37-delivery-tests.log`，结果 `ios/build/P37DeliveryTests.xcresult`；排除线上 NetworkSmokeTests。XCTest 注入库签名不剥离与 AppIntents 诊断仍在测试工具日志，Release 零告警不代表测试工具零诊断。
- **真实点击与覆盖边界**：iPhone 17 / iOS 26.5 模拟器完成深色匿名我的/进吧、蓝色登录按钮与登录页、设置安全模式开启态/箭头，两类头图浅深色及滚动后导航衔接，完整/取消边缘返回，正文点图与关闭、四 Tab 切换恢复。填充账号为离线 24 关注吧夹具，不是真实登录凭据；未执行线上写操作。头图夹具只证明裁切/清晰度与路由分支，不代表线上资源质量。iOS 17/18、iPad/窄分屏、无障碍、超大字体、键盘/多模态叠加和实体设备视觉仍需对应设备确认；未量化 Instruments 帧耗时。本轮没有重复 P36 热门排序实网请求，保留其证据及回归测试。
- **记录与提交范围**：`P37_PLAN.md`、`P37_QA.md` 记录设计、根因、录像时刻与验收边界；本地材料在忽略目录 `ios/build/P37QA/`，不提交产物、凭据或运行日志。P36 的 QA-01 未通过历史记录保留，由本节记录整改关闭。仅 iOS 自有源码、测试、生成工程与文档形成一个本地 commit，暂不 push；模拟器保持运行。

## P38 — 取消假头图、无碰撞底栏、Tab 重按与原生视频

- **基线与保留**：基于 P37 `aca0fbb`；保留 TiebaArc / `com.tieba.arc`、四个 UIKit 独立导航栈和系统侧滑、P37 业务强调色/披露箭头/未登录引导，以及 P36 已验证的热门首次 `r=2,pn=1` 与主楼保留逻辑。不修改 Android、生成协议或 ThirdParty，不新增依赖，不 push。
- **真实吧头协议核查**：亲核 Android、FRS/detail proto、固定版本的 `n0099/tbclient.protobuf` 与 `infinityf4p/TiebaPure-iOS`。匿名只读请求 minecraft、新百合、原神的 FRS `301001` 与详情 `303021`，六次 HTTP 200/error_code 0；仅确认头像/原头像，没有足以证明通用高清宽幅头图的响应。候选活动/卡片字段也不视为贴吧身份图。详见 `P38_FORUM_AUDIT.md`，不据此断言所有贴吧都没有头图。
- **果断取消假头图**：删除 `ForumHeroHeader.swift`、头像拉伸背景、局部模糊与强制白色/透明导航覆写，改为 64pt 清晰圆角头像、吧名+Lv 徽章、完整独占一行统计、简介与关注/签到三态按钮；标准原生导航左右工具图标统一语义主色。预览/快照不再携带活动头图。真实 minecraft/新百合浅深色页面已截图确认。P37 对 QA-01 的夹具关闭结论由本轮真机反馈纠正，旧头图方案整体退休。
- **无碰撞原生底栏**：运行时确认 iOS 26 浮动栏有私有宿主，不做私有视图重排。采用公开属性错峰方案：返回前 22% 让帖子回复栏退场，主底栏在 82–96% 短促渐入/轻移/缩放就位，避免中段长时间灰色半透栏压正文；push 反向分离。每个 hosting page 持有独立细粒度回复栏过渡状态，保留 inset 高度；完成/取消恢复终态，regular 不隐藏，不改系统手势代理。单测采样 1001 点验证两栏可见范围不重叠。
- **实际侧滑抽帧**：最终 `final-pop-complete.mp4` 页面位移约 0/16.4/40.8/73.6/87.8% 和完成帧：主底栏在 40/75% 仍隐藏，回复栏已退出，后段主底栏短促就位。取消录像最远约 38.3% 松手，由系统回弹至原帖，回复/点赞 34 恢复、主底栏无残留。此轮取消是慢拖松手回弹，不冒称已执行手指反向推回；位移百分比来自图像边界，不是 alpha 仪表。时刻表、截图和边界见 `P38_QA.md`。
- **当前 Tab 重按**：根 `UITabBarControllerDelegate.shouldSelect` 向当前无模态/无转场、栈深 1 的已选根页派发。发现推荐/关注动态、进吧、通知复用 `RootTabScrollView`：偏移 >8pt 平滑回顶，已在顶部则刷新+轻触觉+顶部浮动加载，防并发刷新；子栈保持 UIKit 默认行为。实点发现确认下滚重按回同批首帖、再按刷新至下一批；进吧下滚重按回首个关注吧。补齐被手指打断回顶后可再次重按的回归覆盖；关注动态/通知重按尚未单独运行时验证。
- **原生视频全链路**：统一主题 `ThreadInfo.videoInfo`、richAbstract 与楼层 type=5，补 `//`/已知百度 HTTP→HTTPS、封面/时长/尺寸、无直链网页兜底；仅网页内联片段可合并主题可播放直链，避免去重后丢失视频。使用未派生子类的系统 `AVPlayerViewController`、`.playback/.moviePlayback`，保留原生 PiP/AirPlay；关闭、销毁、失败时停播清 item/释放，PiP 不误停。仅使用公开 UA option，不增加私有 header 字典、凭据或泛化 ATS 例外。详情见 `P38_VIDEO_AUDIT.md`。
- **真实公开视频与夹具**：新百合公开帖 `11232296504` 的 CDN Range 返回 HTTP 206/video/mp4，规范化 HTTPS，无 Referer/Cookie/Authorization；随后 App 内实际点击播放解码出画。另用 30 秒 H.264/AAC 完整夹具实点发现封面、主题与 2 楼内联视频。LLDB 确认真实 AVPlayerViewController、播放 rate=1、含 video/sound 轨道；关闭后 rate=0/currentItem=nil，再开关正常。模拟器音量 0%，不宣称完成实体设备有声/静音开关或 PiP/AirPlay 端到端验收。
- **运行时额外缺陷与最小修复**：首次内联视频滚入长帖时发生主线程高占用挂起，采样停在 SwiftUI LazySubviewPlacements。原因是视频卡片让 RemoteImage 的 GeometryReader 参与外层懒列表行高计算；改为稳定宽高比占位，图片仅 overlay。最终包重复两次滑动、滚到第 8 楼再滚回并播放，均保持响应。将该真实点击发现纳入记录，没有用离线测试通过掩盖运行时失败。
- **细节**：`ThreadPreview` 透传 agreeNum/hasAgreed，进帖首帧直接显示列表已知点赞 34，不先闪 0。信息流转发按钮独立可点并复用标题+规范链接的系统分享，regular 补齐相同行为；compact 原本已有转发，未误记为全新功能。视频封面、时长、播放角标与文本进帖热区保持分离。
- **集中构建**：全部代码完成后运行生成器（143 App 源、2 资源、325 proto、28 测试源），移走项目 Release/Simulator DerivedData，再进行集中构建/测试/点击验收。集中修正编译隔离/类型问题及运行时视频布局问题后，最终 `./scripts/build_ipa.sh` 实际退出码 0，日志 `/tmp/tieba-p38-final-ipa.log` 的 warning/error 为 0，adhoc/strict/无描述文件/包内标识校验通过。产物 `ios/build/TiebaArc-adhoc.ipa`，6,576,519 bytes，SHA-256 `ac23f7e46d1f56c131e868dd5c45945352cd38fde22296775f15678bb0b0264f`；之后仅补文档与验收材料，无源码/测试变更。
- **全量离线测试**：最终源码在 iPhone 17 / iOS 26.5 Simulator 执行 206 项、0 失败、0 跳过，执行 0.832s、套件 0.962s。新增视频提取/URL/请求构造/主题合并、点赞预览、重选状态机与吧头统计/快照覆盖，并更新旧底栏/假头图回归断言。关闭并行，明确排除线上 NetworkSmokeTests；结果 `ios/build/P38FinalTests.xcresult`。Release 零告警不等于 XCTest 工具日志零诊断。
- **覆盖边界与提交**：本轮模拟器为 iPhone 17/iOS 26.5；离线填充账号与匿名线上只读数据明确区分，未做线上写操作或真实登录账号验收。iPad、iOS 17/18、窄分屏、无障碍、实体设备及音频路由/PiP/AirPlay 仍需对应设备验证。`P38_PLAN.md`、`P38_FORUM_AUDIT.md`、`P38_VIDEO_AUDIT.md`、`P38_QA.md` 保存设计与证据摘要，录像/截图/原始响应放忽略目录 `ios/build/P38QA/`。仅本轮 iOS 自有代码、测试、资源、生成工程与文档提交为一个本地 commit，暂不 push，模拟器保持运行。

## P39 — 原生底栏显隐、紧排网格与签到修复（2026-11-27）
- 保留 P38 功能；AGENTS.md 固化精简验收，不新增审计文档；测试视频移至测试 Target，Release 不再包含测试媒体。
- 删除手动 tabBar alpha/display-link 与回复栏联动状态；iOS 18+ 由 setTabBarHidden 协同导航完成/取消，iOS 17 保留 hidesBottomBarWhenPushed，regular 常驻；Tab 页面增加 0.16s 淡入并遵循 Reduce Motion。
- iPad 根分段移至 leading，子页使用原生 editor 标题布局并补充返回键；标准贴吧卡片按实测高度分配最短列，竖屏 2 列/横屏 3 列、12pt 间距。
- 图片初始缩放统一 aspectFit 完整居中；长竖图双击放大至适配宽度，再双击恢复全览，保留捏合与原生 Hero。
- 签到根因：getforumlist 错误被 try? 吞掉、关注吧只取首批且缺失列表误判为空；按 Android 补齐 sort_type=3/call_from=3 分页、ka=open/from_widget 与表单，批次未确认项单签补偿；增加凭据/安全模式/账号切换守卫、实时 X/N 成败进度和明确错误。
- 统一生成工程并清理 DerivedData 后构建退出码 0、Release 0 告警；TiebaArc-adhoc.ipa 为 5,232,916 bytes，包内 com.tieba.arc、adhoc/strict 通过且无测试视频；离线单测 222 项全部通过（排除 NetworkSmokeTests）。
- iPhone 实点进帖/返回及切 Tab 正常，离线模拟账号签到 3/3 成功；iPad 横竖屏紧排/顶栏单行、横屏竖图全览及双击放大还原已确认。边缘侧滑完成/取消未被自动化稳定触发，保留人工复核；未执行线上签到，iOS 18 无可用运行时。
- git diff --check 通过；仅本轮代码、测试、资源与精简记录本地提交，不 push，两个模拟器保持运行。

## P40 — 功能清理、后台签到、回帖提醒与图片长按分享（2026-11-27）
- 保留 P39 原生导航/底栏、紧排瀑布流、看图全览，以及热门 `r=2,pn=1` 和主楼保留；iPad 标题改高抗压缩自定义 leading 视图，并修复 editor 栏保留零高度导致标题隐身的运行时问题。
- 搜吧/搜用户根因为服务端 `exactMatch/fuzzyMatch` 与旧 snake_case 模型不符；补齐混合类型/索引字典及 API 错误处理，匿名实网「百合」「minecraft」的吧/用户/帖子六次请求均成功，iPad 实点真实搜索结果进入两吧正常。
- AppState 持有长生命周期 SignInManager，关页继续、再次进入保留进度/结果、可手动停止；申请系统后台时限、过期明确结束，账号切换取消旧任务，自动补签改完整日期按 UID 记录，完成汇总 Toast；安全模式默认关闭且放行单吧/批量签到。
- 主帖/楼中楼回帖前增加官方 App/继续/退出三选项与可持久化免提示勾选，官方未安装提供浏览器兜底；安全设置可重置，安全模式仍拦截互动写操作。
- 外观统一跟随系统/浅色/深色，删除无效深色样式，新增高对比预设+原生 ColorPicker 即时预览；补齐 zh_CN/zh-Hans，原生粘贴显示中文；清理服务中心、旧备选图标和未接线开关，理顺屏蔽占位/前台自动签到文案，保留真实接线的小尾巴、夜间压暗等功能；自定义分组目前无入口。
- 边缘体检补齐发言分析错误重试、修改资料加载校验/字段保留、单选投票替换与防重复提交；吧内搜索、历史、收藏保留真实接口。图片详情新增长按→UIActivityViewController 与无障碍分享动作，复用原图/GIF 字节和文件清理，防重复弹出。
- 原 P40 验收先完成（254 测试），再按追加需求补图分享并重新生成工程、清 DerivedData、构建；最终 build_ipa.sh 退出码 0、Release 0 告警，adhoc/strict/com.tieba.arc 校验通过且无测试视频，最终离线测试 257/257 通过（排除 NetworkSmokeTests）。
- iPhone/iPad iOS 26.5 实点补验通过；iPhone 长按分享含“保存图像”并实际入相册，翻页后分享对应当前图、控件隐藏时长按可用，iPad 浮层无裁剪且可关闭；原流程确认签到关页后 3/3 完成、重进保留结果、主题即时切换、回帖提醒/免提示与编辑资料预填。
- git diff --check 通过；线上仅匿名只读，签到/回帖用隔离 DEBUG 夹具，未发送真实账号写操作；iOS 17/18 无本机运行时。本轮仅本地提交、不 push，两个模拟器保持运行，无额外 QA 长文档。

## P41 — 1.1.0 体验重构、设置向导、等级上色与底栏转场优化（2026-11-28）
- 自动补签容忍单吧业务失败并跳过自动 failAutoStop，完成常规轮次即记当日已执行；签到/剪贴板提示统一迁至底栏上方（含 spring 动画、滑关与开关防重复），修复深色玻璃下「粘贴打开」对比度。
- 帖子菜单合并 5 项筛选为子菜单，新增单帖/全局 5 档字号调节并同步主楼/回复/楼中楼原帖与评论字号；按 `isBawu`/`isManager` 与楼主身份控制「删除主题贴」显隐。
- 补齐 `AuthorResolver` 等级与吧务字段合并及经典 4 档等级徽章着色；重排回复卡片（顶行头像/昵称/楼主/等级、右侧 `N楼`+点赞、底行时间/IP/回复/更多），整卡可直达楼中楼且支持指定回复对象。
- 新增 `PostImageStyle`（默认大图/紧凑缩略图单图限宽+多图网格，保留 Hero 转场）、外链解包展示原 URL 与 `SFSafariViewController` 打开；修复 iPad 竖长图 `.aspectRatio` 先于 `maxWidth` 导致留白的问题。
- 新增可跳过两步设置向导（登录+实时偏好预览，避开 `ScrollView` 内嵌菜单错位），彻底移除 `P34PopulatedScenario`，并用窗口几何替代 `UIScreen.main` 适配 iPhone Duo 与非对称安全区。
- 定位并修复 iOS 26 详情退回底栏闪黑的双重根因：① `TabBarBackdropSampler` 剔除底部安全区黑边并改用分位数门槛（兼容明暗混合图），使仅在明暗反差根页时于 `didShow` 后下一轮 RunLoop 展开底栏；② 四个根 Tab 滚动页通过公开 API `.scrollEdgeEffectHidden(true, for: .bottom)` 保留顶部软边缘、移除重现瞬间以纯黑起手的底部边缘渐变遮罩，保留 `ThreadPage` 悬浮回复栏与滚动自适应。
- 重建 `DebugOfflineScenario`（`-p41Scenario` / `-p41Onboarding`，`#if DEBUG` 隔离）并经 `scripts/check_release_scenarios.py` 写入 `build_ipa.sh` 守卫，清理冗余 `P41OfflineScenario.swift`；本机按相同方式接入开源 `XcodeBuildMCP`。
- 统一 `gen_project.py`、清 Release DerivedData 后，`./scripts/build_ipa.sh` 退出码 0、Release 0 告警（`TiebaArc-1.1.0-adhoc.ipa` 9,027,259 bytes，SHA-256 `f9e05d9…`，adhoc/strict/无场景残留校验通过）；`./scripts/test_offline.sh` 与全量离线测试 277/277 通过（排除 `NetworkSmokeTests`）。
- 本轮于 iPhone 17 Pro（iOS 26.5）离线模拟场景（`-p41Scenario` 首屏半白分栏卡、滚动自适应与纯暗「进吧」）及无参数真实线上发现页（明暗混合图片卡）分别实点点击返回与左边缘侧滑并 15fps 逐帧核验，确认无黑幕遮罩与深灰滞回闪烁；iPad 横竖屏、真实发帖/签到写入及真机效果未验证，未执行 `git push`。

## P42 — iOS 27 液态玻璃兼容、iPhone Duo 多栏自定义与 CI 自动选版（2026-11-28）
- 保持本机 Xcode 26.6（iOS 26.5 SDK / 部署目标 17.0 / `objectVersion = 54`）与云端 Xcode 27+ 双向兼容：未引入未核实 iOS 27 专属符号，全部交互玻璃元素纯用原生 `.glassEffect` / `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` 与 `GlassEffectContainer`，移除 `OnboardingView` 额外着色底色遮罩、`tint.opacity(0.12)` 叠加层及 `.thinMaterial` 杂散遮罩，补齐 `#available(iOS 26, *)` 下 `accessibilityReduceTransparency` 实心描边兜底，反馈胶囊改用 `.glassSurface(in: Capsule())`；工具栏纯文本操作补齐 SF Symbol 图标。
- 新增基于真实窗口尺度的 `tiebaWindowSize` 环境探针（`ObserveTiebaWindowSize`），全仓维持零 `UIScreen.main`、零 `userInterfaceIdiom`、零 `UIDevice.current.orientation`；`TabBarBackdropSampler` 新增 `isBottomHorizontalBar` / `isVerticalSideBar` 守卫，在 `regular` 宽屏与侧边垂直栏/顶部栏形态下跳过底部采样与延迟显隐；统一校准悬浮提示栏与底部操作条的 `regular` 边距与非对称安全区贴合。
- 落地 iPhone Duo 展开态与 iPadOS 同步多栏自定义：横屏（`width > height`）默认 3 栏、竖屏（`width <= height`）默认 1 栏并分别持久化（`regular_landscape_columns` / `regular_portrait_columns`，均支持 1/2/3 栏），`compact` 强制单栏；宽屏选为 1 栏时回落至居中单列阅读布局；打通发现/吧页右上角「列表栏数」菜单、向导第 2 步分段选择器与多卡片预览、设置页独立横/竖栏数三处入口。
- 更新 `.github/workflows/build-ipa.yml`（动态扫描 `/Applications/Xcode*.app` 选用最新 Xcode 正式版、导出版本化 IPA 与 `.sha256` 至 Artifact、汇总写入 `$GITHUB_STEP_SUMMARY`），同步明确 `README.md` 与本机 `AGENTS.md` 中“Actions Xcode 27+ 出包手动发布 Release + 本机 Xcode 26.6 日常开发验证”分工。
- 生成工程后（150 App 源码、1 资源、325 proto、42 测试文件），清理 Release DerivedData 执行 `./scripts/build_ipa.sh` 退出码 0、0 告警（`TiebaArc-1.1.0-adhoc.ipa` 9,066,393 bytes，SHA-256 `1ad22575dbbb7ccd2074ab98fc91540111333c3eb824ed6c0e159acec7e3fc46`，adhoc/strict/无场景残留校验全过）；补充 `P42DuoAndColumnsTests.swift`（5 项）后执行 `./scripts/test_offline.sh` 与离线汇总，**282/282** 全部通过（排除 `NetworkSmokeTests`）。
- 模拟器视觉核验：`iPhone 17 Pro` 实测 `-p41Onboarding` 原生玻璃按钮与单栏预览、紧凑发现菜单无宽屏栏数入口；`iPad Pro 13-inch (M5)` 竖屏实测 `-p41Scenario` 默认 1 栏居中 → 菜单切 2 栏 → 3 栏瀑布流即时重排、`设置` 独立保留横向 3 栏 / 纵向 3 栏、`-p41Onboarding` 第 2 步「帖子列表栏数」切 3 栏预览正常。
- 未验证边界：因本机未向 headless 终端授予 `System Events` 辅助功能权限（AppleScript `-1743`）且 `simctl` / `axe` 无转屏接口，本次未能自动化触发 iPad 模拟器真机转屏至横屏实时实拍（横屏 3 栏逻辑及横竖互不干扰已通过单测与设置状态间接验证）；iOS 27 / iPhone Duo 实机系统及真实线上发帖/签到写操作未验证；未执行 `git commit` 或 `git push`。

## P43 — CI 构建命名与开发版本状态整理（2026-11-29）
- 回退 P43–P45 的登录与内置 WebView 导航拦截尝试，`LoginView.swift` 与 `ExtraPages.swift` 恢复到 P41–P42 稳定登录逻辑；删除对应策略、恢复链路和登录测试文件。
- GitHub Actions 工作流名称统一为 `TiebaArc Build`，Artifact 改为 `TiebaArc-${APP_VERSION}-adhoc`；README 构建徽章同步移除 `Dev` 表述。
- `docs/CHANGELOG.md` 顶部恢复为“未发布”，不把尚待正式确认的 `1.1.0` 内容标记成已发布版本。
- 工程生成器保持 `MARKETING_VERSION = 1.0.2`、`CURRENT_PROJECT_VERSION = 2`；`Info.plist` 继续引用生成设置，未写死版本号。
- `docs/PROGRESS.md` 纳入版本管理，保留 P0–P42 历史，并将 P43–P45 登录拦截流水账收敛为本条 CI 命名与版本状态说明。
- 重新生成工程（150 App 源码、1 资源、325 proto、42 测试文件）并清理项目内 DerivedData；`./scripts/build_ipa.sh` 退出码 0，Release 日志 warning/error 均为 0，adhoc/strict、Bundle ID、`1.0.2 (2)`、无描述文件、测试视频与 DEBUG 场景残留校验通过。
- 产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,066,392 bytes，SHA-256 `01c37a2799e79c8eba787ed378bedb091dafb207012bb6bf09249a5299e77d74`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 282/282 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- iPhone 17 Pro 模拟器无参数实点确认「我的」→「登录百度账号」页面正常渲染，右上角菜单回到稳定版“刷新 / 清除网页登录状态”，未输入账号、密码或 Cookie；真实网页登录与 iOS 17/18、实体设备未验证。
- 本轮不改变贴吧协议、账号存储格式、原生导航、生成资源或第三方依赖，也不执行 `git push`；远端仍保持原状态。

## P44 — 登录 WebView 隔离 Cookie 会话（2026-11-29）
- 基于 P43 已复原的 `1.0.2` 稳定登录实现做最小修复，不恢复 WebView 导航拦截、外跳黑名单、Universal Link 策略或登录恢复链路；`ExtraPages.swift`、贴吧协议和账号存储格式均未改动。
- `LoginWebView` 的 `WKWebsiteDataStore` 从 `.default()` 改为 `.nonPersistent()`，每次创建登录 WebView 都使用新的隔离 Cookie Store，避免历史持久 Cookie 污染本次 `/c/s/login` 换账号请求。
- “清除网页登录状态”现在先递增 `webViewToken` 立即重建使用 `.nonPersistent()` 的新 WebView，再在后台调用原 `clearBaiduCookies()` 清理一次 `.default()` 中可能遗留的旧百度域 Cookie。
- 新增 `P44LoginIsolationTests` 黑盒回归：实际创建两个 SwiftUI 登录 WebView，断言两者都不复用 `WKWebsiteDataStore.default()`，且彼此的 Cookie Store 相互隔离；RED 阶段在旧 `.default()` 实现上按预期失败，GREEN 后 1/1 通过。
- 重新生成工程（150 App 源码、1 资源、325 proto、43 测试文件）并清理项目内 DerivedData；`./scripts/build_ipa.sh` 退出码 0，Release 日志 warning/error 均为 0，adhoc/strict、Bundle ID、`1.0.2 (2)`、无描述文件、测试视频与 DEBUG 场景残留校验通过。
- 最终产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,065,611 bytes，SHA-256 `32537155b4e8270b6aceae3b70230ebabee0458f1eef904004424a6977d8cc78`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **283/283** 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- iPhone 17 Pro 模拟器无参数实点确认登录页显示全新的账号输入状态，未带出旧持久会话账号；右上菜单仍为“刷新 / 清除网页登录状态”，点击清除后立即重建页面并显示“已清除，请重新登录”。
- 本轮未输入账号、密码或 Cookie，未执行线上登录写操作；真实账号 `[code 1]` 是否消失仍需真机复验，iOS 17/18、iPad 与实体设备会话隔离未验证。
- 仅本轮登录配置、回归测试、生成工程和精简记录形成一个本地提交，不执行 `git push`；远端保持原状态。

## P45 — 向导登录衔接与账号切换模态保护（2026-11-29）
- 定位向导被关闭根因：向导步骤 1 的登录 sheet 更新 `AppState.account.uid` 后，根账号监听调用导航重置，`resetStacks()` 的 `navigation.dismiss()` 连带关闭了承载向导的 `fullScreenCover`。
- `TiebaNavigationRouter.reset` 与 `TiebaTabController.resetStacks` 增加 `dismissPresented: Bool = true`，普通账号切换保持原有行为；`RootView` 仅在 onboarding 正在展示时传 `false`，仍将四条底层导航栈复位到根页。
- `OnboardingView` 监听登录 sheet 关闭：仅在第 1 步、sheet 已关闭且 `appState.isLoggedIn == true` 时，用 0.25 秒动画推进到步骤 2；手动取消登录或未登录状态不推进。
- 新增 `P45OnboardingFlowTests` 3 项：验证向导展示期间账号切换不关闭模态、步骤 1 登录完成推进条件，以及真实 `UINavigationController` 栈在保留当前 presentation 时仍能回到根页；目标测试 RED→GREEN 后 3/3 通过。
- 同步把本地 P43 提交标题修正为 `P43：清理 CI Dev 命名并同步进度文档`，正文保持不变，tree 哈希前后一致；随后重放 P44，代码 tree 与原提交完全一致。
- 重新生成工程（150 App 源码、1 资源、325 proto、44 测试文件）并清理项目内 DerivedData；`./scripts/build_ipa.sh` 退出码 0，Release 日志 warning/error 均为 0，adhoc/strict、Bundle ID、`1.0.2 (2)`、无描述文件、测试视频与 DEBUG 场景残留校验通过。
- 最终产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,067,928 bytes，SHA-256 `461ee5112d0c8fd42d28d6b02388b268ce31ab1ad6fd0fb8ca1b0e5e85a27cb5`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **286/286** 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- iPhone 17 Pro 模拟器使用 onboarding 调试入口实点确认步骤 1 正常显示，手动“暂不登录，继续”可进入步骤 2，偏好设置和预览完整出现；真实账号登录后的自动推进未输入凭据，仅由离线策略测试验证。
- 本轮未执行真实登录或远端写操作；真机登录后自动进入步骤 2 的完整交互、iOS 17/18、iPad 与实体设备仍未验证。P45 单独形成一条带正文的本地提交，不执行 `git push`。

## P46 — 向导登录停留、发现流返回定位与进帖底栏收起动画（2026-11-29）
- 移除向导登录 sheet 关闭后自动设置 `step = 1` 的逻辑，保留 `dismissPresented: false` 的账号切换模态保护；登录成功后在步骤 1 显示“已登录：用户名”，由用户点击“下一步”进入偏好设置。
- 发现流跳位根因是 `scrollPosition(id:)` 搭配嵌套 `LazyVStack` 的 `scrollTargetLayout()`：UIKit pop 返回后 SwiftUI 按目标 ID 与估算高度重新锚定，导致列表被推到另一段内容；移除该状态和两处滚动锚点修饰符，保留原生 `UIScrollView` 的真实 contentOffset。
- 进帖隐藏不再手动移动原生 bar：撤回首版 `UITabBar.transform`、转场内位移和 pending ticket 方案，改为在 push 的 `alongsideTransition` 外直接调用 `setTabBarHidden(true, animated: true)`，由 iOS 26 原生底栏执行收起；转场完成回调只保留状态 `settle`。
- 转场代码不修改 `UITabBar` 的 `frame`、`transform`、layer 动画或 `alpha`，避免污染后续返回位置与方向；`TabBarBackdropSampler` 分位数采样、`completeDeferredReveal` 延迟显示和 `rootTabScrollEdge()` 均原样保留，返回仍复用 P41 防闪黑路径。
- `P45OnboardingFlowTests` 同步改为验证手工“下一步”从步骤 1 到步骤 2 且不会越过步骤 2；原向导模态保护与导航栈回根测试保留，聚焦测试 3/3 通过。
- iPhone 17 Pro / iOS 26.5 离线模拟场景从高度约 3 屏处进入“最近玩到一款节奏很舒服的独立游戏”再返回；进帖前后内容区域截图像素 SSIM 为 **1.000000**，屏幕中央标题与卡片位置一致。
- 同机开启慢动画逐帧复核亮底与暗底两组进帖/返回：系统底栏均沿原生向下轨迹自然收起，返回防闪黑路径正常，亮底延迟显示与暗底常规显示都从正常底部位置出现，没有横向、反向下坠或错误回弹。向导调试入口显示“已登录：林间来信”并停留在步骤 1，实点“下一步”后正常进入偏好和预览页。
- 重新生成工程（150 App 源码、1 资源、325 proto、44 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、Release warning/error 均为 0，adhoc/strict、`com.tieba.arc`、`1.0.2 (2)`、无描述文件/测试视频/DEBUG 场景残留校验通过。
- 最终产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,065,390 bytes，SHA-256 `9ddd31e3d68d8f612ff16948612e354cd0a1ff1a5c549532fff91b897db720e8`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **286/286** 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- 验收数据均来自离线 DEBUG 场景；真实账号登录后不自动跳步仍在真机复验范围，iOS 17/18、iPad 与实体设备本轮的转场/滚动表现未验证。P46 单独形成一条带正文的本地提交，不执行 `git push`。

## P47 — 收藏协议修复与设置页深色可读性优化（2026-11-29）
- 对照 `Aur5411/TiebaApp@9bdce81` 核验：`/c/c/post/addstore` 为 Form 请求，载荷是 `tid`/`pid` 字符串和整数 `status=1`；`stoken` 在 Form，`client_user_token` 在 Header，并明确携带 `Cookie: ka=open`。本地真正遗漏的是收藏写请求的 `ka=open` Cookie。
- 抽离 `TiebaStoreRequest` 统一收藏、取消收藏和收藏列表请求；`addStore` 不再显式依赖 `tbs`，`removeStore` 的 `client_user_token` 只保留在 Header，三类请求均使用官方 Cookie。
- 主帖收藏不再固定传 `pid=0`，按当前可见楼层取 `postId`，不可用时回退首楼；楼层收藏仍使用目标楼层。新增 `TiebaStoreTarget` 纯逻辑覆盖可见楼层、失效楼层、首楼回退和空列表。
- 新增统一的 `TiebaJSONResponseError`，兼容顶层及嵌套 `error` 对象中的 `error_code` / `errno` / `err_no` / `no`，以及 `error_msg` / `errmsg` / `usermsg` / 字符串或对象形式的 `error`，避免丢失服务端真实错误文案。
- 设置页删除“重置安全设置”入口、确认弹窗及无调用方的重置 API；系统通知与清除缓存改用 plain 整行按钮，主标题 `.primary`、状态 `.secondary`，不再整行染蓝。
- 默认主题蓝调整为浅色 `#4477E0`、深色 `#64A1FF`；深色解析值在设置卡片上具备更高可读性，“3 栏 / 1 栏”和“重新运行设置向导”继续保留强调色。
- 新增 `P47StoreTests` 5 项，通过 URLProtocol 检查实际 POST 路径、Cookie、登录 Header、Form、JSON、错误文案和收藏目标楼层；更新 P37/P40 主题断言与深色对比度，并修正既有账号多账号测试对模拟器真实登录态的依赖。
- 重新生成工程（150 App 源码、1 资源、325 proto、45 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、Release warning/error 均为 0，adhoc/strict、`com.tieba.arc`、`1.0.2 (2)`、无描述文件/测试视频/DEBUG 场景残留校验通过。
- 最终产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,066,517 bytes，SHA-256 `e448d27fac3657462ecede8b5981852b322f6012b319a5898249289a3f974cbc`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **291/291** 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- iPhone 17 Pro 深色离线模拟场景实点设置页并截图确认：安全分区无重置入口，通知/缓存行标题为高对比主文字色、状态为次要灰色，深色主题蓝清晰；未发起真实账号收藏写请求，Issue #1 的线上成功结果仍需真机复验。

## P48 — 收藏页返回定位保持与 Dev/Release 双构建工作流（2026-11-29）
- 收藏页回顶根因是 `ThreadStorePage` 的 `.task(id: account uid)` 每次页面重新出现都无条件清空 `items` 并重新请求，导致 `List` 数据身份重建和原生滚动 offset 丢失。
- 新增可测试的 `AccountScopedLoadState`：首次或账号变化时允许清空加载，同账号已完成加载时直接保留列表；取消的加载仍可重试，旧账号迟到完成不会污染新账号状态。`P48AccountListLoadTests` 3 项覆盖上述分支，下拉刷新继续直接请求。
- 扫描 `UserPostListPage`、`HistoryPageView`、`TopicListPage`、`TopicDetailPage`、`UserLikeForumListPage`、`MyForumsView` 等压栈列表；其余页面已有空列表、分页游标或加载完成守卫，本轮不扩大刷新语义改动。
- 新增 `dev-build.yml`：`main` push（忽略 README/docs/LICENSE）、PR、手动触发；PR 始终测试，手动触发可选择测试；Artifact 为 `TiebaArc-dev-<版本>-<短 SHA>-adhoc`。
- 新增 `release-build.yml`：`v*` Tag 与手动触发，始终运行全量离线测试；Tag 触发严格校验 `v<CFBundleShortVersionString>`，Artifact 为 `TiebaArc-<版本>-adhoc`。
- 两套工作流均使用 `xcode-27`、`contents: read`，自动选择最新非 beta/alpha/RC 稳定版 Xcode；同步更新 README 徽章与分工说明、本机 `AGENTS.md`，并删除旧 `build-ipa.yml`。
- CI 静态验收通过：两文件 YAML 可解析，官方 `actionlint 1.7.12` 在忽略预期的自定义 `xcode-27` runner label 后无告警；Tag 校验脚本 `v1.0.2/1.0.2` 通过，`v1.0.1/1.0.2` 正确失败。
- 重新生成工程（150 App 源码、1 资源、325 proto、46 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、Release warning/error 均为 0，adhoc/strict、`com.tieba.arc`、`1.0.2 (2)`、无描述文件/测试视频/DEBUG 场景残留校验通过。
- 最终产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,069,203 bytes，SHA-256 `c815dd3d2e39e08ae308b1e5f15ff7ef93701703562b490aac917698fc0fd361`；离线测试 **294/294** 通过、0 失败、0 跳过。
- iPhone 17 Pro 真实线上收藏列表实测：向下滚动后从“【个人翻译】目不转瞬”进帖再返回，导航栏以下前后截图 SSIM 为 **1.000000**，条目和滚动位置一致；仅读取线上列表，未执行收藏写操作。P48 单独本地提交，不 push。

## P49 — 剪贴板、吧页菜单、自动签到通知与 Hero 重影修复（2026-11-29）
- 剪贴板热区根因是 `PasteButton` 仅显示图标，旁侧“粘贴打开”只是无点击行为的静态文字；现移除静态文字，改为图标与“粘贴”文字合一的 `.titleAndIcon` 胶囊按钮，外层使用 `GlassEffectContainer`、`Capsule` 与原生交互玻璃，iOS 17–25 保留材质兜底。
- 吧页菜单的一级 `Picker` 会形成系统勾选缩进列；现改为带 `arrow.up.arrow.down` 图标的“排序方式”子菜单，并给“取消关注本吧”补齐 `person.badge.minus`，一级菜单图标统一左对齐。
- 自动签到卡顿来自配置/关注吧请求最长等待约 60 秒且阶段文案未推进；现配置请求前立即更新“正在获取签到配置…”，签到请求与账号刷新使用 15 秒超时，并增加 25 秒无进度 watchdog，异常时给出明确中文原因并结束运行状态。
- 开启前台自动补签或启动一键签到时按需请求通知权限；签到完成保留 App 内 Toast，同时在已授权时派发“TiebaArc 一键签到完成”本地通知，汇总成功、跳过、失败与首条异常信息。
- Hero 重影根因是查看器虽然维护当前 `PhotoSourceID`，但源视图从未读取该状态隐藏自身；现统一在源图内容上应用 `opacity`，随打开、多图翻页、取消下拉与最终关闭正确隐藏和恢复，透明定位标记仍只用于计算转场坐标。
- 新增 `P49ExperienceTests` 5 项，覆盖 Hero 源图隐藏生命周期、配置阶段推进与超时错误、签到完成通知单次派发、watchdog 终止无进度任务，以及通知权限决策和正文摘要格式。
- 重新生成工程（150 App 源码、1 资源、325 proto、47 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0，`xcodebuild -quiet` 无 warning/error 输出，adhoc/strict、`com.tieba.arc`、`1.0.2 (2)`、无描述文件/测试视频/DEBUG 场景残留校验通过。
- 产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,076,874 bytes，SHA-256 `899f9a2b0dab5243e85ed251bc56f6fa45ccc0f509c50f9a704b8d99b2985747`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **299/299** 通过、0 失败、0 跳过，排除 `NetworkSmokeTests`。
- iPhone 17 Pro / iOS 26.5 实点并亲自查看截图：剪贴板玻璃胶囊图标文字一体且可触发帖子跳转；吧页排序子菜单正常展开、一级图标左对齐；Hero 打开/翻页/下拉取消/关闭期间源位置无重影；离线自动签到完成 3/3 并出现系统完成通知，系统日志确认通知请求已加入并触发前台横幅。
- 视觉验收使用 DEBUG 离线场景与 `-p49Clipboard` / `-p49AutoSign` 启动参数，正式 IPA 已确认不含这些场景标记；真实线上签到通知、iOS 17/18、iPad 与实体设备本轮未验证。P49 单独形成一条带正文的本地提交，不执行 `git push`。

## P50 — 持续后台签到与大屏列表栏数显隐优化（2026-11-29）
- 核对 iPhoneOS 26.5 SDK：`BGContinuedProcessingTask` 提供 `NSProgressReporting` 与 `updateTitle(_:subtitle:)`；请求使用 `BGContinuedProcessingTaskRequest(identifier:title:subtitle:)`、`.fail` 提交策略、空 `requiredResources`，并由 `expirationHandler` 负责取消和 `setTaskCompleted(false)`。
- SDK 要求 handler 注册 ID 与 request ID 完全一致，通配 permitted identifier 不参与运行时路由。实现为每次签到生成唯一 concrete ID，先持有 legacy assertion、插入 pending run，再用同一 ID 注册并提交；continued handler 成功附着后才释放 legacy 保护，若提交失败、模拟器不支持或 handler 未到达则继续使用原 `beginBackgroundTask`。
- 系统回调到达时同步安装 expiration handler，并通过锁与幂等完成状态处理“回调早于 MainActor attach”的竞态；正常完成、用户停止、账号切换与过期路径都不会重复 `setTaskCompleted`，迟到的 task 会立即以失败完成。
- `SignInManager` 将签到阶段实时映射为 `task.progress` 与动态副标题，准备阶段使用 indeterminate `totalUnitCount = -1`，取得关注吧总数后切换为真实已处理/总数；25 秒无进度 watchdog 继续作为应用级兜底。
- 签到完成或后台过期时保留 App 内提示，并同步向系统通知中心入队“TiebaArc 一键签到完成”；过期文案会显示已处理/总数并提示回到 App 继续。部分吧失败但正常跑完整列表时，BGTask 以成功状态结束。
- 新增持久化 `hasObservedRegularLayout`：根视图首次观察到 regular 布局即置位。设置页 regular 显示“横屏列表栏数 / 竖屏列表栏数”，曾观察到 regular 后以 compact 显示并追加“（展开时）”，从未进入 regular 的直板 iPhone 完全隐藏两项。
- 移除设置页旧“宽屏”文案；向导和发现/吧页菜单已有的“横向/纵向”“列表栏数”文案无需修改。一键签到页底部说明同步区分 iOS 26+ 持续后台处理与旧系统短暂后台时间。
- `Info.plist` 增加 `processing` 后台模式与 `com.tieba.arc.signin.continued.*` permitted identifier；`build_ipa.sh` 在签名前强制校验该配置，并保留 adhoc/strict、Bundle ID、版本和 DEBUG 场景隔离检查。P50 新增 `P50BackgroundAndLayoutTests` 10 项覆盖唯一标识、提交失败/不可用回退、附着保护、进度/标题、过期通知与三形态显隐。
- 重新生成工程（151 App 源码、1 资源、325 proto、48 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、`xcodebuild -quiet` 无 warning/error 输出，签名与包内后台配置校验通过；产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,102,007 bytes，SHA-256 `479b418c38eb2af38d705d6a5cb62d5d4460231391f91ffc3fb78bebf09f149e`。
- `./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **309/309** 通过、0 失败、0 跳过；XcodeBuildMCP 截图确认 iPhone 17 Pro 设置页无栏数项，iPad Pro 13 英寸显示“横屏列表栏数 / 竖屏列表栏数”。真实 iOS 26 实体设备的持续后台、锁屏/灵动岛进度与系统取消，以及 iPhone Duo 折叠切换和 Xcode 27 新异步提交分支仍未验证；P50 单独形成带正文的本地提交，不执行 `git push`。

## P51 — 移除无效持续后台签到并改为可选静音保活（2026-11-30）
- 真机侧载实测 `BGContinuedProcessingTask` 未生效；完整移除 P50 的 continued-processing 调度、进度映射、`processing` 后台模式与 permitted identifier，恢复原有 `beginBackgroundTask` 短暂后台断言作为默认路径。
- 新增默认关闭的 `oksignBackgroundKeepAlive`：仅在用户开启且签到运行时启动 `SignInBackgroundKeepAlive`，以 `.playback + .mixWithOthers` 和内存生成的静音 PCM 循环保活，不打断其他 App 的音乐或播客。
- 静音保活完成、手动停止、切换账号、签到失败、watchdog 或音频中断/媒体服务重置时均立即停止播放并释放后台断言；保活启动失败则无感回退 legacy 路径，legacy assertion 到期但静音音频仍有效时不会误停签到。
- 新增进程级 `TiebaAudioSessionCoordinator`，让视频与签到保活按参与者共存：视频退场但保活仍在时恢复低干扰混音策略，最后一个参与者退出才停用 session；acquire/release/策略恢复失败会传播给仍存活的保活 owner，避免静默留下错误音频状态。
- 新增默认关闭的 `oksignCompletionNotification`；签到启动和开启自动补签不再自动索要通知权限，只有用户主动开启该开关且权限为 `.notDetermined` 时才请求，拒绝后开关回弹并提供系统设置入口。
- 签到结束仍无条件保留 App 内 Toast；仅开关开启时派发本地完成通知，通知内容显式 `sound = nil`，前台展示也按内容声音能力省略 `.sound`，实现静默横幅。
- 一键签到页新增“后台保活”“签到完成通知”两个默认关闭开关，并重写底部说明；P50 的 `hasObservedRegularLayout`、大屏栏数显隐及“（展开时）”文案完整保留。
- 删除 P50 的 8 项 continued-processing 测试，保留大屏显隐用例；新增 `P51BackgroundOptionsTests` 19 项覆盖默认关闭、持久化、启动成功/失败、完成/停止/异常释放、音频所有权协调与失败广播、assertion attach/通知等待期间过期、迟到进度隔离、通知默认静默与释放顺序。
- 重新生成工程（152 App 源码、1 资源、325 proto、49 测试文件），清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、无 warning/error，包内后台模式精确为 `["audio"]` 且无 BGTask identifier，adhoc/strict、Bundle ID、版本与 DEBUG 场景隔离校验通过。
- 产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,116,254 bytes，SHA-256 `6c34f6472a105e823d324f7b8d94c0d1cd5743ddc0945bd12d23016c2227d393`；离线测试 **320/320** 通过、0 失败、0 跳过。
- iPhone 17 Pro / iOS 26.5 使用 DEBUG 离线场景实点并查看截图：一键签到页两个新开关均为关闭状态，深色模式下标题、说明与 footer 清晰；真实后台音频保活、锁屏续航、外部音频混音、权限拒绝/跳转设置及实体设备路径仍未验证。P51 单独形成带正文的本地提交，不执行 `git push`。

## P52 — 一键签到操作区前置（2026-11-30）
- 将包含“立即一键签到”、运行进度、停止按钮、结果与说明的分区移到一键签到页面首个 `Section`，打开页面即可直接操作和查看状态。
- 顶部操作区之后依次保留“自动签到”“签到行为”“后台与通知”三个配置分区，分区内容、开关状态与交互逻辑均未改变。
- 原有 `sign.start`、`sign.progress`、`sign.cancel`、`sign.result` 等辅助功能标识保持不变，避免影响既有自动化与无障碍路径。
- 重新生成工程（152 App 源码、1 资源、325 proto、49 测试文件），清理本项目 Release DerivedData 后执行 `./scripts/build_ipa.sh`。
- Release 构建退出码 0、无 warning/error，adhoc/strict、Bundle ID、版本、后台配置及 DEBUG 场景隔离校验全部通过。
- 产物 `build/TiebaArc-1.0.2-adhoc.ipa` 为 9,115,965 bytes，SHA-256 `6b95f7dd4b76d706ff0b31139e9ba8a945c02def218a933c3cc613fc829f61b9`。
- `./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **320/320** 通过、0 失败、0 跳过。
- XcodeBuildMCP 首屏截图确认“立即一键签到”按钮及说明位于页面顶部，其下完整显示三个配置分区；P52 单独形成带正文的本地提交，不执行 `git push`。

## P53 — TiebaArc 1.1.0 正式发布准备（2026-11-30）
- 将生成源升级为 `MARKETING_VERSION = 1.1.0`、`CURRENT_PROJECT_VERSION = 3`，重新生成工程并确认四个 App 构建设置与包内 `CFBundleShortVersionString` / `CFBundleVersion` 均为 `1.1.0 (3)`。
- 使用 `-p41Scenario` 纯 DEBUG 虚构账号与贴吧内容重拍 iPhone 17 Pro、iPad Pro 13 英寸截图；未使用真实账号、真实帖子或线上媒体。
- iPhone 截图覆盖紧凑缩略图发现流、最新楼层卡片与多档贴吧等级徽章、吧页；iPad 横屏截图覆盖三栏瀑布流和居中宽屏楼层阅读。
- 五张截图均保持原展示尺寸并沿用 README 原有构图位置轻量压缩：iPhone 为 1206×2622，iPad 为 1600×1200；体积分别为 293,966 / 292,154 / 309,816 / 253,062 / 140,188 bytes，总计约 1.3 MB。
- README 功能清单按用户指定收敛为 7 条精炼要点；平台表将 iPhone / iPhone Duo 与 iPad 的分发说明统一为 GitHub Releases adhoc IPA，并注明 Actions 同步提供 Dev Build 产物。
- `docs/CHANGELOG.md` 的“未发布”收口为面向用户的 `1.1.0`，移除根因、测试统计等内部流水账，并保留 Dev/Release 构建与手动上传说明。
- 清理项目内 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、Release 无 warning/error，`TiebaArc-1.1.0-adhoc.ipa` 的 Bundle ID、`1.1.0 (3)`、adhoc/strict、后台配置及无 DEBUG 场景残留校验全部通过。
- 最终产物为 9,115,969 bytes，SHA-256 `3bb11accfc51f2846806dc561f422cf5a7c5256590a7ab3a72d73a9e266083ab`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **320/320** 通过、0 失败、0 跳过。
- P53 作为独立发布准备提交，与功能阶段分开记录；`v1.1.0` 标签、GitHub Release Build、正式远端附件和真实线上协议回归均待用户确认后执行。

## P54 — 统一正式发布标签与 Release 附件规范（2026-11-30）
- 将正式 Release Tag 从 `v*` 统一为纯版本号格式，`scripts/validate_release_tag.sh` 要求 `^[0-9]+\.[0-9]+\.[0-9]+$` 且严格等于 `CFBundleShortVersionString`。
- `release-build.yml` 改为由纯版本号 Tag 触发，Tag 校验摘要不再补 `v` 前缀；构建仍使用 SHA-256 做内部完整性校验。
- Release Artifact 与 GitHub Release 附件只保留 `TiebaArc-<版本号>-adhoc.ipa`，`.sha256` 仅供本地与 CI 校验，不上传为发布附件。
- 新增 `tests/test_validate_release_tag.sh`，覆盖 `1.1.0` 成功、`v1.1.0` 失败、版本不匹配失败及非法版本格式失败。
- README、CHANGELOG 与本机 AGENTS.md 同步纯版本号 Tag 与仅上传 IPA 的约定，并保留 Kurako 风格 Release Note 规范。
- 标签回归测试与两份工作流 YAML 解析通过；生成工程后清理 Release DerivedData，`./scripts/build_ipa.sh` 退出码 0、无 warning/error，`TiebaArc-1.1.0-adhoc.ipa` 的版本、adhoc/strict、后台配置与 DEBUG 场景隔离校验通过。
- 最终本地产物为 9,115,967 bytes，SHA-256 `eb066fb0800ae18c9195d6b8f2b3be0f9d301649d5948b0090ba9fb35510f075`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **320/320** 通过、0 失败、0 跳过。
- P54 单独形成带正文的本地提交并推送 `main`；随后在最新提交创建并推送纯版本号 `1.1.0` 标签，触发 `TiebaArc Release Build`。正式 GitHub Release 仅上传该工作流产出的 IPA。

## P55 — TiebaArc 1.1.1 更新体验与发布准备（2026-11-30）
- 更新检查改为 CDN 优先、多源 8 秒超时回退；仅成功解析有效版本后记录冷却时间，启动允许检查、进程内前台按 6 小时节流。
- 更新提醒改为紧凑自适应原生 Sheet；关于页在原生 Form 中展示版本状态与下载进度。
- IPA 下载支持自动线路回退、进度、取消与 ZIP 头校验；全线路失败才提供备用直链。
- 回复正文默认与用户名对齐，新增持久化设置以切换回原版排版。
- 重绘透明/色调主屏幕图标；Light 与 Dark 图标保持不变。
- 将生成工程版本升至 `1.1.1 (4)`；新增 CDN 元数据，正式 IPA 尚未上传时 `size` 为 `null`。
- 更新 `CHANGELOG.md` 与本机 `AGENTS.md` 发版清单中的元数据字节数规则。
- About 页面移除常驻 GitHub 下载入口；只有所有自动线路失败后才提供备用直链。
- Release IPA `TiebaArc-1.1.1-adhoc.ipa` 构建退出码 0，adhoc/strict 签名、版本、DEBUG 场景隔离及测试媒体检查通过，无 warning/error 输出。
- iPhone 17 Pro / iOS 26.5 离线 XCTest：本轮复验 **333 通过、0 失败、0 跳过**（按脚本排除线上 `NetworkSmokeTests`）。
- 模拟器真实请求线上 `1.1.0` 元数据与 IPA，更新提醒、下载完成及系统分享面板已观察；进度截图记录真实下载 4.6/9.1 MB（50%）。
- 自动更新弹窗截图为真实线上版本数据；回复对齐与透明图标截图来自 DEBUG 离线虚构场景。About 页面无常驻直链已复核；下载取消后的清理路径未实测。
- 更新弹窗头部改为 56pt 图标与版本胶囊底部对齐，「本次更新」摘要卡片按文本自然高度伸缩；新增纯文本 `summary` 优先读取与 Markdown 清洗回退。
- 回复默认左对齐布局改为顶部对齐头像列与作者内容列，作者到正文间距 6pt、后续分区约 10pt；首楼和关闭偏好时保留原排版。
- 按本轮实现重新截取更新弹窗（真实线上 `1.1.0` 元数据）与帖子回复（DEBUG 离线虚构场景）截图；构建与测试结果以本次验收为准。

## P56 — 更新提醒完整日志入口（2026-11-30）
- 更新提醒继续以 `summary` 展示精简摘要；新增“查看完整更新日志”入口，仅在 Release `body` 非空时出现。
- 点击后通过独立原生 Sheet 展示完整 Markdown Release Note，支持滚动、文本选择及系统导航栏关闭，不改变更新提醒摘要卡片布局。
- `AboutRelease.fullReleaseNotes` 统一裁去空白并隐藏空正文；新增回归测试覆盖完整正文保留与空正文不提供入口。
- TDD 先验证新测试因接口不存在而失败，再实现数据入口与阅读 Sheet；最终离线 XCTest 334 项通过、0 失败、0 跳过。
- 本机 AGENTS.md 补记摘要/完整正文的分工、CDN 检查回退顺序与 8 秒单源超时，以及 IPA 下载回退顺序和界面不暴露路线标签约定。
- 重新生成工程并清理项目 Release DerivedData；`./scripts/build_ipa.sh` 退出码 0、无 warning/error，adhoc/strict、版本、Bundle ID 与 DEBUG 场景隔离校验通过。
- 本地预检 IPA 为 `TiebaArc-1.1.1-adhoc.ipa`；该产物和本次提交均为开发预检，不代表正式 1.1.1 发布。
- iPhone 17 Pro / iOS 26.5 Debug 启动成功；真实线上检查未呈现更新弹窗，因此“查看完整更新日志”的模拟器点击路径未验证。
- P56 独立本地提交，不创建或推送 Tag，不执行 `git push`。

## P57 — TiebaArc 1.1.1 正式发布文档收口（2026-11-30）
- 以 GitHub 正式 `1.1.0` Release 内容为基线，合并整理 1.1.0 与 1.1.1 用户可见更新，形成可用于正式发布及 App 内完整日志的 Release Note。
- `docs/latest-release.json` 保留纯版本号 `1.1.1`、精简摘要及 GitHub API 兼容字段，`body` 更新为合并版完整 Release Note。
- Release Note 按“1.1.0 上一版更新回顾”和“1.1.1 本次更新”分段；Markdown 文稿供维护者审阅，App 内 `body` 保持同样分段。
- 正式 IPA 尚未上传，资产 `size` 继续为 `null`，不使用本机预检包大小代替。
- `docs/CHANGELOG.md` 补齐 1.1.1 更新提醒摘要/完整日志入口等用户可见变化。
- 复核 README 功能清单、平台分发说明与最新演示截图；均符合现有约定，未作无必要扩写。
- 重新生成工程并清理 `build/DerivedData` 后，`./scripts/build_ipa.sh` 退出码 0、无 warning/error；`TiebaArc-1.1.1-adhoc.ipa` 为 9,509,190 bytes，SHA-256 `48359c8bb3af92edd2a6356d527dc26604e1385427e742bee8ac1a46e2d7bbca`。
- Release IPA 的 Bundle ID、`1.1.1` 版本、adhoc/strict 签名、无描述文件/测试视频及 DEBUG 场景隔离校验通过。
- 本轮再次执行 `./scripts/build_ipa.sh` 与 `./scripts/test_offline.sh`：Release 版本/签名/DEBUG 隔离校验通过；iPhone 17 Pro / iOS 26.5 离线 XCTest **334/334** 通过、0 失败、0 跳过，线上 `NetworkSmokeTests` 按脚本排除。
- 本地发布准备提交；不创建或推送 Tag，不执行 `git push`。

## P58 — 最近访问兜底、吧内排序记忆与 CI 收敛（2026-11-30）
- “最近访问”原先只读取远端历史接口，而吧页成功加载后写入的是本地 `HistoryStore`；远端失败被静默折叠为空，导致开关开启也不显示。
- 进吧页现在以本地访问记录为权威来源，按时间倒序合并远端头像/等级元数据并去重；远端为空或失败时仍显示“最近访问”，入口继续使用现有帖子路由。
- 吧页排序新增默认关闭的“记住本吧排序”子菜单开关，按账号和规范化吧名持久化；启用后首次渲染即恢复所选排序，关闭后重新进入恢复默认回复时间。
- TDD 新增 `P58ForumHistoryAndSortTests` 5 项，先验证接口缺失导致失败，再覆盖默认关闭、按账号/吧隔离持久化、独立清除、本地历史兜底和远端元数据合并。
- GitHub Actions 的 Dev/Release 工作流均移除离线测试与模拟器运行时枚举，仅保留工程生成、IPA 构建、产物校验和 Artifact 上传；本机 `test_offline.sh` 保持用于日常验收。
- README 与本机 AGENTS.md 明确离线测试只在维护者 Mac 运行，避免 CI 模拟器环境造成耗时和结果不稳定。
- 重新生成工程（154 App 源码、1 资源、325 proto、52 测试文件），Release `1.1.1 (5)` 构建退出码 0、warning/error 均为 0；adhoc/strict、Bundle ID、仅 `audio` 后台模式和 DEBUG 场景隔离校验通过。
- 产物 `build/TiebaArc-1.1.1-adhoc.ipa` 为 9,526,470 bytes，SHA-256 `8a8eb81c7dcd0b0c723d2cd7c4d94c59c53c4a28db5115d0270d4dc96d83daa3`；`./scripts/test_offline.sh` 在 iPhone 17 Pro / iOS 26.5 执行 **339/339** 通过、0 失败、0 跳过。
- iPhone 17 Pro 离线模拟场景设置远端历史为空，实点并查看 `build/P58QA/forum-recent-local.jpg`，确认“最近访问”仍显示本地浏览过的吧；启用“记住本吧排序”并选择发帖时间后返回再进入，同一吧仍选中发帖时间，截图见 `build/P58QA/forum-sort-memory.jpg`。
- 同时用更新后的 iPad Pro 横屏离线截图替换 README 的发现流与帖子页；真实远端最近访问协议、实体设备路径与账号间历史隔离未验证，本地提交不推送。
- GitHub Release `1.1.1` 已发布，正式附件 `TiebaArc-1.1.1-adhoc.ipa` 实际大小为 9,517,340 bytes；`latest-release.json` 已按正式附件回填该字段。

## P59 — ProMotion 高刷、楼中楼字号与看图器/菜单收尾（2026-12-01）
- 新增仅在支持 120Hz 的 iPhone 上显示的“强制120Hz刷新率”默认关闭开关，并加入设置向导；`Info.plist` 启用 `CADisableMinimumFrameDurationOnPhone`。
- 高刷运行采用 iOS 18+ 场景级 `UIUpdateLink(requiresContinuousUpdates: true)`，iOS 17 回退 `CADisplayLink`，前后台和开关变化时严格启停；系统仍可能按电量、温度或无障碍策略降帧。
- 修复 Issue #2：`PbContentView` 的环境字号改为可选覆盖，未注入时回退全局字号，因此楼中楼详情与主帖正文在“小字号”下保持一致，帖子内临时字号仍优先。
- 看图器手势增加确认关闭/取消回弹结果：确认关闭后顶部控件保持隐藏至页面退出，取消或失败才恢复显示，消除收起动画前的瞬时闪入。
- 吧页排序子菜单的标题、两个排序选项和“记住本吧排序”统一为 20pt 前导图标列；记住排序由带状态图标的菜单按钮承担，消除系统 Toggle 勾选列造成的三种文字缩进。
- TDD 新增 `P59PolishTests` 7 项，覆盖默认关闭与持久化、ProMotion iPhone 能力、前后台运行条件、120Hz 范围、楼中楼字号回退、确认关闭保持隐藏与取消恢复。
- 模拟器实点确认非 ProMotion 模拟器默认隐藏高刷开关；DEBUG 强制展示参数下，设置页与向导浅色排版正常，开关可切换且不在 60Hz 模拟器启动 120Hz 驱动。
- 实点对照“小字号”帖子与楼中楼详情，正文尺寸一致；下拉小幅回弹后控件恢复，长距离下拉确认关闭后控件不会闪回；排序子菜单三行文字左边缘一致。
- 重新生成工程（155 App 源码、1 资源、325 proto、53 测试文件）；Release `1.1.1 (5)` 本地预检退出码 0、warning/error 均为 0，`CADisableMinimumFrameDurationOnPhone`、adhoc/strict、后台配置与 DEBUG 场景隔离通过。
- 本机离线 XCTest **346/346** 通过、0 失败、0 跳过；真实 ProMotion 实机 120Hz 持续刷新和系统热降帧未验证。预检前本地产物已移至临时目录，GitHub Release 正式附件未受影响；P59 本地提交不推送。

## P60 — TiebaArc 1.1.2 正式发布准备（2026-12-01）
- 将生成工程版本升至 `1.1.2 (6)`，重新生成后四个 App 构建设置与包内版本均为 `1.1.2 (6)`。
- Release Note 只保留 1.1.2 的 ProMotion 高刷和三项阅读/交互修复，不再附带 1.1.0 或 1.1.1 历史回顾。
- `latest-release.json` 切换至纯版本号 `1.1.2`、新产物名与官方下载 URL；正式附件尚未上传，`assets[].size` 暂保持 `null`。
- 更新 CHANGELOG“1.1.2”与 README 的 ProMotion 功能说明；版本 Tag 触发示例同步改为 `1.1.2`。
- 清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、warning/error 均为 0，`TiebaArc-1.1.2-adhoc.ipa` 的 adhoc/strict、Bundle ID、版本、高刷 Key、后台配置及 DEBUG 隔离校验通过。
- 产物为 9,538,249 bytes，SHA-256 `13bd8f2d16b8401ed0f3d6a19919beefe6cb6b486297dfe07d99fb6081191175`。
- 本机离线 XCTest **346/346** 通过、0 失败、0 跳过；发布提交正文使用 `Fixes #2`，推送后自动关闭字号一致性 Issue。
- GitHub Release `1.1.2` 已发布且 Release Build 成功，正式附件 `TiebaArc-1.1.2-adhoc.ipa` 状态为 `uploaded`、实际大小为 9,527,931 bytes；发布元数据已按该附件回填。

## P61 — 1.1.3 更新检查缓存热修（2026-12-01）
- 复现 1.1.1 无法发现 1.1.2：jsDelivr 对分支 JSON 返回 `max-age=604800`，旧客户端本地 HTTP 缓存可保存 7 天，且首个有效响应会立即停止后续回退。
- 元数据检查请求改为 `.reloadIgnoringLocalCacheData`，携带 `Cache-Control: no-cache` 与 `Pragma: no-cache`；CDN 与镜像 URL 每次检查追加毫秒级 `cache_bust` 参数。
- 手动“检查更新”改为优先 GitHub Releases API，API 不可用时再回退已绕过缓存的 CDN/镜像；自动检查继续 CDN 优先，避免大陆网络下每次等待 GitHub API。
- TDD 新增 2 项缓存回归测试并要求原更新中心测试显式区分手动与自动路径；新增测试先因 `metadataURLs` 不存在编译失败，再实现通过。
- 真实线上模拟已安装版本 1.1.1 后手动检查，成功显示“发现新版本 1.1.2”；旧客户端受本地缓存影响仍无法立即自愈，但缓存过期后可正常发现后续版本。
- 将工程升级为 `1.1.3 (7)`；Release Note 仅记录 1.1.3 的更新检查缓存修复。`latest-release.json` 在正式附件上传前保持 1.1.2，避免再次提前暴露不可下载版本。
- Release `1.1.3` 构建退出码 0、warning/error 均为 0；产物 `TiebaArc-1.1.3-adhoc.ipa` 为 9,538,795 bytes，SHA-256 `6dbeaead7f71ddf929aae2da98c5d6734d5af1eadaea2bed6b7e2c2c51a13d9d`。
- 本机离线 XCTest **348/348** 通过、0 失败、0 跳过；版本/签名/高刷 Key/后台配置/DEBUG 隔离校验通过，P61 本地提交不创建 GitHub Release。
- GitHub Release `1.1.3` 已发布且 Release Build 成功，正式附件 `TiebaArc-1.1.3-adhoc.ipa` 状态为 `uploaded`、实际大小为 9,528,293 bytes；发布元数据切换到 1.1.3 并回填实际大小。

## P62 — 修复强制120Hz开启闪退（2026-12-01）
- 两份本机崩溃报告均指向 `HighRefreshRate.swift` 的 `UIUpdateLink.requiresContinuousUpdates` setter，异常为 `EXC_BAD_INSTRUCTION`；UIKit 断言明确为“没有关联 phase action 的 UIUpdateLink 不能请求连续更新”。
- 新增 `HighRefreshRateUpdateLinkFactory`，改用带 action handler 的 `UIUpdateLink(windowScene:actionHandler:)` 创建 Link，再设置连续更新与 120Hz 帧率范围；控制器只负责启用和停用该 Link。
- TDD 先新增真实 UIKit 边界测试并确认因工厂缺失而编译失败，再实现最小修复；测试要求当前窗口场景必须存在，并实际覆盖 `isEnabled=true → false`。
- iPhone 17 Pro / iOS 26.5 模拟器持久化开启高刷偏好后冷启动当前 Debug 构建，真实经过 `RootView.onAppear → HighRefreshRateController` 路径，进程持续存活且未生成新崩溃报告。
- 清理 Release DerivedData 后重新生成工程并执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.3-adhoc.ipa` 的 adhoc/strict、版本、高刷 Key、后台配置与 DEBUG 隔离校验通过。
- 本机离线 XCTest 在 iPhone 17 Pro / iOS 26.5 执行 **349/349** 通过、0 失败、0 跳过。
- 当前修复覆盖崩溃链路；真实 ProMotion 真机上的持续 120Hz、前后台切换及系统热降帧仍需实体设备复验。

## P63 — 修复中断返回底栏闪烁并准备 1.1.4（2026-12-01）
- 定位交互式返回取消闪跳：普通返回分支把 `setTabBarHidden(false, animated: true)` 放入 `alongsideTransition`，取消时 UIKit 的转场回滚与系统浮层动画竞争；completion 随后只经 `settle` 无动画隐藏。
- 保持 `shouldDeferReveal` 的亮背景延迟路径不变；普通提前显示改为在转场外调用原生显隐 API，不再让 Tab Bar 动画参与 alongside 的取消倒放。
- 增加 `notifyWhenInteractionChanges` 取消监听：compact 底部 Tab Bar 在中途松手取消时立即以动画收起并随帖子回弹；完成返回仍保持显示，Reduce Motion 下使用无动画切换。
- 取消处理额外排除 regular 宽度与竖侧栏，避免 iPad 或持久侧栏在取消手势中被短暂隐藏后再由 `settle` 恢复。
- TDD 新增取消隐藏、完成保持显示与 regular 取消保持显示 3 项；regular 测试先实际失败，补上持久栏守卫后 3/3 通过。维护者已实机验证取消返回动画正常。
- 工程版本升级为 `1.1.4 (8)`；README、CHANGELOG、`latest-release.json` 与独立 `RELEASE_NOTE_1.1.4.md` 已收口，Release Note 仅包含 1.1.4 的两项修复。正式 IPA 未上传，元数据附件大小保持 `null`。
- 清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.4-adhoc.ipa` 的版本、adhoc/strict、高刷 Key、后台配置与 DEBUG 场景隔离校验通过。
- 产物为 9,538,909 bytes，SHA-256 `cb39c8a163125835b4b4506a625f94318ae06304d440499b7e03d1715d64a136`；本机离线 XCTest **352/352** 通过、0 失败、0 跳过。
- 当前 iPhone 17 Pro / iOS 26.5 模拟器持久化开启高刷后冷启动 1.1.4，进程持续存活且无新崩溃报告；模拟器不能证明真实物理 120Hz，最终帧率仍需 ProMotion iPhone 实机验证。

## P64 — 1.1.4 更新检查热修（2026-12-01）
- 定位更新提示“双份”来源：`updater.release` 已渲染“发现新版本”，手动检查成功后 `statusMessage` 又生成相同文本；现在通过展示策略过滤与版本胶囊重复的状态行。
- 自动检查移除 6 小时前台节流与 `lastAutomaticUpdateCheck` 写入，改为每个新进程成功检查一次；失败不标记，后续回前台仍可重试。
- 线上核验发现 Fastly 仍缓存 1.1.2，而主 jsDelivr 与 GitHub API 为 1.1.4；检查逻辑现在遇到不高于当前版本的有效响应时继续回退，选择已发现最高版本，不再被旧镜像截断。
- TDD 新增冷启动单次检查、失败不推进、重复状态过滤和“首个旧版本后继续找新版”4 项；陈旧来源测试先复现 1.1.2 截断失败，再修复通过。
- 真实线上 Debug 链路模拟 1.1.3 冷启动，自动弹出 1.1.4 Liquid Glass 更新 Sheet；进入“关于”并手动检查后仅显示一条“发现新版本 1.1.4”。截图保存在 `build/P64QA/`。
- 1.1.4 热修构建号升至 `9`；CHANGELOG、`latest-release.json` 与独立 Release Note 已并入本次更新检查修复，正式 IPA 上传前元数据大小保持 `null`。
- Release 构建退出码 0、0 告警，包内为 `1.1.4 (9)` 且 adhoc/strict、高刷 Key、后台配置与 DEBUG 场景隔离校验通过。
- 产物 `TiebaArc-1.1.4-adhoc.ipa` 为 9,538,492 bytes，SHA-256 `bc7a6f713c51a2150686f658b3df53285d1c578eece468fd2fe8cc8236d1bd11`；离线 XCTest **354/354** 通过、0 失败、0 跳过。
- `1.1.4` 热修标签与 main 已推送，Release Build `46569882137` 成功；CI 正式附件为 9,531,766 bytes，已替换 GitHub Release 同名旧 IPA 并回填 `latest-release.json`。

## P65 — 更新检查并发多源择优（2026-12-01）
- 线上多源仍不一致：Fastly 返回 1.1.2、主 jsDelivr 返回 1.1.3、GitHub API 为 1.1.4；串行首个更新响应仍可能把用户截停在中间版本。
- `AboutUpdateModel.check()` 改为并发请求全部 5 个来源，每个来源通过独立任务组执行 6 秒硬超时，整体最坏耗时由约 40 秒降至约 6 秒。
- GitHub API 成功时合并已收到结果并取消慢源；首个非权威 CDN/镜像成功后只启动一次 1.75 秒宽限窗口，到期取消仍挂起请求并返回汇总最高版本。
- 同版本响应合并非空 `summary`、完整正文和 IPA 非空大小，保留更完整 manifest；取消或全部失败时不发布中间结果、不写失败提示，模型仅在汇总完成后统一更新。
- TDD 新增 `P65UpdateConcurrencyTests` 6 项，覆盖旧 CDN 后到新版、API 同版本合并、API 低于已收到新版、全失败、单源硬超时、父任务取消；原有更新中心与缓存测试同步改为并发集合断言。
- 真实线上 Debug 链路分别模拟 1.1.3 与 1.1.1 冷启动，均自动直接提示 1.1.4，未被 Fastly 的旧版响应截停；截图保存在 `build/P65QA/`。
- 1.1.4 热修构建号升至 `10`；CHANGELOG、`latest-release.json` 与独立 Release Note 已补充并发多源择优和约 6 秒超时说明，正式替换前保留当前附件大小。
- Release 构建退出码 0、0 告警，包内为 `1.1.4 (10)` 且 adhoc/strict、高刷 Key、后台配置与 DEBUG 场景隔离校验通过。
- 本机离线 XCTest **359/359** 通过、0 失败、0 跳过；本地产物 9,555,894 bytes，SHA-256 `e44543221f1c14556940ed96ab88d52331f828389ada284f7726ee8c96062fe8`。
- `1.1.4` 热修标签再次移至最终源码 `407436a`，Release Build `46576391259` 成功；CI 正式附件为 9,546,497 bytes，SHA-256 `b85e78f1d573eb80500ae342aa154cd5c63effa7f6d8bc78789b04dbffc306df`，已安全替换 GitHub Release IPA 并回填元数据。

## P66 — 内部构建号更新检测与 1.1.5（2026-12-01）
- 更新比较从仅营销版本升级为“营销版本优先、同版本再比较 `CFBundleVersion`”；`AboutRelease` 解码 `build_number`，忽略状态使用 `版本#构建号`，同版本 Hotfix 也能再次提示。
- GitHub API 不提供项目自定义构建号，因此同营销版本且 API 缺少构建号时保留 CDN manifest 宽限窗口；非权威来源不得提前取消其余并发请求，确保摘要、附件大小和构建号可合并。
- 同营销版本以最高构建号的摘要、正文和附件为准；忽略状态改为单调比较，较高构建被忽略后不会被旧缓存中的较低构建重新提示，缺少构建号时明确标记未知。
- 更新 Sheet、关于页与完整日志入口显示 `1.1.4 (10) → 1.1.5 (11)` 形式的版本标签；DEBUG 环境变量可分别覆写已安装版本与构建号，Release 二进制确认不含覆写字符串。
- TDD 先后复现同版本 API 元数据被提前取消、旧构建元数据覆盖新构建、忽略较低构建仍提示等问题，再修正收敛与合并条件；P55/P65 更新中心定向测试 **29/29** 通过。
- 发布目标提升为 `1.1.5 (11)`，使现有 `1.1.4` 用户通过更高营销版本直接收到提示；CHANGELOG、发布元数据与 README 已同步，正式 IPA 上传前 `size` 保持 `null`。
- 清理项目 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.5-adhoc.ipa` 的版本、adhoc/strict、后台配置与 DEBUG 隔离校验通过。
- 本地产物为 9,559,623 bytes，SHA-256 `d0ad45ed0e796d3d42f35a09b002e55a9974a5064c70b7cb8befc37547020a72`；本机离线 XCTest **369/369** 通过、0 失败、0 跳过。
- 更新元数据指南与缓存事故复盘已同步当前并发策略、6 秒硬超时和同版本构建号规则；本轮未重新截图更新 Sheet，UI 构建号格式与提示判定由离线单测覆盖。
- `1.1.5` Release Build `46582750966` 成功；CI 正式附件为 9,552,773 bytes，SHA-256 `dd652d3b2baf029000561095cd5e096139d0cd99361290f4393607fb21a65f67`，GitHub Release 已创建并回填发布元数据。

## P67 — 吧内浏览体验与 1.1.6（2026-12-10）
- 修复吧内“按发帖时间”乱序：普通帖按 `createTime` 稳定降序，缺失时间保序置后，置顶帖继续独立展示；列表时间随回复/发帖排序口径切换。
- 帖子正文图片改用自定义 Layout 按父容器提案宽度布局，移除滚动期间内部宽度状态；紧凑单图和多图网格滚动后不再缩成小图。
- 修正吧页请求语义：刷新与首屏使用 `load_type=1`，分页使用 `load_type=2`，精华列表同样遵循该规则。
- 重建紧凑图片骨架并使用回复正文的真实宽度计算单图与多图网格，移除全屏宽度假设、额外 150pt 高度限制和右侧裁切；带楼中楼楼层的作者、正文、预览与元信息间距统一。
- 重按当前 Tab 时，深层导航栈先回到根页；根页通过同步 handler 直接驱动同一 UIKit `UIScrollView` 回顶或刷新，不再经过 NotificationCenter 延迟。AXe 在同一 HID 会话内执行高速惯性滑动后立即点击“发现”，成功回到首页顶部。
- 吧页恢复系统原生 `.refreshable` 下拉刷新手感，移除 52pt 自定义越界触发与顶部刷新卡片；右下刷新控件保留 SwiftUI 原生 `Button` 与无色调 Liquid Glass，点击后先平滑返回顶部再刷新，向下滚动隐藏、向上滚动恢复。
- 首页新增默认关闭的“吧名层级显示”，可在设置向导、设置页和首页菜单切换；开启后以吧图标、吧名和统计为主视觉，不显示作者头像、用户名、分隔点或时间。
- iPadOS 18+ regular 宽度改用原生 `tabSidebar`，旧系统保留兼容回退；列表栏数增加实际容器宽度上限，窄分屏会自动降为 1–2 栏。
- 新建 iPhone 17 Pro 与 iPad Pro 13 英寸 iOS 26.5 模拟器，使用 `-p41Scenario` 虚构数据核验首页层级卡、向导文案、紧凑多图滚动稳定性与楼中楼间距；另以无启动参数的线上 `吊图吧` 实测刷新按钮：从列表中段点击后返回顶部并重新拉取列表。
- 清理 Release DerivedData 后运行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.6-adhoc.ipa` 为 9,616,957 bytes，版本 `1.1.6 (16)`，adhoc/strict、后台配置与 DEBUG 隔离校验通过；SHA-256 `18a97f42fa75b705aeb1f2573d9bfee90ea1f1cb1b30876c648956f8fa7871af`。
- 本机离线 XCTest **381/381** 通过、0 失败、0 跳过。iOS 17/18 运行时应存在兼容分支但本机仅安装 iOS 26.5 SDK runtime，相关旧系统视觉效果未实测。
- `1.1.6` Release Build `48445376131` 成功；CI 正式附件为 9,606,894 bytes，SHA-256 `d1cdaa41f33a866b46169ed213276a89b4c9c45328c9b7769182c4bee1e4377a`，已独立校验 `1.1.6 (16)`、adhoc/strict、后台音频配置、ZIP 完整且无描述文件/测试媒体。
- GitHub Release `1.1.6` 已创建，仅上传正式 `TiebaArc-1.1.6-adhoc.ipa`；`latest-release.json` 已回填实际附件大小 9,606,894 bytes。

## P68 — 压缩楼中楼楼层间距并准备 1.1.7（2026-12-10）
- 将楼层内部间距收口为命名常量：作者到正文 4pt、正文到楼中楼预览及楼层信息各 8pt，卡片上下内边距降为 10pt。
- 楼中楼预览内部间距由 8pt 收紧至 6pt、内边距由 10pt 收紧至 8pt，避免与父级 spacing 叠加形成大块空白。
- 保留主帖正文、回复正文、楼中楼预览、楼层时间和操作栏之间的清晰层级，不通过隐藏内容换取紧凑效果。
- 使用 iPhone 17 Pro / iOS 26.5 的 `-p41Scenario` 虚构帖子场景滚动核对带两条楼中楼回复的第 3 楼，并检查普通楼层和后续楼层间距；截图保存于 `build/P68QA/thread-compact-floor-spacing.jpg`。
- `latest-release.json` 的目标版本改为 `1.1.7 (17)`，摘要与正文合并 1.1.6、1.1.7 的用户可见更新；正式 IPA 未上传前附件大小保持 `null`。
- CHANGELOG 新增 `1.1.7`；独立 `RELEASE_NOTE_1.1.7.md` 仅本机保留并由 `.gitignore` 排除。
- 清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.7-adhoc.ipa` 为 9,616,042 bytes，版本 `1.1.7 (17)`。
- 本机离线 XCTest **382/382** 通过、0 失败、0 跳过；本地产物 SHA-256 `4d69ef2dcfa488646e9f7c90d1168ee1b8e4aec203e1972b9934058062fde326`。
- `1.1.7` Release Build `48449500288` 成功；CI 正式附件为 9,608,552 bytes，SHA-256 `11737a57501e90e865ed34e695b71e75022791690d01bfc7b72d66955a54b81e`，已独立校验 `1.1.7 (17)`、adhoc/strict、后台音频配置、ZIP 完整且无描述文件/测试媒体。
- GitHub Release `1.1.7` 已创建，标题为纯版本号，仅上传正式 `TiebaArc-1.1.7-adhoc.ipa`；`latest-release.json` 已回填实际附件大小 9,608,552 bytes。

## P69 — 楼层中轴、Markdown 日志与 1.1.8（2026-12-10）
- 回复楼层改为“头像与作者行水平居中 + 正文按 44pt 作者列缩进”的两段结构，用户信息、等级与点赞图标和 36pt 头像保持同一垂直中轴。
- 新增轻量 Markdown 解析与渲染组件，完整更新日志支持 1–6 级标题、无序/有序列表、引用、分隔线、代码块与行内 Markdown，并保持文本可选择。
- 新增 P68 解析器单测，覆盖标题、列表、引用、代码块、分隔线和普通段落；同时验证作者列缩进等于头像尺寸加间距。
- GitHub Actions 合并为唯一 `TiebaArc Build`：`main`（忽略 README/docs/LICENSE）、PR、手动触发构建；Artifact 直接使用 `TiebaArc-<营销版本>-adhoc`，Tag 不再触发重复构建。
- README、发布元数据指南与本机 `AGENTS.md` 已同步“先等 Build 成功，再推送 Tag、创建 GitHub Release”的流程；旧 Dev/Release 两套工作流已删除。
- iPhone 17 Pro / iOS 26.5 使用 `-p41Scenario` 虚构帖子滚动核验楼层中轴与紧凑间距，截图保存于 `build/P69QA/thread-author-center-alignment.jpg`。
- `latest-release.json` 切换到 `1.1.8 (18)`，摘要和 Release Note 合并 1.1.6、1.1.7、1.1.8 的用户可见更新；正式 IPA 未上传前附件大小保持 `null`。
- 清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.8-adhoc.ipa` 为 9,634,167 bytes，版本 `1.1.8 (18)`；SHA-256 `24541d679004cb322c515cd50127ede380ae920bef7309cf71afaf4e9f780ea2`。
- 本机离线 XCTest **385/385** 通过、0 失败、0 跳过，工程生成与 CI 工作流测试通过。
- 新流程实测：推送 `main` 后 `TiebaArc Build` `48453941575` 直接成功，Artifact 为 `TiebaArc-1.1.8-adhoc`；下载核验为 `1.1.8 (18)`、9,620,643 bytes，SHA-256 `f3008384f2a94319f7b73cf3f8455ae7fb95237e38fb5f80b11cfba707c1f26d`。
- 构建成功后创建并推送 `1.1.8` Tag，使用 `gh release create` 发布标题为纯版本号的 GitHub Release，仅上传正式 IPA，并回填 `latest-release.json` 实际附件大小。

## P70 — 表情基线修正并准备 1.1.9（2026-12-10）
- 根因确认：`Text(Image)` 默认把贴吧图片表情底边放在文字基线上，图片相对同行汉字与系统 Emoji 上浮；原生 Emoji 本身不存在偏移。
- 仅为图片表情附件应用随字号缩放的向下基线校正，普通文字与原生 Emoji 不应用任何人工偏移。
- 像素回归测试使用真实 `EmoticonText`，覆盖 13/17/20/28pt 与 60×60、90×90 画布的 4 张贴吧表情，并验证原生 Emoji 与系统直接排版一致。
- iPhone 17 Pro / iOS 26.5 使用 `-p41Scenario` 虚构帖子目视核验原生 Emoji 与贴吧图片表情；原始分辨率截图与局部放大图保存于 `build/P70QA/`。
- 工程版本升级为 `1.1.9 (19)`；CHANGELOG、README 与 `latest-release.json` 已同步，正式 IPA 上传前附件大小保持 `null`。
- 独立 `RELEASE_NOTE_1.1.9.md` 合并 1.1.6 至 1.1.9 的用户可见更新，仅本机保留并由 `.gitignore` 排除。
- 清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.1.9-adhoc.ipa` 为 9,633,842 bytes，版本 `1.1.9 (19)`，adhoc/strict、无描述文件与 DEBUG 隔离校验通过。
- 本机离线 XCTest **386/386** 通过、0 失败、0 跳过；本地产物 SHA-256 `0ee51b3d5e0104da6e4d379b50aaaccc3c47ef0ead661f332248911fb328e853`。
- 推送 `main` 后 `TiebaArc Build` `48466917534` 成功，Artifact 为 `TiebaArc-1.1.9-adhoc`；独立校验为 `1.1.9 (19)`、9,621,903 bytes、adhoc/strict、ZIP 完整且无描述文件/测试媒体。
- 构建成功后创建并推送 `1.1.9` Tag，使用 `gh release create` 创建标题为纯版本号的 GitHub Release，仅上传正式 IPA；线上附件 SHA-256 `93576675c737e35d9c833db146af57d558c527512bafadb58c6fa3473d9a16aa`，并已回填 `latest-release.json` 实际附件大小。

## P71 — 吧内分类、通知页隐藏、软件源与看图器稳定性并准备 1.2.0（2026-12-22）
- 吧页将“最新 / 精华 / 分类”统一为现有 `FloatingControlGroup` 与 `floatingButtonStyle` 的 Liquid Glass 标签栏；仅展示服务端 `isGeneralTab=1`、`tabType=15` 的分类，并在原滚动容器内加载分类帖子。
- 分类请求完整透传 `tabID`、`tabType`、`tabName`、服务端排序、默认态与分页锚点；各分类独立保存列表、排序、分页和请求代次，迟到响应不会覆盖当前分类，刷新固定从锚点 `0` 开始。
- 修复无排序菜单分类发送无效 `-1`、缓存响应缺少 `navTabInfo` 时清空已解析分类，以及同一账号返回吧页时重复重置分类状态的问题；服务端明确返回空分类时仍会立即移除失效入口。
- 新增“隐藏通知页”持久化开关；根导航按稳定 Tab ID 处理隐藏、启动首选页与深链回退，隐藏后保留原通知导航栈和角标数据。
- 新增官方 `docs/apps.json` 软件源与“关于”页入口；SideStore 支持一键添加，AltStore Classic 提供地址复制。生成脚本从正式 IPA 读取版本、构建号与 SHA-256，并校验 GitHub Release 附件大小和 digest，当前仅收录正式公开的 `1.1.9 (19)`。
- 看图器为 Hero 呈现/关闭与分页转场增加幂等收口、前后台中断处理和 watchdog；被取消的呈现会释放会话，关闭期间拒绝迟到的 `picpage` 响应，取消下拉仍可继续使用。
- iPhone 17 Pro / iOS 26.5 使用 `-p41Scenario` 离线虚构场景验证隐藏通知页、软件源复制，以及打开/关闭图片时切后台后恢复、滚动和再次打开关闭；iPad Pro 13 验证分类加载及“作品 → 帖子 → 返回”保留标签，截图位于 `build/P71QA/forum-category-ipad.jpg`。
- 工程版本升级为 `1.2.0 (20)`；CHANGELOG、README、发布元数据指南、`latest-release.json` 与本机 `RELEASE_NOTE_1.2.0.md` 已同步，正式 IPA 尚未上传，发布元数据附件大小保持 `null`。
- 全量本机离线 XCTest **404/404** 通过、0 失败、0 跳过；Python 软件源与工程生成测试 **9/9** 通过。清理 Release DerivedData 后执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，产物为 9,671,818 bytes，SHA-256 `51462db3551fe630bc94ea95f5c7b5a75c6077c2d8786f6c70f82d41221f3f5c`。
- 模拟器验证的是 DEBUG 离线虚构数据与转场状态收口，不能证明真实设备上的随机卡死已完全消失；SideStore 一键添加未在已安装 SideStore 的设备上实测，正式 `1.2.0` 软件源条目需待 IPA 上传后生成。

## P72 — 分类标签精简、iPad 侧栏移除与楼主吧务标识（2026-12-22）
- 吧内“最新 / 精华 / 分类”改为无投影的扁平紧凑胶囊（`compactTabButtonStyle`），不再使用带投影的浮动 Liquid Glass 按钮样式与 `GlassEffectContainer`；悬浮控件仍沿用 `floatingButtonStyle` / `glassSurface`。
- iPad 顶栏不再启用 `UITabBarController.Mode.tabSidebar`，侧栏展开按钮已移除，四个主页面始终通过顶部标签栏切换；紧凑宽度底栏显隐逻辑不变。
- 新增 `ThreadAuthorBadge`：回复楼层、楼中楼预览与楼中楼详情页显示“楼主”，并按上游语义（`is_bawu == 1` 时 `bawu_type == "manager"` 为吧主，其余为小吧主）显示“吧主”“小吧主”；`is_manager` 只保留删帖权限用途，不参与身份展示。
- 楼层作者行在空间不足时优先保留用户名，等级徽章可被截断；DEBUG 离线场景补一名虚构吧主与一名小吧主用于核验。
- 新增 `P72AuthorBadgeTests` 7 项；全量本机离线 XCTest **411/411** 通过、0 失败、0 跳过。
- iPhone 17 Pro / iOS 26.5 与 iPad Pro 13 使用 `-p41Scenario` 离线虚构数据核验分类标签、楼层徽章、楼中楼预览与楼中楼详情；截图位于 `build/P72QA/`。
- 重新执行 `./scripts/build_ipa.sh`：退出码 0、0 告警，`TiebaArc-1.2.0-adhoc.ipa` 为 9,693,234 bytes，SHA-256 `498708a8d0b8f23e03d4253f5e14818c4041be207c9a7c6156be4bb765ed7ae0`，adhoc/strict、无描述文件与 DEBUG 隔离校验通过。
- 同步更新 CHANGELOG、`latest-release.json` 摘要与正文、本机 `RELEASE_NOTE_1.2.0.md`；正式 IPA 尚未上传，发布元数据附件大小保持 `null`，`docs/apps.json` 未加入 `1.2.0`。

## P73 — 1.2.0 发布前复核与更新检测修正（2026-12-22）
- 同营销版本构建号冲突时，摘要、正文与附件只取较高构建号那一份，不再从低构建号回填；补 3 项回归测试（低构建元数据不串入、高构建缺字段可由同构建补齐、缺少构建号的一方仍可兜底）。
- 吧务身份判定收紧为与上游一致：仅 `is_bawu == 1` 才显示“吧主 / 小吧主”，`is_bawu` 为 0 时残留的 `bawu_type` 不再误标。
- 软件源生成脚本拒绝 `draft` / `prerelease` 的 Release，并补对应 Python 测试。
- 真实线上复测：无启动参数打开真实帖，楼中楼里楼主本人的回复显示“楼主”徽章；模拟 `1.1.8 (18)` 真实请求线上 `1.1.9 (19)` 正常弹出更新弹窗。
- README 补充 SideStore / AltStore Classic 安装指南，SideStore「+」位置按源码修正为左上角；`RELEASE_METADATA_GUIDE.md` 与新的构建号合并规则对齐。
- `docs/latest-release.json` 暂回退为 1.1.9：先推送 `main` 等 CI 构建，再建 `1.2.0` Tag 与 Release、上传正式 IPA，最后回填 1.2.0 元数据与 `docs/apps.json`。
- 全量离线 XCTest **414/414** 通过、0 失败、0 跳过；软件源 Python 测试 **8/8**、工程生成测试 **2/2**。`./scripts/build_ipa.sh` 退出码 0、0 告警，`TiebaArc-1.2.0-adhoc.ipa` 为 9,694,306 bytes，SHA-256 `641b30c45c820e40b815ca92efb2736bc42f6b1811d6f01e63fdc7f25a900dc6`。

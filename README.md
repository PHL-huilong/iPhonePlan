# 手机计划 · 原生 iOS 版（SwiftUI）

和网页版（`../`）是同一个产品的原生实现：一句话快速记待办 / 日程，
**直接通过 EventKit 写入系统「提醒事项」「日历」，不需要快捷指令、不跳 App**。

- 支持范围：iPhone，iOS 17+（你的 iPhone 17 Pro Max / iOS 27.3 没问题）
- Bundle ID：`com.phlhuilong.plan`
- 模块：`Plan`（App）+ `PlanTests`（解析与重复规则单元测试）

## 功能

- 首页「今天」：顶部快速添加（自然语言：`明天 8:00 高数课` / `周三 14:00-16:00 社团活动 @图书馆 #社团` / `每天 7:30 背单词` / `每月25号 交房租` / `工作日 8:00 早读` / `! 重要`），实时预览，自动/待办/日程切换，分类自动判断并可点击切换，「更多…」打开完整编辑
- 待办：未完成 / 已完成，按 已逾期 / 今天 / 明天 / 以后 / 随时 分组，分类筛选
- 日程：未来 30 天，按天分组，重复日程按规律展开
- 设置：原生写入开关、权限状态、默认提醒时间、默认日程时长、提醒列表名、日历名、数据导出 / 清空
- **原生同步（EventKit）**：
  - 待办 → `EKReminder`：标题、备注、优先级（重要=高）、到期时间 + 提醒（到点由系统通知）
  - 日程 → `EKEvent`：标题、起止时间（不填时间=全天）、地点、备注
  - 完成待办会同步把提醒事项标为完成；删除条目同步删原生；改过的条目会标记「待重写」并自动重新写入
- **App Intents（iOS 17+）**：内置「快速记计划」动作，Siri 说「用计划记一下」→ 口述内容 → 自动解析并写入原生；也可以放进「快捷指令」App，绑定到**操作按钮 / 轻点背面 / 锁屏小组件 / 控制中心**
- 数据存 App 沙盒 `Application Support/Plan/data.json`，纯本机

## 为什么需要云端编译

开发机是 Windows，没有 Xcode。`.github/workflows/ios.yml` 会在 GitHub Actions 的 macOS 机器上：
1. `xcodegen generate` 生成 `Plan.xcodeproj`
2. 跑 `xcodebuild test`（模拟器 + 单元测试）
3. `xcodebuild build` 不签名构建 Release
4. 打成 `Plan-unsigned.ipa` 作为 Artifact 上传

## 安装到 iPhone（免费 Apple ID 自签，7 天有效期）

1. 在 GitHub 仓库的 Actions 里下载最新成功构建的 Artifact `Plan-unsigned-ipa`（解压得到 `Plan-unsigned.ipa`）
2. 电脑装 [Sideloadly](https://sideloadly.io/)（或 AltStore / SideStore）
3. iPhone 用数据线连电脑，首次需在手机上信任这台电脑
4. Sideloadly 里：IPA 选 `Plan-unsigned.ipa`，Apple ID 填你的（免费账号即可，2FA 账号按提示输验证码），点 Start
5. 首次安装后 iPhone 需要开启**开发者模式**：设置 → 隐私与安全性 → 开发者模式 → 打开并重启（装过一次后该开关才出现）
6. 手机 设置 → 通用 → VPN与设备管理 → 信任你的 Apple ID 开发者证书
7. 信任后打开「计划」，首次会请求「提醒事项」「日历」权限，选允许

### 7 天过期怎么办

免费签名 7 天失效，App 会打不开（数据不会丢，重新签同一个 Bundle ID 覆盖安装即可保留）。
- 推荐用 **AltStore / SideStore**：在电脑装 AltServer，同一个 Wi-Fi 下自动后台续签（需保持电脑/服务器在线）
- 或者每 7 天用 Sideloadly 重新装一次

## 在手机上用系统入口

- **Siri**：说「用计划记一下」，等 Siri 问要记什么时口述「明天 8 点高数课」
- **快捷指令 App**：搜索「快速记计划」，新建一个只含它的快捷指令
- **操作按钮**：设置 → 操作按钮 → 快捷指令 → 选上面的快捷指令
- **轻点背面**：设置 → 辅助功能 → 触控 → 轻点背面 → 轻点两下/三下 → 选同一个快捷指令

## 本地改代码 / 排查

- 工程用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 管理：改 `project.yml` 后 `xcodegen generate`
- 纯 Swift、无第三方依赖；Mac 上 `open Plan.xcodeproj` 即可用 Xcode 打开
- 解析规则与网页版 `../app.js` 的 `parseQuickAdd` 一致；对应测试在 `PlanTests/ParserTests.swift`

## 已知限制

- 免费签名不能使用 App Groups / Push 等需要付费账号的能力，所以 v1 先没有做主屏/锁屏小组件；以后如果有付费开发者账号（688 元/年）可以加 WidgetKit 小组件、TestFlight 分发
- 重复任务/日程：App 内按规律展开；写入原生的是一条普通提醒/日程（原生里的重复请在那一条上手动设置）
- 尚未在本机编译过（Windows 无 Xcode），首次云端构建可能还要修几处编译报错

## v1.1.0：AI 智能助手（DeepSeek / OpenAI 兼容接口）

- 设置 → **AI 智能助手**：填 API 地址（默认 `https://api.deepseek.com`）、模型（默认 `deepseek-chat`）、**API Key**（只存本机钥匙串 Keychain，不进公开仓库/不写文件），可「测试连接」。Key 在 platform.deepseek.com 申请。
- **更聪明的一句话录入**：开启 AI 后，在「今天」页回车会先让模型理解（乱序长句、提前提醒等都能拆），识别成待办/日程、日期、时间、领域、分类、重要、重复；网络/AI 失败自动回退本地规则。「设置」里可关掉（只用本地规则）。
- **AI 页（底部 ✨）**：聊天式助手。可以问「今天有什么」「这周还有哪些没做完」，也可以让它**添加 / 修改 / 标记完成 / 删除**条目（模型输出 JSON actions，App 本地执行并复用原生同步逻辑）；支持**任务拆解**（把大任务拆成几条带日期的小待办）、**每日简报 / 复盘**。
- 「今天」页右上角 ✨ 与「✨ 今日简报 / 📝 今日复盘」按钮会切到 AI 页并自动发送。
- 隐私：只有点发送/录入时把当前输入和条目摘要发给模型；Key 只存 Keychain；无 Key 或关掉 AI 时完全不联网。
- 单元测试：`PlanTests/AIServiceTests.swift`（时间/日期规范化、draft 生成、宽松 JSON 解码、旧设置兼容等）。

## v1.2.0：去掉「今天」页手工快速添加框

- 按用户要求：今天页原来的「说一句…＋添加」输入框已删除；添加统一到「AI」页用一句话说（模型解析后自动加并写原生）。
- 今天页保留：右上角 ✨、以及「✨ 今日简报」「📝 今日复盘」「＋ 一句话记」三个快捷按钮（＋一句话记 = 切到 AI 页并聚焦输入框）；「＋ 新建日程 / ＋ 新建待办」仍可手动打开编辑框。
- 设置里删除了「一句话录入用 AI 识别」开关（字段保留兼容旧数据）；AI 页推荐问题新增「记一下：明天 8:00 高数课」示例。

## v1.3.0：AI 识图（发截图 → 自动读消息 → 建任务 + 给建议）

- AI 页输入栏左侧新增 📷 按钮：菜单里「从相册选截图 / 图片」（PhotosPicker）和「拍照」；空状态也有一张「发截图 / 图片给 AI」卡片。
- 选好图片后：用户气泡显示缩略图 → App 把图片压到最长边 1280px JPEG(0.72) → 以 OpenAI 兼容的 `image_url`（base64 data URL）发给模型 → 模型读懂图里的文字（别人发来的微信/QQ 消息、通知、纸质通知等），输出 JSON：`reply`（我看图里是… + 已记任务 + 1~3 条建议）和 `actions`（自动 add/update/complete/delete，复用 `applyAIAction`，仍会写进提醒事项/日历）。
- 视觉调用单独配置：设置 → AI 智能助手 新增「视觉模型（识图）」「视觉 API 地址」两行，**留空 = 用上面的模型/地址**。视觉调用不强制 `response_format`（兼容更多识图模型），靠提示词 + `extractJSON` 解析。
- 如果模型不支持图片（HTTP 400），气泡里会提示去设置视觉模型（如阿里云百炼 qwen-vl-max、智谱 glm-4v、豆包视觉模型等 OpenAI 兼容接口）。
- Info.plist 新增 `NSCameraUsageDescription`；新增 `PlanTests/VisionTests.swift`（图片压缩尺寸/JPEG 头/Settings 新字段兼容）。

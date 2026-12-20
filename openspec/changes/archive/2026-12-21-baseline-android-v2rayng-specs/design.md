# 设计：Android v2rayNG 功能规格基线

## 背景与问题

鸿蒙版此前按「先做 MVP、再逐阶段补」推进，没有以 Android 原版为源头的完整规格清单，导致功能取舍依赖记忆与零散调研，出现两类问题：

1. 遗漏：界面语言、日志导出、二维码、文件导入导出、系统通知、快捷磁贴、开机恢复、自动更新订阅、配置编辑等原版能力尚未进入鸿蒙实现。
2. 偏差：例如 vmess 的 mKCP 链接因 libXray 仍写入已移除的 `kcpSettings.header/seed` 字段而导入失败。

要保证「迁移不漏」，先把 Android 原版（仓库快照 `upstream/master` c149b06，2.4.7 基线）的行为固化成可追溯、可验证的规格基线，再以规格为准对照鸿蒙实现。

## 能力域划分与边界

| 能力域 | 范围 | 主要 Android 依据 | 不包含 |
| --- | --- | --- | --- |
| `profile-import` | 分享链接 / 订阅内容 / 剪贴板 / 文件 / 二维码 / URI 的导入解析、去重与错误；单条或批量导出、分享链接与二维码生成 | `fmt/`、`handler/`、`ui/mobile/main/`（导入面板）、`res/values/strings.xml` | 订阅的拉取与更新（`subscription-management`）、配置编辑（`profile-management`） |
| `profile-management` | Profile / Group 模型与持久化、列表展示、分组切换、搜索、排序、延迟测试、重命名 / 复制 / 删除、选中、配置查看与编辑 | `handler/`、`dto/`、`vm/`、`ui/mobile/main/`、`ui/mobile/server/` | 订阅拉取（`subscription-management`）、链接格式（`profile-import`） |
| `subscription-management` | 订阅添加 / 编辑 / 删除、拉取请求、内容解析、`subscription-userinfo` 流量与到期、更新对账、全部更新、自动更新与失败处理 | `handler/`、`dto/`、`vm/`、`res/xml/pref_*.xml` | 单个节点的分享链接解析（`profile-import`） |
| `routing` | 路由规则（自定义与预置）、域名策略、DNS、嗅探、MUX、分片、分应用代理、仅代理模式、其它影响内核配置 / VPN Builder 的流量设置 | `res/xml/pref_*.xml`、`handler/`（配置生成与设置管理）、`ui/mobile/settings/` | 应用级外观 / 日志 / 更新设置（`app-settings`） |
| `vpn-service` | VpnService 启停与生命周期、Builder 配置、通知、Quick Settings Tile、快捷方式、Intent 入口、开机 / 更新后恢复、权限声明 | `service/`、`core/`、`receiver/`、`shortcut/`、`AndroidManifest.xml`、`res/xml/` | 内核配置字段本身（`routing` / `native-core`） |
| `app-settings` | 应用级偏好与默认值、主题、界面语言、日志级别 / 查看 / 导出、备份恢复、关于与更新检查 | `res/xml/pref_*.xml`、`handler/SettingsManager`、`res/values-*/strings.xml`、`ui/` | 流量相关设置（`routing`） |
| `native-core` | Xray 内核集成方式、支持的协议 / 传输 / 安全层、geo 资源与资产、原生依赖、ABI 与分发变体、自定义完整配置 | `handler/V2rayConfigManager`、`assets/`、`V2rayNG/app/build.gradle.kts`、`AndroidLibXrayLite/`、`hev-socks5-tunnel/` | 界面交互（其余能力域） |

## 规格编写方法

- **以源码为唯一依据**：每条 Requirement 末尾写「依据：」并给出仓库相对路径与类 / 方法 / 资源键 / 清单元素。资源文案以 `res/values/strings.xml` 实际值为准。
- **只写 WHAT**：Requirement 用 SHALL/MUST 描述可观察契约（输入、输出、默认值、可选值、边界、错误提示、持久化、生效时机），不写 ArkTS / Android 内部实现步骤；类名只在依据引用中出现。
- **Scenario 结构**：每个 Requirement 至少 1 个 `#### Scenario:`，使用 `- **WHEN**` / `- **THEN**`；关键需求同时给正常、异常与边界场景。
- **平台差异**：Android 专有的系统集成（通知、Quick Settings Tile、WorkManager、Intent filter、开机广播等）仍作为需求保留，并在正文注明其系统集成性质；后续一致性矩阵中若鸿蒙平台无对应机制，可标「平台不适用」并给出替代实现或产品决策，而不是静默丢弃。
- **去重与边界**：同一行为只在其归属能力域写成正式 Requirement，其它能力域用「见 `<capability>`」引用；跨域流程（如导入订阅链接 → 订阅拉取）分别在两个能力域写清各自契约。
- **可验证性**：规格中的默认值、枚举值、错误文案、上限与超时都取自源码常量或资源，便于逐条实测。

## 质量门槛

- `openspec validate baseline-android-v2rayng-specs --strict` 通过。
- 7 个能力域各有一个 `specs/<capability>/spec.md`，全部标题结构合法，每条 Requirement 至少一个 Scenario 且有 Android 依据引用。
- 规格覆盖 proposal 列出的全部 7 个能力域，并与 `tools/harmony-inventory.md` 的鸿蒙现状盘点可逐条对照。

## 风险与后续

- 规格描述的是仓库快照的 Android 原版行为，不追随即时上游；后续升级基线需另立变更。
- 基线归档后另立 `harmonyos-spec-conformance` 变更：产出「需求 → 鸿蒙实现证据 / 状态（已实现、部分、缺失、平台不适用）」一致性矩阵，按优先级拆分补齐任务，并逐条验证与更新矩阵。
- 平台限制（如模拟器不支持创建 VPN、arm64 仅随包构建）在矩阵与验证记录中明确标注，不视为已验证。

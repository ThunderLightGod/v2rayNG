# app-settings Spec Delta

## Purpose
定义 Android 原版 v2rayNG 应用级设置与信息功能的可观察行为基线：设置页的界面偏好、主题与界面语言、日志级别与 Logcat 查看、配置备份与恢复、更新检查以及关于信息，供鸿蒙迁移时逐项对照。流量转发与内核参数类设置不在本域内，统一归 routing/native-core。

## ADDED Requirements

### Requirement: 设置页入口与分组展示
主抽屉 SHALL 提供 Settings 入口；设置页以分组标题展示 UI settings、VPN settings、Core settings、MUX settings、Fragment settings、Observatory settings、Advanced settings、Mode settings 等分组。UI settings 分组 SHALL 依次展示速度显示、删除配置确认、双列布局、“All” 分组标签、动态取色、界面语言、主题模式 7 个应用级偏好项，并显示各自当前持久化的值。主抽屉在分隔线之后 SHALL 提供 Promotion、Logcat、Check update、Backup & Restore、About 五个入口。流量转发/内核参数类设置（分应用代理、路由、DNS、MUX、分片、嗅探、仅代理等）的细则归 routing/native-core，本规格不重复定义。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainDrawer.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/settings/TvSettingsForm.kt；V2rayNG/app/src/main/res/values/strings.xml（键 title_ui_settings）。

#### Scenario: 打开设置页查看应用级偏好
- **WHEN** 用户从主抽屉进入 Settings 页面
- **THEN** 页面显示各设置分组，UI settings 分组内依次包含上述 7 个开关/选项，并呈现已保存的当前值

#### Scenario: 从主抽屉进入应用级功能页
- **WHEN** 用户打开主抽屉
- **THEN** 抽屉显示 Settings，以及分隔线后的 Promotion、Logcat、Check update、Backup & Restore、About 入口

### Requirement: 界面行为开关与默认值
界面行为开关 MUST 持久化保存并在下次进入时保持。默认值 MUST 为：速度显示关闭、删除配置确认关闭、双列布局关闭、“All” 分组标签关闭、开机自动连接关闭。速度显示开启后，通知栏 MUST 显示当前实时速度，并以图标区分代理流量或直连流量占优；关闭时 MUST NOT 显示速度。删除配置确认开启后，删除配置 MUST 先经二次确认才执行；关闭时不要求确认。双列布局开启后，配置列表 SHALL 以双列展示。开启 “All” 分组标签后，分组页 SHALL 显示 “All” 标签并把所有订阅分组的配置合并展示。开机自动连接用于在设备启动后自动连接所选服务器，并应提示系统可能限制后台启动。上述开关的变更 MUST 立即持久化并刷新分组标签页，且 MUST NOT 触发内核服务重启。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsChangeManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（rememberMmkvString/rememberMmkvBool）；V2rayNG/app/src/main/res/values/strings.xml（键 title_pref_speed_enabled、title_pref_confirm_remove、title_pref_double_column_display、title_pref_group_all_display、title_pref_is_booted）。

#### Scenario: 默认首次使用的开关状态
- **WHEN** 用户首次安装并进入 Settings 页面
- **THEN** 速度显示、删除配置确认、双列布局、“All” 分组标签、开机自动连接均为关闭状态

#### Scenario: 开启速度显示
- **WHEN** 用户开启速度显示，且 VPN 服务正在运行
- **THEN** 通知栏展示实时速度，并以图标体现代理或直连流量占优；关闭后通知栏不再显示速度

#### Scenario: 开启删除配置确认后删除配置
- **WHEN** 删除确认开启时用户对某配置执行删除
- **THEN** 先弹出确认，用户确认后才删除；该开关关闭时删除不要求二次确认

#### Scenario: 开启双列布局或 “All” 分组标签
- **WHEN** 用户开启双列布局或 “All” 分组标签
- **THEN** 配置列表按双列展示，或分组页出现合并全部订阅配置的 “All” 标签；开关状态持久化，服务不重启而分组页数据被刷新

### Requirement: 主题模式选择与即时生效
主题模式 MUST 提供三项且顺序固定：跟随系统（值 0）、浅色（值 1）、深色（值 2），默认 MUST 为跟随系统。选择浅色 MUST 始终使用浅色主题，选择深色 MUST 始终使用深色主题，选择跟随系统 MUST 随系统深浅色设置变化。切换后 MUST 立即生效，已显示的界面无需重启即切换配色，并 MUST 持久化以便下次启动保持。深色主题下状态栏与导航栏图标 MUST 采用对应的浅色/深色外观以保证可读。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/compose/Theme.kt（ThemeManager、resolveDarkTheme、AppTheme）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AngApplication.kt；V2rayNG/app/src/main/res/values/strings.xml（键 ui_mode_night）；V2rayNG/app/src/main/res/values/arrays.xml（键 ui_mode_night_value）。

#### Scenario: 切换为深色或浅色主题
- **WHEN** 用户在主题选项中选择深色（或浅色），随后关闭并重新打开应用
- **THEN** 当前界面立即切换为深色（或浅色），重新启动后仍保持该选择

#### Scenario: 跟随系统主题
- **WHEN** 主题为跟随系统且系统在浅色与深色之间切换
- **THEN** 应用界面随系统深浅色同步切换

### Requirement: 动态取色与内置配色
动态取色 MUST 默认开启。仅当设备运行 Android 12（API 31）及以上且该开关开启时，主题 MUST 使用系统动态配色；关闭开关或系统不支持时 MUST 使用应用内置浅色/深色配色。在不支持动态取色的设备上进入设置时，应用 MUST 将动态取色强制置为关闭并持久化，使该开关不能保持开启。该设置仅影响配色来源，MUST NOT 改变用户已选择的浅色/深色/跟随系统模式。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/compose/Theme.kt（ThemeManager、AppTheme）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/res/values/strings.xml（键 title_pref_dynamic_color）。

#### Scenario: 支持动态取色的设备切换开关
- **WHEN** 运行 Android 12 及以上的设备开启或关闭动态取色
- **THEN** 开启时界面使用系统动态配色并持久化，关闭时改用内置配色并持久化

#### Scenario: 不支持动态取色的设备
- **WHEN** 运行低于 Android 12 的设备进入 Settings 页面
- **THEN** 动态取色被置为关闭并保存，界面一直使用内置配色

### Requirement: 界面语言选项与默认值
语言选择 MUST 提供 14 个选项，按固定顺序以本族语名称显示：跟随系统（auto）、English（en）、中文简体（zh-rCN）、中文繁體（zh-rTW）、Tiếng Việt（vi）、Русский（ru）、فارسی（fa）、عربي（ar）、Azərbaycanca（az）、বাংলা（bn）、لۊری بختیاری（bqi-rIR）、Português (Brasil)（pt-rBR）、Português (Portugal)（pt-rPT）、پښتو（ps）。默认值 MUST 为跟随系统（auto）。持久化值无法识别时 MUST 回退为跟随系统。对系统语言标签的解析：空白标签 MUST 视为跟随系统；中文且脚本为 Hant 或地区为 TW/HK/MO MUST 映射为中文繁體，其余中文 MUST 映射为中文简体；无法匹配到应用支持语言的 MUST 回退为跟随系统。应用语言资源目录 MUST 覆盖上述全部 13 种具体语言。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/enums/Language.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AppLocaleManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/res/values/strings.xml；V2rayNG/app/src/main/res/values-*/strings.xml（ar、az、bn、bqi-rIR、fa、ps、pt-rBR、pt-rPT、ru、vi、zh-rCN、zh-rTW 及默认 values）。

#### Scenario: 首次使用显示默认跟随系统
- **WHEN** 用户首次安装应用且系统语言为英语
- **THEN** 语言选择显示“跟随系统”，界面语言与系统一致

#### Scenario: 系统语言标签解析边界
- **WHEN** 系统语言为空白、无法匹配或为中文繁体地区
- **THEN** 前两者回退为跟随系统，中文繁体（Hant 或 TW/HK/MO）显示繁体中文，其余中文显示简体中文

### Requirement: 界面语言切换、持久化与迁移
用户选择语言后，应用 MUST 立即以所选语言重建或刷新当前界面，无需手动重启；选择 MUST 持久化并在后续启动中保持。选择“跟随系统” MUST 清除应用级语言覆盖，使界面随系统语言设置；选择具体语言 MUST 仅影响本应用界面。Android 13 及以上 MUST 将既有的旧版语言偏好一次性迁移为系统应用级语言设置，迁移完成后以系统应用级语言设置为准，不再重复迁移；低于 Android 13 的设备 MUST 通过应用内兼容机制达到相同的语言切换效果。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AppLocaleManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AngApplication.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/enums/Language.kt。

#### Scenario: 切换为英语后重启应用
- **WHEN** 用户在语言列表选择 English
- **THEN** 当前界面立即以英语重新显示，关闭并重新启动应用后仍为 English

#### Scenario: 恢复跟随系统
- **WHEN** 用户选择“跟随系统”
- **THEN** 应用清除自身的语言覆盖，界面随系统语言重新显示并持久化该选择

### Requirement: 日志级别
核心日志级别 MUST 可选 debug、info、warning、error、none，默认 MUST 为 warning。应用内日志 MUST 按所选级别过滤，低于所选级别的日志不输出，none MUST 关闭应用日志输出；核心配置 MUST 将所选级别作为内核日志级别传给内核，未设置时使用 warning。启用 HEV TUN 的 VPN 模式下另可配置 HEV TUN 日志级别，可选 error、warn、info、debug，默认 MUST 为 warn；未启用 HEV TUN 或非 VPN 模式时该项 MUST 不可编辑。日志级别修改 MUST 持久化并在下次启动保持。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/util/LogUtil.kt；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt；V2rayNG/app/src/main/res/values/arrays.xml（键 core_loglevel、hev_tunnel_loglevel）。

#### Scenario: 默认日志级别
- **WHEN** 用户未修改过日志设置
- **THEN** 核心日志级别为 warning，HEV TUN 日志级别为 warn，应用日志只输出 warning 及以上级别

#### Scenario: 选择调试级别或关闭日志
- **WHEN** 用户把核心日志级别设为 debug，随后又设为 none
- **THEN** 设为 debug 后输出 debug 及以上日志并传给内核；设为 none 后应用不再输出日志；重启后保持所选值

#### Scenario: 非 HEV TUN 场景
- **WHEN** 当前模式不是 VPN 或未启用 HEV TUN
- **THEN** HEV TUN 日志级别项不可编辑

### Requirement: Logcat 日志查看与刷新
应用 MUST 提供标题为 “Logcat” 的日志页面，展示系统日志缓冲区中标签为 GoLog、应用包名、AndroidRuntime 与 System.err 的日志条目，按时间倒序（最新在前）排列。用户触发刷新时 MUST 重新读取一次系统日志快照；移动端进入页面后通过刷新按钮加载，TV 端进入页面即自动加载一次。每条日志 MUST 展示标签与正文（按 “):” 与 “(” 拆分），长按条目 MUST 将该行复制到剪贴板。读取日志失败（logcat 返回非 0 退出码）MUST 提示 Failure。应用 MUST NOT 自建持久化日志文件或按天保留的日志策略；仅分享时生成临时导出文件。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/LogcatViewModel.kt（loadLogcat）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/LogcatActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/logcat/TvLogcatActivity.kt；V2rayNG/app/src/main/res/values/strings.xml（键 toast_failure）。

#### Scenario: 打开 Logcat 并刷新
- **WHEN** 用户进入 Logcat 页面并点击刷新按钮（或 TV 端进入页面）
- **THEN** 页面加载当前系统日志快照，最新日志显示在最上方，每条包含标签与正文

#### Scenario: 读取日志失败
- **WHEN** 执行 logcat 读取返回非 0 退出码
- **THEN** 页面提示 Failure，不展示伪造的成功结果

#### Scenario: 长按复制单条日志
- **WHEN** 用户长按列表中某一条日志
- **THEN** 该条日志文本被写入剪贴板

### Requirement: Logcat 搜索过滤、复制、分享与清空
Logcat 页面 MUST 提供搜索过滤、复制、分享、清空四个操作。搜索关键字去除首尾空白后为空 MUST 显示全部日志，非空 MUST 只显示包含该关键字的日志行，匹配区分大小写；清空搜索 MUST 恢复全部日志。复制 MUST 将当前过滤后的全部日志按换行连接写入剪贴板并提示 Success。分享 MUST 将当前过滤后的日志以 UTF-8 写入临时文件 v2rayNG_logcat_yyyy-MM-dd_HH-mm-ss.txt（位于应用缓存 shared_logs 目录，写入前清理旧分享文件），并以纯文本经系统分享面板分享，标题与主题为文件名、选择器标题为 “Share log”；分享失败 MUST 提示 Failure。清空 MUST 清空系统日志缓冲区并清空当前列表；清空失败 MUST 提示 Failure。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/LogcatViewModel.kt（clearLogcat、copyLogcat、shareLogcat、filter）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/LogcatActivity.kt；V2rayNG/app/src/main/res/values/strings.xml（键 acc_copy_log、acc_share_log、acc_clear_log、logcat_share、toast_success、toast_failure）。

#### Scenario: 搜索过滤日志
- **WHEN** 用户在搜索框输入关键字
- **THEN** 列表只显示包含该关键字（区分大小写）的日志；清除关键字后恢复显示全部日志

#### Scenario: 复制或分享当前日志
- **WHEN** 在已过滤出若干日志时点击复制或分享
- **THEN** 复制将过滤结果写入剪贴板并提示 Success；分享生成带时间戳的文本文件并打开系统分享面板，失败时提示 Failure

#### Scenario: 清空日志
- **WHEN** 用户点击清空
- **THEN** 系统日志缓冲区被清空，页面当前列表同时被清空

### Requirement: 检查更新入口、版本展示与预发布开关
主抽屉的 Check for update 入口 MUST 打开检查更新页面，页面 MUST 显示当前应用版本信息。页面首次创建时 MUST 自动发起一次检查，并提供手动再次检查的菜单项。页面 MUST 提供 “Check pre-release versions” 开关，默认 MUST 为关闭，切换后 MUST 立即持久化；开启后检查 MUST 以 GitHub releases 列表中的首个条目（预发布通道）作为候选版本，关闭后 MUST 以最新正式发布作为候选版本。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainDrawer.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/CheckUpdateActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/CheckUpdateViewModel.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/UpdateCheckerManager.kt；V2rayNG/app/src/main/res/values/strings.xml（键 update_check_for_update、update_check_pre_release）。

#### Scenario: 首次进入检查更新页
- **WHEN** 用户首次进入 Check update 页面
- **THEN** 页面显示当前版本，并自动发起一次更新检查

#### Scenario: 开启预发布版本检查
- **WHEN** 用户打开 “Check pre-release versions” 开关并重新检查
- **THEN** 开关状态立即保存，检查改为读取 releases 列表首个条目作为候选版本；关闭后恢复只检查最新正式发布

### Requirement: 更新检查来源、版本比较与下载地址
更新检查 MUST 访问 GitHub 仓库 2dust/v2rayNG 的 releases 接口：正式通道读取最新正式发布，预发布通道读取 releases 列表首个条目。请求 MUST 先直连 GitHub，响应为空时再经应用当前配置的本地 HTTP 代理重试，每次超时 MUST 为 5 秒。版本比较 MUST 去除标签前缀 “v” 后按 “.” 分段逐段按数值比较远端版本与当前应用版本（缺失段按 0 计），仅当远端版本更大时 MUST 判定存在更新；相等或更小 MUST 判定无更新。存在更新时 MUST 从该发布的附件中选择与设备首选 ABI 名称匹配（忽略大小写）的 APK 下载地址；F-Droid 发行版 MUST 选择文件名含 fdroid 的附件，其他发行版 MUST 选择文件名不含 fdroid 的附件。预发布列表为空、两次请求均无响应或找不到匹配附件时 MUST 判定检查失败。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/UpdateCheckerManager.kt（checkForUpdate、compareVersions、getDownloadUrl）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/CheckUpdateResult.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（APP_API_URL）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getHttpPort）。

#### Scenario: 发现更高版本并匹配附件
- **WHEN** GitHub 返回的最新正式版本高于当前应用版本，且存在与设备首选 ABI 匹配的附件
- **THEN** 结果为存在更新，包含最新版本号、发布说明原文与匹配的 APK 下载地址（按发行版规则排除或选择 fdroid 附件）

#### Scenario: 版本相同或更低
- **WHEN** GitHub 返回的最新版本小于或等于当前应用版本
- **THEN** 判定为无更新

#### Scenario: 网络失败或缺少兼容附件
- **WHEN** 直连与代理请求均无响应、预发布列表为空，或没有与首选 ABI 匹配的附件
- **THEN** 本次检查判定为失败，不返回可用的更新结果

### Requirement: 更新检查结果提示
发现新版本时，检查更新页 MUST 弹出对话框，标题 MUST 包含最新版本号（格式 “New version found: %s”），正文 MUST 展示发布说明原文且内容可滚动；确认按钮 “Update now” MUST 关闭对话框并以外部浏览器打开下载地址，取消按钮 MUST 直接关闭对话框。无更新时 MUST 提示 “Already on the latest version”。检查过程抛出异常（网络失败、缺少附件等）时 MUST 提示 “Failure” 并记录错误日志。远端数据解析失败导致没有可用发布对象时 MUST 按无更新处理。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/CheckUpdateActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/CheckUpdateViewModel.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/UpdateCheckerManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/dto/CheckUpdateResult.kt；V2rayNG/app/src/main/res/values/strings.xml（键 update_new_version_found、update_now、action_cancel）。

#### Scenario: 弹出新版本对话框
- **WHEN** 检查结果为存在更新
- **THEN** 弹出标题含最新版本号的对话框，展示可滚动的发布说明；点击 “Update now” 关闭对话框并打开下载地址，点击取消仅关闭对话框

#### Scenario: 已是最新版本
- **WHEN** 检查结果判定无更新
- **THEN** 提示 “Already on the latest version”，不弹出更新对话框

#### Scenario: 检查失败
- **WHEN** 检查更新过程中抛出异常（如请求失败或缺少匹配附件）
- **THEN** 提示 “Failure”，不展示版本更新对话框

### Requirement: 关于页面：版本、内核与包名
主抽屉 About 入口 MUST 打开关于页面，页面 MUST 显示版本文本 “v{应用版本名} ({内核库版本})”，其中应用版本名 MUST 取自构建配置，内核库版本 MUST 取自当前加载的内核库；页面 MUST 同时显示应用包名，并将版本与包名居中展示在版本信息区域。TV 端 MUST 提供对应的关于页面并展示相同信息。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/AboutActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/about/TvAboutActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/AboutViewModel.kt（versionText、appIdText）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/compose/Components.kt（VersionInfoBlock）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreNativeManager.kt。

#### Scenario: 打开关于页查看版本信息
- **WHEN** 用户进入 About 页面
- **THEN** 页面显示形如 “v{版本名} ({内核库版本})” 的文本以及应用包名

### Requirement: 关于页面：项目链接、开源许可与译者
关于页面 MUST 提供以下条目并打开对应内容：Source code 打开 https://github.com/2dust/v2rayNG；Feedback 打开 https://github.com/2dust/v2rayNG/issues；Telegram channel 打开 https://t.me/github_2dust；Privacy policy 打开 https://raw.githubusercontent.com/2dust/v2rayNG/master/CR.md（以上由外部浏览器打开）；Open-source licenses 在对话框内以可滚动视图展示本地 open_source_licenses.html，点击 OK 关闭；Translators 打开译者名单页面。上述外部地址 MUST 与应用配置常量一致。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/AboutActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/AboutViewModel.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（APP_URL、APP_ISSUES_URL、TG_CHANNEL_URL、APP_PRIVACY_POLICY）；V2rayNG/app/src/main/assets/open_source_licenses.html；V2rayNG/app/src/main/java/com/v2ray/ang/ui/TranslatorsActivity.kt。

#### Scenario: 查看开源许可
- **WHEN** 用户在关于页面点击 Open-source licenses
- **THEN** 弹出内置可滚动许可对话框，展示本地许可文件内容，点击 OK 关闭

#### Scenario: 打开项目链接
- **WHEN** 用户点击 Source code、Feedback、Telegram channel 或 Privacy policy
- **THEN** 以外部浏览器打开对应的约定地址

### Requirement: 本地配置备份与分享
主抽屉 Backup & Restore 入口 MUST 打开备份恢复页面，页面 MUST 提供 Backup config、Share config、Restore config、Repair profile storage、WebDAV Settings 五个条目。Backup config 选择 Local 时，应用 MUST 先对当前全部本地存储数据做快照并打包为 zip（仅包含快照目录的顶层数据文件），再经系统文件创建界面以默认文件名 “{应用名}_yyyy-MM-dd-HH-mm-ss.zip” 保存到用户所选位置；全部成功 MUST 提示 Success，快照为空、压缩失败或写出异常 MUST 提示 Failure。Share config MUST 生成同格式同命名规则的 zip，并通过系统分享面板以 application/zip 类型分享（授予临时读权限，选择器标题为分享配置），失败 MUST 提示 Failure。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/BackupActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/BackupViewModel.kt（backupConfigurationToCache、backupConfigurationToUri、shareBackup）；V2rayNG/app/src/main/java/com/v2ray/ang/util/ZipUtil.kt（zipFromFolder）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt；V2rayNG/app/src/main/res/values/strings.xml（键 backup_location_local、toast_success、toast_failure）。

#### Scenario: 本地导出配置
- **WHEN** 用户在 Backup config 中选择 Local，并在系统文件界面确认保存位置
- **THEN** 生成包含全部本地存储数据的 zip 文件并写入所选位置，页面提示 Success

#### Scenario: 导出失败
- **WHEN** 本地存储中没有可备份的数据、压缩失败或写文件抛出异常
- **THEN** 页面提示 Failure，不报告备份成功

#### Scenario: 分享配置备份
- **WHEN** 用户点击 Share config 并选择分享目标
- **THEN** 应用生成同格式的 zip 临时文件，通过系统分享面板以 application/zip 分享

### Requirement: 本地配置恢复与校验
Restore config 选择 Local 时，应用 MUST 经系统文件选择器读取用户所选 zip，先完整解压到临时目录并通过校验，再以备份内容整体覆盖恢复本地存储数据；该流程 MUST NOT 提供逐项合并或冲突选择。解压校验 MUST 拒绝：非 zip 或损坏的归档、压缩包大于 128 MiB、条目数超过 32、单条目解压后大于 128 MiB、解压总量大于 256 MiB、压缩比大于 1000、非 STORED/DEFLATED 压缩方法、空条目名、重复目标路径、非空目录条目、大小未知的条目、解析到目标目录之外的路径、位于文件之下的条目、实际解压字节数与声明不符、目标目录非空，以及未恢复出任何存储文件的情况。校验或恢复失败 MUST 提示 Failure 且 MUST NOT 报告成功；成功 MUST 提示 Success，重新加载 WebDAV 配置状态、刷新分组标签数据、请求按需重启服务，并重新初始化应用设置使其立即生效。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/BackupActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/BackupViewModel.kt（performRestore）；V2rayNG/app/src/main/java/com/v2ray/ang/util/ZipUtil.kt（unzipToFolder、validateEntries、extractEntries）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt；V2rayNG/app/src/main/res/values/strings.xml（键 toast_success、toast_failure）。

#### Scenario: 恢复合法备份
- **WHEN** 用户选择由本应用导出的合法 zip 文件
- **THEN** 备份被解压校验后覆盖恢复本地存储，提示 Success，分组页与设置状态刷新并按需重启服务

#### Scenario: 恢复非法或超限归档
- **WHEN** 所选文件不是合法 zip、包含越界路径、条目或体积超限，或未包含可恢复的存储文件
- **THEN** 恢复失败并提示 Failure，本地现有数据不被该归档覆盖

### Requirement: WebDAV 配置与云端备份/恢复
WebDAV Settings 对话框 MUST 提供 URL、用户名、密码（明文可见）、远端路径四个输入项；保存时 MUST 去除 URL、用户名、远端路径的首尾空白，用户名为空时保存为空，远端路径为空时回退为 backups，密码按原样保存；保存成功 MUST 提示 Success，保存失败 MUST 提示 Failure 并记录错误日志。Backup config 或 Restore config 选择 WebDAV 时 MUST 使用已保存的 WebDAV 配置；未配置或 URL 为空 MUST 提示 “Please configure WebDAV first.”。云端备份 MUST 以固定文件名 backup_ng.zip 上传到远端路径下；云端恢复 MUST 先下载该固定文件，再执行与本地恢复相同的解压校验、覆盖恢复和结果处理。下载失败、解压失败或恢复失败 MUST 提示 Failure。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/BackupActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/BackupViewModel.kt（saveWebDavConfig、backupConfigurationToWebDAV、restoreConfigurationFromWebDAV）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/WebDavManager.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（WEBDAV_BACKUP_DIR、WEBDAV_BACKUP_FILE_NAME）；V2rayNG/app/src/main/res/values/strings.xml（键 title_webdav_config_setting_unknown、backup_location_webdav、toast_success、toast_failure）。

#### Scenario: 未配置 WebDAV 时选择云端操作
- **WHEN** 用户在 Backup config 或 Restore config 中选择 WebDAV，且尚未配置或 URL 为空
- **THEN** 页面提示 “Please configure WebDAV first.”，不发起上传或下载

#### Scenario: WebDAV 备份与恢复
- **WHEN** 用户已保存有效 WebDAV 配置并执行云端备份或云端恢复
- **THEN** 备份把 zip 以 backup_ng.zip 上传到远端路径并提示成功或失败；恢复下载该文件并按本地恢复流程校验、覆盖并给出 Success 或 Failure 提示

### Requirement: 配置存储修复（清理未使用配置数据）
备份恢复页面 MUST 提供 Repair profile storage 条目（说明为移除未使用的配置数据）。点击后 MUST 弹出确认对话框说明操作影响，用户确认后 MUST 只移除不再被任何分组引用的服务器配置数据，仍被分组引用的数据 MUST 保留；用户取消时 MUST NOT 做任何改动。无法安全判定哪些数据未使用时 MUST 提示 “Profile storage could not be safely classified. Nothing was removed.” 且不删除任何数据；成功 MUST 提示已移除数量（“Unused profiles removed: %1$d”）；执行异常 MUST 提示 Failure。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/BackupActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/BackupViewModel.kt（cleanupProfileStorage）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（removeOrphanedServerProfiles）；V2rayNG/app/src/main/res/values/strings.xml（键 title_profile_storage_cleanup、message_profile_storage_cleanup、toast_failure）。

#### Scenario: 确认清理孤立配置
- **WHEN** 用户在确认对话框中确认修复配置存储，且存在可安全判定的未引用配置
- **THEN** 未被任何分组引用的配置被移除，仍被引用的配置保留，并提示移除的数量

#### Scenario: 取消或无法判定
- **WHEN** 用户取消确认，或存储无法被安全分类
- **THEN** 不删除任何数据；无法分类时提示 “Profile storage could not be safely classified. Nothing was removed.”

### Requirement: 其他应用级入口与设置
主抽屉 Promotion 入口 MUST 打开外部推广页面（由应用内配置的推广地址解码得到，并附加当前时间戳参数以避免缓存），打开后 MUST NOT 进入设置页。Advanced 分组 MUST 提供 System VPN settings 入口，仅当系统可处理该设置 Intent 时显示；无法打开时 MUST 提示 “System VPN settings are unavailable.”。Advanced 分组 MUST 提供并持久化：测速地址（默认取内置测速地址）、真实延迟测试并发数（默认 16，合法范围 1–128，越界截断到边界，非法输入回退为 16）、IP 查询 API 地址（默认取内置地址）、测试后自动移除无效配置（默认关闭）、测试后自动排序（默认关闭）。截至本基线，应用未提供“一键重置全部设置”的入口。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainDrawer.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SettingsViewModel.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getRealPingConcurrency）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt；V2rayNG/app/src/main/res/values/strings.xml（键 title_pref_promotion）。

#### Scenario: 点击抽屉中的 Promotion
- **WHEN** 用户点击主抽屉的 Promotion
- **THEN** 以外部浏览器打开带时间戳参数的推广地址，不切换到设置页

#### Scenario: 系统不支持 VPN 设置页
- **WHEN** 当前系统无法处理系统 VPN 设置 Intent，用户在 Advanced 分组点击 System VPN settings
- **THEN** 提示 “System VPN settings are unavailable.”

#### Scenario: 设置真实延迟测试并发数
- **WHEN** 用户输入真实延迟测试并发数
- **THEN** 合法值 1–128 被保存并生效，超出范围的值被截断到 1 或 128，非数字输入回退为 16

#### Scenario: 开启测试后的自动处理
- **WHEN** 用户开启测试后自动移除无效配置或测试后自动排序
- **THEN** 开关状态立即持久化并在后续测速流程中生效

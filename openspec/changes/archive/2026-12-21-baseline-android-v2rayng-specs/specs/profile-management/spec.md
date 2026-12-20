# profile-management Spec Delta

## Purpose
定义 Android 原版 v2rayNG 对代理配置（Profile）与订阅分组（Group）的数据模型、持久化、主界面列表展示、筛选排序、延迟测试及配置增删改查等可观察行为基线。订阅的拉取/更新/流量信息归 subscription-management，分享链接的编码与解析格式归 profile-import，本域只描述入口与衔接。

## ADDED Requirements

### Requirement: 配置数据模型与 GUID 持久化
每条配置（Profile）SHALL 以 GUID 为主键持久化，记录配置版本、协议类型、所属分组（订阅 ID）、添加时间、备注、描述、地址、端口、凭据、传输与安全参数、策略组/代理链成员、浏览器拨号模式等字段。协议类型 SHALL 至少覆盖 VMESS、CUSTOM、SHADOWSOCKS、SOCKS、VLESS、TROJAN、WIREGUARD、HYSTERIA2、HYSTERIA、HTTP、MASQUE、POLICYGROUP、PROXYCHAIN、CUSTOM_OUTBOUND。保存时 GUID 为空 MUST 生成新的 UUID；同一 GUID 再次保存 MUST 覆盖原记录且不得在分组索引中重复出现。新增配置的 GUID MUST 插入其所属分组索引的头部。分组索引 MUST 按分组分别保存 GUID 的有序列表；`subscriptionId` 为空 MUST 归入默认分组 `__default_subscription__`。当系统不存在任何选中项时，保存新配置后 MUST 自动把该配置设为选中项。读取空白 GUID 或已不存在的 GUID MUST 返回空。写入失败 MUST 视为保存失败（抛出存储错误），不得静默宣告成功。批量替换某分组的配置时（订阅更新入口），若旧选中配置能在新批次中按备注/地址/端口/密码匹配到替代项，选中项 MUST 迁移到替代项；未被替代且不再被任何分组引用的旧配置载荷 MUST 被清理，被其他分组引用的载荷 MUST 保留。

#### Scenario: 新增配置自动获得 GUID 并置于分组首位
- **WHEN** 用户在某分组下保存一条新配置且 GUID 为空
- **THEN** 系统生成新 GUID，把该 GUID 插入该分组索引首位，并写入完整的 ProfileItem 记录

#### Scenario: 无选中项时首条保存的配置自动选中
- **WHEN** 当前没有选中任何配置，用户保存了一条新配置
- **THEN** 该配置的 GUID 被记录为选中项

#### Scenario: 读取不存在的配置
- **WHEN** 以空白 GUID 或从未保存过的 GUID 读取配置
- **THEN** 返回空结果，不抛出异常

依据：V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/ProfileItem.kt（ProfileItem）；V2rayNG/app/src/main/java/com/v2ray/ang/enums/EConfigType.kt（EConfigType）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DEFAULT_SUBSCRIPTION_ID）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeServerConfig、decodeServerConfig、decodeServerList、decodeAllServerList、saveServerProfiles、moveServerInGroup、removeServer）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/ProfileReplacement.kt（findSelectedReplacement、findRemovablePayloads、findKeptGroups）。

### Requirement: 分组列表、顺序与“全部”标签
主界面的分组即订阅列表，SHALL 按订阅顺序（SUB_IDS）展示为横向标签栏；仅当分组数大于 1 时显示标签栏，点击或横向滑动可切换。每个分组标签 SHALL 显示分组备注；当该分组内配置数大于 0 时显示数量徽标，为 0 时不显示。“全部”分组（ID 为空字符串）的标签 MUST NOT 显示数量徽标。当设置项“Show an \"All\" group tab”开启时，系统 MUST 在分组列表最前追加一个标签文案为“All”的“全部”分组，其内容为所有分组配置的并集（默认分组的配置在前，随后按订阅顺序依次拼接；若默认分组 ID 已在订阅顺序中则不重复前置）。该设置默认关闭。订阅管理页 SHALL 支持拖动调整分组顺序并持久化。若当前没有任何分组，主界面 MUST NOT 展示分组标签与配置列表（仍保留底部连接栏）；分组内没有配置时该分组列表为空。

#### Scenario: 开启“全部”分组
- **WHEN** 用户在设置中开启“Show an \"All\" group tab”并返回主界面
- **THEN** 标签栏首位出现“All”标签且不显示计数徽标，其列表包含默认分组与各订阅分组的全部配置

#### Scenario: 分组为空
- **WHEN** 某分组下没有任何配置
- **THEN** 选中该分组时列表为空，该分组标签不显示数量徽标

#### Scenario: 拖动调整分组顺序
- **WHEN** 用户在订阅管理页把分组 A 拖到分组 B 之后
- **THEN** 新的分组顺序被持久化，主界面标签与“全部”聚合顺序随之改变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（getSubscriptions、setupGroupTab、resolveSelectedGroup）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainGroupTab.kt（GroupTabBar、GroupTabItem）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（MainScreen）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（decodeSubscriptions、decodeSubsList、decodeAllServerList）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（move）；res/values/strings.xml 键 filter_config_all、title_pref_group_all_display。

### Requirement: 分组切换、当前分组记忆与定位选中配置
当前分组 ID SHALL 持久化为缓存设置 `cache_subscription_id`（可为空，代表“全部”）。应用启动或刷新分组时：若无分组，当前分组 MUST 为空；若已缓存 ID 仍存在于分组列表则保持；否则 MUST 回退到第一个分组并把回退结果写回缓存。切换到某分组时 MUST 忽略不存在的分组 ID；合法切换 MUST 更新当前分组、写回缓存并加载该分组配置，同时对当前搜索关键字生效。手动定位选中配置时，系统 MUST 根据选中配置的 `subscriptionId`（空值视为默认分组）找到其所属分组；仅当该分组存在于可见分组列表时，才切换到该分组并滚动到选中配置所在行，找不到时不做任何跳转。

#### Scenario: 记住上次选择的分组
- **WHEN** 用户切换到分组 B 后重新打开应用
- **THEN** 应用仍选中分组 B 并展示其配置

#### Scenario: 缓存的分组已被删除
- **WHEN** 缓存的分组 ID 不在当前分组列表中
- **THEN** 应用选中第一个分组并更新缓存

#### Scenario: 定位选中的配置
- **WHEN** 用户在其他分组下执行“Find selected configuration”且选中配置属于分组 A
- **THEN** 应用切换到分组 A 并把列表滚动到该配置所在行（首个位置贴顶，其余约为视口高度三分之一处）

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（resolveSelectedGroup、subscriptionIdChanged、triggerLocateSelectedServer、locateProfileGroupId、getSelectedSubscriptionId、setSelectedSubscriptionId）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（LaunchedEffect 分组切换）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainServerPager.kt（LocateTargetEffect）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（CACHE_SUBSCRIPTION_ID）；res/values/strings.xml 键 title_locate_selected_config。

### Requirement: 分组新建与编辑校验
订阅管理页 SHALL 提供新增分组入口；新增与编辑共用同一编辑表单。分组备注 MUST 非空（空白视为错误并阻止保存）。URL 可选；非空时 MUST 为合法 URL，且在不允许不安全 URL 时 MUST 为合法订阅 URL，否则提示“Invalid URL”并阻止保存。开启自动更新时，更新间隔 MUST 不小于 15 分钟，否则提示“Invalid update interval. Minimum is 15 minutes.”并阻止保存。新建分组保存时 MUST 生成新 GUID 并加入订阅顺序末尾；编辑已有分组 MUST 保留其添加时间、最近更新时间与流量用量元数据。保存成功后 MUST 给出成功提示、触发布局刷新，并交由订阅管理执行一次订阅同步（同步行为归 subscription-management）。重命名分组即通过编辑备注完成。分组还包含启用开关、User-Agent、请求头、过滤表达式、更新间隔等字段，均由编辑表单维护。

#### Scenario: 备注为空不能保存
- **WHEN** 用户留空备注并点击保存分组
- **THEN** 表单标记备注错误，不创建也不更新分组

#### Scenario: 非法 URL 或过短更新间隔
- **WHEN** 用户填写了非法 URL，或开启自动更新但间隔小于 15 分钟
- **THEN** 表单分别显示“Invalid URL”或“Invalid update interval. Minimum is 15 minutes.”，保存被阻止

#### Scenario: 重命名分组
- **WHEN** 用户把已有分组备注由“工作”改为“办公”并保存
- **THEN** 分组以新备注显示在标签与原位置，添加时间与流量用量等元数据保持不变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubSettingActivity.kt（onAddClick、onEditSub）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（SubEditScreen 保存校验与删除确认）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（invalidSettings、saveSubscriptionWithCurrentMetadata、saveSubscription、getProfileSuggestions）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（update）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeSubscription）；res/values/strings.xml 键 toast_invalid_url、toast_invalid_update_interval、title_sub_setting、sub_setting_remarks、sub_setting_url、title_pref_auto_update_interval、acc_add_subscription。

### Requirement: 分组删除、级联清理与默认分组兜底
删除分组时，若设置项“Delete config confirmation”开启 MUST 先弹出确认对话框（文案“Are you sure you want to delete this subscription group?”，并显示分组名称）；关闭时 MUST 直接删除。删除 MUST 取消该分组进行中的订阅更新任务、移除分组记录及其在订阅顺序中的位置、删除该分组索引下的全部配置载荷与延迟测速附属信息；若被删配置中包含当前选中项，选中记录 MUST 被清除。删除后若已不存在任何订阅分组，系统 MUST 自动创建一个 ID 为 `__default_subscription__`、备注为“Default”的默认分组，以保证主界面始终至少有一个可承载手动配置的分组。

#### Scenario: 开启确认后删除分组
- **WHEN** 开启删除确认并确认删除分组 A
- **THEN** 分组 A 及其全部配置、测速结果被删除，若被删的是最后一个分组则出现备注为“Default”的默认分组

#### Scenario: 关闭确认后直接删除分组
- **WHEN** 关闭删除确认且删除分组 A
- **THEN** 不显示对话框，分组 A 立即被删除

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（SubEditScreen 删除确认）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubSettingActivity.kt（removeSub、SubSettingScreen 拖动删除确认）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（remove、removeInBackground、setEnabled）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（deleteSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（removeSubscriptionWithDefault）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（removeSubscription、removeServerViaSubid）；res/values/strings.xml 键 confirm_delete_subscription_group、title_pref_confirm_remove、acc_delete。

### Requirement: 新增与编辑配置的校验、保存入组及编辑入口
主界面 MUST 提供新增配置菜单（二维码、剪贴板、本地文件导入归 profile-import；手动新增含策略组、代理链及各协议表单）。编辑某条配置时 MUST 按其协议类型打开对应编辑器：CUSTOM/CUSTOM_OUTBOUND 打开自定义配置编辑器，POLICYGROUP 打开策略组编辑器，PROXYCHAIN 打开代理链编辑器，其余协议打开各自的表单编辑器，并把 GUID、运行状态、协议类型与当前分组 ID 传入。保存配置时 MUST 校验：备注非空、地址非空、端口为大于 0 的整数（HYSTERIA2 可省略端口）；VMESS、VLESS、TROJAN、SHADOWSOCKS、HYSTERIA2 的密码非空；TROJAN 必须已设置传输安全；自定义扩展 JSON（xhttpExtra、finalMask、xdriveExtra）非空时必须是合法 JSON，否则分别提示对应字段错误并阻止保存。校验通过后描述字段 MUST 被刷新为自动生成的脱敏地址描述；新配置若 `subscriptionId` 为空且当前分组非空 MUST 归入当前分组。保存成功 MUST 提示成功并返回列表；编辑器返回“已保存”或“已删除”结果时主界面 MUST 刷新分组，若保存的是当前选中配置或编辑器声明需要重启服务 MUST 重启服务使改动生效。在编辑器中删除配置时，GUID 为空或等于当前选中项 MUST 被拒绝并提示“Action not allowed”；否则删除并返回“已删除”。

#### Scenario: 新建配置的必填校验
- **WHEN** 用户在某协议表单中留空备注、地址或端口（非 HYSTERIA2）后点击保存
- **THEN** 对应字段被标记错误，配置不会保存

#### Scenario: 密码或 JSON 扩展非法
- **WHEN** 用户保存 VLESS 配置但密码为空，或填写的 xhttpExtra 不是合法 JSON
- **THEN** 保存被阻止并给出对应提示

#### Scenario: 在当前分组下新建配置
- **WHEN** 当前选中分组是“工作”且用户在该分组下新增并成功保存一条配置
- **THEN** 新配置归属“工作”分组并出现在该分组列表首位，描述字段为脱敏地址与端口

#### Scenario: 编辑器中删除当前选中配置
- **WHEN** 用户编辑的正是当前选中配置并在编辑器中执行删除
- **THEN** 删除被拒绝并提示“Action not allowed”，配置保持不变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（importManually、editServer、profileEditorLauncher）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/ServerViewModel.kt（loadConfig、validateBasicConfig、validateCommonConfig、saveServer、deleteServer）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainImportMenu.kt（ImportMenuAction、ShareMethodDialog、ServerMenuAction.dispatch）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（generateDescription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeServerConfig、removeServer）；res/values/strings.xml 键 toast_action_not_allowed、toast_success。

### Requirement: 主界面配置列表行展示字段
每条可见配置 SHALL 渲染为一行，包含：① 备注（主标题，最多两行、超出省略）；② 统计描述：优先使用配置的 `description`，为空时使用自动生成的脱敏地址描述（IPv4 隐藏最后一段、含冒号的地址保留前两段后加掩码，格式为“地址 : 端口”，地址与端口均为空时为空字符串）；③ 协议描述：复杂类型（CUSTOM、CUSTOM_OUTBOUND、POLICYGROUP、PROXYCHAIN）仅显示协议枚举名；其他类型显示协议枚举名，并在网络字段非空且非 tcp 时追加网络，在安全字段非空时追加安全（security 为 tls 且 insecure 为 true 时显示“tls insecure”），以“ / ”连接；④ 延迟文本：`testDelayMillis` 为 0 时显示为空，否则显示“<毫秒数> ms”，失败值（负数，如 -1）以红色显示；⑤ 订阅徽标：仅在“全部”分组中，对属于订阅的配置显示其订阅备注首字符的大写圆形徽标，无订阅时不显示。被选中的行 MUST 以主题色竖条标识并在无障碍语义中声明为已选中。分组索引中无法解析为配置的 GUID MUST 被跳过而不显示错误行。

#### Scenario: 普通协议配置行
- **WHEN** 某配置备注为“香港 01”，协议为 VLESS、网络为 ws、安全为 tls 且 insecure 为 true，尚未测速
- **THEN** 该行显示备注、脱敏地址与端口、“VLESS / ws / tls insecure”，延迟区域为空

#### Scenario: 测速失败结果
- **WHEN** 某配置持久化的延迟结果为 -1
- **THEN** 该行延迟位置以红色显示“-1 ms”

#### Scenario: “全部”分组下的订阅徽标
- **WHEN** 在“全部”分组中显示一条属于备注以“Office”开头的订阅的配置
- **THEN** 该行显示大写字母“O”的订阅徽标

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainServerPager.kt（ServerRowUiModel、buildServerRowUiModel、serverProtocolDescription、ServerListItem）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（buildServerRows、buildServersCache、applyKeywordFilter）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（generateDescription）；V2rayNG/app/src/main/java/com/v2ray/ang/extension/_Ext.kt（isComplexType）；res/values/strings.xml 键 server_test_delay_value、acc_selected_server。

### Requirement: 显示偏好（双列布局与删除确认）
设置项“Use two-column layout”（`pref_double_column_display`，默认关闭）SHALL 持久化并控制主界面列表布局。关闭时 SHALL 为单列列表，每行内联显示“分享”“编辑”“删除”三个操作按钮（点击分享按钮打开分享方式选择）；开启时 SHALL 为双列网格，每行仅显示“更多”按钮，点击后打开包含分享方式、编辑、删除的完整菜单。设置项“Delete config confirmation”（`pref_confirm_remove`，默认关闭）开启时，单条删除 MUST 先弹出带配置名称的确认框（“Are you sure you want to delete this profile?”），取消则不删除；关闭时 MUST 直接删除。返回主界面时上述偏好 MUST 从持久化设置刷新；切换双列或“全部”分组开关后 MUST 触发分组列表重建。

#### Scenario: 切换为双列显示
- **WHEN** 用户开启双列布局并返回主界面
- **THEN** 配置以两列网格展示，每行操作收拢到“更多”菜单中

#### Scenario: 开启确认后的单条删除
- **WHEN** 开启删除确认，用户在某配置行点击删除并确认
- **THEN** 弹出显示该配置名称的确认框，确认后配置被删除；取消则列表不变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（rememberMmkvBool 绑定、双列/全部开关回调）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_DOUBLE_COLUMN_DISPLAY、PREF_CONFIRM_REMOVE、PREF_GROUP_ALL_DISPLAY）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（refreshUiSettings、getConfirmRemove、getDoubleColumnDisplay）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（MainDialogs、removeServer）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainServerPager.kt（ServerListItem）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainDialogs.kt（MainDialogs）；res/values/strings.xml 键 title_pref_double_column_display、title_pref_confirm_remove、confirm_delete_profile。

### Requirement: 关键字搜索与过滤
主界面顶栏 SHALL 提供搜索开关与输入框（占位文案“Search”）；输入关键字 MUST 保存到界面可恢复状态并在停止输入约 300ms 后应用到所有已缓存分组的列表。关键字 MUST 先去除首尾空白：为空时不作过滤；非空时作为不区分大小写的正则表达式，对备注、描述、服务器地址、协议枚举名（如 VLESS）四个字段做非锚定匹配。若关键字不是合法正则，MUST 视为不过滤并返回全部配置。只保留匹配配置；分组处于过滤态时不得手动排序。关闭搜索 MUST 以空关键字清除过滤并恢复全部配置。搜索词在界面重建后 MUST 被恢复并继续生效。

#### Scenario: 按备注或协议名过滤
- **WHEN** 用户输入“vless”或某备注片段
- **THEN** 约 300ms 后各分组只显示备注、描述、地址或协议名匹配的配置（不区分大小写）

#### Scenario: 清空搜索
- **WHEN** 用户清空搜索框或关闭搜索
- **THEN** 过滤解除，列表恢复显示当前分组全部配置

#### Scenario: 非法正则表达式
- **WHEN** 用户输入不构成合法正则的关键字（如未闭合的括号）
- **THEN** 不抛出错误，列表仍显示全部配置

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（filterConfig、applyKeywordFilter、updateGroupUi、SEARCH_QUERY_KEY）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainTopBar.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（searchQuery 与 onSearchClose）；res/values/strings.xml 键 menu_item_search。

### Requirement: 分组内配置手动排序
在具体分组（非“全部”）且没有搜索关键字、列表未处于过滤态时，用户 SHALL 可以拖拽配置行调整顺序。顺序 MUST 按 GUID 记录并持久化到该分组的完整索引（而不是以界面位置或过滤后的快照覆盖索引）。处于“全部”分组、存在搜索关键字或过滤态时 MUST NOT 允许拖拽排序。持久化失败时界面 MUST 从持久化数据重新加载以回滚为已保存顺序。手动排序只改变该分组的索引顺序，不改变配置所属分组与内容。

#### Scenario: 在具体分组中拖拽
- **WHEN** 用户在没有搜索关键字的“工作”分组中把第三条配置拖到第一条
- **THEN** 新顺序按 GUID 持久化到“工作”分组索引，重新进入后仍保持该顺序

#### Scenario: 过滤态下禁止拖拽
- **WHEN** 用户在“全部”分组或存在搜索关键字时尝试拖拽配置
- **THEN** 不改变任何配置顺序，也不写入存储

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（moveServer、moveServerInGroup）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainServerPager.kt（ServerGroupUiState.canReorder、moveServer）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（moveServerInGroup、decodeServerList）；V2rayNG/app/src/main/java/com/v2ray/ang/extension/ListExt.kt（moveGuid、moveItem）。

### Requirement: 选中配置、启动连接与删除保护
点击配置行 MUST 选中该配置：若与当前选中项不同，MUST 持久化新的 selectedGuid、更新界面选中态，并在服务运行中重启服务使新选择生效；点击已选中的配置 MUST 不做任何变更。选中项是全局唯一的，不随分组切换改变，并在应用重启后保持。用户启动连接时若没有选中项，MUST 提示“Select a config”且不启动服务；存在选中项时才按当前模式的权限与流程启动（服务启停本身归其他能力域）。单条删除（列表行、分享菜单、编辑器）对当前选中配置 MUST 被拒绝并提示“Action not allowed”，配置保持存在。删除非选中配置 MUST 从所属分组索引、配置载荷与测速附属信息中移除。批量删除不适用该保护；经单条/批量删除路径删除到选中配置时 MUST 清除选中记录。

#### Scenario: 切换到另一条配置
- **WHEN** 服务运行中，用户点击另一条未选中的配置
- **THEN** 选中项更新并持久化，服务使用新选中配置重启

#### Scenario: 未选中任何配置时启动
- **WHEN** 当前没有选中配置，用户点击启动
- **THEN** 提示“Select a config”，不启动服务

#### Scenario: 删除选中配置
- **WHEN** 用户对当前选中配置执行单条删除
- **THEN** 提示“Action not allowed”，该配置及其选中状态保持不变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（setSelectServer、startV2Ray）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（updateSelectedGuid、refreshSelectedGuid、removeServerAndRefresh）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（getSelectServer、setSelectServer、removeServer、removeServers）；res/values/strings.xml 键 title_file_chooser、toast_action_not_allowed。

### Requirement: 批量延迟测试（真实延迟与 TCPing）
主界面“更多”菜单 SHALL 提供“Test real delays”（真实延迟）与“Test TCP delays (TCPing)”（TCP 连通延迟）两个批量测试入口。批量测试范围 MUST 为当前分组中当前可见的配置（搜索有效时仅测试匹配的可见行；处于“全部”分组且无搜索时为所有分组的配置）；没有可测配置时 MUST 不启动测试。开始新一批测试 MUST 先取消上一批，并把本次测试配置的界面与已持久化延迟结果重置为 0（未测/显示为空）。真实延迟对每条配置：若为非复杂类型、非 HYSTERIA2、非 WIREGUARD、安全层非 h3 且地址非空、端口为数字，先用 1000ms 超时完成 TCP 连接预检，失败直接记为 -1；预检通过后生成测速用核心配置（失败记 -1），再向真实延迟测试 URL 测量出站延迟。自定义配置（CUSTOM）的真实延迟测量 MUST 全局串行执行。TCPing 仅对满足上述条件的配置返回 TCP 连接耗时（毫秒），不满足条件或连接失败返回 -1。批量测试的并发数 MUST 取设置项“Concurrent real-delay tests”，缺省 16，取值范围裁剪到 1–128；TCPing 工作线程数为该并发数的两倍。每条结果产生后 MUST 立即持久化到该配置的附属信息并按 GUID 上报界面；界面 MUST 合并刷新（约 500ms 节流）且不因乱序或重复而丢失；测试期间状态区 MUST 显示测试中并展示剩余进度计数；全部完成后状态恢复为已连接/未连接。

#### Scenario: 真实延迟测试当前分组
- **WHEN** 用户在“工作”分组（无搜索）点击“Test real delays”
- **THEN** 该分组全部配置的旧延迟被清空，系统按并发设置逐条测量并回填毫秒数或 -1，完成后结果已持久化，重启应用仍可见

#### Scenario: 搜索状态下只测可见配置
- **WHEN** 用户输入关键字过滤后点击“Test real delays”
- **THEN** 仅匹配当前关键字的配置被测试，其他配置的延迟结果保持不变

#### Scenario: 测试范围为空
- **WHEN** 当前分组没有配置或过滤后无匹配配置时点击批量测试
- **THEN** 不进入测试状态，不发送测试请求

#### Scenario: 不可直连协议的 TCPing
- **WHEN** 对 HYSTERIA2、WIREGUARD 或复杂类型配置执行 TCPing
- **THEN** 不进行 TCP 预检，直接记录结果 -1

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（testAllRealPing、onAction、queueTestResult、flushPendingTestResults、handleServiceEvent、TEST_RESULT_FLUSH_INTERVAL_MS）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainImportMenu.kt（MoreMenuContent、MainMoreMenuAction）；V2rayNG/app/src/main/java/com/v2ray/ang/service/RealPingWorkerService.kt（RealPingWorkerService.start、startRealPing、startTcping、RealPingExecutionLimiter）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreTestService.kt（handleMeasureStart、handleWorkerEvent）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getRealPingConcurrency、getDelayTestUrl）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeServerTestDelayMillis、clearAllTestDelayResults、decodeServerAffiliationInfo）；res/values/strings.xml 键 title_real_ping_all_server、title_ping_all_server、connection_running_task_left。

### Requirement: 单条当前配置的连通性测试展示
当服务正在运行时，用户点击底部状态栏的测试入口 SHALL 对当前选中配置发起单条连通性测试；未运行时 MUST 不发起。测试期间状态 MUST 显示“测试中”。测量先使用真实延迟测试 URL，结果为 -1 时 MUST 改用备用地址 `https://www.google.com/generate_204` 再测一次。结果延迟大于等于 0 时状态文案 MUST 为“Connection succeeded in <n> ms”；若能获取出口 IP 信息，MUST 追加一行“(国家或地区或 unknown) IP 地址”。结果小于 0 时状态文案 MUST 为“Connection test failed: <错误详情>”，无详情时使用“no details available”，且不追加 IP 信息。单条测试结果仅用于状态展示，MUST NOT 写入配置的持久化延迟字段。若请求未被服务处理，MUST 退出测试中状态。

#### Scenario: 单条测试成功
- **WHEN** 服务运行中用户点击状态栏测试且延迟为 120ms，并获取到出口 IP 信息
- **THEN** 状态显示“Connection succeeded in 120 ms”，下一行显示“(国家/地区或 unknown) IP”

#### Scenario: 单条测试失败
- **WHEN** 两次测量均返回 -1 且无错误详情
- **THEN** 状态显示“Connection test failed: no details available”

#### Scenario: 服务未运行
- **WHEN** 服务未运行，用户点击状态栏测试入口
- **THEN** 不发起测量，不进入测试中状态

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（handleLayoutTestClick）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（testCurrentServerRealPing、testCurrentServerRealPingService、formatStatus、formatConnectionTestResult、handleServiceEvent）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（measureV2rayDelay）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/ConnectionTestResult.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DELAY_TEST_URL2）；res/values/strings.xml 键 connection_test_available、connection_test_error、connection_test_empty_message、server_test_delay_value、value_unknown、connection_test_testing。

### Requirement: 延迟测试相关设置（测速 URL、并发数、测后自动处理）
设置页 SHALL 提供以下持久化设置：“Real delay test URL”（`pref_delay_test_url`，默认 `https://www.gstatic.com/generate_204`，应用初始化时若缺失或为空 MUST 写入默认值）、“Concurrent real-delay tests”（`pref_real_ping_concurrency`，默认 16，数值输入）、“Auto delete invalid config after testing”（`pref_auto_remove_invalid_after_test`，默认关闭）、“Auto sort after testing”（`pref_auto_sort_after_test`，默认关闭）。批量真实延迟测试正常结束时，若测试目标为具体分组且自动删除无效配置已开启，MUST 删除该分组中持久化结果为负数的配置；若自动排序已开启，MUST 按测试结果对该分组重排。测试被取消时 MUST NOT 触发上述自动删除或自动排序。真实延迟测试使用当前保存的测试 URL。

#### Scenario: 测速 URL 缺省
- **WHEN** 应用首次初始化且未保存过测速 URL
- **THEN** 测速 URL 为 `https://www.gstatic.com/generate_204`，后续真实延迟测试使用该地址

#### Scenario: 开启测后自动删除与自动排序
- **WHEN** 自动删除与自动排序均已开启，用户在分组 A 完成一批真实延迟测试
- **THEN** 分组 A 中结果为 -1 的配置被删除，剩余配置按延迟升序重排

#### Scenario: 取消测试不触发自动处理
- **WHEN** 自动删除已开启，测试进行中被取消
- **THEN** 不删除任何结果为负数的配置

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（SettingsEditItem、SettingsSwitchItem 绑定）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getDelayTestUrl、getRealPingConcurrency、ensureDefaultSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_DELAY_TEST_URL、DELAY_TEST_URL、PREF_REAL_PING_CONCURRENCY、PREF_AUTO_REMOVE_INVALID_AFTER_TEST、PREF_AUTO_SORT_AFTER_TEST）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreTestService.kt（handleWorkerEvent 的 RealPingEvent.Finish 分支）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（removeInvalidServer、sortByTestResultsForSub）；V2rayNG/app/src/main/java/com/v2ray/ang/service/RealPingWorkerService.kt（startRealPing）；res/values/strings.xml 键 title_pref_delay_test_url、title_pref_real_ping_concurrency、title_pref_auto_remove_invalid_after_test、title_pref_auto_sort_after_test。

### Requirement: 批量测试的取消、迟到结果隔离与收尾
开始新一批测试、用户在测试通知中点击“取消”、或主界面销毁时，MUST 取消正在进行的所有测试任务并丢弃尚未合并到界面的待处理结果。取消后 MUST 忽略来自旧请求的结果与完成事件（按请求 ID 归属），状态 MUST 恢复为“已连接”（服务运行中）或“未连接”，并清除测试中状态。取消前已由测试服务持久化的结果 MUST 保留。正常完成时，界面 MUST 清理缓存并重新加载所有分组，以补齐服务端已保存但界面尚未合并的结果。

#### Scenario: 测试中开始新一批
- **WHEN** 一批测试尚未结束时用户再次点击批量测试
- **THEN** 上一批被取消且其迟到结果被忽略，新一批以新的请求 ID 开始并按当前可见配置重新计算

#### Scenario: 通知栏取消测试
- **WHEN** 用户在测试通知中点击“取消”
- **THEN** 测试任务被取消，进度状态恢复为已连接或未连接，取消后到达的旧请求结果不更新列表

#### Scenario: 离开主界面
- **WHEN** 用户退出主界面导致 ViewModel 被清理
- **THEN** 进行中的批量测试被取消

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（cancelAllPing、cancelPendingTestResults、onTestsFinished、handleServiceEvent、onCleared、updateRunningState）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainContract.kt（MainTestRequests、MainServiceEvent）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreTestService.kt（cancelAction、handleMeasureCancel、cancelWorkers、handleWorkerEvent）；res/values/strings.xml 键 action_cancel。

### Requirement: 按测试结果排序、删除全部/重复/无效配置与去重规则
“更多”菜单 SHALL 提供“Sort by test results”“Delete configs”“Delete duplicate configs”“Delete invalid configs”。排序测试结果时，目标为当前分组；当前为“全部”分组时对订阅顺序中的每个分组索引分别排序。排序规则 MUST 为延迟值大于 0 的配置按延迟升序在前，延迟为 0（未测）或为负（失败）的配置统一视为无穷大排在末尾；同等延迟保持原相对顺序。排序后 MUST 刷新列表并把视图滚动到当前分组的首个配置。三类批量删除 MUST 无论删除确认设置是否开启都先弹出确认框：删除全部使用“Are you sure you want to delete all profiles currently shown?”；删除重复使用“Are you sure you want to delete all duplicate profiles currently shown?”；删除无效使用“Please test the profiles first. Are you sure you want to delete all invalid profiles currently shown?”。删除全部的范围：在“全部”分组且无搜索时删除所有配置并清空各分组索引；否则只删除当前可见（含搜索过滤）的配置。删除重复的范围 MUST 为当前可见配置，且只比较非复杂类型配置；重复判定身份 MUST 忽略 configVersion、subscriptionId、addedTime、remarks、description，其余字段（含 configType）全部相同才视为重复；每组重复保留首次出现者，删除后续项。删除无效的范围：选中具体分组或搜索非空时为当前可见配置，否则为全部分组；仅持久化延迟结果小于 0 的配置被判为无效，未测（0）或成功的配置 MUST NOT 被删除。各操作完成后 MUST 刷新列表并提示删除数量（如“Delete %d configs”“Delete %d duplicate configs”），异常时提示失败。

#### Scenario: 按延迟排序
- **WHEN** 某分组配置延迟分别为 230、未测、80、-1 毫秒，用户执行“Sort by test results”
- **THEN** 顺序变为 80、230、未测、-1，后两者保持原有相对顺序

#### Scenario: 删除重复配置
- **WHEN** 当前列表有两条仅备注不同、其余连接字段完全相同的 VLESS 配置，以及两条备注不同的策略组配置
- **THEN** 确认后只删除第二条 VLESS 配置并提示删除 1 条；策略组配置不被当作重复处理

#### Scenario: 删除无效配置
- **WHEN** 某分组中配置文件延迟分别为 -1、0、150ms，用户确认“Delete invalid configs”
- **THEN** 仅延迟为 -1 的配置被删除，提示删除 1 条

#### Scenario: 搜索过滤下删除全部
- **WHEN** 用户搜索后确认“Delete configs”
- **THEN** 仅当前可见的匹配配置被删除，未匹配配置保持不变

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（sortByTestResultsAsync、sortByTestResultsInternal、sortByTestResultsForSub、removeAllServerAsync、removeDuplicateServerAsync、removeInvalidServerAsync、removeInvalidServerInternal、onAction）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（onMoreMenuAction、MainDialogs 调用）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainDialogs.kt；V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/ProfileItem.kt（duplicateIdentity）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（sortByTestResultsForSub、removeInvalidServer）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（removeAllServer、removeInvalidServer、removeServers）；V2rayNG/app/src/main/java/com/v2ray/ang/extension/_Ext.kt（isComplexType）；res/values/strings.xml 键 title_sort_by_test_results、title_del_all_config、title_del_duplicate_config、title_del_invalid_config、title_del_config_count、title_del_duplicate_config_count、confirm_delete_visible_profiles、confirm_delete_duplicate_profiles、confirm_delete_invalid_profiles、toast_failure。

### Requirement: 配置分享与导出入口
每条配置的分享菜单 SHALL 提供“QR code”“Copy profile link”“Copy full configuration”三种方式：二维码方式 MUST 把分享链接生成二维码并在可关闭的对话框中展示；复制链接方式 MUST 将分享链接写入剪贴板；复制完整配置方式 MUST 将生成的完整核心配置 JSON 写入剪贴板，成功提示“Success”，失败提示“Failure”。对复杂类型配置（CUSTOM、CUSTOM_OUTBOUND、POLICYGROUP、PROXYCHAIN），MUST 只提供“Copy full configuration”以及编辑、删除，MUST NOT 提供二维码与复制链接。菜单中的编辑与删除分别进入配置编辑器（见“新增与编辑配置”需求）与单条删除流程。主界面菜单“Export configs to clipboard” SHALL 导出分享链接：在“全部”分组且无搜索时导出全部配置，否则导出当前可见（含搜索过滤）配置；逐条生成分享链接并跳过无法生成链接的配置（如自定义/复杂类型），非空结果按行拼接写入剪贴板并提示“Export %d configs”；导出数量为 0 时提示“Failure”。导出与分享不改变配置数据本身。分享链接的具体编码与解析格式归 profile-import，订阅更新与流量信息归 subscription-management。

#### Scenario: 复制配置链接
- **WHEN** 用户对一条 VLESS 配置选择“Copy profile link”
- **THEN** 该配置的分享链接被写入剪贴板

#### Scenario: 复杂配置的分享菜单
- **WHEN** 用户打开一条 CUSTOM、POLICYGROUP 或 PROXYCHAIN 配置的分享菜单
- **THEN** 菜单仅包含“Copy full configuration”、编辑与删除，不出现二维码与复制链接

#### Scenario: 导出当前可见配置
- **WHEN** 用户在某分组中执行“Export configs to clipboard”
- **THEN** 当前可见配置中可生成链接的条目按行拼接写入剪贴板，并提示导出的条数；数量为 0 时提示“Failure”

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainImportMenu.kt（ServerMenuAction、serverMenuActions、ShareMethodDialog、dispatch）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/component/MainScreen.kt（ShareMethodDialog、QRCodeDialog、onMoreMenuAction）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（exportAllAsync、shareFullContentAsync、onAction、formatStatus）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（share2Clipboard、share2QRCode、shareFullContent2Clipboard、shareNonCustomConfigsToClipboard、shareConfig）；V2rayNG/app/src/main/java/com/v2ray/ang/extension/_Ext.kt（isComplexType）；res/values/strings.xml 键 share_method_qrcode、share_method_clipboard、share_method_full_content、title_export_all、title_export_config_count、toast_success、toast_failure。

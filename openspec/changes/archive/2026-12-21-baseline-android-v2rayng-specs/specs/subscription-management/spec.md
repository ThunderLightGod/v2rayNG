# subscription-management Spec Delta

## Purpose
定义 Android 原版 v2rayNG 中订阅的增删改查、URL 与配置项校验、远程拉取与内容解析衔接、节点对账与选中项保持、订阅流量/账户信息响应头解析与展示、手动与自动更新调度及后台执行契约，作为鸿蒙端迁移对照的基线。

## ADDED Requirements

### Requirement: 订阅添加与保存校验
订阅列表页顶部栏的“添加订阅”入口 SHALL 打开空白的订阅编辑页。新订阅的默认值 MUST 为：`enabled=true`、`autoUpdate=false`、`updateInterval=1440`（分钟）、`allowInsecureUrl=false`、`lastUpdated=-1`、备注与 URL 为空、无自定义 User-Agent/请求头/过滤正则、无流量信息。保存时备注 MUST 非空，否则拒绝保存并把备注输入框标为错误；通过校验后 MUST 生成新的 UUID 作为订阅 ID 并持久化，把新订阅追加到订阅列表末尾，提示“保存成功”（`toast_success`），关闭编辑页，并请求主界面重建分组标签页与同步该订阅的自动更新任务。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（SubEditScreen/buildSubItem/保存按钮）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（loadSubscription/saveSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/SubscriptionItem.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsChangeManager.kt（makeSetupGroupTab）；V2rayNG/app/src/main/res/values/strings.xml 键 title_sub_setting、sub_setting_remarks、acc_add_subscription、acc_save、toast_success。

#### Scenario: 新增订阅并保存
- **WHEN** 用户在订阅列表点击添加，填写非空备注“我的机场”与合法 URL 后点击保存
- **THEN** 应用以新生成的 UUID 保存该订阅（其余字段取新订阅默认值），订阅出现在列表末尾，编辑页关闭并提示保存成功

#### Scenario: 备注为空时拒绝保存
- **WHEN** 用户在编辑页把备注留空或全部为空白字符后点击保存
- **THEN** 应用不写入任何订阅数据，备注输入框标为错误，编辑页保持打开

### Requirement: 默认命名规则与批量导入订阅
手动添加订阅时应用 MUST NOT 自动生成默认名称，备注由用户填写。批量导入配置文本时，每一行只要通过订阅 URL 校验且与已有订阅的 URL 不完全相同，就 SHALL 被导入为一条新订阅：备注 MUST 取该 URL 的 fragment；fragment 为 null 时必须为 `import sub`；其余字段取新订阅默认值，保存原始 URL 文本；重复 URL 的行 MUST 被去重忽略。本次导入产生至少一条新订阅时 MUST 立即触发一次“更新全部订阅”。当删除订阅后列表为空时，应用 MUST 自动补建一条备注为 `Default`、内部 ID 为 `__default_subscription__`、URL 为空且默认关闭自动更新的内置订阅，用于承载未分组节点。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（importBatchConfig/parseBatchSubscription/importUrlAsSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（removeSubscriptionWithDefault/ensureDefaultSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DEFAULT_SUBSCRIPTION_ID）。

#### Scenario: 从批量文本导入订阅 URL
- **WHEN** 导入文本的一行是合法 HTTPS 订阅地址且 fragment 为“机场A”，另一行是已存在订阅的同一 URL
- **THEN** 应用只新增备注为“机场A”的订阅，忽略重复项，并随即开始更新全部订阅

#### Scenario: URL 没有 fragment 时的默认名
- **WHEN** 导入的合法订阅地址不含 `#fragment`
- **THEN** 新订阅的备注为 `import sub`

#### Scenario: 删除最后一个订阅
- **WHEN** 用户删除列表中最后一条订阅
- **THEN** 应用自动创建备注为 `Default` 的内置订阅，列表不处于空状态

### Requirement: 订阅 URL 校验与不安全 HTTP 例外
订阅 URL 在编辑页 SHALL 允许为空（字段标签为“Optional URL”），空 URL 的订阅可以保存但不会产生更新或自动更新任务。URL 非空时，保存 MUST 同时满足通用 URL 合法（`Utils.isValidUrl`）与订阅地址安全规则；`allowInsecureUrl` 打开（“Allow insecure HTTP address”，默认关闭）时 MUST 跳过安全规则检查。订阅地址安全规则 MUST 为：HTTPS 始终允许；HTTP 仅当 URL 包含回环主机，或主机为私有网段内的 IP 地址（`AppConfig.PRIVATE_IP_LIST` 的 CIDR 匹配）时允许，其余 HTTP 拒绝。校验失败时 MUST 把 URL 输入框标为错误并显示 `Invalid URL`（`toast_invalid_url`），不保存。更新时 MUST 再次校验：先把域名转 IDN 再判通用 URL 合法性与安全规则，不合法计为失败；缺少订阅 ID、备注或 URL 的订阅 MUST 计为跳过。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（URL 校验分支）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（invalidSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（isValidUrl/isValidSubUrl/isIpInCidr）；V2rayNG/app/src/main/java/com/v2ray/ang/util/HttpUtil.kt（toIdnUrl）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（updateConfigViaSub）；V2rayNG/app/src/main/res/values/strings.xml 键 sub_setting_url、sub_allow_insecure_url、toast_invalid_url。

#### Scenario: 公网明文 HTTP 地址被拒绝
- **WHEN** 用户输入 `http://example.com/sub` 且未打开“允许不安全 HTTP 地址”时点击保存
- **THEN** 应用不保存，URL 输入框标红并提示 `Invalid URL`

#### Scenario: 打开不安全地址开关后允许 HTTP
- **WHEN** 用户输入同样为公网明文 HTTP 的合法 URL，但打开了“允许不安全 HTTP 地址”后保存
- **THEN** 应用通过 URL 校验并保存该订阅

#### Scenario: 空 URL 可保存
- **WHEN** 用户仅填写备注、URL 留空后保存
- **THEN** 应用保存成功；之后更新该订阅时它被计为跳过而非失败

### Requirement: 订阅配置项与自动更新参数校验
订阅 MUST 支持以下可编辑配置项：备注、URL、自定义 User-Agent、请求头（JSON 格式文本）、备注过滤正则、启用更新开关（`enabled`，默认开）、启用自动更新开关（`autoUpdate`，默认关）、自动更新间隔（分钟，默认 1440）、允许不安全 HTTP 地址开关、入口代理与出口代理选择（值取自现有非分组配置的备注，排除 CUSTOM、CUSTOM_OUTBOUND、POLICYGROUP、PROXYCHAIN 类型，可选可清除）。保存时若 `autoUpdate=true`，间隔 MUST 不小于 15 分钟，否则拒绝保存、把间隔输入框标为错误并提示 `Invalid update interval. Minimum is 15 minutes.`；`autoUpdate=false` 时不校验间隔下限。保存成功后 MUST 以 REPLACE 策略重建该订阅的自动更新任务（关闭自动更新或 URL 为空时则取消/不调度）并请求主界面重建分组标签。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/SubscriptionItem.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（SubEditScreen 表单与校验）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（invalidSettings/getProfileSuggestions/saveSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（SUBSCRIPTION_MIN_INTERVAL_MINUTES=15）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionUpdater.kt（syncOne/scheduleOne）；V2rayNG/app/src/main/res/values/strings.xml 键 sub_setting_request_headers、sub_setting_filter、sub_setting_enable、sub_auto_update、title_pref_auto_update_interval、toast_invalid_update_interval、sub_setting_pre_profile、sub_setting_next_profile。

#### Scenario: 自动更新间隔低于最小值
- **WHEN** 用户打开“启用自动更新”，把间隔填为 10 后点击保存
- **THEN** 应用拒绝保存，间隔输入框标为错误并显示最小 15 分钟的提示

#### Scenario: 关闭自动更新时不校验间隔
- **WHEN** 用户保持“启用自动更新”关闭，间隔填为 0 后保存
- **THEN** 应用通过校验并保存订阅

#### Scenario: 默认间隔
- **WHEN** 用户打开“启用自动更新”且未修改间隔（默认 1440 分钟）
- **THEN** 校验通过，任务以 1440 分钟周期调度

### Requirement: 订阅编辑与元数据保留
编辑已有订阅 MUST 加载已保存的值并在保存时沿用原订阅 ID 与列表位置。保存 MUST 保留最新存储记录中的 `addedTime`、`lastUpdated`、`usageInfo` 三项元数据，不得用打开编辑页时的旧快照覆盖它们；即使后台刷新在编辑期间完成，保存后也不得丢失新的流量信息与更新时间为旧值。保存成功 MUST 提示成功并关闭编辑页。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（onCreate/loadSubscription/buildSubItem）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（withSubscriptionMetadata/saveSubscriptionWithCurrentMetadata/saveSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeSubscription）。

#### Scenario: 编辑期间后台刷新完成后再保存
- **WHEN** 用户打开某订阅编辑页后，后台刷新写入了新的 `lastUpdated` 与 `usageInfo`，随后用户修改备注并保存
- **THEN** 新备注生效，同时 `addedTime`、后台写入的 `lastUpdated` 与 `usageInfo` 均被保留

### Requirement: 订阅删除、确认与关联配置清理
订阅列表项与编辑页 MUST 提供删除入口。偏好 `pref_confirm_remove`（默认 false）为 true 时 MUST 先弹出确认对话框，文案为 `Are you sure you want to delete this subscription group?` 并显示订阅备注，用户确认后才执行删除；为 false 时 MUST 立即删除。删除 MUST：取消该订阅的自动更新唯一任务；移除订阅记录并把其 ID 从订阅顺序索引中删除；移除该订阅分组下的全部节点（配置负载、测试结果、原始配置及分组节点索引），若被移除的节点正是当前选中节点则 MUST 清除选中项；其他订阅的分组与节点 MUST 不受影响。删除后若订阅列表非空则结束；为空时必须补建 `Default` 内置订阅（见默认命名规则）。删除 MUST 请求主界面重建分组标签；从编辑页删除成功后关闭编辑页，从列表删除失败时提示 `toast_failure`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubSettingActivity.kt（removeSub/删除按钮/DeleteConfirmDialog）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubEditActivity.kt（删除按钮与确认）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（remove/editStoredList）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（deleteSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（removeSubscriptionWithDefault）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（removeSubscription/removeServerViaSubid）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionUpdater.kt（cancelOne）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_CONFIRM_REMOVE）；V2rayNG/app/src/main/res/values/strings.xml 键 confirm_delete_subscription_group、acc_delete、toast_failure。

#### Scenario: 开启删除确认
- **WHEN** `pref_confirm_remove=true` 时用户点击某订阅的删除图标
- **THEN** 应用弹出带订阅名称的确认对话框；取消则不做任何更改，确认后才删除该订阅及其全部节点并取消其自动更新任务

#### Scenario: 关闭删除确认
- **WHEN** `pref_confirm_remove=false` 时用户点击删除图标
- **THEN** 应用不弹确认框，直接删除该订阅及其分组节点

#### Scenario: 删除当前选中的订阅分组
- **WHEN** 被删除订阅的某个节点正是当前选中节点
- **THEN** 该节点被移除且当前选中项被清除

### Requirement: 订阅列表展示、启停、排序、分享与更新入口
订阅列表页 MUST 按持久化的订阅顺序、以订阅 GUID 为键逐项展示。每项 MUST 显示备注（单行省略）；URL 非空时 MUST 同时显示 URL（最多两行省略）、刷新图标、分享图标与启用开关；编辑与删除图标始终显示。启用开关切换 MUST 立即持久化 `enabled`。URL 非空时点击刷新图标 MUST 触发该单个订阅的更新。分享 MUST 提供“分享为二维码”和“复制到剪贴板”两个选项；二维码生成失败提示失败，成功则展示二维码对话框；复制 MUST 把订阅 URL 写入剪贴板并提示成功。列表 MUST 支持拖拽排序，排序后 MUST 持久化新的 GUID 顺序并请求主界面重建分组标签。每项底部 MUST 显示最近更新时间（`lastUpdated` 按 `yyyy-MM-dd HH:mm` 本地格式，≤0 时为空串），无流量信息时左侧留空。顶部栏溢出菜单 MUST 提供“Update subscription”（更新全部）与“Update subscription (More)”（选择部分订阅后台更新）入口。列表页每次回到前台 MUST 重新从存储加载。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubSettingActivity.kt（SubSettingScreen/onResume/分享菜单/拖拽排序）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/subscription/TvSubscriptionRow.kt（TvSubscriptionMetadata）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（reload/move/shareQRCode/shareClipboard）；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（formatTimestamp）；V2rayNG/app/src/main/res/values/strings.xml 键 title_sub_setting、acc_share_subscription、share_subscription_qrcode、share_subscription_clipboard、title_sub_update、title_sub_update_more、toast_failure、toast_success。

#### Scenario: 列表项操作入口随 URL 状态变化
- **WHEN** 某订阅的 URL 为空，另一订阅的 URL 非空
- **THEN** 前者只显示备注、编辑与删除；后者额外显示 URL、刷新、分享以及启用开关

#### Scenario: 拖拽调整订阅顺序
- **WHEN** 用户把第二条订阅拖到第一条之前
- **THEN** 列表新顺序被持久化，再次进入页面仍保持该顺序

#### Scenario: 分享订阅链接
- **WHEN** 用户点击分享图标并选择“复制到剪贴板”
- **THEN** 订阅 URL 被写入系统剪贴板并提示成功

### Requirement: 手动更新的执行范围与结果提示
手动“更新全部” MUST 按订阅存储顺序逐个更新所有订阅；“更新单个” MUST 只更新指定订阅。二者都在后台线程执行并驱动加载状态，完成后重新加载订阅列表，且当本轮 `configCount>0` 时必须请求重建分组标签页。被禁用的订阅或缺少 ID/备注/URL 的订阅 MUST 计入跳过；下载失败、空内容、无法解析出任何配置、或 URL 校验失败 MUST 计入失败；解析出至少一个配置的订阅 MUST 计入成功，其解析出的配置数累加到 `configCount`。结果提示 MUST 遵循：成功、失败、跳过三者之和为 0 时提示 `No subscriptions`；成功数>0 且失败与跳过均为 0 时提示单复数文案 `Updated N config`/`Updated N configs`（N 为 `configCount`）；其他情况提示 `Updated %1$d configs (%2$d success, %3$d failed, %4$d skipped)`（依次为配置数、成功数、失败数、跳过数）。更新过程抛出未预期异常时 MUST 提示 `toast_failure`。列表页的“更新全部”走此同步路径，不发送后台服务消息。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionUpdateViewModel.kt（updateSubscriptionsOnly）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt（updateSubscriptionsOnly/reload）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（updateConfigViaSub/updateConfigViaSubAll）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/SubscriptionUpdateResult.kt；V2rayNG/app/src/main/res/values/strings.xml 键 title_update_subscription_no_subscription、title_update_config_count、title_update_subscription_result、toast_failure。

#### Scenario: 全部成功时的简洁提示
- **WHEN** 更新全部订阅后成功数为 2、失败数与跳过数均为 0、共解析出 35 个配置
- **THEN** 页面提示 `Updated 35 configs`（配置数为 1 时提示 `Updated 1 config`），并重建分组标签页

#### Scenario: 部分失败时提示完整统计
- **WHEN** 更新全部订阅后配置数 10、成功 1、失败 1、跳过 1
- **THEN** 页面提示 `Updated 10 configs (1 success, 1 failed, 1 skipped)`

#### Scenario: 没有任何可更新订阅
- **WHEN** 订阅列表为空，或所有订阅都被禁用/缺少必要字段
- **THEN** 成功、失败、跳过计数之和为 0，页面提示 `No subscriptions`，不重建分组标签页

### Requirement: 订阅拉取的 HTTP 请求契约
订阅拉取 MUST 使用 HTTP GET。每次请求 MUST 发送 `User-agent` 头：订阅配置的 `userAgent` 非空白时取其原值，否则取 `v2rayNG/<应用 versionName>`；并发送 `Connection: close`。请求头配置 MUST 按 JSON 对象解析：键非空白、值非 null 且非空白的条目生效；原始类型的值取其字符串形式，非原始类型取 JSON 文本；非法 JSON 或解析失败时视为未配置自定义请求头。生效的自定义请求头 MUST 以同名覆盖方式加入请求，且 MUST 仅发送给与初始 URL 同源（协议、主机、端口均相同）的请求；跨源重定向后的请求 MUST 不携带自定义请求头与 URL 内嵌凭据。URL 内嵌 `user:password` 时 MUST 为同源请求添加 Basic `Authorization`。重定向 MUST 手动跟随、最多 3 次：相对 `Location` 按当前 URL 解析；缺少或无法解析 `Location` 视为错误；HTTPS 跳转到 HTTP 的降级重定向 MUST 被拒绝并视为错误；超过 3 次仍重定向视为错误。连接与读取超时 MUST 均为 15000 毫秒。首次尝试 MUST 经由本机回环 HTTP 代理端口（由设置中的本地代理端口推导）发起，并在同时配置了非空代理用户名与密码时携带代理认证；仅当首次尝试抛异常或返回空内容时，才 MUST 以直连方式（不设代理端口、用户名、密码）重试一次，自定义 User-Agent 与请求头在重试中继续生效。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（updateConfigViaSub 两次 HttpUtil.getUrlContentWithUserAgent 调用）；V2rayNG/app/src/main/java/com/v2ray/ang/util/HttpUtil.kt（getUrlContentWithUserAgent/applyEmbeddedBasicAuthHeader/buildOkHttpClient/resolveLocation）；V2rayNG/app/src/main/java/com/v2ray/ang/util/JsonUtil.kt（parseHeadersToMap）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/UrlContentRequest.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getHttpPort/getSocksUsername/getSocksPassword）；V2rayNG/app/src/main/res/values/strings.xml 键 sub_setting_user_agent、sub_setting_request_headers。

#### Scenario: 默认 User-Agent
- **WHEN** 订阅未填写自定义 User-Agent 且应用版本名为 `x.y.z`
- **THEN** 拉取请求的 `User-agent` 头为 `v2rayNG/x.y.z`

#### Scenario: 自定义请求头只发给同源地址
- **WHEN** 订阅配置了自定义请求头 `{"X-Token":"abc"}`，订阅 URL 先返回同源 302、再重定向到另一域名的最终地址
- **THEN** 第一跳请求携带 `X-Token: abc`，跨域后的请求不携带该请求头；若第一跳成功返回内容则不再发起直连重试

#### Scenario: 拒绝 HTTPS 到 HTTP 的降级重定向
- **WHEN** HTTPS 订阅地址返回指向 `http://` 地址的 3xx 重定向
- **THEN** 拉取以错误结束，不向明文地址发起请求，最终该订阅计为更新失败

#### Scenario: 本地代理不可用时的直连重试
- **WHEN** 经本机回环代理的首次请求抛出异常或返回空内容，而直连可取得订阅内容
- **THEN** 应用直连重试成功并用该响应完成解析

### Requirement: 拉取失败、空内容与无效内容的处理
拉取过程中非 2xx 响应、超时、重定向错误等 MUST 视为该次尝试失败（异常或空内容）；首次失败后按请求契约直连重试，重试仍为空 MUST 使该订阅计为失败（`failureCount=1`）。响应非空但解析出 0 个有效配置（含内容无法识别、全部被过滤）时 MUST 同样计为失败，不得报告成功。任何失败都 MUST NOT 抛出到界面导致崩溃，MUST NOT 修改该订阅的 `lastUpdated`、`usageInfo`，也 MUST NOT 清空或替换该订阅已有节点。仅当解析出至少一个配置时才算成功：MUST 把 `lastUpdated` 写为当前时间，把 `usageInfo` 整体替换为本次成功响应头的解析结果（解析结果为 null 时清空旧值，使面板停止下发相关头后旧流量信息消失），持久化订阅，并返回配置数 `configCount` 与 `successCount=1`。响应头 MUST 从成功响应的那一跳读取。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（updateConfigViaSub 的 try/catch、空内容判断与成功分支）；V2rayNG/app/src/main/java/com/v2ray/ang/util/HttpUtil.kt（getUrlContentWithUserAgent 的非成功状态与重定向处理）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/SubscriptionUpdateResult.kt。

#### Scenario: HTTP 错误或持续空内容计为失败
- **WHEN** 订阅地址返回 500，直连重试后同样失败
- **THEN** 该订阅计为失败，订阅记录及原有节点保持不变，不更新 `lastUpdated` 与 `usageInfo`

#### Scenario: 响应非空但没有可识别配置
- **WHEN** 拉取返回 200 且正文为非空 HTML 错误页，无法解析出任何配置
- **THEN** 该订阅计为失败，不替换已有节点，也不写入新的 `lastUpdated`

#### Scenario: 成功拉取后清除已停止下发的流量信息
- **WHEN** 某订阅上次更新保存了 `usageInfo`，本次成功拉取并解析出配置，但响应不含任何受支持的账户信息头
- **THEN** 本次更新 `usageInfo` 被置空，`lastUpdated` 更新为当前时间，列表不再显示该订阅的流量信息

### Requirement: 订阅内容解析与备注过滤衔接
订阅正文的解析 MUST 按顺序回退：先用 Base64 解码结果解析配置，解析出 0 个时用原始正文解析，仍为 0 时按自定义配置解析（含 `inbounds`/`outbounds`/`routing` 的 JSON 数组或兼容单配置、单 outbound、WireGuard 配置文本等，详见 profile-import 能力规格）。批量文本解析 MUST 先按行去重再倒序处理：以 `v2rayn://`（不区分大小写）开头的行交给 V2rayNFmt 解析，其余行按协议 scheme 前缀选择对应解析器（vmess、shadowsocks、socks/socks4/socks5、trojan、vless、wireguard、hysteria2/hy2、masque）；单行解析失败或无法识别 MUST 被忽略而不影响其他行，最终配置数 MUST 为所有解析器产出配置（含 v2rayn 分组项）的总数。订阅配置了非空白 `filter` 正则且按 scheme 解析出的配置备注非空白时，MUST 仅保留备注能匹配该正则（`containsMatchIn`）的配置，其余丢弃；备注为空白的配置不受过滤影响；`v2rayn://` 分组项与自定义配置 JSON 路径不应用该备注过滤。解析出至少一个配置即视为成功并进入对账。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（parseConfigViaSub/parseBatchConfig/parseConfig/parseCustomConfigServer/commitProfiles）；V2rayNG/app/src/main/java/com/v2ray/ang/fmt/V2rayNFmt.kt 等 fmt 解析器；V2rayNG/app/src/main/res/values/strings.xml 键 sub_setting_filter。

#### Scenario: Base64 订阅正文
- **WHEN** 订阅返回 Base64 编码的多行节点文本
- **THEN** 应用解码后逐行解析出节点并导入，配置数等于有效解析结果数

#### Scenario: 备注过滤丢弃不匹配节点
- **WHEN** 订阅设置过滤正则 `香港`，返回内容包含备注为“香港 01”“日本 01”的节点
- **THEN** 只保留备注匹配的“香港 01”，若没有任何配置留下则该订阅计为更新失败

### Requirement: 订阅更新对账与 GUID 策略
每次订阅更新 MUST 为所有新解析出的配置重新生成全新 GUID；Android 原版 MUST NOT 按备注、服务器、端口、URL 或内容匹配复用旧节点 GUID，因此刷新后即使配置内容未变，相同节点也会获得新的 GUID。更新以替换模式（`append=false`）提交：MUST 先写入全部新配置负载，再发布分组节点索引；新索引 MUST 由保留的旧分组项与插入到索引最前部的这批新 GUID 组成（新 GUID 按解析批次顺序排列）。旧的非分组配置 MUST 从索引移除；旧分组类型配置（手工创建的策略组/代理链等）SHALL 被保留，但若本批新配置中导入了相同 `configType` 与备注的分组，则旧的同类型同名分组 MUST 被丢弃以避免重复。被替换出去的旧配置负载 MUST 被删除，但以下情况例外并 MUST 保留：该 GUID 是当前（或替换后受保护的）选中节点、仍出现在新索引中、或被其他分组索引引用；若无法完整读取其他分组的原始索引，则本次 MUST 放弃删除任何旧负载（fail-closed）。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（commitProfiles/parseConfigViaSub 的 append=false）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（saveServerProfiles）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/ProfileReplacement.kt（findKeptGroups/findRemovablePayloads）；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（getUuid）。

#### Scenario: 内容未变的节点刷新后获得新 GUID
- **WHEN** 某订阅包含节点 A，更新前后服务端返回的 A 完全相同
- **THEN** 更新后分组中仍只有一个节点 A，但其 GUID 是新生成的，与更新前不同

#### Scenario: 手工分组在更新后保留
- **WHEN** 用户在订阅分组内手工创建了一个策略组，随后刷新该订阅且新内容未包含同类型同名分组
- **THEN** 刷新后该手工分组仍保留在原订阅分组中

#### Scenario: 服务端删除的节点从分组消失
- **WHEN** 上次更新存在的节点 B 在本次响应中不再出现，且它不是当前选中节点、也未被其他分组引用
- **THEN** B 的 GUID 不在新分组索引中，其配置负载被删除

### Requirement: 更新后的当前选中节点保持策略
当被替换分组包含当前选中节点时，应用 MUST 在新批次中为它寻找替代节点并更新选中 GUID 为替代节点的 GUID；比较 MUST 使用去除首尾空白后的大小写不敏感文本比较，任一侧为空白时 MUST 不视为匹配。匹配优先级 MUST 依次为：① 备注、服务器、端口、密码四项相同；② 仅备注相同；③ 服务器、端口、密码相同；④ 服务器、端口相同；⑤ 仅服务器相同；⑥ 以上均无匹配时取新批次的第一个节点。若原选中节点不在被替换分组中，选中项 MUST 保持不变；若更新前不存在选中项（为 null 或空白），MUST 把新批次的第一个节点设为选中项。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（saveServerProfiles 中的 selectedProfile/replacementSelection）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/ProfileReplacement.kt（findSelectedReplacement/isSameText）。

#### Scenario: 选中节点备注与地址不变时精确匹配
- **WHEN** 当前选中订阅节点备注为“日本 01”、服务器、端口、密码为 X，更新后新批次中存在备注与 X 完全相同的节点（新 GUID）
- **THEN** 当前选中项切换到该新 GUID，用户仍选中同一个逻辑节点

#### Scenario: 原选中节点已下线
- **WHEN** 当前选中节点属于被替换订阅，但新批次中没有任何字段能匹配它
- **THEN** 选中项切换为新批次的第一个节点，而不是继续指向已被移除的旧 GUID

#### Scenario: 选中项属于其他分组
- **WHEN** 当前选中节点不属于本次更新的订阅分组
- **THEN** 选中项 GUID 保持不变

### Requirement: 订阅账户信息响应头解析
应用 MUST 从成功响应的以下响应头解析账户信息（头名按 HTTP 大小写不敏感匹配）：`Subscription-Userinfo`、`Profile-Title`、`Support-Url`、`Profile-Web-Page-Url`。`Subscription-Userinfo` MUST 按分号分隔的 `key=value` 解析，键去空白并转小写；值先按 64 位整数解析，失败则按有限浮点数解析并截断为整数，仍失败或键为空/无 `=` 的片段 MUST 忽略；负数 MUST 归零；同名键后者覆盖前者。最终 `upload`、`download`、`total` 缺省为 0；`expire` 缺省为 0，且值 ≥ 100000000000 时 MUST 视为毫秒并除以 1000 归一为秒。`Profile-Title` 去空白后为空视为缺失；以 `base64:` 开头（忽略大小写）时 MUST 解码其后内容；包含 `%` 时 MUST 做 URL 解码（失败保留原值）；最终去空白并截取前 100 个字符，空串视为缺失。`Support-Url` 与 `Profile-Web-Page-Url` MUST 去空白后校验：非空、长度不超过 2048、可解析为 URI、scheme 小写后属于 `http`/`https`/`tg`，且非 `tg` 时主机非空；不满足则视为缺失。只要上述四个头中任意一个产出有效结果，解析结果即非 null（缺失的数值字段取 0、缺失的文本字段为 null）；四者均无有效结果时解析结果 MUST 为 null。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionInfoParser.kt（parse/parseUserInfoFields/normalizeExpire/decodeTitle/sanitizeLink）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（captureUsageInfo）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/SubscriptionUsageInfo.kt。

#### Scenario: 解析标准流量头
- **WHEN** 响应头为 `Subscription-Userinfo: upload=1024; download=2048; total=10737418240; expire=1767225600`
- **THEN** 解析结果为 upload=1024、download=2048、total=10737418240、expire=1767225600（秒），used=3072

#### Scenario: 异常数值与毫秒级过期时间
- **WHEN** 响应头为 `Subscription-Userinfo: upload=-5; download=abc; total=10.9; expire=1767225600123`
- **THEN** 解析结果为 upload=0、download=0、total=10、expire=1767225600（毫秒阈值触发除以 1000）

#### Scenario: Profile-Title 的 Base64 前缀
- **WHEN** 响应头 `Profile-Title: base64:5rWL6K+V`（URL-safe 无关的标准 Base64，解码为“测试”）
- **THEN** 账户信息的 title 为“测试”

#### Scenario: 四个头均缺失或无效
- **WHEN** 成功响应不含这四个头，或仅含一个非法 scheme 的 `Support-Url`
- **THEN** 解析结果为 null，成功更新后订阅的 `usageInfo` 被清空

### Requirement: 订阅流量信息展示、缺失与过期表现
订阅列表 MUST 把 `upload + download` 作为已用流量 `used`，按 1024 进制、阈值 1000、单位依次为 B/KB/MB/GB/TB/PB、格式 `%.1f <单位>`（默认区域设置）格式化，例如 `1.5 KB`；`total > 0` 时 MUST 显示 `used / total`（`sub_info_traffic`，如 `1.5 KB / 10.0 GB`），`total ≤ 0` 时总量 MUST 显示为 `Unlimited`（`sub_info_unlimited`）。`usageInfo` 为 null 时 MUST 不显示任何流量文本。`expire` 仅被归一化为秒并随订阅持久化；当前 Android 基线 MUST NOT 据此做过期判断、过期提示或到期日展示，移动端与 TV 端的订阅行均只展示流量用量（若有）与最近更新时间。`title`、`supportUrl`、`webPageUrl` 虽被解析持久化，当前基线没有界面入口展示它们，也没有“打开支持链接/订阅信息页”的可见行为。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/dto/entities/SubscriptionUsageInfo.kt（used）；V2rayNG/app/src/main/java/com/v2ray/ang/extension/_Ext.kt（toTrafficString）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SubSettingActivity.kt（SubSettingScreen 流量行）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/subscription/TvSubscriptionRow.kt（TvSubscriptionMetadata）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionInfoParser.kt（withWebPageFallback/isTelegramLink 未被界面调用）；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（formatTimestamp）；V2rayNG/app/src/main/res/values/strings.xml 键 sub_info_traffic、sub_info_unlimited。

#### Scenario: 显示已用与总量
- **WHEN** 某订阅 usageInfo 为 upload=1536、download=0、total=10737418240
- **THEN** 列表项显示 `1.5 KB / 10.0 GB`

#### Scenario: 总量为 0 表示不限量
- **WHEN** 某订阅 usageInfo 的 total=0、used=2048
- **THEN** 列表项显示 `2.0 KB / Unlimited`

#### Scenario: 已过期或临近过期不产生特殊提示
- **WHEN** 某订阅响应头中的 expire 为早于当前时间的 Unix 秒值，其他字段正常
- **THEN** 应用照常保存并展示用量与更新时间，不显示“已过期”文案，也不改变订阅的启用或更新行为

#### Scenario: 没有流量信息
- **WHEN** 订阅的 usageInfo 为 null
- **THEN** 列表项左侧不显示流量文本，仅显示最近更新时间（未更新过时该时间为空）

### Requirement: 自动更新的任务调度与启动/重启时机
每条订阅 MUST 拥有独立的周期后台任务，唯一任务名为 `subscription_updater_<订阅GUID>`，带标签 `subscription_updater`，约束 MUST 要求网络已连接（`NetworkType.CONNECTED`）。只有 `autoUpdate=true` 且 URL 非空的订阅才 MUST 被调度；周期 MUST 取 `max(15, updateInterval)` 分钟。初始延迟 MUST 为：`lastUpdated ≤ 0` 时为 0；否则为 `max(0, lastUpdated + 周期毫秒 - 当前时间)`；当以 REPLACE 策略调度且计算出的初始延迟小于 5000 毫秒时 MUST 提升为 5000 毫秒。调度策略 MUST 为：主界面初始化（首页就绪后的后台初始化）与开机接收器调用全局同步时用 `KEEP`（保留已有周期任务及其时间点，不为未开启自动更新的订阅建任务）；保存订阅时对该订阅调用单条同步用 `REPLACE`；订阅因自动更新关闭或 URL 为空而不满足条件时 MUST 取消其唯一任务。开机接收器 MUST 仅在收到 `BOOT_COMPLETED`、`MY_PACKAGE_REPLACED`（或用户已解锁时的 `LOCKED_BOOT_COMPLETED`）、且应用级“开机自启”偏好为 true、且存在选中节点时才启动服务并调用全局同步；不满足时 MUST 不调度任何自动更新任务。删除订阅时 MUST 取消其任务。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionUpdater.kt（sync/syncOne/cancelOne/scheduleOne）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt（initialize/syncSubscriptions）；V2rayNG/app/src/main/java/com/v2ray/ang/receiver/BootReceiver.kt（onReceive）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubEditViewModel.kt（saveSubscription）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（SUBSCRIPTION_UPDATE_TASK_NAME、SUBSCRIPTION_MIN_INTERVAL_MINUTES=15、PREF_CONFIRM_REMOVE 同一偏好体系）。

#### Scenario: 首次开启自动更新后保存
- **WHEN** 用户为 lastUpdated=-1 的订阅打开自动更新、间隔填 60 并保存
- **THEN** 应用以 REPLACE 策略登记唯一周期任务 `subscription_updater_<guid>`，周期 60 分钟，初始延迟 0 毫秒且要求网络连接

#### Scenario: 间隔低于最小值时按 15 分钟调度
- **WHEN** 已存储的订阅 updateInterval=5 且 autoUpdate=true 时触发调度
- **THEN** 任务实际周期为 15 分钟

#### Scenario: 开机自启关闭时不调度
- **WHEN** 设备收到 `BOOT_COMPLETED` 且应用级“开机自启”为 false，即使某些订阅 autoUpdate=true
- **THEN** 开机接收器不启动服务也不调用订阅调度；任务留待下次主界面初始化时同步

#### Scenario: 已有任务在应用启动同步时保留
- **WHEN** 主界面初始化调用全局同步，而某个自动更新订阅已有待执行的周期任务
- **THEN** 采用 KEEP 策略保留该任务及其既有执行时间，不用新的初始延迟替换

### Requirement: 自动与后台更新的执行、失败处理及更新后处理
周期任务执行时 MUST：若输入缺少订阅 ID 则直接成功结束且不做任何操作；否则先把该订阅的 `lastUpdated` 写为当前时间并持久化，再以 REPLACE 策略重排其周期任务（重置计时），然后向订阅更新服务发送“开始更新”消息（`forcedUpdate=true`，仅含该订阅 ID），并立即返回成功。订阅更新服务 MUST 进入前台并显示通知（标题 `Automatically update subscriptions`），对每个订阅：重新读取最新记录，若已禁用或 URL 为空则跳过；显示“正在更新该订阅”的进度通知。下载更新 MUST 在 `forcedUpdate=true` 或全局偏好 `pref_update_subscription=true`（默认 false）时执行；因此周期任务触发的更新总是执行下载，而“Update subscription (More)”发起的后台批次（`forcedUpdate=false`）必须该偏好为 true 才下载，否则只可能执行后续测试。下载后若全局偏好 `pref_auto_test_after_update_subscription=true`（默认 false）为 true，MUST 对该订阅分组内全部节点做真实延迟测试并写入测试结果，通知标题为“Test real delays”并随进度更新；随后 `pref_auto_remove_invalid_after_test=true`（默认 false）时 MUST 删除测试延迟小于 0 的节点，`pref_auto_sort_after_test=true`（默认 false）时 MUST 按测试延迟升序重排该分组节点顺序（延迟 ≤0 或缺失的排在最后）。后台更新对下载失败、空内容、无有效配置 MUST NOT 弹出 toast 或失败通知，仅在日志记录并继续处理后续订阅/批次；失败批次 MUST NOT 在本次运行内自动重试，周期任务已返回成功，由下一个周期再尝试。所有批次结束后 MUST 发送更新结束消息给界面、停止前台通知并停止服务；服务不粘性重启（`START_NOT_STICKY`）。同一时刻最多并行处理 2 个批次。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SubscriptionUpdater.kt（UpdateTask.doWork/updateLastUpdatedAndReschedule）；V2rayNG/app/src/main/java/com/v2ray/ang/service/SubscriptionUpdateService.kt（onStartCommand/handleUpdateStart/updateSingle/testSubscriptionServers/handleWorkerEvent）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionUpdateViewModel.kt（updateSubscriptionsMore）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/compose/SubscriptionUpdateDialog.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt（updateConfigViaSub/removeInvalidServer/sortByTestResultsForSub）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_UPDATE_SUBSCRIPTION、PREF_AUTO_TEST_AFTER_UPDATE_SUBSCRIPTION、PREF_AUTO_REMOVE_INVALID_AFTER_TEST、PREF_AUTO_SORT_AFTER_TEST、MSG_SUB_UPDATE_START、MSG_SUB_UPDATE_FINISH）；V2rayNG/app/src/main/res/values/strings.xml 键 title_pref_auto_update_subscription、subscription_update_updating、subscription_update_progress、title_real_ping_all_server、title_del_invalid_config、title_sort_by_test_results、subscription_updater_job_tips。

#### Scenario: 周期任务到点触发更新
- **WHEN** 某启用且自动更新开启的订阅周期任务到点，且全局“更新订阅时同时更新配置”偏好保持默认 false
- **THEN** 应用先把该订阅 `lastUpdated` 更新为当前时间并重排任务，再通过前台服务下载并解析其配置，期间通知显示更新进度；下载失败时不向用户弹出失败提示

#### Scenario: 部分订阅可被选择后台更新
- **WHEN** 用户打开“Update subscription (More)”对话框
- **THEN** 对话框只列出启用且 URL 非空的订阅并默认全选；无选中项时确定按钮禁用；确认后向后台服务发送这些订阅 ID、提示任务将在后台运行并显示进度通知，弹出该提示后对话框可关闭

#### Scenario: “Update subscription (More)”未开启下载偏好
- **WHEN** 后台批次来自“Update subscription (More)”（`forcedUpdate=false`），`pref_update_subscription=false`，而 `pref_auto_test_after_update_subscription=true`
- **THEN** 服务不下载订阅内容，但仍对所选订阅分组内的现有节点执行延迟测试，并按其余三个更新后偏好决定是否清理无效节点与排序

#### Scenario: 更新后自动清理与排序
- **WHEN** 更新成功且三个更新后偏好均为 true，测试后某节点延迟为 -1、其余节点延迟为正数
- **THEN** 延迟为 -1 的节点被从订阅分组删除，剩余节点按延迟升序保存在该分组中

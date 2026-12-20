# routing Spec Delta

## Purpose
定义 v2rayNG Android 原版中影响流量转发、域名解析、本地代理与 VPN 接口构建的 routing 能力基线，覆盖路由规则、DNS、嗅探、MUX、分片、分应用代理、仅代理模式及相关流量设置的默认值、校验、持久化与生效契约。

## ADDED Requirements

### Requirement: 路由相关设置的持久化与生效时机
用户修改设置页中的路由、DNS、嗅探、MUX、分片、分应用或 VPN 流量开关与文本值时，应用 SHALL 立即写入设置存储，无需额外保存按钮；返回主界面时，若期间有非纯界面设置发生变更，应用 MUST 请求重启核心服务，使新设置在下一次配置生成时生效。路由规则、规则集和域名解析策略的编辑、导入、启停、删除与排序 MUST 独立持久化，并在后续服务启动或重启时被读取；这些保存动作本身不得声称已热更新当前连接。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（rememberMmkvString、rememberMmkvBool）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsChangeManager.kt（notifySettingChanged、consumeRestartService）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（settingsActivityLauncher）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingSettingsViewModel.kt、RoutingEditViewModel.kt；res/values/strings.xml 键 toast_success、toast_failure。

#### Scenario: 修改嗅探开关后返回主界面
- **WHEN** 用户在设置页关闭默认开启的嗅探开关并返回主界面
- **THEN** 新值已写入设置存储，主界面消费变更标记并请求重启核心服务，界面不再显示旧的开启状态

#### Scenario: 编辑路由规则后保存
- **WHEN** 用户新增或修改一条自定义规则并保存
- **THEN** 规则立即持久化并提示成功，但不要求当前连接即时重载，后续配置生成使用新规则

### Requirement: 自定义路由规则的字段模型与输入归一化
每条自定义路由规则 MUST 包含唯一 `id`、备注、出站标签、启用状态与锁定状态，并可配置域名、IP、进程包名、端口、网络与协议条件。新规则默认启用、未锁定，`id` 为空或重复时 MUST 生成新的 UUID。编辑页 MUST 要求备注非空；备注为空或仅空白时保存被阻止并标记该字段错误，不得写入存储。域名、IP、进程、协议字段 MUST 按逗号拆分、去除首尾空白并忽略空项；域名编辑后内容未改动时 MUST 保留原域名列表，端口 MUST 保留原文本且不校验端口区间，空值归一化为未设置。网络条件仅可选 `tcp`、`udp`、`tcp,udp` 或留空。出站标签去除空白后为空时 MUST 回退为 `proxy`；用户可从内置 `proxy`、`direct`、`block` 中选择，或选择任意配置备注作为自定义出站。协议字段提示示例为 `http,tls,bittorrent`，不提供固定枚举限制。规则编辑页对除备注外的字段不做格式、长度或数量上限校验，也不提供专门的内联错误文案，非法格式由后续配置构建决定结果。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/dto/RulesetItem.kt（字段、appliesToAllApps、ensureUniqueIds）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（TAG_PROXY、TAG_DIRECT、TAG_BLOCKED、BUILTIN_OUTBOUND_TAGS）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/RoutingEditActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingEditViewModel.kt；res/values/strings.xml 键 routing_settings_comma_tip、routing_settings_protocol_tip、routing_settings_outbound_tag_hint、routing_settings_network、routing_settings_outbound_tag、routing_settings_locked。

#### Scenario: 备注为空时阻止保存
- **WHEN** 用户将规则备注留空或只输入空白后点击保存
- **THEN** 备注输入框被标记为错误，页面不关闭，已有规则列表保持不变

#### Scenario: 归一化逗号分隔条件与出站标签
- **WHEN** 用户输入域名 `geosite:google, dns.google`、端口 `443`、网络 `udp`、协议 `http,tls`，并将出站标签留空后保存
- **THEN** 规则条件保存为去空白的列表值与端口文本 `443`，出站标签保存为 `proxy`，规则以新的唯一 ID、启用且未锁定状态出现

#### Scenario: 锁定标记可由用户修改
- **WHEN** 用户编辑一条规则并打开“锁定”开关后保存
- **THEN** 该规则保留或更新锁定标记，后续导入预置规则时它必须作为锁定规则被保留

### Requirement: 规则列表的启停、编辑、删除与排序
规则列表 MUST 按用户可见的先后顺序展示，并允许逐条启用或停用、删除、编辑以及拖动重排；所有按规则定位的操作 MUST 使用稳定 `id` 而非列表位置。编辑已有规则时 MUST 保留其 `id` 与启用状态；删除 MUST 先经确认，取消确认不得删除。拖动重排按给定步长移动规则并立即保存完整顺序。规则 `id` 不存在时编辑或删除 MUST 返回失败且不写入。操作进行中或列表仍在加载时，保存、删除、拖动与开关操作 MUST 被忽略或禁用。持久化失败时 MUST 提示失败并重新载入已持久化列表，避免界面与存储不一致。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/RoutingSettingActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/RoutingEditActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingSettingsViewModel.kt（setRuleEnabled、removeRule、moveRule、move、update、editableRulePosition）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingEditViewModel.kt（updateRoutingRule、deleteRuleset、saveRuleset）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（saveRoutingRuleset、removeRoutingRuleset、getRoutingRuleset、updateRoutingRule、deleteRoutingRule）；res/values/strings.xml 键 confirm_delete_routing_rule、routing_settings_rule_title、toast_success、toast_failure。

#### Scenario: 拖动调整规则顺序
- **WHEN** 用户将第三条规则拖到第二条规则的位置
- **THEN** 两条规则交换顺序，其他规则的相对顺序及各自 ID 不变，新的完整顺序立即持久化

#### Scenario: 取消删除规则
- **WHEN** 用户在删除确认对话框中取消操作
- **THEN** 该规则仍保留在原位置且启用状态不变

#### Scenario: 列表写入失败
- **WHEN** 启停或重排后的持久化返回失败
- **THEN** 应用提示失败并重新载入持久化列表，界面恢复为最后成功保存的状态

### Requirement: 预置规则导入、去重与锁定规则保留
首次初始化且本地没有任何路由规则集时，应用 MUST 自动载入 `China Whitelist`（中国白名单）预置。用户可从五套预置中选择导入：`China Whitelist`、`China Blacklist`、`Global`、`Iran Whitelist`、`Russia Whitelist`；导入前 MUST 提示现有规则集将被替换并允许取消。确认导入后，所有原有未锁定规则 MUST 被预置规则替换，原有锁定规则 MUST 保留并排在导入预置规则之前；结果中每条规则 ID MUST 唯一，空或重复 ID 必须重新生成。导入成功提示成功，读取或保存预置失败提示失败且不得留下半写入结果。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（initRoutingRulesets、resetRoutingRulesetsFromPresets、resetRoutingRulesets、ensureUniqueIds）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingSettingsViewModel.kt（importPredefined、reload）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/RoutingType.kt；res/values/strings.xml 键 routing_preset_china_whitelist、routing_preset_china_blacklist、routing_preset_global、routing_preset_iran_whitelist、routing_preset_russia_whitelist、routing_settings_import_rulesets_tip、toast_success、toast_failure。

#### Scenario: 保留锁定规则后导入 Global
- **WHEN** 用户先添加一条已锁定的自定义规则，再确认导入 `Global` 预置
- **THEN** 列表顶部先保留该锁定规则，其后依次是 Global 预置规则；其他原有未锁定规则不再存在

#### Scenario: 首次无规则集
- **WHEN** 应用启动时设置存储中不存在路由规则集
- **THEN** 应用从内置的 China Whitelist 资源初始化规则列表，而不是展示空列表

### Requirement: 五套预置规则的内容与顺序
预置规则 MUST 按下列顺序与条件生成，所有规则均启用且未锁定，未写出的条件为空。`China Whitelist`：①阻断 UDP 443（端口 `443`、网络 `udp`、`block`）；②`geosite:google` 走 `proxy`；③`geoip:private` 走 `direct`；④`geosite:private` 走 `direct`；⑤中国大陆公共 DNS 的 IP 列表（含 `223.5.5.5`、`223.6.6.6`、`119.29.29.29`、`114.114.114.114` 等）走 `direct`；⑥大陆公共 DNS 域名列表（`alidns.com`、`doh.pub`、`dot.pub`、`360.cn`、`onedns.net` 等）走 `direct`；⑦`geoip:cn` 走 `direct`；⑧`geosite:cn` 走 `direct`。`China Blacklist`：①`bittorrent` 协议走 `direct`；②阻断 UDP 443；③`geosite:google` 走 `proxy`；④`geoip:private` 与 ⑤`geosite:private` 走 `direct`；⑥境外公共 DNS 的 IP 列表（含 `1.1.1.1`、`8.8.8.8`、`9.9.9.9` 等）走 `proxy`；⑦境外公共 DNS 域名列表（`cloudflare-dns.com`、`one.one.one.one`、`dns.google`、`adguard-dns.com`、`opendns.com`、`umbrella.com`、`quad9.net`、`yandex.net` 等）走 `proxy`；⑧`geoip:facebook,fastly,google,netflix,telegram,twitter` 走 `proxy`；⑨`geosite:gfw,greatfire` 走 `proxy`；⑩端口 `0-65535` 最终走 `direct`。`Global`：①阻断 UDP 443；②`geoip:private` 与 ③`geosite:private` 走 `direct`；④端口 `0-65535` 最终走 `proxy`。`Iran Whitelist`：①阻断 UDP 443；②`geoip:private` 与 ③`geosite:private` 走 `direct`；④伊朗域名 `domain:ir`、`geosite:category-ir` 走 `direct`；⑤`geoip:ir` 走 `direct`。`Russia Whitelist`：①`bittorrent` 协议走 `direct`；②阻断 UDP 443；③`geoip:private` 与 ④`geosite:private` 走 `direct`；⑤`geosite:category-ru` 走 `direct`；⑥`geoip:ru` 走 `direct`。源码中不存在名为“广告拦截”的预置规则集。

依据：V2rayNG/app/src/main/assets/custom_routing_white、custom_routing_black、custom_routing_global、custom_routing_white_iran、custom_routing_white_russia；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（resetRoutingRulesetsFromPresets）；res/values/strings.xml 键 routing_preset_china_whitelist、routing_preset_china_blacklist、routing_preset_global、routing_preset_iran_whitelist、routing_preset_russia_whitelist。

#### Scenario: 导入中国白名单预置
- **WHEN** 用户确认导入 `China Whitelist`
- **THEN** 首条规则阻断 UDP 443，随后代理 Google、直连私有 IP/域名、大陆公共 DNS、`geoip:cn` 与 `geosite:cn`，未匹配流量不由这些规则显式匹配

#### Scenario: 导入 Global 预置
- **WHEN** 用户确认导入 `Global` 且没有锁定规则
- **THEN** 列表依次为阻断 UDP 443、直连私有 IP、直连私有域名、端口 `0-65535` 走代理，共四条规则

### Requirement: 路由规则的剪贴板、二维码与 URL 导入导出
应用 MUST 支持从剪贴板或二维码文本导入规则集，也 MUST 支持将当前规则列表导出到剪贴板。输入为空白时导入 MUST 直接提示失败且不修改现有规则；输入可能为网络 URL 时，应用 MUST 优先直接获取内容，直接获取失败后再尝试经本地 HTTP 代理端口与本地代理认证重试。获取到的内容为空、JSON 非法或不是非空规则数组时，导入 MUST 提示失败并保留原有持久化规则。合法导入 MUST 经过与预置导入相同的合并规则：保留原锁定规则，替换未锁定规则，成功提示成功。导出时规则列表为空 MUST 提示失败；非空时 MUST 将包含全部当前规则的 JSON 写入剪贴板并提示成功。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingSettingsViewModel.kt（importFromClipboard、importRulesets、exportToClipboard）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/RoutingSettingActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（resetRoutingRulesets）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getHttpPort、getSocksUsername、getSocksPassword）；res/values/strings.xml 键 toast_success、toast_failure、toast_malformed_json、routing_settings_import_rulesets_tip。

#### Scenario: 导入非法 JSON
- **WHEN** 用户从剪贴板导入内容 `{invalid` 或 `[]`
- **THEN** 应用提示失败，不覆盖已持久化的规则列表

#### Scenario: 导出空规则列表
- **WHEN** 当前规则列表为空时用户选择导出
- **THEN** 应用提示失败且不覆盖剪贴板内容

### Requirement: 路由规则的匹配、合成顺序与出站归一化
生成路由配置时，应用 MUST 仅使用启用的用户规则，并保持其列表顺序；每条规则的域名、IP、进程、端口、网络与协议条件 MUST 同时满足（逻辑与），匹配 MUST 自上而下进行且首个命中的规则生效。用户规则 MUST 合成在内置/模板路由之后；本地 DNS 的 DNS 劫持规则属于更高优先级，必须置于最前。未设置进程条件的规则对所有应用生效；设置进程条件时，仅在运行环境支持进程路由且包名可解析为 UID 时保留解析到的 UID，一个 UID 都解析不到时 MUST 跳过整条规则，不得忽略进程条件后将规则应用到所有流量。`geoip:cn` 与 `geoip:private` 条件 MUST 映射为内置的仅中国/私有 IP 数据文件语义。出站标签命中策略组兜底时 MUST 使用对应 `balancerTag`；自定义出站标签在生成配置中不存在时 MUST 回退为 `proxy`；内置 `proxy`、`direct`、`block` 以及存在的自定义出站标签按原值使用。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureRouting、appendRoutingUserRule、buildUserRule、configureLocalDns）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigContextBuilder.kt；V2rayNG/app/src/main/java/com/v2ray/ang/dto/RulesetItem.kt（appliesToAllApps）；res/values/strings.xml 键 routing_settings_tips、routing_settings_process。

#### Scenario: 多条规则命中同一连接
- **WHEN** 启用规则中第 1 条匹配域名 `google.com` 并指向 `proxy`，第 2 条也匹配该域名并指向 `direct`
- **THEN** 连接采用第 1 条的 `proxy` 动作，后续规则不再参与该连接的匹配；若第 1 条被停用则采用第 2 条

#### Scenario: 自定义出站已不存在
- **WHEN** 启用规则引用的自定义出站标签在生成配置中不存在且不是内置标签或策略组
- **THEN** 该规则的出站被归一化为 `proxy`，连接不会因缺失出站标签而逃逸为直连

#### Scenario: 进程条件在当前环境不可用
- **WHEN** 一条代理规则带有包名条件，但当前为 Android 9、HEV TUN 或未开启 routeOnly，或所列包均无法解析 UID
- **THEN** 该规则被整条跳过，其他不带进程条件的规则仍正常生效

### Requirement: 域名解析策略（domainStrategy）
路由的域名解析策略 SHALL 可选且仅提供 `AsIs`、`IPIfNonMatch`、`IPOnDemand` 三个值，未保存任何值时 MUST 默认 `AsIs`。用户选择的值 MUST 立即持久化并写入生成配置的路由 `domainStrategy`。当主出站为策略组时，配置 MUST 追加指向策略组兜底标签的兜底路由：`IPIfNonMatch` 使用 `0.0.0.0/0` 与 `::/0` 的 IP 兜底；其他策略值使用网络 `tcp,udp` 的兜底。策略组遥控探测地址取自定义延迟测试 URL（默认见延迟测试要求）。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/RoutingSettingsViewModel.kt（loadDomainStrategy、setDomainStrategy）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_ROUTING_DOMAIN_STRATEGY）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureRouting、buildBalancerStrategy）；V2rayNG/app/src/main/res/values/arrays.xml（routing_domain_strategy）。

#### Scenario: 未设置策略时使用默认值
- **WHEN** 首次进入路由设置且从未保存域名解析策略
- **THEN** 当前选中项为 `AsIs`，生成配置中的路由策略也是 `AsIs`

#### Scenario: IPIfNonMatch 下的策略组兜底
- **WHEN** 用户选择 `IPIfNonMatch` 且当前主出站为策略组
- **THEN** 生成配置在用户规则后追加一条 IP 范围为 `0.0.0.0/0`、`::/0` 且 `balancerTag` 指向该策略组兜底标签的规则

### Requirement: DNS 服务器设置、默认值与输入校验
远端 DNS（Remote DNS）未配置时 MUST 默认 `https://cloudflare-dns.com/dns-query`，本地直连 DNS（Direct DNS）未配置时 MUST 默认 `223.5.5.5`，VPN DNS 未配置时 MUST 默认 `1.1.1.1`。远端 DNS 与直连 DNS 输入 MUST 按英文逗号分隔、去除首尾空白并忽略空项，仅保留纯 IP 地址或可识别的核心 DNS 地址（UDP、TCP、HTTPS、QUIC 等）；全部非法或为空时 MUST 回退到各自默认值，非法项被静默丢弃且设置页不弹出专门错误提示。VPN DNS 只接受纯 IPv4/IPv6 地址，按同样的分隔与去空规则过滤，非法项被丢弃且没有自动回退项；VPN 构建时仅把保留下来的合法地址逐个下发给系统，全部非法时不下发 DNS 服务器。VPN DNS 在开启本地 DNS 时不可编辑，FakeDNS 仅在 VPN 模式且本地 DNS 开启时可用。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getDomesticDnsServers、getRemoteDnsServers、getVpnDnsServers、parseDnsServers）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DNS_PROXY、DNS_DIRECT、DNS_VPN）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configureNetworkSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（VPN 设置区）；res/values/strings.xml 键 title_pref_remote_dns、title_pref_domestic_dns、title_pref_vpn_dns、title_pref_local_dns_enabled、title_pref_fake_dns_enabled。

#### Scenario: 直连 DNS 包含空白与非法项
- **WHEN** 用户在 Direct DNS 输入 `223.5.5.5, 8.8.8.8, not-an-address`
- **THEN** 配置只使用 `223.5.5.5` 与 `8.8.8.8`，非法项被丢弃且界面不出现错误对话框

#### Scenario: 远端 DNS 全部非法
- **WHEN** 用户清空或仅输入无效项作为 Remote DNS
- **THEN** 配置回退使用 `https://cloudflare-dns.com/dns-query`

#### Scenario: VPN DNS 只保留纯 IP
- **WHEN** 用户在 VPN 模式且本地 DNS 关闭时输入 `1.1.1.1, dns.google, 2606:4700:4700::1111`
- **THEN** 系统 VPN Builder 仅添加 `1.1.1.1` 与 `2606:4700:4700::1111`，`dns.google` 被忽略

### Requirement: 本地 DNS、FakeDNS 与 DNS 查询路由
本地 DNS 默认关闭，FakeDNS 默认关闭；FakeDNS 必须在本地 DNS 已开启时可配置，且只有两者同时开启才生效。开启本地 DNS 时，应用 MUST 生成核心 DNS 模块配置并确保存在 `dns-out` DNS 出站，同时在 VPN 路由最前插入 DNS 劫持规则：HEV TUN 下匹配 `socks` 入站、否则匹配 `tun` 入站，目标端口 `53` 的流量交给 `dns-out`。同时开启 FakeDNS 时，应用 MUST 启用核心 `fakedns` 服务；适用于所有应用（无进程条件）的已启用路由规则中，所有非 `block` 规则的域名条件（去重、保持顺序）MUST 作为 FakeDNS 的匹配域，且 FakeDNS 服务器置于 DNS 服务器列表首位；未开启 FakeDNS 时不得生成 FakeDNS 服务器。开启本地 DNS 时，适用于所有应用的已启用规则所匹配的直连类域名，其 DNS 查询使用 Direct DNS 并标记为不参与回退，仅最后一个 Direct DNS 服务器承担最终查询；这些规则所匹配的代理类域名查询使用 Remote DNS，同样仅最后一个承担最终查询；核心 DNS 模块出站查询中，来源为 `domestic-dns` 的查询走 `direct`，来源为 `dns-module` 的查询走 `proxy`（主出站为策略组时走对应均衡器），Remote DNS 服务器同时追加为该 DNS 模块的兜底服务器。DNS 模块启用并行查询、过期缓存等选项见 DNS 附加选项要求。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureFakeDns、configureLocalDns、configureDns、buildDnsFromRoutingRules）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isVpnMode）；res/values/strings.xml 键 title_pref_local_dns_enabled、summary_pref_local_dns_enabled、title_pref_fake_dns_enabled、summary_pref_fake_dns_enabled。

#### Scenario: 开启本地 DNS 但关闭 FakeDNS
- **WHEN** 用户在 VPN 模式开启本地 DNS、关闭 FakeDNS 后重启连接
- **THEN** 配置包含核心 DNS 模块、DNS 出站与端口 53 劫持规则，但不包含 FakeDNS 模块与 `fakedns` 服务器

#### Scenario: 同时开启本地 DNS 与 FakeDNS
- **WHEN** 用户开启本地 DNS 与 FakeDNS，且已有代理 Google 与直连私有域名规则
- **THEN** `fakedns` 位于 DNS 服务器列表首位，其匹配域包含来自这些非阻断规则的域名，嗅探可识别 `fakedns` 协议并由其合成地址还原域名

### Requirement: DNS Hosts、区域校验、并行查询与过期缓存
DNS Hosts 默认空，输入 MUST 为逗号分隔的 `domain:address` 列表；只有包含冒号的项有效，必须按第一个冒号分隔域名与地址并对两端去除空白，从而保留 IPv6 地址中的后续冒号；无效项被静默忽略且不弹出专门错误。用户 Hosts 中与内置 Hosts 同名的条目 MUST 覆盖内置映射。核心 DNS 模块 MUST 为适用于所有应用的阻断规则域名生成指向 `127.0.0.1` 的 Hosts 映射，并内置常见 DNS/网络服务域名的 IP 映射。区域校验默认开启；当启用规则中“适用于所有应用”的规则至少两条、最后两条均为 `direct`，且倒数第二条仅有一个以 `geoip:` 开头的 IP 条件、最后一条仅有一个以 `geosite:` 开头的域名条件且二者区域后缀相同时，系统 MUST 推导该区域并在区域校验开启时对匹配的直连 DNS 返回执行 `geoip:<区域>` 的期望结果校验，不匹配时回退远端 DNS；无法推导区域时不做区域验证，关闭开关时不做区域验证。DNS 并行查询默认关闭，开启后核心 DNS 可并行查询多个服务器并采用最快响应；DNS 过期缓存（Serve Stale）默认关闭，开启后先在有效期限内允许返回过期结果并同时刷新。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（buildDnsHostsFromRoutingRules、configureDns、buildDnsFromRoutingRules、buildDnsValidateRegionFromRoutingRules）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigContextBuilder.kt（calculateRoutingRegionForDns）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；res/values/strings.xml 键 title_pref_dns_hosts、summary_pref_dns_hosts、title_pref_dns_validate_region、summary_pref_dns_validate_region、title_dns_parallel_query、title_dns_serve_stale。

#### Scenario: 输入含 IPv6 的 Hosts
- **WHEN** 用户在 DNS Hosts 输入 `dns.google:8.8.8.8, ipv6.example:2606:4700:4700::1111`
- **THEN** 生成 `dns.google → 8.8.8.8` 与 `ipv6.example → 2606:4700:4700::1111` 两条映射，IPv6 地址未被第二个冒号截断

#### Scenario: 阻断规则域名的 Hosts 映射
- **WHEN** 某条已启用且无进程条件的阻断规则域名为 `ads.example.com`，并且使用核心 DNS 模块
- **THEN** DNS Hosts 包含 `ads.example.com → 127.0.0.1`

#### Scenario: 关闭并行查询与过期缓存
- **WHEN** 用户保持两个开关为默认关闭状态
- **THEN** 生成的核心 DNS 配置不启用并行查询与过期结果返回

### Requirement: 流量嗅探与 routeOnly
流量嗅探默认开启，默认识别 `http`、`tls`、`quic` 并从流量中提取目标域名；关闭嗅探后 MUST 清除模板中的协议覆盖列表，使入站嗅探不再对这些协议生效。`routeOnly` 默认关闭；开启后 MUST 仅将嗅探出的域名用于路由匹配，并保持实际转发目标地址为原始 IP 地址。即使嗅探开关关闭，只要 FakeDNS 开启，入站嗅探 MUST 仍处于启用状态并向协议覆盖列表加入 `fakedns`。源码设置项不包含独立的 `metadataOnly` 开关。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureInbounds）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/assets/v2ray_config.json（inbounds[0].sniffing）；res/values/strings.xml 键 title_pref_sniffing_enabled、summary_pref_sniffing_enabled、title_pref_route_only_enabled、summary_pref_route_only_enabled。

#### Scenario: 默认开启嗅探
- **WHEN** 用户未修改嗅探与 FakeDNS 设置并启动连接
- **THEN** 入站嗅探启用，协议覆盖为默认的 `http`、`tls`、`quic`，`routeOnly` 关闭

#### Scenario: 开启 routeOnly
- **WHEN** 用户开启 `Enable routeOnly`
- **THEN** 生成配置中嗅探的 `routeOnly` 为真，路由可使用嗅探域名，但目标地址保持为 IP

#### Scenario: 关闭嗅探但开启 FakeDNS
- **WHEN** 用户同时设置嗅探关闭、FakeDNS 开启
- **THEN** 入站嗅探仍启用且协议覆盖包含 `fakedns`

### Requirement: MUX 设置与出站应用规则
全局 MUX 默认关闭；开启后 TCP 并发连接数默认 `8`、XUDP 并发连接数默认 `8`、MUX 隧道内 QUIC 处理策略默认 `reject`，可选值为 `reject`、`allow`、`skip`。设置页以 `-1` 到 `1024` 的标题提示并发范围，但 MUST 仅把输入的原始文本持久化，不做数值范围拦截、整数校验或专门错误提示；QUIC 策略下拉仅在 MUX 开启且 XUDP 并发原始值可解析为不小于 `0` 的整数时启用。对非 XDRIVE 出站，MUX 关闭时 MUST 禁用 MUX 并将并发连接数置为 `-1`。MUX 开启时，应用 MUST 仅对支持该能力的出站启用并写入并发数与 QUIC 策略；Shadowsocks、SOCKS、HTTP、Trojan、WireGuard、Hysteria、Hysteria2、Masque 与 XHTTP 传输 MUST 忽略全局 MUX 开关。VLESS 出站启用 MUX 且流控 `flow` 非空时，TCP 并发连接数 MUST 强制为 `-1`。XDRIVE 传输必须始终使用 MUX，不受全局开关影响。在按整数解析全局 MUX 并发参数的路径中，输入不是合法整数会使出站配置构建失败且不产生用户提示。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（updateOutboundWithGlobalSettings、buildXdriveMux）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（MUX 设置区）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（ensureDefaultSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_MUX_*、DEFAULT_MUX_XUDP_CONCURRENCY）；V2rayNG/app/src/main/res/values/arrays.xml（mux_xudp_quic_value）；res/values/strings.xml 键 title_pref_mux_enabled、summary_pref_mux_enabled、title_pref_mux_concurrency、title_pref_mux_xudp_concurrency、title_pref_mux_xudp_quic。

#### Scenario: 默认关闭 MUX
- **WHEN** 用户未开启 MUX 并为支持的出站生成配置
- **THEN** 出站 MUX 关闭且并发连接数为 `-1`

#### Scenario: 对 VLESS 流控出站启用 MUX
- **WHEN** 用户开启 MUX 且所选 VLESS 出站带有非空 `flow`
- **THEN** 出站 MUX 启用，但 TCP 并发连接数被设为 `-1`，XUDP 并发数与 QUIC 处理策略仍采用设置值

#### Scenario: MUX 对不支持协议的出站
- **WHEN** 用户开启 MUX 且当前出站协议为 Trojan 或 Shadowsocks
- **THEN** 该出站不启用全局 MUX，仍按关闭 MUX 的状态生成

### Requirement: 分片（Fragment）设置
全局分片默认关闭；开启后分片包范围默认 `tlshello`，可选 `tlshello`、`1-1`、`1-2`、`1-3`、`1-5`；分片长度范围默认 `50-100`，分片间隔默认 `10-20`，最大分片数默认 `10`。这三个文本字段在设置页 MUST 按原始字符串持久化，不做范围或格式校验、不弹出专门错误提示。全局分片只应用于启用了 TLS 或 REALITY 安全层且未配置 `dialerProxy` 的出站；非 TLS/REALITY 或存在 `dialerProxy` 的出站 MUST 不受全局分片影响。安全层为 REALITY 且包范围为 `tlshello` 时 MUST 改用 `1-3`。当节点自身已配置 `finalMask` 时，必须保留节点配置而不注入全局分片。注入内容 MUST 包含 TCP 的 `fragment` 掩码（使用上述包范围、长度、间隔与最大分片数）以及 UDP 的 `noise` 掩码；若已有同名非空掩码列表则不覆盖。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（updateOutboundFragment、updateOutboundFinalMask）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（Fragment 设置区）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（ensureDefaultSettings）；V2rayNG/app/src/main/res/values/arrays.xml（fragment_packets）；res/values/strings.xml 键 title_pref_fragment_enabled、title_pref_fragment_packets、title_pref_fragment_length、title_pref_fragment_interval、title_pref_fragment_maxsplit。

#### Scenario: 默认关闭分片
- **WHEN** 用户未开启分片并连接任意出站
- **THEN** 全局分片设置不会向该出站注入 `fragment` 或配套 `noise` 掩码

#### Scenario: TLS 出站使用默认分片
- **WHEN** 用户开启分片且未修改四个分片参数，所选出站为 TLS 且没有 `finalMask`
- **THEN** TCP `fragment` 掩码使用包范围 `tlshello`、长度 `50-100`、间隔 `10-20`、最大分片数 `10`

#### Scenario: REALITY 出站使用 tlshello
- **WHEN** 用户开启分片、包范围保持 `tlshello`，所选出站安全层为 REALITY
- **THEN** 实际写入的 TCP 分片包范围改为 `1-3`

### Requirement: 分应用代理模式、已安装应用选择与 VPN 生效
分应用代理默认关闭，其“绕过所选应用”模式（Bypass）默认关闭，已选包名集合默认空。分应用代理必须允许在“一般模式”与“Bypass 模式”间切换：一般模式下勾选的应用走代理、未勾选的应用直连；Bypass 模式下勾选的应用直连、未勾选的应用走代理。代理模式开关、Bypass 开关或任一应用选择变化后 MUST 立即持久化并触发核心服务重启请求。选择页 MUST 列出可联网的已安装应用，支持按应用名或包名进行不区分大小写的包含搜索；应用列表 MUST 将已选应用置顶、普通应用排在系统应用之前，其余按名称排序。分应用设置在 VPN 模式生效：总开关关闭或未选择任何应用时，系统 VPN MUST 仅排除本应用自身；开启后，Bypass 模式 MUST 禁止所选应用（并总是包含自身）使用 VPN，一般模式 MUST 将所选应用中的非自身包名逐个加入允许列表，且自身不得留在允许列表；对已卸载或包管理器找不到的包名 MUST 忽略该包继续处理其他应用，不得导致 VPN 启动失败。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/PerAppProxyViewModel.kt（构造默认值、toggle、setPerAppProxyEnabled、setBypassAppsEnabled、loadApps、applyFilter、sortApps）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/PerAppProxyActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configurePerAppProxy）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_PER_APP_PROXY、PREF_PER_APP_PROXY_SET、PREF_BYPASS_APPS）；res/values/strings.xml 键 title_pref_per_app_proxy、summary_pref_per_app_proxy、per_app_proxy_settings_enable、switch_bypass_apps_mode、menu_item_search。

#### Scenario: 分应用默认关闭
- **WHEN** 用户未开启分应用代理并启动 VPN
- **THEN** VPN 仅排除本应用自身，其余应用按普通 VPN 路由转发

#### Scenario: 一般模式下只允许勾选应用
- **WHEN** 用户开启分应用代理且关闭 Bypass，只勾选应用 A
- **THEN** 系统 VPN 只允许应用 A 进入，本应用自身及其他未勾选应用均不经过 VPN

#### Scenario: Bypass 模式下排除勾选应用
- **WHEN** 用户开启分应用代理和 Bypass 并勾选应用 A
- **THEN** 系统 VPN 排除应用 A 与本应用自身，其他未勾选应用仍经过 VPN

#### Scenario: 已选包名已卸载
- **WHEN** 选中集合包含一个当前设备上不存在的包名以及一个仍安装的应用
- **THEN** 不存在的包被忽略，VPN 仍成功启动并对其余应用应用所选规则

### Requirement: 分应用列表的批量操作、自动选择与导入导出
分应用列表菜单 MUST 提供全选/取消全选当前可见应用、反选当前可见应用、自动选择应代理应用、从剪贴板导入选择与导出选择。全选在当前可见应用全部已选时 MUST 取消这些应用，否则 MUST 选中它们；反选 MUST 仅翻转当前可见应用的选中状态，不影响被搜索条件过滤掉的应用；两者成功后 MUST 持久化选择、自动开启分应用总开关并触发服务重启。自动选择 MUST 从内置远程包名清单地址获取文本，必要时先经本地 HTTP 代理端口及认证重试；远程与代理均无内容时必须回退内置包名清单。自动选择仅对已安装应用生效：强制代理规则把 `com.google` 开头且不是 `com.google.android.webview` 的应用视为应代理，其余应用以“包名是否作为整段清单文本的子串出现”判定；再按当前 Bypass 模式取反得到最终选中集合。剪贴板导入不强制 Google 规则，采用同样的“已安装应用包名是否出现在导入文本任意位置”的子串匹配与 Bypass 取反；剪贴板为空时不做任何修改，结果成功后自动开启分应用总开关并触发重启。导出 MUST 将第一行写为 Bypass 模式的布尔值（`true`/`false`），其后每行写一个已选包名，并提示成功。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/PerAppProxyViewModel.kt（selectAll、invertSelection、selectProxyAppAuto、importProxyApp、exportProxyApp、applyProxyAppList、enablePerAppProxyAndRestart）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/AppSelection.kt（invert、fromProxyList、shouldProxy）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（ANDROID_PACKAGE_NAME_LIST_URL）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/PerAppProxyActivity.kt；res/values/strings.xml 键 menu_item_select_all、menu_item_invert_selection、menu_item_select_proxy_app、menu_item_import_proxy_app、menu_item_export_proxy_app、toast_success、toast_failure。

#### Scenario: 搜索后全选
- **WHEN** 用户将列表过滤为仅显示两个应用，其中只有一个已选，然后执行全选
- **THEN** 两个可见应用都被选中，过滤掉的其他应用选中状态不变；选择被持久化且分应用总开关被开启

#### Scenario: 自动选择应用
- **WHEN** 用户执行自动选择且当前为一般模式
- **THEN** 清单中出现的已安装应用以及除 `com.google.android.webview` 外的 `com.google*` 应用被选中，其余应用不被选中；成功后总开关开启并请求重启服务

#### Scenario: 剪贴板导入包含包名子串
- **WHEN** 用户从剪贴板导入文本 `com.example.a.com.example.b` 且设备已安装 `com.example.a`
- **THEN** 因 `com.example.a` 作为文本子串出现而被视为应代理；若当前为 Bypass 模式则从最终选中集合中排除；导入成功后自动开启分应用总开关

#### Scenario: 导出选择
- **WHEN** 当前 Bypass 为开启且选中集合包含 `com.example.a`
- **THEN** 剪贴板得到以 `true` 开头、后接换行与 `com.example.a` 的文本，并提示成功

### Requirement: VPN 接口的 IPv6、MTU、Bypass LAN 与 HTTP 代理
VPN 接口 MTU 默认 `1500`，输入无法解析为整数时 MUST 回退 `1500`。Bypass LAN 选项默认 `Bypass`，可选 `Follow config`、`Bypass`、`Not Bypass`：`Bypass` 时 VPN MUST 只把局域网旁路路由加入系统 VPN，`Not Bypass` 时 MUST 添加 IPv4 默认路由 `0.0.0.0/0`；`Follow config` 时必须从当前路由规则推导是否存在适用于所有应用且直连 `geoip:private` 或 `geosite:private` 的规则（选中自定义配置时检查其原始规则），可推导为旁路则旁路，否则不旁路。IPv6 默认关闭；关闭时不得向 VPN 添加 IPv6 地址或 IPv6 路由；开启时 MUST 添加所选接口配置的 IPv6 客户端地址，并按 Bypass LAN 结果添加路由：旁路时加入 `2000::/3` 与 `fc00::/18`，不旁路时加入 `::/0`。接口地址可选七种预置配置，默认索引 `0`，无效或缺失索引 MUST 回退索引 `0`。在 Android 10 及以上，若“为 VPN 添加 HTTP 代理”开启且本地代理有效可用，VPN MUST 将 HTTP 代理设置为回环地址上的本地 HTTP 端口（端口规则见本地代理要求）；该选项默认关闭，Android 10 以下不设置 HTTP 代理。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configureNetworkSettings、configurePlatformFeatures）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（routingRulesetsBypassLan、getCurrentVpnInterfaceAddressConfig、getVpnMtu）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DEFAULT_VPN_BYPASS_LAN、VPN_MTU、ROUTED_IP_LIST）；V2rayNG/app/src/main/res/values/arrays.xml（vpn_bypass_lan_value、vpn_interface_address_value、vpn_interface_address）；res/values/strings.xml 键 title_pref_vpn_bypass_lan、title_pref_vpn_mtu、title_pref_vpn_interface_address、title_pref_ipv6_enabled、summary_pref_ipv6_enabled、title_pref_append_http_proxy、summary_pref_append_http_proxy、title_pref_use_hev_tunnel、summary_pref_use_hev_tunnel。

#### Scenario: 默认 VPN 网络参数
- **WHEN** 用户未修改 VPN 接口设置并启动 VPN
- **THEN** VPN MTU 为 `1500`，不添加任何 IPv6 地址和 IPv6 路由，Bypass LAN 采用默认的绕过模式并下发局域网旁路路由

#### Scenario: 开启 IPv6 且不绕过局域网
- **WHEN** 用户开启 IPv6，并将 Bypass LAN 设为 `Not Bypass`
- **THEN** VPN 添加所选配置的 IPv6 客户端地址及 `::/0` 路由，同时 IPv4 使用 `0.0.0.0/0`

#### Scenario: Follow config 跟随即有规则
- **WHEN** 用户将 Bypass LAN 设为 `Follow config`，且当前路由规则中存在对所有应用生效的 `geoip:private` 直连规则
- **THEN** VPN 判定为绕过局域网并只下发旁路路由；若不包含私有地址直连规则则不旁路而下发默认路由

### Requirement: 本地代理、SOCKS/HTTP 端口、认证与 LAN 共享
本地代理默认开启，默认静态本地 SOCKS 端口 `10808`；用户输入的静态端口无法解析为整数时 MUST 回退 `10808`。本地代理在 VPN 使用 HEV TUN、Root 模式或开启 Root LAN 共享时必须保持启用而不可关闭；关闭后不得保留 SOCKS 或 HTTP 入站，依赖本地代理的订阅更新等功能无法经代理工作。动态本地代理端口默认关闭；开启后必须在 `10000`（含）至 `65535`（不含）之间随机生成端口并保存为运行端口，运行时优先复用 `10000` 至 `65535` 范围内已保存的运行端口，缺失或越界时重新生成。SOCKS 与 HTTP 端口规则 MUST 为：Xray 核心下 HTTP 与 SOCKS 共用 SOCKS 端口，不额外生成独立 HTTP 入站；非 Xray 核心下额外生成 HTTP 入站，端口为 SOCKS 端口加 `1`。SOCKS5 UDP 默认开启，关闭后入站 UDP 必须禁用。本地代理用户名与密码默认空，均去除首尾空白；仅当用户名和密码都非空时才启用密码认证并写入账户，只有一项非空时不得启用认证而应使用无认证模式。允许局域网连接默认关闭，关闭时入站只监听回环地址；开启时保留模板的局域网监听地址，允许其他设备连接本地代理，并且每次启动服务时 MUST 提示“允许局域网连接，请确保处于可信网络”的风险警告。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureInbounds）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getSocksPort、refreshRuntimeSocksPort、getHttpPort、getSocksUsername、getSocksPassword）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PORT_SOCKS、DEFAULT_SOCKS_ENABLE_UDP、PREF_ENABLE_LOCAL_PROXY、PREF_PROXY_SHARING）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startService）；res/values/strings.xml 键 title_pref_enable_local_proxy、summary_pref_enable_local_proxy、title_pref_socks_port、title_pref_dynamic_socks_port、summary_pref_dynamic_socks_port、title_pref_socks_enable_udp、summary_pref_socks_enable_udp、title_pref_proxy_sharing_enabled、toast_warning_pref_proxysharing_short。

#### Scenario: 默认本地代理端口
- **WHEN** 用户使用默认静态端口与 Xray 核心启动服务
- **THEN** 本地 SOCKS 监听 `10808`，HTTP 使用同一端口，不生成独立 HTTP 入站；SOCKS5 UDP 可用且不需要认证

#### Scenario: 关闭本地代理
- **WHEN** 当前为不强制本地代理的环境，用户关闭“启用本地代理”并重启服务
- **THEN** 生成配置不包含 SOCKS 或 HTTP 入站，本地代理功能不可用

#### Scenario: 开启动态端口
- **WHEN** 用户开启动态本地代理端口且尚无有效运行端口
- **THEN** 应用生成并保存一个位于 `10000`–`65534` 的随机端口，后续配置生成复用该端口直到需要重新生成

#### Scenario: 只填写用户名
- **WHEN** 用户只填写本地代理用户名而密码为空
- **THEN** 入站 SOCKS 认证方式保持无认证，不启用密码账户

#### Scenario: 开启局域网共享并启动
- **WHEN** 用户开启允许局域网连接并启动服务
- **THEN** 本地入站不再仅监听回环地址，启动时显示可信网络风险警告

### Requirement: 仅代理模式、HEV TUN 与进程路由前提
运行模式默认 `VPN`，可选项为 `VPN` 与 `Proxy only`；只有保存值为 `VPN` 或尚未保存时才属于 VPN 模式。选择 `Proxy only` 后，应用 MUST 由仅代理服务启动核心而不创建 Android VPN 接口或 VPN Builder，仅通过本地代理入站提供代理能力；分应用代理的 VPN 选择规则在该模式下不生效。仅代理模式下，VPN 专属设置（本地 DNS、FakeDNS、VPN DNS、Bypass LAN、VPN 接口地址、VPN MTU、HEV TUN 及其日志级别与读写超时）MUST 在界面禁用，但已有值保留且不删除。VPN 模式下“Use Hev TUN”默认开启：开启时使用 HEV TUN，并强制开启本地代理，用户开启 HEV TUN 时若本地代理原本关闭必须同时将其打开；HEV 日志级别默认 `warn`，读写超时默认 `300,60`，仅在 HEV TUN 生效时可编辑。关闭 HEV TUN 的 VPN 使用 Xray 核心 TUN 并生成带 TUN 入站的配置。自定义规则的进程/包名条件仅在 Android 10 及以上、使用 Xray TUN（即 VPN 模式且 HEV TUN 关闭）并且 `routeOnly` 开启时才可用于路由；在 Android 10 以下、HEV TUN 开启或 `routeOnly` 关闭时，规则编辑页必须禁用进程条件输入并保留已有进程值，应用不得把这些进程条件用于不支持的运行环境。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isVpnMode、isUsingHevTun、canUseProcessRouting）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startService）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreProxyOnlyService.kt（onStartCommand）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（needTun、configureInbounds）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt（模式与 HEV TUN 设置区）；V2rayNG/app/src/main/res/values/arrays.xml（mode_value）；res/values/strings.xml 键 title_pref_use_hev_tunnel、summary_pref_use_hev_tunnel、title_pref_local_dns_enabled、title_pref_fake_dns_enabled、title_pref_vpn_dns、title_pref_vpn_mtu、routing_settings_process。

#### Scenario: 切换到仅代理模式
- **WHEN** 用户将运行模式从 `VPN` 切换为 `Proxy only` 并连接
- **THEN** 应用启动仅代理服务，不创建系统 VPN，VPN 专属设置项在界面不可编辑但之前保存的 MTU、DNS 等值仍保留；本地代理按当前端口设置可用

#### Scenario: 开启 HEV TUN 时自动启用本地代理
- **WHEN** 用户在 VPN 模式保持 HEV TUN 默认开启，并将原本关闭的本地代理尝试关闭，或在本地代理关闭时开启 HEV TUN
- **THEN** 本地代理被强制保持或自动设为开启，设置页的本地代理开关不可关闭，HEV 日志与读写超时字段可编辑

#### Scenario: 进程路由条件可用
- **WHEN** 运行环境为 Android 10 及以上、VPN 模式关闭 HEV TUN 且开启 routeOnly
- **THEN** 规则编辑页可编辑进程字段，带包名条件的启用规则在包名可解析为 UID 时参与路由；在 Android 9、HEV TUN 或 routeOnly 关闭的任一情况下，该字段被禁用且带进程条件的规则不会匹配所有应用

### Requirement: 延迟测试 URL、真实延迟并发与出站域名解析方式
真实延迟测试 URL 默认 `https://www.gstatic.com/generate_204`，用于真实延迟测量与策略组探测；备用第二测试 URL 固定为 `https://www.google.com/generate_204`，不可由用户配置。自定义延迟测试 URL MUST 按原始文本保存和使用，设置页不校验 URL 格式也不弹出专门错误提示。真实延迟并发测试数默认 `16`，输入无法解析为整数时 MUST 回退 `16`，可解析值 MUST 被限制在 `1` 至 `128` 之间（超出范围取最近边界）。出站服务器域名解析方式可选 `0` 不解析、`1` 解析并加入 DNS Hosts、`2` 解析并替换域名，默认 `1`。选择 `0` 时保持节点域名为出站服务器地址且不自动解析；选择 `1` 时 MUST 对仍为域名的代理出站解析其服务器地址，优先使用 IPv6 与否由“优先 IPv6”开关决定（默认关闭），解析成功后加入核心 DNS Hosts 并为出站设置 `UseIP` 与启用 IPv6 优先标记的 Happy Eyeballs（交错值 `2`），解析失败保持域名且不写映射；选择 `2` 时 MUST 在构建出站时解析节点域名并用首个解析结果替换服务器地址，解析失败或无结果时回退原域名。

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getDelayTestUrl、getRealPingConcurrency）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DELAY_TEST_URL、DELAY_TEST_URL2、DEFAULT_OUTBOUND_DOMAIN_RESOLVE_METHOD）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（buildBalancerStrategy、resolveOutboundDomainsToHosts）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（getServerAddress）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/SettingsActivity.kt；V2rayNG/app/src/main/res/values/arrays.xml（outbound_domain_resolve_method）；res/values/strings.xml 键 title_pref_delay_test_url、title_pref_real_ping_concurrency、title_pref_prefer_ipv6、summary_pref_prefer_ipv6。

#### Scenario: 默认延迟测试地址
- **WHEN** 用户未修改延迟测试 URL 并发起真实延迟测试或使用策略组探测
- **THEN** 使用 `https://www.gstatic.com/generate_204`；需要第二个地址时固定使用 `https://www.google.com/generate_204`

#### Scenario: 真实延迟并发数越界或非法
- **WHEN** 真实延迟并发输入为 `0`、`999` 或 `abc`
- **THEN** 实际并发分别被限制或回退为 `1`、`128`、`16`

#### Scenario: 出站解析方式默认为加入 DNS Hosts
- **WHEN** 用户保持解析方式默认值 `1`，当前代理节点服务器为域名且解析成功
- **THEN** 节点出站服务器仍保留该域名，同时解析结果被写入核心 DNS Hosts，出站启用 `UseIP` 与交错值为 `2` 的 Happy Eyeballs

#### Scenario: 解析并替换域名
- **WHEN** 用户选择解析方式 `2`，当前节点服务器域名解析到一个或多个 IP
- **THEN** 出站服务器地址改用首个解析 IP；若没有解析结果则保持原域名

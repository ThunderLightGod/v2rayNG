# vpn-service Spec Delta

## Purpose
定义 Android 版 v2rayNG 的系统集成与 VPN 服务生命周期契约：运行模式分派、VPN 授权与建立、虚拟网卡参数、Xray 内核与 tun2socks 的启停与失败处理、前台通知、快捷磁贴、应用快捷方式、外部 Intent 入口、广播自启/自动化以及相关权限与清单声明。

## ADDED Requirements

### Requirement: 运行模式选择与启动分派
应用 SHALL 按设置项 `pref_mode` 选择运行模式：值为空或等于 `VPN` 时使用 VPN 模式；其他值在未启用 root 模式时使用仅代理模式。设置项 `pref_root_mode_enabled`（默认 `false`）优先于上述模式选择；若启用 root 模式但设备无 root 能力，MUST 提示 `toast_root_required`（"Root access is required for this feature"）并中止启动。主界面切换按钮在服务已运行时停止服务，在服务未运行时启动：VPN 模式须先完成 VPN 授权确认（见「VPN 授权确认与拒绝/撤销」），仅代理模式与 root 模式 MUST 直接启动而不弹出 VPN 授权。快捷磁贴、桌面快捷方式、桌面小部件、Tasker 与开机广播等非主界面入口 MUST 直接分派到当前模式的启动路径，不经过主界面的 VPN 授权确认流程。

#### Scenario: 默认模式为 VPN
- **WHEN** 用户从未修改 `pref_mode` 且未启用 root 模式，在主界面点击启动
- **THEN** 应用先请求 VPN 授权确认，获得同意后以 VPN 模式启动服务

#### Scenario: 切换为仅代理模式
- **WHEN** 用户把 `pref_mode` 设为非 `VPN` 的值，在主界面点击启动
- **THEN** 应用不弹出 VPN 授权确认，直接以仅代理模式启动服务

#### Scenario: root 模式不可用
- **WHEN** `pref_root_mode_enabled` 为 `true` 且设备没有可用的 root
- **THEN** 应用提示 "Root access is required for this feature"（`toast_root_required`）且不启动任何服务

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（handleFabAction / requestServiceStart / startV2Ray）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isVpnMode / isRootMode）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startContextService）；V2rayNG/app/src/main/res/values/strings.xml 键 toast_root_required。

### Requirement: 启动前配置校验与用户提示
无论从哪个入口启动，应用 MUST 在启动前校验当前选中的配置并按以下规则提示：未选择配置时提示 `app_tile_first_use`（"Add a profile in the app before using this feature."），快捷切换入口返回失败；选中 GUID 无法解码为配置时提示 `toast_config_file_invalid`（"Invalid config"）；非复杂类型配置的服务器地址既不是合法 URL 也不是纯 IP 地址时同样提示 `toast_config_file_invalid` 并中止启动。配置 `insecure` 为 `true` 且 `pinnedCA256` 为空时，MUST 以错误提示样式显示 `toast_allow_insecure_deprecated` 并把该文本复制到剪贴板（启动仍继续）。普通启动在 `pref_proxy_sharing_enabled` 为 `true` 时提示 `toast_warning_pref_proxysharing_short`（局域网共享警告），否则提示 `toast_services_start`（"Starting service"）。前台服务启动被系统拒绝（无权限或后台启动限制）时，MUST 弹出包含失败原因信息的提示且不崩溃。

#### Scenario: 未选择配置时启动
- **WHEN** 没有选中任何配置，用户点击磁贴或主界面启动
- **THEN** 提示 "Add a profile in the app before using this feature." 且不启动服务

#### Scenario: 配置无效
- **WHEN** 选中配置无法解码，或其服务器字段既非合法 URL 也非纯 IP
- **THEN** 提示 "Invalid config" 且不启动服务

#### Scenario: 不安全的节点与局域网共享提示
- **WHEN** 选中配置 `insecure=true` 且未设置 `pinnedCA256`，同时开启了 `pref_proxy_sharing_enabled`
- **THEN** 应用以错误样式提示不安全节点文案并复制到剪贴板，随后提示局域网共享警告，且仍继续启动

#### Scenario: 系统禁止启动前台服务
- **WHEN** 系统抛出缺少前台服务权限或不允许后台启动前台服务的异常
- **THEN** 应用提示异常消息并以失败结束本次启动，不崩溃

依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startServiceFromToggle / startService / startContextService）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（startV2Ray）；V2rayNG/app/src/main/res/values/strings.xml 键 app_tile_first_use、toast_config_file_invalid、toast_allow_insecure_deprecated、toast_warning_pref_proxysharing_short、toast_services_start。

### Requirement: VPN 授权确认与拒绝/撤销
在主界面以 VPN 模式启动且尚未获得 VPN 授权时，应用 MUST 调用系统 VPN 准备流程并展示同意界面；用户同意（返回 `RESULT_OK`）后才继续启动，用户取消或拒绝时 MUST 不启动服务、保持停止状态且不显示额外错误。系统 `VpnService.prepare` 返回无需确认时直接启动。VPN 服务自身在建立连接前 MUST 再次检查 VPN 授权，未获授权时 MUST 放弃建立虚拟网卡、不启动 Xray 内核，并以非粘性方式停止服务、移除前台通知。运行中用户或其他 VPN 应用撤销授权时，服务 MUST 执行完整停止流程（关闭虚拟网卡、停止内核与 tun2socks、移除通知）。在 Android 16（CINNAMON_BUN）及以上，从主界面启动前 MUST 请求本地网络权限 `ACCESS_LOCAL_NETWORK`（不阻塞启动）。

#### Scenario: 首次启动请求授权并同意
- **WHEN** VPN 模式且系统返回需要确认的授权 Intent，用户点击同意
- **THEN** 应用继续启动 VPN 服务并建立连接

#### Scenario: 用户拒绝或取消授权
- **WHEN** 系统授权界面返回非 `RESULT_OK`
- **THEN** 不启动服务，服务保持停止，无新增提示

#### Scenario: 授权在服务建立前丢失
- **WHEN** 服务收到启动命令但 `VpnService.prepare` 返回非空（例如由开机广播、磁贴或快捷方式直接启动且无授权）
- **THEN** 不建立虚拟网卡、不启动内核，服务停止且通知被移除

#### Scenario: 运行中被撤销授权
- **WHEN** 连接期间系统回调 `onRevoke`
- **THEN** 服务关闭虚拟网卡、停止内核与 tun2socks、取消通知并进入停止状态

依据：V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（requestVpnPermission / requestServiceStart / startV2Ray）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（onRevoke / setupVpnService / onDestroy）；V2rayNG/app/src/main/AndroidManifest.xml。

### Requirement: VPN 服务启动、重复启动与前台化
VPN 服务每次收到启动命令 MUST 首先进入前台状态（若尚无通知则用应用名构造通知），重复启动命令也 MUST 如此。服务使用启动锁保证同一时刻只有一次启动进行中：启动进行中再次收到启动命令时 MUST 忽略并返回非粘性结果，不重建虚拟网卡、不重复启动内核。系统始终开启的 VPN 重启（Intent 为 `null` 或 action 为 `android.net.VpnService`）MUST 被接受并重置启动锁后继续启动。启动成功后服务 MUST 返回 `START_STICKY`，向界面发送启动成功消息，并用当前配置更新通知。启动失败（授权缺失、虚拟网卡建立失败、内核未能进入运行状态）时 MUST 释放已获取资源、取消通知并停止服务，返回非粘性结果以避免无限重启。

#### Scenario: 首次启动成功
- **WHEN** 有合法配置、已授权且虚拟网卡与内核均启动成功
- **THEN** 服务处于前台、返回 `START_STICKY`，界面收到启动成功消息，通知标题为当前配置备注名

#### Scenario: 启动进行中重复收到命令
- **WHEN** 第一次启动尚未完成时再次收到启动命令
- **THEN** 服务保持前台但不重复执行启动，返回非粘性结果

#### Scenario: 系统始终开启 VPN 重启服务
- **WHEN** 系统以 `null` Intent 或 `android.net.VpnService` action 启动服务
- **THEN** 服务重置可能残留的启动锁并正常建立 VPN 与内核

#### Scenario: 建立虚拟网卡失败
- **WHEN** 配置阶段抛出异常或无法建立虚拟网卡
- **THEN** 服务释放资源、取消通知并停止自身，返回非粘性结果

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（onStartCommand / setupVpnService / configureVpnService / tryLockStart / unlockStart）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/NotificationManager.kt（ensureForeground / showNotification / cancelNotification）；V2rayNG/app/src/main/AndroidManifest.xml。

### Requirement: VPN 虚拟网卡地址、MTU、路由与平台参数
建立虚拟网卡时，VPN MUST 按以下可观察参数配置：IPv4 客户端地址取自 `pref_vpn_interface_address_config_index` 选择的预置方案并附加 `/30` 前缀，可选值为 `10.10.14.1`（索引 `0`，默认/越界回退）、`10.1.0.1`、`10.0.0.1`、`172.31.0.1`、`172.20.0.1`、`172.16.0.1`、`192.168.100.1`；MTU 取自 `pref_vpn_mtu`，缺省或无法解析为整数时为 `1500`；DNS 服务器取自 `pref_vpn_dns`（缺省 `1.1.1.1`），按英文逗号拆分并去除首尾空白，仅保留纯 IP 地址字面量（IPv4/IPv6），非法项被丢弃；若最终没有任何合法 DNS，则不添加 DNS 服务器。路由规则由 `pref_vpn_bypass_lan` 决定：值为 `1`（默认）时绕过局域网，值为 `2` 时不绕过（路由 `0.0.0.0/0`），值为 `0` 时按当前配置自动判定（仅当对全部应用生效的直连规则包含 `geosite:private` 或 `geoip:private`，或自定义配置的直连路由规则包含二者之一时绕过，否则不绕过）。绕过局域网时 IPv4 MUST 路由至 `AppConfig.ROUTED_IP_LIST` 列出的 31 个非局域网网段（`0.0.0.0/5`、`8.0.0.0/7`、`11.0.0.0/8`、`12.0.0.0/6`、`16.0.0.0/4`、`32.0.0.0/3`、`64.0.0.0/2`、`128.0.0.0/3`、`160.0.0.0/5`、`168.0.0.0/6`、`172.0.0.0/12`、`172.32.0.0/11`、`172.64.0.0/10`、`172.128.0.0/9`、`173.0.0.0/8`、`174.0.0.0/7`、`176.0.0.0/4`、`192.0.0.0/9`、`192.128.0.0/11`、`192.160.0.0/13`、`192.169.0.0/16`、`192.170.0.0/15`、`192.172.0.0/14`、`192.176.0.0/12`、`192.192.0.0/10`、`193.0.0.0/8`、`194.0.0.0/7`、`196.0.0.0/6`、`200.0.0.0/5`、`208.0.0.0/4`、`240.0.0.0/4`）。在 Android 10 及以上，VPN MUST 标记为不计费（metered=false）；当 `pref_append_http_proxy` 为 `true` 且本地代理可用时，MUST 为 VPN 设置指向 `127.0.0.1:<HTTP 端口>` 的 HTTP 代理，端口等于当前本地 SOCKS 端口（Xray 内核使用同一端口，非 Xray 内核为 SOCKS 端口 +1）。

#### Scenario: 默认 VPN 网络参数
- **WHEN** 各 VPN 设置均为默认值（未选择接口方案、未设置 MTU/DNS、`pref_vpn_bypass_lan=1`、未开启 IPv6）
- **THEN** 虚拟网卡地址为 `10.10.14.1/30`、MTU 为 `1500`、DNS 为 `1.1.1.1`，路由为绕过局域网的 31 个网段而非 `0.0.0.0/0`

#### Scenario: 选择其他接口方案与自定义参数
- **WHEN** 用户选择索引 `6` 的接口方案、设置 MTU 为 `1400`、DNS 为 `"1.1.1.1, 8.8.8.8, https://dns.example/dns-query"`
- **THEN** 地址为 `192.168.100.1/30`、MTU 为 `1400`，仅 `1.1.1.1` 与 `8.8.8.8` 被设为 DNS，非纯 IP 项被忽略

#### Scenario: 关闭绕过局域网
- **WHEN** `pref_vpn_bypass_lan` 为 `2`
- **THEN** IPv4 路由为 `0.0.0.0/0`，所有 IPv4 流量进入 VPN

#### Scenario: Android 10 及以上附加 HTTP 代理
- **WHEN** 系统为 Android 10+，开启本地代理（SOCKS 端口 `10808`，Xray 内核）且 `pref_append_http_proxy=true`
- **THEN** VPN 的 HTTP 代理为 `127.0.0.1:10808` 且 VPN 不计费；关闭该开关时不设置 HTTP 代理

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configureNetworkSettings / configureVpnInterfaceAddress / configurePlatformFeatures）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getVpnMtu / getVpnDnsServers / parseDnsServers / getCurrentVpnInterfaceAddressConfig / routingRulesetsBypassLan / getHttpPort）；V2rayNG/app/src/main/java/com/v2ray/ang/enums/VpnInterfaceAddressConfig.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（ROUTED_IP_LIST、VPN_MTU、DNS_VPN）。

### Requirement: IPv6 配置
仅当 `pref_ipv6_enabled` 为 `true` 时，VPN MUST 添加 IPv6 支持：客户端地址取自所选接口方案的 IPv6 客户端地址并附加 `/126` 前缀（默认为 `fc00::10:10:14:1/126`）。绕过局域网开启时 IPv6 路由 MUST 为 `2000::/3` 与 `fc00::/18`；绕过局域网关闭时 IPv6 路由 MUST 为 `::/0`。`pref_ipv6_enabled` 为 `false`（默认）时 MUST 不添加 IPv6 地址、IPv6 路由及 tun2socks 的 IPv6 配置。

#### Scenario: 开启 IPv6 且绕过局域网
- **WHEN** `pref_ipv6_enabled=true` 且 `pref_vpn_bypass_lan=1`，接口方案为默认
- **THEN** 网卡包含 `fc00::10:10:14:1/126`，IPv6 路由为 `2000::/3` 与 `fc00::/18`

#### Scenario: 开启 IPv6 且全局路由
- **WHEN** `pref_ipv6_enabled=true` 且 `pref_vpn_bypass_lan=2`
- **THEN** IPv6 路由为 `::/0`

#### Scenario: 默认不启用 IPv6
- **WHEN** `pref_ipv6_enabled=false`
- **THEN** 网卡不包含 IPv6 地址与 IPv6 路由

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configureNetworkSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/enums/VpnInterfaceAddressConfig.kt；V2rayNG/app/src/main/java/com/v2ray/ang/service/TProxyService.kt（buildConfig）。

### Requirement: 分应用代理
VPN MUST 支持分应用路由，规则如下：`pref_per_app_proxy` 为 `false`（默认）时，MUST 将应用自身包名加入不允许列表；开启分应用但 `pref_per_app_proxy_set` 为空或未设置时，同样只将自身包名加入不允许列表；开启且已选择应用时，若 `pref_bypass_apps` 为 `true`（绕过模式），MUST 把所选应用连同自身包名加入不允许列表；若为 `false`（允许模式），MUST 仅把所选应用加入允许列表，并将自身包名从所选集合中移除。所选包名不存在（`NameNotFoundException`）时 MUST 跳过该包并继续处理其余包。

#### Scenario: 分应用代理关闭
- **WHEN** `pref_per_app_proxy=false`
- **THEN** 只有应用自身包名被排除在 VPN 之外，其他应用均走 VPN

#### Scenario: 绕过模式
- **WHEN** 开启分应用、已选应用 A 与 B，且 `pref_bypass_apps=true`
- **THEN** A、B 与应用自身均直连（不走 VPN），其余应用走 VPN

#### Scenario: 允许模式
- **WHEN** 开启分应用、已选应用 A 与应用自身，且 `pref_bypass_apps=false`
- **THEN** 只有 A 被允许走 VPN，自身包名被移除，其余应用直连

#### Scenario: 已选应用被卸载
- **WHEN** 选择列表包含一个未安装的包名
- **THEN** 该包被跳过，其余规则照常生效

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（configurePerAppProxy）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_PER_APP_PROXY / PREF_PER_APP_PROXY_SET / PREF_BYPASS_APPS）；V2rayNG/app/src/main/res/values/strings.xml 键 title_pref_per_app_proxy、summary_pref_per_app_proxy。

### Requirement: 仅代理模式
仅代理模式 MUST 不建立虚拟网卡、不请求 VPN 授权、不依赖 VPN 权限；服务 MUST 进入前台通知并启动 Xray 内核，返回 `START_STICKY`；内核已在运行时再次收到启动命令 MUST 只补齐前台状态而不重复启动内核；内核启动失败时 MUST 停止服务并返回非粘性结果；服务销毁时 MUST 停止内核循环并清理通知。仅代理模式 MUST 提供本地代理入站：本地代理默认启用（`pref_enable_local_proxy` 默认 `true`）；SOCKS 监听端口由 `pref_dynamic_socks_port` 决定——为 `true` 时每次启动使用 `10000..65534` 的随机端口并保存到 `pref_runtime_socks_port`（下次启动先复用该已保存端口，不在 `10000..65535` 范围时重新生成），为 `false` 时使用 `pref_socks_port`（默认 `10808`）；非 Xray 内核额外提供 SOCKS 端口 +1 的 HTTP 入站，Xray 内核不提供独立 HTTP 入站；默认仅监听 `127.0.0.1`，`pref_proxy_sharing_enabled=true` 时监听所有地址。关闭 `pref_enable_local_proxy`（且未被 HEV TUN 或 root 强制）时 MUST 不提供 SOCKS/HTTP 本地入站。

#### Scenario: 以仅代理模式启动
- **WHEN** 当前为仅代理模式且选中配置合法，用户点击启动
- **THEN** 不弹出 VPN 授权、不创建 VPN 图标，前台通知与内核启动，返回 `START_STICKY`

#### Scenario: 仅代理模式重复启动
- **WHEN** 内核已在运行时再次收到启动命令
- **THEN** 服务保持前台且只存在一个内核实例

#### Scenario: 动态本地端口
- **WHEN** 开启动态本地端口，首次启动生成端口 `p` 并保存
- **THEN** 本次 SOCKS 监听 `p`；下次启动若 `p` 仍在 `10000..65535` 则复用 `p`，否则生成新端口

#### Scenario: 仅代理模式内核启动失败
- **WHEN** 启动循环返回失败（如未选择配置）
- **THEN** 服务停止自身、通知被移除并返回非粘性结果

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreProxyOnlyService.kt（onStartCommand / onDestroy / stopService）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（startCoreLoop）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startContextService）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（getSocksPort / refreshRuntimeSocksPort / getHttpPort）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureInbounds）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PORT_SOCKS）。

### Requirement: Xray 内核启动与 tun2socks 协作及失败处理
VPN 建立时 MUST 先完成虚拟网卡建立：`pref_use_hev_tunnel_v2`（默认 `true`）为 `true` 时，先以 `TProxyService` 启动 tun2socks（HEV）再启动 Xray 内核，此时传递给内核的 TUN 描述符为无效值（`0`），HEV 配置 MUST 使用所选接口 IPv4 客户端地址、当前 MTU、本地 SOCKS 端口 `127.0.0.1:<socksPort>`、UDP 启用、TTL 默认读写超时为 `300,60` 秒、日志级别默认 `warn`，并在同时设置了 SOCKS 用户名与密码时写入凭据；`pref_use_hev_tunnel_v2` 为 `false` 时 MUST 不启动 tun2socks，由 Xray 内核直接使用虚拟网卡描述符。内核启动前 MUST 校验：未选择配置时报错 "No server selected"；配置无法解码时报错 "Failed to decode server config"；生成配置失败时报错配置返回的错误信息（为空时为 "Failed to get V2Ray config"）；启动后内核仍未运行时视为失败并报错 "Core failed to start"。任何内核启动失败 MUST 向界面发送启动失败消息（携带错误文本）、移除通知并导致服务停止；运行中的内核意外退出只记录日志，不在源码中提供自动重启或用户提示。

#### Scenario: 默认 HEV TUN 启动顺序
- **WHEN** VPN 模式且 `pref_use_hev_tunnel_v2` 为 `true`，内核与虚拟网卡均可用
- **THEN** 虚拟网卡先建立，tun2socks 随后启动，最后内核以 TUN 描述符 `0` 启动；通知在启动成功后显示当前配置备注名

#### Scenario: 由 Xray 内核接管 TUN
- **WHEN** `pref_use_hev_tunnel_v2=false`
- **THEN** 不启动 tun2socks，内核使用虚拟网卡描述符直接收发流量

#### Scenario: 未选择配置导致内核启动失败
- **WHEN** 启动时没有选中的配置
- **THEN** 界面收到携带 "No server selected" 的启动失败消息，通知被移除，服务停止

#### Scenario: 内核启动后未处于运行状态
- **WHEN** `startLoop` 返回后内核 `isRunning` 仍为 `false`
- **THEN** 界面收到 "Core failed to start" 的启动失败消息，服务停止且不残留 VPN 或通知

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（startService / setupVpnService / runTun2socks / configureVpnService）；V2rayNG/app/src/main/java/com/v2ray/ang/service/TProxyService.kt（startTun2Socks / buildConfig）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（launchCore / startCoreLoop / reloadCore）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isUsingHevTun）。

### Requirement: 停止、重启与通知清理
停止服务 MUST 释放全部运行资源并将其置为停止状态：清除启动锁、停止 tun2socks、停止局域网共享、注销网络回调与广播接收器、取消测速任务、异步停止 Xray 内核与浏览器拨号器、向界面发送停止成功消息、移除前台通知、停止服务自身并关闭虚拟网卡。通知上的「停止」操作 MUST 触发同一停止流程。通知上的「重启服务」操作 MUST 在确认后台守护进程存在后异步执行「先停止、约 500 毫秒后再以当前选中配置启动」：界面依次收到停止成功与启动成功消息，通知先移除再以当前配置重建；若守护进程未运行（无接收者确认），重启请求 MUST 不启动服务。主界面的重启入口在服务运行时走重启，在服务未运行时 MUST 回退到带 VPN 授权确认的启动流程。服务被系统销毁且未经历正常停止流程时（仍标记为运行中），MUST 关闭虚拟网卡、清除启动锁并移除通知。主界面「退出」操作 MUST 停止服务并关闭并移除主任务。

#### Scenario: 正常停止
- **WHEN** 用户在通知点击「停止」或界面触发停止且服务正在运行
- **THEN** 内核、tun2socks 与虚拟网卡全部停止，通知被移除，界面收到停止成功消息

#### Scenario: 通过通知重启
- **WHEN** 服务运行中，用户点击通知的「Restart service」
- **THEN** 服务先停止再以当前选中配置重新启动，通知重新出现且界面收到停止成功与启动成功消息

#### Scenario: 服务未运行时请求重启
- **WHEN** 服务未运行，界面调用普通重启
- **THEN** 没有任何守护进程确认该请求，服务保持停止

#### Scenario: 主界面重启入口遇到停止状态
- **WHEN** 服务未运行，用户在主界面选择「Restart service」
- **THEN** 应用回退到启动流程，VPN 模式下先弹出授权确认

#### Scenario: 服务被销毁时仍标记运行
- **WHEN** 服务未走正常停止流程而被销毁且 `isRunning` 为真
- **THEN** 虚拟网卡被关闭、启动锁被清除、通知被移除

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（stopService / stopAllService / onDestroy）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（stopCoreLoop / ReceiveMessageHandler 处理 MSG_STATE_STOP 与 MSG_STATE_RESTART）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（stopService / restartService / restartServiceOrStart）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/NotificationManager.kt（showNotification / cancelNotification）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（handleMainAction）。

### Requirement: 前台服务通知内容与渠道
服务运行期间 MUST 维持一条前台服务通知（通知 ID 为 `1`）。Android 8 及以上使用渠道 ID `CORE_M_CH_ID_V2`、渠道名 `notification_channel_service`（"v2rayNG service"）、重要性 `IMPORTANCE_LOW`、锁屏可见性 `VISIBILITY_PRIVATE`、通知灯颜色 `DKGRAY`。通知 MUST 为常驻（ongoing）、不显示时间、仅提醒一次、低优先级、小图标 `ic_stat_name`；标题 MUST 为当前配置的备注名，没有当前配置（例如启动尚未完成或重复启动时复用空标题通知）时为应用名。通知 MUST 提供两个操作按钮：「Stop」（图标 `ic_delete_24dp`）与「Restart service」（图标 `ic_restore_24dp`）；点击通知正文 MUST 打开主界面 `MainActivity`（单任务、复用已有任务）。服务停止、启动失败或销毁时 MUST 通过移除前台通知的方式清理该通知并取消速率刷新任务。

#### Scenario: 连接成功后的通知
- **WHEN** 内核以备注名为 "Tokyo" 的配置启动成功
- **THEN** 通知标题为 "Tokyo"，带「Stop」与「Restart service」两个按钮，点击正文进入主界面

#### Scenario: 启动过程中的通知
- **WHEN** 服务刚收到启动命令、尚未获得当前配置
- **THEN** 通知标题为应用名，服务已处于前台状态

#### Scenario: 停止后通知清理
- **WHEN** 服务正常停止
- **THEN** 通知从通知栏移除，常驻状态与速率刷新任务结束

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/NotificationManager.kt（showNotification / ensureForeground / cancelNotification / createNotificationChannel）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（RAY_NG_CHANNEL_ID）；V2rayNG/app/src/main/res/values/strings.xml 键 notification_channel_service、notification_action_stop_v2ray、title_service_restart。

### Requirement: 通知流量速率显示与屏幕状态
`pref_speed_enabled`（默认 `false`）为 `true` 且内核正在运行时，通知 MUST 周期刷新速率文本：约每 3000 毫秒查询一次出站流量统计，若距上次显示不足 3000 毫秒则跳过本轮；文本 MUST 为两行，分别为 `proxy` 标签（统计所有非 `direct`、非 `block` 的出站）与 `direct` 标签（仅 `direct` 出站）的上行/下行速率，标签名超过 6 个字符时截断为 6 个；全零速率只在由非零转为零时刷新一次。当代理与直连流量均小于 3000 字节时小图标保持 `ic_stat_name`；否则代理流量大于直连时切换为 `ic_stat_proxy`，反之切换为 `ic_stat_direct`。使用大文本样式展示同一内容。屏幕熄灭时 MUST 停止速率刷新并把通知文本清空；屏幕点亮时若内核仍在运行且开启速率显示则恢复刷新。开关关闭时 MUST 不启动速率刷新。

#### Scenario: 开启速率显示
- **WHEN** 内核运行中且 `pref_speed_enabled=true`
- **THEN** 通知约每 3 秒更新为 proxy 与 direct 两行速率文本

#### Scenario: 屏幕熄灭与点亮
- **WHEN** 速率显示开启期间屏幕熄灭
- **THEN** 停止刷新并把通知文本清空；屏幕点亮后恢复刷新

#### Scenario: 速率显示关闭
- **WHEN** `pref_speed_enabled=false`
- **THEN** 通知只显示标题与操作按钮，不显示速率文本

依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/NotificationManager.kt（startSpeedNotification / stopSpeedNotification / updateSpeedNotificationOnce / updateNotification / appendSpeedString）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（ReceiveMessageHandler 处理 ACTION_SCREEN_ON / ACTION_SCREEN_OFF）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（PREF_SPEED_ENABLED、TAG_PROXY、TAG_DIRECT、TAG_BLOCKED）；V2rayNG/app/src/main/res/values/strings.xml 键 title_pref_speed_enabled、summary_pref_speed_enabled。

### Requirement: 快捷设置磁贴
应用 MUST 提供一个快捷设置磁贴（服务 `QSTileService`），默认标签为 `app_tile_name`（"Switch"），图标为 `ic_stat_name`。磁贴监听期间 MUST 按内核运行状态显示：运行中为激活态且标签为当前运行配置的备注名，未运行为非激活态且标签为应用名。点击非激活磁贴 MUST 触发切换启动（未选择配置时提示 `app_tile_first_use` 且保持非激活）；点击激活磁贴 MUST 触发停止。磁贴 MUST 根据运行状态广播更新：收到运行中、启动成功时置为激活；收到未运行、启动失败、停止成功时置为非激活。长按磁贴设置 MUST 打开主界面。未授权 VPN 时，磁贴启动走服务内授权检查路径，不弹出授权界面，连接不会建立。

#### Scenario: 点击磁贴启动
- **WHEN** 磁贴为非激活态、已选择配置且已具备 VPN 授权，用户点击磁贴
- **THEN** 服务启动，磁贴收到启动成功消息后变为激活态，标签显示运行配置备注名

#### Scenario: 点击磁贴停止
- **WHEN** 磁贴为激活态，用户点击磁贴
- **THEN** 触发停止服务，磁贴收到停止成功消息后变为非激活态，标签恢复为应用名

#### Scenario: 未选择配置时点击磁贴
- **WHEN** 没有选中配置，用户点击非激活磁贴
- **THEN** 提示 "Add a profile in the app before using this feature."，磁贴保持非激活

#### Scenario: 未授权 VPN 时通过磁贴启动
- **WHEN** 磁贴为非激活态且未授予 VPN 权限，用户点击磁贴
- **THEN** 不弹出授权界面、不建立连接，磁贴保持非激活

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/QSTileService.kt（setState / onStartListening / onClick / ReceiveMessageHandler）；V2rayNG/app/src/main/java/com/v2ray/ang/core/LauncherManager.kt（startServiceFromToggle / stopService）；V2rayNG/app/src/main/AndroidManifest.xml（QSTileService）；V2rayNG/app/src/main/res/values/strings.xml 键 app_tile_name、app_tile_first_use。

### Requirement: 应用快捷方式
应用 MUST 在桌面长按菜单提供 4 个静态快捷方式，均启用、短标签与长标签一致、以 `VIEW` Intent 指向本应用：`shortcuts_switch`（Switch，`app_widget_name`，图标 `ic_qu_switch_24dp`）打开切换页；`shortcuts_scan`（Import from QR code，`menu_item_import_config_qrcode`，图标 `ic_qu_scan_24dp`）打开扫码导入；`shortcuts_start`（Start service，`acc_start`，图标 `ic_qu_start_24dp`）打开启动页；`shortcuts_stop`（Stop service，`acc_stop`，图标 `ic_qu_stop_24dp`）打开停止页。切换/启动/停止页 MUST 为半透明、不出现在最近任务中，启动后立即将任务移至后台并结束自身。其行为契约：切换页在内核运行时停止、未运行时切换启动；启动页仅在内核未运行时切换启动（已运行时不重复启动）；停止页仅在内核运行时停止（未运行时不执行操作）；切换启动在未选择配置时提示 `app_tile_first_use`。扫码页 MUST 调起二维码扫描，识别成功时批量导入内容并给出结果提示（导入数大于 0 提示 `toast_success` "Success"，否则提示 `toast_failure` "Failure"），随后打开主界面并结束；取消扫码只结束自身。

#### Scenario: 通过快捷方式切换
- **WHEN** 内核未运行且已选择配置，用户点击 Switch 快捷方式
- **THEN** 页面立即退至后台并触发启动；若内核已运行则触发停止

#### Scenario: 已运行时点击启动快捷方式
- **WHEN** 内核正在运行，用户点击 Start service 快捷方式
- **THEN** 不重复启动内核，页面直接结束

#### Scenario: 扫码导入成功与失败
- **WHEN** 用户通过 Import from QR code 快捷方式扫描到包含配置的二维码
- **THEN** 应用导入配置并提示 "Success"，随后打开主界面；若未导入任何配置则提示 "Failure"

#### Scenario: 取消扫码
- **WHEN** 用户打开扫码页后未提供扫描结果即退出
- **THEN** 不导入内容、不打开主界面，页面结束

依据：V2rayNG/app/src/main/res/xml/shortcuts.xml；V2rayNG/app/src/main/java/com/v2ray/ang/ui/shortcut/ScSwitchActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/shortcut/ScStartActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/shortcut/ScStopActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/shortcut/ScScannerActivity.kt；V2rayNG/app/src/main/AndroidManifest.xml；V2rayNG/app/src/main/res/values/strings.xml 键 app_widget_name、menu_item_import_config_qrcode、acc_start、acc_stop、toast_success、toast_failure。

### Requirement: 外部 Intent 导入入口
应用 MUST 通过导出的 `UrlSchemeActivity` 接收外部导入：1）`ACTION_SEND` 且 MIME 类型为 `text/plain` 时读取 `EXTRA_TEXT`；2）`ACTION_VIEW` 且链接 scheme 为 `v2rayng`、host 为 `install-config` 或 `install-sub` 时读取查询参数 `url`。`ACTION_VIEW` 的 host 不属于上述两者时 MUST 提示 `toast_failure`（"Failure"）并按导入失败结束；文本为空或缺失时 MUST 按导入失败结束且不弹出成功/失败以外的提示。取得的文本 MUST 先按 UTF-8 做 URL 解码（非法编码视为导入失败）；`ACTION_VIEW` 且链接带非空 fragment 而解码后的文本自身不含 fragment 时 MUST 把 `#<fragment>` 追加到文本末尾后再批量导入。导入后 MUST 提示：成功（导入的配置数或订阅数大于 0）提示 `import_subscription_success`（"Subscription imported successfully"），否则提示 `import_subscription_failure`（"Import subscription failed"）；随后 MUST 打开主界面并结束自身，若导入成功主界面 MUST 刷新配置列表。

#### Scenario: 导入安装配置链接
- **WHEN** 外部以 `v2rayng://install-config?url=<URL 编码的配置链接>` 打开应用
- **THEN** 应用解码并导入该配置，提示 "Subscription imported successfully"，打开主界面并刷新列表

#### Scenario: 导入订阅链接
- **WHEN** 外部以 `v2rayng://install-sub?url=<URL 编码的订阅链接>` 打开应用且导入产生至少一条订阅
- **THEN** 订阅被导入，提示成功并进入主界面刷新

#### Scenario: 从其他应用分享纯文本
- **WHEN** 其他应用通过 `ACTION_SEND`、`text/plain` 分享一段文本
- **THEN** 应用按上述导入流程处理，提示成功或失败后进入主界面

#### Scenario: 未知 host
- **WHEN** 外部以 `v2rayng://unknown?url=...` 打开应用
- **THEN** 提示 "Failure"，不导入任何内容，窗口结束

#### Scenario: 链接缺少 url 参数
- **WHEN** 外部以 `v2rayng://install-config`（无 `url` 参数）打开应用
- **THEN** 不导入内容、不弹出结果提示，窗口结束

依据：V2rayNG/app/src/main/AndroidManifest.xml（UrlSchemeActivity intent-filter）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/UrlSchemeActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/vm/UrlSchemeViewModel.kt（importFromIntent）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（handleRefreshIntent）；V2rayNG/app/src/main/res/values/strings.xml 键 toast_failure、import_subscription_success、import_subscription_failure。

### Requirement: 开机或应用更新后自动连接
应用 MUST 注册 `BootReceiver` 接收 `BOOT_COMPLETED`、`LOCKED_BOOT_COMPLETED`、`MY_PACKAGE_REPLACED`。仅在以下条件全部满足时才自动连接：`pref_is_booted`（"Connect after device boot"）为 `true`（默认 `false`）；已选择配置；对于 `LOCKED_BOOT_COMPLETED`，当前用户已解锁（用户仍锁定时跳过）。满足条件时 MUST 以当前选中配置启动服务（按当前模式分派到 VPN 或仅代理服务；不经过主界面的 VPN 授权确认，若 VPN 授权缺失则连接不会建立），并触发一次订阅同步。其他 action 或条件不满足时 MUST 不启动服务。

#### Scenario: 开机自启开启
- **WHEN** `pref_is_booted=true`、已选择配置，系统发送 `BOOT_COMPLETED`
- **THEN** 应用启动当前模式的服务并触发订阅同步

#### Scenario: 开机自启关闭
- **WHEN** `pref_is_booted=false`，系统发送 `BOOT_COMPLETED`
- **THEN** 不启动服务

#### Scenario: 未选择配置
- **WHEN** 开机自启开启但未选择任何配置
- **THEN** 不启动服务

#### Scenario: 设备尚未解锁
- **WHEN** 系统发送 `LOCKED_BOOT_COMPLETED` 且当前用户仍处于锁定状态
- **THEN** 跳过本次自动启动

#### Scenario: 应用更新后
- **WHEN** 应用被更新并收到 `MY_PACKAGE_REPLACED`，且自启开启并已选择配置
- **THEN** 应用重启当前模式的服务

依据：V2rayNG/app/src/main/java/com/v2ray/ang/receiver/BootReceiver.kt（onReceive）；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（decodeStartOnBoot）；V2rayNG/app/src/main/AndroidManifest.xml（BootReceiver intent-filter）；V2rayNG/app/src/main/res/values/strings.xml 键 title_pref_is_booted。

### Requirement: Tasker 集成
应用 MUST 提供 Tasker/Locale 插件集成：导出的 `TaskerActivity` 接收 `com.twofortyfouram.locale.intent.action.EDIT_SETTING` 用于配置任务，界面包含「Start Service」开关与配置单选列表（保存时返回 `RESULT_OK` 及结果 Intent）；导出的 `TaskerReceiver` 接收 `FIRE_SETTING` 广播。处理 `FIRE_SETTING` 时 MUST 从 extra `com.twofortyfouram.locale.intent.extra.BUNDLE` 读取布尔值 `tasker_extra_bundle_switch`（缺省 `false`）与字符串 `tasker_extra_bundle_guid`：GUID 为空时不做任何操作；开关为 `true` 且 GUID 为 `Default` 时按当前选中配置切换启动；开关为 `true` 且 GUID 非 `Default` 时 MUST 选中该 GUID 对应的配置并启动；开关为 `false` 时 MUST 停止服务。处理中的异常 MUST 被捕获并记录，不向外抛出。

#### Scenario: Tasker 启动指定配置
- **WHEN** Tasker 发送 `FIRE_SETTING`，其中 switch 为 `true`、guid 为某个具体配置的 GUID
- **THEN** 应用把该 GUID 设为当前选中配置并启动服务

#### Scenario: Tasker 使用默认配置启动
- **WHEN** Tasker 发送 `FIRE_SETTING`，其中 switch 为 `true`、guid 为 `Default`
- **THEN** 应用使用当前选中配置切换启动（等同于点击磁贴的启动）

#### Scenario: Tasker 停止服务
- **WHEN** Tasker 发送 `FIRE_SETTING`，其中 switch 为 `false`、guid 非空
- **THEN** 应用停止正在运行的服务

#### Scenario: 缺少 GUID
- **WHEN** Tasker 广播的 bundle 中没有 guid 或 guid 为空字符串
- **THEN** 应用不启动也不停止任何服务

依据：V2rayNG/app/src/main/java/com/v2ray/ang/receiver/TaskerReceiver.kt（onReceive）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/shortcut/TaskerActivity.kt；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（TASKER_* 常量）；V2rayNG/app/src/main/AndroidManifest.xml。

### Requirement: 网络变化与底层网络交接
在 Android 9（API 28）及以上，内核启动后 MUST 监听承载隧道的基础网络：向系统请求具备 `INTERNET` 与 `NOT_RESTRICTED` 能力的网络，网络可用或能力变化时 MUST 将对应网络设置为 VPN 的底层网络，网络丢失时 MUST 将底层网络设置为空。当已有旧基础网络且新的可用网络与旧网络不同时（如蜂窝与 Wi-Fi 之间的先建后断切换），MUST 在 1000 毫秒防抖后执行内核原地重载：先用新网络重建配置（重新解析服务器域名），再停止并重启内核；重载期间服务、通知与虚拟网卡 MUST 保持在线不重建，重载成功 MUST 不重复发送启动成功消息，重载失败 MUST 向界面发送启动失败消息（携带错误文本）。重复的网络变化 MUST 取消未到期的旧握手并重新计时；正在重载、内核未运行或服务不可用时不执行重载；停止服务 MUST 注销监听并取消待执行的握手。Android 9 以下 MUST 不注册网络监听。

#### Scenario: 默认网络切换（Wi-Fi 与蜂窝互切）
- **WHEN** 内核运行中，系统报告新的可用基础网络且与之前不同，持续超过 1000 毫秒
- **THEN** 内核使用按新网络重建的配置重启一次，服务、通知与虚拟网卡保持在线

#### Scenario: 底层网络丢失
- **WHEN** 承载隧道的基础网络丢失
- **THEN** VPN 的底层网络被置空

#### Scenario: 停止服务时存在待执行的交接
- **WHEN** 网络切换后的 1000 毫秒防抖窗口内用户停止服务
- **THEN** 待执行的重载被取消，不再重启内核

#### Scenario: 重载失败
- **WHEN** 原地重载过程中生成配置或启动内核抛出异常
- **THEN** 界面收到启动失败消息，错误信息为异常消息或异常类名

依据：V2rayNG/app/src/main/java/com/v2ray/ang/service/NetworkMonitor.kt（register / unregister / callback / scheduleHandover）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（startNetworkMonitor / reloadCore / stopCoreLoop）；V2rayNG/app/src/main/java/com/v2ray/ang/service/CoreVpnService.kt（setUnderlyingNetworks）。

### Requirement: 权限、清单声明与进程保活
应用 MUST 在清单中声明与本能力域相关的权限：`INTERNET`、`ACCESS_NETWORK_STATE`、`CHANGE_NETWORK_STATE`（用于底层网络请求与交接）、`ACCESS_LOCAL_NETWORK`（Android 16+ 本地网络）、`QUERY_ALL_PACKAGES`（分应用列表解析）、`CAMERA`（扫码）、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`（minSdkVersion 34）、`POST_NOTIFICATIONS`、`RECEIVE_BOOT_COMPLETED`。主界面创建时 MUST 请求通知权限 `POST_NOTIFICATIONS`。`CoreVpnService` MUST 声明为不导出、受 `BIND_VPN_SERVICE` 保护、前台服务类型 `specialUse`（子类型 `vpn`）、运行于 `:daemon` 进程、声明 `android.net.VpnService` intent-filter 与 `SUPPORTS_ALWAYS_ON=true`；`CoreProxyOnlyService` 与 `CoreRootService` MUST 声明为不导出、`specialUse`（子类型 `proxy`）、运行于 `:daemon` 进程；`CoreTestService` 与 `SubscriptionUpdateService` 为 `specialUse`（子类型 `test`）、运行于 `:tasks` 进程；`QSTileService` 导出并受 `BIND_QUICK_SETTINGS_TILE` 保护、运行于 `:daemon` 进程；`BootReceiver`、`WidgetProvider`、`TaskerReceiver` 为导出组件。服务运行于独立于主界面的 `:daemon` 进程且以前台方式运行：从最近任务移除主界面不会调用任何停止逻辑，连接与通知保持；仅主界面「退出」（停止服务并结束任务）、通知「Stop」、磁贴/快捷方式停止或系统销毁服务会结束连接。系统「强行停止」应用后不在本能力域的源码控制范围内。桌面小部件 MUST 按内核运行状态显示停止/播放图标与激活/非激活背景，点击时运行中则停止、未运行则切换启动，并随运行状态广播刷新；未选择配置时点击提示 `app_tile_first_use`。

#### Scenario: 应用进程与前台服务声明
- **WHEN** 安装并检查合并后的清单
- **THEN** 上述服务与接收器均按声明的导出属性、权限、进程与 `specialUse` 子类型存在；`CoreVpnService` 具备 VPN 绑定权限与始终开启支持声明

#### Scenario: 首次进入主界面请求通知权限
- **WHEN** 用户首次打开主界面且尚未授予通知权限
- **THEN** 应用发起通知权限请求，不阻塞主界面显示

#### Scenario: 从最近任务划掉主界面
- **WHEN** 连接运行中，用户把应用卡片从最近任务移除
- **THEN** 服务、前台通知与 VPN 连接保持运行

#### Scenario: 点击桌面小部件切换
- **WHEN** 已选择配置，用户点击显示为未激活的桌面小部件
- **THEN** 触发切换启动；连接运行中点击则触发停止；小部件随状态广播切换图标与背景

依据：V2rayNG/app/src/main/AndroidManifest.xml；V2rayNG/app/src/main/java/com/v2ray/ang/ui/mobile/main/MainActivity.kt（onCreate）；V2rayNG/app/src/main/java/com/v2ray/ang/enums/PermissionType.kt；V2rayNG/app/src/main/java/com/v2ray/ang/receiver/WidgetProvider.kt（onUpdate / onReceive）；V2rayNG/app/src/main/res/xml/app_widget_provider.xml；V2rayNG/app/src/main/res/layout/widget_switch.xml；V2rayNG/app/src/main/res/values/strings.xml 键 app_tile_first_use。

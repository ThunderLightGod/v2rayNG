# native-core Spec Delta

## Purpose
定义 v2rayNG Android 版代理内核（Xray-core）的集成方式、协议与传输支持范围、配置生成与自定义配置契约、Geo 数据资产约定、日志与错误上报，以及原生依赖和打包约束，作为鸿蒙端迁移对照的基线。

## ADDED Requirements

### Requirement: 内核引擎与原生环境初始化
应用 SHALL 以 Xray-core 作为代理内核，仅通过 `libv2ray` 的 Go 绑定接口（`Libv2ray.initCoreEnv`、`Libv2ray.newCoreController`、`CoreController.startLoop`/`stopLoop`/`isRunning`、`Libv2ray.measureOutboundDelay`、`queryAllOutboundTrafficStats`、`reconcileBrowserDialer` 等）加载、启动、停止与查询内核，不得用应用层代码重写代理协议。内核启动前 MUST 完成一次性环境初始化：把应用私有资产目录（`Context.getDir("assets", MODE_PRIVATE)` 的绝对路径）与由 `Settings.Secure.ANDROID_ID` 派生并补零/截断为 32 字节后按 Base64 URL-safe 无填充编码得到的 XUDP 基础密钥传给内核；初始化 MUST 线程安全且只成功执行一次，失败时 MUST 重置状态并允许下一次调用重试，异常向上抛出；资产路径为空时 MUST 跳过路径设置。内核读取资产文件时 MUST 先查资产目录，文件不存在时回退到 APK 内嵌资产。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreNativeManager.kt（initCoreEnv/newCoreController/measureOutboundDelay/reconcileBrowserDialer）；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（userAssetPath/getDeviceIdForXUDPBaseKey）；AndroidLibXrayLite/libv2ray_main.go（InitCoreEnv/StartLoop/StopLoop）；AndroidLibXrayLite/libv2ray_assets.go。

#### Scenario: 首次初始化内核环境
- **WHEN** 服务首次绑定并设置了 `serviceControl`，核心尚未初始化
- **THEN** 应用以应用的私有 `assets` 目录绝对路径和 XUDP 基础密钥调用内核初始化，之后再次启动或重绑定时不再重复执行初始化

#### Scenario: 初始化失败后可重试
- **WHEN** 内核初始化调用抛出异常
- **THEN** 应用记录错误日志、把已初始化标记复位并向上抛出，下一次启动会重新尝试初始化而不是被静默跳过

#### Scenario: 资产文件两级查找
- **WHEN** 内核需要读取资产目录中不存在的文件
- **THEN** 内核回退到 APK 内嵌资产读取，仍不存在时返回文件不存在的错误

### Requirement: 内核版本展示
应用 SHALL 通过内核接口获取版本并在“关于”和“检查更新”页面展示为 `v{应用 versionName} ({内核版本})`。内核版本字符串 MUST 为 `Lib v{库版本号}, Xray-core v{Xray 版本}`，其中库版本号由原生封装源码常量给出（当前为 `Lib v40`）；查询内核版本抛异常时 MUST 返回字符串 `Unknown` 而不是崩溃。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreNativeManager.kt（getLibVersion）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/AboutViewModel.kt（versionText）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/CheckUpdateViewModel.kt；AndroidLibXrayLite/libv2ray_main.go（CheckVersionX，libVersion = 40）；V2rayNG/app/build.gradle.kts（versionName = "2.4.7"）。

#### Scenario: 正常展示版本
- **WHEN** 内核库可用且 `checkVersionX` 返回版本串
- **THEN** 页面展示形如 `v2.4.7 (Lib v40, Xray-core v1.x.x)` 的文本

#### Scenario: 版本查询异常
- **WHEN** 调用内核版本接口抛出异常
- **THEN** 应用记录错误日志，并以 `Unknown` 作为内核版本展示，界面不崩溃

### Requirement: 配置模板、日志级别与本地入站
对非 CUSTOM 配置，应用 MUST 以内置 JSON 模板为基础生成内核配置：普通情况读取 `v2ray_config.json`，仅当处于 VPN 模式且未启用 HEV TUN 时读取 `v2ray_config_with_tun.json`（HEV TUN 开关默认开启）。模板为空 MUST 报错 `Missing asset: <模板文件名>`，解析失败 MUST 报错 `Failed to parse config template`。生成配置的 `log.loglevel` MUST 取自偏好 `pref_core_loglevel`，未设置时默认 `warning`。模板中的占位 `proxy` 出站 MUST 被替换为所选节点生成的出站（tag 固定为 `proxy`）；`direct`（freedom）与 `block`（blackhole）出站以及基础 `routing`、`dns`、`policy` 结构来自模板。首个本地入站（socks）的端口 MUST 取自 SOCKS 端口设置（默认 10808），未开启代理共享（`pref_proxy_sharing_enabled` 非 true）时监听地址 MUST 为 `127.0.0.1`，UDP 默认开启，未同时配置用户名与密码时认证为 `noauth`、否则为 `password` 并写入账号；当本地代理被关闭（`pref_enable_local_proxy` 为 false）且非 HEV TUN/root 强制场景时，MUST 移除 socks 与 http 入站。嗅探默认开启，`routeOnly` 取偏好 `pref_route_only_enabled`（默认 false），启用 FakeDNS 时在嗅探 `destOverride` 中追加 `fakedns`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（initV2rayConfig/needTun/buildUnifiedConfig/configureInbounds/configureFakeDns）；V2rayNG/app/src/main/assets/v2ray_config.json、V2rayNG/app/src/main/assets/v2ray_config_with_tun.json；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isVpnMode/isUsingHevTun/getSocksPort）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt。

#### Scenario: 默认 VPN 模式选用普通模板
- **WHEN** 应用处于默认的 VPN 模式且 HEV TUN 开关保持默认开启
- **THEN** 生成配置基于 `v2ray_config.json`，`log.loglevel` 写入当前偏好值或 `warning`，socks 入站端口为设置值或 10808

#### Scenario: 模板缺失或损坏
- **WHEN** 所需模板资产为空或无法反序列化
- **THEN** 配置生成失败并向上抛出携带对应错误信息的异常，最终以启动失败消息回传 UI

#### Scenario: 关闭本地代理
- **WHEN** 用户关闭 `pref_enable_local_proxy` 且不处于 HEV TUN 或 root 强制本地监听的场景
- **THEN** 生成配置中不包含 socks 与 http 入站，内核仅通过 TUN 入站（若需要）工作

### Requirement: 支持的协议与出站映射
应用 MUST 支持将以下节点配置转换为内核出站：`VMESS`、`VLESS`、`TROJAN`、`SHADOWSOCKS`、`SOCKS`、`HTTP`、`WIREGUARD`、`HYSTERIA2`、`MASQUE`，以及把 `CUSTOM` 原始 JSON 直接作为配置；`POLICYGROUP` 与 `PROXYCHAIN` 仅作为组合出站/负载均衡的编排类型，不单独生成具体协议出站。`TUIC`、`HYSTERIA`（v1）、`AnyTLS` MUST 视为不受支持：`TUIC` 枚举项被注释、`HYSTERIA` 仅在枚举中保留且没有转换分支、代码库中没有 AnyTLS 实现；转换器对未知类型返回 null，生成配置时该出站被跳过并记录警告日志 `Could not convert NORMAL resolved outbound '<tag>' profile to outbound, skipping`。各协议出站 MUST 至少包含：VMESS 的 `address/port/id(=password)/security(=method)/level=8`；VLESS 的 `address/port/id(=password)/encryption(=method)/flow`（`xdrive` 传输下 `flow` 必须置空）；TROJAN 的 `address/port/password/flow/level=8`；SHADOWSOCKS 的 `address/port/method=method/password`；SOCKS 与 HTTP 的 `address/port` 及在用户名非空时的 `user/pass`；WIREGUARD 的 `secretKey/address/peers[0].publicKey/preSharedKey/endpoint/mtu/remoteDNS/reserved`；HYSTERIA2 与 MASQUE 的 `address/port/remoteDNS` 及版本、ALPN 等字段。HYSTERIA2 节点 MUST 被强制为 `network="hysteria"`、`alpn="h3"`、出站 `protocol="hysteria"` 且 `settings.version=2`，`auth=password`；MASQUE 节点 MUST 被强制为 `network="masque"`、`security="tls"`、`insecure=false`、`alpn` 缺省为 `h3`，出站 `protocol="masque"`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/enums/EConfigType.kt；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（convert/createInitOutbound/toOutboundVmess/toOutboundVless/toOutboundTrojan/toOutboundShadowsocks/toOutboundSocks/toOutboundHttp/toOutboundWireguard/toOutboundHysteria2/toOutboundMasque/populateTransportSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（handleNormalResolvedOutbound）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/V2rayConfig.kt。

#### Scenario: 受支持协议生成出站
- **WHEN** 用户选择一个 VMESS、VLESS、TROJAN、SHADOWSOCKS、SOCKS、HTTP、WIREGUARD、HYSTERIA2 或 MASQUE 节点并启动
- **THEN** 生成配置的 `outbounds` 中存在 tag 为 `proxy` 的对应协议出站，协议名与字段按上述映射填充

#### Scenario: 选择不受支持的协议类型
- **WHEN** 配置数据中出现无法转换的协议类型（例如 TUIC、Hysteria v1 或 AnyTLS）
- **THEN** 转换器返回 null，该出站不会写入生成配置，日志记录跳过警告；应用不得把这类节点当作可用协议对外宣称

#### Scenario: Hysteria2 与 MASQUE 的协议强制字段
- **WHEN** 生成 Hysteria2 或 MASQUE 出站
- **THEN** Hysteria2 出站使用 `hysteria` 传输并带 `version=2`、`auth`、`alpn=h3`；MASQUE 出站使用 `masque` 网络与强制 TLS（默认 `alpn=h3`），忽略用户传入的不安全证书选项

### Requirement: 传输方式支持范围
生成配置的 `streamSettings.network` MUST 取自节点 `network` 字段，为空时按 `tcp` 处理；应用 MUST 为 `tcp`、`kcp`、`ws`、`httpupgrade`、`xhttp`、`h2`、`http`、`grpc`、`hysteria`、`masque`、`xdrive` 生成对应的传输专属配置，其中 `http` MUST 归一化为 `h2`。`quic` 传输 MUST 不受支持：`NetworkType` 中没有 QUIC 项、传输配置中 QUIC 分支被注释，不会生成 `quicSettings`；除上述取值外的 `network` 字符串会被原样写入而不生成传输专属字段。各传输的字段约定：`tcp` 在 `headerType=http` 时生成 HTTP 伪装请求（`tcpSettings.header.type=http`，请求 Host 取 `host` 逗号分隔列表、path 取 `path` 逗号分隔列表且缺省 `/`），否则 `header.type=none`；`ws` 与 `httpupgrade` 的 `host` 取节点 `host`（缺省空串）、`path` 缺省 `/`；`xhttp` 的 `host` 取 `host`、`path` 缺省 `/`、`mode=xhttpMode`、`extra` 为 `xhttpExtra` 的 JSON 解析结果；`h2/http` 的 `host` 为逗号分隔数组、`path` 缺省 `/`；`grpc` 的 `multiMode = (mode == "multi")`、`serviceName`、`authority`，并固定 `idle_timeout=60`、`health_check_timeout=20`；`xdrive` 的 `xdriveSettings` 由 `xdriveExtra` JSON 合并 `xdriveService`（缺省或旧值 `Google Drive` 归一为 `google-drive`）、`path→remoteFolder`、`xdriveSecrets`（逗号分隔）得到，`xdriveExtra` 不是合法对象时不生成该字段并记录错误日志。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/enums/NetworkType.kt；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（populateTransportSettings/createTcpHttpRequest/buildXdriveSettings）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（XDRIVE_SERVICE_GOOGLE_DRIVE）。

#### Scenario: WebSocket 传输参数
- **WHEN** 节点 `network=ws`，`host=example.com`，`path` 为空
- **THEN** 生成配置包含 `wsSettings`，`host` 为 `example.com`、`path` 为 `/`，且 `streamSettings.network` 为 `ws`

#### Scenario: HTTP/2 归一化
- **WHEN** 节点 `network=http` 或 `network=h2`
- **THEN** 生成配置的 `streamSettings.network` 为 `h2`，`httpSettings.host` 为按逗号拆分后的主机数组

#### Scenario: 不支持的 QUIC 传输
- **WHEN** 节点数据要求 `quic` 传输
- **THEN** 应用不会生成任何 QUIC 传输配置，该节点不能按 QUIC 正常连通

### Requirement: mKCP 的 header 与 seed 处理
对 `kcp` 传输，当前版本 MUST NOT 写入旧式 `kcpSettings.header`/`kcpSettings.seed` 字段，而 MUST 通过 `finalmask.udp` 的 `mkcp-legacy` 掩码表达：`kcpSettings` 仅在节点提供 `kcpMtu`/`kcpTti` 时写入 `mtu`/`tti`；随后固定追加一个 `type="mkcp-legacy"` 的 UDP 掩码，`seed` 非空时把 `seed` 写入其 `settings.value`；当 `headerType` 非空且不等于 `none` 时再追加一个 `type="mkcp-legacy"` 的 UDP 掩码，`header` 取 `wechat-video` 映射为 `wechat`、其余值原样写入，且仅当 `headerType=dns` 且 `host` 非空时把 `host` 写入 `settings.value`。解析 VMess 分享链接时，`net=kcp` 的 `path` 字段 MUST 被当作 `seed` 处理；V2rayN 分享项的 `KcpHeaderType/KcpSeed/KcpMtu` MUST 分别映射到 `headerType/seed/kcpMtu`。若节点提供了 `finalMask` JSON 且可解析，MUST 以该 JSON 整体覆盖上述自动生成的 `finalmask`；解析失败时保留已生成值并记录警告。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（populateTransportSettings 的 KCP 分支及 finalMask 覆盖逻辑）；V2rayNG/app/src/main/java/com/v2ray/ang/fmt/VmessFmt.kt（parse）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/V2rayNShareItem.kt（V2rayNTransportExtraShareItem/toProfileItem）。

#### Scenario: 仅设置 seed 的 mKCP 节点
- **WHEN** 节点 `network=kcp`、`seed="abc"`、`headerType` 为空
- **THEN** 生成配置的 `finalmask.udp` 只含一个 `type=mkcp-legacy` 且 `settings.value="abc"` 的掩码，不包含 `kcpSettings.header` 或 `kcpSettings.seed`

#### Scenario: mKCP 伪装头与自定义 finalMask
- **WHEN** 节点 `network=kcp`、`headerType=wechat-video`，或节点额外提供了可解析的 `finalMask` JSON
- **THEN** 前者生成的第二个 `mkcp-legacy` 掩码 `header=wechat`；后者以用户 JSON 覆盖自动生成的 `finalmask`，解析失败时保留自动生成结果并记录警告

### Requirement: 安全层 TLS、REALITY 与 SNI 优先级
`streamSettings.security` MUST 取自节点 `security` 并在为空时不写入安全层；值为 `tls` 时必须写入 `tlsSettings` 并清空 `realitySettings`，值为 `reality` 时必须写入 `realitySettings` 并清空 `tlsSettings`，两者共用同一组字段：`allowInsecure`、`serverName`、`fingerprint`、`alpn`（逗号分隔数组）、`echConfigList`、`verifyPeerCertByName`、`pinnedPeerCertSha256`、`publicKey`、`shortId`、`spiderX`、`mldsa65Verify`；其他非空 `security` 值只写入安全层名称而不生成上述配置。`allowInsecure` MUST 仅在节点 `insecure=true` 且未设置 `pinnedCA256` 时为 true，设置证书固定时 MUST 强制为 false。`serverName` 的取值优先级 MUST 为：节点显式 `sni` → 传输层推导的 SNI（如 `ws/httpupgrade/xhttp` 的 `host`、`h2` 的首个 `host`、`grpc` 的 `authority`、`tcp` 的 `header.request.headers.Host[0]` 或 `host`）且须为合法域名 → 节点 `server` 且须为合法域名 → 传输层推导值（即使不是域名）。启用分片（`pref_fragment_enabled`）时，分片 MUST 只作用于 `tls`/`reality` 安全层且节点未提供 `finalMask` 的出站，非 TLS/REALITY 出站不生成分片配置。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（populateTlsSettings/updateOutboundFragment/populateTransportSettings 的 SNI 返回值）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（TLS/REALITY）。

#### Scenario: REALITY 节点字段落位
- **WHEN** 节点 `security=reality`，提供 `publicKey`、`shortId`、`spiderX`、`sni` 与 `fingerprint`
- **THEN** 生成配置写入 `realitySettings` 且不写 `tlsSettings`，上述字段出现在 `realitySettings` 中，`serverName` 等于节点 `sni`

#### Scenario: SNI 缺省回退
- **WHEN** 节点未填写 `sni`，`ws` 的 `host` 是合法域名
- **THEN** `serverName` 取该 `host`；若 `host` 非合法域名而 `server` 是合法域名，则取 `server`

#### Scenario: 同时开启不安全证书与证书固定
- **WHEN** 节点 `insecure=true` 且设置了 `pinnedCA256`
- **THEN** 生成的 `allowInsecure` 为 false，仅以 `pinnedPeerCertSha256` 进行校验

### Requirement: 多路复用（Mux）约束
Mux 默认 MUST 关闭（`pref_mux_enabled` 默认 false）；关闭时出站 `mux.enabled=false`、`mux.concurrency=-1`。仅当全局开关开启时，VMESS/VLESS 等允许的协议 MUST 写入 `enabled=true`、`concurrency`（偏好 `pref_mux_concurrency`，默认 8）、`xudpConcurrency`（偏好 `pref_mux_xudp_concurrency`，默认 8）、`xudpProxyUDP443`（偏好 `pref_mux_xudp_quic`，默认 `reject`）。以下情况 MUST 强制禁用 Mux：协议为 SHADOWSOCKS、SOCKS、HTTP、TROJAN、WIREGUARD、HYSTERIA2、MASQUE；传输为 `xhttp`。VLESS 节点带有非空 `flow` 时，启用 Mux 后 `concurrency` MUST 被强制为 `-1`。`xdrive` 传输是例外：出站 MUST 始终携带启用的 Mux 配置，`concurrency` 取正数偏好值或 8，`xudpConcurrency` 取非负偏好值或 8，`xudpProxyUDP443` 为空或 `skip` 时归一为 `reject`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreOutboundBuilder.kt（updateOutboundWithGlobalSettings/buildXdriveMux）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（DEFAULT_MUX_XUDP_CONCURRENCY）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（postProcessForSpeedtest 保留 xdrive 的 mux）。

#### Scenario: 全局开启 Mux 后连接 VLESS flow 节点
- **WHEN** `pref_mux_enabled=true`，节点为 VLESS 且 `flow` 非空
- **THEN** 出站 `mux.enabled=true`、`mux.concurrency=-1`，`xudpConcurrency` 与 `xudpProxyUDP443` 按偏好写入

#### Scenario: 禁用 Mux 的协议或传输
- **WHEN** 全局开启 Mux，但节点是 Trojan、Shadowsocks、WireGuard、Hysteria2、MASQUE 或传输为 xhttp
- **THEN** 出站不启用 Mux（`enabled=false` 或不出现在测速配置中）

#### Scenario: xdrive 自动携带 Mux
- **WHEN** 节点传输为 `xdrive`
- **THEN** 出站始终包含 `mux.enabled=true`，且无效的负并发或 `skip` 值被归一为内核可接受的默认值

### Requirement: 自定义配置（CUSTOM）与高级 JSON
对 `CUSTOM` 节点，应用 MUST 直接使用持久化的原始 JSON 作为内核配置，不套用内置模板；原始内容为空 MUST 返回失败结果并携带错误 `Failed to build config context, config is empty`；原始内容不是合法 JSON 对象时 MUST 原样返回成功结果，由内核在加载时报错。启用流量统计（`pref_speed_enabled=true`）时，若原始 JSON 缺少 `stats` 必须补一个空对象，缺少 `policy` 时必须补 `policy.system.statsOutboundUplink=true` 与 `statsOutboundDownlink=true`；关闭统计时 MUST 删除 `stats` 并删除 `policy.system`（`policy` 变空则一并删除），但不得改动用户自定义的其他 `policy` 级别。需要在 VPN 模式下注入 TUN 入站时，若原始 `inbounds` 中不存在 `protocol="tun"` 的入站，MUST 从模板追加一个 `tun` 入站并把 `mtu` 设为 VPN MTU 设置值；若可进行进程路由，`routing.rules[].process` 中的包名数组 MUST 被替换为对应的 UID 数组（转换结果为空时保持原值）。生成的 JSON MUST 以格式化文本写入 `ConfigResult.content`，成功时 `status=true`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（getV2rayConfig/buildV2rayCustomConfig）；V2rayNG/app/src/main/java/com/v2ray/ang/dto/ConfigResult.kt；V2rayNG/app/src/main/java/com/v2ray/ang/util/PackageUidResolver.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（canUseProcessRouting/getVpnMtu）。

#### Scenario: 关闭流量统计时清理自定义配置
- **WHEN** CUSTOM 节点的原始 JSON 含有 `stats` 与 `policy.system`，且 `pref_speed_enabled` 不为 true
- **THEN** 输出配置不包含 `stats` 与 `policy.system`，用户自定义的 `policy.levels` 等其余字段保持不变

#### Scenario: 自定义配置注入 TUN 入站
- **WHEN** CUSTOM 节点原始 JSON 没有 `tun` 入站，且当前处于 VPN 模式并需要内核自带 TUN（未启用 HEV TUN）
- **THEN** 输出配置的 `inbounds` 末尾追加来自模板的 `tun` 入站，`settings.mtu` 等于 VPN MTU 偏好值或默认 1500

#### Scenario: 空自定义配置
- **WHEN** CUSTOM 节点没有持久化的原始配置内容
- **THEN** 配置生成返回 `status=false`、`errorMessage="Failed to build config context, config is empty"`，启动流程随之中止并上报失败

### Requirement: Geo 数据资产来源与路径约定
内核使用的 `geosite.dat`、`geoip.dat` 与 `geoip-only-cn-private.dat` MUST 位于应用私有 `assets` 目录（`getDir("assets", MODE_PRIVATE)`），该路径同时作为内核的 `xray.location.asset` 与 `xray.location.cert`。应用启动初始化资产时 MUST 遍历 APK 内嵌资产，凡是属于上述三个文件名且私有目录尚不存在的，复制到私有目录；已存在的文件 MUST NOT 被覆盖。内嵌的 `geoip.dat` 与 `geosite.dat` 由原生库子模块的资产提供，来源为 `Loyalsoldier/v2ray-rules-dat` 最新发布；`geoip-only-cn-private.dat` 的固定下载地址为 `https://raw.githubusercontent.com/Loyalsoldier/geoip/release/geoip-only-cn-private.dat`。Geo 文件来源偏好 `pref_geo_files_sources` MUST 提供三个候选：`Loyalsoldier/v2ray-rules-dat`（默认）、`runetfreedom/russia-v2ray-rules-dat`、`FDeghy/Iran-v2ray-rules`，内置行的下载地址为 `https://github.com/<来源>/releases/latest/download/<文件名>`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（initAssets）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/UserAssetViewModel.kt（builtInGeoFiles/loadGeoFilesSource/buildAssetList）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（GEOSITE_DAT/GEOIP_DAT/GEOIP_ONLY_CN_PRIVATE_DAT/GEOIP_ONLY_CN_PRIVATE_URL/GEO_FILES_SOURCES/GITHUB_DOWNLOAD_URL）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreNativeManager.kt（initCoreEnv）；AndroidLibXrayLite/gen_assets.sh、AndroidLibXrayLite/assets/geoip.dat、AndroidLibXrayLite/assets/geosite.dat；AndroidLibXrayLite/libv2ray_main.go（coreAsset/coreCert）。

#### Scenario: 首次启动复制内嵌 Geo 文件
- **WHEN** 应用首次启动，APK 资产中包含 `geoip.dat`/`geosite.dat`，私有 `assets` 目录为空
- **THEN** 这些文件被复制到私有 `assets` 目录，内核从该目录读取 Geo 数据

#### Scenario: 已存在的 Geo 文件不被覆盖
- **WHEN** 私有 `assets` 目录中已存在用户下载或导入的同名 Geo 文件，应用再次初始化资产
- **THEN** 同名内嵌资产不会覆盖私有目录中的现有文件

#### Scenario: 切换 Geo 来源
- **WHEN** 用户在资产页选择另一个 Geo 来源
- **THEN** 来源被持久化到 `pref_geo_files_sources`，内置行的下载地址切换为该来源的 releases 最新下载地址，`geoip-only-cn-private.dat` 的地址始终固定为 `Loyalsoldier/geoip` 的原始文件

### Requirement: 资产更新、导入与移除
资产页 MUST 支持从网络更新全部内置 Geo 文件与用户自定义资产：逐个文件下载到私有 `assets` 目录，先尝试本地 HTTP 代理端口，失败后回退直连；只要至少一个文件成功 MUST 以成功数量提示，全部失败 MUST 提示失败。用户 MUST 可以导入本地资产文件：文件名不得为空、`.`、`..` 或包含 `/`、`\`、NUL，且不得与已有资产重名；不符合时 MUST 提示复制失败或重名。用户自定义资产 MUST 记录名称与类型（本地为 `file`），移除资产 MUST 删除对应文件与记录并重新初始化内嵌资产；任何下载或写入异常 MUST 记录日志并以失败提示收尾，不得留下半成品记录。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/vm/UserAssetViewModel.kt（downloadGeoFilesAndRefresh/downloadGeoFiles/tryDownload/importLocalAsset/removeAsset/isLocalAssetFileName）；V2rayNG/app/src/main/java/com/v2ray/ang/util/HttpUtil.kt；V2rayNG/app/src/main/java/com/v2ray/ang/handler/MmkvManager.kt（encodeAsset/removeAssetUrl/decodeAssetUrls）。

#### Scenario: 更新资产部分成功
- **WHEN** 用户触发 Geo 文件更新，三个文件中两个下载成功、一个失败
- **THEN** 成功提示中的数量为 2，失败文件不影响已成功文件落盘，页面刷新后展示最新文件元数据

#### Scenario: 导入非法文件名
- **WHEN** 用户选择一个文件名为 `../geoip.dat` 或空名称的本地文件作为资产导入
- **THEN** 导入被拒绝并提示复制失败，不创建任何资产记录或文件

#### Scenario: 移除资产
- **WHEN** 用户移除某个已导入资产
- **THEN** 私有目录中的对应文件与资产记录被删除，内置 Geo 资产重新初始化

### Requirement: 核心启动、停止与热重载的错误契约
服务启动 MUST 按以下顺序执行：若 `coreController.isRunning` 已为 true 则直接返回 false 并记录“已运行”；否则取所选节点 GUID（缺失时报错 `No server selected`）、解码节点配置（失败时报错 `Failed to decode server config`）、生成配置（失败时以配置错误信息报错）、把配置内容与 TUN 文件描述符传给 `startLoop`。TUN fd MUST 为 VPN 接口的 fd，在非 VPN 模式未提供时为 0；使用 HEV TUN 时 MUST 强制为 0。`startLoop` 返回后 MUST 再次用 `isRunning` 校验，未运行 MUST 报错 `Core failed to start`。任何启动异常 MUST 使 `startCoreLoop` 返回 false、向 UI 发送 `MSG_STATE_START_FAILURE` 且消息内容为异常消息（空白时用异常类简单名）、并取消通知；启动成功 MUST 发送 `MSG_STATE_START_SUCCESS`。内核配置加载失败 MUST 返回带前缀 `config error: ` 的错误，实例创建失败为 `core init failed: `，启动失败为 `startup failed: `。停止 MUST 在后台调用 `stopLoop`（异常仅记录日志），关闭浏览器拨号器（传空地址），发送 `MSG_STATE_STOP_SUCCESS` 并取消通知；未运行状态下调用停止时仍 MUST 返回成功并完成上述清理（服务为空时返回 false）。上游网络切换时内核 MUST 在服务与 VPN 接口保持存活的前提下原地重载：先 `stopLoop` 再以原 TUN fd 重新启动，重载不发送 `MSG_STATE_START_SUCCESS`，失败 MUST 发送 `MSG_STATE_START_FAILURE` 并返回 false；并发重载 MUST 只允许一个。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreServiceManager.kt（startCoreLoop/doStartCoreLoop/launchCore/stopCoreLoop/reloadCore/startNetworkMonitor）；AndroidLibXrayLite/libv2ray_main.go（StartLoop/StopLoop/startCore 的错误包装）；V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt（MSG_STATE_START_SUCCESS/MSG_STATE_START_FAILURE/MSG_STATE_STOP_SUCCESS）。

#### Scenario: 启动成功
- **WHEN** 已选中合法节点，内核配置生成成功且 `startLoop` 后 `isRunning` 为 true
- **THEN** `startCoreLoop` 返回 true，UI 收到 `MSG_STATE_START_SUCCESS`，启动速度通知并记录成功日志

#### Scenario: 未选择节点导致启动失败
- **WHEN** 当前没有选中的节点 GUID
- **THEN** 启动流程抛出 `No server selected`，UI 收到内容为 `No server selected` 的 `MSG_STATE_START_FAILURE`，`startCoreLoop` 返回 false，通知被取消

#### Scenario: 网络切换热重载
- **WHEN** 内核运行中且系统上报上游网络切换
- **THEN** 内核用重建后的配置在原 TUN fd 上停止并重启，成功时不向 UI 发送新的启动成功消息，失败时上报 `MSG_STATE_START_FAILURE`

### Requirement: 内核日志级别与日志查看、导出
内核配置的 `log.loglevel` MUST 由偏好 `pref_core_loglevel` 决定，未设置时为 `warning`，可选值为 `debug`、`info`、`warning`、`error`、`none`。内核日志 MUST 输出到标准输出且不带日期时间前缀（交由 Android logcat 加时间戳）。应用内日志查看器 MUST 只读取标签为 `GoLog`、`<applicationId>`、`AndroidRuntime`、`System.err` 的 logcat 日志（命令形如 `logcat -d -v time -s <tags>`），展示顺序为时间倒序；用户 MUST 可以搜索过滤、复制全部过滤后日志、清空 logcat 日志并把过滤结果导出为文本文件分享（文件名形如 `v2rayNG_logcat_yyyy-MM-dd_HH-mm-ss.txt`）。logcat 进程退出码非 0 或启动失败 MUST 提示失败并记录错误日志。应用自身 `LogUtil` 的日志输出级别同样由 `pref_core_loglevel` 控制，映射 `verbose/debug/info/warn|warning/error/none|off`，未知值按 `warning` 处理，默认 `warning`。
依据：V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（buildUnifiedConfig/postProcessForSpeedtest）；V2rayNG/app/src/main/java/com/v2ray/ang/vm/LogcatViewModel.kt（loadLogcat/clearLogcat/shareLogcat/runLogcat）；V2rayNG/app/src/main/java/com/v2ray/ang/util/LogUtil.kt（parsePriority/isEnabled）；AndroidLibXrayLite/libv2ray_main.go（consoleLogWriter/createStdoutLogWriter/NewCoreController）；V2rayNG/app/src/main/res/values/arrays.xml（core_loglevel）。

#### Scenario: 切换内核日志级别
- **WHEN** 用户把 `pref_core_loglevel` 设为 `debug` 并重启内核
- **THEN** 生成配置写入 `"loglevel":"debug"`，内核按 debug 级别向 logcat 的 GoLog 标签输出日志

#### Scenario: 查看与导出日志
- **WHEN** 用户打开日志页
- **THEN** 页面加载四个标签的 logcat 缓冲并按时间显示，用户过滤后分享得到的文本文件只包含过滤后的日志行

#### Scenario: 内核输出不带时间戳
- **WHEN** 内核向控制台写出一行日志
- **THEN** Go 侧日志器不添加时间前缀，该行由 Android 系统日志补充时间戳后出现在 GoLog 标签下

### Requirement: 原生依赖、ABI 与 SDK 打包约束
应用 MUST 以 `V2rayNG/app/libs` 作为 `jniLibs` 目录并加载其中的 `*.aar`/`*.jar`；`libv2ray.aar` MUST 由与 `AndroidLibXrayLite` 子模块提交精确对应的带标签发布构建下载得到，HEV TUN 原生库 MUST 由 `compile-hevtun.sh` 基于 `hev-socks5-tunnel` 子模块编译生成；这些原生产物是生成输入，不得手改。ABI MUST 支持 `arm64-v8a`、`armeabi-v7a`、`x86_64`、`x86` 四个（可通过 Gradle 属性 `ABI_FILTERS` 以分号分隔覆盖，覆盖时不再生成 universal APK）；默认开启 ABI 拆分并生成 universal APK。构建参数 MUST 为：`compileSdk` 37（minorApiLevel 1）、`targetSdk` 37、`minSdk` 24、`versionCode` 767、`versionName` 2.4.7、`ndkVersion` 默认 30.0.16248370（可由 Gradle 属性 `NDK_VERSION` 覆盖）、Java/Kotlin 目标 17、`jniLibs.useLegacyPackaging=true`。CI MUST 使用 NDK `30.0.16248370`、Android SDK `platforms;android-37.1`、`build-tools;37.0.0` 与 `platform-tools`，先构建并复制 HEV 库再下载 `libv2ray.aar`，任一子模块不在带标签的提交上时 MUST 直接失败。HEV TUN 默认开启（`pref_use_hev_tunnel_v2` 默认 true），关闭后才由内核自身承载 TUN 入站。
依据：V2rayNG/app/build.gradle.kts（android/defaultConfig/splits/sourceSets.jniLibs/packaging/dependencies）；.github/workflows/build.yml（NDK_VERSION、Setup Android SDK、Build libhevtun、Fetch AndroidLibXrayLite tag、Download libv2ray）；compile-hevtun.sh；AndroidLibXrayLite/README.md；V2rayNG/app/src/main/java/com/v2ray/ang/handler/SettingsManager.kt（isUsingHevTun）；.gitmodules。

#### Scenario: 按 ABI 产出安装包
- **WHEN** 在未设置 `ABI_FILTERS` 的情况下执行 release 构建
- **THEN** 生成 arm64-v8a、armeabi-v7a、x86、x86_64 四个按 ABI 拆分的 APK 以及一个 universal APK，每个包只包含对应 ABI 的原生库

#### Scenario: 子模块标签不匹配
- **WHEN** CI 中 `AndroidLibXrayLite` 子模块所在提交不是带标签的发布提交
- **THEN** 构建在获取版本标签步骤报错退出，不会下载或打包不匹配的 `libv2ray.aar`

#### Scenario: SDK 版本约束
- **WHEN** 在低于 API 24 的 Android 设备上安装或构建产物
- **THEN** 应用不可安装/运行（minSdk 24），面向 API 37 的行为按 targetSdk 37 生效

### Requirement: 分发变体与 TV 入口
应用 MUST 提供两个分发 flavor：`playstore`（applicationId 为 `com.v2ray.ang`）与 `fdroid`（applicationId 追加 `.fdroid`，即 `com.v2ray.ang.fdroid`），二者共享同一套代码与原生依赖，仅以 `BuildConfig.DISTRIBUTION`（`Play Store` / `F-Droid`）、版本号与包名区分。输出 APK 文件名 MUST 为 `v2rayNG_{versionName}{-fdroid}_{abi}.apk`；Play 变体 versionCode MUST 为 `4_000_000 + baseVersionCode`，F-Droid 变体 MUST 为 `5_000_000 + 100 * baseVersionCode + abiVersionCode`，ABI 对应的附加码为 `armeabi-v7a=2`、`arm64-v8a=1`、`x86=4`、`x86_64=3`、`universal=0`。应用 MUST 在不拆分单独 TV 变体的前提下提供 Android TV 入口：`TvMainActivity` 注册 `LEANBACK_LAUNCHER` 类别，清单声明 `android.software.leanback` 与 `android.hardware.touchscreen` 非必需；TV 端 MUST 具备与移动端一致的设置、资产与日志页面入口，包括内核日志级别、Geo 来源选择与日志查看导出，使这些能力在电视设备上可操作。两个应用 ID 都以 `com.v2ray.ang` 开头，因此均按 Xray 模式生成配置、不追加额外的 HTTP 入站。
依据：V2rayNG/app/build.gradle.kts（productFlavors/abiVersionCodes/outputFileName/versionCode 计算/DISTRIBUTION BuildConfig 字段）；V2rayNG/app/src/main/AndroidManifest.xml（uses-feature、TvMainActivity LEANBACK_LAUNCHER）；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/settings/TvSettingsForm.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/assets/TvUserAssetScreen.kt；V2rayNG/app/src/main/java/com/v2ray/ang/ui/tv/logcat/TvLogcatScreen.kt；V2rayNG/app/src/main/java/com/v2ray/ang/util/Utils.kt（isXray）；V2rayNG/app/src/main/java/com/v2ray/ang/core/CoreConfigManager.kt（configureInbounds 的 isXray 分支）。

#### Scenario: Play Store 变体产物
- **WHEN** 构建 `playstore` release 变体
- **THEN** 产出的包名为 `com.v2ray.ang`，文件名形如 `v2rayNG_2.4.7_arm64-v8a.apk`，`BuildConfig.DISTRIBUTION` 为 `Play Store`

#### Scenario: F-Droid 变体产物
- **WHEN** 构建 `fdroid` release 变体
- **THEN** 包名为 `com.v2ray.ang.fdroid`，文件名带 `-fdroid` 后缀，versionCode 采用 F-Droid 分段公式并叠加 ABI 附加码，`BuildConfig.DISTRIBUTION` 为 `F-Droid`

#### Scenario: TV 设备访问内核配置能力
- **WHEN** 用户在 Android TV 启动器中打开应用
- **THEN** 应用通过 `TvMainActivity` 启动，可在 TV 界面修改内核日志级别、切换 Geo 数据来源并查看、导出内核日志

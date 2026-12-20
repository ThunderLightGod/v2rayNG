# profile-import Spec Delta

## Purpose

定义 v2rayNG 配置导入与导出的可观察行为契约：从文本、剪贴板、文件、二维码、订阅链接与外部 Intent 解析各协议分享链接并存入分组，以及将单个配置、整组配置或订阅地址导出为分享链接、二维码或完整配置文本。

## ADDED Requirements

### Requirement: 可导入协议范围与纯链接入口

系统 SHALL 在批量导入时按固定顺序识别以下前缀的分享链接并解析为配置：`vmess://`、`ss://`、`socks://`、`socks4://`、`socks5://`、`trojan://`、`vless://`、`wireguard://`、`hysteria2://`、`masque://`、`hy2://`；以 `v2rayn://` 开头的行 MUST 交给 v2rayN 分享格式解析。`socks://`、`socks4://`、`socks5://` 三种前缀 MUST 都按 SOCKS 解析；`hy2://` MUST 按 Hysteria2 解析。对 `http://`、`tuic://`、`hysteria://` 或其他未列出的前缀，批量导入 MUST 静默忽略该行（不报错、不计数）。解析任一链接抛出的异常 MUST 被捕获并视为该行解析失败。输入整体为空或仅含空白时 MUST 不产生任何配置或订阅，且按失败反馈。

#### Scenario: 受支持前缀被识别
- **WHEN** 用户导入一行 `vless://`、`trojan://`、`ss://`、`hy2://` 或 `socks5://` 链接
- **THEN** 系统分别按 VLESS、Trojan、Shadowsocks、Hysteria2、SOCKS 规则解析并尝试保存为配置

#### Scenario: 不支持的前缀被忽略
- **WHEN** 输入中只包含 `http://example.com` 或 `tuic://`、`hysteria://`、`v2rayn://` 之外未知 scheme 的行
- **THEN** 这些行不产生配置、不报错，最终若无任何有效配置则提示失败

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/AppConfig.kt`（协议 scheme 常量）、`enums/EConfigType.kt`、`handler/AngConfigManager.kt`（configFmtParsers、parseConfig、parseBatchConfig）。

### Requirement: VMess 链接解析（经典 Base64 JSON 与标准 URI）

对 `vmess://` 链接，若内容同时含 `?` 与 `&`（且 `?` 不在首位）MUST 按标准 URI 形式解析，否则 MUST 按经典 Base64 JSON 形式解析。经典形式：去除前缀后做 Base64 解码（兼容无填充、标准与 URL-safe 字母表），再解析 JSON 对象；`add`（地址）、`port`（端口）、`id`（用户 ID）、`net`（传输网络）任一为空 MUST 视为失败。字段映射：`ps`→备注（缺省为空）、`add`→服务器地址、`port`→端口、`id`→密码/用户 ID、`scy`→加密方式（空则为 `auto`）、`net`→传输网络（作为网络类型文本）、`type`→伪装类型、`host`→主机、`path`→路径；网络为 KCP 时 `path` 作为种子；网络为 GRPC 时 `type` 作为模式、`path` 作为服务名、`host` 作为 authority；`tls` 作为安全类型；`sni`、`fp`→指纹、`alpn`、`vcn`、`pcs` 按同名语义读取；`insecure` 为 `"1"` 时为 true，为 `"0"` 或空时为 false。`aid` 在经典形式中 MUST 被忽略。标准 URI 形式：不含查询串时 MUST 失败；备注取片段解码结果（空则 `none`）；服务器取主机名、端口取 URI 端口（缺省为 `-1`）、密码取用户信息、加密方式固定为 `auto`，其余传输参数从查询参数读取：`type`（缺省 `tcp`）、`headerType`、`host`、`path`、`seed`、`mtu`/`tti`（整数值，非法整数视为未设置）、`quicSecurity`、`key`、`mode`、`serviceName`、`authority`、`extra`、`fm`、`security` 仅在值为 `tls` 或 `reality` 时保留，`insecure`/`allowInsecure`/`allow_insecure` 任一为 `1` 为 true、任一为 `0` 为 false、否则 false，`sni`、`fp`、`alpn`、`ech`、`vcn`、`pcs`、`pbk`、`sid`、`spx`、`pqv`、`flow`。链接中的空格与 `|` 在按 URI 解析前 MUST 分别按 `%20`、`%7C` 处理。

#### Scenario: 经典 Base64 VMess 解析成功
- **WHEN** 导入 `vmess://` 后跟一段 Base64，其 JSON 含 `add`、`port`、`id`、`net`、`ps` 等字段
- **THEN** 生成一条 VMess 配置，备注为 `ps`、服务器为 `add`、端口为 `port`、加密方式为 `scy`（空则 `auto`）、`insecure` 仅 `"1"` 为 true

#### Scenario: 经典 Base64 缺必填字段或解码失败
- **WHEN** Base64 内容非法，或 JSON 中 `add`、`port`、`id`、`net` 任一为空
- **THEN** 该行解析失败且不生成配置，继续处理其他行

#### Scenario: 标准 URI 形式解析
- **WHEN** 导入 `vmess://<uuid>@host:443?type=ws&security=tls&sni=example.com&path=%2Fws&allowInsecure=1#MyNode` 且含 `?` 与 `&`
- **THEN** 生成 VMess 配置：备注 `MyNode`、网络 `ws`、安全类型 `tls`、SNI `example.com`、路径 `/ws`、`insecure=true`、加密方式 `auto`

#### Scenario: 标准 URI 无查询参数或端口缺省
- **WHEN** 链接不含查询串
- **THEN** 解析失败；若含查询串但未写端口，则端口记为 `-1`

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/VmessFmt.kt`（parse、parseVmessStd）；`fmt/FmtBase.kt`（getQueryParam、getItemFormQuery）；`dto/entities/VmessQRCode.kt`；`util/Utils.kt`（decode、fixIllegalUrl）。

### Requirement: VLESS 链接解析

`vless://` 链接 MUST 按标准 URI 解析：不含查询串时 MUST 失败；备注取片段 URL 解码结果，空则 `none`；服务器取主机名、端口取 URI 端口（无端口记为 `-1`）、密码取用户信息（即 UUID）；加密方式取查询参数 `encryption`，缺省为 `none`。传输与安全参数 MUST 按通用规则读取：`type`→传输网络（缺省 `tcp`）、`headerType`、`host`、`path`、`seed`、`mode`、`serviceName`、`authority`、`security` 仅接受 `tls`/`reality`（其他值视为未设置，导出时写 `none`）、以及 `sni`、`alpn`、`fp`、`ech`、`vcn`、`pcs`、`pbk`、`sid`、`spx`、`pqv`、`flow`、`fm`、`insecure`/`allowInsecure`/`allow_insecure`。

#### Scenario: 最小 VLESS Reality 链接
- **WHEN** 导入 `vless://<uuid>@1.2.3.4:443?security=reality&sni=example.com&pbk=KEY&sid=abcd&fp=chrome&flow=xtls-rprx-vision&type=tcp#Node`
- **THEN** 生成 VLESS 配置：加密方式 `none`，安全类型 `reality`，SNI、公钥、shortId、指纹、flow、备注 `Node` 均被保留

#### Scenario: 缺省值与未知安全类型
- **WHEN** 导入仅含 `?type=ws&security=none` 的 VLESS 链接
- **THEN** 生成的配置加密方式 `none`、网络 `ws`、安全类型未设置，`insecure=false`

#### Scenario: 无查询串
- **WHEN** 导入 `vless://<uuid>@host:443`（无 `?` 查询串）
- **THEN** 解析失败

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/VlessFmt.kt`（parse）；`fmt/FmtBase.kt`（getItemFormQuery）。

### Requirement: Trojan 链接解析

`trojan://` 链接 MUST 按标准 URI 解析：备注取片段解码结果，空则 `none`；服务器取主机名、端口取 URI 端口、密码取用户信息。链接不含查询串时 MUST 使用默认值：网络 `tcp`、安全类型 `tls`、`insecure=false`。含查询串时传输参数按通用规则读取，安全类型取查询参数 `security`，缺省为 `tls`；与通用规则不同，Trojan MUST 原样保留 `security` 参数值（包括非 `tls`/`reality` 的取值）。

#### Scenario: 最简 Trojan 链接使用默认 tcp/tls
- **WHEN** 导入 `trojan://password@host:443#Node`（无查询串）
- **THEN** 生成 Trojan 配置：网络 `tcp`、安全类型 `tls`、`insecure=false`、备注 `Node`

#### Scenario: 查询参数覆盖
- **WHEN** 导入 `trojan://password@host:443?type=grpc&serviceName=svc&mode=gun&sni=example.com&allowInsecure=1&security=reality#Node`
- **THEN** 生成 Trojan 配置：网络 `grpc`、服务名 `svc`、模式 `gun`、安全类型 `reality`、`insecure=true`；片段缺失时备注为 `none`

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/TrojanFmt.kt`（parse）；`fmt/FmtBase.kt`。

### Requirement: Shadowsocks 链接解析

`ss://` 链接 MUST 先按 SIP002 解析，失败后回退旧式格式。SIP002：按 URI 解析（空格、`|` 预先转义）；主机名为空、端口 ≤ 0 或用户信息为空 MUST 失败；备注取片段解码结果，空则 `none`；用户信息若含 `:` MUST 直接以第一个 `:` 拆为 `method` 与 `password`（明文或已是 Base64 解码后的形态），否则 MUST 先做 Base64 解码再以第一个 `:` 拆分；查询参数 `plugin` 包含 `obfs=http` 时 MUST 置网络 `tcp`、伪装类型 `http`，并从分号分隔的插件参数中读取 `obfs-host`→主机、`path`→路径（其余插件键忽略）。旧式格式：去除 `ss://`，`#` 之后片段解码为备注；`@` 之前部分做 Base64 解码（失败时使用原文）；整体 MUST 匹配 `method:password@host:port`（端口后可有 `/`），不匹配则失败；服务器地址去除 IPv6 方括号，`method` MUST 转为小写。

#### Scenario: SIP002 Base64 用户信息
- **WHEN** 导入 `ss://<base64(method:password)>@host:8388#Node`
- **THEN** 生成 Shadowsocks 配置：加密方式为解码所得 `method`、密码为解码所得 `password`、端口 8388、备注 `Node`

#### Scenario: SIP002 明文与 obfs 插件
- **WHEN** 导入 `ss://aes-128-gcm:pass@host:8388/?plugin=obfs-local%3Bobfs%3Dhttp%3Bobfs-host%3Dexample.com%3Bpath%3D%2Fabc#Node`
- **THEN** 直接以第一个 `:` 拆出加密方式 `aes-128-gcm` 与密码 `pass`，并设置网络 `tcp`、伪装类型 `http`、主机 `example.com`、路径 `/abc`

#### Scenario: 旧式整体 Base64 格式
- **WHEN** 导入 `ss://<base64(method:password@host:8388)>#Node`
- **THEN** 经回退解析成功生成配置，`method` 已转为小写

#### Scenario: SIP002 端口非法回退旧式后仍失败
- **WHEN** 导入 `ss://<userinfo>@host:0` 或 `ss://` 后内容不含 `@`、不匹配旧式正则
- **THEN** 解析失败且不生成配置

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/ShadowsocksFmt.kt`（parse、parseSip002、parseLegacy）；`fmt/FmtBase.kt`（getQueryParam）；`util/Utils.kt`（decode、fixIllegalUrl、decodeURIComponent）。

### Requirement: SOCKS 链接解析

`socks://`、`socks4://`、`socks5://` 链接 MUST 按标准 URI 解析：主机名为空或端口 ≤ 0 MUST 失败；备注取片段解码结果，空则 `none`；服务器取主机名、端口取 URI 端口。用户信息为空时 MUST 生成无凭据的 SOCKS 配置；用户信息含 `:` 时 MUST 直接以第一个 `:` 拆为用户名与密码，否则 MUST 先 Base64 解码再拆分。查询串不参与凭据解析。

#### Scenario: 带 Base64 凭据
- **WHEN** 导入 `socks5://<base64(user:pass)>@host:1080#Node`
- **THEN** 生成 SOCKS 配置，用户名 `user`、密码 `pass`、服务器 `host`、端口 1080、备注 `Node`

#### Scenario: 无凭据或非法端口
- **WHEN** 导入 `socks://host:1080` 
- **THEN** 生成无用户名密码的 SOCKS 配置；而 `socks://host:0` 或 `socks4://host:1080` 端口缺失时解析失败

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/SocksFmt.kt`（parse）；`handler/AngConfigManager.kt`（configFmtParsers）。

### Requirement: WireGuard 链接与配置文件解析

`wireguard://` 链接 MUST 按标准 URI 解析：不含查询串时 MUST 失败；备注取片段解码结果，空则 `none`；服务器取主机名、端口取 URI 端口、私钥取用户信息；查询参数：`address`→本地地址（缺省空）、`publickey`→对端公钥、`presharedkey`→预共享密钥（空白时不设置）、`mtu`→MTU（缺省 1420）、`dns`→远程 DNS（缺省空）、`reserved`→保留字节（缺省 `0,0,0`）、`fm`/`finalmask`/`finalMask` 任一→FinalMask（空白时不设置）。作为自定义文本导入 WireGuard `.conf` 时：输入 MUST 以 `[Interface]` 开头且包含 `[Peer]`；逐行去空白，忽略空行与 `#` 注释，段名与键名忽略大小写，按第一个 `=` 拆分键值；`[Interface]` 读取 `privatekey`→私钥、`address`→本地地址、`mtu`→MTU（缺省 1420）、`dns`→远程 DNS；`[Peer]` 读取 `publickey`→对端公钥、`presharedkey`、`reserved`（缺省 `0,0,0`）、`endpoint`→服务器与端口（`[IPv6]:port` 取方括号内地址与冒号后端口；仅当端点恰好含一个 `:` 时按该冒号拆为服务器与端口；不含 `:` 或含多个 `:` 且未加方括号时整体作为服务器、端口为空）、`finalmask`/`fm`→FinalMask；`finalMask` 取值优先级为 `[Peer]` 的同名键优先于 `[Interface]`；备注 MUST 生成为导入时刻的毫秒时间戳字符串，而不是配置文件中的注释或名称。

#### Scenario: WireGuard URI 解析与默认值
- **WHEN** 导入 `wireguard://<privatekey>@host:51820?publickey=PUB&address=172.16.0.2%2F32&reserved=1,2,3#Node`
- **THEN** 生成 WireGuard 配置：私钥、对端公钥、本地地址、`reserved=1,2,3`、MTU 1420、远程 DNS 空、FinalMask 未设置、备注 `Node`

#### Scenario: WireGuard URI 缺查询串
- **WHEN** 导入 `wireguard://<privatekey>@host:51820`
- **THEN** 解析失败

#### Scenario: WireGuard .conf 文本导入
- **WHEN** 导入内容以 `[Interface]` 开头并含 `[Peer]`，其中有 `PrivateKey = ...`、`Address = ...`、`PublicKey = ...`、`Endpoint = example.com:51820`
- **THEN** 生成一条 WireGuard 配置：服务器 `example.com`、端口 `51820`、备注为当前毫秒时间戳字符串

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/WireguardFmt.kt`（parse、parseWireguardConfFile）；`handler/AngConfigManager.kt`（parseCustomConfigServer）。

### Requirement: Hysteria2 链接解析

`hysteria2://` 与 `hy2://` 链接 MUST 按标准 URI 解析：备注取片段解码结果，空则 `none`；服务器取主机名；未写端口时端口 MUST 默认为 443，否则取 URI 端口；密码取用户信息；安全类型初始为 `tls`、网络初始为 `hysteria`。不含查询串时安全类型为 `tls`、网络保持 `hysteria`。含查询串时：网络取查询参数 `type`，缺省为 `tcp`（仅当显式给出 `type=hysteria` 时才保持 `hysteria`）；安全类型取 `security`，缺省 `tls`；`sni`、`alpn`、`insecure`（规则同通用）、`ech`、`vcn`、`pcs`、`pbk`、`sid`、`spx`、`pqv`、`fp` 按通用规则读取；`obfs` 仅在值非空且忽略大小写不等于 `none` 时生效；`obfs-password`→混淆密码；`minPacketSize`/`maxPacketSize`→最小/最大包长；`mport`→端口跳跃；`pinSHA256`→证书固定。当 `obfs` 忽略大小写为 `gecko` 或给了包长参数时 MUST 进入 Gecko 模式：未给最小包长默认 `512`，未给最大包长默认 `1200`。

#### Scenario: 最简 hysteria2 链接
- **WHEN** 导入 `hysteria2://password@host#Node`
- **THEN** 生成 Hysteria2 配置：端口 443、安全类型 `tls`、网络 `hysteria`、无混淆、备注 `Node`

#### Scenario: hy2 别名与 Salamander 混淆
- **WHEN** 导入 `hy2://password@host:8443/?sni=example.com&obfs=salamander&obfs-password=secret&insecure=1&mport=20000-30000#Node`
- **THEN** 生成 Hysteria2 配置：端口 8443、SNI `example.com`、混淆 `salamander`、混淆密码 `secret`、`insecure=true`、端口跳跃 `20000-30000`

#### Scenario: Gecko 混淆或 obfs=none
- **WHEN** 导入 `hysteria2://pw@host:443?obfs=gecko&obfs-password=secret` 或 `?obfs=none&obfs-password=secret`
- **THEN** 前者为 Gecko 混淆且最小/最大包长默认 `512`/`1200`；后者混淆不生效

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/Hysteria2Fmt.kt`（parse、isGeckoObfs）；`handler/AngConfigManager.kt`（configFmtParsers）。

### Requirement: MASQUE 链接解析

`masque://` 链接 MUST 按标准 URI 解析：不含查询串时 MUST 失败；备注取片段解码结果，空则 `none`；服务器取主机名、端口取 URI 端口文本、私钥取用户信息；固定网络 `masque`、安全类型 `tls`、`insecure` 固定为 false（忽略查询参数）；`publickey`→对端公钥（缺省空）；`address`→本地地址（缺省空）；`dns`→远程 DNS（缺省空）；`headers` 非空白时保留；`alpn` 去空白后缺省为 `h3`，且 MUST 只接受 `h2` 或 `h3`，其他值 MUST 导致解析失败；其余通用查询参数（如 `sni`、`ech`、`vcn`、`pcs`、`pbk`、`fp`、`sid`、`spx`、`pqv`、`flow`、`fm`、`path`、`host`）按通用规则读取。

#### Scenario: 合法 MASQUE 链接
- **WHEN** 导入 `masque://<privatekey>@host:443?publickey=PUB&address=172.16.0.2%2F32&dns=1.1.1.1&headers=abc&sni=example.com#Node`
- **THEN** 生成 MASQUE 配置：安全类型 `tls`、`insecure=false`、ALPN `h3`、对端公钥 `PUB`、本地地址、远程 DNS `1.1.1.1`、headers `abc`、备注 `Node`

#### Scenario: 非法 ALPN 或缺查询串
- **WHEN** 导入 `masque://<key>@host:443?alpn=h2c` 或不含 `?` 的 MASQUE 链接
- **THEN** 解析失败，不生成配置

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/MasqueFmt.kt`（parse）；`fmt/FmtBase.kt`。

### Requirement: 自定义 Xray 配置与单 outbound 导入

当链接批量解析未得到任何配置时，系统 MUST 尝试将整段输入作为自定义配置解析，规则依次为：① 文本同时包含 `inbounds`、`outbounds`、`routing` 时视为完整 Xray 配置：先尝试解析为 JSON 数组，数组非空则按数组倒序逐项各生成一条自定义配置，备注取该配置的 `remarks`（缺省为当前时间戳）、服务器与端口取自其中代理出站；若数组解析失败或为空则 MUST 回退把整段文本当作单个配置解析，成功生成 1 条（备注同样取 `remarks` 或时间戳）；② 否则文本不含 `outbounds` 且包含 `protocol` 时视为单个出站 JSON：解析为自定义出站配置，备注取出站 `tag`（缺省为时间戳），服务器与端口取自该出站；③ 否则文本以 `[Interface]` 开头且包含 `[Peer]` 时按 WireGuard `.conf` 解析（见对应需求）；④ 其他情况不产生自定义配置。自定义配置的原始文本 MUST 随配置保存以支持后续查看/编辑；每条自定义配置的描述 MUST 按服务器与端口脱敏生成（见「导入后的名称描述与持久化」）。

#### Scenario: 完整 Xray JSON 数组
- **WHEN** 输入是包含 `inbounds`、`outbounds`、`routing` 的 JSON 数组且数组有两项
- **THEN** 生成两条自定义配置，保存后的列表顺序与数组顺序一致（数组首项在前），备注分别取各自的 `remarks`，缺失时为当前毫秒时间戳

#### Scenario: 单个完整 Xray 配置
- **WHEN** 输入是包含三个关键字的单个 JSON 对象（非数组）
- **THEN** 回退解析为一条自定义配置并保存

#### Scenario: 单个 outbound 或无关文本
- **WHEN** 输入是不含 `outbounds` 但含 `protocol` 的出站 JSON，或是不含上述关键字的普通文本
- **THEN** 前者生成一条备注为 `tag`（缺省时间戳）的自定义出站配置；后者不产生任何配置

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt`（parseCustomConfigServer、parseBatchConfig、generateDescription）；`fmt/CustomFmt.kt`、`fmt/CustomOutboundFmt.kt`。

### Requirement: 批量文本导入规则（整体 Base64、多行明文、去重与顺序）

批量导入 MUST 先尝试将整段输入作为 Base64 文本解码（兼容标准/URL-safe 字母表及缺失填充），对解码结果做链接行解析；若得到 0 条配置再对原始输入做同样解析；若仍为 0 条才尝试自定义配置解析（对原始输入）。链接行解析时：按换行拆分，MUST 先去除完全相同的重复行（`distinct()`）；以 `v2rayn://` 开头（忽略大小写）的行单独收集，其余行逐行解析，解析失败的行 MUST 被跳过而不影响其他行；同一批内允许部分成功，只保存成功解析的条目。行首行尾空白或空行不保证被清理，空行/无法识别的行直接忽略。若 Base64 解码结果合法但其中不含任何有效链接，仍按上述回退顺序尝试其他形态。每解析出一条配置 MUST 生成独立的新记录（新 UUID），不按内容或备注去重，也不自动重命名；保存后的新配置 MUST 出现在目标分组列表的最前面，且同一批内保持输入文本自上而下的原始先后次序。

#### Scenario: 明文多行混合内容部分成功
- **WHEN** 导入包含 3 行有效链接和 1 行无法识别文本的文本
- **THEN** 成功保存 3 条新配置并报告导入 3 个配置，无法识别的行被静默跳过

#### Scenario: 整体 Base64 编码的链接列表
- **WHEN** 输入是一段 Base64 文本，解码后为多行 `vmess://`、`vless://` 等链接
- **THEN** 按解码后的多行内容解析并保存，数量为有效行数

#### Scenario: 重复行与顺序
- **WHEN** 输入中同一链接出现两次，且共有 A、B 两条不同有效链接（按行序 A 在前）
- **THEN** 重复行只被解析一次，共保存 2 条；最终列表中新导入条目在最前（原有条目之后移），且条目间保持输入中的先后次序（A 在 B 前）

#### Scenario: 无有效内容
- **WHEN** 导入空字符串、纯空白或只有无法解析的行
- **THEN** 不保存任何配置，返回配置数 0、订阅数 0，界面提示失败

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt`（importBatchConfig、parseBatchConfig、commitProfiles）；`util/Utils.kt`（decode）；`handler/MmkvManager.kt`（saveServerProfiles）。

### Requirement: v2rayN 分享格式（v2rayn://）导入

批量文本中以 `v2rayn://` 开头（忽略大小写）的行 MUST 作为 v2rayN 分享条目解析：取最后一个 `/` 之后的部分做 Base64 解码（兼容缺失填充）并解析为 JSON 对象，解析失败 MUST 跳过该行。支持的条目类型（ConfigType）为：1 VMess、2 自定义、3 Shadowsocks、4 SOCKS、5 VLESS、6 Trojan、7 Hysteria2、9 WireGuard、10 HTTP、101 策略组、102 链式代理；其他类型（如 8 TUIC）MUST 跳过。同一批内按 `IndexId` 去重：首次出现的 `IndexId` 保留，后续相同 `IndexId` 的条目 MUST 忽略；`IndexId` 为空的条目总是保留。字段映射：`Remarks`→备注、`Address`→服务器、`Port`→端口、`Password`→密码、`VmessSecurity`/`SsMethod`/`VlessEncryption`→加密方式、`StreamSecurity`→安全类型、`Fingerprint`→指纹、`AllowInsecure`→`insecure`（按布尔字符串解析）、`CertSha`→证书固定值、`RawHeaderType`/`KcpHeaderType`、`KcpSeed`、`KcpMtu`、`GrpcMode`/`GrpcServiceName`/`GrpcAuthority`、`Finalmask`、`WgPresharedKey`、`WgInterfaceAddress`、`WgReserved`、`WgMtu`、`SalamanderPass`→混淆密码、`Ports`→端口跳跃、`HopInterval`→跳跃间隔；`DownMbps`/`UpMbps` 大于 0 时带宽记为 `<数值>Mbps`；Hysteria2 条目的网络固定为 `hysteria`，`Network` 为 `raw` 时记为 `tcp`，未知网络回落 `tcp`。策略组（101）：若 `ProtoExtraObj.SubChildItems` 为 `self` 则订阅归属指向当前订阅；`ChildItems` 以逗号分隔子条目 `IndexId`，映射到已保留条目非空 `Remarks`，策略组过滤器 MUST 生成为 `^(备注1|备注2)$`（各备注做正则转义，以 `|` 连接）；链式代理（102）的成员列表为对应备注，描述为备注以 ` -> ` 连接；若给出了子条目但解析不到任何备注且非 `self`，该组条目 MUST 被丢弃。同批同时含普通链接与 v2rayn 条目时，保存后的列表中普通链接条目 MUST 排在 v2rayn 条目之前（v2rayn 条目位于更靠后位置，且其间次序与其在文本中的出现次序相反）。

#### Scenario: v2rayn 条目解码与类型映射
- **WHEN** 导入一行 `v2rayn://<base64(JSON)>`，JSON 中 `ConfigType=5`、`Address`、`Port`、`Password`、`Remarks` 等字段完整
- **THEN** 生成一条 VLESS 配置并保留对应字段

#### Scenario: 重复 IndexId 去重
- **WHEN** 同一批中两条 v2rayn 条目具有相同非空 `IndexId`
- **THEN** 只保留首次出现的条目

#### Scenario: 策略组与链式代理成员解析
- **WHEN** 导入包含策略组（101）条目且 `ChildItems` 引用两个已保留子条目的 `IndexId`，或导入链式代理（102）条目
- **THEN** 策略组生成 `^(备注1|备注2)$` 形式的成员过滤条件；链式代理记录成员备注列表且描述为 `备注1 -> 备注2`；引用不到任何成员的组条目被丢弃

#### Scenario: 不支持的条目类型
- **WHEN** v2rayn 条目 `ConfigType` 为 8 或解码后 JSON 非法
- **THEN** 该条目被跳过，不影响其他条目

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/fmt/V2rayNFmt.kt`（parse、toProfileItem）；`dto/entities/V2rayNShareItem.kt`；`handler/AngConfigManager.kt`（parseBatchConfig、parseConfig）。

### Requirement: 订阅链接行导入

批量导入 MUST 在解析配置行的同时，检查输入中每一行（先去重）是否为有效订阅 URL：有效条件为 `https://` URL，或 `http://` 且主机为回环地址 `127.0.0.1` 或属于私有 IP 网段（0.0.0.0/8、10.0.0.0/8、127.0.0.0/8、172.16.0.0/12、192.168.0.0/16、169.254.0.0/16、224.0.0.0/4）；其他 `http://` 或非法 URL MUST 被忽略。对原始输入中有效的订阅行逐行新增订阅；若原始输入中未识别到任何订阅，MUST 再对整段 Base64 解码后的文本重复一次同样检查。新增订阅前 MUST 按 URL 完全相等去重：已存在相同 URL 的订阅则 MUST 不重复添加、不计数。新订阅的备注 MUST 取 URL 的 `#fragment`（经 URI fragment 解析，百分号转义会被解码一次），无 fragment 时取 `import sub`；URL 原样保存。成功新增订阅数大于 0 时，系统 MUST 立即触发一次全部订阅的配置更新拉取。订阅行与配置行互不排斥：同一文本中的有效配置行和订阅 URL 行 MUST 分别被处理并分别计数。

#### Scenario: 新增带注释的 HTTPS 订阅
- **WHEN** 导入一行此前不存在的 `https://example.com/sub#MySub`
- **THEN** 新增一条 URL 为该地址、备注为 `MySub` 的订阅，订阅计数 +1，并触发全部订阅更新

#### Scenario: 无 fragment 与重复订阅
- **WHEN** 导入 `https://example.com/sub`，或导入的 URL 与已有订阅 URL 完全相同
- **THEN** 前者备注为 `import sub`；后者不新增、不计数

#### Scenario: 明文 HTTP 订阅受主机限制
- **WHEN** 导入 `http://192.168.1.10:8080/sub`、`http://127.0.0.1:8080/sub` 与 `http://example.com/sub`
- **THEN** 前两者被接受，公网明文 HTTP 订阅被忽略

#### Scenario: 整体 Base64 编码的订阅列表
- **WHEN** 输入为 Base64 文本，解码后每行是一个有效订阅 URL
- **THEN** 逐行新增订阅，返回订阅计数为新增数量

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt`（importBatchConfig、parseBatchSubscription、importUrlAsSubscription、updateConfigViaSubAll）；`util/Utils.kt`（isValidSubUrl、fixIllegalUrl）。

### Requirement: 导入入口与触发方式

系统 MUST 提供以下导入入口，且它们最终都把原始文本交给同一套批量导入逻辑（仅目标分组与追加策略不同）：① 主界面「从剪贴板导入」：读取系统剪贴板首条纯文本，读取出错 MUST 提示失败；② 主界面「从本地导入」：打开系统文件选择器，读取所选 URI 的全部文本（按 UTF-8 文本行读取）后导入，读取异常仅记录日志、不提示；③ 主界面「扫描二维码」：打开二维码扫描页，摄像头识别到二维码即返回其文本并导入，同一帧只接受首个结果；扫描页同时支持从相册/文件选择一张图片解码二维码，解码结果为空或异常时提示「Decoding failed」（`toast_decoding_failed`），没有可用文件选择器时提示「Please install a file manager.」（`toast_require_file_manager`）；摄像头权限未授予时不得开始预览识别；④ 快捷方式/快捷设置扫码入口：扫描成功后直接以默认分组导入，成功（配置数 + 订阅数 > 0）提示「Success」（`toast_success`），否则提示「Failure」（`toast_failure`），随后打开主界面；⑤ 除上述入口外，主界面「从剪贴板导入」「从本地导入」「扫描二维码」以及各协议的「添加 [协议]」手工表单入口均存在，后者只打开空白编辑页，不属于链接批量导入。批量导入不存在独立的多行文本输入框入口。

#### Scenario: 从剪贴板导入
- **WHEN** 用户点击「从剪贴板导入」且剪贴板含一条有效分享链接
- **THEN** 按批量导入解析并保存到当前选中分组，提示导入数量

#### Scenario: 从本地文件导入
- **WHEN** 用户选择本地文本文件，文件内容为若干有效链接
- **THEN** 文件全文交给批量导入并保存；若文件读取抛异常，则不导入也不提示失败

#### Scenario: 扫码或相册二维码解码
- **WHEN** 用户在扫描页用相机扫到一个或多行链接二维码，或选择一张二维码图片
- **THEN** 二维码文本被交给批量导入；图片无法解码时提示「Decoding failed」并停留在扫描页

#### Scenario: 快捷扫码结果反馈
- **WHEN** 通过快捷扫码入口扫描二维码
- **THEN** 导入成功至少一条配置或订阅时提示「Success」，否则提示「Failure」，然后进入主界面

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt`（importClipboardAsync、importBatchConfig）；`ui/mobile/main/MainActivity.kt`（importConfigLocal、qrScanner）；`ui/mobile/main/component/MainImportMenu.kt`；`ui/mobile/ScannerActivity.kt`；`vm/ScannerViewModel.kt`；`ui/shortcut/ScScannerActivity.kt`；`util/Utils.kt`（getClipboard）；`res/values/strings.xml` 键 toast_decoding_failed、toast_require_file_manager、toast_success、toast_failure。

### Requirement: 外部「打开方式」与分享 Intent 导入

系统 MUST 注册可从外部接收文本的入口，规则如下：① `ACTION_SEND`（MIME 类型 `text/plain`）：取 `EXTRA_TEXT` 作为待导入文本，若 `EXTRA_TEXT` 为空或类型不是 `text/plain` 则视为无文本：不导入、不弹任何提示，直接按失败结束；② `ACTION_VIEW`：仅当 `v2rayng://` URI 的主机为 `install-config` 或 `install-sub` 时，取查询参数 `url` 的值作为文本；其他主机 MUST 立即提示「Failure」（`toast_failure`）并按失败结束；③ 待导入文本 MUST 先做 UTF-8 百分号解码，解码抛错则按失败处理；④ 对 `ACTION_VIEW`，若原 URI 携带非空 `fragment` 而解码后文本自身的 fragment 为空，MUST 把 `#<原 fragment>` 追加到文本末尾后再导入；⑤ 使用空订阅 ID 导入（写入默认分组，不影响当前分组）；⑥ 文本非空且完成导入后，只要导入了至少一条配置或至少一条订阅，MUST 提示「Subscription imported successfully」（`import_subscription_success`），否则提示「Import subscription failed」（`import_subscription_failure`）；⑦ 导入结束后 MUST 打开主界面并结束当前入口页，成功时携带刷新标记使主界面刷新分组列表。

#### Scenario: 外部应用分享文本
- **WHEN** 其他应用以 `ACTION_SEND` 发送 `text/plain` 文本，`EXTRA_TEXT` 包含一条 Base64 的 `vmess://` 链接或其已解码明文
- **THEN** 文本被解码后导入默认分组，成功时提示「Subscription imported successfully」并在主界面刷新列表

#### Scenario: v2rayng://install-sub?url= 打开
- **WHEN** 用户点击 `v2rayng://install-sub?url=https%3A%2F%2Fexample.com%2Fsub%23MySub`
- **THEN** `url` 参数被百分号解码为 `https://example.com/sub#MySub` 后导入为新订阅，提示「Subscription imported successfully」

#### Scenario: 原 URI 片段保留
- **WHEN** 系统打开 `v2rayng://install-config?url=<编码后的无 fragment 链接>#NodeName`
- **THEN** 导入前把 `#NodeName` 追加到解码文本末尾，最终配置备注为 `NodeName`

#### Scenario: 未知主机或空内容
- **WHEN** 外部以 `ACTION_VIEW` 打开 `v2rayng://other?url=...`，或 `ACTION_SEND` 文本为空/无法解析
- **THEN** 未知主机提示「Failure」；空文本不提示任何消息、不导入且主界面不刷新；非空文本但无法解析时提示「Import subscription failed」；均不导入任何内容

依据：`V2rayNG/app/src/main/AndroidManifest.xml`（UrlSchemeActivity intent-filter）；`V2rayNG/app/src/main/java/com/v2ray/ang/vm/UrlSchemeViewModel.kt`（importFromIntent）；`ui/UrlSchemeActivity.kt`；`handler/AngConfigManager.kt`（importBatchConfig）；`res/values/strings.xml` 键 import_subscription_success、import_subscription_failure、toast_failure。

### Requirement: 导入后的名称描述、分组与持久化

除 v2rayN 条目与自定义配置自身的命名规则外，每条导入配置 MUST 生成一条描述字段（`description`）：服务器地址与端口均为空白时为空串；服务器含 `:` 时取按 `:` 拆分后的前两段拼接 `:***`（即 `a:b:***` 形态）；否则取按 `.` 拆分后丢弃最后一段再追加 `.***`；最终为「地址部分 : 端口」。导入配置的所属分组 MUST 为调用时提供的订阅/分组 ID（主界面导入为当前选中的分组，主界面在「全部」页签时该 ID 为空、写入默认分组）；归属到指定分组且追加标志为 true（主界面始终为 true）时 MUST 追加到该分组既有列表，不清空原配置；若分组 ID 为空白，无论追加标志为何 MUST 强制按追加处理，不得替换默认分组内容。每条新配置 MUST 获得新生成的唯一 GUID，并保存于目标分组列表最前（同批内部次序见批量规则）。若为带非空过滤器的订阅导入/更新配置，当该订阅存在且配置备注非空、正则过滤器不匹配备注时 MUST 过滤掉该配置；备注为空的配置不过滤。若批量保存过程中发生存储失败，整批 MUST 回滚/不发布，返回 0 条配置与 0 条订阅，不出现部分配置；保存成功才会更新列表。订阅更新（非主界面导入）时归属指定订阅 ID 且追加标志为 false，MUST 用新解析结果替换该订阅原配置。

#### Scenario: 导入到选中分组并追加
- **WHEN** 用户选中订阅分组 A 后从剪贴板导入两条有效链接
- **THEN** 两条新配置获得新 GUID、归属分组 A、追加在 A 列表最前，A 原有配置保留；切换到「全部」导入则写入默认分组

#### Scenario: 空白分组 ID 强制追加
- **WHEN** 外部 Intent 以空分组 ID、追加标志 false 导入配置
- **THEN** 配置仍追加进入默认分组，不替换默认分组已有配置

#### Scenario: 描述脱敏格式
- **WHEN** 一条解析后的配置服务器为 `1.2.3.4`、端口为 `443`，另一条服务器为 IPv6 地址
- **THEN** 前者描述为 `1.2.3.*** : 443`，后者取冒号拆分前两段后加 `:***` 并以 ` : 端口` 结尾

#### Scenario: 订阅过滤器与整批失败
- **WHEN** 带正则过滤器的订阅更新得到多条配置但部分备注不匹配过滤器；或存储写入抛出失败
- **THEN** 前者仅保留备注为空或匹配过滤器的配置；后者整批不生效并返回 0/0

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/handler/AngConfigManager.kt`（commitProfiles、parseConfig、generateDescription、importBatchConfig）；`handler/MmkvManager.kt`（saveServerProfiles）；`util/Utils.kt`（getUuid）。

### Requirement: 导入结果统计与提示反馈

主界面每次导入结束后 MUST 按以下优先级给出反馈：配置数 > 0 时提示「Import %d configs」（`title_import_config_count`，`%d` 为成功解析并保存的配置条数，默认英文资源为 `Import %d configs`，简体中文为 `导入 %d 个配置`），并刷新分组列表；配置数为 0 且新增订阅数 > 0 时 MUST 不弹出成功提示，仅刷新分组列表；配置数与订阅数均为 0 时 MUST 提示「Failure」（`toast_failure`）。导入或保存过程抛出异常（存储失败除外，其被转换为 0/0）同样 MUST 提示「Failure」并结束加载状态。仅订阅 URL 导入成功不提示成功文案；只导入订阅时配置计数不包含订阅数。同一文本既含配置又含订阅时，提示中的数量只统计配置条数，订阅仍在后台被添加并刷新。

#### Scenario: 导入多条配置
- **WHEN** 一次导入成功解析 3 条配置（无论是否同时新增订阅）
- **THEN** 提示「Import 3 configs」/「导入 3 个配置」并刷新分组

#### Scenario: 仅新增订阅
- **WHEN** 导入内容只有一条有效且未重复的订阅 URL
- **THEN** 订阅被添加且分组刷新，但不弹出「Import N configs」或任何成功提示

#### Scenario: 无有效内容或异常
- **WHEN** 导入空内容、全部行解析失败，或过程中抛异常
- **THEN** 提示「Failure」/「失败」

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt`（importBatchConfig、importClipboardAsync）；`handler/AngConfigManager.kt`（importBatchConfig）；`res/values/strings.xml` 与 `res/values-zh-rCN/strings.xml` 键 title_import_config_count、toast_failure。

### Requirement: 单个配置导出：分享链接到剪贴板、二维码与完整配置

配置列表中带分享入口的普通配置 MUST 可通过分享菜单选择：①「复制配置链接」（`share_method_clipboard`）：系统按该配置类型生成分享链接并写入剪贴板，支持的类型为 VMess、Shadowsocks、SOCKS、VLESS、Trojan、WireGuard、Hysteria2、MASQUE；生成规则为对应 scheme 前缀加该协议的序列化结果（VMess 为 `vmess://` + Base64(JSON)，Shadowsocks 为 `ss://` + 无填充 Base64(`method:password`) + `@host:port#备注`，SOCKS 为 `socks://` + 用户信息与地址端口，VLESS/Trojan/WireGuard/Hysteria2/MASQUE 为 `<scheme>://<userinfo>@<host>:<port>?<查询参数>#<URL编码备注>`）。复制成功 MUST 不弹任何提示；配置不存在于存储或生成过程抛异常时 MUST 不写入剪贴板，同样不弹提示。②「二维码」（`share_method_qrcode`）：对同一分享链接生成二维码位图（UTF-8 编码，黑底白背景像素，默认边长 800），成功后弹出二维码弹窗展示；分享链接为空或二维码生成失败时 MUST 不弹出弹窗（无错误提示）。③「复制完整配置」（`share_method_full_content`）：对任意已保存的配置（包括自定义、策略组、链式代理等复杂类型）生成完整的 Xray 运行配置文本并写入剪贴板，成功时提示「Success」（`toast_success`），生成失败或配置 GUID 为空时 MUST 不写入剪贴板并提示「Failure」（`toast_failure`）。④ 对于自定义、策略组、链式代理等复杂配置，分享菜单 MUST 只提供「复制完整配置」及编辑/删除（当处于管理菜单时），不提供上述两种链接分享选项。

#### Scenario: 复制 VLESS 配置链接
- **WHEN** 对一条已保存的 VLESS 配置选择「复制配置链接」
- **THEN** 剪贴板得到以 `vless://` 开头、包含加密方式 `encryption=none`、传输与安全参数、URL 编码备注的链接，界面无额外提示

#### Scenario: 查看配置二维码
- **WHEN** 对一条 WireGuard 配置选择「二维码」
- **THEN** 系统生成分享链接对应的二维码位图并弹出二维码对话框；若分享链接为空或生成失败则不弹窗

#### Scenario: 复制完整配置成功
- **WHEN** 用户对一条有效配置（含自定义/策略组等复杂配置）选择「复制完整配置」且内核配置生成成功
- **THEN** 剪贴板得到完整 Xray 配置文本，界面提示「Success」/「成功」

#### Scenario: 复制完整配置失败
- **WHEN** 配置 GUID 为空或内核配置生成返回失败
- **THEN** 剪贴板不被写入，界面提示「Failure」/「失败」

#### Scenario: 复杂配置不提供链接分享
- **WHEN** 用户对自定义配置或策略组配置打开分享菜单
- **THEN** 菜单不包含「二维码」和「复制配置链接」项，仅保留「复制完整配置」及适用的管理操作

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt`（ShareClipboard、ShareQRCode、DismissQRCodeDialog、shareFullContentAsync）；`handler/AngConfigManager.kt`（share2Clipboard、share2QRCode、shareFullContent2Clipboard、shareConfig）；`fmt/VmessFmt.kt`、`fmt/VlessFmt.kt`、`fmt/TrojanFmt.kt`、`fmt/ShadowsocksFmt.kt`、`fmt/SocksFmt.kt`、`fmt/WireguardFmt.kt`、`fmt/Hysteria2Fmt.kt`、`fmt/MasqueFmt.kt`（toUri）；`fmt/FmtBase.kt`（toUri、getQueryDic）；`util/QRCodeDecoder.kt`（createQRCode）；`ui/mobile/main/component/MainImportMenu.kt`（ServerMenuAction、serverMenuActions、ShareMethodDialog）；`res/values/strings.xml` 键 share_method_clipboard、share_method_qrcode、share_method_full_content、toast_success、toast_failure。

### Requirement: 批量导出配置到剪贴板（ExportAll）

主界面「更多」菜单中的「将配置导出至剪贴板」（`title_export_all`） MUST 按当前可见范围收集配置并导出：当所选分组为空（「全部」页签）且搜索关键字为空时，导出全部已保存配置的 GUID 列表；否则导出当前列表所显示的配置（当前选中分组，或当前搜索结果列表）。对收集到的每个 GUID 生成分享链接，生成的分享链接为空（如配置缺失或生成失败）的 MUST 跳过；成功生成的链接 MUST 按列表顺序逐行拼接（每行末尾带换行符）后整体写入剪贴板。结果统计为成功生成的非空链接数量：数量 > 0 时提示「Export %d configs」（`title_export_config_count`，默认英文为 `Export %d configs`，简体中文为 `导出 %d 个配置`）；数量为 0 或发生异常时 MUST 不给出成功提示（异常时提示「Failure」），且为空时不写入剪贴板。

#### Scenario: 全部页签无搜索时导出全部
- **WHEN** 用户在「全部」页签、搜索框为空时点击「将配置导出至剪贴板」，共有 5 条可生成链接的配置和 1 条自定义配置
- **THEN** 剪贴板写入 5 条分享链接（每行一条、顺序与列表一致，自定义配置被跳过），并提示「Export 5 configs」

#### Scenario: 选中分组或搜索时仅导出所见
- **WHEN** 用户选中分组 A（或输入了搜索关键字）后执行导出
- **THEN** 只导出当前分组/搜索结果显示的配置中可生成链接的条目，数量为实际写入的链接数

#### Scenario: 没有可导出配置
- **WHEN** 当前范围为空或全部条目均无法生成分享链接
- **THEN** 不写入剪贴板，提示「Failure」/「失败」

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/vm/MainViewModel.kt`（exportAllAsync、onAction ExportAll）；`handler/AngConfigManager.kt`（shareNonCustomConfigsToClipboard、shareConfig）；`ui/mobile/main/component/MainImportMenu.kt`（MainMoreMenuAction.ExportAll、title_export_all）；`res/values/strings.xml` 键 title_export_all、title_export_config_count、toast_failure。

### Requirement: 订阅地址导出为剪贴板与二维码

在订阅列表中，用户 MUST 可将某条订阅的 URL 导出：选择「导出至剪贴板」（`share_subscription_clipboard`）时 MUST 把该订阅 URL 原样写入剪贴板并提示「Success」（`toast_success`）；选择「二维码」（`share_subscription_qrcode`）时 MUST 对该订阅 URL 生成二维码位图并在弹窗中展示，生成失败时提示「Failure」（`toast_failure`）且不展示弹窗。订阅导出仅输出订阅 URL 本身，不包含备注名称或配置内容。

#### Scenario: 订阅导出到剪贴板
- **WHEN** 用户对某条订阅选择「导出至剪贴板」
- **THEN** 剪贴板得到该订阅的 URL 原文，界面提示「Success」/「成功」

#### Scenario: 订阅二维码生成失败
- **WHEN** 用户对某条订阅选择「二维码」而二维码位图生成返回空
- **THEN** 界面提示「Failure」/「失败」且不显示二维码弹窗

依据：`V2rayNG/app/src/main/java/com/v2ray/ang/vm/SubscriptionsViewModel.kt`（shareClipboard、shareQRCode）；`ui/mobile/SubSettingActivity.kt`（SubscriptionShareAction 选择与展示）；`res/values/strings.xml` 键 share_subscription_clipboard、share_subscription_qrcode、toast_success、toast_failure。

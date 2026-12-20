# v2rayNG for HarmonyOS NEXT

v2rayNG 的 HarmonyOS NEXT 移植版（API 26，ArkTS / ArkUI，Stage 模型）。界面使用
原生 ArkTS 实现；数据面复用与 Android 版相同的 Xray 核心，针对 OpenHarmony
arm64 与 x86_64 编译（x86_64 用于 Windows 上的鸿蒙模拟器）。

## 功能

当前已实现（按与原版 Android v2rayNG 对齐的顺序逐阶段补齐）：

- **导入**：粘贴分享链接（`vless://`、`vmess://`、`trojan://`、`ss://`，每行一条）导入节点。
  转换由 libXray 的 `convertShareLinksToXrayJson` 完成，与 Android 版使用同一份代码；
  重复链接会被跳过并在提示中报告。`vmess://` 的 mKCP（`net: "kcp"`）传输由打过补丁的
  libXray 映射为当前 xray-core 要求的 `finalmask.udp`（`mkcp-legacy`）伪装，旧的
  `kcpSettings.header` / `seed` 写法不再使用（见下文「重新编译原生库」）。
- **订阅**：「订阅」页签可添加订阅（名称可留空，默认取 URL 主机名；地址限 http/https）、
  拉取并解析订阅内容（Base64 编码列表或纯分享链接）、查看最近更新时间 / 节点数 /
  流量与到期信息（`subscription-userinfo`）、一键更新、删除订阅（连同其节点）。
  更新时按分享链接对账：未变化的节点保留原 GUID 与选中状态，只增删有变化的节点。
  拉取失败（HTTP 错误、超时、空内容等）保留订阅并显示原因。
  订阅页签提供「全部更新」批量刷新所有订阅（并发执行，完成后汇总成功 / 失败数），
  每张订阅卡支持重命名（只改显示名称，不改 URL 与节点）。
- **节点管理**：按分组（全部 / 手动导入 / 各订阅）筛选；按名称或地址搜索；
  按默认、名称、延迟排序；经 libXray 在后台线程真实测速并显示毫秒数或「超时」；
  节点 ⋯ 菜单支持测速、重命名、复制分享链接、删除（带确认）。
- **节点列表**支持选中；全部状态保存在 ArkData preferences（`v2rayng_store`）中，
  以稳定的节点 GUID / 分组 ID / 订阅 ID 作为键；旧版单列表数据自动迁移到「手动导入」分组。
- **VPN**：通过 `VpnExtensionAbility` 连接 / 断开；流量计数与运行日志显示在同一页面。
- **路由与代理设置**（「设置」页签）：
  - 连接模式：**VPN 模式（全流量）** 或 **仅代理（SOCKS5）**（不创建系统 VPN 通道，
    只在本机 `127.0.0.1:10808` 提供 SOCKS5 入口）。
  - **自定义路由规则**最多 100 条，按列表从上到下优先匹配，类型为域名（含子域名）、
    IP / CIDR 或关键词（正则 `.*关键词.*` 匹配域名），动作可选代理 / 直连 / 拦截；
    未命中时走当前节点，随后是「绕过局域网与私有地址」的内置直连规则
    （10/8、172.16/12、192.168/16、127/8、169.254/16、100.64/10、224/4）。
  - 域名解析策略：`AsIs` / `IPIfNonMatch` / `IPOnDemand`。
  - DNS 服务器（IPv4 / IPv6，默认 `1.1.1.1`）：下发给系统 VPN 的 `dnsAddresses`，
    同时作为 Xray 内置 DNS 的上游。
  - 域名嗅探（默认开）及「仅用于路由（routeOnly）」；MUX 多路复用（默认关）与并发数
    （1–1024，默认 8）。
  - TUN MTU（576–1500，默认 1500；仅代理模式下不生效）。
  - 分应用代理：关闭 / 排除以下应用 / 仅代理以下应用；按包名填写（每行或逗号、空格分隔，
    去重、最多 255 个，应用自身始终排除），校验不通过的输入会提示且不写入。
  - 「保存设置」后写入 preferences 并立即用于下一次连接；「恢复默认」只重置表单，需再点
    「保存设置」才生效。修改设置不影响已保存的节点、分组与订阅。
- **导入与导出**：导入面板可从剪贴板粘贴；节点页「导出节点链接」把所有节点复制为分享链接
  （每行一条）；「备份到剪贴板」把节点、订阅与全部设置序列化为带版本号的 JSON，
  「从剪贴板恢复备份」校验后弹出确认框，确认后整体恢复（节点、订阅、选中状态、设置）。
  非备份内容、损坏 JSON、版本号不支持均会被拒绝并提示原因。读取剪贴板需要
  `ohos.permission.READ_PASTEBOARD`（`user_grant`，首次读取时向系统申请；拒绝后提示用户到
  系统设置中放开「剪贴板」权限）。
- **外观**：外观主题可选跟随系统 / 浅色 / 深色，选中即预览，保存后持久化；跟随系统时监听
  系统深浅色变化实时切换。所有界面颜色来自统一色板（浅色 / 深色两套）。

## 目录结构

| 路径 | 职责 |
| --- | --- |
| `entry/src/main/ets/pages/Index.ets` | ArkUI 主页面：状态卡片、节点页签（分组 / 搜索 / 排序 / 列表 / 更多菜单）、订阅页签、日志页签、设置页签（外观 / 连接模式 / 路由 / 嗅探 / MUX / MTU / 分应用 / 剪贴板导入导出与备份）、导入面板与各对话框 |
| `entry/src/main/ets/core/Profiles.ets` | 分享链接导入与导出（分享链接）、运行时 Xray 配置生成（含自定义路由、DNS、嗅探、MUX）、节点分组辅助 |
| `entry/src/main/ets/core/Settings.ets` | 设置模型 `AppSettings`、默认值、表单与持久化校验、错误输入归一化（无效规则 / 包名被丢弃，缺省值回退） |
| `entry/src/main/ets/core/Theme.ets` | 浅色 / 深色色板与主题解析（跟随系统时按系统深浅色选择） |
| `entry/src/main/ets/core/Backup.ets` | 备份 JSON 的生成与解析校验（应用标识、版本号、节点 / 订阅 / 设置结构校验） |
| `entry/src/main/ets/core/Subscriptions.ets` | 订阅模型：HTTP 拉取、内容解析（Base64 / 纯链接）、`subscription-userinfo` 解析、节点对账（保留未变节点 GUID） |
| `entry/src/main/ets/core/DelayTest.ets` | 延迟测速：并发限流的 ping 调度、总超时控制、结果汇总 |
| `entry/src/main/ets/core/PingTask.ets` | 在 taskpool 线程中调用原生测速的入口（避免阻塞 UI 线程） |
| `entry/src/main/ets/core/Store.ets` | 节点、分组、订阅、选中状态与设置的持久化（preferences）及旧数据迁移 |
| `entry/src/main/ets/core/FileStore.ets` | 与 VPN 扩展交换的状态 / 日志文件 |
| `entry/src/main/ets/core/VpnConfigBuilder.ets` | HarmonyOS `VpnConfig`（TUN 地址、路由、DNS、MTU、按模式下发的分应用 `trustedApplications` / `blockedApplications`） |
| `entry/src/main/ets/core/VpnShared.ets` | 两个进程共享的常量与状态类型 |
| `entry/src/main/ets/core/Native.ets` | N-API 桥的 ArkTS 封装 |
| `entry/src/main/ets/vpnextension/V2rayVpnAbility.ets` | VPN 扩展：解析设置，VPN 模式下创建 TUN、启动 Xray 与 tun2socks；仅代理模式下只启动 Xray 的 SOCKS5 入口；发布状态与日志 |
| `entry/src/main/cpp/napi_bridge.cpp` | N-API 模块 `entry`：调用 libXray、控制 tun2socks |
| `entry/src/main/cpp/tun2socks_adapter/` | Go c-shared 适配层：TUN fd → gVisor netstack → Xray SOCKS5 入站 |
| `entry/src/main/cpp/prebuilt/arm64-v8a/` | 预编译的 arm64 版 `libxray.so` 与 `libtun2socks.so` |
| `entry/src/main/cpp/prebuilt/x86_64/` | 预编译的 x86_64 版 `libxray.so` 与 `libtun2socks.so`（模拟器） |
| `scripts/` | 重新编译上述两个预编译库的脚本；`scripts/patches/` 存放 libXray 源码补丁 |

### 运行流程

1. `Index.ets` 调用 `vpnExtension.startVpnExtensionAbility`，传入 `command=start`、
   按当前设置生成的 Xray 出站配置（已去除 libXray 用作节点名元数据的 `sendThrough`，
   出站标签固定为 `proxy`，MUX 开启时附带 `mux` 段）、节点名称、MTU 与设置 JSON。
2. `V2rayVpnAbility` 解析设置后写入 `vpn_status.json`（`starting`）：
   - **VPN 模式**：通过 `vpnExtension.createVpnConnection` 创建 VPN TUN（自定义 DNS、
     MTU、分应用列表），用 `runXrayFromJson` 启动 Xray（SOCKS5 入站 `127.0.0.1:10808`，
     自定义路由规则在前、内置私网直连规则在后，出站依次为当前节点 `proxy`、`direct`、
     黑洞 `block`），然后在 TUN fd 上启动 tun2socks。
   - **仅代理模式**：不创建 VPN 连接与 tun2socks，只启动 Xray 并写入「仅代理模式：
     SOCKS5 已监听 127.0.0.1:10808」。
3. 扩展每秒刷新一次 `vpn_status.json` 中的字节计数；界面轮询该文件和 `vpn.log`。
4. 断开时发送 `command=stop`；扩展依次停止 tun2socks、停止 Xray、销毁 VPN 连接
   （仅代理模式没有 tun2socks 与 VPN 连接），清理完成后写入 `stopped`。

应用自身的 UID 位于 `blockedApplications` 中，因此 Xray 到代理服务器的出站连接会
绕过 TUN（等同于 Android 版排除自身）。被 TUN 排除的只有应用自身的流量；其他应用
的流量经 `0.0.0.0/0` 和 `::/0` 路由被捕获。

## 构建

前置条件：装有 HarmonyOS API 26 SDK 的 DevEco Studio。在 `harmony/` 目录下执行：

```powershell
devecocli build --product default --modules entry --build-mode debug
# 或：hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug
```

产物：`entry/build/default/outputs/default/entry-default-unsigned.hap`
（约 99 MB，同时包含 `arm64-v8a` 与 `x86_64` 两套 `libentry.so`、`libxray.so`、
`libtun2socks.so` 以及 `ets/modules.abc`）。该构建未签名；未签名包可用 `hdc install`
直接装到模拟器，真机则需在 DevEco Studio（或 `build-profile.json5`）中配置签名。

## 重新编译原生库

`.so` 文件已提交到仓库，因此不装 Go 工具链也能构建应用。如需在 Windows 上重新编译，
需要：

- 位于 `<toolchain>\ohos-go` 的 **ohos-go** 工具链（Go 1.26.5，支持
  `GOOS=openharmony`，`GOARCH=arm64` 或 `amd64`；需用更新的宿主 Go 引导生成）
- `<toolchain>` 下的 `ohos-clang.bat` / `ohos-clangxx.bat`（arm64）与
  `ohos-clang-x86_64.bat` / `ohos-clangxx-x86_64.bat`（x86_64），内部调用
  OpenHarmony NDK 的 `clang++ --target=aarch64-linux-ohos --sysroot=... -D__MUSL__`
  （x86_64 对应 `--target=x86_64-linux-ohos`）
- 位于 `<toolchain>\libXray` 的 libXray 源码树（tag `v26.7.28`）

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-libxray.ps1 -Toolchain D:\HarmonyOS\toolchains
powershell -ExecutionPolicy Bypass -File scripts\build-tun2socks.ps1 -Toolchain D:\HarmonyOS\toolchains
# x86_64（模拟器）
powershell -ExecutionPolicy Bypass -File scripts\build-libxray.ps1 -Toolchain D:\HarmonyOS\toolchains -Abi x86_64
powershell -ExecutionPolicy Bypass -File scripts\build-tun2socks.ps1 -Toolchain D:\HarmonyOS\toolchains -Abi x86_64
```

两个脚本通过 `-Abi`（`arm64-v8a`，默认；或 `x86_64`）选择目标，分别输出到
`entry/src/main/cpp/prebuilt/<Abi>/`。

说明：

- `libtun2socks.so` 由 `tun2socks_adapter`（xjasonlyu/tun2socks v2.6.0 + gVisor）
  编译而来。HarmonyOS 的 VPN fd 不接受 `Fstat`，会破坏 gVisor 的 socket 检测，因此
  `build-tun2socks.ps1` 会在 gVisor 副本（`<toolchain>\work` 下）中修改 `isSocketFD`，
  强制走通用的 `Readv` 分发路径，并在结束后删除 `go.mod` 中临时的 `replace` 指令。
- `libxray.so` 使用 `CGO_CFLAGS=-O2 -ftls-model=global-dynamic` 编译，并以
  `-checklinkname=0` 链接；生成的库导出 `CGoInvoke` 和 `CGoFree`，供
  `napi_bridge.cpp` 调用。
- **mKCP 补丁**：xray-core 已移除 `kcpSettings.header` 与 `kcpSettings.seed`，改用
  `finalmask.udp` 中的 `mkcp-legacy`（`header` 取 `dns/dtls/srtp/utp/wechat/wireguard`，
  `value` 为 `aes128gcm` 密码；数组第一项为最内层）。上游 libXray `v26.7.28` 仍写入旧字段，
  导致所有 `net: "kcp"` 的节点在校验时报
  `mkcp header & seed are removed, use finalmask/udp header-* & mkcp-original & mkcp-aes128gcm instead`。
  编译前在 libXray 源码根目录应用 `scripts/patches/libxray-v26.7.28-mkcp-finalmask.patch`
  （`git apply` 或 `patch -p1`），仓库中已提交的 `libxray.so` 已包含该修复。
- 调研阶段 libXray 的 `testXray` CGo 入口在 HarmonyOS 上会崩溃，因此应用直接用
  `runXrayFromJson` 启动 Xray，并上报其 `error` 字段。

## 已知限制

- **模拟器（HarmonyOS 7.0.0 / API 26，x86_64）已验证**：未签名 HAP 安装与启动、
  节点导入（`convertShareLinksToXrayJson`）、订阅与节点管理、重启后持久化、原生库加载与调用
  （界面显示 `Xray 26.7.28`），设置页全部字段的编辑 / 校验 / 保存 / 重启保留，以及
  「仅代理」模式下经扩展直启后 Xray 按保存的设置（路由规则、DNS、嗅探 routeOnly、MUX、
  分应用排除列表）实际监听 `127.0.0.1:10808` 并通过 SOCKS5 探测。
- **模拟器无法建立 VPN 隧道**：华为 `Network Kit` 文档写明“模拟器不支持 VPN 功能”，
  开发者论坛答复也确认当前模拟器不支持 VPN 开发。实测点击连接时系统尝试拉起
  `com.huawei.hmos.vpndialog` 但镜像中不存在该包；绕过界面直接启动扩展时
  `vpnConnection.create()` 抛出 `Non-system applications use system APIs`（202）。
  因此 Xray/tun2socks 数据面、路由与稳定性**尚未在真机上验证**，需在真机上复测。
- 模拟器上只有 x86_64 一套 ABI 被实际执行；`arm64-v8a` 库仅验证了随包构建。
- VPN 接口以全隧道默认路由捕获 IPv4 与 IPv6；分应用通过 `blockedApplications`
  （排除列表）或 `trustedApplications`（仅代理列表）交由系统 VPN 接口按 UID 过滤。
  VPN 模式下私有 IPv4 流量由 Xray 内置直连规则放行，该规则可在设置中关闭。
- IPv6 默认路由使用空网关并设置 `isDefaultRoute: false`，这是参考 Hey 客户端做法得到
  的变通方案；常规写法尚未在此处尝试。
- 导入依赖 libXray 的分享链接解析器。订阅不支持自定义 User-Agent / 自定义请求头，
  也不解析非标准格式的订阅（只识别 Base64 分享链接列表与纯链接列表）。
- 导入导出与备份只走剪贴板：未提供文件选择器导入 / 导出、二维码扫描或二维码生成；
  备份 JSON 大小受剪贴板能力限制，节点很多时可能无法复制。
- 导入去重按 `协议|地址|端口|outboundJson` 全等比较：libXray 两次解析同一分享链接得到的
  `outboundJson` 可能不完全一致，实测把导出的 7 条链接原样重新导入时新增 1 条、跳过 6 条；
  从剪贴板备份恢复则整体还原原 GUID，不受此影响。
- 测速对每个节点使用 libXray `ping`（5 秒超时），串行执行；模拟器上 203.0.113.0/24 的测试节点均返回「超时」，
  能拿到真实毫秒延迟的路径需在真机 / 可达节点上复测。
- 自定义规则只有域名 / IP-CIDR / 关键词三种匹配方式，不支持 GeoIP / GeoSite 规则集与
  按端口、协议、入站标签等条件的规则；规则只能在设置页整表保存，没有分组或启用开关。
- 分应用列表需手动填写应用包名，未提供已安装应用选择器；无法在模拟器上验证系统按包名过滤的实际效果。
- 仅代理模式在界面里同样通过 `startVpnExtensionAbility` 拉起扩展，模拟器上因缺少系统
  VPN 对话框仍无法从界面点击启动；已验证路径是用 `aa start` 直启扩展（见验证记录）。
- 仍未实现（后续阶段）：文件导入 / 导出与二维码、界面语言切换、日志级别与日志导出、
  GeoIP / GeoSite 数据文件管理。

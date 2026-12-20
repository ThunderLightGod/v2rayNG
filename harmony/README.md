# v2rayNG for HarmonyOS NEXT

HarmonyOS NEXT (API 26, ArkTS / ArkUI, Stage model) port of v2rayNG. The UI is a
native ArkTS implementation; the data plane reuses the same Xray core as the
Android app, compiled for OpenHarmony arm64.

## Features (MVP)

- Import servers by pasting share links (`vless://`, `vmess://`, `trojan://`,
  `ss://`, one per line). Conversion is done by libXray's
  `convertShareLinksToXrayJson`, the same code the Android app uses.
- Server list with selection and deletion; state is stored in ArkData
  preferences (`v2rayng_store`), keyed by stable server GUIDs.
- Connect / disconnect through a `VpnExtensionAbility`; traffic counters and
  runtime logs are shown on the same page.

## Layout

| Path | Responsibility |
| --- | --- |
| `entry/src/main/ets/pages/Index.ets` | Main ArkUI page: status card, server list, import panel, logs |
| `entry/src/main/ets/core/Profiles.ets` | Share-link import, runtime Xray config generation |
| `entry/src/main/ets/core/Store.ets` | Persistence of servers and selection (preferences) |
| `entry/src/main/ets/core/FileStore.ets` | Status / log files exchanged with the VPN extension |
| `entry/src/main/ets/core/VpnConfigBuilder.ets` | HarmonyOS `VpnConfig` (TUN addresses, routes, DNS, MTU) |
| `entry/src/main/ets/core/VpnShared.ets` | Constants and status types shared by both processes |
| `entry/src/main/ets/core/Native.ets` | ArkTS wrapper around the N-API bridge |
| `entry/src/main/ets/vpnextension/V2rayVpnAbility.ets` | VPN extension: creates the TUN, starts Xray and tun2socks, publishes status |
| `entry/src/main/cpp/napi_bridge.cpp` | N-API module `entry`: invokes libXray, controls tun2socks |
| `entry/src/main/cpp/tun2socks_adapter/` | Go c-shared adapter: TUN fd → gVisor netstack → Xray SOCKS5 inbound |
| `entry/src/main/cpp/prebuilt/arm64-v8a/` | Prebuilt `libxray.so` and `libtun2socks.so` |
| `scripts/` | Scripts that rebuild the two prebuilt libraries |

### Runtime flow

1. `Index.ets` calls `vpnExtension.startVpnExtensionAbility` with
   `command=start`, the serialized Xray outbound and the profile name.
2. `V2rayVpnAbility` creates the VPN TUN with `vpnExtension.createVpnConnection`,
   writes `vpn_status.json` (`starting`), starts Xray with `runXrayFromJson`
   (SOCKS5 inbound on `127.0.0.1:10808`, direct rule for private IPv4, outbound
   tag `proxy`), then starts tun2socks on the TUN fd.
3. Every second the extension refreshes `vpn_status.json` with byte counters;
   the UI polls that file and `vpn.log`.
4. Disconnect sends `command=stop`; the extension stops tun2socks, stops Xray,
   destroys the VPN connection and writes `stopped`.

The app's own UID is in `blockedApplications`, so Xray's outbound connections to
the proxy server bypass the TUN (equivalent to the Android app excluding
itself). Only the app's traffic is blocked from the TUN; traffic from other apps
is captured through `0.0.0.0/0` and `::/0` routes.

## Build

Requirements: DevEco Studio with the HarmonyOS API 26 SDK. From `harmony/`:

```powershell
devecocli build --product default --modules entry --build-mode debug
# or: hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug
```

Output: `entry/build/default/outputs/default/entry-default-unsigned.hap`
(contains `libentry.so`, `libxray.so`, `libtun2socks.so` for `arm64-v8a` and
`ets/modules.abc`). The build is unsigned; configure a signing profile in
DevEco Studio (or `build-profile.json5`) to install on a device.

## Rebuilding the native libraries

The `.so` files are committed so the app builds without a Go toolchain. To
rebuild them on Windows you need:

- an **ohos-go** toolchain at `<toolchain>\ohos-go` (Go 1.26.5 with
  `GOOS=openharmony GOARCH=arm64` support; bootstrapped with a newer host Go)
- `ohos-clang.bat` / `ohos-clangxx.bat` in `<toolchain>` that invoke the
  OpenHarmony NDK `clang++ --target=aarch64-linux-ohos --sysroot=... -D__MUSL__`
- the libXray source tree (tag `v26.7.28`) at `<toolchain>\libXray`

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build-libxray.ps1 -Toolchain D:\HarmonyOS\toolchains
powershell -ExecutionPolicy Bypass -File scripts\build-tun2socks.ps1 -Toolchain D:\HarmonyOS\toolchains
```

Both scripts write to `entry/src/main/cpp/prebuilt/arm64-v8a/`.

Notes:

- `libtun2socks.so` is built from `tun2socks_adapter` (xjasonlyu/tun2socks
  v2.6.0 + gVisor). HarmonyOS VPN fds reject `Fstat`, which breaks gVisor's
  socket detection, so `build-tun2socks.ps1` patches `isSocketFD` in a copy of
  gVisor (under `<toolchain>\work`) to force the generic `Readv` dispatcher and
  removes the temporary `replace` directive from `go.mod` afterwards.
- `libxray.so` uses `CGO_CFLAGS=-O2 -ftls-model=global-dynamic` and is linked
  with `-checklinkname=0`; the resulting library exports `CGoInvoke` and
  `CGoFree` used by `napi_bridge.cpp`.
- libXray's `testXray` CGo entry crashed on HarmonyOS during research, so the
  app starts Xray directly with `runXrayFromJson` and reports its `error` field.

## Known limitations

- Only verified by a successful HAP build. Installation, VPN permission flow,
  routing and stability on a real HarmonyOS device have **not** been tested yet
  (no device or emulator was available during development).
- The VPN interface always captures IPv4 and IPv6 with full-tunnel default
  routes; per-app VPN is not implemented. Private IPv4 traffic is routed direct
  by Xray rules; the direct rule list cannot be edited from the UI yet.
- The IPv6 default route uses an empty gateway with `isDefaultRoute: false`, a
  workaround observed in the Hey client; the ordinary form was not tried here.
- `arm64-v8a` only.
- Import relies on libXray's share-link parser; subscription URLs and per-profile
  editing are not implemented.

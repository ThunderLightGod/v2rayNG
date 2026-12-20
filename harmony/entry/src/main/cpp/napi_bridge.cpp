// NAPI bridge for v2rayNG HarmonyOS.
//
// Loads the prebuilt Go shared libraries lazily and exposes a small, plain
// JSON-in/JSON-out surface to ArkTS:
//   - invoke(method, payloadJson): calls libXray's CGoInvoke with the
//     {apiVersion:1, method, payload} envelope and returns the raw response.
//   - tunStart(fd, socksHost, socksPort, mtu) / tunStop(): control the
//     tun2socks engine that bridges the HarmonyOS VPN TUN fd to Xray's SOCKS
//     inbound.
//   - tunUpload() / tunDownload(): traffic counters in bytes.
//
// The tun2socks adapter is adapted from the GPL-3.0 HarmonyOS client "Hey"
// (popsiclelmlm/Hey); see tun2socks_adapter/main.go for details and the
// required gVisor fdbased workaround.

#include "napi/native_api.h"

#include <atomic>
#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <hilog/log.h>
#include <mutex>
#include <string>

namespace {

constexpr unsigned int LOG_DOMAIN_ID = 0x0001;
constexpr const char* LOG_TAG_NAME = "V2RayNG";

using CGoInvokeFunc = char* (*)(char*);
using CGoFreeFunc = void (*)(char*);
using TunStartFunc = int (*)(int, char*, int, int);
using TunStopFunc = void (*)();
using TunStatsFunc = int64_t (*)();

std::mutex g_libMutex;
void* g_xrayHandle = nullptr;
CGoInvokeFunc g_cgoInvoke = nullptr;
CGoFreeFunc g_cgoFree = nullptr;
void* g_tunHandle = nullptr;
TunStartFunc g_tunStart = nullptr;
TunStopFunc g_tunStop = nullptr;
TunStatsFunc g_tunUpload = nullptr;
TunStatsFunc g_tunDownload = nullptr;
std::atomic_bool g_tunStarted(false);

void LogInfo(const std::string& message)
{
    OH_LOG_Print(LOG_APP, LOG_INFO, LOG_DOMAIN_ID, LOG_TAG_NAME, "%{public}s", message.c_str());
}

void LogError(const std::string& message)
{
    OH_LOG_Print(LOG_APP, LOG_ERROR, LOG_DOMAIN_ID, LOG_TAG_NAME, "%{public}s", message.c_str());
}

std::string NativeLibDir()
{
    Dl_info info;
    if (dladdr(reinterpret_cast<void*>(&NativeLibDir), &info) != 0 && info.dli_fname != nullptr) {
        std::string path(info.dli_fname);
        size_t slash = path.find_last_of('/');
        if (slash != std::string::npos && slash != 0) {
            return path.substr(0, slash);
        }
    }
    return ".";
}

std::string ExecPath(const std::string& name)
{
    return NativeLibDir() + "/" + name;
}

bool EnsureXrayLoaded(std::string& error)
{
    if (g_cgoInvoke != nullptr && g_cgoFree != nullptr) {
        return true;
    }
    std::string path = ExecPath("libxray.so");
    g_xrayHandle = dlopen(path.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (g_xrayHandle == nullptr) {
        const char* dlError = dlerror();
        error = "dlopen(" + path + ") failed: " + (dlError != nullptr ? dlError : "unknown");
        return false;
    }
    g_cgoInvoke = reinterpret_cast<CGoInvokeFunc>(dlsym(g_xrayHandle, "CGoInvoke"));
    g_cgoFree = reinterpret_cast<CGoFreeFunc>(dlsym(g_xrayHandle, "CGoFree"));
    if (g_cgoInvoke == nullptr || g_cgoFree == nullptr) {
        error = "libxray.so is missing CGoInvoke/CGoFree";
        return false;
    }
    return true;
}

bool EnsureTunLoaded(std::string& error)
{
    if (g_tunStart != nullptr && g_tunStop != nullptr) {
        return true;
    }
    std::string path = ExecPath("libtun2socks.so");
    g_tunHandle = dlopen(path.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (g_tunHandle == nullptr) {
        const char* dlError = dlerror();
        error = "dlopen(" + path + ") failed: " + (dlError != nullptr ? dlError : "unknown");
        return false;
    }
    g_tunStart = reinterpret_cast<TunStartFunc>(dlsym(g_tunHandle, "V2RayNGTunStart"));
    g_tunStop = reinterpret_cast<TunStopFunc>(dlsym(g_tunHandle, "V2RayNGTunStop"));
    g_tunUpload = reinterpret_cast<TunStatsFunc>(dlsym(g_tunHandle, "V2RayNGTunUpload"));
    g_tunDownload = reinterpret_cast<TunStatsFunc>(dlsym(g_tunHandle, "V2RayNGTunDownload"));
    if (g_tunStart == nullptr || g_tunStop == nullptr) {
        error = "libtun2socks.so is missing V2RayNGTunStart/V2RayNGTunStop";
        return false;
    }
    return true;
}

std::string GetString(napi_env env, napi_value value)
{
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) {
        return std::string();
    }
    std::string result(length, '\0');
    size_t copied = 0;
    napi_get_value_string_utf8(env, value, &result[0], length + 1, &copied);
    result.resize(copied);
    return result;
}

napi_value MakeString(napi_env env, const std::string& text)
{
    napi_value result = nullptr;
    napi_create_string_utf8(env, text.c_str(), text.size(), &result);
    return result;
}

std::string JsonEscape(const std::string& input)
{
    std::string out;
    out.reserve(input.size() + 8);
    for (char c : input) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (static_cast<unsigned char>(c) < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", static_cast<unsigned char>(c));
                    out += buf;
                } else {
                    out += c;
                }
        }
    }
    return out;
}

napi_value Invoke(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 2) {
        return MakeString(env, "{\"success\":false,\"error\":\"invoke expects (method, payloadJson)\"}");
    }
    std::string method = GetString(env, args[0]);
    std::string payload = GetString(env, args[1]);
    if (method.empty()) {
        return MakeString(env, "{\"success\":false,\"error\":\"empty method\"}");
    }
    if (payload.empty()) {
        payload = "{}";
    }

    std::lock_guard<std::mutex> lock(g_libMutex);
    std::string loadError;
    if (!EnsureXrayLoaded(loadError)) {
        LogError(loadError);
        return MakeString(env, "{\"success\":false,\"error\":\"" + JsonEscape(loadError) + "\"}");
    }

    std::string request = "{\"apiVersion\":1,\"method\":\"" + JsonEscape(method) + "\",\"payload\":" + payload + "}";
    char* raw = g_cgoInvoke(const_cast<char*>(request.data()));
    if (raw == nullptr) {
        return MakeString(env, "{\"success\":false,\"error\":\"native invoke returned null\"}");
    }
    std::string response(raw);
    g_cgoFree(raw);
    return MakeString(env, response);
}

napi_value TunStart(napi_env env, napi_callback_info info)
{
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc < 4) {
        return MakeString(env, "{\"success\":false,\"error\":\"tunStart expects (fd, host, port, mtu)\"}");
    }
    int32_t fd = -1;
    int32_t port = 0;
    int32_t mtu = 0;
    napi_get_value_int32(env, args[0], &fd);
    std::string host = GetString(env, args[1]);
    napi_get_value_int32(env, args[2], &port);
    napi_get_value_int32(env, args[3], &mtu);

    std::lock_guard<std::mutex> lock(g_libMutex);
    std::string loadError;
    if (!EnsureTunLoaded(loadError)) {
        LogError(loadError);
        return MakeString(env, "{\"success\":false,\"error\":\"" + JsonEscape(loadError) + "\"}");
    }
    if (g_tunStarted.load()) {
        return MakeString(env, "{\"success\":true,\"data\":{\"alreadyRunning\":true}}");
    }
    char* hostPtr = const_cast<char*>(host.c_str());
    int rc = g_tunStart(fd, hostPtr, port, mtu);
    if (rc != 0) {
        return MakeString(env, "{\"success\":false,\"error\":\"V2RayNGTunStart failed\"}");
    }
    g_tunStarted.store(true);
    return MakeString(env, "{\"success\":true,\"data\":{\"started\":true}}");
}

napi_value TunStop(napi_env env, napi_callback_info info)
{
    std::lock_guard<std::mutex> lock(g_libMutex);
    if (g_tunStop != nullptr && g_tunStarted.exchange(false)) {
        g_tunStop();
    }
    return MakeString(env, "{\"success\":true}");
}

napi_value TunUpload(napi_env env, napi_callback_info info)
{
    if (g_tunUpload == nullptr) {
        return MakeString(env, "0");
    }
    return MakeString(env, std::to_string(static_cast<long long>(g_tunUpload())));
}

napi_value TunDownload(napi_env env, napi_callback_info info)
{
    if (g_tunDownload == nullptr) {
        return MakeString(env, "0");
    }
    return MakeString(env, std::to_string(static_cast<long long>(g_tunDownload())));
}

napi_value TunRunning(napi_env env, napi_callback_info info)
{
    return MakeString(env, g_tunStarted.load() ? "true" : "false");
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        {"invoke", nullptr, Invoke, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tunStart", nullptr, TunStart, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tunStop", nullptr, TunStop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tunUpload", nullptr, TunUpload, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tunDownload", nullptr, TunDownload, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"tunRunning", nullptr, TunRunning, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    LogInfo("NAPI bridge initialized");
    return exports;
}

static napi_module v2rayngModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = ((void*)0),
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterV2RayNGModule(void)
{
    napi_module_register(&v2rayngModule);
}

} // namespace

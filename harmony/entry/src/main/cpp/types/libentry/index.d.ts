/**
 * Native bridge exposed by libentry.so (see cpp/napi_bridge.cpp).
 *
 * All methods return plain JSON strings so the ArkTS layer does not depend on
 * any generated NAPI wrapper types.
 */
declare namespace nativeBridge {
  /** Calls libXray's CGoInvoke({apiVersion:1, method, payload}) and returns the raw JSON response. */
  function invoke(method: string, payloadJson: string): string;

  /** Starts the tun2socks engine on the given TUN fd. Returns {"success":true,...} or an error JSON. */
  function tunStart(fd: number, socksHost: string, socksPort: number, mtu: number): string;

  /** Stops the tun2socks engine if it is running. */
  function tunStop(): string;

  /** Bytes uploaded through the TUN since the engine started (as a decimal string). */
  function tunUpload(): string;

  /** Bytes downloaded through the TUN since the engine started (as a decimal string). */
  function tunDownload(): string;

  /** "true" when the tun2socks engine is running. */
  function tunRunning(): string;
}

export default nativeBridge;

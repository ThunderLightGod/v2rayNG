/*
 * Thin ArkTS wrapper around the NAPI bridge (libentry.so), which in turn loads
 * the bundled libxray.so and libtun2socks.so.
 */
import nativeBridge from 'libentry.so';

export interface NativeResponse<T> {
  success: boolean;
  data?: T;
  error?: string;
}

export interface XrayVersionData {
  version?: string;
}

export interface XrayStateData {
  running?: boolean;
}

const EMPTY_RESPONSE_PREFIX: string = '原生桥返回了无法解析的数据: ';

function invokeNative<T>(method: string, payloadJson: string): NativeResponse<T> {
  const raw: string = nativeBridge.invoke(method, payloadJson);
  try {
    const parsed: NativeResponse<T> = JSON.parse(raw) as NativeResponse<T>;
    if (parsed === null || parsed === undefined) {
      return { success: false, error: EMPTY_RESPONSE_PREFIX + raw.substring(0, 160) };
    }
    return parsed;
  } catch (err) {
    return { success: false, error: EMPTY_RESPONSE_PREFIX + raw.substring(0, 160) };
  }
}

export function getXrayVersion(): string {
  const response: NativeResponse<XrayVersionData> = invokeNative<XrayVersionData>('xrayVersion', '{}');
  if (!response.success || response.data === undefined || response.data.version === undefined) {
    return '';
  }
  return response.data.version;
}

export function isXrayRunning(): boolean {
  const response: NativeResponse<XrayStateData> = invokeNative<XrayStateData>('getXrayState', '{}');
  if (!response.success || response.data === undefined) {
    return false;
  }
  return response.data.running === true;
}

export function stopNativeXray(): NativeResponse<Object> {
  return invokeNative<Object>('stopXray', '{}');
}

export interface TunStartResponse {
  success: boolean;
  error?: string;
}

export function startNativeTun(fd: number, socksPort: number, mtu: number): TunStartResponse {
  const raw: string = nativeBridge.tunStart(fd, '127.0.0.1', socksPort, mtu);
  try {
    const parsed: TunStartResponse = JSON.parse(raw) as TunStartResponse;
    if (parsed !== null && parsed !== undefined) {
      return parsed;
    }
  } catch (err) {
    // fall through
  }
  return { success: false, error: raw.substring(0, 160) };
}

export function stopNativeTun(): void {
  nativeBridge.tunStop();
}

export function tunUploadBytes(): number {
  const value: number = Number(nativeBridge.tunUpload());
  return Number.isFinite(value) ? value : 0;
}

export function tunDownloadBytes(): number {
  const value: number = Number(nativeBridge.tunDownload());
  return Number.isFinite(value) ? value : 0;
}

export function isNativeTunRunning(): boolean {
  return nativeBridge.tunRunning() === 'true';
}

export { invokeNative };

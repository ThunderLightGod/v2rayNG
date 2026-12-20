/*
 * TaskPool entry point for libXray calls that block (real-delay test starts a
 * temporary Xray instance and performs an HTTP request). Running them off the
 * UI thread keeps the interface responsive while the node is being measured.
 */
import nativeBridge from 'libentry.so';

@Concurrent
export function invokeXrayInTask(method: string, payloadJson: string): string {
  try {
    return nativeBridge.invoke(method, payloadJson);
  } catch (err) {
    return JSON.stringify({ success: false, error: String(err) });
  }
}

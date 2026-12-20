/*
 * Small file helpers for the VPN status / log files shared between the UI
 * process and the VPN extension process.
 */
import { fileIo as fs } from '@kit.CoreFileKit';
import {
  VPN_LOG_MAX_BYTES,
  VPN_STATUS_FILE,
  VpnStatus,
  defaultStatus
} from './VpnShared';

export function pathIn(dir: string, fileName: string): string {
  return `${dir}/${fileName}`;
}

export function writeTextFile(path: string, content: string): boolean {
  let file: fs.File | null = null;
  try {
    file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
    fs.writeSync(file.fd, content);
    return true;
  } catch (err) {
    return false;
  } finally {
    if (file !== null) {
      try {
        fs.closeSync(file);
      } catch (err) {
        // ignore close failures
      }
    }
  }
}

export function appendTextFile(path: string, text: string): boolean {
  let file: fs.File | null = null;
  try {
    const content: string = text.endsWith('\n') ? text : text + '\n';
    file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.APPEND | fs.OpenMode.WRITE_ONLY);
    fs.writeSync(file.fd, content);
    return true;
  } catch (err) {
    return false;
  } finally {
    if (file !== null) {
      try {
        fs.closeSync(file);
      } catch (err) {
        // ignore close failures
      }
    }
  }
}

export function readTextFile(path: string): string {
  try {
    if (!fs.accessSync(path)) {
      return '';
    }
    return fs.readTextSync(path);
  } catch (err) {
    return '';
  }
}

export function truncateIfLarge(path: string): void {
  try {
    if (!fs.accessSync(path)) {
      return;
    }
    const size: number = fs.statSync(path).size;
    if (size <= VPN_LOG_MAX_BYTES) {
      return;
    }
    const file: fs.File = fs.openSync(path, fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
    fs.closeSync(file);
  } catch (err) {
    // best-effort log rotation
  }
}

export function readVpnStatus(filesDir: string): VpnStatus {
  const raw: string = readTextFile(pathIn(filesDir, VPN_STATUS_FILE));
  if (raw.length === 0) {
    return defaultStatus();
  }
  try {
    const parsed: VpnStatus = JSON.parse(raw) as VpnStatus;
    if (parsed === null || parsed === undefined || parsed.state === undefined) {
      return defaultStatus();
    }
    return {
      state: parsed.state,
      message: parsed.message ?? '',
      profileName: parsed.profileName ?? '',
      uploadBytes: parsed.uploadBytes ?? 0,
      downloadBytes: parsed.downloadBytes ?? 0,
      updatedAt: parsed.updatedAt ?? 0
    };
  } catch (err) {
    return defaultStatus();
  }
}

export function writeVpnStatus(filesDir: string, status: VpnStatus): void {
  writeTextFile(pathIn(filesDir, VPN_STATUS_FILE), JSON.stringify(status));
}

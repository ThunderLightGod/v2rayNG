/*
 * Real-delay test for a single node, implemented with libXray's `ping` method
 * (libxray/xray/ping.go): a temporary Xray instance is started with a private
 * SOCKS inbound and only the node under test as outbound, then an HTTP HEAD
 * request is sent through it and timed. Results are expressed in milliseconds;
 * libXray reports failures as the sentinel values 10000 (error) and 11000
 * (timeout).
 */
import { taskpool } from '@kit.ArkTS';
import { invokeNative, NativeResponse } from './Native';
import { invokeXrayInTask } from './PingTask';
import { V2Profile, buildRuntimeOutbound } from './Profiles';
import { pathIn, writeTextFile } from './FileStore';

export interface DelayOutcome {
  ok: boolean;
  delayMs: number;
  error: string;
}

interface FreePortsData {
  ports?: number[];
}

interface WorkerPingData {
  delay?: number;
}

interface WorkerPingResponse {
  success?: boolean;
  data?: WorkerPingData;
  error?: string;
}

export const PING_DEFAULT_URL: string = 'https://www.gstatic.com/generate_204';
const PING_TIMEOUT_SECONDS: number = 5;
const DELAY_ERROR: number = 10000;
const DELAY_TIMEOUT: number = 11000;

export function buildPingConfig(profile: V2Profile, port: number): string {
  const inbound: string = '{"tag":"ping-socks","listen":"127.0.0.1","port":' + port +
    ',"protocol":"socks","settings":{"auth":"noauth","udp":false,"userLevel":0}}';
  return '{"log":{"loglevel":"warning"},"inbounds":[' + inbound + '],"outbounds":[' +
    buildRuntimeOutbound(profile) + ']}';
}

function failed(error: string): DelayOutcome {
  return { ok: false, delayMs: -1, error: error };
}

/**
 * Measures the real delay of one node. `filesDir` must be the application's
 * files directory, where the temporary ping configuration is written.
 */
export async function testProfileDelay(profile: V2Profile, filesDir: string,
  testUrl: string = PING_DEFAULT_URL): Promise<DelayOutcome> {
  if (profile.outboundJson.length === 0) {
    return failed('节点配置为空');
  }
  const ports: NativeResponse<FreePortsData> =
    invokeNative<FreePortsData>('getFreePorts', JSON.stringify({ count: 1 }));
  if (!ports.success || ports.data === undefined || ports.data.ports === undefined ||
    ports.data.ports.length === 0) {
    return failed('无法分配本地测速端口');
  }
  const port: number = ports.data.ports[0];
  const configPath: string = pathIn(filesDir, 'ping_' + profile.guid + '.json');
  if (!writeTextFile(configPath, buildPingConfig(profile, port))) {
    return failed('无法写入测速配置');
  }
  const url: string = testUrl.trim().length > 0 ? testUrl.trim() : PING_DEFAULT_URL;
  const payload: string = JSON.stringify({
    configPath: configPath,
    timeout: PING_TIMEOUT_SECONDS,
    url: url,
    proxy: 'socks5://127.0.0.1:' + port
  });
  let raw: string = '';
  try {
    const task: taskpool.Task = new taskpool.Task(invokeXrayInTask, 'ping', payload);
    raw = await taskpool.execute(task) as string;
  } catch (error) {
    return failed('测速任务执行失败: ' + String(error).substring(0, 120));
  }
  let parsed: WorkerPingResponse | null = null;
  try {
    parsed = JSON.parse(raw) as WorkerPingResponse;
  } catch (err) {
    return failed('测速返回无法解析');
  }
  if (parsed === null || parsed === undefined) {
    return failed('测速返回为空');
  }
  const delay: number = parsed.data?.delay ?? -1;
  if (parsed.success === true && delay >= 0 && delay < DELAY_ERROR) {
    return { ok: true, delayMs: delay, error: '' };
  }
  if (delay === DELAY_TIMEOUT) {
    return failed('超时');
  }
  if (delay === DELAY_ERROR) {
    return failed('连接失败');
  }
  return failed(parsed.error !== undefined && parsed.error.length > 0 ? parsed.error : '测速失败');
}

/** Formats a stored delay value for display in the node list. */
export function formatDelay(delayMs: number): string {
  if (delayMs < 0) {
    return '';
  }
  return `${delayMs} ms`;
}

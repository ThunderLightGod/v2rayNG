/*
 * Subscription model, remote fetching (HTTP via Network Kit) and reconciliation
 * of the nodes a subscription provides with the nodes already stored.
 */
import { http } from '@kit.NetworkKit';
import {
  ImportOutcome,
  SubscriptionApply,
  V2Profile,
  applySubscriptionNodes,
  parseShareText
} from './Profiles';

export class V2Subscription {
  id: string = '';
  name: string = '';
  url: string = '';
  /** Timestamp of the last successful update; 0 when never updated. */
  updatedAt: number = 0;
  /** Last update failure, cleared after a successful update. */
  lastError: string = '';
  /** Traffic counters reported by the `subscription-userinfo` header (bytes). */
  upload: number = 0;
  download: number = 0;
  total: number = 0;
  /** Expiry timestamp in milliseconds reported by the provider; 0 if unknown. */
  expire: number = 0;
}

export interface SubscriptionUserInfo {
  upload: number;
  download: number;
  total: number;
  expire: number;
}

export class FetchResult {
  ok: boolean = false;
  body: string = '';
  userInfo: SubscriptionUserInfo = { upload: 0, download: 0, total: 0, expire: 0 };
  error: string = '';
}

export class SubscriptionUpdateResult {
  ok: boolean = false;
  error: string = '';
  nodes: V2Profile[] = [];
  addedCount: number = 0;
  keptCount: number = 0;
  removedCount: number = 0;
  userInfo: SubscriptionUserInfo = { upload: 0, download: 0, total: 0, expire: 0 };
}

const USER_AGENT: string = 'v2rayNG/2.4.7 (HarmonyOS)';
const CONNECT_TIMEOUT_MS: number = 15000;
const READ_TIMEOUT_MS: number = 25000;

export function newSubscriptionId(): string {
  return 's' + Date.now().toString(36) + '-' + Math.random().toString(36).substring(2, 8);
}

export function isSupportedSubscriptionUrl(url: string): boolean {
  const lower: string = url.trim().toLowerCase();
  return lower.startsWith('https://') || lower.startsWith('http://');
}

/** Derives a readable default name from the subscription URL host. */
export function defaultSubscriptionName(url: string): string {
  const match: RegExpMatchArray | null = url.trim().match(/^[a-zA-Z]+:\/\/([^/:?#]+)/);
  return match !== null && match.length > 1 ? match[1] : '我的订阅';
}

/**
 * Parses the de-facto standard `subscription-userinfo` response header, e.g.
 * `upload=1234; download=5678; total=9012; expire=1767225600`.
 */
export function parseUserInfo(headerValue: string): SubscriptionUserInfo {
  const info: SubscriptionUserInfo = { upload: 0, download: 0, total: 0, expire: 0 };
  const parts: string[] = headerValue.split(';');
  for (let i = 0; i < parts.length; i++) {
    const pair: string[] = parts[i].split('=');
    if (pair.length !== 2) {
      continue;
    }
    const key: string = pair[0].trim().toLowerCase();
    const value: number = Number(pair[1].trim());
    if (!Number.isFinite(value) || value <= 0) {
      continue;
    }
    if (key === 'upload') {
      info.upload = value;
    } else if (key === 'download') {
      info.download = value;
    } else if (key === 'total') {
      info.total = value;
    } else if (key === 'expire') {
      info.expire = value * 1000;
    }
  }
  return info;
}

function headerValue(headers: Object | undefined, name: string): string {
  if (headers === undefined || headers === null) {
    return '';
  }
  try {
    const record: Record<string, Object> = headers as Record<string, Object>;
    const keys: string[] = Object.keys(record);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === name) {
        return record[keys[i]].toString();
      }
    }
  } catch (err) {
    // header map is optional
  }
  return '';
}

function describeError(error: Object): string {
  if (error === null || error === undefined) {
    return '未知错误';
  }
  try {
    const json: string = JSON.stringify(error);
    if (json !== undefined && json.length > 2) {
      return json.length > 160 ? json.substring(0, 160) : json;
    }
  } catch (err) {
    // fall through to toString
  }
  return error.toString();
}

/**
 * Downloads subscription content. HTTP (not HTTPS) URLs are accepted because
 * self-hosted panels are common, but callers should surface the risk.
 */
export async function fetchSubscription(url: string): Promise<FetchResult> {
  const result: FetchResult = new FetchResult();
  const trimmed: string = url.trim();
  if (!isSupportedSubscriptionUrl(trimmed)) {
    result.error = '订阅地址必须以 http:// 或 https:// 开头';
    return result;
  }
  const request: http.HttpRequest = http.createHttp();
  try {
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      header: { 'User-Agent': USER_AGENT, 'Accept': '*/*' },
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: CONNECT_TIMEOUT_MS,
      readTimeout: READ_TIMEOUT_MS,
      usingCache: false,
      usingProxy: false
    };
    const response: http.HttpResponse = await request.request(trimmed, options);
    if (response.responseCode !== 200) {
      result.error = `服务器返回 HTTP ${response.responseCode}`;
      return result;
    }
    let body: string = '';
    if (typeof response.result === 'string') {
      body = response.result;
    } else if (response.result !== undefined && response.result !== null) {
      body = JSON.stringify(response.result);
    }
    if (body.trim().length === 0) {
      result.error = '订阅内容为空';
      return result;
    }
    result.ok = true;
    result.body = body;
    result.userInfo = parseUserInfo(headerValue(response.header, 'subscription-userinfo'));
    return result;
  } catch (error) {
    result.error = describeError(error as Object);
    return result;
  } finally {
    request.destroy();
  }
}

/**
 * Downloads the subscription and reconciles its nodes. The caller is
 * responsible for persisting the returned node list and subscription metadata.
 */
export async function updateSubscription(subscription: V2Subscription,
  existingInGroup: V2Profile[]): Promise<SubscriptionUpdateResult> {
  const result: SubscriptionUpdateResult = new SubscriptionUpdateResult();
  const fetched: FetchResult = await fetchSubscription(subscription.url);
  if (!fetched.ok) {
    result.error = fetched.error;
    return result;
  }
  const parsed: ImportOutcome = parseShareText(fetched.body);
  if (parsed.added.length === 0) {
    result.error = parsed.errors.length > 0 ? `解析订阅失败: ${parsed.errors[0]}` : '订阅中没有可用节点';
    return result;
  }
  const applied: SubscriptionApply = applySubscriptionNodes(subscription.id, parsed.added, existingInGroup);
  result.ok = true;
  result.nodes = applied.nodes;
  result.addedCount = applied.addedCount;
  result.keptCount = applied.keptCount;
  result.removedCount = applied.removedCount;
  result.userInfo = fetched.userInfo;
  return result;
}

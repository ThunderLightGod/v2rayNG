/*
 * Server profile model, share-link import (through libXray) and runtime Xray
 * configuration generation.
 */
import { invokeNative, NativeResponse } from './Native';

export class V2Profile {
  guid: string = '';
  name: string = '';
  protocol: string = '';
  address: string = '';
  port: number = 0;
  /** Raw outbound JSON produced by libXray's ConvertShareLinksToXrayJson. */
  outboundJson: string = '';
  createdAt: number = 0;
}

interface EndpointShape {
  address?: string;
  port?: number;
}

interface SettingsShape {
  address?: string;
  port?: number;
  vnext?: EndpointShape[];
  servers?: EndpointShape[];
}

interface OutboundShape {
  protocol?: string;
  sendThrough?: string;
  tag?: string;
  settings?: SettingsShape;
}

interface ConvertedConfigShape {
  outbounds?: OutboundShape[];
}

export class ImportOutcome {
  added: V2Profile[] = [];
  duplicateCount: number = 0;
  errors: string[] = [];
}

const INVALID_PROTOCOLS: string[] = ['freedom', 'blackhole', 'dns', 'loopback'];

function convertOnce(text: string): NativeResponse<ConvertedConfigShape> {
  const payload: string = JSON.stringify({ text: text });
  return invokeNative<ConvertedConfigShape>('convertShareLinksToXrayJson', payload);
}

function newGuid(): string {
  const randomPart: string = Math.random().toString(36).substring(2, 10);
  const randomPart2: string = Math.random().toString(36).substring(2, 8);
  return `${Date.now().toString(36)}-${randomPart}${randomPart2}`;
}

function endpointOf(settings: SettingsShape | undefined): EndpointShape {
  if (settings === undefined) {
    return {};
  }
  if (settings.address !== undefined && settings.address.length > 0) {
    return { address: settings.address, port: settings.port };
  }
  if (settings.vnext !== undefined && settings.vnext.length > 0) {
    return settings.vnext[0];
  }
  if (settings.servers !== undefined && settings.servers.length > 0) {
    return settings.servers[0];
  }
  return {};
}

function profileFromOutbound(outbound: OutboundShape, seen: Set<string>): V2Profile | null {
  const protocol: string = (outbound.protocol ?? '').toLowerCase();
  if (protocol.length === 0 || INVALID_PROTOCOLS.indexOf(protocol) >= 0) {
    return null;
  }
  const endpoint: EndpointShape = endpointOf(outbound.settings);
  const address: string = endpoint.address ?? '';
  if (address.length === 0 || endpoint.port === undefined) {
    return null;
  }
  const rawJson: string = JSON.stringify(outbound);
  const key: string = `${protocol}|${address}|${endpoint.port}|${rawJson}`;
  if (seen.has(key)) {
    return null;
  }
  seen.add(key);
  const profile: V2Profile = new V2Profile();
  profile.guid = newGuid();
  let displayName: string = outbound.sendThrough ?? '';
  if (displayName.length === 0) {
    displayName = outbound.tag ?? '';
  }
  if (displayName.length === 0) {
    displayName = `${protocol.toUpperCase()} ${address}:${endpoint.port}`;
  }
  profile.name = displayName;
  profile.protocol = protocol;
  profile.address = address;
  profile.port = endpoint.port;
  profile.outboundJson = rawJson;
  profile.createdAt = Date.now();
  return profile;
}

function collectOutbounds(outbounds: OutboundShape[] | undefined, existingKeys: Set<string>, outcome: ImportOutcome): void {
  if (outbounds === undefined) {
    return;
  }
  for (let i = 0; i < outbounds.length; i++) {
    const profile: V2Profile | null = profileFromOutbound(outbounds[i], existingKeys);
    if (profile === null) {
      outcome.duplicateCount += 1;
      continue;
    }
    outcome.added.push(profile);
  }
}

function existingKeysOf(existing: V2Profile[]): Set<string> {
  const keys: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    const p: V2Profile = existing[i];
    keys.add(`${p.protocol}|${p.address}|${p.port}|${p.outboundJson}`);
  }
  return keys;
}

/**
 * Imports share links, subscription text (base64), Clash YAML or Xray JSON.
 * A multi-line input is retried line by line when the whole-text conversion
 * fails so that one malformed link does not discard the valid ones.
 */
export function importShareText(text: string, existing: V2Profile[]): ImportOutcome {
  const outcome: ImportOutcome = new ImportOutcome();
  const input: string = text.trim();
  if (input.length === 0) {
    outcome.errors.push('请先粘贴分享链接或订阅内容');
    return outcome;
  }
  const keys: Set<string> = existingKeysOf(existing);
  const whole: NativeResponse<ConvertedConfigShape> = convertOnce(input);
  if (whole.success && whole.data !== undefined && whole.data.outbounds !== undefined) {
    collectOutbounds(whole.data.outbounds, keys, outcome);
  } else {
    const lines: string[] = input.split(/\r?\n/);
    if (lines.length > 1) {
      for (let i = 0; i < lines.length; i++) {
        const line: string = lines[i].trim();
        if (line.length === 0) {
          continue;
        }
        const one: NativeResponse<ConvertedConfigShape> = convertOnce(line);
        if (one.success && one.data !== undefined && one.data.outbounds !== undefined) {
          collectOutbounds(one.data.outbounds, keys, outcome);
        } else {
          const reason: string = one.error ?? '未知错误';
          outcome.errors.push(`第 ${i + 1} 行无效: ${reason}`);
        }
      }
    } else {
      outcome.errors.push(whole.error ?? '无法识别的分享链接格式');
    }
  }
  if (outcome.added.length === 0 && outcome.duplicateCount === 0 && outcome.errors.length === 0) {
    outcome.errors.push('未找到可用节点');
  }
  return outcome;
}

/**
 * Produces a runtime outbound object: the display name stored by libXray in
 * `sendThrough` is metadata only and must not be emitted (Xray would treat it
 * as a bind address), so it is dropped and a stable `proxy` tag is assigned.
 */
export function buildRuntimeOutbound(profile: V2Profile): string {
  const raw: Record<string, Object> = JSON.parse(profile.outboundJson) as Record<string, Object>;
  const clean: Record<string, Object> = {};
  const keys: string[] = Object.keys(raw);
  for (let i = 0; i < keys.length; i++) {
    const key: string = keys[i];
    if (key === 'sendThrough') {
      continue;
    }
    clean[key] = raw[key];
  }
  clean['tag'] = 'proxy';
  return JSON.stringify(clean);
}

const SOCKS_INBOUND: string = '{"tag":"socks-in","listen":"127.0.0.1","port":10808,"protocol":"socks",' +
  '"settings":{"auth":"noauth","udp":true,"userLevel":0},' +
  '"sniffing":{"enabled":true,"destOverride":["http","tls","quic"],"routeOnly":false}}';

const DIRECT_OUTBOUND: string = '{"tag":"direct","protocol":"freedom","settings":{"domainStrategy":"UseIP"}}';

const BLOCK_OUTBOUND: string = '{"tag":"block","protocol":"blackhole","settings":{}}';

const ROUTING_RULES: string = '{"type":"field","ip":["10.0.0.0/8","172.16.0.0/12","192.168.0.0/16",' +
  '"127.0.0.0/8","169.254.0.0/16","100.64.0.0/10","224.0.0.0/4"],"outboundTag":"direct"}';

function escapeJson(value: string): string {
  return value.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
}

/**
 * Builds the full Xray configuration: a local SOCKS inbound (consumed by
 * tun2socks), the selected proxy as the first/default outbound, and direct
 * routing for private address ranges.
 */
export function buildRuntimeConfig(profile: V2Profile, logPath: string): string {
  const proxy: string = buildRuntimeOutbound(profile);
  const logSection: string = logPath.length > 0
    ? `{"loglevel":"info","error":"${escapeJson(logPath)}"}`
    : '{"loglevel":"warning"}';
  return '{"log":' + logSection +
    ',"inbounds":[' + SOCKS_INBOUND + ']' +
    ',"outbounds":[' + proxy + ',' + DIRECT_OUTBOUND + ',' + BLOCK_OUTBOUND + ']' +
    ',"routing":{"domainStrategy":"AsIs","rules":[' + ROUTING_RULES + ']}}';
}

export function profileSummary(profile: V2Profile): string {
  return `${profile.protocol.toUpperCase()} · ${profile.address}:${profile.port}`;
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) {
    return '0 B';
  }
  const units: string[] = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value: number = bytes;
  let index: number = 0;
  while (value >= 1024 && index < units.length - 1) {
    value = value / 1024;
    index += 1;
  }
  const digits: number = index === 0 ? 0 : (value >= 100 ? 0 : (value >= 10 ? 1 : 2));
  return `${value.toFixed(digits)} ${units[index]}`;
}

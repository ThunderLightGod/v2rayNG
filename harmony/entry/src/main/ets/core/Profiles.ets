/*
 * Server profile model, share-link import (through libXray) and runtime Xray
 * configuration generation.
 */
import { invokeNative, NativeResponse } from './Native';
import {
  AppSettings,
  DOMAIN_STRATEGY_AS_IS,
  DOMAIN_STRATEGIES,
  ROUTE_RULE_MAX,
  RULE_ACTION_BLOCK,
  RULE_ACTION_DIRECT,
  RULE_KIND_IP,
  RULE_KIND_KEYWORD,
  RouteRule
} from './Settings';

export class V2Profile {
  guid: string = '';
  name: string = '';
  protocol: string = '';
  address: string = '';
  port: number = 0;
  /** Raw outbound JSON produced by libXray's ConvertShareLinksToXrayJson. */
  outboundJson: string = '';
  createdAt: number = 0;
  /** Subscription id owning this node; empty for manually imported nodes. */
  groupId: string = '';
  /** Last real delay in milliseconds; -1 means not tested yet. */
  delayMs: number = -1;
  /** Failure reason of the last delay test; empty when it succeeded. */
  delayError: string = '';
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

/** Content identity used to match nodes across subscription updates. */
export function profileContentKey(profile: V2Profile): string {
  return `${profile.protocol}|${profile.address}|${profile.port}|${profile.outboundJson}`;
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
    keys.add(profileContentKey(existing[i]));
  }
  return keys;
}

/**
 * Parses share links, subscription text (base64), Clash YAML or Xray JSON into
 * profiles, removing duplicates inside the input itself.
 * A multi-line input is retried line by line when the whole-text conversion
 * fails so that one malformed link does not discard the valid ones.
 */
export function parseShareText(text: string): ImportOutcome {
  const outcome: ImportOutcome = new ImportOutcome();
  const input: string = text.trim();
  if (input.length === 0) {
    outcome.errors.push('请先粘贴分享链接或订阅内容');
    return outcome;
  }
  const keys: Set<string> = new Set<string>();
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
 * Imports user supplied share text, skipping nodes that already exist in the
 * store (regardless of which group they belong to).
 */
export function importShareText(text: string, existing: V2Profile[]): ImportOutcome {
  const parsed: ImportOutcome = parseShareText(text);
  const keys: Set<string> = existingKeysOf(existing);
  const outcome: ImportOutcome = new ImportOutcome();
  for (let i = 0; i < parsed.added.length; i++) {
    const profile: V2Profile = parsed.added[i];
    const key: string = profileContentKey(profile);
    if (keys.has(key)) {
      outcome.duplicateCount += 1;
      continue;
    }
    keys.add(key);
    outcome.added.push(profile);
  }
  outcome.duplicateCount += parsed.duplicateCount;
  outcome.errors = parsed.errors;
  return outcome;
}

export class SubscriptionApply {
  nodes: V2Profile[] = [];
  addedCount: number = 0;
  keptCount: number = 0;
  removedCount: number = 0;
}

/**
 * Reconciles freshly parsed subscription nodes against the nodes already in
 * that group: unchanged nodes keep their GUIDs (and the current selection),
 * new nodes get fresh GUIDs, vanished nodes are dropped.
 */
export function applySubscriptionNodes(subscriptionId: string, parsed: V2Profile[],
  existingInGroup: V2Profile[]): SubscriptionApply {
  const result: SubscriptionApply = new SubscriptionApply();
  const previous: Map<string, V2Profile> = new Map<string, V2Profile>();
  for (let i = 0; i < existingInGroup.length; i++) {
    previous.set(profileContentKey(existingInGroup[i]), existingInGroup[i]);
  }
  const used: Set<string> = new Set<string>();
  for (let i = 0; i < parsed.length; i++) {
    const candidate: V2Profile = parsed[i];
    const key: string = profileContentKey(candidate);
    const known: V2Profile | undefined = previous.get(key);
    if (known !== undefined && !used.has(known.guid)) {
      known.groupId = subscriptionId;
      result.nodes.push(known);
      used.add(known.guid);
      result.keptCount += 1;
    } else {
      candidate.groupId = subscriptionId;
      candidate.delayMs = -1;
      result.nodes.push(candidate);
      result.addedCount += 1;
    }
  }
  for (let i = 0; i < existingInGroup.length; i++) {
    if (!used.has(existingInGroup[i].guid)) {
      result.removedCount += 1;
    }
  }
  return result;
}

interface ShareLinksShape {
  links?: string;
}

/** Converts a stored outbound back into its share link through libXray. */
export function profileToShareLink(profile: V2Profile): string {
  if (profile.outboundJson.length === 0) {
    return '';
  }
  try {
    const xrayJson: string = '{"outbounds":[' + profile.outboundJson + ']}';
    const response: NativeResponse<ShareLinksShape> =
      invokeNative<ShareLinksShape>('convertXrayJsonToShareLinks', JSON.stringify({ xrayJson: xrayJson }));
    if (!response.success || response.data === undefined || response.data.links === undefined) {
      return '';
    }
    return response.data.links.trim();
  } catch (err) {
    return '';
  }
}

/**
 * Produces a runtime outbound object: the display name stored by libXray in
 * `sendThrough` is metadata only and must not be emitted (Xray would treat it
 * as a bind address), so it is dropped and a stable `proxy` tag is assigned.
 * When MUX is enabled in the settings, the outbound's `mux` section is set.
 */
export function buildRuntimeOutbound(profile: V2Profile, settings?: AppSettings): string {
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
  if (settings !== undefined && settings.muxEnabled) {
    const mux: Record<string, Object> = {};
    mux['enabled'] = true;
    mux['concurrency'] = settings.muxConcurrency;
    clean['mux'] = mux;
  }
  return JSON.stringify(clean);
}

function buildSocksInbound(settings: AppSettings): string {
  let sniffing: string = '{"enabled":false}';
  if (settings.sniffing) {
    const routeOnly: string = settings.sniffRouteOnly ? 'true' : 'false';
    sniffing = '{"enabled":true,"destOverride":["http","tls","quic"],"routeOnly":' + routeOnly + '}';
  }
  return '{"tag":"socks-in","listen":"127.0.0.1","port":10808,"protocol":"socks",' +
    '"settings":{"auth":"noauth","udp":true,"userLevel":0},"sniffing":' + sniffing + '}';
}

const DIRECT_OUTBOUND: string = '{"tag":"direct","protocol":"freedom","settings":{"domainStrategy":"UseIP"}}';

const BLOCK_OUTBOUND: string = '{"tag":"block","protocol":"blackhole","settings":{}}';

const LAN_ROUTING_RULE: string = '{"type":"field","ip":["10.0.0.0/8","172.16.0.0/12","192.168.0.0/16",' +
  '"127.0.0.0/8","169.254.0.0/16","100.64.0.0/10","224.0.0.0/4"],"outboundTag":"direct"}';

function escapeJson(value: string): string {
  return value.replace(/\\/g, '\\\\').replace(/"/g, '\\"');
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function ruleActionTag(action: string): string {
  if (action === RULE_ACTION_DIRECT) {
    return 'direct';
  }
  if (action === RULE_ACTION_BLOCK) {
    return 'block';
  }
  return 'proxy';
}

/**
 * One custom routing rule as Xray routing-rule JSON. Domain rules match the
 * domain and its subdomains, keyword rules become a domain regexp, IP rules
 * take an address or CIDR.
 */
function buildCustomRule(rule: RouteRule): string {
  let matcher: string = '';
  if (rule.kind === RULE_KIND_IP) {
    matcher = '"ip":[' + JSON.stringify(rule.value) + ']';
  } else if (rule.kind === RULE_KIND_KEYWORD) {
    matcher = '"domain":[' + JSON.stringify('regexp:.*' + escapeRegExp(rule.value.toLowerCase()) + '.*') + ']';
  } else {
    matcher = '"domain":[' + JSON.stringify('domain:' + rule.value.toLowerCase()) + ']';
  }
  return '{"type":"field",' + matcher + ',"outboundTag":"' + ruleActionTag(rule.action) + '"}';
}

function buildRoutingRules(settings: AppSettings): string {
  const rules: string[] = [];
  for (let i = 0; i < settings.rules.length && i < ROUTE_RULE_MAX; i++) {
    rules.push(buildCustomRule(settings.rules[i]));
  }
  if (settings.bypassLan) {
    rules.push(LAN_ROUTING_RULE);
  }
  return rules.join(',');
}

function resolveDomainStrategy(settings: AppSettings): string {
  for (let i = 0; i < DOMAIN_STRATEGIES.length; i++) {
    if (DOMAIN_STRATEGIES[i] === settings.domainStrategy) {
      return settings.domainStrategy;
    }
  }
  return DOMAIN_STRATEGY_AS_IS;
}

/**
 * Builds the full Xray configuration: a local SOCKS inbound (consumed by
 * tun2socks or by SOCKS5 clients in proxy-only mode), the selected proxy as
 * the first/default outbound, the user's routing rules followed by the
 * optional LAN bypass, DNS, sniffing and MUX options from the settings.
 */
export function buildRuntimeConfig(profile: V2Profile, logPath: string, settings?: AppSettings): string {
  const effective: AppSettings = settings ?? new AppSettings();
  const proxy: string = buildRuntimeOutbound(profile, effective);
  const logSection: string = logPath.length > 0
    ? `{"loglevel":"info","error":"${escapeJson(logPath)}"}`
    : '{"loglevel":"warning"}';
  const dnsSection: string = '{"servers":[' + JSON.stringify(effective.dnsServer) + ']}';
  return '{"log":' + logSection +
    ',"dns":' + dnsSection +
    ',"inbounds":[' + buildSocksInbound(effective) + ']' +
    ',"outbounds":[' + proxy + ',' + DIRECT_OUTBOUND + ',' + BLOCK_OUTBOUND + ']' +
    ',"routing":{"domainStrategy":' + JSON.stringify(resolveDomainStrategy(effective)) +
    ',"rules":[' + buildRoutingRules(effective) + ']}}';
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

/*
 * Application-level proxy settings: connection mode (system VPN or SOCKS5
 * only), routing rules, DNS, sniffing, MUX, TUN MTU and per-application
 * proxy. The model is persisted inside StoredState and handed to the VPN
 * extension as JSON; the runtime Xray configuration and the system VpnConfig
 * are both generated from the same values.
 *
 * This file owns the shape and validation of the settings. Persistence belongs
 * to Store.ets, configuration generation to Profiles.ets and
 * VpnConfigBuilder.ets.
 */
import { VPN_BUNDLE_NAME, VPN_DNS, VPN_MTU_DEFAULT } from './VpnShared';

export const DOMAIN_STRATEGY_AS_IS: string = 'AsIs';
export const DOMAIN_STRATEGY_IP_IF_NON_MATCH: string = 'IPIfNonMatch';
export const DOMAIN_STRATEGY_IP_ON_DEMAND: string = 'IPOnDemand';
export const DOMAIN_STRATEGIES: string[] = [
  DOMAIN_STRATEGY_AS_IS,
  DOMAIN_STRATEGY_IP_IF_NON_MATCH,
  DOMAIN_STRATEGY_IP_ON_DEMAND
];

export const MUX_CONCURRENCY_DEFAULT: number = 8;
export const MUX_CONCURRENCY_MIN: number = 1;
export const MUX_CONCURRENCY_MAX: number = 1024;
export const MTU_MIN: number = 576;
export const MTU_MAX: number = 1500;
/** VpnConfig allows 256 bundle names since API 23; one slot is the app itself. */
export const PER_APP_LIST_MAX: number = 255;
export const ROUTE_RULE_MAX: number = 100;
export const RULE_VALUE_MAX_LENGTH: number = 253;

export const RULE_KIND_DOMAIN: string = 'domain';
export const RULE_KIND_IP: string = 'ip';
export const RULE_KIND_KEYWORD: string = 'keyword';

export const RULE_ACTION_PROXY: string = 'proxy';
export const RULE_ACTION_DIRECT: string = 'direct';
export const RULE_ACTION_BLOCK: string = 'block';

export const PER_APP_OFF: string = 'off';
export const PER_APP_EXCLUDE: string = 'exclude';
export const PER_APP_ONLY: string = 'only';

/** Appearance preferences, applied to the palette in Theme.ets. */
export const THEME_SYSTEM: string = 'system';
export const THEME_LIGHT: string = 'light';
export const THEME_DARK: string = 'dark';
export const THEMES: string[] = [THEME_SYSTEM, THEME_LIGHT, THEME_DARK];

export class RouteRule {
  id: string = '';
  kind: string = RULE_KIND_DOMAIN;
  value: string = '';
  action: string = RULE_ACTION_PROXY;
}

export class AppSettings {
  bypassLan: boolean = true;
  domainStrategy: string = DOMAIN_STRATEGY_AS_IS;
  rules: RouteRule[] = [];
  dnsServer: string = VPN_DNS;
  sniffing: boolean = true;
  sniffRouteOnly: boolean = false;
  muxEnabled: boolean = false;
  muxConcurrency: number = MUX_CONCURRENCY_DEFAULT;
  mtu: number = VPN_MTU_DEFAULT;
  perAppMode: string = PER_APP_OFF;
  excludedApps: string[] = [];
  includedApps: string[] = [];
  proxyOnly: boolean = false;
  themeMode: string = THEME_SYSTEM;
}

export function newRuleId(): string {
  return 'r-' + Date.now().toString(36) + '-' + Math.floor(Math.random() * 46656).toString(36);
}

export function cloneRule(source: RouteRule): RouteRule {
  const rule: RouteRule = new RouteRule();
  rule.id = source.id;
  rule.kind = source.kind;
  rule.value = source.value;
  rule.action = source.action;
  return rule;
}

export function cloneSettings(source: AppSettings): AppSettings {
  const copy: AppSettings = new AppSettings();
  copy.bypassLan = source.bypassLan;
  copy.domainStrategy = source.domainStrategy;
  copy.dnsServer = source.dnsServer;
  copy.sniffing = source.sniffing;
  copy.sniffRouteOnly = source.sniffRouteOnly;
  copy.muxEnabled = source.muxEnabled;
  copy.muxConcurrency = source.muxConcurrency;
  copy.mtu = source.mtu;
  copy.perAppMode = source.perAppMode;
  copy.excludedApps = source.excludedApps.slice();
  copy.includedApps = source.includedApps.slice();
  copy.proxyOnly = source.proxyOnly;
  copy.themeMode = source.themeMode;
  const rules: RouteRule[] = [];
  for (let i = 0; i < source.rules.length; i++) {
    rules.push(cloneRule(source.rules[i]));
  }
  copy.rules = rules;
  return copy;
}

/** Splits free-form text (newlines, commas, semicolons, spaces) into tokens. */
export function splitList(text: string): string[] {
  const tokens: string[] = text.split(/[\s,;，；]+/);
  const result: string[] = [];
  for (let i = 0; i < tokens.length; i++) {
    const token: string = tokens[i].trim();
    if (token.length > 0) {
      result.push(token);
    }
  }
  return result;
}

function isDigits(text: string): boolean {
  return text.length > 0 && /^[0-9]+$/.test(text);
}

function isValidIpv4(value: string): boolean {
  const parts: string[] = value.split('.');
  if (parts.length !== 4) {
    return false;
  }
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (!isDigits(part) || part.length > 3) {
      return false;
    }
    if (part.length > 1 && part.charAt(0) === '0') {
      return false;
    }
    const numberValue: number = Number(part);
    if (numberValue < 0 || numberValue > 255) {
      return false;
    }
  }
  return true;
}

function countIpv6Side(side: string, allowIpv4Tail: boolean): number {
  if (side.length === 0) {
    return 0;
  }
  const groups: string[] = side.split(':');
  let count: number = 0;
  for (let i = 0; i < groups.length; i++) {
    const group: string = groups[i];
    if (group.length === 0) {
      return -1;
    }
    if (allowIpv4Tail && i === groups.length - 1 && group.indexOf('.') >= 0) {
      if (!isValidIpv4(group)) {
        return -1;
      }
      count += 2;
      continue;
    }
    if (group.length > 4 || !/^[0-9A-Fa-f]+$/.test(group)) {
      return -1;
    }
    count += 1;
  }
  return count;
}

function isValidIpv6(value: string): boolean {
  if (value.indexOf(':') < 0 || !/^[0-9A-Fa-f:.]+$/.test(value)) {
    return false;
  }
  const separator: number = value.indexOf('::');
  if (separator < 0) {
    return countIpv6Side(value, true) === 8;
  }
  if (value.indexOf('::', separator + 1) >= 0) {
    return false;
  }
  const left: number = countIpv6Side(value.substring(0, separator), false);
  const right: number = countIpv6Side(value.substring(separator + 2), true);
  return left >= 0 && right >= 0 && left + right < 8;
}

export function isValidIpAddress(value: string): boolean {
  const text: string = value.trim();
  return isValidIpv4(text) || isValidIpv6(text);
}

function isValidIpOrCidr(value: string): boolean {
  const text: string = value.trim();
  const slash: number = text.indexOf('/');
  if (slash < 0) {
    return isValidIpAddress(text);
  }
  const address: string = text.substring(0, slash);
  const prefixText: string = text.substring(slash + 1);
  if (!isDigits(prefixText)) {
    return false;
  }
  const prefix: number = Number(prefixText);
  if (isValidIpv4(address)) {
    return prefix >= 0 && prefix <= 32;
  }
  if (isValidIpv6(address)) {
    return prefix >= 0 && prefix <= 128;
  }
  return false;
}

function isValidDomain(value: string): boolean {
  if (value.length === 0 || value.length > RULE_VALUE_MAX_LENGTH) {
    return false;
  }
  const labels: string[] = value.split('.');
  if (labels.length < 2) {
    return false;
  }
  for (let i = 0; i < labels.length; i++) {
    const label: string = labels[i];
    if (label.length === 0 || label.length > 63) {
      return false;
    }
    if (!/^[a-z0-9]([a-z0-9-]*[a-z0-9])?$/.test(label)) {
      return false;
    }
  }
  return true;
}

export function isValidRuleValue(kind: string, value: string): boolean {
  const text: string = value.trim();
  if (text.length === 0 || text.length > RULE_VALUE_MAX_LENGTH) {
    return false;
  }
  if (kind === RULE_KIND_IP) {
    return isValidIpOrCidr(text);
  }
  if (kind === RULE_KIND_KEYWORD) {
    return text.length <= 63 && /^[A-Za-z0-9._-]+$/.test(text);
  }
  if (kind === RULE_KIND_DOMAIN) {
    return isValidDomain(text.toLowerCase());
  }
  return false;
}

/** Bundle names: dot separated segments, letters, digits and underscores. */
export function isValidBundleName(value: string): boolean {
  if (value.length < 3 || value.length > 128) {
    return false;
  }
  return /^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$/.test(value);
}

export function isValidMtuValue(value: number): boolean {
  return Number.isInteger(value) && value >= MTU_MIN && value <= MTU_MAX;
}

export function isValidMuxConcurrency(value: number): boolean {
  return Number.isInteger(value) && value >= MUX_CONCURRENCY_MIN && value <= MUX_CONCURRENCY_MAX;
}

function normalizeKind(kind: string): string {
  if (kind === RULE_KIND_IP || kind === RULE_KIND_KEYWORD || kind === RULE_KIND_DOMAIN) {
    return kind;
  }
  return RULE_KIND_DOMAIN;
}

function normalizeAction(action: string): string {
  if (action === RULE_ACTION_DIRECT || action === RULE_ACTION_BLOCK || action === RULE_ACTION_PROXY) {
    return action;
  }
  return RULE_ACTION_PROXY;
}

function normalizeStrategy(strategy: string): string {
  for (let i = 0; i < DOMAIN_STRATEGIES.length; i++) {
    if (DOMAIN_STRATEGIES[i] === strategy) {
      return strategy;
    }
  }
  return DOMAIN_STRATEGY_AS_IS;
}

function normalizePerAppMode(mode: string): string {
  if (mode === PER_APP_EXCLUDE || mode === PER_APP_ONLY || mode === PER_APP_OFF) {
    return mode;
  }
  return PER_APP_OFF;
}

function normalizeThemeMode(mode: string): string {
  for (let i = 0; i < THEMES.length; i++) {
    if (THEMES[i] === mode) {
      return mode;
    }
  }
  return THEME_SYSTEM;
}

function normalizeAppList(source: string[] | undefined): string[] {
  const result: string[] = [];
  if (!Array.isArray(source)) {
    return result;
  }
  for (let i = 0; i < source.length; i++) {
    const name: string = (source[i] ?? '').trim();
    if (name === VPN_BUNDLE_NAME || result.indexOf(name) >= 0) {
      continue;
    }
    if (result.length >= PER_APP_LIST_MAX) {
      break;
    }
    if (isValidBundleName(name)) {
      result.push(name);
    }
  }
  return result;
}

/**
 * Turns raw persisted data (possibly written by an older build) into a valid
 * model: unknown fields are replaced by their defaults and invalid rules or
 * bundle names are dropped instead of crashing the app.
 */
export function normalizeSettings(raw: AppSettings | undefined): AppSettings {
  const settings: AppSettings = new AppSettings();
  if (raw === undefined || raw === null) {
    return settings;
  }
  settings.bypassLan = raw.bypassLan ?? true;
  settings.domainStrategy = normalizeStrategy(raw.domainStrategy ?? DOMAIN_STRATEGY_AS_IS);
  const rawRules: RouteRule[] = raw.rules ?? [];
  if (Array.isArray(rawRules)) {
    for (let i = 0; i < rawRules.length && settings.rules.length < ROUTE_RULE_MAX; i++) {
      const rawRule: RouteRule = rawRules[i];
      if (rawRule === undefined || rawRule === null) {
        continue;
      }
      const rule: RouteRule = new RouteRule();
      rule.id = (rawRule.id ?? '').length > 0 ? rawRule.id : newRuleId();
      rule.kind = normalizeKind(rawRule.kind ?? RULE_KIND_DOMAIN);
      rule.value = (rawRule.value ?? '').trim();
      rule.action = normalizeAction(rawRule.action ?? RULE_ACTION_PROXY);
      if (!isValidRuleValue(rule.kind, rule.value)) {
        continue;
      }
      if (rule.kind !== RULE_KIND_IP) {
        rule.value = rule.value.toLowerCase();
      }
      settings.rules.push(rule);
    }
  }
  const rawDns: string = (raw.dnsServer ?? '').trim();
  settings.dnsServer = isValidIpAddress(rawDns) ? rawDns : VPN_DNS;
  settings.sniffing = raw.sniffing ?? true;
  settings.sniffRouteOnly = raw.sniffRouteOnly ?? false;
  settings.muxEnabled = raw.muxEnabled ?? false;
  const rawConcurrency: number = raw.muxConcurrency ?? MUX_CONCURRENCY_DEFAULT;
  settings.muxConcurrency = isValidMuxConcurrency(rawConcurrency) ? rawConcurrency : MUX_CONCURRENCY_DEFAULT;
  const rawMtu: number = raw.mtu ?? VPN_MTU_DEFAULT;
  settings.mtu = isValidMtuValue(rawMtu) ? rawMtu : VPN_MTU_DEFAULT;
  settings.perAppMode = normalizePerAppMode(raw.perAppMode ?? PER_APP_OFF);
  settings.excludedApps = normalizeAppList(raw.excludedApps);
  settings.includedApps = normalizeAppList(raw.includedApps);
  if (settings.perAppMode === PER_APP_ONLY && settings.includedApps.length === 0) {
    // "Only proxy the listed apps" with an empty list would proxy nothing.
    settings.perAppMode = PER_APP_OFF;
  }
  settings.proxyOnly = raw.proxyOnly ?? false;
  settings.themeMode = normalizeThemeMode(raw.themeMode ?? THEME_SYSTEM);
  return settings;
}

/** Parses the settings JSON handed over from the UI; empty or bad input gives defaults. */
export function parseSettings(json: string): AppSettings {
  if (json.length === 0) {
    return new AppSettings();
  }
  try {
    const raw: AppSettings = JSON.parse(json) as AppSettings;
    return normalizeSettings(raw);
  } catch (err) {
    return new AppSettings();
  }
}

/**
 * Validates user input from the settings form. Returns an empty string when
 * the settings are valid, otherwise a message to show to the user.
 */
export function validateSettings(settings: AppSettings): string {
  if (normalizeThemeMode(settings.themeMode) !== settings.themeMode) {
    return '外观主题无效';
  }
  if (!isValidIpAddress(settings.dnsServer)) {
    return 'DNS 服务器必须是有效的 IPv4 或 IPv6 地址';
  }
  if (!isValidMtuValue(settings.mtu)) {
    return `MTU 必须是 ${MTU_MIN}–${MTU_MAX} 之间的整数`;
  }
  if (!isValidMuxConcurrency(settings.muxConcurrency)) {
    return `MUX 并发数必须是 ${MUX_CONCURRENCY_MIN}–${MUX_CONCURRENCY_MAX} 之间的整数`;
  }
  for (let i = 0; i < settings.rules.length; i++) {
    const rule: RouteRule = settings.rules[i];
    if (!isValidRuleValue(rule.kind, rule.value)) {
      return `第 ${i + 1} 条自定义规则的值无效：${rule.value}`;
    }
  }
  if (settings.rules.length > ROUTE_RULE_MAX) {
    return `自定义规则最多 ${ROUTE_RULE_MAX} 条`;
  }
  if (settings.perAppMode === PER_APP_ONLY && settings.includedApps.length === 0) {
    return '「仅代理以下应用」至少需要填写一个应用包名';
  }
  const lists: string[][] = [settings.excludedApps, settings.includedApps];
  const labels: string[] = ['排除', '仅代理'];
  for (let l = 0; l < lists.length; l++) {
    const list: string[] = lists[l];
    if (list.length > PER_APP_LIST_MAX) {
      return `「${labels[l]}」的应用列表最多支持 ${PER_APP_LIST_MAX} 个包名`;
    }
    for (let i = 0; i < list.length; i++) {
      if (!isValidBundleName(list[i])) {
        return `应用包名无效：${list[i]}`;
      }
    }
  }
  return '';
}

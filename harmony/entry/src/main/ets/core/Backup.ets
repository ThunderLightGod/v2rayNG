/*
 * Full-state backup export and restore. A backup is one JSON document that
 * captures nodes, subscriptions, the current selection and all settings so a
 * user can move the configuration through the system clipboard.
 *
 * This file owns the backup format and its validation. Storage belongs to
 * Store.ets; applying a parsed backup to the live state belongs to the UI.
 */
import { V2Profile } from './Profiles';
import { V2Subscription } from './Subscriptions';
import { AppSettings, normalizeSettings } from './Settings';
import {
  GROUP_ALL,
  GROUP_MANUAL,
  StoredState,
  normalizeProfile,
  normalizeSubscription
} from './Store';

export const BACKUP_APP: string = 'v2rayNG-harmony';
export const BACKUP_VERSION: number = 1;

export class BackupPayload {
  app: string = BACKUP_APP;
  version: number = BACKUP_VERSION;
  exportedAt: number = 0;
  profiles: V2Profile[] = [];
  subscriptions: V2Subscription[] = [];
  selectedGuid: string = '';
  activeGroupId: string = GROUP_ALL;
  settings: AppSettings = new AppSettings();
}

export class BackupParseResult {
  ok: boolean = false;
  error: string = '';
  payload: BackupPayload = new BackupPayload();
}

/** Serializes the whole persisted state into one backup document. */
export function buildBackupJson(state: StoredState, exportedAt: number): string {
  const payload: BackupPayload = new BackupPayload();
  payload.app = BACKUP_APP;
  payload.version = BACKUP_VERSION;
  payload.exportedAt = exportedAt;
  payload.profiles = state.profiles;
  payload.subscriptions = state.subscriptions;
  payload.selectedGuid = state.selectedGuid;
  payload.activeGroupId = state.activeGroupId;
  payload.settings = state.settings;
  return JSON.stringify(payload);
}

/** Joins the share links of all exportable nodes, one per line. */
export function joinExportLinks(links: string[]): string {
  const kept: string[] = [];
  for (let i = 0; i < links.length; i++) {
    if (links[i].length > 0) {
      kept.push(links[i]);
    }
  }
  return kept.join('\n');
}

function asProfileList(source: V2Profile[]): V2Profile[] {
  const result: V2Profile[] = [];
  const seen: string[] = [];
  if (!Array.isArray(source)) {
    return result;
  }
  for (let i = 0; i < source.length; i++) {
    const raw: V2Profile = source[i];
    if (raw === undefined || raw === null) {
      continue;
    }
    const profile: V2Profile = normalizeProfile(raw);
    if (profile.guid.length === 0 || profile.outboundJson.length === 0) {
      continue;
    }
    if (seen.indexOf(profile.guid) >= 0) {
      continue;
    }
    seen.push(profile.guid);
    result.push(profile);
  }
  return result;
}

function asSubscriptionList(source: V2Subscription[]): V2Subscription[] {
  const result: V2Subscription[] = [];
  const seen: string[] = [];
  if (!Array.isArray(source)) {
    return result;
  }
  for (let i = 0; i < source.length; i++) {
    const raw: V2Subscription = source[i];
    if (raw === undefined || raw === null) {
      continue;
    }
    const subscription: V2Subscription = normalizeSubscription(raw);
    if (subscription.id.length === 0 || subscription.url.length === 0) {
      continue;
    }
    if (seen.indexOf(subscription.id) >= 0) {
      continue;
    }
    seen.push(subscription.id);
    result.push(subscription);
  }
  return result;
}

/**
 * Parses and validates a backup document. Invalid or foreign input is
 * rejected with a readable message instead of partially applying it.
 */
export function parseBackupJson(text: string): BackupParseResult {
  const result: BackupParseResult = new BackupParseResult();
  const trimmed: string = text.trim();
  if (trimmed.length === 0) {
    result.error = '剪贴板为空，没有可恢复的备份';
    return result;
  }
  let raw: BackupPayload;
  try {
    raw = JSON.parse(trimmed) as BackupPayload;
  } catch (err) {
    result.error = '剪贴板内容不是有效的备份 JSON';
    return result;
  }
  if (raw === null || raw === undefined || typeof raw !== 'object') {
    result.error = '剪贴板内容不是备份数据';
    return result;
  }
  if (raw.app !== BACKUP_APP) {
    result.error = '剪贴板内容不是 v2rayNG 鸿蒙版的备份';
    return result;
  }
  const version: number = raw.version ?? BACKUP_VERSION;
  if (!Number.isInteger(version) || version < 1 || version > BACKUP_VERSION) {
    result.error = `不支持的备份版本：${version}`;
    return result;
  }
  if (!Array.isArray(raw.profiles) || !Array.isArray(raw.subscriptions)) {
    result.error = '备份数据缺少节点或订阅列表';
    return result;
  }
  const payload: BackupPayload = new BackupPayload();
  payload.exportedAt = typeof raw.exportedAt === 'number' ? raw.exportedAt : 0;
  payload.subscriptions = asSubscriptionList(raw.subscriptions);
  const subIds: string[] = [];
  for (let i = 0; i < payload.subscriptions.length; i++) {
    subIds.push(payload.subscriptions[i].id);
  }
  const profiles: V2Profile[] = asProfileList(raw.profiles);
  for (let i = 0; i < profiles.length; i++) {
    const groupId: string = profiles[i].groupId;
    if (groupId.length > 0 && subIds.indexOf(groupId) < 0) {
      // The owning subscription is not part of this backup; keep the node as manual.
      profiles[i].groupId = GROUP_MANUAL;
    }
  }
  payload.profiles = profiles;
  const selectedGuid: string = raw.selectedGuid ?? '';
  let selectedExists: boolean = false;
  for (let i = 0; i < profiles.length; i++) {
    if (profiles[i].guid === selectedGuid) {
      selectedExists = true;
      break;
    }
  }
  payload.selectedGuid = selectedExists ? selectedGuid : '';
  const activeGroupId: string = raw.activeGroupId ?? GROUP_ALL;
  if (activeGroupId === GROUP_ALL || activeGroupId === GROUP_MANUAL || subIds.indexOf(activeGroupId) >= 0) {
    payload.activeGroupId = activeGroupId;
  } else {
    payload.activeGroupId = GROUP_ALL;
  }
  payload.settings = normalizeSettings(raw.settings);
  result.ok = true;
  result.payload = payload;
  return result;
}

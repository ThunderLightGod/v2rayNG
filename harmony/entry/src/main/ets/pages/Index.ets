/*
 * Main page of the HarmonyOS v2rayNG client: VPN state, node management
 * (group tabs, search, sort, real-delay test, rename, share-link copy,
 * delete), subscription management (add, update, rename, delete), runtime logs,
 * routing/proxy settings, theme appearance and clipboard import/export/backup.
 */
import { abilityAccessCtrl, common, Permissions, Want } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { vpnExtension } from '@kit.NetworkKit';
import {
  ImportOutcome,
  V2Profile,
  buildRuntimeOutbound,
  formatBytes,
  importShareText,
  profileSummary,
  profileToShareLink
} from '../core/Profiles';
import {
  GROUP_ALL,
  GROUP_MANUAL,
  StoredState,
  loadState,
  normalizeProfile,
  normalizeSubscription,
  saveState
} from '../core/Store';
import {
  SubscriptionUpdateResult,
  V2Subscription,
  defaultSubscriptionName,
  isSupportedSubscriptionUrl,
  newSubscriptionId,
  updateSubscription
} from '../core/Subscriptions';
import {
  readTextFile,
  readVpnStatus,
  pathIn,
  writeTextFile
} from '../core/FileStore';
import {
  VPN_ABILITY_NAME,
  VPN_BUNDLE_NAME,
  VPN_COMMAND_KEY,
  VPN_COMMAND_START,
  VPN_COMMAND_STOP,
  VPN_LOG_FILE,
  VPN_PARAM_MTU,
  VPN_PARAM_OUTBOUND,
  VPN_PARAM_PROFILE_NAME,
  VPN_PARAM_SETTINGS,
  VpnStatus,
  defaultStatus,
  stateLabel
} from '../core/VpnShared';
import { clampMtu } from '../core/VpnConfigBuilder';
import {
  AppSettings,
  DOMAIN_STRATEGY_AS_IS,
  DOMAIN_STRATEGY_IP_IF_NON_MATCH,
  DOMAIN_STRATEGY_IP_ON_DEMAND,
  PER_APP_EXCLUDE,
  PER_APP_OFF,
  PER_APP_ONLY,
  ROUTE_RULE_MAX,
  RULE_ACTION_BLOCK,
  RULE_ACTION_DIRECT,
  RULE_ACTION_PROXY,
  RULE_KIND_DOMAIN,
  RULE_KIND_IP,
  RULE_KIND_KEYWORD,
  THEME_DARK,
  THEME_LIGHT,
  THEME_SYSTEM,
  RouteRule,
  cloneRule,
  isValidRuleValue,
  newRuleId,
  normalizeSettings,
  splitList,
  validateSettings
} from '../core/Settings';
import { getXrayVersion } from '../core/Native';
import { DelayOutcome, testProfileDelay } from '../core/DelayTest';
import { ThemePalette, resolvePalette } from '../core/Theme';
import {
  BackupPayload,
  BackupParseResult,
  buildBackupJson,
  joinExportLinks,
  parseBackupJson
} from '../core/Backup';

const STATUS_POLL_MS: number = 1000;

const TAB_NODES: number = 0;
const TAB_SUBSCRIPTIONS: number = 1;
const TAB_LOGS: number = 2;
const TAB_SETTINGS: number = 3;

const SORT_DEFAULT: number = 0;
const SORT_NAME: number = 1;
const SORT_DELAY: number = 2;

const CONFIRM_NODE: string = 'node';
const CONFIRM_SUBSCRIPTION: string = 'subscription';
const CONFIRM_RESTORE: string = 'restore';

class GroupChip {
  id: string = '';
  label: string = '';
  count: number = 0;
}

function pad2(value: number): string {
  return value < 10 ? '0' + value.toString() : value.toString();
}

function formatTimestamp(ts: number): string {
  if (ts <= 0) {
    return '从未更新';
  }
  const date: Date = new Date(ts);
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())} ` +
    `${pad2(date.getHours())}:${pad2(date.getMinutes())}`;
}

function formatDay(ts: number): string {
  if (ts <= 0) {
    return '';
  }
  const date: Date = new Date(ts);
  return `${date.getFullYear()}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`;
}

@Entry
@Component
struct Index {
  @State profiles: V2Profile[] = [];
  @State subscriptions: V2Subscription[] = [];
  @State selectedGuid: string = '';
  @State activeGroupId: string = GROUP_ALL;
  @State status: VpnStatus = defaultStatus();
  @State activeTab: number = TAB_NODES;
  @State searchText: string = '';
  @State sortMode: number = SORT_DEFAULT;
  @State testing: boolean = false;
  @State testProgress: string = '';
  @State showImport: boolean = false;
  @State importText: string = '';
  @State showSubDialog: boolean = false;
  @State subNameInput: string = '';
  @State subUrlInput: string = '';
  @State subBusy: boolean = false;
  @State subBusyLabel: string = '';
  @State showRename: boolean = false;
  @State renameGuid: string = '';
  @State renameInput: string = '';
  @State confirmKind: string = '';
  @State confirmTargetId: string = '';
  @State confirmText: string = '';
  @State logText: string = '';
  @State coreVersion: string = '';
  @StorageProp('systemDark') systemDark: boolean = false;
  @State busy: boolean = false;
  @State settings: AppSettings = new AppSettings();
  @State setProxyOnly: boolean = false;
  @State setBypassLan: boolean = true;
  @State setDomainStrategy: string = DOMAIN_STRATEGY_AS_IS;
  @State setDnsServer: string = '1.1.1.1';
  @State setSniffing: boolean = true;
  @State setSniffRouteOnly: boolean = false;
  @State setMuxEnabled: boolean = false;
  @State setMuxConcurrency: string = '8';
  @State setMtu: string = '1500';
  @State setPerAppMode: string = PER_APP_OFF;
  @State setExcludedApps: string = '';
  @State setIncludedApps: string = '';
  @State draftRules: RouteRule[] = [];
  @State ruleKind: string = RULE_KIND_DOMAIN;
  @State ruleAction: string = RULE_ACTION_PROXY;
  @State ruleValue: string = '';
  @State setThemeMode: string = THEME_SYSTEM;
  private uiContext: common.UIAbilityContext | null = null;
  private pollTimer: number = -1;
  private renameIsSubscription: boolean = false;
  private pendingRestore: BackupPayload | null = null;

  aboutToAppear(): void {
    this.uiContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.coreVersion = getXrayVersion();
    this.loadStoredState().catch(() => {
      this.showToast('读取本地数据失败');
    });
    this.refreshStatus();
    this.refreshLog();
    this.pollTimer = setInterval(() => {
      this.onPollTick();
    }, STATUS_POLL_MS);
  }

  aboutToDisappear(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private requireContext(): common.UIAbilityContext {
    return this.uiContext as common.UIAbilityContext;
  }

  private filesDir(): string {
    return this.requireContext().filesDir;
  }

  private async loadStoredState(): Promise<void> {
    const state: StoredState = await loadState(this.requireContext());
    this.profiles = state.profiles;
    this.subscriptions = state.subscriptions;
    this.selectedGuid = state.selectedGuid;
    this.activeGroupId = state.activeGroupId;
    this.settings = state.settings;
    this.applySettingsDraft(state.settings);
    this.ensureConsistentSelection();
    this.ensureActiveGroup();
  }

  /** Keeps the selected GUID pointing at an existing node after list changes. */
  private ensureConsistentSelection(): void {
    if (this.profiles.length === 0) {
      this.selectedGuid = '';
      return;
    }
    const exists: boolean = this.selectedGuid.length > 0 &&
      this.profiles.findIndex((item: V2Profile) => item.guid === this.selectedGuid) >= 0;
    if (!exists) {
      const inGroup: V2Profile[] = this.profiles.filter((item: V2Profile) =>
        this.activeGroupId === GROUP_ALL || item.groupId === this.activeGroupId);
      this.selectedGuid = inGroup.length > 0 ? inGroup[0].guid : this.profiles[0].guid;
    }
  }

  private ensureActiveGroup(): void {
    if (this.activeGroupId === GROUP_ALL || this.activeGroupId === GROUP_MANUAL) {
      return;
    }
    const exists: boolean = this.subscriptions.findIndex((sub: V2Subscription) =>
      sub.id === this.activeGroupId) >= 0;
    if (!exists) {
      this.activeGroupId = GROUP_ALL;
    }
  }

  private async persistState(): Promise<boolean> {
    const state: StoredState = new StoredState();
    state.profiles = this.profiles;
    state.subscriptions = this.subscriptions;
    state.selectedGuid = this.selectedGuid;
    state.activeGroupId = this.activeGroupId;
    state.settings = this.settings;
    const ok: boolean = await saveState(this.requireContext(), state);
    if (!ok) {
      this.showToast('保存本地数据失败');
    }
    return ok;
  }

  private replaceProfile(updated: V2Profile): void {
    const next: V2Profile[] = this.profiles.slice();
    const index: number = next.findIndex((item: V2Profile) => item.guid === updated.guid);
    if (index >= 0) {
      next[index] = updated;
      this.profiles = next;
    }
  }

  private profileByGuid(guid: string): V2Profile | null {
    for (let i = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].guid === guid) {
        return this.profiles[i];
      }
    }
    return null;
  }

  private onPollTick(): void {
    this.refreshStatus();
    if (this.activeTab === TAB_LOGS) {
      this.refreshLog();
    }
  }

  private refreshStatus(): void {
    try {
      const next: VpnStatus = readVpnStatus(this.filesDir());
      this.status = next;
    } catch (err) {
      // keep previous status when the filesDir is not ready yet
    }
  }

  private refreshLog(): void {
    const path: string = pathIn(this.filesDir(), VPN_LOG_FILE);
    this.logText = readTextFile(path);
  }

  private clearLog(): void {
    const path: string = pathIn(this.filesDir(), VPN_LOG_FILE);
    writeTextFile(path, '');
    this.logText = '';
  }

  private showToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (err) {
      // toast is best-effort; ignore UI context errors
    }
  }

  /** Palette for the appearance mode currently selected in the settings draft (live preview). */
  private theme(): ThemePalette {
    return resolvePalette(this.setThemeMode, this.systemDark);
  }

  /**
   * Reading the system pasteboard requires the user_grant READ_PASTEBOARD
   * permission on HarmonyOS NEXT. Without it getData() resolves with an empty
   * record, so ask for consent the first time and remember the decision.
   */
  private async ensureClipboardReadPermission(): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.READ_PASTEBOARD';
    const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
    const context: common.UIAbilityContext = this.requireContext();
    const tokenId: number = context.applicationInfo.accessTokenId;
    const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(tokenId, permission);
    if (status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      return true;
    }
    const result = await atManager.requestPermissionsFromUser(context, [permission]);
    return result.authResults.length > 0 && result.authResults[0] === 0;
  }

  /** Resolves null when the user declined clipboard read access. */
  private async readClipboardText(): Promise<string | null> {
    const granted: boolean = await this.ensureClipboardReadPermission();
    if (!granted) {
      this.showToast('未授予剪贴板读取权限，请在系统设置中允许后重试');
      return null;
    }
    const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
    const text: string = data.getPrimaryText();
    if (text === null || text === undefined) {
      return '';
    }
    return text;
  }

  private async writeClipboardText(text: string): Promise<void> {
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    await pasteboard.getSystemPasteboard().setData(data);
  }

  private isActive(): boolean {
    return this.status.state === 'running' || this.status.state === 'starting' || this.status.state === 'stopping';
  }

  private statusColor(): string {
    switch (this.status.state) {
      case 'running':
        return this.theme().success;
      case 'starting':
      case 'stopping':
        return this.theme().warning;
      case 'error':
        return this.theme().danger;
      default:
        return this.theme().hint;
    }
  }

  private selectedProfile(): V2Profile | null {
    return this.profileByGuid(this.selectedGuid);
  }

  // ---------------------------------------------------------------------
  // Node list: filtering, sorting, selection
  // ---------------------------------------------------------------------

  private groupChips(): GroupChip[] {
    const chips: GroupChip[] = [];
    const all: GroupChip = new GroupChip();
    all.id = GROUP_ALL;
    all.label = '全部';
    all.count = this.profiles.length;
    chips.push(all);
    const manual: GroupChip = new GroupChip();
    manual.id = GROUP_MANUAL;
    manual.label = '手动导入';
    manual.count = this.profiles.filter((item: V2Profile) => item.groupId === GROUP_MANUAL).length;
    chips.push(manual);
    for (let i = 0; i < this.subscriptions.length; i++) {
      const sub: V2Subscription = this.subscriptions[i];
      const chip: GroupChip = new GroupChip();
      chip.id = sub.id;
      chip.label = sub.name;
      chip.count = this.profiles.filter((item: V2Profile) => item.groupId === sub.id).length;
      chips.push(chip);
    }
    return chips;
  }

  private visibleProfiles(): V2Profile[] {
    const keyword: string = this.searchText.trim().toLowerCase();
    const list: V2Profile[] = this.profiles.filter((item: V2Profile) => {
      if (this.activeGroupId !== GROUP_ALL && item.groupId !== this.activeGroupId) {
        return false;
      }
      if (keyword.length === 0) {
        return true;
      }
      return item.name.toLowerCase().indexOf(keyword) >= 0 ||
        item.address.toLowerCase().indexOf(keyword) >= 0;
    });
    if (this.sortMode === SORT_DEFAULT) {
      return list;
    }
    const sorted: V2Profile[] = list.slice();
    if (this.sortMode === SORT_NAME) {
      sorted.sort((a: V2Profile, b: V2Profile) => a.name.localeCompare(b.name));
      return sorted;
    }
    sorted.sort((a: V2Profile, b: V2Profile) => {
      const aDelay: number = a.delayMs >= 0 ? a.delayMs : Number.MAX_SAFE_INTEGER;
      const bDelay: number = b.delayMs >= 0 ? b.delayMs : Number.MAX_SAFE_INTEGER;
      if (aDelay !== bDelay) {
        return aDelay - bDelay;
      }
      return a.name.localeCompare(b.name);
    });
    return sorted;
  }

  private groupTitle(): string {
    if (this.activeGroupId === GROUP_ALL) {
      return '全部节点';
    }
    if (this.activeGroupId === GROUP_MANUAL) {
      return '手动导入';
    }
    const sub: V2Subscription | undefined =
      this.subscriptions.find((item: V2Subscription) => item.id === this.activeGroupId);
    return sub !== undefined ? sub.name : '全部节点';
  }

  private onNodeSelected(guid: string): void {
    if (this.selectedGuid === guid) {
      return;
    }
    this.selectedGuid = guid;
    this.persistState().catch(() => {
      this.showToast('保存选择失败');
    });
  }

  private delayLabel(item: V2Profile): string {
    if (item.delayMs >= 0) {
      return `${item.delayMs} ms`;
    }
    return item.delayError;
  }

  private delayColor(item: V2Profile): string {
    if (item.delayMs < 0) {
      return this.theme().danger;
    }
    if (item.delayMs < 150) {
      return this.theme().success;
    }
    return item.delayMs < 500 ? this.theme().warning : this.theme().danger;
  }

  private nodeMenu(item: V2Profile): MenuElement[] {
    return [
      {
        value: '测速',
        action: () => {
          this.testOne(item.guid);
        }
      },
      {
        value: '重命名',
        action: () => {
          this.openRenameDialog(item.guid);
        }
      },
      {
        value: '复制分享链接',
        action: () => {
          this.copyShareLink(item.guid);
        }
      },
      {
        value: '删除',
        action: () => {
          this.askDeleteNode(item.guid);
        }
      }
    ];
  }

  private async copyShareLink(guid: string): Promise<void> {
    const profile: V2Profile | null = this.profileByGuid(guid);
    if (profile === null) {
      return;
    }
    const link: string = profileToShareLink(profile);
    if (link.length === 0) {
      this.showToast('生成分享链接失败');
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, link);
      await pasteboard.getSystemPasteboard().setData(data);
      this.showToast('已复制分享链接');
    } catch (error) {
      this.showToast('复制失败: ' + this.describeError(error as Object));
    }
  }

  // ---------------------------------------------------------------------
  // Rename / delete
  // ---------------------------------------------------------------------

  private openRenameDialog(guid: string): void {
    const profile: V2Profile | null = this.profileByGuid(guid);
    if (profile === null) {
      return;
    }
    this.renameIsSubscription = false;
    this.renameGuid = guid;
    this.renameInput = profile.name;
    this.showRename = true;
  }

  private openSubRenameDialog(subId: string): void {
    const sub: V2Subscription | undefined =
      this.subscriptions.find((item: V2Subscription) => item.id === subId);
    if (sub === undefined) {
      return;
    }
    this.renameIsSubscription = true;
    this.renameGuid = subId;
    this.renameInput = sub.name;
    this.showRename = true;
  }

  private confirmRename(): void {
    const name: string = this.renameInput.trim();
    if (name.length === 0) {
      this.showToast(this.renameIsSubscription ? '订阅名称不能为空' : '节点名称不能为空');
      return;
    }
    if (this.renameIsSubscription) {
      const index: number = this.subscriptions.findIndex((item: V2Subscription) =>
        item.id === this.renameGuid);
      if (index < 0) {
        this.showRename = false;
        return;
      }
      const updatedSub: V2Subscription = normalizeSubscription(this.subscriptions[index]);
      updatedSub.name = name;
      const nextSubs: V2Subscription[] = this.subscriptions.slice();
      nextSubs[index] = updatedSub;
      this.subscriptions = nextSubs;
      this.showRename = false;
      this.persistState().catch(() => {
        this.showToast('保存订阅失败');
      });
      return;
    }
    const profile: V2Profile | null = this.profileByGuid(this.renameGuid);
    if (profile === null) {
      this.showRename = false;
      return;
    }
    const updated: V2Profile = normalizeProfile(profile);
    updated.name = name;
    this.replaceProfile(updated);
    this.showRename = false;
    this.persistState().catch(() => {
      this.showToast('保存节点失败');
    });
  }

  private askDeleteNode(guid: string): void {
    const profile: V2Profile | null = this.profileByGuid(guid);
    if (profile === null) {
      return;
    }
    this.confirmKind = CONFIRM_NODE;
    this.confirmTargetId = guid;
    this.confirmText = `删除节点「${profile.name}」？`;
  }

  private askDeleteSubscription(subId: string): void {
    const sub: V2Subscription | undefined =
      this.subscriptions.find((item: V2Subscription) => item.id === subId);
    if (sub === undefined) {
      return;
    }
    const count: number = this.profiles.filter((item: V2Profile) => item.groupId === subId).length;
    this.confirmKind = CONFIRM_SUBSCRIPTION;
    this.confirmTargetId = subId;
    this.confirmText = `删除订阅「${sub.name}」及其 ${count} 个节点？`;
  }

  private confirmDelete(): void {
    const kind: string = this.confirmKind;
    const target: string = this.confirmTargetId;
    const restorePayload: BackupPayload | null = this.pendingRestore;
    this.confirmKind = '';
    this.confirmTargetId = '';
    this.confirmText = '';
    this.pendingRestore = null;
    if (kind === CONFIRM_NODE) {
      this.removeProfile(target);
    } else if (kind === CONFIRM_SUBSCRIPTION) {
      this.removeSubscription(target);
    } else if (kind === CONFIRM_RESTORE && restorePayload !== null) {
      this.applyRestore(restorePayload).catch(() => {
        this.showToast('恢复备份失败');
      });
    }
  }

  private removeProfile(guid: string): void {
    const remaining: V2Profile[] = this.profiles.filter((item: V2Profile) => item.guid !== guid);
    this.profiles = remaining;
    if (this.selectedGuid === guid) {
      this.ensureConsistentSelection();
    }
    this.persistState().catch(() => {
      this.showToast('保存节点失败');
    });
    this.showToast('已删除节点');
  }

  private removeSubscription(subId: string): void {
    const removedNodes: number = this.profiles.filter((item: V2Profile) => item.groupId === subId).length;
    this.subscriptions = this.subscriptions.filter((item: V2Subscription) => item.id !== subId);
    this.profiles = this.profiles.filter((item: V2Profile) => item.groupId !== subId);
    if (this.activeGroupId === subId) {
      this.activeGroupId = GROUP_ALL;
    }
    if (this.selectedGuid.length > 0 && this.profileByGuid(this.selectedGuid) === null) {
      this.ensureConsistentSelection();
    }
    this.persistState().catch(() => {
      this.showToast('保存订阅失败');
    });
    this.showToast(`已删除订阅及 ${removedNodes} 个节点`);
  }

  // ---------------------------------------------------------------------
  // Real-delay test
  // ---------------------------------------------------------------------

  private async testOne(guid: string): Promise<void> {
    if (this.testing) {
      this.showToast('测速正在进行中');
      return;
    }
    const profile: V2Profile | null = this.profileByGuid(guid);
    if (profile === null) {
      return;
    }
    this.testing = true;
    this.testProgress = '测速中 1/1';
    const outcome: DelayOutcome = await testProfileDelay(profile, this.filesDir());
    this.testing = false;
    this.testProgress = '';
    const current: V2Profile | null = this.profileByGuid(guid);
    if (current === null) {
      return;
    }
    const updated: V2Profile = normalizeProfile(current);
    updated.delayMs = outcome.ok ? outcome.delayMs : -2;
    updated.delayError = outcome.ok ? '' : outcome.error;
    this.replaceProfile(updated);
    await this.persistState();
    this.showToast(outcome.ok ? `「${current.name}」延迟 ${outcome.delayMs} ms` : `「${current.name}」测速失败: ${outcome.error}`);
  }

  private async testAllVisible(): Promise<void> {
    if (this.testing) {
      return;
    }
    const targets: V2Profile[] = this.visibleProfiles();
    if (targets.length === 0) {
      this.showToast('没有可测速的节点');
      return;
    }
    this.testing = true;
    let succeeded: number = 0;
    let failed: number = 0;
    for (let i = 0; i < targets.length; i++) {
      this.testProgress = `测速中 ${i + 1}/${targets.length}`;
      const outcome: DelayOutcome = await testProfileDelay(targets[i], this.filesDir());
      if (outcome.ok) {
        succeeded += 1;
      } else {
        failed += 1;
      }
      // The node may have been renamed or deleted while the test was running.
      const current: V2Profile | null = this.profileByGuid(targets[i].guid);
      if (current !== null) {
        const updated: V2Profile = normalizeProfile(current);
        updated.delayMs = outcome.ok ? outcome.delayMs : -2;
        updated.delayError = outcome.ok ? '' : outcome.error;
        this.replaceProfile(updated);
      }
    }
    this.testing = false;
    this.testProgress = '';
    await this.persistState();
    this.showToast(`测速完成：成功 ${succeeded}，失败 ${failed}`);
  }

  // ---------------------------------------------------------------------
  // Manual import
  // ---------------------------------------------------------------------

  private openImportPanel(): void {
    this.importText = '';
    this.showImport = true;
  }

  private closeImportPanel(): void {
    this.showImport = false;
  }

  private async pasteClipboardToImport(): Promise<void> {
    try {
      const text: string | null = await this.readClipboardText();
      if (text === null) {
        return;
      }
      if (text.trim().length === 0) {
        this.showToast('剪贴板为空，没有可粘贴的链接');
        return;
      }
      this.importText = text;
    } catch (error) {
      this.showToast('读取剪贴板失败: ' + this.describeError(error as Object));
    }
  }

  /**
   * Imports share links and subscription URLs in one go: http(s) lines are
   * fetched as subscriptions, everything else goes through the share-link
   * parser (vmess/vless/ss/trojan/...).
   */
  private async confirmImport(): Promise<void> {
    const text: string = this.importText.trim();
    if (text.length === 0) {
      this.showToast('请先粘贴分享链接');
      return;
    }
    const lines: string[] = text.split(/\r?\n/);
    const linkLines: string[] = [];
    const subUrls: string[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      if (isSupportedSubscriptionUrl(line)) {
        if (subUrls.indexOf(line) < 0) {
          subUrls.push(line);
        }
      } else {
        linkLines.push(line);
      }
    }
    const outcome: ImportOutcome = importShareText(linkLines.join('\n'), this.profiles);
    if (outcome.added.length > 0) {
      const merged: V2Profile[] = this.profiles.concat(outcome.added);
      this.profiles = merged;
      if (this.selectedGuid.length === 0) {
        this.selectedGuid = outcome.added[0].guid;
      }
      // Manual imports belong to the manual group; make sure they are visible.
      if (this.activeGroupId !== GROUP_ALL && this.activeGroupId !== GROUP_MANUAL) {
        this.activeGroupId = GROUP_MANUAL;
      }
      this.persistState().catch(() => {
        this.showToast('保存节点失败');
      });
    }
    let addedSubs: number = 0;
    let failedSubs: number = 0;
    let duplicateSubs: number = 0;
    let firstSubError: string = '';
    const importBusy: boolean = this.subBusy;
    if (subUrls.length > 0 && !importBusy) {
      this.subBusy = true;
      for (let i = 0; i < subUrls.length; i++) {
        const url: string = subUrls[i];
        if (this.subscriptions.findIndex((item: V2Subscription) => item.url === url) >= 0) {
          duplicateSubs++;
          continue;
        }
        const subName: string = defaultSubscriptionName(url);
        const sub: V2Subscription = new V2Subscription();
        sub.id = newSubscriptionId();
        sub.name = subName;
        sub.url = url;
        this.subscriptions = this.subscriptions.concat([sub]);
        this.subBusyLabel = `正在拉取订阅（${i + 1}/${subUrls.length}）「${subName}」…`;
        const ok: boolean = await this.performSubscriptionUpdate(sub.id, false);
        if (ok) {
          addedSubs++;
        } else {
          failedSubs++;
          const saved: V2Subscription | undefined =
            this.subscriptions.find((item: V2Subscription) => item.id === sub.id);
          if (firstSubError.length === 0 && saved !== undefined && saved.lastError.length > 0) {
            firstSubError = saved.lastError;
          }
        }
      }
      this.subBusy = false;
      this.subBusyLabel = '';
    }
    this.showImport = false;
    if (subUrls.length > 0) {
      this.activeTab = TAB_SUBSCRIPTIONS;
      this.searchText = '';
    }
    const parts: string[] = [];
    if (outcome.added.length > 0) {
      let message: string = `已导入 ${outcome.added.length} 个节点`;
      if (outcome.duplicateCount > 0) {
        message += `，跳过 ${outcome.duplicateCount} 个重复节点`;
      }
      parts.push(message);
    } else if (outcome.duplicateCount > 0) {
      parts.push('所有节点均已存在');
    } else if (outcome.errors.length > 0 && subUrls.length === 0) {
      const reason: string = outcome.errors.length > 0 ? outcome.errors[0] : '无法识别的分享链接';
      parts.push(`导入失败: ${reason}`);
    }
    if (addedSubs > 0) {
      parts.push(`已添加 ${addedSubs} 个订阅`);
    }
    if (failedSubs > 0) {
      parts.push(`${failedSubs} 个订阅拉取失败` + (firstSubError.length > 0 ? `（${firstSubError}）` : ''));
    }
    if (duplicateSubs > 0) {
      parts.push(`跳过 ${duplicateSubs} 个已存在的订阅`);
    }
    if (parts.length === 0) {
      parts.push(importBusy && subUrls.length > 0 ? '订阅更新正在进行中，请稍后重试' : '没有可导入的内容');
    }
    this.showToast(parts.join('；'));
  }

  // ---------------------------------------------------------------------
  // Subscriptions
  // ---------------------------------------------------------------------

  private openSubDialog(): void {
    this.subNameInput = '';
    this.subUrlInput = '';
    this.subBusy = false;
    this.subBusyLabel = '';
    this.showSubDialog = true;
  }

  private nodeCountOfSubscription(subId: string): number {
    return this.profiles.filter((item: V2Profile) => item.groupId === subId).length;
  }

  private async confirmAddSubscription(): Promise<void> {
    if (this.subBusy) {
      return;
    }
    const url: string = this.subUrlInput.trim();
    if (!isSupportedSubscriptionUrl(url)) {
      this.showToast('订阅地址必须以 http:// 或 https:// 开头');
      return;
    }
    if (this.subscriptions.findIndex((item: V2Subscription) => item.url === url) >= 0) {
      this.showToast('该订阅已存在');
      return;
    }
    const name: string = this.subNameInput.trim().length > 0 ?
      this.subNameInput.trim() : defaultSubscriptionName(url);
    const sub: V2Subscription = new V2Subscription();
    sub.id = newSubscriptionId();
    sub.name = name;
    sub.url = url;
    this.subscriptions = this.subscriptions.concat([sub]);
    this.subBusy = true;
    this.subBusyLabel = `正在拉取「${name}」…`;
    const ok: boolean = await this.performSubscriptionUpdate(sub.id, false);
    this.subBusy = false;
    this.subBusyLabel = '';
    this.showSubDialog = false;
    this.subNameInput = '';
    this.subUrlInput = '';
    if (ok) {
      this.activeGroupId = sub.id;
      this.activeTab = TAB_NODES;
      this.searchText = '';
      this.showToast(`订阅「${name}」已添加，节点已更新`);
    } else {
      const saved: V2Subscription | undefined =
        this.subscriptions.find((item: V2Subscription) => item.id === sub.id);
      const reason: string = saved !== undefined && saved.lastError.length > 0 ? saved.lastError : '未知错误';
      this.showToast(`订阅已保存，但拉取失败: ${reason}`);
    }
  }

  private updateSubscriptionById(subId: string): void {
    if (this.subBusy) {
      return;
    }
    this.performSubscriptionUpdate(subId, true).catch(() => {
      this.showToast('更新订阅异常');
    });
  }

  /**
   * Downloads and reconciles one subscription, then persists everything.
   * `announce` shows a toast with the outcome; used for explicit updates.
   */
  private async performSubscriptionUpdate(subId: string, announce: boolean): Promise<boolean> {
    const index: number = this.subscriptions.findIndex((item: V2Subscription) => item.id === subId);
    if (index < 0) {
      return false;
    }
    const sub: V2Subscription = normalizeSubscription(this.subscriptions[index]);
    if (announce) {
      this.subBusy = true;
      this.subBusyLabel = `正在更新「${sub.name}」…`;
    }
    const groupExisting: V2Profile[] = this.profiles.filter((item: V2Profile) => item.groupId === subId);
    const result: SubscriptionUpdateResult = await updateSubscription(sub, groupExisting);
    if (announce) {
      this.subBusy = false;
      this.subBusyLabel = '';
    }
    // The subscription may have been deleted while the request was in flight.
    const stillIndex: number = this.subscriptions.findIndex((item: V2Subscription) => item.id === subId);
    if (stillIndex < 0) {
      return false;
    }
    const updatedSub: V2Subscription = normalizeSubscription(this.subscriptions[stillIndex]);
    if (!result.ok) {
      updatedSub.lastError = result.error;
      const subs: V2Subscription[] = this.subscriptions.slice();
      subs[stillIndex] = updatedSub;
      this.subscriptions = subs;
      await this.persistState();
      if (announce) {
        this.showToast(`更新失败: ${result.error}`);
      }
      return false;
    }
    const others: V2Profile[] = this.profiles.filter((item: V2Profile) => item.groupId !== subId);
    this.profiles = others.concat(result.nodes);
    updatedSub.updatedAt = Date.now();
    updatedSub.lastError = '';
    updatedSub.upload = result.userInfo.upload;
    updatedSub.download = result.userInfo.download;
    updatedSub.total = result.userInfo.total;
    updatedSub.expire = result.userInfo.expire;
    const subs: V2Subscription[] = this.subscriptions.slice();
    subs[stillIndex] = updatedSub;
    this.subscriptions = subs;
    this.ensureConsistentSelection();
    this.ensureActiveGroup();
    await this.persistState();
    if (announce) {
      this.showToast(`「${updatedSub.name}」已更新：共 ${result.nodes.length} 个节点` +
        `（新增 ${result.addedCount}，移除 ${result.removedCount}）`);
    }
    return true;
  }

  private updateAllSubscriptions(): void {
    if (this.subBusy) {
      return;
    }
    if (this.subscriptions.length === 0) {
      this.showToast('还没有订阅');
      return;
    }
    this.runUpdateAllSubscriptions().catch(() => {
      this.subBusy = false;
      this.subBusyLabel = '';
      this.showToast('更新订阅异常');
    });
  }

  /** Updates every subscription sequentially and reports one summary toast. */
  private async runUpdateAllSubscriptions(): Promise<void> {
    const ids: string[] = this.subscriptions.map((item: V2Subscription) => item.id);
    const total: number = ids.length;
    let okCount: number = 0;
    let failCount: number = 0;
    this.subBusy = true;
    for (let i = 0; i < total; i++) {
      const sub: V2Subscription | undefined =
        this.subscriptions.find((item: V2Subscription) => item.id === ids[i]);
      const name: string = sub !== undefined ? sub.name : '';
      this.subBusyLabel = `正在更新订阅（${i + 1}/${total}）：${name}`;
      const ok: boolean = await this.performSubscriptionUpdate(ids[i], false);
      if (ok) {
        okCount++;
      } else {
        failCount++;
      }
    }
    this.subBusy = false;
    this.subBusyLabel = '';
    this.showToast(`全部更新完成：成功 ${okCount}，失败 ${failCount}`);
  }

  private openGroup(groupId: string): void {
    this.activeGroupId = groupId;
    this.activeTab = TAB_NODES;
    this.persistState().catch(() => {
      // group selection is a UI preference; failure to persist is not fatal
    });
  }

  // ---------------------------------------------------------------------
  // Connect / disconnect
  // ---------------------------------------------------------------------

  private onPrimaryClick(): void {
    if (this.busy) {
      return;
    }
    if (this.isActive()) {
      this.disconnect().catch(() => {
        this.busy = false;
        this.showToast('断开失败');
      });
      return;
    }
    const profile: V2Profile | null = this.selectedProfile();
    if (profile === null) {
      this.showToast('请先选择一个节点');
      return;
    }
    this.connect(profile).catch(() => {
      this.busy = false;
      this.showToast('启动失败');
    });
  }

  private async connect(profile: V2Profile): Promise<void> {
    this.busy = true;
    const outboundJson: string = buildRuntimeOutbound(profile, this.settings);
    const parameters: Record<string, Object> = {};
    parameters[VPN_COMMAND_KEY] = VPN_COMMAND_START;
    parameters[VPN_PARAM_OUTBOUND] = outboundJson;
    parameters[VPN_PARAM_PROFILE_NAME] = profile.name;
    parameters[VPN_PARAM_MTU] = clampMtu(this.settings.mtu);
    parameters[VPN_PARAM_SETTINGS] = JSON.stringify(this.settings);
    const want: Want = {
      bundleName: VPN_BUNDLE_NAME,
      abilityName: VPN_ABILITY_NAME,
      parameters: parameters
    };
    try {
      await vpnExtension.startVpnExtensionAbility(want);
    } catch (error) {
      this.busy = false;
      const message: string = this.describeError(error);
      this.status = {
        state: 'error',
        message: `拉起 VPN 扩展失败: ${message}`,
        profileName: profile.name,
        uploadBytes: 0,
        downloadBytes: 0,
        updatedAt: Date.now()
      };
      this.showToast('启动 VPN 扩展失败');
      return;
    }
    this.busy = false;
  }

  private async disconnect(): Promise<void> {
    this.busy = true;
    const parameters: Record<string, Object> = {};
    parameters[VPN_COMMAND_KEY] = VPN_COMMAND_STOP;
    const want: Want = {
      bundleName: VPN_BUNDLE_NAME,
      abilityName: VPN_ABILITY_NAME,
      parameters: parameters
    };
    try {
      await vpnExtension.startVpnExtensionAbility(want);
    } catch (error) {
      this.busy = false;
      this.showToast(`断开失败: ${this.describeError(error)}`);
      return;
    }
    this.busy = false;
  }

  private describeError(error: Object): string {
    if (error === null || error === undefined) {
      return '未知错误';
    }
    try {
      const json: string = JSON.stringify(error);
      return json.length > 200 ? json.substring(0, 200) : json;
    } catch (err) {
      return error.toString();
    }
  }

  // ---------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------

  /** Copies saved settings into the editable form fields. */
  private applySettingsDraft(source: AppSettings): void {
    this.setProxyOnly = source.proxyOnly;
    this.setBypassLan = source.bypassLan;
    this.setDomainStrategy = source.domainStrategy;
    this.setDnsServer = source.dnsServer;
    this.setSniffing = source.sniffing;
    this.setSniffRouteOnly = source.sniffRouteOnly;
    this.setMuxEnabled = source.muxEnabled;
    this.setMuxConcurrency = source.muxConcurrency.toString();
    this.setMtu = source.mtu.toString();
    this.setPerAppMode = source.perAppMode;
    this.setExcludedApps = source.excludedApps.join('\n');
    this.setIncludedApps = source.includedApps.join('\n');
    this.setThemeMode = source.themeMode;
    const rules: RouteRule[] = [];
    for (let i = 0; i < source.rules.length; i++) {
      rules.push(cloneRule(source.rules[i]));
    }
    this.draftRules = rules;
    this.ruleKind = RULE_KIND_DOMAIN;
    this.ruleAction = RULE_ACTION_PROXY;
    this.ruleValue = '';
  }

  /** Reads the form fields back into a settings object (not yet validated). */
  private collectSettingsDraft(): AppSettings {
    const next: AppSettings = new AppSettings();
    next.proxyOnly = this.setProxyOnly;
    next.bypassLan = this.setBypassLan;
    next.domainStrategy = this.setDomainStrategy;
    next.dnsServer = this.setDnsServer.trim();
    next.sniffing = this.setSniffing;
    next.sniffRouteOnly = this.setSniffRouteOnly;
    next.muxEnabled = this.setMuxEnabled;
    next.muxConcurrency = Number(this.setMuxConcurrency.trim());
    next.mtu = Number(this.setMtu.trim());
    next.perAppMode = this.setPerAppMode;
    next.excludedApps = splitList(this.setExcludedApps);
    next.includedApps = splitList(this.setIncludedApps);
    next.themeMode = this.setThemeMode;
    const rules: RouteRule[] = [];
    for (let i = 0; i < this.draftRules.length; i++) {
      rules.push(cloneRule(this.draftRules[i]));
    }
    next.rules = rules;
    return next;
  }

  private async saveSettingsDraft(): Promise<void> {
    const candidate: AppSettings = this.collectSettingsDraft();
    const error: string = validateSettings(candidate);
    if (error.length > 0) {
      this.showToast(error);
      return;
    }
    const normalized: AppSettings = normalizeSettings(candidate);
    this.settings = normalized;
    this.applySettingsDraft(normalized);
    const ok: boolean = await this.persistState();
    this.showToast(ok ? '设置已保存' : '保存设置失败');
  }

  private resetSettingsDraft(): void {
    this.applySettingsDraft(new AppSettings());
    this.showToast('已恢复默认值，点击「保存设置」后生效');
  }

  private applySettingsChoice(group: string, value: number): void {
    if (group === 'mode') {
      this.setProxyOnly = value === 1;
    } else if (group === 'perapp') {
      this.setPerAppMode = value === 0 ? PER_APP_OFF : (value === 1 ? PER_APP_EXCLUDE : PER_APP_ONLY);
    } else if (group === 'strategy') {
      this.setDomainStrategy = value === 0 ? DOMAIN_STRATEGY_AS_IS :
        (value === 1 ? DOMAIN_STRATEGY_IP_IF_NON_MATCH : DOMAIN_STRATEGY_IP_ON_DEMAND);
    } else if (group === 'kind') {
      this.ruleKind = value === 0 ? RULE_KIND_DOMAIN : (value === 1 ? RULE_KIND_IP : RULE_KIND_KEYWORD);
    } else if (group === 'action') {
      this.ruleAction = value === 0 ? RULE_ACTION_PROXY : (value === 1 ? RULE_ACTION_DIRECT : RULE_ACTION_BLOCK);
    } else if (group === 'theme') {
      this.setThemeMode = value === 0 ? THEME_SYSTEM : (value === 1 ? THEME_LIGHT : THEME_DARK);
    }
  }

  // ---------------------------------------------------------------------
  // Export / backup / restore (clipboard based)
  // ---------------------------------------------------------------------

  private async exportAllShareLinks(): Promise<void> {
    if (this.profiles.length === 0) {
      this.showToast('没有可导出的节点');
      return;
    }
    const links: string[] = [];
    for (let i = 0; i < this.profiles.length; i++) {
      const link: string = profileToShareLink(this.profiles[i]);
      if (link.length > 0) {
        links.push(link);
      }
    }
    const text: string = joinExportLinks(links);
    if (text.length === 0) {
      this.showToast('没有可导出的节点');
      return;
    }
    try {
      await this.writeClipboardText(text);
      this.showToast(`已复制 ${links.length} 个节点的分享链接`);
    } catch (error) {
      this.showToast('复制失败: ' + this.describeError(error as Object));
    }
  }

  private async copyBackupJson(): Promise<void> {
    const state: StoredState = new StoredState();
    state.profiles = this.profiles;
    state.subscriptions = this.subscriptions;
    state.selectedGuid = this.selectedGuid;
    state.activeGroupId = this.activeGroupId;
    state.settings = this.settings;
    try {
      const json: string = buildBackupJson(state, Date.now());
      await this.writeClipboardText(json);
      this.showToast(`已复制备份到剪贴板（${this.profiles.length} 个节点，${this.subscriptions.length} 个订阅）`);
    } catch (error) {
      this.showToast('备份失败: ' + this.describeError(error as Object));
    }
  }

  private async restoreFromClipboard(): Promise<void> {
    try {
      const text: string | null = await this.readClipboardText();
      if (text === null) {
        return;
      }
      if (text.trim().length === 0) {
        this.showToast('剪贴板为空，没有可恢复的备份');
        return;
      }
      const result: BackupParseResult = parseBackupJson(text);
      if (!result.ok) {
        this.showToast('恢复失败: ' + result.error);
        return;
      }
      this.pendingRestore = result.payload;
      this.confirmKind = CONFIRM_RESTORE;
      this.confirmTargetId = '';
      this.confirmText = `恢复备份将覆盖当前的 ${this.profiles.length} 个节点、${this.subscriptions.length} 个订阅和全部设置，是否继续？`;
    } catch (error) {
      this.showToast('读取剪贴板失败: ' + this.describeError(error as Object));
    }
  }

  /**
   * Replaces the in-memory state with a parsed backup and persists it. When
   * saving fails every in-memory field (including the settings draft) is
   * rolled back so the page keeps showing the previous data.
   */
  private async applyRestore(payload: BackupPayload): Promise<void> {
    const oldProfiles: V2Profile[] = this.profiles;
    const oldSubs: V2Subscription[] = this.subscriptions;
    const oldSelected: string = this.selectedGuid;
    const oldGroup: string = this.activeGroupId;
    const oldSettings: AppSettings = this.settings;
    const oldTab: number = this.activeTab;
    this.profiles = payload.profiles;
    this.subscriptions = payload.subscriptions;
    this.selectedGuid = payload.selectedGuid;
    this.activeGroupId = payload.activeGroupId;
    this.settings = payload.settings;
    this.applySettingsDraft(payload.settings);
    this.ensureConsistentSelection();
    this.ensureActiveGroup();
    const ok: boolean = await this.persistState();
    if (!ok) {
      this.profiles = oldProfiles;
      this.subscriptions = oldSubs;
      this.selectedGuid = oldSelected;
      this.activeGroupId = oldGroup;
      this.settings = oldSettings;
      this.applySettingsDraft(oldSettings);
      this.activeTab = oldTab;
      this.showToast('恢复失败，已保留原有数据');
      return;
    }
    this.activeTab = TAB_NODES;
    this.searchText = '';
    this.showToast(`已恢复 ${payload.profiles.length} 个节点、${payload.subscriptions.length} 个订阅`);
  }

  private addDraftRule(): void {
    const value: string = this.ruleValue.trim();
    if (value.length === 0) {
      this.showToast('请输入规则的值');
      return;
    }
    if (this.draftRules.length >= ROUTE_RULE_MAX) {
      this.showToast(`自定义规则最多 ${ROUTE_RULE_MAX} 条`);
      return;
    }
    if (!isValidRuleValue(this.ruleKind, value)) {
      if (this.ruleKind === RULE_KIND_IP) {
        this.showToast('请输入有效的 IP 或 CIDR，如 1.1.1.1 或 10.0.0.0/8');
      } else if (this.ruleKind === RULE_KIND_KEYWORD) {
        this.showToast('关键词只能包含字母、数字、点、下划线和连字符');
      } else {
        this.showToast('请输入有效的域名，如 example.com');
      }
      return;
    }
    const rule: RouteRule = new RouteRule();
    rule.id = newRuleId();
    rule.kind = this.ruleKind;
    rule.value = this.ruleKind === RULE_KIND_IP ? value : value.toLowerCase();
    rule.action = this.ruleAction;
    this.draftRules = this.draftRules.concat([rule]);
    this.ruleValue = '';
  }

  private removeDraftRule(id: string): void {
    this.draftRules = this.draftRules.filter((rule: RouteRule) => rule.id !== id);
  }

  private ruleKindLabel(kind: string): string {
    if (kind === RULE_KIND_IP) {
      return 'IP';
    }
    if (kind === RULE_KIND_KEYWORD) {
      return '关键词';
    }
    return '域名';
  }

  private ruleActionLabel(action: string): string {
    if (action === RULE_ACTION_DIRECT) {
      return '直连';
    }
    if (action === RULE_ACTION_BLOCK) {
      return '拦截';
    }
    return '代理';
  }

  private rulePlaceholder(): string {
    if (this.ruleKind === RULE_KIND_IP) {
      return '如 10.0.0.0/8';
    }
    if (this.ruleKind === RULE_KIND_KEYWORD) {
      return '如 google';
    }
    return '如 example.com';
  }

  private modeLabel(): string {
    if (this.settings.proxyOnly) {
      return '仅代理模式 · SOCKS5 127.0.0.1:10808';
    }
    let label: string = `VPN 模式 · MTU ${this.settings.mtu}`;
    if (this.settings.perAppMode === PER_APP_ONLY) {
      label += ' · 仅代理选中应用';
    } else if (this.settings.perAppMode === PER_APP_EXCLUDE) {
      label += ' · 排除选中应用';
    }
    return label;
  }

  // ---------------------------------------------------------------------
  // UI builders
  // ---------------------------------------------------------------------

  @Builder
  headerBar() {
    Row() {
      Text('V2rayNG')
        .fontSize(22)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
      if (this.coreVersion.length > 0) {
        Text(`Xray ${this.coreVersion}`)
          .fontSize(12)
          .fontColor(this.theme().headerSub)
          .margin({ left: 8 })
      }
      Blank()
      if (this.activeTab === TAB_NODES && !this.isActive()) {
        Button($r('app.string.action_import'))
          .fontSize(14)
          .height(32)
          .fontColor(this.theme().primary)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.openImportPanel();
          })
      }
      if (this.activeTab === TAB_SUBSCRIPTIONS) {
        Button('添加订阅')
          .fontSize(14)
          .height(32)
          .fontColor(this.theme().primary)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.openSubDialog();
          })
      }
      if (this.activeTab === TAB_LOGS) {
        Button($r('app.string.action_clear'))
          .fontSize(14)
          .height(32)
          .fontColor(this.theme().primary)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.clearLog();
          })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(this.theme().primary)
  }

  @Builder
  statusCard() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Circle({ width: 10, height: 10 })
          .fill(this.statusColor())
        Text(stateLabel(this.status.state))
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme().text)
        Blank()
        if (this.status.profileName.length > 0) {
          Text(this.status.profileName)
            .fontSize(13)
            .fontColor(this.theme().subtext)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 170 })
        }
      }
      .width('100%')

      if (this.status.message.length > 0) {
        Text(this.status.message)
          .fontSize(13)
          .fontColor(this.status.state === 'error' ? this.theme().danger : this.theme().subtext)
          .width('100%')
          .textAlign(TextAlign.Start)
      }

      Text(this.modeLabel())
        .fontSize(12)
        .fontColor(this.theme().hint)
        .width('100%')
        .textAlign(TextAlign.Start)

      Row() {
        Column({ space: 2 }) {
          Text($r('app.string.upload_label'))
            .fontSize(12)
            .fontColor(this.theme().hint)
          Text(formatBytes(this.status.uploadBytes))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.theme().text)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text($r('app.string.download_label'))
            .fontSize(12)
            .fontColor(this.theme().hint)
          Text(formatBytes(this.status.downloadBytes))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.theme().text)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Button(this.isActive() ? $r('app.string.action_disconnect') : $r('app.string.action_connect'))
        .width('100%')
        .height(44)
        .fontSize(16)
        .fontColor('#FFFFFF')
        .backgroundColor(this.isActive() ? this.theme().danger : this.theme().primary)
        .enabled(!this.busy)
        .onClick(() => {
          this.onPrimaryClick();
        })
    }
    .padding(16)
    .backgroundColor(this.theme().card)
    .borderRadius(16)
    .width('100%')
  }

  @Builder
  tabButton(label: ResourceStr, tab: number) {
    Text(label)
      .fontSize(15)
      .fontWeight(this.activeTab === tab ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.activeTab === tab ? this.theme().primaryText : this.theme().subtext)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .borderRadius(8)
      .backgroundColor(this.activeTab === tab ? this.theme().primarySoft : '#00FFFFFF')
      .onClick(() => {
        this.activeTab = tab;
        if (tab === TAB_LOGS) {
          this.refreshLog();
        }
      })
  }

  @Builder
  tabBar() {
    Row({ space: 4 }) {
      this.tabButton($r('app.string.tab_nodes'), TAB_NODES)
      this.tabButton('订阅', TAB_SUBSCRIPTIONS)
      this.tabButton($r('app.string.tab_logs'), TAB_LOGS)
      this.tabButton('设置', TAB_SETTINGS)
      Blank()
      if (this.activeTab === TAB_NODES) {
        Text(`${this.profiles.length} 个节点`)
          .fontSize(12)
          .fontColor(this.theme().hint)
      } else if (this.activeTab === TAB_SUBSCRIPTIONS) {
        Text(`${this.subscriptions.length} 个订阅`)
          .fontSize(12)
          .fontColor(this.theme().hint)
      }
    }
    .width('100%')
  }

  // ------------------------------ Nodes ------------------------------

  @Builder
  groupChipItem(chip: GroupChip) {
    Text(`${chip.label}(${chip.count})`)
      .fontSize(13)
      .fontWeight(this.activeGroupId === chip.id ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.activeGroupId === chip.id ? '#FFFFFF' : this.theme().text)
      .backgroundColor(this.activeGroupId === chip.id ? this.theme().primary : this.theme().card)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(14)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ maxWidth: 180 })
      .onClick(() => {
        this.activeGroupId = chip.id;
        this.persistState().catch(() => {
          // UI preference only
        });
      })
  }

  @Builder
  groupChipsBar() {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.groupChips(), (chip: GroupChip) => {
          this.groupChipItem(chip)
        }, (chip: GroupChip) => `${chip.id}_${chip.label}_${chip.count}_${this.activeGroupId === chip.id}`)
      }
      .padding({ left: 0, right: 0, top: 0, bottom: 0 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.None)
    .width('100%')
  }

  @Builder
  sortChip(label: string, mode: number) {
    Text(label)
      .fontSize(13)
      .fontColor(this.sortMode === mode ? this.theme().primaryText : this.theme().subtext)
      .fontWeight(this.sortMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .backgroundColor(this.sortMode === mode ? this.theme().primarySoft : this.theme().card)
      .onClick(() => {
        this.sortMode = mode;
      })
  }

  @Builder
  nodeTools() {
    Column({ space: 8 }) {
      Search({ value: this.searchText, placeholder: '搜索节点名称或地址' })
        .width('100%')
        .height(38)
        .backgroundColor(this.theme().card)
        .placeholderFont({ size: 13 })
        .textFont({ size: 13 })
        .onChange((value: string) => {
          this.searchText = value;
        })
      Row({ space: 6 }) {
        Text('排序')
          .fontSize(12)
          .fontColor(this.theme().hint)
        this.sortChip('默认', SORT_DEFAULT)
        this.sortChip('名称', SORT_NAME)
        this.sortChip('延迟', SORT_DELAY)
        Blank()
        if (this.testing) {
          Text(this.testProgress)
            .fontSize(12)
            .fontColor(this.theme().warning)
        } else {
          Button('测速')
            .type(ButtonType.Capsule)
            .fontSize(13)
            .height(30)
            .fontColor('#FFFFFF')
            .backgroundColor(this.theme().primary)
            .onClick(() => {
              this.testAllVisible();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  @Builder
  nodeItem(item: V2Profile) {
    Row({ space: 6 }) {
      Radio({ value: item.guid, group: 'v2rayng_nodes' })
        .checked(this.selectedGuid === item.guid)
        .onChange((isChecked: boolean) => {
          if (isChecked) {
            this.onNodeSelected(item.guid);
          }
        })
      Column({ space: 4 }) {
        Text(item.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme().text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
        Text(profileSummary(item))
          .fontSize(12)
          .fontColor(this.theme().hint)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.delayLabel(item).length > 0) {
        Text(this.delayLabel(item))
          .fontSize(12)
          .fontColor(this.delayColor(item))
          .maxLines(1)
      }
      Text('⋯')
        .fontSize(20)
        .fontColor(this.theme().subtext)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .bindMenu(this.nodeMenu(item))
    }
    .padding(12)
    .width('100%')
    .backgroundColor(item.guid === this.selectedGuid ? this.theme().selectedBg : this.theme().card)
    .borderRadius(12)
  }

  @Builder
  nodesPanel() {
    Column({ space: 8 }) {
      this.groupChipsBar()
      this.nodeTools()
      if (this.visibleProfiles().length === 0) {
        Column({ space: 8 }) {
          if (this.profiles.length === 0) {
            Text($r('app.string.empty_nodes'))
              .fontSize(14)
              .fontColor(this.theme().hint)
              .textAlign(TextAlign.Center)
            Text('可以在「订阅」中添加订阅地址，或点击右上角「导入」粘贴分享链接')
              .fontSize(12)
              .fontColor(this.theme().hint)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
          } else {
            Text(this.searchText.trim().length > 0 ? '没有匹配的节点' : '该分组暂无节点')
              .fontSize(14)
              .fontColor(this.theme().hint)
              .textAlign(TextAlign.Center)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.visibleProfiles(), (item: V2Profile) => {
            ListItem() {
              this.nodeItem(item)
            }
          }, (item: V2Profile) => `${item.guid}_${item.name}_${item.delayMs}_${item.delayError}_${item.groupId}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  // --------------------------- Subscriptions ---------------------------

  @Builder
  subscriptionItem(sub: V2Subscription) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Text(sub.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.theme().text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(`${this.nodeCountOfSubscription(sub.id)} 个节点`)
          .fontSize(12)
          .fontColor(this.theme().hint)
      }
      .width('100%')

      Text(sub.url)
        .fontSize(12)
        .fontColor(this.theme().hint)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Start)

      Text(`最近更新：${formatTimestamp(sub.updatedAt)}`)
        .fontSize(12)
        .fontColor(this.theme().subtext)
        .width('100%')
        .textAlign(TextAlign.Start)

      if (sub.total > 0) {
        Text(`流量：已用 ${formatBytes(sub.upload + sub.download)} / 总量 ${formatBytes(sub.total)}` +
          (sub.expire > 0 ? ` · 到期 ${formatDay(sub.expire)}` : ''))
          .fontSize(12)
          .fontColor(this.theme().subtext)
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      if (sub.lastError.length > 0) {
        Text(`上次更新失败：${sub.lastError}`)
          .fontSize(12)
          .fontColor(this.theme().danger)
          .width('100%')
          .textAlign(TextAlign.Start)
      }

      Row({ space: 6 }) {
        Button('查看节点')
          .fontSize(13)
          .height(32)
          .fontColor(this.theme().primaryText)
          .backgroundColor(this.theme().primarySoft)
          .onClick(() => {
            this.openGroup(sub.id);
          })
        Blank()
        Button('重命名')
          .fontSize(13)
          .height(32)
          .fontColor(this.theme().primaryText)
          .backgroundColor(this.theme().primarySoft)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.openSubRenameDialog(sub.id);
          })
        Button(this.subBusy ? '更新中' : '更新')
          .fontSize(13)
          .height(32)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().primary)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.updateSubscriptionById(sub.id);
          })
        Button('删除')
          .fontSize(13)
          .height(32)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().danger)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.askDeleteSubscription(sub.id);
          })
      }
      .width('100%')
      .margin({ top: 4 })
    }
    .padding(12)
    .width('100%')
    .backgroundColor(this.theme().card)
    .borderRadius(12)
  }

  @Builder
  subscriptionsPanel() {
    Column({ space: 8 }) {
      if (this.subBusy && this.activeTab === TAB_SUBSCRIPTIONS && this.subBusyLabel.length > 0) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.theme().primaryText)
          Text(this.subBusyLabel)
            .fontSize(13)
            .fontColor(this.theme().subtext)
        }
        .width('100%')
        .padding({ left: 4, right: 4 })
      }
      if (this.subscriptions.length === 0) {
        Column({ space: 10 }) {
          Text('还没有订阅')
            .fontSize(14)
            .fontColor(this.theme().hint)
          Text('点击右上角「添加订阅」，填入订阅地址即可拉取节点')
            .fontSize(12)
            .fontColor(this.theme().hint)
            .textAlign(TextAlign.Center)
            .padding({ left: 24, right: 24 })
          Button('添加订阅')
            .fontSize(14)
            .height(36)
            .fontColor('#FFFFFF')
            .backgroundColor(this.theme().primary)
            .onClick(() => {
              this.openSubDialog();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Row({ space: 8 }) {
          Text(`共 ${this.subscriptions.length} 个订阅`)
            .fontSize(13)
            .fontColor(this.theme().subtext)
          Blank()
          Button(this.subBusy ? '更新中…' : '全部更新')
            .fontSize(13)
            .height(30)
            .fontColor('#FFFFFF')
            .backgroundColor(this.theme().primary)
            .enabled(!this.subBusy)
            .onClick(() => {
              this.updateAllSubscriptions();
            })
        }
        .width('100%')
        .padding({ left: 4, right: 4 })

        List({ space: 8 }) {
          ForEach(this.subscriptions, (sub: V2Subscription) => {
            ListItem() {
              this.subscriptionItem(sub)
            }
          }, (sub: V2Subscription) =>
            `${sub.id}_${sub.name}_${sub.updatedAt}_${sub.lastError}_${sub.total}_${sub.expire}` +
            `_${this.nodeCountOfSubscription(sub.id)}_${this.subBusy}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .layoutWeight(1)
  }

  // ------------------------------ Logs ------------------------------

  @Builder
  logsPanel() {
    Scroll() {
      Text(this.logText.length > 0 ? this.logText : '暂无日志')
        .fontSize(12)
        .fontFamily('monospace')
        .fontColor(this.theme().text)
        .width('100%')
        .textAlign(TextAlign.Start)
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .layoutWeight(1)
    .padding(12)
    .backgroundColor(this.theme().card)
    .borderRadius(12)
    .align(Alignment.TopStart)
  }

  // ----------------------------- Dialogs -----------------------------

  @Builder
  importPanel() {
    Column({ space: 12 }) {
      Text($r('app.string.import_title'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.theme().text)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text($r('app.string.import_hint'))
        .fontSize(12)
        .fontColor(this.theme().subtext)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextArea({ text: this.importText, placeholder: $r('app.string.import_placeholder') })
        .width('100%')
        .height(200)
        .fontSize(13)
        .backgroundColor(this.theme().inputBg)
        .fontColor(this.theme().text)
        .placeholderColor(this.theme().hint)
        .onChange((value: string) => {
          this.importText = value;
        })
      Row() {
        Button('从剪贴板粘贴')
          .fontSize(13)
          .height(34)
          .fontColor(this.theme().primaryText)
          .backgroundColor(this.theme().primarySoft)
          .onClick(() => {
            this.pasteClipboardToImport();
          })
        Blank()
        Text('支持分享链接与 http(s) 订阅地址混合导入')
          .fontSize(11)
          .fontColor(this.theme().hint)
      }
      .width('100%')

      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(this.theme().subtext)
          .backgroundColor(this.theme().chipBg)
          .onClick(() => {
            this.closeImportPanel();
          })
        Button($r('app.string.action_import'))
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().primary)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(this.theme().card)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  @Builder
  subDialogPanel() {
    Column({ space: 12 }) {
      Text('添加订阅')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.theme().text)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text('支持 v2rayNG 分享链接、base64 订阅内容、Clash YAML 与 Xray JSON')
        .fontSize(12)
        .fontColor(this.theme().subtext)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextInput({ text: this.subNameInput, placeholder: '名称（可选，默认使用域名）' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor(this.theme().inputBg)
        .fontColor(this.theme().text)
        .placeholderColor(this.theme().hint)
        .enabled(!this.subBusy)
        .onChange((value: string) => {
          this.subNameInput = value;
        })
      TextInput({ text: this.subUrlInput, placeholder: 'https://example.com/subscribe' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor(this.theme().inputBg)
        .fontColor(this.theme().text)
        .placeholderColor(this.theme().hint)
        .enabled(!this.subBusy)
        .onChange((value: string) => {
          this.subUrlInput = value;
        })
      if (this.subBusy) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.theme().primaryText)
          Text(this.subBusyLabel)
            .fontSize(13)
            .fontColor(this.theme().subtext)
        }
        .width('100%')
      }
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(this.theme().subtext)
          .backgroundColor(this.theme().chipBg)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.showSubDialog = false;
          })
        Button(this.subBusy ? '拉取中…' : $r('app.string.action_add'))
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().primary)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.confirmAddSubscription();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(this.theme().card)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  @Builder
  renameDialogPanel() {
    Column({ space: 12 }) {
      Text(this.renameIsSubscription ? '重命名订阅' : '重命名节点')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.theme().text)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextInput({ text: this.renameInput, placeholder: this.renameIsSubscription ? '订阅名称' : '节点名称' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor(this.theme().inputBg)
        .fontColor(this.theme().text)
        .placeholderColor(this.theme().hint)
        .onChange((value: string) => {
          this.renameInput = value;
        })
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(this.theme().subtext)
          .backgroundColor(this.theme().chipBg)
          .onClick(() => {
            this.showRename = false;
          })
        Button('保存')
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().primary)
          .onClick(() => {
            this.confirmRename();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(this.theme().card)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  @Builder
  confirmDialogPanel() {
    Column({ space: 14 }) {
      Text(this.confirmKind === CONFIRM_RESTORE ? '确认恢复备份' : '确认删除')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.theme().text)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text(this.confirmText)
        .fontSize(14)
        .fontColor(this.theme().subtext)
        .width('100%')
        .textAlign(TextAlign.Start)
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(this.theme().subtext)
          .backgroundColor(this.theme().chipBg)
          .onClick(() => {
            this.confirmKind = '';
            this.confirmTargetId = '';
            this.confirmText = '';
            this.pendingRestore = null;
          })
        Button(this.confirmKind === CONFIRM_RESTORE ? '恢复' : '删除')
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(this.confirmKind === CONFIRM_RESTORE ? this.theme().primary : this.theme().danger)
          .onClick(() => {
            this.confirmDelete();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(this.theme().card)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  // ---------------------------- Settings ------------------------------

  @Builder
  choiceChip(label: string, selected: boolean, group: string, value: number) {
    Text(label)
      .fontSize(12)
      .fontWeight(selected ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(selected ? '#FFFFFF' : this.theme().text)
      .backgroundColor(selected ? this.theme().primary : this.theme().chipBg)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(14)
      .onClick(() => {
        this.applySettingsChoice(group, value);
      })
  }

  @Builder
  settingsCardTitle(title: string) {
    Text(title)
      .fontSize(15)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.theme().text)
      .width('100%')
      .textAlign(TextAlign.Start)
  }

  @Builder
  settingsHint(text: string) {
    Text(text)
      .fontSize(12)
      .fontColor(this.theme().subtext)
      .width('100%')
      .textAlign(TextAlign.Start)
  }

  @Builder
  settingsPanel() {
    Column({ space: 10 }) {
      Scroll() {
        Column({ space: 10 }) {
          if (this.isActive()) {
            Text('当前连接运行中，修改将在下次连接时生效。')
              .fontSize(12)
              .fontColor(this.theme().warning)
              .width('100%')
              .textAlign(TextAlign.Start)
              .padding({ left: 4, right: 4 })
          }

          // 0. Appearance (theme)
          Column({ space: 8 }) {
            this.settingsCardTitle('外观')
            Row({ space: 6 }) {
              this.choiceChip('跟随系统', this.setThemeMode === THEME_SYSTEM, 'theme', 0)
              this.choiceChip('浅色', this.setThemeMode === THEME_LIGHT, 'theme', 1)
              this.choiceChip('深色', this.setThemeMode === THEME_DARK, 'theme', 2)
            }
            .width('100%')
            this.settingsHint('选择后立即预览，「保存设置」后持久化；跟随系统时随设备的深浅色模式切换。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 1. Connection mode
          Column({ space: 8 }) {
            this.settingsCardTitle('连接模式')
            Row({ space: 8 }) {
              this.choiceChip('VPN 模式（全流量）', !this.setProxyOnly, 'mode', 0)
              this.choiceChip('仅代理（SOCKS5）', this.setProxyOnly, 'mode', 1)
            }
            .width('100%')

            this.settingsHint(this.setProxyOnly
              ? '不创建系统 VPN 通道，仅在本机 127.0.0.1:10808 提供 SOCKS5 代理，由应用自行填写代理地址。'
              : '创建系统 VPN 接管全部流量：VPN 虚拟网卡 → tun2socks → 本地 SOCKS5 → Xray → 代理服务器。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 2. Routing
          Column({ space: 8 }) {
            this.settingsCardTitle('路由')
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('绕过局域网与私有地址')
                  .fontSize(13)
                  .fontColor(this.theme().text)
                Text('内置规则：10/8、172.16/12、192.168/16、127/8、169.254/16、100.64/10、224/4 → 直连')
                  .fontSize(11)
                  .fontColor(this.theme().hint)
                  .width('100%')
                  .textAlign(TextAlign.Start)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.setBypassLan })
                .selectedColor(this.theme().primary)
                .onChange((isOn: boolean) => {
                  this.setBypassLan = isOn;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('域名解析策略')
              .fontSize(13)
              .fontColor(this.theme().text)
              .width('100%')
              .textAlign(TextAlign.Start)
            Row({ space: 6 }) {
              this.choiceChip('AsIs', this.setDomainStrategy === DOMAIN_STRATEGY_AS_IS, 'strategy', 0)
              this.choiceChip('IPIfNonMatch', this.setDomainStrategy === DOMAIN_STRATEGY_IP_IF_NON_MATCH, 'strategy', 1)
              this.choiceChip('IPOnDemand', this.setDomainStrategy === DOMAIN_STRATEGY_IP_ON_DEMAND, 'strategy', 2)
            }
            .width('100%')
            this.settingsHint('AsIs：按目标原样匹配；IPIfNonMatch：域名规则未命中时解析出 IP 再匹配；IPOnDemand：匹配前立即解析域名。')

            Row({ space: 6 }) {
              Text('自定义规则')
                .fontSize(13)
                .fontColor(this.theme().text)
              Text('（从上到下优先匹配）')
                .fontSize(11)
                .fontColor(this.theme().hint)
              Blank()
              Text(`${this.draftRules.length}/${ROUTE_RULE_MAX}`)
                .fontSize(11)
                .fontColor(this.theme().hint)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.draftRules.length === 0) {
              Text('暂无自定义规则')
                .fontSize(12)
                .fontColor(this.theme().hint)
                .width('100%')
                .textAlign(TextAlign.Start)
            }
            ForEach(this.draftRules, (rule: RouteRule) => {
              Row({ space: 6 }) {
                Text(`${this.ruleKindLabel(rule.kind)} · ${rule.value}`)
                  .fontSize(12)
                  .fontColor(this.theme().text)
                  .layoutWeight(1)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.Start)
                Text(this.ruleActionLabel(rule.action))
                  .fontSize(11)
                  .fontColor(this.theme().primaryText)
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(this.theme().primarySoft)
                  .borderRadius(8)
                Button('删除')
                  .type(ButtonType.Capsule)
                  .fontSize(11)
                  .height(26)
                  .fontColor(this.theme().danger)
                  .backgroundColor(this.theme().dangerSoft)
                  .onClick(() => {
                    this.removeDraftRule(rule.id);
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }, (rule: RouteRule) => `${rule.id}_${rule.kind}_${rule.value}_${rule.action}`)

            Text('新增规则')
              .fontSize(12)
              .fontColor(this.theme().subtext)
              .width('100%')
              .textAlign(TextAlign.Start)
            Row({ space: 6 }) {
              this.choiceChip('域名', this.ruleKind === RULE_KIND_DOMAIN, 'kind', 0)
              this.choiceChip('IP/CIDR', this.ruleKind === RULE_KIND_IP, 'kind', 1)
              this.choiceChip('关键词', this.ruleKind === RULE_KIND_KEYWORD, 'kind', 2)
            }
            .width('100%')
            Row({ space: 6 }) {
              this.choiceChip('代理', this.ruleAction === RULE_ACTION_PROXY, 'action', 0)
              this.choiceChip('直连', this.ruleAction === RULE_ACTION_DIRECT, 'action', 1)
              this.choiceChip('拦截', this.ruleAction === RULE_ACTION_BLOCK, 'action', 2)
            }
            .width('100%')
            Row({ space: 6 }) {
              TextInput({ text: this.ruleValue, placeholder: this.rulePlaceholder() })
                .layoutWeight(1)
                .height(36)
                .fontSize(12)
                .backgroundColor(this.theme().inputBg)
                .fontColor(this.theme().text)
                .placeholderColor(this.theme().hint)
                .onChange((value: string) => {
                  this.ruleValue = value;
                })
              Button('添加')
                .type(ButtonType.Capsule)
                .fontSize(12)
                .height(32)
                .fontColor('#FFFFFF')
                .backgroundColor(this.theme().primary)
                .onClick(() => {
                  this.addDraftRule();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            this.settingsHint('域名规则同时匹配子域名；关键词按正则匹配域名中的任意位置；修改规则后点击底部「保存设置」生效。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 3. DNS
          Column({ space: 8 }) {
            this.settingsCardTitle('DNS')
            Row({ space: 8 }) {
              Text('DNS 服务器')
                .fontSize(13)
                .fontColor(this.theme().text)
                .layoutWeight(1)
              TextInput({ text: this.setDnsServer, placeholder: '1.1.1.1' })
                .width(170)
                .height(36)
                .fontSize(13)
                .backgroundColor(this.theme().inputBg)
                .fontColor(this.theme().text)
                .placeholderColor(this.theme().hint)
                .onChange((value: string) => {
                  this.setDnsServer = value;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            this.settingsHint('支持 IPv4 / IPv6。下发给系统 VPN（dnsAddresses），同时作为 Xray 内置 DNS 的上游服务器，默认 1.1.1.1。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 4. Sniffing
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('域名嗅探')
                  .fontSize(13)
                  .fontColor(this.theme().text)
                Text('从 TLS / HTTP / QUIC 握手中提取域名')
                  .fontSize(11)
                  .fontColor(this.theme().hint)
                  .width('100%')
                  .textAlign(TextAlign.Start)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.setSniffing })
                .selectedColor(this.theme().primary)
                .onChange((isOn: boolean) => {
                  this.setSniffing = isOn;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            if (this.setSniffing) {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text('仅用于路由（routeOnly）')
                    .fontSize(13)
                    .fontColor(this.theme().text)
                  Text('开启后只把嗅探到的域名用于路由匹配，不替换出站目标地址')
                    .fontSize(11)
                    .fontColor(this.theme().hint)
                    .width('100%')
                    .textAlign(TextAlign.Start)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.setSniffRouteOnly })
                  .selectedColor(this.theme().primary)
                  .onChange((isOn: boolean) => {
                    this.setSniffRouteOnly = isOn;
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 5. MUX
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('启用 MUX 多路复用')
                .fontSize(13)
                .fontColor(this.theme().text)
                .layoutWeight(1)
                .textAlign(TextAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.setMuxEnabled })
                .selectedColor(this.theme().primary)
                .onChange((isOn: boolean) => {
                  this.setMuxEnabled = isOn;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            if (this.setMuxEnabled) {
              Row({ space: 8 }) {
                Text('并发数')
                  .fontSize(13)
                  .fontColor(this.theme().text)
                  .layoutWeight(1)
                TextInput({ text: this.setMuxConcurrency })
                  .type(InputType.Number)
                  .width(110)
                  .height(36)
                  .fontSize(13)
                  .backgroundColor(this.theme().inputBg)
                  .fontColor(this.theme().text)
                  .placeholderColor(this.theme().hint)
                  .onChange((value: string) => {
                    this.setMuxConcurrency = value;
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            this.settingsHint('写入代理出站的 mux 配置，适用于 VLESS / VMess / Trojan / Shadowsocks 等基于 TCP 的协议；并发数范围 1–1024，默认 8。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 6. MTU
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('TUN MTU')
                .fontSize(13)
                .fontColor(this.theme().text)
                .layoutWeight(1)
                .textAlign(TextAlign.Start)
              TextInput({ text: this.setMtu })
                .type(InputType.Number)
                .width(110)
                .height(36)
                .fontSize(13)
                .backgroundColor(this.theme().inputBg)
                .fontColor(this.theme().text)
                .placeholderColor(this.theme().hint)
                .onChange((value: string) => {
                  this.setMtu = value;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            this.settingsHint('范围 576–1500，默认 1500。同时作用于系统 VPN 接口与 tun2socks 数据面；仅代理模式下不生效。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 7. Per-app proxy
          Column({ space: 8 }) {
            this.settingsCardTitle('分应用代理')
            Row({ space: 6 }) {
              this.choiceChip('关闭', this.setPerAppMode === PER_APP_OFF, 'perapp', 0)
              this.choiceChip('排除以下应用', this.setPerAppMode === PER_APP_EXCLUDE, 'perapp', 1)
              this.choiceChip('仅代理以下应用', this.setPerAppMode === PER_APP_ONLY, 'perapp', 2)
            }
            .width('100%')
            if (this.setPerAppMode === PER_APP_EXCLUDE) {
              this.settingsHint('以下应用不经过 VPN（每行一个包名，也可用逗号或空格分隔；本应用始终排除）。')
              TextArea({ text: this.setExcludedApps, placeholder: 'com.example.browser' })
                .width('100%')
                .height(76)
                .fontSize(12)
                .backgroundColor(this.theme().inputBg)
                .fontColor(this.theme().text)
                .placeholderColor(this.theme().hint)
                .onChange((value: string) => {
                  this.setExcludedApps = value;
                })
            } else if (this.setPerAppMode === PER_APP_ONLY) {
              this.settingsHint('仅以下应用经过 VPN（每行一个包名；至少填写一个）。其余应用的流量不进入 VPN。')
              TextArea({ text: this.setIncludedApps, placeholder: 'com.example.browser' })
                .width('100%')
                .height(76)
                .fontSize(12)
                .backgroundColor(this.theme().inputBg)
                .fontColor(this.theme().text)
                .placeholderColor(this.theme().hint)
                .onChange((value: string) => {
                  this.setIncludedApps = value;
                })
            }
            this.settingsHint('HarmonyOS 的 trustedApplications（仅代理列表内应用）与 blockedApplications（排除列表内应用）互斥，按所选模式只下发其中一个。')
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)

          // 8. Export and backup
          Column({ space: 8 }) {
            this.settingsCardTitle('导出与备份')
            this.settingsHint('「导出节点链接」把全部节点还原为分享链接文本；备份包含全部节点、订阅、当前选择和设置（含服务器配置，请妥善保管）。两者都会写入系统剪贴板。')
            Row({ space: 8 }) {
              Button('导出节点链接')
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(this.theme().primaryText)
                .backgroundColor(this.theme().primarySoft)
                .onClick(() => {
                  this.exportAllShareLinks();
                })
              Button('备份到剪贴板')
                .layoutWeight(1)
                .height(36)
                .fontSize(13)
                .fontColor(this.theme().primaryText)
                .backgroundColor(this.theme().primarySoft)
                .onClick(() => {
                  this.copyBackupJson();
                })
            }
            .width('100%')

            Button('从剪贴板恢复备份')
              .width('100%')
              .height(36)
              .fontSize(13)
              .fontColor('#FFFFFF')
              .backgroundColor(this.theme().primary)
              .onClick(() => {
                this.restoreFromClipboard();
              })
          }
          .width('100%')
          .padding(12)
          .backgroundColor(this.theme().card)
          .borderRadius(12)
        }
        .width('100%')
        .padding({ left: 0, right: 0, bottom: 8 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.TopStart)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: 10 }) {
        Button('恢复默认')
          .layoutWeight(1)
          .height(42)
          .fontSize(15)
          .fontColor(this.theme().subtext)
          .backgroundColor(this.theme().card)
          .onClick(() => {
            this.resetSettingsDraft();
          })
        Button('保存设置')
          .layoutWeight(1)
          .height(42)
          .fontSize(15)
          .fontColor('#FFFFFF')
          .backgroundColor(this.theme().primary)
          .onClick(() => {
            this.saveSettingsDraft().catch(() => {
              this.showToast('保存设置失败');
            });
          })
      }
      .width('100%')
    }
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Stack() {
      Column({ space: 12 }) {
        this.headerBar()
        Column({ space: 12 }) {
          this.statusCard()
          this.tabBar()
          if (this.activeTab === TAB_NODES) {
            this.nodesPanel()
          } else if (this.activeTab === TAB_SUBSCRIPTIONS) {
            this.subscriptionsPanel()
          } else if (this.activeTab === TAB_LOGS) {
            this.logsPanel()
          } else {
            this.settingsPanel()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.theme().bg)

      if (this.showImport) {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#99000000')
            .onClick(() => {
              this.showImport = false;
            })
          this.importPanel()
        }
        .width('100%')
        .height('100%')
        .alignContent(Alignment.Center)
      }

      if (this.showSubDialog) {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#99000000')
            .onClick(() => {
              if (!this.subBusy) {
                this.showSubDialog = false;
              }
            })
          this.subDialogPanel()
        }
        .width('100%')
        .height('100%')
        .alignContent(Alignment.Center)
      }

      if (this.showRename) {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#99000000')
            .onClick(() => {
              this.showRename = false;
            })
          this.renameDialogPanel()
        }
        .width('100%')
        .height('100%')
        .alignContent(Alignment.Center)
      }

      if (this.confirmKind.length > 0) {
        Stack() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#99000000')
            .onClick(() => {
              this.confirmKind = '';
              this.confirmTargetId = '';
              this.confirmText = '';
            })
          this.confirmDialogPanel()
        }
        .width('100%')
        .height('100%')
        .alignContent(Alignment.Center)
      }
    }
    .width('100%')
    .height('100%')
  }
}

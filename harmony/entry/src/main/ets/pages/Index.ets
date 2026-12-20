/*
 * Main page of the HarmonyOS v2rayNG client: VPN state, node management
 * (group tabs, search, sort, real-delay test, rename, share-link copy,
 * delete), subscription management (add, update, delete) and runtime logs.
 */
import { common, Want } from '@kit.AbilityKit';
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
  VPN_MTU_DEFAULT,
  VPN_PARAM_MTU,
  VPN_PARAM_OUTBOUND,
  VPN_PARAM_PROFILE_NAME,
  VpnStatus,
  defaultStatus,
  stateLabel
} from '../core/VpnShared';
import { getXrayVersion } from '../core/Native';
import { DelayOutcome, testProfileDelay } from '../core/DelayTest';

const COLOR_PRIMARY: string = '#2C6BED';
const COLOR_DANGER: string = '#E84026';
const COLOR_SUCCESS: string = '#00B42A';
const COLOR_WARNING: string = '#FF7D00';
const COLOR_TEXT: string = '#1F2329';
const COLOR_SUBTEXT: string = '#646A73';
const COLOR_HINT: string = '#86909C';
const COLOR_BG: string = '#F2F3F5';
const COLOR_CARD: string = '#FFFFFF';
const COLOR_DIVIDER: string = '#F2F3F5';
const STATUS_POLL_MS: number = 1000;

const TAB_NODES: number = 0;
const TAB_SUBSCRIPTIONS: number = 1;
const TAB_LOGS: number = 2;

const SORT_DEFAULT: number = 0;
const SORT_NAME: number = 1;
const SORT_DELAY: number = 2;

const CONFIRM_NODE: string = 'node';
const CONFIRM_SUBSCRIPTION: string = 'subscription';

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
  @State busy: boolean = false;
  private uiContext: common.UIAbilityContext | null = null;
  private pollTimer: number = -1;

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

  private async persistState(): Promise<void> {
    const state: StoredState = new StoredState();
    state.profiles = this.profiles;
    state.subscriptions = this.subscriptions;
    state.selectedGuid = this.selectedGuid;
    state.activeGroupId = this.activeGroupId;
    const ok: boolean = await saveState(this.requireContext(), state);
    if (!ok) {
      this.showToast('保存本地数据失败');
    }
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

  private isActive(): boolean {
    return this.status.state === 'running' || this.status.state === 'starting' || this.status.state === 'stopping';
  }

  private statusColor(): string {
    switch (this.status.state) {
      case 'running':
        return COLOR_SUCCESS;
      case 'starting':
      case 'stopping':
        return COLOR_WARNING;
      case 'error':
        return COLOR_DANGER;
      default:
        return COLOR_HINT;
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
      return COLOR_DANGER;
    }
    if (item.delayMs < 150) {
      return COLOR_SUCCESS;
    }
    return item.delayMs < 500 ? COLOR_WARNING : COLOR_DANGER;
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
    this.renameGuid = guid;
    this.renameInput = profile.name;
    this.showRename = true;
  }

  private confirmRename(): void {
    const name: string = this.renameInput.trim();
    if (name.length === 0) {
      this.showToast('节点名称不能为空');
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
    this.confirmKind = '';
    this.confirmTargetId = '';
    this.confirmText = '';
    if (kind === CONFIRM_NODE) {
      this.removeProfile(target);
    } else if (kind === CONFIRM_SUBSCRIPTION) {
      this.removeSubscription(target);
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

  private confirmImport(): void {
    const text: string = this.importText.trim();
    if (text.length === 0) {
      this.showToast('请先粘贴分享链接');
      return;
    }
    const outcome: ImportOutcome = importShareText(text, this.profiles);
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
    this.showImport = false;
    if (outcome.added.length > 0) {
      let message: string = `已导入 ${outcome.added.length} 个节点`;
      if (outcome.duplicateCount > 0) {
        message += `，跳过 ${outcome.duplicateCount} 个重复节点`;
      }
      this.showToast(message);
    } else if (outcome.duplicateCount > 0) {
      this.showToast('所有节点均已存在');
    } else {
      const reason: string = outcome.errors.length > 0 ? outcome.errors[0] : '无法识别的分享链接';
      this.showToast(`导入失败: ${reason}`);
    }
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
    const outboundJson: string = buildRuntimeOutbound(profile);
    const parameters: Record<string, Object> = {};
    parameters[VPN_COMMAND_KEY] = VPN_COMMAND_START;
    parameters[VPN_PARAM_OUTBOUND] = outboundJson;
    parameters[VPN_PARAM_PROFILE_NAME] = profile.name;
    parameters[VPN_PARAM_MTU] = VPN_MTU_DEFAULT;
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
          .fontColor('#D6E4FF')
          .margin({ left: 8 })
      }
      Blank()
      if (this.activeTab === TAB_NODES && !this.isActive()) {
        Button($r('app.string.action_import'))
          .fontSize(14)
          .height(32)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.openImportPanel();
          })
      }
      if (this.activeTab === TAB_SUBSCRIPTIONS) {
        Button('添加订阅')
          .fontSize(14)
          .height(32)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.openSubDialog();
          })
      }
      if (this.activeTab === TAB_LOGS) {
        Button($r('app.string.action_clear'))
          .fontSize(14)
          .height(32)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.clearLog();
          })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .backgroundColor(COLOR_PRIMARY)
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
          .fontColor(COLOR_TEXT)
        Blank()
        if (this.status.profileName.length > 0) {
          Text(this.status.profileName)
            .fontSize(13)
            .fontColor(COLOR_SUBTEXT)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 170 })
        }
      }
      .width('100%')

      if (this.status.message.length > 0) {
        Text(this.status.message)
          .fontSize(13)
          .fontColor(this.status.state === 'error' ? COLOR_DANGER : COLOR_SUBTEXT)
          .width('100%')
          .textAlign(TextAlign.Start)
      }

      Row() {
        Column({ space: 2 }) {
          Text($r('app.string.upload_label'))
            .fontSize(12)
            .fontColor(COLOR_HINT)
          Text(formatBytes(this.status.uploadBytes))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(COLOR_TEXT)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column({ space: 2 }) {
          Text($r('app.string.download_label'))
            .fontSize(12)
            .fontColor(COLOR_HINT)
          Text(formatBytes(this.status.downloadBytes))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(COLOR_TEXT)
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
        .backgroundColor(this.isActive() ? COLOR_DANGER : COLOR_PRIMARY)
        .enabled(!this.busy)
        .onClick(() => {
          this.onPrimaryClick();
        })
    }
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .width('100%')
  }

  @Builder
  tabButton(label: ResourceStr, tab: number) {
    Text(label)
      .fontSize(15)
      .fontWeight(this.activeTab === tab ? FontWeight.Bold : FontWeight.Normal)
      .fontColor(this.activeTab === tab ? COLOR_PRIMARY : COLOR_SUBTEXT)
      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
      .borderRadius(8)
      .backgroundColor(this.activeTab === tab ? '#E8F0FF' : '#00FFFFFF')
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
      Blank()
      if (this.activeTab === TAB_NODES) {
        Text(`${this.profiles.length} 个节点`)
          .fontSize(12)
          .fontColor(COLOR_HINT)
      } else if (this.activeTab === TAB_SUBSCRIPTIONS) {
        Text(`${this.subscriptions.length} 个订阅`)
          .fontSize(12)
          .fontColor(COLOR_HINT)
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
      .fontColor(this.activeGroupId === chip.id ? '#FFFFFF' : COLOR_TEXT)
      .backgroundColor(this.activeGroupId === chip.id ? COLOR_PRIMARY : COLOR_CARD)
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
      .fontColor(this.sortMode === mode ? COLOR_PRIMARY : COLOR_SUBTEXT)
      .fontWeight(this.sortMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .backgroundColor(this.sortMode === mode ? '#E8F0FF' : COLOR_CARD)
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
        .backgroundColor(COLOR_CARD)
        .placeholderFont({ size: 13 })
        .textFont({ size: 13 })
        .onChange((value: string) => {
          this.searchText = value;
        })
      Row({ space: 6 }) {
        Text('排序')
          .fontSize(12)
          .fontColor(COLOR_HINT)
        this.sortChip('默认', SORT_DEFAULT)
        this.sortChip('名称', SORT_NAME)
        this.sortChip('延迟', SORT_DELAY)
        Blank()
        if (this.testing) {
          Text(this.testProgress)
            .fontSize(12)
            .fontColor(COLOR_WARNING)
        } else {
          Button('测速')
            .type(ButtonType.Capsule)
            .fontSize(13)
            .height(30)
            .fontColor('#FFFFFF')
            .backgroundColor(COLOR_PRIMARY)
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
          .fontColor(COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .textAlign(TextAlign.Start)
        Text(profileSummary(item))
          .fontSize(12)
          .fontColor(COLOR_HINT)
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
        .fontColor(COLOR_SUBTEXT)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .bindMenu(this.nodeMenu(item))
    }
    .padding(12)
    .width('100%')
    .backgroundColor(item.guid === this.selectedGuid ? '#EEF4FF' : COLOR_CARD)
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
              .fontColor(COLOR_HINT)
              .textAlign(TextAlign.Center)
            Text('可以在「订阅」中添加订阅地址，或点击右上角「导入」粘贴分享链接')
              .fontSize(12)
              .fontColor(COLOR_HINT)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
          } else {
            Text(this.searchText.trim().length > 0 ? '没有匹配的节点' : '该分组暂无节点')
              .fontSize(14)
              .fontColor(COLOR_HINT)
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
          .fontColor(COLOR_TEXT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(`${this.nodeCountOfSubscription(sub.id)} 个节点`)
          .fontSize(12)
          .fontColor(COLOR_HINT)
      }
      .width('100%')

      Text(sub.url)
        .fontSize(12)
        .fontColor(COLOR_HINT)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .textAlign(TextAlign.Start)

      Text(`最近更新：${formatTimestamp(sub.updatedAt)}`)
        .fontSize(12)
        .fontColor(COLOR_SUBTEXT)
        .width('100%')
        .textAlign(TextAlign.Start)

      if (sub.total > 0) {
        Text(`流量：已用 ${formatBytes(sub.upload + sub.download)} / 总量 ${formatBytes(sub.total)}` +
          (sub.expire > 0 ? ` · 到期 ${formatDay(sub.expire)}` : ''))
          .fontSize(12)
          .fontColor(COLOR_SUBTEXT)
          .width('100%')
          .textAlign(TextAlign.Start)
      }
      if (sub.lastError.length > 0) {
        Text(`上次更新失败：${sub.lastError}`)
          .fontSize(12)
          .fontColor(COLOR_DANGER)
          .width('100%')
          .textAlign(TextAlign.Start)
      }

      Row({ space: 8 }) {
        Button('查看节点')
          .fontSize(13)
          .height(32)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#E8F0FF')
          .onClick(() => {
            this.openGroup(sub.id);
          })
        Blank()
        Button(this.subBusy ? '更新中' : '更新')
          .fontSize(13)
          .height(32)
          .fontColor('#FFFFFF')
          .backgroundColor(COLOR_PRIMARY)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.updateSubscriptionById(sub.id);
          })
        Button('删除')
          .fontSize(13)
          .height(32)
          .fontColor('#FFFFFF')
          .backgroundColor('#F54A45')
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
    .backgroundColor(COLOR_CARD)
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
            .color(COLOR_PRIMARY)
          Text(this.subBusyLabel)
            .fontSize(13)
            .fontColor(COLOR_SUBTEXT)
        }
        .width('100%')
        .padding({ left: 4, right: 4 })
      }
      if (this.subscriptions.length === 0) {
        Column({ space: 10 }) {
          Text('还没有订阅')
            .fontSize(14)
            .fontColor(COLOR_HINT)
          Text('点击右上角「添加订阅」，填入订阅地址即可拉取节点')
            .fontSize(12)
            .fontColor(COLOR_HINT)
            .textAlign(TextAlign.Center)
            .padding({ left: 24, right: 24 })
          Button('添加订阅')
            .fontSize(14)
            .height(36)
            .fontColor('#FFFFFF')
            .backgroundColor(COLOR_PRIMARY)
            .onClick(() => {
              this.openSubDialog();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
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
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .layoutWeight(1)
    .padding(12)
    .backgroundColor(COLOR_CARD)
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
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text($r('app.string.import_hint'))
        .fontSize(12)
        .fontColor(COLOR_SUBTEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextArea({ text: this.importText, placeholder: $r('app.string.import_placeholder') })
        .width('100%')
        .height(200)
        .fontSize(13)
        .backgroundColor('#F7F8FA')
        .onChange((value: string) => {
          this.importText = value;
        })
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(COLOR_SUBTEXT)
          .backgroundColor('#F2F3F5')
          .onClick(() => {
            this.closeImportPanel();
          })
        Button($r('app.string.action_import'))
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(COLOR_PRIMARY)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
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
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text('支持 v2rayNG 分享链接、base64 订阅内容、Clash YAML 与 Xray JSON')
        .fontSize(12)
        .fontColor(COLOR_SUBTEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextInput({ text: this.subNameInput, placeholder: '名称（可选，默认使用域名）' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor('#F7F8FA')
        .enabled(!this.subBusy)
        .onChange((value: string) => {
          this.subNameInput = value;
        })
      TextInput({ text: this.subUrlInput, placeholder: 'https://example.com/subscribe' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor('#F7F8FA')
        .enabled(!this.subBusy)
        .onChange((value: string) => {
          this.subUrlInput = value;
        })
      if (this.subBusy) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(COLOR_PRIMARY)
          Text(this.subBusyLabel)
            .fontSize(13)
            .fontColor(COLOR_SUBTEXT)
        }
        .width('100%')
      }
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(COLOR_SUBTEXT)
          .backgroundColor('#F2F3F5')
          .enabled(!this.subBusy)
          .onClick(() => {
            this.showSubDialog = false;
          })
        Button(this.subBusy ? '拉取中…' : $r('app.string.action_add'))
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(COLOR_PRIMARY)
          .enabled(!this.subBusy)
          .onClick(() => {
            this.confirmAddSubscription();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  @Builder
  renameDialogPanel() {
    Column({ space: 12 }) {
      Text('重命名节点')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      TextInput({ text: this.renameInput, placeholder: '节点名称' })
        .width('100%')
        .height(42)
        .fontSize(14)
        .backgroundColor('#F7F8FA')
        .onChange((value: string) => {
          this.renameInput = value;
        })
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(COLOR_SUBTEXT)
          .backgroundColor('#F2F3F5')
          .onClick(() => {
            this.showRename = false;
          })
        Button('保存')
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(COLOR_PRIMARY)
          .onClick(() => {
            this.confirmRename();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
  }

  @Builder
  confirmDialogPanel() {
    Column({ space: 14 }) {
      Text('确认删除')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(COLOR_TEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      Text(this.confirmText)
        .fontSize(14)
        .fontColor(COLOR_SUBTEXT)
        .width('100%')
        .textAlign(TextAlign.Start)
      Row({ space: 12 }) {
        Button($r('app.string.action_cancel'))
          .layoutWeight(1)
          .height(42)
          .fontColor(COLOR_SUBTEXT)
          .backgroundColor('#F2F3F5')
          .onClick(() => {
            this.confirmKind = '';
            this.confirmTargetId = '';
            this.confirmText = '';
          })
        Button('删除')
          .layoutWeight(1)
          .height(42)
          .fontColor('#FFFFFF')
          .backgroundColor(COLOR_DANGER)
          .onClick(() => {
            this.confirmDelete();
          })
      }
      .width('100%')
    }
    .width('90%')
    .padding(16)
    .backgroundColor(COLOR_CARD)
    .borderRadius(16)
    .shadow({ radius: 24, color: '#33000000', offsetX: 0, offsetY: 8 })
    .onClick(() => {
      // Consume clicks on the panel so they do not reach the dimmed backdrop.
    })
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
          } else {
            this.logsPanel()
          }
        }
        .width('100%')
        .layoutWeight(1)
        .padding({ left: 16, right: 16, bottom: 16 })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(COLOR_BG)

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

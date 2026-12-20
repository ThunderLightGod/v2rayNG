/*
 * Main page of the HarmonyOS v2rayNG client: shows the VPN state, lets the user
 * import share links, pick a server and connect/disconnect, and shows the
 * runtime logs written by the VPN extension.
 */
import { common, Want } from '@kit.AbilityKit';
import { vpnExtension } from '@kit.NetworkKit';
import {
  ImportOutcome,
  V2Profile,
  buildRuntimeOutbound,
  formatBytes,
  importShareText,
  profileSummary
} from '../core/Profiles';
import { loadState, saveState, StoredState } from '../core/Store';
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
  VPN_STATUS_FILE,
  VpnStatus,
  defaultStatus,
  stateLabel
} from '../core/VpnShared';
import { getXrayVersion } from '../core/Native';

const COLOR_PRIMARY: string = '#2C6BED';
const COLOR_DANGER: string = '#E84026';
const COLOR_TEXT: string = '#1F2329';
const COLOR_SUBTEXT: string = '#646A73';
const COLOR_HINT: string = '#86909C';
const COLOR_BG: string = '#F2F3F5';
const COLOR_CARD: string = '#FFFFFF';
const STATUS_POLL_MS: number = 1000;

@Entry
@Component
struct Index {
  @State profiles: V2Profile[] = [];
  @State selectedGuid: string = '';
  @State status: VpnStatus = defaultStatus();
  @State activeTab: number = 0;
  @State showImport: boolean = false;
  @State importText: string = '';
  @State logText: string = '';
  @State coreVersion: string = '';
  @State busy: boolean = false;
  private uiContext: common.UIAbilityContext | null = null;
  private pollTimer: number = -1;

  aboutToAppear(): void {
    this.uiContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.coreVersion = getXrayVersion();
    this.loadStoredProfiles().catch(() => {
      this.showToast('读取本地节点失败');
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

  private async loadStoredProfiles(): Promise<void> {
    const state: StoredState = await loadState(this.requireContext());
    this.profiles = state.profiles;
    this.selectedGuid = state.selectedGuid;
    if (this.profiles.length > 0 &&
      this.profiles.findIndex((item: V2Profile) => item.guid === this.selectedGuid) < 0) {
      this.selectedGuid = this.profiles[0].guid;
    }
  }

  private async persistProfiles(): Promise<void> {
    const state: StoredState = new StoredState();
    state.profiles = this.profiles;
    state.selectedGuid = this.selectedGuid;
    const ok: boolean = await saveState(this.requireContext(), state);
    if (!ok) {
      this.showToast('保存节点失败');
    }
  }

  private onPollTick(): void {
    this.refreshStatus();
    if (this.activeTab === 1) {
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
        return '#00B42A';
      case 'starting':
      case 'stopping':
        return '#FF7D00';
      case 'error':
        return COLOR_DANGER;
      default:
        return COLOR_HINT;
    }
  }

  private selectedProfile(): V2Profile | null {
    for (let i = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].guid === this.selectedGuid) {
        return this.profiles[i];
      }
    }
    return null;
  }

  private onNodeSelected(guid: string): void {
    if (this.selectedGuid === guid) {
      return;
    }
    this.selectedGuid = guid;
    this.persistProfiles().catch(() => {
      this.showToast('保存选择失败');
    });
  }

  private removeProfile(guid: string): void {
    const remaining: V2Profile[] = this.profiles.filter((item: V2Profile) => item.guid !== guid);
    this.profiles = remaining;
    if (this.selectedGuid === guid) {
      this.selectedGuid = remaining.length > 0 ? remaining[0].guid : '';
    }
    this.persistProfiles().catch(() => {
      this.showToast('保存节点失败');
    });
  }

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
      this.persistProfiles().catch(() => {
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
      if (this.activeTab === 0 && !this.isActive()) {
        Button($r('app.string.action_import'))
          .fontSize(14)
          .height(32)
          .fontColor(COLOR_PRIMARY)
          .backgroundColor('#FFFFFF')
          .onClick(() => {
            this.openImportPanel();
          })
      }
      if (this.activeTab === 1) {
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
  tabBar() {
    Row({ space: 8 }) {
      Text($r('app.string.tab_nodes'))
        .fontSize(15)
        .fontWeight(this.activeTab === 0 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.activeTab === 0 ? COLOR_PRIMARY : COLOR_SUBTEXT)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .borderRadius(8)
        .backgroundColor(this.activeTab === 0 ? '#E8F0FF' : '#00FFFFFF')
        .onClick(() => {
          this.activeTab = 0;
        })
      Text($r('app.string.tab_logs'))
        .fontSize(15)
        .fontWeight(this.activeTab === 1 ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.activeTab === 1 ? COLOR_PRIMARY : COLOR_SUBTEXT)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .borderRadius(8)
        .backgroundColor(this.activeTab === 1 ? '#E8F0FF' : '#00FFFFFF')
        .onClick(() => {
          this.activeTab = 1;
          this.refreshLog();
        })
      Blank()
      Text(`${this.profiles.length} 个节点`)
        .fontSize(12)
        .fontColor(COLOR_HINT)
    }
    .width('100%')
  }

  @Builder
  nodeItem(item: V2Profile) {
    Row({ space: 8 }) {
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

      Button($r('app.string.action_delete'))
        .type(ButtonType.Capsule)
        .fontSize(12)
        .height(28)
        .fontColor('#FFFFFF')
        .backgroundColor('#F54A45')
        .onClick(() => {
          this.removeProfile(item.guid);
        })
    }
    .padding(12)
    .width('100%')
    .backgroundColor(item.guid === this.selectedGuid ? '#EEF4FF' : COLOR_CARD)
    .borderRadius(12)
  }

  @Builder
  nodesPanel() {
    if (this.profiles.length === 0) {
      Column() {
        Text($r('app.string.empty_nodes'))
          .fontSize(14)
          .fontColor(COLOR_HINT)
          .textAlign(TextAlign.Center)
          .padding({ left: 32, right: 32 })
      }
      .width('100%')
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
    } else {
      List({ space: 8 }) {
        ForEach(this.profiles, (item: V2Profile) => {
          ListItem() {
            this.nodeItem(item)
          }
        }, (item: V2Profile) => item.guid)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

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
        Button($r('app.string.action_add'))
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
  }

  build() {
    Stack() {
      Column({ space: 12 }) {
        this.headerBar()
        Column({ space: 12 }) {
          this.statusCard()
          this.tabBar()
          if (this.activeTab === 0) {
            this.nodesPanel()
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
        Column() {
          this.importPanel()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .backgroundColor('#99000000')
        .onClick(() => {
          this.showImport = false;
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

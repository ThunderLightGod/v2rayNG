/*
 * VPN extension ability: owns the HarmonyOS VPN connection, the Xray core and
 * the tun2socks data plane. It is started/stopped by the UI through Want
 * parameters (`command` = start | stop) and publishes its state, traffic
 * counters and logs into filesDir for the UI to display.
 */
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { vpnExtension, VpnExtensionAbility } from '@kit.NetworkKit';
import Want from '@ohos.app.ability.Want';
import {
  getXrayVersion,
  invokeNative,
  isXrayRunning,
  NativeResponse,
  startNativeTun,
  stopNativeTun,
  stopNativeXray,
  tunDownloadBytes,
  tunUploadBytes
} from '../core/Native';
import { buildRuntimeConfig, V2Profile } from '../core/Profiles';
import { appendTextFile, pathIn, truncateIfLarge, writeTextFile, writeVpnStatus } from '../core/FileStore';
import { buildVpnConfig, clampMtu } from '../core/VpnConfigBuilder';
import { AppSettings, parseSettings } from '../core/Settings';
import {
  XRAY_ERROR_LOG_FILE,
  VPN_COMMAND_KEY,
  VPN_COMMAND_STOP,
  VPN_LOG_FILE,
  VPN_MTU_DEFAULT,
  VPN_PARAM_MTU,
  VPN_PARAM_OUTBOUND,
  VPN_PARAM_PROFILE_NAME,
  VPN_PARAM_SETTINGS,
  VPN_PROXY_ONLY_MESSAGE,
  VPN_SOCKS_PORT,
  VPN_STATUS_FILE,
  VpnState,
  VpnStatus
} from '../core/VpnShared';

const LOG_DOMAIN: number = 0x0001;
const LOG_TAG: string = 'V2RayVpn';
const STATUS_INTERVAL_MS: number = 1000;
const HEALTH_CHECK_EVERY_TICKS: number = 5;

export default class V2rayVpnAbility extends VpnExtensionAbility {
  private vpnConnection: vpnExtension.VpnConnection | null = null;
  private tunFd: number = -1;
  private profileName: string = '';
  private mtu: number = VPN_MTU_DEFAULT;
  private socksPort: number = VPN_SOCKS_PORT;
  private statusTimerId: number = -1;
  private tick: number = 0;
  private cleaningUp: boolean = false;
  private sessionId: string = '';
  private settings: AppSettings = new AppSettings();
  private proxyOnly: boolean = false;
  /** True while the core session is up (Xray listening), VPN or SOCKS-only. */
  private active: boolean = false;

  onCreate(want: Want): void {
    this.sessionId = Date.now().toString();
    this.resetLog();
    this.log(`VPN 扩展已创建 session=${this.sessionId}`);
    if (this.isStopCommand(want)) {
      this.log('创建时收到停止指令');
      this.cleanup('stopped', '已断开').catch((error: Object) => {
        this.log(`清理异常: ${this.errorMessage(error)}`);
      });
      return;
    }
    this.startVpn(want).catch((error: Object) => {
      this.log(`启动流程异常: ${this.errorMessage(error)}`);
    });
  }

  onRequest(want: Want, startId: number): void {
    if (this.isStopCommand(want)) {
      this.log(`收到停止指令 startId=${startId}`);
      this.cleanup('stopped', '已断开').catch((error: Object) => {
        this.log(`清理异常: ${this.errorMessage(error)}`);
      });
      return;
    }
    this.log(`收到新的启动请求 startId=${startId}, session=${this.sessionId}`);
    if (this.cleaningUp || this.vpnConnection !== null || this.active) {
      // A start request for an already active session is ignored; the user
      // must disconnect first.
      this.log('已有会话在运行或正在清理，忽略本次启动请求');
      return;
    }
    this.startVpn(want).catch((error: Object) => {
      this.log(`启动流程异常: ${this.errorMessage(error)}`);
    });
  }

  onDestroy(): void {
    this.log(`VPN 扩展即将销毁 session=${this.sessionId}`);
    if (this.vpnConnection !== null || this.tunFd >= 0 || this.active) {
      this.cleanup('stopped', '已断开').catch((error: Object) => {
        this.log(`销毁清理异常: ${this.errorMessage(error)}`);
      });
    }
  }

  private async startVpn(want: Want): Promise<void> {
    if (this.cleaningUp) {
      return;
    }
    try {
      const outboundJson: string = this.getStringParameter(want, VPN_PARAM_OUTBOUND, '');
      this.profileName = this.getStringParameter(want, VPN_PARAM_PROFILE_NAME, '');
      this.settings = parseSettings(this.getStringParameter(want, VPN_PARAM_SETTINGS, ''));
      this.proxyOnly = this.settings.proxyOnly;
      this.mtu = clampMtu(this.parseIntParameter(want, VPN_PARAM_MTU, this.settings.mtu));
      if (outboundJson.length === 0) {
        throw new Error('缺少节点配置');
      }
      this.writeStatus('starting', this.proxyOnly ? '正在启动仅代理模式…' : '正在建立 VPN 通道…', 0, 0);
      const filesDir: string = this.context.filesDir;
      const logPath: string = pathIn(filesDir, XRAY_ERROR_LOG_FILE);
      writeTextFile(logPath, '');
      const profile: V2Profile = new V2Profile();
      profile.name = this.profileName;
      profile.outboundJson = outboundJson;
      const configJson: string = buildRuntimeConfig(profile, logPath, this.settings);
      this.log(`准备启动: 节点=${this.profileName}, 模式=${this.proxyOnly ? '仅代理' : 'VPN'}, mtu=${this.mtu}, ` +
        `socks=127.0.0.1:${this.socksPort}, configBytes=${configJson.length}`);
      this.log(`运行设置: dns=${this.settings.dnsServer}, domainStrategy=${this.settings.domainStrategy}, ` +
        `bypassLan=${this.settings.bypassLan}, sniffing=${this.settings.sniffing}, routeOnly=${this.settings.sniffRouteOnly}, ` +
        `mux=${this.settings.muxEnabled}, muxConcurrency=${this.settings.muxConcurrency}, rules=${this.settings.rules.length}, ` +
        `perAppMode=${this.settings.perAppMode}, excluded=${this.settings.excludedApps.length}, ` +
        `included=${this.settings.includedApps.length}`);

      if (!this.proxyOnly) {
        this.vpnConnection = vpnExtension.createVpnConnection(this.context);
        const vpnConfig: vpnExtension.VpnConfig = buildVpnConfig(this.mtu, this.settings);
        this.tunFd = await this.vpnConnection.create(vpnConfig);
        this.log(`VPN 通道已创建 tunFd=${this.tunFd}`);
      }

      const startPayload: string = JSON.stringify({ configJSON: configJson });
      const startResponse: NativeResponse<Object> = invokeNative<Object>('runXrayFromJson', startPayload);
      if (!startResponse.success) {
        throw new Error(`Xray 启动失败: ${startResponse.error ?? '未知错误'}`);
      }
      this.log(`Xray 内核已启动 version=${getXrayVersion()}`);

      this.tick = 0;
      if (this.proxyOnly) {
        // Proxy-only mode: no system VPN tunnel and no tun2socks process; the
        // Xray SOCKS5 inbound on 127.0.0.1:10808 is the whole data plane.
        this.active = true;
        this.log('仅代理模式：未创建 VPN 通道与 tun2socks，本地 SOCKS5 代理已就绪');
        this.writeStatus('running', VPN_PROXY_ONLY_MESSAGE, 0, 0);
        this.startStatusTimer();
        return;
      }

      const tunResult = startNativeTun(this.tunFd, this.socksPort, this.mtu);
      if (!tunResult.success) {
        throw new Error(`tun2socks 启动失败: ${tunResult.error ?? '未知错误'}`);
      }
      this.log('tun2socks 数据面已启动');
      this.active = true;
      this.writeStatus('running', '代理已连接', 0, 0);
      this.startStatusTimer();
    } catch (error) {
      const message: string = this.errorMessage(error);
      this.log(`启动失败: ${message}`);
      await this.cleanup('error', message);
    }
  }

  private startStatusTimer(): void {
    this.stopStatusTimer();
    this.statusTimerId = setInterval(() => {
      this.onStatusTick();
    }, STATUS_INTERVAL_MS);
  }

  private stopStatusTimer(): void {
    if (this.statusTimerId >= 0) {
      clearInterval(this.statusTimerId);
      this.statusTimerId = -1;
    }
  }

  private onStatusTick(): void {
    if (this.cleaningUp) {
      return;
    }
    this.tick += 1;
    if (this.tick % HEALTH_CHECK_EVERY_TICKS === 0 && !isXrayRunning()) {
      this.log('检测到 Xray 内核已停止运行');
      this.cleanup('error', 'Xray 内核已停止运行').catch((error: Object) => {
        this.log(`异常清理失败: ${this.errorMessage(error)}`);
      });
      return;
    }
    if (this.proxyOnly) {
      this.writeStatus('running', VPN_PROXY_ONLY_MESSAGE, 0, 0);
      return;
    }
    this.writeStatus('running', '代理已连接', tunUploadBytes(), tunDownloadBytes());
  }

  private async cleanup(finalState: VpnState, finalMessage: string): Promise<void> {
    if (this.cleaningUp) {
      return;
    }
    this.cleaningUp = true;
    this.stopStatusTimer();
    this.log(`开始清理 tunFd=${this.tunFd} proxyOnly=${this.proxyOnly}`);
    if (!this.proxyOnly) {
      try {
        stopNativeTun();
        this.log('tun2socks 已停止');
      } catch (error) {
        this.log(`停止 tun2socks 异常: ${this.errorMessage(error)}`);
      }
    }
    try {
      const stopResponse: NativeResponse<Object> = stopNativeXray();
      this.log(`Xray 停止请求完成 success=${stopResponse.success} ${stopResponse.error ?? ''}`);
    } catch (error) {
      this.log(`停止 Xray 异常: ${this.errorMessage(error)}`);
    }
    if (this.vpnConnection !== null) {
      try {
        await this.vpnConnection.destroy();
        this.log('VPN 通道已销毁');
      } catch (error) {
        this.log(`销毁 VPN 通道异常: ${this.errorMessage(error)}`);
      }
    }
    this.vpnConnection = null;
    this.tunFd = -1;
    this.active = false;
    this.writeStatus(finalState, finalMessage, 0, 0);
    this.log('清理完成');
    this.cleaningUp = false;
  }

  private writeStatus(state: VpnState, message: string, uploadBytes: number, downloadBytes: number): void {
    const status: VpnStatus = {
      state: state,
      message: message,
      profileName: this.profileName,
      uploadBytes: uploadBytes,
      downloadBytes: downloadBytes,
      updatedAt: Date.now()
    };
    writeVpnStatus(this.context.filesDir, status);
  }

  private log(message: string): void {
    const line: string = `[${new Date().toTimeString().substring(0, 8)}] ${message}`;
    hilog.info(LOG_DOMAIN, LOG_TAG, '%{public}s', line);
    const logPath: string = pathIn(this.context.filesDir, VPN_LOG_FILE);
    truncateIfLarge(logPath);
    appendTextFile(logPath, line);
  }

  private resetLog(): void {
    const logPath: string = pathIn(this.context.filesDir, VPN_LOG_FILE);
    writeTextFile(logPath, '');
  }

  private isStopCommand(want: Want): boolean {
    return this.getStringParameter(want, VPN_COMMAND_KEY, '') === VPN_COMMAND_STOP;
  }

  private getStringParameter(want: Want, key: string, fallback: string): string {
    if (want.parameters === undefined) {
      return fallback;
    }
    const value: Object | undefined = want.parameters[key];
    if (value === undefined || value === null) {
      return fallback;
    }
    return value.toString();
  }

  private parseIntParameter(want: Want, key: string, fallback: number): number {
    const text: string = this.getStringParameter(want, key, '');
    if (text.length === 0) {
      return fallback;
    }
    const value: number = Number(text);
    return Number.isFinite(value) ? Math.round(value) : fallback;
  }

  private errorMessage(error: Object): string {
    if (error === null || error === undefined) {
      return '未知错误';
    }
    const businessError: BusinessError = error as BusinessError;
    if (businessError.message !== undefined && businessError.message.length > 0) {
      return businessError.message;
    }
    try {
      return JSON.stringify(error);
    } catch (err) {
      return error.toString();
    }
  }
}

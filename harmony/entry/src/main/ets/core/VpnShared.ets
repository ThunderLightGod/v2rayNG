/*
 * Constants and cross-process state shared between the UI ability and the VPN
 * extension ability. The two run in the same application sandbox, so the VPN
 * extension publishes its runtime status and logs as files in filesDir.
 */

export const VPN_BUNDLE_NAME: string = 'com.thunderlightgod.v2rayng';
export const VPN_ABILITY_NAME: string = 'V2rayVpnAbility';

export const VPN_COMMAND_KEY: string = 'command';
export const VPN_COMMAND_START: string = 'start';
export const VPN_COMMAND_STOP: string = 'stop';
export const VPN_PARAM_OUTBOUND: string = 'outboundJson';
export const VPN_PARAM_PROFILE_NAME: string = 'profileName';
export const VPN_PARAM_MTU: string = 'mtu';
export const VPN_PARAM_SETTINGS: string = 'settingsJson';

/** Status message while the core runs without a system VPN tunnel. */
export const VPN_PROXY_ONLY_MESSAGE: string = '仅代理模式：SOCKS5 已监听 127.0.0.1:10808';

export const VPN_SOCKS_HOST: string = '127.0.0.1';
export const VPN_SOCKS_PORT: number = 10808;
export const VPN_DNS: string = '1.1.1.1';
export const VPN_MTU_DEFAULT: number = 1500;
export const VPN_INTERFACE_NAME: string = 'vpn-tun';
export const VPN_IPV4_CLIENT: string = '172.19.0.1';
export const VPN_IPV4_PREFIX: number = 30;
export const VPN_IPV6_CLIENT: string = 'fd00:1234:5678::1';
export const VPN_IPV6_PREFIX: number = 64;

export const VPN_STATUS_FILE: string = 'vpn_status.json';
export const VPN_LOG_FILE: string = 'vpn.log';
export const XRAY_ERROR_LOG_FILE: string = 'xray_error.log';
export const VPN_LOG_MAX_BYTES: number = 256 * 1024;

export type VpnState = 'stopped' | 'starting' | 'running' | 'stopping' | 'error';

export interface VpnStatus {
  state: VpnState;
  message: string;
  profileName: string;
  uploadBytes: number;
  downloadBytes: number;
  updatedAt: number;
}

export function defaultStatus(): VpnStatus {
  return {
    state: 'stopped',
    message: '',
    profileName: '',
    uploadBytes: 0,
    downloadBytes: 0,
    updatedAt: 0
  };
}

export function stateLabel(state: VpnState): string {
  switch (state) {
    case 'starting':
      return '正在启动';
    case 'running':
      return '已连接';
    case 'stopping':
      return '正在断开';
    case 'error':
      return '启动失败';
    default:
      return '未连接';
  }
}

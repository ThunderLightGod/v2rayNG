/*
 * Builds the HarmonyOS VPN interface configuration.
 *
 * IPv4 and IPv6 traffic are both captured (full-tunnel) so that no traffic
 * leaks outside the tunnel; private IPv4 destinations are routed directly by
 * the Xray routing rules, and the app's own traffic (including Xray's outbound
 * connections to the proxy server) is blocked from entering the TUN, exactly
 * like the Android app excluding itself from the VPN.
 *
 * DNS, MTU and per-application proxy come from the application settings.
 */
import { vpnExtension } from '@kit.NetworkKit';
import { AppSettings, PER_APP_EXCLUDE, PER_APP_LIST_MAX, PER_APP_ONLY } from './Settings';
import {
  VPN_BUNDLE_NAME,
  VPN_INTERFACE_NAME,
  VPN_IPV4_CLIENT,
  VPN_IPV4_PREFIX,
  VPN_IPV6_CLIENT,
  VPN_IPV6_PREFIX,
  VPN_MTU_DEFAULT
} from './VpnShared';

const FAMILY_IPV4: number = 1;
const FAMILY_IPV6: number = 2;

function ipv4DefaultRoute(): vpnExtension.RouteInfo {
  return {
    interface: VPN_INTERFACE_NAME,
    destination: {
      address: { address: '0.0.0.0', family: FAMILY_IPV4 },
      prefixLength: 0
    },
    gateway: { address: '0.0.0.0', family: FAMILY_IPV4, port: 0 },
    hasGateway: false,
    isDefaultRoute: true
  };
}

/**
 * HarmonyOS may drop an IPv6 default route configured with an IPv6 gateway
 * (observed by the Hey client); an empty gateway with isDefaultRoute=false
 * installs ::/0 on the TUN interface correctly. Keep this platform workaround
 * until a device test shows the ordinary form works.
 */
function ipv6DefaultRoute(): vpnExtension.RouteInfo {
  return {
    interface: VPN_INTERFACE_NAME,
    destination: {
      address: { address: '::', family: FAMILY_IPV6 },
      prefixLength: 0
    },
    gateway: { address: '' },
    hasGateway: false,
    isDefaultRoute: false
  };
}

export function clampMtu(value: number): number {
  if (!Number.isFinite(value)) {
    return VPN_MTU_DEFAULT;
  }
  return Math.max(576, Math.min(1500, Math.round(value)));
}

/**
 * Per-application proxy. VpnConfig docs: trustedApplications is the list of
 * apps that are proxied by the VPN, blockedApplications is the list of apps
 * that are NOT proxied, and the two fields are mutually exclusive.
 * - only: trustedApplications = chosen apps. The app itself is not listed, so
 *   Xray's own outbound traffic bypasses the tunnel.
 * - exclude: blockedApplications = the app itself + chosen apps.
 * - off: blockedApplications = the app itself only.
 */
function applyPerAppPolicy(config: vpnExtension.VpnConfig, settings: AppSettings): void {
  if (settings.perAppMode === PER_APP_ONLY) {
    const trusted: string[] = [];
    for (let i = 0; i < settings.includedApps.length && trusted.length < PER_APP_LIST_MAX; i++) {
      const name: string = settings.includedApps[i];
      if (name !== VPN_BUNDLE_NAME && name.length > 0 && trusted.indexOf(name) < 0) {
        trusted.push(name);
      }
    }
    if (trusted.length > 0) {
      config.trustedApplications = trusted;
      return;
    }
    // Empty "only" list would proxy nothing; fall back to proxying everything.
  }
  const blocked: string[] = [VPN_BUNDLE_NAME];
  if (settings.perAppMode === PER_APP_EXCLUDE) {
    for (let i = 0; i < settings.excludedApps.length && blocked.length < PER_APP_LIST_MAX + 1; i++) {
      const name: string = settings.excludedApps[i];
      if (name !== VPN_BUNDLE_NAME && name.length > 0 && blocked.indexOf(name) < 0) {
        blocked.push(name);
      }
    }
  }
  config.blockedApplications = blocked;
}

export function buildVpnConfig(mtu: number, settings?: AppSettings): vpnExtension.VpnConfig {
  const effective: AppSettings = settings ?? new AppSettings();
  const addresses: Array<vpnExtension.LinkAddress> = [
    {
      address: { address: VPN_IPV4_CLIENT, family: FAMILY_IPV4 },
      prefixLength: VPN_IPV4_PREFIX
    },
    {
      address: { address: VPN_IPV6_CLIENT, family: FAMILY_IPV6 },
      prefixLength: VPN_IPV6_PREFIX
    }
  ];
  const routes: Array<vpnExtension.RouteInfo> = [ipv4DefaultRoute(), ipv6DefaultRoute()];
  const config: vpnExtension.VpnConfig = {
    addresses: addresses,
    routes: routes,
    dnsAddresses: [effective.dnsServer],
    mtu: clampMtu(mtu),
    isIPv4Accepted: true,
    isIPv6Accepted: true,
    isBlocking: false
  };
  applyPerAppPolicy(config, effective);
  return config;
}

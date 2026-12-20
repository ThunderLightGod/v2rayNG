/*
 * Builds the HarmonyOS VPN interface configuration.
 *
 * IPv4 and IPv6 traffic are both captured (full-tunnel) so that no traffic
 * leaks outside the tunnel; private IPv4 destinations are routed directly by
 * the Xray routing rules, and the app's own traffic (including Xray's outbound
 * connections to the proxy server) is blocked from entering the TUN, exactly
 * like the Android app excluding itself from the VPN.
 */
import { vpnExtension } from '@kit.NetworkKit';
import {
  VPN_BUNDLE_NAME,
  VPN_DNS,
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

export function buildVpnConfig(mtu: number): vpnExtension.VpnConfig {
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
    dnsAddresses: [VPN_DNS],
    mtu: clampMtu(mtu),
    isIPv4Accepted: true,
    isIPv6Accepted: true,
    isBlocking: false,
    blockedApplications: [VPN_BUNDLE_NAME]
  };
  return config;
}

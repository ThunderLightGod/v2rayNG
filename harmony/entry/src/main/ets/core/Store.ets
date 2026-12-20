/*
 * Persistence of imported server profiles, subscriptions and UI selection
 * through ArkData preferences (the HarmonyOS equivalent of the Android app's
 * MMKV store). The whole state is one JSON document under `state`; fields
 * added later are normalized with defaults so older documents keep loading.
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { V2Profile } from './Profiles';
import { V2Subscription } from './Subscriptions';
import { AppSettings, normalizeSettings } from './Settings';

const STORE_NAME: string = 'v2rayng_store';
const KEY_STATE: string = 'state';

/** Group pseudo-id shown when the user wants every node regardless of group. */
export const GROUP_ALL: string = '__all__';
/** Group id of nodes imported by hand (not owned by any subscription). */
export const GROUP_MANUAL: string = '';

export class StoredState {
  profiles: V2Profile[] = [];
  subscriptions: V2Subscription[] = [];
  selectedGuid: string = '';
  activeGroupId: string = GROUP_ALL;
  settings: AppSettings = new AppSettings();
}

export function normalizeProfile(raw: V2Profile): V2Profile {
  const profile: V2Profile = new V2Profile();
  profile.guid = raw.guid ?? '';
  profile.name = raw.name ?? '';
  profile.protocol = raw.protocol ?? '';
  profile.address = raw.address ?? '';
  profile.port = raw.port ?? 0;
  profile.outboundJson = raw.outboundJson ?? '';
  profile.createdAt = raw.createdAt ?? 0;
  profile.groupId = raw.groupId ?? GROUP_MANUAL;
  const delay: number = raw.delayMs ?? -1;
  profile.delayMs = Number.isFinite(delay) ? delay : -1;
  profile.delayError = raw.delayError ?? '';
  return profile;
}

export function normalizeSubscription(raw: V2Subscription): V2Subscription {
  const subscription: V2Subscription = new V2Subscription();
  subscription.id = raw.id ?? '';
  subscription.name = raw.name ?? '';
  subscription.url = raw.url ?? '';
  subscription.updatedAt = raw.updatedAt ?? 0;
  subscription.lastError = raw.lastError ?? '';
  subscription.upload = raw.upload ?? 0;
  subscription.download = raw.download ?? 0;
  subscription.total = raw.total ?? 0;
  subscription.expire = raw.expire ?? 0;
  return subscription;
}

export async function loadState(context: common.Context): Promise<StoredState> {
  const state: StoredState = new StoredState();
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    const rawValue: preferences.ValueType = await store.get(KEY_STATE, '');
    if (typeof rawValue !== 'string' || rawValue.length === 0) {
      return state;
    }
    const parsed: StoredState = JSON.parse(rawValue) as StoredState;
    const subscriptions: V2Subscription[] = parsed.subscriptions ?? [];
    for (let i = 0; i < subscriptions.length; i++) {
      const normalizedSub: V2Subscription = normalizeSubscription(subscriptions[i]);
      if (normalizedSub.id.length > 0) {
        state.subscriptions.push(normalizedSub);
      }
    }
    const profiles: V2Profile[] = parsed.profiles ?? [];
    for (let i = 0; i < profiles.length; i++) {
      const normalized: V2Profile = normalizeProfile(profiles[i]);
      if (normalized.guid.length > 0) {
        // Nodes whose subscription disappeared are treated as manual imports.
        if (normalized.groupId.length > 0 &&
          state.subscriptions.findIndex((sub: V2Subscription) => sub.id === normalized.groupId) < 0) {
          normalized.groupId = GROUP_MANUAL;
        }
        state.profiles.push(normalized);
      }
    }
    state.selectedGuid = parsed.selectedGuid ?? '';
    state.activeGroupId = parsed.activeGroupId ?? GROUP_ALL;
    state.settings = normalizeSettings(parsed.settings);
  } catch (err) {
    // Corrupted or unreadable store: start with an empty state.
    return new StoredState();
  }
  return state;
}

export async function saveState(context: common.Context, state: StoredState): Promise<boolean> {
  try {
    const store: preferences.Preferences = await preferences.getPreferences(context, STORE_NAME);
    await store.put(KEY_STATE, JSON.stringify(state));
    await store.flush();
    return true;
  } catch (err) {
    return false;
  }
}

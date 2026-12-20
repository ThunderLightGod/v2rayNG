/*
 * Persistence of imported server profiles and UI selection through
 * ArkData preferences (the HarmonyOS equivalent of the Android app's MMKV
 * store).
 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { V2Profile } from './Profiles';

const STORE_NAME: string = 'v2rayng_store';
const KEY_STATE: string = 'state';

export class StoredState {
  profiles: V2Profile[] = [];
  selectedGuid: string = '';
}

function normalizeProfile(raw: V2Profile): V2Profile {
  const profile: V2Profile = new V2Profile();
  profile.guid = raw.guid ?? '';
  profile.name = raw.name ?? '';
  profile.protocol = raw.protocol ?? '';
  profile.address = raw.address ?? '';
  profile.port = raw.port ?? 0;
  profile.outboundJson = raw.outboundJson ?? '';
  profile.createdAt = raw.createdAt ?? 0;
  return profile;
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
    const profiles: V2Profile[] = parsed.profiles ?? [];
    for (let i = 0; i < profiles.length; i++) {
      const normalized: V2Profile = normalizeProfile(profiles[i]);
      if (normalized.guid.length > 0) {
        state.profiles.push(normalized);
      }
    }
    state.selectedGuid = parsed.selectedGuid ?? '';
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

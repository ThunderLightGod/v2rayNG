/*
 * Visual theme resolution. The app paints its surfaces with explicit colors
 * (see pages/Index.ets) rather than resource colors, so light and dark
 * palettes are computed here from the stored appearance preference and the
 * system dark mode flag published in AppStorage by EntryAbility.
 *
 * This file owns only color selection; the preference itself is part of
 * AppSettings (Settings.ets) and stored with the rest of the state.
 */
import { THEME_DARK, THEME_LIGHT, THEME_SYSTEM } from './Settings';

export class ThemePalette {
  dark: boolean = false;
  primary: string = '#2C6BED';
  /** Primary color used for text/icons on dark or tinted surfaces. */
  primaryText: string = '#2C6BED';
  danger: string = '#E84026';
  success: string = '#00B42A';
  warning: string = '#FF7D00';
  text: string = '#1F2329';
  subtext: string = '#646A73';
  hint: string = '#86909C';
  bg: string = '#F2F3F5';
  card: string = '#FFFFFF';
  divider: string = '#F2F3F5';
  inputBg: string = '#F7F8FA';
  chipBg: string = '#F2F3F5';
  primarySoft: string = '#E8F0FF';
  selectedBg: string = '#EEF4FF';
  dangerSoft: string = '#FDECE8';
  headerSub: string = '#D6E4FF';
}

export function isDarkTheme(themeMode: string, systemDark: boolean): boolean {
  if (themeMode === THEME_DARK) {
    return true;
  }
  if (themeMode === THEME_LIGHT) {
    return false;
  }
  if (themeMode === THEME_SYSTEM) {
    return systemDark;
  }
  return systemDark;
}

/** Returns the palette for the given appearance preference and system state. */
export function resolvePalette(themeMode: string, systemDark: boolean): ThemePalette {
  const palette: ThemePalette = new ThemePalette();
  if (!isDarkTheme(themeMode, systemDark)) {
    return palette;
  }
  palette.dark = true;
  palette.primary = '#2C6BED';
  palette.primaryText = '#8FB8FF';
  palette.danger = '#E84026';
  palette.success = '#34C759';
  palette.warning = '#FF9F0A';
  palette.text = '#E8E8EA';
  palette.subtext = '#A9AEB8';
  palette.hint = '#7C828C';
  palette.bg = '#121212';
  palette.card = '#1E1F22';
  palette.divider = '#2A2C30';
  palette.inputBg = '#2A2C30';
  palette.chipBg = '#2C2E33';
  palette.primarySoft = '#1F3355';
  palette.selectedBg = '#1F3355';
  palette.dangerSoft = '#3A2320';
  palette.headerSub = '#C7D8FF';
  return palette;
}

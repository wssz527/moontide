export interface KimiColorPalette {
  canvasBg: string;
  sidebarBg: string;
  surfaceCard: string;
  surfaceElevated: string;
  surfaceSubtle: string;
  surfaceHover: string;
  surfacePressed: string;
  userBubbleBg: string;
  userBubbleText: string;
  composerBg: string;
  primaryBrand: string;
  primaryOnBrand: string;
  textPrimary: string;
  textStrong: string;
  textSecondary: string;
  textTertiary: string;
  borderHairline: string;
  borderStrong: string;
  accentBlue: string;
  accentBlueSoft: string;
  accentLink: string;
  accentPrimary: string;
  accentOnPrimary: string;
  selectionFill: string;
  selectionIndicator: string;
  progressFill: string;
  progressTrack: string;
  statusNeutral: string;
  warningAmber: string;
  warningAmberSoft: string;
  successGreen: string;
  successGreenSoft: string;
  diffAddGreen: string;
  diffAddSoft: string;
  dangerRed: string;
  dangerRedSoft: string;
  diffDelRed: string;
  diffDelSoft: string;
  donePurple: string;
  donePurpleSoft: string;
  scrimOverlay: string;
}

export const LIGHT_PALETTE: KimiColorPalette = {
  canvasBg: '#FFFFFF',
  sidebarBg: '#F9FBFC',
  surfaceCard: '#FFFFFF',
  surfaceElevated: '#FFFFFF',
  surfaceSubtle: '#F5F5F5',
  surfaceHover: '#EBEBEB',
  surfacePressed: '#E6E6E6',
  userBubbleBg: '#F5F5F5',
  userBubbleText: '#191919',
  composerBg: '#FFFFFF',
  primaryBrand: '#141414',
  primaryOnBrand: '#FFFFFF',
  textPrimary: '#191919',
  textStrong: '#000000',
  textSecondary: '#666666',
  textTertiary: '#999999',
  borderHairline: '#14000000',
  borderStrong: '#29000000',
  accentBlue: '#1783FF',
  accentBlueSoft: '#E8F3FF',
  accentLink: '#1783FF',
  accentPrimary: '#1783FF',
  accentOnPrimary: '#FFFFFF',
  selectionFill: '#EFEFEF',
  selectionIndicator: '#1783FF',
  progressFill: '#141414',
  progressTrack: '#EBEBEB',
  statusNeutral: '#999999',
  warningAmber: '#A9610A',
  warningAmberSoft: '#FBF1E0',
  successGreen: '#0E7A38',
  successGreenSoft: '#E8F7EE',
  diffAddGreen: '#16C456',
  diffAddSoft: '#E8F9EE',
  dangerRed: '#C0392B',
  dangerRedSoft: '#FDECEB',
  diffDelRed: '#FF4756',
  diffDelSoft: '#FFECEE',
  donePurple: '#8250DF',
  donePurpleSoft: '#F3EEFC',
  scrimOverlay: '#59000000'
};

export const DARK_PALETTE: KimiColorPalette = {
  canvasBg: '#121212',
  sidebarBg: '#0D0D0D',
  surfaceCard: '#1A1A1A',
  surfaceElevated: '#242424',
  surfaceSubtle: '#1F1F1F',
  surfaceHover: '#2C2C2C',
  surfacePressed: '#2E2E2E',
  userBubbleBg: '#292929',
  userBubbleText: '#F2F2F2',
  composerBg: '#1F1F1F',
  primaryBrand: '#F2F2F2',
  primaryOnBrand: '#121212',
  textPrimary: '#E8E8E8',
  textStrong: '#FFFFFF',
  textSecondary: '#9E9E9E',
  textTertiary: '#6E6E6E',
  borderHairline: '#1AFFFFFF',
  borderStrong: '#2EFFFFFF',
  accentBlue: '#1A88FF',
  accentBlueSoft: '#16283D',
  accentLink: '#4C9BFF',
  accentPrimary: '#1A88FF',
  accentOnPrimary: '#FFFFFF',
  selectionFill: '#232323',
  selectionIndicator: '#1A88FF',
  progressFill: '#E8E8E8',
  progressTrack: '#2C2C2C',
  statusNeutral: '#6E6E6E',
  warningAmber: '#D29922',
  warningAmberSoft: '#2E2311',
  successGreen: '#3FB950',
  successGreenSoft: '#12291A',
  diffAddGreen: '#26D968',
  diffAddSoft: '#102B1B',
  dangerRed: '#F85149',
  dangerRedSoft: '#331616',
  diffDelRed: '#FF5C6A',
  diffDelSoft: '#361519',
  donePurple: '#A371F7',
  donePurpleSoft: '#241938',
  scrimOverlay: '#8C000000'
};

export function getKimiPalette(isDark: boolean): KimiColorPalette {
  return isDark ? DARK_PALETTE : LIGHT_PALETTE;
}

export class KimiSpacing {
  static readonly XXS: number = 4;
  static readonly XS: number = 8;
  static readonly SM: number = 12;
  static readonly MD: number = 16;
  static readonly LG: number = 20;
  static readonly XL: number = 24;
  static readonly XXL: number = 32;
}

export class KimiRadius {
  static readonly XS: number = 8;
  static readonly SM: number = 12;
  static readonly MD: number = 16;
  static readonly LG: number = 20;
  static readonly MODAL: number = 24;
  static readonly COMPOSER: number = 32;
  static readonly PILL: number = 999;
}

export class KimiRadiusScale {
  static readonly SMALL: number = 8;
  static readonly MEDIUM: number = 12;
  static readonly LARGE: number = 16;
  static readonly PILL: number = 999;
}

export class KimiRowHeight {
  static readonly COMPACT: number = 36;
  static readonly REGULAR: number = 44;
  static readonly LARGE: number = 56;
}

export class KimiTypography {
  static readonly TITLE_LG: number = 20;
  static readonly TITLE_MD: number = 17;
  static readonly TITLE_SM: number = 15;
  static readonly BODY: number = 14;
  static readonly CAPTION: number = 12;
  static readonly MICRO: number = 11;
}

export type AppFontScaleKey = 'small' | 'standard' | 'large' | 'xlarge';

export function fontScaleFactor(scale: AppFontScaleKey): number {
  switch (scale) {
    case 'small': return 0.9;
    case 'large': return 1.12;
    case 'xlarge': return 1.24;
    default: return 1;
  }
}

export function scaleFontSize(base: number, scale: AppFontScaleKey, maxCap?: number): number {
  return Math.min(base * fontScaleFactor(scale), maxCap ?? Number.POSITIVE_INFINITY);
}

export function scaleLineHeight(base: number, scale: AppFontScaleKey, maxCap?: number): number {
  return scaleFontSize(base, scale, maxCap);
}

export const CHROME_FONT_SCALE_MAX: number = 1.10;

export function chromeFontScaleFactor(scale: AppFontScaleKey): number {
  return Math.min(fontScaleFactor(scale), CHROME_FONT_SCALE_MAX);
}

export function scaleChromeFontSize(base: number, scale: AppFontScaleKey): number {
  return base * chromeFontScaleFactor(scale);
}

export function scaleChromeLineHeight(base: number, scale: AppFontScaleKey): number {
  return scaleChromeFontSize(base, scale);
}

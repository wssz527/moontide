import { uiMaterial } from '@kit.ArkUI';
import {
  hdsMaterial,
  HdsNavigationTitleBarOptions,
  HdsTitleBarContentStyle,
  SystemMaterialParams
} from '@kit.UIDesignKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { getKimiPalette, KimiColorPalette } from '../tokens/DesignTokens';

export enum MaterialTier {
  EXQUISITE = 'EXQUISITE',
  GENTLE = 'GENTLE',
  NONE = 'NONE'
}

export interface MaterialCapabilityReport {
  sdkApiVersion: number;
  hdsNavigationSupported: boolean;
  hdsSideBarSupported: boolean;
  hdsListItemCardSupported: boolean;
  hdsVisualSupported: boolean;
  hdsTabsSupported: boolean;
  hdsMaterialSupported: boolean;
  uiImmersiveSupported: boolean;
  fallbackDescription: string;
}

export class MaterialGate {
  static parseTier(raw: string): MaterialTier {
    if (raw === MaterialTier.NONE) {
      return MaterialTier.NONE;
    }
    if (raw === MaterialTier.GENTLE) {
      return MaterialTier.GENTLE;
    }
    return MaterialTier.EXQUISITE;
  }

  static isHdsNavigationSupported(): boolean {
    try {
      return canIUse('SystemCapability.UIDesign.HDSComponent.Core') &&
        deviceInfo.sdkApiVersion >= 18;
    } catch (_err) {
      return false;
    }
  }

  static isHdsSideBarSupported(): boolean {
    try {
      return canIUse('SystemCapability.UIDesign.HDSPattern.Standard') &&
        deviceInfo.sdkApiVersion >= 20;
    } catch (_err) {
      return false;
    }
  }

  static isHdsListItemCardSupported(): boolean {
    try {
      return canIUse('SystemCapability.UIDesign.HDSComponent.Full') &&
        deviceInfo.sdkApiVersion >= 20;
    } catch (_err) {
      return false;
    }
  }

  static isHdsVisualSupported(): boolean {
    try {
      return canIUse('SystemCapability.UIDesign.HDSComponent.Core') &&
        deviceInfo.sdkApiVersion >= 20;
    } catch (_err) {
      return false;
    }
  }

  static isHdsTabsSupported(): boolean {
    try {
      return canIUse('SystemCapability.UIDesign.HDSComponent.Core') &&
        deviceInfo.sdkApiVersion >= 20;
    } catch (_err) {
      return false;
    }
  }

  static isHdsMaterialSupported(): boolean {
    try {
      if (!canIUse('SystemCapability.UIDesign.HDSComponent.Core') ||
        deviceInfo.sdkApiVersion < 23) {
        return false;
      }
      const types: Array<hdsMaterial.MaterialType> = hdsMaterial.getSystemMaterialTypes();
      return types.length > 0;
    } catch (_err) {
      return false;
    }
  }

  static isUiImmersiveMaterialSupported(): boolean {
    try {
      if (!canIUse('SystemCapability.ArkUI.ArkUI.Full') ||
        !deviceInfo.apiAvailable('26.0.0')) {
        return false;
      }
      return uiMaterial.isImmersiveMaterialSupported();
    } catch (_err) {
      return false;
    }
  }

  static resolveHdsMaterialParams(_tier?: MaterialTier): SystemMaterialParams | undefined {
    if (!MaterialGate.isHdsMaterialSupported()) {
      return undefined;
    }
    return {
      materialType: hdsMaterial.MaterialType.ADAPTIVE,
      materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
    };
  }

  // Only invoke on lawful API 26 scopes (system Toggle/Select/Slider or system navigation containers).
  static resolveImmersiveMaterial(
    _tier?: MaterialTier,
    interactive: boolean = false
  ): uiMaterial.Material | undefined {
    if (!MaterialGate.isUiImmersiveMaterialSupported()) {
      return undefined;
    }
    try {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THIN,
        applyShadow: true,
        interactive: interactive
      });
    } catch (_err) {
      return undefined;
    }
  }

  static resolveFallbackBlurStyle(_tier?: MaterialTier): BlurStyle {
    return BlurStyle.COMPONENT_THIN;
  }

  static buildHdsTitleBarContentStyle(palette: KimiColorPalette): HdsTitleBarContentStyle {
    return {
      titleStyle: {
        mainTitleColor: palette.textPrimary,
        subTitleColor: palette.textSecondary
      },
      menuStyle: {
        iconColor: palette.textPrimary,
        textColor: palette.textPrimary
      },
      backIconStyle: {
        iconColor: palette.textPrimary,
        textColor: palette.textPrimary
      }
    };
  }

  static buildHdsSubpageTitleBarOptions(
    mainTitle: string,
    palette: KimiColorPalette,
    _tierRaw?: string
  ): HdsNavigationTitleBarOptions {
    const contentStyle: HdsTitleBarContentStyle = MaterialGate.buildHdsTitleBarContentStyle(palette);
    const material: SystemMaterialParams | undefined =
      MaterialGate.resolveHdsMaterialParams();
    return {
      content: {
        title: {
          mainTitle: mainTitle
        }
      },
      style: {
        originalStyle: {
          backgroundStyle: {
            backgroundColor: Color.Transparent
          },
          contentStyle: contentStyle
        },
        scrollEffectStyle: {
          backgroundStyle: {
            backgroundColor: Color.Transparent
          },
          contentStyle: contentStyle
        },
        systemMaterialEffect: material
      },
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true
    };
  }

  static buildHdsHiddenTitleBarOptions(
    palette: KimiColorPalette,
    _tierRaw?: string
  ): HdsNavigationTitleBarOptions {
    const contentStyle: HdsTitleBarContentStyle = MaterialGate.buildHdsTitleBarContentStyle(palette);
    const material: SystemMaterialParams | undefined =
      MaterialGate.resolveHdsMaterialParams();
    return {
      style: {
        originalStyle: {
          backgroundStyle: {
            backgroundColor: Color.Transparent
          },
          contentStyle: contentStyle
        },
        scrollEffectStyle: {
          backgroundStyle: {
            backgroundColor: Color.Transparent
          },
          contentStyle: contentStyle
        },
        systemMaterialEffect: material
      },
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: false
    };
  }

  static getCapabilityReport(): MaterialCapabilityReport {
    const hdsNav: boolean = MaterialGate.isHdsNavigationSupported();
    const hdsSideBar: boolean = MaterialGate.isHdsSideBarSupported();
    const hdsCard: boolean = MaterialGate.isHdsListItemCardSupported();
    const hdsVisual: boolean = MaterialGate.isHdsVisualSupported();
    const hdsTabs: boolean = MaterialGate.isHdsTabsSupported();
    const hdsMat: boolean = MaterialGate.isHdsMaterialSupported();
    const uiImm: boolean = MaterialGate.isUiImmersiveMaterialSupported();
    let desc: string = 'API 26 合法作用域光感材质全开（HdsNavigation + HdsSideBar + 系统弹层）';
    if (!uiImm && hdsMat) {
      desc = 'HarmonyOS 6.1 (API 23) 兼容模式：HDS 原生材质 + ArkUI BlurStyle 降级';
    } else if (!uiImm && !hdsMat) {
      desc = '基础降级模式：标准容器 + BlurStyle / 语义纯色浮层';
    }
    return {
      sdkApiVersion: deviceInfo.sdkApiVersion,
      hdsNavigationSupported: hdsNav,
      hdsSideBarSupported: hdsSideBar,
      hdsListItemCardSupported: hdsCard,
      hdsVisualSupported: hdsVisual,
      hdsTabsSupported: hdsTabs,
      hdsMaterialSupported: hdsMat,
      uiImmersiveSupported: uiImm,
      fallbackDescription: desc
    };
  }
}

// Lawful in-content floating surface (composer, sticky approval bar, centered floating modals).
// Deliberately avoids uiMaterial.ImmersiveMaterial on ordinary content nodes to prevent
// HarmonyOS 7 API 26 "Material inactive: out of scope" runtime warnings.
export class FloatingSurfaceModifier implements AttributeModifier<CommonAttribute> {
  private isDark: boolean;
  private cornerRadius: number;
  private elevated: boolean;

  constructor(
    _tier?: MaterialTier,
    isDark: boolean = false,
    cornerRadius: number = 24,
    elevated: boolean = false
  ) {
    this.isDark = isDark;
    this.cornerRadius = cornerRadius;
    this.elevated = elevated;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    const palette: KimiColorPalette = getKimiPalette(this.isDark);
    instance.borderRadius(this.cornerRadius);
    instance.backgroundColor(this.isDark ? '#E01F1F1F' : '#EBFFFFFF');
    instance.backgroundBlurStyle(MaterialGate.resolveFallbackBlurStyle(), {
      colorMode: this.isDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
    });
    instance.border({ width: 0.5, color: palette.borderHairline });
    instance.shadow({
      radius: this.elevated ? 24 : 16,
      color: this.isDark ? '#52000000' : '#14000000',
      offsetX: 0,
      offsetY: this.elevated ? 8 : 4
    });
  }
}

// Modifier strictly for lawful API 26 system control scopes (Toggle / Slider / Select).
export class SystemControlMaterialModifier implements AttributeModifier<CommonAttribute> {
  private interactive: boolean;

  constructor(_tier?: MaterialTier, interactive: boolean = true) {
    this.interactive = interactive;
  }

  applyNormalAttribute(instance: CommonAttribute): void {
    if (!deviceInfo.apiAvailable('26.0.0')) {
      return;
    }
    const mat: uiMaterial.Material | undefined = MaterialGate.resolveImmersiveMaterial(undefined, this.interactive);
    if (mat !== undefined) {
      instance.systemMaterial(mat);
    }
  }
}

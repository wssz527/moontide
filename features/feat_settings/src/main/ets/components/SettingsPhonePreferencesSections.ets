import { common } from '@kit.AbilityKit';
import { PersistenceV2 } from '@kit.ArkUI';
import { notificationManager } from '@kit.NotificationKit';
import {
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  AgentCollapsePolicy,
  FocusColorModePreference,
  getWorkspaceFocusStore,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  APP_PREFERENCES_KEY,
  AppFontScale,
  AppPreferencesStore,
  getAppPreferencesStore,
  RunningSendBehavior,
  saveAppPreferences
} from '@kimi/core_storage';
import {
  APP_FONT_SCALE_OPTIONS,
  appFontScaleLabel,
  COLLAPSE_POLICY_OPTIONS,
  COLOR_MODE_OPTIONS,
  collapsePolicyLabel,
  colorModeLabel,
  parseAppFontScale,
  parseCollapsePolicy,
  parseColorMode,
  parseRunningSendBehavior,
  RUNNING_SEND_BEHAVIOR_OPTIONS,
  runningSendBehaviorLabel,
  SegmentedOption
} from '../models/SettingsUiTypes';
import { SegmentedPills } from './common/SettingsPrimitives';
import {
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsMenuItemRow,
  SettingsNavItemRow,
  SettingsRowDivider,
  SettingsSwitchItemRow
} from './common/SettingsNativeRows';

type NotificationPermissionStatus = 'checking' | 'enabled' | 'disabled' | 'unavailable';

@ComponentV2
export struct SettingsPhonePreferencesSections {
  @Param isModalMode: boolean = false;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private persistFailed: boolean = false;
  @Local private persistErrorText: string = '';
  @Local private notificationPermission: NotificationPermissionStatus = 'checking';
  @Local private requestingNotifications: boolean = false;
  @Local private notificationHint: string = '';

  @Monitor('focus.appInForeground')
  onForegroundChanged(): void {
    if (this.focus.appInForeground && !this.requestingNotifications) {
      void this.refreshNotificationPermission();
    }
  }

  @Monitor('focus.colorModePreference')
  onColorModeChanged(): void {
    this.prefs.colorModePreference = this.focus.colorModePreference;
  }

  @Monitor('focus.smartHoldingHandEnabled')
  onHoldingHandEnabledChanged(): void {
    this.prefs.smartHoldingHandEnabled = this.focus.smartHoldingHandEnabled;
  }

  @Monitor('focus.edgeFlowLightEnabled')
  onEdgeFlowLightChanged(): void {
    this.prefs.edgeFlowLightEnabled = this.focus.edgeFlowLightEnabled;
  }

  @Monitor('focus.agentCollapsePolicy')
  onCollapsePolicyChanged(): void {
    this.prefs.agentCollapsePolicy = this.focus.agentCollapsePolicy;
  }

  aboutToAppear(): void {
    void this.refreshNotificationPermission();
    PersistenceV2.notifyOnError((key: string, reason: 'quota' | 'serialization' | 'unknown',
      message: string): void => {
      if (key !== APP_PREFERENCES_KEY) {
        return;
      }
      this.persistFailed = true;
      this.persistErrorText = message.length > 0
        ? message
        : (reason === 'quota' ? '本机存储配额不足' : '偏好写入失败');
    });
  }

  aboutToDisappear(): void {
    PersistenceV2.notifyOnError(undefined);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private verifyPersisted(): void {
    this.persistFailed = false;
    this.persistErrorText = '';
    let connected: boolean = false;
    try {
      connected = PersistenceV2.keys().indexOf(APP_PREFERENCES_KEY) >= 0;
    } catch (_err) {
      connected = false;
    }
    if (!connected) {
      this.persistFailed = true;
      this.persistErrorText = '偏好存储未连接，重启应用后再试';
      return;
    }
    try {
      PersistenceV2.save(APP_PREFERENCES_KEY);
    } catch (_err) {
      this.persistFailed = true;
      this.persistErrorText = '偏好写入失败';
    }
  }

  private applyColorMode(raw: string): void {
    const mode: FocusColorModePreference = parseColorMode(raw);
    if (mode === this.focus.colorModePreference) {
      return;
    }
    this.focus.colorModePreference = mode;
    this.prefs.colorModePreference = mode;
    this.verifyPersisted();
  }

  private toggleSmartHoldingHand(enabled: boolean): void {
    if (enabled === this.focus.smartHoldingHandEnabled) {
      return;
    }
    this.focus.smartHoldingHandEnabled = enabled;
    this.prefs.smartHoldingHandEnabled = enabled;
    this.verifyPersisted();
  }

  private toggleEdgeFlowLight(enabled: boolean): void {
    if (enabled === this.focus.edgeFlowLightEnabled) {
      return;
    }
    this.focus.edgeFlowLightEnabled = enabled;
    this.prefs.edgeFlowLightEnabled = enabled;
    this.verifyPersisted();
  }

  private applyCollapsePolicy(raw: string): void {
    const policy: AgentCollapsePolicy = parseCollapsePolicy(raw);
    if (policy === this.focus.agentCollapsePolicy) {
      return;
    }
    this.focus.agentCollapsePolicy = policy;
    this.prefs.agentCollapsePolicy = policy;
    this.verifyPersisted();
  }

  private applyRunningSendBehavior(raw: string): void {
    const behavior: RunningSendBehavior = parseRunningSendBehavior(raw);
    if (behavior === this.prefs.runningSendBehavior) {
      return;
    }
    this.prefs.runningSendBehavior = behavior;
    saveAppPreferences();
    this.verifyPersisted();
    void HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
  }

  private applyAppFontScale(raw: string): void {
    const scale: AppFontScale = parseAppFontScale(raw);
    if (scale === this.prefs.appFontScale) {
      return;
    }
    this.prefs.appFontScale = scale;
    saveAppPreferences();
    this.verifyPersisted();
    void HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
  }

  private toggleHapticFeedback(enabled: boolean): void {
    if (enabled === this.prefs.hapticFeedbackEnabled) {
      return;
    }
    this.prefs.hapticFeedbackEnabled = enabled;
    saveAppPreferences();
    this.verifyPersisted();
    if (enabled) {
      void HapticFeedback.trigger('selection', true);
    }
  }

  private async refreshNotificationPermission(): Promise<void> {
    try {
      const enabled: boolean = await notificationManager.isNotificationEnabled();
      this.notificationPermission = enabled ? 'enabled' : 'disabled';
      if (enabled) {
        this.notificationHint = '';
      }
    } catch (_err) {
      this.notificationPermission = 'unavailable';
    }
  }

  private async requestNotificationPermission(): Promise<void> {
    if (this.requestingNotifications) {
      return;
    }
    this.requestingNotifications = true;
    this.notificationHint = '';
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (host !== undefined) {
        await notificationManager.requestEnableNotification(host);
      }
    } catch (_err) {
    } finally {
      await this.refreshNotificationPermission();
      if (this.notificationPermission !== 'enabled') {
        this.notificationHint = '可在系统设置的应用通知中开启月引通知。';
      }
      this.requestingNotifications = false;
    }
  }

  private notificationPermissionLabel(): string {
    switch (this.notificationPermission) {
      case 'enabled':
        return '已开启';
      case 'disabled':
        return '未开启';
      case 'unavailable':
        return '暂时无法读取';
      default:
        return '正在读取…';
    }
  }

  @Builder
  private renderColorModeMenu(): void {
    Menu() {
      ForEach(COLOR_MODE_OPTIONS, (opt: SegmentedOption) => {
        MenuItem({ content: opt.label })
          .selected(this.focus.colorModePreference === opt.value)
          .selectIcon(true)
          .onClick(() => {
            this.applyColorMode(opt.value);
          })
      }, (opt: SegmentedOption) => `theme-${opt.value}`)
    }
    .font({ size: scaleChromeFontSize(14, this.prefs.appFontScale), weight: FontWeight.Regular })
  }

  @Builder
  private renderCollapsePolicyMenu(): void {
    Menu() {
      ForEach(COLLAPSE_POLICY_OPTIONS, (opt: SegmentedOption) => {
        MenuItem({ content: opt.label })
          .selected(this.focus.agentCollapsePolicy === opt.value)
          .selectIcon(true)
          .onClick(() => {
            this.applyCollapsePolicy(opt.value);
          })
      }, (opt: SegmentedOption) => `collapse-${opt.value}`)
    }
    .font({ size: scaleChromeFontSize(14, this.prefs.appFontScale), weight: FontWeight.Regular })
  }

  @Builder
  private renderFontPreviewCard(): void {
    Column({ space: 8 }) {
      Row() {
        Text('用户消息：帮我排查首页在窄屏下的排版问题')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
          .fontColor(this.palette().userBubbleText)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(KimiRadiusScale.MEDIUM)
          .backgroundColor(this.palette().userBubbleBg)
          .width('100%')
      }
      .width('100%')

      Text('回复正文：已定位到标题换行约束，并给出了最小修复方案。')
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(21, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .width('100%')

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(scaleChromeFontSize(13, this.prefs.appFontScale))
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
        Text('侧栏标题：修复移动端列表刷新问题')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .borderRadius(KimiRadiusScale.SMALL)
      .backgroundColor(this.palette().sidebarBg)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().canvasBg)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }

  build() {
    Column({ space: KimiSpacing.MD }) {
      if (this.persistFailed) {
        StatusPlaceholderCard({
          tone: 'error',
          title: '设置未能保存到本机',
          description: this.persistErrorText.length > 0
            ? `${this.persistErrorText}。重启应用后可能恢复原值，请重试保存。`
            : '重启应用后可能恢复原值，请重试保存。',
          actionLabel: '重试',
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onAction: (): void => {
            this.verifyPersisted();
          }
        })
      }

      SettingsGroupedCard({
        groupTitle: '外观与阅读',
        isDark: this.focus.isDarkTheme(),
        isModalMode: this.isModalMode
      }) {
        SettingsMenuItemRow({
          rowTitle: '主题',
          rowValue: colorModeLabel(this.focus.colorModePreference),
          isDark: this.focus.isDarkTheme()
        }) {
          this.renderColorModeMenu()
        }

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        Column({ space: KimiSpacing.XS }) {
          Row({ space: KimiSpacing.XS }) {
            Text('分级字号')
              .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .layoutWeight(1)
            Text(appFontScaleLabel(this.prefs.appFontScale))
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
          }
          .width('100%')

          SegmentedPills({
            options: APP_FONT_SCALE_OPTIONS,
            selectedValue: this.prefs.appFontScale,
            isDark: this.focus.isDarkTheme(),
            compact: true,
            embeddedInCard: true,
            onSelect: (value: string): void => {
              this.applyAppFontScale(value);
            }
          })

          this.renderFontPreviewCard()
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 12, bottom: 12 })

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        SettingsSwitchItemRow({
          rowTitle: '边缘微流光',
          isOn: this.focus.edgeFlowLightEnabled,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.toggleEdgeFlowLight(isOn);
          }
        })
        Text('仅在有执行中的会话时亮起')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        SettingsKeyValueRow({
          rowTitle: '系统通知权限',
          rowValue: this.notificationPermissionLabel(),
          isDark: this.focus.isDarkTheme()
        })
        if (this.notificationPermission === 'disabled' || this.notificationPermission === 'unavailable') {
          SettingsNavItemRow({
            rowTitle: this.requestingNotifications ? '正在请求权限…' : '开启系统通知权限',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            showArrow: false,
            enabledState: !this.requestingNotifications,
            onTap: (): void => {
              void this.requestNotificationPermission();
            }
          })
          if (this.notificationHint.length > 0) {
            Text(this.notificationHint)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 12 })
          }
        }
        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
        SettingsSwitchItemRow({
          rowTitle: '任务完成通知',
          isOn: this.prefs.notifyTaskComplete,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.prefs.notifyTaskComplete = isOn;
            this.verifyPersisted();
          }
        })
        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
        SettingsSwitchItemRow({
          rowTitle: '权限请求与提问通知',
          isOn: this.prefs.notifyInteraction,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.prefs.notifyInteraction = isOn;
            this.verifyPersisted();
          }
        })
        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
        SettingsSwitchItemRow({
          rowTitle: '仅后台或非当前会话提醒',
          isOn: this.prefs.notifyBackgroundOnly,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.prefs.notifyBackgroundOnly = isOn;
            this.verifyPersisted();
          }
        })
      }

      SettingsGroupedCard({
        groupTitle: '对话习惯',
        isDark: this.focus.isDarkTheme(),
        isModalMode: this.isModalMode
      }) {
        Column({ space: KimiSpacing.XS }) {
          Row({ space: KimiSpacing.XS }) {
            Text('运行中发送默认行为')
              .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .layoutWeight(1)
            Text(runningSendBehaviorLabel(this.prefs.runningSendBehavior))
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
          }
          .width('100%')

          SegmentedPills({
            options: RUNNING_SEND_BEHAVIOR_OPTIONS,
            selectedValue: this.prefs.runningSendBehavior,
            isDark: this.focus.isDarkTheme(),
            compact: true,
            embeddedInCard: true,
            onSelect: (value: string): void => {
              this.applyRunningSendBehavior(value);
            }
          })

          Text('回复进行中发送新消息时，「排队」会在本轮完成后依次执行，「插队」会中断当前步骤并立即转向。')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 16, right: 14, top: 12, bottom: 12 })

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        SettingsMenuItemRow({
          rowTitle: '思考与工具折叠',
          rowValue: collapsePolicyLabel(this.focus.agentCollapsePolicy),
          isDark: this.focus.isDarkTheme()
        }) {
          this.renderCollapsePolicyMenu()
        }

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        SettingsSwitchItemRow({
          rowTitle: '分级触感反馈',
          isOn: this.prefs.hapticFeedbackEnabled,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.toggleHapticFeedback(isOn);
          }
        })
        Text('为回复完成、待审批请求与高危命令拦截提供不同强度的震动反馈')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })

        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

        SettingsSwitchItemRow({
          rowTitle: '智感握姿',
          isOn: this.focus.smartHoldingHandEnabled,
          isDark: this.focus.isDarkTheme(),
          onToggle: (isOn: boolean): void => {
            this.toggleSmartHoldingHand(isOn);
          }
        })
      }
    }
    .width('100%')
  }
}

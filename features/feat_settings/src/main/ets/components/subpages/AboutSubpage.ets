import { common } from '@kit.AbilityKit';
import { updateManager } from '@kit.AppGalleryKit';
import { DrawableDescriptor } from '@kit.ArkUI';
import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  MaterialCapabilityReport,
  MaterialGate,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  ServerCapabilities,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  CURRENT_PRIVACY_POLICY_VERSION,
  getAppPreferencesStore,
  resolveEffectiveUpdateManifestUrl,
  saveAppPreferences
} from '@kimi/core_storage';
import { AppUpdateManifest, fetchUpdateManifest, InstalledAppVersion, readInstalledAppVersion } from '../../models/AppUpdate';
import { SettingsSubpageId } from '../../models/SettingsUiTypes';
import {
  SETTINGS_ROW_MIN_HEIGHT,
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsNavItemRow,
  SettingsRowDivider,
  settingsRowPressFeedback
} from '../common/SettingsNativeRows';

const DEVELOPER_UNLOCK_TAPS: number = 5;
const DEVELOPER_TAP_TIMEOUT_MS: number = 2000;
const LATEST_VERSION_STATUS: string = '当前已是最新版本';
const GALLERY_UPDATE_STATUS: string = '华为应用市场发现了新版本，可打开应用市场完成更新。';
const LOCAL_UPDATE_GUIDE: string = '本地调试安装无法通过华为应用市场自动更新。通过华为 AGC 邀请测试安装后，可直接检查应用市场更新。';

@ComponentV2
export struct AboutSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onOpenDeveloper?: () => void = undefined;
  @Param onOpenSubpage?: (page: SettingsSubpageId) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private caps: ServerCapabilities = DataSourceProvider.getActiveDataSource().getCapabilities();
  @Local private checkingUpdate: boolean = false;
  @Local private openingDownload: boolean = false;
  @Local private updateStatus: string = '';
  @Local private update: AppUpdateManifest | undefined = undefined;
  @Local private revokingPrivacy: boolean = false;
  @Local private appIconDrawable: DrawableDescriptor | undefined = undefined;

  private readonly installedVersion: InstalledAppVersion = readInstalledAppVersion();
  private readonly capabilityReport: MaterialCapabilityReport = MaterialGate.getCapabilityReport();
  private versionTaps: number = 0;
  private lastVersionTap: number = 0;
  private visible: boolean = false;

  aboutToAppear(): void {
    this.visible = true;
    this.caps = DataSourceProvider.getActiveDataSource().getCapabilities();
    this.resolveAppIconDrawable();
  }

  private resolveAppIconDrawable(): void {
    const iconRes: Resource | undefined = this.installedVersion.iconResource;
    if (iconRes === undefined) {
      return;
    }
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (host === undefined) {
        return;
      }
      if (iconRes.id > 0) {
        this.appIconDrawable = host.resourceManager.getDrawableDescriptor(iconRes.id);
      }
    } catch (_err) {
      this.appIconDrawable = undefined;
    }
  }

  aboutToDisappear(): void {
    this.visible = false;
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeDataSourceMode', 'focus.lastScenarioEventSeq')
  onContextChanged(): void {
    this.caps = DataSourceProvider.getActiveDataSource().getCapabilities();
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private modeLabel(): string {
    if (this.focus.activeDataSourceMode === 'live_relay') {
      return '公网中转';
    }
    if (this.focus.activeDataSourceMode === 'live_local') {
      return '局域网直连';
    }
    return '示例演示';
  }

  private openSubpage(page: SettingsSubpageId): void {
    if (page === 'developer' && this.onOpenDeveloper !== undefined) {
      this.onOpenDeveloper();
      return;
    }
    if (this.onOpenSubpage !== undefined) {
      this.onOpenSubpage(page);
    }
  }

  private showToast(message: string, duration: number = 1800): void {
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: duration
      });
    } catch (_err) {
    }
  }

  private tapVersion(): void {
    if (this.prefs.developerModeUnlocked) {
      return;
    }
    const now: number = Date.now();
    this.versionTaps = now - this.lastVersionTap > DEVELOPER_TAP_TIMEOUT_MS ? 1 : this.versionTaps + 1;
    this.lastVersionTap = now;
    const remaining: number = DEVELOPER_UNLOCK_TAPS - this.versionTaps;
    if (remaining === 0) {
      this.prefs.developerModeUnlocked = true;
      saveAppPreferences();
    }
    this.showToast(remaining === 0 ? '已解锁开发者选项' : `再点击 ${remaining} 次解锁开发者选项`, 1200);
  }

  private async checkForUpdates(): Promise<void> {
    if (this.checkingUpdate) {
      return;
    }
    this.checkingUpdate = true;
    this.updateStatus = '';
    this.update = undefined;
    const effectiveManifestUrl: string = resolveEffectiveUpdateManifestUrl(this.prefs.customUpdateManifestUrl);
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    let galleryStatus: string = this.installedVersion.localInstall ? LOCAL_UPDATE_GUIDE : '此设备无法使用华为应用市场检查更新。';
    try {
      if (host !== undefined && canIUse('SystemCapability.AppGalleryService.Distribution.Update')) {
        try {
          const result: updateManager.CheckUpdateResult = await updateManager.checkAppUpdate(host);
          if (!this.visible) {
            return;
          }
          if (result.updateAvailable === updateManager.UpdateAvailableCode.LATER_VERSION_EXIST) {
            galleryStatus = GALLERY_UPDATE_STATUS;
            const dialog: updateManager.ShowUpdateResultCode = await updateManager.showUpdateDialog(host);
            if (dialog === updateManager.ShowUpdateResultCode.SHOW_DIALOG_SUCCESS) {
              this.updateStatus = '发现新版本，请在华为应用市场完成更新。';
              return;
            }
          } else if (result.updateAvailable === updateManager.UpdateAvailableCode.LATER_VERSION_NOT_EXIST &&
            !this.installedVersion.localInstall) {
            galleryStatus = LATEST_VERSION_STATUS;
          }
        } catch (_err) {
          if (galleryStatus !== GALLERY_UPDATE_STATUS && !this.installedVersion.localInstall) {
            galleryStatus = '暂时无法通过华为应用市场检查更新，请稍后重试。';
          }
        }
      }
      if (!this.visible) {
        return;
      }
      if (effectiveManifestUrl.length === 0) {
        this.updateStatus = galleryStatus;
        return;
      }
      try {
        const manifest: AppUpdateManifest = await fetchUpdateManifest(effectiveManifestUrl);
        if (!this.visible) {
          return;
        }
        if (manifest.versionCode > this.installedVersion.versionCode) {
          this.update = manifest;
        } else {
          this.updateStatus = galleryStatus === LATEST_VERSION_STATUS || galleryStatus === GALLERY_UPDATE_STATUS
            ? galleryStatus : '更新清单中没有更新版本。';
        }
      } catch (_err) {
        if (this.visible) {
          const manifestError: string = '无法读取更新清单，请检查网络或配置后重试。';
          this.updateStatus = galleryStatus === GALLERY_UPDATE_STATUS ? `${galleryStatus}\n${manifestError}` : manifestError;
        }
      }
    } finally {
      this.checkingUpdate = false;
    }
  }

  private async openDownload(downloadUrl: string): Promise<void> {
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    this.openingDownload = true;
    this.updateStatus = '';
    try {
      if (host === undefined) {
        throw new Error('Missing UI ability context');
      }
      await host.startAbility({
        action: 'ohos.want.action.viewData',
        entities: ['entity.system.browsable'],
        uri: downloadUrl
      });
    } catch (_err) {
      this.updateStatus = '无法打开下载页面，请确认设备已安装可打开网页的浏览器。';
    } finally {
      this.openingDownload = false;
    }
  }

  private confirmRevokePrivacy(): void {
    if (this.revokingPrivacy) {
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '撤回隐私授权',
      message: '撤回后，月引将停止远程连接、清除本机保存的登录凭证与直连记录并退出应用。下次启动需重新同意后使用。',
      autoCancel: true,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '确认撤回并退出',
        fontColor: this.palette().dangerRed,
        action: () => {
          if (this.revokingPrivacy) {
            return;
          }
          this.revokingPrivacy = true;
          this.focus.requestPrivacyRevoke();
        }
      }
    });
  }

  @Builder
  private renderBrandHeader(): void {
    Column({ space: 8 }) {
      if (this.appIconDrawable !== undefined) {
        Image(this.appIconDrawable)
          .width(56)
          .height(56)
          .borderRadius(14)
          .objectFit(ImageFit.Cover)
          .border({ width: 0.5, color: this.palette().borderHairline })
          .onError(() => {
            this.appIconDrawable = undefined;
          })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.moon_fill'))
            .fontSize(28)
            .fontColor([this.palette().primaryOnBrand])
        }
        .width(56)
        .height(56)
        .borderRadius(14)
        .backgroundColor(this.palette().primaryBrand)
      }

      Text('月引')
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_LG, this.prefs.appFontScale))
        .lineHeight(scaleChromeLineHeight(26, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textPrimary)

      Text(`v${this.installedVersion.versionName} (${this.installedVersion.versionCode})`)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleChromeLineHeight(17, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)

      Text('独立开发的第三方 HarmonyOS 客户端，与 Kimi / 月之暗面（Moonshot AI）无隶属关系')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ left: 12, right: 12 })
    }
    .width('100%')
    .padding({ top: 12, bottom: 6 })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private renderUpdateCheck(): void {
    SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
      SettingsNavItemRow({
        rowTitle: this.checkingUpdate ? '正在检查更新…' : '检查更新',
        titleTone: this.palette().accentLink,
        isDark: this.focus.isDarkTheme(),
        showArrow: false,
        enabledState: !this.checkingUpdate && !this.openingDownload,
        onTap: (): void => {
          void this.checkForUpdates();
        }
      })
      if (this.update !== undefined) {
        SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
        Column({ space: KimiSpacing.XS }) {
          Text(`新版本 ${this.update.versionName}`)
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .width('100%')
          if (this.update.releaseNotes) {
            Text(this.update.releaseNotes)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
          }
          if (!this.update.downloadUrl) {
            Text('此版本尚未提供下载链接。')
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })
        if (this.update.downloadUrl) {
          SettingsNavItemRow({
            rowTitle: '前往下载更新',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            enabledState: !this.openingDownload,
            onTap: (): void => {
              const link: string | undefined = this.update?.downloadUrl;
              if (link) {
                void this.openDownload(link);
              }
            }
          })
        }
      }
      if (this.updateStatus.length > 0) {
        Text(this.updateStatus)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
      }
    }
  }

  @Builder
  private renderLegalAndPrivacyCard(): void {
    SettingsGroupedCard({
      groupTitle: '协议与隐私',
      isDark: this.focus.isDarkTheme(),
      isModalMode: this.isModalMode
    }) {
      SettingsNavItemRow({
        rowTitle: '用户协议',
        rowValue: '查看全文',
        isDark: this.focus.isDarkTheme(),
        onTap: (): void => {
          this.openSubpage('user_agreement');
        }
      })
      SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
      SettingsNavItemRow({
        rowTitle: '隐私政策',
        rowValue: CURRENT_PRIVACY_POLICY_VERSION,
        isDark: this.focus.isDarkTheme(),
        onTap: (): void => {
          this.openSubpage('privacy_policy');
        }
      })
      SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
      Row({ space: KimiSpacing.SM }) {
        Column({ space: 2 }) {
          Text('撤回隐私授权')
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
            .fontColor(this.palette().dangerRed)
            .width('100%')
          Text('清除本地登录态与凭证，并退出应用')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: SETTINGS_ROW_MIN_HEIGHT })
      .padding({ left: 16, right: 14, top: 10, bottom: 10 })
      .alignItems(VerticalAlign.Center)
      .attributeModifier(settingsRowPressFeedback(this.focus.isDarkTheme()))
      .hoverEffect(HoverEffect.None)
      .onClick(() => {
        this.confirmRevokePrivacy();
      })
    }
  }

  build() {
    Column() {
      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          this.renderBrandHeader()

          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsKeyValueRow({
              rowTitle: '作者',
              rowValue: '我叫拉拉呀',
              isDark: this.focus.isDarkTheme()
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: '版本',
              rowValue: `${this.installedVersion.versionName} (${this.installedVersion.versionCode})`,
              isDark: this.focus.isDarkTheme(),
              showArrow: false,
              onTap: (): void => {
                this.tapVersion();
              }
            })
          }

          this.renderUpdateCheck()

          SettingsGroupedCard({
            groupTitle: '问题反馈',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            SettingsNavItemRow({
              rowTitle: '问题反馈与诊断报告',
              rowValue: '填写说明或导出诊断',
              isDark: this.focus.isDarkTheme(),
              onTap: (): void => {
                this.openSubpage('feedback');
              }
            })
          }

          this.renderLegalAndPrivacyCard()

          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsKeyValueRow({
              rowTitle: '系统接口',
              rowValue: `HarmonyOS API ${this.capabilityReport.sdkApiVersion}`,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '协议基线',
              rowValue: `Desktop ${this.caps.serverVersion}`,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '数据源',
              rowValue: this.modeLabel(),
              isDark: this.focus.isDarkTheme()
            })
          }

          if (this.prefs.developerModeUnlocked || this.focus.isDemoMode) {
            SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
              SettingsNavItemRow({
                rowTitle: '开发者选项',
                rowValue: this.focus.debugOverlayVisible ? '浮窗已开' : '',
                isDark: this.focus.isDarkTheme(),
                onTap: (): void => {
                  this.openSubpage('developer');
                }
              })
            }
          }
        }
        .width('100%')
        .padding({
          left: KimiSpacing.MD,
          right: KimiSpacing.MD,
          top: KimiSpacing.SM,
          bottom: this.bottomReserveVp
        })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}

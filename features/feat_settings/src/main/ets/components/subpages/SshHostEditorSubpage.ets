import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  DataSourceProvider,
  getWorkspaceFocusStore,
  SaveSshHostRequest,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { PendingSshHostDraft, takePendingSshHostDraft } from '../../models/SettingsSubpageSessionCache';
import { SettingsInlineField } from '../common/SettingsPrimitives';
import { SettingsGroupedCard, SettingsRowDivider, SettingsSwitchItemRow } from '../common/SettingsNativeRows';

@ComponentV2
export struct SshHostEditorSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;
  @Param onDone?: () => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private hostFormId: string = '';
  @Local private hostFormName: string = '';
  @Local private hostFormHost: string = '';
  @Local private hostFormIdentityFile: string = '';
  @Local private hostFormEnabled: boolean = true;
  @Local private saving: boolean = false;
  @Local private noticeText: string = '';
  @Local private noticeError: boolean = false;

  private existingIds: string[] = [];
  private disposed: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  aboutToAppear(): void {
    this.disposed = false;
    const draft: PendingSshHostDraft = takePendingSshHostDraft();
    this.existingIds = draft.existingIds;
    if (draft.host !== undefined) {
      this.hostFormId = draft.host.id;
      this.hostFormName = draft.host.name;
      this.hostFormHost = draft.host.host;
      this.hostFormIdentityFile = draft.host.identityFile;
      this.hostFormEnabled = draft.host.enabled;
    } else {
      this.hostFormId = '';
      this.hostFormName = '';
      this.hostFormHost = '';
      this.hostFormIdentityFile = '';
      this.hostFormEnabled = true;
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private nextHostId(raw: string): string {
    let base: string = '';
    const source: string = raw.trim().toLowerCase();
    for (let i: number = 0; i < source.length; i++) {
      const code: number = source.charCodeAt(i);
      const valid: boolean = (code >= 97 && code <= 122) || (code >= 48 && code <= 57) || code === 45 || code === 95;
      base += valid ? source.charAt(i) : '-';
    }
    base = base.length > 0 ? base : 'host';
    let candidate: string = `ssh-${base}`;
    let suffix: number = 2;
    while (this.existingIds.indexOf(candidate) >= 0) {
      candidate = `ssh-${base}-${suffix}`;
      suffix += 1;
    }
    return candidate;
  }

  private async saveHost(): Promise<void> {
    if (this.saving) {
      return;
    }
    const target: string = this.hostFormHost.trim();
    if (target.length === 0 || target.indexOf(' ') >= 0) {
      this.noticeError = true;
      this.noticeText = '请填写不含空格的主机地址';
      return;
    }
    const name: string = this.hostFormName.trim();
    const request: SaveSshHostRequest = {
      host: target,
      name: name.length > 0 ? name : target,
      enabled: this.hostFormEnabled,
      identityFile: this.hostFormIdentityFile.trim()
    };
    const editing: boolean = this.hostFormId.length > 0;
    const hostId: string = editing ? this.hostFormId : this.nextHostId(target);
    this.saving = true;
    this.noticeError = false;
    this.noticeText = '';
    try {
      const ok: boolean = await DataSourceProvider.getActiveDataSource().saveSshHost(hostId, request);
      if (this.disposed) {
        return;
      }
      if (!ok) {
        this.noticeError = true;
        this.noticeText = '保存 SSH 主机失败';
        return;
      }
      this.focus.bumpHostMutation();
      if (this.onDone !== undefined) {
        this.onDone();
      }
    } catch (_err) {
      if (!this.disposed) {
        this.noticeError = true;
        this.noticeText = '保存 SSH 主机失败，请检查连接后重试';
      }
    } finally {
      if (!this.disposed) {
        this.saving = false;
      }
    }
  }

  build() {
    Column({ space: 0 }) {
      Scroll() {
        Column({ space: KimiSpacing.MD }) {
          SettingsGroupedCard({
            groupTitle: this.hostFormId.length > 0 ? '编辑 SSH 主机' : '添加 SSH 主机',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            Column({ space: KimiSpacing.SM }) {
              SettingsInlineField({
                fieldLabel: '名称',
                placeholder: 'GPU 服务器',
                fieldValue: this.hostFormName,
                isDark: this.focus.isDarkTheme(),
                enabledState: !this.saving,
                onValueChange: (value: string): void => {
                  this.hostFormName = value;
                }
              })
              SettingsInlineField({
                fieldLabel: '主机地址',
                placeholder: 'user@10.0.0.8 或别名',
                fieldValue: this.hostFormHost,
                isDark: this.focus.isDarkTheme(),
                enabledState: !this.saving,
                onValueChange: (value: string): void => {
                  this.hostFormHost = value;
                }
              })
              SettingsInlineField({
                fieldLabel: '私钥路径（可选）',
                placeholder: '~/.ssh/id_ed25519',
                fieldValue: this.hostFormIdentityFile,
                isDark: this.focus.isDarkTheme(),
                enabledState: !this.saving,
                onValueChange: (value: string): void => {
                  this.hostFormIdentityFile = value;
                }
              })
            }
            .width('100%')
            .padding(16)

            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

            SettingsSwitchItemRow({
              rowTitle: '启用此 SSH 主机',
              isOn: this.hostFormEnabled,
              isDark: this.focus.isDarkTheme(),
              enabledState: !this.saving,
              onToggle: (isOn: boolean): void => {
                this.hostFormEnabled = isOn;
              }
            })
          }

          if (this.noticeText.length > 0) {
            Text(this.noticeText)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.noticeError ? this.palette().dangerRed : this.palette().textSecondary)
              .width('100%')
              .padding({ left: 4, right: 4 })
          }
        }
        .width('100%')
        .padding({
          left: KimiSpacing.MD,
          right: KimiSpacing.MD,
          top: KimiSpacing.SM,
          bottom: KimiSpacing.MD
        })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)

      Row({ space: KimiSpacing.XS }) {
        Button('取消')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.PILL)
          .border({ width: 1, color: this.palette().borderHairline })
          .height(42)
          .layoutWeight(1)
          .enabled(!this.saving)
          .onClick(() => {
            if (this.onDone !== undefined) {
              this.onDone();
            }
          })

        Button(this.saving ? '正在保存…' : '保存')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .height(42)
          .layoutWeight(1)
          .enabled(!this.saving)
          .onClick(() => {
            void this.saveHost();
          })
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: Math.max(KimiSpacing.MD, this.bottomReserveVp)
      })
      .backgroundColor(this.palette().canvasBg)
      .border({ width: { top: 0.5 }, color: this.palette().borderHairline })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
  }
}

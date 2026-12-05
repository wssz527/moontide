import {
  getKimiPalette,
  KimiColorPalette,
  KimiSpacing,
  KimiTypography,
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
import { nextSshHostId } from '../../models/SettingsUiTypes';
import { PendingSshHostDraft, takePendingSshHostDraft } from '../../models/SettingsSubpageSessionCache';
import { SettingsInlineField } from '../common/SettingsPrimitives';
import {
  SettingsBottomActionBar,
  SettingsGroupedCard,
  SettingsRowDivider,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';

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

  @Computed
  get palette(): KimiColorPalette {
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
    const hostId: string = this.hostFormId.length > 0 ? this.hostFormId : nextSshHostId(target, this.existingIds);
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
              .fontColor(this.noticeError ? this.palette.dangerRed : this.palette.textSecondary)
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

      SettingsBottomActionBar({
        secondaryLabel: '取消',
        primaryLabel: this.saving ? '正在保存…' : '保存',
        secondaryEnabled: !this.saving,
        primaryEnabled: !this.saving,
        isDark: this.focus.isDarkTheme(),
        bottomReserveVp: this.bottomReserveVp,
        onSecondary: (): void => {
          if (this.onDone !== undefined) {
            this.onDone();
          }
        },
        onPrimary: (): void => {
          void this.saveHost();
        }
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.canvasBg)
  }
}

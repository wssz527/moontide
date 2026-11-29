import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  BatchSessionActionResult,
  DataSourceProvider,
  getWorkspaceFocusStore,
  RemoteSourceSnapshot,
  SessionListQuery,
  SessionListResponse,
  SessionSummary,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SettingsLoadState } from '../../models/SettingsLoadSupport';
import { SettingsActionChip } from '../common/SettingsPrimitives';
import { SettingsGroupedCard, SettingsInlineText } from '../common/SettingsNativeRows';
import { SettingsSkeletonRows, SettingsStateNotice } from '../common/SettingsLoadStates';

export type SessionMaintenanceKind = 'archived' | 'cleanup';
type CleanupStatusKey = 'any' | 'completed' | 'idle';
type CleanupAgeKey = 'all' | 'week' | 'month';

@ComponentV2
export struct SessionMaintenanceSubpage {
  @Param kind: SessionMaintenanceKind = 'archived';
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private loadState: SettingsLoadState = 'loading';
  @Local private archived: SessionSummary[] = [];
  @Local private candidates: SessionSummary[] = [];
  @Local private cleanupStatus: CleanupStatusKey = 'any';
  @Local private cleanupAge: CleanupAgeKey = 'all';
  @Local private busyKey: string = '';
  @Local private noticeText: string = '';

  private disposed: boolean = false;
  private pageSource: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isCurrent(source: RemoteSourceSnapshot): boolean {
    return !this.disposed && this.pageSource === source && DataSourceProvider.isRemoteSourceCurrent(source, false);
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.pageSource = DataSourceProvider.captureRemoteSource();
    void this.loadSessions();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion', 'focus.activeDataSourceMode')
  onContextChanged(): void {
    this.pageSource = DataSourceProvider.captureRemoteSource();
    this.busyKey = '';
    this.noticeText = '';
    void this.loadSessions();
  }

  private async loadSessions(): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (!this.isCurrent(source)) {
      return;
    }
    this.loadState = 'loading';
    const query: SessionListQuery = {
      archived: this.kind === 'archived' ? 'true' : 'false',
      includeHosts: true
    };
    try {
      const response: SessionListResponse = await source.source.listSessions(query);
      if (!this.isCurrent(source)) {
        return;
      }
      if (this.kind === 'archived') {
        this.archived = response.items.slice();
      } else {
        this.candidates = response.items.slice();
      }
      this.loadState = 'ready';
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.loadState = 'failed';
      }
    }
  }

  private async restoreSession(session: SessionSummary): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (this.busyKey.length > 0 || !this.isCurrent(source)) {
      return;
    }
    this.busyKey = `restore:${session.id}`;
    try {
      const restored: SessionSummary = await source.source.restoreSession(session.id, session.hostId ?? '');
      if (this.isCurrent(source)) {
        if (restored.id.length === 0) {
          this.noticeText = '电脑未确认会话恢复';
          return;
        }
        this.archived = this.archived.filter((item: SessionSummary): boolean =>
          item.id !== session.id || item.hostId !== session.hostId);
        this.focus.bumpSessionMutation();
        this.noticeText = `已恢复「${session.title}」`;
      }
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.noticeText = '恢复会话失败，请重试';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async deleteArchivedSession(session: SessionSummary): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    if (this.busyKey.length > 0 || !this.isCurrent(source)) {
      return;
    }
    this.busyKey = `delete:${session.id}`;
    try {
      const deleted: boolean = await source.source.deleteSession(session.id, session.hostId ?? '');
      if (this.isCurrent(source)) {
        if (!deleted) {
          this.noticeText = '电脑未确认会话删除';
          return;
        }
        this.archived = this.archived.filter((item: SessionSummary): boolean =>
          item.id !== session.id || item.hostId !== session.hostId);
        this.focus.bumpSessionMutation();
        this.noticeText = `已删除「${session.title}」`;
      }
    } catch (_err) {
      if (this.isCurrent(source)) {
        this.noticeText = '删除会话失败，请重试';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private matchesCleanup(session: SessionSummary): boolean {
    if (this.cleanupStatus === 'completed' &&
      !session.metadataRawJson.replace(/\s+/g, '').includes('"completed":true')) {
      return false;
    }
    if (this.cleanupStatus === 'idle' && session.activity !== 'idle') {
      return false;
    }
    if (this.cleanupAge === 'all') {
      return true;
    }
    const updated: number = Date.parse(session.updatedAt);
    if (Number.isNaN(updated)) {
      return true;
    }
    const days: number = this.cleanupAge === 'week' ? 7 : 30;
    return Date.now() - updated >= days * 24 * 60 * 60 * 1000;
  }

  private cleanupTargets(): SessionSummary[] {
    return this.candidates.filter((session: SessionSummary): boolean => this.matchesCleanup(session));
  }

  private async runCleanup(): Promise<void> {
    const source: RemoteSourceSnapshot = this.pageSource;
    const targets: SessionSummary[] = this.cleanupTargets();
    if (this.busyKey.length > 0 || targets.length === 0 || !this.isCurrent(source)) {
      return;
    }
    this.busyKey = 'cleanup';
    const idsByHost: Map<string, string[]> = new Map<string, string[]>();
    for (const session of targets) {
      const hostId: string = session.hostId ?? '';
      const ids: string[] = idsByHost.get(hostId) ?? [];
      ids.push(session.id);
      idsByHost.set(hostId, ids);
    }
    try {
      const requests: Promise<BatchSessionActionResult>[] = [];
      idsByHost.forEach((ids: string[], hostId: string): void => {
        requests.push(source.source.batchArchiveSessions(ids, hostId));
      });
      const results: PromiseSettledResult<BatchSessionActionResult>[] = await Promise.allSettled(requests);
      if (!this.isCurrent(source)) {
        return;
      }
      let succeeded: number = 0;
      for (const result of results) {
        if (result.status === 'fulfilled') {
          succeeded += result.value.succeeded;
        }
      }
      const unconfirmed: number = targets.length - succeeded;
      this.noticeText = unconfirmed > 0
        ? `已归档 ${succeeded} 条，${unconfirmed} 条未确认` : `已归档 ${succeeded} 条`;
      this.focus.bumpSessionMutation();
      await this.loadSessions();
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  @Builder
  private renderFilterChip(label: string, active: boolean, onTap: () => void): void {
    Text(label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(active ? this.palette().primaryOnBrand : this.palette().textSecondary)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadiusScale.PILL)
      .backgroundColor(active ? this.palette().primaryBrand : this.palette().surfaceSubtle)
      .onClick(onTap)
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.MD }) {
        if (this.noticeText.length > 0) {
          Text(this.noticeText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .backgroundColor(this.palette().surfaceSubtle)
        }

        if (this.loadState === 'loading') {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsSkeletonRows({
              rowCount: 3,
              isDark: this.focus.isDarkTheme(),
              hint: this.kind === 'archived' ? '正在读取已归档会话…' : '正在读取可归档会话…'
            })
          }
        } else if (this.loadState === 'failed') {
          SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
            SettingsStateNotice({
              state: 'failed',
              isDark: this.focus.isDarkTheme(),
              failedTitle: '会话列表读取失败',
              failedHint: '受控电脑休眠或网络中断时无法读取；请重试。',
              onRetry: (): void => {
                void this.loadSessions();
              }
            })
          }
        } else if (this.kind === 'archived') {
          if (this.archived.length === 0) {
            SettingsGroupedCard({ isDark: this.focus.isDarkTheme(), isModalMode: this.isModalMode }) {
              SettingsStateNotice({
                state: 'empty',
                isDark: this.focus.isDarkTheme(),
                emptyTitle: '暂无已归档会话',
                emptyHint: '归档后的会话会显示在这里，可随时恢复或永久删除。'
              })
            }
          } else {
            Column({ space: KimiSpacing.XS }) {
              ForEach(this.archived, (session: SessionSummary) => {
                Row({ space: KimiSpacing.XS }) {
                  Text(session.title)
                    .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                    .fontColor(this.palette().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  SettingsInlineText({
                    label: '恢复',
                    tone: 'primary',
                    isDark: this.focus.isDarkTheme(),
                    enabledState: this.busyKey.length === 0,
                    onTap: (): void => {
                      void this.restoreSession(session);
                    }
                  })
                  SettingsInlineText({
                    label: '删除',
                    tone: 'danger',
                    isDark: this.focus.isDarkTheme(),
                    enabledState: this.busyKey.length === 0,
                    onTap: (): void => {
                      void this.deleteArchivedSession(session);
                    }
                  })
                }
                .width('100%')
                .padding(12)
                .borderRadius(KimiRadiusScale.MEDIUM)
                .backgroundColor(this.palette().surfaceSubtle)
              }, (session: SessionSummary) => `${session.hostId}#${session.id}`)
            }
            .width('100%')
          }
        } else {
          SettingsGroupedCard({
            groupTitle: '筛选条件',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            Column({ space: KimiSpacing.SM }) {
              Row({ space: 6 }) {
                this.renderFilterChip('全部状态', this.cleanupStatus === 'any', () => {
                  this.cleanupStatus = 'any';
                })
                this.renderFilterChip('已完成', this.cleanupStatus === 'completed', () => {
                  this.cleanupStatus = 'completed';
                })
                this.renderFilterChip('空闲', this.cleanupStatus === 'idle', () => {
                  this.cleanupStatus = 'idle';
                })
              }
              .width('100%')

              Row({ space: 6 }) {
                this.renderFilterChip('不限时间', this.cleanupAge === 'all', () => {
                  this.cleanupAge = 'all';
                })
                this.renderFilterChip('7 天前', this.cleanupAge === 'week', () => {
                  this.cleanupAge = 'week';
                })
                this.renderFilterChip('30 天前', this.cleanupAge === 'month', () => {
                  this.cleanupAge = 'month';
                })
              }
              .width('100%')

              Text(`匹配 ${this.cleanupTargets().length} 条会话`)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .width('100%')

              Row({ space: KimiSpacing.XS }) {
                SettingsActionChip({
                  label: '批量归档',
                  tone: 'danger',
                  isDark: this.focus.isDarkTheme(),
                  busy: this.busyKey === 'cleanup',
                  enabledState: this.busyKey.length === 0 && this.cleanupTargets().length > 0,
                  onAction: (): void => {
                    void this.runCleanup();
                  }
                })
                Blank()
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .alignItems(HorizontalAlign.Start)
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
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}

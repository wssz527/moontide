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
  getWorkspaceFocusStore,
  RemoteSourceSnapshot,
  SessionListQuery,
  SessionListResponse,
  SessionSummary,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { SettingsActionChip } from '../common/SettingsPrimitives';
import { SettingsGroupedCard, SettingsInlineText, SettingsScrollPage } from '../common/SettingsNativeRows';
import { SettingsPageState } from '../common/SettingsSubpageLifecycle';
import { SettingsNoticeBanner } from '../common/SettingsNoticeBanner';
import { SettingsAsyncSection } from '../common/SettingsAsyncSection';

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

  @Local private archived: SessionSummary[] = [];
  @Local private candidates: SessionSummary[] = [];
  @Local private cleanupStatus: CleanupStatusKey = 'any';
  @Local private cleanupAge: CleanupAgeKey = 'all';
  @Local private page: SettingsPageState = new SettingsPageState((_silent: boolean): void => {
    void this.loadSessions();
  });

  @Computed
  get palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  @Computed
  get cleanupTargets(): SessionSummary[] {
    return this.candidates.filter((session: SessionSummary): boolean => this.matchesCleanup(session));
  }

  aboutToAppear(): void {
    this.page.appear();
  }

  aboutToDisappear(): void {
    this.page.disappear();
  }

  @Monitor('focus.activeDeviceId', 'focus.activeHostId', 'focus.activeRelayRegion', 'focus.activeDataSourceMode')
  onContextChanged(): void {
    this.page.refreshSource();
    this.page.busyKey = '';
    this.page.clearNotice();
    void this.loadSessions();
  }

  private async loadSessions(): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (!this.page.isCurrent(source)) {
      return;
    }
    const token: number = this.page.beginLoad(false, false);
    this.page.loadState = 'loading';
    const query: SessionListQuery = {
      archived: this.kind === 'archived' ? 'true' : 'false',
      includeHosts: true
    };
    try {
      const response: SessionListResponse = await source.source.listSessions(query);
      if (!this.page.isTokenCurrent(source, token)) {
        return;
      }
      if (this.kind === 'archived') {
        this.archived = response.items.slice();
      } else {
        this.candidates = response.items.slice();
      }
      this.page.loadState = 'ready';
    } catch (_err) {
      if (this.page.isTokenCurrent(source, token)) {
        this.page.loadState = 'failed';
      }
    }
  }

  private async restoreSession(session: SessionSummary): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (this.page.isBusy || !this.page.isCurrent(source)) {
      return;
    }
    this.page.busyKey = `restore:${session.id}`;
    try {
      const restored: SessionSummary = await source.source.restoreSession(session.id, session.hostId ?? '');
      if (this.page.isCurrent(source)) {
        if (restored.id.length === 0) {
          this.page.setNotice('电脑未确认会话恢复');
          return;
        }
        this.archived = this.archived.filter((item: SessionSummary): boolean =>
          item.id !== session.id || item.hostId !== session.hostId);
        this.focus.bumpSessionMutation();
        this.page.setNotice(`已恢复「${session.title}」`);
      }
    } catch (_err) {
      if (this.page.isCurrent(source)) {
        this.page.setNotice('恢复会话失败，请重试');
      }
    } finally {
      if (!this.page.isDisposed) {
        this.page.busyKey = '';
      }
    }
  }

  private async deleteArchivedSession(session: SessionSummary): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    if (this.page.isBusy || !this.page.isCurrent(source)) {
      return;
    }
    this.page.busyKey = `delete:${session.id}`;
    try {
      const deleted: boolean = await source.source.deleteSession(session.id, session.hostId ?? '');
      if (this.page.isCurrent(source)) {
        if (!deleted) {
          this.page.setNotice('电脑未确认会话删除');
          return;
        }
        this.archived = this.archived.filter((item: SessionSummary): boolean =>
          item.id !== session.id || item.hostId !== session.hostId);
        this.focus.bumpSessionMutation();
        this.page.setNotice(`已删除「${session.title}」`);
      }
    } catch (_err) {
      if (this.page.isCurrent(source)) {
        this.page.setNotice('删除会话失败，请重试');
      }
    } finally {
      if (!this.page.isDisposed) {
        this.page.busyKey = '';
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

  private async runCleanup(): Promise<void> {
    const source: RemoteSourceSnapshot = this.page.source;
    const targets: SessionSummary[] = this.cleanupTargets;
    if (this.page.isBusy || targets.length === 0 || !this.page.isCurrent(source)) {
      return;
    }
    this.page.busyKey = 'cleanup';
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
      if (!this.page.isCurrent(source)) {
        return;
      }
      let succeeded: number = 0;
      for (const result of results) {
        if (result.status === 'fulfilled') {
          succeeded += result.value.succeeded;
        }
      }
      const unconfirmed: number = targets.length - succeeded;
      this.page.setNotice(unconfirmed > 0
        ? `已归档 ${succeeded} 条，${unconfirmed} 条未确认` : `已归档 ${succeeded} 条`);
      this.focus.bumpSessionMutation();
      await this.loadSessions();
    } finally {
      if (!this.page.isDisposed) {
        this.page.busyKey = '';
      }
    }
  }

  @Builder
  private renderFilterChip(label: string, active: boolean, onTap: () => void): void {
    Text(label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontColor(active ? this.palette.primaryOnBrand : this.palette.textSecondary)
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadiusScale.PILL)
      .backgroundColor(active ? this.palette.primaryBrand : this.palette.surfaceSubtle)
      .onClick(onTap)
  }

  build() {
    SettingsScrollPage({ isDark: this.focus.isDarkTheme(), bottomReserveVp: this.bottomReserveVp }) {
      SettingsNoticeBanner({
          noticeText: this.page.noticeText,
          isError: this.page.noticeError,
          isDark: this.focus.isDarkTheme()
        })

        SettingsAsyncSection({
          state: this.page.loadState,
          isEmpty: this.kind === 'archived' && this.archived.length === 0,
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode,
          wrapInCard: true,
          skeletonRows: 3,
          loadingHint: this.kind === 'archived' ? '正在读取已归档会话…' : '正在读取可归档会话…',
          failedTitle: '会话列表读取失败',
          failedHint: '受控电脑休眠或网络中断时无法读取；请重试。',
          emptyTitle: this.kind === 'archived' ? '暂无已归档会话' : '',
          emptyHint: '归档后的会话会显示在这里，可随时恢复或永久删除。',
          onRetry: (): void => {
            void this.loadSessions();
          }
        }) {
          if (this.kind === 'archived') {
            Column({ space: KimiSpacing.XS }) {
              ForEach(this.archived, (session: SessionSummary) => {
                Row({ space: KimiSpacing.XS }) {
                  Text(session.title)
                    .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                    .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                    .fontColor(this.palette.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  SettingsInlineText({
                    label: '恢复',
                    tone: 'primary',
                    isDark: this.focus.isDarkTheme(),
                    enabledState: !this.page.isBusy,
                    onTap: (): void => {
                      void this.restoreSession(session);
                    }
                  })
                  SettingsInlineText({
                    label: '删除',
                    tone: 'danger',
                    isDark: this.focus.isDarkTheme(),
                    enabledState: !this.page.isBusy,
                    onTap: (): void => {
                      void this.deleteArchivedSession(session);
                    }
                  })
                }
                .width('100%')
                .padding(12)
                .borderRadius(KimiRadiusScale.MEDIUM)
                .backgroundColor(this.palette.surfaceSubtle)
              }, (session: SessionSummary) => `${session.hostId}#${session.id}`)
            }
            .width('100%')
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

                Text(`匹配 ${this.cleanupTargets.length} 条会话`)
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                  .fontColor(this.palette.textSecondary)
                  .width('100%')

                Row({ space: KimiSpacing.XS }) {
                  SettingsActionChip({
                    label: '批量归档',
                    tone: 'danger',
                    isDark: this.focus.isDarkTheme(),
                    busy: this.page.busyKey === 'cleanup',
                    enabledState: !this.page.isBusy && this.cleanupTargets.length > 0,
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
    }
  }
}

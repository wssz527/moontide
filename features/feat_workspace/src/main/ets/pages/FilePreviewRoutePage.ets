import { HdsNavDestination } from '@kit.UIDesignKit';
import {
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  DataSourceProvider,
  FsListResponse,
  GitFileStatus,
  RemoteSourceSnapshot,
  getWorkspaceFocusStore,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { FilePreviewRenderer } from '../components/FilePreviewRenderer';
import {
  describeWorkspaceError,
  FS_ROOT_PATH,
  nameOfPath,
  PreviewDocument,
  resolveGitBadge,
  resolveWorkspaceBlockReason,
  WorkspaceErrorInfo,
  WorkspaceErrorKind
} from '../components/WorkspaceModels';
import { WsNoticeCard } from '../components/WorkspaceUiKit';
import { readWorkspacePreview, WorkspaceDownload } from '../components/WorkspaceFileActions';

@Builder
export function filePreviewRouteBuilder(): void {
  FilePreviewRoutePage();
}

@ComponentV2
export struct FilePreviewRoutePage {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private doc: PreviewDocument = new PreviewDocument();
  @Local private loading: boolean = false;
  @Local private sleeping: boolean = false;
  @Local private errorKind: WorkspaceErrorKind = 'none';
  @Local private errorTitle: string = '';
  @Local private errorText: string = '';
  @Local private errorDiag: string = '';
  @Local private errorRetryable: boolean = true;
  @Local private accessNotice: string = '';
  @Local private download: WorkspaceDownload = new WorkspaceDownload();
  @Local private previewSource: RemoteSourceSnapshot | undefined = undefined;
  @Local private gitStatus: GitFileStatus = 'clean';

  private readonly useHdsNavDestination: boolean = MaterialGate.isHdsNavigationSupported();
  private pathStack: NavPathStack | undefined = undefined;
  private loadSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.onFileSourceChanged();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadSeq += 1;
    this.download.reset();
    this.previewSource = undefined;
  }

  @Monitor('focus.openedFilePath', 'focus.activeSessionId', 'focus.activeDeviceId', 'focus.activeHostId',
    'focus.activeDataSourceMode', 'focus.remoteFocusRevision')
  onFileSourceChanged(): void {
    this.loadSeq += 1;
    this.download.reset();
    this.previewSource = undefined;
    this.doc = new PreviewDocument();
    this.gitStatus = 'clean';
    this.loading = false;
    this.sleeping = false;
    this.errorKind = 'none';
    this.errorText = '';
    this.errorTitle = '';
    this.errorDiag = '';
    this.errorRetryable = true;
    this.accessNotice = this.accessBlockReason();
    if (!this.disposed && this.accessNotice.length === 0) {
      void this.loadFile(this.focus.openedFilePath);
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private selectedFilePath(): string {
    return this.doc.path.length > 0 ? this.doc.path : this.focus.openedFilePath;
  }

  private accessBlockReason(): string {
    return resolveWorkspaceBlockReason(
      DataSourceProvider.getRemoteAccessState(),
      this.focus.remoteAccessState,
      this.focus.activeSessionId
    );
  }

  private async loadFile(path: string): Promise<void> {
    if (path.length === 0) {
      return;
    }
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      this.doc = new PreviewDocument();
      this.loading = false;
      return;
    }
    const seq: number = this.loadSeq + 1;
    this.loadSeq = seq;
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    this.loading = true;
    this.errorKind = 'none';
    this.errorText = '';
    this.errorTitle = '';
    this.errorDiag = '';
    this.errorRetryable = true;
    try {
      const gitStatusRequest: Promise<GitFileStatus> = this.resolveGitStatus(path, snapshot);
      const built: PreviewDocument = await readWorkspacePreview(snapshot, path);
      if (!this.isLatestLoad(seq, snapshot, path)) {
        return;
      }
      const resolvedStatus: GitFileStatus = await gitStatusRequest;
      if (!this.isLatestLoad(seq, snapshot, path)) {
        return;
      }
      this.previewSource = snapshot;
      this.gitStatus = resolvedStatus;
      built.gitStatus = resolvedStatus;
      this.doc = built;
      this.sleeping = false;
    } catch (err) {
      if (!this.isLatestLoad(seq, snapshot, path)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(
        err,
        '文件读取失败',
        '该文件可能已在电脑上被移动或删除，请从文件页签重新选择。'
      );
      if (info.kind === 'sleeping') {
        this.sleeping = true;
        this.errorKind = 'none';
        this.errorText = '';
      } else {
        this.sleeping = false;
        this.errorKind = info.kind;
        this.errorTitle = info.title;
        this.errorText = info.description;
        this.errorDiag = info.diagnosticCode;
        this.errorRetryable = info.retryable;
      }
    } finally {
      if (this.isLatestLoad(seq, snapshot, path)) {
        this.loading = false;
      }
    }
  }

  private isLatestLoad(seq: number, snapshot: RemoteSourceSnapshot, path: string): boolean {
    return !this.disposed && seq === this.loadSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot) &&
      path === this.focus.openedFilePath;
  }

  private async resolveGitStatus(path: string, snapshot: RemoteSourceSnapshot): Promise<GitFileStatus> {
    try {
      const listResp: FsListResponse = await snapshot.source.listSessionFiles(snapshot.sessionId, {
        path: FS_ROOT_PATH,
        depth: 1,
        includeGitStatus: true,
        followGitignore: true
      }, snapshot.hostId);
      if (!DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
        return 'clean';
      }
      for (let i = 0; i < listResp.items.length; i++) {
        const candidate = listResp.items[i];
        if (candidate.path !== path) {
          continue;
        }
        const candidateStatus: GitFileStatus | undefined = candidate.gitStatus;
        if (candidateStatus !== undefined) {
          return candidateStatus;
        }
      }
    } catch (_err) {
      return 'clean';
    }
    return 'clean';
  }

  private quoteToChat(): void {
    const target: string = this.selectedFilePath();
    if (target.length === 0) {
      return;
    }
    this.focus.quoteFileToChat(target);
    // 引用后立即返回聊天页，输入框直接带上已选文件芯片。
    this.pathStack?.pop();
  }

  private viewDiff(): void {
    const target: string = this.selectedFilePath();
    if (target.length === 0) {
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.focus.openWorkspaceDiff(target, true, `kimi_diff_${target}`);
    });
    this.pathStack?.pop();
  }

  private async downloadFile(): Promise<void> {
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const path: string = this.selectedFilePath();
    await this.download.save(this.getUIContext().getHostContext(), snapshot, path,
      (): boolean => !this.disposed && this.selectedFilePath() === path);
  }

  @Builder
  private renderActionBar(): void {
    // 390vp 直板机上 4 个按钮会超宽：改为横向滚动，按钮保持原尺寸不被裁切。
    Scroll() {
      Row({ space: KimiSpacing.XS }) {
        Text('引用到对话')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentOnPrimary)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().accentPrimary)
          .flexShrink(0)
          .enabled(this.selectedFilePath().length > 0)
          .opacity(this.selectedFilePath().length > 0 ? 1 : 0.4)
          .onClick(() => {
            this.quoteToChat();
          })

        Text(this.download.busy ? '下载中' : '下载')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .flexShrink(0)
          .enabled(!this.download.busy && this.selectedFilePath().length > 0)
          .opacity(!this.download.busy && this.selectedFilePath().length > 0 ? 1 : 0.4)
          .onClick(() => {
            void this.downloadFile();
          })

        Text('查看 Diff')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .flexShrink(0)
          .enabled(this.selectedFilePath().length > 0)
          .opacity(this.selectedFilePath().length > 0 ? 1 : 0.4)
          .onClick(() => {
            this.viewDiff();
          })

        Text(this.loading ? '读取中' : '刷新')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .flexShrink(0)
          .enabled(!this.loading && this.selectedFilePath().length > 0)
          .opacity(!this.loading && this.selectedFilePath().length > 0 ? 1 : 0.4)
          .onClick(() => {
            void this.loadFile(this.selectedFilePath());
          })
      }
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  @Builder
  private renderHeader(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.resolvedTitle())
            .fontSize(scaleFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
            .fontWeight(600)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.selectedFilePath())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.doc.formatLabel.length > 0) {
          Row({ space: 4 }) {
            Text(this.doc.formatLabel)
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
            if (resolveGitBadge(this.gitStatus).letter.length > 0) {
              Text(resolveGitBadge(this.gitStatus).letter)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(resolveGitBadge(this.gitStatus).letter === 'A'
                  ? this.palette().diffAddGreen
                  : (resolveGitBadge(this.gitStatus).letter === 'D'
                    ? this.palette().diffDelRed
                    : this.palette().statusNeutral))
            }
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
        }
      }
      .width('100%')

      this.renderActionBar()

      if (this.download.message.length > 0) {
        Text(this.download.message)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.download.tone === 'error' ? this.palette().diffDelRed :
            (this.download.tone === 'success' ? this.palette().successGreen : this.palette().textSecondary))
          .constraintSize({ minHeight: 22 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private resolvedTitle(): string {
    if (this.doc.name.length > 0) {
      return this.doc.name;
    }
    const selected: string = this.selectedFilePath();
    return selected.length > 0 ? nameOfPath(selected) : '电脑文件预览';
  }

  @Builder
  private renderBody(): void {
    Column({ space: KimiSpacing.MD }) {
      if (this.accessNotice.length > 0) {
        WsNoticeCard({
          badgeLabel: this.accessNotice.indexOf('未登录') >= 0 ? '未登录' : '等待选择',
          badgeTone: 'neutral',
          title: '当前没有可预览的文件',
          description: this.accessNotice,
          isDark: this.focus.isDarkTheme()
        })
      } else if (this.sleeping) {
        StatusPlaceholderCard({
          tone: 'sleeping_504',
          title: '电脑休眠，无法读取文件',
          description: '远端宿主返回 HTTP 504。唤醒电脑后可重新打开该文件继续预览。',
          diagnosticCode: 'HTTP_504 / FILE_PREVIEW_PAUSED',
          actionLabel: '重新读取',
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale,
          onAction: () => {
            void this.loadFile(this.selectedFilePath());
          }
        })
      } else if (this.errorText.length > 0) {
        if (this.selectedFilePath().length > 0) {
          this.renderHeader()
        }
        Scroll() {
          Column() {
            StatusPlaceholderCard({
              tone: this.errorKind === 'too_large' ? 'unsupported' : 'error',
              title: this.errorTitle.length > 0 ? this.errorTitle : '文件读取失败',
              description: this.errorText,
              diagnosticCode: this.errorDiag,
              actionLabel: this.errorRetryable ? '重试' : '',
              isDark: this.focus.isDarkTheme(),
              fontScale: this.prefs.appFontScale,
              onAction: () => {
                if (this.errorRetryable) {
                  void this.loadFile(this.selectedFilePath());
                }
              }
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .width('100%')
        .layoutWeight(1)
      } else if (this.focus.openedFilePath.length === 0 && this.doc.path.length === 0 && !this.loading) {
        WsNoticeCard({
          badgeLabel: '未选择文件',
          badgeTone: 'neutral',
          title: '没有正在预览的文件',
          description: '在「文件」页签点选一个电脑文件，即可在这里全屏查看、引用到对话或下载保存。',
          isDark: this.focus.isDarkTheme()
        })
      } else if (this.loading && this.doc.path.length === 0) {
        StatusPlaceholderCard({
          tone: 'empty',
          title: '正在读取电脑文件…',
          isDark: this.focus.isDarkTheme(),
          fontScale: this.prefs.appFontScale
        })
      } else {
        this.renderHeader()

        Scroll() {
          Column() {
            FilePreviewRenderer({
              doc: this.doc,
              isDark: this.focus.isDarkTheme(),
              compact: false,
              fullScreen: true,
              snapshot: this.previewSource
            })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .geometryTransition(this.focus.geometryTransitionId)
        }
        .scrollBar(BarState.Off)
        .align(Alignment.Top)
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: KimiSpacing.LG,
      right: KimiSpacing.LG,
      top: KimiSpacing.MD,
      bottom: this.bp.bottomSafeAreaVp + KimiSpacing.MD
    })
  }

  build() {
    if (this.useHdsNavDestination) {
      HdsNavDestination() {
        this.renderBody()
      }
      .titleBar(MaterialGate.buildHdsSubpageTitleBarOptions(this.resolvedTitle(), this.palette(), this.focus.materialTier))
      .backgroundColor(this.palette().canvasBg)
      .width('100%')
      .height('100%')
      .onReady((context: NavDestinationContext) => {
        this.pathStack = context.pathStack;
      })
    } else {
      NavDestination() {
        this.renderBody()
      }
      .title(this.resolvedTitle())
      .backgroundColor(this.palette().canvasBg)
      .padding({ top: this.bp.topSafeAreaVp })
      .width('100%')
      .height('100%')
      .onReady((context: NavDestinationContext) => {
        this.pathStack = context.pathStack;
      })
    }
  }
}

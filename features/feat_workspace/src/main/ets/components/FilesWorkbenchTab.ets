import {
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  PressableRow,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight,
  StatusPlaceholderCard
} from '@kimi/core_design';
import {
  DataSourceProvider,
  FsEntry,
  FsGrepFileResult,
  FsGrepLineMatch,
  FsGrepResponse,
  FsListRequest,
  FsListResponse,
  FsSearchHit,
  FsSearchResponse,
  GitFileStatus,
  GitStatusResponse,
  RemoteApiError,
  RemoteSourceSnapshot,
  getWorkspaceFocusStore,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  buildFileTreeRows,
  countGitChangedFiles,
  describeWorkspaceError,
  extensionOf,
  FileTreeLoadState,
  FileTreeRow,
  flattenFsListEntries,
  FS_ROOT_PATH,
  nameOfPath,
  PreviewDocument,
  resolveGitBadge,
  resolveWorkspaceBlockReason,
  truncateMiddle,
  WorkspaceErrorInfo,
  WorkspaceSearchMode
} from './WorkspaceModels';
import { FilePreviewRenderer } from './FilePreviewRenderer';
import { readWorkspacePreview, WorkspaceDownload } from './WorkspaceFileActions';
import { WsActionButton, WsNoticeCard, WsSegmentedSwitch, WsSkeleton } from './WorkspaceUiKit';

const SEARCH_SCOPE_LABELS: string[] = ['文件名', '代码内容'];
const TREE_COLLAPSED_HEIGHT: number = 56;
const TREE_COMPACT_HEIGHT: number = 190;
const GREP_COMPACT_HEIGHT: number = 232;
const TREE_SPLIT_WIDTH: number = 220;
const DIR_LIST_DEPTH: number = 1;
const DIR_ENTRY_LIMIT: number = 400;

type FileSearchScope = 'filename' | 'content';

function parentOfPath(path: string): string {
  const slash: number = path.lastIndexOf('/');
  return slash < 0 ? '' : path.substring(0, slash);
}

function countDirectChildren(entries: FsEntry[], dirPath: string): number {
  let count: number = 0;
  for (let i = 0; i < entries.length; i++) {
    if (parentOfPath(entries[i].path) === dirPath) {
      count += 1;
    }
  }
  return count;
}

function hasDirectChildren(entries: FsEntry[], dirPath: string): boolean {
  return countDirectChildren(entries, dirPath) > 0;
}

@ComponentV2
struct FileTreeRowItem {
  @Require @Param row: FileTreeRow;
  @Param focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Param onToggle: (row: FileTreeRow) => void = (_row: FileTreeRow): void => {};
  @Param onOpen: (path: string) => void = (_path: string): void => {};
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isActive(): boolean {
    return !this.row.isDirectory && this.focus.openedFilePath === this.row.path;
  }

  private kindLabel(): string {
    if (this.row.isDirectory) {
      return '目录';
    }
    const ext: string = extensionOf(this.row.path);
    return ext.length > 0 ? ext : 'file';
  }

  private hasGitBadge(): boolean {
    return !this.row.isDirectory && this.row.gitStatus !== 'clean' && this.row.gitStatus !== 'ignored';
  }

  private badgeColor(): string {
    const letter: string = resolveGitBadge(this.row.gitStatus).letter;
    if (letter === 'A') {
      return this.palette().diffAddGreen;
    }
    if (letter === 'D') {
      return this.palette().diffDelRed;
    }
    return this.palette().statusNeutral;
  }

  private hint(): string {
    if (!this.row.isDirectory || !this.row.isExpanded) {
      return '';
    }
    if (this.row.childrenLoading) {
      return '加载中…';
    }
    if (this.row.childrenFailed) {
      return '加载失败 · 点按重试';
    }
    if (this.row.childrenEmpty) {
      return '空目录';
    }
    return '';
  }

  private hintColor(): string {
    return this.row.childrenFailed ? this.palette().dangerRed : this.palette().textTertiary;
  }

  build() {
    PressableRow({
      isDark: this.focus.isDarkTheme(),
      selected: this.isActive(),
      minHeight: KimiRowHeight.COMPACT,
      horizontalPadding: 4,
      radius: KimiRadiusScale.SMALL,
      accessibilityLabel: `${this.row.name}，${this.kindLabel()}`,
      accessibilityHint: this.row.isDirectory ? '展开或收起目录' : '预览该文件',
      onTap: () => {
        if (this.row.isDirectory) {
          this.onToggle(this.row);
        } else {
          this.onOpen(this.row.path);
        }
      }
    }) {
      Row({ space: KimiSpacing.XS }) {
        if (this.row.isDirectory) {
          SymbolGlyph(this.row.isExpanded ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
            .fontSize(10)
            .fontColor([this.palette().textTertiary])
            .width(10)
            .flexShrink(0)
        } else {
          Row()
            .width(10)
            .flexShrink(0)
        }

        if (this.row.isDirectory) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(14)
            .fontColor([this.palette().accentBlue])
            .flexShrink(0)
        } else {
          Text(this.kindLabel())
            .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .textAlign(TextAlign.Center)
            .constraintSize({ minWidth: 28, maxWidth: 48 })
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor(this.palette().canvasBg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(0)
        }

        Text(this.row.name)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(this.isActive() ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.isActive() ? this.palette().textStrong : this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.hint().length > 0) {
          Text(this.hint())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.hintColor())
            .maxLines(1)
            .flexShrink(0)
        }

        if (this.hasGitBadge()) {
          Text(resolveGitBadge(this.row.gitStatus).letter)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.badgeColor())
            .flexShrink(0)
        }
      }
      .width('100%')
      .padding({ left: this.row.depth * 10 })
      .alignItems(VerticalAlign.Center)
    }
  }
}

@ComponentV2
struct SearchHitRowItem {
  @Require @Param hit: FsSearchHit;
  @Param focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Param onOpen: (path: string) => void = (_path: string): void => {};
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private isActive(): boolean {
    return this.focus.openedFilePath === this.hit.path;
  }

  build() {
    PressableRow({
      isDark: this.focus.isDarkTheme(),
      selected: this.isActive(),
      minHeight: KimiRowHeight.COMPACT,
      horizontalPadding: 4,
      radius: KimiRadiusScale.SMALL,
      accessibilityLabel: `${this.hit.name}，${this.hit.path}`,
      accessibilityHint: this.hit.kind === 'directory' ? '目录不可直接预览' : '预览该文件',
      onTap: () => {
        if (this.hit.kind !== 'directory') {
          this.onOpen(this.hit.path);
        }
      }
    }) {
      Row({ space: KimiSpacing.XS }) {
        SymbolGlyph($r(this.hit.kind === 'directory' ? 'sys.symbol.folder_fill' : 'sys.symbol.doc_text'))
          .fontSize(14)
          .fontColor([this.hit.kind === 'directory' ? this.palette().accentBlue : this.palette().textTertiary])
          .flexShrink(0)
        Text(this.hit.name)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(this.isActive() ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.isActive() ? this.palette().textStrong : this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(truncateMiddle(this.hit.path, 26))
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }
}

@ComponentV2
struct GrepFileGroupItem {
  @Require @Param fileResult: FsGrepFileResult;
  @Param focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Param isDark: boolean = false;
  @Param onOpenMatch: (path: string, line: number) => void = (_path: string, _line: number): void => {};
  @Param onQuoteFile: (path: string) => void = (_path: string): void => {};
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private isActiveFile(): boolean {
    return this.focus.openedFilePath === this.fileResult.path;
  }

  build() {
    Column({ space: 2 }) {
      Row({ space: KimiSpacing.XS }) {
        Text(truncateMiddle(this.fileResult.path, 36))
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.isActiveFile() ? this.palette().accentBlue : this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => {
            const firstLine: number = this.fileResult.matches.length > 0 ? this.fileResult.matches[0].line : 0;
            this.onOpenMatch(this.fileResult.path, firstLine);
          })

        Text(`${this.fileResult.matches.length} 处`)
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .flexShrink(0)

        Text('引用')
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().accentBlueSoft)
          .flexShrink(0)
          .onClick(() => {
            this.onQuoteFile(this.fileResult.path);
          })
      }
      .width('100%')
      .padding({ left: 6, right: 6, top: 5, bottom: 3 })
      .alignItems(VerticalAlign.Center)

      ForEach(this.fileResult.matches, (match: FsGrepLineMatch) => {
        PressableRow({
          isDark: this.isDark,
          selected: false,
          minHeight: 28,
          horizontalPadding: 6,
          radius: KimiRadiusScale.SMALL,
          accessibilityLabel: `第 ${match.line} 行：${match.text.trim()}`,
          accessibilityHint: '打开文件并定位到该行',
          onTap: () => {
            this.onOpenMatch(this.fileResult.path, match.line);
          }
        }) {
          Row({ space: KimiSpacing.XS }) {
            Text(`L${match.line}`)
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentBlue)
              .constraintSize({ minWidth: 32 })
            Text(match.text.trim().length > 0 ? match.text.trim() : '（空行）')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontColor(this.palette().textSecondary)
              .layoutWeight(1)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }, (match: FsGrepLineMatch, index: number) => `${match.line}-${match.col}-${index}`)
    }
    .width('100%')
    .padding({ bottom: 4 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
  }
}

@ComponentV2
export struct FilesWorkbenchTab {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Param isDark: boolean = false;
  @Param splitMode: boolean = false;
  @Param compactMode: boolean = false;
  @Param isSheetMode: boolean = false;
  @Param bottomReserveVp: number = 16;
  @Param onOpenRoute?: (routeName: string) => void = undefined;
  @Param onQuoteDone?: () => void = undefined;
  @Param refreshSeq: number = 0;

  @Local private mode: WorkspaceSearchMode = 'tree';
  @Local private searchScope: FileSearchScope = 'filename';
  @Local private grepCaseSensitive: boolean = false;
  @Local private grepUseRegex: boolean = false;
  @Local private grepFiles: FsGrepFileResult[] = [];
  @Local private grepFilesScanned: number = 0;
  @Local private grepElapsedMs: number = 0;
  @Local private grepTruncated: boolean = false;
  @Local private grepUnsupported: boolean = false;
  @Local private previewHighlightLine: number = 0;
  @Local private previewHighlightPath: string = '';
  @Local private rows: FileTreeRow[] = [];
  @Local private expandedPaths: string[] = [];
  @Local private scopePath: string = '';
  @Local private gitOverrides: Map<string, GitFileStatus> = new Map<string, GitFileStatus>();
  @Local private searchHits: FsSearchHit[] = [];
  @Local private searchLoading: boolean = false;
  @Local private searchFailed: boolean = false;
  @Local private searchError: string = '';
  @Local private searchErrorTitle: string = '';
  @Local private searchErrorDiag: string = '';
  @Local private submittedQuery: string = '';
  @Local private query: string = '';
  @Local private preview: PreviewDocument = new PreviewDocument();
  @Local private previewLoading: boolean = false;
  @Local private sleeping: boolean = false;
  @Local private treeErrorTitle: string = '';
  @Local private treeError: string = '';
  @Local private treeErrorDiag: string = '';
  @Local private previewErrorTitle: string = '';
  @Local private previewError: string = '';
  @Local private previewErrorRetryable: boolean = true;
  @Local private treeLoading: boolean = false;
  @Local private entries: FsEntry[] = [];
  @Local private loadState: FileTreeLoadState = new FileTreeLoadState();
  @Local private rootLoaded: boolean = false;
  @Local private rootCount: number = 0;
  @Local private truncated: boolean = false;
  @Local private accessNotice: string = '';
  @Local private treeCollapsed: boolean = false;
  @Local private download: WorkspaceDownload = new WorkspaceDownload();
  @Local private previewSource: RemoteSourceSnapshot | undefined = undefined;
  @Local private breadcrumbParts: string[] = [];

  private treeSeq: number = 0;
  private treeRefreshPending: boolean = false;
  private branchStatus?: GitStatusResponse;
  private dirSeq: number = 0;
  private previewSeq: number = 0;
  private searchSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.treeCollapsed = !this.splitMode && this.hasActiveFilePreview();
    if (this.focus.activeWorkspaceTab !== 'files') {
      return;
    }
    void this.reloadAll();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.treeSeq += 1;
    this.dirSeq += 1;
    this.previewSeq += 1;
    this.searchSeq += 1;
    this.download.reset();
    this.preview = new PreviewDocument();
    this.previewSource = undefined;
  }

  // 会话、受控电脑或数据源（Demo ↔ Live / 换账号 / 退出登录）变化时，
  // 旧会话的目录、预览、选中路径与残留 openedFilePath 必须一并清空。
  @Monitor(
    'focus.activeSessionId',
    'focus.activeDeviceId',
    'focus.activeHostId',
    'focus.activeDataSourceMode',
    'focus.remoteFocusRevision'
  )
  onTargetChanged(): void {
    this.treeSeq += 1;
    this.dirSeq += 1;
    this.previewSeq += 1;
    this.searchSeq += 1;
    this.resetWorkspaceState(true);
    if (this.focus.activeWorkspaceTab === 'files') {
      void this.reloadAll();
    }
  }

  @Monitor('focus.activeWorkspaceTab', 'refreshSeq')
  onTabOrRefreshChanged(monitor: IMonitor): void {
    if (monitor.dirty.includes('refreshSeq')) {
      this.onRefreshRequested();
      return;
    }
    this.onTabChanged();
  }

  onTabChanged(): void {
    if (this.focus.activeWorkspaceTab !== 'files') {
      return;
    }
    if (this.treeRefreshPending || (!this.rootLoaded && !this.treeLoading)) {
      void this.reloadAll();
      return;
    }
    if (this.rootLoaded && this.preview.path.length === 0 && !this.previewLoading && this.previewError.length === 0) {
      void this.loadPreview(this.focus.openedFilePath);
    }
  }

  onRefreshRequested(): void {
    if (this.focus.activeWorkspaceTab === 'files') {
      this.reloadAll();
    } else {
      this.treeRefreshPending = true;
    }
  }

  @Monitor('focus.openedFilePath')
  onOpenedFileChanged(): void {
    const target: string = this.focus.openedFilePath;
    if (target !== this.previewHighlightPath) {
      this.previewHighlightLine = 0;
      this.previewHighlightPath = '';
    }
    this.download.reset();
    this.preview = new PreviewDocument();
    this.previewSource = undefined;
    this.previewSeq += 1;
    this.previewLoading = false;
    this.previewErrorTitle = '';
    this.previewError = '';
    this.previewErrorRetryable = true;
    this.rebuildBreadcrumb();
    if (!this.splitMode) {
      this.treeCollapsed = target.length > 0;
    }
    if (this.focus.activeWorkspaceTab === 'files' && target.length > 0) {
      void this.loadPreview(target);
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private selectedFilePath(): string {
    return this.preview.path.length > 0 ? this.preview.path : this.focus.openedFilePath;
  }

  private hasActiveFilePreview(): boolean {
    return this.selectedFilePath().length > 0 || this.previewLoading;
  }

  private accessBlockReason(): string {
    return resolveWorkspaceBlockReason(
      DataSourceProvider.getRemoteAccessState(),
      this.focus.remoteAccessState,
      this.focus.activeSessionId
    );
  }

  private resetWorkspaceState(clearOpenedFile: boolean): void {
    this.loadState.reset();
    this.entries = [];
    this.rows = [];
    this.expandedPaths = [];
    this.scopePath = '';
    this.breadcrumbParts = [];
    this.searchHits = [];
    this.grepFiles = [];
    this.grepFilesScanned = 0;
    this.grepElapsedMs = 0;
    this.grepTruncated = false;
    this.grepUnsupported = false;
    this.previewHighlightLine = 0;
    this.previewHighlightPath = '';
    this.searchLoading = false;
    this.searchFailed = false;
    this.searchError = '';
    this.searchErrorTitle = '';
    this.searchErrorDiag = '';
    this.submittedQuery = '';
    this.query = '';
    this.gitOverrides = new Map<string, GitFileStatus>();
    this.preview = new PreviewDocument();
    this.previewErrorTitle = '';
    this.previewError = '';
    this.previewErrorRetryable = true;
    this.previewSource = undefined;
    this.download.reset();
    this.treeError = '';
    this.treeErrorTitle = '';
    this.treeErrorDiag = '';
    this.treeLoading = false;
    this.previewLoading = false;
    this.rootLoaded = false;
    this.treeRefreshPending = false;
    this.branchStatus = undefined;
    this.rootCount = 0;
    this.truncated = false;
    this.sleeping = false;
    if (clearOpenedFile && (this.focus.openedFilePath.length > 0 || this.focus.geometryTransitionId.length > 0)) {
      this.focus.openedFilePath = '';
      this.focus.geometryTransitionId = '';
    }
  }

  private reloadAll(): void {
    this.treeRefreshPending = false;
    this.branchStatus = undefined;
    this.sleeping = false;
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      this.treeSeq += 1;
      this.dirSeq += 1;
      this.previewSeq += 1;
      this.searchSeq += 1;
      this.resetWorkspaceState(false);
      this.focus.activeGitBranch = '—';
      this.focus.activeGitChangedCount = 0;
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const seq: number = ++this.treeSeq;
    void this.loadRoot(seq, snapshot);
    void this.refreshGitBranch(seq, snapshot);
    const target: string = this.focus.openedFilePath;
    if (target.length > 0 && !this.previewLoading) {
      void this.loadPreview(target, snapshot);
    }
    if (this.mode === 'search' && this.submittedQuery.length > 0) {
      void this.runSearch(snapshot);
    }
  }

  private isLatestTree(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.treeSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private isLatestDir(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.dirSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private isLatestPreview(seq: number, snapshot: RemoteSourceSnapshot, path: string): boolean {
    return !this.disposed && seq === this.previewSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot) &&
      path === this.focus.openedFilePath;
  }

  private listRequest(path: string): FsListRequest {
    return {
      path: path,
      depth: DIR_LIST_DEPTH,
      limit: DIR_ENTRY_LIMIT,
      includeGitStatus: true,
      showHidden: false,
      followGitignore: true
    };
  }

  private async loadRoot(seq: number, snapshot: RemoteSourceSnapshot): Promise<void> {
    this.treeLoading = true;
    this.treeError = '';
    try {
      const listResp: FsListResponse = await snapshot.source.listSessionFiles(snapshot.sessionId,
        this.listRequest(FS_ROOT_PATH), snapshot.hostId);
      if (!this.isLatestTree(seq, snapshot)) {
        return;
      }
      this.dirSeq += 1;
      this.loadState.loadingDirs = [];
      const rootEntries: FsEntry[] = flattenFsListEntries(listResp, '');
      this.rootCount = rootEntries.length;
      this.truncated = listResp.truncated;
      this.applyDirectoryListing('', rootEntries, listResp.truncated);
      this.rootLoaded = true;
      const paths: string[] = this.directoryRefreshPaths();
      const dirSeq: number = this.dirSeq;
      await this.refreshDescendants('', paths, dirSeq, snapshot);
    } catch (err) {
      if (!this.isLatestTree(seq, snapshot)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(
        err,
        '文件目录加载失败',
        '请确认电脑在线后重新刷新；示例演示电脑不受影响。'
      );
      this.treeErrorTitle = info.title;
      this.treeError = info.description;
      this.treeErrorDiag = info.diagnosticCode;
    } finally {
      if (this.isLatestTree(seq, snapshot)) {
        this.treeLoading = false;
      }
    }
  }

  private directoryRefreshPaths(): string[] {
    const paths: Set<string> = new Set<string>();
    const targets: string[] = this.expandedPaths.concat([this.scopePath]);
    for (let i: number = 0; i < targets.length; i++) {
      let path: string = targets[i];
      while (path.length > 0 && !paths.has(path)) {
        paths.add(path);
        path = parentOfPath(path);
      }
    }
    return Array.from(paths);
  }

  private async refreshDescendants(parent: string, paths: string[], seq: number,
    snapshot: RemoteSourceSnapshot): Promise<void> {
    const children: string[] = paths.filter((path: string): boolean => parentOfPath(path) === parent);
    await Promise.all(children.map(async (path: string): Promise<void> => {
      if (!this.isLatestDir(seq, snapshot) || !this.entries.some((entry: FsEntry): boolean =>
        (entry.path === path && (entry.kind === 'directory' || entry.isDirectory === true)) ||
        entry.path.startsWith(`${path}/`))) {
        return;
      }
      await this.refreshDirectory(path, seq, snapshot);
      await this.refreshDescendants(path, paths, seq, snapshot);
    }));
  }

  private async refreshDirectory(path: string, seq: number, snapshot: RemoteSourceSnapshot): Promise<void> {
    if (!this.isLatestDir(seq, snapshot) || this.loadState.isLoading(path)) {
      return;
    }
    this.loadState.markLoading(path, true);
    this.rebuildRows();
    try {
      const resp: FsListResponse = await snapshot.source.listSessionFiles(snapshot.sessionId,
        this.listRequest(path), snapshot.hostId);
      if (!this.isLatestDir(seq, snapshot) || !this.loadState.isLoading(path)) {
        return;
      }
      // 祖先的列表可能随后返回。若它确认删除此目录，会一并清理已应用的子树。
      this.applyDirectoryListing(path, flattenFsListEntries(resp, path), resp.truncated);
      this.truncated = this.truncated || resp.truncated;
    } catch (_err) {
      if (this.isLatestDir(seq, snapshot) && this.loadState.isLoading(path)) {
        this.loadState.markFailed(path);
        this.rebuildRows();
      }
    }
  }

  private applyDirectoryListing(dir: string, incoming: FsEntry[], truncated: boolean): void {
    const removed: Set<string> = new Set<string>();
    const byPath: Map<string, FsEntry> = new Map<string, FsEntry>();
    for (let i: number = 0; i < incoming.length; i++) {
      byPath.set(incoming[i].path, incoming[i]);
    }
    const oldBranches: Map<string, boolean> = this.directoryBranches(dir, this.entries);
    const newBranches: Map<string, boolean> = this.directoryBranches(dir, incoming);
    oldBranches.forEach((isDirectory: boolean, path: string): void => {
      const fresh: FsEntry | undefined = byPath.get(path);
      if ((!truncated && !newBranches.has(path)) || (isDirectory && fresh !== undefined &&
        fresh.kind !== 'directory' && fresh.isDirectory !== true)) {
        removed.add(path);
      }
    });
    const survives = (path: string): boolean => {
      let candidate: string = path;
      while (candidate.length > 0) {
        if (removed.has(candidate)) {
          return false;
        }
        candidate = parentOfPath(candidate);
      }
      return true;
    };
    this.entries = this.entries.filter((entry: FsEntry): boolean => survives(entry.path) && !byPath.has(entry.path))
      .concat(Array.from(byPath.values()));
    this.expandedPaths = this.expandedPaths.filter(survives);
    while (!survives(this.scopePath)) {
      this.scopePath = parentOfPath(this.scopePath);
    }
    this.loadState.loadedDirs = this.loadState.loadedDirs.filter(survives);
    this.loadState.loadingDirs = this.loadState.loadingDirs.filter(survives);
    this.loadState.failedDirs = this.loadState.failedDirs.filter(survives);
    this.loadState.emptyDirs = this.loadState.emptyDirs.filter(survives);
    this.loadState.markLoaded(dir, countDirectChildren(this.entries, dir));
    const selected: FsEntry | undefined = byPath.get(this.focus.openedFilePath);
    if ((!survives(this.focus.openedFilePath) && selected === undefined) ||
      selected?.kind === 'directory' || selected?.isDirectory === true) {
      this.focus.openedFilePath = '';
      this.focus.geometryTransitionId = '';
      this.onOpenedFileChanged();
    }
    this.gitOverrides = this.buildGitOverrides(this.entries);
    const selectedStatus: GitFileStatus | undefined = byPath.get(this.preview.path)?.gitStatus;
    if (selectedStatus !== undefined) {
      this.preview.gitStatus = selectedStatus;
    }
    this.syncGitChangedCount();
    this.rebuildRows();
    this.rebuildBreadcrumb();
  }

  private directoryBranches(dir: string, entries: FsEntry[]): Map<string, boolean> {
    const branches: Map<string, boolean> = new Map<string, boolean>();
    const prefix: string = dir.length > 0 ? `${dir}/` : '';
    for (let i: number = 0; i < entries.length; i++) {
      const entry: FsEntry = entries[i];
      if (entry.path.startsWith(prefix) && entry.path.length > prefix.length) {
        const slash: number = entry.path.indexOf('/', prefix.length);
        const path: string = slash < 0 ? entry.path : entry.path.substring(0, slash);
        branches.set(path, slash >= 0 || entry.kind === 'directory' || entry.isDirectory === true ||
          branches.get(path) === true);
      }
    }
    return branches;
  }

  // Git 状态只影响改动徽标；非 Git 仓库或 Git 不可用不应阻断目录浏览。
  private async refreshGitBranch(
    seq: number,
    snapshot: RemoteSourceSnapshot
  ): Promise<void> {
    try {
      const gitResp: GitStatusResponse = await snapshot.source.getGitStatus(snapshot.sessionId,
        { includePullRequest: false }, snapshot.hostId);
      if (!this.isLatestTree(seq, snapshot)) {
        return;
      }
      this.branchStatus = gitResp;
      if (this.focus.activeWorkspaceTab === 'files') {
        this.focus.activeGitBranch = gitResp.branch.length > 0 ? gitResp.branch : '—';
        this.syncGitChangedCount();
      }
    } catch (_err) {
      if (!this.isLatestTree(seq, snapshot)) {
        return;
      }
      if (this.focus.activeWorkspaceTab === 'files') {
        this.focus.activeGitBranch = '—';
        this.focus.activeGitChangedCount = 0;
      }
    }
  }

  private syncGitChangedCount(): void {
    const status: GitStatusResponse | undefined = this.branchStatus;
    if (status !== undefined && this.focus.activeWorkspaceTab === 'files') {
      this.focus.activeGitChangedCount = countGitChangedFiles(status, this.entries);
    }
  }

  private buildGitOverrides(entries: FsEntry[]): Map<string, GitFileStatus> {
    const overrides: Map<string, GitFileStatus> = new Map<string, GitFileStatus>();
    for (let i = 0; i < entries.length; i++) {
      const entry: FsEntry = entries[i];
      const status: GitFileStatus | undefined = entry.gitStatus;
      if (status !== undefined && status !== 'clean' && status !== 'ignored') {
        overrides.set(entry.path, status);
      }
    }
    return overrides;
  }

  private async ensureDirLoaded(dirPath: string): Promise<void> {
    if (this.loadState.isLoading(dirPath) || (this.loadState.isLoaded(dirPath) && !this.loadState.isFailed(dirPath))) {
      return;
    }
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    await this.refreshDirectory(dirPath, this.dirSeq, snapshot);
  }

  private rebuildRows(): void {
    this.rows = buildFileTreeRows(
      this.entries,
      this.expandedPaths,
      this.scopePath,
      this.gitOverrides,
      this.loadState
    );
  }

  private async loadPreview(path: string, snapshot: RemoteSourceSnapshot =
    DataSourceProvider.captureRemoteSource(this.focus.activeSessionId, this.focus.activeHostId)): Promise<void> {
    if (path.length === 0 || !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    const block: string = this.accessBlockReason();
    if (block.length > 0) {
      this.accessNotice = block;
      this.preview = new PreviewDocument();
      return;
    }
    const seq: number = this.previewSeq + 1;
    this.previewSeq = seq;
    this.previewLoading = true;
    this.previewErrorTitle = '';
    this.previewError = '';
    this.previewErrorRetryable = true;
    try {
      const doc: PreviewDocument = await readWorkspacePreview(snapshot, path);
      if (!this.isLatestPreview(seq, snapshot, path)) {
        return;
      }
      const override: GitFileStatus | undefined = this.gitOverrides.get(path);
      if (override !== undefined) {
        doc.gitStatus = override;
      }
      this.previewSource = snapshot;
      this.preview = doc;
      this.rebuildBreadcrumb();
    } catch (err) {
      if (!this.isLatestPreview(seq, snapshot, path)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(err, '预览加载失败', '可重新点按该文件再次读取。');
      this.preview = new PreviewDocument();
      this.previewSource = undefined;
      this.previewErrorTitle = info.title;
      this.previewError = info.description;
      this.previewErrorRetryable = info.retryable;
      this.rebuildBreadcrumb();
    } finally {
      if (this.isLatestPreview(seq, snapshot, path)) {
        this.previewLoading = false;
      }
    }
  }

  private isLatestSearch(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.searchSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private async runSearch(snapshot: RemoteSourceSnapshot =
    DataSourceProvider.captureRemoteSource(this.focus.activeSessionId, this.focus.activeHostId)): Promise<void> {
    if (!DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    const keyword: string = this.submittedQuery.trim();
    const seq: number = this.searchSeq + 1;
    this.searchSeq = seq;
    this.searchFailed = false;
    this.searchError = '';
    this.searchErrorTitle = '';
    this.searchErrorDiag = '';
    this.grepUnsupported = false;
    if (keyword.length === 0) {
      this.searchHits = [];
      this.grepFiles = [];
      this.grepFilesScanned = 0;
      this.grepElapsedMs = 0;
      this.grepTruncated = false;
      this.searchLoading = false;
      return;
    }
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    if (block.length > 0) {
      this.searchHits = [];
      this.grepFiles = [];
      this.searchLoading = false;
      return;
    }
    this.searchLoading = true;
    const scope: FileSearchScope = this.searchScope;
    try {
      if (scope === 'content') {
        const grepResp: FsGrepResponse = await snapshot.source.grepSessionFiles(snapshot.sessionId, {
          pattern: keyword,
          regex: this.grepUseRegex,
          caseSensitive: this.grepCaseSensitive,
          followGitignore: true,
          maxFiles: 40,
          maxMatchesPerFile: 12,
          maxTotalMatches: 160,
          contextLines: 0
        }, snapshot.hostId);
        if (!this.isLatestSearch(seq, snapshot)) {
          return;
        }
        this.grepFiles = grepResp.files;
        this.grepFilesScanned = grepResp.filesScanned;
        this.grepElapsedMs = grepResp.elapsedMs;
        this.grepTruncated = grepResp.truncated;
        this.grepUnsupported = false;
        this.sleeping = false;
      } else {
        const resp: FsSearchResponse = await snapshot.source.searchSessionFiles(snapshot.sessionId, {
          query: keyword,
          limit: 60,
          followGitignore: true
        }, snapshot.hostId);
        if (!this.isLatestSearch(seq, snapshot)) {
          return;
        }
        this.searchHits = resp.items;
        this.sleeping = false;
      }
    } catch (err) {
      if (!this.isLatestSearch(seq, snapshot)) {
        return;
      }
      if (scope === 'content' && err instanceof RemoteApiError &&
        (err.isCapabilityUnsupported() || err.httpStatus === 404 || err.httpStatus === 405)) {
        this.grepFiles = [];
        this.grepFilesScanned = 0;
        this.grepElapsedMs = 0;
        this.grepTruncated = false;
        this.grepUnsupported = true;
        this.searchFailed = false;
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(
        err,
        scope === 'content' ? '全文代码搜索失败' : '搜索失败',
        '请确认电脑在线后重试。'
      );
      if (scope === 'content') {
        this.grepFiles = [];
      } else {
        this.searchHits = [];
      }
      if (info.kind === 'sleeping') {
        this.sleeping = true;
      } else {
        this.searchFailed = true;
        this.searchErrorTitle = info.title;
        this.searchError = info.description.length > 0 ? info.description : '请确认电脑在线后重试。';
        this.searchErrorDiag = info.diagnosticCode;
      }
    } finally {
      if (this.isLatestSearch(seq, snapshot)) {
        this.searchLoading = false;
      }
    }
  }

  private switchMode(next: WorkspaceSearchMode): void {
    if (this.mode === next) {
      return;
    }
    this.mode = next;
    if (next === 'tree') {
      this.searchSeq += 1;
      this.searchLoading = false;
      this.searchFailed = false;
      this.grepUnsupported = false;
      this.searchError = '';
      this.searchErrorTitle = '';
      this.searchErrorDiag = '';
      return;
    }
    this.treeCollapsed = false;
    if (this.submittedQuery.trim().length > 0) {
      void this.runSearch();
    }
  }

  private switchSearchScope(next: FileSearchScope): void {
    if (this.searchScope === next) {
      return;
    }
    this.searchScope = next;
    this.searchFailed = false;
    this.grepUnsupported = false;
    this.searchError = '';
    this.searchErrorTitle = '';
    this.searchErrorDiag = '';
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (this.submittedQuery.trim().length > 0) {
      void this.runSearch();
    }
  }

  private toggleGrepCaseSensitive(): void {
    this.grepCaseSensitive = !this.grepCaseSensitive;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (this.submittedQuery.trim().length > 0) {
      void this.runSearch();
    }
  }

  private toggleGrepUseRegex(): void {
    this.grepUseRegex = !this.grepUseRegex;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    if (this.submittedQuery.trim().length > 0) {
      void this.runSearch();
    }
  }

  private totalGrepMatches(): number {
    let total: number = 0;
    for (let i = 0; i < this.grepFiles.length; i++) {
      total += this.grepFiles[i].matches.length;
    }
    return total;
  }

  // 清空草稿即作废在途请求：递增序号后，旧响应会被 isLatestSearch 丢弃。
  private clearSearchState(): void {
    this.searchSeq += 1;
    this.submittedQuery = '';
    this.searchHits = [];
    this.grepFiles = [];
    this.grepFilesScanned = 0;
    this.grepElapsedMs = 0;
    this.grepTruncated = false;
    this.grepUnsupported = false;
    this.searchLoading = false;
    this.searchFailed = false;
    this.searchError = '';
    this.searchErrorTitle = '';
    this.searchErrorDiag = '';
  }

  private withExpanded(path: string): string[] {
    if (this.expandedPaths.indexOf(path) >= 0) {
      return this.expandedPaths;
    }
    const next: string[] = this.expandedPaths.slice();
    next.push(path);
    return next;
  }

  private withoutExpanded(path: string): string[] {
    const index: number = this.expandedPaths.indexOf(path);
    if (index < 0) {
      return this.expandedPaths;
    }
    const next: string[] = this.expandedPaths.slice();
    next.splice(index, 1);
    return next;
  }

  private toggleDirectory(row: FileTreeRow): void {
    // 加载失败的目录点按即重试：ensureDirLoaded 会清除失败态并重新发起 fs:list。
    if (row.childrenFailed) {
      if (!row.isExpanded) {
        this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
          this.expandedPaths = this.withExpanded(row.path);
          this.rebuildRows();
        });
      }
      void this.ensureDirLoaded(row.path);
      return;
    }
    if (row.isExpanded) {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.expandedPaths = this.withoutExpanded(row.path);
        this.rebuildRows();
      });
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.expandedPaths = this.withExpanded(row.path);
      this.rebuildRows();
    });
    // 上层响应已带回子节点（如演示数据）时无需再请求，避免重复的 fs:list。
    if (!row.childrenLoaded && !hasDirectChildren(this.entries, row.path)) {
      void this.ensureDirLoaded(row.path);
    }
  }

  private selectFile(path: string): void {
    if (path !== this.previewHighlightPath) {
      this.previewHighlightLine = 0;
      this.previewHighlightPath = '';
    }
    this.previewErrorTitle = '';
    this.previewError = '';
    this.previewErrorRetryable = true;
    if (!this.splitMode) {
      this.treeCollapsed = true;
    }
    if (this.focus.openedFilePath === path) {
      void this.loadPreview(path);
      return;
    }
    this.focus.openWorkspaceFile(path, false);
  }

  private openGrepMatch(path: string, line: number): void {
    this.previewHighlightPath = path;
    this.previewHighlightLine = line;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.selectFile(path);
  }

  private quotePathToChat(target: string): void {
    if (target.length === 0) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.focus.quoteFileToChat(target);
    // 半模态内引用后立即收起，让用户直接回到对话输入框看到文件芯片。
    const onQuoteDone: (() => void) | undefined = this.onQuoteDone;
    if (onQuoteDone !== undefined) {
      onQuoteDone();
    }
  }

  private quoteToChat(): void {
    this.quotePathToChat(this.selectedFilePath());
  }

  private async downloadFile(): Promise<void> {
    const block: string = this.accessBlockReason();
    if (block.length > 0) {
      this.accessNotice = block;
      return;
    }
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const path: string = this.selectedFilePath();
    await this.download.save(this.getUIContext().getHostContext(), snapshot, path,
      (): boolean => !this.disposed && this.selectedFilePath() === path);
  }

  private openFullscreenPreview(): void {
    const target: string = this.selectedFilePath();
    const transitionId: string = this.focus.geometryTransitionId.length > 0
      ? this.focus.geometryTransitionId
      : `kimi_file_${target}`;
    this.focus.geometryTransitionId = transitionId;
    const onOpenRoute: ((routeName: string) => void) | undefined = this.onOpenRoute;
    if (onOpenRoute !== undefined) {
      onOpenRoute('feat_workspace/file_preview');
    }
  }

  private previewTransitionId(): string {
    return this.focus.geometryTransitionId.length > 0
      ? this.focus.geometryTransitionId
      : `kimi_file_${this.focus.openedFilePath}`;
  }

  private rebuildBreadcrumb(): void {
    const selected: string = this.selectedFilePath();
    const target: string = selected.length > 0 ? selected : this.scopePath;
    this.breadcrumbParts = target.length === 0 ? [] : target.split('/');
  }

  private breadcrumbCrumb(index: number): string {
    return this.breadcrumbParts[index];
  }

  private breadcrumbPathAt(index: number): string {
    const parts: string[] = [];
    for (let i = 0; i <= index && i < this.breadcrumbParts.length; i++) {
      parts.push(this.breadcrumbParts[i]);
    }
    return parts.join('/');
  }

  private isActiveFileSegment(index: number): boolean {
    return this.selectedFilePath().length > 0 && index === this.breadcrumbParts.length - 1;
  }

  private drillDownTo(index: number): void {
    // 末段就是当前预览文件本身，点击不应把目录下钻到文件路径。
    if (this.isActiveFileSegment(index)) {
      return;
    }
    const nextScope: string = this.breadcrumbPathAt(index);
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.scopePath = nextScope;
      this.expandedPaths = [nextScope];
      this.rebuildRows();
      this.rebuildBreadcrumb();
    });
    if (!this.loadState.isLoaded(nextScope) && !hasDirectChildren(this.entries, nextScope)) {
      void this.ensureDirLoaded(nextScope);
    }
  }

  private resetScope(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.scopePath = '';
      this.expandedPaths = [];
      this.rebuildRows();
      this.rebuildBreadcrumb();
    });
  }

  private toggleTree(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.treeCollapsed = !this.treeCollapsed;
    });
  }

  private treeWidth(): Length {
    return this.splitMode ? TREE_SPLIT_WIDTH : '100%';
  }

  private treeHeight(): Length {
    if (this.splitMode || !this.hasActiveFilePreview()) {
      return '100%';
    }
    if (this.treeCollapsed) {
      return TREE_COLLAPSED_HEIGHT;
    }
    if (this.mode === 'search') {
      return this.searchScope === 'content' ? GREP_COMPACT_HEIGHT : TREE_COMPACT_HEIGHT;
    }
    return TREE_COMPACT_HEIGHT;
  }

  @Builder
  private renderSearchRow(): void {
    Column({ space: KimiSpacing.XXS }) {
      if (this.mode === 'search') {
        Row({ space: KimiSpacing.XS }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(15)
              .fontColor([this.palette().textSecondary])
          }
          .width(36)
          .height(36)
          .backgroundColor(this.palette().surfaceSubtle)
          .accessibilityText('返回目录')
          .flexShrink(0)
          .onClick(() => {
            this.switchMode('tree');
          })

          Row({ space: 4 }) {
            TextInput({
              text: this.query,
              placeholder: this.searchScope === 'content' ? '搜索代码内容…' : '搜索文件名…'
            })
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontColor(this.palette().textPrimary)
              .placeholderColor(this.palette().textTertiary)
              .backgroundColor(Color.Transparent)
              .constraintSize({ minHeight: 36 })
              .layoutWeight(1)
              .onChange((value: string) => {
                this.query = value;
                this.treeCollapsed = false;
                if (value.trim().length === 0) {
                  this.clearSearchState();
                }
              })
              .onSubmit(() => {
                this.submittedQuery = this.query.trim();
                this.treeCollapsed = false;
                void this.runSearch();
              })

            if (this.query.length > 0) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(12)
                  .fontColor([this.palette().textTertiary])
              }
              .width(36)
              .height(36)
              .backgroundColor(Color.Transparent)
              .accessibilityText('清空搜索')
              .flexShrink(0)
              .onClick(() => {
                this.query = '';
                this.treeCollapsed = false;
                this.clearSearchState();
              })
            }
          }
          .layoutWeight(1)
          .padding({ left: 10, right: this.query.length > 0 ? 2 : 10 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: KimiSpacing.XS }) {
          WsSegmentedSwitch({
            options: SEARCH_SCOPE_LABELS,
            selectedIndex: this.searchScope === 'filename' ? 0 : 1,
            isDark: this.isDark,
            onSelect: (index: number) => {
              this.switchSearchScope(index === 0 ? 'filename' : 'content');
            }
          })
            .width(142)

          if (this.searchScope === 'content') {
            Text('Aa')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.grepCaseSensitive ? this.palette().accentBlue : this.palette().textSecondary)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.grepCaseSensitive ? this.palette().accentBlueSoft : this.palette().surfaceSubtle)
              .accessibilityText(this.grepCaseSensitive ? '已开启区分大小写' : '未开启区分大小写')
              .onClick(() => {
                this.toggleGrepCaseSensitive();
              })

            Text('.*')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontFamily('HarmonyOS Sans Mono')
              .fontWeight(FontWeight.Medium)
              .fontColor(this.grepUseRegex ? this.palette().accentBlue : this.palette().textSecondary)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.grepUseRegex ? this.palette().accentBlueSoft : this.palette().surfaceSubtle)
              .accessibilityText(this.grepUseRegex ? '已开启正则表达式' : '未开启正则表达式')
              .onClick(() => {
                this.toggleGrepUseRegex();
              })
          }

          Blank()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: KimiSpacing.XS }) {
          Row() {
            this.renderBreadcrumb()
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)

          if (!this.splitMode && !this.treeCollapsed && this.hasActiveFilePreview()) {
            Text('收起')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
              .padding({ left: 6, right: 6, top: 6, bottom: 6 })
              .constraintSize({ minHeight: 36 })
              .flexShrink(0)
              .onClick(() => {
                this.toggleTree();
              })
          }

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .fontColor([this.palette().textSecondary])
          }
          .width(36)
          .height(36)
          .backgroundColor(this.palette().surfaceSubtle)
          .accessibilityText('搜索文件')
          .flexShrink(0)
          .onClick(() => {
            this.switchMode('search');
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
  }

  @Builder
  private renderBreadcrumb(): void {
    Scroll() {
      Row({ space: 3 }) {
        Text('工作区')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.breadcrumbParts.length === 0
            ? this.palette().textPrimary
            : this.palette().textTertiary)
          .onClick(() => {
            this.resetScope();
          })

        Repeat(this.breadcrumbParts)
          .each((repeatItem: RepeatItem<string>) => {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(10)
                .fontColor([this.palette().textTertiary])
              Text(repeatItem.item)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontFamily('HarmonyOS Sans Mono')
                .fontColor(repeatItem.index === this.breadcrumbParts.length - 1
                  ? this.palette().textPrimary
                  : this.palette().accentLink)
                .maxLines(1)
                .onClick(() => {
                  if (!this.isActiveFileSegment(repeatItem.index)) {
                    this.drillDownTo(repeatItem.index);
                  }
                })
            }
            .alignItems(VerticalAlign.Center)
          })
          .key((segment: string, index: number) => `${index}-${segment}`)
      }
      .padding({ right: 8 })
    }
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  @Builder
  private renderGrepResults(): void {
    if (this.searchLoading) {
      WsSkeleton({ isDark: this.isDark, label: '正在全文检索工作区代码…', dense: true })
    } else if (this.grepUnsupported) {
      Scroll() {
        WsNoticeCard({
          badgeLabel: '未支持',
          badgeTone: 'neutral',
          title: '当前电脑版本不支持全文代码搜索',
          description: '远端宿主机暂未开放工作区全文 grep 接口。',
          hint: '升级电脑端 Kimi Code 后可用，或切回「文件名」查找文件。',
          actionLabel: '切回文件名',
          isDark: this.isDark,
          onAction: () => {
            this.switchSearchScope('filename');
          }
        })
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    } else if (this.searchFailed) {
      Scroll() {
        StatusPlaceholderCard({
          tone: 'error',
          title: this.searchErrorTitle.length > 0 ? this.searchErrorTitle : '全文代码搜索失败',
          description: this.searchError,
          diagnosticCode: this.searchErrorDiag,
          actionLabel: '重试',
          isDark: this.isDark,
          fontScale: this.prefs.appFontScale,
          onAction: () => {
            void this.runSearch();
          }
        })
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    } else if (this.grepFiles.length === 0) {
      Column({ space: KimiSpacing.XXS }) {
        Text(this.submittedQuery.length === 0 ? '输入关键字后回车检索代码内容。' : '没有匹配的代码行。')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
        Text(this.submittedQuery.length === 0
          ? '支持区分大小写（Aa）与正则表达式（.*），点按命中行可直接跳转预览。'
          : '可尝试关闭区分大小写或调整关键字，也可切回「文件名」搜索。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(KimiSpacing.SM)
    } else {
      Column({ space: KimiSpacing.XXS }) {
        Text(`命中 ${this.grepFiles.length} 个文件 · ${this.totalGrepMatches()} 处 · 扫描 ${this.grepFilesScanned} 文件 · ${this.grepElapsedMs}ms${this.grepTruncated ? '（已截断）' : ''}`)
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        List({ space: 6 }) {
          Repeat(this.grepFiles)
            .each((repeatItem: RepeatItem<FsGrepFileResult>) => {
              ListItem() {
                GrepFileGroupItem({
                  fileResult: repeatItem.item,
                  focus: this.focus,
                  isDark: this.isDark,
                  onOpenMatch: (path: string, line: number): void => {
                    this.openGrepMatch(path, line);
                  },
                  onQuoteFile: (path: string): void => {
                    this.quotePathToChat(path);
                  }
                })
              }
            })
            .key((item: FsGrepFileResult) => item.path)
            .virtualScroll()
        }
        .width('100%')
        .layoutWeight(1)
        .cachedCount(6)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private renderSearchResults(): void {
    if (this.searchScope === 'content') {
      this.renderGrepResults()
    } else if (this.searchLoading) {
      WsSkeleton({ isDark: this.isDark, label: '正在搜索电脑文件…', dense: true })
    } else if (this.searchFailed) {
      Scroll() {
        StatusPlaceholderCard({
          tone: 'error',
          title: this.searchErrorTitle.length > 0 ? this.searchErrorTitle : '文件搜索失败',
          description: this.searchError,
          diagnosticCode: this.searchErrorDiag,
          actionLabel: '重试',
          isDark: this.isDark,
          fontScale: this.prefs.appFontScale,
          onAction: () => {
            void this.runSearch();
          }
        })
      }
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .width('100%')
      .layoutWeight(1)
    } else if (this.searchHits.length === 0) {
      Column({ space: KimiSpacing.XXS }) {
        Text(this.submittedQuery.length === 0 ? '输入关键字后回车搜索电脑文件。' : '没有匹配的文件。')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .width('100%')
        Text(this.submittedQuery.length === 0
          ? '搜索支持文件名与路径；只想浏览目录时切回「目录」。'
          : '可换一个更短的关键字，或切回「目录」逐层展开。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(KimiSpacing.SM)
    } else {
      List() {
        Repeat(this.searchHits)
          .each((repeatItem: RepeatItem<FsSearchHit>) => {
            ListItem() {
              SearchHitRowItem({
                hit: repeatItem.item,
                focus: this.focus,
                onOpen: (path: string): void => {
                  this.selectFile(path);
                }
              })
            }
          })
          .key((hit: FsSearchHit) => hit.path)
          .virtualScroll()
      }
      .width('100%')
      .layoutWeight(1)
      .cachedCount(8)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  private renderTreeEmpty(): void {
    Column({ space: KimiSpacing.XXS }) {
      Text(this.rootLoaded ? '该会话工作目录为空。' : '当前会话尚未返回可浏览的目录条目。')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
      Text(this.rootLoaded
        ? '可切到「搜索」按关键字查找，或让 AI 在工作区创建文件后刷新。'
        : '确认电脑在线后点右上角刷新重试；示例演示电脑不受影响。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
  }

  @Builder
  private renderTreeNode(): void {
    if (this.mode === 'search') {
      this.renderSearchResults()
    } else if (this.treeLoading && this.rows.length === 0) {
      WsSkeleton({ isDark: this.isDark, label: '正在读取电脑目录…', dense: true })
    } else if (this.rows.length === 0) {
      this.renderTreeEmpty()
    } else {
      List() {
        Repeat(this.rows)
          .each((repeatItem: RepeatItem<FileTreeRow>) => {
            ListItem() {
              FileTreeRowItem({
                row: repeatItem.item,
                focus: this.focus,
                onToggle: (row: FileTreeRow): void => {
                  this.toggleDirectory(row);
                },
                onOpen: (path: string): void => {
                  this.selectFile(path);
                }
              })
            }
          })
          .key((row: FileTreeRow) => row.path)
          .virtualScroll()
      }
      .maintainVisibleContentPosition(true)
      .width('100%')
      .layoutWeight(1)
      .cachedCount(10)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  private renderFilePanel(): void {
    Column({ space: KimiSpacing.XS }) {
      if (this.treeError.length > 0) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'error',
            title: this.treeErrorTitle.length > 0 ? this.treeErrorTitle : '文件目录加载失败',
            description: this.treeError,
            diagnosticCode: this.treeErrorDiag,
            actionLabel: '重试',
            isDark: this.isDark,
            fontScale: this.prefs.appFontScale,
            onAction: () => {
              void this.reloadAll();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .constraintSize({ maxHeight: 140 })
      }
      if (this.treeCollapsed && !this.splitMode && this.hasActiveFilePreview()) {
        Row({ space: KimiSpacing.XS }) {
          Text('当前文件')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
          Text(this.selectedFilePath().length > 0 ? truncateMiddle(this.selectedFilePath(), 30) : '未选择文件')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('展开列表')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .padding({ left: 6, right: 2, top: 6, bottom: 6 })
            .constraintSize({ minHeight: 36 })
            .onClick(() => {
              this.toggleTree();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 4, bottom: 4 })
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.palette().surfaceSubtle)
      } else {
        Column() {
          this.renderTreeNode()
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 2, right: 2, top: 4, bottom: 4 })
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.palette().surfaceSubtle)
      }

      if (this.truncated) {
        Text('目录较大，服务端已截断，展开子目录可继续查看。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width(this.treeWidth())
    .height(this.treeHeight())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderPreviewActions(): void {
    Row({ space: KimiSpacing.XS }) {
      WsActionButton({
        label: '引用到对话',
        tone: 'blue',
        filled: true,
        isDark: this.isDark,
        compact: !this.splitMode,
        isEnabled: this.selectedFilePath().length > 0,
        onTap: () => {
          this.quoteToChat();
        }
      })
      WsActionButton({
        label: this.download.busy ? '下载中' : '下载',
        tone: 'neutral',
        isDark: this.isDark,
        compact: !this.splitMode,
        isEnabled: this.selectedFilePath().length > 0 && !this.download.busy,
        onTap: () => {
          void this.downloadFile();
        }
      })
      WsActionButton({
        label: '全屏预览',
        tone: 'neutral',
        isDark: this.isDark,
        compact: !this.splitMode,
        isEnabled: this.selectedFilePath().length > 0,
        onTap: () => {
          this.openFullscreenPreview();
        }
      })
      Blank()
    }
    .width('100%')
  }

  @Builder
  private renderPreview(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Column({ space: 2 }) {
          Text(this.selectedFilePath().length > 0 ? nameOfPath(this.selectedFilePath()) : '未选择文件')
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          this.renderBreadcrumb()
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.preview.path.length > 0 && this.previewHighlightLine > 0 &&
          this.previewHighlightPath === this.preview.path) {
          Text(`定位至第 ${this.previewHighlightLine} 行`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
        }

        if (this.preview.path.length > 0) {
          Text(this.preview.formatLabel)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceSubtle)
        }
      }
      .width('100%')

      this.renderPreviewActions()

      if (this.download.message.length > 0) {
        Text(this.download.message)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.download.tone === 'error' ? this.palette().diffDelRed :
            (this.download.tone === 'success' ? this.palette().successGreen : this.palette().textSecondary))
          .constraintSize({ minHeight: 22 })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (this.previewLoading) {
        WsSkeleton({ isDark: this.isDark, label: '正在读取电脑文件…' })
      } else if (this.previewError.length > 0) {
        Column({ space: 4 }) {
          if (this.previewErrorTitle.length > 0) {
            Text(this.previewErrorTitle)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .width('100%')
          }
          Text(this.previewError)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .width('100%')
          if (this.previewErrorRetryable) {
            Text('点按重新读取')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
              .margin({ top: 2 })
              .onClick(() => {
                void this.loadPreview(this.selectedFilePath());
              })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(KimiSpacing.SM)
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.palette().surfaceSubtle)
      } else if (this.preview.path.length > 0) {
        FilePreviewRenderer({
          doc: this.preview,
          isDark: this.isDark,
          compact: !this.splitMode,
          highlightLine: this.previewHighlightPath === this.preview.path ? this.previewHighlightLine : 0,
          snapshot: this.previewSource
        })
      } else {
        StatusPlaceholderCard({
          tone: 'empty',
          title: '选择一个文件开始预览',
          description: '支持代码着色、Markdown、JSON、HTML、SVG、CSV 表格、PDF 与图片预览。',
          isDark: this.isDark,
          fontScale: this.prefs.appFontScale
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .geometryTransition(this.previewTransitionId())
  }

  @Builder
  private renderBlockedState(): void {
    Scroll() {
      Column() {
        WsNoticeCard({
          badgeLabel: this.accessNotice.indexOf('未登录') >= 0 ? '未登录' : '等待选择',
          badgeTone: 'neutral',
          title: this.accessNotice.indexOf('未登录') >= 0 ? '登录后查看电脑文件' : '还没有可浏览的会话',
          description: this.accessNotice,
          hint: '演示模式下的示例电脑无需登录即可浏览完整目录。',
          actionLabel: '前往设备大厅',
          isDark: this.isDark,
          onAction: () => {
            this.openDeviceHall();
          }
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: KimiSpacing.XS })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .width('100%')
    .layoutWeight(1)
  }

  // 先收起工作区半模态，并在非三栏模式下展开侧栏，保证承载设备大厅弹窗的侧栏已挂载。
  private openDeviceHall(): void {
    this.focus.workspaceSheetOpen = false;
    if (!getBreakpointState().isTripleColumn) {
      this.focus.drawerOpen = true;
    }
    this.focus.openDeviceHall();
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      if (this.accessNotice.length > 0) {
        this.renderBlockedState()
      } else if (this.sleeping) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'sleeping_504',
            title: '电脑休眠，无法浏览文件',
            description: '远端宿主返回 HTTP 504。唤醒电脑后可刷新继续，已保留上次的本地目录快照。',
            diagnosticCode: 'HTTP_504 / HOST_SLEEPING',
            actionLabel: '重新连接',
            isDark: this.isDark,
            fontScale: this.prefs.appFontScale,
            onAction: () => {
              void this.reloadAll();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      } else {
        this.renderSearchRow()

        if (this.splitMode) {
          Row({ space: KimiSpacing.SM }) {
            Column() {
              this.renderFilePanel()
            }
            .height('100%')

            Scroll() {
              Column() {
                this.renderPreview()
              }
              .width('100%')
            }
            .align(Alignment.TopStart)
            .scrollBar(BarState.Off)
            .layoutWeight(1)
            .height('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
        } else if (!this.hasActiveFilePreview()) {
          Column() {
            this.renderFilePanel()
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ bottom: this.isSheetMode ? 0 : this.bottomReserveVp })
        } else {
          this.renderFilePanel()
          Scroll() {
            Column() {
              this.renderPreview()
            }
            .width('100%')
            .padding({ bottom: this.isSheetMode ? 0 : this.bottomReserveVp })
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .width('100%')
          .layoutWeight(1)
        }
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

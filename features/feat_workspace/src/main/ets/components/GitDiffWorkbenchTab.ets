import {
  getBreakpointState,
  getKimiPalette,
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
  AgentTurnsPage,
  ConversationTurnState,
  DataSourceProvider,
  FileDiffResponse,
  FsEntry,
  FsListResponse,
  GitPullRequestInfo,
  GitStatusResponse,
  RemoteSourceSnapshot,
  TurnFileHistoryChange,
  TurnFileHistoryChangesResponse,
  TurnFileHistoryContent,
  getWorkspaceFocusStore,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { DiffBodyView } from './FilePreviewRenderer';
import {
  buildTurnDiffResult,
  createEmptyGitStatus,
  describeWorkspaceError,
  DiffSourceMode,
  FS_ROOT_PATH,
  GitChangedFile,
  GitOverview,
  parseUnifiedDiff,
  ParsedDiff,
  resolveGitBadge,
  resolveWorkspaceBlockReason,
  toGitOverview,
  truncateMiddle,
  TurnDiffResult,
  WorkspaceErrorInfo
} from './WorkspaceModels';
import { WsActionButton, WsNoticeCard, WsSegmentedSwitch, WsSkeleton } from './WorkspaceUiKit';

const SOURCE_LABELS: string[] = ['全部改动', '本轮改动'];
const LIST_COLLAPSED_HEIGHT: number = 52;
const LIST_COMPACT_HEIGHT: number = 150;
const LIST_SPLIT_WIDTH: number = 210;

@ComponentV2
struct GitFileRowItem {
  @Require @Param file: GitChangedFile;
  @Param selected: boolean = false;
  @Param isDark: boolean = false;
  @Param splitMode: boolean = false;
  @Param onOpen: (path: string) => void = (_path: string): void => {};
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private letter(): string {
    const raw: string = resolveGitBadge(this.file.status).letter;
    return raw.length > 0 ? raw : 'M';
  }

  private letterColor(): string {
    const letter: string = this.letter();
    if (letter === 'A') {
      return this.palette().diffAddGreen;
    }
    if (letter === 'D') {
      return this.palette().diffDelRed;
    }
    return this.palette().statusNeutral;
  }

  build() {
    PressableRow({
      isDark: this.isDark,
      selected: this.selected,
      showSelectionBar: true,
      minHeight: KimiRowHeight.COMPACT,
      horizontalPadding: 6,
      radius: KimiRadiusScale.SMALL,
      accessibilityLabel: `${this.file.name}，${this.file.path}`,
      onTap: () => {
        this.onOpen(this.file.path);
      }
    }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.letter())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.letterColor())
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 20, minHeight: 20 })
          .padding({ left: 3, right: 3 })
          .borderRadius(KimiRadiusScale.SMALL)
          .backgroundColor(this.selected
            ? this.palette().canvasBg
            : this.palette().surfaceSubtle)

        Column({ space: 1 }) {
          Text(this.file.name)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.selected ? this.palette().textStrong : this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(truncateMiddle(this.file.path, this.splitMode ? 34 : 52))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }
}

@ComponentV2
struct TurnFileRowItem {
  @Require @Param change: TurnFileHistoryChange;
  @Param selected: boolean = false;
  @Param isDark: boolean = false;
  @Param splitMode: boolean = false;
  @Param onOpen: (path: string) => void = (_path: string): void => {};
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private letter(): string {
    if (this.change.status === 'added') {
      return 'A';
    }
    if (this.change.status === 'deleted') {
      return 'D';
    }
    return 'M';
  }

  private letterColor(): string {
    const letter: string = this.letter();
    if (letter === 'A') {
      return this.palette().diffAddGreen;
    }
    if (letter === 'D') {
      return this.palette().diffDelRed;
    }
    return this.palette().statusNeutral;
  }

  build() {
    PressableRow({
      isDark: this.isDark,
      selected: this.selected,
      showSelectionBar: true,
      minHeight: KimiRowHeight.COMPACT,
      horizontalPadding: 6,
      radius: KimiRadiusScale.SMALL,
      accessibilityLabel: this.change.path,
      onTap: () => {
        this.onOpen(this.change.path);
      }
    }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.letter())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.letterColor())
          .textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 20, minHeight: 20 })
          .padding({ left: 3, right: 3 })
          .borderRadius(KimiRadiusScale.SMALL)
          .backgroundColor(this.selected
            ? this.palette().canvasBg
            : this.palette().surfaceSubtle)

        Column({ space: 1 }) {
          Text(this.change.path.substring(this.change.path.lastIndexOf('/') + 1))
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.selected ? this.palette().textStrong : this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(truncateMiddle(this.change.path, this.splitMode ? 34 : 52))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.splitMode) {
          Text(`+${this.change.additions}`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().diffAddGreen)
          Text(`-${this.change.deletions}`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().diffDelRed)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
  }
}

@ComponentV2
export struct GitDiffWorkbenchTab {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Param isDark: boolean = false;
  @Param splitMode: boolean = false;
  @Param compactMode: boolean = false;
  @Param isSheetMode: boolean = false;
  @Param bottomReserveVp: number = 16;
  @Param refreshSeq: number = 0;

  @Local private overview: GitOverview = new GitOverview();
  @Local private sourceMode: DiffSourceMode = 'git';
  @Local private selectedPath: string = '';
  @Local private parsed: ParsedDiff = new ParsedDiff();
  @Local private collapsedHunks: string[] = [];
  @Local private loading: boolean = false;
  @Local private diffLoading: boolean = false;
  @Local private sleeping: boolean = false;
  @Local private errorTitle: string = '';
  @Local private errorText: string = '';
  @Local private errorDiag: string = '';
  @Local private diffNotice: string = '';
  @Local private diffFailed: boolean = false;
  @Local private diffErrorTitle: string = '';
  @Local private diffErrorText: string = '';
  @Local private diffErrorDiag: string = '';
  @Local private turnOverviewError: WorkspaceErrorInfo = new WorkspaceErrorInfo();
  @Local private gitUnavailable: boolean = false;
  @Local private accessNotice: string = '';
  @Local private listCollapsed: boolean = false;

  // 单调请求序号 + 会话校验：切会话或连续点击时丢弃过期响应。
  private overviewSeq: number = 0;
  private diffSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.listCollapsed = false;
    if (this.focus.activeWorkspaceTab !== 'diff') {
      return;
    }
    void this.reloadOverview();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.overviewSeq += 1;
    this.diffSeq += 1;
  }

  // 会话、受控电脑或数据源变化时清空上一条会话的 Diff 与在途请求。
  @Monitor(
    'focus.activeSessionId',
    'focus.activeDeviceId',
    'focus.activeHostId',
    'focus.activeDataSourceMode',
    'focus.remoteFocusRevision'
  )
  onTargetChanged(): void {
    this.overviewSeq += 1;
    this.diffSeq += 1;
    this.resetOverviewState();
    if (this.focus.activeWorkspaceTab === 'diff') {
      void this.reloadOverview();
    }
  }

  private resetOverviewState(): void {
    this.selectedPath = '';
    this.parsed = new ParsedDiff();
    this.overview = new GitOverview();
    this.collapsedHunks = [];
    this.diffNotice = '';
    this.diffFailed = false;
    this.diffErrorTitle = '';
    this.diffErrorText = '';
    this.diffErrorDiag = '';
    this.errorTitle = '';
    this.errorText = '';
    this.errorDiag = '';
    this.gitUnavailable = false;
    this.turnOverviewError = new WorkspaceErrorInfo();
    this.loading = false;
    this.diffLoading = false;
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
    if (this.focus.activeWorkspaceTab === 'diff' && this.overview.changedFiles.length === 0 &&
      this.overview.turnChanges.length === 0 && !this.loading && this.accessNotice.length === 0 &&
      this.errorText.length === 0) {
      void this.reloadOverview();
    }
  }

  onRefreshRequested(): void {
    if (this.focus.activeWorkspaceTab !== 'diff') {
      return;
    }
    void this.reloadOverview();
  }

  @Monitor('focus.openedFilePath')
  onOpenedPathChanged(): void {
    const target: string = this.focus.openedFilePath;
    if (this.focus.activeWorkspaceTab !== 'diff' || target.length === 0 || target === this.selectedPath) {
      return;
    }
    // 按当前来源模式分派：Turn Diff 模式下同样要立即加载，否则首次点击无响应。
    void this.loadActiveDiff(target);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private accessBlockReason(): string {
    return resolveWorkspaceBlockReason(
      DataSourceProvider.getRemoteAccessState(),
      this.focus.remoteAccessState,
      this.focus.activeSessionId
    );
  }

  private async reloadOverview(): Promise<void> {
    const seq: number = this.overviewSeq + 1;
    this.overviewSeq = seq;
    const block: string = this.accessBlockReason();
    this.accessNotice = block;
    this.errorTitle = '';
    this.errorText = '';
    this.errorDiag = '';
    this.gitUnavailable = false;
    this.turnOverviewError = new WorkspaceErrorInfo();
    if (block.length > 0) {
      this.diffSeq += 1;
      this.resetOverviewState();
      this.focus.activeGitBranch = '—';
      this.focus.activeGitChangedCount = 0;
      return;
    }
    this.loading = true;
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    try {
      let status: GitStatusResponse | undefined = undefined;
      let pr: GitPullRequestInfo | undefined = undefined;
      try {
        status = await snapshot.source.getGitStatus(snapshot.sessionId,
          { includePullRequest: true }, snapshot.hostId);
      } catch (err) {
        if (!this.isLatestOverview(seq, snapshot)) {
          return;
        }
        const info: WorkspaceErrorInfo = describeWorkspaceError(
          err,
          'Git 状态读取失败',
          '请确认电脑在线后重新拉取。'
        );
        if (info.kind === 'sleeping') {
          this.sleeping = true;
          return;
        }
        if (info.kind === 'git_unavailable') {
          // 非 Git 目录只影响「全部改动」，本轮 Turn Diff 仍可查看。
          this.gitUnavailable = true;
          this.sleeping = false;
        } else {
          this.sleeping = false;
          this.errorTitle = info.title;
          this.errorText = info.description;
          this.errorDiag = info.diagnosticCode;
          this.focus.activeGitBranch = '—';
          this.focus.activeGitChangedCount = 0;
          return;
        }
      }
      if (!this.isLatestOverview(seq, snapshot)) {
        return;
      }
      if (status !== undefined) {
        // PR 关联信息缺失不影响改动列表，单独兜住。
        try {
          pr = await snapshot.source.getPullRequest(snapshot.sessionId, undefined, snapshot.hostId);
        } catch (_err) {
          pr = undefined;
        }
      }

      if (!this.isLatestOverview(seq, snapshot)) {
        return;
      }
      let entries: FsEntry[] = [];
      try {
        const listResp: FsListResponse = await snapshot.source.listSessionFiles(snapshot.sessionId, {
          path: FS_ROOT_PATH,
          depth: 1,
          limit: 400,
          includeGitStatus: true,
          followGitignore: true
        }, snapshot.hostId);
        entries = listResp.items;
      } catch (_err) {
        entries = [];
      }
      if (!this.isLatestOverview(seq, snapshot)) {
        return;
      }
      let turnNumber: number = 0;
      let turnChanges: TurnFileHistoryChange[] = [];
      let turnRecorded: boolean = false;
      try {
        turnNumber = await this.resolveLatestTurnNumber(snapshot);
        if (!this.isLatestOverview(seq, snapshot)) {
          return;
        }
        if (turnNumber > 0) {
          const turnResp: TurnFileHistoryChangesResponse = await snapshot.source.getTurnFileChanges(snapshot.sessionId,
            turnNumber, snapshot.hostId);
          turnChanges = turnResp.changes;
          turnRecorded = turnResp.recorded;
        }
      } catch (err) {
        if (!this.isLatestOverview(seq, snapshot)) {
          return;
        }
        this.turnOverviewError = describeWorkspaceError(err, '本轮改动读取失败', '请稍后重试本轮改动。');
      }
      if (!this.isLatestOverview(seq, snapshot)) {
        return;
      }

      const resolved: GitStatusResponse = status !== undefined ? status : createEmptyGitStatus();
      this.overview = toGitOverview(resolved, entries, pr, turnNumber, turnChanges, turnRecorded);
      this.sleeping = false;

      // 顶栏改动胶囊与工作区徽标依赖总线上的分支与改动数；非 Git 目录不写入伪改动。
      if (status !== undefined) {
        this.focus.activeGitBranch = this.overview.branch;
        this.focus.activeGitChangedCount = this.overview.changedFiles.length;
      } else {
        this.focus.activeGitBranch = '—';
        this.focus.activeGitChangedCount = 0;
      }

      if (this.gitUnavailable && this.sourceMode === 'git') {
        this.diffSeq += 1;
        this.selectedPath = '';
        this.parsed = new ParsedDiff();
        this.diffNotice = '';
        this.diffFailed = false;
        this.diffErrorTitle = '';
        this.diffErrorText = '';
        this.diffErrorDiag = '';
        return;
      }

      const target: string = this.resolveInitialPath();
      if (target.length > 0) {
        if (!this.splitMode) {
          this.listCollapsed = true;
        }
        await this.loadActiveDiff(target, snapshot);
      } else if (this.sourceMode === 'turn') {
        this.diffSeq += 1;
        this.selectedPath = '';
        this.listCollapsed = false;
        this.diffLoading = false;
        this.parsed = new ParsedDiff();
      } else {
        this.listCollapsed = false;
      }
    } finally {
      if (this.isLatestOverview(seq, snapshot)) {
        this.loading = false;
      }
    }
  }

  private isLatestOverview(seq: number, snapshot: RemoteSourceSnapshot): boolean {
    return !this.disposed && seq === this.overviewSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private isLatestDiff(seq: number, snapshot: RemoteSourceSnapshot, path: string): boolean {
    return !this.disposed && seq === this.diffSeq && DataSourceProvider.isRemoteSourceCurrent(snapshot) &&
      path === this.selectedPath;
  }

  private async resolveLatestTurnNumber(snapshot: RemoteSourceSnapshot): Promise<number> {
    const page: AgentTurnsPage = await snapshot.source.listAgentTurns(snapshot.sessionId, 'main',
      undefined, undefined, snapshot.hostId);
    let latest: number = 0;
    for (let i = 0; i < page.turns.length; i++) {
      const turn: ConversationTurnState = page.turns[i];
      if (turn.kind === 'agent') {
        latest = Math.max(latest, turn.turnNumber ?? 0);
      }
    }
    return latest;
  }

  private hasTurnOverviewError(): boolean {
    return this.sourceMode === 'turn' && this.turnOverviewError.title.length > 0;
  }

  private matchesActiveList(path: string): boolean {
    if (this.sourceMode === 'turn') {
      for (let i = 0; i < this.overview.turnChanges.length; i++) {
        if (this.overview.turnChanges[i].path === path) {
          return true;
        }
      }
      return false;
    }
    for (let i = 0; i < this.overview.changedFiles.length; i++) {
      if (this.overview.changedFiles[i].path === path) {
        return true;
      }
    }
    return false;
  }

  private resolveInitialPath(): string {
    // 优先沿用总线上的待打开文件：聊天侧 Diff 卡片点进来时应直达该文件。
    const focusPath: string = this.focus.openedFilePath;
    if (focusPath.length > 0 && this.matchesActiveList(focusPath)) {
      return focusPath;
    }
    if (this.selectedPath.length > 0 && this.matchesActiveList(this.selectedPath)) {
      return this.selectedPath;
    }
    if (this.sourceMode === 'turn') {
      return this.overview.turnChanges.length > 0 ? this.overview.turnChanges[0].path : '';
    }
    return this.overview.changedFiles.length > 0 ? this.overview.changedFiles[0].path : '';
  }

  private selectSource(index: number): void {
    const next: DiffSourceMode = index === 0 ? 'git' : 'turn';
    if (next === this.sourceMode) {
      return;
    }
    this.diffSeq += 1;
    this.diffLoading = false;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.sourceMode = next;
      this.selectedPath = '';
      this.parsed = new ParsedDiff();
      this.diffNotice = '';
      this.diffFailed = false;
      this.diffErrorTitle = '';
      this.diffErrorText = '';
      this.diffErrorDiag = '';
      this.collapsedHunks = [];
    });
    // 用刚切换后的 next 计算目标，避免读到 animateTo 闭包里尚未生效的旧状态。
    const target: string = this.resolveInitialPathFor(next);
    if (target.length === 0) {
      this.listCollapsed = false;
      return;
    }
    if (!this.splitMode) {
      this.listCollapsed = true;
    }
    if (next === 'turn') {
      // 服务端只给本轮 before/after 内容，候选文件可能没有文本差异：
      // 先加载目标，为空时自动跳到本轮第一个能解析出 Hunk 的文件。
      void this.loadTurnDiffAndFallback(target);
      return;
    }
    void this.loadActiveDiff(target);
  }

  private async loadTurnDiffAndFallback(path: string): Promise<void> {
    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(this.focus.activeSessionId,
      this.focus.activeHostId);
    const seq: number = this.diffSeq + 1;
    const turn: number = this.overview.turnNumber;
    await this.loadTurnDiff(path, snapshot);
    if (!this.isCurrentTurnDiff(seq, snapshot, path, turn) || this.diffFailed || !this.parsed.isEmpty) {
      return;
    }
    const fallback: string = await this.firstTurnPathWithText(seq, snapshot, path, turn);
    if (!this.isCurrentTurnDiff(seq, snapshot, path, turn) || fallback.length === 0) {
      return;
    }
    await this.loadTurnDiff(fallback, snapshot);
    if (this.isCurrentTurnDiff(seq + 1, snapshot, fallback, turn) && !this.diffFailed) {
      this.diffNotice = `当前文件本轮没有文本差异，已自动定位到「${fallback}」。`;
    }
  }

  private isCurrentTurnDiff(seq: number, snapshot: RemoteSourceSnapshot, path: string, turn: number): boolean {
    return this.isLatestDiff(seq, snapshot, path) && this.sourceMode === 'turn' && turn === this.overview.turnNumber;
  }

  private async firstTurnPathWithText(seq: number, snapshot: RemoteSourceSnapshot, skipPath: string,
    turn: number): Promise<string> {
    for (let i = 0; i < this.overview.turnChanges.length; i++) {
      if (!this.isCurrentTurnDiff(seq, snapshot, skipPath, turn)) {
        return '';
      }
      const change: TurnFileHistoryChange = this.overview.turnChanges[i];
      if (change.path === skipPath || change.oversize === true) {
        continue;
      }
      try {
        const versions: TurnFileHistoryContent[] = await this.readTurnVersions(snapshot, turn, change.path);
        if (!this.isCurrentTurnDiff(seq, snapshot, skipPath, turn)) {
          return '';
        }
        const before: TurnFileHistoryContent = versions[0];
        const after: TurnFileHistoryContent = versions[1];
        const beforeBinary: boolean = before.binary === true;
        const afterBinary: boolean = after.binary === true;
        if (beforeBinary || afterBinary) {
          continue;
        }
        const beforeText: string = before.content === undefined ? '' : before.content;
        const afterText: string = after.content === undefined ? '' : after.content;
        const result: TurnDiffResult = buildTurnDiffResult(
          change.path,
          beforeText,
          afterText,
          beforeBinary,
          afterBinary,
          false
        );
        if (result.diff.length > 0) {
          return change.path;
        }
      } catch (_err) {
        // 单个文件读取失败不影响继续试探下一个。
      }
    }
    return '';
  }

  private resolveInitialPathFor(mode: DiffSourceMode): string {
    const focusPath: string = this.focus.openedFilePath;
    if (mode === 'turn') {
      for (let i = 0; i < this.overview.turnChanges.length; i++) {
        if (this.overview.turnChanges[i].path === focusPath) {
          return focusPath;
        }
      }
      return this.overview.turnChanges.length > 0 ? this.overview.turnChanges[0].path : '';
    }
    for (let i = 0; i < this.overview.changedFiles.length; i++) {
      if (this.overview.changedFiles[i].path === focusPath) {
        return focusPath;
      }
    }
    return this.overview.changedFiles.length > 0 ? this.overview.changedFiles[0].path : '';
  }

  private async loadActiveDiff(path: string, snapshot: RemoteSourceSnapshot =
    DataSourceProvider.captureRemoteSource(this.focus.activeSessionId, this.focus.activeHostId)): Promise<void> {
    if (path.length === 0 || !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    const blocked: string = this.accessBlockReason();
    this.accessNotice = blocked;
    if (blocked.length > 0) {
      return;
    }
    if (this.sourceMode === 'git') {
      if (this.gitUnavailable) {
        return;
      }
      await this.loadGitDiff(path, snapshot);
      return;
    }
    if (!this.hasTurnOverviewError() && this.matchesActiveList(path)) {
      await this.loadTurnDiff(path, snapshot);
    }
  }

  private retryActiveDiff(): void {
    if (this.selectedPath.length === 0) {
      return;
    }
    void this.loadActiveDiff(this.selectedPath);
  }

  private openDiffTarget(path: string): void {
    if (path.length === 0) {
      return;
    }
    if (!this.splitMode) {
      this.listCollapsed = true;
    }
    this.focus.openWorkspaceDiff(path, false, `kimi_diff_${path}`);
    // 总线路径未变化时 @Monitor 不会触发，这里无条件补齐加载；
    // Turn Diff 模式走带兜底的加载，当前文件本轮无文本差异时自动落位到第一个有变动的文件。
    if (this.sourceMode === 'turn') {
      void this.loadTurnDiffAndFallback(path);
      return;
    }
    void this.loadActiveDiff(path);
  }

  private async loadGitDiff(path: string, snapshot: RemoteSourceSnapshot): Promise<void> {
    const seq: number = this.diffSeq + 1;
    this.diffSeq = seq;
    this.selectedPath = path;
    this.diffLoading = true;
    this.diffFailed = false;
    this.diffErrorTitle = '';
    this.diffErrorText = '';
    this.diffErrorDiag = '';
    try {
      const resp: FileDiffResponse = await snapshot.source.getFileDiff(snapshot.sessionId, { path: path }, snapshot.hostId);
      if (!this.isLatestDiff(seq, snapshot, path)) {
        return;
      }
      this.parsed = parseUnifiedDiff(resp.diff, resp.path.length > 0 ? resp.path : path);
      this.diffNotice = '';
      this.collapsedHunks = [];
      this.sleeping = false;
    } catch (err) {
      if (!this.isLatestDiff(seq, snapshot, path)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(err, '差异读取失败', '可稍后重试。');
      const empty: ParsedDiff = new ParsedDiff();
      empty.path = path;
      this.parsed = empty;
      this.diffNotice = '';
      if (info.kind === 'sleeping') {
        this.sleeping = true;
      } else if (info.kind === 'git_unavailable') {
        this.diffNotice = '该文件没有可对比的 Git 差异（未跟踪或不在 Git 仓库中）。';
      } else {
        this.diffFailed = true;
        this.diffErrorTitle = info.title;
        this.diffErrorText = info.description.length > 0 ? info.description : '请稍后重试。';
        this.diffErrorDiag = info.diagnosticCode;
      }
    } finally {
      if (this.isLatestDiff(seq, snapshot, path)) {
        this.diffLoading = false;
      }
    }
  }

  private async readTurnVersions(snapshot: RemoteSourceSnapshot, turn: number,
    path: string): Promise<TurnFileHistoryContent[]> {
    const before: Promise<TurnFileHistoryContent> = snapshot.source.getTurnFileContent(snapshot.sessionId, turn, path,
      'before', snapshot.hostId);
    const after: Promise<TurnFileHistoryContent> = snapshot.source.getTurnFileContent(snapshot.sessionId, turn, path,
      'after', snapshot.hostId);
    return Promise.all([before, after]);
  }

  private async loadTurnDiff(path: string, snapshot: RemoteSourceSnapshot): Promise<void> {
    const seq: number = this.diffSeq + 1;
    this.diffSeq = seq;
    this.selectedPath = path;
    this.diffLoading = true;
    this.diffFailed = false;
    this.diffErrorTitle = '';
    this.diffErrorText = '';
    this.diffErrorDiag = '';
    const turn: number = this.overview.turnNumber;
    try {
      const versions: TurnFileHistoryContent[] = await this.readTurnVersions(snapshot, turn, path);
      if (!this.isLatestDiff(seq, snapshot, path)) {
        return;
      }
      const before: TurnFileHistoryContent = versions[0];
      const after: TurnFileHistoryContent = versions[1];
      const beforeText: string = before.content === undefined ? '' : before.content;
      const afterText: string = after.content === undefined ? '' : after.content;
      const change: TurnFileHistoryChange | undefined = this.turnChangeOf(path);
      const result = buildTurnDiffResult(
        path,
        beforeText,
        afterText,
        before.binary === true,
        after.binary === true,
        change !== undefined && change.oversize === true
      );
      if (result.diff.length === 0) {
        const empty: ParsedDiff = new ParsedDiff();
        empty.path = path;
        this.parsed = empty;
      } else {
        this.parsed = parseUnifiedDiff(result.diff, path);
      }
      this.diffNotice = result.notice;
      this.collapsedHunks = [];
      this.sleeping = false;
    } catch (err) {
      if (!this.isLatestDiff(seq, snapshot, path)) {
        return;
      }
      const info: WorkspaceErrorInfo = describeWorkspaceError(
        err,
        '本轮改动读取失败',
        '可稍后重试本轮前后对比。'
      );
      const empty: ParsedDiff = new ParsedDiff();
      empty.path = path;
      this.parsed = empty;
      this.diffNotice = '';
      if (info.kind === 'sleeping') {
        this.sleeping = true;
      } else {
        this.diffFailed = true;
        this.diffErrorTitle = info.title;
        this.diffErrorText = info.description.length > 0 ? info.description : '请稍后重试本轮前后对比。';
        this.diffErrorDiag = info.diagnosticCode;
      }
    } finally {
      if (this.isLatestDiff(seq, snapshot, path)) {
        this.diffLoading = false;
      }
    }
  }

  private turnChangeOf(path: string): TurnFileHistoryChange | undefined {
    for (let i = 0; i < this.overview.turnChanges.length; i++) {
      if (this.overview.turnChanges[i].path === path) {
        return this.overview.turnChanges[i];
      }
    }
    return undefined;
  }

  private toggleHunk(hunkKey: string): void {
    const next: string[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.collapsedHunks.length; i++) {
      if (this.collapsedHunks[i] === hunkKey) {
        removed = true;
      } else {
        next.push(this.collapsedHunks[i]);
      }
    }
    if (!removed) {
      next.push(hunkKey);
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.collapsedHunks = next;
    });
  }

  private expandAllHunks(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.collapsedHunks = [];
    });
  }

  private collapseAllHunks(): void {
    const all: string[] = [];
    for (let i = 0; i < this.parsed.hunks.length; i++) {
      all.push(this.parsed.hunks[i].key);
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.collapsedHunks = all;
    });
  }

  private hasActiveDiffPreview(): boolean {
    return this.selectedPath.length > 0 || this.diffLoading;
  }

  private toggleList(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.listCollapsed = !this.listCollapsed;
    });
  }

  private listWidth(): Length {
    return this.splitMode ? LIST_SPLIT_WIDTH : '100%';
  }

  private listHeight(): Length {
    if (this.splitMode || !this.hasActiveDiffPreview()) {
      return '100%';
    }
    return this.listCollapsed ? LIST_COLLAPSED_HEIGHT : LIST_COMPACT_HEIGHT;
  }

  private activeFileCount(): number {
    return this.sourceMode === 'git' ? this.overview.changedFiles.length : this.overview.turnChanges.length;
  }

  private additionsOfActive(): number {
    return this.sourceMode === 'git' ? this.overview.additions : this.overview.turnAdditions;
  }

  private deletionsOfActive(): number {
    return this.sourceMode === 'git' ? this.overview.deletions : this.overview.turnDeletions;
  }

  private openFullFile(): void {
    if (this.selectedPath.length === 0) {
      return;
    }
    this.focus.openWorkspaceFile(this.selectedPath, true, `kimi_file_${this.selectedPath}`);
  }

  private quoteActiveFile(): void {
    if (this.selectedPath.length === 0) {
      return;
    }
    this.focus.quoteFileToChat(this.selectedPath);
  }

  // 与 feat_chat 的 ChatRowModels.diffTransitionId 同构（kimi_diff_${path}），
  // 聊天里的 Diff 摘要卡展开时即可共享同一元素做一镜到底。
  private activeDiffTransitionId(): string {
    return this.selectedPath.length > 0
      ? `kimi_diff_${this.selectedPath}`
      : this.focus.geometryTransitionId;
  }

  private prToneLabel(): string {
    if (this.overview.prState === 'open') {
      return `#${this.overview.prNumber} open`;
    }
    if (this.overview.prState === 'merged') {
      return `#${this.overview.prNumber} merged`;
    }
    if (this.overview.prState === 'draft') {
      return `#${this.overview.prNumber} draft`;
    }
    return `#${this.overview.prNumber} closed`;
  }

  private prColor(): string {
    if (this.overview.prState === 'open') {
      return this.palette().diffAddGreen;
    }
    if (this.overview.prState === 'draft') {
      return this.palette().warningAmber;
    }
    return this.palette().donePurple;
  }

  private prSoftColor(): string {
    if (this.overview.prState === 'open') {
      return this.palette().diffAddSoft;
    }
    if (this.overview.prState === 'draft') {
      return this.palette().warningAmberSoft;
    }
    return this.palette().donePurpleSoft;
  }

  @Builder
  private renderBranchStrip(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        SymbolGlyph($r('sys.symbol.arrow_triangle_divide'))
          .fontSize(13)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)

        // 分支名占用剩余宽度并单行省略，绝不挤压右侧计数与 PR 药丸。
        Text(this.overview.branch)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(`+${this.additionsOfActive()}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.palette().diffAddGreen)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().diffAddSoft)
        Text(`-${this.deletionsOfActive()}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.palette().diffDelRed)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().diffDelSoft)

        if (this.overview.hasPullRequest) {
          Text(this.prToneLabel())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.prColor())
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.prSoftColor())
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .width('100%')

      // 文件数与回合信息单独一行，窄屏下不会把上方药丸推出可视区。
      Row({ space: KimiSpacing.XS }) {
        Text(this.sourceMode === 'git'
          ? `${this.overview.changedFiles.length} 个改动文件`
          : (this.hasTurnOverviewError() ? '本轮改动未能读取' :
            (this.loading && this.overview.turnNumber === 0 ? '正在读取本轮改动…' :
              (this.overview.turnNumber > 0 ? `第 ${this.overview.turnNumber} 回合` : '暂无回合改动'))))
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.overview.ahead > 0 ? `↑${this.overview.ahead}` : '')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        Text(this.overview.behind > 0 ? `↓${this.overview.behind}` : '')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        if (!this.splitMode && !this.listCollapsed && this.hasActiveDiffPreview()) {
          Text('收起列表')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .padding({ left: 4, right: 2, top: 4, bottom: 4 })
            .onClick(() => {
              this.toggleList();
            })
        }
      }
      .width('100%')

      WsSegmentedSwitch({
        options: SOURCE_LABELS,
        selectedIndex: this.sourceMode === 'git' ? 0 : 1,
        isDark: this.isDark,
        onSelect: (index: number) => {
          this.selectSource(index);
        }
      })
        .width('100%')
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderFileListEmpty(): void {
    Column({ space: KimiSpacing.XXS }) {
      Text(this.sourceMode === 'git'
        ? '工作区当前没有未提交的改动。'
        : (this.overview.turnNumber > 0 ? '本轮还没有可回看的文件改动记录。' : '当前会话还没有可回看的回合改动。'))
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
      Text(this.sourceMode === 'git'
        ? '可切换到「本轮改动」查看本次会话产生的变更，或先让 AI 修改文件。'
        : '完成一轮对话后再打开此页签即可查看。')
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
  private renderFileList(): void {
    Column({ space: 2 }) {
      if (this.listCollapsed && !this.splitMode && this.hasActiveDiffPreview()) {
        Row({ space: KimiSpacing.XS }) {
          Text('当前文件')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
          Text(this.selectedPath.length > 0 ? truncateMiddle(this.selectedPath, 30) : '未选择')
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
              this.toggleList();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 4, bottom: 4 })
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadiusScale.MEDIUM)
      } else {
        Column() {
          if (this.loading && this.activeFileCount() === 0) {
            WsSkeleton({ isDark: this.isDark, label: '正在读取改动文件…', dense: true })
          } else if (this.activeFileCount() === 0) {
            this.renderFileListEmpty()
          } else if (this.sourceMode === 'git') {
            List() {
              Repeat(this.overview.changedFiles)
                .each((repeatItem: RepeatItem<GitChangedFile>) => {
                  ListItem() {
                    GitFileRowItem({
                      file: repeatItem.item,
                      selected: this.selectedPath === repeatItem.item.path,
                      isDark: this.isDark,
                      splitMode: this.splitMode,
                      onOpen: (path: string): void => {
                        this.openDiffTarget(path);
                      }
                    })
                  }
                })
                .key((file: GitChangedFile) => file.path)
                .virtualScroll()
            }
            .width('100%')
            .layoutWeight(1)
            .cachedCount(8)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          } else {
            List() {
              Repeat(this.overview.turnChanges)
                .each((repeatItem: RepeatItem<TurnFileHistoryChange>) => {
                  ListItem() {
                    TurnFileRowItem({
                      change: repeatItem.item,
                      selected: this.selectedPath === repeatItem.item.path,
                      isDark: this.isDark,
                      splitMode: this.splitMode,
                      onOpen: (path: string): void => {
                        this.openDiffTarget(path);
                      }
                    })
                  }
                })
                .key((change: TurnFileHistoryChange) => change.path)
                .virtualScroll()
            }
            .width('100%')
            .layoutWeight(1)
            .cachedCount(8)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 4, right: 4, top: 4, bottom: 4 })
        .borderRadius(KimiRadiusScale.MEDIUM)
        .backgroundColor(this.palette().surfaceSubtle)
      }
    }
    .width(this.listWidth())
    .height(this.listHeight())
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderDiffBody(): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.selectedPath.length > 0 ? truncateMiddle(this.selectedPath, this.splitMode ? 32 : 44) : '未选择改动文件')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontFamily('HarmonyOS Sans Mono')
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.parsed.hunks.length > 0) {
          Text('展开')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .flexShrink(0)
            .onClick(() => {
              this.expandAllHunks();
            })
          Text('折叠')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .flexShrink(0)
            .onClick(() => {
              this.collapseAllHunks();
            })
        }
      }
      .width('100%')

      if (this.diffLoading) {
        WsSkeleton({ isDark: this.isDark, label: '正在拉取差异…' })
      } else if (this.selectedPath.length === 0) {
        if (this.loading) {
          WsSkeleton({ isDark: this.isDark, label: '正在读取改动概览…' })
        } else {
          Scroll() {
            StatusPlaceholderCard({
              tone: 'empty',
              title: this.sourceMode === 'git' ? '选择一个改动文件' : '选择一个本轮改动文件',
              description: this.sourceMode === 'git'
                ? '从上方文件列表选择文件即可查看 Unified Diff；没有改动时可切换到「本轮改动」。'
                : (this.overview.turnNumber > 0
                  ? '从上方文件列表选择文件即可查看本轮前后的文本对比。'
                  : '当前会话还没有可查看的回合改动，完成一轮对话后再回到这里。'),
              isDark: this.isDark,
              fontScale: this.prefs.appFontScale
            })
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .width('100%')
          .layoutWeight(1)
        }
      } else {
        if (this.diffNotice.length > 0) {
          Text(this.diffNotice)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 5, bottom: 5 })
            .borderRadius(KimiRadiusScale.SMALL)
            .backgroundColor(this.palette().warningAmberSoft)
            .width('100%')
        }
        if (this.diffFailed) {
          Scroll() {
            StatusPlaceholderCard({
              tone: 'error',
              title: this.diffErrorTitle.length > 0 ? this.diffErrorTitle : '差异读取失败',
              description: this.diffErrorText,
              diagnosticCode: this.diffErrorDiag,
              actionLabel: '重试',
              isDark: this.isDark,
              fontScale: this.prefs.appFontScale,
              onAction: () => {
                this.retryActiveDiff();
              }
            })
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
          .width('100%')
          .layoutWeight(1)
        } else {
          DiffBodyView({
            diff: this.parsed,
            isDark: this.isDark,
            compact: !this.splitMode,
            collapsedHunks: this.collapsedHunks,
            onToggleHunk: (hunkKey: string) => {
              this.toggleHunk(hunkKey);
            }
          })
            .width('100%')
            .layoutWeight(1)
        }
      }

      if (this.selectedPath.length > 0) {
        Row({ space: KimiSpacing.XS }) {
          WsActionButton({
            label: '打开完整文件',
            tone: 'neutral',
            isDark: this.isDark,
            compact: true,
            onTap: () => {
              this.openFullFile();
            }
          })
          WsActionButton({
            label: '引用到对话',
            tone: 'blue',
            filled: true,
            isDark: this.isDark,
            compact: true,
            onTap: () => {
              this.quoteActiveFile();
            }
          })
          Blank()
        }
        .width('100%')
        .padding({ top: 4, bottom: 10 })
      }
    }
    .width('100%')
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .geometryTransition(this.activeDiffTransitionId())
  }

  @Builder
  private renderAccessNotice(): void {
    Scroll() {
      WsNoticeCard({
        badgeLabel: this.accessNotice.indexOf('未登录') >= 0 ? '未登录' : '等待选择',
        badgeTone: 'neutral',
        title: this.accessNotice.indexOf('未登录') >= 0 ? '登录后查看代码改动' : '还没有可审阅的会话',
        description: this.accessNotice,
        hint: '示例演示电脑无需登录即可查看完整的 Diff 与本轮改动。',
        actionLabel: '前往设备大厅',
        isDark: this.isDark,
        onAction: () => {
          this.openDeviceHall();
        }
      })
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

  @Builder
  private renderTurnOverviewError(): void {
    Scroll() {
      StatusPlaceholderCard({
        tone: 'error',
        title: this.turnOverviewError.title,
        description: this.turnOverviewError.description,
        diagnosticCode: this.turnOverviewError.diagnosticCode,
        actionLabel: '重试',
        isDark: this.isDark,
        fontScale: this.prefs.appFontScale,
        onAction: () => {
          void this.reloadOverview();
        }
      })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private renderGitUnavailableBody(): void {
    Scroll() {
      WsNoticeCard({
        badgeLabel: '非 Git 目录',
        badgeTone: 'neutral',
        title: '当前目录未初始化 Git 仓库',
        description: '该会话的工作目录不在 Git 仓库中，因此没有可审阅的提交改动。这不是连接故障。',
        hint: '切到「本轮改动」可查看本次会话产生的文件变更；浏览目录请用「文件」页签。',
        isDark: this.isDark
      })
    }
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .width('100%')
    .layoutWeight(1)
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      if (this.accessNotice.length > 0) {
        this.renderAccessNotice()
      } else if (this.sleeping) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'sleeping_504',
            title: '电脑休眠，Diff 暂不可用',
            description: '远端宿主返回 HTTP 504。已保留上一次的分支与 Hunk 解析结果，唤醒电脑后可重新拉取。',
            diagnosticCode: 'HTTP_504 / HOST_SLEEPING',
            actionLabel: '重新拉取',
            isDark: this.isDark,
            fontScale: this.prefs.appFontScale,
            onAction: () => {
              void this.reloadOverview();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      } else if (this.errorText.length > 0) {
        Scroll() {
          StatusPlaceholderCard({
            tone: 'error',
            title: this.errorTitle.length > 0 ? this.errorTitle : 'Git 状态读取失败',
            description: this.errorText,
            diagnosticCode: this.errorDiag,
            actionLabel: '重试',
            isDark: this.isDark,
            fontScale: this.prefs.appFontScale,
            onAction: () => {
              void this.reloadOverview();
            }
          })
        }
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
        .width('100%')
        .layoutWeight(1)
      } else if (this.splitMode) {
        this.renderBranchStrip()
        if (this.hasTurnOverviewError()) {
          this.renderTurnOverviewError()
        } else if (this.gitUnavailable && this.sourceMode === 'git') {
          this.renderGitUnavailableBody()
        } else {
          Row({ space: KimiSpacing.SM }) {
            Column() {
              this.renderFileList()
            }
            .height('100%')

            Column() {
              this.renderDiffBody()
            }
            .layoutWeight(1)
            .height('100%')
          }
          .width('100%')
          .layoutWeight(1)
          .alignItems(VerticalAlign.Top)
        }
      } else {
        this.renderBranchStrip()
        if (this.hasTurnOverviewError()) {
          this.renderTurnOverviewError()
        } else if (this.gitUnavailable && this.sourceMode === 'git') {
          this.renderGitUnavailableBody()
        } else if (!this.hasActiveDiffPreview()) {
          Column() {
            this.renderFileList()
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ bottom: this.isSheetMode ? 0 : this.bottomReserveVp })
        } else {
          this.renderFileList()
          Column() {
            this.renderDiffBody()
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ bottom: this.isSheetMode ? 0 : this.bottomReserveVp })
        }
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

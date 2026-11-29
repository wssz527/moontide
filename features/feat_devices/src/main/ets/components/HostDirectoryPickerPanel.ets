import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { HostBrowseEntry } from '@kimi/core_network';

interface PathBreadcrumb {
  label: string;
  path: string;
  separator: string;
  isLast: boolean;
}

interface QuickRootChip {
  label: string;
  path: string;
  isHome: boolean;
}

function isWindowsDrivePath(raw: string): boolean {
  if (raw.length < 2) {
    return false;
  }
  const drive: string = raw.charAt(0);
  const isLetter: boolean = (drive >= 'A' && drive <= 'Z') || (drive >= 'a' && drive <= 'z');
  return isLetter && raw.charAt(1) === ':';
}

function normalizeTrimmedPath(raw: string): string {
  const trimmed: string = raw.trim();
  if (trimmed.length <= 1) {
    return trimmed;
  }
  if (isWindowsDrivePath(trimmed) && trimmed.length === 3 && (trimmed.charAt(2) === '\\' || trimmed.charAt(2) === '/')) {
    return trimmed;
  }
  return trimmed.replace(/[\\/]+$/, '');
}

function parsePathBreadcrumbs(rawPath: string): PathBreadcrumb[] {
  const trimmed: string = rawPath.trim();
  if (trimmed.length === 0) {
    return [];
  }
  const crumbs: PathBreadcrumb[] = [];
  if (isWindowsDrivePath(trimmed)) {
    const sep: string = trimmed.indexOf('\\') >= 0 ? '\\' : '/';
    const driveRoot: string = `${trimmed.slice(0, 2)}${sep}`;
    const rest: string = trimmed.slice(2).replace(/^[\\/]+|[\\/]+$/g, '');
    crumbs.push({ label: driveRoot, path: driveRoot, separator: '', isLast: false });
    if (rest.length > 0) {
      const parts: string[] = rest.split(/[\\/]+/);
      let acc: string = trimmed.slice(0, 2);
      for (let i: number = 0; i < parts.length; i++) {
        const segment: string = parts[i];
        if (segment.length === 0) {
          continue;
        }
        acc = `${acc}${sep}${segment}`;
        crumbs.push({
          label: segment,
          path: acc,
          separator: crumbs.length > 1 ? sep : '',
          isLast: false
        });
      }
    }
  } else {
    const isAbsolutePosix: boolean = trimmed.startsWith('/');
    const cleaned: string = trimmed.replace(/^\/+|\/+$/g, '');
    if (isAbsolutePosix) {
      crumbs.push({ label: '/', path: '/', separator: '', isLast: false });
    }
    if (cleaned.length > 0) {
      const parts: string[] = cleaned.split(/\/+/);
      let acc: string = '';
      for (let i: number = 0; i < parts.length; i++) {
        const segment: string = parts[i];
        if (segment.length === 0) {
          continue;
        }
        acc = isAbsolutePosix ? `${acc}/${segment}` : (acc.length === 0 ? segment : `${acc}/${segment}`);
        const needSep: boolean = crumbs.length > 0 && !(isAbsolutePosix && crumbs.length === 1);
        crumbs.push({
          label: segment,
          path: acc,
          separator: needSep ? '/' : '',
          isLast: false
        });
      }
    }
  }
  if (crumbs.length > 0) {
    crumbs[crumbs.length - 1].isLast = true;
  }
  return crumbs;
}

function shortDirectoryLabel(rawPath: string): string {
  const normalized: string = normalizeTrimmedPath(rawPath);
  if (normalized.length === 0 || normalized === '/') {
    return '/';
  }
  const parts: string[] = normalized.split(/[\\/]+/);
  for (let i: number = parts.length - 1; i >= 0; i--) {
    if (parts[i].length > 0) {
      return parts[i];
    }
  }
  return normalized;
}

@ComponentV2
export struct HostDirectoryPickerPanel {
  @Param hostLabel: string = '';
  @Param currentPath: string = '';
  @Param parentPath: string = '';
  @Param homePath: string = '';
  @Param recentRoots: string[] = [];
  @Param entries: HostBrowseEntry[] = [];
  @Param loading: boolean = false;
  @Param creatingFolder: boolean = false;
  @Param errorMessage: string = '';
  @Param registerAsWorkspace: boolean = true;
  @Param alreadyRegisteredWorkspace: boolean = false;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param maxPanelHeightVp: number = 580;
  @Param maxContentHeightVp: number = 260;
  @Param onBack?: () => void = undefined;
  @Param onNavigate?: (path: string) => void = undefined;
  @Param onCreateFolder?: (folderName: string) => void = undefined;
  @Param onToggleRegisterWorkspace?: (checked: boolean) => void = undefined;
  @Param onConfirmDirectory?: (path: string, registerAsWorkspace: boolean) => void = undefined;

  @Local private newFolderBarOpen: boolean = false;
  @Local private newFolderName: string = '';
  @Local private newFolderError: string = '';
  @Local private pathEditorOpen: boolean = false;
  @Local private manualPathInput: string = '';
  @Local private searchQuery: string = '';
  @Local private filteredDirectories: HostBrowseEntry[] = [];

  private awaitingFolderCreateResult: boolean = false;

  aboutToAppear(): void {
    this.syncFilteredDirectories();
  }

  @Monitor('entries')
  onEntriesChanged(): void {
    this.syncFilteredDirectories();
  }

  @Monitor('creatingFolder')
  onCreatingFolderChanged(): void {
    if (!this.creatingFolder && this.awaitingFolderCreateResult) {
      this.awaitingFolderCreateResult = false;
      if (this.errorMessage.length === 0) {
        this.newFolderName = '';
        this.newFolderError = '';
        this.newFolderBarOpen = false;
      }
    }
  }

  @Monitor('currentPath')
  onCurrentPathChanged(): void {
    if (this.pathEditorOpen) {
      this.pathEditorOpen = false;
    }
    if (this.awaitingFolderCreateResult && this.errorMessage.length === 0) {
      this.awaitingFolderCreateResult = false;
      this.newFolderName = '';
      this.newFolderError = '';
      this.newFolderBarOpen = false;
      try {
        this.getUIContext().getFocusController().clearFocus();
      } catch (_err) {
      }
    }
    this.manualPathInput = this.currentPath;
    if (this.searchQuery.length > 0) {
      this.searchQuery = '';
      this.syncFilteredDirectories();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private directoryEntries(): HostBrowseEntry[] {
    const dirs: HostBrowseEntry[] = [];
    for (let i: number = 0; i < this.entries.length; i++) {
      if (this.entries[i].isDir) {
        dirs.push(this.entries[i]);
      }
    }
    return dirs;
  }

  private syncFilteredDirectories(): void {
    const dirs: HostBrowseEntry[] = this.directoryEntries();
    const q: string = this.searchQuery.trim().toLowerCase();
    if (q.length === 0) {
      this.filteredDirectories = dirs;
      return;
    }
    const matched: HostBrowseEntry[] = [];
    for (let i: number = 0; i < dirs.length; i++) {
      const entry: HostBrowseEntry = dirs[i];
      const hay: string = `${entry.name} ${entry.path}`.toLowerCase();
      if (hay.indexOf(q) >= 0) {
        matched.push(entry);
      }
    }
    this.filteredDirectories = matched;
  }

  private directoryListHeightVp(): number {
    const estimated: number = Math.max(140, this.filteredDirectories.length * (KimiRowHeight.REGULAR + 4));
    return Math.min(this.maxContentHeightVp, estimated);
  }

  private quickRootChips(): QuickRootChip[] {
    const chips: QuickRootChip[] = [];
    const seen: string[] = [];
    const trimmedHome: string = normalizeTrimmedPath(this.homePath);
    if (trimmedHome.length > 0) {
      chips.push({ label: '~ 主目录', path: this.homePath.trim(), isHome: true });
      seen.push(trimmedHome);
    }
    for (let i: number = 0; i < this.recentRoots.length; i++) {
      const raw: string = this.recentRoots[i].trim();
      const normalized: string = normalizeTrimmedPath(raw);
      if (normalized.length === 0 || seen.indexOf(normalized) >= 0) {
        continue;
      }
      seen.push(normalized);
      chips.push({ label: shortDirectoryLabel(raw), path: raw, isHome: false });
    }
    return chips;
  }

  private isSamePath(a: string, b: string): boolean {
    const na: string = normalizeTrimmedPath(a);
    const nb: string = normalizeTrimmedPath(b);
    return na.length > 0 && na === nb;
  }

  private canGoParent(): boolean {
    const trimmedParent: string = this.parentPath.trim();
    return trimmedParent.length > 0 && !this.isSamePath(trimmedParent, this.currentPath);
  }

  private canConfirm(): boolean {
    return this.currentPath.trim().length > 0 && !this.loading && !this.creatingFolder;
  }

  private navigateTo(targetPath: string): void {
    const trimmed: string = targetPath.trim();
    if (trimmed.length === 0 || this.loading) {
      return;
    }
    if (this.onNavigate !== undefined) {
      this.onNavigate(trimmed);
    }
  }

  private toggleNewFolderBar(): void {
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.newFolderBarOpen = !this.newFolderBarOpen;
      if (this.newFolderBarOpen) {
        this.pathEditorOpen = false;
        this.newFolderError = '';
      } else {
        this.newFolderName = '';
        this.newFolderError = '';
      }
    });
  }

  private submitNewFolder(): void {
    if (this.creatingFolder) {
      return;
    }
    const trimmed: string = this.newFolderName.trim();
    if (trimmed.length === 0) {
      this.newFolderError = '请输入文件夹名称';
      return;
    }
    if (trimmed === '.' || trimmed === '..' || trimmed.indexOf('/') >= 0 || trimmed.indexOf('\\') >= 0) {
      this.newFolderError = '名称不能包含路径分隔符或相对路径';
      return;
    }
    this.newFolderError = '';
    this.awaitingFolderCreateResult = true;
    if (this.onCreateFolder !== undefined) {
      this.onCreateFolder(trimmed);
    }
  }

  private openPathEditor(): void {
    this.manualPathInput = this.currentPath;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.pathEditorOpen = true;
      this.newFolderBarOpen = false;
    });
  }

  private submitManualPath(): void {
    const trimmed: string = this.manualPathInput.trim();
    if (trimmed.length === 0) {
      return;
    }
    this.pathEditorOpen = false;
    this.navigateTo(trimmed);
  }

  private retryCurrentDirectory(): void {
    const fallback: string = this.currentPath.trim().length > 0 ? this.currentPath : this.homePath;
    if (fallback.trim().length > 0 && this.onNavigate !== undefined) {
      this.onNavigate(fallback.trim());
    }
  }

  @Builder
  private renderHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(18)
          .fontColor([this.palette().textPrimary])
      }
      .width(36)
      .height(36)
      .backgroundColor(Color.Transparent)
      .accessibilityText('返回新建会话')
      .onClick(() => {
        if (this.onBack !== undefined) {
          this.onBack();
        }
      })

      Column({ space: 2 }) {
        Text('选择电脑文件夹')
          .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.fontScale))
          .lineHeight(scaleLineHeight(21, this.fontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.hostLabel.length > 0 ? this.hostLabel : '当前远程主机')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(15, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(12)
          .fontColor([this.newFolderBarOpen ? this.palette().accentBlue : this.palette().textPrimary])
        Text('新建文件夹')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.newFolderBarOpen ? this.palette().accentBlue : this.palette().textPrimary)
      }
      .constraintSize({ minHeight: 34 })
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.newFolderBarOpen ? this.palette().accentBlueSoft : this.palette().surfaceSubtle)
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
      .enabled(!this.creatingFolder)
      .opacity(this.creatingFolder ? 0.5 : 1)
      .onClick(() => {
        this.toggleNewFolderBar();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderNewFolderBar(): void {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        TextInput({ text: this.newFolderName, placeholder: '输入新文件夹名称' })
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.fontScale) })
          .backgroundColor(this.palette().surfaceCard)
          .borderRadius(KimiRadius.XS)
          .border({ width: 1, color: this.palette().borderHairline })
          .constraintSize({ minHeight: 38 })
          .layoutWeight(1)
          .maxLength(96)
          .enterKeyType(EnterKeyType.Done)
          .onChange((value: string) => {
            this.newFolderName = value;
            if (this.newFolderError.length > 0) {
              this.newFolderError = '';
            }
          })
          .onSubmit(() => {
            this.submitNewFolder();
          })

        Button(this.creatingFolder ? '创建中…' : '创建')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 38 })
          .padding({ left: 14, right: 14 })
          .enabled(!this.creatingFolder && this.newFolderName.trim().length > 0)
          .opacity(this.creatingFolder || this.newFolderName.trim().length === 0 ? 0.45 : 1)
          .onClick(() => {
            this.submitNewFolder();
          })

        Button('取消')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .backgroundColor(this.palette().surfaceCard)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 38 })
          .padding({ left: 12, right: 12 })
          .enabled(!this.creatingFolder)
          .onClick(() => {
            this.toggleNewFolderBar();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.newFolderError.length > 0) {
        Text(this.newFolderError)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontColor(this.palette().dangerRed)
          .width('100%')
      }
    }
    .width('100%')
    .padding(KimiSpacing.XS)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderQuickRootsRow(): void {
    if (this.quickRootChips().length > 0) {
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.quickRootChips(), (chip: QuickRootChip) => {
            Text(chip.label)
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
              .lineHeight(scaleChromeLineHeight(15, this.fontScale))
              .fontWeight(this.isSamePath(chip.path, this.currentPath) ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.isSamePath(chip.path, this.currentPath)
                ? this.palette().accentBlue
                : this.palette().textSecondary)
              .maxLines(1)
              .constraintSize({ minHeight: 30 })
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.isSamePath(chip.path, this.currentPath)
                ? this.palette().accentBlueSoft
                : this.palette().surfaceSubtle)
              .onClick(() => {
                this.navigateTo(chip.path);
              })
          }, (chip: QuickRootChip) => `quick-${chip.path}-${this.isSamePath(chip.path, this.currentPath) ? 's' : 'u'}`)
        }
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  private renderBreadcrumbBar(): void {
    if (this.pathEditorOpen) {
      Row({ space: KimiSpacing.XS }) {
        TextInput({ text: this.manualPathInput, placeholder: '输入绝对路径，例如 /Users/name/project' })
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .placeholderFont({ size: scaleFontSize(KimiTypography.MICRO, this.fontScale) })
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.XS)
          .border({ width: 1, color: this.palette().borderHairline })
          .constraintSize({ minHeight: 38 })
          .layoutWeight(1)
          .enterKeyType(EnterKeyType.Go)
          .onChange((value: string) => {
            this.manualPathInput = value;
          })
          .onSubmit(() => {
            this.submitManualPath();
          })

        Button('跳转')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 38 })
          .padding({ left: 12, right: 12 })
          .enabled(this.manualPathInput.trim().length > 0 && !this.loading)
          .opacity(this.manualPathInput.trim().length > 0 && !this.loading ? 1 : 0.45)
          .onClick(() => {
            this.submitManualPath();
          })

        Text('取消')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .padding({ left: 6, right: 6, top: 8, bottom: 8 })
          .onClick(() => {
            this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
              this.pathEditorOpen = false;
            });
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    } else {
      Row({ space: 6 }) {
        if (this.canGoParent()) {
          Row({ space: 2 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(11)
              .fontColor([this.palette().textSecondary])
            Text('上级')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
              .lineHeight(scaleChromeLineHeight(15, this.fontScale))
              .fontColor(this.palette().textSecondary)
          }
          .constraintSize({ minHeight: 30 })
          .padding({ left: 8, right: 8, top: 5, bottom: 5 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .onClick(() => {
            this.navigateTo(this.parentPath);
          })
        }

        Scroll() {
          Row({ space: 2 }) {
            if (this.currentPath.trim().length === 0) {
              Text('未定位路径')
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
                .fontColor(this.palette().textTertiary)
            } else {
              ForEach(parsePathBreadcrumbs(this.currentPath), (crumb: PathBreadcrumb, index: number) => {
                Row({ space: 2 }) {
                  if (crumb.separator.length > 0) {
                    Text(crumb.separator)
                      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                      .fontColor(this.palette().textTertiary)
                  }
                  Text(crumb.label)
                    .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                    .lineHeight(scaleChromeLineHeight(15, this.fontScale))
                    .fontWeight(crumb.isLast ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(crumb.isLast ? this.palette().textPrimary : this.palette().textSecondary)
                    .padding({ left: 4, right: 4, top: 4, bottom: 4 })
                    .borderRadius(KimiRadius.XS)
                    .onClick(() => {
                      if (!crumb.isLast) {
                        this.navigateTo(crumb.path);
                      }
                    })
                }
                .alignItems(VerticalAlign.Center)
              }, (crumb: PathBreadcrumb, index: number) => `crumb-${index}-${crumb.path}-${crumb.isLast ? 'l' : 'p'}`)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        Text('输入路径')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontColor(this.palette().accentLink)
          .padding({ left: 6, right: 4, top: 6, bottom: 6 })
          .flexShrink(0)
          .onClick(() => {
            this.openPathEditor();
          })
      }
      .width('100%')
      .constraintSize({ minHeight: 34 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private renderDirectorySearchBar(): void {
    Row({ space: KimiSpacing.XS }) {
      TextInput({ text: this.searchQuery, placeholder: '搜索当前目录子文件夹' })
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.fontScale) })
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadiusScale.SMALL)
        .constraintSize({ minHeight: 40 })
        .layoutWeight(1)
        .onChange((value: string): void => {
          this.searchQuery = value;
          this.syncFilteredDirectories();
        })

      if (this.searchQuery.length > 0) {
        Text('清除')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .fontColor(this.palette().accentLink)
          .padding({ left: 8, right: 8, top: 8, bottom: 8 })
          .onClick((): void => {
            this.searchQuery = '';
            this.syncFilteredDirectories();
          })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderDirectoryList(): void {
    Column({ space: 6 }) {
      if (this.errorMessage.length > 0) {
        Row({ space: KimiSpacing.XS }) {
          Text(this.errorMessage)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(16, this.fontScale))
            .fontColor(this.palette().dangerRed)
            .layoutWeight(1)
            .maxLines(3)

          Button('重试')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().dangerRed)
            .constraintSize({ minHeight: 32 })
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().surfaceCard)
            .flexShrink(0)
            .onClick(() => {
              this.retryCurrentDirectory();
            })
        }
        .width('100%')
        .padding(KimiSpacing.XS)
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().dangerRedSoft)
        .alignItems(VerticalAlign.Center)
      }

      if (this.loading) {
        Column({ space: KimiSpacing.XS }) {
          LoadingProgress()
            .width(22)
            .height(22)
            .color(this.palette().accentBlue)
          Text('正在读取远端目录…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(18, this.fontScale))
            .fontColor(this.palette().textSecondary)
        }
        .width('100%')
        .constraintSize({ minHeight: 140 })
        .padding({ top: KimiSpacing.XL, bottom: KimiSpacing.XL })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.filteredDirectories.length === 0) {
        if (this.errorMessage.length === 0) {
          Column({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(24)
              .fontColor([this.palette().textTertiary])
            Text(this.searchQuery.trim().length > 0
              ? '当前目录下没有匹配的文件夹'
              : '当前目录暂无子文件夹，可直接选择此目录或新建子文件夹')
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
              .lineHeight(scaleLineHeight(18, this.fontScale))
              .fontColor(this.palette().textSecondary)
              .textAlign(TextAlign.Center)
              .width('100%')
            if (this.searchQuery.trim().length > 0) {
              Text('清空搜索')
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                .fontColor(this.palette().accentLink)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .onClick((): void => {
                  this.searchQuery = '';
                  this.syncFilteredDirectories();
                })
            }
          }
          .width('100%')
          .constraintSize({ minHeight: 140 })
          .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: KimiSpacing.XL, bottom: KimiSpacing.XL })
          .borderRadius(KimiRadius.SM)
          .backgroundColor(this.palette().surfaceSubtle)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        }
      } else {
        List({ space: 4 }) {
          Repeat<HostBrowseEntry>(this.filteredDirectories)
            .each((item: RepeatItem<HostBrowseEntry>) => {
              ListItem() {
                Row({ space: KimiSpacing.XS }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(17)
                    .fontColor([this.palette().accentBlue])
                    .flexShrink(0)

                  Text(item.item.name)
                    .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
                    .lineHeight(scaleLineHeight(20, this.fontScale))
                    .fontColor(this.palette().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)

                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(13)
                    .fontColor([this.palette().textTertiary])
                    .flexShrink(0)
                }
                .width('100%')
                .constraintSize({ minHeight: KimiRowHeight.REGULAR })
                .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
                .borderRadius(KimiRadiusScale.SMALL)
                .alignItems(VerticalAlign.Center)
                .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
                .onClick(() => {
                  this.navigateTo(item.item.path);
                })
              }
              .width('100%')
            })
            .key((entry: HostBrowseEntry): string => `dir-${entry.path}`)
            .virtualScroll({ totalCount: this.filteredDirectories.length })
        }
        .width('100%')
        .height(this.directoryListHeightVp())
        .constraintSize({ minHeight: 140, maxHeight: this.maxContentHeightVp })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .cachedCount(8)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderBottomBar(): void {
    Column({ space: KimiSpacing.XS }) {
      Divider()
        .strokeWidth(0.5)
        .color(this.palette().borderHairline)

      Column({ space: 2 }) {
        Text('当前路径')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
        Text(this.currentPath.length > 0 ? this.currentPath : '尚未选择路径')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
          .lineHeight(scaleLineHeight(18, this.fontScale))
          .fontFamily('monospace')
          .fontColor(this.currentPath.length > 0 ? this.palette().textPrimary : this.palette().textTertiary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      if (this.alreadyRegisteredWorkspace) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(12)
            .fontColor([this.palette().successGreen])
          Text('已是侧栏工作区')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(KimiRadius.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.registerAsWorkspace) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(11)
                .fontColor([this.palette().accentOnPrimary])
            }
          }
          .width(18)
          .height(18)
          .borderRadius(5)
          .backgroundColor(this.registerAsWorkspace ? this.palette().accentPrimary : Color.Transparent)
          .border({
            width: 1.5,
            color: this.registerAsWorkspace ? this.palette().accentPrimary : this.palette().borderStrong
          })

          Text('同时添加到工作区列表')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(18, this.fontScale))
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (this.onToggleRegisterWorkspace !== undefined) {
            this.onToggleRegisterWorkspace(!this.registerAsWorkspace);
          }
        })
      }

      Button('使用当前目录')
        .fontSize(scaleChromeFontSize(KimiTypography.BODY, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().primaryOnBrand)
        .backgroundColor(this.palette().primaryBrand)
        .borderRadius(KimiRadius.PILL)
        .constraintSize({ minHeight: 42 })
        .width('100%')
        .enabled(this.canConfirm())
        .opacity(this.canConfirm() ? 1 : 0.45)
        .onClick(() => {
          if (this.canConfirm() && this.onConfirmDirectory !== undefined) {
            this.onConfirmDirectory(this.currentPath.trim(), this.registerAsWorkspace);
          }
        })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      this.renderHeader()

      if (this.newFolderBarOpen) {
        this.renderNewFolderBar()
      }

      this.renderQuickRootsRow()

      this.renderBreadcrumbBar()

      this.renderDirectorySearchBar()

      this.renderDirectoryList()

      this.renderBottomBar()
    }
    .width('100%')
    .constraintSize(this.maxPanelHeightVp > 0 ? { maxHeight: this.maxPanelHeightVp } : {})
    .padding(KimiSpacing.LG)
    .alignItems(HorizontalAlign.Start)
  }
}

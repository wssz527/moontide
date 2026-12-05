import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  AgentRuntimeState,
  FsEntry,
  FsListRequest,
  FsSearchHit,
  FsSearchRequest,
  GitFileStatus,
  GitStatusResponse,
  ModelSwitchConfirmRule,
  PermissionMode
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  ComputerFileTab,
  ModelGroupSection,
  ModelOptionEntry,
  PERMISSION_MODE_OPTIONS,
  PermissionModeOption,
  ThinkingEffortOption,
  buildModelSections,
  permissionModeLabel,
  providerDisplayName,
  resolveVisibleThinkingOptions,
  thinkingEffortLabel
} from '../../models/ChatComposerModels';

import { PhoneAttachmentSource } from './PhoneAttachmentPicker';

const MAX_VISIBLE_ENTRIES: number = 120;

export class ComputerFileEntry {
  readonly path: string;
  readonly name: string;
  readonly isDirectory: boolean;
  readonly gitStatus: string;

  constructor(path: string, name: string, isDirectory: boolean, gitStatus: string) {
    this.path = path;
    this.name = name;
    this.isDirectory = isDirectory;
    this.gitStatus = gitStatus;
  }
}

export function gitStatusLabel(status: string): string {
  if (status === 'added') {
    return 'A';
  }
  if (status === 'modified') {
    return 'M';
  }
  if (status === 'deleted') {
    return 'D';
  }
  if (status === 'renamed') {
    return 'R';
  }
  return '';
}

export function normalizeEntryList(items: FsEntry[]): ComputerFileEntry[] {
  const result: ComputerFileEntry[] = [];
  const limit: number = items.length < MAX_VISIBLE_ENTRIES ? items.length : MAX_VISIBLE_ENTRIES;
  for (let i = 0; i < limit; i++) {
    const entry: FsEntry = items[i];
    result.push(new ComputerFileEntry(
      entry.path,
      entry.name,
      entry.kind === 'directory' || entry.isDirectory === true,
      entry.gitStatus !== undefined ? entry.gitStatus : ''
    ));
  }
  return result;
}

export function mapSearchHits(items: FsSearchHit[]): ComputerFileEntry[] {
  const result: ComputerFileEntry[] = [];
  const limit: number = items.length < MAX_VISIBLE_ENTRIES ? items.length : MAX_VISIBLE_ENTRIES;
  for (let i = 0; i < limit; i++) {
    const hit: FsSearchHit = items[i];
    result.push(new ComputerFileEntry(
      hit.path,
      hit.name,
      hit.kind === 'directory',
      ''
    ));
  }
  return result;
}

export function mapGitEntries(status: GitStatusResponse): ComputerFileEntry[] {
  const result: ComputerFileEntry[] = [];
  const paths: string[] = Object.keys(status.entries);
  for (let i = 0; i < paths.length; i++) {
    const path: string = paths[i];
    const resolved: GitFileStatus = status.entries[path];
    if (resolved === 'ignored') {
      continue;
    }
    const segments: string[] = path.split('/');
    const name: string = segments.length > 0 ? segments[segments.length - 1] : path;
    result.push(new ComputerFileEntry(path, name, false, resolved));
  }
  result.sort((left: ComputerFileEntry, right: ComputerFileEntry) => left.path.localeCompare(right.path));
  return result;
}

export function tabLabel(tab: ComputerFileTab): string {
  if (tab === 'browse') {
    return '浏览目录';
  }
  if (tab === 'search') {
    return '搜索文件';
  }
  return '最近改动';
}

// Projects one directory level out of a flat tree: direct files plus synthesized child folders.
export function projectDirectoryLevel(all: ComputerFileEntry[], path: string): ComputerFileEntry[] {
  const prefix: string = path.length === 0 ? '' : `${path}/`;
  // First pass: explicit directory entries win, so a sibling file such as `commons/README.md`
  // is never mistaken for a folder on servers that return depth-1 listings.
  const explicitDirs: string[] = [];
  for (let i = 0; i < all.length; i++) {
    const entry: ComputerFileEntry = all[i];
    if (!entry.isDirectory) {
      continue;
    }
    if (prefix.length > 0 && entry.path.indexOf(prefix) !== 0) {
      continue;
    }
    const remainder: string = prefix.length === 0 ? entry.path : entry.path.substring(prefix.length);
    if (remainder.length === 0 || remainder.indexOf('/') >= 0) {
      continue;
    }
    if (explicitDirs.indexOf(remainder) < 0) {
      explicitDirs.push(remainder);
    }
  }
  const fileEntries: ComputerFileEntry[] = [];
  const childDirNames: string[] = [];
  for (let i = 0; i < all.length; i++) {
    const entry: ComputerFileEntry = all[i];
    if (prefix.length > 0 && entry.path.indexOf(prefix) !== 0) {
      continue;
    }
    const remainder: string = prefix.length === 0 ? entry.path : entry.path.substring(prefix.length);
    if (remainder.length === 0) {
      // The current directory itself is listed by the data source; it is not its own child.
      continue;
    }
    if (entry.isDirectory) {
      if (remainder.indexOf('/') < 0 && childDirNames.indexOf(remainder) < 0) {
        childDirNames.push(remainder);
      }
      continue;
    }
    const slash: number = remainder.indexOf('/');
    if (slash >= 0) {
      // Flat tree: a nested file path implies intermediate folders the server never listed.
      const childName: string = remainder.substring(0, slash);
      if (childName.length > 0 && explicitDirs.indexOf(childName) < 0 &&
        childDirNames.indexOf(childName) < 0) {
        childDirNames.push(childName);
      }
      continue;
    }
    fileEntries.push(entry);
  }
  const dirEntries: ComputerFileEntry[] = [];
  for (let i = 0; i < childDirNames.length; i++) {
    const childPath: string = prefix.length === 0 ? childDirNames[i] : `${prefix}${childDirNames[i]}`;
    dirEntries.push(new ComputerFileEntry(childPath, childDirNames[i], true, ''));
  }
  dirEntries.sort((left: ComputerFileEntry, right: ComputerFileEntry) => left.name.localeCompare(right.name));
  fileEntries.sort((left: ComputerFileEntry, right: ComputerFileEntry) => left.name.localeCompare(right.name));
  return dirEntries.concat(fileEntries);
}

export function buildBrowseRequest(path: string): FsListRequest {
  if (path.length > 0) {
    return { path: path, depth: 1, limit: MAX_VISIBLE_ENTRIES, includeGitStatus: true };
  }
  return { depth: 3, limit: MAX_VISIBLE_ENTRIES, includeGitStatus: true };
}

export function buildSearchRequest(query: string): FsSearchRequest {
  return { query: query, limit: MAX_VISIBLE_ENTRIES };
}

@ComponentV2
export struct ComputerFileBrowserPanel {
  @Require @Param entries: ComputerFileEntry[];
  @Require @Param selectedPaths: string[];
  @Param isDark: boolean = false;
  @Param loading: boolean = false;
  @Param activeTab: ComputerFileTab = 'recent';
  @Param breadcrumb: string = '';
  @Param searchQuery: string = '';
  @Param gitSummary: string = '';
  @Param busy: boolean = false;
  @Param onTabChange?: (tab: ComputerFileTab) => void = undefined;
  @Param onToggleEntry?: (entry: ComputerFileEntry) => void = undefined;
  @Param onNavigate?: (path: string) => void = undefined;
  @Param onBreadcrumbTo?: (path: string) => void = undefined;
  @Param onSearchChange?: (query: string) => void = undefined;
  @Param onConfirm?: () => void = undefined;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private isSelected(path: string): boolean {
    return this.selectedPaths.indexOf(path) >= 0;
  }

  private breadcrumbSegments(): string[] {
    if (this.breadcrumb.length === 0) {
      return [];
    }
    return this.breadcrumb.split('/').filter((segment: string) => segment.length > 0);
  }

  @Builder
  private renderTab(tab: ComputerFileTab): void {
    Text(tabLabel(tab))
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(this.activeTab === tab ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.activeTab === tab ? this.palette().textPrimary : this.palette().textTertiary)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(this.activeTab === tab ? this.palette().surfaceSubtle : Color.Transparent)
      .animation({ curve: MotionCurves.springMicro() })
      .onClick(() => {
        if (this.onTabChange !== undefined) {
          this.onTabChange(tab);
        }
      })
  }

  @Builder
  private renderBreadcrumb(): void {
    Row({ space: 4 }) {
      Text('工作区')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.breadcrumb.length === 0 ? this.palette().textPrimary : this.palette().textSecondary)
        .padding({ left: 6, right: 6, top: 3, bottom: 3 })
        .onClick(() => {
          if (this.onBreadcrumbTo !== undefined) {
            this.onBreadcrumbTo('');
          }
        })
      ForEach(this.breadcrumbSegments(), (segment: string, index: number) => {
        Text('/')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        Text(segment)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(index === this.breadcrumbSegments().length - 1
            ? this.palette().textPrimary
            : this.palette().textSecondary)
          .maxLines(1)
          .padding({ left: 4, right: 4, top: 3, bottom: 3 })
          .onClick(() => {
            if (this.onBreadcrumbTo !== undefined) {
              const segments: string[] = this.breadcrumbSegments();
              const target: string[] = [];
              for (let i = 0; i <= index; i++) {
                target.push(segments[i]);
              }
              this.onBreadcrumbTo(target.join('/'));
            }
          })
      }, (segment: string, index: number) => `crumb-${index}-${segment}`)
      Blank()
    }
    .width('100%')
    .padding({ bottom: 2 })
  }

  @Builder
  private renderEntry(entry: ComputerFileEntry): void {
    Row({ space: 8 }) {
      if (entry.isDirectory) {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(15)
          .fontColor([this.palette().textTertiary])
      } else {
        Stack({ alignContent: Alignment.Center }) {
          if (this.isSelected(entry.path)) {
            Row()
              .width(8)
              .height(8)
              .borderRadius(2)
              .backgroundColor(this.palette().selectionIndicator)
          }
        }
        .width(16)
        .height(16)
        .borderRadius(5)
        .border({
          width: 1.5,
          color: this.isSelected(entry.path) ? this.palette().selectionIndicator : this.palette().borderStrong
        })
        .backgroundColor(this.isSelected(entry.path) ? this.palette().selectionFill : Color.Transparent)
      }

      Column({ space: 1 }) {
        Text(entry.name)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (entry.isDirectory) {
          Text(entry.path)
            .fontSize(scaleFontSize(10, this.prefs.appFontScale, 13))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .ellipsisMode(EllipsisMode.CENTER)
            .width('100%')
        } else if (entry.gitStatus.length > 0) {
          Text(`${gitStatusLabel(entry.gitStatus)} · ${entry.path}`)
            .fontSize(scaleFontSize(10, this.prefs.appFontScale, 13))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .ellipsisMode(EllipsisMode.CENTER)
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (entry.isDirectory) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([this.palette().textTertiary])
      }
    }
    .width('100%')
    .padding({ left: 8, right: 8, top: 7, bottom: 7 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, entry.isDirectory || !this.isSelected(entry.path)
      ? TRANSPARENT_FILL
      : this.palette().selectionFill))
    .onClick(() => {
      if (entry.isDirectory) {
        if (this.onNavigate !== undefined) {
          this.onNavigate(entry.path);
        }
        return;
      }
      if (this.onToggleEntry !== undefined) {
        this.onToggleEntry(entry);
      }
    })
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(12)
            .fontColor([this.palette().textSecondary])
          Text('返回')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .padding({ right: 6, top: 6, bottom: 6 })
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (this.onBack !== undefined) {
            this.onBack();
          }
        })
        Blank()
        Text(this.selectedPaths.length > 0 ? `已选 ${this.selectedPaths.length}` : '可多选')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.selectedPaths.length > 0 ? this.palette().textPrimary : this.palette().textTertiary)
      }
      .width('100%')

      Text('选择电脑文件')
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      Row({ space: 4 }) {
        this.renderTab('recent')
        this.renderTab('browse')
        this.renderTab('search')
        Blank()
        if (this.gitSummary.length > 0) {
          Text(this.gitSummary)
            .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 132 })
        }
      }
      .width('100%')

      if (this.activeTab === 'browse') {
        this.renderBreadcrumb()
      }

      if (this.activeTab === 'search') {
        Search({ value: this.searchQuery, placeholder: '输入文件名或路径关键词' })
          .width('100%')
          .constraintSize({ minHeight: 38 })
          .textFont({ size: scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale) })
          .placeholderFont({ size: scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale) })
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.XS)
          .onChange((value: string) => {
            if (this.onSearchChange !== undefined) {
              this.onSearchChange(value);
            }
          })
      }

      if (this.loading) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(this.palette().textSecondary)
          Text('正在读取远端工作区…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: KimiSpacing.LG, bottom: KimiSpacing.LG })
      } else if (this.entries.length === 0) {
        Text(this.activeTab === 'search' ? '没有匹配的文件' : '当前目录无可引用文件')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding({ top: KimiSpacing.LG, bottom: KimiSpacing.LG })
          .textAlign(TextAlign.Center)
      } else {
        List({ space: 2 }) {
          ForEach(this.entries, (entry: ComputerFileEntry) => {
            ListItem() {
              this.renderEntry(entry)
            }
          }, (entry: ComputerFileEntry) => `cf-${entry.path}`)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .cachedCount(8)
      }

      Row({ space: KimiSpacing.XS }) {
        Text(this.selectedPaths.length > 0
          ? `已选 ${this.selectedPaths.length} 个文件 · 添加引用`
          : '请选择要引用的文件')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(this.selectedPaths.length > 0 ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.selectedPaths.length > 0 ? this.palette().primaryOnBrand : this.palette().textTertiary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.selectedPaths.length > 0
            ? this.palette().primaryBrand
            : this.palette().surfaceSubtle)
          .opacity(this.selectedPaths.length > 0 && !this.busy ? 1 : 0.6)
          .enabled(this.selectedPaths.length > 0 && !this.busy)
          .onClick(() => {
            if (this.onConfirm !== undefined) {
              this.onConfirm();
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding(KimiSpacing.MD)
    .alignItems(HorizontalAlign.Start)
  }
}

@ComponentV2
export struct PhoneUploadPanel {
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param status: string = '';
  @Param onPick?: (source: PhoneAttachmentSource) => void = undefined;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Builder
  private renderSource(source: PhoneAttachmentSource, label: string, icon: Resource): void {
    Button({ type: ButtonType.Normal }) {
      Row({ space: KimiSpacing.SM }) {
        SymbolGlyph(icon)
          .fontSize(18)
          .fontColor([this.palette().textSecondary])
        Text(label)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ minHeight: 48 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
    .enabled(!this.busy)
    .onClick(() => {
      this.onPick?.(source);
    })
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(12)
          .fontColor([this.palette().textSecondary])
        Text('返回')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
      }
      .padding({ right: 6, top: 6, bottom: 6 })
      .constraintSize({ minHeight: 36 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        this.onBack?.();
      })

      Text('上传手机文件 / 图片')
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      this.renderSource('album', '相册图片 / 视频', $r('sys.symbol.picture'))
      this.renderSource('document', '手机本地文件', $r('sys.symbol.doc_plaintext'))

      if (this.status.length > 0) {
        Row({ space: KimiSpacing.XS }) {
          if (this.busy) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(this.palette().textSecondary)
          }
          Text(this.status)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.busy ? this.palette().textSecondary : this.palette().dangerRed)
            .layoutWeight(1)
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
  }
}

@ComponentV2
export struct ComposerPanelStatus {
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param message: string = '';

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private tone(): string {
    const palette: KimiColorPalette = getKimiPalette(this.isDark);
    if (this.busy) {
      return palette.textSecondary;
    }
    return this.message.includes('失败') || this.message.includes('不可') ? palette.dangerRed : palette.successGreen;
  }

  build() {
    Row({ space: 4 }) {
      if (this.busy) {
        LoadingProgress()
          .size({ width: 11, height: 11 })
          .color(this.tone())
      }
      Text(this.message)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.tone())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .justifyContent(FlexAlign.End)
  }
}

// A picker can list a dozen models across several providers. Building every row the moment the model
// section expands was a measurable freeze, so the first screenful is built eagerly and the rest only
// after an explicit tap.
const MODEL_PREVIEW_COUNT: number = 10;
const TRANSPARENT_FILL: string = '#00000000';

// One model row. It is its own component so a selection, favorite or busy change reaches the row
// through @Param instead of forcing the enclosing group to be rebuilt for a new key.
@ComponentV2
struct ModelRowView {
  @Require @Param model: ModelOptionEntry;
  @Param selected: boolean = false;
  @Param favorite: boolean = false;
  @Param rowBusy: boolean = false;
  @Param dimmed: boolean = false;
  @Param isDark: boolean = false;
  @Param onPickModel?: (modelId: string) => void = undefined;
  @Param onToggleFavorite?: (modelId: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private rowFill(): string {
    return this.selected ? this.palette().selectionFill : TRANSPARENT_FILL;
  }

  build() {
    Row({ space: 6 }) {
      Column({ space: 2 }) {
        Text(this.model.displayName)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(`${providerDisplayName(this.model.provider)} · 上下文 ${this.model.contextLabel}`)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row() {
        SymbolGlyph(this.favorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
          .fontSize(14)
          .fontColor([this.favorite ? this.palette().textPrimary : this.palette().textTertiary])
      }
      .width(30)
      .height(30)
      .justifyContent(FlexAlign.Center)
      .borderRadius(15)
      .accessibilityText(this.favorite
        ? `取消收藏 ${this.model.displayName}`
        : `收藏 ${this.model.displayName}`)
      .onClick(() => {
        if (this.onToggleFavorite !== undefined) {
          this.onToggleFavorite(this.model.modelId);
        }
      })

      if (this.rowBusy) {
        LoadingProgress()
          .width(14)
          .height(14)
          .color(this.palette().textSecondary)
      } else if (this.selected) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(14)
          .fontColor([this.palette().selectionIndicator])
      }
    }
    .width('100%')
    .padding({ left: 10, right: 6, top: 7, bottom: 7 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.rowFill()))
    .opacity(this.dimmed ? 0.55 : 1)
    .enabled(!this.dimmed)
    .onClick(() => {
      if (this.onPickModel !== undefined) {
        this.onPickModel(this.model.modelId);
      }
    })
  }
}

// One provider block. The key carries the group's row count and total, so a search or a favorite
// change rebuilds the block whose content actually changed; the rows inside keep per-model keys.
@ComponentV2
struct ModelGroupBlock {
  @Require @Param section: ModelGroupSection;
  @Param selectedId: string = '';
  @Param pendingModelId: string = '';
  @Param favoriteIds: string[] = [];
  @Param busyKey: string = '';
  @Param isDark: boolean = false;
  @Param onPickModel?: (modelId: string) => void = undefined;
  @Param onToggleFavorite?: (modelId: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 2 }) {
      Row({ space: 4 }) {
        if (this.section.isFavorites) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(9)
            .fontColor([this.palette().textTertiary])
        }
        Text(this.section.title)
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .maxLines(1)
        Blank()
        Text(this.section.models.length === this.section.totalCount
          ? `${this.section.totalCount}`
          : `${this.section.models.length}/${this.section.totalCount}`)
          .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 3, bottom: 1 })

      Repeat<ModelOptionEntry>(this.section.models)
        .each((repeatItem: RepeatItem<ModelOptionEntry>) => {
          ModelRowView({
            model: repeatItem.item,
            selected: repeatItem.item.modelId === this.selectedId,
            favorite: this.favoriteIds.indexOf(repeatItem.item.modelId) >= 0,
            rowBusy: this.busyKey === 'model' && this.pendingModelId === repeatItem.item.modelId,
            dimmed: this.busyKey.length > 0 &&
              !(this.busyKey === 'model' && this.pendingModelId === repeatItem.item.modelId),
            isDark: this.isDark,
            onPickModel: (modelId: string) => {
              if (this.onPickModel !== undefined) {
                this.onPickModel(modelId);
              }
            },
            onToggleFavorite: (modelId: string) => {
              if (this.onToggleFavorite !== undefined) {
                this.onToggleFavorite(modelId);
              }
            }
          })
        })
        .key((item: ModelOptionEntry, index: number) => `picker-model-${item.modelId}`)
    }
    .width('100%')
  }
}

// Shared model chooser: search, local favorites first, then one block per provider.
@ComponentV2
export struct ModelPickerList {
  @Require @Param models: ModelOptionEntry[];
  @Param currentModelId: string = '';
  @Param favoriteIds: string[] = [];
  @Param busyKey: string = '';
  @Param pendingModelId: string = '';
  @Param isDark: boolean = false;
  @Param onPickModel?: (modelId: string) => void = undefined;
  @Param onToggleFavorite?: (modelId: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private query: string = '';
  @Local private showAll: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  @Computed
  get computedSections(): ModelGroupSection[] {
    return buildModelSections(this.models, this.favoriteIds, this.query);
  }

  private sections(): ModelGroupSection[] {
    return this.computedSections;
  }

  private activeModelId(): string {
    return this.pendingModelId.length > 0 ? this.pendingModelId : this.currentModelId;
  }

  // Whole groups fill the budget in order; the group that does not fit is sliced and reports the real
  // total in its header, so the count never lies about what is hidden.
  private previewWithin(budget: number): ModelGroupSection[] {
    const sections: ModelGroupSection[] = this.computedSections;
    const picked: ModelGroupSection[] = [];
    let left: number = budget;
    for (let i: number = 0; i < sections.length && left > 0; i++) {
      const section: ModelGroupSection = sections[i];
      if (section.models.length <= left) {
        picked.push(section);
        left -= section.models.length;
        continue;
      }
      picked.push(new ModelGroupSection(section.key, section.title, section.isFavorites,
        section.models.slice(0, left), section.models.length));
      left = 0;
    }
    return picked;
  }

  private favoritesSection(sections: ModelGroupSection[]): ModelGroupSection | undefined {
    for (let i: number = 0; i < sections.length; i++) {
      if (sections[i].isFavorites) {
        return sections[i];
      }
    }
    return undefined;
  }

  // A window of at most `budget` rows around the active model: the selected row stays visible without
  // letting one large provider blow the first-render budget.
  private selectedWindow(section: ModelGroupSection, selectedId: string, budget: number): ModelGroupSection {
    const models: ModelOptionEntry[] = section.models;
    const rows: number = Math.min(budget, models.length);
    const centered: number = this.indexOfModel(models, selectedId) - Math.floor((rows - 1) / 2);
    let start: number = centered < 0 ? 0 : centered;
    const maxStart: number = models.length - rows;
    if (start > maxStart) {
      start = maxStart;
    }
    return new ModelGroupSection(section.key, section.title, section.isFavorites,
      models.slice(start, start + rows), models.length);
  }

  // The favorites block keeps the first slot (M2 behavior); when the active model sits outside the
  // natural preview, one row of the budget is reserved for a window around it so the picker still
  // shows what is selected.
  @Computed
  get computedVisibleSections(): ModelGroupSection[] {
    const sections: ModelGroupSection[] = this.computedSections;
    if (this.showAll) {
      return sections;
    }
    const selectedId: string = this.activeModelId();
    const natural: ModelGroupSection[] = this.previewWithin(MODEL_PREVIEW_COUNT);
    if (selectedId.length === 0 || this.indexOfSection(natural, selectedId) >= 0) {
      return natural;
    }
    const owner: number = this.indexOfSection(sections, selectedId);
    if (owner < 0) {
      return natural;
    }
    const result: ModelGroupSection[] = [];
    let left: number = MODEL_PREVIEW_COUNT;
    const favorites: ModelGroupSection | undefined = this.favoritesSection(sections);
    if (favorites !== undefined && left > 1) {
      const take: number = Math.min(favorites.models.length, left - 1);
      result.push(take === favorites.models.length
        ? favorites
        : new ModelGroupSection(favorites.key, favorites.title, true, favorites.models.slice(0, take),
          favorites.models.length));
      left -= take;
    }
    const window: ModelGroupSection = this.selectedWindow(sections[owner], selectedId, left);
    result.push(window);
    left -= window.models.length;
    for (let i: number = 0; i < sections.length && left > 0; i++) {
      const section: ModelGroupSection = sections[i];
      if (i === owner || section.isFavorites) {
        continue;
      }
      if (section.models.length <= left) {
        result.push(section);
        left -= section.models.length;
        continue;
      }
      result.push(new ModelGroupSection(section.key, section.title, section.isFavorites,
        section.models.slice(0, left), section.models.length));
      left = 0;
    }
    return result;
  }

  private visibleSections(): ModelGroupSection[] {
    return this.computedVisibleSections;
  }

  private indexOfModel(models: ModelOptionEntry[], modelId: string): number {
    for (let i: number = 0; i < models.length; i++) {
      if (models[i].modelId === modelId) {
        return i;
      }
    }
    return -1;
  }

  private indexOfSection(sections: ModelGroupSection[], modelId: string): number {
    for (let i: number = 0; i < sections.length; i++) {
      if (this.indexOfModel(sections[i].models, modelId) >= 0) {
        return i;
      }
    }
    return -1;
  }

  private totalModelCount(): number {
    const all: ModelGroupSection[] = this.sections();
    let total: number = 0;
    for (let i: number = 0; i < all.length; i++) {
      total += all[i].models.length;
    }
    return total;
  }

  private hiddenModelCount(): number {
    const shown: ModelGroupSection[] = this.visibleSections();
    let visible: number = 0;
    for (let i: number = 0; i < shown.length; i++) {
      visible += shown[i].models.length;
    }
    return this.totalModelCount() - visible;
  }

  build() {
    Column({ space: 4 }) {
      Search({ value: this.query, placeholder: '搜索模型名、ID 或供应商' })
        .width('100%')
        .constraintSize({ minHeight: 34 })
        .textFont({ size: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale) })
        .placeholderFont({ size: scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale) })
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadiusScale.SMALL)
        .onChange((value: string) => {
          this.query = value;
          this.showAll = false;
        })

      if (this.models.length === 0) {
        Text('暂无可选模型')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 10 })
      } else if (this.sections().length === 0) {
        Text('没有匹配的模型')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 10 })
      } else {
        Column({ space: 4 }) {
          Repeat<ModelGroupSection>(this.visibleSections())
            .each((repeatItem: RepeatItem<ModelGroupSection>) => {
              ModelGroupBlock({
                section: repeatItem.item,
                selectedId: this.activeModelId(),
                pendingModelId: this.pendingModelId,
                favoriteIds: this.favoriteIds,
                busyKey: this.busyKey,
                isDark: this.isDark,
                onPickModel: (modelId: string) => {
                  if (this.onPickModel !== undefined) {
                    this.onPickModel(modelId);
                  }
                },
                onToggleFavorite: (modelId: string) => {
                  if (this.onToggleFavorite !== undefined) {
                    this.onToggleFavorite(modelId);
                  }
                }
              })
            })
            .key((item: ModelGroupSection, index: number) =>
              `picker-group-${item.key}:${item.models.length}:${item.totalCount}`)

          if (this.hiddenModelCount() > 0) {
            Row() {
              Text(`展开全部 ${this.totalModelCount()} 个模型`)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .attributeModifier(new RowPressFeedback(this.isDark))
            .onClick(() => {
              this.showAll = true;
            })
          } else if (this.showAll && this.totalModelCount() > MODEL_PREVIEW_COUNT) {
            Row() {
              Text('收起模型列表')
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .attributeModifier(new RowPressFeedback(this.isDark))
            .onClick(() => {
              this.showAll = false;
            })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

type RuntimeSectionName = 'model' | 'thinking' | 'compact';
type RuntimeSection = 'none' | RuntimeSectionName;

@ComponentV2
struct RuntimeSectionToggle {
  @Require @Param section: RuntimeSectionName;
  @Require @Param label: string;
  @Require @Param runtime: AgentRuntimeState;
  @Param models: ModelOptionEntry[] = [];
  @Param compactRequested: boolean = false;
  @Param expanded: boolean = false;
  @Param isDark: boolean = false;
  @Param onToggle: () => void = () => {};

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private modelLabel(modelId: string): string {
    return this.models.find((option: ModelOptionEntry) => option.modelId === modelId)?.displayName ?? modelId;
  }

  private summaryText(): string {
    if (this.section === 'model') {
      return this.modelLabel(this.runtime.model);
    }
    if (this.section === 'thinking') {
      return thinkingEffortLabel(this.runtime.thinking);
    }
    if (this.runtime.compacting || this.compactRequested) {
      return '进行中';
    }
    return '';
  }

  build() {
    Row({ space: 8 }) {
      Text(this.label)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .layoutWeight(1)
        .maxLines(1)
      if (this.summaryText().length > 0) {
        Text(this.summaryText())
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.End)
          .constraintSize({ maxWidth: '60%' })
      }
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(11)
        .fontColor([this.palette().textTertiary])
        .rotate({ angle: this.expanded ? 180 : 0 })
        .animation({ curve: MotionCurves.springMicro() })
    }
    .width('100%')
    .constraintSize({ minHeight: 36 })
    .padding({ left: 10, right: 10 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
    .accessibilityDescription(this.expanded ? '已展开' : '已收起')
    .onClick(this.onToggle)
  }
}

@ComponentV2
export struct RuntimeSettingsPanel {
  @Require @Param models: ModelOptionEntry[];
  @Require @Param runtime: AgentRuntimeState;
  @Require @Param allowedEfforts: string[];
  @Param favoriteIds: string[] = [];
  @Param isDark: boolean = false;
  @Param isPopover: boolean = false;
  @Param busyKey: string = '';
  @Param statusMessage: string = '';
  @Param pendingModelId: string = '';
  @Param contextPercent: number = 0;
  @Param focusContext: boolean = false;
  @Param presentation: number = 0;
  @Param confirmOpen: boolean = false;
  @Param confirmBusy: boolean = false;
  @Param confirmRule?: ModelSwitchConfirmRule = undefined;
  @Param onConfirmNewSession?: () => void = undefined;
  @Param onConfirmCompact?: () => void = undefined;
  @Param onConfirmDirectly?: () => void = undefined;
  @Param onConfirmCancel?: () => void = undefined;
  @Param maxHeight: number = 540;
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param compactEditorOpen: boolean = false;
  @Param compactInstruction: string = '';
  @Param onPickModel?: (modelId: string) => void = undefined;
  @Param onPickEffort?: (effort: string) => void = undefined;
  @Param onPickMode?: (mode: PermissionMode) => void = undefined;
  @Param onToggleFavorite?: (modelId: string) => void = undefined;
  @Param onCompact?: (instruction: string) => void = undefined;
  @Param onCompactInstructionChange?: (value: string) => void = undefined;
  @Param onToggleCompactEditor?: () => void = undefined;

  private readonly scroller: Scroller = new Scroller();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private expanded: RuntimeSection = 'none';
  @Local private contentHeight: number = 0;
  private positionedPresentation: number = -1;

  @Monitor('presentation')
  onPresentationChanged(): void {
    this.expanded = 'none';
    this.positionForPresentation();
  }

  private positionForPresentation(): void {
    if (this.contentHeight > 0 && this.positionedPresentation !== this.presentation) {
      this.positionedPresentation = this.presentation;
      this.scroller.scrollEdge(this.focusContext ? Edge.Bottom : Edge.Top);
    }
  }

  private toggleSection(section: RuntimeSection): void {
    this.expanded = this.expanded === section ? 'none' : section;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private effortEnabled(key: string): boolean {
    return this.writeEnabled && this.allowedEfforts.indexOf(key) >= 0;
  }

  private visibleThinkingRows(): ThinkingEffortOption[][] {
    const options: ThinkingEffortOption[] = resolveVisibleThinkingOptions(this.allowedEfforts);
    if (options.length <= 4) {
      return [options];
    }
    const splitAt: number = Math.ceil(options.length / 2);
    return [options.slice(0, splitAt), options.slice(splitAt)];
  }

  private contextTone(): string {
    if (this.runtime.compacting || this.busyKey === 'compact') {
      return this.palette().textSecondary;
    }
    if (this.contextPercent >= 90) {
      return this.palette().dangerRed;
    }
    if (this.contextPercent >= 70) {
      return this.palette().warningAmber;
    }
    return this.palette().textSecondary;
  }

  private contextHint(): string {
    if (this.runtime.compacting) {
      return '压缩进行中';
    }
    if (this.runtime.maxContextTokens <= 0) {
      return '暂未收到上下文用量';
    }
    if (this.contextPercent >= 90) {
      return '已接近上限，建议压缩后继续';
    }
    if (this.contextPercent >= 70) {
      return '上下文偏满，可在本轮结束后压缩';
    }
    return '上下文余量充足';
  }

  @Builder
  private sectionTitle(label: string, focused: boolean = false): void {
    Text(label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
      .fontWeight(FontWeight.Medium)
      .fontColor(focused ? this.palette().textPrimary : this.palette().textTertiary)
      .width('100%')
      .margin({ top: 4 })
  }

  @Builder
  private optionTile(label: string, selected: boolean, busy: boolean, enabled: boolean,
    onTap: () => void): void {
    Stack({ alignContent: Alignment.Center }) {
      Text(label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(selected ? this.palette().textPrimary : this.palette().textSecondary)
        .textAlign(TextAlign.Center)
        .padding({ left: 8, right: 8 })
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Row() {
        Blank()
        if (busy) {
          LoadingProgress()
            .size({ width: 11, height: 11 })
            .color(this.palette().textSecondary)
        } else if (selected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(9)
            .fontColor([this.palette().selectionIndicator])
        }
      }
      .width('100%')
      .padding({ right: 4 })
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 36 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark,
      selected ? this.palette().selectionFill : this.palette().surfaceSubtle))
    .animation({ curve: MotionCurves.springMicro() })
    .opacity(enabled || busy ? 1 : 0.5)
    .enabled(enabled)
    .accessibilitySelected(selected)
    .onClick(onTap)
  }

  @Builder
  private renderContent(): void {
    Column({ space: 8 }) {
      if (!this.writeEnabled && this.writeDisabledReason.length > 0) {
        Text(this.writeDisabledReason)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .width('100%')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().warningAmberSoft)
      }

      RuntimeSectionToggle({
        section: 'model',
        label: '模型',
        runtime: this.runtime,
        models: this.models,
        expanded: this.expanded === 'model',
        isDark: this.isDark,
        onToggle: () => this.toggleSection('model')
      })
      if (this.expanded === 'model') {
        Column() {
          ModelPickerList({
            models: this.models,
            currentModelId: this.runtime.model,
            favoriteIds: this.favoriteIds,
            busyKey: this.writeEnabled ? this.busyKey : 'channel_not_ready',
            pendingModelId: this.pendingModelId,
            isDark: this.isDark,
            onPickModel: (modelId: string) => {
              if (this.writeEnabled) {
                this.onPickModel?.(modelId);
              }
            },
            onToggleFavorite: (modelId: string) => {
              this.onToggleFavorite?.(modelId);
            }
          })
        }
        .width('100%')
        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
        .transition(TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: 4 }))
          .animation({ curve: MotionCurves.springMicro() }))
      }

      RuntimeSectionToggle({
        section: 'thinking',
        label: '思考强度',
        runtime: this.runtime,
        expanded: this.expanded === 'thinking',
        isDark: this.isDark,
        onToggle: () => this.toggleSection('thinking')
      })
      if (this.expanded === 'thinking') {
        Column({ space: 6 }) {
          ForEach(this.visibleThinkingRows(), (rowOptions: ThinkingEffortOption[], rowIndex: number) => {
            Row({ space: 6 }) {
              ForEach(rowOptions, (option: ThinkingEffortOption) => {
                this.optionTile(option.label, this.runtime.thinking === option.key,
                  this.busyKey === `thinking:${option.key}`,
                  this.effortEnabled(option.key) && this.busyKey.length === 0, () => {
                    this.onPickEffort?.(option.key);
                  })
              }, (option: ThinkingEffortOption) =>
                `runtime-effort-${option.key}-${this.runtime.thinking === option.key ? 's' : 'u'}-${this.busyKey === `thinking:${option.key}` ? 'b' : 'i'}-${this.effortEnabled(option.key) && this.busyKey.length === 0 ? 'e' : 'd'}-${this.isDark ? 'dark' : 'light'}`)
            }
            .width('100%')
          }, (_row: ThinkingEffortOption[], rowIndex: number) =>
            `runtime-effort-row-${rowIndex}-${this.allowedEfforts.join(',')}`)
        }
        .width('100%')
      }

      Column({ space: 8 }) {
        this.sectionTitle('上下文', this.focusContext)
        Row({ space: 8 }) {
          Text(this.contextHint())
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.contextTone())
            .layoutWeight(1)
          Text(this.runtime.maxContextTokens > 0 ? `${this.contextPercent}%` : '—')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.contextTone())
        }
        .width('100%')
        Progress({ value: this.contextPercent, total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(5)
          .color(this.contextTone())
          .backgroundColor(this.palette().progressTrack)
        Text(this.runtime.maxContextTokens > 0
          ? `${this.runtime.contextTokens} / ${this.runtime.maxContextTokens} tokens` : '— tokens')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')

        RuntimeSectionToggle({
          section: 'compact',
          label: '压缩上下文',
          runtime: this.runtime,
          compactRequested: this.busyKey === 'compact',
          expanded: this.expanded === 'compact',
          isDark: this.isDark,
          onToggle: () => this.toggleSection('compact')
        })
        if (this.expanded === 'compact') {
          this.renderCompactActions()
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: 4 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 4, bottom: KimiSpacing.MD })
  }

  @Builder
  private renderCompactActions(): void {
    Column({ space: 8 }) {
      if (this.compactEditorOpen) {
        TextInput({ text: this.compactInstruction, placeholder: '可选：说明压缩时保留什么' })
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .constraintSize({ minHeight: 36 })
          .width('100%')
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().surfaceSubtle)
          .enabled(this.busyKey.length === 0)
          .onChange((value: string) => {
            this.onCompactInstructionChange?.(value);
          })
      }
      Row({ space: 6 }) {
        Text(this.runtime.compacting || this.busyKey === 'compact' ? '压缩中…' : '开始压缩')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(!this.writeEnabled || this.busyKey.length > 0 ? this.palette().textTertiary : this.palette().primaryOnBrand)
          .layoutWeight(1)
          .constraintSize({ minHeight: 34 })
          .textAlign(TextAlign.Center)
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(!this.writeEnabled || this.busyKey.length > 0 ? this.palette().surfaceSubtle : this.palette().primaryBrand)
          .enabled(this.writeEnabled && this.busyKey.length === 0 && !this.runtime.compacting)
          .onClick(() => {
            if (this.writeEnabled) {
              this.onCompact?.(this.compactEditorOpen ? this.compactInstruction : '');
            }
          })
        Text(this.compactEditorOpen ? '收起说明' : '自定义说明')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .constraintSize({ minHeight: 34 })
          .padding({ left: 10, right: 10 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().surfaceSubtle)
          .enabled(this.busyKey.length === 0)
          .onClick(() => {
            this.onToggleCompactEditor?.();
          })
      }
      .width('100%')
    }
    .width('100%')
    .onAreaChange((previous: Area, current: Area) => {
      if (Number(current.height) > Number(previous.height)) {
        this.scroller.scrollEdge(Edge.Bottom);
      }
    })
  }

  build() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Text('运行参数')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        ComposerPanelStatus({
          isDark: this.isDark,
          busy: this.busyKey.length > 0 || this.confirmBusy,
          message: this.statusMessage
        })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: this.isPopover ? 16 : 20,
        bottom: 4
      })
      Stack({ alignContent: Alignment.TopStart }) {
        Scroll(this.scroller) {
          this.renderContent()
        }
        .width('100%')
        .constraintSize({ maxHeight: Math.max(1, this.maxHeight - (this.isPopover ? 52 : 56)) })
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.TopStart)
        .opacity(this.confirmOpen ? 0.28 : 1)
        .enabled(!this.confirmOpen)
        .accessibilityLevel(this.confirmOpen ? 'no-hide-descendants' : 'auto')
        .onAreaChange((_previous: Area, current: Area) => {
          this.contentHeight = Number(current.height);
          this.positionForPresentation();
        })
        if (this.confirmOpen) {
          Scroll() {
            Column() {
              ModelSwitchConfirmSheetPanel({
                rule: this.confirmRule,
                fromModel: this.runtime.model,
                toModel: this.pendingModelId,
                isDark: this.isDark,
                busy: this.confirmBusy,
                onNewSession: this.onConfirmNewSession,
                onCompactAndSwitch: this.onConfirmCompact,
                onSwitchDirectly: this.onConfirmDirectly,
                onCancel: this.onConfirmCancel
              })
            }
            .width('100%')
            .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 6, bottom: 6 })
          }
          .width('100%')
          .height(this.contentHeight)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .align(Alignment.TopStart)
        }
      }
      .width('100%')
    }
    .width('100%')
  }
}

@ComponentV2
export struct ModelAndThinkingPanel {
  @Require @Param models: ModelOptionEntry[];
  @Require @Param currentModel: string;
  @Require @Param currentEffort: string;
  @Require @Param allowedEfforts: string[];
  @Param favoriteIds: string[] = [];
  @Param isDark: boolean = false;
  @Param busyKey: string = '';
  @Param statusMessage: string = '';
  @Param onPickModel?: (modelId: string) => void = undefined;
  @Param onPickEffort?: (effort: string) => void = undefined;
  @Param onToggleFavorite?: (modelId: string) => void = undefined;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private effortEnabled(key: string): boolean {
    return this.allowedEfforts.indexOf(key) >= 0;
  }

  private visibleThinkingRows(): ThinkingEffortOption[][] {
    const options: ThinkingEffortOption[] = resolveVisibleThinkingOptions(this.allowedEfforts);
    if (options.length <= 4) {
      return [options];
    }
    const splitAt: number = Math.ceil(options.length / 2);
    return [options.slice(0, splitAt), options.slice(splitAt)];
  }

  @Builder
  private renderEffortTile(option: ThinkingEffortOption): void {
    Column({ space: 2 }) {
      Text(option.label)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(this.currentEffort === option.key ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.currentEffort === option.key
          ? this.palette().textPrimary
          : this.palette().textSecondary)
      Text(option.key === 'off' ? 'OFF' : option.key.toUpperCase())
        .fontSize(scaleChromeFontSize(9, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
    }
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ top: 8, bottom: 8 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.currentEffort === option.key
      ? this.palette().selectionFill
      : this.palette().surfaceSubtle))
    .opacity(this.effortEnabled(option.key) ? 1 : 0.38)
    .enabled(this.effortEnabled(option.key) && this.busyKey.length === 0)
    .onClick(() => {
      if (this.onPickEffort !== undefined) {
        this.onPickEffort(option.key);
      }
    })
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(12)
          .fontColor([this.palette().textSecondary])
        Text('返回')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
      }
      .padding({ right: 6, top: 6, bottom: 6 })
      .constraintSize({ minHeight: 36 })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.onBack !== undefined) {
          this.onBack();
        }
      })

      Text('模型')
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .width('100%')

      if (this.busyKey.length > 0 || this.statusMessage.length > 0) {
        Row({ space: 6 }) {
          if (this.busyKey.length > 0) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(this.palette().textSecondary)
          } else {
            SymbolGlyph($r('sys.symbol.checkmark_circle'))
              .fontSize(12)
              .fontColor([this.statusMessage.indexOf('失败') >= 0
                ? this.palette().dangerRed
                : this.palette().successGreen])
          }
          Text(this.statusMessage.length > 0 ? this.statusMessage : '正在应用…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.statusMessage.indexOf('失败') >= 0
              ? this.palette().dangerRed
              : this.palette().textSecondary)
            .maxLines(2)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 8, right: 8, top: 6, bottom: 6 })
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
        .transition(TransitionEffect.OPACITY.animation({ curve: MotionCurves.springMicro() }))
      }

      Column() {
        ModelPickerList({
          models: this.models,
          currentModelId: this.currentModel,
          favoriteIds: this.favoriteIds,
          busyKey: this.busyKey,
          isDark: this.isDark,
          onPickModel: (modelId: string) => {
            this.onPickModel?.(modelId);
          },
          onToggleFavorite: (modelId: string) => {
            this.onToggleFavorite?.(modelId);
          }
        })
      }
      .width('100%')

      Text('思考强度')
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textSecondary)
        .width('100%')
        .margin({ top: KimiSpacing.XS })

      Column({ space: 6 }) {
        ForEach(this.visibleThinkingRows(), (rowOptions: ThinkingEffortOption[], rowIndex: number) => {
          Row({ space: 6 }) {
            ForEach(rowOptions, (option: ThinkingEffortOption) => {
              this.renderEffortTile(option)
            }, (option: ThinkingEffortOption) =>
              `effort-tile-${option.key}-${this.currentEffort === option.key ? 's' : 'u'}-${this.effortEnabled(option.key) && this.busyKey.length === 0 ? 'e' : 'd'}-${this.isDark ? 'dark' : 'light'}`)
          }
          .width('100%')
        }, (_row: ThinkingEffortOption[], rowIndex: number) =>
          `effort-row-${rowIndex}-${this.allowedEfforts.join(',')}`)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
  }
}

@ComponentV2
export struct PermissionPickerSheetPanel {
  @Require @Param currentMode: PermissionMode;
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param statusMessage: string = '';
  @Param showBack: boolean = true;
  @Param onPickMode?: (mode: PermissionMode) => void = undefined;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private toneOf(mode: PermissionMode): string {
    if (mode === 'auto') {
      return this.palette().dangerRed;
    }
    if (mode === 'yolo') {
      return this.palette().warningAmber;
    }
    return this.palette().textPrimary;
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      if (this.showBack) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(12)
            .fontColor([this.palette().textSecondary])
          Text('返回')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .padding({ right: 6, top: 6, bottom: 6 })
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          if (this.onBack !== undefined) {
            this.onBack();
          }
        })
      }

      Row({ space: KimiSpacing.XS }) {
        Text('权限策略')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_MD, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
          .accessibilityDescription(this.statusMessage)
        LoadingProgress()
          .width(14)
          .height(14)
          .color(this.palette().textSecondary)
          .visibility(this.busy ? Visibility.Visible : Visibility.Hidden)
      }
      .width('100%')
      .constraintSize({ minHeight: 28 })

      if (!this.writeEnabled && this.writeDisabledReason.length > 0) {
        Text(this.writeDisabledReason)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().warningAmber)
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .width('100%')
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(KimiRadius.XS)
          .backgroundColor(this.palette().warningAmberSoft)
      }

      Column({ space: 6 }) {
        ForEach(PERMISSION_MODE_OPTIONS, (option: PermissionModeOption) => {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(option.label)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.toneOf(option.mode))
                .width('100%')
              Text(option.hint)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
                .maxLines(2)
                .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(14)
              .width(16)
              .fontColor([this.palette().selectionIndicator])
              .visibility(option.mode === this.currentMode ? Visibility.Visible : Visibility.Hidden)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 9, bottom: 9 })
          .borderRadius(KimiRadiusScale.SMALL)
          .attributeModifier(new RowPressFeedback(this.isDark, option.mode === this.currentMode
            ? this.palette().selectionFill
            : this.palette().surfaceSubtle))
          .opacity(!this.writeEnabled || this.busy ? 0.55 : 1)
          .enabled(this.writeEnabled && !this.busy)
          .accessibilitySelected(option.mode === this.currentMode)
          .onClick(() => {
            if (this.writeEnabled && this.onPickMode !== undefined) {
              this.onPickMode(option.mode);
            }
          })
        }, (option: PermissionModeOption) =>
          `perm-${option.mode}-${option.mode === this.currentMode ? 's' : 'u'}-${this.writeEnabled ? 'w' : 'r'}-${this.isDark ? 'dark' : 'light'}`)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
  }
}

@ComponentV2
export struct ModelSwitchConfirmSheetPanel {
  @Param rule?: ModelSwitchConfirmRule = undefined;
  @Require @Param fromModel: string;
  @Require @Param toModel: string;
  @Param isDark: boolean = false;
  @Param busy: boolean = false;
  @Param onNewSession?: () => void = undefined;
  @Param onCompactAndSwitch?: () => void = undefined;
  @Param onSwitchDirectly?: () => void = undefined;
  @Param onCancel?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private hintText(): string {
    if (this.rule !== undefined) {
      return this.rule.hint.zh;
    }
    return '跨代切换模型可能影响上下文推理格式。';
  }

  private warningText(): string {
    if (this.rule === undefined || this.rule.warning === undefined) {
      return '';
    }
    return this.rule.warning.zh;
  }

  @Builder
  private renderAction(label: string, primary: boolean, onTap: () => void): void {
    Text(label)
      .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
      .fontWeight(primary ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(primary ? this.palette().primaryOnBrand : this.palette().textPrimary)
      .width('100%')
      .textAlign(TextAlign.Center)
      .padding({ top: 10, bottom: 10 })
      .borderRadius(KimiRadius.PILL)
      .backgroundColor(primary ? this.palette().primaryBrand : this.palette().surfaceSubtle)
      .opacity(this.busy ? 0.5 : 1)
      .enabled(!this.busy)
      .onClick(onTap)
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
          .fontSize(14)
          .fontColor([this.palette().warningAmber])
        Text('跨代模型切换确认')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().warningAmber)
        Blank()
        Text('取消')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .onClick(() => {
            if (this.onCancel !== undefined) {
              this.onCancel();
            }
          })
      }
      .width('100%')

      Text(`${this.fromModel} → ${this.toModel}`)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')

      Text(this.hintText())
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .width('100%')

      if (this.warningText().length > 0) {
        Text(this.warningText())
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().dangerRed)
          .width('100%')
      }

      Column({ space: 6 }) {
        this.renderAction('新建会话切换', true, () => {
          if (this.onNewSession !== undefined) {
            this.onNewSession();
          }
        })
        this.renderAction('压缩当前会话并切换', false, () => {
          if (this.onCompactAndSwitch !== undefined) {
            this.onCompactAndSwitch();
          }
        })
        this.renderAction('直接继续切换', false, () => {
          if (this.onSwitchDirectly !== undefined) {
            this.onSwitchDirectly();
          }
        })
      }
      .width('100%')
      .padding({ top: 6 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.MD)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().warningAmberSoft)
  }
}

export class SessionMentionCandidate {
  readonly sessionId: string;
  readonly workspaceId: string;
  readonly title: string;
  readonly workspaceName: string;
  readonly updatedAt: string;

  constructor(sessionId: string, workspaceId: string, title: string, workspaceName: string, updatedAt: string = '') {
    this.sessionId = sessionId;
    this.workspaceId = workspaceId;
    this.title = title;
    this.workspaceName = workspaceName;
    this.updatedAt = updatedAt;
  }
}

@ComponentV2
export struct SessionMentionPickerPanel {
  @Require @Param candidates: SessionMentionCandidate[];
  @Param selectedSessionIds: string[] = [];
  @Param isDark: boolean = false;
  @Param loading: boolean = false;
  @Param errorMessage: string = '';
  @Param onPick?: (candidate: SessionMentionCandidate) => void = undefined;
  @Param onBack?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private query: string = '';

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private filteredCandidates(): SessionMentionCandidate[] {
    const needle: string = this.query.trim().toLowerCase();
    if (needle.length === 0) {
      return this.candidates;
    }
    const matched: SessionMentionCandidate[] = [];
    for (let i = 0; i < this.candidates.length; i++) {
      const item: SessionMentionCandidate = this.candidates[i];
      if (item.title.toLowerCase().indexOf(needle) >= 0 ||
        item.workspaceName.toLowerCase().indexOf(needle) >= 0 ||
        item.sessionId.toLowerCase().indexOf(needle) >= 0) {
        matched.push(item);
      }
    }
    return matched;
  }

  private isPicked(sessionId: string): boolean {
    return this.selectedSessionIds.indexOf(sessionId) >= 0;
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(12)
            .fontColor([this.palette().accentLink])
          Text('返回')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
        }
        .padding({ right: 6, top: 6, bottom: 6 })
        .constraintSize({ minHeight: 36 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          this.onBack?.();
        })
        Text('引用会话')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text(`${this.filteredCandidates().length} 个`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      TextInput({ text: this.query, placeholder: '按会话标题或工作区名搜索…' })
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadius.PILL)
        .constraintSize({ minHeight: 36 })
        .width('100%')
        .onChange((value: string) => {
          this.query = value;
        })

      if (this.loading) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.palette().accentBlue)
          Text('正在加载当前电脑的历史会话…')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 18, bottom: 18 })
      } else if (this.errorMessage.length > 0) {
        Text(this.errorMessage)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().dangerRed)
          .width('100%')
          .padding({ top: 12, bottom: 12 })
      } else if (this.filteredCandidates().length === 0) {
        Text(this.query.trim().length > 0 ? '没有找到匹配的会话' : '当前电脑没有可引用的其他会话')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 18, bottom: 18 })
      } else {
        Column({ space: 4 }) {
          ForEach(this.filteredCandidates(), (item: SessionMentionCandidate) => {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.message_on_message'))
                .fontSize(14)
                .fontColor([this.isPicked(item.sessionId)
                  ? this.palette().accentBlue
                  : this.palette().textSecondary])
              Column({ space: 2 }) {
                Text(item.title.length > 0 ? item.title : item.sessionId)
                  .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                if (item.workspaceName.length > 0) {
                  Text(item.workspaceName)
                    .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                    .fontColor(this.palette().textTertiary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.isPicked(item.sessionId) ? '已添加' : '引用')
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isPicked(item.sessionId)
                  ? this.palette().textTertiary
                  : this.palette().accentBlue)
            }
            .width('100%')
            .padding({ left: 10, right: 10, top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
            .onClick(() => {
              this.onPick?.(item);
            })
          }, (item: SessionMentionCandidate) => `sm-cand-${item.workspaceId}-${item.sessionId}`)
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 14, bottom: KimiSpacing.MD })
  }
}

@ComponentV2
export struct ChipCommentEditorPanel {
  @Param kindLabel: string = '';
  @Param targetTitle: string = '';
  @Param targetSummary: string = '';
  @Param targetMeta: string = '';
  @Param readOnlyPreview: boolean = false;
  @Param initialComment: string = '';
  @Param isDark: boolean = false;
  @Param onSave?: (comment: string) => void = undefined;
  @Param onRemove?: () => void = undefined;
  @Param onClose?: () => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private draft: string = '';

  aboutToAppear(): void {
    this.draft = this.initialComment;
  }

  @Monitor('initialComment', 'targetTitle', 'targetSummary')
  onTargetChanged(): void {
    this.draft = this.initialComment;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        if (this.kindLabel.length > 0) {
          Text(this.kindLabel)
            .fontSize(scaleChromeFontSize(11, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentBlue)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
        }
        Text(this.readOnlyPreview ? '会话引用详情' : '独立备注')
          .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        Text('关闭')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .padding({ left: 6, right: 6, top: 4, bottom: 4 })
          .onClick(() => {
            this.onClose?.();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column({ space: 4 }) {
        if (this.targetTitle.length > 0) {
          Text(this.targetTitle)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (this.targetSummary.length > 0) {
          Text(this.targetSummary)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(17, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(4)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (this.targetMeta.length > 0) {
          Text(this.targetMeta)
            .fontSize(scaleFontSize(11, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(KimiRadiusScale.SMALL)
      .backgroundColor(this.palette().surfaceSubtle)

      if (!this.readOnlyPreview) {
        TextArea({ text: this.draft, placeholder: '可选：补充仅针对这一项的说明或修改要求…' })
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.SM)
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .constraintSize({ minHeight: 72, maxHeight: 140 })
          .width('100%')
          .onChange((value: string) => {
            this.draft = value;
          })

        Row({ space: 8 }) {
          if (this.draft.trim().length > 0 || this.initialComment.trim().length > 0) {
            Text('清空备注')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .onClick(() => {
                this.draft = '';
                this.onSave?.('');
              })
          }
          if (this.onRemove !== undefined) {
            Text('移除此项')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontColor(this.palette().dangerRed)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().dangerRedSoft)
              .onClick(() => {
                this.onRemove?.();
              })
          }
          Blank()
          Text('保存备注')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().primaryBrand)
            .onClick(() => {
              this.onSave?.(this.draft.trim());
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 8 }) {
          if (this.onRemove !== undefined) {
            Text('移除会话引用')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontColor(this.palette().dangerRed)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().dangerRedSoft)
              .onClick(() => {
                this.onRemove?.();
              })
          }
          Blank()
          Text('知道了')
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primaryOnBrand)
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().primaryBrand)
            .onClick(() => {
              this.onClose?.();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 14, bottom: KimiSpacing.MD })
  }
}

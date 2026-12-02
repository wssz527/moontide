import {
  AppFontScaleKey,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  RowPressFeedback,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { SessionSummary, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore } from '@kimi/core_storage';
import {
  branchLabel,
  cleanSessionDisplayTitle,
  formatRelativeTime,
  isSessionPinned,
  isSessionRunning,
  resolveActivityLabel,
  sessionSubtitle,
  SidebarListRow
} from '../models/DevicesSidebarModels';
import { DevicesStatusDot, WorkspaceRunningBadge } from './DevicesUiAtoms';

const TRANSPARENT_FILL: string = '#00000000';
const EMPTY_SESSION: SessionSummary = new SessionSummary();

@ComponentV2
export struct SessionRowItem {
  // 行对象由侧栏按键原地对账；选中态、置顶与主题都在组件内从 @Trace 源读取，
  // 稳定键复用节点时不会留下上一轮的布尔快照。
  @Require @Param row: SidebarListRow;
  @Require @Param focus: WorkspaceFocusStore;
  @Require @Param prefs: AppPreferencesStore;
  @Param showWorkspace: boolean = false;
  @Param onOpen?: () => void = undefined;
  @Param onToggleArchive?: () => void = undefined;
  @Param onRename?: () => void = undefined;
  @Param onGenerateTitle?: () => void = undefined;
  @Param onTogglePin?: () => void = undefined;

  private session(): SessionSummary {
    return this.row.session !== undefined ? this.row.session : EMPTY_SESSION;
  }

  private active(): boolean {
    return this.focus.activeSessionId.length > 0 &&
      this.focus.activeSessionId === this.session().id &&
      this.focus.activeHostId.trim() === this.session().hostId.trim();
  }

  private pinned(): boolean {
    return isSessionPinned(this.prefs.pinnedSessionIds, this.session().id);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private activityColor(): string {
    if (this.session().pendingInteraction === 'approval') {
      return this.palette().warningAmber;
    }
    if (this.session().pendingInteraction === 'question') {
      return this.palette().accentBlue;
    }
    if (this.session().activity === 'turn') {
      return this.palette().successGreen;
    }
    return this.palette().textSecondary;
  }

  private isRunning(): boolean {
    return isSessionRunning(this.session());
  }

  private menuItems(): MenuElement[] {
    return [
      {
        value: '重命名',
        action: () => {
          if (this.onRename !== undefined) {
            this.onRename();
          }
        }
      },
      {
        value: 'AI 生成标题',
        action: () => {
          if (this.onGenerateTitle !== undefined) {
            this.onGenerateTitle();
          }
        }
      },
      {
        value: this.pinned() ? '取消置顶' : '置顶',
        action: () => {
          if (this.onTogglePin !== undefined) {
            this.onTogglePin();
          }
        }
      },
      {
        value: this.session().archived ? '恢复到进行中' : '归档',
        action: () => {
          if (this.onToggleArchive !== undefined) {
            this.onToggleArchive();
          }
        }
      }
    ];
  }

  build() {
    Row({ space: KimiSpacing.XXS }) {
      // 选中态左侧短竖条：已归档会话不再因为状态徽标而失去选中高亮。
      Row()
        .width(3)
        .height(KimiSpacing.MD)
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.active() ? this.palette().selectionIndicator : Color.Transparent)
        .flexShrink(0)

      Column({ space: 3 }) {
        Row({ space: 5 }) {
          if (this.pinned()) {
            SymbolGlyph($r('sys.symbol.star_fill'))
              .fontSize(11)
              .fontColor([this.palette().warningAmber])
              .flexShrink(0)
          }
          if (this.isRunning()) {
            DevicesStatusDot({ color: this.activityColor(), diameter: 6, halo: true })
          }
          if (this.session().archived) {
            DevicesStatusDot({ color: this.palette().donePurple, diameter: 6, halo: false })
          }
          Text(cleanSessionDisplayTitle(this.session().title) || '未命名会话')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontWeight(this.active() ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.active() ? this.palette().textStrong : this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 5 }) {
          Text(this.showWorkspace && this.row.workspaceName.length > 0
            ? sessionSubtitle(this.session(), this.row.workspaceName)
            : branchLabel(this.session()))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.session().archived) {
            Text('已归档')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleChromeLineHeight(15, this.prefs.appFontScale))
              .fontColor(this.palette().donePurple)
              .maxLines(1)
              .flexShrink(0)
          }

          Text(formatRelativeTime(this.session().updatedAt))
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(15, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      // Secondary signals collapse into one narrow trailing column so a 280vp sidebar never squeezes
      // the title or the relative timestamp out of view.
      Column({ space: 2 }) {
        if (this.session().hostId.length > 0) {
          Text('SSH')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleChromeLineHeight(14, this.prefs.appFontScale))
            .fontColor(this.palette().accentBlue)
            .maxLines(1)
        }
        if (resolveActivityLabel(this.session()).length > 0) {
          Text(resolveActivityLabel(this.session()))
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleChromeLineHeight(14, this.prefs.appFontScale))
            .fontColor(this.activityColor())
            .maxLines(1)
        }
      }
      .alignItems(HorizontalAlign.End)
      .flexShrink(0)

      Button({ type: ButtonType.Normal }) {
        SymbolGlyph($r('sys.symbol.more'))
          .fontSize(15)
          .fontColor([this.palette().textTertiary])
      }
      .width(36)
      .height(36)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .borderRadius(KimiRadiusScale.SMALL)
      .flexShrink(0)
      .accessibilityText('会话操作')
      .bindMenu(this.menuItems())
      .onClick(() => {
        // The menu is opened by bindMenu; the tap must not fall through to the row open handler.
      })
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.COMPACT })
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XXS, top: 7, bottom: 7 })
    .borderRadius(KimiRadiusScale.SMALL)
    .alignItems(VerticalAlign.Center)
    .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), this.active()
      ? this.palette().selectionFill
      : TRANSPARENT_FILL))
    .onClick(() => {
      if (this.onOpen !== undefined) {
        this.onOpen();
      }
    })
  }
}

@ComponentV2
export struct SwipeArchiveAction {
  @Param restoring: boolean = false;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param widthVp: number = 72;
  @Param onTap?: () => void = undefined;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Column({ space: 3 }) {
      SymbolGlyph(this.restoring ? $r('sys.symbol.arrow_counterclockwise') : $r('sys.symbol.archivebox'))
        .fontSize(15)
        .fontColor([this.restoring ? this.palette().accentBlue : this.palette().textSecondary])
      Text(this.restoring ? '恢复' : '归档')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontColor(this.restoring ? this.palette().accentBlue : this.palette().textSecondary)
    }
    .width(this.widthVp)
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.restoring ? this.palette().accentBlueSoft : this.palette().surfaceSubtle)
    .onClick(() => {
      if (this.onTap !== undefined) {
        this.onTap();
      }
    })
  }
}

@ComponentV2
export struct ProjectGroupHeader {
  @Require @Param row: SidebarListRow;
  @Require @Param focus: WorkspaceFocusStore;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param showActions: boolean = true;
  @Param canMoveUp: boolean = false;
  @Param canMoveDown: boolean = false;
  @Require @Param onToggle: () => void;
  @Require @Param onTogglePin: () => void;
  @Require @Param onMove: (distance: number) => void;
  @Require @Param onManageOrder: () => void;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private menuItems(): MenuElement[] {
    return [
      { value: this.row.headerPinned ? '取消置顶' : '置顶项目', action: () => this.onTogglePin() },
      { value: '上移', enabled: this.canMoveUp, action: () => this.onMove(-1) },
      { value: '下移', enabled: this.canMoveDown, action: () => this.onMove(1) },
      { value: '管理项目排序', action: () => this.onManageOrder() }
    ];
  }

  build() {
    Row({ space: 2 }) {
      Row({ space: 6 }) {
        SymbolGlyph(this.row.headerCollapsed ? $r('sys.symbol.chevron_right') : $r('sys.symbol.chevron_down'))
          .fontSize(11)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
        if (this.row.headerPinned) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(11)
            .fontColor([this.palette().warningAmber])
            .flexShrink(0)
        }
        Text(this.row.headerName)
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.row.headerIsSsh) {
          Text('SSH')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(14, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .flexShrink(0)
        }
        Text(`${this.row.headerCount}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(14, this.fontScale))
          .fontColor(this.palette().textTertiary)
          .flexShrink(0)
        if (this.row.headerRunningCount > 0) {
          WorkspaceRunningBadge({
            count: this.row.headerRunningCount,
            isDark: this.focus.isDarkTheme(),
            fontScale: this.fontScale
          })
        }
      }
      .constraintSize({ minHeight: KimiRowHeight.REGULAR })
      .layoutWeight(1)
      .padding({ left: 6, right: this.showActions ? 6 : KimiSpacing.SM })
      .borderRadius(KimiRadiusScale.SMALL)
      .alignItems(VerticalAlign.Center)
      .attributeModifier(new RowPressFeedback(this.focus.isDarkTheme(), TRANSPARENT_FILL))
      .accessibilityText(`${this.row.headerName}，${this.row.headerCollapsed ? '展开' : '收起'}`)
      .onClick(() => this.onToggle())

      if (this.showActions) {
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.more'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
        }
        .backgroundColor(Color.Transparent)
        .width(KimiRowHeight.REGULAR)
        .height(KimiRowHeight.REGULAR)
        .borderRadius(KimiRadiusScale.SMALL)
        .padding(0)
        .flexShrink(0)
        .accessibilityText(`${this.row.headerName}项目操作`)
        .bindMenu(this.menuItems(), { placement: Placement.BottomRight })
      }
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.REGULAR })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct PinnedMarkerRow {
  @Require @Param row: SidebarListRow;
  @Require @Param focus: WorkspaceFocusStore;
  @Param fontScale: AppFontScaleKey = 'standard';

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  build() {
    Row({ space: 6 }) {
      Text('已置顶')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontColor(this.palette().textTertiary)
      Text(`${this.row.headerCount}`)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontColor(this.palette().textTertiary)
    }
    .width('100%')
    .constraintSize({ minHeight: 26 })
    .padding({ left: 6, top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
export struct CompletedTimeBucketHeader {
  @Param label: string = '';
  @Param count: number = 0;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 6 }) {
      Text(this.label)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .layoutWeight(1)
      Text(`${this.count}`)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
        .fontColor(this.palette().textTertiary)
        .flexShrink(0)
    }
    .width('100%')
    .constraintSize({ minHeight: 30 })
    .padding({ left: 8, right: 10, top: 6, bottom: 6 })
    .backgroundColor(this.palette().sidebarBg)
    .alignItems(VerticalAlign.Center)
  }
}

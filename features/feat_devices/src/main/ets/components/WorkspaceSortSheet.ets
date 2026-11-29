import {
  AppFontScaleKey,
  fontScaleFactor,
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiRowHeight,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleChromeLineHeight,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { isWorkspaceGroupMovable, ProjectSessionGroup } from '../models/DevicesSidebarModels';
import { WorkspaceRunningBadge } from './DevicesUiAtoms';

@ComponentV2
struct WorkspaceSortIconButton {
  @Require @Param icon: Resource;
  @Require @Param label: string;
  @Require @Param color: string;
  @Param available: boolean = true;
  @Require @Param onTap: () => void;

  build() {
    Button({ type: ButtonType.Normal }) {
      SymbolGlyph(this.icon)
        .fontSize(17)
        .fontColor([this.color])
    }
    .width(KimiRowHeight.REGULAR)
    .height(KimiRowHeight.REGULAR)
    .padding(0)
    .backgroundColor(Color.Transparent)
    .enabled(this.available)
    .opacity(this.available ? 1 : 0.3)
    .accessibilityGroup(true)
    .accessibilityText(this.label)
    .onClick(() => this.onTap())
  }
}

@ComponentV2
export struct WorkspaceSortSheet {
  @Require @Param groups: ProjectSessionGroup[];
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param maxListHeightVp: number = 400;
  @Param canReset: boolean = false;
  @Require @Param onTogglePin: (identityKey: string, workspaceId: string, hostId: string) => void;
  @Require @Param onReorder: (
    movedIdentityKey: string,
    precedingIdentityKeys: string[],
    followingIdentityKeys: string[]
  ) => void;
  @Require @Param onReset: () => void;
  @Require @Param onClose: () => void;

  @Local private displayGroups: ProjectSessionGroup[] = [];
  @Local private draggingIdentityKey: string = '';

  private dragging: boolean = false;
  private finishDragTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.displayGroups = this.groups.slice();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearFinishDragTimer();
  }

  @Monitor('groups')
  onGroupsChanged(): void {
    if (!this.dragging) {
      this.displayGroups = this.groups.slice();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private clearFinishDragTimer(): void {
    if (this.finishDragTimer >= 0) {
      clearTimeout(this.finishDragTimer);
      this.finishDragTimer = -1;
    }
  }

  private beginDrag(index: number): void {
    this.clearFinishDragTimer();
    this.dragging = true;
    if (index >= 0 && index < this.displayGroups.length) {
      this.draggingIdentityKey = this.displayGroups[index].identityKey;
    } else {
      this.draggingIdentityKey = '';
    }
  }

  private scheduleFinishDrag(): void {
    this.clearFinishDragTimer();
    this.finishDragTimer = setTimeout((): void => {
      this.finishDragTimer = -1;
      if (this.disposed) {
        return;
      }
      this.dragging = false;
      this.draggingIdentityKey = '';
      this.displayGroups = this.groups.slice();
    }, 0);
  }

  private handleListMove(from: number, to: number): void {
    if (this.displayGroups.length === 0) {
      this.scheduleFinishDrag();
      return;
    }
    let movedIndex: number = -1;
    if (this.draggingIdentityKey.length > 0) {
      movedIndex = this.displayGroups.findIndex(
        (group: ProjectSessionGroup): boolean => group.identityKey === this.draggingIdentityKey
      );
    }
    if (movedIndex < 0 && from >= 0 && from < this.displayGroups.length) {
      movedIndex = from;
    }
    if (movedIndex < 0) {
      this.scheduleFinishDrag();
      return;
    }
    const movedGroup: ProjectSessionGroup = this.displayGroups[movedIndex];
    const withoutMoved: ProjectSessionGroup[] = this.displayGroups.filter(
      (_group: ProjectSessionGroup, idx: number): boolean => idx !== movedIndex
    );
    const clampedTo: number = Math.max(0, Math.min(to, withoutMoved.length));
    const precedingKeys: string[] = withoutMoved.slice(0, clampedTo)
      .map((group: ProjectSessionGroup): string => group.identityKey);
    const followingKeys: string[] = withoutMoved.slice(clampedTo)
      .map((group: ProjectSessionGroup): string => group.identityKey);
    const preview: ProjectSessionGroup[] = withoutMoved.slice();
    preview.splice(clampedTo, 0, movedGroup);
    this.displayGroups = preview;
    this.onReorder(movedGroup.identityKey, precedingKeys, followingKeys);
    this.scheduleFinishDrag();
  }

  private dragEventHandler(): ItemDragEventHandler {
    return {
      onDragStart: (index: number): void => {
        this.beginDrag(index);
      },
      onDrop: (_index: number): void => {
        this.scheduleFinishDrag();
      }
    };
  }

  private listHeightVp(): number {
    const rowHeight: number = Math.ceil(58 * fontScaleFactor(this.fontScale));
    const estimated: number = Math.max(60, this.displayGroups.length * rowHeight);
    return Math.min(this.maxListHeightVp, estimated);
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row() {
        Text('项目排序')
          .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.fontScale))
          .lineHeight(scaleLineHeight(21, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)
        WorkspaceSortIconButton({
          icon: $r('sys.symbol.xmark'),
          label: '关闭项目排序',
          color: this.palette().textSecondary,
          onTap: this.onClose
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('长按拖动手柄或条目可跟手排序；有执行中会话的项目自动靠前，其余按置顶与自定义顺序排列')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
        .lineHeight(scaleLineHeight(18, this.fontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')

      List({ space: 0 }) {
        Repeat<ProjectSessionGroup>(this.displayGroups)
          .each((entry: RepeatItem<ProjectSessionGroup>) => {
            ListItem() {
              Row({ space: KimiSpacing.XS }) {
                Column() {
                  SymbolGlyph($r('sys.symbol.line_3_horizontal'))
                    .fontSize(16)
                    .fontColor([isWorkspaceGroupMovable(entry.item)
                      ? this.palette().textTertiary
                      : this.palette().borderStrong])
                }
                .width(36)
                .height(KimiRowHeight.REGULAR)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
                .opacity(isWorkspaceGroupMovable(entry.item) ? 1 : 0.4)
                .accessibilityText(isWorkspaceGroupMovable(entry.item)
                  ? `拖动排序手柄：${entry.item.name}`
                  : `${entry.item.name}正在运行，自动置顶`)

                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(entry.item.name)
                      .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
                      .lineHeight(scaleLineHeight(18, this.fontScale))
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    if (entry.item.hostId.length > 0) {
                      Text('SSH')
                        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                        .lineHeight(scaleChromeLineHeight(15, this.fontScale))
                        .fontColor(this.palette().textTertiary)
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (entry.item.runningCount > 0) {
                    Row({ space: 6 }) {
                      WorkspaceRunningBadge({
                        count: entry.item.runningCount,
                        isDark: this.isDark,
                        fontScale: this.fontScale
                      })
                      if (!isWorkspaceGroupMovable(entry.item)) {
                        Text('运行中置顶')
                          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
                          .fontColor(this.palette().textTertiary)
                      }
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                WorkspaceSortIconButton({
                  icon: entry.item.pinned ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'),
                  label: entry.item.pinned ? `取消置顶${entry.item.name}` : `置顶${entry.item.name}`,
                  color: entry.item.pinned ? this.palette().warningAmber : this.palette().textSecondary,
                  onTap: () => this.onTogglePin(entry.item.identityKey, entry.item.workspaceId, entry.item.hostId)
                })
              }
              .width('100%')
              .constraintSize({ minHeight: 54 })
              .padding({ left: 4, right: 4, top: 4, bottom: 4 })
              .borderRadius(KimiRadiusScale.SMALL)
              .backgroundColor(entry.item.identityKey === this.draggingIdentityKey
                ? this.palette().surfaceSubtle
                : Color.Transparent)
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
          })
          .key((group: ProjectSessionGroup): string => group.identityKey)
          .onMove((from: number, to: number): void => {
            this.handleListMove(from, to);
          }, this.dragEventHandler())
      }
      .width('100%')
      .height(this.listHeightVp())
      .constraintSize({ maxHeight: this.maxListHeightVp })
      .divider({ strokeWidth: 0.5, color: this.palette().borderHairline })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)

      Button('恢复默认排序')
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
        .fontColor(this.palette().textSecondary)
        .backgroundColor(this.palette().surfaceSubtle)
        .constraintSize({ minHeight: 44 })
        .width('100%')
        .enabled(this.canReset)
        .opacity(this.canReset ? 1 : 0.45)
        .onClick(() => this.onReset())
    }
    .width('100%')
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, bottom: KimiSpacing.MD })
  }
}

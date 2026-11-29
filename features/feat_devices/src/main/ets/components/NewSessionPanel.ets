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
import { SessionTargetOption } from '../models/DevicesSidebarModels';
import { DevicesSectionLabel } from './DevicesUiAtoms';

export interface CustomSessionDirectorySelection {
  path: string;
  hostId: string;
  hostLabel: string;
  registerAsWorkspace: boolean;
  alreadyRegisteredWorkspace: boolean;
}

function leafDirectoryName(rawPath: string): string {
  const cleaned: string = rawPath.trim().replace(/[\\/]+$/, '');
  if (cleaned.length === 0) {
    return rawPath.trim().length > 0 ? rawPath.trim() : '/';
  }
  const parts: string[] = cleaned.split(/[\\/]+/);
  for (let i: number = parts.length - 1; i >= 0; i--) {
    if (parts[i].length > 0) {
      return parts[i];
    }
  }
  return cleaned;
}

@ComponentV2
export struct NewSessionPanel {
  @Param targets: SessionTargetOption[] = [];
  // 整卡上限（视口 90% 内）与内容区滚动上限：输入框与底部操作栏由上限里扣出来，始终留在卡内。
  @Param maxPanelHeightVp: number = 560;
  @Param maxContentHeightVp: number = 384;
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param busy: boolean = false;
  @Param errorText: string = '';
  @Param hostName: string = '';
  @Param initialTitle: string = '';
  @Param customDirectory?: CustomSessionDirectorySelection = undefined;
  @Param onTitleChanged?: (title: string) => void = undefined;
  @Param onBrowseDirectory?: (hostId: string, hostLabel: string, initialPath: string) => void = undefined;
  @Param onClearCustomDirectory?: () => void = undefined;
  @Param onCancel?: () => void = undefined;
  @Param onCreate?: (title: string, target: SessionTargetOption) => void = undefined;
  @Param onCreateCustomDirectory?: (title: string, selection: CustomSessionDirectorySelection) => void = undefined;

  @Local private title: string = '';
  @Local private selectedIndex: number = 0;

  aboutToAppear(): void {
    this.title = this.initialTitle;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private selectedTarget(): SessionTargetOption | undefined {
    if (this.targets.length === 0) {
      return undefined;
    }
    if (this.selectedIndex < 0 || this.selectedIndex >= this.targets.length) {
      return this.targets[0];
    }
    return this.targets[this.selectedIndex];
  }

  private resolveBrowseHostId(): string {
    if (this.customDirectory !== undefined) {
      return this.customDirectory.hostId;
    }
    const target: SessionTargetOption | undefined = this.selectedTarget();
    return target !== undefined ? target.hostId : '';
  }

  private resolveBrowseHostLabel(): string {
    if (this.customDirectory !== undefined && this.customDirectory.hostLabel.length > 0) {
      return this.customDirectory.hostLabel;
    }
    const target: SessionTargetOption | undefined = this.selectedTarget();
    if (target !== undefined && target.hostId.length > 0) {
      return target.label;
    }
    return this.hostName.trim().length > 0 ? this.hostName.trim() : '当前电脑';
  }

  private resolveBrowseInitialPath(): string {
    if (this.customDirectory !== undefined && this.customDirectory.path.trim().length > 0) {
      return this.customDirectory.path.trim();
    }
    const target: SessionTargetOption | undefined = this.selectedTarget();
    if (target !== undefined && target.cwd.trim().length > 0) {
      return target.cwd.trim();
    }
    return '';
  }

  private canCreate(): boolean {
    if (this.busy) {
      return false;
    }
    return this.customDirectory !== undefined || this.selectedTarget() !== undefined;
  }

  private submit(): void {
    if (this.busy) {
      return;
    }
    const cleanTitle: string = this.title.trim();
    if (this.customDirectory !== undefined && this.onCreateCustomDirectory !== undefined) {
      this.onCreateCustomDirectory(cleanTitle, this.customDirectory);
      return;
    }
    const target: SessionTargetOption | undefined = this.selectedTarget();
    if (target === undefined) {
      return;
    }
    if (this.onCreate !== undefined) {
      this.onCreate(cleanTitle, target);
    }
  }

  private triggerBrowseDirectory(hostId: string, hostLabel: string, initialPath: string): void {
    if (this.busy || this.onBrowseDirectory === undefined) {
      return;
    }
    this.onBrowseDirectory(hostId, hostLabel, initialPath);
  }

  @Builder
  private renderBrowseDirectoryEntry(): void {
    if (this.onBrowseDirectory !== undefined) {
      Row({ space: KimiSpacing.XS }) {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize(17)
          .fontColor([this.palette().accentBlue])
          .flexShrink(0)

        Column({ space: 2 }) {
          Text('浏览电脑文件夹…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(18, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(`在 ${this.resolveBrowseHostLabel()} 自由选择目录或新建文件夹`)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(15, this.fontScale))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.palette().textTertiary])
          .flexShrink(0)
      }
      .width('100%')
      .constraintSize({ minHeight: KimiRowHeight.REGULAR })
      .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 8, bottom: 8 })
      .borderRadius(KimiRadiusScale.SMALL)
      .border({ width: 1, color: this.palette().borderHairline })
      .alignItems(VerticalAlign.Center)
      .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
      .onClick(() => {
        this.triggerBrowseDirectory(
          this.resolveBrowseHostId(),
          this.resolveBrowseHostLabel(),
          this.resolveBrowseInitialPath()
        );
      })
    }
  }

  @Builder
  private renderCustomDirectoryCard(selection: CustomSessionDirectorySelection): void {
    Column({ space: 6 }) {
      Row({ space: KimiSpacing.XS }) {
        Row()
          .width(6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.palette().selectionIndicator)
          .flexShrink(0)

        Column({ space: 2 }) {
          Text(leafDirectoryName(selection.path))
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
            .lineHeight(scaleLineHeight(18, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(selection.path)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleLineHeight(16, this.fontScale))
            .fontFamily('monospace')
            .fontColor(this.palette().textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('已选目录')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleChromeLineHeight(15, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accentBlue)
          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().accentBlueSoft)

        if (selection.registerAsWorkspace && !selection.alreadyRegisteredWorkspace) {
          Text('将同步添加到工作区')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().successGreen)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().successGreenSoft)
        } else if (selection.alreadyRegisteredWorkspace) {
          Text('已是工作区')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontColor(this.palette().textSecondary)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().surfaceCard)
        }

        if (selection.hostId.length > 0) {
          Text('SSH')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontColor(this.palette().textSecondary)
        }

        Blank()

        if (this.onBrowseDirectory !== undefined) {
          Text('更换目录')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
            .padding({ left: 6, right: 6, top: 6, bottom: 6 })
            .onClick(() => {
              this.triggerBrowseDirectory(selection.hostId, selection.hostLabel, selection.path);
            })
        }

        if (this.onClearCustomDirectory !== undefined) {
          Text('清除')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
            .lineHeight(scaleChromeLineHeight(15, this.fontScale))
            .fontColor(this.palette().textTertiary)
            .padding({ left: 6, right: 4, top: 6, bottom: 6 })
            .onClick(() => {
              if (this.onClearCustomDirectory !== undefined) {
                this.onClearCustomDirectory();
              }
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 10, bottom: 10 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().selectionFill)
    .border({ width: 1, color: this.palette().accentBlue })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: KimiSpacing.SM }) {
      Column({ space: 2 }) {
        Text('新建远程会话')
          .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.fontScale))
          .lineHeight(scaleLineHeight(21, this.fontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .width('100%')
        Text('选择工作区、SSH 主机或自由浏览电脑文件夹；标题可留空，由电脑端自动生成。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
          .lineHeight(scaleLineHeight(16, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .maxLines(2)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      TextInput({ text: this.title, placeholder: '会话标题（选填），例如「Phase 3 视觉定稿」' })
        .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .placeholderFont({ size: scaleFontSize(KimiTypography.BODY, this.fontScale) })
        .backgroundColor(this.palette().surfaceSubtle)
        .borderRadius(KimiRadius.SM)
        .constraintSize({ minHeight: 44 })
        .width('100%')
        .maxLength(64)
        .enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => {
          this.title = value;
          if (this.onTitleChanged !== undefined) {
            this.onTitleChanged(value);
          }
        })
        .onSubmit(() => {
          this.submit();
        })

      Scroll() {
        Column({ space: KimiSpacing.XS }) {
          this.renderBrowseDirectoryEntry()

          if (this.customDirectory !== undefined) {
            this.renderCustomDirectoryCard(this.customDirectory)
          }

          DevicesSectionLabel({
            label: '运行目标',
            trailingLabel: this.targets.length > 0 ? `${this.targets.length} 个可用` : '暂无可用目标',
            color: this.palette().textTertiary,
            trailingColor: this.palette().textTertiary,
            fontScale: this.fontScale
          })

          if (this.targets.length === 0) {
            Text(this.customDirectory !== undefined
              ? '已选自定义电脑目录，可直接开始新会话。'
              : '当前电脑暂无已注册工作区，可点击上方「浏览电脑文件夹…」选择或新建目录。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
              .lineHeight(scaleLineHeight(16, this.fontScale))
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding(KimiSpacing.XS)
              .borderRadius(KimiRadius.XS)
              .backgroundColor(this.palette().surfaceSubtle)
          } else {
            Column({ space: 4 }) {
              ForEach(this.targets, (target: SessionTargetOption, index: number) => {
                Row({ space: KimiSpacing.XS }) {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor(this.customDirectory === undefined && this.selectedIndex === index
                      ? this.palette().selectionIndicator
                      : this.palette().borderStrong)
                  Column({ space: 1 }) {
                    Text(target.label)
                      .fontSize(scaleFontSize(KimiTypography.CAPTION, this.fontScale))
                      .lineHeight(scaleLineHeight(18, this.fontScale))
                      .fontWeight(this.customDirectory === undefined && this.selectedIndex === index
                        ? FontWeight.Medium
                        : FontWeight.Regular)
                      .fontColor(this.palette().textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(target.detail)
                      .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
                      .lineHeight(scaleLineHeight(15, this.fontScale))
                      .fontColor(this.palette().textTertiary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (target.hostId.length > 0) {
                    Text('SSH')
                      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
                      .lineHeight(scaleChromeLineHeight(15, this.fontScale))
                      .fontColor(this.palette().textSecondary)
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: KimiRowHeight.COMPACT })
                .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, top: 8, bottom: 8 })
                .borderRadius(KimiRadiusScale.SMALL)
                .attributeModifier(new RowPressFeedback(this.isDark,
                  this.customDirectory === undefined && this.selectedIndex === index
                    ? this.palette().selectionFill
                    : this.palette().surfaceSubtle))
                .onClick(() => {
                  this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                    this.selectedIndex = index;
                    if (this.customDirectory !== undefined && this.onClearCustomDirectory !== undefined) {
                      this.onClearCustomDirectory();
                    }
                  });
                })
              }, (target: SessionTargetOption, index: number) =>
                `${target.key}#${this.customDirectory === undefined && this.selectedIndex === index ? 's' : 'u'}`)
            }
            .width('100%')
          }

          if (this.errorText.length > 0) {
            Text(this.errorText)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.fontScale))
              .lineHeight(scaleLineHeight(16, this.fontScale))
              .fontColor(this.palette().dangerRed)
              .maxLines(2)
              .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .constraintSize({ maxHeight: this.maxContentHeightVp })
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)

      Row({ space: KimiSpacing.XS }) {
        Blank()
        Button('取消')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
          .fontColor(this.palette().textSecondary)
          .backgroundColor(this.palette().surfaceSubtle)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 38 })
          .padding({ left: 16, right: 16 })
          .onClick(() => {
            if (this.onCancel !== undefined) {
              this.onCancel();
            }
          })
        Button(this.busy ? '创建中…' : '开始新会话')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .backgroundColor(this.palette().primaryBrand)
          .borderRadius(KimiRadius.PILL)
          .constraintSize({ minHeight: 38 })
          .padding({ left: 18, right: 18 })
          .enabled(this.canCreate())
          .opacity(this.canCreate() ? 1 : 0.45)
          .onClick(() => {
            this.submit();
          })
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: this.maxPanelHeightVp })
    .padding(KimiSpacing.LG)
    .alignItems(HorizontalAlign.Start)
  }
}

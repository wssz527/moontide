import {
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  RowPressFeedback,
  getKimiPalette,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AgentRuntimeState, SkillItem } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  RankedSkillSuggestion,
  SkillHighlightSegment,
  rankAndFilterSkills
} from '../../models/ChatSlashSkillModels';
import { ComposerPanelStatus } from './ComposerSheetPanels';

const SKILL_PREVIEW_COUNT: number = 6;

export class ModeTileSpec {
  readonly key: string;
  readonly label: string;
  readonly hint: string;
  readonly active: boolean;

  constructor(key: string, label: string, hint: string, active: boolean) {
    this.key = key;
    this.label = label;
    this.hint = hint;
    this.active = active;
  }
}

@ComponentV2
struct SkillRowView {
  @Require @Param entry: RankedSkillSuggestion;
  @Param busy: boolean = false;
  @Param dimmed: boolean = false;
  @Param isDark: boolean = false;
  @Param onActivate?: (name: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  build() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.wand_and_stars'))
        .fontSize(14)
        .fontColor([this.entry.isRecent ? this.palette().accentBlue : this.palette().textSecondary])
        .flexShrink(0)
      Column({ space: 2 }) {
        Row({ space: 6 }) {
          Text() {
            ForEach(this.entry.nameSegments, (seg: SkillHighlightSegment) => {
              Span(seg.text)
                .fontColor(seg.matched ? this.palette().accentBlue : this.palette().textPrimary)
                .fontWeight(seg.matched ? FontWeight.Bold : FontWeight.Medium)
            }, (seg: SkillHighlightSegment, idx: number) => `${idx}-${seg.matched ? 1 : 0}-${seg.text}`)
          }
          .fontSize(scaleFontSize(13, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)

          if (this.entry.isRecent) {
            Text('最近')
              .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accentBlue)
              .padding({ left: 6, right: 6, top: 1, bottom: 1 })
              .borderRadius(KimiRadiusScale.PILL)
              .backgroundColor(this.palette().accentBlueSoft)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.entry.skill.description.length > 0) {
          Text() {
            ForEach(this.entry.descriptionSegments, (seg: SkillHighlightSegment) => {
              Span(seg.text)
                .fontColor(seg.matched ? this.palette().accentBlue : this.palette().textTertiary)
                .fontWeight(seg.matched ? FontWeight.Medium : FontWeight.Regular)
            }, (seg: SkillHighlightSegment, idx: number) => `${idx}-${seg.matched ? 1 : 0}-${seg.text}`)
          }
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (this.busy) {
        LoadingProgress()
          .width(13)
          .height(13)
          .color(this.palette().textSecondary)
      } else {
        Text('激活')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .flexShrink(0)
      }
    }
    .width('100%')
    .constraintSize({ minHeight: 40 })
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
    .opacity(this.dimmed ? 0.55 : 1)
    .enabled(!this.dimmed)
    .onClick(() => {
      if (this.onActivate !== undefined) {
        this.onActivate(this.entry.skill.name);
      }
    })
  }
}

@ComponentV2
export struct ComposerActionSheet {
  @Param isDark: boolean = false;
  @Require @Param runtime: AgentRuntimeState;
  @Require @Param skills: SkillItem[];
  @Param recentSkillIds: string[] = [];
  @Param initialSkillQuery: string = '';
  @Param skillsLoading: boolean = false;
  @Param sheetBusy: string = '';
  @Param writeEnabled: boolean = true;
  @Param writeDisabledReason: string = '';
  @Param statusMessage: string = '';
  @Param focusSkills: boolean = false;
  @Param showSessionMention: boolean = true;
  @Param onOpenComputerFiles?: () => void = undefined;
  @Param onOpenPhoneUpload?: () => void = undefined;
  @Param onOpenSessionMentions?: () => void = undefined;
  @Param onActivateSkill?: (name: string) => void = undefined;
  @Param onToggleMode?: (value: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private skillsExpanded: boolean = false;
  @Local private skillQuery: string = '';

  aboutToAppear(): void {
    if (this.initialSkillQuery.length > 0) {
      this.skillQuery = this.initialSkillQuery;
    }
  }

  @Monitor('initialSkillQuery')
  onInitialSkillQueryChanged(): void {
    this.skillQuery = this.initialSkillQuery;
  }

  @Computed
  get computedRankedSkills(): RankedSkillSuggestion[] {
    const recents: string[] = this.recentSkillIds.length > 0
      ? this.recentSkillIds
      : this.prefs.recentSkillIds;
    return rankAndFilterSkills(this.skills, this.skillQuery, recents);
  }

  @Computed
  get computedVisibleSkills(): RankedSkillSuggestion[] {
    const ranked: RankedSkillSuggestion[] = this.computedRankedSkills;
    if (this.skillQuery.trim().length > 0 || this.skillsExpanded || ranked.length <= SKILL_PREVIEW_COUNT) {
      return ranked;
    }
    return ranked.slice(0, SKILL_PREVIEW_COUNT);
  }

  private visibleSkills(): RankedSkillSuggestion[] {
    return this.computedVisibleSkills;
  }

  private hiddenSkillCount(): number {
    if (this.skillQuery.trim().length > 0) {
      return 0;
    }
    return this.skills.length > SKILL_PREVIEW_COUNT ? this.skills.length - SKILL_PREVIEW_COUNT : 0;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private modeTiles(): ModeTileSpec[] {
    return [
      new ModeTileSpec('plan', 'Plan', '先做计划', this.runtime.planMode),
      new ModeTileSpec('goal', 'Goal', '推进目标', this.runtime.goal !== undefined),
      new ModeTileSpec('swarm', 'Swarm', '子代理并行', this.runtime.swarmMode),
      new ModeTileSpec('tower', 'Tower', '编排任务', this.runtime.towerMode)
    ];
  }

  private modeTone(tile: ModeTileSpec): string {
    return tile.active ? this.palette().textPrimary : this.palette().textSecondary;
  }

  private modeFill(tile: ModeTileSpec): string {
    return tile.active ? this.palette().selectionFill : this.palette().surfaceSubtle;
  }

  private isTileBusy(tile: ModeTileSpec): boolean {
    return this.sheetBusy === tile.key;
  }

  @Builder
  private fileAction(label: string, hint: string, symbol: Resource, onTap: () => void): void {
    Column({ space: 5 }) {
      Row({ space: 7 }) {
        SymbolGlyph(symbol)
          .fontSize(18)
          .fontColor([this.palette().textSecondary])
          .flexShrink(0)
        Text(label)
          .fontSize(scaleFontSize(KimiTypography.CAPTION + 1, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')

      Text(hint)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
    .opacity(this.sheetBusy.length > 0 ? 0.55 : 1)
    .enabled(this.sheetBusy.length === 0)
    .onClick(onTap)
  }

  @Builder
  private modeTile(tile: ModeTileSpec): void {
    Column({ space: 2 }) {
      Stack({ alignContent: Alignment.Center }) {
        Text(tile.label)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(tile.active ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.modeTone(tile))
          .maxLines(1)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ left: 12, right: 12 })
        Row() {
          Blank()
          if (this.isTileBusy(tile)) {
            LoadingProgress()
              .size({ width: 10, height: 10 })
              .color(this.palette().textSecondary)
          } else if (tile.active) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(9)
              .fontColor([this.palette().selectionIndicator])
          }
        }
        .width('100%')
        .padding({ right: 4 })
      }
      .width('100%')
      .height(18)

      Text(tile.hint)
        .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ left: 4, right: 4 })
    }
    .layoutWeight(1)
    .constraintSize({ minHeight: 44 })
    .padding({ top: 4, bottom: 4 })
    .justifyContent(FlexAlign.Center)
    .borderRadius(KimiRadiusScale.SMALL)
    .attributeModifier(new RowPressFeedback(this.isDark, this.modeFill(tile)))
    .animation({ curve: MotionCurves.springMicro() })
    .opacity(!this.writeEnabled || (this.sheetBusy.length > 0 && !this.isTileBusy(tile)) ? 0.55 : 1)
    .enabled(this.writeEnabled && this.sheetBusy.length === 0)
    .onClick(() => {
      if (this.writeEnabled && this.onToggleMode !== undefined) {
        this.onToggleMode(tile.key);
      }
    })
  }

  @Builder
  private renderSkillsSearchBar(): void {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(14)
        .fontColor([this.palette().textTertiary])
        .flexShrink(0)
      TextInput({ text: this.skillQuery, placeholder: '搜索 Skill 名称或用途…' })
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .backgroundColor(Color.Transparent)
        .padding({ left: 0, right: 0, top: 4, bottom: 4 })
        .height(32)
        .defaultFocus(this.focusSkills)
        .layoutWeight(1)
        .onChange((value: string) => {
          this.skillQuery = value;
        })
      if (this.skillQuery.length > 0) {
        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.palette().textTertiary])
        }
        .width(28)
        .height(28)
        .justifyContent(FlexAlign.Center)
        .borderRadius(KimiRadiusScale.PILL)
        .accessibilityText('清空 Skill 搜索')
        .onClick(() => {
          this.skillQuery = '';
        })
      }
    }
    .width('100%')
    .padding({ left: 10, right: 6, top: 2, bottom: 2 })
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({
      width: 0.5,
      color: this.focusSkills ? this.palette().accentBlue : this.palette().borderHairline
    })
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        this.fileAction('选择电脑文件', '最近改动 · 目录 · 搜索', $r('sys.symbol.folder'), () => {
          if (this.onOpenComputerFiles !== undefined) {
            this.onOpenComputerFiles();
          }
        })
        this.fileAction('上传手机文件', '截图 · 日志 · PDF', $r('sys.symbol.paperclip'), () => {
          if (this.onOpenPhoneUpload !== undefined) {
            this.onOpenPhoneUpload();
          }
        })
      }
      .width('100%')

      if (this.showSessionMention) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.message_on_message'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
            .flexShrink(0)
          Column({ space: 2 }) {
            Text('引用会话')
              .fontSize(scaleFontSize(KimiTypography.CAPTION + 1, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
              .width('100%')
            Text('把其他会话上下文附到下条消息')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .borderRadius(KimiRadiusScale.SMALL)
        .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
        .onClick(() => {
          if (this.onOpenSessionMentions !== undefined) {
            this.onOpenSessionMentions();
          }
        })
      }

      Row({ space: 8 }) {
        Text('任务模式')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textTertiary)
        ComposerPanelStatus({ isDark: this.isDark, busy: this.sheetBusy.length > 0, message: this.statusMessage })
          .layoutWeight(1)
      }
      .width('100%')
      .constraintSize({ minHeight: 20 })

      Row({ space: 6 }) {
        ForEach(this.modeTiles(), (tile: ModeTileSpec) => {
          this.modeTile(tile)
        }, (tile: ModeTileSpec) => `mode-tile-${tile.key}`)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('Skills')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.focusSkills ? this.palette().textPrimary : this.palette().textSecondary)
        Blank()
        Text(this.skillsLoading
          ? '加载中…'
          : (this.skillQuery.trim().length > 0
            ? `${this.computedRankedSkills.length}/${this.skills.length} 个`
            : `${this.skills.length} 个`))
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .margin({ top: 4 })

      if (this.skills.length > 0) {
        this.renderSkillsSearchBar()
      }

      if (this.skills.length === 0) {
        Text(this.skillsLoading ? '正在读取会话 Skills…' : '当前会话没有可用 Skill')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
          .padding({ top: 4, bottom: 4 })
      } else if (this.visibleSkills().length === 0) {
        Row({ space: 8 }) {
          Text('没有匹配的 Skill')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textTertiary)
            .layoutWeight(1)
          Text('清空搜索')
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().accentLink)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(KimiRadiusScale.PILL)
            .backgroundColor(this.palette().surfaceSubtle)
            .onClick(() => {
              this.skillQuery = '';
            })
        }
        .width('100%')
        .padding({ top: 6, bottom: 6 })
        .alignItems(VerticalAlign.Center)
      } else {
        Column({ space: 4 }) {
          Repeat<RankedSkillSuggestion>(this.visibleSkills())
            .each((repeatItem: RepeatItem<RankedSkillSuggestion>) => {
              SkillRowView({
                entry: repeatItem.item,
                busy: this.sheetBusy === `skill:${repeatItem.item.skill.name}`,
                dimmed: !this.writeEnabled ||
                  (this.sheetBusy.length > 0 && this.sheetBusy !== `skill:${repeatItem.item.skill.name}`),
                isDark: this.isDark,
                onActivate: (name: string) => {
                  if (this.writeEnabled && this.onActivateSkill !== undefined) {
                    this.onActivateSkill(name);
                  }
                }
              })
            })
            .key((item: RankedSkillSuggestion) =>
              `sheet-skill-${item.skill.name}:${item.skill.path}:${item.isRecent ? 1 : 0}:${this.skillQuery}`)

          if (this.skillQuery.trim().length === 0 && !this.skillsExpanded && this.hiddenSkillCount() > 0) {
            Row() {
              Text(`展开全部 ${this.skills.length} 个 Skill`)
                .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .attributeModifier(new RowPressFeedback(this.isDark))
            .onClick(() => {
              this.skillsExpanded = true;
            })
          } else if (this.skillQuery.trim().length === 0 && this.skillsExpanded &&
            this.skills.length > SKILL_PREVIEW_COUNT) {
            Row() {
              Text('收起 Skill 列表')
                .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontColor(this.palette().textTertiary)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .attributeModifier(new RowPressFeedback(this.isDark))
            .onClick(() => {
              this.skillsExpanded = false;
            })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 14, bottom: KimiSpacing.MD })
  }
}

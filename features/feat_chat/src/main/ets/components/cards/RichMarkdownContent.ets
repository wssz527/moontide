import {
  SelectionContainer,
  SelectionContainerAttribute,
  SelectionContainerController,
  SelectionContainerEditMenuOptions,
  SelectionContainerTextJoinStyle
} from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { deviceInfo, pasteboard } from '@kit.BasicServicesKit';
import {
  AppFontScaleKey,
  BreakpointState,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiTypography,
  MotionCurves,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  classifyCodeFenceForSmartUi,
  SmartUiRendererKind,
  WorkspaceFocusStore
} from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import { ChatContextImageItem, buildMarkdownContextImage } from '../../models/ChatContextImages';
import {
  ChatInlineRun,
  ChatMarkdownDocument,
  ChatTableCell,
  ChatTableColumnAlign,
  ChatTableRow,
  ChatTextLine,
  ChatTextSegment,
  buildChatTextLines,
  codeColumnCount,
  effectiveTableColumnWidth,
  headingFontSize,
  parseChatMarkdownIncremental
} from '../../models/ChatTextSegments';
import { shouldWrapCodeFenceLanguage } from '../../models/ChatSlashSkillModels';
import { ContextImageGrid } from './ContextImageThumbnail';
import {
  LinkOpenOutcome,
  asAbilityContext,
  linkFailureHint,
  openChatWorkspaceFile,
  openExternalLink
} from './LinkOpener';
import {
  SelectionActionKind,
  buildContainerSelectionEditMenu,
  buildSelectionEditMenu,
  canUseSelectionContainer,
  createSelectionContainerController,
  selectionActionNotice
} from './SelectionActions';

export type RichSelectionMode = 'none' | 'container' | 'fallback';

const COPY_FEEDBACK_MS: number = 1600;
const DEFAULT_FONT: string = 'HarmonyOS Sans';
const MONO_FONT: string = 'HarmonyOS Sans Mono';
const CODE_CHAR_WIDTH_VP: number = 7.4;
const CODE_MIN_WIDTH_VP: number = 240;
const HORIZONTAL_RULE_LINE: RegExp = /^(?:-\s*){3,}$|^(?:\*\s*){3,}$|^(?:_\s*){3,}$/;

function isBoldItalicRun(run: ChatInlineRun): boolean {
  const kind: string = run.kind;
  return kind === 'bold_italic';
}

function isMergeableParagraphLine(line: ChatTextLine): boolean {
  if (line.isBlockGap || line.headingLevel > 0 || line.quoteDepth > 0 || line.listMarker.length > 0) {
    return false;
  }
  const trimmed: string = line.plainText.trim();
  return trimmed.length > 0 && !HORIZONTAL_RULE_LINE.test(trimmed);
}

class RichFallbackTextGroup {
  readonly key: string;
  readonly line?: ChatTextLine;
  readonly paragraphLines: ChatTextLine[];

  constructor(key: string, line?: ChatTextLine, paragraphLines: ChatTextLine[] = []) {
    this.key = key;
    this.line = line;
    this.paragraphLines = paragraphLines;
  }
}

class RichParagraphSpanEntry {
  readonly key: string;
  readonly run: ChatInlineRun;

  constructor(key: string, run: ChatInlineRun) {
    this.key = key;
    this.run = run;
  }
}

@ObservedV2
class RichRenderBlock {
  readonly key: string;
  @Trace segment?: ChatTextSegment;
  @Trace lines: ChatTextLine[] = [];
  @Trace fallbackGroups: RichFallbackTextGroup[] = [];
  @Trace images: ChatContextImageItem[] = [];
  @Trace contentRevision: number = 0;

  constructor(
    key: string,
    segment?: ChatTextSegment,
    images: ChatContextImageItem[] = [],
    lines: ChatTextLine[] = [],
    fallbackGroups: RichFallbackTextGroup[] = []
  ) {
    this.key = key;
    this.segment = segment;
    this.images = images;
    this.lines = lines;
    this.fallbackGroups = fallbackGroups;
  }
}

function buildFallbackGroupsFromLines(lines: ChatTextLine[]): RichFallbackTextGroup[] {
  const groups: RichFallbackTextGroup[] = [];
  let paragraphBatch: ChatTextLine[] = [];

  const flushParagraph = (): void => {
    if (paragraphBatch.length === 0) {
      return;
    }
    if (paragraphBatch.length === 1) {
      const single: ChatTextLine = paragraphBatch[0];
      groups.push(new RichFallbackTextGroup(
        `${single.key}-${single.headingLevel}-${single.quoteDepth}`,
        single
      ));
    } else {
      groups.push(new RichFallbackTextGroup(
        `${paragraphBatch[0].key}-pg-${paragraphBatch.length}`,
        undefined,
        paragraphBatch
      ));
    }
    paragraphBatch = [];
  };

  for (let i = 0; i < lines.length; i++) {
    const line: ChatTextLine = lines[i];
    if (isMergeableParagraphLine(line)) {
      paragraphBatch.push(line);
      continue;
    }
    flushParagraph();
    groups.push(new RichFallbackTextGroup(
      `${line.key}-${line.headingLevel}-${line.quoteDepth}`,
      line
    ));
  }
  flushParagraph();
  return groups;
}

@ComponentV2
export struct RichSelectablePlainText {
  @Param text: string = '';
  @Param fontSize: number = 13;
  @Param lineHeight: number = 20;
  @Param fontColor: string = '';
  @Param fontFamily: string = DEFAULT_FONT;
  @Param fontStyle: FontStyle = FontStyle.Normal;
  @Param textAlign: TextAlign = TextAlign.Start;
  @Param wordBreak: WordBreak = WordBreak.BREAK_WORD;
  @Param maxLines: number = 0;
  @Param widthVp: number = 0;
  @Param minWidthFull: boolean = false;
  @Param selectionMode: RichSelectionMode = 'fallback';
  @Require @Param focus: WorkspaceFocusStore;
  @Param sourceLabel: string = '';
  @Param onSelectionAction?: (kind: SelectionActionKind) => void = undefined;

  private readonly textController: TextController = new TextController();

  private displayText(): string {
    return this.text.length > 0 ? this.text : ' ';
  }

  private resolvedFamily(): string {
    return this.fontFamily.length > 0 ? this.fontFamily : DEFAULT_FONT;
  }

  private editMenu(): EditMenuOptions {
    return buildSelectionEditMenu(
      this.text,
      this.textController,
      this.focus,
      this.sourceLabel,
      this.onSelectionAction
    );
  }

  @Builder
  private renderFallbackBounded(): void {
    Text(this.displayText(), { controller: this.textController })
      .fontSize(this.fontSize)
      .lineHeight(this.lineHeight)
      .fontFamily(this.resolvedFamily())
      .fontStyle(this.fontStyle)
      .fontColor(this.fontColor)
      .textAlign(this.textAlign)
      .wordBreak(this.wordBreak)
      .maxLines(this.maxLines)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .copyOption(CopyOptions.LocalDevice)
      .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
      .editMenuOptions(this.editMenu())
      .width('100%')
  }

  @Builder
  private renderFallbackFull(): void {
    if (this.widthVp > 0) {
      Text(this.displayText(), { controller: this.textController })
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.LocalDevice)
        .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
        .editMenuOptions(this.editMenu())
        .width(this.widthVp)
        .constraintSize({ minWidth: this.minWidthFull ? '100%' : 0 })
    } else if (this.minWidthFull) {
      Text(this.displayText(), { controller: this.textController })
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.LocalDevice)
        .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
        .editMenuOptions(this.editMenu())
        .constraintSize({ minWidth: '100%' })
    } else {
      Text(this.displayText(), { controller: this.textController })
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.LocalDevice)
        .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
        .editMenuOptions(this.editMenu())
        .width('100%')
    }
  }

  @Builder
  private renderContainerText(): void {
    if (this.widthVp > 0) {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .width(this.widthVp)
        .constraintSize({ minWidth: this.minWidthFull ? '100%' : 0 })
    } else if (this.minWidthFull) {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .constraintSize({ minWidth: '100%' })
    } else {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .width('100%')
    }
  }

  @Builder
  private renderStaticText(): void {
    if (this.widthVp > 0) {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.None)
        .textSelectable(TextSelectableMode.UNSELECTABLE)
        .width(this.widthVp)
        .constraintSize({ minWidth: this.minWidthFull ? '100%' : 0 })
    } else if (this.minWidthFull) {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.None)
        .textSelectable(TextSelectableMode.UNSELECTABLE)
        .constraintSize({ minWidth: '100%' })
    } else {
      Text(this.displayText())
        .fontSize(this.fontSize)
        .lineHeight(this.lineHeight)
        .fontFamily(this.resolvedFamily())
        .fontStyle(this.fontStyle)
        .fontColor(this.fontColor)
        .textAlign(this.textAlign)
        .wordBreak(this.wordBreak)
        .copyOption(CopyOptions.None)
        .textSelectable(TextSelectableMode.UNSELECTABLE)
        .width('100%')
    }
  }

  build() {
    if (this.selectionMode === 'fallback') {
      if (this.maxLines > 0) {
        this.renderFallbackBounded()
      } else {
        this.renderFallbackFull()
      }
    } else if (this.selectionMode === 'container') {
      this.renderContainerText()
    } else {
      this.renderStaticText()
    }
  }
}

@ComponentV2
export struct RichInlineTitleText {
  @Param text: string = '';
  @Param isDark: boolean = false;
  @Param fontSize: number = KimiTypography.TITLE_SM;
  @Param lineHeight: number = 22;
  @Param maxLines: number = 2;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private inlineRuns(): ChatInlineRun[] {
    const lines: ChatTextLine[] = buildChatTextLines(this.text, 'title');
    const runs: ChatInlineRun[] = [];
    for (let i = 0; i < lines.length; i++) {
      const line: ChatTextLine = lines[i];
      if (line.isBlockGap || line.runs.length === 0) {
        continue;
      }
      if (runs.length > 0) {
        runs.push(new ChatInlineRun('plain', ' '));
      }
      for (let j = 0; j < line.runs.length; j++) {
        runs.push(line.runs[j]);
      }
    }
    return runs;
  }

  build() {
    Text() {
      ForEach(this.inlineRuns(), (run: ChatInlineRun, index: number) => {
        if (run.kind === 'inline_code') {
          Span(run.text)
            .fontSize(Math.max(11, this.fontSize - 1.5))
            .fontFamily(MONO_FONT)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textStrong)
            .textBackgroundStyle({
              color: this.palette().surfaceSubtle,
              radius: KimiRadius.XS
            })
        } else if (run.kind === 'italic' || isBoldItalicRun(run)) {
          Span(run.text)
            .fontSize(this.fontSize)
            .fontStyle(FontStyle.Italic)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textStrong)
        } else if (run.kind === 'strikethrough') {
          Span(run.text)
            .fontSize(this.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textTertiary)
            .decoration({ type: TextDecorationType.LineThrough, color: this.palette().textTertiary })
        } else if (run.kind === 'math') {
          Span(run.text)
            .fontSize(this.fontSize)
            .fontStyle(FontStyle.Italic)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textStrong)
        } else if (run.isLink) {
          Span(run.text)
            .fontSize(this.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().accentLink)
        } else {
          Span(run.text)
            .fontSize(this.fontSize)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textStrong)
        }
      }, (run: ChatInlineRun, index: number) => `rt-${index}-${run.kind}-${run.text.length}`)
    }
    .fontSize(this.fontSize)
    .lineHeight(this.lineHeight)
    .fontWeight(FontWeight.Medium)
    .fontColor(this.palette().textStrong)
    .maxLines(this.maxLines)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .wordBreak(WordBreak.BREAK_WORD)
    .width('100%')
  }
}

@ComponentV2
export struct RichInlineLineView {
  @Require @Param line: ChatTextLine;
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param bodyFontSize: number = KimiTypography.TITLE_SM;
  @Param bodyLineHeight: number = 24;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Param compactHeadings: boolean = false;
  @Param mutedTone: boolean = false;
  @Param selectionMode: RichSelectionMode = 'none';
  @Param sourceLabel: string = '';
  @Param onOpenLink?: (link: string) => void = undefined;
  @Param onSelectionAction?: (kind: SelectionActionKind) => void = undefined;

  private readonly textController: TextController = new TextController();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private headingSize(level: number): number {
    if (this.compactHeadings) {
      if (level <= 1) {
        return Math.max(this.bodyFontSize + 2, 14);
      }
      if (level === 2) {
        return Math.max(this.bodyFontSize + 1, 13);
      }
      return this.bodyFontSize;
    }
    return scaleFontSize(headingFontSize(level), this.fontScale, 28);
  }

  private effectiveFontSize(): number {
    const level: number = this.line.headingLevel;
    return level > 0 ? this.headingSize(level) : this.bodyFontSize;
  }

  private effectiveLineHeight(): number {
    const level: number = this.line.headingLevel;
    if (level <= 0) {
      return this.bodyLineHeight;
    }
    if (this.compactHeadings) {
      return this.bodyLineHeight + (level <= 1 ? 3 : 2);
    }
    if (level <= 1) {
      return scaleLineHeight(28, this.fontScale, 36);
    }
    if (level === 2) {
      return scaleLineHeight(26, this.fontScale, 34);
    }
    return scaleLineHeight(24, this.fontScale, 32);
  }

  private strongColor(): string {
    return this.mutedTone ? this.palette().textPrimary : this.palette().textStrong;
  }

  private baseTextColor(): string {
    if (this.line.headingLevel > 0) {
      return this.strongColor();
    }
    if (this.line.quoteDepth > 0 || this.mutedTone) {
      return this.palette().textSecondary;
    }
    return this.palette().textPrimary;
  }

  private listMarkerColor(): string {
    if (this.line.listMarker === '☑') {
      return this.palette().successGreen;
    }
    return this.palette().textTertiary;
  }

  private defaultWeight(): FontWeight {
    return this.line.headingLevel > 0 ? FontWeight.Medium : FontWeight.Normal;
  }

  private handleRunClick(run: ChatInlineRun): void {
    const target: string = run.effectiveTarget;
    if (target.length === 0) {
      return;
    }
    if (run.kind === 'file') {
      openChatWorkspaceFile(this.focus, this.sessionId, target);
      return;
    }
    if (this.onOpenLink !== undefined) {
      this.onOpenLink(target);
    }
  }

  private markerPrefix(): string {
    if (this.line.listMarker.length === 0) {
      return '';
    }
    return this.line.listMarker === '☑' ? '☑\uFE0E ' : `${this.line.listMarker} `;
  }

  private selectableLineText(): string {
    if (this.line.listMarker === '☑') {
      return `☑\uFE0E ${this.line.plainText}`;
    }
    return this.line.renderedText;
  }

  private lineEditMenu(): EditMenuOptions {
    return buildSelectionEditMenu(
      this.selectableLineText(),
      this.textController,
      this.focus,
      this.sourceLabel,
      this.onSelectionAction
    );
  }

  @Builder
  private renderSpans(): void {
    if (this.line.listMarker.length > 0) {
      Span(this.markerPrefix())
        .fontSize(this.effectiveFontSize())
        .lineHeight(this.effectiveLineHeight())
        .fontWeight(this.line.listMarker === '☑' ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.listMarkerColor())
    }
    ForEach(this.line.runs, (run: ChatInlineRun, index: number) => {
      if (run.isLink) {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontWeight(this.defaultWeight())
          .fontColor(this.palette().accentLink)
          .decoration({ type: TextDecorationType.Underline, color: this.palette().accentLink })
          .onClick(() => {
            this.handleRunClick(run);
          })
      } else if (run.kind === 'heading') {
        Span(run.text)
          .fontSize(this.headingSize(run.level > 0 ? run.level : this.line.headingLevel))
          .lineHeight(this.effectiveLineHeight())
          .fontWeight(FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (isBoldItalicRun(run)) {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.line.headingLevel > 0 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (run.kind === 'bold') {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontWeight(this.line.headingLevel > 0 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (run.kind === 'italic') {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.defaultWeight())
          .fontColor(this.baseTextColor())
      } else if (run.kind === 'strikethrough') {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontWeight(this.defaultWeight())
          .fontColor(this.palette().textTertiary)
          .decoration({ type: TextDecorationType.LineThrough, color: this.palette().textTertiary })
      } else if (run.kind === 'inline_code') {
        Span(run.text)
          .fontSize(Math.max(11, this.effectiveFontSize() - 2))
          .fontFamily(MONO_FONT)
          .fontColor(this.palette().textPrimary)
          .textBackgroundStyle({
            color: this.palette().surfaceSubtle,
            radius: KimiRadius.XS
          })
      } else if (run.kind === 'math') {
        Span(run.text)
          .fontSize(Math.max(11.5, this.effectiveFontSize() - 1))
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.defaultWeight())
          .fontColor(this.strongColor())
          .textBackgroundStyle({
            color: this.palette().surfaceSubtle,
            radius: KimiRadius.XS
          })
      } else {
        Span(run.text)
          .fontSize(this.effectiveFontSize())
          .lineHeight(this.effectiveLineHeight())
          .fontWeight(this.defaultWeight())
          .fontColor(this.baseTextColor())
      }
    }, (run: ChatInlineRun, index: number) =>
      `${this.line.key}-r-${index}-${run.kind}-${run.text.length}-${run.effectiveTarget.length}`)
  }

  @Builder
  private renderLineText(): void {
    if (this.selectionMode === 'fallback') {
      Text('', { controller: this.textController }) {
        this.renderSpans()
      }
      .width('100%')
      .fontSize(this.effectiveFontSize())
      .lineHeight(this.effectiveLineHeight())
      .fontWeight(this.defaultWeight())
      .fontColor(this.baseTextColor())
      .wordBreak(WordBreak.BREAK_WORD)
      .copyOption(CopyOptions.LocalDevice)
      .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
      .editMenuOptions(this.lineEditMenu())
    } else if (this.selectionMode === 'container') {
      Text() {
        this.renderSpans()
      }
      .width('100%')
      .fontSize(this.effectiveFontSize())
      .lineHeight(this.effectiveLineHeight())
      .fontWeight(this.defaultWeight())
      .fontColor(this.baseTextColor())
      .wordBreak(WordBreak.BREAK_WORD)
    } else {
      Text() {
        this.renderSpans()
      }
      .width('100%')
      .fontSize(this.effectiveFontSize())
      .lineHeight(this.effectiveLineHeight())
      .fontWeight(this.defaultWeight())
      .fontColor(this.baseTextColor())
      .wordBreak(WordBreak.BREAK_WORD)
      .copyOption(CopyOptions.None)
      .textSelectable(TextSelectableMode.UNSELECTABLE)
    }
  }

  private quoteIndentVp(): number {
    const clamped: number = Math.min(this.line.quoteDepth, 3);
    return clamped > 1 ? (clamped - 1) * 8 : 0;
  }

  private topHeadingMargin(): number {
    const level: number = this.line.headingLevel;
    if (level <= 0) {
      return 0;
    }
    return level <= 2 ? 4 : 2;
  }

  build() {
    if (this.line.quoteDepth > 0) {
      Column() {
        this.renderLineText()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 10, top: 2, bottom: 2 })
      .margin({ left: this.quoteIndentVp(), top: this.topHeadingMargin() })
      .border({ width: { left: 2 }, color: this.palette().borderStrong })
    } else if (this.line.headingLevel > 0) {
      Column() {
        this.renderLineText()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .margin({ top: this.topHeadingMargin(), bottom: 1 })
    } else {
      this.renderLineText()
    }
  }
}

@ComponentV2
struct RichFallbackParagraphView {
  @Require @Param lines: ChatTextLine[];
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param bodyFontSize: number = KimiTypography.TITLE_SM;
  @Param bodyLineHeight: number = 24;
  @Param mutedTone: boolean = false;
  @Param sourceLabel: string = '';
  @Param onOpenLink?: (link: string) => void = undefined;
  @Param onSelectionAction?: (kind: SelectionActionKind) => void = undefined;

  private readonly textController: TextController = new TextController();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private strongColor(): string {
    return this.mutedTone ? this.palette().textPrimary : this.palette().textStrong;
  }

  private baseTextColor(): string {
    return this.mutedTone ? this.palette().textSecondary : this.palette().textPrimary;
  }

  private handleRunClick(run: ChatInlineRun): void {
    const target: string = run.effectiveTarget;
    if (target.length === 0) {
      return;
    }
    if (run.kind === 'file') {
      openChatWorkspaceFile(this.focus, this.sessionId, target);
      return;
    }
    if (this.onOpenLink !== undefined) {
      this.onOpenLink(target);
    }
  }

  private joinedRenderedText(): string {
    const parts: string[] = [];
    for (let i = 0; i < this.lines.length; i++) {
      parts.push(this.lines[i].renderedText);
    }
    return parts.join('\n');
  }

  private flattenedSpans(): RichParagraphSpanEntry[] {
    const entries: RichParagraphSpanEntry[] = [];
    for (let i = 0; i < this.lines.length; i++) {
      const line: ChatTextLine = this.lines[i];
      if (i > 0) {
        entries.push(new RichParagraphSpanEntry(`${line.key}-nl-${i}`, new ChatInlineRun('plain', '\n')));
      }
      for (let j = 0; j < line.runs.length; j++) {
        const run: ChatInlineRun = line.runs[j];
        entries.push(new RichParagraphSpanEntry(
          `${line.key}-r-${j}-${run.kind}-${run.text.length}-${run.effectiveTarget.length}`,
          run
        ));
      }
    }
    return entries;
  }

  private paragraphEditMenu(): EditMenuOptions {
    return buildSelectionEditMenu(
      this.joinedRenderedText(),
      this.textController,
      this.focus,
      this.sourceLabel,
      this.onSelectionAction
    );
  }

  @Builder
  private renderSpans(): void {
    ForEach(this.flattenedSpans(), (entry: RichParagraphSpanEntry) => {
      if (entry.run.isLink) {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.palette().accentLink)
          .decoration({ type: TextDecorationType.Underline, color: this.palette().accentLink })
          .onClick(() => {
            this.handleRunClick(entry.run);
          })
      } else if (isBoldItalicRun(entry.run)) {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontStyle(FontStyle.Italic)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (entry.run.kind === 'bold') {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (entry.run.kind === 'italic') {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontStyle(FontStyle.Italic)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.baseTextColor())
      } else if (entry.run.kind === 'strikethrough') {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.palette().textTertiary)
          .decoration({ type: TextDecorationType.LineThrough, color: this.palette().textTertiary })
      } else if (entry.run.kind === 'inline_code') {
        Span(entry.run.text)
          .fontSize(Math.max(11, this.bodyFontSize - 2))
          .fontFamily(MONO_FONT)
          .fontColor(this.palette().textPrimary)
          .textBackgroundStyle({
            color: this.palette().surfaceSubtle,
            radius: KimiRadius.XS
          })
      } else if (entry.run.kind === 'math') {
        Span(entry.run.text)
          .fontSize(Math.max(11.5, this.bodyFontSize - 1))
          .fontStyle(FontStyle.Italic)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.strongColor())
          .textBackgroundStyle({
            color: this.palette().surfaceSubtle,
            radius: KimiRadius.XS
          })
      } else {
        Span(entry.run.text)
          .fontSize(this.bodyFontSize)
          .lineHeight(this.bodyLineHeight)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.baseTextColor())
      }
    }, (entry: RichParagraphSpanEntry) => entry.key)
  }

  build() {
    Text('', { controller: this.textController }) {
      this.renderSpans()
    }
    .width('100%')
    .fontSize(this.bodyFontSize)
    .lineHeight(this.bodyLineHeight)
    .fontWeight(FontWeight.Normal)
    .fontColor(this.baseTextColor())
    .wordBreak(WordBreak.BREAK_WORD)
    .copyOption(CopyOptions.LocalDevice)
    .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
    .editMenuOptions(this.paragraphEditMenu())
  }
}

@ComponentV2
export struct RichTableCellView {
  @Require @Param cell: ChatTableCell;
  @Param alignMode: ChatTableColumnAlign = 'left';
  @Param isHeader: boolean = false;
  @Param isDark: boolean = false;
  @Param mutedTone: boolean = false;
  @Param fontSize: number = 13;
  @Param lineHeight: number = 20;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param selectionMode: RichSelectionMode = 'none';
  @Param sourceLabel: string = '';
  @Param onOpenLink?: (link: string) => void = undefined;
  @Param onSelectionAction?: (kind: SelectionActionKind) => void = undefined;

  private readonly textController: TextController = new TextController();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private cellPlainText(): string {
    const parts: string[] = [];
    for (let i = 0; i < this.cell.runs.length; i++) {
      parts.push(this.cell.runs[i].text);
    }
    return parts.join('');
  }

  private textAlignValue(): TextAlign {
    if (this.alignMode === 'center') {
      return TextAlign.Center;
    }
    if (this.alignMode === 'right') {
      return TextAlign.End;
    }
    return TextAlign.Start;
  }

  private strongColor(): string {
    return this.mutedTone ? this.palette().textPrimary : this.palette().textStrong;
  }

  private bodyColor(): string {
    if (this.isHeader) {
      return this.strongColor();
    }
    return this.mutedTone ? this.palette().textSecondary : this.palette().textPrimary;
  }

  private handleRunClick(run: ChatInlineRun): void {
    const target: string = run.effectiveTarget;
    if (target.length === 0) {
      return;
    }
    if (run.kind === 'file') {
      openChatWorkspaceFile(this.focus, this.sessionId, target);
      return;
    }
    if (this.onOpenLink !== undefined) {
      this.onOpenLink(target);
    }
  }

  private cellEditMenu(): EditMenuOptions {
    return buildSelectionEditMenu(
      this.cellPlainText(),
      this.textController,
      this.focus,
      this.sourceLabel,
      this.onSelectionAction
    );
  }

  @Builder
  private renderCellSpans(): void {
    ForEach(this.cell.runs, (run: ChatInlineRun, index: number) => {
      if (run.isLink) {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.palette().accentLink)
          .decoration({ type: TextDecorationType.Underline, color: this.palette().accentLink })
          .onClick(() => {
            this.handleRunClick(run);
          })
      } else if (isBoldItalicRun(run)) {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.isHeader ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (run.kind === 'bold') {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontWeight(this.isHeader ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.strongColor())
      } else if (run.kind === 'italic') {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.bodyColor())
      } else if (run.kind === 'strikethrough') {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.palette().textTertiary)
          .decoration({ type: TextDecorationType.LineThrough, color: this.palette().textTertiary })
      } else if (run.kind === 'inline_code') {
        Span(run.text)
          .fontSize(Math.max(11, this.fontSize - 1))
          .fontFamily(MONO_FONT)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.palette().textPrimary)
          .textBackgroundStyle({
            color: this.palette().surfaceHover,
            radius: KimiRadius.XS
          })
      } else if (run.kind === 'math') {
        Span(run.text)
          .fontSize(this.fontSize)
          .fontStyle(FontStyle.Italic)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.strongColor())
      } else {
        Span(run.text)
          .fontSize(this.fontSize)
          .lineHeight(this.lineHeight)
          .fontWeight(this.isHeader ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.bodyColor())
      }
    }, (run: ChatInlineRun, index: number) =>
      `${this.cell.key}-r-${index}-${run.kind}-${run.text.length}-${run.effectiveTarget.length}`)
  }

  build() {
    if (this.selectionMode === 'fallback') {
      Text('', { controller: this.textController }) {
        this.renderCellSpans()
      }
      .width('100%')
      .lineHeight(this.lineHeight)
      .textAlign(this.textAlignValue())
      .wordBreak(WordBreak.BREAK_WORD)
      .copyOption(CopyOptions.LocalDevice)
      .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
      .editMenuOptions(this.cellEditMenu())
    } else if (this.selectionMode === 'container') {
      Text() {
        this.renderCellSpans()
      }
      .width('100%')
      .lineHeight(this.lineHeight)
      .textAlign(this.textAlignValue())
      .wordBreak(WordBreak.BREAK_WORD)
    } else {
      Text() {
        this.renderCellSpans()
      }
      .width('100%')
      .lineHeight(this.lineHeight)
      .textAlign(this.textAlignValue())
      .wordBreak(WordBreak.BREAK_WORD)
      .copyOption(CopyOptions.None)
      .textSelectable(TextSelectableMode.UNSELECTABLE)
    }
  }
}

@ComponentV2
export struct RichMarkdownContent {
  @Param text: string = '';
  @Param contentKey: string = '';
  @Param isDark: boolean = false;
  @Require @Param focus: WorkspaceFocusStore;
  @Param sessionId: string = '';
  @Param hostId: string = '';
  @Param sourceLabel: string = '';
  @Param selectable: boolean = true;
  @Param bodyFontSize: number = KimiTypography.TITLE_SM;
  @Param bodyLineHeight: number = 24;
  @Param blockSpacing: number = 10;
  @Param compactHeadings: boolean = false;
  @Param mutedTone: boolean = false;
  @Param showBlockActions: boolean = true;
  @Param renderImages: boolean = false;
  @Param galleryImages: ChatContextImageItem[] = [];
  @Param onPreviewImage?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuoteImage?: (item: ChatContextImageItem) => void = undefined;
  @Param onNotice?: (message: string) => void = undefined;
  @Param onSelectionAction?: (kind: SelectionActionKind) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private copiedKey: string = '';

  private readonly supportsContainerSelection: boolean = canUseSelectionContainer();
  private readonly selectionController: SelectionContainerController | undefined =
    createSelectionContainerController();
  private feedbackTimer: number = -1;
  private disposed: boolean = false;
  private parsedDoc?: ChatMarkdownDocument;
  private cachedBlocks: RichRenderBlock[] = [];
  private cachedText: string = '';
  private cachedPrefix: string = '';
  private cachedSession: string = '';
  private cachedHost: string = '';
  private cachedRenderImages: boolean = false;
  private cachedInitialized: boolean = false;

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.feedbackTimer >= 0) {
      clearTimeout(this.feedbackTimer);
      this.feedbackTimer = -1;
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private scaledBodyFontSize(): number {
    return scaleFontSize(this.bodyFontSize, this.prefs.appFontScale);
  }

  private scaledBodyLineHeight(): number {
    return scaleLineHeight(this.bodyLineHeight, this.prefs.appFontScale);
  }

  private scaledCodeFontSize(): number {
    return scaleFontSize(this.compactHeadings ? 12 : 13, this.prefs.appFontScale, 18);
  }

  private scaledCodeLineHeight(): number {
    return scaleLineHeight(this.compactHeadings ? 18 : 20, this.prefs.appFontScale, 26);
  }

  private scaledTableFontSize(): number {
    return scaleFontSize(13, this.prefs.appFontScale, 17);
  }

  private scaledTableLineHeight(): number {
    return scaleLineHeight(20, this.prefs.appFontScale, 26);
  }

  private scaledMathFontSize(): number {
    return scaleFontSize(this.compactHeadings ? 13 : 15, this.prefs.appFontScale, 22);
  }

  private scaledMathLineHeight(): number {
    return scaleLineHeight(this.compactHeadings ? 20 : 24, this.prefs.appFontScale, 32);
  }

  private smartUiCodeKind(segment: ChatTextSegment): SmartUiRendererKind | '' {
    return classifyCodeFenceForSmartUi(segment.language, segment.content);
  }

  private openCodeSmartUiPreview(segment: ChatTextSegment): void {
    const kind: SmartUiRendererKind | '' = this.smartUiCodeKind(segment);
    if (kind.length === 0) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    const title: string = kind === 'mermaid'
      ? 'Mermaid 图表预览'
      : (kind === 'svg' ? 'SVG 图形预览' : 'HTML 交互预览');
    this.focus.openSmartUiPreview(title, kind, segment.content);
  }

  private emitNotice(message: string): void {
    if (this.onNotice !== undefined) {
      this.onNotice(message);
      return;
    }
    try {
      this.getUIContext().getPromptAction().showToast({
        message: message,
        duration: 1800
      });
    } catch (_err) {
    }
  }

  private handleSelectionCompleted(kind: SelectionActionKind): void {
    this.emitNotice(selectionActionNotice(kind));
    if (this.onSelectionAction !== undefined) {
      this.onSelectionAction(kind);
    }
  }

  private scheduleCopyReset(): void {
    if (this.feedbackTimer >= 0) {
      clearTimeout(this.feedbackTimer);
    }
    this.feedbackTimer = setTimeout(() => {
      this.feedbackTimer = -1;
      if (this.disposed) {
        return;
      }
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
        this.copiedKey = '';
      });
    }, COPY_FEEDBACK_MS);
  }

  private async copySegment(value: string, key: string): Promise<void> {
    if (value.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, value);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
      this.emitNotice('复制失败，请长按正文手动复制');
      return;
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.copiedKey = key;
    });
    this.scheduleCopyReset();
  }

  private async openLink(link: string): Promise<void> {
    const abilityContext: common.UIAbilityContext | undefined =
      asAbilityContext(this.getUIContext().getHostContext());
    const outcome: LinkOpenOutcome = await openExternalLink(abilityContext, link);
    if (outcome === 'opened') {
      this.emitNotice('已在浏览器打开链接');
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, link);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
    }
    this.emitNotice(linkFailureHint(outcome));
  }

  private codeBlockWidth(content: string): number {
    const columns: number = codeColumnCount(content);
    const natural: number = Math.round(columns * CODE_CHAR_WIDTH_VP) + 24;
    return natural < CODE_MIN_WIDTH_VP ? CODE_MIN_WIDTH_VP : natural;
  }

  private tableMinTotalVp(): number {
    const stageBudget: number = this.bp.isWideSplitLayout
      ? Math.round(this.bp.widthVp * 0.48)
      : Math.max(240, this.bp.widthVp - 56);
    return Math.min(460, stageBudget);
  }

  private tableHorizontalAlign(align: ChatTableColumnAlign): HorizontalAlign {
    if (align === 'center') {
      return HorizontalAlign.Center;
    }
    if (align === 'right') {
      return HorizontalAlign.End;
    }
    return HorizontalAlign.Start;
  }

  private resolvedSessionId(): string {
    return this.sessionId.length > 0 ? this.sessionId : this.focus.activeSessionId;
  }

  private resolvedHostId(): string {
    return this.hostId.length > 0 ? this.hostId : this.focus.activeHostId;
  }

  private renderBlocksData(): RichRenderBlock[] {
    const prefix: string = this.contentKey.length > 0 ? this.contentKey : 'rich';
    const session: string = this.resolvedSessionId();
    const host: string = this.resolvedHostId();
    if (this.cachedInitialized &&
      this.cachedText === this.text &&
      this.cachedPrefix === prefix &&
      this.cachedSession === session &&
      this.cachedHost === host &&
      this.cachedRenderImages === this.renderImages) {
      return this.cachedBlocks;
    }

    const scopeMatches: boolean = this.cachedInitialized &&
      this.cachedPrefix === prefix &&
      this.cachedSession === session &&
      this.cachedHost === host &&
      this.cachedRenderImages === this.renderImages;

    const doc: ChatMarkdownDocument = parseChatMarkdownIncremental(
      this.text,
      prefix,
      scopeMatches ? this.parsedDoc : undefined
    );
    this.parsedDoc = doc;
    this.cachedText = this.text;
    this.cachedPrefix = prefix;
    this.cachedSession = session;
    this.cachedHost = host;
    this.cachedRenderImages = this.renderImages;
    this.cachedInitialized = true;

    const segs: ChatTextSegment[] = doc.segments;
    const prevBlocks: RichRenderBlock[] = scopeMatches ? this.cachedBlocks : [];
    const nextBlocks: RichRenderBlock[] = [];
    let structureChanged: boolean = !scopeMatches;
    let imageBatch: ChatContextImageItem[] = [];
    let batchKeys: string[] = [];

    const pushOrUpdateBlock = (
      key: string,
      segment?: ChatTextSegment,
      images: ChatContextImageItem[] = [],
      lines: ChatTextLine[] = []
    ): void => {
      const idx: number = nextBlocks.length;
      const existing: RichRenderBlock | undefined = idx < prevBlocks.length ? prevBlocks[idx] : undefined;
      if (existing !== undefined && existing.key === key) {
        if (images.length > 0) {
          if (existing.images.length !== images.length) {
            existing.images = images;
            existing.contentRevision += 1;
          }
        } else if (segment !== undefined) {
          const prevSeg: ChatTextSegment | undefined = existing.segment;
          if (prevSeg === undefined || prevSeg.kind !== segment.kind || prevSeg.content !== segment.content ||
            prevSeg.language !== segment.language) {
            existing.segment = segment;
            existing.lines = lines;
            existing.fallbackGroups = segment.kind === 'text' ? buildFallbackGroupsFromLines(lines) : [];
            existing.contentRevision += 1;
          }
        }
        nextBlocks.push(existing);
        return;
      }
      structureChanged = true;
      const fallbackGroups: RichFallbackTextGroup[] =
        segment !== undefined && segment.kind === 'text' ? buildFallbackGroupsFromLines(lines) : [];
      nextBlocks.push(new RichRenderBlock(key, segment, images, lines, fallbackGroups));
    };

    const flushImages = (): void => {
      if (imageBatch.length === 0) {
        return;
      }
      pushOrUpdateBlock(`${prefix}-imgs-${batchKeys.join('|')}`, undefined, imageBatch);
      imageBatch = [];
      batchKeys = [];
    };

    for (let i = 0; i < segs.length; i++) {
      const seg: ChatTextSegment = segs[i];
      if (seg.kind === 'image') {
        if (this.renderImages) {
          const built: ChatContextImageItem | undefined = buildMarkdownContextImage(
            seg.imageAlt,
            seg.imageSrc,
            session,
            host,
            `${prefix}-md-${i}`
          );
          if (built !== undefined) {
            imageBatch.push(built);
            batchKeys.push(seg.key);
          }
        }
        continue;
      }
      flushImages();
      pushOrUpdateBlock(`${prefix}-${seg.key}`, seg, [], doc.segmentLines[i]);
    }
    flushImages();

    if (structureChanged || nextBlocks.length !== prevBlocks.length) {
      this.cachedBlocks = nextBlocks;
    }
    return this.cachedBlocks;
  }

  private containerEditMenu(controller: SelectionContainerController): SelectionContainerEditMenuOptions {
    return buildContainerSelectionEditMenu(
      controller,
      this.focus,
      this.sourceLabel,
      (kind: SelectionActionKind): void => {
        this.handleSelectionCompleted(kind);
      }
    );
  }

  @Builder
  private renderTextSegment(block: RichRenderBlock, mode: RichSelectionMode): void {
    if (mode === 'fallback') {
      Column({ space: 2 }) {
        Repeat<RichFallbackTextGroup>(block.fallbackGroups)
          .each((groupItem: RepeatItem<RichFallbackTextGroup>) => {
            if (groupItem.item.paragraphLines.length > 0) {
              RichFallbackParagraphView({
                lines: groupItem.item.paragraphLines,
                isDark: this.isDark,
                focus: this.focus,
                sessionId: this.resolvedSessionId(),
                bodyFontSize: this.scaledBodyFontSize(),
                bodyLineHeight: this.scaledBodyLineHeight(),
                mutedTone: this.mutedTone,
                sourceLabel: this.sourceLabel,
                onOpenLink: (link: string) => {
                  void this.openLink(link);
                },
                onSelectionAction: (kind: SelectionActionKind) => {
                  this.handleSelectionCompleted(kind);
                }
              })
            } else if (groupItem.item.line !== undefined) {
              if (groupItem.item.line.isBlockGap) {
                Row()
                  .height(this.compactHeadings ? 4 : 6)
                  .width('100%')
              } else {
                RichInlineLineView({
                  line: groupItem.item.line,
                  isDark: this.isDark,
                  focus: this.focus,
                  sessionId: this.resolvedSessionId(),
                  bodyFontSize: this.scaledBodyFontSize(),
                  bodyLineHeight: this.scaledBodyLineHeight(),
                  fontScale: this.prefs.appFontScale,
                  compactHeadings: this.compactHeadings,
                  mutedTone: this.mutedTone,
                  selectionMode: mode,
                  sourceLabel: this.sourceLabel,
                  onOpenLink: (link: string) => {
                    void this.openLink(link);
                  },
                  onSelectionAction: (kind: SelectionActionKind) => {
                    this.handleSelectionCompleted(kind);
                  }
                })
              }
            }
          })
          .key((group: RichFallbackTextGroup) => group.key)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    } else {
      Column({ space: 2 }) {
        Repeat<ChatTextLine>(block.lines)
          .each((lineItem: RepeatItem<ChatTextLine>) => {
            if (lineItem.item.isBlockGap) {
              Row()
                .height(this.compactHeadings ? 4 : 6)
                .width('100%')
            } else {
              RichInlineLineView({
                line: lineItem.item,
                isDark: this.isDark,
                focus: this.focus,
                sessionId: this.resolvedSessionId(),
                bodyFontSize: this.scaledBodyFontSize(),
                bodyLineHeight: this.scaledBodyLineHeight(),
                fontScale: this.prefs.appFontScale,
                compactHeadings: this.compactHeadings,
                mutedTone: this.mutedTone,
                selectionMode: mode,
                sourceLabel: this.sourceLabel,
                onOpenLink: (link: string) => {
                  void this.openLink(link);
                },
                onSelectionAction: (kind: SelectionActionKind) => {
                  this.handleSelectionCompleted(kind);
                }
              })
            }
          })
          .key((line: ChatTextLine) => `${line.key}-${line.headingLevel}-${line.quoteDepth}`)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private renderCodeBlock(segment: ChatTextSegment, mode: RichSelectionMode): void {
    Column({ space: 6 }) {
      if (this.showBlockActions || segment.language.length > 0 || this.smartUiCodeKind(segment).length > 0) {
        Row({ space: 8 }) {
          Text(segment.language.length > 0 ? segment.language : 'code')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
            .maxLines(1)
            .copyOption(CopyOptions.None)
            .textSelectable(TextSelectableMode.UNSELECTABLE)
          Blank()
          if (this.selectable && this.smartUiCodeKind(segment).length > 0) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.eye'))
                .fontSize(11)
                .fontColor([this.palette().accentBlue])
              Text('交互预览')
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 13))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().accentBlue)
                .copyOption(CopyOptions.None)
                .textSelectable(TextSelectableMode.UNSELECTABLE)
            }
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(KimiRadius.PILL)
            .backgroundColor(this.palette().accentBlueSoft)
            .accessibilityText('在沙箱中预览交互内容')
            .onClick(() => {
              this.openCodeSmartUiPreview(segment);
            })
          }
          if (this.showBlockActions && this.selectable) {
            Text(this.copiedKey === segment.key ? '已复制' : '复制')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .fontColor(this.copiedKey === segment.key
                ? this.palette().successGreen
                : this.palette().textSecondary)
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .copyOption(CopyOptions.None)
              .textSelectable(TextSelectableMode.UNSELECTABLE)
              .accessibilityText(this.copiedKey === segment.key ? '已复制代码' : '复制代码块')
              .onClick(() => {
                void this.copySegment(segment.content, segment.key);
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      if (shouldWrapCodeFenceLanguage(segment.language)) {
        RichSelectablePlainText({
          text: segment.content,
          fontSize: this.scaledCodeFontSize(),
          lineHeight: this.scaledCodeLineHeight(),
          fontColor: this.mutedTone ? this.palette().textSecondary : this.palette().textPrimary,
          fontFamily: MONO_FONT,
          wordBreak: WordBreak.BREAK_WORD,
          widthVp: 0,
          minWidthFull: false,
          selectionMode: mode,
          focus: this.focus,
          sourceLabel: this.sourceLabel,
          onSelectionAction: (kind: SelectionActionKind) => {
            this.handleSelectionCompleted(kind);
          }
        })
      } else {
        Scroll() {
          RichSelectablePlainText({
            text: segment.content,
            fontSize: this.scaledCodeFontSize(),
            lineHeight: this.scaledCodeLineHeight(),
            fontColor: this.mutedTone ? this.palette().textSecondary : this.palette().textPrimary,
            fontFamily: MONO_FONT,
            widthVp: this.codeBlockWidth(segment.content),
            minWidthFull: true,
            selectionMode: mode,
            focus: this.focus,
            sourceLabel: this.sourceLabel,
            onSelectionAction: (kind: SelectionActionKind) => {
              this.handleSelectionCompleted(kind);
            }
          })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .align(Alignment.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 10, bottom: 12 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderTableBlock(segment: ChatTextSegment, mode: RichSelectionMode): void {
    if (segment.table !== undefined) {
      Column({ space: 4 }) {
        if (this.showBlockActions && this.selectable) {
          Row() {
            Text(`${segment.table.headers.length} 列 · ${segment.table.rows.length} 行`)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .fontColor(this.palette().textTertiary)
              .copyOption(CopyOptions.None)
              .textSelectable(TextSelectableMode.UNSELECTABLE)
            Blank()
            Text(this.copiedKey === segment.key ? '已复制' : '复制表格')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .fontColor(this.copiedKey === segment.key
                ? this.palette().successGreen
                : this.palette().textSecondary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .copyOption(CopyOptions.None)
              .textSelectable(TextSelectableMode.UNSELECTABLE)
              .onClick(() => {
                void this.copySegment(segment.content, segment.key);
              })
          }
          .width('100%')
        }

        Scroll() {
          Column() {
            Row() {
              ForEach(segment.table.headers, (cell: ChatTableCell, colIdx: number) => {
                Column() {
                  RichTableCellView({
                    cell: cell,
                    alignMode: colIdx < segment.table!.alignments.length ? segment.table!.alignments[colIdx] : 'left',
                    isHeader: true,
                    isDark: this.isDark,
                    mutedTone: this.mutedTone,
                    fontSize: this.scaledTableFontSize(),
                    lineHeight: this.scaledTableLineHeight(),
                    focus: this.focus,
                    sessionId: this.resolvedSessionId(),
                    selectionMode: mode,
                    sourceLabel: this.sourceLabel,
                    onOpenLink: (link: string) => {
                      void this.openLink(link);
                    },
                    onSelectionAction: (kind: SelectionActionKind) => {
                      this.handleSelectionCompleted(kind);
                    }
                  })
                }
                .width(effectiveTableColumnWidth(segment.table!, colIdx, this.tableMinTotalVp()))
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .alignItems(this.tableHorizontalAlign(
                  colIdx < segment.table!.alignments.length ? segment.table!.alignments[colIdx] : 'left'
                ))
              }, (cell: ChatTableCell) => `${cell.key}-${cell.rawText.length}`)
            }
            .backgroundColor(this.palette().surfaceSubtle)

            ForEach(segment.table.rows, (tRow: ChatTableRow) => {
              Divider()
                .strokeWidth(0.5)
                .color(this.palette().borderHairline)
              Row() {
                ForEach(tRow.cells, (cell: ChatTableCell, colIdx: number) => {
                  Column() {
                    RichTableCellView({
                      cell: cell,
                      alignMode: colIdx < segment.table!.alignments.length ? segment.table!.alignments[colIdx] : 'left',
                      isHeader: false,
                      isDark: this.isDark,
                      mutedTone: this.mutedTone,
                      fontSize: this.scaledTableFontSize(),
                      lineHeight: this.scaledTableLineHeight(),
                      focus: this.focus,
                      sessionId: this.resolvedSessionId(),
                      selectionMode: mode,
                      sourceLabel: this.sourceLabel,
                      onOpenLink: (link: string) => {
                        void this.openLink(link);
                      },
                      onSelectionAction: (kind: SelectionActionKind) => {
                        this.handleSelectionCompleted(kind);
                      }
                    })
                  }
                  .width(effectiveTableColumnWidth(segment.table!, colIdx, this.tableMinTotalVp()))
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .alignItems(this.tableHorizontalAlign(
                    colIdx < segment.table!.alignments.length ? segment.table!.alignments[colIdx] : 'left'
                  ))
                }, (cell: ChatTableCell) => `${cell.key}-${cell.rawText.length}`)
              }
              .alignItems(VerticalAlign.Top)
            }, (tRow: ChatTableRow) => `${tRow.key}-${tRow.cells.length}`)
          }
          .alignItems(HorizontalAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .width('100%')
        .align(Alignment.Start)
        .borderRadius(KimiRadius.SM)
        .border({ width: 0.5, color: this.palette().borderHairline })
        .clip(true)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  private renderMathBlock(segment: ChatTextSegment, mode: RichSelectionMode): void {
    Column({ space: 6 }) {
      if (this.showBlockActions) {
        Row({ space: 8 }) {
          Text('数学公式')
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
            .fontColor(this.palette().textTertiary)
            .copyOption(CopyOptions.None)
            .textSelectable(TextSelectableMode.UNSELECTABLE)
          Blank()
          if (this.selectable) {
            Text(this.copiedKey === segment.key ? '已复制' : '复制 LaTeX')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale, 14))
              .fontColor(this.copiedKey === segment.key
                ? this.palette().successGreen
                : this.palette().textSecondary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .copyOption(CopyOptions.None)
              .textSelectable(TextSelectableMode.UNSELECTABLE)
              .onClick(() => {
                void this.copySegment(segment.content, segment.key);
              })
          }
        }
        .width('100%')
      }

      Scroll() {
        RichSelectablePlainText({
          text: segment.mathDisplay.length > 0 ? segment.mathDisplay : segment.content,
          fontSize: this.scaledMathFontSize(),
          lineHeight: this.scaledMathLineHeight(),
          fontColor: this.mutedTone ? this.palette().textPrimary : this.palette().textStrong,
          fontStyle: FontStyle.Italic,
          minWidthFull: true,
          selectionMode: mode,
          focus: this.focus,
          sourceLabel: this.sourceLabel,
          onSelectionAction: (kind: SelectionActionKind) => {
            this.handleSelectionCompleted(kind);
          }
        })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .align(Alignment.Start)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 8, bottom: 10 })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderBlocksColumn(mode: RichSelectionMode): void {
    Column({ space: this.blockSpacing }) {
      Repeat<RichRenderBlock>(this.renderBlocksData())
        .each((blockItem: RepeatItem<RichRenderBlock>) => {
          if (blockItem.item.images.length > 0) {
            ContextImageGrid({
              images: blockItem.item.images,
              isDark: this.isDark,
              onPreview: (img: ChatContextImageItem, fallback?: ChatContextImageItem[]) => {
                this.onPreviewImage?.(img, this.galleryImages.length > 0 ? this.galleryImages : fallback);
              },
              onQuote: this.onQuoteImage
            })
          } else if (blockItem.item.segment !== undefined) {
            if (blockItem.item.segment.kind === 'code') {
              this.renderCodeBlock(blockItem.item.segment, mode)
            } else if (blockItem.item.segment.kind === 'table') {
              this.renderTableBlock(blockItem.item.segment, mode)
            } else if (blockItem.item.segment.kind === 'math') {
              this.renderMathBlock(blockItem.item.segment, mode)
            } else {
              this.renderTextSegment(blockItem.item, mode)
            }
          }
        })
        .key((block: RichRenderBlock) => block.key)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    if (this.selectable && this.supportsContainerSelection && this.selectionController !== undefined) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (canIUse('SystemCapability.ArkUI.ArkUI.Full')) {
          SelectionContainer({ controller: this.selectionController! }) {
            this.renderBlocksColumn('container')
          }
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
          .textJoinStyle(SelectionContainerTextJoinStyle.NEWLINE)
          .editMenuOptions(this.containerEditMenu(this.selectionController!))
        } else {
          this.renderBlocksColumn('fallback')
        }
      } else {
        this.renderBlocksColumn('fallback')
      }
    } else if (this.selectable) {
      this.renderBlocksColumn('fallback')
    } else {
      this.renderBlocksColumn('none')
    }
  }
}

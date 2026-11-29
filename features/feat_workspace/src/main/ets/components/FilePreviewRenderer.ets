import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { pdfService, pdfViewManager, PdfView } from '@kit.PDFKit';
import { util } from '@kit.ArkTS';
import { DataSourceProvider, RemoteSourceSnapshot } from '@kimi/core_network';
import {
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
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  buildDiffRenderRows,
  CodeLine,
  CodeToken,
  DiffHunk,
  DiffLine,
  DiffLineKind,
  DiffRenderRow,
  formatByteSize,
  HtmlSummary,
  InlineSegment,
  MarkdownBlock,
  ParsedDiff,
  PdfPageSummary,
  PreviewDocument,
  splitInlineSegments,
  WorkspaceFileFormat
} from './WorkspaceModels';
import { WsBadge } from './WorkspaceUiKit';

const MONO_FONT: string = 'HarmonyOS Sans Mono';

@ComponentV2
export struct FilePreviewRenderer {
  @Param doc: PreviewDocument = new PreviewDocument();
  @Param isDark: boolean = false;
  @Param compact: boolean = false;
  @Param fullScreen: boolean = false;
  @Param highlightLine: number = 0;
  @Param snapshot?: RemoteSourceSnapshot = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private htmlShowSource: boolean = false;
  @Local private expandedPdfPages: number[] = [1];

  @Local private previewImage?: image.PixelMap = undefined;
  @Local private pdfController?: pdfViewManager.PdfController = undefined;
  @Local private binaryLoading: boolean = false;
  @Local private binaryError: string = '';
  private readonly codeVerticalScroller: Scroller = new Scroller();
  private highlightScrollTimer: number = -1;
  private binaryRevision: number = 0;
  private pdfPath: string = '';
  private pdfLoading: boolean = false;

  aboutToAppear(): void {
    void this.loadBinaryPreview();
    this.scheduleScrollToHighlightLine();
  }

  aboutToDisappear(): void {
    if (this.highlightScrollTimer >= 0) {
      clearTimeout(this.highlightScrollTimer);
      this.highlightScrollTimer = -1;
    }
    this.clearBinaryPreview();
  }

  @Monitor('doc', 'snapshot')
  onDocumentChanged(): void {
    this.htmlShowSource = false;
    this.expandedPdfPages = [1];
    this.scheduleScrollToHighlightLine();
    void this.loadBinaryPreview();
  }

  @Monitor('highlightLine')
  onHighlightLineChanged(): void {
    this.scheduleScrollToHighlightLine();
  }

  private scheduleScrollToHighlightLine(): void {
    if (this.highlightScrollTimer >= 0) {
      clearTimeout(this.highlightScrollTimer);
      this.highlightScrollTimer = -1;
    }
    if (this.highlightLine <= 0 || this.fullScreen) {
      return;
    }
    const targetLine: number = this.highlightLine;
    const lineHeight: number = scaleLineHeight(this.compact ? 16 : 19, this.prefs.appFontScale);
    this.highlightScrollTimer = setTimeout(() => {
      this.highlightScrollTimer = -1;
      const offsetY: number = Math.max(0, (targetLine - 3) * lineHeight);
      try {
        this.codeVerticalScroller.scrollTo({ xOffset: 0, yOffset: offsetY, animation: true });
      } catch (_err) {
      }
    }, 80);
  }

  private clearBinaryPreview(): void {
    this.binaryRevision += 1;
    this.binaryLoading = false;
    this.binaryError = '';
    if (this.previewImage !== undefined) {
      void this.previewImage.release().catch(() => undefined);
      this.previewImage = undefined;
    }
    if (!this.pdfLoading && this.pdfController !== undefined) {
      this.releasePdf(this.pdfController, this.pdfPath);
    }
    this.pdfController = undefined;
    this.pdfPath = '';
    this.pdfLoading = false;
  }

  private releasePdf(controller: pdfViewManager.PdfController, path: string): void {
    try {
      controller.releaseDocument();
    } catch (_err) {
      return;
    } finally {
      void fileIo.unlink(path).catch(() => undefined);
    }
  }

  private isCurrentPreview(revision: number, snapshot: RemoteSourceSnapshot): boolean {
    return revision === this.binaryRevision && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private async loadBinaryPreview(): Promise<void> {
    this.clearBinaryPreview();
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    const format: WorkspaceFileFormat = this.doc.format;
    if (snapshot === undefined || this.doc.path.length === 0 || (format !== 'image' && format !== 'pdf') ||
      !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    const cacheDir: string = this.getUIContext().getHostContext()?.cacheDir ?? '';
    if (format === 'pdf' && (!canIUse('SystemCapability.OfficeService.PDFService.Core') || cacheDir.length === 0)) {
      this.binaryError = '当前设备无法预览 PDF，可下载后打开。';
      return;
    }
    const revision: number = this.binaryRevision;
    this.binaryLoading = true;
    try {
      const bytes: ArrayBuffer = await snapshot.source.downloadSessionFileBytes(snapshot.sessionId,
        this.doc.path, snapshot.hostId);
      if (!this.isCurrentPreview(revision, snapshot)) {
        return;
      }
      if (format === 'image') {
        const source: image.ImageSource = image.createImageSource(bytes);
        try {
          const decoded: image.PixelMap = await source.createPixelMap();
          if (!this.isCurrentPreview(revision, snapshot)) {
            void decoded.release().catch(() => undefined);
            return;
          }
          this.previewImage = decoded;
        } finally {
          void source.release().catch(() => undefined);
        }
      } else {
        const path: string = `${cacheDir}/workspace-preview-${util.generateRandomUUID()}.pdf`;
        try {
          const file: fileIo.File = await fileIo.open(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY);
          try {
            if (!this.isCurrentPreview(revision, snapshot)) {
              return;
            }
            const written: number = await fileIo.write(file.fd, bytes);
            if (!this.isCurrentPreview(revision, snapshot)) {
              return;
            }
            if (written !== bytes.byteLength) {
              throw new Error('PDF cache write incomplete');
            }
          } finally {
            await fileIo.close(file);
          }
          if (!this.isCurrentPreview(revision, snapshot)) {
            return;
          }
          this.pdfController = new pdfViewManager.PdfController();
          this.pdfPath = path;
        } finally {
          if (this.pdfPath !== path) {
            void fileIo.unlink(path).catch(() => undefined);
          }
        }
      }
    } catch (_err) {
      if (this.isCurrentPreview(revision, snapshot)) {
        this.binaryError = '预览加载失败，可重试或下载后打开。';
      }
    } finally {
      if (revision === this.binaryRevision && this.pdfController === undefined) {
        this.binaryLoading = false;
      }
    }
  }

  private async openPdf(): Promise<void> {
    const controller: pdfViewManager.PdfController | undefined = this.pdfController;
    const snapshot: RemoteSourceSnapshot | undefined = this.snapshot;
    if (controller === undefined || snapshot === undefined || this.pdfLoading ||
      !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    const path: string = this.pdfPath;
    const revision: number = this.binaryRevision;
    this.pdfLoading = true;
    let loaded: boolean = false;
    try {
      loaded = (await controller.loadDocument(path)) === pdfService.ParseResult.PARSE_SUCCESS;
      if (!this.isCurrentPreview(revision, snapshot)) {
        return;
      }
      if (!loaded) {
        this.binaryError = '无法预览此 PDF，可下载后打开。';
      }
    } catch (_err) {
      if (this.isCurrentPreview(revision, snapshot)) {
        this.binaryError = '无法预览此 PDF，可下载后打开。';
      }
    } finally {
      if (revision === this.binaryRevision) {
        this.pdfLoading = false;
        this.binaryLoading = false;
        if (!loaded || !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
          this.pdfController = undefined;
          this.pdfPath = '';
        }
      }
      if (!loaded || !this.isCurrentPreview(revision, snapshot)) {
        this.releasePdf(controller, path);
      }
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private tokenColor(tone: string): string {
    const p: KimiColorPalette = this.palette();
    if (tone === 'comment') {
      return p.textTertiary;
    }
    if (tone === 'string') {
      return p.successGreen;
    }
    if (tone === 'number') {
      return p.warningAmber;
    }
    if (tone === 'keyword') {
      return p.textPrimary;
    }
    if (tone === 'annotation') {
      return p.dangerRed;
    }
    if (tone === 'key') {
      return p.textPrimary;
    }
    return p.textPrimary;
  }

  private tokenWeight(tone: string): FontWeight {
    if (tone === 'keyword' || tone === 'key' || tone === 'type') {
      return FontWeight.Medium;
    }
    return FontWeight.Normal;
  }

  @Builder
  private renderMetaStrip(): void {
    Scroll() {
      Row({ space: KimiSpacing.XS }) {
        WsBadge({
          label: this.doc.formatLabel,
          tone: 'neutral',
          isDark: this.isDark
        })
        WsBadge({
          label: formatByteSize(this.doc.sizeBytes),
          tone: 'neutral',
          isDark: this.isDark
        })
        if (this.doc.lineCount > 0 && this.doc.format !== 'image' && this.doc.format !== 'pdf') {
          WsBadge({
            label: `${this.doc.lineCount} 行`,
            tone: 'neutral',
            isDark: this.isDark
          })
        }
        if (this.doc.mime.length > 0) {
          WsBadge({
            label: this.doc.mime,
            tone: 'neutral',
            isDark: this.isDark
          })
        }
        if (this.doc.truncated) {
          WsBadge({
            label: '已截断',
            tone: 'amber',
            isDark: this.isDark
          })
        }
      }
    }
    .align(Alignment.Start)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .width('100%')
  }

  @Builder
  private renderCodeLines(lines: CodeLine[], showLineNumbers: boolean): void {
    Repeat(lines)
      .each((repeatItem: RepeatItem<CodeLine>) => {
        Text() {
          Span(showLineNumbers ? `${repeatItem.item.lineNumber} ` : '')
            .fontColor(repeatItem.item.lineNumber === this.highlightLine && this.highlightLine > 0
              ? this.palette().accentBlue
              : this.palette().textTertiary)
            .fontWeight(repeatItem.item.lineNumber === this.highlightLine && this.highlightLine > 0
              ? FontWeight.Bold
              : FontWeight.Normal)
          ForEach(repeatItem.item.tokens, (token: CodeToken) => {
            Span(token.text)
              .fontColor(this.tokenColor(token.tone))
              .fontWeight(this.tokenWeight(token.tone))
          }, (token: CodeToken, index: number) => `${index}-${token.tone}`)
        }
        .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().textPrimary)
        .lineHeight(scaleLineHeight(this.compact ? 16 : 19, this.prefs.appFontScale))
        .padding({ left: 4, right: 12 })
        .backgroundColor(repeatItem.item.lineNumber === this.highlightLine && this.highlightLine > 0
          ? this.palette().warningAmberSoft
          : Color.Transparent)
        .borderRadius(repeatItem.item.lineNumber === this.highlightLine && this.highlightLine > 0 ? 4 : 0)
        .constraintSize({ minWidth: '100%' })
      })
      .key((codeLine: CodeLine, index: number) => `${index}-${codeLine.lineNumber === this.highlightLine}`)
  }

  @Builder
  private renderCodeBlock(lines: CodeLine[], showLineNumbers: boolean): void {
    if (this.fullScreen) {
      this.renderCodeBlockFullScreen(lines, showLineNumbers)
    } else {
      this.renderCodeBlockEmbedded(lines, showLineNumbers)
    }
  }


  @Builder
  private renderCodeBlockFullScreen(lines: CodeLine[], showLineNumbers: boolean): void {
    Scroll() {
      Column({ space: 0 }) {
        this.renderCodeLines(lines, showLineNumbers)
      }
      .alignItems(HorizontalAlign.Start)
      .constraintSize({ minWidth: '100%' })
      .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
    }
    .align(Alignment.TopStart)
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Auto)
    .width('100%')
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderCodeBlockEmbedded(lines: CodeLine[], showLineNumbers: boolean): void {
    Scroll(this.codeVerticalScroller) {
      Scroll() {
        Column({ space: 0 }) {
          this.renderCodeLines(lines, showLineNumbers)
        }
        .alignItems(HorizontalAlign.Start)
        .constraintSize({ minWidth: '100%' })
        .padding({ top: KimiSpacing.XS, bottom: KimiSpacing.XS })
      }
      .align(Alignment.TopStart)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
    }
    .align(Alignment.TopStart)
    .scrollable(ScrollDirection.Vertical)
    .scrollBar(BarState.Auto)
    .nestedScroll({
      scrollForward: NestedScrollMode.PARENT_FIRST,
      scrollBackward: NestedScrollMode.SELF_FIRST
    })
    .width('100%')
    .constraintSize({ maxHeight: this.codeViewportHeight() })
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS })
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  private codeViewportHeight(): Length {
    return this.compact ? 320 : 520;
  }

  private csvViewportHeight(): Length {
    return this.compact ? 300 : 460;
  }

  @Builder
  private renderInlineText(text: string, fontSize: number, color: string): void {
    Text() {
      ForEach(splitInlineSegments(text), (segment: InlineSegment, index: number) => {
        if (segment.code) {
          Span(segment.text)
            .fontSize(fontSize - 1)
            .fontFamily(MONO_FONT)
            .fontColor(this.palette().textPrimary)
            .fontWeight(FontWeight.Medium)
        } else {
          Span(segment.text)
            .fontSize(fontSize)
            .fontColor(color)
        }
      }, (segment: InlineSegment, index: number) => `${index}-${segment.code}`)
    }
    .fontSize(fontSize)
    .fontColor(color)
    .lineHeight(fontSize + 7)
    .width('100%')
  }

  private orderedListNumber(blockIndex: number): number {
    let count: number = 0;
    for (let i = 0; i <= blockIndex && i < this.doc.markdownBlocks.length; i++) {
      if (this.doc.markdownBlocks[i].kind === 'numbered') {
        count += 1;
      } else {
        count = 0;
      }
    }
    return count > 0 ? count : 1;
  }

  @Builder
  private renderMarkdownBlock(block: MarkdownBlock, index: number): void {
    if (block.kind === 'h1') {
      Text(block.text)
        .fontSize(scaleFontSize(this.compact ? KimiTypography.TITLE_SM : KimiTypography.TITLE_MD, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(this.compact ? 22 : 24, this.prefs.appFontScale))
        .fontWeight(700)
        .fontColor(this.palette().textPrimary)
        .width('100%')
        .margin({ top: index === 0 ? 0 : KimiSpacing.XS })
    } else if (block.kind === 'h2') {
      Text(block.text)
        .fontSize(scaleFontSize(this.compact ? KimiTypography.BODY : KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(this.compact ? 20 : 22, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textPrimary)
        .width('100%')
        .margin({ top: KimiSpacing.XS })
    } else if (block.kind === 'h3') {
      Text(block.text)
        .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(20, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textSecondary)
        .width('100%')
        .margin({ top: KimiSpacing.XXS })
    } else if (block.kind === 'bullet') {
      Row({ space: KimiSpacing.XS }) {
        Text('•')
          .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        Column() {
          this.renderInlineText(block.text, scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale),
            this.palette().textSecondary)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: KimiSpacing.XS })
    } else if (block.kind === 'numbered') {
      Row({ space: KimiSpacing.XS }) {
        Text(`${this.orderedListNumber(index)}.`)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontFamily(MONO_FONT)
          .fontColor(this.palette().textTertiary)
        Column() {
          this.renderInlineText(block.text, scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale),
            this.palette().textSecondary)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .padding({ left: KimiSpacing.XS })
    } else if (block.kind === 'code') {
      Text(block.text)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().textPrimary)
        .lineHeight(scaleLineHeight(this.compact ? 15 : 18, this.prefs.appFontScale))
        .width('100%')
        .padding(KimiSpacing.XS)
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
    } else if (block.kind === 'quote') {
      Row() {
        Row()
          .width(3)
          .height(18)
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.palette().warningAmber)
        Column() {
          this.renderInlineText(block.text, scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale),
            this.palette().textSecondary)
        }
        .layoutWeight(1)
        .padding({ left: KimiSpacing.XS })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
      .constraintSize({ minHeight: 20 })
    } else if (block.kind === 'divider') {
      Divider()
        .strokeWidth(1)
        .color(this.palette().borderHairline)
        .margin({ top: KimiSpacing.XXS, bottom: KimiSpacing.XXS })
    } else if (block.kind === 'table') {
      Text(block.text)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    } else {
      this.renderInlineText(block.text, scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale),
        this.palette().textPrimary)
    }
  }

  @Builder
  private renderMarkdown(): void {
    Column({ space: 5 }) {
      Repeat(this.doc.markdownBlocks)
        .each((repeatItem: RepeatItem<MarkdownBlock>) => {
          this.renderMarkdownBlock(repeatItem.item, repeatItem.index)
        })
        .key((block: MarkdownBlock, blockIndex: number) => `${this.doc.path}#${blockIndex}-${block.kind}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: KimiSpacing.XXS, bottom: KimiSpacing.XXS })
  }

  @Builder
  private renderCsv(): void {
    if (this.fullScreen) {
      Scroll() {
        Column({ space: 0 }) {
          this.renderCsvTable()
        }
        .alignItems(HorizontalAlign.Start)
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Auto)
      .width('100%')
    } else {
      Scroll() {
        Scroll() {
          Column({ space: 0 }) {
            this.renderCsvTable()
          }
          .alignItems(HorizontalAlign.Start)
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Auto)
        .width('100%')
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      }
      .scrollable(ScrollDirection.Vertical)
      .scrollBar(BarState.Auto)
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
      .width('100%')
      .constraintSize({ maxHeight: this.csvViewportHeight() })
    }
  }

  @Builder
  private renderCsvTable(): void {
    Column({ space: 0 }) {
      Row() {
        Repeat(this.doc.csv.header)
          .each((repeatItem: RepeatItem<string>) => {
            Text(repeatItem.item)
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontWeight(600)
              .fontColor(this.palette().textPrimary)
              .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, top: 7, bottom: 7 })
              .constraintSize({ minWidth: this.compact ? 78 : 96 })
              .border({
                width: { right: 1 },
                color: this.palette().borderHairline
              })
          })
          .key((cell: string, columnIndex: number) => `${this.doc.path}#h-${columnIndex}`)
      }
      .backgroundColor(this.palette().surfaceSubtle)
      .borderRadius({ topLeft: KimiRadius.XS, topRight: KimiRadius.XS })

      Repeat(this.doc.csv.rows)
        .each((repeatItem: RepeatItem<string[]>) => {
          Row() {
            Repeat(repeatItem.item)
              .each((cellItem: RepeatItem<string>) => {
                Text(cellItem.item.length > 0 ? cellItem.item : '—')
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .fontColor(cellItem.item.length > 0
                    ? this.palette().textSecondary
                    : this.palette().textTertiary)
                  .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, top: 6, bottom: 6 })
                  .constraintSize({ minWidth: this.compact ? 78 : 96 })
                  .border({
                    width: { right: 1 },
                    color: this.palette().borderHairline
                  })
              })
              .key((cell: string, columnIndex: number) => `${this.doc.path}#c-${columnIndex}`)
          }
          .backgroundColor(repeatItem.index % 2 === 1 ? this.palette().surfaceSubtle : Color.Transparent)
        })
        .key((row: string[], rowIndex: number) => `${this.doc.path}#row-${rowIndex}`)
    }
    .alignItems(HorizontalAlign.Start)
    .borderRadius(KimiRadius.XS)
  }

  @Builder
  private renderHtmlStructure(summary: HtmlSummary): void {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        WsBadge({ label: '原生结构预览', tone: 'green', isDark: this.isDark })
        WsBadge({ label: `${summary.tagCount} 标签`, tone: 'neutral', isDark: this.isDark })
        WsBadge({ label: `${summary.linkCount} 链接`, tone: 'neutral', isDark: this.isDark })
        WsBadge({ label: `${summary.imageCount} 图片`, tone: 'neutral', isDark: this.isDark })
      }
      .width('100%')

      if (summary.title.length > 0) {
        Text(summary.title)
          .fontSize(scaleFontSize(this.compact ? KimiTypography.BODY : KimiTypography.TITLE_SM, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(this.compact ? 20 : 22, this.prefs.appFontScale))
          .fontWeight(600)
          .fontColor(this.palette().textPrimary)
          .width('100%')
      }

      Repeat(summary.headings)
        .each((repeatItem: RepeatItem<string>) => {
          Text(repeatItem.item)
            .fontSize(scaleFontSize(repeatItem.index === 0 ? KimiTypography.BODY : KimiTypography.CAPTION,
              this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(repeatItem.index === 0 ? 20 : 18, this.prefs.appFontScale))
            .fontWeight(repeatItem.index === 0 ? 600 : FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .width('100%')
        })
        .key((heading: string, index: number) => `${this.doc.path}#hh-${index}`)

      Repeat(summary.paragraphs)
        .each((repeatItem: RepeatItem<string>) => {
          Text(repeatItem.item)
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
            .width('100%')
        })
        .key((paragraph: string, index: number) => `${this.doc.path}#p-${index}`)

      Repeat(summary.buttons)
        .each((repeatItem: RepeatItem<string>) => {
        Text(repeatItem.item)
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primaryOnBrand)
          .textAlign(TextAlign.Center)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(KimiRadius.PILL)
          .backgroundColor(this.palette().primaryBrand)
        })
        .key((button: string, index: number) => `${this.doc.path}#b-${index}`)

      if (summary.headings.length === 0 && summary.paragraphs.length === 0 && summary.buttons.length === 0) {
        Text('未从该 HTML 中提取到可结构化的标题、段落或按钮节点。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  @Builder
  private renderHtml(): void {
    Column({ space: KimiSpacing.XS }) {
      Row() {
        Scroll() {
          Row({ space: KimiSpacing.XS }) {
            WsBadge({
              label: this.htmlShowSource ? '源码视图' : '结构视图',
              tone: 'neutral',
              isDark: this.isDark
            })
            Text(this.htmlShowSource ? '切换为渲染结构' : '查看源码')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().accentLink)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(KimiRadius.PILL)
              .backgroundColor(this.palette().surfaceSubtle)
              .onClick(() => {
                this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
                  this.htmlShowSource = !this.htmlShowSource;
                });
              })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .layoutWeight(1)
      }
      .width('100%')

      if (this.htmlShowSource) {
        this.renderCodeBlock(this.doc.codeLines, true)
      } else {
        this.renderHtmlStructure(this.doc.htmlSummary)
      }
    }
    .width('100%')
  }

  private pdfPageLabel(page: PdfPageSummary): string {
    // 拆分后的页标题形如「第 1 页」，直接复用，避免与左侧序号重复。
    return page.title.startsWith('第') ? page.title : `第 ${page.index} 页`;
  }

  private pdfPreviewLine(page: PdfPageSummary): string {
    if (page.lines.length > 0) {
      return page.lines[0];
    }
    // 无正文时：非「第 N 页」式标题才作为折叠态提示，否则留空给 Blank。
    return page.title.startsWith('第') ? '' : page.title;
  }

  @Builder
  private renderPdfSummary(): void {
    Column({ space: KimiSpacing.XS }) {
      Scroll() {
        Row({ space: KimiSpacing.XS }) {
          WsBadge({ label: 'PDF', tone: 'red', isDark: this.isDark, solid: true })
          WsBadge({ label: `${this.doc.pdfPages.length} 页摘要`, tone: 'neutral', isDark: this.isDark })
          WsBadge({ label: formatByteSize(this.doc.sizeBytes), tone: 'neutral', isDark: this.isDark })
          if (this.doc.etag.length > 0) {
            WsBadge({ label: this.doc.etag, tone: 'neutral', isDark: this.isDark })
          }
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      Repeat(this.doc.pdfPages)
        .each((pageItem: RepeatItem<PdfPageSummary>) => {
        Column({ space: 4 }) {
          Row({ space: KimiSpacing.XS }) {
            Text(this.pdfPageLabel(pageItem.item))
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(600)
              .fontColor(this.palette().textPrimary)
            if (this.expandedPdfPages.indexOf(pageItem.item.index) >= 0) {
              Blank()
            } else if (this.pdfPreviewLine(pageItem.item).length > 0) {
              Text(this.pdfPreviewLine(pageItem.item))
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            } else {
              Blank()
            }
            Text(this.expandedPdfPages.indexOf(pageItem.item.index) >= 0 ? '收起' : '展开')
              .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .onClick(() => {
                this.togglePdfPage(pageItem.item.index);
              })
          }
          .width('100%')

          if (this.expandedPdfPages.indexOf(pageItem.item.index) >= 0) {
            Repeat(pageItem.item.lines)
              .each((lineItem: RepeatItem<string>) => {
                Text(lineItem.item)
                  .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                  .fontColor(this.palette().textPrimary)
                  .lineHeight(scaleLineHeight(this.compact ? 15 : 18, this.prefs.appFontScale))
                  .width('100%')
              })
              .key((line: string, lineIndex: number) => `${this.doc.path}#pdf-${lineIndex}`)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding(KimiSpacing.XS)
        .borderRadius(KimiRadius.XS)
        .backgroundColor(this.palette().surfaceSubtle)
        })
        .key((page: PdfPageSummary) => `${this.doc.path}#page-${page.index}`)

      if (this.doc.pdfPages.length === 0) {
        Text('该 PDF 暂无可解析的页摘要。')
          .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderBinaryStatus(): void {
    if (this.binaryLoading) {
      Text(this.doc.format === 'image' ? '正在加载图片…' : '正在加载 PDF…')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .padding(KimiSpacing.SM)
    } else if (this.binaryError.length > 0) {
      Row({ space: KimiSpacing.XS }) {
        Text(this.binaryError)
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().textSecondary)
          .layoutWeight(1)
        Text('重试')
          .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .fontColor(this.palette().accentLink)
          .onClick(() => {
            void this.loadBinaryPreview();
          })
      }
      .width('100%')
      .padding(KimiSpacing.SM)
    }
  }

  @Builder
  private renderPdf(): void {
    Column({ space: KimiSpacing.XS }) {
      this.renderBinaryStatus()
      if (this.pdfController !== undefined) {
        PdfView({
          controller: this.pdfController,
          pageLayout: pdfService.PageLayout.LAYOUT_SINGLE,
          pageFit: pdfService.PageFit.FIT_WIDTH,
          isContinuous: true,
          showScroll: true
        })
          .width('100%')
          .height(this.fullScreen ? 560 : (this.compact ? 300 : 420))
          .onAppear(() => {
            void this.openPdf();
          })
      } else if (!this.binaryLoading && this.doc.pdfPages.length > 0) {
        this.renderPdfSummary()
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private renderImage(): void {
    if (this.previewImage !== undefined) {
      Image(this.previewImage)
        .accessibilityText(this.doc.name)
        .width('100%')
        .height(this.fullScreen ? 480 : (this.compact ? 220 : 320))
        .objectFit(ImageFit.Contain)
    } else {
      this.renderBinaryStatus()
    }
  }

  @Builder
  private renderBinary(): void {
    Column({ space: KimiSpacing.XS }) {
      WsBadge({ label: '二进制文件', tone: 'neutral', isDark: this.isDark })
      Text(`${this.doc.name} · ${formatByteSize(this.doc.sizeBytes)} · ${this.doc.mime.length > 0 ? this.doc.mime : '未知类型'}`)
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textPrimary)
        .width('100%')
      Text('此文件类型暂不支持预览。可下载到手机后打开。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadius.SM)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      this.renderMetaStrip()

      if (this.doc.format === 'markdown') {
        this.renderMarkdown()
      } else if (this.doc.format === 'csv') {
        this.renderCsv()
      } else if (this.doc.format === 'html') {
        this.renderHtml()
      } else if (this.doc.format === 'pdf') {
        this.renderPdf()
      } else if (this.doc.format === 'image') {
        this.renderImage()
      } else if (this.doc.format === 'binary') {
        this.renderBinary()
      } else if (this.doc.format === 'json') {
        this.renderCodeBlock(this.doc.codeLines, true)
      } else {
        this.renderCodeBlock(this.doc.codeLines, true)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private togglePdfPage(pageIndex: number): void {
    const next: number[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.expandedPdfPages.length; i++) {
      if (this.expandedPdfPages[i] === pageIndex) {
        removed = true;
      } else {
        next.push(this.expandedPdfPages[i]);
      }
    }
    if (!removed) {
      next.push(pageIndex);
    }
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.expandedPdfPages = next;
    });
  }
}

@ComponentV2
struct DiffLineRow {
  @Require @Param row: DiffRenderRow;
  @Param isDark: boolean = false;
  @Param compact: boolean = false;
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private markerColor(): string {
    if (this.row.lineKind === 'add') {
      return this.palette().diffAddGreen;
    }
    if (this.row.lineKind === 'remove') {
      return this.palette().diffDelRed;
    }
    return this.palette().textSecondary;
  }

  private contentColor(): string {
    return this.row.lineKind === 'meta' ? this.palette().textTertiary : this.palette().textPrimary;
  }

  build() {
    Text() {
      Span(`${this.row.lineNumberLabel} `)
        .fontColor(this.palette().textTertiary)
      Span(`${this.row.marker} `)
        .fontColor(this.markerColor())
      Span(this.row.text.length > 0 ? this.row.text : ' ')
        .fontColor(this.contentColor())
    }
    .fontSize(scaleFontSize(this.compact ? KimiTypography.MICRO : KimiTypography.CAPTION - 1, this.prefs.appFontScale))
    .fontFamily(MONO_FONT)
    .lineHeight(scaleLineHeight(this.compact ? 17 : 19, this.prefs.appFontScale))
    .width('100%')
    .wordBreak(WordBreak.BREAK_ALL)
    .copyOption(CopyOptions.LocalDevice)
    .padding({ left: 6, right: KimiSpacing.XS, top: 1, bottom: 1 })
  }
}

@ComponentV2
struct DiffHunkHeaderRow {
  @Require @Param row: DiffRenderRow;
  @Param diff: ParsedDiff = new ParsedDiff();
  @Param isDark: boolean = false;
  @Param onToggle?: (hunkKey: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private copied: boolean = false;
  private boundRowKey: string = '';
  private copyGen: number = 0;
  private copyTimerId: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.boundRowKey = this.row.key;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.copyGen += 1;
    this.clearCopyTimer();
  }

  @Monitor('row')
  onRowSwapped(): void {
    if (this.row.key === this.boundRowKey) {
      return;
    }
    this.boundRowKey = this.row.key;
    this.copyGen += 1;
    this.clearCopyTimer();
    this.copied = false;
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private clearCopyTimer(): void {
    if (this.copyTimerId >= 0) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private lineMarker(kind: DiffLineKind): string {
    if (kind === 'add') {
      return '+';
    }
    if (kind === 'remove') {
      return '-';
    }
    if (kind === 'meta') {
      return '\\';
    }
    return ' ';
  }

  private hunkClipboardText(): string {
    const hunk: DiffHunk | undefined = this.diff.hunks[this.row.hunkIndex];
    if (hunk === undefined) {
      return '';
    }
    const lines: string[] = [hunk.header.length > 0 ? hunk.header : `@@ -${hunk.oldStart} +${hunk.newStart} @@`];
    for (let i = 0; i < hunk.lines.length; i++) {
      const line: DiffLine = hunk.lines[i];
      lines.push(`${this.lineMarker(line.kind)}${line.text}`);
    }
    return lines.join('\n');
  }

  private copyHunk(): void {
    if (!canIUse('SystemCapability.MiscServices.Pasteboard')) {
      return;
    }
    const text: string = this.hunkClipboardText();
    if (text.length === 0) {
      return;
    }
    const reqKey: string = this.row.key;
    const reqGen: number = this.copyGen;
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setData(data)
        .then(() => {
          if (this.disposed || reqGen !== this.copyGen || this.row.key !== reqKey) {
            return;
          }
          this.clearCopyTimer();
          this.copied = true;
          const timerGen: number = this.copyGen;
          this.copyTimerId = setTimeout(() => {
            this.copyTimerId = -1;
            if (this.copyGen !== timerGen || this.row.key !== reqKey) {
              return;
            }
            this.copied = false;
          }, 1500);
        })
        .catch(() => {
        });
    } catch (_err) {
    }
  }

  private toggle(): void {
    if (this.onToggle !== undefined) {
      this.onToggle(this.row.hunkKey);
    }
  }

  build() {
    Row({ space: KimiSpacing.XS }) {
      Text(this.row.header)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().textSecondary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .onClick(() => {
          this.toggle();
        })

      Text(`+${this.row.additions}`)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().diffAddGreen)
      Text(`-${this.row.deletions}`)
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontFamily(MONO_FONT)
        .fontColor(this.palette().diffDelRed)
      Text(this.copied ? '已复制' : '复制')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.copied
          ? this.palette().successGreen
          : this.palette().accentLink)
        .onClick(() => {
          this.copyHunk();
        })
      Text(this.row.expanded ? '收起' : '展开')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor(this.palette().accentLink)
        .onClick(() => {
          this.toggle();
        })
    }
    .width('100%')
    .constraintSize({ minHeight: KimiRowHeight.COMPACT })
    .padding({ left: KimiSpacing.XS, right: KimiSpacing.XS, top: 4, bottom: 4 })
    .attributeModifier(new RowPressFeedback(this.isDark, this.palette().surfaceSubtle))
  }
}

@ComponentV2
export struct DiffBodyView {
  @Param diff: ParsedDiff = new ParsedDiff();
  @Param isDark: boolean = false;
  @Param compact: boolean = false;
  @Param collapsedHunks: string[] = [];
  @Param onToggleHunk?: (hunkKey: string) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private rows: DiffRenderRow[] = [];

  aboutToAppear(): void {
    this.rebuildRows();
  }

  @Monitor('diff', 'collapsedHunks')
  onRowsInvalidated(): void {
    this.rebuildRows();
  }

  private rebuildRows(): void {
    this.rows = buildDiffRenderRows(this.diff, this.collapsedHunks);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private lineBg(kind: DiffLineKind): ResourceColor {
    if (kind === 'add') {
      return this.palette().diffAddSoft;
    }
    if (kind === 'remove') {
      return this.palette().diffDelSoft;
    }
    return Color.Transparent;
  }

  @Builder
  private renderEmptyState(): void {
    Column({ space: KimiSpacing.XXS }) {
      Text(this.diff.isBinaryNotice
        ? '该文件的改动为二进制内容，无法按文本 Hunk 展开。'
        : '该文件暂无文本差异（可能为未跟踪文件或与 HEAD 一致）。')
        .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
        .fontColor(this.palette().textSecondary)
        .width('100%')
      Text('可回到上方文件列表选择其他改动文件，或切换到「本轮改动」查看回合内变更。')
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(KimiSpacing.SM)
    .borderRadius(KimiRadiusScale.SMALL)
    .backgroundColor(this.palette().surfaceSubtle)
  }

  build() {
    Column({ space: KimiSpacing.XS }) {
      Row({ space: KimiSpacing.XS }) {
        Text(`+${this.diff.additions}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily(MONO_FONT)
          .fontColor(this.palette().diffAddGreen)
        Text(`-${this.diff.deletions}`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontFamily(MONO_FONT)
          .fontColor(this.palette().diffDelRed)
        Text(`${this.diff.hunks.length} 个 Hunk`)
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
        if (this.diff.isBinaryNotice) {
          WsBadge({ label: '二进制改动', tone: 'amber', isDark: this.isDark })
        }
      }
      .width('100%')

      if (this.diff.isEmpty) {
        this.renderEmptyState()
      } else {
        List({ space: 0 }) {
          Repeat(this.rows)
            .each((repeatItem: RepeatItem<DiffRenderRow>) => {
              ListItem() {
                if (repeatItem.item.kind === 'hunk') {
                  DiffHunkHeaderRow({
                    row: repeatItem.item,
                    diff: this.diff,
                    isDark: this.isDark,
                    onToggle: (hunkKey: string): void => {
                      if (this.onToggleHunk !== undefined) {
                        this.onToggleHunk(hunkKey);
                      }
                    }
                  })
                } else {
                  DiffLineRow({
                    row: repeatItem.item,
                    isDark: this.isDark,
                    compact: this.compact
                  })
                }
              }
              .backgroundColor(repeatItem.item.kind === 'line'
                ? this.lineBg(repeatItem.item.lineKind)
                : Color.Transparent)
            })
            .key((row: DiffRenderRow) => row.key)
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
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

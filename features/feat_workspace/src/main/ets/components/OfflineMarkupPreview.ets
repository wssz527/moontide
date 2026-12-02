import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

export type OfflineMarkupKind = 'html' | 'svg';

const OFFLINE_SANDBOX_CSP: string =
  "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; script-src 'none';";

function sanitizeSvgMarkup(raw: string): string {
  return raw
    .replace(/<\?xml[\s\S]*?\?>/gi, '')
    .replace(/<!DOCTYPE[^>]*>/gi, '')
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<script\b[^>]*\/?>/gi, '')
    .replace(/<foreignObject\b[^>]*>[\s\S]*?<\/foreignObject>/gi, '')
    .replace(/<foreignObject\b[^>]*\/?>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(
      /(?:xlink:)?href\s*=\s*(?:"\s*(?:javascript|vbscript|data:text\/html)[^"]*"|'\s*(?:javascript|vbscript|data:text\/html)[^']*'|(?:\s*(?:javascript|vbscript|data:text\/html)[^\s>]*))/gi,
      ''
    );
}

function extractStyleBlocks(markup: string): string[] {
  const blocks: string[] = [];
  const styleRegex: RegExp = /<style\b[^>]*>[\s\S]*?<\/style>/gi;
  let match: RegExpExecArray | null = styleRegex.exec(markup);
  while (match !== null) {
    blocks.push(match[0]);
    match = styleRegex.exec(markup);
  }
  return blocks;
}

function sanitizeHtmlMarkup(raw: string): string {
  const cleaned: string = raw
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<script\b[^>]*\/?>/gi, '')
    .replace(/<iframe\b[^>]*>[\s\S]*?<\/iframe>/gi, '')
    .replace(/<iframe\b[^>]*\/?>/gi, '')
    .replace(/<object\b[^>]*>[\s\S]*?<\/object>/gi, '')
    .replace(/<object\b[^>]*\/?>/gi, '')
    .replace(/<embed\b[^>]*>/gi, '')
    .replace(/<meta\b[^>]*>/gi, '')
    .replace(/<base\b[^>]*>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(
      /(?:href|src|action|xlink:href)\s*=\s*(?:"\s*(?:javascript|vbscript|data:text\/html)[^"]*"|'\s*(?:javascript|vbscript|data:text\/html)[^']*'|(?:\s*(?:javascript|vbscript|data:text\/html)[^\s>]*))/gi,
      ''
    );
  const bodyMatch: RegExpExecArray | null = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(cleaned);
  if (bodyMatch !== null) {
    const outsideBefore: string = cleaned.substring(0, bodyMatch.index);
    const outsideAfter: string = cleaned.substring(bodyMatch.index + bodyMatch[0].length);
    const styleBlocks: string[] = extractStyleBlocks(outsideBefore).concat(extractStyleBlocks(outsideAfter));
    if (styleBlocks.length > 0) {
      return `${styleBlocks.join('\n')}\n${bodyMatch[1]}`;
    }
    return bodyMatch[1];
  }
  return cleaned;
}

function buildOfflineMarkupDocument(kind: OfflineMarkupKind, source: string, isDark: boolean): string {
  const bg: string = isDark ? '#121212' : '#FFFFFF';
  const cardBg: string = isDark ? '#1F1F1F' : '#F5F5F5';
  const fg: string = isDark ? '#E8E8E8' : '#191919';
  const border: string = isDark ? '#2E2E30' : '#E2E6EC';
  const accent: string = isDark ? '#4C9BFF' : '#1783FF';

  const baseCss: string = `
    * { box-sizing: border-box; }
    html, body {
      margin: 0;
      padding: 0;
      background: ${bg};
      color: ${fg};
      font-family: -apple-system, BlinkMacSystemFont, "HarmonyOS Sans", sans-serif;
      font-size: 14px;
      line-height: 1.55;
      overflow: auto;
    }
    #viewport {
      padding: 12px;
      min-height: 100vh;
    }
    #stage {
      display: flex;
      align-items: center;
      justify-content: center;
      min-height: 100vh;
      width: 100%;
      padding: 12px;
    }
    #svg-box {
      width: 100%;
    }
    #svg-box svg {
      display: block;
      margin: 0 auto;
      max-width: 100%;
      height: auto;
    }
    img { max-width: 100%; height: auto; }
    pre, code {
      font-family: "HarmonyOS Sans Mono", monospace;
      background: ${cardBg};
      border-radius: 6px;
    }
    table { border-collapse: collapse; width: 100%; }
    th, td { border: 1px solid ${border}; padding: 6px 8px; text-align: left; }
    a { color: ${accent}; pointer-events: none; text-decoration: underline; }
  `;

  if (kind === 'svg') {
    const safeSvg: string = sanitizeSvgMarkup(source);
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="${OFFLINE_SANDBOX_CSP}"><style>${baseCss}</style></head><body><div id="stage"><div id="svg-box">${safeSvg}</div></div></body></html>`;
  }

  const safeHtml: string = sanitizeHtmlMarkup(source);
  return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="${OFFLINE_SANDBOX_CSP}"><style>${baseCss}</style></head><body><div id="viewport">${safeHtml}</div></body></html>`;
}

function isBlankSandboxUrl(rawUrl: string): boolean {
  const normalized: string = rawUrl.trim().toLowerCase();
  return normalized.length === 0 || normalized === 'about:blank';
}

@ComponentV2
export struct OfflineMarkupPreview {
  @Param kind: OfflineMarkupKind = 'html';
  @Param source: string = '';
  @Param isDark: boolean = false;
  @Param compact: boolean = false;
  @Param fullScreen: boolean = false;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private blockedNavNotice: string = '';

  private webController: webview.WebviewController = new webview.WebviewController();
  private controllerAttached: boolean = false;
  private allowNextDataLoad: boolean = false;
  private loadedBlankOnce: boolean = false;
  private hasLoadedMarkup: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.blockedNavNotice = '';
    this.loadedBlankOnce = false;
    this.hasLoadedMarkup = false;
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.controllerAttached = false;
    this.allowNextDataLoad = false;
    this.hasLoadedMarkup = false;
  }

  @Monitor('source', 'kind', 'isDark')
  onContentInvalidated(): void {
    this.blockedNavNotice = '';
    this.hasLoadedMarkup = false;
    if (!this.hasContent()) {
      this.controllerAttached = false;
      this.allowNextDataLoad = false;
      return;
    }
    this.loadSandboxContent();
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private hasContent(): boolean {
    return this.source.trim().length > 0;
  }

  private previewHeight(): number {
    return this.fullScreen ? 540 : (this.compact ? 300 : 380);
  }

  private loadSandboxContent(): void {
    if (!this.controllerAttached || this.disposed || !this.hasContent()) {
      return;
    }
    const html: string = buildOfflineMarkupDocument(this.kind, this.source, this.isDark);
    const bytes: Uint8Array = new util.TextEncoder().encodeInto(html);
    const encoded: string = new util.Base64Helper().encodeToStringSync(bytes);
    try {
      this.allowNextDataLoad = true;
      this.webController.loadData(encoded, 'text/html', 'base64');
    } catch (_err) {
      this.allowNextDataLoad = false;
    }
  }

  build() {
    if (!this.hasContent()) {
      Column() {
        Text(this.kind === 'svg' ? '当前 SVG 文件暂无可预览的矢量内容。' : '当前 HTML 文件暂无可预览的网页内容。')
          .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
          .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
          .fontColor(this.palette().textTertiary)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(KimiSpacing.SM)
      .borderRadius(KimiRadius.SM)
      .backgroundColor(this.palette().surfaceSubtle)
    } else {
      Column({ space: 0 }) {
        if (this.blockedNavNotice.length > 0) {
          Text(this.blockedNavNotice)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(16, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .padding({ left: KimiSpacing.SM, right: KimiSpacing.SM, top: 5, bottom: 5 })
            .backgroundColor(this.palette().warningAmberSoft)
            .width('100%')
        }

        Web({ src: 'about:blank', controller: this.webController })
          .width('100%')
          .height(this.previewHeight())
          .javaScriptAccess(false)
          .blockNetwork(true)
          .fileAccess(false)
          .domStorageAccess(false)
          .databaseAccess(false)
          .geolocationAccess(false)
          .onlineImageAccess(false)
          .mixedMode(MixedMode.None)
          .darkMode(this.isDark ? WebDarkMode.On : WebDarkMode.Off)
          .backgroundColor(this.palette().canvasBg)
          .onControllerAttached(() => {
            this.controllerAttached = true;
            this.loadSandboxContent();
          })
          .onPageEnd((event?: OnPageEndEvent) => {
            const endedUrl: string = event?.url ?? '';
            if (isBlankSandboxUrl(endedUrl)) {
              if (!this.hasLoadedMarkup && !this.loadedBlankOnce) {
                this.loadedBlankOnce = true;
                this.loadSandboxContent();
              }
              return;
            }
            this.hasLoadedMarkup = true;
            this.allowNextDataLoad = false;
          })
          .onDisAppear(() => {
            this.controllerAttached = false;
            this.allowNextDataLoad = false;
            this.loadedBlankOnce = false;
            this.hasLoadedMarkup = false;
            this.webController = new webview.WebviewController();
          })
          .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
            const targetUrl: string = event.data.getRequestUrl();
            if (isBlankSandboxUrl(targetUrl)) {
              return false;
            }
            if (this.allowNextDataLoad && targetUrl.trim().toLowerCase().startsWith('data:text/html')) {
              this.allowNextDataLoad = false;
              return false;
            }
            this.blockedNavNotice = '已拦截沙箱外部跳转请求（本地离线隔离模式）';
            return true;
          })
      }
      .width('100%')
      .borderRadius(KimiRadius.SM)
      .border({ width: 0.5, color: this.palette().borderHairline })
      .backgroundColor(this.palette().canvasBg)
      .clip(true)
    }
  }
}

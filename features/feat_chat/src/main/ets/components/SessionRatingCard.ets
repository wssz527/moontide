import {
  AppFontScaleKey,
  getKimiPalette,
  KimiRadius,
  KimiSpacing,
  KimiTypography,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { DataSourceProvider, RatingAppearance, RatingEvent, RemoteApiError, RemoteSourceSnapshot } from '@kimi/core_network';

@ComponentV2
export struct SessionRatingCard {
  @Param turnId: string = '';
  @Param isDark: boolean = false;
  @Param fontScale: AppFontScaleKey = 'standard';
  @Local private appearance: RatingAppearance | undefined = undefined;
  @Local private busy: boolean = false;
  @Local private notice: string = '';
  private source?: RemoteSourceSnapshot;
  private closed: boolean = false;
  private shown: boolean = false;
  private showing?: Promise<void>;

  aboutToAppear(): void {
    this.source = DataSourceProvider.captureRemoteSource();
    this.closed = false;
    void this.evaluate();
  }

  aboutToDisappear(): void {
    this.closed = true;
    if (!this.busy && this.appearance !== undefined) {
      void this.abandon(this.appearance.id);
    }
  }

  private async evaluate(): Promise<void> {
    const source = this.source;
    if (this.busy || source === undefined || !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return;
    }
    this.busy = true;
    this.notice = '';
    try {
      const result = await source.source.evaluateRating(source.sessionId, this.turnId, source.hostId);
      if (this.closed && result !== undefined) {
        await this.abandon(result.id);
      } else if (DataSourceProvider.isRemoteSourceCurrent(source)) {
        this.appearance = result;
      }
    } catch (err) {
      if (!this.closed && DataSourceProvider.isRemoteSourceCurrent(source) &&
        !(err instanceof RemoteApiError && (err.httpStatus === 404 || err.isCapabilityUnsupported()))) {
        this.notice = '评分邀请读取失败，点按重试';
      }
    } finally {
      this.busy = false;
    }
  }

  private async abandon(id: string): Promise<void> {
    const source = this.source;
    try {
      await this.showing;
    } catch (_err) {}
    if (source !== undefined && DataSourceProvider.isRemoteSourceCurrent(source, false)) {
      try {
        await source.source.reportRating(source.sessionId, id, 'abandon', source.hostId);
      } catch (_err) {}
    }
  }

  private markShown(): Promise<void> {
    const source = this.source;
    const id = this.appearance?.id;
    if (source === undefined || id === undefined || this.shown || this.closed ||
      !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return Promise.resolve();
    }
    if (this.showing === undefined) {
      this.showing = source.source.reportRating(source.sessionId, id, 'shown', source.hostId)
        .then(() => { this.shown = true; })
        .finally(() => { this.showing = undefined; });
    }
    return this.showing;
  }

  private async respond(event: RatingEvent): Promise<void> {
    const source = this.source;
    const id = this.appearance?.id;
    if (this.busy || this.closed || id === undefined || source === undefined ||
      !DataSourceProvider.isRemoteSourceCurrent(source)) {
      return;
    }
    this.busy = true;
    this.notice = '';
    try {
      await this.markShown();
      if (this.closed || !DataSourceProvider.isRemoteSourceCurrent(source)) {
        await this.abandon(id);
        return;
      }
      await source.source.reportRating(source.sessionId, id, event, source.hostId);
      this.appearance = undefined;
      this.notice = event === 'dismissed' ? '' : '评分已提交';
    } catch (_err) {
      this.notice = '评分未确认，请重新选择';
    } finally {
      this.busy = false;
    }
  }

  @Builder
  private choice(label: string, value: RatingEvent): void {
    Button(label)
      .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.fontScale))
      .fontColor(getKimiPalette(this.isDark).accentLink)
      .backgroundColor(getKimiPalette(this.isDark).surfaceCard)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .constraintSize({ minHeight: 36 })
      .opacity(this.busy ? 0.5 : 1)
      .enabled(!this.busy)
      .margin({ right: KimiSpacing.XS, bottom: KimiSpacing.XS })
      .onClick(() => { void this.respond(value); })
  }

  build() {
    if (this.appearance !== undefined || this.notice.length > 0) {
      Column({ space: KimiSpacing.XS }) {
        if (this.appearance !== undefined) {
          Text(this.appearance.survey === 'long_context' ? '这次长对话的回答对你有帮助吗？' : '这次会话体验如何？')
            .fontSize(scaleFontSize(KimiTypography.BODY, this.fontScale))
            .lineHeight(scaleLineHeight(21, this.fontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor(getKimiPalette(this.isDark).textPrimary)
          Flex({ wrap: FlexWrap.Wrap }) {
            this.choice('不满意', 'bad')
            this.choice('一般', 'fine')
            this.choice('满意', 'good')
            this.choice('跳过', 'dismissed')
          }
          .width('100%')
          .onVisibleAreaChange([0], (visible: boolean) => {
            if (visible) { void this.markShown().catch(() => {}); }
          })
        }
        if (this.notice.length > 0) {
          Text(this.notice)
            .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.fontScale))
            .fontColor(getKimiPalette(this.isDark).textSecondary)
            .onClick(() => {
              if (this.appearance === undefined && !this.shown) { void this.evaluate(); }
            })
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding(KimiSpacing.MD)
      .borderRadius(KimiRadius.MD)
      .backgroundColor(getKimiPalette(this.isDark).surfaceSubtle)
    }
  }
}

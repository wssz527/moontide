import { image } from '@kit.ImageKit';
import {
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize
} from '@kimi/core_design';
import { DataSourceProvider, RemoteSourceSnapshot } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  ChatContextImageItem,
  contextImageSourceLabel
} from '../../models/ChatContextImages';
import {
  CachedPixelMapEntry,
  acquireContextImagePixelMap,
  releaseContextImagePixelMap
} from '../cards/ContextImageThumbnail';

const DOUBLE_TAP_ZOOM_SCALE: number = 2.2;
const MIN_ZOOM_SCALE: number = 1.0;
const MAX_ZOOM_SCALE: number = 4.0;
const ZOOM_ACTIVE_THRESHOLD: number = 1.02;

@ComponentV2
struct ContextImageGallerySlide {
  @Param item: ChatContextImageItem = new ChatContextImageItem('', '', 'workspace_file', '');
  @Param isActive: boolean = false;
  @Param onZoomChanged?: (zoomed: boolean) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private pixelMap?: image.PixelMap = undefined;
  @Local private loading: boolean = false;
  @Local private externalFailed: boolean = false;
  @Local private scaleValue: number = MIN_ZOOM_SCALE;
  @Local private offsetX: number = 0;
  @Local private offsetY: number = 0;

  private cacheEntry?: CachedPixelMapEntry = undefined;
  private loadSeq: number = 0;
  private disposed: boolean = false;
  private pinchBaseScale: number = MIN_ZOOM_SCALE;
  private panBaseX: number = 0;
  private panBaseY: number = 0;

  aboutToAppear(): void {
    this.disposed = false;
    void this.loadSlideImage();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadSeq += 1;
    this.releaseLoadedEntry();
  }

  @Monitor('item')
  onItemChanged(): void {
    this.resetZoom(false);
    void this.loadSlideImage();
  }

  @Monitor('isActive')
  onActiveChanged(): void {
    if (!this.isActive && this.scaleValue > MIN_ZOOM_SCALE) {
      this.resetZoom(false);
    }
  }

  private releaseLoadedEntry(): void {
    if (this.cacheEntry !== undefined) {
      releaseContextImagePixelMap(this.cacheEntry);
      this.cacheEntry = undefined;
    }
    this.pixelMap = undefined;
  }

  private async loadSlideImage(): Promise<void> {
    const seq: number = ++this.loadSeq;
    this.externalFailed = false;
    this.releaseLoadedEntry();

    if (this.item.sourceKind === 'external_url') {
      this.loading = false;
      return;
    }

    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(
      this.item.sessionId, this.item.hostId
    );
    this.loading = true;
    try {
      const entry: CachedPixelMapEntry | undefined = await acquireContextImagePixelMap(this.item, snapshot);
      if (this.disposed || seq !== this.loadSeq) {
        releaseContextImagePixelMap(entry);
        return;
      }
      this.cacheEntry = entry;
      this.pixelMap = entry?.pixelMap;
    } catch (_err) {
      if (!this.disposed && seq === this.loadSeq) {
        this.pixelMap = undefined;
      }
    } finally {
      if (!this.disposed && seq === this.loadSeq) {
        this.loading = false;
      }
    }
  }

  private notifyZoomState(): void {
    if (this.isActive) {
      this.onZoomChanged?.(this.scaleValue > ZOOM_ACTIVE_THRESHOLD);
    }
  }

  private resetZoom(animated: boolean): void {
    const apply = (): void => {
      this.scaleValue = MIN_ZOOM_SCALE;
      this.offsetX = 0;
      this.offsetY = 0;
    };
    if (animated) {
      this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, apply);
    } else {
      apply();
    }
    this.notifyZoomState();
  }

  private toggleDoubleTapZoom(): void {
    const nextScale: number = this.scaleValue > 1.05 ? MIN_ZOOM_SCALE : DOUBLE_TAP_ZOOM_SCALE;
    this.getUIContext().animateTo({ curve: MotionCurves.springMicro() }, () => {
      this.scaleValue = nextScale;
      this.offsetX = 0;
      this.offsetY = 0;
    });
    this.notifyZoomState();
  }

  private displayTitle(): string {
    if (this.item.title.length > 0) {
      return this.item.title;
    }
    if (this.item.filePath.length > 0) {
      return this.item.filePath;
    }
    return this.item.src.length > 0 ? this.item.src : '图片';
  }

  private detailSubtitle(): string {
    if (this.item.filePath.length > 0) {
      return this.item.filePath;
    }
    return this.item.src.length > 0 ? this.item.src : '当前为示例占位图，仍可引用到对话';
  }

  @Builder
  private renderPlaceholderCard(): void {
    Column({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.picture'))
        .fontSize(42)
        .fontColor(['#B3FFFFFF'])
      Text(this.displayTitle())
        .fontSize(scaleFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .textAlign(TextAlign.Center)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(`${contextImageSourceLabel(this.item.sourceKind)} · ${this.detailSubtitle()}`)
        .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontColor('#99FFFFFF')
        .textAlign(TextAlign.Center)
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('82%')
    .constraintSize({ maxWidth: 340 })
    .padding({ left: 24, right: 24, top: 28, bottom: 28 })
    .borderRadius(KimiRadiusScale.LARGE)
    .backgroundColor('#1AFFFFFF')
    .border({ width: 0.5, color: '#29FFFFFF' })
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.item.sourceKind === 'external_url' && this.item.src.length > 0 && !this.externalFailed) {
        Image(this.item.src)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .scale({ x: this.scaleValue, y: this.scaleValue })
          .translate({ x: this.offsetX, y: this.offsetY })
          .onError(() => {
            this.externalFailed = true;
          })
      } else if (this.pixelMap !== undefined) {
        Image(this.pixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .scale({ x: this.scaleValue, y: this.scaleValue })
          .translate({ x: this.offsetX, y: this.offsetY })
      } else if (this.loading) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color('#CCFFFFFF')
          Text('正在加载图片…')
            .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
            .fontColor('#99FFFFFF')
        }
        .alignItems(HorizontalAlign.Center)
      } else {
        this.renderPlaceholderCard()
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .gesture(
      GestureGroup(GestureMode.Parallel,
        TapGesture({ count: 2 })
          .onAction(() => {
            this.toggleDoubleTapZoom();
          }),
        PinchGesture({ fingers: 2 })
          .onActionStart(() => {
            this.pinchBaseScale = this.scaleValue;
          })
          .onActionUpdate((event: GestureEvent) => {
            const next: number = Math.max(MIN_ZOOM_SCALE, Math.min(MAX_ZOOM_SCALE, this.pinchBaseScale * event.scale));
            this.scaleValue = next;
            if (next <= ZOOM_ACTIVE_THRESHOLD) {
              this.offsetX = 0;
              this.offsetY = 0;
            }
            this.notifyZoomState();
          })
          .onActionEnd(() => {
            if (this.scaleValue <= 1.04) {
              this.resetZoom(true);
            } else {
              this.notifyZoomState();
            }
          }),
        PanGesture({ fingers: 1 })
          .onActionStart(() => {
            this.panBaseX = this.offsetX;
            this.panBaseY = this.offsetY;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (this.scaleValue > ZOOM_ACTIVE_THRESHOLD) {
              const limit: number = (this.scaleValue - 1) * 180;
              this.offsetX = Math.max(-limit, Math.min(limit, this.panBaseX + event.offsetX));
              this.offsetY = Math.max(-limit, Math.min(limit, this.panBaseY + event.offsetY));
            }
          })
      )
    )
    .onGestureJudgeBegin((gestureInfo: GestureInfo, _event: BaseGestureEvent): GestureJudgeResult => {
      if (gestureInfo.type === GestureControl.GestureType.PAN_GESTURE && this.scaleValue <= ZOOM_ACTIVE_THRESHOLD) {
        return GestureJudgeResult.REJECT;
      }
      return GestureJudgeResult.CONTINUE;
    })
  }
}

@ComponentV2
export struct ContextImageGalleryModal {
  @Param images: ChatContextImageItem[] = [];
  @Param initialIndex: number = 0;
  @Param isDark: boolean = true;
  @Param topSafeAreaVp: number = 38;
  @Param bottomSafeAreaVp: number = 24;
  @Param avoidNavBar: boolean = false;
  @Param onClose?: () => void = undefined;
  @Param onQuote?: (item: ChatContextImageItem) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private currentIndex: number = 0;
  @Local private slideZoomed: boolean = false;

  private swiperController: SwiperController = new SwiperController();

  aboutToAppear(): void {
    this.syncInitialIndex();
  }

  @Monitor('initialIndex', 'images')
  onGalleryInputChanged(): void {
    this.syncInitialIndex();
  }

  private syncInitialIndex(): void {
    if (this.images.length === 0) {
      this.currentIndex = 0;
      this.slideZoomed = false;
      return;
    }
    const clamped: number = Math.max(0, Math.min(this.images.length - 1, this.initialIndex));
    this.currentIndex = clamped;
    this.slideZoomed = false;
  }

  private safeIndex(): number {
    if (this.images.length === 0) {
      return 0;
    }
    return Math.max(0, Math.min(this.images.length - 1, this.currentIndex));
  }

  private currentImage(): ChatContextImageItem | undefined {
    if (this.images.length === 0) {
      return undefined;
    }
    return this.images[this.safeIndex()];
  }

  private subtitleOf(item: ChatContextImageItem): string {
    const label: string = contextImageSourceLabel(item.sourceKind);
    if (item.filePath.length > 0) {
      return `${label} · ${item.filePath}`;
    }
    if (item.src.length > 0 && item.src !== item.title) {
      return `${label} · ${item.src}`;
    }
    return label;
  }

  @Builder
  private renderTopBar(): void {
    Row({ space: KimiSpacing.SM }) {
      Text(`${this.safeIndex() + 1} / ${this.images.length}`)
        .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor('#26FFFFFF')

      Blank()

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(15)
          .fontColor(['#FFFFFF'])
      }
      .width(36)
      .height(36)
      .backgroundColor('#26FFFFFF')
      .accessibilityText('关闭图片预览')
      .onClick(() => {
        this.onClose?.();
      })
    }
    .width('100%')
    .padding({
      left: KimiSpacing.MD,
      right: KimiSpacing.MD,
      top: Math.max(this.topSafeAreaVp, 24) + (this.avoidNavBar ? 62 : 8),
      bottom: KimiSpacing.XS
    })
    .alignItems(VerticalAlign.Center)
  }

  private currentTitle(): string {
    const item: ChatContextImageItem | undefined = this.currentImage();
    if (item === undefined) {
      return '上下文图片';
    }
    return item.title.length > 0 ? item.title : '上下文图片';
  }

  private currentSubtitle(): string {
    const item: ChatContextImageItem | undefined = this.currentImage();
    if (item === undefined) {
      return '';
    }
    return this.subtitleOf(item);
  }

  @Builder
  private renderBottomBar(): void {
    if (this.currentImage() !== undefined) {
      Row({ space: KimiSpacing.SM }) {
        Column({ space: 2 }) {
          Text(this.currentTitle())
            .fontSize(scaleFontSize(KimiTypography.BODY, this.prefs.appFontScale))
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.currentSubtitle())
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor('#99FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.quote'))
              .fontSize(13)
              .fontColor(['#FFFFFF'])
            Text('引用到对话')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 14, right: 14 })
        }
        .constraintSize({ minHeight: 38 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor('#1783FF')
        .accessibilityText('引用当前图片到对话输入框')
        .onClick(() => {
          const active: ChatContextImageItem | undefined = this.currentImage();
          if (active !== undefined) {
            this.onQuote?.(active);
          }
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: Math.max(this.bottomSafeAreaVp, 16) + 12
      })
    }
  }

  build() {
    Column() {
      this.renderTopBar()

      Swiper(this.swiperController) {
        ForEach(this.images, (img: ChatContextImageItem, index: number) => {
          ContextImageGallerySlide({
            item: img,
            isActive: index === this.safeIndex(),
            onZoomChanged: (zoomed: boolean) => {
              this.slideZoomed = zoomed;
            }
          })
        }, (img: ChatContextImageItem) => img.id)
      }
      .index(this.safeIndex())
      .loop(false)
      .indicator(false)
      .disableSwipe(this.slideZoomed)
      .width('100%')
      .layoutWeight(1)
      .onChange((index: number) => {
        this.currentIndex = index;
        this.slideZoomed = false;
      })

      this.renderBottomBar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F20D0D0D')
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .transition(TransitionEffect.OPACITY
      .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
      .animation({ curve: MotionCurves.springSheet() }))
    .onClick(() => {})
  }
}

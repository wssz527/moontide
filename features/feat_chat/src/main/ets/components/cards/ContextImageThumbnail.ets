import { image } from '@kit.ImageKit';
import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiTypography,
  scaleChromeFontSize
} from '@kimi/core_design';
import { DataSourceProvider, RemoteSourceSnapshot } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';
import {
  ChatContextImageItem,
  contextImageCanonicalKey,
  resolveSessionMediaFileId
} from '../../models/ChatContextImages';

const MAX_PIXELMAP_CACHE_ENTRIES: number = 32;

export class CachedPixelMapEntry {
  readonly key: string;
  readonly pixelMap: image.PixelMap;
  refCount: number = 0;
  evicted: boolean = false;

  constructor(key: string, pixelMap: image.PixelMap) {
    this.key = key;
    this.pixelMap = pixelMap;
  }
}

class ContextImagePixelMapCache {
  private entries: Map<string, CachedPixelMapEntry> = new Map<string, CachedPixelMapEntry>();
  private inFlight: Map<string, Promise<void>> = new Map<string, Promise<void>>();

  private buildKey(item: ChatContextImageItem, snapshot: RemoteSourceSnapshot): string {
    const resolvedSession: string = item.sessionId.length > 0 ? item.sessionId : snapshot.sessionId;
    const resolvedHost: string = item.hostId.length > 0 ? item.hostId : snapshot.hostId;
    return `${snapshot.mode}::${snapshot.accountId}::${snapshot.deviceId}::${resolvedHost}::${resolvedSession}::${contextImageCanonicalKey(item)}`;
  }

  private pin(key: string): CachedPixelMapEntry | undefined {
    const existing: CachedPixelMapEntry | undefined = this.entries.get(key);
    if (existing === undefined || existing.evicted) {
      return undefined;
    }
    this.entries.delete(key);
    this.entries.set(key, existing);
    existing.refCount += 1;
    return existing;
  }

  private store(key: string, pixelMap: image.PixelMap): void {
    const existing: CachedPixelMapEntry | undefined = this.entries.get(key);
    if (existing !== undefined) {
      void pixelMap.release().catch(() => undefined);
      return;
    }
    const entry: CachedPixelMapEntry = new CachedPixelMapEntry(key, pixelMap);
    this.entries.set(key, entry);
    this.evictOverflow();
  }

  private evictOverflow(): void {
    while (this.entries.size > MAX_PIXELMAP_CACHE_ENTRIES) {
      let oldestKey: string = '';
      let found: boolean = false;
      this.entries.forEach((_value: CachedPixelMapEntry, key: string) => {
        if (!found) {
          oldestKey = key;
          found = true;
        }
      });
      if (!found) {
        return;
      }
      const oldest: CachedPixelMapEntry | undefined = this.entries.get(oldestKey);
      this.entries.delete(oldestKey);
      if (oldest !== undefined) {
        oldest.evicted = true;
        if (oldest.refCount <= 0) {
          void oldest.pixelMap.release().catch(() => undefined);
        }
      }
    }
  }

  private async fetchBytes(item: ChatContextImageItem, snapshot: RemoteSourceSnapshot): Promise<ArrayBuffer> {
    const resolvedSession: string = item.sessionId.length > 0 ? item.sessionId : snapshot.sessionId;
    const resolvedHost: string = item.hostId.length > 0 ? item.hostId : snapshot.hostId;
    if (item.sourceKind === 'uploaded') {
      if (item.uploadId.length === 0) {
        return new ArrayBuffer(0);
      }
      return await snapshot.source.downloadUploadedFileBytes(item.uploadId, resolvedHost);
    }
    if (item.sourceKind === 'session_media') {
      const mediaId: string = resolveSessionMediaFileId(item.src);
      if (resolvedSession.length === 0 || mediaId.length === 0) {
        return new ArrayBuffer(0);
      }
      return await snapshot.source.downloadSessionMediaBytes(resolvedSession, mediaId, resolvedHost);
    }
    if (item.sourceKind === 'workspace_file') {
      if (resolvedSession.length === 0 || item.filePath.length === 0) {
        return new ArrayBuffer(0);
      }
      return await snapshot.source.downloadSessionFileBytes(resolvedSession, item.filePath, resolvedHost);
    }
    return new ArrayBuffer(0);
  }

  private async loadAndCache(
    item: ChatContextImageItem,
    snapshot: RemoteSourceSnapshot,
    key: string
  ): Promise<void> {
    try {
      const bytes: ArrayBuffer = await this.fetchBytes(item, snapshot);
      if (bytes.byteLength === 0) {
        return;
      }
      const imgSource: image.ImageSource = image.createImageSource(bytes);
      try {
        const decoded: image.PixelMap = await imgSource.createPixelMap();
        this.store(key, decoded);
      } finally {
        void imgSource.release().catch(() => undefined);
      }
    } catch (_err) {
      return;
    }
  }

  async acquire(
    item: ChatContextImageItem,
    snapshot: RemoteSourceSnapshot
  ): Promise<CachedPixelMapEntry | undefined> {
    if (item.sourceKind === 'external_url' || snapshot.mode === 'mock_demo') {
      return undefined;
    }
    const key: string = this.buildKey(item, snapshot);
    const cached: CachedPixelMapEntry | undefined = this.pin(key);
    if (cached !== undefined) {
      return cached;
    }
    let pending: Promise<void> | undefined = this.inFlight.get(key);
    if (pending === undefined) {
      pending = this.loadAndCache(item, snapshot, key).finally(() => {
        this.inFlight.delete(key);
      });
      this.inFlight.set(key, pending);
    }
    await pending;
    return this.pin(key);
  }

  release(entry: CachedPixelMapEntry | undefined): void {
    if (entry === undefined) {
      return;
    }
    entry.refCount = entry.refCount > 0 ? entry.refCount - 1 : 0;
    if (entry.evicted && entry.refCount === 0) {
      void entry.pixelMap.release().catch(() => undefined);
    }
  }
}

const sharedPixelMapCache: ContextImagePixelMapCache = new ContextImagePixelMapCache();

export function acquireContextImagePixelMap(
  item: ChatContextImageItem,
  snapshot: RemoteSourceSnapshot
): Promise<CachedPixelMapEntry | undefined> {
  return sharedPixelMapCache.acquire(item, snapshot);
}

export function releaseContextImagePixelMap(entry: CachedPixelMapEntry | undefined): void {
  sharedPixelMapCache.release(entry);
}

class ContextImageRowSlice {
  readonly key: string;
  readonly items: ChatContextImageItem[];
  readonly spacers: number[];

  constructor(key: string, items: ChatContextImageItem[], spacers: number[]) {
    this.key = key;
    this.items = items;
    this.spacers = spacers;
  }
}

@ObservedV2
export class ContextImageLoader {
  @Trace pixelMap?: image.PixelMap = undefined;
  @Trace loading: boolean = false;
  @Trace externalFailed: boolean = false;

  private cacheEntry?: CachedPixelMapEntry = undefined;
  private loadSeq: number = 0;
  private disposed: boolean = false;

  release(): void {
    if (this.cacheEntry !== undefined) {
      releaseContextImagePixelMap(this.cacheEntry);
      this.cacheEntry = undefined;
    }
    this.pixelMap = undefined;
  }

  dispose(): void {
    this.disposed = true;
    this.loadSeq += 1;
    this.release();
  }

  async load(item: ChatContextImageItem): Promise<void> {
    this.disposed = false;
    const seq: number = ++this.loadSeq;
    this.externalFailed = false;
    this.release();

    if (item.sourceKind === 'external_url') {
      this.loading = false;
      return;
    }

    const snapshot: RemoteSourceSnapshot = DataSourceProvider.captureRemoteSource(
      item.sessionId, item.hostId
    );
    this.loading = true;
    try {
      const entry: CachedPixelMapEntry | undefined = await acquireContextImagePixelMap(item, snapshot);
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
}

export function contextImageDisplayTitle(item: ChatContextImageItem): string {
  if (item.title.length > 0) {
    return item.title;
  }
  if (item.filePath.length > 0) {
    return item.filePath;
  }
  return item.src.length > 0 ? item.src : '图片';
}

@ComponentV2
export struct ContextImageThumbnail {
  @Param item: ChatContextImageItem = new ChatContextImageItem('', '', 'workspace_file', '');
  @Param isDark: boolean = false;
  @Param tileHeight: number = 160;
  @Param compact: boolean = false;
  @Param onPreview?: (item: ChatContextImageItem) => void = undefined;
  @Param onQuote?: (item: ChatContextImageItem) => void = undefined;

  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  private readonly loader: ContextImageLoader = new ContextImageLoader();

  aboutToAppear(): void {
    void this.loader.load(this.item);
  }

  aboutToDisappear(): void {
    this.loader.dispose();
  }

  @Monitor('item')
  onItemChanged(): void {
    void this.loader.load(this.item);
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.isDark);
  }

  private hasRenderedBitmap(): boolean {
    return (this.item.sourceKind === 'external_url' && this.item.src.length > 0 && !this.loader.externalFailed) ||
      this.loader.pixelMap !== undefined;
  }

  private displayTitle(): string {
    return contextImageDisplayTitle(this.item);
  }

  @Builder
  private renderPlaceholder(): void {
    Column({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.picture'))
        .fontSize(this.compact ? 20 : 24)
        .fontColor([this.palette().textSecondary])
      Text(this.displayTitle())
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().textPrimary)
        .maxLines(this.compact ? 1 : 2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.Center)
        .width('100%')
      Text('点击预览 / 引用')
        .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
        .fontColor(this.palette().textTertiary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 10, right: 10, top: 8, bottom: this.onQuote !== undefined ? 28 : 8 })
  }

  @Builder
  private renderQuoteBadge(): void {
    Row({ space: 3 }) {
      SymbolGlyph($r('sys.symbol.quote'))
        .fontSize(10)
        .fontColor([this.hasRenderedBitmap() ? '#FFFFFF' : this.palette().accentBlue])
      Text('引用')
        .fontSize(scaleChromeFontSize(10, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.hasRenderedBitmap() ? '#FFFFFF' : this.palette().accentBlue)
    }
    .padding({ left: 7, right: 8, top: 3, bottom: 3 })
    .borderRadius(KimiRadiusScale.PILL)
    .backgroundColor(this.hasRenderedBitmap() ? '#B3141414' : this.palette().accentBlueSoft)
    .margin({ right: 6, bottom: 6 })
    .accessibilityText(`引用图片 ${this.displayTitle()}`)
    .onClick(() => {
      this.onQuote?.(this.item);
    })
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.item.sourceKind === 'external_url' && this.item.src.length > 0 && !this.loader.externalFailed) {
        Image(this.item.src)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .onError(() => {
            this.loader.externalFailed = true;
          })
      } else if (this.loader.pixelMap !== undefined) {
        Image(this.loader.pixelMap)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      } else if (this.loader.loading) {
        Column() {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(this.palette().textSecondary)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        this.renderPlaceholder()
      }

      if (this.onQuote !== undefined) {
        this.renderQuoteBadge()
      }
    }
    .width('100%')
    .height(this.tileHeight)
    .borderRadius(KimiRadiusScale.MEDIUM)
    .clip(true)
    .backgroundColor(this.palette().surfaceSubtle)
    .border({ width: 0.5, color: this.palette().borderHairline })
    .accessibilityText(`查看图片 ${this.displayTitle()}`)
    .onClick(() => {
      this.onPreview?.(this.item);
    })
  }
}

@ComponentV2
export struct ContextImageGrid {
  @Param images: ChatContextImageItem[] = [];
  @Param isDark: boolean = false;
  @Param onPreview?: (item: ChatContextImageItem, fallbackList?: ChatContextImageItem[]) => void = undefined;
  @Param onQuote?: (item: ChatContextImageItem) => void = undefined;

  private columnCount(): number {
    if (this.images.length <= 1) {
      return 1;
    }
    return (this.images.length === 2 || this.images.length === 4) ? 2 : 3;
  }

  private tileHeight(): number {
    const cols: number = this.columnCount();
    if (cols === 1) {
      return 160;
    }
    return cols === 2 ? 112 : 96;
  }

  private gridMaxWidth(): number {
    const cols: number = this.columnCount();
    if (cols === 1) {
      return 220;
    }
    return cols === 2 ? 260 : 324;
  }

  private rowSlices(): ContextImageRowSlice[] {
    const cols: number = this.columnCount();
    const rows: ContextImageRowSlice[] = [];
    for (let i = 0; i < this.images.length; i += cols) {
      const slice: ChatContextImageItem[] = this.images.slice(i, i + cols);
      const spacers: number[] = [];
      for (let s = slice.length; s < cols; s++) {
        spacers.push(s);
      }
      const keyParts: string[] = [];
      for (let k = 0; k < slice.length; k++) {
        keyParts.push(slice[k].id);
      }
      rows.push(new ContextImageRowSlice(`row-${i}-${keyParts.join('|')}`, slice, spacers));
    }
    return rows;
  }

  build() {
    Column() {
      if (this.images.length === 1) {
        Column() {
          ContextImageThumbnail({
            item: this.images[0],
            isDark: this.isDark,
            tileHeight: 160,
            compact: false,
            onPreview: (img: ChatContextImageItem) => {
              this.onPreview?.(img, this.images);
            },
            onQuote: this.onQuote
          })
        }
        .width('100%')
        .constraintSize({ maxWidth: 220 })
        .alignItems(HorizontalAlign.Start)
      } else if (this.images.length > 1) {
        Column({ space: 6 }) {
          ForEach(this.rowSlices(), (slice: ContextImageRowSlice) => {
            Row({ space: 6 }) {
              ForEach(slice.items, (img: ChatContextImageItem) => {
                Column() {
                  ContextImageThumbnail({
                    item: img,
                    isDark: this.isDark,
                    tileHeight: this.tileHeight(),
                    compact: true,
                    onPreview: (clicked: ChatContextImageItem) => {
                      this.onPreview?.(clicked, this.images);
                    },
                    onQuote: this.onQuote
                  })
                }
                .layoutWeight(1)
              }, (img: ChatContextImageItem) => img.id)

              ForEach(slice.spacers, (slot: number) => {
                Column()
                  .layoutWeight(1)
              }, (slot: number) => `${slice.key}-sp-${slot}`)
            }
            .width('100%')
          }, (slice: ContextImageRowSlice) => slice.key)
        }
        .width('100%')
        .constraintSize({ maxWidth: this.gridMaxWidth() })
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

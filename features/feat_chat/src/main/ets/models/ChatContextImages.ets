import { MessageAttachment, ToolCallMedia, composerAttachmentId } from '@kimi/core_network';
import { ChatTextSegment, splitChatText } from './ChatTextSegments';

export type ChatContextImageSourceKind = 'uploaded' | 'session_media' | 'workspace_file' | 'external_url';

export type ContextImageQuoteKind = 'mention_file' | 'quote_text';

const IMAGE_EXTENSIONS: string[] = ['.png', '.jpg', '.jpeg', '.webp', '.gif', '.bmp'];

const UUID_MEDIA_PATTERN: RegExp = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?:\.[a-z0-9]{1,6})?$/i;
const HEX_MEDIA_PATTERN: RegExp = /^[0-9a-f]{16,}(?:\.[a-z0-9]{1,6})?$/i;
const PREFIXED_MEDIA_PATTERN: RegExp = /^(?:media|session_media)[_-][a-z0-9._-]+$/i;

export class ChatContextImageItem {
  readonly id: string;
  readonly title: string;
  readonly sourceKind: ChatContextImageSourceKind;
  readonly src: string;
  readonly uploadId: string;
  readonly filePath: string;
  readonly mimeType: string;
  readonly sessionId: string;
  readonly hostId: string;

  constructor(
    id: string,
    title: string,
    sourceKind: ChatContextImageSourceKind,
    src: string,
    uploadId: string = '',
    filePath: string = '',
    mimeType: string = '',
    sessionId: string = '',
    hostId: string = ''
  ) {
    this.id = id;
    this.title = title;
    this.sourceKind = sourceKind;
    this.src = src;
    this.uploadId = uploadId;
    this.filePath = filePath;
    this.mimeType = mimeType;
    this.sessionId = sessionId;
    this.hostId = hostId;
  }
}

export class ContextImageQuoteTarget {
  readonly kind: ContextImageQuoteKind;
  readonly filePath: string;
  readonly quoteText: string;
  readonly quoteSource: string;

  constructor(kind: ContextImageQuoteKind, filePath: string, quoteText: string, quoteSource: string) {
    this.kind = kind;
    this.filePath = filePath;
    this.quoteText = quoteText;
    this.quoteSource = quoteSource;
  }
}

export class ContextImageGallerySelection {
  readonly images: ChatContextImageItem[];
  readonly initialIndex: number;

  constructor(images: ChatContextImageItem[], initialIndex: number) {
    this.images = images;
    this.initialIndex = initialIndex;
  }
}

export function isImageMimeType(mimeType: string): boolean {
  return mimeType.trim().toLowerCase().startsWith('image/');
}

function stripUrlQueryAndHash(raw: string): string {
  const trimmed: string = raw.trim();
  const queryIdx: number = trimmed.indexOf('?');
  const hashIdx: number = trimmed.indexOf('#');
  let end: number = trimmed.length;
  if (queryIdx >= 0 && queryIdx < end) {
    end = queryIdx;
  }
  if (hashIdx >= 0 && hashIdx < end) {
    end = hashIdx;
  }
  return trimmed.substring(0, end);
}

function decodeSegmentSafe(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_err) {
    return raw;
  }
}

export function isImageFileName(nameOrPath: string): boolean {
  const cleaned: string = stripUrlQueryAndHash(nameOrPath).toLowerCase();
  if (cleaned.length === 0) {
    return false;
  }
  for (let i = 0; i < IMAGE_EXTENSIONS.length; i++) {
    if (cleaned.endsWith(IMAGE_EXTENSIONS[i])) {
      return true;
    }
  }
  return false;
}

export function inferImageMimeType(nameOrPath: string): string {
  const cleaned: string = stripUrlQueryAndHash(nameOrPath).toLowerCase();
  if (cleaned.endsWith('.png')) {
    return 'image/png';
  }
  if (cleaned.endsWith('.jpg') || cleaned.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  if (cleaned.endsWith('.webp')) {
    return 'image/webp';
  }
  if (cleaned.endsWith('.gif')) {
    return 'image/gif';
  }
  if (cleaned.endsWith('.bmp')) {
    return 'image/bmp';
  }
  return '';
}

export function stripLeadingDotSlash(raw: string): string {
  let cleaned: string = raw.trim();
  while (cleaned.startsWith('./')) {
    cleaned = cleaned.substring(2);
  }
  return cleaned;
}

function imageBaseName(raw: string): string {
  const cleaned: string = stripUrlQueryAndHash(raw);
  if (cleaned.length === 0) {
    return '';
  }
  const slash: number = Math.max(cleaned.lastIndexOf('/'), cleaned.lastIndexOf('\\'));
  const name: string = slash >= 0 ? cleaned.substring(slash + 1) : cleaned;
  return decodeSegmentSafe(name).trim();
}

export function resolveSessionMediaFileId(raw: string): string {
  const cleaned: string = stripUrlQueryAndHash(raw);
  if (cleaned.length === 0) {
    return '';
  }
  const lower: string = cleaned.toLowerCase();
  if (lower.startsWith('session_media:')) {
    return cleaned.substring('session_media:'.length).trim();
  }
  if (lower.startsWith('media:')) {
    return cleaned.substring('media:'.length).trim();
  }
  const mediaMarker: string = '/media/';
  const markerIndex: number = lower.lastIndexOf(mediaMarker);
  if (markerIndex >= 0) {
    const after: string = cleaned.substring(markerIndex + mediaMarker.length);
    if (after.length > 0) {
      return decodeSegmentSafe(after);
    }
  }
  if (lower.startsWith('/api/')) {
    const slash: number = cleaned.lastIndexOf('/');
    if (slash >= 0 && slash + 1 < cleaned.length) {
      return decodeSegmentSafe(cleaned.substring(slash + 1));
    }
  }
  return decodeSegmentSafe(cleaned);
}

function isHttpUrl(raw: string): boolean {
  const lower: string = raw.trim().toLowerCase();
  return lower.startsWith('http://') || lower.startsWith('https://');
}

function looksLikeSessionMediaName(raw: string): boolean {
  const cleaned: string = stripUrlQueryAndHash(raw);
  if (cleaned.length === 0) {
    return false;
  }
  const lower: string = cleaned.toLowerCase();
  if (lower.startsWith('/api/') || lower.indexOf('/media/') >= 0 ||
    lower.startsWith('session_media:') || lower.startsWith('media:')) {
    return true;
  }
  if (cleaned.indexOf('/') >= 0 || cleaned.indexOf('\\') >= 0) {
    return false;
  }
  return UUID_MEDIA_PATTERN.test(cleaned) || HEX_MEDIA_PATTERN.test(cleaned) || PREFIXED_MEDIA_PATTERN.test(cleaned);
}

function extractWorkspacePathCandidate(raw: string): string {
  const cleaned: string = stripUrlQueryAndHash(raw);
  if (cleaned.length === 0) {
    return '';
  }
  const lower: string = cleaned.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://') ||
    lower.startsWith('data:') || lower.startsWith('blob:') ||
    lower.startsWith('file://') || lower.startsWith('/api/') || composerAttachmentId(cleaned).length > 0 ||
    lower.indexOf('/media/') >= 0) {
    return '';
  }
  if (cleaned.indexOf('/') >= 0) {
    return stripLeadingDotSlash(cleaned);
  }
  return '';
}

function resolveImageTitle(preferred: string, pathOrSrc: string, fallback: string): string {
  const p: string = preferred.trim();
  if (p.length > 0) {
    return p;
  }
  const base: string = imageBaseName(pathOrSrc);
  if (base.length > 0) {
    return base;
  }
  const f: string = fallback.trim();
  return f.length > 0 ? f : '图片';
}

export function classifyMarkdownImageSource(rawSrc: string): ChatContextImageSourceKind {
  const trimmed: string = rawSrc.trim();
  if (composerAttachmentId(trimmed).length > 0) {
    return 'uploaded';
  }
  if (isHttpUrl(trimmed)) {
    return 'external_url';
  }
  if (looksLikeSessionMediaName(trimmed)) {
    return 'session_media';
  }
  return 'workspace_file';
}

export function buildMarkdownContextImage(
  alt: string,
  rawSrc: string,
  sessionId: string = '',
  hostId: string = '',
  idPrefix: string = 'md'
): ChatContextImageItem | undefined {
  const trimmed: string = rawSrc.trim();
  if (trimmed.length === 0) {
    return undefined;
  }
  const sourceKind: ChatContextImageSourceKind = classifyMarkdownImageSource(trimmed);
  let src: string = trimmed;
  let filePath: string = '';
  const uploadId: string = composerAttachmentId(trimmed);
  if (sourceKind === 'session_media') {
    src = resolveSessionMediaFileId(trimmed);
  } else if (sourceKind === 'workspace_file') {
    filePath = stripLeadingDotSlash(stripUrlQueryAndHash(trimmed));
    src = filePath;
  }
  const mimeType: string = inferImageMimeType(trimmed);
  const title: string = resolveImageTitle(alt, filePath.length > 0 ? filePath : trimmed, src);
  const id: string = `${idPrefix}::${sourceKind}::${filePath.length > 0 ? filePath : src}`;
  return new ChatContextImageItem(id, title, sourceKind, src, uploadId, filePath, mimeType, sessionId, hostId);
}

export function extractAttachmentImages(
  attachments: MessageAttachment[],
  sessionId: string = '',
  hostId: string = '',
  idPrefix: string = 'att'
): ChatContextImageItem[] {
  const images: ChatContextImageItem[] = [];
  for (let i = 0; i < attachments.length; i++) {
    const att: MessageAttachment = attachments[i];
    const rawMime: string = (att.mediaType ?? '').trim();
    const rawName: string = (att.name ?? '').trim();
    const rawUrl: string = (att.url ?? '').trim();
    const isMediaOther: boolean = att.kind === 'video' || att.kind === 'audio';
    const isImage: boolean = att.kind === 'image' ||
      isImageMimeType(rawMime) ||
      (!isMediaOther && (isImageFileName(rawName) || isImageFileName(rawUrl)));
    if (!isImage) {
      continue;
    }
    const fileId: string = (att.fileId ?? '').trim();
    const uploadId: string = fileId || composerAttachmentId(rawUrl);
    const mimeType: string = rawMime.length > 0
      ? rawMime
      : (inferImageMimeType(rawName.length > 0 ? rawName : rawUrl) || 'image/*');
    const wsFromUrl: string = extractWorkspacePathCandidate(rawUrl);
    const wsFromName: string = extractWorkspacePathCandidate(rawName);
    const wsPath: string = wsFromUrl.length > 0 ? wsFromUrl : wsFromName;

    let sourceKind: ChatContextImageSourceKind = 'uploaded';
    let src: string = '';
    let filePath: string = wsPath;

    if (uploadId.length > 0) {
      sourceKind = 'uploaded';
      src = rawUrl.length > 0 ? rawUrl : uploadId;
    } else if (isHttpUrl(rawUrl)) {
      sourceKind = 'external_url';
      src = rawUrl;
    } else if (looksLikeSessionMediaName(rawUrl)) {
      sourceKind = 'session_media';
      src = resolveSessionMediaFileId(rawUrl);
      filePath = '';
    } else if (wsPath.length > 0) {
      sourceKind = 'workspace_file';
      src = wsPath;
    } else if (rawName.length > 0 && isImageFileName(rawName)) {
      sourceKind = 'workspace_file';
      filePath = stripLeadingDotSlash(rawName);
      src = filePath;
    } else if (rawUrl.length > 0) {
      sourceKind = 'session_media';
      src = resolveSessionMediaFileId(rawUrl);
    } else {
      sourceKind = 'uploaded';
      src = rawName;
    }

    const title: string = resolveImageTitle(
      rawName.length > 0 ? imageBaseName(rawName) : '',
      filePath.length > 0 ? filePath : rawUrl,
      uploadId.length > 0 ? uploadId : '图片附件'
    );
    const idSeed: string = uploadId.length > 0 ? uploadId : (filePath.length > 0 ? filePath : (src.length > 0 ? src : title));
    const id: string = `${idPrefix}::${att.ordinal}-${i}::${idSeed}`;
    images.push(new ChatContextImageItem(
      id, title, sourceKind, src, uploadId, filePath, mimeType, sessionId, hostId
    ));
  }
  return images;
}

export function extractToolMediaImages(
  media: ToolCallMedia[],
  sessionId: string = '',
  hostId: string = '',
  idPrefix: string = 'tool-media'
): ChatContextImageItem[] {
  const images: ChatContextImageItem[] = [];
  for (let i = 0; i < media.length; i++) {
    const item: ToolCallMedia = media[i];
    const rawMime: string = (item.mediaType ?? '').trim();
    if (item.kind !== 'image' && !isImageMimeType(rawMime)) {
      continue;
    }
    const rawFileId: string = (item.fileId ?? '').trim();
    const rawUrl: string = (item.url ?? '').trim();
    const mimeType: string = rawMime.length > 0
      ? rawMime
      : (inferImageMimeType(rawFileId.length > 0 ? rawFileId : rawUrl) || 'image/*');
    let sourceKind: ChatContextImageSourceKind = 'session_media';
    let src: string = '';
    if (rawFileId.length === 0 && isHttpUrl(rawUrl)) {
      sourceKind = 'external_url';
      src = rawUrl;
    } else {
      sourceKind = 'session_media';
      src = rawFileId.length > 0 ? rawFileId : resolveSessionMediaFileId(rawUrl);
    }
    const title: string = resolveImageTitle('', rawUrl.length > 0 ? rawUrl : rawFileId, `工具图片 ${i + 1}`);
    const id: string = `${idPrefix}::${i}::${src.length > 0 ? src : title}`;
    images.push(new ChatContextImageItem(
      id, title, sourceKind, src, '', '', mimeType, sessionId, hostId
    ));
  }
  return images;
}

export function extractMarkdownImages(
  text: string,
  sessionId: string = '',
  hostId: string = '',
  idPrefix: string = 'md',
  attachmentImages: ChatContextImageItem[] = []
): ChatContextImageItem[] {
  const images: ChatContextImageItem[] = [];
  if (text.indexOf('![') < 0) {
    return images;
  }
  const segments: ChatTextSegment[] = splitChatText(text);
  for (let i = 0; i < segments.length; i++) {
    const seg: ChatTextSegment = segments[i];
    if (seg.kind !== 'image') {
      continue;
    }
    const uploadId: string = composerAttachmentId(seg.imageSrc);
    const matched: ChatContextImageItem | undefined = uploadId.length === 0 ? undefined : attachmentImages.find(
      (image: ChatContextImageItem): boolean => image.uploadId === uploadId || imageBaseName(image.src) === uploadId
    );
    const built: ChatContextImageItem | undefined = matched ?? buildMarkdownContextImage(
      seg.imageAlt, seg.imageSrc, sessionId, hostId, `${idPrefix}-${i}`
    );
    if (built !== undefined) {
      images.push(built);
    }
  }
  return images;
}

export function contextImageCanonicalKey(item: ChatContextImageItem): string {
  switch (item.sourceKind) {
    case 'uploaded':
      return `uploaded::${item.hostId}::${item.uploadId.length > 0 ? item.uploadId : item.src}`;
    case 'session_media':
      return `session_media::${item.hostId}::${item.sessionId}::${resolveSessionMediaFileId(item.src)}`;
    case 'workspace_file':
      return `workspace_file::${item.hostId}::${item.sessionId}::${item.filePath.length > 0 ? item.filePath : item.src}`;
    default:
      return `external_url::${item.src}`;
  }
}

export function dedupeContextImages(items: ChatContextImageItem[]): ChatContextImageItem[] {
  const seen: Set<string> = new Set<string>();
  const result: ChatContextImageItem[] = [];
  for (let i = 0; i < items.length; i++) {
    const item: ChatContextImageItem = items[i];
    const key: string = contextImageCanonicalKey(item);
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    result.push(item);
  }
  return result;
}

export function contextImageSourceLabel(kind: ChatContextImageSourceKind): string {
  switch (kind) {
    case 'uploaded':
      return '上传附件';
    case 'session_media':
      return '会话媒体';
    case 'workspace_file':
      return '工作区图片';
    default:
      return '外部图片';
  }
}

export function resolveContextImageQuoteTarget(item: ChatContextImageItem): ContextImageQuoteTarget {
  if (item.filePath.length > 0) {
    return new ContextImageQuoteTarget('mention_file', item.filePath, '', '');
  }
  const label: string = item.title.length > 0 ? item.title : (item.src.length > 0 ? item.src : '图片');
  return new ContextImageQuoteTarget('quote_text', '', `[图片: ${label}]`, '上下文图片');
}

export function collectGalleryImages(groups: ChatContextImageItem[][]): ChatContextImageItem[] {
  const flat: ChatContextImageItem[] = [];
  for (let g = 0; g < groups.length; g++) {
    const list: ChatContextImageItem[] = groups[g];
    for (let i = 0; i < list.length; i++) {
      flat.push(list[i]);
    }
  }
  return dedupeContextImages(flat);
}

export function resolveGallerySelection(
  groups: ChatContextImageItem[][],
  clicked: ChatContextImageItem,
  fallbackList?: ChatContextImageItem[]
): ContextImageGallerySelection {
  const sessionImages: ChatContextImageItem[] = collectGalleryImages(groups);
  const clickedKey: string = contextImageCanonicalKey(clicked);
  for (let i = 0; i < sessionImages.length; i++) {
    if (sessionImages[i].id === clicked.id || contextImageCanonicalKey(sessionImages[i]) === clickedKey) {
      return new ContextImageGallerySelection(sessionImages, i);
    }
  }
  const source: ChatContextImageItem[] = fallbackList !== undefined && fallbackList.length > 0
    ? fallbackList.slice()
    : [clicked];
  source.push(clicked);
  const deduped: ChatContextImageItem[] = dedupeContextImages(source);
  let initialIndex: number = 0;
  for (let i = 0; i < deduped.length; i++) {
    if (deduped[i].id === clicked.id || contextImageCanonicalKey(deduped[i]) === clickedKey) {
      initialIndex = i;
      break;
    }
  }
  return new ContextImageGallerySelection(deduped, initialIndex);
}

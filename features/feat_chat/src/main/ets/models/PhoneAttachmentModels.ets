import { PromptContentPart, PromptFilePart, PromptImagePart, PromptMediaFileSource, PromptVideoPart } from '@kimi/core_network';
import { ComposerChip } from './ChatComposerModels';

const MIME_BY_EXTENSION: Map<string, string> = new Map<string, string>([
  ['jpg', 'image/jpeg'], ['jpeg', 'image/jpeg'], ['png', 'image/png'], ['gif', 'image/gif'],
  ['webp', 'image/webp'], ['heic', 'image/heic'], ['heif', 'image/heif'], ['avif', 'image/avif'],
  ['bmp', 'image/bmp'], ['tif', 'image/tiff'], ['tiff', 'image/tiff'], ['svg', 'image/svg+xml'],
  ['mp4', 'video/mp4'], ['m4v', 'video/x-m4v'], ['mov', 'video/quicktime'], ['webm', 'video/webm'],
  ['mkv', 'video/x-matroska'], ['avi', 'video/x-msvideo'], ['3gp', 'video/3gpp'],
  ['3g2', 'video/3gpp2'], ['mpeg', 'video/mpeg'], ['mpg', 'video/mpeg'], ['wmv', 'video/x-ms-wmv'],
  ['mp3', 'audio/mpeg'], ['m4a', 'audio/mp4'], ['wav', 'audio/wav'], ['aac', 'audio/aac'],
  ['pdf', 'application/pdf'], ['zip', 'application/zip'], ['gz', 'application/gzip'],
  ['json', 'application/json'], ['xml', 'application/xml'], ['csv', 'text/csv'],
  ['html', 'text/html'], ['md', 'text/markdown'], ['txt', 'text/plain'], ['log', 'text/plain'],
  ['doc', 'application/msword'], ['xls', 'application/vnd.ms-excel'],
  ['ppt', 'application/vnd.ms-powerpoint'],
  ['docx', 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'],
  ['xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'],
  ['pptx', 'application/vnd.openxmlformats-officedocument.presentationml.presentation']
]);

const BINARY_MIME: string = 'application/octet-stream';

export function phoneAttachmentName(uri: string): string {
  const path: string = uri.split(/[?#]/, 1)[0];
  const name: string = path.substring(path.lastIndexOf('/') + 1) || '手机附件';
  try {
    return decodeURIComponent(name);
  } catch (_err) {
    return name;
  }
}

export function phoneAttachmentMimeType(name: string): string {
  const dot: number = name.lastIndexOf('.');
  return dot < 0 ? BINARY_MIME : (MIME_BY_EXTENSION.get(name.substring(dot + 1).toLowerCase()) ?? BINARY_MIME);
}

export function uploadedAttachmentPart(chip: ComposerChip): PromptContentPart {
  const source: PromptMediaFileSource = { kind: 'file', fileId: chip.value };
  if (chip.badge.startsWith('image/')) {
    const image: PromptImagePart = { type: 'image', source: source, name: chip.label };
    return image;
  }
  if (chip.badge.startsWith('video/')) {
    const video: PromptVideoPart = { type: 'video', source: source, name: chip.label };
    return video;
  }
  const file: PromptFilePart = {
    type: 'file', fileId: chip.value, name: chip.label,
    mediaType: chip.badge || BINARY_MIME, size: chip.size
  };
  return file;
}

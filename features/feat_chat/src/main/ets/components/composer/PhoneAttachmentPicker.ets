import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { UploadFilePayload } from '@kimi/core_network';
import { phoneAttachmentMimeType, phoneAttachmentName } from '../../models/PhoneAttachmentModels';

export type PhoneAttachmentSource = 'album' | 'document';

const MAX_FILES: number = 5;
const MAX_FILE_BYTES: number = 50 * 1024 * 1024;
const READ_CHUNK_BYTES: number = 512 * 1024;

export async function pickPhoneAttachments(source: PhoneAttachmentSource,
  context: common.Context | undefined): Promise<string[]> {
  if (source === 'album') {
    const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
    options.maxSelectNumber = MAX_FILES;
    options.isOriginalSupported = true;
    const result: photoAccessHelper.PhotoSelectResult = await new photoAccessHelper.PhotoViewPicker().select(options);
    return result.photoUris;
  }
  if (context === undefined) {
    throw new Error('无法打开系统文件选择器');
  }
  const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
  options.maxSelectNumber = MAX_FILES;
  return await new picker.DocumentViewPicker(context).select(options);
}

export async function readPhoneAttachment(uri: string): Promise<UploadFilePayload> {
  const fileName: string = phoneAttachmentName(uri);
  const file: fileIo.File = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
  try {
    const size: number = (await fileIo.stat(file.fd)).size;
    if (size <= 0) {
      throw new Error(`${fileName} 是空文件，无法上传`);
    }
    if (size > MAX_FILE_BYTES) {
      throw new Error(`${fileName} 超过 50 MB，无法上传`);
    }
    const content: ArrayBuffer = new ArrayBuffer(size);
    const bytes: Uint8Array = new Uint8Array(content);
    const chunk: ArrayBuffer = new ArrayBuffer(Math.min(size, READ_CHUNK_BYTES));
    let offset: number = 0;
    while (offset < size) {
      const count: number = await fileIo.read(file.fd, chunk, { length: Math.min(chunk.byteLength, size - offset) });
      if (count <= 0) {
        throw new Error(`${fileName} 读取不完整，请重新选择`);
      }
      bytes.set(new Uint8Array(chunk, 0, count), offset);
      offset += count;
    }
    return { fileName: fileName, mimeType: phoneAttachmentMimeType(fileName), content: content };
  } finally {
    await fileIo.close(file);
  }
}

import { common } from '@kit.AbilityKit';
import { fileIo, picker } from '@kit.CoreFileKit';

const SAVE_CHUNK_BYTES: number = 64 * 1024;

type DocumentSaveFailure = 'picker' | 'write';

export interface DocumentSaveResult {
  status: 'saved' | 'cancelled' | 'failed';
  uri?: string;
  bytesWritten?: number;
  failure?: DocumentSaveFailure;
}

function safeFileName(suggestedName: string): string {
  const name: string = suggestedName.replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, '_').trim()
    .replace(/^\.+|[. ]+$/g, '');
  return name.length > 0 ? name : 'download';
}

export async function saveBytesWithSystemPicker(context: common.Context, suggestedFileName: string,
  bytes: ArrayBuffer): Promise<DocumentSaveResult> {
  const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
  options.newFileNames = [safeFileName(suggestedFileName)];
  let paths: string[];
  try {
    paths = await new picker.DocumentViewPicker(context).save(options);
  } catch (_err) {
    return { status: 'failed', failure: 'picker' };
  }
  if (paths.length === 0) {
    return { status: 'cancelled' };
  }

  const uri: string = paths[0];
  let written: number = 0;
  try {
    const file: fileIo.File = await fileIo.open(uri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      while (written < bytes.byteLength) {
        const end: number = Math.min(written + SAVE_CHUNK_BYTES, bytes.byteLength);
        const remaining: ArrayBuffer = written === 0 && end === bytes.byteLength ? bytes : bytes.slice(written, end);
        const count: number = await fileIo.write(file.fd, remaining, { offset: written });
        if (!Number.isInteger(count) || count <= 0 || count > remaining.byteLength) {
          return { status: 'failed', uri: uri, bytesWritten: written, failure: 'write' };
        }
        written += count;
      }
    } finally {
      await fileIo.close(file);
    }
  } catch (_err) {
    return { status: 'failed', uri: uri, bytesWritten: written, failure: 'write' };
  }
  return { status: 'saved', uri: uri, bytesWritten: written };
}

import { common } from '@kit.AbilityKit';
import { DataSourceProvider, FsReadResponse, RemoteApiError, RemoteErrorCode, RemoteSourceSnapshot } from '@kimi/core_network';
import { DocumentSaveResult, saveBytesWithSystemPicker } from '@kimi/core_storage';
import { buildPreviewDocument, nameOfPath, PreviewDocument } from './WorkspaceModels';

export async function readWorkspacePreview(snapshot: RemoteSourceSnapshot, path: string): Promise<PreviewDocument> {
  try {
    const response: FsReadResponse = await snapshot.source.readSessionFile(snapshot.sessionId, { path: path },
      snapshot.hostId);
    return buildPreviewDocument(response.path || path, response.content, response.mime, response.languageId ?? '',
      response.size, response.truncated, response.isBinary, response.etag);
  } catch (err) {
    if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.BINARY_FILE_UTF8_REJECTED) {
      return buildPreviewDocument(path, '', '', '', 0, false, true, '');
    }
    throw err as Error;
  }
}

@ObservedV2
export class WorkspaceDownload {
  @Trace busy: boolean = false;
  @Trace message: string = '';
  @Trace tone: 'neutral' | 'success' | 'error' = 'neutral';

  private revision: number = 0;
  private timer: number = -1;
  private retryBytes?: ArrayBuffer;
  private retrySource?: RemoteSourceSnapshot;
  private retryPath: string = '';

  reset(): void {
    this.revision += 1;
    this.busy = false;
    this.message = '';
    this.resetRetry();
    this.clearTimer();
  }

  async save(context: common.Context | undefined, snapshot: RemoteSourceSnapshot, path: string,
    isCurrentFile: () => boolean): Promise<void> {
    if (this.busy || path.length === 0 || snapshot.sessionId.length === 0 ||
      !isCurrentFile() || !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
      return;
    }
    this.clearTimer();
    if (context === undefined) {
      this.show('保存失败，请重试', 'error');
      return;
    }
    const revision: number = ++this.revision;
    const fileName: string = nameOfPath(path).replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, '_').trim()
      .replace(/^\.+|[. ]+$/g, '') || 'download';
    let bytes: ArrayBuffer | undefined = this.retrySource !== undefined && this.retryPath === path &&
      DataSourceProvider.isRemoteSourceCurrent(this.retrySource) ? this.retryBytes : undefined;
    this.resetRetry();
    this.busy = true;
    this.tone = 'neutral';
    try {
      if (bytes === undefined) {
        this.message = '正在获取文件…';
        bytes = await snapshot.source.downloadSessionFileBytes(snapshot.sessionId, path, snapshot.hostId);
        if (!this.isCurrent(revision, snapshot, isCurrentFile)) {
          return;
        }
      }
      this.message = '正在保存文件…';
      const result: DocumentSaveResult = await saveBytesWithSystemPicker(context, fileName, bytes);
      if (!this.isCurrent(revision, snapshot, isCurrentFile)) {
        return;
      }
      if (result.status === 'saved') {
        this.show(`已保存到「${fileName}」`, 'success');
      } else if (result.status === 'cancelled') {
        this.show('已取消保存', 'neutral');
      } else {
        this.retryBytes = bytes;
        this.retrySource = snapshot;
        this.retryPath = path;
        this.show('保存失败，请重试', 'error');
      }
    } catch (err) {
      if (this.isCurrent(revision, snapshot, isCurrentFile)) {
        let message: string = '下载失败，请检查电脑连接后重试';
        if (err instanceof RemoteApiError) {
          if (err.bizCode === RemoteErrorCode.ORIGINAL_FILE_UNAVAILABLE) {
            message = '公网连接无法获取原始文件，请在电脑上保存';
          } else if (err.bizCode === RemoteErrorCode.FILE_TOO_LARGE) {
            message = '文件超过远端读取上限，请在电脑上保存';
          } else if (err.bizCode === RemoteErrorCode.INVALID_RESPONSE) {
            message = '远端返回的文件数据不完整，请重试';
          }
        }
        this.show(message, 'error');
      }
    } finally {
      if (revision === this.revision) {
        this.busy = false;
        if (!isCurrentFile() || !DataSourceProvider.isRemoteSourceCurrent(snapshot)) {
          this.message = '';
        }
      }
    }
  }

  private isCurrent(revision: number, snapshot: RemoteSourceSnapshot, isCurrentFile: () => boolean): boolean {
    return revision === this.revision && isCurrentFile() && DataSourceProvider.isRemoteSourceCurrent(snapshot);
  }

  private resetRetry(): void {
    this.retryBytes = undefined;
    this.retrySource = undefined;
    this.retryPath = '';
  }

  private clearTimer(): void {
    if (this.timer >= 0) {
      clearTimeout(this.timer);
      this.timer = -1;
    }
  }

  private show(message: string, tone: 'neutral' | 'success' | 'error'): void {
    this.message = message;
    this.tone = tone;
    this.timer = setTimeout(() => {
      this.message = '';
      this.timer = -1;
    }, 3200);
  }
}

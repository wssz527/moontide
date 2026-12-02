import { injectedTaskTitle } from '@kimi/core_network';

export * from '@kimi/core_network';

export function chatNotificationTitle(type: string, title: string = ''): string {
  if (type === 'task.completed' || type === 'task.failed' || type === 'task.lost') {
    return title || injectedTaskTitle(type);
  }
  if (title.length > 0 && title !== injectedTaskTitle('task.completed')) {
    return title;
  }
  return type === 'progress.update' ? '进度更新' : '通知';
}

import { WsTaskOutputFrame } from '../models/WsProtocolFrames';

export const TASK_OUTPUT_TAIL_BYTES: number = 32 * 1024;

function utf8Width(point: number): number {
  if (point <= 0x7F) {
    return 1;
  }
  if (point <= 0x7FF) {
    return 2;
  }
  return point <= 0xFFFF ? 3 : 4;
}

export function utf8ByteLength(text: string): number {
  let bytes: number = 0;
  for (let i: number = 0; i < text.length;) {
    const point: number = text.codePointAt(i) ?? 0;
    bytes += utf8Width(point);
    i += point > 0xFFFF ? 2 : 1;
  }
  return bytes;
}

export function retainTaskOutputTail(text: string): string {
  let bytes: number = 0;
  let start: number = text.length;
  while (start > 0) {
    let index: number = start - 1;
    const unit: number = text.charCodeAt(index);
    if (unit >= 0xDC00 && unit <= 0xDFFF && index > 0) {
      const previous: number = text.charCodeAt(index - 1);
      if (previous >= 0xD800 && previous <= 0xDBFF) {
        index -= 1;
      }
    }
    bytes += utf8Width(text.codePointAt(index) ?? 0);
    if (bytes > TASK_OUTPUT_TAIL_BYTES) {
      break;
    }
    start = index;
  }
  return text.substring(start);
}

export function trimTaskOutput(frame: WsTaskOutputFrame, cursor: number): WsTaskOutputFrame | undefined {
  let offset: number = frame.offset;
  let index: number = 0;
  while (offset < cursor && index < frame.text.length) {
    const point: number = frame.text.codePointAt(index) ?? 0;
    offset += utf8Width(point);
    index += point > 0xFFFF ? 2 : 1;
  }
  if (index === frame.text.length) {
    return undefined;
  }
  if (index === 0) {
    return frame;
  }
  return {
    type: 'task.output',
    sessionId: frame.sessionId,
    agentId: frame.agentId,
    taskId: frame.taskId,
    offset: offset,
    text: frame.text.substring(index)
  };
}

import { JSON as ArkJson } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { isEndpointEnabled } from '@kimi/core_storage';

export const FEEDBACK_CATEGORIES: string[] = ['界面与排版', '连接与会话', '折叠屏适配', '功能建议', '其他'];
export const FEEDBACK_MAX_CHARS: number = 800;
export const FEEDBACK_APP_NAME: string = '月引';

export const DIAGNOSTIC_INCLUDED_ITEMS: string[] = [
  '应用版本号与构建号',
  '系统 API 版本与屏幕形态',
  '当前连接模式、连接状态与协议基线',
  '界面主题与字号偏好',
  '脱敏后的错误状态摘要'
];

export const DIAGNOSTIC_EXCLUDED_ITEMS: string[] = [
  '对话正文与提示词内容',
  '代码片段、文件内容与远端文件路径',
  '账号信息、登录 Cookie 与任何认证凭证'
];

export interface DiagnosticSummaryInput {
  versionName: string;
  versionCode: number;
  sdkApiVersion: number;
  formFactorLabel: string;
  breakpointLabel: string;
  modeLabel: string;
  serverVersion: string;
  connectionHealth: string;
  colorModeLabel: string;
  fontScaleLabel: string;
  errorSummary?: string;
}

export interface FeedbackSubmitPayload {
  appName: string;
  versionName: string;
  versionCode: number;
  category: string;
  description: string;
  diagnostics?: string;
  createdAt: string;
}

export interface FeedbackSubmitResult {
  ok: boolean;
  ticketId?: string;
  message?: string;
}

interface RawFeedbackSubmitResponse {
  ok?: boolean;
  ticketId?: string;
  message?: string;
}

export function buildDiagnosticLines(input: DiagnosticSummaryInput): string[] {
  const lines: string[] = [
    `应用版本：${input.versionName} (${input.versionCode})`,
    `系统环境：HarmonyOS API ${input.sdkApiVersion}`,
    `屏幕形态：${input.formFactorLabel} · ${input.breakpointLabel}`,
    `连接模式：${input.modeLabel} · Desktop ${input.serverVersion}`,
    `连接状态：${input.connectionHealth}`,
    `界面偏好：${input.colorModeLabel} · 字号 ${input.fontScaleLabel}`
  ];
  const errSummary: string = (input.errorSummary ?? '').trim();
  if (errSummary.length > 0) {
    lines.push(`错误摘要：${errSummary}`);
  }
  return lines;
}

export function buildSanitizedDiagnosticSummary(input: DiagnosticSummaryInput): string {
  const lines: string[] = [
    '月引脱敏诊断报告（不含对话正文、代码内容、远端文件路径、登录 Cookie 或任何认证凭证）'
  ];
  const detailLines: string[] = buildDiagnosticLines(input);
  for (let i: number = 0; i < detailLines.length; i++) {
    lines.push(detailLines[i]);
  }
  return lines.join('\n');
}

export function buildFeedbackReportText(
  category: string,
  description: string,
  includeDiagnostics: boolean,
  input: DiagnosticSummaryInput
): string {
  const trimmed: string = description.trim();
  const lines: string[] = [
    '【月引问题反馈与诊断报告】',
    `应用：${FEEDBACK_APP_NAME} ${input.versionName} (${input.versionCode})`,
    `问题分类：${category}`,
    '现象描述或建议：',
    trimmed.length > 0 ? trimmed : '（未填写详细描述）'
  ];
  if (includeDiagnostics) {
    lines.push('');
    lines.push('--- 脱敏诊断信息（不含对话正文、代码内容、远端文件路径与任何凭证）---');
    const detailLines: string[] = buildDiagnosticLines(input);
    for (let i: number = 0; i < detailLines.length; i++) {
      lines.push(detailLines[i]);
    }
  }
  return lines.join('\n');
}

export function buildFeedbackSubmitPayload(
  category: string,
  description: string,
  includeDiagnostics: boolean,
  input: DiagnosticSummaryInput,
  createdAt: string = new Date().toISOString()
): FeedbackSubmitPayload {
  const payload: FeedbackSubmitPayload = {
    appName: FEEDBACK_APP_NAME,
    versionName: input.versionName,
    versionCode: input.versionCode,
    category: category,
    description: description.trim(),
    createdAt: createdAt
  };
  if (includeDiagnostics) {
    payload.diagnostics = buildSanitizedDiagnosticSummary(input);
  }
  return payload;
}

export async function submitFeedbackToEndpoint(
  endpointUrl: string,
  payload: FeedbackSubmitPayload
): Promise<FeedbackSubmitResult> {
  if (!isEndpointEnabled(endpointUrl)) {
    return { ok: false, message: '在线反馈通道开通中，请导出诊断报告。' };
  }
  const client: http.HttpRequest = http.createHttp();
  try {
    const response: http.HttpResponse = await client.request(endpointUrl, {
      method: http.RequestMethod.POST,
      header: { 'Content-Type': 'application/json' },
      extraData: JSON.stringify(payload),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 8000,
      readTimeout: 10000,
      usingCache: false
    });
    if (response.responseCode !== http.ResponseCode.OK) {
      return { ok: false, message: '提交反馈失败，请稍后重试或导出诊断报告。' };
    }
    if (typeof response.result === 'string' && response.result.trim().length > 0) {
      try {
        const parsed = ArkJson.parse(response.result) as RawFeedbackSubmitResponse;
        if (parsed.ok === true) {
          return {
            ok: true,
            ticketId: typeof parsed.ticketId === 'string' ? parsed.ticketId.trim() : undefined
          };
        }
        return {
          ok: false,
          message: typeof parsed.message === 'string' && parsed.message.trim().length > 0
            ? parsed.message.trim()
            : '服务端未能确认本次反馈提交。'
        };
      } catch (_err) {
      }
    }
    return { ok: true };
  } catch (_err) {
    return { ok: false, message: '网络异常，无法提交反馈，请导出诊断报告。' };
  } finally {
    client.destroy();
  }
}

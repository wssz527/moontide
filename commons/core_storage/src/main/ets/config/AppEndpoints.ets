import { url as arkUrl } from '@kit.ArkTS';

export const SITE_ORIGIN: string = '';
export const PRIVACY_POLICY_URL: string = '';
export const USER_AGREEMENT_URL: string = '';
export const FEEDBACK_API_URL: string = '';
export const UPDATE_MANIFEST_URL: string = '';

function normalizeEndpoint(value: string): string {
  const trimmed: string = value.trim();
  if (!/^https:\/\/[^/\\?#\s]/i.test(trimmed) || /[\s\u0000-\u001f\u007f\\]/.test(trimmed)) {
    return '';
  }
  try {
    const parsed: arkUrl.URL = arkUrl.URL.parseURL(trimmed);
    if (parsed.protocol === 'https:' && parsed.hostname.length > 0 &&
      parsed.username.length === 0 && parsed.password.length === 0) {
      return parsed.href;
    }
  } catch (_err) {
  }
  return '';
}

export function isEndpointEnabled(url: string): boolean {
  return normalizeEndpoint(url).length > 0;
}

export function isSiteOriginEnabled(): boolean {
  return isEndpointEnabled(SITE_ORIGIN);
}

export function isPrivacyPolicyUrlEnabled(): boolean {
  return isEndpointEnabled(PRIVACY_POLICY_URL);
}

export function isUserAgreementUrlEnabled(): boolean {
  return isEndpointEnabled(USER_AGREEMENT_URL);
}

export function isFeedbackApiEnabled(): boolean {
  return isEndpointEnabled(FEEDBACK_API_URL);
}

export function isUpdateManifestUrlEnabled(): boolean {
  return isEndpointEnabled(UPDATE_MANIFEST_URL);
}

export function resolveEffectiveUpdateManifestUrl(customUrl: string = ''): string {
  const configuredUrl: string = normalizeEndpoint(UPDATE_MANIFEST_URL);
  if (configuredUrl.length === 0) {
    return '';
  }
  const customEndpoint: string = normalizeEndpoint(customUrl);
  return customEndpoint.length > 0 ? customEndpoint : configuredUrl;
}

import { bundleManager } from '@kit.AbilityKit';
import { JSON as ArkJson, url } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';

export interface InstalledAppVersion {
  versionName: string;
  versionCode: number;
  localInstall: boolean;
  iconResource?: Resource;
}

export interface AppUpdateManifest {
  versionCode: number;
  versionName: string;
  releaseNotes?: string;
  downloadUrl?: string;
}

export function readInstalledAppVersion(): InstalledAppVersion {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
    const distribution: string = info.appInfo.appDistributionType;
    return {
      versionName: info.versionName,
      versionCode: info.versionCode,
      localInstall: info.appInfo.debug || info.appInfo.appProvisionType === 'debug' || distribution === 'none' ||
        info.appInfo.installSource === 'shell',
      iconResource: info.appInfo.iconResource
    };
  } catch (_err) {
    return { versionName: '1.0.0', versionCode: 1000000, localInstall: false };
  }
}

export function normalizedUpdateUrl(value: string): string {
  const trimmed: string = value.trim();
  if (!/^https?:\/\/[^/\\?#\s]/i.test(trimmed) || /[\s\u0000-\u001f\u007f\\]/.test(trimmed)) {
    return '';
  }
  try {
    const parsed: url.URL = url.URL.parseURL(trimmed);
    if ((parsed.protocol === 'https:' || parsed.protocol === 'http:') && parsed.hostname.length > 0 &&
      parsed.username.length === 0 && parsed.password.length === 0) {
      return parsed.href;
    }
  } catch (_err) {
  }
  return '';
}

function parseUpdateManifest(text: string): AppUpdateManifest {
  const data = ArkJson.parse(text);
  if (data === null || typeof data !== 'object' || Array.isArray(data)) {
    throw new Error('Invalid update manifest');
  }
  const manifest = data as AppUpdateManifest;
  if (typeof manifest.versionCode !== 'number' || !Number.isSafeInteger(manifest.versionCode) ||
    manifest.versionCode <= 0 || typeof manifest.versionName !== 'string' || manifest.versionName.trim().length === 0 ||
    (manifest.releaseNotes !== undefined && typeof manifest.releaseNotes !== 'string') ||
    (manifest.downloadUrl !== undefined && typeof manifest.downloadUrl !== 'string')) {
    throw new Error('Invalid update manifest');
  }
  const downloadUrl: string | undefined = manifest.downloadUrl !== undefined
    ? normalizedUpdateUrl(manifest.downloadUrl) : undefined;
  if (downloadUrl === '') {
    throw new Error('Invalid update download URL');
  }
  return {
    versionCode: manifest.versionCode,
    versionName: manifest.versionName.trim(),
    releaseNotes: manifest.releaseNotes?.trim(),
    downloadUrl: downloadUrl
  };
}

export async function fetchUpdateManifest(manifestUrl: string): Promise<AppUpdateManifest> {
  const requestUrl: string = normalizedUpdateUrl(manifestUrl);
  if (requestUrl.length === 0) {
    throw new Error('Invalid update manifest URL');
  }
  const client: http.HttpRequest = http.createHttp();
  try {
    const response: http.HttpResponse = await client.request(requestUrl, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 5000,
      readTimeout: 5000,
      usingCache: false,
      maxLimit: 64 * 1024
    });
    if (response.responseCode !== http.ResponseCode.OK || typeof response.result !== 'string') {
      throw new Error('Cannot read update manifest');
    }
    return parseUpdateManifest(response.result);
  } finally {
    client.destroy();
  }
}

import { application } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { huks } from '@kit.UniversalKeystoreKit';

const KEY_ALIAS: string = 'kimi.rc.vault.aes-gcm.v1';
const PREF_NAME: string = 'KimiRemoteCredentialCiphertext';
const NONCE_BYTES: number = 12;
const TAG_BYTES: number = 16;
const LOG_TAG: string = 'KimiAuthVault';

function encodeUtf8(value: string): Uint8Array {
  return new util.TextEncoder().encodeInto(value);
}

function decodeUtf8(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(bytes);
}

function keyProperties(purpose: number): huks.HuksParam[] {
  return [
    { tag: huks.HuksTag.HUKS_TAG_ALGORITHM, value: huks.HuksKeyAlg.HUKS_ALG_AES },
    { tag: huks.HuksTag.HUKS_TAG_KEY_SIZE, value: huks.HuksKeySize.HUKS_AES_KEY_SIZE_256 },
    { tag: huks.HuksTag.HUKS_TAG_PURPOSE, value: purpose }
  ];
}

function gcmProperties(alias: string, nonce: Uint8Array, purpose: number): huks.HuksParam[] {
  const props: huks.HuksParam[] = keyProperties(purpose);
  props.push(
    { tag: huks.HuksTag.HUKS_TAG_PADDING, value: huks.HuksKeyPadding.HUKS_PADDING_NONE },
    { tag: huks.HuksTag.HUKS_TAG_BLOCK_MODE, value: huks.HuksCipherMode.HUKS_MODE_GCM },
    { tag: huks.HuksTag.HUKS_TAG_NONCE, value: nonce },
    { tag: huks.HuksTag.HUKS_TAG_ASSOCIATED_DATA, value: encodeUtf8(alias) }
  );
  return props;
}

export class ProtectedCredentialStore {
  private store: preferences.Preferences | undefined = undefined;
  private assetUnsupported: boolean = false;
  private assetServiceUnavailable: boolean = false;

  canUseAssetStore(): boolean {
    return !this.assetServiceUnavailable && this.hasAssetCapability();
  }

  private hasAssetCapability(): boolean {
    return !this.assetUnsupported && canIUse('SystemCapability.Security.Asset');
  }

  canUseKeystore(): boolean {
    return canIUse('SystemCapability.Security.Huks.Core');
  }

  private async getPreferences(): Promise<preferences.Preferences> {
    if (this.store === undefined) {
      this.store = await preferences.getPreferences(application.getApplicationContext(), { name: PREF_NAME });
    }
    return this.store;
  }

  async read(alias: string): Promise<string | undefined> {
    const prefs: preferences.Preferences = await this.getPreferences();
    const fallback: preferences.ValueType = await prefs.get(alias, '');
    if (typeof fallback === 'string' && fallback.length > 0) {
      return await this.decrypt(alias, fallback);
    }
    const wasStoredInAsset: boolean = await prefs.get(`${alias}.asset`, false) === true;
    return await this.readAsset(alias, wasStoredInAsset);
  }

  async write(alias: string, secret: string): Promise<void> {
    const prefs: preferences.Preferences = await this.getPreferences();
    const exists: boolean = await prefs.has(alias);
    if (!exists && this.hasAssetCapability()) {
      let written: boolean = false;
      try {
        const attrs: asset.AssetMap = this.assetQuery(alias);
        attrs.set(asset.Tag.SECRET, encodeUtf8(secret));
        attrs.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
        attrs.set(asset.Tag.AUTH_TYPE, asset.AuthType.NONE);
        attrs.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
        await asset.add(attrs);
        this.assetServiceUnavailable = false;
        written = true;
      } catch (err) {
        this.recordAssetError('write', err as BusinessError);
      }
      if (written) {
        await prefs.put(`${alias}.asset`, true);
        await prefs.flush();
        return;
      }
    }
    if (!this.canUseKeystore()) {
      throw new Error('设备安全存储不可用。');
    }
    const ciphertext: string = await this.encrypt(alias, secret);
    const previous: preferences.ValueType = await prefs.get(alias, '');
    try {
      await prefs.put(alias, ciphertext);
      await prefs.flush();
    } catch (_err) {
      if (exists) {
        await prefs.put(alias, previous);
      } else {
        await prefs.delete(alias);
      }
      throw new Error('加密凭证写入失败。');
    }
    if (!exists) {
      await this.removeLegacyAsset(alias);
    }
  }

  async readAsset(alias: string, mustRestore: boolean = false): Promise<string | undefined> {
    if (!this.hasAssetCapability()) {
      if (mustRestore) {
        throw new Error('系统资产库暂不可用。');
      }
      return undefined;
    }
    try {
      const query: asset.AssetMap = this.assetQuery(alias);
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
      const rows: asset.AssetMap[] = await asset.query(query);
      this.assetServiceUnavailable = false;
      const raw: asset.Value | undefined = rows[0]?.get(asset.Tag.SECRET);
      return raw instanceof Uint8Array ? decodeUtf8(raw) : undefined;
    } catch (err) {
      const failure: BusinessError = err as BusinessError;
      if (failure.code === asset.ErrorCode.NOT_FOUND) {
        this.assetServiceUnavailable = false;
        return undefined;
      }
      this.recordAssetError('read', failure);
      if (!mustRestore &&
        (failure.code === asset.ErrorCode.UNSUPPORTED || failure.code === asset.ErrorCode.SERVICE_UNAVAILABLE)) {
        return undefined;
      }
      throw new Error('安全凭证读取失败。');
    }
  }

  async removeLegacyAsset(alias: string): Promise<void> {
    if (!this.hasAssetCapability()) {
      return;
    }
    try {
      await asset.remove(this.assetQuery(alias));
    } catch (err) {
      const failure: BusinessError = err as BusinessError;
      if (failure.code !== asset.ErrorCode.NOT_FOUND) {
        this.recordAssetError('remove', failure);
      }
    }
  }

  private assetQuery(alias: string): asset.AssetMap {
    const query: asset.AssetMap = new Map<asset.Tag, asset.Value>();
    query.set(asset.Tag.ALIAS, encodeUtf8(alias));
    return query;
  }

  private recordAssetError(operation: string, error: BusinessError): void {
    if (error.code === asset.ErrorCode.UNSUPPORTED) {
      this.assetUnsupported = true;
    } else if (error.code === asset.ErrorCode.SERVICE_UNAVAILABLE) {
      this.assetServiceUnavailable = true;
    }
    hilog.warn(0x0000, LOG_TAG, 'Asset %{public}s error code=%{public}d', operation, error.code ?? -1);
  }

  private async encrypt(alias: string, secret: string): Promise<string> {
    const keyOptions: huks.HuksOptions = { properties: [] };
    if (!await huks.isKeyItemExist(KEY_ALIAS, keyOptions)) {
      const purpose: number = huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT |
        huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT;
      await huks.generateKeyItem(KEY_ALIAS, { properties: keyProperties(purpose) });
    }
    const nonce: Uint8Array = cryptoFramework.createRandom().generateRandomSync(NONCE_BYTES).data;
    const props: huks.HuksParam[] = gcmProperties(alias, nonce, huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_ENCRYPT);
    const plaintext: Uint8Array = encodeUtf8(secret);
    try {
      const encrypted: Uint8Array = await this.transform(props, plaintext);
      if (encrypted.length !== plaintext.length + TAG_BYTES) {
        throw new Error('安全存储密文长度无效。');
      }
      const blob: Uint8Array = new Uint8Array(nonce.length + encrypted.length);
      blob.set(nonce);
      blob.set(encrypted, nonce.length);
      return new util.Base64Helper().encodeToStringSync(blob);
    } finally {
      plaintext.fill(0);
    }
  }

  private async decrypt(alias: string, encoded: string): Promise<string> {
    if (!this.canUseKeystore()) {
      throw new Error('系统密钥库不可用。');
    }
    const blob: Uint8Array = new util.Base64Helper().decodeSync(encoded);
    if (blob.length <= NONCE_BYTES + TAG_BYTES) {
      throw new Error('安全存储密文无效。');
    }
    const tagOffset: number = blob.length - TAG_BYTES;
    const props: huks.HuksParam[] = gcmProperties(alias, blob.slice(0, NONCE_BYTES),
      huks.HuksKeyPurpose.HUKS_KEY_PURPOSE_DECRYPT);
    props.push({ tag: huks.HuksTag.HUKS_TAG_AE_TAG, value: blob.slice(tagOffset) });
    const plaintext: Uint8Array = await this.transform(props, blob.slice(NONCE_BYTES, tagOffset));
    try {
      return decodeUtf8(plaintext);
    } finally {
      plaintext.fill(0);
    }
  }

  private async transform(props: huks.HuksParam[], data: Uint8Array): Promise<Uint8Array> {
    const options: huks.HuksOptions = { properties: props, inData: data };
    const session: huks.HuksSessionHandle = await huks.initSession(KEY_ALIAS, options);
    try {
      const result: huks.HuksReturnResult = await huks.finishSession(session.handle, options);
      if (result.outData === undefined) {
        throw new Error('系统密钥库未返回结果。');
      }
      return result.outData;
    } catch (err) {
      try {
        await huks.abortSession(session.handle, { properties: [] });
      } catch (_err) {
      }
      throw err as Error;
    }
  }
}

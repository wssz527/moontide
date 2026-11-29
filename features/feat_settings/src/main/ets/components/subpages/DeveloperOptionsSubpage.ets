import {
  getKimiPalette,
  KimiColorPalette,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialCapabilityReport,
  MaterialGate,
  MotionCurves,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import {
  ConnectionHealthState,
  DataSourceMode,
  DataSourceProvider,
  EngineFeatureStatus,
  FocusHoldingHandSide,
  getWorkspaceFocusStore,
  IMockScenarioController,
  IRemoteDataSource,
  MockDebugScenario,
  MockScenarioDescriptor,
  ParsedPairingTarget,
  parsePairingPayload,
  ParsedPastedRelayCredential,
  parsePastedRelayCredential,
  RelayOAuthDeviceClient,
  RelayRegion,
  RelayUserProfile,
  RemoteApiError,
  RemoteErrorCode,
  RemoteTargetContext,
  ServerCapabilities,
  ServerMeta,
  WorkspaceFocusStore
} from '@kimi/core_network';
import {
  AppPreferencesStore,
  getAppPreferencesStore,
  getAuthVault,
  RelayAccountSlot,
  saveAppPreferences
} from '@kimi/core_storage';
import { normalizedUpdateUrl } from '../../models/AppUpdate';
import { restoreRelayTarget, selectOnlineRelayDevice } from '../../models/RelayAccountActions';
import {
  availabilityLabel,
  availabilityTone,
  capabilityStateLabel,
  capabilityStateTone,
  HOLDING_HAND_OPTIONS,
  holdingHandLabel,
  parseHoldingHand,
  parseRelayRegion,
  relayRegionHost,
  relayRegionLabel,
  SegmentedOption,
  SettingsTone
} from '../../models/SettingsUiTypes';
import { SegmentedPills, SettingsInlineField, SettingsStatusBadge, toneColor } from '../common/SettingsPrimitives';
import {
  SettingsGroupedCard,
  SettingsKeyValueRow,
  SettingsMenuItemRow,
  SettingsNavItemRow,
  SettingsRadioItemRow,
  SettingsRowDivider,
  SettingsSwitchItemRow
} from '../common/SettingsNativeRows';

const DEV_RELAY_REGION_OPTIONS: SegmentedOption[] = [
  { value: 'mainland-cn', label: '国内 · code-rc.kimi.com' },
  { value: 'global', label: '海外 · code-rc.kimi.ai' }
];

function describeTarget(target: RemoteTargetContext): string {
  if (target.hostId !== undefined && target.hostId.length > 0) {
    return `${target.deviceId} · SSH ${target.hostId}`;
  }
  return target.deviceId;
}

function summarizeFlags(flags: Record<string, boolean>): string {
  const keys: string[] = Object.keys(flags);
  const enabled: string[] = keys.filter((key: string): boolean => flags[key] === true);
  return enabled.length > 0 ? enabled.join('、') : '无';
}

function summarizeFeatures(features: EngineFeatureStatus[]): string {
  if (features.length === 0) {
    return '无';
  }
  return features.map((feature: EngineFeatureStatus): string => `${feature.name}:${feature.state}`).join(' · ');
}

@ComponentV2
export struct DeveloperOptionsSubpage {
  @Param isModalMode: boolean = false;
  @Param bottomReserveVp: number = 24;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();

  @Local private metaLoaded: boolean = false;
  @Local private metaError: string = '';
  @Local private metaHint: string = '';
  @Local private metaProduct: string = '';
  @Local private metaServerVersion: string = '';
  @Local private metaProtocolVersion: string = '';
  @Local private metaServerId: string = '';
  @Local private metaStartedAt: string = '';
  @Local private metaDangerousBypass: boolean = false;
  @Local private metaExperimental: string = '';
  @Local private metaFeatures: string = '';
  @Local private loadingMeta: boolean = false;
  @Local private busyKey: string = '';
  @Local private noticeText: string = '';
  @Local private manifestUrlDraft: string = '';
  @Local private manifestNotice: string = '';
  @Local private localUrlDraft: string = '';
  @Local private localTokenDraft: string = '';
  @Local private localConnectNotice: string = '';
  @Local private localConnectTone: SettingsTone = 'info';
  @Local private credentialRegion: RelayRegion = 'mainland-cn';
  @Local private credentialDraft: string = '';
  @Local private credentialNotice: string = '';
  @Local private credentialTone: SettingsTone = 'info';
  @Local private mode: DataSourceMode = 'mock_demo';
  @Local private region: RelayRegion = 'mainland-cn';
  @Local private targetLabelText: string = '未选择目标';
  @Local private caps: ServerCapabilities = DataSourceProvider.getActiveDataSource().getCapabilities();

  private readonly capabilityReport: MaterialCapabilityReport = MaterialGate.getCapabilityReport();
  private readonly oauthClient: RelayOAuthDeviceClient = new RelayOAuthDeviceClient();
  private loadToken: number = 0;
  private disposed: boolean = false;

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private ds(): IRemoteDataSource {
    return DataSourceProvider.getActiveDataSource();
  }

  aboutToAppear(): void {
    this.disposed = false;
    this.manifestUrlDraft = this.prefs.customUpdateManifestUrl;
    this.localUrlDraft = this.focus.activeLocalOrigin.length > 0
      ? this.focus.activeLocalOrigin
      : this.prefs.localServerOrigin;
    this.credentialRegion = this.prefs.relayRegion;
    this.refreshSourceSummary();
    void this.loadMeta();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadToken += 1;
    this.oauthClient.dispose();
  }

  @Monitor('focus.connectionHealth', 'focus.activeDeviceId', 'focus.lastScenarioEventSeq', 'focus.activeDataSourceMode')
  onContextChanged(): void {
    this.refreshSourceSummary();
    void this.loadMeta();
  }

  private refreshSourceSummary(): void {
    const ds: IRemoteDataSource = this.ds();
    this.mode = ds.getMode();
    this.region = ds.getRegion();
    this.caps = ds.getCapabilities();
    const target: RemoteTargetContext = ds.getActiveTarget();
    this.targetLabelText = describeTarget(target);
  }

  private async loadMeta(): Promise<void> {
    this.loadToken += 1;
    const token: number = this.loadToken;
    this.metaError = '';
    this.metaHint = '';
    if (this.ds().getMode() !== 'mock_demo' && DataSourceProvider.getRemoteAccessState() !== 'target_selected') {
      // 未连接目标电脑时 meta 探测必然失败，这里按状态说明而不是当成错误。
      this.metaLoaded = false;
      this.loadingMeta = false;
      this.metaHint = '未连接目标电脑';
      return;
    }
    this.loadingMeta = true;
    try {
      const meta: ServerMeta = await this.ds().refreshMeta();
      if (this.disposed || token !== this.loadToken) {
        return;
      }
      this.metaProduct = meta.product;
      this.metaServerVersion = meta.serverVersion;
      this.metaProtocolVersion = meta.kimiAgentProtocolVersion;
      this.metaServerId = meta.serverId;
      this.metaStartedAt = meta.startedAt;
      this.metaDangerousBypass = meta.dangerousBypassAuth;
      this.metaExperimental = summarizeFlags(meta.experimentalFlags);
      this.metaFeatures = summarizeFeatures(meta.features);
      this.metaLoaded = true;
    } catch (err) {
      if (this.disposed || token !== this.loadToken) {
        return;
      }
      this.metaLoaded = false;
      if (err instanceof RemoteApiError) {
        this.metaError = err.message;
      } else {
        this.metaError = 'meta 探测失败';
      }
    } finally {
      if (!this.disposed && token === this.loadToken) {
        this.loadingMeta = false;
      }
    }
  }

  private async toggleDemoMode(enabled: boolean): Promise<void> {
    if (this.busyKey.length > 0 || enabled === this.focus.isDemoMode) {
      return;
    }
    this.busyKey = 'demo_mode';
    this.noticeText = '正在切换模式…';
    try {
      if (enabled) {
        await DataSourceProvider.switchToDemoMode();
        this.noticeText = '已开启示例演示模式';
      } else {
        const region: RelayRegion = this.prefs.relayRegion;
        const vault = getAuthVault();
        await vault.hydrate();
        if (vault.hasRelayCookie(region)) {
          const restored: boolean = await restoreRelayTarget(region);
          this.noticeText = restored ? '已返回真实远程' :
            (DataSourceProvider.getRemoteAccessState() === 'signed_out'
              ? '已返回真实远程，请重新登录。' : '已返回真实远程，请在设备大厅选择电脑。');
        } else {
          DataSourceProvider.switchToLoggedOutRelay(region, '当前未登录，请登录后连接真实电脑。');
          this.noticeText = '已返回真实远程，登录后可连接电脑。';
        }
      }
    } catch (_err) {
      this.noticeText = '切换模式时遇到问题，请重试。';
    } finally {
      const mode: DataSourceMode = this.ds().getMode();
      if (mode === (enabled ? 'mock_demo' : 'live_relay')) {
        this.prefs.dataSourceMode = mode;
        saveAppPreferences();
      }
      this.busyKey = '';
    }
  }

  private saveManifestUrl(): void {
    const manifestUrl: string = normalizedUpdateUrl(this.manifestUrlDraft);
    if (manifestUrl.length === 0) {
      this.manifestNotice = '请输入有效的 HTTP 或 HTTPS 地址。';
      return;
    }
    this.prefs.customUpdateManifestUrl = manifestUrl;
    this.manifestUrlDraft = manifestUrl;
    saveAppPreferences();
    this.manifestNotice = '已保存。可返回「关于」检查更新。';
  }

  private clearManifestUrl(): void {
    this.prefs.customUpdateManifestUrl = '';
    this.manifestUrlDraft = '';
    saveAppPreferences();
    this.manifestNotice = '已清除自定义更新清单。';
  }

  private parseLocalDirectTarget(rawInput: string): ParsedPairingTarget | undefined {
    const trimmed: string = rawInput.trim();
    if (trimmed.length === 0) {
      return undefined;
    }
    const parsed: ParsedPairingTarget | undefined = parsePairingPayload(trimmed, this.region);
    if (parsed !== undefined && parsed.kind === 'local_server' && parsed.localBaseUrl.length > 0) {
      return parsed;
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://') &&
      !trimmed.startsWith('{') && !trimmed.startsWith('kimicode://') && trimmed.indexOf(' ') < 0 &&
      (trimmed.indexOf(':') > 0 || trimmed.indexOf('.') > 0)) {
      const withScheme: ParsedPairingTarget | undefined = parsePairingPayload(`http://${trimmed}`, this.region);
      if (withScheme !== undefined && withScheme.kind === 'local_server' && withScheme.localBaseUrl.length > 0) {
        return withScheme;
      }
    }
    return undefined;
  }

  private async connectLocalServer(): Promise<void> {
    if (this.busyKey.length > 0 || this.disposed) {
      return;
    }
    const target: ParsedPairingTarget | undefined = this.parseLocalDirectTarget(this.localUrlDraft);
    if (target === undefined) {
      this.localConnectTone = 'danger';
      this.localConnectNotice = '请输入有效的局域网 http(s) 地址或 kimi web 完整直连链接（如 http://10.0.2.2:58627/?token=...）。';
      return;
    }
    const bearerToken: string = this.localTokenDraft.trim().length > 0
      ? this.localTokenDraft.trim()
      : target.bearerToken;
    const deviceId: string = target.deviceId.length > 0 ? target.deviceId : 'local-direct-host';
    this.busyKey = 'connect_local';
    this.localConnectTone = 'info';
    this.localConnectNotice = '正在连接本地 kimi web 服务…';
    try {
      await DataSourceProvider.switchToLiveLocal(target.localBaseUrl, bearerToken, deviceId);
      if (this.disposed) {
        return;
      }
      const normalizedOrigin: string = target.localBaseUrl.trim().replace(/\/+$/, '');
      if (this.ds().getMode() !== 'live_local' || this.focus.activeLocalOrigin !== normalizedOrigin) {
        return;
      }
      this.prefs.dataSourceMode = 'live_local';
      this.prefs.localServerOrigin = normalizedOrigin;
      this.prefs.lastLiveDeviceId = deviceId;
      this.prefs.lastLiveDeviceAlias = target.alias;
      saveAppPreferences();
      this.focus.pendingLiveDeviceId = '';
      this.focus.pendingLiveLocalOrigin = '';
      this.localUrlDraft = normalizedOrigin;
      this.refreshSourceSummary();
      this.localConnectTone = 'success';
      this.localConnectNotice = `已连接本地服务：${normalizedOrigin}`;
      void this.loadMeta();
    } catch (err) {
      if (this.disposed) {
        return;
      }
      if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED) {
        return;
      }
      const msg: string = err instanceof RemoteApiError && err.message.length > 0
        ? err.message
        : '连接本地服务失败，请确认 kimi web 已启动、地址可达且 Token 正确。';
      this.localConnectTone = 'danger';
      this.localConnectNotice = msg;
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async disconnectLocalServer(): Promise<void> {
    if (this.busyKey.length > 0 || this.disposed || this.ds().getMode() !== 'live_local') {
      return;
    }
    this.busyKey = 'disconnect_local';
    this.localConnectTone = 'info';
    this.localConnectNotice = '正在断开本机直连…';
    try {
      await DataSourceProvider.disconnectLocalDirect();
      if (this.disposed) {
        return;
      }
      this.prefs.dataSourceMode = 'live_relay';
      this.prefs.localServerOrigin = '';
      saveAppPreferences();
      this.refreshSourceSummary();
      this.localConnectTone = 'success';
      this.localConnectNotice = '已断开并清除本机直连。';
      void this.loadMeta();
    } catch (_err) {
      if (!this.disposed) {
        this.localConnectTone = 'danger';
        this.localConnectNotice = '本机直连凭证清理失败，请重试。';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async importRelayCredential(): Promise<void> {
    if (this.busyKey.length > 0 || this.disposed) {
      return;
    }
    const parsed: ParsedPastedRelayCredential | undefined = parsePastedRelayCredential(this.credentialDraft);
    if (parsed === undefined) {
      this.credentialTone = 'danger';
      this.credentialNotice = '未识别到有效凭证。请粘贴包含 access_token 与 refresh_token 的 JSON，或 code-rc-session 会话凭证。';
      return;
    }
    const region: RelayRegion = this.credentialRegion;
    this.busyKey = 'import_credential';
    this.credentialTone = 'info';
    this.credentialNotice = parsed.kind === 'oauth_token'
      ? '正在通过 OAuth 令牌换取中转会话凭证…'
      : '正在保存并验证中转会话凭证…';
    try {
      let sessionCookie: string = parsed.sessionCookie;
      if (parsed.kind === 'oauth_token') {
        sessionCookie = await this.oauthClient.exchangeOAuthTokenForSessionCookie(region, {
          accessToken: parsed.accessToken,
          refreshToken: parsed.refreshToken,
          expiresIn: parsed.expiresIn
        });
        if (this.disposed) {
          return;
        }
        this.credentialNotice = '已换取会话凭证，正在连接远程电脑…';
      }
      const vault = getAuthVault();
      await vault.hydrate();
      if (this.disposed) {
        return;
      }
      const account: RelayAccountSlot = await vault.addRelayAccount(region, sessionCookie);
      if (this.disposed) {
        return;
      }
      if (!account.persisted) {
        throw new Error('登录态安全保存异常，请重试。');
      }
      this.prefs.relayRegion = region;
      this.prefs.dataSourceMode = 'live_relay';
      saveAppPreferences();
      try {
        await DataSourceProvider.switchToLiveRelay(region, '');
      } catch (err) {
        if (err instanceof RemoteApiError && err.bizCode === RemoteErrorCode.TARGET_SELECTION_SUPERSEDED) {
          return;
        }
      }
      if (this.disposed) {
        return;
      }
      const live = DataSourceProvider.getLiveDataSource();
      const profile: RelayUserProfile | undefined = await live.getRelayUser().catch(() => undefined);
      if (this.disposed) {
        return;
      }
      if (this.focus.connectionHealth === ConnectionHealthState.AUTH_EXPIRED ||
        DataSourceProvider.getRemoteAccessState() === 'signed_out') {
        this.credentialTone = 'danger';
        this.credentialNotice = '登录凭证无效或已失效，请核对凭证内容与节点选择。';
        this.refreshSourceSummary();
        return;
      }
      if (profile !== undefined) {
        await vault.identifyRelayAccount(region, account.id, profile.userId, profile.nickname);
        if (this.disposed) {
          return;
        }
      }
      if (DataSourceProvider.getRemoteAccessState() === 'select_device') {
        const picked: string = await selectOnlineRelayDevice();
        if (!this.disposed && picked.length > 0 && live.getActiveTarget().deviceId === picked) {
          await DataSourceProvider.syncLiveSessionFocus(live);
        }
      }
      if (this.disposed) {
        return;
      }
      this.credentialDraft = '';
      this.refreshSourceSummary();
      this.credentialTone = 'success';
      this.credentialNotice = DataSourceProvider.getRemoteAccessState() === 'target_selected'
        ? `已导入 ${relayRegionLabel(region)} 凭证并连接远程电脑。`
        : `已导入 ${relayRegionLabel(region)} 凭证并完成登录，请在设备大厅选择在线电脑。`;
      void this.loadMeta();
    } catch (err) {
      if (this.disposed) {
        return;
      }
      const msg: string = err instanceof RemoteApiError && err.message.length > 0
        ? err.message
        : (err instanceof Error && err.message.length > 0 ? err.message : '导入中转凭证失败，请重试。');
      this.credentialTone = 'danger';
      this.credentialNotice = msg;
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private toggleDebugOverlay(enabled: boolean): void {
    if (enabled === this.focus.debugOverlayVisible) {
      return;
    }
    this.focus.debugOverlayVisible = enabled;
    this.prefs.mockDebugOverlayEnabled = enabled;
    saveAppPreferences();
  }

  private applyHoldingHand(raw: string): void {
    const side: FocusHoldingHandSide = parseHoldingHand(raw);
    this.getUIContext().animateTo({ curve: MotionCurves.springHandSwitch() }, () => {
      this.focus.currentHoldingHand = side;
    });
  }

  private scenarioDescriptors(): MockScenarioDescriptor[] {
    const controller: IMockScenarioController | undefined = this.ds().getMockScenarioController();
    return controller !== undefined ? controller.listAvailableScenarios() : [];
  }

  private async applyScenario(scenario: MockDebugScenario): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    const controller: IMockScenarioController | undefined = this.ds().getMockScenarioController();
    if (controller === undefined) {
      this.noticeText = '当前数据源不支持场景切换';
      return;
    }
    this.busyKey = 'scenario';
    try {
      await controller.applyScenario(scenario);
      if (this.disposed) {
        return;
      }
      this.focus.bumpScenarioEvent();
      this.noticeText = `已切换至 ${scenario}`;
    } catch (_err) {
      if (!this.disposed) {
        this.noticeText = '场景切换失败';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private async restoreDefaultScenario(): Promise<void> {
    await this.applyScenario(MockDebugScenario.NORMAL_STREAMING);
  }

  private async resetDemoState(): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    const controller: IMockScenarioController | undefined = this.ds().getMockScenarioController();
    if (controller === undefined) {
      this.noticeText = '当前不是演示数据源';
      return;
    }
    this.busyKey = 'reset_demo';
    try {
      await controller.resetDemoState();
      if (this.disposed) {
        return;
      }
      this.focus.currentMockScenario = MockDebugScenario.NORMAL_STREAMING;
      this.focus.debugOverlayVisible = this.prefs.mockDebugOverlayEnabled;
      this.focus.bumpScenarioEvent();
      this.noticeText = '演示数据已重置';
      await this.loadMeta();
    } catch (_err) {
      if (!this.disposed) {
        this.noticeText = '重置失败';
      }
    } finally {
      if (!this.disposed) {
        this.busyKey = '';
      }
    }
  }

  private toneOf(tone: SettingsTone): string {
    return toneColor(tone, this.palette());
  }

  private boolLabel(value: boolean): string {
    return value ? '可用' : '不可用';
  }

  private modeLabel(): string {
    if (this.mode === 'live_relay') {
      return '公网中转';
    }
    if (this.mode === 'live_local') {
      return '局域网直连';
    }
    return '示例演示';
  }

  private healthLabel(): string {
    if (this.focus.connectionHealth === ConnectionHealthState.ONLINE) {
      return '在线';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.HOST_SLEEPING) {
      return '休眠 (504)';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.RECONNECTING) {
      return '重连中';
    }
    if (this.focus.connectionHealth === ConnectionHealthState.CONNECTING) {
      return '连接中';
    }
    return '已断开';
  }

  @Builder
  private renderHoldingHandMenu(): void {
    Menu() {
      ForEach(HOLDING_HAND_OPTIONS, (opt: SegmentedOption) => {
        MenuItem({ content: opt.label })
          .selected(this.focus.currentHoldingHand === parseHoldingHand(opt.value))
          .selectIcon(true)
          .onClick(() => {
            this.applyHoldingHand(opt.value);
          })
      }, (opt: SegmentedOption) => `hand-${opt.value}`)
    }
    .font({ size: scaleChromeFontSize(14, this.prefs.appFontScale), weight: FontWeight.Regular })
  }

  build() {
    Scroll() {
      Column({ space: KimiSpacing.MD }) {
        if (this.noticeText.length > 0) {
          Text(this.noticeText)
            .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
            .fontColor(this.palette().textSecondary)
            .width('100%')
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(KimiRadiusScale.SMALL)
            .backgroundColor(this.palette().surfaceSubtle)
        }

        SettingsGroupedCard({
          groupTitle: '调试开关',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsSwitchItemRow({
            rowTitle: '示例演示模式',
            isOn: this.focus.isDemoMode,
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            onToggle: (isOn: boolean): void => {
              void this.toggleDemoMode(isOn);
            }
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsSwitchItemRow({
            rowTitle: '6 场景调试浮窗（仅示例演示）',
            isOn: this.focus.debugOverlayVisible,
            isDark: this.focus.isDarkTheme(),
            onToggle: (isOn: boolean): void => {
              this.toggleDebugOverlay(isOn);
            }
          })

          if (!this.focus.isDemoMode) {
            Text('真实远程模式下调试浮窗会自动隐藏，避免误触把连接切回 Mock 演示。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .fontColor(this.palette().textTertiary)
              .width('100%')
              .padding({ left: 16, right: 16, bottom: 10 })
          }

          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })

          SettingsMenuItemRow({
            rowTitle: '模拟握姿',
            rowValue: holdingHandLabel(this.focus.currentHoldingHand),
            isDark: this.focus.isDarkTheme()
          }) {
            this.renderHoldingHandMenu()
          }
        }

        SettingsGroupedCard({
          groupTitle: '开发联调连接',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          Column({ space: KimiSpacing.XS }) {
            Row({ space: KimiSpacing.XS }) {
              Text('局域网 kimi web 直连调试')
                .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
                .layoutWeight(1)
              if (this.mode === 'live_local') {
                SettingsStatusBadge({
                  label: '已直连',
                  tone: 'success',
                  isDark: this.focus.isDarkTheme()
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.mode === 'live_local' && this.focus.activeLocalOrigin.length > 0) {
              Text(`当前直连地址：${this.focus.activeLocalOrigin}`)
                .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontFamily('monospace')
                .fontColor(this.palette().successGreen)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            SettingsInlineField({
              fieldLabel: '本机地址或完整直连链接',
              fieldValue: this.localUrlDraft,
              placeholder: 'http://10.0.2.2:58627/?token=...',
              isDark: this.focus.isDarkTheme(),
              enabledState: this.busyKey.length === 0,
              onValueChange: (value: string): void => {
                this.localUrlDraft = value;
                if (this.localConnectNotice.length > 0) {
                  this.localConnectNotice = '';
                }
              }
            })

            SettingsInlineField({
              fieldLabel: 'Bearer Token（可选，链接已含 token 时可留空）',
              fieldValue: this.localTokenDraft,
              placeholder: '可选 Bearer Token',
              isDark: this.focus.isDarkTheme(),
              enabledState: this.busyKey.length === 0,
              onValueChange: (value: string): void => {
                this.localTokenDraft = value;
                if (this.localConnectNotice.length > 0) {
                  this.localConnectNotice = '';
                }
              }
            })

            if (this.localConnectNotice.length > 0) {
              Text(this.localConnectNotice)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.toneOf(this.localConnectTone))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          .alignItems(HorizontalAlign.Start)

          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: this.busyKey === 'connect_local' ? '正在连接本地服务…' : '连接本地服务',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0 && this.localUrlDraft.trim().length > 0,
            showArrow: false,
            onTap: (): void => {
              void this.connectLocalServer();
            }
          })

          if (this.mode === 'live_local') {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsNavItemRow({
              rowTitle: this.busyKey === 'disconnect_local' ? '正在断开…' : '断开并清除本机直连',
              titleTone: this.palette().dangerRed,
              isDark: this.focus.isDarkTheme(),
              enabledState: this.busyKey.length === 0,
              showArrow: false,
              onTap: (): void => {
                void this.disconnectLocalServer();
              }
            })
          }

          SettingsRowDivider({ isDark: this.focus.isDarkTheme(), insetLeading: 0 })

          Column({ space: KimiSpacing.XS }) {
            Text('手动导入中转凭证')
              .fontSize(scaleChromeFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textPrimary)
              .width('100%')

            Text('支持粘贴 Kimi OAuth 令牌 JSON（含 access_token 与 refresh_token，例如 ~/.kimi/credentials/kimi-code.json）或 code-rc-session 会话凭证。')
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textSecondary)
              .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
              .width('100%')

            SegmentedPills({
              options: DEV_RELAY_REGION_OPTIONS,
              selectedValue: this.credentialRegion,
              isDark: this.focus.isDarkTheme(),
              compact: true,
              enabledState: this.busyKey.length === 0,
              onSelect: (value: string): void => {
                this.credentialRegion = parseRelayRegion(value);
                if (this.credentialNotice.length > 0) {
                  this.credentialNotice = '';
                }
              }
            })

            TextArea({ text: this.credentialDraft, placeholder: '粘贴 OAuth JSON 或 code-rc-session=...' })
              .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
              .fontColor(this.palette().textPrimary)
              .placeholderColor(this.palette().textTertiary)
              .backgroundColor(this.palette().surfaceCard)
              .borderRadius(KimiRadiusScale.SMALL)
              .border({ width: 1, color: this.palette().borderHairline })
              .width('100%')
              .height(108)
              .enabled(this.busyKey.length === 0)
              .onChange((value: string) => {
                this.credentialDraft = value;
                if (this.credentialNotice.length > 0) {
                  this.credentialNotice = '';
                }
              })

            if (this.credentialNotice.length > 0) {
              Text(this.credentialNotice)
                .fontSize(scaleFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
                .fontColor(this.toneOf(this.credentialTone))
                .lineHeight(scaleLineHeight(18, this.prefs.appFontScale))
                .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          .alignItems(HorizontalAlign.Start)

          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: this.busyKey === 'import_credential' ? '正在验证并导入…' : '验证并导入中转凭证',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0 && this.credentialDraft.trim().length > 0,
            showArrow: false,
            onTap: (): void => {
              void this.importRelayCredential();
            }
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: '清空凭证输入',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0 && this.credentialDraft.length > 0,
            showArrow: false,
            onTap: (): void => {
              this.credentialDraft = '';
              this.credentialNotice = '';
            }
          })
        }

        SettingsGroupedCard({
          groupTitle: '应用更新',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          Column({ space: KimiSpacing.XS }) {
            SettingsInlineField({
              fieldLabel: '自定义更新清单 URL',
              fieldValue: this.manifestUrlDraft,
              placeholder: 'https://example.com/update.json',
              isDark: this.focus.isDarkTheme(),
              onValueChange: (value: string): void => {
                this.manifestUrlDraft = value;
                this.manifestNotice = '';
              }
            })
            if (this.manifestNotice.length > 0) {
              Text(this.manifestNotice)
                .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale))
                .lineHeight(scaleLineHeight(19, this.prefs.appFontScale))
                .fontColor(this.palette().textSecondary)
                .width('100%')
            }
          }
          .width('100%')
          .padding(16)
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: '保存地址',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            enabledState: this.manifestUrlDraft.trim().length > 0 &&
              this.manifestUrlDraft.trim() !== this.prefs.customUpdateManifestUrl,
            showArrow: false,
            onTap: (): void => {
              this.saveManifestUrl();
            }
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: '清除地址',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.manifestUrlDraft.length > 0 || this.prefs.customUpdateManifestUrl.length > 0,
            showArrow: false,
            onTap: (): void => {
              this.clearManifestUrl();
            }
          })
        }

        if (this.scenarioDescriptors().length > 0) {
          SettingsGroupedCard({
            groupTitle: '演示场景',
            isDark: this.focus.isDarkTheme(),
            isModalMode: this.isModalMode
          }) {
            ForEach(this.scenarioDescriptors(), (item: MockScenarioDescriptor, index: number) => {
              Column({ space: 0 }) {
                if (index > 0) {
                  SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
                }
                ScenarioRowItem({
                  scenario: item.scenario,
                  label: item.label,
                  isDark: this.focus.isDarkTheme(),
                  enabledState: this.busyKey.length === 0,
                  onSelect: (scenario: MockDebugScenario): void => {
                    void this.applyScenario(scenario);
                  }
                })
              }
              .width('100%')
            }, (item: MockScenarioDescriptor) => item.scenario)
          }
        }

        SettingsGroupedCard({
          groupTitle: '连接与协议诊断',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsKeyValueRow({
            rowTitle: '数据源模式',
            rowValue: this.modeLabel(),
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '中转区域',
            rowValue: `${relayRegionLabel(this.region)} · ${relayRegionHost(this.region)}`,
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '当前目标',
            rowValue: this.targetLabelText,
            isDark: this.focus.isDarkTheme(),
            monospace: true
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '连接健康',
            rowValue: this.healthLabel(),
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '协议层级',
            rowValue: `${this.caps.protocolTier} · ${this.caps.serverVersion}`,
            isDark: this.focus.isDarkTheme(),
            monospace: true
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: 'WS 事件序号',
            rowValue: `${this.focus.lastScenarioEventSeq}`,
            isDark: this.focus.isDarkTheme(),
            monospace: true
          })
          if (this.metaLoaded) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: 'ServerMeta',
              rowValue: `${this.metaProduct} ${this.metaServerVersion} / ${this.metaProtocolVersion}`,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: 'Server ID',
              rowValue: this.metaServerId,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '启动时间',
              rowValue: this.metaStartedAt,
              isDark: this.focus.isDarkTheme()
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '绕过鉴权',
              rowValue: this.metaDangerousBypass ? '已开启' : '未开启',
              isDark: this.focus.isDarkTheme(),
              valueTone: this.metaDangerousBypass ? this.palette().dangerRed : this.palette().successGreen
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '实验特性',
              rowValue: this.metaExperimental,
              isDark: this.focus.isDarkTheme(),
              monospace: true
            })
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: '引擎特性',
              rowValue: this.metaFeatures,
              isDark: this.focus.isDarkTheme()
            })
          } else if (this.metaError.length > 0) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: 'ServerMeta',
              rowValue: this.metaError,
              isDark: this.focus.isDarkTheme(),
              valueTone: this.palette().dangerRed
            })
          } else if (this.metaHint.length > 0) {
            SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
            SettingsKeyValueRow({
              rowTitle: 'ServerMeta',
              rowValue: this.metaHint,
              isDark: this.focus.isDarkTheme(),
              valueTone: this.palette().textTertiary
            })
          }
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: this.loadingMeta ? '正在探测 meta…' : '重新探测 ServerMeta',
            titleTone: this.palette().accentLink,
            isDark: this.focus.isDarkTheme(),
            enabledState: !this.loadingMeta,
            showArrow: false,
            onTap: (): void => {
              void this.loadMeta();
            }
          })
        }

        SettingsGroupedCard({
          groupTitle: '能力矩阵',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsKeyValueRow({
            rowTitle: 'HDS 导航 / hdsMaterial',
            rowValue: `${this.boolLabel(this.capabilityReport.hdsNavigationSupported)} / ${this.boolLabel(this.capabilityReport.hdsMaterialSupported)}`,
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: 'ArkUI 沉浸材质',
            rowValue: `${this.boolLabel(this.capabilityReport.uiImmersiveSupported)} · ${this.focus.materialTier}`,
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '任务流 / 侧边提问',
            rowValue: `${availabilityLabel(this.caps.taskOutputStream)} / ${availabilityLabel(this.caps.sideChatBtw)}`,
            isDark: this.focus.isDarkTheme(),
            valueTone: this.toneOf(availabilityTone(this.caps.taskOutputStream))
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: '交互终端 / 内置浏览器',
            rowValue: `${availabilityLabel(this.caps.interactiveTerminal)} / ${availabilityLabel(this.caps.remoteBrowser)}`,
            isDark: this.focus.isDarkTheme()
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: 'WebBridge / Kimi CU',
            rowValue: `${capabilityStateLabel(this.caps.kimiWebBridgeState)} / ${capabilityStateLabel(this.caps.kimiCuState)}`,
            isDark: this.focus.isDarkTheme(),
            valueTone: this.toneOf(capabilityStateTone(this.caps.kimiWebBridgeState))
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsKeyValueRow({
            rowTitle: 'WS / MCP / Tasks / Tower',
            rowValue: `${this.boolLabel(this.caps.websocket)} / ${this.boolLabel(this.caps.mcp)} / ${this.boolLabel(this.caps.tasks)} / ${this.boolLabel(this.caps.towerMode)}`,
            isDark: this.focus.isDarkTheme()
          })
        }

        SettingsGroupedCard({
          groupTitle: '演示数据维护',
          isDark: this.focus.isDarkTheme(),
          isModalMode: this.isModalMode
        }) {
          SettingsNavItemRow({
            rowTitle: '恢复默认场景',
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            showArrow: false,
            onTap: (): void => {
              void this.restoreDefaultScenario();
            }
          })
          SettingsRowDivider({ isDark: this.focus.isDarkTheme() })
          SettingsNavItemRow({
            rowTitle: this.busyKey === 'reset_demo' ? '正在重置…' : '重置演示数据',
            titleTone: this.palette().dangerRed,
            isDark: this.focus.isDarkTheme(),
            enabledState: this.busyKey.length === 0,
            showArrow: false,
            onTap: (): void => {
              void this.resetDemoState();
            }
          })
        }
      }
      .width('100%')
      .padding({
        left: KimiSpacing.MD,
        right: KimiSpacing.MD,
        top: KimiSpacing.SM,
        bottom: this.bottomReserveVp
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().canvasBg)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .align(Alignment.Top)
  }
}

@ComponentV2
struct ScenarioRowItem {
  @Param scenario: MockDebugScenario = MockDebugScenario.NORMAL_STREAMING;
  @Param label: string = '';
  @Param isDark: boolean = false;
  @Param enabledState: boolean = true;
  @Param onSelect?: (scenario: MockDebugScenario) => void = undefined;

  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();

  build() {
    SettingsRadioItemRow({
      rowTitle: this.label,
      selected: this.focus.currentMockScenario === this.scenario,
      isDark: this.isDark,
      enabledState: this.enabledState,
      onSelect: (): void => {
        if (this.onSelect !== undefined) {
          this.onSelect(this.scenario);
        }
      }
    })
  }
}

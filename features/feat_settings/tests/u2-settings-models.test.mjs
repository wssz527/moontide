import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const sdkHome = process.env.DEVECO_SDK_HOME ?? '/Applications/DevEco-Studio.app/Contents/sdk';
const typescript = createRequire(import.meta.url)(join(
  sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
));
const featRoot = new URL('../', import.meta.url);
const settingsRoot = new URL('../src/main/ets/', import.meta.url);
const networkRoot = new URL('../../../commons/core_network/src/main/ets/', import.meta.url);
const storageEndpointsUrl = new URL('../../../commons/core_storage/src/main/ets/config/AppEndpoints.ets', import.meta.url);

const virtualModules = {
  '@kimi/core_design': 'export {};',
  '@kit.ArkTS': [
    'export const JSON = globalThis.JSON;',
    'export const url = { URL: { parseURL: (raw) => new globalThis.URL(raw) } };'
  ].join('\n'),
  '@kit.AbilityKit': [
    'export const bundleManager = {',
    '  BundleFlag: { GET_BUNDLE_INFO_WITH_APPLICATION: 1 },',
    '  getBundleInfoForSelfSync() { throw new Error("stub"); }',
    '};'
  ].join('\n'),
  '@kit.NetworkKit': [
    'export const http = {',
    '  RequestMethod: { GET: "GET", POST: "POST" },',
    '  HttpDataType: { STRING: 0 },',
    '  ResponseCode: { OK: 200 },',
    '  createHttp() {',
    '    return {',
    '      async request(url, options) {',
    '        if (typeof globalThis.__mockHttpRequest === "function") {',
    '          return await globalThis.__mockHttpRequest(url, options);',
    '        }',
    '        throw new Error("Unexpected HTTP request in unit test: " + url);',
    '      },',
    '      destroy() {}',
    '    };',
    '  }',
    '};'
  ].join('\n')
};

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === '@kimi/core_network') {
      const settingsModelsHref = new URL('models/SettingsAndCatalogModels.ets', networkRoot).href;
      const domainLabelsHref = new URL('models/DomainLabels.ets', networkRoot).href;
      return {
        url: `data:text/javascript,${encodeURIComponent(
          `export * from ${JSON.stringify(settingsModelsHref)};\nexport * from ${JSON.stringify(domainLabelsHref)};`
        )}`,
        shortCircuit: true
      };
    }
    if (specifier === '@kimi/core_storage') {
      return { url: storageEndpointsUrl.href, shortCircuit: true };
    }
    if (Object.prototype.hasOwnProperty.call(virtualModules, specifier)) {
      return { url: `data:text/javascript,${encodeURIComponent(virtualModules[specifier])}`, shortCircuit: true };
    }
    if ((context.parentURL?.startsWith(settingsRoot.href) || context.parentURL?.startsWith(networkRoot.href)) &&
      specifier.startsWith('.')) {
      const url = new URL(`${specifier}.ets`, context.parentURL);
      if (existsSync(url)) {
        return { url: url.href, shortCircuit: true };
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, _context, nextLoad) {
    if ((url.startsWith(settingsRoot.href) || url.startsWith(networkRoot.href) || url === storageEndpointsUrl.href) &&
      url.endsWith('.ets')) {
      const source = typescript.transpileModule(readFileSync(new URL(url), 'utf8'), {
        fileName: fileURLToPath(url).replace(/\.ets$/, '.ts'),
        compilerOptions: {
          module: typescript.ModuleKind.ESNext,
          target: typescript.ScriptTarget.ES2022,
          experimentalDecorators: true
        }
      }).outputText;
      return { format: 'module', source, shortCircuit: true };
    }
    return nextLoad(url, _context);
  }
});

const { resolveThinkingSpec } = await import(new URL('models/SettingsAndCatalogModels.ets', networkRoot));
const {
  isEndpointEnabled,
  isFeedbackApiEnabled,
  resolveEffectiveUpdateManifestUrl
} = await import(storageEndpointsUrl);
const {
  anchorToSubpage,
  cloneMcpConfigWithEnabled,
  dataSourceModeLabel,
  mcpEnabled,
  nextSshHostId,
  parseSettingsSubpageId,
  parseThinkingEffortChoice,
  permissionModeLabel,
  relayRegionHost,
  relayRegionLabel,
  settingsSubpageRoute,
  settingsSubpageTitle,
  thinkingEffortLabel
} = await import(new URL('models/SettingsUiTypes.ets', settingsRoot));
const {
  buildDefaultModelGroups,
  buildSecondaryModelGroups,
  buildThinkingConfigPatch,
  buildThinkingEffortOptions,
  doesRawThinkingConfirmTarget,
  extractSecondaryModelPool,
  isModelInSecondaryPool,
  resolveThinkingDisplayState,
  resolveThinkingWriteTarget
} = await import(new URL('models/ModelSelectionHelpers.ets', settingsRoot));
const {
  normalizedUpdateUrl,
  readInstalledAppVersion
} = await import(new URL('models/AppUpdate.ets', settingsRoot));
const {
  buildDiagnosticLines,
  buildFeedbackReportText,
  buildFeedbackSubmitPayload,
  buildSanitizedDiagnosticSummary,
  DIAGNOSTIC_EXCLUDED_ITEMS,
  DIAGNOSTIC_INCLUDED_ITEMS,
  FEEDBACK_APP_NAME,
  FEEDBACK_CATEGORIES,
  FEEDBACK_MAX_CHARS,
  submitFeedbackToEndpoint
} = await import(new URL('models/FeedbackSupport.ets', settingsRoot));
const {
  buildSettingsScopeKey,
  getCachedSettingsScope,
  invalidateCachedSettingsScope,
  setPendingSshHostDraft,
  takePendingSshHostDraft,
  updateCachedSettingsScope
} = await import(new URL('models/SettingsSubpageSessionCache.ets', settingsRoot));

function readSettingsSource(relativePath) {
  return readFileSync(new URL(relativePath, featRoot), 'utf8');
}

function listAllEtsFiles(dirPath) {
  const results = [];
  for (const entry of readdirSync(dirPath)) {
    const full = join(dirPath, entry);
    const stat = statSync(full);
    if (stat.isDirectory()) {
      results.push(...listAllEtsFiles(full));
    } else if (entry.endsWith('.ets')) {
      results.push(full);
    }
  }
  return results;
}

function makeConfig(overrides = {}) {
  return {
    providers: {},
    defaultPlanMode: false,
    autoSessionTitle: true,
    hooks: [],
    extraSkillDirs: [],
    experimental: {},
    experimentalNotifyUser: true,
    experimentalPromptPrediction: false,
    experimentalTower: false,
    experimentalToolSelect: false,
    thinkingEnabled: false,
    thinkingEffort: 'off',
    secondaryDefaultModel: '',
    secondaryModelsRawJson: '{}',
    telemetry: true,
    disableFeedbackSurvey: false,
    ...overrides
  };
}

function makeModel(overrides = {}) {
  return {
    provider: 'kimi',
    model: 'kimi-k3.1-pro',
    displayName: 'Kimi K3.1 Pro',
    maxContextSize: 262144,
    capabilities: ['thinking'],
    supportEfforts: ['low', 'medium', 'high', 'xhigh', 'max'],
    defaultEffort: 'high',
    ...overrides
  };
}

function makeDiagnosticInput(overrides = {}) {
  return {
    versionName: '1.0.5',
    versionCode: 1000500,
    sdkApiVersion: 26,
    formFactorLabel: '单栏手机',
    breakpointLabel: 'sm × lg',
    modeLabel: '公网中转',
    serverVersion: '2.4.0',
    connectionHealth: 'online',
    colorModeLabel: '月之亮面',
    fontScaleLabel: '标准',
    ...overrides
  };
}

test('thinkingEffortLabel and parseThinkingEffortChoice preserve medium/xhigh/on without collapsing', () => {
  assert.equal(thinkingEffortLabel('off'), '关');
  assert.equal(thinkingEffortLabel('on'), '开启');
  assert.equal(thinkingEffortLabel('low'), '低');
  assert.equal(thinkingEffortLabel('medium'), '中');
  assert.equal(thinkingEffortLabel('high'), '高');
  assert.equal(thinkingEffortLabel('xhigh'), '超高');
  assert.equal(thinkingEffortLabel('max'), '最大');

  assert.equal(parseThinkingEffortChoice('medium'), 'medium');
  assert.equal(parseThinkingEffortChoice('xhigh'), 'xhigh');
  assert.equal(parseThinkingEffortChoice('on'), 'on');
  assert.equal(parseThinkingEffortChoice('ultra'), undefined);
  assert.equal(parseThinkingEffortChoice(''), undefined);

  assert.equal(settingsSubpageTitle('default_model'), '默认模型');
  assert.equal(settingsSubpageTitle('secondary_model'), '子代理默认模型');
});

test('ThinkingSpec options and write target follow P1 resolver without parallel rules', () => {
  const fullSpec = resolveThinkingSpec(makeModel());
  assert.deepEqual(buildThinkingEffortOptions(fullSpec), [
    { value: 'off', label: '关' },
    { value: 'low', label: '低' },
    { value: 'medium', label: '中' },
    { value: 'high', label: '高' },
    { value: 'xhigh', label: '超高' },
    { value: 'max', label: '最大' }
  ]);
  assert.equal(resolveThinkingWriteTarget('on', fullSpec), 'high');
  assert.equal(resolveThinkingWriteTarget('medium', fullSpec), 'medium');

  const toggleSpec = resolveThinkingSpec(makeModel({ supportEfforts: [], defaultEffort: undefined }));
  assert.deepEqual(buildThinkingEffortOptions(toggleSpec), [
    { value: 'off', label: '关' },
    { value: 'on', label: '开启' }
  ]);
  assert.equal(resolveThinkingWriteTarget('on', toggleSpec), 'on');
  assert.deepEqual(buildThinkingConfigPatch('xhigh'), {
    thinking: { enabled: true, effort: 'xhigh' },
    thinkingEnabled: true,
    thinkingEffort: 'xhigh'
  });
  assert.deepEqual(buildThinkingConfigPatch('off'), {
    thinking: { enabled: false },
    thinkingEnabled: false,
    thinkingEffort: 'off'
  });
});

test('doesRawThinkingConfirmTarget strictly checks raw thinking object and never accepts missing or ambiguous on', () => {
  const concreteSpec = resolveThinkingSpec(makeModel());
  const toggleSpec = resolveThinkingSpec(makeModel({ supportEfforts: [], defaultEffort: undefined }));

  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: undefined }), 'off', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: {} }), 'off', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'off' } }), 'off', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: false } }), 'off', concreteSpec), true);

  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true } }), 'high', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'on' } }), 'high', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'high' } }), 'medium', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: false, effort: 'medium' } }), 'medium', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'medium' } }), 'medium', concreteSpec), true);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'xhigh' } }), 'xhigh', concreteSpec), true);

  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true } }), 'on', toggleSpec), true);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true } }), 'on', concreteSpec), false);
  assert.equal(doesRawThinkingConfirmTarget(makeConfig({ thinking: { enabled: true, effort: 'high' } }), 'on', toggleSpec), false);

  const missingDisplay = resolveThinkingDisplayState(makeConfig({ thinking: undefined }), concreteSpec);
  assert.equal(missingDisplay.selectedValue, '');
  assert.equal(missingDisplay.isConfigured, false);

  const ambiguousOnDisplay = resolveThinkingDisplayState(makeConfig({ thinking: { enabled: true } }), concreteSpec);
  assert.equal(ambiguousOnDisplay.selectedValue, '');
  assert.match(ambiguousOnDisplay.badgeLabel, /未指定档位/);
});

test('buildDefaultModelGroups pins favorites and expands only favorites and active provider by default', () => {
  const models = [
    makeModel({ provider: 'anthropic', model: 'claude-4', displayName: 'Claude 4' }),
    makeModel({ provider: 'kimi', model: 'kimi-k3.1-pro', displayName: 'Kimi K3.1 Pro' }),
    makeModel({ provider: 'openai', model: 'gpt-5', displayName: 'GPT-5' })
  ];
  const groups = buildDefaultModelGroups(models, 'kimi-k3.1-pro', ['gpt-5']);
  assert.deepEqual(groups.map((g) => [g.key, g.initiallyExpanded]), [
    ['favorites', true],
    ['provider:anthropic', false],
    ['provider:kimi', true],
    ['provider:openai', false]
  ]);
  assert.deepEqual(groups[0].items.map((i) => i.key), ['gpt-5']);
  assert.equal(groups[2].items[0].selected, true);
});

test('secondary model groups restrict strictly to secondaryModel.models pool with no clear option', () => {
  const models = [
    makeModel({ provider: 'kimi', model: 'kimi-k3.1-pro', displayName: 'Kimi K3.1 Pro' }),
    makeModel({ provider: 'openai', model: 'gpt-5-mini', displayName: 'GPT-5 Mini' }),
    makeModel({ provider: 'anthropic', model: 'outside-pool', displayName: 'Outside Pool' })
  ];
  const cfg = makeConfig({
    secondaryModel: {
      defaultModel: 'kimi-k3.1-pro',
      models: {
        'kimi-k3.1-pro': '代码推理默认池',
        'gpt-5-mini': '轻量检索池',
        'custom/alias': '自定义子代理'
      }
    },
    secondaryDefaultModel: 'kimi-k3.1-pro'
  });
  const pool = extractSecondaryModelPool(cfg);
  assert.equal(isModelInSecondaryPool(pool, 'kimi-k3.1-pro'), true);
  assert.equal(isModelInSecondaryPool(pool, 'outside-pool'), false);
  assert.equal(isModelInSecondaryPool(pool, ''), false);

  const groups = buildSecondaryModelGroups(models, pool, 'kimi-k3.1-pro', ['gpt-5-mini']);
  const allKeys = groups.flatMap((g) => g.items.map((i) => i.key));
  assert.equal(allKeys.includes('outside-pool'), false);
  assert.equal(allKeys.includes(''), false);
  assert.deepEqual(groups.map((g) => [g.key, g.initiallyExpanded]), [
    ['favorites', true],
    ['provider:kimi', true],
    ['provider:openai', false],
    ['provider:custom', false]
  ]);
  assert.match(groups[1].items[0].subtitle, /代码推理默认池/);

  const emptyGroups = buildSecondaryModelGroups(models, {}, '', []);
  assert.deepEqual(emptyGroups, []);
});

test('D2: brand compliance, update manifest URL validation/gating, and zero forbidden copy', () => {
  assert.equal(normalizedUpdateUrl('https://updates.example.com/manifest.json'), 'https://updates.example.com/manifest.json');
  assert.equal(normalizedUpdateUrl('http://192.168.1.2:8080/update.json'), 'http://192.168.1.2:8080/update.json');
  assert.equal(normalizedUpdateUrl('https://user:pass@updates.example.com/manifest.json'), '');
  assert.equal(normalizedUpdateUrl('javascript:alert(1)'), '');
  assert.equal(normalizedUpdateUrl('https://updates.example.com/a b.json'), '');
  assert.equal(normalizedUpdateUrl(''), '');

  assert.equal(isEndpointEnabled(''), false);
  assert.equal(isEndpointEnabled('http://insecure.example.com/api'), false);
  assert.equal(isEndpointEnabled('https://secure.example.com/api'), true);
  assert.equal(resolveEffectiveUpdateManifestUrl('https://custom.example.com/update.json'), '');

  const fallbackVersion = readInstalledAppVersion();
  assert.equal(fallbackVersion.versionName, '1.0.0');
  assert.equal(fallbackVersion.iconResource, undefined);

  const aboutSource = readSettingsSource('src/main/ets/components/subpages/AboutSubpage.ets');
  assert.match(aboutSource, /Text\('月引'\)/);
  assert.match(aboutSource, /独立开发的第三方 HarmonyOS 客户端，与 Kimi \/ 月之暗面（Moonshot AI）无隶属关系/);
  assert.match(aboutSource, /iconResource/);
  assert.match(aboutSource, /resolveEffectiveUpdateManifestUrl/);
  assert.doesNotMatch(aboutSource, /遥测|telemetry|disableFeedbackSurvey/);

  const allEtsFiles = listAllEtsFiles(fileURLToPath(settingsRoot));
  const forbiddenPatterns = [
    /内测群/,
    /QQ\s*群/,
    /微信号/,
    /实况窗/,
    /光感材质/,
    /材质档位/,
    /Kimi Remote/i,
    /kimi-remote/i,
    /@kimi\.com/i
  ];
  for (const filePath of allEtsFiles) {
    const content = readFileSync(filePath, 'utf8');
    for (const pattern of forbiddenPatterns) {
      assert.doesNotMatch(content, pattern, `${filePath} should not match ${pattern}`);
    }
  }
});

test('D4: FeedbackSupport builds sanitized reports, payloads, and respects endpoint gating', async () => {
  assert.equal(FEEDBACK_APP_NAME, '月引');
  assert.equal(FEEDBACK_MAX_CHARS, 800);
  assert.equal(FEEDBACK_CATEGORIES.length, 5);
  assert.ok(DIAGNOSTIC_INCLUDED_ITEMS.length >= 4);
  assert.ok(DIAGNOSTIC_EXCLUDED_ITEMS.some((item) => item.includes('对话正文')));
  assert.ok(DIAGNOSTIC_EXCLUDED_ITEMS.some((item) => item.includes('Cookie')));

  const baseInput = makeDiagnosticInput();
  const baseLines = buildDiagnosticLines(baseInput);
  assert.equal(baseLines.length, 6);
  assert.equal(baseLines.some((line) => line.startsWith('错误摘要：')), false);

  const errorLines = buildDiagnosticLines(makeDiagnosticInput({ errorSummary: ' 504 timeout ' }));
  assert.equal(errorLines.length, 7);
  assert.equal(errorLines[6], '错误摘要：504 timeout');

  const summary = buildSanitizedDiagnosticSummary(baseInput);
  assert.match(summary, /月引脱敏诊断报告/);
  assert.match(summary, /1\.0\.5 \(1000500\)/);
  assert.match(summary, /HarmonyOS API 26/);

  const reportWithDiag = buildFeedbackReportText('折叠屏适配', '  展开态标题间距略紧  ', true, baseInput);
  assert.match(reportWithDiag, /【月引问题反馈与诊断报告】/);
  assert.match(reportWithDiag, /展开态标题间距略紧/);
  assert.match(reportWithDiag, /脱敏诊断信息/);

  const reportWithoutDiag = buildFeedbackReportText('其他', '   ', false, baseInput);
  assert.match(reportWithoutDiag, /（未填写详细描述）/);
  assert.doesNotMatch(reportWithoutDiag, /脱敏诊断信息/);

  const payloadWithDiag = buildFeedbackSubmitPayload('界面与排版', '  字号偏小 ', true, baseInput, '2026-11-29T00:00:00.000Z');
  assert.equal(payloadWithDiag.appName, '月引');
  assert.equal(payloadWithDiag.description, '字号偏小');
  assert.equal(payloadWithDiag.createdAt, '2026-11-29T00:00:00.000Z');
  assert.ok(typeof payloadWithDiag.diagnostics === 'string' && payloadWithDiag.diagnostics.includes('月引脱敏诊断报告'));

  const payloadNoDiag = buildFeedbackSubmitPayload('其他', '测试', false, baseInput, '2026-11-29T00:00:00.000Z');
  assert.equal(payloadNoDiag.diagnostics, undefined);

  assert.equal(isFeedbackApiEnabled(), false);

  let httpCalls = 0;
  globalThis.__mockHttpRequest = async () => {
    httpCalls += 1;
    return { responseCode: 200, result: JSON.stringify({ ok: true, ticketId: 'FB-2026' }) };
  };
  try {
    const gatedEmpty = await submitFeedbackToEndpoint('', payloadWithDiag);
    assert.equal(gatedEmpty.ok, false);
    assert.equal(httpCalls, 0);

    const gatedHttp = await submitFeedbackToEndpoint('http://feedback.example.com/v1', payloadWithDiag);
    assert.equal(gatedHttp.ok, false);
    assert.equal(httpCalls, 0);

    const submitted = await submitFeedbackToEndpoint('https://feedback.example.com/v1', payloadWithDiag);
    assert.deepEqual(submitted, { ok: true, ticketId: 'FB-2026' });
    assert.equal(httpCalls, 1);
  } finally {
    delete globalThis.__mockHttpRequest;
  }

  const feedbackSubpage = readSettingsSource('src/main/ets/components/subpages/FeedbackSubpage.ets');
  assert.match(feedbackSubpage, /isFeedbackApiEnabled\(\)/);
});

test('D5: flattened phone preferences include 3-line font preview, notification permission, S-05 layout, and no optical/liveview UI', () => {
  const prefsSource = readSettingsSource('src/main/ets/components/SettingsPhonePreferencesSections.ets');
  assert.match(prefsSource, /groupTitle:\s*'外观与阅读'/);
  assert.match(prefsSource, /groupTitle:\s*'对话习惯'/);
  assert.match(prefsSource, /用户消息：/);
  assert.match(prefsSource, /回复正文：/);
  assert.match(prefsSource, /侧栏标题：/);
  assert.match(prefsSource, /notificationManager/);
  assert.match(prefsSource, /系统通知权限/);
  assert.doesNotMatch(prefsSource, /materialTier|LiveView|liveView|实况窗|光感/);

  const rowsSource = readSettingsSource('src/main/ets/components/common/SettingsNativeRows.ets');
  assert.match(rowsSource, /maxWidth:\s*'48%'/);
  assert.match(rowsSource, /minWidth:\s*88/);
  assert.match(rowsSource, /scaleFontSize/);
  assert.match(rowsSource, /scaleLineHeight/);
  assert.match(rowsSource, /scaleChromeFontSize/);
  assert.match(rowsSource, /export struct SettingsModalBackHeader/);
});

test('D6: deprecated subpages deleted, MCP fold card defaults collapsed and toggle-only, appearance/extensions anchors fall back to home', () => {
  const removedFiles = [
    'src/main/ets/components/subpages/LabsSubpage.ets',
    'src/main/ets/components/subpages/PluginsSubpage.ets',
    'src/main/ets/components/subpages/ExtensionsSubpage.ets',
    'src/main/ets/components/subpages/ExtensionsSubpageRows.ets',
    'src/main/ets/components/subpages/AppearanceSubpage.ets'
  ];
  for (const rel of removedFiles) {
    assert.equal(existsSync(new URL(rel, featRoot)), false, `${rel} must be deleted`);
  }

  const mcpSource = readSettingsSource('src/main/ets/components/SettingsMcpFoldCard.ets');
  assert.match(mcpSource, /@Local private expanded: boolean = false;/);
  assert.match(mcpSource, /listMcpServers/);
  assert.match(mcpSource, /updateMcpServer/);
  assert.match(mcpSource, /这台电脑还没有配置 MCP 服务，可在电脑端添加/);
  assert.match(mcpSource, /插件、Hooks 等扩展请在电脑端 Kimi Code 中管理/);
  assert.doesNotMatch(
    mcpSource,
    /createMcpServer|deleteMcpServer|inspectMcpServers|testMcpServer|beginMcpAuth|listCapabilities|listPlugins/
  );

  assert.equal(anchorToSubpage('appearance'), undefined);
  assert.equal(anchorToSubpage('extensions'), undefined);
  assert.equal(anchorToSubpage('account'), 'account');
  assert.equal(anchorToSubpage('models'), 'defaults');
  assert.equal(anchorToSubpage('devices'), 'devices');

  for (const config of [
    { transport: 'stdio', command: 'npx', args: ['-y', 'mcp-fs'], enabled: true, runtimeId: 'runner',
      enabledTools: [], disabledTools: ['write'], envKeys: ['EXAMPLE'] },
    { transport: 'http', url: 'https://mcp.example.test', enabled: true, enabledTools: ['read'],
      disabledTools: [], headerKeys: ['X-Example'] }
  ]) {
    assert.equal(mcpEnabled(config), true);
    const changed = cloneMcpConfigWithEnabled(config, false);
    assert.equal(mcpEnabled(changed), false);
    assert.deepEqual(JSON.parse(JSON.stringify(changed)), { ...config, enabled: false });
  }
  assert.match(mcpSource, /ds\.setMcpServerEnabled\(row\.name, enabled, ''\)/);
});

test('D7: AccountQuotaSubpage reuses QuotaUsageCard and trims redundant region/host/remote cards', () => {
  const accountSource = readSettingsSource('src/main/ets/components/subpages/AccountQuotaSubpage.ets');
  assert.match(accountSource, /import\s*\{[\s\S]*QuotaUsageCard[\s\S]*\}\s*from\s*'@kimi\/core_design'/);
  assert.match(accountSource, /QuotaUsageCard\(\{/);
  assert.match(accountSource, /groupTitle:\s*'个人信息'/);
  assert.match(accountSource, /Text\('套餐额度与钱包'\)/);
  assert.match(accountSource, /groupTitle:\s*'账号列表'/);
  assert.doesNotMatch(accountSource, /code-rc\.kimi\.com|code-rc\.kimi\.ai/);
  assert.doesNotMatch(accountSource, /groupTitle:\s*'远程连接'/);
});

test('D8, S-06, A-04: secondary_model kept, duplicate device hall removed, session scope cache and SSH draft transfer work', () => {
  const defaultsSource = readSettingsSource('src/main/ets/components/subpages/NewSessionDefaultsSubpage.ets');
  assert.match(defaultsSource, /this\.openSubpage\('secondary_model'\)/);
  assert.match(defaultsSource, /this\.openSubpage\('providers'\)/);
  assert.match(defaultsSource, /getCachedSettingsScope/);
  assert.match(defaultsSource, /updateCachedSettingsScope/);

  const devicesSource = readSettingsSource('src/main/ets/components/subpages/DevicesSshSubpage.ets');
  assert.doesNotMatch(devicesSource, /设备大厅/);
  assert.match(devicesSource, /this\.openSubpage\('ssh_host_editor'\)/);
  assert.match(devicesSource, /this\.openSubpage\('archived_sessions'\)/);
  assert.match(devicesSource, /this\.openSubpage\('cleanup_sessions'\)/);

  const centerSource = readSettingsSource('src/main/ets/components/SettingsCenterPanel.ets');
  assert.match(centerSource, /computerGroupTitle\(\)/);
  assert.match(centerSource, /maxLines\(1\)/);
  assert.match(centerSource, /TextOverflow\.Ellipsis/);

  const scopeKey = buildSettingsScopeKey({
    mode: 'live_relay',
    region: 'mainland-cn',
    accountId: 'acc-1',
    deviceId: 'dev-mac',
    hostId: ''
  });
  assert.equal(scopeKey, 'live_relay|mainland-cn|acc-1|dev-mac|');
  invalidateCachedSettingsScope(scopeKey);
  assert.equal(getCachedSettingsScope(scopeKey), undefined);

  const modelList = [makeModel()];
  const cfg = makeConfig({ defaultPlanMode: true });
  updateCachedSettingsScope(scopeKey, modelList, cfg);
  updateCachedSettingsScope(scopeKey, undefined, undefined, [{ id: 'kimi', name: 'Kimi' }]);
  const cached = getCachedSettingsScope(scopeKey);
  assert.ok(cached !== undefined);
  assert.equal(cached.models?.length, 1);
  assert.equal(cached.config?.defaultPlanMode, true);
  assert.equal(cached.providers?.length, 1);

  cached.updatedAt = Date.now() - (11 * 60 * 1000);
  assert.equal(getCachedSettingsScope(scopeKey), undefined);

  const sampleHost = { id: 'gpu-1', label: 'GPU Box', host: '10.0.0.8', port: 22, username: 'dev' };
  setPendingSshHostDraft(sampleHost, ['gpu-1', 'cpu-2']);
  const firstTake = takePendingSshHostDraft();
  assert.equal(firstTake.host?.id, 'gpu-1');
  assert.deepEqual(firstTake.existingIds, ['gpu-1', 'cpu-2']);
  const secondTake = takePendingSshHostDraft();
  assert.equal(secondTake.host, undefined);
  assert.deepEqual(secondTake.existingIds, []);
});

test('D13: standard Navigation modal stack, solid NavDestination, zero SheetType.CENTER/bindSheet, and 15 route_map entries in sync', () => {
  const centerSource = readSettingsSource('src/main/ets/components/SettingsCenterPanel.ets');
  assert.match(centerSource, /private readonly modalNavStack: NavPathStack = new NavPathStack\(\);/);
  assert.match(centerSource, /Navigation\(this\.modalNavStack\)/);
  assert.match(centerSource, /NavDestination\(\)/);
  assert.match(centerSource, /SettingsModalBackHeader\(\{/);
  assert.match(centerSource, /export function popActiveSettingsModalSubpage\(\): boolean/);
  assert.match(centerSource, /this\.modalNavStack\.size\(\)/);
  assert.match(centerSource, /this\.modalNavStack\.pop\(true\)/);

  const allEtsFiles = listAllEtsFiles(fileURLToPath(settingsRoot));
  for (const filePath of allEtsFiles) {
    const content = readFileSync(filePath, 'utf8');
    assert.doesNotMatch(content, /SheetType\.CENTER/, `${filePath} must not use SheetType.CENTER`);
    assert.doesNotMatch(content, /\.bindSheet\(/, `${filePath} must not use .bindSheet(`);
  }

  const expectedSubpageIds = [
    'account',
    'about',
    'feedback',
    'user_agreement',
    'privacy_policy',
    'developer',
    'defaults',
    'default_model',
    'secondary_model',
    'providers',
    'devices',
    'ssh_host_editor',
    'archived_sessions',
    'cleanup_sessions'
  ];

  for (const id of expectedSubpageIds) {
    assert.equal(parseSettingsSubpageId(id), id);
    assert.ok(settingsSubpageTitle(id).length > 0);
    assert.equal(settingsSubpageRoute(id), `feat_settings/${id}`);
  }
  assert.equal(parseSettingsSubpageId('appearance'), undefined);
  assert.equal(parseSettingsSubpageId('extensions'), undefined);
  assert.equal(parseSettingsSubpageId('labs'), undefined);
  assert.equal(parseSettingsSubpageId('plugins'), undefined);

  const routeMap = JSON.parse(readSettingsSource('src/main/resources/base/profile/route_map.json'));
  assert.equal(routeMap.routerMap.length, 15);
  const routeNames = routeMap.routerMap.map((entry) => entry.name);
  assert.deepEqual(routeNames, ['feat_settings/center', ...expectedSubpageIds.map((id) => `feat_settings/${id}`)]);

  for (const entry of routeMap.routerMap) {
    const pageUrl = new URL(entry.pageSourceFile, featRoot);
    assert.equal(existsSync(pageUrl), true, `Missing route page ${entry.pageSourceFile}`);
    const pageSource = readFileSync(pageUrl, 'utf8');
    assert.match(
      pageSource,
      new RegExp(`export\\s+function\\s+${entry.buildFunction}\\b`),
      `${entry.pageSourceFile} must export ${entry.buildFunction}`
    );
  }
});

test('P2: formatQuotaResetHint formats local day/month/year timestamps and falls back safely', async () => {
  const quotaCardUrl = new URL('../../../commons/core_design/src/main/ets/components/QuotaUsageCard.ets', import.meta.url);
  const designIndexUrl = new URL('../../../commons/core_design/Index.ets', import.meta.url);
  const quotaSource = readFileSync(quotaCardUrl, 'utf8');
  const designIndexSource = readFileSync(designIndexUrl, 'utf8');
  const accountSource = readSettingsSource('src/main/ets/components/subpages/AccountQuotaSubpage.ets');

  assert.match(designIndexSource, /\bformatQuotaResetHint\b/);
  assert.match(accountSource, /\bformatQuotaResetHint\b/);
  assert.match(quotaSource, /Text\(formatQuotaResetHint\(this\.resetHint\)\)/);

  const componentMarker = quotaSource.indexOf('@ComponentV2');
  assert.ok(componentMarker > 0, 'QuotaUsageCard.ets should declare helper functions before @ComponentV2');
  const helpersOnly = quotaSource
    .slice(0, componentMarker)
    .replace(/^import[\s\S]*?;\s*$/gm, '');
  const transpiled = typescript.transpileModule(helpersOnly, {
    fileName: 'QuotaUsageHelpers.ts',
    compilerOptions: {
      module: typescript.ModuleKind.ESNext,
      target: typescript.ScriptTarget.ES2022
    }
  }).outputText;
  const { formatQuotaResetHint } = await import(`data:text/javascript,${encodeURIComponent(transpiled)}`);

  const now = new Date(2026, 11, 2, 13, 5, 0).getTime();
  const todayIso = new Date(2026, 11, 2, 18, 9, 0).toISOString();
  const tomorrowIso = new Date(2026, 11, 3, 7, 30, 0).toISOString();
  const sameYearIso = new Date(2026, 11, 9, 21, 4, 0).toISOString();
  const nextYearIso = new Date(2027, 0, 5, 8, 15, 0).toISOString();
  const yearEveNow = new Date(2026, 11, 31, 23, 30, 0).getTime();
  const newYearTomorrowIso = new Date(2027, 0, 1, 1, 5, 0).toISOString();

  assert.equal(formatQuotaResetHint(todayIso, now), '今天 18:09 重置');
  assert.equal(formatQuotaResetHint(tomorrowIso, now), '明天 07:30 重置');
  assert.equal(formatQuotaResetHint(sameYearIso, now), '12月9日 21:04 重置');
  assert.equal(formatQuotaResetHint(nextYearIso, now), '2027年1月5日 08:15 重置');
  assert.equal(formatQuotaResetHint(newYearTomorrowIso, yearEveNow), '明天 01:05 重置');
  assert.equal(formatQuotaResetHint('   ', now), '');
  assert.equal(formatQuotaResetHint('invalid-date', now), '重置 invalid-date');
  assert.equal(formatQuotaResetHint('今天 18:09 重置', now), '今天 18:09 重置');
});

test('Wave 3B: SettingsUiTypes re-exports canonical domain labels, shared helpers, and single-source subpage/route hosts', () => {
  assert.equal(permissionModeLabel('manual'), '始终询问');
  assert.equal(permissionModeLabel('yolo'), '必要时询问');
  assert.equal(permissionModeLabel('auto'), '完全自动');
  assert.equal(permissionModeLabel('custom'), 'custom');
  assert.equal(permissionModeLabel(''), '始终询问');

  assert.equal(thinkingEffortLabel('custom-effort'), 'custom-effort');
  assert.equal(thinkingEffortLabel(''), '默认');

  assert.equal(relayRegionHost('mainland-cn'), 'code-rc.kimi.com');
  assert.equal(relayRegionHost('global'), 'code-rc.kimi.ai');
  assert.equal(relayRegionLabel('mainland-cn'), '国内');
  assert.equal(relayRegionLabel('global'), '海外');

  assert.equal(dataSourceModeLabel('live_relay'), '公网中转');
  assert.equal(dataSourceModeLabel('live_local'), '局域网直连');
  assert.equal(dataSourceModeLabel('mock_demo'), '示例演示');

  assert.equal(nextSshHostId('GPU Box', []), 'ssh-gpu-box');
  assert.equal(nextSshHostId('GPU Box', ['ssh-gpu-box', 'ssh-gpu-box-2']), 'ssh-gpu-box-3');

  const uiTypesSource = readSettingsSource('src/main/ets/models/SettingsUiTypes.ets');
  assert.match(uiTypesSource, /export\s*\{[\s\S]*permissionModeLabel[\s\S]*thinkingEffortLabel[\s\S]*\}\s*from\s*'@kimi\/core_network'/);
  assert.doesNotMatch(uiTypesSource, /export\s+function\s+(permissionModeLabel|thinkingEffortLabel|relayRegionHost|relayRegionLabel)\b/);

  const sessionMaintSource = readSettingsSource('src/main/ets/components/subpages/SessionMaintenanceSubpage.ets');
  assert.doesNotMatch(sessionMaintSource, /captureRemoteSource\(\s*\)/);

  const lifecycleSource = readSettingsSource('src/main/ets/components/common/SettingsSubpageLifecycle.ets');
  assert.match(lifecycleSource, /captureRemoteSource\(undefined,\s*''\)/);

  const centerRouteSource = readSettingsSource('src/main/ets/pages/SettingsCenterRoutePage.ets');
  const aboutRouteSource = readSettingsSource('src/main/ets/pages/SettingsAboutRoutePage.ets');
  const subpagesRouteSource = readSettingsSource('src/main/ets/pages/SettingsSubpagesRoutePage.ets');
  for (const src of [centerRouteSource, aboutRouteSource, subpagesRouteSource]) {
    assert.match(src, /SettingsRouteScaffold/);
    assert.doesNotMatch(src, /HdsNavDestination/);
  }
});

hooks.deregister();

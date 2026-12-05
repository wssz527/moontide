import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire, registerHooks } from 'node:module';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const sdkHome = process.env.DEVECO_SDK_HOME ??
  (existsSync('/Volumes/External/Applications/DevEco-Studio.app/Contents/sdk')
    ? '/Volumes/External/Applications/DevEco-Studio.app/Contents/sdk'
    : '/Applications/DevEco-Studio.app/Contents/sdk');
const typescript = createRequire(import.meta.url)(join(
  sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'
));
const sourceRoot = new URL('../src/main/ets/', import.meta.url);
const docsRoot = new URL('../../../DOCS/samples/', import.meta.url);

const harmonyModules = {
  '@kit.ArkTS': 'export const JSON = globalThis.JSON; export const util = {}; export const url = { URL: { parseURL: (value) => new URL(value) } };',
  '@kit.ArkUI': 'export const AppStorageV2 = { connect: (_t, _k, init) => init() }; export const PersistenceV2 = { connect: (_t, _k, init) => init(), save: () => {} };',
  '@kit.BasicServicesKit': 'export const deviceInfo = { sdkApiVersion: 26 };',
  '@kit.RemoteCommunicationKit': 'export const rcp = {};',
  '@kit.NetworkKit': 'export const webSocket = {};',
  '@kit.PerformanceAnalysisKit': 'export const hilog = { info() {}, warn() {}, error() {}, debug() {} };'
};

function stripArkUiDecorators(source) {
  return source
    .replace(/@ObservedV2\b/g, '')
    .replace(/@Trace\b/g, '');
}

const hooks = registerHooks({
  resolve(specifier, context, nextResolve) {
    if (Object.hasOwn(harmonyModules, specifier)) {
      return { url: `harmony-mock:${specifier}`, shortCircuit: true };
    }
    if (specifier.startsWith('.') && context.parentURL?.startsWith('file:')) {
      for (const candidate of [`${specifier}.ets`, `${specifier}/index.ets`]) {
        const target = new URL(candidate, context.parentURL);
        if (existsSync(target)) {
          return { url: target.href, shortCircuit: true };
        }
      }
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if (url.startsWith('harmony-mock:')) {
      return { format: 'module', source: harmonyModules[url.slice('harmony-mock:'.length)], shortCircuit: true };
    }
    if (url.endsWith('.ets')) {
      const raw = stripArkUiDecorators(readFileSync(fileURLToPath(url), 'utf8'));
      const result = typescript.transpileModule(raw, {
        fileName: fileURLToPath(url),
        compilerOptions: {
          module: typescript.ModuleKind.ESNext,
          target: typescript.ScriptTarget.ES2022
        }
      });
      return { format: 'module', source: result.outputText, shortCircuit: true };
    }
    return nextLoad(url, context);
  }
});

const authMappers = await import(new URL('datasource/LiveAuthAndWorkspaceMappers.ets', sourceRoot));
const convMappers = await import(new URL('datasource/LiveConversationMappers.ets', sourceRoot));
const ctxMappers = await import(new URL('datasource/LiveContextMappers.ets', sourceRoot));
const wsDecoder = await import(new URL('transport/LiveWsDecoder.ets', sourceRoot));
const models = await import(new URL('models/index.ets', sourceRoot));

const openApiDoc = JSON.parse(readFileSync(new URL('desktop-openapi.json', docsRoot), 'utf8'));
const asyncApiDoc = JSON.parse(readFileSync(new URL('desktop-asyncapi.json', docsRoot), 'utf8'));

function createRng(seed) {
  let state = seed >>> 0;
  return () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return state / 0x100000000;
  };
}

function resolveRef(root, ref) {
  if (typeof ref !== 'string' || !ref.startsWith('#/')) {
    return undefined;
  }
  return ref.slice(2).split('/').reduce((acc, part) => (acc && typeof acc === 'object' ? acc[part] : undefined), root);
}

function deref(root, schema, depth = 0) {
  if (!schema || typeof schema !== 'object' || depth > 12) {
    return {};
  }
  if (schema.$ref) {
    const resolved = resolveRef(root, schema.$ref);
    if (resolved) {
      return deref(root, resolved, depth + 1);
    }
  }
  if (Array.isArray(schema.allOf)) {
    const merged = { type: 'object', properties: {}, required: [] };
    for (const part of schema.allOf) {
      const resolved = deref(root, part, depth + 1);
      if (resolved.properties) {
        Object.assign(merged.properties, resolved.properties);
      }
      if (Array.isArray(resolved.required)) {
        merged.required.push(...resolved.required);
      }
      if (resolved.type && !merged.type) {
        merged.type = resolved.type;
      }
    }
    return merged;
  }
  return schema;
}

function expandBranches(root, schema, depth = 0) {
  const s = deref(root, schema, depth);
  if (Array.isArray(s.oneOf) && s.oneOf.length > 0) {
    return s.oneOf.flatMap((branch) => expandBranches(root, branch, depth + 1));
  }
  if (Array.isArray(s.anyOf) && s.anyOf.length > 0) {
    return s.anyOf.flatMap((branch) => expandBranches(root, branch, depth + 1));
  }
  return [s];
}

function isTimestampKey(key) {
  return /(?:^|_)(?:at|time|timestamp|ts|reset|expires)(?:_|$)|At$|Time$|Timestamp$/i.test(key);
}

function sampleString(schema, key, mode) {
  if (schema.const !== undefined) {
    return schema.const;
  }
  if (Array.isArray(schema.enum) && schema.enum.length > 0) {
    if (mode === 'unknown_enums' && key !== 'type' && key !== 'kind') {
      return '__future_unknown_enum_v99__';
    }
    return schema.enum[0];
  }
  if (mode === 'empty_arrays' && key !== 'type' && key !== 'kind') {
    return '';
  }
  if (isTimestampKey(key) || schema.format === 'date-time') {
    if (mode === 'epoch_ms_timestamps') {
      return 1735689600000;
    }
    if (mode === 'type_drift_hostile') {
      return 'not-a-valid-date';
    }
    return '2026-12-05T02:00:00.000Z';
  }
  if (key === 'workspace_id') {
    return 'wd_demo_0123456789ab';
  }
  if (key.includes('url') || key.includes('uri')) {
    return 'https://example.invalid/test';
  }
  if (key.includes('path') || key === 'cwd' || key === 'home') {
    return '/Users/dev/project/src/index.ets';
  }
  return `sample_${key || 'str'}`;
}

function generateValue(root, rawSchema, mode, key = '', depth = 0, rng = () => 0.5) {
  if (depth > 8) {
    return null;
  }
  const s = deref(root, rawSchema, depth);

  if (Array.isArray(s.oneOf) && s.oneOf.length > 0) {
    const idx = mode === 'minimal' ? 0 : Math.min(s.oneOf.length - 1, Math.floor(rng() * s.oneOf.length));
    return generateValue(root, s.oneOf[idx], mode, key, depth + 1, rng);
  }
  if (Array.isArray(s.anyOf) && s.anyOf.length > 0) {
    const nonNull = s.anyOf.filter((b) => deref(root, b, depth + 1).type !== 'null');
    if (mode === 'null_optional' && nonNull.length < s.anyOf.length) {
      return null;
    }
    const pool = nonNull.length > 0 ? nonNull : s.anyOf;
    return generateValue(root, pool[0], mode, key, depth + 1, rng);
  }

  let primaryType = s.type;
  if (Array.isArray(primaryType)) {
    if (mode === 'null_optional' && primaryType.includes('null')) {
      return null;
    }
    primaryType = primaryType.find((t) => t !== 'null') ?? 'string';
  }
  if (!primaryType) {
    if (s.properties || s.additionalProperties) {
      primaryType = 'object';
    } else if (s.items) {
      primaryType = 'array';
    } else if (s.const !== undefined) {
      return s.const;
    } else if (Array.isArray(s.enum) && s.enum.length > 0) {
      return mode === 'unknown_enums' && key !== 'type' ? '__future_unknown_enum__' : s.enum[0];
    } else {
      return mode === 'null_optional' ? null : {};
    }
  }

  if (mode === 'type_drift_hostile' && depth > 0 && key !== 'type' && key !== 'kind' && key !== 'code') {
    const drift = Math.floor(rng() * 5);
    if (drift === 0) return null;
    if (drift === 1) return primaryType === 'string' ? 12345 : '12345';
    if (drift === 2) return primaryType === 'array' ? { notAnArray: true } : [];
    if (drift === 3) return primaryType === 'boolean' ? 'yes' : false;
  }

  switch (primaryType) {
    case 'null':
      return null;
    case 'boolean':
      return mode === 'minimal' ? false : true;
    case 'integer':
    case 'number':
      if (s.const !== undefined) return s.const;
      if (isTimestampKey(key)) {
        return mode === 'epoch_ms_timestamps' ? '2026-12-05T02:00:00Z' : 1735689600000;
      }
      if (mode === 'empty_arrays') return 0;
      return typeof s.minimum === 'number' ? s.minimum : 42;
    case 'string':
      return sampleString(s, key, mode);
    case 'array': {
      if (mode === 'empty_arrays' || mode === 'minimal') {
        return [];
      }
      const itemSchema = s.items ?? { type: 'string' };
      const count = mode === 'full' ? 2 : 1;
      const out = [];
      for (let i = 0; i < count; i++) {
        out.push(generateValue(root, itemSchema, mode, `${key}_item`, depth + 1, rng));
      }
      return out;
    }
    case 'object': {
      const obj = {};
      const props = s.properties ?? {};
      const required = new Set(Array.isArray(s.required) ? s.required : []);
      for (const [propKey, propSchema] of Object.entries(props)) {
        const isReq = required.has(propKey) || propKey === 'type' || propKey === 'kind';
        if (mode === 'minimal' && !isReq) {
          continue;
        }
        if (mode === 'null_optional' && !isReq) {
          obj[propKey] = null;
          continue;
        }
        obj[propKey] = generateValue(root, propSchema, mode, propKey, depth + 1, rng);
      }
      if (s.additionalProperties && typeof s.additionalProperties === 'object' && mode !== 'minimal') {
        obj.extra_map_key = generateValue(root, s.additionalProperties, mode, 'extra_map_key', depth + 1, rng);
      }
      if (mode === 'extra_unknown_fields') {
        obj.__unknown_future_flag = true;
        obj.__unknown_future_nested = { version: 99, items: [null, 'x', 1] };
      }
      return obj;
    }
    default:
      return null;
  }
}

function assertNoInvalidNumbers(value, contextLabel, seen = new Set()) {
  if (typeof value === 'number') {
    assert.ok(Number.isFinite(value), `Non-finite number (${value}) in ${contextLabel}`);
    return;
  }
  if (!value || typeof value !== 'object') {
    return;
  }
  if (seen.has(value)) {
    return;
  }
  seen.add(value);
  if (Array.isArray(value)) {
    for (let i = 0; i < value.length; i++) {
      assertNoInvalidNumbers(value[i], `${contextLabel}[${i}]`, seen);
    }
    return;
  }
  if (value instanceof Map) {
    for (const [k, v] of value.entries()) {
      assertNoInvalidNumbers(v, `${contextLabel}.get(${String(k)})`, seen);
    }
    return;
  }
  for (const [k, v] of Object.entries(value)) {
    assertNoInvalidNumbers(v, `${contextLabel}.${k}`, seen);
  }
}

const FUZZ_MODES = [
  'minimal',
  'full',
  'null_optional',
  'empty_arrays',
  'unknown_enums',
  'epoch_ms_timestamps',
  'extra_unknown_fields',
  'type_drift_hostile'
];

const CLIENT_ONLY_ASYNCAPI_MESSAGES = new Set([
  'subscribe',
  'unsubscribe',
  'task_watch',
  'task_unwatch',
  'task_stop',
  'task_background',
  'pong'
]);

const KNOWN_PERMISSION_MODES = new Set(['manual', 'auto', 'yolo']);
const KNOWN_TURN_STATUSES = new Set(['running', 'ended']);
const KNOWN_TURN_KINDS = new Set(['agent', 'system']);
const KNOWN_AGENT_STATUSES = new Set(['idle', 'running', 'ended']);
const KNOWN_GIT_STATUSES = new Set(['clean', 'modified', 'added', 'deleted', 'renamed', 'untracked', 'ignored', 'conflicted']);

test('AsyncAPI 28-message contract fuzz: every message branch x 8 adversarial variants decodes cleanly with zero NaN/crash', () => {
  const messages = asyncApiDoc.components?.messages ?? {};
  const messageNames = Object.keys(messages);
  assert.equal(messageNames.length, 28, 'Expected all 28 AsyncAPI message definitions');

  const rng = createRng(0x5eed2026);
  let totalDecodedFrames = 0;
  let totalServerVariants = 0;

  for (const name of messageNames) {
    const msg = messages[name];
    const branches = expandBranches(asyncApiDoc, msg.payload);
    assert.ok(branches.length >= 1, `AsyncAPI message ${name} must have at least one schema branch`);

    for (let bIdx = 0; bIdx < branches.length; bIdx++) {
      const branch = branches[bIdx];
      for (const mode of FUZZ_MODES) {
        const sample = generateValue(asyncApiDoc, branch, mode, name, 0, rng);
        const rawJson = JSON.stringify(sample);
        const decoded = wsDecoder.decodeWsServerFrame(rawJson);

        if (CLIENT_ONLY_ASYNCAPI_MESSAGES.has(name)) {
          assert.equal(decoded, undefined, `Client-only WS message ${name} must not decode as server frame`);
          continue;
        }

        totalServerVariants++;
        if (decoded !== undefined) {
          totalDecodedFrames++;
          assert.equal(typeof decoded.type, 'string', `${name}#${bIdx}/${mode} missing string type`);
          assertNoInvalidNumbers(decoded, `ws:${name}#${bIdx}/${mode}`);
        } else {
          // Only hostile/empty variants or intentionally unsupported future frame types may drop to undefined
          assert.ok(
            mode === 'type_drift_hostile' || mode === 'empty_arrays' || mode === 'unknown_enums' ||
              mode === 'null_optional' || mode === 'minimal',
            `Expected valid server frame ${name}#${bIdx} in mode=${mode} to decode, got undefined for ${rawJson.slice(0, 200)}`
          );
        }
      }
    }
  }

  assert.ok(totalServerVariants >= 200, `Expected >= 200 server frame fuzz variants, ran ${totalServerVariants}`);
  assert.ok(totalDecodedFrames >= 120, `Expected >= 120 decoded server frames, got ${totalDecodedFrames}`);
});

test('AsyncAPI client frames encode cleanly in both v2 and legacy wire formats', () => {
  const clientFrames = [
    { type: 'subscribe', requestId: 'req-1', sessionId: 'sess-1', agentIds: ['main', 'sub-1'] },
    { type: 'unsubscribe', requestId: 'req-2', sessionId: 'sess-1', agentIds: ['main'] },
    { type: 'task.watch', requestId: 'req-3', sessionId: 'sess-1', agentId: 'main', taskId: 'task-1', sinceOffset: 0, tailBytes: 4096 },
    { type: 'task.unwatch', requestId: 'req-4', sessionId: 'sess-1', agentId: 'main', taskId: 'task-1' },
    { type: 'task.stop', requestId: 'req-5', sessionId: 'sess-1', agentId: 'main', taskId: 'task-1' },
    { type: 'task.background', requestId: 'req-6', sessionId: 'sess-1', agentId: 'main', taskId: 'task-1' },
    { type: 'pong' }
  ];
  for (const frame of clientFrames) {
    for (const legacy of [false, true]) {
      const encoded = wsDecoder.encodeWsClientFrame(frame, legacy);
      assert.equal(typeof encoded, 'string');
      const parsed = JSON.parse(encoded);
      assert.equal(typeof parsed.type, 'string');
    }
  }
});

test('LiveWsDecoder survives 100 hostile malformed/truncated/non-object WS payloads', () => {
  const hostilePayloads = [
    '',
    '   ',
    '{',
    'null',
    'true',
    '123',
    '[]',
    '"just a string"',
    '{}',
    '{"type": null}',
    '{"type": 42}',
    '{"type": "interaction", "interaction": null}',
    '{"type": "turns", "turns": "not-array"}',
    '{"type": "item.started", "item": null}',
    '{"type": "item.delta", "delta": null, "field": 123}',
    '{"type": "item.updated", "set": "bad"}',
    '{"type": "task", "task": null}',
    '{"type": "task.list", "tasks": 99}',
    '{"type": "task.output", "offset": "NaN", "text": null}',
    '{"type": "context", "context_tokens": "NaN", "max_context_tokens": "Infinity"}',
    '{"type": "goal", "goal": {"budget": {"limit": "NaN", "used": "bad"}}}',
    '{"type": "todo", "items": [null, 1, {"status": "unknown_status"}]}',
    '{"type": "session", "change": "updated", "session": null}',
    '{"type": "response", "code": "not-number", "msg": 99}',
    '{"type": "future.unknown.frame.v99", "payload": {"x": 1}}'
  ];
  const rng = createRng(0xbadf00d);
  for (let i = 0; i < 75; i++) {
    const pick = hostilePayloads[i % hostilePayloads.length];
    const cut = Math.max(0, Math.floor(rng() * pick.length));
    hostilePayloads.push(pick.slice(0, cut));
  }
  for (const raw of hostilePayloads) {
    const decoded = wsDecoder.decodeWsServerFrame(raw);
    if (decoded !== undefined) {
      assertNoInvalidNumbers(decoded, `hostile-ws:${raw.slice(0, 40)}`);
    }
  }
});

test('OpenAPI 101-path contract fuzz: all active REST decoders survive every schema branch x 8 adversarial variants', () => {
  const paths = openApiDoc.paths ?? {};
  assert.equal(Object.keys(paths).length, 101, 'Expected 101 OpenAPI paths in desktop-openapi.json');

  const endpointDecoders = [
    ['get', '/api/v1/meta', (data) => {
      const meta = authMappers.decodeServerMeta(data);
      const caps = new models.ServerCapabilities();
      authMappers.applyServerMetaToCapabilities(caps, meta);
      return { meta, caps };
    }],
    ['get', '/api/v1/oauth/usage', (data) => authMappers.decodeOAuthUsageResult(data)],
    ['get', '/api/v1/oauth/userinfo', (data) => authMappers.decodeOAuthUserInfoResult(data)],
    ['get', '/api/v1/config', (data) => convMappers.decodeGlobalConfigSnapshot(data)],
    ['get', '/api/v1/models', (data) => convMappers.decodeListField(data, 'items', convMappers.decodeModelAliasItem)],
    ['get', '/api/v1/providers', (data) => convMappers.decodeListField(data, 'items', convMappers.decodeProviderItem)],
    ['get', '/api/v1/catalog/providers', (data) => convMappers.decodeListField(data, 'items', convMappers.decodeCatalogProviderItem)],
    ['get', '/api/v1/sessions', (data) => authMappers.decodeSessionListResponse(data)],
    ['get', '/api/v1/sessions/{session_id}', (data) => ({
      summary: authMappers.decodeSessionSummary(data),
      runtime: convMappers.mergeAgentProfile(data, new models.AgentRuntimeState())
    })],
    ['post', '/api/v1/sessions:archive', (data) => authMappers.decodeBatchSessionActionResult(data)],
    ['post', '/api/v1/sessions:restore', (data) => authMappers.decodeBatchSessionActionResult(data)],
    ['get', '/api/v1/sessions/{session_id}/warnings', (data) => convMappers.decodeConfigWarnings(Array.isArray(data?.warnings) ? data.warnings : [])],
    ['get', '/api/v1/hosts', (data) => convMappers.decodeListField(data, 'hosts', authMappers.decodeSshHostItem)],
    ['get', '/api/v1/hosts:ssh-hosts', (data) => authMappers.decodeLocalSshConfigResponse(data)],
    ['post', '/api/v1/hosts:test', (data) => authMappers.decodeSshHostTestResult(data)],
    ['get', '/api/v1/sessions/{session_id}/skills', (data) => convMappers.decodeListField(data, 'skills', convMappers.decodeSkillItem)],
    ['post', '/api/v1/search', (data) => authMappers.decodeGlobalSearchResponse(data)],
    ['get', '/api/v1/sessions/{session_id}/interactions', (data) => convMappers.decodeListField(data, 'interactions', (item) => convMappers.decodeInteractionState(item, 'sess-1'))],
    ['post', '/api/v1/sessions/{session_id}/interactions/{interaction_id}', (data) => convMappers.decodeInteractionRespondResult(data)],
    ['get', '/api/v1/sessions/{session_id}/prompts', (data) => convMappers.decodeSessionPromptsSnapshot(data)],
    ['get', '/api/v1/remote-control', (data) => authMappers.decodeRemoteControlTunnelStatus(data)],
    ['get', '/api/v1/remote-control/devices', (data) => convMappers.decodeListField(data, 'devices', authMappers.decodeRcDevice)],
    ['get', '/api/v1/workspaces', (data) => convMappers.decodeListField(data, 'items', authMappers.decodeWorkspaceItem)],
    ['get', '/api/v1/fs:browse', (data) => authMappers.decodeHostBrowseResult(data)],
    ['get', '/api/v1/fs:home', (data) => authMappers.decodeHostHomeResult(data)],
    ['post', '/api/v1/files', (data) => authMappers.decodeUploadedFileMeta(data)],
    ['post', '/api/v1/workspace/fs:list', (data) => authMappers.decodeFsListResponse(data)],
    ['post', '/api/v1/workspace/fs:search', (data) => authMappers.decodeFsSearchResponse(data)],
    ['get', '/api/v1/mcp/servers', (data) => convMappers.decodeListField(data, 'servers', convMappers.decodeMcpServerEntry)],
    ['get', '/api/v1/sessions/{session_id}/file-history/changes', (data) => authMappers.decodeTurnFileHistoryChanges(data)],
    ['get', '/api/v1/sessions/{session_id}/file-history/content', (data) => authMappers.decodeTurnFileHistoryContent(data)],
    ['get', '/api/v1/sessions/{session_id}/agents/{agent_id}/turns', (data) => convMappers.decodeAgentTurnsPage(data)]
  ];

  const rng = createRng(0x2026cafe);
  let totalInvocations = 0;

  for (const [method, endpointPath, decode] of endpointDecoders) {
    const op = paths[endpointPath]?.[method];
    assert.ok(op, `OpenAPI spec missing ${method.toUpperCase()} ${endpointPath}`);
    const responseSchema = op.responses?.['200']?.content?.['application/json']?.schema;
    assert.ok(responseSchema, `OpenAPI spec missing 200 JSON schema for ${method.toUpperCase()} ${endpointPath}`);

    const envelopeBranches = expandBranches(openApiDoc, responseSchema);
    for (let bIdx = 0; bIdx < envelopeBranches.length; bIdx++) {
      const branch = deref(openApiDoc, envelopeBranches[bIdx]);
      const payloadSchema = branch.properties?.data ?? branch;
      const payloadBranches = expandBranches(openApiDoc, payloadSchema);
      for (let pIdx = 0; pIdx < payloadBranches.length; pIdx++) {
        for (const mode of FUZZ_MODES) {
          const sample = generateValue(openApiDoc, payloadBranches[pIdx], mode, endpointPath, 0, rng);
          const decoded = decode(sample);
          totalInvocations++;
          assertNoInvalidNumbers(decoded, `rest:${method.toUpperCase()} ${endpointPath}#${bIdx}.${pIdx}/${mode}`);
        }
      }
    }
  }

  assert.ok(totalInvocations >= 400, `Expected >= 400 OpenAPI schema fuzz runs, executed ${totalInvocations}`);
});

test('Auxiliary and legacy REST decoders survive null, primitive, empty, unknown-enum, and timestamp drift payloads', () => {
  const hostileInputs = [
    undefined,
    null,
    '',
    0,
    NaN,
    true,
    [],
    {},
    { status: '__future__', mode: '__future__', kind: '__future__', created_at: 'invalid', updated_at: 1735689600000 },
    { items: [null, 1, {}, { id: 'x', size: 'NaN', tokens: 'Infinity' }], total: 'bad', has_more: 'yes' },
    { files: [{ path: 'a.ts', status: 'FUTURE_STATUS', additions: 'NaN', deletions: -1 }], branch: null },
    { turns: [{ id: 't1', status: 'FUTURE', kind: 'FUTURE', items: [null, { kind: 'future_item', text: 123 }] }] }
  ];

  const auxDecoders = [
    ['decodeRelayUserProfile', (x) => authMappers.decodeRelayUserProfile(x)],
    ['decodeFsReadResponse', (x) => authMappers.decodeFsReadResponse(x)],
    ['decodeFsGrepResponse', (x) => authMappers.decodeFsGrepResponse(x)],
    ['decodeGitStatusResponse', (x) => authMappers.decodeGitStatusResponse(x)],
    ['decodeFileDiffResponse', (x) => authMappers.decodeFileDiffResponse(x)],
    ['decodeCapabilityInstallProgress', (x) => authMappers.decodeCapabilityInstallProgress(x)],
    ['decodeContextSummary', (x) => ctxMappers.decodeContextSummary(x)],
    ['decodeContextItemsPage', (x) => ctxMappers.decodeContextItemsPage(x)],
    ['decodeContextItemDetail', (x) => ctxMappers.decodeContextItemDetail(x)],
    ['decodeLegacyTranscriptPage', (x) => convMappers.decodeLegacyTranscriptPage(x)],
    ['decodeLegacyTranscriptTasks', (x) => convMappers.decodeLegacyTranscriptTasks(x, 'sess-1')],
    ['decodeModelSwitchConfirmConfig', (x) => convMappers.decodeModelSwitchConfirmConfig(x)],
    ['decodeProviderRefreshResult', (x) => convMappers.decodeProviderRefreshResult(x)],
    ['decodeSetDefaultModelResult', (x) => convMappers.decodeSetDefaultModelResult(x)],
    ['decodeActivateSkillResult', (x) => convMappers.decodeActivateSkillResult(x, 'fallback-skill')],
    ['decodeTurnItemState', (x) => convMappers.decodeTurnItemState(x)],
    ['decodeConversationTurnState', (x) => convMappers.decodeConversationTurnState(x)],
    ['decodeTaskState', (x) => convMappers.decodeTaskState(x, 'sess-1', 'main')],
    ['decodeGoalState', (x) => convMappers.decodeGoalState(x)]
  ];

  for (const [name, fn] of auxDecoders) {
    for (let i = 0; i < hostileInputs.length; i++) {
      const out = fn(hostileInputs[i]);
      assertNoInvalidNumbers(out, `aux:${name}[${i}]`);
    }
  }

  // Enum normalizers must always clamp unknown values into closed legal domains
  const weirdEnums = ['', '   ', 'unknown', 'FUTURE_V99', 'AUTO', 'YOLO', 'compaction', 'running', 'interrupted', 'M', 'A', 'D', 'R', '??'];
  for (const raw of weirdEnums) {
    assert.ok(KNOWN_PERMISSION_MODES.has(convMappers.toPermissionMode(raw)), `Invalid permissionMode for ${raw}`);
    assert.ok(KNOWN_TURN_STATUSES.has(convMappers.toTurnStatus(raw)), `Invalid turnStatus for ${raw}`);
    assert.ok(KNOWN_TURN_KINDS.has(convMappers.toTurnKind(raw)), `Invalid turnKind for ${raw}`);
    assert.ok(KNOWN_AGENT_STATUSES.has(convMappers.toAgentLifecycleStatus(raw)), `Invalid agentStatus for ${raw}`);
    assert.ok(KNOWN_GIT_STATUSES.has(authMappers.toGitFileStatus(raw)), `Invalid gitFileStatus for ${raw}`);
  }
});

hooks.deregister();

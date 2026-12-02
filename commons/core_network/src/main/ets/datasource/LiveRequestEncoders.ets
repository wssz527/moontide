import {
  PromptContentPart,
  PromptMediaSource,
  SubmitPromptRequest
} from '../models/ConversationModels';
import {
  ApprovalDecisionRequest,
  QuestionAnswerRequest,
  QuestionAnswerValue
} from '../models/InteractionAndTaskModels';
import {
  CreateSessionRequest,
  GlobalSearchRequest,
  SaveSshHostRequest,
  SessionAgentConfigPatch,
  SessionListQuery,
  UpdateSessionProfileRequest
} from '../models/WorkspaceAndSessionModels';
import {
  FsGrepRequest,
  FsListRequest,
  FsReadRequest,
  FsSearchRequest,
  FsSuggestRequest
} from '../models/WorkspacePanelModels';
import {
  ConfigThinkingSetting,
  GlobalConfigPatch,
  McpServerConfig,
  McpServerLocator,
  ProviderModelSpec,
  ProviderSaveRequest
} from '../models/SettingsAndCatalogModels';
import { RemoteApiError, RemoteErrorCode } from '../models/ProtocolEnvelope';
import { asJsonMap, JsonList, JsonMap, JsonRaw, mergeJsonMaps, parseJsonMap, parseJsonRaw, stringifyJson } from '../transport/JsonCodec';
import { QueryPair } from '../transport/RouteBuilder';

export function buildSessionListQuery(query?: SessionListQuery): QueryPair[] {
  const pairs: QueryPair[] = [];
  if (query === undefined) {
    return pairs;
  }
  if (query.workspaceId !== undefined && query.workspaceId.length > 0) {
    pairs.push({ key: 'workspace_id', value: query.workspaceId });
  }
  if (query.workspaceIds !== undefined && query.workspaceIds.length > 0) {
    pairs.push({ key: 'workspace_ids', value: query.workspaceIds.join(',') });
  }
  if (query.archived !== undefined) {
    pairs.push({ key: 'archived', value: query.archived });
  }
  if (query.hasPrompt !== undefined) {
    pairs.push({ key: 'has_prompt', value: query.hasPrompt ? 'true' : 'false' });
  }
  if (query.busy !== undefined) {
    pairs.push({ key: 'busy', value: query.busy ? 'true' : 'false' });
  }
  if (query.activity !== undefined && query.activity.length > 0) {
    pairs.push({ key: 'activity', value: query.activity.join(',') });
  }
  if (query.updatedAfter !== undefined) {
    pairs.push({ key: 'updated_after', value: query.updatedAfter });
  }
  if (query.updatedBefore !== undefined) {
    pairs.push({ key: 'updated_before', value: query.updatedBefore });
  }
  if (query.sort !== undefined) {
    pairs.push({ key: 'sort', value: query.sort });
  }
  if (query.view !== undefined) {
    pairs.push({ key: 'view', value: query.view });
  }
  if (query.groupPageSize !== undefined) {
    pairs.push({ key: 'group_page_size', value: String(query.groupPageSize) });
  }
  if (query.includeGit === true) {
    pairs.push({ key: 'include', value: 'git' });
  }
  if (query.pageSize !== undefined) {
    pairs.push({ key: 'page_size', value: String(query.pageSize) });
  }
  if (query.pageToken !== undefined && query.pageToken.length > 0) {
    pairs.push({ key: 'page_token', value: query.pageToken });
  }
  if (query.page !== undefined) {
    pairs.push({ key: 'page', value: String(query.page) });
  }
  if (query.beforeId !== undefined) {
    pairs.push({ key: 'before_id', value: query.beforeId });
  }
  if (query.afterId !== undefined) {
    pairs.push({ key: 'after_id', value: query.afterId });
  }
  if (query.includeArchive !== undefined) {
    pairs.push({ key: 'include_archive', value: query.includeArchive ? 'true' : 'false' });
  }
  if (query.excludeEmpty !== undefined) {
    pairs.push({ key: 'exclude_empty', value: query.excludeEmpty ? 'true' : 'false' });
  }
  if (query.archivedOnly !== undefined) {
    pairs.push({ key: 'archived_only', value: query.archivedOnly ? 'true' : 'false' });
  }
  if (query.includeHosts === true) {
    pairs.push({ key: 'hosts', value: 'include' });
  }
  return pairs;
}

export function buildLegacySessionListQuery(query?: SessionListQuery): QueryPair[] {
  if (query === undefined) {
    return [];
  }
  const renamed: Map<string, string> = new Map<string, string>();
  renamed.set('workspace_id', 'workspace.id');
  renamed.set('archived', 'meta.archived');
  renamed.set('has_prompt', 'meta.has_prompt');
  renamed.set('group_page_size', 'group.page_size');
  const pairs: QueryPair[] = [];
  const modern: QueryPair[] = buildSessionListQuery(query);
  for (let i: number = 0; i < modern.length; i++) {
    const pair: QueryPair = modern[i];
    const key: string | undefined = renamed.get(pair.key);
    if (key !== undefined) {
      pairs.push({ key: key, value: pair.value });
    } else if (pair.key === 'workspace_ids') {
      const ids: string[] = query.workspaceIds ?? [];
      for (let j: number = 0; j < ids.length; j++) {
        pairs.push({ key: 'workspace.id', value: ids[j] });
      }
    } else if (pair.key === 'updated_after' || pair.key === 'updated_before') {
      const timestamp: number = /^\d+$/.test(pair.value) ? Number(pair.value) : Date.parse(pair.value);
      if (Number.isSafeInteger(timestamp) && timestamp >= 0) {
        pairs.push({ key: `meta.${pair.key}`, value: String(timestamp) });
      }
    } else if (pair.key === 'sort') {
      pairs.push({ key: 'sort', value: `meta.${pair.value}` });
    } else if (pair.key === 'activity') {
      const activity: string[] = pair.value.split(',');
      if (activity.indexOf('turn') >= 0) {
        activity.push('running', 'approval', 'question');
      }
      const supported: string[] = activity.filter((value: string): boolean => value !== 'turn' && value !== 'background');
      for (let j: number = 0; j < supported.length; j++) {
        pairs.push({ key: 'activity.status', value: supported[j] });
      }
    } else if (pair.key === 'view' || pair.key === 'include' || pair.key === 'page_size' ||
      pair.key === 'page_token' || pair.key === 'page') {
      pairs.push(pair);
    }
  }
  if (query.hasPrompt === undefined && query.excludeEmpty === true) {
    pairs.push({ key: 'meta.has_prompt', value: 'true' });
  }
  if (query.archived === undefined) {
    if (query.archivedOnly === true) {
      pairs.push({ key: 'meta.archived', value: 'true' });
    } else if (query.includeArchive !== undefined) {
      pairs.push({ key: 'meta.archived', value: query.includeArchive ? 'all' : 'false' });
    }
  }
  return pairs;
}

function encodeAgentConfigPatch(cfg: SessionAgentConfigPatch, profile?: string): JsonMap {
  const out: JsonMap = {};
  if (profile !== undefined && profile.length > 0) {
    out['profile'] = profile;
  }
  if (cfg.model !== undefined) {
    out['model'] = cfg.model;
  }
  if (cfg.thinking !== undefined) {
    out['thinking'] = cfg.thinking;
  }
  if (cfg.permissionMode !== undefined) {
    out['permission_mode'] = cfg.permissionMode;
  }
  if (cfg.planMode !== undefined) {
    out['plan_mode'] = cfg.planMode;
  }
  if (cfg.swarmMode !== undefined) {
    out['swarm_mode'] = cfg.swarmMode;
  }
  if (cfg.towerMode !== undefined) {
    out['tower_mode'] = cfg.towerMode;
  }
  if (cfg.towerBase !== undefined) {
    out['tower_base'] = cfg.towerBase;
  }
  if (cfg.goalObjective !== undefined) {
    out['goal_objective'] = cfg.goalObjective;
  }
  if (cfg.goalControl !== undefined) {
    out['goal_control'] = cfg.goalControl;
  }
  return out;
}

export function encodeCreateSessionRequest(req: CreateSessionRequest): string {
  const out: JsonMap = {};
  const trimmedTitle: string = req.title !== undefined ? req.title.trim() : '';
  if (trimmedTitle.length > 0) {
    out['title'] = trimmedTitle;
  }
  const trimmedCwd: string = req.cwd !== undefined ? req.cwd.trim() : '';
  if (trimmedCwd.length > 0) {
    out['cwd'] = trimmedCwd;
  }
  const trimmedWorkspaceId: string = req.workspaceId !== undefined ? req.workspaceId.trim() : '';
  if (trimmedWorkspaceId.length > 0) {
    out['workspace_id'] = trimmedWorkspaceId;
  }
  let metadataMap: JsonMap | undefined = undefined;
  if (req.metadataRawJson !== undefined && req.metadataRawJson.length > 0) {
    const parsed: JsonRaw = parseJsonRaw(req.metadataRawJson);
    if (parsed !== null && parsed !== undefined) {
      const mapped: JsonMap | undefined = asJsonMap(parsed);
      if (mapped !== undefined) {
        metadataMap = mapped;
      } else {
        out['metadata'] = parsed;
      }
    }
  }
  if (trimmedCwd.length > 0) {
    if (metadataMap === undefined && out['metadata'] === undefined) {
      metadataMap = { 'cwd': trimmedCwd };
    } else if (metadataMap !== undefined && metadataMap['cwd'] === undefined) {
      metadataMap['cwd'] = trimmedCwd;
    }
  }
  if (metadataMap !== undefined) {
    out['metadata'] = metadataMap;
  }
  if (req.agentConfig !== undefined) {
    out['agent_config'] = encodeAgentConfigPatch(req.agentConfig, req.agentConfig.profile);
  }
  if (req.environmentId !== undefined && req.environmentId.trim().length > 0) {
    out['environment_id'] = req.environmentId.trim();
  }
  if (req.environmentCwd !== undefined && req.environmentCwd.trim().length > 0) {
    out['environment_cwd'] = req.environmentCwd.trim();
  }
  return stringifyJson(out);
}

export function encodeUpdateSessionProfileRequest(req: UpdateSessionProfileRequest): string {
  const out: JsonMap = {};
  if (req.title !== undefined) {
    out['title'] = req.title;
  }
  if (req.metadataRawJson !== undefined && req.metadataRawJson.length > 0) {
    const parsed: JsonRaw = parseJsonRaw(req.metadataRawJson);
    if (parsed !== null && parsed !== undefined) {
      out['metadata'] = parsed;
    }
  }
  if (req.agentConfig !== undefined) {
    out['agent_config'] = encodeAgentConfigPatch(req.agentConfig);
  }
  return stringifyJson(out);
}

function encodePromptMediaSource(src: PromptMediaSource): JsonMap {
  const out: JsonMap = { 'kind': src.kind };
  if (src.kind === 'url') {
    out['url'] = src.url;
    if (src.id !== undefined) {
      out['id'] = src.id;
    }
  } else if (src.kind === 'base64') {
    out['media_type'] = src.mediaType;
    out['data'] = src.data;
  } else if (src.kind === 'file' || src.kind === 'session_media') {
    out['file_id'] = src.fileId;
  } else if (src.kind === 'path') {
    out['path'] = src.path;
  }
  return out;
}

function encodePromptContentParts(parts: PromptContentPart[]): JsonList {
  const out: JsonList = [];
  for (let i: number = 0; i < parts.length; i++) {
    const p: PromptContentPart = parts[i];
    if (p.type === 'text') {
      const tm: JsonMap = { 'type': 'text', 'text': p.text };
      out.push(tm);
    } else if (p.type === 'image' || p.type === 'video') {
      const m: JsonMap = {
        'type': p.type,
        'source': encodePromptMediaSource(p.source)
      };
      if (p.name !== undefined) {
        m['name'] = p.name;
      }
      out.push(m);
    } else if (p.type === 'file') {
      const m: JsonMap = { 'type': 'file' };
      if (p.fileId !== undefined && p.fileId.trim().length > 0) {
        m['file_id'] = p.fileId;
      }
      if (p.path !== undefined && p.path.trim().length > 0) {
        m['path'] = p.path;
      }
      if (p.name !== undefined) {
        m['name'] = p.name;
      }
      if (p.mediaType !== undefined) {
        m['media_type'] = p.mediaType;
      }
      if (p.size !== undefined) {
        m['size'] = p.size;
      }
      out.push(m);
    }
  }
  return out;
}

export function encodeSubmitPromptRequest(req: SubmitPromptRequest): string {
  const out: JsonMap = {
    'content': encodePromptContentParts(req.content)
  };
  if (req.agentId !== undefined && req.agentId.length > 0) {
    out['agent_id'] = req.agentId;
  }
  if (req.promptId !== undefined && req.promptId.length > 0) {
    out['prompt_id'] = req.promptId;
  }
  if (req.skills !== undefined && req.skills.length > 0) {
    const skillsList: JsonList = [];
    for (let i: number = 0; i < req.skills.length; i++) {
      const s = req.skills[i];
      const sm: JsonMap = { 'name': s.name };
      if (s.path !== undefined) {
        sm['path'] = s.path;
      }
      if (s.args !== undefined) {
        sm['args'] = s.args;
      }
      skillsList.push(sm);
    }
    out['skills'] = skillsList;
  }
  if (req.model !== undefined && req.model.trim().length > 0) {
    out['model'] = req.model.trim();
  }
  if (req.thinking !== undefined && req.thinking.trim().length > 0) {
    out['thinking'] = req.thinking.trim();
  }
  if (req.permissionMode !== undefined) {
    out['permission_mode'] = req.permissionMode;
  }
  if (req.planMode !== undefined) {
    out['plan_mode'] = req.planMode;
  }
  if (req.swarmMode !== undefined) {
    out['swarm_mode'] = req.swarmMode;
  }
  if (req.goalObjective !== undefined) {
    out['goal_objective'] = req.goalObjective;
  }
  if (req.goalControl !== undefined) {
    out['goal_control'] = req.goalControl;
  }
  if (req.disabledTools !== undefined && req.disabledTools.length > 0) {
    out['disabled_tools'] = req.disabledTools;
  }
  if (req.metadataRawJson !== undefined && req.metadataRawJson.length > 0) {
    const parsed: JsonRaw = parseJsonRaw(req.metadataRawJson);
    if (parsed !== null && parsed !== undefined) {
      out['metadata'] = parsed;
    }
  }
  return stringifyJson(out);
}

export function encodeApprovalDecisionRequest(req: ApprovalDecisionRequest): string {
  const out: JsonMap = {
    'kind': 'approval',
    'decision': req.decision
  };
  if (req.scope !== undefined) {
    out['scope'] = req.scope;
  }
  if (req.feedback !== undefined) {
    out['feedback'] = req.feedback;
  }
  if (req.selectedLabel !== undefined) {
    out['selected_label'] = req.selectedLabel;
  }
  return stringifyJson(out);
}

export function encodeQuestionAnswerRequest(req: QuestionAnswerRequest): string {
  const out: JsonMap = {
    'kind': 'question'
  };
  if (req.dismissed !== undefined) {
    out['dismissed'] = req.dismissed;
  }
  if (req.method !== undefined) {
    out['method'] = req.method;
  }
  if (req.answers !== undefined) {
    const encodedAnswers: JsonMap = {};
    const keys: string[] = Object.keys(req.answers);
    for (let i: number = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const v: QuestionAnswerValue = req.answers[k];
      if (v.kind === 'single') {
        const am: JsonMap = { 'kind': 'single', 'option_id': v.optionId };
        encodedAnswers[k] = am;
      } else if (v.kind === 'multi') {
        const am: JsonMap = { 'kind': 'multi', 'option_ids': v.optionIds };
        encodedAnswers[k] = am;
      } else if (v.kind === 'other') {
        const am: JsonMap = { 'kind': 'other', 'text': v.text };
        encodedAnswers[k] = am;
      } else if (v.kind === 'multi_with_other') {
        const am: JsonMap = {
          'kind': 'multi_with_other',
          'option_ids': v.optionIds,
          'other_text': v.otherText
        };
        encodedAnswers[k] = am;
      } else {
        const am: JsonMap = { 'kind': 'skipped' };
        encodedAnswers[k] = am;
      }
    }
    out['answers'] = encodedAnswers;
  }
  return stringifyJson(out);
}

export function encodeFsListRequest(req?: FsListRequest): string {
  const out: JsonMap = {};
  if (req !== undefined) {
    if (req.path !== undefined) {
      out['path'] = req.path;
    }
    if (req.depth !== undefined) {
      out['depth'] = req.depth;
    }
    if (req.limit !== undefined) {
      out['limit'] = req.limit;
    }
    if (req.showHidden !== undefined) {
      out['show_hidden'] = req.showHidden;
    }
    if (req.followGitignore !== undefined) {
      out['follow_gitignore'] = req.followGitignore;
    }
    if (req.excludeGlobs !== undefined) {
      out['exclude_globs'] = req.excludeGlobs;
    }
    if (req.allowIgnoredGlobs !== undefined) {
      out['allow_ignored_globs'] = req.allowIgnoredGlobs;
    }
    if (req.allowExternalSymlinks !== undefined) {
      out['allow_external_symlinks'] = req.allowExternalSymlinks;
    }
    if (req.sort !== undefined) {
      out['sort'] = req.sort;
    }
    if (req.includeGitStatus !== undefined) {
      out['include_git_status'] = req.includeGitStatus;
    }
  }
  return stringifyJson(out);
}

export function encodeFsReadRequest(req: FsReadRequest): string {
  const out: JsonMap = { 'path': req.path };
  if (req.offset !== undefined) {
    out['offset'] = req.offset;
  }
  if (req.length !== undefined) {
    out['length'] = req.length;
  }
  if (req.encoding !== undefined) {
    out['encoding'] = req.encoding;
  }
  if (req.allowExternalSymlinks !== undefined) {
    out['allow_external_symlinks'] = req.allowExternalSymlinks;
  }
  return stringifyJson(out);
}

export function encodeFsSearchRequest(req: FsSearchRequest, workspace?: string, showHidden?: boolean): string {
  const out: JsonMap = { 'query': req.query };
  if (workspace !== undefined) {
    out['workspace'] = workspace;
  }
  if (req.limit !== undefined) {
    out['limit'] = req.limit;
  }
  if (req.includeGlobs !== undefined) {
    out['include_globs'] = req.includeGlobs;
  }
  if (req.excludeGlobs !== undefined) {
    out['exclude_globs'] = req.excludeGlobs;
  }
  if (req.followGitignore !== undefined) {
    out['follow_gitignore'] = req.followGitignore;
  }
  if (showHidden !== undefined) {
    out['show_hidden'] = showHidden;
  }
  return stringifyJson(out);
}

export function encodeFsSuggestRequest(workspace: string, req: FsSuggestRequest): string {
  return encodeFsSearchRequest(req, workspace, req.showHidden);
}

export function encodeFsGrepRequest(req: FsGrepRequest): string {
  const out: JsonMap = { 'pattern': req.pattern };
  if (req.regex !== undefined) {
    out['regex'] = req.regex;
  }
  if (req.caseSensitive !== undefined) {
    out['case_sensitive'] = req.caseSensitive;
  }
  if (req.includeGlobs !== undefined) {
    out['include_globs'] = req.includeGlobs;
  }
  if (req.excludeGlobs !== undefined) {
    out['exclude_globs'] = req.excludeGlobs;
  }
  if (req.followGitignore !== undefined) {
    out['follow_gitignore'] = req.followGitignore;
  }
  if (req.maxFiles !== undefined) {
    out['max_files'] = req.maxFiles;
  }
  if (req.maxMatchesPerFile !== undefined) {
    out['max_matches_per_file'] = req.maxMatchesPerFile;
  }
  if (req.maxTotalMatches !== undefined) {
    out['max_total_matches'] = req.maxTotalMatches;
  }
  if (req.contextLines !== undefined) {
    out['context_lines'] = req.contextLines;
  }
  return stringifyJson(out);
}

export function encodeGlobalSearchRequest(req: GlobalSearchRequest): string {
  const out: JsonMap = { 'query': req.query };
  if (req.mode !== undefined) {
    out['mode'] = req.mode;
  }
  if (req.op !== undefined) {
    out['op'] = req.op;
  }
  if (req.container !== undefined) {
    const cm: JsonMap = {};
    if (req.container.sessionId !== undefined) {
      cm['session_id'] = req.container.sessionId;
    }
    if (req.container.agentId !== undefined) {
      cm['agent_id'] = req.container.agentId;
    }
    out['container'] = cm;
  }
  if (req.role !== undefined) {
    out['role'] = req.role;
  }
  if (req.startTime !== undefined) {
    out['start_time'] = req.startTime;
  }
  if (req.endTime !== undefined) {
    out['end_time'] = req.endTime;
  }
  if (req.sort !== undefined) {
    out['sort'] = req.sort;
  }
  const pageSize: number = req.pageSize ?? 50;
  out['page_size'] = Number.isFinite(pageSize) ? Math.max(1, Math.min(50, Math.floor(pageSize))) : 50;
  if (req.pageToken !== undefined) {
    out['page_token'] = req.pageToken;
  }
  return stringifyJson(out);
}

export function encodeThinkingConfigPatch(patch: GlobalConfigPatch): ConfigThinkingSetting | undefined {
  const enabled: boolean | undefined = patch.thinkingEnabled ?? patch.thinking?.enabled;
  const effort: string | undefined = patch.thinkingEffort ?? patch.thinking?.effort;
  if (enabled === false || effort === 'off') {
    return { enabled: false };
  }
  if (effort === 'low' || effort === 'medium' || effort === 'high' || effort === 'xhigh' ||
    effort === 'max' || effort === 'ultra') {
    return { enabled: true, effort: effort };
  }
  return enabled === true || effort === 'on' ? { enabled: true } : undefined;
}

export function encodeGlobalConfigPatch(patch: GlobalConfigPatch, existingSecondaryModelsRawJson?: string,
  includeSecondaryModels: boolean = true, secondaryDefaultKey: 'defaultModel' | 'default_model' = 'default_model'): string {
  const out: JsonMap = {};
  if (patch.providersRawJson !== undefined) {
    out['providers'] = parseJsonRaw(patch.providersRawJson);
  }
  if (patch.defaultProvider !== undefined) {
    out['default_provider'] = patch.defaultProvider;
  }
  if (patch.defaultModel !== undefined) {
    out['default_model'] = patch.defaultModel;
  }
  if (patch.modelsRawJson !== undefined) {
    out['models'] = parseJsonRaw(patch.modelsRawJson);
  }
  const thinking: ConfigThinkingSetting | undefined = encodeThinkingConfigPatch(patch);
  if (thinking !== undefined) {
    out['thinking'] = thinking;
  }
  if (patch.planMode !== undefined) {
    out['plan_mode'] = patch.planMode;
  }
  if (patch.yolo !== undefined) {
    out['yolo'] = patch.yolo;
  }
  if (patch.defaultPermissionMode !== undefined) {
    out['default_permission_mode'] = patch.defaultPermissionMode;
  }
  if (patch.defaultPlanMode !== undefined) {
    out['default_plan_mode'] = patch.defaultPlanMode;
  }
  if (patch.autoSessionTitle !== undefined) {
    out['auto_session_title'] = patch.autoSessionTitle;
  }
  if (patch.permissionRawJson !== undefined) {
    out['permission'] = parseJsonRaw(patch.permissionRawJson);
  }
  if (patch.hooks !== undefined) {
    const hList: JsonList = [];
    for (let i: number = 0; i < patch.hooks.length; i++) {
      const h = patch.hooks[i];
      const hm: JsonMap = {};
      if (h.event !== undefined) {
        hm['event'] = h.event;
      }
      if (h.matcher !== undefined) {
        hm['matcher'] = h.matcher;
      }
      if (h.command !== undefined) {
        hm['command'] = h.command;
      }
      if (h.timeoutMs !== undefined) {
        hm['timeout_ms'] = h.timeoutMs;
      }
      if (h.enabled !== undefined) {
        hm['enabled'] = h.enabled;
      }
      hList.push(hm);
    }
    out['hooks'] = hList;
  }
  if (patch.servicesRawJson !== undefined) {
    out['services'] = parseJsonRaw(patch.servicesRawJson);
  }
  if (patch.mergeAllAvailableSkills !== undefined) {
    out['merge_all_available_skills'] = patch.mergeAllAvailableSkills;
  }
  if (patch.extraSkillDirs !== undefined) {
    out['extra_skill_dirs'] = patch.extraSkillDirs;
  }
  if (patch.loopControlRawJson !== undefined) {
    out['loop_control'] = parseJsonRaw(patch.loopControlRawJson);
  }
  if (patch.backgroundRawJson !== undefined) {
    out['background'] = parseJsonRaw(patch.backgroundRawJson);
  }
  if (patch.subagentRawJson !== undefined) {
    out['subagent'] = parseJsonRaw(patch.subagentRawJson);
  }
  const secondaryDefault: string | undefined = patch.secondaryDefaultModel ?? patch.secondaryModel?.defaultModel;
  if (secondaryDefault !== undefined || patch.secondaryModelsRawJson !== undefined || patch.secondaryModel !== undefined) {
    const pool: JsonMap | undefined = parseJsonMap(existingSecondaryModelsRawJson ?? '');
    if (secondaryDefault === undefined || secondaryDefault.trim().length === 0 || secondaryDefault === '__proto__' ||
      pool === undefined || !Object.keys(pool).includes(secondaryDefault)) {
      throw new RemoteApiError({ message: '请从电脑的子代理模型池中选择默认模型。',
        bizCode: RemoteErrorCode.VALIDATION_FAILED, recoverable: false });
    }
    const secondary: JsonMap = {};
    secondary[secondaryDefaultKey] = secondaryDefault;
    if (includeSecondaryModels) {
      secondary['models'] = pool;
    }
    out['secondary_model'] = secondary;
  }
  if (patch.experimental !== undefined || patch.experimentalNotifyUser !== undefined ||
    patch.experimentalPromptPrediction !== undefined) {
    const experimental: JsonMap = mergeJsonMaps(asJsonMap(patch.experimental), undefined);
    if (patch.experimentalNotifyUser !== undefined) {
      experimental['notify_user'] = patch.experimentalNotifyUser;
    }
    if (patch.experimentalPromptPrediction !== undefined) {
      experimental['prompt_prediction'] = patch.experimentalPromptPrediction;
    }
    out['experimental'] = experimental;
  }
  if (patch.telemetry !== undefined) {
    out['telemetry'] = patch.telemetry;
  }
  if (patch.disableFeedbackSurvey !== undefined) {
    out['disable_feedback_survey'] = patch.disableFeedbackSurvey;
  }
  return stringifyJson(out);
}

export function encodeProviderSaveRequest(req: ProviderSaveRequest): string {
  const models: JsonList = [];
  for (let i: number = 0; i < req.models.length; i++) {
    const spec: ProviderModelSpec = req.models[i];
    const sm: JsonMap = {
      'model': spec.model,
      'max_context_size': spec.maxContextSize
    };
    if (spec.displayName !== undefined) {
      sm['display_name'] = spec.displayName;
    }
    if (spec.capabilities !== undefined) {
      sm['capabilities'] = spec.capabilities;
    }
    if (spec.supportEfforts !== undefined) {
      sm['support_efforts'] = spec.supportEfforts;
    }
    if (spec.defaultEffort !== undefined) {
      sm['default_effort'] = spec.defaultEffort;
    }
    models.push(sm);
  }
  const out: JsonMap = {
    'type': req.type,
    'models': models
  };
  if (req.id !== undefined) {
    out['id'] = req.id;
  }
  if (req.newId !== undefined) {
    out['new_id'] = req.newId;
  }
  if (req.apiKey !== undefined) {
    out['api_key'] = req.apiKey;
  }
  if (req.apiKeyEnv !== undefined) {
    out['api_key_env'] = req.apiKeyEnv;
  }
  if (req.baseUrl !== undefined) {
    out['base_url'] = req.baseUrl;
  }
  if (req.defaultModel !== undefined) {
    out['default_model'] = req.defaultModel;
  }
  return stringifyJson(out);
}

export function encodeMcpServerConfig(cfg: McpServerConfig, legacy: boolean = false): JsonMap {
  const out: JsonMap = { 'transport': cfg.transport };
  if (cfg.enabled !== undefined) {
    out['enabled'] = cfg.enabled;
  }
  if (cfg.deferred !== undefined) {
    out['deferred'] = cfg.deferred;
  }
  if (cfg.startupTimeoutMs !== undefined) {
    out[legacy ? 'startupTimeoutMs' : 'startup_timeout_ms'] = cfg.startupTimeoutMs;
  }
  if (cfg.toolTimeoutMs !== undefined) {
    out[legacy ? 'toolTimeoutMs' : 'tool_timeout_ms'] = cfg.toolTimeoutMs;
  }
  if (cfg.enabledTools !== undefined) {
    out[legacy ? 'enabledTools' : 'enabled_tools'] = cfg.enabledTools;
  }
  if (cfg.disabledTools !== undefined) {
    out[legacy ? 'disabledTools' : 'disabled_tools'] = cfg.disabledTools;
  }
  if (cfg.transport === 'stdio') {
    out['command'] = cfg.command;
    if (cfg.args !== undefined) {
      out['args'] = cfg.args;
    }
    if (cfg.env !== undefined) {
      out['env'] = cfg.env;
    }
    if (cfg.cwd !== undefined) {
      out['cwd'] = cfg.cwd;
    }
    if (cfg.executor !== undefined) {
      out['executor'] = cfg.executor;
    }
    if (legacy && cfg.runtimeId !== undefined) {
      out['runtime_id'] = cfg.runtimeId;
    }
    if (!legacy && cfg.environmentId !== undefined) {
      out['environment_id'] = cfg.environmentId;
    }
  } else {
    out['url'] = cfg.url;
    if (cfg.headers !== undefined) {
      out['headers'] = cfg.headers;
    }
    if (cfg.auth !== undefined) {
      out['auth'] = cfg.auth;
    }
    if (cfg.bearerTokenEnvVar !== undefined) {
      out[legacy ? 'bearerTokenEnvVar' : 'bearer_token_env_var'] = cfg.bearerTokenEnvVar;
    }
  }
  return out;
}

export function encodeMcpServerLocator(locator: McpServerLocator, legacy: boolean = false): JsonMap {
  if (locator.source === 'plugin') {
    if (legacy) {
      return { 'source': 'plugin', 'pluginId': locator.pluginId, 'serverName': locator.serverName };
    }
    return {
      'source': 'plugin',
      'plugin_id': locator.pluginId,
      'server_name': locator.serverName
    };
  }
  return {
    'source': 'global',
    'name': locator.name
  };
}

export function encodeSaveSshHostRequest(req: SaveSshHostRequest): string {
  const out: JsonMap = { 'host': req.host };
  if (req.name !== undefined) {
    out['name'] = req.name;
  }
  if (req.enabled !== undefined) {
    out['enabled'] = req.enabled;
  }
  if (req.identityFile !== undefined) {
    out['identity_file'] = req.identityFile;
  }
  if (req.remoteBin !== undefined) {
    out['remote_bin'] = req.remoteBin;
  }
  return stringifyJson(out);
}

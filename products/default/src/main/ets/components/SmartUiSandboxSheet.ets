import { pasteboard } from '@kit.BasicServicesKit';
import { webview } from '@kit.ArkWeb';
import { util } from '@kit.ArkTS';
import {
  BreakpointState,
  FloatingSurfaceModifier,
  getBreakpointState,
  getKimiPalette,
  HapticFeedback,
  KimiColorPalette,
  KimiRadius,
  KimiRadiusScale,
  KimiSpacing,
  KimiTypography,
  MaterialGate,
  MaterialTier,
  scaleChromeFontSize,
  scaleFontSize,
  scaleLineHeight
} from '@kimi/core_design';
import { getWorkspaceFocusStore, WorkspaceFocusStore } from '@kimi/core_network';
import { AppPreferencesStore, getAppPreferencesStore } from '@kimi/core_storage';

type SandboxViewMode = 'preview' | 'source';

const MIN_ZOOM_PERCENT: number = 50;
const MAX_ZOOM_PERCENT: number = 200;
const ZOOM_STEP_PERCENT: number = 25;
const SANDBOX_STATIC_CSP: string =
  "default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'none';";
const SANDBOX_MERMAID_CSP: string =
  "default-src 'none'; style-src 'unsafe-inline'; img-src data:; script-src 'unsafe-inline';";

function escapeHtmlText(raw: string): string {
  return raw
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function safeJsonForInlineScript(raw: string): string {
  return JSON.stringify(raw).replace(/<\//g, '<\\/').replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');
}

function sanitizeSvgMarkup(raw: string): string {
  return raw
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<foreignObject\b[^>]*>[\s\S]*?<\/foreignObject>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(/(?:xlink:)?href\s*=\s*(?:"\s*javascript:[^"]*"|'\s*javascript:[^']*')/gi, '');
}

function sanitizeHtmlSnippet(raw: string): string {
  const cleaned: string = raw
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<iframe\b[^>]*>[\s\S]*?<\/iframe>/gi, '')
    .replace(/<object\b[^>]*>[\s\S]*?<\/object>/gi, '')
    .replace(/<embed\b[^>]*>/gi, '')
    .replace(/<meta\b[^>]*>/gi, '')
    .replace(/<base\b[^>]*>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(/(?:href|src|action|xlink:href)\s*=\s*(?:"\s*(?:javascript|vbscript|data:text\/html)[^"]*"|'\s*(?:javascript|vbscript|data:text\/html)[^']*')/gi, '');
  const bodyMatch: RegExpExecArray | null = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(cleaned);
  if (bodyMatch !== null) {
    const styleBlocks: string[] = [];
    const styleRegex: RegExp = /<style\b[^>]*>[\s\S]*?<\/style>/gi;
    let m: RegExpExecArray | null = styleRegex.exec(cleaned);
    while (m !== null) {
      styleBlocks.push(m[0]);
      m = styleRegex.exec(cleaned);
    }
    return `${styleBlocks.join('\n')}\n${bodyMatch[1]}`;
  }
  return cleaned;
}

function buildOfflineMermaidScript(): string {
  return `(function(){
  var src = __MERMAID_SOURCE__;
  var root = document.getElementById('stage');
  var isDark = __IS_DARK__;
  var fg = isDark ? '#EAEAEA' : '#1A1A1A';
  var muted = isDark ? '#A3A3A3' : '#666666';
  var cardBg = isDark ? '#1E1E1E' : '#F7F9FC';
  var stroke = isDark ? '#3A3A3A' : '#D0D7DE';
  var accent = isDark ? '#389BFF' : '#1783FF';
  var accentSoft = isDark ? '#142942' : '#E8F3FF';

  function esc(s) {
    return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');
  }
  function stripQuotes(s) {
    var t = s.trim();
    if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) {
      return t.slice(1, -1);
    }
    return t;
  }
  function parseNodeToken(tok) {
    var t = tok.trim();
    var m = /^([A-Za-z0-9_.-]+)\\s*\\(\\(([\\s\\S]+?)\\)\\)$/.exec(t);
    if (m) return { id: m[1], label: stripQuotes(m[2]), shape: 'circle' };
    m = /^([A-Za-z0-9_.-]+)\\s*\\(\\[([\\s\\S]+?)\\]\\)$/.exec(t);
    if (m) return { id: m[1], label: stripQuotes(m[2]), shape: 'stadium' };
    m = /^([A-Za-z0-9_.-]+)\\s*\\{([\\s\\S]+?)\\}$/.exec(t);
    if (m) return { id: m[1], label: stripQuotes(m[2]), shape: 'diamond' };
    m = /^([A-Za-z0-9_.-]+)\\s*\\[([\\s\\S]+?)\\]$/.exec(t);
    if (m) return { id: m[1], label: stripQuotes(m[2]), shape: 'rect' };
    m = /^([A-Za-z0-9_.-]+)\\s*\\(([\\s\\S]+?)\\)$/.exec(t);
    if (m) return { id: m[1], label: stripQuotes(m[2]), shape: 'round' };
    m = /^([A-Za-z0-9_.-]+)$/.exec(t);
    if (m) return { id: m[1], label: m[1], shape: 'rect' };
    return null;
  }

  function renderFlowchart(lines, dir) {
    var nodes = Object.create(null);
    var order = [];
    var edges = [];
    function ensureNode(tok) {
      var parsed = parseNodeToken(tok);
      if (!parsed) return null;
      if (!nodes[parsed.id]) {
        nodes[parsed.id] = parsed;
        order.push(parsed.id);
      } else if (parsed.label !== parsed.id && nodes[parsed.id].label === parsed.id) {
        nodes[parsed.id].label = parsed.label;
        nodes[parsed.id].shape = parsed.shape;
      }
      return parsed.id;
    }
    var edgeRe = /^(-->|-\\.->|==>|---)\\s*(?:\\|([^|]+)\\|\\s*)?/;
    for (var i = 1; i < lines.length; i++) {
      var line = lines[i].trim().replace(/;$/, '');
      if (!line || /^%%(?!\\{)/.test(line)) continue;
      var start = 0, depth = 0, quote = '', fromId = null, edge = null;
      for (var j = 0; j < line.length; j++) {
        var c = line[j];
        if (quote) {
          if (c === quote) quote = '';
          continue;
        }
        if (depth > 0 && (c === '"' || c === "'") && /[([{]/.test(line[j - 1])) {
          quote = c;
          continue;
        }
        if ('([{'.includes(c)) depth++;
        if (')]}'.includes(c)) depth--;
        if (depth < 0) return false;
        if (depth !== 0 || (c !== '-' && c !== '=')) continue;
        var match = edgeRe.exec(line.slice(j));
        if (!match) continue;
        var nodeId = ensureNode(line.slice(start, j));
        if (!nodeId) return false;
        if (edge) edges.push({ from: fromId, to: nodeId, op: edge[1], label: (edge[2] || '').trim() });
        fromId = nodeId;
        edge = match;
        start = j + match[0].length;
        j = start - 1;
      }
      if (depth !== 0 || quote) return false;
      var lastId = ensureNode(line.slice(start));
      if (!lastId) return false;
      if (edge) edges.push({ from: fromId, to: lastId, op: edge[1], label: (edge[2] || '').trim() });
    }
    if (order.length === 0) return false;
    var indeg = Object.create(null);
    var adj = Object.create(null);
    for (var k = 0; k < order.length; k++) { indeg[order[k]] = 0; adj[order[k]] = []; }
    for (var e = 0; e < edges.length; e++) {
      adj[edges[e].from].push(edges[e].to);
      indeg[edges[e].to]++;
    }
    var layer = Object.create(null);
    var queue = [];
    for (var q = 0; q < order.length; q++) {
      if (indeg[order[q]] === 0) { queue.push(order[q]); layer[order[q]] = 0; }
    }
    var head = 0;
    while (head < queue.length) {
      var u = queue[head++];
      var nexts = adj[u];
      for (var n = 0; n < nexts.length; n++) {
        var v = nexts[n];
        layer[v] = Math.max(layer[v] || 0, layer[u] + 1);
        if (--indeg[v] === 0) queue.push(v);
      }
    }
    if (head !== order.length) return false;
    var groups = {};
    var maxL = 0;
    for (var g = 0; g < order.length; g++) {
      var l = layer[order[g]];
      if (l > maxL) maxL = l;
      if (!groups[l]) groups[l] = [];
      groups[l].push(order[g]);
    }
    var horiz = dir === 'LR' || dir === 'RL';
    var reverse = dir === 'BT' || dir === 'RL';
    var boxW = 148, boxH = 44, gapX = 56, gapY = 48, pad = 28;
    var pos = Object.create(null);
    var maxW = 0, maxH = 0;
    for (var lv = 0; lv <= maxL; lv++) {
      var arr = groups[lv] || [];
      for (var idx = 0; idx < arr.length; idx++) {
        var id = arr[idx];
        var level = reverse ? maxL - lv : lv;
        var x = horiz ? pad + level * (boxW + gapX) : pad + idx * (boxW + gapX);
        var y = horiz ? pad + idx * (boxH + gapY) : pad + level * (boxH + gapY);
        pos[id] = { x: x, y: y, cx: x + boxW / 2, cy: y + boxH / 2 };
        if (x + boxW + pad > maxW) maxW = x + boxW + pad;
        if (y + boxH + pad > maxH) maxH = y + boxH + pad;
      }
    }
    var svg = [];
    svg.push('<svg xmlns="http://www.w3.org/2000/svg" width="' + maxW + '" height="' + maxH + '" viewBox="0 0 ' + maxW + ' ' + maxH + '">');
    svg.push('<defs><marker id="arr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="' + accent + '"/></marker></defs>');
    for (var ei = 0; ei < edges.length; ei++) {
      var ed = edges[ei];
      var p1 = pos[ed.from], p2 = pos[ed.to];
      if (!p1 || !p2) continue;
      var x1 = horiz ? p1.x + (reverse ? 0 : boxW) : p1.cx;
      var y1 = horiz ? p1.cy : p1.y + (reverse ? 0 : boxH);
      var x2 = horiz ? p2.x + (reverse ? boxW : 0) : p2.cx;
      var y2 = horiz ? p2.cy : p2.y + (reverse ? boxH : 0);
      var mx = (x1 + x2) / 2, my = (y1 + y2) / 2;
      var dash = ed.op === '-.->' ? ' stroke-dasharray="5,4"' : '';
      var arrow = ed.op === '---' ? '' : ' marker-end="url(#arr)"';
      var width = ed.op === '==>' ? 3 : 1.6;
      svg.push('<path d="M ' + x1 + ' ' + y1 + ' Q ' + mx + ' ' + (horiz ? y1 : my) + ' ' + x2 + ' ' + y2 + '" fill="none" stroke="' + accent + '" stroke-width="' + width + '"' + dash + arrow + '/>');
      if (ed.label) {
        svg.push('<rect x="' + (mx - 36) + '" y="' + (my - 10) + '" width="72" height="18" rx="9" fill="' + accentSoft + '"/>');
        svg.push('<text x="' + mx + '" y="' + (my + 3) + '" text-anchor="middle" font-size="11" fill="' + accent + '">' + esc(ed.label.slice(0, 14)) + '</text>');
      }
    }
    for (var ni = 0; ni < order.length; ni++) {
      var nid = order[ni];
      var nd = nodes[nid];
      var p = pos[nid];
      var lbl = nd.label.length > 18 ? nd.label.slice(0, 17) + '…' : nd.label;
      if (nd.shape === 'diamond') {
        var pts = p.cx + ',' + p.y + ' ' + (p.x + boxW) + ',' + p.cy + ' ' + p.cx + ',' + (p.y + boxH) + ' ' + p.x + ',' + p.cy;
        svg.push('<polygon points="' + pts + '" fill="' + accentSoft + '" stroke="' + accent + '" stroke-width="1.4"/>');
      } else {
        var rx = nd.shape === 'circle' || nd.shape === 'stadium' ? 22 : (nd.shape === 'round' ? 12 : 8);
        svg.push('<rect x="' + p.x + '" y="' + p.y + '" width="' + boxW + '" height="' + boxH + '" rx="' + rx + '" fill="' + cardBg + '" stroke="' + stroke + '" stroke-width="1.4"/>');
      }
      svg.push('<text x="' + p.cx + '" y="' + (p.cy + 4) + '" text-anchor="middle" font-size="12" font-weight="500" fill="' + fg + '">' + esc(lbl) + '</text>');
    }
    svg.push('</svg>');
    root.innerHTML = svg.join('');
    return true;
  }

  function renderSequence(lines) {
    var actors = [];
    var actorMap = {};
    var msgs = [];
    function ensureActor(name) {
      var k = name.trim();
      if (!k) return;
      if (!actorMap[k]) { actorMap[k] = k; actors.push(k); }
    }
    var msgRe = /^([^-:]+?)\\s*(-->>|->>|-->|->)\\s*([^:]+?)\\s*:\\s*(.*)$/;
    for (var i = 1; i < lines.length; i++) {
      var line = lines[i].trim();
      if (!line || line.startsWith('%%')) continue;
      var pm = /^(?:participant|actor)\\s+([A-Za-z0-9_.-]+)(?:\\s+as\\s+(.+))?$/i.exec(line);
      if (pm) {
        var id = pm[1].trim();
        if (!actorMap[id]) actors.push(id);
        actorMap[id] = (pm[2] || id).trim();
        continue;
      }
      var mm = msgRe.exec(line);
      if (mm) {
        ensureActor(mm[1]);
        ensureActor(mm[3]);
        msgs.push({ from: mm[1].trim(), to: mm[3].trim(), dashed: mm[2].startsWith('--'), text: mm[4].trim() });
      }
    }
    if (actors.length === 0) return false;
    var colW = 148, topY = 24, boxH = 34, rowH = 44, pad = 24;
    var w = pad * 2 + actors.length * colW;
    var h = topY + boxH + 28 + Math.max(1, msgs.length) * rowH + 28;
    var xOf = {};
    var svg = ['<svg xmlns="http://www.w3.org/2000/svg" width="' + w + '" height="' + h + '" viewBox="0 0 ' + w + ' ' + h + '">'];
    svg.push('<defs><marker id="sarr" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto"><path d="M 0 1 L 10 5 L 0 9 z" fill="' + accent + '"/></marker></defs>');
    for (var a = 0; a < actors.length; a++) {
      var ax = pad + a * colW + colW / 2;
      xOf[actors[a]] = ax;
      svg.push('<line x1="' + ax + '" y1="' + (topY + boxH) + '" x2="' + ax + '" y2="' + (h - 20) + '" stroke="' + stroke + '" stroke-dasharray="4,4"/>');
      svg.push('<rect x="' + (ax - 54) + '" y="' + topY + '" width="108" height="' + boxH + '" rx="8" fill="' + cardBg + '" stroke="' + stroke + '" stroke-width="1.3"/>');
      svg.push('<text x="' + ax + '" y="' + (topY + 21) + '" text-anchor="middle" font-size="12" font-weight="600" fill="' + fg + '">' + esc(actorMap[actors[a]].slice(0, 14)) + '</text>');
    }
    for (var mi = 0; mi < msgs.length; mi++) {
      var m = msgs[mi];
      var y = topY + boxH + 28 + mi * rowH;
      var x1 = xOf[m.from], x2 = xOf[m.to];
      var dash = m.dashed ? ' stroke-dasharray="5,4"' : '';
      if (x1 === x2) {
        svg.push('<path d="M ' + x1 + ' ' + y + ' C ' + (x1 + 42) + ' ' + y + ' ' + (x1 + 42) + ' ' + (y + 18) + ' ' + x1 + ' ' + (y + 18) + '" fill="none" stroke="' + accent + '" stroke-width="1.5"' + dash + ' marker-end="url(#sarr)"/>');
        svg.push('<text x="' + (x1 + 46) + '" y="' + (y + 12) + '" font-size="11" fill="' + fg + '">' + esc(m.text.slice(0, 28)) + '</text>');
      } else {
        svg.push('<line x1="' + x1 + '" y1="' + y + '" x2="' + x2 + '" y2="' + y + '" stroke="' + accent + '" stroke-width="1.5"' + dash + ' marker-end="url(#sarr)"/>');
        svg.push('<text x="' + ((x1 + x2) / 2) + '" y="' + (y - 6) + '" text-anchor="middle" font-size="11" fill="' + fg + '">' + esc(m.text.slice(0, 32)) + '</text>');
      }
    }
    svg.push('</svg>');
    root.innerHTML = svg.join('');
    return true;
  }

  function renderFallbackCard(header, lines) {
    var rows = [];
    for (var i = 0; i < lines.length && i < 24; i++) {
      var t = lines[i].trim();
      if (t) rows.push('<div class="m-row">' + esc(t) + '</div>');
    }
    root.innerHTML = '<div class="m-fallback"><div class="m-badge">Mermaid · ' + esc(header) + '</div><div class="m-note">此图使用了离线预览暂不支持的 Mermaid 语法。可切换「源码」查看完整定义。</div>' + rows.join('') + '</div>';
  }

  var rawLines = src.split(/\\r?\\n/).filter(function(l){ return l.trim().length > 0; });
  var first = rawLines.length > 0 ? rawLines[0].trim() : 'diagram';
  var rendered = false;
  try {
    var dm = /^(?:flowchart|graph)\\s+(TB|TD|BT|LR|RL)\\s*;?$/i.exec(first);
    if (dm) {
      rendered = renderFlowchart(rawLines, dm[1].toUpperCase());
    } else if (/^sequenceDiagram\\b/i.test(first)) {
      rendered = renderSequence(rawLines);
    } else if (/^stateDiagram/i.test(first)) {
      var converted = ['flowchart TD'];
      for (var si = 1; si < rawLines.length; si++) {
        var sl = rawLines[si].trim().replace(/\\[\\*\\]/g, 'StartEnd');
        var sm = /^([A-Za-z0-9_.-]+)\\s*-->\\s*([A-Za-z0-9_.-]+)(?:\\s*:\\s*(.+))?$/.exec(sl);
        if (sm) {
          converted.push(sm[1] + ' -->' + (sm[3] ? '|' + sm[3].trim() + '|' : '') + ' ' + sm[2]);
        }
      }
      rendered = renderFlowchart(converted, 'TD');
    }
  } catch (_e) {
    rendered = false;
  }
  if (!rendered) {
    renderFallbackCard(first, rawLines);
  }
})();`;
}

function buildSandboxDocument(kind: string, source: string, isDark: boolean, zoomPercent: number): string {
  const bg: string = isDark ? '#121212' : '#FFFFFF';
  const cardBg: string = isDark ? '#1C1C1E' : '#F6F8FA';
  const fg: string = isDark ? '#ECECEC' : '#181818';
  const muted: string = isDark ? '#9E9E9E' : '#666666';
  const border: string = isDark ? '#2E2E30' : '#E2E6EC';
  const accent: string = isDark ? '#389BFF' : '#1783FF';
  const accentSoft: string = isDark ? '#142942' : '#E8F3FF';
  const scaleFactor: string = (zoomPercent / 100).toFixed(2);

  const baseCss: string = `
    * { box-sizing: border-box; }
    html, body {
      margin: 0;
      padding: 0;
      background: ${bg};
      color: ${fg};
      font-family: -apple-system, BlinkMacSystemFont, "HarmonyOS Sans", sans-serif;
      font-size: 14px;
      line-height: 1.55;
      overflow: auto;
    }
    #viewport {
      padding: 14px;
      min-height: 100vh;
      transform-origin: top left;
      transform: scale(${scaleFactor});
      width: ${(10000 / zoomPercent).toFixed(2)}%;
    }
    svg { max-width: none; height: auto; display: block; }
    pre, code {
      font-family: "HarmonyOS Sans Mono", monospace;
      background: ${cardBg};
      border-radius: 6px;
    }
    table { border-collapse: collapse; width: 100%; }
    th, td { border: 1px solid ${border}; padding: 6px 8px; text-align: left; }
    a { color: ${accent}; pointer-events: none; text-decoration: underline; }
    .m-fallback {
      border: 1px solid ${border};
      background: ${cardBg};
      border-radius: 12px;
      padding: 14px;
    }
    .m-badge {
      display: inline-block;
      padding: 3px 9px;
      border-radius: 999px;
      background: ${accentSoft};
      color: ${accent};
      font-size: 12px;
      font-weight: 600;
      margin-bottom: 8px;
    }
    .m-note { color: ${muted}; font-size: 12px; margin-bottom: 10px; }
    .m-row {
      font-family: "HarmonyOS Sans Mono", monospace;
      font-size: 12px;
      padding: 4px 8px;
      border-left: 2px solid ${accent};
      margin-bottom: 4px;
      background: ${bg};
      border-radius: 4px;
      word-break: break-word;
    }
  `;

  if (kind === 'svg') {
    const safeSvg: string = sanitizeSvgMarkup(source);
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="${SANDBOX_STATIC_CSP}"><style>${baseCss}</style></head><body><div id="viewport"><div id="stage">${safeSvg}</div></div></body></html>`;
  }

  if (kind === 'html') {
    const safeHtml: string = sanitizeHtmlSnippet(source);
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="${SANDBOX_STATIC_CSP}"><style>${baseCss}</style></head><body><div id="viewport">${safeHtml}</div></body></html>`;
  }

  if (kind === 'mermaid') {
    const scriptBody: string = buildOfflineMermaidScript()
      .replace('__IS_DARK__', isDark ? 'true' : 'false')
      .replace('__MERMAID_SOURCE__', (): string => safeJsonForInlineScript(source));
    return `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="${SANDBOX_MERMAID_CSP}"><style>${baseCss}</style></head><body><div id="viewport"><div id="stage"></div></div><script>${scriptBody}</script></body></html>`;
  }

  return `<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="${SANDBOX_STATIC_CSP}"><style>${baseCss}</style></head><body><div id="viewport"><pre>${escapeHtmlText(source)}</pre></div></body></html>`;
}

function isBlankSandboxUrl(rawUrl: string): boolean {
  const normalized: string = rawUrl.trim().toLowerCase();
  return normalized.length === 0 || normalized === 'about:blank';
}

@ComponentV2
export struct SmartUiSandboxSheet {
  @Local private focus: WorkspaceFocusStore = getWorkspaceFocusStore();
  @Local private bp: BreakpointState = getBreakpointState();
  @Local private prefs: AppPreferencesStore = getAppPreferencesStore();
  @Local private viewMode: SandboxViewMode = 'preview';
  @Local private zoomPercent: number = 100;
  @Local private copied: boolean = false;
  @Local private blockedNavNotice: string = '';

  private webController: webview.WebviewController = new webview.WebviewController();
  private initialPageReady: boolean = false;
  private allowNextDataLoad: boolean = false;
  private copiedTimer: number = -1;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.viewMode = 'preview';
    this.zoomPercent = 100;
    this.blockedNavNotice = '';
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.initialPageReady = false;
    this.allowNextDataLoad = false;
    if (this.copiedTimer >= 0) {
      clearTimeout(this.copiedTimer);
      this.copiedTimer = -1;
    }
  }

  @Monitor('focus.smartUiPreviewRequestSeq', 'focus.colorModePreference', 'focus.systemIsDark')
  onPreviewContextChanged(): void {
    this.blockedNavNotice = '';
    if (this.viewMode === 'preview') {
      this.loadSandboxContent();
    }
  }

  private palette(): KimiColorPalette {
    return getKimiPalette(this.focus.isDarkTheme());
  }

  private materialTier(): MaterialTier {
    return MaterialGate.parseTier(this.focus.materialTier);
  }

  private kindLabel(): string {
    const kind: string = this.focus.smartUiPreviewKind;
    if (kind === 'mermaid') {
      return 'Mermaid 图表';
    }
    if (kind === 'svg') {
      return 'SVG 矢量图';
    }
    if (kind === 'html') {
      return 'HTML 沙箱';
    }
    return '交互预览';
  }

  private modalWidth(): number {
    const margin: number = this.bp.isWideSplitLayout ? 56 : 16;
    return Math.min(820, Math.max(280, this.bp.widthVp - margin * 2));
  }

  private modalHeight(): number {
    const ratio: number = this.bp.isWideSplitLayout ? 0.84 : 0.82;
    return Math.min(720, Math.max(320, Math.round(this.bp.heightVp * ratio)));
  }

  private loadSandboxContent(): void {
    if (!this.initialPageReady || this.disposed || this.viewMode !== 'preview') {
      return;
    }
    const html: string = buildSandboxDocument(
      this.focus.smartUiPreviewKind,
      this.focus.smartUiPreviewSource,
      this.focus.isDarkTheme(),
      this.zoomPercent
    );
    try {
      const bytes: Uint8Array = new util.TextEncoder().encodeInto(html);
      const encoded: string = new util.Base64Helper().encodeToStringSync(bytes);
      this.allowNextDataLoad = true;
      this.webController.loadData(encoded, 'text/html', 'base64');
    } catch (_err) {
      this.allowNextDataLoad = false;
    }
  }

  private adjustZoom(delta: number): void {
    const next: number = Math.max(MIN_ZOOM_PERCENT, Math.min(MAX_ZOOM_PERCENT, this.zoomPercent + delta));
    if (next === this.zoomPercent) {
      return;
    }
    this.zoomPercent = next;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.loadSandboxContent();
  }

  private resetZoom(): void {
    if (this.zoomPercent === 100) {
      return;
    }
    this.zoomPercent = 100;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.loadSandboxContent();
  }

  private switchViewMode(next: SandboxViewMode): void {
    if (this.viewMode === next) {
      return;
    }
    this.initialPageReady = false;
    this.allowNextDataLoad = false;
    if (next === 'preview') {
      this.webController = new webview.WebviewController();
    }
    this.viewMode = next;
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
  }

  private async copySource(): Promise<void> {
    const text: string = this.focus.smartUiPreviewSource;
    if (text.length === 0) {
      return;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      await pasteboard.getSystemPasteboard().setData(data);
    } catch (_err) {
      return;
    }
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.copied = true;
    if (this.copiedTimer >= 0) {
      clearTimeout(this.copiedTimer);
    }
    this.copiedTimer = setTimeout(() => {
      this.copiedTimer = -1;
      if (!this.disposed) {
        this.copied = false;
      }
    }, 1500);
  }

  private closePreview(): void {
    HapticFeedback.trigger('selection', this.prefs.hapticFeedbackEnabled);
    this.focus.closeSmartUiPreview();
  }

  @Builder
  private renderHeader(): void {
    Row({ space: KimiSpacing.XS }) {
      Text(this.kindLabel())
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accentBlue)
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().accentBlueSoft)
        .flexShrink(0)

      Text(this.focus.smartUiPreviewTitle.length > 0 ? this.focus.smartUiPreviewTitle : '交互预览')
        .fontSize(scaleChromeFontSize(KimiTypography.TITLE_SM, this.prefs.appFontScale))
        .fontWeight(600)
        .fontColor(this.palette().textPrimary)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(14)
          .fontColor([this.palette().textSecondary])
      }
      .width(36)
      .height(36)
      .backgroundColor(this.palette().surfaceSubtle)
      .accessibilityText('关闭交互预览')
      .onClick(() => {
        this.closePreview();
      })
    }
    .width('100%')
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: KimiSpacing.MD, bottom: KimiSpacing.XS })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private renderToolbar(): void {
    Row({ space: KimiSpacing.XS }) {
      Row({ space: 2 }) {
        Text('预览')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(this.viewMode === 'preview' ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.viewMode === 'preview' ? this.palette().textStrong : this.palette().textSecondary)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .constraintSize({ minHeight: 36 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.viewMode === 'preview' ? this.palette().surfaceCard : Color.Transparent)
          .onClick(() => {
            this.switchViewMode('preview');
          })

        Text('源码')
          .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
          .fontWeight(this.viewMode === 'source' ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.viewMode === 'source' ? this.palette().textStrong : this.palette().textSecondary)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .constraintSize({ minHeight: 36 })
          .borderRadius(KimiRadiusScale.PILL)
          .backgroundColor(this.viewMode === 'source' ? this.palette().surfaceCard : Color.Transparent)
          .onClick(() => {
            this.switchViewMode('source');
          })
      }
      .padding(2)
      .borderRadius(KimiRadiusScale.PILL)
      .backgroundColor(this.palette().surfaceSubtle)

      if (this.viewMode === 'preview') {
        Row({ space: 4 }) {
          Button({ type: ButtonType.Circle }) {
            Row()
              .width(10)
              .height(1.5)
              .borderRadius(1)
              .backgroundColor(this.zoomPercent > MIN_ZOOM_PERCENT
                ? this.palette().textPrimary
                : this.palette().textTertiary)
          }
          .width(36)
          .height(36)
          .backgroundColor(this.palette().surfaceSubtle)
          .accessibilityText('缩小预览')
          .onClick(() => {
            this.adjustZoom(-ZOOM_STEP_PERCENT);
          })

          Text(`${this.zoomPercent}%`)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontFamily('HarmonyOS Sans Mono')
            .fontColor(this.palette().textSecondary)
            .padding({ left: 4, right: 4, top: 8, bottom: 8 })
            .constraintSize({ minHeight: 36 })
            .accessibilityText('重置缩放为 100%')
            .onClick(() => {
              this.resetZoom();
            })

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(13)
              .fontColor([this.zoomPercent < MAX_ZOOM_PERCENT
                ? this.palette().textPrimary
                : this.palette().textTertiary])
          }
          .width(36)
          .height(36)
          .backgroundColor(this.palette().surfaceSubtle)
          .accessibilityText('放大预览')
          .onClick(() => {
            this.adjustZoom(ZOOM_STEP_PERCENT);
          })
        }
        .alignItems(VerticalAlign.Center)
      }

      Blank()

      Text(this.copied ? '已复制' : '复制源码')
        .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.copied ? this.palette().successGreen : this.palette().textSecondary)
        .padding({ left: 10, right: 10, top: 8, bottom: 8 })
        .constraintSize({ minHeight: 36 })
        .borderRadius(KimiRadiusScale.PILL)
        .backgroundColor(this.palette().surfaceSubtle)
        .onClick(() => {
          void this.copySource();
        })
    }
    .width('100%')
    .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, bottom: KimiSpacing.XS })
    .border({ width: { bottom: 0.5 }, color: this.palette().borderHairline })
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.focus.isDarkTheme() ? '#B8000000' : this.palette().scrimOverlay)
        .onClick(() => {
          this.closePreview();
        })

      Column({ space: 0 }) {
        this.renderHeader()
        this.renderToolbar()

        if (this.blockedNavNotice.length > 0) {
          Text(this.blockedNavNotice)
            .fontSize(scaleChromeFontSize(KimiTypography.MICRO, this.prefs.appFontScale))
            .fontColor(this.palette().warningAmber)
            .padding({ left: KimiSpacing.MD, right: KimiSpacing.MD, top: 5, bottom: 5 })
            .backgroundColor(this.palette().warningAmberSoft)
            .width('100%')
        }

        if (this.viewMode === 'source') {
          Scroll() {
            Text(this.focus.smartUiPreviewSource)
              .fontSize(scaleFontSize(KimiTypography.CAPTION, this.prefs.appFontScale, 18))
              .lineHeight(scaleLineHeight(19, this.prefs.appFontScale, 25))
              .fontFamily('HarmonyOS Sans Mono')
              .fontColor(this.palette().textPrimary)
              .copyOption(CopyOptions.LocalDevice)
              .width('100%')
              .padding(KimiSpacing.MD)
          }
          .align(Alignment.TopStart)
          .scrollBar(BarState.Auto)
          .width('100%')
          .layoutWeight(1)
          .backgroundColor(this.palette().surfaceCard)
        } else {
          Web({ src: 'about:blank', controller: this.webController })
            .width('100%')
            .layoutWeight(1)
            .javaScriptAccess(this.focus.smartUiPreviewKind === 'mermaid')
            .blockNetwork(true)
            .fileAccess(false)
            .domStorageAccess(false)
            .databaseAccess(false)
            .geolocationAccess(false)
            .onlineImageAccess(false)
            .mixedMode(MixedMode.None)
            .darkMode(this.focus.isDarkTheme() ? WebDarkMode.On : WebDarkMode.Off)
            .backgroundColor(this.palette().surfaceCard)
            .onPageEnd((event?: OnPageEndEvent) => {
              if (this.disposed || this.viewMode !== 'preview') {
                return;
              }
              if (isBlankSandboxUrl(event?.url ?? '')) {
                if (!this.initialPageReady) {
                  this.initialPageReady = true;
                  this.loadSandboxContent();
                }
                return;
              }
              this.allowNextDataLoad = false;
            })
            .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
              const targetUrl: string = event.data.getRequestUrl();
              if (isBlankSandboxUrl(targetUrl)) {
                return false;
              }
              if (this.allowNextDataLoad && targetUrl.trim().toLowerCase().startsWith('data:text/html')) {
                this.allowNextDataLoad = false;
                return false;
              }
              this.blockedNavNotice = '已拦截沙箱外部跳转请求（本地离线隔离模式）';
              return true;
            })
        }
      }
      .width(this.modalWidth())
      .height(this.modalHeight())
      .attributeModifier(new FloatingSurfaceModifier(
        this.materialTier(),
        this.focus.isDarkTheme(),
        KimiRadius.MODAL,
        true
      ))
      .border(this.focus.isDarkTheme()
        ? { width: 1, color: '#24FFFFFF' }
        : { width: 0, color: Color.Transparent })
      .clip(true)
      .onClick(() => {
      })
    }
    .width('100%')
    .height('100%')
  }
}

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const sdkHome = process.env.DEVECO_SDK_HOME;
const ts = sdkHome
  ? require(path.join(sdkHome, 'default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'))
  : require('typescript');
const networkModels = path.resolve(__dirname, '../../../commons/core_network/src/main/ets/models');
const chatModels = path.resolve(__dirname, '../src/main/ets/models');
const cache = new Map();
const platform = new Map([['@kit.ArkTS', { JSON }]]);

function loadEts(file) {
  if (cache.has(file)) {
    return cache.get(file).exports;
  }
  const module = { exports: {} };
  cache.set(file, module);
  const localRequire = (specifier) => {
    if (platform.has(specifier)) {
      return platform.get(specifier);
    }
    assert.ok(specifier.startsWith('.'), `Missing test adapter for ${specifier}`);
    return loadEts(path.resolve(path.dirname(file), `${specifier}.ets`));
  };
  const { outputText } = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    fileName: `${file}.ts`,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, experimentalDecorators: true }
  });
  const noOpDecorator = () => {};
  Function('require', 'module', 'exports', 'ObservedV2', 'Trace', outputText)(
    localRequire, module, module.exports, noOpDecorator, noOpDecorator
  );
  return module.exports;
}

const network = {
  ...loadEts(path.join(networkModels, 'ConversationModels.ets')),
  ...loadEts(path.join(networkModels, 'SmartUiModels.ets')),
  ...loadEts(path.join(networkModels, 'ChatQuoteModels.ets')),
  ...loadEts(path.join(networkModels, 'DomainLabels.ets'))
};
platform.set('@kimi/core_network', network);
const { buildQuoteMarkdown, parseQuoteRefs, stripQuoteMarkers, sanitizeComposerProtocolText,
  extractComposerDisplayText, quoteChipLabel, QuoteRef, TurnItemState, ConversationTurnState } = network;
const { buildRows, extractMentionPaths } = loadEts(path.join(chatModels, 'ChatRowModels.ets'));
const { isVisibleRemotePrompt, promptContentPreview, promptPreview } = loadEts(path.join(chatModels, 'ChatComposerModels.ets'));
const { buildMarkdownContextImage, classifyMarkdownImageSource } = loadEts(path.join(chatModels, 'ChatContextImages.ets'));
const { ChatInlineRun, ChatTextLine, buildChatTextLines, formatLatexMath, splitChatText, stripAnsiCodes } =
  loadEts(path.join(chatModels, 'ChatTextSegments.ets'));

const quoteScheme = 'kimi-code-composer://quote/';
const attachmentScheme = 'kimi-code-composer://attachments/';

test('composer quotes support escaped labels, balanced and stray parentheses, newlines and both query separators', () => {
  const rawQuote = String.raw`[a\[b\]c](${quoteScheme}alpha (beta) stray) text` +
    '\nnext)?source=folder%2Ffile.ts?comment=why%3F)';
  const normalQuote = buildQuoteMarkdown('x (y) ?', 'x.ts', '二次确认');
  const raw = `${rawQuote}\n${normalQuote}\n正文`;
  const [first, second] = parseQuoteRefs(raw);
  assert.equal(first.label, 'a[b]c');
  assert.equal(first.fullText, 'alpha (beta) stray) text\nnext)');
  assert.equal(first.source, 'folder/file.ts');
  assert.equal(first.comment, 'why?');
  assert.deepEqual([second.fullText, second.source, second.comment], ['x (y) ?', 'x.ts', '二次确认']);
  assert.equal(stripQuoteMarkers(raw), '正文');
  assert.equal(parseQuoteRefs(`[a](${quoteScheme}what? a)b)`)[0].fullText, 'what? a)b');
  assert.equal(parseQuoteRefs(`[a](${quoteScheme}ends with a raw close))`)[0].fullText, 'ends with a raw close)');
  assert.equal(parseQuoteRefs(`[a](${quoteScheme}quote?comment=ends with a raw close))`)[0].comment,
    'ends with a raw close)');
  assert.equal(stripQuoteMarkers(`(${normalQuote})`), '()');
});

test('composer scanning preserves backtick and tilde fences plus escaped and multi-backtick literal spans', () => {
  const quote = `[sample](${quoteScheme}literal)`;
  const attachment = `![sample](${attachmentScheme}up-1)`;
  const literal = [
    `\`${quote} ${attachment}\``,
    `\`\`a \` ${quote} ${attachment}\`\``,
    '```markdown', quote, attachment, '```',
    '~~~markdown', quote, attachment, '~~~',
    `\\${quote}`
  ].join('\n');
  const raw = `${literal}\n${quote}\n${attachment}\n正文`;
  assert.equal(parseQuoteRefs(raw).length, 1);
  assert.equal(stripQuoteMarkers(raw), `${literal}\n\n${attachment}\n正文`);
  assert.equal(sanitizeComposerProtocolText(raw), `${literal}\n\n\n正文`);
  assert.equal(stripQuoteMarkers(`~~~md\n${quote}`), `~~~md\n${quote}`);
});

test('metadata uses display text or reconstructs complete composer document text and skips duplicate chips', () => {
  const doc = {
    type: 'doc', content: [
      { type: 'paragraph', content: [
        { type: 'text', text: 'Start ' },
        { type: 'quote', attrs: { text: 'duplicate quote chip' } },
        { type: 'browser_reference', attrs: { label: 'Browser tab' } },
        { type: 'attachment', attrs: { url: `${attachmentScheme}up-1` } }
      ] },
      { type: 'paragraph', content: [{ type: 'pasted_text', attrs: { text: 'complete\nmultiline paste' } }] }
    ]
  };
  const expected = 'Start Browser tab\ncomplete\nmultiline paste';
  assert.equal(extractComposerDisplayText(JSON.stringify({
    display_text: `Preferred [browser](kimi-code-composer://browser-references/3) [file](${attachmentScheme}up-1)`,
    kimi_code_composer: doc
  })), 'Preferred browser');
  assert.equal(extractComposerDisplayText(JSON.stringify({ kimi_code_composer: doc })), expected);
  assert.equal(extractComposerDisplayText(JSON.stringify({ kimiWeb: { composerSnapshot: { doc } } })), expected);
  assert.equal(extractComposerDisplayText(JSON.stringify({
    clientMetadata: [{ key: 'noise', value: true }, { key: 'kimi_code_composer', value: JSON.stringify(doc) }]
  })), expected);
  assert.equal(extractComposerDisplayText(JSON.stringify([{ key: 'display_text', value: 'From client' }])), 'From client');
  assert.equal(extractComposerDisplayText('{ malformed'), '');
  assert.equal(extractComposerDisplayText('{"display_text":true}'), '');
});

test('prompt cleanup drops attachment links and keeps readable text for pasted, browser, skill, session and file links', () => {
  const paste = '完整粘贴\n包含 ?、(x) 与 Markdown **原文**';
  const raw = [
    `![image](${attachmentScheme}up-1)`,
    `[attachment](${attachmentScheme}up-2)`,
    `[preview](kimi-code-composer://pasted-text/${encodeURIComponent(paste)})`,
    '[failed paste](kimi-code-composer://pasted-text/%ZZ)',
    '[Browser](kimi-code-composer://browser-references/t1)',
    '[check](kimi-code://skill/check) [/lint](kimi-code://skill/lint)',
    '[History](kimi-code://session/1)',
    '[config](src/config.ts) [document](file:///Users/demo/project/docs/manual.md)',
    '[web](https://example.test/path) [other](custom://item)'
  ].join('\n');
  assert.equal(sanitizeComposerProtocolText(raw), [
    paste, 'failed paste', 'Browser', '/check /lint', 'History', 'config document',
    '[web](https://example.test/path) [other](custom://item)'
  ].join('\n'));
  assert.equal(sanitizeComposerProtocolText(`![image](${attachmentScheme}up-1)\n[attachment](${attachmentScheme}up-2)`), '');
});

test('chat rows retain raw quote and file references while displaying metadata and cleaning undo and queue previews', () => {
  const quote = buildQuoteMarkdown('quoted prose', 'assistant');
  const raw = `${quote}\nSee [code](src/main.ts) ![image](${attachmentScheme}up-1)`;
  const first = Object.assign(new TurnItemState(), {
    itemId: 'user', type: 'user_message', text: raw, displayText: 'Preferred [history](kimi-code://session/123)',
    attachments: [{ kind: 'image', fileId: 'up-1', name: 'photo.png', ordinal: 0 }]
  });
  const second = Object.assign(new TurnItemState(), {
    itemId: 'steer', type: 'user_message', placement: 'steer', text: '[snippet](kimi-code-composer://pasted-text/a%20b)'
  });
  const assistant = Object.assign(new TurnItemState(), { itemId: 'assistant', type: 'assistant_message', text: 'Done' });
  const turn = Object.assign(new ConversationTurnState(), { turnId: '1', items: [first, second, assistant] });
  const [user, steer, answer] = buildRows('session', [turn]);
  assert.equal(user.text, raw);
  assert.equal(user.displayText, 'Preferred history');
  assert.equal(user.quoteCount, 1);
  assert.deepEqual(user.fileMentions, ['src/main.ts']);
  assert.deepEqual(user.contextImages.map((item) => [item.sourceKind, item.uploadId, item.title]), [
    ['uploaded', 'up-1', 'photo.png']
  ]);
  assert.equal(steer.displayText, 'a b');
  assert.equal(answer.turnPromptText, 'See code\na b');
  assert.equal(promptPreview({ content: [{ type: 'text', text: raw }] }), 'See code');
  assert.equal(promptPreview({ content: [{ type: 'text', text: `![image](${attachmentScheme}up-1)` }] }), '（仅包含附件）');
  assert.deepEqual(extractMentionPaths(`@AGENTS.md [log](src/run.log) [note](file:///project/My%20Notes.md)\n` +
    '`[sample](src/skip.md)` [web](https://example.test/a.txt)'), ['AGENTS.md', 'src/run.log', '/project/My Notes.md']);
});

test('attachment-only messages have an empty body and use uploaded images matched by URL', () => {
  const upload = `${attachmentScheme}a%20b`;
  const item = Object.assign(new TurnItemState(), {
    itemId: 'attach', type: 'user_message', text: `![source label](${upload})`,
    attachments: [{ kind: 'image', url: upload, name: 'source.png', ordinal: 0 }]
  });
  const turn = Object.assign(new ConversationTurnState(), { turnId: '2', items: [item] });
  const [row] = buildRows('session', [turn]);
  assert.equal(row.displayText, '');
  assert.equal(row.turnPromptText, '');
  assert.deepEqual(row.contextImages.map((image) => [image.sourceKind, image.uploadId, image.filePath, image.title]), [
    ['uploaded', 'a b', '', 'source.png']
  ]);
  assert.equal(classifyMarkdownImageSource(upload), 'uploaded');
  assert.equal(buildMarkdownContextImage('a', upload).uploadId, 'a b');
});

test('ATX and Setext headings share the rich inline parser and keep legacy constructor behavior', () => {
  const lines = buildChatTextLines([
    '# **加粗** `代码` [链接](https://example.test/a_(b)) $x^2$',
    '##无空格标题',
    'Setext *one*',
    '===',
    'Setext ~~two~~',
    '---',
    '',
    '---',
    '###',
    '正文里的 # 不触发标题'
  ].join('\n'), 'heading');
  assert.equal(lines[0].explicitHeadingLevel, 1);
  assert.deepEqual(lines[0].runs.filter((run) => run.kind !== 'plain').map((run) => [run.kind, run.text]), [
    ['bold', '加粗'], ['inline_code', '代码'], ['link', '链接'], ['math', 'x²']
  ]);
  assert.equal(lines[0].runs.find((run) => run.isLink).effectiveTarget, 'https://example.test/a_(b)');
  assert.deepEqual(lines.map((line) => line.headingLevel), [1, 2, 1, 2, 0, 0, 0, 0]);
  assert.equal(lines[1].renderedText, '无空格标题');
  assert.equal(lines[4].isBlockGap, true);
  assert.equal(lines[5].plainText, '---');
  const legacy = new ChatTextLine('legacy', [new ChatInlineRun('heading', 'old', 4)], '', false);
  assert.equal(legacy.headingLevel, 4);
  assert.equal(new ChatInlineRun('link', 'https://old.test').effectiveTarget, 'https://old.test');
});

test('inline links distinguish display labels and destinations, including auto links and workspace paths', () => {
  const [line] = buildChatTextLines(String.raw`[a\[b\]c](https://example.test/a_(b)) <https://example.test/a> <mailto:a@example.test> [work](./notes/a%20b.md:42) [local](file:///project/a.md) [skill](kimi-code://skill/x)`, 'link');
  assert.deepEqual(line.runs.filter((run) => run.isLink).map((run) => [run.kind, run.text, run.effectiveTarget]), [
    ['link', 'a[b]c', 'https://example.test/a_(b)'],
    ['link', 'https://example.test/a', 'https://example.test/a'],
    ['link', 'mailto:a@example.test', 'mailto:a@example.test'],
    ['file', 'work', 'notes/a b.md'], ['file', 'local', '/project/a.md']
  ]);
  assert.equal(line.renderedText.endsWith(' skill'), true);
});

test('nested quotes, task list markers, emphasis, entity decoding and breaks produce readable prose', () => {
  const lines = buildChatTextLines([
    '>> - [ ] Open *italic* and _underscore_ with snake_case_var',
    '> - [x] ~~done~~ ==highlight== [^1]',
    '* [X] finished',
    '<details><summary>Summary</summary><br /><kbd>&lt;A&gt;</kbd>&nbsp;&amp;&quot;&#39;&apos;</details>',
    '<sup>2</sup><sub>3</sub>&mdash;&ndash;&hellip;&rarr;&larr;&times;&divide;&le;&ge;&ne;&#123;&#x1F600;',
    '`<br/> &amp;`<br>Next'
  ].join('\n'), 'prose');
  assert.deepEqual(lines.slice(0, 3).map((line) => [line.quoteDepth, line.listMarker, line.renderedText]), [
    [2, '☐', '☐ Open italic and underscore with snake_case_var'],
    [1, '☑', '☑ done highlight [1]'],
    [0, '☑', '☑ finished']
  ]);
  assert.deepEqual(lines[0].runs.filter((run) => run.isEmphasis).map((run) => [run.kind, run.text]), [
    ['italic', 'italic'], ['italic', 'underscore']
  ]);
  assert.deepEqual(lines[1].runs.filter((run) => run.isEmphasis).map((run) => run.kind), ['strikethrough', 'bold']);
  assert.deepEqual(lines.slice(3).map((line) => line.renderedText), [
    'Summary', '<A>\u00a0&"\'\'', '23—–…→←×÷≤≥≠{😀', '<br/> &amp;', 'Next'
  ]);
});

test('fences and inline code shield dollar signs and image syntax while table cells use rich inline runs', () => {
  const segments = splitChatText([
    'Code `$x$` then ``a ` $$not math$$``.',
    '~~~sh', 'echo "$$"', '![literal](file.png)', '```', '~~~',
    '$$\\boxed{x}$$',
    '| Name | Value |', '| --- | ---: |',
    '| [**link**](https://example.test/a_(b)) | *italic* &times; $x^2$<br>more |',
    '| ``a ` b|c`` | **bold** |'
  ].join('\n'));
  assert.deepEqual(segments.map((segment) => segment.kind), ['text', 'code', 'math', 'table']);
  assert.equal(buildChatTextLines(segments[0].content, 'code')[0].runs.filter((run) => run.kind === 'math').length, 0);
  assert.equal(segments[1].language, 'sh');
  assert.match(segments[1].content, /!\[literal\].*\n```/);
  assert.equal(segments[2].mathDisplay, '[x]');
  assert.deepEqual(segments[3].table.rows[0].cells[0].runs.map((run) => [run.kind, run.text]), [['link', 'link']]);
  assert.deepEqual(segments[3].table.rows[0].cells[1].runs.map((run) => [run.kind, run.text]), [
    ['italic', 'italic'], ['plain', ' × '], ['math', 'x²'], ['plain', '\nmore']
  ]);
  assert.equal(segments[3].table.rows[1].cells[0].runs[0].text, 'a ` b|c');
});

test('LaTeX consumes annotations and styles and renders arrays, relation commands and recognized operators', () => {
  assert.equal(formatLatexMath(String.raw`\displaystyle\color{red}{x}+\boxed{y}\tag{1}\label{eq:one}`), 'x+[y]  (1)');
  assert.equal(formatLatexMath(String.raw`\textcolor{blue}{\alpha}+\color{green}z\phantom{n}\hspace{2em}\vspace{1em}`), 'α+z');
  assert.equal(formatLatexMath(String.raw`\begin{array}{cc}a&b\\c&\binom{n}{k}\end{array}`, true), '[ a, b ]\n[ c, C(n, k) ]');
  assert.equal(formatLatexMath(String.raw`\begin{equation*}x\end{equation*} + \begin{gather}y\\z\end{gather}`, true), 'x + y\nz');
  assert.equal(formatLatexMath(String.raw`\begin{align*}x&=y\\z&=q\end{align*}`, true), 'x =y\nz =q');
  assert.equal(formatLatexMath(String.raw`\underbrace{a}_{b} \overbrace{a}^{b} \stackrel{a}{b} \overset{a}{b} \underset{a}{b}`),
    'a_(b) a^(b) b^(a) b^(a) b_(a)');
  assert.equal(formatLatexMath(String.raw`a\decorate{b}c + \sin x + \log{y} + t^{\unknown{2}}`), 'a b c + sin x + log y + t²');
  assert.equal(formatLatexMath(String.raw`\left(\alpha\right)\leftarrow\Bigg|\limits\notag`), '(α)←|');
});

test('ANSI cleanup strips CSI colors and OSC titles or hyperlinks with BEL, ST and C1 terminators', () => {
  const raw = '\u001b[31m红色\u001b[0m\u001b]0;title\u0007\n' +
    '\u001b]8;;https://example.test\u001b\\link\u001b]8;;\u001b\\\u009b2K\u009d0;other\u009c';
  assert.equal(stripAnsiCodes(raw), '红色\nlink');
  assert.equal(stripAnsiCodes('plain [31m and ]0;title'), 'plain [31m and ]0;title');
});


test('short trailing backslashes and punctuation-only selections round-trip through quote Markdown', () => {
  for (const [text, wireLabel] of [['a\\', 'a'], ['\\', '引用'], ['[]()', '引用'], ['\\'.repeat(20), '引用']]) {
    const raw = `${buildQuoteMarkdown(text, '对话消息')}\n下一条`;
    const [quote] = parseQuoteRefs(raw);
    assert.equal(quote.fullText, text);
    assert.equal(quote.label, wireLabel);
    assert.equal(stripQuoteMarkers(raw), '下一条');
  }
  assert.equal(quoteChipLabel(new QuoteRef('()', '对话消息', '', '')), '对话消息 · ()');
  assert.equal(quoteChipLabel(new QuoteRef('\\', '对话消息', '', '')), '对话消息 · \\');
  assert.equal(quoteChipLabel(new QuoteRef(' \t\r\n ', '对话消息', '', '')), '对话消息');
  assert.equal(quoteChipLabel(new QuoteRef('', '', '', '')), '引用内容');
  assert.equal(quoteChipLabel(new QuoteRef('', '', 'first\r\n  second\tword', '')), 'first second word');
  assert.equal(quoteChipLabel(new QuoteRef('abcdefghijklmnopqrstuvwxyz1234567890', '', '', '')),
    'abcdefghijklmnopqrstuvwxyz12…');
});

test('remote queue previews distinguish references, named attachments and ordinary text', () => {
  const quote = buildQuoteMarkdown('1234567890123456789012345678901234567890', '消息');
  const attachment = { type: 'file', fileId: 'up-1', name: 'named.pdf' };
  assert.equal(promptPreview({ content: [{ type: 'text', text: quote }] }),
    '引用：消息 · 123456789012345678901234567890123456…');
  assert.equal(promptPreview({ content: [{ type: 'text', text: quote }, attachment] }).startsWith('引用：'), true);
  assert.equal(promptPreview({ content: [attachment] }), '（仅包含附件）');
  assert.equal(promptPreview({ content: [{ type: 'text', text: `${quote}\n成稿\n请核对` }, attachment] }), '成稿 请核对');
  const long = buildQuoteMarkdown('a'.repeat(40), 's'.repeat(40));
  assert.equal(promptPreview({ content: [{ type: 'text', text: long }] }).length, 49);
});

test('combined emphasis and HTML anchors render readable text without stripping generics or code', () => {
  const lines = buildChatTextLines([
    '***both*** and __bold__ and __variable__suffix and snake__case__var',
    '<span class="x"><strong>text</strong></span> <T> a < b `<span>literal</span>`',
    '<a class="x" href="https://example.test/?a=1&amp;b=2"><span>linked &times;</span></a> ' +
      "<a href='mailto:mail@example.test'> mail </a>",
    '<a href="https://example.test/">multi\nline</a>',
    '<a href="javascript:alert(1)">readable</a>'
  ].join('\n'), 'emphasis');
  assert.deepEqual(lines[0].runs.filter((run) => run.isEmphasis).map((run) => [run.kind, run.text]), [
    ['bold_italic', 'both'], ['bold', 'bold']
  ]);
  assert.equal(lines[0].renderedText, 'both and bold and __variable__suffix and snake__case__var');
  assert.equal(lines[1].plainText, 'text <T> a < b <span>literal</span>');
  assert.deepEqual(lines[2].runs.filter((run) => run.isLink).map((run) => [run.text, run.effectiveTarget]), [
    ['linked ×', 'https://example.test/?a=1&b=2'], [' mail ', 'mailto:mail@example.test']
  ]);
  assert.equal(lines[3].runs[0].kind, 'link');
  assert.equal(lines[3].plainText, 'multi line');
  assert.equal(lines[4].runs[0].kind, 'plain');
  assert.equal(lines[4].plainText, 'readable');
});


test('session mentions round-trip the desktop label escapes and leave non-ASCII path characters intact', () => {
  const { buildSessionMentionMarkdown, parseSessionMentionRefs, stripSessionMentionMarkers } = network;
  const ref = { workspaceId: '中文 工作区', sessionId: '会话?#+1', title: '100% & <测试> [会话]\\x\r\n第二行', workspaceName: '工作区' };
  const marker = buildSessionMentionMarkdown(ref);
  assert.equal(marker, String.raw`[100%25 %26 %3C测试%3E \[会话\]\\x](kimi-code://session/中文%20工作区/会话%3F%23%2B1)`);
  const text = `开始\n${marker}\n后续\n\`${marker}\``;
  assert.deepEqual(parseSessionMentionRefs(text), [{ ...ref, title: '100% & <测试> [会话]\\x', workspaceName: '' }]);
  assert.equal(stripSessionMentionMarkers(text), `开始\n\n后续\n\`${marker}\``);
  assert.deepEqual(parseSessionMentionRefs('[broken](kimi-code://session//id) [query](kimi-code://session/w/s?x)'), []);
});

test('independent quote and attachment comments use the desktop format and read historical separators', () => {
  const { formatAttachmentCommentBlock, formatFileChipCommentMarkdown } = network;
  const quote = buildQuoteMarkdown('引用文本', '路径/a b.ets', '说明?&');
  assert.equal(quote, `[引用文本](${quoteScheme}引用文本?source=路径%2Fa%20b.ets?comment=说明%3F%26)`);
  const historical = quote.replace('?comment=', '&comment=');
  assert.deepEqual(parseQuoteRefs(historical), parseQuoteRefs(quote));
  assert.equal(stripQuoteMarkers(`${quote}\n${historical}\n正文`), '正文');
  assert.equal(formatAttachmentCommentBlock('图片.png', '  先看右上角\n'), '图片.png\n先看右上角');
  const file = formatFileChipCommentMarkdown('docs/api.ets', '', '核对这项');
  assert.deepEqual(parseQuoteRefs(file).map(({ fullText, source, comment }) => [fullText, source, comment]),
    [['docs/api.ets', 'docs/api.ets', '核对这项']]);
});


test('ordinary injected progress and unknown notices do not claim background task completion', () => {
  const wire = (category, type) => `<notification category="${category}" type="${type}">正在核对报告</notification>`;
  const rows = buildRows('chat', ['progress.update', 'future.notice', 'task.completed', 'task.failed'].map((type, ordinal) => {
    const message = Object.assign(new TurnItemState(), {
      type: 'user_message', itemId: type, status: 'ended', text: wire(ordinal === 0 ? 'progress' : 'task', type)
    });
    return Object.assign(new ConversationTurnState(), { turnId: `${ordinal}`, ordinal, status: 'ended', items: [message] });
  }));
  assert.deepEqual(rows.map((row) => [row.kind, row.noticeTitle, row.severity, row.text]), [
    ['notification', '进度更新', 'info', '正在核对报告'],
    ['notification', '通知', 'info', '正在核对报告'],
    ['notification', '后台任务已完成', 'info', '正在核对报告'],
    ['notification', '后台任务失败', 'error', '正在核对报告']
  ]);
});

test('empty internal remote prompts are hidden while metadata, attachments and skill text stay visible', () => {
  const emptyInternal = { promptId: 'goal-1', status: 'queued', content: [] };
  const blankText = { promptId: 'blank', status: 'queued', content: [{ type: 'text', text: ' \n\t ' }] };
  const reminder = { promptId: 'rem', status: 'queued', content: [{ type: 'text', text: '<system-reminder>internal</system-reminder>' }] };
  const taskNotice = {
    promptId: 'task:bash-1:killed',
    status: 'queued',
    content: [{ type: 'text', text: '<notification id="task:bash-1:killed" category="task" type="task.killed">killed</notification>' }]
  };
  const emptyCron = { promptId: 'cron-empty', status: 'queued', content: [{ type: 'text', text: '<cron-fire cron="0 * * * *"></cron-fire>' }] };
  for (const hidden of [emptyInternal, blankText, reminder, taskNotice, emptyCron]) {
    assert.equal(promptPreview(hidden), '');
    assert.equal(isVisibleRemotePrompt(hidden), false);
  }
  assert.equal(promptContentPreview([]), '');

  const metadataSkill = { promptId: 'skill-1', status: 'queued', content: [], metadataRawJson: '{"display_text":"/review"}' };
  assert.equal(promptPreview(metadataSkill), '/review');
  assert.equal(isVisibleRemotePrompt(metadataSkill), true);

  const imageOnly = { promptId: 'img-1', status: 'queued', content: [{ type: 'image', source: { kind: 'file', fileId: 'f1' }, name: 'shot.png' }] };
  assert.equal(promptPreview(imageOnly), '（仅包含附件）');
  assert.equal(isVisibleRemotePrompt(imageOnly), true);

  const markdownAttachment = { promptId: 'att-1', status: 'queued', content: [{ type: 'text', text: `![shot](${attachmentScheme}up-1)` }] };
  assert.equal(promptPreview(markdownAttachment), '（仅包含附件）');
  assert.equal(isVisibleRemotePrompt(markdownAttachment), true);

  const cronPrompt = { promptId: 'cron-1', status: 'queued', content: [{ type: 'text', text: '<cron-fire cron="0 * * * *"><prompt>整点巡检</prompt></cron-fire>' }] };
  assert.equal(promptPreview(cronPrompt), '整点巡检');
  assert.equal(isVisibleRemotePrompt(cronPrompt), true);
});

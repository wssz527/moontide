export const OFFLINE_SANDBOX_CSP: string =
  "default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; script-src 'none';";

export function sanitizeSvgMarkup(raw: string): string {
  return raw
    .replace(/<\?xml[\s\S]*?\?>/gi, '')
    .replace(/<!DOCTYPE[^>]*>/gi, '')
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<script\b[^>]*\/?>/gi, '')
    .replace(/<foreignObject\b[^>]*>[\s\S]*?<\/foreignObject>/gi, '')
    .replace(/<foreignObject\b[^>]*\/?>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(
      /(?:xlink:)?href\s*=\s*(?:"\s*(?:javascript|vbscript|data:text\/html)[^"]*"|'\s*(?:javascript|vbscript|data:text\/html)[^']*'|(?:\s*(?:javascript|vbscript|data:text\/html)[^\s>]*))/gi,
      ''
    );
}

function extractStyleBlocks(markup: string): string[] {
  const blocks: string[] = [];
  const styleRegex: RegExp = /<style\b[^>]*>[\s\S]*?<\/style>/gi;
  let match: RegExpExecArray | null = styleRegex.exec(markup);
  while (match !== null) {
    blocks.push(match[0]);
    match = styleRegex.exec(markup);
  }
  return blocks;
}

export function sanitizeHtmlMarkup(raw: string): string {
  const cleaned: string = raw
    .replace(/<script\b[^>]*>[\s\S]*?<\/script>/gi, '')
    .replace(/<script\b[^>]*\/?>/gi, '')
    .replace(/<iframe\b[^>]*>[\s\S]*?<\/iframe>/gi, '')
    .replace(/<iframe\b[^>]*\/?>/gi, '')
    .replace(/<object\b[^>]*>[\s\S]*?<\/object>/gi, '')
    .replace(/<object\b[^>]*\/?>/gi, '')
    .replace(/<embed\b[^>]*>/gi, '')
    .replace(/<meta\b[^>]*>/gi, '')
    .replace(/<base\b[^>]*>/gi, '')
    .replace(/\son[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, '')
    .replace(
      /(?:href|src|action|xlink:href)\s*=\s*(?:"\s*(?:javascript|vbscript|data:text\/html)[^"]*"|'\s*(?:javascript|vbscript|data:text\/html)[^']*'|(?:\s*(?:javascript|vbscript|data:text\/html)[^\s>]*))/gi,
      ''
    );
  const bodyMatch: RegExpExecArray | null = /<body\b[^>]*>([\s\S]*?)<\/body>/i.exec(cleaned);
  if (bodyMatch !== null) {
    const outsideBefore: string = cleaned.substring(0, bodyMatch.index);
    const outsideAfter: string = cleaned.substring(bodyMatch.index + bodyMatch[0].length);
    const styleBlocks: string[] = extractStyleBlocks(outsideBefore).concat(extractStyleBlocks(outsideAfter));
    if (styleBlocks.length > 0) {
      return `${styleBlocks.join('\n')}\n${bodyMatch[1]}`;
    }
    return bodyMatch[1];
  }
  return cleaned;
}

export function isBlankSandboxUrl(rawUrl: string): boolean {
  const normalized: string = rawUrl.trim().toLowerCase();
  return normalized.length === 0 || normalized === 'about:blank';
}

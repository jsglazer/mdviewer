// The preview page's script (see render-template.html): Markdown → sanitized DOM, plus the
// window.* functions the app calls.
// Guessing a code block's language tries every grammar, so it is skipped for long blocks.
const AUTO_HIGHLIGHT_MAX_CHARS = 20000;

const md = window.markdownit({
  html: true,
  linkify: true,
  typographer: true,
  highlight: function(code, lang) {
    if (lang && hljs.getLanguage(lang)) {
      try { return hljs.highlight(code, { language: lang }).value; } catch {}
    }
    // An empty result makes markdown-it show the code escaped and uncoloured.
    return code.length <= AUTO_HIGHLIGHT_MAX_CHARS ? hljs.highlightAuto(code).value : '';
  }
});

// ── Highlight (`==text==` → <mark>text</mark>) ───────────────────────────────
// markdown-it has no built-in `==`/`<mark>` syntax, so this registers the same
// paired-delimiter scan bold/italic use (via scanDelims), matching the
// markdown-it-mark plugin's approach rather than a naive regex that would also
// mangle `==` inside code spans or across escaped characters.
(function() {
  const MARKER = 0x3D; // '='

  function tokenizeMark(state, silent) {
    if (state.src.charCodeAt(state.pos) !== MARKER) return false;
    const scanned = state.scanDelims(state.pos, true);
    let len = scanned.length;
    if (len < 2) return false;
    if (silent) { state.pos += scanned.length; return true; }

    if (len % 2) {
      const token = state.push('text', '', 0);
      token.content = '=';
      len--;
    }

    for (let i = 0; i < len; i += 2) {
      const token = state.push('text', '', 0);
      token.content = '==';
      state.delimiters.push({
        marker: MARKER,
        length: 0,
        jump: i / 2,
        token: state.tokens.length - 1,
        end: -1,
        open: scanned.can_open,
        close: scanned.can_close
      });
    }

    state.pos += scanned.length;
    return true;
  }

  function postProcessMark(state, delimiters) {
    for (let i = 0; i < delimiters.length; i++) {
      const startDelim = delimiters[i];
      if (startDelim.marker !== MARKER || startDelim.end === -1) continue;
      const endDelim = delimiters[startDelim.end];

      let token = state.tokens[startDelim.token];
      token.type = 'mark_open';
      token.tag = 'mark';
      token.nesting = 1;
      token.markup = '==';
      token.content = '';

      token = state.tokens[endDelim.token];
      token.type = 'mark_close';
      token.tag = 'mark';
      token.nesting = -1;
      token.markup = '==';
      token.content = '';
    }
  }

  md.inline.ruler.before('emphasis', 'mark', tokenizeMark);
  md.inline.ruler2.before('emphasis', 'mark', function(state) {
    postProcessMark(state, state.delimiters);
    const tokensMeta = state.tokens_meta || [];
    for (let curr = 0; curr < tokensMeta.length; curr++) {
      if (tokensMeta[curr] && tokensMeta[curr].delimiters) {
        postProcessMark(state, tokensMeta[curr].delimiters);
      }
    }
    return true;
  });
})();

// Task list support. markdown-it puts a hidden `paragraph_open` between
// `list_item_open` and the `inline` token, so we look back past it. We strip only
// the matched "[x] " prefix from the first text child (not the whole child) so the
// rest of the label survives.
md.core.ruler.after('inline', 'task-lists', function(state) {
  const Token = state.Token;
  state.tokens.forEach(function(inlineTok, i) {
    if (inlineTok.type !== 'inline' || !inlineTok.children) return;
    let p = i - 1;
    if (state.tokens[p] && state.tokens[p].type === 'paragraph_open') p--;
    if (!state.tokens[p] || state.tokens[p].type !== 'list_item_open') return;
    const first = inlineTok.children[0];
    if (!first || first.type !== 'text') return;
    const match = first.content.match(/^\[([ xX])\]\s/);
    if (!match) return;
    const checked = match[1].toLowerCase() === 'x';
    first.content = first.content.slice(match[0].length);
    const checkbox = new Token('html_inline', '', 0);
    checkbox.content = '<input type="checkbox" disabled' + (checked ? ' checked' : '') + '> ';
    inlineTok.children.unshift(checkbox);
  });
});

// ── Obsidian-style callouts ──────────────────────────────────────────────────
// `> [!type] Title` / `> [!type]+ Title` (foldable, open) / `> [!type]- Title`
// (foldable, collapsed) blockquotes render as callout boxes, matching Obsidian's
// callout syntax. Runs right after block parsing (before inline), while a plain
// paragraph's content is still a raw string — the first line is the marker, any
// remaining lines/blocks are the callout body.
const CALLOUT_RE = /^\[!([A-Za-z][\w-]*)\]([+-]?)[ \t]*([^\n]*)\n?([\s\S]*)$/;
const CALLOUT_ICONS = {
  note: '📝', todo: '☑️', info: 'ℹ️',
  abstract: '📋', summary: '📋', tldr: '📋',
  tip: '💡', hint: '💡', important: '💡',
  success: '✅', check: '✅', done: '✅',
  question: '❓', help: '❓', faq: '❓',
  warning: '⚠️', caution: '⚠️', attention: '⚠️',
  failure: '❌', fail: '❌', missing: '❌',
  danger: '⚡', error: '⚡', bug: '🐛',
  example: '📑', quote: '💬', cite: '💬'
};

function _findBlockquoteClose(tokens, openIdx) {
  let depth = 1;
  for (let k = openIdx + 1; k < tokens.length; k++) {
    if (tokens[k].type === 'blockquote_open') depth++;
    else if (tokens[k].type === 'blockquote_close' && --depth === 0) return k;
  }
  return -1;
}

md.core.ruler.after('block', 'obsidian_callout', function(state) {
  const Token = state.Token;
  const tokens = state.tokens;
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].type !== 'blockquote_open') continue;
    if (!tokens[i + 1] || tokens[i + 1].type !== 'paragraph_open') continue;
    const inlineTok = tokens[i + 2];
    if (!inlineTok || inlineTok.type !== 'inline') continue;
    const m = CALLOUT_RE.exec(inlineTok.content);
    if (!m) continue;
    const closeIdx = _findBlockquoteClose(tokens, i);
    if (closeIdx === -1) continue;

    const type = m[1].toLowerCase();
    const collapsed = m[2] === '-';
    const foldable = m[2] !== '';
    const titleText = m[3].trim();
    const bodyRest = m[4];
    const level = tokens[i].level;
    const icon = CALLOUT_ICONS[type] || '📌';

    let cls = 'callout callout-' + type;
    if (foldable) cls += ' callout-foldable';
    if (collapsed) cls += ' callout-collapsed';
    tokens[i].attrJoin('class', cls);
    tokens[i].attrSet('data-callout', type);

    // Everything between the open/close tags: [paragraph_open, inline, paragraph_close, ...rest]
    let bodyTokens = tokens.slice(i + 1, closeIdx);
    if (bodyRest) {
      inlineTok.content = bodyRest;
    } else if (bodyTokens.length === 3) {
      bodyTokens = []; // marker-only callout, no body at all
    } else {
      bodyTokens = bodyTokens.slice(3); // drop the now-empty title paragraph, keep what follows
    }

    const replacement = [];
    function pushHtml(content) {
      const t = new Token('html_block', '', 0);
      t.content = content;
      t.level = level + 1;
      t.block = true;
      replacement.push(t);
    }
    pushHtml('<div class="callout-title"><div class="callout-icon">' + icon + '</div><div class="callout-title-inner">');
    if (titleText) {
      const titleTok = new Token('inline', '', 0);
      titleTok.content = titleText;
      titleTok.level = level + 2;
      titleTok.children = [];
      replacement.push(titleTok);
    } else {
      pushHtml(type.charAt(0).toUpperCase() + type.slice(1));
    }
    pushHtml('</div></div>');
    if (bodyTokens.length) {
      pushHtml('<div class="callout-content">');
      replacement.push(...bodyTokens);
      pushHtml('</div>');
    }

    tokens.splice(i + 1, closeIdx - (i + 1), ...replacement);
    // Deliberately no index skip here: a nested callout inside this one's body
    // (bodyTokens) still needs the outer loop to reach its blockquote_open.
  }
});

// Source map: stamp data-md-line on top-level block open/self-closing tokens
md.core.ruler.push('source_map', function(state) {
  state.tokens.forEach(function(tok) {
    if (tok.map && tok.level === 0 && tok.nesting !== -1) {
      tok.attrSet('data-md-line', String(tok.map[0]));
    }
  });
});

// KaTeX math as an inline-parser rule. It runs when the inline tokenizer reaches a
// `$`, so it sees the raw source: backslash escapes inside math (`\,` `\;` `\{` `\_`
// …) are never consumed by markdown-it's escape rule first. Code spans are parsed
// by the backtick rule before their `$` is ever reached, fenced blocks never go
// through the inline parser, and math may not contain a backtick (so a `$` before a
// code span can't pair with one inside it): math inside code stays literal. Inline
// `$…$` must hug its content (no inner leading/trailing space), so prose like
// "$5 to $10" is not matched. Display `$$…$$` may span lines, as in a block with the
// delimiters on their own lines. An escaped `\$` is a literal dollar sign.
const _mathDisplayRe = /\$\$((?:[^$`]|\$(?!\$))+?)\$\$/y;
const _mathInlineRe = /\$(?!\s)((?:[^$`\\]|\\[^`])+?)(?<!\s)\$/y;

function _tokenizeMath(state, silent) {
  if (state.src.charCodeAt(state.pos) !== 0x24 /* $ */) return false;
  const isDisplay = state.src.charCodeAt(state.pos + 1) === 0x24;
  const re = isDisplay ? _mathDisplayRe : _mathInlineRe;
  re.lastIndex = state.pos;
  const m = re.exec(state.src);
  if (!m || m.index + m[0].length > state.posMax || !m[1].trim()) return false;
  if (!silent) {
    const token = state.push(isDisplay ? 'math_display' : 'math_inline', 'math', 0);
    token.content = m[1].trim();
    token.markup = isDisplay ? '$$' : '$';
  }
  state.pos += m[0].length;
  return true;
}

function _renderMath(tex, displayMode) {
  try { return katex.renderToString(tex, { displayMode, throwOnError: false }); }
  catch (e) {   // leave malformed math as literal text
    const d = displayMode ? '$$' : '$';
    return md.utils.escapeHtml(d + tex + d);
  }
}

md.inline.ruler.before('escape', 'math', _tokenizeMath);
// Math is rendered to a placeholder and filled in after sanitizing: DOMPurify would drop parts
// of KaTeX's MathML, and KaTeX's own output (trust: false) needs no sanitizing.
let _mathHtml = [];
function _mathPlaceholder(html) {
  return '<span data-md-math="' + (_mathHtml.push(html) - 1) + '"></span>';
}
md.renderer.rules.math_inline = function(tokens, idx) { return _mathPlaceholder(_renderMath(tokens[idx].content, false)); };
md.renderer.rules.math_display = function(tokens, idx) { return _mathPlaceholder(_renderMath(tokens[idx].content, true)); };

// ── Sanitizing ──────────────────────────────────────────────────────────────
// Raw HTML in a document is kept but cleaned: scripts, event handlers, frames and links with
// unusual schemes are removed. <style> and <form> go too, so a document can't restyle or fake
// the viewer. The Content-Security-Policy in render-template.html is the second line of defence.
const SANITIZE_OPTIONS = { FORBID_TAGS: ['style', 'form'], RETURN_DOM_FRAGMENT: true };

// True for "img/a.png"; false for "https:…", "data:…", "/abs", "//host" and "#id".
function _isRelative(url) {
  return url !== '' && !/^(?:[a-z][a-z0-9+.-]*:|\/|#)/i.test(url);
}

// Relative images are served from the document's folder by ImageSchemeHandler. Any existing
// percent-encoding is normalised, so "my image.png" and "my%20image.png" are the same file.
function _imageURL(url) {
  url = url.trim();
  if (!_isRelative(url)) return url;
  let path = url;
  try { path = decodeURIComponent(url); } catch (e) {}
  return 'mdview-img://local/' + path.split('/').map(encodeURIComponent).join('/');
}

// Runs on each element while it is still in DOMPurify's inert document, so nothing is
// requested from the original path. Covers Markdown images and raw <img>/<source> alike.
DOMPurify.addHook('afterSanitizeAttributes', function(node) {
  if (node.nodeName !== 'IMG' && node.nodeName !== 'SOURCE') return;
  if (node.hasAttribute('src')) node.setAttribute('src', _imageURL(node.getAttribute('src')));
  if (node.hasAttribute('srcset')) {
    node.setAttribute('srcset', node.getAttribute('srcset').replace(
      /(^|,\s+)([^\s,]+)/g, function(_, lead, url) { return lead + _imageURL(url); }));
  }
});

function _sanitize(html) {
  const fragment = DOMPurify.sanitize(html, SANITIZE_OPTIONS);
  fragment.querySelectorAll('[data-md-math]').forEach(function(el) {
    el.outerHTML = _mathHtml[Number(el.getAttribute('data-md-math'))] || '';
  });
  return fragment;
}

// Heading ID generation — reset per render
let _headingIdCount = {};

// Shared selector for h1-h6 (keep in sync across getHeadings / active tracking)
const HEADING_SEL = '#content h1,#content h2,#content h3,#content h4,#content h5,#content h6';

function _makeHeadingId(rawText) {
  // \p{L}\p{N} keeps accented/CJK/Cyrillic letters; ASCII-only \w dropped them all.
  const slug = rawText.toLowerCase()
    .replace(/[^\p{L}\p{N}\s-]/gu, '').trim()
    .replace(/\s+/g, '-').slice(0, 50);
  const base = slug ? 'h-' + slug : 'heading';
  _headingIdCount[base] = (_headingIdCount[base] || 0) + 1;
  return _headingIdCount[base] === 1 ? base : base + '-' + _headingIdCount[base];
}

const _origHeadingOpen = md.renderer.rules.heading_open;
md.renderer.rules.heading_open = function(tokens, idx, options, env, self) {
  const tok = tokens[idx];
  const inline = tokens[idx + 1];
  const rawText = inline ? inline.content.replace(/[*_`~]+/g, '') : '';
  tok.attrSet('id', _makeHeadingId(rawText));
  return _origHeadingOpen
    ? _origHeadingOpen(tokens, idx, options, env, self)
    : self.renderToken(tokens, idx, options);
};

// ── YAML frontmatter ────────────────────────────────────────────────────────
// Frontmatter (a --- / key: value / --- block at the very top of the file) is
// not part of the Markdown spec — CommonMark has no concept of it, so without
// this, `---` parses as two thematic breaks (<hr>) with the key/value lines
// squashed into one soft-wrapped paragraph between them. This is a display
// concern only: it's rendered as a distinct metadata block, not parsed as YAML
// or acted on, so no bundled YAML library is needed.
const FRONTMATTER_RE = /^---\r?\n([\s\S]*?)\r?\n(?:---|\.\.\.)[ \t]*\r?\n?/;

function _escapeHtml(s) {
  return s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
}

function _renderFrontmatter(yaml) {
  const lines = yaml.split(/\r?\n/).map(function(line) {
    const escaped = _escapeHtml(line);
    // Cosmetic only: bold a leading "key:" so the block reads like metadata,
    // not a real YAML parse — a value line that happens to match is harmless.
    const m = escaped.match(/^(\s*)([A-Za-z0-9_.-]+:)(\s|$)/);
    return m ? m[1] + '<strong>' + m[2] + '</strong>' + escaped.slice(m[0].length) : escaped;
  });
  return '<pre class="md-frontmatter" data-md-line="0"><code>' + lines.join('\n') + '</code></pre>';
}

function render(markdown) {
  _headingIdCount = {};
  _mathHtml = [];
  let body = markdown;
  let frontmatterHtml = '';
  const m = FRONTMATTER_RE.exec(markdown);
  // Require the first captured line to look like "key: ..." so a document that
  // deliberately opens with a plain horizontal rule isn't swallowed as metadata.
  if (m && /^[^\s:][^:\n]*:/.test(m[1])) {
    frontmatterHtml = _renderFrontmatter(m[1]);
    // Pad with as many blank lines as the frontmatter consumed, rather than just
    // slicing it off, so `data-md-line` on the rest of the document still lines
    // up with the original file (line numbers, "Jump to New" scroll-to-change).
    const consumedLines = (m[0].match(/\n/g) || []).length;
    body = '\n'.repeat(consumedLines) + markdown.slice(m[0].length);
  }
  document.getElementById('content').replaceChildren(_sanitize(frontmatterHtml + md.render(body)));
}

// Links to local files are resolved by the app against the document's folder (this page lives in
// the app bundle). It opens Markdown files in mdview and only reveals anything else in Finder.
document.addEventListener('click', function(e) {
  const link = e.target.closest && e.target.closest('a[href]');
  const href = link ? (link.getAttribute('href') || '').trim() : '';
  if (!_isRelative(href) && !/^\/(?!\/)/.test(href)) return;
  e.preventDefault();
  try { window.webkit.messageHandlers.openLocalLink.postMessage(href); } catch (err) {}
});

// Click a foldable callout's title bar to toggle it collapsed/expanded.
// Delegated on document so it survives render() replacing #content's children.
document.addEventListener('click', function(e) {
  const title = e.target.closest && e.target.closest('.callout-title');
  if (!title) return;
  const callout = title.closest('.callout.callout-foldable');
  if (callout) callout.classList.toggle('callout-collapsed');
});

// ── Line numbers ────────────────────────────────────────────────────────────
let _lineNumbers = false;

function _applyLineNumbers() {
  if (_lineNumbers) {
    document.body.classList.add('line-numbers');
    document.querySelectorAll('#content [data-md-line]').forEach(function(el) {
      if (el.querySelector(':scope > .line-num')) return;
      var span = document.createElement('span');
      span.className = 'line-num';
      span.setAttribute('aria-hidden', 'true');
      span.textContent = el.getAttribute('data-md-line');
      el.insertBefore(span, el.firstChild);
    });
  } else {
    document.body.classList.remove('line-numbers');
    document.querySelectorAll('.line-num').forEach(function(el) { el.remove(); });
  }
}

window.setLineNumbers = function(enabled) {
  _lineNumbers = enabled;
  _applyLineNumbers();
};

// Returns inline stylesheet rules only (the template styles + any user CSS).
// External sheets (highlight.js, katex) are skipped — too large to be useful.
window.getDocumentCSS = function() {
  var parts = [];
  try {
    Array.from(document.styleSheets).forEach(function(sheet) {
      if (sheet.href) return;
      try {
        Array.from(sheet.cssRules || []).forEach(function(rule) {
          parts.push(rule.cssText);
        });
      } catch(e) {}
    });
  } catch(e) {}
  return parts.join('\n\n');
};

// Called from Swift
window.setMarkdown = function(markdown) {
  render(markdown);
  _applyLineNumbers();
  _scheduleHeadingNotify();
};

// Return JSON array of {level, text, id} for h1-h5 headings
window.getHeadings = function() {
  const items = [];
  document.querySelectorAll(HEADING_SEL).forEach(function(el) {
    items.push({ level: parseInt(el.tagName[1], 10), text: el.textContent.trim(), id: el.id });
  });
  return JSON.stringify(items);
};

// Scroll to first block element at or after the given 0-based source line
window.scrollToNewContent = function(line) {
  const all = Array.from(document.querySelectorAll('[data-md-line]'));
  let target = null;
  for (let i = 0; i < all.length; i++) {
    if (parseInt(all[i].getAttribute('data-md-line'), 10) >= line) { target = all[i]; break; }
  }
  if (!target && all.length > 0) target = all[all.length - 1];
  if (target) target.scrollIntoView({ behavior: 'smooth', block: 'start' });
};

// Scroll so the last block element is centred in the viewport
window.scrollToBottom = function() {
  const content = document.getElementById('content');
  const last = content ? content.lastElementChild : null;
  // Centre a short last block; a tall one (a long list being appended to) is
  // scrolled to its end, or the newest lines would sit below the window.
  const tall = last && last.getBoundingClientRect().height > window.innerHeight / 2;
  if (last) last.scrollIntoView({ behavior: 'smooth', block: tall ? 'end' : 'center' });
  else window.scrollTo({ top: document.body.scrollHeight, behavior: 'smooth' });
};

// Scroll a heading into view by its id attribute, and briefly highlight the
// heading line using the same colour the Outline uses for the current entry.
let _headingHighlightTimer = null;
window.scrollToHeading = function(id) {
  const el = document.getElementById(id);
  if (!el) return;
  el.scrollIntoView({ behavior: 'smooth', block: 'start' });
  // Clear any prior highlight, then re-apply so repeated clicks re-flash.
  document.querySelectorAll('.md-heading-active').forEach(function(e) {
    e.classList.remove('md-heading-active');
  });
  if (_headingHighlightTimer) clearTimeout(_headingHighlightTimer);
  void el.offsetWidth;  // force reflow so the transition restarts on re-click
  el.classList.add('md-heading-active');
  _headingHighlightTimer = setTimeout(function() {
    el.classList.remove('md-heading-active');
  }, 2000);
};

// Keyboard navigation helpers (called from Swift key handlers)
window.scrollToTop = function() {
  window.scrollTo({ top: 0, behavior: 'smooth' });
};
window.scrollToEnd = function() {
  window.scrollTo({ top: document.body.scrollHeight, behavior: 'smooth' });
};
window.scrollPageUp = function() {
  window.scrollBy({ top: -window.innerHeight * 0.9, behavior: 'smooth' });
};
window.scrollPageDown = function() {
  window.scrollBy({ top: window.innerHeight * 0.9, behavior: 'smooth' });
};

// ── Active heading tracking ─────────────────────────────────────────────────
function _getActiveHeadingIds(referenceEl) {
  const headings = Array.from(document.querySelectorAll(HEADING_SEL));
  if (!headings.length) return [];

  let activeIdx = -1;
  if (referenceEl) {
    for (let i = 0; i < headings.length; i++) {
      // DOCUMENT_POSITION_FOLLOWING means headings[i] comes after referenceEl → stop
      if (referenceEl.compareDocumentPosition(headings[i]) & Node.DOCUMENT_POSITION_FOLLOWING) break;
      activeIdx = i;
    }
  } else {
    const mid = window.innerHeight / 2;
    for (let i = 0; i < headings.length; i++) {
      if (headings[i].getBoundingClientRect().top <= mid) activeIdx = i;
    }
  }

  if (activeIdx < 0) return [];

  const activeHeading = headings[activeIdx];
  const activeLevel = parseInt(activeHeading.tagName[1], 10);
  const ids = [activeHeading.id];

  // Walk back to collect nearest ancestor at each level above activeLevel
  let neededLevel = activeLevel - 1;
  for (let i = activeIdx - 1; i >= 0 && neededLevel >= 1; i--) {
    const level = parseInt(headings[i].tagName[1], 10);
    if (level <= neededLevel) {
      ids.push(headings[i].id);
      neededLevel = level - 1;
    }
  }

  return ids;
}

function _postActiveHeadings(referenceEl) {
  try {
    const ids = _getActiveHeadingIds(referenceEl);
    window.webkit.messageHandlers.activeHeadings.postMessage(JSON.stringify(ids));
  } catch(e) {}
}

let _headingNotifyTimer = null;
function _scheduleHeadingNotify() {
  if (_headingNotifyTimer) clearTimeout(_headingNotifyTimer);
  _headingNotifyTimer = setTimeout(function() { _postActiveHeadings(null); }, 80);
}
window.addEventListener('scroll', _scheduleHeadingNotify, { passive: true });

// ── Find / highlight ────────────────────────────────────────────────────────
let _findMarks = [];
let _activeMarkIndex = -1;

function _clearFind() {
  // Replace each <mark> with its plain text, then normalise adjacent text nodes
  _findMarks.forEach(function(mark) {
    const parent = mark.parentNode;
    if (!parent) return;
    parent.replaceChild(document.createTextNode(mark.textContent), mark);
    parent.normalize();
  });
  _findMarks.length = 0;
  _activeMarkIndex = -1;
}

window.clearFind = _clearFind;

window.findText = function(query) {
  _clearFind();
  if (!query) return '[]';

  const lowerQuery = query.toLowerCase();
  const results = [];
  let matchIndex = 0;

  const content = document.getElementById('content');
  const walker = document.createTreeWalker(content, NodeFilter.SHOW_TEXT, null);

  // Collect all text nodes first (modifying DOM during walk breaks the iterator)
  const textNodes = [];
  let n;
  while ((n = walker.nextNode())) textNodes.push(n);

  // 2-word context, drawing from neighbouring text nodes when the match sits at
  // a node boundary (detached nodes keep their textContent, so this is safe even
  // after earlier nodes have been replaced).
  function ctxBefore(nodeIdx, localBefore) {
    let words = localBefore.trim().split(/\s+/).filter(Boolean);
    for (let j = nodeIdx - 1; j >= 0 && words.length < 2; j--) {
      words = textNodes[j].textContent.trim().split(/\s+/).filter(Boolean).concat(words);
    }
    return words.slice(-2).join(' ');
  }
  function ctxAfter(nodeIdx, localAfter) {
    let words = localAfter.trim().split(/\s+/).filter(Boolean);
    for (let j = nodeIdx + 1; j < textNodes.length && words.length < 2; j++) {
      words = words.concat(textNodes[j].textContent.trim().split(/\s+/).filter(Boolean));
    }
    return words.slice(0, 2).join(' ');
  }

  for (let ni = 0; ni < textNodes.length; ni++) {
    const textNode = textNodes[ni];
    const text = textNode.textContent;
    const lower = text.toLowerCase();
    const positions = [];
    let pos = 0;
    while ((pos = lower.indexOf(lowerQuery, pos)) !== -1) { positions.push(pos); pos += lowerQuery.length; }
    if (!positions.length) continue;

    const frag = document.createDocumentFragment();
    let lastEnd = 0;

    for (const start of positions) {
      const end = start + query.length;
      if (start > lastEnd) frag.appendChild(document.createTextNode(text.slice(lastEnd, start)));

      const mark = document.createElement('mark');
      mark.id = 'find-' + matchIndex;
      mark.className = 'find-result';
      mark.textContent = text.slice(start, end);
      frag.appendChild(mark);
      _findMarks.push(mark);

      results.push({
        index: matchIndex,
        before: ctxBefore(ni, text.slice(0, start)),
        match: text.slice(start, end),
        after: ctxAfter(ni, text.slice(end))
      });
      matchIndex++;
      lastEnd = end;
    }
    if (lastEnd < text.length) frag.appendChild(document.createTextNode(text.slice(lastEnd)));
    textNode.parentNode.replaceChild(frag, textNode);
  }

  return JSON.stringify(results);
};

window.scrollToMatch = function(index) {
  if (_activeMarkIndex >= 0) {
    const prev = document.getElementById('find-' + _activeMarkIndex);
    if (prev) prev.classList.remove('active');
  }
  const el = document.getElementById('find-' + index);
  if (el) {
    el.classList.add('active');
    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    _activeMarkIndex = index;
    _postActiveHeadings(el);
  }
};

// ── Print mode ──────────────────────────────────────────────────────────────
// Called once by PrintRenderer on the off-screen print WebView. Switches the
// document to the ink-on-white palette and, when asked, spells out link targets
// after each link (a printed link is not clickable).
let _printFontsReady = false;

window.setPrintMode = function(opts) {
  document.body.classList.add('print-mode');
  // Re-arm after the content and print palette are in place, so this tracks the
  // fonts *this* document needs rather than whatever the empty template loaded.
  _printFontsReady = false;
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(function() { _printFontsReady = true; });
  } else {
    _printFontsReady = true;
  }
  document.querySelectorAll('#content span.md-print-url').forEach(function(el) { el.remove(); });
  if (!opts || !opts.linkURLs) return;
  document.querySelectorAll('#content a[href]').forEach(function(a) {
    const href = a.getAttribute('href') || '';
    // In-page anchors and links that already read as their own URL add nothing.
    if (!href || href.charAt(0) === '#' || a.textContent.trim() === href) return;
    const span = document.createElement('span');
    span.className = 'md-print-url';
    span.textContent = ' (' + href + ')';
    a.parentNode.insertBefore(span, a.nextSibling);
  });
};

// True once fonts have settled and every referenced image has loaded — images
// arrive asynchronously via the custom scheme handler, and paginating early
// leaves blank boxes and reflowed text.
window.printReady = function() {
  if (!_printFontsReady) return false;
  const imgs = Array.prototype.slice.call(document.images);
  for (let i = 0; i < imgs.length; i++) {
    if (!imgs[i].complete) return false;
  }
  return true;
};

// Full laid-out document height, used to size the print view before pagination.
window.contentHeight = function() {
  return Math.max(document.body.scrollHeight, document.documentElement.scrollHeight);
};

// ── Source-line scroll sync (editor) ────────────────────────────────────────
// Maps between the viewport top and a fractional 0-based source line using the
// data-md-line stamps on top-level blocks, interpolating between neighbouring
// blocks. Scroll positions are only posted when the host registered a
// `previewScroll` handler, so the viewer is unaffected.
const _SCROLL_QUIET_MS = 200;
let _ignoreScrollUntil = 0;
let _scrollFrame = 0;

function _lineBlocks() {
  const out = [];
  document.querySelectorAll('#content > [data-md-line]').forEach(function(el) {
    out.push({ line: parseInt(el.getAttribute('data-md-line'), 10), top: el.getBoundingClientRect().top + window.scrollY });
  });
  return out;
}

window.getTopLine = function() {
  const blocks = _lineBlocks();
  if (!blocks.length) return 0;
  const y = window.scrollY;
  if (y <= blocks[0].top) return blocks[0].line * (blocks[0].top > 0 ? y / blocks[0].top : 0);
  for (let i = 0; i < blocks.length; i++) {
    const a = blocks[i];
    const b = blocks[i + 1];
    if (!b) {
      const end = document.documentElement.scrollHeight;
      return a.line + (end > a.top ? Math.min((y - a.top) / (end - a.top), 1) : 0);
    }
    if (y < b.top) {
      const span = b.top - a.top;
      return a.line + (span > 0 ? (y - a.top) / span * (b.line - a.line) : 0);
    }
  }
  return blocks[blocks.length - 1].line;
};

window.scrollToLine = function(line) {
  const blocks = _lineBlocks();
  let y = 0;
  if (blocks.length) {
    if (line <= blocks[0].line) {
      y = blocks[0].line > 0 ? blocks[0].top * (line / blocks[0].line) : 0;
    } else {
      y = blocks[blocks.length - 1].top;
      for (let i = 0; i < blocks.length - 1; i++) {
        const a = blocks[i];
        const b = blocks[i + 1];
        if (line < b.line) {
          y = a.top + (b.top - a.top) * ((line - a.line) / Math.max(b.line - a.line, 1));
          break;
        }
      }
    }
  }
  _ignoreScrollUntil = Date.now() + _SCROLL_QUIET_MS;
  window.scrollTo(0, Math.max(0, y));
};

// Source line of a heading, for moving the editor when an Outline entry is clicked.
window.headingLine = function(id) {
  let el = document.getElementById(id);
  while (el && el.parentElement && el.parentElement.id !== 'content') el = el.parentElement;
  return el && el.hasAttribute('data-md-line') ? parseInt(el.getAttribute('data-md-line'), 10) : -1;
};

// Re-render without the view jumping: render() replaces #content's children, so pin
// the same source line to the top of the viewport afterwards.
window.setMarkdownKeepingLine = function(markdown) {
  const line = window.getTopLine();
  window.setMarkdown(markdown);
  window.scrollToLine(line);
};

window.addEventListener('scroll', function() {
  if (_scrollFrame) return;
  _scrollFrame = requestAnimationFrame(function() {
    _scrollFrame = 0;
    if (Date.now() < _ignoreScrollUntil) return;
    try {
      window.webkit.messageHandlers.previewScroll.postMessage(window.getTopLine());
    } catch (e) {}
  });
}, { passive: true });

// Inject or update custom user CSS in <head>
let _userCSS = null;  // kept here, not looked up by id, so a document can't stand in for it
window.setCustomCSS = function(css) {
  if (!_userCSS) {
    _userCSS = document.createElement('style');
    _userCSS.id = 'user-css';
    document.head.appendChild(_userCSS);
  }
  _userCSS.textContent = css;
};

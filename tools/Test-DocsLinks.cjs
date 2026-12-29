'use strict';

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');
const MarkdownIt = require('./markdownlint/node_modules/markdown-it');

const root = execFileSync('git', ['rev-parse', '--show-toplevel'], { encoding: 'utf8' }).trim();
const files = execFileSync('git', ['-C', root, 'ls-files', '-z', '--', '*.md'], { encoding: 'utf8' })
  .split('\0').filter((file) => file && !file.startsWith('docs/templates/'));
const md = new MarkdownIt({ html: true });
const parsed = new Map();
const errors = [];

function document(file) {
  if (parsed.has(file)) return parsed.get(file);
  const tokens = md.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''), {});
  const anchors = new Set();
  const counts = new Map();
  for (let i = 0; i < tokens.length; i++) {
    if (tokens[i].type !== 'heading_open') continue;
    const inline = tokens[i + 1];
    let title = '';
    for (const child of inline.children || []) {
      if (['text', 'code_inline', 'image'].includes(child.type)) title += child.content;
    }
    const slug = title.toLowerCase().replace(/[\p{P}\p{S}]/gu, (c) => c === '-' || c === '_' ? c : '')
      .replace(/ /g, '-');
    const count = counts.get(slug) || 0;
    counts.set(slug, count + 1);
    anchors.add(count ? `${slug}-${count}` : slug);
  }
  for (const match of fs.readFileSync(file, 'utf8').matchAll(/<(?:a|div|span)\b[^>]*\bid=["']([^"']+)["']/gi)) {
    anchors.add(match[1]);
  }
  const result = { tokens, anchors };
  parsed.set(file, result);
  return result;
}

function check(source, url, line) {
  if (!url || /^(?:[a-z][a-z0-9+.-]*:|\/\/)/i.test(url)) return;
  const [withoutQuery, anchor] = url.split('#', 2);
  const relative = decodeURIComponent(withoutQuery.split('?', 1)[0]);
  let target = relative ? path.resolve(path.dirname(source), relative) : source;
  if (fs.existsSync(target) && fs.statSync(target).isDirectory()) {
    if (!anchor) return;
    target = path.join(target, 'README.md');
  }
  if (!fs.existsSync(target)) {
    errors.push(`${path.relative(root, source)}:${line}: missing ${url}`);
    return;
  }
  if (anchor && path.extname(target).toLowerCase() === '.md') {
    const wanted = decodeURIComponent(anchor).toLowerCase();
    if (!document(target).anchors.has(wanted)) {
      errors.push(`${path.relative(root, source)}:${line}: missing anchor ${url}`);
    }
  }
}

for (const relative of files) {
  const file = path.join(root, relative);
  for (const token of document(file).tokens) {
    if (token.type === 'html_block') {
      for (const match of token.content.matchAll(/<(?:a|img)\b[^>]*?\b(?:href|src)\s*=\s*["']([^"']+)["']/gi)) {
        check(file, match[1], token.map ? token.map[0] + 1 : '?');
      }
    }
    if (token.type !== 'inline') continue;
    const line = token.map ? token.map[0] + 1 : '?';
    for (const child of token.children || []) {
      if (child.type === 'link_open') check(file, child.attrGet('href'), line);
      if (child.type === 'image') check(file, child.attrGet('src'), line);
      if (child.type === 'html_inline') {
        for (const match of child.content.matchAll(/<(?:a|img)\b[^>]*?\b(?:href|src)\s*=\s*["']([^"']+)["']/gi)) {
          check(file, match[1], line);
        }
      }
    }
  }
}
for (const error of errors) console.error(error);
console.log(`Checked ${files.length} tracked Markdown files; ${errors.length} link or anchor issue(s).`);
if (errors.length) process.exitCode = 1;

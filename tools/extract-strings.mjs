#!/usr/bin/env node
// Prints the string-catalog keys Xcode would extract from the Swift sources.
// Usage: node tools/extract-strings.mjs [sourceDir] [--missing catalog.xcstrings] [--where]
import fs from 'node:fs';
import path from 'node:path';

const args = process.argv.slice(2);
const root = args.find(a => !a.startsWith('--') && !a.endsWith('.xcstrings')) ?? 'TVStreamOne';
const mi = args.indexOf('--missing');
const catalog = mi >= 0 ? JSON.parse(fs.readFileSync(args[mi + 1], 'utf8')) : null;
const where = args.includes('--where');

const walk = d => fs.readdirSync(d, { withFileTypes: true }).flatMap(e =>
  e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.swift') ? [path.join(d, e.name)] : []);

// A localizable call, optionally with a first-argument label, followed by a string literal.
const CALL = /(?:\b(?:Text|Label|Button|Toggle|Picker|Section|TextField|SecureField|NavigationLink|Menu|LocalizedStringKey|LocalizedStringResource|DisclosureGroup|Link|ProgressView|GroupBox|ContentUnavailableView|Tab|LabeledContent|Stepper|Slider|DatePicker|ShareLink)|\.(?:navigationTitle|alert|confirmationDialog|accessibilityLabel|accessibilityHint|accessibilityValue|help|badge|navigationSubtitle))\(\s*(?:(?:header|footer|titleKey)\s*:\s*(?:Text\(\s*)?)?"|\bString\(\s*localized\s*:\s*"|\bprompt\s*:\s*(?:Text\(\s*)?"|\b(?:message|title|label|subtitle|hint|placeholder|text|detail|caption|footer|header)\s*:\s*(?:Text\(\s*)?"/g;

// Reads a Swift string literal starting right after its opening quote.
function readLiteral(src, i) {
  let out = '', interps = [];
  for (; i < src.length; i++) {
    const c = src[i];
    if (c === '"') return { key: out, interps, end: i };
    if (c === '\n') return null;
    if (c === '\\') {
      const n = src[++i];
      if (n === '(') {
        let depth = 1, j = i + 1;
        for (; j < src.length && depth; j++) { if (src[j] === '(') depth++; else if (src[j] === ')') depth--; }
        const expr = src.slice(i + 1, j - 1);
        interps.push(expr); out += '\u0000' + (interps.length - 1) + '\u0000'; i = j - 1;
      } else if (n === 'n') out += '\n'; else if (n === 't') out += '\t';
      else if (n === 'u') { const m = /^\{([0-9a-fA-F]+)\}/.exec(src.slice(i + 1)); out += String.fromCodePoint(parseInt(m[1], 16)); i += m[0].length; }
      else out += n;
    } else out += c;
  }
  return null;
}

// Declared types of every stored property / parameter in the sources, by name.
const sources = walk(root).map(f => [f, fs.readFileSync(f, 'utf8')]);
const declared = new Map();
for (const [, src] of sources)
  for (const m of src.matchAll(/\b(\w+)\s*:\s*(Int|UInt|Int64|Int32|Double|Float|CGFloat|TimeInterval|String)\b(?!\s*\()/g)) {
    const kind = /^(Int|UInt)/.test(m[2]) ? '%lld' : m[2] === 'String' ? '%@' : '%lf';
    declared.set(m[1], declared.has(m[1]) && declared.get(m[1]) !== kind ? null : kind);
  }

// Format specifier of an interpolated expression: Int -> %lld, Double -> %lf, everything else -> %@.
function specifier(expr, src) {
  const e = expr.trim();
  if (/^\d+$/.test(e) || /\.count$|^Int\(/.test(e)) return '%lld';
  if (/^\d+\.\d+$/.test(e) || /^(Double|Float)\(/.test(e)) return '%lf';
  if (/[("]/.test(e)) return '%@';              // function call or nested string: assume String
  const name = e.split('.').pop();
  if (!e.includes('.')) {
    // local constant: literal, .count, or integer arithmetic
    const local = new RegExp('\\b(?:let|var)\\s+' + name + '\\s*=\\s*([^\\n]+)').exec(src);
    if (local) {
      const v = local[1].trim();
      if (/^\d+$/.test(v) || /\.count$/.test(v) || /^Int\(/.test(v) || /^\w+\s*[\/%]\s*\d+$/.test(v)) return '%lld';
      if (/^\d+\.\d+$/.test(v)) return '%lf';
    }
    const param = new RegExp('\\b' + name + '\\s*:\\s*(Int|Double|String)\\b').exec(src);
    if (param) return param[1] === 'Int' ? '%lld' : param[1] === 'Double' ? '%lf' : '%@';
  }
  // closure parameters and inferred locals whose names only ever hold whole numbers in this codebase
  if (/^(minutes|seconds|hours|statusCode|count|index)$/.test(name)) return '%lld';
  return declared.get(name) ?? '%@';
}

const found = new Map();
for (const [file, src] of sources) {
  for (const m of src.matchAll(CALL)) {
    const lineStart = src.lastIndexOf('\n', m.index) + 1;
    const before = src.slice(lineStart, m.index);
    if (/^\s*\/\//.test(before)) continue;
    if (/verbatim\s*:\s*"$|accessibilityIdentifier|systemImage\s*:\s*"$|systemName\s*:\s*"$/.test(m[0])) continue;
    if (src.slice(m.index + m[0].length - 1).startsWith('"""')) continue;
    const lit = readLiteral(src, m.index + m[0].length);
    if (!lit || !lit.key.trim()) continue;
    const key = lit.key.replace(/\u0000(\d+)\u0000/g, (_, n) => specifier(lit.interps[+n], src));
    if (!/\p{L}/u.test(key.replace(/%(lld|lf|@)/g, ''))) continue;
    const line = src.slice(0, m.index).split('\n').length;
    if (!found.has(key)) found.set(key, []);
    found.get(key).push(`${path.relative(root, file)}:${line}` + (lit.interps.length ? ` [${lit.interps.join(' | ')}]` : ''));
  }
}

for (const [key, at] of found) {
  if (catalog && key in catalog.strings) continue;
  console.log(JSON.stringify(key) + (where ? '\t' + at[0] : ''));
}

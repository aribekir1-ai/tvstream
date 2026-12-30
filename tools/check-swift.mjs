// Cheap structural lint for the Swift sources (there is no Swift compiler on
// the authoring machine). Fails on:
//   - empty files
//   - unbalanced (), [], {} outside strings and comments
//   - the same top-level type name declared in two files
// Usage: node tools/check-swift.mjs [sourceDir]
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const rootDir = process.argv[2] ?? fileURLToPath(new URL("../TVStreamOne", import.meta.url));

function walk(dir, out) {
  for (const name of readdirSync(dir).sort()) {
    const full = join(dir, name);
    if (statSync(full).isDirectory()) walk(full, out);
    else if (name.endsWith(".swift")) out.push(full);
  }
  return out;
}

const PAIRS = { ")": "(", "]": "[", "}": "{" };

// Returns a list of problems for one source text.
function checkBalance(src) {
  const problems = [];
  const stack = []; // { ch, line } for brackets, { str: true, ... } markers for interpolations
  let line = 1;
  let i = 0;
  const n = src.length;

  // Parses a string literal starting at src[i] (first quote), with `hashes` leading #.
  // Handles interpolation by recursing into code mode until the matching ")".
  function readString(hashes) {
    const startLine = line;
    const multi = src.startsWith('"""', i);
    i += multi ? 3 : 1;
    const pounds = "#".repeat(hashes);
    const closer = (multi ? '"""' : '"') + pounds;
    while (i < n) {
      const c = src[i];
      if (c === "\n") {
        if (!multi) {
          problems.push(`line ${startLine}: string literal is not closed on its line`);
          return;
        }
        line++;
        i++;
        continue;
      }
      if (c === "\\" && src.startsWith(pounds, i + 1)) {
        const after = i + 1 + hashes;
        if (src[after] === "(") {
          i = after + 1;
          readCode(true);
          continue;
        }
        if (src[after] === "\n") line++;
        i = after + 1;
        continue;
      }
      if (src.startsWith(closer, i)) {
        i += closer.length;
        return;
      }
      i++;
    }
    problems.push(`line ${startLine}: string literal is never closed`);
  }

  // Code mode. When `interpolation` is true, returns after the ")" that closes it.
  function readCode(interpolation) {
    const base = stack.length;
    const startLine = line;
    while (i < n) {
      const c = src[i];
      if (c === "\n") { line++; i++; continue; }
      if (c === "/" && src[i + 1] === "/") {
        while (i < n && src[i] !== "\n") i++;
        continue;
      }
      if (c === "/" && src[i + 1] === "*") {
        const commentLine = line;
        let depth = 1;
        i += 2;
        while (i < n && depth > 0) {
          if (src[i] === "\n") line++;
          if (src[i] === "/" && src[i + 1] === "*") { depth++; i += 2; continue; }
          if (src[i] === "*" && src[i + 1] === "/") { depth--; i += 2; continue; }
          i++;
        }
        if (depth > 0) problems.push(`line ${commentLine}: block comment is never closed`);
        continue;
      }
      if (c === '"') { readString(0); continue; }
      if (c === "#") {
        let j = i;
        while (src[j] === "#") j++;
        if (src[j] === '"') {
          const hashes = j - i;
          i = j;
          readString(hashes);
          continue;
        }
        i++;
        continue;
      }
      if (c === "(" || c === "[" || c === "{") {
        stack.push({ ch: c, line });
        i++;
        continue;
      }
      if (c === ")" || c === "]" || c === "}") {
        if (interpolation && c === ")" && stack.length === base) {
          i++;
          return;
        }
        const top = stack.length > base ? stack[stack.length - 1] : null;
        if (!top) {
          problems.push(`line ${line}: unexpected "${c}" with nothing open`);
        } else if (top.ch !== PAIRS[c]) {
          problems.push(`line ${line}: "${c}" closes "${top.ch}" opened on line ${top.line}`);
          stack.pop();
        } else {
          stack.pop();
        }
        i++;
        continue;
      }
      i++;
    }
    if (interpolation) problems.push(`line ${startLine}: string interpolation is never closed`);
    for (const open of stack.slice(base)) problems.push(`line ${open.line}: "${open.ch}" is never closed`);
    stack.length = base;
  }

  readCode(false);
  return problems;
}

const TYPE_DECL = /^((?:(?:public|open|internal|private|fileprivate|final|indirect|nonisolated|@\w+(?:\([^)]*\))?)\s+)*)(struct|class|enum|actor|protocol)\s+([A-Za-z_][A-Za-z0-9_]*)/;

const files = walk(rootDir, []);
const errors = [];
const warnings = [];
const declared = new Map(); // name -> [{ file, line, isPrivate }]

for (const file of files) {
  const rel = relative(rootDir, file).replace(/\\/g, "/");
  const src = readFileSync(file, "utf8").replace(/^\uFEFF/, "").replace(/\r\n/g, "\n");
  if (src.trim().length === 0) {
    errors.push(`${rel}: file is empty`);
    continue;
  }
  for (const problem of checkBalance(src).slice(0, 8)) errors.push(`${rel}: ${problem}`);

  let inBlockComment = false;
  src.split("\n").forEach((text, index) => {
    if (inBlockComment) {
      if (text.includes("*/")) inBlockComment = false;
      return;
    }
    if (text.startsWith("/*") && !text.includes("*/")) { inBlockComment = true; return; }
    const m = TYPE_DECL.exec(text);
    if (!m) return;
    const isPrivate = /\b(private|fileprivate)\b/.test(m[1]);
    const list = declared.get(m[3]) ?? [];
    list.push({ file: rel, line: index + 1, isPrivate });
    declared.set(m[3], list);
  });
}

for (const [name, places] of declared) {
  if (places.length < 2) continue;
  const where = places.map((p) => `${p.file}:${p.line}`).join(", ");
  const visible = places.filter((p) => !p.isPrivate);
  const distinctFiles = new Set(places.map((p) => p.file));
  if (visible.length >= 2 || (visible.length >= 1 && distinctFiles.size < places.length)) {
    errors.push(`duplicate top-level type "${name}": ${where}`);
  } else if (visible.length === 1) {
    warnings.push(`type "${name}" is also declared privately elsewhere (legal, but confusing): ${where}`);
  } else if (distinctFiles.size < places.length) {
    errors.push(`duplicate top-level type "${name}" in one file: ${where}`);
  }
}

console.log(`checked ${files.length} Swift files, ${declared.size} top-level types`);
for (const w of warnings) console.log(`WARN  ${w}`);
for (const e of errors) console.log(`FAIL  ${e}`);
if (files.length === 0) {
  console.log("FAIL  no Swift files found");
  process.exit(1);
}
console.log(errors.length === 0 ? "OK" : `${errors.length} problem(s)`);
process.exit(errors.length === 0 ? 0 : 1);

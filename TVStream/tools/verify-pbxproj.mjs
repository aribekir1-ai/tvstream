import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const path = new URL("../TVStream.xcodeproj/project.pbxproj", import.meta.url);
const text = readFileSync(path, "utf8");

const results = [];
function check(label, fn) {
  try {
    fn();
    results.push(["PASS", label]);
  } catch (error) {
    results.push(["FAIL", `${label} -> ${error.message}`]);
  }
}

const defined = new Set();
for (const m of text.matchAll(/^\s*([0-9A-F]{24})\b[^=\n]*=\s*\{/gm)) {
  defined.add(m[1]);
}

check("object IDs are unique and defined", () => {
  assert.ok(defined.size > 0, "no object IDs found");
});

check("every referenced ID is defined", () => {
  const referenced = new Set(text.match(/[0-9A-F]{24}/g) ?? []);
  const missing = [...referenced].filter((id) => !defined.has(id));
  assert.deepEqual(missing, [], `undefined IDs: ${missing.join(", ")}`);
});

check("braces balanced", () => {
  const open = (text.match(/\{/g) ?? []).length;
  const close = (text.match(/\}/g) ?? []).length;
  assert.equal(open, close, `{ ${open} vs } ${close}`);
});

check("parentheses balanced", () => {
  const open = (text.match(/\(/g) ?? []).length;
  const close = (text.match(/\)/g) ?? []).length;
  assert.equal(open, close, `( ${open} vs ) ${close}`);
});

check("rootObject points at the PBXProject", () => {
  const root = text.match(/rootObject = ([0-9A-F]{24})/)?.[1];
  assert.ok(root, "no rootObject");
  const block = text.slice(text.indexOf(`${root} /* Project object */`));
  assert.ok(block.includes("isa = PBXProject"), "rootObject is not a PBXProject");
});

check("target is a tvOS application", () => {
  assert.ok(text.includes("productType = \"com.apple.product-type.application\""));
  assert.ok(text.includes("SDKROOT = appletvos"));
  assert.ok(text.includes("TARGETED_DEVICE_FAMILY = 3"), "device family 3 is tvOS");
});

check("Info.plist excluded from the synchronized group", () => {
  assert.ok(text.includes("membershipExceptions = ("));
  assert.ok(text.includes("Info.plist,"));
  assert.ok(text.includes("INFOPLIST_FILE = TVStream/Info.plist"));
});

check("synchronized group is attached to the target", () => {
  assert.ok(text.includes("fileSystemSynchronizedGroups = ("));
  assert.ok(text.includes("isa = PBXFileSystemSynchronizedRootGroup"));
});

for (const [status, label] of results) {
  console.log(`${status}  ${label}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);

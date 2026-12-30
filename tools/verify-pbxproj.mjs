// Structural checks for the hand-written TVStreamOne Xcode project.
// Usage: node tools/verify-pbxproj.mjs
import { readFileSync, existsSync } from "node:fs";
import assert from "node:assert/strict";

const root = new URL("../", import.meta.url);
const text = readFileSync(new URL("TVStreamOne.xcodeproj/project.pbxproj", root), "utf8");
const schemeURL = new URL("TVStreamOne.xcodeproj/xcshareddata/xcschemes/TVStreamOne.xcscheme", root);

const results = [];
function check(label, fn) {
  try {
    fn();
    results.push(["PASS", label]);
  } catch (error) {
    results.push(["FAIL", `${label} -> ${error.message}`]);
  }
}

// Objects sit exactly two tabs deep; deeper matches (TargetAttributes) are references.
const definitions = [...text.matchAll(/^\t\t([0-9A-F]{24})\b[^=\n]*=\s*\{/gm)].map((m) => m[1]);
const defined = new Set(definitions);

check("object IDs are defined once each", () => {
  assert.ok(defined.size > 0, "no object IDs found");
  const duplicates = definitions.filter((id, i) => definitions.indexOf(id) !== i);
  assert.deepEqual(duplicates, [], `duplicate IDs: ${duplicates.join(", ")}`);
});

check("every referenced ID is defined", () => {
  const referenced = new Set(text.match(/\b[0-9A-F]{24}\b/g) ?? []);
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
  const rootID = text.match(/rootObject = ([0-9A-F]{24})/)?.[1];
  assert.ok(rootID, "no rootObject");
  const block = text.slice(text.indexOf(`${rootID} /* Project object */ = {`));
  assert.ok(block.startsWith(`${rootID}`) && block.slice(0, 120).includes("isa = PBXProject"), "rootObject is not a PBXProject");
});

check("exactly one target, an application, no test targets", () => {
  const targets = text.match(/isa = PBXNativeTarget;/g) ?? [];
  assert.equal(targets.length, 1, `${targets.length} native targets`);
  assert.ok(text.includes('productType = "com.apple.product-type.application"'));
  assert.ok(!/ui-testing|unit-test|UITests|xctest/.test(text), "test target leftovers found");
});

check("target is multiplatform (Apple TV + iPhone + iPad)", () => {
  assert.ok(!text.includes("SDKROOT = appletvos"), "SDKROOT is still tvOS-only");
  assert.equal((text.match(/SDKROOT = auto;/g) ?? []).length, 2, "SDKROOT = auto in both project configurations");
  const platforms = 'SUPPORTED_PLATFORMS = "appletvos appletvsimulator iphoneos iphonesimulator";';
  assert.ok((text.match(new RegExp(platforms.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "g")) ?? []).length >= 2, "SUPPORTED_PLATFORMS missing");
  assert.equal((text.match(/TARGETED_DEVICE_FAMILY = "1,2,3";/g) ?? []).length, 2, 'TARGETED_DEVICE_FAMILY = "1,2,3" in Debug and Release');
  assert.equal((text.match(/TVOS_DEPLOYMENT_TARGET = 17\.0;/g) ?? []).length, 2, "tvOS deployment target");
  assert.equal((text.match(/IPHONEOS_DEPLOYMENT_TARGET = 17\.0;/g) ?? []).length, 2, "iOS deployment target");
});

check("identity and version", () => {
  assert.equal((text.match(/PRODUCT_BUNDLE_IDENTIFIER = com\.example\.tvstream\.one;/g) ?? []).length, 2, "bundle id");
  assert.equal((text.match(/MARKETING_VERSION = 2\.0\.0;/g) ?? []).length, 2, "marketing version");
  assert.equal((text.match(/CURRENT_PROJECT_VERSION = 1;/g) ?? []).length, 2, "build number");
  assert.equal((text.match(/SWIFT_VERSION = 5\.0;/g) ?? []).length, 2, "Swift version");
});

check("per-SDK app icons", () => {
  assert.equal((text.match(/"ASSETCATALOG_COMPILER_APPICON_NAME\[sdk=appletv\*\]" = AppIcon;/g) ?? []).length, 2, "tvOS icon");
  assert.equal((text.match(/"ASSETCATALOG_COMPILER_APPICON_NAME\[sdk=iphone\*\]" = AppIconPhone;/g) ?? []).length, 2, "iOS icon");
  const assets = new URL("TVStreamOne/Assets.xcassets/", root);
  assert.ok(existsSync(new URL("AppIcon.brandassets/Contents.json", assets)), "tvOS brand assets missing");
  assert.ok(existsSync(new URL("AppIconPhone.appiconset/Contents.json", assets)), "AppIconPhone.appiconset missing");
  const icon = readFileSync(new URL("AppIconPhone.appiconset/icon-1024.png", assets));
  assert.equal(icon.readUInt32BE(16), 1024, "icon width");
  assert.equal(icon.readUInt32BE(20), 1024, "icon height");
  assert.equal(icon[25], 2, "icon must be opaque RGB (no alpha channel)");
  assert.ok(existsSync(new URL("AccentColor.colorset/Contents.json", assets)), "AccentColor.colorset missing");
});

check("Info.plist is hand-written and excluded from the synchronized group", () => {
  assert.ok(text.includes("membershipExceptions = ("));
  assert.ok(text.includes("Info.plist,"));
  assert.equal((text.match(/INFOPLIST_FILE = TVStreamOne\/Info\.plist;/g) ?? []).length, 2);
  assert.equal((text.match(/GENERATE_INFOPLIST_FILE = NO;/g) ?? []).length, 2);
  const plist = readFileSync(new URL("TVStreamOne/Info.plist", root), "utf8");
  for (const key of ["NSAllowsArbitraryLoads", "CFBundleDisplayName", "UIBackgroundModes", "UISupportedInterfaceOrientations", "UIInterfaceOrientationPortrait<", "UIInterfaceOrientationPortraitUpsideDown", "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"]) {
    assert.ok(plist.includes(key), `Info.plist lacks ${key}`);
  }
  assert.equal((plist.match(/<dict>/g) ?? []).length, (plist.match(/<\/dict>/g) ?? []).length, "unbalanced <dict>");
  assert.equal((plist.match(/<array>/g) ?? []).length, (plist.match(/<\/array>/g) ?? []).length, "unbalanced <array>");
  assert.equal((plist.match(/<key>/g) ?? []).length, (plist.match(/<\/key>/g) ?? []).length, "unbalanced <key>");
});

check("synchronized group is attached to the target", () => {
  assert.ok(text.includes("fileSystemSynchronizedGroups = ("));
  assert.equal((text.match(/isa = PBXFileSystemSynchronizedRootGroup;/g) ?? []).length, 1);
  assert.ok(/path = TVStreamOne;/.test(text), "group path");
});

check("VLCKitSPM package is linked", () => {
  assert.ok(text.includes('repositoryURL = "https://github.com/tylerjonesio/vlckit-spm";'));
  assert.ok(text.includes("productName = VLCKitSPM;"));
  assert.ok(text.includes("VLCKitSPM in Frameworks"));
  assert.ok(/kind = exactVersion;\s*version = 3\.6\.0;/.test(text), "version rule");
});

check("shared scheme matches the target", () => {
  const scheme = readFileSync(schemeURL, "utf8");
  const target = text.match(/([0-9A-F]{24}) \/\* TVStreamOne \*\/ = \{\s*isa = PBXNativeTarget;/)?.[1];
  assert.ok(target, "target ID not found");
  const ids = [...scheme.matchAll(/BlueprintIdentifier = "([0-9A-F]{24})"/g)].map((m) => m[1]);
  assert.ok(ids.length >= 1, "scheme has no buildable reference");
  assert.deepEqual([...new Set(ids)], [target], "scheme references another target");
  assert.ok(scheme.includes('BuildableName = "TVStreamOne.app"'));
  assert.ok(scheme.includes('ReferencedContainer = "container:TVStreamOne.xcodeproj"'));
  assert.ok(!scheme.includes("UITests"), "scheme still references tests");
});

for (const [status, label] of results) {
  console.log(`${status}  ${label}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);

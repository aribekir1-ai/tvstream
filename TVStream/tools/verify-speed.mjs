import assert from "node:assert/strict";

// Mirrors the speed logic in PlaybackModel.swift so the clamping and
// labelling rules can be exercised where no Swift toolchain exists.

const SPEEDS = [0.5, 1.0, 1.5, 2.0, 3.0, 4.0];
const MAX_WITHOUT_FAST_FORWARD = 2.0;

function availableSpeeds(canFastForward) {
  return canFastForward
    ? SPEEDS
    : SPEEDS.filter((s) => s <= MAX_WITHOUT_FAST_FORWARD);
}

function clamp(rate, canFastForward) {
  const offered = availableSpeeds(canFastForward);
  const bounded = Math.min(Math.max(rate, offered[0]), offered[offered.length - 1]);
  return offered.reduce((best, candidate) =>
    Math.abs(candidate - bounded) < Math.abs(best - bounded) ? candidate : best
  );
}

function label(rate) {
  const formatted = Number.isInteger(rate) ? String(rate) : rate.toFixed(1);
  return `${formatted}×`;
}

const results = [];
function check(name, fn) {
  try {
    fn();
    results.push(["PASS", name]);
  } catch (error) {
    results.push(["FAIL", `${name} -> ${error.message}`]);
  }
}

check("4x is offered when fast forward is supported", () => {
  assert.deepEqual(availableSpeeds(true), [0.5, 1, 1.5, 2, 3, 4]);
});

check("speeds above 2x are withheld without fast forward", () => {
  assert.deepEqual(availableSpeeds(false), [0.5, 1, 1.5, 2]);
});

check("4x survives clamping when supported", () => {
  assert.equal(clamp(4, true), 4);
});

check("4x is clamped to 2x without fast forward", () => {
  assert.equal(clamp(4, false), 2);
});

check("3x is clamped to 2x without fast forward", () => {
  assert.equal(clamp(3, false), 2);
});

check("rate below the floor is raised to 0.5x", () => {
  assert.equal(clamp(0.1, true), 0.5);
});

check("rate above the ceiling is lowered to 4x", () => {
  assert.equal(clamp(9, true), 4);
});

check("1x is unchanged in both modes", () => {
  assert.equal(clamp(1, true), 1);
  assert.equal(clamp(1, false), 1);
});

check("labels render without trailing decimals", () => {
  assert.equal(label(1), "1×");
  assert.equal(label(2), "2×");
  assert.equal(label(3), "3×");
  assert.equal(label(4), "4×");
});

check("fractional labels keep one decimal", () => {
  assert.equal(label(0.5), "0.5×");
  assert.equal(label(1.5), "1.5×");
});

check("every offered speed has a distinct label", () => {
  const labels = SPEEDS.map(label);
  assert.equal(new Set(labels).size, labels.length);
});

check("clamped values are always in the offered set", () => {
  for (const supported of [true, false]) {
    for (const candidate of [0, 0.25, 0.5, 1, 2, 2.5, 3, 4, 8]) {
      const value = clamp(candidate, supported);
      assert.ok(
        availableSpeeds(supported).includes(value),
        `${candidate} clamped to ${value} which is not offered`
      );
    }
  }
});

for (const [status, name] of results) {
  console.log(`${status}  ${name}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);

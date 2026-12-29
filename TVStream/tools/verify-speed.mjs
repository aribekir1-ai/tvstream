import assert from "node:assert/strict";

// Mirrors the speed logic in PlaybackModel.swift so the clamping and
// labelling rules can be exercised where no Swift toolchain exists.

const SPEEDS = [0.5, 1.0, 1.25, 1.5, 2.0, 3.0, 4.0];

function clamp(rate) {
  return SPEEDS.reduce((best, candidate) =>
    Math.abs(candidate - rate) < Math.abs(best - rate) ? candidate : best
  );
}

function label(rate) {
  return `${rate}×`;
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

check("offered speeds are unchanged by clamping", () => {
  for (const speed of SPEEDS) assert.equal(clamp(speed), speed);
});

check("rates outside the range snap to the ends", () => {
  assert.equal(clamp(0.1), 0.5);
  assert.equal(clamp(9), 4);
});

check("in-between rates snap to the nearest speed", () => {
  assert.equal(clamp(1.9), 2);
  assert.equal(clamp(3.4), 3);
});

check("labels have no trailing zeros", () => {
  assert.deepEqual(SPEEDS.map(label), ["0.5×", "1×", "1.25×", "1.5×", "2×", "3×", "4×"]);
});

for (const [status, name] of results) {
  console.log(`${status}  ${name}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);

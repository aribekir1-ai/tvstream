import assert from "node:assert/strict";

// Mirrors SubtitleConverter.swift and LanguageMatcher in MediaTrack.swift so the
// conversion and matching rules can be exercised where no Swift toolchain exists.

function webVTT(text) {
  const normalized = text
    .replace(/\r\n/g, "\n")
    .replace(/\r/g, "\n")
    .trim();

  if (!normalized) return null;
  if (normalized.startsWith("WEBVTT")) return normalized + "\n";

  const cues = [];
  const lines = normalized.split("\n");
  let index = 0;

  while (index < lines.length) {
    const line = lines[index];
    if (!line.includes("-->")) {
      index += 1;
      continue;
    }

    const cue = [line.replace(/,/g, ".")];
    index += 1;

    while (index < lines.length && lines[index].trim() !== "") {
      cue.push(lines[index]);
      index += 1;
    }

    cues.push(cue.join("\n"));
  }

  if (cues.length === 0) return null;
  return "WEBVTT\n\n" + cues.join("\n\n") + "\n";
}

function normalize(tag) {
  if (tag == null) return null;
  const trimmed = tag.trim();
  if (!trimmed) return null;
  return trimmed.replace(/_/g, "-").toLowerCase();
}

function base(tag) {
  return tag.split("-")[0];
}

function matches(candidate, preferred) {
  const c = normalize(candidate);
  const p = normalize(preferred);
  if (!c || !p) return false;
  if (c === p) return true;
  return base(c) === base(p);
}

function bestMatch(tracks, preferred) {
  const p = normalize(preferred);
  if (!p) return null;
  const exact = tracks.find((t) => normalize(t.languageCode) === p);
  if (exact) return exact;
  return tracks.find((t) => matches(t.languageCode, preferred)) ?? null;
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

const SRT = `1
00:00:01,000 --> 00:00:04,000
Hello world

2
00:00:05,500 --> 00:00:08,000
Second line
and a third
`;

check("SRT converts to WebVTT with a header", () => {
  const out = webVTT(SRT);
  assert.ok(out.startsWith("WEBVTT\n\n"), "missing WEBVTT header");
});

check("SRT numeric index lines are dropped", () => {
  const out = webVTT(SRT);
  assert.ok(!/^1$/m.test(out), "index line 1 survived");
  assert.ok(!/^2$/m.test(out), "index line 2 survived");
});

check("comma decimal separators become dots", () => {
  const out = webVTT(SRT);
  assert.ok(out.includes("00:00:01.000 --> 00:00:04.000"), "timestamp not converted");
  assert.ok(!out.includes("00:00:01,000"), "comma timestamp survived");
});

check("cue text is preserved verbatim", () => {
  const out = webVTT(SRT);
  assert.ok(out.includes("Hello world"));
  assert.ok(out.includes("Second line\nand a third"));
});

check("cue count matches the source", () => {
  const out = webVTT(SRT);
  assert.equal(out.split("-->").length - 1, 2);
});

check("existing WebVTT passes through unchanged", () => {
  const vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHi";
  const out = webVTT(vtt);
  assert.ok(out.startsWith("WEBVTT"));
  assert.ok(out.includes("00:00:01.000 --> 00:00:02.000"));
});

check("CRLF input is normalised", () => {
  const out = webVTT("1\r\n00:00:01,000 --> 00:00:02,000\r\nHi\r\n");
  assert.ok(!out.includes("\r"), "carriage returns survived");
  assert.ok(out.includes("00:00:01.000 --> 00:00:02.000"));
});

check("empty input yields null", () => {
  assert.equal(webVTT(""), null);
  assert.equal(webVTT("   \n\n  "), null);
});

check("text with no cues yields null", () => {
  assert.equal(webVTT("just some prose\nwith no timings"), null);
});

check("commas inside cue text are untouched", () => {
  const out = webVTT("1\n00:00:01,000 --> 00:00:02,000\nHello, world, again\n");
  assert.ok(out.includes("Hello, world, again"), "cue text was mangled");
});

check("exact language tag matches", () => {
  const tracks = [{ languageCode: "en-US" }, { languageCode: "fr-FR" }];
  assert.equal(bestMatch(tracks, "en-US").languageCode, "en-US");
});

check("base language matches a regional variant", () => {
  const tracks = [{ languageCode: "en-GB" }, { languageCode: "fr-FR" }];
  assert.equal(bestMatch(tracks, "en").languageCode, "en-GB");
});

check("underscore tags normalise to hyphens", () => {
  const tracks = [{ languageCode: "en_US" }];
  assert.equal(bestMatch(tracks, "en-US").languageCode, "en_US");
});

check("no preference yields no match", () => {
  const tracks = [{ languageCode: "en-US" }];
  assert.equal(bestMatch(tracks, null), null);
  assert.equal(bestMatch(tracks, ""), null);
});

check("unmatched language yields null", () => {
  const tracks = [{ languageCode: "en-US" }];
  assert.equal(bestMatch(tracks, "de-DE"), null);
});

check("matching is case insensitive", () => {
  const tracks = [{ languageCode: "EN-us" }];
  assert.equal(bestMatch(tracks, "en-US").languageCode, "EN-us");
});

check("base match does not cross languages", () => {
  assert.equal(matches("en-US", "de-DE"), false);
  assert.equal(matches("en-US", "en"), true);
});

for (const [status, name] of results) {
  console.log(`${status}  ${name}`);
}

const failed = results.filter(([s]) => s === "FAIL").length;
console.log(`\n${results.length - failed}/${results.length} passed`);
process.exit(failed === 0 ? 0 : 1);

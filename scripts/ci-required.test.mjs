import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { evaluate } from "./ci-required.mjs";

const green = {
  CHANGES: "success",
  MOBILE: "success",
  ANDROID: "success",
  MOBILE_SWIFT: "success",
};
const unstarted = (name) => ({
  name,
  conclusion: "cancelled",
  runner_name: null,
  steps: [],
});
const started = (name, conclusion = "cancelled") => ({
  name,
  conclusion,
  runner_name: "GitHub Actions 7",
  steps: [{ name: "Set up job" }],
});
const swiftCancelled = { ...green, MOBILE_SWIFT: "cancelled" };

test("all lanes green passes", () => {
  assert.equal(evaluate({ results: green, strict: true }).ok, true);
});

test("PR: Swift jobs cancelled with no runner and 0 steps pass with a warning", () => {
  const result = evaluate({
    results: swiftCancelled,
    jobs: [
      unstarted("Mobile Swift (Native)"),
      unstarted("Mobile Swift (Release)"),
    ],
    strict: false,
  });
  assert.equal(result.ok, true);
  assert.equal(result.warnings.length, 2);
});

test("PR: the single Swift job passes with a warning only if it never started", () => {
  const verdict = (job) =>
    evaluate({ results: swiftCancelled, jobs: [job], strict: false });
  const excused = verdict(unstarted("Mobile Swift"));
  assert.equal(excused.ok, true);
  assert.equal(excused.warnings.length, 1);
  assert.equal(verdict(started("Mobile Swift")).ok, false);
});

test("PR: one unstarted Swift job beside a green one passes", () => {
  const result = evaluate({
    results: swiftCancelled,
    jobs: [
      unstarted("Mobile Swift (Native)"),
      started("Mobile Swift (Release)", "success"),
    ],
    strict: false,
  });
  assert.equal(result.ok, true);
});

test("PR: a Swift job cancelled after running steps fails", () => {
  const result = evaluate({
    results: swiftCancelled,
    jobs: [
      started("Mobile Swift (Native)"),
      unstarted("Mobile Swift (Release)"),
    ],
    strict: false,
  });
  assert.equal(result.ok, false);
  assert.deepEqual(result.failures, ["MOBILE_SWIFT: cancelled"]);
});

test("PR: both conditions are required (runner without steps, steps without runner)", () => {
  for (const job of [
    { ...unstarted("Mobile Swift (Native)"), runner_name: "GitHub Actions 7" },
    { ...unstarted("Mobile Swift (Native)"), steps: [{ name: "Set up job" }] },
  ]) {
    const result = evaluate({
      results: swiftCancelled,
      jobs: [job],
      strict: false,
    });
    assert.equal(result.ok, false, JSON.stringify(job));
  }
});

test("PR: failure, skipped, no matching jobs, and Linux cancellations are never excused", () => {
  for (const [results, jobs] of [
    [
      { ...green, MOBILE_SWIFT: "failure" },
      [unstarted("Mobile Swift (Native)")],
    ],
    [{ ...green, MOBILE_SWIFT: "skipped" }, []],
    [swiftCancelled, []],
    [
      swiftCancelled,
      [
        unstarted("Mobile Swift (Native)"),
        started("Mobile Swift (Release)", "failure"),
      ],
    ],
    [{ ...green, MOBILE: "cancelled" }, [unstarted("Mobile (Checks)")]],
  ])
    assert.equal(
      evaluate({ results, jobs, strict: false }).ok,
      false,
      JSON.stringify(results),
    );
});

test("a lane the change selection turned off may be skipped", () => {
  for (const strict of [true, false]) {
    const result = evaluate({
      results: { ...green, ANDROID: "skipped", MOBILE_SWIFT: "skipped" },
      selected: { ANDROID: false, MOBILE_SWIFT: false },
      strict,
    });
    assert.equal(result.ok, true);
  }
});

test("a selected lane that was skipped, or an unselected one that failed, fails", () => {
  for (const [results, selected] of [
    [{ ...green, MOBILE: "skipped" }, { ANDROID: false }],
    [{ ...green, ANDROID: "failure" }, { ANDROID: false }],
    [{ ...green, ANDROID: "cancelled" }, { ANDROID: false }],
  ])
    assert.equal(
      evaluate({ results, selected, strict: false }).ok,
      false,
      JSON.stringify(results),
    );
});

test("strict (main, schedule): unstarted Swift jobs fail", () => {
  const result = evaluate({
    results: swiftCancelled,
    jobs: [unstarted("Mobile Swift (Native)")],
    strict: true,
  });
  assert.equal(result.ok, false);
});

test("CLI on a strict event rejects every unsuccessful lane offline", () => {
  const run = (env) =>
    spawnSync(
      process.execPath,
      [
        "scripts/ci-required.mjs",
        "CHANGES",
        "MOBILE",
        "ANDROID",
        "MOBILE_SWIFT",
      ],
      {
        cwd: fileURLToPath(new URL("..", import.meta.url)),
        env: { PATH: process.env.PATH, GITHUB_EVENT_NAME: "push", ...env },
        encoding: "utf8",
        timeout: 5000,
      },
    );
  assert.equal(run(green).status, 0);
  assert.equal(
    run({ ...green, ANDROID: "skipped", ANDROID_SELECTED: "false" }).status,
    0,
  );
  assert.equal(
    run({ ...green, ANDROID: "skipped", ANDROID_SELECTED: "true" }).status,
    1,
  );
  for (const lane of Object.keys(green))
    for (const result of ["failure", "skipped", "cancelled", ""])
      assert.equal(
        run({ ...green, [lane]: result }).status,
        1,
        `${lane}=${result}`,
      );
});

test("ci.yml wires the gate to every lane and keeps one Swift job", () => {
  const workflow = readFileSync(
    new URL("../.github/workflows/ci.yml", import.meta.url),
    "utf8",
  );
  // A second macOS job would double the runners every merge has to get.
  assert.match(workflow, /^    name: Mobile Swift$/m);
  assert.equal(workflow.match(/runs-on: macos-/g).length, 1);
  assert.doesNotMatch(workflow, /matrix\.lane/);
  assert.match(workflow, /needs: \[changes, mobile, android, mobile-swift\]/);
  assert.match(
    workflow,
    /run: node scripts\/ci-required\.mjs CHANGES MOBILE ANDROID MOBILE_SWIFT$/m,
  );
});

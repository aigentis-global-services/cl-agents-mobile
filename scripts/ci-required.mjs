// Aggregates the lanes behind "CI required".
//
// Every lane the change selected must succeed (scripts/ci-changes.mjs; a lane
// the selection turned off must report "skipped", which is accepted only for
// that reason). The one exception is for hosted macOS capacity:
// on pull requests, the macOS lane passes with a warning when GitHub cancelled
// its jobs before any runner picked them up (no runner name and zero steps),
// because nothing was tested and nothing failed. Every other event is strict,
// and a strict failure on main or the nightly schedule opens or updates an
// issue (see the notify job in ci.yml), so macOS coverage is never silently
// lost. The macOS lane currently runs only in full runs (nightly, release
// tags, manual dispatch; see scripts/ci-changes.mjs), so on pull requests,
// pushes and the merge queue it reports "skipped"; the pull request
// exception stays in case a macOS lane runs there again.
import { pathToFileURL } from "node:url";

// Lane result env var -> prefix of its GitHub job names (the job, or the jobs
// of a matrix).
export const MACOS_LANES = {
  MOBILE_SWIFT: "Mobile Swift",
};

export function neverStarted(job) {
  return (
    job.conclusion === "cancelled" &&
    !job.runner_name &&
    Array.isArray(job.steps) &&
    job.steps.length === 0
  );
}

// results: { LANE: "success" | "failure" | "cancelled" | "skipped" }
// selected: { LANE: false } for lanes the change selection turned off; a lane
//   missing here counts as selected
// jobs: GitHub API jobs of this run attempt (only read for cancelled macOS lanes)
// strict: true outside pull requests
export function evaluate({ results, selected = {}, jobs = [], strict }) {
  const failures = [];
  const warnings = [];
  for (const [lane, result] of Object.entries(results)) {
    if (result === "success") continue;
    if (selected[lane] === false && result === "skipped") continue;
    const prefix = MACOS_LANES[lane];
    if (!strict && prefix && result === "cancelled") {
      const matrix = jobs.filter((job) => job.name.startsWith(prefix));
      const unstarted = matrix.filter(neverStarted);
      const excused =
        unstarted.length > 0 &&
        matrix.every(
          (job) => job.conclusion === "success" || neverStarted(job),
        );
      if (excused) {
        for (const job of unstarted)
          warnings.push(
            `${job.name} was cancelled before a runner picked it up (no runner, 0 steps); not tested on this PR, still required on main`,
          );
        continue;
      }
    }
    failures.push(`${lane}: ${result || "missing"}`);
  }
  return { ok: failures.length === 0, failures, warnings };
}

async function fetchJobs({ repo, runId, attempt, token }) {
  const jobs = [];
  for (let page = 1; ; page += 1) {
    const url = `https://api.github.com/repos/${repo}/actions/runs/${runId}/attempts/${attempt}/jobs?per_page=100&page=${page}`;
    const response = await fetch(url, {
      headers: {
        accept: "application/vnd.github+json",
        authorization: `Bearer ${token}`,
        "x-github-api-version": "2022-11-28",
      },
    });
    if (!response.ok) throw new Error(`GET jobs: HTTP ${response.status}`);
    const body = await response.json();
    jobs.push(...body.jobs);
    if (jobs.length >= body.total_count || body.jobs.length === 0) return jobs;
  }
}

async function main() {
  const lanes = process.argv.slice(2);
  if (lanes.length === 0) throw new Error("usage: ci-required.mjs LANE...");
  const results = Object.fromEntries(
    lanes.map((lane) => [lane, process.env[lane]]),
  );
  // <LANE>_SELECTED=false marks a lane the change selection turned off.
  const selected = Object.fromEntries(
    lanes.map((lane) => [lane, process.env[`${lane}_SELECTED`] !== "false"]),
  );
  const strict = process.env.GITHUB_EVENT_NAME !== "pull_request";
  const needsJobs =
    !strict &&
    Object.entries(results).some(
      ([lane, result]) => MACOS_LANES[lane] && result === "cancelled",
    );
  const jobs = needsJobs
    ? await fetchJobs({
        repo: process.env.GITHUB_REPOSITORY,
        runId: process.env.GITHUB_RUN_ID,
        attempt: process.env.GITHUB_RUN_ATTEMPT,
        token: process.env.GITHUB_TOKEN,
      })
    : [];
  const { ok, failures, warnings } = evaluate({
    results,
    selected,
    jobs,
    strict,
  });
  for (const warning of warnings) console.log(`::warning::${warning}`);
  for (const failure of failures) console.log(`::error::${failure}`);
  if (!ok) process.exitCode = 1;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) await main();

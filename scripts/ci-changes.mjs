// Decides which CI lanes a change needs, so a documentation-only pull request
// runs no code CI and a Dart-only one does not pay for the macOS and Android
// builds. Anything it does not recognise as documentation runs the Flutter
// lanes. Usage in CI: node scripts/ci-changes.mjs BASE HEAD (the event comes
// from EVENT_NAME and the result goes to GITHUB_OUTPUT).
import { spawnSync } from "node:child_process";
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

// Events whose purpose is to verify everything: the nightly run, release tags
// and manual runs.
const FULL_EVENTS = new Set(["schedule", "tag", "workflow_dispatch"]);

const isDocs = (file) =>
  file.startsWith("docs/") ||
  file.startsWith(".github/ISSUE_TEMPLATE/") ||
  /^(LICENSE|NOTICE|CODEOWNERS)/.test(file) ||
  // Markdown in the app, its assets and tests ships or is read by tests.
  (/\.md$/.test(file) &&
    !/^(lib|assets|test|test-fixtures|packages|ios|android)\//.test(file));

// What changes the CI tooling or the Flutter SDK, which every build lane uses.
const isTooling = (file) =>
  file.startsWith("bin/") ||
  file.startsWith(".github/workflows/") ||
  file.startsWith(".github/actions/") ||
  file === "scripts/ci-hermit-retry.sh";

// Native plugins and their versions reach both platform builds.
const isNativeDependency = (file) =>
  file === "pubspec.yaml" ||
  file === "pubspec.lock" ||
  file.startsWith("packages/");

// The macOS lanes: the iOS project, CocoaPods, the Swift package, the Flutter
// assets native code loads, and the scripts those lanes run.
export const isIos = (file) =>
  file.startsWith("ios/") ||
  file.startsWith("assets/") ||
  isNativeDependency(file) ||
  isTooling(file) ||
  /^scripts\/test-mobile-(pagination|pagination-accessibility|carousel|member-picker|gateway-recipes)\.sh$/.test(
    file,
  );

// The Android build: Gradle project, native dependencies and the recipe.
export const isAndroid = (file) =>
  file.startsWith("android/") ||
  isNativeDependency(file) ||
  isTooling(file) ||
  file === "Justfile" ||
  file === "scripts/mobile-worktree-overrides.sh";

export function classifyChanges(files, event, { idle = false } = {}) {
  // The nightly run re-verifies main only when main has moved since the last one.
  if (event === "schedule" && idle)
    return { code: false, android: false, ios: false, full: false };
  if (FULL_EVENTS.has(event) || files.length === 0)
    return { code: true, android: true, ios: true, full: true };
  const changed = files.filter((file) => !isDocs(file));
  return {
    code: changed.length > 0,
    android: changed.some(isAndroid),
    ios: changed.some(isIos),
    full: false,
  };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [base, head] = process.argv.slice(2);
  const event = process.env.EVENT_NAME ?? "";
  let files = [];
  if (!FULL_EVENTS.has(event)) {
    const diff = spawnSync("git", ["diff", "--name-only", base, head], {
      encoding: "utf8",
    });
    // A failed diff selects everything.
    if (diff.status === 0) files = diff.stdout.split("\n").filter(Boolean);
    else console.error(diff.stderr);
  }
  const result = classifyChanges(files, event, {
    idle: process.env.MAIN_IDLE === "true",
  });
  const lines = Object.entries(result).map(([key, value]) => `${key}=${value}`);
  console.log(files.join("\n"));
  console.log(lines.join("\n"));
  if (process.env.GITHUB_OUTPUT)
    appendFileSync(process.env.GITHUB_OUTPUT, `${lines.join("\n")}\n`);
}

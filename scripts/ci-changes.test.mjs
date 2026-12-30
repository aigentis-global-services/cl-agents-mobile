import assert from "node:assert/strict";
import test from "node:test";
import { classifyChanges } from "./ci-changes.mjs";

const none = { code: false, android: false, ios: false, full: false };
const all = { code: true, android: true, ios: true, full: true };

test("documentation alone runs no lane", () => {
  assert.deepEqual(
    classifyChanges(
      ["README.md", "docs/adr/0001-x.md", "CODEOWNERS", "LICENSE"],
      "pull_request",
    ),
    none,
  );
});

test("Dart changes run the Flutter lanes only", () => {
  assert.deepEqual(
    classifyChanges(["lib/main.dart", "test/a_test.dart"], "pull_request"),
    { code: true, android: false, ios: false, full: false },
  );
});

test("Markdown the app or its tests read is not documentation", () => {
  assert.equal(
    classifyChanges(["assets/notes.md"], "pull_request").code,
    true,
  );
});

test("iOS project changes run the Flutter lanes, not macOS or Android", () => {
  assert.deepEqual(
    classifyChanges(["ios/Runner/AppDelegate.swift"], "pull_request"),
    { code: true, android: false, ios: false, full: false },
  );
});

test("pull requests, pushes and the merge queue never select the macOS lane", () => {
  for (const event of ["pull_request", "push", "merge_group"])
    for (const file of [
      "ios/Runner/AppDelegate.swift",
      "assets/notes.md",
      "pubspec.lock",
      ".github/workflows/ci.yml",
      "scripts/test-mobile-carousel.sh",
    ])
      assert.equal(
        classifyChanges([file], event).ios,
        false,
        `${event} ${file}`,
      );
});

test("Android project changes run Android, not macOS", () => {
  assert.deepEqual(
    classifyChanges(["android/app/build.gradle.kts"], "push"),
    { code: true, android: true, ios: false, full: false },
  );
});

test("native dependencies and CI tooling run the Android build", () => {
  for (const file of [
    "pubspec.lock",
    "pubspec.yaml",
    "packages/colmenis_secp256k1/src/lib.c",
    "bin/.flutter-3.47.9.pkg",
    ".github/workflows/ci.yml",
    ".github/actions/flutter-setup/action.yml",
  ]) {
    const lanes = classifyChanges([file], "pull_request");
    assert.equal(lanes.android, true, file);
  }
});

test("schedule, tags and manual runs select everything", () => {
  for (const event of ["schedule", "tag", "workflow_dispatch"])
    assert.deepEqual(classifyChanges(["README.md"], event), all, event);
});

test("an idle nightly run selects nothing", () => {
  assert.deepEqual(classifyChanges([], "schedule", { idle: true }), none);
});

test("an empty or failed diff selects every Linux lane", () => {
  for (const event of ["pull_request", "push", "merge_group"])
    assert.deepEqual(
      classifyChanges([], event),
      { ...all, ios: false },
      event,
    );
});

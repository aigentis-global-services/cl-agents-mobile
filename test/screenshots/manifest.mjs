// Merges the per-capture records into manifest.json and drops the images of
// captures that failed, so the artifact holds only usable screenshots.
// Usage: node manifest.mjs DIRECTORY COMMIT
import { readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const [directory, commit] = process.argv.slice(2);
const meta = join(directory, "meta");
const records = readdirSync(meta)
  .sort()
  .map((name) => JSON.parse(readFileSync(join(meta, name), "utf8")));
const screenshots = records.filter((record) => !record.failure);
const failures = records.filter((record) => record.failure);
for (const failure of failures) {
  rmSync(join(directory, failure.file), { force: true });
}
rmSync(meta, { recursive: true });
writeFileSync(
  join(directory, "manifest.json"),
  `${JSON.stringify({ commit, screenshots, failures }, null, 2)}\n`,
);

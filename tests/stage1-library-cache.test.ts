import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, readdirSync, rmSync, utimesSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { test } from "bun:test";
import { pruneStage1Libraries, retainedStage1Libraries } from "../compiler/src/stage1-library-cache";

test("keeps only the most recently used stage1 libraries of one kind", () => {
  const directory = mkdtempSync("/tmp/z-stage1-library-cache-");
  try {
    const prefix = "stage1-parser-library-";
    const stems = Array.from({ length: retainedStage1Libraries + 2 }, (_, index) =>
      `${prefix}${String(index).padStart(20, "0")}`);
    stems.forEach((stem, index) => {
      const when = new Date(Date.UTC(2026, 0, 1 + index));
      writeFileSync(resolve(directory, `${stem}.c`), "");
      writeFileSync(resolve(directory, `${stem}.dylib`), "");
      mkdirSync(resolve(directory, `${stem}.dylib.dSYM`));
      for (const suffix of [".c", ".dylib", ".dylib.dSYM"]) utimesSync(resolve(directory, `${stem}${suffix}`), when, when);
    });
    // A cache hit refreshes the library, so the oldest build counts as used.
    const now = new Date();
    utimesSync(resolve(directory, `${stems[0]}.dylib`), now, now);
    writeFileSync(resolve(directory, "stage1-self-hosted-strings-00000000000000000000.c"), "");
    mkdirSync(resolve(directory, "bootstrap"));

    pruneStage1Libraries(directory, prefix);

    const kept = [stems[0], ...stems.slice(-(retainedStage1Libraries - 1))];
    assert.deepEqual(readdirSync(directory).sort(), [
      "bootstrap",
      ...kept.flatMap((stem) => [`${stem}.c`, `${stem}.dylib`, `${stem}.dylib.dSYM`]),
      "stage1-self-hosted-strings-00000000000000000000.c",
    ].sort());
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

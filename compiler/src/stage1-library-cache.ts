import { readdirSync, rmSync, statSync } from "node:fs";
import { join } from "node:path";

// Each edit to the native frontend fingerprints a new library (about 25 MB
// with its C source and debug symbols), and nothing else removes the old
// ones. Keep the most recently used few of each kind.
export const retainedStage1Libraries = 3;

// `prefix` is `stage1-<kind>-`; every entry of one fingerprint starts with
// the prefix and the 20-character fingerprint (`.c`, the library, `.dSYM`).
export function pruneStage1Libraries(cacheDirectory: string, prefix: string): void {
  const stemLength = prefix.length + 20;
  const lastUsed = new Map<string, number>();
  for (const name of readdirSync(cacheDirectory)) {
    if (!name.startsWith(prefix)) continue;
    try {
      const modified = statSync(join(cacheDirectory, name)).mtimeMs;
      const stem = name.slice(0, stemLength);
      lastUsed.set(stem, Math.max(lastUsed.get(stem) ?? 0, modified));
    } catch {
      // Another process removed it first.
    }
  }
  const stale = new Set(
    [...lastUsed]
      .sort((left, right) => right[1] - left[1])
      .slice(retainedStage1Libraries)
      .map(([stem]) => stem),
  );
  if (stale.size === 0) return;
  for (const name of readdirSync(cacheDirectory)) {
    if (!name.startsWith(prefix) || !stale.has(name.slice(0, stemLength))) continue;
    try {
      rmSync(join(cacheDirectory, name), { recursive: true, force: true });
    } catch {
      // Best effort: a library another process holds open may refuse removal
      // on some hosts, and the next prune retries it.
    }
  }
}

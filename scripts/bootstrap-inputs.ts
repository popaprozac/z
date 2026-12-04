import { createHash } from "node:crypto";
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";

// A digest of everything a bootstrapped z is built from: Stage 0 (the seed and
// the packaged foreign adapter), the native compiler, the standard library
// beside it, this bootstrap, and the Bun that runs and packages Stage 0. The
// bootstrap records it beside z, so a reader can tell that z was built from
// the checkout as it is now.
export function bootstrapInputDigest(projectRoot: string): string {
  const hash = createHash("sha256");
  hash.update(`bun ${Bun.version}\0`);
  const inputs = [
    ...sourceFiles(join(projectRoot, "compiler")),
    ...sourceFiles(join(projectRoot, "stdlib")),
    join(projectRoot, "scripts", "bootstrap-native.ts"),
    join(projectRoot, "scripts", "bootstrap-inputs.ts"),
  ];
  for (const path of inputs) {
    hash.update(`${relative(projectRoot, path)}\0`);
    hash.update(readFileSync(path));
    hash.update("\0");
  }
  return hash.digest("hex");
}

// Dot entries (.z-cache build output, .DS_Store) are not sources.
function sourceFiles(directory: string): string[] {
  return readdirSync(directory, { withFileTypes: true })
    .filter((entry) => !entry.name.startsWith("."))
    .map((entry) => ({ entry, path: join(directory, entry.name) }))
    .sort((left, right) => (left.path < right.path ? -1 : left.path > right.path ? 1 : 0))
    .flatMap(({ entry, path }) => {
      if (entry.isDirectory()) return sourceFiles(path);
      return entry.isFile() ? [path] : [];
    });
}

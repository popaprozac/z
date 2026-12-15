import { writeForeignDeclarationArtifact } from "./foreign-adapter.ts";
import {
  hostTargetPlatform,
  normalizeTargetPlatform,
  normalizeTargetVersion,
  type DeploymentTarget,
} from "./project.ts";

// The native driver passes its own include directories and deployment target,
// so the adapter never reads z.json itself.
const [sourcePath, header, outputPath, ...options] = process.argv.slice(2);
const includeDirectories: string[] = [];
const defines: string[] = [];
let deploymentTarget: DeploymentTarget | null = null;
let valid = Boolean(sourcePath && header && outputPath);
for (let index = 0; valid && index < options.length; index += 1) {
  const option = options[index];
  if (option === "--include" && index + 1 < options.length) {
    includeDirectories.push(options[index + 1]!);
    index += 1;
  } else if (option === "--define" && index + 1 < options.length) {
    defines.push(options[index + 1]!);
    index += 1;
  } else if (
    option === "--deployment-target"
    && index + 2 < options.length
    && deploymentTarget === null
  ) {
    deploymentTarget = {
      platform: normalizeTargetPlatform(options[index + 1]!),
      minimumVersion: normalizeTargetVersion(options[index + 2]!),
    };
    index += 2;
  } else {
    valid = false;
  }
}

if (!valid) {
  console.error(
    "usage: z-foreign-adapter <source.zs> <header> <output.zfdcl> [--include <directory>]... [--define <name[=value]>]... [--deployment-target <platform> <minimum-version>]",
  );
  process.exitCode = 2;
} else if (deploymentTarget && deploymentTarget.platform !== hostTargetPlatform()) {
  console.error(
    `cross-compilation is not implemented; target.platform is ${JSON.stringify(deploymentTarget.platform)}, but this compiler host is ${JSON.stringify(hostTargetPlatform())}`,
  );
  process.exitCode = 1;
} else {
  try {
    writeForeignDeclarationArtifact(
      sourcePath!,
      header!,
      outputPath!,
      { includeDirectories, deploymentTarget, defines },
    );
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  }
}

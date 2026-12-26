import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import type { ImportDeclaration } from "./ast.ts";
import { resolveForeignFunctionDeclarationStream } from "./foreign.ts";
import { lex, type Token } from "./lexer.ts";
import { parse } from "./parser.ts";
import { prepareProject } from "./project.ts";

// The module's import declarations alone. The rest of the module may use
// syntax only the native compiler parses, such as `test "name" on
// thread.main { ... }`, and reading a header needs none of it.
export function moduleImports(source: string, sourcePath: string): ImportDeclaration[] {
  const tokens = lex(source, sourcePath);
  const importTokens: Token[] = [];
  for (let index = 0; index < tokens.length; index += 1) {
    if (tokens[index]!.kind !== "import") continue;
    let end = index;
    while (end < tokens.length - 1 && tokens[end]!.kind !== "semicolon") end += 1;
    importTokens.push(...tokens.slice(index, end + 1));
    index = end;
  }
  importTokens.push(tokens[tokens.length - 1]!);
  return parse(importTokens, sourcePath).imports;
}

// What Stage 0 reads from a header `sourceArgument` imports. The compiler's own
// readers (compiler/driver/*-reader.zs) are tested against it.
export function foreignDeclarationStream(
  sourceArgument: string,
  header: string,
  projectPath?: string,
): string {
  const sourcePath = resolve(sourceArgument);
  const declaration = moduleImports(readFileSync(sourcePath, "utf8"), sourcePath)
    .find((candidate) => candidate.header === header);
  if (!declaration) {
    throw new Error(`source does not import foreign header ${JSON.stringify(header)}`);
  }
  const project = prepareProject(projectPath ?? sourcePath);
  return resolveForeignFunctionDeclarationStream(
    declaration, sourcePath, project.includeDirectories, project.deploymentTarget,
  );
}

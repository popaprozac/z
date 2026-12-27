import type { SourceModuleBatch } from "./modules.ts";
import type {
  Stage1ModuleBindingResolution,
  Stage1ModuleCallResolution,
  Stage1ModuleExpressionResolution,
  Stage1ModuleGraph,
  Stage1ModuleSymbol,
} from "./self-hosting.ts";

export type NativeResolvedSymbol = {
  readonly modulePath: string;
  readonly binding: Stage1ModuleSymbol;
  readonly declaration: Stage1ModuleSymbol;
};

export class NativeSemanticIndex {
  readonly graph: Stage1ModuleGraph;
  readonly entryPath: string;

  readonly #moduleIndexByPath: ReadonlyMap<string, number>;
  readonly #symbolsByModule: readonly ReadonlyMap<string, Stage1ModuleSymbol>[];
  readonly #callResolutionsByModule: readonly ReadonlyMap<number, Stage1ModuleCallResolution>[];
  readonly #bindingResolutionsByModule: readonly ReadonlyMap<number, Stage1ModuleBindingResolution>[];
  readonly #expressionResolutionsByModule: readonly ReadonlyMap<number, Stage1ModuleExpressionResolution>[];

  constructor(graph: Stage1ModuleGraph, sourceBatch: SourceModuleBatch) {
    validateGraphShape(graph, sourceBatch);
    this.graph = graph;
    this.entryPath = sourceBatch.entryFileName;
    this.#moduleIndexByPath = new Map(graph.modules.map((module, index) => [module.path, index] as const));
    this.#symbolsByModule = graph.modules.map((module) => {
      const symbols = new Map<string, Stage1ModuleSymbol>();
      for (const symbol of module.symbols) {
        if (symbols.has(symbol.name)) {
          throw new Error(`native frontend returned duplicate symbol ${JSON.stringify(symbol.name)} in ${module.path}`);
        }
        if (symbol.targetModule !== null && !graph.modules[symbol.targetModule]) {
          throw new Error(
            `native frontend symbol ${JSON.stringify(symbol.name)} in ${module.path} targets invalid module ${symbol.targetModule}`,
          );
        }
        symbols.set(symbol.name, symbol);
      }
      return symbols;
    });
    this.#callResolutionsByModule = graph.modules.map((module) => {
      const resolutions = new Map<number, Stage1ModuleCallResolution>();
      for (const resolution of module.callResolutions) {
        if (resolutions.has(resolution.offset)) {
          throw new Error(`native frontend returned duplicate call resolution at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.typeParameters.length !== resolution.typeArguments.length) {
          throw new Error(`native frontend returned an unbalanced generic substitution at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.callableTypeParameterCount > resolution.typeParameters.length) {
          throw new Error(`native frontend returned an invalid callable generic arity at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.parameterModes.length !== resolution.parameterTypes.length) {
          throw new Error(`native frontend returned an unbalanced parameter contract at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.kind === "intrinsic") {
          // Built-ins have no source declaration. targetSymbol is an unused
          // zero sentinel, not a reference to the module's first declaration.
          if (resolution.targetName !== "String.fromBytes"
            || resolution.targetSymbol !== 0
            || graph.modules[resolution.targetModule] !== module
            || resolution.asynchronous || resolution.receiverMode !== ""
            || resolution.typeParameters.length !== 0
            || resolution.parameterModes.join() !== "value"
            || resolution.parameterTypes.join() !== "Slice<u8>"
            || resolution.returnType !== "String"
            || resolution.errorType !== "__z_std_text_Utf8Error") {
            throw new Error(`native frontend returned an invalid intrinsic contract at offset ${resolution.offset} in ${module.path}`);
          }
          resolutions.set(resolution.offset, resolution);
          continue;
        }
        const target = graph.modules[resolution.targetModule]?.symbols[resolution.targetSymbol];
        if (!target) {
          throw new Error(`native frontend returned an invalid call target at offset ${resolution.offset} in ${module.path}`);
        }
        if (
          (resolution.kind === "function" && target.kind !== "function")
          || (resolution.kind === "method"
            && target.kind !== "struct" && target.kind !== "class" && target.kind !== "trait")
          || (resolution.kind === "staticMethod"
            && target.kind !== "struct" && target.kind !== "class")
          || (resolution.kind === "constructor" && target.kind !== "class")
          // `sleep` and `delay` are called by their own imported names.
          || (resolution.kind === "standard" && target.kind !== "namespace"
            && !(target.kind === "imported" && ["sleep", "delay"].includes(resolution.targetName)))
          || ((resolution.kind === "objectiveCDataCopy" || resolution.kind === "objectiveCDataBorrow")
            && target.kind !== "namespace")
        ) {
          throw new Error(`native frontend returned a mismatched ${resolution.kind} target at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.typeArguments.some((argument) => argument.length === 0)) {
          throw new Error(`native frontend returned an incomplete call resolution at offset ${resolution.offset} in ${module.path}`);
        }
        resolutions.set(resolution.offset, resolution);
      }
      return resolutions;
    });
    this.#bindingResolutionsByModule = graph.modules.map((module) => {
      const resolutions = new Map<number, Stage1ModuleBindingResolution>();
      for (const resolution of module.bindingResolutions) {
        if (resolutions.has(resolution.offset)) {
          throw new Error(`native frontend returned duplicate binding resolution at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.name.length === 0 || resolution.typeName.length === 0) {
          throw new Error(`native frontend returned an incomplete binding resolution at offset ${resolution.offset} in ${module.path}`);
        }
        const identityPaths = new Set<string>();
        for (const identity of resolution.typeIdentities) {
          if (identityPaths.has(identity.path)) {
            throw new Error(`native frontend returned a duplicate binding type identity path at offset ${resolution.offset} in ${module.path}`);
          }
          identityPaths.add(identity.path);
          const target = graph.modules[identity.targetModule]?.symbols[identity.targetSymbol];
          if (!target || (target.kind !== "struct" && target.kind !== "class" && target.kind !== "enum")) {
            throw new Error(`native frontend returned an invalid binding type identity at offset ${resolution.offset} in ${module.path}`);
          }
        }
        resolutions.set(resolution.offset, resolution);
      }
      return resolutions;
    });
    this.#expressionResolutionsByModule = graph.modules.map((module) => {
      const resolutions = new Map<number, Stage1ModuleExpressionResolution>();
      for (const resolution of module.expressionResolutions) {
        if (resolutions.has(resolution.offset)) {
          throw new Error(`native frontend returned duplicate expression resolution at offset ${resolution.offset} in ${module.path}`);
        }
        if (resolution.typeName.length === 0) {
          throw new Error(`native frontend returned an incomplete expression resolution at offset ${resolution.offset} in ${module.path}`);
        }
        const identityPaths = new Set<string>();
        for (const identity of resolution.typeIdentities) {
          if (identityPaths.has(identity.path)) {
            throw new Error(`native frontend returned a duplicate expression type identity path at offset ${resolution.offset} in ${module.path}`);
          }
          identityPaths.add(identity.path);
          const target = graph.modules[identity.targetModule]?.symbols[identity.targetSymbol];
          if (!target || (target.kind !== "struct" && target.kind !== "class" && target.kind !== "enum")) {
            const targetDescription = target
              ? `${target.kind} ${JSON.stringify(target.name)} in ${graph.modules[identity.targetModule]?.path ?? `module ${identity.targetModule}`}`
              : `missing symbol ${identity.targetSymbol} in module ${identity.targetModule}`;
            throw new Error(
              `native frontend returned an invalid expression type identity ${JSON.stringify(identity.path)} targeting ${targetDescription} at offset ${resolution.offset} in ${module.path}`,
            );
          }
        }
        resolutions.set(resolution.offset, resolution);
      }
      return resolutions;
    });
  }

  symbol(modulePath: string, name: string): Stage1ModuleSymbol | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    return moduleIndex === undefined ? null : this.#symbolsByModule[moduleIndex].get(name) ?? null;
  }

  resolveSymbol(modulePath: string, name: string): NativeResolvedSymbol | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    if (moduleIndex === undefined) return null;
    const binding = this.#symbolsByModule[moduleIndex].get(name);
    if (!binding) return null;
    if (binding.kind !== "imported" || binding.targetModule === null) {
      return { modulePath, binding, declaration: binding };
    }
    const declaration = this.#symbolsByModule[binding.targetModule].get(binding.importedName);
    if (!declaration?.exported) return null;
    return {
      modulePath: this.graph.modules[binding.targetModule].path,
      binding,
      declaration,
    };
  }

  resolveNamespaceMember(modulePath: string, namespace: string, member: string): NativeResolvedSymbol | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    if (moduleIndex === undefined) return null;
    const binding = this.#symbolsByModule[moduleIndex].get(namespace);
    if (binding?.kind !== "namespace" || binding.targetModule === null) return null;
    const declaration = this.#symbolsByModule[binding.targetModule].get(member);
    if (!declaration?.exported) return null;
    return {
      modulePath: this.graph.modules[binding.targetModule].path,
      binding,
      declaration,
    };
  }

  callResolution(modulePath: string, offset: number): Stage1ModuleCallResolution | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    return moduleIndex === undefined ? null : this.#callResolutionsByModule[moduleIndex].get(offset) ?? null;
  }

  bindingResolution(modulePath: string, offset: number): Stage1ModuleBindingResolution | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    return moduleIndex === undefined ? null : this.#bindingResolutionsByModule[moduleIndex].get(offset) ?? null;
  }

  expressionResolution(modulePath: string, offset: number): Stage1ModuleExpressionResolution | null {
    const moduleIndex = this.#moduleIndexByPath.get(modulePath);
    return moduleIndex === undefined ? null : this.#expressionResolutionsByModule[moduleIndex].get(offset) ?? null;
  }
}

function validateGraphShape(graph: Stage1ModuleGraph, sourceBatch: SourceModuleBatch): void {
  if (graph.modules.length !== sourceBatch.modules.length) {
    throw new Error(
      `native frontend returned ${graph.modules.length} modules for a ${sourceBatch.modules.length}-module source batch`,
    );
  }
  if (graph.entry < 0 || graph.entry >= graph.modules.length) {
    throw new Error(`native frontend returned invalid entry module index ${graph.entry}`);
  }
  for (let index = 0; index < sourceBatch.modules.length; index += 1) {
    const expected = sourceBatch.modules[index].fileName;
    const actual = graph.modules[index]?.path;
    if (actual !== expected) {
      throw new Error(
        `native frontend module ${index} does not match its source batch: expected ${expected}, received ${actual ?? "no module"}`,
      );
    }
    for (const dependency of graph.modules[index].dependencies) {
      if (!graph.modules[dependency]) {
        throw new Error(`native frontend module ${index} has invalid dependency ${dependency}`);
      }
    }
  }
  if (graph.modules[graph.entry]?.path !== sourceBatch.entryFileName) {
    throw new Error(
      `native frontend entry does not match its source batch: expected ${sourceBatch.entryFileName}, received ${graph.modules[graph.entry]?.path ?? "no module"}`,
    );
  }
}

import { pruneModuleConditionals, pruneTargetBranches } from "./comptime.zs";
import { hasFailedName, leaveOut, placeOfError, settleFailedNames } from "./failed-declarations.zs";
import { tokenizeAll } from "./lexer.zs";
import { inferCallbackNonescape } from "./semantic-callback-nonescape.zs";
import { Arena } from "std/memory";
import { stringStartsWith } from "./semantic-type-shapes.zs";
import {
  ImportDeclaration,
  ModuleConditional,
  ParserError,
  Program,
  parseProgram,
} from "./parser.zs";
import {
  isLocalModuleHeader,
  isStandardModuleHeader,
  iterationModulePath,
  iterationModuleSource,
  normalizedModulePath,
} from "./module-paths.zs";
import {
  ParsedModule,
  ParsedModuleBatch,
  buildModuleReexports,
  buildModuleLinks,
  buildModuleSymbolIndices,
  buildModuleSymbols,
  findModule,
  importTarget,
  moduleExports,
  moduleHasInternal,
  validateModuleBindings,
} from "./module-symbols.zs";
import {
  ModuleBindingResolution,
  ModuleCallResolution,
  ModuleExpressionResolution,
  ModuleForeignUnionMatch,
  ModuleObjCAdapterResolution,
  ModuleObjCRegistrationResolution,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSemanticEvidence,
  ModuleSource,
  ModuleSymbolKind,
  ResolvedModule,
  codedModuleResolutionError,
  moduleResolutionError,
  moduleSymbol,
  symbolDraft,
} from "./semantic-model.zs";

export function parseModule(
  in source: ModuleSource
): ParsedModule throws ModuleResolveError {
  const module = parseModuleSyntax(source);
  const errors = moduleLoadErrors(module);
  if (errors.length > 0) throw copy errors[0];
  try validateParsedModule(module);
  return module;
}

// The errors of what did not parse or load in `module`.
export function moduleLoadErrors(in module: ParsedModule): Array<ModuleResolveError> {
  let errors = Array<ModuleResolveError>();
  for (const found of module.program.syntaxErrors) {
    errors.push(parserError(module.path, found.error));
  }
  for (const error of module.loadErrors) { errors.push(copy error); }
  return errors;
}

function parserError(in path: String, in error: ParserError): ModuleResolveError {
  return moduleResolutionError(ModuleResolveErrorKind.parser, path, error.message, error.line, error.column);
}

// A module as parsed, before its declarations are checked against each other.
// Its program holds the errors of what did not parse.
export function parseModuleSyntax(
  in source: ModuleSource
): ParsedModule {
  const tokens = tokenizeAll(source.source);
  let program = parseProgram(tokens);
  let loadErrors = Array<ModuleResolveError>();
  match (attempt pruneProgram(inout program, source)) {
    success => {}
    failure(error) => {
      // Which declarations there are depends on the condition that failed.
      let places = Array<usize>();
      for (const declaration of program.declarations) { places.push(declaration.offset); }
      for (const declaration of program.reexports) { places.push(declaration.offset); }
      const some = leaveOut(inout program, places);
      program.conditionals = Array<ModuleConditional>();
      loadErrors.push(error);
    }
  }
  settleFailedNames(inout program);
  return ParsedModule({
    // Entries and imports are found by normalized path; Windows paths arrive with backslashes.
    path: normalizedModulePath(source.path),
    packageIdentity: source.packageIdentity.copyBytes(0, source.packageIdentity.byteLength),
    targetPlatform: copy source.targetPlatform,
    targetArchitecture: copy source.targetArchitecture,
    targetMinimumVersion: copy source.targetMinimumVersion,
    packageSpecifiers: copy source.packageSpecifiers,
    program,
    loadErrors,
  });
}

// Keeps the branches of `@if` that this target takes.
function pruneProgram(inout program: Program, in source: ModuleSource): void throws ModuleResolveError {
  try pruneModuleConditionals(inout program, source.path, source.targetPlatform, source.targetArchitecture);
  try pruneTargetBranches(inout program, source.path, source.targetPlatform, source.targetArchitecture);
}

// Leaves out of the program each declaration whose name clashes with one
// before it, and keeps its error.
export function leaveOutClashes(inout module: ParsedModule): void {
  while (true) {
    match (attempt validateParsedModule(module)) {
      success => return;
      failure(error) => {
        const place = placeOfError(module.program, error.line, error.column);
        module.loadErrors.push(error);
        match (place) {
          some(offset) => {
            let places = Array<usize>();
            places.push(offset);
            if (!leaveOut(inout module.program, places)) return;
          }
          none => return;
        }
      }
    }
  }
}

// Its declarations' names are distinct, and package-internal ones have a
// package to be internal to.
export function validateParsedModule(
  in module: ParsedModule
): void throws ModuleResolveError {
  if (module.packageIdentity.byteLength == 0) {
    for (const declaration of module.program.declarations) {
      if (!declaration.packageVisible) continue;
      throw moduleResolutionError(
        ModuleResolveErrorKind.missingExport,
        module.path,
        `internal declaration ${declaration.name} requires a manifest-defined package identity`,
        declaration.line,
        declaration.column
      );
    }
  }
  try validateModuleBindings(module);
}

// Adds the built-in module that declares `Iterator` to a program that imports
// the trait, once.
export function addIterationModule(inout modules: Array<ParsedModule>): void throws ModuleResolveError {
  let imported = false;
  for (const module of modules) {
    if (module.path == iterationModulePath) return;
    for (const declaration of module.program.imports) {
      if (declaration.header != "std/iteration") continue;
      for (const binding of declaration.bindings) {
        if (binding.importedName == "Iterator") imported = true;
      }
    }
  }
  if (!imported) return;
  const module = try parseModule(ModuleSource({
    path: copy iterationModulePath,
    source: copy iterationModuleSource,
    packageSpecifiers: Array<String>(),
  }));
  modules.push(module);
}

export function parseModuleSources(
  in sources: Array<ModuleSource>
): ParsedModuleBatch throws ModuleResolveError {
  let parsed = Array<ParsedModule>();
  for (const source of sources) {
    const module = try parseModule(source);
    parsed.push(module);
  }
  try addIterationModule(inout parsed);
  let arena = Arena();
  const storedModules = arena.create(move parsed);
  return ParsedModuleBatch({
    arena: move arena,
    modules: storedModules,
  });
}

export function findEntryModule(
  in modules: Array<ParsedModule>,
  in entryPath: String
): usize throws ModuleResolveError {
  const normalizedEntry = normalizedModulePath(entryPath);
  const entryOption = findModule(modules, normalizedEntry);
  return match (entryOption) {
    some(entry) => entry;
    none => throw moduleResolutionError(
      ModuleResolveErrorKind.missingModule,
      normalizedEntry,
      `could not find entry Z module ${normalizedEntry}`,
      1,
      1
    );
  };
}

// What an intrinsic std module provides: the names a selective import may
// take from it, or none for one imported whole (`import fs from "std/fs"`)
// and for a header that is not one.
export function intrinsicStandardExports(in header: String): Array<String> {
  if (header == "std") return Array<String>("console");
  if (header == "std/time") return Array<String>("sleep", "delay");
  if (header == "std/test") return Array<String>("expect", "fail");
  if (header == "std/text") return Array<String>("TextBuffer", "Utf8Error");
  if (header == "std/memory") return Array<String>("Arena", "replace");
  if (header == "std/collections") return Array<String>("Map", "Set");
  if (header == "std/hash") return Array<String>("Hashable", "Hasher");
  if (header == "std/simd") return Array<String>("Vector");
  if (header == "std/iteration") return Array<String>("Iterator", "Generator", "AsyncGenerator");
  if (header == "std/sync") return Array<String>("Mutex", "Once", "OnceLifetime", "OnceState");
  if (header == "std/channel") return Array<String>(
    "Channel", "Sender", "Receiver", "SyncSender", "SyncReceiver", "OneshotSender", "ChannelClosed"
  );
  if (header == "std/thread") return Array<String>("thread");
  if (header == "std/async") return Array<String>("scheduler", "TaskScope", "TaskControl");
  if (header == "std/build") return Array<String>("build");
  if (header == "std/target") return Array<String>("target");
  return Array<String>();
}

// The intrinsic std exports above that are values, not types: `scheduler`
// and `thread` take members, `console` and `sleep` are not type names.
export function isStandardValueExport(in name: String): boolean {
  return name == "console" || name == "sleep" || name == "delay" || name == "expect"
    || name == "fail" || name == "replace" || name == "thread" || name == "scheduler"
    || name == "build" || name == "target";
}

function importsWholeStandardModule(in header: String): boolean {
  return header == "std/console" || header == "std/fs" || header == "std/io" || header == "std/process"
    || header == "std/objc" || header == "std/embed" || header == "std/math";
}

// `a`, `a` and `b`, or `a`, `b`, and `c`.
function codeList(in names: Array<String>): String {
  let text = "";
  let index: usize = 0;
  while (index < names.length) {
    if (index > 0 && names.length > 2) text = `${text},`;
    if (index > 0 && index + 1 == names.length) text = `${text} and`;
    if (index > 0) text = `${text} `;
    text = `${text}\`${names[index]}\``;
    index = index + 1;
  }
  return text;
}

// A std module with no source module is intrinsic: its import shape and
// names are checked against what it provides.
function validateIntrinsicStandardImport(
  in module: ParsedModule,
  in declaration: ImportDeclaration
): void throws ModuleResolveError {
  const header = view declaration.header;
  if (importsWholeStandardModule(header)) {
    if (declaration.selective) throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0501",
      module.path, `${header} is a default module import: \`import ${header.copyBytes(4, header.byteLength)} from "${header}";\``,
      declaration.line, declaration.column, 1);
    return;
  }
  const exports = intrinsicStandardExports(header);
  if (exports.length == 0) throw codedModuleResolutionError(ModuleResolveErrorKind.missingModule, "Z0501",
    module.path, `unknown standard module "${header}"`, declaration.line, declaration.column, 1);
  if (!declaration.selective) {
    const subject = header == "std" ? "the std facade" : copy header;
    throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0501", module.path,
      `${subject} requires a selective import: \`import { ${exports[0]} } from "${header}";\``,
      declaration.line, declaration.column, 1);
  }
  for (const binding of declaration.bindings) {
    let exported = false;
    for (const name of exports) {
      if (name == binding.importedName) exported = true;
    }
    if (!exported) throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0501", module.path,
      `${header} has no export "${binding.importedName}"; it exports ${codeList(exports)}`,
      binding.line, binding.column, binding.importedName.byteLength);
  }
}

// The module an import or re-export names, checked: it exists, and exports
// each selected name to this module (a re-export: publicly).
function resolveDependency(
  in modules: Array<ParsedModule>,
  in module: ParsedModule,
  in declaration: ImportDeclaration,
  inout dependencies: Array<usize>,
  inout errors: Array<ModuleResolveError>
): void throws ModuleResolveError {
  if (declaration.reexport && stringStartsWith(declaration.header, "std/")) {
    throw moduleResolutionError(
      ModuleResolveErrorKind.missingModule,
      module.path,
      `re-exports name a Z source module; ${declaration.header} is a standard module`,
      declaration.line,
      declaration.column
    );
  }
  const target = importTarget(modules, module, declaration);
  const dependency = match (target) {
    some(dependency) => dependency;
    none => {
      if (declaration.reexport && !isLocalModuleHeader(declaration.header)) {
        throw moduleResolutionError(
          ModuleResolveErrorKind.missingModule,
          module.path,
          `re-exports name a Z source module; ${declaration.header} is not one`,
          declaration.line,
          declaration.column
        );
      }
      if (isStandardModuleHeader(declaration.header)) {
        try validateIntrinsicStandardImport(module, declaration);
        return;
      }
      if (!isLocalModuleHeader(declaration.header)) return;
      const line = declaration.line;
      const column = declaration.column;
      throw moduleResolutionError(
        ModuleResolveErrorKind.missingModule,
        module.path,
        `could not find Z module ${declaration.header}`,
        line,
        column
      );
    }
  };
  // The module exists, so it stays a dependency even when a name it is asked
  // for is not exported.
  dependencies.push(dependency);
  if (modules[dependency].path == iterationModulePath) {
    try validateIntrinsicStandardImport(module, declaration);
    return;
  }
  if (!declaration.selective) return;
  // A re-export publishes the name, so only a public export qualifies.
  const requesterPackage = declaration.reexport ? "" : copy module.packageIdentity;
  for (const binding of declaration.bindings) {
    if (moduleExports(modules[dependency], binding.importedName, requesterPackage)) continue;
    let message = `module ${declaration.header} has no export ${binding.importedName}`;
    if (moduleHasInternal(modules[dependency], binding.importedName)) {
      const reason = declaration.reexport ? " and cannot be re-exported" : "";
      message = `declaration ${binding.importedName} is internal to its package${reason}`;
    }
    let error = moduleResolutionError(
      ModuleResolveErrorKind.missingExport,
      module.path,
      message,
      binding.line,
      binding.column
    );
    error.dependent = hasFailedName(modules[dependency].program.failedNames, binding.importedName);
    errors.push(error);
  }
}

// An import or re-export that does not resolve is recorded in `errors`; the
// module keeps the dependencies that do.
function resolveDependencies(
  in modules: Array<ParsedModule>,
  in module: ParsedModule,
  inout errors: Array<ModuleResolveError>
): Array<usize> {
  let dependencies = Array<usize>();
  for (const declaration of module.program.imports) {
    match (attempt resolveDependency(modules, module, declaration, inout dependencies, inout errors)) {
      success => {}
      failure(error) => errors.push(error);
    }
  }
  for (const declaration of module.program.reexports) {
    match (attempt resolveDependency(modules, module, declaration, inout dependencies, inout errors)) {
      success => {}
      failure(error) => errors.push(error);
    }
  }
  return dependencies;
}

// Every module, with each import or re-export that does not resolve recorded
// in `importErrors`, in module and source order.
export function buildResolvedModules(
  in parsed: Array<ParsedModule>,
  inout importErrors: Array<ModuleResolveError>
): Array<ResolvedModule> {
  let modules = Array<ResolvedModule>();
  let index: usize = 0;
  while (index < parsed.length) {
    const dependencies = resolveDependencies(parsed, parsed[index], inout importErrors);
    const symbols = buildModuleSymbols(parsed, parsed[index]);
    const symbolIndices = buildModuleSymbolIndices(symbols);
    const moduleLinks = buildModuleLinks(symbols);
    const reexports = buildModuleReexports(parsed, parsed[index]);
    modules.push(ResolvedModule({
      path: parsed[index].path.copyBytes(0, parsed[index].path.byteLength),
      packageIdentity: parsed[index].packageIdentity.copyBytes(0, parsed[index].packageIdentity.byteLength),
      dependencies,
      symbols,
      symbolIndices,
      moduleLinks,
      reexports,
      failedNames: copy parsed[index].program.failedNames,
      semanticEvidence: ModuleSemanticEvidence({
        callResolutions: Array<ModuleCallResolution>(),
        bindingResolutions: Array<ModuleBindingResolution>(),
        expressionResolutions: Array<ModuleExpressionResolution>(),
        foreignUnionMatches: Array<ModuleForeignUnionMatch>(),
        objectiveCRegistrations: Array<ModuleObjCRegistrationResolution>(),
        objectiveCAdapters: Array<ModuleObjCAdapterResolution>(),
      }),
    }));
    index = index + 1;
  }
  inferCallbackNonescape(parsed, inout modules);
  return modules;
}

// Gives the symbols of each module's own declarations the types they have in
// `parsed`, which may name aliases or have them opened.
export function retypeSymbols(in parsed: Array<ParsedModule>, inout modules: Array<ResolvedModule>): void {
  let moduleIndex: usize = 0;
  while (moduleIndex < parsed.length) {
    let symbols = buildModuleSymbols(parsed, parsed[moduleIndex]);
    while (symbols.length > 0) {
      const index = symbols.length - 1;
      match (symbols.pop()) {
        some(symbol) => {
          // What a header gave an import stays.
          if (symbol.kind != ModuleSymbolKind.importedSymbol && symbol.kind != ModuleSymbolKind.namespaceSymbol) {
            let retyped = symbolDraft(symbol);
            retyped.compileTimeBoolean = modules[moduleIndex].symbols[index].compileTimeBoolean;
            // Its value gave it that type, which the declaration doesn't write.
            if (retyped.compileTimeBoolean) retyped.valueType = "boolean";
            modules[moduleIndex].symbols[index] = moduleSymbol(move retyped);
          }
        }
        none => {}
      }
    }
    moduleIndex = moduleIndex + 1;
  }
  inferCallbackNonescape(parsed, inout modules);
}

function visitModule(
  index: usize,
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>,
  inout states: Array<u8>,
  inout order: Array<usize>
): void throws ModuleResolveError {
  if (states[index] == 2) return;
  if (states[index] == 1) throw moduleResolutionError(
    ModuleResolveErrorKind.circularImport,
    modules[index].path,
    `circular Z module import through ${modules[index].path}`,
    1,
    1
  );
  states[index] = 1;
  for (const declaration of parsed[index].program.imports) {
    if (declaration.generatedAdapterLink) continue;
    const target = importTarget(parsed, parsed[index], declaration);
    match (target) {
      some(dependency) => {
        try visitModule(dependency, parsed, modules, inout states, inout order);
      }
      none => {}
    }
  }
  // A re-exported declaration's module is ordered before the modules that
  // reach it, as an import's is.
  for (const declaration of parsed[index].program.reexports) {
    const target = importTarget(parsed, parsed[index], declaration);
    match (target) {
      some(dependency) => {
        try visitModule(dependency, parsed, modules, inout states, inout order);
      }
      none => {}
    }
  }
  states[index] = 2;
  order.push(index);
}

export function resolveModuleOrder(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>,
  entry: usize
): Array<usize> throws ModuleResolveError {
  let states = Array<u8>();
  let index: usize = 0;
  while (index < modules.length) {
    states.push(0);
    index = index + 1;
  }
  let dependencyOrder = Array<usize>();
  try visitModule(entry, parsed, modules, inout states, inout dependencyOrder);
  // Include generated function roots without making them initialization edges
  // back from the caller. Each root's authored imports remain a checked DAG.
  let orderedIndex: usize = 0;
  while (orderedIndex < dependencyOrder.length) {
    const moduleIndex = dependencyOrder[orderedIndex];
    for (const declaration of parsed[moduleIndex].program.imports) {
      if (!declaration.generatedAdapterLink) continue;
      const target = importTarget(parsed, parsed[moduleIndex], declaration);
      match (target) {
        some(dependency) => {
          try visitModule(dependency, parsed, modules, inout states, inout dependencyOrder);
        }
        none => {}
      }
    }
    orderedIndex = orderedIndex + 1;
  }
  // The exports of a package that its entry doesn't reach.
  let root: usize = 0;
  while (root < modules.length) {
    try visitModule(root, parsed, modules, inout states, inout dependencyOrder);
    root = root + 1;
  }
  return dependencyOrder;
}

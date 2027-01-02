import fs from "std/fs";
import { checkInterrupted } from "../frontend/check-interrupt.zs";
import process from "std/process";
import { Set } from "std/collections";
import { TextBuffer } from "std/text";
import { compilerHostArchitecture, compilerHostPlatform } from "./host-platform.zs";
import { programPlacesWorkFromThreads } from "../frontend/async-yield-shape.zs";
import { NativeForeignContractSet } from "../frontend/foreign-contracts.zs";
import { prepareCheckedModules } from "../frontend/lowering-ir.zs";
import { leaveOut } from "../frontend/failed-declarations.zs";
import { addIterationModule, leaveOutClashes, moduleLoadErrors, parseModuleSyntax } from "../frontend/module-graph.zs";
import {
  canonicalModulePath,
  importedModulePath,
  directoryName,
  isLocalModuleHeader,
  isStandardModuleHeader,
  iterationModuleSource,
  normalizedModulePath,
  sourceStandardModuleRelativePath,
} from "../frontend/module-paths.zs";
import {
  checkParsedModules,
  resolveModuleDeclarations,
} from "../frontend/module-resolver.zs";
import { ParsedModule } from "../frontend/module-symbols.zs";
import {
  ModuleGraph,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSource,
  codedModuleResolutionError,
  moduleResolutionError,
} from "../frontend/semantic-model.zs";
import { ForeignTypeSignatures, NativeForeignModuleContract } from "../frontend/semantic-foreign.zs";
import { diagnosticMessage } from "./diagnostics.zs";
import {
  cachedParse,
  evictForeignCaches,
  forgetStamps,
  keepParse,
  loadForeignModuleContract,
  readSourceText,
  SourceCache,
} from "./foreign-project.zs";
import { applyGeneratedCallAdapters, requireSingleAdapterExports } from "./generated-call-adaptation.zs";
import {
  applyGeneratedBuildOverlay,
  loadProjectConfig,
  NativeProjectConfig,
  packageExports,
} from "./project-manifest.zs";

export struct NativeProject {
  entryPath: String;
  config: NativeProjectConfig;
  modules: Array<ParsedModule>;
  foreignModules: Array<NativeForeignModuleContract>;
  graph: ModuleGraph;
  // Each error the check found, as `z check` prints it. A project with any
  // answers questions about its source; only one without can be built.
  errors: Array<String> = Array<String>();
}

// A project's declarations, its bodies unchecked, with each declaration error
// found in place of stopping at the first.
export struct NativeProjectDeclarations {
  config: NativeProjectConfig;
  modules: Array<ParsedModule>;
  graph: ModuleGraph;
  errors: Array<ModuleResolveError>;
}

function sourceStandardModulePath(in header: String): Option<String> {
  const relative = match (sourceStandardModuleRelativePath(header)) {
    some(relative) => relative;
    none => return Option<String>.none;
  };
  const executablePath = match (attempt process.executablePath()) {
    success(path) => path;
    failure(_) => return Option<String>.none;
  };
  const executableDirectory = directoryName(executablePath);
  let roots = Array<String>();
  roots.push(normalizedModulePath(`${executableDirectory}/stdlib`));
  roots.push(normalizedModulePath(`${executableDirectory}/../stdlib`));
  for (const root of roots) {
    const candidate = normalizedModulePath(`${root}/${relative}`);
    if (fs.exists(candidate) && !fs.isDirectory(candidate)) {
      return Option.some(candidate);
    }
  }
  return Option<String>.none;
}

function sourcePackageModulePath(
  in config: NativeProjectConfig,
  in header: String
): Option<String> {
  for (const sourceImport of config.sourceImports) {
    if (sourceImport.specifier == header) return Option.some(copy sourceImport.path);
  }
  return Option<String>.none;
}

function sourcePackageRootForHeader(
  in config: NativeProjectConfig,
  in header: String
): Option<String> {
  for (const sourceImport of config.sourceImports) {
    let rootSpecifier = true;
    let index: usize = 0;
    while (index < sourceImport.specifier.byteLength) {
      if (sourceImport.specifier.byteAt(index) == 47) rootSpecifier = false;
      index = index + 1;
    }
    if (!rootSpecifier) continue;
    const prefix = `${sourceImport.specifier}/`;
    if (
      header.byteLength > prefix.byteLength
      && header.copyBytes(0, prefix.byteLength) == prefix
    ) return Option.some(copy sourceImport.specifier);
  }
  return Option<String>.none;
}

function sourcePackageIdentity(
  in config: NativeProjectConfig,
  in path: String
): String {
  for (const generated of config.generatedModulePackages) {
    if (generated.path == path) return copy generated.packageIdentity;
  }
  let selected = "";
  let selectedLength: usize = 0;
  for (const identity of config.packageIdentities) {
    const prefix = `${identity.rootDirectory}/`;
    const inside = (
      path == identity.rootDirectory
      || (
        path.byteLength > prefix.byteLength
        && path.copyBytes(0, prefix.byteLength) == prefix
      )
    );
    if (!inside || identity.rootDirectory.byteLength <= selectedLength) continue;
    selected = copy identity.id;
    selectedLength = identity.rootDirectory.byteLength;
  }
  return selected;
}

// The first line of a header reader's message, without the place it starts
// with when that is the import's.
function importMessage(in message: String, in place: String): String {
  let end: usize = 0;
  while (end < message.byteLength && message.byteAt(end) != 10) { end = end + 1; }
  return message.copyBytes(message.startsWith(place) ? place.byteLength : 0, end);
}

// What `source`, read from or written for the file at `path`, is parsed with.
function moduleSourceFor(in config: NativeProjectConfig, in path: String, in source: String): ModuleSource {
  let packageSpecifiers = Array<String>();
  for (const sourceImport of config.sourceImports) {
    if (sourceImport.path == path) {
      packageSpecifiers.push(copy sourceImport.specifier);
    }
  }
  const targetPlatform = match (in config.platform) {
    some(value) => copy value;
    none => compilerHostPlatform();
  };
  const targetMinimumVersion = match (in config.minimumVersion) {
    some(value) => copy value;
    none => "";
  };
  return ModuleSource({
    path: copy path,
    source: copy source,
    packageIdentity: sourcePackageIdentity(config, path),
    targetPlatform,
    targetArchitecture: compilerHostArchitecture(),
    targetMinimumVersion,
    packageSpecifiers,
  });
}

// A project's module as it parses with `text` for its source.
export function editedModule(in project: NativeProject, moduleIndex: usize, in text: String): ParsedModule {
  const source = moduleSourceFor(project.config, project.modules[moduleIndex].path, text);
  let module = parseModuleSyntax(source);
  leaveOutClashes(inout module);
  return module;
}

// Loads the module at `path` and what it imports. A declaration that does not
// parse and an import that cannot be loaded are left out of the module, which
// keeps their errors; a file that cannot be read ends the load.
function loadModule(
  in path: String,
  in config: NativeProjectConfig,
  inout loaded: Set<String>,
  inout loadedForeign: Set<String>,
  inout modules: Array<ParsedModule>,
  inout foreignModules: Array<NativeForeignModuleContract>,
  inout sharedForeignContractKeys: Array<String>,
  inout sharedForeignContracts: Array<NativeForeignContractSet>,
  inout cache: SourceCache
): void throws String {
  const normalized = normalizedModulePath(path);
  const canonical = try canonicalModulePath(normalized);
  if (loaded.has(canonical)) return;
  if (checkInterrupted()) throw "interrupted";
  loaded.add(copy canonical);

  const source = try readSourceText(cache, canonical);
  const moduleSource = moduleSourceFor(config, canonical, source);
  // A parse `z lsp` kept for this exact input is reused; a new one is kept.
  let parsed = match (cachedParse(cache, moduleSource)) {
    some(kept) => kept;
    none => {
      let fresh = parseModuleSyntax(moduleSource);
      leaveOutClashes(inout fresh);
      if (cache.keepsParses) keepParse(inout cache, moduleSource, fresh);
      select fresh;
    }
  };
  // The imports that cannot be loaded, left out below.
  let missing = Array<usize>();
  let loadErrors = Array<ModuleResolveError>();
  let dependencies = Array<String>();
  // A re-export names a Z source module; the module graph reports one that
  // names a standard module.
  for (const declaration of parsed.program.reexports) {
    if (isLocalModuleHeader(declaration.header)) {
      dependencies.push(importedModulePath(canonical, declaration.header));
      continue;
    }
    if (isStandardModuleHeader(declaration.header)) {
      match (sourceStandardModulePath(declaration.header)) {
        some(path) => dependencies.push(path);
        none => {}
      }
      continue;
    }
    match (sourcePackageModulePath(config, declaration.header)) {
      some(path) => {
        dependencies.push(path);
        continue;
      }
      none => {}
    }
    match (sourcePackageRootForHeader(config, declaration.header)) {
      some(packageRoot) => {
        const subpath = declaration.header.copyBytes(
          packageRoot.byteLength + 1,
          declaration.header.byteLength
        );
        loadErrors.push(moduleResolutionError(ModuleResolveErrorKind.missingModule, canonical,
          `package "${packageRoot}" does not export subpath "./${subpath}"`, declaration.line, declaration.column));
        missing.push(declaration.offset);
        continue;
      }
      none => {}
    }
    loadErrors.push(moduleResolutionError(ModuleResolveErrorKind.missingModule, canonical,
      `re-exports name a Z source module; ${declaration.header} is not one`, declaration.line, declaration.column));
    missing.push(declaration.offset);
  }
  for (const declaration of parsed.program.imports) {
    if (isLocalModuleHeader(declaration.header)) {
      dependencies.push(importedModulePath(canonical, declaration.header));
      continue;
    }
    if (isStandardModuleHeader(declaration.header)) {
      match (sourceStandardModulePath(declaration.header)) {
        some(path) => dependencies.push(path);
        none => {}
      }
      continue;
    }
    match (sourcePackageModulePath(config, declaration.header)) {
      some(path) => {
        dependencies.push(path);
        continue;
      }
      none => {}
    }
    match (sourcePackageRootForHeader(config, declaration.header)) {
      some(packageRoot) => {
        const subpath = declaration.header.copyBytes(
          packageRoot.byteLength + 1,
          declaration.header.byteLength
        );
        loadErrors.push(moduleResolutionError(ModuleResolveErrorKind.missingModule, canonical,
          `package "${packageRoot}" does not export subpath "./${subpath}"`, declaration.line, declaration.column));
        missing.push(declaration.offset);
        continue;
      }
      none => {}
    }
    const header = copy declaration.header;
    const line = declaration.line;
    const column = declaration.column;
    const foreignKey = `${canonical}\n${header}`;
    if (!loadedForeign.has(foreignKey)) {
      loadedForeign.add(copy foreignKey);
      const foreignOutcome = attempt loadForeignModuleContract(
        parsed.path,
        moduleSource.source,
        declaration.moduleName,
        header,
        line,
        column,
        config,
        inout sharedForeignContractKeys,
        inout sharedForeignContracts,
        inout cache
      );
      match (foreignOutcome) {
        success(foreignModule) => foreignModules.push(foreignModule);
        failure(message) => {
          const summary = importMessage(message, `${canonical}:${line}:${column}: error: `);
          let error = moduleResolutionError(ModuleResolveErrorKind.missingModule, canonical, summary, line, column);
          error.worded = message;
          loadErrors.push(error);
          // It is loaded once, whatever number of imports name it.
          for (const other of parsed.program.imports) {
            if (other.header == declaration.header) missing.push(other.offset);
          }
        }
      }
    }
  }
  if (missing.length > 0) {
    let program = copy parsed.program;
    const found = leaveOut(inout program, missing);
    parsed.program = program;
    for (const error of loadErrors) { parsed.loadErrors.push(copy error); }
  }
  modules.push(parsed);
  for (const dependency of dependencies) {
    // The check reports an import of a file there is not.
    if (!fs.exists(dependency)) continue;
    try loadModule(
      dependency,
      config,
      inout loaded,
      inout loadedForeign,
      inout modules,
      inout foreignModules,
      inout sharedForeignContractKeys,
      inout sharedForeignContracts,
      inout cache
    );
  }
}

// Once every file is loaded: the one module that has none.
function loadIterationModule(inout modules: Array<ParsedModule>): void throws String {
  match (attempt addIterationModule(inout modules)) {
    success => {}
    failure(error) => throw diagnosticMessage(error, iterationModuleSource);
  }
}

// `release` is the build mode `build.release` and `if comptime` see; `z check`,
// `z test`, and `z emit` load in debug mode. `wholePackage` also loads what the
// project's library offers and its entry doesn't reach.
export function loadProject(
  in entryPath: String,
  in generatedPath: Option<String>,
  release: boolean,
  wholePackage: boolean
): NativeProject throws String {
  let cache = SourceCache({});
  const loaded = attempt loadCachedProject(entryPath, generatedPath, release, wholePackage, inout cache);
  // Not in loadCachedProject, which `z lsp` checks with on every edit.
  evictForeignCaches(inout cache);
  return match (loaded) {
    success(project) => {
      if (project.errors.length > 0) throw errorList(project.errors);
      select project;
    }
    failure(message) => throw message;
  };
}

// How many errors a command prints; `z lsp` publishes them all.
const PRINTED_ERRORS: usize = 20;

function errorList(in errors: Array<String>): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < errors.length && index < PRINTED_ERRORS) {
    if (index > 0) output.append("\n\n");
    output.append(errors[index]);
    index = index + 1;
  }
  const rest = errors.length - index;
  if (rest > 0) output.append(`\n\nand ${rest} more ${rest == 1 ? "error" : "errors"}`);
  return output.finish();
}

// The error with its source line, read through `cache`.
function errorMessage(in cache: SourceCache, in error: ModuleResolveError): String {
  if (error.worded.byteLength > 0) return copy error.worded;
  return match (attempt readSourceText(cache, error.path)) {
    success(source) => diagnosticMessage(error, source);
    failure(_) => error.code.byteLength > 0
      ? `${error.path}:${error.line}:${error.column}: error[${error.code}]: ${error.message}`
      : `${error.path}:${error.line}:${error.column}: error: ${error.message}`;
  };
}

function errorMessages(in cache: SourceCache, in errors: Array<ModuleResolveError>): Array<String> {
  let messages = Array<String>();
  for (const error of errors) { messages.push(errorMessage(cache, error)); }
  return messages;
}

// As loadProject, reading through `cache` and keeping what it can reuse. A
// project whose check found errors is returned with them, not ready to lower.
export function loadCachedProject(
  in entryPath: String,
  in generatedPath: Option<String>,
  release: boolean,
  wholePackage: boolean,
  inout cache: SourceCache
): NativeProject throws String {
  forgetStamps(inout cache);
  cache.unsharedEntries = Set<String>();
  const normalizedEntry = normalizedModulePath(entryPath);
  const canonicalEntry = try canonicalModulePath(normalizedEntry);
  let config = try loadProjectConfig(canonicalEntry);
  match (in generatedPath) {
    some(path) => try applyGeneratedBuildOverlay(inout config, path);
    none => {}
  }
  let loaded = Set<String>();
  let loadedForeign = Set<String>();
  let modules = Array<ParsedModule>();
  let foreignModules = Array<NativeForeignModuleContract>();
  let sharedForeignContractKeys = Array<String>();
  let sharedForeignContracts = Array<NativeForeignContractSet>();
  let roots = Array<String>(copy canonicalEntry);
  if (wholePackage) {
    const exports = packageExports(config);
    for (const exported of exports) { roots.push(copy exported.path); }
  }
  for (const root of roots) {
    try loadModule(
      root,
      config,
      inout loaded,
      inout loadedForeign,
      inout modules,
      inout foreignModules,
      inout sharedForeignContractKeys,
      inout sharedForeignContracts,
      inout cache
    );
  }
  try loadIterationModule(inout modules);

  let remaining = Array<ParsedModule>();
  const baseGraphOutcome = attempt checkParsedModules(
    modules,
    canonicalEntry,
    foreignModules,
    inout remaining,
    inout cache.foreignSignatures
  );
  let graph = match (baseGraphOutcome) {
    success(graph) => graph;
    failure(error) => throw errorMessage(cache, error);
  };
  if (remaining.length > 0) modules = remaining;
  if (graph.errors.length > 0) {
    const errors = errorMessages(cache, graph.errors);
    return NativeProject({ entryPath: canonicalEntry, config, modules, foreignModules, graph, errors });
  }
  if (config.generatedCallAdapters.length > 0) {
    let generatedPaths = Array<String>();
    {
      // Adapter discovery needs the first checked graph, but rebuilding the
      // adapted graph does not. Release its SDK-sized semantic tables before
      // constructing their replacement instead of keeping both graphs alive.
      const initialGraph = move graph;
      generatedPaths = try applyGeneratedCallAdapters(
        inout modules,
        initialGraph,
        config
      );
    }
    for (const adapterModulePath of generatedPaths) {
      try loadModule(
        adapterModulePath,
        config,
        inout loaded,
        inout loadedForeign,
        inout modules,
        inout foreignModules,
        inout sharedForeignContractKeys,
        inout sharedForeignContracts,
        inout cache
      );
    }
    try loadIterationModule(inout modules);
    try requireSingleAdapterExports(modules, config);
    let adaptedRemaining = Array<ParsedModule>();
    const adaptedGraphOutcome = attempt checkParsedModules(
      modules,
      canonicalEntry,
      foreignModules,
      inout adaptedRemaining,
      inout cache.foreignSignatures
    );
    const adaptedGraph = match (adaptedGraphOutcome) {
      success(adapted) => adapted;
      failure(error) => throw errorMessage(cache, error);
    };
    graph = adaptedGraph;
    if (adaptedRemaining.length > 0) modules = adaptedRemaining;
    if (graph.errors.length > 0) {
      const errors = errorMessages(cache, graph.errors);
      return NativeProject({ entryPath: canonicalEntry, config, modules, foreignModules, graph, errors });
    }
  }
  // One load needs them no longer; `z lsp` shares them with its next check.
  if (!cache.keepsParses) cache.foreignSignatures = Array<ForeignTypeSignatures>();
  match (attempt prepareCheckedModules(inout modules, inout graph, release)) {
    success => {}
    failure(error) => {
      let errors = Array<String>();
      errors.push(errorMessage(cache, error));
      return NativeProject({ entryPath: canonicalEntry, config, modules, foreignModules, graph, errors });
    }
  }
  // A framework header links its framework, as in Stage 0, so a single-file
  // program importing <AppKit/AppKit.h> needs no manifest entry.
  for (const foreignModule of foreignModules) {
    if (foreignModule.contracts.framework.byteLength == 0) continue;
    let listed = false;
    for (const existing of config.linkFrameworks) {
      if (existing == foreignModule.contracts.framework) listed = true;
    }
    if (!listed) config.linkFrameworks.push(copy foreignModule.contracts.framework);
  }
  // Threads that place work on main may run under the Darwin main run loop:
  // Stage 0 links CoreFoundation for such a program, so its headers may use
  // the run loop without a manifest entry.
  const frameworkPlatform = match (in config.platform) {
    some(value) => copy value;
    none => compilerHostPlatform();
  };
  if (frameworkPlatform == "macos") {
    let runLoopProgram = false;
    for (const module of modules) {
      if (programPlacesWorkFromThreads(module.program)) runLoopProgram = true;
    }
    let listed = false;
    for (const existing of config.linkFrameworks) {
      if (existing == "CoreFoundation") listed = true;
    }
    if (runLoopProgram && !listed) config.linkFrameworks.push("CoreFoundation");
  }
  // Foreign imports are resolved relative to their declaring source module.
  // The emitted translation unit lives elsewhere, so final compilation needs
  // those same directories, including generated modules and a nested entry.
  // Add them only after import resolution; this is an effective build setting,
  // not a change to which headers the foreign importer is allowed to discover.
  let includeDirectories = Set<String>();
  includeDirectories.add(copy config.directory);
  for (const directory of config.includeDirectories) {
    includeDirectories.add(copy directory);
  }
  const entryDirectory = directoryName(canonicalEntry);
  if (!includeDirectories.has(entryDirectory)) {
    includeDirectories.add(copy entryDirectory);
    config.includeDirectories.push(copy entryDirectory);
  }
  for (const moduleIndex of graph.dependencyOrder) {
    const directory = directoryName(graph.modules[moduleIndex].path);
    if (!includeDirectories.has(directory)) {
      includeDirectories.add(copy directory);
      config.includeDirectories.push(copy directory);
    }
  }
  return NativeProject({
    entryPath: canonicalEntry,
    config,
    modules,
    foreignModules,
    graph,
  });
}

// As loadProject, resolving declarations only: no body is checked or prepared
// for lowering, and generated call adapters, which need checked bodies, are
// not applied. What does not parse or load is left out, with its error listed.
export function loadProjectDeclarations(
  in entryPath: String,
  in generatedPath: Option<String>,
  wholePackage: boolean
): NativeProjectDeclarations throws String {
  let cache = SourceCache({});
  const normalizedEntry = normalizedModulePath(entryPath);
  const canonicalEntry = try canonicalModulePath(normalizedEntry);
  let config = try loadProjectConfig(canonicalEntry);
  match (in generatedPath) {
    some(path) => try applyGeneratedBuildOverlay(inout config, path);
    none => {}
  }
  let loaded = Set<String>();
  let loadedForeign = Set<String>();
  let modules = Array<ParsedModule>();
  let foreignModules = Array<NativeForeignModuleContract>();
  let sharedForeignContractKeys = Array<String>();
  let sharedForeignContracts = Array<NativeForeignContractSet>();
  let roots = Array<String>(copy canonicalEntry);
  if (wholePackage) {
    const exports = packageExports(config);
    for (const exported of exports) { roots.push(copy exported.path); }
  }
  for (const root of roots) {
    try loadModule(
      root,
      config,
      inout loaded,
      inout loadedForeign,
      inout modules,
      inout foreignModules,
      inout sharedForeignContractKeys,
      inout sharedForeignContracts,
      inout cache
    );
  }
  try loadIterationModule(inout modules);
  evictForeignCaches(inout cache);
  let errors = Array<ModuleResolveError>();
  for (const module of modules) {
    const found = moduleLoadErrors(module);
    for (const error of found) { errors.push(copy error); }
  }
  const graphOutcome = attempt resolveModuleDeclarations(
    modules,
    canonicalEntry,
    foreignModules,
    inout errors
  );
  const graph = match (graphOutcome) {
    success(graph) => graph;
    failure(error) => throw `${error.path}:${error.line}:${error.column}: error: ${error.message}`;
  };
  match (executableEntryError(modules, graph.entry, false)) {
    some(error) => errors.push(error);
    none => {}
  }
  return NativeProjectDeclarations({ config, modules, graph, errors });
}

// `main`, where an entry declares one, has the signature a program needs; with
// `required`, the entry must declare it.
export function validateExecutableEntry(
  in project: NativeProject,
  required: boolean
): void throws String {
  match (executableEntryError(project.modules, project.graph.entry, required)) {
    some(error) => {
      const label = error.code.byteLength > 0 ? `error[${error.code}]: ` : "";
      throw `${error.path}:${error.line}:${error.column}: ${label}${error.message}`;
    }
    none => {}
  }
}

function executableEntryError(
  in modules: Array<ParsedModule>,
  entry: usize,
  required: boolean
): Option<ModuleResolveError> {
  const path = view modules[entry].path;
  for (const declaration of modules[entry].program.functions) {
    if (declaration.name != "main") continue;
    // The entry point is found by name, so it has one declaration.
    if (declaration.overloaded) {
      return Option.some(codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        "Z0603",
        path,
        "main names an overloaded function",
        declaration.line,
        declaration.column,
        1
      ));
    }
    if (
      declaration.parameters.length != 0
      || declaration.returnType.name != "i32"
    ) {
      return Option.some(moduleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        path,
        "`main` must have signature `function main(): i32`",
        declaration.line,
        declaration.column
      ));
    }
    match (in declaration.errorType) {
      some(_) => {
        if (!declaration.asynchronous) {
          return Option.some(moduleResolutionError(
            ModuleResolveErrorKind.typeMismatch,
            path,
            "`main` cannot throw in the bootstrap runtime",
            declaration.line,
            declaration.column
          ));
        }
      }
      none => {}
    }
    return Option<ModuleResolveError>.none;
  }
  if (required) {
    return Option.some(moduleResolutionError(
      ModuleResolveErrorKind.missingExport,
      path,
      "program must declare `function main(): i32`",
      1,
      1
    ));
  }
  return Option<ModuleResolveError>.none;
}

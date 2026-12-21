import fs from "std/fs";
import process from "std/process";
import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import {
  decodeRawForeignDeclarations,
} from "../frontend/foreign-declaration-protocol.zs";
import {
  normalizeForeignContracts,
  NativeForeignContractSet,
  parseForeignContracts,
  RawForeignContractSet,
  RawForeignFunctionContract,
  RawForeignTypeContract,
} from "../frontend/foreign-contracts.zs";
import {
  directoryName,
  normalizedModulePath,
} from "../frontend/module-paths.zs";
import { ParsedModule } from "../frontend/module-symbols.zs";
import {
  NativeForeignModuleContract,
} from "../frontend/semantic-foreign.zs";
import { ModuleSource } from "../frontend/semantic-model.zs";
import {
  sourceDiagnostic,
} from "./diagnostics.zs";
import {
  compilerEnvironment,
  compilerFileStamp,
  compilerHostPlatform,
  compilerRemoveFile,
} from "./host-platform.zs";
import {
  NativeProjectConfig,
} from "./project-manifest.zs";

// Unsaved editor text standing in for the file at `path`.
export struct OverlayText {
  path: String;
  text: String;
}

// A header import's contract, under the identity of everything it was read
// from and the dependency stamp its artifact had ("" when none was taken).
export struct CachedContract {
  identity: String;
  stamp: String;
  contract: NativeForeignModuleContract;
}

// A module's parse and the input it was parsed from.
export struct CachedParse {
  input: ModuleSource;
  module: ParsedModule;
}

// What a long-lived checker (`z lsp`) keeps between checks: unsaved editor
// text, the contract of each header import and, with `keepsParses`, the
// parse of each module. Contracts and parses are reused while their inputs
// are unchanged. `fileStamps` holds each foreign dependency's stamp for one
// load, at its path's index, so header imports that share system headers
// stat them once; `toolchainStamp` is taken once per load as well.
export struct SourceCache {
  overlay: Array<OverlayText> = Array<OverlayText>();
  foreignContracts: Array<CachedContract> = Array<CachedContract>();
  keepsParses: boolean = false;
  parseIndices: Map<String, usize> = Map<String, usize>();
  parses: Array<CachedParse> = Array<CachedParse>();
  fileStampIndices: Map<String, usize> = Map<String, usize>();
  fileStamps: Array<String> = Array<String>();
  toolchainStamp: String = "";
}

export function setOverlay(inout cache: SourceCache, in path: String, in text: String): void {
  let index: usize = 0;
  while (index < cache.overlay.length) {
    if (cache.overlay[index].path == path) {
      cache.overlay[index].text = copy text;
      return;
    }
    index = index + 1;
  }
  cache.overlay.push(OverlayText({ path: copy path, text: copy text }));
}

export function removeOverlay(inout cache: SourceCache, in path: String): void {
  let kept = Array<OverlayText>();
  for (const entry of cache.overlay) {
    if (entry.path != path) kept.push(copy entry);
  }
  cache.overlay = move kept;
}

// Where Z sources and `.zd` contracts are read: the overlay, else the disk.
export function readSourceText(in cache: SourceCache, in path: String): String throws String {
  for (const entry of cache.overlay) {
    if (entry.path == path) return copy entry.text;
  }
  return try fs.readText(path);
}

function cachedContract(in cache: SourceCache, in identity: String, in stamp: String): Option<NativeForeignModuleContract> {
  for (const entry of cache.foreignContracts) {
    if (entry.identity == identity && entry.stamp == stamp) return Option.some(copy entry.contract);
  }
  return Option<NativeForeignModuleContract>.none;
}

// Keeps a contract in place of any earlier one of its identity.
function keepContract(inout cache: SourceCache, in identity: String, in stamp: String, in contract: NativeForeignModuleContract): void {
  let index: usize = 0;
  while (index < cache.foreignContracts.length) {
    if (cache.foreignContracts[index].identity == identity) {
      cache.foreignContracts[index] = CachedContract({ identity: copy identity, stamp: copy stamp, contract: copy contract });
      return;
    }
    index = index + 1;
  }
  cache.foreignContracts.push(CachedContract({ identity: copy identity, stamp: copy stamp, contract: copy contract }));
}

function sameModuleSource(in left: ModuleSource, in right: ModuleSource): boolean {
  if (
    left.path != right.path || left.source != right.source
    || left.packageIdentity != right.packageIdentity
    || left.targetPlatform != right.targetPlatform
    || left.targetArchitecture != right.targetArchitecture
    || left.targetMinimumVersion != right.targetMinimumVersion
    || left.packageSpecifiers.length != right.packageSpecifiers.length
  ) return false;
  let index: usize = 0;
  while (index < left.packageSpecifiers.length) {
    if (left.packageSpecifiers[index] != right.packageSpecifiers[index]) return false;
    index = index + 1;
  }
  return true;
}

// The parse kept for exactly this input, if any.
export function cachedParse(in cache: SourceCache, in input: ModuleSource): Option<ParsedModule> {
  match (cache.parseIndices.get(input.path)) {
    some(found) => {
      const index: usize = found;
      if (sameModuleSource(cache.parses[index].input, input)) return Option.some(copy cache.parses[index].module);
    }
    none => {}
  }
  return Option<ParsedModule>.none;
}

// Keeps a module's parse in place of any earlier one of its path.
export function keepParse(inout cache: SourceCache, in input: ModuleSource, in module: ParsedModule): void {
  match (cache.parseIndices.get(input.path)) {
    some(found) => {
      const index: usize = found;
      cache.parses[index] = CachedParse({ input: copy input, module: copy module });
      return;
    }
    none => {}
  }
  cache.parseIndices.set(copy input.path, cache.parses.length);
  cache.parses.push(CachedParse({ input: copy input, module: copy module }));
}

function isPathSlash(byte: u8): boolean {
  return byte == 47 || byte == 92;
}

function isAbsolutePath(in path: String): boolean {
  if (path.byteLength > 0 && isPathSlash(path.byteAt(0))) return true;
  return (
    path.byteLength >= 3
    && (
      (path.byteAt(0) >= 65 && path.byteAt(0) <= 90)
      || (path.byteAt(0) >= 97 && path.byteAt(0) <= 122)
    )
    && path.byteAt(1) == 58
    && isPathSlash(path.byteAt(2))
  );
}

function baseName(in path: String): String {
  let index = path.byteLength;
  while (index > 0) {
    index = index - 1;
    if (isPathSlash(path.byteAt(index))) {
      return path.copyBytes(index + 1, path.byteLength);
    }
  }
  return copy path;
}

function adjacentForeignAdapter(in executablePath: String): String {
  const directory = directoryName(executablePath);
  const adjacent = normalizedModulePath(
    `${directory}/z-foreign-adapter`
  );
  if (fs.exists(adjacent)) return adjacent;
  const adjacentWindows = normalizedModulePath(
    `${directory}/z-foreign-adapter.exe`
  );
  if (fs.exists(adjacentWindows)) return adjacentWindows;
  return "z-foreign-adapter";
}

function foreignAdapterProgram(): String {
  return match (attempt process.executablePath()) {
    success(executablePath) => adjacentForeignAdapter(executablePath);
    failure(_) => "z-foreign-adapter";
  };
}

export function existingForeignContract(
  in modulePath: String,
  in header: String,
  in config: NativeProjectConfig
): Option<String> {
  let candidates = Array<String>();
  if (isAbsolutePath(header)) {
    candidates.push(`${header}.zd`);
  } else {
    const sourceDirectory = directoryName(modulePath);
    candidates.push(
      normalizedModulePath(`${sourceDirectory}/${header}.zd`)
    );
    const flatName = baseName(header);
    candidates.push(
      normalizedModulePath(`${sourceDirectory}/${flatName}.zd`)
    );
    for (const includeDirectory of config.includeDirectories) {
      candidates.push(
        normalizedModulePath(`${includeDirectory}/${header}.zd`)
      );
      candidates.push(
        normalizedModulePath(`${includeDirectory}/${flatName}.zd`)
      );
    }
  }
  for (const candidate of candidates) {
    if (fs.exists(candidate)) return Option.some(copy candidate);
  }
  return Option<String>.none;
}

function resolvedForeignHeader(
  in modulePath: String,
  in header: String,
  in config: NativeProjectConfig
): String {
  if (isAbsolutePath(header)) return normalizedModulePath(header);
  const sourceDirectory = directoryName(modulePath);
  const sourceCandidate = normalizedModulePath(
    `${sourceDirectory}/${header}`
  );
  if (fs.exists(sourceCandidate)) return sourceCandidate;
  for (const includeDirectory of config.includeDirectories) {
    const candidate = normalizedModulePath(
      `${includeDirectory}/${header}`
    );
    if (fs.exists(candidate)) return candidate;
  }
  return sourceCandidate;
}

function resolvedDeclaredHeader(
  in contractPath: String,
  in moduleSpecifier: String
): String {
  if (isAbsolutePath(moduleSpecifier)) {
    return normalizedModulePath(moduleSpecifier);
  }
  const contractDirectory = directoryName(contractPath);
  return normalizedModulePath(`${contractDirectory}/${moduleSpecifier}`);
}

function inferredForeignContracts(in header: String): RawForeignContractSet {
  return RawForeignContractSet({
    moduleSpecifier: header.copyBytes(0, header.byteLength),
    lifetimes: Array<String>(),
    types: Array<RawForeignTypeContract>(),
    functions: Array<RawForeignFunctionContract>(),
  });
}

struct CacheHash {
  first: u8;
  second: u8;
  third: u8;
  fourth: u8;
  fifth: u8;
  sixth: u8;
  seventh: u8;
  eighth: u8;
  lane: usize;
}

function hashByte(inout hash: CacheHash, byte: u8): void {
  if (hash.lane == 0) {
    hash.first = hash.first ^ byte ^ hash.eighth;
  } else if (hash.lane == 1) {
    hash.second = hash.second ^ byte ^ hash.first;
  } else if (hash.lane == 2) {
    hash.third = hash.third ^ byte ^ hash.second;
  } else if (hash.lane == 3) {
    hash.fourth = hash.fourth ^ byte ^ hash.third;
  } else if (hash.lane == 4) {
    hash.fifth = hash.fifth ^ byte ^ hash.fourth;
  } else if (hash.lane == 5) {
    hash.sixth = hash.sixth ^ byte ^ hash.fifth;
  } else if (hash.lane == 6) {
    hash.seventh = hash.seventh ^ byte ^ hash.sixth;
  } else {
    hash.eighth = hash.eighth ^ byte ^ hash.seventh;
  }
  hash.lane = hash.lane + 1;
  if (hash.lane == 8) hash.lane = 0;
}

function hashText(inout hash: CacheHash, in value: String): void {
  let index: usize = 0;
  while (index < value.byteLength) {
    hashByte(inout hash, value.byteAt(index));
    index = index + 1;
  }
  hashByte(inout hash, 255);
}

function appendHexDigit(inout output: TextBuffer, value: u8): void {
  if (value < 10) {
    output.appendAscii(48 + value);
  } else {
    output.appendAscii(87 + value);
  }
}

function appendHexByte(inout output: TextBuffer, value: u8): void {
  appendHexDigit(inout output, value >> 4);
  appendHexDigit(inout output, value & 15);
}

function cacheIdentity(
  in modulePath: String,
  in header: String,
  in contractPath: String,
  in contractSource: String,
  in config: NativeProjectConfig
): String {
  let hash = CacheHash({
    first: 19,
    second: 47,
    third: 73,
    fourth: 101,
    fifth: 131,
    sixth: 157,
    seventh: 193,
    eighth: 229,
    lane: 0,
  });
  hashText(inout hash, "zfdcl-cache-v1");
  hashText(inout hash, modulePath);
  hashText(inout hash, header);
  hashText(inout hash, contractPath);
  hashText(inout hash, contractSource);
  hashText(inout hash, config.directory);
  for (const includeDirectory of config.includeDirectories) {
    hashText(inout hash, includeDirectory);
  }
  hashText(inout hash, "defines");
  for (const define of config.defines) {
    hashText(inout hash, define);
  }
  match (in config.platform) {
    some(platform) => hashText(inout hash, platform);
    none => hashText(inout hash, "host-default");
  }
  match (in config.minimumVersion) {
    some(version) => hashText(inout hash, version);
    none => hashText(inout hash, "");
  }
  let output = TextBuffer();
  appendHexByte(inout output, hash.first);
  appendHexByte(inout output, hash.second);
  appendHexByte(inout output, hash.third);
  appendHexByte(inout output, hash.fourth);
  appendHexByte(inout output, hash.fifth);
  appendHexByte(inout output, hash.sixth);
  appendHexByte(inout output, hash.seventh);
  appendHexByte(inout output, hash.eighth);
  return output.finish();
}

// Each file's stamp, taken once per load.
function fileStamp(inout cache: SourceCache, in path: String): String {
  match (cache.fileStampIndices.get(path)) {
    some(found) => {
      const index: usize = found;
      return copy cache.fileStamps[index];
    }
    none => {}
  }
  const stamp = compilerFileStamp(path);
  cache.fileStampIndices.set(copy path, cache.fileStamps.length);
  cache.fileStamps.push(copy stamp);
  return stamp;
}

// The modification time a file stamp starts with.
function stampTime(in stamp: String): String {
  let index: usize = 0;
  while (index < stamp.byteLength && stamp.byteAt(index) != 32) {
    index = index + 1;
  }
  return stamp.copyBytes(0, index);
}

// Whether a file stamp's modification time is at or after `since`, both
// decimal nanoseconds. A time before 1970 starts with "-" and never is.
function modifiedSince(in stamp: String, in since: String): boolean {
  const time = stampTime(stamp);
  if (time.byteLength > 0 && time.byteAt(0) == 45) return false;
  if (time.byteLength != since.byteLength) return time.byteLength > since.byteLength;
  let index: usize = 0;
  while (index < time.byteLength) {
    if (time.byteAt(index) != since.byteAt(index)) return time.byteAt(index) > since.byteAt(index);
    index = index + 1;
  }
  return true;
}

// What selects the Clang the adapter runs, and so its predefined macros and
// SDK, beyond the files it records: the selecting environment, the first
// `clang` on PATH and, on macOS, the `xcode-select` developer directory.
function toolchainLine(inout cache: SourceCache): String {
  if (cache.toolchainStamp.byteLength > 0) return copy cache.toolchainStamp;
  const searchPath = compilerEnvironment(0);
  let clang = "none";
  let start: usize = 0;
  let index: usize = 0;
  while (index <= searchPath.byteLength) {
    if (index == searchPath.byteLength || searchPath.byteAt(index) == 58) {
      let directory = searchPath.copyBytes(start, index);
      if (directory.byteLength == 0) directory = ".";
      const candidate = `${directory}/clang`;
      const stamp = fileStamp(inout cache, candidate);
      if (stamp.byteLength > 0) {
        clang = `${stamp} ${candidate}`;
        break;
      }
      start = index + 1;
    }
    index = index + 1;
  }
  let developerDirectory = "";
  if (compilerHostPlatform() == "macos") {
    developerDirectory = fileStamp(inout cache, "/var/db/xcode_select_link");
  }
  cache.toolchainStamp = `toolchain\tPATH=${searchPath}\tDEVELOPER_DIR=${compilerEnvironment(1)}\tSDKROOT=${compilerEnvironment(2)}\tTOOLCHAINS=${compilerEnvironment(3)}\tclang=${clang}\txcode-select=${developerDirectory}\n`;
  return copy cache.toolchainStamp;
}

// How the import, the toolchain, the adapter and every input the adapter
// recorded in `<artifact>.deps` look now, or "" when any of them cannot be
// stamped or, with `since`, was modified at or after that time.
// shortcut: a new header that would shadow a recorded one earlier on the include path is not seen, as with make and ninja depfiles; stamp the include directories too when that matters.
function dependencyStamp(
  inout cache: SourceCache,
  in artifactPath: String,
  in moduleName: String,
  in adapterProgram: String,
  in since: String
): String {
  const recorded = attempt fs.readText(`${artifactPath}.deps`);
  const dependencies = match (recorded) {
    success(text) => text;
    failure(_) => return "";
  };
  let output = TextBuffer();
  // The declaration stream qualifies names with the import's module name.
  output.append(`zfdcl-stamp-v1 ${moduleName}\n`);
  output.append(toolchainLine(inout cache));
  if (isAbsolutePath(adapterProgram)) {
    const adapterStamp = fileStamp(inout cache, adapterProgram);
    if (adapterStamp.byteLength == 0) return "";
    if (since.byteLength > 0 && modifiedSince(adapterStamp, since)) return "";
    output.append(`${adapterStamp} ${adapterProgram}\n`);
  } else {
    // A bare adapter is whichever one PATH, in the toolchain line, finds.
    output.append(`bare ${adapterProgram}\n`);
  }
  let start: usize = 0;
  let index: usize = 0;
  while (index < dependencies.byteLength) {
    if (dependencies.byteAt(index) != 0) {
      index = index + 1;
      continue;
    }
    if (index > start) {
      const path = dependencies.copyBytes(start, index);
      const stamp = fileStamp(inout cache, path);
      if (stamp.byteLength == 0) return "";
      if (since.byteLength > 0 && modifiedSince(stamp, since)) return "";
      output.append(`${stamp} ${path}\n`);
    }
    start = index + 1;
    index = index + 1;
  }
  // The adapter ends every path with NUL.
  if (start != dependencies.byteLength) return "";
  return output.finish();
}

// Whether the adapter's outputs for this artifact exist and the stamp the
// driver wrote after producing them is still `stamp`.
function artifactIsCurrent(in artifactPath: String, in stamp: String): boolean {
  if (
    stamp.byteLength == 0
    || !fs.exists(artifactPath)
    || !fs.exists(`${artifactPath}.meta`)
  ) return false;
  const stored = attempt fs.readText(`${artifactPath}.stamp`);
  return match (stored) {
    success(text) => text == stamp;
    failure(_) => false;
  };
}

function writeMarker(in marker: String): void throws String {
  const directory = directoryName(marker);
  try fs.createDirectories(directory);
  // Writing bytes, not only truncating, is what updates the modification time.
  try fs.writeText(marker, "started\n");
}

// The filesystem's time now, as the modification time of a fresh `marker`,
// or "" when it cannot be written.
function filesystemTime(in marker: String): String {
  const written = attempt writeMarker(marker);
  match (written) {
    success => {}
    failure(_) => return "";
  }
  const stamp = compilerFileStamp(marker);
  return stampTime(stamp);
}

function writeStamp(in artifactPath: String, in stamp: String): void throws String {
  const pendingPath = `${artifactPath}.stamp.pending`;
  try fs.writeText(pendingPath, stamp);
  try fs.replace(pendingPath, `${artifactPath}.stamp`);
}

function runForeignAdapter(
  in adapterProgram: String,
  in modulePath: String,
  in moduleSource: String,
  in header: String,
  line: usize,
  column: usize,
  in config: NativeProjectConfig,
  in artifactPath: String
): void throws String {
  let adapterArguments = Array<String>();
  adapterArguments.push(copy modulePath);
  adapterArguments.push(copy header);
  adapterArguments.push(copy artifactPath);
  // The adapter takes these settings rather than reading z.json, so headers
  // see exactly the directories this driver resolved, `platforms` included.
  for (const includeDirectory of config.includeDirectories) {
    adapterArguments.push("--include");
    adapterArguments.push(copy includeDirectory);
  }
  for (const define of config.defines) {
    adapterArguments.push("--define");
    adapterArguments.push(copy define);
  }
  match (in config.platform) {
    some(platform) => match (in config.minimumVersion) {
      some(version) => {
        adapterArguments.push("--deployment-target");
        adapterArguments.push(copy platform);
        adapterArguments.push(copy version);
      }
      none => {}
    }
    none => {}
  }
  const adapterOutcome = attempt process.run(
    adapterProgram,
    adapterArguments
  );
  const adapterStatus = match (adapterOutcome) {
    success(status) => status;
    failure(message) => throw sourceDiagnostic(
      modulePath,
      line,
      column,
      `could not launch z-foreign-adapter for "${header}": ${message}`,
      moduleSource
    );
  };
  if (adapterStatus != 0) {
    throw sourceDiagnostic(
      modulePath,
      line,
      column,
      `foreign adapter failed for "${header}" with exit code ${adapterStatus}`,
      moduleSource
    );
  }
}

export function loadForeignModuleContract(
  in modulePath: String,
  in moduleSource: String,
  in moduleName: String,
  in header: String,
  line: usize,
  column: usize,
  in config: NativeProjectConfig,
  inout sharedContractKeys: Array<String>,
  inout sharedContracts: Array<NativeForeignContractSet>,
  inout cache: SourceCache
): NativeForeignModuleContract throws String {
  let contractPath = "";
  let contractSource = "";
  let contracts = inferredForeignContracts(header);
  match (existingForeignContract(
    modulePath,
    header,
    config
  )) {
    some(path) => {
      contractPath = move path;
      contractSource = try readSourceText(cache, contractPath);
      contracts = try parseForeignContracts(copy contractSource, contractPath);
    }
    none => {}
  }
  const identity = cacheIdentity(
    modulePath,
    header,
    contractPath,
    contractSource,
    config
  );
  const artifactPath = normalizedModulePath(
    `${config.directory}/.z-cache/foreign/${identity}.zfdcl`
  );
  const adapterProgram = foreignAdapterProgram();
  // A contract, kept or on disk, is current while its stamp is: a header
  // edited on disk is seen at the next check, `z lsp` included.
  let stamp = dependencyStamp(inout cache, artifactPath, moduleName, adapterProgram, "");
  match (cachedContract(cache, identity, stamp)) {
    some(cached) => return cached;
    none => {}
  }
  if (!artifactIsCurrent(artifactPath, stamp)) {
    // An input modified once the adapter may have read it would be stamped
    // in a state the artifact may not reflect, so such a run records no stamp.
    const marker = `${artifactPath}.started`;
    const started = filesystemTime(marker);
    const ran = attempt runForeignAdapter(
      adapterProgram,
      modulePath,
      moduleSource,
      header,
      line,
      column,
      config,
      artifactPath
    );
    compilerRemoveFile(marker);
    match (ran) {
      success => {}
      failure(message) => throw message;
    }
    stamp = "";
    if (started.byteLength > 0) {
      stamp = dependencyStamp(inout cache, artifactPath, moduleName, adapterProgram, started);
    }
    const written = attempt writeStamp(artifactPath, stamp);
    match (written) {
      success => {}
      // An unwritten stamp only means the adapter runs again next time.
      failure(_) => {}
    }
  }
  const producerCacheKey = try fs.readText(`${artifactPath}.meta`);
  const sharedContractKey = `${producerCacheKey}\n${moduleName}`;
  let sharedIndex: usize = 0;
  while (sharedIndex < sharedContractKeys.length) {
    if (sharedContractKeys[sharedIndex] == sharedContractKey) {
      const shared = NativeForeignModuleContract({
        modulePath: modulePath.copyBytes(0, modulePath.byteLength),
        cacheKey: producerCacheKey,
        dependencyPath: `${artifactPath}.deps`,
        contracts: sharedContracts[sharedIndex],
      });
      keepContract(inout cache, identity, stamp, shared);
      return shared;
    }
    sharedIndex = sharedIndex + 1;
  }
  const declarationSource = try fs.readText(artifactPath);
  const declarations = try decodeRawForeignDeclarations(declarationSource);
  if (contractPath.byteLength > 0) {
    const declaredHeader = resolvedDeclaredHeader(
      contractPath,
      contracts.moduleSpecifier
    );
    const importedHeader = resolvedForeignHeader(modulePath, header, config);
    const exactSpecifier = contracts.moduleSpecifier == header;
    if (
      declaredHeader != importedHeader
      && (!exactSpecifier || fs.exists(declaredHeader))
    ) {
      throw sourceDiagnostic(
        contractPath,
        1,
        1,
        `Z declaration module "${contracts.moduleSpecifier}" does not match imported header "${header}"; resolved "${declaredHeader}" instead of "${importedHeader}"`,
        contractSource
      );
    }
    contracts.moduleSpecifier = header.copyBytes(0, header.byteLength);
  }
  const normalizedOutcome = attempt normalizeForeignContracts(
    contracts,
    declarations,
    header
  );
  const normalized = match (normalizedOutcome) {
    success(value) => value;
    // Contract checks name the declaration; the import says where it came from.
    failure(message) => throw sourceDiagnostic(
      modulePath,
      line,
      column,
      message,
      moduleSource
    );
  };
  sharedContractKeys.push(move sharedContractKey);
  sharedContracts.push(normalized);
  const loaded = NativeForeignModuleContract({
    modulePath: modulePath.copyBytes(0, modulePath.byteLength),
    cacheKey: producerCacheKey,
    dependencyPath: `${artifactPath}.deps`,
    contracts: normalized,
  });
  keepContract(inout cache, identity, stamp, loaded);
  return loaded;
}

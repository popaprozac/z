import fs from "std/fs";
import process from "std/process";
import { Map, Set } from "std/collections";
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
import { sha256, stringBytes } from "./content-hash.zs";
import {
  sourceDiagnostic,
} from "./diagnostics.zs";
import {
  compilerEnvironment,
  compilerFileOlderThan,
  compilerFileStamp,
  compilerHostArchitecture,
  compilerHostPlatform,
  compilerRemoveFile,
  compilerTemporaryDirectory,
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
// `adapterProject` is the project a load ran the adapter for, else "".
export struct SourceCache {
  overlay: Array<OverlayText> = Array<OverlayText>();
  foreignContracts: Array<CachedContract> = Array<CachedContract>();
  keepsParses: boolean = false;
  parseIndices: Map<String, usize> = Map<String, usize>();
  parses: Array<CachedParse> = Array<CachedParse>();
  fileStampIndices: Map<String, usize> = Map<String, usize>();
  fileStamps: Array<String> = Array<String>();
  toolchainStamp: String = "";
  adapterProject: String = "";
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

// How the import, the toolchain and the adapter look now: what every stamp
// starts with, or "" when the adapter cannot be stamped or, with `since`, was
// modified at or after that time.
function producerStamp(
  inout cache: SourceCache,
  in moduleName: String,
  in adapterProgram: String,
  in since: String
): String {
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
  return output.finish();
}

// The stamp of an artifact whose adapter recorded `<artifact>.deps`.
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
  return recordedStamp(inout cache, dependencies, moduleName, adapterProgram, since);
}

// The producer stamp followed by how every recorded input looks now, or ""
// when any of them cannot be stamped or, with `since`, was modified at or
// after that time.
// shortcut: a new header that would shadow a recorded one earlier on the include path is not seen, as with make and ninja depfiles; stamp the include directories too when that matters.
function recordedStamp(
  inout cache: SourceCache,
  in dependencies: String,
  in moduleName: String,
  in adapterProgram: String,
  in since: String
): String {
  const producer = producerStamp(inout cache, moduleName, adapterProgram, since);
  if (producer.byteLength == 0) return "";
  let output = TextBuffer();
  output.append(producer);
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

// The machine-wide contract cache: `$Z_CACHE_DIR/foreign`, else
// `~/Library/Caches/z/foreign` on macOS and `$XDG_CACHE_HOME/z/foreign` or
// `~/.cache/z/foreign` elsewhere. "" when `Z_CACHE_DIR` is `off`, no home is
// set, or on Windows, where no input can be stamped.
function machineCacheDirectory(): String {
  const host = compilerHostPlatform();
  if (host == "windows") return "";
  const configured = compilerEnvironment(6);
  if (configured == "off") return "";
  if (configured.byteLength > 0) return normalizedModulePath(`${configured}/foreign`);
  if (host != "macos") {
    const xdg = compilerEnvironment(5);
    if (isAbsolutePath(xdg)) return normalizedModulePath(`${xdg}/z/foreign`);
  }
  const home = compilerEnvironment(4);
  if (!isAbsolutePath(home)) return "";
  if (host == "macos") return normalizedModulePath(`${home}/Library/Caches/z/foreign`);
  return normalizedModulePath(`${home}/.cache/z/foreign`);
}

function isWithin(in path: String, in directory: String): boolean {
  return (
    path.byteLength > directory.byteLength
    && isPathSlash(path.byteAt(directory.byteLength))
    && path.copyBytes(0, directory.byteLength) == directory
  );
}

// NUL, which no path, definition, or header name holds, ends each part.
function appendKeyField(inout key: TextBuffer, in label: String, in value: String): void {
  key.append(label);
  key.appendAscii(0);
  key.append(value);
  key.appendAscii(0);
}

// An import's machine-wide entry, named by the SHA-256 of what cacheIdentity
// covers less the project directory, the module path and the `.zd`'s path,
// plus what its stamp starts with. The artifact does not depend on where the
// `.zd` is, only on its text. "" when the header is the project's or the
// module directory's own, or the adapter cannot be stamped.
function machineEntryPath(
  inout cache: SourceCache,
  in root: String,
  in modulePath: String,
  in moduleName: String,
  in header: String,
  in contractPath: String,
  in contractSource: String,
  in adapterProgram: String,
  in config: NativeProjectConfig
): String {
  // Where the header itself is found, unless only Clang's own search finds it.
  let resolved = resolvedForeignHeader(modulePath, header, config);
  if (!fs.exists(resolved)) resolved = "";
  const moduleDirectory = directoryName(modulePath);
  if (isWithin(resolved, config.directory) || isWithin(resolved, moduleDirectory)) return "";
  const producer = producerStamp(inout cache, moduleName, adapterProgram, "");
  if (producer.byteLength == 0) return "";
  let key = TextBuffer();
  appendKeyField(inout key, "zfdcl-machine-v1", header);
  appendKeyField(inout key, "resolved", resolved);
  if (contractPath.byteLength > 0) appendKeyField(inout key, "contract", contractSource);
  for (const includeDirectory of config.includeDirectories) {
    appendKeyField(inout key, "include", includeDirectory);
  }
  for (const define of config.defines) {
    appendKeyField(inout key, "define", define);
  }
  match (in config.platform) {
    some(platform) => appendKeyField(inout key, "platform", platform);
    none => {}
  }
  match (in config.minimumVersion) {
    some(version) => appendKeyField(inout key, "minimum", version);
    none => {}
  }
  const architecture = compilerHostArchitecture();
  appendKeyField(inout key, "architecture", architecture);
  key.append(producer);
  const keyText = key.finish();
  const bytes = stringBytes(keyText);
  return `${root}/${sha256(bytes)}`;
}

// The paths an adapter recorded, each ended by NUL.
function recordedPaths(in dependencies: String): Array<String> {
  let paths = Array<String>();
  let start: usize = 0;
  let index: usize = 0;
  while (index < dependencies.byteLength) {
    if (dependencies.byteAt(index) == 0) {
      if (index > start) paths.push(dependencies.copyBytes(start, index));
      start = index + 1;
    }
    index = index + 1;
  }
  return paths;
}

function hasFrameworkSuffix(in component: String): boolean {
  const suffix = ".framework";
  return (
    component.byteLength > suffix.byteLength
    && component.copyBytes(component.byteLength - suffix.byteLength, component.byteLength) == suffix
  );
}

// Whether `directory`, which the adapter searches before any other, holds a
// file an include of the recorded input `path` would find first:
// `sys/types.h` for `/usr/include/sys/types.h`, or `Foundation/NSString.h`
// for `.../Foundation.framework/Headers/NSString.h`. Another project's entry
// was made without that file.
function shadowsInput(inout cache: SourceCache, in directory: String, in path: String): boolean {
  let index: usize = 0;
  while (index < path.byteLength) {
    if (!isPathSlash(path.byteAt(index))) {
      index = index + 1;
      continue;
    }
    let end = index + 1;
    while (end < path.byteLength && !isPathSlash(path.byteAt(end))) {
      end = end + 1;
    }
    // Each spelling from here starts with this component, which is stamped
    // once a load however many inputs share it.
    const component = path.copyBytes(index + 1, end);
    if (
      fileStamp(inout cache, `${directory}/${component}`).byteLength > 0
      && fs.exists(`${directory}/${path.copyBytes(index + 1, path.byteLength)}`)
    ) return true;
    if (end < path.byteLength && hasFrameworkSuffix(component)) {
      let headersEnd = end + 1;
      while (headersEnd < path.byteLength && !isPathSlash(path.byteAt(headersEnd))) {
        headersEnd = headersEnd + 1;
      }
      const headers = path.copyBytes(end + 1, headersEnd);
      const name = component.copyBytes(0, component.byteLength - 10);
      if (
        headersEnd < path.byteLength
        && (headers == "Headers" || headers == "PrivateHeaders")
        && fileStamp(inout cache, `${directory}/${name}`).byteLength > 0
        && fs.exists(`${directory}/${name}/${path.copyBytes(headersEnd + 1, path.byteLength)}`)
      ) return true;
    }
    index = end;
  }
  return false;
}

function removeStaged(in staged: String): void {
  compilerRemoveFile(`${staged}/contract.zfdcl.deps`);
  compilerRemoveFile(`${staged}/contract.zfdcl.meta`);
  compilerRemoveFile(`${staged}/contract.zfdcl`);
  compilerRemoveFile(`${staged}/contract.zfdcl.stamp`);
  compilerRemoveFile(staged);
}

// Removes a directory of the machine cache under another name, so no run
// finds an entry with only some of its files.
function removeMachineEntry(in root: String, in entry: String): void {
  const aside = compilerTemporaryDirectory(`${root}/.stale-`);
  if (aside.byteLength == 0) return;
  const moved = attempt fs.replace(entry, aside);
  match (moved) {
    success => {}
    failure(_) => {}
  }
  removeStaged(aside);
}

function writeStaged(
  in staged: String,
  in dependencies: String,
  in declarations: String,
  in metadata: String,
  in stamp: String
): void throws String {
  try fs.writeText(`${staged}/contract.zfdcl.deps`, dependencies);
  try fs.writeText(`${staged}/contract.zfdcl.meta`, metadata);
  try fs.writeText(`${staged}/contract.zfdcl`, declarations);
  try fs.writeText(`${staged}/contract.zfdcl.stamp`, stamp);
}

// A new directory in `directory` holding an artifact's files as
// `contract.zfdcl` and its `.deps`, `.meta` and `.stamp`.
function stageArtifact(
  in directory: String,
  in dependencies: String,
  in declarations: String,
  in metadata: String,
  in stamp: String
): String throws String {
  try fs.createDirectories(directory);
  const staged = compilerTemporaryDirectory(`${directory}/.staged-`);
  if (staged.byteLength == 0) throw `could not create a directory in "${directory}"`;
  const written = attempt writeStaged(staged, dependencies, declarations, metadata, stamp);
  match (written) {
    success => {}
    failure(message) => {
      removeStaged(staged);
      throw message;
    }
  }
  return staged;
}

function installStaged(in staged: String, in artifactPath: String): void throws String {
  try fs.replace(`${staged}/contract.zfdcl.deps`, `${artifactPath}.deps`);
  try fs.replace(`${staged}/contract.zfdcl.meta`, `${artifactPath}.meta`);
  try fs.replace(`${staged}/contract.zfdcl`, artifactPath);
  // Until the stamp is in place, the artifact is not current.
  try fs.replace(`${staged}/contract.zfdcl.stamp`, `${artifactPath}.stamp`);
}

// Whether the `.zd` on disk, which the adapter reads, still has the text a
// machine key holds; true when there is none.
function contractUnchanged(in contractPath: String, in contractSource: String): boolean {
  if (contractPath.byteLength == 0) return true;
  const current = attempt fs.readText(contractPath);
  return match (current) {
    success(text) => text == contractSource;
    failure(_) => false;
  };
}

// Copies the machine artifact `shared`, whose stamp is `stamp`, into the
// project's artifact and answers the project's stamp, or "" when the
// importing module's directory shadows one of its inputs or the `.zd`
// changed.
function copyMachineEntry(
  inout cache: SourceCache,
  in shared: String,
  in artifactPath: String,
  in stamp: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in adapterProgram: String,
  in moduleDirectory: String
): String throws String {
  const dependencies = try fs.readText(`${shared}.deps`);
  const paths = recordedPaths(dependencies);
  for (const path of paths) {
    if (shadowsInput(inout cache, moduleDirectory, path)) return "";
  }
  const declarations = try fs.readText(shared);
  const metadata = try fs.readText(`${shared}.meta`);
  // A stale entry is replaced whole, so a stamp that still matches means
  // every file read came from an entry for these inputs.
  const stored = try fs.readText(`${shared}.stamp`);
  if (stored != stamp) return "";
  // The project's artifact depends on its own `.zd` as well.
  let recorded = TextBuffer();
  recorded.append(dependencies);
  if (contractPath.byteLength > 0) {
    recorded.append(contractPath);
    recorded.appendAscii(0);
  }
  const projectDependencies = recorded.finish();
  const projectStamp = recordedStamp(inout cache, projectDependencies, moduleName, adapterProgram, "");
  // Stamped after the key read it, a `.zd` with other text now would be
  // recorded in a state the artifact does not reflect.
  if (projectStamp.byteLength == 0 || !contractUnchanged(contractPath, contractSource)) return "";
  const projectForeign = directoryName(artifactPath);
  const staged = try stageArtifact(projectForeign, projectDependencies, declarations, metadata, projectStamp);
  const installed = attempt installStaged(staged, artifactPath);
  removeStaged(staged);
  match (installed) {
    success => {}
    failure(message) => throw message;
  }
  return projectStamp;
}

// Makes the import's current machine entry its project artifact, so later
// runs need only the project, and answers the project's stamp, or "" when
// there is none it can use.
function reuseMachineEntry(
  inout cache: SourceCache,
  in entry: String,
  in artifactPath: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in adapterProgram: String,
  in moduleDirectory: String
): String {
  const shared = `${entry}/contract.zfdcl`;
  const stamp = dependencyStamp(inout cache, shared, moduleName, adapterProgram, "");
  if (!artifactIsCurrent(shared, stamp)) return "";
  const copied = attempt copyMachineEntry(
    inout cache,
    shared,
    artifactPath,
    stamp,
    contractPath,
    contractSource,
    moduleName,
    adapterProgram,
    moduleDirectory
  );
  return match (copied) {
    success(projectStamp) => projectStamp;
    failure(_) => "";
  };
}

// Shares a project artifact through the machine cache when the adapter read
// nothing in the project or the importing module's directory, which the
// entry's key does not name, but its `.zd`, whose text the key holds. The
// entry records the other inputs, stamped since the adapter `started`, and is
// staged whole, then renamed into place: one another run put there first
// stays while it is current, and a stale one makes way.
function publishMachineEntry(
  inout cache: SourceCache,
  in entry: String,
  in artifactPath: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in adapterProgram: String,
  in started: String,
  in projectDirectory: String,
  in moduleDirectory: String
): void throws String {
  const recorded = try fs.readText(`${artifactPath}.deps`);
  const paths = recordedPaths(recorded);
  let shared = TextBuffer();
  for (const path of paths) {
    if (path == contractPath) continue;
    if (isWithin(path, projectDirectory) || isWithin(path, moduleDirectory)) return;
    shared.append(path);
    shared.appendAscii(0);
  }
  const dependencies = shared.finish();
  const stamp = recordedStamp(inout cache, dependencies, moduleName, adapterProgram, started);
  // The adapter read the `.zd` on disk, which the key must hold.
  if (stamp.byteLength == 0 || !contractUnchanged(contractPath, contractSource)) return;
  const declarations = try fs.readText(artifactPath);
  const metadata = try fs.readText(`${artifactPath}.meta`);
  const root = directoryName(entry);
  const staged = try stageArtifact(root, dependencies, declarations, metadata, stamp);
  const published = attempt fs.replace(staged, entry);
  match (published) {
    success => return;
    failure(_) => {}
  }
  if (!artifactIsCurrent(`${entry}/contract.zfdcl`, stamp)) {
    removeMachineEntry(root, entry);
    const replaced = attempt fs.replace(staged, entry);
    match (replaced) {
      success => return;
      failure(_) => {}
    }
  }
  removeStaged(staged);
}

// Whether `name` is `digits` lowercase hexadecimal digits, then `suffix`.
function isHexName(in name: String, digits: usize, in suffix: String): boolean {
  if (name.byteLength != digits + suffix.byteLength || !name.endsWith(suffix)) return false;
  let index: usize = 0;
  while (index < digits) {
    const byte = name.byteAt(index);
    if (!((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))) return false;
    index = index + 1;
  }
  return true;
}

// Whether `name` is one compilerTemporaryDirectory makes in the machine cache.
function isTemporaryName(in name: String): boolean {
  return (
    (name.startsWith(".staged-") && name.byteLength == 14)
    || (name.startsWith(".stale-") && name.byteLength == 13)
  );
}

function listedNames(in directory: String): Array<String> {
  const listed = attempt fs.list(directory);
  return match (listed) {
    success(names) => names;
    failure(_) => Array<String>();
  };
}

// Whether a directory holds nothing but files stageArtifact writes.
function holdsOnlyArtifact(in directory: String): boolean {
  const listed = attempt fs.list(directory);
  const names = match (listed) {
    success(found) => found;
    failure(_) => return false;
  };
  for (const name of names) {
    if (
      name != "contract.zfdcl"
      && name != "contract.zfdcl.deps"
      && name != "contract.zfdcl.meta"
      && name != "contract.zfdcl.stamp"
    ) return false;
  }
  return true;
}

// The `clang` a stamp's toolchain line ends with, as a stamp and a path or
// "none", or "" when the line has none.
function recordedClang(in line: String): String {
  let end = line.byteLength;
  let index = line.byteLength;
  while (index > 0) {
    index = index - 1;
    if (line.byteAt(index) != 9) continue;
    const field = line.copyBytes(index + 1, end);
    if (field.startsWith("clang=")) return field.copyBytes(6, field.byteLength);
    if (!field.startsWith("xcode-select=")) return "";
    end = index;
  }
  return "";
}

// Where the path starts in "<file stamp> <absolute path>", or 0 when `line`
// is something else.
function stampedPathStart(in line: String): usize {
  let spaces: usize = 0;
  let index: usize = 0;
  while (index < line.byteLength && spaces < 3) {
    const byte = line.byteAt(index);
    if (byte == 32) {
      spaces = spaces + 1;
    } else if ((byte < 48 || byte > 57) && (byte != 45 || index != 0)) {
      return 0;
    }
    index = index + 1;
  }
  const path = line.copyBytes(index, line.byteLength);
  return isAbsolutePath(path) ? index : 0;
}

// Whether the artifact stamp at `path` records a file that is gone or has
// another stamp now, so that no run can match it again. A stamp this compiler
// cannot parse may be another version's, and is not stale. Neither is one
// only `xcode-select` sets apart: the user can select that directory again.
function stampIsStale(inout cache: SourceCache, in path: String): boolean {
  const stored = attempt fs.readText(path);
  const stamp = match (stored) {
    success(text) => text;
    failure(_) => return false;
  };
  if (!stamp.startsWith("zfdcl-stamp-v1 ")) return false;
  let number: usize = 0;
  let start: usize = 0;
  let index: usize = 0;
  while (index < stamp.byteLength) {
    if (stamp.byteAt(index) != 10) {
      index = index + 1;
      continue;
    }
    // The lines producerStamp writes, then one for each recorded input.
    let line = stamp.copyBytes(start, index);
    if (number == 1) line = recordedClang(line);
    const namesFile = number > 2 || (number == 1 && line != "none") || (number == 2 && !line.startsWith("bare "));
    if (namesFile) {
      const pathStart = stampedPathStart(line);
      if (pathStart == 0) return false;
      const recorded = line.copyBytes(0, pathStart - 1);
      const input = line.copyBytes(pathStart, line.byteLength);
      // The file may have changed since this load stamped it, and another run
      // recorded its new stamp, so look again before calling this one stale.
      if (fileStamp(inout cache, input) != recorded && compilerFileStamp(input) != recorded) return true;
    }
    number = number + 1;
    index = index + 1;
    start = index;
  }
  return false;
}

// Whether a cache directory was last evicted from over a day ago. Marks it
// first, so other runs leave it alone meanwhile, and answers false when it
// cannot, so that a cache nobody can write to is not read on every run.
function claimEviction(in directory: String): boolean {
  if (!fs.isDirectory(directory)) return false;
  const marker = `${directory}/.evicted`;
  if (fs.exists(marker) && !compilerFileOlderThan(marker, 24)) return false;
  const written = attempt writeMarker(marker);
  return match (written) {
    success => true;
    failure(_) => false;
  };
}

// Removes the machine entries no run can match again, and what interrupted
// runs left behind.
function evictMachineCache(inout cache: SourceCache, in root: String): void {
  if (!claimEviction(root)) return;
  const names = listedNames(root);
  for (const name of names) {
    const path = `${root}/${name}`;
    const evictable = isTemporaryName(name)
      ? compilerFileOlderThan(path, 1)
      : isHexName(name, 64, "") && stampIsStale(inout cache, `${path}/contract.zfdcl.stamp`);
    if (evictable && holdsOnlyArtifact(path)) removeMachineEntry(root, path);
  }
}

// Removes the project artifacts that have no stamp or one no run can match
// again, then the adapter's `shared` copies no artifact left names.
function evictProjectCache(inout cache: SourceCache, in directory: String): void {
  if (!claimEviction(directory)) return;
  // Windows stamps nothing, so no artifact there can be told to be stale.
  const stamped = compilerHostPlatform() != "windows";
  let sharedNames = Set<String>();
  const names = listedNames(directory);
  for (const name of names) {
    // The adapter writes `.deps` first, so an unfinished artifact has one, and
    // it sorts before the `.meta` read below.
    if (stamped && isHexName(name, 16, ".zfdcl.deps")) {
      const artifactPath = `${directory}/${name.copyBytes(0, 22)}`;
      const stamp = `${artifactPath}.stamp`;
      const started = `${artifactPath}.started`;
      if (
        (!fs.exists(stamp) || stampIsStale(inout cache, stamp))
        // Another run may be producing it, and stamps it last.
        && compilerFileOlderThan(`${artifactPath}.deps`, 1)
        && (!fs.exists(started) || compilerFileOlderThan(started, 1))
      ) {
        // Without its stamp, the artifact is not current; without its
        // metadata, the adapter writes it again.
        compilerRemoveFile(stamp);
        compilerRemoveFile(`${artifactPath}.meta`);
        compilerRemoveFile(artifactPath);
        compilerRemoveFile(`${artifactPath}.stamp.pending`);
        compilerRemoveFile(started);
        compilerRemoveFile(`${artifactPath}.deps`);
      }
    } else if (isHexName(name, 16, ".zfdcl.meta")) {
      const metadata = attempt fs.readText(`${directory}/${name}`);
      match (metadata) {
        success(key) => {
          if (isHexName(key, 64, "\n")) sharedNames.add(`${key.copyBytes(0, 64)}.json`);
        }
        failure(_) => {}
      }
    }
  }
  const shared = `${directory}/shared`;
  const copies = listedNames(shared);
  for (const name of copies) {
    if (!isHexName(name, 64, ".json") || sharedNames.has(name)) continue;
    // The adapter reads a missing copy as a miss.
    const deleted = attempt fs.delete(`${shared}/${name}`);
    match (deleted) {
      success(_) => {}
      failure(_) => {}
    }
  }
}

// Evicts from the project's and the machine-wide cache, at most once a day
// each, after a load that ran the adapter. What cannot be removed stays.
export function evictForeignCaches(inout cache: SourceCache): void {
  if (cache.adapterProject.byteLength == 0) return;
  const directory = normalizedModulePath(`${cache.adapterProject}/.z-cache/foreign`);
  evictProjectCache(inout cache, directory);
  const machineRoot = machineCacheDirectory();
  if (machineRoot.byteLength > 0) evictMachineCache(inout cache, machineRoot);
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
  let current = artifactIsCurrent(artifactPath, stamp);
  // The import may come from, and go to, the machine-wide cache.
  const moduleDirectory = directoryName(modulePath);
  let entry = "";
  if (!current) {
    const machineRoot = machineCacheDirectory();
    if (machineRoot.byteLength > 0) {
      entry = machineEntryPath(
        inout cache,
        machineRoot,
        modulePath,
        moduleName,
        header,
        contractPath,
        contractSource,
        adapterProgram,
        config
      );
    }
    if (entry.byteLength > 0) {
      stamp = reuseMachineEntry(
        inout cache,
        entry,
        artifactPath,
        contractPath,
        contractSource,
        moduleName,
        adapterProgram,
        moduleDirectory
      );
      current = stamp.byteLength > 0;
    }
  }
  if (!current) {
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
      success => {
        cache.adapterProject = copy config.directory;
      }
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
    if (entry.byteLength > 0 && stamp.byteLength > 0) {
      const published = attempt publishMachineEntry(
        inout cache,
        entry,
        artifactPath,
        contractPath,
        contractSource,
        moduleName,
        adapterProgram,
        started,
        config.directory,
        moduleDirectory
      );
      match (published) {
        success => {}
        // An unpublished entry only means another project runs the adapter.
        failure(_) => {}
      }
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

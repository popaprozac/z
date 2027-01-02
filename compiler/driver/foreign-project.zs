import fs from "std/fs";
import process from "std/process";
import { Map, Set } from "std/collections";
import { TextBuffer } from "std/text";
import {
  decodeRawForeignDeclarations,
  RawForeignModuleDeclarations,
} from "../frontend/foreign-declaration-protocol.zs";
import {
  ContractPlace,
  normalizeForeignContractsAt,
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
  ForeignTypeSignatures,
  NativeForeignModuleContract,
} from "../frontend/semantic-foreign.zs";
import { ModuleSource } from "../frontend/semantic-model.zs";
import { HeaderLanguage, headerLanguage, readClangHeader } from "./c-reader.zs";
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
// from and the dependency stamp its artifact had ("" when none was taken), and
// the name its module gives the header.
export struct CachedContract {
  identity: String;
  stamp: String;
  moduleName: String;
  contract: NativeForeignModuleContract;
}

// What a header itself declares, under the identity and stamp it was read with.
export struct CachedHeader {
  identity: String;
  stamp: String;
  declarations: RawForeignModuleDeclarations;
}

// A module's parse and the input it was parsed from.
export struct CachedParse {
  input: ModuleSource;
  module: ParsedModule;
}

// What a long-lived checker (`z lsp`) keeps between checks: unsaved editor
// text, the contract of each header import, the signatures made from it and,
// with `keepsParses`, the parse of each module. Contracts and parses are
// reused while their inputs are unchanged. `fileStamps` holds each foreign
// dependency's stamp for one load, at its path's index, so header imports that
// share system headers stat them once; `toolchainStamp` is taken once per load
// as well.
// `sdkDirectory` is the macOS SDK's, once a load needed it. `headerProject`
// is the project a load read a header for, else "", and `unsharedEntries` the
// machine entries it could not publish.
export struct SourceCache {
  overlay: Array<OverlayText> = Array<OverlayText>();
  foreignContracts: Array<CachedContract> = Array<CachedContract>();
  foreignSignatures: Array<ForeignTypeSignatures> = Array<ForeignTypeSignatures>();
  keepsParses: boolean = false;
  parseIndices: Map<String, usize> = Map<String, usize>();
  parses: Array<CachedParse> = Array<CachedParse>();
  fileStampIndices: Map<String, usize> = Map<String, usize>();
  fileStamps: Array<String> = Array<String>();
  toolchainStamp: String = "";
  sdkDirectory: String = "";
  headerProject: String = "";
  unsharedEntries: Set<String> = Set<String>();
  // The header of the contract being completed.
  header: Option<CachedHeader> = Option<CachedHeader>.none;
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

// What another import of the same contents was read as, so that files which
// import a header share it, whichever check read it first.
function contractsOfContents(in cache: SourceCache, in key: String, in moduleName: String): Option<NativeForeignContractSet> {
  for (const entry of cache.foreignContracts) {
    if (entry.contract.cacheKey == key && entry.moduleName == moduleName) return Option.some(entry.contract.contracts);
  }
  return Option<NativeForeignContractSet>.none;
}

// Keeps a contract in place of any earlier one of its identity.
function keepContract(
  inout cache: SourceCache,
  in identity: String,
  in stamp: String,
  in moduleName: String,
  in contract: NativeForeignModuleContract
): void {
  const kept = CachedContract({
    identity: copy identity,
    stamp: copy stamp,
    moduleName: copy moduleName,
    contract: copy contract,
  });
  let index: usize = 0;
  while (index < cache.foreignContracts.length) {
    if (cache.foreignContracts[index].identity == identity) {
      cache.foreignContracts[index] = kept;
      return;
    }
    index = index + 1;
  }
  cache.foreignContracts.push(kept);
}

// Keeps only the headers in `used`, those of the projects a long-lived checker
// holds: each edit of a `.zd` makes another contract of its whole header.
export function keepUsedHeaders(inout cache: SourceCache, in used: Array<NativeForeignContractSet>): void {
  let contracts = Array<CachedContract>();
  for (const entry of cache.foreignContracts) {
    if (listsContracts(used, entry.contract.contracts)) contracts.push(copy entry);
  }
  cache.foreignContracts = contracts;
  let signatures = Array<ForeignTypeSignatures>();
  for (const entry of cache.foreignSignatures) {
    if (listsContracts(used, entry.contracts)) signatures.push(entry);
  }
  cache.foreignSignatures = signatures;
}

function listsContracts(in list: Array<NativeForeignContractSet>, in contracts: NativeForeignContractSet): boolean {
  for (const listed of list) {
    if (listed == contracts) return true;
  }
  return false;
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

// This compiler, which reads the headers itself.
function compilerProgram(): String {
  return match (attempt process.executablePath()) {
    success(path) => path;
    failure(_) => "z";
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

// Files may change between loads; each load stamps them afresh.
export function forgetStamps(inout cache: SourceCache): void {
  cache.fileStampIndices = Map<String, usize>();
  cache.fileStamps = Array<String>();
  cache.toolchainStamp = "";
  cache.sdkDirectory = "";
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

// What selects the Clang a header read runs, and so its predefined macros and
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

// How the import, the toolchain and this compiler look now: what every stamp
// starts with, or "" when the compiler cannot be stamped or, with `since`, was
// modified at or after that time or replaced since this load stamped it. A
// machine entry's stamp has the `compilerHash`, so the same compiler built
// again or installed elsewhere matches it; a project's own artifact, which
// needs no machine cache, has its file stamp, and an empty hash.
function producerStamp(
  inout cache: SourceCache,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in since: String
): String {
  let output = TextBuffer();
  // The declaration stream qualifies names with the import's module name.
  output.append(`zfdcl-stamp-v2 ${moduleName}\n`);
  output.append(toolchainLine(inout cache));
  if (isAbsolutePath(compilerPath)) {
    const compilerStamp = fileStamp(inout cache, compilerPath);
    if (compilerStamp.byteLength == 0) return "";
    if (
      since.byteLength > 0
      && (modifiedSince(compilerStamp, since) || compilerFileStamp(compilerPath) != compilerStamp)
    ) return "";
    if (compilerHash.byteLength > 0) {
      // The word earlier compilers wrote, so that their entries still match.
      output.append(`adapter ${compilerHash}\n`);
    } else {
      output.append(`${compilerStamp} ${compilerPath}\n`);
    }
  } else {
    // A bare name is whichever compiler PATH, in the toolchain line, finds.
    output.append(`bare ${compilerPath}\n`);
  }
  return output.finish();
}

// The stamp of an artifact from the inputs recorded in `<artifact>.deps`.
function dependencyStamp(
  inout cache: SourceCache,
  in artifactPath: String,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in since: String
): String {
  const recorded = attempt fs.readText(`${artifactPath}.deps`);
  const dependencies = match (recorded) {
    success(text) => text;
    failure(_) => return "";
  };
  return recordedStamp(inout cache, dependencies, moduleName, compilerPath, compilerHash, since);
}

// The producer stamp followed by how every recorded input looks now, or ""
// when any of them cannot be stamped or, with `since`, was modified at or
// after that time.
// shortcut: a new header that would shadow a recorded one earlier on the include path is not seen, as with make and ninja depfiles; stamp the include directories too when that matters.
function recordedStamp(
  inout cache: SourceCache,
  in dependencies: String,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in since: String
): String {
  const producer = producerStamp(inout cache, moduleName, compilerPath, compilerHash, since);
  if (producer.byteLength == 0) return "";
  // The compiler records itself, maybe under another spelling of its path; a
  // stamp that has its hash leaves out its file stamp.
  const compilerStamp = compilerHash.byteLength > 0 ? fileStamp(inout cache, compilerPath) : "";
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
      if (stamp != compilerStamp) output.append(`${stamp} ${path}\n`);
    }
    start = index + 1;
    index = index + 1;
  }
  // Every path ends with NUL.
  if (start != dependencies.byteLength) return "";
  return output.finish();
}

// Whether the stamp the driver wrote for this artifact is still `stamp`.
function stampIsCurrent(in artifactPath: String, in stamp: String): boolean {
  if (stamp.byteLength == 0) return false;
  const stored = attempt fs.readText(`${artifactPath}.stamp`);
  return match (stored) {
    success(text) => text == stamp;
    failure(_) => false;
  };
}

// Whether the rest of this artifact's files exist as well.
function artifactIsCurrent(in artifactPath: String, in stamp: String): boolean {
  return fs.exists(artifactPath) && fs.exists(`${artifactPath}.meta`) && stampIsCurrent(artifactPath, stamp);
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

// The SHA-256 of a compiler's bytes, or "" for a bare name or one that
// changed while it was read. `<SHA-256 of its path>.adapter` in the machine
// cache keeps it with the compiler's file stamp, so only a compiler new to
// that path is read; it also tells eviction which compilers are installed.
// "" as well when it cannot be kept, which would mean reading it every time.
function compilerContentHash(inout cache: SourceCache, in root: String, in compilerPath: String): String {
  if (!isAbsolutePath(compilerPath)) return "";
  const stamp = fileStamp(inout cache, compilerPath);
  if (stamp.byteLength == 0) return "";
  const path = compilerRecordPath(root, compilerPath);
  const rest = ` ${stamp} ${compilerPath}\n`;
  const recorded = storedText(path);
  if (isHexName(recorded, 64, rest)) return recorded.copyBytes(0, 64);
  const read = attempt fs.readBytes(compilerPath);
  const bytes = match (read) {
    success(contents) => contents;
    failure(_) => return "";
  };
  const hash = sha256(bytes);
  if (compilerFileStamp(compilerPath) != stamp) return "";
  const kept = attempt keepCompilerRecord(root, path, `${hash}${rest}`);
  match (kept) {
    success => {}
    failure(_) => return "";
  }
  return hash;
}

function compilerRecordPath(in root: String, in compilerPath: String): String {
  const bytes = stringBytes(compilerPath);
  return `${root}/${sha256(bytes)}.adapter`;
}

function keepCompilerRecord(in root: String, in path: String, in text: String): void throws String {
  try fs.createDirectories(root);
  try fs.writeText(path, text);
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
// module directory's own, or the compiler cannot be hashed.
function machineEntryPath(
  inout cache: SourceCache,
  in root: String,
  in modulePath: String,
  in moduleName: String,
  in header: String,
  in contractPath: String,
  in contractSource: String,
  in compilerPath: String,
  in compilerHash: String,
  in config: NativeProjectConfig
): String {
  if (compilerHash.byteLength == 0 && isAbsolutePath(compilerPath)) return "";
  // Where the header itself is found, unless only Clang's own search finds it.
  let resolved = resolvedForeignHeader(modulePath, header, config);
  if (!fs.exists(resolved)) resolved = "";
  const moduleDirectory = directoryName(modulePath);
  if (isWithin(resolved, config.directory) || isWithin(resolved, moduleDirectory)) return "";
  const producer = producerStamp(inout cache, moduleName, compilerPath, compilerHash, "");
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

// The paths a header read recorded, each ended by NUL.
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

// Whether `directory`, which Clang searches before any other, holds a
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

// A new directory in a cache, where this run writes an artifact's files as
// `contract.zfdcl` and its `.deps` and so on, or "" when it cannot make one.
function stagedDirectory(in root: String): String {
  const created = attempt fs.createDirectories(root);
  return match (created) {
    success => compilerTemporaryDirectory(`${root}/.staged-`);
    failure(_) => "";
  };
}

function removeStaged(in staged: String): void {
  const removed = attempt fs.deleteTree(staged);
  match (removed) {
    success(_) => {}
    // Eviction removes what is left once it is an hour old.
    failure(_) => {}
  }
}

// Removes a directory of a cache that holds only an artifact, under another
// name, so no run finds an entry with only some of its files.
function removeMachineEntry(in root: String, in entry: String): void {
  if (!holdsOnlyArtifact(entry)) return;
  const aside = compilerTemporaryDirectory(`${root}/.stale-`);
  if (aside.byteLength == 0) return;
  const moved = attempt fs.replace(entry, aside);
  match (moved) {
    success => {}
    failure(_) => {}
  }
  removeStaged(aside);
}

// Whether the `.zd` on disk, which a header read uses, still has the text a
// machine key holds; true when there is none.
function contractUnchanged(in contractPath: String, in contractSource: String): boolean {
  if (contractPath.byteLength == 0) return true;
  const current = attempt fs.readText(contractPath);
  return match (current) {
    success(text) => text == contractSource;
    failure(_) => false;
  };
}

// The line a project's stamp of a machine entry ends with, for the `.zd` the
// entry leaves out, or "" when the import has none.
function contractLine(inout cache: SourceCache, in contractPath: String): String {
  if (contractPath.byteLength == 0) return "";
  return `${fileStamp(inout cache, contractPath)} ${contractPath}\n`;
}

// The machine entry in `root` a project artifact is read from, or "" when the
// project has a copy of its own or nothing.
function recordedEntry(in root: String, in artifactPath: String): String {
  const recorded = attempt fs.readText(`${artifactPath}.entry`);
  return match (recorded) {
    success(name) => isHexName(name, 64, "\n") ? `${root}/${name.copyBytes(0, 64)}` : "";
    failure(_) => "";
  };
}

// Puts `texts` in place, in order, as the project artifact's files with
// `suffixes`. Each is written whole in a directory of this run's own first:
// another run may be writing the same ones.
function installFiles(in artifactPath: String, in suffixes: Array<String>, in texts: Array<String>): void throws String {
  const projectForeign = directoryName(artifactPath);
  const staged = stagedDirectory(projectForeign);
  if (staged.byteLength == 0) throw `could not create a directory in "${projectForeign}"`;
  const installed = attempt installFrom(staged, artifactPath, suffixes, texts);
  removeStaged(staged);
  match (installed) {
    success => {}
    failure(message) => throw message;
  }
}

function installFrom(
  in staged: String,
  in artifactPath: String,
  in suffixes: Array<String>,
  in texts: Array<String>
): void throws String {
  let index: usize = 0;
  while (index < texts.length) {
    try fs.writeText(`${staged}/contract.zfdcl${suffixes[index]}`, texts[index]);
    index = index + 1;
  }
  index = 0;
  while (index < texts.length) {
    try fs.replace(`${staged}/contract.zfdcl${suffixes[index]}`, `${artifactPath}${suffixes[index]}`);
    index = index + 1;
  }
}

// Makes the project read `entry`, whose stamp is `stamp` and inputs `shared`,
// in place: the project keeps the entry's name, its inputs with the compiler
// and the `.zd`, which the build cache reads, and their stamp, which it
// answers.
function recordMachineEntry(
  inout cache: SourceCache,
  in entry: String,
  in stamp: String,
  in shared: String,
  in artifactPath: String,
  in contractPath: String,
  in compilerPath: String,
  in compilerHash: String
): String throws String {
  let dependencies = TextBuffer();
  dependencies.append(shared);
  if (compilerHash.byteLength > 0) {
    dependencies.append(compilerPath);
    dependencies.appendAscii(0);
  }
  if (contractPath.byteLength > 0) {
    dependencies.append(contractPath);
    dependencies.appendAscii(0);
  }
  const projectStamp = `${stamp}${contractLine(inout cache, contractPath)}`;
  const name = entry.copyBytes(directoryName(entry).byteLength + 1, entry.byteLength);
  // A copy from before the project read the entry.
  compilerRemoveFile(`${artifactPath}.meta`);
  compilerRemoveFile(artifactPath);
  // Until the stamp is in place, the artifact is not current.
  const suffixes = Array<String>(".deps", ".entry", ".stamp");
  const texts = Array<String>(dependencies.finish(), `${name}\n`, copy projectStamp);
  try installFiles(artifactPath, suffixes, texts);
  return projectStamp;
}

// Makes the import's current machine entry its project artifact and answers
// the project's stamp, or "" when there is none, the importing module's
// directory shadows one of its inputs or the `.zd` changed.
function reuseMachineEntry(
  inout cache: SourceCache,
  in entry: String,
  in artifactPath: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in moduleDirectory: String
): String {
  const shared = `${entry}/contract.zfdcl`;
  const stamp = dependencyStamp(inout cache, shared, moduleName, compilerPath, compilerHash, "");
  if (!artifactIsCurrent(shared, stamp)) return "";
  const read = attempt fs.readText(`${shared}.deps`);
  const dependencies = match (read) {
    success(text) => text;
    failure(_) => return "";
  };
  const paths = recordedPaths(dependencies);
  for (const path of paths) {
    if (shadowsInput(inout cache, moduleDirectory, path)) return "";
  }
  // Stamped after the key read it, a `.zd` with other text now would be
  // recorded in a state the artifact does not reflect.
  if (contractPath.byteLength > 0 && fileStamp(inout cache, contractPath).byteLength == 0) return "";
  if (!contractUnchanged(contractPath, contractSource)) return "";
  const recorded = attempt recordMachineEntry(
    inout cache,
    entry,
    stamp,
    dependencies,
    artifactPath,
    contractPath,
    compilerPath,
    compilerHash
  );
  return match (recorded) {
    success(projectStamp) => projectStamp;
    failure(_) => "";
  };
}

// Publishes the artifact in `staged`, which `recorded` the inputs it was
// read from, as `entry` and answers the project's stamp of it, or "" when one of
// them, other than the `.zd`, whose text the entry's key holds, is in the
// project or the importing module's directory, which the key does not name.
// The entry records the others, stamped since the read `started`, and is
// renamed into place whole: one another run put there first stays while it is
// current, and a stale one makes way.
function publishMachineEntry(
  inout cache: SourceCache,
  in entry: String,
  in staged: String,
  in recorded: String,
  in artifactPath: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in started: String,
  in projectDirectory: String,
  in moduleDirectory: String
): String throws String {
  const output = `${staged}/contract.zfdcl`;
  const paths = recordedPaths(recorded);
  const compilerStamp = compilerHash.byteLength > 0 ? fileStamp(inout cache, compilerPath) : "";
  let shared = TextBuffer();
  for (const path of paths) {
    const pathStamp = fileStamp(inout cache, path);
    if (pathStamp.byteLength == 0 || modifiedSince(pathStamp, started)) return "";
    if (path == contractPath || pathStamp == compilerStamp) continue;
    if (isWithin(path, projectDirectory) || isWithin(path, moduleDirectory)) return "";
    shared.append(path);
    shared.appendAscii(0);
  }
  const dependencies = shared.finish();
  const stamp = recordedStamp(inout cache, dependencies, moduleName, compilerPath, compilerHash, started);
  const root = directoryName(entry);
  // The read used the `.zd` on disk, which the key must hold.
  if (stamp.byteLength == 0 || !contractUnchanged(contractPath, contractSource)) return "";
  try fs.writeText(`${output}.deps`, dependencies);
  try fs.writeText(`${output}.stamp`, stamp);
  // Runs replacing one stale entry at once may each take away what another
  // just put there, so one lost turn is no failure.
  let published = false;
  let tries: usize = 0;
  while (!published) {
    if (tries == 5) throw `could not replace "${entry}"`;
    const moved = attempt fs.replace(staged, entry);
    match (moved) {
      success => { published = true; }
      failure(_) => { published = artifactIsCurrent(`${entry}/contract.zfdcl`, stamp); }
    }
    if (!published) removeMachineEntry(root, entry);
    tries = tries + 1;
  }
  return try recordMachineEntry(
    inout cache,
    entry,
    stamp,
    dependencies,
    artifactPath,
    contractPath,
    compilerPath,
    compilerHash
  );
}

// Makes the artifact in `staged`, which `recorded` the inputs it was read from
// and the machine cache cannot hold, the project's own.
function keepInProject(in staged: String, in recorded: String, in artifactPath: String): void throws String {
  const output = `${staged}/contract.zfdcl`;
  const metadata = try fs.readText(`${output}.meta`);
  const declarations = try fs.readText(output);
  const suffixes = Array<String>(".deps", ".meta", "");
  const texts = Array<String>(copy recorded, metadata, declarations);
  try installFiles(artifactPath, suffixes, texts);
}

// Publishes the artifact in `staged` and answers the project's stamp of its
// entry, or keeps the artifact in the project and answers "".
function takeStaged(
  inout cache: SourceCache,
  in entry: String,
  in staged: String,
  in artifactPath: String,
  in contractPath: String,
  in contractSource: String,
  in moduleName: String,
  in compilerPath: String,
  in compilerHash: String,
  in started: String,
  in projectDirectory: String,
  in moduleDirectory: String
): String throws String {
  const recorded = try fs.readText(`${staged}/contract.zfdcl.deps`);
  const published = attempt publishMachineEntry(
    inout cache,
    entry,
    staged,
    recorded,
    artifactPath,
    contractPath,
    contractSource,
    moduleName,
    compilerPath,
    compilerHash,
    started,
    projectDirectory,
    moduleDirectory
  );
  match (published) {
    success(stamp) => {
      if (stamp.byteLength > 0) return stamp;
    }
    // An unpublished entry only means another project reads the header.
    failure(_) => {}
  }
  cache.unsharedEntries.add(copy entry);
  try keepInProject(staged, recorded, artifactPath);
  return "";
}

// Whether `name` is `digits` lowercase hexadecimal digits, then `suffix`.
function isHexName(in name: String, digits: usize, in suffix: String): boolean {
  return name.byteLength == digits + suffix.byteLength && name.endsWith(suffix) && startsWithHex(name, digits);
}

function startsWithHex(in name: String, digits: usize): boolean {
  if (name.byteLength < digits) return false;
  let index: usize = 0;
  while (index < digits) {
    const byte = name.byteAt(index);
    if (!((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))) return false;
    index = index + 1;
  }
  return true;
}

// Whether `name` is one compilerTemporaryDirectory makes in a cache.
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

// Whether a directory holds nothing but an artifact's files, those an
// interrupted run was writing included, and an earlier compiler's `shared`
// copy.
function holdsOnlyArtifact(in directory: String): boolean {
  const listed = attempt fs.list(directory);
  const names = match (listed) {
    success(found) => found;
    failure(_) => return false;
  };
  for (const name of names) {
    if (name == "shared") {
      if (!holdsOnlyCopies(`${directory}/shared`)) return false;
    } else if (name != "contract.zfdcl" && !name.startsWith("contract.zfdcl.")) {
      return false;
    }
  }
  return true;
}

function holdsOnlyCopies(in directory: String): boolean {
  const listed = attempt fs.list(directory);
  const names = match (listed) {
    success(found) => found;
    failure(_) => return false;
  };
  for (const name of names) {
    if (!startsWithHex(name, 64) || !(name.endsWith(".json") || name.endsWith(".tmp"))) return false;
  }
  return true;
}

// The compiler a machine cache file `name` has the hash of, or "" when it is
// not one compilerContentHash writes.
function recordedCompiler(in root: String, in name: String, in text: String): String {
  if (text.byteLength < 66 || text.byteAt(text.byteLength - 1) != 10) return "";
  if (text.byteAt(64) != 32) return "";
  const hash = text.copyBytes(0, 64);
  if (!isHexName(hash, 64, "")) return "";
  const line = text.copyBytes(65, text.byteLength - 1);
  const start = stampedPathStart(line);
  if (start == 0) return "";
  const compilerPath = line.copyBytes(start, line.byteLength);
  return compilerRecordPath(root, compilerPath) == `${root}/${name}` ? compilerPath : "";
}

// The hashes of the compilers whose machine entries stay: each one last run
// from a path that still exists. A new build at a path takes its place there
// when it first runs, and another compiler's stays.
function installedCompilers(in root: String, in names: Array<String>): Set<String> {
  let hashes = Set<String>();
  for (const name of names) {
    if (!isHexName(name, 64, ".adapter")) continue;
    const text = storedText(`${root}/${name}`);
    const compilerPath = recordedCompiler(root, name, text);
    if (compilerPath.byteLength > 0 && fs.exists(compilerPath)) hashes.add(text.copyBytes(0, 64));
  }
  return hashes;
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

// Whether an artifact stamp records a file that is gone or has another stamp
// now, or the hash of a compiler not `installed`, so that no run can match it
// again. A stamp this compiler cannot parse may be another version's, and is
// not stale. Neither is one only `xcode-select` sets apart: the user can
// select that directory again.
function stampIsStale(inout cache: SourceCache, in stamp: String, in installed: Set<String>): boolean {
  // Version 1 always has the compiler's file stamp.
  const hashed = stamp.startsWith("zfdcl-stamp-v2 ");
  if (!hashed && !stamp.startsWith("zfdcl-stamp-v1 ")) return false;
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
    const hasHash = hashed && number == 2 && line.startsWith("adapter ");
    // With no compiler recorded, as without a machine cache, none can be ruled out.
    if (hasHash && installed.length > 0) {
      const compilerHash = line.copyBytes(8, line.byteLength);
      if (!installed.has(compilerHash)) return true;
    }
    const namesFile = number > 2
      || (number == 1 && line != "none")
      || (number == 2 && !hasHash && !line.startsWith("bare "));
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
  // A compiler is recorded before its first entry, so listing both at once
  // finds the compiler of every entry found.
  const names = listedNames(root);
  const installed = installedCompilers(root, names);
  for (const name of names) {
    const path = `${root}/${name}`;
    if (isTemporaryName(name)) {
      if (compilerFileOlderThan(path, 1)) removeMachineEntry(root, path);
    } else if (isHexName(name, 64, "")) {
      const stamp = storedText(`${path}/contract.zfdcl.stamp`);
      if (stampIsStale(inout cache, stamp, installed)) removeMachineEntry(root, path);
    } else if (isHexName(name, 64, ".adapter")) {
      const text = storedText(path);
      const compilerPath = recordedCompiler(root, name, text);
      if (compilerPath.byteLength > 0 && !fs.exists(compilerPath)) compilerRemoveFile(path);
    }
  }
}

function storedText(in path: String): String {
  const stored = attempt fs.readText(path);
  return match (stored) {
    success(text) => text;
    failure(_) => "";
  };
}

// Whether the machine cache holds a current entry a project can read in place
// for the contract whose metadata is `key`.
function machineCacheHolds(
  inout cache: SourceCache,
  in root: String,
  in names: Array<String>,
  in installed: Set<String>,
  in key: String
): boolean {
  if (key.byteLength == 0) return false;
  for (const name of names) {
    if (!isHexName(name, 64, "") || storedText(`${root}/${name}/contract.zfdcl.meta`) != key) continue;
    const stamp = storedText(`${root}/${name}/contract.zfdcl.stamp`);
    if (stamp.startsWith("zfdcl-stamp-v2 ") && !stampIsStale(inout cache, stamp, installed)) return true;
  }
  return false;
}

// Removes the project artifacts that have no stamp or one no run can match
// again, and those a machine entry can serve instead, then the `shared`
// copies of an earlier compiler that no artifact left names.
function evictProjectCache(inout cache: SourceCache, in directory: String, in machineRoot: String): void {
  if (!claimEviction(directory)) return;
  const machineNames = machineRoot.byteLength > 0 ? listedNames(machineRoot) : Array<String>();
  const installed = installedCompilers(machineRoot, machineNames);
  // Windows stamps nothing, so no artifact there can be told to be stale.
  const stamped = compilerHostPlatform() != "windows";
  let sharedNames = Set<String>();
  const names = listedNames(directory);
  for (const name of names) {
    // A header read writes `.deps` first, so an unfinished artifact has one, and
    // it sorts before the `.meta` read below.
    if (stamped && isHexName(name, 16, ".zfdcl.deps")) {
      const artifactPath = `${directory}/${name.copyBytes(0, 22)}`;
      const stamp = storedText(`${artifactPath}.stamp`);
      const metadata = storedText(`${artifactPath}.meta`);
      const started = `${artifactPath}.started`;
      if (
        (
          !fs.exists(`${artifactPath}.stamp`)
          || stampIsStale(inout cache, stamp, installed)
          || machineCacheHolds(inout cache, machineRoot, machineNames, installed, metadata)
        )
        // Another run may be producing it, and stamps it last.
        && compilerFileOlderThan(`${artifactPath}.deps`, 1)
        && (!fs.exists(started) || compilerFileOlderThan(started, 1))
      ) {
        // Without its stamp, the artifact is not current; without its
        // metadata, the header is read again.
        compilerRemoveFile(`${artifactPath}.stamp`);
        compilerRemoveFile(`${artifactPath}.entry`);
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
    } else if (isTemporaryName(name)) {
      const path = `${directory}/${name}`;
      if (compilerFileOlderThan(path, 1)) removeMachineEntry(directory, path);
    }
  }
  const shared = `${directory}/shared`;
  const copies = listedNames(shared);
  for (const name of copies) {
    if (!isHexName(name, 64, ".json") || sharedNames.has(name)) continue;
    const deleted = attempt fs.delete(`${shared}/${name}`);
    match (deleted) {
      success(_) => {}
      failure(_) => {}
    }
  }
}

// Evicts from the project's and the machine-wide cache, at most once a day
// each, after a load that read a header. What cannot be removed stays.
export function evictForeignCaches(inout cache: SourceCache): void {
  if (cache.headerProject.byteLength == 0) return;
  const directory = normalizedModulePath(`${cache.headerProject}/.z-cache/foreign`);
  const machineRoot = machineCacheDirectory();
  evictProjectCache(inout cache, directory, machineRoot);
  if (machineRoot.byteLength > 0) evictMachineCache(inout cache, machineRoot);
}

// Writes the header's artifact in `staged`, or as the project's own when that
// is "".
function readHeader(
  in language: HeaderLanguage,
  in compilerPath: String,
  in modulePath: String,
  in moduleSource: String,
  in moduleName: String,
  in header: String,
  in resolvedHeader: String,
  line: usize,
  column: usize,
  in config: NativeProjectConfig,
  in contracts: RawForeignContractSet,
  in contractPath: String,
  in contractSource: String,
  in staged: String,
  in artifactPath: String
): void throws String {
  const projectForeign = directoryName(artifactPath);
  const directory = staged.byteLength > 0 ? copy staged : stagedDirectory(projectForeign);
  if (directory.byteLength == 0) throw `could not create a directory in "${projectForeign}"`;
  let place = ContractPlace({});
  const read = attempt readClangHeader(
    modulePath,
    moduleName,
    header,
    resolvedHeader,
    language,
    config,
    contracts,
    contractPath,
    contractSource,
    compilerPath,
    `${directory}/contract.zfdcl`,
    inout place
  );
  match (read) {
    success => {}
    failure(message) => {
      if (staged.byteLength == 0) removeStaged(directory);
      if (place.line > 0) throw sourceDiagnostic(contractPath, place.line, place.column, message, contractSource);
      throw sourceDiagnostic(modulePath, line, column, message, moduleSource);
    }
  }
  if (staged.byteLength > 0) return;
  const kept = attempt keepStaged(directory, artifactPath);
  removeStaged(directory);
  match (kept) {
    success => {}
    failure(message) => throw message;
  }
}

function keepStaged(in staged: String, in artifactPath: String): void throws String {
  const recorded = try fs.readText(`${staged}/contract.zfdcl.deps`);
  try keepInProject(staged, recorded, artifactPath);
}

// The place of a contract this load already normalized, or the number of them.
function sharedContractIndex(in keys: Array<String>, in key: String): usize {
  let index: usize = 0;
  while (index < keys.length && keys[index] != key) {
    index = index + 1;
  }
  return index;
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
  let tries: usize = 0;
  while (tries < 3) {
    // What was removed may have been stale since this load stamped its inputs.
    if (tries > 0) forgetStamps(inout cache);
    // The last try needs only the project, whatever happens to the
    // machine-wide cache meanwhile.
    const machineRoot = tries < 2 ? machineCacheDirectory() : "";
    const loaded = try loadCurrentContract(
      modulePath,
      moduleSource,
      moduleName,
      header,
      line,
      column,
      config,
      machineRoot,
      tries > 0,
      inout sharedContractKeys,
      inout sharedContracts,
      inout cache
    );
    match (loaded) {
      some(contract) => return contract;
      none => {}
    }
    tries = tries + 1;
  }
  throw sourceDiagnostic(
    modulePath,
    line,
    column,
    `the contract for "${header}" was removed each time it was about to be read`,
    moduleSource
  );
}

// Keeps in `cache.header` what the header of the contract at `contractPath`
// declares, whatever the contract says: it is read as an import beside the
// contract with none.
export function keepHeader(
  in contractPath: String,
  in header: String,
  in config: NativeProjectConfig,
  inout cache: SourceCache
): void throws String {
  const moduleName = "header";
  const identity = cacheIdentity(contractPath, header, "", "", config);
  const artifactPath = normalizedModulePath(`${config.directory}/.z-cache/foreign/${identity}.zfdcl`);
  const compilerPath = compilerProgram();
  forgetStamps(inout cache);
  let stamp = dependencyStamp(inout cache, artifactPath, moduleName, compilerPath, "", "");
  match (in cache.header) {
    some(kept) => if (kept.identity == identity && stamp.byteLength > 0 && kept.stamp == stamp) return;
    none => {}
  }
  cache.header = Option<CachedHeader>.none;
  if (!artifactIsCurrent(artifactPath, stamp)) {
    let resolvedHeader = resolvedForeignHeader(contractPath, header, config);
    if (!fs.exists(resolvedHeader)) resolvedHeader = "";
    const language = headerLanguage(header, resolvedHeader, inout cache.sdkDirectory);
    const marker = `${artifactPath}.started`;
    const started = filesystemTime(marker);
    const contracts = inferredForeignContracts(header);
    const read = attempt readHeader(language, compilerPath, contractPath, "", moduleName, header, resolvedHeader,
      1, 1, config, contracts, "", "", "", artifactPath);
    compilerRemoveFile(marker);
    match (read) {
      success => {}
      failure(message) => throw message;
    }
    stamp = started.byteLength > 0
      ? dependencyStamp(inout cache, artifactPath, moduleName, compilerPath, "", started)
      : "";
    // Unwritten, it only means the header is read again next time.
    match (attempt writeStamp(artifactPath, stamp)) {
      success => {}
      failure(_) => {}
    }
  }
  const source = try fs.readText(artifactPath);
  const declarations = try decodeRawForeignDeclarations(source);
  cache.header = Option.some(CachedHeader({ identity, stamp, declarations }));
}

// The import's contract, or none when its artifact was removed or replaced
// after it was found current, as by another run's eviction. A `retry` takes
// nothing the project holds for current.
function loadCurrentContract(
  in modulePath: String,
  in moduleSource: String,
  in moduleName: String,
  in header: String,
  line: usize,
  column: usize,
  in config: NativeProjectConfig,
  in machineRoot: String,
  retry: boolean,
  inout sharedContractKeys: Array<String>,
  inout sharedContracts: Array<NativeForeignContractSet>,
  inout cache: SourceCache
): Option<NativeForeignModuleContract> throws String {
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
  let resolvedHeader = resolvedForeignHeader(modulePath, header, config);
  if (!fs.exists(resolvedHeader)) resolvedHeader = "";
  const language = headerLanguage(header, resolvedHeader, inout cache.sdkDirectory);
  // What reads the header.
  const compilerPath = compilerProgram();
  // The machine-wide entry the import is read from, or "" for the project's
  // own artifact.
  let entry = "";
  let compilerHash = "";
  if (machineRoot.byteLength > 0) entry = recordedEntry(machineRoot, artifactPath);
  if (entry.byteLength > 0) compilerHash = compilerContentHash(inout cache, machineRoot, compilerPath);
  // A contract, kept or on disk, is current while its stamp is: a header
  // edited on disk is seen at the next check, `z lsp` included.
  let stamp = dependencyStamp(inout cache, artifactPath, moduleName, compilerPath, compilerHash, "");
  match (cachedContract(cache, identity, stamp)) {
    some(cached) => return Option.some(cached);
    none => {}
  }
  // Whether the entry a project names still has its stamp is checked once it
  // has been read.
  let current = !retry
    && (entry.byteLength > 0 ? stampIsCurrent(artifactPath, stamp) : artifactIsCurrent(artifactPath, stamp));
  const moduleDirectory = directoryName(modulePath);
  if (!current) {
    entry = "";
    if (machineRoot.byteLength > 0) {
      compilerHash = compilerContentHash(inout cache, machineRoot, compilerPath);
      entry = machineEntryPath(
        inout cache,
        machineRoot,
        modulePath,
        moduleName,
        header,
        contractPath,
        contractSource,
        compilerPath,
        compilerHash,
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
        compilerPath,
        compilerHash,
        moduleDirectory
      );
      current = stamp.byteLength > 0;
    }
  }
  if (!current) {
    // An input modified once it may have been read would be stamped
    // in a state the artifact may not reflect, so such a run records no stamp.
    const marker = `${artifactPath}.started`;
    const started = filesystemTime(marker);
    // An entry's artifact is written where the entry goes, so the project
    // never holds it and no other run finds it unfinished. A read uses
    // the `.zd` on disk, so an unsaved one's artifact stays in the project.
    let staged = "";
    if (
      entry.byteLength > 0
      && started.byteLength > 0
      && !cache.unsharedEntries.has(entry)
      && contractUnchanged(contractPath, contractSource)
    ) staged = stagedDirectory(machineRoot);
    const ran = attempt readHeader(
      language,
      compilerPath,
      modulePath,
      moduleSource,
      moduleName,
      header,
      resolvedHeader,
      line,
      column,
      config,
      contracts,
      contractPath,
      contractSource,
      staged,
      artifactPath
    );
    compilerRemoveFile(marker);
    match (ran) {
      success => {
        cache.headerProject = copy config.directory;
      }
      failure(message) => {
        if (staged.byteLength > 0) removeStaged(staged);
        throw message;
      }
    }
    stamp = "";
    if (staged.byteLength > 0) {
      const taken = attempt takeStaged(
        inout cache,
        entry,
        staged,
        artifactPath,
        contractPath,
        contractSource,
        moduleName,
        compilerPath,
        compilerHash,
        started,
        config.directory,
        moduleDirectory
      );
      removeStaged(staged);
      match (taken) {
        success(projectStamp) => { stamp = projectStamp; }
        failure(_) => return Option<NativeForeignModuleContract>.none;
      }
    }
    if (stamp.byteLength == 0) {
      entry = "";
      if (started.byteLength > 0) {
        stamp = dependencyStamp(inout cache, artifactPath, moduleName, compilerPath, "", started);
      }
      compilerRemoveFile(`${artifactPath}.entry`);
      const written = attempt writeStamp(artifactPath, stamp);
      match (written) {
        success => {}
        // An unwritten stamp only means the header is read again next time.
        failure(_) => {}
      }
    }
  }
  const sourcePath = entry.byteLength > 0 ? `${entry}/contract.zfdcl` : copy artifactPath;
  const metadata = attempt fs.readText(`${sourcePath}.meta`);
  const producerCacheKey = match (metadata) {
    success(text) => text;
    failure(_) => return Option<NativeForeignModuleContract>.none;
  };
  const sharedContractKey = `${producerCacheKey}\n${moduleName}`;
  const sharedIndex = sharedContractIndex(sharedContractKeys, sharedContractKey);
  if (sharedIndex == sharedContractKeys.length) {
    match (contractsOfContents(cache, producerCacheKey, moduleName)) {
      some(kept) => {
        sharedContractKeys.push(copy sharedContractKey);
        sharedContracts.push(kept);
      }
      none => {}
    }
  }
  let declarationSource = "";
  if (sharedIndex == sharedContractKeys.length) {
    const read = attempt fs.readText(sourcePath);
    match (read) {
      success(text) => { declarationSource = text; }
      failure(_) => return Option<NativeForeignModuleContract>.none;
    }
  }
  if (entry.byteLength > 0) {
    // A stale entry is replaced whole, so a stamp that still matches means
    // every file read came from an entry for these inputs.
    const entryStamp = storedText(`${sourcePath}.stamp`);
    if (`${entryStamp}${contractLine(inout cache, contractPath)}` != stamp) {
      return Option<NativeForeignModuleContract>.none;
    }
  }
  if (sharedIndex < sharedContractKeys.length) {
    const shared = NativeForeignModuleContract({
      modulePath: modulePath.copyBytes(0, modulePath.byteLength),
      cacheKey: producerCacheKey,
      dependencyPath: `${artifactPath}.deps`,
      contracts: sharedContracts[sharedIndex],
    });
    keepContract(inout cache, identity, stamp, moduleName, shared);
    return Option.some(shared);
  }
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
  let place = ContractPlace({});
  const normalizedOutcome = attempt normalizeForeignContractsAt(
    contracts,
    declarations,
    header,
    inout place
  );
  const normalized = match (normalizedOutcome) {
    success(value) => value;
    failure(message) => {
      if (place.line > 0 && contractPath.byteLength > 0) {
        throw sourceDiagnostic(contractPath, place.line, place.column, message, contractSource);
      }
      throw sourceDiagnostic(modulePath, line, column, message, moduleSource);
    }
  };
  sharedContractKeys.push(move sharedContractKey);
  sharedContracts.push(normalized);
  const loaded = NativeForeignModuleContract({
    modulePath: modulePath.copyBytes(0, modulePath.byteLength),
    cacheKey: producerCacheKey,
    dependencyPath: `${artifactPath}.deps`,
    contracts: normalized,
  });
  keepContract(inout cache, identity, stamp, moduleName, loaded);
  return Option.some(loaded);
}

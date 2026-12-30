// Reads the header an import names: runs clang on it and writes the
// declaration file, with the files it came from and its cache key beside it.

import fs from "std/fs";
import { TextBuffer } from "std/text";
import { ContractPlace, RawForeignContractSet, nativeIdentifierByte } from "../frontend/foreign-contracts.zs";
import { directoryName, normalizedModulePath } from "../frontend/module-paths.zs";
import { lowercase } from "./c-availability.zs";
import { CHeader, appendDeclarations, collectDeclarations } from "./c-header.zs";
import { collectMacros, readMacros } from "./c-macros.zs";
import { isSpace, wordEnd } from "./c-spelling.zs";
import { readClangNodes } from "./clang-nodes.zs";
import { collectCxxDeclarations } from "./cxx-header.zs";
import { collectScopes } from "./cxx-names.zs";
import { collectInterfaces } from "./com-interfaces.zs";
import { sha256, stringBytes } from "./content-hash.zs";
import { compilerHostPlatform } from "./host-platform.zs";
import { appendObjectiveC, collectObjectiveC } from "./objc-header.zs";
import { finishProgram, programOutput, startProgram } from "./program-output.zs";
import { NativeProjectConfig } from "./project-manifest.zs";

function startsWithAt(in bytes: Array<u8>, start: usize, in word: String): boolean {
  if (start + word.byteLength > bytes.length) return false;
  let index: usize = 0;
  while (index < word.byteLength) {
    if (bytes[start + index] != word.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

// Whether a line of the header starts an Objective-C declaration or import.
function declaresObjectiveC(in path: String): boolean {
  const read = attempt fs.readBytes(path);
  const bytes = match (read) {
    success(contents) => contents;
    failure(_) => return false;
  };
  let lineStart = true;
  let index: usize = 0;
  while (index < bytes.length) {
    const byte = bytes[index];
    if (lineStart && !isSpace(byte)) {
      lineStart = false;
      if (
        byte == 64
        && (
          startsWithAt(bytes, index, "@interface")
          || startsWithAt(bytes, index, "@protocol")
          || startsWithAt(bytes, index, "@class")
        )
      ) return true;
      if (byte == 35 && startsWithAt(bytes, index, "#import")) {
        const end = index + 7;
        if (end == bytes.length || !nativeIdentifierByte(bytes[end])) return true;
      }
    }
    if (byte == 10) lineStart = true;
    index = index + 1;
  }
  return false;
}

// The framework `header` would come from, as `AppKit` in `AppKit/AppKit.h`,
// or an empty string.
function frameworkPrefix(in header: String): String {
  const end = wordEnd(header, 0);
  if (end == 0 || end == header.byteLength || header.byteAt(end) != 47) return "";
  if (header.byteAt(0) >= 48 && header.byteAt(0) <= 57) return "";
  return header.copyBytes(0, end);
}

// The macOS SDK clang uses, or "none".
function readSdkDirectory(): String {
  const options = Array<String>("--show-sdk-path");
  startProgram("xcrun", options, "/dev/null", false);
  let output = TextBuffer();
  while (true) {
    const part = programOutput();
    if (part.byteLength == 0) break;
    output.append(part);
  }
  if (finishProgram() != 0) return "none";
  const text = output.finish();
  let end = text.byteLength;
  while (end > 0 && isSpace(text.byteAt(end - 1))) {
    end = end - 1;
  }
  return end > 0 ? text.copyBytes(0, end) : "none";
}

export struct HeaderLanguage {
  cPlusPlus: boolean = false;
  objectiveC: boolean = false;
  // The framework the header comes from, or an empty string.
  framework: String = "";
}

// The language of `header`, found at `resolved` unless only clang finds it.
// `sdkDirectory` keeps the SDK's path.
export function headerLanguage(
  in header: String,
  in resolved: String,
  inout sdkDirectory: String
): HeaderLanguage {
  const name = lowercase(header);
  const cPlusPlus = name.endsWith(".hh")
    || name.endsWith(".hpp")
    || name.endsWith(".hxx")
    || name.endsWith(".h++");
  const framework = frameworkPrefix(header);
  if (framework.byteLength > 0 && compilerHostPlatform() == "macos") {
    if (sdkDirectory.byteLength == 0) sdkDirectory = readSdkDirectory();
    if (fs.exists(`${sdkDirectory}/System/Library/Frameworks/${framework}.framework`)) {
      return HeaderLanguage({ cPlusPlus, objectiveC: true, framework: framework });
    }
  }
  // Swift writes `<Module>-Swift.h` for Objective-C.
  const objectiveC = name.endsWith("-swift.h") || declaresObjectiveC(resolved);
  return HeaderLanguage({ cPlusPlus, objectiveC });
}

// The module whose C++ header this is: Swift writes `<Module>-Swift.hpp`.
function swiftModule(in header: String): String {
  let start = header.byteLength;
  while (start > 0 && header.byteAt(start - 1) != 47) {
    start = start - 1;
  }
  const end = wordEnd(header, start);
  const rest = header.copyBytes(end, header.byteLength);
  if (end == start || !lowercase(rest).startsWith("-swift.")) return "";
  if (header.byteAt(start) >= 48 && header.byteAt(start) <= 57) return "";
  return header.copyBytes(start, end);
}

// clang's first error, or its first message.
function clangProblem(in errorPath: String, status: i32): String {
  if (status == 127) return "clang was not found; install it or add it to PATH";
  const read = attempt fs.readText(errorPath);
  const text = match (read) {
    success(contents) => contents;
    failure(_) => "";
  };
  let first = "";
  let start: usize = 0;
  let index: usize = 0;
  while (index <= text.byteLength) {
    if (index < text.byteLength && text.byteAt(index) != 10) {
      index = index + 1;
      continue;
    }
    const line = text.copyBytes(start, index);
    if (holds(line, "error:")) return line;
    if (first.byteLength == 0) first = line;
    index = index + 1;
    start = index;
  }
  return first.byteLength > 0 ? first : `clang stopped with exit code ${status}`;
}

function holds(in text: String, in part: String): boolean {
  let start: usize = 0;
  while (start + part.byteLength <= text.byteLength) {
    let matched: usize = 0;
    while (matched < part.byteLength && text.byteAt(start + matched) == part.byteAt(matched)) {
      matched = matched + 1;
    }
    if (matched == part.byteLength) return true;
    start = start + 1;
  }
  return false;
}

// The files clang's `-MD` lists, each ended by NUL. It writes a makefile rule:
// names are split by spaces, and a backslash joins lines or keeps a space.
function listedDependencies(in rule: String): String {
  let output = TextBuffer();
  let index: usize = 0;
  // The rule's target ends at the first colon that a space follows.
  while (index + 1 < rule.byteLength && !(rule.byteAt(index) == 58 && isSpace(rule.byteAt(index + 1)))) {
    index = index + 1;
  }
  index = index + 1;
  let name = TextBuffer();
  let length: usize = 0;
  while (index <= rule.byteLength) {
    const ended = index == rule.byteLength;
    const next = index + 1 < rule.byteLength ? rule.byteAt(index + 1) : u8(10);
    if (!ended && rule.byteAt(index) == 92 && (next == 32 || next == 35)) {
      name.appendAscii(next);
      length = length + 1;
      index = index + 2;
      continue;
    }
    const joins = !ended && rule.byteAt(index) == 92 && (next == 10 || next == 13);
    if (ended || joins || isSpace(rule.byteAt(index))) {
      if (length > 0) {
        const written = name.finish();
        const path = normalizedModulePath(written);
        // Clang also lists its empty main file.
        if (path != "-" && fs.exists(path)) {
          output.append(path);
          output.appendAscii(0);
        }
        name = TextBuffer();
        length = 0;
      }
      index = index + 1;
      continue;
    }
    // The bytes of a character outside ASCII go together.
    let end = index + 1;
    while (end < rule.byteLength && rule.byteAt(index) >= 128 && rule.byteAt(end) >= 128) {
      end = end + 1;
    }
    name.appendBytes(rule, index, end);
    length = length + 1;
    index = end;
  }
  return output.finish();
}

function cleanedUpRecords(in contracts: RawForeignContractSet): Array<String> {
  let names = Array<String>();
  for (const contract of contracts.types) {
    if (contract.share.byteLength > 0) continue;
    if (contract.copyable || contract.movable || contract.deinitDeclared) names.push(copy contract.name);
  }
  return names;
}

function childTypes(in contracts: RawForeignContractSet): Array<String> {
  let names = Array<String>();
  for (const contract of contracts.types) {
    if (contract.parent.byteLength > 0) names.push(copy contract.name);
  }
  return names;
}

function clangArguments(
  in modulePath: String,
  in included: String,
  in language: HeaderLanguage,
  in config: NativeProjectConfig
): Array<String> {
  const dialect = language.cPlusPlus ? "c++" : "c";
  let arguments = Array<String>("-x", language.objectiveC ? `objective-${dialect}` : copy dialect);
  if (language.cPlusPlus) arguments.push("-std=c++20");
  if (language.objectiveC) arguments.push("-fobjc-arc");
  match (in config.platform) {
    some(platform) => match (in config.minimumVersion) {
      some(version) => {
        if (platform == "macos") arguments.push(`-mmacosx-version-min=${version}`);
      }
      none => {}
    }
    none => {}
  }
  for (const define of config.defines) {
    arguments.push(`-D${define}`);
  }
  const moduleDirectory = directoryName(modulePath);
  arguments.push("-I");
  arguments.push(copy moduleDirectory);
  for (const directory of config.includeDirectories) {
    if (directory == moduleDirectory) continue;
    arguments.push("-I");
    arguments.push(copy directory);
  }
  // Clang looks for an -include in its working directory first, so an SDK
  // header is searched for from the importing module.
  arguments.push("-working-directory");
  arguments.push(moduleDirectory);
  if (language.framework.byteLength > 0) {
    // Apple's C types name classes that its C frameworks don't include, as
    // CoreGraphics does with `NSString`.
    arguments.push("-include");
    arguments.push("Foundation/Foundation.h");
  }
  arguments.push("-include");
  arguments.push(copy included);
  return arguments;
}

// Runs clang. On macOS, Objective-C headers need Apple's, which `xcrun` finds
// even when another clang comes first on PATH.
function startClang(objectiveC: boolean, in arguments: Array<String>, in errorPath: String): void {
  const host = compilerHostPlatform();
  if (!objectiveC || host != "macos") {
    startProgram("clang", arguments, errorPath, host == "windows");
    return;
  }
  let options = Array<String>("clang");
  for (const argument of arguments) {
    options.push(copy argument);
  }
  startProgram("xcrun", options, errorPath, false);
}

// Writes `<outputPath>`, `.deps` and `.meta` for the import of `header` by the
// module at `modulePath`, in a directory that only this run uses. `resolved` is
// the header's path, or an empty string when only clang finds it, and
// `producer` is this compiler's own.
export function readClangHeader(
  in modulePath: String,
  in moduleName: String,
  in header: String,
  in resolved: String,
  in language: HeaderLanguage,
  in config: NativeProjectConfig,
  in contracts: RawForeignContractSet,
  in contractPath: String,
  in contractSource: String,
  in producer: String,
  in outputPath: String,
  inout place: ContractPlace
): void throws String {
  const errorPath = `${outputPath}.errors`;
  const rulePath = `${outputPath}.deps.make`;
  const read = attempt headerDeclarations(
    modulePath,
    moduleName,
    header,
    resolved,
    language,
    config,
    contracts,
    errorPath,
    rulePath,
    inout place
  );
  const rule = attempt fs.readText(rulePath);
  const declarations = match (read) {
    success(text) => text;
    failure(message) => {
      if (place.line > 0) throw message;
      throw `could not import header "${header}": ${message}`;
    }
  };
  let dependencies = TextBuffer();
  match (rule) {
    success(text) => { dependencies.append(listedDependencies(text)); }
    failure(message) => throw message;
  }
  if (contractPath.byteLength > 0) {
    dependencies.append(contractPath);
    dependencies.appendAscii(0);
  }
  dependencies.append(producer);
  dependencies.appendAscii(0);
  const keyed = `z-c-header-v2\n${header}\n${contractPath}\n${contractSource}\n${declarations}`;
  const keyedBytes = stringBytes(keyed);
  const listed = dependencies.finish();
  try fs.writeText(`${outputPath}.deps`, listed);
  try fs.writeText(outputPath, declarations);
  try fs.writeText(`${outputPath}.meta`, `${sha256(keyedBytes)}\n`);
  // The directory can become a cache entry, which keeps only the files above.
  const ruleDeleted = attempt fs.delete(rulePath);
  const errorsDeleted = attempt fs.delete(errorPath);
}

function headerDeclarations(
  in modulePath: String,
  in moduleName: String,
  in header: String,
  in resolved: String,
  in language: HeaderLanguage,
  in config: NativeProjectConfig,
  in contracts: RawForeignContractSet,
  in errorPath: String,
  in rulePath: String,
  inout place: ContractPlace
): String throws String {
  const included = resolved.byteLength > 0 ? copy resolved : copy header;
  let macroArguments = clangArguments(modulePath, included, language, config);
  // Apple's headers say which classes any thread may use only when asked. Only
  // here: clang spells and places other declarations differently with it.
  if (language.objectiveC) macroArguments.push("-D__SWIFT_ATTR_SUPPORTS_SENDABLE_DECLS=1");
  const macroOptions = Array<String>("-E", "-dD", "-MD", "-MF", copy rulePath, "-");
  for (const option of macroOptions) {
    macroArguments.push(copy option);
  }
  startClang(language.objectiveC, macroArguments, errorPath);
  let macros = readMacros(resolved, header);
  const preprocessed = finishProgram();
  if (preprocessed != 0) throw clangProblem(errorPath, preprocessed);
  let nodeArguments = clangArguments(modulePath, included, language, config);
  const nodeOptions = Array<String>("-Xclang", "-ast-dump=json", "-fsyntax-only", "-");
  for (const option of nodeOptions) {
    nodeArguments.push(copy option);
  }
  startClang(language.objectiveC, nodeArguments, errorPath);
  const read = attempt readClangNodes();
  const parsed = finishProgram();
  if (parsed != 0) throw clangProblem(errorPath, parsed);
  const nodes = match (read) {
    success(found) => found;
    failure(message) => throw message;
  };
  let declared = CHeader({
    nodes,
    longWidth: macros.longWidth,
    pointerWidth: macros.pointerWidth,
    moduleName: copy moduleName,
  });
  declared.sharedClasses = copy macros.sharedClasses;
  declared.children = childTypes(contracts);
  let output = TextBuffer();
  if (language.cPlusPlus) {
    declared.cPlusPlus = true;
    declared.swiftModule = swiftModule(header);
    declared.scopes = collectScopes(declared.nodes);
    try collectCxxDeclarations(inout declared, contracts, inout place);
  } else {
    declared.resources = cleanedUpRecords(contracts);
    collectDeclarations(inout declared);
    collectInterfaces(inout declared);
  }
  if (!language.objectiveC) {
    collectMacros(inout declared, inout macros);
    appendDeclarations(inout output, inout declared, "", false);
  } else {
    const objects = collectObjectiveC(inout declared);
    collectMacros(inout declared, inout macros);
    appendDeclarations(inout output, inout declared, language.framework, true);
    appendObjectiveC(inout output, inout declared, objects);
  }
  output.append("E\n");
  return output.finish();
}

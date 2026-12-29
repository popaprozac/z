import fs from "std/fs";
import { TextBuffer } from "std/text";
import { compilerHostPlatform } from "./host-platform.zs";
import { runPkgConfig } from "./pkg-config.zs";
import {
  canonicalModulePath,
  directoryName,
  normalizedModulePath,
} from "../frontend/module-paths.zs";

export struct NativeSourceImport {
  specifier: String;
  path: String;
}

export struct NativePathDependency {
  name: String;
  path: String;
}

export struct NativePackageIdentity {
  id: String;
  name: String;
  rootDirectory: String;
}

export struct NativeGeneratedModulePackage {
  path: String;
  packageIdentity: String;
}

export struct NativeGeneratedCallAdapter {
  sourcePath: String;
  sourceHash: String;
  offset: usize;
  target: String;
  replacement: String;
  argument: usize;
  adapterModule: String;
  adapterExport: String;
}

// One platform's native requirements under `platforms` in `target` or
// `library.native`; they join the common ones when building for it.
export struct NativePlatformEntry {
  platform: String;
  includeDirectories: Array<String>;
  linkDirectories: Array<String>;
  linkLibraries: Array<String>;
  linkFrameworks: Array<String>;
  pkgConfig: Array<String> = Array<String>();
}

export struct NativeProjectConfig {
  manifestPath: Option<String>;
  directory: String;
  packageConfigured: boolean;
  packageName: Option<String>;
  packageVersion: Option<String>;
  libraryConfigured: boolean;
  libraryEntry: Option<String>;
  libraryExports: Array<NativeSourceImport>;
  libraryIncludeDirectories: Array<String>;
  libraryLinkDirectories: Array<String>;
  libraryLinkLibraries: Array<String>;
  libraryLinkFrameworks: Array<String>;
  dependencies: Array<NativePathDependency>;
  packageIdentities: Array<NativePackageIdentity>;
  generatedModulePackages: Array<NativeGeneratedModulePackage>;
  generatedModules: Array<NativeSourceImport>;
  generatedCallAdapters: Array<NativeGeneratedCallAdapter>;
  targetConfigured: boolean;
  targetKind: String;
  targetName: Option<String>;
  runtimeInitializer: Option<String>;
  entry: Option<String>;
  platform: Option<String>;
  minimumVersion: Option<String>;
  sourceImports: Array<NativeSourceImport>;
  includeDirectories: Array<String>;
  linkDirectories: Array<String>;
  linkLibraries: Array<String>;
  linkFrameworks: Array<String>;
  hasSwiftTarget: boolean;
  targetPlatforms: Array<NativePlatformEntry> = Array<NativePlatformEntry>();
  libraryPlatforms: Array<NativePlatformEntry> = Array<NativePlatformEntry>();
  targetPkgConfig: Array<String> = Array<String>();
  libraryPkgConfig: Array<String> = Array<String>();
  // Settings only pkg-config supplies; the library ones reach consumers.
  defines: Array<String> = Array<String>();
  libraryDefines: Array<String> = Array<String>();
  runtimeSearchPaths: Array<String> = Array<String>();
  libraryRuntimeSearchPaths: Array<String> = Array<String>();
  pthread: boolean = false;
  libraryPthread: boolean = false;
}

struct JsonCursor {
  path: String;
  source: String;
  offset: usize;
}

function emptyProjectConfig(): NativeProjectConfig {
  return NativeProjectConfig({
    manifestPath: Option<String>.none,
    directory: "",
    packageConfigured: false,
    packageName: Option<String>.none,
    packageVersion: Option<String>.none,
    libraryConfigured: false,
    libraryEntry: Option<String>.none,
    libraryExports: Array<NativeSourceImport>(),
    libraryIncludeDirectories: Array<String>(),
    libraryLinkDirectories: Array<String>(),
    libraryLinkLibraries: Array<String>(),
    libraryLinkFrameworks: Array<String>(),
    dependencies: Array<NativePathDependency>(),
    packageIdentities: Array<NativePackageIdentity>(),
    generatedModulePackages: Array<NativeGeneratedModulePackage>(),
    generatedModules: Array<NativeSourceImport>(),
    generatedCallAdapters: Array<NativeGeneratedCallAdapter>(),
    targetConfigured: false,
    targetKind: "executable",
    targetName: Option<String>.none,
    runtimeInitializer: Option<String>.none,
    entry: Option<String>.none,
    platform: Option<String>.none,
    minimumVersion: Option<String>.none,
    sourceImports: Array<NativeSourceImport>(),
    includeDirectories: Array<String>(),
    linkDirectories: Array<String>(),
    linkLibraries: Array<String>(),
    linkFrameworks: Array<String>(),
    hasSwiftTarget: false,
  });
}

function parsePackage(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  config.packageConfigured = true;
  try expectByte(inout cursor, 123, "an object for package");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "name") {
      const name = try parseJsonString(inout cursor);
      config.packageName = Option.some(name);
    } else if (key == "version") {
      const version = try parseJsonString(inout cursor);
      config.packageVersion = Option.some(version);
    } else {
      throw jsonError(cursor, `z.json package contains unknown field "${key}"`);
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseLibraryExports(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for library.exports");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const specifier = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    const path = try parseJsonString(inout cursor);
    config.libraryExports.push(NativeSourceImport({ specifier, path }));
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseLibraryNativeLink(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for library.native.link");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "directories") {
      config.libraryLinkDirectories = try parseStringArray(
        inout cursor,
        "library.native.link.directories"
      );
    } else if (key == "libraries") {
      config.libraryLinkLibraries = try parseStringArray(
        inout cursor,
        "library.native.link.libraries"
      );
    } else if (key == "frameworks") {
      config.libraryLinkFrameworks = try parseStringArray(
        inout cursor,
        "library.native.link.frameworks"
      );
    } else {
      throw jsonError(
        cursor,
        `z.json library.native.link contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseLibraryNative(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for library.native");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "includeDirectories") {
      config.libraryIncludeDirectories = try parseStringArray(
        inout cursor,
        "library.native.includeDirectories"
      );
    } else if (key == "link") {
      try parseLibraryNativeLink(inout cursor, inout config);
    } else if (key == "platforms") {
      config.libraryPlatforms = try parsePlatforms(inout cursor, "library.native.platforms");
    } else if (key == "pkgConfig") {
      config.libraryPkgConfig = try parsePkgConfigPackages(inout cursor, "library.native.pkgConfig");
    } else {
      throw jsonError(
        cursor,
        `z.json library.native contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseLibrary(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  config.libraryConfigured = true;
  try expectByte(inout cursor, 123, "an object for library");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "entry") {
      const entry = try parseJsonString(inout cursor);
      config.libraryEntry = Option.some(entry);
    } else if (key == "exports") {
      try parseLibraryExports(inout cursor, inout config);
    } else if (key == "native") {
      try parseLibraryNative(inout cursor, inout config);
    } else {
      throw jsonError(cursor, `z.json library contains unknown field "${key}"`);
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseDependency(
  inout cursor: JsonCursor,
  in name: String
): NativePathDependency throws String {
  try expectByte(inout cursor, 123, `an object for dependencies.${name}`);
  let path = "";
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    throw jsonError(cursor, `z.json dependencies.${name}.path is required`);
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "path") {
      if (path.byteLength > 0) {
        throw jsonError(cursor, `z.json dependencies.${name} repeats path`);
      }
      path = try parseJsonString(inout cursor);
    } else {
      throw jsonError(
        cursor,
        `z.json dependencies.${name} contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    if (path.byteLength == 0) {
      throw jsonError(cursor, `z.json dependencies.${name}.path is required`);
    }
    return NativePathDependency({ name: copy name, path });
  }
  throw jsonError(cursor, `unterminated z.json dependencies.${name}`);
}

function parseDependencies(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for dependencies");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const name = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    for (const existing of config.dependencies) {
      if (existing.name == name) {
        throw jsonError(cursor, `z.json dependencies repeats package "${name}"`);
      }
    }
    const dependency = try parseDependency(inout cursor, name);
    config.dependencies.push(dependency);
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseSourceImports(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for imports");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const specifier = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    const path = try parseJsonString(inout cursor);
    for (const existing of config.sourceImports) {
      if (existing.specifier == specifier) {
        throw jsonError(
          cursor,
          `z.json imports repeats module "${specifier}"`
        );
      }
    }
    config.sourceImports.push(NativeSourceImport({ specifier, path }));
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function jsonError(in cursor: JsonCursor, in message: String): String {
  let line: usize = 1;
  let column: usize = 1;
  let index: usize = 0;
  while (index < cursor.offset && index < cursor.source.byteLength) {
    if (cursor.source.byteAt(index) == 10) {
      line = line + 1;
      column = 1;
    } else {
      column = column + 1;
    }
    index = index + 1;
  }
  return `${cursor.path}:${line}:${column}: error: ${message}`;
}

function isWhitespace(byte: u8): boolean {
  return byte == 32 || byte == 9 || byte == 10 || byte == 13;
}

function skipWhitespace(inout cursor: JsonCursor): void {
  while (
    cursor.offset < cursor.source.byteLength
    && isWhitespace(cursor.source.byteAt(cursor.offset))
  ) {
    cursor.offset = cursor.offset + 1;
  }
}

function expectByte(
  inout cursor: JsonCursor,
  expected: u8,
  in description: String
): void throws String {
  skipWhitespace(inout cursor);
  if (
    cursor.offset >= cursor.source.byteLength
    || cursor.source.byteAt(cursor.offset) != expected
  ) {
    throw jsonError(cursor, `expected ${description}`);
  }
  cursor.offset = cursor.offset + 1;
}

function parseJsonString(inout cursor: JsonCursor): String throws String {
  skipWhitespace(inout cursor);
  if (
    cursor.offset >= cursor.source.byteLength
    || cursor.source.byteAt(cursor.offset) != 34
  ) {
    throw jsonError(cursor, "expected a JSON string");
  }
  cursor.offset = cursor.offset + 1;
  let output = TextBuffer();
  let chunkStart = cursor.offset;
  while (cursor.offset < cursor.source.byteLength) {
    const byte = cursor.source.byteAt(cursor.offset);
    if (byte == 34) {
      const chunkEnd = cursor.offset;
      output.appendBytes(cursor.source, chunkStart, chunkEnd);
      cursor.offset = cursor.offset + 1;
      return output.finish();
    }
    if (byte < 32) {
      throw jsonError(cursor, "JSON strings cannot contain control bytes");
    }
    if (byte != 92) {
      cursor.offset = cursor.offset + 1;
      continue;
    }

    const chunkEnd = cursor.offset;
    output.appendBytes(cursor.source, chunkStart, chunkEnd);
    cursor.offset = cursor.offset + 1;
    if (cursor.offset >= cursor.source.byteLength) {
      throw jsonError(cursor, "unterminated JSON string escape");
    }
    const escaped = cursor.source.byteAt(cursor.offset);
    if (escaped == 34 || escaped == 47 || escaped == 92) {
      output.appendAscii(escaped);
    } else if (escaped == 98) {
      output.appendAscii(8);
    } else if (escaped == 102) {
      output.appendAscii(12);
    } else if (escaped == 110) {
      output.appendAscii(10);
    } else if (escaped == 114) {
      output.appendAscii(13);
    } else if (escaped == 116) {
      output.appendAscii(9);
    } else if (escaped == 117) {
      throw jsonError(
        cursor,
        "escaped Unicode is not yet supported by the native z.json reader"
      );
    } else {
      throw jsonError(cursor, "invalid JSON string escape");
    }
    cursor.offset = cursor.offset + 1;
    chunkStart = cursor.offset;
  }
  throw jsonError(cursor, "unterminated JSON string");
}

function isNumberByte(byte: u8): boolean {
  return (
    (byte >= 48 && byte <= 57)
    || byte == 43
    || byte == 45
    || byte == 46
    || byte == 69
    || byte == 101
  );
}

function skipJsonValue(inout cursor: JsonCursor): void throws String {
  skipWhitespace(inout cursor);
  if (cursor.offset >= cursor.source.byteLength) {
    throw jsonError(cursor, "expected a JSON value");
  }
  const first = cursor.source.byteAt(cursor.offset);
  if (first == 34) {
    const ignored = try parseJsonString(inout cursor);
    return;
  }
  if (first == 123) {
    cursor.offset = cursor.offset + 1;
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 125
    ) {
      cursor.offset = cursor.offset + 1;
      return;
    }
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      try skipJsonValue(inout cursor);
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      return;
    }
  }
  if (first == 91) {
    cursor.offset = cursor.offset + 1;
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 93
    ) {
      cursor.offset = cursor.offset + 1;
      return;
    }
    while (true) {
      try skipJsonValue(inout cursor);
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 93, "\"]\"");
      return;
    }
  }

  const start = cursor.offset;
  while (
    cursor.offset < cursor.source.byteLength
    && (
      isNumberByte(cursor.source.byteAt(cursor.offset))
      || (
        cursor.source.byteAt(cursor.offset) >= 65
        && cursor.source.byteAt(cursor.offset) <= 90
      )
      || (
        cursor.source.byteAt(cursor.offset) >= 97
        && cursor.source.byteAt(cursor.offset) <= 122
      )
    )
  ) {
    cursor.offset = cursor.offset + 1;
  }
  if (cursor.offset == start) throw jsonError(cursor, "expected a JSON value");
  const literal = cursor.source.copyBytes(start, cursor.offset);
  if (
    literal != "true"
    && literal != "false"
    && literal != "null"
    && !isNumberByte(literal.byteAt(0))
  ) {
    throw jsonError(cursor, "invalid JSON literal");
  }
}

function parseStringArray(
  inout cursor: JsonCursor,
  in field: String
): Array<String> throws String {
  try expectByte(inout cursor, 91, "a JSON string array");
  let values = Array<String>();
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 93
  ) {
    cursor.offset = cursor.offset + 1;
    return values;
  }
  while (true) {
    const value = try parseJsonString(inout cursor);
    if (value.byteLength == 0) {
      throw jsonError(cursor, `z.json ${field} cannot contain an empty string`);
    }
    values.push(value);
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 93, "\"]\"");
    return values;
  }
  throw jsonError(cursor, "unterminated JSON string array");
}

function parseLink(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for target.link");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "directories") {
      config.linkDirectories = try parseStringArray(
        inout cursor,
        "target.link.directories"
      );
    } else if (key == "libraries") {
      config.linkLibraries = try parseStringArray(
        inout cursor,
        "target.link.libraries"
      );
    } else if (key == "frameworks") {
      config.linkFrameworks = try parseStringArray(
        inout cursor,
        "target.link.frameworks"
      );
    } else {
      throw jsonError(
        cursor,
        `z.json target.link contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parsePlatforms(
  inout cursor: JsonCursor,
  in field: String
): Array<NativePlatformEntry> throws String {
  let entries = Array<NativePlatformEntry>();
  try expectByte(inout cursor, 123, `an object for ${field}`);
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return entries;
  }
  while (true) {
    const platform = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (platform != "macos" && platform != "linux" && platform != "windows") {
      throw jsonError(
        cursor,
        `z.json ${field} contains unknown platform "${platform}"; use "macos", "linux", or "windows"`
      );
    }
    for (const existing of entries) {
      if (existing.platform == platform) {
        throw jsonError(cursor, `z.json ${field} lists "${platform}" twice`);
      }
    }
    let entry = NativePlatformEntry({
      platform: copy platform,
      includeDirectories: Array<String>(),
      linkDirectories: Array<String>(),
      linkLibraries: Array<String>(),
      linkFrameworks: Array<String>(),
    });
    try parsePlatformEntry(inout cursor, inout entry, `${field}.${platform}`);
    entries.push(entry);
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    break;
  }
  return entries;
}

function parsePlatformEntry(
  inout cursor: JsonCursor,
  inout entry: NativePlatformEntry,
  in field: String
): void throws String {
  try expectByte(inout cursor, 123, `an object for ${field}`);
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "includeDirectories") {
      entry.includeDirectories = try parseStringArray(inout cursor, `${field}.includeDirectories`);
    } else if (key == "link") {
      try parsePlatformLink(inout cursor, inout entry, `${field}.link`);
    } else if (key == "pkgConfig") {
      entry.pkgConfig = try parsePkgConfigPackages(inout cursor, `${field}.pkgConfig`);
    } else {
      throw jsonError(cursor, `z.json ${field} contains unknown field "${key}"`);
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parsePlatformLink(
  inout cursor: JsonCursor,
  inout entry: NativePlatformEntry,
  in field: String
): void throws String {
  try expectByte(inout cursor, 123, `an object for ${field}`);
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "directories") {
      entry.linkDirectories = try parseStringArray(inout cursor, `${field}.directories`);
    } else if (key == "libraries") {
      entry.linkLibraries = try parseStringArray(inout cursor, `${field}.libraries`);
    } else if (key == "frameworks") {
      entry.linkFrameworks = try parseStringArray(inout cursor, `${field}.frameworks`);
    } else {
      throw jsonError(cursor, `z.json ${field} contains unknown field "${key}"`);
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

// pkg-config package names follow the library-name rule, so none can be read
// as an option or carry a space or quote.
function parsePkgConfigPackages(
  inout cursor: JsonCursor,
  in field: String
): Array<String> throws String {
  let packages = try parseStringArray(inout cursor, field);
  for (const packageName of packages) {
    if (!validLibraryName(packageName)) {
      throw jsonError(cursor, `z.json ${field} must contain pkg-config package names such as "gtk4"`);
    }
  }
  return packages;
}

function parseRuntime(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for target.runtime");
  let foundInitialize = false;
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    throw jsonError(cursor, "z.json target.runtime requires initialize");
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "initialize") {
      if (foundInitialize) {
        throw jsonError(cursor, "z.json target.runtime repeats initialize");
      }
      foundInitialize = true;
      const initializer = try parseJsonString(inout cursor);
      config.runtimeInitializer = Option.some(initializer);
    } else {
      throw jsonError(
        cursor,
        `z.json target.runtime contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    if (!foundInitialize) {
      throw jsonError(cursor, "z.json target.runtime requires initialize");
    }
    return;
  }
}

function parseTarget(
  inout cursor: JsonCursor,
  inout config: NativeProjectConfig
): void throws String {
  config.targetConfigured = true;
  try expectByte(inout cursor, 123, "an object for target");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const key = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    if (key == "kind") {
      config.targetKind = try parseJsonString(inout cursor);
    } else if (key == "name") {
      const name = try parseJsonString(inout cursor);
      config.targetName = Option.some(name);
    } else if (key == "entry") {
      const entry = try parseJsonString(inout cursor);
      config.entry = Option.some(entry);
    } else if (key == "platform") {
      const platform = try parseJsonString(inout cursor);
      config.platform = Option.some(platform);
    } else if (key == "minimumVersion") {
      const minimumVersion = try parseJsonString(inout cursor);
      config.minimumVersion = Option.some(minimumVersion);
    } else if (key == "includeDirectories") {
      config.includeDirectories = try parseStringArray(
        inout cursor,
        "target.includeDirectories"
      );
    } else if (key == "runtime") {
      try parseRuntime(inout cursor, inout config);
    } else if (key == "link") {
      try parseLink(inout cursor, inout config);
    } else if (key == "platforms") {
      config.targetPlatforms = try parsePlatforms(inout cursor, "target.platforms");
    } else if (key == "pkgConfig") {
      config.targetPkgConfig = try parsePkgConfigPackages(inout cursor, "target.pkgConfig");
    } else if (key == "swift") {
      config.hasSwiftTarget = true;
      try skipJsonValue(inout cursor);
    } else {
      throw jsonError(
        cursor,
        `z.json target contains unknown field "${key}"`
      );
    }
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseProjectManifest(
  in path: String,
  in directory: String,
  source: String
): NativeProjectConfig throws String {
  let cursor = JsonCursor({
    path: copy path,
    source,
    offset: 0,
  });
  let config = emptyProjectConfig();
  config.manifestPath = Option.some(copy path);
  config.directory = copy directory;
  try expectByte(inout cursor, 123, "a JSON object");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
  } else {
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      if (key == "target") {
        try parseTarget(inout cursor, inout config);
      } else if (key == "imports") {
        try parseSourceImports(inout cursor, inout config);
      } else if (key == "package") {
        try parsePackage(inout cursor, inout config);
      } else if (key == "library") {
        try parseLibrary(inout cursor, inout config);
      } else if (key == "dependencies") {
        try parseDependencies(inout cursor, inout config);
      } else {
        throw jsonError(
          cursor,
          `z.json root contains unknown field "${key}"`
        );
      }
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      break;
    }
  }
  skipWhitespace(inout cursor);
  if (cursor.offset != cursor.source.byteLength) {
    throw jsonError(cursor, "unexpected text after the project manifest");
  }
  return config;
}

function isAbsolutePath(in path: String): boolean {
  if (path.byteLength > 0 && (path.byteAt(0) == 47 || path.byteAt(0) == 92)) {
    return true;
  }
  return (
    path.byteLength > 2
    && path.byteAt(1) == 58
    && (path.byteAt(2) == 47 || path.byteAt(2) == 92)
  );
}

function configuredPath(
  in directory: String,
  in path: String
): String {
  if (isAbsolutePath(path)) return normalizedModulePath(path);
  const resolved = normalizedModulePath(`${directory}/${path}`);
  // "." from the directory "." normalizes to nothing: name the directory.
  if (resolved.byteLength == 0) return ".";
  return resolved;
}

function containsString(
  in values: Array<String>,
  in candidate: String
): boolean {
  for (const value of values) {
    if (value == candidate) return true;
  }
  return false;
}

function appendUniqueStrings(
  inout target: Array<String>,
  in values: Array<String>
): void {
  for (const value of values) {
    if (!containsString(target, value)) target.push(copy value);
  }
}

function resolveDirectories(
  in values: Array<String>,
  in directory: String,
  in manifestPath: String,
  in field: String
): Array<String> throws String {
  let resolved = Array<String>();
  for (const value of values) {
    const candidate = configuredPath(directory, value);
    if (!fs.exists(candidate)) {
      throw `${manifestPath}:1:1: error: z.json ${field} directory "${candidate}" does not exist`;
    }
    if (!fs.isDirectory(candidate)) {
      throw `${manifestPath}:1:1: error: z.json ${field} path "${candidate}" is not a directory`;
    }
    const canonical = try canonicalModulePath(candidate);
    if (!containsString(resolved, canonical)) resolved.push(canonical);
  }
  return resolved;
}

function validLibraryName(in name: String): boolean {
  if (name.byteLength == 0) return false;
  let index: usize = 0;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    const valid = (
      (byte >= 48 && byte <= 57)
      || (byte >= 65 && byte <= 90)
      || (byte >= 97 && byte <= 122)
      || byte == 43
      || byte == 45
      || byte == 46
      || byte == 95
    );
    if (!valid) return false;
    index = index + 1;
  }
  const first = name.byteAt(0);
  return (
    (first >= 48 && first <= 57)
    || (first >= 65 && first <= 90)
    || (first >= 97 && first <= 122)
  );
}

function validZIdentifier(in name: String): boolean {
  if (name.byteLength == 0) return false;
  const first = name.byteAt(0);
  if (
    !(
      (first >= 65 && first <= 90)
      || (first >= 97 && first <= 122)
      || first == 95
    )
  ) return false;
  let index: usize = 1;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    if (
      !(
        (byte >= 48 && byte <= 57)
        || (byte >= 65 && byte <= 90)
        || (byte >= 97 && byte <= 122)
        || byte == 95
      )
    ) return false;
    index = index + 1;
  }
  return true;
}

function hasZSourceExtension(in path: String): boolean {
  return (
    path.byteLength >= 3
    && path.byteAt(path.byteLength - 3) == 46
    && path.byteAt(path.byteLength - 2) == 122
    && path.byteAt(path.byteLength - 1) == 115
  );
}

function hasPathSuffix(in path: String, in suffix: String): boolean {
  if (path.byteLength < suffix.byteLength) return false;
  return (
    path.copyBytes(path.byteLength - suffix.byteLength, path.byteLength)
    == suffix
  );
}

function validSourceImportSpecifier(in specifier: String): boolean {
  if (specifier.byteLength == 0 || hasZSourceExtension(specifier)) return false;
  if (specifier == "std") return false;
  if (
    specifier.byteLength > 4
    && specifier.copyBytes(0, 4) == "std/"
  ) return false;
  let segmentStart: usize = 0;
  let index: usize = 0;
  while (index <= specifier.byteLength) {
    const boundary = (
      index == specifier.byteLength
      || specifier.byteAt(index) == 47
    );
    if (!boundary) {
      const byte = specifier.byteAt(index);
      if (byte == 10 || byte == 13 || byte == 92) return false;
      index = index + 1;
      continue;
    }
    if (index == segmentStart) return false;
    const segment = specifier.copyBytes(segmentStart, index);
    if (segment == "." || segment == "..") return false;
    segmentStart = index + 1;
    index = index + 1;
  }
  return specifier.byteAt(0) != 47;
}

function validPackageName(in name: String): boolean {
  if (name.byteLength == 0) return false;
  const first = name.byteAt(0);
  if (
    !(
      (first >= 65 && first <= 90)
      || (first >= 97 && first <= 122)
      || first == 95
    )
  ) return false;
  let index: usize = 1;
  while (index < name.byteLength) {
    const byte = name.byteAt(index);
    if (
      !(
        (byte >= 48 && byte <= 57)
        || (byte >= 65 && byte <= 90)
        || (byte >= 97 && byte <= 122)
        || byte == 45
        || byte == 95
      )
    ) return false;
    index = index + 1;
  }
  return true;
}

function validPackageSubpath(in subpath: String): boolean {
  if (
    subpath.byteLength <= 2
    || subpath.byteAt(0) != 46
    || subpath.byteAt(1) != 47
    || hasZSourceExtension(subpath)
  ) return false;
  const publicName = subpath.copyBytes(2, subpath.byteLength);
  return validSourceImportSpecifier(publicName);
}

function normalizedPlatform(in platform: String): String {
  if (platform == "macos" || platform == "macosx" || platform == "darwin") {
    return "macos";
  }
  if (platform == "win32" || platform == "windows") return "windows";
  return copy platform;
}

function validVersion(in version: String): boolean {
  if (version.byteLength == 0) return false;
  let componentStart = true;
  let index: usize = 0;
  let components: usize = 1;
  while (index < version.byteLength) {
    const byte = version.byteAt(index);
    if (byte == 46) {
      if (componentStart || components == 4) return false;
      componentStart = true;
      components = components + 1;
    } else {
      if (byte < 48 || byte > 57) return false;
      componentStart = false;
    }
    index = index + 1;
  }
  return !componentStart;
}

function validSemanticVersionSection(
  in version: String,
  start: usize,
  end: usize
): boolean {
  if (start >= end) return false;
  let componentStart = true;
  let index = start;
  while (index < end) {
    const byte = version.byteAt(index);
    if (byte == 46) {
      if (componentStart) return false;
      componentStart = true;
    } else {
      const valid = (
        (byte >= 48 && byte <= 57)
        || (byte >= 65 && byte <= 90)
        || (byte >= 97 && byte <= 122)
        || byte == 45
      );
      if (!valid) return false;
      componentStart = false;
    }
    index = index + 1;
  }
  return !componentStart;
}

function validSemanticVersion(in version: String): boolean {
  const length = version.byteLength;
  let coreEnd = length;
  let prereleaseStart = length;
  let buildStart = length;
  let hasPrerelease = false;
  let hasBuild = false;
  let index: usize = 0;
  while (index < length) {
    const byte = version.byteAt(index);
    if (byte == 45 || byte == 43) {
      coreEnd = index;
      if (byte == 45) {
        hasPrerelease = true;
        prereleaseStart = index + 1;
      } else {
        hasBuild = true;
        buildStart = index + 1;
      }
      break;
    }
    index = index + 1;
  }
  const core = version.copyBytes(0, coreEnd);
  if (!validVersion(core)) return false;
  let dots: usize = 0;
  index = 0;
  while (index < core.byteLength) {
    if (core.byteAt(index) == 46) dots = dots + 1;
    index = index + 1;
  }
  if (dots != 2) return false;
  if (hasPrerelease) {
    let prereleaseEnd = length;
    index = prereleaseStart;
    while (index < length) {
      if (version.byteAt(index) == 43) {
        prereleaseEnd = index;
        hasBuild = true;
        buildStart = index + 1;
        break;
      }
      index = index + 1;
    }
    if (!validSemanticVersionSection(
      version,
      prereleaseStart,
      prereleaseEnd
    )) return false;
  }
  if (hasBuild) {
    if (!validSemanticVersionSection(
      version,
      buildStart,
      length
    )) return false;
  }
  return true;
}

function appendResolvedSourceImport(
  inout config: NativeProjectConfig,
  in specifier: String,
  in canonicalPath: String,
  in manifestPath: String
): void throws String {
  for (const existing of config.sourceImports) {
    if (existing.specifier != specifier) continue;
    if (existing.path != canonicalPath) {
      throw `${manifestPath}:1:1: error: package import "${specifier}" resolves to more than one source module`;
    }
    return;
  }
  config.sourceImports.push(NativeSourceImport({
    specifier: copy specifier,
    path: copy canonicalPath,
  }));
}

function appendPackageIdentity(
  inout config: NativeProjectConfig,
  in identity: NativePackageIdentity
): void {
  for (const existing of config.packageIdentities) {
    if (existing.id == identity.id) return;
  }
  config.packageIdentities.push(NativePackageIdentity({
    id: copy identity.id,
    name: copy identity.name,
    rootDirectory: copy identity.rootDirectory,
  }));
}

// The entries for the platform being built join the common requirements, so
// only that platform's directories must exist here. Frameworks are Apple's, so
// one listed for another platform, or listed in common for a build that is not
// Apple's, is this manifest's error rather than the linker's.
function applyPlatformEntries(
  inout config: NativeProjectConfig,
  in manifestPath: String,
  in platform: String
): void throws String {
  const targetEntries = copy config.targetPlatforms;
  for (const entry of targetEntries) {
    try requireAppleFrameworks(entry, manifestPath, "target.platforms");
    if (entry.platform != platform) continue;
    const field = `target.platforms.${platform}`;
    const includes = try resolveDirectories(entry.includeDirectories, config.directory, manifestPath,
      `${field}.includeDirectories`);
    appendUniqueStrings(inout config.includeDirectories, includes);
    const linkDirectories = try resolveDirectories(entry.linkDirectories, config.directory, manifestPath,
      `${field}.link.directories`);
    appendUniqueStrings(inout config.linkDirectories, linkDirectories);
    appendUniqueStrings(inout config.linkLibraries, entry.linkLibraries);
    appendUniqueStrings(inout config.linkFrameworks, entry.linkFrameworks);
  }
  const libraryEntries = copy config.libraryPlatforms;
  for (const entry of libraryEntries) {
    try requireAppleFrameworks(entry, manifestPath, "library.native.platforms");
    if (entry.platform != platform) continue;
    const field = `library.native.platforms.${platform}`;
    const includes = try resolveDirectories(entry.includeDirectories, config.directory, manifestPath,
      `${field}.includeDirectories`);
    appendUniqueStrings(inout config.libraryIncludeDirectories, includes);
    const linkDirectories = try resolveDirectories(entry.linkDirectories, config.directory, manifestPath,
      `${field}.link.directories`);
    appendUniqueStrings(inout config.libraryLinkDirectories, linkDirectories);
    appendUniqueStrings(inout config.libraryLinkLibraries, entry.linkLibraries);
    appendUniqueStrings(inout config.libraryLinkFrameworks, entry.linkFrameworks);
  }
  if (platform == "macos") return;
  if (config.linkFrameworks.length > 0) {
    throw `${manifestPath}:1:1: error: z.json target.link.frameworks lists "${config.linkFrameworks[0]}", but frameworks exist only on Apple platforms and this build is for ${platform}; list it under target.platforms.macos.link.frameworks`;
  }
  if (config.libraryLinkFrameworks.length > 0) {
    throw `${manifestPath}:1:1: error: z.json library.native.link.frameworks lists "${config.libraryLinkFrameworks[0]}", but frameworks exist only on Apple platforms and this build is for ${platform}; list it under library.native.platforms.macos.link.frameworks`;
  }
}

// What pkg-config's flags for one manifest list's packages map to.
struct PkgConfigFlags {
  includeDirectories: Array<String> = Array<String>();
  defines: Array<String> = Array<String>();
  linkDirectories: Array<String> = Array<String>();
  linkLibraries: Array<String> = Array<String>();
  linkFrameworks: Array<String> = Array<String>();
  runtimeSearchPaths: Array<String> = Array<String>();
  pthread: boolean = false;
}

function appendUniqueString(inout target: Array<String>, in value: String): void {
  if (!containsString(target, value)) target.push(copy value);
}

function hasComma(in text: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    if (text.byteAt(index) == 44) return true;
    index = index + 1;
  }
  return false;
}

function hasPrefix(in text: String, in prefix: String): boolean {
  if (text.byteLength < prefix.byteLength) return false;
  return text.copyBytes(0, prefix.byteLength) == prefix;
}

// Maps one package's `--cflags` or `--libs` output onto Z's settings. Z takes
// no raw flags: compiler tuning and warning flags in `--cflags` are skipped,
// since Z chooses how it compiles C, and any other flag is an error.
function appendPackageFlags(
  inout flags: PkgConfigFlags,
  in packageName: String,
  compileFlags: boolean,
  in field: String,
  in manifestPath: String,
  in platform: String
): void throws String {
  const context = `${manifestPath}:1:1: error: z.json ${field} lists "${packageName}"`;
  let option = "--libs";
  if (compileFlags) option = "--cflags";
  const output = runPkgConfig(packageName, compileFlags);
  if (output.status == 127) {
    throw `${context}, but pkg-config could not be run; install it or set PKG_CONFIG to its path`;
  }
  if (output.status != 0) {
    throw `${context}, but "pkg-config ${option} ${packageName}" exited with code ${output.status}`;
  }
  let index: usize = 0;
  while (index < output.flags.length) {
    const word = copy output.flags[index];
    let kind = "";
    let value = "";
    index = index + 1;
    if (
      (word == "-I" || word == "-isystem" || word == "-D" || word == "-L" || word == "-l" || word == "-framework")
      && index < output.flags.length
    ) {
      kind = copy word;
      value = copy output.flags[index];
      index = index + 1;
    } else if (hasPrefix(word, "-isystem")) {
      kind = "-isystem";
      value = word.copyBytes(8, word.byteLength);
    } else if (hasPrefix(word, "-I") || hasPrefix(word, "-D") || hasPrefix(word, "-L") || hasPrefix(word, "-l")) {
      kind = word.copyBytes(0, 2);
      value = word.copyBytes(2, word.byteLength);
    } else if (hasPrefix(word, "-Wl,-framework,")) {
      kind = "-framework";
      value = word.copyBytes(15, word.byteLength);
    } else if (hasPrefix(word, "-Wl,-rpath,") || hasPrefix(word, "-Wl,-rpath=")) {
      kind = "-rpath";
      value = word.copyBytes(11, word.byteLength);
    } else if (word == "-pthread") {
      flags.pthread = true;
      continue;
    } else if (
      compileFlags
      && !hasPrefix(word, "-Wl,")
      && (hasPrefix(word, "-m") || hasPrefix(word, "-f") || hasPrefix(word, "-W"))
    ) {
      continue;
    }
    // A linker option list such as "-Wl,-rpath,/a,-rpath,/b" holds more than
    // one setting; only single ones are mapped.
    let accepted = value.byteLength > 0 && !((kind == "-framework" || kind == "-rpath") && hasComma(value));
    if (accepted && (kind == "-I" || kind == "-isystem")) {
      appendUniqueString(inout flags.includeDirectories, value);
    } else if (accepted && kind == "-D") {
      appendUniqueString(inout flags.defines, value);
    } else if (accepted && kind == "-L") {
      appendUniqueString(inout flags.linkDirectories, value);
    } else if (accepted && kind == "-l" && validLibraryName(value)) {
      appendUniqueString(inout flags.linkLibraries, value);
    } else if (accepted && kind == "-framework" && platform == "macos" && validZIdentifier(value)) {
      appendUniqueString(inout flags.linkFrameworks, value);
    } else if (accepted && kind == "-rpath") {
      appendUniqueString(inout flags.runtimeSearchPaths, value);
    } else {
      throw `${context}, but pkg-config gives it the flag "${word}", which Z does not accept`;
    }
  }
}

// The flags of a manifest list's packages and of the matching platform entry's.
function pkgConfigFlags(
  in packages: Array<String>,
  in platforms: Array<NativePlatformEntry>,
  in field: String,
  in manifestPath: String,
  in platform: String
): PkgConfigFlags throws String {
  let flags = PkgConfigFlags({});
  for (const packageName of packages) {
    try appendPackageFlags(inout flags, packageName, true, `${field}.pkgConfig`, manifestPath, platform);
    try appendPackageFlags(inout flags, packageName, false, `${field}.pkgConfig`, manifestPath, platform);
  }
  for (const entry of platforms) {
    if (entry.platform != platform) continue;
    const entryField = `${field}.platforms.${platform}.pkgConfig`;
    for (const packageName of entry.pkgConfig) {
      try appendPackageFlags(inout flags, packageName, true, entryField, manifestPath, platform);
      try appendPackageFlags(inout flags, packageName, false, entryField, manifestPath, platform);
    }
  }
  return flags;
}

// pkg-config describes the libraries of the machine it runs on, so it runs
// only when building for that machine.
function applyPkgConfig(
  inout config: NativeProjectConfig,
  in manifestPath: String,
  in platform: String
): void throws String {
  if (platform != compilerHostPlatform()) return;
  const target = try pkgConfigFlags(config.targetPkgConfig, config.targetPlatforms, "target", manifestPath, platform);
  appendUniqueStrings(inout config.includeDirectories, target.includeDirectories);
  appendUniqueStrings(inout config.defines, target.defines);
  appendUniqueStrings(inout config.linkDirectories, target.linkDirectories);
  appendUniqueStrings(inout config.linkLibraries, target.linkLibraries);
  appendUniqueStrings(inout config.linkFrameworks, target.linkFrameworks);
  appendUniqueStrings(inout config.runtimeSearchPaths, target.runtimeSearchPaths);
  if (target.pthread) config.pthread = true;
  const library = try pkgConfigFlags(config.libraryPkgConfig, config.libraryPlatforms, "library.native", manifestPath, platform);
  appendUniqueStrings(inout config.libraryIncludeDirectories, library.includeDirectories);
  appendUniqueStrings(inout config.libraryDefines, library.defines);
  appendUniqueStrings(inout config.libraryLinkDirectories, library.linkDirectories);
  appendUniqueStrings(inout config.libraryLinkLibraries, library.linkLibraries);
  appendUniqueStrings(inout config.libraryLinkFrameworks, library.linkFrameworks);
  appendUniqueStrings(inout config.libraryRuntimeSearchPaths, library.runtimeSearchPaths);
  if (library.pthread) config.libraryPthread = true;
}

function requireAppleFrameworks(
  in entry: NativePlatformEntry,
  in manifestPath: String,
  in field: String
): void throws String {
  if (entry.platform == "macos") return;
  if (entry.linkFrameworks.length > 0) {
    throw `${manifestPath}:1:1: error: z.json ${field}.${entry.platform}.link.frameworks lists "${entry.linkFrameworks[0]}", but frameworks exist only on Apple platforms; list it under ${field}.macos.link.frameworks`;
  }
}

function validateProjectConfigRecursive(
  inout config: NativeProjectConfig,
  in ancestors: Array<String>,
  in platform: String
): void throws String {
  let manifestPath = "";
  match (in config.manifestPath) {
    some(path) => manifestPath = copy path;
    none => return;
  }
  try applyPlatformEntries(inout config, manifestPath, platform);
  config.includeDirectories = try resolveDirectories(
    config.includeDirectories,
    config.directory,
    manifestPath,
    "target.includeDirectories"
  );
  config.linkDirectories = try resolveDirectories(
    config.linkDirectories,
    config.directory,
    manifestPath,
    "target.link.directories"
  );
  config.libraryIncludeDirectories = try resolveDirectories(
    config.libraryIncludeDirectories,
    config.directory,
    manifestPath,
    "library.native.includeDirectories"
  );
  config.libraryLinkDirectories = try resolveDirectories(
    config.libraryLinkDirectories,
    config.directory,
    manifestPath,
    "library.native.link.directories"
  );
  try applyPkgConfig(inout config, manifestPath, platform);
  let libraryLibraries = Array<String>();
  for (const library of config.libraryLinkLibraries) {
    if (!validLibraryName(library)) {
      throw `${manifestPath}:1:1: error: z.json library.native.link.libraries must contain native library names such as "sqlite3"`;
    }
    if (!containsString(libraryLibraries, library)) {
      libraryLibraries.push(copy library);
    }
  }
  config.libraryLinkLibraries = move libraryLibraries;
  let libraryFrameworks = Array<String>();
  for (const framework of config.libraryLinkFrameworks) {
    if (!validZIdentifier(framework)) {
      throw `${manifestPath}:1:1: error: z.json library.native.link.frameworks must contain Apple framework names such as "AppKit"`;
    }
    if (!containsString(libraryFrameworks, framework)) {
      libraryFrameworks.push(copy framework);
    }
  }
  config.libraryLinkFrameworks = move libraryFrameworks;
  let sourceImports = Array<NativeSourceImport>();
  for (const sourceImport of config.sourceImports) {
    if (!validSourceImportSpecifier(sourceImport.specifier)) {
      throw `${manifestPath}:1:1: error: z.json imports key "${sourceImport.specifier}" must be a bare Z module specifier`;
    }
    if (!hasZSourceExtension(sourceImport.path)) {
      throw `${manifestPath}:1:1: error: z.json imports.${sourceImport.specifier} must be a Z source path ending in .zs`;
    }
    const candidate = configuredPath(config.directory, sourceImport.path);
    if (!fs.exists(candidate) || fs.isDirectory(candidate)) {
      throw `${manifestPath}:1:1: error: z.json imports.${sourceImport.specifier} source "${candidate}" does not exist`;
    }
    const canonical = try canonicalModulePath(candidate);
    sourceImports.push(NativeSourceImport({
      specifier: copy sourceImport.specifier,
      path: move canonical,
    }));
  }
  config.sourceImports = move sourceImports;

  let packageName = "";
  if (config.packageConfigured) {
    match (in config.packageName) {
      some(name) => packageName = copy name;
      none => throw `${manifestPath}:1:1: error: z.json package.name must be a portable package name`;
    }
    if (!validPackageName(packageName)) {
      throw `${manifestPath}:1:1: error: z.json package.name must be a portable package name`;
    }
    let packageVersion = "";
    match (in config.packageVersion) {
      some(version) => packageVersion = copy version;
      none => throw `${manifestPath}:1:1: error: z.json package.version must be a semantic version such as "0.1.0"`;
    }
    if (!validSemanticVersion(packageVersion)) {
      throw `${manifestPath}:1:1: error: z.json package.version must be a semantic version such as "0.1.0"`;
    }
    const identity = NativePackageIdentity({
      id: copy manifestPath,
      name: copy packageName,
      rootDirectory: directoryName(manifestPath),
    });
    appendPackageIdentity(inout config, identity);
  }
  if (config.libraryConfigured && !config.packageConfigured) {
    throw `${manifestPath}:1:1: error: z.json library requires package metadata`;
  }
  if (config.libraryConfigured) {
    let libraryEntry = "";
    match (in config.libraryEntry) {
      some(entry) => libraryEntry = copy entry;
      none => throw `${manifestPath}:1:1: error: z.json library.entry must be a Z source path ending in .zs`;
    }
    if (!hasZSourceExtension(libraryEntry)) {
      throw `${manifestPath}:1:1: error: z.json library.entry must be a Z source path ending in .zs`;
    }
    const entryCandidate = configuredPath(config.directory, libraryEntry);
    if (!fs.exists(entryCandidate) || fs.isDirectory(entryCandidate)) {
      throw `${manifestPath}:1:1: error: package export "${packageName}" source "${entryCandidate}" does not exist`;
    }
    const canonicalEntry = try canonicalModulePath(entryCandidate);
    try appendResolvedSourceImport(
      inout config,
      packageName,
      canonicalEntry,
      manifestPath
    );
    const libraryExports = copy config.libraryExports;
    for (const exported of libraryExports) {
      if (!validPackageSubpath(exported.specifier)) {
        throw `${manifestPath}:1:1: error: z.json library.exports key "${exported.specifier}" must be a public subpath such as "./window"`;
      }
      if (!hasZSourceExtension(exported.path)) {
        throw `${manifestPath}:1:1: error: z.json library.exports.${exported.specifier} must be a Z source path ending in .zs`;
      }
      const exportSuffix = exported.specifier.copyBytes(
        1,
        exported.specifier.byteLength
      );
      const publicSpecifier = `${packageName}${exportSuffix}`;
      const exportCandidate = configuredPath(config.directory, exported.path);
      if (!fs.exists(exportCandidate) || fs.isDirectory(exportCandidate)) {
        throw `${manifestPath}:1:1: error: package export "${publicSpecifier}" source "${exportCandidate}" does not exist`;
      }
      const canonicalExport = try canonicalModulePath(exportCandidate);
      try appendResolvedSourceImport(
        inout config,
        publicSpecifier,
        canonicalExport,
        manifestPath
      );
    }
  }
  if (!config.targetConfigured && !config.libraryConfigured) {
    throw `${manifestPath}:1:1: error: z.json requires a target or library`;
  }

  let active = Array<String>();
  for (const ancestor of ancestors) {
    active.push(copy ancestor);
  }
  active.push(copy manifestPath);
  const dependencies = copy config.dependencies;
  for (const dependency of dependencies) {
    if (!validPackageName(dependency.name)) {
      throw `${manifestPath}:1:1: error: z.json dependency name "${dependency.name}" must be portable`;
    }
    if (dependency.path.byteLength == 0) {
      throw `${manifestPath}:1:1: error: z.json dependencies.${dependency.name}.path must name a local package directory`;
    }
    const dependencyDirectory = configuredPath(config.directory, dependency.path);
    if (!fs.exists(dependencyDirectory) || !fs.isDirectory(dependencyDirectory)) {
      throw `${manifestPath}:1:1: error: z.json dependencies.${dependency.name}.path must contain a z.json manifest: "${dependencyDirectory}"`;
    }
    const dependencyManifestCandidate = configuredPath(dependencyDirectory, "z.json");
    if (!fs.exists(dependencyManifestCandidate) || fs.isDirectory(dependencyManifestCandidate)) {
      throw `${manifestPath}:1:1: error: z.json dependencies.${dependency.name}.path must contain a z.json manifest: "${dependencyDirectory}"`;
    }
    const dependencyManifestPath = try canonicalModulePath(dependencyManifestCandidate);
    if (containsString(active, dependencyManifestPath)) {
      throw `${manifestPath}:1:1: error: circular path dependency involving "${dependency.name}"`;
    }
    const dependencySource = try fs.readText(dependencyManifestPath);
    let dependencyConfig = try parseProjectManifest(
      dependencyManifestPath,
      dependencyDirectory,
      dependencySource
    );
    let actualName = "<missing>";
    match (in dependencyConfig.packageName) {
      some(name) => actualName = copy name;
      none => {}
    }
    if (actualName != dependency.name) {
      throw `${manifestPath}:1:1: error: z.json dependency "${dependency.name}" points to package "${actualName}"`;
    }
    try validateProjectConfigRecursive(inout dependencyConfig, active, platform);
    for (const identity of dependencyConfig.packageIdentities) {
      appendPackageIdentity(inout config, identity);
    }
    for (const imported of dependencyConfig.sourceImports) {
      try appendResolvedSourceImport(
        inout config,
        imported.specifier,
        imported.path,
        manifestPath
      );
    }
    const dependencyIncludes = copy dependencyConfig.libraryIncludeDirectories;
    appendUniqueStrings(inout config.libraryIncludeDirectories, dependencyIncludes);
    const dependencyLinkDirectories = copy dependencyConfig.libraryLinkDirectories;
    appendUniqueStrings(inout config.libraryLinkDirectories, dependencyLinkDirectories);
    const dependencyLibraries = copy dependencyConfig.libraryLinkLibraries;
    appendUniqueStrings(inout config.libraryLinkLibraries, dependencyLibraries);
    const dependencyFrameworks = copy dependencyConfig.libraryLinkFrameworks;
    appendUniqueStrings(inout config.libraryLinkFrameworks, dependencyFrameworks);
    const dependencyDefines = copy dependencyConfig.libraryDefines;
    appendUniqueStrings(inout config.libraryDefines, dependencyDefines);
    const dependencySearchPaths = copy dependencyConfig.libraryRuntimeSearchPaths;
    appendUniqueStrings(inout config.libraryRuntimeSearchPaths, dependencySearchPaths);
    if (dependencyConfig.libraryPthread) config.libraryPthread = true;
  }

  const allLibraryIncludes = copy config.libraryIncludeDirectories;
  appendUniqueStrings(inout config.includeDirectories, allLibraryIncludes);
  const allLibraryLinkDirectories = copy config.libraryLinkDirectories;
  appendUniqueStrings(inout config.linkDirectories, allLibraryLinkDirectories);
  const allLibraryLibraries = copy config.libraryLinkLibraries;
  appendUniqueStrings(inout config.linkLibraries, allLibraryLibraries);
  const allLibraryFrameworks = copy config.libraryLinkFrameworks;
  appendUniqueStrings(inout config.linkFrameworks, allLibraryFrameworks);
  const allLibraryDefines = copy config.libraryDefines;
  appendUniqueStrings(inout config.defines, allLibraryDefines);
  const allLibrarySearchPaths = copy config.libraryRuntimeSearchPaths;
  appendUniqueStrings(inout config.runtimeSearchPaths, allLibrarySearchPaths);
  if (config.libraryPthread) config.pthread = true;

  let libraries = Array<String>();
  for (const library of config.linkLibraries) {
    if (!validLibraryName(library)) {
      throw `${manifestPath}:1:1: error: z.json target.link.libraries must contain native library names such as "sqlite3"`;
    }
    if (!containsString(libraries, library)) libraries.push(copy library);
  }
  config.linkLibraries = move libraries;
  let frameworks = Array<String>();
  for (const framework of config.linkFrameworks) {
    if (!validZIdentifier(framework)) {
      throw `${manifestPath}:1:1: error: z.json target.link.frameworks must contain Apple framework names such as "AppKit"`;
    }
    if (!containsString(frameworks, framework)) {
      frameworks.push(copy framework);
    }
  }
  config.linkFrameworks = move frameworks;
  if (!config.targetConfigured) return;
  if (
    config.targetKind != "executable"
    && config.targetKind != "static-library"
    && config.targetKind != "shared-library"
  ) {
    throw `${manifestPath}:1:1: error: z.json target.kind must be "executable", "static-library", or "shared-library"`;
  }
  match (in config.targetName) {
    some(name) => {
      if (!validLibraryName(name)) {
        throw `${manifestPath}:1:1: error: z.json target.name must be a portable native artifact name`;
      }
    }
    none => {
      throw `${manifestPath}:1:1: error: z.json ${config.targetKind} target requires target.name`;
    }
  }
  match (in config.runtimeInitializer) {
    some(initializer) => {
      if (config.targetKind == "executable") {
        throw `${manifestPath}:1:1: error: z.json target.runtime.initialize is only valid for static-library and shared-library targets`;
      }
      if (!validZIdentifier(initializer)) {
        throw `${manifestPath}:1:1: error: z.json target.runtime.initialize must name a Z function in the target entry module`;
      }
    }
    none => {}
  }
  if (config.hasSwiftTarget) {
    throw `${manifestPath}:1:1: error: Swift target preparation remains in the Stage-0 project driver`;
  }
  match (in config.entry) {
    some(entry) => {
      if (!hasZSourceExtension(entry)) {
        throw `${manifestPath}:1:1: error: z.json target.entry must be a Z source path`;
      }
      const entryPath = configuredPath(config.directory, entry);
      if (!fs.exists(entryPath)) {
        throw `${manifestPath}:1:1: error: Z entry "${entryPath}" does not exist`;
      }
    }
    none => {}
  }
  match (in config.entry) {
    some(_) => {}
    none => throw `${manifestPath}:1:1: error: z.json ${config.targetKind} target requires target.entry`;
  }

  let configuredPlatform = "";
  let minimumVersion = "";
  match (in config.platform) {
    some(value) => configuredPlatform = normalizedPlatform(value);
    none => {}
  }
  match (in config.minimumVersion) {
    some(value) => minimumVersion = copy value;
    none => {}
  }
  if (
    (configuredPlatform.byteLength == 0 && minimumVersion.byteLength > 0)
    || (configuredPlatform.byteLength > 0 && minimumVersion.byteLength == 0)
  ) {
    throw `${manifestPath}:1:1: error: z.json target.platform and target.minimumVersion must be specified together`;
  }
  if (minimumVersion.byteLength > 0 && !validVersion(minimumVersion)) {
    throw `${manifestPath}:1:1: error: z.json target.minimumVersion must be a numeric version such as "13.0"`;
  }
  if (configuredPlatform.byteLength > 0) {
    config.platform = Option.some(configuredPlatform);
  }
}

function validateProjectConfig(
  inout config: NativeProjectConfig
): void throws String {
  const ancestors = Array<String>();
  // Dependencies are built for the same platform as the project.
  const platform = match (in config.platform) {
    some(value) => normalizedPlatform(value);
    none => compilerHostPlatform();
  };
  try validateProjectConfigRecursive(inout config, ancestors, platform);
}

function parseGeneratedModuleDeclaration(
  inout cursor: JsonCursor,
  in specifier: String,
  in directory: String,
  inout config: NativeProjectConfig
): void throws String {
  let source = "";
  let packageName = "";
  try expectByte(inout cursor, 123, "an object for a generated module");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
  } else {
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      if (key == "source") source = try parseJsonString(inout cursor);
      else if (key == "package") packageName = try parseJsonString(inout cursor);
      else {
        throw jsonError(
          cursor,
          `generated module "${specifier}" contains unknown field "${key}"`
        );
      }
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      break;
    }
  }
  if (!validSourceImportSpecifier(specifier)) {
    throw jsonError(
      cursor,
      `generated module "${specifier}" must be a bare non-std Z module specifier`
    );
  }
  if (!hasZSourceExtension(source)) {
    throw jsonError(
      cursor,
      `generated module "${specifier}" source must be a .zs path`
    );
  }
  const candidate = configuredPath(directory, source);
  if (!fs.exists(candidate) || fs.isDirectory(candidate)) {
    throw jsonError(
      cursor,
      `generated module "${specifier}" source "${candidate}" does not exist`
    );
  }
  const canonical = try canonicalModulePath(candidate);
  for (const imported of config.sourceImports) {
    if (imported.specifier == specifier) {
      throw jsonError(
        cursor,
        `generated module "${specifier}" collides with project source "${imported.path}"`
      );
    }
  }
  config.sourceImports.push(NativeSourceImport({
    specifier: copy specifier,
    path: copy canonical,
  }));
  config.generatedModules.push(NativeSourceImport({
    specifier: copy specifier,
    path: copy canonical,
  }));
  if (packageName.byteLength == 0) return;
  let packageIdentity = "";
  for (const identity of config.packageIdentities) {
    if (identity.name == packageName) packageIdentity = copy identity.id;
  }
  if (packageIdentity.byteLength == 0) {
    throw jsonError(
      cursor,
      `generated module "${specifier}" names unknown package "${packageName}"`
    );
  }
  config.generatedModulePackages.push(NativeGeneratedModulePackage({
    path: move canonical,
    packageIdentity,
  }));
}

function parseGeneratedModules(
  inout cursor: JsonCursor,
  in directory: String,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 123, "an object for modules");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const specifier = try parseJsonString(inout cursor);
    try expectByte(inout cursor, 58, "\":\"");
    try parseGeneratedModuleDeclaration(
      inout cursor,
      specifier,
      directory,
      inout config
    );
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 125, "\"}\"");
    return;
  }
}

function parseGeneratedUsize(inout cursor: JsonCursor): usize throws String {
  skipWhitespace(inout cursor);
  const start = cursor.offset;
  let value: usize = 0;
  while (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) >= 48
    && cursor.source.byteAt(cursor.offset) <= 57
  ) {
    value = value * 10 + usize(cursor.source.byteAt(cursor.offset) - 48);
    cursor.offset = cursor.offset + 1;
  }
  if (cursor.offset == start) throw jsonError(cursor, "expected a non-negative integer");
  return value;
}

function validGeneratedHash(in value: String): boolean {
  if (value.byteLength != 64) return false;
  let index: usize = 0;
  while (index < value.byteLength) {
    const byte = value.byteAt(index);
    if (!((byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102))) {
      return false;
    }
    index = index + 1;
  }
  return true;
}

function validQualifiedZSymbol(in value: String): boolean {
  let segmentStart: usize = 0;
  let segments: usize = 0;
  let index: usize = 0;
  while (index <= value.byteLength) {
    if (index == value.byteLength || value.byteAt(index) == 46) {
      const segment = value.copyBytes(segmentStart, index);
      if (!validZIdentifier(segment)) return false;
      segments = segments + 1;
      segmentStart = index + 1;
    }
    index = index + 1;
  }
  return segments >= 2;
}

function parseGeneratedAdapterReference(
  inout cursor: JsonCursor
): NativeSourceImport throws String {
  let moduleName = "";
  let exportName = "";
  try expectByte(inout cursor, 123, "an object for a generated adapter");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
  } else {
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      if (key == "module") moduleName = try parseJsonString(inout cursor);
      else if (key == "export") exportName = try parseJsonString(inout cursor);
      else throw jsonError(cursor, `generated adapter contains unknown field "${key}"`);
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      break;
    }
  }
  if (!validSourceImportSpecifier(moduleName)) {
    throw jsonError(cursor, "generated adapter.module must be a bare non-std Z module specifier");
  }
  if (!validZIdentifier(exportName)) {
    throw jsonError(cursor, "generated adapter.export must be a Z identifier");
  }
  return NativeSourceImport({ specifier: moduleName, path: exportName });
}

function parseGeneratedCallAdapter(
  inout cursor: JsonCursor,
  in directory: String
): NativeGeneratedCallAdapter throws String {
  let source = "";
  let sourceHash = "";
  let offset: usize = 0;
  let target = "";
  let replacement = "";
  let argument: usize = 0;
  let adapterModule = "";
  let adapterExport = "";
  let foundOffset = false;
  let foundArgument = false;
  let foundAdapter = false;
  try expectByte(inout cursor, 123, "an object for a call adapter");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
  } else {
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      if (key == "source") source = try parseJsonString(inout cursor);
      else if (key == "sourceHash") sourceHash = try parseJsonString(inout cursor);
      else if (key == "offset") {
        offset = try parseGeneratedUsize(inout cursor);
        foundOffset = true;
      } else if (key == "target") target = try parseJsonString(inout cursor);
      else if (key == "replacement") replacement = try parseJsonString(inout cursor);
      else if (key == "argument") {
        argument = try parseGeneratedUsize(inout cursor);
        foundArgument = true;
      } else if (key == "adapter") {
        const adapter = try parseGeneratedAdapterReference(inout cursor);
        adapterModule = copy adapter.specifier;
        adapterExport = copy adapter.path;
        foundAdapter = true;
      } else throw jsonError(cursor, `call adapter contains unknown field "${key}"`);
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      break;
    }
  }
  if (!hasZSourceExtension(source)) {
    throw jsonError(cursor, "call adapter source must be a .zs source path");
  }
  const candidate = configuredPath(directory, source);
  if (!fs.exists(candidate) || fs.isDirectory(candidate)) {
    throw jsonError(cursor, `call adapter source "${candidate}" does not exist`);
  }
  if (!validGeneratedHash(sourceHash)) {
    throw jsonError(cursor, "call adapter sourceHash must be a lowercase SHA-256 digest");
  }
  if (!foundOffset) throw jsonError(cursor, "call adapter offset is required");
  if (!validQualifiedZSymbol(target)) {
    throw jsonError(cursor, "call adapter target must be a qualified Z symbol such as Type.method");
  }
  if (!validQualifiedZSymbol(replacement)) {
    throw jsonError(cursor, "call adapter replacement must be a qualified Z symbol such as Type.method");
  }
  if (!foundArgument) throw jsonError(cursor, "call adapter argument is required");
  if (!foundAdapter) throw jsonError(cursor, "call adapter adapter is required");
  const canonicalSource = try canonicalModulePath(candidate);
  return NativeGeneratedCallAdapter({
    sourcePath: canonicalSource,
    sourceHash,
    offset,
    target,
    replacement,
    argument,
    adapterModule,
    adapterExport,
  });
}

function parseGeneratedCallAdapters(
  inout cursor: JsonCursor,
  in directory: String,
  inout config: NativeProjectConfig
): void throws String {
  try expectByte(inout cursor, 91, "an array for callAdapters");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 93
  ) {
    cursor.offset = cursor.offset + 1;
    return;
  }
  while (true) {
    const adapter = try parseGeneratedCallAdapter(
      inout cursor,
      directory
    );
    config.generatedCallAdapters.push(adapter);
    skipWhitespace(inout cursor);
    if (
      cursor.offset < cursor.source.byteLength
      && cursor.source.byteAt(cursor.offset) == 44
    ) {
      cursor.offset = cursor.offset + 1;
      continue;
    }
    try expectByte(inout cursor, 93, "\"]\"");
    return;
  }
}

export function applyGeneratedBuildOverlay(
  inout config: NativeProjectConfig,
  in overlayPath: String
): void throws String {
  if (!hasPathSuffix(overlayPath, ".zbuild.json")) {
    throw "generated build overlays must use the .zbuild.json extension";
  }
  const normalized = normalizedModulePath(overlayPath);
  if (!fs.exists(normalized) || fs.isDirectory(normalized)) {
    throw `generated build overlay "${normalized}" does not exist`;
  }
  const canonical = try canonicalModulePath(normalized);
  const overlayDirectory = directoryName(canonical);
  const source = try fs.readText(canonical);
  let cursor = JsonCursor({ path: copy canonical, source, offset: 0 });
  let foundVersion = false;
  let foundModules = false;
  try expectByte(inout cursor, 123, "a JSON object");
  skipWhitespace(inout cursor);
  if (
    cursor.offset < cursor.source.byteLength
    && cursor.source.byteAt(cursor.offset) == 125
  ) {
    cursor.offset = cursor.offset + 1;
  } else {
    while (true) {
      const key = try parseJsonString(inout cursor);
      try expectByte(inout cursor, 58, "\":\"");
      if (key == "schemaVersion") {
        skipWhitespace(inout cursor);
        if (
          cursor.offset >= cursor.source.byteLength
          || cursor.source.byteAt(cursor.offset) != 49
        ) {
          throw jsonError(cursor, "generated build overlay schemaVersion must be 1");
        }
        cursor.offset = cursor.offset + 1;
        foundVersion = true;
      } else if (key == "modules") {
        try parseGeneratedModules(
          inout cursor,
          overlayDirectory,
          inout config
        );
        foundModules = true;
      } else if (key == "callAdapters") {
        try parseGeneratedCallAdapters(
          inout cursor,
          overlayDirectory,
          inout config
        );
      } else {
        throw jsonError(
          cursor,
          `generated build overlay contains unknown field "${key}"`
        );
      }
      skipWhitespace(inout cursor);
      if (
        cursor.offset < cursor.source.byteLength
        && cursor.source.byteAt(cursor.offset) == 44
      ) {
        cursor.offset = cursor.offset + 1;
        continue;
      }
      try expectByte(inout cursor, 125, "\"}\"");
      break;
    }
  }
  skipWhitespace(inout cursor);
  if (cursor.offset != cursor.source.byteLength) {
    throw jsonError(cursor, "unexpected text after the generated build overlay");
  }
  if (!foundVersion) {
    throw jsonError(cursor, "generated build overlay schemaVersion must be 1");
  }
  if (!foundModules) {
    throw jsonError(cursor, "generated build overlay modules must be an object");
  }
  for (const adapter of config.generatedCallAdapters) {
    let foundModule = false;
    for (const generated of config.generatedModules) {
      if (generated.specifier == adapter.adapterModule) foundModule = true;
    }
    if (!foundModule) {
      throw jsonError(
        cursor,
        `call adapter module "${adapter.adapterModule}" is not declared by this overlay`
      );
    }
  }
}

export function configuredProjectEntryPath(
  in config: NativeProjectConfig
): String throws String {
  let manifestPath = "";
  match (in config.manifestPath) {
    some(path) => manifestPath = copy path;
    none => throw "project mode requires a z.json manifest";
  }
  let entry = "";
  match (in config.entry) {
    some(found) => entry = copy found;
    none => match (in config.libraryEntry) {
      some(found) => entry = copy found;
      none => throw `${manifestPath}:1:1: error: z.json requires target.entry or library.entry`;
    }
  }
  return configuredPath(config.directory, entry);
}

// What a package offers, by the names importers use: its entry, then each of
// its `library.exports`.
export function packageExports(in config: NativeProjectConfig): Array<NativeSourceImport> {
  let exports = Array<NativeSourceImport>();
  if (!config.libraryConfigured) return exports;
  const name = match (in config.packageName) {
    some(text) => copy text;
    none => "";
  };
  let specifiers = Array<String>(copy name);
  for (const exported of config.libraryExports) {
    specifiers.push(`${name}${exported.specifier.copyBytes(1, exported.specifier.byteLength)}`);
  }
  for (const specifier of specifiers) {
    for (const imported of config.sourceImports) {
      if (imported.specifier == specifier) exports.push(copy imported);
    }
  }
  return exports;
}

export function loadProjectConfig(
  in entryPath: String
): NativeProjectConfig throws String {
  const entryDirectory = directoryName(entryPath);
  let directory = copy entryDirectory;
  while (true) {
    const candidate = normalizedModulePath(`${directory}/z.json`);
    if (fs.exists(candidate)) {
      const canonical = try canonicalModulePath(candidate);
      const source = try fs.readText(canonical);
      let config = try parseProjectManifest(canonical, directory, source);
      try validateProjectConfig(inout config);
      return config;
    }
    const parent = directoryName(directory);
    if (parent == directory) {
      let config = emptyProjectConfig();
      config.directory = copy entryDirectory;
      return config;
    }
    directory = move parent;
  }
  throw "project manifest search did not terminate";
}

export function appendProjectCompileArguments(
  in config: NativeProjectConfig,
  inout arguments: Array<String>
): void throws String {
  arguments.push("-I");
  arguments.push(copy config.directory);
  for (const directory of config.includeDirectories) {
    if (directory == config.directory) continue;
    arguments.push("-I");
    arguments.push(copy directory);
  }
  for (const define of config.defines) {
    arguments.push(`-D${define}`);
  }
  if (config.pthread) arguments.push("-pthread");
  match (in config.platform) {
    some(platform) => {
      if (platform != "macos") {
        throw `native deployment target flags are not implemented for ${platform}`;
      }
      match (in config.minimumVersion) {
        some(version) => {
          arguments.push(`-mmacosx-version-min=${version}`);
          // Z checks availability against the target; a deprecated declaration
          // is a Z diagnostic, not a C build failure, as in Stage 0.
          arguments.push("-Wno-deprecated-declarations");
        }
        none => {}
      }
    }
    none => {}
  }
}

export function appendProjectCompilerArguments(
  in config: NativeProjectConfig,
  inout arguments: Array<String>
): void throws String {
  try appendProjectCompileArguments(config, inout arguments);
  for (const directory of config.linkDirectories) {
    arguments.push(`-L${directory}`);
  }
  for (const library of config.linkLibraries) {
    arguments.push(`-l${library}`);
  }
  for (const framework of config.linkFrameworks) {
    arguments.push("-framework");
    arguments.push(copy framework);
  }
  // Windows has no runtime search path; its loader looks beside the program.
  if (compilerHostPlatform() != "windows") {
    for (const directory of config.runtimeSearchPaths) {
      arguments.push(`-Wl,-rpath,${directory}`);
    }
  }
}

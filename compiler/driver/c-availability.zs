// Which systems a C declaration exists on, from its availability attributes.

import { nativeSpellingHasWord } from "../frontend/foreign-contracts.zs";
import { isSpace, skipSpaces, wordEnd } from "./c-spelling.zs";
import { ClangNode } from "./clang-nodes.zs";
import { HeaderSources, headerSource, sourceText } from "./header-sources.zs";

export struct CAvailability {
  platform: Option<String> = Option<String>.none;
  introduced: Option<String> = Option<String>.none;
  deprecated: boolean = false;
  deprecatedVersion: Option<String> = Option<String>.none;
  obsoleted: Option<String> = Option<String>.none;
  unavailable: boolean = false;
  message: Option<String> = Option<String>.none;
}

// The end of a version such as `10.13` at `start`, or `start`.
function versionEnd(in text: String, start: usize): usize {
  let end = start;
  while (true) {
    const first = end;
    while (end < text.byteLength && text.byteAt(end) >= 48 && text.byteAt(end) <= 57) {
      end = end + 1;
    }
    if (end == first) return first > start ? first - 1 : start;
    if (end == text.byteLength || text.byteAt(end) != 46) return end;
    end = end + 1;
  }
}

// The start of the value in `name = value`, or none. `quoted` values start
// after their opening quote.
function valueStart(in text: String, in name: String, quoted: boolean): Option<usize> {
  let index: usize = 0;
  while (index < text.byteLength) {
    const end = wordEnd(text, index);
    if (end == index) {
      index = index + 1;
      continue;
    }
    const word = text.copyBytes(index, end);
    index = end;
    if (word != name) continue;
    let start = skipSpaces(text, end);
    if (start == text.byteLength || text.byteAt(start) != 61) continue;
    start = skipSpaces(text, start + 1);
    if (start == text.byteLength) continue;
    if (quoted) {
      if (text.byteAt(start) == 34) return Option.some(start + 1);
    } else if (versionEnd(text, start) > start) {
      return Option.some(start);
    }
  }
  return Option.none;
}

function namedVersion(in text: String, in name: String): Option<String> {
  match (valueStart(text, name, false)) {
    some(start) => { return Option.some(text.copyBytes(start, versionEnd(text, start))); }
    none => { return Option.none; }
  }
}

// The string literal that starts after a quote at `start`, escapes as written.
function quotedText(in text: String, start: usize): Option<String> {
  let index = start;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    if (byte == 34) return Option.some(text.copyBytes(start, index));
    index = byte == 92 ? index + 2 : index + 1;
  }
  return Option.none;
}

function firstQuotedText(in text: String): Option<String> {
  let index: usize = 0;
  while (index < text.byteLength) {
    if (text.byteAt(index) == 34) return quotedText(text, index + 1);
    index = index + 1;
  }
  return Option.none;
}

export function lowercase(in text: String): String {
  let bytes = Array<u8>();
  let index: usize = 0;
  while (index < text.byteLength) {
    const byte = text.byteAt(index);
    bytes.push(byte >= 65 && byte <= 90 ? byte + 32 : byte);
    index = index + 1;
  }
  return match (attempt String.fromBytes(bytes.slice(0, bytes.length))) {
    success(lowered) => lowered;
    failure(_) => copy text;
  };
}

// The text an attribute was written as.
function attributeText(
  inout sources: HeaderSources,
  in attribute: ClangNode,
  in declarationFile: String
): String {
  const named = attribute.begin.file.byteLength > 0 && attribute.begin.file.byteAt(0) != 60;
  const file = named ? copy attribute.begin.file : copy declarationFile;
  if (file.byteLength == 0) return "";
  const start = match (attribute.begin.offset) { some(offset) => offset; none => { return ""; } };
  const last = match (attribute.last.offset) { some(offset) => offset; none => { return ""; } };
  const length: usize = match (attribute.last.length) { some(length) => length; none => 1; };
  const source = headerSource(inout sources, file);
  const available = sources.texts[source].length;
  return sourceText(sources, source, start, last + length > available ? available : last + length);
}

// `availability(macos, introduced = 10.13, ...)`
function attributeAvailability(in text: String): Option<CAvailability> {
  let index: usize = 0;
  while (index < text.byteLength) {
    const end = wordEnd(text, index);
    const word = text.copyBytes(index, end);
    const open = skipSpaces(text, end);
    index = end == index ? index + 1 : end;
    if (word != "availability" || open == text.byteLength || text.byteAt(open) != 40) continue;
    const start = skipSpaces(text, open + 1);
    const platformEnd = wordEnd(text, start);
    const comma = skipSpaces(text, platformEnd);
    if (platformEnd == start || comma == text.byteLength || text.byteAt(comma) != 44) continue;
    let close = text.byteLength;
    while (close > comma && text.byteAt(close - 1) != 41) {
      close = close - 1;
    }
    if (close == comma) return Option.none;
    const platform = text.copyBytes(start, platformEnd);
    const body = text.copyBytes(comma + 1, close - 1);
    const deprecatedVersion = namedVersion(body, "deprecated");
    const message = match (valueStart(body, "message", true)) {
      some(quote) => quotedText(body, quote);
      none => Option<String>.none;
    };
    return Option.some(CAvailability({
      platform: Option.some(lowercase(platform)),
      introduced: namedVersion(body, "introduced"),
      deprecated: nativeSpellingHasWord(body, "deprecated"),
      deprecatedVersion: deprecatedVersion,
      obsoleted: namedVersion(body, "obsoleted"),
      unavailable: nativeSpellingHasWord(body, "unavailable"),
      message: message,
    }));
  }
  return Option.none;
}

// `API_AVAILABLE(macos(10.13), ios(11))`, `API_DEPRECATED("why", macos(10.13, 14))`
// or `API_UNAVAILABLE(macos)`, written at `start` of `file`. With `_BEGIN` after
// the name, one is about everything up to its end.
function macroAvailability(inout sources: HeaderSources, in file: String, start: usize): Array<CAvailability> {
  let result = Array<CAvailability>();
  if (file.byteLength == 0) return result;
  const source = headerSource(inout sources, file);
  const length = sources.texts[source].length;
  if (start >= length) return result;
  const text = sourceText(sources, source, start, length - start > 4096 ? start + 4096 : length);
  const nameEnd = wordEnd(text, 0);
  const word = text.copyBytes(0, nameEnd);
  const name = word.endsWith("_BEGIN") ? word.copyBytes(0, nameEnd - 6) : copy word;
  const unavailable = name == "API_UNAVAILABLE";
  const deprecated = name == "API_DEPRECATED" || name == "API_DEPRECATED_WITH_REPLACEMENT";
  if (!unavailable && !deprecated && name != "API_AVAILABLE") return result;
  let message = Option<String>.none;
  let index = skipSpaces(text, nameEnd);
  if (index == text.byteLength || text.byteAt(index) != 40) return result;
  index = index + 1;
  while (index < text.byteLength && text.byteAt(index) != 41) {
    if (text.byteAt(index) == 34) {
      const quoted = quotedText(text, index + 1);
      match (in quoted) {
        some(words) => { index = index + words.byteLength + 2; }
        none => { return result; }
      }
      message = quoted;
      continue;
    }
    const platformEnd = wordEnd(text, index);
    if (platformEnd == index) {
      index = index + 1;
      continue;
    }
    const platform = text.copyBytes(index, platformEnd);
    index = skipSpaces(text, platformEnd);
    let versions = Array<String>();
    if (index < text.byteLength && text.byteAt(index) == 40) {
      while (index < text.byteLength && text.byteAt(index) != 41) {
        const version = skipSpaces(text, index + 1);
        versions.push(text.copyBytes(version, versionEnd(text, version)));
        index = version;
        while (index < text.byteLength && text.byteAt(index) != 41 && text.byteAt(index) != 44) {
          index = index + 1;
        }
      }
      index = index + 1;
    }
    if (!unavailable && versions.length == 0) continue;
    result.push(CAvailability({
      platform: Option.some(lowercase(platform)),
      introduced: versionAt(versions, 0),
      deprecated,
      deprecatedVersion: versionAt(versions, 1),
      unavailable,
      message: copy message,
    }));
  }
  return result;
}

function versionAt(in versions: Array<String>, index: usize): Option<String> {
  if (index >= versions.length || versions[index].byteLength == 0) return Option.none;
  return Option.some(copy versions[index]);
}

// `API_AVAILABLE(macos(10.13), ios(11))` before the declaration's semicolon,
// for a system whose headers expand it to nothing.
function writtenAvailability(
  inout sources: HeaderSources,
  in node: ClangNode,
  in declarationFile: String
): Array<CAvailability> {
  let result = Array<CAvailability>();
  const offset = match (node.location.offset) { some(offset) => offset; none => { return result; } };
  const source = headerSource(inout sources, declarationFile);
  const length = sources.texts[source].length;
  if (offset >= length) return result;
  let start = offset;
  while (start > 0 && sources.texts[source][start - 1] != 10) {
    start = start - 1;
  }
  let end = offset;
  while (end < length && sources.texts[source][end] != 59) {
    end = end + 1;
  }
  if (end == length || end - start > 4096) return result;
  const text = sourceText(sources, source, start, end);
  let index: usize = 0;
  while (index < text.byteLength) {
    const nameEnd = wordEnd(text, index);
    const name = text.copyBytes(index, nameEnd);
    index = nameEnd == index ? index + 1 : nameEnd;
    const open = skipSpaces(text, nameEnd);
    if (name != "API_AVAILABLE" || open == text.byteLength || text.byteAt(open) != 40) continue;
    let close = text.byteLength;
    while (close > open && isSpace(text.byteAt(close - 1))) {
      close = close - 1;
    }
    if (text.byteAt(close - 1) != 41) return result;
    index = open + 1;
    while (index < close) {
      const platformEnd = wordEnd(text, index);
      const platform = text.copyBytes(index, platformEnd);
      const paren = skipSpaces(text, platformEnd);
      index = platformEnd == index ? index + 1 : platformEnd;
      if (platform.byteLength == 0 || paren == text.byteLength || text.byteAt(paren) != 40) continue;
      const version = skipSpaces(text, paren + 1);
      const versionLast = versionEnd(text, version);
      const after = skipSpaces(text, versionLast);
      // The last `)` ends the whole text, as in `API_AVAILABLE(...) OTHER(2)`.
      if (versionLast == version || after + 1 >= close || text.byteAt(after) != 41) continue;
      result.push(CAvailability({
        platform: Option.some(lowercase(platform)),
        introduced: Option.some(text.copyBytes(version, versionLast)),
      }));
      index = after + 1;
    }
    return result;
  }
  return result;
}

export function declarationAvailability(
  inout sources: HeaderSources,
  in nodes: Array<ClangNode>,
  index: usize,
  in file: String
): Array<CAvailability> {
  let result = Array<CAvailability>();
  // Apple's macros keep the versions out of the attribute that clang points at,
  // and give an attribute for each system.
  let seen = Option<usize>.none;
  let child = index + 1;
  while (child < nodes[index].end) {
    if (nodes[child].kind == "UnavailableAttr" || nodes[child].kind == "DeprecatedAttr") {
      const text = attributeText(inout sources, nodes[child], file);
      result.push(CAvailability({
        deprecated: nodes[child].kind == "DeprecatedAttr",
        unavailable: nodes[child].kind == "UnavailableAttr",
        message: firstQuotedText(text),
      }));
    } else if (nodes[child].kind == "AvailabilityAttr") {
      const text = attributeText(inout sources, nodes[child], file);
      match (attributeAvailability(text)) {
        some(availability) => { result.push(availability); }
        none => {
          match (nodes[child].start) {
            some(start) => {
              const known = match (seen) { some(offset) => offset == start; none => false; };
              if (!known) {
                const items = macroAvailability(inout sources, file, start);
                for (const item of items) { result.push(copy item); }
              }
              seen = Option.some(start);
            }
            none => {}
          }
        }
      }
    }
    child = nodes[child].end;
  }
  if (result.length > 0 || file.byteLength == 0) return result;
  // What follows a class's name are its members.
  if (nodes[index].kind == "ObjCInterfaceDecl") return result;
  return writtenAvailability(inout sources, nodes[index], file);
}

// Whether a declaration must be used on the main thread.
export function runsOnMain(
  inout sources: HeaderSources,
  in nodes: Array<ClangNode>,
  index: usize,
  in file: String
): boolean {
  let child = index + 1;
  while (child < nodes[index].end) {
    if (nodes[child].kind == "SwiftAttrAttr") {
      const text = attributeText(inout sources, nodes[child], file);
      if (nativeSpellingHasWord(text, "UIActor") || nativeSpellingHasWord(text, "MainActor")) return true;
    }
    child = nodes[child].end;
  }
  return false;
}

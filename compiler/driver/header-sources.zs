// The text of the headers a declaration comes from. Clang's JSON gives an
// attribute's place but not what it says.

import fs from "std/fs";
import { Map } from "std/collections";

export struct HeaderSources {
  indices: Map<String, usize> = Map<String, usize>();
  texts: Array<Array<u8>> = Array<Array<u8>>();
}

// The index of a header's bytes. A header that can't be read has none.
export function headerSource(inout sources: HeaderSources, in path: String): usize {
  match (sources.indices.get(path)) {
    some(index) => { return index; }
    none => {}
  }
  const index = sources.texts.length;
  const read = attempt fs.readBytes(path);
  match (read) {
    success(bytes) => { sources.texts.push(bytes); }
    failure(_) => { sources.texts.push(Array<u8>()); }
  }
  sources.indices.set(copy path, index);
  return index;
}

// Bytes `start` to `end`, or an empty string when they aren't text. Clang
// counts bytes, and older system headers aren't all UTF-8.
export function sourceText(in sources: HeaderSources, source: usize, start: usize, end: usize): String {
  if (start >= end || end > sources.texts[source].length) return "";
  return match (attempt String.fromBytes(sources.texts[source].slice(start, end))) {
    success(text) => text;
    failure(_) => "";
  };
}

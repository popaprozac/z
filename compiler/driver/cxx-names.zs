// The namespaces of a C++ header, and the names C++ spells types with.

import { isSpace, textAfter, withoutQualifiers } from "./c-spelling.zs";
import { ClangNode } from "./clang-nodes.zs";

// The namespace that each node is in.
export struct CxxScopes {
  // Such as `geometry::inner`. The first one is the global namespace.
  paths: Array<String> = Array<String>("");
  // An index into `paths` for each node. C has none.
  ofNodes: Array<usize> = Array<usize>();
}

export function collectScopes(in nodes: Array<ClangNode>): CxxScopes {
  let scopes = CxxScopes({});
  // The namespaces around the node, by index into `paths`, and where they end.
  let open = Array<usize>(0);
  let ends = Array<usize>(nodes.length);
  let index: usize = 0;
  while (index < nodes.length) {
    while (ends.length > 1 && ends[ends.length - 1] <= index) {
      const closed = open.pop();
      const end = ends.pop();
    }
    const outer = open[open.length - 1];
    scopes.ofNodes.push(outer);
    if (nodes[index].kind == "NamespaceDecl" && nodes[index].name.byteLength > 0) {
      const path = nameIn(scopes.paths[outer], nodes[index].name);
      open.push(scopes.paths.length);
      ends.push(nodes[index].end);
      scopes.paths.push(path);
    }
    index = index + 1;
  }
  return scopes;
}

// The namespace a node is in, or an empty string for the global one.
export function scopePath(in scopes: CxxScopes, index: usize): String {
  return index < scopes.ofNodes.length ? copy scopes.paths[scopes.ofNodes[index]] : "";
}

export function nameIn(in path: String, in name: String): String {
  return path.byteLength > 0 ? `${path}::${name}` : copy name;
}

// The parts of a namespace's path, outermost first.
export function pathParts(in path: String): Array<String> {
  let parts = Array<String>();
  let start: usize = 0;
  let index: usize = 0;
  while (index < path.byteLength) {
    if (path.byteAt(index) != 58) {
      index = index + 1;
      continue;
    }
    parts.push(path.copyBytes(start, index));
    index = index + 2;
    start = index;
  }
  if (start < path.byteLength) parts.push(path.copyBytes(start, path.byteLength));
  return parts;
}

// The namespace around `path`, or an empty string.
export function outerPath(in path: String): String {
  let end = path.byteLength;
  while (end > 0) {
    end = end - 1;
    if (path.byteAt(end) == 58) return path.copyBytes(0, end - 1);
  }
  return "";
}

// The name that Z gives `name` in the namespace `path`: `geometry.Point`.
export function dottedName(in path: String, in name: String): String {
  const parts = pathParts(path);
  let dotted = "";
  for (const part of parts) {
    dotted = `${dotted}${part}.`;
  }
  return `${dotted}${name}`;
}

// The type that a spelling refers, points to or is, without `const`.
export function namedPart(in spelling: String): String {
  let end = spelling.byteLength;
  if (end > 0 && spelling.byteAt(end - 1) == 38) {
    end = end - 1;
    if (end > 0 && spelling.byteAt(end - 1) == 38) end = end - 1;
  } else if (end > 0 && spelling.byteAt(end - 1) == 42) {
    end = end - 1;
  }
  while (end > 0 && isSpace(spelling.byteAt(end - 1))) {
    end = end - 1;
  }
  const part = spelling.copyBytes(0, end);
  return withoutQualifiers(part);
}

function digitsEnd(in text: String, start: usize): usize {
  let index = start;
  while (index < text.byteLength && text.byteAt(index) >= 48 && text.byteAt(index) <= 57) {
    index = index + 1;
  }
  return index;
}

// The C name of one of the standard library's integer types, such as
// `std::int8_t`, or an empty string.
export function standardInteger(in name: String): String {
  const integer = textAfter(name, "std::");
  if (integer == "size_t" || integer == "ptrdiff_t") return integer;
  let width = textAfter(integer, "uint");
  if (width.byteLength == 0) width = textAfter(integer, "int");
  if (width == "ptr_t" || width == "max_t") return integer;
  const fast = textAfter(width, "_fast");
  const least = textAfter(width, "_least");
  if (fast.byteLength > 0) width = fast;
  if (least.byteLength > 0) width = least;
  const end = digitsEnd(width, 0);
  return end > 0 && width.copyBytes(end, width.byteLength) == "_t" ? integer : "";
}

// Where `part` starts last in `text`, or none.
export function lastPlace(in text: String, in part: String): Option<usize> {
  if (part.byteLength > text.byteLength) return Option.none;
  let start = text.byteLength - part.byteLength + 1;
  while (start > 0) {
    start = start - 1;
    let matched: usize = 0;
    while (matched < part.byteLength && text.byteAt(start + matched) == part.byteAt(matched)) {
      matched = matched + 1;
    }
    if (matched == part.byteLength) return Option.some(start);
  }
  return Option.none;
}

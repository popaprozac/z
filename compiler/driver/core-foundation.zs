// The C types that Apple's headers mark as objects, such as `CFStringRef`. Each
// is an Objective-C object when the program runs, so Z gives it that type.

import { Map } from "std/collections";
import { CHeader, functionParameters, hasChild, nodeSource } from "./c-header.zs";
import { BridgedType, BridgedTypes, bridgedName, plainSpelling, returnSpelling, skipSpaces, wordEnd } from "./c-spelling.zs";
import { ClangNode, hasFact } from "./clang-nodes.zs";
import { headerSource, sourceText } from "./header-sources.zs";
import { nativeSpellingHasWord } from "../frontend/foreign-contracts.zs";

// A struct's marks: `objc_bridge`, and `objc_bridge_mutable` for the typedef
// that doesn't point at a `const` one.
struct BridgeMarks {
  plain: String = "";
  mutable: String = "";
}

// The class that the mark `marked` gives a type: one of the compiler's own for
// `CF_BRIDGED_TYPE(id)`, which says that the object has no class to use.
function classOf(in marked: String, in typeName: String): String {
  return marked == "id" ? `ZObject_${typeName}` : copy marked;
}

// The name in the attribute `kind` of a declaration, such as `NSString` in
// `CF_BRIDGED_TYPE(NSString)`. Clang gives the attribute's place, not the name.
function markedName(inout header: CHeader, index: usize, in kind: String): String {
  let child = index + 1;
  while (child < header.nodes[index].end) {
    if (header.nodes[child].kind != kind) {
      child = header.nodes[child].end;
      continue;
    }
    const start = match (header.nodes[child].start) { some(offset) => offset; none => { return ""; } };
    const source = nodeSource(header.nodes[index]);
    if (source.line == 0) return "";
    const file = headerSource(inout header.sources, source.file);
    // Longer than any class name with its macro.
    const length = header.sources.texts[file].length;
    const text = sourceText(header.sources, file, start, start + 160 < length ? start + 160 : length);
    const open = skipSpaces(text, wordEnd(text, 0));
    if (open >= text.byteLength || text.byteAt(open) != 40) return "";
    const name = skipSpaces(text, open + 1);
    return text.copyBytes(name, wordEnd(text, name));
  }
  return "";
}

// `__CFString` in `const struct __CFString *`, or an empty string.
function pointedStruct(in spelling: String): String {
  const plain = plainSpelling(spelling);
  let start: usize = 0;
  if (plain.startsWith("const ")) start = 6;
  const tag = plain.copyBytes(start, wordEnd(plain, start));
  if (tag != "struct") return "";
  const name = skipSpaces(plain, start + 6);
  const end = wordEnd(plain, name);
  const star = skipSpaces(plain, end);
  if (end == name || star + 1 != plain.byteLength || plain.byteAt(star) != 42) return "";
  return plain.copyBytes(name, end);
}

// Whether only the compiler knows this class.
export function isClassless(in className: String): boolean {
  return className.startsWith("ZObject_");
}

function addBridgedType(
  inout bridged: BridgedTypes, in classes: Map<String, usize>, in name: String, in type_: BridgedType
): void {
  if (type_.className != "id" && !classes.has(type_.className)) {
    let known = false;
    for (const other of bridged.undeclared) {
      const earlier = match (bridged.types.get(other)) { some(found) => copy found.className; none => ""; };
      if (earlier == type_.className && !isClassless(earlier)) known = true;
    }
    if (!known) bridged.undeclared.push(copy name);
  }
  bridged.types.set(copy name, copy type_);
}

function collectBridgedTypes(inout header: CHeader, in classes: Map<String, usize>): BridgedTypes {
  let bridged = BridgedTypes({});
  let marks = Map<String, BridgeMarks>();
  // The typedef of a pointer to a `const` struct, which the other one extends.
  let plainTypes = Map<String, String>();
  let mutableNames = Array<String>();
  let mutableStructs = Array<String>();
  let index: usize = 0;
  while (index < header.nodes.length) {
    const name = copy header.nodes[index].name;
    const kind = view header.nodes[index].kind;
    if ((kind == "RecordDecl" || kind == "CXXRecordDecl") && name.byteLength > 0) {
      const plain = markedName(inout header, index, "ObjCBridgeAttr");
      const mutable = markedName(inout header, index, "ObjCBridgeMutableAttr");
      if (plain.byteLength > 0 || mutable.byteLength > 0) {
        let known = match (marks.get(name)) { some(found) => copy found; none => BridgeMarks({}); };
        if (known.plain.byteLength == 0) known.plain = plain;
        if (known.mutable.byteLength == 0) known.mutable = mutable;
        marks.set(copy name, known);
      }
    } else if (header.nodes[index].kind == "TypedefDecl" && !bridged.types.has(name)) {
      const written = plainSpelling(header.nodes[index].written);
      const own = markedName(inout header, index, "ObjCBridgeAttr");
      const structure = pointedStruct(written);
      const marked = match (marks.get(structure)) { some(found) => copy found; none => BridgeMarks({}); };
      if (own.byteLength > 0) {
        // `CFTypeRef`, a marked `void *`.
        const type_ = BridgedType({ className: own, node: index });
        addBridgedType(inout bridged, classes, name, type_);
      } else if (marked.mutable.byteLength > 0 && !written.startsWith("const ")) {
        const type_ = BridgedType({ className: classOf(marked.mutable, name), node: index });
        addBridgedType(inout bridged, classes, name, type_);
      } else if (marked.plain.byteLength > 0) {
        const type_ = BridgedType({ className: classOf(marked.plain, name), node: index });
        addBridgedType(inout bridged, classes, name, type_);
        if (written.startsWith("const ") && !plainTypes.has(structure)) plainTypes.set(copy structure, copy name);
      } else {
        // `typedef CVBufferRef CVPixelBufferRef;`
        const alias = match (bridged.types.get(written)) { some(found) => Option.some(copy found); none => Option<BridgedType>.none; };
        match (in alias) {
          some(found) => addBridgedType(inout bridged, classes, name, found);
          none => {}
        }
      }
      if (structure.byteLength > 0 && !written.startsWith("const ")) {
        mutableNames.push(copy name);
        mutableStructs.push(copy structure);
      }
    }
    index = index + 1;
  }
  // `CGMutablePathRef` comes before `CGPathRef`, which it extends.
  index = 0;
  while (index < mutableNames.length) {
    const parent = match (plainTypes.get(mutableStructs[index])) { some(found) => copy found; none => ""; };
    let type_ = match (bridged.types.get(mutableNames[index])) {
      some(found) => copy found;
      none => BridgedType({ className: "" });
    };
    if (parent.byteLength > 0 && isClassless(type_.className)) {
      type_.parent = parent;
      bridged.types.set(copy mutableNames[index], type_);
    }
    index = index + 1;
  }
  return bridged;
}

// Whether `name` holds `Create` or `Copy` as a word: Core Foundation's rule for
// a function that gives its caller the object.
function namesNewObject(in name: String): boolean {
  let index: usize = 0;
  while (index < name.byteLength) {
    const rest = name.copyBytes(index, name.byteLength);
    const length: usize = rest.startsWith("Create") ? 6 : rest.startsWith("Copy") ? 4 : 0;
    if (length > 0) {
      const next = length < rest.byteLength ? rest.byteAt(length) : u8(0);
      if (next < 97 || next > 122) return true;
    }
    index = index + 1;
  }
  return false;
}

// How ARC takes a result: `__bridge_transfer` for an object that is now the
// caller's, `__bridge` for one that isn't, or an empty string when the header
// doesn't say.
export function resultBridge(in nodes: Array<ClangNode>, index: usize): String {
  if (hasChild(nodes, index, "CFReturnsRetainedAttr")) return "__bridge_transfer";
  if (hasChild(nodes, index, "CFReturnsNotRetainedAttr")) return "__bridge";
  // An audited header follows the rule of names.
  if (hasChild(nodes, index, "CFAuditedTransferAttr")) {
    return namesNewObject(nodes[index].name) ? "__bridge_transfer" : "__bridge";
  }
  // A property's value stays the object's own, as does an inner pointer.
  if (
    nodes[index].kind == "ObjCPropertyDecl"
    || hasFact(nodes[index], "isImplicit")
    || hasChild(nodes, index, "ObjCReturnsInnerPointerAttr")
  ) return "__bridge";
  return "";
}

// `written` as the class it names, after how ARC takes the value, or an empty
// string. A result that the header doesn't call nonnull may be null.
function bridgedSpelling(in bridged: BridgedTypes, in written: String, in bridge: String, result: boolean): String {
  const name = bridgedName(bridged, written);
  const className = match (bridged.types.get(name)) { some(found) => copy found.className; none => { return ""; } };
  const nullable = nativeSpellingHasWord(written, "_Nullable")
    || nativeSpellingHasWord(written, "_Null_unspecified")
    || (result && !nativeSpellingHasWord(written, "_Nonnull"));
  const target = className == "id" ? "id" : `${className} *`;
  return `${bridge} ${target}${nullable ? " _Nullable" : ""}`;
}

// The marked type that C hands back through `SecStaticCodeRef _Nullable *`, or
// an empty string. C only reads through a pointer to a constant.
function filledName(in bridged: BridgedTypes, in written: String): String {
  if (nativeSpellingHasWord(written, "const")) return "";
  let at: usize = 0;
  while (at < written.byteLength && written.byteAt(at) != 42) {
    at = at + 1;
  }
  let index = at + 1;
  while (index < written.byteLength) {
    if (written.byteAt(index) == 42) return "";
    index = index + 1;
  }
  if (at == written.byteLength) return "";
  const object = written.copyBytes(0, at);
  const name = bridgedName(bridged, object);
  // shortcut: a `CFErrorRef *` leaves the function out, until it throws.
  return name == "CFErrorRef" ? "" : name;
}

// What such a parameter resolves to: `__bridge_fills`, how ARC takes the
// object, and its class. A function's name says nothing about an output.
function filledSpelling(in header: CHeader, parameter: usize): String {
  const name = filledName(header.bridged, header.nodes[parameter].written);
  const className = match (header.bridged.types.get(name)) {
    some(found) => copy found.className;
    none => { return ""; }
  };
  let bridge = "__bridge_unstated";
  if (hasChild(header.nodes, parameter, "CFReturnsRetainedAttr")) bridge = "__bridge_transfer";
  else if (hasChild(header.nodes, parameter, "CFReturnsNotRetainedAttr")) bridge = "__bridge";
  const target = className == "id" ? "id" : `${className} *`;
  return `__bridge_fills ${bridge} ${target} _Nullable`;
}

// Finds the marked types, and says of each C function's what it resolves to.
export function bridgeCoreFoundation(inout header: CHeader, in classes: Map<String, usize>): void {
  header.bridged = collectBridgedTypes(inout header, classes);
  let index: usize = 0;
  while (index < header.nodes.length) {
    if (header.nodes[index].kind == "FunctionDecl") {
      const returned = returnSpelling(header.nodes[index].written);
      let bridge = resultBridge(header.nodes, index);
      if (bridge.byteLength == 0) bridge = "__bridge_unstated";
      const result = bridgedSpelling(header.bridged, returned, bridge, true);
      if (result.byteLength > 0) header.nodes[index].canonical = `${result} (`;
      const parameters = functionParameters(header.nodes, index);
      for (const parameter of parameters) {
        const written = copy header.nodes[parameter].written;
        const taken = hasChild(header.nodes, parameter, "CFConsumedAttr") ? "__bridge_retained" : "__bridge";
        let resolved = bridgedSpelling(header.bridged, written, taken, false);
        if (resolved.byteLength == 0) resolved = filledSpelling(header, parameter);
        if (resolved.byteLength > 0) header.nodes[parameter].canonical = resolved;
      }
    }
    index = index + 1;
  }
}

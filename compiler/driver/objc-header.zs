// The classes and protocols an Objective-C header declares.

import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { declarationAvailability } from "./c-availability.zs";
import {
  CConstant,
  CHeader,
  CSource,
  addConstant,
  appendAvailability,
  appendFlag,
  appendName,
  appendNumber,
  appendSource,
  appendText,
  appendThread,
  functionParameters,
  hasChild,
  nodeSource
} from "./c-header.zs";
import { BridgedType, bridgedName, skipSpaces, wordEnd } from "./c-spelling.zs";
import { ClangNode, hasFact } from "./clang-nodes.zs";
import { bridgeCoreFoundation, isClassless, resultBridge } from "./core-foundation.zs";
import { headerSource, sourceText } from "./header-sources.zs";
import { trimmedNativeSpelling } from "../frontend/foreign-contracts.zs";
import { ObjCType, objcType, protocolQualifiers, statesNullability } from "./objc-spelling.zs";

// Classes or protocols, in the order their names first appear. A name's node is
// its fullest declaration, as `@class Name;` also declares one.
struct ObjCNames {
  indices: Map<String, usize> = Map<String, usize>();
  nodes: Array<usize> = Array<usize>();
}

export struct ObjCHeader {
  classes: ObjCNames = ObjCNames({});
  protocols: ObjCNames = ObjCNames({});
  categories: Array<usize> = Array<usize>();
}

// The methods and properties a class has, its categories' and protocols' too.
struct ObjCMembers {
  nodes: Array<usize> = Array<usize>();
  // Whether each one only comes from an optional protocol requirement.
  optional: Array<boolean> = Array<boolean>();
  indices: Map<String, usize> = Map<String, usize>();
  protocols: Map<String, usize> = Map<String, usize>();
}

function nameIndex(in names: ObjCNames, in name: String): usize {
  return match (names.indices.get(name)) {
    some(index) => index;
    none => names.nodes.length;
  };
}

function addName(inout names: ObjCNames, in nodes: Array<ClangNode>, index: usize): void {
  const known = nameIndex(names, nodes[index].name);
  if (known == names.nodes.length) {
    names.indices.set(copy nodes[index].name, known);
    names.nodes.push(index);
  } else if (nodes[index].children > nodes[names.nodes[known]].children) {
    names.nodes[known] = index;
  }
}

// Collects the header's classes and protocols, and adds the objects it
// declares, such as `extern NSString * const NSCocoaErrorDomain`, to its
// constants.
export function collectObjectiveC(inout header: CHeader): ObjCHeader {
  let result = ObjCHeader({});
  let index: usize = 0;
  while (index < header.nodes.length) {
    if (header.nodes[index].name.byteLength > 0) {
      if (header.nodes[index].kind == "ObjCInterfaceDecl") {
        addName(inout result.classes, header.nodes, index);
      } else if (header.nodes[index].kind == "ObjCProtocolDecl") {
        addName(inout result.protocols, header.nodes, index);
      }
    }
    if (header.nodes[index].kind == "ObjCCategoryDecl") result.categories.push(index);
    index = index + 1;
  }
  bridgeCoreFoundation(inout header, result.classes.indices);
  index = 0;
  while (index < header.nodes.length) {
    if (header.nodes[index].kind == "VarDecl" && header.nodes[index].storage == "extern") {
      if (addBridgedConstant(inout header, index)) {
        index = index + 1;
        continue;
      }
      const type_ = nodeType(header, result.classes, "", index);
      if (type_.object) {
        const constant = CConstant({
          name: copy header.nodes[index].name,
          typeName: copy type_.name,
          sourceKind: "variable",
          source: nodeSource(header.nodes[index]),
        });
        addConstant(inout header, constant);
      }
    }
    index = index + 1;
  }
  return result;
}

// Adds `extern const CFStringRef kSecClass`, which C hands over as the object it
// is, and says whether this was one.
function addBridgedConstant(inout header: CHeader, index: usize): boolean {
  const name = bridgedName(header.bridged, header.nodes[index].written);
  const className = match (header.bridged.types.get(name)) {
    some(found) => copy found.className;
    none => { return false; }
  };
  // shortcut: a constant that may be any object is left out, as an `id` one is.
  if (className == "id") return true;
  const target = isClassless(className) ? "id" : `${className} *`;
  const constant = CConstant({
    name: copy header.nodes[index].name,
    native: `((__bridge ${target})${header.nodes[index].name})`,
    typeName: `${header.moduleName}.${className}`,
    sourceKind: "variable",
    source: nodeSource(header.nodes[index]),
  });
  addConstant(inout header, constant);
  return true;
}

function nodeType(in header: CHeader, in classes: ObjCNames, in receiver: String, index: usize): ObjCType {
  const node = view header.nodes[index];
  const parameter = node.kind == "ParmVarDecl";
  let type_ = objcType(header, classes.indices, receiver, node.written, node.canonical, parameter);
  if (!type_.bridged) return type_;
  let bridge = "__bridge";
  if (!parameter) bridge = resultBridge(header.nodes, index);
  else if (hasChild(header.nodes, index, "CFConsumedAttr")) bridge = "__bridge_retained";
  type_.native = `${bridge} ${type_.native}`;
  // Nothing says whether the caller has to release it.
  if (bridge.byteLength == 0) type_.name = "";
  return type_;
}

function isMethod(in node: ClangNode): boolean {
  return node.kind == "ObjCMethodDecl" && node.name.byteLength > 0 && node.written.byteLength > 0;
}

function isProperty(in node: ClangNode): boolean {
  return node.kind == "ObjCPropertyDecl" && node.name.byteLength > 0 && node.written.byteLength > 0;
}

function memberKey(in node: ClangNode): String {
  const own = node.kind == "ObjCMethodDecl" ? hasFact(node, "instance") : hasFact(node, "class");
  return `${node.kind}:${own}:${node.name}`;
}

// Whether `word` is written at `start`, and ends there.
function writtenAt(in bytes: Array<u8>, start: usize, in word: String): boolean {
  if (start + word.byteLength > bytes.length) return false;
  let index: usize = 0;
  while (index < word.byteLength) {
    if (bytes[start + index] != word.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

// Whether a class that adopts the protocol must have a member: whichever of
// `@required` and `@optional` comes last before it says so.
function isRequired(inout header: CHeader, protocol: usize, member: usize): boolean {
  const owner = nodeSource(header.nodes[protocol]);
  const source = nodeSource(header.nodes[member]);
  if (owner.line == 0 || source.line == 0 || owner.file != source.file) return true;
  if (header.nodes[protocol].expanded || header.nodes[member].expanded) return true;
  const first = match (header.nodes[protocol].location.offset) { some(offset) => offset; none => { return true; } };
  const last = match (header.nodes[member].location.offset) { some(offset) => offset; none => { return true; } };
  const text = headerSource(inout header.sources, owner.file);
  if (last < first || last > header.sources.texts[text].length) return true;
  let index = last;
  while (index > first) {
    index = index - 1;
    if (header.sources.texts[text][index] != 64) continue;
    if (writtenAt(header.sources.texts[text], index, "@optional")) return false;
    if (writtenAt(header.sources.texts[text], index, "@required")) return true;
  }
  return true;
}

function addMember(inout members: ObjCMembers, in nodes: Array<ClangNode>, index: usize, optional: boolean): void {
  const key = memberKey(nodes[index]);
  if (!members.indices.has(key)) members.indices.set(key, members.nodes.length);
  members.nodes.push(index);
  members.optional.push(optional);
}

function addOwnMembers(inout members: ObjCMembers, in nodes: Array<ClangNode>, owner: usize): void {
  let child = owner + 1;
  while (child < nodes[owner].end) {
    if (nodes[child].kind == "ObjCMethodDecl" || nodes[child].kind == "ObjCPropertyDecl") {
      addMember(inout members, nodes, child, false);
    }
    child = nodes[child].end;
  }
}

// Adds what a protocol asks for and the class doesn't declare. An optional
// method stays marked: a class can override it, but may not have it.
function addProtocolMembers(
  inout members: ObjCMembers,
  inout header: CHeader,
  in objc: ObjCHeader,
  in name: String
): void {
  if (members.protocols.has(name)) return;
  members.protocols.set(copy name, 0);
  const known = nameIndex(objc.protocols, name);
  if (known == objc.protocols.nodes.length) return;
  const protocol = objc.protocols.nodes[known];
  let child = protocol + 1;
  while (child < header.nodes[protocol].end) {
    const property = header.nodes[child].kind == "ObjCPropertyDecl";
    if (property || header.nodes[child].kind == "ObjCMethodDecl") {
      const required = isRequired(inout header, protocol, child);
      const key = memberKey(header.nodes[child]);
      const at = match (members.indices.get(key)) { some(index) => index; none => members.nodes.length; };
      if (at == members.nodes.length) {
        if (required || !property) addMember(inout members, header.nodes, child, !required);
      } else if (required && members.optional[at]) {
        members.nodes[at] = child;
        members.optional[at] = false;
      }
    }
    child = header.nodes[child].end;
  }
  const inherited = copy header.nodes[protocol].protocols;
  for (const parent of inherited) {
    addProtocolMembers(inout members, inout header, objc, parent);
  }
}

function classMembers(inout header: CHeader, in objc: ObjCHeader, class_: usize): ObjCMembers {
  let owners = Array<usize>(class_);
  for (const category of objc.categories) {
    if (header.nodes[category].parent == header.nodes[class_].name) owners.push(category);
  }
  let members = ObjCMembers({});
  for (const owner of owners) {
    addOwnMembers(inout members, header.nodes, owner);
  }
  for (const owner of owners) {
    const protocols = copy header.nodes[owner].protocols;
    for (const protocol of protocols) {
      addProtocolMembers(inout members, inout header, objc, protocol);
    }
  }
  return members;
}

// `text` with a space for each comment.
function withoutComments(in text: String): String {
  let output = TextBuffer();
  let index: usize = 0;
  while (index < text.byteLength) {
    const next = index + 1 < text.byteLength ? text.byteAt(index + 1) : u8(0);
    if (text.byteAt(index) != 47 || next != 42 && next != 47) {
      let end = index + 1;
      while (end < text.byteLength && text.byteAt(end) != 47) {
        end = end + 1;
      }
      output.appendBytes(text, index, end);
      index = end;
      continue;
    }
    output.append(" ");
    index = index + 2;
    while (index < text.byteLength) {
      const byte = text.byteAt(index);
      if (next == 47 && byte == 10) break;
      index = index + 1;
      if (next == 42 && byte == 42 && index < text.byteLength && text.byteAt(index) == 47) {
        index = index + 1;
        break;
      }
    }
  }
  return output.finish();
}

// Whether `@property (nonnull, ...)` says `nonnull`.
function writesNonnull(in written: String): boolean {
  const text = withoutComments(written);
  let index: usize = 0;
  while (index < text.byteLength) {
    const end = wordEnd(text, index + 1);
    const open = skipSpaces(text, end);
    const property = text.byteAt(index) == 64 && text.copyBytes(index + 1, end) == "property";
    index = index + 1;
    if (!property || open == text.byteLength || text.byteAt(open) != 40) continue;
    let start = open + 1;
    let at = start;
    while (at < text.byteLength) {
      const byte = text.byteAt(at);
      if (byte == 44 || byte == 41) {
        const attribute = trimmedNativeSpelling(text, start, at);
        if (attribute == "nonnull") return true;
        start = at + 1;
      }
      if (byte == 41) return false;
      at = at + 1;
    }
    return false;
  }
  return false;
}

function setterName(in node: ClangNode): String {
  if (node.setter.byteLength > 0) return copy node.setter;
  const first = node.name.byteAt(0);
  let output = TextBuffer();
  output.append("set");
  if (first >= 97 && first <= 122) output.appendAscii(first - 32);
  else output.appendBytes(node.name, 0, 1);
  output.appendBytes(node.name, 1, node.name.byteLength);
  output.append(":");
  return output.finish();
}

function getterName(in node: ClangNode): String {
  return node.getter.byteLength > 0 ? copy node.getter : copy node.name;
}

// Puts back the nullability that clang leaves out of a property's type when it
// spells an availability macro there, as in `API_AVAILABLE NSButton *`. The
// property's own accessors have the same type.
function restoreNullability(inout header: CHeader, in members: Array<usize>): void {
  for (const property of members) {
    if (
      !isProperty(header.nodes[property])
      || !hasFact(header.nodes[property], "nullability")
      || statesNullability(header.nodes[property].written)
    ) continue;
    const source = nodeSource(header.nodes[property]);
    const start = match (header.nodes[property].start) { some(offset) => offset; none => usize(0); };
    const end = match (header.nodes[property].location.offset) { some(offset) => offset; none => usize(0); };
    let text = "";
    if (source.line > 0) {
      const file = headerSource(inout header.sources, source.file);
      text = sourceText(header.sources, file, start, end);
    }
    // Clang says there is one, not which. A macro can hide it here too, and
    // then a value that may be null is the safe answer.
    const suffix = writesNonnull(text) ? " _Nonnull" : " _Nullable";
    header.nodes[property].written = `${header.nodes[property].written}${suffix}`;
    const getter = getterName(header.nodes[property]);
    const setter = setterName(header.nodes[property]);
    const shared = hasFact(header.nodes[property], "class");
    for (const method of members) {
      if (
        !isMethod(header.nodes[method])
        || !hasFact(header.nodes[method], "isImplicit")
        || hasFact(header.nodes[method], "instance") == shared
      ) continue;
      if (header.nodes[method].name == getter) {
        header.nodes[method].written = `${header.nodes[method].written}${suffix}`;
      }
      if (header.nodes[method].name == setter) {
        const parameters = functionParameters(header.nodes, method);
        if (parameters.length > 0) {
          const parameter = parameters[0];
          header.nodes[parameter].written = `${header.nodes[parameter].written}${suffix}`;
        }
      }
    }
  }
}

// Who declares a method: the "interface" or "protocol" record it follows.
struct ObjCOwner {
  kind: String;
  index: usize;
  // The class, or an empty string for a protocol.
  className: String;
}

// Whether a method reports failure the way Cocoa does: an `NSError **` last,
// and `NO` or null when it fails. `NS_SWIFT_NOTHROW` says that a method with
// this shape doesn't.
function reportsError(
  in header: CHeader, index: usize, in returned: ObjCType, in last: ObjCType
): boolean {
  if (!last.filled || last.name != `${header.moduleName}.NSError`) return false;
  if (hasChild(header.nodes, index, "SwiftErrorAttr")) return false;
  return returned.name == "boolean" || (returned.object && returned.name.startsWith("__z_objc:nullable:"));
}

function appendMethod(
  inout output: TextBuffer,
  inout header: CHeader,
  in classes: ObjCNames,
  in owner: ObjCOwner,
  position: usize,
  index: usize,
  required: boolean
): void {
  const selector = copy header.nodes[index].name;
  let colon: usize = 0;
  while (colon < selector.byteLength && selector.byteAt(colon) != 58) {
    colon = colon + 1;
  }
  const baseName = selector.copyBytes(0, colon);
  const parameters = functionParameters(header.nodes, index);
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, index, file);
  const returned = nodeType(header, classes, owner.className, index);
  // A protocol says nothing about how the class that adopts it does this.
  const declared = owner.kind == "interface";
  output.append("J");
  appendText(inout output, owner.kind);
  appendNumber(inout output, owner.index);
  appendNumber(inout output, position);
  appendText(inout output, selector);
  appendText(inout output, baseName);
  appendFlag(inout output, hasFact(header.nodes[index], "instance"));
  appendFlag(inout output, returnsInstanceType(header.nodes[index]));
  appendFlag(inout output, declared && hasChild(header.nodes, index, "ObjCDesignatedInitializerAttr"));
  appendFlag(inout output, declared && hasChild(header.nodes, index, "ObjCRequiresSuperAttr"));
  appendFlag(inout output, declared && hasChild(header.nodes, index, "ObjCDirectAttr"));
  appendFlag(inout output, declared && hasChild(header.nodes, index, "NSConsumesSelfAttr"));
  appendFlag(inout output, declared && header.nodes[index].variadic);
  appendText(inout output, returned.native);
  appendText(inout output, returned.name);
  appendFlag(inout output, required);
  appendSource(inout output, source);
  appendThread(inout output, inout header, index, file);
  appendNumber(inout output, parameters.length);
  appendNumber(inout output, availability.length);
  // No parameter is a completion callback, its result or its error.
  output.append("000\n");
  let at: usize = 0;
  for (const parameter of parameters) {
    const type_ = nodeType(header, classes, owner.className, parameter);
    const protocols = protocolQualifiers(header.nodes[parameter].written, type_);
    output.append("K");
    appendText(inout output, owner.kind);
    appendNumber(inout output, owner.index);
    appendNumber(inout output, position);
    appendNumber(inout output, at);
    appendName(inout output, header.nodes[parameter].name);
    if (type_.object && type_.native == "id" && protocols.length > 0) {
      const qualified = `id<${joined(protocols)}>`;
      appendText(inout output, qualified);
    } else {
      appendText(inout output, type_.native);
    }
    if (type_.filled) {
      const failure = at + 1 == parameters.length && reportsError(header, index, returned, type_);
      const kind = failure ? "error" : "filled";
      const filled = `__z_objc:${kind}:${type_.name}`;
      appendText(inout output, filled);
    } else {
      appendText(inout output, type_.name);
    }
    appendFlag(inout output, declared && hasChild(header.nodes, parameter, "NSConsumedAttr"));
    appendNames(inout output, protocols);
    output.append("\n");
    at = at + 1;
  }
  at = 0;
  for (const item of availability) {
    output.append("V");
    appendText(inout output, owner.kind);
    appendNumber(inout output, owner.index);
    appendNumber(inout output, position);
    appendNumber(inout output, at);
    appendAvailability(inout output, item);
    output.append("\n");
    at = at + 1;
  }
}

function returnsInstanceType(in node: ClangNode): boolean {
  let index: usize = 0;
  while (index < node.written.byteLength) {
    const end = wordEnd(node.written, index);
    if (node.written.copyBytes(index, end) == "instancetype") return true;
    index = end == index ? index + 1 : end;
  }
  return false;
}

function joined(in names: Array<String>): String {
  let output = TextBuffer();
  let first = true;
  for (const name of names) {
    if (!first) output.append(", ");
    output.append(name);
    first = false;
  }
  return output.finish();
}

function appendNames(inout output: TextBuffer, in names: Array<String>): void {
  appendNumber(inout output, names.length);
  for (const name of names) {
    appendText(inout output, name);
  }
}

function propertyOwnership(in node: ClangNode): String {
  if (hasFact(node, "weak")) return "weak";
  if (hasFact(node, "copy")) return "copy";
  if (hasFact(node, "strong") || hasFact(node, "retain")) return "strong";
  if (hasFact(node, "unsafe_unretained")) return "unsafeUnretained";
  return hasFact(node, "assign") ? "assign" : "unspecified";
}

function appendProperty(
  inout output: TextBuffer,
  inout header: CHeader,
  in classes: ObjCNames,
  in owner: ObjCOwner,
  position: usize,
  index: usize
): void {
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, index, file);
  const type_ = nodeType(header, classes, owner.className, index);
  const fixed = hasFact(header.nodes[index], "readonly");
  const getter = getterName(header.nodes[index]);
  const setter = fixed ? "" : setterName(header.nodes[index]);
  output.append("R");
  appendNumber(inout output, owner.index);
  appendNumber(inout output, position);
  appendText(inout output, header.nodes[index].name);
  appendText(inout output, getter);
  appendName(inout output, setter);
  appendFlag(inout output, hasFact(header.nodes[index], "class"));
  appendFlag(inout output, fixed);
  const ownership = propertyOwnership(header.nodes[index]);
  appendText(inout output, ownership);
  appendText(inout output, type_.native);
  appendText(inout output, type_.name);
  const protocols = protocolQualifiers(header.nodes[index].written, type_);
  appendNames(inout output, protocols);
  appendSource(inout output, source);
  appendThread(inout output, inout header, index, file);
  appendNumber(inout output, availability.length);
  output.append("\n");
  let at: usize = 0;
  for (const item of availability) {
    output.append("W");
    appendNumber(inout output, owner.index);
    appendNumber(inout output, position);
    appendNumber(inout output, at);
    appendAvailability(inout output, item);
    output.append("\n");
    at = at + 1;
  }
}

function appendClass(inout output: TextBuffer, inout header: CHeader, in objc: ObjCHeader, classIndex: usize): void {
  const index = objc.classes.nodes[classIndex];
  const members = classMembers(inout header, objc, index);
  restoreNullability(inout header, members.nodes);
  let methods = Array<usize>();
  let required = Array<boolean>();
  let properties = Array<usize>();
  let member: usize = 0;
  while (member < members.nodes.length) {
    const node = members.nodes[member];
    if (isMethod(header.nodes[node])) {
      methods.push(node);
      required.push(!members.optional[member]);
    } else if (isProperty(header.nodes[node])) {
      properties.push(node);
    }
    member = member + 1;
  }
  const name = copy header.nodes[index].name;
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, index, file);
  output.append("I");
  appendNumber(inout output, classIndex);
  appendText(inout output, name);
  appendText(inout output, `${header.moduleName}.${name}`);
  appendText(inout output, name);
  appendName(inout output, header.nodes[index].parent);
  appendFlag(inout output, hasChild(header.nodes, index, "ObjCSubclassingRestrictedAttr"));
  appendSource(inout output, source);
  appendThread(inout output, inout header, index, file);
  appendNumber(inout output, methods.length);
  appendNumber(inout output, properties.length);
  appendNumber(inout output, availability.length);
  for (const item of availability) {
    appendAvailability(inout output, item);
  }
  output.append("\n");
  const owner = ObjCOwner({ kind: "interface", index: classIndex, className: name });
  let at: usize = 0;
  while (at < methods.length) {
    appendMethod(inout output, inout header, objc.classes, owner, at, methods[at], required[at]);
    at = at + 1;
  }
  at = 0;
  while (at < properties.length) {
    appendProperty(inout output, inout header, objc.classes, owner, at, properties[at]);
    at = at + 1;
  }
}

function appendProtocol(
  inout output: TextBuffer,
  inout header: CHeader,
  in objc: ObjCHeader,
  protocolIndex: usize
): void {
  const index = objc.protocols.nodes[protocolIndex];
  let members = Array<usize>();
  let methods = Array<usize>();
  let child = index + 1;
  while (child < header.nodes[index].end) {
    members.push(child);
    if (isMethod(header.nodes[child])) methods.push(child);
    child = header.nodes[child].end;
  }
  restoreNullability(inout header, members);
  const name = copy header.nodes[index].name;
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  output.append("Q");
  appendNumber(inout output, protocolIndex);
  appendText(inout output, name);
  appendText(inout output, `${header.moduleName}.${name}`);
  appendText(inout output, name);
  appendNames(inout output, header.nodes[index].protocols);
  appendSource(inout output, source);
  appendThread(inout output, inout header, index, file);
  appendNumber(inout output, methods.length);
  output.append("\n");
  const owner = ObjCOwner({ kind: "protocol", index: protocolIndex, className: "" });
  let at: usize = 0;
  while (at < methods.length) {
    const required = isRequired(inout header, index, methods[at]);
    appendMethod(inout output, inout header, objc.classes, owner, at, methods[at], required);
    at = at + 1;
  }
}

// Writes a class that the header doesn't declare, which only has a name.
function appendUndeclaredClass(inout output: TextBuffer, in header: CHeader, in name: String, classIndex: usize): void {
  const type_ = match (header.bridged.types.get(name)) {
    some(found) => copy found;
    none => BridgedType({ className: copy name });
  };
  const classless = isClassless(type_.className);
  const exportName = classless ? copy name : copy type_.className;
  const parent = classless ? copy type_.parent : "";
  output.append("I");
  appendNumber(inout output, classIndex);
  appendText(inout output, exportName);
  appendText(inout output, `${header.moduleName}.${type_.className}`);
  appendText(inout output, type_.className);
  appendName(inout output, parent);
  appendFlag(inout output, true);
  // Without a place, C needs a declaration of the class.
  const source = classless ? nodeSource(header.nodes[type_.node]) : CSource({});
  appendSource(inout output, source);
  output.append("0");
  appendNumber(inout output, 0);
  appendNumber(inout output, 0);
  appendNumber(inout output, 0);
  output.append("\n");
}

// `CFStringRef`, another name for `NSString`. Its export name isn't its class's.
function appendClassAlias(inout output: TextBuffer, in header: CHeader, in name: String, in type_: BridgedType, classIndex: usize): void {
  output.append("I");
  appendNumber(inout output, classIndex);
  appendText(inout output, name);
  appendText(inout output, `${header.moduleName}.${name}`);
  appendText(inout output, type_.className);
  appendName(inout output, "");
  appendFlag(inout output, false);
  const source = nodeSource(header.nodes[type_.node]);
  appendSource(inout output, source);
  output.append("0");
  appendNumber(inout output, 0);
  appendNumber(inout output, 0);
  appendNumber(inout output, 0);
  output.append("\n");
}

// Writes the header's protocols, then its classes, then other names for them.
export function appendObjectiveC(inout output: TextBuffer, inout header: CHeader, in objc: ObjCHeader): void {
  let classes = TextBuffer();
  let index: usize = 0;
  while (index < objc.classes.nodes.length) {
    appendClass(inout classes, inout header, objc, index);
    index = index + 1;
  }
  const undeclared = copy header.bridged.undeclared;
  for (const name of undeclared) {
    appendUndeclaredClass(inout classes, header, name, index);
    index = index + 1;
  }
  for (const { key, value } of header.bridged.types) {
    if (isClassless(value.className)) continue;
    appendClassAlias(inout classes, header, key, value, index);
    index = index + 1;
  }
  index = 0;
  while (index < objc.protocols.nodes.length) {
    appendProtocol(inout output, inout header, objc, index);
    index = index + 1;
  }
  const written = classes.finish();
  output.append(written);
}

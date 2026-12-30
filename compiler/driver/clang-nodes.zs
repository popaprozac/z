// Reads the JSON that `clang -ast-dump=json` prints, as it arrives, into a flat
// list of the nodes a header's declarations need.

import { TextBuffer } from "std/text";
import { programOutput } from "./program-output.zs";

// Where clang places a node. It leaves out a file or line that repeats the last
// one it printed; `file` is then empty and `line` 0.
export struct ClangLocation {
  file: String = "";
  line: usize = 0;
  column: usize = 0;
  offset: Option<usize> = Option<usize>.none;
  length: Option<usize> = Option<usize>.none;
}

export struct ClangNode {
  kind: String = "";
  id: String = "";
  name: String = "";
  // The type as written, and what it resolves to when clang says so.
  written: String = "";
  canonical: String = "";
  tag: String = "";
  // What a C++ `public:` or `private:` gives the members after it.
  access: String = "";
  storage: String = "";
  variadic: boolean = false;
  // The id of the enum that a typedef's type declares.
  ownedEnum: String = "";
  // The id of the struct or union without a name that it declares.
  ownedRecord: String = "";
  // An enum's fixed underlying type.
  underlying: String = "";
  // The expansion of a location inside a macro.
  location: ClangLocation = ClangLocation({});
  // The first and last token, where a macro spells them.
  begin: ClangLocation = ClangLocation({});
  last: ClangLocation = ClangLocation({});
  // Whether a macro spells the location.
  expanded: boolean = false;
  // Where the declaration starts, outside any macro.
  start: Option<usize> = Option<usize>.none;
  // What clang says is true of a class's member, such as `instance`,
  // `readonly` or `explicitlyDeleted`.
  facts: Array<String> = Array<String>();
  // The superclass of an Objective-C class, or the class a category extends.
  parent: String = "";
  protocols: Array<String> = Array<String>();
  getter: String = "";
  setter: String = "";
  // The file clang was reading.
  file: String = "";
  // How many children clang lists, those left out here included.
  children: usize = 0;
  // The index after this node's last descendant.
  end: usize = 0;
}

struct JsonInput {
  chunk: String = "";
  at: usize = 0;
  // The file named last.
  file: String = "";
}

struct ClangPlace {
  expansion: Option<ClangLocation> = Option<ClangLocation>.none;
  spelling: Option<ClangLocation> = Option<ClangLocation>.none;
  plain: ClangLocation = ClangLocation({});
}

function fillInput(inout input: JsonInput): void throws String {
  input.chunk = programOutput();
  input.at = 0;
  if (input.chunk.byteLength == 0) throw "clang's description of the header ended early";
}

function nextByte(inout input: JsonInput): u8 throws String {
  if (input.at == input.chunk.byteLength) try fillInput(inout input);
  const byte = input.chunk.byteAt(input.at);
  input.at = input.at + 1;
  return byte;
}

// The next byte that isn't a space.
function nextToken(inout input: JsonInput): u8 throws String {
  while (true) {
    const byte = try nextByte(inout input);
    if (byte > 32) return byte;
  }
}

function hexValue(byte: u8): u32 {
  if (byte >= 97) return u32(byte - 87);
  if (byte >= 65) return u32(byte - 55);
  return u32(byte - 48);
}

// The rest of a string whose opening quote was read.
function readText(inout input: JsonInput): String throws String {
  let text = TextBuffer();
  let start = input.at;
  while (true) {
    if (input.at == input.chunk.byteLength) {
      text.appendBytes(input.chunk, start, input.at);
      try fillInput(inout input);
      start = 0;
    }
    const byte = input.chunk.byteAt(input.at);
    if (byte == 34) {
      text.appendBytes(input.chunk, start, input.at);
      input.at = input.at + 1;
      return text.finish();
    }
    if (byte != 92) {
      input.at = input.at + 1;
      continue;
    }
    text.appendBytes(input.chunk, start, input.at);
    input.at = input.at + 1;
    const escaped = try nextByte(inout input);
    if (escaped == 117) {
      let value: u32 = 0;
      let digits: usize = 0;
      while (digits < 4) {
        const digit = try nextByte(inout input);
        value = value * 16 + hexValue(digit);
        digits = digits + 1;
      }
      text.appendCodePoint(value);
    } else if (escaped == 110) {
      text.appendAscii(10);
    } else if (escaped == 116) {
      text.appendAscii(9);
    } else if (escaped == 114) {
      text.appendAscii(13);
    } else if (escaped == 98) {
      text.appendAscii(8);
    } else if (escaped == 102) {
      text.appendAscii(12);
    } else {
      text.appendAscii(escaped);
    }
    start = input.at;
  }
}

function skipText(inout input: JsonInput): void throws String {
  while (true) {
    const byte = try nextByte(inout input);
    if (byte == 34) return;
    if (byte == 92) try nextByte(inout input);
  }
}

// The rest of a value whose first byte was read.
function skipValue(inout input: JsonInput, first: u8): void throws String {
  if (first == 34) {
    try skipText(inout input);
    return;
  }
  if (first != 123 && first != 91) {
    while (true) {
      const byte = try nextByte(inout input);
      if (byte == 44 || byte == 125 || byte == 93) {
        input.at = input.at - 1;
        return;
      }
    }
  }
  let depth: usize = 1;
  while (depth > 0) {
    const byte = try nextByte(inout input);
    if (byte == 34) try skipText(inout input);
    else if (byte == 123 || byte == 91) depth = depth + 1;
    else if (byte == 125 || byte == 93) depth = depth - 1;
  }
}

function readNumber(inout input: JsonInput, first: u8): usize throws String {
  let value = usize(first - 48);
  while (true) {
    const byte = try nextByte(inout input);
    if (byte < 48 || byte > 57) {
      input.at = input.at - 1;
      return value;
    }
    value = value * 10 + usize(byte - 48);
  }
}

// The next key of an object, or an empty string at the object's end. Its value
// is next.
function nextKey(inout input: JsonInput): String throws String {
  let byte = try nextToken(inout input);
  if (byte == 44) byte = try nextToken(inout input);
  if (byte != 34) return "";
  const key = try readText(inout input);
  try nextToken(inout input);
  return key;
}

function readLocation(inout input: JsonInput): ClangPlace throws String {
  let place = ClangPlace({});
  let presumedLine: usize = 0;
  while (true) {
    const key = try nextKey(inout input);
    if (key.byteLength == 0) {
      if (presumedLine > 0) place.plain.line = presumedLine;
      return place;
    }
    const first = try nextToken(inout input);
    if (key == "expansionLoc" || key == "spellingLoc") {
      const inner = try readLocation(inout input);
      if (key == "expansionLoc") place.expansion = Option.some(copy inner.plain);
      else place.spelling = Option.some(copy inner.plain);
    } else if (key == "file") {
      place.plain.file = try readText(inout input);
    } else if (key == "line") {
      place.plain.line = try readNumber(inout input, first);
    } else if (key == "presumedLine") {
      presumedLine = try readNumber(inout input, first);
    } else if (key == "col") {
      place.plain.column = try readNumber(inout input, first);
    } else if (key == "offset") {
      place.plain.offset = Option.some(try readNumber(inout input, first));
    } else if (key == "tokLen") {
      place.plain.length = Option.some(try readNumber(inout input, first));
    } else {
      try skipValue(inout input, first);
    }
  }
}

function namesFile(in location: ClangLocation): boolean {
  return location.file.byteLength > 0 && location.file.byteAt(0) != 60;
}

// The file a place names, or an empty string when it repeats the last one.
function placeFile(in place: ClangPlace): String {
  match (in place.expansion) {
    some(location) => { if (namesFile(location)) return copy location.file; }
    none => {}
  }
  match (in place.spelling) {
    some(location) => { if (namesFile(location)) return copy location.file; }
    none => {}
  }
  return namesFile(place.plain) ? copy place.plain.file : "";
}

function expandedLocation(in place: ClangPlace): ClangLocation {
  match (in place.expansion) {
    some(location) => { return copy location; }
    none => {}
  }
  return spelledLocation(place);
}

function spelledLocation(in place: ClangPlace): ClangLocation {
  match (in place.spelling) {
    some(location) => { return copy location; }
    none => {}
  }
  return copy place.plain;
}

// A type as written, and what it resolves to when clang says so.
struct ClangType {
  written: String = "";
  canonical: String = "";
}

function readType(inout input: JsonInput): ClangType throws String {
  let type_ = ClangType({});
  while (true) {
    const key = try nextKey(inout input);
    if (key.byteLength == 0) return type_;
    const first = try nextToken(inout input);
    if (key == "qualType") type_.written = try readText(inout input);
    else if (key == "desugaredQualType") type_.canonical = try readText(inout input);
    else try skipValue(inout input, first);
  }
}

// The name in a reference to another declaration.
function readName(inout input: JsonInput, first: u8): String throws String {
  let name = "";
  if (first != 123) {
    try skipValue(inout input, first);
    return name;
  }
  while (true) {
    const key = try nextKey(inout input);
    if (key.byteLength == 0) return name;
    const value = try nextToken(inout input);
    if (key == "name") name = try readText(inout input);
    else try skipValue(inout input, value);
  }
}

function isMember(in node: ClangNode): boolean {
  return node.kind == "ObjCMethodDecl"
    || node.kind == "ObjCPropertyDecl"
    || node.kind == "CXXMethodDecl"
    || node.kind == "CXXConstructorDecl"
    || node.kind == "CXXDestructorDecl";
}

export function hasFact(in node: ClangNode, in fact: String): boolean {
  for (const known of node.facts) {
    if (known == fact) return true;
  }
  return false;
}

function isKept(in node: ClangNode): boolean {
  return node.kind == "TypedefDecl"
    || node.kind == "RecordDecl"
    || node.kind == "FieldDecl"
    || node.kind == "EnumDecl"
    || node.kind == "EnumConstantDecl"
    || node.kind == "VarDecl"
    || node.kind == "FunctionDecl"
    || node.kind == "ParmVarDecl"
    || node.kind == "AvailabilityAttr"
    || node.kind == "DeprecatedAttr"
    || node.kind == "UnavailableAttr"
    || node.kind == "SwiftAttrAttr"
    || node.kind == "FlagEnumAttr"
    || node.kind == "ObjCInterfaceDecl"
    || node.kind == "ObjCCategoryDecl"
    || node.kind == "ObjCProtocolDecl"
    || node.kind == "CXXRecordDecl"
    || node.kind == "AccessSpecDecl"
    || isMember(node)
    || node.kind == "ObjCDesignatedInitializerAttr"
    || node.kind == "ObjCRequiresSuperAttr"
    || node.kind == "ObjCDirectAttr"
    || node.kind == "ObjCSubclassingRestrictedAttr"
    || node.kind == "NSConsumesSelfAttr"
    || node.kind == "NSConsumedAttr"
    || node.kind == "SwiftErrorAttr"
    || node.kind == "ObjCBridgeAttr"
    || node.kind == "ObjCBridgeMutableAttr"
    || node.kind == "CFAuditedTransferAttr"
    || node.kind == "CFConsumedAttr"
    || node.kind == "CFReturnsRetainedAttr"
    || node.kind == "CFReturnsNotRetainedAttr"
    || node.kind == "ObjCReturnsInnerPointerAttr"
    || node.ownedEnum.byteLength > 0
    || node.ownedRecord.byteLength > 0;
}

// Notes the enum or the nameless struct that a type declares where it is
// written. Clang 22 marks the type itself; older ones name what it owns.
function ownTag(inout nodes: Array<ClangNode>, index: usize, in owned: Array<ClangNode>): void {
  if (owned.length == 0) return;
  if (owned[0].kind == "EnumDecl") {
    nodes[index].ownedEnum = copy owned[0].id;
  } else if (owned[0].name.byteLength == 0
    && (owned[0].kind == "RecordDecl" || owned[0].kind == "CXXRecordDecl")) {
    nodes[index].ownedRecord = copy owned[0].id;
  }
}

// Reads a node whose opening brace was read, then its children. A node nothing
// needs is kept only when a descendant is, so parents stay right.
function readNode(inout input: JsonInput, inout nodes: Array<ClangNode>): void throws String {
  const index = nodes.length;
  nodes.push(ClangNode({}));
  let declared = Array<ClangNode>();
  let filePlaced = false;
  let hasChildren = false;
  while (true) {
    const key = try nextKey(inout input);
    if (key.byteLength == 0) break;
    const first = try nextToken(inout input);
    if (key == "kind") {
      nodes[index].kind = try readText(inout input);
    } else if (key == "id") {
      nodes[index].id = try readText(inout input);
    } else if (key == "name") {
      nodes[index].name = try readText(inout input);
    } else if (key == "tagUsed") {
      nodes[index].tag = try readText(inout input);
    } else if (key == "access") {
      nodes[index].access = try readText(inout input);
    } else if (key == "storageClass") {
      nodes[index].storage = try readText(inout input);
    } else if (key == "variadic") {
      nodes[index].variadic = first == 116;
      try skipValue(inout input, first);
    } else if (key == "type" || key == "returnType") {
      const type_ = try readType(inout input);
      nodes[index].written = copy type_.written;
      nodes[index].canonical = copy type_.canonical;
    } else if (key == "fixedUnderlyingType") {
      const type_ = try readType(inout input);
      nodes[index].underlying = type_.canonical.byteLength > 0
        ? copy type_.canonical
        : copy type_.written;
    } else if (key == "ownedTagDecl") {
      let owned = Array<ClangNode>();
      try readNode(inout input, inout owned);
      ownTag(inout nodes, index, owned);
    } else if (key == "decl" && (nodes[index].kind == "RecordType" || nodes[index].kind == "EnumType")) {
      declared = Array<ClangNode>();
      try readNode(inout input, inout declared);
    } else if (key == "isTagOwned") {
      if (first == 116) ownTag(inout nodes, index, declared);
      try skipValue(inout input, first);
    } else if (key == "loc") {
      const place = try readLocation(inout input);
      const file = placeFile(place);
      if (file.byteLength > 0) {
        input.file = copy file;
        filePlaced = true;
      }
      nodes[index].location = expandedLocation(place);
      nodes[index].expanded = match (in place.expansion) { some(_) => true; none => false; };
    } else if (key == "range") {
      while (true) {
        const side = try nextKey(inout input);
        if (side.byteLength == 0) break;
        try nextToken(inout input);
        const place = try readLocation(inout input);
        if (side == "begin") {
          const file = placeFile(place);
          if (!filePlaced && file.byteLength > 0) input.file = copy file;
          nodes[index].begin = spelledLocation(place);
          const start = expandedLocation(place);
          nodes[index].start = start.offset;
        } else {
          nodes[index].last = spelledLocation(place);
        }
      }
    } else if (key == "inner") {
      hasChildren = true;
      nodes[index].file = copy input.file;
      while (true) {
        const child = try nextToken(inout input);
        if (child == 93) break;
        if (child == 123) {
          nodes[index].children = nodes[index].children + 1;
          try readNode(inout input, inout nodes);
        }
      }
    } else if (key == "super" || key == "interface") {
      nodes[index].parent = try readName(inout input, first);
    } else if (key == "getter") {
      nodes[index].getter = try readName(inout input, first);
    } else if (key == "setter") {
      nodes[index].setter = try readName(inout input, first);
    } else if (key == "protocols" && first == 91) {
      while (true) {
        const next = try nextToken(inout input);
        if (next == 93) break;
        if (next != 123) continue;
        const name = try readName(inout input, next);
        if (name.byteLength > 0) nodes[index].protocols.push(name);
      }
    } else {
      if (first == 116 && (isMember(nodes[index]) || key == "isImplicit")) nodes[index].facts.push(copy key);
      try skipValue(inout input, first);
    }
  }
  if (!hasChildren) nodes[index].file = copy input.file;
  if (index > 0 && nodes.length == index + 1 && !isKept(nodes[index])) {
    const unused = nodes.pop();
    return;
  }
  nodes[index].end = nodes.length;
}

// The nodes of the translation unit that the running clang describes. Each one
// comes before its descendants.
export function readClangNodes(): Array<ClangNode> throws String {
  let input = JsonInput({});
  let nodes = Array<ClangNode>();
  const first = try nextToken(inout input);
  if (first != 123) throw "clang did not describe the header";
  try readNode(inout input, inout nodes);
  return nodes;
}

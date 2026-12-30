// Reads what a C header declares, through clang, and writes it as the
// declaration file that foreign-declaration-protocol.zs decodes.

import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { namesWideText } from "../frontend/foreign-contracts.zs";
import { normalizedModulePath } from "../frontend/module-paths.zs";
import { CAvailability, declarationAvailability, runsOnMain } from "./c-availability.zs";
import {
  BridgedTypes,
  Typedefs,
  builtinTypeName,
  declaredSpelling,
  handleSpelling,
  neverNull,
  noteWideTypedef,
  plainSpelling,
  pointsToStruct,
  resolvedParameterSpelling,
  returnSpelling,
  setTypedef,
  textAfter,
  textSpelling,
  typedefTypeName,
  untypedSpelling,
  withoutQualifiers
} from "./c-spelling.zs";
import { ClangNode } from "./clang-nodes.zs";
import {
  CxxScopes,
  dottedName,
  lastPlace,
  nameIn,
  namedPart,
  outerPath,
  pathParts,
  scopePath,
  standardInteger
} from "./cxx-names.zs";
import { HeaderSources } from "./header-sources.zs";

// Where a declaration is written. Line 0 means clang doesn't say.
export struct CSource {
  file: String = "";
  line: usize = 0;
  column: usize = 0;
  length: usize = 0;
}

export struct CConstant {
  name: String;
  // What C writes for it, when that isn't its name.
  native: String = "";
  typeName: String;
  sourceKind: String;
  source: CSource;
}

// What a C++ class allows of its values, and on which threads.
export struct CxxLifecycle {
  copies: boolean = false;
  moves: boolean = false;
  cleansUp: boolean = false;
  transfers: boolean = false;
  shares: boolean = false;
  cleansUpAnywhere: boolean = false;
}

export struct CxxParameter {
  name: String;
  // The type as C++ spells it, and what it resolves to.
  spelling: String;
  resolved: String;
  // Its Z type when it is a number or a boolean.
  scalar: String;
}

export struct CxxMember {
  // `constructor`, `static` or `method`.
  role: String;
  name: String;
  native: String;
  returned: String;
  scalar: String;
  signature: String;
  variadic: boolean = false;
  // How a method takes its object: `in`, `inout` or `move`.
  receiver: String = "";
  node: usize;
  parameters: Array<CxxParameter>;
}

export struct CNamedType {
  kind: String;
  name: String;
  // How Z names it within the module, and how the header does. They differ
  // from `name` in a C++ namespace: `geometry.Point` and `geometry::Point`.
  qualified: String;
  native: String;
  // The Z type of a scalar, or of an enum's values.
  underlying: String = "";
  flags: boolean = false;
  layout: String = "";
  canonicalRecord: String = "";
  // Whether a struct has a field without a Z type.
  partial: boolean = false;
  // The COM interface that this one extends, and the constant that identifies
  // this one, or empty strings.
  parent: String = "";
  identity: String = "";
  // The enum or record that a typedef names, and the typedef itself.
  definition: usize = 0;
  node: usize;
  lifecycle: CxxLifecycle = CxxLifecycle({});
  members: Array<CxxMember> = Array<CxxMember>();
}

struct CFunction {
  name: String;
  // The namespace as Z names it.
  path: String;
  signatures: Array<String>;
  nodes: Array<usize>;
}

export struct CHeader {
  nodes: Array<ClangNode>;
  longWidth: usize;
  pointerWidth: usize;
  // The name the importing module gives the header.
  moduleName: String;
  // Records whose `.zd` contract gives them a cleanup function.
  resources: Array<String> = Array<String>();
  // Types whose `.zd` contract says that they extend another. One stays also
  // when the header only names its struct.
  children: Array<String> = Array<String>();
  // Objective-C classes whose objects several threads may use at once.
  sharedClasses: Array<String> = Array<String>();
  cPlusPlus: boolean = false;
  // The Swift module that wrote a C++ header, whose namespace is the module's.
  swiftModule: String = "";
  scopes: CxxScopes = CxxScopes({});
  typedefs: Typedefs = Typedefs({});
  // The C types that are Objective-C objects when the program runs.
  bridged: BridgedTypes = BridgedTypes({});
  types: Array<CNamedType> = Array<CNamedType>();
  // By each name that Z or the header gives a type.
  typeIndices: Map<String, usize> = Map<String, usize>();
  constants: Array<CConstant> = Array<CConstant>();
  constantIndices: Map<String, usize> = Map<String, usize>();
  sources: HeaderSources = HeaderSources({});
}

function indexOf(in indices: Map<String, usize>, in name: String, missing: usize): usize {
  return match (indices.get(name)) {
    some(index) => index;
    none => missing;
  };
}

export function nodeSource(in node: ClangNode): CSource {
  const named = node.location.file.byteLength > 0 && node.location.file.byteAt(0) != 60;
  const file = named ? copy node.location.file : copy node.file;
  if (file.byteLength == 0 || node.location.line == 0 || node.location.column == 0) return CSource({});
  const length = match (node.location.length) {
    some(length) => length;
    none => node.name.byteLength > 0 ? node.name.byteLength : usize(1);
  };
  return CSource({
    file: normalizedModulePath(file),
    line: node.location.line,
    column: node.location.column,
    length: length,
  });
}

export function hasChild(in nodes: Array<ClangNode>, index: usize, in kind: String): boolean {
  let child = index + 1;
  while (child < nodes[index].end) {
    if (nodes[child].kind == kind) return true;
    child = nodes[child].end;
  }
  return false;
}

function resolvedType(in node: ClangNode): String {
  return node.canonical.byteLength > 0 ? copy node.canonical : copy node.written;
}

export function addConstant(inout header: CHeader, constant: CConstant): void {
  const index = indexOf(header.constantIndices, constant.name, header.constants.length);
  if (index < header.constants.length) {
    header.constants[index] = constant;
    return;
  }
  header.constantIndices.set(copy constant.name, index);
  header.constants.push(constant);
}

// The enum that a typedef's own type declares, such as `typedef enum { A } B;`.
function ownedEnum(in header: CHeader, in enumsById: Map<String, usize>, index: usize): usize {
  let child = index + 1;
  while (child < header.nodes[index].end) {
    if (header.nodes[child].ownedEnum.byteLength > 0) {
      return indexOf(enumsById, header.nodes[child].ownedEnum, header.nodes.length);
    }
    child = header.nodes[child].end;
  }
  return header.nodes.length;
}

// C names the struct of `typedef struct { int x; } Point;` by its typedef. The
// first one gives the name, and one of a pointer to the struct gives none.
// Clang resolves the type to `Point` alone, so the result says which of these
// names are a C `struct` and which a `union`.
function nameRecords(inout header: CHeader): Map<String, String> {
  const missing = header.nodes.length;
  let unnamed = Map<String, usize>();
  let named = Map<String, String>();
  let index: usize = 0;
  while (index < missing) {
    const kind = copy header.nodes[index].kind;
    if ((kind == "RecordDecl" || kind == "CXXRecordDecl") && header.nodes[index].name.byteLength == 0) {
      unnamed.set(copy header.nodes[index].id, index);
    } else if (kind == "TypedefDecl") {
      let child = index + 1;
      while (child < header.nodes[index].end) {
        const record = indexOf(unnamed, header.nodes[child].ownedRecord, missing);
        if (record < missing && header.nodes[record].name.byteLength == 0) {
          const name = copy header.nodes[index].name;
          header.nodes[record].name = copy name;
          if (header.nodes[record].kind == "RecordDecl") named.set(name, copy header.nodes[record].tag);
        }
        child = header.nodes[child].end;
      }
    }
    index = index + 1;
  }
  return named;
}

export function collectTypedefs(inout header: CHeader): void {
  const named = nameRecords(inout header);
  const missing = header.nodes.length;
  let records = Map<String, usize>();
  let enums = Map<String, usize>();
  let enumsById = Map<String, usize>();
  let ownedEnums = Map<String, usize>();
  let index: usize = 0;
  while (index < missing) {
    const kind = copy header.nodes[index].kind;
    if (kind == "RecordDecl" && header.nodes[index].name.byteLength > 0) {
      const tag = copy header.nodes[index].tag;
      if ((tag == "struct" || tag == "union") && hasChild(header.nodes, index, "FieldDecl")) {
        records.set(copy header.nodes[index].name, index);
      }
    } else if (kind == "EnumDecl" && hasChild(header.nodes, index, "EnumConstantDecl")) {
      enumsById.set(copy header.nodes[index].id, index);
      if (header.nodes[index].name.byteLength > 0) enums.set(copy header.nodes[index].name, index);
    } else if (kind == "TypedefDecl") {
      const name = copy header.nodes[index].name;
      const target = resolvedType(header.nodes[index]);
      setTypedef(inout header.typedefs, name, target);
      const written = copy header.nodes[index].written;
      noteWideTypedef(inout header.typedefs, name, written);
      const owned = ownedEnum(header, enumsById, index);
      if (owned < missing) {
        const known = indexOf(ownedEnums, name, owned);
        if (known == owned || header.nodes[owned].children > header.nodes[known].children) {
          ownedEnums.set(name, owned);
        }
      }
    }
    index = index + 1;
  }

  index = 0;
  while (index < missing) {
    if (header.nodes[index].kind != "TypedefDecl") {
      index = index + 1;
      continue;
    }
    const name = copy header.nodes[index].name;
    const target = resolvedType(header.nodes[index]);
    let layout = "struct";
    let record = textAfter(target, "struct ");
    if (record.byteLength == 0) {
      record = textAfter(target, "union ");
      layout = "union";
    }
    if (record.byteLength == 0) {
      match (named.get(target)) {
        some(tag) => {
          record = copy target;
          layout = copy tag;
        }
        none => {}
      }
    }
    let enumName = textAfter(target, "enum ");
    if (enumName.byteLength == 0) enumName = textAfter(header.nodes[index].written, "enum ");
    const recordNode = record.byteLength > 0 ? indexOf(records, record, missing) : missing;
    let enumNode = missing;
    if (enumName.byteLength > 0) {
      enumNode = indexOf(enums, enumName, missing);
      if (enumNode == missing) enumNode = indexOf(ownedEnums, name, missing);
    }
    const scalar = typedefTypeName(name, target, header.longWidth, header.pointerWidth);
    let type_ = CNamedType({
      kind: "",
      name: copy name,
      qualified: copy name,
      native: copy name,
      node: index,
    });
    if (recordNode < missing) {
      type_.kind = "record";
      type_.definition = recordNode;
      type_.layout = layout;
      type_.canonicalRecord = record;
    } else if (record.byteLength > 0 && listed(header.children, name)) {
      type_.kind = "record";
      type_.definition = index;
      type_.layout = layout;
      type_.canonicalRecord = record;
    } else if (enumNode < missing) {
      type_.kind = "enum";
      type_.definition = enumNode;
      type_.flags = hasChild(header.nodes, enumNode, "FlagEnumAttr");
      type_.underlying = builtinTypeName(header.nodes[enumNode].underlying, header.longWidth);
      if (type_.underlying.byteLength == 0) type_.underlying = "i32";
    } else if (scalar.byteLength > 0 && scalar != "void" && name != "boolean") {
      // Windows' rpcndr.h names a type `boolean`. It means Z's, and as a type
      // of its own it would take the name from every C `bool`.
      type_.kind = "scalar";
      type_.underlying = scalar;
    }
    if (type_.kind.byteLength > 0) {
      const known = indexOf(header.typeIndices, name, header.types.length);
      if (known == header.types.length) {
        header.typeIndices.set(name, known);
        header.types.push(type_);
      } else if (definitionSize(header, type_) > definitionSize(header, header.types[known])) {
        // C++ allows a name once in each namespace and class.
        header.types[known] = type_;
      }
    }
    index = index + 1;
  }
}

function definitionSize(in header: CHeader, in type_: CNamedType): usize {
  return type_.kind == "scalar" ? 0 : header.nodes[type_.definition].children;
}

// Finds types by the names that Z and the header give them. With `shortNames`,
// also by a name alone when only one namespace has it.
export function indexTypes(inout header: CHeader, shortNames: boolean): void {
  let indices = Map<String, usize>();
  let uses = Map<String, usize>();
  let index: usize = 0;
  while (index < header.types.length) {
    const name = copy header.types[index].name;
    indices.set(copy header.types[index].native, index);
    indices.set(copy header.types[index].qualified, index);
    const used = indexOf(uses, name, 0);
    uses.set(name, used + 1);
    index = index + 1;
  }
  index = 0;
  while (shortNames && index < header.types.length) {
    const name = copy header.types[index].name;
    if (indexOf(uses, name, 0) == 1) indices.set(name, index);
    index = index + 1;
  }
  header.typeIndices = indices;
}

// The type that `name` means in the namespace `path`, or the number of types.
function namedType(in header: CHeader, in name: String, in path: String): usize {
  const missing = header.types.length;
  let found = indexOf(header.typeIndices, name, missing);
  let outer = copy path;
  while (found == missing && outer.byteLength > 0) {
    const inner = nameIn(outer, name);
    found = indexOf(header.typeIndices, inner, missing);
    outer = outerPath(outer);
  }
  return found;
}

// A type as a declaration in the namespace `path` spells it, with the names of
// the header's own types complete. A handle is one type with and without
// nullability: its contract says whether it may be null.
export function qualifiedSpelling(in header: CHeader, in spelling: String, in path: String): String {
  const declared = pointsToStruct(header.typedefs, spelling) ? plainSpelling(spelling) : declaredSpelling(spelling);
  if (!header.cPlusPlus) return declared;
  const plain = plainSpelling(spelling);
  const name = namedPart(plain);
  if (name.byteLength == 0 || header.typeIndices.has(name)) return declared;
  let full = standardInteger(name);
  if (full.byteLength == 0 || !header.typeIndices.has(full)) {
    full = "";
    let outer = copy path;
    while (full.byteLength == 0 && outer.byteLength > 0) {
      const inner = nameIn(outer, name);
      if (header.typeIndices.has(inner)) full = inner;
      outer = outerPath(outer);
    }
  }
  if (full.byteLength == 0) return declared;
  match (lastPlace(declared, name)) {
    some(start) => {
      const rest = declared.copyBytes(start + name.byteLength, declared.byteLength);
      return `${declared.copyBytes(0, start)}${full}${rest}`;
    }
    none => { return declared; }
  }
}

// The namespace of a node as the importing module names it.
export function modulePath(in header: CHeader, index: usize): String {
  const path = scopePath(header.scopes, index);
  if (header.swiftModule.byteLength == 0) return path;
  const inner = `${header.swiftModule}::`;
  return textAfter(path, inner);
}

// Whether a C++ value can be given away but not copied.
export function onlyMoves(in type_: CNamedType): boolean {
  return type_.kind == "value" && type_.lifecycle.moves && !type_.lifecycle.copies;
}

// Whether the header declares the node for others. Swift's C++ headers have
// helpers outside their module's namespace.
export function isPublic(in header: CHeader, index: usize): boolean {
  if (header.swiftModule.byteLength == 0) return true;
  const path = scopePath(header.scopes, index);
  return path == header.swiftModule || path.startsWith(`${header.swiftModule}::`);
}

function listed(in names: Array<String>, in name: String): boolean {
  for (const candidate of names) {
    if (candidate == name) return true;
  }
  return false;
}

// Whether a cleanup function governs a record, through any of its typedefs.
function isResource(in header: CHeader, in type_: CNamedType): boolean {
  if (header.resources.length == 0 || type_.layout != "struct") return false;
  if (listed(header.resources, type_.canonicalRecord)) return true;
  for (const other of header.types) {
    if (
      other.canonicalRecord == type_.canonicalRecord
      && listed(header.resources, other.name)
    ) return true;
  }
  return false;
}

// Whether a type can be passed by value without a contract that says how.
export function isUsableValue(in header: CHeader, index: usize): boolean {
  return header.types[index].kind != "record"
    || !header.types[index].partial && !isResource(header, header.types[index]);
}

// Drops the records in which no field has a Z type.
export function dropUnusableRecords(inout header: CHeader): void {
  let kept = Array<CNamedType>();
  for (const type_ of header.types) {
    if (type_.kind != "record") {
      kept.push(copy type_);
      continue;
    }
    const path = modulePath(header, type_.definition);
    let usable: usize = 0;
    let fields: usize = 0;
    let field = type_.definition + 1;
    while (field < header.nodes[type_.definition].end) {
      if (header.nodes[field].kind == "FieldDecl") {
        fields = fields + 1;
        const spelling = withoutQualifiers(header.nodes[field].written);
        const builtin = builtinTypeName(spelling, header.longWidth);
        const known = namedType(header, spelling, path);
        if (
          header.nodes[field].name.byteLength > 0
          && (
            (builtin.byteLength > 0 && builtin != "void")
            || (known < header.types.length && header.types[known].kind != "value")
          )
        ) usable = usable + 1;
      }
      field = header.nodes[field].end;
    }
    if (usable == 0 && !isResource(header, type_) && !listed(header.children, type_.name)) continue;
    let record = copy type_;
    record.partial = record.layout == "struct" && usable < fields;
    kept.push(record);
  }
  header.types = kept;
  indexTypes(inout header, false);
}

// The Z type of a constant, or an empty string when Z has none for it.
function constantTypeName(in header: CHeader, in node: ClangNode): String {
  const name = withoutQualifiers(node.written);
  const index = indexOf(header.typeIndices, name, header.types.length);
  if (
    index < header.types.length
    && header.types[index].kind != "record"
    && header.types[index].kind != "value"
  ) {
    return `${header.moduleName}.${name}`;
  }
  const resolved = resolvedType(node);
  const builtin = builtinTypeName(resolved, header.longWidth);
  return builtin == "void" || builtin == "boolean" ? "" : copy builtin;
}

// The members of enums that have no typedef, such as Carbon's
// `enum { kVK_ANSI_J = 0x26 }`. Those local to a function aren't the header's.
function collectUnnamedEnums(inout header: CHeader, parent: usize): void {
  let child = parent + 1;
  while (child < header.nodes[parent].end) {
    if (header.nodes[child].kind == "RecordDecl") collectUnnamedEnums(inout header, child);
    if (header.nodes[child].kind == "EnumDecl") {
      let member = child + 1;
      while (member < header.nodes[child].end) {
        const typeName = constantTypeName(header, header.nodes[member]);
        if (
          header.nodes[member].kind == "EnumConstantDecl"
          && typeName.byteLength > 0
          && !header.constantIndices.has(header.nodes[member].name)
        ) {
          const constant = CConstant({
            name: copy header.nodes[member].name,
            typeName: typeName,
            sourceKind: "enum",
            source: nodeSource(header.nodes[member]),
          });
          addConstant(inout header, constant);
        }
        member = header.nodes[member].end;
      }
    }
    child = header.nodes[child].end;
  }
}

// The type of Windows' ids, or "". Its typedefs, such as IID and CLSID, are one
// type in Z: the first, which is GUID.
function identityType(in header: CHeader): String {
  if (header.cPlusPlus) return "";
  for (const type_ of header.types) {
    if (type_.canonicalRecord == "_GUID") return `${header.moduleName}.${type_.qualified}`;
  }
  return "";
}

// Whether a node declares the id of an interface, a class, or a folder, such as
// `extern const CLSID CLSID_ShellLink;`. A library holds its value.
function declaresIdentity(in header: CHeader, in node: ClangNode): boolean {
  if (node.kind != "VarDecl" || node.storage != "extern") return false;
  const written = textAfter(node.written, "const ");
  if (written.byteLength == 0) return false;
  const type_ = indexOf(header.typeIndices, written, header.types.length);
  return type_ < header.types.length && header.types[type_].canonicalRecord == "_GUID";
}

export function collectConstants(inout header: CHeader): void {
  let typeIndex: usize = 0;
  while (typeIndex < header.types.length) {
    if (header.types[typeIndex].kind == "enum") {
      const definition = header.types[typeIndex].definition;
      let member = definition + 1;
      while (member < header.nodes[definition].end) {
        if (header.nodes[member].kind == "EnumConstantDecl") {
          const constant = CConstant({
            name: copy header.nodes[member].name,
            typeName: `${header.moduleName}.${header.types[typeIndex].qualified}`,
            sourceKind: "enum",
            source: nodeSource(header.nodes[member]),
          });
          addConstant(inout header, constant);
        }
        member = header.nodes[member].end;
      }
    }
    typeIndex = typeIndex + 1;
  }
  collectUnnamedEnums(inout header, 0);
  // `static const` numbers defined in the header itself, and `extern const`
  // ones, such as NSFontWeightBold, whose values a library holds.
  const identity = identityType(header);
  let index: usize = 0;
  while (index < header.nodes.length) {
    if (identity.byteLength > 0 && declaresIdentity(header, header.nodes[index])) {
      const constant = CConstant({
        name: copy header.nodes[index].name,
        typeName: copy identity,
        sourceKind: "variable",
        source: nodeSource(header.nodes[index]),
      });
      addConstant(inout header, constant);
    }
    if (
      header.nodes[index].kind == "VarDecl"
      && (header.nodes[index].storage == "static" || header.nodes[index].storage == "extern")
      && scopePath(header.scopes, index).byteLength == 0
    ) {
      const constantType = textAfter(header.nodes[index].written, "const ");
      const typeName = constantTypeName(header, header.nodes[index]);
      const changes = textAfter(constantType, "volatile ").byteLength > 0;
      if (constantType.byteLength > 0 && typeName.byteLength > 0 && !changes) {
        const constant = CConstant({
          name: copy header.nodes[index].name,
          typeName: typeName,
          sourceKind: header.nodes[index].storage == "extern" ? "extern" : "variable",
          source: nodeSource(header.nodes[index]),
        });
        addConstant(inout header, constant);
      }
    }
    index = index + 1;
  }
}

// Collects the header's types and constants. Its macros come after.
export function collectDeclarations(inout header: CHeader): void {
  collectTypedefs(inout header);
  dropUnusableRecords(inout header);
  collectConstants(inout header);
}

export function appendNumber(inout output: TextBuffer, value: usize): void {
  let shift: usize = 64;
  while (shift > 0) {
    shift = shift - 4;
    const digit = u8((value >> shift) & 15);
    output.appendAscii(digit < 10 ? 48 + digit : 87 + digit);
  }
}

export function appendText(inout output: TextBuffer, in text: String): void {
  appendNumber(inout output, text.byteLength);
  output.append(text);
}

export function appendOptional(inout output: TextBuffer, in text: Option<String>): void {
  match (in text) {
    some(value) => {
      output.append("1");
      appendText(inout output, value);
    }
    none => { output.append("0"); }
  }
}

export function appendFlag(inout output: TextBuffer, value: boolean): void {
  output.append(value ? "1" : "0");
}

export function appendSource(inout output: TextBuffer, in source: CSource): void {
  if (source.line == 0) output.append("0");
  else {
    output.append("1");
    appendText(inout output, source.file);
  }
  appendNumber(inout output, source.line);
  appendNumber(inout output, source.column);
  appendNumber(inout output, source.length);
}

// A name, or that there is none.
export function appendName(inout output: TextBuffer, in name: String): void {
  output.append(name.byteLength > 0 ? "1" : "0");
  if (name.byteLength > 0) appendText(inout output, name);
}

export function appendAvailability(inout output: TextBuffer, in item: CAvailability): void {
  appendOptional(inout output, item.platform);
  appendOptional(inout output, item.introduced);
  appendFlag(inout output, item.deprecated);
  appendOptional(inout output, item.deprecatedVersion);
  appendOptional(inout output, item.obsoleted);
  appendFlag(inout output, item.unavailable);
  appendOptional(inout output, item.message);
}

// The thread that a declaration, written in `file`, belongs to: "main", "any"
// for a class whose objects several threads may use at once, or nothing.
export function appendThread(
  inout output: TextBuffer,
  inout header: CHeader,
  index: usize,
  in file: String
): void {
  if (runsOnMain(inout header.sources, header.nodes, index, file)) appendName(inout output, "main");
  else if (header.nodes[index].kind == "ObjCInterfaceDecl" && listed(header.sharedClasses, header.nodes[index].name)) {
    appendName(inout output, "any");
  } else output.append("0");
}

function appendType(inout output: TextBuffer, inout header: CHeader, index: usize): void {
  const type_ = copy header.types[index];
  let fields = Array<usize>();
  if (type_.kind == "record") {
    let field = type_.definition + 1;
    while (field < header.nodes[type_.definition].end) {
      if (header.nodes[field].kind == "FieldDecl" && header.nodes[field].name.byteLength > 0) {
        fields.push(field);
      }
      field = header.nodes[field].end;
    }
  }
  output.append("T");
  appendNumber(inout output, index);
  appendText(inout output, type_.kind);
  appendText(inout output, type_.name);
  appendText(inout output, type_.qualified);
  appendText(inout output, `${header.moduleName}.${type_.qualified}`);
  appendText(inout output, type_.native);
  if (type_.kind == "record") {
    output.append("1");
    appendText(inout output, type_.canonicalRecord);
  } else {
    output.append("0");
  }
  if (type_.kind == "interface") appendText(inout output, type_.parent);
  else appendText(inout output, type_.underlying);
  appendFlag(inout output, type_.flags);
  if (type_.kind == "record") appendText(inout output, type_.layout);
  else appendText(inout output, type_.identity);
  const source = nodeSource(header.nodes[type_.node]);
  appendSource(inout output, source);
  appendNumber(inout output, fields.length);
  appendFlag(inout output, type_.lifecycle.copies);
  appendFlag(inout output, type_.lifecycle.moves);
  appendFlag(inout output, type_.lifecycle.cleansUp);
  appendFlag(inout output, type_.lifecycle.transfers);
  appendFlag(inout output, type_.lifecycle.shares);
  appendFlag(inout output, type_.lifecycle.cleansUpAnywhere);
  const file = source.line > 0 ? copy source.file : "";
  appendThread(inout output, inout header, type_.node, file);
  appendNumber(inout output, type_.members.length);
  output.append("\n");
  let position: usize = 0;
  while (position < fields.length) {
    const field = fields[position];
    output.append("D");
    appendNumber(inout output, index);
    appendNumber(inout output, position);
    appendText(inout output, header.nodes[field].name);
    const written = plainSpelling(header.nodes[field].written);
    const text = textSpelling(header.typedefs, written);
    const spelling = match (in text) { some(resolved) => copy resolved; none => copy written; };
    if (neverNull(header.nodes[field].written)) appendText(inout output, `${spelling} _Nonnull`);
    else appendText(inout output, spelling);
    const fieldSource = nodeSource(header.nodes[field]);
    appendSource(inout output, fieldSource);
    output.append("\n");
    position = position + 1;
  }
  position = 0;
  while (position < type_.members.length) {
    appendMember(inout output, inout header, type_.members[position], index, position);
    position = position + 1;
  }
}

// A C++ class's constructor or method.
function appendMember(
  inout output: TextBuffer,
  inout header: CHeader,
  in member: CxxMember,
  typeIndex: usize,
  index: usize
): void {
  const source = nodeSource(header.nodes[member.node]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, member.node, file);
  output.append("X");
  appendNumber(inout output, typeIndex);
  appendNumber(inout output, index);
  appendText(inout output, member.role);
  appendText(inout output, member.name);
  appendText(inout output, member.native);
  appendText(inout output, member.returned);
  appendName(inout output, member.scalar);
  appendFlag(inout output, member.variadic);
  appendText(inout output, member.signature);
  appendSource(inout output, source);
  appendThread(inout output, inout header, member.node, file);
  appendText(inout output, member.receiver);
  appendNumber(inout output, member.parameters.length);
  appendNumber(inout output, availability.length);
  output.append("\n");
  let position: usize = 0;
  for (const parameter of member.parameters) {
    output.append("Y");
    appendNumber(inout output, typeIndex);
    appendNumber(inout output, index);
    appendNumber(inout output, position);
    appendName(inout output, parameter.name);
    appendText(inout output, parameter.spelling);
    appendName(inout output, parameter.scalar);
    appendText(inout output, parameter.resolved);
    output.append("\n");
    position = position + 1;
  }
  position = 0;
  for (const item of availability) {
    output.append("U");
    appendNumber(inout output, typeIndex);
    appendNumber(inout output, index);
    appendNumber(inout output, position);
    appendAvailability(inout output, item);
    output.append("\n");
    position = position + 1;
  }
}

function appendConstants(inout output: TextBuffer, in header: CHeader): void {
  let index: usize = 0;
  for (const constant of header.constants) {
    output.append("C");
    appendNumber(inout output, index);
    appendText(inout output, constant.name);
    const native = constant.native.byteLength > 0 ? copy constant.native : copy constant.name;
    appendText(inout output, native);
    appendText(inout output, constant.typeName);
    appendText(inout output, constant.sourceKind);
    appendSource(inout output, constant.source);
    output.append("\n");
    index = index + 1;
  }
}

export function functionParameters(in nodes: Array<ClangNode>, index: usize): Array<usize> {
  let parameters = Array<usize>();
  let child = index + 1;
  while (child < nodes[index].end) {
    if (nodes[child].kind == "ParmVarDecl") parameters.push(child);
    child = nodes[child].end;
  }
  return parameters;
}

// What a type clang spells `written` resolves to. Clang says nothing about a
// typedef behind a pointer, which may be C text or a struct.
function canonicalSpelling(in header: CHeader, in written: String, in canonical: String, in path: String): Option<String> {
  const stated = canonical.byteLength > 0 ? copy canonical : copy written;
  const text = textSpelling(header.typedefs, stated);
  match (in text) {
    some(resolved) => return Option.some(copy resolved);
    none => {}
  }
  const untyped = untypedSpelling(header.typedefs, stated);
  match (in untyped) {
    some(resolved) => return Option.some(copy resolved);
    none => {}
  }
  if (canonical.byteLength > 0) return Option.some(qualifiedSpelling(header, canonical, path));
  return handleSpelling(header.typedefs, written);
}

// One declaration of a function. C allows several, spelled differently.
function appendOverload(
  inout output: TextBuffer,
  inout header: CHeader,
  functionIndex: usize,
  overloadIndex: usize,
  index: usize
): void {
  const signature = copy header.nodes[index].written;
  const path = scopePath(header.scopes, index);
  const parameters = functionParameters(header.nodes, index);
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, index, file);
  output.append("O");
  appendNumber(inout output, functionIndex);
  appendNumber(inout output, overloadIndex);
  appendText(inout output, header.nodes[index].name);
  const fullName = nameIn(path, header.nodes[index].name);
  appendText(inout output, fullName);
  const returned = returnSpelling(signature);
  const returnType = qualifiedSpelling(header, returned, path);
  appendText(inout output, returnType);
  const returnedCanonical = returnSpelling(header.nodes[index].canonical);
  const resolvedReturn = canonicalSpelling(header, returned, returnedCanonical, path);
  appendOptional(inout output, resolvedReturn);
  appendFlag(inout output, header.nodes[index].variadic);
  appendText(inout output, signature);
  appendSource(inout output, source);
  appendThread(inout output, inout header, index, file);
  appendNumber(inout output, parameters.length);
  appendNumber(inout output, availability.length);
  output.append("\n");
  let position: usize = 0;
  while (position < parameters.length) {
    const parameter = parameters[position];
    const native = qualifiedSpelling(header, header.nodes[parameter].written, path);
    const canonical = canonicalSpelling(header, header.nodes[parameter].written, header.nodes[parameter].canonical, path);
    const written = match (in canonical) { some(text) => copy text; none => copy native; };
    const wide = returnType == "HRESULT" || namesWideText(native);
    let resolved = resolvedParameterSpelling(header.typedefs, written, wide);
    // Characters stay characters, for a contract line may say that they are text.
    if (!wide && resolved.startsWith("const ") && resolved.endsWith(" *")) {
      const characters = resolvedParameterSpelling(header.typedefs, written, true);
      if (characters == "const wchar_t *") resolved = copy characters;
    }
    output.append("P");
    appendNumber(inout output, functionIndex);
    appendNumber(inout output, overloadIndex);
    appendNumber(inout output, position);
    appendName(inout output, header.nodes[parameter].name);
    appendText(inout output, native);
    appendOptional(inout output, canonical);
    if (resolved == native) output.append("0");
    else {
      output.append("1");
      appendText(inout output, resolved);
    }
    output.append("\n");
    position = position + 1;
  }
  position = 0;
  for (const item of availability) {
    output.append("A");
    appendNumber(inout output, functionIndex);
    appendNumber(inout output, overloadIndex);
    appendNumber(inout output, position);
    appendAvailability(inout output, item);
    output.append("\n");
    position = position + 1;
  }
}

function collectFunctions(in header: CHeader): Array<CFunction> {
  let functions = Array<CFunction>();
  let indices = Map<String, usize>();
  let index: usize = 0;
  while (index < header.nodes.length) {
    const node = view header.nodes[index];
    if (node.kind == "FunctionDecl" && node.name.byteLength > 0 && isPublic(header, index)) {
      const path = modulePath(header, index);
      const native = nameIn(path, node.name);
      const at = indexOf(indices, native, functions.length);
      if (at == functions.length) {
        indices.set(native, at);
        functions.push(CFunction({
          name: copy node.name,
          path: path,
          signatures: Array<String>(),
          nodes: Array<usize>(),
        }));
      }
      if (!listed(functions[at].signatures, node.written)) {
        functions[at].signatures.push(copy node.written);
        functions[at].nodes.push(index);
      }
    }
    index = index + 1;
  }
  return functions;
}

// Writes the start of the declaration file, once `collectDeclarations` and the
// macros ran: all of it but Objective-C's classes and protocols, and its end.
export function appendDeclarations(
  inout output: TextBuffer,
  inout header: CHeader,
  in framework: String,
  objectiveC: boolean
): void {
  output.append("ZFDCL");
  appendNumber(inout output, 19);
  output.append("\nM");
  appendText(inout output, "clang");
  appendName(inout output, framework);
  appendFlag(inout output, objectiveC);
  appendFlag(inout output, header.cPlusPlus);
  appendNumber(inout output, header.longWidth);
  output.append("\n");
  let index: usize = 0;
  while (index < header.types.length) {
    appendType(inout output, inout header, index);
    index = index + 1;
  }
  appendConstants(inout output, header);
  const functions = collectFunctions(header);
  index = 0;
  while (index < functions.length) {
    output.append("F");
    appendNumber(inout output, index);
    appendText(inout output, functions[index].name);
    const parts = pathParts(functions[index].path);
    appendNumber(inout output, parts.length);
    for (const part of parts) {
      appendText(inout output, part);
    }
    const qualified = dottedName(functions[index].path, functions[index].name);
    appendText(inout output, qualified);
    appendNumber(inout output, functions[index].nodes.length);
    output.append("\n");
    let overload: usize = 0;
    while (overload < functions[index].nodes.length) {
      appendOverload(inout output, inout header, index, overload, functions[index].nodes[overload]);
      overload = overload + 1;
    }
    index = index + 1;
  }
}

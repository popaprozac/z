// Reads what a C header declares, through clang, and writes it as the
// declaration file that foreign-declaration-protocol.zs decodes.

import { Map } from "std/collections";
import { TextBuffer } from "std/text";
import { normalizedModulePath } from "../frontend/module-paths.zs";
import { declarationAvailability, runsOnMain } from "./c-availability.zs";
import {
  Typedefs,
  builtinTypeName,
  declaredSpelling,
  handleSpelling,
  plainSpelling,
  resolvedParameterSpelling,
  returnSpelling,
  setTypedef,
  textAfter,
  typedefTypeName,
  withoutQualifiers
} from "./c-spelling.zs";
import { ClangNode } from "./clang-nodes.zs";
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
  typeName: String;
  sourceKind: String;
  source: CSource;
}

struct CNamedType {
  kind: String;
  name: String;
  // The Z type of a scalar, or of an enum's values.
  underlying: String = "";
  flags: boolean = false;
  layout: String = "";
  canonicalRecord: String = "";
  // The enum or record that a typedef names, and the typedef itself.
  definition: usize = 0;
  node: usize;
}

struct CFunction {
  name: String;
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
  resources: Array<String>;
  typedefs: Typedefs = Typedefs({});
  types: Array<CNamedType> = Array<CNamedType>();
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

function nodeSource(in node: ClangNode): CSource {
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

function hasChild(in nodes: Array<ClangNode>, index: usize, in kind: String): boolean {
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

function collectTypedefs(inout header: CHeader): void {
  const missing = header.nodes.length;
  let records = Map<String, usize>();
  let enums = Map<String, usize>();
  let enumsById = Map<String, usize>();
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
    let enumName = textAfter(target, "enum ");
    if (enumName.byteLength == 0) enumName = textAfter(header.nodes[index].written, "enum ");
    const recordNode = record.byteLength > 0 ? indexOf(records, record, missing) : missing;
    let enumNode = missing;
    if (enumName.byteLength > 0) {
      enumNode = indexOf(enums, enumName, missing);
      if (enumNode == missing) enumNode = ownedEnum(header, enumsById, index);
    }
    const scalar = typedefTypeName(name, target, header.longWidth, header.pointerWidth);
    let type_ = CNamedType({ kind: "", name: copy name, node: index });
    if (recordNode < missing) {
      type_.kind = "record";
      type_.definition = recordNode;
      type_.layout = layout;
      type_.canonicalRecord = record;
    } else if (enumNode < missing) {
      type_.kind = "enum";
      type_.definition = enumNode;
      type_.flags = hasChild(header.nodes, enumNode, "FlagEnumAttr");
      type_.underlying = builtinTypeName(header.nodes[enumNode].underlying, header.longWidth);
      if (type_.underlying.byteLength == 0) type_.underlying = "i32";
    } else if (scalar.byteLength > 0 && scalar != "void") {
      type_.kind = "scalar";
      type_.underlying = scalar;
    }
    if (type_.kind.byteLength > 0 && !header.typeIndices.has(name)) {
      header.typeIndices.set(name, header.types.length);
      header.types.push(type_);
    }
    index = index + 1;
  }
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

// Drops the records in which no field has a Z type.
function dropUnusableRecords(inout header: CHeader): void {
  let kept = Array<CNamedType>();
  for (const type_ of header.types) {
    let usable = type_.kind != "record" || isResource(header, type_);
    let field = type_.definition + 1;
    while (!usable && field < header.nodes[type_.definition].end) {
      if (header.nodes[field].kind == "FieldDecl" && header.nodes[field].name.byteLength > 0) {
        const spelling = withoutQualifiers(header.nodes[field].written);
        const builtin = builtinTypeName(spelling, header.longWidth);
        usable = header.typeIndices.has(spelling) || (builtin.byteLength > 0 && builtin != "void");
      }
      field = header.nodes[field].end;
    }
    if (usable) kept.push(copy type_);
  }
  header.typeIndices = Map<String, usize>();
  let index: usize = 0;
  while (index < kept.length) {
    header.typeIndices.set(copy kept[index].name, index);
    index = index + 1;
  }
  header.types = kept;
}

// The Z type of a constant, or an empty string when Z has none for it.
function constantTypeName(in header: CHeader, in node: ClangNode): String {
  const name = withoutQualifiers(node.written);
  const index = indexOf(header.typeIndices, name, header.types.length);
  if (index < header.types.length && header.types[index].kind != "record") {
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

function collectConstants(inout header: CHeader): void {
  let typeIndex: usize = 0;
  while (typeIndex < header.types.length) {
    if (header.types[typeIndex].kind == "enum") {
      const definition = header.types[typeIndex].definition;
      let member = definition + 1;
      while (member < header.nodes[definition].end) {
        if (header.nodes[member].kind == "EnumConstantDecl") {
          const constant = CConstant({
            name: copy header.nodes[member].name,
            typeName: `${header.moduleName}.${header.types[typeIndex].name}`,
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
  // `static const` values defined in the header itself.
  let index: usize = 0;
  while (index < header.nodes.length) {
    if (header.nodes[index].kind == "VarDecl" && header.nodes[index].storage == "static") {
      const constantType = textAfter(header.nodes[index].written, "const ");
      const typeName = constantTypeName(header, header.nodes[index]);
      if (constantType.byteLength > 0 && typeName.byteLength > 0) {
        const constant = CConstant({
          name: copy header.nodes[index].name,
          typeName: typeName,
          sourceKind: "variable",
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

function appendNumber(inout output: TextBuffer, value: usize): void {
  let shift: usize = 64;
  while (shift > 0) {
    shift = shift - 4;
    const digit = u8((value >> shift) & 15);
    output.appendAscii(digit < 10 ? 48 + digit : 87 + digit);
  }
}

function appendText(inout output: TextBuffer, in text: String): void {
  appendNumber(inout output, text.byteLength);
  output.append(text);
}

function appendOptional(inout output: TextBuffer, in text: Option<String>): void {
  match (in text) {
    some(value) => {
      output.append("1");
      appendText(inout output, value);
    }
    none => { output.append("0"); }
  }
}

function appendFlag(inout output: TextBuffer, value: boolean): void {
  output.append(value ? "1" : "0");
}

function appendSource(inout output: TextBuffer, in source: CSource): void {
  if (source.line == 0) output.append("0");
  else {
    output.append("1");
    appendText(inout output, source.file);
  }
  appendNumber(inout output, source.line);
  appendNumber(inout output, source.column);
  appendNumber(inout output, source.length);
}

function appendType(inout output: TextBuffer, in header: CHeader, index: usize): void {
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
  appendText(inout output, type_.name);
  appendText(inout output, `${header.moduleName}.${type_.name}`);
  appendText(inout output, type_.name);
  if (type_.kind == "record") {
    output.append("1");
    appendText(inout output, type_.canonicalRecord);
  } else {
    output.append("0");
  }
  appendText(inout output, type_.underlying);
  appendFlag(inout output, type_.flags);
  appendText(inout output, type_.layout);
  const source = nodeSource(header.nodes[type_.node]);
  appendSource(inout output, source);
  appendNumber(inout output, fields.length);
  // A C++ value's copy, move and cleanup, its thread facts, its thread and its
  // members. C has none.
  output.append("0000000");
  appendNumber(inout output, 0);
  output.append("\n");
  let position: usize = 0;
  while (position < fields.length) {
    const field = fields[position];
    output.append("D");
    appendNumber(inout output, index);
    appendNumber(inout output, position);
    appendText(inout output, header.nodes[field].name);
    const spelling = plainSpelling(header.nodes[field].written);
    appendText(inout output, spelling);
    const fieldSource = nodeSource(header.nodes[field]);
    appendSource(inout output, fieldSource);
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
    appendText(inout output, constant.name);
    appendText(inout output, constant.typeName);
    appendText(inout output, constant.sourceKind);
    appendSource(inout output, constant.source);
    output.append("\n");
    index = index + 1;
  }
}

function functionParameters(in nodes: Array<ClangNode>, index: usize): Array<usize> {
  let parameters = Array<usize>();
  let child = index + 1;
  while (child < nodes[index].end) {
    if (nodes[child].kind == "ParmVarDecl") parameters.push(child);
    child = nodes[child].end;
  }
  return parameters;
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
  const parameters = functionParameters(header.nodes, index);
  const source = nodeSource(header.nodes[index]);
  const file = source.line > 0 ? copy source.file : "";
  const availability = declarationAvailability(inout header.sources, header.nodes, index, file);
  output.append("O");
  appendNumber(inout output, functionIndex);
  appendNumber(inout output, overloadIndex);
  appendText(inout output, header.nodes[index].name);
  appendText(inout output, header.nodes[index].name);
  const returned = returnSpelling(signature);
  const returnType = declaredSpelling(returned);
  appendText(inout output, returnType);
  if (header.nodes[index].canonical.byteLength > 0) {
    const canonical = returnSpelling(header.nodes[index].canonical);
    const spelling = declaredSpelling(canonical);
    output.append("1");
    appendText(inout output, spelling);
  } else {
    const handle = handleSpelling(header.typedefs, returned);
    appendOptional(inout output, handle);
  }
  appendFlag(inout output, header.nodes[index].variadic);
  appendText(inout output, signature);
  appendSource(inout output, source);
  if (runsOnMain(inout header.sources, header.nodes, index, file)) {
    output.append("1");
    appendText(inout output, "main");
  } else {
    output.append("0");
  }
  appendNumber(inout output, parameters.length);
  appendNumber(inout output, availability.length);
  output.append("\n");
  let position: usize = 0;
  while (position < parameters.length) {
    const parameter = parameters[position];
    const native = declaredSpelling(header.nodes[parameter].written);
    const canonical = header.nodes[parameter].canonical.byteLength > 0
      ? Option.some(declaredSpelling(header.nodes[parameter].canonical))
      : handleSpelling(header.typedefs, header.nodes[parameter].written);
    const written = match (in canonical) { some(text) => copy text; none => copy native; };
    const resolved = resolvedParameterSpelling(header.typedefs, written);
    output.append("P");
    appendNumber(inout output, functionIndex);
    appendNumber(inout output, overloadIndex);
    appendNumber(inout output, position);
    if (header.nodes[parameter].name.byteLength > 0) {
      output.append("1");
      appendText(inout output, header.nodes[parameter].name);
    } else {
      output.append("0");
    }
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
    appendOptional(inout output, item.platform);
    appendOptional(inout output, item.introduced);
    appendFlag(inout output, item.deprecated);
    appendOptional(inout output, item.deprecatedVersion);
    appendOptional(inout output, item.obsoleted);
    appendFlag(inout output, item.unavailable);
    appendOptional(inout output, item.message);
    output.append("\n");
    position = position + 1;
  }
}

function collectFunctions(in nodes: Array<ClangNode>): Array<CFunction> {
  let functions = Array<CFunction>();
  let indices = Map<String, usize>();
  let index: usize = 0;
  while (index < nodes.length) {
    if (nodes[index].kind == "FunctionDecl" && nodes[index].name.byteLength > 0) {
      const at = indexOf(indices, nodes[index].name, functions.length);
      if (at == functions.length) {
        indices.set(copy nodes[index].name, at);
        functions.push(CFunction({
          name: copy nodes[index].name,
          signatures: Array<String>(),
          nodes: Array<usize>(),
        }));
      }
      if (!listed(functions[at].signatures, nodes[index].written)) {
        functions[at].signatures.push(copy nodes[index].written);
        functions[at].nodes.push(index);
      }
    }
    index = index + 1;
  }
  return functions;
}

// The declaration file's text, once `collectDeclarations` and the macros ran.
export function encodeDeclarations(inout header: CHeader): String {
  let output = TextBuffer();
  output.append("ZFDCL");
  appendNumber(inout output, 19);
  output.append("\nM");
  appendText(inout output, "clang");
  // No framework, not Objective-C, not C++.
  output.append("000");
  appendNumber(inout output, header.longWidth);
  output.append("\n");
  let index: usize = 0;
  while (index < header.types.length) {
    appendType(inout output, header, index);
    index = index + 1;
  }
  appendConstants(inout output, header);
  const functions = collectFunctions(header.nodes);
  index = 0;
  while (index < functions.length) {
    output.append("F");
    appendNumber(inout output, index);
    appendText(inout output, functions[index].name);
    appendNumber(inout output, 0);
    appendText(inout output, functions[index].name);
    appendNumber(inout output, functions[index].nodes.length);
    output.append("\n");
    let overload: usize = 0;
    while (overload < functions[index].nodes.length) {
      appendOverload(inout output, inout header, index, overload, functions[index].nodes[overload]);
      overload = overload + 1;
    }
    index = index + 1;
  }
  output.append("E\n");
  return output.finish();
}

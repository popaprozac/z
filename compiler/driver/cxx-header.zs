// The classes and structs of a C++ header, and what a value of one can do.

import { Map } from "std/collections";
import {
  ContractPlace,
  RawForeignContractSet,
  RawForeignTypeContract
} from "../frontend/foreign-contracts.zs";
import {
  CHeader,
  CNamedType,
  CxxLifecycle,
  CxxMember,
  CxxParameter,
  collectConstants,
  collectTypedefs,
  dropUnusableRecords,
  functionParameters,
  hasChild,
  indexTypes,
  isPublic,
  modulePath,
  onlyMoves,
  qualifiedSpelling
} from "./c-header.zs";
import {
  builtinTypeName,
  isSpace,
  plainSpelling,
  returnSpelling,
  skipSpaces,
  textAfter,
  withoutQualifiers
} from "./c-spelling.zs";
import { hasFact } from "./clang-nodes.zs";
import { dottedName, namedPart, nameIn, scopePath } from "./cxx-names.zs";

// The contract that says how values of a class behave, or the number of them.
function valueContract(in contracts: RawForeignContractSet, in name: String): usize {
  let index = contracts.types.length;
  while (index > 0) {
    index = index - 1;
    const contract = view contracts.types[index];
    if (
      contract.name == name
      && contract.share.byteLength == 0
      && (contract.copyable || contract.movable || contract.deinitDeclared)
    ) return index;
  }
  return contracts.types.length;
}

// Whether a constructor or assignment takes only `const T &`, or only `T &&`.
function takesReference(in header: CHeader, member: usize, moved: boolean): boolean {
  const parameters = functionParameters(header.nodes, member);
  if (parameters.length != 1) return false;
  const type_ = plainSpelling(header.nodes[parameters[0]].written);
  return moved ? type_.endsWith(" &&") : type_.startsWith("const ") && type_.endsWith(" &");
}

// The members of a class that others can use, in order.
function publicMembers(in header: CHeader, record: usize): Array<usize> {
  let members = Array<usize>();
  let isOpen = header.nodes[record].tag != "class";
  let child = record + 1;
  while (child < header.nodes[record].end) {
    const node = view header.nodes[child];
    if (node.kind == "AccessSpecDecl") {
      if (node.access.byteLength > 0) isOpen = node.access == "public";
    } else if (isOpen && !hasFact(node, "explicitlyDeleted")) {
      members.push(child);
    }
    child = node.end;
  }
  return members;
}

function classLifecycle(in header: CHeader, record: usize): CxxLifecycle {
  let copyMade = false;
  let copyAssigned = false;
  let moveMade = false;
  let moveAssigned = false;
  let cleansUp = false;
  const members = publicMembers(header, record);
  for (const member of members) {
    const node = view header.nodes[member];
    if (node.kind == "CXXDestructorDecl") cleansUp = true;
    if (node.kind == "CXXConstructorDecl") {
      if (takesReference(header, member, false)) copyMade = true;
      if (takesReference(header, member, true)) moveMade = true;
    }
    if (node.kind == "CXXMethodDecl" && node.name == "operator=") {
      if (takesReference(header, member, false)) copyAssigned = true;
      if (takesReference(header, member, true)) moveAssigned = true;
    }
  }
  return CxxLifecycle({
    copies: copyMade && copyAssigned,
    moves: moveMade && moveAssigned,
    cleansUp: cleansUp,
  });
}

// A contract says only what the class has: its members decide what C++ can do.
function checkContract(
  in contract: RawForeignTypeContract,
  in proven: CxxLifecycle,
  inout place: ContractPlace
): void throws String {
  place = ContractPlace({ line: contract.line, column: contract.column });
  let missing = "";
  if (contract.deinitDeclared && !proven.cleansUp) missing = "deinit";
  if (contract.movable && !proven.moves) missing = "move";
  if (contract.copyable && !proven.copies) missing = "copy";
  if (missing.byteLength > 0) {
    throw `foreign type "${contract.name}" declares ${missing}, but Clang cannot prove that capability`;
  }
  place = ContractPlace({});
}

// Adds structs with fields, and the classes that a contract makes values.
function collectRecords(
  inout header: CHeader,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): void throws String {
  let index: usize = 0;
  while (index < header.nodes.length) {
    const record = index;
    index = index + 1;
    if (
      header.nodes[record].kind != "CXXRecordDecl"
      || header.nodes[record].name.byteLength == 0
      || !isPublic(header, record)
    ) continue;
    const name = copy header.nodes[record].name;
    const path = modulePath(header, record);
    const qualified = dottedName(path, name);
    const contract = valueContract(contracts, qualified);
    const agreed = contract < contracts.types.length;
    const hasFields = hasChild(header.nodes, record, "FieldDecl");
    const isStruct = header.nodes[record].tag == "struct" && hasFields;
    const isDefined = hasFields
      || hasChild(header.nodes, record, "AccessSpecDecl")
      || hasChild(header.nodes, record, "CXXConstructorDecl")
      || hasChild(header.nodes, record, "CXXDestructorDecl");
    const isClass = header.nodes[record].tag == "class" && isDefined;
    if (!isStruct && !isClass) continue;
    let lifecycle = classLifecycle(header, record);
    // Swift's own classes need no contract.
    const isValue = isClass
      && (agreed || (header.swiftModule.byteLength > 0 && lifecycle.cleansUp));
    if (!isStruct && !isValue) continue;
    if (agreed) {
      try checkContract(contracts.types[contract], lifecycle, inout place);
      lifecycle = CxxLifecycle({
        copies: contracts.types[contract].copyable,
        moves: contracts.types[contract].movable,
        cleansUp: contracts.types[contract].deinitDeclared,
        transfers: contracts.types[contract].threadTransfer,
        shares: contracts.types[contract].threadShare,
        cleansUpAnywhere: contracts.types[contract].threadDeinit,
      });
    }
    if (header.typeIndices.has(qualified)) continue;
    const outer = scopePath(header.scopes, record);
    const native = nameIn(outer, name);
    header.typeIndices.set(copy qualified, header.types.length);
    header.types.push(CNamedType({
      kind: isValue ? "value" : "record",
      name: name,
      qualified: qualified,
      native: copy native,
      layout: "struct",
      canonicalRecord: native,
      definition: record,
      node: record,
      lifecycle: isValue ? lifecycle : CxxLifecycle({}),
    }));
  }
}

// The Z type of a number or a boolean, and an empty string for any other type
// that a member can take or return. None when Z has no way to pass it.
function memberScalar(in header: CHeader, in spelling: String, returned: boolean): Option<String> {
  const plain = plainSpelling(spelling);
  if (plain == "const char *") return Option.some("");
  if (plain == "swift::String") return returned ? Option.some("") : Option<String>.none;
  const isReference = plain.endsWith("&");
  const name = isReference ? namedPart(plain) : withoutQualifiers(plain);
  if (!isReference) {
    const builtin = builtinTypeName(name, header.longWidth);
    if (builtin == "void") return Option.some("");
    if (builtin.byteLength > 0) return Option.some(builtin);
  }
  const index = match (header.typeIndices.get(name)) {
    some(known) => known;
    none => { return Option.none; }
  };
  const type_ = view header.types[index];
  if (isReference) {
    if (returned) return Option.none;
    return plain.endsWith("&&") && !onlyMoves(type_) ? Option<String>.none : Option.some("");
  }
  if (type_.kind == "scalar") return Option.some(copy type_.underlying);
  return type_.kind == "record" && type_.partial ? Option<String>.none : Option.some("");
}

// Whether a constructor's only parameter is a reference to its own class.
function isCopyOrMove(in header: CHeader, in parameters: Array<usize>, in owner: CNamedType): boolean {
  if (parameters.length != 1) return false;
  const type_ = plainSpelling(header.nodes[parameters[0]].written);
  if (!type_.endsWith(" &") && !type_.endsWith(" &&")) return false;
  const named = namedPart(type_);
  const subject = untaggedName(named);
  return subject == owner.native || subject == owner.name;
}

function untaggedName(in name: String): String {
  let bare = textAfter(name, "class ");
  if (bare.byteLength == 0) bare = textAfter(name, "struct ");
  return bare.byteLength > 0 ? bare : copy name;
}

// Whether a method's type has `word` after its parameters: `int () const`.
function endsIn(in signature: String, in word: String): boolean {
  let index: usize = 0;
  while (index < signature.byteLength) {
    index = index + 1;
    if (signature.byteAt(index - 1) != 41) continue;
    const start = skipSpaces(signature, index);
    const rest = signature.copyBytes(start, signature.byteLength);
    if (
      rest.startsWith(word)
      && (rest.byteLength == word.byteLength || isSpace(rest.byteAt(word.byteLength)))
    ) return true;
  }
  return false;
}

// A member as Z can call it, or none. `callable` is what declares its
// parameters: the member itself, except for Swift's.
function classMember(
  in header: CHeader,
  in owner: CNamedType,
  member: usize,
  callable: usize,
  in role: String
): Option<CxxMember> {
  const path = scopePath(header.scopes, owner.definition);
  const node = view header.nodes[callable];
  const written = returnSpelling(node.written);
  const returned = role == "constructor" ? copy owner.native : qualifiedSpelling(header, written, path);
  const scalar = role == "constructor" ? Option.some("") : memberScalar(header, returned, true);
  const returnedScalar = match (scalar) {
    some(name) => name;
    none => { return Option.none; }
  };
  const declaredParameters = functionParameters(header.nodes, callable);
  let parameters = Array<CxxParameter>();
  for (const parameter of declaredParameters) {
    const declared = view header.nodes[parameter];
    const spelling = qualifiedSpelling(header, declared.written, path);
    const resolved = declared.canonical.byteLength > 0
      ? qualifiedSpelling(header, declared.canonical, path)
      : copy spelling;
    match (memberScalar(header, spelling, false)) {
      some(name) => {
        parameters.push(CxxParameter({
          name: copy declared.name,
          spelling: spelling,
          resolved: resolved,
          scalar: name,
        }));
      }
      none => { return Option.none; }
    }
  }
  const name = copy header.nodes[member].name;
  let native = copy name;
  if (role == "constructor") native = copy owner.native;
  if (role == "static") native = `${owner.native}::${name}`;
  let receiver = "";
  if (role == "method") {
    receiver = endsIn(node.written, "const") ? "in" : "inout";
    if (endsIn(node.written, "&&") || endsIn(node.written, "const &&")) receiver = "move";
  }
  return Option.some(CxxMember({
    role: copy role,
    name: name,
    native: native,
    returned: returned,
    scalar: returnedScalar,
    signature: copy node.written,
    variadic: node.variadic,
    receiver: receiver,
    node: member,
    parameters: parameters,
  }));
}

// The call that Swift's static variable makes: its type is a nested class with
// a call operator. The number of nodes when it isn't one.
function swiftCall(in header: CHeader, record: usize, variable: usize): usize {
  const missing = header.nodes.length;
  const node = view header.nodes[variable];
  const spelling = node.canonical.byteLength > 0
    ? plainSpelling(node.canonical)
    : plainSpelling(node.written);
  const constant = textAfter(spelling, "const ");
  const type_ = constant.byteLength > 0 ? untaggedName(constant) : untaggedName(spelling);
  let implementation = missing;
  let child = record + 1;
  while (child < header.nodes[record].end) {
    const nested = view header.nodes[child];
    if (
      nested.kind == "CXXRecordDecl"
      && nested.name.startsWith("_impl_")
      && !hasFact(nested, "isImplicit")
      && (type_ == nested.name || type_.endsWith(`::${nested.name}`))
    ) implementation = child;
    child = nested.end;
  }
  if (implementation == missing) return missing;
  const members = publicMembers(header, implementation);
  for (const member of members) {
    const operation = view header.nodes[member];
    if (
      operation.kind == "CXXMethodDecl"
      && operation.name == "operator()"
      && !hasFact(operation, "isImplicit")
    ) return member;
  }
  return missing;
}

function isListed(in members: Array<CxxMember>, in member: CxxMember): boolean {
  for (const known of members) {
    if (
      known.role == member.role
      && known.signature == member.signature
      && (member.role == "constructor" || known.name == member.name)
    ) return true;
  }
  return false;
}

function classMembers(in header: CHeader, in owner: CNamedType): Array<CxxMember> {
  let found = Array<CxxMember>();
  const members = publicMembers(header, owner.definition);
  for (const member of members) {
    const node = view header.nodes[member];
    if (hasFact(node, "isImplicit") || node.name.byteLength == 0) continue;
    let callable = member;
    let role = "";
    if (node.kind == "CXXConstructorDecl") {
      const parameters = functionParameters(header.nodes, member);
      if (!isCopyOrMove(header, parameters, owner)) role = "constructor";
    } else if (node.kind == "CXXMethodDecl" && !node.name.startsWith("operator")) {
      role = node.storage == "static" ? "static" : "method";
    } else if (node.kind == "VarDecl" && node.storage == "static" && header.swiftModule.byteLength > 0) {
      callable = swiftCall(header, owner.definition, member);
      if (callable < header.nodes.length) role = "static";
    }
    if (role.byteLength == 0) continue;
    match (classMember(header, owner, member, callable, role)) {
      some(made) => { if (!isListed(found, made)) found.push(made); }
      none => {}
    }
  }
  return grouped(found);
}

// Constructors, then static methods, then methods, each name's together.
function grouped(in found: Array<CxxMember>): Array<CxxMember> {
  let members = Array<CxxMember>();
  const roles = Array<String>("constructor", "static", "method");
  for (const role of roles) {
    let names = Map<String, usize>();
    for (const first of found) {
      if (first.role != role || names.has(first.name)) continue;
      names.set(copy first.name, 1);
      for (const member of found) {
        if (member.role == role && member.name == first.name) members.push(copy member);
      }
    }
  }
  return members;
}

// Collects a C++ header's types and constants. Its macros come after.
export function collectCxxDeclarations(
  inout header: CHeader,
  in contracts: RawForeignContractSet,
  inout place: ContractPlace
): void throws String {
  collectTypedefs(inout header);
  try collectRecords(inout header, contracts, inout place);
  indexTypes(inout header, true);
  dropUnusableRecords(inout header);
  let index: usize = 0;
  while (index < header.types.length) {
    if (header.types[index].kind == "value") {
      const owner = copy header.types[index];
      const members = classMembers(header, owner);
      header.types[index].members = members;
    }
    index = index + 1;
  }
  indexTypes(inout header, true);
  collectConstants(inout header);
}

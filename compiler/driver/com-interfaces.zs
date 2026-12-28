// Finds the COM interfaces of a C header. C sees each one as a struct whose one
// field, `lpVtbl`, points to a table of functions. Every table starts with the
// same three, so the shape alone says which structs are interfaces.

import { Map } from "std/collections";
import { nativeCallbackSpellings } from "../frontend/foreign-contracts.zs";
import { CHeader, CNamedType, CxxMember, CxxParameter, indexTypes, nodeSource } from "./c-header.zs";
import { isWordByte, plainSpelling, resolvedParameterSpelling, textAfter, typedefTarget, withoutQualifiers } from "./c-spelling.zs";
import { headerSource, sourceText } from "./header-sources.zs";

// A table's functions one after the other. Two tables that start alike share
// their first steps.
struct TableSteps {
  // The step after another one, by its number and the next function.
  next: Map<String, usize> = Map<String, usize>();
  before: Array<usize> = Array<usize>(0);
  // The first interface whose table ends at the step, or `noInterface`.
  owners: Array<usize> = Array<usize>(1000000000);
}

struct FoundInterface {
  record: usize;
  slots: Array<usize>;
  // The step at which its table ends.
  last: usize;
  parent: String = "";
}

const noInterface: usize = 1000000000;

// The functions in the table of the struct at `index`, or none when it isn't
// an interface.
function tableSlots(in header: CHeader, in records: Map<String, usize>, index: usize): Array<usize> {
  let slots = Array<usize>();
  const field = index + 1;
  if (field >= header.nodes[index].end || header.nodes[field].end != header.nodes[index].end) return slots;
  if (header.nodes[field].kind != "FieldDecl" || header.nodes[field].name != "lpVtbl") return slots;
  const resolved = resolvedParameterSpelling(header.typedefs, header.nodes[field].written, false);
  const target = withoutQualifiers(resolved);
  const table = textAfter(target, "struct ");
  if (!table.endsWith(" *")) return slots;
  const name = table.copyBytes(0, table.byteLength - 2);
  const record = match (records.get(name)) {
    some(found) => found;
    none => return slots;
  };
  let slot = record + 1;
  while (slot < header.nodes[record].end) {
    if (header.nodes[slot].kind == "FieldDecl") slots.push(slot);
    slot = header.nodes[slot].end;
  }
  if (
    slots.length < 3
    || header.nodes[slots[0]].name != "QueryInterface"
    || header.nodes[slots[1]].name != "AddRef"
    || header.nodes[slots[2]].name != "Release"
  ) return Array<usize>();
  return slots;
}

// A table's function without its first parameter, the object itself.
function slotKey(in header: CHeader, before: usize, slot: usize): String {
  let key = `${before} ${header.nodes[slot].name}`;
  match (nativeCallbackSpellings(header.nodes[slot].written)) {
    some(parts) => {
      let index: usize = 0;
      while (index < parts.length) {
        if (index != 1) key = `${key};${parts[index]}`;
        index = index + 1;
      }
    }
    none => {}
  }
  return key;
}

function lastStep(in header: CHeader, in slots: Array<usize>, inout steps: TableSteps): usize {
  let step: usize = 0;
  for (const slot of slots) {
    const key = slotKey(header, step, slot);
    const known = match (steps.next.get(key)) {
      some(found) => found;
      none => usize(0);
    };
    if (known > 0) {
      step = known;
      continue;
    }
    steps.before.push(step);
    steps.owners.push(noInterface);
    step = steps.before.length - 1;
    steps.next.set(key, step);
  }
  return step;
}

// A parameter's type for its caller. A `const` copy is the callee's own matter,
// and in `const LPWSTR` it belongs to the pointer, not to the text.
function passedSpelling(in spelling: String): String {
  let index: usize = 0;
  while (index < spelling.byteLength) {
    if (spelling.byteAt(index) == 42) return copy spelling;
    index = index + 1;
  }
  return withoutQualifiers(spelling);
}

function hasWord(in text: String, in word: String): boolean {
  let index: usize = 0;
  while (index < text.byteLength) {
    const start = index;
    while (index < text.byteLength && isWordByte(text.byteAt(index))) {
      index = index + 1;
    }
    if (index == start) index = index + 1;
    else if (text.copyBytes(start, index) == word) return true;
  }
  return false;
}

// What the header calls the parameters of the function pointer at `slot`, whose
// types are `types`. Clang doesn't say, so this reads the text after the
// function's own name: a name is the last word of its parameter, unless the
// type has that word. An unnamed parameter is "", and so is each one of a
// function that a macro writes.
function parameterNames(inout header: CHeader, slot: usize, in types: Array<String>): Array<String> {
  let names = Array<String>();
  const unnamed = Array<String>();
  if (header.nodes[slot].expanded) return unnamed;
  const start = match (header.nodes[slot].location.offset) { some(offset) => offset; none => { return unnamed; } };
  const place = nodeSource(header.nodes[slot]);
  if (place.file.byteLength == 0) return unnamed;
  const source = headerSource(inout header.sources, place.file);
  const length = header.sources.texts[source].length;
  let index = start + header.nodes[slot].name.byteLength;
  let depth: usize = 0;
  let brackets: usize = 0;
  let name = "";
  while (index < length) {
    const byte = header.sources.texts[source][index];
    const next = index + 1 < length ? header.sources.texts[source][index + 1] : u8(0);
    if (byte == 47 && (next == 42 || next == 47)) {
      const last: u8 = next == 42 ? 47 : 10;
      index = index + 2;
      while (index < length
        && (header.sources.texts[source][index] != last
          || (last == 47 && header.sources.texts[source][index - 1] != 42))) {
        index = index + 1;
      }
    } else if (byte == 40) depth = depth + 1;
    else if (byte == 91) brackets = brackets + 1;
    else if (byte == 93 && brackets > 0) brackets = brackets - 1;
    else if (byte == 44 && depth == 1) {
      names.push(copy name);
      name = "";
    } else if (byte == 41 && depth > 0) {
      depth = depth - 1;
      if (depth == 0) {
        names.push(copy name);
        break;
      }
    } else if (depth > 0 && brackets == 0 && isWordByte(byte)) {
      const first = index;
      while (index < length && isWordByte(header.sources.texts[source][index])) {
        index = index + 1;
      }
      // Past `(*done)`, the words belong to that function's own parameters.
      if (depth == 1) name = sourceText(header.sources, source, first, index);
      continue;
    } else if (byte == 42) name = "";
    index = index + 1;
  }
  if (names.length != types.length) return unnamed;
  index = 0;
  while (index < names.length) {
    if (hasWord(types[index], names[index])) names[index] = "";
    index = index + 1;
  }
  return names;
}

// A method as Z calls it: without the object, which is the receiver.
function interfaceMethod(inout header: CHeader, slot: usize): Option<CxxMember> {
  const parts = match (nativeCallbackSpellings(header.nodes[slot].written)) {
    some(found) => found;
    none => return Option.none;
  };
  if (parts.length < 2) return Option.none;
  let types = Array<String>();
  let index: usize = 1;
  while (index < parts.length) {
    types.push(copy parts[index]);
    index = index + 1;
  }
  const names = parameterNames(inout header, slot, types);
  let parameters = Array<CxxParameter>();
  index = 2;
  while (index < parts.length) {
    const written = passedSpelling(parts[index]);
    parameters.push(CxxParameter({
      name: names.length > 0 ? copy names[index - 1] : "",
      spelling: plainSpelling(written),
      resolved: resolvedParameterSpelling(header.typedefs, written, true),
      scalar: "",
    }));
    index = index + 1;
  }
  return Option.some(CxxMember({
    role: "method",
    name: copy header.nodes[slot].name,
    native: copy header.nodes[slot].name,
    returned: plainSpelling(parts[0]),
    scalar: "",
    signature: copy header.nodes[slot].written,
    receiver: "in",
    node: slot,
    parameters: parameters,
  }));
}

// Adds the header's interfaces to its types. An interface extends the one whose
// whole table its own starts with: a call through either then finds the same
// functions. Two whose tables are the same don't extend each other, for that is
// also true of unrelated handlers.
export function collectInterfaces(inout header: CHeader): void {
  let records = Map<String, usize>();
  let constants = Map<String, usize>();
  let index: usize = 0;
  while (index < header.nodes.length) {
    const node = view header.nodes[index];
    if (node.name.byteLength > 0) {
      if (node.kind == "RecordDecl" && node.children > 0) records.set(copy node.name, index);
      if (node.kind == "VarDecl") constants.set(copy node.name, index);
    }
    index = index + 1;
  }
  let steps = TableSteps({});
  let found = Array<FoundInterface>();
  index = 0;
  while (index < header.nodes.length) {
    if (header.nodes[index].kind == "RecordDecl" && header.nodes[index].tag == "struct") {
      const name = copy header.nodes[index].name;
      const slots = tableSlots(header, records, index);
      if (slots.length > 0 && typedefTarget(header.typedefs, name) == `struct ${name}`) {
        const last = lastStep(header, slots, inout steps);
        // Every table starts like IUnknown's, but only one interface is that one.
        if (steps.owners[last] == noInterface && (slots.length > 3 || name == "IUnknown")) {
          steps.owners[last] = found.length;
        }
        found.push(FoundInterface({ record: index, slots, last }));
      }
    }
    index = index + 1;
  }
  index = 0;
  while (index < found.length) {
    let step = found[index].last;
    if (found[index].slots.length > 3) step = steps.before[step];
    while (step > 0 && (steps.owners[step] == noInterface || steps.owners[step] == index)) {
      step = steps.before[step];
    }
    if (step > 0) found[index].parent = copy header.nodes[found[steps.owners[step]].record].name;
    index = index + 1;
  }
  for (const interface_ of found) {
    const name = copy header.nodes[interface_.record].name;
    let members = Array<CxxMember>();
    let slot: usize = 3;
    while (slot < interface_.slots.length) {
      match (interfaceMethod(inout header, interface_.slots[slot])) {
        some(member) => members.push(member);
        none => {}
      }
      slot = slot + 1;
    }
    const identity = `IID_${name}`;
    const type_ = CNamedType({
      kind: "interface",
      name: copy name,
      qualified: copy name,
      native: copy name,
      parent: copy interface_.parent,
      identity: constants.has(identity) ? identity : "",
      definition: interface_.record,
      node: interface_.record,
      members,
    });
    const known: usize = match (header.typeIndices.get(name)) {
      some(place) => place;
      none => header.types.length;
    };
    if (known < header.types.length) header.types[known] = type_;
    else header.types.push(type_);
  }
  if (found.length > 0) indexTypes(inout header, false);
}

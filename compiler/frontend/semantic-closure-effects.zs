import {
  ClosureEffectKind,
  NativeClosureEffect,
  NativeClosureEffects,
  NativeValueBinding,
  NativeVariableChange,
  addValueBinding,
  endBindingNarrowingAt,
  liveViewBindingForStoragePath,
  setValueBindingType,
  valueBindingDeclaration,
  valueBindingIndex,
  valueBindingType,
  viewOwnerContains,
} from "./semantic-flow-state.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSemanticEvidence,
  ResolvedModule,
  moduleResolutionError,
} from "./semantic-model.zs";
import { NativeCallAccess, callAccessPathsOverlap } from "./semantic-call-contracts.zs";
import { ParsedModule } from "./module-symbols.zs";
import { identifierLookupName } from "./semantic-expression-ownership.zs";
import { ExpressionKind, ExpressionTree } from "./parser.zs";
import { nativeFunctionSignature, stringStartsWith } from "./semantic-type-shapes.zs";
import { transparentTypeName } from "./semantic-type-identities.zs";

// A closure that borrows its variables runs only where its name is called and
// inside the call it's written in. So its changes are checked there, as if
// they were written there. Its effects are kept by variable, not by name: a
// closure's own locals may reuse the names around it.

export function closureCaptureModeBindingName(in capture: String): String {
  return `__z_native_closure_capture_mode_${capture}`;
}

// The closure being checked, if any, changes `variable`.
function markClosureCaptureMutation(inout bindings: Array<NativeValueBinding>, variable: usize): void {
  if (!variableIsCaptured(bindings, variable)) return;
  const marker = closureCaptureModeBindingName(bindings[variable].name);
  const existing = valueBindingType(bindings, marker);
  if (existing.byteLength > 0) {
    setValueBindingType(inout bindings, marker, "inout");
  }
}

// Whether the code being checked is in a closure that `variable` is outside.
function variableIsCaptured(in bindings: Array<NativeValueBinding>, variable: usize): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == "__z_native_closure_scope") return variable < index;
  }
  return false;
}

function recordClosureEffect(
  in bindings: Array<NativeValueBinding>,
  kind: ClosureEffectKind,
  variable: usize,
  in path: String,
  inout evidence: ModuleSemanticEvidence
): void {
  if (!variableIsCaptured(bindings, variable)) return;
  evidence.closureEffectLog.push(NativeClosureEffect({ kind, variable, path: copy path }));
}

function logVariableChange(
  in tree: ExpressionTree,
  index: usize,
  variable: usize,
  in path: String,
  inout evidence: ModuleSemanticEvidence
): void {
  evidence.variableChanges.push(NativeVariableChange({
    variable,
    path: copy path,
    offset: tree.nodes[index].offset,
    line: tree.nodes[index].line,
    column: tree.nodes[index].column,
  }));
}

// Notes which declaration the name at the root of the place at `index` means.
// A place that is changed is not always read, so no read notes it.
function recordChangedName(
  in tree: ExpressionTree,
  index: usize,
  in root: String,
  in bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  let node = index;
  while (tree.nodes[node].kind != ExpressionKind.identifierExpression
    && tree.nodes[node].kind != ExpressionKind.argumentBindingExpression) {
    if (tree.nodes[node].children.length == 0) return;
    node = tree.nodes[node].children[0];
  }
  const declaredAt = valueBindingDeclaration(bindings, root);
  if (declaredAt > 0 && identifierLookupName(tree.nodes[node].value) == root) {
    evidence.nameDeclarations.set(tree.nodes[node].offset, declaredAt);
  }
}

// The code at `index` changes `path`, or gives its variable `root` another
// value. `place` is the same change without the caution `path` has about what
// a class object's method can reach.
export function recordVariableChange(
  in tree: ExpressionTree,
  index: usize,
  in root: String,
  in path: String,
  in place: String,
  replaces: boolean,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  const variable = valueBindingIndex(bindings, root);
  if (root.byteLength == 0 || variable == bindings.length) return;
  recordChangedName(tree, index, root, bindings, inout evidence);
  const kind = replaces ? ClosureEffectKind.replaces : ClosureEffectKind.changes;
  recordClosureEffect(bindings, kind, variable, path, inout evidence);
  markClosureCaptureMutation(inout bindings, variable);
  logVariableChange(tree, index, variable, place, inout evidence);
}

// Marks what a loop or a match reads where it is, for as long as it runs.
export function markVariableInUse(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in reader: String
): void {
  const variable = valueBindingIndex(bindings, name);
  if (variable == bindings.length) return;
  const marker = `__z_native_in_use_${variable}`;
  addValueBinding(inout bindings, marker, reader);
}

function variableReader(in bindings: Array<NativeValueBinding>, variable: usize): String {
  const marker = `__z_native_in_use_${variable}`;
  return valueBindingType(bindings, marker);
}

function hasClosureEffect(in effects: Array<NativeClosureEffect>, in wanted: NativeClosureEffect): boolean {
  for (const effect of effects) {
    if (effect.kind == wanted.kind && effect.variable == wanted.variable && effect.path == wanted.path) return true;
  }
  return false;
}

// Ends the closure at `offset`, whose effects are those logged from `start`
// and whose changes are those logged from `firstChange`.
// `outer` is where the closure is written: a closure there has the same
// effects, unless this one has a name to call it by. A `move` closure changes
// only its own copies.
export function finishClosureEffects(
  offset: usize,
  start: usize,
  firstChange: usize,
  moves: boolean,
  in outer: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  let effects = Array<NativeClosureEffect>();
  let index = start;
  while (index < evidence.closureEffectLog.length) {
    const effect = view evidence.closureEffectLog[index];
    if (!moves && !hasClosureEffect(effects, effect)) {
      effects.push(NativeClosureEffect({ kind: effect.kind, variable: effect.variable, path: copy effect.path }));
    }
    index = index + 1;
  }
  while (evidence.closureEffectLog.length > start) {
    const ended = evidence.closureEffectLog.pop();
  }
  const named = closureIsNamed(outer, offset);
  while ((moves || named) && evidence.variableChanges.length > firstChange) {
    const elsewhere = evidence.variableChanges.pop();
  }
  if (!named) {
    for (const effect of effects) {
      recordClosureEffect(outer, effect.kind, effect.variable, effect.path, inout evidence);
    }
  }
  evidence.closureEffects.push(NativeClosureEffects({ offset, effects }));
}

function copyClosureEffects(in effects: Array<NativeClosureEffect>): Array<NativeClosureEffect> {
  let copied = Array<NativeClosureEffect>();
  for (const effect of effects) {
    copied.push(NativeClosureEffect({ kind: effect.kind, variable: effect.variable, path: copy effect.path }));
  }
  return copied;
}

function closureEffectsAt(in evidence: ModuleSemanticEvidence, offset: usize): Array<NativeClosureEffect> {
  let index = evidence.closureEffects.length;
  while (index > 0) {
    index = index - 1;
    if (evidence.closureEffects[index].offset == offset) return copyClosureEffects(evidence.closureEffects[index].effects);
  }
  return Array<NativeClosureEffect>();
}

// The closure at `offset` is a local's first value, so it runs where that name
// is called and not where it is written.
export function namedClosureBindingName(offset: usize): String {
  return `__z_native_named_closure_${offset}`;
}

function closureIsNamed(in bindings: Array<NativeValueBinding>, offset: usize): boolean {
  const marker = namedClosureBindingName(offset);
  return valueBindingType(bindings, marker) == "true";
}

function closureEffectsBindingName(binding: usize): String {
  return `__z_native_closure_effects_${binding}`;
}

// The last binding names the closure at `offset`. Its effects stay with the
// bindings: a loop's later turns are checked without the first one's evidence.
export function nameClosureEffects(
  offset: usize,
  inout bindings: Array<NativeValueBinding>,
  in evidence: ModuleSemanticEvidence
): void {
  const marker = closureEffectsBindingName(bindings.length - 1);
  const effects = closureEffectsAt(evidence, offset);
  let text = "";
  for (const effect of effects) {
    let kind = "c";
    if (effect.kind == ClosureEffectKind.replaces) kind = "r";
    else if (effect.kind == ClosureEffectKind.uses) kind = "u";
    text = `${text}${kind}${effect.variable} ${effect.path}\n`;
  }
  addValueBinding(inout bindings, marker, text);
}

function namesBorrowingClosure(in bindings: Array<NativeValueBinding>, in name: String): boolean {
  const type = valueBindingType(bindings, name);
  return stringStartsWith(type, "__z_native_function:borrowed ");
}

function namedClosureEffects(in bindings: Array<NativeValueBinding>, in name: String): Array<NativeClosureEffect> {
  let effects = Array<NativeClosureEffect>();
  if (!namesBorrowingClosure(bindings, name)) return effects;
  const marker = closureEffectsBindingName(valueBindingIndex(bindings, name));
  const text = valueBindingType(bindings, marker);
  let start: usize = 0;
  while (start < text.byteLength) {
    let kind = ClosureEffectKind.changes;
    if (text.byteAt(start) == 114) kind = ClosureEffectKind.replaces;
    else if (text.byteAt(start) == 117) kind = ClosureEffectKind.uses;
    let index = start + 1;
    let variable: usize = 0;
    while (text.byteAt(index) != 32) {
      variable = variable * 10 + usize(text.byteAt(index)) - 48;
      index = index + 1;
    }
    let end = index + 1;
    while (text.byteAt(end) != 10) {
      end = end + 1;
    }
    effects.push(NativeClosureEffect({ kind, variable, path: text.copyBytes(index + 1, end) }));
    start = end + 1;
  }
  return effects;
}

function bindingIsNarrowed(in binding: NativeValueBinding): boolean {
  return binding.instanceNarrowed || binding.nullChecked;
}

// The closure whose effects are logged from `start` may run again after it
// gave a variable another value, so a check from before it says nothing about
// that variable at its start. Ends those checks in `entry`, where its body
// starts, and tells whether there was one.
export function endNarrowingForNextRun(
  start: usize,
  in evidence: ModuleSemanticEvidence,
  inout entry: Array<NativeValueBinding>
): boolean {
  let changed = false;
  let index = start;
  while (index < evidence.closureEffectLog.length) {
    const variable = evidence.closureEffectLog[index].variable;
    if (evidence.closureEffectLog[index].kind == ClosureEffectKind.replaces && bindingIsNarrowed(entry[variable])) {
      endBindingNarrowingAt(inout entry, variable, 0);
      changed = true;
    }
    index = index + 1;
  }
  return changed;
}

function closureEffectError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  return moduleResolutionError(ModuleResolveErrorKind.typeMismatch, module.path, message,
    tree.nodes[index].line, tree.nodes[index].column);
}

// A closure gave the variable another value, so what a check proved about it
// is no longer known.
function endReplacedNarrowing(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in closure: String,
  variable: usize,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  if (!bindingIsNarrowed(bindings[variable])) return;
  if (bindings[variable].narrowingCaptured) {
    throw closureEffectError(module, tree, index,
      `${closure} gives "${bindings[variable].name}" another value, but a closure that borrows it relies on the check before it; use a move closure there`);
  }
  endBindingNarrowingAt(inout bindings, variable, tree.nodes[index].offset);
}

// Unless it has a name to call it by, the closure written at `index` may run
// now: what a check proved about a variable it gives another value is over.
export function applyWrittenClosure(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (closureIsNamed(bindings, tree.nodes[index].offset)) return;
  const effects = closureEffectsAt(evidence, tree.nodes[index].offset);
  for (const effect of effects) {
    if (effect.kind == ClosureEffectKind.uses) continue;
    markClosureCaptureMutation(inout bindings, effect.variable);
    if (effect.kind == ClosureEffectKind.replaces) {
      try endReplacedNarrowing(module, tree, index, "this closure", effect.variable, inout bindings);
    }
  }
}

// Makes the changes of the closure called by `name` at `index`.
function applyNamedClosure(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in name: String,
  in effects: Array<NativeClosureEffect>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  for (const effect of effects) {
    recordClosureEffect(bindings, effect.kind, effect.variable, effect.path, inout evidence);
    if (effect.kind == ClosureEffectKind.uses) continue;
    markClosureCaptureMutation(inout bindings, effect.variable);
    logVariableChange(tree, index, effect.variable, effect.path, inout evidence);
    const root = copy bindings[effect.variable].name;
    const reader = variableReader(bindings, effect.variable);
    if (reader.byteLength > 0) throw closureEffectError(module, tree, index,
      `cannot call "${name}" here: it changes "${effect.path}", which this ${reader} is reading`);
    const liveView = liveViewBindingForStoragePath(bindings, root, effect.path);
    if (liveView.byteLength > 0) throw closureEffectError(module, tree, index,
      `cannot call "${name}" while view "${liveView}" is live: it changes "${effect.path}"`);
    if (effect.kind == ClosureEffectKind.replaces) {
      const closure = `"${name}"`;
      try endReplacedNarrowing(module, tree, index, closure, effect.variable, inout bindings);
    }
  }
}

function pathRoot(in path: String): String {
  let end: usize = 0;
  while (end < path.byteLength && path.byteAt(end) != 46) {
    end = end + 1;
  }
  return path.copyBytes(0, end);
}

// Neither the call's own arguments nor another closure it runs may be using
// what this closure changes.
function requireClosureChangesApart(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in closure: String,
  in effects: Array<NativeClosureEffect>,
  in others: Array<NativeClosureEffect>,
  in accesses: Array<NativeCallAccess>,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  for (const effect of effects) {
    if (effect.kind == ClosureEffectKind.uses) continue;
    let used = false;
    for (const access of accesses) {
      if (access.capability == "value" || !callAccessPathsOverlap(access.path, effect.path)) continue;
      const root = pathRoot(access.path);
      if (valueBindingIndex(bindings, root) == effect.variable) used = true;
    }
    for (const other of others) {
      if (other.kind == ClosureEffectKind.uses && other.variable == effect.variable
        && callAccessPathsOverlap(other.path, effect.path)) used = true;
    }
    if (used) throw closureEffectError(module, tree, index,
      `${closure} changes "${effect.path}", which this call is using`);
  }
}

// A function value the call runs, or hands on, may be a closure of whoever
// calls the closure being checked. Records what is in use meanwhile.
function recordUsesDuringCall(
  in accesses: Array<NativeCallAccess>,
  in bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  let variable: usize = 0;
  while (variable < bindings.length && variableIsCaptured(bindings, variable)) {
    const name = copy bindings[variable].name;
    const reader = variableReader(bindings, variable);
    let used = reader.byteLength > 0 || bindingIsNarrowed(bindings[variable]);
    for (const binding of bindings) {
      if (binding.viewLive && viewOwnerContains(binding.viewOwner, name)) used = true;
    }
    if (used) recordClosureEffect(bindings, ClosureEffectKind.uses, variable, name, inout evidence);
    variable = variable + 1;
  }
  for (const access of accesses) {
    if (access.capability == "value") continue;
    const root = pathRoot(access.path);
    const accessed = valueBindingIndex(bindings, root);
    if (accessed < bindings.length) {
      recordClosureEffect(bindings, ClosureEffectKind.uses, accessed, access.path, inout evidence);
    }
  }
}

// Checks the closures a call runs: the ones written in it, and the one it
// calls when `name` is a closure's.
export function applyCallClosures(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in name: String,
  callsValue: boolean,
  in argumentNodes: Array<usize>,
  in argumentTypes: Array<String>,
  in accesses: Array<NativeCallAccess>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let named = Array<NativeClosureEffect>();
  if (callsValue) named = namedClosureEffects(bindings, name);
  let handsOn = callsValue && !namesBorrowingClosure(bindings, name);
  const quoted = `"${name}"`;
  const nothing = Array<NativeClosureEffect>();
  try requireClosureChangesApart(module, tree, calleeIndex, quoted, named, nothing, accesses, bindings);
  let position: usize = 0;
  while (position < argumentNodes.length) {
    const node = argumentNodes[position];
    if (tree.nodes[node].kind == ExpressionKind.closureExpression) {
      const effects = closureEffectsAt(evidence, tree.nodes[node].offset);
      try requireClosureChangesApart(module, tree, node, "this closure", effects, named, accesses, bindings);
      try requireClosureChangesApart(module, tree, node, quoted, named, effects, accesses, bindings);
      let other: usize = 0;
      while (other < argumentNodes.length) {
        const otherNode = argumentNodes[other];
        if (other != position && tree.nodes[otherNode].kind == ExpressionKind.closureExpression) {
          const otherEffects = closureEffectsAt(evidence, tree.nodes[otherNode].offset);
          try requireClosureChangesApart(module, tree, node, "this closure", effects, otherEffects, accesses, bindings);
        }
        other = other + 1;
      }
    } else if (position < argumentTypes.length && !handsOn) {
      const argumentType = transparentTypeName(modules, moduleIndex, argumentTypes[position]);
      match (nativeFunctionSignature(argumentType)) {
        some(_) => handsOn = true;
        none => {}
      }
    }
    position = position + 1;
  }
  if (handsOn) recordUsesDuringCall(accesses, bindings, inout evidence);
  try applyNamedClosure(module, tree, calleeIndex, name, named, inout bindings, inout evidence);
}

export enum NativeInitializationState {
  initialized,
  uninitialized,
  maybeUninitialized,
}

export enum NativeOwnershipState {
  available,
  moved,
  maybeMoved,
}

function bindingNameHasPrefix(in name: String, in prefix: String): boolean {
  if (name.byteLength < prefix.byteLength) return false;
  let index: usize = 0;
  while (index < prefix.byteLength) {
    if (name.byteAt(index) != prefix.byteAt(index)) return false;
    index = index + 1;
  }
  return true;
}

function bindingIsClosureCaptureMode(in name: String): boolean {
  return bindingNameHasPrefix(name, "__z_native_closure_capture_mode_");
}

// Marks a value a `move` closure owns and only lends its body, as the body can
// run again.
export function lentCaptureBindingName(in capture: String): String {
  return `__z_native_lent_closure_capture_${capture}`;
}

// Marks a shared value that a `move` closure keeps for its next run.
export function sharedCaptureBindingName(in capture: String): String {
  return `__z_native_shared_closure_capture_${capture}`;
}

// Marks a `view String` local that holds part of a text.
export function textPartBindingName(in name: String): String {
  return `__z_native_text_part_${name}`;
}

export function ownerlessViewOwner(): String {
  return "__z_native_ownerless_view_owner";
}

export function viewOwnerIsOwnerless(in owner: String): boolean {
  return owner == "__z_native_ownerless_view_owner";
}

export function mergeViewOwners(in left: String, in right: String): String {
  if (left == right) return left.copyBytes(0, left.byteLength);
  if (viewOwnerIsOwnerless(left)) return right.copyBytes(0, right.byteLength);
  if (viewOwnerIsOwnerless(right)) return left.copyBytes(0, left.byteLength);
  return "__z_native_mixed_view_owner";
}

export function appendIndependentViewOwner(
  in existing: String,
  in owner: String
): String {
  if (existing.byteLength == 0) return owner.copyBytes(0, owner.byteLength);
  if (viewOwnerContains(existing, owner)) {
    return existing.copyBytes(0, existing.byteLength);
  }
  return `${existing}\n${owner}`;
}

export function viewOwnerContains(
  in owners: String,
  in owner: String
): boolean {
  let start: usize = 0;
  while (start <= owners.byteLength) {
    let end = start;
    while (end < owners.byteLength && owners.byteAt(end) != 10) {
      end = end + 1;
    }
    if (end - start == owner.byteLength) {
      let matches = true;
      let index: usize = 0;
      while (index < owner.byteLength) {
        if (owners.byteAt(start + index) != owner.byteAt(index)) matches = false;
        index = index + 1;
      }
      if (matches) return true;
    }
    if (end == owners.byteLength) return false;
    start = end + 1;
  }
  return false;
}

export struct NativeValueBinding {
  name: String;
  typeName: String;
  mutableBinding: boolean;
  borrowedBinding: boolean;
  matchBorrowedBinding: boolean;
  classAliasIdentity: usize = 0;
  classAliasContained: boolean = false;
  // `instanceof` proved the type; the binding's storage keeps the declared
  // one, so a read is cast. Travels with `typeName`.
  instanceNarrowed: boolean = false;
  // The type the binding had before `instanceof` narrowed it: what an
  // assignment to it may store.
  narrowedFrom: String = "";
  // A null check proved the value: without it the type has `| null` as well.
  nullChecked: boolean = false;
  // How often a call or an assignment took back what a check had proved, and
  // where the last one is. Where paths meet, one that did ends it for both.
  narrowingsEnded: usize = 0;
  narrowingEndedAt: usize = 0;
  // A closure that borrows the variable relies on what a check proved.
  // shortcut: this stays set after the closure's last use, until a program
  // needs to hand the variable over again in the same block.
  narrowingCaptured: boolean = false;
  viewOwner: String = "";
  viewPath: String = "";
  viewLive: boolean = false;
  // How far past the statement being checked a view is used: 0 not at all, 1 in
  // a later statement, 2 in another pass of a loop or after it, and 3 outside
  // of the body that the statement is in, a closure's or a value's.
  viewUsedPast: usize = 0;
  suspensionBorrowRoot: String;
  initialization: NativeInitializationState;
  ownership: NativeOwnershipState;
  // Where the value moved while `ownership` is not available: on a path that
  // may have moved it, that path's move. Line 0 when no site is known.
  movedLine: usize = 0;
  movedColumn: usize = 0;
  movedLength: usize = 0;
  outputParameter: boolean;
  // An owned local holding Arena views. It is a view binding only for its
  // provenance, so it can still move into its Arena; a borrow in place clears it.
  ownedViewBearing: boolean = false;
  // Declared by a statement with an error, so its type is not known: an error
  // in what uses it follows from that one.
  failed: boolean = false;
  // The offset of the name in its declaration, or 0 for `this` and the
  // checker's own bindings.
  declaredAt: usize = 0;
}

// What running a closure does to a variable outside it: change it in place,
// give it another value, or need it unchanged while a function it was given runs.
export enum ClosureEffectKind { changes, replaces, uses }

// `variable` is the variable's place in the bindings: a closure's own locals
// may reuse its name. `path` is the changed storage, such as `box.items`.
export struct NativeClosureEffect {
  kind: ClosureEffectKind;
  variable: usize;
  path: String;
}

// A change of `path`, whose variable is at `variable` in the bindings, written
// at `offset` in the source.
export struct NativeVariableChange {
  variable: usize;
  path: String;
  offset: usize;
  line: usize;
  column: usize;
}

// What the closure at `offset` in the source does.
export struct NativeClosureEffects {
  offset: usize;
  effects: Array<NativeClosureEffect>;
}

// Where a binding's value moved, as NativeValueBinding records it.
export struct NativeMoveSite {
  line: usize;
  column: usize;
  length: usize;
}

export function copyValueBindings(
  in bindings: Array<NativeValueBinding>
): Array<NativeValueBinding> {
  let copied = Array<NativeValueBinding>();
  for (const binding of bindings) {
    copied.push(NativeValueBinding({
      name: binding.name.copyBytes(0, binding.name.byteLength),
      typeName: binding.typeName.copyBytes(0, binding.typeName.byteLength),
      mutableBinding: binding.mutableBinding,
      borrowedBinding: binding.borrowedBinding,
      matchBorrowedBinding: binding.matchBorrowedBinding,
      classAliasIdentity: binding.classAliasIdentity,
      instanceNarrowed: binding.instanceNarrowed,
      narrowedFrom: copy binding.narrowedFrom,
      nullChecked: binding.nullChecked,
      narrowingsEnded: binding.narrowingsEnded,
      narrowingEndedAt: binding.narrowingEndedAt,
      narrowingCaptured: binding.narrowingCaptured,
      classAliasContained: binding.classAliasContained,
      viewOwner: binding.viewOwner.copyBytes(0, binding.viewOwner.byteLength),
      viewPath: binding.viewPath.copyBytes(0, binding.viewPath.byteLength),
      viewLive: binding.viewLive,
      viewUsedPast: binding.viewUsedPast,
      suspensionBorrowRoot: binding.suspensionBorrowRoot.copyBytes(
        0,
        binding.suspensionBorrowRoot.byteLength
      ),
      initialization: binding.initialization,
      ownership: binding.ownership,
      movedLine: binding.movedLine,
      movedColumn: binding.movedColumn,
      movedLength: binding.movedLength,
      outputParameter: binding.outputParameter,
      ownedViewBearing: binding.ownedViewBearing,
      failed: binding.failed,
      declaredAt: binding.declaredAt,
    }));
  }
  return copied;
}

export function addValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: false,
    borrowedBinding: false,
    matchBorrowedBinding: false,
    suspensionBorrowRoot: "",
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

export function addMutableValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: true,
    borrowedBinding: false,
    matchBorrowedBinding: false,
    suspensionBorrowRoot: "",
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

export function addUninitializedMutableValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String,
  outputParameter: boolean
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: true,
    borrowedBinding: outputParameter,
    matchBorrowedBinding: false,
    suspensionBorrowRoot: "",
    initialization: NativeInitializationState.uninitialized,
    ownership: NativeOwnershipState.available,
    outputParameter,
  }));
}

export function addBorrowedValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String,
  mutableBinding: boolean
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding,
    borrowedBinding: true,
    matchBorrowedBinding: false,
    suspensionBorrowRoot: "",
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

// A mutable borrow its holder may not suspend with, such as an `inout`
// executor capture: the caller's storage is lent for the block only.
export function addSuspensionBoundBorrow(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: true,
    borrowedBinding: true,
    matchBorrowedBinding: false,
    suspensionBorrowRoot: name.copyBytes(0, name.byteLength),
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

export function addMatchBorrowedValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String,
  in suspensionBorrowRoot: String
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: false,
    borrowedBinding: true,
    matchBorrowedBinding: true,
    suspensionBorrowRoot: suspensionBorrowRoot.copyBytes(
      0,
      suspensionBorrowRoot.byteLength
    ),
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

export function addViewValueBinding(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String,
  in owner: String,
  in path: String
): void {
  bindings.push(NativeValueBinding({
    name: name.copyBytes(0, name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: false,
    borrowedBinding: true,
    matchBorrowedBinding: false,
    viewOwner: owner.copyBytes(0, owner.byteLength),
    viewPath: path.copyBytes(0, path.byteLength),
    viewLive: true,
    suspensionBorrowRoot: "",
    initialization: NativeInitializationState.initialized,
    ownership: NativeOwnershipState.available,
    outputParameter: false,
  }));
}

function expressionViewOriginBindingName(offset: usize): String {
  return `__z_native_view_origin_${offset}`;
}

export function setExpressionViewOrigin(
  inout bindings: Array<NativeValueBinding>,
  offset: usize,
  in owner: String
): void {
  const bindingName = expressionViewOriginBindingName(offset);
  addValueBinding(
    inout bindings,
    bindingName,
    owner
  );
}

export function expressionViewOrigin(
  in bindings: Array<NativeValueBinding>,
  offset: usize
): String {
  const bindingName = expressionViewOriginBindingName(offset);
  return valueBindingType(bindings, bindingName);
}

function objectiveCStringCopyBindingName(offset: usize): String {
  return `__z_native_objc_string_copy_${offset}`;
}

export function markObjectiveCStringCopy(
  inout bindings: Array<NativeValueBinding>,
  offset: usize
): void {
  const name = objectiveCStringCopyBindingName(offset);
  addValueBinding(
    inout bindings,
    name,
    "copy"
  );
}

export function expressionCopiesObjectiveCString(
  in bindings: Array<NativeValueBinding>,
  offset: usize
): boolean {
  const name = objectiveCStringCopyBindingName(offset);
  return valueBindingType(
    bindings,
    name
  ) == "copy";
}

function arenaBundleMoveBindingName(offset: usize): String {
  return `__z_native_arena_bundle_move_${offset}`;
}

export function allowArenaBundleMove(
  inout bindings: Array<NativeValueBinding>,
  offset: usize
): void {
  const name = arenaBundleMoveBindingName(offset);
  addValueBinding(
    inout bindings,
    name,
    "allowed"
  );
}

export function arenaBundleMoveIsAllowed(
  in bindings: Array<NativeValueBinding>,
  offset: usize
): boolean {
  const name = arenaBundleMoveBindingName(offset);
  return valueBindingType(
    bindings,
    name
  ) == "allowed";
}

function arenaStoreMoveBindingName(offset: usize): String {
  return `__z_native_arena_store_move_${offset}`;
}

// Arena.create stores this value in the Arena that owns every view in it.
export function allowArenaStoreMove(
  inout bindings: Array<NativeValueBinding>,
  offset: usize
): void {
  const name = arenaStoreMoveBindingName(offset);
  addValueBinding(inout bindings, name, "allowed");
}

export function arenaStoreMoveIsAllowed(
  in bindings: Array<NativeValueBinding>,
  offset: usize
): boolean {
  const name = arenaStoreMoveBindingName(offset);
  return valueBindingType(bindings, name) == "allowed";
}

// The Arena's views moved with it into the bundle built at `line`:`column`.
export function closeArenaViewBindings(
  inout bindings: Array<NativeValueBinding>,
  in owner: String,
  line: usize,
  column: usize
): void {
  let index: usize = 0;
  while (index < bindings.length) {
    if (
      bindings[index].viewOwner == owner
      && bindings[index].ownership == NativeOwnershipState.available
    ) {
      bindings[index].viewLive = false;
      bindings[index].ownership = NativeOwnershipState.moved;
      setBindingMoveSite(inout bindings, index, line, column, 1);
    }
    index = index + 1;
  }
}

function storagePathRelativeStart(in path: String, in root: String): usize {
  if (path == root) return path.byteLength;
  if (
    path.byteLength > root.byteLength
    && bindingNameHasPrefix(path, root)
    && path.byteAt(root.byteLength) == 46
  ) return root.byteLength + 1;
  return 0;
}

function storagePathRelativeContains(
  in parent: String,
  parentStart: usize,
  in child: String,
  childStart: usize
): boolean {
  const parentLength = parent.byteLength - parentStart;
  const childLength = child.byteLength - childStart;
  if (parentLength >= childLength) return false;
  let index: usize = 0;
  while (index < parentLength) {
    if (parent.byteAt(parentStart + index) != child.byteAt(childStart + index)) {
      return false;
    }
    index = index + 1;
  }
  return child.byteAt(childStart + parentLength) == 46;
}

function storagePathsOverlapForOwners(
  in left: String,
  in leftRoot: String,
  in right: String,
  in rightRoot: String
): boolean {
  const leftStart = storagePathRelativeStart(left, leftRoot);
  const rightStart = storagePathRelativeStart(right, rightRoot);
  const leftLength = left.byteLength - leftStart;
  const rightLength = right.byteLength - rightStart;
  if (leftLength == 0 || rightLength == 0) return true;
  if (leftLength == rightLength) {
    let index: usize = 0;
    while (index < leftLength) {
      if (left.byteAt(leftStart + index) != right.byteAt(rightStart + index)) {
        return false;
      }
      index = index + 1;
    }
    return true;
  }
  return storagePathRelativeContains(left, leftStart, right, rightStart)
    || storagePathRelativeContains(right, rightStart, left, leftStart);
}

export function liveViewBindingForStoragePath(
  in bindings: Array<NativeValueBinding>,
  in owner: String,
  in path: String
): String {
  const ownerAliasIdentity = valueBindingClassAlias(bindings, owner);
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    let matchedOwner = "";
    if (viewOwnerContains(bindings[index].viewOwner, owner)) {
      matchedOwner = owner.copyBytes(0, owner.byteLength);
    } else if (ownerAliasIdentity > 0) {
      let candidateIndex = bindings.length;
      while (candidateIndex > 0 && matchedOwner.byteLength == 0) {
        candidateIndex = candidateIndex - 1;
        if (
          bindings[candidateIndex].classAliasIdentity == ownerAliasIdentity
          && viewOwnerContains(
            bindings[index].viewOwner,
            bindings[candidateIndex].name
          )
        ) matchedOwner = bindings[candidateIndex].name.copyBytes(
          0,
          bindings[candidateIndex].name.byteLength
        );
      }
    }
    if (
      matchedOwner.byteLength > 0
      && storagePathsOverlapForOwners(
        bindings[index].viewPath,
        matchedOwner,
        path,
        owner
      )
      && bindings[index].viewLive
      && bindings[index].ownership == NativeOwnershipState.available
    ) return bindings[index].name.copyBytes(0, bindings[index].name.byteLength);
  }
  return "";
}

export function liveViewBindingForOwner(
  in bindings: Array<NativeValueBinding>,
  in owner: String
): String {
  return liveViewBindingForStoragePath(bindings, owner, "");
}

export function hasValueBinding(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  for (const binding of bindings) {
    if (binding.name == name) return true;
  }
  return false;
}

// The place of the binding `name` means here, or the number of bindings.
export function valueBindingIndex(in bindings: Array<NativeValueBinding>, in name: String): usize {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return index;
  }
  return bindings.length;
}

// Notes that the innermost `name` was declared at `offset`.
export function setValueBindingDeclaration(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  offset: usize
): void {
  const index = valueBindingIndex(bindings, name);
  if (index < bindings.length) bindings[index].declaredAt = offset;
}

// The offset of the name in the declaration `name` means here, or 0.
export function valueBindingDeclaration(in bindings: Array<NativeValueBinding>, in name: String): usize {
  const index = valueBindingIndex(bindings, name);
  if (index >= bindings.length) return 0;
  return bindings[index].declaredAt;
}

export function valueBindingType(
  in bindings: Array<NativeValueBinding>,
  in name: String
): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength);
    }
  }
  return "";
}

export function valueBindingClassAlias(
  in bindings: Array<NativeValueBinding>,
  in name: String
): usize {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].classAliasIdentity;
    }
  }
  return 0;
}

export function valueBindingClassAliasIsContained(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].classAliasContained;
    }
  }
  return false;
}

export function setValueBindingClassAlias(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  identity: usize
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    bindings[index] = NativeValueBinding({
      name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
      typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
      mutableBinding: bindings[index].mutableBinding,
      borrowedBinding: bindings[index].borrowedBinding,
      matchBorrowedBinding: bindings[index].matchBorrowedBinding,
      classAliasIdentity: identity,
      instanceNarrowed: bindings[index].instanceNarrowed,
      narrowedFrom: copy bindings[index].narrowedFrom,
      nullChecked: bindings[index].nullChecked,
      narrowingsEnded: bindings[index].narrowingsEnded,
      narrowingEndedAt: bindings[index].narrowingEndedAt,
      narrowingCaptured: bindings[index].narrowingCaptured,
      classAliasContained: bindings[index].classAliasContained,
      viewOwner: bindings[index].viewOwner.copyBytes(
        0,
        bindings[index].viewOwner.byteLength
      ),
      viewPath: bindings[index].viewPath.copyBytes(
        0,
        bindings[index].viewPath.byteLength
      ),
      viewLive: bindings[index].viewLive,
      viewUsedPast: bindings[index].viewUsedPast,
      suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
        0,
        bindings[index].suspensionBorrowRoot.byteLength
      ),
      initialization: bindings[index].initialization,
      ownership: bindings[index].ownership,
      movedLine: bindings[index].movedLine,
      movedColumn: bindings[index].movedColumn,
      movedLength: bindings[index].movedLength,
      outputParameter: bindings[index].outputParameter,
      ownedViewBearing: bindings[index].ownedViewBearing,
      failed: bindings[index].failed,
      declaredAt: bindings[index].declaredAt,
    });
    return;
  }
}

function replaceBindingClassAliasContained(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  contained: boolean
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: contained,
    viewOwner: bindings[index].viewOwner.copyBytes(0, bindings[index].viewOwner.byteLength),
    viewPath: bindings[index].viewPath.copyBytes(0, bindings[index].viewPath.byteLength),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

export function setValueBindingClassAliasContained(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  contained: boolean
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    replaceBindingClassAliasContained(inout bindings, index, contained);
    return;
  }
}

export function invalidateContainedClassAlias(
  inout bindings: Array<NativeValueBinding>,
  identity: usize
): void {
  if (identity == 0) return;
  let index: usize = 0;
  while (index < bindings.length) {
    if (
      bindings[index].classAliasIdentity == identity
      && bindings[index].classAliasContained
    ) {
      replaceBindingClassAliasContained(inout bindings, index, false);
    }
    index = index + 1;
  }
}

export function restoreContainedClassAlias(
  inout bindings: Array<NativeValueBinding>,
  identity: usize
): void {
  if (identity == 0) return;
  let index: usize = 0;
  while (index < bindings.length) {
    if (
      bindings[index].classAliasIdentity == identity
      && !bindings[index].classAliasContained
    ) {
      replaceBindingClassAliasContained(inout bindings, index, true);
    }
    index = index + 1;
  }
}

export function valueBindingIsMutable(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].mutableBinding;
  }
  return false;
}

export function valueBindingIsBorrowed(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].borrowedBinding;
  }
  return false;
}

export function valueBindingViewOwner(
  in bindings: Array<NativeValueBinding>,
  in name: String
): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].viewOwner.copyBytes(
        0,
        bindings[index].viewOwner.byteLength
      );
    }
  }
  return "";
}

export function valueBindingViewPath(
  in bindings: Array<NativeValueBinding>,
  in name: String
): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].viewPath.copyBytes(
        0,
        bindings[index].viewPath.byteLength
      );
    }
  }
  return "";
}

export function valueBindingIsOwnedViewBearing(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].ownedViewBearing;
  }
  return false;
}

export function valueBindingIsMatchBorrowed(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].matchBorrowedBinding;
  }
  return false;
}

// Whether the newest binding of a name is a view that is still used.
export function viewBindingInUse(in bindings: Array<NativeValueBinding>, in name: String): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    return bindings[index].viewOwner.byteLength > 0 && !viewOwnerIsOwnerless(bindings[index].viewOwner)
      && bindings[index].viewLive && bindings[index].ownership == NativeOwnershipState.available;
  }
  return false;
}

export function activeSuspensionBorrowRoot(
  in bindings: Array<NativeValueBinding>
): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].suspensionBorrowRoot.byteLength > 0) {
      return bindings[index].suspensionBorrowRoot.copyBytes(
        0,
        bindings[index].suspensionBorrowRoot.byteLength
      );
    }
  }
  return "";
}

export function valueBindingInitialization(
  in bindings: Array<NativeValueBinding>,
  in name: String
): NativeInitializationState {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].initialization;
  }
  return NativeInitializationState.initialized;
}

function replaceBindingInitialization(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  initialization: NativeInitializationState
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: bindings[index].viewOwner.copyBytes(
      0,
      bindings[index].viewOwner.byteLength
    ),
    viewPath: bindings[index].viewPath.copyBytes(
      0,
      bindings[index].viewPath.byteLength
    ),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

function replaceBindingType(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  in typeName: String,
  instanceNarrowed: boolean
): void {
  // Narrowing remembers the type it narrowed from; a binding that is still
  // narrowed keeps it, and one that is no longer narrowed drops it.
  let narrowedFrom = "";
  if (instanceNarrowed) {
    narrowedFrom = bindings[index].instanceNarrowed
      ? copy bindings[index].narrowedFrom
      : copy bindings[index].typeName;
  }
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: typeName.copyBytes(0, typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed,
    narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: bindings[index].viewOwner.copyBytes(
      0,
      bindings[index].viewOwner.byteLength
    ),
    viewPath: bindings[index].viewPath.copyBytes(
      0,
      bindings[index].viewPath.byteLength
    ),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

function replaceBindingViewOwner(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  in viewOwner: String
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: viewOwner.copyBytes(0, viewOwner.byteLength),
    viewPath: bindings[index].viewPath.copyBytes(
      0,
      bindings[index].viewPath.byteLength
    ),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

function replaceBindingViewPath(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  in viewPath: String
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: bindings[index].viewOwner.copyBytes(
      0,
      bindings[index].viewOwner.byteLength
    ),
    viewPath: viewPath.copyBytes(0, viewPath.byteLength),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

function replaceBindingViewLive(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  viewLive: boolean
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: bindings[index].viewOwner.copyBytes(
      0,
      bindings[index].viewOwner.byteLength
    ),
    viewPath: bindings[index].viewPath.copyBytes(
      0,
      bindings[index].viewPath.byteLength
    ),
    viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership: bindings[index].ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

export function setValueBindingInitialization(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  initialization: NativeInitializationState
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      replaceBindingInitialization(inout bindings, index, initialization);
      return;
    }
  }
}

export function setValueBindingType(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    const narrowed = bindings[index].instanceNarrowed;
    replaceBindingType(inout bindings, index, typeName, narrowed);
    return;
  }
}

// `instanceof` proved the binding holds a `typeName`.
export function narrowValueBindingToInstance(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    // Of the values `instanceof` checks, only a C handle can be a view, and it
    // stays borrowed.
    const borrowed = bindingNameHasPrefix(bindings[index].typeName, "view ");
    const narrowed = borrowed ? `view ${typeName}` : copy typeName;
    replaceBindingType(inout bindings, index, narrowed, true);
    return;
  }
}

// The type an `instanceof`-narrowed binding had before narrowing, or "".
export function valueBindingNarrowedFrom(
  in bindings: Array<NativeValueBinding>,
  in name: String
): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return bindings[index].instanceNarrowed ? copy bindings[index].narrowedFrom : "";
    }
  }
  return "";
}

// A null check proved that the binding holds a `typeName`, not null.
export function narrowValueBindingToNonNull(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in typeName: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    replaceBindingType(inout bindings, index, typeName, bindings[index].instanceNarrowed);
    bindings[index].nullChecked = true;
    return;
  }
}

function declaredBindingType(in binding: NativeValueBinding): String {
  const base = binding.instanceNarrowed ? copy binding.narrowedFrom : copy binding.typeName;
  return binding.nullChecked ? `${base} | null` : base;
}

// The type a binding has without what checks have proved about its value, or
// "" for an unknown name. A closure takes a captured one as it is: what was
// proved outside doesn't end there.
export function valueBindingDeclaredType(in bindings: Array<NativeValueBinding>, in name: String): String {
  let captured = false;
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == "__z_native_closure_scope") captured = true;
    if (bindings[index].name != name) continue;
    return captured ? copy bindings[index].typeName : declaredBindingType(bindings[index]);
  }
  return "";
}

// A closure that borrows `name` counts on what a check proved about it.
export function captureValueBindingNarrowing(inout bindings: Array<NativeValueBinding>, in name: String): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    if (bindings[index].instanceNarrowed || bindings[index].nullChecked) bindings[index].narrowingCaptured = true;
    return;
  }
}

export function valueBindingNarrowingIsCaptured(in bindings: Array<NativeValueBinding>, in name: String): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].narrowingCaptured;
  }
  return false;
}

export function valueBindingIsNarrowed(in bindings: Array<NativeValueBinding>, in name: String): boolean {
  const index = valueBindingIndex(bindings, name);
  return index < bindings.length && (bindings[index].instanceNarrowed || bindings[index].nullChecked);
}

function endBindingNarrowing(inout bindings: Array<NativeValueBinding>, index: usize): void {
  const declared = declaredBindingType(bindings[index]);
  replaceBindingType(inout bindings, index, declared, false);
  bindings[index].nullChecked = false;
}

// The call or assignment at `offset` may have stored any value of the
// binding's declared type: it has that type again.
export function endValueBindingNarrowing(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  offset: usize
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    endBindingNarrowingAt(inout bindings, index, offset);
    return;
  }
}

export function endBindingNarrowingAt(inout bindings: Array<NativeValueBinding>, index: usize, offset: usize): void {
  if (!bindings[index].instanceNarrowed && !bindings[index].nullChecked) return;
  endBindingNarrowing(inout bindings, index);
  bindings[index].narrowingsEnded = bindings[index].narrowingsEnded + 1;
  bindings[index].narrowingEndedAt = offset;
}

// Where the last call or assignment is that ended what a check had proved
// about a binding, or 0.
export function valueBindingNarrowingEndedAt(in bindings: Array<NativeValueBinding>, in name: String): usize {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].narrowingEndedAt;
  }
  return 0;
}

export function valueBindingIsInstanceNarrowed(
  in bindings: Array<NativeValueBinding>,
  in name: String
): boolean {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].instanceNarrowed;
  }
  return false;
}

export function setValueBindingViewOwner(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  in viewOwner: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != name) continue;
    replaceBindingViewOwner(inout bindings, index, viewOwner);
    return;
  }
}

export function valueBindingOwnership(
  in bindings: Array<NativeValueBinding>,
  in name: String
): NativeOwnershipState {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].ownership;
  }
  return NativeOwnershipState.available;
}

function replaceBindingOwnership(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  ownership: NativeOwnershipState
): void {
  bindings[index] = NativeValueBinding({
    name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
    typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
    mutableBinding: bindings[index].mutableBinding,
    borrowedBinding: bindings[index].borrowedBinding,
    matchBorrowedBinding: bindings[index].matchBorrowedBinding,
    classAliasIdentity: bindings[index].classAliasIdentity,
    instanceNarrowed: bindings[index].instanceNarrowed,
    narrowedFrom: copy bindings[index].narrowedFrom,
    nullChecked: bindings[index].nullChecked,
    narrowingsEnded: bindings[index].narrowingsEnded,
    narrowingEndedAt: bindings[index].narrowingEndedAt,
    narrowingCaptured: bindings[index].narrowingCaptured,
    classAliasContained: bindings[index].classAliasContained,
    viewOwner: bindings[index].viewOwner.copyBytes(
      0,
      bindings[index].viewOwner.byteLength
    ),
    viewPath: bindings[index].viewPath.copyBytes(
      0,
      bindings[index].viewPath.byteLength
    ),
    viewLive: bindings[index].viewLive,
    viewUsedPast: bindings[index].viewUsedPast,
    suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
      0,
      bindings[index].suspensionBorrowRoot.byteLength
    ),
    initialization: bindings[index].initialization,
    ownership,
    movedLine: bindings[index].movedLine,
    movedColumn: bindings[index].movedColumn,
    movedLength: bindings[index].movedLength,
    outputParameter: bindings[index].outputParameter,
    ownedViewBearing: bindings[index].ownedViewBearing,
    failed: bindings[index].failed,
    declaredAt: bindings[index].declaredAt,
  });
}

export function setValueBindingOwnership(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  ownership: NativeOwnershipState
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      replaceBindingOwnership(inout bindings, index, ownership);
      return;
    }
  }
}

function setBindingMoveSite(
  inout bindings: Array<NativeValueBinding>,
  index: usize,
  line: usize,
  column: usize,
  length: usize
): void {
  bindings[index].movedLine = line;
  bindings[index].movedColumn = column;
  bindings[index].movedLength = length;
}

// The value moved at `line`:`column`, over `length` bytes of source.
export function markValueBindingMoved(
  inout bindings: Array<NativeValueBinding>,
  in name: String,
  line: usize,
  column: usize,
  length: usize
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      bindings[index].ownership = NativeOwnershipState.moved;
      setBindingMoveSite(inout bindings, index, line, column, length);
      return;
    }
  }
}

// Where a moved or maybe-moved binding moved; line 0 when that is unknown.
export function valueBindingMoveSite(
  in bindings: Array<NativeValueBinding>,
  in name: String
): NativeMoveSite {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      return NativeMoveSite({
        line: bindings[index].movedLine,
        column: bindings[index].movedColumn,
        length: bindings[index].movedLength,
      });
    }
  }
  return NativeMoveSite({ line: 0, column: 0, length: 0 });
}

export function borrowValueBindingInPlace(
  inout bindings: Array<NativeValueBinding>,
  in name: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      bindings[index] = NativeValueBinding({
        name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
        typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
        mutableBinding: false,
        borrowedBinding: true,
        matchBorrowedBinding: bindings[index].matchBorrowedBinding,
        classAliasIdentity: bindings[index].classAliasIdentity,
        instanceNarrowed: bindings[index].instanceNarrowed,
        narrowedFrom: copy bindings[index].narrowedFrom,
        nullChecked: bindings[index].nullChecked,
        narrowingsEnded: bindings[index].narrowingsEnded,
        narrowingEndedAt: bindings[index].narrowingEndedAt,
        narrowingCaptured: bindings[index].narrowingCaptured,
        classAliasContained: bindings[index].classAliasContained,
        viewOwner: bindings[index].viewOwner.copyBytes(
          0,
          bindings[index].viewOwner.byteLength
        ),
        viewPath: bindings[index].viewPath.copyBytes(
          0,
          bindings[index].viewPath.byteLength
        ),
        viewLive: bindings[index].viewLive,
        viewUsedPast: bindings[index].viewUsedPast,
        suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
          0,
          bindings[index].suspensionBorrowRoot.byteLength
        ),
        initialization: bindings[index].initialization,
        ownership: bindings[index].ownership,
        movedLine: bindings[index].movedLine,
        movedColumn: bindings[index].movedColumn,
        movedLength: bindings[index].movedLength,
        outputParameter: bindings[index].outputParameter,
        declaredAt: bindings[index].declaredAt,
      });
      return;
    }
  }
}

export function borrowMatchValueBindingInPlace(
  inout bindings: Array<NativeValueBinding>,
  in name: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      bindings[index] = NativeValueBinding({
        name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
        typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
        mutableBinding: false,
        borrowedBinding: true,
        matchBorrowedBinding: bindings[index].matchBorrowedBinding,
        classAliasIdentity: bindings[index].classAliasIdentity,
        instanceNarrowed: bindings[index].instanceNarrowed,
        narrowedFrom: copy bindings[index].narrowedFrom,
        nullChecked: bindings[index].nullChecked,
        narrowingsEnded: bindings[index].narrowingsEnded,
        narrowingEndedAt: bindings[index].narrowingEndedAt,
        narrowingCaptured: bindings[index].narrowingCaptured,
        classAliasContained: bindings[index].classAliasContained,
        viewOwner: bindings[index].viewOwner.copyBytes(
          0,
          bindings[index].viewOwner.byteLength
        ),
        viewPath: bindings[index].viewPath.copyBytes(
          0,
          bindings[index].viewPath.byteLength
        ),
        viewLive: bindings[index].viewLive,
        viewUsedPast: bindings[index].viewUsedPast,
        suspensionBorrowRoot: name.copyBytes(0, name.byteLength),
        initialization: bindings[index].initialization,
        ownership: bindings[index].ownership,
        movedLine: bindings[index].movedLine,
        movedColumn: bindings[index].movedColumn,
        movedLength: bindings[index].movedLength,
        outputParameter: bindings[index].outputParameter,
        declaredAt: bindings[index].declaredAt,
      });
      return;
    }
  }
}

export function borrowClosureBindingInPlace(
  inout bindings: Array<NativeValueBinding>,
  in name: String
): void {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) {
      bindings[index] = NativeValueBinding({
        name: bindings[index].name.copyBytes(0, bindings[index].name.byteLength),
        typeName: bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength),
        mutableBinding: bindings[index].mutableBinding,
        borrowedBinding: true,
        matchBorrowedBinding: bindings[index].matchBorrowedBinding,
        classAliasIdentity: bindings[index].classAliasIdentity,
        instanceNarrowed: bindings[index].instanceNarrowed,
        narrowedFrom: copy bindings[index].narrowedFrom,
        nullChecked: bindings[index].nullChecked,
        narrowingsEnded: bindings[index].narrowingsEnded,
        narrowingEndedAt: bindings[index].narrowingEndedAt,
        narrowingCaptured: bindings[index].narrowingCaptured,
        classAliasContained: bindings[index].classAliasContained,
        viewOwner: bindings[index].viewOwner.copyBytes(
          0,
          bindings[index].viewOwner.byteLength
        ),
        viewPath: bindings[index].viewPath.copyBytes(
          0,
          bindings[index].viewPath.byteLength
        ),
        viewLive: bindings[index].viewLive,
        viewUsedPast: bindings[index].viewUsedPast,
        suspensionBorrowRoot: bindings[index].suspensionBorrowRoot.copyBytes(
          0,
          bindings[index].suspensionBorrowRoot.byteLength
        ),
        initialization: bindings[index].initialization,
        ownership: bindings[index].ownership,
        movedLine: bindings[index].movedLine,
        movedColumn: bindings[index].movedColumn,
        movedLength: bindings[index].movedLength,
        outputParameter: bindings[index].outputParameter,
        declaredAt: bindings[index].declaredAt,
      });
      return;
    }
  }
}

function mergedInitialization(
  left: NativeInitializationState,
  right: NativeInitializationState
): NativeInitializationState {
  if (left == right) return left;
  return NativeInitializationState.maybeUninitialized;
}

function mergedOwnership(
  left: NativeOwnershipState,
  right: NativeOwnershipState
): NativeOwnershipState {
  if (left == right) return left;
  return NativeOwnershipState.maybeMoved;
}

export function copyBindingFlowStates(
  inout target: Array<NativeValueBinding>,
  in source: Array<NativeValueBinding>
): void {
  let index: usize = 0;
  while (index < target.length && index < source.length) {
    // This binding records the resolver's current lexical context. It is not
    // flow evidence produced by the nested branch or scope.
    if (target[index].name == "__z_native_region_control_flow") {
      index = index + 1;
      continue;
    }
    // Preserve the target's lexical binding metadata while copying the
    // source's flow-sensitive fields. Reconstructing the binding once avoids
    // repeatedly copying every owned String for each individual field update.
    target[index] = NativeValueBinding({
      name: target[index].name.copyBytes(0, target[index].name.byteLength),
      typeName: source[index].typeName.copyBytes(
        0,
        source[index].typeName.byteLength
      ),
      mutableBinding: target[index].mutableBinding,
      borrowedBinding: target[index].borrowedBinding,
      matchBorrowedBinding: target[index].matchBorrowedBinding,
      classAliasIdentity: source[index].classAliasIdentity,
      instanceNarrowed: source[index].instanceNarrowed,
      narrowedFrom: copy source[index].narrowedFrom,
      nullChecked: source[index].nullChecked,
      narrowingsEnded: source[index].narrowingsEnded,
      narrowingEndedAt: source[index].narrowingEndedAt,
      narrowingCaptured: source[index].narrowingCaptured,
      classAliasContained: source[index].classAliasContained,
      viewOwner: source[index].viewOwner.copyBytes(
        0,
        source[index].viewOwner.byteLength
      ),
      viewPath: source[index].viewPath.copyBytes(
        0,
        source[index].viewPath.byteLength
      ),
      viewLive: source[index].viewLive,
      viewUsedPast: target[index].viewUsedPast,
      suspensionBorrowRoot: target[index].suspensionBorrowRoot.copyBytes(
        0,
        target[index].suspensionBorrowRoot.byteLength
      ),
      initialization: source[index].initialization,
      ownership: source[index].ownership,
      movedLine: source[index].movedLine,
      movedColumn: source[index].movedColumn,
      movedLength: source[index].movedLength,
      outputParameter: target[index].outputParameter,
      ownedViewBearing: target[index].ownedViewBearing,
      failed: target[index].failed,
      declaredAt: target[index].declaredAt,
    });
    index = index + 1;
  }
}

// The types, narrowed or not, that `source` gives each of the program's own
// bindings; their flow states stay as `target` has them. Compiler bindings
// (`__z_native...`) keep their merged values, which a loop still needs from
// a branch that left for it.
export function copyBindingNarrowing(
  inout target: Array<NativeValueBinding>,
  in source: Array<NativeValueBinding>
): void {
  let index: usize = 0;
  while (index < target.length && index < source.length) {
    if (!bindingNameHasPrefix(target[index].name, "__z_native")) {
      target[index].typeName = copy source[index].typeName;
      target[index].instanceNarrowed = source[index].instanceNarrowed;
      target[index].narrowedFrom = copy source[index].narrowedFrom;
      target[index].nullChecked = source[index].nullChecked;
      target[index].narrowingsEnded = source[index].narrowingsEnded;
      target[index].narrowingEndedAt = source[index].narrowingEndedAt;
    }
    index = index + 1;
  }
}

function joinNarrowingEnd(inout target: Array<NativeValueBinding>, index: usize, in source: NativeValueBinding): void {
  if (source.narrowingsEnded <= target[index].narrowingsEnded) return;
  target[index].narrowingsEnded = source.narrowingsEnded;
  target[index].narrowingEndedAt = source.narrowingEndedAt;
}

export function mergeBindingFlowStates(
  inout target: Array<NativeValueBinding>,
  in left: Array<NativeValueBinding>,
  in right: Array<NativeValueBinding>
): void {
  let index: usize = 0;
  while (index < target.length && index < left.length && index < right.length) {
    // Preserve the enclosing lexical context instead of leaking a branch's
    // contextual marker into statements that follow the merge.
    if (target[index].name == "__z_native_region_control_flow") {
      index = index + 1;
      continue;
    }
    if (bindingIsClosureCaptureMode(target[index].name)) {
      const mergedCaptureMode = left[index].typeName == "inout"
        || right[index].typeName == "inout"
        ? "inout"
        : "in";
      replaceBindingType(inout target, index, mergedCaptureMode, false);
    } else if (target[index].name == "__z_native_task_loans") {
      // A child-task loan stays live after a merge if any continuing path
      // still holds it.
      const mergedLoans = mergeTaskLoanText(left[index].typeName, right[index].typeName);
      replaceBindingType(inout target, index, mergedLoans, false);
    } else {
      const ended = left[index].narrowingsEnded != target[index].narrowingsEnded
        || right[index].narrowingsEnded != target[index].narrowingsEnded;
      if (left[index].typeName == right[index].typeName) {
        replaceBindingType(inout target, index, left[index].typeName,
          left[index].instanceNarrowed && right[index].instanceNarrowed);
        target[index].nullChecked = left[index].nullChecked;
        if (target[index].instanceNarrowed) {
          target[index].narrowedFrom = copy left[index].narrowedFrom;
        } else if (left[index].instanceNarrowed) {
          const declared = declaredBindingType(left[index]);
          target[index].nullChecked = declared == `${left[index].typeName} | null`;
        }
      } else if (ended) {
        endBindingNarrowing(inout target, index);
      }
      joinNarrowingEnd(inout target, index, left[index]);
      joinNarrowingEnd(inout target, index, right[index]);
    }
    const mergedAlias: usize = left[index].classAliasIdentity
      == right[index].classAliasIdentity
      ? left[index].classAliasIdentity
      : usize(0);
    const bindingName = target[index].name.copyBytes(
      0,
      target[index].name.byteLength
    );
    setValueBindingClassAlias(
      inout target,
      bindingName,
      mergedAlias
    );
    setValueBindingClassAliasContained(
      inout target,
      bindingName,
      mergedAlias > 0
        && left[index].classAliasContained
        && right[index].classAliasContained
    );
    const mergedOwner = mergeViewOwners(
      left[index].viewOwner,
      right[index].viewOwner
    );
    replaceBindingViewOwner(inout target, index, mergedOwner);
    let mergedPath = "";
    if (
      mergedOwner == left[index].viewOwner
      && mergedOwner == right[index].viewOwner
      && left[index].viewPath == right[index].viewPath
    ) mergedPath = left[index].viewPath.copyBytes(
      0,
      left[index].viewPath.byteLength
    );
    replaceBindingViewPath(inout target, index, mergedPath);
    replaceBindingViewLive(
      inout target,
      index,
      left[index].viewLive || right[index].viewLive
    );
    replaceBindingInitialization(
      inout target,
      index,
      mergedInitialization(left[index].initialization, right[index].initialization)
    );
    replaceBindingOwnership(
      inout target,
      index,
      mergedOwnership(left[index].ownership, right[index].ownership)
    );
    // A move on either path is where a later use finds it moved.
    if (left[index].ownership != NativeOwnershipState.available) {
      setBindingMoveSite(inout target, index, left[index].movedLine, left[index].movedColumn,
        left[index].movedLength);
    } else {
      setBindingMoveSite(inout target, index, right[index].movedLine, right[index].movedColumn,
        right[index].movedLength);
    }
    index = index + 1;
  }
}

// Joins `incoming`, another state that reaches the same point, into `target`.
export function joinBindingFlowStates(
  inout target: Array<NativeValueBinding>,
  in incoming: Array<NativeValueBinding>
): void {
  const current = copyValueBindings(target);
  mergeBindingFlowStates(inout target, current, incoming);
}

// Joins the ownership and initialization of `incoming`, another state that
// reaches the same point, into each binding of `target`, and what it no longer
// proves. Answers whether that changed any.
export function joinBindingOwnership(
  inout target: Array<NativeValueBinding>,
  in incoming: Array<NativeValueBinding>
): boolean {
  let changed = false;
  let index: usize = 0;
  while (index < target.length && index < incoming.length) {
    const ownership = mergedOwnership(target[index].ownership, incoming[index].ownership);
    if (
      target[index].ownership == NativeOwnershipState.available
      && incoming[index].ownership != NativeOwnershipState.available
    ) {
      setBindingMoveSite(inout target, index, incoming[index].movedLine, incoming[index].movedColumn,
        incoming[index].movedLength);
    }
    if (ownership != target[index].ownership) {
      replaceBindingOwnership(inout target, index, ownership);
      changed = true;
    }
    const initialization = mergedInitialization(
      target[index].initialization,
      incoming[index].initialization
    );
    if (initialization != target[index].initialization) {
      replaceBindingInitialization(inout target, index, initialization);
      changed = true;
    }
    if (incoming[index].narrowingsEnded > target[index].narrowingsEnded) {
      if (target[index].typeName != incoming[index].typeName) {
        endBindingNarrowing(inout target, index);
        changed = true;
      }
      joinNarrowingEnd(inout target, index, incoming[index]);
    }
    index = index + 1;
  }
  return changed;
}

// Gives the first `count` bindings of `target` their ownership and
// initialization in `source`, and drops what `source` no longer proves.
export function copyBindingOwnership(
  inout target: Array<NativeValueBinding>,
  in source: Array<NativeValueBinding>,
  count: usize
): void {
  let index: usize = 0;
  while (index < count && index < target.length && index < source.length) {
    replaceBindingOwnership(inout target, index, source[index].ownership);
    setBindingMoveSite(inout target, index, source[index].movedLine, source[index].movedColumn,
      source[index].movedLength);
    replaceBindingInitialization(inout target, index, source[index].initialization);
    if (source[index].narrowingsEnded > target[index].narrowingsEnded) {
      if (target[index].typeName != source[index].typeName) endBindingNarrowing(inout target, index);
      joinNarrowingEnd(inout target, index, source[index]);
    }
    index = index + 1;
  }
}

// The bindings where a `break` or `continue` leaves its block. A break's
// state reaches the loop's exit; a continue's also starts the next iteration.
export struct NativeLoopExit {
  continuing: boolean;
  bindings: Array<NativeValueBinding>;
}

// Child-task loans. Each explicit `async scope` opens one task-loan binding
// whose type text lists that scope's live loans: a `loans` header, then one
// line per borrowed argument, `spawn\tmode\troot\tpath\thandle`. The path is
// the root alone for a whole-value loan or `root.field...` for a stored-field
// loan. The handle is the task binding that joins the child, empty until a
// `const` names it. Scope exit drops the binding, which releases the rest.
export function openTaskLoanScope(inout bindings: Array<NativeValueBinding>): void {
  addValueBinding(inout bindings, "__z_native_task_loans", "loans");
}

export function taskLoanScopeIsOpen(in bindings: Array<NativeValueBinding>): boolean {
  const loans = valueBindingType(bindings, "__z_native_task_loans");
  return loans.byteLength > 0;
}

export function taskLoansAreLive(in bindings: Array<NativeValueBinding>): boolean {
  for (const binding of bindings) {
    if (binding.name == "__z_native_task_loans" && binding.typeName.byteLength > 5) return true;
  }
  return false;
}

function taskLoanLines(in loans: String): Array<String> {
  let lines = Array<String>();
  let start: usize = 0;
  while (start < loans.byteLength && loans.byteAt(start) != 10) {
    start = start + 1;
  }
  while (start < loans.byteLength) {
    start = start + 1;
    let end = start;
    while (end < loans.byteLength && loans.byteAt(end) != 10) {
      end = end + 1;
    }
    lines.push(loans.copyBytes(start, end));
    start = end;
  }
  return lines;
}

function taskLoanText(in lines: Array<String>): String {
  let text = "loans";
  for (const line of lines) {
    text = `${text}\n${line}`;
  }
  return text;
}

function taskLoanField(in line: String, field: usize): String {
  let start: usize = 0;
  let current: usize = 0;
  let index: usize = 0;
  while (index <= line.byteLength) {
    if (index == line.byteLength || line.byteAt(index) == 9) {
      if (current == field) return line.copyBytes(start, index);
      current = current + 1;
      start = index + 1;
    }
    index = index + 1;
  }
  return "";
}

function mergeTaskLoanText(in left: String, in right: String): String {
  if (left == right) return left.copyBytes(0, left.byteLength);
  let lines = taskLoanLines(left);
  const loanLines1 = taskLoanLines(right);
  for (const line of loanLines1) {
    let present = false;
    for (const existing of lines) {
      if (existing == line) present = true;
    }
    if (!present) lines.push(line.copyBytes(0, line.byteLength));
  }
  return taskLoanText(lines);
}

// Dotted storage paths under one root overlap when one is a whole-segment
// prefix of the other: `p` covers `p.x`, and `p.x` and `p.y` are disjoint.
function taskLoanPathsOverlap(in left: String, in right: String): boolean {
  const shared = left.byteLength < right.byteLength ? left.byteLength : right.byteLength;
  let index: usize = 0;
  while (index < shared) {
    if (left.byteAt(index) != right.byteAt(index)) return false;
    index = index + 1;
  }
  if (left.byteLength == right.byteLength) return true;
  if (left.byteLength > right.byteLength) return left.byteAt(shared) == 46;
  return right.byteAt(shared) == 46;
}

// The first live child-task loan on `root` that overlaps `path`, as
// `mode\tloanPath`, or "". `mutableOnly` considers only inout loans, the
// ones that exclude even a read.
export function activeTaskLoanConflict(
  in bindings: Array<NativeValueBinding>,
  in root: String,
  in path: String,
  mutableOnly: boolean
): String {
  for (const binding of bindings) {
    if (binding.name != "__z_native_task_loans") continue;
    const loanLines2 = taskLoanLines(binding.typeName);
    for (const line of loanLines2) {
      if (taskLoanField(line, 2) != root) continue;
      const mode = taskLoanField(line, 1);
      if (mutableOnly && mode != "inout") continue;
      const loanPath = taskLoanField(line, 3);
      if (!taskLoanPathsOverlap(loanPath, path)) continue;
      return `${mode}\t${loanPath}`;
    }
  }
  return "";
}

export function taskLoanConflictIsField(in conflict: String, in root: String): boolean {
  const loanPath = taskLoanField(conflict, 1);
  return loanPath.byteLength > root.byteLength;
}

// Records one argument's loan for the child started at `spawn` in the
// innermost task-loan scope. Returns the mode of a live loan that excludes
// it (a child-task loan, or a view, which reads as `in`), or "" once it is
// recorded. Recording the same spawn and path again changes nothing.
export function recordTaskLoan(
  inout bindings: Array<NativeValueBinding>,
  in spawn: String,
  in mode: String,
  in root: String,
  in path: String
): String {
  for (const binding of bindings) {
    if (binding.name != "__z_native_task_loans") continue;
    const loanLines3 = taskLoanLines(binding.typeName);
    for (const line of loanLines3) {
      if (taskLoanField(line, 0) == spawn && taskLoanField(line, 2) == root
        && taskLoanField(line, 3) == path) return "";
    }
  }
  for (const binding of bindings) {
    if (binding.name != "__z_native_task_loans") continue;
    const loanLines4 = taskLoanLines(binding.typeName);
    for (const line of loanLines4) {
      if (taskLoanField(line, 2) != root) continue;
      const existing = taskLoanField(line, 1);
      if (mode != "inout" && existing != "inout") continue;
      const existingPath = taskLoanField(line, 3);
      if (taskLoanPathsOverlap(existingPath, path)) return existing;
    }
  }
  const view = mode == "inout" ? liveViewBindingForStoragePath(bindings, root, path) : "";
  if (view.byteLength > 0) return "in";
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name != "__z_native_task_loans") continue;
    const recorded = `${bindings[index].typeName}\n${spawn}\t${mode}\t${root}\t${path}\t`;
    replaceBindingType(inout bindings, index, recorded, false);
    return "";
  }
  return "";
}

// Names the task binding that joins the child started at `spawn`.
export function bindTaskLoanHandle(
  inout bindings: Array<NativeValueBinding>,
  in spawn: String,
  in handle: String
): void {
  let index: usize = 0;
  while (index < bindings.length) {
    if (bindings[index].name == "__z_native_task_loans") {
      let lines = Array<String>();
      const loanLines5 = taskLoanLines(bindings[index].typeName);
      for (const line of loanLines5) {
        if (taskLoanField(line, 0) != spawn) {
          lines.push(line.copyBytes(0, line.byteLength));
          continue;
        }
        const field0 = taskLoanField(line, 0);
        const field1 = taskLoanField(line, 1);
        const field2 = taskLoanField(line, 2);
        const field3 = taskLoanField(line, 3);
        lines.push(`${field0}\t${field1}\t${field2}\t${field3}\t${handle}`);
      }
      const rebound = taskLoanText(lines);
      replaceBindingType(inout bindings, index, rebound, false);
    }
    index = index + 1;
  }
}

// Joining or cancelling a child releases every loan it holds. Inside a loop
// the release waits for the scope join, as in Stage 0: the next iteration may
// reach the same spawn site before this join.
export function releaseTaskLoans(
  inout bindings: Array<NativeValueBinding>,
  in handle: String
): void {
  if (handle.byteLength == 0) return;
  const region = valueBindingType(bindings, "__z_native_region_control_flow");
  if (region == "loop") return;
  let index: usize = 0;
  while (index < bindings.length) {
    if (bindings[index].name == "__z_native_task_loans") {
      let lines = Array<String>();
      const loanLines6 = taskLoanLines(bindings[index].typeName);
      for (const line of loanLines6) {
        if (taskLoanField(line, 4) != handle) {
          lines.push(line.copyBytes(0, line.byteLength));
        }
      }
      const released = taskLoanText(lines);
      replaceBindingType(inout bindings, index, released, false);
    }
    index = index + 1;
  }
}

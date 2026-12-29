import { dependentDeclarations, hasFailedName, leaveOut, placeOfError } from "./failed-declarations.zs";
import { checkInterrupted } from "./check-interrupt.zs";
import { TextBuffer } from "std/text";
import { requireNumericLiteralRange } from "./semantic-expression-types.zs";
import { validateWrappingShiftCount } from "./semantic-numeric-constants.zs";
import { requireNativeAvailability, requireNativeReferenceAvailability } from "./semantic-native-availability.zs";
import { planNativeObjCSubclass, planNativeObjCSubclasses } from "./semantic-objc-subclass-plans.zs";
import { prepareObjCSelectorReferences, resolveObjCActionReference, validateObjCSelectorTargets } from "./semantic-objc-selectors.zs";
import { validateNativeObjCSubclassRawAccess } from "./semantic-objc-subclass-hygiene.zs";
import {
  nativeObjCSubclassBase,
  prepareNativeObjCSubclassTypes,
  validateNativeObjCSubclassDeclaration,
  validateNativeObjCSubclassDeclarations,
  validateNativeObjCSubclassStorage,
} from "./semantic-objc-subclasses.zs";
import {
  buildResolvedModules,
  findEntryModule,
  isStandardValueExport,
  moduleLoadErrors,
  parseModuleSources,
  resolveModuleOrder,
} from "./module-graph.zs";
import { isStandardModuleHeader } from "./module-paths.zs";
import { appendReturnedTextRoots } from "./module-signatures.zs";
import {
  ParsedModule,
  ParsedModuleBatch,
  functionSymbolIndexAt,
  moduleSymbolIndex,
  moduleBindingName as bindingName,
  reexportSymbolIndex,
} from "./module-symbols.zs";
import {
  isPublicCAbiReservedWord,
  resolveAggregateNames,
  validateModuleNames,
} from "./semantic-names.zs";
import { placeInConstant, requireConstantData, waitsForConstant } from "./semantic-constants.zs";
import { nativeInitializerSelector, optionalSuperclassWrapper } from "./semantic-objc-subclass-bodies.zs";
import {
  fillsObjCObjects,
  methodCallShapeWithOptional,
  namedMethodShapes,
  overloadedMethodShapes,
} from "./semantic-member-lookups.zs";
import {
  buildFactKnown,
  compileTimeNamespaceMember,
  compileTimeSymbol,
  markCompileTimeConstants,
  namesBuildFacts,
  namesTargetFacts,
  targetFactKnown,
  targetFactList,
} from "./comptime.zs";
import {
  applyCallClosures,
  applyWrittenClosure,
  closureCaptureModeBindingName,
  endNarrowingForNextRun,
  finishClosureEffects,
  markVariableInUse,
  nameClosureEffects,
  namedClosureBindingName,
  recordVariableChange,
} from "./semantic-closure-effects.zs";
import {
  NativeCallAccess,
  callAccessAliasPathsOverlap,
  callAccessPathsOverlap,
  pendingAsyncCallShape,
  pendingAsyncCallType,
  pendingThrowingCallShape,
  pendingThrowingCallType,
  registerCallAccess,
  requireSettledExpressionType,
} from "./semantic-call-contracts.zs";
import {
  collectClosureExpressionCaptures,
  collectClosureStatementCaptures,
  nativeClosureFunctionType,
  resolveClosureSignature,
} from "./semantic-closures.zs";
import {
  applyExecutorCaptureMoves,
  prepareExecutorCaptureBindings,
  taskEffectType,
} from "./semantic-executor-placement.zs";
import {
  functionValueBindings,
  prepareFunctionBindings,
} from "./semantic-function-contexts.zs";
import {
  callableSymbolLocation,
  emptySemanticEvidence,
  expressionResolutionIndex,
  foreignValueSymbolLocation,
  recordBindingResolution,
  recordExpressionResolution,
  recordValueResolutionAt,
  asyncScopeErrorOffset,
  asyncScopeValueOffset,
  operandTypeKey,
  vectorOperandKey,
  iteratorStepKey,
  narrowedReadKey,
  narrowedTraitKey,
  constructedTypeKey,
  recordForeignValueResolution,
  valueSymbolTargetName,
  recordForeignCallFacts,
  recordObjCCallFacts,
  recordCallResolution,
  staticMethodValueAt,
  symbolVisibleToModule,
} from "./semantic-evidence.zs";
import {
  declaredMethodName,
  overloadArgumentRank,
  overloadBoundsSuperset,
  overloadDisplay,
  overloadMemberName,
  overloadMethodName,
  overloadMoreSpecialized,
  validateOverloadSets,
} from "./semantic-overloads.zs";
import {
  collectionMethodMutates,
  collectionMethodSignature,
  nativeHandleAddressSignature,
  numericBitsSignature,
  numericBitsType,
  iterationElementType,
  iterationBindingIsBorrowed,
  iterationObjectFieldType,
  numberLiteralType,
  sourceCollectionTypeName,
  collectionHasLength,
  collectionHasCapacity,
  throwingGeneratorHandleType,
  vectorStaticSignature,
} from "./semantic-intrinsics.zs";
import {
  NativeStandardCallShape,
  namespaceHeader,
  nativeStandardCall,
  requireEmbeddedFile,
  timeCall,
} from "./semantic-standard-library.zs";
import {
  substituteAggregateDeclaration,
  substituteConstructorDeclaration,
  substituteDeinitDeclaration,
  substituteFunctionDeclaration,
} from "./semantic-generic-instances.zs";
import { checkedNativeSuperclassHandoff } from "./semantic-objc-handoffs.zs";
import {
  NativeInitializationState,
  NativeOwnershipState,
  NativeValueBinding,
  activeSuspensionBorrowRoot,
  appendIndependentViewOwner,
  allowArenaBundleMove,
  allowArenaStoreMove,
  addBorrowedValueBinding,
  addMatchBorrowedValueBinding,
  addMutableValueBinding,
  addUninitializedMutableValueBinding,
  addValueBinding,
  addViewValueBinding,
  borrowClosureBindingInPlace,
  borrowMatchValueBindingInPlace,
  borrowValueBindingInPlace,
  copyBindingFlowStates,
  copyBindingNarrowing,
  copyBindingOwnership,
  copyValueBindings,
  closeArenaViewBindings,
  expressionViewOrigin,
  lentCaptureBindingName,
  liveViewBindingForOwner,
  liveViewBindingForStoragePath,
  sharedCaptureBindingName,
  textPartBindingName,
  activeTaskLoanConflict,
  bindTaskLoanHandle,
  openTaskLoanScope,
  recordTaskLoan,
  releaseTaskLoans,
  taskLoanConflictIsField,
  taskLoanScopeIsOpen,
  taskLoansAreLive,
  mergeViewOwners,
  invalidateContainedClassAlias,
  markObjectiveCStringCopy,
  restoreContainedClassAlias,
  ownerlessViewOwner,
  setExpressionViewOrigin,
  mergeBindingFlowStates,
  joinBindingFlowStates,
  joinBindingOwnership,
  NativeLoopExit,
  setValueBindingInitialization,
  setValueBindingClassAlias,
  setValueBindingClassAliasContained,
  setValueBindingOwnership,
  markValueBindingMoved,
  narrowValueBindingToInstance,
  narrowValueBindingToNonNull,
  setValueBindingType,
  setValueBindingViewOwner,
  valueBindingInitialization,
  valueBindingClassAlias,
  valueBindingClassAliasIsContained,
  valueBindingIndex,
  valueBindingIsBorrowed,
  valueBindingIsMatchBorrowed,
  valueBindingIsInstanceNarrowed,
  valueBindingIsNarrowed,
  valueBindingNarrowedFrom,
  valueBindingDeclaredType,
  valueBindingNarrowingEndedAt,
  valueBindingNarrowingIsCaptured,
  captureValueBindingNarrowing,
  endValueBindingNarrowing,
  valueBindingIsMutable,
  hasValueBinding,
  valueBindingOwnership,
  valueBindingType,
  valueBindingViewOwner,
  valueBindingViewPath,
  viewOwnerIsOwnerless,
  viewOwnerContains,
} from "./semantic-flow-state.zs";
import {
  NativeForeignModuleContract,
  attachForeignContracts,
} from "./semantic-foreign.zs";
import {
  bindGenericType,
  genericCallError,
  parameterizedTypeName,
  requireGenericConstraints,
  settledContextualType,
  typeMentionsParameter,
} from "./semantic-generic-inference.zs";
import {
  consumeOwnedExpressionNode,
  consumeOwnedExpressionSyntax,
  lentCaptureMoveError,
  sharedCaptureMoveError,
  expressionStorageRootName,
  expressionIsTemporaryMemberPath,
  identifierLookupName,
  markExpressionRootMoved,
  movedValueError,
  requireInitializedBinding,
  requireInitializedOutputParameters,
  requireOwnedClosureEnvironment,
} from "./semantic-expression-ownership.zs";
import {
  implementorTraitWidening,
  traitValueWidening,
  isContextualNumericLiteral,
  isContextualNumericOperand,
  nativeObjectiveCStringConversionCopiesSource,
  nativeBorrowedCallbackType,
  requireExpressionSyntaxType,
  requireExpressionType,
  sharesVariableType,
  verifiedForeignNumericUnderlyingType,
} from "./semantic-expression-types.zs";
import { integerLiteralFits } from "./numeric-literal.zs";
import {
  NativeAggregateConstructionShape,
  NativeMatchShape,
  NativeMatchVariant,
  NativeMethodCallShape,
  activeOwnerMatchesMethod,
  addTypeParameterBindings,
  aggregateConstructionShape,
  aggregateFieldShape,
  callableMethodCallShape,
  cxxMethodCallShape,
  hasKnownAggregate,
  isForeignUnionType,
  isActiveTypeParameter,
  boundIteratorElementType,
  boundObjectiveCClass,
  typeMentionsActiveTypeParameter,
  isKnownMatchVariant,
  matchShape,
  matchVariantIndex,
  methodCallableSignature,
  objectiveCClassPropertyShape,
  rebaseModuleFunctionSignature,
  typeParameterConstraintTraits,
  typeExpressionName,
} from "./semantic-member-lookups.zs";
import {
  LookedUpPlace,
  addMatchArmValueBindings,
  isDefinitelyNonMatchable,
  matchError,
  requireObjectDestructureCleanup,
  requireVisibleField,
  requireVisibleFieldAt,
  viewsNumber,
} from "./semantic-pattern-validation.zs";
import {
  binaryOperatorType,
  operatorOperandType,
  scalarViewValueType,
  typeIsHashed,
  unaryOperatorType,
} from "./semantic-operators.zs";
import {
  lendsForeignHandle,
  foreignHandleExtends,
  ModuleSymbolLocation,
  equivalentTypes,
  rebaseTypeName,
  semanticTypeIdentity,
  sourceTypeDisplayName,
  transparentTypeLocation,
  transparentTypeName,
  typeSatisfiesTrait,
  generatorIteratorElement,
  iteratorElementType,
  inferredTypeSymbolLocation,
  isUnresolvedExternalType,
  objcProtocolChain,
  typeIsZTrait,
  typeSymbolLocation,
  weakTargetTypeSupported,
  objectiveCSuperclass,
} from "./semantic-type-identities.zs";
import {
  NativeFixedArrayShape,
  NativeGenericTypeShape,
  arrayElementType,
  genericTypeShape,
  isFloatTypeName,
  isIntegerTypeName,
  isIntrinsicTypeName,
  isNullableTypeName,
  isNumericTypeName,
  isPlainValueTypeName,
  isTypeSymbolKind,
  isVectorTypeName,
  nativeFunctionDisplayType,
  nativeFunctionSignature,
  nativeFunctionTypeName,
  nativeObjCObjectTypeName,
  nullableTargetType,
  qualifiedTypeBase,
  qualifiedTypeMember,
  stringEndsWith,
  stringStartsWith,
  fixedArrayShape,
  vectorElementType,
  vectorMaskType,
} from "./semantic-type-shapes.zs";
import {
  headerTypeIsAmbiguous,
  traitRequirementMethods,
  typeHasMainExecutorLifecycle,
  constantHoldsData,
  moduleTypeFailures,
  validateModuleTypes,
} from "./semantic-type-validation.zs";
import {
  arenaOwnerBundleFieldName,
  nativeHandleAddressProblem,
  substituteGenericType,
  typeContainsForeignValueStorage,
  typeContainsNativeObjCStorage,
  typeHoldsThreadBoundStorage,
  typeHoldsUntransferableEndpoint,
  typeContainsStoredView,
  typeContainsSlice,
  typeHasCleanup,
  typeHasCleanupOrFunction,
  typeIsNativeFormattable,
  typeRequiresOwnedBinding,
  typeHasCustomConstructor,
  typeIsBorrowedForeignResource,
  typeIsForeignResource,
  typeIsNativeObjCReference,
  typeIsForeignViewOnlyRecord,
  typeIsRetainedParameterViewAggregate,
  typeIsImplicitPlacementCopy,
  typeIsThreadShareable,
  typeIsThreadTransferable,
  typeIsArenaOwnerBundle,
  typeNameIsArena,
  typeMovesOnOwnedUse,
  typeIsSharedOption,
  typeSharesOnAssignment,
  typeSupportsExplicitCopy,
  typeContainsMoveOnlyNative,
  typeIsNativeText,
} from "./semantic-type-ownership.zs";
import {
  CompletionName,
  CompletionProbe,
  DeclarationFailure,
  ErrorReport,
  ModuleCallResolution,
  ModuleFunctionSignature,
  ModuleForeignUnionMatch,
  ModuleForeignUnionMatchVariant,
  ModuleGraph,
  ModuleMatchSubjectType,
  ModuleMethodSignature,
  ModuleOptionalAccessType,
  ModuleClosureCaptures,
  ModuleClosureScope,
  ModuleDefaultArguments,
  ModuleObjCProtocolMethodResolution,
  ModuleObjCAdapterResolution,
  ModuleObjCBindingResolution,
  ModuleObjCBoundProperty,
  ModuleObjCRegistrationResolution,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleResolveNote,
  ModuleSemanticEvidence,
  ModuleSource,
  ModuleStaticMethodValue,
  ModuleStructLiteralResolution,
  ModuleSymbol,
  ModuleSymbolKind,
  ModuleTypeParameterConstraint,
  ModuleTypeSignature,
  ResolvedModule,
  codedModuleResolutionError,
  moduleResolutionError,
  parameterDefaultHelperName,
  comRelease,
  followsComRules,
} from "./semantic-model.zs";
import {
  AggregateDeclaration,
  ArrayBindingKind,
  ConstructorDeclaration,
  DeinitDeclaration,
  Declaration,
  DeclarationKind,
  EnumDeclaration,
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  FieldDeclaration,
  FunctionDeclaration,
  nativeCSpelling,
  ObjectBinding,
  Parameter,
  ParameterMode,
  ReceiverMode,
  StatementArena,
  Statement,
  ModuleConstantDeclaration,
  StatementKind,
  TraitDeclaration,
  TypeParameter,
  TypeReference,
  Visibility,
  Program,
} from "./parser.zs";

function resolutionError(
  kind: ModuleResolveErrorKind,
  in path: String,
  in message: String,
  line: usize,
  column: usize
): ModuleResolveError {
  return moduleResolutionError(kind, path, message, line, column);
}

// What to write instead of calling an intrinsic type that has no call form;
// empty for every other name.
function intrinsicTypeCallAdvice(in base: String): String {
  if (base == "Weak") return "write `weak value` to make a weak reference";
  if (base == "Option") return "write `Option.some(value)` or `Option<T>.none`";
  if (base == "Result") return "`attempt` a call that can throw, or write `Result<T, E>.success(value)`";
  if (base == "String") return "write a string literal or a template";
  return "";
}

function copyBindings(in bindings: Array<String>): Array<String> {
  let copied = Array<String>();
  for (const binding of bindings) {
    copied.push(binding.copyBytes(0, binding.byteLength));
  }
  return copied;
}

function copiedString(in value: String): String {
  const length = value.byteLength;
  return value.copyBytes(0, length);
}

function typeIsClassReference(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  for (const aggregate of module.program.aggregates) {
    if (
      aggregate.kind == DeclarationKind.classDeclaration
      && aggregate.name == typeName
    ) return true;
  }
  const location = inferredTypeSymbolLocation(modules, moduleIndex, typeName);
  return match (in location) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind
      == ModuleSymbolKind.classSymbol;
    none => false;
  };
}

// An enum declared in Z source, not by a header.
function sourceEnumType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const location = inferredTypeSymbolLocation(modules, moduleIndex, typeName);
  return match (in location) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind
      == ModuleSymbolKind.enumSymbol
      && modules[location.moduleIndex].symbols[location.symbolIndex].foreignHeader.byteLength == 0;
    none => false;
  };
}

// A struct or a class, by its own name or as a generic's base.
function typeIsAggregate(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  let name = copy typeName;
  match (genericTypeShape(typeName)) {
    some(generic) => name = copy generic.base;
    none => {}
  }
  for (const aggregate of module.program.aggregates) {
    if (aggregate.name == name) return true;
  }
  const location = inferredTypeSymbolLocation(modules, moduleIndex, name);
  return match (in location) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.structSymbol
      || modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol;
    none => false;
  };
}

// Whether every member a value of `typeName` has is known here, so that naming
// another is an error. A type from a header may have more than its contract
// shows, or no contract at all: the Stage 0 CLI runs this frontend without
// them. What a type parameter has is up to its argument. What a generic type or
// an array holds does not matter.
function membersAreKnown(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in typeName: String
): boolean {
  if (typeName.byteLength == 0) return false;
  match (fixedArrayShape(typeName)) {
    some(_) => return true;
    none => {}
  }
  match (nativeFunctionSignature(typeName)) {
    some(_) => return true;
    none => {}
  }
  const base = match (genericTypeShape(typeName)) {
    some(generic) => copy generic.base;
    none => copy typeName;
  };
  if (typeMentionsActiveTypeParameter(bindings, base)) return false;
  // A C++ namespace can be imported by name: `desktop.Lease`.
  const root = qualifiedTypeBase(base);
  if (isStandardImport(module, root)) return true;
  if (isUnresolvedExternalType(modules, moduleIndex, base) || isUnresolvedExternalType(modules, moduleIndex, root)) {
    return false;
  }
  return match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].foreignHeader.byteLength == 0;
    none => true;
  };
}

// The built-in type `typeName` is an alias of, with that type's members, or
// `typeName` itself. `?.` reads what an Option holds, so that counts too.
function builtinTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): String {
  if (stringStartsWith(typeName, "view ")) {
    const target = typeName.copyBytes(5, typeName.byteLength);
    const actual = builtinTypeName(modules, moduleIndex, target);
    return `view ${actual}`;
  }
  const actual = transparentTypeName(modules, moduleIndex, typeName);
  match (genericTypeShape(actual)) {
    some(option) => if (option.base == "Option" && option.arguments.length == 1) {
      const payload = builtinTypeName(modules, moduleIndex, option.arguments[0]);
      return `Option<${payload}>`;
    }
    none => {}
  }
  if (actual == typeName) return actual;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, actual)) {
    some(_) => copy typeName;
    none => actual;
  };
}

function shownTypeName(in typeName: String): String {
  const signature = nativeFunctionDisplayType(typeName);
  return signature.byteLength > 0 ? copy signature : copy typeName;
}

// The type of the field that the entry at `position` of an object pattern
// takes from a `sourceType`, empty when `sourceType` has no such field.
function patternFieldType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in entries: Array<ObjectBinding>,
  position: usize,
  in sourceType: String
): String throws ModuleResolveError {
  let earlier: usize = 0;
  while (earlier < position) {
    if (entries[earlier].fieldName == entries[position].fieldName) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
        `object pattern repeats field "${entries[position].fieldName}"`,
        entries[position].fieldLine, entries[position].fieldColumn, entries[position].fieldName.byteLength);
    }
    earlier = earlier + 1;
  }
  match (aggregateFieldShape(modules, moduleIndex, sourceType, entries[position].fieldName)) {
    some(field) => {
      try requireVisibleFieldAt(module, modules, moduleIndex, bindings, field,
        entries[position].fieldLine, entries[position].fieldColumn);
      return copy field.typeName;
    }
    none => return "";
  }
}

function aggregateClassAliasFieldBindingName(
  in owner: String,
  in field: String
): String {
  return `__z_native_class_field_alias:${owner}\t${field}`;
}

function memoryReplaceClassAliasBindingName(offset: usize): String {
  return `__z_native_memory_replace_alias:${offset}`;
}

function directAggregateClassAliasNodeIdentity(
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): usize {
  if (
    tree.nodes[index].kind != ExpressionKind.memberExpression
    || tree.nodes[index].children.length != 1
  ) return 0;
  const receiver = tree.nodes[index].children[0];
  if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression) {
    return 0;
  }
  const owner = identifierLookupName(tree.nodes[receiver].value);
  const field = identifierLookupName(tree.nodes[index].value);
  const bindingName = aggregateClassAliasFieldBindingName(owner, field);
  return valueBindingClassAlias(bindings, bindingName);
}

function callAccessClassType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in root: String
): String {
  let typeName = valueBindingType(bindings, root);
  if (typeName.byteLength == 0) {
    let separator: usize = 0;
    while (separator < root.byteLength && root.byteAt(separator) != 46) {
      separator = separator + 1;
    }
    if (separator < root.byteLength) {
      const owner = root.copyBytes(0, separator);
      const field = root.copyBytes(separator + 1, root.byteLength);
      const ownerType = valueBindingType(bindings, owner);
      match (aggregateFieldShape(modules, moduleIndex, ownerType, field)) {
        some(shape) => { typeName = copy shape.typeName; }
        none => {}
      }
    }
  }
  // Missing provenance can alias another instance of the same nominal class,
  // not an unrelated class. Compare resolved declarations, not import spelling.
  return match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol
      ? `${location.moduleIndex}:${location.symbolIndex}` : "";
    none => "";
  };
}

function directAggregateClassAliasNodeMayAlias(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  if (
    tree.nodes[index].kind != ExpressionKind.memberExpression
    || tree.nodes[index].children.length != 1
  ) return false;
  const receiver = tree.nodes[index].children[0];
  if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression) {
    return false;
  }
  const owner = identifierLookupName(tree.nodes[receiver].value);
  const field = identifierLookupName(tree.nodes[index].value);
  const bindingName = aggregateClassAliasFieldBindingName(owner, field);
  const trackedType = valueBindingType(bindings, bindingName);
  if (trackedType.byteLength > 0) return true;
  // Borrowed aggregate parameters have no constructor history in this scope.
  // Their ARC fields may still refer to the same object; missing identity
  // evidence must not turn different field names into a disjointness proof.
  const ownerType = valueBindingType(bindings, owner);
  return match (aggregateFieldShape(modules, moduleIndex, ownerType, field)) {
    some(shape) => typeIsClassReference(module, modules, moduleIndex, shape.typeName);
    none => false;
  };
}

function expressionNodeClassAliasIdentity(
  in tree: ExpressionTree,
  root: usize,
  in bindings: Array<NativeValueBinding>,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize
): usize {
  if (tree.nodes[root].kind == ExpressionKind.callExpression) {
    const replacementBinding = memoryReplaceClassAliasBindingName(
      tree.nodes[root].offset
    );
    const replaced = valueBindingClassAlias(
      bindings,
      replacementBinding
    );
    if (replaced > 0) return replaced;
  }
  const projected = directAggregateClassAliasNodeIdentity(
    tree,
    root,
    bindings
  );
  if (projected > 0) return projected;
  if (
    tree.nodes[root].kind == ExpressionKind.unaryExpression
    && tree.nodes[root].value == "move"
    && tree.nodes[root].children.length == 1
  ) {
    const child = tree.nodes[root].children[0];
    return expressionNodeClassAliasIdentity(
      tree,
      child,
      bindings,
      modules,
      moduleIndex
    );
  }
      if (
        tree.nodes[root].kind == ExpressionKind.callExpression
        && tree.nodes[root].children.length > 0
      ) {
        const callee = tree.nodes[root].children[0];
        if (
          tree.nodes[callee].kind == ExpressionKind.memberExpression
          && tree.nodes[callee].value == "get"
          && tree.nodes[callee].children.length == 1
        ) {
          const receiver = tree.nodes[callee].children[0];
          match (foreignValueSymbolLocation(
            modules,
            moduleIndex,
            tree,
            receiver,
            bindings
          )) {
            some(location) => match (genericTypeShape(
              modules[location.moduleIndex].symbols[location.symbolIndex].valueType
            )) {
              some(generic) => {
                if (generic.base == "Once" && generic.arguments.length == 1) {
                  return moduleClassAliasIdentity(modules, location);
                }
              }
              none => {}
            }
            none => {}
          }
        }
        match (callableSymbolLocation(modules, moduleIndex, tree, callee, bindings)) {
          some(location) => match (in modules[location.moduleIndex]
            .symbols[location.symbolIndex].functionSignature) {
            some(signature) => {
              // An overloaded name does not say which member the call reached.
              if (
                signature.classIdentitySource.byteLength > 0
                && !modules[location.moduleIndex].symbols[location.symbolIndex].overloaded
              ) {
                const sourceIndex = moduleSymbolIndex(
                  modules[location.moduleIndex],
                  signature.classIdentitySource
                );
                if (
                  sourceIndex < modules[location.moduleIndex].symbols.length
                  && modules[location.moduleIndex].symbols[sourceIndex].kind
                    == ModuleSymbolKind.constantSymbol
                ) return moduleClassAliasIdentity(
                  modules,
                  ModuleSymbolLocation({
                    moduleIndex: location.moduleIndex,
                    symbolIndex: sourceIndex,
                  })
                );
              }
            }
            none => {}
          }
          none => {}
        }
      }
      if (tree.nodes[root].kind == ExpressionKind.identifierExpression) {
        const name = identifierLookupName(tree.nodes[root].value);
        const existing = valueBindingClassAlias(bindings, name);
        return existing > 0
          ? existing
          : localClassAliasIdentity(tree.nodes[root].offset);
      }
      if (
        tree.nodes[root].kind == ExpressionKind.argumentReferenceExpression
        && tree.nodes[root].children.length == 1
      ) {
        const name = identifierLookupName(
          tree.nodes[tree.nodes[root].children[0]].value
        );
        const existing = valueBindingClassAlias(bindings, name);
        return existing > 0
          ? existing
          : localClassAliasIdentity(tree.nodes[root].offset);
      }
      return localClassAliasIdentity(tree.nodes[root].offset);
}

function expressionClassAliasIdentity(
  in expression: ExpressionSyntax,
  in bindings: Array<NativeValueBinding>,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize
): usize {
  return match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      select expressionNodeClassAliasIdentity(
        tree,
        root,
        bindings,
        modules,
        moduleIndex
      );
    }
    none => localClassAliasIdentity(expression.offset);
  };
}

function setAggregateClassAliasField(
  inout bindings: Array<NativeValueBinding>,
  in owner: String,
  in field: String,
  in fieldType: String,
  identity: usize
): void {
  const bindingName = aggregateClassAliasFieldBindingName(owner, field);
  const existingType = valueBindingType(bindings, bindingName);
  if (existingType.byteLength == 0) {
    addValueBinding(inout bindings, bindingName, fieldType);
  }
  setValueBindingClassAlias(inout bindings, bindingName, identity);
}

function recordAggregateClassAliasFields(
  in module: ParsedModule,
  in expression: ExpressionSyntax,
  in bindingName: String,
  in storedType: String,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  inout bindings: Array<NativeValueBinding>
): void {
  match (aggregateConstructionShape(modules, moduleIndex, storedType)) {
    some(construction) => {
      if (!construction.valueStruct) return;
      for (const fieldName of construction.allFields) {
        match (aggregateFieldShape(
          modules,
          moduleIndex,
          storedType,
          fieldName
        )) {
          some(field) => {
            if (typeIsClassReference(
              module,
              modules,
              moduleIndex,
              field.typeName
            )) setAggregateClassAliasField(
              inout bindings,
              bindingName,
              fieldName,
              field.typeName,
              0
            );
          }
          none => {}
        }
      }
    }
    none => return;
  }
  match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      if (
        tree.nodes[root].kind == ExpressionKind.callExpression
        && tree.nodes[root].children.length > 0
      ) {
        const callee = tree.nodes[root].children[0];
        match (callableSymbolLocation(modules, moduleIndex, tree, callee, bindings)) {
          some(location) => match (in modules[location.moduleIndex]
            .symbols[location.symbolIndex].functionSignature) {
            some(signature) => {
              let sourceIndex: usize = 0;
              while (
                !modules[location.moduleIndex].symbols[location.symbolIndex].overloaded
                && sourceIndex < signature.classIdentityFieldNames.length
                && sourceIndex < signature.classIdentityParameterIndices.length
              ) {
                const fieldName = view signature.classIdentityFieldNames[sourceIndex];
                const parameterIndex = signature.classIdentityParameterIndices[sourceIndex];
                const argumentIndex = parameterIndex + 1;
                if (argumentIndex < tree.nodes[root].children.length) {
                  const argumentNode = tree.nodes[root].children[argumentIndex];
                  match (aggregateFieldShape(
                    modules,
                    moduleIndex,
                    storedType,
                    fieldName
                  )) {
                    some(field) => {
                      if (typeIsClassReference(
                        module,
                        modules,
                        moduleIndex,
                        field.typeName
                      )) setAggregateClassAliasField(
                        inout bindings,
                        bindingName,
                        fieldName,
                        field.typeName,
                        expressionNodeClassAliasIdentity(
                          tree,
                          argumentNode,
                          bindings,
                          modules,
                          moduleIndex
                        )
                      );
                    }
                    none => {}
                  }
                }
                sourceIndex = sourceIndex + 1;
              }
              if (signature.classIdentityFieldNames.length > 0) return;
            }
            none => {}
          }
          none => {}
        }
      }
      if (
        tree.nodes[root].kind != ExpressionKind.callExpression
        || tree.nodes[root].children.length != 2
      ) return;
      const callee = tree.nodes[root].children[0];
      const constructionType = typeExpressionName(tree, callee);
      if (!equivalentTypes(
        modules,
        moduleIndex,
        storedType,
        constructionType
      )) return;
      match (typeSymbolLocation(modules, moduleIndex, constructionType)) {
        some(location) => {
          if (
            modules[location.moduleIndex].symbols[location.symbolIndex].kind
              != ModuleSymbolKind.structSymbol
          ) return;
        }
        none => return;
      }
      const object = tree.nodes[root].children[1];
      if (tree.nodes[object].kind != ExpressionKind.objectExpression) return;
      let index: usize = 0;
      while (
        index < tree.nodes[object].children.length
        && index < tree.nodes[object].labels.length
      ) {
        const fieldName = tree.nodes[object].labels[index].copyBytes(
          0,
          tree.nodes[object].labels[index].byteLength
        );
        if (fieldName == "...") return;
        match (aggregateFieldShape(
          modules,
          moduleIndex,
          storedType,
          fieldName
        )) {
          some(field) => {
            if (typeIsClassReference(
              module,
              modules,
              moduleIndex,
              field.typeName
            )) {
              const fieldNode = tree.nodes[object].children[index];
              setAggregateClassAliasField(
                inout bindings,
                bindingName,
                fieldName,
                field.typeName,
                expressionNodeClassAliasIdentity(
                  tree,
                  fieldNode,
                  bindings,
                  modules,
                  moduleIndex
                )
              );
            }
          }
          none => {}
        }
        index = index + 1;
      }
    }
    none => {}
  }
}

function localClassAliasIdentity(offset: usize): usize {
  // Lexical identities are even; canonical module-cell identities are odd.
  // That makes the two namespaces disjoint without carrying runtime metadata.
  return (offset + 1) * 2;
}

function moduleClassAliasIdentity(
  in modules: Array<ResolvedModule>,
  in location: ModuleSymbolLocation
): usize {
  let ordinal: usize = 0;
  let index: usize = 0;
  while (index < location.moduleIndex) {
    ordinal = ordinal + modules[index].symbols.length;
    index = index + 1;
  }
  return (ordinal + location.symbolIndex) * 2 + 1;
}

function expressionNodeClassAliasIsContained(
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  if (tree.nodes[index].kind == ExpressionKind.callExpression) {
    const replacement = memoryReplaceClassAliasBindingName(
      tree.nodes[index].offset
    );
    const replacementType = valueBindingType(bindings, replacement);
    if (replacementType.byteLength > 0) {
      return valueBindingClassAliasIsContained(bindings, replacement);
    }
  }
  if (tree.nodes[index].kind == ExpressionKind.newExpression) return true;
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(tree.nodes[index].value);
    return valueBindingClassAliasIsContained(
      bindings,
      name
    );
  }
  if (
    tree.nodes[index].kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[index].children.length == 1
  ) {
    const name = identifierLookupName(
      tree.nodes[tree.nodes[index].children[0]].value
    );
    return valueBindingClassAliasIsContained(
      bindings,
      name
    );
  }
  if (
    tree.nodes[index].kind == ExpressionKind.unaryExpression
    && tree.nodes[index].value == "move"
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return expressionNodeClassAliasIsContained(
      tree,
      child,
      bindings
    );
  }
  return false;
}

function expressionClassAliasIsContained(
  in expression: ExpressionSyntax,
  in bindings: Array<NativeValueBinding>,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  return match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      if (tree.nodes[root].kind == ExpressionKind.newExpression) {
        match (typeSymbolLocation(modules, moduleIndex, typeName)) {
          some(location) => match (
            in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
          ) {
            some(signature) => {
              if (signature.constructors.length > 0) return false;
            }
            none => {}
          }
          none => {}
        }
      }
      return expressionNodeClassAliasIsContained(tree, root, bindings);
    }
    none => false;
  };
}

function invalidateLocallyContainedClassBinding(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in root: String,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  if (
    root.byteLength == 0
    || !valueBindingClassAliasIsContained(bindings, root)
  ) return;
  const view = liveViewBindingForOwner(bindings, root);
  if (view.byteLength > 0) throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `cannot let ARC class identity "${root}" escape while view "${view}" is live`,
    tree.nodes[index].line,
    tree.nodes[index].column
  );
  invalidateContainedClassAlias(
    inout bindings,
    valueBindingClassAlias(bindings, root)
  );
}

function invalidateLocallyContainedClassNode(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const root = expressionStorageRootName(tree, index);
  try invalidateLocallyContainedClassBinding(
    module,
    tree,
    index,
    root,
    inout bindings
  );
}

function expressionCapabilityAccess(
  in tree: ExpressionTree,
  index: usize
): String {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.argumentReferenceExpression) {
    return tree.nodes[index].value.copyBytes(0, tree.nodes[index].value.byteLength);
  }
  if (
    kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return expressionCapabilityAccess(tree, child);
  }
  return "";
}

function expressionCapabilityBindingIndex(
  in tree: ExpressionTree,
  index: usize
): usize {
  const kind = tree.nodes[index].kind;
  if (
    kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return expressionCapabilityBindingIndex(tree, child);
  }
  if (
    kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return expressionCapabilityBindingIndex(tree, child);
  }
  return index;
}

function expressionDirectFieldPath(
  in tree: ExpressionTree,
  index: usize
): String {
  const root = expressionStorageRootName(tree, index);
  if (root.byteLength == 0) return "";
  let reversed = Array<String>();
  let current = index;
  if (tree.nodes[current].kind == ExpressionKind.argumentReferenceExpression) {
    if (tree.nodes[current].children.length != 1) return root;
    current = tree.nodes[current].children[0];
  }
  while (
    tree.nodes[current].kind == ExpressionKind.memberExpression
    && tree.nodes[current].children.length == 1
  ) {
    if (tree.nodes[current].optionalAccess) return root;
    reversed.push(tree.nodes[current].value.copyBytes(
      0,
      tree.nodes[current].value.byteLength
    ));
    current = tree.nodes[current].children[0];
  }
  if (
    tree.nodes[current].kind != ExpressionKind.identifierExpression
    && tree.nodes[current].kind != ExpressionKind.argumentBindingExpression
  ) return root;
  let path = root.copyBytes(0, root.byteLength);
  let fieldIndex = reversed.length;
  while (fieldIndex > 0) {
    fieldIndex = fieldIndex - 1;
    path = `${path}.${reversed[fieldIndex]}`;
  }
  return path;
}

// An indexed mutation still belongs to its containing owned collection field.
// Never distinguish dynamic elements or carry that proof through shared identity.
function expressionOwnedMutationPath(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  arrayReceiverOnly: boolean
): String {
  const root = expressionStorageRootName(tree, index);
  if (root.byteLength == 0) return "";
  let parts = Array<usize>();
  let current = index;
  while (tree.nodes[current].kind == ExpressionKind.memberExpression
    || tree.nodes[current].kind == ExpressionKind.indexExpression) {
    if (tree.nodes[current].optionalAccess || tree.nodes[current].children.length == 0) return root;
    parts.push(current);
    current = tree.nodes[current].children[0];
  }
  if (tree.nodes[current].kind != ExpressionKind.identifierExpression) return root;
  let ownerType = valueBindingType(bindings, root);
  let path = root.copyBytes(0, root.byteLength);
  let indexed = false;
  let position = parts.length;
  while (position > 0) {
    position = position - 1;
    const part = parts[position];
    ownerType = transparentTypeName(modules, moduleIndex, ownerType);
    if (tree.nodes[part].kind == ExpressionKind.memberExpression) {
      if (typeIsClassReference(module, modules, moduleIndex, ownerType)
        && position + 1 != parts.length) return root;
      match (aggregateFieldShape(modules, moduleIndex, ownerType, tree.nodes[part].value)) {
        some(field) => {
          if (field.objectiveCGetter.byteLength > 0) return root;
          if (!indexed) path = `${path}.${field.name}`;
          ownerType = field.typeName.copyBytes(0, field.typeName.byteLength);
        }
        none => return root;
      }
    } else {
      if (stringStartsWith(ownerType, "Slice<") || ownerType == "embed.StaticBytes") return root;
      const element = arrayElementType(ownerType);
      if (element.byteLength == 0) return root;
      indexed = true;
      ownerType = move element;
    }
  }
  if (arrayReceiverOnly) {
    const canonical = transparentTypeName(modules, moduleIndex, ownerType);
    if (!stringStartsWith(canonical, "Array<")) return root;
  }
  return path;
}

function projectedFieldCount(in tree: ExpressionTree, index: usize): usize {
  let count: usize = 0;
  let current = index;
  if (
    tree.nodes[current].kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[current].children.length == 1
  ) current = tree.nodes[current].children[0];
  while (
    tree.nodes[current].kind == ExpressionKind.memberExpression
    && tree.nodes[current].children.length == 1
  ) {
    count = count + 1;
    current = tree.nodes[current].children[0];
  }
  return count;
}

function requireProjectedCapabilityValuePath(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  mutableAccess: boolean
): void throws ModuleResolveError {
  if (projectedFieldCount(tree, index) == 0) return;
  const root = expressionStorageRootName(tree, index);
  let ownerType = valueBindingType(bindings, root);
  let reversed = Array<String>();
  let current = index;
  if (
    tree.nodes[current].kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[current].children.length == 1
  ) current = tree.nodes[current].children[0];
  while (
    tree.nodes[current].kind == ExpressionKind.memberExpression
    && tree.nodes[current].children.length == 1
  ) {
    reversed.push(tree.nodes[current].value.copyBytes(
      0,
      tree.nodes[current].value.byteLength
    ));
    current = tree.nodes[current].children[0];
  }
  let fieldIndex = reversed.length;
  const rootIsDirectClass = typeIsClassReference(
    module,
    modules,
    moduleIndex,
    ownerType
  );
  let stableSharedProjection = false;
  if (rootIsDirectClass && !mutableAccess && reversed.length > 0) {
    match (aggregateFieldShape(
      modules,
      moduleIndex,
      ownerType,
      reversed[reversed.length - 1]
    )) {
      some(field) => stableSharedProjection = field.readonlyField;
      none => {}
    }
  }
  if (
    rootIsDirectClass
    && !stableSharedProjection
    && !valueBindingClassAliasIsContained(bindings, root)
  ) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `class-field projection requires locally contained ARC identity "${root}"`,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  while (fieldIndex > 0) {
    fieldIndex = fieldIndex - 1;
    const directClassField = fieldIndex + 1 == reversed.length
      && rootIsDirectClass;
    if (
      typeIsClassReference(module, modules, moduleIndex, ownerType)
      && !directClassField
    ) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "projected capability access currently crosses fixed-layout value-struct fields only",
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
    match (aggregateFieldShape(
      modules,
      moduleIndex,
      ownerType,
      reversed[fieldIndex]
    )) {
      some(field) => {
        if (mutableAccess && field.objectiveCGetter.byteLength > 0) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `Objective-C property "${field.name}" cannot be passed as inout; property setter lowering remains deferred`,
            tree.nodes[index].line,
            tree.nodes[index].column
          );
        }
        if (mutableAccess && field.readonlyField) throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `cannot pass readonly field "${field.name}" as inout`,
          tree.nodes[index].line,
          tree.nodes[index].column
        );
        ownerType = field.typeName.copyBytes(0, field.typeName.byteLength);
      }
      none => {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "projected capability access currently crosses fixed-layout value-struct fields only",
          tree.nodes[index].line,
          tree.nodes[index].column
        );
      }
    }
  }
  if (
    typeIsClassReference(module, modules, moduleIndex, ownerType)
    && (
      mutableAccess
      || !isNativeObjectiveCObjectType(modules, moduleIndex, ownerType)
    )
  ) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "projected capability access cannot borrow ARC class identity in this shape-stability tier",
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
}

function copyIndices(in indices: Array<usize>): Array<usize> {
  let copied = Array<usize>();
  for (const index of indices) {
    copied.push(index);
  }
  return copied;
}

// The target has already been inferred, so each member/index receiver has
// recorded type evidence. Walk the storage path without re-evaluating indices
// or calls (which could duplicate ownership effects). The leaf's constructor
// initialization exception is handled by the assignment checker separately.
function requireWritableAssignmentAncestors(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in evidence: ModuleSemanticEvidence,
  includeLeaf: boolean
): void throws ModuleResolveError {
  let current = index;
  while (
    (tree.nodes[current].kind == ExpressionKind.memberExpression
      && tree.nodes[current].children.length == 1)
    || (tree.nodes[current].kind == ExpressionKind.indexExpression
      && tree.nodes[current].children.length == 2)
  ) {
    const receiver = tree.nodes[current].children[0];
    if ((includeLeaf || current != index) && tree.nodes[current].kind == ExpressionKind.memberExpression) {
      const storedIndex = expressionResolutionIndex(evidence, tree.nodes[receiver].offset);
      if (storedIndex < evidence.expressionResolutions.length) {
        const ownerType = view evidence.expressionResolutions[storedIndex].typeName;
        match (aggregateFieldShape(modules, moduleIndex, ownerType, tree.nodes[current].value)) {
          some(field) => {
            if (field.readonlyField) throw resolutionError(
              ModuleResolveErrorKind.unknownMember,
              module.path,
              `cannot assign to readonly field "${field.name}"`,
              tree.nodes[index].line,
              tree.nodes[index].column
            );
          }
          none => {}
        }
      }
    }
    current = receiver;
  }
}

// Expected-type inference can check a closure more than once; the last
// check's scope is the closure's.
function recordClosureCaptures(
  offset: usize,
  in captures: Array<String>,
  inout evidence: ModuleSemanticEvidence
): void {
  let index: usize = 0;
  while (index < evidence.closureCaptures.length) {
    if (evidence.closureCaptures[index].offset == offset) {
      evidence.closureCaptures[index].names = copy captures;
      return;
    }
    index = index + 1;
  }
  evidence.closureCaptures.push(ModuleClosureCaptures({ offset, names: copy captures }));
}

function recordAssignableCaptures(
  offset: usize,
  in captures: Array<String>,
  in bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  let assignable = Array<String>();
  for (const capture of captures) {
    if (valueBindingIsMutable(bindings, capture)) assignable.push(copy capture);
  }
  let index: usize = 0;
  while (index < evidence.closureCaptures.length) {
    if (evidence.closureCaptures[index].offset == offset) {
      evidence.closureCaptures[index].assignable = move assignable;
      return;
    }
    index = index + 1;
  }
}

function recordClosureScope(
  in tree: ExpressionTree,
  index: usize,
  in parameterTypes: Array<String>,
  inout evidence: ModuleSemanticEvidence
): void {
  let parameterNames = Array<String>();
  let parameterLines = Array<usize>();
  let parameterColumns = Array<usize>();
  for (const child of tree.nodes[index].children) {
    if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) {
      parameterNames.push(copy tree.nodes[child].value);
      parameterLines.push(tree.nodes[child].line);
      parameterColumns.push(tree.nodes[child].column);
    }
  }
  const entry = ModuleClosureScope({
    offset: tree.nodes[index].offset,
    endOffset: tree.nodes[index].endOffset,
    parameterNames,
    parameterTypes: copy parameterTypes,
    parameterLines,
    parameterColumns,
  });
  let existing: usize = 0;
  while (existing < evidence.closureScopes.length) {
    if (evidence.closureScopes[existing].offset == entry.offset) break;
    existing = existing + 1;
  }
  if (existing < evidence.closureScopes.length) {
    evidence.closureScopes[existing] = move entry;
  } else {
    evidence.closureScopes.push(move entry);
  }
}

function closureCaptureNames(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): Array<String> {
  let localNames = Array<String>();
  for (const child of tree.nodes[index].children) {
    if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) {
      localNames.push(tree.nodes[child].value.copyBytes(
        0,
        tree.nodes[child].value.byteLength
      ));
    }
  }
  let captures = Array<String>();
  let bodyKind = "expression";
  if (tree.nodes[index].labels.length > 2) {
    bodyKind = tree.nodes[index].labels[2].copyBytes(
      0,
      tree.nodes[index].labels[2].byteLength
    );
  }
  if (bodyKind == "block") {
    let bodyNames = copyBindings(localNames);
    const statements = copyIndices(tree.nodes[index].statements);
    collectClosureStatementCaptures(
      arena,
      tree,
      statements,
      bindings,
      inout bodyNames,
      inout captures
    );
  } else {
    for (const child of tree.nodes[index].children) {
      if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) {
        continue;
      }
      collectClosureExpressionCaptures(
        arena,
        tree,
        child,
        bindings,
        localNames,
        inout captures
      );
    }
  }
  return captures;
}

function threadBodyClosureBindingName(offset: usize): String {
  return `__z_native_thread_body_closure_${offset}`;
}

// Marks a closure its destination runs exactly once, whose body may give away
// the values it captured.
function runOnceClosureBindingName(offset: usize): String {
  return `__z_native_run_once_closure_${offset}`;
}

function closureCaptureClassMutationBindingName(in capture: String): String {
  return `__z_native_closure_class_mutation_${capture}`;
}

function closureCaptureEvidenceBindingName(
  offset: usize,
  in capture: String
): String {
  return `__z_native_closure_capture_evidence_${offset}_${capture}`;
}

// A call spelled `values.slice(start, end)` passed directly where a Slice
// parameter expects it: the one position a Slice range may appear.
function sliceRangeArgumentBindingName(offset: usize): String {
  return `__z_native_slice_range:${offset}`;
}

// The receiver of a call spelled `values.slice(start, end)`.
function sliceRangeReceiverNode(in tree: ExpressionTree, index: usize): Option<usize> {
  if (tree.nodes[index].kind != ExpressionKind.callExpression || tree.nodes[index].children.length == 0) {
    return Option<usize>.none;
  }
  const callee = tree.nodes[index].children[0];
  if (
    tree.nodes[callee].kind != ExpressionKind.memberExpression
    || tree.nodes[callee].value != "slice"
    || tree.nodes[callee].optionalAccess
    || tree.nodes[callee].children.length != 1
  ) return Option<usize>.none;
  return Option.some(tree.nodes[callee].children[0]);
}

function contextualExpectedBindingName(offset: usize): String {
  return `__z_native_contextual_expected:${offset}`;
}

function loopSelectTypeBindingName(): String {
  return "__z_native_loop_select_type";
}

function placedResultSelectBindingName(): String {
  return "__z_native_placed_result_select";
}

// Inside `attempt async scope` a `try` or `throw` fails the scope. Its error
// type comes from the binding's annotation or, with this marker in the error
// binding, from the first `try` or `throw` in the scope.
function inferredScopeErrorMarker(offset: usize): String {
  return `__z_native_scope_error:${offset}`;
}

// Where an inferred scope error is recorded, or 0 when the error is declared.
function inferredScopeErrorOffset(in errorType: String): usize {
  const prefix = "__z_native_scope_error:";
  if (!stringStartsWith(errorType, prefix)) return 0;
  const scopeOffset = errorType.copyBytes(prefix.byteLength, errorType.byteLength);
  return asyncScopeErrorOffset(decimalLabel(scopeOffset));
}

// The error type a `try` propagates to: the enclosing declaration's, or the
// attempted scope's, which this propagation decides when it is the first.
function propagatedErrorType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in enclosingError: String,
  in propagated: String,
  line: usize,
  column: usize,
  inout evidence: ModuleSemanticEvidence
): String {
  const errorOffset = inferredScopeErrorOffset(enclosingError);
  if (errorOffset == 0) return copy enclosingError;
  const decided = expressionResolutionIndex(evidence, errorOffset);
  if (decided < evidence.expressionResolutions.length) {
    return copy evidence.expressionResolutions[decided].typeName;
  }
  recordValueResolutionAt(modules, moduleIndex, errorOffset, line, column, propagated, inout evidence);
  return copy propagated;
}

// A function-like body starts with no `select` target of its own: the value
// loop, placed block, or async scope around it is not one it can leave.
function closedSelectTarget(): String {
  return "__z_native_no_select_target";
}

function selectHasTarget(in bindings: Array<NativeValueBinding>): boolean {
  const name = loopSelectTypeBindingName();
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == name) return bindings[index].typeName != closedSelectTarget();
  }
  return false;
}

function regionControlFlowBindingName(): String {
  return "__z_native_region_control_flow";
}

// A new local may not repeat a parameter or a local still in view. A
// closure starts its own names, so it may reuse one of its maker's.
function requireFreshLocal(
  in module: ParsedModule, in bindings: Array<NativeValueBinding>, in name: String, line: usize, column: usize
): void throws ModuleResolveError {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == "__z_native_closure_scope") return;
    if (bindings[index].name == name) {
      throw moduleResolutionError(ModuleResolveErrorKind.duplicateBinding, module.path,
        `duplicate local "${name}"`, line, column);
    }
  }
}

function markRegionControlFlow(
  inout bindings: Array<NativeValueBinding>,
  in kind: String
): void {
  const binding = regionControlFlowBindingName();
  const existing = valueBindingType(bindings, binding);
  if (existing == "loop") return;
  if (existing.byteLength > 0) {
    setValueBindingType(inout bindings, binding, kind);
  } else {
    addValueBinding(inout bindings, binding, kind);
  }
}

function requireSettledRegionProvenance(
  in module: ParsedModule,
  in bindings: Array<NativeValueBinding>,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  for (const binding of bindings) {
    if (binding.viewOwner != "__z_native_mixed_view_owner") continue;
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `view-bearing collection "${binding.name}" must establish the same Arena provenance on every continuing path`,
      line,
      column
    );
  }
}

// Whether a call result is a view, or an Option of one, in its own right.
function typeIsDirectViewResult(in typeName: String): boolean {
  if (stringStartsWith(typeName, "view ")) return true;
  return match (optionalReceiverPayloadType(typeName)) {
    some(payload) => stringStartsWith(payload, "view ");
    none => false;
  };
}

// Whether `index` is `Option.none`, however its type is spelled.
function buildsOptionNone(in tree: ExpressionTree, index: usize): boolean {
  if (
    tree.nodes[index].kind != ExpressionKind.memberExpression
    || tree.nodes[index].children.length != 1
  ) return false;
  const receiver = tree.nodes[index].children[0];
  return typeExpressionName(tree, receiver) == "Option"
    && identifierLookupName(tree.nodes[index].value) == "none";
}

// A bare `Option.none`, or a `Result` variant read without its type
// arguments, takes them from the expected type, so it fits only an expected
// instance of its enum; anywhere else it is a mismatch, as `Option<i32>.none`
// is. With no expected type it stays untyped for its context to settle.
function requireBareVariantContext(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in memberName: String,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const enumName = typeExpressionName(tree, tree.nodes[index].children[0]);
  if (!(enumName == "Option" && memberName == "none") && enumName != "Result") return;
  if (moduleSymbolIndex(modules[moduleIndex], enumName) < modules[moduleIndex].symbols.length) return;
  let expected = contextualExpectedType(bindings, tree, index);
  if (expected.byteLength == 0 || stringStartsWith(expected, "__z_native_")) return;
  if (stringStartsWith(expected, "view ")) expected = expected.copyBytes(5, expected.byteLength);
  const target = transparentTypeName(modules, moduleIndex, expected);
  match (genericTypeShape(target)) {
    some(shape) => {
      if (shape.base == enumName) return;
    }
    none => {}
  }
  const expectedDisplay = sourceTypeDisplayName(modules, moduleIndex, expected);
  throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    `expected ${expectedDisplay}, found ${enumName}`, tree.nodes[index].line, tree.nodes[index].column);
}

// The `Option<T>` or `Result<T, E>` that an alias names, or "".
function aliasedVariantOwner(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): String {
  const target = transparentTypeName(modules, moduleIndex, typeName);
  if (target == typeName) return "";
  return match (genericTypeShape(target)) {
    some(shape) => (shape.base == "Option" && shape.arguments.length == 1)
      || (shape.base == "Result" && shape.arguments.length == 2) ? copy target : "";
    none => "";
  };
}

// Why the COM interface `ownerType` lacks a method its header has, or "".
function leftOutMethodReason(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in ownerType: String, in methodName: String
): String {
  match (inferredTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => for (const method of signature.foreignLeftOutMethods) {
        if (method.name == methodName) return copy method.reason;
      }
      none => {}
    }
    none => {}
  }
  return "";
}

function untypedResultError(
  in module: ParsedModule, in tree: ExpressionTree, index: usize, in variant: String
): ModuleResolveError {
  let untyped = matchError(module, tree, index, `Result.${variant} doesn't say which types the Result has`);
  untyped.help = `write both, as in Result<i32, String>.${variant}(...)`;
  return untyped;
}

// `Level.middle` or `Level.middle(value)`, where `Level` has no such variant.
function unknownVariantError(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize, in tree: ExpressionTree,
  index: usize, in owner: String, in shape: NativeMatchShape
): ModuleResolveError {
  const displayed = sourceTypeDisplayName(modules, moduleIndex, owner);
  let unknown = resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
    `enum "${displayed}" has no variant "${tree.nodes[index].value}"`, tree.nodes[index].line, tree.nodes[index].column);
  let names = TextBuffer();
  let position: usize = 0;
  while (position < shape.variants.length && position < 5) {
    if (position > 0) names.append(", ");
    names.append(shape.variants[position].name);
    position = position + 1;
  }
  if (position < shape.variants.length) names.append(` and ${shape.variants.length - position} more`);
  const listed = names.finish();
  unknown.help = `it has ${listed}`;
  return unknown;
}

function missingPayloadError(
  in module: ParsedModule, in tree: ExpressionTree, index: usize, in owner: String, in variant: String
): ModuleResolveError {
  let missing = matchError(module, tree, index, `${owner}.${variant} needs a value`);
  missing.help = `write ${owner}.${variant}(value)`;
  return missing;
}

// Whether a value is a `Result` written without its types, or an `Option` of
// one: `Option.some(Result.success(value))`.
function buildsBareResult(in tree: ExpressionTree, index: usize): boolean {
  const called = tree.nodes[index].kind == ExpressionKind.callExpression;
  let member = index;
  if (called) member = tree.nodes[index].children[0];
  if (tree.nodes[member].kind != ExpressionKind.memberExpression || tree.nodes[member].children.length != 1) return false;
  const owner = typeExpressionName(tree, tree.nodes[member].children[0]);
  if (owner == "Option" && called && tree.nodes[index].children.length == 2) {
    return buildsBareResult(tree, tree.nodes[index].children[1]);
  }
  return owner == "Result";
}

// The storage that `text.viewBytes(start, end)` looks into, under the rules of
// `view text`: it has a name, and nothing else can replace it unseen.
function textPartOwner(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  text: usize,
  in bindings: Array<NativeValueBinding>
): String throws ModuleResolveError {
  const viewed = expressionViewOrigin(bindings, tree.nodes[text].offset);
  if (viewed.byteLength > 0) return viewed;
  // A literal is never freed.
  if (tree.nodes[text].kind == ExpressionKind.stringExpression) return ownerlessViewOwner();
  const root = expressionStorageRootName(tree, text);
  if (root.byteLength == 0) throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    "viewBytes looks into a text that has a name; store this one in a const first",
    tree.nodes[text].line,
    tree.nodes[text].column
  );
  const inherited = valueBindingViewOwner(bindings, root);
  if (inherited.byteLength > 0) return inherited;
  if (expressionDirectFieldPath(tree, text) != root) {
    try requireProjectedCapabilityValuePath(module, modules, moduleIndex, tree, text, bindings, false);
  }
  return root;
}

// Whether a `view String` value is, or may be, part of a text. Its address and
// length are kept in the block that made it, where a view of a whole text
// points at that text's own.
function viewsText(in typeName: String): boolean {
  return typeName == "view String" || nullableTargetType(typeName) == "view String";
}

function expressionIsTextPart(in bindings: Array<NativeValueBinding>, in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(tree.nodes[index].value);
    const marker = textPartBindingName(name);
    return valueBindingType(bindings, marker) == "true";
  }
  if (kind == ExpressionKind.unaryExpression || kind == ExpressionKind.memberExpression
    || kind == ExpressionKind.stringExpression) return false;
  if (kind == ExpressionKind.conditionalExpression || kind == ExpressionKind.binaryExpression) {
    for (const child of tree.nodes[index].children) {
      if (expressionIsTextPart(bindings, tree, child)) return true;
    }
    return false;
  }
  return true;
}

// What outlives a block can't keep part of a text.
function keptTextPartError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in keeper: String
): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0206", module.path,
    `${keeper} can't keep part of a text, which lasts only as long as the block that made it; use the whole text, or copy the part`,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

// Whether a value of this type that is tied to `owner` could be read after the
// owner is replaced: it holds a view, and the owner isn't a literal.
function keepsForeignStorage(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String,
  in owner: String
): boolean {
  if (owner.byteLength == 0 || viewOwnerIsOwnerless(owner)) return false;
  let visiting = Array<String>();
  return typeContainsStoredView(modules, moduleIndex, typeName, visiting);
}

// Whether every owner a view is tied to is an immutable input of the
// enclosing function, its borrowed receiver included: storage that outlives
// the call.
function viewOwnersAreImmutableInputs(
  in bindings: Array<NativeValueBinding>,
  in owners: String
): boolean {
  let start: usize = 0;
  while (start <= owners.byteLength) {
    let end = start;
    while (end < owners.byteLength && owners.byteAt(end) != 10) {
      end = end + 1;
    }
    const owner = owners.copyBytes(start, end);
    if (
      !valueBindingIsBorrowed(bindings, owner)
      || valueBindingIsMutable(bindings, owner)
      || valueBindingIsMatchBorrowed(bindings, owner)
    ) return false;
    const inherited = valueBindingViewOwner(bindings, owner);
    if (inherited.byteLength > 0) return false;
    start = end + 1;
  }
  return true;
}

// A returned `view String` looks into storage that outlives the call: a
// literal, or a text the caller lent, which the `return` has to name.
function requireReturnedTextOwner(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const root = tree.root;
  if (tree.nodes[root].kind == ExpressionKind.stringExpression) return;
  let owners = expressionViewOrigin(bindings, tree.nodes[root].offset);
  if (viewOwnerIsOwnerless(owners)) return;
  const place = expressionStorageRootName(tree, root);
  if (place.byteLength > 0) owners = try textPartOwner(module, modules, moduleIndex, tree, root, bindings);
  let named = owners.byteLength > 0 && viewOwnersAreImmutableInputs(bindings, owners);
  if (named) {
    let roots = Array<String>();
    appendReturnedTextRoots(tree, root, inout roots);
    let names = "";
    for (const name of roots) { names = appendIndependentViewOwner(names, name); }
    let start: usize = 0;
    while (start <= owners.byteLength) {
      let end = start;
      while (end < owners.byteLength && owners.byteAt(end) != 10) { end = end + 1; }
      const owner = owners.copyBytes(start, end);
      if (!viewOwnerContains(names, owner)) named = false;
      start = end + 1;
    }
  }
  if (named) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0206",
    module.path,
    "a returned view String must look into a text the caller lends, named in the return; copy it to return a String of its own",
    tree.nodes[root].line,
    tree.nodes[root].column,
    1
  );
}

// An `Option<view T>` a function returns must point into storage that
// outlives the call (Z0206): `Option.none`, or a value tied to the borrowed
// receiver or to immutable inputs. Anything else could carry a view of a
// local out. Stage 0 takes the receiver only through `Option.some`.
function requireOptionalViewReturnProvenance(
  in module: ParsedModule,
  in tree: ExpressionTree,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const root = tree.root;
  if (buildsOptionNone(tree, root)) return;
  const owners = expressionViewOrigin(bindings, tree.nodes[root].offset);
  if (viewOwnerIsOwnerless(owners)) return;
  if (viewOwnersAreImmutableInputs(bindings, owners)) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0206",
    module.path,
    "an optional view return must preserve direct owner provenance",
    tree.nodes[root].line,
    tree.nodes[root].column,
    1
  );
}

function storedViewOwnerForExpression(
  in bindings: Array<NativeValueBinding>,
  in tree: ExpressionTree,
  index: usize
): String {
  const direct = expressionViewOrigin(bindings, tree.nodes[index].offset);
  if (direct.byteLength > 0) return direct;
  if (
    tree.nodes[index].kind == ExpressionKind.unaryExpression
    && (
      tree.nodes[index].value == "move"
      || tree.nodes[index].value == "view"
    )
    && tree.nodes[index].children.length == 1
  ) {
    const child = tree.nodes[index].children[0];
    return storedViewOwnerForExpression(bindings, tree, child);
  }
  const root = expressionStorageRootName(tree, index);
  if (root.byteLength == 0) return "";
  if (root == "this") return "this";
  const inherited = valueBindingViewOwner(bindings, root);
  if (inherited.byteLength > 0) return inherited;
  if (valueBindingIsBorrowed(bindings, root)) {
    return root.copyBytes(0, root.byteLength);
  }
  return "";
}

function validateRetainedParameterViewAggregateReturn(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expression: ExpressionSyntax,
  in expectedType: String,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      let directConstruction = false;
      let initializer: usize = root;
      if (
        tree.nodes[root].kind == ExpressionKind.callExpression
        && tree.nodes[root].children.length == 2
      ) {
        const callee = tree.nodes[root].children[0];
        const candidate = tree.nodes[root].children[1];
        if (
          tree.nodes[callee].kind == ExpressionKind.identifierExpression
          && tree.nodes[callee].value == expectedType
          && tree.nodes[candidate].kind == ExpressionKind.objectExpression
        ) {
          directConstruction = true;
          initializer = candidate;
        }
      }
      if (directConstruction) {
        for (const label of tree.nodes[initializer].labels) {
          if (label == "...") throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "a retained view-bearing aggregate return cannot use struct spread",
            tree.nodes[initializer].line,
            tree.nodes[initializer].column
          );
        }
        match (typeSymbolLocation(modules, moduleIndex, expectedType)) {
          some(location) => match (in modules[location.moduleIndex].symbols[
            location.symbolIndex
          ].typeSignature) {
            some(signature) => {
              for (const field of signature.fields) {
                if (!stringStartsWith(field.typeName, "view ")) continue;
                let fieldIndex: usize = 0;
                let found = false;
                while (
                  fieldIndex < tree.nodes[initializer].labels.length
                  && fieldIndex < tree.nodes[initializer].children.length
                ) {
                  if (tree.nodes[initializer].labels[fieldIndex] == field.name) {
                    found = true;
                    const fieldExpression = tree.nodes[initializer].children[fieldIndex];
                    if (
                      tree.nodes[fieldExpression].kind != ExpressionKind.unaryExpression
                      || tree.nodes[fieldExpression].value != "view"
                      || tree.nodes[fieldExpression].children.length != 1
                    ) throw resolutionError(
                      ModuleResolveErrorKind.typeMismatch,
                      module.path,
                      `retained view field "${field.name}" must use an explicit view expression`,
                      tree.nodes[fieldExpression].line,
                      tree.nodes[fieldExpression].column
                    );
                    break;
                  }
                  fieldIndex = fieldIndex + 1;
                }
                if (!found) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `retained view field "${field.name}" must be initialized directly at the return`,
                  tree.nodes[initializer].line,
                  tree.nodes[initializer].column
                );
              }
            }
            none => {}
          }
          none => {}
        }
      }
      const owner = expressionViewOrigin(bindings, tree.nodes[root].offset);
      const ownerViewOwner = valueBindingViewOwner(bindings, owner);
      if (
        owner.byteLength == 0
        || viewOwnerIsOwnerless(owner)
        || owner == "__z_native_mixed_view_owner"
        || !valueBindingIsBorrowed(bindings, owner)
        || valueBindingIsMutable(bindings, owner)
        || valueBindingIsMatchBorrowed(bindings, owner)
        || ownerViewOwner.byteLength > 0
      ) throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a retained view-bearing aggregate must borrow every view field from one immutable input or receiver",
        tree.nodes[root].line,
        tree.nodes[root].column
      );
    }
    none => {}
  }
}

function expressionHasProvenBorrowedStorage(
  in bindings: Array<NativeValueBinding>,
  in tree: ExpressionTree,
  index: usize
): boolean {
  const root = expressionStorageRootName(tree, index);
  if (root == "this") return true;
  if (root.byteLength > 0 && valueBindingIsBorrowed(bindings, root)) return true;
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) return false;
  const direct = expressionViewOrigin(bindings, tree.nodes[index].offset);
  return direct.byteLength > 0 && direct != ownerlessViewOwner();
}

function storedViewOwnerForStatement(
  in arena: StatementArena,
  index: usize,
  in bindings: Array<NativeValueBinding>
): String {
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        return storedViewOwnerForExpression(bindings, tree, root);
      }
      none => {}
    }
    none => {}
  }
  if (arena.nodes[index].children.length > 0) {
    const children = copyIndices(arena.nodes[index].children);
    const finalChild = children[children.length - 1];
    return storedViewOwnerForStatement(
      arena,
      finalChild,
      bindings
    );
  }
  return "";
}

function contextualExpectedType(
  in bindings: Array<NativeValueBinding>,
  in tree: ExpressionTree,
  index: usize
): String {
  const bindingName = contextualExpectedBindingName(tree.nodes[index].offset);
  return valueBindingType(bindings, bindingName);
}

function currentExecutorContext(
  in bindings: Array<NativeValueBinding>
): String {
  return valueBindingType(bindings, "__z_native_executor_context");
}

function requireMainExecutorContext(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in requiredAffinity: String,
  in subject: String,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  try requireMainExecutor(module, tree, index, bindings, requiredAffinity, subject, false, inout evidence);
}

// The callee path a main-only call spells, such as `window.measure`, or empty.
function mainOnlyCalleeSpelling(in tree: ExpressionTree, index: usize): String {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.identifierExpression) return copy node.value;
  if (node.kind != ExpressionKind.memberExpression || node.children.length != 1) return "";
  const receiver = mainOnlyCalleeSpelling(tree, node.children[0]);
  if (receiver.byteLength == 0) return "";
  return `${receiver}.${node.value}`;
}

// How code on another thread makes the main-only call at `index` (the call or
// its callee): with `await`, from async code.
function mainOnlyCallHint(
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): String {
  let call = index;
  if (tree.nodes[call].kind != ExpressionKind.callExpression) {
    call = tree.nodes.length;
    let candidate: usize = 0;
    while (candidate < tree.nodes.length) {
      if (tree.nodes[candidate].kind == ExpressionKind.callExpression
        && tree.nodes[candidate].children.length > 0
        && tree.nodes[candidate].children[0] == index) call = candidate;
      candidate = candidate + 1;
    }
    if (call == tree.nodes.length) return "";
  }
  const callee = mainOnlyCalleeSpelling(tree, tree.nodes[call].children[0]);
  if (callee.byteLength == 0) return "";
  const spelled = tree.nodes[call].children.length > 1 ? `${callee}(...)` : `${callee}()`;
  const asyncContext = valueBindingType(bindings, "__z_native_async_context");
  if (asyncContext.byteLength > 0) return `; write \`await ${spelled}\``;
  if (valueBindingType(bindings, "__z_native_thread_body") == "true") {
    return `; make this closure \`async\` and write \`await ${spelled}\``;
  }
  return "";
}

// `callHint`: the subject is a call, so the error shows how to await it.
function requireMainExecutor(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in requiredAffinity: String,
  in subject: String,
  callHint: boolean,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (requiredAffinity != "thread.main") return;
  if (currentExecutorContext(bindings) == "thread.main") {
    evidence.mainThreadUses = evidence.mainThreadUses + 1;
    return;
  }
  // The call an `await` or `task` is trying (awaitedCallHops): its callee
  // needing thread.main makes it a hop, not an error. Once it is one, its
  // callee runs there while the rest is checked here (inferPlacedCallType).
  const offset = `${tree.nodes[index].offset}`;
  const hoppedPath = hopPathBindingName(true, tree.nodes[index].offset);
  const hopPath = hopPathBindingName(false, tree.nodes[index].offset);
  if (valueBindingType(bindings, "__z_native_hopped_call") == offset
    || valueBindingType(bindings, "__z_native_hopped_callee") == offset
    || valueBindingType(bindings, hoppedPath) == "true") return;
  if (valueBindingType(bindings, "__z_native_hop_call") == offset
    || valueBindingType(bindings, "__z_native_hop_callee") == offset
    || valueBindingType(bindings, hopPath) == "true") {
    const signal = awaitedHopSignal();
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      signal,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  let length = tree.nodes[index].value.byteLength;
  if (length == 0) length = 1;
  const hint = callHint ? mainOnlyCallHint(tree, index, bindings) : "";
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0711",
    module.path,
    `${subject} requires thread.main executor context${hint}`,
    tree.nodes[index].line,
    tree.nodes[index].column,
    length
  );
}

// `@thread(any)` on a member of a `@thread(main)` type opts it out of main.
// Other threads read such a field while thread.main runs, so it is readonly
// and of a type threads share. Such a method runs off thread.main, so `this`
// reaches only members it may use there: no use passes, returns, or keeps it.
function validateThreadOptOuts(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in aggregate: AggregateDeclaration
): void throws ModuleResolveError {
  const isolated = aggregate.executorAffinity == "thread.main";
  for (const field of aggregate.fields) {
    if (field.executorAffinity != "thread.any") continue;
    if (!isolated) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `\`@thread(any)\` on field "${field.name}" opts out of its type's \`@thread(main)\`, but "${aggregate.name}" is not marked \`@thread(main)\``,
        field.line, field.column);
    }
    if (!field.readonlyField) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `\`@thread(any)\` field "${aggregate.name}.${field.name}" must be \`readonly\`: other threads read it while thread.main runs`,
        field.line, field.column);
    }
    if (!typeIsThreadShareable(modules, moduleIndex, field.type.name)) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `\`@thread(any)\` field "${aggregate.name}.${field.name}" has type "${field.type.name}", which threads cannot share`,
        field.line, field.column);
    }
  }
  if (!isolated) return;
  for (const method of aggregate.methods) {
    if (method.threadContract != "thread.any" || method.staticMethod) continue;
    for (const statement of method.body.nodes) {
      try requireMemberThisUses(module, aggregate.name, method.name, statement.expression);
      try requireMemberThisUses(module, aggregate.name, method.name, statement.secondExpression);
    }
  }
}

// Each `this` in an expression of an `@thread(any)` method is the object of a
// member access, which the member's own thread then checks.
function requireMemberThisUses(
  in module: ParsedModule,
  in typeName: String,
  in methodName: String,
  in expression: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  match (in expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        let reached = Array<boolean>();
        for (const _ of tree.nodes) {
          reached.push(false);
        }
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.memberExpression && node.children.length > 0) {
            reached[node.children[0]] = true;
          }
        }
        let index: usize = 0;
        while (index < tree.nodes.length) {
          if (tree.nodes[index].kind == ExpressionKind.identifierExpression
            && tree.nodes[index].value == "this" && !reached[index]) {
            throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
              `\`@thread(any)\` method "${typeName}.${methodName}" may use \`this\` only to reach its type's \`@thread(any)\` members`,
              tree.nodes[index].line, tree.nodes[index].column);
          }
          index = index + 1;
        }
      }
      none => {}
    }
    none => {}
  }
}

// The message a trial check of an awaited call stops with when its callee
// needs thread.main and the caller is elsewhere.
function awaitedHopSignal(): String {
  return "__z_native_awaited_hop";
}

// The binding marking the field read at `offset` as one an awaited hop makes
// on thread.main: `hopped` once the await is checked as a hop, otherwise
// while a trial check decides whether it is one.
function hopPathBindingName(hopped: boolean, offset: usize): String {
  return hopped ? `__z_native_hopped_path_${offset}` : `__z_native_hop_path_${offset}`;
}

// Marks the field reads an awaited hop makes on thread.main in the same trip
// as its call or read: from `start` (a callee, or the read itself) down the
// member accesses of its receiver. Field reads are navigation; anything else
// on the way, such as a call, is work that needs its own `await`.
function addHopPathBindings(
  inout bindings: Array<NativeValueBinding>,
  in tree: ExpressionTree,
  start: usize,
  hopped: boolean
): void {
  let index = start;
  while (index < tree.nodes.length && tree.nodes[index].kind == ExpressionKind.memberExpression
    && !tree.nodes[index].optionalAccess && tree.nodes[index].children.length == 1) {
    const name = hopPathBindingName(hopped, tree.nodes[index].offset);
    addValueBinding(inout bindings, name, "true");
    index = tree.nodes[index].children[0];
  }
}

// The field `await` reads at `operand`, past one `copy`, when the operand is
// a member access: `await window.count` or `await copy window.title`.
// Otherwise the tree's length.
function awaitedFieldRead(in tree: ExpressionTree, operand: usize): usize {
  let read = operand;
  if (tree.nodes[read].kind == ExpressionKind.unaryExpression && tree.nodes[read].value == "copy"
    && tree.nodes[read].children.length == 1) read = tree.nodes[read].children[0];
  if (tree.nodes[read].kind != ExpressionKind.memberExpression || tree.nodes[read].optionalAccess
    || tree.nodes[read].children.length != 1) return tree.nodes.length;
  return read;
}

// Whether the field `await` reads at `operand` needs thread.main, from a
// caller that is not on it, as awaitedCallHops decides for a call: a trial
// check stops at the first field on the read's path that needs it.
function awaitedReadHops(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  operand: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  const read = awaitedFieldRead(tree, operand);
  if (read >= tree.nodes.length) return false;
  let trialBindings = copyValueBindings(bindings);
  addValueBinding(inout trialBindings, "__z_native_executor_context", "");
  addHopPathBindings(inout trialBindings, tree, read, false);
  let trialEvidence = emptySemanticEvidence();
  const outcome = attempt inferExpressionNodeType(
    module, modules, moduleIndex, arena, tree, operand, inout trialBindings, inout trialEvidence
  );
  return match (outcome) {
    success(_) => false;
    failure(error) => error.message == awaitedHopSignal();
  };
}

// Whether the callee of the call `await` or `task` applies at `callIndex`
// needs thread.main, from a caller that is not on it: a trial check of the
// call, with throwaway state, stops at that callee's requirement. A callee
// reports its requirement before its arguments are checked.
function awaitedCallHops(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  if (tree.nodes[callIndex].kind != ExpressionKind.callExpression) return false;
  let trialBindings = copyValueBindings(bindings);
  addValueBinding(inout trialBindings, "__z_native_executor_context", "");
  addValueBinding(inout trialBindings, "__z_native_hop_call", `${tree.nodes[callIndex].offset}`);
  if (tree.nodes[callIndex].children.length > 0) {
    const callee = tree.nodes[callIndex].children[0];
    addValueBinding(inout trialBindings, "__z_native_hop_callee", `${tree.nodes[callee].offset}`);
    addHopPathBindings(inout trialBindings, tree, callee, false);
  }
  let trialEvidence = emptySemanticEvidence();
  const outcome = attempt inferExpressionNodeType(
    module, modules, moduleIndex, arena, tree, callIndex, inout trialBindings, inout trialEvidence
  );
  return match (outcome) {
    success(_) => false;
    failure(error) => error.message == awaitedHopSignal();
  };
}

// What a `return` must give where these bindings are in view. A generator
// body returns its completion value, not its handle; a closure or a test
// body inside one names its own return type after it.
function returnBindingType(in bindings: Array<NativeValueBinding>): String {
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == "__z_native_body_return_type"
      || bindings[index].name == "__z_native_return_type") {
      return copy bindings[index].typeName;
    }
  }
  return "";
}

// The type a place has, from its root binding out, and whether the way to it
// goes through a class reference: another holder of the reference reaches
// the same storage.
function storagePlaceType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  inout shared: boolean
): String {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.identifierExpression || kind == ExpressionKind.argumentBindingExpression) {
    const name = identifierLookupName(tree.nodes[index].value);
    return valueBindingType(bindings, name);
  }
  if ((kind != ExpressionKind.memberExpression && kind != ExpressionKind.indexExpression)
    || tree.nodes[index].children.length == 0) return "";
  let receiverType = storagePlaceType(module, modules, moduleIndex, tree, tree.nodes[index].children[0],
    bindings, inout shared);
  if (stringStartsWith(receiverType, "view ")) receiverType = receiverType.copyBytes(5, receiverType.byteLength);
  if (stringStartsWith(receiverType, "readonly ")) receiverType = receiverType.copyBytes(9, receiverType.byteLength);
  if (typeIsClassReference(module, modules, moduleIndex, receiverType)) shared = true;
  if (kind == ExpressionKind.memberExpression) {
    return match (aggregateFieldShape(modules, moduleIndex, receiverType, tree.nodes[index].value)) {
      some(field) => copy field.typeName;
      none => "";
    };
  }
  match (fixedArrayShape(receiverType)) {
    some(shape) => return copy shape.elementType;
    none => {}
  }
  match (genericTypeShape(receiverType)) {
    some(generic) => {
      if (generic.base == "Map" && generic.arguments.length == 2) return copy generic.arguments[1];
    }
    none => {}
  }
  return iterationElementType(receiverType);
}

// A collection loop in an async function over storage reached through a
// class reference: the loop cannot suspend, because another holder of the
// reference can change the collection while this function waits.
const sharedLoopRootBinding = "__z_native_shared_loop_root";

function requireNoSharedLoopAtSuspension(
  in module: ParsedModule,
  in bindings: Array<NativeValueBinding>,
  in action: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  const root = valueBindingType(bindings, sharedLoopRootBinding);
  if (root.byteLength == 0) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0704",
    module.path,
    `cannot ${action} while borrowed storage "${root}" is live; this for...of reaches its collection through a class reference, which another holder can change meanwhile`,
    line,
    column,
    5
  );
}

function requireNoLexicalBorrowAtSuspension(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  try requireNoSharedLoopAtSuspension(module, bindings, "await", tree.nodes[index].line, tree.nodes[index].column);
  const returnType = valueBindingType(bindings, "__z_native_return_type");
  match (genericTypeShape(returnType)) {
    some(shape) => {
      if (shape.base == "AsyncGenerator") return;
    }
    none => {}
  }
  const root = activeSuspensionBorrowRoot(bindings);
  if (root.byteLength == 0) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0704",
    module.path,
    `cannot await while borrowed storage "${root}" is live`,
    tree.nodes[index].line,
    tree.nodes[index].column,
    5
  );
}

function aggregateExecutorAffinity(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  symbolIndex: usize
): String {
  if (
    moduleIndex >= modules.length
    || symbolIndex >= modules[moduleIndex].symbols.length
  ) return "";
  return match (
    in modules[moduleIndex].symbols[symbolIndex].typeSignature
  ) {
    some(signature) => signature.executorAffinity.copyBytes(
      0,
      signature.executorAffinity.byteLength
    );
    none => "";
  };
}


function explicitCallTypeArguments(
  in tree: ExpressionTree,
  calleeIndex: usize
): Option<NativeGenericTypeShape> {
  if (
    tree.nodes[calleeIndex].kind != ExpressionKind.identifierExpression
    && tree.nodes[calleeIndex].kind != ExpressionKind.memberExpression
  ) return Option<NativeGenericTypeShape>.none;
  return genericTypeShape(tree.nodes[calleeIndex].value);
}

function containsString(in values: Array<String>, in value: String): boolean {
  for (const candidate of values) {
    if (candidate == value) return true;
  }
  return false;
}

function addUniqueString(inout values: Array<String>, in value: String): void {
  if (!containsString(values, value)) {
    values.push(value.copyBytes(0, value.byteLength));
  }
}

function importedStandardType(
  in module: ParsedModule,
  in localName: String,
  in header: String,
  in importedName: String
): boolean {
  for (const declaration of module.program.imports) {
    if (declaration.header != header || !declaration.selective) continue;
    for (const binding of declaration.bindings) {
      if (
        binding.localName == localName
        && binding.importedName == importedName
      ) return true;
    }
  }
  return false;
}

// Whether `root` is what this module calls a standard module, or a type it
// imports from one under its own name: `objc`, `Map`.
function isStandardImport(in module: ParsedModule, in root: String): boolean {
  for (const declaration of module.program.imports) {
    if (!stringStartsWith(declaration.header, "std/")) continue;
    if (!declaration.selective && declaration.moduleName == root) return true;
    for (const binding of declaration.bindings) {
      if (binding.localName == root && binding.importedName == root) return true;
    }
  }
  return false;
}

// Whether `null` is an answer to an Objective-C parameter that is a pointer to
// an object: `NSURL * _Nullable __autoreleasing * _Nullable`.
function nativePointerMayBeNull(in nativeType: String): boolean {
  return stringEndsWith(nativeType, "_Nullable") || stringEndsWith(nativeType, "_Null_unspecified");
}

// Whether an Objective-C parameter's native spelling is a block whose own
// declarator is nullable: `void (^ _Nullable)(int)`.
function nativeTypeIsNullableObjCBlock(in nativeType: String): boolean {
  let index: usize = 0;
  while (index + 1 < nativeType.byteLength) {
    if (nativeType.byteAt(index) == 40 && nativeType.byteAt(index + 1) == 94) {
      // The declarator ends at its `)`.
      let position = index + 2;
      while (position + 9 <= nativeType.byteLength && nativeType.byteAt(position) != 41) {
        const word = nativeType.copyBytes(position, position + 9);
        if (word == "_Nullable") return true;
        position = position + 1;
      }
      return false;
    }
    index = index + 1;
  }
  return false;
}

// A misuse of the std/test imports `expect` and `fail`.
function testUseError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  return codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0901",
    module.path,
    message,
    tree.nodes[index].line,
    tree.nodes[index].column,
    1
  );
}

// std/test: an expectation ends the test that holds it, so it is valid only
// in a test's own body, not in a closure or a function the test calls.
function requireTestBody(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const test = valueBindingType(bindings, "__z_native_test_body");
  if (test.byteLength > 0 && test == valueBindingType(bindings, "__z_native_function_name")) return;
  throw testUseError(module, tree, index, "std/test expectations are only available inside a test declaration");
}

// Whether an identifier is the std/test import `imported`, not a local of
// the same name.
function namesTestImport(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in imported: String
): boolean {
  if (
    tree.nodes[index].kind != ExpressionKind.identifierExpression
    || !importedStandardType(module, tree.nodes[index].value, "std/test", imported)
  ) return false;
  const shadow = valueBindingType(bindings, tree.nodes[index].value);
  return shadow.byteLength == 0;
}

// `build` from std/build, where no local shadows it.
function namesBuildImport(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  if (tree.nodes[index].kind != ExpressionKind.identifierExpression) return false;
  const name = identifierLookupName(tree.nodes[index].value);
  const shadow = valueBindingType(bindings, name);
  return shadow.byteLength == 0 && namesBuildFacts(module, name);
}

// `target` from std/target, where no local shadows it.
function namesTargetImport(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  if (tree.nodes[index].kind != ExpressionKind.identifierExpression) return false;
  const name = identifierLookupName(tree.nodes[index].value);
  const shadow = valueBindingType(bindings, name);
  return shadow.byteLength == 0 && namesTargetFacts(module.program, name);
}

function compileTimeConditionError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in reason: String
): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0620", module.path,
    `\`if comptime\` needs a condition known at compile time, and ${reason}`,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

// `if comptime (condition)`: the condition may use only build and target facts, `true`,
// `false`, boolean module constants whose values are known at compile time,
// `!`, `&&`, `||`, and parentheses.
function requireCompileTimeCondition(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const node = view tree.nodes[index];
  if (node.kind == ExpressionKind.booleanExpression) return;
  if (node.kind == ExpressionKind.unaryExpression && node.value == "!" && node.children.length == 1) {
    try requireCompileTimeCondition(module, modules, moduleIndex, tree, node.children[0], bindings);
    return;
  }
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "&&" || node.value == "||")
    && node.children.length == 2) {
    try requireCompileTimeCondition(module, modules, moduleIndex, tree, node.children[0], bindings);
    try requireCompileTimeCondition(module, modules, moduleIndex, tree, node.children[1], bindings);
    return;
  }
  if (node.kind == ExpressionKind.identifierExpression) {
    const name = identifierLookupName(node.value);
    const local = valueBindingType(bindings, name);
    if (local.byteLength > 0) {
      throw compileTimeConditionError(module, tree, index, `"${name}" is a local value`);
    }
    if (compileTimeSymbol(modules, moduleIndex, name)) return;
    throw compileTimeConditionError(module, tree, index,
      `"${name}" is not a boolean module constant whose value is known at compile time`);
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression) {
    const owner = identifierLookupName(tree.nodes[node.children[0]].value);
    const member = identifierLookupName(node.value);
    if (namesBuildImport(module, tree, node.children[0], bindings)) return;
    if (namesTargetImport(module, tree, node.children[0], bindings)) return;
    const local = valueBindingType(bindings, owner);
    if (local.byteLength == 0 && compileTimeNamespaceMember(modules, moduleIndex, owner, member)) return;
    throw compileTimeConditionError(module, tree, index,
      `"${owner}.${member}" is neither a build or target fact nor a boolean module constant whose value is known at compile time`);
  }
  throw compileTimeConditionError(module, tree, index,
    "this part is not: the condition may use only build and target facts, `true`, `false`, boolean module constants, `!`, `&&`, `||`, and parentheses");
}

function importedStandardNamespace(
  in module: ParsedModule,
  in localName: String,
  in header: String
): boolean {
  for (const declaration of module.program.imports) {
    if (
      !declaration.selective
      && declaration.moduleName == localName
      && declaration.header == header
    ) return true;
  }
  return false;
}

// Whether `localName` is bound by an import from a std module, as a namespace
// or as one selected name.
function importsNameFromStandardModule(in module: ParsedModule, in localName: String): boolean {
  for (const declaration of module.program.imports) {
    if (declaration.reexport || !isStandardModuleHeader(declaration.header)) continue;
    if (!declaration.selective) {
      if (declaration.moduleName == localName) return true;
      continue;
    }
    for (const binding of declaration.bindings) {
      if (binding.localName == localName) return true;
    }
  }
  return false;
}

function importsStandardChannel(in module: ParsedModule): boolean {
  for (const declaration of module.program.imports) {
    if (declaration.header == "std/channel") return true;
  }
  return false;
}

function standardChannelTypeKind(
  in module: ParsedModule,
  in localName: String
): String {
  if (!importsStandardChannel(module)) return "";
  const names = Array<String>(
    "Channel",
    "Sender",
    "Receiver",
    "SyncSender",
    "SyncReceiver",
    "OneshotSender",
    "ChannelClosed"
  );
  for (const name of names) {
    if (
      localName == name
      || importedStandardType(
        module,
        localName,
        "std/channel",
        name
      )
    ) return name.copyBytes(0, name.byteLength);
  }
  return "";
}

function channelCallSignature(
  asynchronous: boolean,
  in parameterType: String,
  in returnType: String,
  in errorType: String
): ModuleFunctionSignature {
  let parameterModes = Array<String>();
  let parameterTypes = Array<String>();
  if (parameterType.byteLength > 0) {
    parameterModes.push("value");
    parameterTypes.push(parameterType.copyBytes(0, parameterType.byteLength));
  }
  return ModuleFunctionSignature({
    asynchronous,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: returnType.copyBytes(0, returnType.byteLength),
    errorType: errorType.copyBytes(0, errorType.byteLength),
  });
}

function memoryReplaceSignature(in valueType: String): ModuleFunctionSignature {
  let parameterModes = Array<String>();
  parameterModes.push("inout");
  parameterModes.push("value");
  let parameterTypes = Array<String>();
  parameterTypes.push(valueType.copyBytes(0, valueType.byteLength));
  parameterTypes.push(valueType.copyBytes(0, valueType.byteLength));
  return ModuleFunctionSignature({
    asynchronous: false,
    executorAffinity: "",
    threadContract: "",
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    parameterModes,
    parameterTypes,
    viewParameter: Option<usize>.none,
    invalidatesParameters: Array<usize>(),
    invalidatesLifetimes: Array<String>(),
    returnType: valueType.copyBytes(0, valueType.byteLength),
    errorType: "",
  });
}

function typeContainsClassReferenceStorage(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String,
  inout visiting: Array<String>
): boolean {
  if (typeIsClassReference(module, modules, moduleIndex, typeName)) return true;
  match (genericTypeShape(typeName)) {
    some(generic) => {
      for (const argument of generic.arguments) {
        if (typeContainsClassReferenceStorage(
          module,
          modules,
          moduleIndex,
          argument,
          inout visiting
        )) return true;
      }
    }
    none => {}
  }
  for (const seen of visiting) {
    if (seen == typeName) return false;
  }
  visiting.push(typeName.copyBytes(0, typeName.byteLength));
  match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => match (
      in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
    ) {
      some(signature) => {
        for (const field of signature.fields) {
          if (typeContainsClassReferenceStorage(
            module,
            modules,
            moduleIndex,
            field.typeName,
            inout visiting
          )) return true;
        }
        for (const variant of signature.variants) {
          if (
            variant.payloadType.byteLength > 0
            && typeContainsClassReferenceStorage(
              module,
              modules,
              moduleIndex,
              variant.payloadType,
              inout visiting
            )
          ) return true;
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

function mutexPayloadSupported(in typeName: String): boolean {
  if (
    typeName == "void"
    || stringStartsWith(typeName, "view ")
    || stringStartsWith(typeName, "Slice<")
  ) return false;
  match (genericTypeShape(typeName)) {
    some(generic) => {
      if (
        generic.base == "Once"
        || generic.base == "OnceLifetime"
        || generic.base == "Mutex"
        || generic.base == "Task"
      ) return false;
      for (const argument of generic.arguments) {
        if (!mutexPayloadSupported(argument)) return false;
      }
    }
    none => {}
  }
  return true;
}

function mutexResultBorrowsProtectedStorage(in typeName: String): boolean {
  if (
    stringStartsWith(typeName, "view ")
    || stringStartsWith(typeName, "Slice<")
  ) return true;
  match (genericTypeShape(typeName)) {
    some(generic) => {
      for (const argument of generic.arguments) {
        if (mutexResultBorrowsProtectedStorage(argument)) return true;
      }
    }
    none => {}
  }
  return false;
}

// Braces hold statements, and a statement gives a block its value only
// through `select`. A bare last expression is not the block's value: it would
// become one, or stop being one, when a line is added after it. The concise
// forms need no `select`: a ternary, and a match arm without braces. A last
// expression that never returns (it leaves the program) gives no value and
// needs none.
function requireSelectedBlockValue(
  in module: ParsedModule,
  in arena: StatementArena,
  last: usize,
  in valueType: String
): void throws ModuleResolveError {
  if (arena.nodes[last].kind != StatementKind.expressionStatement || valueType == "__z_never") return;
  throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    "a block gives its value with `select`; write `select` before this expression",
    arena.nodes[last].line, arena.nodes[last].column);
}

// The same rule for a match arm written as a block, when the match is used
// as a value. A `match` statement's arms are statements and give nothing.
function requireSelectedArmValue(
  in module: ParsedModule,
  in arena: StatementArena,
  in tree: ExpressionTree,
  matchNode: usize,
  armStatement: usize,
  in armType: String
): void throws ModuleResolveError {
  if (arena.nodes[armStatement].kind != StatementKind.blockStatement
    || arena.nodes[armStatement].children.length == 0) return;
  const last = arena.nodes[armStatement].children[arena.nodes[armStatement].children.length - 1];
  if (arena.nodes[last].kind != StatementKind.expressionStatement) return;
  // Only now is it worth finding out which kind of match this is.
  if (matchIsStatement(arena, tree, matchNode)) return;
  try requireSelectedBlockValue(module, arena, last, armType);
}

// Whether a match is a `match` statement, whose arms are statements, and not
// a value. The arena is searched for it, so ask only when an arm needs it.
function matchIsStatement(in arena: StatementArena, in tree: ExpressionTree, matchNode: usize): boolean {
  if (matchNode != tree.root) return false;
  for (const statement of arena.nodes) {
    if (statement.kind != StatementKind.matchStatement) continue;
    match (in statement.expression) {
      some(syntax) => match (in syntax.tree) {
        some(owned) => {
          if (owned.nodes[owned.root].offset == tree.nodes[matchNode].offset) return true;
        }
        none => {}
      }
      none => {}
    }
  }
  return false;
}

// Whether a statement holds a `select` of its own: in its blocks, branches,
// and loops, or in the arms of a `match` statement among them.
function statementHoldsSelect(in arena: StatementArena, index: usize): boolean {
  if (arena.nodes[index].kind == StatementKind.selectStatement) return true;
  if (arena.nodes[index].kind == StatementKind.matchStatement) {
    match (in arena.nodes[index].expression) {
      some(syntax) => match (in syntax.tree) {
        some(tree) => for (const arm of tree.nodes[tree.root].children) {
          if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
          for (const armStatement of tree.nodes[arm].statements) {
            if (statementHoldsSelect(arena, armStatement)) return true;
          }
        }
        none => {}
      }
      none => {}
    }
  }
  for (const child of arena.nodes[index].children) {
    if (statementHoldsSelect(arena, child)) return true;
  }
  return false;
}

// Whether a value match's arm, written as a block, has a `select` before
// its last statement or inside it: the arm is then a value block that those
// selects answer.
function armSelectsEarly(in arena: StatementArena, armStatement: usize): boolean {
  if (arena.nodes[armStatement].kind != StatementKind.blockStatement) return false;
  const count = arena.nodes[armStatement].children.length;
  let position: usize = 0;
  while (position < count) {
    const child = arena.nodes[armStatement].children[position];
    const lastSelect = position + 1 == count && arena.nodes[child].kind == StatementKind.selectStatement;
    if (!lastSelect && statementHoldsSelect(arena, child)) return true;
    position = position + 1;
  }
  return false;
}

// Checks the statement that ends an arm or block and gives its value's type,
// going on past an error in it as inferStatement does, with no type.
function inferMatchArmStatementType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  statementIndex: usize,
  in expectedType: String,
  releaseBindingIndex: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const declared = bindings.length;
  const firstFailure = evidence.report.failures;
  const firstExit = evidence.loopExits.length;
  const known = statementErrorIsKnown(arena, statementIndex, false, bindings, evidence.report);
  const outer = evidence.report.inKnownError;
  evidence.report.inKnownError = outer || known;
  const outerStatement = evidence.statement;
  evidence.statement = statementIndex + 1;
  const outcome = attempt checkMatchArmStatement(module, modules, moduleIndex, arena, tree, statementIndex,
    expectedType, releaseBindingIndex, inout bindings, inout evidence);
  evidence.statement = outerStatement;
  evidence.report.inKnownError = outer;
  match (outcome) {
    success(type) => {
      if (known) {
        evidence.report.failures = evidence.report.failures + 1;
        if (arena.nodes[statementIndex].children.length == 0) {
          recoverFlow(modules, moduleIndex, arena, statementIndex, declared, inout bindings);
        }
      }
      return type;
    }
    failure(error) => {
      try reportError(error, known, firstFailure, inout evidence);
      while (evidence.loopExits.length > firstExit) { const dropped = evidence.loopExits.pop(); }
      recoverBindings(modules, moduleIndex, arena, statementIndex, declared, inout bindings, inout evidence);
      return "";
    }
  }
}

function checkMatchArmStatement(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  statementIndex: usize,
  in expectedType: String,
  releaseBindingIndex: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const kind = arena.nodes[statementIndex].kind;
  const expectedReturn = returnBindingType(bindings);
  if (
    kind == StatementKind.expressionStatement
    || kind == StatementKind.selectStatement
    || kind == StatementKind.matchStatement
  ) {
    return match (in arena.nodes[statementIndex].expression) {
      some(expression) => {
        const typeName = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          expectedType,
          inout bindings,
          inout evidence
        );
        let valueType = typeName.copyBytes(0, typeName.byteLength);
        if (expectedType.byteLength > 0) {
          try requireExpressionSyntaxType(
            module,
            modules,
            moduleIndex,
            expression,
            expectedType,
            typeName,
            bindings
          );
          valueType = expectedType.copyBytes(0, expectedType.byteLength);
        } else if (stringStartsWith(typeName, "view ")) {
          const target = typeName.copyBytes(5, typeName.byteLength);
          let visiting = Array<String>();
          if (
            !typeHasCleanup(modules, moduleIndex, target, visiting)
            && !typeIsForeignViewOnlyRecord(modules, moduleIndex, target)
          ) {
            valueType = target;
          }
        }
        try consumeOwnedExpressionSyntax(
          module,
          modules,
          moduleIndex,
          expression,
          valueType,
          inout bindings
        );
        return valueType;
      }
      none => "";
    };
  }
  if (kind == StatementKind.returnStatement || kind == StatementKind.throwStatement) {
    const continues = try inferStatement(
      module,
      modules,
      moduleIndex,
      arena,
      statementIndex,
      inout bindings,
      inout evidence,
      expectedReturn
    );
    if (!continues) return "__z_never";
    return "";
  }
  if (kind == StatementKind.blockStatement) {
    const children = copyIndices(arena.nodes[statementIndex].children);
    if (children.length == 0) return "";
    let index: usize = 0;
    while (index + 1 < children.length) {
      releaseUnusedViewBindings(
        arena,
        children,
        index,
        releaseBindingIndex,
        inout bindings
      );
      const heldViews = holdViewsUsedAfter(arena, children, index + 1, inout bindings);
      const continues = try inferStatement(
        module,
        modules,
        moduleIndex,
        arena,
        children[index],
        inout bindings,
        inout evidence,
        expectedReturn
      );
      releaseHeldViews(heldViews, inout bindings);
      if (!continues) return "__z_never";
      index = index + 1;
    }
    releaseUnusedViewBindings(
      arena,
      children,
      children.length - 1,
      releaseBindingIndex,
      inout bindings
    );
    return try inferMatchArmStatementType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[children.length - 1],
      expectedType,
      releaseBindingIndex,
      inout bindings,
      inout evidence
    );
  }
  const continues = try inferStatement(
    module,
    modules,
    moduleIndex,
    arena,
    statementIndex,
    inout bindings,
    inout evidence,
    expectedReturn
  );
  if (!continues) return "__z_never";
  return "";
}

function inferContextualObjectExpressionNode(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in expectedType: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  if (tree.nodes[index].kind != ExpressionKind.objectExpression) return "";
  let construction = NativeAggregateConstructionShape({
    name: "",
    valueStruct: false,
    customDeinit: false,
    genericInstance: false,
    typeParameters: Array<String>(),
    typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
    fields: Array<String>(),
    allFields: Array<String>(),
  });
  match (aggregateConstructionShape(modules, moduleIndex, expectedType)) {
    some(shape) => construction = move shape;
    none => return "";
  }
  const constructionAffinity = typeHasMainExecutorLifecycle(
    modules,
    moduleIndex,
    expectedType
  ) ? "thread.main" : "";
  try requireMainExecutorContext(
    module,
    tree,
    index,
    bindings,
    constructionAffinity,
    `construction of "${expectedType}"`,
    inout evidence
  );
  let genericParameters = Array<String>();
  if (!construction.genericInstance) {
    for (const parameter of construction.typeParameters) {
      genericParameters.push(parameter.copyBytes(0, parameter.byteLength));
    }
  }
  const children = copyIndices(tree.nodes[index].children);
  if (children.length != tree.nodes[index].labels.length) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "malformed object initializer",
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  let hasSpread = children.length > 0
    && tree.nodes[index].labels[0] == "...";
  const arenaBundleField = arenaOwnerBundleFieldName(
    modules,
    moduleIndex,
    expectedType
  );
  let arenaBundleOwner = "";
  if (arenaBundleField.byteLength > 0) {
    if (hasSpread) throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "Arena-owned graph bundles cannot use struct spread in the first closed-region tier",
      tree.nodes[index].line,
      tree.nodes[index].column
    );
    let arenaInitializer: usize = 0;
    let hasArenaInitializer = false;
    let arenaIndex: usize = 0;
    while (arenaIndex < tree.nodes[index].labels.length) {
      if (tree.nodes[index].labels[arenaIndex] == arenaBundleField) {
        arenaInitializer = children[arenaIndex];
        hasArenaInitializer = true;
        break;
      }
      arenaIndex = arenaIndex + 1;
    }
    if (
      !hasArenaInitializer
      || tree.nodes[arenaInitializer].kind != ExpressionKind.unaryExpression
      || tree.nodes[arenaInitializer].value != "move"
      || tree.nodes[arenaInitializer].children.length != 1
    ) throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `Arena-owned graph bundle field "${arenaBundleField}" must explicitly move a named Arena`,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
    const arenaOperand = tree.nodes[arenaInitializer].children[0];
    if (tree.nodes[arenaOperand].kind != ExpressionKind.identifierExpression) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `Arena-owned graph bundle field "${arenaBundleField}" must explicitly move a named Arena`,
        tree.nodes[arenaOperand].line,
        tree.nodes[arenaOperand].column
      );
    }
    arenaBundleOwner = identifierLookupName(tree.nodes[arenaOperand].value);
    const arenaOwnerType = valueBindingType(bindings, arenaBundleOwner);
    if (!typeNameIsArena(modules, moduleIndex, arenaOwnerType)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "Arena-owned graph bundle requires a local Arena owner",
        tree.nodes[arenaOperand].line,
        tree.nodes[arenaOperand].column
      );
    }
    try requireInitializedBinding(
      module,
      modules,
      moduleIndex,
      tree,
      arenaOperand,
      bindings,
      arenaBundleOwner
    );
    allowArenaBundleMove(
      inout bindings,
      tree.nodes[arenaOperand].offset
    );
  }
  let labelIndex: usize = 1;
  while (labelIndex < tree.nodes[index].labels.length) {
    if (tree.nodes[index].labels[labelIndex] == "...") {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a struct spread must be the first object initializer entry",
        tree.nodes[children[labelIndex]].line,
        tree.nodes[children[labelIndex]].column
      );
    }
    labelIndex = labelIndex + 1;
  }
  let explicitFields = Array<String>();
  let explicitIndex: usize = hasSpread ? usize(1) : usize(0);
  while (explicitIndex < tree.nodes[index].labels.length) {
    const explicitName = tree.nodes[index].labels[explicitIndex].copyBytes(
      0,
      tree.nodes[index].labels[explicitIndex].byteLength
    );
    if (containsString(explicitFields, explicitName)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `duplicate field initializer "${explicitName}"`,
        tree.nodes[children[explicitIndex]].line,
        tree.nodes[children[explicitIndex]].column
      );
    }
    explicitFields.push(move explicitName);
    explicitIndex = explicitIndex + 1;
  }
  let covered = Array<String>();
  let substitutions = Array<NativeValueBinding>();
  if (hasSpread) {
    if (!construction.valueStruct) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "struct spread requires a Z value struct",
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
    if (construction.customDeinit) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `struct spread is not available for ${expectedType} because it declares deinit`,
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
    let nativeVisiting = Array<String>();
    if (typeContainsForeignValueStorage(
      modules,
      moduleIndex,
      expectedType,
      nativeVisiting
    )) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `struct spread is not available for ${expectedType} because it contains native value storage`,
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }

    const spreadIndex = children[0];
    let spreadMode = "";
    let sourceIndex = spreadIndex;
    if (tree.nodes[spreadIndex].kind == ExpressionKind.unaryExpression) {
      spreadMode = tree.nodes[spreadIndex].value.copyBytes(
        0,
        tree.nodes[spreadIndex].value.byteLength
      );
      if (
        (spreadMode != "copy" && spreadMode != "move")
        || tree.nodes[spreadIndex].children.length != 1
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "struct spread accepts only plain, copy, or move capability",
          tree.nodes[spreadIndex].line,
          tree.nodes[spreadIndex].column
        );
      }
      sourceIndex = tree.nodes[spreadIndex].children[0];
    }
    if (tree.nodes[sourceIndex].kind != ExpressionKind.identifierExpression) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "struct spread currently requires a named local source",
        tree.nodes[sourceIndex].line,
        tree.nodes[sourceIndex].column
      );
    }
    const sourceName = identifierLookupName(tree.nodes[sourceIndex].value);
    const sourceBindingType = valueBindingType(bindings, sourceName);
    if (sourceBindingType.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "struct spread currently requires a named local source",
        tree.nodes[sourceIndex].line,
        tree.nodes[sourceIndex].column
      );
    }
    try requireInitializedBinding(
      module,
      modules,
      moduleIndex,
      tree,
      sourceIndex,
      bindings,
      sourceName
    );
    const sourceType = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      sourceIndex,
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, sourceIndex, sourceType);
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      sourceIndex,
      sourceType,
      inout evidence
    );

    const expectedLocation = typeSymbolLocation(
      modules,
      moduleIndex,
      expectedType
    );
    const sourceLocation = typeSymbolLocation(
      modules,
      moduleIndex,
      sourceType
    );
    let sameNominal = false;
    match (in expectedLocation) {
      some(expectedIdentity) => match (in sourceLocation) {
        some(sourceIdentity) => {
          sameNominal = expectedIdentity.moduleIndex
            == sourceIdentity.moduleIndex
            && expectedIdentity.symbolIndex == sourceIdentity.symbolIndex;
        }
        none => {}
      }
      none => {}
    }
    if (!sameNominal) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `struct spread for ${expectedType} requires the same nominal struct, found ${sourceType}`,
        tree.nodes[sourceIndex].line,
        tree.nodes[sourceIndex].column
      );
    }

    if (construction.genericInstance) {
      if (!equivalentTypes(
        modules,
        moduleIndex,
        expectedType,
        sourceType
      )) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `struct spread for ${expectedType} requires the same nominal specialization, found ${sourceType}`,
          tree.nodes[sourceIndex].line,
          tree.nodes[sourceIndex].column
        );
      }
    } else if (genericParameters.length > 0) {
      match (genericTypeShape(sourceType)) {
        some(generic) => {
          if (generic.arguments.length != genericParameters.length) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `struct spread for ${expectedType} cannot infer its generic arguments from ${sourceType}`,
              tree.nodes[sourceIndex].line,
              tree.nodes[sourceIndex].column
            );
          }
          let genericIndex: usize = 0;
          while (genericIndex < genericParameters.length) {
            addValueBinding(
              inout substitutions,
              genericParameters[genericIndex],
              generic.arguments[genericIndex]
            );
            genericIndex = genericIndex + 1;
          }
        }
        none => {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `struct spread for ${expectedType} requires concrete generic arguments`,
            tree.nodes[sourceIndex].line,
            tree.nodes[sourceIndex].column
          );
        }
      }
    } else if (!equivalentTypes(modules, moduleIndex, expectedType, sourceType)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `struct spread for ${expectedType} requires the same nominal specialization, found ${sourceType}`,
        tree.nodes[sourceIndex].line,
        tree.nodes[sourceIndex].column
      );
    }

    for (const fieldName of construction.allFields) {
      if (containsString(explicitFields, fieldName)) continue;
      match (aggregateFieldShape(
        modules,
        moduleIndex,
        expectedType,
        fieldName
      )) {
        some(field) => {
          const retainedType = substituteGenericType(
            field.typeName,
            substitutions
          );
          if (
            spreadMode.byteLength == 0
            && typeMovesOnOwnedUse(modules, moduleIndex, retainedType)
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `plain struct spread cannot retain ownership-bearing field "${fieldName}" of type ${retainedType}`,
              tree.nodes[spreadIndex].line,
              tree.nodes[spreadIndex].column
            );
          }
          if (spreadMode == "copy") {
            let copyVisiting = Array<String>();
            if (!typeSupportsExplicitCopy(
              modules,
              moduleIndex,
              retainedType,
              copyVisiting
            )) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `copy struct spread cannot copy field "${fieldName}" of type ${retainedType}`,
                tree.nodes[spreadIndex].line,
                tree.nodes[spreadIndex].column
              );
            }
          }
        }
        none => {}
      }
    }
    if (spreadMode == "move") {
      // A type naming a type parameter moves in every instance, as a plain
      // copy where it is copyable; the instance finds the move by offset.
      const typeParameterSource = typeMentionsActiveTypeParameter(bindings, sourceType);
      if (typeParameterSource) evidence.typeParameterMoves.add(tree.nodes[spreadIndex].offset);
      if (!typeParameterSource
        && !modules[moduleIndex].semanticEvidence.typeParameterMoves.has(tree.nodes[spreadIndex].offset)
        && !typeMovesOnOwnedUse(modules, moduleIndex, sourceType)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `type ${sourceType} has no unique ownership to move`,
          tree.nodes[spreadIndex].line,
          tree.nodes[spreadIndex].column
        );
      }
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        sourceIndex,
        sourceType,
        true,
        inout bindings
      );
    }
    if (spreadIndex != sourceIndex) {
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        spreadIndex,
        sourceType,
        inout evidence
      );
    }
  }
  let childIndex: usize = hasSpread ? usize(1) : usize(0);
  let storedViewOwner = "";
  while (childIndex < children.length && childIndex < tree.nodes[index].labels.length) {
    const fieldName = tree.nodes[index].labels[childIndex].copyBytes(
      0,
      tree.nodes[index].labels[childIndex].byteLength
    );
    if (containsString(covered, fieldName)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `duplicate field initializer "${fieldName}"`,
        tree.nodes[children[childIndex]].line,
        tree.nodes[children[childIndex]].column
      );
    }
    covered.push(fieldName.copyBytes(0, fieldName.byteLength));
    match (aggregateFieldShape(modules, moduleIndex, expectedType, fieldName)) {
      some(field) => {
        try requireVisibleField(
          module,
          modules,
          moduleIndex,
          tree,
          children[childIndex],
          bindings,
          field
        );
        if (field.foreignSize) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `Z sets "${fieldName}" to the size of ${expectedType}; leave it out`,
            tree.nodes[children[childIndex]].line,
            tree.nodes[children[childIndex]].column
          );
        }
        const contextualFieldType = settledContextualType(
          field.typeName,
          genericParameters,
          substitutions
        );
        let bundleFieldVisiting = Array<String>();
        const fieldExpression = children[childIndex];
        if (
          arenaBundleOwner.byteLength > 0
          && typeContainsStoredView(
            modules,
            moduleIndex,
            contextualFieldType,
            bundleFieldVisiting
          )
        ) {
          const bundleFieldOwner = storedViewOwnerForExpression(
            bindings,
            tree,
            fieldExpression
          );
          if (
            bundleFieldOwner.byteLength > 0
            && bundleFieldOwner != arenaBundleOwner
          ) throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `every dependent field in Arena-owned graph bundle "${expectedType}" must borrow from the moved Arena "${arenaBundleOwner}"`,
            tree.nodes[fieldExpression].line,
            tree.nodes[fieldExpression].column
          );
          if (
            bundleFieldOwner == arenaBundleOwner
            && tree.nodes[fieldExpression].kind == ExpressionKind.unaryExpression
            && tree.nodes[fieldExpression].value == "move"
            && tree.nodes[fieldExpression].children.length == 1
          ) {
            const movedField = tree.nodes[fieldExpression].children[0];
            allowArenaBundleMove(
              inout bindings,
              tree.nodes[movedField].offset
            );
          }
        }
        let optionalPayloadType = "";
        if (field.optionalField) {
          match (genericTypeShape(contextualFieldType)) {
            some(generic) => {
              if (generic.base == "Option" && generic.arguments.length == 1) {
                optionalPayloadType = generic.arguments[0].copyBytes(
                  0,
                  generic.arguments[0].byteLength
                );
              }
            }
            none => {}
          }
        }
        let actual = "";
        if (
          optionalPayloadType.byteLength > 0
          && tree.nodes[children[childIndex]].kind == ExpressionKind.objectExpression
        ) {
          actual = try inferContextualObjectExpressionNode(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            children[childIndex],
            optionalPayloadType,
            inout bindings,
            inout evidence
          );
        } else {
          // A bare `{ ... }` takes its type from a payload or an argument,
          // not from the field it initializes.
          if (tree.nodes[children[childIndex]].kind == ExpressionKind.objectExpression) {
            throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
              "cannot infer an object literal type here; use a named struct literal",
              tree.nodes[children[childIndex]].line, tree.nodes[children[childIndex]].column);
          }
          actual = try inferExpressionNodeTypeExpected(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            children[childIndex],
            contextualFieldType,
            inout bindings,
            inout evidence
          );
        }
        // A closure checked before its field's type parameters settled had no
        // expected type to record; lowering builds it from its checked type.
        if (
          contextualFieldType.byteLength == 0
          && tree.nodes[children[childIndex]].kind == ExpressionKind.closureExpression
          && actual.byteLength > 0
        ) recordExpressionResolution(modules, moduleIndex, tree, children[childIndex], actual, inout evidence);
        let liftsOptionalPayload = optionalPayloadType.byteLength > 0
          && !equivalentTypes(
            modules,
            moduleIndex,
            contextualFieldType,
            actual
          );
        if (genericParameters.length > 0) {
          let genericPattern = field.typeName.copyBytes(
            0,
            field.typeName.byteLength
          );
          if (liftsOptionalPayload) {
            match (genericTypeShape(genericPattern)) {
              some(generic) => {
                if (generic.base == "Option" && generic.arguments.length == 1) {
                  genericPattern = generic.arguments[0].copyBytes(
                    0,
                    generic.arguments[0].byteLength
                  );
                }
              }
              none => {}
            }
          }
          try bindGenericType(
            module,
            modules,
            moduleIndex,
            tree,
            children[childIndex],
            expectedType,
            genericPattern,
            actual,
            genericParameters,
            inout substitutions
          );
        }
        const concreteFieldType = substituteGenericType(
          field.typeName,
          substitutions
        );
        let consumedFieldType = concreteFieldType.copyBytes(
          0,
          concreteFieldType.byteLength
        );
        if (liftsOptionalPayload) {
          match (genericTypeShape(concreteFieldType)) {
            some(generic) => {
              if (generic.base == "Option" && generic.arguments.length == 1) {
                consumedFieldType = generic.arguments[0].copyBytes(
                  0,
                  generic.arguments[0].byteLength
                );
              }
            }
            none => {}
          }
        }
        try requireExpressionType(
          module,
          modules,
          moduleIndex,
          tree,
          children[childIndex],
          consumedFieldType,
          actual,
          bindings
        );
        if (typeIsClassReference(
          module,
          modules,
          moduleIndex,
          consumedFieldType
        )) {
          try invalidateLocallyContainedClassNode(
            module,
            tree,
            children[childIndex],
            inout bindings
          );
        }
        let viewVisiting = Array<String>();
        if (typeContainsStoredView(
          modules,
          moduleIndex,
          concreteFieldType,
          viewVisiting
        )) {
          if (viewsText(concreteFieldType) && expressionIsTextPart(bindings, tree, children[childIndex])) {
            throw keptTextPartError(module, tree, children[childIndex], `field "${fieldName}"`);
          }
          const fieldOwner = storedViewOwnerForExpression(
            bindings,
            tree,
            children[childIndex]
          );
          if (fieldOwner.byteLength == 0) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `view-bearing field "${fieldName}" must be initialized directly from proven borrowed storage`,
              tree.nodes[children[childIndex]].line,
              tree.nodes[children[childIndex]].column
            );
          }
          if (storedViewOwner.byteLength == 0) {
            storedViewOwner = fieldOwner.copyBytes(0, fieldOwner.byteLength);
          } else {
            const mergedOwner = mergeViewOwners(storedViewOwner, fieldOwner);
            if (mergedOwner == "__z_native_mixed_view_owner") {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `view-bearing struct "${expectedType}" must borrow from exactly one owner`,
                tree.nodes[index].line,
                tree.nodes[index].column
              );
            }
            storedViewOwner = move mergedOwner;
          }
        }
        try consumeOwnedExpressionNode(
          module,
          modules,
          moduleIndex,
          tree,
          children[childIndex],
          consumedFieldType,
          false,
          inout bindings
        );
      }
      none => {
        throw resolutionError(
          ModuleResolveErrorKind.unknownMember,
          module.path,
          `type ${expectedType} has no field ${fieldName}`,
          tree.nodes[children[childIndex]].line,
          tree.nodes[children[childIndex]].column
        );
      }
    }
    childIndex = childIndex + 1;
  }
  for (const fieldName of construction.fields) {
    if (!hasSpread && !containsString(covered, fieldName)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `missing field "${fieldName}" when constructing ${expectedType}`,
        tree.nodes[index].line,
        tree.nodes[index].column
      );
    }
  }
  let arguments = Array<String>();
  for (const parameter of genericParameters) {
    const argument = valueBindingType(substitutions, parameter);
    if (argument.byteLength == 0) return "";
    arguments.push(argument);
  }
  let constraintSubstitutions = copyValueBindings(substitutions);
  match (genericTypeShape(expectedType)) {
    some(generic) => {
      let typeIndex: usize = 0;
      while (
        typeIndex < construction.typeParameters.length
        && typeIndex < generic.arguments.length
      ) {
        addValueBinding(
          inout constraintSubstitutions,
          construction.typeParameters[typeIndex],
          generic.arguments[typeIndex]
        );
        typeIndex = typeIndex + 1;
      }
    }
    none => {}
  }
  try requireGenericConstraints(
    module,
    modules,
    moduleIndex,
    tree,
    index,
    construction.name,
    construction.typeParameterConstraints,
    constraintSubstitutions,
    bindings
  );
  let aggregateViewVisiting = Array<String>();
  if (
    arenaBundleOwner.byteLength > 0
    && storedViewOwner != arenaBundleOwner
  ) throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `every dependent field in Arena-owned graph bundle "${expectedType}" must borrow from the moved Arena "${arenaBundleOwner}"`,
    tree.nodes[index].line,
    tree.nodes[index].column
  );
  if (arenaBundleOwner.byteLength > 0) {
    closeArenaViewBindings(inout bindings, arenaBundleOwner, tree.nodes[index].line, tree.nodes[index].column);
  } else if (typeContainsStoredView(
    modules,
    moduleIndex,
    expectedType,
    aggregateViewVisiting
  )) {
    if (storedViewOwner.byteLength == 0) {
      storedViewOwner = ownerlessViewOwner();
    }
    setExpressionViewOrigin(
      inout bindings,
      tree.nodes[index].offset,
      storedViewOwner
    );
  }
  const constructed = genericParameters.length == 0
    ? expectedType.copyBytes(0, expectedType.byteLength)
    : parameterizedTypeName(expectedType, arguments);
  // A generic instance may be named by this literal alone, as inside a
  // literal of a type another module declares. Record it under the
  // literal's own key so this module still generates the instance.
  match (genericTypeShape(constructed)) {
    some(_) => recordValueResolutionAt(modules, moduleIndex,
      constructedTypeKey(tree.nodes[index].offset), tree.nodes[index].line,
      tree.nodes[index].column, constructed, inout evidence);
    none => {}
  }
  recordStructLiteral(modules, moduleIndex, tree, index, constructed, inout evidence);
  return constructed;
}

// A checked struct literal, for program metadata: the struct, its type
// arguments, and each written entry's checked type, under the literal's `{`.
// A named `Type({ ... })` moves it to its `(` (anchorStructLiteralAtCall).
function recordStructLiteral(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  objectIndex: usize,
  in constructed: String,
  inout evidence: ModuleSemanticEvidence
): void {
  const structType = transparentTypeName(modules, moduleIndex, constructed);
  const location = match (inferredTypeSymbolLocation(modules, moduleIndex, structType)) {
    some(found) => found;
    none => ModuleSymbolLocation({ moduleIndex: modules.length, symbolIndex: 0 });
  };
  if (
    location.moduleIndex >= modules.length
    || modules[location.moduleIndex].symbols[location.symbolIndex].kind
      != ModuleSymbolKind.structSymbol
  ) return;
  let typeArguments = Array<String>();
  match (genericTypeShape(structType)) {
    some(generic) => {
      for (const argument of generic.arguments) {
        typeArguments.push(copy argument);
      }
    }
    none => {}
  }
  let entryTypes = Array<String>();
  for (const label of tree.nodes[objectIndex].labels) {
    if (label == "...") {
      entryTypes.push(copy structType);
      continue;
    }
    match (aggregateFieldShape(modules, moduleIndex, structType, label)) {
      some(field) => entryTypes.push(copy field.typeName);
      none => entryTypes.push("");
    }
  }
  evidence.structLiterals.push(ModuleStructLiteralResolution({
    offset: tree.nodes[objectIndex].offset,
    line: tree.nodes[objectIndex].line,
    column: tree.nodes[objectIndex].column,
    targetModuleIndex: location.moduleIndex,
    targetSymbolIndex: location.symbolIndex,
    typeArguments,
    entryTypes,
  }));
}

// A named `Type({ ... })` is one site anchored at its `(`, as a call is; its
// object was just recorded under its `{`.
function anchorStructLiteralAtCall(
  in tree: ExpressionTree,
  callIndex: usize,
  objectIndex: usize,
  inout evidence: ModuleSemanticEvidence
): void {
  const count = evidence.structLiterals.length;
  if (count == 0 || evidence.structLiterals[count - 1].offset != tree.nodes[objectIndex].offset) return;
  evidence.structLiterals[count - 1].offset = tree.nodes[callIndex].offset;
  evidence.structLiterals[count - 1].line = tree.nodes[callIndex].line;
  evidence.structLiterals[count - 1].column = tree.nodes[callIndex].column;
}

// What the payload of a match on `rows.get(key)`, or on a call that gives an
// `Option<view T>`, points into. A method's result lies in its receiver, so
// other fields of the owner may change.
function lookedUpPlace(
  in bindings: Array<NativeValueBinding>, in tree: ExpressionTree, index: usize, in subjectType: String
): LookedUpPlace {
  const none = LookedUpPlace({ owner: "", path: "" });
  if (tree.nodes[index].kind != ExpressionKind.callExpression || !stringStartsWith(subjectType, "Option<view ")) return none;
  const owner = expressionViewOrigin(bindings, tree.nodes[index].offset);
  if (owner.byteLength == 0 || tree.nodes[index].children.length == 0) return none;
  const callee = tree.nodes[index].children[0];
  if (tree.nodes[callee].kind != ExpressionKind.memberExpression || tree.nodes[callee].children.length != 1) {
    return LookedUpPlace({ owner, path: "" });
  }
  const receiver = tree.nodes[callee].children[0];
  const root = expressionStorageRootName(tree, receiver);
  if (valueBindingViewOwner(bindings, root) == owner) {
    return LookedUpPlace({ owner, path: valueBindingViewPath(bindings, root) });
  }
  const path = root == owner ? expressionDirectFieldPath(tree, receiver) : "";
  if (path == owner) return LookedUpPlace({ owner, path: "" });
  return LookedUpPlace({ owner, path });
}

function inferMatchExpressionNodeType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const children = copyIndices(tree.nodes[index].children);
  if (children.length == 0) return "";
  const subjectType = try inferExpressionNodeType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    children[0],
    inout bindings,
    inout evidence
  );
  try requireSettledExpressionType(module, tree, children[0], subjectType);
  if (subjectType.byteLength == 0) return "";
  const subjectIndex = children[0];
  recordExpressionResolution(
    modules,
    moduleIndex,
    tree,
    subjectIndex,
    subjectType,
    inout evidence
  );
  const subjectRoot = expressionStorageRootName(tree, subjectIndex);
  const subjectRootType = valueBindingType(bindings, subjectRoot);
  let borrowedMatch = tree.nodes[index].value == "in";
  if (
    subjectRoot.byteLength > 0
    && valueBindingIsBorrowed(bindings, subjectRoot)
  ) borrowedMatch = true;
  // A constant keeps its value, so a match only looks at it.
  const constantSubject = subjectRoot.byteLength > 0 && subjectRootType.byteLength == 0
    && placeInConstant(modules, moduleIndex, tree, subjectIndex);
  if (constantSubject) borrowedMatch = true;
  // A shared Option stored in a field or element is matched in place: its
  // payload is lent, not taken from the owner that still releases it. A
  // local is still consumed, so an arm may await with the payload it owns.
  const subjectKind = tree.nodes[subjectIndex].kind;
  if (
    (subjectKind == ExpressionKind.memberExpression
      || subjectKind == ExpressionKind.indexExpression)
    && typeIsSharedOption(modules, moduleIndex, subjectType)
  ) borrowedMatch = true;
  if (borrowedMatch) evidence.borrowedMatchOffsets.add(tree.nodes[index].offset);
  // A closure that can run again keeps the shared Option it captured, so the
  // match takes a reference of its own, which the arm then owns.
  let sharesCapture = false;
  if (!borrowedMatch && subjectKind == ExpressionKind.identifierExpression) {
    const sharedCapture = sharedCaptureBindingName(subjectRoot);
    sharesCapture = valueBindingType(bindings, sharedCapture) == "true"
      && typeIsSharedOption(modules, moduleIndex, subjectType);
  }
  if (sharesCapture) evidence.sharedMatchOffsets.add(tree.nodes[index].offset);
  if (
    tree.nodes[index].value == "in"
    && !constantSubject
    && (
      subjectRoot.byteLength == 0
      || subjectRootType.byteLength == 0
    )
  ) {
    throw matchError(
      module,
      tree,
      subjectIndex,
      "match (in ...) requires stored enum storage"
    );
  }
  let matchSubjectType = subjectType.copyBytes(0, subjectType.byteLength);
  if (
    stringStartsWith(matchSubjectType, "view ")
    && matchSubjectType.byteLength > 5
  ) matchSubjectType = matchSubjectType.copyBytes(
    5,
    matchSubjectType.byteLength
  );
  let storedViewEnum = false;
  match (typeSymbolLocation(modules, moduleIndex, matchSubjectType)) {
    some(location) => {
      if (
        modules[location.moduleIndex].symbols[location.symbolIndex].kind
        == ModuleSymbolKind.enumSymbol
      ) {
        let subjectViewVisiting = Array<String>();
        storedViewEnum = typeContainsStoredView(
          modules,
          moduleIndex,
          subjectType,
          subjectViewVisiting
        );
      }
    }
    none => {}
  }
  const subjectViewOwner = valueBindingViewOwner(bindings, subjectRoot);
  const optionalViewSubject = subjectViewOwner.byteLength > 0
    && stringStartsWith(subjectType, "Option<view ");
  const subjectOwnership = valueBindingOwnership(bindings, subjectRoot);
  const lookup = lookedUpPlace(bindings, tree, subjectIndex, subjectType);
  if (
    storedViewEnum
    && (
      tree.nodes[index].value != "in"
      || subjectRoot.byteLength == 0
      || (
        subjectViewOwner.byteLength == 0
        && !valueBindingIsBorrowed(bindings, subjectRoot)
      )
    )
  ) {
    throw matchError(
      module,
      tree,
      subjectIndex,
      "a view-bearing enum must be matched from proven storage with match (in value)"
    );
  }
  if (!borrowedMatch) {
    // A shared Option is not moved by other owned uses, but a by-value match
    // on a local consumes it (lowering hands the payload to the arm).
    const consumesSharedLocal = !sharesCapture
      && subjectKind == ExpressionKind.identifierExpression
      && typeIsSharedOption(modules, moduleIndex, subjectType);
    try consumeOwnedExpressionNode(
      module,
      modules,
      moduleIndex,
      tree,
      subjectIndex,
      subjectType,
      consumesSharedLocal,
      inout bindings
    );
  }
  let shapeOption = matchShape(modules, moduleIndex, subjectType);
  let shapeKnown = false;
  let shape = NativeMatchShape({ name: "", variants: Array<NativeMatchVariant>() });
  match (shapeOption) {
    some(known) => {
      shape = move known;
      shapeKnown = true;
    }
    none => {}
  }
  if (!shapeKnown) {
    if (isDefinitelyNonMatchable(modules, moduleIndex, subjectType)) {
      throw matchError(module, tree, children[0], `match requires an enum value, found ${subjectType}`);
    }
    return "";
  }
  let payloads = shape.foreignUnion;
  for (const variant of shape.variants) {
    if (variant.payloadType.byteLength > 0) payloads = true;
  }
  evidence.matchSubjectTypes.push(ModuleMatchSubjectType({
    offset: tree.nodes[index].offset,
    typeName: copy subjectType,
    payloads,
  }));
  if (shape.foreignUnion) {
    if (tree.nodes[index].value != "in") {
      throw matchError(
        module,
        tree,
        index,
        "discriminated native union match requires match (in value)"
      );
    }
    let recorded = false;
    for (const existing of evidence.foreignUnionMatches) {
      if (
        existing.offset == tree.nodes[index].offset
        && existing.line == tree.nodes[index].line
        && existing.column == tree.nodes[index].column
      ) recorded = true;
    }
    if (!recorded) {
      let variants = Array<ModuleForeignUnionMatchVariant>();
      for (const variant of shape.variants) {
        let values = Array<String>();
        for (const value of variant.foreignValues) {
          values.push(value.copyBytes(0, value.byteLength));
        }
        variants.push(ModuleForeignUnionMatchVariant({
          name: variant.name.copyBytes(0, variant.name.byteLength),
          member: variant.foreignMember.copyBytes(
            0,
            variant.foreignMember.byteLength
          ),
          payloadType: variant.payloadType.copyBytes(
            0,
            variant.payloadType.byteLength
          ),
          values,
          fallback: variant.foreignFallback,
        }));
      }
      evidence.foreignUnionMatches.push(ModuleForeignUnionMatch({
        offset: tree.nodes[index].offset,
        line: tree.nodes[index].line,
        column: tree.nodes[index].column,
        unionType: subjectType.copyBytes(0, subjectType.byteLength),
        discriminantMember: shape.foreignDiscriminantMember.copyBytes(
          0,
          shape.foreignDiscriminantMember.byteLength
        ),
        discriminantType: shape.foreignDiscriminantType.copyBytes(
          0,
          shape.foreignDiscriminantType.byteLength
        ),
        variants,
      }));
    }
  }
  let covered = Array<String>();
  const expectedType = contextualExpectedType(bindings, tree, index);
  let resultType = "";
  let resultViewOwner = "";
  let unresolvedArm = false;
  let hasContinuingArm = false;
  let hasContinuingFlow = false;
  let continuingBindings = copyValueBindings(bindings);
  let childIndex: usize = 1;
  while (childIndex < children.length) {
    const armIndex = children[childIndex];
    const variantName = tree.nodes[armIndex].value.copyBytes(
      0,
      tree.nodes[armIndex].value.byteLength
    );
    const wildcard = variantName == "_";
    if (
      wildcard
      && tree.nodes[armIndex].labels.length > 0
      && tree.nodes[armIndex].labels[0] != "none"
    ) {
      throw matchError(
        module,
        tree,
        armIndex,
        "the wildcard match arm cannot bind a payload; write _ => ..."
      );
    }
    if (wildcard && childIndex + 1 < children.length) {
      throw matchError(
        module,
        tree,
        children[childIndex + 1],
        "unreachable match arm after wildcard; move _ to the final arm"
      );
    }
    const variantIndex = matchVariantIndex(shape, variantName);
    if (!wildcard && variantIndex == shape.variants.length) {
      throw matchError(module, tree, armIndex, `unknown variant ${variantName}`);
    }
    if (containsString(covered, variantName)) {
      throw matchError(module, tree, armIndex, `duplicate match arm ${variantName}`);
    }
    if (
      !wildcard
      &&
      shape.foreignUnion
      && tree.nodes[armIndex].labels.length > 0
      && tree.nodes[armIndex].labels[0] == "object"
    ) {
      throw matchError(
        module,
        tree,
        armIndex,
        "discriminated native union payloads require one direct view binding; destructure the view inside the arm"
      );
    }
    covered.push(variantName.copyBytes(0, variantName.byteLength));
    let armBindings = copyValueBindings(bindings);
    const armBindingIndex = armBindings.length;
    let outsideViews = holdOutsideViews(inout armBindings);
    if (outsideViews.length > 0 && matchIsStatement(arena, tree, index)) {
      releaseHeldViews(outsideViews, inout armBindings);
      outsideViews = Array<usize>();
    }
    markRegionControlFlow(inout armBindings, "branch");
    if (borrowedMatch && subjectRoot.byteLength > 0) {
      borrowMatchValueBindingInPlace(inout armBindings, subjectRoot);
      markVariableInUse(inout armBindings, subjectRoot, "match");
    }
    if (optionalViewSubject && subjectRoot.byteLength > 0) {
      markExpressionRootMoved(inout armBindings, subjectRoot, tree, subjectIndex);
    }
    if (!wildcard) try addMatchArmValueBindings(
        module,
        modules,
        moduleIndex,
        tree,
        armIndex,
        shape.variants[variantIndex],
        borrowedMatch,
        subjectRoot,
        lookup,
        inout armBindings,
        inout evidence
      );
    if (usesFailedBinding(arena, tree, subjectIndex, bindings)) markFailed(armBindingIndex, inout armBindings);
    const statements = copyIndices(tree.nodes[armIndex].statements);
    let armType = "";
    // A value match's arm written as a block is a value block: a `select`
    // anywhere in it gives the arm its value.
    const armIsValueBlock = statements.length == 1 && armSelectsEarly(arena, statements[0])
      && !matchIsStatement(arena, tree, index);
    if (armIsValueBlock) {
      const armSelectBinding = loopSelectTypeBindingName();
      addValueBinding(inout armBindings, armSelectBinding, expectedType);
    }
    if (statements.length == 1) {
      const leaves = endViewsOnLeaving(arena, statements[0], inout armBindings);
      releaseUnusedViewBindings(arena, statements, 0, leaves ? 0 : armBindingIndex, inout armBindings);
      armType = try inferMatchArmStatementType(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        statements[0],
        expectedType,
        armBindingIndex,
        inout armBindings,
        inout evidence
      );
      try requireSelectedArmValue(module, arena, tree, index, statements[0], armType);
      if (armIsValueBlock) {
        const armBlock = copyIndices(arena.nodes[statements[0]].children);
        armType = try valueBlockType(module, modules, moduleIndex, arena, armBlock, armType, expectedType,
          evidence);
      }
    }
    releaseHeldViews(outsideViews, inout armBindings);
    if (optionalViewSubject && subjectRoot.byteLength > 0) {
      setValueBindingOwnership(
        inout armBindings,
        subjectRoot,
        subjectOwnership
      );
    }
    if (armType != "__z_never") {
      if (!hasContinuingFlow) {
        continuingBindings = copyValueBindings(armBindings);
        hasContinuingFlow = true;
      } else {
        const previousBindings = copyValueBindings(continuingBindings);
        mergeBindingFlowStates(
          inout continuingBindings,
          previousBindings,
          armBindings
        );
      }
    }
    if (armType.byteLength == 0) unresolvedArm = true;
    else if (armType != "__z_never") {
      hasContinuingArm = true;
      let armViewVisiting = Array<String>();
      if (typeContainsStoredView(
        modules,
        moduleIndex,
        armType,
        armViewVisiting
      )) {
        const armOwner = storedViewOwnerForStatement(
          arena,
          statements[0],
          armBindings
        );
        if (armOwner.byteLength == 0) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "every continuing arm of a view-bearing match expression must produce proven stored provenance",
            tree.nodes[armIndex].line,
            tree.nodes[armIndex].column
          );
        }
        if (resultViewOwner.byteLength == 0) {
          resultViewOwner = armOwner.copyBytes(0, armOwner.byteLength);
        } else {
          const mergedOwner = mergeViewOwners(resultViewOwner, armOwner);
          if (mergedOwner == "__z_native_mixed_view_owner") {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "a view-bearing match expression cannot join values from different Arena owners",
              tree.nodes[armIndex].line,
              tree.nodes[armIndex].column
            );
          }
          resultViewOwner = move mergedOwner;
        }
      }
      if (resultType.byteLength == 0) resultType = armType.copyBytes(0, armType.byteLength);
      else if (!equivalentTypes(modules, moduleIndex, resultType, armType)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `match arm produces ${armType}, but previous arms produce ${resultType}`,
          tree.nodes[armIndex].line,
          tree.nodes[armIndex].column
        );
      }
    }
    childIndex = childIndex + 1;
  }
  for (const variant of shape.variants) {
    if (!containsString(covered, "_") && !containsString(covered, variant.name)) {
      throw matchError(
        module,
        tree,
        index,
        `non-exhaustive match; missing ${shape.name}.${variant.name}`
      );
    }
  }
  if (hasContinuingFlow) {
    copyBindingFlowStates(inout bindings, continuingBindings);
    try requireSettledRegionProvenance(
      module,
      bindings,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  if (unresolvedArm) return "";
  if (!hasContinuingArm) return "__z_never";
  if (resultViewOwner.byteLength > 0) setExpressionViewOrigin(
    inout bindings,
    tree.nodes[index].offset,
    resultViewOwner
  );
  return resultType;
}

function callArgumentNodes(in children: Array<usize>): Array<usize> {
  let arguments = Array<usize>();
  let index: usize = 1;
  while (index < children.length) {
    arguments.push(children[index]);
    index = index + 1;
  }
  return arguments;
}

struct NativeObjCRegistrationCall {
  callIndex: usize;
  receiverIndex: usize;
  receiverPath: String;
  method: NativeMethodCallShape;
  arguments: Array<usize>;
}

function objcRegistrationError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  return codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0812",
    module.path,
    message,
    tree.nodes[index].line,
    tree.nodes[index].column,
    1
  );
}

function objcCodedError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in code: String,
  in message: String
): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, code, module.path, message,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

function objcAdapterError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in message: String
): ModuleResolveError {
  return codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z0817",
    module.path,
    message,
    tree.nodes[index].line,
    tree.nodes[index].column,
    1
  );
}

function objcRegistrationCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): NativeObjCRegistrationCall throws ModuleResolveError {
  if (tree.nodes[callIndex].kind != ExpressionKind.callExpression) {
    throw objcRegistrationError(
      module,
      tree,
      callIndex,
      "objc.register add/remove values must be Objective-C method calls"
    );
  }
  const callChildren = copyIndices(tree.nodes[callIndex].children);
  if (callChildren.length == 0) throw objcRegistrationError(
    module,
    tree,
    callIndex,
    "objc.register add/remove values must be Objective-C method calls"
  );
  const calleeIndex = callChildren[0];
  if (
    tree.nodes[calleeIndex].kind != ExpressionKind.memberExpression
    || tree.nodes[calleeIndex].children.length != 1
  ) throw objcRegistrationError(
    module,
    tree,
    callIndex,
    "objc.register add/remove values must be Objective-C method calls"
  );
  const receiverIndex = tree.nodes[calleeIndex].children[0];
  const receiverType = try inferExpressionNodeType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    receiverIndex,
    inout bindings,
    inout evidence
  );
  try requireSettledExpressionType(module, tree, receiverIndex, receiverType);
  recordExpressionResolution(
    modules,
    moduleIndex,
    tree,
    receiverIndex,
    receiverType,
    inout evidence
  );
  const methodName = identifierLookupName(tree.nodes[calleeIndex].value);
  const arguments = callArgumentNodes(callChildren);
  const method = match (callableMethodCallShape(
    modules,
    moduleIndex,
    bindings,
    receiverType,
    methodName,
    false,
    arguments.length,
    tree.nodes[callIndex].labels
  )) {
    some(value) => value;
    none => throw objcRegistrationError(
      module,
      tree,
      calleeIndex,
      `objc.register could not resolve Objective-C method "${methodName}"`
    );
  };
  if (method.objectiveCSelector.byteLength == 0) {
    throw objcRegistrationError(
      module,
      tree,
      calleeIndex,
      "objc.register accepts imported Objective-C methods only"
    );
  }
  let requiredAffinity = method.signature.executorAffinity.copyBytes(
    0,
    method.signature.executorAffinity.byteLength
  );
  if (requiredAffinity.byteLength == 0) requiredAffinity =
    aggregateExecutorAffinity(
      modules,
      method.ownerModuleIndex,
      method.ownerSymbolIndex
    );
  try requireMainExecutorContext(
    module,
    tree,
    callIndex,
    bindings,
    requiredAffinity,
    `Objective-C registration method "${method.ownerName}.${method.objectiveCSelector}"`,
    inout evidence
  );
  const receiverPath = expressionDirectFieldPath(tree, receiverIndex);
  if (receiverPath.byteLength == 0) throw objcRegistrationError(
    module,
    tree,
    receiverIndex,
    "objc.register requires add/remove calls on stable named receiver storage"
  );
  return NativeObjCRegistrationCall({
    callIndex,
    receiverIndex,
    receiverPath,
    method,
    arguments,
  });
}

function stableObjCRegistrationArgument(
  in tree: ExpressionTree,
  index: usize
): boolean {
  const kind = tree.nodes[index].kind;
  return kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.stringExpression
    || kind == ExpressionKind.numberExpression
    || kind == ExpressionKind.booleanExpression
    || kind == ExpressionKind.nullExpression;
}

function sameObjCRegistrationArgument(
  in tree: ExpressionTree,
  left: usize,
  right: usize
): boolean {
  return stableObjCRegistrationArgument(tree, left)
    && stableObjCRegistrationArgument(tree, right)
    && tree.nodes[left].kind == tree.nodes[right].kind
    && tree.nodes[left].value == tree.nodes[right].value;
}

function inferObjCRegistrationMethodCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  in call: NativeObjCRegistrationCall,
  replaceParameter: usize,
  in replacementType: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let signature = methodCallableSignature(call.method);
  if (replaceParameter < signature.parameterTypes.length) {
    signature.parameterTypes[replaceParameter] = replacementType.copyBytes(
      0,
      replacementType.byteLength
    );
  }
  const substitutions = Array<NativeValueBinding>();
  const calleeIndex = tree.nodes[call.callIndex].children[0];
  const result = try inferSignatureCallType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    calleeIndex,
    call.callIndex,
    call.arguments,
    inout bindings,
    "",
    "",
    `${call.method.ownerName}.${call.method.name}`,
    signature,
    substitutions,
    call.method.ownerModuleIndex,
    call.method.ownerSymbolIndex,
    "method",
    inout evidence
  );
  if (call.method.objectiveCSelector.byteLength > 0) {
    recordResolvedObjCCallFacts(
      modules,
      tree,
      call.callIndex,
      call.method,
      inout evidence
    );
  }
  if (result != "void") throw objcRegistrationError(
    module,
    tree,
    call.callIndex,
    "objc.register add/remove methods must both return void"
  );
}

function recordResolvedObjCCallFacts(
  in modules: Array<ResolvedModule>,
  in tree: ExpressionTree,
  callIndex: usize,
  in method: NativeMethodCallShape,
  inout evidence: ModuleSemanticEvidence
): void {
  if (
    method.objectiveCSelector.byteLength == 0
    || method.ownerModuleIndex >= modules.length
    || method.ownerSymbolIndex
      >= modules[method.ownerModuleIndex].symbols.length
  ) return;
  const owner = view modules[method.ownerModuleIndex].symbols[
    method.ownerSymbolIndex
  ];
  let receiverNativeType = owner.importedName.copyBytes(
    0,
    owner.importedName.byteLength
  );
  match (in owner.typeSignature) {
    some(signature) => {
      if (signature.foreignNativeName.byteLength > 0) {
        receiverNativeType = signature.foreignNativeName.copyBytes(
          0,
          signature.foreignNativeName.byteLength
        );
      }
    }
    none => {}
  }
  recordObjCCallFacts(
    tree,
    callIndex,
    owner.foreignHeader,
    method.objectiveCSelector,
    receiverNativeType,
    method.objectiveCNativeReturnType,
    method.objectiveCParameterNativeTypes,
    method.objectiveCAsyncCallbackParameter,
    method.objectiveCAsyncResultParameter,
    method.objectiveCAsyncErrorParameter,
    inout evidence
  );
}

function requireResolvedObjCAdapterProtocols(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  in argumentNodes: Array<usize>,
  in method: NativeMethodCallShape,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  for (const protocol of method.objectiveCParameterProtocols) {
    if (protocol.parameterIndex >= argumentNodes.length) continue;
    const argumentNode = argumentNodes[protocol.parameterIndex];
    const found = evidence.expressionResolutionIndices.get(
      tree.nodes[argumentNode].offset
    );
    let resolutionIndex = evidence.expressionResolutions.length;
    match (in found) {
      some(index) => resolutionIndex = index;
      none => {}
    }
    if (resolutionIndex >= evidence.expressionResolutions.length) continue;
    const actualType = view evidence.expressionResolutions[
      resolutionIndex
    ].typeName;
    match (genericTypeShape(actualType)) {
      some(generic) => {
        if (
          qualifiedTypeMember(generic.base) != "Adapter"
          || generic.arguments.length != 1
        ) continue;
        if (!equivalentTypes(
          modules,
          moduleIndex,
          protocol.protocolName,
          generic.arguments[0]
        )) throw objcAdapterError(
          module,
          tree,
          argumentNode,
          `Objective-C method ${method.ownerName}.${method.name} requires ${protocol.protocolName}, found ${actualType}`
        );
      }
      none => {}
    }
  }
}

function inferObjCRegistration(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in namespaceName: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const arguments = callArgumentNodes(tree.nodes[callIndex].children);
  if (arguments.length != 1) throw objcRegistrationError(
    module,
    tree,
    callIndex,
    "objc.register expects one { add, remove } descriptor"
  );
  const descriptorIndex = arguments[0];
  if (tree.nodes[descriptorIndex].kind != ExpressionKind.objectExpression) {
    throw objcRegistrationError(
      module,
      tree,
      descriptorIndex,
      "objc.register expects an object with exactly add and remove"
    );
  }
  let addIndex = tree.nodes.length;
  let removeIndex = tree.nodes.length;
  let fieldIndex: usize = 0;
  while (fieldIndex < tree.nodes[descriptorIndex].labels.length) {
    const label = view tree.nodes[descriptorIndex].labels[fieldIndex];
    if (label == "add") addIndex = tree.nodes[descriptorIndex].children[fieldIndex];
    else if (label == "remove") {
      removeIndex = tree.nodes[descriptorIndex].children[fieldIndex];
    } else throw objcRegistrationError(
      module,
      tree,
      descriptorIndex,
      "objc.register descriptor permits only add and remove"
    );
    fieldIndex = fieldIndex + 1;
  }
  if (
    addIndex >= tree.nodes.length
    || removeIndex >= tree.nodes.length
    || tree.nodes[descriptorIndex].labels.length != 2
  ) throw objcRegistrationError(
    module,
    tree,
    descriptorIndex,
    "objc.register expects exactly one add and one remove method call"
  );
  const add = try objcRegistrationCall(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    addIndex,
    inout bindings,
    inout evidence
  );
  const remove = try objcRegistrationCall(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    removeIndex,
    inout bindings,
    inout evidence
  );
  if (add.receiverPath != remove.receiverPath) throw objcRegistrationError(
    module,
    tree,
    remove.receiverIndex,
    "objc.register add and remove must use the same Objective-C receiver"
  );
  let handlerParameter = add.arguments.length;
  for (const protocol of add.method.objectiveCParameterProtocols) {
    if (handlerParameter == add.arguments.length) {
      handlerParameter = protocol.parameterIndex;
    } else if (handlerParameter != protocol.parameterIndex) {
      throw objcRegistrationError(
        module,
        tree,
        add.callIndex,
        "objc.register add method must accept exactly one id<Protocol> parameter"
      );
    }
  }
  if (handlerParameter >= add.arguments.length) throw objcRegistrationError(
    module,
    tree,
    add.callIndex,
    "objc.register add method must accept exactly one id<Protocol> parameter"
  );
  if (remove.method.objectiveCParameterProtocols.length > 0) {
    throw objcRegistrationError(
      module,
      tree,
      remove.callIndex,
      "objc.register remove method cannot require another protocol adapter"
    );
  }
  const handlerNode = add.arguments[handlerParameter];
  if (tree.nodes[handlerNode].kind != ExpressionKind.identifierExpression) {
    throw objcRegistrationError(
      module,
      tree,
      handlerNode,
      "objc.register protocol owners must be stored Z class bindings"
    );
  }
  const handlerName = identifierLookupName(tree.nodes[handlerNode].value);
  const handlerType = valueBindingType(bindings, handlerName);
  const handlerLocation = match (typeSymbolLocation(
    modules,
    moduleIndex,
    handlerType
  )) {
    some(location) => location;
    none => throw objcRegistrationError(
      module,
      tree,
      handlerNode,
      "objc.register protocol owner must have a known Z class type"
    );
  };
  if (
    modules[handlerLocation.moduleIndex].symbols[handlerLocation.symbolIndex].kind
      != ModuleSymbolKind.classSymbol
  ) throw objcRegistrationError(
    module,
    tree,
    handlerNode,
    "objc.register protocol owner must be a Z class"
  );
  for (const protocol of add.method.objectiveCParameterProtocols) {
    if (!typeSatisfiesTrait(
      modules,
      moduleIndex,
      handlerType,
      protocol.protocolName
    )) throw objcRegistrationError(
      module,
      tree,
      handlerNode,
      `${handlerType} does not implement Objective-C protocol ${protocol.protocolName}`
    );
  }
  let removeArgumentIndex: usize = 0;
  let removeArgumentSources = Array<usize>();
  while (removeArgumentIndex < remove.arguments.length) {
    const removeArgument = remove.arguments[removeArgumentIndex];
    let matchCount: usize = 0;
    let matchedAddArgument: usize = add.arguments.length;
    let addArgumentIndex: usize = 0;
    while (addArgumentIndex < add.arguments.length) {
      if (
        addArgumentIndex != handlerParameter
        && sameObjCRegistrationArgument(
          tree,
          add.arguments[addArgumentIndex],
          removeArgument
        )
        && addArgumentIndex
          < add.method.objectiveCParameterNativeTypes.length
        && removeArgumentIndex
          < remove.method.objectiveCParameterNativeTypes.length
        && add.method.objectiveCParameterNativeTypes[addArgumentIndex]
          == remove.method.objectiveCParameterNativeTypes[removeArgumentIndex]
      ) {
        matchCount = matchCount + 1;
        matchedAddArgument = addArgumentIndex;
      }
      addArgumentIndex = addArgumentIndex + 1;
    }
    if (matchCount != 1) throw objcRegistrationError(
      module,
      tree,
      removeArgument,
      "objc.register remove arguments must reuse exactly one add-time named or literal value with the same native ABI type"
    );
    removeArgumentSources.push(matchedAddArgument);
    removeArgumentIndex = removeArgumentIndex + 1;
  }
  try inferObjCRegistrationMethodCall(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    add,
    handlerParameter,
    handlerType,
    inout bindings,
    inout evidence
  );
  const noReplacementParameter = remove.arguments.length;
  try inferObjCRegistrationMethodCall(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    remove,
    noReplacementParameter,
    "",
    inout bindings,
    inout evidence
  );
  const receiverSymbol = view modules[add.method.ownerModuleIndex].symbols[
    add.method.ownerSymbolIndex
  ];
  let receiverNativeType = receiverSymbol.importedName.copyBytes(
    0,
    receiverSymbol.importedName.byteLength
  );
  match (in receiverSymbol.typeSignature) {
    some(signature) => {
      if (signature.foreignNativeName.byteLength > 0) {
        receiverNativeType = signature.foreignNativeName.copyBytes(
          0,
          signature.foreignNativeName.byteLength
        );
      }
    }
    none => {}
  }
  let protocolNativeNames = Array<String>();
  let protocolMethods = Array<ModuleObjCProtocolMethodResolution>();
  for (const protocol of add.method.objectiveCParameterProtocols) {
    try appendObjCProtocolAdapterPlan(module, modules, moduleIndex, tree, handlerNode, handlerNode,
      handlerType, handlerLocation, protocol.protocolName, "objc.register", "Z0812",
      inout protocolNativeNames, inout protocolMethods);
  }
  let addParameterNativeTypes = Array<String>();
  for (const nativeType of add.method.objectiveCParameterNativeTypes) {
    addParameterNativeTypes.push(nativeType.copyBytes(0, nativeType.byteLength));
  }
  let removeParameterNativeTypes = Array<String>();
  for (const nativeType of remove.method.objectiveCParameterNativeTypes) {
    removeParameterNativeTypes.push(nativeType.copyBytes(
      0,
      nativeType.byteLength
    ));
  }
  evidence.objectiveCRegistrations.push(ModuleObjCRegistrationResolution({
    moduleIndex,
    offset: tree.nodes[callIndex].offset,
    line: tree.nodes[callIndex].line,
    column: tree.nodes[callIndex].column,
    foreignHeader: receiverSymbol.foreignHeader.copyBytes(
      0,
      receiverSymbol.foreignHeader.byteLength
    ),
    receiverNativeType,
    ownerType: handlerType.copyBytes(0, handlerType.byteLength),
    ownerModuleIndex: handlerLocation.moduleIndex,
    ownerSymbolIndex: handlerLocation.symbolIndex,
    protocolNativeNames,
    protocolMethods,
    addSelector: add.method.objectiveCSelector.copyBytes(
      0,
      add.method.objectiveCSelector.byteLength
    ),
    addParameterNativeTypes,
    handlerParameter,
    removeSelector: remove.method.objectiveCSelector.copyBytes(
      0,
      remove.method.objectiveCSelector.byteLength
    ),
    removeParameterNativeTypes,
    removeArgumentSources,
  }));
  return `${namespaceName}.Registration`;
}

// The methods a Z class's generated Objective-C adapter forwards for one
// imported protocol and the protocols it extends, appended with that
// protocol's native name. objc.adapt, objc.bind, and objc.register share it;
// `operation` and `code` name the caller.
function appendObjCProtocolAdapterPlan(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  ownerNode: usize,
  protocolNode: usize,
  in ownerType: String,
  in ownerLocation: ModuleSymbolLocation,
  in protocolType: String,
  in operation: String,
  in code: String,
  inout protocolNativeNames: Array<String>,
  inout protocolMethods: Array<ModuleObjCProtocolMethodResolution>
): void throws ModuleResolveError {
  const protocolLocation = match (typeSymbolLocation(
    modules,
    moduleIndex,
    protocolType
  )) {
    some(location) => location;
    none => throw objcCodedError(module, tree, protocolNode, code, `${operation} cannot resolve Objective-C protocol ${protocolType}`
    );
  };
  const protocolSymbol = view modules[protocolLocation.moduleIndex].symbols[
    protocolLocation.symbolIndex
  ];
  if (!typeSatisfiesTrait(
    modules,
    moduleIndex,
    ownerType,
    protocolType
  )) throw objcCodedError(module, tree, ownerNode, code, `${ownerType} does not implement Objective-C protocol ${protocolType}`
  );

  let protocolNativeName = protocolSymbol.importedName.copyBytes(
    0,
    protocolSymbol.importedName.byteLength
  );
  let protocolMetadataPresent = false;
  let protocolMetadataValid = false;
  match (in protocolSymbol.typeSignature) {
    some(protocolSignature) => {
      protocolMetadataPresent = true;
      protocolMetadataValid = protocolSignature.foreignKind == "objcProtocol";
      if (protocolSignature.foreignNativeName.byteLength > 0) {
        protocolNativeName = protocolSignature.foreignNativeName.copyBytes(
          0,
          protocolSignature.foreignNativeName.byteLength
        );
      }
    }
    none => {}
  }
  if (!protocolMetadataPresent) throw objcCodedError(module, tree, protocolNode, code, `${operation} lost Objective-C protocol metadata for ${protocolType}`
  );
  if (!protocolMetadataValid) throw objcCodedError(module, tree, protocolNode, code, `${operation} requires an imported Objective-C protocol, found ${protocolType}`
  );
  const chain = objcProtocolChain(modules, protocolLocation);
  for (const declaring of chain) {
    const declaringSymbol = view modules[declaring.moduleIndex].symbols[declaring.symbolIndex];
    match (in declaringSymbol.typeSignature) {
      some(declaringSignature) => {
        for (const requirement of declaringSignature.methods) {
          if (
            requirement.staticMethod
            || requirement.objectiveCSelector.byteLength == 0
          ) continue;
          // A selector already answered for an earlier protocol, or nearer in
          // this chain, is forwarded once.
          let answered = false;
          for (const known of protocolMethods) {
            if (known.selector == requirement.objectiveCSelector) answered = true;
          }
          if (answered) continue;
          let targetName = "";
          match (in modules[ownerLocation.moduleIndex].symbols[
            ownerLocation.symbolIndex
          ].typeSignature) {
            some(ownerSignature) => {
              for (const method of ownerSignature.methods) {
                if (
                  !method.staticMethod
                  && (
                    method.objectiveCImplementationSelector
                      == requirement.objectiveCSelector
                    || (
                      method.objectiveCImplementationSelector.byteLength == 0
                      && method.name == requirement.name
                      && !method.overloaded
                    )
                  )
                ) targetName = overloadMethodName(method);
              }
            }
            none => {}
          }
          if (targetName.byteLength == 0) {
            if (requirement.objectiveCRequired) throw objcCodedError(module, tree, ownerNode, code, `${ownerType} does not provide Objective-C protocol method ${requirement.name}`
            );
            continue;
          }
          if (fillsObjCObjects(requirement)) throw objcCodedError(module, tree, ownerNode, code,
            `Objective-C protocol method "${requirement.objectiveCSelector}" gives its error or an object through a pointer, which a Z method can't do yet`
          );
          let nativeParameterTypes = Array<String>();
          for (const nativeType of requirement.objectiveCParameterNativeTypes) {
            nativeParameterTypes.push(nativeType.copyBytes(
              0,
              nativeType.byteLength
            ));
          }
          protocolMethods.push(ModuleObjCProtocolMethodResolution({
            protocolNativeName: copy declaringSymbol.importedName,
            targetName,
            selector: requirement.objectiveCSelector.copyBytes(
              0,
              requirement.objectiveCSelector.byteLength
            ),
            nativeReturnType: requirement.objectiveCNativeReturnType.copyBytes(
              0,
              requirement.objectiveCNativeReturnType.byteLength
            ),
            nativeParameterTypes,
          }));
        }
      }
      none => {}
    }
  }
  for (const existing of protocolNativeNames) {
    if (existing == protocolNativeName) return;
  }
  protocolNativeNames.push(move protocolNativeName);
}

function inferObjCAdapter(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  calleeIndex: usize,
  in namespaceName: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const explicit = match (explicitCallTypeArguments(tree, calleeIndex)) {
    some(arguments) => arguments;
    none => throw objcAdapterError(
      module,
      tree,
      calleeIndex,
      "objc.adapt requires one explicit Objective-C protocol type"
    );
  };
  if (explicit.arguments.length != 1) throw objcAdapterError(
    module,
    tree,
    calleeIndex,
    `objc.adapt expects one protocol type argument, received ${explicit.arguments.length}`
  );
  const arguments = callArgumentNodes(tree.nodes[callIndex].children);
  if (arguments.length != 1) throw objcAdapterError(
    module,
    tree,
    callIndex,
    `objc.adapt expects one stored Z class controller, received ${arguments.length}`
  );
  const ownerNode = arguments[0];
  if (tree.nodes[ownerNode].kind != ExpressionKind.identifierExpression) {
    throw objcAdapterError(
      module,
      tree,
      ownerNode,
      "objc.adapt requires a stored Z class binding so the adapter can retain its controller"
    );
  }
  const ownerName = identifierLookupName(tree.nodes[ownerNode].value);
  try requireInitializedBinding(
    module,
    modules,
    moduleIndex,
    tree,
    ownerNode,
    bindings,
    ownerName
  );
  const ownerType = try inferExpressionNodeType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    ownerNode,
    inout bindings,
    inout evidence
  );
  try requireSettledExpressionType(module, tree, ownerNode, ownerType);
  recordExpressionResolution(
    modules,
    moduleIndex,
    tree,
    ownerNode,
    ownerType,
    inout evidence
  );
  const ownerLocation = match (typeSymbolLocation(
    modules,
    moduleIndex,
    ownerType
  )) {
    some(location) => location;
    none => throw objcAdapterError(
      module,
      tree,
      ownerNode,
      "objc.adapt controller must have a known Z class type"
    );
  };
  if (
    modules[ownerLocation.moduleIndex].symbols[ownerLocation.symbolIndex].kind
      != ModuleSymbolKind.classSymbol
  ) throw objcAdapterError(
    module,
    tree,
    ownerNode,
    "objc.adapt controller must be a Z class"
  );

  const protocolType = explicit.arguments[0].copyBytes(
    0,
    explicit.arguments[0].byteLength
  );
  let protocolNativeNames = Array<String>();
  let protocolMethods = Array<ModuleObjCProtocolMethodResolution>();
  try appendObjCProtocolAdapterPlan(module, modules, moduleIndex, tree, ownerNode, calleeIndex,
    ownerType, ownerLocation, protocolType, "objc.adapt", "Z0817",
    inout protocolNativeNames, inout protocolMethods);
  const requiredAffinity = "thread.main";
  try requireMainExecutorContext(
    module,
    tree,
    callIndex,
    bindings,
    requiredAffinity,
    `Objective-C protocol adapter for ${protocolType}`,
    inout evidence
  );
  evidence.objectiveCAdapters.push(ModuleObjCAdapterResolution({
    moduleIndex,
    offset: tree.nodes[callIndex].offset,
    line: tree.nodes[callIndex].line,
    column: tree.nodes[callIndex].column,
    ownerType: ownerType.copyBytes(0, ownerType.byteLength),
    ownerModuleIndex: ownerLocation.moduleIndex,
    ownerSymbolIndex: ownerLocation.symbolIndex,
    protocolType: protocolType.copyBytes(0, protocolType.byteLength),
    protocolNativeNames,
    protocolMethods,
  }));
  return `${namespaceName}.Adapter<${protocolType}>`;
}

// `objc.bind(object, { property: owner })`: each property is a zeroing weak
// protocol property of a non-null Objective-C object, and each owner a stored
// Z class implementing that property's protocols. The returned binding
// retains the object, the generated adapters, and through them each owner.
// The rules and Z0810 messages are Stage 0's.
function inferObjCBinding(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in namespaceName: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const arguments = callArgumentNodes(tree.nodes[callIndex].children);
  if (arguments.length != 2 || tree.nodes[arguments[1]].kind != ExpressionKind.objectExpression) {
    throw objcCodedError(module, tree, callIndex, "Z0810",
      "objc.bind expects an Objective-C object and a protocol-binding object literal");
  }
  const objectNode = arguments[0];
  const descriptor = arguments[1];
  const objectType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, objectNode,
    inout bindings, inout evidence);
  try requireSettledExpressionType(module, tree, objectNode, objectType);
  recordExpressionResolution(modules, moduleIndex, tree, objectNode, objectType, inout evidence);
  const nullableTarget = nullableTargetType(objectType);
  if (nullableTarget.byteLength > 0) throw objcCodedError(module, tree, objectNode, "",
    `nullable Objective-C ${nullableTarget} must be checked before member access`);
  const objectLocation = match (typeSymbolLocation(modules, moduleIndex, objectType)) {
    some(location) => location;
    none => throw objcCodedError(module, tree, objectNode, "Z0810", "objc.bind requires a non-null Objective-C instance");
  };
  const objectSymbol = view modules[objectLocation.moduleIndex].symbols[objectLocation.symbolIndex];
  let className = copy objectSymbol.importedName;
  let objectInterface = false;
  match (in objectSymbol.typeSignature) {
    some(signature) => {
      objectInterface = signature.foreignKind == "objcInterface";
      if (signature.foreignNativeName.byteLength > 0) className = copy signature.foreignNativeName;
    }
    none => {}
  }
  if (!objectInterface) throw objcCodedError(module, tree, objectNode, "Z0810",
    "objc.bind requires a non-null Objective-C instance");
  let seen = Array<String>();
  let properties = Array<ModuleObjCBoundProperty>();
  let fieldIndex: usize = 0;
  while (fieldIndex < tree.nodes[descriptor].labels.length) {
    const name = copy tree.nodes[descriptor].labels[fieldIndex];
    const valueNode = tree.nodes[descriptor].children[fieldIndex];
    fieldIndex = fieldIndex + 1;
    for (const earlier of seen) {
      if (earlier == name) throw objcCodedError(module, tree, valueNode, "Z0810",
        `duplicate Objective-C protocol binding "${name}"`);
    }
    seen.push(copy name);
    let setter = "";
    let ownership = "";
    let protocols = Array<String>();
    match (in objectSymbol.typeSignature) {
      some(signature) => {
        for (const field of signature.fields) {
          if (field.name != name || field.classProperty || field.readonlyField) continue;
          setter = copy field.objectiveCSetter;
          ownership = copy field.objectiveCOwnership;
          for (const protocol of field.objectiveCProtocols) {
            protocols.push(rebaseTypeName(modules, objectLocation.moduleIndex, moduleIndex, protocol));
          }
        }
      }
      none => {}
    }
    if (setter.byteLength == 0 || protocols.length == 0) throw objcCodedError(module, tree, valueNode, "Z0810",
      `Objective-C ${className} property "${name}" is not a writable protocol property`);
    if (ownership != "weak") throw objcCodedError(module, tree, valueNode, "Z0810",
      `objc.bind currently requires a zeroing weak protocol property; ${className}.${name} is ${ownership}`);
    if (tree.nodes[valueNode].kind != ExpressionKind.identifierExpression) throw objcCodedError(module, tree,
      valueNode, "Z0810", "objc.bind protocol owners must be stored Z class bindings");
    const ownerName = identifierLookupName(tree.nodes[valueNode].value);
    try requireInitializedBinding(module, modules, moduleIndex, tree, valueNode, bindings, ownerName);
    const ownerType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, valueNode,
      inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, valueNode, ownerType);
    recordExpressionResolution(modules, moduleIndex, tree, valueNode, ownerType, inout evidence);
    // Stage 0's wording names the Objective-C protocols.
    let required = "";
    for (const protocol of protocols) {
      let protocolNativeName = copy protocol;
      match (typeSymbolLocation(modules, moduleIndex, protocol)) {
        some(location) => protocolNativeName = copy modules[location.moduleIndex].symbols[location.symbolIndex].importedName;
        none => {}
      }
      required = required.byteLength == 0 ? move protocolNativeName : `${required} & ${protocolNativeName}`;
    }
    const ownerLocation = match (typeSymbolLocation(modules, moduleIndex, ownerType)) {
      some(location) => location;
      none => throw objcCodedError(module, tree, valueNode, "Z0810",
        `"${name}" requires a Z class implementing ${required}`);
    };
    if (modules[ownerLocation.moduleIndex].symbols[ownerLocation.symbolIndex].kind != ModuleSymbolKind.classSymbol) {
      throw objcCodedError(module, tree, valueNode, "Z0810",
        `"${name}" requires a Z class implementing ${required}`);
    }
    // A class implementing no Objective-C protocol is not a controller;
    // otherwise the first missing protocol is named.
    let missing = "";
    for (const protocol of protocols) {
      if (missing.byteLength > 0 || typeSatisfiesTrait(modules, moduleIndex, ownerType, protocol)) continue;
      missing = copy protocol;
      match (typeSymbolLocation(modules, moduleIndex, protocol)) {
        some(location) => missing = copy modules[location.moduleIndex].symbols[location.symbolIndex].importedName;
        none => {}
      }
    }
    let implementsObjCProtocol = false;
    match (in modules[ownerLocation.moduleIndex].symbols[ownerLocation.symbolIndex].typeSignature) {
      some(ownerSignature) => {
        for (const implemented of ownerSignature.implementedTraits) {
          match (typeSymbolLocation(modules, ownerLocation.moduleIndex, implemented)) {
            some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
              some(traitSignature) => {
                if (traitSignature.foreignKind == "objcProtocol") implementsObjCProtocol = true;
              }
              none => {}
            }
            none => {}
          }
        }
      }
      none => {}
    }
    if (!implementsObjCProtocol) throw objcCodedError(module, tree, valueNode, "Z0810",
      `"${name}" requires a Z class implementing ${required}`);
    if (missing.byteLength > 0) throw objcCodedError(module, tree, valueNode, "Z0810",
      `${ownerType} does not implement Objective-C protocol ${missing}`);
    let protocolNativeNames = Array<String>();
    let protocolMethods = Array<ModuleObjCProtocolMethodResolution>();
    for (const protocol of protocols) {
      try appendObjCProtocolAdapterPlan(module, modules, moduleIndex, tree, valueNode, valueNode,
        ownerType, ownerLocation, protocol, "objc.bind", "Z0810",
        inout protocolNativeNames, inout protocolMethods);
    }
    properties.push(ModuleObjCBoundProperty({
      setter,
      ownerName,
      adapter: ModuleObjCAdapterResolution({
        moduleIndex,
        offset: tree.nodes[callIndex].offset,
        line: tree.nodes[callIndex].line,
        column: tree.nodes[callIndex].column,
        ownerType: copy ownerType,
        ownerModuleIndex: ownerLocation.moduleIndex,
        ownerSymbolIndex: ownerLocation.symbolIndex,
        protocolType: copy protocols[0],
        protocolNativeNames,
        protocolMethods,
      }),
    }));
  }
  if (properties.length == 0) throw objcCodedError(module, tree, descriptor, "Z0810",
    "objc.bind requires at least one protocol property");
  evidence.objectiveCBindings.push(ModuleObjCBindingResolution({
    moduleIndex,
    offset: tree.nodes[callIndex].offset,
    line: tree.nodes[callIndex].line,
    column: tree.nodes[callIndex].column,
    objectNativeType: move className,
    properties,
  }));
  return `${namespaceName}.Binding`;
}

function hasNativeObjCRegistrationMetadata(
  in modules: Array<ResolvedModule>
): boolean {
  for (const module of modules) {
    for (const symbol of module.symbols) {
      match (in symbol.typeSignature) {
        some(signature) => {
          if (signature.foreignKind == "objcInterface") return true;
        }
        none => {}
      }
    }
  }
  return false;
}

function isNativeObjectiveCObjectType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const nullableTarget = nullableTargetType(typeName);
  let target = typeName.copyBytes(0, typeName.byteLength);
  if (nullableTarget.byteLength > 0) target = nullableTarget;
  if (transparentTypeName(modules, moduleIndex, target) == nativeObjCObjectTypeName) return true;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, target)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex]
        .symbols[location.symbolIndex];
      if (symbol.kind != ModuleSymbolKind.classSymbol) return false;
      return match (in symbol.typeSignature) {
        some(signature) => signature.foreignKind == "objcInterface";
        none => false;
      };
    }
    none => false;
  };
}

// Whether `typeName` is a Z class that extends an Objective-C class, or a
// nullable one.
function isNativeObjCSubclassType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const target = nullableTargetType(typeName);
  const className = target.byteLength > 0 ? copy target : copy typeName;
  const base = nativeObjCSubclassBase(modules, moduleIndex, className);
  return base.byteLength > 0;
}

// Whether `fieldName` is one of the fields a Z class that extends an
// Objective-C class declares itself, not a property it inherits.
function isNativeSubclassStoredField(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in fieldName: String
): boolean {
  return match (aggregateFieldShape(modules, moduleIndex, ownerType, fieldName)) {
    some(field) => field.nativeSubclassStorage;
    none => false;
  };
}

function optionalReceiverPayloadType(in typeName: String): Option<String> {
  match (genericTypeShape(typeName)) {
    some(generic) => {
      if (generic.base == "Option" && generic.arguments.length == 1) {
        return Option.some(generic.arguments[0].copyBytes(
          0,
          generic.arguments[0].byteLength
        ));
      }
    }
    none => {}
  }
  return Option<String>.none;
}

// A node in a `??` fallback that lowering runs ahead of its statement, which
// would run the fallback when the left side has a payload; tree length if
// there is none. A closure's body runs later, so it is not searched.
function fallbackRunsAheadNode(in tree: ExpressionTree, index: usize): usize {
  const kind = tree.nodes[index].kind;
  if (kind == ExpressionKind.closureExpression) return tree.nodes.length;
  if (
    kind == ExpressionKind.tryExpression
    || kind == ExpressionKind.attemptExpression
    || kind == ExpressionKind.awaitExpression
    || kind == ExpressionKind.spawnExpression
    || kind == ExpressionKind.matchExpression
    || kind == ExpressionKind.ifExpression
    || kind == ExpressionKind.whileExpression
    || kind == ExpressionKind.forExpression
    || kind == ExpressionKind.valueBlockExpression
    || kind == ExpressionKind.unsafeExpression
    || kind == ExpressionKind.asyncScopeExpression
    || kind == ExpressionKind.executorPlacementExpression
    || kind == ExpressionKind.executorOnExpression
  ) return index;
  for (const child of tree.nodes[index].children) {
    const found = fallbackRunsAheadNode(tree, child);
    if (found < tree.nodes.length) return found;
  }
  return tree.nodes.length;
}

// `left ?? fallback`: the payload of an Option or a nullable Objective-C
// reference, or the fallback, which runs only when there is none. A stored
// payload with cleanup is lent, as `?.` lends one: the result is a view tied
// to the left side's owner, so the fallback must outlive it too (a literal or
// a stored value). A payload the left side made is taken, so the fallback
// must then be owned as well. A shared identity (a class, an Objective-C
// object, a Weak, a function value, or a sending channel endpoint) is shared
// as a plain read shares it: the result is an owned reference either way.
function inferFallbackExpressionType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in left: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const leftNode = tree.nodes[index].children[0];
  const fallbackNode = tree.nodes[index].children[1];
  let payload = "";
  let nullableReference = false;
  let shared = false;
  if (left.byteLength > 0) {
    let optionType = transparentTypeName(modules, moduleIndex, left);
    if (stringStartsWith(optionType, "view ")) {
      const viewed = optionType.copyBytes(5, optionType.byteLength);
      optionType = transparentTypeName(modules, moduleIndex, viewed);
    }
    match (optionalReceiverPayloadType(optionType)) {
      some(found) => payload = copy found;
      none => {}
    }
    shared = typeIsSharedOption(modules, moduleIndex, optionType);
    const target = nullableTargetType(optionType);
    if (payload.byteLength == 0 && target.byteLength > 0
      && typeIsNativeObjCReference(modules, moduleIndex, target)) {
      payload = copy target;
      nullableReference = true;
    }
    if (payload.byteLength == 0) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `\`??\` needs an Option or a nullable Objective-C reference on its left, found ${left}`,
        tree.nodes[leftNode].line, tree.nodes[leftNode].column);
    }
  }
  const payloadView = stringStartsWith(payload, "view ");
  const payloadValue = payloadView ? payload.copyBytes(5, payload.byteLength) : copy payload;
  let cleanupVisiting = Array<String>();
  const valueCleanup = payload.byteLength > 0 && !nullableReference
    && typeHasCleanup(modules, moduleIndex, payloadValue, cleanupVisiting);
  const cleanup = valueCleanup && !payloadView;
  // A view of a cleanup-free payload, such as a lookup's `Option<view i32>`,
  // gives the value it looks at, as any scalar payload does.
  let lent = payloadView && valueCleanup;
  let owner = "";
  if (payloadView) owner = storedViewOwnerForExpression(bindings, tree, leftNode);
  if (cleanup) {
    if (typeIsNativeObjCReference(modules, moduleIndex, payloadValue)) shared = true;
    const leftRoot = expressionStorageRootName(tree, leftNode);
    const leftKind = tree.nodes[leftNode].kind;
    if (leftRoot.byteLength > 0) {
      // A stored shared payload is retained, not lent.
      if (!shared) {
        lent = true;
        owner = expressionViewOrigin(bindings, tree.nodes[leftNode].offset);
        if (owner.byteLength == 0) owner = valueBindingViewOwner(bindings, leftRoot);
        if (owner.byteLength == 0) owner = copy leftRoot;
      }
    } else if (leftKind == ExpressionKind.memberExpression || leftKind == ExpressionKind.indexExpression) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "`??` cannot lend or take a payload with cleanup from a field of a temporary; bind the temporary first",
        tree.nodes[leftNode].line, tree.nodes[leftNode].column);
    }
  }
  // The fallback runs only on one path, as a conditional's branch does.
  const beforeFallback = copyValueBindings(bindings);
  let fallbackBindings = copyValueBindings(bindings);
  markRegionControlFlow(inout fallbackBindings, "branch");
  const fallback = try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree, fallbackNode,
    payloadValue, inout fallbackBindings, inout evidence);
  try requireSettledExpressionType(module, tree, fallbackNode, fallback);
  const ahead = fallbackRunsAheadNode(tree, fallbackNode);
  if (ahead < tree.nodes.length) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.unsupportedLowering, "Z1000", module.path,
      "a `??` fallback with `try`, `await`, `task`, or a value-producing block is not executable in the native compiler yet; match on the left side instead",
      tree.nodes[ahead].line, tree.nodes[ahead].column, 1);
  }
  if (payload.byteLength > 0 && fallback.byteLength > 0) {
    const fallbackView = stringStartsWith(fallback, "view ");
    if (lent) {
      const fallbackValue = fallbackView ? fallback.copyBytes(5, fallback.byteLength) : copy fallback;
      try requireExpressionType(module, modules, moduleIndex, tree, fallbackNode, payloadValue, fallbackValue, bindings);
      if (tree.nodes[fallbackNode].kind != ExpressionKind.stringExpression) {
        // The result may be the fallback, so its owner is the result's too.
        const fallbackRoot = expressionStorageRootName(tree, fallbackNode);
        if (!fallbackView && fallbackRoot.byteLength == 0) {
          throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0206", module.path,
            "`??` lends a stored payload here, so its fallback must outlive the result: use a literal or a stored value",
            tree.nodes[fallbackNode].line, tree.nodes[fallbackNode].column, 1);
        }
        let fallbackOwner = storedViewOwnerForExpression(fallbackBindings, tree, fallbackNode);
        if (fallbackOwner.byteLength == 0) fallbackOwner = copy fallbackRoot;
        if (fallbackOwner.byteLength > 0) owner = appendIndependentViewOwner(owner, fallbackOwner);
      }
    } else {
      if (fallbackView && cleanup) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `\`??\` takes the payload its left side made, so its fallback must be an owned ${payloadValue} too, found ${fallback}`,
          tree.nodes[fallbackNode].line, tree.nodes[fallbackNode].column);
      }
      try requireExpressionType(module, modules, moduleIndex, tree, fallbackNode, payloadValue, fallback, bindings);
      try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, fallbackNode, payloadValue, false,
        inout fallbackBindings);
    }
  }
  mergeBindingFlowStates(inout bindings, beforeFallback, fallbackBindings);
  try requireSettledRegionProvenance(module, bindings, tree.nodes[index].line, tree.nodes[index].column);
  if (payload.byteLength == 0 || fallback.byteLength == 0) return "";
  let result = copy payloadValue;
  if (lent) result = `view ${payloadValue}`;
  recordExpressionResolution(modules, moduleIndex, tree, leftNode, left, inout evidence);
  recordExpressionResolution(modules, moduleIndex, tree, fallbackNode, fallback, inout evidence);
  recordExpressionResolution(modules, moduleIndex, tree, index, result, inout evidence);
  if (lent && owner.byteLength > 0) setExpressionViewOrigin(inout bindings, tree.nodes[index].offset, owner);
  return result;
}

function requireNonnullableMemberReceiver(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in tree: ExpressionTree, index: usize,
  in receiverType: String
): void throws ModuleResolveError {
  const canonical = transparentTypeName(modules, moduleIndex, receiverType);
  const nullable = nullableTargetType(canonical);
  if (nullable.byteLength > 0) throw resolutionError(
    ModuleResolveErrorKind.typeMismatch, module.path,
    `cannot access a member through nullable receiver "${receiverType}"; bind a snapshot and check it against null`,
    tree.nodes[index].line, tree.nodes[index].column
  );
  if (canonical == nativeObjCObjectTypeName) throw resolutionError(
    ModuleResolveErrorKind.unknownMember, module.path,
    "objc.Object has no known class members; narrow with instanceof before member access",
    tree.nodes[index].line, tree.nodes[index].column
  );
}

function optionalValueType(in typeName: String): String {
  if (typeName == "void") return "void";
  match (optionalReceiverPayloadType(typeName)) {
    some(_) => return typeName.copyBytes(0, typeName.byteLength);
    none => {}
  }
  return `Option<${typeName}>`;
}

// What `receiver?.member` gives: `inner` lifted to Option, kept flat when it
// is one already, while void stays void. `index` is the member read or the
// call after `?.`; lowering reads it as `inner`.
function liftOptionalAccess(
  in tree: ExpressionTree,
  index: usize,
  in inner: String,
  inout evidence: ModuleSemanticEvidence
): String {
  const offset = tree.nodes[index].offset;
  let recorded: usize = 0;
  while (recorded < evidence.optionalAccessTypes.length
    && evidence.optionalAccessTypes[recorded].offset != offset) {
    recorded = recorded + 1;
  }
  if (recorded < evidence.optionalAccessTypes.length) {
    evidence.optionalAccessTypes[recorded].typeName = copy inner;
  } else {
    evidence.optionalAccessTypes.push(ModuleOptionalAccessType({ offset, typeName: copy inner }));
  }
  return optionalValueType(inner);
}

// The type a member read gives, lifted when it is read through `?.`.
function memberAccessType(
  in tree: ExpressionTree,
  index: usize,
  in inner: String,
  inout evidence: ModuleSemanticEvidence
): String {
  if (!tree.nodes[index].optionalAccess) return copy inner;
  return liftOptionalAccess(tree, index, inner, inout evidence);
}

// Whether a view returned by a call through `?.` has storage to point into:
// the receiver is a binding or a place reached from one, or is itself an
// Option of a view. A value the receiver expression made is destroyed when
// the access ends.
function optionalCallViewHasOwner(
  in tree: ExpressionTree,
  receiver: usize,
  in evidence: ModuleSemanticEvidence
): boolean {
  const found = evidence.expressionResolutionIndices.get(tree.nodes[receiver].offset);
  let resolutionIndex = evidence.expressionResolutions.length;
  match (in found) {
    some(index) => resolutionIndex = index;
    none => {}
  }
  if (resolutionIndex < evidence.expressionResolutions.length) {
    match (optionalReceiverPayloadType(evidence.expressionResolutions[resolutionIndex].typeName)) {
      some(payload) => {
        if (stringStartsWith(payload, "view ")) return true;
      }
      none => {}
    }
  }
  let current = receiver;
  while (
    (tree.nodes[current].kind == ExpressionKind.memberExpression
      && !tree.nodes[current].optionalAccess
      && tree.nodes[current].children.length == 1)
    || (tree.nodes[current].kind == ExpressionKind.indexExpression
      && tree.nodes[current].children.length == 2)
  ) {
    current = tree.nodes[current].children[0];
  }
  return tree.nodes[current].kind == ExpressionKind.identifierExpression
    || tree.nodes[current].kind == ExpressionKind.argumentBindingExpression
    || tree.nodes[current].kind == ExpressionKind.argumentReferenceExpression;
}

function requireOptionalCallViewOwner(
  in module: ParsedModule,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in resultType: String,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let holdsView = stringStartsWith(resultType, "view ");
  match (optionalReceiverPayloadType(resultType)) {
    some(payload) => {
      if (stringStartsWith(payload, "view ")) holdsView = true;
    }
    none => {}
  }
  if (!holdsView) return;
  const receiver = tree.nodes[calleeIndex].children[0];
  if (optionalCallViewHasOwner(tree, receiver, evidence)) return;
  throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    "a view-returning optional method requires a named owner binding",
    tree.nodes[receiver].line,
    tree.nodes[receiver].column
  );
}

// A call through `?.`. An absent receiver is a successful none, so a method
// that throws keeps its error and lifts only what it returns.
function optionalCallType(
  in module: ParsedModule,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  match (pendingAsyncCallShape(typeName)) {
    some(_) => throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "an async method cannot be called through `?.` yet; match on the receiver and await the call in the `some` arm",
      tree.nodes[calleeIndex].line,
      tree.nodes[calleeIndex].column
    );
    none => {}
  }
  match (pendingThrowingCallShape(typeName)) {
    some(shape) => {
      try requireOptionalCallViewOwner(module, tree, calleeIndex, shape.successType, evidence);
      const lifted = liftOptionalAccess(tree, callIndex, shape.successType, inout evidence);
      return pendingThrowingCallType(lifted, shape.errorType);
    }
    none => {}
  }
  try requireOptionalCallViewOwner(module, tree, calleeIndex, typeName, evidence);
  return liftOptionalAccess(tree, callIndex, typeName, inout evidence);
}

function inferExpressionNodeTypeExpected(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in expectedType: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  if (expectedType.byteLength > 0 && isContextualNumericLiteral(tree, index)) {
    const target = transparentTypeName(modules, moduleIndex, expectedType);
    if (isNumericTypeName(target) || isActiveTypeParameter(bindings, target)) {
      // A dependent destination keeps the literal syntax and expected type in
      // semantic evidence. Its concrete range is checked at specialization.
      if (isNumericTypeName(target)) try requireNumericLiteralRange(module, tree, index, target);
      recordExpressionResolution(modules, moduleIndex, tree, index, target, inout evidence);
      return target;
    }
  }
  let expressionBindings = copyValueBindings(bindings);
  if (expectedType.byteLength > 0) {
    const bindingName = contextualExpectedBindingName(tree.nodes[index].offset);
    addValueBinding(inout expressionBindings, bindingName, expectedType);
  }
  const inferred = try inferExpressionNodeType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    index,
    inout expressionBindings,
    inout evidence
  );
  // Lowering builds a closure from its checked function type where the
  // expected type reaches it only as an emitted identity, such as the field
  // of a struct another module declares.
  if (
    expectedType.byteLength > 0
    && tree.nodes[index].kind == ExpressionKind.closureExpression
    && inferred.byteLength > 0
  ) recordExpressionResolution(modules, moduleIndex, tree, index, inferred, inout evidence);
  const viewOwner = expressionViewOrigin(
    expressionBindings,
    tree.nodes[index].offset
  );
  copyBindingFlowStates(inout bindings, expressionBindings);
  if (nativeObjectiveCStringConversionCopiesSource(
    modules, moduleIndex, expectedType, inferred
  )) markObjectiveCStringCopy(inout bindings, tree.nodes[index].offset);
  if (viewOwner.byteLength > 0) {
    setExpressionViewOrigin(
      inout bindings,
      tree.nodes[index].offset,
      viewOwner
    );
  }
  return inferred;
}

// What `value == null` compares. A variable that a check already proved can be
// checked again: in a loop, a call further down may take the proof back.
function typeBeforeNullCheck(
  in tree: ExpressionTree, index: usize, in held: String, in bindings: Array<NativeValueBinding>
): String {
  if (tree.nodes[index].kind != ExpressionKind.identifierExpression) return copy held;
  const name = identifierLookupName(tree.nodes[index].value);
  const declared = valueBindingDeclaredType(bindings, name);
  if (isNullableTypeName(declared)) return declared;
  return copy held;
}

// `out` and `inout` hand over the variable itself, so it must have the
// parameter's own type.
function requireVariableType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in mode: String,
  in expected: String,
  in held: String,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const bindingIndex = expressionCapabilityBindingIndex(tree, index);
  const name = identifierLookupName(tree.nodes[bindingIndex].value);
  const whole = projectedFieldCount(tree, index) == 0;
  const narrowedByClass = whole && valueBindingIsInstanceNarrowed(bindings, name);
  if (sharesVariableType(modules, moduleIndex, mode, expected, held)) {
    if (!narrowedByClass) return;
    const narrowed = sourceTypeDisplayName(modules, moduleIndex, held);
    const base = valueBindingNarrowedFrom(bindings, name);
    const baseName = sourceTypeDisplayName(modules, moduleIndex, base);
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${mode} parameter of type ${narrowed} needs a ${narrowed} binding, found ${baseName}; instanceof tells what "${name}" holds, not what it is`,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
  }
  let variable = copy held;
  if (whole) {
    // A check may have proved more than the variable's type says. The function
    // may store any value of that type again, so this ends what was proved.
    const declared = valueBindingDeclaredType(bindings, name);
    if (declared.byteLength > 0 && declared != held) {
      if (sharesVariableType(modules, moduleIndex, mode, expected, declared)) {
        if (valueBindingNarrowingIsCaptured(bindings, name)) {
          const proved = sourceTypeDisplayName(modules, moduleIndex, held);
          const own = sourceTypeDisplayName(modules, moduleIndex, declared);
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `${mode} parameter of type ${own} could change "${name}", which a closure borrows as ${proved}; use a move closure`,
            tree.nodes[index].line,
            tree.nodes[index].column
          );
        }
        endValueBindingNarrowing(inout bindings, name, tree.nodes[bindingIndex].offset);
        return;
      }
      variable = copy declared;
    }
  }
  const widening = traitValueWidening(modules, moduleIndex, expected, held, bindings);
  if (widening.byteLength == 0) {
    try requireExpressionType(module, modules, moduleIndex, tree, index, expected, held, bindings);
  }
  const wanted = sourceTypeDisplayName(modules, moduleIndex, expected);
  const found = sourceTypeDisplayName(modules, moduleIndex, variable);
  const kind = widening.byteLength > 0 ? "trait type" : "type";
  let stored = `any ${wanted}`;
  if (widening.byteLength > 0) stored = "a different implementor";
  else if (isNullableTypeName(expected)) stored = "null";
  throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `${mode} parameter of ${kind} ${wanted} needs a ${wanted} binding, found ${found}; the callee could store ${stored}`,
    tree.nodes[index].line,
    tree.nodes[index].column
  );
}

function containsOffset(in tree: ExpressionTree, index: usize, offset: usize): boolean {
  if (tree.nodes[index].offset == offset) return true;
  const children = copyIndices(tree.nodes[index].children);
  for (const child of children) {
    if (containsOffset(tree, child, offset)) return true;
  }
  return false;
}

// Narrows what the whole condition at `root` proves. A check doesn't count
// when a call after it in that condition may have stored another value, as in
// `value != null && refill(out value)`.
function narrowCondition(
  in tree: ExpressionTree,
  root: usize,
  conditionIsTrue: boolean,
  inout bindings: Array<NativeValueBinding>
): void {
  applyConditionNarrowing(tree, root, root, conditionIsTrue, inout bindings);
}

function checkIsStale(
  in tree: ExpressionTree, root: usize, check: usize, in name: String, in bindings: Array<NativeValueBinding>
): boolean {
  const ended = valueBindingNarrowingEndedAt(bindings, name);
  return ended > tree.nodes[check].offset && containsOffset(tree, root, ended);
}

function applyConditionNarrowing(
  in tree: ExpressionTree,
  root: usize,
  index: usize,
  conditionIsTrue: boolean,
  inout bindings: Array<NativeValueBinding>
): void {
  const node = view tree.nodes[index];
  const children = copyIndices(node.children);
  if (
    node.kind == ExpressionKind.unaryExpression
    && node.value == "!"
    && children.length == 1
  ) {
    applyConditionNarrowing(
      tree,
      root,
      children[0],
      !conditionIsTrue,
      inout bindings
    );
    return;
  }
  if (
    node.kind != ExpressionKind.binaryExpression
    || children.length != 2
  ) return;
  if (node.value == "&&" && conditionIsTrue) {
    applyConditionNarrowing(tree, root, children[0], true, inout bindings);
    applyConditionNarrowing(tree, root, children[1], true, inout bindings);
    return;
  }
  if (node.value == "||" && !conditionIsTrue) {
    applyConditionNarrowing(tree, root, children[0], false, inout bindings);
    applyConditionNarrowing(tree, root, children[1], false, inout bindings);
    return;
  }
  const left = children[0];
  const right = children[1];
  // Share the same boolean-path proof as null checks, including negated
  // early-return guards and the guaranteed side of short-circuit expressions.
  // The condition has already been type-checked; only named locals are refined.
  if (node.value == "instanceof") {
    if (conditionIsTrue && tree.nodes[left].kind == ExpressionKind.identifierExpression) {
      const target = typeExpressionName(tree, right);
      if (target.byteLength > 0) {
        const name = identifierLookupName(tree.nodes[left].value);
        if (!checkIsStale(tree, root, left, name, bindings)) narrowValueBindingToInstance(inout bindings, name, target);
      }
    }
    return;
  }
  if (node.value != "==" && node.value != "!=") return;
  let bindingNode = tree.nodes.length;
  if (
    tree.nodes[left].kind == ExpressionKind.identifierExpression
    && tree.nodes[right].kind == ExpressionKind.nullExpression
  ) bindingNode = left;
  else if (
    tree.nodes[right].kind == ExpressionKind.identifierExpression
    && tree.nodes[left].kind == ExpressionKind.nullExpression
  ) bindingNode = right;
  if (bindingNode >= tree.nodes.length) return;
  const provesNonNull = node.value == "!="
    ? conditionIsTrue
    : !conditionIsTrue;
  if (!provesNonNull) return;
  const bindingName = identifierLookupName(tree.nodes[bindingNode].value);
  const currentType = valueBindingType(bindings, bindingName);
  const target = nullableTargetType(currentType);
  if (target.byteLength > 0 && !checkIsStale(tree, root, bindingNode, bindingName, bindings)) {
    narrowValueBindingToNonNull(inout bindings, bindingName, target);
  }
}

function requireInstanceTypeArguments(
  in module: ParsedModule, in symbol: ModuleSymbol, in tree: ExpressionTree, targetIndex: usize
): void throws ModuleResolveError {
  const target = typeExpressionName(tree, targetIndex);
  const generic = match (in symbol.typeSignature) {
    some(signature) => signature.typeParameters.length > 0;
    none => false;
  };
  const spellsArguments = match (genericTypeShape(target)) {
    some(_) => true;
    none => false;
  };
  if (generic && !spellsArguments) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `instanceof needs the type arguments of ${target}, as in ${target}<...>`,
      tree.nodes[targetIndex].line, tree.nodes[targetIndex].column);
  }
}

// The C handle type of a value that may be null or borrowed, or "".
function heldHandleType(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): String {
  let held = transparentTypeName(modules, moduleIndex, typeName);
  const target = nullableTargetType(held);
  if (target.byteLength > 0) held = copy target;
  if (stringStartsWith(held, "view ")) {
    const viewed = held.copyBytes(5, held.byteLength);
    held = copy viewed;
  }
  return match (typeSymbolLocation(modules, moduleIndex, held)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => signature.foreignKind == "handle" ? copy held : "";
      none => "";
    }
    none => "";
  };
}

function isComInterface(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  if (typeName.byteLength == 0) return false;
  return match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => signature.foreignResourceRelease == comRelease;
      none => false;
    }
    none => false;
  };
}

// How C asks an object whether it is a `typeName`: a test, or an interface's id.
function handleTest(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): String {
  return match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => copy signature.foreignHandleTest;
      none => "";
    }
    none => "";
  };
}

// The constant that holds the id of the interface which a COM call was asked
// for. The object answers whether it has it, so only the id has to be known.
function askedInterfaceIdentity(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in functionName: String,
  in typeName: String
): String throws ModuleResolveError {
  const asked = heldHandleType(modules, moduleIndex, typeName);
  const name = sourceTypeDisplayName(modules, moduleIndex, typeName);
  if (!isComInterface(modules, moduleIndex, asked)) throw genericCallError(module, tree, calleeIndex,
    `"${functionName}" gives the COM interface that a call names, and ${name} is not one`);
  const identity = handleTest(modules, moduleIndex, asked);
  if (identity.byteLength == 0) throw genericCallError(module, tree, calleeIndex,
    `"${functionName}" cannot ask for a ${name}: the header has no IID for it`);
  return identity;
}

// `widget instanceof gtk.GtkButton` asks the object, so the type must extend
// what the value is known to be, and its declaration file must say how to ask.
function requireHandleInstanceTarget(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  targetIndex: usize,
  in held: String
): void throws ModuleResolveError {
  const line = tree.nodes[targetIndex].line;
  const column = tree.nodes[targetIndex].column;
  const heldDisplay = sourceTypeDisplayName(modules, moduleIndex, held);
  const name = typeExpressionName(tree, targetIndex);
  const target = name.byteLength > 0 ? heldHandleType(modules, moduleIndex, name) : "";
  if (target.byteLength > 0 && foreignHandleExtends(modules, moduleIndex, held, target)) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `every ${heldDisplay} is a ${name}; instanceof has nothing to check`, line, column);
  }
  // A COM object may have interfaces that don't extend each other.
  const interfaces = isComInterface(modules, moduleIndex, held) && isComInterface(modules, moduleIndex, target);
  if (target.byteLength == 0 || (!interfaces && !foreignHandleExtends(modules, moduleIndex, target, held))) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `instanceof expects a type that extends ${heldDisplay} on the right`, line, column);
  }
  const test = handleTest(modules, moduleIndex, target);
  if (test.byteLength == 0 && interfaces) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `nothing can ask an object whether it is a ${name}: the header has no IID for it`, line, column);
  }
  if (test.byteLength == 0) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `nothing can ask an object whether it is a ${name}: its declaration has no \`when\` test`, line, column);
  }
}

// An instance that only `instanceof` names still needs its type: lowering
// finds the instances a program uses among these records.
function recordInstanceTarget(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in tree: ExpressionTree, targetIndex: usize,
  inout evidence: ModuleSemanticEvidence
): void {
  const target = typeExpressionName(tree, targetIndex);
  const expanded = transparentTypeName(modules, moduleIndex, target);
  match (genericTypeShape(expanded)) {
    some(_) => recordExpressionResolution(modules, moduleIndex, tree, targetIndex, expanded, inout evidence);
    none => {}
  }
}

// `value instanceof T` on a Z trait value: the value is in storage, and `T` is
// a struct or class that lists the trait, type arguments included, so the
// check can be true.
function requireTraitInstanceTarget(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  valueIndex: usize,
  targetIndex: usize,
  in traitType: String
): void throws ModuleResolveError {
  const traitDisplay = sourceTypeDisplayName(modules, moduleIndex, traitType);
  const storageRoot = expressionStorageRootName(tree, valueIndex);
  if (storageRoot.byteLength == 0) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `instanceof needs a ${traitDisplay} value in storage; bind it to a name first`,
      tree.nodes[valueIndex].line, tree.nodes[valueIndex].column);
  }
  const line = tree.nodes[targetIndex].line;
  const column = tree.nodes[targetIndex].column;
  const target = typeExpressionName(tree, targetIndex);
  const expandedTarget = transparentTypeName(modules, moduleIndex, target);
  const location = match (typeSymbolLocation(modules, moduleIndex, expandedTarget)) {
    some(found) => found;
    none => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `instanceof on a ${traitDisplay} value expects a struct or class that implements ${traitDisplay}`, line, column);
  };
  const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind != ModuleSymbolKind.structSymbol && symbol.kind != ModuleSymbolKind.classSymbol) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `instanceof on a ${traitDisplay} value expects a struct or class that implements ${traitDisplay}`, line, column);
  }
  try requireInstanceTypeArguments(module, symbol, tree, targetIndex);
  const targetDisplay = sourceTypeDisplayName(modules, moduleIndex, target);
  const widening = implementorTraitWidening(modules, moduleIndex, traitType, target);
  if (widening == "affinity") {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `${targetDisplay} is bound to thread.main and ${traitDisplay} is not, so a ${traitDisplay} value is never one`,
      line, column);
  }
  if (widening != "widens") {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `${targetDisplay} does not implement ${traitDisplay}, so a ${traitDisplay} value is never one`, line, column);
  }
}

function recordInferredOutBinding(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in name: String,
  useOffset: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  let declaration = arena.nodes.length;
  let declarationOffset: usize = 0;
  let nodeIndex: usize = 0;
  while (nodeIndex < arena.nodes.length) {
    const node = view arena.nodes[nodeIndex];
    if (
      node.kind == StatementKind.variableStatement
      && node.name == name
      && node.nameOffset <= useOffset
      && (declaration == arena.nodes.length || node.nameOffset >= declarationOffset)
    ) {
      declaration = nodeIndex;
      declarationOffset = node.nameOffset;
    }
    nodeIndex = nodeIndex + 1;
  }
  if (declaration >= arena.nodes.length) return;
  for (const node of arena.nodes) {
    if (node.nameOffset != arena.nodes[declaration].nameOffset) continue;
    for (const resolution of evidence.bindingResolutions) {
      if (resolution.offset == node.nameOffset) return;
    }
    recordBindingResolution(modules, moduleIndex, node.nameOffset,
      node.nameLine, node.nameColumn, name, node.mutableBinding,
      typeName, inout evidence);
    return;
  }
}

function declaredCallableTypeParameterCount(
  in modules: Array<ResolvedModule>,
  targetModuleIndex: usize,
  targetSymbolIndex: usize,
  in callKind: String,
  in functionName: String,
  fallback: usize
): usize {
  if (
    callKind != "method"
    && callKind != "staticMethod"
  ) return fallback;
  if (
    targetModuleIndex >= modules.length
    || targetSymbolIndex >= modules[targetModuleIndex].symbols.length
  ) return fallback;
  const symbol = view modules[targetModuleIndex].symbols[targetSymbolIndex];
  match (in symbol.typeSignature) {
    some(owner) => {
      for (const method of owner.methods) {
        const target = `${symbol.name}.${overloadMethodName(method)}`;
        if (target == functionName) return method.signature.typeParameters.length;
      }
    }
    none => {}
  }
  return fallback;
}

// A standard-library call, checked as any call is; console arguments are
// then held to the values the native compiler formats.
function inferStandardCallType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  in receiverRoot: String,
  in receiverMode: String,
  in functionName: String,
  in signature: ModuleFunctionSignature,
  in initialSubstitutions: Array<NativeValueBinding>,
  targetModuleIndex: usize,
  targetSymbolIndex: usize,
  in callKind: String,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const result = try inferSignatureCallType(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, inout bindings, receiverRoot, receiverMode, functionName, signature, initialSubstitutions,
    targetModuleIndex, targetSymbolIndex, callKind, inout evidence);
  if (stringStartsWith(functionName, "console.")) {
    // The call's recorded parameter types are its arguments' own types.
    const found = evidence.callResolutionIndices.get(tree.nodes[callIndex].offset);
    const resolutionIndex: usize = match (in found) {
      some(foundIndex) => foundIndex;
      none => evidence.callResolutions.length;
    };
    if (resolutionIndex < evidence.callResolutions.length) {
      let argument: usize = 0;
      while (
        argument < argumentNodes.length
        && argument < evidence.callResolutions[resolutionIndex].parameterTypes.length
      ) {
        const parameterType = copy evidence.callResolutions[resolutionIndex].parameterTypes[argument];
        // A call that gives a view of a text leaves nothing to release.
        if (!callGivesTextView(tree, argumentNodes[argument], evidence)) {
          try requireNativeConsoleFormattable(module, modules, moduleIndex, tree, argumentNodes[argument], parameterType);
        }
        argument = argument + 1;
      }
    }
  }
  return result;
}

// A call or read through a namespace import names something its module
// exports to this one: a symbol of a Z module, or one of the calls the
// compiler provides for fs, process, embed, math, console, and io, which a
// read cannot take as a function value. `thread` and `scheduler` name only
// their own members.
function requireNamespaceMember(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in namespaceName: String,
  in memberName: String,
  read: boolean
): void throws ModuleResolveError {
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], namespaceName);
  if (symbolIndex >= modules[moduleIndex].symbols.length) return;
  const symbol = view modules[moduleIndex].symbols[symbolIndex];
  if (symbol.foreignHeader.byteLength > 0) return;
  if (importedStandardType(module, namespaceName, "std/thread", "thread")) {
    if (memberName == "spawn" || memberName == "drainMain" || memberName == "mainWakeDescriptor"
      || (read && memberName == "main")) return;
    throw genericCallError(module, tree, calleeIndex, `thread has no method "${memberName}"`);
  }
  if (importedStandardType(module, namespaceName, "std/async", "scheduler")) {
    if (memberName == "yield") return;
    throw genericCallError(module, tree, calleeIndex, `scheduler has no method "${memberName}"`);
  }
  if (symbol.kind == ModuleSymbolKind.namespaceSymbol) {
    match (in symbol.targetModule) {
      some(target) => {
        const memberIndex = moduleSymbolIndex(modules[target], memberName);
        // An overload set is visible when any of its members is.
        let candidate = memberIndex;
        if (memberIndex < modules[target].symbols.length && modules[target].symbols[memberIndex].overloaded) {
          candidate = 0;
        }
        let packageOnly = false;
        while (candidate < modules[target].symbols.length) {
          const member = view modules[target].symbols[candidate];
          if (member.name == memberName && symbolVisibleToModule(modules, target, moduleIndex, member)) return;
          if (member.name == memberName && member.packageVisible) packageOnly = true;
          if (!modules[target].symbols[memberIndex].overloaded) break;
          candidate = candidate + 1;
        }
        if (reexportSymbolIndex(modules[target], memberName) < modules[target].reexports.length) return;
        // Worded as a selective import of it is.
        if (packageOnly) throw codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "", module.path,
          `declaration ${memberName} is internal to its package`,
          tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column, memberName.byteLength);
        let error = codedModuleResolutionError(ModuleResolveErrorKind.missingExport, "Z0602", module.path,
          `module "${namespaceName}" has no export "${memberName}"`,
          tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column, memberName.byteLength);
        error.dependent = hasFailedName(modules[target].failedNames, memberName);
        throw error;
      }
      none => {}
    }
  }
  const header = namespaceHeader(module.program, namespaceName);
  let standardModule = "";
  if (header == "std/fs") standardModule = "fs";
  if (header == "std/process") standardModule = "process";
  if (header == "std/embed") standardModule = "embed";
  if (header == "std/math") standardModule = "math";
  if (header == "std/console") standardModule = "console";
  if (header == "std/io") standardModule = "io";
  if (standardModule.byteLength == 0) return;
  // The streams are not values: `io.stdout` is only a call's receiver.
  if (read && standardModule == "io" && (memberName == "stdin" || memberName == "stdout")) {
    const example = memberName == "stdin" ? "read(inout buffer)" : "write(bytes)";
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", module.path,
      `${namespaceName}.${memberName} can only be used to call its methods, as in ${namespaceName}.${memberName}.${example}`,
      tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column, memberName.byteLength);
  }
  // One f64 argument fits every name these modules have.
  match (nativeStandardCall(module.program, namespaceName, memberName, 1, "f64")) {
    some(call) => {
      if (!read) return;
      // embed.bytes takes a literal path, so no closure can call it.
      let help = "";
      if (standardModule != "embed") {
        let parameters = "message";
        if (standardModule != "console") {
          parameters = "";
          const count = call.signature.parameterTypes.length;
          let parameter: usize = 0;
          while (parameter < count) {
            if (parameter > 0) parameters = `${parameters}, `;
            parameters = count == 1 ? "value" : `${parameters}value${parameter + 1}`;
            parameter = parameter + 1;
          }
        }
        const attempted = call.signature.errorType.byteLength > 0 ? "try " : "";
        help = `call it in a closure, as in (${parameters}) => ${attempted}${namespaceName}.${memberName}(${parameters})`;
      }
      throw providedCallValueError(module, tree, calleeIndex, `${namespaceName}.${memberName}`, help);
    }
    none => throw genericCallError(module, tree, calleeIndex, `${standardModule} has no method "${memberName}"`);
  }
}

// `console.log` read without a call: the compiler provides it only as a call.
// `help` names a closure that calls it, or is empty when none can.
function providedCallValueError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in spelled: String,
  in help: String
): ModuleResolveError {
  let error = codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", module.path,
    `${spelled} is provided by the compiler and can't be used as a function value`,
    tree.nodes[index].line, tree.nodes[index].column, tree.nodes[index].value.byteLength);
  error.help = copy help;
  return error;
}

// A member read through a namespace import, or through `thread` or
// `scheduler`, that is not called: a value its module exports to this one,
// and never a call the compiler provides. `index` is the member; a local
// that shadows the namespace is read as itself.
function requireNamespaceValueRead(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  let receiver = tree.nodes[index].children[0];
  let memberName = identifierLookupName(tree.nodes[index].value);
  // `io.stdout.write`: a std/io stream's method.
  if (tree.nodes[receiver].kind == ExpressionKind.memberExpression && tree.nodes[receiver].children.length == 1) {
    const stream = identifierLookupName(tree.nodes[receiver].value);
    if (stream != "stdin" && stream != "stdout") return;
    receiver = tree.nodes[receiver].children[0];
    if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression) return;
    const streamNamespace = identifierLookupName(tree.nodes[receiver].value);
    if (!importedStandardNamespace(module, streamNamespace, "std/io")) return;
    memberName = `${stream}.${memberName}`;
  }
  if (tree.nodes[receiver].kind != ExpressionKind.identifierExpression) return;
  const namespaceName = identifierLookupName(tree.nodes[receiver].value);
  const shadowing = valueBindingType(bindings, namespaceName);
  if (shadowing.byteLength > 0) return;
  try requireNamespaceMember(module, modules, moduleIndex, tree, index, namespaceName, memberName, true);
  // These calls are checked where they are made, not by nativeStandardCall.
  const objcCall = (memberName == "adapt" || memberName == "bind" || memberName == "register"
      || memberName == "connect" || memberName == "pool" || memberName == "selector" || memberName == "action"
      || memberName == "optionalCall")
    && importedStandardNamespace(module, namespaceName, "std/objc");
  const threadCall = (memberName == "spawn" || memberName == "drainMain" || memberName == "mainWakeDescriptor")
    && importedStandardType(module, namespaceName, "std/thread", "thread");
  const schedulerCall = memberName == "yield" && importedStandardType(module, namespaceName, "std/async", "scheduler");
  if (objcCall || threadCall || schedulerCall) {
    throw providedCallValueError(module, tree, index, `${namespaceName}.${memberName}`, "");
  }
  // No value holds an executor: `thread.main` is named where it places work.
  if (memberName == "main" && importedStandardType(module, namespaceName, "std/thread", "thread")) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", module.path,
      `${namespaceName}.main is an executor and can only be named where it places work, as in scope.schedule(${namespaceName}.main, ...)`,
      tree.nodes[index].line, tree.nodes[index].column, memberName.byteLength);
  }
}

// What an operation on vectors works on: lowering chooses the operation from
// it, and most expressions don't record their type.
function recordVectorOperand(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  operand: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  const vector = operatorOperandType(modules, moduleIndex, typeName);
  if (!isVectorTypeName(vector)) return;
  recordValueResolutionAt(modules, moduleIndex, vectorOperandKey(tree, operand),
    tree.nodes[operand].line, tree.nodes[operand].column, vector, inout evidence);
}

function refuseVectorConstruction(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  callee: usize
): void throws ModuleResolveError {
  if (tree.nodes[callee].kind != ExpressionKind.identifierExpression) return;
  const vector = transparentTypeName(modules, moduleIndex, tree.nodes[callee].value);
  if (!isVectorTypeName(vector)) return;
  throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    `a vector is made with ${vector}.load(values, start), ${vector}.fill(value), or ${vector}.zero`,
    tree.nodes[callee].line, tree.nodes[callee].column);
}

// `Vector<f32, 4>.zero`, the one value a vector type has, or "" for a member
// of any other type.
function vectorZeroType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const receiver = tree.nodes[index].children[0];
  const authored = typeExpressionName(tree, receiver);
  const vector = transparentTypeName(modules, moduleIndex, authored);
  const element = vectorElementType(vector);
  if (element.byteLength == 0) return "";
  const memberName = identifierLookupName(tree.nodes[index].value);
  if (memberName == "zero" && element != "boolean") {
    recordVectorOperand(modules, moduleIndex, tree, receiver, vector, inout evidence);
    return vector;
  }
  const called = match (vectorStaticSignature(vector, memberName)) {
    some(_) => true;
    none => false;
  };
  if (called) throw providedCallValueError(module, tree, index, `${vector}.${memberName}`, "");
  throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
    `type ${vector} has no static member ${memberName}`, tree.nodes[index].line, tree.nodes[index].column);
}

// `Vector<f32, 4>.load(values, start)` and `Vector<f32, 4>.fill(value)`.
function inferVectorStaticCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  index: usize,
  in vector: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const methodName = identifierLookupName(tree.nodes[calleeIndex].value);
  match (vectorStaticSignature(vector, methodName)) {
    some(signature) => {
      const receiver = tree.nodes[calleeIndex].children[0];
      recordVectorOperand(modules, moduleIndex, tree, receiver, vector, inout evidence);
      const arguments = callArgumentNodes(tree.nodes[index].children);
      const substitutions = Array<NativeValueBinding>();
      const callType = try inferSignatureCallType(module, modules, moduleIndex, arena, tree, calleeIndex, index,
        arguments, inout bindings, "", "", `${vector}.${methodName}`, signature, substitutions, 0, 0, "value",
        inout evidence);
      return callType;
    }
    none => {}
  }
  throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
    `type ${vector} has no static method ${methodName}`,
    tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column);
}

// `mask.select(a, b)`: each item of `a` where the mask holds, of `b` where it
// does not. Both are the same type of vector, as long as the mask.
function inferVectorSelect(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in mask: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const node = view tree.nodes[index];
  const arguments = callArgumentNodes(node.children);
  if (arguments.length != 2) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    `select expects two vectors, received ${arguments.length} argument(s)`, node.line, node.column);
  let chosen = "";
  for (const argument of arguments) {
    const inferred = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, argument,
      inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, argument, inferred);
    const type = operatorOperandType(modules, moduleIndex, inferred);
    if (chosen.byteLength == 0 && vectorMaskType(type) == mask) {
      chosen = copy type;
      recordVectorOperand(modules, moduleIndex, tree, argument, type, inout evidence);
    } else if (type != chosen || chosen.byteLength == 0) {
      const wanted = chosen.byteLength > 0 ? copy chosen : `a vector as long as ${mask}`;
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `select expects ${wanted}, found ${type}`, tree.nodes[argument].line, tree.nodes[argument].column);
    }
  }
  return chosen;
}

// A static access on a type the compiler provides names one of the members
// checked before this, or nothing: `i32.foo`, `String.addressOf(5)`, and
// `Utf8Error.nope` are refused here. A user or foreign type answers for its own.
function requireBuiltinStaticMember(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  memberIndex: usize,
  in memberKind: String
): void throws ModuleResolveError {
  const receiverIndex = tree.nodes[memberIndex].children[0];
  const authoredType = typeExpressionName(tree, receiverIndex);
  const ownerType = transparentTypeName(modules, moduleIndex, authoredType);
  const base = identifierLookupName(ownerType);
  const symbolIndex = moduleSymbolIndex(modules[moduleIndex], base);
  if (symbolIndex < modules[moduleIndex].symbols.length) {
    const symbol = view modules[moduleIndex].symbols[symbolIndex];
    // Only std imports are checked here; a header import such as a C++
    // namespace answers for its own members.
    if (symbol.kind != ModuleSymbolKind.importedSymbol || !importsNameFromStandardModule(module, base)) return;
    match (in symbol.targetModule) {
      some(_) => return;
      none => {}
    }
    // A std value such as `scheduler` or `thread` answers for its own members.
    if (symbol.importedName.byteLength == 0 || isStandardValueExport(symbol.importedName)) return;
  } else if (!isIntrinsicTypeName(base)) {
    return;
  }
  // A variant may take its type from context, as `take(Option.none)` does.
  const memberName = identifierLookupName(tree.nodes[memberIndex].value);
  if (isKnownMatchVariant(modules, moduleIndex, ownerType, memberName)
    || (base == "Option" && (memberName == "some" || memberName == "none"))
    || (base == "Result" && (memberName == "success" || memberName == "failure"))) return;
  // Array's and Channel's statics belong to an element type: Array<T>.withCapacity.
  if (ownerType == base && (base == "Array" || base == "Channel")) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `${base} expects 1 type argument(s), received 0`,
      tree.nodes[receiverIndex].line, tree.nodes[receiverIndex].column);
  }
  throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
    `type ${authoredType} has no static ${memberKind} ${memberName}`,
    tree.nodes[memberIndex].line, tree.nodes[memberIndex].column);
}

// `io.stdin.read(...)`, `io.stdout.write(...)`, `io.stdout.flush()`: a call
// on one of std/io's streams, through a namespace no binding shadows.
function standardStreamCall(
  in module: ParsedModule,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in bindings: Array<NativeValueBinding>
): Option<NativeStandardCallShape> throws ModuleResolveError {
  const callee = view tree.nodes[calleeIndex];
  if (callee.kind != ExpressionKind.memberExpression || callee.children.length != 1) {
    return Option<NativeStandardCallShape>.none;
  }
  const stream = view tree.nodes[callee.children[0]];
  if (stream.kind != ExpressionKind.memberExpression || stream.children.length != 1) {
    return Option<NativeStandardCallShape>.none;
  }
  const namespace = view tree.nodes[stream.children[0]];
  if (namespace.kind != ExpressionKind.identifierExpression) return Option<NativeStandardCallShape>.none;
  const namespaceName = identifierLookupName(namespace.value);
  if (!importedStandardNamespace(module, namespaceName, "std/io")) return Option<NativeStandardCallShape>.none;
  const shadowingType = valueBindingType(bindings, namespaceName);
  if (shadowingType.byteLength > 0) return Option<NativeStandardCallShape>.none;
  if (stream.value != "stdin" && stream.value != "stdout") {
    throw genericCallError(module, tree, callee.children[0], `io has no stream "${stream.value}"`);
  }
  const shape = nativeStandardCall(module.program, namespaceName, `${stream.value}.${callee.value}`, 0, "");
  match (in shape) {
    some(_) => {}
    none => throw genericCallError(module, tree, calleeIndex, `io.${stream.value} has no method "${callee.value}"`);
  }
  return shape;
}

// The checked shape of a standard-library call. math.trunc and math.floor
// take their parameter type from their argument; console methods take any number of
// arguments, each borrowed for the call with its own type.
function standardCallShape(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in children: Array<usize>,
  in namespaceName: String,
  in memberName: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): Option<NativeStandardCallShape> throws ModuleResolveError {
  if (memberName == "bytes" && importedStandardNamespace(module, namespaceName, "std/embed")) {
    try requireEmbeddedFile(module.path, tree, calleeIndex, children);
  }
  let standardArgumentType = "";
  if (
    (memberName == "trunc" || memberName == "floor" || memberName == "toF32")
    && importedStandardNamespace(
      module,
      namespaceName,
      "std/math"
    )
  ) {
    const mathArguments = callArgumentNodes(children);
    if (mathArguments.length != 1) {
      throw genericCallError(
        module,
        tree,
        calleeIndex,
        `math.${memberName} expects 1 argument, received ${mathArguments.length}`
      );
    }
    standardArgumentType = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      mathArguments[0],
      inout bindings,
      inout evidence
    );
    if (memberName == "toF32" && standardArgumentType != "f64") throw genericCallError(
      module,
      tree,
      mathArguments[0],
      `math.toF32 requires f64, found ${standardArgumentType}`
    );
    if (
      standardArgumentType != "f32"
      && standardArgumentType != "f64"
    ) throw genericCallError(
      module,
      tree,
      mathArguments[0],
      `math.${memberName} requires f32 or f64, found ${standardArgumentType}`
    );
  }
  return nativeStandardCall(
    module.program,
    namespaceName,
    memberName,
    children.length - 1,
    standardArgumentType
  );
}

// `String.from(text)` copies C text into an owned String.
function inferStringFromCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in children: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const arguments = callArgumentNodes(children);
  if (arguments.length != 1) {
    throw genericCallError(module, tree, calleeIndex, `String.from expects 1 argument, received ${arguments.length}`);
  }
  const argumentType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, arguments[0],
    inout bindings, inout evidence);
  try requireSettledExpressionType(module, tree, arguments[0], argumentType);
  // A type is unknown ("") when its header has not been read.
  if (argumentType.byteLength > 0 && !typeIsNativeText(modules, moduleIndex, argumentType)) {
    let help = "";
    if (argumentType == "String" || argumentType == "view String") help = "; copy a String with `copy`";
    else if (isNullableTypeName(argumentType)) help = "; compare it with null first";
    throw genericCallError(module, tree, arguments[0], `String.from copies C text, a pointer to plain \`char\`, found "${argumentType}"${help}`);
  }
  return "String";
}

// `usize.addressOf(in handle)` borrows a stored, non-null native pointer for
// the read and gives its address; it never retains, consumes, or moves it.
function inferNativeHandleAddressCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in children: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const arguments = callArgumentNodes(children);
  if (arguments.length != 1) {
    throw genericCallError(module, tree, calleeIndex, `usize.addressOf expects 1 argument, received ${arguments.length}`);
  }
  let operand = arguments[0];
  // The read is one cast and no callee runs while the handle is lent, so an
  // explicit `in` asks no more of the operand than a bare one, even through a class.
  if (tree.nodes[operand].kind == ExpressionKind.argumentReferenceExpression && tree.nodes[operand].value == "in"
    && tree.nodes[operand].children.length == 1) {
    operand = tree.nodes[operand].children[0];
  }
  let handleType = storagePathTypeName(modules, moduleIndex, tree, operand, bindings);
  const stored = handleType.byteLength > 0;
  // Anything else is rejected below; its type only makes the message precise.
  if (!stored) handleType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, operand,
    inout bindings, inout evidence);
  let problem = handleType.byteLength > 0 ? nativeHandleAddressProblem(modules, moduleIndex, handleType) : "";
  if (problem.byteLength == 0 && !stored) {
    problem = "usize.addressOf borrows a stored handle; pass a binding or field that holds it, as `in handle`";
  }
  if (problem.byteLength > 0) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, problem,
      tree.nodes[operand].line, tree.nodes[operand].column);
  }
  if (stringStartsWith(handleType, "view ")) handleType = handleType.copyBytes(5, handleType.byteLength);
  const signature = nativeHandleAddressSignature(handleType);
  const checkedArguments = Array<usize>(operand);
  return try inferSignatureCallType(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    checkedArguments, inout bindings, "", "", "usize.addressOf", signature, Array<NativeValueBinding>(), 0, 0,
    "value", inout evidence);
}

function callGivesTextView(in tree: ExpressionTree, index: usize, in evidence: ModuleSemanticEvidence): boolean {
  if (tree.nodes[index].kind != ExpressionKind.callExpression) return false;
  if (evidence.valueCalls.has(tree.nodes[index].offset)) {
    const callee = tree.nodes[index].children[0];
    return tree.nodes[callee].kind == ExpressionKind.memberExpression && tree.nodes[callee].value == "viewBytes";
  }
  const found = evidence.callResolutionIndices.get(tree.nodes[index].offset);
  const resolution: usize = match (in found) {
    some(place) => place;
    none => evidence.callResolutions.length;
  };
  return resolution < evidence.callResolutions.length
    && evidence.callResolutions[resolution].returnType == "view String";
}

// The values the native compiler formats for console: numbers, booleans,
// and Strings, as Stage 0 prints them. Stage 0 also formats arrays,
// records, classes, enums, and Options; those are not native yet. An
// argument the resolver did not type is formatted as the String it was
// before console took other values.
function requireNativeConsoleFormattable(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  argument: usize,
  in argumentType: String
): void throws ModuleResolveError {
  if (argumentType.byteLength == 0 || stringStartsWith(argumentType, "__z_console_")) return;
  let valueType = copy argumentType;
  if (stringStartsWith(valueType, "view ")) valueType = valueType.copyBytes(5, valueType.byteLength);
  valueType = transparentTypeName(modules, moduleIndex, valueType);
  if (isNumericTypeName(valueType) || valueType == "boolean") return;
  if (valueType == "String") {
    // As in Stage 0, console borrows a String only from storage or a literal;
    // a temporary has cleanup and no storage for the borrow.
    const kind = tree.nodes[argument].kind;
    const root = expressionStorageRootName(tree, argument);
    if (
      kind == ExpressionKind.stringExpression
      || kind == ExpressionKind.templateExpression
      || root.byteLength > 0
      || expressionIsTemporaryMemberPath(tree, argument)
    ) return;
    throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      "Z0402",
      module.path,
      "console formatting of a cleanup-bearing temporary requires stored ownership",
      tree.nodes[argument].line,
      tree.nodes[argument].column,
      1
    );
  }
  // A struct, enum, class, or collection is written by a generated function
  // that reads it in place; one that owns storage has to be in storage.
  const formatVisiting = Array<String>();
  if (typeIsNativeFormattable(modules, moduleIndex, valueType, formatVisiting)) {
    const root = expressionStorageRootName(tree, argument);
    const cleanupVisiting = Array<String>();
    if (root.byteLength > 0 || expressionIsTemporaryMemberPath(tree, argument) || !typeHasCleanup(modules, moduleIndex, valueType, cleanupVisiting)) return;
    throw codedModuleResolutionError(
      ModuleResolveErrorKind.typeMismatch,
      "Z0402",
      module.path,
      "console formatting of a cleanup-bearing temporary requires stored ownership",
      tree.nodes[argument].line,
      tree.nodes[argument].column,
      1
    );
  }
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch,
    "Z1000",
    module.path,
    `console formatting of "${argumentType}" is not executable in the native compiler yet; numbers, booleans, Strings, and Z structs, enums, classes, Arrays, and Slices of them are supported`,
    tree.nodes[argument].line,
    tree.nodes[argument].column,
    1
  );
}

// The static type of an argument written as a storage path: a binding, its
// fields, and the elements of an Array, a Slice, or a fixed array. Empty when
// the path leaves those shapes.
function storagePathTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): String {
  const kind = tree.nodes[index].kind;
  if (
    kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.argumentBindingExpression
  ) {
    const name = identifierLookupName(tree.nodes[index].value);
    return valueBindingType(bindings, name);
  }
  if (tree.nodes[index].children.length == 0) return "";
  const objectIndex = tree.nodes[index].children[0];
  if (kind == ExpressionKind.argumentReferenceExpression) {
    return storagePathTypeName(modules, moduleIndex, tree, objectIndex, bindings);
  }
  if (kind != ExpressionKind.memberExpression && kind != ExpressionKind.indexExpression) return "";
  let owner = storagePathTypeName(modules, moduleIndex, tree, objectIndex, bindings);
  if (owner.byteLength == 0) return "";
  owner = transparentTypeName(modules, moduleIndex, owner);
  if (stringStartsWith(owner, "view ")) owner = owner.copyBytes(5, owner.byteLength);
  if (stringStartsWith(owner, "readonly ")) owner = owner.copyBytes(9, owner.byteLength);
  owner = transparentTypeName(modules, moduleIndex, owner);
  let collection = owner == "String";
  match (fixedArrayShape(owner)) {
    some(shape) => {
      if (kind == ExpressionKind.indexExpression) return copy shape.elementType;
      collection = true;
    }
    none => {}
  }
  match (genericTypeShape(owner)) {
    some(shape) => {
      if ((shape.base == "Array" || shape.base == "Slice") && shape.arguments.length == 1) {
        if (kind == ExpressionKind.indexExpression) return copy shape.arguments[0];
        collection = true;
      }
      if (shape.base == "Map" || shape.base == "Set") collection = true;
    }
    none => {}
  }
  if (kind == ExpressionKind.indexExpression) return "";
  const member = identifierLookupName(tree.nodes[index].value);
  if (collection) {
    if (member == "length" || member == "capacity" || member == "byteLength") return "usize";
    return "";
  }
  match (aggregateFieldShape(modules, moduleIndex, owner, member)) {
    some(field) => return copy field.typeName;
    none => {}
  }
  return "";
}

// Every name in the type is a scalar or a declared type. A type parameter
// not yet settled proves nothing about cleanup, so it is not a copy.
function typeNameIsSettled(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  const nullableTarget = nullableTargetType(typeName);
  if (nullableTarget.byteLength > 0) return typeNameIsSettled(modules, moduleIndex, nullableTarget);
  if (stringStartsWith(typeName, "readonly ")) {
    const target = typeName.copyBytes(9, typeName.byteLength);
    return typeNameIsSettled(modules, moduleIndex, target);
  }
  const transparent = transparentTypeName(modules, moduleIndex, typeName);
  if (transparent != typeName) return typeNameIsSettled(modules, moduleIndex, transparent);
  if (isPlainValueTypeName(typeName)) return true;
  match (fixedArrayShape(typeName)) {
    some(shape) => return typeNameIsSettled(modules, moduleIndex, shape.elementType);
    none => {}
  }
  match (genericTypeShape(typeName)) {
    some(shape) => {
      for (const argument of shape.arguments) {
        if (!typeNameIsSettled(modules, moduleIndex, argument)) return false;
      }
      if (shape.base == "Option" || shape.base == "Result") return true;
    }
    none => {}
  }
  return match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(_) => true;
    none => false;
  };
}

// Whether a by-value argument copies. The copy is complete before the callee
// runs, so the call takes no loan on its storage; a value that moves, shares
// ARC identity, or carries a view keeps its loan, as every borrow does.
function valueArgumentCopies(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  nodeIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in signature: ModuleFunctionSignature,
  in receiverSubstitutions: Array<NativeValueBinding>,
  parameterIndex: usize
): boolean {
  // A generic owner's parameters are settled by the receiver's type.
  let typeName = substituteGenericType(signature.parameterTypes[parameterIndex], receiverSubstitutions);
  for (const parameter of signature.typeParameters) {
    if (typeMentionsParameter(typeName, parameter)) {
      // The parameter's type is not settled yet: the argument's own is.
      typeName = storagePathTypeName(modules, moduleIndex, tree, nodeIndex, bindings);
      break;
    }
  }
  return typeIsCopiedOnUse(modules, moduleIndex, bindings, typeName);
}

// Whether using a value of this type, such as a number, makes a copy.
function typeIsCopiedOnUse(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in typeName: String
): boolean {
  if (typeName.byteLength == 0) return false;
  // A type parameter of the body being checked is settled per instance,
  // and each instance is checked again with its real type.
  if (typeMentionsActiveTypeParameter(bindings, typeName)) return true;
  const visiting = Array<String>();
  if (
    typeHasCleanup(modules, moduleIndex, typeName, visiting)
    || typeMovesOnOwnedUse(modules, moduleIndex, typeName)
    || typeContainsStoredView(modules, moduleIndex, typeName, visiting)
    || typeContainsForeignValueStorage(modules, moduleIndex, typeName, visiting)
  ) return false;
  return typeNameIsSettled(modules, moduleIndex, typeName);
}

// The name a call's diagnostics give its target: `add` for `Counter.add`.
function callTargetDisplayName(in functionName: String): String {
  let index = functionName.byteLength;
  while (index > 0) {
    if (functionName.byteAt(index - 1) == 46) return functionName.copyBytes(index, functionName.byteLength);
    index = index - 1;
  }
  return copy functionName;
}

// A call of a struct or class by name with one object literal: `Pair({ ... })`.
function aggregateTemporaryCall(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  nodeIndex: usize
): boolean {
  if (tree.nodes[nodeIndex].kind != ExpressionKind.callExpression) return false;
  if (tree.nodes[nodeIndex].children.length != 2) return false;
  const callee = tree.nodes[nodeIndex].children[0];
  const argument = tree.nodes[nodeIndex].children[1];
  if (tree.nodes[callee].kind != ExpressionKind.identifierExpression) return false;
  if (tree.nodes[argument].kind != ExpressionKind.objectExpression) return false;
  match (typeSymbolLocation(modules, moduleIndex, tree.nodes[callee].value)) {
    some(named) => {
      // A transparent alias constructs its target: `Alias({ ... })`.
      const location = transparentTypeLocation(modules, named);
      return modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.structSymbol
        || modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol;
    }
    none => {}
  }
  return false;
}

// An `in` argument of a Z-declared callable is storage the caller lends for
// the call: a named binding or a path into one, or a value the call holds
// for its duration, which is a string, a template, a `try` result, an
// `Array<T>(...)`, a closure, or a struct literal, named or bare. A
// cleanup-bearing literal is held in a hidden owner and destroyed after the call.
function requireStoredBorrowedArgument(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  nodeIndex: usize,
  in functionName: String
): void throws ModuleResolveError {
  const kind = tree.nodes[nodeIndex].kind;
  const root = expressionStorageRootName(tree, nodeIndex);
  if (
    root.byteLength > 0
    || expressionIsTemporaryMemberPath(tree, nodeIndex)
    || kind == ExpressionKind.closureExpression
    || kind == ExpressionKind.stringExpression
    || kind == ExpressionKind.templateExpression
    || kind == ExpressionKind.templateTextExpression
    || kind == ExpressionKind.tryExpression
    || kind == ExpressionKind.objectExpression
  ) return;
  if (kind == ExpressionKind.callExpression && tree.nodes[nodeIndex].children.length > 0) {
    const callee = tree.nodes[nodeIndex].children[0];
    if (tree.nodes[callee].kind == ExpressionKind.identifierExpression) {
      match (genericTypeShape(tree.nodes[callee].value)) {
        some(shape) => {
          if (shape.base == "Array") return;
        }
        none => {}
      }
    }
  }
  if (aggregateTemporaryCall(modules, moduleIndex, tree, nodeIndex)) return;
  const target = callTargetDisplayName(functionName);
  throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `borrowed argument to "${target}" must be stored or a struct literal`,
    tree.nodes[nodeIndex].line,
    tree.nodes[nodeIndex].column
  );
}

// An argument past a C variadic function's fixed parameters, as in Stage 0: a
// number, boolean, or cstring passed by value after C default promotion, or a
// String lent to the call as a cstring. An unannotated integer literal is i32.
function inferCVariadicArgumentType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  nodeIndex: usize,
  in functionName: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const access = expressionCapabilityAccess(tree, nodeIndex);
  if (access.byteLength > 0) throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `${access} is only valid for a classified imported C record-pointer parameter`,
    tree.nodes[nodeIndex].line,
    tree.nodes[nodeIndex].column
  );
  let expected = "";
  if (isContextualNumericLiteral(tree, nodeIndex)) {
    let literal = tree.nodes[nodeIndex].value.copyBytes(0, tree.nodes[nodeIndex].value.byteLength);
    if (tree.nodes[nodeIndex].kind == ExpressionKind.unaryExpression) {
      const operand = tree.nodes[nodeIndex].children[0];
      literal = `${literal}${tree.nodes[operand].value}`;
    }
    let floating = false;
    let byte: usize = 0;
    while (byte < literal.byteLength) {
      const code = literal.byteAt(byte);
      if (code == 46 || code == 101 || code == 69) floating = true;
      byte = byte + 1;
    }
    if (floating) expected = "f64";
    else if (!integerLiteralFits(literal, "i32")) throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `variadic integer literal ${literal} does not fit default i32; bind it to an explicit integer type first`,
      tree.nodes[nodeIndex].line,
      tree.nodes[nodeIndex].column
    );
    else expected = "i32";
  }
  const argumentType = try inferExpressionNodeTypeExpected(
    module, modules, moduleIndex, arena, tree, nodeIndex, expected,
    inout bindings, inout evidence
  );
  const actual = transparentTypeName(modules, moduleIndex, argumentType);
  const foreignNumeric = verifiedForeignNumericUnderlyingType(modules, moduleIndex, actual);
  if (
    isNumericTypeName(actual)
    || actual == "boolean"
    || actual == "cstring"
    || actual == "String"
    || foreignNumeric.byteLength > 0
  ) return argumentType;
  throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `unsupported variadic argument type ${argumentType} for C function "${functionName}"`,
    tree.nodes[nodeIndex].line,
    tree.nodes[nodeIndex].column
  );
}

// A class captured by thread.spawn crosses only as deeply readonly shared
// identity, as in Stage 0 (Z0704), which names the first reason it cannot.
// Only those named reasons reject here; Stage 0 also accepts some identities
// this check cannot classify (mutex-guarded state), and native lowering
// decides those. Main-isolated identity crosses opaquely (below).
function requireThreadSpawnClassCapture(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  closureIndex: usize,
  in capture: String,
  in captureType: String
): void throws ModuleResolveError {
  const actual = transparentTypeName(modules, moduleIndex, captureType);
  const location = match (typeSymbolLocation(modules, moduleIndex, actual)) {
    some(found) => found;
    none => return;
  };
  const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
  if (symbol.kind != ModuleSymbolKind.classSymbol || symbol.foreignHeader.byteLength > 0) return;
  match (in symbol.typeSignature) {
    some(signature) => {
      if (
        signature.executorAffinity.byteLength > 0
        || typeHasMainExecutorLifecycle(modules, moduleIndex, actual)
      ) return;
      if (typeIsThreadShareable(modules, moduleIndex, actual)) return;
      let reason = "";
      if (signature.customDeinit && !signature.deinitThreadAny) {
        reason = `: ${captureType} has a custom deinit whose thread affinity is unknown`;
      } else {
        for (const method of signature.methods) {
          if (reason.byteLength == 0 && !method.staticMethod && method.receiverMode == "inout") {
            reason = `: ${captureType} exposes mutable method "${method.name}"`;
          }
        }
        for (const field of signature.fields) {
          if (reason.byteLength == 0 && !field.readonlyField) {
            reason = `: ${captureType} has mutable field "${field.name}"`;
          }
        }
        // A main-isolated callable field gave the class main lifecycle above.
        for (const field of signature.fields) {
          if (reason.byteLength > 0) continue;
          match (nativeFunctionSignature(field.typeName)) {
            some(callable) => {
              if (callable.threadContract.byteLength == 0) {
                reason = `: ${captureType}.${field.name} contains an executor-local function value`;
              }
            }
            none => {}
          }
        }
      }
      if (reason.byteLength == 0) return;
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `capture "${capture}" of type ${captureType} cannot cross a native thread boundary${reason}`,
        tree.nodes[closureIndex].line, tree.nodes[closureIndex].column, 1
      );
    }
    none => {}
  }
}

// A main-isolated class captured by thread.spawn crosses opaquely, as in
// Stage 0 (Z0704): the worker may use it only inside a call placed on
// thread.main, `await on thread.main f(...)` or the awaited hop `await f(...)`
// (`hops`), so it never reaches, copies, returns, or keeps the reference.
// Natively, it may also read the class's `@thread(any)` fields and call its
// `@thread(any)` methods directly, which reach no main-only state.
// A `@thread(main)` function value crosses the same way.
function requireOpaqueThreadSpawnCapture(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  closureIndex: usize,
  in capture: String,
  in captureType: String,
  in hops: Array<usize>
): void throws ModuleResolveError {
  const actual = transparentTypeName(modules, moduleIndex, captureType);
  let isolated = match (nativeFunctionSignature(actual)) {
    some(signature) => signature.threadContract == "thread.main";
    none => false;
  };
  let openMembers = Array<String>();
  if (!isolated) {
    const location = match (typeSymbolLocation(modules, moduleIndex, actual)) {
      some(found) => found;
      none => return;
    };
    const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
    if (symbol.kind != ModuleSymbolKind.classSymbol || symbol.foreignHeader.byteLength > 0) return;
    isolated = match (in symbol.typeSignature) {
      some(signature) => {
        for (const field of signature.fields) {
          if (field.executorAffinity == "thread.any") openMembers.push(copy field.name);
        }
        for (const method of signature.methods) {
          if (method.signature.threadContract != "thread.any" || method.staticMethod) continue;
          // A type bound to the main thread checks the overload a call chooses;
          // one bound only through a field leaves each of them to the name.
          let open = true;
          for (const other of signature.methods) {
            if (signature.executorAffinity.byteLength == 0 && other.name == method.name && !other.staticMethod
              && other.signature.threadContract != "thread.any") open = false;
          }
          if (open) openMembers.push(copy method.name);
        }
        select signature.executorAffinity.byteLength > 0;
      }
      none => false;
    };
    if (!isolated && !typeHasMainExecutorLifecycle(modules, moduleIndex, actual)) return;
  }
  // A class that is not itself isolated keeps members a worker may reach.
  const memberRoots = !isolated;
  let line: usize = 0;
  let column: usize = 0;
  let escapes = false;
  for (const child of tree.nodes[closureIndex].children) {
    if (!escapes && tree.nodes[child].kind != ExpressionKind.closureParameterExpression) {
      escapes = opaqueCaptureEscapes(arena, tree, child, capture, false, false, memberRoots, openMembers, hops,
        inout line, inout column);
    }
  }
  if (!escapes) {
    escapes = opaqueCaptureStatementsEscape(arena, tree.nodes[closureIndex].statements, capture, false, false, memberRoots,
      openMembers, hops, inout line, inout column);
  }
  if (!escapes) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `main-isolated capture "${capture}" is only opaque while crossing a native thread boundary`,
    line, column, capture.byteLength
  );
}

// Whether the worker uses `name` at `index` outside a call placed on
// thread.main, locating the first such use. A nested closure can outlive the
// worker, so nothing inside one is placed (`nested`), not even its own hops,
// and nothing there reaches a member (`openMembers`) through it either.
function opaqueCaptureEscapes(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in name: String,
  placed: boolean,
  nested: boolean,
  memberRoots: boolean,
  in openMembers: Array<String>,
  in hops: Array<usize>,
  inout line: usize,
  inout column: usize
): boolean {
  const node = view tree.nodes[index];
  if ((node.kind == ExpressionKind.identifierExpression || node.kind == ExpressionKind.argumentBindingExpression)
    && identifierLookupName(node.value) == name) {
    if (placed) return false;
    line = node.line;
    column = node.column;
    return true;
  }
  if (node.kind == ExpressionKind.memberExpression && node.children.length == 1
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression
    && identifierLookupName(tree.nodes[node.children[0]].value) == name) {
    if (memberRoots) return false;
    if (!nested) {
      for (const member of openMembers) {
        if (member == node.value) return false;
      }
    }
  }
  let nestedPlaced = placed || (!nested && node.kind == ExpressionKind.executorPlacementExpression);
  if (!nested && (node.kind == ExpressionKind.awaitExpression || node.kind == ExpressionKind.spawnExpression)) {
    let hopped = false;
    for (const hop of hops) {
      if (hop == node.offset) hopped = true;
    }
    // An awaited hop's callee runs on thread.main. Its arguments are
    // evaluated before it hops: one that is the capture itself passes it
    // across, and any other use of it is the worker's.
    if (hopped && node.children.length == 1 && tree.nodes[node.children[0]].kind == ExpressionKind.callExpression) {
      const call = view tree.nodes[node.children[0]];
      let argument: usize = 0;
      while (argument < call.children.length) {
        let passed = call.children[argument];
        if (tree.nodes[passed].kind == ExpressionKind.argumentReferenceExpression
          && tree.nodes[passed].children.length == 1) passed = tree.nodes[passed].children[0];
        const kind = tree.nodes[passed].kind;
        const crosses = argument == 0 || ((kind == ExpressionKind.identifierExpression
          || kind == ExpressionKind.argumentBindingExpression) && identifierLookupName(tree.nodes[passed].value) == name);
        if (opaqueCaptureEscapes(arena, tree, call.children[argument], name, placed || crosses, nested, memberRoots,
          openMembers, hops, inout line, inout column)) return true;
        argument = argument + 1;
      }
      return false;
    }
    if (hopped) nestedPlaced = true;
  }
  let nestedRoots = memberRoots;
  let inClosure = nested;
  if (node.kind == ExpressionKind.closureExpression) {
    nestedPlaced = false;
    nestedRoots = false;
    inClosure = true;
  }
  for (const child of node.children) {
    if (opaqueCaptureEscapes(arena, tree, child, name, nestedPlaced, inClosure, nestedRoots, openMembers, hops,
      inout line, inout column)) {
      return true;
    }
  }
  return opaqueCaptureStatementsEscape(arena, node.statements, name, nestedPlaced, inClosure, nestedRoots, openMembers,
    hops, inout line, inout column);
}

function opaqueCaptureStatementsEscape(
  in arena: StatementArena,
  in statements: Array<usize>,
  in name: String,
  placed: boolean,
  nested: boolean,
  memberRoots: boolean,
  in openMembers: Array<String>,
  in hops: Array<usize>,
  inout line: usize,
  inout column: usize
): boolean {
  for (const statement of statements) {
    match (in arena.nodes[statement].expression) {
      some(syntax) => match (in syntax.tree) {
        some(owned) => {
          if (opaqueCaptureEscapes(arena, owned, owned.root, name, placed, nested, memberRoots, openMembers, hops,
            inout line, inout column)) return true;
        }
        none => {}
      }
      none => {}
    }
    match (in arena.nodes[statement].secondExpression) {
      some(syntax) => match (in syntax.tree) {
        some(owned) => {
          if (opaqueCaptureEscapes(arena, owned, owned.root, name, placed, nested, memberRoots, openMembers, hops,
            inout line, inout column)) return true;
        }
        none => {}
      }
      none => {}
    }
    if (opaqueCaptureStatementsEscape(arena, arena.nodes[statement].children, name, placed, nested, memberRoots,
      openMembers, hops, inout line, inout column)) return true;
  }
  return false;
}

// Moves the position to this tree's use of `name` when it is the earliest
// seen (offset zero means none yet), and queues the statements its
// expressions own.
function earliestNameUse(
  in tree: ExpressionTree,
  in name: String,
  inout pending: Array<usize>,
  inout offset: usize,
  inout line: usize,
  inout column: usize
): void {
  for (const node of tree.nodes) {
    for (const owned of node.statements) {
      pending.push(owned);
    }
    if (node.kind == ExpressionKind.identifierExpression && node.value == name
      && (offset == 0 || node.offset < offset)) {
      offset = node.offset;
      line = node.line;
      column = node.column;
    }
  }
}

// A value captured by thread.spawn moves to the worker, so it must be
// transferable, as in Stage 0 (Z0704): no custom deinit of unknown thread
// affinity and no unshareable class identity in its storage. A captured class
// reports its own reasons above, and a `@thread(main)` function value crosses
// opaquely (requireOpaqueThreadSpawnCapture). Only what this can name rejects
// here: a type it cannot classify (a foreign type, a standard handle under any
// import name) is left to native lowering.
function requireThreadSpawnValueCapture(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  closureIndex: usize,
  in capture: String,
  in captureType: String
): void throws ModuleResolveError {
  let actual = transparentTypeName(modules, moduleIndex, captureType);
  match (nativeFunctionSignature(actual)) {
    some(signature) => { if (signature.threadContract == "thread.main") return; }
    none => {}
  }
  const nullableTarget = nullableTargetType(actual);
  if (nullableTarget.byteLength > 0) actual = transparentTypeName(modules, moduleIndex, nullableTarget);
  match (typeSymbolLocation(modules, moduleIndex, actual)) {
    some(location) => {
      if (modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol) return;
    }
    none => {}
  }
  const visiting = Array<String>();
  if (!typeHoldsThreadBoundStorage(modules, moduleIndex, actual, visiting)) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `capture "${capture}" of type ${captureType} cannot cross a native thread boundary yet`,
    tree.nodes[closureIndex].line, tree.nodes[closureIndex].column, 1
  );
}

// The worker's declared result returns to the owner thread, so it must be
// transferable, as in Stage 0.
function requireThreadSpawnResult(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  closureIndex: usize
): void throws ModuleResolveError {
  if (tree.nodes[closureIndex].labels.length == 0) return;
  const resultType = view tree.nodes[closureIndex].labels[0];
  if (resultType.byteLength == 0 || resultType == "void") return;
  if (typeIsThreadTransferable(modules, moduleIndex, resultType)) return;
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `thread.spawn result type "${resultType}" cannot cross a native thread boundary yet`,
    tree.nodes[closureIndex].line, tree.nodes[closureIndex].column, 1
  );
}

// objc.connect(control, action): the action is a synchronous `() => void`,
// as in Stage 0, so a block closure's body is checked against that context.
function inferObjCConnectArguments(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in children: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const connectArguments = callArgumentNodes(children);
  const labels = view tree.nodes[callIndex].labels;
  if (connectArguments.length == 3 || (labels.length > 2 && labels[2] == "validate")) {
    try inferObjCMenuConnectArguments(
      module, modules, moduleIndex, arena, tree, callIndex, connectArguments,
      inout bindings, inout evidence
    );
    return;
  }
  if (
    connectArguments.length != 2
    || tree.nodes[connectArguments[1]].kind != ExpressionKind.closureExpression
  ) {
    try inferUnclassifiedCallArguments(
      module, modules, moduleIndex, arena, tree, children,
      inout bindings, inout evidence
    );
    return;
  }
  const controlType = try inferExpressionNodeType(
    module, modules, moduleIndex, arena, tree, connectArguments[0],
    inout bindings, inout evidence
  );
  try requireSettledExpressionType(module, tree, connectArguments[0], controlType);
  const operationType = try inferExpressionNodeTypeExpected(
    module, modules, moduleIndex, arena, tree, connectArguments[1], "() => void",
    inout bindings, inout evidence
  );
  let recordedOperationType = copy operationType;
  if (recordedOperationType.byteLength == 0) recordedOperationType = "() => void";
  recordExpressionResolution(
    modules, moduleIndex, tree, connectArguments[1], recordedOperationType,
    inout evidence
  );
}

function objcMenuItemType(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String
): boolean {
  const name = transparentTypeName(modules, moduleIndex, typeName);
  match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => return signature.foreignKind == "objcInterface" && signature.foreignNativeName == "NSMenuItem";
      none => return false;
    }
    none => return false;
  }
}

// objc.connect(item, move () => {...}, validate: move (item) => boolean): the
// generated target also answers validateMenuItem: (NSMenuItemValidation) by
// calling the validate closure, which borrows the item being validated.
function inferObjCMenuConnectArguments(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in connectArguments: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const labels = view tree.nodes[callIndex].labels;
  if (connectArguments.length != 3 || labels.length != 3 || labels[0].byteLength > 0
    || labels[1].byteLength > 0 || labels[2] != "validate") {
    throw genericCallError(module, tree, callIndex,
      "objc.connect expects a control, an action closure, and an optional `validate:` closure");
  }
  if (tree.nodes[connectArguments[1]].kind != ExpressionKind.closureExpression
    || tree.nodes[connectArguments[2]].kind != ExpressionKind.closureExpression) {
    throw genericCallError(module, tree, callIndex,
      "objc.connect with `validate:` expects owned closure literals for the action and the validation");
  }
  const controlType = try inferExpressionNodeType(
    module, modules, moduleIndex, arena, tree, connectArguments[0],
    inout bindings, inout evidence
  );
  try requireSettledExpressionType(module, tree, connectArguments[0], controlType);
  if (!objcMenuItemType(modules, moduleIndex, controlType)) {
    throw genericCallError(module, tree, connectArguments[0],
      `objc.connect \`validate:\` answers validateMenuItem: and requires an NSMenuItem control, found ${controlType}`);
  }
  const operationType = try inferExpressionNodeTypeExpected(
    module, modules, moduleIndex, arena, tree, connectArguments[1], "() => void",
    inout bindings, inout evidence
  );
  let recordedOperationType = copy operationType;
  if (recordedOperationType.byteLength == 0) recordedOperationType = "() => void";
  recordExpressionResolution(
    modules, moduleIndex, tree, connectArguments[1], recordedOperationType,
    inout evidence
  );
  const expected = `(in item: ${controlType}) => boolean`;
  const validateType = try inferExpressionNodeTypeExpected(
    module, modules, moduleIndex, arena, tree, connectArguments[2], expected,
    inout bindings, inout evidence
  );
  const matches = match (nativeFunctionSignature(validateType)) {
    some(signature) => !signature.asynchronous && signature.errorType.byteLength == 0
      && signature.returnType == "boolean" && signature.parameterTypes.length == 1
      && signature.parameterModes[0] == "in"
      && equivalentTypes(modules, moduleIndex, signature.parameterTypes[0], controlType);
    none => false;
  };
  if (!matches) throw genericCallError(module, tree, connectArguments[2],
    `objc.connect \`validate:\` expects ${expected}, found ${validateType}`);
  recordExpressionResolution(
    modules, moduleIndex, tree, connectArguments[2], validateType, inout evidence
  );
}

// The `in` arguments of a call through a function value, once they have types.
function requireStoredBorrowedArguments(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  in argumentNodes: Array<usize>,
  in signature: ModuleFunctionSignature,
  in functionName: String,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < argumentNodes.length && index < signature.parameterModes.length) {
    if (signature.parameterModes[index] == "in" && !callGivesTextView(tree, argumentNodes[index], evidence)) {
      try requireStoredBorrowedArgument(module, modules, moduleIndex, tree, argumentNodes[index],
        functionName);
    }
    index = index + 1;
  }
}

// A value of a scalar, String, declared aggregate or enum, or standard
// collection type, which no call can target.
function localValueIsNotCallable(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  if (isPlainValueTypeName(typeName) || typeName == "String") return true;
  match (genericTypeShape(typeName)) {
    some(shape) => {
      if (
        shape.base == "Array" || shape.base == "Map" || shape.base == "Set"
        || shape.base == "Option" || shape.base == "Result"
      ) return true;
    }
    none => {}
  }
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      const kind = modules[location.moduleIndex].symbols[location.symbolIndex].kind;
      return kind == ModuleSymbolKind.structSymbol
        || kind == ModuleSymbolKind.classSymbol
        || kind == ModuleSymbolKind.enumSymbol;
    }
    none => {}
  }
  return false;
}

// The member named neither a checked function nor a type. A leaf shared by
// several C++ namespaces gets Stage 0's ambiguity diagnostic instead.
function missingForeignMember(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  namespaceIndex: usize,
  in path: String,
  in memberName: String,
  line: usize,
  column: usize
): ModuleResolveError {
  const header = view modules[moduleIndex].symbols[namespaceIndex].foreignHeader;
  if (headerTypeIsAmbiguous(modules, moduleIndex, header, path, memberName)) return resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `native type "${memberName}" is ambiguous across C++ namespaces`,
    line,
    column
  );
  const relative = path.copyBytes(namespaceRootLength(path), path.byteLength);
  const name = relative.byteLength > 0 ? `${relative}.${memberName}` : memberName.copyBytes(0, memberName.byteLength);
  return resolutionError(
    ModuleResolveErrorKind.missingExport,
    module.path,
    `native contract for "${header}" has no checked function "${name}"`,
    line,
    column
  );
}

// `cpp.zcpp` -> 4, the offset just past the import binding and its dot.
function namespaceRootLength(in path: String): usize {
  let index: usize = 0;
  while (index < path.byteLength) {
    if (path.byteAt(index) == 46) return index + 1;
    index = index + 1;
  }
  return path.byteLength;
}

// Stage 0: an uninitialized Z local does not run a non-trivial C++ constructor.
function requireInitializedNativeStorage(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize
): void throws ModuleResolveError {
  match (in arena.nodes[index].typeAnnotation) {
    some(type) => {
      if (!typeContainsMoveOnlyNative(modules, moduleIndex, type.name, 0)) return;
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch, "Z0240", module.path,
        "move-only native values must be initialized when their storage is declared",
        type.line, type.column, 1
      );
    }
    none => {}
  }
}

function recordCxxMethodCall(
  in tree: ExpressionTree,
  callIndex: usize,
  in method: NativeMethodCallShape,
  inout evidence: ModuleSemanticEvidence
): void {
  let resolution: usize = 0;
  while (resolution < evidence.callResolutions.length) {
    if (evidence.callResolutions[resolution].offset == tree.nodes[callIndex].offset) {
      evidence.callResolutions[resolution].cppMethodName = copy method.cppNativeName;
      evidence.callResolutions[resolution].cppArgumentTypes = copy method.cppArgumentTypes;
    }
    resolution = resolution + 1;
  }
}

// A COM method is a header call whose first argument is the object: lowering
// moves the receiver there (passReceiver).
function recordComMethodCall(
  in tree: ExpressionTree,
  callIndex: usize,
  in receiverType: String,
  in header: String,
  inout evidence: ModuleSemanticEvidence
): void {
  const node = view tree.nodes[callIndex];
  let resolution: usize = 0;
  while (resolution < evidence.callResolutions.length) {
    if (evidence.callResolutions[resolution].offset == node.offset
      && evidence.callResolutions[resolution].kind == "method") {
      let modes = Array<String>("inValue");
      let types = Array<String>(copy receiverType);
      let index: usize = 0;
      while (index < evidence.callResolutions[resolution].parameterTypes.length) {
        const type = copy evidence.callResolutions[resolution].parameterTypes[index];
        const mode = copy evidence.callResolutions[resolution].parameterModes[index];
        const identity = index < evidence.callResolutions[resolution].comCall.arguments.length
          && evidence.callResolutions[resolution].comCall.arguments[index] == "identity";
        // C takes an object as the pointer it is, and an id by its address.
        modes.push(mode == "in" && type != "cstring" && !identity ? "inValue" : mode);
        types.push(type);
        index = index + 1;
      }
      evidence.callResolutions[resolution].kind = "foreign";
      evidence.callResolutions[resolution].parameterModes = modes;
      evidence.callResolutions[resolution].parameterTypes = types;
      evidence.callResolutions[resolution].foreignHeader = copy header;
    }
    resolution = resolution + 1;
  }
  for (const recorded of evidence.defaultArguments) {
    if (recorded.endOffset == node.endOffset) return;
  }
  evidence.defaultArguments.push(ModuleDefaultArguments({
    endOffset: node.endOffset,
    helpers: Array<String>(),
    types: Array<String>(),
    passesReceiver: true,
  }));
}

// Whether lowering has moved this call's receiver to its arguments.
function receiverIsPassed(in tree: ExpressionTree, index: usize): boolean {
  if (tree.nodes[index].kind != ExpressionKind.callExpression || tree.nodes[index].children.length < 2) return false;
  const callee = tree.nodes[index].children[0];
  return tree.nodes[callee].kind == ExpressionKind.memberExpression && tree.nodes[callee].children.length == 0;
}

// The call as it was written, for a generic body that is checked again.
function withReceiverAsWritten(in tree: ExpressionTree, index: usize): ExpressionTree {
  let written = copy tree;
  const callee = written.nodes[index].children[0];
  written.nodes[callee].children.push(written.nodes[index].children[1]);
  let children = Array<usize>(callee);
  let child: usize = 2;
  while (child < tree.nodes[index].children.length) {
    children.push(tree.nodes[index].children[child]);
    child = child + 1;
  }
  let labels = Array<String>();
  child = 1;
  while (child < tree.nodes[index].labels.length) {
    labels.push(copy tree.nodes[index].labels[child]);
    child = child + 1;
  }
  written.nodes[index].children = children;
  written.nodes[index].labels = labels;
  return written;
}

function isCxxValueTypeCallee(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize
): boolean {
  const typeName = typeExpressionName(tree, calleeIndex);
  if (typeName.byteLength == 0) return false;
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => return signature.foreignKind == "value"
          || signature.foreignKind == "moveValue";
        none => return false;
      }
    }
    none => return false;
  }
}

// `T(args)` for a C++ value type calls one of its constructors directly, as
// Stage 0's checkForeignCxxConstructorCall.
function inferCxxConstructorCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const typeName = typeExpressionName(tree, calleeIndex);
  const constructorIndex = moduleSymbolIndex(modules[moduleIndex], `${typeName}.__z_cpp_constructor`);
  if (constructorIndex >= modules[moduleIndex].symbols.length) {
    const location = match (typeSymbolLocation(modules, moduleIndex, typeName)) {
      some(found) => found;
      none => ModuleSymbolLocation({ moduleIndex, symbolIndex: 0 });
    };
    const nativeName = match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
      some(signature) => copy signature.foreignNativeName;
      none => copy typeName;
    };
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `native value "${nativeName}" has no imported public constructor`,
      tree.nodes[callIndex].line,
      tree.nodes[callIndex].column
    );
  }
  const argumentNodes = callArgumentNodes(tree.nodes[callIndex].children);
  let found = ModuleSymbolLocation({ moduleIndex, symbolIndex: constructorIndex });
  if (modules[moduleIndex].symbols[constructorIndex].foreignOverloadName.byteLength > 0) {
    found = try selectForeignOverload(
      module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
      argumentNodes, bindings, found
    );
  }
  const symbol = view modules[found.moduleIndex].symbols[found.symbolIndex];
  const signature = match (in symbol.functionSignature) {
    some(signature) => rebaseModuleFunctionSignature(modules, found.moduleIndex, moduleIndex, signature);
    none => throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "native constructor lost its signature",
      tree.nodes[callIndex].line,
      tree.nodes[callIndex].column
    );
  };
  const callType = try inferSignatureCallType(
    module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, inout bindings, "", "", symbol.importedName, signature,
    Array<NativeValueBinding>(), found.moduleIndex, found.symbolIndex,
    "foreign", inout evidence
  );
  recordForeignCallFacts(tree, callIndex, modules[found.moduleIndex].symbols[found.symbolIndex], inout evidence);
  return callType;
}

// One member a call may choose: a function, or a method or constructor of a
// type. `symbolIndex` is the function's or the type's symbol.
struct OverloadMember {
  moduleIndex: usize;
  symbolIndex: usize;
  line: usize;
  column: usize;
  // As a note shows it.
  display: String;
  // Its types are named from the calling module.
  callable: ModuleFunctionSignature;
  substitutions: Array<NativeValueBinding>;
}

// One member of an overload set that accepts a call: how well each argument
// matches it, and what the tie-breaks read.
struct OverloadCandidate {
  // Its place among the members considered.
  member: usize;
  ranks: Array<usize>;
  parameterTypes: Array<String>;
  generic: boolean;
  variadic: boolean;
  usesDefaults: boolean;
}

// Set while a call is checked against each member of an overload set: a
// closure argument is then matched by its shape, and its body is checked once,
// against the member chosen.
const overloadTrialBinding: String = "__z_native_overload_trial";

function bindingsInGenericBody(in bindings: Array<NativeValueBinding>): boolean {
  for (const binding of bindings) {
    if (stringStartsWith(binding.name, "__z_native_type_parameter:")) return true;
  }
  return false;
}

// What an argument is before any member gives it a context: "integer" or
// "float" for a numeric literal, "closure" for a closure literal, or "".
function overloadArgumentLiteral(in tree: ExpressionTree, index: usize): String {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return "closure";
  if (!isContextualNumericLiteral(tree, index)) return "";
  let literal = index;
  if (tree.nodes[index].kind == ExpressionKind.unaryExpression) literal = tree.nodes[index].children[0];
  const text = view tree.nodes[literal].value;
  // 0x, 0b, and 0o literals are integers whatever digits follow.
  if (text.byteLength > 1 && text.byteAt(0) == 48
    && (text.byteAt(1) == 120 || text.byteAt(1) == 98 || text.byteAt(1) == 111)) return "integer";
  let byte: usize = 0;
  while (byte < text.byteLength) {
    const code = text.byteAt(byte);
    if (code == 46 || code == 101 || code == 69) return "float";
    byte = byte + 1;
  }
  return "integer";
}

function overloadArgumentText(in tree: ExpressionTree, index: usize): String {
  if (tree.nodes[index].kind == ExpressionKind.unaryExpression) {
    const operand = tree.nodes[index].children[0];
    return `${tree.nodes[index].value}${tree.nodes[operand].value}`;
  }
  return copy tree.nodes[index].value;
}

// Whether candidate `first` beats `second`: at least as good a match at every
// argument and better at one; or, matched equally everywhere, the first
// tie-break that tells them apart prefers it.
function overloadCandidateBeats(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in members: Array<OverloadMember>,
  in first: OverloadCandidate,
  in second: OverloadCandidate,
  argumentCount: usize
): boolean {
  let better = false;
  let argument: usize = 0;
  while (argument < first.ranks.length && argument < second.ranks.length) {
    if (first.ranks[argument] > second.ranks[argument]) return false;
    if (first.ranks[argument] < second.ranks[argument]) better = true;
    argument = argument + 1;
  }
  if (better) return true;
  if (!first.generic && second.generic) return true;
  if (first.generic && !second.generic) return false;
  if (first.generic && second.generic) {
    const firstSignature = view members[first.member].callable;
    const secondSignature = view members[second.member].callable;
    if (overloadMoreSpecialized(modules, moduleIndex, firstSignature, secondSignature, argumentCount)) return true;
    if (overloadMoreSpecialized(modules, moduleIndex, secondSignature, firstSignature, argumentCount)) return false;
    if (overloadBoundsSuperset(modules, moduleIndex, firstSignature, secondSignature)) return true;
    if (overloadBoundsSuperset(modules, moduleIndex, secondSignature, firstSignature)) return false;
  }
  if (first.variadic != second.variadic) return !first.variadic;
  return !first.usesDefaults && second.usesDefaults;
}

function overloadNote(
  in modules: Array<ResolvedModule>,
  owner: usize,
  line: usize,
  column: usize,
  in message: String
): ModuleResolveNote {
  return ModuleResolveNote({
    path: copy modules[owner].path,
    line,
    column,
    length: 1,
    message: copy message,
  });
}

// The member of a free function's overload set that a call chooses.
function selectFunctionOverload(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  in bindings: Array<NativeValueBinding>,
  in found: ModuleSymbolLocation
): ModuleSymbolLocation throws ModuleResolveError {
  const owner = found.moduleIndex;
  const name = copy modules[owner].symbols[found.symbolIndex].name;
  let members = Array<OverloadMember>();
  let symbolIndex: usize = 0;
  while (symbolIndex < modules[owner].symbols.length) {
    const symbol = view modules[owner].symbols[symbolIndex];
    if (
      symbol.kind == ModuleSymbolKind.functionSymbol
      && symbol.overloaded
      && symbol.name == name
      && (owner == moduleIndex || symbolVisibleToModule(modules, owner, moduleIndex, symbol))
    ) {
      match (in symbol.functionSignature) {
        some(declared) => members.push(OverloadMember({
          moduleIndex: owner,
          symbolIndex,
          line: symbol.line,
          column: symbol.column,
          display: overloadDisplay(name, declared),
          callable: rebaseModuleFunctionSignature(modules, owner, moduleIndex, declared),
          substitutions: Array<NativeValueBinding>(),
        }));
        none => {}
      }
    }
    symbolIndex = symbolIndex + 1;
  }
  if (members.length < 2) return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: found.symbolIndex });
  // A generic body's own check chose this call's member, with its type
  // parameters opaque; an instance of the body calls the same one, whatever
  // its concrete types would choose.
  const recorded = modules[moduleIndex].semanticEvidence.genericOverloadChoices.get(tree.nodes[callIndex].offset);
  match (in recorded) {
    some(member) => return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: member });
    none => {}
  }
  const spelled = tree.nodes[calleeIndex].kind == ExpressionKind.identifierExpression
    ? copy tree.nodes[calleeIndex].value
    : copy name;
  const chosen = try selectOverloadMember(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, bindings, "function", name, spelled, spelled, members);
  return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: members[chosen].symbolIndex });
}

// The member of an overload set a call chooses, as its place in `members`:
// those whose trial check accepts the call as written, less any whose result
// does not fit the expected type, ranked argument by argument. The member that
// beats every other is chosen; otherwise the call is Z0803, with a note for
// each member considered. Functions, methods, and constructors share it.
// `name` is the set's, `spelled` the call's own word for it, and `written`
// what comes before the call's arguments.
function selectOverloadMember(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  in bindings: Array<NativeValueBinding>,
  in callKind: String,
  in name: String,
  in spelled: String,
  in written: String,
  in members: Array<OverloadMember>
): usize throws ModuleResolveError {
  const line = tree.nodes[calleeIndex].line;
  const column = tree.nodes[calleeIndex].column;
  // The word the error underlines: a member's own name, or `new`.
  let named = spelled.byteLength;
  if (callKind == "constructor") named = 3;
  else if (callKind != "function") named = tree.nodes[calleeIndex].value.byteLength;
  let literals = Array<String>();
  let argumentTypes = Array<String>();
  for (const node of argumentNodes) {
    const literal = overloadArgumentLiteral(tree, node);
    let argumentType = "";
    if (literal.byteLength == 0) {
      const access = expressionCapabilityAccess(tree, node);
      if (access.byteLength > 0) {
        const bindingNode = expressionCapabilityBindingIndex(tree, node);
        const bindingName = identifierLookupName(tree.nodes[bindingNode].value);
        argumentType = valueBindingType(bindings, bindingName);
      } else {
        let naturalBindings = copyValueBindings(bindings);
        addValueBinding(inout naturalBindings, overloadTrialBinding, "true");
        let naturalEvidence = emptySemanticEvidence();
        const natural = attempt inferExpressionNodeType(module, modules, moduleIndex, arena, tree, node,
          inout naturalBindings, inout naturalEvidence);
        match (natural) {
          success(inferred) => argumentType = inferred;
          failure(_) => {}
        }
      }
      // A pending call or other checker marker is not a type to compare.
      if (stringStartsWith(argumentType, "__z_native_") && !stringStartsWith(argumentType, "__z_native_function:")) {
        argumentType = "";
      }
    }
    literals.push(literal);
    argumentTypes.push(argumentType);
  }
  // C++ never chooses by the result.
  const cxx = modules[members[0].moduleIndex].symbols[members[0].symbolIndex].foreignHeader.byteLength > 0;
  const expected = cxx ? "" : contextualExpectedType(bindings, tree, callIndex);
  let candidates = Array<OverloadCandidate>();
  let notes = Array<ModuleResolveNote>();
  // When every member fails the same way, as when an argument is a moved
  // value, the error is the argument's, not the choice's.
  let failed = Array<ModuleResolveError>();
  let sameFailure = true;
  let position: usize = 0;
  for (const member of members) {
    const display = view member.display;
    const owner = member.moduleIndex;
    let trialBindings = copyValueBindings(bindings);
    addValueBinding(inout trialBindings, overloadTrialBinding, "true");
    let trialEvidence = emptySemanticEvidence();
    const outcome = attempt inferSignatureCallType(
      module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
      argumentNodes, inout trialBindings, "", "", name, member.callable,
      member.substitutions, owner, member.symbolIndex, callKind, inout trialEvidence
    );
    match (outcome) {
      success(_) => {
        let parameterTypes = Array<String>();
        let returnType = "";
        for (const resolution of trialEvidence.callResolutions) {
          if (resolution.offset != tree.nodes[callIndex].offset
            || resolution.targetSymbolIndex != member.symbolIndex) continue;
          parameterTypes = copy resolution.parameterTypes;
          returnType = copy resolution.returnType;
        }
        // `value?.m()` gives the member's result as an Option.
        if (tree.nodes[calleeIndex].optionalAccess && returnType.byteLength > 0) {
          returnType = liftOptionalAccess(tree, callIndex, returnType, inout trialEvidence);
        }
        let fits = true;
        if (expected.byteLength > 0 && returnType.byteLength > 0 && !stringStartsWith(expected, "__z_native_")) {
          match (attempt requireExpressionType(module, modules, moduleIndex, tree, callIndex, expected, returnType, bindings)) {
            success => {}
            failure(_) => fits = false;
          }
        }
        if (!fits) {
          const returned = sourceTypeDisplayName(modules, moduleIndex, returnType);
          const wanted = sourceTypeDisplayName(modules, moduleIndex, expected);
          notes.push(overloadNote(modules, owner, member.line, member.column, `${display} returns ${returned}, but ${wanted} is expected here`));
        } else {
          let ranks = Array<usize>();
          let argument: usize = 0;
          while (argument < argumentNodes.length) {
            const parameterType = argument < parameterTypes.length ? copy parameterTypes[argument] : "";
            ranks.push(overloadArgumentRank(modules, moduleIndex, literals[argument], argumentTypes[argument],
              parameterType));
            argument = argument + 1;
          }
          candidates.push(OverloadCandidate({
            member: position,
            ranks,
            parameterTypes,
            generic: member.callable.typeParameters.length > 0,
            variadic: member.callable.variadic,
            usesDefaults: argumentNodes.length < member.callable.parameterTypes.length,
          }));
          notes.push(overloadNote(modules, owner, member.line, member.column, display));
        }
      }
      failure(error) => {
        notes.push(overloadNote(modules, owner, member.line, member.column, `${display}: ${error.message}`));
        if (failed.length > 0 && (failed[0].message != error.message || failed[0].line != error.line
          || failed[0].column != error.column)) {
          sameFailure = false;
        }
        failed.push(copy error);
      }
    }
    position = position + 1;
  }
  if (candidates.length == 0 && sameFailure && failed.length == members.length) throw copy failed[0];
  if (candidates.length == 0) {
    let shown = TextBuffer();
    let argument: usize = 0;
    while (argument < argumentNodes.length) {
      if (argument > 0) shown.append(", ");
      if (literals[argument] == "integer") shown.append("integer literal");
      else if (literals[argument] == "float") shown.append("float literal");
      else if (literals[argument] == "closure") shown.append("closure");
      else if (argumentTypes[argument].byteLength > 0) {
        shown.append(sourceTypeDisplayName(modules, moduleIndex, argumentTypes[argument]));
      } else shown.append("_");
      argument = argument + 1;
    }
    const accepted = shown.finish();
    let error = codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0803", module.path,
      `no overload of "${spelled}" accepts (${accepted})`, line, column, named);
    error.notes = move notes;
    throw error;
  }
  let chosen = candidates.length;
  let first: usize = 0;
  while (first < candidates.length) {
    let beatsAll = true;
    let second: usize = 0;
    while (second < candidates.length) {
      if (second != first
        && !overloadCandidateBeats(modules, moduleIndex, members, candidates[first], candidates[second],
          argumentNodes.length)) {
        beatsAll = false;
      }
      second = second + 1;
    }
    if (beatsAll) chosen = first;
    first = first + 1;
  }
  if (chosen < candidates.length) return candidates[chosen].member;
  // Ambiguous: the members no other member beats.
  let tied = Array<usize>();
  first = 0;
  while (first < candidates.length) {
    let beaten = false;
    let second: usize = 0;
    while (second < candidates.length) {
      if (second != first
        && overloadCandidateBeats(modules, moduleIndex, members, candidates[second], candidates[first],
          argumentNodes.length)) {
        beaten = true;
      }
      second = second + 1;
    }
    if (!beaten) tied.push(first);
    first = first + 1;
  }
  let error = codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0803", module.path,
    `call to "${spelled}" is ambiguous`, line, column, named);
  for (const index of tied) {
    const member = view members[candidates[index].member];
    error.notes.push(overloadNote(modules, member.moduleIndex, member.line, member.column, member.display));
  }
  // The first argument the tied members take as different types.
  let differing = argumentNodes.length;
  let argument: usize = 0;
  while (argument < argumentNodes.length && differing == argumentNodes.length && tied.length > 1) {
    for (const index of tied) {
      if (
        argument < candidates[tied[0]].parameterTypes.length
        && argument < candidates[index].parameterTypes.length
        && !equivalentTypes(modules, moduleIndex, candidates[tied[0]].parameterTypes[argument],
          candidates[index].parameterTypes[argument])
      ) differing = argument;
    }
    argument = argument + 1;
  }
  if (differing < argumentNodes.length) {
    if (literals[differing] == "closure") {
      error.help = "annotate the closure's parameter types";
    } else if (argumentTypes[differing].byteLength == 0
      && (tree.nodes[argumentNodes[differing]].kind == ExpressionKind.identifierExpression
        || tree.nodes[argumentNodes[differing]].kind == ExpressionKind.memberExpression)) {
      // A name with no type of its own: an overload set, read as a value.
      error.help = `give argument ${differing + 1} a function type first, by storing it in a typed constant`;
    } else if (literals[differing].byteLength > 0) {
      const typeName = sourceTypeDisplayName(modules, moduleIndex, candidates[tied[0]].parameterTypes[differing]);
      const text = overloadArgumentText(tree, argumentNodes[differing]);
      error.help = argumentNodes.length == 1
        ? `give the argument a type, for example ${written}(${typeName}(${text}))`
        : `give argument ${differing + 1} a type, for example ${typeName}(${text})`;
    } else {
      error.help = `convert argument ${differing + 1} to the parameter type of the overload you mean`;
    }
  }
  throw error;
}

// A member of an overload set as a note about a function value shows it: the
// whole function type decides, so the note has all of it.
function overloadValueDisplay(
  in modules: Array<ResolvedModule>,
  owner: usize,
  in name: String,
  in signature: ModuleFunctionSignature
): String {
  let display = overloadDisplay(name, signature);
  const returned = sourceTypeDisplayName(modules, owner, signature.returnType);
  display = `${display}: ${returned}`;
  if (signature.errorType.byteLength > 0) {
    const thrown = sourceTypeDisplayName(modules, owner, signature.errorType);
    display = `${display} throws ${thrown}`;
  }
  if (signature.asynchronous) display = `async ${display}`;
  if (signature.executorAffinity == "thread.main" || signature.threadContract == "thread.main") {
    display = `@thread(main) ${display}`;
  }
  return display;
}

// The function an overload set's name reads as a value.
function selectFunctionValue(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in found: ModuleSymbolLocation,
  in spelled: String
): ModuleSymbolLocation throws ModuleResolveError {
  const owner = found.moduleIndex;
  const name = copy modules[owner].symbols[found.symbolIndex].name;
  // A generic body's own check chose this value's member; an instance of the
  // body reads the same one.
  const recorded = modules[moduleIndex].semanticEvidence.overloadValueChoices.get(tree.nodes[index].offset);
  match (in recorded) {
    some(member) => return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: member });
    none => {}
  }
  let members = Array<OverloadMember>();
  let symbolIndex: usize = 0;
  while (symbolIndex < modules[owner].symbols.length) {
    const symbol = view modules[owner].symbols[symbolIndex];
    if (
      symbol.kind == ModuleSymbolKind.functionSymbol
      && symbol.overloaded
      && symbol.name == name
      && (owner == moduleIndex || symbolVisibleToModule(modules, owner, moduleIndex, symbol))
    ) {
      match (in symbol.functionSignature) {
        some(signature) => members.push(OverloadMember({
          moduleIndex: owner,
          symbolIndex,
          line: symbol.line,
          column: symbol.column,
          display: overloadValueDisplay(modules, owner, name, signature),
          callable: rebaseModuleFunctionSignature(modules, owner, moduleIndex, signature),
          substitutions: Array<NativeValueBinding>(),
        }));
        none => {}
      }
    }
    symbolIndex = symbolIndex + 1;
  }
  const chosen = try selectOverloadValue(module, modules, moduleIndex, tree, index, bindings, spelled, members);
  return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: members[chosen].symbolIndex });
}

// The name of a Z overload set read as a value: the one non-generic member
// whose function type is the expected type, as its place in `members`.
// Nothing converts and nothing is ranked. Without an expected type, or with
// no such member, it is Z0803, with a note for each member. Functions and
// static methods share it.
function selectOverloadValue(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in spelled: String,
  in members: Array<OverloadMember>
): usize throws ModuleResolveError {
  const expected = contextualExpectedType(bindings, tree, index);
  const typed = expected.byteLength > 0
    && (!stringStartsWith(expected, "__z_native_") || stringStartsWith(expected, "__z_native_function:"));
  let matches = Array<usize>();
  let notes = Array<ModuleResolveNote>();
  let position: usize = 0;
  while (position < members.length) {
    const member = view members[position];
    notes.push(overloadNote(modules, member.moduleIndex, member.line, member.column, member.display));
    // Z has no generic function values.
    if (typed && member.callable.typeParameters.length == 0) {
      const memberType = functionValueTypeName(member.callable);
      if (equivalentTypes(modules, moduleIndex, expected, memberType)) matches.push(position);
    }
    position = position + 1;
  }
  if (matches.length == 1) return matches[0];
  const line = tree.nodes[index].line;
  const column = tree.nodes[index].column;
  // Members can't share a parameter list, so two never match one type; the
  // guard reports it as untyped.
  let message = `"${spelled}" has ${members.length} overloads; give the value a function type`;
  if (typed && matches.length == 0) {
    const wanted = sourceTypeDisplayName(modules, moduleIndex, expected);
    message = `no overload of "${spelled}" has type ${wanted}`;
  }
  // The node is at the name itself, also in `util.log`.
  const named = identifierLookupName(tree.nodes[index].value);
  let error = codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0803", module.path,
    message, line, column, named.byteLength);
  error.notes = move notes;
  error.help = `a closure can call the overload you mean, as in (value) => ${spelled}(value)`;
  throw error;
}

function methodVisible(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in method: NativeMethodCallShape
): boolean {
  if (method.visibility == "private") return activeOwnerMatchesMethod(modules, moduleIndex, bindings, method);
  if (method.visibility != "internal") return true;
  const ownerPackage = view modules[method.ownerModuleIndex].packageIdentity;
  const synthetic = view tree.nodes[calleeIndex].syntheticPackageIdentity;
  if (synthetic.byteLength > 0) return synthetic == ownerPackage;
  return modules[moduleIndex].packageIdentity.byteLength > 0 && modules[moduleIndex].packageIdentity == ownerPackage;
}

function requireVisibleMethod(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in method: NativeMethodCallShape
): void throws ModuleResolveError {
  if (methodVisible(modules, moduleIndex, tree, calleeIndex, bindings, method)) return;
  const reason = method.visibility == "private"
    ? `private to type "${method.ownerName}"`
    : "internal to its package";
  throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
    `method "${method.name}" is ${reason}`, tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column);
}

function methodOwnerSubstitutions(in method: NativeMethodCallShape): Array<NativeValueBinding> {
  let substitutions = Array<NativeValueBinding>();
  let index: usize = 0;
  while (index < method.ownerTypeParameters.length && index < method.ownerTypeArguments.length) {
    addValueBinding(inout substitutions, method.ownerTypeParameters[index], method.ownerTypeArguments[index]);
    index = index + 1;
  }
  return substitutions;
}

function methodExecutorAffinity(in modules: Array<ResolvedModule>, in method: NativeMethodCallShape): String {
  // An `@thread(any)` method opts out of its type's thread.
  if (method.signature.executorAffinity.byteLength > 0 || method.signature.threadContract == "thread.any") {
    return copy method.signature.executorAffinity;
  }
  return aggregateExecutorAffinity(modules, method.ownerModuleIndex, method.ownerSymbolIndex);
}

// Where the scope of a generic body's instance keeps what `T` stands for.
const typeArgumentBinding: String = "__z_native_type_argument:";

function instanceTypeArguments(in parameters: Array<String>, in arguments: Array<String>): Array<NativeValueBinding> {
  let bound = Array<NativeValueBinding>();
  let index: usize = 0;
  while (index < parameters.length && index < arguments.length) {
    const name = `${typeArgumentBinding}${parameters[index]}`;
    addValueBinding(inout bound, name, arguments[index]);
    index = index + 1;
  }
  return bound;
}

// Whether the body being checked is one instance of a generic one.
function checksInstance(in bindings: Array<NativeValueBinding>): boolean {
  for (const binding of bindings) {
    if (stringStartsWith(binding.name, typeArgumentBinding)) return true;
  }
  return false;
}

// The call resolution of this module's own check, when it went to a trait: a
// call on a type parameter, which that trait bounds.
function boundTraitCall(in modules: Array<ResolvedModule>, moduleIndex: usize, callOffset: usize): Option<ModuleCallResolution> {
  const evidence = view modules[moduleIndex].semanticEvidence;
  const recorded = evidence.callResolutionIndices.get(callOffset);
  const index = match (in recorded) {
    some(found) => found;
    none => return Option<ModuleCallResolution>.none;
  };
  const targetModule = evidence.callResolutions[index].targetModuleIndex;
  const targetSymbol = evidence.callResolutions[index].targetSymbolIndex;
  if (targetModule >= modules.length || targetSymbol >= modules[targetModule].symbols.length
    || modules[targetModule].symbols[targetSymbol].kind != ModuleSymbolKind.traitSymbol) {
    return Option<ModuleCallResolution>.none;
  }
  return Option.some(copy evidence.callResolutions[index]);
}

// Whether a type's `implements` entry is the trait a bound call went to. A
// type may implement one generic trait more than once, `Sink<i32>` and
// `Sink<f64>`, so the arguments count too: the bound's as this instance binds
// them, and the entry's as the receiver's type binds them.
function implementsBoundTrait(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in call: ModuleCallResolution,
  in method: NativeMethodCallShape,
  in implemented: String
): boolean {
  match (typeSymbolLocation(modules, method.ownerModuleIndex, implemented)) {
    some(location) => {
      if (location.moduleIndex != call.targetModuleIndex || location.symbolIndex != call.targetSymbolIndex) return false;
    }
    none => return false;
  }
  const shape = match (genericTypeShape(implemented)) {
    some(generic) => generic;
    none => return true;
  };
  let instance = Array<NativeValueBinding>();
  for (const binding of bindings) {
    if (stringStartsWith(binding.name, typeArgumentBinding)) {
      const parameter = binding.name.copyBytes(typeArgumentBinding.byteLength, binding.name.byteLength);
      addValueBinding(inout instance, parameter, binding.typeName);
    }
  }
  const owner = methodOwnerSubstitutions(method);
  // The trait's own arguments come first in the resolution.
  let index: usize = 0;
  while (index < shape.arguments.length && index < call.typeArguments.length) {
    const wanted = substituteGenericType(call.typeArguments[index], instance);
    const declared = rebaseTypeName(modules, method.ownerModuleIndex, moduleIndex, shape.arguments[index]);
    const given = substituteGenericType(declared, owner);
    if (!equivalentTypes(modules, moduleIndex, wanted, given)) return false;
    index = index + 1;
  }
  return true;
}

// The member of a type's overload set, given as `methods`, that a call
// chooses, as its place there. The sets of static and instance methods are
// separate: the callee says which one it names.
function selectMethodOverload(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in methods: Array<NativeMethodCallShape>
): usize throws ModuleResolveError {
  const callOffset = tree.nodes[callIndex].offset;
  // A generic body's own check chose this call's member; its instances call
  // the same one.
  const recorded = modules[moduleIndex].semanticEvidence.genericOverloadChoices.get(callOffset);
  match (in recorded) {
    some(member) => {
      let position: usize = 0;
      while (position < methods.length) {
        if (methods[position].methodIndex == member) return position;
        position = position + 1;
      }
    }
    none => {}
  }
  // The body's own check resolved a call on a type parameter to the trait that
  // bounds it; an instance calls the member that satisfies that trait.
  const boundCall = boundTraitCall(modules, moduleIndex, callOffset);
  let considered = Array<usize>();
  match (in boundCall) {
    some(call) => {
      match (in modules[methods[0].ownerModuleIndex].symbols[methods[0].ownerSymbolIndex].typeSignature) {
        some(owner) => {
          for (const implemented of owner.implementedTraits) {
            if (!implementsBoundTrait(modules, moduleIndex, bindings, call, methods[0], implemented)) continue;
            const satisfying = traitRequirementMethods(modules, methods[0].ownerModuleIndex,
              methods[0].ownerSymbolIndex, implemented, methods[0].name);
            for (const satisfied of satisfying) {
              let position: usize = 0;
              while (position < methods.length) {
                if (methods[position].methodIndex == satisfied) considered.push(position);
                position = position + 1;
              }
            }
          }
        }
        none => {}
      }
    }
    none => {
      let position: usize = 0;
      while (position < methods.length) {
        if (methodVisible(modules, moduleIndex, tree, calleeIndex, bindings, methods[position])) considered.push(position);
        position = position + 1;
      }
    }
  }
  // With none visible, the call reports the first as it would a single method.
  if (considered.length == 0) return 0;
  if (considered.length == 1) return considered[0];
  const name = `${methods[0].ownerName}.${methods[0].name}`;
  let members = Array<OverloadMember>();
  for (const place of considered) {
    const method = view methods[place];
    let callable = methodCallableSignature(method);
    callable.executorAffinity = methodExecutorAffinity(modules, method);
    match (in modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex].typeSignature) {
      some(owner) => members.push(OverloadMember({
        moduleIndex: method.ownerModuleIndex,
        symbolIndex: method.ownerSymbolIndex,
        line: method.line,
        column: method.column,
        display: overloadDisplay(name, owner.methods[method.methodIndex].signature),
        callable,
        substitutions: methodOwnerSubstitutions(method),
      }));
      none => {}
    }
  }
  const argumentNodes = callArgumentNodes(tree.nodes[callIndex].children);
  const callKind = methods[0].staticMethod ? "staticMethod" : "method";
  const chosen = try selectOverloadMember(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, bindings, callKind, name, name, methods[0].name, members);
  return considered[chosen];
}

// Whether code here may build a value with this constructor.
function constructorVisible(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in location: ModuleSymbolLocation,
  in className: String,
  in declared: ModuleMethodSignature
): boolean {
  if (declared.visibility == "private") {
    const activeOwner = valueBindingType(bindings, "__z_native_owner_type");
    return activeOwner.byteLength > 0 && equivalentTypes(modules, moduleIndex, activeOwner, className);
  }
  if (declared.visibility != "internal") return true;
  return modules[moduleIndex].packageIdentity.byteLength > 0
    && modules[moduleIndex].packageIdentity == modules[location.moduleIndex].packageIdentity;
}

// A constructor as `new className(...)` calls it. `className`'s type
// arguments bind the class's type parameters; without them, the call infers
// each.
function constructorCallable(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in location: ModuleSymbolLocation,
  in typeSignature: ModuleTypeSignature,
  in className: String,
  in declared: ModuleFunctionSignature,
  inout substitutions: Array<NativeValueBinding>
): ModuleFunctionSignature {
  let callable = rebaseModuleFunctionSignature(modules, location.moduleIndex, moduleIndex, declared);
  for (const constraint of typeSignature.typeParameterConstraints) {
    callable.typeParameterConstraints.push(ModuleTypeParameterConstraint({
      parameter: copy constraint.parameter,
      traitName: rebaseTypeName(modules, location.moduleIndex, moduleIndex, constraint.traitName),
    }));
  }
  match (genericTypeShape(className)) {
    some(generic) => {
      let index: usize = 0;
      while (index < typeSignature.typeParameters.length && index < generic.arguments.length) {
        addValueBinding(inout substitutions, typeSignature.typeParameters[index], generic.arguments[index]);
        index = index + 1;
      }
      callable.returnType = copy className;
    }
    none => {
      for (const parameter of typeSignature.typeParameters) {
        callable.typeParameters.push(copy parameter);
      }
      callable.returnType = parameterizedTypeName(className, typeSignature.typeParameters);
    }
  }
  return callable;
}

// The constructor `new C(...)` calls, as its place among the class's.
function selectConstructor(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  callIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in location: ModuleSymbolLocation,
  in typeSignature: ModuleTypeSignature
): usize throws ModuleResolveError {
  // A generic body's own check chose this call's constructor.
  const recorded = modules[moduleIndex].semanticEvidence.genericOverloadChoices.get(tree.nodes[callIndex].offset);
  match (in recorded) {
    some(member) => return member;
    none => {}
  }
  const className = view tree.nodes[callIndex].value;
  const name = `${modules[location.moduleIndex].symbols[location.symbolIndex].name}.constructor`;
  let visible = Array<usize>();
  let members = Array<OverloadMember>();
  let index: usize = 0;
  while (index < typeSignature.constructors.length) {
    const declared = view typeSignature.constructors[index];
    if (constructorVisible(modules, moduleIndex, bindings, location, className, declared)) {
      visible.push(index);
      let substitutions = Array<NativeValueBinding>();
      const callable = constructorCallable(modules, moduleIndex, location, typeSignature, className,
        declared.signature, inout substitutions);
      members.push(OverloadMember({
        moduleIndex: location.moduleIndex,
        symbolIndex: location.symbolIndex,
        line: declared.line,
        column: declared.column,
        display: overloadDisplay(name, declared.signature),
        callable,
        substitutions,
      }));
    }
    index = index + 1;
  }
  // With none visible, the call reports the first as it would a single one.
  if (visible.length == 0) return 0;
  if (visible.length == 1) return visible[0];
  const written = `new ${className}`;
  const chosen = try selectOverloadMember(module, modules, moduleIndex, arena, tree, callIndex, callIndex,
    tree.nodes[callIndex].children, bindings, "constructor", name, name, written, members);
  return visible[chosen];
}

// A call through a function symbol: local, imported, or foreign (with C++
// overload selection). None when the callee names no callable symbol.
function inferCallableSymbolCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): Option<String> throws ModuleResolveError {
  const children = view tree.nodes[index].children;
  const callable = callableSymbolLocation(modules, moduleIndex, tree, calleeIndex, bindings);
  let location = Option<ModuleSymbolLocation>.none;
  match (in callable) {
    some(found) => {
      if (
        modules[found.moduleIndex].symbols[found.symbolIndex].foreignOverloadName.byteLength > 0
      ) {
        const overloadArguments = callArgumentNodes(children);
        location = Option.some(try selectForeignOverload(
          module, modules, moduleIndex, arena, tree, calleeIndex, index,
          overloadArguments, bindings, found
        ));
      } else if (modules[found.moduleIndex].symbols[found.symbolIndex].overloaded) {
        const overloadArguments = callArgumentNodes(children);
        const selected = try selectFunctionOverload(
          module, modules, moduleIndex, arena, tree, calleeIndex, index,
          overloadArguments, bindings, found
        );
        if (bindingsInGenericBody(bindings)) {
          evidence.genericOverloadChoices.set(tree.nodes[index].offset, selected.symbolIndex);
        }
        location = Option.some(selected);
      } else location = Option.some(ModuleSymbolLocation({
        moduleIndex: found.moduleIndex,
        symbolIndex: found.symbolIndex,
      }));
    }
    none => {}
  }
  match (location) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].functionSignature) {
        some(signature) => {
          let functionName = modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
            0,
            modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
          );
          let callKind = "function";
          if (
            modules[location.moduleIndex].symbols[location.symbolIndex].kind
              == ModuleSymbolKind.importedSymbol
          ) {
            match (
              in modules[location.moduleIndex].symbols[location.symbolIndex].targetModule
            ) {
              some(_) => {}
              none => {
                functionName = modules[location.moduleIndex]
                  .symbols[location.symbolIndex]
                  .importedName
                  .copyBytes(
                    0,
                    modules[location.moduleIndex]
                      .symbols[location.symbolIndex]
                      .importedName
                      .byteLength
                  );
                callKind = "foreign";
              }
            }
          }
          const substitutions = Array<NativeValueBinding>();
          let callableSignature = rebaseModuleFunctionSignature(
            modules,
            location.moduleIndex,
            moduleIndex,
            signature
          );
          if (modules[location.moduleIndex].symbols[location.symbolIndex].overloaded) {
            callableSignature.overloadMember = overloadMemberName(
              modules[location.moduleIndex].symbols[location.symbolIndex]);
          }
          const argumentNodes = callArgumentNodes(children);
          const callType = try inferSignatureCallType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            calleeIndex,
            index,
            argumentNodes,
            inout bindings,
            "",
            "",
            functionName,
            callableSignature,
            substitutions,
            location.moduleIndex,
            location.symbolIndex,
            callKind,
            inout evidence
          );
          if (callKind == "foreign") {
            recordForeignCallFacts(
              tree,
              index,
              modules[location.moduleIndex].symbols[location.symbolIndex],
              inout evidence
            );
          }
          return Option.some(callType);
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<String>.none;
}

// A call to an overloaded C++ method: the overload its arguments select, then
// the receiver access it declares. Returns "" when the owner has no C++
// overload set of this name and arity, leaving the caller's diagnostics.
function inferCxxOverloadedMethodCall(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  receiverIndex: usize,
  inout bindings: Array<NativeValueBinding>,
  in ownerType: String,
  in methodName: String,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const argumentNodes = callArgumentNodes(tree.nodes[callIndex].children);
  const selected = try selectCxxMethodOverload(
    module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, bindings, ownerType, methodName
  );
  const method = match (selected) {
    some(method) => method;
    none => return "";
  };
  let receiverRoot = "";
  let receiverAccess = "";
  if (method.receiverMode == "inout" || method.receiverMode == "move") {
    receiverRoot = expressionStorageRootName(tree, receiverIndex);
    receiverAccess = copy method.receiverMode;
  }
  if (method.receiverMode == "inout") {
    try requireCxxMutableReceiver(module, tree, receiverIndex, bindings, receiverRoot, method);
  }
  const callable = methodCallableSignature(method);
  const callType = try inferSignatureCallType(
    module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, inout bindings, receiverRoot, receiverAccess,
    `${ownerType}.${methodName}`, callable, Array<NativeValueBinding>(),
    method.ownerModuleIndex, method.ownerSymbolIndex, "method", inout evidence
  );
  recordCxxMethodCall(tree, callIndex, method, inout evidence);
  if (receiverAccess == "move") {
    try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, receiverIndex, ownerType, true,
      inout bindings);
  }
  return callType;
}

// Stage 0: a mutable C++ method needs a mutable addressable receiver.
function requireCxxMutableReceiver(
  in module: ParsedModule,
  in tree: ExpressionTree,
  receiverIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in receiverRoot: String,
  in method: NativeMethodCallShape
): void throws ModuleResolveError {
  if (method.cppNativeName.byteLength == 0) return;
  if (receiverRoot.byteLength > 0 && valueBindingIsMutable(bindings, receiverRoot)) return;
  throw resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    `mutable native method "${method.name}" requires addressable let storage`,
    tree.nodes[receiverIndex].line,
    tree.nodes[receiverIndex].column
  );
}

// The C++ method of one name and arity a call chooses, as an overload set of
// Z methods does. Returns none when the owner has fewer than two, leaving the
// caller's diagnostics.
function selectCxxMethodOverload(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  in bindings: Array<NativeValueBinding>,
  in ownerType: String,
  in methodName: String
): Option<NativeMethodCallShape> throws ModuleResolveError {
  let methods = Array<NativeMethodCallShape>();
  let searching = true;
  while (searching) {
    const shape = cxxMethodCallShape(
      modules, moduleIndex, ownerType, methodName, argumentNodes.length, methods.length
    );
    match (shape) {
      some(method) => methods.push(move method);
      none => searching = false;
    }
  }
  if (methods.length < 2) return Option<NativeMethodCallShape>.none;
  const ownerName = view methods[0].ownerName;
  const relative = ownerName.copyBytes(namespaceRootLength(ownerName), ownerName.byteLength);
  const name = `${relative}.${methodName}`;
  let members = Array<OverloadMember>();
  for (const method of methods) {
    const owner = view modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex];
    members.push(OverloadMember({
      moduleIndex: method.ownerModuleIndex,
      symbolIndex: method.ownerSymbolIndex,
      line: owner.line,
      column: owner.column,
      display: overloadDisplay(name, method.signature),
      callable: methodCallableSignature(method),
      substitutions: Array<NativeValueBinding>(),
    }));
  }
  const chosen = try selectOverloadMember(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
    argumentNodes, bindings, "method", name, name, methodName, members);
  return Option.some(copy methods[chosen]);
}

// The member of a header's overload set a call chooses, as a set of Z
// functions does. A declaration chosen by a string argument, such as a signal
// name, counts only when the call passes that literal.
function selectForeignOverload(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  in bindings: Array<NativeValueBinding>,
  in found: ModuleSymbolLocation
): ModuleSymbolLocation throws ModuleResolveError {
  const owner = found.moduleIndex;
  const name = view modules[owner].symbols[found.symbolIndex].name;
  const qualifiedName = view modules[owner].symbols[found.symbolIndex].foreignOverloadName;
  let members = Array<OverloadMember>();
  let literals = Array<String>();
  let literalChosen = false;
  let literalNode = callIndex;
  let candidateIndex: usize = 0;
  while (candidateIndex < modules[owner].symbols.length) {
    const candidate = view modules[owner].symbols[candidateIndex];
    let considered = candidate.foreignOverloadName.byteLength > 0 && candidate.name == name;
    if (considered) {
      let literalCandidate = false;
      for (const argument of candidate.foreignArguments) {
        if (argument.literal.byteLength == 0) continue;
        literalCandidate = true;
        literals.push(copy argument.literal);
        if (argument.source < argumentNodes.length) literalNode = argumentNodes[argument.source];
        if (
          argument.source >= argumentNodes.length
          || tree.nodes[argumentNodes[argument.source]].kind != ExpressionKind.stringExpression
          || tree.nodes[argumentNodes[argument.source]].value != argument.literal
        ) considered = false;
      }
      if (considered && literalCandidate) literalChosen = true;
    }
    if (considered) {
      match (in candidate.functionSignature) {
        some(signature) => members.push(OverloadMember({
          moduleIndex: owner,
          symbolIndex: candidateIndex,
          line: candidate.line,
          column: candidate.column,
          display: overloadDisplay(qualifiedName, signature),
          callable: rebaseModuleFunctionSignature(modules, owner, moduleIndex, signature),
          substitutions: Array<NativeValueBinding>(),
        }));
        none => {}
      }
    }
    candidateIndex = candidateIndex + 1;
  }
  // The call itself reports what is wrong with the one a literal chose.
  if (members.length == 1 && literalChosen) {
    return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: members[0].symbolIndex });
  }
  if (members.length > 0) {
    const chosen = attempt selectOverloadMember(module, modules, moduleIndex, arena, tree, calleeIndex, callIndex,
      argumentNodes, bindings, "foreign", modules[owner].symbols[found.symbolIndex].importedName, qualifiedName,
      tree.nodes[calleeIndex].value, members);
    match (chosen) {
      success(member) => return ModuleSymbolLocation({ moduleIndex: owner, symbolIndex: members[member].symbolIndex });
      failure(error) => if (literals.length == 0 || literalChosen) throw error;
    }
  }
  let declared = TextBuffer();
  let first = true;
  for (const literal of literals) {
    if (!first) declared.append(", ");
    first = false;
    const quoted = `"${literal}"`;
    declared.append(quoted);
  }
  const choices = declared.finish();
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch, "Z0803", module.path,
    `a call to "${qualifiedName}" chooses its declaration by a string literal: one of ${choices}`,
    tree.nodes[literalNode].line, tree.nodes[literalNode].column, 1
  );
}

function asyncBorrowNamesStorage(in tree: ExpressionTree, index: usize): boolean {
  const kind = tree.nodes[index].kind;
  // `in x` parses as an argument reference around an argument binding.
  if (kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.argumentBindingExpression) return true;
  if ((kind == ExpressionKind.argumentReferenceExpression || kind == ExpressionKind.memberExpression
    || kind == ExpressionKind.indexExpression) && tree.nodes[index].children.length >= 1) {
    return asyncBorrowNamesStorage(tree, tree.nodes[index].children[0]);
  }
  return false;
}

// Stage 0's task-frame rule (Z0704): an `in` argument of an async call must
// name storage, which stays in place until the child completes. A fresh
// struct value passed to a directly awaited call is held by the caller's
// frame instead.
function parentExpressionNode(in tree: ExpressionTree, child: usize): usize {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    for (const candidate of tree.nodes[index].children) {
      if (candidate == child) return index;
    }
    index = index + 1;
  }
  return tree.nodes.length;
}

// The stored field that a read of the name at `index` goes on to: its chain of
// member reads, stopping before a called method. `parent` is what uses it.
function readFieldPath(in tree: ExpressionTree, index: usize, in name: String, inout parent: usize): String {
  let path = name.copyBytes(0, name.byteLength);
  parent = parentExpressionNode(tree, index);
  while (
    parent < tree.nodes.length
    && tree.nodes[parent].kind == ExpressionKind.memberExpression
    && tree.nodes[parent].children.length == 1
    && !tree.nodes[parent].optionalAccess
  ) {
    const grandparent = parentExpressionNode(tree, parent);
    if (
      grandparent < tree.nodes.length
      && tree.nodes[grandparent].kind == ExpressionKind.callExpression
      && tree.nodes[grandparent].children.length > 0
      && tree.nodes[grandparent].children[0] == parent
    ) break;
    path = `${path}.${tree.nodes[parent].value}`;
    parent = grandparent;
  }
  return path;
}

// A read of storage a child task holds `inout` is rejected, as in Stage 0. A
// member read conflicts only with loans on an overlapping stored-field path.
function requireNoChildTaskMutableLoan(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in name: String
): void throws ModuleResolveError {
  if (!taskLoansAreLive(bindings)) return;
  let parent: usize = 0;
  const path = readFieldPath(tree, index, name, inout parent);
  // An inout or out target is checked as a mutation or as the child's loan.
  if (
    parent < tree.nodes.length
    && tree.nodes[parent].kind == ExpressionKind.argumentReferenceExpression
    && (tree.nodes[parent].value == "inout" || tree.nodes[parent].value == "out")
  ) return;
  const conflict = activeTaskLoanConflict(bindings, name, path, true);
  if (conflict.byteLength == 0) return;
  const readPath = taskLoanConflictIsField(conflict, name) ? path.copyBytes(0, path.byteLength)
    : name.copyBytes(0, name.byteLength);
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `cannot read "${readPath}" while a child task mutably borrows it`,
    tree.nodes[index].line, tree.nodes[index].column, name.byteLength);
}

// Mutating, replacing, or moving storage a child task borrows is rejected.
// The message names the mutated field path when the child holds a field.
function requireNoChildTaskLoanForMutation(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in root: String,
  in path: String,
  in action: String
): void throws ModuleResolveError {
  if (!taskLoansAreLive(bindings)) return;
  const conflict = activeTaskLoanConflict(bindings, root, path, false);
  if (conflict.byteLength == 0) return;
  const borrowed = taskLoanConflictIsField(conflict, root) ? path.copyBytes(0, path.byteLength)
    : root.copyBytes(0, root.byteLength);
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `cannot ${action} "${borrowed}" while a child task borrows it`,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

// The stored-field path a child task may borrow on its own, as Stage 0's
// asyncFieldBorrowPath: named value-struct fields whose borrowed storage
// holds no ARC class identity or view. Empty when the loan must cover the
// whole root.
function asyncFieldBorrowPath(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): String {
  let current = index;
  if (
    tree.nodes[current].kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[current].children.length == 1
  ) current = tree.nodes[current].children[0];
  let reversed = Array<String>();
  while (
    tree.nodes[current].kind == ExpressionKind.memberExpression
    && tree.nodes[current].children.length == 1
    && !tree.nodes[current].optionalAccess
  ) {
    reversed.push(tree.nodes[current].value.copyBytes(0, tree.nodes[current].value.byteLength));
    current = tree.nodes[current].children[0];
  }
  if (
    reversed.length == 0
    || (
      tree.nodes[current].kind != ExpressionKind.identifierExpression
      && tree.nodes[current].kind != ExpressionKind.argumentBindingExpression
    )
  ) return "";
  const root = identifierLookupName(tree.nodes[current].value);
  let ownerType = valueBindingType(bindings, root);
  let path = root.copyBytes(0, root.byteLength);
  let fieldIndex = reversed.length;
  while (fieldIndex > 0) {
    fieldIndex = fieldIndex - 1;
    ownerType = transparentTypeName(modules, moduleIndex, ownerType);
    if (typeIsClassReference(module, modules, moduleIndex, ownerType)) return "";
    match (aggregateFieldShape(modules, moduleIndex, ownerType, reversed[fieldIndex])) {
      some(field) => {
        if (field.objectiveCGetter.byteLength > 0) return "";
        ownerType = field.typeName.copyBytes(0, field.typeName.byteLength);
      }
      none => return "";
    }
    path = `${path}.${reversed[fieldIndex]}`;
  }
  let visiting = Array<String>();
  if (typeContainsClassReferenceStorage(module, modules, moduleIndex, ownerType, inout visiting)) return "";
  const noViews = Array<String>();
  if (typeContainsStoredView(modules, moduleIndex, ownerType, noViews)) return "";
  return path;
}

// Where Stage 0 reports an argument: the projected field of `inout p.x`, or
// the capability keyword of a whole-binding argument.
function argumentDiagnosticNode(in tree: ExpressionTree, index: usize): usize {
  if (
    tree.nodes[index].kind == ExpressionKind.argumentReferenceExpression
    && tree.nodes[index].children.length == 1
    && tree.nodes[tree.nodes[index].children[0]].kind == ExpressionKind.memberExpression
  ) return tree.nodes[index].children[0];
  return index;
}

function requireAsyncFieldBorrowPath(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  callIndex: usize,
  index: usize,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const at = argumentDiagnosticNode(tree, index);
  if (callIsExecutorPlaced(tree, callIndex)) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
      "a projected field borrow cannot cross to another executor in this tier",
      tree.nodes[at].line, tree.nodes[at].column, 1);
  }
  const path = asyncFieldBorrowPath(module, modules, moduleIndex, tree, index, bindings);
  if (path.byteLength > 0) return;
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    "a projected borrow across an async suspension requires a stored value-struct field without ARC class or view storage",
    tree.nodes[at].line, tree.nodes[at].column, 1);
}

// A spawned `inout` or `out` argument, after its ordinary capability checks.
function recordChildTaskCapabilityLoan(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  spawnNode: usize,
  in mode: String,
  in bindingName: String,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  const at = argumentDiagnosticNode(tree, index);
  if (mode == "out") {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
      `child-task output borrow of "${bindingName}" is not supported`,
      tree.nodes[at].line, tree.nodes[at].column, 1);
  }
  if (!taskLoanScopeIsOpen(bindings)) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
      `child-task mutable borrow of "${bindingName}" requires an explicit async scope`,
      tree.nodes[at].line, tree.nodes[at].column, 1);
  }
  const path = projectedFieldCount(tree, index) > 0 ? expressionDirectFieldPath(tree, index)
    : bindingName.copyBytes(0, bindingName.byteLength);
  const conflict = recordTaskLoan(inout bindings, `${tree.nodes[spawnNode].offset}`, "inout", bindingName, path);
  if (conflict.byteLength == 0) return;
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `cannot borrow "${path}" as inout while an active ${conflict} loan exists`,
    tree.nodes[at].line, tree.nodes[at].column, 1);
}

// A spawned `in` or Slice argument. A field read the child may hold on its
// own borrows that field; anything else borrows its whole root.
function recordChildTaskBorrowLoan(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  callIndex: usize,
  index: usize,
  spawnNode: usize,
  inMode: boolean,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  let borrowedNode = index;
  match (sliceRangeReceiverNode(tree, index)) {
    some(receiver) => borrowedNode = receiver;
    none => {}
  }
  const root = expressionStorageRootName(tree, borrowedNode);
  const at = argumentDiagnosticNode(tree, index);
  const kind = inMode ? "borrow" : "Slice borrow";
  if (!taskLoanScopeIsOpen(bindings)) {
    const named = root.byteLength > 0 ? root.copyBytes(0, root.byteLength) : "value";
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
      `child-task ${kind} of "${named}" requires an explicit async scope`,
      tree.nodes[at].line, tree.nodes[at].column, 1);
  }
  if (root.byteLength == 0) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
      `an async child-task ${kind} requires named storage`,
      tree.nodes[at].line, tree.nodes[at].column, 1);
  }
  let path = root.copyBytes(0, root.byteLength);
  if (inMode && !callIsExecutorPlaced(tree, callIndex)) {
    const fieldPath = asyncFieldBorrowPath(module, modules, moduleIndex, tree, borrowedNode, bindings);
    if (fieldPath.byteLength > 0) path = move fieldPath;
  }
  const conflict = recordTaskLoan(inout bindings, `${tree.nodes[spawnNode].offset}`, "in", root, path);
  if (conflict.byteLength == 0) return;
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    `cannot borrow "${path}" as in while an active ${conflict} loan exists`,
    tree.nodes[at].line, tree.nodes[at].column, 1);
}

// A `task on <executor> using (in a, inout b) { ... }` child holds its
// borrowed captures until it joins, as an argument borrow would.
function recordPlacedCaptureLoans(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  for (const capture of tree.nodes[index].children) {
    const node = view tree.nodes[capture];
    if (node.kind != ExpressionKind.executorCaptureExpression || node.labels.length == 0) continue;
    if (node.value != "in" && node.value != "inout") continue;
    const name = node.labels[0].copyBytes(0, node.labels[0].byteLength);
    // shortcut: Stage 0 reports the captured name; this assumes one space
    // after the capability keyword until capture nodes record the name token.
    const column = node.column + node.value.byteLength + 1;
    if (!taskLoanScopeIsOpen(bindings)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `child-task ${node.value} capture of "${name}" requires an explicit async scope`,
        node.line, column, name.byteLength);
    }
    const conflict = recordTaskLoan(inout bindings, `${tree.nodes[index].offset}`, node.value, name, name);
    if (conflict.byteLength > 0) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `cannot borrow "${name}" as ${node.value} while an active ${conflict} loan exists`,
        node.line, column, name.byteLength);
    }
  }
}

// `const child = task f(...)` names the handle whose join releases the
// child's loans, as in Stage 0's task-borrow spawn map.
function bindSpawnedTaskHandle(
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>
): void {
  if (!taskLoansAreLive(bindings)) return;
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = view tree.nodes[tree.root];
        const spawned = root.kind == ExpressionKind.spawnExpression
          || (root.kind == ExpressionKind.executorPlacementExpression && root.value == "spawn");
        if (spawned) bindTaskLoanHandle(inout bindings, `${root.offset}`, arena.nodes[index].name);
      }
      none => {}
    }
    none => {}
  }
}

// `await child.cancel()` joins the child, so it releases the child's loans.
function releaseCancelledTaskLoans(
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>
): void {
  const node = view tree.nodes[index];
  if (node.kind != ExpressionKind.callExpression || node.children.length != 1) return;
  const callee = view tree.nodes[node.children[0]];
  if (callee.kind != ExpressionKind.memberExpression || callee.value != "cancel"
    || callee.children.length != 1) return;
  const receiver = view tree.nodes[callee.children[0]];
  if (receiver.kind != ExpressionKind.identifierExpression) return;
  const name = identifierLookupName(receiver.value);
  const handleType = valueBindingType(bindings, name);
  if (!stringStartsWith(handleType, "Task<")) return;
  releaseTaskLoans(inout bindings, name);
}

// The `task` or `task on` node whose direct call is `callIndex`, or the tree
// length when the call is not spawned.
function spawnNodeForCall(in tree: ExpressionTree, callIndex: usize): usize {
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const node = view tree.nodes[index];
    if (node.kind == ExpressionKind.spawnExpression && node.children.length == 1
      && node.children[0] == callIndex) return index;
    if (node.kind == ExpressionKind.executorPlacementExpression && node.value == "spawn"
      && node.labels.length > 2 && node.labels[2] == "call" && node.children.length > 0
      && node.children[node.children.length - 1] == callIndex) return index;
    index = index + 1;
  }
  return tree.nodes.length;
}

// Whether `callIndex` is the direct call of an `on <executor>` placement.
function callIsExecutorPlaced(in tree: ExpressionTree, callIndex: usize): boolean {
  for (const node of tree.nodes) {
    if (node.kind == ExpressionKind.executorPlacementExpression
      && node.labels.length > 2 && node.labels[2] == "call" && node.children.length > 0
      && node.children[node.children.length - 1] == callIndex) return true;
  }
  return false;
}

// Whether a function value that cannot fail stands where one that may is
// expected, which makes a new value of it: an adapter, not the stored one.
function functionGainsThrows(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in expected: String,
  in actual: String
): boolean {
  const expectedName = transparentTypeName(modules, moduleIndex, expected);
  const actualName = transparentTypeName(modules, moduleIndex, actual);
  match (nativeFunctionSignature(expectedName)) {
    some(expectedSignature) => match (nativeFunctionSignature(actualName)) {
      some(actualSignature) => return expectedSignature.errorType.byteLength > 0
        && actualSignature.errorType.byteLength == 0;
      none => {}
    }
    none => {}
  }
  return false;
}

function requireAsyncBorrowStorage(
  in module: ParsedModule,
  in tree: ExpressionTree,
  callIndex: usize,
  nodeIndex: usize,
  suspends: boolean,
  in mode: String
): void throws ModuleResolveError {
  if (mode != "in" || !suspends) return;
  if (asyncBorrowNamesStorage(tree, nodeIndex)) return;
  const node = view tree.nodes[nodeIndex];
  const freshAggregate = node.kind == ExpressionKind.callExpression && node.children.length == 2
    && tree.nodes[node.children[0]].kind == ExpressionKind.identifierExpression
    && tree.nodes[node.children[1]].kind == ExpressionKind.objectExpression;
  if (freshAggregate) {
    for (const candidate of tree.nodes) {
      if (candidate.kind == ExpressionKind.awaitExpression && candidate.children.length == 1
        && candidate.children[0] == callIndex) return;
    }
  }
  throw codedModuleResolutionError(
    ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
    "an async immutable borrow requires named storage in this task-frame tier",
    node.line, node.column, 1
  );
}

function inferSignatureCallType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  calleeIndex: usize,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  in receiverRoot: String,
  in receiverMode: String,
  in functionName: String,
  in signature: ModuleFunctionSignature,
  in initialSubstitutions: Array<NativeValueBinding>,
  targetModuleIndex: usize,
  targetSymbolIndex: usize,
  in callKind: String,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  let requiredExecutor = signature.executorAffinity.copyBytes(
    0,
    signature.executorAffinity.byteLength
  );
  if (signature.threadContract == "thread.main") {
    requiredExecutor = "thread.main";
  }
  try requireMainExecutor(
    module,
    tree,
    callIndex,
    bindings,
    requiredExecutor,
    `function "${functionName}"`,
    true,
    inout evidence
  );
  const argumentCount = argumentNodes.length;
  // A COM method lends its arguments to C as a header's function does.
  const passesToC = callKind == "foreign" || followsComRules(signature.comCall);
  // A call by a declaration's own name may leave off trailing parameters that
  // declare defaults; a call through a function value passes every one.
  const omitsDefaults = !signature.variadic
    && argumentCount < signature.parameterTypes.length
    && signature.parameterTypes.length - argumentCount <= signature.defaultedParameters
    && (callKind == "function" || callKind == "method" || callKind == "staticMethod");
  if (
    signature.variadic
      ? argumentCount < signature.parameterTypes.length
      : signature.parameterTypes.length != argumentCount && !omitsDefaults
  ) {
    let expectation = signature.variadic ? "at least " : "";
    if (signature.defaultedParameters > 0 && !signature.variadic
      && (callKind == "function" || callKind == "method" || callKind == "staticMethod")) {
      expectation = `${signature.parameterTypes.length - signature.defaultedParameters} to `;
    }
    if (callKind == "foreign") throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `C function "${functionName}" expects ${expectation}${signature.parameterTypes.length} argument(s), found ${argumentCount}`,
      tree.nodes[callIndex].line,
      tree.nodes[callIndex].column
    );
    throw genericCallError(
      module,
      tree,
      calleeIndex,
      `${functionName} expects ${expectation}${signature.parameterTypes.length} argument(s), received ${argumentCount}`
    );
  }
  let accesses = Array<NativeCallAccess>();
  const read = viewsReadByArguments(modules, moduleIndex, arena, evidence.statement, tree, callIndex, argumentNodes,
    signature, bindings);
  // An awaited hop's call runs on thread.main while its caller waits: its
  // arguments are lent across that suspension, as an async call's are.
  const suspends = signature.asynchronous
    || valueBindingType(bindings, "__z_native_hopped_call") == `${tree.nodes[callIndex].offset}`;
  const spawnNode = suspends ? spawnNodeForCall(tree, callIndex) : tree.nodes.length;
  const spawnedCall = spawnNode < tree.nodes.length;
  if (receiverRoot.byteLength > 0 && receiverMode.byteLength > 0) {
    let receiverIdentity = valueBindingClassAlias(bindings, receiverRoot);
    let receiverPath = receiverRoot.copyBytes(0, receiverRoot.byteLength);
    let registeredReceiverRoot = receiverRoot.copyBytes(
      0,
      receiverRoot.byteLength
    );
    let receiverAliasUnknown = false;
    if (
      tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
      && tree.nodes[calleeIndex].children.length == 1
    ) {
      const receiverNode = tree.nodes[calleeIndex].children[0];
      // An element receiver keeps the fixed field prefix before its index, as
      // an element argument does below.
      receiverPath = tree.nodes[receiverNode].kind == ExpressionKind.indexExpression
        ? expressionOwnedMutationPath(module, modules, moduleIndex, tree, receiverNode, bindings, false)
        : expressionDirectFieldPath(tree, receiverNode);
      const projectedIdentity = directAggregateClassAliasNodeIdentity(
        tree,
        receiverNode,
        bindings
      );
      receiverAliasUnknown = projectedIdentity == 0
        && directAggregateClassAliasNodeMayAlias(
          module, modules, moduleIndex,
          tree,
          receiverNode,
          bindings
        );
      if (projectedIdentity > 0 || receiverAliasUnknown) {
        receiverIdentity = projectedIdentity;
        registeredReceiverRoot = receiverPath.copyBytes(
          0,
          receiverPath.byteLength
        );
      }
    }
    if (receiverMode == "inout" || receiverMode == "out" || receiverMode == "move") {
      let mutationPath = receiverRoot.copyBytes(0, receiverRoot.byteLength);
      if (receiverMode == "inout" && tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
        && tree.nodes[calleeIndex].children.length == 1) {
        const receiverNode = tree.nodes[calleeIndex].children[0];
        mutationPath = expressionOwnedMutationPath(module, modules, moduleIndex, tree,
          receiverNode, bindings, true);
      }
      const givesUpReceiver = receiverMode != "inout";
      let receiverAt = calleeIndex;
      if (tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
        && tree.nodes[calleeIndex].children.length == 1) receiverAt = tree.nodes[calleeIndex].children[0];
      const place = givesUpReceiver ? copy receiverRoot : copy receiverPath;
      recordVariableChange(tree, receiverAt, receiverRoot, mutationPath, place, givesUpReceiver, inout bindings,
        inout evidence);
      try requireNoChildTaskLoanForMutation(module, tree, receiverAt, bindings, receiverRoot,
        receiverRoot, "mutate");
      const liveView = liveViewBesides(read, receiverRoot, mutationPath, inout bindings);
      if (liveView.byteLength > 0) {
        const action = receiverMode == "move" ? "move" : "mutate";
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `cannot ${action} "${receiverRoot}" while view "${liveView}" is live`,
          tree.nodes[calleeIndex].line,
          tree.nodes[calleeIndex].column
        );
      }
    }
    const receiverAliasType = receiverIdentity > 0 || receiverAliasUnknown
      ? callAccessClassType(modules, moduleIndex, bindings, registeredReceiverRoot) : "";
    try registerCallAccess(
      module,
      tree,
      calleeIndex,
      inout accesses,
      registeredReceiverRoot,
      receiverPath,
      receiverIdentity,
      receiverAliasUnknown,
      receiverAliasType,
      receiverMode
    );
  }
  let accessIndex: usize = 0;
  // C variadic arguments past the fixed parameters are passed by value.
  while (accessIndex < argumentCount && accessIndex < signature.parameterTypes.length) {
    let nodeIndex = argumentNodes[accessIndex];
    // A Slice range borrows its receiver's storage for the call.
    if (stringStartsWith(signature.parameterTypes[accessIndex], "Slice<")) {
      match (sliceRangeReceiverNode(tree, nodeIndex)) {
        some(receiver) => nodeIndex = receiver;
        none => {}
      }
    }
    const root = expressionStorageRootName(tree, nodeIndex);
    let capability = signature.parameterModes[accessIndex].copyBytes(
      0,
      signature.parameterModes[accessIndex].byteLength
    );
    if (
      capability == "value"
      && stringStartsWith(signature.parameterTypes[accessIndex], "Slice<")
    ) capability = "in";
    if (
      capability == "value" && root.byteLength > 0
      && valueArgumentCopies(modules, moduleIndex, tree, nodeIndex, bindings, signature,
        initialSubstitutions, accessIndex)
    ) {
      accessIndex = accessIndex + 1;
      continue;
    }
    let accessIdentity = valueBindingClassAlias(bindings, root);
    // Indexing a value-owned collection reads that collection, not every
    // sibling field of its aggregate. Reuse the typed storage proof: dynamic
    // elements still overlap, and traversing shared identity stays conservative.
    const accessPath = tree.nodes[nodeIndex].kind == ExpressionKind.indexExpression
      ? expressionOwnedMutationPath(module, modules, moduleIndex, tree, nodeIndex, bindings, false)
      : expressionDirectFieldPath(tree, nodeIndex);
    const projectedIdentity = directAggregateClassAliasNodeIdentity(
      tree,
      nodeIndex,
      bindings
    );
    const accessAliasUnknown = projectedIdentity == 0
      && directAggregateClassAliasNodeMayAlias(
        module, modules, moduleIndex,
        tree,
        nodeIndex,
        bindings
      );
    let registeredRoot = root.copyBytes(0, root.byteLength);
    if (projectedIdentity > 0 || accessAliasUnknown) {
      accessIdentity = projectedIdentity;
      registeredRoot = accessPath.copyBytes(0, accessPath.byteLength);
    }
    if (
      root.byteLength > 0
      && (capability == "inout" || capability == "out" || capability == "move")
    ) {
      const mutationPath = capability == "inout"
        ? accessPath.copyBytes(0, accessPath.byteLength)
        : root.copyBytes(0, root.byteLength);
      const givesWhole = capability != "inout" || projectedFieldCount(tree, nodeIndex) == 0;
      recordVariableChange(tree, nodeIndex, root, mutationPath, mutationPath, givesWhole, inout bindings,
        inout evidence);
      // A spawned inout borrow is checked as the child's loan instead.
      const childLoan = spawnedCall && capability == "inout";
      if (!childLoan) {
        const action = capability == "move" ? "move" : "mutate";
        try requireNoChildTaskLoanForMutation(module, tree, argumentDiagnosticNode(tree, nodeIndex),
          bindings, root, mutationPath, action);
      }
      const liveView = childLoan ? "" : liveViewBesides(read, root, mutationPath, inout bindings);
      if (liveView.byteLength > 0) {
        const action = capability == "move" ? "move" : "mutate";
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `cannot ${action} "${mutationPath}" while view "${liveView}" is live`,
          tree.nodes[nodeIndex].line,
          tree.nodes[nodeIndex].column
        );
      }
    }
    const accessAliasType = accessIdentity > 0 || accessAliasUnknown
      ? callAccessClassType(modules, moduleIndex, bindings, registeredRoot) : "";
    try registerCallAccess(
      module,
      tree,
      nodeIndex,
      inout accesses,
      registeredRoot,
      accessPath,
      accessIdentity,
      accessAliasUnknown,
      accessAliasType,
      capability
    );
    accessIndex = accessIndex + 1;
  }
  // A closure literal lent to a proven non-escaping callback parameter of a Z
  // callee runs only during this call, on the caller's executor, so its body
  // gets the caller's executor proof. Keyed by the literal: closures nested in
  // it gain nothing.
  const callerExecutor = currentExecutorContext(bindings);
  if (
    callerExecutor.byteLength > 0
    && (callKind == "function" || callKind == "method" || callKind == "staticMethod" || callKind == "constructor")
    && !(targetModuleIndex < modules.length
      && targetSymbolIndex < modules[targetModuleIndex].symbols.length
      && modules[targetModuleIndex].symbols[targetSymbolIndex].foreignHeader.byteLength > 0)
  ) {
    for (const parameter of signature.nonEscapingParameters) {
      if (parameter < argumentNodes.length
        && tree.nodes[argumentNodes[parameter]].kind == ExpressionKind.closureExpression) {
        addValueBinding(inout bindings,
          `__z_native_inherited_callback_executor_${tree.nodes[argumentNodes[parameter]].offset}`,
          callerExecutor);
      }
    }
  }
  // So does one given to a C function that calls it during the call, or whose
  // contract says `thread caller`: it runs and is released on this thread.
  if (
    targetModuleIndex < modules.length
    && targetSymbolIndex < modules[targetModuleIndex].symbols.length
    && modules[targetModuleIndex].symbols[targetSymbolIndex].foreignHeader.byteLength > 0
  ) {
    for (const argument of modules[targetModuleIndex].symbols[targetSymbolIndex].foreignArguments) {
      if (argument.source >= argumentNodes.length || argument.source >= signature.parameterModes.length) continue;
      const closure = view tree.nodes[argumentNodes[argument.source]];
      if (closure.kind != ExpressionKind.closureExpression) continue;
      const staysHere = argument.kind == "callbackAdapter"
        ? argument.thread == "caller"
        : argument.kind == "callbackDirect" && signature.parameterModes[argument.source] == "in";
      if (staysHere && callerExecutor.byteLength > 0) {
        addValueBinding(inout bindings, `__z_native_inherited_callback_executor_${closure.offset}`, callerExecutor);
      }
      if (argument.calledOnce) addValueBinding(inout bindings, `__z_native_called_once_${closure.offset}`, "true");
    }
  }
  // And one that a COM call wraps in an object, which only this thread may use.
  if (callerExecutor.byteLength > 0) {
    for (const handler of signature.comCall.handlers) {
      if (handler.argument >= argumentNodes.length) continue;
      const closure = view tree.nodes[argumentNodes[handler.argument]];
      if (closure.kind == ExpressionKind.closureExpression) {
        addValueBinding(inout bindings, `__z_native_inherited_callback_executor_${closure.offset}`, callerExecutor);
      }
    }
  }
  let substitutions = copyValueBindings(initialSubstitutions);
  let explicitTypeArguments = false;
  match (explicitCallTypeArguments(tree, calleeIndex)) {
    some(explicit) => {
      explicitTypeArguments = true;
      if (explicit.arguments.length != signature.typeParameters.length) {
        throw genericCallError(
          module,
          tree,
          calleeIndex,
          `${functionName} expects ${signature.typeParameters.length} type argument(s), received ${explicit.arguments.length}`
        );
      }
      let typeIndex: usize = 0;
      while (typeIndex < signature.typeParameters.length) {
        addValueBinding(
          inout substitutions,
          signature.typeParameters[typeIndex],
          explicit.arguments[typeIndex]
        );
        typeIndex = typeIndex + 1;
      }
    }
    none => {
      let expectedType = contextualExpectedType(bindings, tree, callIndex);
      if (signature.comCall.asks) {
        // Every such call throws, so its result goes through a `try`.
        let outer: usize = 0;
        while (expectedType.byteLength == 0 && outer < tree.nodes.length) {
          if (tree.nodes[outer].kind == ExpressionKind.tryExpression && tree.nodes[outer].children[0] == callIndex) {
            expectedType = contextualExpectedType(bindings, tree, outer);
          }
          outer = outer + 1;
        }
        // The interface is asked for also where the result may be missing.
        if (isNullableTypeName(expectedType) && !isNullableTypeName(signature.returnType)) {
          expectedType = nullableTargetType(expectedType);
        }
      }
      if (expectedType.byteLength > 0) {
        try bindGenericType(
          module,
          modules,
          moduleIndex,
          tree,
          calleeIndex,
          functionName,
          signature.returnType,
          expectedType,
          signature.typeParameters,
          inout substitutions
        );
      }
    }
  }
  let valueTypeParameters = Array<String>();
  for (const typeParameter of signature.typeParameters) {
    const substituted = valueBindingType(substitutions, typeParameter);
    if (substituted.byteLength == 0) {
      valueTypeParameters.push(typeParameter.copyBytes(0, typeParameter.byteLength));
    }
  }
  let argumentTypes = Array<String>();
  const firstChange = evidence.variableChanges.length;
  let argumentIndex: usize = 0;
  while (argumentIndex < argumentCount) {
    const nodeIndex = argumentNodes[argumentIndex];
    if (argumentIndex >= signature.parameterTypes.length) {
      argumentTypes.push(try inferCVariadicArgumentType(
        module, modules, moduleIndex, arena, tree, nodeIndex, functionName,
        inout bindings, inout evidence
      ));
      argumentIndex = argumentIndex + 1;
      continue;
    }
    const mode = signature.parameterModes[argumentIndex].copyBytes(
      0,
      signature.parameterModes[argumentIndex].byteLength
    );
    const access = expressionCapabilityAccess(tree, nodeIndex);
    if (mode == "in" && tree.nodes[nodeIndex].kind == ExpressionKind.memberExpression
      && tree.nodes[nodeIndex].value == "none" && tree.nodes[nodeIndex].children.length == 1) {
      const qualifier = tree.nodes[nodeIndex].children[0];
      const qualifierBinding = valueBindingType(bindings, "Option");
      // A named function's or instance method's concrete `Option<T>`
      // parameter is the context, as in Stage 0; a callable value, a static
      // method, or an unsettled type parameter supplies none yet.
      let parameterContext = callKind == "function" || callKind == "method";
      if (parameterContext) {
        const parameterType = transparentTypeName(modules, moduleIndex, signature.parameterTypes[argumentIndex]);
        match (genericTypeShape(parameterType)) {
          some(shape) => parameterContext = shape.base == "Option" && shape.arguments.length == 1;
          none => parameterContext = false;
        }
        for (const unsettled of valueTypeParameters) {
          if (typeMentionsParameter(parameterType, unsettled)) parameterContext = false;
        }
      }
      if (!parameterContext
        && tree.nodes[qualifier].kind == ExpressionKind.identifierExpression
        && tree.nodes[qualifier].value == "Option"
        && qualifierBinding.byteLength == 0
        && moduleSymbolIndex(modules[moduleIndex], "Option") >= modules[moduleIndex].symbols.length) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "Option.none requires a contextual Option<T> type; bind a typed local before borrowing it",
          tree.nodes[nodeIndex].line,
          tree.nodes[nodeIndex].column
        );
      }
    }
    let bindingName = "";
    const bindingIndex = expressionCapabilityBindingIndex(tree, nodeIndex);
    if (access.byteLength > 0) {
      bindingName = identifierLookupName(tree.nodes[bindingIndex].value);
    }
    try requireAsyncBorrowStorage(module, tree, callIndex, nodeIndex, suspends, mode);
    if (mode == "out" || mode == "inout") {
      if (
        access != mode
        || (mode == "out" && projectedFieldCount(tree, nodeIndex) > 0)
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `"${functionName}" requires ${mode} <mutable binding> for parameter ${argumentIndex + 1}`,
          tree.nodes[nodeIndex].line,
          tree.nodes[nodeIndex].column
        );
      }
      const capabilityOwnerType = valueBindingType(bindings, bindingName);
      const ownedClassProjection = projectedFieldCount(tree, nodeIndex) > 0
        && typeIsClassReference(
          module,
          modules,
          moduleIndex,
          capabilityOwnerType
        )
        && !valueBindingIsBorrowed(bindings, bindingName);
      // An argument with no binding at its root, such as an indexed element,
      // has no name to report: it is not a mutable binding at all.
      if (bindingName.byteLength == 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `"${functionName}" requires ${mode} <mutable binding> for parameter ${argumentIndex + 1}`,
          tree.nodes[bindingIndex].line,
          tree.nodes[bindingIndex].column
        );
      }
      if (
        !valueBindingIsMutable(bindings, bindingName)
        && !ownedClassProjection
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `${mode} argument "${bindingName}" requires a mutable let binding`,
          tree.nodes[bindingIndex].line,
          tree.nodes[bindingIndex].column
        );
      }
      if (mode == "inout") {
        if (projectedFieldCount(tree, nodeIndex) > 0) {
          try requireProjectedCapabilityValuePath(
            module,
            modules,
            moduleIndex,
            tree,
            nodeIndex,
            bindings,
            true
          );
          if (suspends) {
            try requireAsyncFieldBorrowPath(module, modules, moduleIndex, tree, callIndex, nodeIndex, bindings);
          }
        }
        const initialization = valueBindingInitialization(bindings, bindingName);
        if (initialization != NativeInitializationState.initialized) {
          const message = initialization == NativeInitializationState.uninitialized
            ? `inout argument "${bindingName}" must be initialized before the call`
            : `inout argument "${bindingName}" may be uninitialized on another control-flow path`;
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            message,
            tree.nodes[bindingIndex].line,
            tree.nodes[bindingIndex].column
          );
        }
        if (valueBindingOwnership(bindings, bindingName) != NativeOwnershipState.available) {
          throw movedValueError(
            module, modules, moduleIndex, bindings, bindingName, "use",
            tree.nodes[bindingIndex].line, tree.nodes[bindingIndex].column, bindingName.byteLength
          );
        }
      }
      let bindingType = valueBindingType(bindings, bindingName);
      if (mode == "inout" && projectedFieldCount(tree, nodeIndex) > 0) {
        bindingType = try inferExpressionNodeTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          nodeIndex,
          signature.parameterTypes[argumentIndex],
          inout bindings,
          inout evidence
        );
      }
      if (mode == "out" && bindingType.byteLength == 0) {
        bindingType = settledContextualType(
          signature.parameterTypes[argumentIndex],
          signature.typeParameters,
          substitutions
        );
        if (bindingType.byteLength > 0) {
          setValueBindingType(inout bindings, bindingName, bindingType);
          recordInferredOutBinding(
            modules,
            moduleIndex,
            arena,
            bindingName,
            tree.nodes[bindingIndex].offset,
            bindingType,
            inout evidence
          );
        }
      }
      if (spawnedCall) {
        try recordChildTaskCapabilityLoan(module, tree, nodeIndex, spawnNode, mode, bindingName,
          inout bindings);
      }
      argumentTypes.push(move bindingType);
    } else {
      if (access.byteLength > 0 && !(mode == "in" && access == "in")) {
        const expectation = mode == "in" ? "an immutable borrow" : "an owned value parameter";
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `${access} is not valid for ${expectation}`,
          tree.nodes[nodeIndex].line,
          tree.nodes[nodeIndex].column
        );
      }
      const expectedArgumentType = settledContextualType(
        signature.parameterTypes[argumentIndex],
        signature.typeParameters,
        substitutions
      );
      const inferredNode = access == "in" && projectedFieldCount(tree, nodeIndex) == 0
        ? bindingIndex
        : nodeIndex;
      if (access == "in" && projectedFieldCount(tree, nodeIndex) > 0) {
        try requireProjectedCapabilityValuePath(
          module,
          modules,
          moduleIndex,
          tree,
          nodeIndex,
          bindings,
          false
        );
      }
      let inferenceExpectedType = expectedArgumentType.copyBytes(
        0,
        expectedArgumentType.byteLength
      );
      if (inferenceExpectedType.byteLength == 0
        && tree.nodes[inferredNode].kind == ExpressionKind.closureExpression) {
        // A closure that settles a type parameter is still checked against the
        // rest of its function type (arity, modes, executor); each unsettled
        // position is the closure's own.
        let partialSubstitutions = copyValueBindings(substitutions);
        for (const typeParameter of signature.typeParameters) {
          const settled = valueBindingType(substitutions, typeParameter);
          if (settled.byteLength == 0) {
            addValueBinding(inout partialSubstitutions, typeParameter, "__z_native_infer_return");
          }
        }
        const partialType = substituteGenericType(signature.parameterTypes[argumentIndex], partialSubstitutions);
        const partialShape = transparentTypeName(modules, moduleIndex, partialType);
        match (nativeFunctionSignature(partialShape)) {
          some(_) => inferenceExpectedType = move partialType;
          none => {}
        }
      }
      if (mode == "in" && !suspends
        && tree.nodes[inferredNode].kind == ExpressionKind.closureExpression) {
        inferenceExpectedType = nativeBorrowedCallbackType(
          modules, moduleIndex, inferenceExpectedType
        );
      }
      if (mode == "in" && tree.nodes[inferredNode].kind == ExpressionKind.identifierExpression) {
        const inferredName = identifierLookupName(tree.nodes[inferredNode].value);
        const inferredBindingType = valueBindingType(bindings, inferredName);
        if (stringStartsWith(inferredBindingType, "view ")) {
          const viewTarget = inferredBindingType.copyBytes(
            5,
            inferredBindingType.byteLength
          );
          let acceptsView = equivalentTypes(
            modules,
            moduleIndex,
            expectedArgumentType,
            viewTarget
          );
          for (const typeParameter of valueTypeParameters) {
            if (expectedArgumentType == typeParameter) acceptsView = true;
          }
          if (acceptsView) inferenceExpectedType = move inferredBindingType;
        }
      }
      let inlineClosureCaptures = Array<String>();
      if (tree.nodes[nodeIndex].kind == ExpressionKind.closureExpression) {
        inlineClosureCaptures = closureCaptureNames(
          arena,
          tree,
          nodeIndex,
          bindings
        );
        // Expected-type inference runs against a copied flow-state array.
        // Predeclare capture evidence so its updated mode is copied back into
        // the enclosing call's bindings after the closure body is checked.
        for (const capture of inlineClosureCaptures) {
          const captureEvidenceName = closureCaptureEvidenceBindingName(
            tree.nodes[nodeIndex].offset,
            capture
          );
          const captureEvidence = valueBindingType(
            bindings,
            captureEvidenceName
          );
          if (captureEvidence.byteLength == 0) {
            addValueBinding(inout bindings, captureEvidenceName, "in");
          }
        }
      }
      if (stringStartsWith(signature.parameterTypes[argumentIndex], "Slice<")) {
        match (sliceRangeReceiverNode(tree, inferredNode)) {
          some(_) => {
            const rangeMarker = sliceRangeArgumentBindingName(tree.nodes[inferredNode].offset);
            addValueBinding(inout bindings, rangeMarker, "argument");
          }
          none => {}
        }
      }
      const argumentType = try inferExpressionNodeTypeExpected(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        inferredNode,
        inferenceExpectedType,
        inout bindings,
        inout evidence
      );
      if (suspends && mode == "in" && (evidence.functionValueReads.has(tree.nodes[inferredNode].offset)
        || functionGainsThrows(modules, moduleIndex, signature.parameterTypes[argumentIndex], argumentType))) {
        throw codedModuleResolutionError(
          ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
          "an async immutable borrow requires named storage in this task-frame tier; bind this function value to a const of the parameter's type first",
          tree.nodes[nodeIndex].line, tree.nodes[nodeIndex].column, 1
        );
      }
      if (suspends && access == "in" && projectedFieldCount(tree, nodeIndex) > 0) {
        try requireAsyncFieldBorrowPath(module, modules, moduleIndex, tree, callIndex, nodeIndex, bindings);
      }
      if (spawnedCall && (mode == "in" || stringStartsWith(signature.parameterTypes[argumentIndex], "Slice<"))) {
        try recordChildTaskBorrowLoan(module, modules, moduleIndex, tree, callIndex, nodeIndex, spawnNode,
          mode == "in", inout bindings);
      }
      // Z declarations and std functions only: a foreign callee's `in` is its
      // own contract, and console formats its arguments by value.
      if (
        mode == "in"
        && (callKind == "function" || callKind == "method" || callKind == "staticMethod" || callKind == "constructor"
          || (callKind == "standard" && !stringStartsWith(functionName, "console.")))
        && !(targetModuleIndex < modules.length
          && targetSymbolIndex < modules[targetModuleIndex].symbols.length
          && modules[targetModuleIndex].symbols[targetSymbolIndex].foreignHeader.byteLength > 0)
      ) {
        // A part of a text lies in storage with a name already.
        const lentPart = argumentType == "view String" && !suspends
          && tree.nodes[nodeIndex].kind == ExpressionKind.callExpression;
        if (!lentPart) {
          try requireStoredBorrowedArgument(module, modules, moduleIndex, tree, nodeIndex, functionName);
        }
      }
      if (mode == "in" && stringStartsWith(argumentType, "__z_native_function:borrowed ")) {
        let proven = false;
        for (const parameter of signature.nonEscapingParameters) {
          if (parameter == argumentIndex) proven = true;
        }
        if (!proven) throw codedModuleResolutionError(
          ModuleResolveErrorKind.typeMismatch, "Z0212", module.path,
          `borrowed callback cannot enter "${functionName}" without a proven non-escaping parameter; use a move closure with an owned environment`,
          tree.nodes[nodeIndex].line, tree.nodes[nodeIndex].column, 1
        );
      }
      if (tree.nodes[nodeIndex].kind == ExpressionKind.closureExpression) {
        for (const capture of inlineClosureCaptures) {
          const captureIdentity = valueBindingClassAlias(bindings, capture);
          if (captureIdentity == 0) continue;
          const captureEvidenceName = closureCaptureEvidenceBindingName(
            tree.nodes[nodeIndex].offset,
            capture
          );
          let captureMode = valueBindingType(
            bindings,
            captureEvidenceName
          );
          if (captureMode.byteLength == 0) captureMode = "in";
          const importedBlock = valueBindingType(bindings,
            `__z_native_objc_callback_executor_${tree.nodes[nodeIndex].offset}`);
          let captureAccesses = Array<NativeCallAccess>();
          for (const existingAccess of accesses) {
            // An imported Objective-C object argument passes shared native
            // identity, not exclusive Z-owned storage. A read-only block
            // capture may retain/read that same identity (e.g. a notification
            // filter). Keep writable captures and explicit capabilities under
            // the ordinary exclusivity checks, and do not relax Z calls.
            let sharedNativeRead = false;
            if (importedBlock.byteLength > 0
              && captureMode == "in" && existingAccess.capability == "value") {
              const accessType = valueBindingType(bindings, existingAccess.root);
              sharedNativeRead = typeIsNativeObjCReference(modules, moduleIndex, accessType);
            }
            captureAccesses.push(NativeCallAccess({
              root: existingAccess.root.copyBytes(
                0,
                existingAccess.root.byteLength
              ),
              path: existingAccess.path.copyBytes(
                0,
                existingAccess.path.byteLength
              ),
              aliasIdentity: existingAccess.aliasIdentity,
              aliasUnknown: existingAccess.aliasUnknown,
              aliasType: copy existingAccess.aliasType,
              capability: sharedNativeRead ? "in" : existingAccess.capability.copyBytes(
                0,
                existingAccess.capability.byteLength
              ),
            }));
          }
          const captureAliasType = callAccessClassType(modules, moduleIndex, bindings, capture);
          try registerCallAccess(
            module,
            tree,
            nodeIndex,
            inout captureAccesses,
            capture,
            capture,
            captureIdentity,
            false,
            captureAliasType,
            captureMode
          );
        }
      }
      if (
        mode == "value"
        && !stringStartsWith(signature.parameterTypes[argumentIndex], "Slice<")
      ) {
        if (typeIsClassReference(
          module,
          modules,
          moduleIndex,
          argumentType
        )) {
          try invalidateLocallyContainedClassNode(
            module,
            tree,
            nodeIndex,
            inout bindings
          );
        }
        try consumeOwnedExpressionNode(
          module,
          modules,
          moduleIndex,
          tree,
          nodeIndex,
          argumentType,
          false,
          inout bindings
        );
      }
      argumentTypes.push(argumentType);
    }
    let selectorArgument = false;
    for (const plan of evidence.objectiveCSelectors) {
      if (plan.targetOffset == tree.nodes[nodeIndex].offset || plan.offset == tree.nodes[nodeIndex].offset) selectorArgument = true;
    }
    if (selectorArgument) recordExpressionResolution(modules, moduleIndex, tree, nodeIndex, argumentTypes[argumentIndex], inout evidence);
    if (!explicitTypeArguments) {
      let genericArgumentType = argumentTypes[argumentIndex].copyBytes(
        0,
        argumentTypes[argumentIndex].byteLength
      );
      if (
        mode == "in"
        && stringStartsWith(genericArgumentType, "view ")
        && !stringStartsWith(signature.parameterTypes[argumentIndex], "view ")
      ) {
        genericArgumentType = genericArgumentType.copyBytes(
          5,
          genericArgumentType.byteLength
        );
      }
      try bindGenericType(
        module,
        modules,
        moduleIndex,
        tree,
        nodeIndex,
        functionName,
        signature.parameterTypes[argumentIndex],
        genericArgumentType,
        valueTypeParameters,
        inout substitutions
      );
    }
    argumentIndex = argumentIndex + 1;
  }
  const callsValue = callKind == "value";
  try applyCallClosures(module, modules, moduleIndex, tree, calleeIndex, functionName, callsValue,
    argumentNodes, argumentTypes, accesses, inout bindings, inout evidence);
  // console formats its arguments one after another, as a template does.
  const formats = stringStartsWith(functionName, "console.");
  let lentIndex: usize = 0;
  while (lentIndex + 1 < argumentCount && lentIndex < signature.parameterModes.length) {
    const lentMode = view signature.parameterModes[lentIndex];
    let lentNode = argumentNodes[lentIndex];
    const lendsSlice = stringStartsWith(signature.parameterTypes[lentIndex], "Slice<");
    if (lendsSlice) {
      match (sliceRangeReceiverNode(tree, lentNode)) {
        some(receiver) => lentNode = receiver;
        none => {}
      }
    }
    if (lentMode == "in" || lentMode == "inout" || lendsSlice) {
      try requireLentUnchanged(module, modules, moduleIndex, tree, lentNode, argumentNodes[lentIndex + 1],
        firstChange, "this call", formats, bindings, evidence);
    }
    lentIndex = lentIndex + 1;
  }
  // A bare `Option.none` has no type of its own to give, so a type parameter
  // only it could bind cannot be inferred.
  let argumentTypesKnown = true;
  let typedArgument: usize = 0;
  while (typedArgument < argumentTypes.length) {
    if (argumentTypes[typedArgument].byteLength == 0
      && !buildsOptionNone(tree, argumentNodes[typedArgument])) argumentTypesKnown = false;
    typedArgument = typedArgument + 1;
  }
  for (const typeParameter of signature.typeParameters) {
    const substituted = valueBindingType(substitutions, typeParameter);
    if (substituted.byteLength == 0) {
      // An argument native cannot type yet leaves the call untyped; a later
      // check reports that argument.
      if (!argumentTypesKnown) return "";
      if (signature.comCall.asks) throw genericCallError(module, tree, calleeIndex,
        `name the interface that "${functionName}" should give, as a type argument or as the type of its result`);
      throw genericCallError(
        module,
        tree,
        calleeIndex,
        `cannot infer type parameter "${typeParameter}" for "${functionName}"; specify explicit type arguments`
      );
    }
  }
  try requireGenericConstraints(
    module,
    modules,
    moduleIndex,
    tree,
    calleeIndex,
    functionName,
    signature.typeParameterConstraints,
    substitutions,
    bindings
  );
  let parameterIndex: usize = 0;
  while (
    parameterIndex < argumentTypes.length
    && parameterIndex < signature.parameterTypes.length
  ) {
    const expected = substituteGenericType(
      signature.parameterTypes[parameterIndex],
      substitutions
    );
    // A parameter the call makes `void` has no value to take.
    if (expected == "void") throw genericCallError(module, tree, argumentNodes[parameterIndex],
      "void is not a value type");
    if (signature.parameterModes[parameterIndex] == "inout" || signature.parameterModes[parameterIndex] == "out") {
      try requireVariableType(module, modules, moduleIndex, tree, argumentNodes[parameterIndex],
        signature.parameterModes[parameterIndex], expected, argumentTypes[parameterIndex], inout bindings);
      parameterIndex = parameterIndex + 1;
      continue;
    }
    let requiredExpected = expected.copyBytes(0, expected.byteLength);
    if (signature.parameterModes[parameterIndex] == "in" && !suspends
      && tree.nodes[argumentNodes[parameterIndex]].kind == ExpressionKind.closureExpression) {
      requiredExpected = nativeBorrowedCallbackType(
        modules, moduleIndex, requiredExpected
      );
    }
    if (
      signature.parameterModes[parameterIndex] == "in"
      && stringStartsWith(argumentTypes[parameterIndex], "view ")
    ) {
      const viewTarget = argumentTypes[parameterIndex].copyBytes(
        5,
        argumentTypes[parameterIndex].byteLength
      );
      if (equivalentTypes(modules, moduleIndex, expected, viewTarget)) {
        requiredExpected = argumentTypes[parameterIndex].copyBytes(
          0,
          argumentTypes[parameterIndex].byteLength
        );
      } else if (passesToC && isNullableTypeName(expected)) {
        // A borrowed handle passes where C takes the handle or NULL.
        const nullableTarget = nullableTargetType(expected);
        if (equivalentTypes(modules, moduleIndex, nullableTarget, viewTarget)) {
          requiredExpected = argumentTypes[parameterIndex].copyBytes(
            0,
            argumentTypes[parameterIndex].byteLength
          );
        }
      }
    }
    if (
      passesToC
      && signature.parameterModes[parameterIndex] == "in"
      && lendsForeignHandle(modules, moduleIndex, expected, argumentTypes[parameterIndex])
    ) {
      parameterIndex = parameterIndex + 1;
      continue;
    }
    if (
      passesToC
      && requiredExpected == "cstring"
      && (argumentTypes[parameterIndex] == "String" || argumentTypes[parameterIndex] == "view String")
    ) {
      parameterIndex = parameterIndex + 1;
      continue;
    }
    if (
      requiredExpected == "Slice<u8>"
      && argumentTypes[parameterIndex] == "embed.StaticBytes"
    ) {
      parameterIndex = parameterIndex + 1;
      continue;
    }
    try requireExpressionType(
      module,
      modules,
      moduleIndex,
      tree,
      argumentNodes[parameterIndex],
      requiredExpected,
      argumentTypes[parameterIndex],
      bindings
    );
    parameterIndex = parameterIndex + 1;
  }
  for (const invalidatedParameter of signature.invalidatesParameters) {
    if (invalidatedParameter >= argumentNodes.length) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `native invalidation through ${functionName} has no matching owner argument`,
        tree.nodes[callIndex].line,
        tree.nodes[callIndex].column
      );
    }
    const owner = expressionStorageRootName(
      tree,
      argumentNodes[invalidatedParameter]
    );
    if (owner.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `native invalidation through ${functionName} requires a named owner binding`,
        tree.nodes[argumentNodes[invalidatedParameter]].line,
        tree.nodes[argumentNodes[invalidatedParameter]].column
      );
    }
    const liveView = liveViewBindingForOwner(bindings, owner);
    if (liveView.byteLength > 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `cannot call "${functionName}" because it can invalidate views derived from "${owner}" while view "${liveView}" is live`,
        tree.nodes[argumentNodes[invalidatedParameter]].line,
        tree.nodes[argumentNodes[invalidatedParameter]].column
      );
    }
  }
  for (const lifetime of signature.invalidatesLifetimes) {
    const liveView = liveViewBindingForOwner(bindings, lifetime);
    if (liveView.byteLength > 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `cannot call "${functionName}" because it invalidates native lifetime "${lifetime}" while view "${liveView}" is live`,
        tree.nodes[callIndex].line,
        tree.nodes[callIndex].column
      );
    }
  }
  parameterIndex = 0;
  while (
    parameterIndex < argumentTypes.length
    && parameterIndex < signature.parameterModes.length
  ) {
    if (signature.parameterModes[parameterIndex] == "out") {
      const nodeIndex = argumentNodes[parameterIndex];
      const bindingIndex = tree.nodes[nodeIndex].children[0];
      const bindingName = identifierLookupName(tree.nodes[bindingIndex].value);
      setValueBindingInitialization(
        inout bindings,
        bindingName,
        NativeInitializationState.initialized
      );
      setValueBindingOwnership(
        inout bindings,
        bindingName,
        NativeOwnershipState.available
      );
    }
    parameterIndex = parameterIndex + 1;
  }
  let resultViewParameters = Array<usize>();
  match (in signature.viewParameter) {
    some(viewParameter) => resultViewParameters.push(viewParameter);
    none => {}
  }
  for (const viewParameter of signature.viewParameters) {
    let present = false;
    for (const existing of resultViewParameters) {
      if (existing == viewParameter) present = true;
    }
    if (!present) resultViewParameters.push(viewParameter);
  }
  let resultViewOwner = "";
  // A function whose texts are all literals.
  if (signature.returnType == "view String" && signature.viewParameters.length == 0
    && (callKind == "function" || callKind == "staticMethod")) resultViewOwner = ownerlessViewOwner();
  for (const viewParameter of resultViewParameters) {
    if (viewParameter >= argumentNodes.length) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `borrowed result from ${functionName} has no matching owner argument`,
        tree.nodes[callIndex].line,
        tree.nodes[callIndex].column
      );
    }
    if (viewParameter < argumentTypes.length && viewsText(argumentTypes[viewParameter])
      && !stringStartsWith(signature.returnType, "view ")
      && expressionIsTextPart(bindings, tree, argumentNodes[viewParameter])) {
      throw keptTextPartError(module, tree, argumentNodes[viewParameter], `the result of ${functionName}`);
    }
    // A literal is never freed, so a text found in it needs no owner.
    if (signature.returnType == "view String"
      && tree.nodes[argumentNodes[viewParameter]].kind == ExpressionKind.stringExpression) {
      if (resultViewOwner.byteLength == 0) resultViewOwner = ownerlessViewOwner();
      continue;
    }
    let owner = expressionStorageRootName(
      tree,
      argumentNodes[viewParameter]
    );
    if (signature.viewParameters.length > 0) {
      // A view lent on lends what it looks into: its own name may be done
      // with while the result is still read.
      const lentOwner = expressionViewOrigin(bindings, tree.nodes[argumentNodes[viewParameter]].offset);
      if (lentOwner.byteLength > 0) owner = copy lentOwner;
      else if (owner.byteLength > 0) {
        const inheritedOwner = valueBindingViewOwner(bindings, owner);
        if (inheritedOwner.byteLength > 0) owner = copy inheritedOwner;
      }
    }
    if (owner.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `owner-tied borrowed result from ${functionName} requires a named owner binding`,
        tree.nodes[argumentNodes[viewParameter]].line,
        tree.nodes[argumentNodes[viewParameter]].column
      );
    }
    resultViewOwner = viewOwnerIsOwnerless(resultViewOwner)
      ? copy owner
      : appendIndependentViewOwner(resultViewOwner, owner);
  }
  if (resultViewOwner.byteLength > 0) {
    setExpressionViewOrigin(
      inout bindings,
      tree.nodes[callIndex].offset,
      resultViewOwner
    );
  }
  let returnType = substituteGenericType(signature.returnType, substitutions);
  let errorType = "";
  if (signature.errorType.byteLength > 0) {
    errorType = substituteGenericType(signature.errorType, substitutions);
    match (throwingGeneratorHandleType(returnType, errorType)) {
      some(generatorType) => {
        returnType = generatorType;
      }
      none => {}
    }
  }
  // A call to a member of an overload set names the member by its emitted
  // name, which lowering and generic instances follow.
  const targetName = signature.overloadMember.byteLength > 0 ? copy signature.overloadMember : copy functionName;
  if (omitsDefaults) {
    try recordDefaultArguments(module, modules, tree, callIndex, targetModuleIndex, targetSymbolIndex,
      callKind, functionName, targetName, signature, argumentCount, substitutions, inout evidence);
  }
  if (callKind == "value") evidence.valueCalls.add(tree.nodes[callIndex].offset);
  if (callKind != "value") {
    const callableTypeParameterCount = declaredCallableTypeParameterCount(
      modules,
      targetModuleIndex,
      targetSymbolIndex,
      callKind,
      targetName,
      signature.typeParameters.length
    );
    recordCallResolution(
      tree,
      callIndex,
      targetModuleIndex,
      targetSymbolIndex,
      callKind,
      targetName,
      signature,
      callableTypeParameterCount,
      substitutions,
      receiverMode,
      returnType,
      errorType,
      inout evidence
    );
    if (signature.comCall.asks) {
      const asked = valueBindingType(substitutions, signature.typeParameters[0]);
      const recorded = evidence.callResolutions.length - 1;
      evidence.callResolutions[recorded].comCall.identity = try askedInterfaceIdentity(
        module, modules, moduleIndex, tree, calleeIndex, functionName, asked);
      // The id says it all: C has one such function, not an instance for each type.
      evidence.callResolutions[recorded].typeParameters = Array<String>();
      evidence.callResolutions[recorded].typeArguments = Array<String>();
      evidence.callResolutions[recorded].callableTypeParameterCount = 0;
    }
  }
  if (signature.asynchronous) {
    match (genericTypeShape(returnType)) {
      some(generic) => {
        if (generic.base == "AsyncGenerator") return returnType;
      }
      none => {}
    }
    return pendingAsyncCallType(returnType, errorType);
  }
  if (errorType.byteLength > 0) {
    match (throwingGeneratorHandleType(returnType, errorType)) {
      some(generatorType) => return generatorType;
      none => {}
    }
    return pendingThrowingCallType(returnType, errorType);
  }
  return returnType;
}

// Records the defaults a call leaves off, once per call: lowering adds a call
// of each default's hidden function as the missing argument.
function recordDefaultArguments(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  in tree: ExpressionTree,
  callIndex: usize,
  targetModuleIndex: usize,
  targetSymbolIndex: usize,
  in callKind: String,
  in functionName: String,
  in targetName: String,
  in signature: ModuleFunctionSignature,
  argumentCount: usize,
  in substitutions: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const endOffset = tree.nodes[callIndex].endOffset;
  if (endOffset == 0) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    `this call of ${functionName} must pass every argument`, tree.nodes[callIndex].line, tree.nodes[callIndex].column);
  for (const recorded of evidence.defaultArguments) {
    if (recorded.endOffset == endOffset) return;
  }
  if (targetModuleIndex >= modules.length || targetSymbolIndex >= modules[targetModuleIndex].symbols.length) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `${functionName} lost its declaration`, tree.nodes[callIndex].line, tree.nodes[callIndex].column);
  }
  // A member of an overload set names its helpers with its emitted name.
  const declared = overloadMemberName(modules[targetModuleIndex].symbols[targetSymbolIndex]);
  let ownerName = "";
  let name = copy declared;
  if (callKind != "function") {
    ownerName = copy declared;
    let dot: usize = 0;
    let index: usize = 0;
    while (index < targetName.byteLength) {
      if (targetName.byteAt(index) == 46) dot = index + 1;
      index = index + 1;
    }
    name = targetName.copyBytes(dot, targetName.byteLength);
  }
  let helpers = Array<String>();
  let types = Array<String>();
  let parameterIndex = argumentCount;
  while (parameterIndex < signature.parameterTypes.length) {
    // The default's value is a temporary, and an async borrow needs storage
    // that outlives the call's suspension, as a literal argument does.
    if (signature.asynchronous && signature.parameterModes[parameterIndex] == "in") {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `an async immutable borrow requires named storage in this task-frame tier; pass parameter ${parameterIndex + 1} of ${functionName}`,
        tree.nodes[callIndex].line, tree.nodes[callIndex].column, 1);
    }
    helpers.push(parameterDefaultHelperName(targetModuleIndex, ownerName, name, parameterIndex));
    types.push(substituteGenericType(signature.parameterTypes[parameterIndex], substitutions));
    parameterIndex = parameterIndex + 1;
  }
  evidence.defaultArguments.push(ModuleDefaultArguments({ endOffset, helpers, types }));
}

function inferUnclassifiedCallArguments(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  in children: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let argumentTypes = Array<String>();
  let argumentIndex: usize = 1;
  while (argumentIndex < children.length) {
    const nodeIndex = children[argumentIndex];
    let awaitsForeignContext = false;
    if (tree.nodes[nodeIndex].kind == ExpressionKind.closureExpression) {
      let bodyKind = "expression";
      let returnType = "";
      if (tree.nodes[nodeIndex].labels.length > 0) {
        returnType = tree.nodes[nodeIndex].labels[0].copyBytes(
          0,
          tree.nodes[nodeIndex].labels[0].byteLength
        );
      }
      if (tree.nodes[nodeIndex].labels.length > 2) {
        bodyKind = tree.nodes[nodeIndex].labels[2].copyBytes(
          0,
          tree.nodes[nodeIndex].labels[2].byteLength
        );
      }
      if (bodyKind == "block" && returnType.byteLength == 0) {
        awaitsForeignContext = true;
      }
      for (const child of tree.nodes[nodeIndex].children) {
        if (
          tree.nodes[child].kind == ExpressionKind.closureParameterExpression
          && tree.nodes[child].labels[1].byteLength == 0
        ) awaitsForeignContext = true;
      }
    }
    if (awaitsForeignContext) {
      // Imported C/Objective-C/C++/Swift declarations are deliberately absent
      // from the stage-1 source-module graph. Stage 0 remains authoritative for
      // contextual closure typing at that boundary, so the native resolver must
      // defer instead of inventing a missing-type diagnostic.
      argumentTypes.push("");
      argumentIndex = argumentIndex + 2;
      continue;
    }
    // So does an object literal such as an `objc.bind` protocol descriptor:
    // its type comes from the unclassified callee.
    if (tree.nodes[nodeIndex].kind == ExpressionKind.objectExpression) {
      argumentTypes.push("");
      argumentIndex = argumentIndex + 1;
      continue;
    }
    const argumentType = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      nodeIndex,
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(
      module,
      tree,
      nodeIndex,
      argumentType
    );
    // Lowering emits a closure through its checked function type, such as an
    // objc.connect action; record it so that type is generated.
    if (
      tree.nodes[nodeIndex].kind == ExpressionKind.closureExpression
      && argumentType.byteLength > 0
    ) recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      nodeIndex,
      argumentType,
      inout evidence
    );
    if (
      tree.nodes[nodeIndex].kind == ExpressionKind.argumentReferenceExpression
      && tree.nodes[nodeIndex].value == "out"
      && tree.nodes[nodeIndex].children.length == 1
    ) {
      const bindingIndex = tree.nodes[nodeIndex].children[0];
      const bindingName = identifierLookupName(tree.nodes[bindingIndex].value);
      setValueBindingInitialization(
        inout bindings,
        bindingName,
        NativeInitializationState.initialized
      );
      setValueBindingOwnership(
        inout bindings,
        bindingName,
        NativeOwnershipState.available
      );
    }
    argumentTypes.push(argumentType);
    argumentIndex = argumentIndex + 1;
  }
}

function isIntegerConstructionSource(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  if (isIntegerTypeName(typeName) || isFloatTypeName(typeName)) return true;
  match (typeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
      ) {
        some(signature) => {
          return signature.foreignNativeName.byteLength > 0
            && isIntegerTypeName(signature.foreignUnderlyingType);
        }
        none => {}
      }
    }
    none => {}
  }
  return false;
}

// A callable's function type when it is read as a value.
function functionValueTypeName(in callable: ModuleFunctionSignature): String {
  if (callable.executorAffinity != "thread.main") return nativeFunctionTypeName(callable);
  let value = copy callable;
  value.threadContract = "thread.main";
  value.executorAffinity = "";
  return nativeFunctionTypeName(value);
}

// The function type of a module function read as a value, named from
// `moduleIndex`.
function callableSymbolTypeName(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in location: ModuleSymbolLocation
): Option<String> {
  match (in modules[location.moduleIndex].symbols[
    location.symbolIndex
  ].functionSignature) {
    some(signature) => {
      const callableSignature = rebaseModuleFunctionSignature(
        modules,
        location.moduleIndex,
        moduleIndex,
        signature
      );
      return Option.some(functionValueTypeName(callableSignature));
    }
    none => {}
  }
  return Option<String>.none;
}

function functionTypeReturnsText(in typeName: String): boolean {
  return match (nativeFunctionSignature(typeName)) {
    some(signature) => signature.returnType == "view String";
    none => false;
  };
}

// A caller ties the text it gets to the inputs that the function's `return`
// names. A function type has no `return` to read.
function returnedTextValueError(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in spelled: String
): ModuleResolveError {
  return codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0206", module.path,
    `${spelled} returns a view String, so it can't be used as a function value: its type wouldn't say which text the view looks into`,
    tree.nodes[index].line, tree.nodes[index].column, 1);
}

// A function named by `index` read as a value, bare or through a namespace
// (`util.plain`): its function type, with an overload set's member chosen by
// the expected type. None when the name is not a function.
function inferFunctionValueType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in spelled: String,
  inout evidence: ModuleSemanticEvidence
): Option<String> throws ModuleResolveError {
  const offset = tree.nodes[index].offset;
  match (callableSymbolLocation(modules, moduleIndex, tree, index, bindings)) {
    some(found) => {
      let location = ModuleSymbolLocation({ moduleIndex: found.moduleIndex, symbolIndex: found.symbolIndex });
      if (modules[found.moduleIndex].symbols[found.symbolIndex].overloaded) {
        location = try selectFunctionValue(module, modules, moduleIndex, tree, index, bindings, found, spelled);
        evidence.overloadValueChoices.set(offset, location.symbolIndex);
      }
      match (callableSymbolTypeName(modules, moduleIndex, location)) {
        some(callableType) => {
          if (functionTypeReturnsText(callableType)) throw returnedTextValueError(module, tree, index, spelled);
          try requireFunctionValueContext(module, tree, index, bindings, spelled, callableType, inout evidence);
          evidence.functionValueReads.add(offset);
          return Option.some(move callableType);
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<String>.none;
}

// A `@thread(main)` function is read as a value only where it could be called.
function requireFunctionValueContext(
  in module: ParsedModule,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  in spelled: String,
  in callableType: String,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  match (nativeFunctionSignature(callableType)) {
    some(signature) => {
      const requiredExecutor = signature.threadContract == "thread.main" ? "thread.main" : "";
      try requireMainExecutorContext(module, tree, index, bindings, requiredExecutor, `function value "${spelled}"`, inout evidence);
    }
    none => {}
  }
}

// `Type.m` read as a value where `Type` is an Objective-C class, imported or
// written in Z, and `m` is not a class property: a method named without its
// call, or no member at all.
function requireObjectiveCClassValue(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize
): void throws ModuleResolveError {
  const typeName = typeExpressionName(tree, tree.nodes[index].children[0]);
  const name = identifierLookupName(tree.nodes[index].value);
  const spelled = `${typeName}.${name}`;
  let objectiveC = false;
  let owner = copy typeName;
  while (owner.byteLength > 0) {
    let superclass = "";
    match (inferredTypeSymbolLocation(modules, moduleIndex, owner)) {
      some(location) => {
        const kind = match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
          some(signature) => copy signature.foreignKind;
          none => "";
        };
        if (kind == "objcInterface" || kind == "objcSubclass") {
          objectiveC = true;
          superclass = objectiveCSuperclass(modules, moduleIndex, owner, location);
        }
      }
      none => {}
    }
    if (!objectiveC) return;
    const methods = namedMethodShapes(modules, moduleIndex, owner, name, true, false);
    if (methods.length > 0) {
      let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `${spelled} is a class method and has to be called`, tree.nodes[index].line, tree.nodes[index].column);
      error.help = `call it: ${spelled}(...)`;
      for (const method of methods) {
        if (method.signature.parameterTypes.length == 0) error.help = `call it: ${spelled}()`;
      }
      throw error;
    }
    owner = move superclass;
  }
  if (typeName.byteLength > 0) {
    throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
      `type ${typeName} has no class property ${name}`, tree.nodes[index].line, tree.nodes[index].column);
  }
}

// `Type.m` read as a value: a static method's function type, with an overload
// set's member chosen by the expected type. "" when the name before the dot is
// not a struct or class written in Z.
function inferStaticMethodValueType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const typeName = typeExpressionName(tree, tree.nodes[index].children[0]);
  if (typeName.byteLength == 0) return "";
  const location = match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(found) => found;
    none => return "";
  };
  const owner = view modules[location.moduleIndex].symbols[location.symbolIndex];
  if (owner.kind != ModuleSymbolKind.structSymbol && owner.kind != ModuleSymbolKind.classSymbol) return "";
  let declared = Array<ModuleMethodSignature>();
  let genericOwner = false;
  let nativeSubclass = false;
  match (in owner.typeSignature) {
    some(signature) => {
      nativeSubclass = signature.foreignKind == "objcSubclass";
      if (!nativeSubclass && (owner.foreignHeader.byteLength > 0 || signature.foreignKind.byteLength > 0)) return "";
      declared = copy signature.methods;
      genericOwner = signature.typeParameters.length > 0;
    }
    none => return "";
  }
  const name = identifierLookupName(tree.nodes[index].value);
  const spelled = `${typeName}.${name}`;
  const line = tree.nodes[index].line;
  const column = tree.nodes[index].column;
  const offset = tree.nodes[index].offset;
  const methods = namedMethodShapes(modules, moduleIndex, typeName, name, true, false);
  if (methods.length == 0) {
    const instanceMethods = namedMethodShapes(modules, moduleIndex, typeName, name, false, false);
    // Its Objective-C superclass may have the member.
    if (nativeSubclass && instanceMethods.length == 0) return "";
    let error = resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
      `type ${typeName} has no static member ${name}`, line, column);
    if (instanceMethods.length > 0) {
      error.help = `${name} is an instance method; a closure can call it on a value`;
    }
    throw error;
  }
  // A generic body's own check chose this value's member; an instance of the
  // body reads the same one.
  let recorded = declared.length;
  match (staticMethodValueAt(modules[moduleIndex].semanticEvidence, offset)) {
    some(value) => recorded = value.methodIndex;
    none => {}
  }
  let places = Array<usize>();
  let members = Array<OverloadMember>();
  let position: usize = 0;
  while (position < methods.length) {
    const method = view methods[position];
    if (methodVisible(modules, moduleIndex, tree, index, bindings, method)
      && (recorded >= declared.length || recorded == method.methodIndex)) {
      let callable = copy method.signature;
      callable.executorAffinity = methodExecutorAffinity(modules, method);
      let shown = copy declared[method.methodIndex].signature;
      shown.executorAffinity = copy callable.executorAffinity;
      places.push(position);
      members.push(OverloadMember({
        moduleIndex: location.moduleIndex,
        symbolIndex: location.symbolIndex,
        line: method.line,
        column: method.column,
        display: overloadValueDisplay(modules, location.moduleIndex, `${owner.name}.${name}`, shown),
        callable,
        substitutions: Array<NativeValueBinding>(),
      }));
    }
    position = position + 1;
  }
  if (members.length == 0) try requireVisibleMethod(module, modules, moduleIndex, tree, index, bindings, methods[0]);
  // Z has no generic function values, and nothing here says which instance.
  if (genericOwner
    || (members.length == 1 && members[0].callable.typeParameters.length > 0)) {
    const kind = genericOwner ? "a static method of a generic type" : "a generic static method";
    let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `${kind} cannot be read as a function value`, line, column);
    const base = match (genericTypeShape(typeName)) {
      some(generic) => copy generic.base;
      none => copy typeName;
    };
    error.help = `a closure can call it, as in (value) => ${base}.${name}(value)`;
    throw error;
  }
  let chosen: usize = 0;
  if (members.length > 1) {
    chosen = try selectOverloadValue(module, modules, moduleIndex, tree, index, bindings, spelled, members);
  }
  const callableType = functionValueTypeName(members[chosen].callable);
  try requireFunctionValueContext(module, tree, index, bindings, spelled, callableType, inout evidence);
  const method = view methods[places[chosen]];
  evidence.functionValueReads.add(offset);
  evidence.staticMethodValues.push(ModuleStaticMethodValue({
    offset,
    methodIndex: method.methodIndex,
    name: method.overloadMember.byteLength > 0 ? copy method.overloadMember : copy name,
  }));
  return callableType;
}

function effectiveCollectionMethodSignature(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in methodName: String
): Option<ModuleFunctionSignature> {
  const signature = match (collectionMethodSignature(ownerType, methodName)) {
    some(signature) => signature;
    none => return Option<ModuleFunctionSignature>.none;
  };
  let effective = move signature;
  let collectionOwnerType = ownerType.copyBytes(0, ownerType.byteLength);
  if (
    stringStartsWith(collectionOwnerType, "readonly ")
    && collectionOwnerType.byteLength > 9
  ) collectionOwnerType = collectionOwnerType.copyBytes(
    9,
    collectionOwnerType.byteLength
  );
  collectionOwnerType = sourceCollectionTypeName(in collectionOwnerType);
  match (genericTypeShape(collectionOwnerType)) {
    some(mapType) => {
      if (mapType.base == "Once" && mapType.arguments.length == 1
        && methodName == "initialize"
        && typeIsThreadShareable(modules, moduleIndex, mapType.arguments[0])) {
        effective.executorAffinity = "";
      }
      if (
        mapType.base == "Map"
        && mapType.arguments.length == 2
        && methodName == "get"
      ) {
        const transparentValue = transparentTypeName(
          modules,
          moduleIndex,
          mapType.arguments[1]
        );
        match (nativeFunctionSignature(transparentValue)) {
          some(_) => effective.returnType = `Option<${mapType.arguments[1]}>`;
          none => match (
            inferredTypeSymbolLocation(modules, moduleIndex, transparentValue)
          ) {
            some(location) => {
              if (
                modules[location.moduleIndex].symbols[
                  location.symbolIndex
                ].kind == ModuleSymbolKind.classSymbol
              ) effective.returnType = `Option<${mapType.arguments[1]}>`;
            }
            none => {}
          }
        }
      }
    }
    none => {}
  }
  return Option.some(move effective);
}

function contextualizeNumericOperand(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in target: String,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (tree.nodes[index].kind == ExpressionKind.conditionalExpression) {
    const thenIndex = tree.nodes[index].children[1];
    const elseIndex = tree.nodes[index].children[2];
    try contextualizeNumericOperand(module, modules, moduleIndex, tree,
      thenIndex, target, inout evidence);
    try contextualizeNumericOperand(module, modules, moduleIndex, tree,
      elseIndex, target, inout evidence);
    // A conditional and its condition share an offset. Its branch evidence
    // supplies the result type without replacing the condition's own type.
    return;
  }
  try requireNumericLiteralRange(module, tree, index, target);
  const offset = tree.nodes[index].offset;
  const storedIndex = expressionResolutionIndex(evidence, offset);
  if (storedIndex < evidence.expressionResolutions.length) {
    evidence.expressionResolutions[storedIndex].typeName = copy target;
  } else {
    recordExpressionResolution(modules, moduleIndex, tree, index, target, inout evidence);
  }
}

function contextualizeNumericOperands(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  leftIndex: usize,
  rightIndex: usize,
  in bindings: Array<NativeValueBinding>,
  inout left: String,
  inout right: String,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  // Resolve aliases only when a literal needs a peer context. Ordinary
  // value/value operations already resolve their types in binaryOperatorType.
  // The peer is read as the operator reads it, so a literal beside a C
  // scalar typedef takes the number that typedef names.
  if (isContextualNumericOperand(tree, rightIndex)) {
    const target = operatorOperandType(modules, moduleIndex, left);
    if (isNumericTypeName(target) || isActiveTypeParameter(bindings, left)) {
      try contextualizeNumericOperand(module, modules, moduleIndex, tree, rightIndex, target, inout evidence);
      right = copy target;
      return;
    }
  }
  if (isContextualNumericOperand(tree, leftIndex)) {
    const target = operatorOperandType(modules, moduleIndex, right);
    if (isNumericTypeName(target) || isActiveTypeParameter(bindings, right)) {
      try contextualizeNumericOperand(module, modules, moduleIndex, tree, leftIndex, target, inout evidence);
      left = copy target;
    }
  }
}

// The checks Z adds to an intrinsic Array or Slice method beyond its
// signature: `uncheckedAt`/`uncheckedSet` inside `unsafe` on cleanup-free
// elements, `slice` only as a direct Slice argument, and `append` of
// cleanup-free elements. Kept out of the expression walk, whose stack frame
// every nested expression pays for.
function requireIntrinsicArrayMethodRules(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  calleeIndex: usize,
  receiverIndex: usize,
  index: usize,
  in methodName: String,
  in ownerType: String,
  in effectiveSignature: ModuleFunctionSignature,
  in bindings: Array<NativeValueBinding>
): void throws ModuleResolveError {
  if (
    (methodName == "uncheckedAt" || methodName == "uncheckedSet")
    && effectiveSignature.parameterTypes.length > 0
    && effectiveSignature.parameterTypes[0] == "usize"
  ) {
    const accessUnsafeContext = valueBindingType(bindings, "__z_native_unsafe_context");
    if (accessUnsafeContext.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `values.${methodName} skips the bounds check and requires an unsafe block`,
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column
      );
    }
    const accessOwner = sourceCollectionTypeName(in ownerType);
    const accessElement = arrayElementType(accessOwner);
    const accessVisiting = Array<String>();
    if (
      typeHasCleanup(modules, moduleIndex, accessElement, accessVisiting)
      || typeMovesOnOwnedUse(modules, moduleIndex, accessElement)
      || typeContainsStoredView(modules, moduleIndex, accessElement, accessVisiting)
      || typeContainsForeignValueStorage(modules, moduleIndex, accessElement, accessVisiting)
    ) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `values.${methodName} requires a cleanup-free element type, found ${accessElement}`,
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column
      );
    }
    const accessRoot = expressionStorageRootName(tree, receiverIndex);
    if (accessRoot.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `values.${methodName} requires stored array or Slice storage`,
        tree.nodes[receiverIndex].line,
        tree.nodes[receiverIndex].column
      );
    }
    if (methodName == "uncheckedSet" && stringStartsWith(accessOwner, "Slice<")) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "values.uncheckedSet requires Array or fixed-array storage",
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column
      );
    }
  }
  if (methodName == "slice" && stringStartsWith(effectiveSignature.returnType, "Slice<")) {
    const rangeMarker = sliceRangeArgumentBindingName(tree.nodes[index].offset);
    const rangePosition = valueBindingType(bindings, rangeMarker);
    if (rangePosition.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "values.slice(start, end) borrows only for one call; pass it directly as a Slice argument",
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column
      );
    }
    const rangeAsyncContext = valueBindingType(bindings, "__z_native_async_context");
    if (rangeAsyncContext.byteLength > 0) {
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        "Z0700",
        module.path,
        "values.slice(start, end) is not yet available in async functions",
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column,
        5
      );
    }
    const rangeRoot = expressionStorageRootName(tree, receiverIndex);
    if (rangeRoot.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "values.slice(start, end) requires stored array or Slice storage",
        tree.nodes[receiverIndex].line,
        tree.nodes[receiverIndex].column
      );
    }
  }
  if (methodName == "append" || methodName == "appendRepeated" || methodName == "copyWithin") {
    // The first tier copies or moves elements as a block, or stores one
    // value many times, so only cleanup-free element types are accepted.
    const appendOwnerType = sourceCollectionTypeName(in ownerType);
    match (genericTypeShape(appendOwnerType)) {
      some(arrayShape) => {
        if (arrayShape.base == "Array" && arrayShape.arguments.length == 1) {
          const elementType = arrayShape.arguments[0].copyBytes(0, arrayShape.arguments[0].byteLength);
          const visiting = Array<String>();
          if (
            // A function value may own an environment: a block copy would
            // make a second owner of it.
            typeHasCleanupOrFunction(modules, moduleIndex, elementType, visiting)
            || typeMovesOnOwnedUse(modules, moduleIndex, elementType)
            || typeContainsStoredView(modules, moduleIndex, elementType, visiting)
            || typeContainsForeignValueStorage(modules, moduleIndex, elementType, visiting)
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `Array.${methodName} requires a cleanup-free element type, found ${elementType}`,
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
        }
      }
      none => {}
    }
  }
}

// The place an expression reads, as it is written: `box.items[0]`.
function placeSpelling(in tree: ExpressionTree, index: usize): String {
  const node = view tree.nodes[index];
  if (node.children.length == 0) return copy node.value;
  const owner = placeSpelling(tree, node.children[0]);
  if (node.kind == ExpressionKind.memberExpression) return `${owner}.${node.value}`;
  if (node.kind != ExpressionKind.indexExpression || node.children.length != 2) return owner;
  const position = view tree.nodes[node.children[1]];
  return position.children.length == 0 ? `${owner}[${position.value}]` : `${owner}[...]`;
}

// The node written first in the expression at `index`.
function firstWrittenNode(in tree: ExpressionTree, index: usize): usize {
  let first = index;
  for (const child of tree.nodes[index].children) {
    const inner = firstWrittenNode(tree, child);
    if (tree.nodes[inner].offset < tree.nodes[first].offset) first = inner;
  }
  return first;
}

// Whether the place at `index` goes through an Objective-C property: a message
// answers it, so what it gives isn't stored in the variable it starts from.
function readsObjectiveCProperty(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  let current = index;
  while (tree.nodes[current].children.length > 0) {
    const owner = tree.nodes[current].children[0];
    if (tree.nodes[current].kind == ExpressionKind.memberExpression) {
      const ownerType = storagePathTypeName(modules, moduleIndex, tree, owner, bindings);
      const member = identifierLookupName(tree.nodes[current].value);
      match (aggregateFieldShape(modules, moduleIndex, ownerType, member)) {
        some(field) => if (field.objectiveCGetter.byteLength > 0) return true;
        none => if (typeIsNativeObjCReference(modules, moduleIndex, ownerType)) return true;
      }
    }
    current = owner;
  }
  return false;
}

// What the expression at `lent` names is lent to `user` until all of `user` is
// done, so what is written from `next` on may neither change nor move it.
// `firstChange` is where the changes made in `user` start in the log. With
// `readsCopies`, a value that copies, such as a number, was read already.
function requireLentUnchanged(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  lent: usize,
  next: usize,
  firstChange: usize,
  in user: String,
  readsCopies: boolean,
  in bindings: Array<NativeValueBinding>,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const node = view tree.nodes[lent];
  const root = expressionStorageRootName(tree, lent);
  const variable = valueBindingIndex(bindings, root);
  if (root.byteLength == 0 || variable == bindings.length) return;
  const type = storagePathTypeName(modules, moduleIndex, tree, lent, bindings);
  if (readsCopies && typeIsCopiedOnUse(modules, moduleIndex, bindings, type)) return;
  if (readsObjectiveCProperty(modules, moduleIndex, tree, lent, bindings)) return;
  const later = firstWrittenNode(tree, next);
  const line = bindings[variable].movedLine;
  if (bindings[variable].ownership != NativeOwnershipState.available
    && (line > tree.nodes[later].line
      || (line == tree.nodes[later].line && bindings[variable].movedColumn >= tree.nodes[later].column))) {
    const place = placeSpelling(tree, lent);
    let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `cannot move "${root}" here: ${user} is still using "${place}"`, line, bindings[variable].movedColumn);
    error.help = `copy "${place}" in its own statement first`;
    throw error;
  }
  if (firstChange == evidence.variableChanges.length) return;
  const path = node.kind == ExpressionKind.indexExpression
    ? expressionOwnedMutationPath(module, modules, moduleIndex, tree, lent, bindings, false)
    : expressionDirectFieldPath(tree, lent);
  const identity = bindings[variable].classAliasIdentity;
  let index = firstChange;
  while (index < evidence.variableChanges.length) {
    const change = view evidence.variableChanges[index];
    index = index + 1;
    if (change.offset < tree.nodes[later].offset || change.variable >= bindings.length) continue;
    const changedRoot = view bindings[change.variable].name;
    const sameObject = identity > 0 && bindings[change.variable].classAliasIdentity == identity;
    if (change.variable == variable
      ? !callAccessPathsOverlap(path, change.path)
      : !sameObject || !callAccessAliasPathsOverlap(root, path, changedRoot, change.path)) continue;
    const place = placeSpelling(tree, lent);
    let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `cannot change "${change.path}" here: ${user} is still using "${place}"`, change.line, change.column);
    error.help = "make the change in its own statement first";
    throw error;
  }
}

// The same for what a method's receiver, an operator's left side, an index's
// list, or an earlier part of a template lends to the rest of the expression.
// A call checks its arguments itself: it knows which ones it borrows.
function requireOperandsUnchanged(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  index: usize,
  firstChange: usize,
  in bindings: Array<NativeValueBinding>,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const node = view tree.nodes[index];
  if (node.children.length < 2) return;
  if (node.kind == ExpressionKind.callExpression) {
    const callee = view tree.nodes[node.children[0]];
    if (callee.kind != ExpressionKind.memberExpression || callee.children.length != 1) return;
    try requireLentUnchanged(module, modules, moduleIndex, tree, callee.children[0], node.children[1], firstChange,
      "this call", false, bindings, evidence);
    return;
  }
  // The right side of `&&`, `||`, and `??` runs once the left side has been read.
  if (node.kind != ExpressionKind.templateExpression && node.kind != ExpressionKind.indexExpression
    && (node.kind != ExpressionKind.binaryExpression
      || node.value == "&&" || node.value == "||" || node.value == "??")) return;
  if (node.kind == ExpressionKind.binaryExpression && (node.value == "==" || node.value == "!=")) {
    // Comparing two objects takes a reference to the left one first.
    const left = storagePathTypeName(modules, moduleIndex, tree, node.children[0], bindings);
    if (typeIsClassReference(module, modules, moduleIndex, left)
      && !isNativeObjectiveCObjectType(modules, moduleIndex, left)) return;
  }
  const readsCopies = node.kind != ExpressionKind.indexExpression;
  let position: usize = 1;
  while (position < node.children.length) {
    try requireLentUnchanged(module, modules, moduleIndex, tree, node.children[position - 1], node.children[position],
      firstChange, "this expression", readsCopies, bindings, evidence);
    position = position + 1;
  }
}

// `map.update(key, start, closure)`. The closure has a value that lies in the
// map, so nothing in it can use the map by its name.
function inferMapUpdateType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in argumentNodes: Array<usize>,
  in signature: ModuleFunctionSignature,
  in receiverRoot: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const node = view tree.nodes[index];
  const calleeIndex = node.children[0];
  if (argumentNodes.length != 3 || tree.nodes[argumentNodes[2]].kind != ExpressionKind.closureExpression) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "Map.update expects a key, a starting value, and one inline closure", node.line, node.column);
  }
  const valueType = view signature.parameterTypes[1];
  let visiting = Array<String>();
  if (typeContainsStoredView(modules, moduleIndex, valueType, visiting)) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "Map.update cannot change a value that holds a view; use `get` and `set`", node.line, node.column);
  }
  let operands = copy signature;
  operands.typeParameters = Array<String>();
  operands.parameterModes = Array<String>("in", "value");
  operands.parameterTypes = Array<String>(copy signature.parameterTypes[0], copy valueType);
  operands.returnType = "void";
  const substitutions = Array<NativeValueBinding>();
  const operandNodes = Array<usize>(argumentNodes[0], argumentNodes[1]);
  const stored = try inferSignatureCallType(module, modules, moduleIndex, arena, tree, calleeIndex, index,
    operandNodes, inout bindings, receiverRoot, "inout", "Map.update", operands, substitutions, 0, 0,
    "value", inout evidence);
  // An operand that can't be typed yet is reported by a later check.
  if (stored.byteLength == 0) return "";
  let updateBindings = copyValueBindings(bindings);
  const receiver = tree.nodes[calleeIndex].children[0];
  const path = namedStoragePath(tree, receiver);
  const object = nearestObjectPath(module, modules, moduleIndex, tree, receiver, bindings);
  // One in an object that a list holds has no name of its own.
  if (path != object) {
    addValueBinding(inout updateBindings, "__z_native_updated_map_object", object);
    addValueBinding(inout updateBindings, "__z_native_updated_map", path);
  }
  const result = try inferLentValueClosure(module, modules, moduleIndex, arena, tree, argumentNodes[2], valueType,
    "Map.update", inout updateBindings, inout evidence);
  copyBindingFlowStates(inout bindings, updateBindings);
  return result;
}

// The stored field that a place is or lies in: `state.rows` for
// `state.rows[0].counts`.
function namedStoragePath(in tree: ExpressionTree, index: usize): String {
  let named = index;
  let current = index;
  while (tree.nodes[current].children.length > 0) {
    if (tree.nodes[current].kind == ExpressionKind.indexExpression) named = tree.nodes[current].children[0];
    current = tree.nodes[current].children[0];
  }
  return expressionDirectFieldPath(tree, named);
}

// The path of the class object that a place is stored in, or "" for a place in
// a variable of its own.
function nearestObjectPath(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize, in tree: ExpressionTree,
  place: usize, in bindings: Array<NativeValueBinding>
): String {
  let current = place;
  while (tree.nodes[current].children.length > 0) {
    current = tree.nodes[current].children[0];
    const type = storagePathTypeName(modules, moduleIndex, tree, current, bindings);
    if (typeIsClassReference(module, modules, moduleIndex, type)) return namedStoragePath(tree, current);
  }
  return "";
}

// A closure that `Map.update` runs has a value that lies in the map: adding to
// the map would move it, and reading the map could find it half changed. What
// the object around the map does is checked while the program runs.
function requireMapNotUpdating(
  in module: ParsedModule, in tree: ExpressionTree, index: usize, in bindings: Array<NativeValueBinding>, in name: String
): void throws ModuleResolveError {
  let marker = valueBindingIndex(bindings, "__z_native_updated_map");
  if (marker == bindings.length) return;
  let parent: usize = 0;
  const path = readFieldPath(tree, index, name, inout parent);
  const inside = `${path}.`;
  const variable = valueBindingIndex(bindings, name);
  while (true) {
    // A name that the closure declares itself is another variable.
    let uses = bindings[marker].name == "__z_native_updated_map" && variable < marker
      && callAccessPathsOverlap(path, bindings[marker].typeName);
    if (uses) {
      const object = `${bindings[marker - 1].typeName}.`;
      uses = !stringStartsWith(object, inside);
    }
    if (uses) {
      let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `cannot use "${path}" here: its update is still running`, tree.nodes[index].line, tree.nodes[index].column);
      error.help = "read what the change needs before the update";
      throw error;
    }
    if (marker == 0) return;
    marker = marker - 1;
  }
}

// The type of a call that lends the value it keeps to an inline closure, which
// runs before the call returns: `Mutex.withLock` and `Map.update`.
function inferLentValueClosure(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  closureIndex: usize,
  in valueType: String,
  in method: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  let parameterNodes = Array<usize>();
  for (const child of tree.nodes[closureIndex].children) {
    if (
      tree.nodes[child].kind
        == ExpressionKind.closureParameterExpression
    ) parameterNodes.push(child);
  }
  if (parameterNodes.length != 1) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${method} expects one closure parameter, found ${parameterNodes.length}`,
      tree.nodes[closureIndex].line,
      tree.nodes[closureIndex].column
    );
  }
  const parameterIndex = parameterNodes[0];
  const mode = tree.nodes[parameterIndex].labels[0].copyBytes(
    0,
    tree.nodes[parameterIndex].labels[0].byteLength
  );
  if (mode != "in" && mode != "inout") {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${method} closure parameters require \`in\` or \`inout\``,
      tree.nodes[parameterIndex].line,
      tree.nodes[parameterIndex].column
    );
  }
  let returnType = "";
  let errorType = "";
  if (tree.nodes[closureIndex].labels.length > 0) {
    returnType = tree.nodes[closureIndex].labels[0].copyBytes(
      0,
      tree.nodes[closureIndex].labels[0].byteLength
    );
  }
  if (tree.nodes[closureIndex].labels.length > 1) {
    errorType = tree.nodes[closureIndex].labels[1].copyBytes(
      0,
      tree.nodes[closureIndex].labels[1].byteLength
    );
  }
  if (mutexResultBorrowsProtectedStorage(returnType)) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `a borrowed value cannot escape ${method}`,
      tree.nodes[closureIndex].line,
      tree.nodes[closureIndex].column
    );
  }
  let parameterModes = Array<String>();
  parameterModes.push(mode);
  let parameterTypes = Array<String>();
  parameterTypes.push(copy valueType);
  const contextualReturnType = returnType.byteLength == 0
    ? "__z_native_infer_return"
    : returnType.copyBytes(0, returnType.byteLength);
  const contextualType = nativeClosureFunctionType(
    tree,
    closureIndex,
    parameterModes,
    parameterTypes,
    contextualReturnType,
    errorType,
    "",
    false,
    true
  );
  let closureBindings = copyValueBindings(bindings);
  preserveViewBindings(3, inout closureBindings);
  const inheritedExecutorContext = currentExecutorContext(
    bindings
  );
  addValueBinding(
    inout closureBindings,
    "__z_native_closure_executor_context",
    inheritedExecutorContext
  );
  const runOnceMarker = runOnceClosureBindingName(tree.nodes[closureIndex].offset);
  addValueBinding(inout closureBindings, runOnceMarker, "true");
  const closureType = try inferExpressionNodeTypeExpected(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    closureIndex,
    contextualType,
    inout closureBindings,
    inout evidence
  );
  copyBindingFlowStates(inout bindings, closureBindings);
  const closureSignature = match (
    nativeFunctionSignature(closureType)
  ) {
    some(signature) => signature;
    none => throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `${method} could not resolve its closure signature`,
      tree.nodes[closureIndex].line,
      tree.nodes[closureIndex].column
    );
  };
  returnType = closureSignature.returnType.copyBytes(
    0,
    closureSignature.returnType.byteLength
  );
  errorType = closureSignature.errorType.copyBytes(
    0,
    closureSignature.errorType.byteLength
  );
  if (mutexResultBorrowsProtectedStorage(returnType)) {
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `a borrowed value cannot escape ${method}`,
      tree.nodes[closureIndex].line,
      tree.nodes[closureIndex].column
    );
  }
  recordExpressionResolution(
    modules,
    moduleIndex,
    tree,
    closureIndex,
    closureType,
    inout evidence
  );
  if (errorType.byteLength > 0) return pendingThrowingCallType(returnType, errorType);
  return returnType;
}

function inferExpressionNodeType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const firstChange = evidence.variableChanges.length;
  const inferred = try inferExpressionNodeKind(module, modules, moduleIndex, arena, tree, index,
    inout bindings, inout evidence);
  try requireOperandsUnchanged(module, modules, moduleIndex, tree, index, firstChange, bindings, evidence);
  // Lowering may run an operand written before a match value or a nested
  // `try` ahead of it, into a temporary of the operand's type.
  let holdsInnerPrelude = false;
  let other: usize = 0;
  while (other < tree.nodes.length) {
    if (other != tree.root && (tree.nodes[other].kind == ExpressionKind.matchExpression
      || tree.nodes[other].kind == ExpressionKind.tryExpression)) holdsInnerPrelude = true;
    other = other + 1;
  }
  if (holdsInnerPrelude && inferred.byteLength > 0 && !stringStartsWith(inferred, "__z_")) {
    recordValueResolutionAt(modules, moduleIndex, operandTypeKey(tree.nodes[tree.root].offset, index),
      tree.nodes[index].line, tree.nodes[index].column, inferred, inout evidence);
  }
  return inferred;
}

// The type of the call at `callIndex` placed on thread.main, as
// `await on thread.main f()` or `task on thread.main f()` (`mode` "await" or
// "spawn") at `offset`. An awaited hop (`hop`) evaluates its arguments where
// it is written, in order, before it hops: only its callee runs on main.
function inferPlacedCallType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  placementIndex: usize,
  in mode: String,
  callIndex: usize,
  hop: boolean,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const offset = tree.nodes[placementIndex].offset;
  // A call placed on the main executor carries the values it names; a hop
  // carries only its callee's, and takes its arguments as values.
  let callLocals = Array<String>();
  let callCaptures = Array<String>();
  const carried = hop ? tree.nodes[callIndex].children[0] : callIndex;
  collectClosureExpressionCaptures(arena, tree, carried, bindings, callLocals, inout callCaptures);
  recordClosureCaptures(offset, callCaptures, inout evidence);
  let placedBindings = copyValueBindings(bindings);
  if (hop) {
    addValueBinding(inout placedBindings, "__z_native_hopped_call", `${tree.nodes[callIndex].offset}`);
    addValueBinding(inout placedBindings, "__z_native_hopped_callee", `${tree.nodes[carried].offset}`);
    addHopPathBindings(inout placedBindings, tree, carried, true);
  } else {
    addValueBinding(
      inout placedBindings,
      "__z_native_executor_context",
      "thread.main"
    );
  }
  const outcome = try inferExpressionNodeType(
    module,
    modules,
    moduleIndex,
    arena,
    tree,
    callIndex,
    inout placedBindings,
    inout evidence
  );
  copyBindingFlowStates(inout bindings, placedBindings);
  // A function value a binding names crosses as that binding; one held in a
  // field or an element would carry its whole holder.
  if (evidence.valueCalls.has(tree.nodes[callIndex].offset)
    && tree.nodes[tree.nodes[callIndex].children[0]].kind != ExpressionKind.identifierExpression) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0700", module.path,
      "a call through a function value held in a field or element cannot run on thread.main from another thread yet; pass the function value itself",
      tree.nodes[callIndex].line, tree.nodes[callIndex].column, 1);
  }
  if (hop) try requireHopArgumentsCross(module, modules, moduleIndex, tree, callIndex, bindings, evidence);
  if (outcome.byteLength == 0) return "";
  let successType = outcome.copyBytes(0, outcome.byteLength);
  let errorType = "";
  match (pendingAsyncCallShape(outcome)) {
    some(call) => {
      successType = call.successType.copyBytes(
        0,
        call.successType.byteLength
      );
      errorType = call.errorType.copyBytes(0, call.errorType.byteLength);
    }
    none => {
      match (pendingThrowingCallShape(outcome)) {
        some(call) => {
          successType = call.successType.copyBytes(
            0,
            call.successType.byteLength
          );
          errorType = call.errorType.copyBytes(
            0,
            call.errorType.byteLength
          );
        }
        none => {}
      }
    }
  }
  // Main-isolated identity, cleanup, and destruction stay on thread.main.
  if (currentExecutorContext(bindings) != "thread.main"
    && typeStaysOnMain(modules, moduleIndex, successType)) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0712", module.path,
      `executor placement cannot return main-isolated type "${sourceTypeDisplayName(modules, moduleIndex, successType)}" to a non-main continuation`,
      tree.nodes[placementIndex].line, tree.nodes[placementIndex].column, 1);
  }
  if (mode == "spawn") {
    return taskEffectType(successType, errorType);
  }
  if (errorType.byteLength > 0) {
    return pendingThrowingCallType(successType, errorType);
  }
  return successType;
}

// Whether a value of this type is main-isolated, so a placement cannot hand
// it to another thread: a type whose lifecycle is main's, or a `@thread(main)`
// function value, whose captures thread.main releases.
function typeStaysOnMain(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  const actual = transparentTypeName(modules, moduleIndex, typeName);
  match (nativeFunctionSignature(actual)) {
    some(signature) => return signature.threadContract == "thread.main";
    none => {}
  }
  return typeHasMainExecutorLifecycle(modules, moduleIndex, actual);
}

// The type of the field `await` reads at `operand` from a caller that is not
// on thread.main (awaitedReadHops): the read, and the field reads on its way,
// run on thread.main and the value comes back. It is a read: an
// ownership-bearing field is copied there with `copy`, as anywhere, and a
// main-isolated value cannot come back (Z0712).
function inferPlacedReadType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  placementIndex: usize,
  operand: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  let readLocals = Array<String>();
  let readCaptures = Array<String>();
  collectClosureExpressionCaptures(arena, tree, operand, bindings, readLocals, inout readCaptures);
  recordClosureCaptures(tree.nodes[placementIndex].offset, readCaptures, inout evidence);
  let placedBindings = copyValueBindings(bindings);
  addHopPathBindings(inout placedBindings, tree, awaitedFieldRead(tree, operand), true);
  const readType = try inferExpressionNodeType(
    module, modules, moduleIndex, arena, tree, operand, inout placedBindings, inout evidence
  );
  copyBindingFlowStates(inout bindings, placedBindings);
  if (readType.byteLength == 0) return "";
  try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, operand, readType, false, inout bindings);
  // The read runs as the body of a function lowering lifts; this types it.
  recordExpressionResolution(modules, moduleIndex, tree, operand, readType, inout evidence);
  if (typeStaysOnMain(modules, moduleIndex, readType)) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0712", module.path,
      `executor placement cannot return main-isolated type "${sourceTypeDisplayName(modules, moduleIndex, readType)}" to a non-main continuation`,
      tree.nodes[placementIndex].line, tree.nodes[placementIndex].column, 1);
  }
  return readType;
}

// An awaited hop hands each argument to thread.main, as `thread.spawn` hands
// a capture to a worker: one holding storage bound to the caller's thread
// cannot go, even borrowed, since the caller's other tasks keep running while
// it waits. Main-isolated identity crosses opaquely, back where it belongs.
function requireHopArgumentsCross(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  callIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let modes = Array<String>();
  let types = Array<String>();
  const found = evidence.callResolutionIndices.get(tree.nodes[callIndex].offset);
  const resolutionIndex: usize = match (in found) {
    some(foundIndex) => foundIndex;
    none => evidence.callResolutions.length;
  };
  if (resolutionIndex < evidence.callResolutions.length) {
    modes = copy evidence.callResolutions[resolutionIndex].parameterModes;
    types = copy evidence.callResolutions[resolutionIndex].parameterTypes;
  } else {
    // A call through a function value records no call resolution.
    const callee = view tree.nodes[tree.nodes[callIndex].children[0]];
    if (callee.kind == ExpressionKind.identifierExpression) {
      const calleeName = identifierLookupName(callee.value);
      const bindingType = valueBindingType(bindings, calleeName);
      const calleeType = transparentTypeName(modules, moduleIndex, bindingType);
      match (nativeFunctionSignature(calleeType)) {
        some(signature) => {
          modes = copy signature.parameterModes;
          types = copy signature.parameterTypes;
        }
        none => {}
      }
    }
  }
  let argument: usize = 0;
  while (argument < modes.length && argument < types.length
    && argument + 1 < tree.nodes[callIndex].children.length) {
    if (!hopArgumentCrosses(modules, moduleIndex, types[argument])) {
      const node = view tree.nodes[tree.nodes[callIndex].children[argument + 1]];
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `an argument of type ${types[argument]} cannot cross to thread.main`,
        node.line, node.column, 1);
    }
    argument = argument + 1;
  }
}

function hopArgumentCrosses(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  const actual = transparentTypeName(modules, moduleIndex, typeName);
  match (nativeFunctionSignature(actual)) {
    some(signature) => return signature.threadContract == "thread.main" || signature.threadContract == "thread.any";
    none => {}
  }
  if (typeHasMainExecutorLifecycle(modules, moduleIndex, actual)) return true;
  match (typeSymbolLocation(modules, moduleIndex, actual)) {
    some(location) => {
      const symbol = view modules[location.moduleIndex].symbols[location.symbolIndex];
      if (symbol.kind == ModuleSymbolKind.classSymbol && symbol.foreignHeader.byteLength == 0) {
        const isolated = match (in symbol.typeSignature) {
          some(signature) => signature.executorAffinity.byteLength > 0;
          none => false;
        };
        return isolated || typeIsThreadShareable(modules, moduleIndex, actual);
      }
    }
    none => {}
  }
  const visiting = Array<String>();
  return !typeHoldsThreadBoundStorage(modules, moduleIndex, actual, visiting);
}

// The node the completion marker names in the call, member, or name at
// `index`, or the node count.
function markedNode(in tree: ExpressionTree, index: usize, in marker: String): usize {
  let at = index;
  while (at < tree.nodes.length) {
    const kind = tree.nodes[at].kind;
    const named = kind == ExpressionKind.memberExpression || kind == ExpressionKind.identifierExpression
      || kind == ExpressionKind.argumentBindingExpression;
    if (named && identifierLookupName(tree.nodes[at].value) == marker) return at;
    if (kind != ExpressionKind.memberExpression && kind != ExpressionKind.callExpression) return tree.nodes.length;
    if (tree.nodes[at].children.length == 0) return tree.nodes.length;
    at = tree.nodes[at].children[0];
  }
  return tree.nodes.length;
}

// Records what is known at the completion marker, the node at `index`. An
// expression may be checked more than once; what a later check does not know
// keeps what an earlier one did.
function recordCompletion(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  evidence.completion.reached = true;
  let names = Array<CompletionName>();
  for (const binding of bindings) {
    if (stringStartsWith(binding.name, "__z_")) continue;
    names.push(CompletionName({
      name: copy binding.name,
      typeName: copy binding.typeName,
      mutableBinding: binding.mutableBinding,
    }));
  }
  evidence.completion.names = names;
  if (tree.nodes[index].kind != ExpressionKind.memberExpression) return;
  const receiver = tree.nodes[index].children[0];
  const receiverName = typeExpressionName(tree, receiver);
  evidence.completion.member = true;
  evidence.completion.optionalAccess = tree.nodes[index].optionalAccess;
  evidence.completion.receiverName = copy receiverName;
  // One that moved, or is not set yet, still has its declared type.
  const receiverLookup = identifierLookupName(receiverName);
  const declared = valueBindingType(bindings, receiverLookup);
  if (declared.byteLength > 0) evidence.completion.receiverType = declared;
  const typeName = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, receiver,
    inout bindings, inout evidence);
  if (typeName.byteLength > 0) evidence.completion.receiverType = typeName;
  evidence.completion.receiverTraits = typeParameterConstraintTraits(bindings, evidence.completion.receiverType);
}

function inferExpressionNodeKind(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  if (receiverIsPassed(tree, index)) {
    const written = withReceiverAsWritten(tree, index);
    return try inferExpressionNodeKind(module, modules, moduleIndex, arena, written, index, inout bindings, inout evidence);
  }
  const node = view tree.nodes[index];
  const kind = node.kind;
  const value = view node.value;
  const valueLength = value.byteLength;
  const children = view node.children;
  if (evidence.completion.marker.byteLength > 0) {
    const marked = markedNode(tree, index, evidence.completion.marker);
    if (marked < tree.nodes.length) {
      try recordCompletion(module, modules, moduleIndex, arena, tree, marked, inout bindings, inout evidence);
      return "";
    }
  }
  if (kind == ExpressionKind.numberExpression) return numberLiteralType(value);
  if (kind == ExpressionKind.stringExpression) return "String";
  // A left-off argument added after checking; a generic body met again for
  // one instance sees it with the parameter's type.
  if (kind == ExpressionKind.defaultArgumentExpression) return copy node.syntheticType;
  // A bare `{ ... }` is the construction of the one value struct its context
  // expects: an argument, a return, an assignment, a declared initializer,
  // or an element. Lowering builds it as `Type({ ... })`. Without such a
  // context it has no type (Stage 0 accepts it only in construction
  // arguments and payloads).
  if (kind == ExpressionKind.objectExpression) {
    const expectedKey = contextualExpectedBindingName(node.offset);
    const expected = valueBindingType(bindings, expectedKey);
    const target = transparentTypeName(modules, moduleIndex, expected);
    if (typeIsClassReference(module, modules, moduleIndex, target)) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `an object literal cannot build class "${target}"; use \`new ${target}(...)\``, node.line, node.column);
    }
    match (aggregateConstructionShape(modules, moduleIndex, target)) {
      some(shape) => {
        if (shape.valueStruct && typeHasCustomConstructor(modules, moduleIndex, target)) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `an object literal cannot build "${target}", which declares a constructor; call \`${target}(...)\``,
            node.line, node.column);
        }
        if (shape.valueStruct) {
          const constructed = try inferContextualObjectExpressionNode(module, modules, moduleIndex, arena, tree,
            index, target, inout bindings, inout evidence);
          if (constructed.byteLength > 0) {
            recordExpressionResolution(modules, moduleIndex, tree, index, constructed, inout evidence);
            return constructed;
          }
        }
      }
      none => {}
    }
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "cannot infer an object literal type here; use a named struct literal", node.line, node.column);
  }
  if (kind == ExpressionKind.templateExpression) {
    for (const child of children) {
      if (tree.nodes[child].kind == ExpressionKind.templateTextExpression) continue;
      const embedded = try inferExpressionNodeType(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        child,
        inout bindings,
        inout evidence
      );
      try requireSettledExpressionType(module, tree, child, embedded);
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        child,
        embedded,
        inout evidence
      );
    }
    return "String";
  }
  if (kind == ExpressionKind.booleanExpression) return "boolean";
  if (kind == ExpressionKind.nullExpression) return "null";
  if (kind == ExpressionKind.weakExpression && children.length == 1) {
    const target = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[0], target);
    if (!weakTargetTypeSupported(modules, moduleIndex, target)) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `weak expects a class value, found ${target}`,
        tree.nodes[children[0]].line,
        tree.nodes[children[0]].column
      );
    }
    const weakAffinity = typeHasMainExecutorLifecycle(
      modules,
      moduleIndex,
      target
    ) ? "thread.main" : "";
    try requireMainExecutorContext(
      module,
      tree,
      index,
      bindings,
      weakAffinity,
      `weak reference construction for "${target}"`,
      inout evidence
    );
    // Preserve the checked operand identity for lowering. In particular, an
    // inline `weak this` has no local binding annotation to recover it from.
    recordExpressionResolution(
      modules, moduleIndex, tree, children[0], target, inout evidence
    );
    recordExpressionResolution(
      modules, moduleIndex, tree, index, `Weak<${target}>`, inout evidence
    );
    return `Weak<${target}>`;
  }
  if (
    kind == ExpressionKind.identifierExpression
    || kind == ExpressionKind.argumentBindingExpression
  ) {
    const lookup = identifierLookupName(value);
    const bindingType = valueBindingType(bindings, lookup);
    if (bindingType.byteLength > 0) {
      try requireNoChildTaskMutableLoan(module, tree, index, bindings, lookup);
      try requireMapNotUpdating(module, tree, index, bindings, lookup);
      try requireInitializedBinding(module, modules, moduleIndex, tree, index, bindings, lookup);
      if (
        kind == ExpressionKind.identifierExpression
        && valueBindingIsInstanceNarrowed(bindings, lookup)
      ) {
        recordValueResolutionAt(modules, moduleIndex, narrowedReadKey(tree.nodes[index].offset),
          tree.nodes[index].line, tree.nodes[index].column, bindingType, inout evidence);
        const held = valueBindingNarrowedFrom(bindings, lookup);
        if (held.byteLength > 0 && typeIsZTrait(modules, moduleIndex, held)) {
          recordValueResolutionAt(modules, moduleIndex, narrowedTraitKey(tree.nodes[index].offset),
            tree.nodes[index].line, tree.nodes[index].column, held, inout evidence);
        }
      }
      return bindingType;
    }
    match (foreignValueSymbolLocation(modules, moduleIndex, tree, index, bindings)) {
      some(location) => {
        const targetName = valueSymbolTargetName(modules, location);
        recordForeignValueResolution(
          modules,
          moduleIndex,
          tree,
          index,
          modules[location.moduleIndex].symbols[
            location.symbolIndex
          ].valueType,
          targetName,
          inout evidence
        );
        return modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].valueType.copyBytes(
          0,
          modules[location.moduleIndex].symbols[
            location.symbolIndex
          ].valueType.byteLength
        );
      }
      none => {}
    }
    const functionValue = try inferFunctionValueType(module, modules, moduleIndex, tree, index, bindings, lookup,
      inout evidence);
    match (functionValue) {
      some(callableType) => return callableType;
      none => {}
    }
    // `const e = expect;`: a std/test import is called where it is named,
    // and is not a value.
    if (namesTestImport(module, tree, index, bindings, "expect")) throw testUseError(module, tree, index,
      "expect must be called and completed with a matcher");
    if (namesTestImport(module, tree, index, bindings, "fail")) throw testUseError(module, tree, index,
      "fail must be called with a failure message");
    if (namesBuildImport(module, tree, index, bindings)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", module.path,
        "`build` from std/build is not a value; read one of its facts, such as `build.release`",
        node.line, node.column, lookup.byteLength);
    }
    if (namesTargetImport(module, tree, index, bindings)) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0501", module.path,
        "`target` from std/target is not a value; read one of its facts, such as `target.linux`",
        node.line, node.column, lookup.byteLength);
    }
    try requireInitializedBinding(module, modules, moduleIndex, tree, index, bindings, lookup);
    return "";
  }
  if (
    (kind == ExpressionKind.tryExpression || kind == ExpressionKind.attemptExpression)
    && children.length == 1
  ) {
    let enclosingError = "";
    if (kind == ExpressionKind.tryExpression) {
      enclosingError = valueBindingType(bindings, "__z_native_error_type");
      if (enclosingError.byteLength == 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "try requires an enclosing throwing function",
          node.line,
          node.column
        );
      }
    }
    const outcome = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    if (outcome.byteLength == 0) return "";
    match (pendingThrowingCallShape(outcome)) {
      some(call) => {
        if (kind == ExpressionKind.attemptExpression) {
          // An `attempt await` inside a larger expression hands its value to a
          // frame temporary of this type, as an await does.
          const hoisted = index != tree.root && tree.nodes[children[0]].kind == ExpressionKind.awaitExpression;
          const attempted = `Result<${call.successType}, ${call.errorType}>`;
          if (hoisted) recordExpressionResolution(modules, moduleIndex, tree, index, attempted, inout evidence);
          return attempted;
        }
        const failsScope = inferredScopeErrorOffset(enclosingError) != 0;
        enclosingError = propagatedErrorType(modules, moduleIndex, enclosingError, call.errorType,
          node.line, node.column, inout evidence);
        if (!equivalentTypes(modules, moduleIndex, enclosingError, call.errorType)) {
          const boundary = failsScope ? "an attempted scope failing with" : "a function throwing";
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `cannot propagate ${call.errorType} from ${boundary} ${enclosingError}`,
            node.line,
            node.column
          );
        }
        // What takes the value converts it by its type: a String that C reads
        // as text, a struct that becomes a trait value.
        recordExpressionResolution(modules, moduleIndex, tree, index, call.successType, inout evidence);
        return call.successType.copyBytes(0, call.successType.byteLength);
      }
      none => {
        const message = kind == ExpressionKind.attemptExpression
          ? "attempt requires a throwing function call"
          : "try requires a throwing function call";
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          message,
          node.line,
          node.column
        );
      }
    }
  }
  if (kind == ExpressionKind.executorPlacementExpression) {
    const asyncContext = valueBindingType(
      bindings,
      "__z_native_async_context"
    );
    // `task on thread.main` may also sit directly in a synchronous worker
    // body: the worker joins it before it completes.
    const workerTask = node.value == "spawn"
      && valueBindingType(bindings, "__z_native_thread_body") == "true";
    if (asyncContext.byteLength == 0 && !workerTask) {
      const message = node.value == "spawn"
        ? "`task` on a `@thread(main)` call requires an enclosing async function or a direct synchronous thread.spawn closure"
        : "`await` on a `@thread(main)` call requires an enclosing async function";
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch,
        "Z0711",
        module.path,
        message,
        node.line,
        node.column,
        node.value == "spawn" ? 4 : 5
      );
    }
    let declaredReturn = "";
    let declaredError = "";
    let bodyKind = "";
    let infersResult = false;
    if (node.labels.length > 0) {
      const label = node.labels[0].copyBytes(
        0,
        node.labels[0].byteLength
      );
      if (label.byteLength > 0) {
        declaredReturn = label.copyBytes(0, label.byteLength);
      }
    }
    if (declaredReturn.byteLength == 0) {
      const contextualReturn = contextualExpectedType(
        bindings,
        tree,
        index
      );
      if (contextualReturn.byteLength > 0) {
        declaredReturn = contextualReturn.copyBytes(
          0,
          contextualReturn.byteLength
        );
      } else {
        declaredReturn = "void";
        infersResult = true;
      }
    }
    if (node.labels.length > 1) {
      declaredError = node.labels[1].copyBytes(
        0,
        node.labels[1].byteLength
      );
    }
    if (node.labels.length > 2) {
      bodyKind = node.labels[2].copyBytes(
        0,
        node.labels[2].byteLength
      );
    }
    if (bodyKind == "call" && children.length > 2) {
      return try inferPlacedCallType(
        module, modules, moduleIndex, arena, tree, index, node.value,
        children[children.length - 1], false, inout bindings, inout evidence
      );
    }

    let blockBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout blockBindings);
    let movedCaptures = Array<String>();
    const capturesReady = try prepareExecutorCaptureBindings(
      module,
      modules,
      moduleIndex,
      tree,
      children,
      bindings,
      inout blockBindings,
      inout movedCaptures
    );
    if (!capturesReady) return "";
    addValueBinding(
      inout blockBindings,
      "__z_native_executor_context",
      "thread.main"
    );
    const selectBinding = loopSelectTypeBindingName();
    addValueBinding(inout blockBindings, selectBinding, declaredReturn);
    if (declaredError.byteLength > 0) {
      addValueBinding(
        inout blockBindings,
        "__z_native_error_type",
        declaredError
      );
    }
    const statements = copyIndices(node.statements);
    // With no declared or contextual result, the block's final `select`
    // decides it, as in Stage 0. The marker names that statement.
    infersResult = infersResult && statements.length > 0
      && arena.nodes[statements[statements.length - 1]].kind == StatementKind.selectStatement;
    if (infersResult) {
      const marker = placedResultSelectBindingName();
      const finalSelect = `${statements[statements.length - 1]}`;
      addValueBinding(inout blockBindings, marker, finalSelect);
    }
    // A block hopped to the main executor carries these values there.
    let placedLocals = Array<String>();
    let placedCaptures = Array<String>();
    collectClosureStatementCaptures(arena, tree, statements, bindings,
      inout placedLocals, inout placedCaptures);
    recordClosureCaptures(node.offset, placedCaptures, inout evidence);
    // An undeclared capture is the block's private snapshot, so it must be
    // one a snapshot can be, as in Stage 0 (Z0704).
    for (const captured of placedCaptures) {
      let declared = false;
      for (const child of children) {
        if (tree.nodes[child].kind == ExpressionKind.executorCaptureExpression
          && tree.nodes[child].labels.length > 0 && tree.nodes[child].labels[0] == captured) declared = true;
      }
      const capturedType = valueBindingType(bindings, captured);
      if (declared || capturedType.byteLength == 0
        || typeMentionsActiveTypeParameter(bindings, capturedType)) continue;
      const copyVisiting = Array<String>();
      if (typeIsImplicitPlacementCopy(modules, moduleIndex, capturedType, copyVisiting)) continue;
      // Reported at the capture's first use in the block, as Stage 0 does.
      let useOffset: usize = 0;
      let useLine = node.line;
      let useColumn = node.column;
      let pending = copyIndices(statements);
      let cursor: usize = 0;
      while (cursor < pending.length) {
        const statement = view arena.nodes[pending[cursor]];
        cursor = cursor + 1;
        for (const child of statement.children) {
          pending.push(child);
        }
        match (in statement.expression) {
          some(syntax) => match (in syntax.tree) {
            some(owned) => earliestNameUse(owned, captured, inout pending, inout useOffset, inout useLine, inout useColumn);
            none => {}
          }
          none => {}
        }
        match (in statement.secondExpression) {
          some(syntax) => match (in syntax.tree) {
            some(owned) => earliestNameUse(owned, captured, inout pending, inout useOffset, inout useLine, inout useColumn);
            none => {}
          }
          none => {}
        }
      }
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
        `ownership-bearing executor capture "${captured}" requires an explicit capability`,
        useLine, useColumn, captured.byteLength
      );
    }
    const expectedReturn = returnBindingType(bindings);
    try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      statements,
      inout blockBindings,
      inout evidence,
      expectedReturn
    );
    if (infersResult) {
      declaredReturn = valueBindingType(blockBindings, selectBinding);
      if (declaredReturn.byteLength == 0) return "";
    }
    if (node.value != "spawn") {
      copyBindingFlowStates(inout bindings, blockBindings);
    }
    if (node.value == "spawn") {
      try recordPlacedCaptureLoans(module, tree, index, inout bindings);
    }
    applyExecutorCaptureMoves(movedCaptures, inout bindings, node.line, node.column);
    if (node.value == "spawn") {
      return taskEffectType(declaredReturn, declaredError);
    }
    if (declaredError.byteLength > 0) {
      return pendingThrowingCallType(declaredReturn, declaredError);
    }
    return declaredReturn;
  }
  if (kind == ExpressionKind.awaitExpression && children.length == 1) {
    const asyncContext = valueBindingType(
      bindings,
      "__z_native_async_context"
    );
    if (asyncContext.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "await requires an enclosing async function",
        node.line,
        node.column
      );
    }
    try requireNoLexicalBorrowAtSuspension(
      module,
      tree,
      index,
      bindings
    );
    // `await f()` whose callee runs on thread.main, from elsewhere: the placed
    // call `await on thread.main f()`, which replaces it before lowering.
    if (currentExecutorContext(bindings) != "thread.main"
      && awaitedCallHops(module, modules, moduleIndex, arena, tree, children[0], bindings)) {
      evidence.awaitedHops.push(node.offset);
      const hopped = try inferPlacedCallType(
        module, modules, moduleIndex, arena, tree, index, "await",
        children[0], true, inout bindings, inout evidence
      );
      // A hop inside a larger expression, such as another hop's argument,
      // hands its result to a temporary of this type before the rest runs.
      if (index != tree.root && !stringStartsWith(hopped, "__z_")) {
        recordExpressionResolution(modules, moduleIndex, tree, index, hopped, inout evidence);
      }
      return hopped;
    }
    // `await window.title`-style field reads that need thread.main hop there
    // the same way (native-only).
    if (currentExecutorContext(bindings) != "thread.main"
      && awaitedReadHops(module, modules, moduleIndex, arena, tree, children[0], bindings)) {
      evidence.awaitedHops.push(node.offset);
      const read = try inferPlacedReadType(
        module, modules, moduleIndex, arena, tree, index, children[0], inout bindings, inout evidence
      );
      if (index != tree.root && !stringStartsWith(read, "__z_")) {
        recordExpressionResolution(modules, moduleIndex, tree, index, read, inout evidence);
      }
      return read;
    }
    const outcome = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    releaseCancelledTaskLoans(tree, children[0], inout bindings);
    if (outcome.byteLength == 0) return "";
    match (genericTypeShape(outcome)) {
      some(task) => {
        if (
          task.base == "Task"
          && (task.arguments.length == 1 || task.arguments.length == 2)
        ) {
          try consumeOwnedExpressionNode(
            module,
            modules,
            moduleIndex,
            tree,
            children[0],
            outcome,
            false,
            inout bindings
          );
          if (tree.nodes[children[0]].kind == ExpressionKind.identifierExpression) {
            const joined = identifierLookupName(tree.nodes[children[0]].value);
            releaseTaskLoans(inout bindings, joined);
          }
          if (task.arguments.length == 2) {
            return pendingThrowingCallType(
              task.arguments[0],
              task.arguments[1]
            );
          }
          // An await inside a larger expression hands its result to a frame
          // temporary of this type before the rest runs, as a hop does.
          if (index != tree.root) {
            recordExpressionResolution(modules, moduleIndex, tree, index, task.arguments[0], inout evidence);
          }
          return task.arguments[0].copyBytes(
            0,
            task.arguments[0].byteLength
          );
        }
      }
      none => {}
    }
    match (pendingAsyncCallShape(outcome)) {
      some(call) => {
        if (call.errorType.byteLength > 0) {
          return pendingThrowingCallType(call.successType, call.errorType);
        }
        if (index != tree.root) {
          recordExpressionResolution(modules, moduleIndex, tree, index, call.successType, inout evidence);
        }
        return call.successType.copyBytes(0, call.successType.byteLength);
      }
      none => {
        if (currentExecutorContext(bindings) == "thread.main"
          && awaitedCallHops(module, modules, moduleIndex, arena, tree, children[0], bindings)) {
          throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch,
            "Z0701",
            module.path,
            "this call is already on thread.main and cannot suspend; call it directly",
            node.line,
            node.column,
            5
          );
        }
        if (currentExecutorContext(bindings) == "thread.main"
          && awaitedReadHops(module, modules, moduleIndex, arena, tree, children[0], bindings)) {
          throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch,
            "Z0701",
            module.path,
            "this field read is already on thread.main and cannot suspend; read it directly",
            node.line,
            node.column,
            5
          );
        }
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "await requires an async call or Task value",
          node.line,
          node.column
        );
      }
    }
  }
  if (kind == ExpressionKind.spawnExpression && children.length == 1) {
    const asyncContext = valueBindingType(
      bindings,
      "__z_native_async_context"
    );
    // A synchronous thread.spawn body may start a child on thread.main, as
    // `task on thread.main` may.
    const workerBody = valueBindingType(bindings, "__z_native_thread_body") == "true";
    if (
      asyncContext.byteLength == 0
      && (!workerBody || tree.nodes[children[0]].kind != ExpressionKind.callExpression)
    ) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "task requires an enclosing async function",
        node.line,
        node.column
      );
    }
    if (currentExecutorContext(bindings) != "thread.main"
      && awaitedCallHops(module, modules, moduleIndex, arena, tree, children[0], bindings)) {
      evidence.awaitedHops.push(node.offset);
      return try inferPlacedCallType(
        module, modules, moduleIndex, arena, tree, index, "spawn",
        children[0], true, inout bindings, inout evidence
      );
    }
    if (asyncContext.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "task requires an enclosing async function",
        node.line,
        node.column
      );
    }
    if (tree.nodes[children[0]].kind != ExpressionKind.callExpression) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "task requires a direct async function or method call",
        node.line,
        node.column
      );
    }
    const outcome = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    if (outcome.byteLength == 0) return "";
    match (pendingAsyncCallShape(outcome)) {
      some(call) => {
        return taskEffectType(call.successType, call.errorType);
      }
      none => {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "task requires a direct async function or method call",
          node.line,
          node.column
        );
      }
    }
  }
  if (kind == ExpressionKind.newExpression) {
    if (
      value == "TaskScope"
      || importedStandardType(module, value, "std/async", "TaskScope")
    ) {
      if (children.length != 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "TaskScope construction expects no arguments",
          node.line,
          node.column
        );
      }
      return value.copyBytes(0, value.byteLength);
    }
    const constructionType = transparentTypeName(
      modules,
      moduleIndex,
      value
    );
    match (typeSymbolLocation(modules, moduleIndex, constructionType)) {
      some(surfaceLocation) => {
        const location = transparentTypeLocation(modules, surfaceLocation);
        if (
          modules[location.moduleIndex].symbols[location.symbolIndex].kind
          != ModuleSymbolKind.classSymbol
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `new requires a class type; construct ${value} as ${value}({ ... })`,
            node.line,
            node.column
          );
        }
        const constructionAffinity = typeHasMainExecutorLifecycle(
          modules,
          moduleIndex,
          constructionType
        ) ? "thread.main" : "";
        try requireMainExecutorContext(
          module,
          tree,
          index,
          bindings,
          constructionAffinity,
          `construction of class "${value}"`,
          inout evidence
        );
        match (
          in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
        ) {
          some(typeSignature) => {
            if (typeSignature.constructors.length > 0) {
              const declaredIn = ModuleSymbolLocation({
                moduleIndex: location.moduleIndex, symbolIndex: location.symbolIndex,
              });
              const chosen = try selectConstructor(module, modules, moduleIndex, arena, tree, index, bindings,
                declaredIn, typeSignature);
              const constructed = view typeSignature.constructors[chosen];
              if (constructed.overloaded && bindingsInGenericBody(bindings)) {
                evidence.genericOverloadChoices.set(node.offset, chosen);
              }
              const className = copy modules[location.moduleIndex].symbols[location.symbolIndex].name;
              if (!constructorVisible(modules, moduleIndex, bindings, declaredIn, value, constructed)) {
                const problem = constructed.visibility == "private"
                  ? `constructor for class "${value}" is private`
                  : `constructor for class "${className}" is internal to its package`;
                throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path, problem, node.line, node.column);
              }
              let substitutions = Array<NativeValueBinding>();
              let callableSignature = constructorCallable(modules, moduleIndex, declaredIn, typeSignature, value,
                constructed.signature, inout substitutions);
              if (constructed.overloaded) {
                callableSignature.overloadMember = `${className}.${overloadMethodName(constructed)}`;
              }
              return try inferSignatureCallType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                index,
                index,
                children,
                inout bindings,
                "",
                "",
                `${className}.constructor`,
                callableSignature,
                substitutions,
                location.moduleIndex,
                location.symbolIndex,
                "constructor",
                inout evidence
              );
            }
            if (
              children.length != 1
              || tree.nodes[children[0]].kind != ExpressionKind.objectExpression
            ) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "synthesized class initialization requires one object literal",
                node.line,
                node.column
              );
            }
            const contextual = try inferContextualObjectExpressionNode(
              module,
              modules,
              moduleIndex,
              arena,
              tree,
              children[0],
              value,
              inout bindings,
              inout evidence
            );
            if (contextual.byteLength > 0) return contextual;
          }
          none => {}
        }
      }
      none => {}
    }
    return "";
  }
  if (kind == ExpressionKind.variantExpression) {
    if (children.length == 2) {
      const variantName = tree.nodes[children[0]].value.copyBytes(
        0,
        tree.nodes[children[0]].value.byteLength
      );
      match (matchShape(modules, moduleIndex, value)) {
        some(shape) => {
          const variantIndex = matchVariantIndex(shape, variantName);
          if (variantIndex < shape.variants.length) {
            const expected = shape.variants[variantIndex].payloadType.copyBytes(
              0,
              shape.variants[variantIndex].payloadType.byteLength
            );
            let payloadOwner = "";
            if (stringStartsWith(expected, "view ")) {
              payloadOwner = storedViewOwnerForExpression(
                bindings,
                tree,
                children[1]
              );
              if (
                payloadOwner.byteLength == 0
                || !expressionHasProvenBorrowedStorage(
                  bindings,
                  tree,
                  children[1]
                )
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "a view can enter Option only from proven borrowed storage",
                  tree.nodes[children[1]].line,
                  tree.nodes[children[1]].column
                );
              }
            }
            let actual = "";
            if (tree.nodes[children[1]].kind == ExpressionKind.objectExpression) {
              actual = try inferContextualObjectExpressionNode(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                children[1],
                expected,
                inout bindings,
                inout evidence
              );
            } else if (buildsBareResult(tree, children[1])) {
              actual = try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree,
                children[1], expected, inout bindings, inout evidence);
            } else {
              actual = try inferExpressionNodeType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                children[1],
                inout bindings,
                inout evidence
              );
            }
            if (payloadOwner.byteLength > 0) {
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                payloadOwner
              );
            }
            let requiredPayload = expected.copyBytes(0, expected.byteLength);
            if (
              payloadOwner.byteLength > 0
              && !viewOwnerIsOwnerless(payloadOwner)
              && stringStartsWith(expected, "view ")
            ) {
              requiredPayload = expected.copyBytes(5, expected.byteLength);
            }
            try requireExpressionType(
              module,
              modules,
              moduleIndex,
              tree,
              children[1],
              requiredPayload,
              actual,
              bindings
            );
            if (typeIsClassReference(
              module,
              modules,
              moduleIndex,
              requiredPayload
            )) {
              try invalidateLocallyContainedClassNode(
                module,
                tree,
                children[1],
                inout bindings
              );
            }
            let storedViewVisiting = Array<String>();
            const storedViewPayload = typeContainsStoredView(
              modules,
              moduleIndex,
              expected,
              storedViewVisiting
            );
            if (storedViewPayload) {
              const storedPayloadOwner = storedViewOwnerForExpression(
                bindings,
                tree,
                children[1]
              );
              if (storedPayloadOwner.byteLength == 0) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `view-bearing variant "${value}.${variantName}" requires proven stored provenance`,
                  tree.nodes[children[1]].line,
                  tree.nodes[children[1]].column
                );
              }
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                storedPayloadOwner
              );
            } else {
              let enumViewVisiting = Array<String>();
              if (typeContainsStoredView(
                modules,
                moduleIndex,
                value,
                enumViewVisiting
              )) {
                const ownerlessOwner = ownerlessViewOwner();
                setExpressionViewOrigin(
                  inout bindings,
                  tree.nodes[index].offset,
                  ownerlessOwner
                );
              }
            }
            if (!stringStartsWith(expected, "view ")) try consumeOwnedExpressionNode(
              module,
              modules,
              moduleIndex,
              tree,
              children[1],
              expected,
              storedViewPayload,
              inout bindings
            );
          }
        }
        none => {}
      }
    }
    return value.copyBytes(0, valueLength);
  }
  if (kind == ExpressionKind.matchExpression) {
    const matched = try inferMatchExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      index,
      inout bindings,
      inout evidence
    );
    // Lowering gives a match value a temporary of this type wherever the
    // match sits in its expression.
    recordExpressionResolution(modules, moduleIndex, tree, index, matched, inout evidence);
    return matched;
  }
  if (kind == ExpressionKind.argumentReferenceExpression && children.length == 1) {
    if (value == "out") {
      const bindingName = identifierLookupName(tree.nodes[children[0]].value);
      return valueBindingType(bindings, bindingName);
    }
    return try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
  }
  if (kind == ExpressionKind.memberExpression && children.length == 1) {
    // `build.<fact>`: a boolean the build mode decides (comptime.zs).
    if (namesBuildImport(module, tree, children[0], bindings)) {
      const fact = identifierLookupName(value);
      if (!buildFactKnown(fact)) {
        throw codedModuleResolutionError(ModuleResolveErrorKind.unknownMember, "Z0501", module.path,
          `std/build has no fact "${fact}"; it provides \`build.release\``,
          node.line, node.column, 1);
      }
      evidence.buildFactReads.push(tree.nodes[children[0]].offset);
      return "boolean";
    }
    // `target.<fact>`: a boolean the module's target decides (comptime.zs).
    if (namesTargetImport(module, tree, children[0], bindings)) {
      const fact = identifierLookupName(value);
      if (!targetFactKnown(fact)) {
        throw codedModuleResolutionError(ModuleResolveErrorKind.unknownMember, "Z0501", module.path,
          `std/target has no fact "${fact}"; ${targetFactList()}`,
          node.line, node.column, 1);
      }
      evidence.targetFactReads.push(tree.nodes[children[0]].offset);
      return "boolean";
    }
    match (foreignValueSymbolLocation(modules, moduleIndex, tree, index, bindings)) {
      some(location) => {
        const targetName = valueSymbolTargetName(modules, location);
        recordForeignValueResolution(
          modules,
          moduleIndex,
          tree,
          index,
          modules[location.moduleIndex].symbols[
            location.symbolIndex
          ].valueType,
          targetName,
          inout evidence
        );
        return modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].valueType.copyBytes(
          0,
          modules[location.moduleIndex].symbols[
            location.symbolIndex
          ].valueType.byteLength
        );
      }
      none => {}
    }
    // `util.plain` read as a value; the lookup leaves a local that shadows
    // the namespace to be read as itself.
    let root = children[0];
    while (tree.nodes[root].kind == ExpressionKind.memberExpression && tree.nodes[root].children.length == 1) {
      root = tree.nodes[root].children[0];
    }
    if (tree.nodes[root].kind == ExpressionKind.identifierExpression) {
      const spelled = typeExpressionName(tree, index);
      const functionValue = try inferFunctionValueType(module, modules, moduleIndex, tree, index, bindings,
        spelled, inout evidence);
      match (functionValue) {
        some(callableType) => return callableType;
        none => {}
      }
    }
    try requireNamespaceValueRead(module, modules, moduleIndex, tree, index, bindings);
    let receiverType = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[0], receiverType);
    receiverType = builtinTypeName(modules, moduleIndex, receiverType);
    if (!node.optionalAccess) try requireNonnullableMemberReceiver(module, modules, moduleIndex, tree, children[0], receiverType);
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      children[0],
      receiverType,
      inout evidence
    );
    const memberName = identifierLookupName(value);
    if (receiverType.byteLength == 0) {
      const candidateType = typeExpressionName(tree, children[0]);
      match (objectiveCClassPropertyShape(
        modules,
        moduleIndex,
        candidateType,
        memberName
      )) {
        some(property) => {
          let requiredAffinity = property.executorAffinity.copyBytes(
            0,
            property.executorAffinity.byteLength
          );
          if (requiredAffinity.byteLength == 0) {
            requiredAffinity = aggregateExecutorAffinity(
              modules,
              property.ownerModuleIndex,
              property.ownerSymbolIndex
            );
          }
          try requireMainExecutorContext(
            module,
            tree,
            index,
            bindings,
            requiredAffinity,
            `Objective-C class property "${candidateType}.${memberName}"`,
            inout evidence
          );
          recordExpressionResolution(
            modules,
            moduleIndex,
            tree,
            index,
            property.typeName,
            inout evidence
          );
          return property.typeName.copyBytes(
            0,
            property.typeName.byteLength
          );
        }
        none => {}
      }
      // `type Maybe = Option<String>; Maybe.none`.
      const aliased = aliasedVariantOwner(modules, moduleIndex, candidateType);
      const caseOwner = aliased.byteLength > 0 ? copy aliased : copy candidateType;
      match (matchShape(modules, moduleIndex, caseOwner)) {
        some(shape) => {
          const variantIndex = matchVariantIndex(shape, memberName);
          if (
            variantIndex < shape.variants.length
            && shape.variants[variantIndex].payloadType.byteLength == 0
          ) {
            let enumViewVisiting = Array<String>();
            if (typeContainsStoredView(
              modules,
              moduleIndex,
              candidateType,
              enumViewVisiting
            )) {
              const ownerlessOwner = ownerlessViewOwner();
              setExpressionViewOrigin(
                inout bindings,
                node.offset,
                ownerlessOwner
              );
            }
            if (aliased.byteLength > 0) {
              recordExpressionResolution(modules, moduleIndex, tree, index, aliased, inout evidence);
              return aliased;
            }
            return candidateType;
          }
          if (variantIndex < shape.variants.length) {
            const displayed = sourceTypeDisplayName(modules, moduleIndex, candidateType);
            throw missingPayloadError(module, tree, index, displayed, memberName);
          }
          // `Level.middle` or `json.JsonValue.null`: no such variant. A
          // header's enum reads on, as its constants may be named otherwise.
          if (
            variantIndex >= shape.variants.length
            && sourceEnumType(modules, moduleIndex, candidateType)
          ) {
            throw unknownVariantError(module, modules, moduleIndex, tree, index, candidateType, shape);
          }
        }
        none => {}
      }
      // `native.Z_UNDEFINED`: a header namespace's member that its contract
      // does not have (a float macro, say) is not a value. A type, a
      // function, or a C++ namespace below the import still reads on.
      if (tree.nodes[children[0]].kind == ExpressionKind.identifierExpression) {
        const namespaceIndex = moduleSymbolIndex(modules[moduleIndex], tree.nodes[children[0]].value);
        if (
          namespaceIndex < modules[moduleIndex].symbols.length
          && modules[moduleIndex].symbols[namespaceIndex].kind == ModuleSymbolKind.namespaceSymbol
          && modules[moduleIndex].symbols[namespaceIndex].foreignHeader.byteLength > 0
        ) {
          const qualified = `${tree.nodes[children[0]].value}.${memberName}`;
          const below = `${qualified}.`;
          let known = moduleSymbolIndex(modules[moduleIndex], qualified) < modules[moduleIndex].symbols.length;
          for (const symbol of modules[moduleIndex].symbols) {
            if (!known && stringStartsWith(symbol.name, below)) known = true;
          }
          if (!known) throw resolutionError(
            ModuleResolveErrorKind.missingExport,
            module.path,
            `native contract for "${modules[moduleIndex].symbols[namespaceIndex].foreignHeader}" has no checked value "${memberName}"`,
            node.line,
            node.column
          );
        }
      }
      const staticMethod = try inferStaticMethodValueType(module, modules, moduleIndex, tree, index, bindings,
        inout evidence);
      if (staticMethod.byteLength > 0) return staticMethod;
      try requireObjectiveCClassValue(module, modules, moduleIndex, tree, index);
      const vectorZero = try vectorZeroType(module, modules, moduleIndex, tree, index, inout evidence);
      if (vectorZero.byteLength > 0) return vectorZero;
      try requireBuiltinStaticMember(module, modules, moduleIndex, tree, index, "member");
      try requireBareVariantContext(module, modules, moduleIndex, tree, index, memberName, bindings);
      if (moduleSymbolIndex(modules[moduleIndex], candidateType) >= modules[moduleIndex].symbols.length) {
        if (candidateType == "Option" && memberName == "some") {
          throw missingPayloadError(module, tree, index, candidateType, memberName);
        }
        if (candidateType == "Result" && (memberName == "success" || memberName == "failure")) {
          const placeType = contextualExpectedType(bindings, tree, index);
          const expectedResult = transparentTypeName(modules, moduleIndex, placeType);
          match (genericTypeShape(expectedResult)) {
            some(shape) => if (shape.base == "Result" && shape.arguments.length == 2) {
              if (memberName == "failure" || shape.arguments[0] != "void") {
                throw missingPayloadError(module, tree, index, candidateType, memberName);
              }
              recordExpressionResolution(modules, moduleIndex, tree, index, expectedResult, inout evidence);
              return expectedResult;
            }
            none => {}
          }
          throw untypedResultError(module, tree, index, memberName);
        }
      }
      return "";
    }
    let receiverValueType = receiverType.copyBytes(0, receiverType.byteLength);
    if (node.optionalAccess) {
      match (optionalReceiverPayloadType(receiverType)) {
        some(payload) => receiverValueType = payload.copyBytes(
          0,
          payload.byteLength
        );
        none => throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `optional access requires Option<T>, found ${receiverType}`,
          tree.nodes[children[0]].line,
          tree.nodes[children[0]].column
        );
      }
    }
    const receiverWasView = stringStartsWith(receiverValueType, "view ");
    if (receiverWasView) {
      receiverValueType = receiverValueType.copyBytes(5, receiverValueType.byteLength);
    }
    if (node.optionalAccess || receiverWasView) try requireNonnullableMemberReceiver(
      module, modules, moduleIndex, tree, children[0], receiverValueType
    );
    receiverValueType = boundObjectiveCClass(modules, moduleIndex, bindings, receiverValueType);
    if (memberName == "length" || memberName == "capacity") {
      const lengthOwnerType = transparentTypeName(modules, moduleIndex, receiverValueType);
      let fixedLength = false;
      if (memberName == "length") {
        match (fixedArrayShape(lengthOwnerType)) {
          some(_) => fixedLength = true;
          none => {}
        }
      }
      if (fixedLength || (memberName == "length" ? collectionHasLength(lengthOwnerType) : collectionHasCapacity(lengthOwnerType))) {
        const lengthType = memberAccessType(tree, index, "usize", inout evidence);
        recordExpressionResolution(modules, moduleIndex, tree, index, lengthType, inout evidence);
        return lengthType;
      }
    }
    if (
      receiverValueType == "embed.StaticBytes"
      && memberName == "length"
    ) {
      const lengthType = memberAccessType(tree, index, "usize", inout evidence);
      recordExpressionResolution(modules, moduleIndex, tree, index, lengthType, inout evidence);
      return lengthType;
    }
    if ((receiverValueType == "String" || receiverValueType == "TextBuffer")
      && (memberName == "byteLength" || memberName == "isEmpty")) {
      const propertyValueType = memberName == "byteLength" ? "usize" : "boolean";
      const propertyType = memberAccessType(tree, index, propertyValueType, inout evidence);
      recordExpressionResolution(modules, moduleIndex, tree, index, propertyType, inout evidence);
      return propertyType;
    }
    if (receiverValueType == "TaskControl"
      || importedStandardType(module, receiverValueType, "std/async", "TaskControl")) {
      if (memberName != "accepted" && memberName != "isCancellationRequested") {
        throw resolutionError(ModuleResolveErrorKind.unknownMember, module.path,
          `TaskControl has no property "${memberName}"; call requestCancel instead`,
          node.line, node.column);
      }
      const propertyType = memberAccessType(tree, index, "boolean", inout evidence);
      recordExpressionResolution(modules, moduleIndex, tree, index, propertyType, inout evidence);
      return propertyType;
    }
    match (aggregateFieldShape(modules, moduleIndex, receiverValueType, memberName)) {
      some(field) => {
        let receiverCleanupVisiting = Array<String>();
        const receiverRoot = expressionStorageRootName(tree, children[0]);
        // A class a call or `new` made lives to the end of its statement, so
        // its members, and theirs, read as a named binding's do.
        const classTemporary = !node.optionalAccess && (
          ((tree.nodes[children[0]].kind == ExpressionKind.callExpression
            || tree.nodes[children[0]].kind == ExpressionKind.newExpression)
            && typeIsClassReference(module, modules, moduleIndex, receiverValueType))
          || expressionIsTemporaryMemberPath(tree, children[0]));
        if (receiverRoot.byteLength == 0 && !classTemporary
          && !typeIsNativeObjCReference(modules, moduleIndex, receiverValueType)
          && typeHasCleanup(modules, moduleIndex, receiverValueType, receiverCleanupVisiting)) {
          // `temporary?.field` reads the field and then destroys the
          // temporary, so the field must not need a view of it.
          let temporaryFieldVisiting = Array<String>();
          if (!node.optionalAccess) {
            throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
              "a cleanup-bearing temporary must be bound before borrowing one of its members",
              tree.nodes[children[0]].line, tree.nodes[children[0]].column);
          }
          if (typeHasCleanup(modules, moduleIndex, field.typeName, temporaryFieldVisiting)) {
            throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
              "a cleanup-bearing optional field projection requires a named owner binding",
              tree.nodes[children[0]].line, tree.nodes[children[0]].column);
          }
        }
        const nativeSubclassContext = valueBindingType(bindings, "__z_native_objc_subclass_base");
        if (nativeSubclassContext.byteLength > 0) {
          try requireNativeReferenceAvailability(module, modules, moduleIndex, receiverValueType, node.line, node.column);
          try requireNativeAvailability(module, field.objectiveCAvailability, field.name, node.line, node.column);
        }
        match (typeSymbolLocation(modules, moduleIndex, receiverValueType)) {
          some(location) => {
            match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
              some(signature) => {
                if (signature.foreignKind == "viewRecord" && !receiverWasView) {
                  throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    `native record "${receiverValueType}" can only be inspected through a view`,
                    node.line,
                    node.column
                  );
                }
              }
              none => {}
            }
          }
          none => {}
        }
        if (field.foreignUnion) {
          if (
            valueBindingType(bindings, "__z_native_unsafe_union_access")
            != "true"
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `native union member "${memberName}" requires an unsafe boundary`,
              node.line,
              node.column
            );
          }
        }
        try requireVisibleField(
          module,
          modules,
          moduleIndex,
          tree,
          index,
          bindings,
          field
        );
        let requiredAffinity = field.executorAffinity.copyBytes(
          0,
          field.executorAffinity.byteLength
        );
        if (requiredAffinity.byteLength == 0) {
          requiredAffinity = aggregateExecutorAffinity(
            modules,
            field.ownerModuleIndex,
            field.ownerSymbolIndex
          );
        }
        try requireMainExecutorContext(
          module,
          tree,
          index,
          bindings,
          requiredAffinity,
          `field "${field.ownerName}.${field.name}"`,
          inout evidence
        );
        let fieldType = field.typeName.copyBytes(
          0,
          field.typeName.byteLength
        );
        if (
          node.optionalAccess
          && field.objectiveCGetter.byteLength > 0
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `optional Objective-C property access "${field.name}" remains deferred in the native compiler`,
            node.line,
            node.column
          );
        }
        if (node.optionalAccess) {
          let projectedType = fieldType.copyBytes(0, fieldType.byteLength);
          let lentPayload = "";
          let visiting = Array<String>();
          if (typeHasCleanup(
            modules,
            moduleIndex,
            projectedType,
            visiting
          )) {
            // A stored value with cleanup is borrowed, not copied. A stored
            // Option lends its payload, so the result stays flat. What a
            // borrow of a reference is has no rule yet.
            const storedType = transparentTypeName(modules, moduleIndex, fieldType);
            let unsettled = "";
            let referenceType = copy storedType;
            match (optionalReceiverPayloadType(storedType)) {
              some(payload) => {
                referenceType = transparentTypeName(modules, moduleIndex, payload);
                match (optionalReceiverPayloadType(referenceType)) {
                  some(_) => unsettled = "a nested Option";
                  none => {
                    lentPayload = copy payload;
                    projectedType = copy storedType;
                  }
                }
              }
              none => {}
            }
            if (typeIsClassReference(module, modules, moduleIndex, referenceType)) unsettled = "a class reference";
            if (typeIsNativeObjCReference(modules, moduleIndex, referenceType)) unsettled = "a native reference";
            if (unsettled.byteLength > 0) {
              throw codedModuleResolutionError(
                ModuleResolveErrorKind.unsupportedLowering,
                "Z1000",
                module.path,
                `field "${memberName}" holds ${unsettled} with cleanup, which optional chaining cannot read in the native compiler yet; match on the receiver`,
                node.line,
                node.column,
                memberName.byteLength
              );
            }
            projectedType = `view ${projectedType}`;
            // The view points into the receiver's storage: tie it to that
            // owner, as `view` ties its operand.
            let lender = expressionViewOrigin(bindings, tree.nodes[children[0]].offset);
            if (lender.byteLength == 0) {
              lender = valueBindingViewOwner(bindings, receiverRoot);
              if (lender.byteLength == 0) lender = copy receiverRoot;
            }
            if (lender.byteLength > 0) setExpressionViewOrigin(inout bindings, node.offset, lender);
          }
          fieldType = liftOptionalAccess(tree, index, projectedType, inout evidence);
          if (lentPayload.byteLength > 0) fieldType = `Option<view ${lentPayload}>`;
        }
        if (field.viewLifetime.byteLength > 0) {
          setExpressionViewOrigin(
            inout bindings,
            node.offset,
            field.viewLifetime
          );
        }
        let fieldViewVisiting = Array<String>();
        if (
          field.viewLifetime.byteLength == 0
          && typeContainsStoredView(
            modules,
            moduleIndex,
            field.typeName,
            fieldViewVisiting
          )
        ) {
          let receiverOwner = storedViewOwnerForExpression(
            bindings,
            tree,
            children[0]
          );
          // A local Arena bundle owns the storage its view fields point into.
          if (receiverOwner.byteLength == 0 && tree.nodes[children[0]].kind == ExpressionKind.identifierExpression) {
            const bundle = identifierLookupName(tree.nodes[children[0]].value);
            const bundleType = valueBindingType(bindings, bundle);
            if (typeIsArenaOwnerBundle(modules, moduleIndex, bundleType)) receiverOwner = bundle;
          }
          if (receiverOwner.byteLength == 0) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `view-bearing field "${memberName}" requires a named composite owner`,
              tree.nodes[children[0]].line,
              tree.nodes[children[0]].column
            );
          }
          setExpressionViewOrigin(
            inout bindings,
            node.offset,
            receiverOwner
          );
        }
        recordExpressionResolution(
          modules,
          moduleIndex,
          tree,
          index,
          fieldType,
          inout evidence
        );
        return fieldType;
      }
      none => {}
    }
    if (hasKnownAggregate(modules, moduleIndex, receiverValueType)
      || typeIsNativeObjCReference(modules, moduleIndex, receiverValueType)
      || typeIsZTrait(modules, moduleIndex, receiverValueType)
      || membersAreKnown(module, modules, moduleIndex, bindings, receiverValueType)) {
      const shownType = shownTypeName(receiverValueType);
      throw resolutionError(
        ModuleResolveErrorKind.unknownMember,
        module.path,
        `type ${shownType} has no field ${memberName}`,
        node.line,
        node.column
      );
    }
    return "";
  }
  if (kind == ExpressionKind.unaryExpression && children.length == 1) {
    const operand = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[0], operand);
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      children[0],
      operand,
      inout evidence
    );
    // A specialization is checked with its type arguments in place of the
    // parameters, so it finds the moves its generic body checked by offset.
    const typeParameterOperand = typeMentionsActiveTypeParameter(bindings, operand);
    if (value == "move" && typeParameterOperand) {
      evidence.typeParameterMoves.add(tree.nodes[index].offset);
    }
    const result = try unaryOperatorType(
      module,
      modules,
      moduleIndex,
      tree,
      index,
      value,
      operand,
      typeParameterOperand
        || (value == "move" && modules[moduleIndex].semanticEvidence.typeParameterMoves.has(tree.nodes[index].offset))
    );
    if (value == "view" && result.byteLength > 0) {
      const operandIndex = children[0];
      const localRoot = expressionStorageRootName(tree, operandIndex);
      if (localRoot.byteLength == 0) throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "`view` requires a named local owner",
        tree.nodes[operandIndex].line,
        tree.nodes[operandIndex].column
      );
      const inheritedOwner = valueBindingViewOwner(bindings, localRoot);
      const owner = inheritedOwner.byteLength > 0
        ? inheritedOwner.copyBytes(0, inheritedOwner.byteLength)
        : localRoot.copyBytes(0, localRoot.byteLength);
      if (typeIsClassReference(module, modules, moduleIndex, operand)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "`view` projects value storage rather than ARC class identity",
          tree.nodes[operandIndex].line,
          tree.nodes[operandIndex].column
        );
      }
      const projectedPath = expressionDirectFieldPath(tree, operandIndex);
      if (inheritedOwner.byteLength == 0 && projectedPath != localRoot) {
        try requireProjectedCapabilityValuePath(
          module,
          modules,
          moduleIndex,
          tree,
          operandIndex,
          bindings,
          false
        );
      }
      setExpressionViewOrigin(
        inout bindings,
        tree.nodes[index].offset,
        owner
      );
    }
    if (value == "move" && result.byteLength > 0) {
      if (tree.nodes[children[0]].kind == ExpressionKind.identifierExpression) {
        const moved = identifierLookupName(tree.nodes[children[0]].value);
        const sharedCapture = sharedCaptureBindingName(moved);
        if (valueBindingType(bindings, sharedCapture) == "true") {
          throw sharedCaptureMoveError(module, moved, tree.nodes[children[0]].line, tree.nodes[children[0]].column);
        }
      }
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        children[0],
        operand,
        true,
        inout bindings
      );
    }
    return result;
  }
  if (kind == ExpressionKind.binaryExpression && children.length == 2) {
    // Apply destination width to literal shifts before validating the operation.
    // Named values are inferred normally and are never implicitly converted.
    let operandContext = "";
    if (value == "<<" || value == ">>") {
      operandContext = contextualExpectedType(bindings, tree, index);
    }
    let left = operandContext.byteLength > 0
      ? try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree, children[0], operandContext, inout bindings, inout evidence)
      : try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[0], left);
    if (value == "??") {
      return try inferFallbackExpressionType(module, modules, moduleIndex, arena, tree, index, left,
        inout bindings, inout evidence);
    }
    if (value == "instanceof") {
      left = boundObjectiveCClass(modules, moduleIndex, bindings, left);
      if (tree.nodes[children[0]].kind == ExpressionKind.identifierExpression) {
        const checkedName = identifierLookupName(tree.nodes[children[0]].value);
        const narrowedFrom = valueBindingNarrowedFrom(bindings, checkedName);
        if (narrowedFrom.byteLength > 0 && typeIsZTrait(modules, moduleIndex, narrowedFrom)) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `"${checkedName}" is already narrowed to ${left} here; instanceof has nothing to check`,
            tree.nodes[children[0]].line, tree.nodes[children[0]].column);
        }
      }
      if (left.byteLength > 0 && typeIsZTrait(modules, moduleIndex, left)) {
        try requireTraitInstanceTarget(module, modules, moduleIndex, tree, children[0], children[1], left);
        recordInstanceTarget(modules, moduleIndex, tree, children[1], inout evidence);
        recordExpressionResolution(modules, moduleIndex, tree, children[0], left, inout evidence);
        recordExpressionResolution(modules, moduleIndex, tree, index, "boolean", inout evidence);
        return "boolean";
      }
      const handle = heldHandleType(modules, moduleIndex, left);
      if (handle.byteLength > 0) {
        try requireHandleInstanceTarget(module, modules, moduleIndex, tree, children[1], handle);
        recordInstanceTarget(modules, moduleIndex, tree, children[1], inout evidence);
        recordExpressionResolution(modules, moduleIndex, tree, children[0], left, inout evidence);
        recordExpressionResolution(modules, moduleIndex, tree, index, "boolean", inout evidence);
        return "boolean";
      }
      if (
        left.byteLength > 0
        && !isNativeObjectiveCObjectType(modules, moduleIndex, left)
        && !isNativeObjCSubclassType(modules, moduleIndex, left)
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `instanceof expects an Objective-C object or a C object on the left, found ${left}`,
          tree.nodes[children[0]].line,
          tree.nodes[children[0]].column
        );
      }
      const targetName = typeExpressionName(tree, children[1]);
      let targetIsObjectiveCClass = false;
      if (targetName.byteLength > 0) {
        match (typeSymbolLocation(modules, moduleIndex, targetName)) {
          some(location) => {
            const symbol = view modules[location.moduleIndex]
              .symbols[location.symbolIndex];
            if (symbol.kind == ModuleSymbolKind.classSymbol) {
              match (in symbol.typeSignature) {
                some(signature) => {
                  // A Z class that extends an Objective-C class is one too.
                  if (signature.foreignKind == "objcSubclass") {
                    try requireInstanceTypeArguments(module, symbol, tree, children[1]);
                  }
                  targetIsObjectiveCClass = signature.foreignKind == "objcInterface"
                    || signature.foreignKind == "objcSubclass";
                }
                none => {}
              }
            }
          }
          none => {}
        }
      }
      // A built-in type such as `i32` names no symbol; only a header type
      // without attached metadata is left for a later check.
      if (
        targetName.byteLength == 0
        || (!targetIsObjectiveCClass && !isUnresolvedExternalType(modules, moduleIndex, targetName))
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "instanceof expects an imported Objective-C class or a Z class that extends one on the right",
          tree.nodes[children[1]].line,
          tree.nodes[children[1]].column
        );
      }
      recordInstanceTarget(modules, moduleIndex, tree, children[1], inout evidence);
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        children[0],
        left,
        inout evidence
      );
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        index,
        "boolean",
        inout evidence
      );
      return "boolean";
    }
    if (value == "&&" || value == "||") {
      const beforeRight = copyValueBindings(bindings);
      let rightBindings = copyValueBindings(bindings);
      narrowCondition(
        tree,
        children[0],
        value == "&&",
        inout rightBindings
      );
      const right = try inferExpressionNodeType(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        children[1],
        inout rightBindings,
        inout evidence
      );
      try requireSettledExpressionType(module, tree, children[1], right);
      mergeBindingFlowStates(inout bindings, beforeRight, rightBindings);
      const result = try binaryOperatorType(
        module,
        modules,
        moduleIndex,
        tree,
        index,
        value,
        left,
        right
      );
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        children[0],
        left,
        inout evidence
      );
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        children[1],
        right,
        inout evidence
      );
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        index,
        result,
        inout evidence
      );
      return result;
    }
    let right = operandContext.byteLength > 0
      ? try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree, children[1], operandContext, inout bindings, inout evidence)
      : try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[1], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[1], right);
    if (left.byteLength == 0 || right.byteLength == 0) {
      // A bare `Option.none` has no type here, so nothing below would refuse it.
      if ((value == "==" || value == "!=")
        && (buildsOptionNone(tree, children[0]) || buildsOptionNone(tree, children[1]))) {
        throw resolutionError(ModuleResolveErrorKind.invalidOperator, module.path,
          `operator ${value} cannot compare an Option; use match to see whether it has a value`,
          node.line, node.column);
      }
      return "";
    }
    try contextualizeNumericOperands(module, modules, moduleIndex, tree, children[0], children[1],
      bindings, inout left, inout right, inout evidence);
    if (
      left == right
      && isActiveTypeParameter(bindings, left)
      && (
        value == "<"
        || value == "<="
        || value == ">"
        || value == ">="
        || value == "=="
        || value == "!="
      )
    ) {
      recordExpressionResolution(modules, moduleIndex, tree, children[0], left, inout evidence);
      recordExpressionResolution(modules, moduleIndex, tree, children[1], right, inout evidence);
      return "boolean";
    }
    left = boundObjectiveCClass(modules, moduleIndex, bindings, left);
    right = boundObjectiveCClass(modules, moduleIndex, bindings, right);
    if (right == "null") left = typeBeforeNullCheck(tree, children[0], left, bindings);
    else if (left == "null") right = typeBeforeNullCheck(tree, children[1], right, bindings);
    const result = try binaryOperatorType(
      module,
      modules,
      moduleIndex,
      tree,
      index,
      value,
      left,
      right
    );
    recordVectorOperand(modules, moduleIndex, tree, children[0], left, inout evidence);
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      children[0],
      left,
      inout evidence
    );
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      children[1],
      right,
      inout evidence
    );
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      index,
      result,
      inout evidence
    );
    return result;
  }
  if (kind == ExpressionKind.valueBlockExpression || kind == ExpressionKind.unsafeExpression) {
    const statements = copyIndices(node.statements);
    if (statements.length == 0) {
      if (kind == ExpressionKind.valueBlockExpression) return "";
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "a value-producing block must `select` a value on every path", node.line, node.column);
    }
    let blockBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout blockBindings);
    // An `unsafe` block is a value block whose statements may use the
    // operations `unsafe` allows.
    if (kind == ExpressionKind.unsafeExpression) {
      addValueBinding(inout blockBindings, "__z_native_unsafe_union_access", "true");
      addValueBinding(inout blockBindings, "__z_native_unsafe_context", "true");
    }
    // A `select` anywhere in the block's own statements gives the block its
    // value and leaves it: the block is the nearest value construct.
    const expectedType = contextualExpectedType(bindings, tree, index);
    const blockSelectBinding = loopSelectTypeBindingName();
    addValueBinding(inout blockBindings, blockSelectBinding, expectedType);
    const blockBindingIndex = blockBindings.length;
    const expectedReturn = returnBindingType(bindings);
    let statementIndex: usize = 0;
    while (statementIndex + 1 < statements.length) {
      releaseUnusedViewBindings(
        arena,
        statements,
        statementIndex,
        blockBindingIndex,
        inout blockBindings
      );
      const heldViews = holdViewsUsedAfter(arena, statements, statementIndex + 1, inout blockBindings);
      const continues = try inferStatement(
        module,
        modules,
        moduleIndex,
        arena,
        statements[statementIndex],
        inout blockBindings,
        inout evidence,
        expectedReturn
      );
      releaseHeldViews(heldViews, inout blockBindings);
      if (!continues) {
        // Every path through this statement gave a value or left the
        // function; what follows it in the block cannot run.
        const leftValue = try valueBlockLeftEarly(module, modules, moduleIndex, arena, statements,
          statementIndex, expectedType, evidence);
        if (leftValue != "__z_never") copyBindingFlowStates(inout bindings, blockBindings);
        return leftValue;
      }
      statementIndex = statementIndex + 1;
    }
    releaseUnusedViewBindings(
      arena,
      statements,
      statements.length - 1,
      blockBindingIndex,
      inout blockBindings
    );
    const lastValue = try inferMatchArmStatementType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      statements[statements.length - 1],
      expectedType,
      blockBindingIndex,
      inout blockBindings,
      inout evidence
    );
    try requireSelectedBlockValue(module, arena, statements[statements.length - 1], lastValue);
    const result = try valueBlockType(module, modules, moduleIndex, arena, statements, lastValue, expectedType,
      evidence);
    const resultOwner = storedViewOwnerForStatement(
      arena,
      statements[statements.length - 1],
      blockBindings
    );
    copyBindingFlowStates(inout bindings, blockBindings);
    if (resultOwner.byteLength > 0) setExpressionViewOrigin(
      inout bindings,
      node.offset,
      resultOwner
    );
    return result;
  }
  if (kind == ExpressionKind.asyncScopeExpression) {
    // A scope whose value is the `select` that leaves it. The body is checked
    // as the statement form is: its own task loans, and its handle when named.
    const asyncContext = valueBindingType(bindings, "__z_native_async_context");
    if (asyncContext.byteLength == 0) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0703", module.path,
        "async scope requires an enclosing async function", node.line, node.column, 1);
    }
    const scopeStatements = copyIndices(node.statements);
    let scopeBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout scopeBindings);
    openTaskLoanScope(inout scopeBindings);
    if (node.value.byteLength > 0) {
      const visible = valueBindingType(bindings, node.value);
      if (visible.byteLength > 0) {
        let handleLine = node.line;
        let handleColumn = node.column;
        if (node.labels.length == 3) {
          handleLine = decimalLabel(node.labels[1]);
          handleColumn = decimalLabel(node.labels[2]);
        }
        throw moduleResolutionError(ModuleResolveErrorKind.duplicateBinding, module.path,
          `duplicate local "${node.value}"`, handleLine, handleColumn);
      }
      addValueBinding(inout scopeBindings, node.value, "TaskScope");
    }
    // A contextual type checks every `select`; without one the first decides.
    // An expression that begins with this scope shares its offset, and the
    // contextual type recorded there is that expression's, not the scope's.
    let beginsLargerExpression = false;
    let other: usize = 0;
    while (other < tree.nodes.length) {
      if (other != index && tree.nodes[other].offset == node.offset) beginsLargerExpression = true;
      other = other + 1;
    }
    const contextualValue = contextualExpectedType(bindings, tree, index);
    let expectedValue = beginsLargerExpression ? "" : copy contextualValue;
    // `attempt async scope { ... }`: the scope is an error boundary. A `try`
    // or `throw` inside fails the scope, which cancels and joins its
    // children and gives `failure(error)`; a `select` gives `success(value)`.
    let attempted = false;
    let expectedError = "";
    let attemptNode: usize = 0;
    while (attemptNode < tree.nodes.length) {
      if (tree.nodes[attemptNode].kind == ExpressionKind.attemptExpression
        && tree.nodes[attemptNode].children.length == 1
        && tree.nodes[attemptNode].children[0] == index) {
        attempted = true;
        const contextualOutcome = contextualExpectedType(bindings, tree, attemptNode);
        match (genericTypeShape(contextualOutcome)) {
          some(outcome) => {
            if (outcome.base == "Result" && outcome.arguments.length == 2) {
              expectedValue = copy outcome.arguments[0];
              expectedError = copy outcome.arguments[1];
            }
          }
          none => {}
        }
      }
      attemptNode = attemptNode + 1;
    }
    if (attempted) {
      // An annotated error type is decided before the scope's first `try`.
      if (expectedError.byteLength > 0) {
        recordValueResolutionAt(modules, moduleIndex, asyncScopeErrorOffset(node.offset),
          node.line, node.column, expectedError, inout evidence);
      }
      const scopeError = inferredScopeErrorMarker(node.offset);
      addValueBinding(inout scopeBindings, "__z_native_error_type", scopeError);
    }
    const selectBinding = loopSelectTypeBindingName();
    addValueBinding(inout scopeBindings, selectBinding, expectedValue);
    const expectedReturn = returnBindingType(bindings);
    const fallsThrough = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      scopeStatements,
      inout scopeBindings,
      inout evidence,
      expectedReturn
    );
    let scopeValue = copy expectedValue;
    try validateScopeSelects(module, modules, moduleIndex, arena, scopeStatements, true, 0, evidence, inout scopeValue);
    // An attempted scope with no `select` has no value: `Result<void, E>`.
    if (attempted && scopeValue.byteLength == 0) scopeValue = "void";
    if (fallsThrough && !(attempted && scopeValue == "void")) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a value-producing async scope must `select` a value on every path",
        node.line,
        node.column
      );
    }
    if (scopeValue.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a value-producing async scope must `select` a value of a known type",
        node.line,
        node.column
      );
    }
    copyBindingFlowStates(inout bindings, scopeBindings);
    // Lowering gives the scope's value a frame slot of this type wherever
    // the scope sits in its statement.
    recordValueResolutionAt(modules, moduleIndex, asyncScopeValueOffset(node.offset),
      node.line, node.column, scopeValue, inout evidence);
    if (attempted) {
      if (expectedError.byteLength == 0) {
        const decided = expressionResolutionIndex(evidence, asyncScopeErrorOffset(node.offset));
        if (decided < evidence.expressionResolutions.length) {
          expectedError = copy evidence.expressionResolutions[decided].typeName;
        }
      }
      if (expectedError.byteLength == 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "attempt requires a scope that can fail; nothing in this scope uses `try` or `throw`",
          node.line,
          node.column
        );
      }
      return pendingThrowingCallType(scopeValue, expectedError);
    }
    return scopeValue;
  }
  if (kind == ExpressionKind.ifExpression && children.length == 3) {
    const condition = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[0], condition);
    if (condition.byteLength > 0) {
      try requireExpressionType(
        module,
        modules,
        moduleIndex,
        tree,
        children[0],
        "boolean",
        condition,
        bindings
      );
      // An awaited condition runs ahead of the `if` into a frame slot of
      // this type.
      recordExpressionResolution(modules, moduleIndex, tree, children[0], condition, inout evidence);
    }
    const expectedType = contextualExpectedType(bindings, tree, index);
    let thenBindings = copyValueBindings(bindings);
    let elseBindings = copyValueBindings(bindings);
    markRegionControlFlow(inout thenBindings, "branch");
    markRegionControlFlow(inout elseBindings, "branch");
    const thenType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[1],
      expectedType,
      inout thenBindings,
      inout evidence
    );
    const elseType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[2],
      expectedType,
      inout elseBindings,
      inout evidence
    );
    const thenOwner = storedViewOwnerForExpression(
      thenBindings,
      tree,
      children[1]
    );
    const elseOwner = storedViewOwnerForExpression(
      elseBindings,
      tree,
      children[2]
    );
    try requireSettledExpressionType(module, tree, children[1], thenType);
    try requireSettledExpressionType(module, tree, children[2], elseType);
    if (thenType == "__z_never") {
      copyBindingFlowStates(inout bindings, elseBindings);
      if (elseOwner.byteLength > 0) setExpressionViewOrigin(
        inout bindings,
        node.offset,
        elseOwner
      );
      return elseType;
    }
    if (elseType == "__z_never") {
      copyBindingFlowStates(inout bindings, thenBindings);
      if (thenOwner.byteLength > 0) setExpressionViewOrigin(
        inout bindings,
        node.offset,
        thenOwner
      );
      return thenType;
    }
    mergeBindingFlowStates(inout bindings, thenBindings, elseBindings);
    try requireSettledRegionProvenance(
      module,
      bindings,
      tree.nodes[index].line,
      tree.nodes[index].column
    );
    if (thenType.byteLength == 0 || elseType.byteLength == 0) return "";
    if (equivalentTypes(modules, moduleIndex, thenType, elseType)) {
      let resultViewVisiting = Array<String>();
      if (typeContainsStoredView(
        modules,
        moduleIndex,
        thenType,
        resultViewVisiting
      )) {
        if (thenOwner.byteLength == 0 || elseOwner.byteLength == 0) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "every continuing branch of a view-bearing if expression must produce proven stored provenance",
            node.line,
            node.column
          );
        }
        const mergedOwner = mergeViewOwners(thenOwner, elseOwner);
        if (mergedOwner == "__z_native_mixed_view_owner") {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "a view-bearing if expression cannot join values from different Arena owners",
            node.line,
            node.column
          );
        }
        setExpressionViewOrigin(
          inout bindings,
          node.offset,
          mergedOwner
        );
      }
      return thenType.copyBytes(0, thenType.byteLength);
    }
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `if-expression branches produce ${thenType} and ${elseType}`,
      tree.nodes[children[2]].line,
      tree.nodes[children[2]].column
    );
  }
  if (kind == ExpressionKind.whileExpression && children.length == 3) {
    const loopEntry = copyValueBindings(bindings);
    const condition = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[0],
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[0], condition);
    if (condition.byteLength > 0) {
      try requireExpressionType(
        module,
        modules,
        moduleIndex,
        tree,
        children[0],
        "boolean",
        condition,
        bindings
      );
    }
    const expectedType = contextualExpectedType(bindings, tree, index);
    let elseBindings = copyValueBindings(bindings);
    markRegionControlFlow(inout elseBindings, "loop");
    const elseType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[2],
      expectedType,
      inout elseBindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[2], elseType);
    let bodyBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout bodyBindings);
    markRegionControlFlow(inout bodyBindings, "loop");
    const selectedType = loopSelectExpectation(elseType, expectedType);
    const selectBinding = loopSelectTypeBindingName();
    addValueBinding(inout bodyBindings, selectBinding, selectedType);
    const bodyStatements = copyIndices(tree.nodes[children[1]].statements);
    try validateLoopValueBody(module, arena, bodyStatements, false);
    try validateSelectEndsBlock(module, arena, bodyStatements, true);
    const expectedReturn = returnBindingType(bindings);
    const bodyEntry = copyValueBindings(bodyBindings);
    const firstExit = evidence.loopExits.length;
    const bodyContinues = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      bodyStatements,
      inout bodyBindings,
      inout evidence,
      expectedReturn
    );
    const exits = takeLoopExits(inout evidence, firstExit);
    if (bodyContinues) {
      mergeBindingFlowStates(inout bindings, bodyBindings, elseBindings);
    } else {
      copyBindingFlowStates(inout bindings, elseBindings);
    }
    joinLoopExits(inout bindings, exits);
    let iteration = copyValueBindings(loopEntry);
    let again = joinLoopRestart(inout iteration, exits, bodyContinues, bodyBindings);
    while (again) {
      again = try checkLaterLoopValueIteration(module, modules, moduleIndex, arena, tree, children[0], children[2],
        expectedType, bodyStatements, bodyEntry, expectedReturn, inout iteration, inout bindings);
    }
    return try loopValueType(module, modules, moduleIndex, arena, tree, index, elseType, expectedType,
      bodyStatements, evidence);
  }
  if (kind == ExpressionKind.forExpression && children.length == 4) {
    const iterableType = try inferExpressionNodeType(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[1],
      inout bindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[1], iterableType);
    // The iterable is not its expression's root here; lowering needs its type.
    recordExpressionResolution(modules, moduleIndex, tree, children[1], iterableType, inout evidence);
    try requireStoredCollection(module, tree, children[1], iterableType);
    const elementType = iterationElementType(iterableType);
    const expectedType = contextualExpectedType(bindings, tree, index);
    let elseBindings = copyValueBindings(bindings);
    markRegionControlFlow(inout elseBindings, "loop");
    const elseType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[3],
      expectedType,
      inout elseBindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[3], elseType);

    const loopEntry = copyValueBindings(bindings);
    let bodyBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout bodyBindings);
    markRegionControlFlow(inout bodyBindings, "loop");
    if (collectionHasLength(iterableType)) {
      const root = expressionStorageRootName(tree, children[1]);
      if (root.byteLength > 0) {
        borrowValueBindingInPlace(inout bodyBindings, root);
        markVariableInUse(inout bodyBindings, root, "loop");
      }
    }
    const patternChildren = copyIndices(tree.nodes[children[0]].children);
    for (const pattern of patternChildren) {
      if (tree.nodes[pattern].kind == ExpressionKind.matchBindingExpression) {
        if (iterationBindingIsBorrowed(modules, moduleIndex, iterableType, elementType, false)) {
          addBorrowedValueBinding(inout bodyBindings, tree.nodes[pattern].value, elementType, false);
        } else {
          addValueBinding(inout bodyBindings, tree.nodes[pattern].value, elementType);
        }
        recordLoopPatternBinding(modules, moduleIndex, tree, pattern, elementType, inout evidence);
      } else if (tree.nodes[pattern].kind == ExpressionKind.matchObjectFieldExpression) {
        const fieldType = iterationObjectFieldType(
          modules,
          moduleIndex,
          iterableType,
          tree.nodes[pattern].value
        );
        const fieldChildren = copyIndices(tree.nodes[pattern].children);
        if (fieldChildren.length > 0) {
          if (iterationBindingIsBorrowed(modules, moduleIndex, iterableType, fieldType, true)) {
            addBorrowedValueBinding(inout bodyBindings, tree.nodes[fieldChildren[0]].value, fieldType, false);
          } else {
            addValueBinding(inout bodyBindings, tree.nodes[fieldChildren[0]].value, fieldType);
          }
          recordLoopPatternBinding(modules, moduleIndex, tree, fieldChildren[0], fieldType, inout evidence);
        }
      }
    }
    const selectedType = loopSelectExpectation(elseType, expectedType);
    const selectBinding = loopSelectTypeBindingName();
    addValueBinding(inout bodyBindings, selectBinding, selectedType);
    const bodyStatements = copyIndices(tree.nodes[children[2]].statements);
    try validateLoopValueBody(module, arena, bodyStatements, false);
    try validateSelectEndsBlock(module, arena, bodyStatements, true);
    const expectedReturn = returnBindingType(bindings);
    const bodyEntry = copyValueBindings(bodyBindings);
    const firstExit = evidence.loopExits.length;
    const bodyContinues = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      bodyStatements,
      inout bodyBindings,
      inout evidence,
      expectedReturn
    );
    const exits = takeLoopExits(inout evidence, firstExit);
    if (bodyContinues) {
      mergeBindingFlowStates(inout bindings, bodyBindings, elseBindings);
    } else {
      copyBindingFlowStates(inout bindings, elseBindings);
    }
    joinLoopExits(inout bindings, exits);
    let iteration = copyValueBindings(loopEntry);
    let again = joinLoopRestart(inout iteration, exits, bodyContinues, bodyBindings);
    while (again) {
      again = try checkLaterLoopValueIteration(module, modules, moduleIndex, arena, tree, tree.nodes.length,
        children[3], expectedType, bodyStatements, bodyEntry, expectedReturn, inout iteration, inout bindings);
    }
    return try loopValueType(module, modules, moduleIndex, arena, tree, index, elseType, expectedType,
      bodyStatements, evidence);
  }
  if (kind == ExpressionKind.conditionalExpression && children.length == 3) {
    const condition = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[0], condition);
    if (condition.byteLength > 0) {
      try requireExpressionType(module, modules, moduleIndex, tree, children[0], "boolean", condition, bindings);
    }
    let thenBindings = copyValueBindings(bindings);
    let elseBindings = copyValueBindings(bindings);
    markRegionControlFlow(inout thenBindings, "branch");
    markRegionControlFlow(inout elseBindings, "branch");
    narrowCondition(tree, children[0], true, inout thenBindings);
    narrowCondition(tree, children[0], false, inout elseBindings);
    const expectedType = contextualExpectedType(bindings, tree, index);
    const thenType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[1],
      expectedType,
      inout thenBindings,
      inout evidence
    );
    const elseType = try inferExpressionNodeTypeExpected(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children[2],
      expectedType,
      inout elseBindings,
      inout evidence
    );
    try requireSettledExpressionType(module, tree, children[1], thenType);
    try requireSettledExpressionType(module, tree, children[2], elseType);
    if (thenType.byteLength == 0 || elseType.byteLength == 0) {
      mergeBindingFlowStates(inout bindings, thenBindings, elseBindings);
      try requireSettledRegionProvenance(
        module,
        bindings,
        tree.nodes[index].line,
        tree.nodes[index].column
      );
      return "";
    }
    if (equivalentTypes(modules, moduleIndex, thenType, elseType)) {
      // Preserve the selected value's type independently of the condition,
      // which has the same start offset as the whole conditional expression.
      recordExpressionResolution(
        modules, moduleIndex, tree, children[1], thenType, inout evidence
      );
      recordExpressionResolution(
        modules, moduleIndex, tree, children[2], elseType, inout evidence
      );
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        children[1],
        thenType,
        false,
        inout thenBindings
      );
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        children[2],
        elseType,
        false,
        inout elseBindings
      );
      // The result may be either side's view, so both owners are its owners.
      const thenOwner = storedViewOwnerForExpression(thenBindings, tree, children[1]);
      const elseOwner = storedViewOwnerForExpression(elseBindings, tree, children[2]);
      mergeBindingFlowStates(inout bindings, thenBindings, elseBindings);
      try requireSettledRegionProvenance(
        module,
        bindings,
        tree.nodes[index].line,
        tree.nodes[index].column
      );
      if (stringStartsWith(thenType, "view ") && thenOwner.byteLength > 0 && elseOwner.byteLength > 0) {
        const eitherOwner = appendIndependentViewOwner(thenOwner, elseOwner);
        setExpressionViewOrigin(inout bindings, tree.nodes[index].offset, eitherOwner);
      } else if (thenType == "view String") {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          "both sides of a conditional view must look into a text that has a name",
          tree.nodes[index].line, tree.nodes[index].column);
      }
      return copiedString(thenType);
    }
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      `conditional branches produce ${thenType} and ${elseType}`,
      tree.nodes[children[2]].line,
      tree.nodes[children[2]].column
    );
  }
  if (kind == ExpressionKind.arrayExpression) {
    // As in Stage 0, whatever the destination: no element gives a type.
    if (children.length == 0) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "cannot infer an empty fixed array; provide at least one element", node.line, node.column);
    }
    // A destination such as `const bytes: u8[3]` types every element, so
    // literals take the element type as they would for a scalar binding. A
    // length mismatch is then reported against the destination's type.
    const arrayContext = contextualExpectedType(bindings, tree, index);
    if (arrayContext.byteLength > 0) {
      const arrayDestination = transparentTypeName(modules, moduleIndex, arrayContext);
      match (fixedArrayShape(arrayDestination)) {
        some(expectedShape) => {
          for (const child of children) {
            const candidate = try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree,
              child, expectedShape.elementType, inout bindings, inout evidence);
            try requireSettledExpressionType(module, tree, child, candidate);
            if (candidate.byteLength == 0) return "";
            try requireExpressionType(module, modules, moduleIndex, tree, child, expectedShape.elementType, candidate, bindings);
            if (typeIsClassReference(module, modules, moduleIndex, expectedShape.elementType)) {
              try invalidateLocallyContainedClassNode(module, tree, child, inout bindings);
            }
            try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, child,
              expectedShape.elementType, false, inout bindings);
          }
          return `${expectedShape.elementType}[${children.length}]`;
        }
        none => {}
      }
    }
    let elementType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[0], elementType);
    if (elementType.byteLength == 0) return "";
    if (typeIsClassReference(module, modules, moduleIndex, elementType)) {
      try invalidateLocallyContainedClassNode(
        module,
        tree,
        children[0],
        inout bindings
      );
    }
    try consumeOwnedExpressionNode(
      module,
      modules,
      moduleIndex,
      tree,
      children[0],
      elementType,
      false,
      inout bindings
    );
    let childIndex: usize = 1;
    while (childIndex < children.length) {
      const candidate = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[childIndex], inout bindings, inout evidence);
      try requireSettledExpressionType(module, tree, children[childIndex], candidate);
      if (candidate.byteLength == 0) return "";
      try requireExpressionType(module, modules, moduleIndex, tree, children[childIndex], elementType, candidate, bindings);
      if (typeIsClassReference(module, modules, moduleIndex, elementType)) {
        try invalidateLocallyContainedClassNode(
          module,
          tree,
          children[childIndex],
          inout bindings
        );
      }
      try consumeOwnedExpressionNode(
        module,
        modules,
        moduleIndex,
        tree,
        children[childIndex],
        elementType,
        false,
        inout bindings
      );
      childIndex = childIndex + 1;
    }
    return `${elementType}[${children.length}]`;
  }
  if (kind == ExpressionKind.indexExpression && children.length == 2) {
    const owner = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[0], inout bindings, inout evidence);
    const offset = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, children[1], inout bindings, inout evidence);
    try requireSettledExpressionType(module, tree, children[0], owner);
    try requireSettledExpressionType(module, tree, children[1], offset);
    recordExpressionResolution(
      modules,
      moduleIndex,
      tree,
      children[0],
      owner,
      inout evidence
    );
    // A transparent alias of an integer type indexes as that type.
    const indexType = transparentTypeName(modules, moduleIndex, offset);
    if (offset.byteLength > 0 && !isIntegerTypeName(indexType)) {
      throw moduleResolutionError(
        ModuleResolveErrorKind.invalidOperator,
        module.path,
        `index requires an integer, found ${offset}`,
        tree.nodes[children[1]].line,
        tree.nodes[children[1]].column
      );
    }
    const indexedOwner = transparentTypeName(modules, moduleIndex, owner);
    const vectorOwner = operatorOperandType(modules, moduleIndex, owner);
    if (isVectorTypeName(vectorOwner)) throw resolutionError(ModuleResolveErrorKind.invalidOperator, module.path,
      "a vector has no index; store it into a list to read its items", node.line, node.column);
    const elementType = arrayElementType(indexedOwner);
    let elementViewVisiting = Array<String>();
    if (typeContainsStoredView(
      modules,
      moduleIndex,
      elementType,
      elementViewVisiting
    )) {
      const ownerOrigin = storedViewOwnerForExpression(
        bindings,
        tree,
        children[0]
      );
      if (ownerOrigin.byteLength > 0) setExpressionViewOrigin(
        inout bindings,
        node.offset,
        ownerOrigin
      );
    }
    return elementType;
  }
  if (kind == ExpressionKind.closureExpression) {
    let returnType = "";
    let errorType = "";
    let bodyKind = "expression";
    if (node.labels.length > 0) {
      returnType = node.labels[0].copyBytes(
        0,
        node.labels[0].byteLength
      );
    }
    if (node.labels.length > 1) {
      errorType = node.labels[1].copyBytes(
        0,
        node.labels[1].byteLength
      );
    }
    if (node.labels.length > 2) {
      bodyKind = node.labels[2].copyBytes(
        0,
        node.labels[2].byteLength
      );
    }
    const contextualType = contextualExpectedType(bindings, tree, index);
    const closureSignature = try resolveClosureSignature(
      module,
      modules,
      moduleIndex,
      tree,
      index,
      contextualType,
      returnType,
      errorType
    );
    returnType = closureSignature.returnType.copyBytes(
      0,
      closureSignature.returnType.byteLength
    );
    const captures = closureCaptureNames(arena, tree, index, bindings);
    recordClosureCaptures(node.offset, captures, inout evidence);
    recordAssignableCaptures(node.offset, captures, bindings, inout evidence);
    if (bodyKind == "block" && returnType.byteLength == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a block-bodied closure requires an explicit or contextual return type",
        node.line,
        node.column
      );
    }
    // Choosing among overloads matches a closure by its shape alone; its body
    // is checked once, against the member chosen. A closure whose result type
    // only its body can tell is still checked here.
    if (returnType.byteLength > 0 && valueBindingType(bindings, overloadTrialBinding) == "true") {
      return nativeClosureFunctionType(
        tree,
        index,
        closureSignature.parameterModes,
        closureSignature.parameterTypes,
        returnType,
        closureSignature.errorType,
        closureSignature.threadContract,
        closureSignature.asynchronous,
        captures.length > 0 && value != "move"
      );
    }
    const outerEffects = evidence.closureEffectLog.length;
    const outerChanges = evidence.variableChanges.length;
    let closureBindings = copyValueBindings(bindings);
    preserveViewBindings(3, inout closureBindings);
    addValueBinding(inout closureBindings, "__z_native_closure_scope", "");
    const closureRegionControlFlow = regionControlFlowBindingName();
    const inheritedRegionControlFlow = valueBindingType(
      closureBindings,
      closureRegionControlFlow
    );
    if (inheritedRegionControlFlow.byteLength > 0) {
      setValueBindingType(
        inout closureBindings,
        closureRegionControlFlow,
        "false"
      );
    } else {
      addValueBinding(
        inout closureBindings,
        closureRegionControlFlow,
        "false"
      );
    }
    const closureAsynchronous = node.labels.length > 3
      && node.labels[3] == "async";
    const closureAsyncContext = closureAsynchronous ? "true" : "";
    addValueBinding(
      inout closureBindings,
      "__z_native_async_context",
      closureAsyncContext
    );
    // A `thread.spawn` closure's body is a worker body, and so are closures
    // nested in it (as in Stage 0); helper functions are not.
    const threadBodyMarker = threadBodyClosureBindingName(node.offset);
    const threadBody = valueBindingType(bindings, threadBodyMarker) == "true"
      || valueBindingType(bindings, "__z_native_thread_body") == "true" ? "true" : "";
    addValueBinding(inout closureBindings, "__z_native_thread_body", threadBody);
    const runOnceMarker = runOnceClosureBindingName(node.offset);
    const runsOnce = valueBindingType(bindings, runOnceMarker) == "true";
    const objectiveCCallbackExecutor = valueBindingType(
      bindings, `__z_native_objc_callback_executor_${node.offset}`
    );
    const inheritedCallbackExecutor = valueBindingType(
      bindings, `__z_native_inherited_callback_executor_${node.offset}`
    );
    const closureExecutorContext = closureSignature.threadContract
      == "thread.any"
      ? ""
      : closureSignature.threadContract == "thread.main"
        ? "thread.main"
        : objectiveCCallbackExecutor.byteLength > 0
          ? objectiveCCallbackExecutor.copyBytes(0, objectiveCCallbackExecutor.byteLength)
          : inheritedCallbackExecutor.byteLength > 0
            ? copy inheritedCallbackExecutor
          : valueBindingType(
          bindings,
          "__z_native_closure_executor_context"
        );
    if (closureSignature.threadContract == "thread.main") {
      try requireMainExecutorContext(
        module,
        tree,
        index,
        bindings,
        "thread.main",
        "thread.main function value construction",
        inout evidence
      );
    }
    addValueBinding(
      inout closureBindings,
      "__z_native_executor_context",
      closureExecutorContext
    );
    for (const capture of captures) {
      const captureModeName = closureCaptureModeBindingName(capture);
      addValueBinding(
        inout closureBindings,
        captureModeName,
        "in"
      );
      const captureType = valueBindingType(bindings, capture);
      const classMutationName = closureCaptureClassMutationBindingName(
        capture
      );
      const inheritedClassMutation = valueBindingType(
        bindings,
        classMutationName
      );
      const mutableClassIdentity = typeIsClassReference(
        module,
        modules,
        moduleIndex,
        captureType
      ) && (
        inheritedClassMutation == "true"
        ||
        !valueBindingIsBorrowed(bindings, capture)
        || valueBindingIsMutable(bindings, capture)
      );
      const classMutationAccess = mutableClassIdentity ? "true" : "false";
      addValueBinding(
        inout closureBindings,
        classMutationName,
        classMutationAccess
      );
    }
    // Whether the thread that made the closure must be the one to use, and to
    // let go of, what it holds.
    let holdsThread = false;
    let changesCapture = false;
    for (const capture of captures) {
      const initialization = valueBindingInitialization(bindings, capture);
      if (initialization != NativeInitializationState.initialized) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `cannot capture uninitialized value "${capture}"`,
          node.line,
          node.column
        );
      }
      if (valueBindingOwnership(bindings, capture) != NativeOwnershipState.available) {
        throw movedValueError(module, modules, moduleIndex, bindings, capture, "capture", node.line, node.column, 1);
      }
      const captureType = valueBindingType(bindings, capture);
      if (valueBindingIsInstanceNarrowed(bindings, capture)
        && !isNativeObjectiveCObjectType(modules, moduleIndex, captureType)
        && !isNativeObjCSubclassType(modules, moduleIndex, captureType)) {
        // The trait value's storage keeps its box; a capture would need the
        // implementor in place, which closures do not take yet.
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `a closure cannot capture "${capture}" while instanceof narrows it to ${captureType}; capture a copy instead`,
          node.line, node.column);
      }
      if (typeContainsSlice(modules, moduleIndex, captureType)) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `capturing Slice value "${capture}" requires an explicit lifetime contract`,
          node.line, node.column);
      }
      // A `move` closure takes its own reference to a class object, `this` too.
      const borrowed = valueBindingIsBorrowed(bindings, capture)
        && !(value == "move" && typeIsClassReference(module, modules, moduleIndex, captureType));
      if (objectiveCCallbackExecutor.byteLength > 0
        && (borrowed || !typeIsThreadShareable(modules, moduleIndex, captureType))) {
        holdsThread = true;
      }
      if (closureSignature.threadContract == "thread.any") {
        if (borrowed) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `borrowed capture "${capture}" cannot enter a thread-any function value`,
            node.line,
            node.column
          );
        }
        if (
          !isActiveTypeParameter(bindings, captureType)
          && !typeIsThreadShareable(modules, moduleIndex, captureType)
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `capture "${capture}" of type "${captureType}" is not shareable across arbitrary threads`,
            node.line,
            node.column
          );
        }
      }
      if (value == "move") try requireOwnedClosureEnvironment(
        module, modules, moduleIndex, captureType, node.line, node.column
      );
      if (typeIsBorrowedForeignResource(
        modules,
        moduleIndex,
        captureType
      )) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `borrowed native resource "${capture}" cannot escape into a closure`,
          node.line,
          node.column
        );
      }
      if (
        value == "move"
        && typeIsClassReference(
          module,
          modules,
          moduleIndex,
          captureType
        )
      ) {
        try invalidateLocallyContainedClassBinding(
          module,
          tree,
          index,
          capture,
          inout bindings
        );
      }
      const captureOwner = valueBindingViewOwner(bindings, capture);
      if (value == "move" && captureType != "view cstring" && !viewsNumber(modules, moduleIndex, captureType)
        && (stringStartsWith(captureType, "view ")
          || keepsForeignStorage(modules, moduleIndex, captureType, captureOwner))) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `a move closure cannot keep "${capture}", which looks into another value; copy what it needs into a const and use that`,
          node.line,
          node.column
        );
      }
      if (value == "move") {
        if (
          !stringStartsWith(captureType, "Mutex<")
          && typeMovesOnOwnedUse(modules, moduleIndex, captureType)
        ) {
          if (valueBindingIsBorrowed(bindings, capture)) {
            const lentCapture = lentCaptureBindingName(capture);
            if (valueBindingType(bindings, lentCapture) == "true") {
              throw lentCaptureMoveError(module, modules, moduleIndex, capture, captureType, node.line, node.column);
            }
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `cannot move borrowed capture "${capture}"`,
              node.line,
              node.column
            );
          }
          markValueBindingMoved(inout bindings, capture, node.line, node.column, 1);
          // What takes the closure is not known when its statement has an error.
          if (!runsOnce && !evidence.report.inKnownError) {
            borrowClosureBindingInPlace(inout closureBindings, capture);
            const lentCapture = lentCaptureBindingName(capture);
            addValueBinding(inout closureBindings, lentCapture, "true");
          }
        } else if (!evidence.report.inKnownError) {
          let visiting = Array<String>();
          if (typeHasCleanupOrFunction(modules, moduleIndex, captureType, visiting)) {
            const sharedCapture = sharedCaptureBindingName(capture);
            const keeps = runsOnce ? "false" : "true";
            addValueBinding(inout closureBindings, sharedCapture, keeps);
          }
        }
      } else {
        let visiting = Array<String>();
        if (typeHasCleanup(modules, moduleIndex, captureType, visiting)) {
          borrowClosureBindingInPlace(inout closureBindings, capture);
          borrowValueBindingInPlace(inout bindings, capture);
        }
      }
    }
    let parameterIndex: usize = 0;
    for (const child of children) {
      if (tree.nodes[child].kind != ExpressionKind.closureParameterExpression) continue;
      const parameterName = tree.nodes[child].value.copyBytes(
        0,
        tree.nodes[child].value.byteLength
      );
      const mode = closureSignature.parameterModes[parameterIndex].copyBytes(
        0,
        closureSignature.parameterModes[parameterIndex].byteLength
      );
      const parameterType = closureSignature.parameterTypes[parameterIndex].copyBytes(
        0,
        closureSignature.parameterTypes[parameterIndex].byteLength
      );
      if (mode == "in" || mode == "inout") {
        const passedType = transparentTypeName(modules, moduleIndex, parameterType);
        if (passedType == "cstring") throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "cstring already represents a borrowed C string; it cannot use in or inout",
          tree.nodes[child].line,
          tree.nodes[child].column
        );
      }
      if (mode == "inout") {
        addBorrowedValueBinding(inout closureBindings, parameterName, parameterType, true);
      } else if (mode == "out") {
        addUninitializedMutableValueBinding(
          inout closureBindings,
          parameterName,
          parameterType,
          true
        );
      } else if (mode == "in") {
        addBorrowedValueBinding(inout closureBindings, parameterName, parameterType, false);
      } else {
        addValueBinding(inout closureBindings, parameterName, parameterType);
      }
      parameterIndex = parameterIndex + 1;
    }
    recordClosureScope(tree, index, closureSignature.parameterTypes, inout evidence);
    addValueBinding(inout closureBindings, "__z_native_function_name", "closure");
    const closureSelectBinding = loopSelectTypeBindingName();
    const noSelectTarget = closedSelectTarget();
    addValueBinding(inout closureBindings, closureSelectBinding, noSelectTarget);
    addValueBinding(inout closureBindings, "__z_native_return_type", returnType);
    // Before the body, where the same mistake would read as another.
    if (returnType == "view String") throw returnedTextValueError(module, tree, index, "this closure");
    if (closureSignature.errorType.byteLength > 0) {
      addValueBinding(
        inout closureBindings,
        "__z_native_error_type",
        closureSignature.errorType
      );
    }
    const mainThreadUses = evidence.mainThreadUses;
    let nextRun = copyValueBindings(closureBindings);
    const failures = evidence.report.failures;
    if (bodyKind == "block") {
      const statements = copyIndices(node.statements);
      try inferStatementSequence(
        module,
        modules,
        moduleIndex,
        arena,
        statements,
        inout closureBindings,
        inout evidence,
        returnType
      );
    } else {
      for (const child of children) {
        if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) continue;
        const actual = try inferExpressionNodeType(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          child,
          inout closureBindings,
          inout evidence
        );
        // A bare captured parameter can be the whole expression body. Preserve
        // its checked lexical type instead of asking lowering to guess by name
        // across the enclosing block's separate expression tree. A conditional
        // starts where its condition does, and that offset is the condition's
        // (`mine ? a : b` would make `mine` the selected type).
        if (tree.nodes[child].kind != ExpressionKind.conditionalExpression) {
          recordExpressionResolution(modules, moduleIndex, tree, child, actual, inout evidence);
        }
        if (returnType.byteLength == 0) {
          returnType = actual.copyBytes(0, actual.byteLength);
        } else {
          try requireExpressionType(
            module,
            modules,
            moduleIndex,
            tree,
            child,
            returnType,
            actual,
            bindings
          );
        }
        try consumeOwnedExpressionNode(
          module,
          modules,
          moduleIndex,
          tree,
          child,
          returnType,
          false,
          inout closureBindings
        );
      }
    }
    // One call can't overlap itself: a worker's body, or a callback C or
    // Objective-C promises to call one time.
    const calledOnce = runsOnce
      || valueBindingType(bindings, `__z_native_called_once_${node.offset}`) == "true"
      || valueBindingType(bindings, `__z_native_objc_block_threads_${node.offset}`) == "once";
    const endsCheck = endNarrowingForNextRun(outerEffects, evidence, inout nextRun);
    if (endsCheck && !calledOnce && evidence.report.failures == failures) {
      let runBindings = copyValueBindings(nextRun);
      let runEvidence = emptySemanticEvidence();
      if (bodyKind == "block") {
        const statements = copyIndices(node.statements);
        try inferStatementSequence(module, modules, moduleIndex, arena, statements,
          inout runBindings, inout runEvidence, returnType);
      } else {
        for (const child of children) {
          if (tree.nodes[child].kind == ExpressionKind.closureParameterExpression) continue;
          const result = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, child,
            inout runBindings, inout runEvidence);
          try requireExpressionType(module, modules, moduleIndex, tree, child, returnType, result, runBindings);
        }
      }
    }
    for (const capture of captures) {
      if (value != "move" && valueBindingIsNarrowed(nextRun, capture)) {
        captureValueBindingNarrowing(inout bindings, capture);
      }
      const captureModeName = closureCaptureModeBindingName(capture);
      const mode = valueBindingType(
        closureBindings,
        captureModeName
      );
      if (mode != "in") {
        if (closureSignature.threadContract == "thread.any" && !calledOnce) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `this closure changes "${capture}", but several threads may call it at once; keep the value in a Mutex`,
            node.line,
            node.column
          );
        }
        changesCapture = true;
      }
      const evidenceName = closureCaptureEvidenceBindingName(
        node.offset,
        capture
      );
      const existingEvidence = valueBindingType(bindings, evidenceName);
      if (existingEvidence.byteLength > 0) {
        setValueBindingType(inout bindings, evidenceName, mode);
      } else {
        addValueBinding(inout bindings, evidenceName, mode);
      }
    }
    if (returnType == "view String") throw returnedTextValueError(module, tree, index, "this closure");
    finishClosureEffects(node.offset, outerEffects, outerChanges, value == "move", bindings, inout evidence);
    try applyWrittenClosure(module, tree, index, inout bindings, evidence);
    if (objectiveCCallbackExecutor.byteLength > 0) {
      const blockThreads = valueBindingType(bindings, `__z_native_objc_block_threads_${node.offset}`);
      const usesMain = evidence.mainThreadUses > mainThreadUses;
      let thread: usize = 0;
      if (blockThreads == "" || blockThreads == "caller") {
        if (holdsThread) thread = 2;
        else if (usesMain || changesCapture || blockThreads == "caller") thread = 1;
      }
      evidence.blockThreads.set(node.offset, thread);
    }
    return nativeClosureFunctionType(
      tree,
      index,
      closureSignature.parameterModes,
      closureSignature.parameterTypes,
      returnType,
      closureSignature.errorType,
      closureSignature.threadContract,
      closureSignature.asynchronous,
      captures.length > 0 && value != "move"
    );
  }
  if (kind == ExpressionKind.callExpression && children.length > 0) {
    const calleeIndex = children[0];
    if (namesTestImport(module, tree, calleeIndex, bindings, "fail")) {
      try requireTestBody(module, tree, index, bindings);
      if (children.length != 2) throw testUseError(module, tree, index,
        `fail expects 1 message, received ${children.length - 1}`);
      // The message is a String, as in Stage 0; lowering borrows it.
      let messageInput = children[1];
      if (tree.nodes[messageInput].kind == ExpressionKind.argumentReferenceExpression
        && tree.nodes[messageInput].value == "in" && tree.nodes[messageInput].children.length == 1) {
        messageInput = tree.nodes[messageInput].children[0];
      }
      const messageType = try inferExpressionNodeType(module, modules, moduleIndex, arena,
        tree, messageInput, inout bindings, inout evidence);
      try requireExpressionType(module, modules, moduleIndex, tree, messageInput, "String", messageType, bindings);
      return "void";
    }
    try refuseVectorConstruction(module, modules, moduleIndex, tree, calleeIndex);
    // The matcher call below reads `expect(value)` itself, so one inferred
    // here has no matcher.
    if (namesTestImport(module, tree, calleeIndex, bindings, "expect")) {
      throw testUseError(module, tree, index, "expect must be completed with a matcher");
    }
    if (tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
      && tree.nodes[calleeIndex].children.length == 1) {
      const expectation = tree.nodes[calleeIndex].children[0];
      if (tree.nodes[expectation].kind == ExpressionKind.callExpression
        && tree.nodes[expectation].children.length > 0) {
        if (namesTestImport(module, tree, tree.nodes[expectation].children[0], bindings, "expect")) {
          try requireTestBody(module, tree, index, bindings);
          if (tree.nodes[calleeIndex].value != "toEqual") throw testUseError(module, tree, calleeIndex,
            `expect has no matcher "${tree.nodes[calleeIndex].value}"`);
          if (tree.nodes[expectation].children.length != 2) throw testUseError(module, tree, expectation,
            `expect expects 1 value, received ${tree.nodes[expectation].children.length - 1}`);
          if (children.length != 2) throw testUseError(module, tree, index,
            `toEqual expects 1 value, received ${children.length - 1}`);
          let actualInput = tree.nodes[expectation].children[1];
          let expectedInput = children[1];
          if (tree.nodes[actualInput].kind == ExpressionKind.argumentReferenceExpression
            && tree.nodes[actualInput].value == "in" && tree.nodes[actualInput].children.length == 1) {
            actualInput = tree.nodes[actualInput].children[0];
          }
          if (tree.nodes[expectedInput].kind == ExpressionKind.argumentReferenceExpression
            && tree.nodes[expectedInput].value == "in" && tree.nodes[expectedInput].children.length == 1) {
            expectedInput = tree.nodes[expectedInput].children[0];
          }
          let actualType = try inferExpressionNodeType(module, modules, moduleIndex, arena,
            tree, actualInput, inout bindings, inout evidence);
          let expectedType = try inferExpressionNodeType(module, modules, moduleIndex, arena,
            tree, expectedInput, inout bindings, inout evidence);
          try requireSettledExpressionType(module, tree, actualInput, actualType);
          try requireSettledExpressionType(module, tree, expectedInput, expectedType);
          try contextualizeNumericOperands(module, modules, moduleIndex, tree, actualInput, expectedInput,
            bindings, inout actualType, inout expectedType, inout evidence);
          const comparisonType = try binaryOperatorType(module, modules, moduleIndex,
            tree, index, "==", actualType, expectedType);
          if (isVectorTypeName(comparisonType)) throw testUseError(module, tree, index,
            "toEqual does not compare vectors; expect((a == b).all()) does");
          recordExpressionResolution(modules, moduleIndex, tree, actualInput, actualType, inout evidence);
          recordExpressionResolution(modules, moduleIndex, tree, expectedInput, expectedType, inout evidence);
          return "void";
        }
      }
    }
    if (
      tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
      && tree.nodes[calleeIndex].children.length == 1
    ) {
      const enumReceiverIndex = tree.nodes[calleeIndex].children[0];
      let enumType = typeExpressionName(
        tree,
        enumReceiverIndex
      );
      const variantName = identifierLookupName(tree.nodes[calleeIndex].value);
      if (enumType == "Result" && (variantName == "success" || variantName == "failure")
        && moduleSymbolIndex(modules[moduleIndex], "Result") >= modules[moduleIndex].symbols.length) {
        // `Result.success(value)` takes both types from where it is used: the
        // value tells only one of them.
        const placeType = contextualExpectedType(bindings, tree, index);
        const expectedResult = transparentTypeName(modules, moduleIndex, placeType);
        match (genericTypeShape(expectedResult)) {
          some(generic) => if (generic.base == "Result" && generic.arguments.length == 2) enumType = copy expectedResult;
          none => {}
        }
        if (enumType == "Result") throw untypedResultError(module, tree, calleeIndex, variantName);
      } else {
        const aliased = aliasedVariantOwner(modules, moduleIndex, enumType);
        if (aliased.byteLength > 0) enumType = copy aliased;
      }
      if (enumType != typeExpressionName(tree, enumReceiverIndex)) {
        // Lowering reads the type here, as the source names only part of it.
        recordExpressionResolution(modules, moduleIndex, tree, index, enumType, inout evidence);
      }
      if (enumType == "Option" && variantName == "fromNullable") {
        if (children.length != 2) {
          throw matchError(
            module,
            tree,
            calleeIndex,
            "Option.fromNullable requires exactly one nullable value"
          );
        }
        const payloadIndex = children[1];
        const actual = try inferExpressionNodeType(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          payloadIndex,
          inout bindings,
          inout evidence
        );
        const viewOwner = expressionViewOrigin(
          bindings,
          tree.nodes[payloadIndex].offset
        );
        const payloadType = nullableTargetType(actual);
        if (payloadType.byteLength == 0) {
          throw matchError(
            module,
            tree,
            payloadIndex,
            `Option.fromNullable expects T | null, found ${actual}`
          );
        }
        if (
          typeIsBorrowedForeignResource(modules, moduleIndex, actual)
          && viewOwner.byteLength == 0
        ) {
          throw matchError(
            module,
            tree,
            payloadIndex,
            "Option.fromNullable cannot lift a borrowed native resource into owned Option storage"
          );
        }
        try consumeOwnedExpressionNode(
          module,
          modules,
          moduleIndex,
          tree,
          payloadIndex,
          actual,
          false,
          inout bindings
        );
        if (viewOwner.byteLength > 0) {
          setExpressionViewOrigin(
            inout bindings,
            tree.nodes[index].offset,
            viewOwner
          );
        }
        return `Option<${payloadType}>`;
      }
      if (enumType == "Option" && variantName == "some") {
        if (children.length != 2) {
          throw matchError(
            module,
            tree,
            calleeIndex,
            "Option.some requires exactly one value"
          );
        }
        const payloadIndex = children[1];
        let expectedPayload = "";
        let optionType = "";
        const contextualOption = contextualExpectedType(
          bindings,
          tree,
          index
        );
        match (genericTypeShape(contextualOption)) {
          some(generic) => {
            if (generic.base == "Option" && generic.arguments.length == 1) {
              optionType = contextualOption.copyBytes(
                0,
                contextualOption.byteLength
              );
              expectedPayload = generic.arguments[0].copyBytes(
                0,
                generic.arguments[0].byteLength
              );
            }
          }
          none => {}
        }
        let payloadOwner = "";
        if (stringStartsWith(expectedPayload, "view ")) {
          payloadOwner = storedViewOwnerForExpression(
            bindings,
            tree,
            payloadIndex
          );
          if (
            payloadOwner.byteLength == 0
            || !expressionHasProvenBorrowedStorage(
              bindings,
              tree,
              payloadIndex
            )
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "a view can enter Option only from proven borrowed storage",
              tree.nodes[payloadIndex].line,
              tree.nodes[payloadIndex].column
            );
          }
        }
        const payloadType = try inferExpressionNodeTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          payloadIndex,
          expectedPayload,
          inout bindings,
          inout evidence
        );
        try requireSettledExpressionType(
          module,
          tree,
          payloadIndex,
          payloadType
        );
        if (payloadOwner.byteLength > 0) {
          setExpressionViewOrigin(
            inout bindings,
            tree.nodes[index].offset,
            payloadOwner
          );
        }
        if (expectedPayload.byteLength > 0) {
          let requiredPayload = expectedPayload.copyBytes(
            0,
            expectedPayload.byteLength
          );
          if (
            payloadOwner.byteLength > 0
            && !viewOwnerIsOwnerless(payloadOwner)
            && stringStartsWith(expectedPayload, "view ")
          ) requiredPayload = expectedPayload.copyBytes(
            5,
            expectedPayload.byteLength
          );
          try requireExpressionType(
            module,
            modules,
            moduleIndex,
            tree,
            payloadIndex,
            requiredPayload,
            payloadType,
            bindings
          );
        } else {
          expectedPayload = payloadType.copyBytes(0, payloadType.byteLength);
        }
        if (!stringStartsWith(expectedPayload, "view ")) {
          try consumeOwnedExpressionNode(
            module,
            modules,
            moduleIndex,
            tree,
            payloadIndex,
            expectedPayload,
            false,
            inout bindings
          );
        }
        // A struct that holds a view stays tied to what it looks into.
        const storedPayloadOwner = storedViewOwnerForExpression(bindings, tree, payloadIndex);
        if (!stringStartsWith(expectedPayload, "view ")
          && keepsForeignStorage(modules, moduleIndex, expectedPayload, storedPayloadOwner)) {
          setExpressionViewOrigin(inout bindings, tree.nodes[index].offset, storedPayloadOwner);
        }
        if (optionType.byteLength > 0) return optionType;
        let optionArguments = Array<String>();
        optionArguments.push(expectedPayload.copyBytes(
          0,
          expectedPayload.byteLength
        ));
        return parameterizedTypeName("Option", optionArguments);
      }
      match (matchShape(modules, moduleIndex, enumType)) {
        some(shape) => {
          const variantIndex = matchVariantIndex(shape, variantName);
          if (variantIndex < shape.variants.length) {
            const expected = shape.variants[variantIndex].payloadType.copyBytes(
              0,
              shape.variants[variantIndex].payloadType.byteLength
            );
            if (expected.byteLength == 0 || children.length != 2) {
              const message = expected.byteLength == 0
                ? "payloadless variant does not accept a value"
                : "payload variant requires exactly one value";
              throw matchError(
                module,
                tree,
                calleeIndex,
                message
              );
            }
            let payloadOwner = "";
            if (stringStartsWith(expected, "view ")) {
              payloadOwner = storedViewOwnerForExpression(
                bindings,
                tree,
                children[1]
              );
              if (
                payloadOwner.byteLength == 0
                || !expressionHasProvenBorrowedStorage(
                  bindings,
                  tree,
                  children[1]
                )
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "a view can enter Option only from proven borrowed storage",
                  tree.nodes[children[1]].line,
                  tree.nodes[children[1]].column
                );
              }
            }
            let actual = "";
            if (tree.nodes[children[1]].kind == ExpressionKind.objectExpression) {
              actual = try inferContextualObjectExpressionNode(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                children[1],
                expected,
                inout bindings,
                inout evidence
              );
            } else if (buildsBareResult(tree, children[1])) {
              actual = try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree,
                children[1], expected, inout bindings, inout evidence);
            } else {
              actual = try inferExpressionNodeType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                children[1],
                inout bindings,
                inout evidence
              );
            }
            if (payloadOwner.byteLength > 0) {
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                payloadOwner
              );
            }
            let requiredPayload = expected.copyBytes(0, expected.byteLength);
            if (
              payloadOwner.byteLength > 0
              && !viewOwnerIsOwnerless(payloadOwner)
              && stringStartsWith(expected, "view ")
            ) {
              requiredPayload = expected.copyBytes(5, expected.byteLength);
            }
            try requireExpressionType(
              module,
              modules,
              moduleIndex,
              tree,
              children[1],
              requiredPayload,
              actual,
              bindings
            );
            let storedViewVisiting = Array<String>();
            const storedViewPayload = typeContainsStoredView(
              modules,
              moduleIndex,
              expected,
              storedViewVisiting
            );
            if (storedViewPayload) {
              const storedPayloadOwner = storedViewOwnerForExpression(
                bindings,
                tree,
                children[1]
              );
              if (storedPayloadOwner.byteLength == 0) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `view-bearing variant "${enumType}.${variantName}" requires proven stored provenance`,
                  tree.nodes[children[1]].line,
                  tree.nodes[children[1]].column
                );
              }
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                storedPayloadOwner
              );
            } else {
              let enumViewVisiting = Array<String>();
              if (typeContainsStoredView(
                modules,
                moduleIndex,
                enumType,
                enumViewVisiting
              )) {
                const ownerlessOwner = ownerlessViewOwner();
                setExpressionViewOrigin(
                  inout bindings,
                  tree.nodes[index].offset,
                  ownerlessOwner
                );
              }
            }
            if (!stringStartsWith(expected, "view ")) try consumeOwnedExpressionNode(
              module,
              modules,
              moduleIndex,
              tree,
              children[1],
              expected,
              storedViewPayload,
              inout bindings
            );
            return enumType;
          }
          // A header's enum reads on, as when it is only named.
          if (sourceEnumType(modules, moduleIndex, enumType)) {
            throw unknownVariantError(module, modules, moduleIndex, tree, calleeIndex, enumType, shape);
          }
        }
        none => {}
      }
    }
    if (isCxxValueTypeCallee(modules, moduleIndex, tree, calleeIndex)) {
      return try inferCxxConstructorCall(
        module, modules, moduleIndex, arena, tree, calleeIndex, index,
        inout bindings, inout evidence
      );
    }
    // Type aliases are transparent at construction sites too. In particular,
    // an alias of a generic empty marker such as `Protocol()` must retain the
    // concrete generic arguments so an enclosing generic call can infer and
    // record its checked call resolution.
    const authoredConstructionType = typeExpressionName(tree, calleeIndex);
    const constructionType = transparentTypeName(
      modules,
      moduleIndex,
      authoredConstructionType
    );
    if (constructionType == "__z_std_text_Utf8Error") {
      if (children.length != 2 || tree.nodes[children[1]].kind != ExpressionKind.objectExpression) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          "Utf8Error construction requires one object literal", node.line, node.column);
      }
      const utf8Error = try inferContextualObjectExpressionNode(module, modules, moduleIndex, arena, tree,
        children[1], constructionType, inout bindings, inout evidence);
      anchorStructLiteralAtCall(tree, index, children[1], inout evidence);
      return utf8Error;
    }
    const constructionLocation = authoredConstructionType == constructionType
      ? typeSymbolLocation(modules, moduleIndex, constructionType)
      : inferredTypeSymbolLocation(modules, moduleIndex, constructionType);
    match (constructionLocation) {
      some(location) => {
        const constructionKind = modules[location.moduleIndex].symbols[location.symbolIndex].kind;
        // Z classes, native subclasses included, are references built with `new`.
        if (
          constructionKind == ModuleSymbolKind.classSymbol
          && !isNativeObjectiveCObjectType(modules, moduleIndex, constructionType)
        ) {
          const displayed = sourceTypeDisplayName(modules, moduleIndex, constructionType);
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `class construction requires new ${displayed}({ ... })`,
            tree.nodes[calleeIndex].line,
            tree.nodes[calleeIndex].column
          );
        }
        if (isForeignUnionType(modules, moduleIndex, constructionType)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `native union "${constructionType}" cannot be constructed as a Z struct`,
            node.line,
            node.column
          );
        }
        match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
          some(signature) => {
            const isEnum = constructionKind == ModuleSymbolKind.enumSymbol;
            if ((isEnum || constructionKind == ModuleSymbolKind.traitSymbol) && signature.foreignKind.byteLength == 0) {
              const calledName = sourceTypeDisplayName(modules, moduleIndex, constructionType);
              let calledAdvice = `${calledName} is a trait and cannot be called; construct a type that implements it`;
              if (isEnum) calledAdvice = `${calledName} is an enum and cannot be called; name one of its cases`;
              if (isEnum && signature.variants.length > 0) {
                calledAdvice = `${calledAdvice}, such as ${calledName}.${signature.variants[0].name}`;
              }
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                calledAdvice,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            let givenOtherValue = children.length > 2;
            if (children.length == 2) givenOtherValue = tree.nodes[children[1]].kind != ExpressionKind.objectExpression;
            if (
              givenOtherValue
              && constructionKind == ModuleSymbolKind.structSymbol
              && (signature.foreignKind.byteLength == 0 || signature.foreignKind == "record")
              && !typeHasCustomConstructor(modules, moduleIndex, constructionType)
            ) {
              const built = sourceTypeDisplayName(modules, moduleIndex, constructionType);
              let givenError = resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `${built} construction requires one object literal`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
              if (signature.fields.length > 0) {
                givenError.help = `name the fields, as in ${built}({ ${signature.fields[0].name}: ... })`;
              }
              throw givenError;
            }
            if (signature.foreignKind == "viewRecord") {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `native record "${constructionType}" is view-only and cannot be constructed as a Z value`,
                node.line,
                node.column
              );
            }
          }
          none => {}
        }
        if (typeIsForeignResource(modules, moduleIndex, constructionType)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `native value resource "${constructionType}" cannot be constructed with a Z struct literal`,
            node.line,
            node.column
          );
        }
        if (
          constructionKind == ModuleSymbolKind.structSymbol
          && children.length == 1
          && !typeHasCustomConstructor(modules, moduleIndex, constructionType)
        ) {
          match (aggregateConstructionShape(modules, moduleIndex, constructionType)) {
            some(shape) => {
              if (shape.fields.length == 0) {
                return constructionType.copyBytes(0, constructionType.byteLength);
              }
              const built = sourceTypeDisplayName(modules, moduleIndex, constructionType);
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `missing field "${shape.fields[0]}" when constructing ${built}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            none => {}
          }
        }
        if (
          constructionKind == ModuleSymbolKind.structSymbol
          && children.length == 2
          && tree.nodes[children[1]].kind == ExpressionKind.objectExpression
          && !typeHasCustomConstructor(modules, moduleIndex, constructionType)
        ) {
          let expectedConstructionType = constructionType.copyBytes(
            0,
            constructionType.byteLength
          );
          const destinationType = contextualExpectedType(bindings, tree, index);
          match (genericTypeShape(destinationType)) {
            some(destination) => {
              let constructionBase = constructionType.copyBytes(
                0,
                constructionType.byteLength
              );
              match (genericTypeShape(constructionType)) {
                some(construction) => {
                  constructionBase = construction.base.copyBytes(
                    0,
                    construction.base.byteLength
                  );
                }
                none => {}
              }
              if (destination.base == constructionBase) {
                expectedConstructionType = destinationType.copyBytes(
                  0,
                  destinationType.byteLength
                );
              }
            }
            none => {}
          }
          const contextual = try inferContextualObjectExpressionNode(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            children[1],
            expectedConstructionType,
            inout bindings,
            inout evidence
          );
          if (contextual.byteLength > 0) {
            anchorStructLiteralAtCall(tree, index, children[1], inout evidence);
            const storedViewOwner = expressionViewOrigin(
              bindings,
              tree.nodes[children[1]].offset
            );
            if (storedViewOwner.byteLength > 0) {
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                storedViewOwner
              );
            }
            return contextual;
          }
        }
      }
      none => {}
    }
    if (tree.nodes[calleeIndex].kind == ExpressionKind.indexExpression) {
      // An element of a closure array, called where it stands (`items[0]()`).
      const elementType = try inferExpressionNodeType(
        module, modules, moduleIndex, arena, tree, calleeIndex, inout bindings, inout evidence
      );
      const callableElementType = transparentTypeName(modules, moduleIndex, elementType);
      match (nativeFunctionSignature(callableElementType)) {
        some(signature) => {
          recordExpressionResolution(modules, moduleIndex, tree, calleeIndex, callableElementType, inout evidence);
          const substitutions = Array<NativeValueBinding>();
          const arguments = callArgumentNodes(children);
          const callType = try inferSignatureCallType(
            module, modules, moduleIndex, arena, tree, calleeIndex, index, arguments, inout bindings,
            "", "", "element", signature, substitutions, 0, 0, "value", inout evidence
          );
          try requireStoredBorrowedArguments(module, modules, moduleIndex, tree, arguments, signature, "element",
            evidence);
          return callType;
        }
        none => {}
      }
    }
    if (tree.nodes[calleeIndex].kind == ExpressionKind.identifierExpression) {
      const callee = tree.nodes[calleeIndex].value.copyBytes(
        0,
        tree.nodes[calleeIndex].value.byteLength
      );
      const lookup = identifierLookupName(callee);
      const localType = valueBindingType(bindings, lookup);
      const callableLocalType = transparentTypeName(
        modules,
        moduleIndex,
        localType
      );
      match (nativeFunctionSignature(callableLocalType)) {
        some(signature) => {
          // Indirect calls have no module function target. Preserve their
          // checked signature for owned argument transfer during lowering.
          recordExpressionResolution(modules, moduleIndex, tree, calleeIndex, callableLocalType, inout evidence);
          const substitutions = Array<NativeValueBinding>();
          const arguments = callArgumentNodes(children);
          const callType = try inferSignatureCallType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            calleeIndex,
            index,
            arguments,
            inout bindings,
            "",
            "",
            lookup,
            signature,
            substitutions,
            0,
            0,
            "value",
            inout evidence
          );
          try requireStoredBorrowedArguments(module, modules, moduleIndex, tree, arguments, signature, lookup, evidence);
          return callType;
        }
        none => {}
      }
      // A lexical value shadows a same-named module function. A scalar,
      // String, aggregate, enum, or collection value is not callable, as in
      // Stage 0; other callability remains unresolved until native
      // value/function-type checking is complete.
      if (localType.byteLength > 0) {
        if (localValueIsNotCallable(modules, moduleIndex, callableLocalType)) throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `"${lookup}" is not callable`,
          tree.nodes[calleeIndex].line,
          tree.nodes[calleeIndex].column
        );
        try inferUnclassifiedCallArguments(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          children,
          inout bindings,
          inout evidence
        );
        return "";
      }
      const base = identifierLookupName(callee);
      const callAdvice = intrinsicTypeCallAdvice(base);
      if (callAdvice.byteLength > 0) throw resolutionError(
        ModuleResolveErrorKind.unknownName,
        module.path,
        `${base} is a type and cannot be called; ${callAdvice}`,
        tree.nodes[calleeIndex].line,
        tree.nodes[calleeIndex].column
      );
      let timeExport = "";
      if (importedStandardType(module, base, "std/time", "sleep")) timeExport = "sleep";
      if (importedStandardType(module, base, "std/time", "delay")) timeExport = "delay";
      if (timeExport.byteLength > 0) {
        const standard = timeCall(timeExport);
        const timeArguments = callArgumentNodes(children);
        const substitutions = Array<NativeValueBinding>();
        return try inferStandardCallType(module, modules, moduleIndex, arena, tree, calleeIndex, index,
          timeArguments, inout bindings, "", "", standard.name, standard.signature, substitutions,
          moduleIndex, moduleSymbolIndex(modules[moduleIndex], base), "standard", inout evidence);
      }
      if (isIntegerTypeName(base) || isFloatTypeName(base)) {
        if (children.length != 2) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `${base} numeric construction expects exactly one numeric value`,
            node.line,
            node.column
          );
        }
        const argument = children[1];
        // A literal takes the target type, as in Stage 0: `u64(18446744073709551615)`
        // is in range and `u8(300)` is not.
        const plainLiteral = tree.nodes[argument].kind == ExpressionKind.numberExpression
          && isNumericTypeName(base);
        if (
          !plainLiteral
          && isIntegerTypeName(base)
          && isContextualNumericLiteral(tree, argument)
          && tree.nodes[argument].kind == ExpressionKind.unaryExpression
        ) {
          // A signed constant converts by value; Stage 0 rejects it when the
          // target cannot represent it rather than trapping at run time.
          const operand = tree.nodes[argument].children[0];
          const constant = tree.nodes[argument].value == "-"
            ? `-${tree.nodes[operand].value}`
            : tree.nodes[operand].value.copyBytes(0, tree.nodes[operand].value.byteLength);
          if (!integerLiteralFits(constant, base)) throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch,
            "Z0104",
            module.path,
            `constant integer value ${constant} cannot convert to ${base}`,
            tree.nodes[argument].line,
            tree.nodes[argument].column,
            1
          );
        }
        const actual = plainLiteral
          ? try inferExpressionNodeTypeExpected(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            argument,
            base,
            inout bindings,
            inout evidence
          )
          : try inferExpressionNodeType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            argument,
            inout bindings,
            inout evidence
          );
        if (actual.byteLength == 0) {
          // Stage 1 intentionally defers foreign scalar identity until that
          // ABI evidence enters the native graph. Stage 0 remains authoritative
          // for this conversion rather than inventing a conflicting type.
          return copiedString(base);
        }
        try requireSettledExpressionType(module, tree, argument, actual);
        // A number seen through a view converts as the number it is.
        const source = stringStartsWith(actual, "view ") ? actual.copyBytes(5, actual.byteLength) : copy actual;
        if (!isIntegerConstructionSource(modules, moduleIndex, source)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `${base} numeric construction requires a numeric value, found ${actual}`,
            tree.nodes[argument].line,
            tree.nodes[argument].column
          );
        }
        recordExpressionResolution(
          modules,
          moduleIndex,
          tree,
          argument,
          actual,
          inout evidence
        );
        return copiedString(base);
      }
      if (importedStandardType(
        module,
        base,
        "std/memory",
        "Arena"
      )) {
        const arguments = callArgumentNodes(children);
        if (arguments.length > 1) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "Arena() expects no arguments or one options object",
            node.line,
            node.column
          );
        }
        if (arguments.length == 1) {
          const options = arguments[0];
          if (
            tree.nodes[options].kind != ExpressionKind.objectExpression
            || tree.nodes[options].children.length != 1
            || tree.nodes[options].labels.length != 1
            || tree.nodes[options].labels[0] != "initialCapacity"
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "Arena options require exactly initialCapacity",
              tree.nodes[options].line,
              tree.nodes[options].column
            );
          }
          const capacity = tree.nodes[options].children[0];
          const actual = try inferExpressionNodeTypeExpected(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            capacity,
            "usize",
            inout bindings,
            inout evidence
          );
          try requireExpressionType(
            module,
            modules,
            moduleIndex,
            tree,
            capacity,
            "usize",
            actual,
            bindings
          );
        }
        return copiedString(base);
      }
      if (importedStandardType(
        module,
        base,
        "std/memory",
        "replace"
      )) {
        const arguments = callArgumentNodes(children);
        if (arguments.length != 2) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `replace expects 2 arguments, received ${arguments.length}`,
            node.line,
            node.column
          );
        }
        const target = arguments[0];
        if (expressionCapabilityAccess(tree, target) != "inout") {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "replace requires inout <mutable storage> for its first argument",
            tree.nodes[target].line,
            tree.nodes[target].column
          );
        }
        const valueType = try inferExpressionNodeType(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          target,
          inout bindings,
          inout evidence
        );
        try requireSettledExpressionType(module, tree, target, valueType);
        let storedViewVisiting = Array<String>();
        if (typeContainsStoredView(
          modules,
          moduleIndex,
          valueType,
          storedViewVisiting
        )) throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `replace cannot exchange view-bearing storage ${valueType} in the first ownership tier`,
          tree.nodes[target].line,
          tree.nodes[target].column
        );
        if (!typeIsClassReference(
          module,
          modules,
          moduleIndex,
          valueType
        )) {
          let classStorageVisiting = Array<String>();
          if (typeContainsClassReferenceStorage(
            module,
            modules,
            moduleIndex,
            valueType,
            inout classStorageVisiting
          )) throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `replace cannot exchange aggregate storage containing ARC class identity ${valueType} in the first ownership tier`,
            tree.nodes[target].line,
            tree.nodes[target].column
          );
        }
        const replacement = arguments[1];
        const replacementRoot = expressionStorageRootName(tree, replacement);
        const explicitMove = tree.nodes[replacement].kind
            == ExpressionKind.unaryExpression
          && tree.nodes[replacement].value == "move";
        if (
          replacementRoot.byteLength > 0
          && typeMovesOnOwnedUse(modules, moduleIndex, valueType)
          && !explicitMove
        ) throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "replacing from an existing owner requires an explicit move",
          tree.nodes[replacement].line,
          tree.nodes[replacement].column
        );
        const substitutions = Array<NativeValueBinding>();
        const signature = memoryReplaceSignature(valueType);
        let displacedClassIdentity: usize = 0;
        let displacedClassContained = false;
        let replacementClassIdentity: usize = 0;
        let replacementClassContained = false;
        const exchangesClassIdentity = typeIsClassReference(
          module,
          modules,
          moduleIndex,
          valueType
        );
        if (exchangesClassIdentity) {
          displacedClassIdentity = expressionNodeClassAliasIdentity(
            tree,
            target,
            bindings,
            modules,
            moduleIndex
          );
          displacedClassContained = expressionNodeClassAliasIsContained(
            tree,
            target,
            bindings
          );
          replacementClassIdentity = expressionNodeClassAliasIdentity(
            tree,
            replacement,
            bindings,
            modules,
            moduleIndex
          );
          replacementClassContained = expressionNodeClassAliasIsContained(
            tree,
            replacement,
            bindings
          );
        }
        const resultType = try inferSignatureCallType(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          calleeIndex,
          index,
          arguments,
          inout bindings,
          "",
          "",
          "replace",
          signature,
          substitutions,
          0,
          0,
          "value",
          inout evidence
        );
        if (exchangesClassIdentity) {
          const resultBinding = memoryReplaceClassAliasBindingName(node.offset);
          const existingResultType = valueBindingType(bindings, resultBinding);
          if (existingResultType.byteLength == 0) {
            addValueBinding(inout bindings, resultBinding, valueType);
          }
          setValueBindingClassAlias(
            inout bindings,
            resultBinding,
            displacedClassIdentity
          );
          setValueBindingClassAliasContained(
            inout bindings,
            resultBinding,
            displacedClassContained
          );
          const targetRoot = expressionStorageRootName(tree, target);
          if (targetRoot.byteLength > 0 && projectedFieldCount(tree, target) == 0) {
            setValueBindingClassAlias(
              inout bindings,
              targetRoot,
              replacementClassIdentity
            );
            setValueBindingClassAliasContained(
              inout bindings,
              targetRoot,
              replacementClassContained
            );
          }
          if (replacementClassContained) {
            restoreContainedClassAlias(
              inout bindings,
              replacementClassIdentity
            );
          }
        }
        return resultType;
      }
      let mutexBindingName = base.copyBytes(0, base.byteLength);
      match (genericTypeShape(callee)) {
        some(generic) => mutexBindingName = generic.base.copyBytes(
          0,
          generic.base.byteLength
        );
        none => {}
      }
      if (importedStandardType(
        module,
        mutexBindingName,
        "std/sync",
        "Mutex"
      )) {
        const arguments = callArgumentNodes(children);
        if (arguments.length != 1) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "Mutex<T>(value) expects exactly one value",
            node.line,
            node.column
          );
        }
        const argument = arguments[0];
        let valueType = "";
        match (genericTypeShape(callee)) {
          some(mutex) => {
            if (mutex.arguments.length != 1) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `Mutex expects one type argument, received ${mutex.arguments.length}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            valueType = mutex.arguments[0].copyBytes(
              0,
              mutex.arguments[0].byteLength
            );
          }
          none => {}
        }
        const actual = try inferExpressionNodeTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          argument,
          valueType,
          inout bindings,
          inout evidence
        );
        try requireSettledExpressionType(module, tree, argument, actual);
        if (valueType.byteLength == 0) {
          valueType = actual.copyBytes(0, actual.byteLength);
        } else {
          try requireExpressionType(
            module,
            modules,
            moduleIndex,
            tree,
            argument,
            valueType,
            actual,
            bindings
          );
        }
        if (!mutexPayloadSupported(valueType)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `Mutex cannot own ${valueType} in the first synchronization tier`,
            tree.nodes[calleeIndex].line,
            tree.nodes[calleeIndex].column
          );
        }
        let visiting = Array<String>();
        const root = expressionStorageRootName(tree, argument);
        const explicitMove = tree.nodes[argument].kind
            == ExpressionKind.unaryExpression
          && tree.nodes[argument].value == "move";
        if (
          root.byteLength > 0
          && typeHasCleanup(
            modules,
            moduleIndex,
            valueType,
            visiting
          )
          && !explicitMove
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "initializing Mutex from an existing owner requires an explicit move",
            tree.nodes[argument].line,
            tree.nodes[argument].column
          );
        }
        try consumeOwnedExpressionNode(
          module,
          modules,
          moduleIndex,
          tree,
          argument,
          valueType,
          false,
          inout bindings
        );
        let typeArguments = Array<String>();
        typeArguments.push(valueType);
        return parameterizedTypeName("Mutex", typeArguments);
      }
      if (base == "Array") {
        match (genericTypeShape(callee)) {
          some(array) => {
            if (array.arguments.length == 1) {
              const elementType = array.arguments[0].copyBytes(
                0,
                array.arguments[0].byteLength
              );
              const arguments = callArgumentNodes(children);
              let storedViewVisiting = Array<String>();
              const storedViewElement = typeContainsStoredView(
                modules,
                moduleIndex,
                elementType,
                storedViewVisiting
              );
              let storedViewOwner = "";
              if (storedViewElement) {
                let valueStructElement = false;
                match (typeSymbolLocation(modules, moduleIndex, elementType)) {
                  some(location) => {
                    valueStructElement = modules[location.moduleIndex]
                      .symbols[location.symbolIndex].kind
                      == ModuleSymbolKind.structSymbol;
                  }
                  none => {}
                }
                if (!valueStructElement) {
                  throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    `Array<${elementType}> cannot carry stored provenance in the first container tier`,
                    node.line,
                    node.column
                  );
                }
              }
              for (const argument of arguments) {
                const actual = try inferExpressionNodeTypeExpected(
                  module,
                  modules,
                  moduleIndex,
                  arena,
                  tree,
                  argument,
                  elementType,
                  inout bindings,
                  inout evidence
                );
                try requireExpressionType(
                  module,
                  modules,
                  moduleIndex,
                  tree,
                  argument,
                  elementType,
                  actual,
                  bindings
                );
                if (storedViewElement) {
                  const elementOwner = storedViewOwnerForExpression(
                    bindings,
                    tree,
                    argument
                  );
                  if (elementOwner.byteLength == 0) {
                    throw resolutionError(
                      ModuleResolveErrorKind.typeMismatch,
                      module.path,
                      "a view-bearing Array element must come directly from proven borrowed storage",
                      tree.nodes[argument].line,
                      tree.nodes[argument].column
                    );
                  }
                  if (storedViewOwner.byteLength == 0) {
                    storedViewOwner = elementOwner.copyBytes(
                      0,
                      elementOwner.byteLength
                    );
                  } else {
                    const mergedOwner = mergeViewOwners(
                      storedViewOwner,
                      elementOwner
                    );
                    if (mergedOwner == "__z_native_mixed_view_owner") {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        "a view-bearing Array must borrow from exactly one owner",
                        node.line,
                        node.column
                      );
                    }
                    storedViewOwner = move mergedOwner;
                  }
                }
                if (storedViewElement) {
                  if (
                    tree.nodes[argument].kind
                    == ExpressionKind.identifierExpression
                  ) {
                    const argumentRoot = expressionStorageRootName(
                      tree,
                      argument
                    );
                    markExpressionRootMoved(inout bindings, argumentRoot, tree, argument);
                  } else {
                    try consumeOwnedExpressionNode(
                      module,
                      modules,
                      moduleIndex,
                      tree,
                      argument,
                      elementType,
                      true,
                      inout bindings
                    );
                  }
                } else {
                  try consumeOwnedExpressionNode(
                    module,
                    modules,
                    moduleIndex,
                    tree,
                    argument,
                    elementType,
                    false,
                    inout bindings
                  );
                }
              }
              if (storedViewElement) {
                setExpressionViewOrigin(
                  inout bindings,
                  node.offset,
                  storedViewOwner
                );
              }
              return copiedString(callee);
            }
          }
          none => {}
        }
        try inferUnclassifiedCallArguments(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          children,
          inout bindings,
          inout evidence
        );
        return copiedString(callee);
      }
      if (base == "Once") {
        match (genericTypeShape(callee)) {
          some(once) => {
            if (
              once.arguments.length == 1
              && children.length == 1
            ) return copiedString(callee);
          }
          none => {}
        }
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "Once<T>() expects one type argument and no values",
          node.line,
          node.column
        );
      }
      if (base == "Map") {
        match (genericTypeShape(callee)) {
          some(map) => {
            if (map.arguments.length == 2) {
              let storedViewVisiting = Array<String>();
              if (typeContainsStoredView(
                modules,
                moduleIndex,
                map.arguments[1],
                storedViewVisiting
              )) {
                let valueStruct = false;
                match (typeSymbolLocation(
                  modules,
                  moduleIndex,
                  map.arguments[1]
                )) {
                  some(location) => valueStruct = modules[
                    location.moduleIndex
                  ].symbols[location.symbolIndex].kind
                    == ModuleSymbolKind.structSymbol;
                  none => {}
                }
                if (!valueStruct) {
                  throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    `Map cannot carry stored provenance for value type ${map.arguments[1]} in the first container tier`,
                    tree.nodes[calleeIndex].line,
                    tree.nodes[calleeIndex].column
                  );
                }
              }
            }
          }
          none => {}
        }
        try inferUnclassifiedCallArguments(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          children,
          inout bindings,
          inout evidence
        );
        return copiedString(callee);
      }
      if (base == "Set") {
        match (genericTypeShape(callee)) {
          some(set) => {
            if (set.arguments.length == 1) {
              let storedViewVisiting = Array<String>();
              if (typeContainsStoredView(
                modules,
                moduleIndex,
                set.arguments[0],
                storedViewVisiting
              )) {
                let valueStruct = false;
                match (typeSymbolLocation(
                  modules,
                  moduleIndex,
                  set.arguments[0]
                )) {
                  some(location) => valueStruct = modules[
                    location.moduleIndex
                  ].symbols[location.symbolIndex].kind
                    == ModuleSymbolKind.structSymbol;
                  none => {}
                }
                if (!valueStruct) {
                  throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    `Set cannot carry stored provenance for element type ${set.arguments[0]} in the first container tier`,
                    tree.nodes[calleeIndex].line,
                    tree.nodes[calleeIndex].column
                  );
                }
              }
            }
          }
          none => {}
        }
        try inferUnclassifiedCallArguments(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          children,
          inout bindings,
          inout evidence
        );
        return copiedString(callee);
      }
      if (base == "TextBuffer") {
        try inferUnclassifiedCallArguments(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          children,
          inout bindings,
          inout evidence
        );
        return copiedString(callee);
      }
      for (const declaration of module.program.aggregates) {
        if (declaration.name == base) {
          try inferUnclassifiedCallArguments(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            children,
            inout bindings,
            inout evidence
          );
          return copiedString(callee);
        }
      }
    }
    const callableCallType = try inferCallableSymbolCall(
      module, modules, moduleIndex, arena, tree, calleeIndex, index,
      inout bindings, inout evidence
    );
    match (callableCallType) {
      some(callType) => return callType;
      none => {}
    }
    if (
      tree.nodes[calleeIndex].kind == ExpressionKind.memberExpression
      && tree.nodes[calleeIndex].children.length == 1
    ) {
      const receiverIndex = tree.nodes[calleeIndex].children[0];
      const optionalMethodCall = tree.nodes[calleeIndex].optionalAccess;
      match (try standardStreamCall(module, tree, calleeIndex, bindings)) {
        some(stream) => {
          const streamNamespace = identifierLookupName(tree.nodes[tree.nodes[receiverIndex].children[0]].value);
          const streamArguments = callArgumentNodes(children);
          const noSubstitutions = Array<NativeValueBinding>();
          return try inferStandardCallType(module, modules, moduleIndex, arena, tree, calleeIndex, index,
            streamArguments, inout bindings, "", "", stream.name, stream.signature,
            noSubstitutions, moduleIndex, moduleSymbolIndex(modules[moduleIndex], streamNamespace),
            "standard", inout evidence);
        }
        none => {}
      }
      if (
        tree.nodes[receiverIndex].kind
          == ExpressionKind.identifierExpression
      ) {
        const namespaceName = identifierLookupName(
          tree.nodes[receiverIndex].value
        );
        const memberName = identifierLookupName(
          tree.nodes[calleeIndex].value
        );
        if (memberName == "fromBits") {
          const namespaceType = transparentTypeName(modules, moduleIndex, namespaceName);
          const bitsType = numericBitsType(namespaceType);
          if (bitsType.byteLength == 0 && (isIntegerTypeName(namespaceType) || namespaceType == "boolean")) {
            throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
              "fromBits is available on signed integer and floating-point types; its argument must be the corresponding unsigned bit representation",
              tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column);
          }
          if (bitsType.byteLength > 0) {
            const signature = numericBitsSignature(namespaceType, true);
            const argumentNodes = callArgumentNodes(children);
            const substitutions = Array<NativeValueBinding>();
            return try inferSignatureCallType(
              module, modules, moduleIndex, arena, tree, calleeIndex, index,
              argumentNodes, inout bindings, "", "", `${namespaceType}.fromBits`,
              signature, substitutions, 0, 0, "value", inout evidence
            );
          }
        }
        if (memberName == "addressOf" && transparentTypeName(modules, moduleIndex, namespaceName) == "usize") {
          return try inferNativeHandleAddressCall(module, modules, moduleIndex, arena, tree, calleeIndex, index,
            children, inout bindings, inout evidence);
        }
        if (
          memberName == "spawn"
          && importedStandardType(
            module,
            namespaceName,
            "std/thread",
            "thread"
          )
        ) {
          let workerBindings = copyValueBindings(bindings);
          for (const argument of children) {
            if (tree.nodes[argument].kind != ExpressionKind.closureExpression) continue;
            const captures = closureCaptureNames(arena, tree, argument, bindings);
            // The worker owns a snapshot of every capture, as in Stage 0.
            if (captures.length > 0 && tree.nodes[argument].value != "move") {
              throw codedModuleResolutionError(
                ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
                "thread.spawn requires `move` for a capturing closure",
                tree.nodes[argument].line, tree.nodes[argument].column, 1
              );
            }
            for (const capture of captures) {
              const captureType = valueBindingType(bindings, capture);
              const actualCaptureType = transparentTypeName(modules, moduleIndex, captureType);
              match (genericTypeShape(actualCaptureType)) {
                some(generic) => {
                  if (generic.base == "OnceLifetime"
                    && !typeMentionsActiveTypeParameter(bindings, actualCaptureType)
                    && !typeIsThreadTransferable(modules, moduleIndex, actualCaptureType)) {
                    throw resolutionError(
                      ModuleResolveErrorKind.typeMismatch, module.path,
                      `thread.spawn cannot transfer main-bound OnceLifetime capture "${capture}"; its payload must be safely shareable`,
                      tree.nodes[argument].line, tree.nodes[argument].column
                    );
                  }
                }
                none => {}
              }
              const visiting = Array<String>();
              // An endpoint carries its messages to the other thread.
              if (
                !typeMentionsActiveTypeParameter(bindings, captureType)
                && typeHoldsUntransferableEndpoint(modules, moduleIndex, captureType, visiting)
              ) throw codedModuleResolutionError(
                ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
                `capture "${capture}" of type ${captureType} cannot cross a native thread boundary yet`,
                tree.nodes[argument].line, tree.nodes[argument].column, 1
              );
              if (typeContainsNativeObjCStorage(modules, moduleIndex, captureType, visiting)) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  `thread.spawn cannot transfer capture "${capture}" containing Objective-C object storage; erased identity does not grant thread permission`,
                  tree.nodes[argument].line, tree.nodes[argument].column
                );
              }
              if (!typeMentionsActiveTypeParameter(bindings, captureType)) {
                try requireThreadSpawnClassCapture(module, modules, moduleIndex, tree, argument, capture, captureType);
                try requireThreadSpawnValueCapture(module, modules, moduleIndex, tree, argument, capture, captureType);
              }
            }
          }
          addValueBinding(
            inout workerBindings,
            "__z_native_executor_context",
            ""
          );
          // The worker body runs on its new thread wherever it is written,
          // even inside a closure scheduled on thread.main.
          addValueBinding(
            inout workerBindings,
            "__z_native_closure_executor_context",
            ""
          );
          // Each closure argument is the worker's own body.
          for (const argument of children) {
            if (tree.nodes[argument].kind != ExpressionKind.closureExpression) continue;
            const bodyMarker = threadBodyClosureBindingName(tree.nodes[argument].offset);
            addValueBinding(inout workerBindings, bodyMarker, "true");
            const runOnceMarker = runOnceClosureBindingName(tree.nodes[argument].offset);
            addValueBinding(inout workerBindings, runOnceMarker, "true");
          }
          try inferUnclassifiedCallArguments(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            children,
            inout workerBindings,
            inout evidence
          );
          copyBindingFlowStates(inout bindings, workerBindings);
          // After the body, as in Stage 0: reaching a main-isolated member
          // directly reports its executor context there first.
          for (const argument of children) {
            if (tree.nodes[argument].kind != ExpressionKind.closureExpression) continue;
            const captures = closureCaptureNames(arena, tree, argument, bindings);
            for (const capture of captures) {
              const captureType = valueBindingType(bindings, capture);
              if (typeMentionsActiveTypeParameter(bindings, captureType)) continue;
              try requireOpaqueThreadSpawnCapture(module, modules, moduleIndex, arena, tree, argument, capture,
                captureType, evidence.awaitedHops);
            }
            try requireThreadSpawnResult(module, modules, moduleIndex, tree, argument);
          }
          // The worker's handle, as in Stage 0: `(): T` gives Task<T> and
          // `(): T throws E` gives Task<T, E>, so `await` types its result.
          for (const argument of children) {
            const worker = view tree.nodes[argument];
            if (worker.kind != ExpressionKind.closureExpression || worker.labels.length < 2) continue;
            let workerReturn = copy worker.labels[0];
            let workerError = copy worker.labels[1];
            // An expression closure's result is its inferred signature's.
            if (workerReturn.byteLength == 0) {
              for (const resolution of evidence.expressionResolutions) {
                if (resolution.offset != worker.offset || resolution.line != worker.line
                  || resolution.column != worker.column) continue;
                match (nativeFunctionSignature(resolution.typeName)) {
                  some(signature) => {
                    workerReturn = copy signature.returnType;
                    workerError = copy signature.errorType;
                  }
                  none => {}
                }
              }
            }
            if (workerReturn.byteLength == 0) continue;
            if (workerError.byteLength > 0) return `Task<${workerReturn}, ${workerError}>`;
            return `Task<${workerReturn}>`;
          }
          return "";
        }
        const shadowedSelectorNamespace = memberName == "selector" || memberName == "optionalCall" || memberName == "action" ? valueBindingType(bindings, namespaceName) : "";
        if (memberName == "optionalCall" && importedStandardNamespace(module, namespaceName, "std/objc")
          && shadowedSelectorNamespace.byteLength == 0) {
          if (children.length != 2 || tree.nodes[children[1]].kind != ExpressionKind.callExpression
            || tree.nodes[children[1]].children.length == 0) {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
              "objc.optionalCall requires one direct synchronous super.method(...) call", tree.nodes[index].line, tree.nodes[index].column, 1);
          }
          const inner = children[1];
          const innerCallee = view tree.nodes[tree.nodes[inner].children[0]];
          if (innerCallee.kind != ExpressionKind.memberExpression || innerCallee.children.length != 1
            || tree.nodes[innerCallee.children[0]].kind != ExpressionKind.identifierExpression
            || tree.nodes[innerCallee.children[0]].value != "super") {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
              "objc.optionalCall requires one direct synchronous super.method(...) call", tree.nodes[index].line, tree.nodes[index].column, 1);
          }
          for (const label of tree.nodes[index].labels) {
            if (label.byteLength > 0) throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
              "objc.optionalCall does not accept labeled arguments", tree.nodes[index].line, tree.nodes[index].column, 1);
          }
          const previousOptionalSuper = valueBindingType(bindings, "__z_optional_objc_super_offset");
          addValueBinding(inout bindings, "__z_optional_objc_super_offset", `${tree.nodes[inner].offset}`);
          const result = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, inner, inout bindings, inout evidence);
          addValueBinding(inout bindings, "__z_optional_objc_super_offset", previousOptionalSuper);
          let checked = false;
          for (const call of evidence.callResolutions) {
            if (call.offset == tree.nodes[inner].offset && call.kind == "objcSuper" && call.objectiveCOptionalSuper) checked = true;
          }
          if (!checked) {
            if (!hasNativeObjCRegistrationMetadata(modules)) return "";
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
              "objc.optionalCall requires checked superclass dispatch and cannot conditionally initialize a native receiver", tree.nodes[index].line, tree.nodes[index].column, 1);
          }
          recordExpressionResolution(modules, moduleIndex, tree, inner, result, inout evidence);
          return result == "void" ? "void" : `Option<${result}>`;
        }
        if (memberName == "action" && importedStandardNamespace(module, namespaceName, "std/objc")
          && shadowedSelectorNamespace.byteLength == 0) {
          // Checking the spelling needs the imported Objective-C declarations.
          if (!hasNativeObjCRegistrationMetadata(modules)) return "";
          try resolveObjCActionReference(module, modules, tree, index, inout evidence);
          return "objc.Selector";
        }
        if (memberName == "selector" && importedStandardNamespace(module, namespaceName, "std/objc")
          && shadowedSelectorNamespace.byteLength == 0) {
          // The hybrid source-only graph cannot prove a foreign registration;
          // defer it without inferring Type.method as an executable value.
          if (!hasNativeObjCRegistrationMetadata(modules)) return "";
          for (const plan of evidence.objectiveCSelectors) {
            if (plan.offset == tree.nodes[index].offset && plan.line == tree.nodes[index].line && plan.column == tree.nodes[index].column) return "objc.Selector";
          }
          throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
            "objc.selector must be an inline argument of a checked target/selector registration", tree.nodes[index].line, tree.nodes[index].column, 1);
        }
        if (
          memberName == "adapt"
          && importedStandardNamespace(
            module,
            namespaceName,
            "std/objc"
          )
          // The hybrid source batch does not carry Clang protocol metadata
          // yet. Defer this call to Stage 0 just like other unavailable
          // foreign ABI semantics instead of inventing a native rejection.
          && hasNativeObjCRegistrationMetadata(modules)
        ) return try inferObjCAdapter(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          index,
          calleeIndex,
          namespaceName,
          inout bindings,
          inout evidence
        );
        if (
          memberName == "bind"
          && importedStandardNamespace(module, namespaceName, "std/objc")
          && hasNativeObjCRegistrationMetadata(modules)
        ) return try inferObjCBinding(module, modules, moduleIndex, arena, tree, index, namespaceName,
          inout bindings, inout evidence);
        if (
          memberName == "register"
          && importedStandardNamespace(
            module,
            namespaceName,
            "std/objc"
          )
          && hasNativeObjCRegistrationMetadata(modules)
        ) return try inferObjCRegistration(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          index,
          namespaceName,
          inout bindings,
          inout evidence
        );
        if (
          memberName == "connect"
          && importedStandardNamespace(
            module,
            namespaceName,
            "std/objc"
          )
        ) {
          // Stage 0 proves the target/action object's executor contract from
          // imported Objective-C metadata. That metadata is not in the native
          // source-module graph yet, so retain the proven caller executor while
          // validating the callback instead of treating it as an arbitrary
          // closure. A non-main caller remains unknown and cannot gain affinity.
          let connectionBindings = copyValueBindings(bindings);
          const connectionExecutorContext = currentExecutorContext(bindings);
          addValueBinding(
            inout connectionBindings,
            "__z_native_closure_executor_context",
            connectionExecutorContext
          );
          try inferObjCConnectArguments(
            module, modules, moduleIndex, arena, tree, index, children,
            inout connectionBindings, inout evidence
          );
          copyBindingFlowStates(inout bindings, connectionBindings);
          return "";
        }
        if (
          memberName == "pool"
          && importedStandardNamespace(
            module,
            namespaceName,
            "std/objc"
          )
        ) {
          const argumentNodes = callArgumentNodes(children);
          if (argumentNodes.length != 1) {
            throw genericCallError(
              module,
              tree,
              calleeIndex,
              `objc.pool expects 1 argument, received ${argumentNodes.length}`
            );
          }
          const operation = argumentNodes[0];
          const operationType = try inferExpressionNodeType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            operation,
            inout bindings,
            inout evidence
          );
          const signature = match (nativeFunctionSignature(operationType)) {
            some(signature) => signature;
            none => throw genericCallError(
              module,
              tree,
              operation,
              "objc.pool expects one synchronous zero-argument closure"
            );
          };
          if (
            signature.asynchronous
            || signature.parameterTypes.length != 0
          ) throw genericCallError(
            module,
            tree,
            operation,
            "objc.pool expects one synchronous zero-argument closure"
          );
          if (signature.errorType.byteLength > 0) {
            return pendingThrowingCallType(
              signature.returnType,
              signature.errorType
            );
          }
          return signature.returnType.copyBytes(
            0,
            signature.returnType.byteLength
          );
        }
        match (try standardCallShape(
          module,
          modules,
          moduleIndex,
          arena,
          tree,
          calleeIndex,
          children,
          namespaceName,
          memberName,
          inout bindings,
          inout evidence
        )) {
          some(standard) => {
            const namespaceSymbol = moduleSymbolIndex(
              modules[moduleIndex],
              namespaceName
            );
            if (
              namespaceSymbol
                < modules[moduleIndex].symbols.length
              || namespaceName == "String"
            ) {
              const substitutions = Array<NativeValueBinding>();
              const argumentNodes = callArgumentNodes(children);
              const resolutionKind = namespaceName == "String" ? "intrinsic" : "standard";
              return try inferStandardCallType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                calleeIndex,
                index,
                argumentNodes,
                inout bindings,
                "",
                "",
                standard.name,
                standard.signature,
                substitutions,
                moduleIndex,
                namespaceName == "String" ? 0 : namespaceSymbol,
                resolutionKind,
                inout evidence
              );
            }
          }
          none => {}
        }
        const shadowingBinding = valueBindingType(bindings, namespaceName);
        if (shadowingBinding.byteLength == 0) {
          try requireNamespaceMember(module, modules, moduleIndex, tree, calleeIndex, namespaceName, memberName,
            false);
        }
        if (namespaceName == "String" && memberName == "from") {
          return try inferStringFromCall(module, modules, moduleIndex, arena, tree, calleeIndex, children,
            inout bindings, inout evidence);
        }
        const foreignNamespaceIndex = moduleSymbolIndex(
          modules[moduleIndex],
          namespaceName
        );
        if (
          foreignNamespaceIndex < modules[moduleIndex].symbols.length
          && modules[moduleIndex].symbols[foreignNamespaceIndex].kind
            == ModuleSymbolKind.namespaceSymbol
          && modules[moduleIndex].symbols[foreignNamespaceIndex]
            .foreignHeader.byteLength > 0
        ) {
          throw missingForeignMember(
            module, modules, moduleIndex, foreignNamespaceIndex,
            namespaceName, memberName,
            tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column
          );
        }
      }
      if (tree.nodes[receiverIndex].kind == ExpressionKind.memberExpression) {
        // A C++ namespace path below a foreign import that named no callable.
        const foreignPath = typeExpressionName(tree, receiverIndex);
        let rootLength: usize = 0;
        while (rootLength < foreignPath.byteLength && foreignPath.byteAt(rootLength) != 46) {
          rootLength = rootLength + 1;
        }
        const foreignRoot = foreignPath.copyBytes(0, rootLength);
        const rootIndex = moduleSymbolIndex(modules[moduleIndex], foreignRoot);
        const memberName = identifierLookupName(tree.nodes[calleeIndex].value);
        let receiverIsType = false;
        match (typeSymbolLocation(modules, moduleIndex, foreignPath)) {
          some(_) => receiverIsType = true;
          none => {}
        }
        // So is a value read through a type (`WebKit.NSRunLoop.mainRunLoop`).
        let prefixEnd = rootLength + 1;
        while (!receiverIsType && prefixEnd < foreignPath.byteLength) {
          if (foreignPath.byteAt(prefixEnd) == 46) {
            const prefix = foreignPath.copyBytes(0, prefixEnd);
            match (typeSymbolLocation(modules, moduleIndex, prefix)) {
              some(_) => receiverIsType = true;
              none => {}
            }
          }
          prefixEnd = prefixEnd + 1;
        }
        // A type receiver (`AppKit.NSMenuItem.alloc()`) is a member call.
        if (
          rootLength > 0
          && !receiverIsType
          && rootIndex < modules[moduleIndex].symbols.length
          && modules[moduleIndex].symbols[rootIndex].kind == ModuleSymbolKind.namespaceSymbol
          && modules[moduleIndex].symbols[rootIndex].foreignHeader.byteLength > 0
        ) {
          const qualifiedMember = `${foreignPath}.${memberName}`;
          match (typeSymbolLocation(modules, moduleIndex, qualifiedMember)) {
            some(_) => {}
            none => throw missingForeignMember(
              module, modules, moduleIndex, rootIndex, foreignPath, memberName,
              tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column
            );
          }
        }
      }
      let ownerType = try inferExpressionNodeType(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        receiverIndex,
        inout bindings,
        inout evidence
      );
      try requireSettledExpressionType(module, tree, receiverIndex, ownerType);
      ownerType = builtinTypeName(modules, moduleIndex, ownerType);
      if (!optionalMethodCall) try requireNonnullableMemberReceiver(module, modules, moduleIndex, tree, receiverIndex, ownerType);
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        receiverIndex,
        ownerType,
        inout evidence
      );
      if (optionalMethodCall) {
        match (optionalReceiverPayloadType(ownerType)) {
          some(payload) => ownerType = payload.copyBytes(
            0,
            payload.byteLength
          );
          none => throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `optional call requires Option<T>, found ${ownerType}`,
            tree.nodes[receiverIndex].line,
            tree.nodes[receiverIndex].column
          );
        }
      }
      // A viewed receiver is lent by its owner; only an owned one can be
      // an unbound temporary.
      const receiverIsView = stringStartsWith(ownerType, "view ");
      if (receiverIsView) {
        ownerType = ownerType.copyBytes(5, ownerType.byteLength);
      }
      if (optionalMethodCall) try requireNonnullableMemberReceiver(
        module, modules, moduleIndex, tree, receiverIndex, ownerType
      );
      let staticMethod = false;
      if (ownerType.byteLength == 0) {
        const authoredCandidate = typeExpressionName(tree, receiverIndex);
        const candidate = transparentTypeName(modules, moduleIndex, authoredCandidate);
        const candidateBase = qualifiedTypeBase(candidate);
        if (
          qualifiedTypeMember(candidate) == "NSData"
          && importedStandardNamespace(
            module,
            candidateBase,
            "Foundation/Foundation.h"
          )
        ) {
          ownerType = candidate.copyBytes(0, candidate.byteLength);
          staticMethod = true;
        } else {
          let channelFactory = false;
          match (genericTypeShape(candidate)) {
            some(generic) => {
              channelFactory = generic.arguments.length == 1
                && (generic.base == "Array" || standardChannelTypeKind(module, generic.base) == "Channel");
            }
            none => {}
          }
          if (isVectorTypeName(candidate)) return try inferVectorStaticCall(
            module, modules, moduleIndex, arena, tree, calleeIndex, index, candidate, inout bindings, inout evidence
          );
          if (channelFactory) {
            ownerType = candidate.copyBytes(0, candidate.byteLength);
            staticMethod = true;
          } else {
            match (typeSymbolLocation(modules, moduleIndex, candidate)) {
              some(typeLocation) => {
                const typeKind = modules[typeLocation.moduleIndex].symbols[typeLocation.symbolIndex].kind;
                if (
                  typeKind == ModuleSymbolKind.structSymbol
                  || typeKind == ModuleSymbolKind.classSymbol
                ) {
                  ownerType = candidate.copyBytes(0, candidate.byteLength);
                  staticMethod = true;
                }
              }
              none => {}
            }
          }
        }
      }
      if (ownerType.byteLength > 0) {
        const methodName = identifierLookupName(tree.nodes[calleeIndex].value);
        if (staticMethod) {
          match (genericTypeShape(ownerType)) {
            some(channel) => {
              if (channel.base == "Array" && channel.arguments.length == 1) {
                const elementType = view channel.arguments[0];
                let visiting = Array<String>();
                if (typeContainsStoredView(modules, moduleIndex, elementType, visiting)) {
                  const valueStruct = match (typeSymbolLocation(modules, moduleIndex, elementType)) {
                    some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind == ModuleSymbolKind.structSymbol;
                    none => false;
                  };
                  if (!valueStruct) throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch, module.path,
                    `Array<${elementType}> cannot carry stored provenance in the first container tier`, node.line, node.column
                  );
                }
                const argumentNodes = callArgumentNodes(children);
                for (const label of tree.nodes[index].labels) {
                  if (label.byteLength > 0) throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch, module.path,
                    "Array.withCapacity does not accept argument labels", node.line, node.column
                  );
                }
                if (optionalMethodCall || methodName != "withCapacity") throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  `Array has no static method "${methodName}"; use Array<T>.withCapacity(minimumCapacity)`,
                  tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column
                );
                if (argumentNodes.length != 1) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  `Array.withCapacity expects 1 argument, received ${argumentNodes.length}`,
                  tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column
                );
                const capacity = argumentNodes[0];
                let capacityType = try inferExpressionNodeType(
                  module, modules, moduleIndex, arena, tree, capacity, inout bindings, inout evidence
                );
                if (isContextualNumericOperand(tree, capacity)) {
                  try contextualizeNumericOperand(module, modules, moduleIndex, tree, capacity, "usize", inout evidence);
                  capacityType = "usize";
                }
                capacityType = transparentTypeName(modules, moduleIndex, capacityType);
                if (capacityType.byteLength == 0) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  "Array.withCapacity requires usize; the argument type could not be resolved",
                  tree.nodes[capacity].line, tree.nodes[capacity].column
                );
                if (capacityType != "usize") throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  `Array.withCapacity requires usize, found ${capacityType}`,
                  tree.nodes[capacity].line, tree.nodes[capacity].column
                );
                return ownerType;
              }
              if (
                channel.arguments.length == 1
                && standardChannelTypeKind(module, channel.base) == "Channel"
              ) {
                if (optionalMethodCall) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `optional call cannot invoke Channel.${methodName}`,
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
                if (methodName != "bounded" && methodName != "oneshot") throw resolutionError(
                  ModuleResolveErrorKind.unknownMember,
                  module.path,
                  `Channel has no static method "${methodName}"; use Channel<T>.bounded(capacity) or Channel<T>.oneshot()`,
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
                const argumentNodes = callArgumentNodes(children);
                if (methodName == "oneshot") {
                  if (argumentNodes.length != 0) throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    `Channel.oneshot expects no arguments, received ${argumentNodes.length}`,
                    tree.nodes[index].line,
                    tree.nodes[index].column
                  );
                  const payload = view channel.arguments[0];
                  return `Channel.OneshotEndpoints<${payload}>`;
                }
                if (argumentNodes.length != 1) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `Channel.bounded expects 1 capacity argument, received ${argumentNodes.length}`,
                  tree.nodes[index].line,
                  tree.nodes[index].column
                );
                const capacity = argumentNodes[0];
                const capacityType = try inferExpressionNodeType(
                  module,
                  modules,
                  moduleIndex,
                  arena,
                  tree,
                  capacity,
                  inout bindings,
                  inout evidence
                );
                try requireSettledExpressionType(
                  module,
                  tree,
                  capacity,
                  capacityType
                );
                if (!isIntegerTypeName(capacityType)) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `Channel.bounded capacity must be an integer, found ${capacityType}`,
                  tree.nodes[capacity].line,
                  tree.nodes[capacity].column
                );
                if (
                  tree.nodes[capacity].kind == ExpressionKind.numberExpression
                  && tree.nodes[capacity].value == "0"
                ) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "Channel.bounded capacity must be greater than zero",
                  tree.nodes[capacity].line,
                  tree.nodes[capacity].column
                );
                // Any message type may make a channel. One that cannot cross
                // threads is checked where an endpoint would carry it across.
                const payload = view channel.arguments[0];
                return `Channel.Endpoints<${payload}>`;
              }
            }
            none => {}
          }
        }
        if (
          staticMethod
          && qualifiedTypeMember(ownerType) == "NSData"
          && (methodName == "copy" || methodName == "borrow")
        ) {
          if (optionalMethodCall) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "optional call cannot invoke an NSData byte bridge",
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          let parameterModes = Array<String>();
          parameterModes.push("in");
          let parameterTypes = Array<String>();
          parameterTypes.push(methodName == "borrow"
            ? "embed.StaticBytes"
            : "Slice<u8>");
          const signature = ModuleFunctionSignature({
            asynchronous: false,
            executorAffinity: "",
            threadContract: "",
            typeParameters: Array<String>(),
            typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
            parameterModes,
            parameterTypes,
            viewParameter: Option<usize>.none,
            invalidatesParameters: Array<usize>(),
            invalidatesLifetimes: Array<String>(),
            returnType: ownerType.copyBytes(0, ownerType.byteLength),
            errorType: "",
          });
          const dataNamespace = qualifiedTypeBase(ownerType);
          const dataSymbolIndex = moduleSymbolIndex(
            modules[moduleIndex],
            dataNamespace
          );
          if (
            dataSymbolIndex >= modules[moduleIndex].symbols.length
            || modules[moduleIndex].symbols[dataSymbolIndex].kind
              != ModuleSymbolKind.namespaceSymbol
          ) throw resolutionError(
            ModuleResolveErrorKind.unknownType,
            module.path,
            `could not resolve Objective-C type ${ownerType}`,
            tree.nodes[receiverIndex].line,
            tree.nodes[receiverIndex].column
          );
          const substitutions = Array<NativeValueBinding>();
          const argumentNodes = callArgumentNodes(children);
          const dataCallKind = methodName == "borrow"
            ? "objectiveCDataBorrow"
            : "objectiveCDataCopy";
          return try inferSignatureCallType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            calleeIndex,
            index,
            argumentNodes,
            inout bindings,
            "",
            "",
            `${ownerType}.${methodName}`,
            signature,
            substitutions,
            moduleIndex,
            dataSymbolIndex,
            dataCallKind,
            inout evidence
          );
        }
        if (
          ownerType == "TaskScope"
          || importedStandardType(
            module,
            ownerType,
            "std/async",
            "TaskScope"
          )
        ) {
          if (optionalMethodCall) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "optional call cannot invoke TaskScope methods",
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          const argumentNodes = callArgumentNodes(children);
          if (methodName == "schedule") {
            if (
              argumentNodes.length != 2
              || tree.nodes[argumentNodes[1]].kind
                != ExpressionKind.closureExpression
            ) throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "TaskScope.schedule expects thread.main and one closure",
              node.line,
              node.column
            );
            // The executor is named where it places work, and thread.main
            // is the only one, as in Stage 0: no value holds an executor.
            const executorIndex = argumentNodes[0];
            let mainExecutor = tree.nodes[executorIndex].kind == ExpressionKind.memberExpression
              && tree.nodes[executorIndex].value == "main" && tree.nodes[executorIndex].children.length == 1
              && tree.nodes[tree.nodes[executorIndex].children[0]].kind == ExpressionKind.identifierExpression;
            if (mainExecutor) {
              const executorNamespace = identifierLookupName(tree.nodes[tree.nodes[executorIndex].children[0]].value);
              const shadowing = valueBindingType(bindings, executorNamespace);
              mainExecutor = shadowing.byteLength == 0
                && importedStandardType(module, executorNamespace, "std/thread", "thread");
            }
            if (!mainExecutor) {
              let length = tree.nodes[executorIndex].value.byteLength;
              if (length == 0) length = 1;
              throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0710", module.path,
                "TaskScope.schedule currently requires thread.main",
                tree.nodes[executorIndex].line, tree.nodes[executorIndex].column, length);
            }
            const closureIndex = argumentNodes[1];
            // The scope's executor runs a synchronous operation as one job
            // and an async one as a child frame.
            const asyncOperation = tree.nodes[closureIndex].labels.length > 3
              && tree.nodes[closureIndex].labels[3] == "async";
            const contextualType = asyncOperation
              ? "__z_native_function:async () => void"
              : "__z_native_function:() => void";
            let taskScopeBindings = copyValueBindings(bindings);
            addValueBinding(
              inout taskScopeBindings,
              "__z_native_closure_executor_context",
              "thread.main"
            );
            // An async operation's frame takes its captures; a synchronous
            // one stays an ordinary closure, as in Stage 0.
            if (asyncOperation) {
              const runOnceMarker = runOnceClosureBindingName(tree.nodes[closureIndex].offset);
              addValueBinding(inout taskScopeBindings, runOnceMarker, "true");
            }
            const closureType = try inferExpressionNodeTypeExpected(
              module,
              modules,
              moduleIndex,
              arena,
              tree,
              closureIndex,
              contextualType,
              inout taskScopeBindings,
              inout evidence
            );
            copyBindingFlowStates(inout bindings, taskScopeBindings);
            match (nativeFunctionSignature(closureType)) {
              some(signature) => {
                if (
                  signature.asynchronous != asyncOperation
                  || signature.parameterTypes.length != 0
                  || signature.returnType != "void"
                  || signature.errorType.byteLength > 0
                ) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "TaskScope.schedule requires () => void or async () => void",
                  tree.nodes[closureIndex].line,
                  tree.nodes[closureIndex].column
                );
              }
              none => throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "TaskScope.schedule could not resolve its closure",
                tree.nodes[closureIndex].line,
                tree.nodes[closureIndex].column
              );
            }
            // Accepted work may run after the submitter returns, on the
            // scope's executor: it owns its captures, which must be
            // shareable, as in Stage 0.
            const scheduledCaptures = closureCaptureNames(arena, tree, closureIndex, bindings);
            if (scheduledCaptures.length > 0 && tree.nodes[closureIndex].value != "move") {
              const code = asyncOperation ? "Z0704" : "Z0212";
              const message = asyncOperation
                ? "TaskScope.schedule requires `move` for a capturing closure"
                : "a borrowed capturing closure cannot become a function value; use move to own its environment";
              throw codedModuleResolutionError(
                ModuleResolveErrorKind.typeMismatch, code, module.path, message,
                tree.nodes[closureIndex].line, tree.nodes[closureIndex].column, 1
              );
            }
            for (const captured of scheduledCaptures) {
              const capturedType = valueBindingType(bindings, captured);
              if (capturedType.byteLength == 0 || isActiveTypeParameter(bindings, capturedType)
                || importedStandardType(module, capturedType, "std/async", "TaskScope")
                || importedStandardType(module, capturedType, "std/async", "TaskControl")
                || typeIsThreadShareable(modules, moduleIndex, capturedType)) continue;
              // A main-isolated value scheduled from main stays on main, and
              // so does a callable that runs on main, as in Stage 0.
              let remainsOnMain = false;
              if (currentExecutorContext(bindings) == "thread.main") {
                const expanded = transparentTypeName(modules, moduleIndex, capturedType);
                match (nativeFunctionSignature(expanded)) {
                  some(signature) => remainsOnMain = signature.threadContract == "thread.main";
                  none => match (typeSymbolLocation(modules, moduleIndex, expanded)) {
                    some(location) => remainsOnMain = aggregateExecutorAffinity(
                      modules, location.moduleIndex, location.symbolIndex) == "thread.main";
                    none => {}
                  }
                }
              }
              if (remainsOnMain) continue;
              throw codedModuleResolutionError(
                ModuleResolveErrorKind.typeMismatch, "Z0704", module.path,
                `capture "${captured}" of type ${capturedType} cannot cross to the scope executor`,
                tree.nodes[closureIndex].line, tree.nodes[closureIndex].column, 1
              );
            }
            return "TaskControl";
          }
          if (methodName == "close" || methodName == "cancel") {
            if (argumentNodes.length != 0) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `TaskScope.${methodName} expects no arguments`,
                node.line,
                node.column
              );
            }
            return "Task<void>";
          }
          throw resolutionError(
            ModuleResolveErrorKind.unknownMember,
            module.path,
            `TaskScope has no method "${methodName}"`,
            tree.nodes[calleeIndex].line,
            tree.nodes[calleeIndex].column
          );
        }
        match (genericTypeShape(ownerType)) {
          some(task) => if (task.base == "Task" && methodName == "cancel") {
            const argumentNodes = callArgumentNodes(children);
            if (argumentNodes.length != 0) throw resolutionError(
              ModuleResolveErrorKind.typeMismatch, module.path, "Task.cancel expects no arguments", node.line, node.column
            );
            // It joins the task, so the handle is used up, as by await.
            try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, receiverIndex, ownerType, false,
              inout bindings);
            return "Task<void>";
          }
          none => {}
        }
        const vectorOwner = transparentTypeName(modules, moduleIndex, ownerType);
        recordVectorOperand(modules, moduleIndex, tree, receiverIndex, vectorOwner, inout evidence);
        if (methodName == "select" && vectorElementType(vectorOwner) == "boolean") return try inferVectorSelect(
          module, modules, moduleIndex, arena, tree, index, vectorOwner, inout bindings, inout evidence
        );
        if (methodName == "add" && importedStandardType(module, ownerType, "std/hash", "Hasher")) {
          const argumentNodes = callArgumentNodes(children);
          if (argumentNodes.length != 1) throw resolutionError(
            ModuleResolveErrorKind.typeMismatch, module.path, "Hasher.add expects exactly one value", node.line, node.column
          );
          const added = argumentNodes[0];
          let addedType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, added,
            inout bindings, inout evidence);
          if (buildsOptionNone(tree, added)) addedType = "Option.none";
          else try requireSettledExpressionType(module, tree, added, addedType);
          // A generic body is checked again with each type it is used with.
          if (addedType.byteLength > 0 && !bindingsInGenericBody(bindings)
            && !typeIsHashed(modules, moduleIndex, addedType)) throw resolutionError(
            ModuleResolveErrorKind.typeMismatch, module.path,
            `Hasher.add cannot hash ${addedType}: it takes a number, a boolean, a String, an enum without payloads, or a Hashable struct`,
            tree.nodes[added].line, tree.nodes[added].column
          );
          // What to hash follows from the type, which most expressions don't record.
          if (addedType.byteLength > 0) recordValueResolutionAt(modules, moduleIndex,
            operandTypeKey(tree.nodes[tree.root].offset, added),
            tree.nodes[added].line, tree.nodes[added].column, addedType, inout evidence);
          return "void";
        }
        if (
          ownerType == "TaskControl"
          || importedStandardType(
            module,
            ownerType,
            "std/async",
            "TaskControl"
          )
        ) {
          const argumentNodes = callArgumentNodes(children);
          if (methodName == "requestCancel" && argumentNodes.length == 0) {
            return "boolean";
          }
          throw resolutionError(
            ModuleResolveErrorKind.unknownMember,
            module.path,
            `TaskControl has no method "${methodName}"`,
            tree.nodes[calleeIndex].line,
            tree.nodes[calleeIndex].column
          );
        }
        if (
          ownerType == "Arena"
          || importedStandardType(
            module,
            ownerType,
            "std/memory",
            "Arena"
          )
        ) {
          if (
            valueBindingType(bindings, "__z_native_async_context")
              == "true"
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "Arena access cannot cross suspension in the first region tier",
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          if (optionalMethodCall) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "optional call cannot invoke Arena methods",
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          const receiverRoot = expressionStorageRootName(
            tree,
            receiverIndex
          );
          if (receiverRoot.byteLength == 0) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "Arena methods require named storage",
              tree.nodes[receiverIndex].line,
              tree.nodes[receiverIndex].column
            );
          }
          if (!valueBindingIsMutable(bindings, receiverRoot)) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `Arena.${methodName} requires addressable let storage`,
              tree.nodes[receiverIndex].line,
              tree.nodes[receiverIndex].column
            );
          }
          const argumentNodes = callArgumentNodes(children);
          if (methodName == "reset") {
            if (argumentNodes.length != 0) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `"reset" expects 0 arguments, received ${argumentNodes.length}`,
                node.line,
                node.column
              );
            }
            const liveView = liveViewBindingForOwner(
              bindings,
              receiverRoot
            );
            if (liveView.byteLength > 0) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `cannot reset Arena "${receiverRoot}" while view "${liveView}" is live`,
                tree.nodes[receiverIndex].line,
                tree.nodes[receiverIndex].column
              );
            }
            recordVariableChange(tree, receiverIndex, receiverRoot, receiverRoot, receiverRoot, false, inout bindings,
              inout evidence);
            return "void";
          }
          if (methodName != "create") {
            throw resolutionError(
              ModuleResolveErrorKind.unknownMember,
              module.path,
              `Arena has no method "${methodName}"`,
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          if (argumentNodes.length != 1) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `"create" expects 1 argument, received ${argumentNodes.length}`,
              node.line,
              node.column
            );
          }
          const argument = argumentNodes[0];
          const actual = try inferExpressionNodeType(
            module,
            modules,
            moduleIndex,
            arena,
            tree,
            argument,
            inout bindings,
            inout evidence
          );
          try requireSettledExpressionType(module, tree, argument, actual);
          if (
            actual == "void"
            || actual == "Arena"
            || importedStandardType(
              module,
              actual,
              "std/memory",
              "Arena"
            )
            || stringStartsWith(actual, "view ")
            || stringStartsWith(actual, "Slice<")
            || stringStartsWith(actual, "Task<")
          ) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `Arena.create cannot store ${actual}`,
              tree.nodes[argument].line,
              tree.nodes[argument].column
            );
          }
          match (typeSymbolLocation(modules, moduleIndex, actual)) {
            some(location) => {
              if (
                modules[location.moduleIndex].symbols[location.symbolIndex].kind
                  == ModuleSymbolKind.classSymbol
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "Arena.create does not directly root reference-identity objects in the first tier",
                  tree.nodes[argument].line,
                  tree.nodes[argument].column
                );
              }
            }
            none => {}
          }
          let storedViewVisiting = Array<String>();
          if (typeContainsStoredView(
            modules,
            moduleIndex,
            actual,
            storedViewVisiting
          )) {
            const storedViewOwner = storedViewOwnerForExpression(
              bindings,
              tree,
              argument
            );
            if (storedViewOwner == "__z_native_mixed_view_owner") {
              const argumentRoot = expressionStorageRootName(tree, argument);
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `view-bearing collection "${argumentRoot}" must establish the same Arena provenance on every continuing path`,
                tree.nodes[argument].line,
                tree.nodes[argument].column
              );
            }
            if (
              !viewOwnerIsOwnerless(storedViewOwner)
              && storedViewOwner != receiverRoot
            ) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "Arena.create can store a view-bearing value only in the Arena that owns every embedded view",
                tree.nodes[argument].line,
                tree.nodes[argument].column
              );
            }
            allowArenaStoreMove(inout bindings, tree.nodes[argument].offset);
            try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, argument, actual, false,
              inout bindings);
            const argumentRoot = expressionStorageRootName(tree, argument);
            if (argumentRoot.byteLength > 0) {
              markExpressionRootMoved(inout bindings, argumentRoot, tree, argument);
            }
          } else {
            try consumeOwnedExpressionNode(
              module,
              modules,
              moduleIndex,
              tree,
              argument,
              actual,
              false,
              inout bindings
            );
          }
          setExpressionViewOrigin(
            inout bindings,
            tree.nodes[index].offset,
            receiverRoot
          );
          return `view ${actual}`;
        }
        match (genericTypeShape(ownerType)) {
          some(channel) => {
            const endpointKind = standardChannelTypeKind(
              module,
              channel.base
            );
            if (
              channel.arguments.length == 1
              && (
                endpointKind == "Sender"
                || endpointKind == "Receiver"
                || endpointKind == "SyncSender"
                || endpointKind == "SyncReceiver"
                || endpointKind == "OneshotSender"
              )
            ) {
              if (optionalMethodCall) throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `optional call cannot invoke ${endpointKind}.${methodName}; unwrap the endpoint first`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
              const receiverRoot = expressionStorageRootName(
                tree,
                receiverIndex
              );
              if (receiverRoot.byteLength == 0) throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `Channel endpoint method "${methodName}" requires a named handle`,
                tree.nodes[receiverIndex].line,
                tree.nodes[receiverIndex].column
              );
              const payload = view channel.arguments[0];
              const argumentNodes = callArgumentNodes(children);
              let signature = channelCallSignature(
                false,
                "",
                "",
                ""
              );
              let receiverMode = "";
              if (
                methodName == "send"
                && (
                  endpointKind == "Sender"
                  || endpointKind == "SyncSender"
                  || endpointKind == "OneshotSender"
                )
              ) {
                signature = channelCallSignature(
                  endpointKind == "Sender",
                  payload,
                  "void",
                  `ChannelClosed<${payload}>`
                );
                if (argumentNodes.length == 1) {
                  const argument = argumentNodes[0];
                  let visiting = Array<String>();
                  const argumentRoot = expressionStorageRootName(
                    tree,
                    argument
                  );
                  const explicitMove = tree.nodes[argument].kind
                      == ExpressionKind.unaryExpression
                    && tree.nodes[argument].value == "move";
                  if (
                    argumentRoot.byteLength > 0
                    && typeHasCleanup(
                      modules,
                      moduleIndex,
                      payload,
                      visiting
                    )
                    && !explicitMove
                  ) throw resolutionError(
                    ModuleResolveErrorKind.typeMismatch,
                    module.path,
                    "sending an existing message owner requires an explicit move",
                    tree.nodes[argument].line,
                    tree.nodes[argument].column
                  );
                }
              } else if (
                methodName == "receive"
                && (endpointKind == "Receiver" || endpointKind == "SyncReceiver")
              ) {
                signature = channelCallSignature(
                  endpointKind == "Receiver",
                  "",
                  `Option<${payload}>`,
                  ""
                );
              } else if (
                methodName == "close"
                && (endpointKind == "Sender" || endpointKind == "SyncSender")
              ) {
                signature = channelCallSignature(false, "", "void", "");
              } else if (methodName == "sync" && endpointKind == "Sender") {
                signature = channelCallSignature(
                  false,
                  "",
                  `SyncSender<${payload}>`,
                  ""
                );
              } else if (methodName == "sync" && endpointKind == "Receiver") {
                signature = channelCallSignature(
                  false,
                  "",
                  `SyncReceiver<${payload}>`,
                  ""
                );
                receiverMode = "move";
              } else throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `${ownerType} has no method "${methodName}"`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
              const substitutions = Array<NativeValueBinding>();
              const callType = try inferSignatureCallType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                calleeIndex,
                index,
                argumentNodes,
                inout bindings,
                receiverRoot,
                receiverMode,
                `${ownerType}.${methodName}`,
                signature,
                substitutions,
                0,
                0,
                "value",
                inout evidence
              );
              // As in Stage 0: one receive at a time on the unique endpoint.
              if (methodName == "receive" && endpointKind == "Receiver") {
                for (const spawn of tree.nodes) {
                  if (spawn.kind == ExpressionKind.spawnExpression && spawn.children.length == 1
                    && spawn.children[0] == index) throw codedModuleResolutionError(
                    ModuleResolveErrorKind.typeMismatch, "Z0710", module.path,
                    "a unique Receiver.receive operation must be awaited directly in the first channel tier",
                    tree.nodes[index].line, tree.nodes[index].column, 1
                  );
                }
              }
              if (receiverMode == "move") {
                try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, receiverIndex, ownerType,
                  false, inout bindings);
                markExpressionRootMoved(inout bindings, receiverRoot, tree, receiverIndex);
              }
              return callType;
            }
          }
          none => {}
        }
        match (genericTypeShape(ownerType)) {
          some(mutex) => {
            if (mutex.base == "Mutex" && mutex.arguments.length == 1) {
              if (methodName != "withLock") {
                throw resolutionError(
                  ModuleResolveErrorKind.unknownMember,
                  module.path,
                  `Mutex has no method "${methodName}"`,
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
              }
              if (optionalMethodCall) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "optional call cannot invoke Mutex.withLock; unwrap the Mutex first",
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
              }
              const receiverRoot = expressionStorageRootName(
                tree,
                receiverIndex
              );
              if (receiverRoot.byteLength == 0) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "Mutex.withLock requires stable named storage",
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              const argumentNodes = callArgumentNodes(children);
              if (
                argumentNodes.length != 1
                || tree.nodes[argumentNodes[0]].kind
                  != ExpressionKind.closureExpression
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "Mutex.withLock expects one inline closure",
                  node.line,
                  node.column
                );
              }
              return try inferLentValueClosure(module, modules, moduleIndex, arena, tree, argumentNodes[0],
                mutex.arguments[0], "Mutex.withLock", inout bindings, inout evidence);
            }
          }
          none => {}
        }
        const readonlyOwnerType = transparentTypeName(modules, moduleIndex, ownerType);
        const ownerBitsType = numericBitsType(readonlyOwnerType);
        if (methodName == "toBits" && ownerBitsType.byteLength > 0) {
          ownerType = copy readonlyOwnerType;
        }
        if ((methodName == "toBits" && ownerBitsType.byteLength == 0 && (isIntegerTypeName(readonlyOwnerType) || readonlyOwnerType == "boolean"))
          || (methodName == "fromBits" && (isIntegerTypeName(readonlyOwnerType) || readonlyOwnerType == "f32" || readonlyOwnerType == "f64"))) {
          const message = methodName == "toBits" ? "toBits requires a signed integer or floating-point receiver; unsigned integers are already bit representations"
            : "fromBits is a static method on signed integer and floating-point types, not an instance method";
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            message,
            tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column);
        }
        if (ownerType != readonlyOwnerType
          && (collectionHasLength(readonlyOwnerType) || isIntegerTypeName(readonlyOwnerType)
            || isVectorTypeName(readonlyOwnerType))) {
          ownerType = readonlyOwnerType.copyBytes(0, readonlyOwnerType.byteLength);
        }
        if (stringStartsWith(readonlyOwnerType, "readonly ")) {
          const mutableShape = readonlyOwnerType.copyBytes(9, readonlyOwnerType.byteLength);
          if (collectionHasLength(mutableShape)
            && (collectionMethodMutates(mutableShape, methodName) || methodName == "freeze")) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              `readonly collection has no mutating method "${methodName}"`,
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
        }
        match (effectiveCollectionMethodSignature(
          modules,
          moduleIndex,
          ownerType,
          methodName
        )) {
          some(effectiveSignature) => {
            if (methodName == "wrappingShiftLeft") {
              for (const label of tree.nodes[index].labels) {
                if (label.byteLength > 0) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch, module.path,
                  "wrappingShiftLeft does not accept argument labels", node.line, node.column
                );
              }
              if (children.length == 2) {
                try validateWrappingShiftCount(module, tree, children[1], effectiveSignature.returnType);
              }
            }
            let receiverRoot = "";
            let receiverAccess = "";
            if (methodName == "freeze") {
              if (optionalMethodCall) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "optional call cannot consume a collection; use an explicit match",
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
              }
              receiverRoot = expressionStorageRootName(tree, receiverIndex);
              if (receiverRoot.byteLength == 0) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "collection freeze requires named owned storage",
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              receiverAccess = "move";
            } else if (collectionMethodMutates(ownerType, methodName)) {
              if (optionalMethodCall) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `optional call cannot invoke mutating method "${methodName}"; use an explicit match`,
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
              }
              receiverRoot = expressionStorageRootName(tree, receiverIndex);
              if (
                receiverRoot.byteLength == 0
                || !valueBindingIsMutable(bindings, receiverRoot)
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `mutable collection method "${methodName}" requires addressable let storage`,
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              receiverAccess = "inout";
              try requireWritableAssignmentAncestors(
                module, modules, moduleIndex, tree, receiverIndex, evidence, true
              );
            }
            try requireIntrinsicArrayMethodRules(module, modules, moduleIndex, tree, calleeIndex,
              receiverIndex, index, methodName, ownerType, effectiveSignature, bindings);
            const substitutions = Array<NativeValueBinding>();
            const argumentNodes = callArgumentNodes(children);
            if (methodName == "update") {
              return try inferMapUpdateType(module, modules, moduleIndex, arena, tree, index, argumentNodes,
                effectiveSignature, receiverRoot, inout bindings, inout evidence);
            }
            const callType = try inferSignatureCallType(
              module,
              modules,
              moduleIndex,
              arena,
              tree,
              calleeIndex,
              index,
              argumentNodes,
              inout bindings,
              receiverRoot,
              receiverAccess,
              `${ownerType}.${methodName}`,
              effectiveSignature,
              substitutions,
              0,
              0,
              "value",
              inout evidence
            );
            if (receiverAccess == "move") {
              try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, receiverIndex, ownerType,
                false, inout bindings);
              markExpressionRootMoved(inout bindings, receiverRoot, tree, receiverIndex);
            }
            if (ownerType == "String" && methodName == "viewBytes") {
              if (optionalMethodCall) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                "viewBytes needs a text that is there; use match to look inside the Option first",
                tree.nodes[calleeIndex].line, tree.nodes[calleeIndex].column);
              const partOwner = try textPartOwner(module, modules, moduleIndex, tree, receiverIndex, bindings);
              setExpressionViewOrigin(inout bindings, tree.nodes[index].offset, partOwner);
            }
            if (methodName == "pop") {
              match (genericTypeShape(ownerType)) {
                some(array) => {
                  if (array.base == "Array" && array.arguments.length == 1) {
                    let visiting = Array<String>();
                    if (typeContainsStoredView(modules, moduleIndex, array.arguments[0], visiting)) {
                      const owner = valueBindingViewOwner(bindings, receiverRoot);
                      if (owner.byteLength > 0) setExpressionViewOrigin(
                        inout bindings, tree.nodes[index].offset, owner
                      );
                    }
                  }
                }
                none => {}
              }
            }
            if (methodName == "push") {
              match (genericTypeShape(ownerType)) {
                some(array) => {
                  if (array.base == "Array" && array.arguments.length == 1) {
                    let storedViewVisiting = Array<String>();
                    if (typeContainsStoredView(
                      modules,
                      moduleIndex,
                      array.arguments[0],
                      storedViewVisiting
                    )) {
                      if (argumentNodes.length != 1) {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          "Array.push expects one view-bearing value",
                          tree.nodes[index].line,
                          tree.nodes[index].column
                        );
                      }
                      const argument = argumentNodes[0];
                      const elementOwner = storedViewOwnerForExpression(
                        bindings,
                        tree,
                        argument
                      );
                      if (elementOwner.byteLength == 0) {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          "a view-bearing Array element must come directly from one proven Arena",
                          tree.nodes[argument].line,
                          tree.nodes[argument].column
                        );
                      }
                      const arrayOwner = valueBindingViewOwner(
                        bindings,
                        receiverRoot
                      );
                      if (arrayOwner == "__z_native_mixed_view_owner") {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          `view-bearing Array "${receiverRoot}" must establish the same Arena provenance on every continuing path`,
                          tree.nodes[index].line,
                          tree.nodes[index].column
                        );
                      }
                      if (
                        arrayOwner.byteLength > 0
                        && mergeViewOwners(arrayOwner, elementOwner)
                          == "__z_native_mixed_view_owner"
                      ) {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          `Array "${receiverRoot}" already carries provenance from another Arena`,
                          tree.nodes[argument].line,
                          tree.nodes[argument].column
                        );
                      }
                      if (arrayOwner.byteLength == 0) {
                        const controlBinding = regionControlFlowBindingName();
                        const controlFlow = valueBindingType(
                          bindings,
                          controlBinding
                        );
                        if (controlFlow == "loop") {
                          throw resolutionError(
                            ModuleResolveErrorKind.typeMismatch,
                            module.path,
                            `the first push into view-bearing Array "${receiverRoot}" cannot occur in a loop`,
                            tree.nodes[index].line,
                            tree.nodes[index].column
                          );
                        }
                        setValueBindingViewOwner(
                          inout bindings,
                          receiverRoot,
                          elementOwner
                        );
                      } else {
                        const mergedOwner = mergeViewOwners(
                          arrayOwner,
                          elementOwner
                        );
                        if (mergedOwner != arrayOwner) setValueBindingViewOwner(
                          inout bindings,
                          receiverRoot,
                          mergedOwner
                        );
                      }
                      if (
                        tree.nodes[argument].kind
                        == ExpressionKind.identifierExpression
                      ) {
                        const argumentRoot = expressionStorageRootName(
                          tree,
                          argument
                        );
                        markExpressionRootMoved(inout bindings, argumentRoot, tree, argument);
                      } else {
                        try consumeOwnedExpressionNode(
                          module,
                          modules,
                          moduleIndex,
                          tree,
                          argument,
                          array.arguments[0],
                          true,
                          inout bindings
                        );
                      }
                    }
                  }
                }
                none => {}
              }
            }
            match (genericTypeShape(ownerType)) {
              some(map) => {
                if (map.base == "Map" && map.arguments.length == 2) {
                  let storedViewVisiting = Array<String>();
                  const storedViewValue = typeContainsStoredView(
                    modules,
                    moduleIndex,
                    map.arguments[1],
                    storedViewVisiting
                  );
                  if (methodName == "get") {
                    const transparentValue = transparentTypeName(
                      modules,
                      moduleIndex,
                      map.arguments[1]
                    );
                    let returnsOwnedFunction = false;
                    match (nativeFunctionSignature(transparentValue)) {
                      some(_) => returnsOwnedFunction = true;
                      none => {}
                    }
                    if (!returnsOwnedFunction) {
                      const storageRoot = expressionStorageRootName(
                        tree,
                        receiverIndex
                      );
                      if (storageRoot.byteLength > 0) setExpressionViewOrigin(
                        inout bindings,
                        tree.nodes[index].offset,
                        storageRoot
                      );
                    }
                  }
                  if (storedViewValue && methodName == "set") {
                    if (argumentNodes.length != 2) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        "Map.set expects a key and one view-bearing value",
                        tree.nodes[index].line,
                        tree.nodes[index].column
                      );
                    }
                    const argument = argumentNodes[1];
                    const valueOwner = storedViewOwnerForExpression(
                      bindings,
                      tree,
                      argument
                    );
                    if (
                      valueOwner.byteLength == 0
                      || valueOwner == "__z_native_mixed_view_owner"
                    ) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        "a view-bearing Map value must come directly from one proven Arena",
                        tree.nodes[argument].line,
                        tree.nodes[argument].column
                      );
                    }
                    const mapOwner = valueBindingViewOwner(
                      bindings,
                      receiverRoot
                    );
                    if (mapOwner == "__z_native_mixed_view_owner") {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        `view-bearing Map "${receiverRoot}" must establish the same Arena provenance on every continuing path`,
                        tree.nodes[index].line,
                        tree.nodes[index].column
                      );
                    }
                    if (
                      mapOwner.byteLength > 0
                      && mergeViewOwners(mapOwner, valueOwner)
                        == "__z_native_mixed_view_owner"
                    ) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        `Map "${receiverRoot}" already carries provenance from another Arena`,
                        tree.nodes[argument].line,
                        tree.nodes[argument].column
                      );
                    }
                    if (mapOwner.byteLength == 0) {
                      const controlBinding = regionControlFlowBindingName();
                      const controlFlow = valueBindingType(
                        bindings,
                        controlBinding
                      );
                      if (controlFlow == "loop") {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          `the first set into view-bearing Map "${receiverRoot}" cannot occur in a loop`,
                          tree.nodes[index].line,
                          tree.nodes[index].column
                        );
                      }
                      setValueBindingViewOwner(
                        inout bindings,
                        receiverRoot,
                        valueOwner
                      );
                    }
                    const argumentRoot = expressionStorageRootName(
                      tree,
                      argument
                    );
                    if (argumentRoot.byteLength > 0) {
                      markExpressionRootMoved(inout bindings, argumentRoot, tree, argument);
                    } else {
                      try consumeOwnedExpressionNode(
                        module,
                        modules,
                        moduleIndex,
                        tree,
                        argument,
                        map.arguments[1],
                        true,
                        inout bindings
                      );
                    }
                  }
                  if (storedViewValue && methodName == "remove") {
                    const mapOwner = valueBindingViewOwner(
                      bindings,
                      receiverRoot
                    );
                    if (mapOwner.byteLength > 0) setExpressionViewOrigin(
                      inout bindings,
                      tree.nodes[index].offset,
                      mapOwner
                    );
                  }
                }
              }
              none => {}
            }
            match (genericTypeShape(ownerType)) {
              some(set) => {
                if (set.base == "Set" && set.arguments.length == 1) {
                  let storedViewVisiting = Array<String>();
                  const storedViewElement = typeContainsStoredView(
                    modules,
                    moduleIndex,
                    set.arguments[0],
                    storedViewVisiting
                  );
                  if (storedViewElement && methodName == "add") {
                    if (argumentNodes.length != 1) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        "Set.add expects one view-bearing element",
                        tree.nodes[index].line,
                        tree.nodes[index].column
                      );
                    }
                    const argument = argumentNodes[0];
                    const elementOwner = storedViewOwnerForExpression(
                      bindings,
                      tree,
                      argument
                    );
                    if (
                      elementOwner.byteLength == 0
                      || elementOwner == "__z_native_mixed_view_owner"
                    ) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        "a view-bearing Set element must come directly from one proven Arena",
                        tree.nodes[argument].line,
                        tree.nodes[argument].column
                      );
                    }
                    const setOwner = valueBindingViewOwner(
                      bindings,
                      receiverRoot
                    );
                    if (setOwner == "__z_native_mixed_view_owner") {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        `view-bearing Set "${receiverRoot}" must establish the same Arena provenance on every continuing path`,
                        tree.nodes[index].line,
                        tree.nodes[index].column
                      );
                    }
                    if (
                      setOwner.byteLength > 0
                      && mergeViewOwners(setOwner, elementOwner)
                        == "__z_native_mixed_view_owner"
                    ) {
                      throw resolutionError(
                        ModuleResolveErrorKind.typeMismatch,
                        module.path,
                        `Set "${receiverRoot}" already carries provenance from another Arena`,
                        tree.nodes[argument].line,
                        tree.nodes[argument].column
                      );
                    }
                    if (setOwner.byteLength == 0) {
                      const controlBinding = regionControlFlowBindingName();
                      const controlFlow = valueBindingType(
                        bindings,
                        controlBinding
                      );
                      if (controlFlow == "loop") {
                        throw resolutionError(
                          ModuleResolveErrorKind.typeMismatch,
                          module.path,
                          `the first add into view-bearing Set "${receiverRoot}" cannot occur in a loop`,
                          tree.nodes[index].line,
                          tree.nodes[index].column
                        );
                      }
                      setValueBindingViewOwner(
                        inout bindings,
                        receiverRoot,
                        elementOwner
                      );
                    }
                    const argumentRoot = expressionStorageRootName(
                      tree,
                      argument
                    );
                    if (argumentRoot.byteLength > 0) {
                      markExpressionRootMoved(inout bindings, argumentRoot, tree, argument);
                    } else {
                      try consumeOwnedExpressionNode(
                        module,
                        modules,
                        moduleIndex,
                        tree,
                        argument,
                        set.arguments[0],
                        true,
                        inout bindings
                      );
                    }
                  }
                  if (storedViewElement && methodName == "remove") {
                    const setOwner = valueBindingViewOwner(
                      bindings,
                      receiverRoot
                    );
                    if (setOwner.byteLength > 0) setExpressionViewOrigin(
                      inout bindings,
                      tree.nodes[index].offset,
                      setOwner
                    );
                  }
                }
              }
              none => {}
            }
            if (optionalMethodCall) {
              return try optionalCallType(
                module,
                tree,
                calleeIndex,
                index,
                callType,
                inout evidence
              );
            }
            return callType;
          }
          none => {}
        }
        // Intrinsic Arrays have a closed method surface. Do not let an unknown
        // member fall through to ordinary callable-field or native C emission.
        let arrayOwnerType = readonlyOwnerType.copyBytes(0, readonlyOwnerType.byteLength);
        if (stringStartsWith(arrayOwnerType, "readonly ")) {
          arrayOwnerType = arrayOwnerType.copyBytes(9, arrayOwnerType.byteLength);
        }
        const sourceArrayType = sourceCollectionTypeName(arrayOwnerType);
        match (genericTypeShape(sourceArrayType)) {
          some(array) => {
            if (array.base == "Array" && array.arguments.length == 1) throw resolutionError(
              ModuleResolveErrorKind.unknownMember,
              module.path,
              `Array has no method "${methodName}"`,
              tree.nodes[calleeIndex].line,
              tree.nodes[calleeIndex].column
            );
          }
          none => {}
        }
        if (!staticMethod) {
          match (aggregateFieldShape(
            modules,
            moduleIndex,
            ownerType,
            methodName
          )) {
            some(field) => {
              try requireVisibleField(
                module,
                modules,
                moduleIndex,
                tree,
                calleeIndex,
                bindings,
                field
              );
              const callableFieldType = transparentTypeName(
                modules,
                moduleIndex,
                field.typeName
              );
              match (nativeFunctionSignature(callableFieldType)) {
                some(signature) => {
                  // A function value may own an environment, so its owner
                  // needs cleanup, and unbound it has nothing to destroy it.
                  const fieldOwnerRoot = expressionStorageRootName(tree, receiverIndex);
                  if (
                    fieldOwnerRoot.byteLength == 0
                    && !receiverIsView
                    && !optionalMethodCall
                    && !typeIsNativeObjCReference(modules, moduleIndex, ownerType)
                  ) {
                    throw resolutionError(
                      ModuleResolveErrorKind.typeMismatch,
                      module.path,
                      "a cleanup-bearing temporary must be bound before calling one of its function fields",
                      tree.nodes[receiverIndex].line,
                      tree.nodes[receiverIndex].column
                    );
                  }
                  recordExpressionResolution(modules, moduleIndex, tree, calleeIndex, callableFieldType, inout evidence);
                  const substitutions = Array<NativeValueBinding>();
                  const argumentNodes = callArgumentNodes(children);
                  const callType = try inferSignatureCallType(
                    module,
                    modules,
                    moduleIndex,
                    arena,
                    tree,
                    calleeIndex,
                    index,
                    argumentNodes,
                    inout bindings,
                    "",
                    "",
                    `${ownerType}.${methodName}`,
                    signature,
                    substitutions,
                    field.ownerModuleIndex,
                    field.ownerSymbolIndex,
                    "value",
                    inout evidence
                  );
                  try requireStoredBorrowedArguments(module, modules, moduleIndex, tree, argumentNodes, signature,
                    field.name, evidence);
                  if (optionalMethodCall) {
                    return try optionalCallType(
                      module,
                      tree,
                      calleeIndex,
                      index,
                      callType,
                      inout evidence
                    );
                  }
                  return callType;
                }
                none => {}
              }
            }
            none => {}
          }
        }
        const optionalSuper = tree.nodes[receiverIndex].kind == ExpressionKind.identifierExpression
          && tree.nodes[receiverIndex].value == "super"
          && valueBindingType(bindings, "__z_optional_objc_super_offset") == `${tree.nodes[index].offset}`
          && optionalSuperclassWrapper(module, tree, index) < tree.nodes.length;
        let selectedMethod = optionalSuper
          ? methodCallShapeWithOptional(modules, moduleIndex, ownerType, methodName, staticMethod, children.length - 1, tree.nodes[index].labels, true)
          : callableMethodCallShape(
          modules,
          moduleIndex,
          bindings,
          ownerType,
          methodName,
          staticMethod,
          children.length - 1,
          tree.nodes[index].labels
        );
        const overloadedMethods = overloadedMethodShapes(modules, moduleIndex, ownerType, methodName, staticMethod);
        if (overloadedMethods.length > 0) {
          const chosen = try selectMethodOverload(module, modules, moduleIndex, arena, tree, calleeIndex, index,
            bindings, overloadedMethods);
          if (bindingsInGenericBody(bindings)) {
            evidence.genericOverloadChoices.set(tree.nodes[index].offset, overloadedMethods[chosen].methodIndex);
          }
          selectedMethod = Option.some(copy overloadedMethods[chosen]);
        }
        match (selectedMethod) {
          some(method) => {
            const selector = view method.objectiveCSelector;
            if (nativeInitializerSelector(selector)
              || selector == "alloc" || selector == "allocWithZone:" || selector == "new"
              || selector == "dealloc" || selector == "retain" || selector == "release"
              || selector == "autorelease" || selector == "retainCount") {
              const subclassBase = nativeObjCSubclassBase(modules, moduleIndex, ownerType);
              if (subclassBase.byteLength > 0) {
                throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
                  "native subclass lifecycle operations must use `new` and the checked constructor, not an inherited lifecycle method",
                  tree.nodes[index].line, tree.nodes[index].column, 1);
              }
            }
            try requireVisibleMethod(module, modules, moduleIndex, tree, calleeIndex, bindings, method);
            if (
              !method.staticMethod
              && method.ownerTypeParameters.length != method.ownerTypeArguments.length
            ) return "";
            // A trait value dispatches through one entry per requirement, so a
            // requirement with its own type parameters has no entry to call.
            const traitValueReceiver = !method.staticMethod
              && typeIsZTrait(modules, moduleIndex, ownerType);
            // Its implementors' methods run in their general frames, which
            // the trait value's vtable starts.
            if (traitValueReceiver && method.signature.asynchronous) {
              const dispatch = `${method.ownerModuleIndex}:${method.ownerSymbolIndex}:${method.name}`;
              let recorded = false;
              for (const existing of evidence.traitAsyncDispatches) {
                if (existing == dispatch) recorded = true;
              }
              if (!recorded) evidence.traitAsyncDispatches.push(dispatch);
            }
            if (traitValueReceiver && method.signature.typeParameters.length > 0) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `generic method "${method.name}" cannot be called on a ${sourceTypeDisplayName(modules, moduleIndex, ownerType)} trait value; call it on a concrete type or a generic T: ${sourceTypeDisplayName(modules, moduleIndex, ownerType)}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            if (
              optionalMethodCall
              && (
                method.receiverMode == "inout"
                || method.receiverMode == "move"
              )
            ) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `optional call cannot invoke ${method.receiverMode} receiver method "${method.name}"; use an explicit match`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            let receiverRoot = "";
            let receiverAccess = "";
            if (!method.staticMethod && method.receiverMode == "inout") {
              receiverRoot = expressionStorageRootName(tree, receiverIndex);
              try requireCxxMutableReceiver(module, tree, receiverIndex, bindings, receiverRoot, method);
              if (receiverRoot.byteLength == 0) {
                let storageDescription = "addressable let storage";
                if (
                  modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex].kind
                  == ModuleSymbolKind.classSymbol
                ) storageDescription = "an addressable class reference";
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `mutable method "${method.name}" requires ${storageDescription}`,
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              const ownerKind = modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex].kind;
              const capturedClassMutationName = closureCaptureClassMutationBindingName(
                receiverRoot
              );
              const capturedClassMutation = valueBindingType(
                bindings,
                capturedClassMutationName
              );
              if (
                (
                  (ownerKind == ModuleSymbolKind.structSymbol || traitValueReceiver)
                  && !valueBindingIsMutable(bindings, receiverRoot)
                )
                || (
                  ownerKind == ModuleSymbolKind.classSymbol
                  && valueBindingIsBorrowed(bindings, receiverRoot)
                  && !valueBindingIsMutable(bindings, receiverRoot)
                  && capturedClassMutation != "true"
                )
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `mutable method "${method.name}" cannot be called through immutable binding "${receiverRoot}"`,
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              receiverAccess = "inout";
            } else if (!method.staticMethod && method.receiverMode == "move") {
              receiverRoot = expressionStorageRootName(tree, receiverIndex);
              if (
                receiverRoot == "this"
                && valueBindingIsBorrowed(bindings, receiverRoot)
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "cannot move the borrowed method receiver `this`; declare `move this`",
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
              }
              receiverAccess = "move";
            }
            // A borrowed receiver has to outlive the call, and an unbound
            // value that needs cleanup has no owner to keep or destroy it.
            let temporaryReceiverVisiting = Array<String>();
            const temporaryReceiverRoot = expressionStorageRootName(tree, receiverIndex);
            if (
              !method.staticMethod
              && method.receiverMode != "move"
              && method.cppNativeName.byteLength == 0
              && !receiverIsView
              && !optionalMethodCall
              && temporaryReceiverRoot.byteLength == 0
              && !typeIsNativeObjCReference(modules, moduleIndex, ownerType)
              && typeHasCleanup(modules, moduleIndex, ownerType, temporaryReceiverVisiting)
            ) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "a cleanup-bearing temporary must be bound before borrowing it for a method call",
                tree.nodes[receiverIndex].line,
                tree.nodes[receiverIndex].column
              );
            }
            const substitutions = methodOwnerSubstitutions(method);
            const requiredAffinity = methodExecutorAffinity(modules, method);
            try requireMainExecutor(
              module,
              tree,
              index,
              bindings,
              requiredAffinity,
              `method "${method.ownerName}.${method.name}"`,
              true,
              inout evidence
            );
            let callableSignature = methodCallableSignature(method);
            if (method.overloadMember.byteLength > 0) {
              callableSignature.overloadMember = `${method.ownerName}.${method.overloadMember}`;
            }
            const argumentNodes = callArgumentNodes(children);
            // A block parameter the header declares `_Nullable` takes the
            // literal `null`. A function type has no null, so that argument
            // is checked as a nullable object, and lowering passes `nil`.
            if (callableSignature.parameterTypes.length == method.objectiveCParameterNativeTypes.length) {
              let blockParameter: usize = 0;
              while (blockParameter < argumentNodes.length
                && blockParameter < callableSignature.parameterTypes.length) {
                if (
                  tree.nodes[argumentNodes[blockParameter]].kind == ExpressionKind.nullExpression
                  && nativeTypeIsNullableObjCBlock(method.objectiveCParameterNativeTypes[blockParameter])
                ) callableSignature.parameterTypes[blockParameter] = `${nativeObjCObjectTypeName} | null`;
                // A pointer the method fills an object through takes it too,
                // and then the method has nowhere to write.
                if (
                  tree.nodes[argumentNodes[blockParameter]].kind == ExpressionKind.nullExpression
                  && callableSignature.parameterModes[blockParameter] == "out"
                  && nativePointerMayBeNull(method.objectiveCParameterNativeTypes[blockParameter])
                ) callableSignature.parameterModes[blockParameter] = "value";
                blockParameter = blockParameter + 1;
              }
            }
            let callKind = staticMethod ? "staticMethod" : "method";
            const nativeBase = valueBindingType(bindings, "__z_native_objc_subclass_base");
            if (nativeBase.byteLength > 0 && method.objectiveCSelector.byteLength == 0) {
              const constructingNative = valueBindingType(bindings, "__z_native_objc_initializer_offset");
              if (constructingNative.byteLength > 0) {
                const helperBase = nativeObjCSubclassBase(modules, moduleIndex, ownerType);
                if (helperBase.byteLength > 0) {
                  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
                    "Z-only native-subclass methods require a Ready receiver; keep constructor and deinit field work inline",
                    tree.nodes[index].line, tree.nodes[index].column, 1);
                }
              }
            }
            if (!staticMethod && nativeBase.byteLength > 0
              && tree.nodes[receiverIndex].kind == ExpressionKind.identifierExpression
              && tree.nodes[receiverIndex].value == "super") {
              const initializerOffset = valueBindingType(bindings, "__z_native_objc_initializer_offset");
              callKind = initializerOffset == `${tree.nodes[index].offset}`
                ? "objcSuperInitializer" : "objcSuper";
            }
            if (nativeBase.byteLength > 0 && method.objectiveCSelector.byteLength > 0) {
              try requireNativeReferenceAvailability(module, modules, moduleIndex, ownerType, tree.nodes[index].line, tree.nodes[index].column);
              try requireNativeAvailability(module, method.objectiveCAvailability, method.objectiveCSelector, tree.nodes[index].line, tree.nodes[index].column);
              if ((method.objectiveCConsumesSelf && callKind != "objcSuperInitializer")
                || method.objectiveCConsumedParameters.length > 0) {
                throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
                  "consuming Objective-C calls inside native subclass bodies require a later ownership tier",
                  tree.nodes[index].line, tree.nodes[index].column, 1);
              }
              if (method.objectiveCVariadic || method.signature.asynchronous) {
                throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
                  "native subclass bodies require synchronous, non-variadic Objective-C calls",
                  tree.nodes[index].line, tree.nodes[index].column, 1);
              }
            }
            try prepareObjCSelectorReferences(module, modules, moduleIndex, tree, argumentNodes, method, bindings, inout evidence);
            if (method.objectiveCSelector.byteLength > 0) {
              // Match the imported block contract: caller/default blocks
              // inherit this call's executor; thread.any in the contextual
              // function signature still clears it. Key evidence by the
              // inline closure so it cannot grant affinity to nested values.
              const callerExecutor = currentExecutorContext(bindings);
              const callbackExecutor = callerExecutor.byteLength > 0 ? callerExecutor : "unknown";
              let blockArgument: usize = 0;
              for (const argumentNode of argumentNodes) {
                if (tree.nodes[argumentNode].kind == ExpressionKind.closureExpression) {
                  addValueBinding(inout bindings,
                    `__z_native_objc_callback_executor_${tree.nodes[argumentNode].offset}`,
                    callbackExecutor);
                  if (blockArgument < method.objectiveCBlockThreads.length) {
                    addValueBinding(inout bindings,
                      `__z_native_objc_block_threads_${tree.nodes[argumentNode].offset}`,
                      method.objectiveCBlockThreads[blockArgument]);
                  }
                }
                blockArgument = blockArgument + 1;
              }
            }
            // The call starts where its receiver does, and sets what its own
            // result looks into at that place.
            const receiverViewOwner = expressionViewOrigin(bindings, tree.nodes[receiverIndex].offset);
            const callType = try inferSignatureCallType(
              module,
              modules,
              moduleIndex,
              arena,
              tree,
              calleeIndex,
              index,
              argumentNodes,
              inout bindings,
              receiverRoot,
              receiverAccess,
              `${method.ownerName}.${method.name}`,
              callableSignature,
              substitutions,
              method.ownerModuleIndex,
              method.ownerSymbolIndex,
              callKind,
              inout evidence
            );
            try validateObjCSelectorTargets(module, modules, moduleIndex, tree, argumentNodes, method, bindings, evidence);
            try requireResolvedObjCAdapterProtocols(
              module,
              modules,
              moduleIndex,
              tree,
              argumentNodes,
              method,
              evidence
            );
            if (method.cppNativeName.byteLength > 0) {
              recordCxxMethodCall(tree, index, method, inout evidence);
            }
            if (followsComRules(method.signature.comCall)) {
              const header = view modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex].foreignHeader;
              const receiverType = heldHandleType(modules, moduleIndex, ownerType);
              recordComMethodCall(tree, index, receiverType, header, inout evidence);
            }
            if (method.objectiveCSelector.byteLength > 0) {
              recordResolvedObjCCallFacts(
                modules,
                tree,
                index,
                method,
                inout evidence
              );
              if (callKind == "objcSuper") {
                let resolutionIndex: usize = 0;
                while (resolutionIndex < evidence.callResolutions.length) {
                  if (evidence.callResolutions[resolutionIndex].offset == tree.nodes[index].offset) {
                    evidence.callResolutions[resolutionIndex].objectiveCOptionalSuper = optionalSuper;
                    const handoff = try checkedNativeSuperclassHandoff(module, modules, moduleIndex,
                      arena, tree, index, bindings, evidence.callResolutions[resolutionIndex]);
                    evidence.callResolutions[resolutionIndex].objectiveCReceiverHandoff = handoff.eligible;
                    evidence.callResolutions[resolutionIndex].objectiveCHandoffParameterObjects = copy handoff.parameterObjects;
                  }
                  resolutionIndex = resolutionIndex + 1;
                }
              }
            }
            if (
              !method.staticMethod
              && typeIsRetainedParameterViewAggregate(
                modules,
                moduleIndex,
                callType
              )
            ) {
              const borrowedReceiver = expressionStorageRootName(
                tree,
                receiverIndex
              );
              if (borrowedReceiver.byteLength == 0) throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `retained view result from ${method.ownerName}.${method.name} requires a named owner binding`,
                tree.nodes[receiverIndex].line,
                tree.nodes[receiverIndex].column
              );
              let resultOwner = valueBindingViewOwner(
                bindings,
                borrowedReceiver
              );
              if (resultOwner.byteLength == 0) {
                resultOwner = borrowedReceiver.copyBytes(
                  0,
                  borrowedReceiver.byteLength
                );
              }
              if (callableSignature.viewParameters.length > 0) {
                // It may keep what the call was lent instead.
                const lentOwner = expressionViewOrigin(bindings, tree.nodes[index].offset);
                if (lentOwner.byteLength > 0 && !viewOwnerIsOwnerless(lentOwner)) {
                  resultOwner = appendIndependentViewOwner(resultOwner, lentOwner);
                }
              }
              setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                resultOwner
              );
            }
            // A `view T` or `Option<view T>` that a struct method returns
            // points into its receiver: tie it to the receiver's owner.
            if (
              !method.staticMethod
              && typeIsDirectViewResult(callType)
              && modules[method.ownerModuleIndex].symbols[method.ownerSymbolIndex].kind
                == ModuleSymbolKind.structSymbol
            ) {
              let resultOwner = copy receiverViewOwner;
              if (resultOwner.byteLength == 0) {
                const viewedReceiver = expressionStorageRootName(tree, receiverIndex);
                // `?.` names its own missing owner (requireOptionalCallViewOwner).
                if (viewedReceiver.byteLength == 0 && !optionalMethodCall) throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  "a view-returning method requires a named owner binding",
                  tree.nodes[receiverIndex].line,
                  tree.nodes[receiverIndex].column
                );
                resultOwner = valueBindingViewOwner(bindings, viewedReceiver);
                if (resultOwner.byteLength == 0) resultOwner = copy viewedReceiver;
              }
              if (callableSignature.viewParameters.length > 0) {
                // It may look into what the call was lent instead.
                const lentOwner = expressionViewOrigin(bindings, tree.nodes[index].offset);
                if (!viewOwnerIsOwnerless(lentOwner)) resultOwner = appendIndependentViewOwner(resultOwner, lentOwner);
              }
              if (resultOwner.byteLength > 0) setExpressionViewOrigin(
                inout bindings,
                tree.nodes[index].offset,
                resultOwner
              );
            }
            // A consuming receiver is an owned use like any other: it cannot
            // come out of a field, an element, or a borrowed binding.
            if (receiverAccess == "move") {
              try consumeOwnedExpressionNode(module, modules, moduleIndex, tree, receiverIndex, ownerType,
                false, inout bindings);
            }
            if (receiverAccess == "move" && receiverRoot.byteLength > 0) {
              markExpressionRootMoved(inout bindings, receiverRoot, tree, receiverIndex);
            }
            if (optionalMethodCall) {
              return try optionalCallType(
                module,
                tree,
                calleeIndex,
                index,
                callType,
                inout evidence
              );
            }
            return callType;
          }
          none => {
            if (!staticMethod) {
              const cxxCallType = try inferCxxOverloadedMethodCall(
                module, modules, moduleIndex, arena, tree, calleeIndex, index,
                receiverIndex, inout bindings, ownerType, methodName, inout evidence
              );
              if (cxxCallType.byteLength > 0) return cxxCallType;
            }
            const receiverClass = boundObjectiveCClass(modules, moduleIndex, bindings, ownerType);
            if (receiverClass != ownerType) {
              throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `type ${receiverClass} has no method ${methodName}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            if (isActiveTypeParameter(bindings, ownerType)) {
              throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `member "${methodName}" is not provided by the trait constraints on ${ownerType}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            if (hasKnownAggregate(modules, moduleIndex, ownerType)
              || typeIsZTrait(modules, moduleIndex, ownerType)) {
              let methodKind = "";
              if (staticMethod) methodKind = "static ";
              const leftOut = leftOutMethodReason(modules, moduleIndex, ownerType, methodName);
              if (leftOut.byteLength > 0) {
                let missing = resolutionError(
                  ModuleResolveErrorKind.unknownMember,
                  module.path,
                  `type ${ownerType} has no method ${methodName}: Z leaves it out, as ${leftOut}`,
                  tree.nodes[calleeIndex].line,
                  tree.nodes[calleeIndex].column
                );
                if (stringStartsWith(leftOut, "its argument \"")) {
                  missing.help = "a line for the method in the header's `.zd` can say that an argument is an output, or is always null";
                }
                throw missing;
              }
              throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `type ${ownerType} has no ${methodKind}method ${methodName}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            // String has a closed method surface, as Array does.
            if (!staticMethod && arrayOwnerType == "String") {
              throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `String has no method "${methodName}"`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
            if (!staticMethod && membersAreKnown(module, modules, moduleIndex, bindings, ownerType)) {
              const shownType = shownTypeName(ownerType);
              throw resolutionError(
                ModuleResolveErrorKind.unknownMember,
                module.path,
                `type ${shownType} has no method ${methodName}`,
                tree.nodes[calleeIndex].line,
                tree.nodes[calleeIndex].column
              );
            }
          }
        }
      }
      if (ownerType.byteLength == 0) try requireBuiltinStaticMember(module, modules, moduleIndex, tree, calleeIndex, "method");
    }
    try inferUnclassifiedCallArguments(
      module,
      modules,
      moduleIndex,
      arena,
      tree,
      children,
      inout bindings,
      inout evidence
    );
    return "";
  }
  return "";
}

function inferExpressionTypeExpected(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in expression: ExpressionSyntax,
  in expectedType: String,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  return match (in expression.tree) {
    some(tree) => {
      const root = tree.root;
      let expressionBindings = copyValueBindings(bindings);
      if (expectedType.byteLength > 0) {
        const bindingName = contextualExpectedBindingName(tree.nodes[root].offset);
        addValueBinding(inout expressionBindings, bindingName, expectedType);
      }
      const inferred = try inferExpressionNodeType(
        module,
        modules,
        moduleIndex,
        arena,
        tree,
        root,
        inout expressionBindings,
        inout evidence
      );
      try requireSettledExpressionType(module, tree, root, inferred);
      recordExpressionResolution(
        modules,
        moduleIndex,
        tree,
        root,
        inferred,
        inout evidence
      );
      const viewOwner = expressionViewOrigin(
        expressionBindings,
        tree.nodes[root].offset
      );
      copyBindingFlowStates(inout bindings, expressionBindings);
      if (nativeObjectiveCStringConversionCopiesSource(
        modules, moduleIndex, expectedType, inferred
      )) markObjectiveCStringCopy(inout bindings, tree.nodes[root].offset);
      if (viewOwner.byteLength > 0) {
        setExpressionViewOrigin(
          inout bindings,
          tree.nodes[root].offset,
          viewOwner
        );
      }
      select inferred;
    }
    none => "";
  };
}

function inferExpressionType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in expression: ExpressionSyntax,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  return try inferExpressionTypeExpected(
    module,
    modules,
    moduleIndex,
    arena,
    expression,
    "",
    inout bindings,
    inout evidence
  );
}

function offsetIsUnresolved(in report: ErrorReport, offset: usize): boolean {
  for (const unresolved of report.unresolved) {
    if (unresolved == offset) return true;
  }
  return false;
}

function syntaxUsesBinding(in arena: StatementArena, in syntax: Option<ExpressionSyntax>, in name: String): boolean {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        return expressionUsesBinding(arena, tree, root, name);
      }
      none => {}
    }
    none => {}
  }
  return false;
}

// Whether an error in the statement at `index`, or only in its header, follows
// from one already reported: a name in it did not resolve, or it uses a local
// whose own statement failed.
function statementErrorIsKnown(
  in arena: StatementArena,
  index: usize,
  header: boolean,
  in bindings: Array<NativeValueBinding>,
  in report: ErrorReport
): boolean {
  if (offsetIsUnresolved(report, arena.nodes[index].offset)) return true;
  for (const binding of bindings) {
    if (!binding.failed) continue;
    if (header) {
      if (syntaxUsesBinding(arena, arena.nodes[index].expression, binding.name)) return true;
    } else if (statementUsesBinding(arena, index, binding.name)) return true;
  }
  return false;
}

// Records an error, or throws it when the check stops at its first. One that
// is known, or that comes after another inside what failed, counted from
// `firstFailure`, follows from an error already reported and is not itself.
function reportError(
  error: ModuleResolveError,
  known: boolean,
  firstFailure: usize,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (!known && evidence.report.failures == firstFailure) {
    if (!evidence.report.collects) throw error;
    evidence.report.errors.push(error);
  }
  evidence.report.failures = evidence.report.failures + 1;
}

// As reportError, for a declaration's check: an error that leaves it is its
// own, not one of its statements'.
function reportOutcome(
  outcome: Result<void, ModuleResolveError>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  match (outcome) {
    success => {}
    failure(error) => {
      const failures = evidence.report.failures;
      try reportError(error, false, failures, inout evidence);
    }
  }
}

function markFailed(first: usize, inout bindings: Array<NativeValueBinding>): void {
  let position = first;
  while (position < bindings.length) {
    bindings[position].failed = true;
    position = position + 1;
  }
}

// The names the statement at `index` declares, their types unknown.
function declareFailedNames(in arena: StatementArena, index: usize, inout bindings: Array<NativeValueBinding>): void {
  const first = bindings.length;
  if (arena.nodes[index].name.byteLength > 0) {
    addMutableValueBinding(inout bindings, arena.nodes[index].name, "");
  }
  for (const binding of arena.nodes[index].objectBindings) {
    addMutableValueBinding(inout bindings, binding.bindingName, "");
  }
  for (const binding of arena.nodes[index].arrayBindings) {
    if (binding.bindingName.byteLength > 0) addMutableValueBinding(inout bindings, binding.bindingName, "");
  }
  markFailed(first, inout bindings);
}

// Takes each earlier local the statement at `index` uses as set and not moved,
// since how far its check got is not known. Nor is what one that stores views
// now borrows from, so an error in what uses it follows from this one.
function recoverFlow(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  declared: usize,
  inout bindings: Array<NativeValueBinding>
): void {
  let position: usize = 0;
  while (position < declared) {
    if (
      (bindings[position].initialization != NativeInitializationState.initialized
        || bindings[position].ownership != NativeOwnershipState.available)
      && statementUsesBinding(arena, index, bindings[position].name)
    ) {
      bindings[position].initialization = NativeInitializationState.initialized;
      bindings[position].ownership = NativeOwnershipState.available;
    }
    const visiting = Array<String>();
    if (
      typeContainsStoredView(modules, moduleIndex, bindings[position].typeName, visiting)
      && statementUsesBinding(arena, index, bindings[position].name)
    ) bindings[position].failed = true;
    position = position + 1;
  }
}

// The type the declaration at `index` writes, empty when it writes none or one
// that did not resolve.
function writtenType(in arena: StatementArena, index: usize, in report: ErrorReport): String {
  match (in arena.nodes[index].typeAnnotation) {
    some(type) => return offsetIsUnresolved(report, type.offset) ? "" : copy type.name;
    none => return "";
  }
}

// Leaves the bindings as the failed statement at `index` was meant to: what it
// declares is declared, a local with a written type keeping it.
function recoverBindings(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  declared: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void {
  while (bindings.length > declared) { const dropped = bindings.pop(); }
  recoverFlow(modules, moduleIndex, arena, index, declared, inout bindings);
  const kind = arena.nodes[index].kind;
  if (kind != StatementKind.variableStatement && kind != StatementKind.destructureStatement) return;
  const typeName = writtenType(arena, index, evidence.report);
  if (typeName.byteLength == 0) {
    declareFailedNames(arena, index, inout bindings);
    return;
  }
  const name = copy arena.nodes[index].name;
  const mutableBinding = arena.nodes[index].mutableBinding;
  addMutableValueBinding(inout bindings, name, typeName);
  bindings[bindings.length - 1].mutableBinding = mutableBinding;
  recordBindingResolution(modules, moduleIndex, arena.nodes[index].nameOffset, arena.nodes[index].nameLine,
    arena.nodes[index].nameColumn, name, mutableBinding, typeName, inout evidence);
}

// The views whose last use is in what a call is given by value. The call has
// that before it changes anything.
function viewsReadByArguments(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  statement: usize,
  in tree: ExpressionTree,
  callIndex: usize,
  in argumentNodes: Array<usize>,
  in signature: ModuleFunctionSignature,
  in bindings: Array<NativeValueBinding>
): Array<usize> {
  let read = Array<usize>();
  let index: usize = 0;
  while (index < bindings.length) {
    const binding = index;
    index = index + 1;
    if (!viewEndsHere(bindings, binding)
      || !valueOfStatement(arena, statement, tree, bindings[binding].name)) continue;
    const root = tree.root;
    if (usesBindingBeside(arena, tree, root, callIndex, bindings[binding].name)) continue;
    let used: usize = 0;
    let done = true;
    let position: usize = 0;
    while (position < argumentNodes.length) {
      const argument = argumentNodes[position];
      if (expressionUsesBinding(arena, tree, argument, bindings[binding].name)) {
        used = used + 1;
        if (position >= signature.parameterTypes.length || position >= signature.parameterModes.length
          || signature.parameterModes[position] != "value"
          || closureUsesBinding(arena, tree, argument, bindings[binding].name)
          || mayPointElsewhere(modules, moduleIndex, signature.parameterTypes[position])) done = false;
      }
      position = position + 1;
    }
    const callee = tree.nodes[callIndex].children[0];
    if (done && used > 0 && !expressionUsesBinding(arena, tree, callee, bindings[binding].name)) read.push(binding);
  }
  return read;
}

// Whether a tree is all that a statement does, except for where an assignment
// stores it, which must not use the binding.
function valueOfStatement(in arena: StatementArena, statement: usize, in tree: ExpressionTree, in name: String): boolean {
  if (statement == 0 || statement > arena.nodes.length) return false;
  const node = view arena.nodes[statement - 1];
  const offset = tree.nodes[tree.root].offset;
  if (node.kind == StatementKind.assignmentStatement) {
    return !syntaxIsAt(node.expression, offset) && syntaxIsAt(node.secondExpression, offset)
      && !syntaxUsesBinding(arena, node.expression, name);
  }
  return (node.kind == StatementKind.expressionStatement || node.kind == StatementKind.variableStatement
    || node.kind == StatementKind.returnStatement) && syntaxIsAt(node.expression, offset);
}

function syntaxIsAt(in syntax: Option<ExpressionSyntax>, offset: usize): boolean {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => return tree.nodes[tree.root].offset == offset;
      none => return false;
    }
    none => return false;
  }
}

// What follows a branch that leaves is not reached from it, so its uses don't
// keep a view live in it. Gives whether the branch leaves.
function endViewsOnLeaving(in arena: StatementArena, branch: usize, inout bindings: Array<NativeValueBinding>): boolean {
  const left = passesLeft(arena, branch);
  let index: usize = 0;
  while (index < bindings.length) {
    if (bindings[index].viewUsedPast <= left) bindings[index].viewUsedPast = 0;
    index = index + 1;
  }
  return left > 0;
}

// How much a branch always leaves: 0 nothing, 1 this pass of the loop, 2 the
// function.
function passesLeft(in arena: StatementArena, index: usize): usize {
  const kind = arena.nodes[index].kind;
  if (kind == StatementKind.returnStatement || kind == StatementKind.throwStatement) return 2;
  if (kind == StatementKind.breakStatement || kind == StatementKind.continueStatement) return 1;
  const count = arena.nodes[index].children.length;
  if (kind == StatementKind.blockStatement && count > 0) {
    return passesLeft(arena, arena.nodes[index].children[count - 1]);
  }
  if (kind != StatementKind.ifStatement || count < 2) return 0;
  const first = passesLeft(arena, arena.nodes[index].children[0]);
  const second = passesLeft(arena, arena.nodes[index].children[1]);
  return first < second ? first : second;
}

// Whether nothing after the statement being checked uses a view.
function viewEndsHere(in bindings: Array<NativeValueBinding>, index: usize): boolean {
  return bindings[index].viewOwner.byteLength > 0 && bindings[index].viewLive && bindings[index].viewUsedPast == 0
    && bindings[index].ownership == NativeOwnershipState.available;
}

// The views that end with an assignment and that its target doesn't use.
function viewsUnusedBy(
  in arena: StatementArena, in target: ExpressionTree, in bindings: Array<NativeValueBinding>
): Array<usize> {
  const root = target.root;
  let unused = Array<usize>();
  let index: usize = 0;
  while (index < bindings.length) {
    if (viewEndsHere(bindings, index) && !expressionUsesBinding(arena, target, root, bindings[index].name)) {
      unused.push(index);
    }
    index = index + 1;
  }
  return unused;
}

function liveViewError(
  in module: ParsedModule, in target: ExpressionTree, in path: String, in name: String
): ModuleResolveError {
  return resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
    `cannot mutate "${path}" while view "${name}" is live`,
    target.nodes[target.root].line, target.nodes[target.root].column);
}

// Whether a value can point into storage that something else owns.
function mayPointElsewhere(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  const target = transparentTypeName(modules, moduleIndex, typeName);
  if (target == "cstring" || stringStartsWith(target, "Slice<") || stringStartsWith(target, "Generator<")
    || stringStartsWith(target, "Task<")) return true;
  let visiting = Array<String>();
  return typeContainsStoredView(modules, moduleIndex, target, visiting);
}

// Whether a closure written in the expression borrows a binding.
function closureUsesBinding(in arena: StatementArena, in tree: ExpressionTree, index: usize, in name: String): boolean {
  if (tree.nodes[index].kind == ExpressionKind.closureExpression) return expressionUsesBinding(arena, tree, index, name);
  for (const child of tree.nodes[index].children) {
    if (closureUsesBinding(arena, tree, child, name)) return true;
  }
  return false;
}

// The view that is still live over a place once those in `read` have ended.
function liveViewBesides(
  in read: Array<usize>, in owner: String, in path: String, inout bindings: Array<NativeValueBinding>
): String {
  for (const index of read) {
    bindings[index].viewLive = false;
  }
  const live = liveViewBindingForStoragePath(bindings, owner, path);
  for (const index of read) {
    bindings[index].viewLive = true;
  }
  return live;
}

// A body inside an expression, a closure's or a value's, can't tell what the
// rest of the expression uses: views from outside it stay live. Gives those
// it marked.
function holdOutsideViews(inout bindings: Array<NativeValueBinding>): Array<usize> {
  let held = Array<usize>();
  let index: usize = 0;
  while (index < bindings.length) {
    if (viewEndsHere(bindings, index)) {
      bindings[index].viewUsedPast = 3;
      held.push(index);
    }
    index = index + 1;
  }
  return held;
}

function releaseHeldViews(in held: Array<usize>, inout bindings: Array<NativeValueBinding>): void {
  for (const index of held) {
    if (index < bindings.length) bindings[index].viewUsedPast = 0;
  }
}

// Checks one statement, and whether what follows it is reached. When the
// evidence collects errors, one in the statement is recorded and the check
// goes on after it.
function inferStatement(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence,
  in expectedReturn: String
): boolean throws ModuleResolveError {
  const declared = bindings.length;
  const firstFailure = evidence.report.failures;
  const firstExit = evidence.loopExits.length;
  const known = statementErrorIsKnown(arena, index, false, bindings, evidence.report);
  const outer = evidence.report.inKnownError;
  evidence.report.inKnownError = known;
  const outerStatement = evidence.statement;
  evidence.statement = index + 1;
  const outcome = attempt checkStatement(module, modules, moduleIndex, arena, index, inout bindings,
    inout evidence, expectedReturn);
  evidence.statement = outerStatement;
  evidence.report.inKnownError = outer;
  match (outcome) {
    success(continues) => {
      if (!known && evidence.report.failures == firstFailure) return continues;
      if (known) {
        evidence.report.failures = evidence.report.failures + 1;
        // Its expression may have been left at the part that is not known.
        if (arena.nodes[index].children.length == 0) {
          recoverFlow(modules, moduleIndex, arena, index, declared, inout bindings);
        }
        // The value of a local may be what did not parse.
        let position = declared;
        while (position < bindings.length) {
          bindings[position].initialization = NativeInitializationState.initialized;
          position = position + 1;
        }
      }
      const written = writtenType(arena, index, evidence.report);
      if (written.byteLength == 0) markFailed(declared, inout bindings);
      return continues;
    }
    failure(error) => {
      try reportError(error, known, firstFailure, inout evidence);
      while (evidence.loopExits.length > firstExit) { const dropped = evidence.loopExits.pop(); }
      recoverBindings(modules, moduleIndex, arena, index, declared, inout bindings, inout evidence);
      const kind = arena.nodes[index].kind;
      return kind != StatementKind.returnStatement && kind != StatementKind.throwStatement
        && kind != StatementKind.breakStatement && kind != StatementKind.continueStatement;
    }
  }
}

function checkStatement(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence,
  in expectedReturn: String
): boolean throws ModuleResolveError {
  const kind = arena.nodes[index].kind;
  const statementChildren = copyIndices(arena.nodes[index].children);
  if (kind == StatementKind.variableStatement) {
    try requireFreshLocal(module, bindings, arena.nodes[index].name, arena.nodes[index].line, arena.nodes[index].column);
    let inferred = "";
    let contextualExpected = "";
    match (in arena.nodes[index].typeAnnotation) {
      some(type) => contextualExpected = type.name.copyBytes(0, type.name.byteLength);
      none => {}
    }
    match (in arena.nodes[index].expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => {
          if (tree.nodes[tree.root].kind == ExpressionKind.closureExpression) {
            const namedMarker = namedClosureBindingName(tree.nodes[tree.root].offset);
            addValueBinding(inout bindings, namedMarker, "true");
          }
        }
        none => {}
      }
      none => {}
    }
    match (in arena.nodes[index].expression) {
      some(expression) => inferred = try inferExpressionTypeExpected(
        module,
        modules,
        moduleIndex,
        arena,
        expression,
        contextualExpected,
        inout bindings,
        inout evidence
      );
      none => try requireInitializedNativeStorage(module, modules, moduleIndex, arena, index);
    }
    if (inferred == "__z_never") try rejectNeverBinding(module, arena, index);
    // A bare `Option.none` takes its type from the annotation; without one
    // the local would have none.
    if (contextualExpected.byteLength == 0 && inferred.byteLength == 0) {
      match (in arena.nodes[index].expression) {
        some(expression) => match (in expression.tree) {
          some(tree) => {
            if (buildsOptionNone(tree, tree.root)) throw resolutionError(ModuleResolveErrorKind.typeMismatch,
              module.path, "Option.none requires a contextual Option<T> type; give the local a type or write Option<T>.none",
              tree.nodes[tree.root].line, tree.nodes[tree.root].column);
          }
          none => {}
        }
        none => {}
      }
    }
    if (
      contextualExpected == "String"
      && qualifiedTypeMember(inferred) == "NSString"
    ) inferred = "String";
    // `const amount: i32 = someView;`: an owned number or boolean annotation
    // loads the value the view looks at, so the binding holds no view.
    if (contextualExpected.byteLength > 0 && stringStartsWith(inferred, "view ")
      && scalarViewValueType(inferred) == transparentTypeName(modules, moduleIndex, contextualExpected)) {
      inferred = copy contextualExpected;
    }
    if (typeContainsSlice(modules, moduleIndex, inferred)
      || typeContainsSlice(modules, moduleIndex, contextualExpected)) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "Slice values cannot be stored in local bindings yet",
        arena.nodes[index].line, arena.nodes[index].column);
    }
    let stored = inferred.copyBytes(0, inferred.byteLength);
    let viewOwner = "";
    let viewPath = "";
    let directArenaView = false;
    match (in arena.nodes[index].expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => {
          viewOwner = expressionViewOrigin(
            bindings,
            tree.nodes[tree.root].offset
          );
          if (
            viewOwner.byteLength > 0
            && tree.nodes[tree.root].kind == ExpressionKind.unaryExpression
            && tree.nodes[tree.root].value == "view"
            && tree.nodes[tree.root].children.length == 1
          ) {
            const operand = tree.nodes[tree.root].children[0];
            const operandRoot = expressionStorageRootName(tree, operand);
            const inheritedOwner = valueBindingViewOwner(
              bindings,
              operandRoot
            );
            if (inheritedOwner.byteLength > 0) {
              viewPath = valueBindingViewPath(bindings, operandRoot);
            } else {
              const candidatePath = expressionDirectFieldPath(tree, operand);
              if (candidatePath != viewOwner) {
                viewPath = move candidatePath;
              }
            }
          }
          if (
            viewOwner.byteLength > 0
            && tree.nodes[tree.root].kind == ExpressionKind.callExpression
            && tree.nodes[tree.root].children.length > 0
          ) {
            const callee = tree.nodes[tree.root].children[0];
            directArenaView = tree.nodes[callee].kind
              == ExpressionKind.memberExpression
              && tree.nodes[callee].value == "create";
          }
          let storedViewVisiting = Array<String>();
          if (
            viewOwner.byteLength == 0
            && typeContainsStoredView(
              modules,
              moduleIndex,
              inferred,
              storedViewVisiting
            )
          ) {
            const expressionRoot = tree.root;
            const sourceRoot = expressionStorageRootName(
              tree,
              expressionRoot
            );
            const sourceViewOwner = valueBindingViewOwner(
              bindings,
              sourceRoot
            );
            if (
              sourceRoot.byteLength > 0
              && sourceViewOwner.byteLength > 0
            ) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                `view-bearing value "${sourceRoot}" cannot be copied; store it directly in its owner Arena`,
                tree.nodes[tree.root].line,
                tree.nodes[tree.root].column
              );
            }
          }
        }
        none => {}
      }
      none => {}
    }
    if (
      directArenaView
      && !stringStartsWith(stored, "view ")
    ) stored = `view ${stored}`;
    const borrowedForeignResource = typeIsBorrowedForeignResource(
      modules,
      moduleIndex,
      inferred
    );
    let storedViewContainer = false;
    let storedViewContainerKind = "collection";
    match (genericTypeShape(inferred)) {
      some(container) => {
        if (container.base == "Array" && container.arguments.length == 1) {
          let visiting = Array<String>();
          storedViewContainer = typeContainsStoredView(
            modules,
            moduleIndex,
            container.arguments[0],
            visiting
          );
          storedViewContainerKind = "Array";
        } else if (container.base == "Map" && container.arguments.length == 2) {
          let visiting = Array<String>();
          storedViewContainer = typeContainsStoredView(
            modules,
            moduleIndex,
            container.arguments[1],
            visiting
          );
          storedViewContainerKind = "Map";
        } else if (container.base == "Set" && container.arguments.length == 1) {
          let visiting = Array<String>();
          storedViewContainer = typeContainsStoredView(
            modules,
            moduleIndex,
            container.arguments[0],
            visiting
          );
          storedViewContainerKind = "Set";
        }
      }
      none => {}
    }
    if (
      storedViewContainer
      && viewOwner.byteLength == 0
      && !arena.nodes[index].mutableBinding
    ) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `an empty view-bearing ${storedViewContainerKind} must use let so its first insertion can establish Arena provenance`,
        arena.nodes[index].line,
        arena.nodes[index].column
      );
    }
    if (
      (borrowedForeignResource || viewOwner.byteLength > 0)
      && (
        arena.nodes[index].mutableBinding
        || (borrowedForeignResource && contextualExpected.byteLength > 0)
      )
    ) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a borrowed native resource must be bound directly to an inferred const local",
        arena.nodes[index].line,
        arena.nodes[index].column
      );
    }
    match (in arena.nodes[index].typeAnnotation) {
      some(type) => {
        match (in arena.nodes[index].expression) {
          some(expression) => try requireExpressionSyntaxType(
            module,
            modules,
            moduleIndex,
            expression,
            type.name,
            inferred,
            bindings
          );
          none => {}
        }
        const inferredFunctionType = nativeFunctionDisplayType(inferred);
        if (inferredFunctionType.byteLength == 0) {
          stored = type.name.copyBytes(0, type.name.byteLength);
        } else {
          // A function value that cannot fail, given a type that adds
          // `throws E`, is held as that type, so calls through it may fail.
          match (nativeFunctionSignature(inferred)) {
            some(held) => {
              const declaredType = transparentTypeName(modules, moduleIndex, type.name);
              match (nativeFunctionSignature(declaredType)) {
                some(declared) => {
                  if (held.errorType.byteLength == 0 && declared.errorType.byteLength > 0) {
                    let widened = copy held;
                    widened.errorType = copy declared.errorType;
                    stored = nativeFunctionTypeName(widened);
                  }
                }
                none => {}
              }
            }
            none => {}
          }
        }
      }
      none => {}
    }
    // Annotated or inferred, with or without an initializer: the editor finds
    // a local's declaration and type here. An initializer that starts before
    // its declaration belongs to a statement the compiler built.
    const authored = match (in arena.nodes[index].expression) {
      some(expression) => expression.offset >= arena.nodes[index].offset;
      none => true;
    };
    if (authored && stored.byteLength > 0) {
      const bindingName = arena.nodes[index].name.copyBytes(
        0,
        arena.nodes[index].name.byteLength
      );
      recordBindingResolution(
        modules,
        moduleIndex,
        arena.nodes[index].nameOffset,
        arena.nodes[index].nameLine,
        arena.nodes[index].nameColumn,
        bindingName,
        arena.nodes[index].mutableBinding,
        stored,
        inout evidence
      );
    }
    match (in arena.nodes[index].expression) {
      some(expression) => {
        // A directly inferred lexical closure is not an owning function value.
        // Keep its environment provenance until a later storage/call boundary.
        let lexicalClosure = false;
        match (in arena.nodes[index].typeAnnotation) {
          none => match (in expression.tree) {
            some(tree) => lexicalClosure = tree.nodes[tree.root].kind == ExpressionKind.closureExpression;
            none => {}
          }
          some(type) => {}
        }
        if (inferred.byteLength > 0 && !lexicalClosure) {
          try consumeOwnedExpressionSyntax(
            module,
            modules,
            moduleIndex,
            expression,
            stored,
            inout bindings
          );
        }
      }
      none => {}
    }
    if (arena.nodes[index].mutableBinding) {
      match (in arena.nodes[index].expression) {
        some(expression) => addMutableValueBinding(
          inout bindings,
          arena.nodes[index].name,
          stored
        );
        none => addUninitializedMutableValueBinding(
          inout bindings,
          arena.nodes[index].name,
          stored,
          false
        );
      }
    } else if (viewOwner.byteLength > 0) {
      addViewValueBinding(
        inout bindings,
        arena.nodes[index].name,
        stored,
        viewOwner,
        viewPath
      );
      // A composite built from Arena views is owned; only a `view` is borrowed.
      if (!stringStartsWith(stored, "view ") && !borrowedForeignResource) {
        bindings[bindings.length - 1].ownedViewBearing = true;
      }
      if (viewsText(stored)) {
        const marker = textPartBindingName(arena.nodes[index].name);
        let part = "true";
        match (in arena.nodes[index].expression) {
          some(expression) => match (in expression.tree) {
            some(tree) => if (!expressionIsTextPart(bindings, tree, tree.root)) part = "false";
            none => {}
          }
          none => {}
        }
        addValueBinding(inout bindings, marker, part);
      }
    } else if (borrowedForeignResource) {
      addBorrowedValueBinding(
        inout bindings,
        arena.nodes[index].name,
        stored,
        false
      );
    } else {
      addValueBinding(inout bindings, arena.nodes[index].name, stored);
    }
    match (in arena.nodes[index].expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => {
          const written = view tree.nodes[tree.root];
          if (written.kind == ExpressionKind.closureExpression) {
            nameClosureEffects(written.offset, inout bindings, evidence);
          }
        }
        none => {}
      }
      none => {}
    }
    if (typeIsClassReference(module, modules, moduleIndex, stored)) {
      match (in arena.nodes[index].expression) {
        some(expression) => {
          const identity = expressionClassAliasIdentity(
            expression,
            bindings,
            modules,
            moduleIndex
          );
          setValueBindingClassAlias(
            inout bindings,
            arena.nodes[index].name,
            identity
          );
          setValueBindingClassAliasContained(
            inout bindings,
            arena.nodes[index].name,
            expressionClassAliasIsContained(
              expression,
              bindings,
              modules,
              moduleIndex,
              stored
            )
          );
        }
        none => {}
      }
    }
    match (in arena.nodes[index].expression) {
      some(expression) => recordAggregateClassAliasFields(
        module,
        expression,
        arena.nodes[index].name,
        stored,
        modules,
        moduleIndex,
        inout bindings
      );
      none => {}
    }
    bindSpawnedTaskHandle(arena, index, inout bindings);
    return true;
  }
  if (kind == StatementKind.destructureStatement) {
    let inferred = "";
    let sourceType = "";
    let retainedViewOwner = "";
    // "plain" or "copy" when the source is a Z class: each field is read as
    // `source.field` is, and `copy` copies the owned ones.
    let classDestructure = "";
    match (in arena.nodes[index].typeAnnotation) {
      some(type) => sourceType = type.name.copyBytes(0, type.name.byteLength);
      none => {}
    }
    match (in arena.nodes[index].expression) {
      some(expression) => {
        inferred = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          sourceType,
          inout bindings,
          inout evidence
        );
        if (sourceType.byteLength > 0) {
          try requireExpressionSyntaxType(
            module,
            modules,
            moduleIndex,
            expression,
            sourceType,
            inferred,
            bindings
          );
        } else {
          sourceType = inferred.copyBytes(0, inferred.byteLength);
        }
        if (typeIsRetainedParameterViewAggregate(
          modules,
          moduleIndex,
          sourceType
        )) {
          if (arena.nodes[index].mutableBinding) throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "retained view aggregate destructuring requires immutable const bindings",
            arena.nodes[index].line,
            arena.nodes[index].column
          );
          match (in expression.tree) {
            some(tree) => {
              const root = tree.root;
              retainedViewOwner = storedViewOwnerForExpression(
                bindings,
                tree,
                root
              );
              if (
                retainedViewOwner.byteLength == 0
                || viewOwnerIsOwnerless(retainedViewOwner)
                || retainedViewOwner == "__z_native_mixed_view_owner"
              ) throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "retained view aggregate destructuring requires one proven owner",
                tree.nodes[root].line,
                tree.nodes[root].column
              );
            }
            none => {}
          }
        }
        if (arena.nodes[index].arrayBindings.length == 0) {
          match (in expression.tree) {
            some(tree) => {
              const sourceRoot = tree.root;
              let mode = "plain";
              if (tree.nodes[sourceRoot].kind == ExpressionKind.unaryExpression
                && tree.nodes[sourceRoot].children.length == 1
                && (tree.nodes[sourceRoot].value == "copy" || tree.nodes[sourceRoot].value == "move")) {
                mode = copy tree.nodes[sourceRoot].value;
              }
              let classType = copy sourceType;
              if (stringStartsWith(classType, "view ") && classType.byteLength > 5) {
                classType = classType.copyBytes(5, classType.byteLength);
              }
              if (typeIsClassReference(module, modules, moduleIndex, classType)
                && !typeIsNativeObjCReference(modules, moduleIndex, classType)) {
                if (mode == "move") throw codedModuleResolutionError(
                  ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
                  `cannot move fields out of class ${classType}, which is shared; destructure it without move, or with copy`,
                  tree.nodes[sourceRoot].line, tree.nodes[sourceRoot].column, 1
                );
                classDestructure = mode;
              }
            }
            none => {}
          }
        }
        if (arena.nodes[index].arrayBindings.length == 0 && classDestructure.byteLength == 0) {
          try requireObjectDestructureCleanup(
            module, modules, moduleIndex, sourceType,
            arena.nodes[index].line, arena.nodes[index].column
          );
          // Plain destructuring of a named owner would hide an allocation or
          // a partial transfer, as in Stage 0.
          match (in expression.tree) {
            some(tree) => {
              let place = tree.root;
              while ((tree.nodes[place].kind == ExpressionKind.memberExpression
                  && tree.nodes[place].children.length == 1)
                || (tree.nodes[place].kind == ExpressionKind.indexExpression
                  && tree.nodes[place].children.length > 0)) {
                place = tree.nodes[place].children[0];
              }
              let ownedType = copy sourceType;
              if (stringStartsWith(ownedType, "view ") && ownedType.byteLength > 5) {
                ownedType = ownedType.copyBytes(5, ownedType.byteLength);
              }
              const ownedVisiting = Array<String>();
              // References ARC releases are shared by the pattern, not moved.
              if (tree.nodes[place].kind == ExpressionKind.identifierExpression
                && typeRequiresOwnedBinding(modules, moduleIndex, ownedType, ownedVisiting)) {
                const source = tree.root;
                throw codedModuleResolutionError(
                  ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
                  `destructuring owned ${ownedType} requires explicit copy or move`,
                  tree.nodes[source].line, tree.nodes[source].column, 1
                );
              }
            }
            none => {}
          }
          try consumeOwnedExpressionSyntax(
            module,
            modules,
            moduleIndex,
            expression,
            sourceType,
            inout bindings
          );
        }
      }
      none => {}
    }
    if (arena.nodes[index].arrayBindings.length > 0) {
      let viewed = false;
      let viewOwner = "";
      if (stringStartsWith(sourceType, "view ") && sourceType.byteLength > 5) {
        viewed = true;
        sourceType = sourceType.copyBytes(5, sourceType.byteLength);
        match (in arena.nodes[index].expression) {
          some(expression) => match (in expression.tree) {
            some(tree) => {
              const root = tree.root;
              if (
                tree.nodes[root].kind == ExpressionKind.unaryExpression
                && tree.nodes[root].value == "view"
                && tree.nodes[root].children.length == 1
              ) {
                const operand = tree.nodes[root].children[0];
                viewOwner = expressionStorageRootName(tree, operand);
              }
            }
            none => {}
          }
          none => {}
        }
        if (viewOwner.byteLength == 0) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "array view destructuring requires named stable storage",
            arena.nodes[index].line,
            arena.nodes[index].column
          );
        }
      }
      const elementType = iterationElementType(sourceType);
      if (elementType.byteLength == 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `array destructuring requires contiguous collection storage, found ${sourceType}`,
          arena.nodes[index].line,
          arena.nodes[index].column
        );
      }
      let visiting = Array<String>();
      const elementNeedsCleanup = typeHasCleanup(
        modules,
        moduleIndex,
        elementType,
        visiting
      );
      let referenceIdentity = false;
      match (typeSymbolLocation(modules, moduleIndex, elementType)) {
        some(location) => referenceIdentity = modules[location.moduleIndex]
          .symbols[location.symbolIndex].kind == ModuleSymbolKind.classSymbol;
        none => {}
      }
      for (const binding of arena.nodes[index].arrayBindings) {
        if (binding.kind == ArrayBindingKind.discard) continue;
        if (binding.kind == ArrayBindingKind.rest && !viewed) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "array rest is a borrowed Slice and requires an explicit view source",
            binding.line,
            binding.column
          );
        }
        if (
          binding.kind == ArrayBindingKind.binding
          && elementNeedsCleanup
          && !viewed
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `destructuring ownership-bearing ${elementType} elements requires an explicit view`,
            binding.line,
            binding.column
          );
        }
        let bindingType = elementType.copyBytes(0, elementType.byteLength);
        let borrowed = false;
        if (binding.kind == ArrayBindingKind.rest) {
          bindingType = `Slice<${elementType}>`;
          borrowed = true;
        } else if (viewed && elementNeedsCleanup) {
          borrowed = true;
          if (!referenceIdentity) bindingType = `view ${elementType}`;
        }
        const bindingName = binding.bindingName.copyBytes(
          0,
          binding.bindingName.byteLength
        );
        try requireFreshLocal(module, bindings, bindingName, binding.bindingLine, binding.bindingColumn);
        recordBindingResolution(
          modules,
          moduleIndex,
          binding.bindingOffset,
          binding.bindingLine,
          binding.bindingColumn,
          bindingName,
          false,
          bindingType,
          inout evidence
        );
        if (borrowed) {
          addViewValueBinding(
            inout bindings,
            bindingName,
            bindingType,
            viewOwner,
            ""
          );
        } else {
          addValueBinding(inout bindings, bindingName, bindingType);
        }
      }
      return true;
    }
    let entry: usize = 0;
    for (const binding of arena.nodes[index].objectBindings) {
      const fieldType = try patternFieldType(module, modules, moduleIndex, bindings,
        arena.nodes[index].objectBindings, entry, sourceType);
      entry = entry + 1;
      if (fieldType.byteLength == 0 && membersAreKnown(module, modules, moduleIndex, bindings, sourceType)) {
        const shownType = shownTypeName(sourceType);
        if (!typeIsAggregate(module, modules, moduleIndex, sourceType)) {
          throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
            `object destructuring requires a struct or class, found ${shownType}`,
            arena.nodes[index].line, arena.nodes[index].column, 1);
        }
        throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
          `${shownType} has no field "${binding.fieldName}"`,
          binding.fieldLine, binding.fieldColumn, binding.fieldName.byteLength);
      }
      const bindingOffset = binding.bindingOffset;
      const bindingLine = binding.bindingLine;
      const bindingColumn = binding.bindingColumn;
      if (classDestructure == "copy") {
        let copyVisiting = Array<String>();
        if (!typeSupportsExplicitCopy(modules, moduleIndex, fieldType, copyVisiting)) {
          throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch, "Z0217", module.path,
            `type ${fieldType} cannot be explicitly copied`,
            bindingLine, bindingColumn, 1
          );
        }
      } else if (classDestructure == "plain") {
        // A shared field is retained and a plain one copied; an owned one
        // would leave the class without it.
        let ownedVisiting = Array<String>();
        if (typeHasCleanup(modules, moduleIndex, fieldType, ownedVisiting)
          && !typeSharesOnAssignment(modules, moduleIndex, fieldType)) {
          throw codedModuleResolutionError(
            ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
            `destructuring owned field "${binding.fieldName}" of class ${sourceType} requires explicit copy`,
            bindingLine, bindingColumn, 1
          );
        }
      }
      const bindingName = binding.bindingName.copyBytes(
        0,
        binding.bindingName.byteLength
      );
      const mutableBinding = arena.nodes[index].mutableBinding;
      try requireFreshLocal(module, bindings, bindingName, bindingLine, bindingColumn);
      recordBindingResolution(
        modules,
        moduleIndex,
        bindingOffset,
        bindingLine,
        bindingColumn,
        bindingName,
        mutableBinding,
        fieldType,
        inout evidence
      );
      if (
        retainedViewOwner.byteLength > 0
        && stringStartsWith(fieldType, "view ")
      ) {
        addViewValueBinding(
          inout bindings,
          bindingName,
          fieldType,
          retainedViewOwner,
          ""
        );
      } else if (mutableBinding) {
        addMutableValueBinding(inout bindings, bindingName, fieldType);
      } else {
        addValueBinding(inout bindings, bindingName, fieldType);
      }
    }
    return true;
  }
  if (kind == StatementKind.assignmentStatement) {
    let expected = "";
    let assignmentBinding = "";
    let assignmentFieldOwner = "";
    let assignmentFieldName = "";
    let assignmentObjectiveCProperty = false;
    // A trait value that `instanceof` narrowed takes any value of its declared
    // trait; it stays narrowed only when it is given the narrowed type again.
    let narrowedAssignment = "";
    match (in arena.nodes[index].expression) {
      some(target) => {
        match (in target.tree) {
          some(tree) => {
            const root = tree.root;
            // An await gives a value, not a place: a worker changes
            // main-isolated state by awaiting a method, not by writing a field.
            if (tree.nodes[root].kind == ExpressionKind.awaitExpression) {
              throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                "an awaited value is never an assignment target; change state on thread.main through an awaited method call",
                tree.nodes[root].line, tree.nodes[root].column);
            }
            let targetStep = root;
            while (tree.nodes[targetStep].children.length > 0
              && (tree.nodes[targetStep].kind == ExpressionKind.memberExpression
                || tree.nodes[targetStep].kind == ExpressionKind.indexExpression)) {
              if (tree.nodes[targetStep].optionalAccess) {
                throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                  "optional chaining is never an assignment target; match on the receiver to mutate it",
                  tree.nodes[targetStep].line, tree.nodes[targetStep].column);
              }
              targetStep = tree.nodes[targetStep].children[0];
            }
            // A member read of a class a call made may borrow it to the end of
            // the statement, but nothing keeps a write into it: each receiver
            // on a path from a call keeps the bound-owner rule.
            if (targetStep != root && (tree.nodes[targetStep].kind == ExpressionKind.callExpression
              || tree.nodes[targetStep].kind == ExpressionKind.newExpression)) {
              // Innermost first, where reading the path would have stopped.
              let receivers = Array<usize>();
              let step = root;
              while (step != targetStep) {
                step = tree.nodes[step].children[0];
                receivers.push(step);
              }
              let remaining = receivers.length;
              while (remaining > 0) {
                remaining = remaining - 1;
                const receiver = receivers[remaining];
                let receiverType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree,
                  receiver, inout bindings, inout evidence);
                if (stringStartsWith(receiverType, "view ")) receiverType = receiverType.copyBytes(5, receiverType.byteLength);
                receiverType = boundObjectiveCClass(modules, moduleIndex, bindings, receiverType);
                let receiverVisiting = Array<String>();
                if (!typeIsNativeObjCReference(modules, moduleIndex, receiverType)
                  && typeHasCleanup(modules, moduleIndex, receiverType, receiverVisiting)) {
                  throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                    "a cleanup-bearing temporary must be bound before borrowing one of its members",
                    tree.nodes[receiver].line, tree.nodes[receiver].column);
                }
              }
            }
            const mutationRoot = expressionStorageRootName(tree, root);
            const mutationPath = expressionOwnedMutationPath(
              module, modules, moduleIndex, tree, root, bindings, false
            );
            if (mutationRoot.byteLength > 0) {
              const declaredRootType = valueBindingType(bindings, mutationRoot);
              const rootType = boundObjectiveCClass(modules, moduleIndex, bindings, declaredRootType);
              const storageType = transparentTypeName(modules, moduleIndex, rootType);
              const mutableClassIdentity = typeIsClassReference(module, modules, moduleIndex, storageType)
                && !valueBindingIsBorrowed(bindings, mutationRoot);
              let importedObjectReceiver = false;
              if (tree.nodes[root].kind == ExpressionKind.memberExpression
                && tree.nodes[root].children.length == 1) {
                // An imported object's setter mutates that native identity,
                // not the slot that holds it. This also applies when a const
                // aggregate or its deinit owns the slot. Readonly properties
                // and assignments to the slot itself are still checked below.
                const receiverIndex = tree.nodes[root].children[0];
                let receiverType = try inferExpressionNodeType(
                  module, modules, moduleIndex, arena, tree, receiverIndex,
                  inout bindings, inout evidence
                );
                receiverType = boundObjectiveCClass(modules, moduleIndex, bindings, receiverType);
                importedObjectReceiver = isNativeObjectiveCObjectType(modules, moduleIndex, receiverType)
                  || (isNativeObjCSubclassType(modules, moduleIndex, receiverType)
                    && !isNativeSubclassStoredField(modules, moduleIndex, receiverType, tree.nodes[root].value));
                // The hybrid source-only graph has no Clang type metadata.
                // Defer this identity-vs-value decision to its Stage 0 check,
                // but never exempt a known native record or a Z value type.
                if (!importedObjectReceiver) {
                  match (inferredTypeSymbolLocation(modules, moduleIndex, receiverType)) {
                    some(_) => {}
                    none => importedObjectReceiver = receiverType.byteLength == 0
                      || isUnresolvedExternalType(modules, moduleIndex, receiverType);
                  }
                }
              }
              if (tree.nodes[root].kind != ExpressionKind.identifierExpression
                && !valueBindingIsMutable(bindings, mutationRoot)
                && !mutableClassIdentity
                && !importedObjectReceiver
                && !isNativeObjectiveCObjectType(modules, moduleIndex, storageType)) {
                throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                  `cannot mutate storage through immutable binding "${mutationRoot}"`,
                  tree.nodes[root].line, tree.nodes[root].column);
              }
              const mutationType = mutationRoot == "this" ? valueBindingType(bindings, mutationRoot) : "";
              const nativeBase = mutationType.byteLength > 0 ? nativeObjCSubclassBase(modules, moduleIndex, mutationType) : "";
              if (nativeBase.byteLength > 0) {
                let member = root;
                while (tree.nodes[member].kind == ExpressionKind.memberExpression && tree.nodes[member].children.length == 1
                  && tree.nodes[tree.nodes[member].children[0]].kind == ExpressionKind.memberExpression) {
                  member = tree.nodes[member].children[0];
                }
                if (tree.nodes[member].kind == ExpressionKind.memberExpression) {
                  match (aggregateFieldShape(modules, moduleIndex, mutationType, tree.nodes[member].value)) {
                    some(field) => {
                      if (field.nativeSubclassStorage && !valueBindingIsMutable(bindings, mutationRoot)) {
                        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
                          "native stored field mutation requires inout this", tree.nodes[root].line, tree.nodes[root].column);
                      }
                    }
                    none => {}
                  }
                }
              }
              const assignsVariable = tree.nodes[root].kind == ExpressionKind.identifierExpression;
              recordVariableChange(tree, root, mutationRoot, mutationPath, mutationPath, assignsVariable, inout bindings,
                inout evidence);
              try requireNoChildTaskLoanForMutation(module, tree, root, bindings, mutationRoot,
                mutationPath, "mutate");
              // The value is ready before the place gives up what it had.
              const read = viewsUnusedBy(arena, tree, bindings);
              const readByValue = liveViewBindingForStoragePath(bindings, mutationRoot, mutationPath);
              const liveView = liveViewBesides(read, mutationRoot, mutationPath, inout bindings);
              if (liveView.byteLength > 0) throw liveViewError(module, tree, mutationPath, liveView);
              if (readByValue.byteLength > 0) {
                const stored = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, root,
                  inout bindings, inout evidence);
                if (mayPointElsewhere(modules, moduleIndex, stored)) {
                  throw liveViewError(module, tree, mutationPath, readByValue);
                }
              }
            }
            if (tree.nodes[root].kind == ExpressionKind.identifierExpression) {
              assignmentBinding = tree.nodes[root].value.copyBytes(
                0,
                tree.nodes[root].value.byteLength
              );
              expected = valueBindingType(bindings, tree.nodes[root].value);
              const narrowedFrom = valueBindingNarrowedFrom(bindings, tree.nodes[root].value);
              if (narrowedFrom.byteLength > 0 && typeIsZTrait(modules, moduleIndex, narrowedFrom)) {
                narrowedAssignment = move expected;
                expected = copy narrowedFrom;
              }
              if (!valueBindingIsMutable(bindings, tree.nodes[root].value)) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `cannot assign to immutable binding "${tree.nodes[root].value}"`,
                  tree.nodes[root].line,
                  tree.nodes[root].column
                );
              }
            } else {
              expected = try inferExpressionNodeType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                root,
                inout bindings,
                inout evidence
              );
            }
            if (
              tree.nodes[root].kind == ExpressionKind.memberExpression
              && tree.nodes[root].children.length == 1
            ) {
              const receiverIndex = tree.nodes[root].children[0];
              let receiverType = try inferExpressionNodeType(
                module,
                modules,
                moduleIndex,
                arena,
                tree,
                receiverIndex,
                inout bindings,
                inout evidence
              );
              receiverType = boundObjectiveCClass(modules, moduleIndex, bindings, receiverType);
              assignmentObjectiveCProperty = isNativeObjectiveCObjectType(
                modules,
                moduleIndex,
                receiverType
              );
              const memberName = identifierLookupName(tree.nodes[root].value);
              if (tree.nodes[receiverIndex].kind == ExpressionKind.identifierExpression) {
                assignmentFieldOwner = identifierLookupName(
                  tree.nodes[receiverIndex].value
                );
                assignmentFieldName = memberName.copyBytes(
                  0,
                  memberName.byteLength
                );
              }
              match (aggregateFieldShape(modules, moduleIndex, receiverType, memberName)) {
                some(field) => {
                  if (field.nativeSubclassStorage) assignmentObjectiveCProperty = false;
                  const nativeSubclassContext = valueBindingType(bindings, "__z_native_objc_subclass_base");
                  if (nativeSubclassContext.byteLength > 0) {
                    try requireNativeReferenceAvailability(module, modules, moduleIndex, receiverType, arena.nodes[index].line, arena.nodes[index].column);
                    try requireNativeAvailability(module, field.objectiveCAvailability, field.name, arena.nodes[index].line, arena.nodes[index].column);
                  }
                  if (
                    field.objectiveCGetter.byteLength > 0
                    || field.objectiveCSetter.byteLength > 0
                  ) {
                    assignmentObjectiveCProperty = true;
                  }
                  match (in modules[field.ownerModuleIndex].symbols[
                    field.ownerSymbolIndex
                  ].typeSignature) {
                    some(signature) => {
                      if (signature.foreignKind == "objcInterface") {
                        assignmentObjectiveCProperty = true;
                      }
                    }
                    none => {}
                  }
                  const constructorType = valueBindingType(
                    bindings,
                    "__z_native_constructor_type"
                  );
                  const initializesThis = tree.nodes[receiverIndex].kind
                    == ExpressionKind.identifierExpression
                    && tree.nodes[receiverIndex].value == "this";
                  let nativeFieldInitialization = false;
                  if (field.nativeSubclassStorage && field.readonlyField) {
                    const initializationKey = `__z_native_field_init_${arena.nodes[index].offset}`;
                    nativeFieldInitialization = valueBindingType(bindings, initializationKey) == "true";
                  }
                  if (
                    field.readonlyField
                    && (field.nativeSubclassStorage
                      ? !nativeFieldInitialization
                      : (constructorType.byteLength == 0 || !initializesThis))
                  ) {
                    throw resolutionError(
                      ModuleResolveErrorKind.unknownMember,
                      module.path,
                      `cannot assign to readonly field "${field.name}"`,
                      tree.nodes[root].line,
                      tree.nodes[root].column
                    );
                  }
                }
                none => {}
              }
            }
            if (!assignmentObjectiveCProperty && (tree.nodes[root].kind == ExpressionKind.memberExpression
              || tree.nodes[root].kind == ExpressionKind.indexExpression)) try requireWritableAssignmentAncestors(
              module, modules, moduleIndex, tree, root, evidence, false
            );
          }
          none => {}
        }
      }
      none => {}
    }
    match (in arena.nodes[index].secondExpression) {
      some(value) => {
        const actual = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          value,
          expected,
          inout bindings,
          inout evidence
        );
        if (expected.byteLength > 0) {
          try requireExpressionSyntaxType(
            module,
            modules,
            moduleIndex,
            value,
            expected,
            actual,
            bindings
          );
        }
        if (narrowedAssignment.byteLength > 0 && actual != narrowedAssignment) {
          endValueBindingNarrowing(inout bindings, assignmentBinding, 0);
        }
        let consumedType = expected.copyBytes(0, expected.byteLength);
        if (consumedType.byteLength == 0) {
          consumedType = actual.copyBytes(0, actual.byteLength);
        }
        match (in value.tree) {
          some(tree) => {
            const assignedOwner = storedViewOwnerForExpression(bindings, tree, tree.root);
            const assignmentRoot = assignmentBinding.byteLength > 0 ? copy assignmentBinding : copy assignmentFieldOwner;
            const heldOwner = valueBindingViewOwner(bindings, assignmentRoot);
            if (keepsForeignStorage(modules, moduleIndex, consumedType, assignedOwner)
              && !viewOwnerContains(heldOwner, assignedOwner)) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "a value that looks into another can't be assigned; bind it to a const of its own",
                tree.nodes[tree.root].line,
                tree.nodes[tree.root].column
              );
            }
          }
          none => {}
        }
        if (
          assignmentBinding.byteLength == 0
          && typeIsClassReference(
            module,
            modules,
            moduleIndex,
            consumedType
          )
        ) {
          match (in value.tree) {
            some(valueTree) => {
              const valueRoot = valueTree.root;
              try invalidateLocallyContainedClassNode(
                module,
                valueTree,
                valueRoot,
                inout bindings
              );
            }
            none => {}
          }
        }
        // When native resolution cannot classify a foreign destination, Stage
        // 0 remains authoritative for its setter and ownership semantics. Do
        // not invent an owned transfer solely from the right-hand side.
        if (
          expected.byteLength > 0
          && !assignmentObjectiveCProperty
        ) {
          try consumeOwnedExpressionSyntax(
            module,
            modules,
            moduleIndex,
            value,
            consumedType,
            inout bindings
          );
        }
        if (
          assignmentBinding.byteLength > 0
          && typeIsClassReference(module, modules, moduleIndex, consumedType)
        ) {
          const identity = expressionClassAliasIdentity(
            value,
            bindings,
            modules,
            moduleIndex
          );
          setValueBindingClassAlias(
            inout bindings,
            assignmentBinding,
            identity
          );
          setValueBindingClassAliasContained(
            inout bindings,
            assignmentBinding,
            expressionClassAliasIsContained(
              value,
              bindings,
              modules,
              moduleIndex,
              consumedType
            )
          );
        }
        if (assignmentBinding.byteLength > 0) {
          recordAggregateClassAliasFields(
            module,
            value,
            assignmentBinding,
            consumedType,
            modules,
            moduleIndex,
            inout bindings
          );
        } else if (
          assignmentFieldOwner.byteLength > 0
          && typeIsClassReference(
            module,
            modules,
            moduleIndex,
            consumedType
          )
        ) {
          setAggregateClassAliasField(
            inout bindings,
            assignmentFieldOwner,
            assignmentFieldName,
            consumedType,
            expressionClassAliasIdentity(
              value,
              bindings,
              modules,
              moduleIndex
            )
          );
        }
      }
      none => {}
    }
    match (in arena.nodes[index].expression) {
      some(target) => {
        match (in target.tree) {
          some(tree) => {
            const targetRoot = tree.root;
            if (tree.nodes[targetRoot].kind == ExpressionKind.identifierExpression) {
              setValueBindingInitialization(
                inout bindings,
                tree.nodes[targetRoot].value,
                NativeInitializationState.initialized
              );
              setValueBindingOwnership(
                inout bindings,
                tree.nodes[targetRoot].value,
                NativeOwnershipState.available
              );
            } else if (typeMovesOnOwnedUse(modules, moduleIndex, expected)) {
              const rootName = expressionStorageRootName(tree, targetRoot);
              if (
                rootName.byteLength > 0
                && valueBindingOwnership(bindings, rootName)
                  != NativeOwnershipState.available
              ) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `cannot replace a field after its owner "${rootName}" moves while evaluating the new value`,
                  tree.nodes[targetRoot].line,
                  tree.nodes[targetRoot].column
                );
              }
            }
          }
          none => {}
        }
      }
      none => {}
    }
    return true;
  }
  if (kind == StatementKind.throwStatement) {
    let expectedError = valueBindingType(bindings, "__z_native_error_type");
    // In an attempted scope the first `try` or `throw` decides the error type.
    const scopeErrorOffset = inferredScopeErrorOffset(expectedError);
    if (scopeErrorOffset != 0) {
      const decided = expressionResolutionIndex(evidence, scopeErrorOffset);
      expectedError = decided < evidence.expressionResolutions.length
        ? copy evidence.expressionResolutions[decided].typeName
        : "";
    } else if (expectedError.byteLength == 0) {
      let functionName = valueBindingType(bindings, "__z_native_function_name");
      if (functionName.byteLength == 0) functionName = "function";
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        `function "${functionName}" does not declare an error type`,
        arena.nodes[index].line,
        arena.nodes[index].column
      );
    }
    match (in arena.nodes[index].expression) {
      some(expression) => {
        const actual = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          expectedError,
          inout bindings,
          inout evidence
        );
        if (expectedError.byteLength == 0) {
          recordValueResolutionAt(modules, moduleIndex, scopeErrorOffset,
            arena.nodes[index].line, arena.nodes[index].column, actual, inout evidence);
          expectedError = copy actual;
        }
        try requireExpressionSyntaxType(
          module,
          modules,
          moduleIndex,
          expression,
          expectedError,
          actual,
          bindings
        );
        try consumeOwnedExpressionSyntax(
          module,
          modules,
          moduleIndex,
          expression,
          expectedError,
          inout bindings
        );
      }
      none => {}
    }
    return false;
  }
  if (kind == StatementKind.yieldStatement) {
    try requireNoSharedLoopAtSuspension(module, bindings, "yield", arena.nodes[index].line, arena.nodes[index].column);
    const expectedYield = valueBindingType(bindings, "__z_native_yield_type");
    match (in arena.nodes[index].expression) {
      some(expression) => {
        const actual = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          expectedYield,
          inout bindings,
          inout evidence
        );
        if (expectedYield.byteLength > 0) {
          try requireExpressionSyntaxType(
            module,
            modules,
            moduleIndex,
            expression,
            expectedYield,
            actual,
            bindings
          );
        }
        try consumeOwnedExpressionSyntax(
          module,
          modules,
          moduleIndex,
          expression,
          expectedYield,
          inout bindings
        );
      }
      none => {}
    }
    return true;
  }
  if (
    kind == StatementKind.expressionStatement
    || kind == StatementKind.matchStatement
  ) {
    match (in arena.nodes[index].expression) {
      some(expression) => {
        const expressionType = try inferExpressionType(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          inout bindings,
          inout evidence
        );
        if (expressionType == "__z_never") return false;
        if (kind == StatementKind.expressionStatement) {
          // A task statement transfers the child to the enclosing structured
          // scope. It does not discard the child's lifetime or skip its join.
          let scopeOwnsTask = false;
          match (in expression.tree) {
            some(tree) => scopeOwnsTask = tree.nodes[tree.root].kind == ExpressionKind.spawnExpression
              || (tree.nodes[tree.root].kind == ExpressionKind.executorPlacementExpression
                && tree.nodes[tree.root].value == "spawn");
            none => {}
          }
          let visiting = Array<String>();
          if (!scopeOwnsTask && typeRequiresOwnedBinding(modules, moduleIndex, expressionType, visiting)) {
            // A checked superclass initializer transfers its result into this;
            // the constructor's expression statement does not discard it.
            let initializesReceiver = false;
            if (valueBindingType(bindings, "__z_native_function_name") == "constructor") {
              match (in expression.tree) {
                some(tree) => {
                  const root = view tree.nodes[tree.root];
                  if (root.kind == ExpressionKind.callExpression) {
                    for (const call of evidence.callResolutions) {
                      if (call.offset == root.offset && call.kind == "objcSuperInitializer") {
                        initializesReceiver = true;
                      }
                    }
                  }
                }
                none => {}
              }
            }
            if (!initializesReceiver) {
              throw resolutionError(
                ModuleResolveErrorKind.typeMismatch,
                module.path,
                "an ownership-bearing value must be bound or transferred; it cannot be discarded",
                arena.nodes[index].line,
                arena.nodes[index].column
              );
            }
          }
        }
      }
      none => {}
    }
    return true;
  }
  if (kind == StatementKind.selectStatement && !selectHasTarget(bindings)) {
    // A block's final `select` is its value and never reaches here; this one
    // has no value loop, placed block, or async scope value to leave.
    throw resolutionError(
      ModuleResolveErrorKind.typeMismatch,
      module.path,
      "select requires an enclosing value-producing block",
      arena.nodes[index].line,
      arena.nodes[index].column
    );
  }
  if (kind == StatementKind.returnStatement || kind == StatementKind.selectStatement) {
    match (in arena.nodes[index].expression) {
      some(expression) => {
        let contextualExpected = "";
        let infersPlacedResult = false;
        if (kind == StatementKind.returnStatement) {
          contextualExpected = expectedReturn.copyBytes(0, expectedReturn.byteLength);
        } else {
          const placedResult = `${index}`;
          const marker = placedResultSelectBindingName();
          infersPlacedResult = valueBindingType(bindings, marker) == placedResult;
          if (!infersPlacedResult) {
            const selectBinding = loopSelectTypeBindingName();
            contextualExpected = valueBindingType(bindings, selectBinding);
          }
        }
        const actual = try inferExpressionTypeExpected(
          module,
          modules,
          moduleIndex,
          arena,
          expression,
          contextualExpected,
          inout bindings,
          inout evidence
        );
        if (infersPlacedResult) {
          const selectBinding = loopSelectTypeBindingName();
          setValueBindingType(inout bindings, selectBinding, actual);
        }
        if (kind == StatementKind.selectStatement) {
          recordValueResolutionAt(modules, moduleIndex, arena.nodes[index].offset,
            arena.nodes[index].line, arena.nodes[index].column, actual, inout evidence);
        }
        if (
          kind == StatementKind.returnStatement
          && typeIsRetainedParameterViewAggregate(
            modules,
            moduleIndex,
            contextualExpected
          )
        ) try validateRetainedParameterViewAggregateReturn(
          module,
          modules,
          moduleIndex,
          expression,
          contextualExpected,
          bindings
        );
        if (
          kind == StatementKind.returnStatement
          && typeIsBorrowedForeignResource(modules, moduleIndex, actual)
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            "a borrowed native resource cannot be returned from Z code",
            arena.nodes[index].line,
            arena.nodes[index].column
          );
        }
        if (
          (kind == StatementKind.returnStatement && expectedReturn.byteLength > 0)
          || (kind == StatementKind.selectStatement && contextualExpected.byteLength > 0)
        ) {
          let acceptsBorrowedView = false;
          let returningView = false;
          if (
            kind == StatementKind.returnStatement
            && stringStartsWith(contextualExpected, "view ")
          ) {
            const target = contextualExpected.copyBytes(
              5,
              contextualExpected.byteLength
            );
            let actualTarget = actual.copyBytes(0, actual.byteLength);
            if (stringStartsWith(actualTarget, "view ")) {
              actualTarget = actualTarget.copyBytes(5, actualTarget.byteLength);
            }
            if (target == "String" && actualTarget == "String") {
              match (in expression.tree) {
                some(tree) => try requireReturnedTextOwner(module, modules, moduleIndex, tree, bindings);
                none => {}
              }
              returningView = true;
              acceptsBorrowedView = true;
            } else if (equivalentTypes(modules, moduleIndex, target, actualTarget)) {
              returningView = true;
              match (in expression.tree) {
                some(tree) => {
                  const root = tree.root;
                  const expressionKind = tree.nodes[root].kind;
                  const owner = expressionStorageRootName(tree, root);
                  const callOwner = expressionViewOrigin(
                    bindings,
                    tree.nodes[root].offset
                  );
                  const ownerViewOwner = valueBindingViewOwner(
                    bindings,
                    owner
                  );
                  const callOwnerViewOwner = valueBindingViewOwner(
                    bindings,
                    callOwner
                  );
                  if (
                    (
                      expressionKind == ExpressionKind.identifierExpression
                      || expressionKind == ExpressionKind.memberExpression
                      || expressionKind == ExpressionKind.indexExpression
                    )
                    && valueBindingIsBorrowed(bindings, owner)
                    && !valueBindingIsMutable(bindings, owner)
                    && !valueBindingIsMatchBorrowed(bindings, owner)
                    && ownerViewOwner.byteLength == 0
                  ) acceptsBorrowedView = true;
                  else if (
                    callOwner.byteLength > 0
                    && valueBindingIsBorrowed(bindings, callOwner)
                    && !valueBindingIsMutable(bindings, callOwner)
                    && !valueBindingIsMatchBorrowed(bindings, callOwner)
                    && callOwnerViewOwner.byteLength == 0
                  ) acceptsBorrowedView = true;
                }
                none => {}
              }
            }
          }
          if (
            kind == StatementKind.returnStatement
            && !stringStartsWith(contextualExpected, "view ")
            && typeIsDirectViewResult(contextualExpected)
          ) {
            match (in expression.tree) {
              some(tree) => try requireOptionalViewReturnProvenance(module, tree, bindings);
              none => {}
            }
          }
          if (returningView && !acceptsBorrowedView) {
            throw resolutionError(
              ModuleResolveErrorKind.typeMismatch,
              module.path,
              "a parameter-provenanced view must return an immutable input, one of its fields, or one of its indexed elements",
              arena.nodes[index].line,
              arena.nodes[index].column
            );
          }
          if (!acceptsBorrowedView) {
            try requireExpressionSyntaxType(
              module,
              modules,
              moduleIndex,
              expression,
              contextualExpected,
              actual,
              bindings
            );
          }
        }
        let consumedType = actual.copyBytes(0, actual.byteLength);
        if (contextualExpected.byteLength > 0) {
          consumedType = contextualExpected.copyBytes(0, contextualExpected.byteLength);
        }
        try consumeOwnedExpressionSyntax(
          module,
          modules,
          moduleIndex,
          expression,
          consumedType,
          inout bindings
        );
      }
      none => {
        if (kind == StatementKind.returnStatement && expectedReturn != "void") {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `expected ${expectedReturn}, found void`,
            arena.nodes[index].line,
            arena.nodes[index].column
          );
        }
      }
    }
    if (kind == StatementKind.returnStatement) {
      try requireInitializedOutputParameters(
        module,
        arena.nodes[index].line,
        arena.nodes[index].column,
        bindings
      );
    }
    return false;
  }
  if (kind == StatementKind.ifStatement) {
    const firstFailure = evidence.report.failures;
    try inferStatementCondition(module, modules, moduleIndex, arena, index, inout bindings, inout evidence);
    if (arena.nodes[index].compileTime) evidence.compileTimeBranches = true;
    let thenBindings = copyValueBindings(bindings);
    let elseBindings = copyValueBindings(bindings);
    markRegionControlFlow(inout thenBindings, "branch");
    markRegionControlFlow(inout elseBindings, "branch");
    match (in arena.nodes[index].expression) {
      some(condition) => match (in condition.tree) {
        some(tree) => {
          const root = tree.root;
          narrowCondition(
            tree,
            root,
            true,
            inout thenBindings
          );
          narrowCondition(
            tree,
            root,
            false,
            inout elseBindings
          );
        }
        none => {}
      }
      none => {}
    }
    if (evidence.report.failures > firstFailure) {
      // What a condition with an error proves about a local is not known.
      distrustNarrowing(bindings, inout thenBindings);
      distrustNarrowing(bindings, inout elseBindings);
    }
    let thenContinues = true;
    let elseContinues = true;
    if (statementChildren.length > 0) endViewsOnLeaving(arena, statementChildren[0], inout thenBindings);
    if (statementChildren.length > 1) endViewsOnLeaving(arena, statementChildren[1], inout elseBindings);
    if (statementChildren.length > 0) {
      thenContinues = try inferStatement(
        module,
        modules,
        moduleIndex,
        arena,
        statementChildren[0],
        inout thenBindings,
        inout evidence,
        expectedReturn
      );
    }
    if (statementChildren.length > 1) {
      elseContinues = try inferStatement(
        module,
        modules,
        moduleIndex,
        arena,
        statementChildren[1],
        inout elseBindings,
        inout evidence,
        expectedReturn
      );
    }
    if (thenContinues && elseContinues) {
      mergeBindingFlowStates(
        inout bindings,
        thenBindings,
        elseBindings
      );
      // A branch that breaks or continues still hands its flow states to
      // the loop through this merge, but the statements after the `if` run
      // only on the other path, so that path's narrowed types hold here.
      const thenLeaves = statementChildren.length > 0 && statementLeavesBlock(arena, statementChildren[0]);
      const elseLeaves = statementChildren.length > 1 && statementLeavesBlock(arena, statementChildren[1]);
      if (thenLeaves && !elseLeaves) copyBindingNarrowing(inout bindings, elseBindings);
      else if (elseLeaves && !thenLeaves) copyBindingNarrowing(inout bindings, thenBindings);
    } else if (thenContinues) {
      copyBindingFlowStates(inout bindings, thenBindings);
    } else if (elseContinues) {
      copyBindingFlowStates(inout bindings, elseBindings);
    }
    if (thenContinues || elseContinues) {
      try requireSettledRegionProvenance(
        module,
        bindings,
        arena.nodes[index].line,
        arena.nodes[index].column
      );
    }
    return thenContinues || elseContinues;
  }
  if (kind == StatementKind.whileStatement) {
    const loopEntry = copyValueBindings(bindings);
    try inferStatementCondition(module, modules, moduleIndex, arena, index, inout bindings, inout evidence);
    const beforeLoop = copyValueBindings(bindings);
    let loopBindings = copyValueBindings(bindings);
    preserveViewBindings(2, inout loopBindings);
    markRegionControlFlow(inout loopBindings, "loop");
    const bodyEntry = copyValueBindings(loopBindings);
    const firstExit = evidence.loopExits.length;
    const loopContinues = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      statementChildren,
      inout loopBindings,
      inout evidence,
      expectedReturn
    );
    const exits = takeLoopExits(inout evidence, firstExit);
    if (loopContinues) {
      mergeBindingFlowStates(
        inout bindings,
        beforeLoop,
        loopBindings
      );
    } else {
      copyBindingFlowStates(inout bindings, beforeLoop);
    }
    joinLoopExits(inout bindings, exits);
    // A later iteration tests the condition again, from where the one before
    // it went around.
    let iteration = copyValueBindings(loopEntry);
    let again = joinLoopRestart(inout iteration, exits, loopContinues, loopBindings);
    while (again) {
      let tested = copyValueBindings(iteration);
      let testEvidence = emptySemanticEvidence();
      try inferStatementCondition(module, modules, moduleIndex, arena, index, inout tested, inout testEvidence);
      joinBindingFlowStates(inout bindings, tested);
      again = try checkLaterLoopIteration(module, modules, moduleIndex, arena, statementChildren, bodyEntry,
        tested, expectedReturn, inout iteration, inout bindings);
    }
    return true;
  }
  if (
    kind == StatementKind.forStatement
    || kind == StatementKind.forAwaitStatement
    || kind == StatementKind.forTryAwaitStatement
  ) {
    // The loop's own failure path completes the function. Until it can fail
    // a scope instead, it has no place inside an attempted one.
    const loopError = valueBindingType(bindings, "__z_native_error_type");
    if (kind == StatementKind.forTryAwaitStatement && inferredScopeErrorOffset(loopError) != 0) {
      throw codedModuleResolutionError(
        ModuleResolveErrorKind.unsupportedLowering, "Z1000", module.path,
        "`for try await` inside an attempted scope is not executable in the native compiler yet; step the stream with `try await stream.next()`",
        arena.nodes[index].line, arena.nodes[index].column, 3
      );
    }
    const beforeLoop = copyValueBindings(bindings);
    let loopBindings = copyValueBindings(bindings);
    preserveViewBindings(2, inout loopBindings);
    markRegionControlFlow(inout loopBindings, "loop");
    const declared = loopBindings.length;
    const firstFailure = evidence.report.failures;
    const known = statementErrorIsKnown(arena, index, true, bindings, evidence.report);
    match (attempt checkLoopHeader(module, modules, moduleIndex, arena, index, inout bindings, inout loopBindings,
      inout evidence)) {
      success => {
        if (known || evidence.report.failures > firstFailure) markFailed(declared, inout loopBindings);
      }
      failure(error) => {
        try reportError(error, known, firstFailure, inout evidence);
        while (loopBindings.length > declared) { const dropped = loopBindings.pop(); }
        declareFailedNames(arena, index, inout loopBindings);
      }
    }
    const bodyEntry = copyValueBindings(loopBindings);
    const firstExit = evidence.loopExits.length;
    const loopContinues = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      statementChildren,
      inout loopBindings,
      inout evidence,
      expectedReturn
    );
    const exits = takeLoopExits(inout evidence, firstExit);
    if (loopContinues) {
      mergeBindingFlowStates(
        inout bindings,
        beforeLoop,
        loopBindings
      );
    } else {
      copyBindingFlowStates(inout bindings, beforeLoop);
    }
    joinLoopExits(inout bindings, exits);
    let iteration = copyValueBindings(beforeLoop);
    let again = joinLoopRestart(inout iteration, exits, loopContinues, loopBindings);
    while (again) {
      const tested = copyValueBindings(iteration);
      again = try checkLaterLoopIteration(module, modules, moduleIndex, arena, statementChildren, bodyEntry,
        tested, expectedReturn, inout iteration, inout bindings);
    }
    return true;
  }
  if (kind == StatementKind.asyncScopeStatement) {
    const asyncContext = valueBindingType(bindings, "__z_native_async_context");
    if (asyncContext.byteLength == 0) {
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0703", module.path,
        "async scope requires an enclosing async function",
        arena.nodes[index].line, arena.nodes[index].column, 1);
    }
    let scopeBindings = copyValueBindings(bindings);
    openTaskLoanScope(inout scopeBindings);
    if (arena.nodes[index].name.byteLength > 0) {
      // The handle is a binding of the function's: it may not repeat one in view.
      const visible = valueBindingType(bindings, arena.nodes[index].name);
      if (visible.byteLength > 0) {
        throw moduleResolutionError(ModuleResolveErrorKind.duplicateBinding, module.path,
          `duplicate local "${arena.nodes[index].name}"`,
          arena.nodes[index].nameLine, arena.nodes[index].nameColumn);
      }
      addValueBinding(inout scopeBindings, arena.nodes[index].name, "TaskScope");
    }
    const scopeContinues = try inferStatementSequence(
      module,
      modules,
      moduleIndex,
      arena,
      statementChildren,
      inout scopeBindings,
      inout evidence,
      expectedReturn
    );
    if (scopeContinues) copyBindingFlowStates(inout bindings, scopeBindings);
    return scopeContinues;
  }
  if (kind == StatementKind.breakStatement || kind == StatementKind.continueStatement) {
    // These bindings reach the loop's exit or its next iteration, and not the
    // statement after this one.
    evidence.loopExits.push(NativeLoopExit({
      continuing: kind == StatementKind.continueStatement,
      bindings: copyValueBindings(bindings),
    }));
    return false;
  }
  let nestedBindings = copyValueBindings(bindings);
  if (kind == StatementKind.unsafeStatement) {
    addValueBinding(inout nestedBindings, "__z_native_unsafe_context", "true");
  }
  const nestedContinues = try inferStatementSequence(
    module,
    modules,
    moduleIndex,
    arena,
    statementChildren,
    inout nestedBindings,
    inout evidence,
    expectedReturn
  );
  if (nestedContinues) copyBindingFlowStates(inout bindings, nestedBindings);
  return nestedContinues;
}

// Checks what a `for` loop iterates over and declares its names in the
// bindings its body starts with.
function checkLoopHeader(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout loopBindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const kind = arena.nodes[index].kind;
  let elementType = "";
  let iterableType = "";
  match (in arena.nodes[index].expression) {
    some(iterable) => {
      iterableType = try inferExpressionType(module, modules, moduleIndex, arena, iterable, inout bindings, inout evidence);
      elementType = iterationElementType(iterableType);
      // The collection stays borrowed for the complete iteration body, even
      // when an individual scalar element is copied into its loop binding.
      if (collectionHasLength(iterableType)) {
        match (in iterable.tree) {
          some(tree) => {
            const rootIndex = tree.root;
            const root = expressionStorageRootName(tree, rootIndex);
            if (root.byteLength > 0) {
              borrowValueBindingInPlace(inout loopBindings, root);
              markVariableInUse(inout loopBindings, root, "loop");
            }
            let shared = false;
            const placeType = storagePlaceType(module, modules, moduleIndex, tree, rootIndex, bindings, inout shared);
            const asyncContext = valueBindingType(bindings, "__z_native_async_context");
            if (shared && root.byteLength > 0 && asyncContext.byteLength > 0) {
              addValueBinding(inout loopBindings, sharedLoopRootBinding, root);
            }
          }
          none => {}
        }
      }
    }
    none => {}
  }
  let steppedLoop = false;
  if (kind == StatementKind.forStatement) {
    const stepped = try iteratorLoopElementType(module, modules, moduleIndex, arena, index, iterableType,
      bindings, inout evidence);
    if (stepped.byteLength > 0) {
      elementType = move stepped;
      steppedLoop = true;
    }
  }
  if (arena.nodes[index].name.byteLength > 0) {
    try requireFreshLocal(module, loopBindings, arena.nodes[index].name,
      arena.nodes[index].nameLine, arena.nodes[index].nameColumn);
    if (iterationBindingIsBorrowed(modules, moduleIndex, iterableType, elementType, false)) {
      addBorrowedValueBinding(inout loopBindings, arena.nodes[index].name, elementType, false);
    } else {
      addValueBinding(inout loopBindings, arena.nodes[index].name, elementType);
    }
    if (elementType.byteLength > 0) {
      const bindingName = arena.nodes[index].name.copyBytes(
        0,
        arena.nodes[index].name.byteLength
      );
      const bindingOffset = arena.nodes[index].nameOffset;
      const bindingLine = arena.nodes[index].nameLine;
      const bindingColumn = arena.nodes[index].nameColumn;
      recordBindingResolution(
        modules,
        moduleIndex,
        bindingOffset,
        bindingLine,
        bindingColumn,
        bindingName,
        false,
        elementType,
        inout evidence
      );
    }
  }
  let entry: usize = 0;
  for (const binding of arena.nodes[index].objectBindings) {
    const elementField = try patternFieldType(module, modules, moduleIndex, bindings,
      arena.nodes[index].objectBindings, entry, elementType);
    entry = entry + 1;
    const fieldType = elementField.byteLength > 0 ? copy elementField : iterationObjectFieldType(
      modules,
      moduleIndex,
      iterableType,
      binding.fieldName
    );
    // A pattern names fields of a struct element. Stage 0 has both rules,
    // in these words.
    if (kind == StatementKind.forStatement && !steppedLoop && fieldType.byteLength == 0
      && elementType.byteLength > 0) {
      if (!typeIsAggregate(module, modules, moduleIndex, elementType)) {
        throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
          `object iteration pattern requires struct elements, found ${elementType}`,
          arena.nodes[index].line, arena.nodes[index].column, 3);
      }
      throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0220", module.path,
        `${elementType} has no field "${binding.fieldName}"`,
        binding.fieldLine, binding.fieldColumn, binding.fieldName.byteLength);
    }
    try requireFreshLocal(module, loopBindings, binding.bindingName, binding.bindingLine, binding.bindingColumn);
    if (iterationBindingIsBorrowed(modules, moduleIndex, iterableType, fieldType, true)) {
      addBorrowedValueBinding(inout loopBindings, binding.bindingName, fieldType, false);
    } else {
      addValueBinding(inout loopBindings, binding.bindingName, fieldType);
    }
    if (fieldType.byteLength > 0) {
      const bindingName = binding.bindingName.copyBytes(
        0,
        binding.bindingName.byteLength
      );
      recordBindingResolution(
        modules,
        moduleIndex,
        binding.bindingOffset,
        binding.bindingLine,
        binding.bindingColumn,
        bindingName,
        false,
        fieldType,
        inout evidence
      );
    }
  }
}

function expressionUsesBinding(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in name: String
): boolean {
  return usesBindingBeside(arena, tree, index, tree.nodes.length, name);
}

// Whether the expression uses a binding outside of the part at `besides`.
function usesBindingBeside(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  besides: usize,
  in name: String
): boolean {
  if (index == besides) return false;
  if (
    (
      tree.nodes[index].kind == ExpressionKind.identifierExpression
      || tree.nodes[index].kind == ExpressionKind.argumentBindingExpression
      || tree.nodes[index].kind == ExpressionKind.argumentReferenceExpression
    )
    && identifierLookupName(tree.nodes[index].value) == name
  ) return true;
  for (const child of tree.nodes[index].children) {
    if (usesBindingBeside(arena, tree, child, besides, name)) return true;
  }
  for (const statement of tree.nodes[index].statements) {
    if (statementUsesBinding(arena, statement, name)) return true;
  }
  return false;
}

// Whether the expression uses a local whose declaration has an error.
function usesFailedBinding(
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in bindings: Array<NativeValueBinding>
): boolean {
  for (const binding of bindings) {
    if (binding.failed && expressionUsesBinding(arena, tree, index, binding.name)) return true;
  }
  return false;
}

function statementUsesBinding(
  in arena: StatementArena,
  index: usize,
  in name: String
): boolean {
  match (in arena.nodes[index].expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (expressionUsesBinding(arena, tree, root, name)) return true;
      }
      none => {}
    }
    none => {}
  }
  match (in arena.nodes[index].secondExpression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = tree.root;
        if (expressionUsesBinding(arena, tree, root, name)) return true;
      }
      none => {}
    }
    none => {}
  }
  for (const child of arena.nodes[index].children) {
    if (statementUsesBinding(arena, child, name)) return true;
  }
  return false;
}

// A position the parser kept in a node label.
function decimalLabel(in text: String): usize {
  let value: usize = 0;
  let index: usize = 0;
  while (index < text.byteLength) {
    const digit = text.byteAt(index);
    if (digit < 48 || digit > 57) return value;
    value = value * 10 + usize(digit - 48);
    index = index + 1;
  }
  return value;
}

// `const v = if (c) { return 1; } else { return 2; };`: no path gives the
// binding a value. Stage 0 has the same rule.
function rejectNeverBinding(in module: ParsedModule, in arena: StatementArena, index: usize): void throws ModuleResolveError {
  match (in arena.nodes[index].expression) {
    some(expression) => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "cannot bind a value from an expression that never produces one", expression.line, expression.column);
    none => {}
  }
}

// A `for` loop borrows the collection it reads for the whole loop, so the
// collection has to be in storage: a binding, or a field or element of one.
// Stage 0 has the same rule. Without it a collection a call returns reached
// C as the address of a temporary.
function requireStoredCollection(
  in module: ParsedModule,
  in tree: ExpressionTree,
  node: usize,
  in iterableType: String
): void throws ModuleResolveError {
  if (!collectionHasLength(iterableType)) return;
  const stored = expressionStorageRootName(tree, node);
  if (stored.byteLength > 0) return;
  // A `match` value or a propagated call runs ahead of the loop into a
  // local of its own, so the loop reads storage (native runs these two;
  // Stage 0 has no place for them).
  if (tree.nodes[node].kind == ExpressionKind.matchExpression
    || tree.nodes[node].kind == ExpressionKind.tryExpression) return;
  throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0310", module.path,
    "for...of requires stored collection storage in the initial iteration tier",
    tree.nodes[node].line, tree.nodes[node].column, 1);
}

// A `for` loop over a value whose type implements `Iterator<T>` steps it with
// `next(inout this): Option<T>` until `none`. Returns T, or "" for any other
// iterable. The rules are Stage 0's: stored iterator storage is stepped only
// through an explicit `inout`, a value iterator must be in `let` storage (a
// class's state is behind its handle), and a temporary is not `inout`. In a
// generic body the iterator may be a type parameter that `Iterator<T>` bounds.
function iteratorLoopElementType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  in iterableType: String,
  in bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  let element = iteratorElementType(modules, moduleIndex, iterableType);
  if (element.byteLength == 0) element = boundIteratorElementType(modules, moduleIndex, bindings, iterableType);
  // The body wrote `inout` for the bound, and in this instance a generator
  // meets it.
  if (element.byteLength == 0 && arena.nodes[index].mutableBinding && checksInstance(bindings)) {
    element = generatorIteratorElement(iterableType);
  }
  match (in arena.nodes[index].expression) {
    some(iterable) => match (in iterable.tree) {
      some(tree) => {
        const line = tree.nodes[tree.root].line;
        const column = tree.nodes[tree.root].column;
        if (element.byteLength == 0) {
          if (arena.nodes[index].mutableBinding && iterableType.byteLength > 0) {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0311", module.path,
              `for...of inout requires an Iterator<T>, found ${iterableType}`, line, column, 1);
          }
          try requireStoredCollection(module, tree, tree.root, iterableType);
          return "";
        }
        const steps = overloadedMethodShapes(modules, moduleIndex, iterableType, "next", false);
        for (const method of steps) {
          if (method.signature.parameterTypes.length == 0 && method.signature.typeParameters.length == 0) {
            evidence.overloadedIteratorSteps.add(arena.nodes[index].offset);
          }
        }
        const stored = expressionStorageRootName(tree, tree.root);
        if (stored.byteLength == 0) {
          if (arena.nodes[index].mutableBinding) {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0311", module.path,
              "inout iteration requires named iterator storage", line, column, 1);
          }
        } else {
          if (!arena.nodes[index].mutableBinding) {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0311", module.path,
              `stored iterator "${stored}" requires explicit inout iteration`, line, column, stored.byteLength);
          }
          let mutableStorage = false;
          for (const binding of bindings) {
            if (binding.name == stored) mutableStorage = binding.mutableBinding;
          }
          const classIterator = match (inferredTypeSymbolLocation(modules, moduleIndex, iterableType)) {
            some(location) => modules[location.moduleIndex].symbols[location.symbolIndex].kind
              == ModuleSymbolKind.classSymbol;
            none => false;
          };
          if (!mutableStorage && !classIterator) {
            throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0311", module.path,
              `iterator "${stored}" requires mutable let storage`, line, column, stored.byteLength);
          }
        }
        recordValueResolutionAt(modules, moduleIndex, iteratorStepKey(arena.nodes[index].offset),
          arena.nodes[index].line, arena.nodes[index].column, `Option<${element}>`, inout evidence);
      }
      none => {}
    }
    none => {}
  }
  return element;
}

// What a loop value's `select` statements are checked against: the binding's
// annotation, else the type its `else` block gives. An `else` block that only
// returns or throws gives none, and then the body's own values decide.
function loopSelectExpectation(in elseType: String, in expectedType: String): String {
  if (expectedType.byteLength > 0) return copy expectedType;
  if (elseType == "__z_never") return "";
  return copy elseType;
}

// A value block whose statement at `position` never continues: a `select`
// there ends the block with statements still after it, which is an error;
// anything else (every branch selected, or returned) leaves the type to the
// selects before it.
function valueBlockLeftEarly(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in statements: Array<usize>,
  position: usize,
  in expectedType: String,
  in evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  try validateSelectEndsBlock(module, arena, statements, true);
  let reached = Array<usize>();
  let index: usize = 0;
  while (index <= position) {
    reached.push(statements[index]);
    index = index + 1;
  }
  // No select among them: every path left the function.
  let selected = "";
  try unifyLoopValueSelects(module, modules, moduleIndex, arena, reached, evidence, inout selected);
  if (selected.byteLength == 0) return "__z_never";
  if (expectedType.byteLength > 0) return copy expectedType;
  return selected;
}

// Whether control never runs past a statement: it selects, returns, throws,
// breaks, or continues, or every branch of it does.
function statementLeavesBlock(in arena: StatementArena, index: usize): boolean {
  const kind = arena.nodes[index].kind;
  if (kind == StatementKind.selectStatement || kind == StatementKind.returnStatement
    || kind == StatementKind.throwStatement || kind == StatementKind.breakStatement
    || kind == StatementKind.continueStatement) return true;
  if (kind == StatementKind.blockStatement) {
    if (arena.nodes[index].children.length == 0) return false;
    return statementLeavesBlock(arena, arena.nodes[index].children[arena.nodes[index].children.length - 1]);
  }
  if (kind == StatementKind.ifStatement) {
    if (arena.nodes[index].children.length < 2) return false;
    return statementLeavesBlock(arena, arena.nodes[index].children[0])
      && statementLeavesBlock(arena, arena.nodes[index].children[1]);
  }
  return false;
}

// The type a value block gives: the one type its last statement and the
// `select` statements before it agree on. A last statement that returns or
// throws gives none; one that just ends leaves a path with no value.
function valueBlockType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in statements: Array<usize>,
  in lastValue: String,
  in expectedType: String,
  in evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  try validateSelectEndsBlock(module, arena, statements, true);
  const last = statements[statements.length - 1];
  const lastKind = arena.nodes[last].kind;
  const givesValue = lastKind == StatementKind.selectStatement
    || lastKind == StatementKind.expressionStatement || lastKind == StatementKind.matchStatement;
  // `break` and `continue` leave the block for the loop around it.
  const leaves = lastValue == "__z_never" || (!givesValue && statementLeavesBlock(arena, last));
  if (!givesValue && !leaves && lastKind != StatementKind.blockStatement) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "a value-producing block must `select` a value on every path",
      arena.nodes[last].line, arena.nodes[last].column);
  }
  let earlier = Array<usize>();
  let index: usize = 0;
  while (index + 1 < statements.length) {
    earlier.push(statements[index]);
    index = index + 1;
  }
  // A last statement that is not itself the value may hold the selects.
  if (!givesValue) earlier.push(last);
  if (leaves || lastValue.byteLength == 0) {
    let selected = "";
    try unifyLoopValueSelects(module, modules, moduleIndex, arena, earlier, evidence, inout selected);
    if (selected.byteLength == 0) return leaves ? "__z_never" : copy lastValue;
    if (expectedType.byteLength > 0) return copy expectedType;
    return selected;
  }
  let agreed = copy lastValue;
  try unifyLoopValueSelects(module, modules, moduleIndex, arena, earlier, evidence, inout agreed);
  return copy lastValue;
}

// The type a loop value gives: all the values it can give agree on one type.
// A path that leaves the function instead gives none, as for `if` and `match`
// values. With no annotation and an `else` block that only leaves, the type
// is the one the loop's `select` statements give.
function loopValueType(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  index: usize,
  in elseType: String,
  in expectedType: String,
  in bodyStatements: Array<usize>,
  in evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  if (elseType != "__z_never") return copy elseType;
  if (expectedType.byteLength > 0) return copy expectedType;
  let selected = "";
  try unifyLoopValueSelects(module, modules, moduleIndex, arena, bodyStatements, evidence, inout selected);
  if (selected.byteLength == 0) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      "cannot bind a value from an expression that never produces one",
      tree.nodes[index].line, tree.nodes[index].column);
  }
  return selected;
}

// The one type a loop value's own `select` statements give: those in its
// blocks and branches and in the arms of a `match` statement among them.
function unifyLoopValueSelects(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in statements: Array<usize>,
  in evidence: ModuleSemanticEvidence,
  inout selected: String
): void throws ModuleResolveError {
  for (const index of statements) {
    const statement = view arena.nodes[index];
    if (statement.kind == StatementKind.selectStatement) {
      const stored = expressionResolutionIndex(evidence, statement.offset);
      if (stored >= evidence.expressionResolutions.length) continue;
      const actual = copy evidence.expressionResolutions[stored].typeName;
      if (selected.byteLength == 0) selected = move actual;
      else if (actual.byteLength > 0 && !equivalentTypes(modules, moduleIndex, selected, actual)) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `expected ${selected}, found ${actual}`, statement.line, statement.column);
      }
      continue;
    }
    if (statement.kind == StatementKind.matchStatement) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => for (const arm of tree.nodes[tree.root].children) {
            if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
            const armStatements = copyIndices(tree.nodes[arm].statements);
            try unifyLoopValueSelects(module, modules, moduleIndex, arena, armStatements, evidence, inout selected);
          }
          none => {}
        }
        none => {}
      }
    }
    const children = copyIndices(statement.children);
    try unifyLoopValueSelects(module, modules, moduleIndex, arena, children, evidence, inout selected);
  }
}

// A loop value's binding, recorded as a statement loop's is: lowering types
// the loop's element from it.
function recordLoopPatternBinding(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in tree: ExpressionTree,
  node: usize,
  in typeName: String,
  inout evidence: ModuleSemanticEvidence
): void {
  if (typeName.byteLength == 0) return;
  const bindingName = copy tree.nodes[node].value;
  recordBindingResolution(modules, moduleIndex, tree.nodes[node].offset, tree.nodes[node].line,
    tree.nodes[node].column, bindingName, false, typeName, inout evidence);
}

// A `select` leaves its value construct, so nothing may follow one in its
// block: in the construct's own blocks, branches, and loops, and in the arms
// of a `match` statement among them. `sequence` says the statements are a
// block's, which run one after another.
function validateSelectEndsBlock(
  in module: ParsedModule,
  in arena: StatementArena,
  in statements: Array<usize>,
  sequence: boolean
): void throws ModuleResolveError {
  let position: usize = 0;
  while (position < statements.length) {
    const statement = view arena.nodes[statements[position]];
    position = position + 1;
    if (statement.kind == StatementKind.selectStatement) {
      if (sequence && position < statements.length) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          "nothing may follow `select` in its block: it leaves the block",
          arena.nodes[statements[position]].line, arena.nodes[statements[position]].column);
      }
      continue;
    }
    if (statement.kind == StatementKind.matchStatement) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => for (const arm of tree.nodes[tree.root].children) {
            if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
            const armStatements = copyIndices(tree.nodes[arm].statements);
            try validateSelectEndsBlock(module, arena, armStatements, true);
          }
          none => {}
        }
        none => {}
      }
    }
    const children = copyIndices(statement.children);
    try validateSelectEndsBlock(module, arena, children,
      statement.kind == StatementKind.blockStatement || statement.kind == StatementKind.unsafeStatement);
  }
}

// A loop value's body is left only with `select`: a `break` would leave the
// loop without a value (Stage 0 has the same rule). A `break` in a statement
// loop inside it leaves that loop, and a `select` there still answers the
// loop value, which is the nearest value construct.
function validateLoopValueBody(
  in module: ParsedModule,
  in arena: StatementArena,
  in statements: Array<usize>,
  nested: boolean
): void throws ModuleResolveError {
  for (const index of statements) {
    const statement = view arena.nodes[index];
    if (statement.kind == StatementKind.breakStatement && !nested) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        "break cannot exit a value-producing loop without a value", statement.line, statement.column);
    }
    if (statement.kind == StatementKind.matchStatement) {
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => for (const arm of tree.nodes[tree.root].children) {
            if (tree.nodes[arm].kind != ExpressionKind.matchArmExpression) continue;
            const armStatements = copyIndices(tree.nodes[arm].statements);
            try validateLoopValueBody(module, arena, armStatements, nested);
          }
          none => {}
        }
        none => {}
      }
    }
    const loops = statement.kind == StatementKind.whileStatement || statement.kind == StatementKind.forStatement
      || statement.kind == StatementKind.forAwaitStatement || statement.kind == StatementKind.forTryAwaitStatement;
    const children = copyIndices(statement.children);
    try validateLoopValueBody(module, arena, children, nested || loops);
  }
}

// The `select` statements that give a value-producing `async scope` its
// value are the ones in its own blocks and branches; statements a nested
// expression owns (a closure's, another value block's) are not reached here.
// Each leaves the scope, so nothing may follow one in its block, and they
// agree on one type. `break` and `continue` may not leave the scope: it would
// have no value.
function validateScopeSelects(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in statements: Array<usize>,
  sequence: boolean,
  loopDepth: usize,
  in evidence: ModuleSemanticEvidence,
  inout value: String
): void throws ModuleResolveError {
  let position: usize = 0;
  while (position < statements.length) {
    const statement = view arena.nodes[statements[position]];
    position = position + 1;
    if (statement.kind == StatementKind.selectStatement) {
      if (sequence && position < statements.length) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "nothing may follow `select` in its block: it leaves the scope",
          arena.nodes[statements[position]].line,
          arena.nodes[statements[position]].column
        );
      }
      match (in statement.expression) {
        some(syntax) => match (in syntax.tree) {
          some(tree) => {
            const stored = expressionResolutionIndex(evidence, statement.offset);
            if (stored < evidence.expressionResolutions.length) {
              const actual = copy evidence.expressionResolutions[stored].typeName;
              if (value.byteLength == 0) value = move actual;
              else if (actual.byteLength > 0 && !equivalentTypes(modules, moduleIndex, value, actual)) {
                throw resolutionError(
                  ModuleResolveErrorKind.typeMismatch,
                  module.path,
                  `expected ${value}, found ${actual}`,
                  tree.nodes[tree.root].line,
                  tree.nodes[tree.root].column
                );
              }
            }
          }
          none => {}
        }
        none => {}
      }
      continue;
    }
    if ((statement.kind == StatementKind.breakStatement || statement.kind == StatementKind.continueStatement)
      && loopDepth == 0) {
      throw resolutionError(
        ModuleResolveErrorKind.typeMismatch,
        module.path,
        "a value-producing async scope cannot be left with `break` or `continue`",
        statement.line,
        statement.column
      );
    }
    const loops = statement.kind == StatementKind.whileStatement || statement.kind == StatementKind.forStatement
      || statement.kind == StatementKind.forAwaitStatement || statement.kind == StatementKind.forTryAwaitStatement;
    const children = copyIndices(statement.children);
    try validateScopeSelects(module, modules, moduleIndex, arena, children,
      statement.kind == StatementKind.blockStatement, loops ? loopDepth + 1 : loopDepth, evidence, inout value);
  }
}

function inferStatementSequence(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in indices: Array<usize>,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence,
  in expectedReturn: String
): boolean throws ModuleResolveError {
  let position: usize = 0;
  while (position < indices.length) {
    releaseUnusedViewBindings(arena, indices, position, 0, inout bindings);
    const index = indices[position];
    // A completion needs nothing after the statement it is in.
    if (evidence.completion.marker.byteLength > 0 && arena.nodes[index].offset > evidence.completion.offset) return true;
    // A view this sequence uses after the statement stays live through it,
    // including inside the blocks it nests, whose own sequences see only
    // their statements.
    const heldViews = holdViewsUsedAfter(arena, indices, position + 1, inout bindings);
    const continues = try inferStatement(
      module,
      modules,
      moduleIndex,
      arena,
      index,
      inout bindings,
      inout evidence,
      expectedReturn
    );
    releaseHeldViews(heldViews, inout bindings);
    if (!continues) return false;
    position = position + 1;
  }
  return true;
}

function holdViewsUsedAfter(
  in arena: StatementArena,
  in indices: Array<usize>,
  first: usize,
  inout bindings: Array<NativeValueBinding>
): Array<usize> {
  let held = Array<usize>();
  let bindingIndex: usize = 0;
  while (bindingIndex < bindings.length) {
    if (
      bindings[bindingIndex].viewOwner.byteLength > 0
      && bindings[bindingIndex].viewLive
      && bindings[bindingIndex].viewUsedPast == 0
    ) {
      let usedAfter = false;
      let remaining = first;
      while (remaining < indices.length && !usedAfter) {
        usedAfter = statementUsesBinding(arena, indices[remaining], bindings[bindingIndex].name);
        remaining = remaining + 1;
      }
      if (usedAfter) {
        bindings[bindingIndex].viewUsedPast = 1;
        held.push(bindingIndex);
      }
    }
    bindingIndex = bindingIndex + 1;
  }
  return held;
}

// The `break` and `continue` states recorded since `first`, taken off the
// stack: they belong to the loop whose body was checked from there.
function takeLoopExits(
  inout evidence: ModuleSemanticEvidence,
  first: usize
): Array<NativeLoopExit> {
  let exits = Array<NativeLoopExit>();
  while (evidence.loopExits.length > first) {
    match (evidence.loopExits.pop()) {
      some(exit) => exits.push(exit);
      none => {}
    }
  }
  return exits;
}

// A loop's `break` and `continue` states reach the state after it: a
// continue's through a later test of the condition.
function joinLoopExits(
  inout bindings: Array<NativeValueBinding>,
  in exits: Array<NativeLoopExit>
): void {
  for (const exit of exits) {
    joinBindingFlowStates(inout bindings, exit.bindings);
  }
}

// Joins what goes around a loop again, the end of its body and each
// `continue`, into where the next iteration starts, and answers whether that
// moved or initialized anything differently.
function joinLoopRestart(
  inout iteration: Array<NativeValueBinding>,
  in exits: Array<NativeLoopExit>,
  bodyContinues: boolean,
  in bodyEnd: Array<NativeValueBinding>
): boolean {
  let changed = false;
  for (const exit of exits) {
    if (exit.continuing && joinBindingOwnership(inout iteration, exit.bindings)) changed = true;
  }
  if (bodyContinues && joinBindingOwnership(inout iteration, bodyEnd)) changed = true;
  return changed;
}

// A loop's first iteration is checked from the bindings before the loop, but
// a later one starts where an iteration went around again: a value the body
// moved and did not assign again is moved there. This checks the body again
// from `bodyEntry`, the first iteration's start, with the bindings from before
// the loop owned as `tested` has them. Its evidence is thrown away: the first
// iteration recorded what lowering reads, and a later one only finds the
// errors it meets. Each state that leaves the loop joins `exit`, and each that
// goes around joins `iteration`; it answers whether that changed `iteration`.
function checkLaterLoopIteration(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in body: Array<usize>,
  in bodyEntry: Array<NativeValueBinding>,
  in tested: Array<NativeValueBinding>,
  in expectedReturn: String,
  inout iteration: Array<NativeValueBinding>,
  inout exit: Array<NativeValueBinding>
): boolean throws ModuleResolveError {
  let passBindings = copyValueBindings(bodyEntry);
  copyBindingOwnership(inout passBindings, tested, iteration.length);
  let passEvidence = emptySemanticEvidence();
  const continues = try inferStatementSequence(module, modules, moduleIndex, arena, body,
    inout passBindings, inout passEvidence, expectedReturn);
  joinLoopExits(inout exit, passEvidence.loopExits);
  if (continues) joinBindingFlowStates(inout exit, passBindings);
  return joinLoopRestart(inout iteration, passEvidence.loopExits, continues, passBindings);
}

// A later iteration of a loop value: its condition, when it has one (a
// `while`'s, at `condition`; a `for` passes the tree's length), is tested
// again, and the `else` branch runs from there when the loop is exhausted.
// Like the body, they are checked into throwaway evidence.
function checkLaterLoopValueIteration(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  in tree: ExpressionTree,
  condition: usize,
  elseIndex: usize,
  in expectedType: String,
  in body: Array<usize>,
  in bodyEntry: Array<NativeValueBinding>,
  in expectedReturn: String,
  inout iteration: Array<NativeValueBinding>,
  inout exit: Array<NativeValueBinding>
): boolean throws ModuleResolveError {
  let tested = copyValueBindings(iteration);
  let testEvidence = emptySemanticEvidence();
  if (condition < tree.nodes.length) {
    const conditionType = try inferExpressionNodeType(module, modules, moduleIndex, arena, tree, condition,
      inout tested, inout testEvidence);
  }
  let exhausted = copyValueBindings(tested);
  markRegionControlFlow(inout exhausted, "loop");
  const elseType = try inferExpressionNodeTypeExpected(module, modules, moduleIndex, arena, tree, elseIndex,
    expectedType, inout exhausted, inout testEvidence);
  joinBindingFlowStates(inout exit, exhausted);
  return try checkLaterLoopIteration(module, modules, moduleIndex, arena, body, bodyEntry, tested,
    expectedReturn, inout iteration, inout exit);
}

function distrustNarrowing(in declared: Array<NativeValueBinding>, inout narrowed: Array<NativeValueBinding>): void {
  let index: usize = 0;
  while (index < declared.length) {
    if (narrowed[index].typeName != declared[index].typeName) narrowed[index].failed = true;
    index = index + 1;
  }
}

// Checks the boolean condition of an `if` or `while` statement. An error in it
// leaves the body to be checked all the same.
function inferStatementCondition(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const firstFailure = evidence.report.failures;
  match (attempt checkStatementCondition(module, modules, moduleIndex, arena, index, inout bindings, inout evidence)) {
    success => {}
    failure(error) => {
      const known = statementErrorIsKnown(arena, index, true, bindings, evidence.report);
      try reportError(error, known, firstFailure, inout evidence);
    }
  }
}

function checkStatementCondition(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in arena: StatementArena,
  index: usize,
  inout bindings: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  match (in arena.nodes[index].expression) {
    some(condition) => {
      const actual = try inferExpressionType(module, modules, moduleIndex, arena, condition, inout bindings, inout evidence);
      if (actual.byteLength > 0) {
        try requireExpressionSyntaxType(
          module,
          modules,
          moduleIndex,
          condition,
          "boolean",
          actual,
          bindings
        );
      }
      if (!arena.nodes[index].compileTime) return;
      match (in condition.tree) {
        some(tree) => try requireCompileTimeCondition(module, modules, moduleIndex, tree, tree.root, bindings);
        none => {}
      }
    }
    none => {}
  }
}

// Keeps the views from outside a body live through it: the next pass of a
// loop, the next call of a closure, or the rest of the expression that the
// body is in may use them.
function preserveViewBindings(past: usize, inout bindings: Array<NativeValueBinding>): void {
  let index: usize = 0;
  while (index < bindings.length) {
    if (bindings[index].viewOwner.byteLength > 0 && bindings[index].viewLive && bindings[index].viewUsedPast < past) {
      bindings[index].viewUsedPast = past;
    }
    index = index + 1;
  }
}

function releaseUnusedViewBindings(
  in arena: StatementArena,
  in indices: Array<usize>,
  position: usize,
  firstBindingIndex: usize,
  inout bindings: Array<NativeValueBinding>
): void {
  let bindingIndex = firstBindingIndex;
  while (bindingIndex < bindings.length) {
    if (
      bindings[bindingIndex].viewOwner.byteLength > 0
    ) {
      let usedLater = bindings[bindingIndex].viewUsedPast > 0;
      let remaining = position;
      while (remaining < indices.length && !usedLater) {
        usedLater = statementUsesBinding(
          arena,
          indices[remaining],
          bindings[bindingIndex].name
        );
        remaining = remaining + 1;
      }
      bindings[bindingIndex].viewLive = usedLater;
    }
    bindingIndex = bindingIndex + 1;
  }
}

function inferFunctionExpressions(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in ownerType: String,
  in ownerExecutorAffinity: String,
  in inheritedTypeParameters: Array<TypeParameter>,
  in instanceArguments: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let bindings = functionValueBindings(declaration.parameters);
  const bodyReturnType = prepareFunctionBindings(
    declaration,
    ownerType,
    ownerExecutorAffinity,
    inheritedTypeParameters,
    inout bindings
  );
  for (const argument of instanceArguments) { bindings.push(copy argument); }
  for (const parameter of declaration.parameters) {
    if (typeIsClassReference(module, modules, moduleIndex, parameter.type.name)) {
      setValueBindingClassAlias(
        inout bindings,
        parameter.name,
        localClassAliasIdentity(parameter.offset)
      );
    }
  }
  if (
    ownerType.byteLength > 0
    && typeIsClassReference(module, modules, moduleIndex, ownerType)
  ) setValueBindingClassAlias(
    inout bindings,
    "this",
    localClassAliasIdentity(declaration.offset)
  );
  const nativeBase = nativeObjCSubclassBase(modules, moduleIndex, ownerType);
  if (!declaration.staticMethod && nativeBase.byteLength > 0) {
    addBorrowedValueBinding(inout bindings, "super", nativeBase, false);
    setValueBindingClassAlias(inout bindings, "super", localClassAliasIdentity(declaration.offset));
    addValueBinding(inout bindings, "__z_native_objc_subclass_base", nativeBase);
  }
  const firstFailure = evidence.report.failures;
  const continues = try inferStatementSequence(
    module,
    modules,
    moduleIndex,
    declaration.body,
    declaration.body.roots,
    inout bindings,
    inout evidence,
    bodyReturnType
  );
  if (evidence.report.failures > firstFailure) return;
  if (nativeBase.byteLength > 0 && bodyReturnType != "void" && continues) {
    throw codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0814", module.path,
      "a native override must return a value on every continuing path",
      declaration.line, declaration.column, 1);
  }
  // A raw body is native code, which initializes its `out` parameters itself.
  if (declaration.rawLanguage.byteLength == 0) try requireInitializedOutputParameters(
    module,
    declaration.line,
    declaration.column,
    bindings
  );
}

// An aggregate's constructor body, with `this` of type `ownerType`: the
// aggregate itself, or one instance of a generic aggregate.
function inferAggregateConstructor(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in aggregate: AggregateDeclaration,
  in initializer: ConstructorDeclaration,
  in ownerType: String,
  in typeParameters: Array<TypeParameter>,
  in instanceArguments: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let bindings = functionValueBindings(initializer.parameters);
  addValueBinding(inout bindings, "__z_native_function_name", "constructor");
  addValueBinding(inout bindings, "__z_native_return_type", "void");
  match (in initializer.errorType) {
    some(error) => addValueBinding(inout bindings, "__z_native_error_type", error.name);
    none => {}
  }
  addMutableValueBinding(inout bindings, "this", ownerType);
  if (aggregate.kind == DeclarationKind.classDeclaration) {
    setValueBindingClassAlias(
      inout bindings,
      "this",
      localClassAliasIdentity(initializer.offset)
    );
  }
  addValueBinding(inout bindings, "__z_native_owner_type", aggregate.name);
  addValueBinding(inout bindings, "__z_native_constructor_type", aggregate.name);
  let lifecycleExecutorAffinity = aggregate.executorAffinity.copyBytes(
    0,
    aggregate.executorAffinity.byteLength
  );
  if (lifecycleExecutorAffinity.byteLength == 0) {
    for (const field of aggregate.fields) {
      if (field.executorAffinity == "thread.main") {
        lifecycleExecutorAffinity = "thread.main";
      }
    }
  }
  if (lifecycleExecutorAffinity == "thread.main") {
    addValueBinding(
      inout bindings,
      "__z_native_executor_context",
      "thread.main"
    );
  }
  addTypeParameterBindings(inout bindings, typeParameters);
  for (const argument of instanceArguments) { bindings.push(copy argument); }
  const firstFailure = evidence.report.failures;
  try inferStatementSequence(
    module,
    modules,
    moduleIndex,
    initializer.body,
    initializer.body.roots,
    inout bindings,
    inout evidence,
    "void"
  );
  if (evidence.report.failures > firstFailure) return;
  try requireInitializedOutputParameters(
    module,
    initializer.line,
    initializer.column,
    bindings
  );
}

// An aggregate's deinit body, with `this` of type `ownerType`.
function inferAggregateDeinit(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in aggregate: AggregateDeclaration,
  in deinitializer: DeinitDeclaration,
  in ownerType: String,
  in typeParameters: Array<TypeParameter>,
  in instanceArguments: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let bindings = Array<NativeValueBinding>();
  addValueBinding(inout bindings, "__z_native_function_name", "deinit");
  addValueBinding(inout bindings, "__z_native_return_type", "void");
  // Teardown exclusively borrows initialized storage; it does not own
  // a receiver value that may be moved out of the deinitializer.
  addBorrowedValueBinding(inout bindings, "this", ownerType, true);
  if (aggregate.kind == DeclarationKind.classDeclaration) {
    setValueBindingClassAlias(
      inout bindings,
      "this",
      localClassAliasIdentity(deinitializer.offset)
    );
  }
  addValueBinding(inout bindings, "__z_native_owner_type", aggregate.name);
  let lifecycleExecutorAffinity = aggregate.executorAffinity.copyBytes(
    0,
    aggregate.executorAffinity.byteLength
  );
  if (lifecycleExecutorAffinity.byteLength == 0) {
    for (const field of aggregate.fields) {
      if (field.executorAffinity == "thread.main") {
        lifecycleExecutorAffinity = "thread.main";
      }
    }
  }
  if (lifecycleExecutorAffinity == "thread.main") {
    addValueBinding(
      inout bindings,
      "__z_native_executor_context",
      "thread.main"
    );
  }
  addTypeParameterBindings(inout bindings, typeParameters);
  for (const argument of instanceArguments) { bindings.push(copy argument); }
  try inferStatementSequence(
    module,
    modules,
    moduleIndex,
    deinitializer.body,
    deinitializer.body.roots,
    inout bindings,
    inout evidence,
    "void"
  );
}

// One instance of a generic aggregate's constructor and deinit, checked with
// its type arguments as the ordinary bodies they become.
export function checkGenericAggregateInstance(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in aggregate: AggregateDeclaration,
  in ownerType: String,
  in parameters: Array<String>,
  in arguments: Array<String>
): ModuleSemanticEvidence throws ModuleResolveError {
  let evidence = emptySemanticEvidence();
  const instanceArguments = instanceTypeArguments(parameters, arguments);
  for (const initializer of aggregate.constructors) {
    const instance = substituteConstructorDeclaration(initializer, parameters, arguments);
    try inferAggregateConstructor(module, modules, moduleIndex, aggregate, instance, ownerType,
      Array<TypeParameter>(), instanceArguments, inout evidence);
  }
  match (in aggregate.deinitializer) {
    some(deinitializer) => {
      const instance = substituteDeinitDeclaration(deinitializer, parameters, arguments);
      try inferAggregateDeinit(module, modules, moduleIndex, aggregate, instance, ownerType,
        Array<TypeParameter>(), instanceArguments, inout evidence);
    }
    none => {}
  }
  return evidence;
}

// One concrete instance of a generic function or method, checked as the
// ordinary declaration it becomes, into evidence of its own: the generic body
// was checked once with its type parameters standing for plain values, and
// this is where its moves, borrows, and copies meet the instance's types.
export function checkGenericInstance(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in ownerType: String,
  in ownerExecutorAffinity: String,
  in parameters: Array<String>,
  in arguments: Array<String>
): ModuleSemanticEvidence throws ModuleResolveError {
  const instance = substituteFunctionDeclaration(declaration, parameters, arguments);
  let evidence = emptySemanticEvidence();
  const instanceArguments = instanceTypeArguments(parameters, arguments);
  try inferFunctionExpressions(module, modules, moduleIndex, instance, ownerType, ownerExecutorAffinity,
    Array<TypeParameter>(), instanceArguments, inout evidence);
  return evidence;
}

// `dispatch while` (docs/dispatch-loop-design.md): the C emitter may lower the
// loop into one handler per arm of its match, chained by tail calls. The rules
// keep that a change of placement only, the same as Stage 0 checks them: the
// loop leaves its function only by `break`, and what it carries from one
// instruction to the next is plain data.
function requireDispatchLoopRules(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let index: usize = 0;
  while (index < declaration.body.nodes.length) {
    if (declaration.body.nodes[index].dispatchLine > 0) {
      try requireDispatchLoop(module, modules, moduleIndex, declaration, evidence, index);
    }
    index = index + 1;
  }
}

// Every statement under the one at `index`, itself included: through blocks
// and branches, and through the statements an expression holds (match arms,
// unsafe and closure bodies).
function collectNestedStatements(in body: StatementArena, index: usize, inout found: Array<usize>): void {
  found.push(index);
  for (const child of body.nodes[index].children) {
    collectNestedStatements(body, child, inout found);
  }
  collectExpressionStatements(body, body.nodes[index].expression, inout found);
  collectExpressionStatements(body, body.nodes[index].secondExpression, inout found);
}

function collectExpressionStatements(
  in body: StatementArena,
  in syntax: Option<ExpressionSyntax>,
  inout found: Array<usize>
): void {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          for (const statement of node.statements) {
            collectNestedStatements(body, statement, inout found);
          }
        }
      }
      none => {}
    }
    none => {}
  }
}

// Whether the statement at `index` sits in a closure's body.
function statementInClosure(in body: StatementArena, index: usize): boolean {
  for (const statement of body.nodes) {
    if (closureHoldsStatement(body, statement.expression, index)) return true;
    if (closureHoldsStatement(body, statement.secondExpression, index)) return true;
  }
  return false;
}

function closureHoldsStatement(in body: StatementArena, in syntax: Option<ExpressionSyntax>, index: usize): boolean {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind != ExpressionKind.closureExpression) continue;
          let inside = Array<usize>();
          for (const child of node.statements) {
            collectNestedStatements(body, child, inout inside);
          }
          for (const candidate of inside) {
            if (candidate == index) return true;
          }
        }
      }
      none => {}
    }
    none => {}
  }
  return false;
}

function dispatchLoopError(in module: ParsedModule, in summary: String, line: usize, column: usize): ModuleResolveError {
  return resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `dispatch loop: ${summary}`, line, column);
}

// What a construct inside the loop that it cannot lower is, or "".
function dispatchExpressionRejection(in syntax: Option<ExpressionSyntax>): String {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.tryExpression) return "a failure cannot propagate out of a dispatch loop";
          if (
            node.kind == ExpressionKind.awaitExpression
            || node.kind == ExpressionKind.spawnExpression
            || node.kind == ExpressionKind.executorPlacementExpression
          ) return "a dispatch loop cannot suspend or start tasks";
          if (node.kind == ExpressionKind.closureExpression) return "a closure cannot be created in a dispatch loop";
        }
      }
      none => {}
    }
    none => {}
  }
  return "";
}

// The type of `name` where the loop at `loopOffset` begins: a parameter's, or
// that of the latest binding declared before the loop; "" when none is.
function dispatchCarriedType(
  in declaration: FunctionDeclaration,
  in evidence: ModuleSemanticEvidence,
  in name: String,
  loopOffset: usize
): String {
  let found = false;
  let selectedOffset: usize = 0;
  let selectedType = "";
  for (const parameter of declaration.parameters) {
    if (parameter.name == name) {
      found = true;
      selectedOffset = parameter.offset;
      selectedType = copy parameter.type.name;
    }
  }
  for (const statement of declaration.body.nodes) {
    if (statement.name != name || statement.nameOffset >= loopOffset) continue;
    if (found && statement.nameOffset < selectedOffset) continue;
    match (in statement.typeAnnotation) {
      some(annotation) => {
        found = true;
        selectedOffset = statement.nameOffset;
        selectedType = copy annotation.name;
      }
      none => {}
    }
  }
  for (const binding of evidence.bindingResolutions) {
    if (binding.name == name && binding.offset < loopOffset && (!found || binding.offset >= selectedOffset)) {
      found = true;
      selectedOffset = binding.offset;
      selectedType = copy binding.typeName;
    }
  }
  return selectedType;
}

function dispatchPlainData(in modules: Array<ResolvedModule>, moduleIndex: usize, in typeName: String): boolean {
  let visiting = Array<String>();
  return !typeHasCleanup(modules, moduleIndex, typeName, visiting)
    && !stringStartsWith(typeName, "[")
    && !stringStartsWith(typeName, "view ")
    && !stringStartsWith(typeName, "Slice<");
}

function requireDispatchLoop(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in evidence: ModuleSemanticEvidence,
  loopIndex: usize
): void throws ModuleResolveError {
  const body = view declaration.body;
  const loop = view body.nodes[loopIndex];
  const line = loop.dispatchLine;
  const column = loop.dispatchColumn;
  if (
    declaration.asynchronous
    || stringStartsWith(declaration.returnType.name, "Generator<")
    || stringStartsWith(declaration.returnType.name, "AsyncGenerator<")
  ) {
    throw dispatchLoopError(module, "a dispatch loop cannot be in an async or generator function", line, column);
  }
  if (statementInClosure(body, loopIndex)) {
    throw dispatchLoopError(module, "a dispatch loop cannot be in a closure", line, column);
  }
  let conditionTrue = false;
  match (in loop.expression) {
    some(condition) => match (in condition.tree) {
      some(tree) => conditionTrue = tree.nodes[tree.root].kind == ExpressionKind.booleanExpression
        && tree.nodes[tree.root].value == "true";
      none => {}
    }
    none => {}
  }
  if (!conditionTrue) throw dispatchLoopError(module, "the condition must be `true`", line, column);
  const block = loop.children[0];
  const statements = copyIndices(body.nodes[block].children);
  let matchPosition = statements.length;
  let position: usize = 0;
  while (position < statements.length) {
    if (body.nodes[statements[position]].kind == StatementKind.matchStatement) {
      matchPosition = position;
      break;
    }
    position = position + 1;
  }
  if (matchPosition == statements.length) {
    throw dispatchLoopError(module, "the body needs a `match`, whose arms become the handlers", line, column);
  }
  position = 0;
  while (position < matchPosition) {
    const kind = body.nodes[statements[position]].kind;
    if (
      kind != StatementKind.variableStatement
      && kind != StatementKind.assignmentStatement
      && kind != StatementKind.expressionStatement
    ) {
      throw dispatchLoopError(module, "only declarations, assignments, and expressions may come before the `match`",
        body.nodes[statements[position]].line, body.nodes[statements[position]].column);
    }
    position = position + 1;
  }
  position = matchPosition + 1;
  while (position < statements.length) {
    if (body.nodes[statements[position]].kind == StatementKind.matchStatement) {
      throw dispatchLoopError(module, "the body has one `match` at its top level",
        body.nodes[statements[position]].line, body.nodes[statements[position]].column);
    }
    position = position + 1;
  }
  let inside = Array<usize>();
  collectNestedStatements(body, block, inout inside);
  for (const index of inside) {
    const statement = view body.nodes[index];
    if (statement.kind == StatementKind.returnStatement) {
      throw dispatchLoopError(module, "`return` cannot leave a dispatch loop", statement.line, statement.column);
    }
    if (statement.kind == StatementKind.throwStatement) {
      throw dispatchLoopError(module, "`throw` cannot leave a dispatch loop", statement.line, statement.column);
    }
    if (statement.kind == StatementKind.yieldStatement || statement.kind == StatementKind.asyncScopeStatement) {
      throw dispatchLoopError(module, "a dispatch loop cannot suspend or start tasks", statement.line, statement.column);
    }
    if (statement.kind == StatementKind.forAwaitStatement || statement.kind == StatementKind.forTryAwaitStatement) {
      throw dispatchLoopError(module, "a dispatch loop cannot suspend, or let a failure propagate out of it",
        statement.line, statement.column);
    }
    if (statement.kind == StatementKind.whileStatement && statement.dispatchLine > 0) {
      throw dispatchLoopError(module, "dispatch loops cannot nest", statement.dispatchLine, statement.dispatchColumn);
    }
    let rejection = dispatchExpressionRejection(statement.expression);
    if (rejection.byteLength == 0) rejection = dispatchExpressionRejection(statement.secondExpression);
    if (rejection.byteLength > 0) throw dispatchLoopError(module, rejection, statement.line, statement.column);
  }
  // The subject's enum, as the match analysis recorded it.
  const matchStatement = view body.nodes[statements[matchPosition]];
  let subjectPlain = false;
  match (in matchStatement.expression) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        const root = view tree.nodes[tree.root];
        for (const subject of evidence.matchSubjectTypes) {
          if (subject.offset == root.offset) subjectPlain = !subject.payloads && root.value != "in";
        }
      }
      none => {}
    }
    none => {}
  }
  if (!subjectPlain) {
    throw dispatchLoopError(module, "the `match` subject must be an enum without payloads",
      matchStatement.line, matchStatement.column);
  }
  // The prefix's locals go to the next handler.
  position = 0;
  while (position < matchPosition) {
    const statement = view body.nodes[statements[position]];
    if (statement.kind == StatementKind.variableStatement) {
      const typeName = dispatchCarriedType(declaration, evidence, statement.name, statement.nameOffset + 1);
      if (typeName.byteLength > 0 && !dispatchPlainData(modules, moduleIndex, typeName)) {
        throw dispatchLoopError(module,
          `"${statement.name}" is carried to the next handler and must be plain data, not ${typeName}`,
          statement.nameLine, statement.nameColumn);
      }
    }
    position = position + 1;
  }
  // Every local from before the loop that the loop uses travels with it.
  let declaredInside = Array<String>();
  for (const index of inside) {
    if (body.nodes[index].name.byteLength > 0) declaredInside.push(copy body.nodes[index].name);
  }
  let checked = Array<String>();
  for (const index of inside) {
    try requireDispatchCarriedSyntax(module, modules, moduleIndex, declaration, evidence, loop.offset,
      body.nodes[index].expression, declaredInside, inout checked);
    try requireDispatchCarriedSyntax(module, modules, moduleIndex, declaration, evidence, loop.offset,
      body.nodes[index].secondExpression, declaredInside, inout checked);
  }
}

// The names one expression uses from before the loop, each checked once.
function requireDispatchCarriedSyntax(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in evidence: ModuleSemanticEvidence,
  loopOffset: usize,
  in syntax: Option<ExpressionSyntax>,
  in declaredInside: Array<String>,
  inout checked: Array<String>
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        let callees = Array<boolean>();
        callees.appendRepeated(false, tree.nodes.length);
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.callExpression && node.children.length > 0) callees[node.children[0]] = true;
        }
        let nodeIndex: usize = 0;
        while (nodeIndex < tree.nodes.length) {
          const node = view tree.nodes[nodeIndex];
          const callee = callees[nodeIndex];
          nodeIndex = nodeIndex + 1;
          if (node.kind != ExpressionKind.identifierExpression || callee) continue;
          if (containsString(checked, node.value) || containsString(declaredInside, node.value)) continue;
          checked.push(copy node.value);
          if (node.value == "this") {
            if (declaration.receiverMode == ReceiverMode.move) {
              throw dispatchLoopError(module, "a receiver taken with `move this` cannot be carried through the loop",
                node.line, node.column);
            }
            continue;
          }
          for (const parameter of declaration.parameters) {
            if (parameter.name != node.value || parameter.mode == ParameterMode.value) continue;
            let mode = "in";
            if (parameter.mode == ParameterMode.inputOutput) mode = "inout";
            if (parameter.mode == ParameterMode.output) mode = "out";
            throw dispatchLoopError(module,
              `parameter "${node.value}" is \`${mode}\`; the handlers carry only values`, node.line, node.column);
          }
          const typeName = dispatchCarriedType(declaration, evidence, node.value, loopOffset);
          if (typeName.byteLength > 0 && !dispatchPlainData(modules, moduleIndex, typeName)) {
            throw dispatchLoopError(module,
              `"${node.value}" is carried through the loop and must be plain data, not ${typeName}`,
              node.line, node.column);
          }
        }
      }
      none => {}
    }
    none => {}
  }
}

// The type of a constant's value, checked with no locals in scope as `expected`
// ("" when its type isn't written).
function inferConstantValue(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: ModuleConstantDeclaration,
  in expected: String,
  inout evidence: ModuleSemanticEvidence
): String throws ModuleResolveError {
  const noStatements = StatementArena({ nodes: Array<Statement>(), roots: Array<usize>() });
  let bindings = Array<NativeValueBinding>();
  const inferred = try inferExpressionTypeExpected(module, modules, moduleIndex, noStatements,
    declaration.initializer, expected, inout bindings, inout evidence);
  if (expected.byteLength > 0) {
    try requireExpressionSyntaxType(module, modules, moduleIndex, declaration.initializer, expected, inferred, bindings);
  } else if (inferred.byteLength == 0) {
    let untyped = codedModuleResolutionError(ModuleResolveErrorKind.typeMismatch, "Z0604", module.path,
      `constant "${declaration.name}" needs a type, as its value doesn't say one`, declaration.line, declaration.column, 1);
    untyped.help = `write its type, as in const ${declaration.name}: Option<i32> = Option.none`;
    throw untyped;
  }
  return inferred;
}

// Checks that each constant's value is plain data, and gives a constant whose
// type isn't written the type of its value. One may use another of its module,
// whichever comes first.
function settleModuleConstants(
  in module: ParsedModule,
  inout modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in report: ErrorReport
): Array<DeclarationFailure> {
  let failures = Array<DeclarationFailure>();
  let waiting = Array<usize>();
  let position: usize = 0;
  while (position < module.program.constants.length) {
    const declaration = view module.program.constants[position];
    const index = position;
    position = position + 1;
    const symbolIndex = moduleSymbolIndex(modules[moduleIndex], declaration.name);
    if (symbolIndex >= modules[moduleIndex].symbols.length) continue;
    if (modules[moduleIndex].symbols[symbolIndex].compileTimeBoolean || !constantHoldsData(module, declaration)) continue;
    if (offsetIsUnresolved(report, declaration.offset)) {
      failures.push(DeclarationFailure({ offset: declaration.offset, error: followingError(module.path) }));
      continue;
    }
    match (attempt requireConstantData(module, modules, moduleIndex, declaration)) {
      success => if (modules[moduleIndex].symbols[symbolIndex].valueType.byteLength == 0) waiting.push(index);
      failure(error) => failures.push(DeclarationFailure({ offset: declaration.offset, error }));
    }
  }
  let settled = true;
  while (settled) {
    settled = false;
    let later = Array<usize>();
    for (const index of waiting) {
      const declaration = view module.program.constants[index];
      if (waitsForConstant(modules[moduleIndex], declaration)) {
        later.push(index);
        continue;
      }
      settled = true;
      let trial = emptySemanticEvidence();
      match (attempt inferConstantValue(module, modules, moduleIndex, declaration, "", inout trial)) {
        success(type) => {
          const symbolIndex = moduleSymbolIndex(modules[moduleIndex], declaration.name);
          modules[moduleIndex].symbols[symbolIndex].valueType = type;
        }
        failure(error) => failures.push(DeclarationFailure({ offset: declaration.offset, error }));
      }
    }
    waiting = later;
  }
  return failures;
}

// A field's default value is checked once, where it is declared, as a typed
// initializer with no locals in scope: it runs wherever the aggregate is
// built. An aggregate bound to the main executor evaluates its defaults there. What
// the default names (a function, a static method, a constant) is recorded as
// for a function body, so lowering emits the same names. A generic
// aggregate's defaults are checked with its type parameters left open, as a
// generic function's body is.
function inferFieldDefault(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in executorAffinity: String,
  in typeParameters: Array<TypeParameter>,
  in field: FieldDeclaration,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (offsetIsUnresolved(evidence.report, field.offset)) return;
  match (in field.defaultValue) {
    some(expression) => {
      let bindings = Array<NativeValueBinding>();
      addTypeParameterBindings(inout bindings, typeParameters);
      if (executorAffinity == "thread.main") {
        addValueBinding(inout bindings, "__z_native_executor_context", "thread.main");
      }
      const inferred = try inferExpressionTypeExpected(module, modules, moduleIndex,
        field.defaultStatements, expression, field.type.name, inout bindings, inout evidence);
      try requireExpressionSyntaxType(module, modules, moduleIndex, expression, field.type.name, inferred, bindings);
    }
    none => {}
  }
}

// A parameter's default is checked once, where it is declared, as a typed
// initializer with no locals in scope: it runs in each call that leaves the
// argument off, before the body, so it sees no parameter and no `this`. Only
// trailing parameters taken by value or `in` have one, and none whose type
// names a type parameter, since a default has one type for every call.
function inferParameterDefaults(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in ownerExecutorAffinity: String,
  in ownerTypeParameters: Array<TypeParameter>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  let defaulted = false;
  for (const parameter of declaration.parameters) {
    match (in parameter.defaultValue) {
      some(expression) => {
        defaulted = true;
        if (parameter.mode == ParameterMode.inputOutput || parameter.mode == ParameterMode.output) {
          const mode = parameter.mode == ParameterMode.output ? "out" : "inout";
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `\`${mode}\` parameter "${parameter.name}" cannot have a default value; the caller must name its storage`,
            parameter.line, parameter.column);
        }
        if (stringStartsWith(parameter.type.name, "view ") || stringStartsWith(parameter.type.name, "Slice<")) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `parameter "${parameter.name}" cannot have a default value; a borrowed ${parameter.type.name} needs storage the caller owns`,
            parameter.line, parameter.column);
        }
        let typeParameters = Array<TypeParameter>();
        for (const typeParameter of ownerTypeParameters) { typeParameters.push(copy typeParameter); }
        for (const typeParameter of declaration.typeParameters) { typeParameters.push(copy typeParameter); }
        for (const typeParameter of typeParameters) {
          if (!typeMentionsParameter(parameter.type.name, typeParameter.name)) continue;
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `parameter "${parameter.name}" cannot have a default value; its type names type parameter "${typeParameter.name}"`,
            parameter.line, parameter.column);
        }
        if (offsetIsUnresolved(evidence.report, parameter.offset)) continue;
        let bindings = Array<NativeValueBinding>();
        if (declaration.executorAffinity == "thread.main" || ownerExecutorAffinity == "thread.main") {
          addValueBinding(inout bindings, "__z_native_executor_context", "thread.main");
        }
        const inferred = try inferExpressionTypeExpected(module, modules, moduleIndex,
          parameter.defaultStatements, expression, parameter.type.name, inout bindings, inout evidence);
        try requireExpressionSyntaxType(module, modules, moduleIndex, expression, parameter.type.name, inferred, bindings);
      }
      none => if (defaulted) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `parameter "${parameter.name}" needs a default value because a parameter before it has one`,
        parameter.line, parameter.column);
    }
  }
}

// Defaults belong to functions and methods a call names directly. A trait
// requirement is called through a trait value, which passes every argument,
// and a constructor takes every argument.
function rejectParameterDefaults(
  in module: ParsedModule,
  in parameters: Array<Parameter>,
  in owner: String
): void throws ModuleResolveError {
  for (const parameter of parameters) {
    match (in parameter.defaultValue) {
      some(_) => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `${owner} cannot declare a default value for parameter "${parameter.name}"`,
        parameter.line, parameter.column);
      none => {}
    }
  }
}

// `inline function` and `cold function` place a Z body; a declaration with no
// Z body of its own, or one C calls by name, has nothing for them to place. An
// inline function cannot call itself: it would have to be inlined into itself.
function requireOptimizationMarkRules(
  in module: ParsedModule,
  in declaration: FunctionDeclaration,
  method: boolean
): void throws ModuleResolveError {
  if (declaration.optimization.byteLength == 0) return;
  const mark = copy declaration.optimization;
  const line = declaration.optimizationLine;
  const column = declaration.optimizationColumn;
  if (!method && declaration.name == "main") {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `\`main\` cannot be ${mark}`, line, column);
  }
  if (declaration.nativeCExport) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `a C-exported function cannot be ${mark}; C calls it by its symbol`, line, column);
  }
  if (declaration.rawLanguage.byteLength > 0) {
    throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
      `a raw native body cannot be ${mark}; it has no Z body to place`, line, column);
  }
  // An overload-set member may call another by the name they share
  // (rejectInlineMemberSelfCall).
  if (mark != "inline" || declaration.overloaded) return;
  for (const statement of declaration.body.nodes) {
    try rejectInlineSelfCall(module, declaration, method, statement.expression);
    try rejectInlineSelfCall(module, declaration, method, statement.secondExpression);
  }
}

// A call of the function by its own name, or of the method through `this`.
function rejectInlineSelfCall(
  in module: ParsedModule,
  in declaration: FunctionDeclaration,
  method: boolean,
  in syntax: Option<ExpressionSyntax>
): void throws ModuleResolveError {
  match (in syntax) {
    some(expression) => match (in expression.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind != ExpressionKind.callExpression || node.children.length == 0) continue;
          const callee = view tree.nodes[node.children[0]];
          let selfCall = false;
          if (!method && callee.kind == ExpressionKind.identifierExpression) {
            const calleeName = identifierLookupName(callee.value);
            selfCall = calleeName == declaration.name;
          }
          if (method && callee.kind == ExpressionKind.memberExpression && callee.children.length == 1) {
            const receiver = view tree.nodes[callee.children[0]];
            const calleeName = identifierLookupName(callee.value);
            selfCall = calleeName == declaration.name
              && receiver.kind == ExpressionKind.identifierExpression && receiver.value == "this";
          }
          if (selfCall) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `inline function "${declaration.name}" cannot call itself`, callee.line, callee.column);
        }
      }
      none => {}
    }
    none => {}
  }
}

// The same rule for a member of an overload set, whose own calls, from
// `firstCall` on, say which member they chose.
function rejectInlineMemberSelfCall(
  in module: ParsedModule,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in targetName: String,
  in evidence: ModuleSemanticEvidence,
  firstCall: usize
): void throws ModuleResolveError {
  if (declaration.optimization != "inline" || !declaration.overloaded) return;
  let index = firstCall;
  while (index < evidence.callResolutions.length) {
    const call = view evidence.callResolutions[index];
    if (call.targetModuleIndex == moduleIndex && call.targetName == targetName) {
      throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
        `inline function "${declaration.name}" cannot call itself`, call.line, call.column);
    }
    index = index + 1;
  }
}

// Stage 0's rule: a struct or class names each field and method once, a
// trait each method, and an enum each variant. Without it, member lookup
// finds two candidates and reports the member as missing. The members of an
// overload set share a name, and so do its constructors.
function rejectDuplicateMembers(in module: ParsedModule): void throws ModuleResolveError {
  for (const aggregate of module.program.aggregates) {
    const kindName = aggregate.kind == DeclarationKind.classDeclaration ? "class" : "struct";
    let names = Array<String>();
    for (const field of aggregate.fields) {
      for (const name of names) {
        if (name == field.name) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `duplicate member "${field.name}" in ${kindName} "${aggregate.name}"`, field.line, field.column);
      }
      names.push(copy field.name);
    }
    let methodIndex: usize = 0;
    for (const method of aggregate.methods) {
      for (const name of names) {
        if (name == method.name) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `duplicate member "${method.name}" in ${kindName} "${aggregate.name}"`, method.line, method.column);
      }
      let earlier: usize = 0;
      while (earlier < methodIndex) {
        const other = view aggregate.methods[earlier];
        earlier = earlier + 1;
        if (other.name != method.name || (other.overloaded && method.overloaded)) continue;
        let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `duplicate member "${method.name}" in ${kindName} "${aggregate.name}"`, method.line, method.column);
        error.help = "mark each with `overload` to declare several methods with one name";
        throw error;
      }
      methodIndex = methodIndex + 1;
    }
    let constructorIndex: usize = 1;
    while (constructorIndex < aggregate.constructors.length) {
      const initializer = view aggregate.constructors[constructorIndex];
      if (!initializer.overloaded || !aggregate.constructors[0].overloaded) {
        let error = resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `${aggregate.name} cannot declare more than one constructor`, initializer.line, initializer.column);
        error.help = "mark each with `overload` to declare several constructors";
        throw error;
      }
      constructorIndex = constructorIndex + 1;
    }
  }
  for (const declaration of module.program.traits) {
    let names = Array<String>();
    for (const method of declaration.methods) {
      for (const name of names) {
        if (name == method.name) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `duplicate method "${method.name}" in trait "${declaration.name}"`, method.line, method.column);
      }
      names.push(copy method.name);
    }
  }
  for (const declaration of module.program.enums) {
    let names = Array<String>();
    for (const variant of declaration.variants) {
      for (const name of names) {
        if (name == variant.name) throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          `duplicate variant "${variant.name}"`, variant.line, variant.column);
      }
      names.push(copy variant.name);
    }
  }
}

// A function or method: its marks, its body, and, when the body has no error,
// what only a whole body can break.
function checkFunction(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in declaration: FunctionDeclaration,
  in ownerType: String,
  in ownerExecutorAffinity: String,
  in ownerTypeParameters: Array<TypeParameter>,
  in memberName: String,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  if (checkInterrupted()) return;
  try requireOptimizationMarkRules(module, declaration, ownerType.byteLength > 0);
  const firstCall = evidence.callResolutions.length;
  const firstFailure = evidence.report.failures;
  const noInstance = Array<NativeValueBinding>();
  try inferFunctionExpressions(
    module,
    modules,
    moduleIndex,
    declaration,
    ownerType,
    ownerExecutorAffinity,
    ownerTypeParameters,
    noInstance,
    inout evidence
  );
  if (evidence.report.failures > firstFailure) return;
  if (memberName.byteLength > 0) {
    try rejectInlineMemberSelfCall(module, moduleIndex, declaration, memberName, evidence, firstCall);
  }
  try requireDispatchLoopRules(module, modules, moduleIndex, declaration, evidence);
}

function validateExpressionTypesAndLocals(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  try rejectDuplicateMembers(module);
  for (const aggregate of module.program.aggregates) {
    if (aggregate.kind == DeclarationKind.classDeclaration) {
      for (const field of aggregate.fields) {
        match (in field.defaultValue) {
          some(_) => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            "class field defaults are deferred until synthesized and custom constructor initialization share one cleanup-safe rule",
            field.line, field.column);
          none => {}
        }
      }
      // A field other code cannot name has to be set by code the class owns.
      if (aggregate.constructors.length == 0) {
        for (const field of aggregate.fields) {
          if (field.visibility == Visibility.publicVisibility) continue;
          const visibility = field.visibility == Visibility.privateVisibility ? "private" : "internal";
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
            `class "${aggregate.name}" needs a constructor to initialize ${visibility} field "${field.name}"`,
            field.line, field.column);
        }
      }
      for (const method of aggregate.methods) {
        if (method.staticMethod || method.receiverMode != ReceiverMode.move) continue;
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path,
          "class methods cannot declare `move this`; ARC references may have aliases", method.line, method.column);
      }
    }
  }
  let nativeSubclasses = false;
  for (const aggregate of module.program.aggregates) {
    match (in aggregate.nativeBase) {
      some(_) => nativeSubclasses = true;
      none => {}
    }
  }
  if (nativeSubclasses) {
    try inferNativeObjCSubclasses(module, modules, moduleIndex, inout evidence);
    if (evidence.report.errors.length == 0) {
      match (attempt planNativeObjCSubclasses(module, modules, moduleIndex, evidence)) {
        success(planned) => evidence.objectiveCSubclasses = planned;
        failure(error) => evidence.report.errors.push(error);
      }
    }
  }
  for (const declaration of module.program.constants) {
    const constant = moduleSymbolIndex(modules[moduleIndex], declaration.name);
    if (constant >= modules[moduleIndex].symbols.length) continue;
    if (modules[moduleIndex].symbols[constant].compileTimeBoolean || !constantHoldsData(module, declaration)) continue;
    const outcome = attempt inferConstantValue(module, modules, moduleIndex, declaration,
      modules[moduleIndex].symbols[constant].valueType, inout evidence);
    match (outcome) {
      success(_) => {}
      failure(error) => {
        const failures = evidence.report.failures;
        try reportError(error, false, failures, inout evidence);
      }
    }
  }
  const noTypeParameters = Array<TypeParameter>();
  const noInstance = Array<NativeValueBinding>();
  for (const declaration of module.program.functions) {
    const outcome = attempt inferParameterDefaults(module, modules, moduleIndex, declaration, "", noTypeParameters,
      inout evidence);
    try reportOutcome(outcome, inout evidence);
  }
  for (const aggregate of module.program.aggregates) {
    for (const initializer of aggregate.constructors) {
      const outcome = attempt rejectParameterDefaults(module, initializer.parameters, "a constructor");
      try reportOutcome(outcome, inout evidence);
    }
    for (const method of aggregate.methods) {
      const outcome = attempt inferParameterDefaults(module, modules, moduleIndex, method, aggregate.executorAffinity,
        aggregate.typeParameters, inout evidence);
      try reportOutcome(outcome, inout evidence);
    }
  }
  for (const declaration of module.program.traits) {
    for (const requirement of declaration.methods) {
      const outcome = attempt rejectParameterDefaults(module, requirement.parameters,
        `trait requirement "${declaration.name}.${requirement.name}"`);
      try reportOutcome(outcome, inout evidence);
    }
  }
  for (const declaration of module.program.functions) {
    let memberName = "";
    const symbolIndex = functionSymbolIndexAt(modules[moduleIndex], declaration.name, declaration.offset);
    if (symbolIndex < modules[moduleIndex].symbols.length) {
      memberName = overloadMemberName(modules[moduleIndex].symbols[symbolIndex]);
    }
    const outcome = attempt checkFunction(module, modules, moduleIndex, declaration, "", "", noTypeParameters,
      memberName, inout evidence);
    try reportOutcome(outcome, inout evidence);
  }
  for (const aggregate of module.program.aggregates) {
    match (in aggregate.nativeBase) { some(_) => continue; none => {} }
    const optOuts = attempt validateThreadOptOuts(module, modules, moduleIndex, aggregate);
    try reportOutcome(optOuts, inout evidence);
    // Bound by its own declaration or through a field, as construction is.
    const defaultAffinity = typeHasMainExecutorLifecycle(modules, moduleIndex, aggregate.name) ? "thread.main" : "";
    for (const field of aggregate.fields) {
      const outcome = attempt inferFieldDefault(module, modules, moduleIndex, defaultAffinity, aggregate.typeParameters,
        field, inout evidence);
      try reportOutcome(outcome, inout evidence);
    }
    for (const initializer of aggregate.constructors) {
      const outcome = attempt inferAggregateConstructor(module, modules, moduleIndex, aggregate, initializer,
        aggregate.name, aggregate.typeParameters, noInstance, inout evidence);
      try reportOutcome(outcome, inout evidence);
    }
    for (const method of aggregate.methods) {
      const memberName = `${aggregate.name}.${declaredMethodName(modules[moduleIndex], aggregate.name, method)}`;
      const outcome = attempt checkFunction(module, modules, moduleIndex, method, aggregate.name,
        aggregate.executorAffinity, aggregate.typeParameters, memberName, inout evidence);
      try reportOutcome(outcome, inout evidence);
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => {
        const outcome = attempt inferAggregateDeinit(module, modules, moduleIndex, aggregate, deinitializer,
          aggregate.name, aggregate.typeParameters, noInstance, inout evidence);
        try reportOutcome(outcome, inout evidence);
      }
      none => {}
    }
  }
}

// Where the function, method, constructor, deinit, field, or test that holds
// `offset` starts.
function enclosingDeclarationStart(in program: Program, offset: usize): usize {
  let start: usize = 0;
  for (const declaration of program.functions) {
    if (declaration.offset <= offset && declaration.offset > start) start = declaration.offset;
  }
  for (const aggregate of program.aggregates) {
    for (const field of aggregate.fields) {
      if (field.offset <= offset && field.offset > start) start = field.offset;
    }
    for (const initializer of aggregate.constructors) {
      if (initializer.offset <= offset && initializer.offset > start) start = initializer.offset;
    }
    for (const method of aggregate.methods) {
      if (method.offset <= offset && method.offset > start) start = method.offset;
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => {
        if (deinitializer.offset <= offset && deinitializer.offset > start) start = deinitializer.offset;
      }
      none => {}
    }
  }
  return start;
}

function inferDeclarationAt(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  start: usize,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const noTypeParameters = Array<TypeParameter>();
  const noInstance = Array<NativeValueBinding>();
  for (const declaration of module.program.functions) {
    if (declaration.offset != start) continue;
    const defaults = attempt inferParameterDefaults(module, modules, moduleIndex, declaration, "", noTypeParameters,
      inout evidence);
    try reportOutcome(defaults, inout evidence);
    try inferFunctionExpressions(module, modules, moduleIndex, declaration, "", "", noTypeParameters, noInstance,
      inout evidence);
    return;
  }
  for (const aggregate of module.program.aggregates) {
    const affinity = typeHasMainExecutorLifecycle(modules, moduleIndex, aggregate.name) ? "thread.main" : "";
    for (const field of aggregate.fields) {
      if (field.offset != start) continue;
      try inferFieldDefault(module, modules, moduleIndex, affinity, aggregate.typeParameters, field, inout evidence);
      return;
    }
    const base = nativeObjCSubclassBase(modules, moduleIndex, aggregate.name);
    for (const initializer of aggregate.constructors) {
      if (initializer.offset != start) continue;
      if (base.byteLength > 0) {
        try inferNativeObjCSubclassBodies(module, modules, moduleIndex, aggregate, aggregate.name, noInstance,
          inout evidence);
      } else {
        try inferAggregateConstructor(module, modules, moduleIndex, aggregate, initializer, aggregate.name,
          aggregate.typeParameters, noInstance, inout evidence);
      }
      return;
    }
    for (const method of aggregate.methods) {
      if (method.offset != start) continue;
      const defaults = attempt inferParameterDefaults(module, modules, moduleIndex, method, aggregate.executorAffinity,
        aggregate.typeParameters, inout evidence);
      try reportOutcome(defaults, inout evidence);
      try inferFunctionExpressions(module, modules, moduleIndex, method, aggregate.name, aggregate.executorAffinity,
        aggregate.typeParameters, noInstance, inout evidence);
      return;
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => {
        if (deinitializer.offset == start) {
          try inferAggregateDeinit(module, modules, moduleIndex, aggregate, deinitializer, aggregate.name,
            aggregate.typeParameters, noInstance, inout evidence);
        }
      }
      none => {}
    }
  }
}

// What the type check knows at `marker`, which stands at `offset` in `module`.
// The module's text may be newer than `modules`, the last check of its
// project; only the declaration holding the marker is checked.
export function completionAt(
  in module: ParsedModule,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in marker: String,
  offset: usize
): CompletionProbe {
  let evidence = emptySemanticEvidence();
  evidence.report.collects = true;
  evidence.completion.marker = copy marker;
  evidence.completion.offset = offset;
  const start = enclosingDeclarationStart(module.program, offset);
  match (attempt inferDeclarationAt(module, modules, moduleIndex, start, inout evidence)) {
    success => {}
    failure(_) => {}
  }
  return copy evidence.completion;
}

// Uses the ordinary expression/call/loan checker, but never the ordinary Z
// record constructor path. The returned facts remain behind the native
// subclass execution gate until availability and lowering are complete.
export function validateNativeObjCSubclassBodyTypes(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize
): ModuleSemanticEvidence throws ModuleResolveError {
  let evidence = emptySemanticEvidence();
  try validateModuleTypes(module, modules, moduleIndex, inout evidence.report);
  for (const aggregate of module.program.aggregates) {
    match (in aggregate.nativeBase) { some(_) => {} none => continue; }
    try resolveAggregateNames(module, modules[moduleIndex].symbols, aggregate, inout evidence.report);
  }
  try inferNativeObjCSubclasses(module, modules, moduleIndex, inout evidence);
  return evidence;
}

// The bodies of the module's native subclasses, its names and declared types
// checked before.
function inferNativeObjCSubclasses(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const noInstance = Array<NativeValueBinding>();
  for (const aggregate of module.program.aggregates) {
    match (in aggregate.nativeBase) { some(_) => {} none => continue; }
    const base = nativeObjCSubclassBase(modules, moduleIndex, aggregate.name);
    if (base.byteLength == 0) continue;
    try inferNativeObjCSubclassBodies(module, modules, moduleIndex, aggregate, aggregate.name, noInstance, inout evidence);
  }
}

// The constructor, methods, and deinit of one subclass, whose `this` has the
// type `ownerType`: the declaration's name, or an instance of a generic one.
function inferNativeObjCSubclassBodies(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in aggregate: AggregateDeclaration, in ownerType: String, in instanceArguments: Array<NativeValueBinding>,
  inout evidence: ModuleSemanticEvidence
): void throws ModuleResolveError {
  const base = nativeObjCSubclassBase(modules, moduleIndex, ownerType);
  for (const initializer of aggregate.constructors) {
    let bindings = functionValueBindings(initializer.parameters);
    addValueBinding(inout bindings, "__z_native_function_name", "constructor");
    addValueBinding(inout bindings, "__z_native_return_type", "void");
    addValueBinding(inout bindings, "__z_native_owner_type", aggregate.name);
    addValueBinding(inout bindings, "__z_native_executor_context", "thread.main");
    addValueBinding(inout bindings, "__z_native_objc_subclass_base", base);
    addBorrowedValueBinding(inout bindings, "this", ownerType, true);
    let fieldIndex: usize = 0;
    while (fieldIndex < aggregate.fields.length && fieldIndex + 1 < initializer.body.roots.length) {
      const assignment = view initializer.body.nodes[initializer.body.roots[fieldIndex + 1]];
      addValueBinding(inout bindings, `__z_native_field_init_${assignment.offset}`, "true");
      fieldIndex = fieldIndex + 1;
    }
    addBorrowedValueBinding(inout bindings, "super", base, false);
    const alias = localClassAliasIdentity(initializer.offset);
    setValueBindingClassAlias(inout bindings, "this", alias);
    setValueBindingClassAlias(inout bindings, "super", alias);
    if (initializer.body.roots.length == 0) continue;
    const first = view initializer.body.nodes[initializer.body.roots[0]];
    match (in first.expression) {
      some(expression) => match (in expression.tree) {
        some(tree) => addValueBinding(inout bindings, "__z_native_objc_initializer_offset", `${tree.nodes[tree.root].offset}`);
        none => {}
      }
      none => {}
    }
    addTypeParameterBindings(inout bindings, aggregate.typeParameters);
    for (const argument of instanceArguments) { bindings.push(copy argument); }
    try inferStatementSequence(module, modules, moduleIndex, initializer.body,
      initializer.body.roots, inout bindings, inout evidence, "void");
  }
  for (const method of aggregate.methods) {
    const outcome = attempt inferFunctionExpressions(module, modules, moduleIndex, method,
      ownerType, aggregate.executorAffinity, aggregate.typeParameters, instanceArguments, inout evidence);
    try reportOutcome(outcome, inout evidence);
  }
  match (in aggregate.deinitializer) {
    some(deinitializer) => {
      let bindings = Array<NativeValueBinding>();
      addValueBinding(inout bindings, "__z_native_function_name", "deinit");
      addValueBinding(inout bindings, "__z_native_return_type", "void");
      addValueBinding(inout bindings, "__z_native_owner_type", aggregate.name);
      addValueBinding(inout bindings, "__z_native_executor_context", "thread.main");
      addBorrowedValueBinding(inout bindings, "this", ownerType, false);
      addTypeParameterBindings(inout bindings, aggregate.typeParameters);
      for (const argument of instanceArguments) { bindings.push(copy argument); }
      try inferStatementSequence(module, modules, moduleIndex, deinitializer.body,
        deinitializer.body.roots, inout bindings, inout evidence, "void");
    }
    none => {}
  }
}

// One instance of a generic subclass, checked as the ordinary subclass it
// becomes: against its own superclass, then its bodies, then its plan.
export function checkNativeObjCSubclassInstance(
  in module: ParsedModule, in modules: Array<ResolvedModule>, moduleIndex: usize,
  in aggregate: AggregateDeclaration, sourceIndex: usize, in ownerType: String, in nativeName: String,
  in parameters: Array<String>, in arguments: Array<String>
): ModuleSemanticEvidence throws ModuleResolveError {
  const instance = substituteAggregateDeclaration(aggregate, parameters, arguments);
  try validateNativeObjCSubclassDeclaration(module, modules, moduleIndex, instance);
  const instanceArguments = instanceTypeArguments(parameters, arguments);
  let evidence = emptySemanticEvidence();
  try inferNativeObjCSubclassBodies(module, modules, moduleIndex, instance, ownerType, instanceArguments, inout evidence);
  const plan = try planNativeObjCSubclass(module, modules, moduleIndex, instance, sourceIndex, ownerType, nativeName,
    parameters, arguments, evidence);
  evidence.objectiveCSubclasses.push(move plan);
  return evidence;
}

function isNativeCExportScalarType(in name: String): boolean {
  return name == "i8"
    || name == "u8"
    || name == "i16"
    || name == "u16"
    || name == "i32"
    || name == "u32"
    || name == "i64"
    || name == "u64"
    || name == "isize"
    || name == "usize"
    || name == "f32"
    || name == "f64"
    || name == "boolean"
    || name == "void";
}

function nativeCExportError(
  in module: ParsedModule,
  in declaration: FunctionDeclaration,
  in message: String
): ModuleResolveError {
  return resolutionError(
    ModuleResolveErrorKind.typeMismatch,
    module.path,
    message,
    declaration.line,
    declaration.column
  );
}

function isNativeCLayoutType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): boolean {
  match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
      ) {
        some(signature) => return signature.nativeCName.byteLength > 0;
        none => {}
      }
    }
    none => {}
  }
  return false;
}

function validateNativeCLayouts(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>
): void throws ModuleResolveError {
  let moduleIndex: usize = 0;
  let publicNames = Array<String>();
  for (const module of parsed) {
    for (const aggregate of module.program.aggregates) {
      if (!aggregate.nativeCLayout) continue;
      const cName = nativeCSpelling(aggregate.name, aggregate.nativeCName);
      if (isPublicCAbiReservedWord(cName)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `C-layout type name "${cName}" is not a valid public C identifier`,
          aggregate.line,
          aggregate.column
        );
      }
      if (containsString(publicNames, cName)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `duplicate public C type name "${cName}"`,
          aggregate.line,
          aggregate.column
        );
      }
      publicNames.push(copy cName);
      if (aggregate.kind != DeclarationKind.structDeclaration) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "`c class` is not supported",
          aggregate.line,
          aggregate.column
        );
      }
      if (aggregate.typeParameters.length > 0) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct cannot be generic", aggregate.line, aggregate.column);
      }
      if (aggregate.executorAffinity.byteLength > 0) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct cannot have executor affinity", aggregate.line, aggregate.column);
      }
      if (aggregate.implementedTraits.length > 0) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct cannot implement traits in the first ABI tier", aggregate.line, aggregate.column);
      }
      if (aggregate.constructors.length > 0) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct cannot declare a constructor in the first ABI tier", aggregate.line, aggregate.column);
      }
      match (in aggregate.deinitializer) {
        some(_) => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct cannot declare `deinit`", aggregate.line, aggregate.column);
        none => {}
      }
      if (aggregate.fields.length == 0) {
        throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, "a C-layout struct must declare at least one field", aggregate.line, aggregate.column);
      }
      for (const field of aggregate.fields) {
        if (isPublicCAbiReservedWord(field.name)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `C-layout field name "${field.name}" is not a valid public C identifier`,
            field.line,
            field.column
          );
        }
        if (field.visibility != Visibility.publicVisibility) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `C-layout field "${field.name}" cannot be private`, field.line, field.column);
        }
        if (field.readonlyField) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `C-layout field "${field.name}" cannot be readonly`, field.line, field.column);
        }
        if (field.executorAffinity.byteLength > 0) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `C-layout field "${field.name}" cannot have executor affinity`, field.line, field.column);
        }
        if (field.optionalField) {
          throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `C-layout field "${field.name}" cannot use Z optional-field storage`, field.line, field.column);
        }
        match (in field.defaultValue) {
          some(_) => throw resolutionError(ModuleResolveErrorKind.typeMismatch, module.path, `C-layout field "${field.name}" cannot declare a Z default value`, field.line, field.column);
          none => {}
        }
        if (
          field.type.name == "void"
          || (
            !isNativeCExportScalarType(field.type.name)
            && !isNativeCLayoutType(modules, moduleIndex, field.type.name)
          )
        ) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `C-layout field type "${field.type.name}" does not have a C representation`,
            field.line,
            field.column
          );
        }
      }
    }
    for (const enumDeclaration of module.program.enums) {
      if (!enumDeclaration.nativeCLayout) continue;
      const cName = nativeCSpelling(enumDeclaration.name, enumDeclaration.nativeCName);
      if (isPublicCAbiReservedWord(cName)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `C enum name "${cName}" is not a valid public C identifier`,
          enumDeclaration.line,
          enumDeclaration.column
        );
      }
      if (containsString(publicNames, cName)) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `duplicate public C type name "${cName}"`,
          enumDeclaration.line,
          enumDeclaration.column
        );
      }
      publicNames.push(copy cName);
      let representation = "";
      match (in enumDeclaration.underlyingType) {
        some(type) => representation = type.name.copyBytes(0, type.name.byteLength);
        none => {}
      }
      if (
        representation != "i8"
        && representation != "u8"
        && representation != "i16"
        && representation != "u16"
        && representation != "i32"
        && representation != "u32"
        && representation != "i64"
        && representation != "u64"
        && representation != "isize"
        && representation != "usize"
      ) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          `C enum "${enumDeclaration.name}" requires a fixed integer representation`,
          enumDeclaration.line,
          enumDeclaration.column
        );
      }
      if (enumDeclaration.variants.length == 0) {
        throw resolutionError(
          ModuleResolveErrorKind.typeMismatch,
          module.path,
          "a C enum must declare at least one variant",
          enumDeclaration.line,
          enumDeclaration.column
        );
      }
      for (const variant of enumDeclaration.variants) {
        if (isPublicCAbiReservedWord(variant.name)) {
          throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `C enum variant "${variant.name}" is not a valid public C identifier`,
            variant.line,
            variant.column
          );
        }
        match (in variant.payload) {
          some(_) => throw resolutionError(
            ModuleResolveErrorKind.typeMismatch,
            module.path,
            `C enum variant "${variant.name}" cannot carry a payload`,
            variant.line,
            variant.column
          );
          none => {}
        }
      }
    }
    moduleIndex = moduleIndex + 1;
  }
}

function validateNativeCExports(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>
): void throws ModuleResolveError {
  let symbols = Array<String>();
  let moduleIndex: usize = 0;
  for (const module of parsed) {
    for (const declaration of module.program.functions) {
      if (!declaration.nativeCExport) continue;
      const cName = nativeCSpelling(declaration.name, declaration.nativeCName);
      if (isPublicCAbiReservedWord(cName)) {
        throw nativeCExportError(
          module,
          declaration,
          `C export name "${cName}" is not a valid public C identifier`
        );
      }
      if (containsString(symbols, cName)) {
        throw nativeCExportError(
          module,
          declaration,
          `duplicate C export symbol "${cName}"`
        );
      }
      symbols.push(copy cName);
      if (declaration.name == "main" || cName == "main") {
        throw nativeCExportError(
          module,
          declaration,
          "`main` cannot also be published as a C export"
        );
      }
      if (declaration.asynchronous) {
        throw nativeCExportError(
          module,
          declaration,
          "a C-exported function cannot be async in the first ABI tier"
        );
      }
      match (in declaration.errorType) {
        some(_) => throw nativeCExportError(
          module,
          declaration,
          "a C-exported function cannot throw in the first ABI tier"
        );
        none => {}
      }
      if (declaration.typeParameters.length > 0) {
        throw nativeCExportError(
          module,
          declaration,
          "a C-exported function cannot be generic in the first ABI tier"
        );
      }
      if (declaration.executorAffinity.byteLength > 0) {
        throw nativeCExportError(
          module,
          declaration,
          "a C-exported function cannot have executor affinity in the first ABI tier"
        );
      }
      for (const parameter of declaration.parameters) {
        if (parameter.mode != ParameterMode.value) {
          throw nativeCExportError(
            module,
            declaration,
            `C export parameter "${parameter.name}" must be an ordinary value or read-only Slice<u8> without a capability prefix`
          );
        }
        if (
          parameter.type.name == "void"
          || (
            !isNativeCExportScalarType(parameter.type.name)
            && parameter.type.name != "String"
            && transparentTypeName(modules, moduleIndex, parameter.type.name) != "Slice<u8>"
            && !isNativeCLayoutType(modules, moduleIndex, parameter.type.name)
          )
        ) {
          throw nativeCExportError(
            module,
            declaration,
            `C export parameter "${parameter.name}" has unsupported boundary type "${parameter.type.name}"`
          );
        }
      }
      if (
        !isNativeCExportScalarType(declaration.returnType.name)
        && !isNativeCLayoutType(modules, moduleIndex, declaration.returnType.name)
      ) {
        throw nativeCExportError(
          module,
          declaration,
          `C export return type "${declaration.returnType.name}" is unsupported in the first ABI tier`
        );
      }
    }
    moduleIndex = moduleIndex + 1;
  }
}

export function resolveModules(
  in sources: Array<ModuleSource>,
  in entryPath: String
): ModuleGraph throws ModuleResolveError {
  const parsedBatch = try parseModuleSources(sources);
  return try resolveParsedModuleBatch(in parsedBatch, entryPath);
}

export function resolveParsedModuleBatch(
  in parsedBatch: ParsedModuleBatch,
  in entryPath: String
): ModuleGraph throws ModuleResolveError {
  const parsed = parsedBatch.modules;
  return try resolveParsedModules(in parsed, entryPath);
}

export function resolveParsedModules(
  in parsed: Array<ParsedModule>,
  in entryPath: String
): ModuleGraph throws ModuleResolveError {
  const foreignContracts = Array<NativeForeignModuleContract>();
  return try resolveParsedModulesWithForeignContracts(
    parsed,
    entryPath,
    foreignContracts
  );
}

// A call that gives a trait value to a type parameter its trait bounds. The
// generic body may await any of the trait's requirements through that value,
// which only the instance, checked later, would show.
function collectBoundTraitDispatches(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in resolution: ModuleCallResolution,
  inout dispatches: Array<String>
): void {
  if (
    resolution.targetModuleIndex >= modules.length
    || resolution.targetSymbolIndex >= modules[resolution.targetModuleIndex].symbols.length
  ) return;
  let position: usize = 0;
  while (position < resolution.typeArguments.length && position < resolution.typeParameters.length) {
    const argument = copy resolution.typeArguments[position];
    const parameter = copy resolution.typeParameters[position];
    position = position + 1;
    if (!typeIsZTrait(modules, moduleIndex, argument)) continue;
    const target = view modules[resolution.targetModuleIndex].symbols[resolution.targetSymbolIndex];
    if (!symbolBoundsTypeParameter(target, parameter)) continue;
    const traitName = transparentTypeName(modules, moduleIndex, argument);
    match (typeSymbolLocation(modules, moduleIndex, traitName)) {
      some(location) => match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          for (const method of signature.methods) {
            if (method.signature.asynchronous) {
              dispatches.push(`${location.moduleIndex}:${location.symbolIndex}:${method.name}`);
            }
          }
        }
        none => {}
      }
      none => {}
    }
  }
}

// Whether a generic function, a generic type, or one of the type's methods
// bounds a type parameter of this name.
function symbolBoundsTypeParameter(in symbol: ModuleSymbol, in parameter: String): boolean {
  match (in symbol.functionSignature) {
    some(signature) => {
      for (const constraint of signature.typeParameterConstraints) {
        if (constraint.parameter == parameter) return true;
      }
    }
    none => {}
  }
  match (in symbol.typeSignature) {
    some(signature) => {
      for (const constraint of signature.typeParameterConstraints) {
        if (constraint.parameter == parameter) return true;
      }
      for (const method of signature.methods) {
        for (const constraint of method.signature.typeParameterConstraints) {
          if (constraint.parameter == parameter) return true;
        }
      }
    }
    none => {}
  }
  return false;
}

// Marks, in its own module, each overload-set member that satisfies a trait's
// requirement, which a trait value's vtable then calls. A requirement awaited
// through a trait value in any module also marks each method that implements
// it: those methods run in their general frames, which the vtable starts.
function markTraitMethods(in parsed: Array<ParsedModule>, inout modules: Array<ResolvedModule>): void {
  let dispatches = Array<String>();
  let consumer: usize = 0;
  while (consumer < modules.length) {
    for (const dispatch of modules[consumer].semanticEvidence.traitAsyncDispatches) {
      dispatches.push(copy dispatch);
    }
    for (const resolution of modules[consumer].semanticEvidence.callResolutions) {
      collectBoundTraitDispatches(modules, consumer, resolution, inout dispatches);
    }
    consumer = consumer + 1;
  }
  let moduleIndex: usize = 0;
  while (moduleIndex < parsed.length && moduleIndex < modules.length) {
    let methods = Array<String>();
    let members = Array<String>();
    for (const aggregate of parsed[moduleIndex].program.aggregates) {
      for (const method of aggregate.methods) {
        if (method.staticMethod || (!method.overloaded && (!method.asynchronous || dispatches.length == 0))) continue;
        const ownedName = `${aggregate.name}.${declaredMethodName(modules[moduleIndex], aggregate.name, method)}`;
        for (const implemented of aggregate.implementedTraits) {
          match (typeSymbolLocation(modules, moduleIndex, implemented.name)) {
            some(location) => {
              const traitKey = `${location.moduleIndex}:${location.symbolIndex}`;
              if (method.overloaded) {
                if (!memberSatisfiesTrait(modules, moduleIndex, aggregate.name, method, implemented.name)) continue;
                members.push(copy ownedName);
              }
              const key = `${traitKey}:${method.name}`;
              for (const dispatch of dispatches) {
                if (method.asynchronous && dispatch == key) methods.push(copy ownedName);
              }
            }
            none => {}
          }
        }
      }
    }
    modules[moduleIndex].semanticEvidence.traitDispatchedMethods = move methods;
    modules[moduleIndex].semanticEvidence.overloadedTraitMethods = move members;
    moduleIndex = moduleIndex + 1;
  }
}

function memberSatisfiesTrait(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerName: String,
  in method: FunctionDeclaration,
  in implemented: String
): boolean {
  const ownerIndex = moduleSymbolIndex(modules[moduleIndex], ownerName);
  if (ownerIndex >= modules[moduleIndex].symbols.length) return false;
  const satisfying = traitRequirementMethods(modules, moduleIndex, ownerIndex, implemented, method.name);
  return match (in modules[moduleIndex].symbols[ownerIndex].typeSignature) {
    some(owner) => {
      let found = false;
      for (const index of satisfying) {
        if (owner.methods[index].offset == method.offset) found = true;
      }
      select found;
    }
    none => false;
  };
}

function errorComesBefore(in left: ModuleResolveError, in right: ModuleResolveError): boolean {
  return left.line < right.line || (left.line == right.line && left.column < right.column);
}

// Adds a module's errors by place. Two that came one after the other at one
// place keep that order.
function appendErrorsByPlace(in found: Array<ModuleResolveError>, inout errors: Array<ModuleResolveError>): void {
  const first = errors.length;
  for (const error of found) {
    if (error.dependent) continue;
    errors.push(copy error);
    let position = errors.length - 1;
    while (position > first && errorComesBefore(errors[position], errors[position - 1])) {
      const later = copy errors[position - 1];
      errors[position - 1] = copy errors[position];
      errors[position] = later;
      position = position - 1;
    }
  }
}

// As checkParsedModules, stopping with the first error.
export function resolveParsedModulesWithForeignContracts(
  in parsed: Array<ParsedModule>,
  in entryPath: String,
  in foreignContracts: Array<NativeForeignModuleContract>
): ModuleGraph throws ModuleResolveError {
  let remaining = Array<ParsedModule>();
  const graph = try checkParsedModules(parsed, entryPath, foreignContracts, inout remaining);
  if (graph.errors.length > 0) throw copy graph.errors[0];
  return graph;
}

// One try at the declarations of every module.
struct DeclarationRound {
  // By module, what keeps a declaration from being checked further.
  failures: Array<Array<DeclarationFailure>>;
  failed: boolean = false;
  // An error that belongs to no declaration: the check cannot go on.
  stray: Option<ModuleResolveError> = Option<ModuleResolveError>.none;
}

function addFailure(in parsed: Array<ParsedModule>, error: ModuleResolveError, inout round: DeclarationRound): void {
  round.failed = true;
  let index: usize = 0;
  while (index < parsed.length) {
    if (parsed[index].path == error.path) {
      match (placeOfError(parsed[index].program, error.line, error.column)) {
        some(offset) => {
          round.failures[index].push(DeclarationFailure({ offset, error }));
          return;
        }
        none => {}
      }
    }
    index = index + 1;
  }
  round.stray = Option.some(error);
}

// What the checks of single declarations build on. Each step needs the one
// before it.
function prepareDeclarations(
  in parsed: Array<ParsedModule>,
  in foreignContracts: Array<NativeForeignModuleContract>,
  inout modules: Array<ResolvedModule>
): void throws ModuleResolveError {
  // Foreign types participate in ordinary type validation, including
  // Objective-C protocol conformance. Attach their checked semantic contracts
  // before validating source declarations rather than relying on Stage 0
  // evidence to fill an unresolved namespace afterward.
  try attachForeignContracts(parsed, foreignContracts, inout modules);
  try validateNativeObjCSubclassDeclarations(parsed, modules);
  try prepareNativeObjCSubclassTypes(parsed, inout modules);
  try validateNativeObjCSubclassStorage(parsed, modules);
  // Checked native entries retain their body evidence through ordinary module
  // validation; dedicated lowering must not reinterpret them as Z ARC records.
  try validateNativeCLayouts(parsed, modules);
  try validateOverloadSets(parsed, modules);
  try validateNativeCExports(parsed, modules);
}

// Checks the declarations of every module. The errors in statements, of names
// and written types, go to `reports`; a place has one, however many rounds.
function checkDeclarations(
  in parsed: Array<ParsedModule>,
  in foreignContracts: Array<NativeForeignModuleContract>,
  inout modules: Array<ResolvedModule>,
  inout reports: Array<ErrorReport>
): DeclarationRound throws ModuleResolveError {
  let importErrors = Array<ModuleResolveError>();
  modules = buildResolvedModules(parsed, inout importErrors);
  markCompileTimeConstants(parsed, inout modules);
  let round = DeclarationRound({ failures: Array<Array<DeclarationFailure>>() });
  let index: usize = 0;
  while (index < parsed.length) {
    let failures = Array<DeclarationFailure>();
    if (modules[index].failedNames.length > 0 || importsFailedNames(modules, index)) {
      const dependents = dependentDeclarations(parsed[index].program, modules, index);
      for (const offset of dependents) {
        failures.push(DeclarationFailure({ offset, error: followingError(parsed[index].path) }));
        round.failed = true;
      }
    }
    round.failures.push(failures);
    index = index + 1;
  }
  for (const error of importErrors) { addFailure(parsed, copy error, inout round); }
  if (!round.failed) {
    match (attempt prepareDeclarations(parsed, foreignContracts, inout modules)) {
      success => {}
      failure(error) => addFailure(parsed, error, inout round);
    }
  }
  if (!round.failed) {
    index = 0;
    while (index < parsed.length) {
      if (checkInterrupted()) throw resolutionError(ModuleResolveErrorKind.typeMismatch, "", "interrupted", 1, 1);
      let report = copy reports[index];
      const failures = moduleTypeFailures(parsed[index], modules, index, inout report);
      try validateModuleNames(parsed[index], modules[index].symbols, inout report);
      if (failures.length > 0) round.failed = true;
      round.failures[index] = failures;
      reports[index] = report;
      index = index + 1;
    }
  }
  if (!round.failed) {
    index = 0;
    while (index < parsed.length) {
      const failures = settleModuleConstants(parsed[index], inout modules, index, reports[index]);
      if (failures.length > 0) round.failed = true;
      round.failures[index] = failures;
      index = index + 1;
    }
  }
  return round;
}

function importsFailedNames(in modules: Array<ResolvedModule>, index: usize): boolean {
  for (const dependency of modules[index].dependencies) {
    if (modules[dependency].failedNames.length > 0) return true;
  }
  return false;
}

function followingError(in path: String): ModuleResolveError {
  let error = moduleResolutionError(ModuleResolveErrorKind.unknownType, path, "", 1, 1);
  error.dependent = true;
  return error;
}

// Leaves the failed declarations out of `parsed` and reports their errors.
// Whether any could be left out.
function leaveOutFailures(
  in round: DeclarationRound,
  inout parsed: Array<ParsedModule>,
  inout reports: Array<ErrorReport>
): boolean {
  let changed = false;
  let index: usize = 0;
  while (index < parsed.length) {
    let offsets = Array<usize>();
    for (const failure of round.failures[index]) {
      offsets.push(failure.offset);
      if (!failure.error.dependent) reports[index].errors.push(copy failure.error);
    }
    if (offsets.length > 0) {
      let program = copy parsed[index].program;
      if (leaveOut(inout program, offsets)) changed = true;
      parsed[index].program = program;
    }
    index = index + 1;
  }
  return changed;
}

// Resolves and checks every module. Each error is recorded in the graph, and
// the check goes on without the declaration it is in: `remaining` is then the
// modules that the graph describes, and otherwise stays empty.
export function checkParsedModules(
  in parsed: Array<ParsedModule>,
  in entryPath: String,
  in foreignContracts: Array<NativeForeignModuleContract>,
  inout remaining: Array<ParsedModule>
): ModuleGraph throws ModuleResolveError {
  const entry = try findEntryModule(parsed, entryPath);
  let reports = Array<ErrorReport>();
  for (const module of parsed) {
    let report = ErrorReport({ collects: true, errors: moduleLoadErrors(module) });
    for (const found of module.program.syntaxErrors) { report.unresolved.push(found.statement); }
    reports.push(report);
  }
  let modules = Array<ResolvedModule>();
  let round = try checkDeclarations(parsed, foreignContracts, inout modules, inout reports);
  if (!round.failed) return checkBodies(parsed, modules, reports, entry);
  remaining = copy parsed;
  while (round.failed) {
    const changed = leaveOutFailures(round, inout remaining, inout reports);
    if (!changed) {
      let errors = Array<ModuleResolveError>();
      for (const report of reports) { appendErrorsByPlace(report.errors, inout errors); }
      match (in round.stray) {
        some(error) => errors.push(copy error);
        none => {}
      }
      return ModuleGraph({ modules, dependencyOrder: Array<usize>(), entry, errors });
    }
    round = try checkDeclarations(remaining, foreignContracts, inout modules, inout reports);
  }
  return checkBodies(remaining, modules, reports, entry);
}

// Checks the bodies of modules whose declarations are.
function checkBodies(
  in parsed: Array<ParsedModule>,
  checked: Array<ResolvedModule>,
  in reports: Array<ErrorReport>,
  entry: usize
): ModuleGraph {
  let modules = move checked;
  let errors = Array<ModuleResolveError>();
  let index: usize = 0;
  while (index < parsed.length) {
    let evidence = emptySemanticEvidence();
    evidence.report = copy reports[index];
    match (attempt validateExpressionTypesAndLocals(parsed[index], modules, index, inout evidence)) {
      success => {}
      failure(error) => evidence.report.errors.push(error);
    }
    appendErrorsByPlace(evidence.report.errors, inout errors);
    evidence.report = ErrorReport({});
    modules[index].semanticEvidence = evidence;
    index = index + 1;
  }
  // Its evidence is not whole: an error keeps every later step from reading it.
  if (checkInterrupted()) errors.push(resolutionError(ModuleResolveErrorKind.typeMismatch, "", "interrupted", 1, 1));
  const dependencyOrder = match (attempt resolveModuleOrder(parsed, modules, entry)) {
    success(order) => order;
    failure(error) => {
      errors.push(error);
      select Array<usize>();
    }
  };
  if (errors.length == 0) {
    markTraitMethods(parsed, inout modules);
    match (attempt validateNativeObjCSubclassRawAccess(parsed, modules)) {
      success => {}
      failure(error) => errors.push(error);
    }
  }
  return ModuleGraph({ modules, dependencyOrder, entry, errors });
}

// The graph's declarations without its bodies: imports and declaration
// signatures resolve as above, and each error is recorded in `errors` instead
// of stopping at the first. Only a missing entry throws.
export function resolveModuleDeclarations(
  in parsed: Array<ParsedModule>,
  in entryPath: String,
  in foreignContracts: Array<NativeForeignModuleContract>,
  inout errors: Array<ModuleResolveError>
): ModuleGraph throws ModuleResolveError {
  const entry = try findEntryModule(parsed, entryPath);
  let modules = buildResolvedModules(parsed, inout errors);
  markCompileTimeConstants(parsed, inout modules);
  // Each step needs the one before it.
  match (attempt attachForeignContracts(parsed, foreignContracts, inout modules)) {
    success => match (attempt validateNativeObjCSubclassDeclarations(parsed, modules)) {
      success => match (attempt prepareNativeObjCSubclassTypes(parsed, inout modules)) {
        success => match (attempt validateNativeObjCSubclassStorage(parsed, modules)) {
          success => {}
          failure(error) => errors.push(error);
        }
        failure(error) => errors.push(error);
      }
      failure(error) => errors.push(error);
    }
    failure(error) => errors.push(error);
  }
  match (attempt validateNativeCLayouts(parsed, modules)) {
    success => {}
    failure(error) => errors.push(error);
  }
  match (attempt validateOverloadSets(parsed, modules)) {
    success => {}
    failure(error) => errors.push(error);
  }
  match (attempt validateNativeCExports(parsed, modules)) {
    success => {}
    failure(error) => errors.push(error);
  }
  let index: usize = 0;
  while (index < parsed.length) {
    // Holds the errors in bodies, which are not listed.
    let report = ErrorReport({ collects: true });
    const failures = moduleTypeFailures(parsed[index], modules, index, inout report);
    for (const failure of failures) {
      if (!failure.error.dependent) errors.push(copy failure.error);
    }
    if (failures.length == 0) {
      const constantFailures = settleModuleConstants(parsed[index], inout modules, index, report);
      for (const failure of constantFailures) {
        if (!failure.error.dependent) errors.push(copy failure.error);
      }
    }
    index = index + 1;
  }
  const dependencyOrder = match (attempt resolveModuleOrder(parsed, modules, entry)) {
    success(order) => order;
    failure(error) => {
      errors.push(error);
      select Array<usize>();
    }
  };
  return ModuleGraph({ modules, dependencyOrder, entry });
}

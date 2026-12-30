import {
  NativeValueBinding,
  addValueBinding,
  valueBindingType,
} from "./semantic-flow-state.zs";
import {
  ModuleSymbolLocation,
  inferredTypeSymbolLocation,
  objectiveCClassExtends,
  objectiveCSuperclass,
  rebaseTypeName,
  transparentTypeName,
  typeSymbolLocation,
  iteratorTraitElement,
} from "./semantic-type-identities.zs";
import {
  genericTypeShape,
  isNullableTypeName,
  nullableTargetType,
  stringStartsWith,
} from "./semantic-type-shapes.zs";
import { overloadMethodName } from "./semantic-overloads.zs";
import { substituteGenericType } from "./semantic-type-ownership.zs";
import {
  ModuleFunctionSignature,
  ModuleMethodSignature,
  ModuleObjCAvailabilitySignature,
  ModuleObjCParameterProtocolSignature,
  ModuleObjCSelectorCallbackSignature,
  ModuleSymbolKind,
  ModuleTypeParameterConstraint,
  ModuleTypeSignature,
  ResolvedModule,
} from "./semantic-model.zs";
import {
  ExpressionKind,
  ExpressionTree,
  TypeParameter,
} from "./parser.zs";

export function memberTypeSymbolLocation(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in ownerType: String
): Option<ModuleSymbolLocation> {
  const location = match (inferredTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(value) => value;
    none => return Option<ModuleSymbolLocation>.none;
  };
  match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
    some(signature) => {
      if (signature.foreignKind != "objcInterface" || signature.foreignObjCSuperName.byteLength > 0
        || signature.methods.length > 0 || signature.fields.length > 0) return Option.some(location);
      // Complete an @class reference only; keep existing full definitions and
      // their contracts attached to their original import.
      let candidateModule: usize = 0;
      while (candidateModule < modules.length) {
        let candidateSymbol: usize = 0;
        while (candidateSymbol < modules[candidateModule].symbols.length) {
          match (in modules[candidateModule].symbols[candidateSymbol].typeSignature) {
            some(candidate) => {
              if (candidate.foreignKind == "objcInterface" && candidate.foreignNativeName == signature.foreignNativeName
                && (candidate.foreignObjCSuperName.byteLength > 0 || candidate.methods.length > 0 || candidate.fields.length > 0)) {
                return Option.some(ModuleSymbolLocation({ moduleIndex: candidateModule, symbolIndex: candidateSymbol }));
              }
            }
            none => {}
          }
          candidateSymbol = candidateSymbol + 1;
        }
        candidateModule = candidateModule + 1;
      }
    }
    none => {}
  }
  return Option.some(location);
}

export struct NativeMatchVariant {
  name: String;
  payloadType: String;
  payloadModuleIndex: usize;
  foreignMember: String = "";
  foreignValues: Array<String> = Array<String>();
  foreignFallback: boolean = false;
}

export struct NativeMatchShape {
  name: String;
  variants: Array<NativeMatchVariant>;
  foreignUnion: boolean = false;
  foreignDiscriminantMember: String = "";
  foreignDiscriminantType: String = "";
}

export struct NativeFieldShape {
  name: String;
  ownerName: String;
  ownerModuleIndex: usize;
  ownerSymbolIndex: usize;
  typeName: String;
  classProperty: boolean = false;
  executorAffinity: String;
  visibility: String;
  readonlyField: boolean;
  optionalField: boolean;
  foreignUnion: boolean;
  nativeSubclassStorage: boolean = false;
  foreignSize: boolean = false;
  viewLifetime: String;
  objectiveCGetter: String = "";
  objectiveCSetter: String = "";
  objectiveCAvailability: Array<ModuleObjCAvailabilitySignature> = Array<ModuleObjCAvailabilitySignature>();
}

export struct NativeAggregateConstructionShape {
  name: String;
  valueStruct: boolean;
  customDeinit: boolean;
  genericInstance: boolean;
  typeParameters: Array<String>;
  typeParameterConstraints: Array<ModuleTypeParameterConstraint>;
  fields: Array<String>;
  allFields: Array<String>;
}

export struct NativeMethodCallShape {
  name: String;
  ownerName: String;
  ownerModuleIndex: usize;
  ownerSymbolIndex: usize;
  // The method's place among its type's, its emitted name when it is a member
  // of an overload set, and its declaration's position.
  methodIndex: usize = 0;
  overloadMember: String = "";
  line: usize = 0;
  column: usize = 0;
  staticMethod: boolean;
  visibility: String;
  receiverMode: String;
  ownerTypeParameters: Array<String>;
  ownerTypeArguments: Array<String>;
  ownerTypeParameterConstraints: Array<ModuleTypeParameterConstraint>;
  signature: ModuleFunctionSignature;
  objectiveCSelector: String;
  objectiveCReturnsInstanceType: boolean;
  objectiveCNativeReturnType: String;
  objectiveCParameterNativeTypes: Array<String>;
  objectiveCParameterProtocols: Array<ModuleObjCParameterProtocolSignature>;
  // As ModuleMethodSignature.objectiveCBlockThreads.
  objectiveCBlockThreads: Array<String> = Array<String>();
  objectiveCSelectorCallbacks: Array<ModuleObjCSelectorCallbackSignature> = Array<ModuleObjCSelectorCallbackSignature>();
  objectiveCConsumesSelf: boolean = false;
  objectiveCConsumedParameters: Array<usize> = Array<usize>();
  objectiveCVariadic: boolean = false;
  objectiveCAvailability: Array<ModuleObjCAvailabilitySignature> = Array<ModuleObjCAvailabilitySignature>();
  objectiveCAsyncCallbackParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncResultParameter: Option<usize> = Option<usize>.none;
  objectiveCAsyncErrorParameter: Option<usize> = Option<usize>.none;
  cppNativeName: String = "";
  cppArgumentTypes: Array<String> = Array<String>();
}

function objcSelectorLabelAt(in selector: String, target: usize): String {
  if (target == 0) return "";
  let segment: usize = 0;
  let start: usize = 0;
  let index: usize = 0;
  while (index < selector.byteLength) {
    if (selector.byteAt(index) == 58) {
      if (segment == target) return selector.copyBytes(start, index);
      segment = segment + 1;
      start = index + 1;
    }
    index = index + 1;
  }
  return "";
}

// Whether an Objective-C method takes an `NSError **` after its parameters,
// which Z reads as `throws`.
export function reportsObjCError(in method: ModuleMethodSignature): boolean {
  return method.objectiveCSelector.byteLength > 0 && method.signature.errorType.byteLength > 0
    && !method.signature.asynchronous;
}

// Whether another method of the class takes the same arguments and also reports
// its error, as `arrayWithContentsOfURL:error:` does beside
// `arrayWithContentsOfURL:`. Without the error parameter the two are called
// alike, and Apple's headers replace the silent one with the other.
function hasReportingTwin(in methods: Array<ModuleMethodSignature>, target: usize): boolean {
  const silent = view methods[target];
  if (silent.objectiveCSelector.byteLength == 0 || reportsObjCError(silent)) return false;
  for (const method of methods) {
    if (method.name == silent.name && method.staticMethod == silent.staticMethod && reportsObjCError(method)
      && method.signature.parameterTypes.length == silent.signature.parameterTypes.length
      && stringStartsWith(method.objectiveCSelector, silent.objectiveCSelector)) return true;
  }
  return false;
}

// Whether an Objective-C method writes an error or an object through a
// pointer. Z calls these, but can't yet be the one that writes.
export function fillsObjCObjects(in method: ModuleMethodSignature): boolean {
  if (method.objectiveCSelector.byteLength == 0) return false;
  for (const mode of method.signature.parameterModes) {
    if (mode == "out") return true;
  }
  return reportsObjCError(method);
}

// The C type that is an object, such as `CGContextRef`, that a method takes or
// gives, or an empty string. Z casts these in a call, but not yet in a method
// that Objective-C calls.
export function bridgedMethodType(in method: ModuleMethodSignature): String {
  let types = copy method.objectiveCParameterNativeTypes;
  types.push(copy method.objectiveCNativeReturnType);
  for (const type_ of types) {
    if (!stringStartsWith(type_, "__bridge")) continue;
    let start: usize = 0;
    while (start < type_.byteLength && type_.byteAt(start) != 32) {
      start = start + 1;
    }
    start = start + 1;
    let end = start;
    while (end < type_.byteLength && type_.byteAt(end) != 32) {
      end = end + 1;
    }
    return type_.copyBytes(start, end);
  }
  return "";
}

export function objcMethodLabelsMatch(
  in method: ModuleMethodSignature,
  in labels: Array<String>
): boolean {
  if (method.objectiveCSelector.byteLength == 0) return true;
  let usesLabels = false;
  for (const label of labels) {
    if (label.byteLength > 0) usesLabels = true;
  }
  if (!usesLabels) return true;
  if (labels.length > 0 && labels[0].byteLength > 0) return false;
  let index: usize = 1;
  while (index < labels.length) {
    if (
      labels[index].byteLength == 0
      || labels[index] != objcSelectorLabelAt(
        method.objectiveCSelector,
        index
      )
    ) return false;
    index = index + 1;
  }
  return true;
}

function matchVariant(
  in name: String,
  in payloadType: String,
  payloadModuleIndex: usize
): NativeMatchVariant {
  return NativeMatchVariant({
    name: name.copyBytes(0, name.byteLength),
    payloadType: payloadType.copyBytes(0, payloadType.byteLength),
    payloadModuleIndex,
  });
}

export function matchShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in subjectType: String
): Option<NativeMatchShape> {
  if (stringStartsWith(subjectType, "view ") && subjectType.byteLength > 5) {
    const target = subjectType.copyBytes(5, subjectType.byteLength);
    return matchShape(modules, moduleIndex, target);
  }
  if (subjectType == "OnceState") {
    let variants = Array<NativeMatchVariant>();
    variants.push(matchVariant("empty", "", moduleIndex));
    variants.push(matchVariant("initialized", "", moduleIndex));
    variants.push(matchVariant("closed", "", moduleIndex));
    return Option.some(NativeMatchShape({
      name: "OnceState",
      variants,
    }));
  }
  match (genericTypeShape(subjectType)) {
    some(generic) => {
      if (generic.base == "Option" && generic.arguments.length == 1) {
        let variants = Array<NativeMatchVariant>();
        variants.push(matchVariant("some", generic.arguments[0], moduleIndex));
        variants.push(matchVariant("none", "", moduleIndex));
        return Option.some(NativeMatchShape({
          name: subjectType.copyBytes(0, subjectType.byteLength),
          variants,
        }));
      }
      if (generic.base == "Result" && generic.arguments.length == 2) {
        let variants = Array<NativeMatchVariant>();
        let successType = "";
        if (generic.arguments[0] != "void") {
          successType = generic.arguments[0].copyBytes(0, generic.arguments[0].byteLength);
        }
        variants.push(matchVariant("success", successType, moduleIndex));
        variants.push(matchVariant("failure", generic.arguments[1], moduleIndex));
        return Option.some(NativeMatchShape({
          name: subjectType.copyBytes(0, subjectType.byteLength),
          variants,
        }));
      }
      if (generic.base == "GeneratorStep" && generic.arguments.length == 2) {
        let variants = Array<NativeMatchVariant>();
        variants.push(matchVariant("yielded", generic.arguments[0], moduleIndex));
        variants.push(matchVariant("complete", generic.arguments[1], moduleIndex));
        return Option.some(NativeMatchShape({
          name: subjectType.copyBytes(0, subjectType.byteLength),
          variants,
        }));
      }
    }
    none => {}
  }
  match (inferredTypeSymbolLocation(modules, moduleIndex, subjectType)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          if (signature.foreignDiscriminantMember.byteLength > 0) {
            let variants = Array<NativeMatchVariant>();
            for (const variant of signature.foreignUnionVariants) {
              let payloadType = "";
              if (variant.payloadType.byteLength > 0) {
                payloadType = rebaseTypeName(
                  modules,
                  location.moduleIndex,
                  moduleIndex,
                  variant.payloadType
                );
              }
              let values = Array<String>();
              for (const value of variant.values) {
                values.push(value.copyBytes(0, value.byteLength));
              }
              variants.push(NativeMatchVariant({
                name: variant.name.copyBytes(0, variant.name.byteLength),
                payloadType,
                payloadModuleIndex: moduleIndex,
                foreignMember: variant.member.copyBytes(0, variant.member.byteLength),
                foreignValues: values,
                foreignFallback: false,
              }));
            }
            variants.push(NativeMatchVariant({
              name: signature.foreignFallbackVariant.copyBytes(
                0,
                signature.foreignFallbackVariant.byteLength
              ),
              payloadType: rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                signature.foreignDiscriminantType
              ),
              payloadModuleIndex: moduleIndex,
              foreignMember: "",
              foreignValues: Array<String>(),
              foreignFallback: true,
            }));
            return Option.some(NativeMatchShape({
              name: subjectType.copyBytes(0, subjectType.byteLength),
              variants,
              foreignUnion: true,
              foreignDiscriminantMember:
                signature.foreignDiscriminantMember.copyBytes(
                  0,
                  signature.foreignDiscriminantMember.byteLength
                ),
              foreignDiscriminantType: rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                signature.foreignDiscriminantType
              ),
            }));
          }
        }
        none => {}
      }
      if (
        modules[location.moduleIndex].symbols[location.symbolIndex].kind
        != ModuleSymbolKind.enumSymbol
      ) {
        return Option<NativeMatchShape>.none;
      }
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          let variants = Array<NativeMatchVariant>();
          for (const variant of signature.variants) {
            let payloadType = "";
            if (variant.payloadType.byteLength > 0) {
              payloadType = rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                variant.payloadType
              );
            }
            variants.push(matchVariant(
              variant.name,
              payloadType,
              moduleIndex
            ));
          }
          return Option.some(NativeMatchShape({
            name: subjectType.copyBytes(0, subjectType.byteLength),
            variants,
          }));
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeMatchShape>.none;
}

export function matchVariantIndex(
  in shape: NativeMatchShape,
  in name: String
): usize {
  let index: usize = 0;
  while (index < shape.variants.length) {
    if (shape.variants[index].name == name) return index;
    index = index + 1;
  }
  return shape.variants.length;
}

export function isKnownMatchVariant(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in subjectType: String,
  in variantName: String
): boolean {
  return match (matchShape(modules, moduleIndex, subjectType)) {
    some(shape) => matchVariantIndex(shape, variantName) < shape.variants.length;
    none => false;
  };
}

export function aggregateFieldShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in fieldName: String
): Option<NativeFieldShape> {
  if (fieldName == "byteOffset"
    && transparentTypeName(modules, moduleIndex, ownerType) == "__z_std_text_Utf8Error") {
    return Option.some(NativeFieldShape({ name: "byteOffset",
      ownerName: copy ownerType, ownerModuleIndex: moduleIndex, ownerSymbolIndex: 0,
      typeName: "usize", executorAffinity: "", visibility: "public",
      readonlyField: true, optionalField: false, foreignUnion: false, viewLifetime: "" }));
  }
  let arguments = Array<String>();
  match (genericTypeShape(ownerType)) {
    some(generic) => {
      for (const argument of generic.arguments) {
        arguments.push(argument.copyBytes(0, argument.byteLength));
      }
      if (
        (generic.base == "Channel.Endpoints" || generic.base == "Channel.OneshotEndpoints")
        && generic.arguments.length == 1
        && (fieldName == "sender" || fieldName == "receiver")
      ) {
        const sender = generic.base == "Channel.Endpoints" ? "Sender" : "OneshotSender";
        const endpoint = fieldName == "sender" ? sender : "Receiver";
        return Option.some(NativeFieldShape({
          name: fieldName.copyBytes(0, fieldName.byteLength),
          ownerName: ownerType.copyBytes(0, ownerType.byteLength),
          ownerModuleIndex: moduleIndex,
          ownerSymbolIndex: 0,
          typeName: `${endpoint}<${generic.arguments[0]}>`,
          executorAffinity: "",
          visibility: "public",
          readonlyField: true,
          optionalField: false,
          foreignUnion: false,
          viewLifetime: "",
        }));
      }
      if (
        generic.base == "ChannelClosed"
        && generic.arguments.length == 1
        && fieldName == "value"
      ) {
        return Option.some(NativeFieldShape({
          name: "value",
          ownerName: ownerType.copyBytes(0, ownerType.byteLength),
          ownerModuleIndex: moduleIndex,
          ownerSymbolIndex: 0,
          typeName: generic.arguments[0].copyBytes(
            0,
            generic.arguments[0].byteLength
          ),
          executorAffinity: "",
          visibility: "public",
          readonlyField: true,
          optionalField: false,
          foreignUnion: false,
          viewLifetime: "",
        }));
      }
      if (generic.base == "Map.Entry" && generic.arguments.length == 2) {
        let fieldType = "";
        if (fieldName == "key") {
          fieldType = generic.arguments[0].copyBytes(
            0,
            generic.arguments[0].byteLength
          );
        } else if (fieldName == "value") {
          fieldType = generic.arguments[1].copyBytes(
            0,
            generic.arguments[1].byteLength
          );
        }
        if (fieldType.byteLength > 0) {
          return Option.some(NativeFieldShape({
            name: fieldName.copyBytes(0, fieldName.byteLength),
            ownerName: ownerType.copyBytes(0, ownerType.byteLength),
            ownerModuleIndex: moduleIndex,
            ownerSymbolIndex: 0,
            typeName: move fieldType,
            executorAffinity: "",
            visibility: "public",
            readonlyField: true,
            optionalField: false,
            foreignUnion: false,
            viewLifetime: "",
          }));
        }
      }
    }
    none => {}
  }
  match (memberTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          if (arguments.length == 0 && signature.typeParameters.length > 0) {
            // A transparent alias supplies its target's type arguments:
            // `type Ints = Pair<i32>`.
            const target = transparentTypeName(modules, moduleIndex, ownerType);
            match (genericTypeShape(target)) {
              some(generic) => {
                for (const argument of generic.arguments) {
                  arguments.push(copy argument);
                }
              }
              none => {}
            }
          }
          let substitutions = Array<NativeValueBinding>();
          let typeIndex: usize = 0;
          while (
            typeIndex < signature.typeParameters.length
            && typeIndex < arguments.length
          ) {
            addValueBinding(
              inout substitutions,
              signature.typeParameters[typeIndex],
              arguments[typeIndex]
            );
            typeIndex = typeIndex + 1;
          }
          const genericSubclass = signature.foreignKind == "objcSubclass" && signature.typeParameters.length > 0;
          for (const field of signature.fields) {
            // A generic subclass lists its bound's properties, but an instance
            // has its superclass's: NSPanel makes writable one that NSWindow
            // only reads.
            if (genericSubclass && field.objectiveCGetter.byteLength > 0) continue;
            if (field.name == fieldName && !field.classProperty) {
              const fieldType = rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                field.typeName
              );
              return Option.some(NativeFieldShape({
                name: field.name.copyBytes(0, field.name.byteLength),
                ownerName: modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
                  0,
                  modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
                ),
                ownerModuleIndex: location.moduleIndex,
                ownerSymbolIndex: location.symbolIndex,
                typeName: substituteGenericType(fieldType, substitutions),
                classProperty: false,
                executorAffinity: field.executorAffinity.copyBytes(
                  0,
                  field.executorAffinity.byteLength
                ),
                visibility: field.visibility.copyBytes(0, field.visibility.byteLength),
                readonlyField: field.readonlyField,
                optionalField: field.optionalField,
                nativeSubclassStorage: signature.foreignKind == "objcSubclass" && field.objectiveCGetter.byteLength == 0,
                foreignSize: field.foreignSize,
                foreignUnion: signature.foreignKind == "union"
                  || (
                    signature.foreignKind == "record"
                    && signature.foreignLayout == "union"
                  ),
                viewLifetime: field.viewLifetime.copyBytes(
                  0,
                  field.viewLifetime.byteLength
                ),
                objectiveCGetter: field.objectiveCGetter.copyBytes(
                  0,
                  field.objectiveCGetter.byteLength
                ),
                objectiveCSetter: field.objectiveCSetter.copyBytes(
                  0,
                  field.objectiveCSetter.byteLength
                ),
                objectiveCAvailability: copy field.objectiveCAvailability,
              }));
            }
          }
          if (genericSubclass) {
            const superclass = objectiveCSuperclass(modules, moduleIndex, ownerType, location);
            return aggregateFieldShape(modules, moduleIndex, superclass, fieldName);
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeFieldShape>.none;
}

export function objectiveCClassPropertyShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in propertyName: String
): Option<NativeFieldShape> {
  match (memberTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[
        location.symbolIndex
      ].typeSignature) {
        some(signature) => {
          if (signature.foreignKind != "objcInterface" && signature.foreignKind != "objcSubclass") {
            return Option<NativeFieldShape>.none;
          }
          for (const field of signature.fields) {
            if (!field.classProperty || field.name != propertyName) continue;
            return Option.some(NativeFieldShape({
              name: field.name.copyBytes(0, field.name.byteLength),
              ownerName: modules[location.moduleIndex].symbols[
                location.symbolIndex
              ].name.copyBytes(
                0,
                modules[location.moduleIndex].symbols[
                  location.symbolIndex
                ].name.byteLength
              ),
              ownerModuleIndex: location.moduleIndex,
              ownerSymbolIndex: location.symbolIndex,
              typeName: rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                field.typeName
              ),
              classProperty: true,
              executorAffinity: field.executorAffinity.copyBytes(
                0,
                field.executorAffinity.byteLength
              ),
              visibility: field.visibility.copyBytes(
                0,
                field.visibility.byteLength
              ),
              readonlyField: field.readonlyField,
              optionalField: field.optionalField,
              foreignUnion: false,
              viewLifetime: field.viewLifetime.copyBytes(
                0,
                field.viewLifetime.byteLength
              ),
              objectiveCGetter: field.objectiveCGetter.copyBytes(
                0,
                field.objectiveCGetter.byteLength
              ),
              objectiveCSetter: field.objectiveCSetter.copyBytes(
                0,
                field.objectiveCSetter.byteLength
              ),
              objectiveCAvailability: copy field.objectiveCAvailability,
            }));
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeFieldShape>.none;
}

export function activeOwnerMatches(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in field: NativeFieldShape
): boolean {
  const ownerType = valueBindingType(bindings, "__z_native_owner_type");
  if (ownerType.byteLength == 0) return false;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => location.moduleIndex == field.ownerModuleIndex
      && location.symbolIndex == field.ownerSymbolIndex;
    none => false;
  };
}

export function aggregateConstructionShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): Option<NativeAggregateConstructionShape> {
  if (typeName == "__z_std_text_Utf8Error") {
    return Option.some(NativeAggregateConstructionShape({
      name: "__z_std_text_Utf8Error", valueStruct: true, customDeinit: false, genericInstance: false,
      typeParameters: Array<String>(), typeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
      fields: Array<String>("byteOffset"), allFields: Array<String>("byteOffset"),
    }));
  }
  match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(signature) => {
          let typeParameters = Array<String>();
          for (const parameter of signature.typeParameters) {
            typeParameters.push(parameter.copyBytes(0, parameter.byteLength));
          }
          let genericInstance = false;
          match (genericTypeShape(typeName)) {
            some(generic) => genericInstance = true;
            none => {}
          }
          let typeParameterConstraints = Array<ModuleTypeParameterConstraint>();
          for (const constraint of signature.typeParameterConstraints) {
            typeParameterConstraints.push(ModuleTypeParameterConstraint({
              parameter: constraint.parameter.copyBytes(0, constraint.parameter.byteLength),
              traitName: rebaseTypeName(
                modules,
                location.moduleIndex,
                moduleIndex,
                constraint.traitName
              ),
            }));
          }
          let fields = Array<String>();
          let allFields = Array<String>();
          for (const field of signature.fields) {
            allFields.push(field.name.copyBytes(0, field.name.byteLength));
            if (!field.hasDefault) {
              fields.push(field.name.copyBytes(0, field.name.byteLength));
            }
          }
          return Option.some(NativeAggregateConstructionShape({
            name: modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
              0,
              modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
            ),
            valueStruct: modules[location.moduleIndex].symbols[
              location.symbolIndex
            ].kind == ModuleSymbolKind.structSymbol,
            customDeinit: signature.customDeinit,
            genericInstance,
            typeParameters,
            typeParameterConstraints,
            fields,
            allFields,
          }));
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeAggregateConstructionShape>.none;
}

export function rebaseModuleFunctionSignature(
  in modules: Array<ResolvedModule>,
  fromModuleIndex: usize,
  toModuleIndex: usize,
  in signature: ModuleFunctionSignature
): ModuleFunctionSignature {
  let typeParameters = Array<String>();
  for (const parameter of signature.typeParameters) {
    typeParameters.push(parameter.copyBytes(0, parameter.byteLength));
  }
  let typeParameterConstraints = Array<ModuleTypeParameterConstraint>();
  for (const constraint of signature.typeParameterConstraints) {
    typeParameterConstraints.push(ModuleTypeParameterConstraint({
      parameter: constraint.parameter.copyBytes(0, constraint.parameter.byteLength),
      traitName: rebaseTypeName(
        modules,
        fromModuleIndex,
        toModuleIndex,
        constraint.traitName
      ),
    }));
  }
  let parameterModes = Array<String>();
  for (const mode of signature.parameterModes) {
    parameterModes.push(mode.copyBytes(0, mode.byteLength));
  }
  let parameterTypes = Array<String>();
  for (const typeName of signature.parameterTypes) {
    parameterTypes.push(rebaseTypeName(
      modules,
      fromModuleIndex,
      toModuleIndex,
      typeName
    ));
  }
  let errorType = "";
  if (signature.errorType.byteLength > 0) {
    errorType = rebaseTypeName(
      modules,
      fromModuleIndex,
      toModuleIndex,
      signature.errorType
    );
  }
  let invalidatesParameters = Array<usize>();
  for (const parameter of signature.invalidatesParameters) {
    invalidatesParameters.push(parameter);
  }
  let invalidatesLifetimes = Array<String>();
  for (const lifetime of signature.invalidatesLifetimes) {
    invalidatesLifetimes.push(lifetime.copyBytes(0, lifetime.byteLength));
  }
  let viewParameters = Array<usize>();
  for (const parameter of signature.viewParameters) {
    viewParameters.push(parameter);
  }
  let classIdentityFieldNames = Array<String>();
  for (const field of signature.classIdentityFieldNames) {
    classIdentityFieldNames.push(field.copyBytes(0, field.byteLength));
  }
  let classIdentityParameterIndices = Array<usize>();
  for (const parameter of signature.classIdentityParameterIndices) {
    classIdentityParameterIndices.push(parameter);
  }
  return ModuleFunctionSignature({
    borrowedEnvironment: signature.borrowedEnvironment,
    nonEscapingParameters: copy signature.nonEscapingParameters,
    asynchronous: signature.asynchronous,
    executorAffinity: signature.executorAffinity.copyBytes(0, signature.executorAffinity.byteLength),
    threadContract: signature.threadContract.copyBytes(0, signature.threadContract.byteLength),
    typeParameters,
    typeParameterConstraints,
    parameterModes,
    parameterTypes,
    defaultedParameters: signature.defaultedParameters,
    variadic: signature.variadic,
    viewParameter: signature.viewParameter,
    viewParameters,
    classIdentitySource: signature.classIdentitySource.copyBytes(
      0,
      signature.classIdentitySource.byteLength
    ),
    classIdentityFieldNames,
    classIdentityParameterIndices,
    invalidatesParameters,
    invalidatesLifetimes,
    foreignResultAcquire: copy signature.foreignResultAcquire,
    comCall: copy signature.comCall,
    returnType: rebaseTypeName(
      modules,
      fromModuleIndex,
      toModuleIndex,
      signature.returnType
    ),
    errorType,
  });
}

// One method of a type as a call reads it: its types named from `moduleIndex`.
function methodShapeAt(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in location: ModuleSymbolLocation,
  in typeSignature: ModuleTypeSignature,
  methodIndex: usize,
  in ownerArguments: Array<String>
): NativeMethodCallShape {
  const method = view typeSignature.methods[methodIndex];
  let ownerTypeParameters = Array<String>();
  for (const parameter of typeSignature.typeParameters) {
    ownerTypeParameters.push(parameter.copyBytes(0, parameter.byteLength));
  }
  let ownerTypeParameterConstraints = Array<ModuleTypeParameterConstraint>();
  for (const constraint of typeSignature.typeParameterConstraints) {
    ownerTypeParameterConstraints.push(ModuleTypeParameterConstraint({
      parameter: constraint.parameter.copyBytes(0, constraint.parameter.byteLength),
      traitName: rebaseTypeName(
        modules,
        location.moduleIndex,
        moduleIndex,
        constraint.traitName
      ),
    }));
  }
  let candidateOwnerArguments = Array<String>();
  for (const argument of ownerArguments) {
    candidateOwnerArguments.push(argument.copyBytes(
      0,
      argument.byteLength
    ));
  }
  let nativeParameterTypes = Array<String>();
  for (const typeName of method.objectiveCParameterNativeTypes) {
    nativeParameterTypes.push(typeName.copyBytes(
      0,
      typeName.byteLength
    ));
  }
  let nativeParameterProtocols =
    Array<ModuleObjCParameterProtocolSignature>();
  for (const protocol of method.objectiveCParameterProtocols) {
    nativeParameterProtocols.push(
      ModuleObjCParameterProtocolSignature({
        parameterIndex: protocol.parameterIndex,
        protocolName: rebaseTypeName(
          modules,
          location.moduleIndex,
          moduleIndex,
          protocol.protocolName
        ),
      })
    );
  }
  let selectorCallbacks = copy method.objectiveCSelectorCallbacks;
  let selectorIndex: usize = 0;
  while (selectorIndex < selectorCallbacks.length) {
    selectorCallbacks[selectorIndex].signature = rebaseModuleFunctionSignature(modules, location.moduleIndex, moduleIndex, method.objectiveCSelectorCallbacks[selectorIndex].signature);
    selectorIndex = selectorIndex + 1;
  }
  return NativeMethodCallShape({
    name: method.name.copyBytes(0, method.name.byteLength),
    ownerName: modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
      0,
      modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
    ),
    ownerModuleIndex: location.moduleIndex,
    ownerSymbolIndex: location.symbolIndex,
    methodIndex,
    overloadMember: method.overloaded ? overloadMethodName(method) : "",
    line: method.line,
    column: method.column,
    staticMethod: method.staticMethod,
    visibility: method.visibility.copyBytes(0, method.visibility.byteLength),
    receiverMode: method.receiverMode.copyBytes(0, method.receiverMode.byteLength),
    ownerTypeParameters,
    ownerTypeArguments: candidateOwnerArguments,
    ownerTypeParameterConstraints,
    signature: rebaseModuleFunctionSignature(
      modules,
      location.moduleIndex,
      moduleIndex,
      method.signature
    ),
    objectiveCSelector: method.objectiveCSelector.copyBytes(
      0,
      method.objectiveCSelector.byteLength
    ),
    objectiveCReturnsInstanceType:
      method.objectiveCReturnsInstanceType,
    objectiveCNativeReturnType: method.objectiveCNativeReturnType.copyBytes(
      0,
      method.objectiveCNativeReturnType.byteLength
    ),
    objectiveCParameterNativeTypes: nativeParameterTypes,
    objectiveCParameterProtocols: nativeParameterProtocols,
    objectiveCBlockThreads: copy method.objectiveCBlockThreads,
    objectiveCSelectorCallbacks: selectorCallbacks,
    objectiveCConsumesSelf: method.objectiveCConsumesSelf,
    objectiveCConsumedParameters: copy method.objectiveCConsumedParameters,
    objectiveCVariadic: method.objectiveCVariadic,
    objectiveCAvailability: copy method.objectiveCAvailability,
    objectiveCAsyncCallbackParameter:
      method.objectiveCAsyncCallbackParameter,
    objectiveCAsyncResultParameter:
      method.objectiveCAsyncResultParameter,
    objectiveCAsyncErrorParameter:
      method.objectiveCAsyncErrorParameter,
    cppNativeName: method.cppNativeName.copyBytes(0, method.cppNativeName.byteLength),
    cppArgumentTypes: copy method.cppArgumentTypes,
  });
}

// The members of the overload set a method call names, in declaration order;
// none when the name is not one.
export function overloadedMethodShapes(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in methodName: String,
  staticMethod: boolean
): Array<NativeMethodCallShape> {
  return namedMethodShapes(modules, moduleIndex, ownerType, methodName, staticMethod, true);
}

// Every static, or every instance, method of one name, in declaration order.
export function namedMethodShapes(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in methodName: String,
  staticMethod: boolean,
  overloadedOnly: boolean
): Array<NativeMethodCallShape> {
  let members = Array<NativeMethodCallShape>();
  let ownerArguments = Array<String>();
  match (genericTypeShape(ownerType)) {
    some(generic) => ownerArguments = copy generic.arguments;
    none => {}
  }
  match (memberTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => {
      match (in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature) {
        some(typeSignature) => {
          let methodIndex: usize = 0;
          while (methodIndex < typeSignature.methods.length) {
            const method = view typeSignature.methods[methodIndex];
            if ((method.overloaded || !overloadedOnly) && method.name == methodName
              && method.staticMethod == staticMethod) {
              members.push(methodShapeAt(modules, moduleIndex, location, typeSignature, methodIndex, ownerArguments));
            }
            methodIndex = methodIndex + 1;
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return members;
}

export function methodCallShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in ownerType: String,
  in methodName: String,
  staticMethod: boolean,
  argumentCount: usize,
  in argumentLabels: Array<String>
): Option<NativeMethodCallShape> {
  return methodCallShapeWithOptional(modules, moduleIndex, ownerType, methodName, staticMethod, argumentCount, argumentLabels, false);
}

export function methodCallShapeWithOptional(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in ownerType: String,
  in methodName: String, staticMethod: boolean, argumentCount: usize,
  in argumentLabels: Array<String>, includeOptional: boolean
): Option<NativeMethodCallShape> {
  let ownerArguments = Array<String>();
  match (genericTypeShape(ownerType)) {
    some(generic) => {
      for (const argument of generic.arguments) {
        ownerArguments.push(argument.copyBytes(0, argument.byteLength));
      }
    }
    none => {}
  }
  match (memberTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
      ) {
        some(typeSignature) => {
          if (ownerArguments.length == 0 && typeSignature.typeParameters.length > 0) {
            // As for fields, a transparent alias supplies its target's type
            // arguments: `type Ints = Pair<i32>`.
            const target = transparentTypeName(modules, moduleIndex, ownerType);
            match (genericTypeShape(target)) {
              some(generic) => {
                for (const argument of generic.arguments) { ownerArguments.push(copy argument); }
              }
              none => {}
            }
          }
          let matched = Option<NativeMethodCallShape>.none;
          let matchCount: usize = 0;
          // Methods whose native signature has exactly these arguments.
          let plainCount: usize = 0;
          let plain: usize = 0;
          let methodIndex: usize = 0;
          for (const method of typeSignature.methods) {
            const candidate = methodIndex;
            methodIndex = methodIndex + 1;
            if (!includeOptional && !method.objectiveCRequired && method.objectiveCImplementationSelector.byteLength == 0) continue;
            if (method.name != methodName || method.staticMethod != staticMethod) continue;
            if (
              method.objectiveCSelector.byteLength > 0
              && (
                method.signature.parameterTypes.length != argumentCount
                || !objcMethodLabelsMatch(method, argumentLabels)
              )
            ) continue;
            // C++ overloads of one name first narrow by arity.
            if (
              method.cppOverloaded
              && method.signature.parameterTypes.length != argumentCount
            ) continue;
            if (hasReportingTwin(typeSignature.methods, candidate)) continue;
            matched = Option.some(methodShapeAt(modules, moduleIndex, location, typeSignature, candidate, ownerArguments));
            matchCount = matchCount + 1;
            if (!reportsObjCError(method)) {
              plain = candidate;
              plainCount = plainCount + 1;
            }
          }
          if (matchCount == 1) return matched;
          // `writeToFile(path, true)` means `writeToFile:atomically:`. Labels
          // reach `writeToFile:options:error:`.
          if (matchCount > 1 && plainCount == 1) {
            return Option.some(methodShapeAt(modules, moduleIndex, location, typeSignature, plain, ownerArguments));
          }
          if (
            matchCount == 0
            && typeSignature.foreignObjCSuperName.byteLength > 0
          ) {
            const superType = objectiveCSuperclass(modules, moduleIndex, ownerType, location);
            const inherited = methodCallShapeWithOptional(
              modules,
              moduleIndex,
              superType,
              methodName,
              staticMethod,
              argumentCount,
              argumentLabels,
              includeOptional
            );
            match (inherited) {
              some(method) => {
                let rebound = move method;
                const dynamicOwner = view modules[location.moduleIndex].symbols[
                  location.symbolIndex
                ];
                rebound.ownerName = dynamicOwner.name.copyBytes(
                  0,
                  dynamicOwner.name.byteLength
                );
                rebound.ownerModuleIndex = location.moduleIndex;
                rebound.ownerSymbolIndex = location.symbolIndex;
                if (rebound.objectiveCReturnsInstanceType) {
                  rebound.signature.returnType = isNullableTypeName(rebound.signature.returnType)
                    ? `${ownerType} | null`
                    : ownerType.copyBytes(0, ownerType.byteLength);
                }
                return Option.some(move rebound);
              }
              none => {}
            }
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeMethodCallShape>.none;
}

// The candidate-th C++ method named `methodName` with `argumentCount`
// parameters on a C++ value type, for overload selection.
export function cxxMethodCallShape(
  in modules: Array<ResolvedModule>, moduleIndex: usize, in ownerType: String,
  in methodName: String, argumentCount: usize, candidate: usize
): Option<NativeMethodCallShape> {
  match (memberTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[location.symbolIndex].typeSignature
      ) {
        some(typeSignature) => {
          if (
            typeSignature.foreignKind != "value"
            && typeSignature.foreignKind != "moveValue"
          ) return Option<NativeMethodCallShape>.none;
          let seen: usize = 0;
          for (const method of typeSignature.methods) {
            if (
              method.name != methodName
              || method.staticMethod
              || method.cppNativeName.byteLength == 0
              || method.signature.parameterTypes.length != argumentCount
            ) continue;
            if (seen != candidate) {
              seen = seen + 1;
              continue;
            }
            let signature = rebaseModuleFunctionSignature(
              modules,
              location.moduleIndex,
              moduleIndex,
              method.signature
            );
            signature.parameterNames = copy method.signature.parameterNames;
            const shape = NativeMethodCallShape({
              name: method.name.copyBytes(0, method.name.byteLength),
              ownerName: modules[location.moduleIndex].symbols[location.symbolIndex].name.copyBytes(
                0,
                modules[location.moduleIndex].symbols[location.symbolIndex].name.byteLength
              ),
              ownerModuleIndex: location.moduleIndex,
              ownerSymbolIndex: location.symbolIndex,
              staticMethod: false,
              visibility: method.visibility.copyBytes(0, method.visibility.byteLength),
              receiverMode: method.receiverMode.copyBytes(0, method.receiverMode.byteLength),
              ownerTypeParameters: Array<String>(),
              ownerTypeArguments: Array<String>(),
              ownerTypeParameterConstraints: Array<ModuleTypeParameterConstraint>(),
              signature,
              objectiveCSelector: "",
              objectiveCReturnsInstanceType: false,
              objectiveCNativeReturnType: "",
              objectiveCParameterNativeTypes: Array<String>(),
              objectiveCParameterProtocols: Array<ModuleObjCParameterProtocolSignature>(),
              cppNativeName: method.cppNativeName.copyBytes(0, method.cppNativeName.byteLength),
              cppArgumentTypes: copy method.cppArgumentTypes,
            });
            return Option<NativeMethodCallShape>.some(move shape);
          }
        }
        none => {}
      }
    }
    none => {}
  }
  return Option<NativeMethodCallShape>.none;
}

function typeParameterMarkerName(in parameter: String): String {
  return `__z_native_type_parameter:${parameter}`;
}

function typeParameterConstraintName(in parameter: String): String {
  return `__z_native_type_parameter_constraint:${parameter}`;
}

export function addTypeParameterBindings(
  inout bindings: Array<NativeValueBinding>,
  in parameters: Array<TypeParameter>
): void {
  for (const parameter of parameters) {
    const markerName = typeParameterMarkerName(parameter.name);
    const constraintName = typeParameterConstraintName(parameter.name);
    addValueBinding(inout bindings, markerName, "");
    for (const constraint of parameter.constraints) {
      addValueBinding(
        inout bindings,
        constraintName,
        constraint.name
      );
    }
  }
}

export function typeParameterConstraintTraits(
  in bindings: Array<NativeValueBinding>,
  in parameter: String
): Array<String> {
  let constraints = Array<String>();
  const markerName = typeParameterMarkerName(parameter);
  const constraintName = typeParameterConstraintName(parameter);
  let markerIndex = bindings.length;
  while (markerIndex > 0) {
    markerIndex = markerIndex - 1;
    if (bindings[markerIndex].name == markerName) break;
  }
  if (bindings.length == 0 || bindings[markerIndex].name != markerName) return constraints;
  let index = markerIndex + 1;
  while (index < bindings.length) {
    if (bindings[index].name == constraintName) {
      constraints.push(bindings[index].typeName.copyBytes(0, bindings[index].typeName.byteLength));
    }
    index = index + 1;
  }
  return constraints;
}

// The T of the `Iterator<T>` that bounds a type parameter of the body being
// checked, or "" for any other type.
export function boundIteratorElementType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in typeName: String
): String {
  const constraints = typeParameterConstraintTraits(bindings, typeName);
  for (const constraint of constraints) {
    const element = iteratorTraitElement(modules, moduleIndex, constraint);
    if (element.byteLength > 0) return element;
  }
  return "";
}

// The Objective-C class a value of `typeName` is used as. In a generic body a
// type parameter that a class bounds has that class's members and converts to
// it; nullable when `typeName` is. Any other type stands for itself.
export function boundObjectiveCClass(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in typeName: String
): String {
  const target = nullableTargetType(typeName);
  const nullable = target.byteLength > 0;
  const parameter = nullable ? copy target : copy typeName;
  const constraints = typeParameterConstraintTraits(bindings, parameter);
  for (const constraint of constraints) {
    if (!objectiveCClassExtends(modules, moduleIndex, constraint, constraint)) continue;
    return nullable ? `${constraint} | null` : copy constraint;
  }
  return copy typeName;
}

// Whether `typeName` names a type parameter of the body being checked: a
// decision that depends on it is made per instance, where it is concrete.
export function typeMentionsActiveTypeParameter(
  in bindings: Array<NativeValueBinding>,
  in typeName: String
): boolean {
  const prefix = "__z_native_type_parameter:";
  for (const binding of bindings) {
    if (binding.name.byteLength <= prefix.byteLength) continue;
    if (binding.name.copyBytes(0, prefix.byteLength) != prefix) continue;
    const parameter = binding.name.copyBytes(prefix.byteLength, binding.name.byteLength);
    if (typeTextMentionsName(typeName, parameter)) return true;
  }
  return false;
}

// Whether `name` occurs in `text` as a whole type name.
function typeTextMentionsName(in text: String, in name: String): boolean {
  if (name.byteLength == 0 || text.byteLength < name.byteLength) return false;
  let start: usize = 0;
  while (start + name.byteLength <= text.byteLength) {
    const end = start + name.byteLength;
    if (text.copyBytes(start, end) == name
      && (start == 0 || !isTypeNameTextByte(text.byteAt(start - 1)))
      && (end == text.byteLength || !isTypeNameTextByte(text.byteAt(end)))) return true;
    start = start + 1;
  }
  return false;
}

function isTypeNameTextByte(byte: u8): boolean {
  return (byte >= 97 && byte <= 122) || (byte >= 65 && byte <= 90) || (byte >= 48 && byte <= 57) || byte == 95;
}

export function isActiveTypeParameter(
  in bindings: Array<NativeValueBinding>,
  in parameter: String
): boolean {
  const markerName = typeParameterMarkerName(parameter);
  let index = bindings.length;
  while (index > 0) {
    index = index - 1;
    if (bindings[index].name == markerName) return true;
  }
  return false;
}

function constrainedMethodCallShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in ownerType: String,
  in methodName: String,
  argumentCount: usize,
  in argumentLabels: Array<String>
): Option<NativeMethodCallShape> {
  const constraints = typeParameterConstraintTraits(bindings, ownerType);
  for (const traitName of constraints) {
    match (methodCallShape(
      modules,
      moduleIndex,
      traitName,
      methodName,
      false,
      argumentCount,
      argumentLabels
    )) {
      some(method) => return Option.some(method);
      none => {}
    }
  }
  return Option<NativeMethodCallShape>.none;
}

export function callableMethodCallShape(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in ownerType: String,
  in methodName: String,
  staticMethod: boolean,
  argumentCount: usize,
  in argumentLabels: Array<String>
): Option<NativeMethodCallShape> {
  match (methodCallShape(
    modules,
    moduleIndex,
    ownerType,
    methodName,
    staticMethod,
    argumentCount,
    argumentLabels
  )) {
    some(method) => return Option.some(method);
    none => {}
  }
  if (!staticMethod) {
    return constrainedMethodCallShape(
      modules,
      moduleIndex,
      bindings,
      ownerType,
      methodName,
      argumentCount,
      argumentLabels
    );
  }
  return Option<NativeMethodCallShape>.none;
}

export function activeOwnerMatchesMethod(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in bindings: Array<NativeValueBinding>,
  in method: NativeMethodCallShape
): boolean {
  const ownerType = valueBindingType(bindings, "__z_native_owner_type");
  if (ownerType.byteLength == 0) return false;
  return match (inferredTypeSymbolLocation(modules, moduleIndex, ownerType)) {
    some(location) => location.moduleIndex == method.ownerModuleIndex
      && location.symbolIndex == method.ownerSymbolIndex;
    none => false;
  };
}

export function typeExpressionName(
  in tree: ExpressionTree,
  index: usize
): String {
  if (tree.nodes[index].kind == ExpressionKind.identifierExpression) {
    return tree.nodes[index].value.copyBytes(0, tree.nodes[index].value.byteLength);
  }
  if (
    tree.nodes[index].kind == ExpressionKind.memberExpression
    && tree.nodes[index].children.length == 1
  ) {
    const receiverIndex = tree.nodes[index].children[0];
    const receiver = typeExpressionName(tree, receiverIndex);
    if (receiver.byteLength == 0) return "";
    return `${receiver}.${tree.nodes[index].value}`;
  }
  return "";
}

export function methodCallableSignature(
  in method: NativeMethodCallShape
): ModuleFunctionSignature {
  let typeParameters = Array<String>();
  let typeParameterConstraints = Array<ModuleTypeParameterConstraint>();
  for (const constraint of method.ownerTypeParameterConstraints) {
    typeParameterConstraints.push(ModuleTypeParameterConstraint({
      parameter: constraint.parameter.copyBytes(0, constraint.parameter.byteLength),
      traitName: constraint.traitName.copyBytes(0, constraint.traitName.byteLength),
    }));
  }
  if (method.staticMethod && method.ownerTypeArguments.length == 0) {
    for (const parameter of method.ownerTypeParameters) {
      typeParameters.push(parameter.copyBytes(0, parameter.byteLength));
    }
  }
  for (const parameter of method.signature.typeParameters) {
    typeParameters.push(parameter.copyBytes(0, parameter.byteLength));
  }
  for (const constraint of method.signature.typeParameterConstraints) {
    typeParameterConstraints.push(ModuleTypeParameterConstraint({
      parameter: constraint.parameter.copyBytes(0, constraint.parameter.byteLength),
      traitName: constraint.traitName.copyBytes(0, constraint.traitName.byteLength),
    }));
  }
  let parameterModes = Array<String>();
  for (const mode of method.signature.parameterModes) {
    parameterModes.push(mode.copyBytes(0, mode.byteLength));
  }
  let parameterTypes = Array<String>();
  for (const typeName of method.signature.parameterTypes) {
    parameterTypes.push(typeName.copyBytes(0, typeName.byteLength));
  }
  let invalidatesParameters = Array<usize>();
  for (const parameter of method.signature.invalidatesParameters) {
    invalidatesParameters.push(parameter);
  }
  let invalidatesLifetimes = Array<String>();
  for (const lifetime of method.signature.invalidatesLifetimes) {
    invalidatesLifetimes.push(lifetime.copyBytes(0, lifetime.byteLength));
  }
  let viewParameters = Array<usize>();
  for (const parameter of method.signature.viewParameters) {
    viewParameters.push(parameter);
  }
  let classIdentityFieldNames = Array<String>();
  for (const field of method.signature.classIdentityFieldNames) {
    classIdentityFieldNames.push(field.copyBytes(0, field.byteLength));
  }
  let classIdentityParameterIndices = Array<usize>();
  for (const parameter of method.signature.classIdentityParameterIndices) {
    classIdentityParameterIndices.push(parameter);
  }
  return ModuleFunctionSignature({
    comCall: copy method.signature.comCall,
    borrowedEnvironment: method.signature.borrowedEnvironment,
    nonEscapingParameters: copy method.signature.nonEscapingParameters,
    asynchronous: method.signature.asynchronous,
    executorAffinity: method.signature.executorAffinity.copyBytes(0, method.signature.executorAffinity.byteLength),
    threadContract: method.signature.threadContract.copyBytes(0, method.signature.threadContract.byteLength),
    typeParameters,
    typeParameterConstraints,
    parameterModes,
    parameterTypes,
    defaultedParameters: method.signature.defaultedParameters,
    viewParameter: method.signature.viewParameter,
    viewParameters,
    classIdentitySource: method.signature.classIdentitySource.copyBytes(
      0,
      method.signature.classIdentitySource.byteLength
    ),
    classIdentityFieldNames,
    classIdentityParameterIndices,
    invalidatesParameters,
    invalidatesLifetimes,
    returnType: method.signature.returnType.copyBytes(0, method.signature.returnType.byteLength),
    errorType: method.signature.errorType.copyBytes(0, method.signature.errorType.byteLength),
  });
}

export function hasKnownAggregate(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      const kind = modules[location.moduleIndex].symbols[location.symbolIndex].kind;
      return kind == ModuleSymbolKind.structSymbol || kind == ModuleSymbolKind.classSymbol;
    }
    none => {}
  }
  return false;
}

export function isForeignUnionType(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in typeName: String
): boolean {
  match (inferredTypeSymbolLocation(modules, moduleIndex, typeName)) {
    some(location) => {
      match (
        in modules[location.moduleIndex].symbols[
          location.symbolIndex
        ].typeSignature
      ) {
        some(signature) => return signature.foreignKind == "union"
          || (
            signature.foreignKind == "record"
            && signature.foreignLayout == "union"
          );
        none => {}
      }
    }
    none => {}
  }
  return false;
}

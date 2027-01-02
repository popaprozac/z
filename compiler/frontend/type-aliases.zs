// A type alias is the type it names. Once the modules' names are known, every
// written type is replaced by what its aliases name, so no later check, and no
// lowering step, meets an alias in one. The names as they were written, with
// their places, stay in `TypeReference.references`.
import { importTarget, moduleSymbolIndex, ParsedModule, renamesStandardType } from "./module-symbols.zs";
import {
  AggregateDeclaration,
  ConstructorDeclaration,
  ExpressionKind,
  ExpressionSyntax,
  ExpressionTree,
  FunctionDeclaration,
  Parameter,
  Program,
  StatementArena,
  TypeNameReference,
  TypeParameter,
  TypeReference,
} from "./parser.zs";
import {
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleSymbolKind,
  moduleResolutionError,
  ResolvedModule,
  moduleSymbol,
  symbolDraft,
} from "./semantic-model.zs";
import {
  isZTypeAlias,
  ModuleSymbolLocation,
  openedTypeName,
  typeSymbolLocation,
} from "./semantic-type-identities.zs";
import { genericTypeBaseName, genericTypeShape, isPlainValueTypeName } from "./semantic-type-shapes.zs";

// What the types of one declaration may name.
struct AliasNames {
  moduleIndex: usize;
  // The type parameters in view: one hides an alias of its name.
  parameters: Array<String>;
  // The aliases that expressions use as values, as `Edge` in `Edge.some(x)`,
  // and that stand for a type with a name of its own in the language.
  values: Array<String>;
  // The standard types imported under another name.
  standards: Array<String>;
}

// An alias that names itself, through others or not.
export struct CircularAlias {
  moduleIndex: usize;
  offset: usize;
  error: ModuleResolveError;
}

function containsName(in names: Array<String>, in name: String): boolean {
  for (const candidate of names) {
    if (candidate == name) return true;
  }
  return false;
}

function aliasLocation(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in name: String
): Option<ModuleSymbolLocation> {
  match (typeSymbolLocation(modules, moduleIndex, name)) {
    some(location) => {
      if (isZTypeAlias(modules, location)) return Option.some(location);
    }
    none => {}
  }
  return Option<ModuleSymbolLocation>.none;
}

function isRenamedStandardType(in modules: Array<ResolvedModule>, moduleIndex: usize, in name: String): boolean {
  const index = moduleSymbolIndex(modules[moduleIndex], name);
  return index < modules[moduleIndex].symbols.length && renamesStandardType(modules[moduleIndex].symbols[index]);
}

// Whether `name` stands for a type with another name: an alias, or a standard
// type under the name its import gives it.
function standsForType(in modules: Array<ResolvedModule>, moduleIndex: usize, in name: String): boolean {
  if (isRenamedStandardType(modules, moduleIndex, name)) return true;
  return match (aliasLocation(modules, moduleIndex, name)) {
    some(_) => true;
    none => false;
  };
}

// The aliases from the one at `location` back to itself, or none. `path` leads
// to it, and `finished` has the aliases known to end at a type.
function aliasCycle(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>,
  location: ModuleSymbolLocation,
  inout path: Array<ModuleSymbolLocation>,
  inout finished: Array<String>
): Array<ModuleSymbolLocation> {
  let cycle = Array<ModuleSymbolLocation>();
  const name = copy modules[location.moduleIndex].symbols[location.symbolIndex].name;
  const key = `${location.moduleIndex}:${name}`;
  if (containsName(finished, key)) return cycle;
  for (const step of path) {
    const start = step.moduleIndex == location.moduleIndex && step.symbolIndex == location.symbolIndex;
    if (start || cycle.length > 0) cycle.push(copy step);
  }
  if (cycle.length > 0) return cycle;
  const aliasModule = location.moduleIndex;
  path.push(location);
  for (const declaration of parsed[aliasModule].program.typeAliases) {
    if (declaration.name != name) continue;
    for (const reference of declaration.target.references) {
      match (aliasLocation(modules, aliasModule, reference.name)) {
        some(next) => {
          const found = aliasCycle(parsed, modules, next, inout path, inout finished);
          if (found.length > 0) return found;
        }
        none => {}
      }
    }
  }
  path.pop();
  finished.push(key);
  return cycle;
}

// Every cycle of aliases, as an error at one of its declarations. The aliases
// of a cycle then name only themselves, so that following one ends.
export function circularAliases(
  in parsed: Array<ParsedModule>,
  inout modules: Array<ResolvedModule>
): Array<CircularAlias> {
  let circular = Array<CircularAlias>();
  let finished = Array<String>();
  let moduleIndex: usize = 0;
  while (moduleIndex < parsed.length) {
    for (const declaration of parsed[moduleIndex].program.typeAliases) {
      match (aliasLocation(modules, moduleIndex, declaration.name)) {
        some(location) => {
          let path = Array<ModuleSymbolLocation>();
          const cycle = aliasCycle(parsed, modules, location, inout path, inout finished);
          if (cycle.length > 0) {
            let names = "";
            for (const step of cycle) {
              names = `${names}${modules[step.moduleIndex].symbols[step.symbolIndex].name} -> `;
            }
            const first = modules[cycle[0].moduleIndex].symbols[cycle[0].symbolIndex];
            let error = moduleResolutionError(ModuleResolveErrorKind.typeMismatch, modules[cycle[0].moduleIndex].path,
              `circular type alias: ${names}${first.name}`, first.line, first.column);
            error.help = "make at least one link a concrete struct, class, enum, or other non-alias type";
            circular.push(CircularAlias({ moduleIndex: cycle[0].moduleIndex, offset: first.offset, error }));
            for (const step of cycle) {
              let own = symbolDraft(modules[step.moduleIndex].symbols[step.symbolIndex]);
              own.importedName = copy own.name;
              modules[step.moduleIndex].symbols[step.symbolIndex] = moduleSymbol(move own);
            }
          }
        }
        none => {}
      }
    }
    moduleIndex = moduleIndex + 1;
  }
  return circular;
}

function mentionsAlias(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in references: Array<TypeNameReference>
): boolean {
  for (const reference of references) {
    if (containsName(names.parameters, reference.name)) continue;
    if (standsForType(modules, names.moduleIndex, reference.name)) return true;
  }
  return false;
}

function openType(in modules: Array<ResolvedModule>, in names: AliasNames, in type: TypeReference): TypeReference {
  let opened = copy type;
  if (mentionsAlias(modules, names, type.references)) {
    opened.name = openedTypeName(modules, names.moduleIndex, type.name, names.parameters);
  }
  return opened;
}

function openOptionalType(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in type: Option<TypeReference>
): Option<TypeReference> {
  match (in type) {
    some(written) => return Option.some(openType(modules, names, written));
    none => {}
  }
  return Option<TypeReference>.none;
}

// Whether an identifier is a name to replace: by itself, or before the type
// arguments that a local can't have, as the `Dict` in `Dict<String, i32>()`.
function namesValue(in names: AliasNames, in value: String): boolean {
  if (containsName(names.values, value)) return true;
  if (names.standards.length == 0) return false;
  return match (genericTypeBaseName(value)) {
    some(base) => containsName(names.standards, base);
    none => false;
  };
}

// A node repeats the text of its types: a closure's in its labels, and a
// constructed or generic one's in its value.
function openTree(in modules: Array<ResolvedModule>, in names: AliasNames, in tree: ExpressionTree): ExpressionTree {
  let opened = copy tree;
  let index: usize = 0;
  while (index < tree.nodes.length) {
    const node = view tree.nodes[index];
    let mentioned = false;
    let reference: usize = 0;
    while (reference < node.typeReferences.length) {
      if (mentionsAlias(modules, names, node.typeReferences[reference].references)) {
        mentioned = true;
        opened.nodes[index].typeReferences[reference] = openType(modules, names, node.typeReferences[reference]);
      }
      reference = reference + 1;
    }
    if (mentioned && node.kind == ExpressionKind.closureParameterExpression) {
      opened.nodes[index].labels[1] = openedTypeName(modules, names.moduleIndex, node.labels[1], names.parameters);
    } else if (mentioned && node.kind == ExpressionKind.closureExpression) {
      opened.nodes[index].labels[0] = openedTypeName(modules, names.moduleIndex, node.labels[0], names.parameters);
      opened.nodes[index].labels[1] = openedTypeName(modules, names.moduleIndex, node.labels[1], names.parameters);
    } else if (mentioned || (node.kind == ExpressionKind.identifierExpression
      && namesValue(names, node.value))) {
      opened.nodes[index].value = openedTypeName(modules, names.moduleIndex, node.value, names.parameters);
    }
    index = index + 1;
  }
  return opened;
}

function openExpression(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in expression: ExpressionSyntax
): ExpressionSyntax {
  let opened = copy expression;
  match (in expression.tree) {
    some(tree) => opened.tree = Option.some(openTree(modules, names, tree));
    none => {}
  }
  return opened;
}

function openOptionalExpression(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in expression: Option<ExpressionSyntax>
): Option<ExpressionSyntax> {
  match (in expression) {
    some(written) => return Option.some(openExpression(modules, names, written));
    none => {}
  }
  return Option<ExpressionSyntax>.none;
}

function openStatements(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in arena: StatementArena
): StatementArena {
  let opened = copy arena;
  let index: usize = 0;
  while (index < arena.nodes.length) {
    const statement = view arena.nodes[index];
    opened.nodes[index].typeAnnotation = openOptionalType(modules, names, statement.typeAnnotation);
    opened.nodes[index].expression = openOptionalExpression(modules, names, statement.expression);
    opened.nodes[index].secondExpression = openOptionalExpression(modules, names, statement.secondExpression);
    index = index + 1;
  }
  return opened;
}

function openParameters(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in parameters: Array<Parameter>
): Array<Parameter> {
  let opened = copy parameters;
  let index: usize = 0;
  while (index < parameters.length) {
    const parameter = view parameters[index];
    opened[index].type = openType(modules, names, parameter.type);
    opened[index].defaultValue = openOptionalExpression(modules, names, parameter.defaultValue);
    opened[index].defaultStatements = openStatements(modules, names, parameter.defaultStatements);
    index = index + 1;
  }
  return opened;
}

function openTypeParameters(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in parameters: Array<TypeParameter>
): Array<TypeParameter> {
  let opened = copy parameters;
  let index: usize = 0;
  while (index < parameters.length) {
    let constraint: usize = 0;
    while (constraint < parameters[index].constraints.length) {
      opened[index].constraints[constraint] = openType(modules, names, parameters[index].constraints[constraint]);
      constraint = constraint + 1;
    }
    index = index + 1;
  }
  return opened;
}

function namesWith(in names: AliasNames, in parameters: Array<TypeParameter>): AliasNames {
  let inner = copy names;
  for (const parameter of parameters) { inner.parameters.push(copy parameter.name); }
  return inner;
}

function openFunction(
  in modules: Array<ResolvedModule>,
  in outer: AliasNames,
  in declaration: FunctionDeclaration
): FunctionDeclaration {
  const names = namesWith(outer, declaration.typeParameters);
  let opened = copy declaration;
  opened.typeParameters = openTypeParameters(modules, names, declaration.typeParameters);
  opened.parameters = openParameters(modules, names, declaration.parameters);
  opened.returnType = openType(modules, names, declaration.returnType);
  opened.errorType = openOptionalType(modules, names, declaration.errorType);
  opened.body = openStatements(modules, names, declaration.body);
  return opened;
}

function openConstructor(
  in modules: Array<ResolvedModule>,
  in names: AliasNames,
  in declaration: ConstructorDeclaration
): ConstructorDeclaration {
  let opened = copy declaration;
  opened.parameters = openParameters(modules, names, declaration.parameters);
  opened.errorType = openOptionalType(modules, names, declaration.errorType);
  opened.body = openStatements(modules, names, declaration.body);
  return opened;
}

function openAggregate(
  in modules: Array<ResolvedModule>,
  in outer: AliasNames,
  in declaration: AggregateDeclaration
): AggregateDeclaration {
  const names = namesWith(outer, declaration.typeParameters);
  let opened = copy declaration;
  opened.typeParameters = openTypeParameters(modules, names, declaration.typeParameters);
  opened.nativeBase = openOptionalType(modules, names, declaration.nativeBase);
  let index: usize = 0;
  while (index < declaration.implementedTraits.length) {
    opened.implementedTraits[index] = openType(modules, names, declaration.implementedTraits[index]);
    index = index + 1;
  }
  index = 0;
  while (index < declaration.fields.length) {
    const field = view declaration.fields[index];
    opened.fields[index].type = openType(modules, names, field.type);
    opened.fields[index].defaultValue = openOptionalExpression(modules, names, field.defaultValue);
    opened.fields[index].defaultStatements = openStatements(modules, names, field.defaultStatements);
    index = index + 1;
  }
  index = 0;
  while (index < declaration.constructors.length) {
    opened.constructors[index] = openConstructor(modules, names, declaration.constructors[index]);
    index = index + 1;
  }
  index = 0;
  while (index < declaration.methods.length) {
    opened.methods[index] = openFunction(modules, names, declaration.methods[index]);
    index = index + 1;
  }
  match (in declaration.deinitializer) {
    some(deinitializer) => {
      let body = copy deinitializer;
      body.body = openStatements(modules, names, deinitializer.body);
      opened.deinitializer = Option.some(body);
    }
    none => {}
  }
  return opened;
}

// The local names of a module's own and imported aliases, and of the standard
// types it imports under another name.
function visibleAliases(in modules: Array<ResolvedModule>, moduleIndex: usize): Array<String> {
  let names = Array<String>();
  for (const symbol of modules[moduleIndex].symbols) {
    if (symbol.kind != ModuleSymbolKind.typeAliasSymbol && symbol.kind != ModuleSymbolKind.importedSymbol) continue;
    if (standsForType(modules, moduleIndex, symbol.name)) names.push(copy symbol.name);
  }
  return names;
}

// Whether a namespace import may show the module an alias, as `shapes.Edge`.
function importsAliasNamespace(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>,
  moduleIndex: usize
): boolean {
  for (const declaration of parsed[moduleIndex].program.imports) {
    if (declaration.selective) continue;
    match (importTarget(parsed, parsed[moduleIndex], declaration)) {
      some(target) => {
        if (parsed[target].program.typeAliases.length > 0 || modules[target].reexports.length > 0) return true;
      }
      none => {}
    }
  }
  return false;
}

function addBoundNames(in arena: StatementArena, inout names: Array<String>): void {
  for (const statement of arena.nodes) {
    if (statement.name.byteLength > 0) names.push(copy statement.name);
    for (const binding of statement.objectBindings) { names.push(copy binding.bindingName); }
    for (const binding of statement.arrayBindings) { names.push(copy binding.bindingName); }
    addExpressionNames(statement.expression, inout names);
    addExpressionNames(statement.secondExpression, inout names);
  }
}

function addExpressionNames(in expression: Option<ExpressionSyntax>, inout names: Array<String>): void {
  match (in expression) {
    some(syntax) => match (in syntax.tree) {
      some(tree) => {
        for (const node of tree.nodes) {
          if (node.kind == ExpressionKind.closureParameterExpression
            || node.kind == ExpressionKind.matchBindingExpression
            || node.kind == ExpressionKind.matchObjectFieldExpression
            || node.kind == ExpressionKind.forBindingExpression) names.push(copy node.value);
        }
      }
      none => {}
    }
    none => {}
  }
}

function addFunctionNames(in declaration: FunctionDeclaration, inout names: Array<String>): void {
  for (const parameter of declaration.parameters) { names.push(copy parameter.name); }
  addBoundNames(declaration.body, inout names);
}

// Every name that a parameter or a local of the program has.
function boundNames(in program: Program): Array<String> {
  let names = Array<String>();
  for (const declaration of program.functions) { addFunctionNames(declaration, inout names); }
  for (const aggregate of program.aggregates) {
    for (const method of aggregate.methods) { addFunctionNames(method, inout names); }
    for (const initializer of aggregate.constructors) {
      for (const parameter of initializer.parameters) { names.push(copy parameter.name); }
      addBoundNames(initializer.body, inout names);
    }
    match (in aggregate.deinitializer) {
      some(deinitializer) => addBoundNames(deinitializer.body, inout names);
      none => {}
    }
  }
  return names;
}

// The aliases among `aliases` whose names in expressions can be replaced by
// the type's: a generic, a number or a standard type. One that a local shares
// its name with stays, since the name may be the local's.
function valueAliases(
  in modules: Array<ResolvedModule>,
  moduleIndex: usize,
  in program: Program,
  in aliases: Array<String>
): Array<String> {
  let values = Array<String>();
  if (aliases.length == 0) return values;
  const bound = boundNames(program);
  const kept = Array<String>();
  for (const alias of aliases) {
    if (containsName(bound, alias)) continue;
    const target = openedTypeName(modules, moduleIndex, alias, kept);
    const standard = isRenamedStandardType(modules, moduleIndex, alias);
    const generic = match (genericTypeShape(target)) {
      some(_) => true;
      none => false;
    };
    if (generic || isPlainValueTypeName(target) || standard) values.push(copy alias);
  }
  return values;
}

function openProgram(in modules: Array<ResolvedModule>, in names: AliasNames, in program: Program): Program {
  let opened = copy program;
  let index: usize = 0;
  // A standard type's uses now have its own name, so the import gives it too.
  while (index < program.imports.length) {
    let binding: usize = 0;
    while (binding < program.imports[index].bindings.length) {
      const imported = view program.imports[index].bindings[binding];
      if (isRenamedStandardType(modules, names.moduleIndex, imported.localName)) {
        let own = copy imported;
        own.localName = copy imported.importedName;
        opened.imports[index].bindings.push(own);
      }
      binding = binding + 1;
    }
    index = index + 1;
  }
  index = 0;
  while (index < program.typeAliases.length) {
    opened.typeAliases[index].target = openType(modules, names, program.typeAliases[index].target);
    index = index + 1;
  }
  index = 0;
  while (index < program.constants.length) {
    opened.constants[index].typeAnnotation = openOptionalType(modules, names, program.constants[index].typeAnnotation);
    opened.constants[index].initializer = openExpression(modules, names, program.constants[index].initializer);
    index = index + 1;
  }
  index = 0;
  while (index < program.functions.length) {
    opened.functions[index] = openFunction(modules, names, program.functions[index]);
    index = index + 1;
  }
  index = 0;
  while (index < program.aggregates.length) {
    opened.aggregates[index] = openAggregate(modules, names, program.aggregates[index]);
    index = index + 1;
  }
  index = 0;
  while (index < program.traits.length) {
    const traitNames = namesWith(names, program.traits[index].typeParameters);
    opened.traits[index].typeParameters = openTypeParameters(modules, traitNames, program.traits[index].typeParameters);
    let method: usize = 0;
    while (method < program.traits[index].methods.length) {
      opened.traits[index].methods[method] = openFunction(modules, traitNames, program.traits[index].methods[method]);
      method = method + 1;
    }
    index = index + 1;
  }
  index = 0;
  while (index < program.enums.length) {
    opened.enums[index].underlyingType = openOptionalType(modules, names, program.enums[index].underlyingType);
    let variant: usize = 0;
    while (variant < program.enums[index].variants.length) {
      opened.enums[index].variants[variant].payload = openOptionalType(modules, names,
        program.enums[index].variants[variant].payload);
      variant = variant + 1;
    }
    index = index + 1;
  }
  return opened;
}

// The modules with every alias in a written type replaced by the type it
// names. None when no module has one.
export function modulesWithoutAliases(
  in parsed: Array<ParsedModule>,
  in modules: Array<ResolvedModule>
): Option<Array<ParsedModule>> {
  let declared = false;
  for (const module of parsed) {
    if (module.program.typeAliases.length > 0) declared = true;
  }
  for (const module of modules) {
    for (const symbol of module.symbols) {
      if (renamesStandardType(symbol)) declared = true;
    }
  }
  if (!declared) return Option<Array<ParsedModule>>.none;
  let opened = Array<ParsedModule>();
  let index: usize = 0;
  while (index < parsed.length) {
    let module = copy parsed[index];
    const aliases = visibleAliases(modules, index);
    if (aliases.length > 0 || importsAliasNamespace(parsed, modules, index)) {
      const values = valueAliases(modules, index, parsed[index].program, aliases);
      let standards = Array<String>();
      for (const alias of aliases) {
        if (isRenamedStandardType(modules, index, alias)) standards.push(copy alias);
      }
      const names = AliasNames({ moduleIndex: index, parameters: Array<String>(), values, standards });
      module.program = openProgram(modules, names, parsed[index].program);
    }
    opened.push(module);
    index = index + 1;
  }
  return Option.some(opened);
}

import { Map, Set } from "std/collections";
import { Arena } from "std/memory";
import {
  Declaration,
  DeclarationKind,
  ExpressionKind,
  ExpressionTree,
  ImportDeclaration,
  ModuleConstantDeclaration,
  Program,
} from "./parser.zs";
import {
  importedModulePath,
  isLocalModuleHeader,
  iterationModulePath,
  sourceStandardModulePathMatches,
} from "./module-paths.zs";
import {
  declarationSymbolKind,
  literalNode,
  programFunctionSignature,
  programTypeSignature,
} from "./module-signatures.zs";
import {
  ModuleForeignArgument,
  ModuleResolveError,
  ModuleResolveErrorKind,
  ModuleResolveNote,
  ModuleSymbol,
  ModuleSymbolDraft,
  ModuleSymbolKind,
  ModuleTypeSignature,
  ResolvedModule,
  SharedFunctionSignature,
  codedModuleResolutionError,
  moduleResolutionError,
  moduleSymbol,
} from "./semantic-model.zs";
import { genericTypeShape, isIntrinsicTypeName, stringStartsWith } from "./semantic-type-shapes.zs";

export struct ParsedModule {
  path: String;
  packageIdentity: String;
  targetPlatform: String = "";
  targetArchitecture: String = "";
  targetMinimumVersion: String = "";
  packageSpecifiers: Array<String>;
  program: Program;
  // The errors in what loading left out of the program.
  loadErrors: Array<ModuleResolveError> = Array<ModuleResolveError>();
  // Where the expressions were that `if comptime` left out after checking. The
  // semantic evidence still describes them.
  unbuiltOffsets: Array<usize> = Array<usize>();
}

export readonly struct ParsedModuleBatch {
  arena: Arena;
  modules: view Array<ParsedModule>;
}

export function findModule(
  in modules: Array<ParsedModule>,
  in path: String
): Option<usize> {
  let index: usize = 0;
  while (index < modules.length) {
    if (modules[index].path == path) return Option.some(index);
    index = index + 1;
  }
  return Option<usize>.none;
}

function hasVisibleDeclaration(
  in declaration: Declaration,
  in name: String,
  in ownerPackageIdentity: String,
  in requesterPackageIdentity: String
): boolean {
  if (declaration.name != name) return false;
  if (declaration.exported) return true;
  return declaration.packageVisible
    && ownerPackageIdentity.byteLength > 0
    && ownerPackageIdentity == requesterPackageIdentity;
}

export function moduleExports(
  in module: ParsedModule,
  in name: String,
  in requesterPackageIdentity: String
): boolean {
  for (const declaration of module.program.declarations) {
    if (hasVisibleDeclaration(
      declaration,
      name,
      module.packageIdentity,
      requesterPackageIdentity
    )) return true;
  }
  return moduleReexports(module, name);
}

// Whether `export { ... } from` in this module exports `name`.
export function moduleReexports(in module: ParsedModule, in name: String): boolean {
  for (const declaration of module.program.reexports) {
    for (const binding of declaration.bindings) {
      if (binding.localName == name) return true;
    }
  }
  return false;
}

export struct ReexportOrigin {
  moduleIndex: usize;
  name: String;
}

// The declaration a module's export `name` names: its own exported
// declaration, or the one a re-export chain ends at. None for a missing name
// or a chain longer than any module graph (a cycle, which the import-cycle
// check reports).
export function reexportOrigin(
  in modules: Array<ParsedModule>,
  moduleIndex: usize,
  in name: String,
  depth: usize
): Option<ReexportOrigin> {
  if (moduleIndex >= modules.length || depth > modules.length) return Option<ReexportOrigin>.none;
  for (const declaration of modules[moduleIndex].program.declarations) {
    if (declaration.kind != DeclarationKind.importDeclaration && declaration.name == name && declaration.exported) {
      return Option.some(ReexportOrigin({ moduleIndex, name: copy name }));
    }
  }
  for (const declaration of modules[moduleIndex].program.reexports) {
    for (const binding of declaration.bindings) {
      if (binding.localName != name) continue;
      const target = importTarget(modules, modules[moduleIndex], declaration);
      return match (target) {
        some(index) => reexportOrigin(modules, index, binding.importedName, depth + 1);
        none => Option<ReexportOrigin>.none;
      };
    }
  }
  return Option<ReexportOrigin>.none;
}

export function moduleHasInternal(
  in module: ParsedModule,
  in name: String
): boolean {
  for (const declaration of module.program.declarations) {
    if (declaration.name == name && declaration.packageVisible) return true;
  }
  return false;
}

function moduleNumericLiteralType(in value: String): String {
  let index: usize = 0;
  while (index < value.byteLength) {
    const byte = value.byteAt(index);
    if (byte == 46 || byte == 69 || byte == 101) return "f64";
    index = index + 1;
  }
  return "i32";
}

function ownSymbol(in module: ParsedModule, in declaration: Declaration): ModuleSymbol {
  let importedName = declaration.name.copyBytes(0, declaration.name.byteLength);
  let valueType = "";
  let nativeCExport = false;
  if (declaration.kind == DeclarationKind.functionDeclaration) {
    for (const functionDeclaration of module.program.functions) {
      if (functionDeclaration.name != declaration.name || functionDeclaration.offset != declaration.offset) continue;
      nativeCExport = functionDeclaration.nativeCExport;
    }
  }
  if (declaration.kind == DeclarationKind.typeAliasDeclaration) {
    for (const alias of module.program.typeAliases) {
      if (alias.name != declaration.name) continue;
      importedName = alias.target.name.copyBytes(0, alias.target.name.byteLength);
    }
  }
  if (declaration.kind == DeclarationKind.constantDeclaration) {
    for (const constant of module.program.constants) {
      if (constant.name != declaration.name) continue;
      match (in constant.typeAnnotation) {
        some(type) => valueType = type.name.copyBytes(0, type.name.byteLength);
        none => {
          match (in constant.initializer.tree) {
            some(tree) => {
              const root = view tree.nodes[tree.root];
              if (embedBytesInitializer(module, tree)) valueType = "embed.StaticBytes";
              else if (root.kind == ExpressionKind.stringExpression) valueType = "String";
              else if (root.kind == ExpressionKind.booleanExpression) valueType = "boolean";
              else if (root.kind == ExpressionKind.numberExpression) {
                valueType = moduleNumericLiteralType(root.value);
              } else if (
                root.kind == ExpressionKind.unaryExpression
                && root.children.length == 1
                && tree.nodes[root.children[0]].kind == ExpressionKind.numberExpression
              ) {
                valueType = moduleNumericLiteralType(
                  tree.nodes[root.children[0]].value
                );
              } else if (
                root.kind == ExpressionKind.callExpression
                && root.children.length == 1
                && tree.nodes[root.children[0]].kind
                  == ExpressionKind.identifierExpression
              ) {
                match (genericTypeShape(
                  tree.nodes[root.children[0]].value
                )) {
                  some(generic) => {
                    if (
                      generic.base == "Once"
                      && generic.arguments.length == 1
                    ) valueType = tree.nodes[root.children[0]].value.copyBytes(
                      0,
                      tree.nodes[root.children[0]].value.byteLength
                    );
                  }
                  none => {}
                }
              }
            }
            none => {}
          }
        }
      }
    }
  }
  return moduleSymbol(ModuleSymbolDraft({
    name: declaration.name.copyBytes(0, declaration.name.byteLength),
    kind: declarationSymbolKind(declaration.kind),
    exported: declaration.exported,
    packageVisible: declaration.packageVisible,
    nativeCExport,
    targetModule: Option<usize>.none,
    importedName,
    valueType,
    functionSignature: programFunctionSignature(module.program, declaration),
    typeSignature: programTypeSignature(module.program, declaration),
    foreignHeader: "",
    foreignSuccessValues: Array<String>(),
    foreignArguments: Array<ModuleForeignArgument>(),
    offset: declaration.offset,
    line: declaration.line,
    column: declaration.column,
    overloaded: declaration.overloaded,
  }));
}

// One literal of a built-in type, whose type is read off it.
export function constantIsLiteral(in declaration: ModuleConstantDeclaration): boolean {
  match (in declaration.typeAnnotation) {
    some(type) => if (!isIntrinsicTypeName(type.name)) return false;
    none => {}
  }
  return match (in declaration.initializer.tree) {
    some(tree) => literalNode(tree, tree.root);
    none => true;
  };
}

export function embedBytesInitializer(
  in module: ParsedModule,
  in tree: ExpressionTree
): boolean {
  const root = view tree.nodes[tree.root];
  if (root.kind != ExpressionKind.callExpression || root.children.length != 2) return false;
  const callee = root.children[0];
  if (
    tree.nodes[callee].kind != ExpressionKind.memberExpression
    || tree.nodes[callee].value != "bytes"
    || tree.nodes[callee].children.length != 1
  ) return false;
  const owner = tree.nodes[callee].children[0];
  if (tree.nodes[owner].kind != ExpressionKind.identifierExpression) return false;
  for (const declaration of module.program.imports) {
    if (
      declaration.header == "std/embed"
      && !declaration.selective
      && declaration.moduleName == tree.nodes[owner].value
    ) return tree.nodes[root.children[1]].kind == ExpressionKind.stringExpression;
  }
  return false;
}

function importedSymbol(
  in name: String,
  in importedName: String,
  kind: ModuleSymbolKind,
  targetModule: Option<usize>,
  offset: usize,
  line: usize,
  column: usize
): ModuleSymbolDraft {
  return ModuleSymbolDraft({
    name: name.copyBytes(0, name.byteLength),
    kind,
    exported: false,
    packageVisible: false,
    nativeCExport: false,
    targetModule,
    importedName: importedName.copyBytes(0, importedName.byteLength),
    valueType: "",
    functionSignature: Option<SharedFunctionSignature>.none,
    typeSignature: Option<ModuleTypeSignature>.none,
    foreignHeader: "",
    foreignSuccessValues: Array<String>(),
    foreignArguments: Array<ModuleForeignArgument>(),
    offset,
    line,
    column,
  });
}

export function importTarget(
  in modules: Array<ParsedModule>,
  in module: ParsedModule,
  in declaration: ImportDeclaration
): Option<usize> {
  if (isLocalModuleHeader(declaration.header)) {
    const targetPath = importedModulePath(module.path, declaration.header);
    return findModule(modules, targetPath);
  }
  let index: usize = 0;
  while (index < modules.length) {
    if (sourceStandardModulePathMatches(
      modules[index].path,
      declaration.header
    )) return Option.some(index);
    for (const specifier of modules[index].packageSpecifiers) {
      if (specifier == declaration.header) return Option.some(index);
    }
    index = index + 1;
  }
  return Option<usize>.none;
}

// A type of a standard module that the compiler knows by its own name. An
// import may give it another, which then stands for it as a type alias does.
function isNamedStandardType(in name: String): boolean {
  return name == "TextBuffer" || name == "Map" || name == "Set" || name == "Mutex" || name == "Once"
    || name == "OnceLifetime" || name == "Generator";
}

// Whether a program has `name` for something else than what `header` exports.
function namesAnotherType(in program: Program, in header: String, in name: String): boolean {
  for (const declaration of program.declarations) {
    if (declaration.kind != DeclarationKind.importDeclaration && declaration.name == name) return true;
  }
  for (const declaration of program.imports) {
    if (declaration.header == header) continue;
    for (const binding of declaration.bindings) {
      if (binding.localName == name) return true;
    }
  }
  return false;
}

export function renamesStandardType(in symbol: ModuleSymbol): boolean {
  return symbol.standardTypeName.byteLength > 0 && symbol.standardTypeName == symbol.importedName
    && symbol.name != symbol.importedName && isNamedStandardType(symbol.importedName);
}

export function buildModuleSymbols(
  in modules: Array<ParsedModule>,
  in module: ParsedModule
): Array<ModuleSymbol> {
  let symbols = Array<ModuleSymbol>();
  for (const declaration of module.program.declarations) {
    if (declaration.kind == DeclarationKind.importDeclaration) continue;
    symbols.push(ownSymbol(module, declaration));
  }
  for (const declaration of module.program.imports) {
    const target = importTarget(modules, module, declaration);
    if (declaration.selective) {
      for (const binding of declaration.bindings) {
        const offset = binding.offset;
        const line = binding.line;
        const column = binding.column;
        // An import of a re-exported name points straight at the original
        // declaration, so no later pass sees the re-export.
        let symbolTarget = target;
        let originName = copy binding.importedName;
        match (target) {
          some(index) => {
            match (reexportOrigin(modules, index, binding.importedName, 0)) {
              some(origin) => {
                symbolTarget = Option.some(origin.moduleIndex);
                originName = copy origin.name;
              }
              // `Generator` and `AsyncGenerator` have no declaration.
              none => {
                if (modules[index].path == iterationModulePath) symbolTarget = Option<usize>.none;
              }
            }
          }
          none => {}
        }
        let symbol = importedSymbol(
          binding.localName,
          originName,
          ModuleSymbolKind.importedSymbol,
          symbolTarget,
          offset,
          line,
          column
        );
        if (declaration.header == "std/channel") {
          symbol.standardTypeName = copy binding.importedName;
        }
        if (binding.localName != binding.importedName && stringStartsWith(declaration.header, "std/")
          && isNamedStandardType(binding.importedName)
          && !namesAnotherType(module.program, declaration.header, binding.importedName)) {
          symbol.standardTypeName = copy binding.importedName;
        }
        if (declaration.header == "std/text" && binding.importedName == "Utf8Error") {
          symbol.standardTypeName = "__z_std_text_Utf8Error";
        }
        symbols.push(moduleSymbol(move symbol));
      }
    } else {
      const name = moduleBindingName(declaration);
      const offset = declaration.offset;
      const line = declaration.line;
      const column = declaration.column;
      symbols.push(moduleSymbol(importedSymbol(
        name,
        declaration.header,
        ModuleSymbolKind.namespaceSymbol,
        target,
        offset,
        line,
        column
      )));
    }
  }
  return symbols;
}

// This module's `export { ... } from` entries, each naming the declaration
// its chain ends at.
export function buildModuleReexports(
  in modules: Array<ParsedModule>,
  in module: ParsedModule
): Array<ModuleSymbol> {
  let reexports = Array<ModuleSymbol>();
  for (const declaration of module.program.reexports) {
    const target = importTarget(modules, module, declaration);
    for (const binding of declaration.bindings) {
      let originTarget = target;
      let originName = copy binding.importedName;
      match (target) {
        some(index) => {
          match (reexportOrigin(modules, index, binding.importedName, 0)) {
            some(origin) => {
              originTarget = Option.some(origin.moduleIndex);
              originName = copy origin.name;
            }
            none => {}
          }
        }
        none => {}
      }
      let symbol = importedSymbol(
        binding.localName,
        originName,
        ModuleSymbolKind.reexportSymbol,
        originTarget,
        binding.offset,
        binding.line,
        binding.column
      );
      symbol.exported = true;
      reexports.push(moduleSymbol(move symbol));
    }
  }
  return reexports;
}

export function moduleSymbolKindName(kind: ModuleSymbolKind): String {
  if (kind == ModuleSymbolKind.constantSymbol) return "const";
  if (kind == ModuleSymbolKind.functionSymbol) return "function";
  if (kind == ModuleSymbolKind.structSymbol) return "struct";
  if (kind == ModuleSymbolKind.classSymbol) return "class";
  if (kind == ModuleSymbolKind.traitSymbol) return "trait";
  if (kind == ModuleSymbolKind.typeAliasSymbol) return "type";
  if (kind == ModuleSymbolKind.enumSymbol) return "enum";
  if (kind == ModuleSymbolKind.namespaceSymbol) return "namespace";
  if (kind == ModuleSymbolKind.reexportSymbol) return "re-export";
  return "imported";
}

export function moduleBindingName(in declaration: ImportDeclaration): String {
  return declaration.moduleName.copyBytes(0, declaration.moduleName.byteLength);
}

function requireAvailableBinding(
  inout occupied: Set<String>,
  in path: String,
  in name: String,
  line: usize,
  column: usize
): void throws ModuleResolveError {
  if (occupied.has(name)) throw codedModuleResolutionError(
    ModuleResolveErrorKind.duplicateBinding,
    "Z0603",
    path,
    `duplicate module binding ${name}`,
    line,
    column,
    1
  );
  occupied.add(name.copyBytes(0, name.byteLength));
}

// Functions that share a name are one overload set when each is marked
// `overload`; any other repeated name is a duplicate.
function duplicateDeclarationError(
  in module: ParsedModule,
  in earlier: Declaration,
  in declaration: Declaration
): Option<ModuleResolveError> {
  const functions = earlier.kind == DeclarationKind.functionDeclaration
    && declaration.kind == DeclarationKind.functionDeclaration;
  if (functions && earlier.overloaded && declaration.overloaded) {
    return Option<ModuleResolveError>.none;
  }
  let error = codedModuleResolutionError(
    ModuleResolveErrorKind.duplicateBinding,
    "Z0603",
    module.path,
    `duplicate module binding ${declaration.name}`,
    declaration.line,
    declaration.column,
    1
  );
  error.notes.push(ModuleResolveNote({
    path: copy module.path,
    line: earlier.line,
    column: earlier.column,
    length: 1,
    message: `${declaration.name} is also declared here`,
  }));
  if (functions) error.help = `mark each declaration of ${declaration.name} with \`overload\``;
  return Option.some(error);
}

export function validateModuleBindings(
  in module: ParsedModule
): void throws ModuleResolveError {
  let occupied = Set<String>();
  let declarationIndex: usize = 0;
  while (declarationIndex < module.program.declarations.length) {
    const declaration = view module.program.declarations[declarationIndex];
    if (declaration.kind != DeclarationKind.importDeclaration) {
      if (occupied.has(declaration.name)) {
        let earlier: usize = 0;
        while (module.program.declarations[earlier].name != declaration.name
          || module.program.declarations[earlier].kind == DeclarationKind.importDeclaration) {
          earlier = earlier + 1;
        }
        match (duplicateDeclarationError(module, module.program.declarations[earlier], declaration)) {
          some(error) => throw error;
          none => {}
        }
      } else {
        occupied.add(copy declaration.name);
      }
    }
    declarationIndex = declarationIndex + 1;
  }
  // A re-export's name is an export, not a local binding: it must differ
  // from every declaration and from other re-exports, but may match an
  // import that brings the same or another name into local scope.
  let declaredNames = Set<String>();
  for (const declaration of module.program.declarations) {
    if (declaration.kind == DeclarationKind.importDeclaration) continue;
    declaredNames.add(copy declaration.name);
  }
  let reexportedNames = Set<String>();
  for (const declaration of module.program.reexports) {
    for (const binding of declaration.bindings) {
      if (declaredNames.has(binding.localName)) {
        throw moduleResolutionError(
          ModuleResolveErrorKind.duplicateBinding,
          module.path,
          `re-export ${binding.localName} conflicts with this module's declaration ${binding.localName}`,
          binding.line,
          binding.column
        );
      }
      if (reexportedNames.has(binding.localName)) {
        throw moduleResolutionError(
          ModuleResolveErrorKind.duplicateBinding,
          module.path,
          `duplicate re-export ${binding.localName}`,
          binding.line,
          binding.column
        );
      }
      reexportedNames.add(copy binding.localName);
    }
  }
  for (const declaration of module.program.imports) {
    if (declaration.selective) {
      for (const binding of declaration.bindings) {
        const line = binding.line;
        const column = binding.column;
        try requireAvailableBinding(
          inout occupied,
          module.path,
          binding.localName,
          line,
          column
        );
      }
    } else {
      const name = moduleBindingName(declaration);
      const line = declaration.line;
      const column = declaration.column;
      try requireAvailableBinding(
        inout occupied,
        module.path,
        name,
        line,
        column
      );
    }
  }
}

export function buildModuleSymbolIndices(
  in symbols: Array<ModuleSymbol>
): Map<String, usize> {
  let indices = Map<String, usize>();
  let index: usize = 0;
  while (index < symbols.length) {
    indices.set(
      symbols[index].name.copyBytes(0, symbols[index].name.byteLength),
      index
    );
    index = index + 1;
  }
  return indices;
}

export function buildModuleLinks(in symbols: Array<ModuleSymbol>): Array<usize> {
  let links = Array<usize>();
  let index: usize = 0;
  while (index < symbols.length) {
    match (in symbols[index].targetModule) {
      some(_) => links.push(index);
      none => {}
    }
    index = index + 1;
  }
  return links;
}

// The index in `module.reexports` of the re-export named `name`, or
// reexports.length.
export function reexportSymbolIndex(in module: ResolvedModule, in name: String): usize {
  let index: usize = 0;
  while (index < module.reexports.length) {
    if (module.reexports[index].name == name) return index;
    index = index + 1;
  }
  return module.reexports.length;
}

// The symbol of the function declared at `offset`: members of an overload
// set share a name, so the name alone may find another member.
export function functionSymbolIndexAt(in module: ResolvedModule, in name: String, offset: usize): usize {
  const named = moduleSymbolIndex(module, name);
  if (named >= module.symbols.length || !module.symbols[named].overloaded || module.symbols[named].offset == offset) {
    return named;
  }
  let index: usize = 0;
  while (index < module.symbols.length) {
    if (module.symbols[index].offset == offset && module.symbols[index].name == name) return index;
    index = index + 1;
  }
  return module.symbols.length;
}

export function moduleSymbolIndex(in module: ResolvedModule, in name: String): usize {
  const found = module.symbolIndices.get(name);
  match (in found) {
    some(index) => return index;
    none => {}
  }
  for (const header of module.headerImports) {
    if (!stringStartsWith(name, header.names.namespace)) continue;
    const shared = header.names.indices.get(name);
    match (in shared) {
      some(index) => return header.start + index;
      none => {}
    }
  }
  return module.symbols.length;
}

export struct SymbolPosition {
  offset: usize;
  line: usize;
  column: usize;
}

// Where a module's source names a symbol. A header's name has the place of the
// import that gave it.
export function symbolPosition(in module: ResolvedModule, index: usize): SymbolPosition {
  for (const header of module.headerImports) {
    if (index >= header.start && index < header.start + header.names.symbols.length) {
      return SymbolPosition({ offset: header.offset, line: header.line, column: header.column });
    }
  }
  const symbol = module.symbols[index];
  return SymbolPosition({ offset: symbol.offset, line: symbol.line, column: symbol.column });
}

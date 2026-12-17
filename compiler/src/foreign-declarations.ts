import { existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import type { SourceLocation } from "./ast.ts";
import { DiagnosticError } from "./diagnostics.ts";
import type {
  ApiNotes,
  ByteBufferProjectionNote,
  FunctionProjectionNote,
  PointerNote,
  StatusNote,
} from "./foreign-api-notes.ts";
import type {
  ForeignConstant,
  ForeignCallbackTypedef,
  ForeignBlockType,
  ForeignFunctionDeclaration,
  ForeignFieldProjection,
  ForeignNamedType,
  ForeignObjCInterface,
  ForeignObjCMethod,
  ForeignUnionDiscriminant,
} from "./foreign-ir.ts";
import type { ForeignThreadContract } from "./foreign-ir.ts";
import { callbackParameterSpellings, callbackReturnSpelling, normalizeCallbackContextType } from "./foreign-type-spelling.ts";
import { lex, type Token } from "./lexer.ts";
import { validateSelectorContract } from "./objc-selector-contracts.ts";

export type ContractParameter = {
  readonly name: string;
  readonly mode: "value" | "in" | "inout" | "out" | "move";
  readonly nullable: boolean;
  readonly nullOnly: boolean;
  readonly location: SourceLocation;
  readonly typeLocation: SourceLocation;
  readonly release: string | null;
  readonly releaseLocation: SourceLocation | null;
  readonly fixed: string | null;
  readonly fixedLocation: SourceLocation | null;
  readonly fixedValueLocation: SourceLocation | null;
  readonly explicitType: "cstring" | "clong" | null;
  readonly literal: string | null;
  // Native only: a string argument that chooses this declaration of the
  // function, and a handle type for a `void *` parameter.
  readonly textLiteral: string | null;
  readonly handleType: string | null;
};

export type ContractStatusValue = {
  readonly value: number | string;
  readonly location: SourceLocation;
  readonly valueLocation: SourceLocation;
};

export type ForeignFunctionContract = {
  readonly name: string;
  readonly parameters: readonly ContractParameter[];
  readonly returnNullable: boolean;
  readonly returnSemanticType: "inferred" | "view-cstring" | "status-void" | "connection-status";
  readonly statusSuccessValues: readonly (number | string)[];
  readonly statusSuccessLocations: readonly SourceLocation[];
  readonly statusSuccessValueLocations: readonly SourceLocation[];
  readonly throwsLocation: SourceLocation | null;
  readonly release: string | null;
  readonly resultOwnership: "owned" | "borrowed" | null;
  readonly resultOwnershipLocation: SourceLocation | null;
  readonly resultBorrowedFrom: string | null;
  readonly resultBorrowedFromLocation: SourceLocation | null;
  readonly invalidates: readonly {
    readonly parameter: string;
    readonly location: SourceLocation;
    readonly parameterLocation: SourceLocation;
  }[];
  readonly location: SourceLocation;
  readonly nameLocation: SourceLocation;
  readonly returnLocation: SourceLocation;
  readonly releaseLocation: SourceLocation | null;
  readonly thread: ForeignThreadContract;
  readonly threadLocations: ForeignThreadContractLocations;
  readonly callbacks: readonly ForeignCallbackContract[];
  readonly buffers: readonly ForeignBufferContract[];
  readonly asyncCallback: string | null;
  readonly asyncLocation: SourceLocation | null;
  readonly asyncCallbackLocation: SourceLocation | null;
  readonly asyncBindings: readonly {
    readonly name: string;
    readonly location: SourceLocation;
  }[];
  readonly asyncReturnBinding: string | null;
  readonly asyncReturnLocation: SourceLocation | null;
  readonly asyncThrowBinding: string | null;
  readonly asyncThrowLocation: SourceLocation | null;
  readonly executorAffinity: "main" | null;
  readonly executorAffinityLocation: SourceLocation | null;
};

export type ForeignBufferContract = {
  readonly name: string;
  readonly access: "in" | "inout";
  readonly buffer: string;
  readonly factors: readonly string[];
  readonly location: SourceLocation;
  readonly nameLocation: SourceLocation;
  readonly accessLocation: SourceLocation | null;
  readonly typeLocation: SourceLocation;
  readonly dataLocation: SourceLocation;
  readonly lengthLocation: SourceLocation;
  readonly bufferLocation: SourceLocation;
  readonly factorLocations: readonly SourceLocation[];
};

export type ForeignThreadContractLocations = {
  readonly location: SourceLocation | null;
  readonly transfer: SourceLocation | null;
  readonly share: SourceLocation | null;
  readonly deinit: SourceLocation | null;
};

export type ForeignCallbackContract = {
  readonly target: string | null;
  readonly targetLocation: SourceLocation | null;
  readonly signature: ForeignSelectorSignature | null;
  readonly parameter: string;
  readonly cardinality: "once" | "repeatedly";
  readonly context: string | null;
  readonly contextOption: string | null;
  readonly release: string | null;
  readonly nativeType: string | null;
  readonly owner: string | null;
  readonly bytes: ForeignBufferContract | null;
  readonly failure: number | string | null;
  readonly thread: "caller" | "any" | null;
  readonly location: SourceLocation;
  readonly parameterLocation: SourceLocation;
  readonly invokedLocation: SourceLocation;
  readonly cardinalityLocation: SourceLocation;
  readonly contextLocation: SourceLocation | null;
  readonly contextOptionLocation: SourceLocation | null;
  readonly releaseLocation: SourceLocation | null;
  readonly nativeTypeLocation: SourceLocation | null;
  readonly ownerLocation: SourceLocation | null;
  readonly threadLocation: SourceLocation | null;
  readonly failureLocation: SourceLocation | null;
  readonly failureValueLocation: SourceLocation | null;
};

export type ForeignSelectorSignature = {
  readonly parameters: readonly {
    readonly name: string;
    readonly mode: "value" | "in";
    readonly typeName: string;
    readonly location: SourceLocation;
    readonly typeLocation: SourceLocation;
  }[];
  readonly returnType: string;
  readonly returnLocation: SourceLocation;
  readonly location: SourceLocation;
};

export type ForeignDeclarationContracts = {
  readonly moduleSpecifier: string;
  readonly lifetimes: readonly {
    readonly name: string;
    readonly location: SourceLocation;
    readonly nameLocation: SourceLocation;
  }[];
  readonly functions: readonly ForeignFunctionContract[];
  readonly types: readonly ForeignValueContract[];
};

export type ForeignFieldProjectionContract = {
  readonly name: string;
  readonly typeName: "view cstring" | "view cstring | null";
  readonly lifetime: string;
  readonly location: SourceLocation;
  readonly nameLocation: SourceLocation;
  readonly lifetimeLocation: SourceLocation;
};

export type ForeignValueContract = {
  readonly name: string;
  readonly copy: boolean;
  readonly move: boolean;
  readonly deinit: boolean;
  readonly location: SourceLocation;
  readonly nameLocation: SourceLocation;
  readonly copyLocation: SourceLocation | null;
  readonly moveLocation: SourceLocation | null;
  readonly deinitLocation: SourceLocation | null;
  readonly deinitFunction: string | null;
  // A reference-counted handle: `share retain;` and `sink retainFloating;`.
  readonly share: string | null;
  readonly sink: string | null;
  readonly thread: ForeignThreadContract;
  readonly threadLocations: ForeignThreadContractLocations;
  readonly executorAffinity: "main" | null;
  readonly executorAffinityLocation: SourceLocation | null;
  readonly discriminant: ForeignUnionDiscriminantContract | null;
  readonly fieldProjections: readonly ForeignFieldProjectionContract[];
};

export type ForeignUnionDiscriminantContract = ForeignUnionDiscriminant & {
  readonly location: SourceLocation;
  readonly memberLocation: SourceLocation;
  readonly fallbackLocation: SourceLocation;
  readonly variants: readonly {
    readonly name: string;
    readonly member: string | null;
    readonly values: readonly string[];
    readonly location: SourceLocation;
    readonly nameLocation: SourceLocation;
    readonly memberLocation: SourceLocation | null;
    readonly valueLocations: readonly SourceLocation[];
  }[];
};

export function parseForeignDeclarationContracts(source: string, fileName: string): ForeignDeclarationContracts {
  const tokens = lex(source, fileName);
  let index = 0;
  const peek = (): Token => tokens[index];
  const take = (): Token => tokens[index++];
  const at = (text: string): boolean => peek().text === text;
  const fail = (token: Token, message: string): never => {
    throw new DiagnosticError(fileName, token.location, message, {
      code: "Z0801",
      length: Math.max(1, token.text.length),
    });
  };
  const expectText = (text: string): Token => {
    const token = peek();
    if (token.text !== text) fail(token, `expected ${JSON.stringify(text)} in Z declaration file, found ${JSON.stringify(token.text)}`);
    return take();
  };
  const expectIdentifier = (description: string): Token => {
    const token = peek();
    if (token.kind !== "identifier") fail(token, `expected ${description} in Z declaration file, found ${JSON.stringify(token.text)}`);
    return take();
  };
  // A native name is a C, C++, or Objective-C identifier, so it may be spelled
  // like a Z keyword (`scope`, `select`). It never becomes a Z binding.
  const expectNativeName = (description: string): Token => {
    const token = peek();
    const keyword = token.kind === token.text && /^[A-Za-z_][A-Za-z0-9_]*$/.test(token.text);
    if (token.kind !== "identifier" && !keyword) {
      fail(token, `expected ${description} in Z declaration file, found ${JSON.stringify(token.text)}`);
    }
    return take();
  };
  const parseQualifiedName = (): { readonly name: string; readonly location: SourceLocation } => {
    const first = expectNativeName("a native declaration name");
    let name = first.text;
    while (at(".")) {
      take();
      name += `.${expectNativeName("a native declaration name after `.`").text}`;
    }
    return { name, location: first.location };
  };
  const parseInferredType = (): { readonly nullable: boolean; readonly location: SourceLocation } => {
    const placeholder = expectIdentifier("`_` as the header-derived type");
    if (placeholder.text !== "_") fail(placeholder, "the first Z declaration slice requires `_` for a header-derived type");
    if (!at("|")) return { nullable: false, location: placeholder.location };
    take();
    expectText("null");
    return { nullable: true, location: placeholder.location };
  };
  const parseReturnType = (): {
    readonly nullable: boolean;
    readonly location: SourceLocation;
    readonly semanticType: "inferred" | "view-cstring" | "status-void" | "connection-status";
    readonly throwsLocation: SourceLocation | null;
  } => {
    if (at("void") || at("connection")) {
      const result = take();
      const throws = expectText("throws");
      const error = parseInferredType();
      if (error.nullable) fail(throws, "a native status error type cannot be nullable");
      return {
        nullable: false,
        location: result.location,
        semanticType: result.text === "connection" ? "connection-status" : "status-void",
        throwsLocation: throws.location,
      };
    }
    if (!at("view")) return {
      ...parseInferredType(),
      semanticType: "inferred",
      throwsLocation: null,
    };
    const view = take();
    const target = expectIdentifier("`cstring` after `view`");
    if (target.text !== "cstring") fail(target, "foreign borrowed text results currently require `view cstring`");
    let nullable = false;
    if (at("|")) {
      take();
      expectText("null");
      nullable = true;
    }
    return {
      nullable,
      location: view.location,
      semanticType: "view-cstring",
      throwsLocation: null,
    };
  };
  const parseStatusValue = (role = "success"): ContractStatusValue => {
    let sign = 1;
    if (at("-")) {
      take();
      sign = -1;
    } else if (at("+")) {
      take();
    }
    const literal = peek();
    if (sign === 1 && literal.kind === "identifier") {
      take();
      return { value: literal.text, location: literal.location, valueLocation: literal.location };
    }
    if (literal.kind !== "number" || !/^[0-9]+$/.test(literal.text)) {
      fail(literal, `native status ${role} values require an integer literal or header constant`);
    }
    take();
    const value = sign * Number(literal.text);
    if (!Number.isSafeInteger(value)) fail(literal, `native status ${role} value must be a safe integer`);
    return { value, location: literal.location, valueLocation: literal.location };
  };
  const parseBufferProjection = (): ForeignBufferContract => {
    const project = expectText("project");
    let access: ForeignBufferContract["access"] = "in";
    let accessLocation: SourceLocation | null = null;
    if (at("inout")) {
      const capability = take();
      access = "inout";
      accessLocation = capability.location;
    } else if (at("in")) {
      fail(peek(), "Slice projections are already borrowed; omit `in`");
    } else if (at("out") || at("move")) {
      fail(peek(), "project currently supports a read-only Slice or `inout` mutable Slice");
    }
    const name = expectIdentifier("a Z-visible projection name");
    expectText(":");
    const type = expectIdentifier("`Slice<u8>` as the projected Z type");
    if (type.text !== "Slice") fail(type, "native buffer projections currently require `Slice<u8>`");
    expectText("<");
    const element = expectIdentifier("`u8` as the projected Slice element type");
    if (element.text !== "u8") fail(element, "native buffer projections currently support only `Slice<u8>`");
    expectText(">");
    expectText("{");
    let data: Token | null = null;
    let dataKeyword: Token | null = null;
    let lengthKeyword: Token | null = null;
    let factors: Token[] | null = null;
    while (!at("}")) {
      const fact = peek();
      if (at("data")) {
        if (data) fail(fact, `projection ${JSON.stringify(name.text)} cannot declare native data more than once`);
        dataKeyword = take();
        data = expectNativeName("a native buffer parameter after `data`");
        expectText(";");
        continue;
      }
      if (at("length")) {
        if (factors) fail(fact, `projection ${JSON.stringify(name.text)} cannot declare native length more than once`);
        lengthKeyword = take();
        factors = [expectNativeName("a native length parameter after `length`")];
        while (at("*")) {
          take();
          factors.push(expectNativeName("a native length factor after `*`"));
        }
        expectText(";");
        continue;
      }
      fail(fact, `expected "data" or "length" in projection ${JSON.stringify(name.text)}, found ${JSON.stringify(fact.text)}`);
    }
    expectText("}");
    if (!data || !dataKeyword) fail(project, `projection ${JSON.stringify(name.text)} requires \`data <native parameter>;\``);
    if (!factors || !lengthKeyword) fail(project, `projection ${JSON.stringify(name.text)} requires \`length <native parameter>;\``);
    return {
      name: name.text,
      access,
      buffer: data.text,
      factors: factors.map((factor) => factor.text),
      location: project.location,
      nameLocation: name.location,
      accessLocation,
      typeLocation: type.location,
      dataLocation: dataKeyword.location,
      lengthLocation: lengthKeyword.location,
      bufferLocation: data.location,
      factorLocations: factors.map((factor) => factor.location),
    };
  };
  const parseParameter = (): ContractParameter => {
    let mode: ContractParameter["mode"] = "value";
    // `in: _` declares a native parameter named `in`; a mode is followed by the name.
    if (["in", "inout", "out", "move"].includes(peek().text) && tokens[index + 1]?.text !== ":") {
      mode = take().text as ContractParameter["mode"];
    }
    const name = expectNativeName("a native parameter name");
    expectText(":");
    const nullOnly = at("null");
    let explicitType: "cstring" | "clong" | null = null;
    let literal: string | null = null;
    let textLiteral: string | null = null;
    let handleType: string | null = null;
    let type: { readonly nullable: boolean; readonly location: SourceLocation };
    if (nullOnly) {
      type = { nullable: true, location: take().location };
    } else if (at("cstring") || at("clong")) {
      const token = take();
      explicitType = token.text as "cstring" | "clong";
      type = { nullable: false, location: token.location };
    } else if (peek().kind === "string") {
      const token = take();
      textLiteral = token.text;
      type = { nullable: false, location: token.location };
    } else if (mode === "in" && !at("_")) {
      const token = expectNativeName("a handle type name");
      handleType = token.text;
      let nullable = false;
      if (at("|")) {
        take();
        expectText("null");
        nullable = true;
      }
      type = { nullable, location: token.location };
    } else if (!at("_")) {
      const token = expectNativeName("`_`, a supported C ABI type, or a header constant");
      literal = token.text;
      type = { nullable: false, location: token.location };
    } else {
      type = parseInferredType();
    }
    let release: string | null = null;
    let releaseLocation: SourceLocation | null = null;
    let fixed: string | null = null;
    let fixedLocation: SourceLocation | null = null;
    let fixedValueLocation: SourceLocation | null = null;
    if (at("{")) {
      take();
      while (!at("}")) {
        const contract = peek();
        if (at("fixed")) {
          if (fixed) fail(contract, `foreign parameter ${JSON.stringify(name.text)} cannot declare more than one fixed native value`);
          take();
          const expression = expectNativeName("a header-defined fixed native value");
          fixed = expression.text;
          fixedLocation = contract.location;
          fixedValueLocation = expression.location;
          expectText(";");
          continue;
        }
        if (!at("deinit")) {
          fail(contract, `expected "deinit" or "fixed" in foreign parameter contract, found ${JSON.stringify(contract.text)}`);
        }
        if (release) fail(contract, `foreign parameter ${JSON.stringify(name.text)} cannot declare more than one deinit contract`);
        take();
        const parsedRelease = parseQualifiedName();
        release = parsedRelease.name;
        releaseLocation = parsedRelease.location;
        expectText(";");
      }
      expectText("}");
    }
    if (release && mode !== "out") {
      fail(name, "parameter-local deinit is only valid on an out parameter that produces ownership");
    }
    if (nullOnly && mode !== "value") {
      fail(name, "a null-only native parameter cannot also declare in, inout, out, or move");
    }
    if (nullOnly && release) {
      fail(name, "a null-only native parameter cannot produce owned output");
    }
    if ((explicitType || literal) && (release || fixed || nullOnly)) {
      fail(name, "an explicit variadic type or literal discriminant cannot also declare null, fixed, or deinit");
    }
    if (literal && mode !== "value") {
      fail(name, "a native literal discriminant cannot declare in, inout, out, or move");
    }
    if (textLiteral !== null && mode !== "value") {
      fail(name, "a string-literal parameter cannot declare in, inout, out, or move");
    }
    if ((textLiteral !== null || handleType) && (release || fixed || nullOnly)) {
      fail(name, "a string-literal or handle-typed parameter cannot also declare null, fixed, or deinit");
    }
    if (explicitType && mode !== "value" && mode !== "in") {
      fail(name, "an explicit variadic parameter supports value or in access");
    }
    if (fixed && (mode !== "value" || nullOnly || release)) {
      fail(name, "a fixed native parameter cannot also declare a capability, null-only type, or deinit");
    }
    return {
      name: name.text,
      mode,
      nullable: type.nullable,
      nullOnly,
      location: name.location,
      typeLocation: type.location,
      release,
      releaseLocation,
      fixed,
      fixedLocation,
      fixedValueLocation,
      explicitType,
      literal,
      textLiteral,
      handleType,
    };
  };
  const emptyThreadContract = (): {
    readonly thread: ForeignThreadContract;
    readonly locations: ForeignThreadContractLocations;
  } => ({
    thread: { transfer: false, share: false, deinit: false },
    locations: { location: null, transfer: null, share: null, deinit: null },
  });
  const parseThreadContract = (owner: string): {
    readonly thread: ForeignThreadContract;
    readonly locations: ForeignThreadContractLocations;
  } => {
    const start = expectText("thread");
    expectText("{");
    let transfer: SourceLocation | null = null;
    let share: SourceLocation | null = null;
    let deinit: SourceLocation | null = null;
    while (!at("}")) {
      const capability = take();
      if (!["transfer", "share", "deinit"].includes(capability.text)) {
        fail(capability, `expected "transfer", "share", or "deinit" in ${owner} thread contract, found ${JSON.stringify(capability.text)}`);
      }
      const duplicate = capability.text === "transfer" ? transfer : capability.text === "share" ? share : deinit;
      if (duplicate) fail(capability, `${owner} thread contract cannot declare ${capability.text} more than once`);
      if (capability.text === "transfer") transfer = capability.location;
      else if (capability.text === "share") share = capability.location;
      else deinit = capability.location;
      expectText(";");
    }
    expectText("}");
    if (transfer && share) {
      throw new DiagnosticError(fileName, share, `${owner} thread contract cannot declare both transfer and share; share already implies transfer`, { code: "Z0801" });
    }
    if (!transfer && !share) {
      fail(start, `${owner} thread contract requires transfer or share`);
    }
    return {
      thread: { transfer: Boolean(transfer), share: Boolean(share), deinit: Boolean(deinit) },
      locations: { location: start.location, transfer, share, deinit },
    };
  };
  // `@thread(main)` above `export type` or `export function`, or in front of a
  // selector callback's function type.
  const parseThreadAttribute = (): {
    readonly affinity: "main";
    readonly location: SourceLocation;
  } | null => {
    if (!at("@")) return null;
    const attribute = take();
    expectText("thread");
    expectText("(");
    const executor = expectIdentifier("`main` in `@thread(...)`");
    if (executor.text !== "main") fail(executor, "a native declaration can only be marked `@thread(main)`");
    expectText(")");
    return { affinity: "main", location: attribute.location };
  };
  // The `on thread.main` suffix, still accepted after the name or result.
  const parseExecutorAffinity = (): {
    readonly affinity: "main";
    readonly location: SourceLocation;
  } | null => {
    if (!at("on")) return null;
    const on = take();
    const namespace = expectIdentifier("`thread` after `on`");
    if (namespace.text !== "thread") fail(namespace, "foreign declaration affinity currently requires `on thread.main`");
    expectText(".");
    const executor = expectIdentifier("`main` after `on thread.`");
    if (executor.text !== "main") fail(executor, "foreign declaration affinity currently requires `on thread.main`");
    return { affinity: "main", location: on.location };
  };
  const parseUnionDiscriminant = (): ForeignUnionDiscriminantContract => {
    const start = expectText("discriminant");
    const member = expectNativeName("a native union discriminator member");
    expectText("{");
    const variants: ForeignUnionDiscriminantContract["variants"][number][] = [];
    const names = new Set<string>();
    const values = new Set<string>();
    let fallback: Token | null = null;
    while (!at("}")) {
      if (at("fallback")) {
        const keyword = take();
        if (fallback) fail(keyword, "a discriminated union cannot declare more than one fallback variant");
        fallback = expectIdentifier("a Z-visible fallback variant name");
        if (names.has(fallback.text)) fail(fallback, `duplicate discriminated-union variant ${JSON.stringify(fallback.text)}`);
        names.add(fallback.text);
        expectText(";");
        continue;
      }
      const variantKeyword = expectText("variant");
      const name = expectIdentifier("a Z-visible discriminated-union variant name");
      if (names.has(name.text)) fail(name, `duplicate discriminated-union variant ${JSON.stringify(name.text)}`);
      names.add(name.text);
      expectText("{");
      let nativeMember: Token | null = null;
      const whenValues: Token[] = [];
      while (!at("}")) {
        if (at("member")) {
          const fact = take();
          if (nativeMember) fail(fact, `discriminated-union variant ${JSON.stringify(name.text)} cannot declare more than one native member`);
          nativeMember = expectNativeName("a native union member after `member`");
          expectText(";");
          continue;
        }
        if (at("when")) {
          take();
          const value = expectNativeName("a header constant after `when`");
          if (values.has(value.text)) fail(value, `native discriminator value ${JSON.stringify(value.text)} is already assigned to another variant`);
          values.add(value.text);
          whenValues.push(value);
          expectText(";");
          continue;
        }
        fail(peek(), `expected "member" or "when" in discriminated-union variant ${JSON.stringify(name.text)}, found ${JSON.stringify(peek().text)}`);
      }
      expectText("}");
      if (whenValues.length === 0) {
        fail(variantKeyword, `discriminated-union variant ${JSON.stringify(name.text)} requires at least one \`when HEADER_CONSTANT;\` fact`);
      }
      variants.push({
        name: name.text,
        member: nativeMember?.text ?? null,
        values: whenValues.map((value) => value.text),
        location: variantKeyword.location,
        nameLocation: name.location,
        memberLocation: nativeMember?.location ?? null,
        valueLocations: whenValues.map((value) => value.location),
      });
    }
    expectText("}");
    if (variants.length === 0) fail(start, "a discriminated union requires at least one variant");
    if (!fallback) fail(start, "a discriminated union requires `fallback <name>;` for every undeclared native tag");
    return {
      member: member.text,
      variants,
      fallback: fallback.text,
      location: start.location,
      memberLocation: member.location,
      fallbackLocation: fallback.location,
    };
  };

  expectText("declare");
  expectText("module");
  const moduleToken = peek();
  if (moduleToken.kind !== "string") fail(moduleToken, "expected a native module specifier in Z declaration file");
  const moduleSpecifier = take().text;
  expectText("{");
  const functions: ForeignFunctionContract[] = [];
  const types: ForeignValueContract[] = [];
  const lifetimes: { name: string; location: SourceLocation; nameLocation: SourceLocation }[] = [];
  const lifetimeNames = new Set<string>();
  const typeNames = new Set<string>();
  while (!at("}")) {
    if (at("lifetime")) {
      const lifetime = take();
      const name = expectIdentifier("a foreign lifetime identity");
      if (lifetimeNames.has(name.text)) fail(name, `duplicate foreign lifetime ${JSON.stringify(name.text)}`);
      lifetimeNames.add(name.text);
      lifetimes.push({ name: name.text, location: lifetime.location, nameLocation: name.location });
      expectText(";");
      continue;
    }
    const attributeAffinity = parseThreadAttribute();
    expectText("export");
    if (at("type")) {
      const start = take();
      const parsedName = parseQualifiedName();
      const name = parsedName.name;
      if (typeNames.has(name)) fail(start, `duplicate declaration contract for foreign type ${JSON.stringify(name)}`);
      typeNames.add(name);
      const executorAffinity = attributeAffinity ?? parseExecutorAffinity();
      if (at(";")) {
        if (!executorAffinity) fail(peek(), "an affinity-only foreign type declaration requires `on thread.main`");
        take();
        const emptyThread = emptyThreadContract();
        types.push({
          name,
          copy: false,
          move: false,
          deinit: false,
          location: start.location,
          nameLocation: parsedName.location,
          copyLocation: null,
          moveLocation: null,
          deinitLocation: null,
          deinitFunction: null,
          share: null,
          sink: null,
          thread: emptyThread.thread,
          threadLocations: emptyThread.locations,
          executorAffinity: executorAffinity.affinity,
          executorAffinityLocation: executorAffinity.location,
          discriminant: null,
          fieldProjections: [],
        });
        continue;
      }
      expectText("{");
      let copyLocation: SourceLocation | null = null;
      let moveLocation: SourceLocation | null = null;
      let deinitLocation: SourceLocation | null = null;
      let deinitFunction: string | null = null;
      let share: string | null = null;
      let sink: string | null = null;
      let threadContract = emptyThreadContract();
      let discriminant: ForeignUnionDiscriminantContract | null = null;
      const fieldProjections: ForeignFieldProjectionContract[] = [];
      while (!at("}")) {
        if (at("project")) {
          const projection = take();
          const projectionName = expectIdentifier("a Z-visible projected field name");
          if (fieldProjections.some((candidate) => candidate.name === projectionName.text)) {
            fail(projectionName, `foreign type ${JSON.stringify(name)} cannot project field ${JSON.stringify(projectionName.text)} more than once`);
          }
          expectText(":");
          expectText("view");
          const semanticType = expectIdentifier("`cstring` after `view`");
          if (semanticType.text !== "cstring") fail(semanticType, "the first foreign field-projection tier supports only `view cstring`");
          let nullable = false;
          if (at("|")) {
            take();
            expectText("null");
            nullable = true;
          }
          expectText("{");
          expectText("borrowed");
          expectText("from");
          const lifetime = expectIdentifier("a declared foreign lifetime after `borrowed from`");
          if (!lifetimeNames.has(lifetime.text)) fail(lifetime, `projected field names unknown foreign lifetime ${JSON.stringify(lifetime.text)}`);
          expectText(";");
          expectText("}");
          fieldProjections.push({
            name: projectionName.text,
            typeName: nullable ? "view cstring | null" : "view cstring",
            lifetime: lifetime.text,
            location: projection.location,
            nameLocation: projectionName.location,
            lifetimeLocation: lifetime.location,
          });
          continue;
        }
        if (at("discriminant")) {
          if (discriminant) fail(peek(), `foreign type ${JSON.stringify(name)} cannot declare more than one discriminant contract`);
          discriminant = parseUnionDiscriminant();
          continue;
        }
        if (at("thread")) {
          if (threadContract.locations.location) fail(peek(), `foreign type ${JSON.stringify(name)} cannot declare more than one thread contract`);
          threadContract = parseThreadContract(`foreign type ${JSON.stringify(name)}`);
          continue;
        }
        if (at("share") || at("sink")) {
          const fact = take();
          if ((fact.text === "share" ? share : sink) !== null) {
            fail(fact, `foreign type ${JSON.stringify(name)} cannot declare ${fact.text} more than once`);
          }
          const function_ = parseQualifiedName().name;
          if (fact.text === "share") share = function_;
          else sink = function_;
          expectText(";");
          continue;
        }
        const capability = take();
        if (!["copy", "move", "deinit"].includes(capability.text)) {
          fail(capability, `expected "copy", "move", "deinit", "share", "sink", "thread", "project", or "discriminant" in foreign type contract, found ${JSON.stringify(capability.text)}`);
        }
        if (capability.text === "copy") {
          if (copyLocation) fail(capability, `foreign type ${JSON.stringify(name)} cannot declare copy more than once`);
          copyLocation = capability.location;
        } else if (capability.text === "move") {
          if (moveLocation) fail(capability, `foreign type ${JSON.stringify(name)} cannot declare move more than once`);
          moveLocation = capability.location;
        } else {
          if (deinitLocation) fail(capability, `foreign type ${JSON.stringify(name)} cannot declare deinit more than once`);
          deinitLocation = capability.location;
          if (!at(";")) deinitFunction = parseQualifiedName().name;
        }
        expectText(";");
      }
      expectText("}");
      if (share !== null || sink !== null) {
        // A shared handle copies by taking a reference and is released by its
        // named deinit; it is a pointer identity, not a value with C layout.
        if (share === null) fail(start, `foreign type ${JSON.stringify(name)} declares sink without share`);
        if (!deinitFunction) fail(start, `shared foreign type ${JSON.stringify(name)} must name its release with \`deinit\``);
        if (copyLocation || moveLocation) {
          fail(start, `shared foreign type ${JSON.stringify(name)} copies by share and cannot also declare copy or move`);
        }
        if (threadContract.locations.location || discriminant || fieldProjections.length > 0) {
          fail(start, `shared foreign type ${JSON.stringify(name)} accepts only share, sink, deinit, and \`on thread.main\``);
        }
      }
      const hasLifecycle = Boolean(copyLocation || moveLocation || deinitLocation || threadContract.locations.location);
      if (discriminant && hasLifecycle) {
        throw new DiagnosticError(
          fileName,
          discriminant.location,
          `foreign discriminated union ${JSON.stringify(name)} cannot also declare value lifecycle facts in the first tier`,
          { code: "Z0801" },
        );
      }
      if (hasLifecycle && !deinitLocation) {
        fail(start, `foreign value type ${JSON.stringify(name)} must declare deterministic deinit`);
      }
      if (hasLifecycle && !copyLocation && !moveLocation && share === null) {
        fail(start, `foreign value type ${JSON.stringify(name)} must declare copy or move`);
      }
      if (!hasLifecycle && !executorAffinity && !discriminant && fieldProjections.length === 0) {
        fail(start, `foreign type ${JSON.stringify(name)} must declare lifecycle facts, projections, a discriminant contract, or \`on thread.main\``);
      }
      types.push({
        name,
        copy: Boolean(copyLocation),
        move: Boolean(moveLocation),
        deinit: Boolean(deinitLocation),
        location: start.location,
        nameLocation: parsedName.location,
        copyLocation,
        moveLocation,
        deinitLocation,
        deinitFunction,
        share,
        sink,
        thread: threadContract.thread,
        threadLocations: threadContract.locations,
        executorAffinity: executorAffinity?.affinity ?? null,
        executorAffinityLocation: executorAffinity?.location ?? null,
        discriminant,
        fieldProjections,
      });
      continue;
    }
    const start = expectText("function");
    const parsedName = parseQualifiedName();
    const name = parsedName.name;
    expectText("(");
    const parameters: ContractParameter[] = [];
    if (!at(")")) {
      parameters.push(parseParameter());
      while (at(",")) {
        take();
        parameters.push(parseParameter());
      }
    }
    expectText(")");
    expectText(":");
    const returnType = parseReturnType();
    const executorAffinity = attributeAffinity ?? parseExecutorAffinity();
    const returnNullable = returnType.nullable;
    const statusSuccessValues: (number | string)[] = [];
    const statusSuccessLocations: SourceLocation[] = [];
    const statusSuccessValueLocations: SourceLocation[] = [];
    let release: string | null = null;
    let releaseLocation: SourceLocation | null = null;
    let resultOwnership: "owned" | "borrowed" | null = null;
    let resultOwnershipLocation: SourceLocation | null = null;
    let resultBorrowedFrom: string | null = null;
    let resultBorrowedFromLocation: SourceLocation | null = null;
    const invalidates: {
      parameter: string;
      location: SourceLocation;
      parameterLocation: SourceLocation;
    }[] = [];
    let threadContract = emptyThreadContract();
    const callbacks: ForeignCallbackContract[] = [];
    const buffers: ForeignBufferContract[] = [];
    let asyncCallback: string | null = null;
    let asyncLocation: SourceLocation | null = null;
    let asyncCallbackLocation: SourceLocation | null = null;
    let asyncBindings: { readonly name: string; readonly location: SourceLocation }[] = [];
    let asyncReturnBinding: string | null = null;
    let asyncReturnLocation: SourceLocation | null = null;
    let asyncThrowBinding: string | null = null;
    let asyncThrowLocation: SourceLocation | null = null;
    if (at("{")) {
      take();
      while (!at("}")) {
        const contract = peek();
        if (at("async")) {
          if (asyncCallback) fail(contract, `foreign function ${JSON.stringify(name)} cannot declare more than one async callback`);
          asyncLocation = take().location;
          const callback = expectNativeName("a terminal callback parameter name after `async`");
          asyncCallback = callback.text;
          asyncCallbackLocation = callback.location;
          if (at(";")) {
            take();
            continue;
          }
          expectText("(");
          if (!at(")")) {
            const binding = expectIdentifier("an async callback value binding");
            asyncBindings.push({ name: binding.text, location: binding.location });
            while (at(",")) {
              take();
              const next = expectIdentifier("an async callback value binding");
              if (asyncBindings.some((candidate) => candidate.name === next.text)) {
                fail(next, `async callback binding ${JSON.stringify(next.text)} cannot be declared more than once`);
              }
              asyncBindings.push({ name: next.text, location: next.location });
            }
          }
          expectText(")");
          expectText("{");
          while (!at("}")) {
            const projection = peek();
            if (at("return")) {
              if (asyncReturnBinding) fail(projection, "an async callback projection cannot declare more than one return binding");
              take();
              const binding = expectIdentifier("an async callback binding after `return`");
              asyncReturnBinding = binding.text;
              asyncReturnLocation = projection.location;
              expectText(";");
              continue;
            }
            if (at("throw")) {
              if (asyncThrowBinding) fail(projection, "an async callback projection cannot declare more than one throw binding");
              take();
              const binding = expectIdentifier("an async callback binding after `throw`");
              asyncThrowBinding = binding.text;
              asyncThrowLocation = projection.location;
              expectText(";");
              continue;
            }
            fail(projection, `expected "return" or "throw" in async callback projection, found ${JSON.stringify(projection.text)}`);
          }
          expectText("}");
          if (!asyncThrowBinding) {
            fail(contract, "an expanded async callback projection requires `throw <binding>;`; use `async <callback>;` for an infallible callback");
          }
          continue;
        }
        if (at("thread")) {
          if (threadContract.locations.location) fail(contract, `foreign function ${JSON.stringify(name)} cannot declare more than one result thread contract`);
          threadContract = parseThreadContract(`result of foreign function ${JSON.stringify(name)}`);
          continue;
        }
        if (at("callback")) {
          take();
          const callback = expectNativeName("a native callback parameter name");
          if (callbacks.some((entry) => entry.parameter === callback.text)) {
            fail(callback, `foreign function ${JSON.stringify(name)} cannot declare callback ${JSON.stringify(callback.text)} more than once`);
          }
          expectText("{");
          let context: Token | null = null;
          let contextOption: Token | null = null;
          let callbackRelease: Token | null = null;
          let nativeType: Token | null = null;
          let target: Token | null = null;
          let signature: ForeignSelectorSignature | null = null;
          let callbackOwner: Token | null = null;
          let bytes: ForeignCallbackContract["bytes"] = null;
          let callbackFailure: ContractStatusValue | null = null;
          let callbackFailureLocation: SourceLocation | null = null;
          let callbackThread: Token | null = null;
          let invoked: Token | null = null;
          let cardinality: Token | null = null;
          while (!at("}")) {
            const callbackFact = peek();
            if (at("invoked")) {
              if (invoked) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare invocation cardinality more than once`);
              invoked = take();
              cardinality = expectIdentifier("`once` or `repeatedly` after `invoked`");
              if (cardinality.text !== "once" && cardinality.text !== "repeatedly") {
                fail(cardinality, `callback invocation cardinality must be "once" or "repeatedly", found ${JSON.stringify(cardinality.text)}`);
              }
              expectText(";");
              continue;
            }
            if (at("type")) {
              if (nativeType || signature) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one native type`);
              take();
              const callbackAffinity = parseThreadAttribute();
              if (callbackAffinity || at("(")) {
                expectText("(");
                // An Objective-C method's type states a SEL's erased signature;
                // a C function's may also write `_` or `_ | null`, which the
                // native compiler checks against the header.
                const selector = name.includes(".");
                const parameters: ForeignSelectorSignature["parameters"][number][] = [];
                while (!at(")")) {
                  const location = peek().location;
                  let mode: "value" | "in" = "value";
                  if (at("in")) { take(); mode = "in"; }
                  else if (at("inout") || at("out") || at("move")) fail(peek(), "selector callback parameters support value or in capabilities only");
                  const parameter = expectNativeName("a selector callback parameter name");
                  if (parameters.some((entry) => entry.name === parameter.text)) fail(parameter, `duplicate selector callback parameter ${JSON.stringify(parameter.text)}`);
                  expectText(":");
                  const type = expectIdentifier("an explicit selector callback type");
                  if (selector && type.text === "_") fail(type, "a selector callback type must be explicit because SEL erases its signature");
                  let typeName = type.text;
                  if (!selector && at("|")) {
                    take();
                    expectText("null");
                    typeName = `${typeName} | null`;
                  }
                  parameters.push({ name: parameter.text, mode, typeName, location, typeLocation: type.location });
                  if (!at(",")) break;
                  take();
                }
                expectText(")");
                expectText("=>");
                const result = expectIdentifier("an explicit selector callback return type");
                if (selector && !callbackAffinity) {
                  expectText("on");
                  expectText("thread");
                  expectText(".");
                  expectText("main");
                }
                signature = { parameters, returnType: result.text, returnLocation: result.location, location: callbackFact.location };
                expectText(";");
                continue;
              }
              nativeType = expectNativeName("a native callback typedef name");
              expectText(";");
              continue;
            }
            if (at("target")) {
              if (target) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare target more than once`);
              take();
              target = expectNativeName("a native object parameter name after target");
              expectText(";");
              continue;
            }
            if (at("context")) {
              if (context || contextOption) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one context source`);
              take();
              if (at("option")) {
                take();
                contextOption = expectNativeName("a native context option constant");
              } else {
                context = expectNativeName("a native callback context parameter name");
              }
              expectText(";");
              continue;
            }
            if (at("owner")) {
              if (callbackOwner) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one owner`);
              take();
              callbackOwner = expectNativeName("an owner parameter name");
              expectText(";");
              continue;
            }
            if (at("project")) {
              if (bytes) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one byte-slice projection`);
              bytes = parseBufferProjection();
              continue;
            }
            if (at("failure")) {
              if (callbackFailure) {
                fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one native failure value`);
              }
              take();
              callbackFailureLocation = callbackFact.location;
              callbackFailure = parseStatusValue("failure");
              expectText(";");
              continue;
            }
            if (at("success")) {
              fail(
                callbackFact,
                `success inside callback ${JSON.stringify(callback.text)} would describe the callback return; return successful values from the Z callback body instead`,
              );
            }
            if (at("deinit")) {
              if (callbackRelease) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one deinit parameter`);
              take();
              callbackRelease = expectNativeName("a native callback release parameter name");
              expectText(";");
              continue;
            }
            if (at("thread")) {
              if (callbackThread) fail(callbackFact, `callback ${JSON.stringify(callback.text)} cannot declare more than one thread guarantee`);
              take();
              callbackThread = expectIdentifier("a callback thread guarantee");
              if (callbackThread.text !== "caller" && callbackThread.text !== "any") {
                fail(callbackThread, `callback threading must be "caller" or "any", found ${JSON.stringify(callbackThread.text)}`);
              }
              expectText(";");
              continue;
            }
            fail(
              callbackFact,
              `expected "type", "target", "context", "owner", "project", "failure", "deinit", "thread", or "invoked" in foreign callback contract, found ${JSON.stringify(callbackFact.text)}`,
            );
          }
          expectText("}");
          if (!invoked || !cardinality) {
            fail(
              callback,
              `callback ${JSON.stringify(callback.text)} requires explicit invocation cardinality; add \`invoked once;\` for an exactly-once callback or \`invoked repeatedly;\` for zero or more invocations`,
            );
          }
          callbacks.push({
            target: target?.text ?? null,
            targetLocation: target?.location ?? null,
            signature,
            parameter: callback.text,
            cardinality: cardinality.text as "once" | "repeatedly",
            context: context?.text ?? null,
            contextOption: contextOption?.text ?? null,
            release: callbackRelease?.text ?? null,
            nativeType: nativeType?.text ?? null,
            owner: callbackOwner?.text ?? null,
            bytes,
            failure: callbackFailure?.value ?? null,
            thread: callbackThread?.text === "any" ? "any" : callbackThread ? "caller" : null,
            location: contract.location,
            parameterLocation: callback.location,
            invokedLocation: invoked.location,
            cardinalityLocation: cardinality.location,
            contextLocation: context?.location ?? null,
            contextOptionLocation: contextOption?.location ?? null,
            releaseLocation: callbackRelease?.location ?? null,
            nativeTypeLocation: nativeType?.location ?? null,
            ownerLocation: callbackOwner?.location ?? null,
            threadLocation: callbackThread?.location ?? null,
            failureLocation: callbackFailureLocation,
            failureValueLocation: callbackFailure?.valueLocation ?? null,
          });
          continue;
        }
        if (at("project")) {
          const projection = parseBufferProjection();
          if (buffers.some((candidate) => candidate.buffer === projection.buffer)) {
            throw new DiagnosticError(
              fileName,
              projection.bufferLocation,
              `foreign function ${JSON.stringify(name)} cannot project buffer ${JSON.stringify(projection.buffer)} more than once`,
              { code: "Z0801" },
            );
          }
          if (buffers.some((candidate) => candidate.name === projection.name)) {
            throw new DiagnosticError(
              fileName,
              projection.nameLocation,
              `foreign function ${JSON.stringify(name)} cannot declare projection ${JSON.stringify(projection.name)} more than once`,
              { code: "Z0801" },
            );
          }
          buffers.push(projection);
          continue;
        }
        if (at("success")) {
          if (returnType.semanticType !== "status-void" && returnType.semanticType !== "connection-status") {
            fail(contract, "success is only valid on a `void throws _` or `connection throws _` native status projection");
          }
          take();
          const parsed = parseStatusValue();
          if (statusSuccessValues.includes(parsed.value)) {
            fail(contract, `foreign function ${JSON.stringify(name)} cannot declare success status ${parsed.value} more than once`);
          }
          statusSuccessValues.push(parsed.value);
          statusSuccessLocations.push(contract.location);
          statusSuccessValueLocations.push(parsed.valueLocation);
          expectText(";");
          continue;
        }
        if (at("owned") || at("borrowed")) {
          if (resultOwnership) {
            fail(contract, `foreign function ${JSON.stringify(name)} cannot declare both owned and borrowed result ownership`);
          }
          resultOwnership = take().text as "owned" | "borrowed";
          resultOwnershipLocation = contract.location;
          if (resultOwnership === "borrowed" && at("from")) {
            take();
            const owner = expectNativeName("an owner parameter name after `borrowed from`");
            resultBorrowedFrom = owner.text;
            resultBorrowedFromLocation = owner.location;
          }
          expectText(";");
          continue;
        }
        if (at("invalidates")) {
          const invalidatesToken = take();
          const parameter = expectNativeName("an owner parameter name after `invalidates`");
          if (invalidates.some((candidate) => candidate.parameter === parameter.text)) {
            fail(parameter, `foreign function ${JSON.stringify(name)} cannot invalidate parameter ${JSON.stringify(parameter.text)} more than once`);
          }
          invalidates.push({
            parameter: parameter.text,
            location: invalidatesToken.location,
            parameterLocation: parameter.location,
          });
          expectText(";");
          continue;
        }
        if (at("failure")) {
          fail(
            contract,
            `failure is scoped to a callback return; place it inside \`callback <name> { ... }\` rather than on foreign function ${JSON.stringify(name)}`,
          );
        }
        if (!at("deinit")) {
          fail(contract, `expected "async", "project", "deinit", "owned", "borrowed", "invalidates", "thread", "callback", or "success" in foreign function contract, found ${JSON.stringify(contract.text)}`);
        }
        if (release) fail(contract, `foreign function ${JSON.stringify(name)} cannot declare more than one deinit contract`);
        take();
        const parsedRelease = parseQualifiedName();
        release = parsedRelease.name;
        releaseLocation = parsedRelease.location;
        expectText(";");
      }
      expectText("}");
    } else {
      expectText(";");
    }
    if (threadContract.locations.location && !release) {
      throw new DiagnosticError(fileName, threadContract.locations.location, `result thread contract on ${JSON.stringify(name)} requires an owned return with deinit`, { code: "Z0801" });
    }
    if (returnType.semanticType === "status-void" || returnType.semanticType === "connection-status") {
      if (statusSuccessValues.length === 0) {
        fail(start, `native status projection ${JSON.stringify(name)} requires at least one success value`);
      }
      if (release || threadContract.locations.location) {
        fail(start, `native status projection ${JSON.stringify(name)} cannot declare result deinit or thread ownership`);
      }
      if (resultOwnership) {
        fail(start, `native status projection ${JSON.stringify(name)} cannot also declare ${resultOwnership} resource ownership`);
      }
    }
    if (release && resultOwnership) {
      fail(start, `foreign function ${JSON.stringify(name)} cannot combine pointer deinit ownership with ${resultOwnership} value-resource ownership`);
    }
    if (resultBorrowedFrom) {
      const owner = parameters.find((parameter) => parameter.name === resultBorrowedFrom);
      if (!owner) {
        throw new DiagnosticError(
          fileName,
          resultBorrowedFromLocation!,
          `borrowed result from ${JSON.stringify(name)} names unknown owner parameter ${JSON.stringify(resultBorrowedFrom)}`,
          { code: "Z0801" },
        );
      }
      if (owner.mode !== "in") {
        throw new DiagnosticError(
          fileName,
          resultBorrowedFromLocation!,
          `borrowed result owner ${JSON.stringify(resultBorrowedFrom)} must be an immutable \`in\` parameter`,
          {
            code: "Z0801",
            notes: ["the owner must remain stable for the full lifetime of the returned view"],
          },
        );
      }
      if (owner.nullable || owner.nullOnly) {
        throw new DiagnosticError(
          fileName,
          resultBorrowedFromLocation!,
          `borrowed result owner ${JSON.stringify(resultBorrowedFrom)} must be non-null`,
          { code: "Z0801" },
        );
      }
    }
    for (const invalidation of invalidates) {
      const owner = parameters.find((parameter) => parameter.name === invalidation.parameter);
      if (!owner) {
        if (lifetimeNames.has(invalidation.parameter)) continue;
        throw new DiagnosticError(
          fileName,
          invalidation.parameterLocation,
          `invalidation on ${JSON.stringify(name)} names unknown owner parameter ${JSON.stringify(invalidation.parameter)}`,
          { code: "Z0801" },
        );
      }
      if (owner.mode !== "in") {
        throw new DiagnosticError(
          fileName,
          invalidation.parameterLocation,
          `invalidated owner ${JSON.stringify(invalidation.parameter)} must be an immutable \`in\` parameter`,
          {
            code: "Z0801",
            notes: ["invalidation describes native referent state without changing the pointer-slot ABI"],
          },
        );
      }
      if (owner.nullable || owner.nullOnly) {
        throw new DiagnosticError(
          fileName,
          invalidation.parameterLocation,
          `invalidated owner ${JSON.stringify(invalidation.parameter)} must be non-null`,
          { code: "Z0801" },
        );
      }
    }
    functions.push({
      name,
      parameters,
      returnNullable,
      returnSemanticType: returnType.semanticType,
      statusSuccessValues,
      statusSuccessLocations,
      statusSuccessValueLocations,
      throwsLocation: returnType.throwsLocation,
      release,
      resultOwnership,
      resultOwnershipLocation,
      resultBorrowedFrom,
      resultBorrowedFromLocation,
      invalidates,
      location: start.location,
      nameLocation: parsedName.location,
      returnLocation: returnType.location,
      releaseLocation,
      thread: threadContract.thread,
      threadLocations: threadContract.locations,
      callbacks,
      buffers,
      asyncCallback,
      asyncLocation,
      asyncCallbackLocation,
      asyncBindings,
      asyncReturnBinding,
      asyncReturnLocation,
      asyncThrowBinding,
      asyncThrowLocation,
      executorAffinity: executorAffinity?.affinity ?? null,
      executorAffinityLocation: executorAffinity?.location ?? null,
    });
  }
  expectText("}");
  if (peek().kind !== "eof") fail(peek(), `expected the end of the declaration file, found ${JSON.stringify(peek().text)}`);
  return { moduleSpecifier, lifetimes, functions, types };
}

function resolveContractNamedType(
  typeName: string,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
): ForeignNamedType | null {
  return namedTypes.get(typeName)
    ?? [...namedTypes.values()].find((candidate) => (
      candidate.typeName === typeName
      || candidate.qualifiedName === typeName
      || candidate.exportName === typeName
      || candidate.cName === typeName
    ))
    ?? null;
}

function integerRepresentation(
  typeName: string,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
): string | null {
  if (/^(?:i|u)(?:8|16|32|64)$/.test(typeName) || typeName === "isize" || typeName === "usize") {
    return typeName;
  }
  const named = resolveContractNamedType(typeName, namedTypes);
  if (named?.kind === "enum" || named?.kind === "scalar") return named.underlying;
  return null;
}

function validateUnionDiscriminantContract(
  contract: ForeignValueContract,
  namedType: ForeignNamedType | null,
  constants: ReadonlyMap<string, ForeignConstant>,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  fileName: string,
): ForeignUnionDiscriminant {
  const discriminant = contract.discriminant!;
  if (namedType?.kind !== "record" || namedType.layout !== "union") {
    throw new DiagnosticError(
      fileName,
      discriminant.location,
      `discriminant contract for ${JSON.stringify(contract.name)} requires a native C union`,
      { code: "Z0801" },
    );
  }
  const tagField = namedType.fields.find((field) => field.name === discriminant.member);
  if (!tagField) {
    throw new DiagnosticError(
      fileName,
      discriminant.memberLocation,
      `native union ${JSON.stringify(contract.name)} has no supported discriminator member ${JSON.stringify(discriminant.member)}`,
      { code: "Z0801" },
    );
  }
  const tagRepresentation = integerRepresentation(tagField.typeName, namedTypes);
  if (!tagRepresentation) {
    throw new DiagnosticError(
      fileName,
      discriminant.memberLocation,
      `native union discriminator ${JSON.stringify(discriminant.member)} must be an integer scalar or nominal enum, found ${tagField.typeName}`,
      { code: "Z0801" },
    );
  }
  const tagNamed = resolveContractNamedType(tagField.typeName, namedTypes);
  const normalizedVariants: ForeignUnionDiscriminant["variants"][number][] = [];
  for (const variant of discriminant.variants) {
    if (variant.member) {
      const field = namedType.fields.find((candidate) => candidate.name === variant.member);
      if (!field) {
        throw new DiagnosticError(
          fileName,
          variant.memberLocation!,
          `native union ${JSON.stringify(contract.name)} has no safely representable member ${JSON.stringify(variant.member)}`,
          {
            code: "Z0801",
            notes: ["the native member must resolve to a cleanup-free struct; pointer-bearing structs are exposed only as views"],
          },
        );
      }
      const payload = resolveContractNamedType(field.typeName, namedTypes);
      if (payload?.kind !== "record" || payload.layout !== "struct" || payload.resource) {
        throw new DiagnosticError(
          fileName,
          variant.memberLocation!,
          `discriminated-union member ${JSON.stringify(variant.member)} must contain a cleanup-free native struct payload`,
          { code: "Z0801" },
        );
      }
    }
    const values = variant.values.map((value, index) => {
      const constant = constants.get(value);
      if (!constant) {
        throw new DiagnosticError(
          fileName,
          variant.valueLocations[index],
          `discriminated-union variant ${JSON.stringify(variant.name)} names unknown header constant ${JSON.stringify(value)}`,
          { code: "Z0801" },
        );
      }
      const constantNamed = resolveContractNamedType(constant.typeName, namedTypes);
      const constantRepresentation = integerRepresentation(constant.typeName, namedTypes);
      const exactNominalTag = tagNamed?.kind === "enum";
      if (
        !constantRepresentation
        || (exactNominalTag && constant.typeName !== tagNamed.typeName)
      ) {
        throw new DiagnosticError(
          fileName,
          variant.valueLocations[index],
          `header constant ${JSON.stringify(value)} of type ${constantNamed?.exportName ?? constant.typeName} is incompatible with discriminator member ${JSON.stringify(discriminant.member)} of type ${tagNamed?.exportName ?? tagField.typeName}`,
          { code: "Z0801" },
        );
      }
      return constant.cName;
    });
    normalizedVariants.push({
      name: variant.name,
      member: variant.member,
      values,
    });
  }
  return {
    member: discriminant.member,
    variants: normalizedVariants,
    fallback: discriminant.fallback,
  };
}

// The release of the shared handle type a C result names, as `GtkWidget *`
// or a pointer typedef, or null when it names none.
function sharedHandleRelease(types: readonly ForeignValueContract[], nativeName: string): string | null {
  const spelling = nativeName.replace(/^const\s+/, "").trim();
  const pointee = spelling.endsWith("*") ? spelling.slice(0, -1).trim() : spelling;
  const shared = types.find((type) => type.share !== null && type.name === pointee);
  return shared?.deinitFunction ?? null;
}

export function foreignDeclarationApiNotes(
  contracts: ForeignDeclarationContracts,
  declarations: ReadonlyMap<string, ForeignFunctionDeclaration>,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  interfaces: ReadonlyMap<string, ForeignObjCInterface>,
  constants: ReadonlyMap<string, ForeignConstant>,
  callbackTypedefs: ReadonlyMap<string, ForeignCallbackTypedef>,
  expectedModuleSpecifier: string,
  includeDirectory: string,
  fileName: string,
): ApiNotes {
  const declaredHeader = resolve(dirname(fileName), contracts.moduleSpecifier);
  const importedHeader = resolve(includeDirectory, expectedModuleSpecifier);
  const exactSpecifier = contracts.moduleSpecifier === expectedModuleSpecifier;
  if (declaredHeader !== importedHeader && (!exactSpecifier || existsSync(declaredHeader))) {
    throw new DiagnosticError(
      fileName,
      { offset: 0, line: 1, column: 1, fileName },
      `Z declaration module ${JSON.stringify(contracts.moduleSpecifier)} does not match imported header ${JSON.stringify(expectedModuleSpecifier)}; resolved ${JSON.stringify(declaredHeader)} instead of ${JSON.stringify(importedHeader)}`,
      { code: "Z0801" },
    );
  }
  const functions: Record<string, {
    return?: PointerNote;
    parameters?: Record<string, PointerNote>;
    invalidates?: number[];
    invalidatesLifetimes?: string[];
    status?: StatusNote;
    buffers?: ByteBufferProjectionNote[];
    executorAffinity?: "main";
    projections?: FunctionProjectionNote[];
  }> = {};
  const types: Record<string, {
    executorAffinity?: "main";
    discriminant?: ForeignUnionDiscriminant;
    fieldProjections?: readonly ForeignFieldProjection[];
  }> = {};
  const objcMethods: Record<string, {
    selectorCallbacks?: NonNullable<ForeignObjCMethod["selectorCallbacks"]>;
    parameters?: Record<string, PointerNote>;
    executorAffinity?: "main";
    async?: {
      readonly callbackParameter: number;
      readonly resultParameter: number | null;
      readonly errorParameter: number | null;
    };
  }> = {};
  for (const contract of contracts.types) {
    const namedType = namedTypes.get(contract.name);
    const interfaceType = interfaces.get(contract.name);
    if (!namedType && !interfaceType) {
      throw new DiagnosticError(
        fileName,
        contract.nameLocation,
        `declaration names unknown foreign type ${JSON.stringify(contract.name)}`,
        { code: "Z0801" },
      );
    }
    const discriminant = contract.discriminant
      ? validateUnionDiscriminantContract(
          contract,
          namedType ?? null,
          constants,
          namedTypes,
          fileName,
        )
      : null;
    const fieldProjections = contract.fieldProjections.map((projection) => {
      if (namedType?.kind !== "record" || namedType.layout !== "struct") {
        throw new DiagnosticError(
          fileName,
          projection.location,
          `field projection for ${JSON.stringify(contract.name)} requires a native C struct`,
          { code: "Z0801" },
        );
      }
      const nativeField = namedType.nativeFields.find((field) => field.name === projection.name);
      if (!nativeField) {
        throw new DiagnosticError(
          fileName,
          projection.nameLocation,
          `native struct ${JSON.stringify(contract.name)} has no field ${JSON.stringify(projection.name)}`,
          { code: "Z0801" },
        );
      }
      const normalizedNativeType = nativeField.cName
        .replace(/\b(?:restrict|_Nonnull|_Nullable|_Null_unspecified)\b/g, "")
        .replace(/\s+/g, " ")
        .trim();
      if (!/^const (?:signed |unsigned )?char \*$/.test(normalizedNativeType)) {
        throw new DiagnosticError(
          fileName,
          projection.nameLocation,
          `projected field ${JSON.stringify(projection.name)} must be a native const char *, found ${JSON.stringify(nativeField.cName)}`,
          {
            code: "Z0801",
            notes: ["the first field-projection tier supports borrowed immutable C strings only"],
          },
        );
      }
      return {
        name: projection.name,
        nativeField: projection.name,
        typeName: projection.typeName,
        lifetime: `foreign:${contracts.moduleSpecifier}:${projection.lifetime}`,
      } as const;
    });
    types[contract.name] = {
      ...(contract.executorAffinity ? { executorAffinity: contract.executorAffinity } : {}),
      ...(discriminant ? { discriminant } : {}),
      ...(fieldProjections.length > 0 ? { fieldProjections } : {}),
    };
  }
  for (const contract of contracts.functions) {
    const declaration = declarations.get(contract.name);
    if (!declaration) {
      const method = resolveObjCMethodContract(contract, interfaces, fileName);
      if (!method) {
        const kind = contract.name.includes(".")
          ? "foreign function or Objective-C method"
          : "foreign function";
        throw new DiagnosticError(fileName, contract.location, `declaration names unknown ${kind} ${JSON.stringify(contract.name)}`, { code: "Z0801" });
      }
      objcMethods[method.key] = objectiveCMethodApiNote(contract, method.method, namedTypes, interfaces, fileName);
      continue;
    }
    // A declaration chosen by a string argument, or one that types a
    // `void *` parameter as a handle, is checked by the native compiler only.
    if (contract.parameters.some((parameter) => parameter.textLiteral !== null || parameter.handleType)) continue;
    // A C function's callback may carry a type line, which the native
    // compiler checks against the header; only a SEL takes a target.
    const selectorContract = contract.callbacks.find((callback) => callback.target);
    if (selectorContract) throw new DiagnosticError(fileName, selectorContract.location,
      "target and inline callback type facts require an Objective-C SEL method parameter", { code: "Z0801" });
    if (contract.asyncCallback) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        "the first async callback projection tier supports Objective-C methods only",
        { code: "Z0801" },
      );
    }
    const pairedCallback = contract.returnSemanticType === "connection-status"
      ? contract.callbacks[0] ?? null
      : null;
    if (contract.returnSemanticType === "connection-status" && contract.callbacks.length !== 1) {
      throw new DiagnosticError(
        fileName,
        contract.returnLocation,
        "a connection status projection requires exactly one callback contract",
        { code: "Z0801" },
      );
    }
    if (pairedCallback) validatePairedOptionCallbackContract(
      contract,
      pairedCallback,
      declaration,
      callbackTypedefs,
      constants,
      namedTypes,
      fileName,
    );
    const buffers = validateFunctionBufferContracts(contract, declaration, fileName);
    const projection = contract.parameters.some((parameter) => parameter.literal || parameter.explicitType)
      || Boolean(pairedCallback)
      || declaration.overloads.some((overload) => contract.parameters.length > overload.parameters.length);
    const parameters: Record<string, PointerNote> = {};
    for (const overload of declaration.overloads) {
      if (
        (!projection && overload.parameters.length !== contract.parameters.length)
        || (projection && (!overload.variadic || contract.parameters.length < overload.parameters.length))
      ) {
        throw new DiagnosticError(
          fileName,
          contract.location,
          projection
            ? `typed variadic declaration for ${JSON.stringify(contract.name)} requires a variadic native function and at least its ${overload.parameters.length} fixed parameters`
            : `declaration for ${JSON.stringify(contract.name)} has ${contract.parameters.length} parameters but the native declaration has ${overload.parameters.length}`,
          { code: "Z0801" },
        );
      }
      for (let parameterIndex = 0; parameterIndex < overload.parameters.length; parameterIndex += 1) {
        const parameter = contract.parameters[parameterIndex];
        const native = overload.parameters[parameterIndex];
        if (parameter.explicitType) {
          throw new DiagnosticError(
            fileName,
            parameter.typeLocation,
            `explicit type ${JSON.stringify(parameter.explicitType)} is only valid for a C variadic argument after the ${overload.parameters.length} fixed native parameters`,
            { code: "Z0801" },
          );
        }
        if (native.name !== null && native.name !== parameter.name) {
          throw new DiagnosticError(
            fileName,
            parameter.location,
            `declaration parameter ${JSON.stringify(parameter.name)} does not match native parameter ${JSON.stringify(native.name)} at position ${parameterIndex + 1}`,
            { code: "Z0801" },
          );
        }
        validateScalarPointerCapability(
          parameter,
          native.type.nativeName,
          native.type.canonicalNativeName,
          namedTypes,
          fileName,
        );
        if (parameter.literal) {
          validateContractConstant(
            parameter.literal,
            parameter.typeLocation,
            native.type.nativeName,
            constants,
            namedTypes,
            fileName,
            `literal discriminant for parameter ${JSON.stringify(parameter.name)}`,
          );
        }
      }
      for (let parameterIndex = overload.parameters.length; parameterIndex < contract.parameters.length; parameterIndex += 1) {
        const parameter = contract.parameters[parameterIndex];
        if (!parameter.explicitType && parameter.name !== pairedCallback?.parameter) {
          throw new DiagnosticError(
            fileName,
            parameter.typeLocation,
            "a typed C variadic argument requires an explicit supported type such as `cstring` or `clong`",
            { code: "Z0801" },
          );
        }
      }
    }
    const nativeParameterCount = declaration.overloads[0]?.parameters.length ?? contract.parameters.length;
    for (let parameterIndex = 0; parameterIndex < nativeParameterCount; parameterIndex += 1) {
      const parameter = contract.parameters[parameterIndex];
      parameters[String(parameterIndex)] = parameterNote(parameter);
    }
    for (const callback of contract.callbacks) {
      if (callback === pairedCallback) continue;
      if (!callback.context || !callback.contextLocation) {
        throw new DiagnosticError(
          fileName,
          callback.location,
          `C callback ${JSON.stringify(callback.parameter)} requires a named native context parameter`,
          {
            code: "Z0801",
            helps: ["add `context <parameter>;`; context-free callback environments remain unsupported"],
          },
        );
      }
      const callbackIndex = contract.parameters.findIndex((parameter) => parameter.name === callback.parameter);
      if (callbackIndex < 0) {
        throw new DiagnosticError(
          fileName,
          callback.parameterLocation,
          `callback contract names unknown parameter ${JSON.stringify(callback.parameter)} on ${JSON.stringify(contract.name)}`,
          { code: "Z0801" },
        );
      }
      const contextIndex = contract.parameters.findIndex((parameter) => parameter.name === callback.context);
      if (contextIndex < 0) {
        throw new DiagnosticError(
          fileName,
          callback.contextLocation,
          `callback contract names unknown context parameter ${JSON.stringify(callback.context)} on ${JSON.stringify(contract.name)}`,
          { code: "Z0801" },
        );
      }
      if (callbackIndex === contextIndex) {
        throw new DiagnosticError(fileName, callback.location, "a callback cannot use itself as its native context parameter", { code: "Z0801" });
      }
      const parameter = contract.parameters[callbackIndex];
      if (parameter.mode !== "in" && parameter.mode !== "move") {
        throw new DiagnosticError(
          fileName,
          callback.parameterLocation,
          `callback ${JSON.stringify(callback.parameter)} must use \`in\` for call-scoped borrowing or \`move\` for escaping retention`,
          { code: "Z0801" },
        );
      }
      if (parameter.mode === "in" && (callback.release || callback.thread)) {
        throw new DiagnosticError(
          fileName,
          callback.location,
          `call-scoped callback ${JSON.stringify(callback.parameter)} cannot declare deinit or threading contracts`,
          { code: "Z0801" },
        );
      }
      if (parameter.mode === "move" && (!callback.release || !callback.thread)) {
        throw new DiagnosticError(
          fileName,
          callback.location,
          `escaping callback ${JSON.stringify(callback.parameter)} requires deinit and thread contracts`,
          {
            code: "Z0214",
            helps: [`add \`deinit <release parameter>;\` plus \`thread caller;\` or \`thread any;\` to the callback contract`],
          },
        );
      }
      const callbackParameter = inferCallbackContextPosition(
        declaration,
        callbackIndex,
        callback,
        fileName,
      );
      for (const overload of declaration.overloads) {
        const signature = overload.parameters[callbackIndex]?.type;
        validateCallbackFailure(
          callback,
          signature ? callbackReturnSpelling(signature.canonicalNativeName ?? signature.nativeName) : null,
          constants,
          namedTypes,
          fileName,
        );
      }
      const releaseIndex = callback.release
        ? contract.parameters.findIndex((candidate) => candidate.name === callback.release)
        : -1;
      if (callback.release && releaseIndex < 0) {
        throw new DiagnosticError(
          fileName,
          callback.releaseLocation!,
          `callback contract names unknown release parameter ${JSON.stringify(callback.release)} on ${JSON.stringify(contract.name)}`,
          { code: "Z0801" },
        );
      }
      if (releaseIndex === callbackIndex || releaseIndex === contextIndex) {
        throw new DiagnosticError(
          fileName,
          callback.releaseLocation!,
          "a callback release parameter must be distinct from its callback and context parameters",
          { code: "Z0801" },
        );
      }
      const releaseParameter = callback.release
        ? inferCallbackContextPosition(
          declaration,
          releaseIndex,
          {
            ...callback,
            signature: null,
            parameter: callback.release,
            location: callback.releaseLocation!,
          },
          fileName,
        )
        : null;
      const note = parameters[String(callbackIndex)] ?? {};
      parameters[String(callbackIndex)] = {
        ...note,
        callback: {
          ...note.callback,
          lifetime: parameter.mode === "move" ? "escape" : "call",
          ...(callback.thread ? { thread: callback.thread } : {}),
          cardinality: callback.cardinality,
          ...(callback.failure !== null ? { failure: callback.failure } : {}),
          context: { parameter: contextIndex, callbackParameter },
          ...(callback.release && releaseParameter !== null
            ? { release: { parameter: releaseIndex, callbackParameter: releaseParameter } }
            : {}),
        },
      };
    }
    const success = contract.statusSuccessValues.map((value, index) => {
      if (typeof value === "number") return value;
      return validateContractConstant(
        value,
        contract.statusSuccessValueLocations[index],
        declaration.overloads[0]?.returnType.nativeName ?? "",
        constants,
        namedTypes,
        fileName,
        "native success status",
      ).cName;
    });
    const note = {
      ...(contract.executorAffinity ? { executorAffinity: contract.executorAffinity } : {}),
      return: {
        nullable: contract.returnNullable,
        ...(contract.returnSemanticType === "view-cstring" ? { ownership: "borrowed" as const, semanticType: "view-cstring" as const } : {}),
        ...(contract.release ? { ownership: "owned" as const, release: contract.release } : {}),
        ...(contract.resultOwnership ? { ownership: contract.resultOwnership } : {}),
        // Z owns a shared handle either way: a borrowed one takes its own
        // reference on arrival. The native compiler checks the facts.
        ...(sharedHandleRelease(contracts.types, declaration.overloads[0]?.returnType.nativeName ?? "")
          ? { ownership: "owned" as const, release: sharedHandleRelease(contracts.types, declaration.overloads[0]?.returnType.nativeName ?? "")! }
          : {}),
        ...(contract.resultBorrowedFrom
          ? { borrowedFromParameter: contract.parameters.findIndex((parameter) => parameter.name === contract.resultBorrowedFrom) }
          : {}),
        ...(contract.thread.transfer || contract.thread.share || contract.thread.deinit
          ? { thread: contract.thread }
          : {}),
      },
      ...(contract.invalidates.length
        ? { invalidates: contract.invalidates.map((invalidation) => (
          contract.parameters.findIndex((parameter) => parameter.name === invalidation.parameter)
        )).filter((index) => index >= 0) }
        : {}),
      ...(contract.invalidates.some((invalidation) => (
        contract.parameters.every((parameter) => parameter.name !== invalidation.parameter)
      ))
        ? {
          invalidatesLifetimes: contract.invalidates
            .filter((invalidation) => contract.parameters.every((parameter) => parameter.name !== invalidation.parameter))
            .map((invalidation) => `foreign:${contracts.moduleSpecifier}:${invalidation.parameter}`),
        }
        : {}),
      ...(Object.keys(parameters).length ? { parameters } : {}),
      ...(buffers.length ? { buffers } : {}),
      ...(
        contract.returnSemanticType === "status-void"
        || contract.returnSemanticType === "connection-status"
        ? {
          status: {
            success,
            result: "void" as const,
            error: "return" as const,
          },
        }
        : {}),
    };
    if (projection) {
      const literals = Object.fromEntries(
        contract.parameters
          .slice(0, nativeParameterCount)
          .map((parameter, index) => [String(index), parameter.literal])
          .filter((entry): entry is [string, string] => entry[1] !== null),
      );
      if (Object.keys(literals).length === 0) {
        throw new DiagnosticError(
          fileName,
          contract.location,
          `typed variadic declaration for ${JSON.stringify(contract.name)} requires at least one header-constant discriminant`,
          { code: "Z0801" },
        );
      }
      const existing = functions[contract.name] ??= {};
      const projections = existing.projections ??= [];
      const key = JSON.stringify(literals);
      if (projections.some((candidate) => JSON.stringify(candidate.literals) === key)) {
        throw new DiagnosticError(
          fileName,
          contract.location,
          `duplicate typed variadic declaration for ${JSON.stringify(contract.name)} and discriminant ${Object.values(literals).join(", ")}`,
          { code: "Z0801" },
        );
      }
      projections.push({
        ...note,
        literals,
        ...(pairedCallback
          ? {
            connection: pairedOptionConnectionNote(
              contract,
              pairedCallback,
              declaration,
              callbackTypedefs.get(pairedCallback.nativeType!)!,
            ),
          }
          : {}),
        variadicParameters: contract.parameters.slice(nativeParameterCount).map((parameter) => {
          if (parameter.name === pairedCallback?.parameter) {
            const callback = callbackTypedefs.get(pairedCallback.nativeType!)!;
            const parameterNames = callback.parameterNames;
            return {
              name: parameter.name,
              type: "callback" as const,
              access: "value" as const,
              callback: {
                nativeType: callback.name,
                nativeSignature: callback.signature,
                nativeParameterNames: callback.parameterNames,
                thread: "caller" as const,
                bytes: {
                  name: pairedCallback.bytes!.name,
                  access: pairedCallback.bytes!.access,
                  bufferParameter: parameterNames.indexOf(pairedCallback.bytes!.buffer),
                  lengthParameters: pairedCallback.bytes!.factors.map((factor) => parameterNames.indexOf(factor)),
                },
                ...(pairedCallback.failure !== null ? { failure: pairedCallback.failure } : {}),
              },
            };
          }
          return {
            name: parameter.name,
            type: parameter.explicitType!,
            access: parameter.mode === "in" ? "in" as const : "value" as const,
          };
        }),
      });
    } else {
      if (functions[contract.name]) {
        throw new DiagnosticError(
          fileName,
          contract.location,
          `duplicate declaration contract for foreign function ${JSON.stringify(contract.name)}`,
          { code: "Z0801" },
        );
      }
      functions[contract.name] = note;
    }
  }
  return {
    ...(Object.keys(types).length ? { types } : {}),
    ...(Object.keys(functions).length ? { functions } : {}),
    ...(Object.keys(objcMethods).length ? { objcMethods } : {}),
  };
}

function validateFunctionBufferContracts(
  contract: ForeignFunctionContract,
  declaration: ForeignFunctionDeclaration,
  fileName: string,
): ByteBufferProjectionNote[] {
  const used = new Set<number>();
  const projections = contract.buffers.map((buffer) => {
    if (buffer.factors.length !== 1) {
      throw new DiagnosticError(
        fileName,
        buffer.location,
        "ordinary byte-buffer projection currently requires exactly one size_t length parameter",
        {
          code: "Z0801",
          notes: ["multi-factor byte counts remain available for callback projections"],
          helps: ["write `project <name>: Slice<u8> { data <buffer>; length <length>; }`"],
        },
      );
    }
    const bufferParameter = contract.parameters.findIndex((parameter) => parameter.name === buffer.buffer);
    if (bufferParameter < 0) {
      throw new DiagnosticError(
        fileName,
        buffer.bufferLocation,
        `byte projection names unknown function parameter ${JSON.stringify(buffer.buffer)}`,
        { code: "Z0801" },
      );
    }
    const lengthName = buffer.factors[0];
    const lengthParameter = contract.parameters.findIndex((parameter) => parameter.name === lengthName);
    if (lengthParameter < 0) {
      throw new DiagnosticError(
        fileName,
        buffer.factorLocations[0],
        `byte projection names unknown function parameter ${JSON.stringify(lengthName)}`,
        { code: "Z0801" },
      );
    }
    if (bufferParameter === lengthParameter || used.has(bufferParameter) || used.has(lengthParameter)) {
      throw new DiagnosticError(
        fileName,
        buffer.location,
        "ordinary byte-buffer projection parameters must be distinct and may belong to only one projection",
        { code: "Z0801" },
      );
    }
    const bufferContract = contract.parameters[bufferParameter];
    const lengthContract = contract.parameters[lengthParameter];
    if (bufferContract.mode !== buffer.access) {
      const capability = buffer.access === "inout" ? "inout" : "in";
      throw new DiagnosticError(
        fileName,
        bufferContract.location,
        `projection ${JSON.stringify(buffer.name)} requires native parameter ${JSON.stringify(buffer.buffer)} to use ${capability}`,
        { code: "Z0801", helps: [`write \`${capability} ${buffer.buffer}: _\``] },
      );
    }
    if (lengthContract.mode !== "value") {
      throw new DiagnosticError(
        fileName,
        lengthContract.location,
        `projected byte length ${JSON.stringify(lengthName)} is a derived value and cannot declare a capability`,
        { code: "Z0801", helps: [`write \`${lengthName}: _\``] },
      );
    }
    for (const overload of declaration.overloads) {
      const nativeBuffer = overload.parameters[bufferParameter];
      const nativeLength = overload.parameters[lengthParameter];
      if (!nativeBuffer || !nativeLength) {
        throw new DiagnosticError(
          fileName,
          buffer.location,
          "ordinary byte-buffer projection must name fixed native parameters",
          { code: "Z0801" },
        );
      }
      const pointerSpellings = [
        nativeBuffer.type.nativeName,
        nativeBuffer.type.canonicalNativeName,
      ].filter((value): value is string => Boolean(value));
      const compatibleBytePointer = pointerSpellings.some((spelling) => {
        const normalized = normalizeCallbackContextType(spelling);
        return buffer.access === "in"
          ? normalized === "const char *"
            || normalized === "const unsigned char *"
            || normalized === "const void *"
          : normalized === "char *"
            || normalized === "unsigned char *"
            || normalized === "void *";
      });
      if (!compatibleBytePointer) {
        const expected = buffer.access === "inout" ? "a mutable" : "a const";
        throw new DiagnosticError(
          fileName,
          buffer.bufferLocation,
          `${buffer.access === "inout" ? "inout" : "read-only"} projection requires ${expected} native byte pointer, found ${JSON.stringify(nativeBuffer.type.nativeName)}`,
          {
            code: "Z0801",
            notes: [buffer.access === "inout"
              ? "inout exposes writable Slice<u8> storage and cannot target const native bytes"
              : "a mutable native parameter could modify storage and therefore requires `project inout`"],
          },
        );
      }
      const lengthSpellings = [
        nativeLength.type.nativeName,
        nativeLength.type.canonicalNativeName,
      ].filter((value): value is string => Boolean(value));
      if (!lengthSpellings.some((spelling) => normalizeCallbackContextType(spelling) === "size_t")) {
        throw new DiagnosticError(
          fileName,
          buffer.factorLocations[0],
          `ordinary byte projection length must have native type size_t, found ${JSON.stringify(nativeLength.type.nativeName)}`,
          { code: "Z0801" },
        );
      }
    }
    used.add(bufferParameter);
    used.add(lengthParameter);
    return {
      name: buffer.name,
      access: buffer.access,
      bufferParameter,
      lengthParameters: [lengthParameter],
      elementType: "u8",
    };
  });
  for (const buffer of contract.buffers) {
    const collision = contract.parameters.findIndex((parameter, index) => (
      !used.has(index) && parameter.name === buffer.name
    ));
    if (collision >= 0) {
      throw new DiagnosticError(
        fileName,
        buffer.nameLocation,
        `projection name ${JSON.stringify(buffer.name)} collides with visible native parameter ${JSON.stringify(contract.parameters[collision].name)}`,
        {
          code: "Z0801",
          helps: ["choose a distinct Z-visible name for the projected Slice"],
        },
      );
    }
  }
  return projections;
}

function validatePairedOptionCallbackContract(
  contract: ForeignFunctionContract,
  callback: ForeignCallbackContract,
  declaration: ForeignFunctionDeclaration,
  callbackTypedefs: ReadonlyMap<string, ForeignCallbackTypedef>,
  constants: ReadonlyMap<string, ForeignConstant>,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  fileName: string,
): void {
  const parameter = contract.parameters.find((candidate) => candidate.name === callback.parameter);
  if (!parameter) {
    throw new DiagnosticError(
      fileName,
      callback.parameterLocation,
      `callback contract names unknown parameter ${JSON.stringify(callback.parameter)} on ${JSON.stringify(contract.name)}`,
      { code: "Z0801" },
    );
  }
  if (parameter.mode !== "move") {
    throw new DiagnosticError(
      fileName,
      callback.parameterLocation,
      `connection callback ${JSON.stringify(callback.parameter)} requires move ownership`,
      { code: "Z0801", helps: [`write \`move ${callback.parameter}: _\``] },
    );
  }
  if (callback.context || callback.release) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      "a paired-option connection uses `context option`, not a same-call context or deinit parameter",
      { code: "Z0801" },
    );
  }
  if (!callback.contextOption || !callback.contextOptionLocation) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `connection callback ${JSON.stringify(callback.parameter)} requires a native context option`,
      { code: "Z0801", helps: ["add `context option <HEADER_CONSTANT>;`"] },
    );
  }
  if (!callback.owner || !callback.ownerLocation) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `connection callback ${JSON.stringify(callback.parameter)} requires an owner parameter`,
      { code: "Z0801", helps: ["add `owner <parameter>;`"] },
    );
  }
  const ownerIndex = contract.parameters.findIndex((candidate) => candidate.name === callback.owner);
  const nativeParameterCount = declaration.overloads[0]?.parameters.length ?? 0;
  if (ownerIndex < 0 || ownerIndex >= nativeParameterCount) {
    throw new DiagnosticError(
      fileName,
      callback.ownerLocation,
      `connection owner ${JSON.stringify(callback.owner)} must name a fixed native parameter`,
      { code: "Z0801" },
    );
  }
  if (contract.parameters[ownerIndex].mode !== "in") {
    throw new DiagnosticError(
      fileName,
      contract.parameters[ownerIndex].location,
      `connection owner ${JSON.stringify(callback.owner)} must use in borrowing`,
      { code: "Z0801" },
    );
  }
  const nativeOwner = declaration.overloads[0]?.parameters[ownerIndex];
  if (!nativeOwner || !/\*\s*$/.test(nativeOwner.type.nativeName)) {
    throw new DiagnosticError(
      fileName,
      callback.ownerLocation,
      `connection owner ${JSON.stringify(callback.owner)} must be a native pointer`,
      { code: "Z0801" },
    );
  }
  if (callback.thread !== "caller") {
    throw new DiagnosticError(
      fileName,
      callback.threadLocation ?? callback.location,
      "the first paired-option connection tier requires `thread caller`",
      { code: "Z0801" },
    );
  }
  if (callback.cardinality !== "repeatedly") {
    throw new DiagnosticError(
      fileName,
      callback.cardinalityLocation,
      "a callback connection may receive zero or more invocations and requires `invoked repeatedly;`",
      { code: "Z0801" },
    );
  }
  if (!callback.nativeType || !callback.nativeTypeLocation) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `connection callback ${JSON.stringify(callback.parameter)} requires its native callback typedef`,
      { code: "Z0801", helps: ["add `type <header_callback_typedef>;`"] },
    );
  }
  const nativeCallback = callbackTypedefs.get(callback.nativeType);
  if (!nativeCallback) {
    throw new DiagnosticError(
      fileName,
      callback.nativeTypeLocation,
      `callback type names unknown header typedef ${JSON.stringify(callback.nativeType)}`,
      { code: "Z0801" },
    );
  }
  if (!callback.bytes) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      "the first paired-option callback tier requires a byte-slice projection",
      { code: "Z0801", helps: ["add `project <name>: Slice<u8> { data <buffer>; length <factor> * <factor>; }`"] },
    );
  }
  const parameterTypes = callbackParameterSpellings(nativeCallback.signature)!;
  const names = nativeCallback.parameterNames;
  const bufferIndex = names.indexOf(callback.bytes.buffer);
  if (bufferIndex < 0) {
    throw new DiagnosticError(
      fileName,
      callback.bytes.bufferLocation,
      `byte projection names unknown callback parameter ${JSON.stringify(callback.bytes.buffer)}`,
      { code: "Z0801", notes: [`${callback.nativeType} parameters: ${names.join(", ")}`] },
    );
  }
  const rawBuffer = normalizeCallbackContextType(parameterTypes[bufferIndex]);
  const normalizedBuffer = rawBuffer.replace(/^const /, "");
  if (normalizedBuffer !== "char *" && normalizedBuffer !== "unsigned char *" && normalizedBuffer !== "void *") {
    throw new DiagnosticError(
      fileName,
      callback.bytes.bufferLocation,
      `byte projection buffer must be a native byte pointer, found ${JSON.stringify(parameterTypes[bufferIndex])}`,
      { code: "Z0801" },
    );
  }
  if (callback.bytes.access === "inout" && rawBuffer.startsWith("const ")) {
    throw new DiagnosticError(
      fileName,
      callback.bytes.accessLocation ?? callback.bytes.location,
      `inout projection ${JSON.stringify(callback.bytes.name)} requires a mutable native byte pointer`,
      {
        code: "Z0801",
        notes: [`${callback.bytes.buffer} has native type ${parameterTypes[bufferIndex]}`],
      },
    );
  }
  const factorIndexes = callback.bytes.factors.map((factor, index) => {
    const parameterIndex = names.indexOf(factor);
    if (parameterIndex < 0) {
      throw new DiagnosticError(
        fileName,
        callback.bytes!.factorLocations[index],
        `byte projection names unknown callback parameter ${JSON.stringify(factor)}`,
        { code: "Z0801", notes: [`${callback.nativeType} parameters: ${names.join(", ")}`] },
      );
    }
    if (normalizeCallbackContextType(parameterTypes[parameterIndex]) !== "size_t") {
      throw new DiagnosticError(
        fileName,
        callback.bytes!.factorLocations[index],
        `byte projection length factor must have native type size_t, found ${JSON.stringify(parameterTypes[parameterIndex])}`,
        { code: "Z0801" },
      );
    }
    return parameterIndex;
  });
  if (new Set([bufferIndex, ...factorIndexes]).size !== factorIndexes.length + 1) {
    throw new DiagnosticError(fileName, callback.bytes.location, "byte projection parameters must be distinct", { code: "Z0801" });
  }
  const contextIndexes = parameterTypes
    .map((type, index) => normalizeCallbackContextType(type) === "void *" ? index : -1)
    .filter((index) => index >= 0 && index !== bufferIndex);
  if (contextIndexes.length !== 1) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `${callback.nativeType} must have exactly one void * context parameter outside the byte projection`,
      { code: "Z0801" },
    );
  }
  const returnType = nativeCallback.signature.slice(0, nativeCallback.signature.indexOf("(*")).trim();
  if (normalizeCallbackContextType(returnType) !== "size_t") {
    throw new DiagnosticError(
      fileName,
      callback.nativeTypeLocation,
      `byte callback must return size_t, found ${JSON.stringify(returnType)}`,
      { code: "Z0801" },
    );
  }
  validateCallbackFailure(
    callback,
    callbackReturnSpelling(nativeCallback.signature),
    constants,
    namedTypes,
    fileName,
  );
  const discriminants = contract.parameters.filter((candidate) => candidate.literal);
  if (discriminants.length !== 1) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      "a paired-option connection requires exactly one callback option discriminant",
      { code: "Z0801" },
    );
  }
  const optionIndex = contract.parameters.indexOf(discriminants[0]);
  const nativeOption = declaration.overloads[0]?.parameters[optionIndex];
  if (!nativeOption) {
    throw new DiagnosticError(fileName, discriminants[0].typeLocation, "callback option must occupy a fixed native parameter", { code: "Z0801" });
  }
  validateContractConstant(
    callback.contextOption,
    callback.contextOptionLocation,
    nativeOption.type.nativeName,
    constants,
    namedTypes,
    fileName,
    "native callback context option",
  );
  if (callback.contextOption === discriminants[0].literal) {
    throw new DiagnosticError(fileName, callback.contextOptionLocation, "callback and context options must be distinct", { code: "Z0801" });
  }
  if (
    nativeParameterCount !== 2
    || new Set([ownerIndex, optionIndex]).size !== 2
    || ![ownerIndex, optionIndex].every((index) => index >= 0 && index < nativeParameterCount)
  ) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      "the first paired-option connection tier requires exactly one native owner parameter and one native option parameter",
      { code: "Z0801" },
    );
  }
}

function pairedOptionConnectionNote(
  contract: ForeignFunctionContract,
  callback: ForeignCallbackContract,
  declaration: ForeignFunctionDeclaration,
  nativeCallback: ForeignCallbackTypedef,
): NonNullable<FunctionProjectionNote["connection"]> {
  const parameterNames = nativeCallback.parameterNames;
  const nativeParameterCount = declaration.overloads[0]?.parameters.length ?? 0;
  const callbackParameter = contract.parameters.findIndex((parameter) => parameter.name === callback.parameter);
  const ownerParameter = contract.parameters.findIndex((parameter) => parameter.name === callback.owner);
  const callbackOption = contract.parameters.find((parameter) => parameter.literal)!.literal!;
  if (callbackParameter < nativeParameterCount) throw new Error("validated callback connection must use a variadic parameter");
  if (parameterNames.indexOf(callback.bytes!.buffer) < 0) throw new Error("validated callback buffer is missing");
  return {
    ownerParameter,
    callbackParameter,
    callbackOption,
    contextOption: callback.contextOption!,
  };
}

function validateContractConstant(
  name: string,
  location: SourceLocation,
  nativeType: string,
  constants: ReadonlyMap<string, ForeignConstant>,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  fileName: string,
  role: string,
): ForeignConstant {
  const constant = constants.get(name);
  if (!constant) {
    throw new DiagnosticError(fileName, location, `${role} names unknown header constant ${JSON.stringify(name)}`, {
      code: "Z0801",
    });
  }
  const named = namedTypes.get(constant.typeName);
  const compact = nativeType.replace(/\b(?:const|volatile|enum)\b/g, "").replace(/\s+/g, "");
  const nativeNamed = [...namedTypes.values()].find((candidate) => (
    [candidate.cName, candidate.exportName, candidate.qualifiedName]
      .map((value) => value.replace(/\s+/g, ""))
      .some((spelling) => compact.includes(spelling))
  ));
  if (nativeNamed?.kind === "enum" && constant.typeName !== nativeNamed.typeName) {
    throw new DiagnosticError(
      fileName,
      location,
      `${role} ${JSON.stringify(name)} has type ${constant.typeName}, which does not match native enum ${nativeNamed.exportName}`,
      { code: "Z0801" },
    );
  }
  if (named?.kind === "enum") {
    const spellings = [named.cName, named.exportName, named.qualifiedName]
      .map((value) => value.replace(/\s+/g, ""));
    if (!spellings.some((spelling) => compact.includes(spelling))) {
      throw new DiagnosticError(
        fileName,
        location,
        `${role} ${JSON.stringify(name)} has type ${named.exportName}, which does not match native type ${JSON.stringify(nativeType)}`,
        { code: "Z0801" },
      );
    }
  }
  return constant;
}

function validateCallbackFailure(
  callback: ForeignCallbackContract,
  nativeReturnType: string | null,
  constants: ReadonlyMap<string, ForeignConstant>,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  fileName: string,
): void {
  if (callback.failure === null) return;
  if (!nativeReturnType) {
    throw new DiagnosticError(
      fileName,
      callback.failureLocation ?? callback.location,
      `cannot determine the native return type for callback ${JSON.stringify(callback.parameter)}`,
      { code: "Z0801" },
    );
  }
  const normalized = normalizeCallbackContextType(nativeReturnType);
  if (normalized === "void") {
    throw new DiagnosticError(
      fileName,
      callback.failureLocation ?? callback.location,
      `callback ${JSON.stringify(callback.parameter)} returns void and cannot narrow a thrown Z error to a native failure value`,
      {
        code: "Z0801",
        notes: ["`failure` describes the callback return type, not the enclosing foreign function return type"],
      },
    );
  }
  const integerReturn = /\b(?:char|short|int|long|size_t|ptrdiff_t|u?int(?:8|16|32|64)_t)\b/.test(normalized)
    || [...namedTypes.values()].some((candidate) => (
      candidate.kind === "enum"
      && [candidate.cName, candidate.exportName, candidate.qualifiedName]
        .some((spelling) => normalized.includes(spelling))
    ));
  if (!integerReturn) {
    throw new DiagnosticError(
      fileName,
      callback.failureValueLocation ?? callback.location,
      `callback failure values require an integer or integer-backed enum return, found ${JSON.stringify(normalized)}`,
      {
        code: "Z0801",
        notes: ["`failure` is checked against the nested callback return type, not the enclosing foreign function return type"],
      },
    );
  }
  if (typeof callback.failure === "string") {
    const constant = validateContractConstant(
      callback.failure,
      callback.failureValueLocation ?? callback.location,
      nativeReturnType,
      constants,
      namedTypes,
      fileName,
      `native failure value for callback ${JSON.stringify(callback.parameter)} returning ${JSON.stringify(normalized)}`,
    );
    const constantType = namedTypes.get(constant.typeName);
    const integerConstant = /^(?:i|u)(?:8|16|32|64)$/.test(constant.typeName)
      || constantType?.kind === "enum"
      || (constantType?.kind === "scalar" && /^(?:i|u)(?:8|16|32|64)$/.test(constantType.underlying));
    if (!integerConstant) {
      throw new DiagnosticError(
        fileName,
        callback.failureValueLocation ?? callback.location,
        `native failure value ${JSON.stringify(callback.failure)} has non-integer type ${JSON.stringify(constant.typeName)}`,
        { code: "Z0801" },
      );
    }
    return;
  }
}

function resolveObjCMethodContract(
  contract: ForeignFunctionContract,
  interfaces: ReadonlyMap<string, ForeignObjCInterface>,
  fileName: string,
): { readonly key: string; readonly method: ForeignObjCMethod } | null {
  const separator = contract.name.lastIndexOf(".");
  if (separator < 1 || separator === contract.name.length - 1) return null;
  const className = contract.name.slice(0, separator);
  const baseName = contract.name.slice(separator + 1);
  const declaration = interfaces.get(className);
  if (!declaration) return null;
  const candidates = declaration.methods.filter((method) => (
    method.baseName === baseName
    && method.parameters.length === contract.parameters.length
    && method.parameters.every((parameter, index) => (
      parameter.name === null || parameter.name === contract.parameters[index]?.name
    ))
  ));
  if (candidates.length === 0) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      `declaration does not match an Objective-C method ${JSON.stringify(contract.name)} with parameters (${contract.parameters.map((parameter) => parameter.name).join(", ")})`,
      {
        code: "Z0801",
        notes: ["the class exists, but no selector has the same base name and native parameter names"],
      },
    );
  }
  if (candidates.length > 1) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      `declaration is ambiguous across Objective-C selectors ${candidates.map((method) => JSON.stringify(method.selector)).join(", ")}`,
      { code: "Z0801" },
    );
  }
  return { key: `${className}.${candidates[0].selector}`, method: candidates[0] };
}

function objectiveCMethodApiNote(
  contract: ForeignFunctionContract,
  method: ForeignObjCMethod,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  interfaces: ReadonlyMap<string, ForeignObjCInterface>,
  fileName: string,
): {
  readonly selectorCallbacks?: NonNullable<ForeignObjCMethod["selectorCallbacks"]>;
  readonly parameters?: Readonly<Record<string, PointerNote>>;
  readonly executorAffinity?: "main";
  readonly async?: {
    readonly callbackParameter: number;
    readonly resultParameter: number | null;
    readonly errorParameter: number | null;
  };
} {
  if (
    contract.returnSemanticType !== "inferred"
    || contract.release
    || contract.thread.transfer
    || contract.thread.share
    || contract.thread.deinit
    || contract.statusSuccessValues.length > 0
    || contract.buffers.length > 0
  ) {
    throw new DiagnosticError(
      fileName,
      contract.returnLocation,
      "the first Objective-C method contract tier refines parameter borrows, block callbacks, and executor affinity only",
      { code: "Z0801" },
    );
  }
  const callbacks = new Map(contract.callbacks.map((callback) => [callback.parameter, callback]));
  const selectorCallbacks: NonNullable<ForeignObjCMethod["selectorCallbacks"]>[number][] = [];
  for (const callback of contract.callbacks) {
    const index = contract.parameters.findIndex((parameter) => parameter.name === callback.parameter);
    if (callback.target || callback.signature || method.parameters[index]?.type.kind === "selector") {
      selectorCallbacks.push(validateSelectorContract(contract, method, callback, namedTypes, interfaces, fileName));
    }
  }
  const parameters: Record<string, PointerNote> = {};
  for (let index = 0; index < contract.parameters.length; index += 1) {
    const parameter = contract.parameters[index];
    const native = method.parameters[index];
    if (native.name !== null && native.name !== parameter.name) {
      throw new DiagnosticError(
        fileName,
        parameter.location,
        `declaration parameter ${JSON.stringify(parameter.name)} does not match native parameter ${JSON.stringify(native.name)} at position ${index + 1}`,
        { code: "Z0801" },
      );
    }
    const callback = callbacks.get(parameter.name);
    if (callback && (callback.target || callback.signature || native.type.kind === "selector")) {
      continue;
    }
    if (native.type.kind !== "block") {
      if (callback) {
        throw new DiagnosticError(
          fileName,
          callback.parameterLocation,
          `callback contract parameter ${JSON.stringify(parameter.name)} is not an Objective-C block`,
          { code: "Z0801" },
        );
      }
      if (parameter.mode === "in" && native.type.kind === "object") {
        parameters[String(index)] = { access: "in" };
        continue;
      }
      if (parameter.mode !== "value") {
        throw new DiagnosticError(
          fileName,
          parameter.location,
          `Objective-C parameter ${JSON.stringify(parameter.name)} cannot use ${parameter.mode} with native type ${JSON.stringify(native.type.cName)}`,
          { code: "Z0801" },
        );
      }
      continue;
    }
    validateObjCBlockContract(parameter, native.type, callback, fileName);
    parameters[String(index)] = {
      callback: {
        lifetime: native.type.escaping ? "escape" : "call",
        ...(callback?.thread ? { thread: callback.thread } : {}),
        ...(callback ? { cardinality: callback.cardinality } : {}),
      },
    };
  }
  for (const callback of contract.callbacks) {
    if (!contract.parameters.some((parameter) => parameter.name === callback.parameter)) {
      throw new DiagnosticError(
        fileName,
        callback.parameterLocation,
        `callback contract names unknown parameter ${JSON.stringify(callback.parameter)} on ${JSON.stringify(contract.name)}`,
        { code: "Z0801" },
      );
    }
  }
  let asyncProjection: {
    readonly callbackParameter: number;
    readonly resultParameter: number | null;
    readonly errorParameter: number | null;
  } | undefined;
  if (contract.asyncCallback) {
    const callbackIndex = contract.parameters.findIndex((parameter) => parameter.name === contract.asyncCallback);
    if (callbackIndex < 0) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async contract names unknown callback parameter ${JSON.stringify(contract.asyncCallback)} on ${JSON.stringify(contract.name)}`,
        { code: "Z0801" },
      );
    }
    const parameter = contract.parameters[callbackIndex];
    const native = method.parameters[callbackIndex];
    const callback = callbacks.get(contract.asyncCallback);
    if (native.type.kind !== "block" || !callback) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async callback ${JSON.stringify(contract.asyncCallback)} must name a declared Objective-C block callback`,
        { code: "Z0801" },
      );
    }
    if (callbackIndex !== contract.parameters.length - 1) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async callback ${JSON.stringify(contract.asyncCallback)} must be the terminal native parameter in the first projection tier`,
        { code: "Z0801" },
      );
    }
    if (!native.type.escaping || parameter.mode !== "move") {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async callback ${JSON.stringify(contract.asyncCallback)} must be an escaping move block`,
        { code: "Z0801" },
      );
    }
    if (callback.thread !== "caller" && callback.thread !== "any") {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async callback ${JSON.stringify(contract.asyncCallback)} requires a caller or any thread guarantee`,
        { code: "Z0801" },
      );
    }
    if (callback.cardinality !== "once") {
      throw new DiagnosticError(
        fileName,
        callback.cardinalityLocation,
        `async callback ${JSON.stringify(contract.asyncCallback)} requires \`invoked once;\``,
        {
          code: "Z0801",
          notes: ["the exactly-once fact permits one native completion to settle one Z Task"],
        },
      );
    }
    if (!isVoidForeignType(method.returnType)) {
      throw new DiagnosticError(
        fileName,
        contract.returnLocation,
        "an async Objective-C projection currently requires the native method to return void",
        { code: "Z0801" },
      );
    }
    if (!isVoidForeignType(native.type.returnType)) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        "an async Objective-C projection currently requires its callback to return void",
        { code: "Z0801" },
      );
    }
    const expanded = contract.asyncBindings.length > 0;
    if (!expanded && native.type.parameters.length > 1) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `an async Objective-C projection currently supports zero or one callback value, found ${native.type.parameters.length}`,
        { code: "Z0801" },
      );
    }
    if (expanded && native.type.parameters.length !== contract.asyncBindings.length) {
      throw new DiagnosticError(
        fileName,
        contract.asyncCallbackLocation!,
        `async callback projection declares ${contract.asyncBindings.length} binding(s), but the native block receives ${native.type.parameters.length}`,
        { code: "Z0801" },
      );
    }
    const resultParameter = contract.asyncReturnBinding === null
      ? expanded ? null : native.type.parameters.length === 1 ? 0 : null
      : contract.asyncBindings.findIndex((binding) => binding.name === contract.asyncReturnBinding);
    if (contract.asyncReturnBinding !== null && resultParameter < 0) {
      throw new DiagnosticError(
        fileName,
        contract.asyncReturnLocation!,
        `return names unknown async callback binding ${JSON.stringify(contract.asyncReturnBinding)}`,
        { code: "Z0801" },
      );
    }
    const errorParameter = contract.asyncThrowBinding === null
      ? null
      : contract.asyncBindings.findIndex((binding) => binding.name === contract.asyncThrowBinding);
    if (contract.asyncThrowBinding !== null && errorParameter < 0) {
      throw new DiagnosticError(
        fileName,
        contract.asyncThrowLocation!,
        `throw names unknown async callback binding ${JSON.stringify(contract.asyncThrowBinding)}`,
        { code: "Z0801" },
      );
    }
    if (resultParameter !== null && resultParameter === errorParameter) {
      throw new DiagnosticError(
        fileName,
        contract.asyncThrowLocation!,
        "the same async callback binding cannot be both returned and thrown",
        { code: "Z0801" },
      );
    }
    if (errorParameter !== null) {
      const errorType = native.type.parameters[errorParameter];
      if (errorType.kind !== "object" || !errorType.nullable) {
        throw new DiagnosticError(
          fileName,
          contract.asyncThrowLocation!,
          `the first typed async projection tier requires a nullable Objective-C error reference, found ${JSON.stringify(errorType.cName)}`,
          { code: "Z0801" },
        );
      }
    }
    asyncProjection = { callbackParameter: callbackIndex, resultParameter, errorParameter };
  }
  return {
    ...(contract.executorAffinity ? { executorAffinity: contract.executorAffinity } : {}),
    ...(Object.keys(parameters).length ? { parameters } : {}),
    ...(asyncProjection ? { async: asyncProjection } : {}),
    ...(selectorCallbacks.length ? { selectorCallbacks } : {}),
  };
}

function isVoidForeignType(type: ForeignBlockType["returnType"]): boolean {
  return type.kind === "z" && type.name === "void";
}

function validateObjCBlockContract(
  parameter: ContractParameter,
  block: ForeignBlockType,
  callback: ForeignCallbackContract | undefined,
  fileName: string,
): void {
  if (!callback) {
    throw new DiagnosticError(
      fileName,
      parameter.location,
      `Objective-C block parameter ${JSON.stringify(parameter.name)} requires a callback contract`,
      {
        code: "Z0801",
        helps: [`add \`callback ${parameter.name} { thread caller; }\` or \`thread any;\``],
      },
    );
  }
  if (callback.context || callback.release) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `Objective-C block ${JSON.stringify(parameter.name)} is ARC-owned and cannot declare context or deinit parameters`,
      { code: "Z0801" },
    );
  }
  const expectedMode = block.escaping ? "move" : "in";
  if (parameter.mode !== expectedMode) {
    throw new DiagnosticError(
      fileName,
      parameter.location,
      `${block.escaping ? "escaping" : "non-escaping"} Objective-C block ${JSON.stringify(parameter.name)} requires ${expectedMode}`,
      { code: "Z0801" },
    );
  }
  if (!callback.thread) {
    throw new DiagnosticError(
      fileName,
      callback.location,
      `Objective-C block ${JSON.stringify(parameter.name)} requires an explicit thread guarantee`,
      {
        code: "Z0214",
        helps: ["add `thread caller;` or `thread any;` after verifying the native API"],
      },
    );
  }
}

function inferCallbackContextPosition(
  declaration: ForeignFunctionDeclaration,
  callbackIndex: number,
  contract: ForeignCallbackContract,
  fileName: string,
): number {
  // A header that erases the callback type (GCallback) takes the type line's
  // signature: the context is the parameter named as the context.
  const erased = declaration.overloads.every((overload) => {
    const type = overload.parameters[callbackIndex]?.type;
    const spellings = type
      ? callbackParameterSpellings(type.resolvedNativeName ?? type.canonicalNativeName ?? type.nativeName)
      : null;
    return spellings !== null && spellings.length === 0;
  });
  if (erased && contract.signature) {
    const position = contract.signature.parameters.findIndex((parameter) => parameter.name === contract.context);
    if (position < 0) {
      throw new DiagnosticError(
        fileName,
        contract.signature.location,
        `the callback type for ${JSON.stringify(contract.parameter)} must list its context ${JSON.stringify(contract.context)}`,
        { code: "Z0801" },
      );
    }
    return position;
  }
  if (erased && contract.parameter !== contract.release) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      `callback ${JSON.stringify(contract.parameter)} on ${JSON.stringify(declaration.name)} erases its signature; state it with \`type (...) => ...;\` in the callback block`,
      { code: "Z0801" },
    );
  }
  const positions = new Set<number>();
  for (const overload of declaration.overloads) {
    const type = overload.parameters[callbackIndex]?.type;
    // The resolved signature finds a context spelled through a typedef such
    // as GLib's gpointer.
    const spellings = type
      ? callbackParameterSpellings(type.resolvedNativeName ?? type.canonicalNativeName ?? type.nativeName)
      : null;
    const candidates = spellings
      ?.map((spelling, index) => normalizeCallbackContextType(spelling) === "void *" ? index : -1)
      .filter((index) => index >= 0) ?? [];
    if (candidates.length !== 1) {
      throw new DiagnosticError(
        fileName,
        contract.location,
        `callback ${JSON.stringify(contract.parameter)} on ${JSON.stringify(declaration.name)} must have exactly one native void * context parameter; found ${candidates.length}`,
        {
          code: "Z0801",
          helps: ["use a context-free callback contract or wait for explicit inner callback parameter selection"],
        },
      );
    }
    positions.add(candidates[0]);
  }
  if (positions.size !== 1) {
    throw new DiagnosticError(
      fileName,
      contract.location,
      `callback ${JSON.stringify(contract.parameter)} uses a different native context position across overloads`,
      { code: "Z0801" },
    );
  }
  return [...positions][0];
}

function parameterNote(parameter: ContractParameter): PointerNote {
  if (parameter.fixed) return { fixed: parameter.fixed };
  if (parameter.nullOnly) return { nullable: true, nullOnly: true };
  if (parameter.mode === "in") {
    return {
      ownership: "borrowed",
      access: "in",
      nullable: parameter.nullable,
      callback: { lifetime: "call" },
    };
  }
  if (parameter.mode === "move") {
    return { ownership: "consuming", nullable: parameter.nullable };
  }
  if (parameter.mode === "inout" || parameter.mode === "out") {
    return {
      access: parameter.mode,
      nullable: parameter.nullable,
      ...(parameter.release ? { ownership: "owned" as const, release: parameter.release } : {}),
    };
  }
  return { nullable: parameter.nullable };
}

function validateScalarPointerCapability(
  parameter: ContractParameter,
  nativeName: string,
  canonicalNativeName: string | undefined,
  namedTypes: ReadonlyMap<string, ForeignNamedType>,
  fileName: string,
): void {
  if (parameter.mode === "value" || parameter.mode === "move") return;
  const spelling = canonicalNativeName ?? nativeName;
  const normalized = spelling
    .replace(/\b_(?:Nullable|Nonnull|Null_unspecified)\b/g, "")
    .replace(/\s+/g, " ")
    .trim();
  const pointer = /^(.+?)\s*\*$/.exec(normalized);
  if (!pointer || pointer[1].includes("*")) return;
  const pointee = pointer[1]
    .replace(/\b(?:const|volatile|restrict|_Atomic)\b/g, "")
    .replace(/\s+/g, " ")
    .trim();
  const builtin = new Set([
    "float", "double", "signed char", "unsigned char",
    "short", "short int", "signed short", "signed short int",
    "unsigned short", "unsigned short int", "int", "signed int",
    "unsigned", "unsigned int", "long", "long int", "signed long",
    "signed long int", "unsigned long", "unsigned long int", "long long",
    "long long int", "signed long long", "signed long long int",
    "unsigned long long", "unsigned long long int", "_Bool", "bool",
  ]).has(pointee);
  const namedScalar = [...namedTypes.values()].some((type) => (
    type.kind === "scalar"
    && (type.cName === pointee || type.exportName === pointee || type.qualifiedName === pointee)
  ));
  if (!builtin && !namedScalar) return;
  const constPointee = /\bconst\b/.test(pointer[1]);
  if (parameter.mode === "in" && !constPointee) {
    throw new DiagnosticError(
      fileName,
      parameter.location,
      `in scalar parameter ${JSON.stringify(parameter.name)} requires a const native pointer, found ${JSON.stringify(nativeName)}`,
      {
        code: "Z0801",
        helps: ["use inout when native code may replace the caller's scalar value"],
      },
    );
  }
  if ((parameter.mode === "inout" || parameter.mode === "out") && constPointee) {
    throw new DiagnosticError(
      fileName,
      parameter.location,
      `${parameter.mode} scalar parameter ${JSON.stringify(parameter.name)} requires a mutable native pointer, found ${JSON.stringify(nativeName)}`,
      { code: "Z0801" },
    );
  }
}

import {
  chmodSync, closeSync, constants, copyFileSync, cpSync, lstatSync, openSync, realpathSync, renameSync, symlinkSync,
} from "node:fs";
import { dirname } from "node:path";
import {
  assert,
  basename,
  check,
  cli,
  currentBootstrap,
  delimiter,
  diagnostics,
  encodeForeignFunctionDeclarationStream,
  existsSync,
  mkdirSync,
  mkdtempSync,
  normalizeForeignContracts,
  projectRoot,
  readFileSync,
  readdirSync,
  resolve,
  resolveForeignFunctionDeclarationStreams,
  rmSync,
  semanticTokenModifiers,
  semanticTokenTypes,
  spawn,
  spawnSync,
  statSync,
  test,
  utimesSync,
  writeFileSync,
} from "./support/bootstrap.ts";
import type {
  ForeignModuleDeclarations,
  ImportDeclaration,
} from "./support/bootstrap.ts";
import { createHash } from "node:crypto";
import { exerciseGeneratedAdapterLinking } from "./support/generated-adapter-linking.ts";
import { sharedTemporaryDirectory } from "./support/temporary-directories.ts";
import { moduleImports } from "../compiler/src/foreign-declaration-stream.ts";
import { resolveForeignFunctionDeclarationStream } from "../compiler/src/foreign.ts";
import { attributeMisuse } from "./support/attribute-misuse.ts";

test("decodes versioned raw foreign function declarations in native Z", () => {
  const declarations: ForeignModuleDeclarations = {
    producer: "clang",
    functions: new Map([
      ["math.measureπ", {
        name: "measureπ",
        namespacePath: ["math"],
        qualifiedName: "math.measureπ",
        overloads: [{
          name: "measureπ",
          nativeName: "math::measure_pi",
          returnType: {
            nativeName: "long",
            canonicalNativeName: "long",
          },
          parameters: [
            {
              name: "value",
              type: { nativeName: "int", canonicalNativeName: "int" },
            },
            {
              name: null,
              type: { nativeName: "const char *" },
            },
          ],
          variadic: false,
          nativeSignature: "long (int, const char *)",
          metadata: {
            source: {
              fileName: "/native/math.hpp",
              line: 42,
              column: 7,
              length: 10,
            },
            availability: [{
              platform: "macos",
              introduced: "14.0",
              deprecated: true,
              deprecatedVersion: "15.0",
              obsoleted: null,
              unavailable: false,
              message: "prefer measure_next",
            }],
            executorAffinity: null,
          },
        }],
      }],
    ]),
    nativeTypes: new Map(),
    namedTypes: new Map([
      ["WirePoint", {
        kind: "record",
        exportName: "WirePoint",
        typeName: "WirePoint",
        cName: "WirePoint",
        canonicalNativeName: "WirePoint",
        layout: "struct",
        fields: [
          {
            name: "x",
            typeName: "int",
            metadata: {
              source: null,
              availability: [],
              executorAffinity: null,
            },
          },
          {
            name: "y",
            typeName: "int",
            metadata: {
              source: null,
              availability: [],
              executorAffinity: null,
            },
          },
        ],
        fieldProjections: [],
        nativeFields: [
          {
            name: "x",
            cName: "int",
            metadata: {
              source: null,
              availability: [],
              executorAffinity: null,
            },
          },
          {
            name: "y",
            cName: "int",
            metadata: {
              source: null,
              availability: [],
              executorAffinity: null,
            },
          },
        ],
        viewOnly: false,
        resource: null,
        namespacePath: [],
        qualifiedName: "WirePoint",
        metadata: {
          source: null,
          availability: [],
          executorAffinity: null,
        },
      }],
      ["WireFlags", {
        kind: "enum",
        exportName: "WireFlags",
        typeName: "WireFlags",
        cName: "WireFlags",
        flags: true,
        underlying: "u32",
        namespacePath: [],
        qualifiedName: "WireFlags",
        metadata: {
          source: null,
          availability: [],
          executorAffinity: null,
        },
      }],
    ]),
    constants: new Map(),
    objectTypes: new Map(),
    interfaces: new Map(),
    protocols: new Map(),
    framework: null,
    objectiveC: false,
    cPlusPlus: false,
  };
  const encoded = encodeForeignFunctionDeclarationStream(declarations, 8);
  assert.match(encoded, /^ZFDCL0000000000000013\nM/);
  assert.equal(
    encodeForeignFunctionDeclarationStream({
      ...declarations,
      namedTypes: new Map([
        ...declarations.namedTypes,
        ["unsupported", {} as never],
      ]),
      objectTypes: new Map([["unsupported", {} as never]]),
    }, 8),
    encoded,
  );

  const directory = mkdtempSync("/tmp/z-self-host-foreign-declarations-");
  const protocolPath = resolve(directory, "declarations.zfdcl");
  writeFileSync(protocolPath, encoded);
  const fixture = resolve(
    projectRoot,
    "tests/fixtures/self-host-foreign-declarations.zs",
  );
  const emission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", fixture],
    { encoding: "utf8", maxBuffer: 16 * 1024 * 1024 },
  );
  assert.equal(emission.status, 0, emission.stderr);
  assert.match(emission.stdout, /decodeRawForeignDeclarations/);
  const executable = resolve(directory, "foreign-declarations");
  const compilation = spawnSync(
    "clang",
    ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-", "-o", executable],
    { encoding: "utf8", input: emission.stdout },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  const execution = spawnSync(executable, [protocolPath], { encoding: "utf8" });
  assert.equal(execution.status, 0, execution.stderr);

  const foreignFixture = resolve(
    projectRoot,
    "tests/fixtures/foreign-functions-only.h",
  );
  const foreignImport: ImportDeclaration = {
    kind: "import",
    moduleName: "native",
    bindings: null,
    header: basename(foreignFixture),
    location: {
      fileName: fixture,
      offset: 0,
      line: 1,
      column: 1,
    },
  };
  const clangStreams = resolveForeignFunctionDeclarationStreams(
    [foreignImport],
    fixture,
    [resolve(projectRoot, "tests/fixtures")],
  );
  const clangStream = clangStreams.get("native");
  assert.ok(clangStream);
  const clangPath = resolve(directory, "clang.zfdcl");
  const adapterSource = resolve(directory, "adapter-input.zs");
  writeFileSync(
    adapterSource,
    `import native from ${JSON.stringify(foreignFixture)};\n`,
  );
  const adapter = spawnSync(
    process.execPath,
    [cli, "self-host-foreign", adapterSource, foreignFixture, clangPath],
    { encoding: "utf8" },
  );
  assert.equal(adapter.status, 0, adapter.stderr);
  assert.equal(readFileSync(clangPath, "utf8"), clangStream);
  const clangExecution = spawnSync(
    executable,
    [clangPath, "clang"],
    { encoding: "utf8" },
  );
  assert.equal(clangExecution.status, 0, clangExecution.stderr);

  const objcFixture = resolve(directory, "objc-registration-wire.h");
  writeFileSync(objcFixture, `
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Wnullability-completeness"

    @protocol ZBaseHandler
    @end

    @protocol ZRegistrationHandler <ZBaseHandler>
    - (void)registrationOwner:(id)owner didReceiveValue:(int)value;
    @end

    @interface ZRegistrationOwner
    - (void)addHandler:(id<ZRegistrationHandler>)handler name:(const char *)name;
    - (void)removeHandlerForName:(const char *)name;
    - (int)compareOwner:(ZRegistrationOwner *)other;
    + (ZRegistrationOwner *)sharedOwner;
    + (ZRegistrationOwner * _Nullable)maybeOwner;
    - (void)fetchValue:(void (^ _Nonnull)(int))completionHandler;
    - (void)fetchValueOrError:(void (^ _Nonnull)(int, id _Nullable))completionHandler;
    - (void)fetchOwner:(void (^ _Nonnull)(ZRegistrationOwner * _Nonnull))completionHandler;
    @end

    @interface ZPropertyOwner
    @property(nonatomic, readonly, getter=answer) int value;
    @property(nonatomic, weak) id<ZRegistrationHandler> handler;
    @end

    #pragma clang diagnostic pop
  `);
  const objcImport: ImportDeclaration = {
    kind: "import",
    moduleName: "native",
    bindings: null,
    header: basename(objcFixture),
    location: {
      fileName: fixture,
      offset: 0,
      line: 1,
      column: 1,
    },
  };
  const objcStream = resolveForeignFunctionDeclarationStreams(
    [objcImport],
    fixture,
    [directory],
  ).get("native");
  assert.ok(objcStream);
  assert.match(objcStream, /^ZFDCL0000000000000013\nM/);
  assert.match(objcStream, /\nQ/);
  assert.match(objcStream, /\nI/);
  assert.match(objcStream, /\nJ/);
  assert.match(objcStream, /\nK/);
  assert.match(objcStream, /\nR/);
  const objcPath = resolve(directory, "objc.zfdcl");
  writeFileSync(objcPath, objcStream);
  const objcExecution = spawnSync(
    executable,
    [objcPath, "objc"],
    { encoding: "utf8" },
  );
  assert.equal(objcExecution.status, 0, objcExecution.stderr);

  const cppFixture = resolve(projectRoot, "tests/fixtures/foreign-values.hpp");
  const cppStream = resolveForeignFunctionDeclarationStreams(
    [{ ...objcImport, header: basename(cppFixture) }],
    fixture,
    [dirname(cppFixture)],
  ).get("native");
  assert.ok(cppStream);
  assert.match(cppStream, /\nX/);
  assert.match(cppStream, /\nY/);
  const cppPath = resolve(directory, "cpp.zfdcl");
  writeFileSync(cppPath, cppStream);
  const cppExecution = spawnSync(executable, [cppPath, "cpp"], { encoding: "utf8" });
  assert.equal(cppExecution.status, 0, cppExecution.stderr);

  const contractFixture = resolve(
    projectRoot,
    "tests/fixtures/self-host-foreign-contracts.zs",
  );
  const contractEmission = spawnSync(
    process.execPath,
    [cli, "self-host-emit", contractFixture],
    // The fixture pulls in most of the frontend: its C passed 16 MiB.
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(contractEmission.status, 0, contractEmission.stderr);
  assert.match(contractEmission.stdout, /parseForeignContracts/);
  assert.match(contractEmission.stdout, /normalizeForeignContracts/);
  const contractExecutable = resolve(directory, "foreign-contracts");
  const contractCompilation = spawnSync(
    "clang",
    [
      "-x",
      "c",
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-",
      "-o",
      contractExecutable,
    ],
    { encoding: "utf8", input: contractEmission.stdout },
  );
  assert.equal(contractCompilation.status, 0, contractCompilation.stderr);
  const objcContractPath = resolve(directory, "objc-registration-wire.h.zd");
  writeFileSync(
    objcContractPath,
    [
      'declare module "objc-registration-wire.h" {',
      "  @thread(main)",
      "  export type ZPropertyOwner;",
      "  export function ZRegistrationOwner.fetchValue(move completionHandler: _): _ {",
      "    callback completionHandler {",
      "      thread any;",
      "      invoked once;",
      "    }",
      "    async completionHandler;",
      "  }",
      "  export function ZRegistrationOwner.fetchValueOrError(move completionHandler: _): _ {",
      "    callback completionHandler {",
      "      thread any;",
      "      invoked once;",
      "    }",
      "    async completionHandler(value, error) {",
      "      return value;",
      "      throw error;",
      "    }",
      "  }",
      "  export function ZRegistrationOwner.fetchOwner(move completionHandler: _): _ {",
      "    callback completionHandler {",
      "      thread any;",
      "      invoked once;",
      "    }",
      "    async completionHandler;",
      "  }",
      "}",
      "",
    ].join("\n"),
  );
  const objcSourcePath = resolve(directory, "objc-semantic-input.zs");
  writeFileSync(
    objcSourcePath,
    [
      'import native from "objc-registration-wire.h";',
      'import objc from "std/objc";',
      "",
      "class Handler implements native.ZRegistrationHandler {",
      "  function receive(in owner: native.ZRegistrationOwner, value: i32): void as \"registrationOwner:didReceiveValue:\" {",
      "    if (value == -1) owner.removeHandlerForName(\"never\");",
      "  }",
      "}",
      "",
      "@thread(main)",
      "function register(in owner: native.ZRegistrationOwner): objc.Registration {",
      "  const handler = new Handler({});",
      "  const registration = objc.register({",
      '    add: owner.addHandler(handler, "zapp"),',
      '    remove: owner.removeHandlerForName("zapp"),',
      "  });",
      "  return registration;",
      "}",
      "",
    ].join("\n"),
  );
  const objcContractExecution = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcSourcePath,
      "objc",
      resolve(directory, "objc-registration.m"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcContractExecution.status,
    0,
    objcContractExecution.stderr,
  );
  const objcRegistrationEmission = readFileSync(
    resolve(directory, "objc-registration.m"),
    "utf8",
  );
  assert.match(
    objcRegistrationEmission,
    /@interface ZObjCProtocolAdapter_Handler : NSObject <ZRegistrationHandler>/,
  );
  assert.match(
    objcRegistrationEmission,
    /_z_owner = Z_Handler_retain\(owner\)/,
  );
  assert.match(
    objcRegistrationEmission,
    /\[_z_object addHandler:_z_adapter name:argument_1\]/,
  );
  assert.match(
    objcRegistrationEmission,
    /\[_z_object removeHandlerForName:_z_stored_1\]/,
  );
  const objcRuntimeStub = resolve(directory, "objc-runtime-stub.h");
  writeFileSync(
    objcRuntimeStub,
    // Use the SDK identity: async output may also include libdispatch, whose
    // OS-object declarations import NSObject themselves.
    '#import <Foundation/NSObject.h>\n',
  );
  const objcRegistrationCompilation = spawnSync(
    "clang",
    [
      "-x",
      "objective-c",
      "-fobjc-arc",
      "-fsyntax-only",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-include",
      objcRuntimeStub,
      resolve(directory, "objc-registration.m"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcRegistrationCompilation.status,
    0,
    objcRegistrationCompilation.stderr,
  );
  const objcDirectSourcePath = resolve(directory, "objc-direct-input.zs");
  writeFileSync(
    objcDirectSourcePath,
    [
      'import native from "objc-registration-wire.h";',
      "",
      "@thread(main)",
      "function main(): i32 {",
      "  const owner = native.ZRegistrationOwner.sharedOwner();",
      '  owner.removeHandlerForName("zapp");',
      "  return 0;",
      "}",
      "",
    ].join("\n"),
  );
  const objcDirectEmissionPath = resolve(directory, "objc-direct.m");
  const objcDirectExecution = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcDirectSourcePath,
      "objc-direct",
      objcDirectEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(objcDirectExecution.status, 0, objcDirectExecution.stderr);
  const objcDirectEmission = readFileSync(objcDirectEmissionPath, "utf8");
  assert.match(
    objcDirectEmission,
    /#include "objc-registration-wire\.h"/,
  );
  assert.match(objcDirectEmission, /\[ZRegistrationOwner sharedOwner\]/);
  assert.match(
    objcDirectEmission,
    /ZRegistrationOwner \* const owner_ = \[ZRegistrationOwner sharedOwner\]/,
  );
  assert.match(
    objcDirectEmission,
    /\[owner_ removeHandlerForName: "zapp"\]/,
  );
  const objcDirectCompilation = spawnSync(
    "clang",
    [
      "-x",
      "objective-c",
      "-fobjc-arc",
      "-fsyntax-only",
      "-Wall",
      "-Wextra",
      "-Werror",
      objcDirectEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcDirectCompilation.status,
    0,
    objcDirectCompilation.stderr,
  );
  const objcNullableGuardSourcePath = resolve(
    directory,
    "objc-nullable-guard-input.zs",
  );
  writeFileSync(
    objcNullableGuardSourcePath,
    [
      'import native from "objc-registration-wire.h";',
      "",
      "@thread(main)",
      "function main(): i32 {",
      "  const first: native.ZRegistrationOwner | null = native.ZRegistrationOwner.maybeOwner();",
      "  const second: native.ZRegistrationOwner | null = native.ZRegistrationOwner.maybeOwner();",
      "  if (first == null || second == null) return 0;",
      "  return first.compareOwner(second);",
      "}",
      "",
    ].join("\n"),
  );
  const objcNullableGuardEmissionPath = resolve(
    directory,
    "objc-nullable-guard.m",
  );
  const objcNullableGuardExecution = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcNullableGuardSourcePath,
      "objc-direct",
      objcNullableGuardEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcNullableGuardExecution.status,
    0,
    objcNullableGuardExecution.stderr,
  );
  const objcNullableGuardEmission = readFileSync(
    objcNullableGuardEmissionPath,
    "utf8",
  );
  assert.match(
    objcNullableGuardEmission,
    /\[first_ compareOwner: second_\]/,
  );
  const objcNullableGuardCompilation = spawnSync(
    "clang",
    [
      "-x",
      "objective-c",
      "-fobjc-arc",
      "-fsyntax-only",
      "-Wall",
      "-Wextra",
      "-Werror",
      objcNullableGuardEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcNullableGuardCompilation.status,
    0,
    objcNullableGuardCompilation.stderr,
  );
  const objcAsyncObjectSourcePath = resolve(
    directory,
    "objc-async-object-input.zs",
  );
  writeFileSync(
    objcAsyncObjectSourcePath,
    [
      'import native from "objc-registration-wire.h";',
      'import { thread } from "std/thread";',
      "",
      "type OwnerOperation = @thread(main) async () => i32;",
      "",
      "@thread(main)",
      "async function compareOwners(): i32 {",
      "  const owner = native.ZRegistrationOwner.sharedOwner();",
      "  const received = await owner.fetchOwner();",
      "  return owner.compareOwner(received);",
      "}",
      "",
      "@thread(main)",
      "function ownerOperation(): OwnerOperation {",
      "  const operation: OwnerOperation = async () => await compareOwners();",
      "  return operation;",
      "}",
      "",
      "@thread(main)",
      "async function main(): i32 {",
      "  const operation = ownerOperation();",
      "  return await operation();",
      "}",
      "",
    ].join("\n"),
  );
  const objcAsyncObjectEmissionPath = resolve(
    directory,
    "objc-async-object.m",
  );
  const objcAsyncObjectExecution = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcAsyncObjectSourcePath,
      "objc-direct",
      objcAsyncObjectEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcAsyncObjectExecution.status,
    0,
    objcAsyncObjectExecution.stderr,
  );
  const objcAsyncObjectEmission = readFileSync(
    objcAsyncObjectEmissionPath,
    "utf8",
  );
  assert.match(
    objcAsyncObjectEmission,
    /extern void objc_storeStrong\(id __strong \*location, id value\)/,
  );
  assert.match(
    objcAsyncObjectEmission,
    /z_stage1_objc_store_strong\(destination, z_stage1_objc_take\(&frame->result\)\)/,
  );
  assert.match(
    objcAsyncObjectEmission,
    /z_stage1_objc_store_strong\(\(void \*\)&_z_stage1_frame_binding_received_, nil\)/,
  );
  assert.doesNotMatch(
    objcAsyncObjectEmission,
    /memcpy\(destination, \(const void \*\)&result, sizeof\(result\)\)/,
  );
  const objcAsyncObjectCompilation = spawnSync(
    "clang",
    [
      "-x",
      "objective-c",
      "-fobjc-arc",
      "-fsyntax-only",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-include",
      objcRuntimeStub,
      objcAsyncObjectEmissionPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcAsyncObjectCompilation.status,
    0,
    objcAsyncObjectCompilation.stderr,
  );
  const objcProtocolNegativePath = resolve(
    directory,
    "objc-protocol-negative.zs",
  );
  writeFileSync(
    objcProtocolNegativePath,
    [
      'import native from "objc-registration-wire.h";',
      'import objc from "std/objc";',
      "",
      "class Handler {",
      "}",
      "",
      "@thread(main)",
      "function register(in owner: native.ZRegistrationOwner): objc.Registration {",
      "  const handler = new Handler({});",
      "  const registration = objc.register({",
      '    add: owner.addHandler(handler, "zapp"),',
      '    remove: owner.removeHandlerForName("zapp"),',
      "  });",
      "  return registration;",
      "}",
      "",
    ].join("\n"),
  );
  const objcProtocolNegative = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcProtocolNegativePath,
      "objc-protocol-negative",
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcProtocolNegative.status,
    0,
    objcProtocolNegative.stderr,
  );
  const objcTeardownNegativePath = resolve(
    directory,
    "objc-teardown-negative.zs",
  );
  writeFileSync(
    objcTeardownNegativePath,
    [
      'import native from "objc-registration-wire.h";',
      'import objc from "std/objc";',
      "",
      "class Handler implements native.ZRegistrationHandler {",
      "}",
      "",
      "@thread(main)",
      "function register(in owner: native.ZRegistrationOwner): objc.Registration {",
      "  const handler = new Handler({});",
      "  const registration = objc.register({",
      '    add: owner.addHandler(handler, "zapp"),',
      '    remove: owner.removeHandlerForName("other"),',
      "  });",
      "  return registration;",
      "}",
      "",
    ].join("\n"),
  );
  const objcTeardownNegative = spawnSync(
    contractExecutable,
    [
      objcPath,
      objcContractPath,
      objcTeardownNegativePath,
      "objc-teardown-negative",
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    objcTeardownNegative.status,
    0,
    objcTeardownNegative.stderr,
  );
  const contractPath = resolve(
    projectRoot,
    "tests/fixtures/foreign-functions-only.h.zd",
  );
  const emittedForeignPath = resolve(directory, "foreign-application.c");
  const contractExecution = spawnSync(
    contractExecutable,
    [
      clangPath,
      contractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(contractExecution.status, 0, contractExecution.stderr);
  const emittedForeignSource = readFileSync(emittedForeignPath, "utf8");
  assert.match(
    emittedForeignSource,
    /#include "foreign-functions-only\.h"/,
  );
  assert.match(
    emittedForeignSource,
    /status = z_foreign_status\(parameter_0\);/,
  );
  assert.match(
    emittedForeignSource,
    /status == Z_FOREIGN_OK \|\| status == Z_FOREIGN_RETRY/,
  );
  assert.match(
    emittedForeignSource,
    /status = z_foreign_enum_status\(parameter_0\);/,
  );
  assert.match(
    emittedForeignSource,
    /status == Z_FOREIGN_ENUM_OK/,
  );
  assert.match(
    emittedForeignSource,
    /ZForeignStatus status = z_foreign_enum_status\(parameter_0\);/,
  );
  assert.match(
    emittedForeignSource,
    /typedef struct Z___z_Result_void_ZForeignStatus/,
  );
  assert.match(
    emittedForeignSource,
    /ZForeignStatus failure;/,
  );
  assert.match(
    emittedForeignSource,
    /z_foreign_status_code\(Z_FOREIGN_ENUM_OK\)/,
  );
  assert.match(
    emittedForeignSource,
    /z_foreign_status_code\(Z_FOREIGN_ENUM_FAILED\)/,
  );
  assert.match(
    emittedForeignSource,
    /z_foreign_text_length\(z_stage1_string_cstring\(label_\)\)/,
  );
  assert.doesNotMatch(emittedForeignSource, /native\.z_foreign_add/);
  const foreignApplication = resolve(directory, "foreign-application");
  const foreignApplicationCompilation = spawnSync(
    "clang",
    [
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-I",
      resolve(projectRoot, "tests/fixtures"),
      emittedForeignPath,
      resolve(projectRoot, "tests/fixtures/foreign-functions-only.c"),
      "-o",
      foreignApplication,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    foreignApplicationCompilation.status,
    0,
    foreignApplicationCompilation.stderr,
  );
  const foreignApplicationExecution = spawnSync(
    foreignApplication,
    [],
    { encoding: "utf8" },
  );
  assert.equal(foreignApplicationExecution.status, 42);

  const wrongForeignArityPath = resolve(directory, "wrong-foreign-arity.zs");
  writeFileSync(
    wrongForeignArityPath,
    [
      'import { z_foreign_add as add } from "foreign-functions-only.h";',
      "function main(): i32 {",
      "  return add(1);",
      "}",
      "",
    ].join("\n"),
  );
  const wrongForeignArity = spawnSync(
    contractExecutable,
    [clangPath, contractPath, wrongForeignArityPath, emittedForeignPath],
    { encoding: "utf8" },
  );
  assert.equal(wrongForeignArity.status, 3);

  const unhandledForeignStatusPath = resolve(
    directory,
    "unhandled-foreign-status.zs",
  );
  writeFileSync(
    unhandledForeignStatusPath,
    [
      'import { z_foreign_status as status } from "foreign-functions-only.h";',
      "function main(): i32 {",
      "  status(0);",
      "  return 0;",
      "}",
      "",
    ].join("\n"),
  );
  const unhandledForeignStatus = spawnSync(
    contractExecutable,
    [clangPath, contractPath, unhandledForeignStatusPath, emittedForeignPath],
    { encoding: "utf8" },
  );
  assert.equal(unhandledForeignStatus.status, 3);

  const invalidForeignEnumPath = resolve(
    directory,
    "invalid-foreign-enum.zs",
  );
  writeFileSync(
    invalidForeignEnumPath,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      "utf8",
    ).replace(
      "native.z_foreign_status_code(native.Z_FOREIGN_ENUM_OK)",
      "native.z_foreign_status_code(0)",
    ),
  );
  const invalidForeignEnum = spawnSync(
    contractExecutable,
    [clangPath, contractPath, invalidForeignEnumPath, emittedForeignPath],
    { encoding: "utf8" },
  );
  assert.equal(invalidForeignEnum.status, 3, invalidForeignEnum.stderr);

  const unsupportedContractPath = resolve(directory, "unsupported.zd");
  writeFileSync(
    unsupportedContractPath,
    readFileSync(contractPath, "utf8").replace(
      "): _;",
      "): _ { owned; }",
    ),
  );
  const unsupportedContract = spawnSync(
    contractExecutable,
    [
      clangPath,
      unsupportedContractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(unsupportedContract.status, 3);

  const incompleteStatusContractPath = resolve(
    directory,
    "incomplete-status.zd",
  );
  writeFileSync(
    incompleteStatusContractPath,
    readFileSync(contractPath, "utf8").replace(
      "    success Z_FOREIGN_OK;\n    success Z_FOREIGN_RETRY;\n",
      "",
    ),
  );
  const incompleteStatusContract = spawnSync(
    contractExecutable,
    [
      clangPath,
      incompleteStatusContractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(incompleteStatusContract.status, 3);

  const unknownStatusContractPath = resolve(directory, "unknown-status.zd");
  writeFileSync(
    unknownStatusContractPath,
    readFileSync(contractPath, "utf8").replace(
      "Z_FOREIGN_OK",
      "Z_FOREIGN_MISSING",
    ),
  );
  const unknownStatusContract = spawnSync(
    contractExecutable,
    [
      clangPath,
      unknownStatusContractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(unknownStatusContract.status, 3);

  const mismatchedStatusContractPath = resolve(
    directory,
    "mismatched-status.zd",
  );
  writeFileSync(
    mismatchedStatusContractPath,
    readFileSync(contractPath, "utf8").replace(
      "Z_FOREIGN_OK",
      "Z_FOREIGN_UNSIGNED",
    ),
  );
  const mismatchedStatusContract = spawnSync(
    contractExecutable,
    [
      clangPath,
      mismatchedStatusContractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(mismatchedStatusContract.status, 3);

  const mismatchedEnumStatusContractPath = resolve(
    directory,
    "mismatched-enum-status.zd",
  );
  writeFileSync(
    mismatchedEnumStatusContractPath,
    readFileSync(contractPath, "utf8").replace(
      "Z_FOREIGN_ENUM_OK",
      "Z_FOREIGN_OK",
    ),
  );
  const mismatchedEnumStatusContract = spawnSync(
    contractExecutable,
    [
      clangPath,
      mismatchedEnumStatusContractPath,
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      emittedForeignPath,
    ],
    { encoding: "utf8" },
  );
  assert.equal(mismatchedEnumStatusContract.status, 3);

  const geometryStream = resolveForeignFunctionDeclarationStreams(
    [{
      ...foreignImport,
      header: "geometry.h",
    }],
    fixture,
    [resolve(projectRoot, "tests/fixtures")],
  );
  const geometryDeclarations = geometryStream.get("native");
  assert.ok(geometryDeclarations);
  const geometryTypeRecords = geometryDeclarations
    .split("\n")
    .filter((record) => record.startsWith("T"));
  assert.equal(
    geometryTypeRecords.filter((record) => /ZDirection/.test(record)).length,
    1,
  );
  assert.equal(
    geometryTypeRecords.filter((record) => /ZPoint/.test(record)).length,
    1,
  );
  assert.equal(
    geometryTypeRecords.filter(
      (record) => /scalar/.test(record) && /ZIdentifier/.test(record),
    ).length,
    1,
  );
  assert.ok(
    geometryDeclarations
      .split("\n")
      .some((record) => record.startsWith("D") && /x/.test(record)),
  );

  if (process.platform === "darwin") {
    const objcBlocks = spawnSync(
      process.execPath,
      [
        cli,
        "run",
        resolve(projectRoot, "tests/fixtures/objc-block-native.zs"),
      ],
      { encoding: "utf8" },
    );
    assert.equal(objcBlocks.status, 0, objcBlocks.stderr);
  }

  const truncatedPath = resolve(directory, "truncated.zfdcl");
  writeFileSync(truncatedPath, encoded.slice(0, -2));
  const truncated = spawnSync(executable, [truncatedPath], { encoding: "utf8" });
  assert.equal(truncated.status, 3, truncated.stderr);
}, 240_000);

// The standalone native driver, built once and shared by the tests below. Each
// test asks for it, so any one of them can run alone.
let standaloneDriverBuild: ReturnType<typeof buildStandaloneDriver> | undefined;
function standaloneDriver() {
  standaloneDriverBuild ??= buildStandaloneDriver();
  return standaloneDriverBuild;
}
function buildStandaloneDriver() {
  const driverSource = resolve(projectRoot, "compiler/driver/main.zs");
  const directory = sharedTemporaryDirectory("/tmp/z-self-host-native-compiler-");
  const driver = resolve(directory, "z-native");
  // Copy the bootstrap's z when it was built from these sources: its C is
  // Stage 0's emission, so it is the driver this would build.
  const bootstrapped = currentBootstrap();
  let driverEmission: { readonly stdout: string };
  if (bootstrapped) {
    copyFileSync(bootstrapped.z, driver);
    chmodSync(driver, 0o755);
    driverEmission = { stdout: readFileSync(bootstrapped.c, "utf8") };
  } else {
    const emission = spawnSync(
      process.execPath,
      [cli, "self-host-emit", driverSource],
      { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
    );
    assert.equal(emission.status, 0, emission.stderr);
    const driverCompilation = spawnSync(
      "clang",
      ["-x", "c", "-std=c11", "-O2", "-DNDEBUG", "-Wall", "-Wextra", "-Werror", "-", "-o", driver],
      { encoding: "utf8", input: emission.stdout },
    );
    assert.equal(driverCompilation.status, 0, driverCompilation.stderr);
    driverEmission = emission;
  }
  // An installed z has its standard library beside it; std/json is source.
  cpSync(resolve(projectRoot, "stdlib"), resolve(directory, "stdlib"), { recursive: true });
  return { driverSource, driverEmission, directory, driver };
}

test("emits and compiles the standalone native driver", () => {
  const { driverEmission } = standaloneDriver();
  assert.match(driverEmission.stdout, /Z___z_Result_void_String _z_function_\d+_loadModule\(/);
  assert.match(driverEmission.stdout, /Z___z_Result_String_String _z_function_\d+_emitModulesC\(/);
  assert.match(driverEmission.stdout, /z_stage1_fs_lock\(/);
  assert.match(driverEmission.stdout, /z_stage1_fs_replace\(/);
  assert.match(driverEmission.stdout, /Z_FsLock_deinit\(&\(cacheLock_\)\)/);
  assert.match(driverEmission.stdout, /z_stage1_fs_real_path\(/);
  assert.match(driverEmission.stdout, /Z_STRING_LITERAL\("-O2"\)/);
  assert.match(driverEmission.stdout, /Z_STRING_LITERAL\("-DNDEBUG"\)/);
}, 300_000);

test("runs a library's main-thread work from its host's loop through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const fixture = resolve(projectRoot, "tests/fixtures/native-library-main-work");
  const project = resolve(directory, "library-main-work");
  mkdirSync(project);
  for (const file of ["library.zs", "z.json", "host.h", "host.h.zd", "consumer.c"]) {
    copyFileSync(resolve(fixture, file), resolve(project, file));
  }
  const build = spawnSync(driver, ["build", project], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(build.status, 0, build.stderr || String(build.error));
  const header = readFileSync(resolve(project, "build/mainwork.h"), "utf8");
  assert.match(header, /MAINWORK_RUNTIME_REQUIRES_MAIN_THREAD 1/);
  const flags = ["-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
    "-I", resolve(project, "build"), "-I", project, resolve(project, "consumer.c")];
  for (const [name, inputs] of [
    ["consumer", [resolve(project, "build/libmainwork.a")]],
    ["consumer-sanitized", ["-fsanitize=address,undefined", "-fno-sanitize-recover=all",
      resolve(project, ".z-cache/build/mainwork.c")]],
  ] as const) {
    const consumer = resolve(project, name);
    const compilation = spawnSync("clang", [...flags, ...inputs, "-o", consumer], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(compilation.status, 0, compilation.stderr);
    const run = spawnSync(consumer, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr || String(run.error));
    assert.equal(run.stdout, readFileSync(resolve(fixture, "expected.txt"), "utf8"));
  }
}, 300_000);

test("builds a library and plain fixtures through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  exerciseGeneratedAdapterLinking([driver]);
  const sharedRootProject = resolve(directory, "shared-root-project");
  mkdirSync(sharedRootProject);
  for (const file of ["library.zs", "z.json", "consumer.c"]) {
    copyFileSync(
      resolve(projectRoot, "tests/fixtures/shareable-once-library", file),
      resolve(sharedRootProject, file),
    );
  }
  const sharedRootBuild = spawnSync(driver, ["build", sharedRootProject, "--release"], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sharedRootBuild.status, 0, sharedRootBuild.stderr || String(sharedRootBuild.error));
  const sharedRootConsumer = resolve(sharedRootProject, "consumer");
  const sharedRootCompilation = spawnSync("clang", [
    "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
    "-I", resolve(sharedRootProject, "build"), resolve(sharedRootProject, "consumer.c"),
    resolve(sharedRootProject, "build/libshared_root.a"), "-o", sharedRootConsumer,
  ], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(sharedRootCompilation.status, 0, sharedRootCompilation.stderr);
  const sharedRootRun = spawnSync(sharedRootConsumer, [], {
    encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL",
  });
  assert.equal(sharedRootRun.status, 0, sharedRootRun.stderr || String(sharedRootRun.error));
  assert.equal(sharedRootRun.stdout, "released shared root\nworker-first lifecycle ok\n");

  // A shared root cannot erase an unrelated main-bound requirement in the library.
  const sharedRootEntry = resolve(sharedRootProject, "library.zs");
  writeFileSync(sharedRootEntry, readFileSync(sharedRootEntry, "utf8")
    + "\n@thread(main)\nclass MainIdentity { readonly value: i32; }\n");
  const mixedRootBuild = spawnSync(driver, ["build", sharedRootProject], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(mixedRootBuild.status, 0, mixedRootBuild.stderr || String(mixedRootBuild.error));
  const mixedRootHeader = readFileSync(resolve(sharedRootProject, "build/shared_root.h"), "utf8");
  assert.match(mixedRootHeader, /SHARED_ROOT_RUNTIME_REQUIRES_MAIN_THREAD 1/);
  assert.match(mixedRootHeader, /SHARED_ROOT_RUNTIME_REQUIRES_ENQUEUE_RELEASE 1/);
  // Flags after `--` reach the C compiler and belong to the build cache key, so a
  // flagged build neither reuses the plain artifact nor poisons the next plain one.
  const rejectedFlagBuild = spawnSync(driver, ["build", sharedRootProject, "--", "-fthis-flag-does-not-exist"], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.notEqual(rejectedFlagBuild.status, 0);
  assert.match(`${rejectedFlagBuild.stderr}${rejectedFlagBuild.stdout}`, /unknown argument/);
  const flaggedBuild = spawnSync(driver, ["build", sharedRootProject, "--", "-DZ_EXTRA_FLAG_PROBE=1"], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(flaggedBuild.status, 0, flaggedBuild.stderr || String(flaggedBuild.error));
  assert.doesNotMatch(flaggedBuild.stdout, /cache hit/);
  const plainAfterFlagged = spawnSync(driver, ["build", sharedRootProject], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(plainAfterFlagged.status, 0, plainAfterFlagged.stderr || String(plainAfterFlagged.error));
  assert.doesNotMatch(plainAfterFlagged.stdout, /cache hit/);

  const readonlyLengthFixture = resolve(projectRoot, "tests/fixtures/self-host-emit-readonly-collection-length.zs");
  for (const operation of ["check", "metadata", "run"]) {
    const result = spawnSync(driver, [operation, readonlyLengthFixture], {
      encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 0, result.stderr || String(result.error));
    if (operation === "run") {
      assert.equal(result.stdout.replace(/^compiled [^\n]*\n/, ""),
        "callback 2/1/2\nviews 2/1/2\ncopy 2; original 2\ndetached kept\ncustom ordinary field\n");
    }
  }
  const contentHashRun = spawnSync(
    driver,
    [
      "run",
      resolve(projectRoot, "tests/fixtures/self-host-content-hash.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(contentHashRun.status, 0, contentHashRun.stderr);

  // C variadic calls: promoted scalars, String and template text lent as
  // cstrings, and fixed-array length, with Stage 0's output and diagnostics.
  const variadicFixture = resolve(projectRoot, "tests/fixtures/native-variadic-calls.zs");
  const variadicExpected = "plain\n3 1.5 0.5 1\nzed|literal|tmpl3\n7 -2147483647 4 4\nloop 0;loop 1;loop 2;\n";
  const stage0Variadic = spawnSync(process.execPath, [cli, "run", variadicFixture], { encoding: "utf8" });
  assert.equal(stage0Variadic.status, 0, stage0Variadic.stderr);
  assert.equal(stage0Variadic.stdout, variadicExpected);
  const variadicProgram = resolve(directory, "variadic");
  const variadicBuild = spawnSync(driver, ["build", variadicFixture, variadicProgram], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(variadicBuild.status, 0, variadicBuild.stderr);
  // Each loop iteration's template temporary is destroyed exactly once.
  const sanitizedVariadic = resolve(directory, "variadic-sanitized");
  const sanitizedVariadicBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${variadicProgram}.c`, "-o", sanitizedVariadic,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedVariadicBuild.status, 0, sanitizedVariadicBuild.stderr);
  for (const program of [variadicProgram, sanitizedVariadic]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, variadicExpected);
  }
  const variadicRejections: [string, string][] = [
    ["stdio.printf();", 'C function "printf" expects at least 1 argument(s), found 0'],
    ['stdio.printf("%d", Point({ x: 1 }));', 'unsupported variadic argument type Point for C function "printf"'],
    ['stdio.printf("%d", inout counter);', "inout is only valid for a classified imported C record-pointer parameter"],
    ['stdio.printf("%lld", 5000000000);', "variadic integer literal 5000000000 does not fit default i32; bind it to an explicit integer type first"],
  ];
  const variadicRejection = resolve(directory, "variadic-rejection.zs");
  for (const [statement, message] of variadicRejections) {
    writeFileSync(variadicRejection, [
      'import stdio from "stdio.h";',
      "struct Point { x: i32; }",
      "function main(): i32 {",
      "  let counter: i32 = 1;",
      `  ${statement}`,
      "  return counter - 1;",
      "}",
      "",
    ].join("\n"));
    const stage0Rejection = spawnSync(process.execPath, [cli, "check", variadicRejection], { encoding: "utf8" });
    const nativeRejection = spawnSync(driver, ["check", variadicRejection], {
      encoding: "utf8",
    });
    for (const [tier, result] of [["stage0", stage0Rejection], ["native", nativeRejection]] as const) {
      assert.equal(result.status, 1, `${tier}: ${statement}`);
      assert.ok(result.stderr.includes(`5:`) && result.stderr.includes(message), `${tier}: ${result.stderr}`);
    }
  }

  // Programs the parity census found broken natively now match Stage 0:
  // destructor lifetimes, view results and captures, literal conversions,
  // exported enum aliases, imported frameworks, and objc.connect closures.
}, 300_000);

test("runs the parity fixtures identically through Stage 0 and the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const parityRuns = [
    "tests/fixtures/native-ownership-lifetimes.zs",
    "tests/fixtures/native-view-results.zs",
    "tests/fixtures/native-numeric-conversion-literals.zs",
    "tests/fixtures/native-exported-enum-alias/main.zs",
    "tests/fixtures/self-host-imported-function-value",
    "tests/fixtures/objc-class-protocol-collision.zs",
    "tests/fixtures/objc-notification-main-callback.zs",
    "tests/fixtures/objc-connection-array.zs",
    "examples/language/ownership/consuming-methods.zs",
    "examples/language/ownership/replacement.zs",
    "examples/language/ownership/optional-views.zs",
    "examples/language/ownership/parameter-views.zs",
    "examples/interop/c/native-out.zs",
    "examples/interop/c/deployment-target",
    // Native crashes the census found, now executed.
    "examples/interop/objc/target-action.zs",
    "tests/fixtures/objc-autorelease-pool.zs",
    "tests/fixtures/self-host-program-metadata-alias-constructor.zs",
    "tests/fixtures/native-imported-callable-alias/main.zs",
    // Copyable C++ values: inline storage, constructors, static and member
    // calls, with C++ copy and destruction counts matching Stage 0.
    "examples/interop/cpp/foreign-values.zs",
    "examples/interop/cpp/cpp-callables.zs",
    // Move-only C++ values: std::move at Z move points and C++ references,
    // with C++ move counts matching Stage 0.
    "examples/interop/cpp/cpp-move-only.zs",
    "examples/interop/cpp/cpp-references.zs",
    "tests/fixtures/native-cpp-option.zs",
    "examples/language/collections/map-native-values.zs",
    "examples/interop/cpp/cpp-arena.zs",
    "examples/applications/document-workspace/main.zs",
    "tests/fixtures/native-element-mutation.zs",
    "tests/fixtures/native-view-receiver.zs",
    // C++ values in general async frames: parameters, locals, results,
    // `try` propagation, borrows, and cancellation release.
    "examples/async/async-native-parameters.zs",
    "examples/async/async-native-ownership.zs",
    "examples/async/async-native-aggregate.zs",
    "examples/async/async-borrowing.zs",
    "examples/async/async-caller-cancellation.zs",
    // Synchronous generators: lazy start, `next()` steps, `for...of`,
    // completion values, thrown errors, and owner release on completion or drop.
    "examples/language/control-flow/generators.zs",
    "examples/language/control-flow/generator-return.zs",
    "examples/language/control-flow/generator-throws.zs",
    "tests/fixtures/native-generator-frames.zs",
    // Async generators: persistent stream frames stepped by `await next()`
    // and `for await`, typed errors, and owner release on finish or drop.
    "examples/language/control-flow/async-generators.zs",
    "examples/language/control-flow/async-for-await.zs",
    "examples/language/control-flow/async-for-await-errors.zs",
    "tests/fixtures/native-async-generator-frames.zs",
    // Calls to `@thread(main)` functions from `main`: direct calls, awaits,
    // and tasks run where they are, as in Stage 0.
    "examples/async/executor-placement.zs",
    "examples/async/appkit-main-result.zs",
    "tests/fixtures/native-main-placement.zs",
    // `thread.spawn` workers joined from async functions and general frames:
    // results, typed errors, and cancelling joins.
    "examples/async/thread-errors.zs",
    "examples/async/thread-spawn.zs",
    "tests/fixtures/native-frame-thread-awaits.zs",
    // Async worker bodies run as lifted general frames on the worker's
    // executor: awaits, delays, spawned children, owned captures, typed
    // errors, and prompt cancellation of a sleeping worker.
    "tests/fixtures/native-async-worker-frames.zs",
    // Outside `main`, `await` of a `@thread(main)` function hops: the call
    // runs as its own frame on the main executor and is awaited across
    // executors, with copied arguments, typed errors, and cancellation routed
    // to main.
    "examples/async/thread-affine-worker.zs",
    "tests/fixtures/native-main-hops.zs",
    // Synchronous, throwing, and main-affine looping `@thread(main)` callees
    // hop the same way, from main and a worker.
    "tests/fixtures/native-main-hop-calls.zs",
    "examples/async/thread-main-loop.zs",
    // `task` of a `@thread(main)` function spawns a hopped child that its
    // frame joins: from a synchronous worker body (lifted to a frame), an
    // async worker, an ordinary async function, and `main` itself.
    "examples/async/thread-main-placement.zs",
    "tests/fixtures/native-main-task-hops.zs",
    // A worker's placed child runs while `main` is inside the Darwin main
    // run loop: work posted to the main executor also wakes the main queue.
    "examples/async/darwin-main-run-loop.zs",
    // A hopped call's `in`, `inout`, and `move` arguments: the caller's
    // storage is lent for the call, or the value moves to it.
    "tests/fixtures/native-main-hop-capabilities.zs",
    // A synchronous worker owns its captures: copies it may assign, and
    // moved Array, String, TextBuffer, and aggregate owners released once.
    "examples/async/thread-text.zs",
    "examples/async/thread-transfer.zs",
    "tests/fixtures/native-worker-owned-captures.zs",
    // An expression-bodied worker's await is the worker's, also when the
    // spawning function suspends in a frame of its own.
    "tests/fixtures/native-worker-expression-frame.zs",
    // A placed block with no declared result takes its final `select`'s type.
    "tests/fixtures/native-main-select-results.zs",
    // `TaskScope.schedule` with a synchronous operation: one job on the
    // scope's executor, from main and from a worker thread.
    "tests/fixtures/native-task-scope-sync-jobs.zs",
    // A scheduled operation written as a block runs as a frame of its own;
    // `await scope.close()` and `await scope.cancel()` suspend the function.
    "tests/fixtures/native-async-block-operations.zs",
    // Its frame captures main-bound classes, a generic instance among them,
    // in a module whose first type is main-bound.
    "tests/fixtures/native-async-block-class-captures.zs",
    // `copy` of a generic struct instance, in a generic body and in plain code;
    // the copy owns its own storage.
    "tests/fixtures/native-generic-struct-copies.zs",
    // A foreign thread's callbacks submit synchronous and block-bodied async
    // operations to a named scope, after an explicit scope is cancelled.
    "examples/async/task-scope-native-callback.zs",
    // A block-bodied async closure is a reusable value: each call runs the
    // block as a frame, and captured state carries over to the next call.
    "tests/fixtures/native-async-block-closures.zs",
    "tests/fixtures/native-async-inout-methods.zs",
    "tests/fixtures/native-generic-inferred-types/main.zs",
    "tests/fixtures/native-generic-private-argument/main.zs",
    // A consumer's own types inside an argument of another module's generic
    // aggregate (Cell<Array<Todo>>): the declaring module lays them out too.
    "tests/fixtures/native-generic-nested-argument-modules/main.zs",
    // A consumer's own type given to another module's generic functions:
    // one builds a third module's generic aggregate around it, the other
    // takes it inside an Array. Neither module can name it.
    "tests/fixtures/native-generic-forwarded-argument-modules/main.zs",
    // A Mutex passed on by value moves to the callee, which drops it; a
    // channel sender is shared, and the channel is released with its last
    // holder.
    "tests/fixtures/native-shared-handle-release.zs",
    // A scope and its controls passed on, returned, and captured.
    "tests/fixtures/native-scope-handle-references.zs",
    // A named `async scope` owns a `TaskScope` handle: every way out of the
    // scope joins its operations, and a throw or cancellation cancels them.
    "tests/fixtures/native-async-named-scope.zs",
    // A foreign thread's callback submits to a named scope that `main` joins.
    "examples/async/foreign-thread-application-root.zs",
    // `break` and `continue` join an `async scope`'s children before leaving it.
    "tests/fixtures/native-async-scope-leave.zs",
    // A function joins each `new TaskScope()` it created before it completes.
    "tests/fixtures/native-async-owned-task-scope.zs",
    // A failed `try` cancels and joins a named scope's operations; a `return`
    // evaluates its value before the scope joins its children.
    "tests/fixtures/native-async-scope-failure.zs",
    // A class instance in an enum payload is shared with it, not moved.
    "tests/fixtures/native-enum-class-payload.zs",
    // `for` over any Slice and over a Set, and an object pattern over each
    // element or Map entry.
    "examples/language/control-flow/iteration.zs",
    "examples/language/basics/array-destructuring.zs",
    "examples/language/basics/destructuring.zs",
    "examples/language/collections/map.zs",
    "examples/language/collections/set.zs",
    // Structs, enums, Options, and collections written in templates and to
    // the console.
    "tests/fixtures/native-format-values.zs",
    "examples/language/basics/static-methods.zs",
    "examples/language/modules/main.zs",
    "examples/language/ownership/owned-enums.zs",
    // `for ... else` and `while ... else` as the value of a binding.
    "tests/fixtures/native-loop-values.zs",
    "examples/language/control-flow/loop-expressions.zs",
    // `if ... else` as the value of a binding or a return.
    "tests/fixtures/native-if-values.zs",
    "examples/language/control-flow/conditional-expressions.zs",
    // C text: `cstring` template parts, a literal where C text is expected,
    // a typed `String.from`, and a returned String lent to a C call.
    "tests/fixtures/native-cstring-text.zs",
    "examples/language/basics/strings.zs",
    // `for` over a struct that implements `Iterator<T>`, stored and temporary.
    "tests/fixtures/native-iterator-loops.zs",
    "examples/language/control-flow/custom-iterator.zs",
    // The saturating methods on every integer type at its bounds, and the
    // wrapping methods on the widths the first tier left out.
    "tests/fixtures/native-saturating-integers.zs",
    "examples/language/basics/integer-safety.zs",
    // A C scalar typedef is the number it names when an operator reads it.
    "tests/fixtures/native-scalar-typedef-operators.zs",
    "examples/interop/c/apple-groundwork.zs",
    "examples/interop/c/foreign-types.zs",
    // `copy` of a view copies what the view looks at.
    "tests/fixtures/native-copy-through-view.zs",
    "examples/language/ownership/copy-move.zs",
    // An `if` value as a match arm's value, across two modules.
    "examples/applications/project-index/smoke.zs",
    // An array lent through `inout` to a Slice parameter.
    "tests/fixtures/native-inout-slices.zs",
    "examples/language/collections/slices.zs",
    // Object patterns in match arms, borrowed and consuming, and a struct
    // payload written as a bare object literal.
    "tests/fixtures/native-match-object-patterns.zs",
    "examples/language/control-flow/enum-patterns.zs",
    // A class constructor that throws: what a failure releases, and in what
    // order; a class field stored through `try`.
    "tests/fixtures/native-throwing-constructors.zs",
    "examples/language/basics/constructors.zs",
    // A constructor body that uses collection and formatting helpers and a
    // class declared after it.
    "tests/fixtures/native-constructor-helpers.zs",
    // A `return` in a closure written in a constructor is the closure's.
    "tests/fixtures/native-constructor-closures.zs",
    // Optional chaining: members and methods of stored, borrowed, and made
    // receivers, views of stored values, chains, and calls that throw.
    "tests/fixtures/native-optional-chaining.zs",
    "examples/language/basics/optional-chaining.zs",
    // A view of a number or boolean read as its value: operators, conditions,
    // templates, typed bindings, and collection elements.
    "tests/fixtures/native-scalar-view-values.zs",
    // A `for` over a generator that yields owned values: the binding owns
    // each value for one pass, however the pass ends, unless the body moved
    // it; a generator the loop made is destroyed on an early exit.
    "tests/fixtures/native-generator-owned-values.zs",
    "tests/fixtures/iteration-arc-borrows.zs",
    // The same for a struct that implements Iterator<T>.
    "tests/fixtures/native-iterator-owned-values.zs",
    // A generator that yields inside a `for` over a collection: the loop's
    // position and binding stay in its frame between `next()` calls.
    "tests/fixtures/native-generator-collection-loops.zs",
    "examples/applications/source-inspector/generator-smoke.zs",
    // A generator that yields inside a match arm: the arm's payload stays in
    // its frame and is released once, however the arm is left.
    "tests/fixtures/native-generator-match-arms.zs",
    // `Option.some(value)` without type arguments takes its type from the
    // enum payload, Array element, or Map value it is written into.
    "tests/fixtures/native-option-storage-context.zs",
    // A `for` over a collection in an async function: an async generator
    // awaits and yields inside one, and one that does not suspend follows
    // an `await`.
    "tests/fixtures/native-async-collection-loops.zs",
    "examples/language/control-flow/async-event-stream.zs",
    // An object pattern over a generator's values, and patterns that read
    // fields named like C keywords.
    "tests/fixtures/native-generator-value-patterns.zs",
    "tests/fixtures/field-hygiene-async.zs",
    // An async function that yields to the scheduler with an owned result,
    // owned parameters, or a typed error; `let` object destructuring.
    "tests/fixtures/native-async-yield-owned-values.zs",
    "tests/fixtures/async-owned-destructure.zs",
    // A class held across a suspension, directly or in a Result, whatever
    // its fields hold: the frame keeps only the counted reference.
    "tests/fixtures/native-async-class-frame-fields.zs",
    // A value-producing `if` in an async function: awaited conditions and
    // branches, owned values, and one declared inside a loop or a branch.
    "tests/fixtures/native-async-value-if.zs",
    "examples/async/async-branch-expressions.zs",
    // An array lent as an `inout` Slice to an awaited or spawned callee.
    "tests/fixtures/native-async-lent-slices.zs",
    "examples/async/async-slices.zs",
    // C callbacks: a plain function pointer for a callback with no context
    // parameter, and a stored function value lent as a call-scoped context.
    "tests/fixtures/callbacks-inline.zs",
    "tests/fixtures/callbacks-main.zs",
    "examples/interop/c/callbacks.zs",
    // A generic class or struct built inside a generic function, method, or
    // static method: its own type parameter name, another name, nested, and
    // named only in the body (never in the signature or at the call site).
    "tests/fixtures/native-generic-aggregate-construction.zs",
    // A class local pushed into an array is shared, not moved: its binding
    // still releases it, so each object's deinit runs exactly once.
    "tests/fixtures/native-array-push-class-release.zs",
    // A function type spelled with a type parameter inside a generic function
    // or method: no module names its concrete form, the instance does.
    "tests/fixtures/native-generic-function-type-arguments.zs",
    // A OnceLifetime stored in a class and in a struct closes its cell when
    // the aggregate is destroyed.
    "tests/fixtures/once-lifetime-fields.zs",
    // Two header imports reaching one C struct, nested struct, and enum see
    // one type each.
    "tests/fixtures/foreign-shared-header-identity/main.zs",
    // An expression-bodied void closure that propagates with `try`, or that
    // a throwing closure type takes without one, succeeds with no value.
    "tests/fixtures/native-void-throwing-expression-closure.zs",
    // A generic class method calling a function value whose result is a
    // generic struct instance: the call is not a struct literal.
    "tests/fixtures/native-generic-struct-class-argument.zs",
    // A generic function, method, or static method calling a generic function
    // whose type parameter has a different name.
    "tests/fixtures/native-generic-relay-calls.zs",
    // An optional field given an Option that is already built (a parameter,
    // a local, a field, a call result) or a plain value to lift.
    "tests/fixtures/native-optional-field-option-values.zs",
    // Struct field defaults that call a static method, build a class, or
    // build another struct; in a generic struct; and in an imported struct.
    "tests/fixtures/native-field-default-calls.zs",
    "tests/fixtures/native-field-default-imports/main.zs",
    // An instance of a generic aggregate (Wire<String>) as the type argument
    // of a generic function or method in another module, json.encode included.
    "tests/fixtures/native-generic-instance-arguments/main.zs",
    // json.encode from a generic body and json.decode of a named struct; the
    // rejection loop below swaps in the types that have no derived codec.
    "tests/fixtures/native-json-derivation-targets.zs",
    // Three modules each declare a private class Node, a private generic
    // class Pair, and a private struct Point, and build them by name.
    "tests/fixtures/native-private-type-collisions/main.zs",
    // f32(x) of an f64 the narrower type holds exactly.
    "tests/fixtures/native-float-narrowing.zs",
    // An object literal as the payload of an enum another module declares.
    "tests/fixtures/native-imported-enum-payload-literals/main.zs",
    // A module's private types, also named by another module, in the bodies
    // of its generic methods, generic class, and generic function.
    "tests/fixtures/native-private-types-in-generic-bodies/main.zs",
    // Two modules export a class, a struct, a payload enum, and a generic
    // struct under the same four names; a third exports one as an enum.
    "tests/fixtures/native-exported-type-collisions/main.zs",
    // A local in one declaration named like a function, a constant, or a
    // differently typed local that a later declaration uses.
    "tests/fixtures/native-binding-names-across-declarations.zs",
    // A class holding an Option of itself, an enum payload that is the
    // class holding the enum, and a struct held by the class it holds.
    "tests/fixtures/native-class-optional-self.zs",
    // Class references stored by fixed array literals: each is retained,
    // where the array's cleanup used to release the source's own reference.
    "tests/fixtures/native-fixed-array-class-elements.zs",
    // A generic class or struct whose instance names itself in a field.
    "tests/fixtures/native-generic-self-reference/main.zs",
    // Generic instances named only by a field or payload type.
    "tests/fixtures/native-generic-declared-instances/main.zs",
    // Generic instances named only by a literal nested in a literal of an
    // imported type: named, bare, `new`, and with inferred type arguments.
    "tests/fixtures/native-generic-nested-literals/main.zs",
    // Fixed array literals filling fields of imported structs, whose types
    // reach lowering as emitted identities.
    "tests/fixtures/native-fixed-array-imported-fields/main.zs",
    // A function field called through a viewed owner: a view-returning
    // method's result, and the payload `?.` borrows.
    "tests/fixtures/native-function-field-viewed-owners.zs",
    // Generic classes and structs whose instances name each other, within
    // a module and across an import.
    "tests/fixtures/native-mutual-generic-aggregates/main.zs",
    // A function named by an identifier stored as a function value: pushed,
    // given to an Array constructor, set in a Map, or made a payload.
    "tests/fixtures/native-named-function-values/main.zs",
    // A payload-free variant of an enum named through a namespace import,
    // beside a field that shares the enum's name.
    "tests/fixtures/native-namespace-enum-variants/main.zs",
    // Types a module keeps private (a struct, an enum, a trait) reached
    // through its exported functions, with a namespace import of it too.
    "tests/fixtures/native-private-namespace-types/main.zs",
    // A generic function or method of another module asks the derived JSON
    // codecs for its own generic struct (`Wire<T>`); the inner demand was
    // spelled as if in the asking module, which may have its own `Wire`.
    "tests/fixtures/native-generic-json-across-modules/main.zs",
    "tests/fixtures/native-generic-json-across-modules/nested.zs",
    // A function demand records its arguments as the callee spells them; the
    // aggregates its body builds were spelled again as if in the caller.
    "tests/fixtures/native-generic-json-across-modules/qualified.zs",
    // A generic class instance named only in a signature, whose field has a
    // function type: the instance's layout used that type undeclared.
    "tests/fixtures/native-generic-function-fields/main.zs",
    "tests/fixtures/native-generic-function-fields/local.zs",
    // A trait requirement or constructor parameter whose function type no
    // code builds: its layout or signature named that type undeclared.
    "tests/fixtures/native-signature-function-types/main.zs",
    // An imported struct's optional field of a generic instance the caller
    // never names, left out: its none was resolved again in the caller.
    "tests/fixtures/native-imported-optional-generic-fields/main.zs",    // A generic async function that suspends in the general frame with its
    // type parameters' values: the template was refused for storage it
    // cannot have until an instance names its types.
    "tests/fixtures/native-generic-async-frames.zs",
    // `await receiver.receive()`: buffered items, draining a closed channel,
    // and receives on main that a worker's synchronous sends and close wake.
    "tests/fixtures/native-async-channel-receive.zs",
    "tests/fixtures/native-async-channel-thread-wake.zs",
    // `await sender.send(x)` and `task sender.send(x)`: backpressure, owned
    // messages, close and receiver drop returning the waiting messages,
    // cancellation, and sends a worker's blocking receives wake.
    "tests/fixtures/native-async-channel-send.zs",
    "tests/fixtures/native-async-channel-send-thread.zs",
    "examples/async/channels.zs",
    // A nullable is non-null after an `if` whose null branch returns, or
    // breaks or continues: alone, ending a block, or in both branches.
    "tests/fixtures/native-narrow-after-loop-exit.zs",
    // A conditional whose condition is a module constant, here or imported,
    // in a template part, an argument, a return, and a field: a template
    // part emitted the constant where it wanted the selected arm.
    "tests/fixtures/native-module-const-conditionals/main.zs",
  ];
  for (const entry of parityRuns) {
    const path = resolve(projectRoot, entry);
    const stage0Run = spawnSync(process.execPath, [cli, "run", path], { encoding: "utf8", timeout: 120_000 });
    assert.equal(stage0Run.status, 0, `${entry} stage0: ${stage0Run.stderr}`);
    const nativeRun = spawnSync(driver, ["run", path], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(nativeRun.status, 0, `${entry} native: ${nativeRun.stderr}`);
    assert.equal(nativeRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), stage0Run.stdout, entry);
  }
  // A null branch that only sometimes breaks leaves the binding nullable.
  const sometimesLeaves = resolve(directory, "narrow-sometimes-leaves.zs");
  const loopExitSource = readFileSync(resolve(projectRoot, "tests/fixtures/native-narrow-after-loop-exit.zs"), "utf8");
  assert.ok(loopExitSource.includes("    if (item == null) break;\n    total = total + item.length;"));
  writeFileSync(sometimesLeaves, loopExitSource.replace("if (item == null) break;", "if (item == null) { if (index > 2) break; }"));
  const stage0Sometimes = spawnSync(process.execPath, [cli, "check", sometimesLeaves], { encoding: "utf8", timeout: 60_000 });
  const nativeSometimes = spawnSync(driver, ["check", sometimesLeaves], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  for (const [tier, result] of [["stage0", stage0Sometimes], ["native", nativeSometimes]] as const) {
    assert.equal(result.status, 1, `${tier}: ${result.stderr}`);
    assert.ok(result.stderr.includes(`${sometimesLeaves}:32:21: error`), `${tier}: ${result.stderr}`);
  }
  assert.ok(nativeSometimes.stderr.includes('cannot access a member through nullable receiver "Foundation.NSString | null"'),
    nativeSometimes.stderr);
  // An expression-bodied async closure in generic code awaits a generic async
  // function at each instance's types (once an internal compiler error).
  // Stage 0 has no synchronous TaskScope owner, so this runs natively only.
  const genericClosureRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-async-closure-await.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(genericClosureRun.status, 0, genericClosureRun.stderr);
  assert.equal(genericClosureRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "number\nstring\nclass\nmethod number\nmethod class\n");
  // A throwing async function's `return await f()`, where f does not throw,
  // suspends on f and returns its value as the success: awaited directly, as
  // a stored callable, beside a branch that propagates, and as a method (once
  // C that clang rejected). Stage 0 has no synchronous TaskScope owner.
  const tailSuccessRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-tail-success.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(tailSuccessRun.status, 0, tailSuccessRun.stderr);
  assert.equal(tailSuccessRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "found 1\nnone\nmissing 0\nfound 2\nlabel 3\n");
  // An async frame awaits a function value held in a parameter or local,
  // generic or not. Stage 0 refuses named async function values here.
  const functionValueRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-frame-function-values.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(functionValueRun.status, 0, functionValueRun.stderr);
  assert.equal(functionValueRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "last 4\n12\nhi!!\n11\nok failed no input\n");
  // `Iterator<T>` as a bound: structs, classes, generic types, and generators
  // passed to one generic function, stepped by loops and by `next`.
  const iteratorBoundsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-iterator-bounds.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(iteratorBoundsRun.status, 0, iteratorBoundsRun.stderr);
  assert.equal(iteratorBoundsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "first 4 2 10 7 1\nsum 6 10 20 14 9\nspent 0 0 -1\nup to 9 6 20\njoin [again][again] [one][two]\n"
    + "count 5\ndoubled 12 12\necho 20\necho 20\n");
  // Loops step an iterator where it is stored. Stage 0 has no class that
  // holds a generator.
  const iteratorPlacesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-iterator-places.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(iteratorPlacesRun.status, 0, iteratorPlacesRun.stderr);
  assert.equal(iteratorPlacesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "this 6 left 0\ncaptured 2\ncaptured 1\nsaid 1\nsaid 2\ncount 5\nb2\nb1\nc2\nc1\nc0\n"
    + "c 1\nc 2\nd 1\nd 2\nd 3\nfirst1\nsecond0\n");
  // What a function and a closure may do with a generator they own or borrow.
  // Stage 0 cannot step a borrowed one.
  const generatorMovesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generator-moves.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(generatorMovesRun.status, 0, generatorMovesRun.stderr);
  assert.equal(generatorMovesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "temporary 1\ngiven 1\ngiven 2\nnamed 1\nrenamed 1\nrenamed 2\nheld 1\nheld 2\nreturned 1\nreturned 2\n"
    + "captured 1\ncaptured 2\ncaptured none\nborrowed 1\nborrowed 2\nborrowed 3\nno more\n");
  // What a closure that runs twice may do with a value it captured. Stage 0
  // has no closure inside an Option.
  const lentCapturesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-closure-lent-captures.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(lentCapturesRun.status, 0, lentCapturesRun.stderr);
  assert.equal(lentCapturesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "match Ada 1\ndone\n".repeat(2) + "inner Bob 2\nkept Bob 2\n".repeat(2) + "waited Cleo 3\nkept Cleo 3\n".repeat(2));
  // A generic trait instance's requirement takes a closure no code builds:
  // its layout named that function type undeclared. Stage 0 has no generic
  // trait values.
  const genericSignatureRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-signature-function-types/generic.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(genericSignatureRun.status, 0, genericSignatureRun.stderr);
  assert.equal(genericSignatureRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "count 4\n");
  // What a native async frame cannot do yet is a located error, in generic
  // code too: an async block closure in a generic function (once stopped with
  // an internal compiler error).
  const frameLimit = resolve(directory, "frame-limit.zs");
  for (const [source, message] of [
    [[
      'import { TaskScope } from "std/async";',
      'import { thread } from "std/thread";',
      "@thread(main)\nfunction c<T>(tasks: TaskScope, value: T): void {",
      "  const started = tasks.schedule(thread.main, async move (): void => {",
      "    const kept = value;",
      "  });",
      "}",
      "@thread(main)\nfunction main(): i32 { const tasks = new TaskScope(); c<i32>(tasks, 2); return 0; }",
    ], "5:47: error[Z0700]: an async block closure in generic code is not executable in the native compiler yet"],
  ] as const) {
    writeFileSync(frameLimit, `${source.join("\n")}\n`);
    const rejection = spawnSync(driver, ["run", frameLimit], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${message}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${frameLimit}:${message}`), rejection.stderr);
    assert.doesNotMatch(rejection.stderr, /internal compiler error/);
  }
  // A stored async closure whose body is `try await f()` passes on f's typed
  // error across the suspension, as a named async function does: directly,
  // with a capture, and wrapping a generic function value (once an internal
  // compiler error). Stage 0 refuses the escaping closures.
  // Each owned error payload is released once, under the sanitizers.
  const closureTryProgram = resolve(directory, "closure-try-await");
  const closureTryBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-async-closure-try-await.zs"), closureTryProgram], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(closureTryBuild.status, 0, closureTryBuild.stderr);
  const sanitizedClosureTry = resolve(directory, "closure-try-await-sanitized");
  const sanitizedClosureTryBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${closureTryProgram}.c`, "-o", sanitizedClosureTry,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedClosureTryBuild.status, 0, sanitizedClosureTryBuild.stderr);
  for (const program of [closureTryProgram, sanitizedClosureTry]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "work failed\nran 1\nlabel refused\nlabel done\nnegative -3\ndoubled 8\n");
  }
  // A `try await` inside a larger expression runs ahead of its statement and
  // propagates, in an async closure as in a named async function: a template
  // part (once an internal compiler error in the closure and Z0700 in the
  // function), an argument, an element, a field, an operand, and an attempted
  // scope's `select`. A synchronous `try` may sit anywhere in the statement
  // (once Z0700, or an internal compiler error in a closure). The statement's
  // awaits run first, in source order, then the rest left to right; a
  // synchronous function runs left to right as Stage 0 does (a nested `try`
  // once ran first). An expression-bodied closure that awaits inside its body
  // runs as `{ return <body>; }` (once an internal compiler error). One that
  // runs at once destroys the owned parameter it does not move on (it once
  // leaked it). Stage 0 refuses owned nested await results.
  const nestedTryProgram = resolve(directory, "nested-try-await");
  const nestedTryBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-async-nested-try-await.zs"), nestedTryProgram], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(nestedTryBuild.status, 0, nestedTryBuild.stderr);
  const sanitizedNestedTry = resolve(directory, "nested-try-await-sanitized");
  const sanitizedNestedTryBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${nestedTryProgram}.c`, "-o", sanitizedNestedTry,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedNestedTryBuild.status, 0, sanitizedNestedTryBuild.stderr);
  for (const program of [nestedTryProgram, sanitizedNestedTry]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "name1!", "failed", "name2?", "name3!", "failed", "name4:4 14 4 name4 9 -1 4 5", "failed",
      "released note15", "note15/5", "released note5", "failed", "name6?", "scope failed",
      "logged 1", "risky 2", "logged 3", "1 2 3", "logged 1", "risky -2", "failed",
      "traced 2", "number 3", "traced 6", "logged 1", "logged 4", "risky 5", "1 2 3 4 5 6",
      "traced 2", "number 3", "traced 6", "logged 1", "logged 4", "risky -5", "failed",
      "traced 2", "number 3", "traced 6", "logged 1", "logged 4", "risky 5", "1 2 3 4 5 6",
      "check true", "traced 7", "value 7", "check false", "failed",
      "check true", "traced 7", "value 7", "check false", "failed",
      "traced 8", "8!", "traced 9", "number 10", "value 19",
      "person 11, long enough to be on the heap!", "person 12, long enough to be on the heap?",
      "",
    ].join("\n"));
  }
  // A `try await` before a value-producing scope would run after it, and a
  // closure body the frame cannot run yet is refused as the same body is in a
  // named function, as is one in generic code, which no frame lifts: located
  // errors, never an internal compiler error.
  const nestedTryLimit = resolve(directory, "nested-try-limit.zs");
  const nestedTryHead = [
    "enum Problem { bad }",
    'async function name(): String throws Problem { return "Ada"; }',
    "async function one(): i32 { return 1; }",
    "function measure(in text: String, count: i32): String { return copy text; }",
  ];
  for (const [source, location, message] of [
    [[
      ...nestedTryHead,
      "async function greet(): String throws Problem {",
      "  return measure(try await name(), async scope { select 1; });",
      "}",
      "async function main(): i32 { const greeting = attempt await greet(); return 0; }",
    ], "6:18", "a `try await` before a value-producing async scope in the same expression is not executable in the native compiler yet; bind one of them to a const first"],
    [[
      ...nestedTryHead,
      "async function pick(flag: boolean): i32 {",
      "  return flag ? await one() : 2;",
      "}",
      "async function main(): i32 { const value = await pick(true); return 0; }",
    ], "5:7", 'suspending async function "pick" is not executable in the native compiler yet'],
    [[
      ...nestedTryHead,
      "async function run(work: async () => i32): void { const value = await work(); }",
      "async function main(): i32 {",
      "  const flag = true;",
      "  await run(async move (): i32 => {",
      "    return flag ? await one() : 2;",
      "  });",
      "  return 0;",
      "}",
    ], "8:13", "suspending async closure is not executable in the native compiler yet"],
    [[
      ...nestedTryHead,
      "async function run(work: async () => i32): void { const value = await work(); }",
      "async function twice<T>(value: T): void {",
      "  await run(async move () => (await one()) + 1);",
      "}",
      "async function main(): i32 { await twice<i32>(1); return 0; }",
    ], "7:13", "a suspending async closure in generic code is not executable in the native compiler yet"],
  ] as const) {
    writeFileSync(nestedTryLimit, `${source.join("\n")}\n`);
    const rejection = spawnSync(driver, ["run", nestedTryLimit], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, rejection.stderr);
    assert.ok(rejection.stderr.includes(`${nestedTryLimit}:${location}: error[Z0700]: ${message}`), rejection.stderr);
    assert.doesNotMatch(rejection.stderr, /internal compiler error/);
  }
  // A generic instance's Result of a stored async closure owns its payload
  // when the instance's T does: as the last await, the tail-await frame
  // guards it (once an internal compiler error for each such T), and inside
  // an `if` the general frame releases it (once leaked). Each payload is
  // released once, under the sanitizers. Stage 0 refuses the escaping
  // closures.
  const genericTailProgram = resolve(directory, "generic-tail-await-cleanup");
  const genericTailBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-generic-tail-await-cleanup/main.zs"), genericTailProgram], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(genericTailBuild.status, 0, genericTailBuild.stderr);
  const sanitizedGenericTail = resolve(directory, "generic-tail-await-cleanup-sanitized");
  const sanitizedGenericTailBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${genericTailProgram}.c`, "-o", sanitizedGenericTail,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedGenericTailBuild.status, 0, sanitizedGenericTailBuild.stderr);
  for (const program of [genericTailProgram, sanitizedGenericTail]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "value", "refused text 2", "value", "value", "released box 4", "refused box 5", "value", "value",
      "settled", "settled", "released box 9", "settled",
      "settled in if", "released box 11", "settled in if",
      "plain 13", "refused plain 14",
      "ran", "ran", "released box 16", "refused box 17",
      "ran by runner", "ran by runner", "released box 19", "",
    ].join("\n"));
  }
  // An async method of a generic class awaits another of the class's own
  // async methods, or a generic async function, at the instance's types (once
  // an internal compiler error): by `try`, `attempt`, a plain await, and
  // `task`, here and in an imported class, beside the non-generic twin.
  // Stage 0 prints the same; each String instance's values are released once
  // under the sanitizers.
  const selfAwaitSource = resolve(projectRoot, "tests/fixtures/native-generic-async-method-self-await/main.zs");
  const selfAwaitOutput = [
    "ok 3", "failed 1", "ok 3", "failed 2", "check 0 3", "ok 3", "failed 4", "ok 3", "failed -5", "look 3",
    "ok text", "failed 1", "ok text", "failed 2", "check 0 3", "ok text", "failed 4", "ok text", "failed -5",
    "look text", "ok 7", "failed 8", "ok 9", "failed 9", "",
  ].join("\n");
  const selfAwaitStage0 = spawnSync(process.execPath, [cli, "run", selfAwaitSource], { encoding: "utf8", timeout: 120_000 });
  assert.equal(selfAwaitStage0.status, 0, selfAwaitStage0.stderr);
  assert.equal(selfAwaitStage0.stdout, selfAwaitOutput);
  const selfAwaitProgram = resolve(directory, "generic-async-method-self-await");
  const selfAwaitBuild = spawnSync(driver, ["build", selfAwaitSource, selfAwaitProgram], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(selfAwaitBuild.status, 0, selfAwaitBuild.stderr);
  const sanitizedSelfAwait = resolve(directory, "generic-async-method-self-await-sanitized");
  const sanitizedSelfAwaitBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${selfAwaitProgram}.c`, "-o", sanitizedSelfAwait,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedSelfAwaitBuild.status, 0, sanitizedSelfAwaitBuild.stderr);
  for (const program of [selfAwaitProgram, sanitizedSelfAwait]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, selfAwaitOutput);
  }
  // A block-bodied async closure in a local with a written type: uses of the
  // local after the lifted closure still find its type (once an internal
  // compiler error). Stage 0's C for this shape does not compile.
  const annotatedClosureRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-annotated-async-block-closure.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(annotatedClosureRun.status, 0, annotatedClosureRun.stderr);
  assert.equal(annotatedClosureRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "kept\n");
  // A generic body moves a value whose type is built from its type parameter
  // for every type argument: an owning instance type moves, a copyable one
  // copies (each copyable specialization once refused the move). Stage 0
  // refuses the copyable ones.
  const genericMoveRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-move-copyable.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(genericMoveRun.status, 0, genericMoveRun.stderr);
  assert.equal(genericMoveRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "text 3 named 7 boxed 9 slotted\n4 maybe 5 reboxed 6 respread 8 listed\n");
  // The moved binding stays moved for every type argument, and concrete code
  // still cannot move a copyable value.
  const genericMoveRejection = resolve(directory, "generic-move-rejection.zs");
  for (const [lines, message] of [
    [["function handOver<T>(value: T): T {", "  const moved = move value;", "  const again = value;", "  return moved;", "}",
      "function main(): i32 { const count = handOver<usize>(3); return 0; }"], '3:17: error[Z0201]: use of moved value "value"'],
    [["function handOver<T>(value: T): T {", "  const moved = move value;", "  const again = value;", "  return moved;", "}",
      'function main(): i32 { const name = handOver<String>("text"); return 0; }'], '3:17: error[Z0201]: use of moved value "value"'],
    [["function maybe<T>(value: Option<T>): Option<T> {", "  const moved = move value;", "  const again = value;", "  return moved;", "}",
      "function main(): i32 { const count = maybe<usize>(Option<usize>.some(3)); return 0; }"], '3:17: error[Z0201]: use of moved value "value"'],
    [["function maybe<T>(value: Option<T>): Option<T> {", "  const moved = move value;", "  const again = value;", "  return moved;", "}",
      'function main(): i32 { const name = maybe<String>(Option<String>.some("text")); return 0; }'], '3:17: error[Z0201]: use of moved value "value"'],
    [["struct Box<T> {", "  item: T;", "}", "function reboxed<T>(value: Box<T>): Box<T> {", "  const moved = move value;", "  const again = value;",
      "  return moved;", "}", "function main(): i32 { const count = reboxed<usize>(Box<usize>({ item: 3 })); return 0; }"],
      '6:17: error[Z0201]: use of moved value "value"'],
    [["function main(): i32 {", "  const count: usize = 3;", "  const moved = move count;", "  return 0;", "}"],
      "3:17: error: type usize has no unique ownership to move"],
    [["function main(): i32 {", "  const count = Option<usize>.some(3);", "  const moved = move count;", "  return 0;", "}"],
      "3:17: error: type Option<usize> has no unique ownership to move"],
  ] as const) {
    writeFileSync(genericMoveRejection, `${lines.join("\n")}\n`);
    const rejection = spawnSync(driver, ["check", genericMoveRejection], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${message}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${genericMoveRejection}:${message}`), rejection.stderr);
  }
  // A field default is checked where it is declared, with no locals in
  // scope, as Stage 0 checks it.
  const fieldDefaultSource = readFileSync(resolve(projectRoot, "tests/fixtures/native-field-default-calls.zs"), "utf8");
  const fieldDefaultVariant = resolve(directory, "field-default-variant.zs");
  for (const [from, to, message] of [
    ["low: i32 = 1;", 'low: i32 = "one";', "20:14: error: expected i32, found String"],
    ["high: i32 = Limits.ceiling();", "high: i32 = low + 1;", "21:15: error: unknown name low"],
    ["high: i32 = Limits.ceiling();", "high: i32 = missing();", "21:15: error: unknown name missing"],
    ["count: i32 = seed() + 1;", 'count: i32 = "three";', "39:16: error: expected i32, found String"],
  ]) {
    assert.ok(fieldDefaultSource.includes(from), from);
    writeFileSync(fieldDefaultVariant, fieldDefaultSource.replace(from, to));
    const rejection = spawnSync(driver, ["check", fieldDefaultVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${to}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${fieldDefaultVariant}:${message}`), `${to}: ${rejection.stderr}`);
  }
  // A function-typed argument binds the type parameters its signature
  // mentions natively (Stage 0 refuses all three calls). One nothing binds is
  // refused at the callee; native once gave such a call no type and emitted
  // its source as written, or stopped with an internal compiler error.
  const uninferred = resolve(directory, "uninferred-type-parameter.zs");
  for (const [call, message] of [
    ["sync(\"save\", save)", ""],
    ["Holder.sync(\"save\", save)", ""],
    ["runIt(in note, save)", ""],
    ["unbound(\"save\", save)", '13:15: error: cannot infer type parameter "O" for "unbound"; specify explicit type arguments'],
  ]) {
    writeFileSync(uninferred, [
      "struct Note { title: String; }",
      "function save(in note: Note): i32 { return 7; }",
      "function sync<I, O>(name: String, handler: (in input: I) => O): String { return name; }",
      "function runIt<I, O>(in input: I, handler: (in input: I) => O): boolean { return true; }",
      "class Holder {",
      "  static function sync<I, O>(name: String, handler: (in input: I) => O): String { return name; }",
      "}",
      "function unbound<I, O>(name: String, handler: (in input: I) => i32): String { return name; }",
      "",
      "",
      "function main(): i32 {",
      "  const note = Note({ title: \"a\" });",
      `  const got = ${call};`,
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const rejection = spawnSync(driver, ["check", uninferred], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, message === "" ? 0 : 1, `${call}: ${rejection.stderr}`);
    if (message !== "") assert.ok(rejection.stderr.includes(`${uninferred}:${message}`), `${call}: ${rejection.stderr}`);
  }
  // A name that is no variant of a source enum, also through a namespace
  // import; native accepted it or stopped with an internal compiler error.
  const unknownVariant = resolve(directory, "unknown-variant.zs");
  for (const [binding, message] of [
    ["const level = Level.middle;", '6:23: error: enum "Level" has no variant "middle"'],
    ["const level: Level = Level.middle;", '6:30: error: enum "Level" has no variant "middle"'],
    ["const shared = json.JsonValue.null;", '6:33: error: enum "json.JsonValue" has no variant "null"'],
    ["const shared: json.JsonValue = json.JsonValue.null;", '6:49: error: enum "json.JsonValue" has no variant "null"'],
    ["const level = Level.middle(1);", '6:23: error: enum "Level" has no variant "middle"'],
    ["const make = (): Level => Level.middle(1);", '6:35: error: enum "Level" has no variant "middle"'],
    ["const shared = json.JsonValue.text(1);", '6:33: error: enum "json.JsonValue" has no variant "text"'],
  ]) {
    writeFileSync(unknownVariant, [
      "import json from \"std/json\";",
      "",
      "enum Level { low, high }",
      "",
      "function main(): i32 {",
      `  ${binding}`,
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const rejection = spawnSync(driver, ["check", unknownVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${binding}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${unknownVariant}:${message}`), `${binding}: ${rejection.stderr}`);
    assert.ok(!binding.includes("Level") || rejection.stderr.includes("help: it has low, high"), `${binding}: ${rejection.stderr}`);
  }
  // Async code no native frame or tier takes is refused where it is
  // written; lowering stopped with an internal compiler error.
  const unframed = resolve(directory, "unframed-async.zs");
  for (const [declaration, message] of [
    ["@thread(main)\nasync function start(in run: @thread(main) async (input: i32) => i32, input: i32): i32 {\n"
      + "  const loading = task run(input);\n  return await loading;\n}",
      '7:7: error[Z0700]: suspending async function "start" is not executable in the native compiler yet'],
  ]) {
    writeFileSync(unframed, [
      "import console from \"std/console\";",
      "import { thread } from \"std/thread\";",
      "import { TaskControl, TaskScope } from \"std/async\";",
      "import { delay } from \"std/time\";",
      "",
      declaration,
      "",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const rejection = spawnSync(driver, ["check", unframed], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${declaration}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${unframed}:${message}`), `${declaration}: ${rejection.stderr}`);
  }
  // A type with no derived JSON codec is reported at the call that asked for
  // it, as Stage 0 reports it when it emits; it was a C emission failure.
  const jsonTargetSource = readFileSync(resolve(projectRoot, "tests/fixtures/native-json-derivation-targets.zs"), "utf8");
  const jsonTargetVariant = resolve(directory, "json-target-variant.zs");
  for (const [from, to, message] of [
    ["encodeOf(themed)", "encodeOf(styled)", '29:37: error: cannot derive JSON for "Styled" because field "mode" has unsupported type "Mode"'],
    ["encodeOf(themed)", "encodeOf(held)", '29:37: error: json.encode requires an ordinary value struct, received "Held"'],
    ["encodeOf(themed)", "encodeOf(guarded)", '29:37: error: cannot derive JSON for "Guarded" because it defines deinit'],
    ["encodeOf(themed)", "encodeOf(list)", '29:37: error: json.encode requires an ordinary value struct, received "Array<Themed>"'],
    ["json.decode<Themed>", "json.decode<Styled>", '50:43: error: cannot derive JSON for "Styled" because field "mode" has unsupported type "Mode"'],
    ["json.decode<Themed>", "json.decode<String>", '50:43: error: json.decode requires an ordinary value struct, received "String"'],
  ]) {
    assert.ok(jsonTargetSource.includes(from), from);
    writeFileSync(jsonTargetVariant, jsonTargetSource.replace(from, to));
    const rejection = spawnSync(driver, ["check", jsonTargetVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${to}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${jsonTargetVariant}:${message}`), `${to}: ${rejection.stderr}`);
  }
  // A call through a namespace import names a member the module has; it
  // passed the check and failed in lowering, or was emitted as written.
  const namespaceMemberVariant = resolve(directory, "namespace-member-variant.zs");
  for (const [header, call, message] of [
    ["std/math", "const x = math.nope(2.5);", '4:18: error: math has no method "nope"'],
    ["std/fs", 'const x = fs.nope("a");', '4:16: error: fs has no method "nope"'],
    ["std/console", 'console.nope("a");', '4:11: error: console has no method "nope"'],
    ["std/json", 'const x = json.nope("a");', '4:18: error[Z0602]: module "json" has no export "nope"'],
    ["std/math", "const x = math.floor(2);", "4:24: error: math.floor requires f32 or f64, found i32"],
    ["std/math", "const x = math.toF32(2);", "4:24: error: math.toF32 requires f64, found i32"],
  ]) {
    const name = header.slice(4);
    writeFileSync(namespaceMemberVariant, `import ${name} from "${header}";\n\nfunction main(): i32 {\n  ${call}\n  return 0;\n}\n`);
    const rejection = spawnSync(driver, ["check", namespaceMemberVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${call}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${namespaceMemberVariant}:${message}`), `${call}: ${rejection.stderr}`);
  }
  // A class field other code cannot name has to be set by a constructor.
  const hiddenFieldVariant = resolve(directory, "hidden-field-variant.zs");
  for (const [visibility, column] of [["private", 11], ["internal", 12]] as const) {
    writeFileSync(hiddenFieldVariant, `class Counter {\n  ${visibility} count: i32;\n}\n\nfunction main(): i32 {\n  return 0;\n}\n`);
    const rejection = spawnSync(driver, ["check", hiddenFieldVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${visibility}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(
      `${hiddenFieldVariant}:2:${column}: error: class "Counter" needs a constructor to initialize ${visibility} field "count"`,
    ), `${visibility}: ${rejection.stderr}`);
  }
  // A method String doesn't have was emitted as written, and the ones that look
  // for a text take a String.
  const stringMethodVariant = resolve(directory, "string-method-variant.zs");
  for (const [call, message] of [
    ["text.reversed()", '3:15: error: String has no method "reversed"'],
    ["text.endsWith(1)", "3:24: error: expected String, found i32"],
    ["text.contains(1)", "3:24: error: expected String, found i32"],
  ]) {
    writeFileSync(stringMethodVariant, `function main(): i32 {\n  const text = "done";\n  return ${call} ? 0 : 1;\n}\n`);
    const stringMethodRejection = spawnSync(driver, ["check", stringMethodVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(stringMethodRejection.status, 1, `${call}: ${stringMethodRejection.stderr}`);
    assert.ok(stringMethodRejection.stderr.includes(`${stringMethodVariant}:${message}`), `${call}: ${stringMethodRejection.stderr}`);
  }
  // A TaskControl property reads as boolean, so an inferred local of one
  // lowers (it failed to find the local's type); any other is rejected.
  const controlPropertyVariant = resolve(directory, "control-property-variant.zs");
  for (const [read, message] of [
    ["const ok = control.accepted;\n  if (ok) console.log(\"accepted\");", ""],
    ["const flagged = control.isCancellationRequested;\n  if (flagged) console.log(\"flagged\");", ""],
    ["const nope = control.finished;", '8:24: error: TaskControl has no property "finished"; call requestCancel instead'],
  ]) {
    writeFileSync(controlPropertyVariant, [
      "import console from \"std/console\";",
      "import { TaskScope } from \"std/async\";",
      "import { thread } from \"std/thread\";",
      "",
      "function main(): i32 {",
      "  const tasks = new TaskScope();",
      "  const control = tasks.schedule(thread.main, (): void => console.log(\"ran\"));",
      `  ${read}`,
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const check = spawnSync(driver, ["check", controlPropertyVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, message === "" ? 0 : 1, `${read}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message === "" ? "" : `${controlPropertyVariant}:${message}`), `${read}: ${check.stderr}`);
  }
  // A struct or enum that holds itself by value has no size. `Option`, a
  // fixed array, and a generic struct's fields are inline; a class, an
  // Array, and a Map are not.
  const recursiveLayoutVariant = resolve(directory, "recursive-layout-variant.zs");
  for (const [declarations, message] of [
    ["struct Text { value: String; }\nstruct Split { sidebar: View; content: View; }\nenum View { text Text, split Split, }",
      '3:24: error: type "Split" has a recursive value layout'],
    ["struct Node { next: Option<Node>; value: i32; }", '1:15: error: type "Node" has a recursive value layout'],
    ["struct Box<T> { value: T; }\nstruct Node { box: Box<Node>; }", '2:15: error: type "Node" has a recursive value layout'],
    ["struct Grid { cells: Grid[2]; }", '1:15: error: type "Grid" has a recursive value layout'],
    ["enum Chain { link Chain, end, }", '1:14: error: type "Chain" has a recursive value layout'],
    ["class Tree { children: Array<Tree>; parent: Option<Tree>; }\nstruct Folder { name: String; items: Array<Folder>; }\nenum Json { text String, list Array<Json>, nothing, }", ""],
  ]) {
    writeFileSync(recursiveLayoutVariant, `${declarations}\nfunction main(): i32 { return 0; }\n`);
    const check = spawnSync(driver, ["check", recursiveLayoutVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, message === "" ? 0 : 1, `${declarations}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message === "" ? "" : `${recursiveLayoutVariant}:${message}`), `${declarations}: ${check.stderr}`);
  }
  // A bare `{ ... }` takes its type from a payload or an argument, not from
  // the field it initializes.
  const nestedLiteralVariant = resolve(directory, "nested-literal-variant.zs");
  for (const [statement, column] of [
    ["const direct = Column({ style: { gap: 8 } });", 34],
    ["const tree = View.column({ style: { gap: 8 } });", 37],
  ] as const) {
    writeFileSync(nestedLiteralVariant,
      `struct Style { gap: f32 = 0; }\nstruct Column { style: Style = Style(); }\nenum View { column Column, spacer, }\nfunction main(): i32 {\n  ${statement}\n  return 0;\n}\n`);
    const rejection = spawnSync(driver, ["check", nestedLiteralVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(rejection.status, 1, `${statement}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(
      `${nestedLiteralVariant}:5:${column}: error: cannot infer an object literal type here; use a named struct literal`,
    ), `${statement}: ${rejection.stderr}`);
  }
  // A borrowed method call on an unbound value that needs cleanup has no
  // owner to keep the receiver or to destroy it: it must be bound first. A
  // consumed receiver, an optional call, and a bound receiver are accepted.
  const temporaryReceiverVariant = resolve(directory, "temporary-receiver-variant.zs");
  const temporaryReceiverTypes = [
    "class Cell {",
    "  item: i32;",
    "  function get(): i32 { return this.item; }",
    "}",
    "struct Named {",
    "  name: String;",
    "  function size(): usize { return this.name.byteLength; }",
    "  function consume(move this): usize { return this.name.byteLength; }",
    "  static function make(seed: i32): Named { return Named({ name: `n${seed}` }); }",
    "}",
    "function build(seed: i32): Named { return Named({ name: `name-${seed}` }); }",
    "function maybe(seed: i32): Option<Named> { return Option.some(build(seed)); }",
    "function main(): i32 {",
  ].join("\n");
  for (const [statement, column] of [
    ["const got = new Cell({ item: 8 }).get();", 15],
    ["const got = build(12).size();", 20],
    ["const got = Named({ name: \"n\" }).size();", 20],
    ["const got = Named.make(5).size();", 25],
    ["build(1).size();", 8],
    ["const got = build(3).consume();", 0],
    ["const got = maybe(4)?.size();", 0],
    ["const named = build(2); const got = named.size();", 0],
  ] as const) {
    writeFileSync(temporaryReceiverVariant, `${temporaryReceiverTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", temporaryReceiverVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, column === 0 ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(column === 0 ? "" :
      `${temporaryReceiverVariant}:14:${column}: error: a cleanup-bearing temporary must be bound before borrowing it for a method call`,
    ), `${statement}: ${check.stderr}`);
  }
  // A function field is called through its owner, and a function value may
  // own an environment: an unbound owner has nothing to destroy it.
  const functionFieldVariant = resolve(directory, "function-field-variant.zs");
  const functionFieldTypes = [
    "function double(value: i32): i32 { return value * 2; }",
    "struct Runner {",
    "  name: String;",
    "  run: (value: i32) => i32;",
    "}",
    "struct Plain {",
    "  run: (value: i32) => i32;",
    "}",
    "class Holder {",
    "  run: (value: i32) => i32;",
    "}",
    "function build(seed: i32): Runner { return Runner({ name: `runner-${seed}`, run: double }); }",
    "function plain(): Plain { return Plain({ run: double }); }",
    "function main(): i32 {",
  ].join("\n");
  for (const [statement, column] of [
    ["const got = build(1).run(4);", 20],
    ["const got = new Holder({ run: double }).run(4);", 15],
    ["const got = plain().run(4);", 20],
    ["const got = Runner({ name: \"n\", run: double }).run(4);", 21],
    ["build(7).run(4);", 8],
    ["const runner = build(2); const got = runner.run(4);", 0],
  ] as const) {
    writeFileSync(functionFieldVariant, `${functionFieldTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", functionFieldVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, column === 0 ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(column === 0 ? "" :
      `${functionFieldVariant}:15:${column}: error: a cleanup-bearing temporary must be bound before calling one of its function fields`,
    ), `${statement}: ${check.stderr}`);
  }
  // A struct that holds a function value moves; its explicit copy shares
  // (retains) the function's environment.
  const functionOwnerVariant = resolve(directory, "function-owner-variant.zs");
  const functionOwnerTypes = [
    "function double(value: i32): i32 { return value * 2; }",
    "struct Plain {",
    "  run: (value: i32) => i32;",
    "}",
    "struct Outer {",
    "  inner: Plain;",
    "}",
    "function make(label: String): Plain {",
    "  return Plain({ run: move (value: i32): i32 => value + i32(label.byteLength) });",
    "}",
    "function main(): i32 {",
  ].join("\n");
  for (const [statement, column, message] of [
    ["const a = make(\"hello\"); const b = a; const got = a.run(2);", 53, "error[Z0201]: use of moved value \"a\""],
    ["const a = make(\"hello\"); if (a.run(0) > 0) { const b = a; } const got = a.run(2);", 75, "error[Z0202]: value \"a\" may have been moved on another control-flow path"],
    ["const a = make(\"hello\"); const b = copy a; const got = a.run(2) + b.run(2);", 0, ""],
    ["const a = Outer({ inner: make(\"hi\") }); const b = a; const got = a.inner.run(2);", 68, "error[Z0201]: use of moved value \"a\""],
    ["const a = make(\"hello\"); const b = a; const got = b.run(2);", 0, ""],
  ] as const) {
    writeFileSync(functionOwnerVariant, `${functionOwnerTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", functionOwnerVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, column === 0 ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(column === 0 ? "" :
      `${functionOwnerVariant}:12:${column}: ${message}`,
    ), `${statement}: ${check.stderr}`);
  }
  // Weak, Option, Result, and String have no call form. The call is
  // rejected where it is written, with what to write instead.
  const intrinsicCallVariant = resolve(directory, "intrinsic-call-variant.zs");
  const intrinsicCallTypes = [
    "class Parent {",
    "  name: String;",
    "}",
    "class Child {",
    "  parent: Weak<Parent>;",
    "}",
    "function main(): i32 {",
    "  const parent = new Parent({ name: \"p\" });",
  ].join("\n");
  const weakAdvice = "Weak is a type and cannot be called; write `weak value` to make a weak reference";
  for (const [statement, column, message] of [
    ["const back = Weak<Parent>(parent);", 16, weakAdvice],
    ["const back = Weak(parent);", 16, weakAdvice],
    ["const back = Weak<Parent>();", 16, weakAdvice],
    ["const child = new Child({ parent: Weak<Parent>(parent) });", 37, weakAdvice],
    ["const value = Option<i32>(1);", 17, "Option is a type and cannot be called; write `Option.some(value)` or `Option<T>.none`"],
    ["const value = Result<i32, String>(1);", 17, "Result is a type and cannot be called; `attempt` a call that can throw, or write `Result<T, E>.success(value)`"],
    ["const value = String(\"x\");", 17, "String is a type and cannot be called; write a string literal or a template"],
    ["const back = weak parent; const child = new Child({ parent: back });", 0, ""],
  ] as const) {
    writeFileSync(intrinsicCallVariant, `${intrinsicCallTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", intrinsicCallVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, column === 0 ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(column === 0 ? "" :
      `${intrinsicCallVariant}:9:${column}: error: ${message}`,
    ), `${statement}: ${check.stderr}`);
  }
  // An enum or a trait called like a struct: an object literal had no type to
  // take, which stopped the compiler.
  const typeCallVariant = resolve(directory, "type-call-variant.zs");
  for (const [expression, message] of [
    ['Icon({ name: "star" })', "Icon is an enum and cannot be called; name one of its cases, such as Icon.star"],
    ["Icon()", "Icon is an enum and cannot be called; name one of its cases, such as Icon.star"],
    ["Glyph(1)", "Icon is an enum and cannot be called; name one of its cases, such as Icon.star"],
    ["Sized({ length: 1 })", "Sized is a trait and cannot be called; construct a type that implements it"],
    ["count(Array<Sized>(Icon({ length: 1 })))", "Icon is an enum and cannot be called; name one of its cases, such as Icon.star"],
    ["count(Array<Sized>(Label({ length: 1 })))", ""],
    // A struct given a value and not its fields passed the check, and then
    // stopped the compiler.
    ["Label(1)", "Label construction requires one object literal"],
    ["Label(1, 2)", "Label construction requires one object literal"],
    // One given nothing at all was built with every field zero.
    ["Label()", 'missing field "length" when constructing Label'],
    ["count(Array<Sized>(Label((): i32 => 1)))", "name the fields, as in Label({ length: ... })"],
  ] as const) {
    writeFileSync(typeCallVariant, [
      "enum Icon { star, home }", "type Glyph = Icon;", "trait Sized { function size(): i32; }",
      "struct Label implements Sized { length: i32; function size(): i32 { return this.length; } }",
      "function count(items: Array<Sized>): i32 { return i32(items.length); }",
      `function main(): i32 {\n  const made = ${expression};\n  return 0;\n}`, "",
    ].join("\n"));
    const check = spawnSync(driver, ["check", typeCallVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, message === "" ? 0 : 1, `${expression}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message), `${expression}: ${check.stderr}`);
  }
  // append, appendRepeated, and copyWithin copy elements as a block. A
  // function value may own an environment, so an element that is one, or
  // holds one, is refused: the copy would make a second owner.
  const blockCopyVariant = resolve(directory, "block-copy-variant.zs");
  const blockCopyTypes = [
    "function one(): usize { return 1; }",
    "struct Slot {",
    "  make: () => usize;",
    "  weight: i32;",
    "}",
    "function main(): i32 {",
    "  let makers = Array<() => usize>();",
    "  let slots = Array<Slot>();",
  ].join("\n");
  for (const [statement, message] of [
    ["makers.appendRepeated(one, 3);", "Array.appendRepeated requires a cleanup-free element type, found () => usize"],
    ["const more = Array<() => usize>(); makers.append(more);", "Array.append requires a cleanup-free element type, found () => usize"],
    ["makers.copyWithin(0, 0, 0);", "Array.copyWithin requires a cleanup-free element type, found () => usize"],
    ["slots.appendRepeated(Slot({ make: one, weight: 2 }), 3);", "Array.appendRepeated requires a cleanup-free element type, found Slot"],
    ["makers.push(one); slots.push(Slot({ make: one, weight: 2 }));", ""],
  ] as const) {
    writeFileSync(blockCopyVariant, `${blockCopyTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", blockCopyVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, message === "" ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message === "" ? "" : `${blockCopyVariant}:9:`), `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message === "" ? "" : `: error: ${message}`), `${statement}: ${check.stderr}`);
  }
  // std/test: `expect` and `fail` end the test that holds them, so they are
  // valid only in a test's own body, and only as `expect(a).toEqual(b)` and
  // `fail(message)`. Every other use is refused at check, as in Stage 0.
  const testUseVariant = resolve(directory, "test-use-variant.zs");
  const outsideTest = "std/test expectations are only available inside a test declaration";
  for (const [body, position, message] of [
    ["function check(value: i32): void { expect(value).toEqual(1); }\ntest \"t\" { check(1); }", "2:57", outsideTest],
    ["function check(value: i32): void { if (value != 1) fail(\"not one\"); }\ntest \"t\" { check(1); }", "2:56", outsideTest],
    ["test \"t\" {\n  const check = (value: i32): void => { expect(value).toEqual(1); };\n  check(1);\n}", "3:62", outsideTest],
    ["struct Probe {\n  value: i32;\n  function check(): void { expect(this.value).toEqual(1); }\n}\ntest \"t\" { const probe = Probe({ value: 1 }); probe.check(); }", "4:54", outsideTest],
    ["test \"t\" {\n  expect(1).toBe(1);\n}", "3:13", "expect has no matcher \"toBe\""],
    ["test \"t\" {\n  expect(1);\n}", "3:9", "expect must be completed with a matcher"],
    ["test \"t\" {\n  expect().toEqual(1);\n}", "3:9", "expect expects 1 value, received 0"],
    ["test \"t\" {\n  expect(1, 2).toEqual(1);\n}", "3:9", "expect expects 1 value, received 2"],
    ["test \"t\" {\n  expect(1).toEqual();\n}", "3:20", "toEqual expects 1 value, received 0"],
    ["test \"t\" {\n  expect(1).toEqual(1, 2);\n}", "3:20", "toEqual expects 1 value, received 2"],
    ["test \"t\" {\n  fail();\n}", "3:7", "fail expects 1 message, received 0"],
    ["test \"t\" {\n  fail(\"a\", \"b\");\n}", "3:7", "fail expects 1 message, received 2"],
    // Neither import is a value: one bound or passed on had no type, an
    // internal compiler error in lowering.
    ["test \"t\" {\n  const e = expect;\n}", "3:13", "expect must be called and completed with a matcher"],
    ["test \"t\" {\n  const f = fail;\n}", "3:13", "fail must be called with a failure message"],
    ["function take(value: i32): void {}\ntest \"t\" {\n  take(expect);\n}", "4:8", "expect must be called and completed with a matcher"],
    ["test \"t\" {\n  const steps = [1, 2];\n  for (const step of steps) { if (step == 2) { expect(step).toEqual(2); } }\n  while (steps.length > 2) { fail(\"long\"); }\n}", "", ""],
    ["test \"t\" {\n  const reason = \"named\";\n  if (reason.byteLength > 9) fail(reason);\n  if (reason.byteLength > 8) fail(in reason);\n  if (reason.byteLength > 7) fail(`long ${reason}`);\n}", "", ""],
  ] as const) {
    writeFileSync(testUseVariant, `import { expect, fail } from "std/test";\n${body}\n`);
    const check = spawnSync(driver, ["check", testUseVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, position === "" ? 0 : 1, `${body}: ${check.stderr}`);
    assert.ok(check.stderr.includes(position === "" ? "" :
      `${testUseVariant}:${position}: error[Z0901]: ${message}`,
    ), `${body}: ${check.stderr}`);
  }
  // `fail`'s message is a String; a number used to reach clang as one.
  writeFileSync(testUseVariant, "import { fail } from \"std/test\";\ntest \"t\" {\n  fail(3);\n}\n");
  const failMessageCheck = spawnSync(driver, ["check", testUseVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(failMessageCheck.status, 1, failMessageCheck.stderr);
  assert.ok(failMessageCheck.stderr.includes(`${testUseVariant}:3:8: error: expected String, found i32`), failMessageCheck.stderr);
  // Every value type has a closed method surface. An unknown method on an
  // Option, a Result, an enum, a number, a boolean, void, a fixed array, or a
  // function value is refused at check, as on a struct, a String, and an
  // Array; it used to reach the lowering or clang untyped.
  const methodSurfaceVariant = resolve(directory, "method-surface-variant.zs");
  const methodSurfaceTypes = [
    "enum Level { low, high }",
    "function risky(value: i32): i32 throws String { if (value > 1) throw \"big\"; return value; }",
    "function main(): i32 {",
  ].join("\n");
  for (const [statement, column, message] of [
    ["const got = Option.some(1).expect(\"x\");", 30, "type Option<i32> has no method expect"],
    ["const maybe = Option.some(\"s\"); maybe.nope();", 41, "type Option<String> has no method nope"],
    ["const result = attempt risky(1); const got = result.nope();", 55, "type Result<i32, String> has no method nope"],
    ["const level = Level.high; const got = level.nope();", 47, "type Level has no method nope"],
    ["const count: i32 = 3; const got = count.nope();", 43, "type i32 has no method nope"],
    ["const flag = true; flag.nope();", 27, "type boolean has no method nope"],
    ["const pair: i32[2] = [1, 2]; const got = pair.nope();", 49, "type i32[2] has no method nope"],
    ["const twice = (value: i32): i32 => value * 2; twice.nope();", 55, "type (value: i32) => i32 has no method nope"],
    // `expect(1).toEqual(1).toEqual(1)` passed check this way.
    ["const noop = (): void => {}; noop().nope();", 39, "type void has no method nope"],
    ["const level = Level.high; if (level == Level.low) return 1;", 0, ""],
  ] as const) {
    writeFileSync(methodSurfaceVariant, `${methodSurfaceTypes}\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", methodSurfaceVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, column === 0 ? 0 : 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(column === 0 ? "" :
      `${methodSurfaceVariant}:4:${column}: error: ${message}`,
    ), `${statement}: ${check.stderr}`);
  }
  // The same call on a computed value that owns nothing holds the receiver
  // for the statement. Stage 0 emits `&(call())`, which C rejects, so the
  // native output is recorded.
  const computedReceiversRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-computed-receivers.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(computedReceiversRun.status, 0, computedReceiversRun.stderr);
  assert.equal(computedReceiversRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "made 1", "3 20 2 3", "skipped 8", "made 9", "ran 9", "made 0", "made 1", "made 2",
    "made 11", "made 12", "made 13", "made 5", "2 698 11 6", "made 20", "14 10 5 -1 41", "",
  ].join("\n"));
  // f32(x) stops the program when f32 cannot hold the f64 exactly.
  const narrowingSource = readFileSync(resolve(projectRoot, "tests/fixtures/native-float-narrowing.zs"), "utf8");
  assert.ok(narrowingSource.includes("const half: f64 = 1.5;"));
  const narrowingVariant = resolve(directory, "float-narrowing-variant.zs");
  writeFileSync(narrowingVariant, narrowingSource.replace("const half: f64 = 1.5;", "const half: f64 = 0.1;"));
  const narrowingRun = spawnSync(driver, ["run", narrowingVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(narrowingRun.status, 134, narrowingRun.stderr);
  assert.equal(narrowingRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "");
}, 600_000);

test("reports each error a check finds natively", () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "several-errors"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "several-errors"), { recursive: true });
  const project = realpathSync(resolve(directory, "several-errors"));
  const check = (file: string) => spawnSync(driver, ["check", resolve(project, file)], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  // Every `path:line:column: error` line, the path relative to the project.
  const errorsOf = (stderr: string) => stderr.split("\n")
    .filter((line) => line.startsWith(project) && / error(\[|:)/.test(line))
    .map((line) => line.slice(project.length + 1));
  const programs: Record<string, { source: string[]; expected: string[] }> = {
    // One per statement, in functions and methods. `total` has no known type,
    // so what uses it is quiet; `count` has the type it was declared with.
    "statements.zs": {
      source: [
        'import console from "std/console";',
        "struct Point { x: i32; y: i32; }",
        "class Counter {",
        "  count: i32;",
        "  constructor(start: i32) { this.count = start; }",
        "  function add(inout this, amount: i32): void { this.count = this.count + amoun; }",
        '  function reset(inout this): void { this.count = "none"; }',
        "}",
        "function distance(in point: Point): i32 { return point.x + point.z; }",
        "function main(): i32 {",
        '  const count: i32 = "three";',
        "  const point = Point({ x: 1, y: 2 });",
        "  const total = missing(point);",
        "  const twice = total * 2;",
        "  console.log(`${twice} ${total}`);",
        "  if (count > 2) { console.log(countt); }",
        "  return distance(point);",
        "}",
      ],
      expected: [
        "statements.zs:6:75: error: unknown name amoun",
        "statements.zs:7:51: error: expected i32, found String",
        "statements.zs:9:66: error: type Point has no field z",
        "statements.zs:11:22: error: expected i32, found String",
        "statements.zs:13:17: error: unknown name missing",
        "statements.zs:16:32: error: unknown name countt",
      ],
    },
    // An error in a header leaves the body checked, with the names a `for`
    // header declares unknown.
    "headers.zs": {
      source: [
        "struct Point { x: i32; y: i32; }",
        "function sums(in points: Array<Point>, limit: i32): i32 {",
        "  let sum = 0;",
        '  if (limit > "a") { sum = "b"; } else if (missing) { sum = "c"; }',
        '  while (limit + 1) { sum = "d"; }',
        "  for (const point of pointz) {",
        "    sum = sum + point.x;",
        '    sum = "e";',
        "  }",
        "  for (const { x, z } of points) {",
        "    sum = sum + x + z;",
        '    sum = "f";',
        "  }",
        '  if (sum > 1) sum = "g"; else sum = "h";',
        "  return sum;",
        "}",
        "function main(): i32 { return sums(Array<Point>(), 1); }",
      ],
      expected: [
        "headers.zs:4:13: error: operator > requires matching numeric operands",
        "headers.zs:4:28: error: expected i32, found String",
        "headers.zs:4:44: error: unknown name missing",
        "headers.zs:4:61: error: expected i32, found String",
        "headers.zs:5:16: error: expected boolean, found i32",
        "headers.zs:5:29: error: expected i32, found String",
        "headers.zs:6:23: error: unknown name pointz",
        "headers.zs:8:11: error: expected i32, found String",
        'headers.zs:10:19: error[Z0220]: Point has no field "z"',
        "headers.zs:12:11: error: expected i32, found String",
        "headers.zs:14:22: error: expected i32, found String",
        "headers.zs:14:38: error: expected i32, found String",
      ],
    },
    // Each arm, in a match statement and in one that gives a value. After a
    // subject that is not known, what the arms set counts as set.
    "arms.zs": {
      source: [
        'import console from "std/console";',
        "enum Shape { word String, size i32, none }",
        "function show(in shape: Shape): i32 {",
        "  match (in shape) {",
        "    word(text) => { const a: i32 = text; console.log(text.nope()); }",
        "    size(value) => { const b: String = value; }",
        "    none => console.log(missing);",
        "  }",
        "  const area = match (in shape) { word(text) => text + 1; size(value) => value; none => 0; };",
        "  const doubled = area * 2;",
        "  const wrong: String = 5;",
        "  return doubled;",
        "}",
        "function later(in shape: Shape): i32 {",
        "  let total: i32;",
        "  match (in shapee) {",
        "    word(text) => { total = 1; const z = other; }",
        "    size(value) => { total = 2; }",
        "    none => { total = 3; }",
        "  }",
        "  return total;",
        "}",
        "function main(): i32 { const shape = Shape.size(2); return show(shape) + later(shape); }",
      ],
      expected: [
        "arms.zs:5:36: error: expected i32, found String",
        'arms.zs:5:59: error: String has no method "nope"',
        "arms.zs:6:40: error: expected String, found i32",
        "arms.zs:7:25: error: unknown name missing",
        "arms.zs:9:54: error: operator + requires matching numeric operands",
        "arms.zs:11:25: error: expected String, found i32",
        "arms.zs:16:13: error: unknown name shapee",
        "arms.zs:17:42: error: unknown name other",
      ],
    },
    // A failed statement leaves what it uses set and not moved: only the
    // moves and paths of statements that check count.
    "flow.zs": {
      source: [
        'import console from "std/console";',
        "struct Name { text: String; }",
        "function keep(name: Name): void { console.log(name.text); }",
        "function moved(): void {",
        '  const name = Name({ text: "a" });',
        "  keep(move name, 1);",
        "  console.log(name.text);",
        '  const other = Name({ text: "b" });',
        "  keep(move other);",
        "  console.log(other.text);",
        "  console.log(other.text);",
        "}",
        "function unset(flag: boolean): i32 {",
        "  let value: i32;",
        '  value = "x";',
        "  let second: i32;",
        "  if (flag) second = 2;",
        "  return value + second;",
        "}",
        "function closures(): i32 {",
        '  const twice = (value: i32): i32 => { const w: i32 = "s"; return value * 2; };',
        "  const bad = (value: i32): i32 => { return valuee * 2; };",
        "  const three = bad(3) + twice(2);",
        "  const four: String = three;",
        "  return three;",
        "}",
        "function main(): i32 { moved(); return unset(true) + closures(); }",
      ],
      expected: [
        "flow.zs:6:3: error: keep expects 1 argument(s), received 2",
        'flow.zs:10:15: error[Z0201]: use of moved value "other"',
        "flow.zs:15:11: error: expected i32, found String",
        'flow.zs:18:18: error: value "second" may be uninitialized on another control-flow path',
        "flow.zs:21:55: error: expected i32, found String",
        "flow.zs:22:45: error: unknown name valuee",
      ],
    },
    // Defaults, constructors, and deinits.
    "members.zs": {
      source: [
        'struct Settings { size: i32 = "a"; name: String = missing; ok: i32 = 2; }',
        "class Holder {",
        "  value: i32;",
        "  constructor(value: i32) { this.value = valu; }",
        '  function read(plus: i32 = nowhere, times: i32 = "b"): i32 { return this.value + "c"; }',
        "  deinit { return; }",
        "}",
        'function add(a: i32, b: i32 = "d"): i32 { return a + "e"; }',
        "function main(): i32 { const settings = Settings({}); return add(1) + settings.size; }",
      ],
      expected: [
        "members.zs:1:31: error: expected i32, found String",
        "members.zs:1:51: error: unknown name missing",
        "members.zs:4:42: error: unknown name valu",
        "members.zs:5:29: error: unknown name nowhere",
        "members.zs:5:51: error: expected i32, found String",
        "members.zs:5:81: error: operator + requires matching numeric operands",
        'members.zs:6:12: error: deinit cannot contain "return"',
        "members.zs:8:31: error: expected i32, found String",
        "members.zs:8:52: error: operator + requires matching numeric operands",
      ],
    },
    // A type a body writes that is not known: each statement that writes one,
    // and nothing for what uses its local.
    "types.zs": {
      source: [
        'import console from "std/console";',
        "struct Point { x: i32; }",
        "function make(): Point { return Point({ x: 1 }); }",
        "function one(): i32 {",
        "  const a: Missing = make();",
        "  const b: i32 = a;",
        "  console.log(`${a.x}`);",
        '  const c: i32 = "c";',
        "  return a.x + 1;",
        "}",
        "function two(): i32 {",
        "  let list = Array<Pont>();",
        "  list.push(make());",
        "  const read = (value: Nope): i32 => value.x;",
        "  return read(make()) + i32(list.length);",
        "}",
        'function main(): i32 { const d: i32 = "d"; return one() + two(); }',
      ],
      expected: [
        "types.zs:5:12: error: unknown type Missing",
        "types.zs:8:18: error: expected i32, found String",
        "types.zs:12:20: error: unknown type Pont",
        "types.zs:14:24: error: unknown type Nope",
        "types.zs:17:39: error: expected i32, found String",
      ],
    },
    // A member a built-in type does not have, read directly or through an
    // alias. `names.` with nothing after it takes the next line's `console`.
    "values.zs": {
      source: [
        'import console from "std/console";',
        'import { TextBuffer } from "std/text";',
        "type Name = String;",
        "type Output = TextBuffer;",
        "enum Level { low, high }",
        "function risky(): i32 throws String { return 1; }",
        'function made(): Array<String> { return Array<String>("m"); }',
        "function read(numbers: Slice<i32>): i32 {",
        '  let names = Array<String>("a", "b");',
        '  const text = "hi";',
        '  const alias: Name = "hi";',
        "  const count: i32 = 3;",
        "  const level = Level.low;",
        "  const maybe: Option<i32> = Option.some(1);",
        "  const fixed: i32[2] = [1, 2];",
        "  const add = (value: i32): i32 => value + 1;",
        "  const outcome = attempt risky();",
        "  let output: Output = TextBuffer();",
        "  const a = names.wrong;",
        "  const b: i32 = names.size;",
        "  names.wrong;",
        "  names.",
        '  console.log("after");',
        "  console.log(text.length);",
        '  if (count.wrong) { console.log("then"); }',
        "  names.wrong = 1;",
        "  const c = made().wrong.deeper;",
        "  const d = text.byteLength.wrong;",
        "  const e = level.wrong;",
        "  const f = maybe.value;",
        "  const g = fixed.wrong;",
        "  const h = add.wrong;",
        "  const i = outcome.wrong;",
        "  const j = numbers.wrong;",
        "  numbers.wrong(1);",
        "  const k = alias.wrong;",
        "  alias.wrong(1);",
        "  output.wrong(1);",
        "  return 0;",
        "}",
      ],
      expected: [
        "values.zs:19:19: error: type Array<String> has no field wrong",
        "values.zs:20:24: error: type Array<String> has no field size",
        "values.zs:21:9: error: type Array<String> has no field wrong",
        "values.zs:23:3: error: type Array<String> has no field console",
        "values.zs:24:20: error: type String has no field length",
        "values.zs:25:13: error: type i32 has no field wrong",
        "values.zs:26:9: error: type Array<String> has no field wrong",
        "values.zs:27:20: error: type Array<String> has no field wrong",
        "values.zs:28:29: error: type usize has no field wrong",
        "values.zs:29:19: error: type Level has no field wrong",
        "values.zs:30:19: error: type Option<i32> has no field value",
        "values.zs:31:19: error: type i32[2] has no field wrong",
        "values.zs:32:17: error: type (value: i32) => i32 has no field wrong",
        "values.zs:33:21: error: type Result<i32, String> has no field wrong",
        "values.zs:34:21: error: type Slice<i32> has no field wrong",
        "values.zs:35:11: error: type Slice<i32> has no method wrong",
        "values.zs:36:19: error: type String has no field wrong",
        'values.zs:37:9: error: String has no method "wrong"',
        "values.zs:38:10: error: type TextBuffer has no method wrong",
      ],
    },
    // The same of the standard library's types. A task is used up by `cancel`.
    "library.zs": {
      source: [
        'import { TaskScope, scheduler } from "std/async";',
        'import { Map, Set } from "std/collections";',
        'import { Hashable, Hasher } from "std/hash";',
        'import { Generator } from "std/iteration";',
        'import { Mutex } from "std/sync";',
        'import { TextBuffer } from "std/text";',
        "readonly struct Key implements Hashable {",
        "  id: i32;",
        "  function equals(in other: Key): boolean { return this.id == other.id; }",
        "  function hash(inout hasher: Hasher): void { hasher.append(this.id); }",
        "}",
        "function counts(): Generator<i32> { yield 1; }",
        "async function work(): i32 { await scheduler.yield(); return 1; }",
        "async function tasks(): void {",
        "  const pending = task work();",
        "  const state = pending.state;",
        "  await pending.stop();",
        "  await pending.cancel(1);",
        "  await pending.cancel();",
        "  const late = await pending;",
        "  const group = new TaskScope();",
        "  const open = group.count;",
        "  await group.close();",
        "}",
        "function main(): i32 {",
        "  let map = Map<String, i32>();",
        "  let set = Set<i32>();",
        "  let buffer = TextBuffer();",
        "  let steps = counts();",
        "  const mutex = Mutex<i32>(1);",
        "  const a = map.size;",
        '  map.put("a", 1);',
        "  const b = set.size;",
        "  set.insert(1);",
        "  const c = buffer.length;",
        '  buffer.write("a");',
        "  const d = steps.done;",
        "  steps.stop();",
        "  const e = mutex.value;",
        "  return 0;",
        "}",
        "function held<T>(in items: Array<T>, in one: Option<T>): void { const a = items.wrong; one.wrong(); }",
      ],
      expected: [
        "library.zs:10:54: error: type Hasher has no method append",
        "library.zs:16:25: error: type Task<i32> has no field state",
        "library.zs:17:17: error: type Task<i32> has no method stop",
        "library.zs:18:23: error: Task.cancel expects no arguments",
        'library.zs:20:22: error[Z0201]: use of moved value "pending"',
        "library.zs:22:22: error: type TaskScope has no field count",
        "library.zs:31:17: error: type Map<String, i32> has no field size",
        "library.zs:32:7: error: type Map<String, i32> has no method put",
        "library.zs:33:17: error: type Set<i32> has no field size",
        "library.zs:34:7: error: type Set<i32> has no method insert",
        "library.zs:35:20: error: type TextBuffer has no field length",
        "library.zs:36:10: error: type TextBuffer has no method write",
        "library.zs:37:19: error: type Generator<i32> has no field done",
        "library.zs:38:9: error: type Generator<i32> has no method stop",
        "library.zs:39:19: error: type Mutex<i32> has no field value",
        "library.zs:42:81: error: type Array<T> has no field wrong",
        "library.zs:42:92: error: type Option<T> has no method wrong",
      ],
    },
    // What an object pattern may take.
    "patterns.zs": {
      source: [
        'import { Map } from "std/collections";',
        "struct Person { name: String; age: i32; }",
        "class Box {",
        "  private hidden: i32;",
        "  shown: i32;",
        "  constructor(value: i32) { this.hidden = value; this.shown = value; }",
        "}",
        "function main(): i32 {",
        '  const text = "a";',
        '  const { age, email } = Person({ name: "p", age: 1 });',
        "  const { name, name: again } = Person({ name: `${text}b`, age: 1 });",
        "  const { hidden } = new Box(1);",
        "  const { length } = Array<i32>(1);",
        "  const { x } = 5;",
        "  const boxes = Array<Box>(new Box(1));",
        "  for (const { hidden } of boxes) { missing(); }",
        "  for (const { shown, shown: twice } of boxes) { missing(); }",
        "  let map = Map<String, i32>();",
        "  for (const { key, value } of map) { missing(); }",
        "  return age;",
        "}",
      ],
      expected: [
        'patterns.zs:10:16: error[Z0220]: Person has no field "email"',
        'patterns.zs:11:17: error[Z0220]: object pattern repeats field "name"',
        'patterns.zs:12:11: error: field "hidden" is private to class "Box"',
        "patterns.zs:13:3: error[Z0220]: object destructuring requires a struct or class, found Array<i32>",
        "patterns.zs:14:3: error[Z0220]: object destructuring requires a struct or class, found i32",
        'patterns.zs:16:16: error: field "hidden" is private to class "Box"',
        "patterns.zs:16:37: error: unknown name missing",
        'patterns.zs:17:23: error[Z0220]: object pattern repeats field "shown"',
        "patterns.zs:17:50: error: unknown name missing",
        "patterns.zs:19:39: error: unknown name missing",
      ],
    },
    // Every module's bodies.
    "bodies.zs": {
      source: [
        "export struct Good { x: i32; }",
        'export function fine(value: i32): i32 { return "x"; }',
      ],
      expected: ["bodies.zs:2:48: error: expected i32, found String"],
    },
    "uses-bodies.zs": {
      source: [
        'import { Good, fine } from "./bodies.zs";',
        "function main(): i32 {",
        '  const good = Good({ x: "z" });',
        "  return fine(notHere);",
        "}",
      ],
      expected: [
        "uses-bodies.zs:3:26: error: expected i32, found String",
        "uses-bodies.zs:4:15: error: unknown name notHere",
        "bodies.zs:2:48: error: expected i32, found String",
      ],
    },
    // An error in one declaration leaves the others, here and where they are
    // imported, checked.
    "declared.zs": {
      source: ["export struct Broken { x: Missing; }", "export function fine(value: i32): i32 { return value; }"],
      expected: ["declared.zs:1:27: error: unknown type Missing"],
    },
    "uses-declared.zs": {
      source: [
        'import { Broken, fine } from "./declared.zs";',
        "function main(): i32 {",
        '  const text: i32 = "s";',
        "  return fine(notHere);",
        "}",
      ],
      expected: [
        "uses-declared.zs:3:21: error: expected i32, found String",
        "uses-declared.zs:4:15: error: unknown name notHere",
        "declared.zs:1:27: error: unknown type Missing",
      ],
    },
    // A statement that does not parse reports that, and the check goes on after
    // it. Its names are declared, one with a written type with that type.
    "syntax.zs": {
      source: [
        'import console from "std/console";',
        "class Meter {",
        "  private count: i32;",
        "  constructor(start: i32) { this.count = ; }",
        "  function next(inout this): i32 { const a = ; return missing1; }",
        "  deinit { const b = ; }",
        "}",
        "function pick(value: Option<i32>): i32 {",
        "  return match (value) { some(v) => { const c = ; select v; } none => 0; };",
        "}",
        "function take(text: String): void {}",
        "function main(): i32 {",
        "  const add = (value: i32): i32 => { const d = ; return value; };",
        "  const { left, inner: right } = ;",
        "  const [first, second] = ;",
        "  let kept: String = 1 +;",
        "  console.log(`${left} ${right} ${first} ${second} ${kept}`);",
        "  take(move kept);",
        '  kept = "again";',
        "  const number: i32 = kept;",
        "  return pick(1;",
        "}",
        'test "a" { const e = ; missing2(); }',
      ],
      expected: [
        "syntax.zs:4:42: error: expected an assignment value",
        "syntax.zs:5:46: error: expected a variable initializer",
        "syntax.zs:5:55: error: unknown name missing1",
        "syntax.zs:6:22: error: expected a variable initializer",
        "syntax.zs:9:49: error: expected a variable initializer",
        "syntax.zs:13:48: error: expected a variable initializer",
        "syntax.zs:14:34: error: expected a variable initializer",
        "syntax.zs:15:27: error: expected a variable initializer",
        "syntax.zs:16:25: error: expected a primary expression",
        "syntax.zs:20:23: error: expected i32, found String",
        "syntax.zs:21:10: error: unterminated a return value",
        "syntax.zs:23:22: error: expected a variable initializer",
        "syntax.zs:23:24: error: unknown name missing2",
      ],
    },
    // It goes on after the statement's `;` or block, or at a line that starts
    // the next one.
    "syntax-blocks.zs": {
      source: [
        'import console from "std/console";',
        "function main(): i32 {",
        "  const x = 1",
        '  const y: i32 = "two";',
        "  if (x == ) { missing1(); }",
        "  else { missing2(); }",
        "  while (x < 2 { missing3(); }",
        "  if (x == 1) {",
        "    const inner = ;",
        "    missing4();",
        "  }",
        "  for (const z of ) { missing5(); }",
        "  missing6();",
        "  return 0;",
        "}",
      ],
      expected: [
        "syntax-blocks.zs:4:3: error: expected `;`, found const",
        "syntax-blocks.zs:4:18: error: expected i32, found String",
        "syntax-blocks.zs:5:12: error: expected a primary expression",
        "syntax-blocks.zs:7:10: error: unterminated a while condition",
        "syntax-blocks.zs:9:19: error: expected a variable initializer",
        "syntax-blocks.zs:10:5: error: unknown name missing4",
        "syntax-blocks.zs:12:19: error: expected a primary expression",
        "syntax-blocks.zs:13:3: error: unknown name missing6",
      ],
    },
    // A line that starts a statement is not the member's name.
    "dot.zs": {
      source: [
        "struct Box { value: i32; function next(): Box { return Box({ value: this.value + 1 }); } }",
        "function main(): i32 {",
        "  const box = Box({ value: 1 });",
        "  const later = box",
        "    .next().",
        "    next();",
        "  box.match();",
        "  box.",
        '  const wrong: i32 = "one";',
        "  if (later.value == 3) { box. }",
        "  return 0;",
        "}",
      ],
      expected: [
        "dot.zs:7:7: error: type Box has no method match",
        "dot.zs:8:6: error: expected a member name after `.`",
        "dot.zs:9:22: error: expected i32, found String",
        "dot.zs:10:30: error: expected a member name after `.`",
      ],
    },
    // Also in a branch this program does not take.
    "syntax-branches.zs": {
      source: [
        'import { target } from "std/target";',
        "@if(!target.macos && target.macos)",
        "function other(): void { const a = ; }",
        "function main(): i32 { return missing; }",
      ],
      expected: [
        "syntax-branches.zs:3:36: error: expected a variable initializer",
        "syntax-branches.zs:4:31: error: unknown name missing",
      ],
    },
    // Outside bodies: one per declaration, and none in what depends on one that
    // failed, as `uses`, `Holder`, and the statements that name `Bad`.
    "declarations.zs": {
      source: [
        'import console from "std/console";',
        "type Alias = Nope;",
        "struct Good { x: i32; }",
        "struct Bad { x: ; }",
        "function broken(value: : i32): i32 { return value; }",
        "class Both {",
        "  value: Unknown;",
        "  function next(): i32 { return missing1; }",
        "}",
        "struct Holder { bad: Bad; both: Array<Both>; }",
        "enum Shape { circle Radius, square }",
        'const limit: i32 = "ten";',
        "trait Named { function name(: String; }",
        'class Person implements Named { function name(): String { return "x"; } }',
        "function twice(): i32 { return 1; }",
        "function twice(): i32 { return 2; }",
        "function uses(shape: Shape, holder: Holder, alias: Alias): i32 { return 1; }",
        "fnction misspelled(): i32 { return 1; }",
        "function main(): i32 {",
        "  const bad = Bad({ x: 1 });",
        "  const holder = Holder({ bad, both: Array<Both>() });",
        "  let shapes = Array<Shape>();",
        "  const person = new Person();",
        '  const good = Good({ x: "s" });',
        "  const second: String = twice();",
        "  console.log(`${limit} ${bad.x} ${person.name()} ${broken(1)} ${misspelled()}`);",
        "  return missing2;",
        "}",
      ],
      expected: [
        "declarations.zs:2:14: error: unknown type Nope",
        "declarations.zs:4:17: error: expected a type name, found ;",
        "declarations.zs:5:24: error: expected a type name, found :",
        "declarations.zs:7:10: error: unknown type Unknown",
        "declarations.zs:8:33: error: unknown name missing1",
        "declarations.zs:11:21: error: unknown type Radius",
        "declarations.zs:12:1: error: module constant limit cannot initialize i32 from this literal",
        "declarations.zs:13:29: error: expected a parameter name, found :",
        "declarations.zs:16:1: error[Z0603]: duplicate module binding twice",
        "declarations.zs:18:1: error: expected an import, export, internal, const, type, function, struct, class, trait, enum, or test declaration",
        "declarations.zs:24:26: error: expected i32, found String",
        "declarations.zs:25:31: error: expected String, found i32",
        "declarations.zs:27:10: error: unknown name missing2",
      ],
    },
    "cycle.zs": {
      source: [
        "struct First { second: Option<Second>; }",
        "struct Second { first: First; }",
        "function read(in first: First): i32 { return 1; }",
        'function main(): i32 { const x: i32 = "x"; return 0; }',
      ],
      expected: [
        'cycle.zs:2:17: error: type "First" has a recursive value layout',
        "cycle.zs:4:39: error: expected i32, found String",
      ],
    },
    // A set of overloads is checked whole or not at all.
    "overloads.zs": {
      source: [
        "overload function size(value: i32): i32 { return value; }",
        "overload function size(value: Missing): i32 { return 1; }",
        "function main(): i32 {",
        '  const a = size("a");',
        '  const b: i32 = "b";',
        "  return size(1);",
        "}",
      ],
      expected: [
        "overloads.zs:2:31: error: unknown type Missing",
        "overloads.zs:5:18: error: expected i32, found String",
      ],
    },
    // A `}` that is missing shows where the next declaration begins.
    "braces.zs": {
      source: [
        "function first(): i32 {",
        "  if (true) {",
        "    return missing1;",
        "}",
        "",
        "class Meter {",
        "  count: i32;",
        "  function next(): i32 {",
        "    return this.count;",
        "",
        "  function other(): i32 { return 1; }",
        "}",
        "",
        "struct Point {",
        "  x: i32;",
        "",
        "@thread(main)",
        "function second(): i32 { return missing2; }",
        "",
        "class Gauge {",
        "  level: i32;",
        "",
        "type Level = i32;",
        "function level(value: Level): Level { return missing4; }",
        "",
        "function main(): i32 {",
        "  const meter = new Meter({ count: 1 });",
        "  const point = Point({ x: 1 });",
        "  return first() + point.y + missing3;",
        "}",
      ],
      expected: [
        "braces.zs:6:1: error: expected `}` to end the body of first",
        "braces.zs:11:3: error: expected `}` to end the body of next",
        "braces.zs:17:1: error: expected `}` before this declaration",
        "braces.zs:18:33: error: unknown name missing2",
        "braces.zs:23:1: error: expected `}` before this declaration",
        "braces.zs:24:46: error: unknown name missing4",
      ],
    },
    // Text that is no token. A string ends with its line, less what ends the
    // statement there.
    "text.zs": {
      source: [
        'import console from "std/console";',
        "function take(text: String): void {}",
        "function show(): void {",
        '  const a = "open;',
        '  take("open);',
        "  const b = \"odd \\q escape\";",
        "  const c = `odd \\q escape`;",
        "  const d = 0x;",
        "  const e = 1__2;",
        "  const f = 1 # 2;",
        '  if (true) { take("open); }',
        '  console.log("open, [take({ (1) })]);',
        '  const g: i32 = "g";',
        "}",
        'const open: String = "open;',
        "function main(): i32 { take(open); return missing; }",
      ],
      expected: [
        "text.zs:4:13: error: unterminated string literal",
        "text.zs:5:8: error: unterminated string literal",
        "text.zs:6:18: error: unknown string escape",
        "text.zs:7:18: error: unknown template escape",
        "text.zs:8:13: error: a hexadecimal literal requires at least one digit",
        "text.zs:9:13: error: a numeric separator must occur between digits",
        "text.zs:10:15: error: unexpected source byte 35",
        "text.zs:11:20: error: unterminated string literal",
        "text.zs:12:15: error: unterminated string literal",
        "text.zs:13:18: error: expected i32, found String",
        "text.zs:15:22: error: unterminated string literal",
        "text.zs:16:43: error: unknown name missing",
      ],
    },
    "template.zs": {
      source: [
        "function main(): i32 {",
        "  const a = `open ${1};",
        '  const b: i32 = "b";',
        "  return missing;",
        "}",
      ],
      expected: [
        "template.zs:2:13: error: unterminated template literal",
        "template.zs:3:18: error: expected i32, found String",
        "template.zs:4:10: error: unknown name missing",
      ],
    },
    "comment.zs": {
      source: [
        "function first(): i32 { return missing; }",
        "function second(): i32 {",
        "  return 1;",
        "/* open",
        "}",
        "function main(): i32 { return second(); }",
      ],
      expected: [
        "comment.zs:1:32: error: unknown name missing",
        "comment.zs:4:1: error: unterminated block comment",
      ],
    },
    // In a module, and in the ones that import it.
    "parts.zs": {
      source: [
        "export function good(value: i32): i32 { return value; }",
        "export function bad(value: Missing): i32 { return 1; }",
        "export struct Broken { x: ; }",
        "export struct Fine { y: i32; }",
      ],
      expected: [
        "parts.zs:2:28: error: unknown type Missing",
        "parts.zs:3:27: error: expected a type name, found ;",
      ],
    },
    "importer.zs": {
      source: [
        'import { good, bad, absent, Broken, Fine } from "./parts.zs";',
        "function take(value: Broken): void {}",
        "function main(): i32 {",
        "  bad(1);",
        "  absent();",
        "  take(Broken({ x: 1 }));",
        '  const fine = Fine({ y: "s" });',
        '  good("s");',
        "  return missing;",
        "}",
      ],
      expected: [
        "importer.zs:1:21: error: module ./parts.zs has no export absent",
        "importer.zs:7:26: error: expected i32, found String",
        "importer.zs:8:8: error: expected i32, found String",
        "importer.zs:9:10: error: unknown name missing",
        "parts.zs:2:28: error: unknown type Missing",
        "parts.zs:3:27: error: expected a type name, found ;",
      ],
    },
    "namespace.zs": {
      source: [
        'import parts from "./parts.zs";',
        "function take(value: parts.Broken): void {}",
        "function main(): i32 {",
        "  parts.bad(1);",
        "  parts.absent();",
        "  const broken = parts.Broken({ x: 1 });",
        "  take(broken);",
        '  parts.good("s");',
        "  return missing;",
        "}",
      ],
      expected: [
        'namespace.zs:5:9: error[Z0602]: module "parts" has no export "absent"',
        "namespace.zs:8:14: error: expected i32, found String",
        "namespace.zs:9:10: error: unknown name missing",
        "parts.zs:2:28: error: unknown type Missing",
        "parts.zs:3:27: error: expected a type name, found ;",
      ],
    },
    "reexporter.zs": {
      source: [
        'export { bad, good, absent } from "./parts.zs";',
        'export { nothing } from "./nowhere.zs";',
      ],
      expected: [
        "reexporter.zs:1:21: error: module ./parts.zs has no export absent",
        "reexporter.zs:2:1: error: could not find Z module ./nowhere.zs",
        "parts.zs:2:28: error: unknown type Missing",
        "parts.zs:3:27: error: expected a type name, found ;",
      ],
    },
    "through.zs": {
      source: [
        'import { absent, bad, good, nothing } from "./reexporter.zs";',
        "function main(): i32 {",
        "  absent();",
        "  nothing();",
        "  bad(1);",
        '  good("s");',
        "  return missing;",
        "}",
      ],
      expected: [
        "through.zs:6:8: error: expected i32, found String",
        "through.zs:7:10: error: unknown name missing",
        "reexporter.zs:1:21: error: module ./parts.zs has no export absent",
        "reexporter.zs:2:1: error: could not find Z module ./nowhere.zs",
        "parts.zs:2:28: error: unknown type Missing",
        "parts.zs:3:27: error: expected a type name, found ;",
      ],
    },
    // Imports that cannot be loaded, each in its place.
    "imports.zs": {
      source: [
        'import { x } from "./nowhere.zs";',
        'import { y } from "std/nothing";',
        'import { Map, Nap } from "std/collections";',
        'import header from "./nowhere.h";',
        'import { z } fro "./parts.zs";',
        "function named(value: header.Thing): i32 { return 1; }",
        "function main(): i32 {",
        "  let map = Map<String, i32>();",
        "  let nap = Nap<String>();",
        "  x(); y(); z(); header.call();",
        "  named(1);",
        '  const number: i32 = "n";',
        "  return missing;",
        "}",
      ],
      expected: [
        "imports.zs:1:1: error: could not find Z module ./nowhere.zs",
        'imports.zs:2:1: error[Z0501]: unknown standard module "std/nothing"',
        'imports.zs:3:15: error[Z0501]: std/collections has no export "Nap"; it exports `Map` and `Set`',
        "imports.zs:4:1: error: could not import header \"./nowhere.h\": <built-in>:1:10: fatal error: './nowhere.h' file not found",
        "imports.zs:5:14: error: expected `from`, found fro",
        "imports.zs:12:23: error: expected i32, found String",
        "imports.zs:13:10: error: unknown name missing",
      ],
    },
    // Nor in what is inside a statement that has an error, as an arm of a match
    // on what is not known, or a closure nothing is known to take.
    "follows.zs": {
      source: [
        'import { Mutex, Once } from "std/nothing";',
        'import { thread } from "std/nowhere";',
        "struct Registry { count: usize; }",
        "class Engine { readonly registry: Mutex<Registry>; }",
        "const engine = Once<Engine>();",
        "struct Request { generation: u64; control: Nope; }",
        "function duplicate(in text: String): String { return copy text; }",
        "function main(): i32 {",
        "  const found: Option<Request> = Option<Request>.none;",
        "  match (found) {",
        '    some(value) => { const generation = value.generation; const wrong: i32 = "w"; }',
        "    none => {}",
        "  }",
        '  const text = duplicate("a");',
        '  const other = duplicate("b");',
        "  const worker = thread.spawn(move (): String => { const sent: String = move text; return sent; });",
        "  const caller = missing(move (): String => { const sent: String = move other; return sent; });",
        "  return 0;",
        "}",
      ],
      expected: [
        'follows.zs:1:1: error[Z0501]: unknown standard module "std/nothing"',
        'follows.zs:2:1: error[Z0501]: unknown standard module "std/nowhere"',
        "follows.zs:6:44: error: unknown type Nope",
        "follows.zs:11:78: error: expected i32, found String",
        "follows.zs:17:18: error: unknown name missing",
      ],
    },
    "exports.zs": {
      source: [
        'export { good } fro "./parts.zs";',
        "export overload function size(value: i32): i32 { return value; }",
        "export overload function size(value: ): i32 { return 1; }",
      ],
      expected: [
        'exports.zs:1:17: error: a re-export names its module: `export { name } from "./module.zs";`',
        "exports.zs:3:38: error: expected a type name, found )",
      ],
    },
    "exports-user.zs": {
      source: [
        'import { good, size } from "./exports.zs";',
        "function main(): i32 {",
        '  good("s");',
        "  const count: String = size(1);",
        "  return missing;",
        "}",
      ],
      expected: [
        "exports-user.zs:5:10: error: unknown name missing",
        'exports.zs:1:17: error: a re-export names its module: `export { name } from "./module.zs";`',
        "exports.zs:3:38: error: expected a type name, found )",
      ],
    },
    // Which declarations there are is unknown after a condition that failed.
    "condition.zs": {
      source: [
        "@if(1 == 1)",
        "function other(): void { const a = ; }",
        'function main(): i32 { other(); const number: i32 = "n"; return 0; }',
      ],
      expected: [
        "condition.zs:1:7: error[Z0620]: `@if` needs a condition known when the module loads, and this part is not: the condition may use only target facts, `true`, `false`, boolean module constants, `!`, `&&`, `||`, and parentheses",
        "condition.zs:2:36: error: expected a variable initializer",
      ],
    },
    "clash.zs": {
      source: [
        'import { good } from "./parts-good.zs";',
        "function good(): i32 { return 1; }",
        "function main(): i32 { const number: String = good(); return missing; }",
      ],
      expected: [
        "clash.zs:1:10: error[Z0603]: duplicate module binding good",
        "clash.zs:3:51: error: expected String, found i32",
        "clash.zs:3:62: error: unknown name missing",
        "parts-good.zs:1:48: error: unknown name value2",
      ],
    },
    "parts-good.zs": {
      source: [
        "export function good(value: i32): i32 { return value2; }",
      ],
      expected: [
        "parts-good.zs:1:48: error: unknown name value2",
      ],
    },
    "syntax-unclosed.zs": {
      source: [
        "function main(): i32 {",
        "  const a = ;",
        "  if (true) {",
        "  return 0;",
        "}",
      ],
      expected: [
        "syntax-unclosed.zs:2:13: error: expected a variable initializer",
      ],
    },
  };
  for (const [name, { source }] of Object.entries(programs)) writeFileSync(resolve(project, name), `${source.join("\n")}\n`);
  for (const [name, { expected }] of Object.entries(programs)) {
    const checked = check(name);
    assert.equal(checked.status, 1, `${name}: ${checked.stderr}`);
    assert.deepEqual(errorsOf(checked.stderr), expected, `${name}: ${checked.stderr}`);
    // Nothing is built from a program with an error.
    const emitted = spawnSync(driver, ["emit", resolve(project, name)], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(emitted.status, 1, name);
    assert.equal(emitted.stdout, "", name);
  }

  // Each with its source line, a blank line between them; the first 20, then
  // how many are left.
  const wrong = (count: number) => [
    "function main(): i32 {",
    ...Array.from({ length: count }, (_, index) => `  const v${index}: i32 = "x";`),
    "  return 0;",
    "}",
    "",
  ].join("\n");
  writeFileSync(resolve(project, "two.zs"), wrong(2));
  assert.equal(check("two.zs").stderr, [
    `${project}/two.zs:2:19: error: expected i32, found String`,
    '2 |   const v0: i32 = "x";',
    "  |                   ^",
    "",
    `${project}/two.zs:3:19: error: expected i32, found String`,
    '3 |   const v1: i32 = "x";',
    "  |                   ^",
    "",
  ].join("\n"));
  for (const [count, last] of [[20, undefined], [21, "and 1 more error"], [34, "and 14 more errors"]] as const) {
    writeFileSync(resolve(project, "many.zs"), wrong(count));
    const checked = check("many.zs");
    assert.equal(errorsOf(checked.stderr).length, 20);
    const lines = checked.stderr.trimEnd().split("\n");
    if (last) assert.deepEqual(lines.slice(-2), ["", last]);
    else assert.match(lines.at(-1)!, /\^$/);
  }
}, 300_000);

test("refuses unknown static members of built-in and std types natively", () => {
  const { directory, driver } = standaloneDriver();
  const native = (command: string, file: string) => spawnSync(driver, [command, file], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  // A built-in or std type has only the statics the compiler provides; any
  // other call or read on one passed the check and failed in lowering.
  const source = resolve(directory, "builtin-static-variant.zs");
  for (const [statement, expected] of [
    ["const x = i32.foo(5);", "4:17: error: type i32 has no static method foo"],
    ["const x = i32.foo;", "4:17: error: type i32 has no static member foo"],
    ["i32.foo(5);", "4:7: error: type i32 has no static method foo"],
    ["const bits: u64 = 5; const x = u64.addressOf(in bits);", "4:38: error: type u64 has no static method addressOf"],
    ["const x = String.addressOf(5);", "4:20: error: type String has no static method addressOf"],
    ["const x = f64.nope();", "4:17: error: type f64 has no static method nope"],
    ["const x = Array<i32>.nope();", '4:24: error: Array has no static method "nope"; use Array<T>.withCapacity(minimumCapacity)'],
    ["const x = Array<i32>.nope;", "4:24: error: type Array<i32> has no static member nope"],
    ["const x = Utf8Error.nope;", "4:23: error: type Utf8Error has no static member nope"],
    ["const x = Channel.bounded(2);", "4:13: error: Channel expects 1 type argument(s), received 0"],
  ] as const) {
    writeFileSync(source, [
      'import { Channel } from "std/channel";',
      'import { Utf8Error } from "std/text";',
      "function probe(): i32 {",
      `  ${statement}`,
      "  return 0;",
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const check = native("check", source);
    assert.equal(check.status, 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(`${source}:${expected}`), `${statement}: ${check.stderr}`);
  }
  // The statics it does provide still check and run.
  const valid = resolve(directory, "builtin-static-valid.zs");
  writeFileSync(valid, [
    'import console from "std/console";',
    'import { Channel } from "std/channel";',
    'import { Utf8Error } from "std/text";',
    "function decode(): String throws Utf8Error {",
    "  const bytes = Array<u8>(104, 105);",
    "  return try String.fromBytes(bytes);",
    "}",
    "function main(): i32 {",
    "  const bits: u32 = 4294967295;",
    "  let reserved = Array<i32>.withCapacity(4);",
    "  reserved.push(i32.fromBits(bits));",
    "  const { sender, receiver } = Channel<i32>.bounded(1);",
    "  const missing: Option<i32> = Option.none;",
    '  const text = match (attempt decode()) { success(value) => value; failure(_) => "bad"; };',
    "  const found = match (missing) { some(value) => value; none => 7; };",
    "  console.log(`${reserved[0]} ${text} ${found}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const run = native("run", valid);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "-1 hi 7\n");
}, 300_000);

// Counts channel storages made and freed in an emitted program; at exit it
// prints the live count and aborts unless every one was freed.
function countLiveChannels(source: string): string {
  const releases = /if \(__atomic_sub_fetch\(&s->references, 1, __ATOMIC_ACQ_REL\) != 0\) return;/g;
  assert.ok([...source.matchAll(releases)].length > 0);
  return "static long z_test_live_channels;\n" + source
    .replaceAll("  s->references = 2;", "  __atomic_add_fetch(&z_test_live_channels, 1, __ATOMIC_RELAXED);\n  s->references = 2;")
    .replace(releases, "$&\n  __atomic_sub_fetch(&z_test_live_channels, 1, __ATOMIC_RELAXED);")
    + "\n__attribute__((destructor)) static void z_test_verify_channels(void) { const long live = __atomic_load_n(&z_test_live_channels, __ATOMIC_RELAXED); if (live != 0) { fprintf(stderr, \"%ld channels live at exit\\n\", live); abort(); } }\n";
}

test("gives up a thrown or yielded value once natively", () => {
  const { directory, driver } = standaloneDriver();
  // Once freed twice: a conditional's owned arm, and a reference read from a
  // field. Stage 0 cannot build a generator that yields such a conditional.
  const source = resolve(projectRoot, "tests/fixtures/native-thrown-value-ownership.zs");
  const program = resolve(directory, "thrown-value-ownership");
  const built = spawnSync(driver, ["build", source, program], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(built.status, 0, built.stderr);
  const sanitized = resolve(directory, "thrown-value-ownership-sanitized");
  const sanitizedBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${program}.c`, "-o", sanitized,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedBuild.status, 0, sanitizedBuild.stderr);
  const expected = [
    "first: text first", "second: text second", "neither: neither text first", "parameter: text given",
    "literal: literal", "again kept: text first", "again new: again text first", "generic: text two",
    "released other", "node kept: kept", "released kept", "released kept", "node other: other",
    "released other", "field: held", "still held", "struct: text reason, inside", "released inside",
    "released inside", "struct: text fresh, fresh", "released fresh", "async kept: text later",
    "async new: much text later", "yielded text own", "yielded not text own", "yielded lent", "released lent",
    "yielded made", "released spare", "released made", "yielded spare", "released spare", "released made",
    "done", "released held", "",
  ].join("\n");
  for (const executable of [program, sanitized]) {
    const run = spawnSync(executable, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, expected);
  }
}, 300_000);

test("replaces files that are open elsewhere natively", () => {
  const { directory, driver } = standaloneDriver();
  // The fixture works in the current directory and cleans up. CI also runs it
  // on Windows, which refuses to replace a file while it is open.
  const work = realpathSync(mkdtempSync(resolve(directory, "fs-replace-")));
  const program = resolve(work, "fixture");
  const built = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-fs-replace-busy.zs"), program], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(built.status, 0, built.stderr);
  const run = spawnSync(program, [], { cwd: work, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, [
    "new file held: now first",
    "old file held: now second",
    "directory in the way: failed",
    "source kept: second, cleanup: true",
    "",
  ].join("\n"));
}, 300_000);

test("saves over a file and keeps what it has besides its text natively", () => {
  const { directory, driver } = standaloneDriver();
  const root = realpathSync(mkdtempSync(resolve(directory, "fs-save-")));
  const strict = ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined", "-fno-sanitize-recover=all"];
  const build = (source: string, name: string) => {
    const program = resolve(root, name);
    const built = spawnSync(driver, ["build", source, program], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(built.status, 0, built.stderr);
    const sanitized = `${program}-sanitized`;
    const compiled = spawnSync("clang", [...strict, `${program}.c`, "-o", sanitized], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(compiled.status, 0, compiled.stderr);
    return [program, sanitized];
  };
  // The fixture works in the current directory and cleans up. CI also runs it
  // on Linux and Windows.
  const work = resolve(root, "work");
  mkdirSync(work);
  for (const program of build(resolve(projectRoot, "tests/fixtures/native-fs-save.zs"), "fixture")) {
    const run = spawnSync(program, [], { cwd: work, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "new file: saved, now first",
      "like a written one: true",
      "old file: saved, now second, details kept true",
      "through a link: saved, now third, details kept true",
      "link to nowhere: failed, still links true",
      "held open: saved, now fourth, details kept true",
      "read-only file: failed, now locked",
      "folder: failed",
      "in no folder: failed",
      "empty path: failed",
      "bytes: 3, 0 255 10",
      "empty text: saved, now \"\"",
      "files: dangling.txt folder link.txt locked.txt new.txt old.txt written.txt",
      "cleanup: true",
      "",
    ].join("\n"));
    assert.deepEqual(readdirSync(work), []);
  }

  // What only macOS has, set up from here.
  if (process.platform !== "darwin") return;
  const toolSource = resolve(root, "tool.zs");
  writeFileSync(toolSource, `import console from "std/console";
import fs from "std/fs";
import process from "std/process";

function main(): i32 {
  const arguments = process.args();
  match (attempt fs.saveText(arguments[0], "new")) {
    success => console.log("saved");
    failure(message) => console.log(message);
  }
  return 0;
}
`);
  for (const [index, tool] of build(toolSource, "tool").entries()) {
    const folder = resolve(root, `rules-${index}`);
    const file = resolve(folder, "file.txt");
    mkdirSync(folder);
    const chmod = (...parameters: string[]) => assert.equal(spawnSync("/bin/chmod", parameters).status, 0);
    const save = (path: string) => spawnSync(tool, [path], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" }).stdout;
    const rules = () => spawnSync("/bin/ls", ["-le", file], { encoding: "utf8" }).stdout.split("\n").slice(1).join("\n");
    writeFileSync(file, "old");
    chmod("600", file);
    // New files in this folder can be read by everyone. This one is older.
    chmod("+a", "everyone allow read,file_inherit", folder);
    // The mark of a download, which has macOS ask before it opens the file.
    assert.equal(spawnSync("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0081;0;test;", file]).status, 0);
    const created = statSync(file).birthtimeMs;
    assert.equal(save(file), "saved\n");
    assert.equal(spawnSync("/usr/bin/xattr", ["-p", "com.apple.quarantine", file], { encoding: "utf8" }).stdout, "0081;0;test;\n");
    assert.equal(rules(), "");
    assert.equal(statSync(file).mode & 0o777, 0o600);
    assert.equal(statSync(file).birthtimeMs, created);
    // Its own rules stay.
    chmod("+a", "staff allow read", file);
    const before = rules();
    assert.match(before, /staff allow read/);
    assert.equal(save(file), "saved\n");
    assert.equal(rules(), before);
    // A folder that takes no new file.
    chmod("500", folder);
    const refusal = save(file);
    chmod("700", folder);
    assert.equal(refusal, "could not make a second file beside it: Permission denied\n");
    assert.equal(readFileSync(file, "utf8"), "new");
    assert.deepEqual(readdirSync(folder), ["file.txt"]);
  }
}, 300_000);

test("reads a file until it ends, whatever size the system reports", () => {
  const { directory, driver } = standaloneDriver();
  const work = realpathSync(mkdtempSync(resolve(directory, "fs-read-")));
  const program = resolve(work, "fixture");
  const built = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-fs-read-to-end.zs"), program], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(built.status, 0, built.stderr);
  const read = (command: string, args: string[]) => {
    const run = spawnSync(command, args, { cwd: work, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    return run.stdout;
  };
  for (const size of [0, 1, 4095, 4096, 4097, 100_000]) {
    writeFileSync(resolve(work, "file"), "a".repeat(size));
    assert.equal(read(program, ["text", "file", "bytes", "file"]), `text ${size}\nbytes ${size}\n`);
  }
  assert.match(read(program, ["text", "missing", "bytes", "missing"]), /^text failed: .+\nbytes failed: .+\n$/);
  if (process.platform === "win32") return;
  // A directory opens and has a size, but it can't be read.
  assert.match(read(program, ["text", ".", "bytes", "."]), /^text failed: .+\nbytes failed: .+\n$/);
  // A pipe has no size, and gives its bytes a part at a time.
  for (const kind of ["text", "bytes"]) {
    const pipe = `head -c 100000 /dev/zero | tr '\\0' a | "$0" ${kind} /dev/stdin`;
    assert.equal(read("sh", ["-c", pipe, program]), `${kind} 100000\n`);
  }
  if (process.platform !== "linux") return;
  // Linux reports 0 for every file under /proc.
  const size = Buffer.byteLength(readFileSync("/proc/version"));
  assert.ok(size > 0);
  assert.equal(read(program, ["text", "/proc/version", "bytes", "/proc/version"]), `text ${size}\nbytes ${size}\n`);
}, 300_000);

test("lists and deletes files and directories natively", () => {
  const { directory, driver } = standaloneDriver();
  const strict = ["-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror"];
  // Everything below is created and deleted in this directory of the test's own.
  const root = realpathSync(mkdtempSync(resolve(directory, "fs-")));
  // Native only. The fixture works in the current directory and cleans up.
  const program = resolve(root, "fixture");
  const built = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-fs-list-and-delete.zs"), program], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(built.status, 0, built.stderr);
  const sanitized = resolve(root, "fixture-sanitized");
  const sanitizedBuild = spawnSync("clang", [
    ...strict, "-fsanitize=address,undefined", "-fno-sanitize-recover=all", `${program}.c`, "-o", sanitized,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedBuild.status, 0, sanitizedBuild.stderr);
  const work = resolve(root, "work");
  mkdirSync(work);
  for (const executable of [program, sanitized]) {
    const run = spawnSync(executable, [], { cwd: work, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "empty directory: list 0:",
      "missing path: list failed, delete nothing there, deleteTree nothing there",
      "path under a file: delete nothing there, deleteTree nothing there",
      "names in byte order: list 6: .hidden Z.txt b.txt caff.txt café.txt tree",
      "file: list failed, delete deleted, delete again nothing there",
      "file: deleteTree deleted",
      "accented file: delete deleted",
      "full directory: delete failed, list 2: one top.txt",
      "empty directory: delete deleted, delete deleted",
      "tree: deleteTree deleted, exists false, deleteTree again nothing there",
      "empty path: path cannot be empty",
      "dot path: path cannot end in . or ..",
      "dot-dot path: path cannot end in . or ..",
      "after refusals: list 1: inner",
      "odd name: deleteTree deleted",
      "remaining: list 2: .hidden caff.txt",
      "cleanup: deleteTree deleted, exists false",
      "",
    ].join("\n"));
    assert.deepEqual(readdirSync(work), []);
  }

  // Links and permissions, set up from here: `tool <function> <path>...`
  // prints what each call returns or throws.
  const toolSource = resolve(root, "tool.zs");
  writeFileSync(toolSource, `import console from "std/console";
import fs from "std/fs";
import process from "std/process";

function call(in name: String, in path: String): String throws String {
  if (name == "delete") return \`\${try fs.delete(path)}\`;
  if (name == "deleteTree") return \`\${try fs.deleteTree(path)}\`;
  let text = "";
  const names = try fs.list(path);
  for (const entry of names) { text = \`\${text}[\${entry}]\`; }
  return text;
}

// A path with a null byte in it can't be given as an argument.
function nullByte(): String {
  const bytes = Array<u8>(97, 0, 98);
  return match (attempt String.fromBytes(bytes)) {
    success(text) => text;
    failure(_) => "";
  };
}

function main(): i32 {
  const arguments = process.args();
  let index: usize = 1;
  while (index < arguments.length) {
    const path = arguments[index] == "<null byte>" ? nullByte() : copy arguments[index];
    match (attempt call(arguments[0], path)) {
      success(text) => console.log(text);
      failure(message) => console.log(\`error: \${message}\`);
    }
    index = index + 1;
  }
  return 0;
}
`);
  const tool = resolve(root, "tool");
  const toolBuild = spawnSync(driver, ["build", toolSource, tool], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(toolBuild.status, 0, toolBuild.stderr);
  const sanitizedTool = resolve(root, "tool-sanitized");
  const sanitizedToolBuild = spawnSync("clang", [
    ...strict, "-fsanitize=address,undefined", "-fno-sanitize-recover=all", `${tool}.c`, "-o", sanitizedTool,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedToolBuild.status, 0, sanitizedToolBuild.stderr);
  for (const executable of [tool, sanitizedTool]) {
    const area = mkdtempSync(resolve(root, "links-"));
    const call = (name: string, ...paths: string[]): string[] => {
      // Relative to the area, so that a mistake here cannot name a path outside it.
      assert.ok(paths.every((path) => !path.startsWith("/") && !path.includes("..")), paths.join(" "));
      const run = spawnSync(executable, [name, ...paths], { cwd: area, encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, run.stderr);
      return run.stdout.split("\n").slice(0, -1);
    };
    const exists = (path: string) => lstatSync(resolve(area, path), { throwIfNoEntry: false }) !== undefined;
    // A directory outside every tree deleted below, which links point to.
    const outside = resolve(area, "outside");
    mkdirSync(resolve(outside, "kept"), { recursive: true });
    writeFileSync(resolve(outside, "kept/file.txt"), "kept");
    writeFileSync(resolve(outside, "file.txt"), "kept");
    const outsideIsKept = () => {
      assert.deepEqual(readdirSync(outside).sort(), ["file.txt", "kept"]);
      assert.equal(readFileSync(resolve(outside, "kept/file.txt"), "utf8"), "kept");
      assert.equal(readFileSync(resolve(outside, "file.txt"), "utf8"), "kept");
    };

    // In a tree: links out of it by either kind of path, a loop, a dangling
    // link, and a link to a file go, and nothing they point to does.
    mkdirSync(resolve(area, "tree/inner"), { recursive: true });
    writeFileSync(resolve(area, "tree/inner/file.txt"), "gone");
    symlinkSync(outside, resolve(area, "tree/inner/absolute"));
    symlinkSync("../../outside", resolve(area, "tree/inner/relative"));
    symlinkSync("..", resolve(area, "tree/inner/loop"));
    symlinkSync("self", resolve(area, "tree/self"));
    symlinkSync("nowhere", resolve(area, "tree/dangling"));
    symlinkSync("../outside/file.txt", resolve(area, "tree/file-link"));
    assert.deepEqual(call("list", "tree", "tree/inner/relative"),
      ["[dangling][file-link][inner][self]", "[file.txt][kept]"]);
    assert.deepEqual(call("deleteTree", "tree"), ["true"]);
    assert.equal(exists("tree"), false);
    outsideIsKept();

    // The path itself names a link, with and without a trailing separator.
    for (const name of ["delete", "deleteTree"]) {
      symlinkSync("outside", resolve(area, "directory-link"));
      symlinkSync("outside", resolve(area, "slashed-link"));
      symlinkSync("nowhere", resolve(area, "dangling-link"));
      symlinkSync("loop-link", resolve(area, "loop-link"));
      assert.deepEqual(call(name, "directory-link", "slashed-link/", "dangling-link", "loop-link", "directory-link"),
        ["true", "true", "true", "true", "false"], name);
      assert.deepEqual(readdirSync(area), ["outside"]);
      outsideIsKept();
    }

    mkdirSync(resolve(area, "full"));
    writeFileSync(resolve(area, "full/file.txt"), "kept");
    assert.deepEqual(call("delete", "full"), ["error: Directory not empty"]);
    assert.equal(exists("full/file.txt"), true);
    for (const name of ["list", "delete", "deleteTree"]) {
      assert.deepEqual(call(name, "<null byte>"), ["error: path contains an embedded null byte"]);
    }
    assert.deepEqual(call("deleteTree", ""), ["error: path cannot be empty"]);
    assert.deepEqual(call("list", "", "full/file.txt"), ["error: No such file or directory", "error: Not a directory"]);

    // Root may write in a read-only directory.
    if (process.getuid?.() !== 0) {
      mkdirSync(resolve(area, "locked/inner"), { recursive: true });
      writeFileSync(resolve(area, "locked/file.txt"), "kept");
      chmodSync(resolve(area, "locked"), 0o555);
      try {
        assert.deepEqual(call("delete", "locked/file.txt", "locked/inner"), ["error: Permission denied", "error: Permission denied"]);
        assert.deepEqual(call("deleteTree", "locked/inner", "locked"), ["error: Permission denied", "error: Permission denied"]);
        assert.deepEqual(readdirSync(resolve(area, "locked")).sort(), ["file.txt", "inner"]);
      } finally {
        chmodSync(resolve(area, "locked"), 0o755);
      }
    }
  }

  // The check that refuses a filesystem's root, alone in a program that
  // deletes nothing: no root is ever passed to a function that deletes.
  const check = /^static [^\n]*\bint z_stage1_fs_is_root\(int directory\) \{\n[^]*?^\}\n/m.exec(readFileSync(`${tool}.c`, "utf8"))?.[0] ?? "";
  assert.notEqual(check, "");
  assert.doesNotMatch(check, /unlink|rmdir|remove|rename/);
  const checkProgram = resolve(root, "root-check");
  const checkBuild = spawnSync("clang", [...strict, "-", "-o", checkProgram], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    input: `#if !defined(__APPLE__)
#define _DEFAULT_SOURCE 1
#endif
#include <fcntl.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <sys/mount.h>
#endif
${check}
int main(int count, char **paths) {
  for (int index = 1; index < count; index += 1) {
    const int directory = open(paths[index], O_RDONLY | O_DIRECTORY);
    printf("%s %d\\n", paths[index], directory < 0 ? -2 : z_stage1_fs_is_root(directory));
    if (directory >= 0) (void)close(directory);
  }
  return 0;
}
`,
  });
  assert.equal(checkBuild.status, 0, checkBuild.stderr);
  // On macOS `/tmp/..` is `/private`, where the data volume joins the system one.
  const roots = ["/", "//", "/.", "/..", "/tmp/..", "/dev"];
  const ordinary = [root, `${root}/`, `${work}/..`, `${work}/.`];
  const checked = spawnSync(checkProgram, [...roots, ...ordinary], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(checked.status, 0, checked.stderr);
  assert.equal(checked.stdout, [...roots.map((path) => `${path} 1`), ...ordinary.map((path) => `${path} 0`), ""].join("\n"));
}, 300_000);

test("awaits channel receives natively", () => {
  const { directory, driver } = standaloneDriver();
  const strip = (output: string) => output.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  // Native only: a receive cancelled while it waits or after its item
  // arrived leaves the item in the channel.
  const cancelRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-channel-receive-cancel.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(cancelRun.status, 0, cancelRun.stderr);
  assert.equal(strip(cancelRun.stdout), [
    "after a waiting receive was cancelled: 7", "after an arrived receive was cancelled: 8", "",
  ].join("\n"));
  // Several receives share one channel while a worker sends and receives are
  // cancelled around them: each item arrives once, and `none` only after close.
  const raceRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-channel-receive-race.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(raceRun.status, 0, raceRun.stderr);
  assert.equal(strip(raceRun.stdout), [
    "received 3000, total 4501500, early nones 0", "received 2000, total 2001000, early nones 0",
    "after both were cancelled: 1 then 2, 0 taken", "",
  ].join("\n"));
  // The scheduler destroys those two receives newest first; destroyed in the
  // order they waited, their items still go back in send order.
  const raceEmit = spawnSync(driver, ["emit", resolve(projectRoot, "tests/fixtures/native-async-channel-receive-race.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(raceEmit.status, 0, raceEmit.stderr);
  const harness = resolve(directory, "channel-put-back-order.c");
  writeFileSync(harness, raceEmit.stdout.replace(/^int32_t main\(void\)/gm, "int32_t z_test_original_main(void)") + [
    "int main(void) {",
    "  Z___z_Channel_Endpoints_i32 endpoints = Z___z_Channel_Endpoints_i32_bounded(2);",
    "  Z_AsyncExecutor executor = {0};",
    "  z_stage1_async_executor_init_external(&executor);",
    "  Z_AsyncInvocation first = z_channel_i32_receive_start(&executor, endpoints.receiver_);",
    "  Z_AsyncInvocation second = z_channel_i32_receive_start(&executor, endpoints.receiver_);",
    "  z_stage1_async_enqueue(&executor, first.task);",
    "  z_stage1_async_enqueue(&executor, second.task);",
    "  while (z_stage1_async_run_one(&executor)) {}",
    "  Z___z_Channel_SyncSender_i32 send = Z___z_Channel_Sender_i32_sync(endpoints.sender_);",
    "  Z___z_Channel_SyncSender_i32_send(send, 1);",
    "  Z___z_Channel_SyncSender_i32_send(send, 2);",
    "  while (!first.task->completed || !second.task->completed) if (!z_stage1_async_drive_one(&executor)) abort();",
    "  first.destroy(first.task);",
    "  second.destroy(second.task);",
    "  Z___z_Channel_SyncReceiver_i32 receive = Z___z_Channel_Receiver_i32_sync(endpoints.receiver_);",
    "  Z___z_Option_i32 a = Z___z_Channel_SyncReceiver_i32_receive(receive);",
    "  Z___z_Option_i32 b = Z___z_Channel_SyncReceiver_i32_receive(receive);",
    "  printf(\"%d then %d\\n\", a.payload.some, b.payload.some);",
    "  Z___z_Channel_SyncSender_i32_deinit(&send);",
    "  Z___z_Channel_Sender_i32_deinit(&endpoints.sender_);",
    "  Z___z_Channel_SyncReceiver_i32_deinit(&receive);",
    "  z_stage1_async_executor_destroy_external(&executor);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const harnessProgram = resolve(directory, "channel-put-back-order");
  const harnessBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-pthread", "-fsanitize=address,undefined", "-fno-sanitize-recover=all",
    "-Wno-unused-function", harness, "-o", harnessProgram,
  ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
  assert.equal(harnessBuild.status, 0, harnessBuild.stderr);
  const harnessRun = spawnSync(harnessProgram, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(harnessRun.status, 0, harnessRun.stderr);
  assert.equal(harnessRun.stdout, "1 then 2\n");
  const header = 'import { Channel, ChannelClosed, Receiver, Sender } from "std/channel";\n';
  const cases: [string, string][] = [
    // Stage 0's check: one receive at a time on the unique endpoint.
    ["async function read(receiver: Receiver<i32>): void {\n  const pending = task receiver.receive();\n  await pending;\n}\n",
      ":3:40: error[Z0710]: a unique Receiver.receive operation must be awaited directly in the first channel tier"],
    ["async function read(receiver: Receiver<i32>): void {\n  const reading = async move (): Option<i32> => await receiver.receive();\n}\n",
      ":3:71: error[Z0700]: native `await receiver.receive()` cannot run in an expression-bodied closure yet"],
    ["async function write(sender: Sender<i32>): void {\n  const writing = async move (): Result<void, ChannelClosed<i32>> => attempt await sender.send(1);\n}\n",
      ":3:95: error[Z0700]: native `await sender.send(value)` cannot run in an expression-bodied closure yet"],
  ];
  cases.forEach(([source, expected], position) => {
    const input = resolve(directory, `channel-receive-boundary-${position}.zs`);
    writeFileSync(input, `${header}${source}function main(): i32 { return 0; }\n`);
    const check = spawnSync(driver, ["emit", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${input}${expected}`), check.stderr);
    assert.doesNotMatch(check.stderr, /internal compiler error/);
  });
  if (process.platform !== "darwin") return;
  // Under AppKit's run loop, an Objective-C block on the main queue answers
  // a `@thread(main)` function's receive, and a receive nobody answers is
  // cancelled while it waits. Every channel is released, also when the
  // delay has elapsed before the schedule call returns, so the block is made
  // inside `main` rather than from the run loop.
  const fixture = resolve(projectRoot, "tests/fixtures/native-async-channel-appkit.zs");
  const elapsed = resolve(directory, "channel-appkit-elapsed.zs");
  writeFileSync(elapsed, readFileSync(fixture, "utf8").replace("await delay(1);", "await delay(0);"));
  for (const [name, input] of [["channel-appkit", fixture], ["channel-appkit-elapsed", elapsed]]) {
    const program = resolve(directory, name);
    const built = spawnSync(driver, ["build", input, program], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(built.status, 0, built.stderr);
    const counted = resolve(directory, `${name}-counted.m`);
    writeFileSync(counted, countLiveChannels(readFileSync(`${program}.m`, "utf8")));
    const countedProgram = resolve(directory, `${name}-counted`);
    const compiled = spawnSync("clang", [
      "-x", "objective-c", "-fobjc-arc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
      "-fno-sanitize-recover=all", "-framework", "Foundation", "-framework", "AppKit", counted, "-o", countedProgram,
    ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(compiled.status, 0, compiled.stderr);
    for (const executable of [program, countedProgram]) {
      const run = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, `${executable}: ${run.stderr || run.signal}`);
      assert.equal(run.stdout, "answer 42\nrun returned\n");
    }
  }
}, 600_000);

test("awaits channel sends natively", () => {
  const strip = (output: string) => output.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  const { directory, driver } = standaloneDriver();
  // Native only: waiting sends, async or blocked synchronous ones, take freed
  // slots in the order they waited, and a send cancelled after a slot was
  // freed for it passes the slot to the next one. A spawned send keeps the
  // channel open until it completes.
  const orderRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-channel-send-order.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(orderRun.status, 0, orderRun.stderr);
  assert.equal(strip(orderRun.stdout), [
    "received zero", "received one", "received two", "received three", "received four",
    "received zero", "received two", "received none",
    "received zero", "received blocked",
    "received zero", "received sync", "received async",
    "received zero", "received async", "received sync",
    "received zero", "received one", "received none",
    "received zero", "received none", "",
  ].join("\n"));
  // Producers and cancelled sends race a worker's blocking receives, the
  // worker frees slots for sends main then cancels, and a worker's blocking
  // sends wait in line with producers that keep the channel full.
  const raceRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-channel-send-race.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(raceRun.status, 0, raceRun.stderr);
  assert.equal(strip(raceRun.stdout), [
    "received 3000, total 4501500, failures 0", "after cancelled wakes received 400, cancelled values 0, failures 0",
    "each blocking send waited behind at most the buffered value and one send per producer", "",
  ].join("\n"));
  // With no async sends at all, blocked synchronous sends still get freed
  // slots in the order they started waiting: each thread starts only once the
  // one before it is in the send queue.
  const syncEmit = spawnSync(driver, ["emit", resolve(projectRoot, "tests/fixtures/self-host-channel-sync.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(syncEmit.status, 0, syncEmit.stderr);
  const harness = resolve(directory, "channel-sync-send-order.c");
  writeFileSync(harness, syncEmit.stdout.replace(/^int32_t main\(void\)/gm, "int32_t z_test_original_main(void)") + [
    "#include <sched.h>",
    "static Z___z_Channel_SyncSender_i32 z_test_sender;",
    "static void *z_test_send(void *value) {",
    "  Z___z_Result_void___z_Channel_Closed_i32 sent = Z___z_Channel_SyncSender_i32_send(z_test_sender, (int32_t)(intptr_t)value);",
    "  return sent.tag == Z___z_Result_void___z_Channel_Closed_i32Tag_success ? NULL : value;",
    "}",
    "static size_t z_test_waiting(Z_ChannelStorage_i32 *s) {",
    "  size_t count = 0;",
    "  z_channel_i32_lock(s);",
    "  for (z_channel_i32_send_waiter *waiter = s->send_head; waiter != NULL; waiter = waiter->next) count += 1;",
    "  z_channel_i32_unlock(s);",
    "  return count;",
    "}",
    "int main(void) {",
    "  Z___z_Channel_Endpoints_i32 endpoints = Z___z_Channel_Endpoints_i32_bounded(1);",
    "  z_test_sender = Z___z_Channel_Sender_i32_sync(endpoints.sender_);",
    "  Z___z_Channel_SyncSender_i32_send(z_test_sender, 0);",
    "  pthread_t threads[3];",
    "  for (intptr_t index = 0; index < 3; index += 1) {",
    "    if (pthread_create(&threads[index], NULL, z_test_send, (void *)(index + 1)) != 0) abort();",
    "    while (z_test_waiting(endpoints.sender_.storage) < (size_t)(index + 1)) sched_yield();",
    "  }",
    "  Z___z_Channel_SyncReceiver_i32 receive = Z___z_Channel_Receiver_i32_sync(endpoints.receiver_);",
    "  for (int index = 0; index < 4; index += 1) printf(\"%d\\n\", Z___z_Channel_SyncReceiver_i32_receive(receive).payload.some);",
    "  for (int index = 0; index < 3; index += 1) {",
    "    void *failed = NULL;",
    "    if (pthread_join(threads[index], &failed) != 0 || failed != NULL) abort();",
    "  }",
    "  Z___z_Channel_SyncSender_i32_deinit(&z_test_sender);",
    "  Z___z_Channel_Sender_i32_deinit(&endpoints.sender_);",
    "  Z___z_Channel_SyncReceiver_i32_deinit(&receive);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  for (const sanitizer of ["address,undefined", "thread"]) {
    const harnessProgram = resolve(directory, `channel-sync-send-order-${sanitizer.replace(",", "-")}`);
    const harnessBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-pthread", `-fsanitize=${sanitizer}`, "-fno-sanitize-recover=all",
      "-Wno-unused-function", harness, "-o", harnessProgram,
    ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(harnessBuild.status, 0, harnessBuild.stderr);
    const harnessRun = spawnSync(harnessProgram, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(harnessRun.status, 0, harnessRun.stderr);
    assert.equal(harnessRun.stdout, "0\n1\n2\n3\n");
  }
}, 600_000);

test("checks calls to sleep and delay natively", () => {
  const { directory, driver } = standaloneDriver();
  const imports = 'import console from "std/console";\nimport { sleep, sleep as nap, delay } from "std/time";\n';
  const cases: [string, string][] = [
    // `sleep` blocks its thread: there is nothing to await.
    ["await sleep(1);", ":4:3: error: await requires an async call or Task value"],
    ["await nap(1);", ":4:3: error: await requires an async call or Task value"],
    ["match (attempt await sleep(1)) { success => {} failure(e) => {} }",
      ":4:18: error: await requires an async call or Task value"],
    ["delay(1);", ":4:8: error: async call requires `await` or `task`"],
    ["sleep();", ":4:3: error: sleep expects 1 argument(s), received 0"],
    ["await delay(1, 2);", ":4:9: error: delay expects 1 argument(s), received 2"],
    ['sleep("soon");', ":4:9: error: expected u64, found String"],
    ["sleep(-1);", ":4:9: error: integer literal -1 does not fit u64"],
    ["const pause: i64 = 1; await delay(pause);", ":4:37: error: expected u64, found i64"],
  ];
  cases.forEach(([statement, expected], position) => {
    const input = resolve(directory, `time-call-${position}.zs`);
    writeFileSync(input, `${imports}async function main(): i32 {\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${input}${expected}`), check.stderr);
  });
  const input = resolve(directory, "time-calls.zs");
  writeFileSync(input, `${imports}async function main(): i32 {\n  const pause: u64 = 1;\n  nap(pause);\n`
    + "  sleep(pause * 2);\n  await delay(pause);\n  console.log(\"done\");\n  return 0;\n}\n");
  const run = spawnSync(driver, ["run", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "done\n");
});

test("makes oneshot channels natively", () => {
  const { directory, driver } = standaloneDriver();
  const strip = (output: string) => output.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  // Native only: Stage 0 has no oneshot channel.
  const run = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-oneshot-channel.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(strip(run.stdout), [
    "sent then awaited 5, then none", "a worker sent 42, sent 1", "second send returned message 2",
    "received message 1", "every sender dropped: none", "receiver dropped: send returned 3",
    "blocking receive got 8, then none", "raced 100 values and 100 nones", "",
  ].join("\n"));
  // Two receives wait on one oneshot channel: its send hands the value to the
  // one that waited longest and wakes the other to the closed channel.
  const emitted = spawnSync(driver, ["emit", resolve(projectRoot, "tests/fixtures/native-oneshot-channel.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr);
  const harness = resolve(directory, "oneshot-hand-off.c");
  writeFileSync(harness, emitted.stdout.replace(/^int32_t main\(void\)/gm, "int32_t z_test_original_main(void)") + [
    "int main(void) {",
    "  Z___z_Channel_OneshotEndpoints_i32 endpoints = Z___z_Channel_OneshotEndpoints_i32_oneshot();",
    "  Z_AsyncExecutor executor = {0};",
    "  z_stage1_async_executor_init_external(&executor);",
    "  Z_AsyncInvocation first = z_channel_i32_receive_start(&executor, endpoints.receiver_);",
    "  Z_AsyncInvocation second = z_channel_i32_receive_start(&executor, endpoints.receiver_);",
    "  z_stage1_async_enqueue(&executor, first.task);",
    "  z_stage1_async_enqueue(&executor, second.task);",
    "  while (z_stage1_async_run_one(&executor)) {}",
    "  if (first.task->completed || second.task->completed) abort();",
    "  Z___z_Result_void___z_Channel_Closed_i32 sent = Z___z_Channel_OneshotSender_i32_send(endpoints.sender_, 7);",
    "  Z___z_Result_void___z_Channel_Closed_i32 again = Z___z_Channel_OneshotSender_i32_send(endpoints.sender_, 9);",
    "  while (!first.task->completed || !second.task->completed) if (!z_stage1_async_drive_one(&executor)) abort();",
    "  Z___z_Option_i32 a, b;",
    "  first.take_result(first.task, &a);",
    "  second.take_result(second.task, &b);",
    "  if (sent.tag != Z___z_Result_void___z_Channel_Closed_i32Tag_success) abort();",
    "  if (a.tag != Z___z_Option_i32Tag_some || b.tag != Z___z_Option_i32Tag_none) abort();",
    "  if (again.tag != Z___z_Result_void___z_Channel_Closed_i32Tag_failure) abort();",
    "  printf(\"first %d, second none, refused %d\\n\", a.payload.some, again.payload.failure.value_);",
    "  first.destroy(first.task);",
    "  second.destroy(second.task);",
    "  Z___z_Channel_OneshotSender_i32_deinit(&endpoints.sender_);",
    "  Z___z_Channel_Receiver_i32_deinit(&endpoints.receiver_);",
    "  z_stage1_async_executor_destroy_external(&executor);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const harnessProgram = resolve(directory, "oneshot-hand-off");
  const harnessBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-pthread", "-fsanitize=address,undefined", "-fno-sanitize-recover=all",
    "-Wno-unused-function", harness, "-o", harnessProgram,
  ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
  assert.equal(harnessBuild.status, 0, harnessBuild.stderr);
  const harnessRun = spawnSync(harnessProgram, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(harnessRun.status, 0, harnessRun.stderr);
  assert.equal(harnessRun.stdout, "first 7, second none, refused 9\n");
  const header = 'import { Channel, OneshotSender } from "std/channel";\n';
  const cases: [string, string][] = [
    ["function make(): void {\n  const { sender, receiver } = Channel<i32>.oneshot(1);\n}\n",
      ":3:52: error: Channel.oneshot expects no arguments, received 1"],
    ["function end(sender: OneshotSender<i32>): void {\n  sender.close();\n}\n",
      ':3:10: error: OneshotSender<i32> has no method "close"'],
    ["function give(sender: OneshotSender<String>, text: String): void {\n  const sent = attempt sender.send(text);\n}\n",
      ":3:36: error: sending an existing message owner requires an explicit move"],
    // The send is synchronous: there is nothing to await.
    ["async function give(sender: OneshotSender<i32>): void {\n  const sent = attempt await sender.send(1);\n}\n",
      ":3:24: error: await requires an async call or Task value"],
  ];
  cases.forEach(([source, expected], position) => {
    const input = resolve(directory, `oneshot-boundary-${position}.zs`);
    writeFileSync(input, `${header}${source}function main(): i32 { return 0; }\n`);
    const check = spawnSync(driver, ["emit", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${input}${expected}`), check.stderr);
    assert.doesNotMatch(check.stderr, /internal compiler error/);
  });
  if (process.platform !== "darwin") return;
  // An Objective-C completion block the main queue runs sends the value a
  // `@thread(main)` function awaits; both run on main. Every channel is
  // released, also when the delay has elapsed before the schedule call
  // returns, so the block is made inside `main` rather than from the run loop.
  const fixture = resolve(projectRoot, "tests/fixtures/native-oneshot-channel-appkit.zs");
  const elapsed = resolve(directory, "oneshot-appkit-elapsed.zs");
  writeFileSync(elapsed, readFileSync(fixture, "utf8").replace("await delay(1);", "await delay(0);"));
  for (const [name, input] of [["oneshot-appkit", fixture], ["oneshot-appkit-elapsed", elapsed]]) {
    const program = resolve(directory, name);
    const built = spawnSync(driver, ["build", input, program], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(built.status, 0, built.stderr);
    const counted = resolve(directory, `${name}-counted.m`);
    writeFileSync(counted, countLiveChannels(readFileSync(`${program}.m`, "utf8")));
    const countedProgram = resolve(directory, `${name}-counted`);
    const compiled = spawnSync("clang", [
      "-x", "objective-c", "-fobjc-arc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
      "-fno-sanitize-recover=all", "-framework", "Foundation", "-framework", "AppKit", counted, "-o", countedProgram,
    ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(compiled.status, 0, compiled.stderr);
    for (const executable of [program, countedProgram]) {
      const appRun = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
      assert.equal(appRun.status, 0, `${executable}: ${appRun.stderr || appRun.signal}`);
      assert.equal(appRun.stdout, "the completion block sent 42\nanswer 42\nrun returned\n");
    }
  }
}, 600_000);

test("waits in Apple's main run loop when a program imports foreign code", () => {
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  // With no AppKit loop, a main-queue block and a main-run-loop timer send
  // the values main awaits; a delay and a worker's hop and send still wake
  // it.
  const program = resolve(directory, "main-run-loop-wait");
  const built = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-main-run-loop-wait.zs"), program], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(built.status, 0, built.stderr);
  const sanitized = resolve(directory, "main-run-loop-wait-sanitized");
  const compiled = spawnSync("clang", [
    "-x", "objective-c", "-fobjc-arc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", "-framework", "Foundation", "-framework", "AppKit", `${program}.m`, "-o", sanitized,
  ], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
  assert.equal(compiled.status, 0, compiled.stderr);
  for (const executable of [program, sanitized]) {
    const run = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "main queue sent 42\nrun-loop timer sent 7\nworker sent 9\n");
  }
  // When a delay is main's only wait, a queued main-queue block runs before
  // the delay ends; one queued after main's last wait never runs.
  const delayRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-main-run-loop-delay.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(delayRun.status, 0, delayRun.stderr);
  assert.equal(delayRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "main-queue block ran\ndelay done\n");
  // A scope dropped on main joins in the run loop, where the main-queue
  // drain a worker's hop queued runs main's executor inside the join's own
  // wait. It ends as the same program without a foreign import does.
  const hopDrop = resolve(directory, "main-run-loop-hop-drop.zs");
  writeFileSync(hopDrop, 'import AppKit from "AppKit/AppKit.h";\n'
    + readFileSync(resolve(projectRoot, "tests/fixtures/native-taskscope-drop-main-hop.zs"), "utf8"));
  const hopDropRun = spawnSync(driver, ["run", hopDrop], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(hopDropRun.status, 0, hopDropRun.stderr);
  assert.equal(hopDropRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "dropping with a hop queued", "worker hopped to main", "dropped",
    "dropping the waiter", "worker hopped to main", "short job got 7", "late job ran", "",
  ].join("\n"));
  // A program without foreign imports cannot put work on the main queue, and
  // its executor waits as before.
  const pure = resolve(directory, "main-run-loop-pure.zs");
  writeFileSync(pure, 'import { delay } from "std/time";\nasync function main(): i32 {\n  await delay(1);\n  return 0;\n}\n');
  const pureEmit = spawnSync(driver, ["emit", pure], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(pureEmit.status, 0, pureEmit.stderr);
  assert.doesNotMatch(pureEmit.stdout, /CoreFoundation|CFRunLoop/);
  // The object file links CoreFoundation itself: a C consumer of a static
  // library whose scope waits on main for a worker needs no framework flag.
  const library = resolve(directory, "main-run-loop-library");
  mkdirSync(library, { recursive: true });
  writeFileSync(resolve(library, "answer.h"), "static inline int answer_value(void) { return 42; }\n");
  writeFileSync(resolve(library, "library.zs"), [
    'import native from "./answer.h";', 'import { TaskScope } from "std/async";', 'import { thread } from "std/thread";',
    "@abi(c)", "export function z_lib_answer(): i32 {", "  const tasks = new TaskScope();",
    "  tasks.schedule(thread.main, async move (): void => {",
    "    const worker = thread.spawn((): i32 => native.answer_value());",
    "    const answer = await worker;", "    if (answer != 42) return;", "  });",
    "  return native.answer_value();", "}", "",
  ].join("\n"));
  writeFileSync(resolve(library, "z.json"), JSON.stringify({ target: { kind: "static-library", name: "answers", entry: "library.zs" } }));
  const libraryBuild = spawnSync(driver, ["build", library], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(libraryBuild.status, 0, libraryBuild.stderr);
  const consumer = resolve(library, "consumer.c");
  writeFileSync(consumer, [
    '#include "answers.h"', "#include <stddef.h>",
    "static bool on_main(void *context) { (void)context; return true; }", "int main(void) {",
    "  if (answers_runtime_initialize(NULL) != ANSWERS_RUNTIME_INVALID_CONFIG) return 4;",
    "  const answers_runtime_config config = { .is_main_thread = on_main };",
    "  if (answers_runtime_initialize(&config) != ANSWERS_RUNTIME_OK) return 1;",
    "  const int answer = z_lib_answer();",
    "  if (answers_runtime_shutdown() != ANSWERS_RUNTIME_OK) return 2;",
    "  return answer == 42 ? 0 : 3;", "}", "",
  ].join("\n"));
  const consumerProgram = resolve(library, "consumer");
  const consumerBuild = spawnSync("clang", ["-Wall", "-Wextra", "-Werror", "-I", resolve(library, "build"), consumer,
    resolve(library, "build/libanswers.a"), "-o", consumerProgram], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
  assert.equal(consumerBuild.status, 0, consumerBuild.stderr);
  const consumerRun = spawnSync(consumerProgram, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(consumerRun.status, 0, consumerRun.stderr || String(consumerRun.signal));
}, 600_000);

// With no project path, a dependency two levels up resolves from the working
// directory: "../.." must not collapse to one level.
test("resolves a dependency two levels up from the working directory through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const shelf = resolve(directory, "packages", "shelf");
  const project = resolve(directory, "examples", "minimal");
  mkdirSync(resolve(shelf, "src"), { recursive: true });
  mkdirSync(project, { recursive: true });
  writeFileSync(resolve(shelf, "src", "shelf.zs"), "export function count(): i32 { return 3; }\n");
  writeFileSync(resolve(shelf, "z.json"), `${JSON.stringify({
    package: { name: "shelf", version: "0.1.0" },
    library: { entry: "src/shelf.zs" },
  }, null, 2)}\n`);
  writeFileSync(resolve(project, "main.zs"), 'import { count } from "shelf";\nfunction main(): i32 { return count(); }\n');
  writeFileSync(resolve(project, "z.json"), `${JSON.stringify({
    dependencies: { shelf: { path: "../../packages/shelf" } },
    target: { name: "minimal", entry: "main.zs" },
  }, null, 2)}\n`);
  const check = spawnSync(driver, ["check"], { cwd: project, encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(check.status, 0, check.stderr);
}, 120_000);

test("runs native-only fixtures and reports tier limits through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  // A move of one local leaves another scope's local of the same name to its own cleanup.
  const repeatedRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-repeated-local-cleanup.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(repeatedRun.status, 0, repeatedRun.stderr);
  assert.equal(repeatedRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "box 1", "released 1", "took box 2", "released 2",
    "box 3 box 4", "released 4", "released 3", "took box 5", "released 5", "box 6", "released 6",
    "took box 8", "released 8", "box 7", "released 7", "",
  ].join("\n"));
  // `copy` of a class reference, an Option of one, a Weak, a function value,
  // or a sending channel endpoint shares it, as assignment does, alone or
  // inside a struct, Array, or generic T: Stage 0 rejects these copies.
  const copySharedRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-copy-shared-values.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(copySharedRun.status, 0, copySharedRun.stderr);
  assert.equal(copySharedRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "class true true 1", "struct true held", "generic true held", "spread true spread", "shared true true 9",
    "array 2 true true", "",
  ].join("\n"));
  // A receiving endpoint has one owner, so it still cannot be copied.
  const copyReceiver = resolve(directory, "copy-receiver.zs");
  writeFileSync(copyReceiver, [
    'import { Channel } from "std/channel";',
    "function main(): i32 {",
    "  const { sender, receiver } = Channel<i32>.bounded(1);",
    "  const shared = copy sender;",
    "  const twin = copy receiver;",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const copyReceiverCheck = spawnSync(driver, ["check", copyReceiver], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(copyReceiverCheck.status, 1, copyReceiverCheck.stderr);
  assert.ok(copyReceiverCheck.stderr.includes(
    `${copyReceiver}:5:16: error: type Receiver<i32> cannot be explicitly copied`,
  ), copyReceiverCheck.stderr);
  // A member of a class a call or `new` made reads as a named class's member
  // does, to the end of the statement, and destructuring a class reads its
  // fields without consuming it. Stage 0 rejects both.
  const classFieldRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-class-field-reads.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(classFieldRun.status, 0, classFieldRun.stderr);
  assert.equal(classFieldRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "member 1 7 4 t5 2 true 2 3", "t6", "borrowed t7 2 9", "conditions 3 4 false 0", "named true 10 t10",
    "temporary 11 2", "copy t10 true t10", "more 13 t13 3", "",
  ].join("\n"));
  // An owned field leaves a class only as a copy, a class's fields are never
  // moved out, and a temporary is not a place to assign into.
  for (const [name, statement, expected] of [
    ["class-field-owned", "const title = make().title;", "5:24: error[Z0204]: cannot move an ownership-bearing field or element out of its owner"],
    ["class-destructure-owned", "const { title } = make();", '5:11: error[Z0220]: destructuring owned field "title" of class Holder requires explicit copy'],
    ["class-destructure-move", "const { box } = move make();", "5:19: error[Z0220]: cannot move fields out of class Holder, which is shared; destructure it without move, or with copy"],
    ["class-temporary-assign", "make().box.n = 5;", "5:7: error: a cleanup-bearing temporary must be bound before borrowing one of its members"],
  ]) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, [
      "class Box { n: i32; }",
      "class Holder { box: Box; title: String; }",
      'function make(): Holder { return new Holder({ box: new Box({ n: 1 }), title: "t" }); }',
      "function main(): i32 {",
      `  ${statement}`,
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}`), check.stderr);
  }
  // A consuming receiver (`move this`, `Receiver.sync`, `freeze`) and the
  // value Arena.create stores are owned uses, as in Stage 0: neither comes
  // out of a field, an element, or a borrowed binding.
  const fieldMove = "error[Z0204]: cannot move an ownership-bearing field or element out of its owner";
  const consumers = [
    'import { Arena } from "std/memory";',
    'import { Channel, Receiver } from "std/channel";',
    "struct Token { name: String; function consume(move this): String { return this.name; } }",
    "struct Holder { token: Token; label: String; }",
    "struct Bag { items: Array<String>; }",
    "struct Item { value: i32; }",
    "struct Link { item: view Item; name: String; }",
    "struct Linked { link: Link; label: String; }",
  ];
  for (const [name, statements, expected] of [
    ["endpoints-field-sync", ["const gates = Channel<i32>.bounded(4);", "const blocking = gates.receiver.sync();"],
      `11:26: ${fieldMove}`],
    ["struct-field-move-this", ['const holder = Holder({ token: Token({ name: "a" }), label: "b" });',
      "const name = holder.token.consume();"], `11:23: ${fieldMove}`],
    ["element-move-this", ['const tokens = [Token({ name: "a" })];', "const name = tokens[0].consume();"],
      `11:22: ${fieldMove}`],
    ["field-freeze", ["let bag = Bag({ items: Array<String>() });", "const frozen = bag.items.freeze();"],
      `11:22: ${fieldMove}`],
    ["arena-create-field", ["let arena = Arena();", "const item = arena.create(Item({ value: 1 }));",
      'const linked = Linked({ link: Link({ item, name: "n" }), label: "l" });', "const stored = arena.create(linked.link);"],
      `13:38: ${fieldMove}`],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, [...consumers, "function main(): i32 {", ...statements.map((line) => `  ${line}`),
      "  return 0;", "}", ""].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}`), check.stderr);
  }
  const borrowedSync = resolve(directory, "borrowed-receiver-sync.zs");
  writeFileSync(borrowedSync, [...consumers,
    "function drain(in receiver: Receiver<i32>): void { const blocking = receiver.sync(); }",
    "function main(): i32 { return 0; }", ""].join("\n"));
  const borrowedSyncCheck = spawnSync(driver, ["check", borrowedSync], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(borrowedSyncCheck.status, 1, borrowedSyncCheck.stderr);
  assert.ok(borrowedSyncCheck.stderr.includes(`${borrowedSync}:9:69: error: cannot move borrowed parameter "receiver"`),
    borrowedSyncCheck.stderr);
  // An owned local holding Arena views moves into that Arena (the arena
  // fixtures run it), not elsewhere; a match payload or a collection being
  // iterated does not move at all.
  for (const [name, statements, expected] of [
    ["arena-view-bearing-move", ['const links = Array<Link>(Link({ item, name: "n" }));', "const moved = move links;"],
      '14:22: error: view-bearing value "links" can only move into the Arena that owns its views'],
    ["arena-create-match-payload", ['const pending = Stored.link(Link({ item, name: "n" }));', "const stored = arena.create(pending);",
      "match (in stored) { link(inner) => { const again = arena.create(inner); } empty => {} }"],
      '15:67: error: cannot move borrowed match binding "inner"'],
    ["arena-create-iterated", ['const links = Array<Link>(Link({ item, name: "n" }));',
      "for (const link of links) { const again = arena.create(links); }"], "14:58: error: cannot move borrowed"],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, [...consumers, "enum Stored { link Link, empty }", "function main(): i32 {", "  let arena = Arena();",
      "  const item = arena.create(Item({ value: 1 }));", ...statements.map((line) => `  ${line}`), "  return 0;", "}", ""].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}`), check.stderr);
  }
  // A named endpoint and a `move this` receiver's only owned field still move.
  const ownedConsumers = resolve(directory, "owned-consumers.zs");
  writeFileSync(ownedConsumers, [...consumers,
    "struct Wrapper { token: Token; function unwrap(move this): String { return this.token.consume(); } }",
    "function main(): i32 {",
    "  const { sender, receiver } = Channel<i32>.bounded(4);",
    "  const blocking = receiver.sync();",
    "  const sending = sender.sync();",
    "  attempt sending.send(7);",
    '  const wrapper = Wrapper({ token: Token({ name: "inner" }) });',
    "  const name = wrapper.unwrap();",
    '  if (name != "inner") return 2;',
    "  return match (blocking.receive()) { some(value) => value - 7; none => 1; };",
    "}", ""].join("\n"));
  const ownedConsumersRun = spawnSync(driver, ["run", ownedConsumers], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(ownedConsumersRun.status, 0, ownedConsumersRun.stderr);
  // A generic result instantiated as void has no storage, and returning it
  // runs it. Stage 0 cannot infer R = void.
  const voidResultsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-void-results.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(voidResultsRun.status, 0, voidResultsRun.stderr);
  assert.equal(voidResultsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "enter void", "void body", "leave void", "enter i32", "leave i32", "enter explicit", "block body",
    "leave explicit", "direct", "within", "note", "note", "value 7 8 kept 0", "",
  ].join("\n"));
  // A value a loop body moves, and does not assign again before the body ends
  // or continues, is moved where the next iteration starts, its condition
  // included. A `break` takes its state to the loop's exit instead of the
  // next statement. Stage 0 reports each of these.
  for (const [name, body, expected] of [
    ["loop-moves-receiver", ["const { sender, receiver } = Channel<i32>.bounded(4);", "let count = 0;",
      "while (count < 2) {", "  drain(receiver);", "  count = count + 1;", "}"], "10:11"],
    ["loop-moves-string", ['const text = "owned";', "let count = 0;", "while (count < 2) {", "  take(text);",
      "  count = count + 1;", "}"], "10:10"],
    ["for-moves-string", ['const text = "owned";', "const values = [1, 2];", "for (const value of values) {",
      "  take(text);", "}"], "10:10"],
    ["continue-moves-string", ['let text = "owned";', "let count = 0;", "while (count < 2) {",
      "  count = count + 1;", "  if (count == 1) {", "    take(text);", "    continue;", "  }",
      '  text = "again";', "}"], "12:12"],
    ["loop-syncs-receiver", ["const { sender, receiver } = Channel<i32>.bounded(4);", "let count = 0;",
      "while (count < 2) {", "  const blocking = receiver.sync();", "  count = count + 1;", "}"], "10:22"],
    ["condition-moves-string", ['const text = "owned";', "while (consume(text)) {}"], "8:18"],
    ["loop-value-moves-string", ['const text = "owned";', "let count = 0;", "const found = while (count < 3) {",
      "  count = count + 1;", "  if (count == 5) {", "    select count;", "  }", "  take(text);", "} else {",
      "  select 0;", "};"], "14:10"],
    ["break-moves-string", ['const text = "owned";', "let count = 0;", "while (count < 3) {",
      "  count = count + 1;", "  if (count == 2) {", "    take(text);", "    break;", "  }", "}", "take(text);"],
      "16:8"],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, [
      'import { Channel, Receiver } from "std/channel";',
      "function take(text: String): void {}",
      "function drain(receiver: Receiver<i32>): void {}",
      "function consume(text: String): boolean { return false; }",
      "function inspect(in text: String): void {}",
      "function main(): i32 {",
      ...body.map((line) => `  ${line}`),
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, `${name}\n${check.stderr}`);
    const variable = name.includes("receiver") ? "receiver" : "text";
    assert.ok(check.stderr.includes(
      `${file}:${expected}: error[Z0202]: value "${variable}" may have been moved on another control-flow path`,
    ), `${name}\n${check.stderr}`);
  }
  // A value reassigned before the next iteration, copied, or moved only on a
  // path that leaves the loop is not moved there, and is dropped once.
  const loopMovesProgram = resolve(directory, "loop-moves");
  const loopMovesBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-loop-moves.zs"),
    loopMovesProgram], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(loopMovesBuild.status, 0, loopMovesBuild.stderr);
  const sanitizedLoopMoves = resolve(directory, "loop-moves-sanitized");
  const sanitizedLoopMovesBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${loopMovesProgram}.c`, "-o", sanitizedLoopMoves,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedLoopMovesBuild.status, 0, sanitizedLoopMovesBuild.stderr);
  for (const program of [loopMovesProgram, sanitizedLoopMoves]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "68 relabeled\n");
  }
  // A parameter or field still cannot hold void, declared or through a type
  // argument, as in Stage 0.
  for (const [name, lines, expected] of [
    ["void-generic-parameter", ["function id<T>(value: T): T {", "  return value;", "}", "function f(): void {}",
      "function main(): i32 {", "  id(f());", "  return 0;", "}"], "6:7"],
    ["void-generic-field", ["struct Cell<T> {", "  value: T;", "}", "function hold(cell: Cell<void>): void {}",
      "function main(): i32 {", "  return 0;", "}"], "4:21"],
    ["void-parameter", ["function take(value: void): void {}", "function main(): i32 {", "  return 0;", "}"], "1:22"],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, [...lines, ""].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}: error: void is not a value type`), check.stderr);
  }
  // A void expression closure runs its body as a statement.
  const voidClosureRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-void-expression-closure.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(voidClosureRun.status, 0, voidClosureRun.stderr);
  assert.equal(voidClosureRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "applied\nannounced\n");
  // A match value runs as, or in, a synchronous closure's expression body.
  // Stage 0 runs a match only as the direct value of a statement.
  const closureMatchRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-closure-match-body.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(closureMatchRun.status, 0, closureMatchRun.stderr);
  assert.equal(closureMatchRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "value", "waiting: not ready", "0 8", "state sized 2", "12 -1", "named", "announce plain", "announce 5",
    "require 6", "negative", "",
  ].join("\n"));
  // An asynchronous closure's expression body has no statement to run it in.
  const asyncClosureMatch = resolve(directory, "async-closure-match.zs");
  writeFileSync(asyncClosureMatch, [
    "enum Kind {",
    "  plain,",
    "  sized i32,",
    "}",
    "async function main(): i32 {",
    "  const kind = Kind.plain;",
    "  const read = async move (): i32 => match (kind) {",
    "    plain => 0;",
    "    sized(n) => n;",
    "  };",
    "  return await read();",
    "}",
    "",
  ].join("\n"));
  const asyncClosureMatchBuild = spawnSync(driver, ["build", asyncClosureMatch, resolve(directory, "async-closure-match")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(asyncClosureMatchBuild.status, 1, asyncClosureMatchBuild.stderr);
  assert.ok(asyncClosureMatchBuild.stderr.includes(
    `${asyncClosureMatch}:7:38: error[Z1000]: a match value is not executable here in the native compiler yet`,
  ), asyncClosureMatchBuild.stderr);
  // A closure lowered as a block inside an expression closure keeps its
  // captures: the outer closure forwards them. Stage 0 refuses closures in
  // struct literals.
  const nestedBlockRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-nested-block-closure-captures.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(nestedBlockRun.status, 0, nestedBlockRun.stderr);
  assert.equal(nestedBlockRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "direct 7", "ordered 7 7", "param 8", "deep 9", "blocky 10", "try 7", "shadow parameter", "owned 7 7 owned 7 7",
    "borrowing 7", "",
  ].join("\n"));
  // A class field holds a TaskScope; work scheduled from main may capture a
  // callable that runs on main; a placed block lends the scope on; a
  // TaskControl may be discarded.
  const appSchedulingRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-taskscope-app-scheduling.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(appSchedulingRun.status, 0, appSchedulingRun.stderr);
  assert.equal(appSchedulingRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "held job ran\nowned job ran\nowned accepted\nAda\nfailed: no such user\n");
  // Dropping a TaskScope's last reference cancels and joins it: the slow jobs
  // would outlast the timeout, so finishing proves each drop cancelled them.
  const dropRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-taskscope-drop.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(dropRun.status, 0, dropRun.stderr);
  assert.equal(dropRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "quick job ran", "dropping a local scope", "local dropped",
    "dropping a holder", "holder dropped",
    "idle job ran", "dropping an idle scope", "idle dropped",
    "control accepted", "dropping a scope with a control kept", "nothing left to cancel", "",
  ].join("\n"));
  // With a hop to a `@thread(main)` function, main's scopes share its one
  // executor: a drop waits by running it, so a worker's queued hop to main
  // runs instead of hanging, and a drop from inside main-thread work does not
  // wait.
  const mainHopDropRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-taskscope-drop-main-hop.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(mainHopDropRun.status, 0, mainHopDropRun.stderr);
  assert.equal(mainHopDropRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "dropping with a hop queued", "worker hopped to main", "dropped",
    "dropping the waiter", "worker hopped to main", "short job got 7", "late job ran", "",
  ].join("\n"));
  // A loop the program hands the main thread to runs main's work: a Win32
  // message loop on Windows, a loop calling thread.drainMain() elsewhere.
  const hostLoopRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-main-host-loop.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(hostLoopRun.status, 0, hostLoopRun.stderr);
  assert.equal(hostLoopRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "worker hopped to main", "nested drain returned", "worker got 7", "delay fired", "host loop returned", "",
  ].join("\n"));
  // Each part of the async runtime brings its own types and system headers.
  for (const alone of ["native-main-drain-alone", "native-thread-await-alone", "native-delay-alone"]) {
    const fixture = resolve(projectRoot, "tests/fixtures", alone);
    const run = spawnSync(driver, ["run", `${fixture}.zs`], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${fixture}.txt`, "utf8"));
  }
  if (process.platform === "darwin") {
    // Under AppKit's run loop, including a scope dropped by its own job while
    // a run-loop wake drives the scope's executor.
    const appKitDropRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-taskscope-drop-appkit.zs")], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(appKitDropRun.status, 0, appKitDropRun.stderr);
    assert.equal(appKitDropRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
      "dropping a scope with a pending job", "dropped", "short job got 7", "late job ran",
      "stopping", "run returned", "",
    ].join("\n"));
  }
  // A TaskControl read or cancelled where a call returned it is released at
  // the end of its statement (each leaked before).
  const controlTemporariesProgram = resolve(directory, "taskcontrol-temporaries");
  const controlTemporariesBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-taskcontrol-temporaries.zs"), controlTemporariesProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(controlTemporariesBuild.status, 0, controlTemporariesBuild.stderr);
  const sanitizedControlTemporaries = resolve(directory, "taskcontrol-temporaries-sanitized");
  const sanitizedControlTemporariesBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${controlTemporariesProgram}.c`, "-o", sanitizedControlTemporaries,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedControlTemporariesBuild.status, 0, sanitizedControlTemporariesBuild.stderr);
  for (const program of [controlTemporariesProgram, sanitizedControlTemporaries]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "read job ran", "accepted", "helper job ran", "helper accepted", "cancel asked",
      "flag job ran", "not flagged", "nested accepted", "nested job ran", "",
    ].join("\n"));
  }
  // A callable bound to the submitting executor still may not be captured.
  const localCallableCapture = resolve(directory, "local-callable-capture.zs");
  writeFileSync(localCallableCapture, [
    'import { TaskScope } from "std/async";',
    'import { thread } from "std/thread";',
    "@thread(main)",
    "function spawnIn(tasks: TaskScope, work: async () => void): void {",
    "  tasks.schedule(thread.main, async move (): void => await work());",
    "}",
    "function main(): i32 { return 0; }",
    "",
  ].join("\n"));
  const localCallableCheck = spawnSync(driver, ["check", localCallableCapture], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(localCallableCheck.status, 1, localCallableCheck.stderr);
  assert.ok(localCallableCheck.stderr.includes(
    `${localCallableCapture}:5:31: error[Z0704]: capture "work" of type async () => void cannot cross to the scope executor`,
  ), localCallableCheck.stderr);
  // A function that cannot fail widens to its type plus `throws E`; Stage 0
  // requires the exact type.
  const wideningRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-throwing-function-widening/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(wideningRun.status, 0, wideningRun.stderr);
  assert.equal(wideningRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "sink", "plain", "element", "field", "made", "plain", "captured 5", "plain", "captured 5", "captured 5",
    "plain", "element", "sink", "registered 2", "ping", "twice 8 imported 12", "thrice 12",
    "plain", "ping", "captured 5", "ping", "failures 0", "",
  ].join("\n"));
  // A bare value for an optional field is referenced once: nothing outlives the
  // struct that holds it, and nothing is released early.
  const optionalFields = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-optional-field-references.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(optionalFields.status, 0, optionalFields.stderr);
  assert.equal(optionalFields.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "holds owned", "released owned", "holds borrowed", "released borrowed", "holds local", "released local",
    "holds made", "released made", "holds copied", "released copied", "holds option", "released option",
    "holds shared", "released shared", "holds a pair", "released right", "released left",
    "holds an array", "released second", "released first", "work 4", "released work", "holds risky", "released risky", "",
  ].join("\n"));
  // What a call, a loop, or a match uses stays alive when the code it runs
  // replaces the field it came from: each "freed" line follows the last use.
  const heldObjects = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-held-objects.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(heldObjects.status, 0, heldObjects.stderr);
  assert.equal(heldObjects.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-held-objects.txt"), "utf8"));
  // So does what an awaited call or a task is lent, until that is done. An
  // element that owns something is lent where it is, and released once.
  const heldAwaits = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-held-awaits.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(heldAwaits.status, 0, heldAwaits.stderr);
  assert.equal(heldAwaits.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-held-awaits.txt"), "utf8"));
  // A worker's arrow body and a `withLock` one make and release what they lend.
  const arrowTemporaries = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-arrow-temporaries.zs")], {
    encoding: "utf8", timeout: 60_000,
  });
  assert.equal(arrowTemporaries.status, 0, arrowTemporaries.stderr);
  assert.equal(arrowTemporaries.stdout.replace(/^(?:compiled|cache hit).*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-arrow-temporaries.txt"), "utf8"));
  // Two names for one object: a change through one of them is fine once nothing
  // uses what the other is reading.
  const readAndChanged = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-changes-while-reading.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(readAndChanged.status, 0, readAndChanged.stderr);
  assert.equal(readAndChanged.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-changes-while-reading.txt"), "utf8"));
  // The same for a value found in a map, which a call may get a copy of while
  // it changes that map.
  const foundAndChanged = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-found-values.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(foundAndChanged.status, 0, foundAndChanged.stderr);
  assert.equal(foundAndChanged.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-found-values.txt"), "utf8"));
  // Before that it would leave a freed value, so the program stops there and
  // names both lines.
  const changeWhileReading = [
    'import console from "std/console";',
    'import { delay } from "std/time"; import { Generator } from "std/iteration"; import { Map } from "std/collections";',
    "function text(n: i32): String { return `text ${n}, long enough to be on the heap`; }",
    "struct Row { cells: Array<String>;",
    "  function show(app: App): void {",
    "    for (const cell of this.cells) { wipe(app); console.log(cell); } }",
    "  function take(inout this, in other: Row): void {",
    "    this.cells.clear(); console.log(other.cells[0]); } }",
    "class App { rows: Array<Row>; lines: Array<String>; last: Option<String>; function more(inout this): void { this.lines.push(text(9)); }",
    "  function clear(inout this): void { this.lines.clear(); this.last = Option.none; }",
    "  function wipe(inout this): void { this.rows[0].cells.clear(); }",
    "  function grow(inout this): void { while (this.rows.length < 64) { this.rows.push(Row({ cells: Array<String>() })); } } }",
    "function clear(app: App): void { let changed = app; changed.clear(); }",
    "function wipe(app: App): void { let changed = app; changed.wipe(); }",
    "function made(): App { return new App({ rows: Array<Row>(Row({ cells: Array<String>(text(1), text(2)) })),",
    "  lines: Array<String>(text(3), text(4)), last: Option.some(text(5)) }); }",
    "function print(in line: String, app: App): void { clear(app); console.log(line); }",
    "async function size(in line: String): usize { await delay(5); return line.byteLength; }",
    "async function clearSoon(app: App): void { await delay(1); clear(app); }",
  ].join("\n");
  const table = [
    "class Table { rows: Map<String, Row>; function empty(inout this, yes: boolean): void { if (yes) { this.rows.clear(); } }",
    "  function put(inout this, cell: String): void { this.rows.clear(); console.log(cell); } }",
    'function filled(): Table { let rows = Map<String, Row>(); rows.set("a", Row({ cells: Array<String>(text(1)) })); return new Table({ rows }); }',
  ].join("\n");
  const stopped: [string, string, RegExp][] = [
    ["found-value", `${table}\n`
      + 'function both(left: Table, right: Table): void { let other = right; match (left.rows.get("a")) { some(row) => { other.empty(true); console.log(row.cells[0]); } none => {} } }\n'
      + "function main(): i32 { const table = filled(); both(table, table); return 0; }",
      /main\.zs:20: this changes "rows", which the match at main\.zs:23 is still reading/],
    ["found-value-copied-late", `${table}\n`
      + 'function both(left: Table, right: Table): void { let other = right; match (left.rows.get("a")) { some(row) => { other.empty(true); other.put(copy row.cells[0]); } none => {} } }\n'
      + "function main(): i32 { const table = filled(); both(table, table); return 0; }",
      /main\.zs:20: this changes "rows", which the match at main\.zs:23 is still reading/],
    ["found-value-used-again", `${table}\n`
      + 'function both(left: Table, right: Table): void { let other = right; match (left.rows.get("a")) { some(row) => { other.empty(false); other.put(copy row.cells[0]); console.log(row.cells[0]); } none => {} } }\n'
      + "function main(): i32 { const table = filled(); both(table, table); return 0; }",
      /main\.zs:21: this changes "rows", which the match at main\.zs:23 is still reading/],
    ["loop", "function main(): i32 { const app = made(); for (const line of app.lines) { clear(app); console.log(line); } return 0; }",
      /main\.zs:10: this changes "lines", which the loop at main\.zs:20 is still reading/],
    ["match", "function main(): i32 { const app = made(); match (in app.last) { some(held) => { clear(app); console.log(held); } none => {} } return 0; }",
      /main\.zs:10: this changes "last", which the match at main\.zs:20 is still reading/],
    ["call", "function both(left: App, right: App): void { print(left.lines[1], right); }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:10: this changes "lines", which the call at main\.zs:20 is still reading/],
    ["method-of-an-element", "function main(): i32 { const app = made(); app.rows[0].show(app); return 0; }",
      /main\.zs:11: this changes "(rows|cells)", which the call at main\.zs:20 is still reading/],
    ["grown-list", "function main(): i32 { const app = made(); for (const cell of app.rows[0].cells) { let changed = app; changed.grow(); console.log(cell); } return 0; }",
      /main\.zs:12: this changes "rows", which the loop at main\.zs:20 is still reading/],
    ["one-item-lent-twice", "function take(left: App, right: App): void { let first = left; first.rows[0].take(right.rows[0]); }\n"
      + "function main(): i32 { const app = made(); take(app, app); return 0; }",
      /main\.zs:8: this changes "cells", which the call at main\.zs:20 is still reading/],
    ["slice", "function empty(inout lines: Slice<String>): void { lines[0] = text(6); }\n"
      + "struct Page { lines: Array<String>; function wipe(inout this): void { empty(inout this.lines); } }\n"
      + "class Book { page: Page; }\n"
      + "function read(left: Book, right: Book): void { let first = left; for (const line of right.page.lines) { first.page.wipe(); console.log(line); } }\n"
      + "function main(): i32 { const book = new Book({ page: Page({ lines: Array<String>(text(3)) }) }); read(book, book); return 0; }",
      /main\.zs:20: this changes "lines", which the loop at main\.zs:23 is still reading/],
    ["grown-slice", "function show(lines: Slice<String>, app: App): void { for (const line of lines) { let changed = app; changed.more(); console.log(line); } }\n"
      + "function both(left: App, right: App): void { show(left.lines, right); }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:9: this changes "lines", which the call at main\.zs:21 is still reading/],
    ["awaited", "async function main(): i32 { const app = made(); const soon = task clearSoon(app); const n = await size(app.lines[1]); await soon; console.log(`${n}`); return 0; }",
      /main\.zs:10: this changes "lines", which the call at main\.zs:20 is still reading/],
    ["later-argument", "function shrink(app: App): i32 { clear(app); return 1; }\n"
      + "function show(in line: String, n: i32): void { console.log(line); }\n"
      + "function both(left: App, right: App): void { show(left.lines[0], shrink(right)); }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:10: this changes "lines", which the (call|expression) at main\.zs:22 is still reading/],
    ["template", "function shrink(app: App): i32 { clear(app); return 1; }\n"
      + "function both(left: App, right: App): void { console.log(`${left.lines[0]} ${shrink(right)}`); }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:10: this changes "lines", which the (call|expression) at main\.zs:21 is still reading/],
    ["view", "function same(in row: Row): view Row { return view row; }\n"
      + "function both(left: App, right: App): void { const row = same(left.rows[0]); let changed = right; changed.grow(); console.log(row.cells[0]); }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:12: this changes "rows", which the view at main\.zs:21 is still reading/],
    ["map-update", "class Names { rows: Map<String, Row>; function drop(inout this): void { this.rows.clear(); } }\n"
      + "function add(left: Names, right: Names): void { let first = left; first.rows.update(text(1), Row({ cells: Array<String>() }), (inout row): void => { let changed = right; changed.drop(); row.cells.push(text(2)); }); }\n"
      + "function main(): i32 { const names = new Names({ rows: Map<String, Row>() }); add(names, names); return 0; }",
      /main\.zs:20: this changes "rows", which the update at main\.zs:21 is still reading/],
    ["generator", "function lines(app: App): Generator<i32> { for (const line of app.lines) { yield 1; console.log(line); } }\n"
      + "function both(left: App, right: App): void { for (const n of lines(left)) { clear(right); console.log(`${n}`); } }\n"
      + "function main(): i32 { const app = made(); both(app, app); return 0; }",
      /main\.zs:10: this changes "lines", which the loop at main\.zs:20 is still reading/],
  ];
  for (const [name, body, message] of stopped) {
    const program = resolve(directory, "changed-while-reading", name, "main.zs");
    mkdirSync(dirname(program), { recursive: true });
    writeFileSync(program, `${changeWhileReading}\n${body}\n`);
    const run = spawnSync(driver, ["run", program], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.notEqual(run.status, 0, `${name}: ${run.stdout}`);
    assert.match(run.stderr, message, name);
  }
  // A closure that can run again keeps the Option it captured, and releases what
  // it holds once.
  const capturedOption = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-captured-option-match.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(capturedOption.status, 0, capturedOption.stderr);
  assert.equal(capturedOption.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "read 7 7 7", "hold 7 7 7", "released 7", "gave 8", "gave 8", "nested 36 36", "released 9", "released 8",
    "released 10", "drained 10 0", "moved 12 12", "looped 39 39", "released 13", "released 12", "released 14",
    "waited 28", "empty -1 -1", "worker 11", "",
  ].join("\n"));
  // What a call copied first, or doesn't use, may change in a later argument.
  const argumentChanges = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-argument-changes.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(argumentChanges.status, 0, argumentChanges.stderr);
  assert.equal(argumentChanges.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "1 2", "2 3 4", "4 5", "added in order", "name 1, name 7", "name 5, name 7", "2 names", "name 1, name 2",
    "sent 1, sent 3", "the old channel", "name 9, name 4", "",
  ].join("\n"));
  // Giving a captured variable another value releases the old one.
  const capturedReplacement = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-captured-replacement.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(capturedReplacement.status, 0, capturedReplacement.stderr);
  assert.equal(capturedReplacement.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "released 3", "released 4", "swap 4 5", "released 5", "released 10", "held 11", "released 11",
    "released 20", "released 20", "toggle 20 20 0 0", "released 31", "released 30", "list 2 2",
    "released 31", "released 30", "grow 2 3", "chain 41 42", "worker 7", "released 40", "",
  ].join("\n"));
  // A name declared again in a frame is a variable of its own: in branches,
  // loops, patterns, scopes, generators, async closures and methods.
  const repeatedNames = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-repeated-names.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(repeatedNames.status, 0, repeatedNames.stderr);
  assert.equal(repeatedNames.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "else 10", "branches 2 4", "holding 1", "released 1", "holding 2", "released 2", "loops 137",
    "patterns 303", "pair 1 2", "fields 34", "steps 37", "streams 4646", "scopes 24", "chosen 1 2",
    "first", "second", "captured 3", "closures 895", "load 6", "load 100", "scheduled 1", "scheduled 2", "",
  ].join("\n"));
  // A closure captures the variable outside it, not another closure's or
  // another function's local of the same name.
  const captureNames = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-capture-names.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(captureNames.status, 0, captureNames.stderr);
  assert.equal(captureNames.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "kinds 22", "wide 4", "named 3", "7 seven eight 8", "total 10", "stair", "thread 12",
    "lock 214", "changed 5", "worker 213", "page 6", "",
  ].join("\n"));
  // A field declared in another file takes such a function too.
  const importedFields = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-imported-throwing-fields/main.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(importedFields.status, 0, importedFields.stderr);
  assert.equal(importedFields.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "plain 2/0", "both/21", "stacked/0", "stacked/0", "named/0", "not ready: late", "after/0", "title", "pressed 3", "row/0", "",
  ].join("\n"));
  // So does an async one, whose call then runs in a task around the function's
  // own: the result moves out once, and cancelling the call unwinds it.
  const asyncWideningRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-function-widening/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(asyncWideningRun.status, 0, asyncWideningRun.stderr);
  assert.equal(asyncWideningRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "named 6", "imported 12", "namespaced 41", "relayed 41", "settled", "void done", "parcel 1", "released 1",
    "released 9", "door 9 3", "label 1", "maybe 2", "stored 70", "returned 70", "element 70",
    "wide element 70", "wide element 41", "wide element 70", "wide element 41", "field 70", "class field 70",
    "local 6", "assigned 70", "option 70", "option 12", "released 70", "worker 1 5",
    "released 101", "released 1", "cancelled named", "released 2", "cancelled value", "released 50", "",
  ].join("\n"));
  // A throwing function type defines its Result even where only `try` calls
  // it, or nothing does. Stage 0 refuses the closures in the struct literal.
  const valueResultsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-throwing-function-value-results.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(valueResultsRun.status, 0, valueResultsRun.stderr);
  assert.equal(valueResultsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "hello 12.5 primary true 0.5 3 2 b\n21\n");
  // An async closure given where `async () => T throws E` is expected takes
  // that error type: a body that cannot fail succeeds with its value (once an
  // abort at run time, or C that clang rejected), and `try` propagates in a
  // block or an expression body without a written `throws` (once an internal
  // compiler error).
  const asyncExpectedThrowsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-closure-expected-throws.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(asyncExpectedThrowsRun.status, 0, asyncExpectedThrowsRun.stderr);
  assert.equal(asyncExpectedThrowsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "awaited 6", "unmoved 8", "typed 10", "immediate 9", "hi zapp", "void done", "void now", "void done", "void done",
    "block 8", "block-thrown failed", "tried 4", "tried-thrown failed", "named 7", "named-thrown failed",
    "relayed-thrown failed", "stored 12", "direct 12", "field 14", "element 16", "element-thrown failed", "",
  ].join("\n"));
  // `attempt` and `try` through each kind of throwing function value, including
  // a local given a function that cannot fail. Stage 0 requires the exact type.
  const valueCallsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-throwing-function-value-calls.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(valueCallsRun.status, 0, valueCallsRun.stderr);
  assert.equal(valueCallsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "local strict 1", "local failed too big 6", "widened lenient 2", "assigned failed too big 7",
    "parameter strict 3", "parameter lenient 8", "field strict 4", "field failed too big 9",
    "this strict 5", "this failed too big 10", "element failed too big 11", "element lenient 12",
    "closure closure 1", "closure failed closure 13", "captured lenient 14",
    "try propagated strict 2", "try failed too big 15", "try widened propagated lenient 16",
    "async fetched 3", "async failed fetch 17", "async try awaited fetched 4", "async try failed fetch 18", "",
  ].join("\n"));
  // A function value that cannot fail takes no `attempt` or `try`; one held
  // as a throwing type takes one of them.
  for (const [name, body, expected] of [
    ["attempt-plain-value", "function f(g: (code: i32) => i32): void { const r = attempt g(1); }",
      "2:53: error: attempt requires a throwing function call"],
    ["try-plain-value", "function f(g: (code: i32) => i32): i32 throws A { return try g(1); }",
      "2:58: error: try requires a throwing function call"],
    ["call-widened-value", "function q(): void {} function f(): void { const h: () => void throws A = q; h(); }",
      "2:79: error: throwing call requires `attempt` or `try`"],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, ["enum A { a }", body, "enum B { b }", ""].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}`), check.stderr);
  }
  // Only the error effect may be added: no other function type conversion.
  for (const [name, body, expected] of [
    ["widen-other-error", "function f(g: () => void throws A): void { const h: () => void throws B = g; }",
      "2:75: error: expected () => void throws B, found () => void throws A"],
    ["widen-drop-error", "function f(g: () => void throws A): void { const h: () => void = g; }",
      "2:66: error: expected () => void, found () => void throws A"],
    ["widen-array", "function f(g: Array<() => void>): void { const h: Array<() => void throws A> = g; }",
      "2:80: error: expected Array<() => void throws A>, found Array<() => void>"],
    ["widen-result", "function f(g: () => i32): void { const h: () => i64 throws A = g; }",
      "2:64: error: expected () => i64 throws A, found () => i32"],
    ["widen-async-other-error", "async function f(g: async () => void throws A): void { const h: async () => void throws B = g; }",
      "2:93: error: expected async () => void throws B, found async () => void throws A"],
    ["widen-async-drop-error", "async function f(g: async () => void throws A): void { const h: async () => void = g; }",
      "2:84: error: expected async () => void, found async () => void throws A"],
    ["widen-async-array", "async function f(g: Array<async () => void>): void { const h: Array<async () => void throws A> = g; }",
      "2:98: error: expected Array<async () => void throws A>, found Array<async () => void>"],
    ["widen-async-result", "async function f(g: async () => i32): void { const h: async () => i64 throws A = g; }",
      "2:82: error: expected async () => i64 throws A, found async () => i32"],
    ["widen-sync-to-async", "function f(g: () => i32): void { const h: async () => i32 throws A = g; }",
      "2:70: error: expected async () => i32 throws A, found () => i32"],
    ["widen-async-to-sync", "function f(g: async () => i32): void { const h: () => i32 throws A = g; }",
      "2:70: error: expected () => i32 throws A, found async () => i32"],
    ["sync-as-async", "function f(g: () => i32): void { const h: async () => i32 = g; }",
      "2:61: error: expected async () => i32, found () => i32"],
    ["async-as-sync", "function f(g: async () => i32): void { const h: () => i32 = g; }",
      "2:61: error: expected () => i32, found async () => i32"],
    ["widen-async-generator", 'import { AsyncGenerator } from "std/iteration"; function f(g: async () => AsyncGenerator<i32>): void { const h: async () => AsyncGenerator<i32> throws A = g; }',
      "2:156: error: expected async () => AsyncGenerator<i32> throws A, found async () => AsyncGenerator<i32>"],
    ["widen-async-lent", "async function f(in g: async () => i32 throws A): void {} async function h(g: async () => i32): void { await f(g); }",
      "2:112: error[Z0704]: an async immutable borrow requires named storage"],
  ] as const) {
    const file = resolve(directory, `${name}.zs`);
    writeFileSync(file, ["enum A { a }", body, "enum B { b }", ""].join("\n"));
    const check = spawnSync(driver, ["check", file], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${file}:${expected}`), check.stderr);
  }
  // math.floor rounds toward negative infinity: Stage 0 is frozen without it.
  const mathFloorRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-math-floor.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(mathFloorRun.status, 0, mathFloorRun.stderr);
  assert.equal(mathFloorRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "2 -3 5 -2\n-1 1\n");
  // An Array of one header's C struct is an Array of the other's: Stage 0
  // says "expected Array<b.ZPoint>, found Array<a.ZPoint>".
  const sharedHeaderArrayRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/foreign-shared-header-identity/arrays.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sharedHeaderArrayRun.status, 0, sharedHeaderArrayRun.stderr);
  assert.equal(sharedHeaderArrayRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "3 3 9.5\n");
  // The same for a shared C handle, whose C name follows its type.
  const sharedHandleRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/foreign-shared-header-identity/handles/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sharedHandleRun.status, 0, sharedHandleRun.stderr);
  assert.equal(sharedHandleRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "1 1 6 1 11\nlive 0\n");
  // One C record that two imports release differently stays two types.
  const releaseMismatch = resolve(projectRoot, "tests/fixtures/foreign-shared-header-identity/release-mismatch/main.zs");
  const releaseMismatchCheck = spawnSync(driver, ["check", releaseMismatch], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(releaseMismatchCheck.status, 1, releaseMismatchCheck.stderr);
  assert.ok(releaseMismatchCheck.stderr.includes(`${releaseMismatch}:8:25: error: expected b.ZRes, found a.ZRes`), releaseMismatchCheck.stderr);
  // Three contracts on one opaque C type: two free it differently and one never
  // does. A header function's `in` parameter borrows it from any of them, and
  // each owner closes its own once.
  const lentHandles = resolve(projectRoot, "tests/fixtures/foreign-lent-handles");
  const lentHandleRun = spawnSync(driver, ["run", resolve(lentHandles, "main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(lentHandleRun.status, 0, lentHandleRun.stderr);
  assert.equal(lentHandleRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "2 21 5\ncanvas 4 4\nfound 7\nclosed 12 1\n");
  // A handle or record made inside a header call's arguments is released once,
  // after the call, and the statement keeps its order.
  const madeHandles = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/foreign-handle-temporaries/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(madeHandles.status, 0, madeHandles.stderr);
  assert.equal(madeHandles.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "3 4", "5 -1", "checked 7", "pens 7", "picked 1", "made 8", "pens 10",
    "child 2", "1 2 3 4", "ink 5", "pens 11 nodes 0 inks 2", "",
  ].join("\n"));
  // An alias of a generic instance supplies its type arguments to a method
  // call, as it did to a field: the call had no types, or no async frame.
  const aliasMethods = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-alias-methods.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(aliasMethods.status, 0, aliasMethods.stderr);
  assert.equal(aliasMethods.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "b 4 5\n5 7\n");
  // A value made for a call runs in its own place among the arguments.
  const argumentOrder = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-argument-order.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(argumentOrder.status, 0, argumentOrder.stderr);
  assert.equal(argumentOrder.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "").replaceAll("\n", " "), [
    "arguments 1 2 3 4 5 6 7 8 9 nested 1 2 3 4 members 1 2 3 4 5 6",
    "operators 1 2 3 4 5 6 7 8 9 10 operators 142 throwing 1 2 3 async 1 2 3 ",
  ].join(" "));
  // Whatever would store it, free it, or lend it to a Z function names one type.
  const lentRefused = resolve(directory, "foreign-lent-handles");
  cpSync(lentHandles, lentRefused, { recursive: true, filter: (path) => !path.includes(".z-cache") });
  for (const [body, message] of [
    ["  let items = Array<render.ZWindow>();\n  items.push(video.video_open(1));", "expected render.ZWindow, found video.ZWindow"],
    ["  const window = video.video_open(1);\n  pipe.pipe_close(move window);", "expected pipe.ZWindow, found video.ZWindow"],
    ["  const window: render.ZWindow = video.video_open(1);", "expected render.ZWindow, found video.ZWindow"],
    ["  const look = (in window: pipe.ZWindow): void => {};\n  const window = video.video_open(1);\n  look(in window);", "expected pipe.ZWindow, found video.ZWindow"],
    ["  const window = video.video_find(1);\n  render.render_width(in window);", "expected render.ZWindow, found video.ZWindow | null"],
  ]) {
    const source = resolve(lentRefused, "refused.zs");
    writeFileSync(source, [
      'import video from "./video.h";',
      'import pipe from "./pipe.h";',
      'import render from "./render.h";',
      `function main(): i32 {\n${body}\n  return 0;\n}\n`,
    ].join("\n"));
    const refused = spawnSync(driver, ["check", source], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(refused.status, 1, body);
    assert.ok(refused.stderr.includes(message!), refused.stderr);
  }
  // Two that take a reference differently stay two as well, and two overloads
  // naming one C type through two imports are one overload written twice.
  for (const [file, message] of [
    ["handles/share-mismatch.zs", "expected c.ZObject, found a.ZObject"],
    ["overload-duplicate.zs", "error[Z0603]: overloads of measure can't be told apart: both take (b.ZPoint)"],
  ]) {
    const rejected = spawnSync(driver, ["check", resolve(projectRoot, "tests/fixtures/foreign-shared-header-identity", file!)], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(rejected.status, 1, rejected.stderr);
    assert.ok(rejected.stderr.includes(message!), rejected.stderr);
  }
  // An element of an Array of function values called where it stands
  // (`items[0]()`), and a closure literal given to the Array constructor:
  // Stage 0 says "this expression is not callable".
  const indexedCallRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-indexed-function-calls.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(indexedCallRun.status, 0, indexedCallRun.stderr);
  assert.equal(indexedCallRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "got 1\n10 17\n21\npushed\n");
  // Its argument is checked as any call's: a literal is not a borrowed one
  // (an internal compiler error before).
  const indexedCallVariant = resolve(directory, "indexed-call-variant.zs");
  writeFileSync(indexedCallVariant, readFileSync(resolve(projectRoot, "tests/fixtures/native-indexed-function-calls.zs"), "utf8")
    .replace("    const one = 1;\n    this.items[0](in one);", "    this.items[0](in 1);"));
  const indexedCallCheck = spawnSync(driver, ["check", indexedCallVariant], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(indexedCallCheck.status, 1, indexedCallCheck.stderr);
  assert.ok(indexedCallCheck.stderr.includes(
    `${indexedCallVariant}:9:19: error: borrowed argument to "element" must be stored or a struct literal`,
  ), indexedCallCheck.stderr);
  // The method and relay forms of qualified.zs: Stage 0 reports an unknown
  // type "__z_mono_lib_2e_Wire_i32" for them.
  const qualifiedMethodsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-json-across-modules/qualified-methods.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(qualifiedMethodsRun.status, 0, qualifiedMethodsRun.stderr);
  assert.equal(qualifiedMethodsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    '{"value":{"value":1}}\n{"value":{"value":2}}\n{"value":{"value":3}}\n{"value":{"other":4}}\n');
  // A constant holds plain data, not only one literal: Stage 0 is frozen
  // without it.
  const dataConstants = resolve(projectRoot, "tests/fixtures/native-data-constants");
  const dataConstantsRun = spawnSync(driver, ["run", resolve(dataConstants, "main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(dataConstantsRun.status, 0, dataConstantsRun.stderr);
  assert.equal(dataConstantsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(dataConstants, "expected.txt"), "utf8"));
  const notData = 'constant "A" must be plain data; nothing runs before main, so its value cannot be computed';
  const constantRefusal = resolve(directory, "constant-data.zs");
  for (const [declaration, message] of [
    ["const A = count();", notData],
    ["const A = 1 + 2;", notData],
    ["const A = `text ${1}`;", notData],
    ["const A = RED.red;", notData],
    ["const A = new Node({ size: 1 });", notData],
    ["const A = (): i32 => { return 1; };", notData],
    ["const A = Made(1);", notData],
    ["const A = Spec({ size: count(), color: RED });", notData],
    ["const A = Held({ size: 1 });", 'constant "A" cannot hold a Held: it declares deinit, and a constant is never cleaned up'],
    ["const A = Color({ ...RED, red: 3 });", 'constant "A" must write every field: `...` copies them while the program runs'],
    ["const A = Sum({ size: 1 });", 'constant "A" must write field "twice" of Sum: its default is not one literal'],
    ["const A: Shape = Square({ size: 2 });",
      'constant "A" cannot hold a Shape: it is built while the program runs, and a constant is plain data'],
    ["const A = Spec({ size: 1, color: B }); const B: Color = C; const C: Color = B;", 'constant "B" needs its own value'],
    ["const A = Option.none;", 'constant "A" needs a type, as its value doesn\'t say one'],
    ["const A = Color({ red: missing, green: 1 });", "missing"],
    ["const A = Color({ red: 1 });", "green"],
    ["const A = Color({ red: 300, green: 1 });", "u8"],
  ] as const) {
    writeFileSync(constantRefusal, [
      "struct Color { red: u8; green: u8; }",
      "struct Spec { size: i32; color: Color; }",
      "struct Held { size: i32; deinit { count(); } }",
      "struct Made { size: i32; constructor(size: i32) { this.size = size; } }",
      "struct Sum { size: i32; twice: i32 = 1 + 1; }",
      "class Node { size: i32; }",
      "trait Shape { function area(): i32; }",
      "struct Square implements Shape { size: i32; function area(): i32 { return this.size; } }",
      "function count(): i32 { return 1; }",
      "const RED = Color({ red: 1, green: 2 });",
      declaration,
      "function main(): i32 { return 0; }",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", constantRefusal], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(refused.status, 1, `${declaration}\n${refused.stderr}`);
    assert.ok(refused.stderr.includes("constant-data.zs:11:"), `${declaration}\n${refused.stderr}`);
    assert.ok(refused.stderr.includes(message), `${declaration}\n${refused.stderr}`);
  }
  // Text was read as if it named a type: some of it stopped the compiler.
  const textLikeTypesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-text-like-types.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(textLikeTypesRun.status, 0, textLikeTypesRun.stderr);
  assert.equal(textLikeTypesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "日本語のテキスト x[3] Map<String, Missing> 2", "héllo 日本 😀! x[3] 2 Set<Missing>",
    "Missing[4]日本語のテキスト", "",
  ].join("\n"));
  // math.toF32 rounds an f64 to the nearest f32, where f32(x) stops the
  // program on an inexact one: Stage 0 is frozen without it.
  const mathToF32Run = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-math-to-f32.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(mathToF32Run.status, 0, mathToF32Run.stderr);
  assert.equal(mathToF32Run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "0.10000000149011612 false 0.30000001192092896", "1.5 true -2 16777216", "inf -inf 0 true", "",
  ].join("\n"));
  // A std/simd Vector is a plain value of 16 bytes: Stage 0 has none.
  const vectorsFixture = resolve(projectRoot, "tests/fixtures/native-vectors");
  const vectorsRun = spawnSync(driver, ["run", `${vectorsFixture}.zs`], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(vectorsRun.status, 0, vectorsRun.stderr);
  assert.equal(vectorsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(`${vectorsFixture}.txt`, "utf8"));
  // Integer arithmetic on it stops the program as it does on one number, and
  // so do a load and a store that reach past the list.
  const vectorStops = resolve(directory, "vector-stops.zs");
  const vectorStopsProgram = resolve(directory, "vector-stops");
  writeFileSync(vectorStops, `
    import console from "std/console";
    import process from "std/process";
    import { Vector } from "std/simd";
    function main(): i32 {
      const given = process.args().length;
      let ints = Array<i32>(1, 2, 2147483647, 4, 5);
      let bytes = Array<u8>.withCapacity(16);
      while (bytes.length < 16) { bytes.push(16); }
      const i = Vector<i32, 4>.load(ints, 0);
      const b = Vector<u8, 16>.load(bytes, 0);
      const low = Vector<i32, 4>.fill(-2147483647) - Vector<i32, 4>.fill(1);
      if (given == 2) { console.log(\`\${((i + i) == i).any()}\`); }
      if (given == 3) { console.log(\`\${((low - i) == i).any()}\`); }
      if (given == 4) { console.log(\`\${((i * i) == i).any()}\`); }
      if (given == 5) { console.log(\`\${((i / Vector<i32, 4>.zero) == i).any()}\`); }
      if (given == 6) { console.log(\`\${((low / Vector<i32, 4>.fill(-1)) == i).any()}\`); }
      if (given == 7) { console.log(\`\${i.sum()}\`); }
      if (given == 8) { console.log(\`\${((b * b) == b).any()}\`); }
      if (given == 9) { console.log(\`\${b.sum()}\`); }
      if (given == 10) { console.log(\`\${Vector<i32, 4>.load(ints, 2).sum()}\`); }
      if (given == 11) { i.store(inout ints, 2); console.log("stored"); }
      return 0;
    }
  `);
  const vectorStopsBuild = spawnSync(driver, ["build", vectorStops, vectorStopsProgram], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(vectorStopsBuild.status, 0, vectorStopsBuild.stderr);
  for (let given = 1; given <= 11; given += 1) {
    const stops = spawnSync(vectorStopsProgram, Array<string>(given).fill("x"), {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(stops.stdout, "", `${given}`);
    assert.equal(stops.status, given === 1 ? 0 : null, `${given}`);
  }
  const vectorRefusal = resolve(directory, "vector-refusal.zs");
  for (const [statement, message] of [
    ["const x: Vector<f32, 3> = Vector<f32, 3>.zero;", "there is no Vector<f32, 3>: a vector holds 16 bytes"],
    ["const x = v[0];", "a vector has no index; store it into a list to read its items"],
    ["const x = Vector<f32, 4>(1.0, 2.0, 3.0, 4.0);",
      "a vector is made with Vector<f32, 4>.load(values, start), Vector<f32, 4>.fill(value), or Vector<f32, 4>.zero"],
    ["const x = v * 2.0;", "Vector<f32, 4>.fill(value) has the same value in every place"],
    ["const x = v + w;", "operator + needs two vectors of the same type, found Vector<f32, 4> and Vector<f64, 2>"],
    ["const x = v.wrappingAdd(v);", "wrappingAdd"],
    ["const x = (w > w).select(v, v);", "select expects a vector as long as Vector<boolean, 2>, found Vector<f32, 4>"],
    ["if (v == v) { return 1; }", "comparing vectors answers for each place; any() and all() give one answer"],
  ]) {
    writeFileSync(vectorRefusal, [
      'import { Vector } from "std/simd";',
      "function main(): i32 {",
      "const v = Vector<f32, 4>.zero;",
      "const w = Vector<f64, 2>.zero;",
      statement,
      "return 0;",
      "}",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", vectorRefusal], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(refused.status, 1, `${statement}\n${refused.stderr}`);
    assert.ok(refused.stderr.includes("vector-refusal.zs:5:"), `${statement}\n${refused.stderr}`);
    assert.ok(refused.stderr.includes(message!), `${statement}\n${refused.stderr}`);
  }
  // An alias of a built-in type has that type's members (some were refused or
  // crashed the compiler before), as in Stage 0.
  const builtinMembersRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-builtin-members.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(builtinMembersRun.status, 0, builtinMembersRun.stderr);
  assert.equal(builtinMembersRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "3 97 false\n4\ntrue 2 bc\n1\ncancelled\n");
  // So does a view of an aliased number, and one found in a Map: both were
  // refused where a number goes. Stage 0 refuses the closure that keeps one.
  const aliasedNumbersRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-aliased-numbers.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(aliasedNumbersRun.status, 0, aliasedNumbersRun.stderr);
  assert.equal(aliasedNumbersRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "16 -4 true 4\n6 false\n72 true\n");
  // String.startsWith and endsWith compare bytes and hold a String a call or
  // a template made for the statement: Stage 0 is frozen without them.
  const stringAffixRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-string-affixes.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(stringAffixRun.status, 0, stringAffixRun.stderr);
  assert.equal(stringAffixRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "true false true false", "true true true false", "false false true true", "true true false false",
    "2 false true true true false", "true false false true true", "true true false", "7 0 true", "chained true", "",
  ].join("\n"));
  // A counter that can't get ahead of what counts the passes of its loop has no
  // overflow check. Every other one keeps it.
  const counterLoops = resolve(projectRoot, "tests/fixtures/native-counter-loops.zs");
  const counterLoopsRun = spawnSync(driver, ["run", counterLoops], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(counterLoopsRun.status, 0, counterLoopsRun.stderr);
  assert.equal(counterLoopsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "2 3 8\n3 0\n5 7\n3 35 35\n10 8 8\n4 4 4 4\n");
  const counterLoopsC = spawnSync(driver, ["emit", counterLoops], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(counterLoopsC.status, 0, counterLoopsC.stderr);
  const unchecked = [...counterLoopsC.stdout.matchAll(/^static [^\n]* _z_function_0_(\w+)\([^;{]*\) \{\n([\s\S]*?)\n\}\n/gm)]
    .filter(([, , body]) => body!.includes("z_stage1_wrapping_add_")).map(([, name]) => name);
  assert.deepEqual(unchecked, ["countItems", "countBytes", "countWords", "countLater"]);
  // The searches and `split` work on bytes, as startsWith does, and an empty
  // separator stops the program: Stage 0 has none of them.
  const stringSearchFixture = resolve(projectRoot, "tests/fixtures/native-string-search");
  const stringSearchRun = spawnSync(driver, ["run", `${stringSearchFixture}.zs`], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(stringSearchRun.status, 0, stringSearchRun.stderr);
  assert.equal(stringSearchRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(`${stringSearchFixture}.txt`, "utf8"));
  const emptySeparator = resolve(directory, "empty-separator.zs");
  writeFileSync(emptySeparator, 'function main(): i32 {\n  const text = "a b";\n  const parts = text.split("");\n  return i32(parts.length);\n}\n');
  const emptySeparatorRun = spawnSync(driver, ["run", emptySeparator], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.notEqual(emptySeparatorRun.status, 0);
  assert.match(emptySeparatorRun.stderr, /Z runtime error: split needs a separator that is not empty/);
  // Offsets counted in UTF-16 units, as JavaScript, NSString and Windows count.
  // A byte offset that isn't a place in the text stops the program, as in
  // copyBytes; a count from outside gives none.
  const utf16Fixture = resolve(projectRoot, "tests/fixtures/native-utf16-offsets");
  const utf16Run = spawnSync(driver, ["run", `${utf16Fixture}.zs`], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(utf16Run.status, 0, utf16Run.stderr);
  assert.equal(utf16Run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${utf16Fixture}.txt`, "utf8"));
  const utf16Stop = resolve(directory, "utf16-stop.zs");
  const utf16StopProgram = resolve(directory, "utf16-stop");
  writeFileSync(utf16Stop, `
    import console from "std/console";
    import process from "std/process";
    function main(): i32 {
      const text = "a👍b";
      const given = process.args();
      if (given.length == 1) console.log(\`\${text.byteToUtf16(3)}\`);
      if (given.length == 2) console.log(\`\${text.byteToUtf16(7)}\`);
      if (given.length == 3) console.log(\`\${text.byteToUtf16(1, 5)}\`);
      if (given.length == 4) console.log(\`\${text.utf16ToByte(1, 2) ?? 0}\`);
      return 0;
    }
  `);
  const utf16StopBuild = spawnSync(driver, ["build", utf16Stop, utf16StopProgram], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(utf16StopBuild.status, 0, utf16StopBuild.stderr);
  for (const [count, message] of [
    [1, "byteToUtf16 cannot count from byte 0 to byte 3 of a text of 6 bytes"],
    [2, "byteToUtf16 cannot count from byte 0 to byte 7 of a text of 6 bytes"],
    [3, "byteToUtf16 cannot count from byte 5 to byte 1 of a text of 6 bytes"],
    [4, "utf16ToByte cannot start at byte 2 of a text of 6 bytes"],
  ] as const) {
    const stopped = spawnSync(utf16StopProgram, Array<string>(count).fill("a"), {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.notEqual(stopped.status, 0, message);
    assert.equal(stopped.stdout, "", message);
    assert.ok(stopped.stderr.includes(`Z runtime error: ${message}\n`), stopped.stderr);
  }
  const utf16Count = resolve(directory, "utf16-count.zs");
  writeFileSync(utf16Count, 'function main(): i32 {\n  const text = "a";\n  return i32(text.byteToUtf16());\n}\n');
  const utf16CountRun = spawnSync(driver, ["check", utf16Count], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(utf16CountRun.status, 1);
  assert.match(utf16CountRun.stderr, /String\.byteToUtf16 expects 1 to 2 argument\(s\), received 0/);
  // Values where programs put them: a call's list taken apart or indexed, a
  // function value called where it is made, a name its own `match` reuses,
  // `return f();` where `f` gives nothing, and types spelled as aliases.
  // Then what an async function and a generator still read after a wait: found
  // values, what lent closures read, and Objective-C objects and C++ values.
  // Then values that C borrows from no variable, loops in a program with a C++
  // header, and awaited Objective-C methods. Then other names for `Weak<T>`, and
  // the places that can change a TextBuffer. Then values released once however a
  // function, a loop, or a conditional's arm is left. Then main-only calls that
  // generic code and methods calling through `this` make from a worker. Then
  // aliases wherever a type is written, or its name used as a value.
  for (const name of ["native-everyday-values", "native-waiting-borrows", "native-waiting-objects", "native-waiting-cpp",
    "native-lent-values", "native-cpp-lists", "native-awaited-messages", "native-weak-aliases",
    "native-early-exit-releases", "native-main-calls-by-owner", "native-type-aliases/main"]) {
    const fixture = resolve(projectRoot, "tests/fixtures", name);
    const run = spawnSync(driver, ["run", `${fixture}.zs`], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${fixture}.txt`, "utf8"));
  }
  // `viewBytes` looks at part of a text without copying it, and a function can
  // return such a view: Stage 0 has neither. Its range is checked as the one
  // of `copyBytes` is.
  const textViewsFixture = resolve(projectRoot, "tests/fixtures/native-text-views");
  const textViewsRun = spawnSync(driver, ["run", `${textViewsFixture}.zs`], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(textViewsRun.status, 0, textViewsRun.stderr);
  assert.equal(textViewsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(`${textViewsFixture}.txt`, "utf8"));
  const textRange = resolve(directory, "text-range.zs");
  const textRangeProgram = resolve(directory, "text-range");
  writeFileSync(textRange, `
    import console from "std/console";
    import process from "std/process";
    function main(): i32 {
      const text = "café".copyBytes(0, 5);
      const given = process.args();
      if (given.length == 1) console.log(text.viewBytes(0, 4));
      if (given.length == 2) console.log(text.viewBytes(3, 2));
      if (given.length == 3) console.log(text.viewBytes(0, 6));
      return 0;
    }
  `);
  const textRangeBuild = spawnSync(driver, ["build", textRange, textRangeProgram], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(textRangeBuild.status, 0, textRangeBuild.stderr);
  for (const given of [["a"], ["a", "b"], ["a", "b", "c"]]) {
    const outside = spawnSync(textRangeProgram, given, { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.notEqual(outside.status, 0, `${given.length}`);
    assert.equal(outside.stdout, "", `${given.length}`);
  }
  // A TextBuffer that is not in `let` storage can't be changed.
  const keptText = resolve(directory, "kept-text.zs");
  const needsLet = 'mutable collection method "appendCodePoint" requires addressable let storage';
  for (const [body, message] of [
    ["const text = TextBuffer(); text.appendCodePoint(65);", needsLet],
    ["const text: Output = TextBuffer(); text.appendCodePoint(65);", needsLet],
    ["lent.appendCodePoint(65);", needsLet],
    ["const page = Page({ text: TextBuffer() }); page.text.appendCodePoint(65);", needsLet],
    ["let maybe = Option.some(TextBuffer()); maybe?.appendCodePoint(65);",
      'optional call cannot invoke mutating method "appendCodePoint"; use an explicit match'],
  ] as const) {
    writeFileSync(keptText, [
      'import { TextBuffer } from "std/text";',
      "type Output = TextBuffer;",
      "struct Page { text: TextBuffer; }",
      `function change(in lent: TextBuffer): void { ${body} }`,
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", keptText], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(refused.status, 1, body);
    assert.ok(refused.stderr.includes(message), refused.stderr);
  }
  // A String a call or a template made, compared or read where it stands or
  // written as a template part, is destroyed once (each leaked before):
  // Stage 0 refuses `made(5).byteAt(2)`. So is one, or a key, made for a
  // TextBuffer, a Hasher or a lookup in a Map or a Set.
  for (const [fixture, output] of [
    ["native-string-temporaries", "hits 11111 ab 3 true true\nab1-<ab2>-ab2 ab4 3 true ab2\n"],
    ["native-lookup-temporaries", "ab2-ab1-aab1ab3litab1b67 101 2 2 true 0\ntrue true false true true true ab1\n"],
    ["native-hashed-and-found-values",
      "true false false\n21 42 42 22\n63 84 21\n0.5\ntrue\nnone\n6\n18 18 18000000000\n6\n"],
  ]) {
    const temporariesProgram = resolve(directory, fixture);
    const temporariesBuild = spawnSync(driver, ["build",
      resolve(projectRoot, `tests/fixtures/${fixture}.zs`), temporariesProgram],
    { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(temporariesBuild.status, 0, temporariesBuild.stderr);
    // Every temporary the statements hold is released, but a struct of one
    // number, which owns nothing.
    const generated = readFileSync(`${temporariesProgram}.c`, "utf8");
    const held = new Set(generated.match(/(?<=\(\*\()_z_stage1_borrow_\d+(?= = (?!\(Z_Corner\)))/g));
    const released = new Set(generated.match(/(?<=_deinit\(&)_z_stage1_borrow_\d+(?=\))/g));
    assert.ok(held.size > 5, `${fixture} holds ${held.size}`);
    assert.deepEqual(released, held);
    const sanitizedTemporaries = resolve(directory, `${fixture}-sanitized`);
    const sanitizedTemporariesBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
      "-fno-sanitize-recover=all", `${temporariesProgram}.c`, "-o", sanitizedTemporaries,
    ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(sanitizedTemporariesBuild.status, 0, sanitizedTemporariesBuild.stderr);
    for (const program of [temporariesProgram, sanitizedTemporaries]) {
      const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, run.stderr);
      assert.equal(run.stdout, output);
    }
  }
  // An expression-bodied closure destroys a by-value parameter it does not
  // move on, as a block body does (each such parameter leaked before), and
  // never one it returns or passes on.
  const closureParametersProgram = resolve(directory, "closure-owned-parameters");
  const closureParametersBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-closure-owned-parameters.zs"), closureParametersProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(closureParametersBuild.status, 0, closureParametersBuild.stderr);
  const sanitizedClosureParameters = resolve(directory, "closure-owned-parameters-sanitized");
  const sanitizedClosureParametersBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${closureParametersProgram}.c`, "-o", sanitizedClosureParameters,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedClosureParametersBuild.status, 0, sanitizedClosureParametersBuild.stderr);
  for (const program of [closureParametersProgram, sanitizedClosureParameters]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "true abc2 4 0\nabc6 none abc5 abc8\n9 9 5\n");
  }
  // An expression-bodied closure propagates with `try` as its block form
  // does (native lowering refused nested try propagation there before).
  const closureTryProgram = resolve(directory, "closure-try");
  const closureTryBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-closure-try.zs"), closureTryProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(closureTryBuild.status, 0, closureTryBuild.stderr);
  const sanitizedClosureTry = resolve(directory, "closure-try-sanitized");
  const sanitizedClosureTryBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${closureTryProgram}.c`, "-o", sanitizedClosureTry,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedClosureTryBuild.status, 0, sanitizedClosureTryBuild.stderr);
  for (const program of [closureTryProgram, sanitizedClosureTry]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "ok 3 fail 6 ok 5 fail 7\nd4 fail 9 n5 fail -1\n"
      + "ok 8 fail 11 ok 11 fail 13 ok 21\nok 2 fail 6 ok 2 fail 5 ok 0\n");
  }
  // A `try` in the arguments of a statement's own `try` runs ahead of it, and
  // what it made is released once the statement ends, failed or not.
  const tryArgumentsProgram = resolve(directory, "try-arguments");
  const tryArgumentsBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-nested-try-arguments.zs"), tryArgumentsProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(tryArgumentsBuild.status, 0, tryArgumentsBuild.stderr);
  const sanitizedTryArguments = resolve(directory, "try-arguments-sanitized");
  const sanitizedTryArgumentsBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${tryArgumentsProgram}.c`, "-o", sanitizedTryArguments,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedTryArgumentsBuild.status, 0, sanitizedTryArgumentsBuild.stderr);
  for (const program of [tryArgumentsProgram, sanitizedTryArguments]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout.trimEnd().replaceAll("\n", " | "), [
      "drop local | measured 3 | local 3 | drop local | local failed 100 | local failed -1",
      "drop return | return 3 | drop return | return failed 100 | return failed -1",
      "drop statement | statement 1 | drop statement | statement failed 100 | statement failed -1",
      "drop assignment | assignment 30 | drop assignment | assignment 0 | assignment failed -1",
      "drop deeper+ | drop deeper | deeper 4 | drop deeper+ | drop deeper | deeper 1 | deeper failed -1",
      "drop method | method 8 | drop method | method 5 | method failed -1",
      "step 1 | step 2 | drop order | order 6 | step 1 | drop order | order failed 100 | step 1 | order failed -1",
      "drop field | field 23 | drop field | field failed 100 | field failed -1",
      "drop closure | closure 3 | drop closure | closure failed 100 | closure failed -1",
      "drop loaded | lent 3 | drop stored | stored 33 | drop loaded | lent failed 100 | drop stored | stored failed 200 | lent failed -1 | stored failed -1",
    ].join(" | "));
  }
  // Closures capture `this` as a parameter named `this` with the method's
  // receiver mode (native lowering stopped with an internal error at each
  // closure form before). Stage 0 refuses every `this` capture.
  const closureThisProgram = resolve(directory, "closure-this");
  const closureThisBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-closure-this.zs"), closureThisProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(closureThisBuild.status, 0, closureThisBuild.stderr);
  const sanitizedClosureThis = resolve(directory, "closure-this-sanitized");
  const sanitizedClosureThisBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${closureThisProgram}.c`, "-o", sanitizedClosureThis,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedClosureThisBuild.status, 0, sanitizedClosureThisBuild.stderr);
  for (const program of [closureThisProgram, sanitizedClosureThis]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "scaled 17", "shifted 6", "frozen 604 now 0", "ab1 ab2 ", "extended ab12", "shown 24",
      "helped ab12++", "nested 36", "checked 6", "owned ab12++", "read 5", "count 4", "t=14",
      "added 19", "temp=7", "generic 21", "weak ok", "seed 9 lock 13 14 27", "spawn 42 zed! cfg:15", "",
    ].join("\n"));
  }
  // The receiver's mode bounds what a closure may do with `this`.
  const thisCapture = resolve(directory, "this-capture.zs");
  for (const [kind, members, expected] of [
    ["class", "  function reader(): () => i32 { return (): i32 => this.x; }",
      /Z0212\]: a borrowed capturing closure cannot become a function value/],
    ["class", "  function grow(): void { each((v: i32): void => { this.x = this.x + v; }); }",
      /cannot mutate storage through immutable binding "this"/],
    ["class", "  function bump(inout this): void { this.x = this.x + 1; }\n"
      + "  function bumper(): () => void { return move (): void => { this.bump(); }; }",
      /mutable method "bump" cannot be called through immutable binding "this"/],
    ["struct", "  function label(): () => usize { return move (): usize => this.name.byteLength; }",
      /cannot move borrowed capture "this"/],
  ]) {
    writeFileSync(thisCapture, [
      "function each(in run: (value: i32) => void): void { run(1); }",
      `${kind} Holder {`,
      "  x: i32;",
      "  name: String;",
      members,
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const checked = spawnSync(driver, ["check", thisCapture], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(checked.status, 1, checked.stderr);
    assert.match(checked.stderr, expected);
  }
  // `Array<Trait>(...)` boxes each implementor as the trait value it holds and
  // retains a stored class local instead of moving it (native emitted C that
  // did not compile before).
  const traitArrayProgram = resolve(directory, "trait-array-construction");
  const traitArrayBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-trait-array-construction.zs"), traitArrayProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(traitArrayBuild.status, 0, traitArrayBuild.stderr);
  const sanitizedTraitArray = resolve(directory, "trait-array-construction-sanitized");
  const sanitizedTraitArrayBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${traitArrayProgram}.c`, "-o", sanitizedTraitArray,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedTraitArrayBuild.status, 0, sanitizedTraitArrayBuild.stderr);
  for (const program of [traitArrayProgram, sanitizedTraitArray]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "5 33 square;label abc;square;square;label z;\npieces 3\n");
  }
  // A generic body's `T: Shape` value becomes a `Shape` value, and a named
  // value moved or copied into one is boxed (native emitted C that did not
  // compile before).
  const boundedValuesProgram = resolve(directory, "trait-bounded-values");
  const boundedValuesBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-trait-bounded-values.zs"), boundedValuesProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(boundedValuesBuild.status, 0, boundedValuesBuild.stderr);
  const sanitizedBoundedValues = resolve(directory, "trait-bounded-values-sanitized");
  const sanitizedBoundedValuesBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${boundedValuesProgram}.c`, "-o", sanitizedBoundedValues,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedBoundedValuesBuild.status, 0, sanitizedBoundedValuesBuild.stderr);
  for (const program of [boundedValuesProgram, sanitizedBoundedValues]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "drop a",
      "argument 2 6",
      "drop bb",
      "initializer 2",
      "drop ccc",
      "assignment 3",
      "drop first",
      "returned 6",
      "elements 12 9",
      "payload 16",
      "field 25",
      "square",
      "square",
      "collect 4",
      "word",
      "later 36",
      "shelf 5",
      "drop dd",
      "drop eee",
      "moved 2 3 1",
      "drop second",
      "",
    ].join("\n"));
  }
  // `out` and `inout` take a variable of the parameter's own type, and a call
  // that may store null, or another class, ends what a check had proved.
  const outRefusal = resolve(directory, "out-exact-types.zs");
  const found = "expected Foundation.NSURL, found Foundation.NSURL | null";
  for (const [body, message] of [
    ["let link: Foundation.NSURL = made(); clear(out link);",
      "out parameter of type Foundation.NSURL | null needs a Foundation.NSURL | null binding, found Foundation.NSURL; the callee could store null"],
    ["let text: Foundation.NSMutableString = Foundation.NSMutableString.string(); change(inout text);",
      "inout parameter of type Foundation.NSString needs a Foundation.NSString binding, found Foundation.NSMutableString; the callee could store any Foundation.NSString"],
    ["let work: () => void = calm; risk(inout work);",
      "inout parameter of type () => void throws String needs a () => void throws String binding, found () => void; the callee could store any () => void throws String"],
    ["let square: Square = Square({ size: 3 }); fresh(out square);",
      "out parameter of trait type Shape needs a Shape binding, found Square; the callee could store a different implementor"],
    ["let shape: Shape = Square({ size: 3 }); if (shape instanceof Square) grow(inout shape);",
      'inout parameter of type Square needs a Square binding, found Shape; instanceof tells what "shape" holds, not what it is'],
    ["let link = maybe(); if (link != null) { clear(out link); show(link); }", found],
    ["let link = maybe(); if (link != null && drop(inout link)) show(link);", found],
    ["let link = maybe(); if (link == null) return 1; if (early) clear(out link); show(link);", found],
    ["let link = maybe(); if (link == null) return 1; for (const turn of [1, 2]) { show(link); clear(out link); }", found],
    ["let link = maybe(); if (link == null) return 1; let turn = 0; while (turn < 2) { show(link); turn = turn + 1; if (early) { clear(out link); continue; } }", found],
    ["let shape: Shape = Square({ size: 3 }); if (!(shape instanceof Square)) return 1; for (const turn of [1, 2]) { const size = shape.size; shape = Circle({ round: 9 }); }",
      "type Shape has no field size"],
    ["let link = maybe(); if (link != null) { const later = (): void => { show(link); }; clear(out link); later(); }",
      'out parameter of type Foundation.NSURL | null could change "link", which a closure borrows as Foundation.NSURL; use a move closure'],
  ] as const) {
    writeFileSync(outRefusal, [
      'import Foundation from "Foundation/Foundation.h";',
      "trait Shape { function side(): i32; }",
      "struct Square implements Shape { size: i32; function side(): i32 { return this.size; } }",
      "struct Circle implements Shape { round: i32; function side(): i32 { return 0; } }",
      "function clear(out link: Foundation.NSURL | null): void { link = null; }",
      "function drop(inout link: Foundation.NSURL | null): boolean { link = null; return true; }",
      "function change(inout text: Foundation.NSString): void { text = \"new\"; }",
      "function calm(): void {}",
      "function risk(inout work: () => void throws String): void {}",
      "function fresh(out shape: Shape): void { shape = Circle({ round: 9 }); }",
      "function grow(inout square: Square): void { square.size = square.size + 1; }",
      'function made(): Foundation.NSURL { return Foundation.NSURL.fileURLWithPath("/a"); }',
      "function maybe(): Foundation.NSURL | null { return made(); }",
      "function show(in link: Foundation.NSURL): void {}",
      `function use(early: boolean): i32 { ${body} return 0; }`,
      "function main(): i32 { return use(true); }",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", outRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, body).toBe(1);
    expect(refused.stderr, body).toContain(message);
  }
  // A closure that can run again keeps the reference it captured: moving it out
  // left the next run, and the closure's own release, with freed memory.
  const captureRefusal = resolve(directory, "captured-moves.zs");
  for (const [value, move] of [
    ["new Signal({ id: 1 })", "take(move kept)"],
    ["Option.some(new Signal({ id: 1 }))", "each(move kept)"],
    ["move (): i32 => signal.id", "call(move kept)"],
    ["weak signal", "watch(move kept)"],
    ["new Signal({ id: 1 })", "later(move (): i32 => take(move kept))"],
  ] as const) {
    writeFileSync(captureRefusal, [
      "class Signal { id: i32; }",
      "function take(signal: Signal): i32 { return signal.id; }",
      "function each(signal: Option<Signal>): i32 { return 1; }",
      "function call(action: () => i32): i32 { return action(); }",
      "function watch(signal: Weak<Signal>): i32 { return 1; }",
      "function later(action: () => i32): i32 { return action(); }",
      "function main(): i32 {",
      "  const signal = new Signal({ id: 2 });",
      `  const kept = ${value};`,
      `  const run = move (): i32 => ${move};`,
      "  return run();",
      "}",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", captureRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, move).toBe(1);
    expect(refused.stderr, move).toContain('error[Z0203]: cannot move captured value "kept" out of a closure that can run again');
    expect(refused.stderr, move).toContain('use "kept" without move; the closure keeps its own reference');
  }
  // A found value, or a view, is read until its last use. A branch that leaves
  // and a call that gets it by value end that earlier, and nothing else does.
  const foundRefusal = resolve(directory, "found-values.zs");
  for (const [body, message] of [
    ['match (rows.get("a")) { some(row) => { rows.clear(); show(row.name); } none => {} }',
      'cannot mutate "rows" while view "row" is live'],
    ['match (rows.get("a")) { some(row) => { const name = view row.name; if (yes) { rows.clear(); } show(name); } none => {} }',
      'cannot mutate "rows" while view'],
    ['match (rows.get("a")) { some(row) => { rows.set("b", Row({ name: copy row.name })); show(row.name); } none => {} }',
      'cannot mutate "rows" while view "row" is live'],
    ['match (rows.get("a")) { some(row) => { rows.set("b", Row({ name: `${row.name}${drop(inout rows)}` })); } none => {} }',
      'cannot mutate "rows" while view "row" is live'],
    ['match (rows.get("a")) { some(row) => { drop(inout rows); keep(copy row.name); } none => {} }',
      'cannot mutate "rows" while view "row" is live'],
    ["match (in some) { some(n) => { const first = view list[0]; if (n > 1) { list.clear(); } show(first); } none => {} }",
      'cannot mutate "list" while view "first" is live'],
    ["const size = unsafe { const first = view list[0]; if (yes) { list.clear(); } show(first); select 3; }; console.log(size);",
      'cannot mutate "list" while view "first" is live'],
    ["let lock = Mutex<i32>(1); const first = view list[0]; console.log(lock.withLock((inout n): i32 => { if (yes) { list.clear(); return 3; } return n; }), first);",
      'cannot mutate "list" while view "first" is live'],
    ["const first = view list[0]; while (yes) { if (yes) { list.clear(); continue; } show(first); }",
      'cannot mutate "list" while view "first" is live'],
    ["const first = view list[0]; const act = (): void => { if (yes) { list.clear(); return; } }; act(); show(first);",
      'cannot mutate "list" while view "first" is live'],
  ] as const) {
    writeFileSync(foundRefusal, [
      'import console from "std/console";',
      'import { Map } from "std/collections"; import { Mutex } from "std/sync";',
      "struct Row { name: String; }",
      "function show(in name: String): void { console.log(name); }",
      "function keep(name: String): void { console.log(name); }",
      "function drop(inout rows: Map<String, Row>): i32 { rows.clear(); return 1; }",
      "function main(): i32 {",
      '  let rows = Map<String, Row>(); rows.set("a", Row({ name: "one" }));',
      '  let list = Array<String>("one"); const some = Option.some(3); const yes = list.length == 1;',
      `  ${body}`,
      "  return 0;",
      "}",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", foundRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, body).toBe(1);
    expect(refused.stderr, body).toContain(message);
  }
  // Calling a closure makes the changes in its body, so each of these would
  // have read freed memory, or a value a check no longer proves.
  const closureRefusal = resolve(directory, "closure-changes.zs");
  for (const [body, message] of [
    ["for (const item of items) { reset(); show(item); }",
      'cannot call "reset" here: it changes "items", which this loop is reading'],
    ["for (const item of items) { run((): void => { reset(); }); show(item); }",
      'cannot call "reset" here: it changes "items", which this loop is reading'],
    ["const outer = (): void => { reset(); }; for (const item of items) { outer(); show(item); }",
      'cannot call "outer" here: it changes "items", which this loop is reading'],
    ["const empty = (): void => { box.clear(); }; for (const item of box.items) { empty(); show(item); }",
      'cannot call "empty" here: it changes "box", which this loop is reading'],
    ["let name: Option<String> = Option.some(items[0]); const drop = (): void => { name = Option.none; }; match (in name) { some(part) => { drop(); show(part); } none => {} }",
      'cannot call "drop" here: it changes "name", which this match is reading'],
    ["const first = view items[0]; reset(); console.log(`${first}`);",
      'cannot call "reset" while view "first" is live: it changes "items"'],
    ["lend(items, (): void => { items = Array<String>(); });",
      'this closure changes "items", which this call is using'],
    ["fill(inout items, (): void => { items = Array<String>(); });",
      'this closure changes "items", which this call is using'],
    ["if (shape instanceof Square) { change(); size = shape.size; }", "type Shape has no field size"],
    ["if (shape instanceof Square) { run((): void => { change(); }); size = shape.size; }", "type Shape has no field size"],
    ["while (shape instanceof Square && size < 9) { size = size + shape.size; change(); size = size + shape.size; }",
      "type Shape has no field size"],
  ] as const) {
    writeFileSync(closureRefusal, [
      'import console from "std/console";',
      "trait Shape { function side(): i32; }",
      "struct Square implements Shape { size: i32; function side(): i32 { return this.size; } }",
      "struct Circle implements Shape { round: i32; function side(): i32 { return 0; } }",
      "class Box { items: Array<String>; function clear(inout this): void { this.items = Array<String>(); } }",
      "function show(in item: String): void {}",
      "function run(in work: () => void): void { work(); }",
      "function lend(in items: Array<String>, in work: () => void): void { work(); }",
      "function fill(inout items: Array<String>, in work: () => void): void { work(); }",
      "function main(): i32 {",
      '  let items = Array<String>("one"); let size = 0;',
      '  let box = new Box({ items: Array<String>("two") });',
      "  let shape: Shape = Square({ size: 3 });",
      "  const reset = (): void => { items = Array<String>(); };",
      "  const change = (): void => { shape = Circle({ round: 9 }); };",
      `  ${body}`,
      "  return size;",
      "}",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", closureRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, body).toBe(1);
    expect(refused.stderr, body).toContain(message);
  }
  // What can't be hashed is refused where it is written.
  const hashRefusal = resolve(directory, "hash-refusal.zs");
  for (const [added, message] of [
    ["this.loose", "Hasher.add cannot hash Loose"],
    ["[1, 2]", "Hasher.add cannot hash i32[2]"],
    ["Size.big(3)", "Hasher.add cannot hash Size"],
    ["Option.none", "Hasher.add cannot hash Option.none"],
    ["1, 2", "Hasher.add expects exactly one value"],
  ]) {
    writeFileSync(hashRefusal, [
      'import { Hashable, Hasher } from "std/hash";',
      "readonly struct Loose { x: i32; }",
      "enum Size { small, big i32 }",
      "readonly struct Key implements Hashable {",
      "  loose: Loose;",
      "  function equals(in other: Key): boolean { return this.loose.x == other.loose.x; }",
      `  function hash(inout hasher: Hasher): void { hasher.add(${added}); }`,
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", hashRefusal],
      { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    expect(refused.status, added).toBe(1);
    expect(refused.stderr, added).toContain(message);
  }
  // A bare `Option.none` has no type to refuse, and once reached the C compiler.
  const optionRefusal = resolve(directory, "option-compare.zs");
  for (const comparison of ["found != Option.none", "Option.none == found"]) {
    writeFileSync(optionRefusal, [
      'import console from "std/console";',
      "function main(): i32 {",
      "  const found: Option<i32> = Option.some(3);",
      `  console.log(${comparison});`,
      "  return 0;",
      "}",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", optionRefusal], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.notEqual(refused.status, 0, comparison);
    assert.match(refused.stderr, /cannot compare an Option; use match to see whether it has a value/);
  }
  // `Map.update` lends a value that lies in the map to an inline closure.
  const updated = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-map-updates.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  expect(updated.status, updated.stderr).toBe(0);
  expect(updated.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "")).toBe(readFileSync(resolve(projectRoot, "tests/fixtures/native-map-updates.txt"), "utf8"));
  // A map can keep lists, texts, sets and other maps.
  const kept = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-maps-of-collections.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  expect(kept.status, kept.stderr).toBe(0);
  expect(kept.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "")).toBe(readFileSync(resolve(projectRoot, "tests/fixtures/native-maps-of-collections.txt"), "utf8"));
  const updateRefusal = resolve(directory, "map-updates.zs");
  for (const [body, message] of [
    ['counts.update("a", 0, (inout n): void => { counts.clear(); n = 1; });',
      'cannot use "counts" here: its update is still running'],
    ['counts.update("a", 0, (inout n): void => { n = other + i32(counts.length); });',
      'cannot use "counts.length" here: its update is still running'],
    ['site.hits.update("a", 0, (inout n): void => { site.hits.set("b", 1); });',
      'cannot use "site.hits" here: its update is still running'],
    ['const empty = (): void => { counts.clear(); }; counts.update("a", 0, (inout n): void => { empty(); n = 1; });',
      'cannot change "counts" here: this call is still using "counts"'],
    ['const fixed: readonly Map<String, i32> = counts.freeze(); fixed.update("a", 0, (inout n): void => { n = 1; });',
      'readonly collection has no mutating method "update"'],
    ['lent.update("a", 0, (inout n): void => { n = 1; });',
      'mutable collection method "update" requires addressable let storage'],
    ['counts.update("a", 0, bump);', "Map.update expects a key, a starting value, and one inline closure"],
    ['counts.update("a", (inout n): void => { n = 1; });',
      "Map.update expects a key, a starting value, and one inline closure"],
    ['counts.update("a", 0, (n): void => {});', "Map.update closure parameters require `in` or `inout`"],
    ['counts.update("a", 0, (in n): void => { n = 1; });', 'cannot assign to immutable binding "n"'],
    ['counts.update("a", "zero", (inout n): void => { n = 1; });', "expected i32, found String"],
    ['counts.update(4, 0, (inout n): void => { n = 1; });', "expected String"],
    ['counts.update("a", 0, (inout n): void throws String => { n = try risky(); });', "throwing call requires `attempt` or `try`"],
  ] as const) {
    writeFileSync(updateRefusal, [
      'import { Map } from "std/collections";',
      "class Site { hits: Map<String, i32>; }",
      "function bump(inout n: i32): void { n = n + 1; }",
      'function risky(): i32 throws String { throw "no"; }',
      "function change(in lent: Map<String, i32>): void {",
      "  let counts = Map<String, i32>(); const other = 1;",
      "  let site = new Site({ hits: Map<String, i32>() });",
      `  ${body}`,
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", updateRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, body).toBe(1);
    expect(refused.stderr, body).toContain(message);
  }
  // What a call, an operator, or a template was lent stays as it is until all of
  // it is done: most of these read freed memory.
  const argumentRefusal = resolve(directory, "argument-changes.zs");
  const changedItems = 'cannot change "items" here: this call is still using "items[0]"';
  for (const [body, message] of [
    ["same(items[0], put(inout items));", changedItems],
    ["same(items[0], grow(inout items));", changedItems],
    ["same(items[0], other == name ? put(inout items) : copy other);", changedItems],
    ["same(items[0], text(put(inout items).byteLength));", changedItems],
    ["const reset = (): String => { items = Array<String>(); return text(2); }; same(items[0], reset());", changedItems],
    ["if (items[0].startsWith(put(inout items))) return 1;", changedItems],
    ["same(box.items[0], box.clear());", 'cannot change "box" here: this call is still using "box.items[0]"'],
    ["same(shelf.box.items[0], shelf.box.clear());",
      'cannot change "shelf.box" here: this call is still using "shelf.box.items[0]"'],
    ["console.log(items[0], put(inout items));", changedItems],
    ["size = count(items, put(inout items));", 'cannot change "items" here: this call is still using "items"'],
    ["if (items[0] == put(inout items)) return 1;", 'cannot change "items" here: this expression is still using "items[0]"'],
    ["console.log(`${items[0]} ${put(inout items)}`);", 'cannot change "items" here: this expression is still using "items[0]"'],
    ["same(items[0], eat(move items));", 'cannot move "items" here: this call is still using "items[0]"'],
    ["if (items[0] == eat(move items)) return 1;", 'cannot move "items" here: this expression is still using "items[0]"'],
    ["same(name, eatName(move name));", 'cannot move "name" here: this call is still using "name"'],
    ["same(name, rename(inout name));", 'cannot change "name" here: this call is still using "name"'],
    ["console.log(`${name} ${rename(inout name)}`);", 'cannot change "name" here: this expression is still using "name"'],
    ["items.push(put(inout items));", 'cannot change "items" here: this call is still using "items"'],
    // A number lent with `in` isn't a copy.
    ["within(size, bump(inout size));", 'cannot change "size" here: this call is still using "size"'],
  ] as const) {
    writeFileSync(argumentRefusal, [
      'import console from "std/console";',
      "class Box { items: Array<String>; function clear(inout this): String { this.items = Array<String>(); return text(3); } }",
      "class Shelf { box: Box; }",
      "function text(n: usize): String { return `a piece of text ${n}`; }",
      "function put(inout items: Array<String>): String { items = Array<String>(); return text(7); }",
      "function grow(inout items: Array<String>): String { items.push(text(3)); return text(5); }",
      "function eat(items: Array<String>): String { return text(items.length); }",
      "function eatName(name: String): String { return text(name.byteLength); }",
      "function rename(inout name: String): String { name = text(8); return text(9); }",
      "function same(in left: String, right: String): void { console.log(`${left} ${right}`); }",
      "function count(items: Slice<String>, other: String): usize { return items.length + other.byteLength; }",
      "function bump(inout n: usize): usize { n = n + 1; return n; }",
      "function within(in left: usize, right: usize): void {}",
      "function main(): i32 {",
      "  let items = Array<String>(text(1)); let name = text(2); const other = text(6); let size: usize = 0;",
      "  let box = new Box({ items: Array<String>(text(1)) }); let shelf = new Shelf({ box });",
      `  ${body}`,
      "  return size == 0 ? 0 : 1;",
      "}",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", argumentRefusal], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    expect(refused.status, body).toBe(1);
    expect(refused.stderr, body).toContain(message);
    expect(refused.stderr, body).toContain("in its own statement first");
  }
  // What the bound does not give. A main-thread type is refused at the call
  // that chose it, with a note at the conversion.
  const boundedRefusal = resolve(directory, "trait-bounded-refusal.zs");
  for (const [members, expected] of [
    ["function f<T: Shape>(inout x: T): void { change(inout x); }",
      /:8:49: error: inout parameter of trait type Shape needs a Shape binding, found T/],
    ["function f<T>(x: T): f64 { return boxed(move x); }", /:8:41: error: expected Shape, found T/],
    ["function f<S: Source<String>>(x: S): i32 { return number(move x); }",
      /:8:58: error: expected Source<i32>, found S/],
    ["function f<T: Shape>(x: T): f64 { return boxed(x); }\n@thread(main) function area(): f64 { return f(new Pane()); }",
      /:9:46: error: Pane is bound to thread\.main.*\(in specialization f<T = Pane>\)\n.*:8:48: note: the Pane becomes a Shape value here/],
    ["struct Tool { function f<T: Shape>(x: T): f64 { return boxed(x); } }\n"
      + "@thread(main) function area(): f64 { return Tool({}).f(new Pane()); }",
      /:9:55: error: Pane is bound to thread\.main.*\(in specialization f<T = Pane>\)\n.*:8:62: note: the Pane becomes a Shape value here/],
  ] as const) {
    writeFileSync(boundedRefusal, [
      "trait Shape { function area(): f64; }",
      "trait Source<T> { function get(): T; }",
      "@thread(main) class Pane implements Shape { constructor() {} function area(): f64 { return 9.0; } }",
      "struct Square implements Shape { side: f64; function area(): f64 { return this.side; } }",
      "function boxed(shape: Shape): f64 { return shape.area(); }",
      "function change(inout shape: Shape): void { shape = Square({ side: 1.0 }); }",
      "function number(source: Source<i32>): i32 { return source.get(); }",
      members,
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const refused = spawnSync(driver, ["check", boundedRefusal], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(refused.status, 1, members);
    assert.match(refused.stderr, expected);
  }
  // A trait value meets a bound on its own trait, whose body then calls
  // through the value; a value of type Iterator<T> steps in a loop.
  const selfBoundProgram = resolve(directory, "trait-self-bound");
  const selfBoundBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-trait-self-bound.zs"), selfBoundProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(selfBoundBuild.status, 0, selfBoundBuild.stderr);
  const sanitizedSelfBound = resolve(directory, "trait-self-bound-sanitized");
  const sanitizedSelfBoundBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${selfBoundProgram}.c`, "-o", sanitizedSelfBound,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedSelfBoundBuild.status, 0, sanitizedSelfBoundBuild.stderr);
  for (const program of [selfBoundProgram, sanitizedSelfBound]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, [
      "lent 3",
      "drop abc",
      "owned 3",
      "grown 9",
      "outer 6",
      "total 15",
      "explicit 25",
      "word",
      "shelf 8",
      "disk 42",
      "sum 6",
      "step 2",
      "step 1",
      "drop shelf",
      "drop zz",
      "",
    ].join("\n"));
  }
  // A requirement a trait value cannot call keeps the trait from meeting its
  // own bound, and the error names it.
  const selfBoundRefusal = resolve(directory, "trait-self-bound-refusal.zs");
  for (const [members, expected] of [
    ["trait Mapped { function size(): i32; function map<U>(x: U): U; }\n"
      + "class Shelf<T: Mapped> { constructor() {} }\n"
      + "function g(in x: Shelf<Mapped>): i32 { return 1; }",
      /Mapped does not satisfy Mapped for T in "Shelf"; its requirement "map" cannot be called through a trait value/],
    ["trait Source<T> { function get(): T; }\n"
      + "function f<S: Source<i32>>(in x: S): i32 { return x.get(); }\n"
      + "function g(in x: Source<String>): i32 { return f(x); }",
      /Source<String> does not satisfy Source<i32> for S in "f"\n/],
  ] as const) {
    writeFileSync(selfBoundRefusal, `${members}\nfunction main(): i32 { return 0; }\n`);
    const refused = spawnSync(driver, ["check", selfBoundRefusal], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(refused.status, 1, members);
    assert.match(refused.stderr, expected);
  }
  // A function type nested in an unused declaration's optional, Array, or
  // function type gets its own C definition (native emitted the wrapper
  // around an undefined function type before).
  const nestedFunctionTypesProgram = resolve(directory, "unused-nested-function-types");
  const nestedFunctionTypesBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-unused-nested-function-types.zs"), nestedFunctionTypesProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(nestedFunctionTypesBuild.status, 0, nestedFunctionTypesBuild.stderr);
  const sanitizedNestedFunctionTypes = resolve(directory, "unused-nested-function-types-sanitized");
  const sanitizedNestedFunctionTypesBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${nestedFunctionTypesProgram}.c`, "-o", sanitizedNestedFunctionTypes,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedNestedFunctionTypesBuild.status, 0, sanitizedNestedFunctionTypesBuild.stderr);
  for (const program of [nestedFunctionTypesProgram, sanitizedNestedFunctionTypes]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "plain\n");
  }
  // A match consumes an awaited value that owns cleanup, in main, in another
  // async function, in a loop, and with an arm that suspends: Stage 0 runs
  // the `attempt await` subjects but refuses `match (await f())` (Z0700).
  const matchAwaitProgram = resolve(directory, "async-match-await-subject");
  const matchAwaitBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-async-match-await-subject.zs"), matchAwaitProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(matchAwaitBuild.status, 0, matchAwaitBuild.stderr);
  const sanitizedMatchAwait = resolve(directory, "async-match-await-subject-sanitized");
  const sanitizedMatchAwaitBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${matchAwaitProgram}.c`, "-o", sanitizedMatchAwait,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedMatchAwaitBuild.status, 0, sanitizedMatchAwaitBuild.stderr);
  for (const program of [matchAwaitProgram, sanitizedMatchAwait]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, "made1\nfailed 2 bad2\nignored\nlater made4\nfound0\nfound2\nfound 2\n");
  }
  // An Option of a class, a Weak, a function value, or a sending channel
  // endpoint is shared like what it holds: read, aliased, spread, matched, passed from a field, and captured
  // by move closures, each Signal released once. Stage 0 refuses reading the
  // field (Z0204).
  const optionSharingRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-option-class-sharing/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(optionSharingRun.status, 0, optionSharingRun.stderr);
  assert.equal(optionSharingRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "2 2 2 2 3 4 0", "5 5 6 6", "7 7 14", "2 42",
    "released 7", "released 6", "released 5", "released 4", "released 3", "released 2", "released 1", "",
  ].join("\n"));
  // A by-value match consumes a local shared Option: its arm owns and
  // releases the payload, so matching the local again is a use after move.
  const sharedOptionReuse = resolve(directory, "shared-option-reuse.zs");
  writeFileSync(sharedOptionReuse, [
    "function read(watch: Option<() => i32>): i32 {",
    "  const value = watch;",
    "  const missing = match (value) { some(_) => false; none => true; };",
    "  if (missing) return -1;",
    "  return match (value) { some(action) => action(); none => -1; };",
    "}",
    "function main(): i32 { return read(Option.some((): i32 => 0)); }",
    "",
  ].join("\n"));
  const sharedOptionReuseCheck = spawnSync(driver, ["check", sharedOptionReuse], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sharedOptionReuseCheck.status, 1, sharedOptionReuseCheck.stderr);
  assert.ok(sharedOptionReuseCheck.stderr.includes(
    `${sharedOptionReuse}:5:17: error[Z0201]: use of moved value "value"`,
  ), sharedOptionReuseCheck.stderr);
  // A Weak type naming a non-class is Stage 0's diagnostic, not a lowering
  // internal compiler error.
  const weakNonClass = resolve(directory, "weak-non-class.zs");
  writeFileSync(weakNonClass, "struct S { w: Option<Weak<i32>>; }\nfunction main(): i32 { return 0; }\n");
  const weakNonClassCheck = spawnSync(driver, ["check", weakNonClass], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(weakNonClassCheck.status, 1, weakNonClassCheck.stderr);
  assert.ok(weakNonClassCheck.stderr.includes(
    `${weakNonClass}:1:15: error: Weak requires a class type, found "i32"`,
  ), weakNonClassCheck.stderr);
  // An empty array literal is Stage 0's diagnostic wherever it appears, not a
  // lowering internal compiler error.
  const emptyArray = resolve(directory, "empty-array.zs");
  writeFileSync(emptyArray, "struct Bag { items: Array<i32>; }\nfunction main(): i32 {\n  const bag = Bag({ items: [] });\n  return 0;\n}\n");
  const emptyArrayCheck = spawnSync(driver, ["check", emptyArray], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(emptyArrayCheck.status, 1, emptyArrayCheck.stderr);
  assert.ok(emptyArrayCheck.stderr.includes(
    `${emptyArray}:3:28: error: cannot infer an empty fixed array; provide at least one element`,
  ), emptyArrayCheck.stderr);
  // A syntax error inside an expression is reported where Stage 0 reports
  // it, not as a Z1000 tier boundary: here a `;` after a nested match arm.
  const strayArmSemicolon = resolve(directory, "stray-arm-semicolon.zs");
  writeFileSync(strayArmSemicolon, [
    "function pick(outer: Option<Option<i32>>): i32 {",
    "  return match (outer) {",
    "    some(inner) => match (inner) {",
    "      some(value) => value;",
    "      none => 0;",
    "    };",
    "    none => -1;",
    "  };",
    "}",
    "function main(): i32 { return pick(Option<Option<i32>>.none) + 1; }",
    "",
  ].join("\n"));
  const strayArmSemicolonCheck = spawnSync(driver, ["check", strayArmSemicolon], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(strayArmSemicolonCheck.status, 1, strayArmSemicolonCheck.stderr);
  assert.ok(strayArmSemicolonCheck.stderr.includes(
    `${strayArmSemicolon}:6:6: error: expected an enum variant name, found ;`,
  ), strayArmSemicolonCheck.stderr);
  // Trait values (native only; Stage 0 reports `unknown type`): each rule
  // below, then the lowering boundaries for async requirements and generic
  // traits.
  const traitShape = [
    "import { thread } from \"std/thread\";",
    "trait Shape {",
    "  function area(): i32;",
    "  function grow(inout this, by: i32): void;",
    "  function pick<T>(value: T): T;",
    "}",
    "struct Square implements Shape {",
    "  side: i32;",
    "  function area(): i32 { return this.side * this.side; }",
    "  function grow(inout this, by: i32): void { this.side = this.side + by; }",
    "  function pick<T>(value: T): T { return value; }",
    "}",
    "",
  ].join("\n");
  const traitSource = resolve(directory, "trait-values.zs");
  for (const [body, message] of [
    ["struct Bad implements Shape {\n  function area(): i32 { return 1; }\n}\nfunction main(): i32 { return 0; }",
      'struct "Bad" does not implement Shape.grow'],
    ["struct Bad implements Shape {\n  function area(): i64 { return 1; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\nfunction main(): i32 { return 0; }",
      "method Bad.area does not match trait requirement Shape.area"],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s.pick(3);\n}",
      'generic method "pick" cannot be called on a Shape trait value'],
    ["function reshape(inout s: Shape): void {}\nfunction main(): i32 {\n  let sq = Square({ side: 2 });\n  reshape(inout sq);\n  return 0;\n}",
      "inout parameter of trait type Shape needs a Shape binding, found Square"],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  s.grow(1);\n  return 0;\n}",
      'mutable method "grow" cannot be called through immutable binding "s"'],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  const t = copy s;\n  return 0;\n}",
      "type Shape cannot be explicitly copied"],
    ["function take(s: Shape): i32 { return s.area(); }\nfunction main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  const a = take(s);\n  return s.area();\n}",
      'use of moved value "s"'],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s.side;\n}",
      "type Shape has no field side"],
    ["struct Other { x: i32; }\nfunction main(): i32 {\n  const s: Shape = Other({ x: 1 });\n  return 0;\n}",
      "expected Shape, found Other"],
    ["@thread(main)\nclass Panel implements Shape {\n  width: i32;\n  function area(): i32 { return this.width; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\n@thread(main)\nfunction main(): i32 {\n  const s: Shape = new Panel({ width: 2 });\n  return 0;\n}",
      "Panel is bound to thread.main, so it can become a Shape value only if Shape is marked `@thread(main)`"],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  const handle = thread.spawn(move () => s.area());\n  return handle.join();\n}",
      'capture "s" of type Shape cannot cross a native thread boundary'],
    ["@thread(main)\ntrait View {\n  function measure(): i32;\n}\nfunction measureIt(in view: View): i32 {\n  return view.measure();\n}\nfunction main(): i32 { return 0; }",
      'method "View.measure" requires thread.main executor context'],
    // An async method awaited through a trait value runs in its general
    // frame; one the frame cannot take is reported at the method.
    ["@thread(main)\ntrait Panel {\n  async function refresh(key: i32): i32;\n}\n@thread(main)\nclass Screen implements Panel {\n  constructor() {}\n  async function refresh(key: i32): i32 { return key + 1; }\n}\nasync function main(): i32 {\n  const panel: Panel = new Screen();\n  return await panel.refresh(1);\n}",
      "error[Z1000]: async method Screen.refresh is awaited through a trait value, so it must run in the native general async frame, which cannot take it yet: it runs on a bound executor"],
    // A generic trait constraint holds only at its type arguments.
    ["trait Holder<T> {\n  function get(): T;\n}\nstruct Cell<T> implements Holder<T> {\n  value: T;\n  function get(): T { return copy this.value; }\n}\nfunction want<S: Holder<i32>>(in s: S): i32 {\n  return s.get();\n}\nfunction main(): i32 {\n  const cell = Cell<String>({ value: \"x\" });\n  return want(cell);\n}",
      'Cell<String> does not satisfy Holder<i32> for S in "want"'],
    ["trait Holder<T> {\n  function get(): T;\n}\nstruct Cell<T> implements Holder<T> {\n  value: T;\n  function get(): T { return copy this.value; }\n}\nstruct Wrap<S: Holder<i32>> {\n  inner: S;\n}\nfunction main(): i32 {\n  const wrap = Wrap<Cell<String>>({ inner: Cell<String>({ value: \"x\" }) });\n  return 0;\n}",
      'Cell<String> does not satisfy Holder<i32> for S in "Wrap"'],
    ["class Effect {\n  label: String;\n  function finish(move this): i32 { return 1; }\n}\nfunction main(): i32 { return 0; }",
      "class methods cannot declare `move this`; ARC references may have aliases"],
    // Stage 0's member rules: a duplicate is an error at its second
    // declaration, not a member that lookups then report as missing.
    ["struct Options { animate: boolean = false; }\nclass Ref {\n  function center(): void {}\n  function center(options: Options): void {}\n}\nfunction main(): i32 {\n  const r = new Ref({});\n  r.center(Options());\n  return 0;\n}",
      'duplicate member "center" in class "Ref"'],
    ["struct Point {\n  x: i32;\n  function x(): i32 { return 1; }\n}\nfunction main(): i32 { return 0; }",
      'duplicate member "x" in struct "Point"'],
    ["trait Named {\n  function name(): String;\n  function name(): String;\n}\nfunction main(): i32 { return 0; }",
      'duplicate method "name" in trait "Named"'],
    ["enum Mode {\n  on,\n  on,\n}\nfunction main(): i32 { return 0; }",
      'duplicate variant "on"'],
    // `instanceof` on a trait value names a struct or class that can be one,
    // on a value in storage. The narrowed binding follows the move rules.
    ["struct Plain { n: i32; }\nfunction main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s instanceof Plain ? 1 : 0;\n}",
      "Plain does not implement Shape, so a Shape value is never one"],
    ["struct Pair<V> implements Shape {\n  value: V;\n  function area(): i32 { return 1; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\nfunction main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s instanceof Pair ? 1 : 0;\n}",
      "instanceof needs the type arguments of Pair, as in Pair<...>"],
    ["trait Other { function name(): i32; }\nfunction main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s instanceof Other ? 1 : 0;\n}",
      "instanceof on a Shape value expects a struct or class that implements Shape"],
    ["@thread(main)\nclass Panel implements Shape {\n  function area(): i32 { return 1; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\nfunction main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  return s instanceof Panel ? 1 : 0;\n}",
      "Panel is bound to thread.main and Shape is not, so a Shape value is never one"],
    ["function make(): Shape { return Square({ side: 1 }); }\nfunction main(): i32 { return make() instanceof Square ? 1 : 0; }",
      "instanceof needs a Shape value in storage; bind it to a name first"],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  if (!(s instanceof Square)) return 1;\n  return s instanceof Square ? 0 : 1;\n}",
      '"s" is already narrowed to Square here; instanceof has nothing to check'],
    ["struct Named implements Shape {\n  name: String;\n  function area(): i32 { return 1; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\nfunction take(n: Named): i32 { return 0; }\nfunction f(in s: Shape): i32 {\n  if (s instanceof Named) return take(s);\n  return 0;\n}\nfunction main(): i32 { return 0; }",
      'cannot move borrowed parameter "s"'],
    ["struct Named implements Shape {\n  name: String;\n  function area(): i32 { return 1; }\n  function grow(inout this, by: i32): void {}\n  function pick<T>(value: T): T { return value; }\n}\nfunction take(n: Named): i32 { return 0; }\nfunction main(): i32 {\n  const s: Shape = Named({ name: \"n\" });\n  if (s instanceof Named) {\n    const n = take(s);\n  }\n  return s.area();\n}",
      'value "s" may have been moved on another control-flow path'],
    ["function main(): i32 {\n  const s: Shape = Square({ side: 2 });\n  if (s instanceof Square) {\n    const f = () => s.side;\n  }\n  return 0;\n}",
      'a closure cannot capture "s" while instanceof narrows it to Square; capture a copy instead'],
  ]) {
    writeFileSync(traitSource, `${traitShape}${body}\n`);
    const traitCheck = spawnSync(driver, ["check", traitSource], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(traitCheck.status, 1, traitCheck.stderr);
    assert.ok(traitCheck.stderr.includes(message), `${message}\n${traitCheck.stderr}`);
  }
  // On a trait, as on any type, `@thread(any)` means it is not pinned.
  writeFileSync(traitSource, `${traitShape}@thread(any)\ntrait Drawn {\n  function draw(): i32;\n}\nfunction main(): i32 { return 0; }\n`);
  const unpinnedTrait = spawnSync(driver, ["check", traitSource], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(unpinnedTrait.status, 0, unpinnedTrait.stderr);
  // Trait values run: struct implementors boxed and class implementors held
  // by reference in one array, a trait-typed struct field, generic
  // implementors, `inout this`, `move this`, throwing requirements, and
  // generic trait instances across modules, with each value dropped exactly once.
  const traitValuesProgram = resolve(directory, "trait-values");
  const traitValuesBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-trait-values/main.zs"),
    traitValuesProgram], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(traitValuesBuild.status, 0, traitValuesBuild.stderr);
  const traitValuesExpected = "[left]<z.dev><docs> 250 2.5\npending 2\nmemo:tick memo:tick fx:tick 7 9\nparse 3 -1\nsource 12 a;b; r;r;\n";
  const sanitizedTraitValues = resolve(directory, "trait-values-sanitized");
  const sanitizedTraitValuesBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${traitValuesProgram}.c`, "-o", sanitizedTraitValues,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedTraitValuesBuild.status, 0, sanitizedTraitValuesBuild.stderr);
  for (const program of [traitValuesProgram, sanitizedTraitValues]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, traitValuesExpected);
  }
  // `instanceof` on a trait value: one vtable compare, constant false for an
  // implementor never converted. The narrowed local reads and mutates the
  // implementor in place; moving it out frees the box; a class is shared;
  // generic implementors, borrowed parameters, and async frames too, and the
  // rest of a loop body after a negated check that continues or breaks.
  const traitInstanceProgram = resolve(directory, "trait-instanceof");
  const traitInstanceBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-trait-instanceof/main.zs"),
    traitInstanceProgram], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(traitInstanceBuild.status, 0, traitInstanceBuild.stderr);
  const traitInstanceExpected = "in place 2 16 note\n17 false false\nmoved/3\nline back bound\nguarded true\ncopies 8 4 4\n8 line\nsecond second second\n41 10 false false\nloops 12\n13\n";
  const sanitizedTraitInstance = resolve(directory, "trait-instanceof-sanitized");
  const sanitizedTraitInstanceBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${traitInstanceProgram}.c`, "-o", sanitizedTraitInstance,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedTraitInstanceBuild.status, 0, sanitizedTraitInstanceBuild.stderr);
  for (const program of [traitInstanceProgram, sanitizedTraitInstance]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, traitInstanceExpected);
  }
  // A deinit converts to, checks, and calls through trait values; it was
  // emitted before the trait runtime, which clang refused.
  const deinitTraitRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-deinit-trait-values.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(deinitTraitRun.status, 0, deinitTraitRun.stderr);
  assert.equal(deinitTraitRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "first second\nmade held\ndeinit true true held parting badge\n");
  // Async requirements through trait values: each vtable entry starts the
  // implementor's general frame. Across modules, for a generic implementor
  // and a generic trait, borrowed and `inout` receivers, a consuming struct,
  // a throwing requirement, a value a frame owns across awaits, blocking
  // awaits in a non-frame main, and a spawned child.
  const traitAsyncCases: [string, string][] = [
    ["main", "disk t-disk-2 6 -1\nboxed t-boxed-2 4 0\n15 16\nowned:1 kept:2 15\n"],
    ["spawn", "18\n"],
  ];
  for (const [entry, expected] of traitAsyncCases) {
    const traitAsyncProgram = resolve(directory, `trait-async-${entry}`);
    const traitAsyncBuild = spawnSync(driver, ["build",
      resolve(projectRoot, `tests/fixtures/native-trait-async/${entry}.zs`), traitAsyncProgram],
    { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(traitAsyncBuild.status, 0, traitAsyncBuild.stderr);
    const sanitizedTraitAsync = resolve(directory, `trait-async-${entry}-sanitized`);
    const sanitizedTraitAsyncBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
      "-fno-sanitize-recover=all", `${traitAsyncProgram}.c`, "-o", sanitizedTraitAsync,
    ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(sanitizedTraitAsyncBuild.status, 0, sanitizedTraitAsyncBuild.stderr);
    for (const program of [traitAsyncProgram, sanitizedTraitAsync]) {
      const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, run.stderr);
      assert.equal(run.stdout, expected);
    }
  }
  // Traits with no implementor still get vtable layouts, whose requirement
  // types are emitted; a struct built through a transparent alias is a
  // borrowed temporary, as when built by its own name; a generic alias's
  // fields take its target's type arguments.
  const declarationCases: [string, string][] = [
    ["native-unused-trait", "plain 3\n"],
    ["native-alias-borrowed-temporary", "true 9 5 false\n"],
    ["native-generic-alias-fields", "23 a-b 2 1 6\n"],
    // A closure literal is an enum payload (native stopped with an internal error).
    ["native-enum-closure-payload", "closure-captured field block! some\n"],
    // An inferred generic literal boxes as its instance in a trait field
    // (native emitted the bare generic's C name).
    ["native-inferred-generic-trait-field", "Hello 3 xy\n"],
    // An integer alias indexes (native refused it).
    ["native-alias-index", "8 10\n"],
    // A closure's signature infers a literal's or a call's type parameters
    // natively; Stage 0 refuses both.
    ["native-closure-generic-inference", "closure! 42 wrapped 40 15\n"],
    // A call whose expected result settles a type parameter before its
    // arguments settle the others: functions, methods, generic classes'
    // methods, and static methods, nested four deep, the caller's type
    // parameters named like the callee's or not (native specialized the
    // callee with its type arguments in the order inference found them).
    ["native-generic-inferred-order", "got 3 20 deep true 8 method 4 static 5 true started 8\n"],
    // A list closed by `)` or `>` takes a trailing comma natively; Stage 0
    // refuses it outside literals, imports, patterns, and enums.
    ["native-trailing-comma", "7 2 7 2 9 3 5 12\n"],
    // A raw function initializes its own `out` parameters (native refused
    // them as possibly uninitialized).
    ["native-raw-out-parameter", "45 22 44\n"],
    // Raw functions in place of raw expressions: each parameter kind, a
    // cstring parameter, a void result, a call from a closure and from a
    // method, and a raw call as the operand of an operator.
    ["native-raw-expression", "45 22 44 114 15 5 2.5 15 24\n"],
    // embed.bytes inside bodies, generic instances included, reads its file
    // relative to its own module (native emitted the call itself as C).
    ["native-embed-expression", "3 24\n12 12 3 97 12 84 7\n"],
    ["native-generic-closure-executor", "2 2 2 3 10 4\n"],
    // A closure lent to a proven non-escaping callback runs on its caller's executor.
    ["native-callback-executor", "3 6 12 4\n"],
    // A stored function value passed to a borrowed parameter is lent in place by
    // async functions and methods, methods, constructors, static methods, and
    // stored async closures, as by a function (native emitted C that took the
    // address of a fresh reference).
    ["native-lent-function-values",
      "4 4 4\n44 44\n44 88 88 44\n32 76 44\n44 44\n12\n120\n"],
    // A function's own name passed to an `in` parameter is a value the caller
    // holds for the call (native emitted the bare name, or C that took the
    // address of a fresh value).
    ["native-named-function-borrow", "8 7 7 42\n8 8\n8 7\n8 15 8\n8 8\n8\n"],
    // A closure's function-typed parameter passed on to a named function is
    // that local, not a module function (native stopped with an internal error).
    ["native-closure-parameter-function-values", "7 7! 7 7 7 5 9 8 7 1\n"],
    // A closure's parameters and locals are scoped to it: a sibling closure,
    // the enclosing function, and module names never type them, nor they
    // those (native emitted C that called a function value directly).
    ["native-closure-parameter-shadowing", "2 1 10 8 outer\n4 6 30 30 4\n6 p 16 s\n"],
  ];
  for (const [fixture, expected] of declarationCases) {
    const declarationProgram = resolve(directory, fixture);
    const declarationBuild = spawnSync(driver, ["build",
      resolve(projectRoot, `tests/fixtures/${fixture}/main.zs`), declarationProgram],
    { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(declarationBuild.status, 0, declarationBuild.stderr);
    const sanitizedDeclaration = resolve(directory, `${fixture}-sanitized`);
    const sanitizedDeclarationBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
      "-fno-sanitize-recover=all", `${declarationProgram}.c`, "-o", sanitizedDeclaration,
    ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(sanitizedDeclarationBuild.status, 0, sanitizedDeclarationBuild.stderr);
    for (const program of [declarationProgram, sanitizedDeclaration]) {
      const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
      assert.equal(run.status, 0, run.stderr);
      assert.equal(run.stdout, expected);
    }
  }
  // A closure's type reads as its signature in a mismatch, not as the
  // checker's internal marker.
  const closureMismatch = resolve(directory, "closure-mismatch.zs");
  writeFileSync(closureMismatch, [
    "struct Holder { run: () => i32; }",
    "function main(): i32 {",
    "  const text = move () => \"s\";",
    "  const holder = Holder({ run: text });",
    "  return holder.run();",
    "}",
    "",
  ].join("\n"));
  const closureMismatchCheck = spawnSync(driver, ["check", closureMismatch],
    { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(closureMismatchCheck.status, 1, closureMismatchCheck.stderr);
  assert.ok(closureMismatchCheck.stderr.includes("4:32: error: expected () => i32, found () => String"),
    closureMismatchCheck.stderr);
  // `if comptime` and std/build (native only; Stage 0 reports `comptime` as a
  // syntax error and std/build as an unknown module). Each build mode lowers
  // only its live branch, so the other branch's text never reaches the C;
  // constants built from build facts work across modules and through a
  // namespace import.
  const comptimeCases: [string, string, string][] = [
    ["main", "debug-only-branch\nverbose\ndebugging\nruntime check\nflag false retries 1\n",
      "release-only-branch\nfast\nflag true retries 3\n"],
    ["shapes", "3 7 1 6\n", "20 8 100 10\n"],
  ];
  for (const [entry, debugExpected, releaseExpected] of comptimeCases) {
    const modes: [string, string, string][] = [
      ["debug", debugExpected, "release-only-branch"],
      ["release", releaseExpected, "debug-only-branch"],
    ];
    for (const [mode, expected, absent] of modes) {
      const comptimeProgram = resolve(directory, `comptime-${entry}-${mode}`);
      const buildArguments = ["build", resolve(projectRoot, `tests/fixtures/native-comptime/${entry}.zs`), comptimeProgram];
      if (mode === "release") buildArguments.push("--release");
      const comptimeBuild = spawnSync(driver, buildArguments, { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
      assert.equal(comptimeBuild.status, 0, comptimeBuild.stderr);
      assert.ok(!readFileSync(`${comptimeProgram}.c`, "utf8").includes(absent), `${entry} ${mode} emitted ${absent}`);
      const sanitizedComptime = resolve(directory, `comptime-${entry}-${mode}-sanitized`);
      const sanitizedComptimeBuild = spawnSync("clang", [
        "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
        "-fno-sanitize-recover=all", `${comptimeProgram}.c`, "-o", sanitizedComptime,
      ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
      assert.equal(sanitizedComptimeBuild.status, 0, sanitizedComptimeBuild.stderr);
      for (const program of [comptimeProgram, sanitizedComptime]) {
        const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
        assert.equal(run.status, 0, run.stderr);
        assert.equal(run.stdout, expected);
      }
    }
  }
  // The condition is known at compile time; both branches are checked; a
  // chain stays compile-time; std/build exports only `build`, whose facts
  // are read by name; `comptime` is reserved.
  const comptimeHeader = "import { build } from \"std/build\";\n";
  const comptimeErrors: [string, string][] = [
    [`${comptimeHeader}function main(): i32 {\n  const quick = true;\n  if comptime (quick) { return 1; }\n  return 0;\n}`,
      ':4:16: error[Z0620]: `if comptime` needs a condition known at compile time, and "quick" is a local value'],
    [`${comptimeHeader}function pick(): boolean { return true; }\nfunction main(): i32 {\n  if comptime (build.release && pick()) { return 1; }\n  return 0;\n}`,
      ":4:37: error[Z0620]: `if comptime` needs a condition known at compile time, and this part is not: the condition may use only build and target facts, `true`, `false`, boolean module constants, `!`, `&&`, `||`, and parentheses"],
    [`${comptimeHeader}function main(): i32 {\n  if comptime (false) {\n    const x: i32 = "s";\n  }\n  return 0;\n}`,
      ":4:20: error: expected i32, found String"],
    [`${comptimeHeader}function main(): i32 {\n  const n = 2;\n  if comptime (build.release) { return 1; } else if (n > 1) { return 2; }\n  return 0;\n}`,
      ":4:50: error: an `if comptime` chain continues with `else if comptime (...)`; to choose at run time, put the `if` inside a plain `else { ... }`"],
    ["import { mode } from \"std/build\";\nfunction main(): i32 { return 0; }",
      ':1:10: error[Z0501]: std/build has no export "mode"; it exports `build`'],
    ["import build from \"std/build\";\nfunction main(): i32 { return 0; }",
      ':1:1: error[Z0501]: std/build requires a selective import: `import { build } from "std/build";`'],
    [`${comptimeHeader}function main(): i32 {\n  if comptime (build.debug) { return 1; }\n  return 0;\n}`,
      ':3:22: error[Z0501]: std/build has no fact "debug"; it provides `build.release`'],
    [`${comptimeHeader}function main(): i32 {\n  const b = build;\n  return 0;\n}`,
      ":3:13: error[Z0501]: `build` from std/build is not a value; read one of its facts, such as `build.release`"],
    ["function main(): i32 {\n  const comptime = 1;\n  return comptime;\n}",
      ":2:9: error: expected a variable name, found comptime"],
  ];
  comptimeErrors.forEach(([source, expected], position) => {
    const comptimeSource = resolve(directory, `comptime-error-${position}.zs`);
    writeFileSync(comptimeSource, `${source}\n`);
    const comptimeCheck = spawnSync(driver, ["check", comptimeSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(comptimeCheck.status, 1, comptimeCheck.stderr);
    assert.ok(comptimeCheck.stderr.includes(`${comptimeSource}${expected}`), comptimeCheck.stderr);
  });
  // An intrinsic std module is imported in its one shape, by the names it
  // exports, as in Stage 0; std/channel also exports the native OneshotSender.
  const standardImports: [string, string][] = [
    ['import { Bogus } from "std/channel";',
      ':1:10: error[Z0501]: std/channel has no export "Bogus"; it exports `Channel`, `Sender`, `Receiver`, `SyncSender`, `SyncReceiver`, `OneshotSender`, and `ChannelClosed`'],
    ['import { sleep, timer } from "std/time";', ':1:17: error[Z0501]: std/time has no export "timer"; it exports `sleep` and `delay`'],
    ['import { future } from "std";', ':1:10: error[Z0501]: std has no export "future"; it exports `console`'],
    ['import time from "std/time";', ':1:1: error[Z0501]: std/time requires a selective import: `import { sleep } from "std/time";`'],
    ['import logging from "std";', ':1:1: error[Z0501]: the std facade requires a selective import: `import { console } from "std";`'],
    ['import { readText } from "std/fs";', ':1:1: error[Z0501]: std/fs is a default module import: `import fs from "std/fs";`'],
    ['import future from "std/future";', ':1:1: error[Z0501]: unknown standard module "std/future"'],
  ];
  standardImports.forEach(([source, expected], position) => {
    const importSource = resolve(directory, `standard-import-${position}.zs`);
    writeFileSync(importSource, `${source}\nfunction main(): i32 { return 0; }\n`);
    const importCheck = spawnSync(driver, ["check", importSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(importCheck.status, 1, importCheck.stderr);
    assert.ok(importCheck.stderr.includes(`${importSource}${expected}`), importCheck.stderr);
  });
  const goodImports = resolve(directory, "standard-imports.zs");
  writeFileSync(goodImports, [
    'import { Channel, OneshotSender, Sender as Producer } from "std/channel";',
    'import { console as logging } from "std";',
    'import { Map, Set } from "std/collections";',
    'import { scheduler, TaskScope } from "std/async";',
    'import fs from "std/fs";',
    'import io from "std/io";',
    'import json from "std/json";',
    "function main(): i32 { return 0; }",
    "",
  ].join("\n"));
  const goodImportsCheck = spawnSync(driver, ["check", goodImports], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(goodImportsCheck.status, 0, goodImportsCheck.stderr);
  // The facade's console is std/console's, under any local name.
  const facade = resolve(directory, "standard-facade.zs");
  writeFileSync(facade, [
    'import { console as logging } from "std";',
    "function main(): i32 {",
    '  logging.log("facade");',
    "  logging.log(`${4 + 3}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const facadeRun = spawnSync(driver, ["run", facade], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(facadeRun.status, 0, facadeRun.stderr);
  assert.equal(facadeRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "facade\n7\n");
  // Re-exports (native only): `export { name as alias } from "module";`
  // passes another module's declaration through as itself, by selective
  // import, namespace, chain, and package entry, and binds nothing where it
  // is written.
  const reexportRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-reexports/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(reexportRun.status, 0, reexportRun.stderr);
  assert.equal(reexportRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "area 12 sum 7 limit 7\ntally 12\npoints 1 code 3 facade 7\nnamespace 30 7 1 2\n");
  const reexportPackage = resolve(directory, "reexport-shelf");
  const reexportProject = resolve(directory, "reexport-project");
  mkdirSync(resolve(reexportPackage, "src"), { recursive: true });
  mkdirSync(reexportProject, { recursive: true });
  writeFileSync(resolve(reexportPackage, "src/parts.zs"), [
    "export struct Part { size: i32; }",
    "export function partCount(): i32 { return 3; }",
    "internal function secret(): i32 { return 9; }",
    "",
  ].join("\n"));
  // The entry re-exports a file the package does not expose as a subpath.
  writeFileSync(resolve(reexportPackage, "src/shelf.zs"), 'export { Part, partCount as count } from "./parts.zs";\n');
  writeFileSync(resolve(reexportPackage, "src/leak.zs"), 'export { secret } from "./parts.zs";\n');
  writeFileSync(resolve(reexportPackage, "z.json"), `${JSON.stringify({
    package: { name: "shelf", version: "0.1.0" },
    library: { entry: "src/shelf.zs", exports: { "./leak": "src/leak.zs" } },
  }, null, 2)}\n`);
  writeFileSync(resolve(reexportProject, "main.zs"), [
    'import console from "std/console";',
    'import { Part, count } from "shelf";',
    'import shelf from "shelf";',
    "function main(): i32 {",
    "  const part: shelf.Part = Part({ size: 4 });",
    "  console.log(`${part.size + count()} ${shelf.count()}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  writeFileSync(resolve(reexportProject, "z.json"), `${JSON.stringify({
    dependencies: { shelf: { path: "../reexport-shelf" } },
    target: { name: "reexport-project", entry: "main.zs" },
  }, null, 2)}\n`);
  const reexportPackageRun = spawnSync(driver, ["run", reexportProject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(reexportPackageRun.status, 0, reexportPackageRun.stderr);
  assert.equal(reexportPackageRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "7 3\n");
  // A re-export publishes its name, so an internal declaration cannot pass.
  writeFileSync(resolve(reexportProject, "main.zs"), 'import { secret } from "shelf/leak";\nfunction main(): i32 { return secret(); }\n');
  const reexportInternal = spawnSync(driver, ["check", reexportProject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(reexportInternal.status, 1, reexportInternal.stderr);
  assert.ok(reexportInternal.stderr.includes(
    "leak.zs:1:10: error: declaration secret is internal to its package and cannot be re-exported",
  ), reexportInternal.stderr);
  writeFileSync(resolve(directory, "reexport-origin.zs"), "export function area(): i32 { return 1; }\n");
  writeFileSync(resolve(directory, "reexport-loop-a.zs"), 'export { thing } from "./reexport-loop-b.zs";\n');
  writeFileSync(resolve(directory, "reexport-loop-b.zs"), 'export { thing } from "./reexport-loop-a.zs";\n');
  const reexportMain = "function main(): i32 { return 0; }";
  const reexportErrors: [string, string][] = [
    [`export { nope } from "./reexport-origin.zs";\n${reexportMain}`,
      ":1:10: error: module ./reexport-origin.zs has no export nope"],
    [`export { area } from "./reexport-origin.zs";\nexport { area } from "./reexport-origin.zs";\n${reexportMain}`,
      ":2:10: error: duplicate re-export area"],
    [`export { area } from "./reexport-origin.zs";\nfunction area(): i32 { return 3; }\n${reexportMain}`,
      ":1:10: error: re-export area conflicts with this module's declaration area"],
    ['export { area } from "./reexport-origin.zs";\nfunction main(): i32 { return area(); }',
      ":2:31: error: unknown name area"],
    [`export { thread } from "std/thread";\n${reexportMain}`,
      ":1:1: error: re-exports name a Z source module; std/thread is a standard module"],
    [`export { puts } from "stdio.h";\n${reexportMain}`,
      ":1:1: error: re-exports name a Z source module; stdio.h is not one"],
    [`export {} from "./reexport-origin.zs";\n${reexportMain}`,
      ":1:9: error: a re-export requires at least one name"],
    [`export { area };\n${reexportMain}`,
      ':1:16: error: a re-export names its module: `export { name } from "./module.zs";`'],
  ];
  reexportErrors.forEach(([source, expected], position) => {
    const reexportSource = resolve(directory, `reexport-error-${position}.zs`);
    writeFileSync(reexportSource, `${source}\n`);
    const reexportCheck = spawnSync(driver, ["check", reexportSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(reexportCheck.status, 1, reexportCheck.stderr);
    assert.ok(reexportCheck.stderr.includes(`${reexportSource}${expected}`), reexportCheck.stderr);
  });
  const reexportCycleSource = resolve(directory, "reexport-cycle.zs");
  writeFileSync(reexportCycleSource, `import { thing } from "./reexport-loop-a.zs";\n${reexportMain}\n`);
  const reexportCycle = spawnSync(driver, ["check", reexportCycleSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(reexportCycle.status, 1, reexportCycle.stderr);
  assert.match(reexportCycle.stderr, /circular Z module import through .*reexport-loop-a\.zs/);
  // std/target (native only). Target facts decide an `if comptime` when the
  // module loads, so its dead branch is parsed but never checked, and its
  // text never reaches the C; a build fact the target leaves open is checked
  // and folded as before.
  const targetOs = process.platform === "darwin" ? "macos" : process.platform === "win32" ? "windows" : "linux";
  const targetArch = process.arch === "arm64" ? "arm64" : "x64";
  for (const mode of ["debug", "release"]) {
    const targetProgram = resolve(directory, `target-facts-${mode}`);
    const targetArguments = ["build", resolve(projectRoot, "tests/fixtures/native-target-facts/main.zs"), targetProgram];
    if (mode === "release") targetArguments.push("--release");
    const targetBuild = spawnSync(driver, targetArguments, { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(targetBuild.status, 0, targetBuild.stderr);
    const targetC = readFileSync(`${targetProgram}.c`, "utf8");
    const deadBranch = targetOs === "windows" ? "unix-branch" : "windows-branch";
    for (const absent of [deadBranch, "windowsArmOnly", "neverDeclared"]) {
      assert.ok(!targetC.includes(absent), `target facts ${mode} emitted ${absent}`);
    }
    const targetRun = spawnSync(targetProgram, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(targetRun.status, 0, targetRun.stderr);
    const openLine = targetOs !== "windows" || mode === "release" ? "open-or-decided\n" : "";
    const hostBranch = targetOs === "windows" ? "windows-branch" : "unix-branch";
    assert.equal(targetRun.stdout,
      `${openLine}${targetOs} ${targetArch}\nhost ${hostBranch}\nunix ${targetOs !== "windows"} next 2\n`);
  }
  // A condition that target facts decide is still held to the condition
  // rules, and its names must exist; std/target exports only `target`, whose
  // facts are read by name. `target.windows && target.macos` is false on
  // every platform.
  const targetHeader = "import { target } from \"std/target\";\n";
  const neverTarget = "target.windows && target.macos";
  const targetErrors: [string, string][] = [
    [`${targetHeader}function main(): i32 {\n  if comptime (${neverTarget} && target.linxu) { return 1; }\n  return 0;\n}`,
      ':3:57: error[Z0501]: std/target has no fact "linxu"; it provides `target.macos`, `target.linux`, `target.windows`, `target.arm64`, and `target.x64`'],
    [`${targetHeader}function main(): i32 {\n  const linux = target.linxu;\n  return 0;\n}`,
      ':3:24: error[Z0501]: std/target has no fact "linxu"'],
    [`${targetHeader}function pick(): boolean { return true; }\nfunction main(): i32 {\n  if comptime (${neverTarget} && pick()) { return 1; }\n  return 0;\n}`,
      ":4:54: error[Z0620]: `if comptime` needs a condition known at compile time, and this part is not: the condition may use only build and target facts, `true`, `false`, boolean module constants, `!`, `&&`, `||`, and parentheses"],
    [`${targetHeader}function main(): i32 {\n  if comptime (${neverTarget} && missing) { return 1; }\n  return 0;\n}`,
      ":3:50: error: unknown name missing"],
    [`${targetHeader}function main(): i32 {\n  const t = target;\n  return 0;\n}`,
      ":3:13: error[Z0501]: `target` from std/target is not a value; read one of its facts, such as `target.linux`"],
    ["import { os } from \"std/target\";\nfunction main(): i32 { return 0; }",
      ':1:10: error[Z0501]: std/target has no export "os"; it exports `target`'],
    ["import target from \"std/target\";\nfunction main(): i32 { return 0; }",
      ':1:1: error[Z0501]: std/target requires a selective import: `import { target } from "std/target";`'],
  ];
  targetErrors.forEach(([source, expected], position) => {
    const targetSource = resolve(directory, `target-error-${position}.zs`);
    writeFileSync(targetSource, `${source}\n`);
    const targetCheck = spawnSync(driver, ["check", targetSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(targetCheck.status, 1, targetCheck.stderr);
    assert.ok(targetCheck.stderr.includes(`${targetSource}${expected}`), targetCheck.stderr);
  });
  // `@if` at module level (native only) keeps one platform's imports and
  // declarations when the module loads; the other platforms' files are never
  // loaded, and declarations dead everywhere name a missing file and header.
  const moduleProgram = resolve(directory, "module-comptime");
  const moduleBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-module-comptime/main.zs"), moduleProgram], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(moduleBuild.status, 0, moduleBuild.stderr);
  assert.match(moduleBuild.stdout, /compiled 3 Z modules/);
  const moduleC = readFileSync(`${moduleProgram}.c`, "utf8");
  const hostFiles: Record<string, string> = { macos: "mac", linux: "linux", windows: "windows" };
  const hostClasses = { macos: "MacHost", linux: "LinuxHost", windows: "WindowsHost" };
  for (const [os, name] of Object.entries(hostClasses)) {
    assert.equal(moduleC.includes(name), os === targetOs, `module comptime emitted ${name}: ${os === targetOs}`);
  }
  assert.ok(!moduleC.includes("neverDeclared"), "module comptime emitted the dead block");
  const moduleRun = spawnSync(moduleProgram, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(moduleRun.status, 0, moduleRun.stderr);
  const separator = targetOs === "windows" ? "\\" : "/";
  assert.equal(moduleRun.stdout, `host on ${hostFiles[targetOs]}\nseparator ${separator} arch ${targetArch} chained 7\n`);
  // An `@if` condition is decided before imports resolve, so it reads only
  // target facts, literals, and this module's constants declared before it.
  const moduleMain = "function main(): i32 { return 0; }";
  const moduleErrors: [string, string][] = [
    [`${targetHeader}if (target.linux) {\n  const A: i32 = 1;\n}\n${moduleMain}`,
      ":2:1: error: module scope holds declarations, not statements: choose declarations with `@if(...)`, or move a run-time `if` into a function"],
    [`${targetHeader}import { UNIX } from "./target-facts-platform.zs";\n@if(UNIX)\nconst A: i32 = 1;\n${moduleMain}`,
      ":3:5: error[Z0620]: `@if` is decided when the module loads, and this condition is not known then"],
    [`${targetHeader}@if(LATER)\nconst A: i32 = 1;\n@if(true)\nconst LATER: boolean = true;\n${moduleMain}`,
      ":2:5: error: unknown name LATER"],
  ];
  writeFileSync(resolve(directory, "target-facts-platform.zs"), "export const UNIX: boolean = true;\n");
  moduleErrors.forEach(([source, expected], position) => {
    const moduleSource = resolve(directory, `module-comptime-error-${position}.zs`);
    writeFileSync(moduleSource, `${source}\n`);
    const moduleCheck = spawnSync(driver, ["check", moduleSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(moduleCheck.status, 1, moduleCheck.stderr);
    assert.ok(moduleCheck.stderr.includes(`${moduleSource}${expected}`), moduleCheck.stderr);
  });
  // A syntax error inside an expression is reported at the bad token, as in
  // Stage 0 (native reported Z1000 at the expression's start).
  const expressionSyntaxErrors: [string, string][] = [
    ["const a = sum(,);", ":3:17: error: expected an expression, found ,"],
    ["const a = 1 2;", ":3:15: error: expected `;`, found 2"],
    ["if (1 2 > 0) { return 1; }", ":3:9: error: expected `)`, found 2"],
  ];
  expressionSyntaxErrors.forEach(([statement, expected], position) => {
    const source = resolve(directory, `expression-syntax-error-${position}.zs`);
    writeFileSync(source, `function sum(a: i32, b: i32): i32 { return a + b; }\nfunction main(): i32 {\n  ${statement}\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", source], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${source}${expected}`), check.stderr);
  });
  // cstring is already a borrowed C string, so a parameter cannot add a
  // capability to it (native accepted one and passed a pointer to it).
  const cstringCapabilityErrors: [string, string][] = [
    ["@raw(c)\nfunction label(in text: cstring): i32 {\n  return text[0] == 0;\n}\nfunction main(): i32 { return 0; }",
      ":2:19: error: cstring already represents a borrowed C string; it cannot use in, inout, or out"],
    ["function main(): i32 {\n  const f = (inout text: cstring): i32 => 0;\n  return 0;\n}",
      ":2:20: error: cstring already represents a borrowed C string; it cannot use in or inout"],
  ];
  cstringCapabilityErrors.forEach(([source, expected], position) => {
    const cstringSource = resolve(directory, `cstring-capability-${position}.zs`);
    writeFileSync(cstringSource, `${source}\n`);
    const check = spawnSync(driver, ["check", cstringSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${cstringSource}${expected}`), check.stderr);
  });
  // An embed.bytes path that names no file is Stage 0's diagnostic, not an
  // internal error, wherever the call is.
  const embedErrors: [string, string][] = [
    ["const MISSING = embed.bytes(\"./missing.txt\");\nfunction main(): i32 { return 0; }",
      ':2:29: error[Z0602]: could not embed file "./missing.txt"'],
    ["function main(): i32 {\n  const b = embed.bytes(\"./\");\n  return 0;\n}",
      ':3:25: error[Z0602]: could not embed file "./"'],
    ["function main(): i32 {\n  const p = \"./x\";\n  const b = embed.bytes(p);\n  return 0;\n}",
      ":4:19: error[Z0501]: embed.bytes expects one compile-time string literal path"],
  ];
  embedErrors.forEach(([source, expected], position) => {
    const embedSource = resolve(directory, `embed-error-${position}.zs`);
    writeFileSync(embedSource, `import embed from "std/embed";\n${source}\n`);
    const check = spawnSync(driver, ["check", embedSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${embedSource}${expected}`), check.stderr);
  });
  // A callback inherits its caller's executor only when the callee provably
  // runs it during the call; a kept callback, a nested closure, or a caller
  // without proof gains nothing.
  const callbackExecutorPrelude = "import { thread } from \"std/thread\";\n@thread(main)\nclass Box {\n  value: i32;\n"
    + "  function get(): i32 { return this.value; }\n}\nfunction measure(in run: () => i32): i32 { return run(); }\n";
  const callbackExecutorErrors: [string, string][] = [
    ["function keep(in run: () => i32): () => i32 { return run; }\n@thread(main)\nfunction main(): i32 {\n"
      + "  const box = new Box({ value: 3 });\n  const kept = keep(move (): i32 => box.get());\n  return kept();\n}",
      ':12:44: error[Z0711]: method "Box.get" requires thread.main executor context'],
    ["@thread(main)\nfunction main(): i32 {\n  const box = new Box({ value: 3 });\n  return measure(move (): i32 => {\n"
      + "    const later = move (): i32 => box.get();\n    return later();\n  });\n}",
      ':12:42: error[Z0711]: method "Box.get" requires thread.main executor context'],
    ["function helper(in box: Box): i32 {\n  return measure(move (): i32 => box.get());\n}\n"
      + "@thread(main)\nfunction main(): i32 {\n  const box = new Box({ value: 3 });\n  return helper(box);\n}",
      ':9:41: error[Z0711]: method "Box.get" requires thread.main executor context'],
  ];
  callbackExecutorErrors.forEach(([source, expected], position) => {
    const callbackSource = resolve(directory, `callback-executor-error-${position}.zs`);
    writeFileSync(callbackSource, `${callbackExecutorPrelude}${source}\n`);
    const check = spawnSync(driver, ["check", callbackSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${callbackSource}${expected}`), check.stderr);
  });
  // A `@raw(cpp)` function makes the program C++.
  const rawCpp = resolve(directory, "raw-cpp-function.zs");
  writeFileSync(rawCpp, "import console from \"std/console\";\n@raw(cpp)\nfunction doubled(in width: i32): i32 {\n"
    + "  return static_cast<int32_t>(*width * 2);\n}\nfunction main(): i32 {\n  const width: i32 = 3;\n"
    + "  console.log(`${doubled(in width)}`);\n  return 0;\n}\n");
  const rawCppRun = spawnSync(driver, ["run", rawCpp], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(rawCppRun.status, 0, rawCppRun.stderr);
  assert.match(rawCppRun.stdout, /^6$/m);
  // Default parameter values (native only; Stage 0 does not parse them): a
  // call leaves off trailing arguments and each runs its default's hidden
  // function in the declaring module, across modules, for methods, static
  // methods, `in` parameters, and generic bodies, each value dropped once.
  // Bare object literals take their struct type from an argument, a default,
  // a declared binding, an assignment, a return, and an Option payload.
  const defaultsProgram = resolve(directory, "default-parameters");
  const defaultsBuild = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-default-parameters/main.zs"),
    defaultsProgram], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(defaultsBuild.status, 0, defaultsBuild.stderr);
  const defaultsExpected = [
    "plain:false:5:hidden fancy:false:9:hidden", "hi! hi.hi. hey!!", "12 3",
    "untitled/plain:true:5:hidden untitled/plain:false:5:hidden", "6 box! crate! 4 5 6 10", "g!", "7",
    "bare:false:5:hidden declared assigned:true made payload", "",
  ].join("\n");
  const sanitizedDefaults = resolve(directory, "default-parameters-sanitized");
  const sanitizedDefaultsBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${defaultsProgram}.c`, "-o", sanitizedDefaults,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedDefaultsBuild.status, 0, sanitizedDefaultsBuild.stderr);
  for (const program of [defaultsProgram, sanitizedDefaults]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout, defaultsExpected);
  }
  const defaultsSource = resolve(directory, "default-parameters.zs");
  for (const [body, message] of [
    ["function f(a: i32 = 1, b: i32): i32 { return a + b; }\nfunction main(): i32 { return f(1, 2); }",
      'parameter "b" needs a default value because a parameter before it has one'],
    ["function f(inout a: i32 = 1): void { a = 2; }\nfunction main(): i32 { return 0; }",
      '`inout` parameter "a" cannot have a default value; the caller must name its storage'],
    ["function f(out a: i32 = 1): void { a = 2; }\nfunction main(): i32 { return 0; }",
      '`out` parameter "a" cannot have a default value; the caller must name its storage'],
    ["function f<T>(x: T, y: Array<T> = Array<T>()): i32 { return 0; }\nfunction main(): i32 { return f(1); }",
      'parameter "y" cannot have a default value; its type names type parameter "T"'],
    ["struct Box<T> {\n  value: T;\n  function m(x: Array<T> = Array<T>()): i32 { return 0; }\n}\nfunction main(): i32 { return 0; }",
      'parameter "x" cannot have a default value; its type names type parameter "T"'],
    ["trait Shape {\n  function area(scale: i32 = 1): i32;\n}\nfunction main(): i32 { return 0; }",
      'trait requirement "Shape.area" cannot declare a default value for parameter "scale"'],
    ["class C {\n  n: i32;\n  constructor(n: i32 = 1) { this.n = n; }\n}\nfunction main(): i32 { return 0; }",
      'a constructor cannot declare a default value for parameter "n"'],
    // A function value passes every argument.
    ["function greet(name: String, times: i32 = 1): i32 { return times; }\nfunction main(): i32 {\n  const f = greet;\n  return f(\"a\");\n}",
      "f expects 2 argument(s), received 1"],
    ["function greet(name: String, times: i32 = 1): i32 { return times; }\nfunction main(): i32 { return greet(); }",
      "greet expects 1 to 2 argument(s), received 0"],
    ["function greet(name: String, times: i32 = 1): i32 { return times; }\nfunction main(): i32 { return greet(\"a\", 1, 2); }",
      "greet expects 1 to 2 argument(s), received 3"],
    ["function f(x: i32 = \"s\"): i32 { return x; }\nfunction main(): i32 { return f(); }",
      "expected i32, found String"],
    // A default sees no parameter and no `this`.
    ["function f(a: i32, b: i32 = a): i32 { return b; }\nfunction main(): i32 { return f(1); }",
      "unknown name a"],
    ["struct S {\n  n: i32;\n  function m(x: i32 = this.n): i32 { return x; }\n}\nfunction main(): i32 { return 0; }",
      "unknown name this"],
    ["function g(): i32 throws String { return 1; }\nfunction f(x: i32 = try g()): i32 { return x; }\nfunction main(): i32 { return 0; }",
      "try requires an enclosing throwing function"],
    ["async function size(in text: String = \"four\"): usize { return text.byteLength; }\nasync function main(): i32 {\n  const n = await size();\n  return 0;\n}",
      "error[Z0704]: an async immutable borrow requires named storage in this task-frame tier; pass parameter 1 of size"],
    // A function's own name, or one that cannot fail lent where one that may is
    // expected, is a fresh value too (native emitted C that did not compile).
    ["function eight(): i32 { return 8; }\nasync function lent(in run: () => i32): i32 { return run(); }\nasync function main(): i32 {\n  return await lent(eight);\n}",
      "error[Z0704]: an async immutable borrow requires named storage in this task-frame tier; bind this function value to a const"],
    ["enum Problem { bad }\nasync function lent(in run: () => i32 throws Problem): i32 { return 0; }\nasync function main(): i32 {\n  const run: () => i32 = () => 8;\n  return await lent(run);\n}",
      "error[Z0704]: an async immutable borrow requires named storage in this task-frame tier; bind this function value to a const"],
    // A bare object literal needs an expected type that is one value struct
    // without a constructor, and is checked as that struct's construction.
    ["struct Options { animate: boolean = false; }\nfunction main(): i32 {\n  const options = { animate: true };\n  return 0;\n}",
      "cannot infer an object literal type here; use a named struct literal"],
    ["trait Shape { function area(): i32; }\nfunction take(s: Shape): i32 { return s.area(); }\nfunction main(): i32 { return take({}); }",
      "cannot infer an object literal type here; use a named struct literal"],
    ["function take<T>(value: T): i32 { return 0; }\nfunction main(): i32 { return take({ n: 1 }); }",
      "cannot infer an object literal type here; use a named struct literal"],
    ["class Ref { n: i32; }\nfunction take(r: Ref): i32 { return r.n; }\nfunction main(): i32 { return take({ n: 1 }); }",
      'an object literal cannot build class "Ref"; use `new Ref(...)`'],
    ["struct Counter { n: i32; constructor(n: i32) { this.n = n; } }\nfunction take(c: Counter): i32 { return c.n; }\nfunction main(): i32 { return take({ n: 1 }); }",
      'an object literal cannot build "Counter", which declares a constructor; call `Counter(...)`'],
    ["struct Options { animate: boolean = false; }\nfunction take(o: Options): boolean { return o.animate; }\nfunction main(): i32 { return take({ animat: true }) ? 0 : 1; }",
      "type Options has no field animat"],
    ["struct Options { animate: boolean = false; }\nfunction take(o: Options): boolean { return o.animate; }\nfunction main(): i32 { return take({ animate: 1 }) ? 0 : 1; }",
      "expected boolean, found i32"],
  ]) {
    writeFileSync(defaultsSource, `${body}\n`);
    const defaultsCheck = spawnSync(driver, ["check", defaultsSource], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(defaultsCheck.status, 1, defaultsCheck.stderr);
    assert.ok(defaultsCheck.stderr.includes(message), `${message}\n${defaultsCheck.stderr}`);
  }
  // A closure literal in an optional callback field takes the field's
  // function type, including `@thread(main)` and parameter types.
  const optionalMainRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-optional-main-closure.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(optionalMainRun.status, 0, optionalMainRun.stderr);
  assert.equal(optionalMainRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "run 7\nsubmit 42\nrun none\nmust 7\n");
  // A closure literal as a struct field, an enum payload field, or a class
  // field of a type another module declares, and pushed straight into an
  // array: Stage 0 keeps closures to direct const bindings.
  const closureValuesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-closure-literal-values/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(closureValuesRun.status, 0, closureValuesRun.stderr);
  assert.equal(closureValuesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "plain 2 4 5 none 0",
    "captured 11 12 9 hinted 3",
    "qualified 1 2 9 none 0",
    "nested 6 8 6 none 0",
    "41 42 7 ok",
    "8 3",
    "11 14 5 100",
    "",
  ].join("\n"));
  // Type arguments named like the generic's own private types: Stage 0
  // reports `unknown type "Node"` in the generic's module.
  const sameNamedArgumentsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-private-types-in-generic-bodies/same-named-arguments.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sameNamedArgumentsRun.status, 0, sameNamedArgumentsRun.stderr);
  assert.equal(sameNamedArgumentsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "6 true xyz 6\n30 8 q 5\n");
  // Owned captures and parameters of a reusable async closure: Stage 0 stops
  // at its own limits here (it emits invalid C for an owned capture, and
  // rejects `push` on a captured `let` collection).
  const closureOwnersRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-block-closure-owners.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(closureOwnersRun.status, 0, closureOwnersRun.stderr);
  assert.equal(closureOwnersRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "handled first 21\nhandled first 21\nhandler 42 42\nnamed ab 2\nnamed abc1 6\nnamer 2 6\ncollector 1 2\ntally 2\nshown 1 2\nshown 1 2\nloaded alpha\nfailed: loaded needs a name\n");
  // A closure in an async function or a generator owns its locals, not the
  // frame around it: an unused oneshot send or fallible call result that
  // owns its payload builds without a live flag and is released once. Stage
  // 0 has no oneshot channel.
  const frameClosureRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-frame-closure-unused-results.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(frameClosureRun.status, 0, frameClosureRun.stderr);
  assert.equal(frameClosureRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "released generator closure\ngenerated 1\nreleased async closure\nanswers 42 7\n");
  // Such a closure's locals may share names with the frame's, another
  // closure's, or a nested closure's. The frame holds none of them.
  const closureNamesFixture = resolve(projectRoot, "tests/fixtures/native-frame-closure-local-names.zs");
  const closureNamesRun = spawnSync(driver, ["run", closureNamesFixture], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(closureNamesRun.status, 0, closureNamesRun.stderr);
  assert.equal(closureNamesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "released spare", "released generator closure", "generated 1", "in generator", "released generator",
    "in nested closure", "released nested closure", "in outer closure", "released outer closure",
    "released inner", "released second closure", "in frame", "released frame", "answer 42", "",
  ].join("\n"));
  const closureNamesEmitted = spawnSync(driver, ["emit", closureNamesFixture], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(closureNamesEmitted.status, 0, closureNamesEmitted.stderr);
  assert.match(closureNamesEmitted.stdout, /_z_binding_note_;/);
  assert.doesNotMatch(closureNamesEmitted.stdout, /_z_binding_(inner_?|spare_?|sent_?)\b/);
  // `async scope` as a value: Stage 0 is frozen and does not parse it.
  const scopeValuesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-scope-values.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(scopeValuesRun.status, 0, scopeValuesRun.stderr);
  assert.equal(scopeValuesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "loaded 1", "loaded 2", "sum after scope 3", "sum 3",
    "noted early", "branches after scope 10", "noted late", "loaded 20", "branches after scope 20", "branches 10 20",
    "noted text", "text built 4",
    "operation 1", "operation 2", "named after scope 2", "named 2",
    "noted returns", "noted returns", "returns -1 8",
    "slow 9 started", "failing failed",
    "noted round 0", "noted round 1", "noted round 2", "loops 102",
    "loaded 3", "noted inner", "nested 4",
    "loaded 4", "noted layered", "layered 5",
    "noted through early", "through after scope 30", "noted through late", "through after scope 40", "through 30 40",
    "noted matched", "matched 2", "",
  ].join("\n"));
  // Inside a larger statement the scope runs first and the statement reads
  // its value: `return`, assignment, arguments, operands, conditions.
  const scopePositionsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-scope-value-positions.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(scopePositionsRun.status, 0, scopePositionsRun.stderr);
  assert.equal(scopePositionsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "loaded 1", "loaded 2", "returned 3",
    "noted returned text", "returned text built 3",
    "operation 1", "operation 2", "returned named true",
    "slow 9 started", "returned failure failed",
    "noted assigned", "assigned after 6",
    "loaded 3", "loaded 4", "noted argument", "size 4", "arguments 7",
    "noted round 0", "noted round 1", "noted template", "interpolated 9", "operands 6",
    "loaded 5", "condition true",
    "noted outer", "loaded 6", "selected 6", "",
  ].join("\n"));
  // In a branch that may not run (`?:`, `&&`, `||`), the scope runs exactly
  // when its branch would.
  const scopeBranchesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-scope-value-branches.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(scopeBranchesRun.status, 0, scopeBranchesRun.stderr);
  assert.equal(scopeBranchesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "loaded 1", "one arm 1 0",
    "noted then", "noted else", "both arms 10 20",
    "noted owned", "owned arm built 1 plain",
    "noted inner", "noted outer", "nested arms 1 2 3",
    "loaded 7", "as condition 1",
    "noted zero", "argument 100", "argument 1",
    "checked and", "checked and", "and true false false",
    "checked or", "checked or", "or true true false",
    "checked one", "checked two", "chain false false",
    "checked if", "entered", "",
  ].join("\n"));
  // An object pattern whose source suspends: an awaited call or task, `try
  // await`, a scope's value; at the function root and in branches and loops.
  const destructureAwaitedRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-destructure-awaited.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(destructureAwaitedRun.status, 0, destructureAwaitedRun.stderr);
  assert.equal(destructureAwaitedRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "plain 12", "owned name 3 x3", "partial label 4", "renamed 56", "joined name 6",
    "fallible checked 7 x7", "fallible failed", "direct made 8 x8", "direct failed",
    "explicit name 9 name 10 name 10", "scoped name 11 11 12",
    "branch name 12 x12 none", "loop label 1", "loop label 2", "loop 3",
    "receipt 0 title 0", "released receipt 0", "scope ended",
    "receipt 1 title 1", "released receipt 1", "scope ended",
    "returns label 13 late", "synchronous local 14 spare 14",
    "waits label 15", "waits label 16", "cancelled",
    "throwing label 17", "throwing failed", "",
  ].join("\n"));
  // `attempt async scope`: a `try` or `throw` inside fails the scope, which
  // cancels and joins its children and gives `failure(error)`.
  const scopeAttemptRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-scope-attempt.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(scopeAttemptRun.status, 0, scopeAttemptRun.stderr);
  assert.equal(scopeAttemptRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "lingering 1 started", "lingering 1 finished", "lingering 1 started", "values 3 -1",
    "noted work passing", "noted work failing", "work done failed",
    "noted thrown", "thrown 5 -5",
    "noted owned", "noted owned", "owned described value | described failed 7",
    "annotated 3 -3",
    "lingering 2 started", "noted outer", "noted inner", "lingering 2 finished",
    "lingering 2 started", "noted outer", "noted inner", "nested 4 -4",
    "noted pass 0", "noted pass 1", "noted pass 2", "loops 122",
    "noted argument", "noted argument", "argument success 1 | failure",
    "noted returned", "noted returned", "returned success 2 | failure",
    "noted leaves", "noted leaves", "noted leaves", "leaves 40 3 -3",
    "noted mixed", "noted mixed", "noted mixed", "mixed 13 -9 -99",
    "noted several", "noted several", "noted several", "several 11 -5 -5",
    "noted layered outer", "noted layered inner", "noted layered outer", "noted layered inner",
    "noted layered outer", "noted layered inner", "layered 8 71 -7",
    "operation 1", "operation 1", "named 2 -2",
    "label 0 after 0", "label 2 after 2", "releases 102",
    "steady 1 started", "steady 2 started", "steady 1 finished", "outside 10",
    "waiting", "cancelled", "",
  ].join("\n"));
  // A `match` value inside an expression runs where it is written: operands
  // before it first, and in a branch that may not run only when it does.
  // Stage 0 rejects these positions, so the native output is recorded.
  const matchValuesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-match-value-positions.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(matchValuesRun.status, 0, matchValuesRun.stderr);
  assert.equal(matchValuesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "a", "two", "c", "arguments 24", "left", "arm",
    "right", "operands 24", "mutated 201 2", "box", "two", "receiver 7",
    "a", "b", "one", "c", "nested 16", "left",
    "two", "fields 21", "t1", "one", "t2", "template 1 10 2",
    "e1", "two", "e3", "elements 24", "text first", "text second",
    "owned made first+made second", "text borrowed", "borrowed 2", "first two", "second two", "twice 22",
    "text kept", "text kept", "leaves made kept+one | left early", "leading 20 -10", "prefixed two! 2", "condition 5 6",
    "thrown worse", "iterated 5 1", "destructured 34 12", "wrapped 4 1", "text prefix", "text found",
    "text prefix", "text default", "ownedValue made prefix+made found | made prefix+made default", "a", "two", "suspended 21",
    "two", "awaited 22", "looped 205", "two", "else", "arm 2 0",
    "then one", "else two", "bothArms 1 20", "left", "two", "left",
    "conjunction true false", "left", "left", "one", "disjunction true false", "outer",
    "inner", "two", "outer", "else", "inside 112 100", "text one",
    "text else", "ownedArm made one | made else", "two", "else", "suspendedArm 2 0", "",
  ].join("\n"));
  // A block closure inside an expression-bodied closure captures that
  // closure's parameter. Stage 0 rejects function-typed parameters and
  // closures that do not initialize a const, so the native output is recorded.
  const enclosingParametersRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-closure-enclosing-expression-parameters.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(enclosingParametersRun.status, 0, enclosingParametersRun.stderr);
  assert.equal(enclosingParametersRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "read item moved owned 4\n");
  // A generic class's constructor, methods, and deinit call generic callees
  // with its type parameter; only those bodies name the callee instances.
  // Stage 0 never generates them, so the native output is recorded.
  const instanceBodyCallsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-generic-instance-body-calls.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(instanceBodyCallsRun.status, 0, instanceBodyCallsRun.stderr);
  assert.equal(instanceBodyCallsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "5 6 7 1\nreleased 1\n");
  // A constructor that throws, called from an async function's frame.
  const asyncConstructorRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-throwing-constructor.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(asyncConstructorRun.status, 0, asyncConstructorRun.stderr);
  assert.equal(asyncConstructorRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "released after good", "released tag of good", "released before good", "opened 4",
    "released tag of bad", "released before bad", "failed", "",
  ].join("\n"));
  // Optional chaining in async functions, which Stage 0's async frames do
  // not run.
  const asyncOptionalRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-optional-chaining.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(asyncOptionalRun.status, 0, asyncOptionalRun.stderr);
  assert.equal(asyncOptionalRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "before Ada (#42)", "after 44", "gone none", "picked Pat", "sum 15", "nobody none",
    "step 2", "loaded Ada (#42)", "step 2", "failed 404", "step 2", "loaded none", "",
  ].join("\n"));
  // A stored Option field with cleanup lends its payload through `?.`.
  // Stage 0 has no rule for it (`Z0204`), so the native output is recorded.
  const lendRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-optional-chaining-lend.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(lendRun.status, 0, lendRun.stderr);
  assert.equal(lendRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "nickname ada", "empty nickname none", "absent nickname none", "nickname bytes 3",
    "account main#7", "label main", "account nickname acct", "described main#7", "empty label none",
    "tags 2 yy", "tag count 2", "empty tag count none", "status busy compiling",
    "tagged 3 present", "tagged id 3", "direct ada",
    "borrowed nickname ada", "borrowed label main", "borrowed nickname none", "borrowed label none",
    "nested acct", "own nickname 3", "done", "released dashboard", "released present", "",
  ].join("\n"));
  // A view that `?.` gives is tied to the receiver's owner, which then cannot
  // change or leave while the view is live, nor be a value the access made.
  const lendProgram = (field: string, value: string, body: string) => `
    struct Session { nickname: ${field}; }
    function make(): Option<Session> { return Option.some(Session({ nickname: ${value} })); }
    function take(session: Option<Session>): void {}
    function main(): i32 {
      ${body}
      return match (in nickname) { some(_) => 0; none => 1; };
    }
  `;
  const lendRejects: [string, RegExp][] = [
    ["let session = make(); const nickname = session?.nickname; session = Option<Session>.none;",
      /cannot mutate "session" while view "nickname" is live/],
    ["const session = make(); const nickname = session?.nickname; take(session);",
      /cannot move "session" while view "nickname" is live/],
    ["const nickname = make()?.nickname;",
      /a cleanup-bearing optional field projection requires a named owner binding/],
  ];
  const lendReject = resolve(directory, "optional-lend-reject.zs");
  for (const [field, value] of [["String", '"a"'], ["Option<String>", 'Option.some("a")']]) {
    for (const [body, message] of lendRejects) {
      writeFileSync(lendReject, lendProgram(field, value, body));
      const result = spawnSync(driver, ["check", lendReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
      assert.equal(result.status, 1, `${field}: ${body}: ${result.stderr}`);
      assert.match(result.stderr, message, `${field}: ${body}`);
      assert.match(result.stderr, /optional-lend-reject\.zs:\d+:\d+:/, body);
      assert.doesNotMatch(result.stderr, /internal compiler error/, body);
    }
  }
  // `??` gives the left side's payload, or its fallback only when there is
  // none. Stage 0 does not parse it, so the native output is recorded.
  const fallbackRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-nullish-fallback.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(fallbackRun.status, 0, fallbackRun.stderr);
  assert.equal(fallbackRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "port 8080 3000", "kept 3000", "lookup 443 80", "nick ada anon 3", "stored spare",
    "fallback ran for owned", "owned! made true", "took spare part", "tried loaded true unloaded",
    "chain second last", "numbers 3000",
    "label main none", "nickname acct anon", "session port 7 80", "account main guest unnamed",
    "badge pinned fallback", "local local local", "fallback ran for fresh", "issued issued fresh",
    "chain pinned", "released unused", "card carded", "clicked", "noop", "watch fallback",
    "unwatched pinned", "sent true true", "released carded", "released fresh", "released issued",
    "released local", "released fallback", "released pinned", "",
  ].join("\n"));
  // It does not mix with `||` or `&&` unparenthesized, its fallback has the
  // payload's type, a lent result's fallback outlives it, and the owner of a
  // lent result cannot change while the result is live.
  const fallbackProgram = (body: string) => `
    function made(present: boolean): Option<String> {
      if (present) return Option.some("made");
      return Option<String>.none;
    }
    function name(): String { return \`n \${1}\`; }
    function parse(): i32 throws String { return 4; }
    function main(): i32 throws String {
      ${body}
      return 0;
    }
  `;
  const fallbackRejects: [string, RegExp][] = [
    ["const number: Option<i32> = Option.none; const c = number ?? 1 || true;",
      /`\?\?` cannot be mixed with `\|\|` or `&&` without parentheses; parenthesize one side of `\|\|`/],
    ["const flag: Option<boolean> = Option.none; const c = true && flag ?? false;",
      /`\?\?` cannot be mixed with `\|\|` or `&&` without parentheses; parenthesize one side of `\?\?`/],
    ["const number: Option<i32> = Option.none; const c = number ?? \"nope\";", /expected i32, found String/],
    ["const n = 3; const c = n ?? 4;",
      /`\?\?` needs an Option or a nullable Objective-C reference on its left, found i32/],
    ["const nick: Option<String> = Option.none; const shown = nick ?? name();",
      /error\[Z0206\]: `\?\?` lends a stored payload here, so its fallback must outlive the result/],
    ["let nick: Option<String> = Option.some(\"ada\"); const shown = nick ?? \"anon\"; nick = Option<String>.none; const n = shown.byteLength;",
      /cannot mutate "nick" while view "shown" is live/],
    ["const nick: Option<String> = Option.some(\"ada\"); const shown = nick ?? \"anon\"; const taken = made(false) ?? shown;",
      /`\?\?` takes the payload its left side made, so its fallback must be an owned String too, found view String/],
    ["const number: Option<i32> = Option.none; const c = number ?? try parse();",
      /error\[Z1000\]: a `\?\?` fallback with `try`, `await`, `task`, or a value-producing block is not executable/],
  ];
  const fallbackReject = resolve(directory, "nullish-reject.zs");
  for (const [body, message] of fallbackRejects) {
    writeFileSync(fallbackReject, fallbackProgram(body));
    const result = spawnSync(driver, ["check", fallbackReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${body}: ${result.stderr}`);
    assert.match(result.stderr, message, body);
    assert.match(result.stderr, /nullish-reject\.zs:\d+:\d+:/, body);
    assert.doesNotMatch(result.stderr, /internal compiler error/, body);
  }
  // A view that a method returns is tied to its receiver, and a function's
  // own view results may be returned where their owner outlives the call.
  // Stage 0 rejects a view method that forwards another's result or returns
  // an optional chain on its receiver, so the native output is recorded.
  const viewTiesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-view-result-ties.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(viewTiesRun.status, 0, viewTiesRun.stderr);
  assert.equal(viewTiesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "inner main 2", "outer side 3", "maybe side 3", "next next 4",
    "chained opt 5", "chained none", "found one 1", "found none",
    "current dash 6", "backup dash backup 16", "shown dash 6", "current none", "backup none", "",
  ].join("\n"));
  // The owner of a live view cannot change or leave, a view needs an owner
  // that has a name, and an `Option<view T>` leaves a function only when it
  // points into storage that outlives the call (Stage 0: Z0205, Z0206).
  const viewProgram = (declarations: string, body: string) => `
    import { Map } from "std/collections";
    struct Display { name: String; }
    struct Session {
      screen: Display;
      function shown(): view Display { return this.screen; }
      function maybeShown(): Option<view Display> { return Option.some(this.screen); }
    }
    function make(): Session { return Session({ screen: Display({ name: "a" }) }); }
    function take(session: Session): void {}
    ${declarations}
    function main(): i32 {
      ${body}
    }
  `;
  const escapes = /error\[Z0206\]: an optional view return must preserve direct owner provenance/;
  const returnsLent = /error\[Z0206\]: a returned view String must look into a text the caller lends, named in the return/;
  const head = "function head(in text: String): view String { return text.viewBytes(0, 1); }";
  const token = "struct Token { text: view String; }";
  const viewRejects: [string, string, RegExp][] = [
    ["", "let session = make(); const shown = session.shown(); session = make(); return shown.name.byteLength == 1 ? 0 : 1;",
      /cannot mutate "session" while view "shown" is live/],
    ["", "const session = make(); const shown = session.shown(); take(session); return shown.name.byteLength == 1 ? 0 : 1;",
      /cannot move "session" while view "shown" is live/],
    ["", "let session = make(); const shown = session.maybeShown(); session = make(); return match (in shown) { some(_) => 0; none => 1; };",
      /cannot mutate "session" while view "shown" is live/],
    ["", "let session = Option.some(make()); const shown = session?.shown(); session = Option<Session>.none; return match (in shown) { some(_) => 0; none => 1; };",
      /cannot mutate "session" while view "shown" is live/],
    // An unbound receiver that needs cleanup is rejected as any borrowed
    // receiver is; one that owns nothing still gives the view no owner.
    ["", "const shown = make().shown(); return shown.name.byteLength == 1 ? 0 : 1;",
      /a cleanup-bearing temporary must be bound before borrowing it for a method call/],
    ["struct Dot { x: i32; } struct Plot { dot: Dot; function at(): view Dot { return this.dot; } } function plot(): Plot { return Plot({ dot: Dot({ x: 1 }) }); }",
      "const at = plot().at(); return at.x == 1 ? 0 : 1;",
      /a view-returning method requires a named owner binding/],
    ["function pick(): Option<view Display> { const other = Option.some(make()); return other?.screen; }", "return 0;", escapes],
    ["function pick(): Option<view Display> { let items = Map<i32, Display>(); items.set(1, Display({ name: \"a\" })); return items.get(1); }",
      "return 0;", escapes],
    ["function pick(in session: Option<Session>): Option<view Display> { const picked = session?.screen; return picked; }",
      "return 0;", escapes],
    ["function pick(in session: Option<Session>, first: boolean): Option<view Display> { const other = Option.some(make()); return first ? session?.screen : other?.screen; }",
      "return 0;", escapes],
    ["struct Dashboard { active: Option<Session>; function current(): Option<view Display> { return this.active?.screen; } }",
      "let dashboard = Dashboard({ active: Option.some(make()) }); const current = dashboard.current(); dashboard = Dashboard({ active: Option<Session>.none }); return match (in current) { some(_) => 0; none => 1; };",
      /cannot mutate "dashboard" while view "current" is live/],
    ["struct Dashboard { active: Option<Session>; function current(): Option<view Display> { const other = Option.some(make()); return other?.screen; } }",
      "return 0;", escapes],
    ["struct Dashboard { active: Option<Session>; function current(inout this): Option<view Display> { return this.active?.screen; } }",
      "return 0;", /error\[Z0206\]: a view return requires a synchronous, non-throwing borrowed instance method/],
    ["function pick(in session: Option<Session>): Option<view String> { return session?.screen?.name; }", "return 0;",
      /error\[Z0206\]: the first parameter-view tier requires a concrete Z struct or borrowed native handle target/],
    // Part of a text is tied to the text it looks into, wherever it came from.
    ["", 'let text = "ada".copyBytes(0, 3); const part = text.viewBytes(0, 1); text = "x"; return i32(part.byteLength);',
      /cannot mutate "text" while view "part" is live/],
    ["", 'const text = "ada".copyBytes(0, 3); const part = text.viewBytes(0, 2); const inner = part.viewBytes(0, 1); const taken = move text; return i32(inner.byteLength + taken.byteLength);',
      /cannot move "text" while view "inner" is live/],
    ['function made(): String { return "ada".copyBytes(0, 3); }', "const part = made().viewBytes(0, 1); return i32(part.byteLength);",
      /viewBytes looks into a text that has a name; store this one in a const first/],
    [head, 'let text = "ada".copyBytes(0, 3); const part = head(text); text = "x"; return i32(part.byteLength);',
      /cannot mutate "text" while view "part" is live/],
    ["function either(first: boolean, in a: String, in b: String): view String { return first ? a : b.viewBytes(0, 1); }",
      'const a = "ada".copyBytes(0, 3); let b = copy a; const part = either(true, a, b); b = "x"; return i32(part.byteLength);',
      /cannot mutate "b" while view "part" is live/],
    ["struct Pair { name: String; function longer(in other: String): view String { return other.byteLength > 3 ? other : this.name; } }",
      'const pair = Pair({ name: "a" }); let text = "ada".copyBytes(0, 3); const part = pair.longer(text); text = "x"; return i32(part.byteLength);',
      /cannot mutate "text" while view "part" is live/],
    // What a function returns looks into a text its caller lends.
    ["function made(): view String { const text = \"ada\".copyBytes(0, 1); return text; }", "return 0;", returnsLent],
    ["function made(in text: String): view String { const part = text.viewBytes(0, 1); return part; }", "return 0;", returnsLent],
    ["function made(in text: String): view String { return `${text}!`; }", "return 0;", returnsLent],
    ["function made(in text: String): view String throws String { return text; }", "return 0;",
      /error\[Z0206\]: a parameter-provenanced view result requires a synchronous, non-throwing Z function/],
    [head, 'const each = head; const text = "ada"; return i32(each(text).byteLength);',
      /error\[Z0206\]: head returns a view String, so it can't be used as a function value/],
    ["", 'const each = (in text: String): view String => text; const name = "ada"; return i32(each(name).byteLength);',
      /error\[Z0206\]: this closure returns a view String, so it can't be used as a function value/],
    // A field or a result can keep a whole text, which has storage of its own,
    // but not a part, whose address and length last as long as its block.
    [token, 'const text = "ada"; const one = Token({ text: text.viewBytes(0, 1) }); return i32(one.text.byteLength);',
      /error\[Z0206\]: field "text" can't keep part of a text, which lasts only as long as the block that made it/],
    [token, 'const text = "ada"; const part = text.viewBytes(0, 1); const one = Token({ text: part }); return i32(one.text.byteLength);',
      /error\[Z0206\]: field "text" can't keep part of a text/],
    [`${token} function keep(in text: String): Token { return Token({ text: view text }); }`,
      'const text = "ada"; const one = keep(text.viewBytes(0, 1)); return i32(one.text.byteLength);',
      /error\[Z0206\]: the result of keep can't keep part of a text/],
    // A value that looks into another stays tied to it through an Option, a
    // method's argument, and a view the function was given.
    [token, 'let text = "ada".copyBytes(0, 3); const one: Option<Token> = Option.some(Token({ text: view text })); text = "x"; return match (in one) { some(token) => i32(token.text.byteLength); none => 0; };',
      /cannot mutate "text" while view "one" is live/],
    ["struct Pick { first: Session; function at(first: boolean, in other: Session): view Display { if (first) return this.first.screen; return other.screen; } }",
      "const first = make(); const pick = Pick({ first: copy first }); let other = make(); const at = pick.at(false, other); other = make(); return i32(at.name.byteLength);",
      /cannot mutate "other" while view "at" is live/],
    ["function shownBy(in session: Session): view Display { return session.screen; } struct Room { session: Session; }",
      "let room = Room({ session: make() }); const lent = view room.session; const at = shownBy(lent); room = Room({ session: make() }); return i32(at.name.byteLength);",
      /cannot mutate "room" while view "at" is live/],
    // A closure that outlives the block, or a name from before the text, would
    // look into a text that is gone.
    ["", 'const text = "ada".copyBytes(0, 3); const part = text.viewBytes(0, 1); const size = move (): usize => part.byteLength; return i32(size());',
      /a move closure cannot keep "part", which looks into another value; copy what it needs into a const and use that/],
    [token, 'const text = "ada".copyBytes(0, 3); const one = Token({ text: view text }); const size = move (): usize => one.text.byteLength; return i32(size());',
      /a move closure cannot keep "one", which looks into another value/],
    [token, 'let one: Option<Token> = Option.none; const text = "ada".copyBytes(0, 3); one = Option.some(Token({ text: view text })); return match (in one) { some(token) => i32(token.text.byteLength); none => 0; };',
      /a value that looks into another can't be assigned; bind it to a const of its own/],
  ];
  // A generator's frame outlives the call, so it holds no borrowed parameter
  // (Stage 0: Z0206), and it has no place yet for a loop's cursor across a
  // `Option.none` takes its type from an enum payload, an Array element, or
  // a Map value. Stage 0 asks for a typed local first.
  const noneStorage = resolve(directory, "option-none-storage.zs");
  writeFileSync(noneStorage, `
    import console from "std/console";
    import { Map } from "std/collections";
    enum Item { count Option<i32>, nothing }
    function shown(value: Option<i32>): void {
      match (value) { some(found) => console.log(\`some \${found}\`); none => console.log("none"); }
    }
    function main(): i32 {
      match (Item.count(Option.none)) {
        count(inner) => match (inner) { some(value) => console.log(\`count \${value}\`); none => console.log("no count"); }
        nothing => console.log("nothing");
      }
      let values = Array<Option<i32>>();
      values.push(Option.none);
      for (const value of values) { shown(copy value); }
      const built = Array<Option<i32>>(Option.none);
      for (const value of built) { shown(copy value); }
      let table = Map<String, Option<i32>>();
      table.set("a", Option.none);
      const found = table.get("a");
      match (in found) { some(inner) => shown(copy inner); none => console.log("missing"); }
      return 0;
    }
  `);
  const noneStorageRun = spawnSync(driver, ["run", noneStorage], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(noneStorageRun.status, 0, noneStorageRun.stderr);
  assert.equal(noneStorageRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "no count\nnone\nnone\nnone\n");
  // An async function awaits inside a `for` over a collection it owns or
  // borrows. Stage 0 allows that in an async generator only (Z0704).
  const loopAwaitsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-async-loop-awaits.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(loopAwaitsRun.status, 0, loopAwaitsRun.stderr);
  assert.equal(loopAwaitsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "show a 0", "end made a", "released made a", "show skip 31", "released made skip", "show stop 32",
    "released made stop", "released stop", "released skip", "released a", "total 63",
    "released probe a", "released probe b", "released bad", "released b", "released a", "b: 2",
    "released probe a", "released probe b", "released probe bad", "released bad", "released b", "released a",
    "zzz: failed 3", "name x", "name y", "counted 7", "seen 6", "products 1040",
    "got 5", "after a", "released tag a", "released tag skip", "got 5", "after b", "released tag b",
    "released b", "released skip", "released a",
    "cancelling", "released held a", "released c", "released b", "released a", "cancelled", "",
  ].join("\n"));
  // The loop may not suspend when its collection is reached through a class
  // reference: another holder can change it meanwhile. An async frame steps
  // a collection only.
  const asyncLoopProgram = (declarations: string) => `
    import { AsyncGenerator, Generator } from "std/iteration";
    import { delay } from "std/time";
    struct Pair { left: i32; right: i32; }
    class Box {
      items: Array<String>;
      ${declarations.startsWith("method:") ? declarations.slice(7) : ""}
    }
    struct Holder { box: Box; plain: Array<String>; }
    function numbers(): Generator<i32> { yield 1; yield 2; }
    function pairs(): Generator<Pair> { yield Pair({ left: 1, right: 2 }); }
    ${declarations.startsWith("method:") ? "" : declarations}
    function main(): i32 { return 0; }
  `;
  const sharedLoop = (action: string, root: string) => new RegExp(
    `error\\[Z0704\\]: cannot ${action} while borrowed storage "${root}" is live; this for\\.\\.\\.of reaches its collection through a class reference`);
  const persistentLoop = /error\[Z0700\]: persistent async for\.\.\.of currently requires Array, fixed array, Slice, Map, or Set storage/;
  const asyncLoopRejects: [string, RegExp][] = [
    ["async function each(box: Box): i32 { let count = 0; for (const item of box.items) { await delay(1); count = count + 1; } return count; }",
      sharedLoop("await", "box")],
    ["async function each(box: Box): AsyncGenerator<String> { for (const item of box.items) { yield copy item; } }",
      sharedLoop("yield", "box")],
    ["method:async function each(): i32 { let count = 0; for (const item of this.items) { await delay(1); count = count + 1; } return count; }",
      sharedLoop("await", "this")],
    // The reference may sit anywhere on the way to the collection.
    ["async function each(holder: Holder): i32 { let count = 0; for (const item of holder.plain) { await delay(1); count = count + 1; } for (const item of holder.box.items) { await delay(1); count = count + 1; } return count; }",
      sharedLoop("await", "holder")],
    // The wait may be in a loop inside the one that borrows.
    ["async function each(box: Box, rounds: Array<i32>): i32 { let count = 0; for (const item of box.items) { for (const round of rounds) { await delay(1); count = count + round; } } return count; }",
      sharedLoop("await", "box")],
    ["async function total(): i32 { let sum = 0; for (const value of numbers()) { await delay(1); sum = sum + value; } return sum; }",
      persistentLoop],
    ["async function total(): i32 { await delay(1); let sum = 0; for (const value of numbers()) { sum = sum + value; } return sum; }",
      persistentLoop],
    // A pattern takes a generator's values only when they own nothing, and
    // names fields of a struct element (all three as in Stage 0).
    ["struct Named { name: String; count: i32; } function named(): Generator<Named> { yield Named({ name: \"a\", count: 1 }); } function total(): i32 { let sum = 0; for (const { count } of named()) { sum = sum + count; } return sum; }",
      /error\[Z0311\]: destructuring ownership-bearing Iterator elements is deferred in the synchronous iterator tier/],
    ["function total(): i32 { let sum = 0; for (const { value } of numbers()) { sum = sum + value; } return sum; }",
      /error\[Z0220\]: object iteration pattern requires struct elements, found i32/],
    ["function total(rows: Array<i32>): i32 { let sum = 0; for (const { value } of rows) { sum = sum + value; } return sum; }",
      /error\[Z0220\]: object iteration pattern requires struct elements, found i32/],
    ["function total(): i32 { let sum = 0; for (const { left: a, missing } of pairs()) { sum = sum + a + missing; } return sum; }",
      /error\[Z0220\]: Pair has no field "missing"/],
    // In a frame each branch of a value-producing `if` gives its value last.
    ["async function early(kind: i32): i32 { await delay(1); const value = if (kind == 0) { if (kind == 0) { select 1; } select 2; } else { select 3; }; return value; }",
      /error\[Z1000\]: a `select` before the end of a value-producing if's branch is not executable in a generator or a suspending async function/],
    ["function early(kind: i32): Generator<i32> { const value = if (kind == 0) { if (kind == 0) { select 1; } select 2; } else { select 3; }; yield value; }",
      /error\[Z1000\]: a `select` before the end of a value-producing if's branch is not executable in a generator or a suspending async function/],
  ];
  const asyncLoopReject = resolve(directory, "async-loop-reject.zs");
  for (const [declarations, message] of asyncLoopRejects) {
    writeFileSync(asyncLoopReject, asyncLoopProgram(declarations));
    const result = spawnSync(driver, ["check", asyncLoopReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${declarations}: ${result.stderr}`);
    assert.match(result.stderr, message, declarations);
    assert.match(result.stderr, /async-loop-reject\.zs:\d+:\d+:/, declarations);
    assert.doesNotMatch(result.stderr, /internal compiler error/, declarations);
  }
  // A C callback with no context parameter cannot carry an environment: a
  // function value that may hold one is refused where it is passed (as in
  // Stage 0), and a local bound to a named function is not one.
  const callbackHeader = resolve(projectRoot, "tests/fixtures/callbacks.h");
  const directCallbackProgram = (body: string) => `
    import callbacks from "${callbackHeader}";
    function multiply(left: i32, right: i32): i32 { return left * right; }
    ${body}
  `;
  const environmentCallback = /error\[Z0213\]: this function value carries or may carry an environment; this C callback has no context parameter/;
  const directCallback = resolve(directory, "direct-callback.zs");
  for (const body of [
    "function run(operation: (left: i32, right: i32) => i32): i32 { return callbacks.z_apply_i32(6, 7, operation); }\n    function main(): i32 { return run(multiply) - 42; }",
    "function main(): i32 { const first = multiply; const second = first; return callbacks.z_apply_i32(6, 7, second) - 42; }",
    "function main(): i32 { let operation = multiply; operation = multiply; return callbacks.z_apply_i32(6, 7, operation) - 42; }",
  ]) {
    writeFileSync(directCallback, directCallbackProgram(body));
    const result = spawnSync(driver, ["check", directCallback], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 1, `${body}: ${result.stderr}`);
    assert.match(result.stderr, environmentCallback, body);
    assert.doesNotMatch(result.stderr, /internal compiler error/, body);
  }
  writeFileSync(directCallback, directCallbackProgram(
    "function main(): i32 { let operation = multiply; return callbacks.z_apply_i32(6, 7, operation) + callbacks.z_apply_i32(6, 7, multiply) - 84; }"));
  const directCallbackRun = spawnSync(driver, ["run", directCallback], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(directCallbackRun.status, 0, directCallbackRun.stderr);
  // A closure written in a call from main-thread code runs on that thread when
  // C calls it during the call or its contract says `thread caller`, so it may
  // use main-thread state. No other closure may.
  const mainCallbackRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/callbacks-main-thread.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(mainCallbackRun.status, 0, mainCallbackRun.stderr);
  assert.equal(mainCallbackRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "kept 4 7 7\nduring 24 24\ndirect 11\n");
  const anyThreadHeader = resolve(projectRoot, "tests/fixtures/callbacks-any-thread.h");
  for (const [name, start] of [
    ["a caller off main", "function start(counter: Counter): void { callbacks.z_register_context_callback(move (value: i32): i32 => counter.read()); }"],
    ["a nested closure", "@thread(main)\nfunction start(counter: Counter): void { callbacks.z_register_context_callback(move (value: i32): i32 => { const later = move (): i32 => counter.read(); return later(); }); }"],
    ["a stored closure", "@thread(main)\nfunction start(counter: Counter): void { const read = move (value: i32): i32 => counter.read(); callbacks.z_register_context_callback(move read); }"],
    ["thread any", "@thread(main)\nfunction start(counter: Counter): void { any.z_start_any_thread_callback(1, move (value: i32): i32 => zero()); }"],
  ] as const) {
    writeFileSync(directCallback, `
      import callbacks from "${callbackHeader}";
      import any from "${anyThreadHeader}";
      import { thread } from "std/thread";
      @thread(main)
      class Counter { count: i32; function read(): i32 { return this.count; } }
      @thread(main)
      function zero(): i32 { return 0; }
      ${start}
      @thread(main)
      function main(): i32 { start(new Counter({ count: 0 })); return 0; }
    `);
    const refused = spawnSync(driver, ["check", directCallback], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(refused.status, 1, `${name}: ${refused.stderr}`);
    assert.match(refused.stderr, /error\[Z0711\]: (?:method "Counter\.read"|function "zero") requires thread\.main executor context/, name);
  }
  // `return f();` in a closure that returns nothing calls `f`, then lets go of
  // what the closure owns (native dropped the call before).
  const returnedCallsProgram = resolve(directory, "closure-returned-calls");
  const returnedCallsBuild = spawnSync(driver, ["build",
    resolve(projectRoot, "tests/fixtures/native-closure-returned-calls.zs"), returnedCallsProgram],
  { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(returnedCallsBuild.status, 0, returnedCallsBuild.stderr);
  const sanitizedReturnedCalls = resolve(directory, "closure-returned-calls-sanitized");
  const sanitizedReturnedCallsBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-fsanitize=address,undefined",
    "-fno-sanitize-recover=all", `${returnedCallsProgram}.c`, "-o", sanitizedReturnedCalls,
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedReturnedCallsBuild.status, 0, sanitizedReturnedCallsBuild.stderr);
  for (const program of [returnedCallsProgram, sanitizedReturnedCalls]) {
    const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout.trimEnd().replaceAll("\n", " | "), [
      "said captured 1 | after the if",
      "said local 1 | dropped local 1 | said local 2 | dropped local 2",
      "kept argument | dropped argument",
      "checked 1 | refused 2",
      "said found 1 | said nothing",
      "said yes | said no | said nested",
      "line 1 is number 1 | line 2 is number 2",
    ].join(" | "));
  }
  // A callback that isn't `thread any` belongs to the thread that gave it, and
  // C calling or releasing it from another one stops the program there.
  const callbackThreads = resolve(projectRoot, "tests/fixtures/native-callback-threads");
  const callbackThreadsRun = spawnSync(driver, ["run", `${callbackThreads}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(callbackThreadsRun.status, 0, callbackThreadsRun.stderr);
  assert.equal(callbackThreadsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "2 5\nreleased 5\n40\n46\n4 3\nany 5\n16\n");
  const threadProject = resolve(directory, "callback-threads");
  mkdirSync(threadProject);
  for (const suffix of [".h", ".h.zd"]) copyFileSync(`${callbackThreads}${suffix}`, resolve(threadProject, `native-callback-threads${suffix}`));
  for (const [body, message] of [
    ["native.z_ct_on_event(move (value: i32): i32 => value);\n  native.z_ct_fire_elsewhere();",
      /Z runtime error: z_ct_on_event called its handler from another thread, but its contract is `thread caller`/],
    ["native.z_ct_on_plain_event(move (value: i32): i32 => value);\n  native.z_ct_fire_elsewhere();",
      /Z runtime error: z_ct_on_plain_event called its handler from another thread, but its contract is `thread caller`/],
    ["native.z_ct_on_event(move (value: i32): i32 => value);\n  native.z_ct_drop_elsewhere();",
      /Z runtime error: z_ct_on_event released its handler from another thread, but its contract is `thread caller`/],
    ["native.z_ct_visit_elsewhere((value: i32): i32 => value);",
      /Z runtime error: z_ct_visit_elsewhere called its visit from another thread, but its contract is `thread caller`/],
  ] as const) {
    writeFileSync(resolve(threadProject, "main.zs"),
      `import console from "std/console";\nimport native from "./native-callback-threads.h";\nfunction main(): i32 {\n  ${body}\n  console.log("not reached");\n  return 0;\n}\n`);
    const stopped = spawnSync(driver, ["run", resolve(threadProject, "main.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.notEqual(stopped.status, 0, body);
    assert.match(stopped.stderr, message, body);
    assert.doesNotMatch(stopped.stdout, /not reached/, body);
  }
  // Several threads may call a `@thread(any)` closure at once, so it can't
  // change what it captured, in C's hands or Z's. One call can't overlap itself.
  const anyThreadProgram = (body: string): string => {
    writeFileSync(resolve(threadProject, "main.zs"),
      `import native from "./native-callback-threads.h";\nfunction main(): i32 {\n  let calls: i32 = 0;\n  ${body}\n  return 0;\n}\n`);
    return resolve(threadProject, "main.zs");
  };
  const changesCalls = "native.z_ct_on_any_event(move (value: i32): i32 => { calls = calls + value; return calls; });";
  for (const body of [
    changesCalls,
    "const work: @thread(any) () => void = move (): void => { calls = calls + 1; };\n  work();",
  ]) {
    const refused = spawnSync(driver, ["check", anyThreadProgram(body)], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(refused.status, 1, `${body}: ${refused.stderr}`);
    assert.ok(refused.stderr.includes(
      'this closure changes "calls", but several threads may call it at once; keep the value in a Mutex',
    ), `${body}: ${refused.stderr}`);
  }
  const threadContract = readFileSync(`${callbackThreads}.h.zd`, "utf8");
  writeFileSync(resolve(threadProject, "native-callback-threads.h.zd"),
    threadContract.replace("thread any;\n      invoked repeatedly;", "thread any;\n      invoked once;"));
  const calledOnce = spawnSync(driver, ["check", anyThreadProgram(changesCalls)], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(calledOnce.status, 0, calledOnce.stderr);
  // A `project` line makes C's pointer and length one slice: read or written,
  // with any integer length, beside handles, constants, outputs, and errors.
  const byteBuffers = resolve(projectRoot, "tests/fixtures/native-byte-buffers");
  const byteBuffersRun = spawnSync(driver, ["run", `${byteBuffers}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(byteBuffersRun.status, 0, byteBuffersRun.stderr);
  assert.equal(byteBuffersRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${byteBuffers}.txt`, "utf8"));
  // Maps and Sets that grow, lose entries, and reuse their places.
  const collections = resolve(projectRoot, "tests/fixtures/native-hash-collections");
  const collectionsRun = spawnSync(driver, ["run", `${collections}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(collectionsRun.status, 0, collectionsRun.stderr);
  assert.equal(
    collectionsRun.stdout.split("\n").filter((line) => !/^(compiled|cache hit)/.test(line)).join("\n"),
    readFileSync(`${collections}.txt`, "utf8"),
  );
  // C's `long` types, named or behind a pointer: as a status, a number C reads
  // or fills, and beside a handle filled through a named pointer type.
  const integerTypes = resolve(projectRoot, "tests/fixtures/native-integer-types");
  const integerTypesRun = spawnSync(driver, ["run", `${integerTypes}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(integerTypesRun.status, 0, integerTypesRun.stderr);
  assert.equal(integerTypesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${integerTypes}.txt`, "utf8"));
  // The same C, compiled where the header gives a number another type.
  const integerTypesEmit = spawnSync(driver, ["emit", `${integerTypes}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL", maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(integerTypesEmit.status, 0, integerTypesEmit.stderr);
  const otherSystem = resolve(directory, "integer-types-other-system");
  const otherSystemBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-Wall", "-Wextra", "-Werror", "-DZINT_OTHER_SYSTEM", "-", "-o", otherSystem,
  ], { cwd: resolve(projectRoot, "tests/fixtures"), input: integerTypesEmit.stdout, encoding: "utf8", timeout: 120_000 });
  assert.equal(otherSystemBuild.status, 0, otherSystemBuild.stderr);
  const otherSystemRun = spawnSync(otherSystem, [], { encoding: "utf8", timeout: 60_000 });
  assert.equal(otherSystemRun.stdout, readFileSync(`${integerTypes}.txt`, "utf8"));
  // A union's tags are C `case` labels, so a library can't hold their values.
  const libraryTag = resolve(directory, "library-tag");
  mkdirSync(libraryTag);
  const tagHeader = readFileSync(resolve(projectRoot, "tests/fixtures/native-union.h"), "utf8");
  const headerTag = "#define Z_NATIVE_EVENT_IDLE 0";
  assert.ok(tagHeader.includes(headerTag));
  writeFileSync(resolve(libraryTag, "native-union.h"), tagHeader.replace(headerTag, "extern const int Z_NATIVE_EVENT_IDLE;"));
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-union.h.zd"), resolve(libraryTag, "native-union.h.zd"));
  writeFileSync(resolve(libraryTag, "main.zs"),
    'import native from "./native-union.h";\nfunction main(): i32 {\n  native.z_native_pump();\n  return 0;\n}\n');
  const libraryTagCheck = spawnSync(driver, ["check", resolve(libraryTag, "main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(libraryTagCheck.status, 1);
  assert.match(libraryTagCheck.stderr,
    /variant "idle" needs a value the header gives, and "Z_NATIVE_EVENT_IDLE" keeps its own in a library/);
  // Math in every integer type, next to its limits and past them.
  const arithmetic = resolve(projectRoot, "tests/fixtures/native-integer-arithmetic");
  const arithmeticProgram = resolve(directory, "integer-arithmetic");
  const arithmeticBuild = spawnSync(driver, ["build", `${arithmetic}.zs`, arithmeticProgram], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(arithmeticBuild.status, 0, arithmeticBuild.stderr);
  const arithmeticRun = spawnSync(arithmeticProgram, [], { encoding: "utf8", timeout: 60_000 });
  assert.equal(arithmeticRun.status, 0, arithmeticRun.stderr);
  assert.equal(arithmeticRun.stdout, readFileSync(`${arithmetic}.txt`, "utf8"));
  for (const type of ["i8", "i16", "i32", "i64", "isize", "u8", "u16", "u32", "u64", "usize"]) {
    const operations = ["add", "subtract", "multiply", "divide", "remainder"];
    if (type.startsWith("i")) operations.push("negate");
    for (const operation of operations) {
      const past = spawnSync(arithmeticProgram, [`${type}-${operation}`], { encoding: "utf8", timeout: 60_000 });
      assert.equal(past.signal, "SIGABRT", `${type}-${operation} printed ${past.stdout}`);
      assert.equal(past.stdout, "");
    }
  }
  // Handles that are all `void *` to C, whose release may take fixed numbers,
  // and UTF-16 text, with and without a declaration.
  const untypedHandles = resolve(projectRoot, "tests/fixtures/native-untyped-handles");
  const untypedHandlesRun = spawnSync(driver, ["run", `${untypedHandles}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(untypedHandlesRun.status, 0, untypedHandlesRun.stderr);
  assert.equal(untypedHandlesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${untypedHandles}.txt`, "utf8"));
  const handleProject = resolve(directory, "untyped-handles");
  mkdirSync(handleProject);
  const handleHeader = readFileSync(`${untypedHandles}.h`, "utf8");
  const handleContract = readFileSync(`${untypedHandles}.h.zd`, "utf8");
  const closed = "export function ZCryptClose(move algorithm: _, flags: _ { fixed 0; }, level: _ { fixed -2; }): _;";
  const opened = 'const session = native.ZNetOpen("a", 1);\n  if (session == null) return 1;';
  for (const [written, changed, body, message] of [
    ["", "", `${opened}\n  native.ZCryptBits(session);`, /expected .*ZCryptKey, found .*ZNetSession/],
    [closed, "", "", /native handle deinit "ZCryptClose" takes 3 arguments; Z passes the handle first, so fix each other one: export function ZCryptClose\(move algorithm: _, flags: _ \{ fixed 0; \}, level: _ \{ fixed 0; \}\): _;/],
    [closed, closed.replace("move algorithm", "in algorithm"), "", /"ZCryptOpen" releases its result with "ZCryptClose", which must consume one ZCryptAlgorithm/],
    ["fixed -2", "fixed 40000", "", /fixed number 40000 does not fit parameter "level", which is short/],
    ["fixed 0; }, level", "fixed -1; }, level", "", /fixed number -1 does not fit parameter "flags", which is unsigned long/],
    ["provider: null", "provider: _ { fixed 0; }", "", /fixed number 0 requires a C integer; parameter "provider" is LPCWSTR/],
    ["export function ZTextParts(text: _, in between: _): _;", "", 'native.ZTextParts("a b", " ");',
      /parameter "text" of "ZTextParts" is const wchar_t \*, and the header doesn't say that the text ends in a zero; a \.zd line for it says so with text: _/],
  ] as const) {
    assert.ok(handleContract.includes(written), written);
    writeFileSync(resolve(handleProject, "native-untyped-handles.h"), handleHeader);
    writeFileSync(resolve(handleProject, "native-untyped-handles.h.zd"), handleContract.replace(written, changed));
    writeFileSync(resolve(handleProject, "main.zs"),
      `import native from "./native-untyped-handles.h";\nfunction main(): i32 {\n  ${body}\n  return 0;\n}\n`);
    const refused = spawnSync(driver, ["check", resolve(handleProject, "main.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(refused.status, 1, changed || body);
    assert.match(refused.stderr, message, changed || body);
  }
  // A project that names its oldest system can't use what came later: a C
  // function, or a method, property or class of an Objective-C header.
  if (process.platform === "darwin") {
    const newerProject = resolve(directory, "newer-declarations");
    mkdirSync(newerProject);
    copyFileSync(resolve(projectRoot, "tests/fixtures/native-newer-declarations/newer.h"), resolve(newerProject, "newer.h"));
    const useNewer = (command: string, body: string, minimum: string) => {
      writeFileSync(resolve(newerProject, "z.json"), JSON.stringify({ target: {
        name: "newer", entry: "main.zs", link: { frameworks: ["Foundation"] },
        ...(minimum === "" ? {} : { platform: "macos", minimumVersion: minimum }),
      } }));
      writeFileSync(resolve(newerProject, "main.zs"), `import native from "./newer.h";
function main(): i32 {
  const lamp = native.ZNLamp.alloc().init();
  lamp.level = 2;
  ${body}
  return 0;
}
`);
      return spawnSync(driver, [command, newerProject], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    };
    for (const [body, name, version] of [
      ["native.zn_recent(1);", "zn_recent", "13.5"],
      ["native.zn_future(1);", "zn_future", "99.0"],
      ["native.zn_region(1);", "zn_region", "99.0"],
      ["native.ZNShade.alloc().init().lower(1);", "lower:", "99.0"],
      ["lamp.pulse(1);", "pulse:", "13.5"],
      ["const warmth = lamp.warmth;", "warmth", "13.5"],
      ["lamp.warmth = 3;", "warmth", "13.5"],
      ["const glass = native.ZNGlass.alloc();", "ZNGlass", "13.5"],
      ["const depth = native.ZNHologram.depth();", "ZNHologram", "99.0"],
    ] as const) {
      const refused = useNewer("check", body, "13.0");
      assert.equal(refused.status, 1, body);
      assert.ok(refused.stderr.includes(`${name}" requires macos ${version}, but the deployment target is macos 13.0`), `${body}: ${refused.stderr}`);
    }
    const gone = useNewer("check", "native.zn_gone(1);", "13.0");
    assert.equal(gone.status, 1);
    assert.match(gone.stderr, /"zn_gone" [^\n]*obsolete/);
    // This one needs no minimum version: it never exists.
    for (const minimum of ["13.0", ""]) {
      const never = useNewer("check", "native.zn_never(1);", minimum);
      assert.equal(never.status, 1);
      assert.match(never.stderr, /"zn_never" [^\n]*unavailable/);
    }
    for (const [body, minimum] of [
      ["native.zn_plain(1);\n  native.zn_old(1);\n  lamp.brighten(1);\n  const shade = native.ZNShade.alloc().init();", "13.0"],
      ["native.zn_recent(1);\n  lamp.pulse(1);\n  lamp.warmth = 3;\n  const glass = native.ZNGlass.alloc().init();\n  glass.tint(1);", "13.5"],
      ["native.zn_future(1);", ""],
    ] as const) {
      const allowed = useNewer("check", body, minimum);
      assert.equal(allowed.status, 0, `${body}: ${allowed.stderr}`);
    }
    // `if available` asks the system, and its block may use what is as old.
    const guarded = resolve(projectRoot, "tests/fixtures/native-newer-declarations");
    const guardedRun = spawnSync(driver, ["run", guarded], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(guardedRun.status, 0, guardedRun.stderr);
    assert.equal(guardedRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(resolve(guarded, "expected.txt"), "utf8"));
    const guardedSource = readFileSync(resolve(guarded, "main.zs"), "utf8");
    copyFileSync(resolve(guarded, "z.json"), resolve(newerProject, "z.json"));
    for (const [written, changed, message] of [
      ["if available (native.ZNLamp.pulse) console", "console", "\"pulse:\" requires macos 13.5, but the deployment target is macos 13.0; use it inside `if available (...) { ... }`"],
      ["native.zn_plain(0)", "native.zn_recent(0)", "\"zn_recent\" requires macos 13.5"],
      ["native.zn_plain(0)", "native.zn_future(0)", "\"zn_future\" requires macos 99.0"],
      ["{lamp.pulse(3)}", "{lamp.hover(3)}", "\"hover:\" requires macos 99.0, but the deployment target is macos 13.0 and this block asks only for macos 13.5"],
      ["console.log(\"no glass\")", "native.ZNGlass.alloc()", "\"native.ZNGlass\" requires macos 13.5"],
      ["if available (native.ZNGlass)", "if available (native.ZNMissing)", "\"native.ZNMissing\" is not a class, method, property or function that an imported Apple header declares"],
      ["if available (native.ZNGlass)", "if available (native.zn_plain)", "the header doesn't say which macos brought \"native.zn_plain\", so there is nothing to ask"],
      ["if available (native.ZNGlass)", "if available (native.ZNGlass && true)", "names one type, member or function of an Apple header"],
    ] as const) {
      assert.ok(guardedSource.includes(written), written);
      writeFileSync(resolve(newerProject, "main.zs"), guardedSource.replace(written, changed));
      const refused = spawnSync(driver, ["check", newerProject], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
      assert.equal(refused.status, 1, changed);
      assert.ok(refused.stderr.includes(message), `${changed}: ${refused.stderr}`);
    }
    const ran = useNewer("run", "native.zn_recent(1);\n  lamp.pulse(1);\n  lamp.warmth = 3;", "13.5");
    assert.equal(ran.status, 0, ran.stderr);
  }
  // A C struct that Z writes the size of, and whose other fields start at zero.
  const partialStructs = resolve(projectRoot, "tests/fixtures/native-partial-structs");
  const partialStructsRun = spawnSync(driver, ["run", `${partialStructs}.zs`], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(partialStructsRun.status, 0, partialStructsRun.stderr);
  assert.equal(partialStructsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(`${partialStructs}.txt`, "utf8"));
  const partialProject = resolve(directory, "partial-structs");
  mkdirSync(partialProject);
  const partialHeader = readFileSync(`${partialStructs}.h`, "utf8");
  const partialContract = readFileSync(`${partialStructs}.h.zd`, "utf8");
  const timingFacts = "size bytes;\n    zero;";
  for (const [written, changed, body, message, header = partialHeader] of [
    ["", "", "const timing = native.Timing({ bytes: 4 });", /Z sets "bytes" to the size of native\.Timing; leave it out/],
    ["", "", "let timing = native.Timing();\n  timing.bytes = 4;", /cannot assign to readonly field "bytes"/],
    ["", "", "const corner = native.Corner({ x: 1 });", /missing field "y" when constructing native\.Corner/],
    [timingFacts, "zero;\n    zero;", "", /foreign type "Timing" cannot declare zero more than once/],
    [timingFacts, "size bytes;\n    size rate;", "", /foreign type "Timing" cannot declare size more than once/],
    [timingFacts, "size bytes;", "", /"Timing" has a field that Z has no type for; declare `zero;` too, so that it starts at zero/],
    [timingFacts, "size scale;\n    zero;", "", /"Timing" has no integer field "scale" to hold its size/],
    [timingFacts, "size label;\n    zero;", "", /"Timing" has no integer field "label" to hold its size/],
    [timingFacts, "size missing;\n    zero;", "", /"Timing" has no integer field "missing" to hold its size/],
    [timingFacts, "zero;\n    move;\n    deinit timing_close;", "", /foreign type "Timing" declares size or zero, which are for a plain C struct/],
    ["export type Panel { zero; }", "export type Border { zero; }", "", /size and zero are for a C struct, and "Border" is not one/],
    ["export type Panel { zero; }", "export type Missing { zero; }", "", /declaration names unknown foreign type "Missing"/],
    ["", "", "", /"Timing" cannot start at zero: the header says that "label" is never null/,
      partialHeader.replace("const char *label;", "const char *_Nonnull label;")],
    ["", "", "", /"Panel" cannot start at zero: the header says that "corner\.owner" is never null/,
      partialHeader.replace("int32_t y;\n} Corner;", "int32_t y;\n  void *_Nonnull owner;\n} Corner;")],
  ] as const) {
    const name = `${changed} ${body} ${message}`;
    assert.ok(partialContract.includes(written), written);
    writeFileSync(resolve(partialProject, "native-partial-structs.h"), header);
    writeFileSync(resolve(partialProject, "native-partial-structs.h.zd"), partialContract.replace(written, changed));
    writeFileSync(resolve(partialProject, "main.zs"),
      `import native from "./native-partial-structs.h";\nfunction main(): i32 {\n  ${body}\n  return 0;\n}\n`);
    const refused = spawnSync(driver, ["check", resolve(partialProject, "main.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(refused.status, 1, name);
    assert.match(refused.stderr, message, name);
  }
  // Paths and arguments outside ASCII, from a directory whose name is too.
  const unicodePaths = resolve(directory, "mein café 日本 😀");
  cpSync(resolve(projectRoot, "tests/fixtures/native-unicode-paths"), unicodePaths, { recursive: true });
  const unicodeRun = spawnSync(driver, ["run", "main.zs"], {
    cwd: unicodePaths, encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(unicodeRun.status, 0, unicodeRun.stderr);
  assert.equal(unicodeRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), readFileSync(resolve(unicodePaths, "main.txt"), "utf8"));
  // Environment variables, one of them in bytes that are no text.
  const environment = resolve(directory, "native-environment.zs");
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-environment.zs"), environment);
  const environmentText = readFileSync(resolve(projectRoot, "tests/fixtures/native-environment.txt"), "utf8");
  for (const [setting, expected] of [
    ["", environmentText],
    ["export Z_TEST_INVALID=$(printf '\\377');", environmentText.replace("INVALID: not set", "INVALID: the environment variable is not valid UTF-8")],
  ] as const) {
    const run = spawnSync("/bin/sh", ["-c", `${setting} exec "$0" run "$1"`, driver, environment], {
      env: { ...process.env, Z_TEST_TEXT: "café 日本 😀", Z_TEST_EMPTY: "" },
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(run.status, 0, run.stderr);
    assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected);
  }
  const bufferProject = resolve(directory, "byte-buffers");
  mkdirSync(bufferProject);
  const bufferHeader = readFileSync(`${byteBuffers}.h`, "utf8");
  const bufferContract = readFileSync(`${byteBuffers}.h.zd`, "utf8");
  const useBuffers = (command: string, body: string, contract = bufferContract, header = bufferHeader) => {
    writeFileSync(resolve(bufferProject, "native-byte-buffers.h"), header);
    writeFileSync(resolve(bufferProject, "native-byte-buffers.h.zd"), contract);
    writeFileSync(resolve(bufferProject, "main.zs"),
      `import native from "./native-byte-buffers.h";\nfunction main(): i32 {\n  ${body}\n  return 0;\n}\n`);
    return spawnSync(driver, [command, resolve(bufferProject, "main.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
  };
  // C can't be told the length of a slice that its integer type can't hold.
  const tooLong = useBuffers("run", "let bytes = Array<u8>();\n  bytes.appendRepeated(1, 256);\n  native.zbuf_tiny(bytes);");
  assert.notEqual(tooLong.status, 0);
  assert.match(tooLong.stderr, /Z runtime error: "input" given to zbuf_tiny has more bytes than its C length can say/);
  const longest = useBuffers("run", "let bytes = Array<u8>();\n  bytes.appendRepeated(1, 255);\n  native.zbuf_tiny(bytes);");
  assert.equal(longest.status, 0, longest.stderr);
  // The same for a length that C also writes to.
  const tooMuchRoom = useBuffers("run", "let bytes = Array<u8>();\n  bytes.appendRepeated(1, 256);\n  let size;\n  native.zbuf_pinch(inout bytes, out size);");
  assert.notEqual(tooMuchRoom.status, 0);
  assert.match(tooMuchRoom.stderr, /Z runtime error: "destination" given to zbuf_pinch has more bytes than its C length can say/);
  const mostRoom = useBuffers("run", "let bytes = Array<u8>();\n  bytes.appendRepeated(1, 255);\n  let size;\n  native.zbuf_pinch(inout bytes, out size);\n  if (size != 1) return 3;");
  assert.equal(mostRoom.status, 0, mostRoom.stderr);
  for (const [body, message] of [
    ["const bytes: u8[2] = [1, 2];\n  native.zbuf_sum(bytes, 2);", /"zbuf_sum" expects 1 argument\(s\), found 2/],
    ["let bytes: u8[2] = [1, 2];\n  native.zbuf_fill(bytes, 3);", /"zbuf_fill" requires inout <mutable binding> for parameter 1/],
    ["const bytes: u8[2] = [1, 2];\n  native.zbuf_fill(inout bytes, 3);", /inout argument "bytes" requires a mutable let binding/],
    ["const words: i32[2] = [1, 2];\n  native.zbuf_sum(words);", /expected Slice<u8>/],
  ] as const) {
    const refused = useBuffers("check", body);
    assert.equal(refused.status, 1, body);
    assert.match(refused.stderr, message, body);
  }
  const otherHeader = `${bufferHeader}
int zbuf_words(const int *data, size_t length);
int zbuf_each(const unsigned char *data, size_t length, void (*done)(void));
int zbuf_log(const unsigned char *data, size_t length, ...);
`;
  const sum = "project input: Slice<u8> { data data; length length; }";
  for (const [written, changed, message] of [
    [sum, "project in input: Slice<u8> { data data; length length; }", /a Slice is already borrowed; omit `in`/],
    [sum, "project input: Slice<f32> { data data; length length; }", /a native byte buffer is a `Slice<u8>`/],
    [sum, "project input: Slice<u8> { data data; }", /requires both `data <parameter>;` and `length <parameter>;`/],
    [sum, "project input: Slice<u8> { data data; length missing; }", /names unknown parameter "missing" of "zbuf_sum"/],
    [sum, "project input: Slice<u8> { data data; length data; }", /can be only one part of one byte buffer/],
    [sum, "project inout input: Slice<u8> { data data; length length; }", /requires its parameter to be written `inout data: _`/],
    ["zbuf_mark(inout to: _, out length: _)", "zbuf_mark(inout to: _, length: _)",
      /the length of byte buffer "destination" of "zbuf_mark" is a pointer that C reads and writes; write `out length: _` for it/],
    ["zbuf_sum(in data: _, length: _): _ {\n    project input", "zbuf_sum(inout data: _, length: _): _ {\n    project inout input",
      /requires a pointer C may write through, found const unsigned char \*/],
    ["export function zbuf_sum(", "export function zbuf_words(", /requires a pointer to bytes or void, found const int \*/],
    ["export function zbuf_sum(in data: _, length: _)", "export function zbuf_each(in data: _, length: _, in done: _)",
      /callback "done" of "zbuf_each" cannot be combined with a byte buffer yet/],
    ["export function zbuf_sum(", "export function zbuf_log(", /"zbuf_log" takes any number of C arguments, which cannot be combined with a byte buffer yet/],
  ] as const) {
    assert.ok(bufferContract.includes(written), written);
    const refused = useBuffers("check", "return 0;", bufferContract.replace(written, changed), otherHeader);
    assert.equal(refused.status, 1, changed);
    assert.match(refused.stderr, message, changed);
  }
  // A C callback with a context receives opaque handles as borrowed views,
  // enums, and its context anywhere, including through a typedef such as
  // GLib's gpointer; the adapter takes the header's exact signature.
  const callbackArgumentsRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-callback-arguments.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(callbackArgumentsRun.status, 0, callbackArgumentsRun.stderr);
  assert.equal(callbackArgumentsRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "42 1 208 1020 -2 24\n");
  // A `_Nonnull` handle needs no check in Z; NULL from C stops the program
  // before the closure runs.
  const nonNullRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-callback-nonnull.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.notEqual(nonNullRun.status, 0, nonNullRun.stderr);
  assert.equal(nonNullRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "18\n");
  assert.match(nonNullRun.stderr, /Z runtime error: a C callback received NULL for a non-null handle/);
  // A nullable opaque pointer takes a borrowed handle or null; a callback's
  // type line makes a handle non-null or states a signature the header
  // erases, as GCallback does; a release may take more than its context, as
  // GClosureNotify does.
  const typeLinesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-callback-type-lines.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(typeLinesRun.status, 0, typeLinesRun.stderr);
  assert.equal(typeLinesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "52 151\n42\n8 9 1 2\n");
  const typeLineTrapRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-callback-type-line-trap.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.notEqual(typeLineTrapRun.status, 0, typeLineTrapRun.stderr);
  assert.equal(typeLineTrapRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "40\n");
  assert.match(typeLineTrapRun.stderr, /Z runtime error: a C callback received NULL for a non-null handle/);
  const typeLineProject = resolve(directory, "type-line-errors");
  mkdirSync(typeLineProject);
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-c-callback-type-lines.h"), resolve(typeLineProject, "native-c-callback-type-lines.h"));
  writeFileSync(resolve(typeLineProject, "main.zs"), 'import native from "./native-c-callback-type-lines.h";\nfunction main(): i32 { return 0; }\n');
  const connect = (facts: string) => `export function z_tl_connect(in instance: _, move handler: _, data: _, notify: _): _ {\n    callback handler { context data; deinit notify; thread caller; invoked repeatedly; ${facts} }\n  }`;
  const visit = (line: string) => `export function z_tl_visit(in visit: _, data: _, pass_null: _): _ {\n    callback visit { context data; invoked once; ${line} }\n  }`;
  for (const [declaration, message] of [
    [connect(""), /error: callback "handler" on "z_tl_connect" erases its signature; state it with `type \(\.\.\.\) => \.\.\.;` in the callback block/],
    [connect("type (in button: _, data: _) => z_tl_boolean;"), /error: the callback type for "[^"]+" must name the type of "button", because the header erases its signature/],
    [connect("type (button: Unknown, data: _) => z_tl_boolean;"), /error: callback type "Unknown" is not a scalar, enum, text, or handle type this module's declarations use/],
    [visit("thread caller;"), /\.h\.zd:3:19: error: call-scoped native callback "visit" cannot declare a thread/],
    [visit("type (in item: _) => _;"), /error: the callback type lists 1 parameters; the header's "[^"]+" takes 2/],
    [visit("type (in item: _, data: _ | null) => _;"), /error: only a handle callback parameter can be `_ \| null`, found "data"/],
  ] as const) {
    writeFileSync(resolve(typeLineProject, "native-c-callback-type-lines.h.zd"),
      `declare module "native-c-callback-type-lines.h" {\n  export function z_tl_button_get(): _ { borrowed; }\n  ${declaration}\n}\n`);
    const result = spawnSync(driver, ["check", resolve(typeLineProject, "main.zs")], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 1, `${declaration}: ${result.stderr}`);
    assert.match(result.stderr, message, declaration);
    assert.doesNotMatch(result.stderr, /internal compiler error/, declaration);
  }
  // Declarations of one C function chosen by a string argument, as GObject
  // signals: the literal picks the instance and handler types.
  const signalRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-callback-signal-overloads.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(signalRun.status, 0, signalRun.stderr);
  assert.equal(signalRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "14 23 2\n");
  const signalProject = resolve(directory, "signal-overload-errors");
  mkdirSync(signalProject);
  const signalHeader = "native-c-callback-signal-overloads.h";
  copyFileSync(resolve(projectRoot, `tests/fixtures/${signalHeader}`), resolve(signalProject, signalHeader));
  const signalDeclarations = readFileSync(resolve(projectRoot, `tests/fixtures/${signalHeader}.zd`), "utf8");
  for (const [declarations, call, message] of [
    [signalDeclarations, 'native.z_so_signal_connect(button, "destroy", move (b) => {}, 0);',
      /main\.zs:4:\d+: error\[Z0803\]: a call to "z_so_signal_connect" chooses its declaration by a string literal: one of "clicked", "close-request"/],
    [signalDeclarations, 'const name = "clicked";\n  native.z_so_signal_connect(button, name, move (b) => {}, 0);',
      /error\[Z0803\]: a call to "z_so_signal_connect" chooses its declaration by a string literal/],
    [signalDeclarations, 'native.z_so_signal_connect(native.z_so_window(), "clicked", move (b) => {}, 0);',
      /error: expected native\.ZSoButton, found view native\.ZSoWindow/],
    [signalDeclarations.replace('"close-request"', '"clicked"'), "native.z_so_emit_clicked();",
      /error: two declarations of "z_so_signal_connect" take "clicked" for "detailed_signal"/],
    [signalDeclarations.replace('detailed_signal: "close-request"', "detailed_signal: _"), "native.z_so_emit_clicked();",
      /error: declarations of "z_so_signal_connect" must choose by the same string-literal parameter/],
    [signalDeclarations.replace("in button: _): _;", "in button: ZSoWindow): _;"), "native.z_so_emit_clicked();",
      /error: handle-typed parameter "button" requires a C void \* parameter, found ZSoButton \*/],
    [signalDeclarations.replace("flags: _): _ {", 'flags: "x"): _ {'), "native.z_so_emit_clicked();",
      /error: string-literal parameter "flags" requires C text, found int32_t/],
  ] as const) {
    writeFileSync(resolve(signalProject, `${signalHeader}.zd`), declarations);
    writeFileSync(resolve(signalProject, "main.zs"),
      `import native from "./${signalHeader}";\nfunction main(): i32 {\n  const button = native.z_so_button();\n  ${call}\n  return 0;\n}\n`);
    const result = spawnSync(driver, ["check", resolve(signalProject, "main.zs")], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 1, `${call}: ${result.stderr}`);
    assert.match(result.stderr, message, call);
    assert.doesNotMatch(result.stderr, /internal compiler error/, call);
  }
  // C text spelled through a typedef of `char`, and structs that hold a shared
  // object by value, as GLib declares both.
  const objectRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-object-headers.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(objectRun.status, 0, objectRun.stderr);
  assert.equal(
    objectRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "seen 1\n4 5\nobject obj\n",
  );
  // A handle a callback receives stays C's: the closure takes a reference only
  // to keep it. The header's nullability marks change none of its types.
  const lentRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-callback-shared-handles.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(lentRun.status, 0, lentRun.stderr);
  assert.equal(lentRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "called with 1", "called with 1", "ignored", "ignored", "named with 1", "after 1", "kept 2", "given 3", "still 2",
    "closed during the call 0", "closed after it 0", "closed at the end 1", "true false", "",
  ].join("\n"));
  // What crosses between Z and C keeps its owner, text reaches C as text, and a
  // Z name never stands in for a C one or for another Z one.
  const edgeRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-ownership-and-text.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(edgeRun.status, 0, edgeRun.stderr);
  assert.equal(edgeRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "references 1 label", "shown 1 1", "name! name! made! name", "10 5", "10 4", "5 3 10", "one and owned text", "2",
    "now outside", "nested inside", "inside 1", "inside 2", "",
  ].join("\n"));
  // A `try` as an argument: its value was passed on as it is, so C got a struct
  // for its text, or for a trait value.
  const tryArguments = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-try-arguments.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(tryArguments.status, 0, tryArguments.stderr);
  assert.equal(tryArguments.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-try-arguments.txt"), "utf8"));
  // An item replaced through a Slice was never released.
  const sliceItems = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-slice-items.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(sliceItems.status, 0, sliceItems.stderr);
  assert.equal(sliceItems.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-slice-items.txt"), "utf8"));
  // `Result.success(value)` written by hand stopped the compiler.
  const resultValues = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-result-values.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(resultValues.status, 0, resultValues.stderr);
  assert.equal(resultValues.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-result-values.txt"), "utf8"));
  const resultRefusal = resolve(directory, "result-refusal.zs");
  for (const [expression, message, help] of [
    ["Result.success(1)", "Result.success doesn't say which types the Result has", "write both, as in Result<i32, String>.success(...)"],
    ["Result<i32, String>.success", "Result<i32, String>.success needs a value", "write Result<i32, String>.success(value)"],
    ["Option<i32>.some", "Option<i32>.some needs a value", "write Option<i32>.some(value)"],
    ["Shape.round", "Shape.round needs a value", "write Shape.round(value)"],
    ['Result<i32, String>.success("one")', "expected i32, found String", ""],
    ["Result<void, String>.success(1)", "payloadless variant does not accept a value", ""],
  ] as const) {
    writeFileSync(resultRefusal, `enum Shape { round i32, flat }\nfunction main(): i32 {\n  const made = ${expression};\n  return 0;\n}\n`);
    const check = spawnSync(driver, ["check", resultRefusal], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, `${expression}: ${check.stderr}`);
    assert.ok(check.stderr.includes(`error: ${message}`), `${expression}: ${check.stderr}`);
    assert.ok(check.stderr.includes(help), `${expression}: ${check.stderr}`);
  }
  // `lib.answer` is the header's, whatever the body names its own values.
  const namesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-c-local-names.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(namesRun.status, 0, namesRun.stderr);
  assert.equal(namesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "locals 42 42 3 7", "parameters 89 821 43", "loop 1 12", "loop 2 13", "pattern 1 2 2", "closures 50 86 47", "capitals z.dev 5", "later 43 85 6", "",
  ].join("\n"));
  // Words a header defines as macros, and C's own, name every kind of value.
  const macroNamesRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-header-macro-names.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(macroNamesRun.status, 0, macroNamesRun.stderr);
  assert.equal(
    macroNamesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(resolve(projectRoot, "tests/fixtures/native-header-macro-names.txt"), "utf8"),
  );
  const edgeHeader = resolve(projectRoot, "tests/fixtures/native-c-ownership-and-text.h");
  const edgeMistake = resolve(directory, "c-ownership-mistake.zs");
  for (const [body, message] of [
    ["const told = native.z_co_name();\n  const own = copy told;",
      /error: a borrowed native\.char cannot be copied: only the pointer would be; lend it with `in`, or copy C text with String\.from/],
    ['const text: String = "text";\n  const again = String.from(text);',
      /error: String\.from copies C text, a pointer to plain `char`, found "String"; copy a String with `copy`/],
    ["const again = String.from(native.z_co_object());", /error: String\.from copies C text, a pointer to plain `char`, found "native\.ZCoObject"/],
  ] as const) {
    writeFileSync(edgeMistake, `import native from ${JSON.stringify(edgeHeader)};\nfunction main(): i32 {\n  ${body}\n  return 0;\n}\n`);
    const result = spawnSync(driver, ["check", edgeMistake], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${body}: ${result.stderr}`);
    assert.match(result.stderr, message, body);
  }
  // A type the header does not have is an error where it is written, wherever
  // that is; so is one of its functions used as a type.
  const missingType = resolve(directory, "c-missing-type.zs");
  writeFileSync(missingType, [
    `import native from ${JSON.stringify(edgeHeader)};`,
    `import { z_co_object } from ${JSON.stringify(edgeHeader)};`,
    "type Alias = native.Missing;",
    "struct Holder { value: native.Missing; }",
    "enum Choice { one native.Missing, none }",
    "function take(value: native.Missing): void {}",
    "function give(): Array<native.Missing> { return []; }",
    "function local(): void { const value: native.Missing = 1; }",
    "function wrong(value: z_co_object): void {}",
    "function main(): i32 { return 0; }",
    "",
  ].join("\n"));
  const missingTypeCheck = spawnSync(driver, ["check", missingType], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(missingTypeCheck.status, 1, missingTypeCheck.stderr);
  const missingTypeMessage = (name: string) => `error: native contract for "${edgeHeader}" has no checked type "${name}"`;
  assert.deepEqual(missingTypeCheck.stderr.split("\n").filter((line) => line.includes(": error: "))
    .map((line) => line.replace(/^.*c-missing-type\.zs:/, "")), [
    `3:14: ${missingTypeMessage("Missing")}`,
    `4:24: ${missingTypeMessage("Missing")}`,
    `5:19: ${missingTypeMessage("Missing")}`,
    `6:22: ${missingTypeMessage("Missing")}`,
    `7:24: ${missingTypeMessage("Missing")}`,
    `8:39: ${missingTypeMessage("Missing")}`,
    `9:23: ${missingTypeMessage("z_co_object")}`,
  ]);
  // The borrowed handle lives for one invocation: it cannot be stored or
  // captured by an escaping closure.
  const callbackArgumentsHeader = resolve(projectRoot, "tests/fixtures/native-c-callback-arguments.h");
  const callbackEscape = resolve(directory, "callback-escape.zs");
  for (const [body, message] of [
    ["let saved: native.ZCbThing | null = null;\n  native.z_cb_visit((thing) => { saved = thing; });",
      /error: a borrowed native resource cannot escape into owned storage or an owned value result/],
    ["native.z_cb_visit((thing) => {\n    native.z_cb_watch(move (other) => { if (thing != null) return native.z_cb_thing_value(thing); return 0; });\n  });",
      /error: borrowed native resource "thing" cannot escape into a closure/],
  ] as const) {
    writeFileSync(callbackEscape, `import native from "${callbackArgumentsHeader}";\nfunction main(): i32 {\n  ${body}\n  return 0;\n}\n`);
    const result = spawnSync(driver, ["check", callbackEscape], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 1, `${body}: ${result.stderr}`);
    assert.match(result.stderr, message, body);
    assert.match(result.stderr, /callback-escape\.zs:\d+:\d+:/, body);
  }
  // An Objective-C method's callback is a block, which carries its own
  // captured state: its `.zd` contract names no context parameter.
  if (process.platform === "darwin") {
    for (const [fixture, expected] of [
      // NSData.copy borrows an Array<u8> (stored, `in`, a field) and a fixed
      // byte array as its Slice<u8>; native passed the Array, which clang refused.
      ["tests/fixtures/native-objc-data-copy-arrays.zs",
        "array 3 param 3 field 4\nfixed 2 slice 2 kept 3\nsame true false\n"],
      ["tests/fixtures/objc-blocks.zs", "event value=42\nreleased event state 42\n"],
      ["tests/fixtures/objc-nested-blocks.zs", "outer=42\nnested=84\ntoken\nrealm\nreleased=84\n"],
      // What a block may hold depends on the threads that may call it, and a
      // block made on main cleans up there when another thread lets go of it.
      ["tests/fixtures/native-objc-block-threads.zs",
        "56000\nlabel 7\nonce 7\ncaller 3\nhere 13\nfree 3\nsent back\nreleased 6\nreleased 13\nreleased 3\n"],
      ["tests/fixtures/objc-block-runtime-entry.zs", ""],
      // Objects a method returns as `id` or `id<Protocol>`, owned by an array.
      ["tests/fixtures/native-objc-object-arrays.zs",
        "released 1\nholds 4\nholds 2\nholds 3\ntook 3\nreleased 3\nleft 2\nreleased 2\nreleased 4\nkept 1\nreleased 5\ndone\n"],
      // C functions that take or return a collection with the types it holds,
      // which weren't found.
      ["tests/fixtures/native-objc-typed-collections.zs", "2 names, first one\njoined 11\n1 counts\nno info\n2 in a list\n"],
      // `instanceof` narrows a local stored as a typed superclass, also for
      // the rest of a loop body after a negated check that continues or
      // breaks. Stage 0 emits the read uncast, which clang rejects.
      ["tests/fixtures/native-objc-narrowed-reads.zs", "5 10 true 5 5\n-1 -1 false -1 -1\n6 57 -1\n110 15\n"],
      // `instanceof` naming a Z class that extends an Objective-C class, which
      // the resolver refused: false for a plain NSView or a sibling class,
      // true for the class, and the narrowed binding calls its Z methods.
      ["tests/fixtures/native-objc-instanceof-subclasses.zs", [
        "panel 1, view, toggle 3, button", "panel 1, none, none", "true false false true false true false", "",
      ].join("\n")],
      // An inherited property of a Z class that extends an Objective-C one, set
      // through a field and an `in` parameter; `instanceof` with such a value
      // on the left; and a capture narrowed to such a class. Each was refused,
      // though an imported object in the same place was not.
      ["tests/fixtures/native-objc-subclass-properties.zs", "true renamed false\ntrue false false\n4 false\n"],
      // A local with the name of a class the body sends a message to.
      ["tests/fixtures/native-objc-local-names.zs", "true true 3\n"],
      // Objects as a Map's values: `get`, `remove` and `update` each give back
      // one that is counted, and `withLock` can return one.
      ["tests/fixtures/native-objc-map-objects.zs", [
        "made 12", "found 53 53", "other 54 total 638", "deleted true 12", "let go 11", "updated 56 54",
        "replaced 10", "took 53", "locked 53", "removed 9", "cleared 0", "end 0", "",
      ].join("\n")],
      // Structs that hold an object as a Map's values, its keys, and a Set's
      // items: a new slot held no object yet but released one, and an emptied
      // slot kept its object. The numbers count the objects alive.
      ["tests/fixtures/native-objc-map-structs.zs", [
        "values 20", "replaced 19", "deleted true true 17", "took 5 53", "removed 16", "cleared 0 0",
        "keys 20 20", "deleted true true", "left 19 19 19 19", "no x0", "cleared 0", "end 0 0 0 0", "",
      ].join("\n")],
      // A struct held as a trait value: its Objective-C object is released with
      // it, whether the value is dropped, consumed, or moved out.
      ["tests/fixtures/native-objc-trait-structs.zs", "finished 59 true\nmoved 59\nleft false false false\n"],
      // Each closure returns its own type: 2.75 came back as 2 when the closure
      // around it returned an i32.
      ["tests/fixtures/native-closures-in-closures.zs", [
        "lock 2.75 3.5", "nothing a name that is long enough to be owned 5", "got 1",
        "pool false", "inner 5000000000", "tried 61", "converted 2", "object 40", "worker 1",
        "pool false", "inner 200000000000", "failed a name that is long enough to be owned 100", "converted 41",
        "object 41", "worker 40",
        "failed inner: a name that is long enough to be owned 95", "converted big 95",
        "object a name that is long enough to be owned 95", "worker a name that is long enough to be owned 95", "",
      ].join("\n")],
      // A type parameter that an Objective-C class bounds: no type met such a
      // bound, and the body could call methods on it but not read properties.
      ["tests/fixtures/native-objc-class-bounds.zs", [
        "first second third true", "40 60", "returned false", "plain secure", "true false false",
        "40 -1", "35 true", "21", "row 30 true true", "false true", "4 4 18", "",
      ].join("\n")],
      // A class that extends its type parameter, used from three files: each
      // instance is one Objective-C class with its own overrides and storage.
      ["tests/fixtures/native-objc-generic-subclasses/main.zs", [
        "2 1 true", "password:1", "press typed true false", "3 4 6 8", "-2", "7",
        "true false true", "true 1", "true true false", "true true false", "password:1", "28", "4",
        "false true", "gone 9", "",
      ].join("\n")],
      // Such a class implementing a Z trait: a trait value retains the object,
      // calls its Z methods, and sends the message for one Objective-C calls.
      ["tests/fixtures/native-objc-subclass-traits/main.zs", [
        "n1", "236 103 true", "true false false", "press 6", "nplain 3",
        "gone 1", "nresponder 3", "nresponder 3", "gone 4", "gone 3", "end", "gone 7", "",
      ].join("\n")],
      // Generics over an imported type, used from two files: the instance was
      // named by the importing file, so one type became two and clang refused.
      ["tests/fixtures/native-imported-type-arguments/main.zs", "1 1 5\n2 6 7 4\n3\n8\n1 9\n"],
      // The same narrowing through a closure's capture, and a captured `let`
      // a closure assigns. The capture was passed as the storage's class
      // where the closure took the proved one, a narrowed read through it
      // was not cast, and the assigned slot had no ownership: clang refused
      // all three. The last line counts the tracked objects alive.
      ["tests/fixtures/native-objc-closure-captures.zs", [
        "5 6 7 8 9 10 11 12", "-1 -1 -1 -1 -1 -1 -1 -1", "7 57 -1 5 7", "94 3", "",
      ].join("\n")],
      // An `inout` Objective-C parameter: assigning it wrote the callee's
      // copy of the pointer, and a closure capturing it took an
      // `__autoreleasing` slot as a `__strong` one. Stage 0 runs it.
      ["tests/fixtures/native-objc-inout-parameters.zs", "1 2 2 1\n"],
      // Objective-C captures of `Mutex.withLock` and `objc.pool` callbacks.
      // A captured class lost its kind on the way to the lock helper (an
      // internal compiler error), and a captured `in` parameter was read as
      // the reference though the helper holds its address. Stage 0 emits C
      // that clang refuses. The last line captures `this` in pool callbacks.
      ["tests/fixtures/native-objc-lock-and-pool-captures.zs", "7 -1 6 5\n13 22 4\n6 c! 13\n"],
      // An objc.pool body releases the old values of captured variables it
      // assigns, and its own locals at its end. Neither happened, and moving
      // such a local under a condition gave broken C.
      ["tests/fixtures/native-objc-pool-releases.zs", [
        "released 1", "released 2", "3 a1b", "released 3", "end 10", "released 10", "released 10",
        "took 20", "released 20", "took text 20", "moved", "moved", "released 20",
        "checked 1 30", "released 30", "fine", "released 30", "bad 2",
        "kept 83", "released 40", "",
      ].join("\n")],
      // objc.pool with no Objective-C header: the std/objc import makes the
      // program Objective-C; native built it as C, where clang refused
      // @autoreleasepool.
      ["tests/fixtures/native-objc-pool-without-header.zs", "pooled 5\n"],
      // A method on a value read through a class property; the receiver
      // path was looked up whole, as a function the contract does not have.
      ["tests/fixtures/native-objc-class-property-receivers.zs", "true true\n"],
      // A fixed array of Objective-C objects; its accessors returned a
      // pointer with no ownership, which ARC rejects.
      ["tests/fixtures/native-objc-fixed-array-elements.zs", "8 10 8 5 3\n"],
      // A `for...of` binding over Objective-C objects, returned, passed,
      // stored, and captured; it pointed to a const object, which clang
      // refused to convert. The last number on each line counts live objects.
      ["tests/fixtures/native-objc-for-of-elements.zs", [
        "returns 2 true 3", "passes 66 3", "stores 3 3 3 3", "captures 312 3", "after 0", "",
      ].join("\n")],
      // An Array of structs that hold an Objective-C reference: growth,
      // pop, clear, and deinit moved or freed the elements as bytes, which
      // clang refuses under ARC. The counts are the tracked objects alive;
      // Stage 0 leaks one per array.
      ["tests/fixtures/native-objc-struct-array-elements.zs", [
        "grow 40 40 39", "pop 39 40", "assign 100 40", "sum 841", "clear 0 1", "again 7 2", "after grow 0",
        "literal 4 4 4", "after literal 0",
        "named 20 item 19 20", "named pop item 19 20", "after named 0",
        "nested 10 9 10", "after nested 0", "",
      ].join("\n")],
      // `null` for a block parameter the header declares `_Nullable`, also
      // behind an attribute macro; Stage 0 requires an inline closure.
      ["tests/fixtures/native-objc-null-block-arguments.zs", "0 5\ngot 4\n1\ngot 7\n8\ngot 9\n2\n"],
      // objc.pool closures assign captured bindings, also from value-returning
      // pools; the helper took them as const pointers.
      ["tests/fixtures/native-objc-pool-captured-assignment.zs",
        "total 111 doubled 11 label start-pooled word after 5\n"],
      // Block parameters and results spelled through scalar typedefs such as
      // NSInteger; the block literal used Z's own C types, which clang
      // refuses as a different block type.
      ["tests/fixtures/native-objc-block-scalar-typedefs.zs", "asked\nended 7\nasker done\nscore 42\ncheck true\n"],
      // An expression-bodied closure naming an imported class; the class
      // name was taken for a captured local.
      ["tests/fixtures/native-objc-closure-class-references.zs", "42\ntrue\n"],
      // Weak<T> of a native subclass, an imported Objective-C class, a
      // protocol value, objc.Object, and an objc.Adapter.
      ["tests/fixtures/native-objc-weak.zs", [
        "alive 1", "alive 1", "expired 0 0", "held 1 1 1 2", "peer 2", "peer 1", "peer 0",
        "start 42", "dropped 0", "start 42", "kept 42", "lists 2 1 1", "adapter 1", "adapter 0", "",
      ].join("\n")],
      // An override of a selector declared only in a deprecated NSObject
      // category builds under -Werror.
      ["tests/fixtures/native-objc-deprecated-override.zs", "first true\nsecond false\ncalls 2\n"],
      // `NSError **` as `throws`, for each kind of result, and the objects that
      // methods fill through other pointers. Nothing stays alive.
      ["tests/fixtures/native-objc-errors.zs", [
        "opened 2", "open: book 4 no such page", "page 2", "page: book 12 no such page", "closed", "close: book 9 stuck",
        "burn: z.objc 0 burn: failed without giving an error", "took", "filled 7", "note taken", "take: book 5 too thin",
        "peek 1 0", "peeked 8", "peek 1", "nothing there", "last 3", "open false true", "open false false", "count 3 true",
        "find: book 4 no such page", "saved true", "save: book 6 bad options", "notes 2", "review: book 8 too short", "empty: book 1 a book needs pages",
        "empty: book 3 a book needs pages", "alive 0", "sum 3", "two: book 4 no such page", "strict 1",
        "verify: book 0 unchecked", "",
      ].join("\n")],
      // C types that Apple's headers mark as objects, held and passed on
      // without a retain or a release.
      ["tests/fixtures/native-core-foundation/main.zs", [
        "alpha 0.25 0.75", "a text that is too long for a pointer!! 39 39", "background 1", "cleared true",
        "picture 8", "space kCGColorSpaceGenericRGB", "empty true", "font Helvetica 12", "query 2 2",
        "proxies true", "primaries ITU_R_709_2", "",
      ].join("\n").repeat(2)],
      // The same objects handed back through a pointer, and asked for their type.
      ["tests/fixtures/native-core-foundation-outputs/main.zs", `${[
        "made 0 2 color", "missing -1 true", "shared 0.5 0.5", "palette color", "found",
        "swatch blue in a text too long for a pointer", "failed 1", "streams 1 1", "path", "",
      ].join("\n").repeat(2)}signed com.apple.calculator\n0\ntrue\n`],
      // C functions that end in a `CFErrorRef *` throw it.
      ["tests/fixtures/native-core-foundation-errors/main.zs", [
        "a title too long for a pointer: 3", "failed: shelf -4", "no title: shelf 0",
        "z.objc 0: shelf_close failed without giving an error", "warned", "count 0: shelf -2", "check true true",
        "NSCocoaErrorDomain 260", "",
      ].join("\n").repeat(2)],
      // A worker awaits calls that only the main thread may make, and that give
      // back Objective-C objects. This wrote C that didn't compile.
      ["tests/fixtures/native-awaited-objects.zs", "hello, worker\nQUIETLY\nworker!\nnothing\ntotal 144\n"],
      // The system's version, a struct that C names by its typedef alone.
      ["tests/fixtures/native-system-version.zs", "13 or later\n10.15.7 true\n999.0.0 false\n"],
      // AppKit's font weights, numbers whose values only the library has.
      ["tests/fixtures/native-font-weights.zs", "0 true\nfalse\n"],
      // What `out` and `inout` accept, and a null check's end at a call.
      ["tests/fixtures/native-out-exact-types.zs", [
        "/one", "/moved", "cleared true", "null after the if", "/two", "/two", "/again", "after the loop true", "/kept",
        "square 3", "side -9", "items 7 2", "",
      ].join("\n")],
      // A struct and classes imported by name alone, without the header types
      // that their fields and properties use. This was an internal error.
      ["tests/fixtures/native-selective-headers.zs", "13 true true\ntrue true\n"],
      // Closures that change what is around them, where that is allowed.
      ["tests/fixtures/native-closure-changes.zs", [
        "before item 1", "before item 2", "before item 3", "before item 8", "after 1 item 7", "kept item 2 2",
        "with 2", "apart 4 4", "own 15", "square 3", "side -9", "again 4", "round 9", "inner 0 item 1",
        "basket 1 2 1", "emptied 0", "",
      ].join("\n")],
      // A captured variable given another value inside withLock, which gave
      // broken C, and inside thread.spawn, which never released the old one.
      // No closure released the old value of its own `inout` parameter, and a
      // throwing withLock body without a result aborted when it succeeded.
      ["tests/fixtures/native-captured-assignment.zs", [
        "released 1", "locked 5 5 6 a0b 4", "pushed 5 6", "released 6",
        "released 20", "released 21", "through 22", "released 22",
        "released 32", "owned 4 30", "released 30",
        "released 40", "released 50", "parameters 51", "released 51", "released 41",
        "unlocked", "unused", "fine", "bad 2", "worker 106", "",
      ].join("\n")],
      // withLock inside a closure that is kept: the body's uses of what that
      // closure captured were taken for the closure's own, which gave broken C.
      ["tests/fixtures/native-lock-in-closure.zs", [
        "shared 2 3 4", "released 1", "expressions 13 13 35", "released 2",
        "released 3", "released 4", "changes 3 5", "released 5",
        "nested 23 51", "released 6",
        "a1 kept 1", "a1 kept 1 kept 1", "no room for kept 1",
        "receiver 11", "workers 0", "",
      ].join("\n")],
      // A subclass of a class that observes itself in its initializer: the
      // observation swaps in a runtime subclass of the Z class, which the
      // generated initializer took for a foreign object and aborted.
      ["tests/fixtures/native-objc-subclass-kvo-init.zs", "swapped true true\nobserved 2 23 4\nalive 2\nafter 0\n"],
      // Overloaded methods Objective-C calls: by the selector of an override
      // and of a protocol's requirement, and through objc.selector, which
      // takes the member with the registration's callback type.
      ["tests/fixtures/native-objc-overloaded-members.zs", "41 1082 12 46\n21 14 10\n4040 2\n"],
      // objc.action: declared, standard undeclared, and native subclass actions.
      ["tests/fixtures/native-objc-action.zs", "true true true\ntrue true\n"],
      // objc.connect validate: answers validateMenuItem: from a Z closure.
      ["tests/fixtures/native-objc-menu-validate.zs",
        "disabled false checks 1\nenabled true checks 2\nfired 1\nreleased\ndone\n"],
      // Generated helpers used only in a class constructor or deinit: a block
      // adapter, String and NSString conversion, NSData.copy, objc.connect,
      // objc.pool, and Mutex.withLock. Helper scans walked functions alone,
      // so clang found each one undeclared.
      ["tests/fixtures/native-objc-constructor-bridges.zs",
        "block 19\nconstructed 2 constructed 3 4 8 1\ndeinit block 9\ndeinit 2\nreleased 1\n"],
      // A re-exported alias named like an imported Objective-C class is the Z
      // type; native lowered the alias as the class, so its literal had no
      // defaults and no trait box, which clang refused.
      ["tests/fixtures/native-objc-alias-type-name/main.zs",
        "a zoom=1 tint=none title=none\nb zoom=1 tint=0.5 title=home\n"],
      // objc.bind: one adapter answers both weak protocol properties until the
      // binding is released, then both read nil.
      ["tests/fixtures/native-objc-bind.zs", "3 7 -1 false\n"],
      // objc.adapt, objc.bind, and objc.register in a constructor and a
      // method. Constructors come before the adapter helpers in the
      // generated C, which declared no prototypes for them.
      ["tests/fixtures/native-objc-adapt-in-constructor.zs", "constructed 324\nreplaced 354\nreleased 50\n"],
      // A stored Option of an Objective-C object or protocol value, read,
      // passed, returned, copied, captured, matched, and replaced while a
      // reader holds it. A read copied the payload without retaining it, so
      // both holders released it.
      ["tests/fixtures/native-objc-option-reads.zs", [
        "reads 1 1 2 true true true 2", "passes 3 3 3 3 1", "returns 3 true true 1", "captures 4 4 4 1",
        "cleared 5 -1 1", "replaced 5 6 7 3", "matches 8 8 8 8 true 1", "protocol 9 9 9 1", "kept 9 9 1",
        "after 0", "",
      ].join("\n")],
      // objc.adapt answers the methods a protocol inherits from the protocols
      // it extends, and conforms to them; only the child's own were forwarded.
      ["tests/fixtures/native-objc-inherited-protocol.zs", "answers 7\ndrive 4209\nchanges 5 kept 1 value 9\n"],
      // `??` on a nullable NSString gives the string, or the fallback for nil,
      // and on an Option of an Objective-C object it shares the payload.
      ["tests/fixtures/native-objc-nullish-fallback.zs",
        "Hello guest and ada\nnames ada nobody\navatar true false true false false true false true\n"],
      // A generic Z class or struct over an imported Objective-C class or a
      // Z subclass of one, stored, passed, returned, and replaced. Lowering
      // took the argument for a Z class of its name, which clang refused.
      // The counts are the tracked objects alive.
      ["tests/fixtures/native-objc-generic-arguments.zs", [
        "imported 1 2 2", "subclasses 6 12 3 2", "collections 2 37 4", "passes 18 30 9 10 2", "moved 30",
        "replaces 11 12 14 3", "returned 15 true 1", "appkit 20 30 true", "after 0", "",
      ].join("\n")],
      // A non-null NSString template part is its UTF-8 bytes, stored, a
      // message result, narrowed, and among other values, as in Stage 0.
      ["tests/fixtures/native-objc-string-templates.zs", [
        "stored=héllo empty=[]", "temporary=héllo wörld property=HÉLLO", "narrowed=maybe",
        "count=3 héllo/HÉLLO! ok=true ratio=0.5", "total=9890 closure=HÉLLO", "",
      ].join("\n")],
      // An Objective-C enum payload built, stored and matched in a class
      // constructor and deinit.
      ["tests/fixtures/native-objc-class-body-enum-payloads.zs", "warm 4\nlength 5\ndeinit 5 3\n"],
    ]) {
      const blockRun = spawnSync(driver, ["run", resolve(projectRoot, fixture)], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(blockRun.status, 0, `${fixture}: ${blockRun.stderr}`);
      assert.equal(blockRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected, fixture);
    }
    // A block that holds something another thread may not use, or that uses
    // main-thread state, stops the program when one calls or drops it.
    const blockThreads = resolve(directory, "block-threads");
    mkdirSync(blockThreads);
    for (const suffix of [".h", ".h.zd"]) copyFileSync(
      resolve(projectRoot, `tests/fixtures/native-objc-block-threads${suffix}`),
      resolve(blockThreads, `native-objc-block-threads${suffix}`),
    );
    const blockProgram = (body: string) => {
      writeFileSync(resolve(blockThreads, "main.zs"), `import console from "std/console";
import objc from "std/objc";
import { thread } from "std/thread";
import native from "./native-objc-block-threads.h";
class Total { value: i32; }
function keep(): void {
  const total = new Total({ value: 0 });
  native.ZBT.keep(move (value: i32): void => { total.value = value; });
}
async function main(): i32 {
  ${body}
  console.log("not reached");
  return 0;
}
`);
      return resolve(blockThreads, "main.zs");
    };
    for (const [body, method, use] of [
      ["const total = new Total({ value: 0 });\n  native.ZBT.elsewhere(move (value: i32): void => { total.value = value; });", "elsewhere", "called"],
      ["let calls: i32 = 0;\n  native.ZBT.elsewhere(move (value: i32): void => { calls = value; });", "elsewhere", "called"],
      ["native.ZBT.elsewhere(move (value: i32): void => { const main = native.ZBTMainOnly.value(); });", "elsewhere", "called"],
      ["native.ZBT.callerElsewhere(move (value: i32): void => {});", "callerElsewhere", "called"],
      ["const worker = thread.spawn(move (): void => { objc.pool((): void => { keep(); }); native.ZBT.dropElsewhere(); });\n  await worker;", "keep", "released"],
    ] as const) {
      const stopped = spawnSync(driver, ["run", blockProgram(body)], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.notEqual(stopped.status, 0, body);
      assert.ok(stopped.stderr.includes(
        `Z runtime error: the closure given to ZBT.${method} was ${use} on another thread than the one that gave it`,
      ), `${body}: ${stopped.stderr}`);
      assert.doesNotMatch(stopped.stdout, /not reached/, body);
    }
    // `thread any` settles it when the program is built instead.
    for (const [body, message] of [
      ["const total = new Total({ value: 0 });\n  native.ZBT.everywhere(1, move (value: i32): void => { total.value = value; });",
        'capture "total" of type "Total" is not shareable across arbitrary threads'],
      ["const plain = new Total({ value: 0 });\n  native.ZBT.onceElsewhere(move (value: i32): void => { plain.value = value; });",
        'capture "plain" of type "Total" is not shareable across arbitrary threads'],
      ["const plain = native.ZBTPlain.alloc().init();\n  native.ZBT.everywhere(1, move (value: i32): void => { const read = plain.value; });",
        'capture "plain" of type "native.ZBTPlain" is not shareable across arbitrary threads'],
      ["let calls: i32 = 0;\n  native.ZBT.everywhere(1, move (value: i32): void => { calls = calls + value; });",
        'this closure changes "calls", but several threads may call it at once; keep the value in a Mutex'],
      ["native.ZBT.everywhere(1, move (value: i32): void => { const main = native.ZBTMainOnly.value(); });",
        'error[Z0711]: method "native.ZBTMainOnly.value" requires thread.main executor context'],
    ] as const) {
      const refused = spawnSync(driver, ["check", blockProgram(body)], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(refused.status, 1, `${body}: ${refused.stderr}`);
      assert.ok(refused.stderr.includes(message), `${body}: ${refused.stderr}`);
    }
    // Z calls methods that give an error or an object through a pointer, but
    // can't be the one that gives it yet.
    const errors = resolve(directory, "objc-errors");
    mkdirSync(errors);
    copyFileSync(resolve(projectRoot, "tests/fixtures/native-objc-errors.h"), resolve(errors, "native-objc-errors.h"));
    const strict = (member: string) => `@thread(main)
class Strict extends library.Reader {
  constructor() { super.init(); }
  ${member}
}`;
    for (const [declarations, body, message] of [
      ["", "book.open(1);", "throwing call requires `attempt` or `try`"],
      ["", "book.last(null);", '"library.Book.last" requires out <mutable binding> for parameter 1'],
      [strict('override function check(value: i32): void as "check:error:" {}'), "",
        'Objective-C selector "check:error:" gives its error or an object through a pointer, which an override can\'t do yet'],
      [strict('override function run(): i32 as "run" { super.verify(1); return 1; }'), "",
        'superclass calls to "verify:error:", which gives its error or an object through a pointer, aren\'t supported yet'],
      ["class Own implements library.Checker { function check(value: i32): boolean { return true; } }",
        "const own = new Own({});\n  const adapter = objc.adapt<library.Checker>(own);",
        'Objective-C protocol method "check:error:" gives its error or an object through a pointer, which a Z method can\'t do yet'],
    ] as const) {
      writeFileSync(resolve(errors, "main.zs"), `import objc from "std/objc";
import library from "./native-objc-errors.h";
${declarations}
function use(in book: library.Book): void {
  ${body}
}
function main(): i32 { return 0; }
`);
      const refused = spawnSync(driver, ["check", resolve(errors, "main.zs")], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(refused.status, 1, `${declarations}${body}: ${refused.stderr}`);
      assert.ok(refused.stderr.includes(message), `${declarations}${body}: ${refused.stderr}`);
    }
    // C types that are objects: Z releases them itself, and a result needs an
    // owner, which the header or its declaration states.
    const bridged = resolve(directory, "core-foundation");
    mkdirSync(bridged, { recursive: true });
    const proxies = "export function CFNetworkCopySystemProxySettings(): _ | null";
    const gray = "export function CGColorCreateGenericGray(gray: _, alpha: _): _";
    const pair = "export function CFStreamCreateBoundPair(alloc: null, out readStream: _ | null";
    const code = "export function SecStaticCodeCreateWithPath(in path: _, flags: _, out staticCode: _ | null";
    for (const [framework, contract, body, message] of [
      ["CoreGraphics", "", "CG.CGColorRelease(color);", '"CGColorRelease" can\'t be called: Z retains and releases a CGColorRef itself'],
      ["CoreGraphics", "", "CG.CGPathCloseSubpath(path);", "expected CG.CGMutablePathRef | null, found CG.CGPathRef"],
      ["CoreGraphics", "", "CG.CGPathIsEmpty(color);", "expected CG.CGPathRef | null, found CG.CGColorRef"],
      ["CoreGraphics", "", "const is = any instanceof CG.CGMutablePathRef;",
        "instanceof can't check for a CG.CGMutablePathRef: its header has no function that gives the type's ID"],
      ["CoreGraphics", "export type CGColorRef { share CGColorRetain; deinit CGColorRelease; }", "",
        '"CGColorRef" is an Objective-C object, which Z retains and releases itself; remove this declaration'],
      ["CoreGraphics", `${gray} { borrowed; }`, "",
        'the header says that the CGColorRef from "CGColorCreateGenericGray" is owned; remove borrowed;'],
      ["CoreGraphics", `${gray} { deinit CGColorRelease; }`, "",
        "a CGColorRef is an Objective-C object, which Z releases itself; remove deinit CGColorRelease"],
      ["CFNetwork", "", "const settings = CFNetwork.CFNetworkCopySystemProxySettings();",
        '"CFNetworkCopySystemProxySettings" returns a CFDictionaryRef, and the header doesn\'t say who releases it; a .zd line for it says so with owned; or borrowed;'],
      ["CFNetwork", `${proxies};`, "",
        '"CFNetworkCopySystemProxySettings" returns a CFDictionaryRef, and the header doesn\'t say who releases it; write owned; or borrowed;'],
      ["CoreFoundation", "", "let input;\n  let output;\n  CF.CFStreamCreateBoundPair(null, out input, out output, 64);",
        '"CFStreamCreateBoundPair" hands back a CFReadStreamRef, and the header doesn\'t say who releases it; a .zd line for it says so with out readStream: _ | null { owned; } or { borrowed; }'],
      ["CoreFoundation", `${pair}, out writeStream: _ | null { owned; }, transferBufferSize: _): _;`, "",
        '"CFStreamCreateBoundPair" hands back a CFReadStreamRef, and the header doesn\'t say who releases it; write out readStream: _ | null { owned; } or { borrowed; }'],
      ["Security", `${code} { borrowed; }): _;`, "",
        'the header says that the SecStaticCodeRef from "SecStaticCodeCreateWithPath" is owned; remove borrowed;'],
      ["Security", `${code} { deinit CFRelease; }): _;`, "",
        "a SecStaticCodeRef is an Objective-C object, which Z releases itself; remove deinit CFRelease"],
      ["CoreFoundation", "", "CF.CFURLResourceIsReachable(url);", "throwing call requires `attempt` or `try`"],
      ["CoreFoundation", "export function CFURLResourceIsReachable(in url: _, out error: _ | null { borrowed; }): _;", "",
        'the header says that the CFErrorRef from "CFURLResourceIsReachable" is owned; remove borrowed;'],
    ] as const) {
      const declaration = resolve(bridged, `${framework}.h.zd`);
      rmSync(declaration, { force: true });
      if (contract) writeFileSync(declaration, `declare module "${framework}/${framework}.h" {\n  ${contract}\n}\n`);
      writeFileSync(resolve(bridged, "main.zs"), `import objc from "std/objc";
import CF from "CoreFoundation/CoreFoundation.h";
import CFNetwork from "CFNetwork/CFNetwork.h";
import CG from "CoreGraphics/CoreGraphics.h";
import Security from "Security/Security.h";
function use(in color: CG.CGColorRef, in path: CG.CGPathRef, in any: objc.Object, in url: CF.CFURLRef): void {
  ${body}
}
function main(): i32 { return 0; }
`);
      const refused = spawnSync(driver, ["check", resolve(bridged, "main.zs")], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(refused.status, 1, `${contract}${body}: ${refused.stderr}`);
      assert.ok(refused.stderr.includes(message), `${contract}${body}: ${refused.stderr}`);
      rmSync(declaration, { force: true });
    }
    // Clang gives the marked structs of a C++ header another kind.
    writeFileSync(resolve(bridged, "paint.hpp"), `#pragma once
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
namespace paint {
inline CGColorRef _Nonnull gray(double level) CF_RETURNS_RETAINED { return CGColorCreateGenericGray(level, 1.0); }
inline double alpha(CGColorRef _Nonnull color) { return CGColorGetAlpha(color); }
inline long length(CFStringRef _Nonnull text) { return CFStringGetLength(text); }
}
`);
    writeFileSync(resolve(bridged, "z.json"), JSON.stringify({ target: {
      name: "paint", entry: "main.zs", platform: "macos", minimumVersion: "15.0",
      link: { frameworks: ["Foundation", "CoreGraphics"] },
    } }));
    writeFileSync(resolve(bridged, "main.zs"), `import paint from "./paint.hpp";
import CG from "CoreGraphics/CoreGraphics.h";
import console from "std/console";
class Kept { color: CG.CGColorRef; }
function main(): i32 {
  const kept = new Kept({ color: paint.gray(0.5) });
  console.log(\`\${paint.alpha(kept.color)} \${paint.length("four")}\`);
  return 0;
}
`);
    const painted = spawnSync(driver, ["run", bridged], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
    assert.equal(painted.status, 0, painted.stderr);
    assert.match(painted.stdout, /^1 4$/m);
    // A class's own `thread` line: only `share`, and not on a main-only class.
    const blockContract = readFileSync(resolve(blockThreads, "native-objc-block-threads.h.zd"), "utf8");
    for (const [line, message] of [
      ["ZBTPlain { thread { transfer; } }", 'Objective-C class "ZBTPlain" takes only `thread { share; }`: any thread may already let go of its objects'],
      ["ZBTMainOnly { thread { share; } }", 'Objective-C class "ZBTMainOnly" belongs to the main thread, so its objects cannot be shared across threads'],
      ["ZBTMissing { thread { share; } }", 'declaration names unknown foreign type "ZBTMissing"'],
    ] as const) {
      writeFileSync(resolve(blockThreads, "native-objc-block-threads.h.zd"),
        blockContract.replace("ZBTPromised { thread { share; } }", line));
      const refused = spawnSync(driver, ["check", blockProgram("")], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(refused.status, 1, `${line}: ${refused.stderr}`);
      assert.ok(refused.stderr.includes(message), `${line}: ${refused.stderr}`);
    }
    // A block parameter the header does not declare `_Nullable` still takes
    // no `null`.
    const requiredBlock = resolve(directory, "required-block.zs");
    writeFileSync(requiredBlock, [
      `import native from "${resolve(projectRoot, "tests/fixtures/native-objc-null-block-arguments.h")}";`,
      "function main(): i32 {",
      "  const taker = native.ZBlockTaker.alloc().init();",
      "  return taker.required(null);",
      "}",
      "",
    ].join("\n"));
    const requiredBlockCheck = spawnSync(driver, ["check", requiredBlock], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(requiredBlockCheck.status, 1, requiredBlockCheck.stderr);
    assert.ok(requiredBlockCheck.stderr.includes(
      `${requiredBlock}:4:25: error: expected (value0: i32) => void, found null`,
    ), requiredBlockCheck.stderr);
    // A nullable NSString template part must be narrowed first, so nil never
    // reaches the text; Stage 0 writes `null` for nil.
    const nullableTemplate = resolve(directory, "nullable-nsstring-template.zs");
    writeFileSync(nullableTemplate, [
      'import Foundation from "Foundation/Foundation.h";',
      "function label(): Foundation.NSString | null { return null; }",
      "function main(): i32 {",
      "  const text = `value=${label()}`;",
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const nullableTemplateCheck = spawnSync(driver, ["check", nullableTemplate], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(nullableTemplateCheck.status, 1, nullableTemplateCheck.stderr);
    assert.ok(nullableTemplateCheck.stderr.includes(
      `${nullableTemplate}:4:30: error[Z0401]: template interpolation of "Foundation.NSString | null" requires a non-null value; narrow it with a != null check first`,
    ), nullableTemplateCheck.stderr);
    // `instanceof` takes only an Objective-C class on the right. A built-in
    // type, which names no symbol, reached lowering as an internal error.
    const instanceofTarget = resolve(directory, "instanceof-target.zs");
    for (const [target, column] of [["i32", 56], ["Plain", 56], ["objc.Object", 61]] as const) {
      writeFileSync(instanceofTarget, [
        'import Foundation from "Foundation/Foundation.h";',
        'import objc from "std/objc";',
        "struct Plain { x: i32; }",
        "function main(): i32 {",
        `  return Foundation.NSObject.alloc().init() instanceof ${target} ? 1 : 0;`,
        "}",
        "",
      ].join("\n"));
      const targetCheck = spawnSync(driver, ["check", instanceofTarget], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(targetCheck.status, 1, `${target}: ${targetCheck.stderr}`);
      assert.ok(targetCheck.stderr.includes(
        `${instanceofTarget}:5:${column}: error: instanceof expects an imported Objective-C class or a Z class that extends one on the right`,
      ), `${target}: ${targetCheck.stderr}`);
    }
    // Z Notes builds natively, and its headless smokes match Stage 0.
    const notes = resolve(projectRoot, "examples/applications/z-notes");
    const notesBuild = spawnSync(driver, ["build", resolve(notes, "main.zs"), resolve(directory, "z-notes")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(notesBuild.status, 0, notesBuild.stderr);
    for (const [smoke, expected, database] of [
      ["smoke.zs", /^z-notes sqlite=[0-9.]+, notes=1, database=true\n$/, ""],
      ["persistence-smoke.zs", /^persisted note 3, before=2, after=3\n$/, ".z-cache/z-notes-smoke.sqlite3"],
      ["background-load-smoke.zs", /^background notes=2\n$/, ".z-cache/z-notes-background-smoke.sqlite3"],
    ] as const) {
      if (database) rmSync(resolve(projectRoot, database), { force: true });
      const smokeRun = spawnSync(driver, ["run", resolve(notes, smoke)], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      if (database) rmSync(resolve(projectRoot, database), { force: true });
      assert.equal(smokeRun.status, 0, `${smoke}: ${smokeRun.stderr}`);
      assert.match(smokeRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected, smoke);
    }
    // objc.action checks the literal against declared actions at compile time.
    const actionTypo = resolve(directory, "action-typo.zs");
    for (const [argument, message] of [
      ['"cpoy:"', 'no imported class or protocol declares action "cpoy:"; did you mean "copy:"?'],
      ['"copy:to:"', 'objc.action expects a one-argument action selector such as "copy:", found "copy:to:"'],
      ["title", 'objc.action expects one string literal naming an action selector, such as "copy:"'],
    ]) {
      writeFileSync(actionTypo, [
        'import AppKit from "AppKit/AppKit.h";',
        'import objc from "std/objc";',
        "function main(): i32 {",
        '  const title = "copy:";',
        `  const item = AppKit.NSMenuItem.alloc().initWithTitle("Copy", action: objc.action(${argument}), keyEquivalent: "c");`,
        "  return 0;",
        "}",
        "",
      ].join("\n"));
      const actionCheck = spawnSync(driver, ["check", actionTypo], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(actionCheck.status, 1, actionCheck.stderr);
      assert.ok(actionCheck.stderr.includes(`error[Z0814]: ${message}`), actionCheck.stderr);
    }
    // objc.connect validate: answers validateMenuItem:, so only a menu item.
    const validateButton = resolve(directory, "validate-button.zs");
    writeFileSync(validateButton, [
      'import AppKit from "AppKit/AppKit.h";',
      'import objc from "std/objc";',
      "function main(): i32 {",
      "  const button = AppKit.NSButton.alloc().init();",
      "  const connection = objc.connect(button, move (): void => {}, validate: move (in item) => true);",
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const validateButtonCheck = spawnSync(driver, ["check", validateButton], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(validateButtonCheck.status, 1, validateButtonCheck.stderr);
    assert.ok(validateButtonCheck.stderr.includes(
      "requires an NSMenuItem control, found AppKit.NSButton",
    ), validateButtonCheck.stderr);
    // A selector comparison is a boolean, so expect() takes it inline.
    const selectorExpect = spawnSync(driver, ["test", resolve(projectRoot, "tests/fixtures/native-objc-selector-expect.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(selectorExpect.status, 0, selectorExpect.stderr);
    assert.ok(selectorExpect.stdout.includes("test result: ok. 1 passed; 0 failed"), selectorExpect.stdout);
    // objc.Adapter<P> only carries a protocol object to native code: its
    // protocol methods are a compile error, not emitted C clang rejects.
    const adapterCall = resolve(directory, "adapter-call.zs");
    writeFileSync(adapterCall, [
      'import AppKit from "AppKit/AppKit.h";',
      'import objc from "std/objc";',
      'import { thread } from "std/thread";',
      "@thread(main)",
      "class Counter implements AppKit.NSMenuDelegate {",
      "  opened: i32;",
      '  function needsUpdate(inout this, in menu: AppKit.NSMenu): void as "menuNeedsUpdate:" {',
      "    this.opened = this.opened + 1;",
      "  }",
      "}",
      "@thread(main)",
      "function main(): i32 {",
      '  const menu = AppKit.NSMenu.alloc().initWithTitle("");',
      "  const counter = new Counter({ opened: 0 });",
      "  const delegate = objc.adapt<AppKit.NSMenuDelegate>(counter);",
      "  delegate.menuNeedsUpdate(menu);",
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const adapterCallCheck = spawnSync(driver, ["check", adapterCall], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(adapterCallCheck.status, 1, adapterCallCheck.stderr);
    assert.ok(adapterCallCheck.stderr.includes(
      "type objc.Adapter<AppKit.NSMenuDelegate> has no method menuNeedsUpdate",
    ), adapterCallCheck.stderr);
    // A class bound takes that class and its subclasses, and gives the body
    // that class's members and conversions, no more.
    const classBound = resolve(directory, "class-bound.zs");
    for (const [members, message] of [
      ["@thread(main)\nfunction name<F: AppKit.NSTextField>(in field: F): boolean { return field.hidden; }\n"
        + "@thread(main)\nfunction use(in view: AppKit.NSView): boolean { return name(view); }",
        'AppKit.NSView does not satisfy AppKit.NSTextField for F in "name"'],
      ["@thread(main)\nclass Row<F: AppKit.NSTextField> { constructor() {} }\n"
        + "@thread(main)\nfunction use(in row: Row<AppKit.NSView>): i32 { return 0; }",
        'AppKit.NSView does not satisfy AppKit.NSTextField for F in "Row"'],
      ["@thread(main)\nfunction use<V: AppKit.NSView>(in view: V): void { view.selectText(null); }",
        "type AppKit.NSView has no method selectText"],
      ["@thread(main)\nfunction use<V: AppKit.NSView>(in view: V): boolean { return view.editable; }",
        "type AppKit.NSView has no field editable"],
      ["@thread(main)\nfunction use<V: AppKit.NSView>(view: V): AppKit.NSTextField { return view; }",
        "expected AppKit.NSTextField, found V"],
      ["@thread(main)\nfunction use<V: AppKit.NSView>(view: AppKit.NSView): V { return view; }",
        "expected V, found AppKit.NSView"],
      // The class's own stored field, unlike a property it inherits.
      ["@thread(main)\nclass Late extends AppKit.NSView {\n  private count: i32;\n"
        + "  constructor(frame: AppKit.NSRect) { super.initWithFrame(frame); this.count = 0; }\n"
        + "  function reset(in other: Late): void { other.count = 0; }\n}",
        'cannot mutate storage through immutable binding "other"'],
      // A class that extends its type parameter: the bound says what every
      // superclass has, and each instance is a class of its own.
      ["@thread(main)\nclass T<Base> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}",
        "error[Z0814]: `extends Base` needs an Objective-C class as the bound of Base"],
      ["@thread(main)\nclass T<Base: AppKit.NSControl> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}"
        + "\n@thread(main)\nfunction use(): void { const t = new T<AppKit.NSView>(); }",
        'AppKit.NSView does not satisfy AppKit.NSControl for Base in "T"'],
      ["@thread(main)\nclass T<Base: AppKit.NSView> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n  function go(): void { this.setStringValue(\"a\"); }\n}",
        "type T<Base> has no method setStringValue"],
      ["@thread(main)\nclass T<Base: AppKit.NSView> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n  override function hide(value: boolean): void as \"setHiddn:\" {}\n}",
        'error[Z0814]: no inherited Objective-C instance selector "setHiddn:"'],
      ["@thread(main)\nclass T<Base: AppKit.NSView> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}"
        + "\n@thread(main)\nfunction use(): void { const t: T<AppKit.NSView> = new T<AppKit.NSButton>(); }",
        "expected T<AppKit.NSView>, found T<AppKit.NSButton>"],
      ["@thread(main)\nclass T<Base: AppKit.NSView> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}"
        + "\n@thread(main)\nclass Card extends AppKit.NSView { constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); } }\n@thread(main)\nfunction use(): void { const t = new T<Card>(); }",
        "ordinary Z inheritance is not supported"],
      ["@thread(main)\nclass T<Base: AppKit.NSView> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}"
        + "\n@thread(main)\nfunction use(in view: AppKit.NSView): boolean { return view instanceof T; }",
        "instanceof needs the type arguments of T, as in T<...>"],
      ["@thread(main)\nclass T<Base: AppKit.NSControl> extends Base {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}"
        + "\n@thread(main)\nfunction use(in view: AppKit.NSView): boolean { return view instanceof T<AppKit.NSBox>; }",
        'AppKit.NSBox does not satisfy AppKit.NSControl for Base in "T"'],
      // Z traits on such a class: Objective-C protocols still wait, and a
      // trait that isn't bound to the main thread can't hold its objects.
      ["@thread(main)\nclass T extends AppKit.NSView implements AppKit.NSWindowDelegate {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}",
        "a native subclass can implement Z traits; Objective-C protocol conformance is not supported in the first tier"],
      ["@thread(main)\nclass T extends AppKit.NSView implements Nope {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n}",
        "error: unknown type Nope"],
      ["trait Named { function name(): i32; }\n@thread(main)\nclass T extends AppKit.NSView implements Named {\n  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 1, 1)); }\n  function name(): i32 { return 1; }\n}"
        + "\n@thread(main)\nfunction use(): void { const n: Named = new T(); }",
        "T is bound to thread.main, so it can become a Named value only if Named is marked `@thread(main)`"],
    ] as const) {
      writeFileSync(classBound, 'import AppKit from "AppKit/AppKit.h";\nimport { thread } from "std/thread";\n'
        + `${members}\nfunction main(): i32 { return 0; }\n`);
      const refused = spawnSync(driver, ["check", classBound], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(refused.status, 1, members);
      assert.ok(refused.stderr.includes(message), refused.stderr);
    }
    // objc.bind has Stage 0's Z0810 rules and words. Native reports an
    // object-literal entry at its value: the parser keeps no key position yet.
    const bindHeader = resolve(projectRoot, "tests/fixtures/native-objc-bind.h");
    const bindProgram = (statement: string) => [
      `import native from "${bindHeader}";`,
      'import objc from "std/objc";',
      "class Counter implements native.ZBindSource, native.ZBindDelegate {",
      "  rows: i32;",
      '  function count(): i32 as "count" { return this.rows; }',
      '  function changed(value: i32): void as "changed:" {}',
      "}",
      "class Plain { rows: i32; }",
      "function main(): i32 {",
      "  const owner = native.ZBindOwner.alloc().init();",
      "  const counter = new Counter({ rows: 3 });",
      "  const plain = new Plain({ rows: 1 });",
      `  ${statement}`,
      "  return 0;",
      "}",
      "",
    ].join("\n");
    const bindErrors: [string, RegExp][] = [
      ["const binding = objc.bind(owner);",
        /:13:28: error\[Z0810\]: objc\.bind expects an Objective-C object and a protocol-binding object literal/],
      ["const binding = objc.bind(owner, { source: counter, source: counter });",
        /:13:\d+: error\[Z0810\]: duplicate Objective-C protocol binding "source"/],
      ["const binding = objc.bind(owner, { missing: counter });",
        /:13:\d+: error\[Z0810\]: Objective-C ZBindOwner property "missing" is not a writable protocol property/],
      ["const binding = objc.bind(owner, { source: new Counter({ rows: 1 }) });",
        /:13:46: error\[Z0810\]: objc\.bind protocol owners must be stored Z class bindings/],
      ["const binding = objc.bind(owner, { source: plain });",
        /:13:46: error\[Z0810\]: "source" requires a Z class implementing ZBindSource/],
      ["const binding = objc.bind(owner, {});",
        /:13:36: error\[Z0810\]: objc\.bind requires at least one protocol property/],
      ["const binding = objc.bind(counter, { source: counter });",
        /:13:29: error\[Z0810\]: objc\.bind requires a non-null Objective-C instance/],
    ];
    const bindReject = resolve(directory, "bind-reject.zs");
    for (const [statement, message] of bindErrors) {
      writeFileSync(bindReject, bindProgram(statement));
      const result = spawnSync(driver, ["check", bindReject], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(result.status, 1, `${statement}: ${result.stderr}`);
      assert.match(result.stderr, message, statement);
    }
    // A class implementing some Objective-C protocols names the missing one.
    writeFileSync(bindReject, [
      `import native from "${bindHeader}";`,
      'import objc from "std/objc";',
      "class Half implements native.ZBindDelegate {",
      '  function changed(value: i32): void as "changed:" {}',
      "}",
      "function main(): i32 {",
      "  const owner = native.ZBindOwner.alloc().init();",
      "  const half = new Half({});",
      "  const binding = objc.bind(owner, { source: half });",
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const halfBind = spawnSync(driver, ["check", bindReject], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(halfBind.status, 1, halfBind.stderr);
    assert.match(halfBind.stderr, /:9:46: error\[Z0810\]: Half does not implement Objective-C protocol ZBindSource/);
    // An assign (unsafe_unretained) protocol property would dangle.
    writeFileSync(bindReject, [
      `import native from "${resolve(projectRoot, "tests/fixtures/objc-unsafe-binding.h")}";`,
      'import objc from "std/objc";',
      "class Controller implements native.ZUnsafeBindingDelegate {}",
      "function main(): i32 {",
      "  const owner = native.ZUnsafeBindingOwner.alloc().init();",
      "  const controller = new Controller({});",
      "  const binding = objc.bind(owner, { delegate: controller });",
      "  return 0;",
      "}",
      "",
    ].join("\n"));
    const unsafeBind = spawnSync(driver, ["check", bindReject], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(unsafeBind.status, 1, unsafeBind.stderr);
    assert.match(unsafeBind.stderr,
      /:7:\d+: error\[Z0810\]: objc\.bind currently requires a zeroing weak protocol property; ZUnsafeBindingOwner\.delegate is unsafeUnretained/);
    // An `as` selector no implemented protocol, nor one it extends, declares
    // would never be called; one the parent protocol declares is accepted.
    const strayHeader = resolve(projectRoot, "tests/fixtures/native-objc-inherited-protocol.h");
    for (const [selector, status] of [["notAProtocolSelector:", 1], ["measure:", 0]] as const) {
      writeFileSync(bindReject, [
        `import native from "${strayHeader}";`,
        "class Stray implements native.ZInheritedChild {",
        '  function scaled(value: i32): i32 as "scaled:" { return value; }',
        `  function extra(in note: native.ZInheritedNote): i32 as "${selector}" { return 0; }`,
        "}",
        "function main(): i32 { return 0; }",
        "",
      ].join("\n"));
      const stray = spawnSync(driver, ["check", bindReject], {
        encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
      });
      assert.equal(stray.status, status, stray.stderr);
      if (status === 1) assert.match(stray.stderr,
        /:4:3: error\[Z0810\]: selector "notAProtocolSelector:" is not declared by an implemented Objective-C protocol/);
    }
    // A completion handler projected as an awaited value: an Objective-C
    // object has no owner across the frames in between yet.
    const completionCheck = spawnSync(driver, ["check", resolve(projectRoot, "tests/fixtures/objc-object-completion.zs")], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(completionCheck.status, 1, completionCheck.stderr);
    assert.match(completionCheck.stderr,
      /objc-object-completion\.zs:4:\d+: error\[Z1000\]: an awaited completion that gives an Objective-C object \("native\.NSString"\) is not executable in the native compiler yet/);
  }
  // `yield`: Stage 0 keeps a collection's and rejects an iterator's.
  const generatorProgram = (declarations: string) => `
    import { Generator, Iterator } from "std/iteration";
    struct Countdown implements Iterator<i32> {
      current: i32;
      function next(inout this): Option<i32> {
        if (this.current == 0) { return Option.none; }
        this.current = this.current - 1;
        return Option.some(this.current);
      }
    }
    function numbers(count: i32): Generator<i32> {
      let index = 0;
      while (index < count) { yield index; index = index + 1; }
    }
    ${declarations}
    function main(): i32 { return 0; }
  `;
  const customLoopYield = /error\[Z1000\]: yield inside custom Iterator for\.\.\.of is deferred beyond the persistent collection-loop tier/;
  const generatorRejects: [string, RegExp][] = [
    ["function names(in prefix: String, count: i32): Generator<String> { let index = 0; while (index < count) { yield `${prefix}${index}`; index = index + 1; } }",
      /error\[Z0206\]: a cold generator cannot retain borrowed parameter storage/],
    ["function counted(inout total: i32, count: i32): Generator<i32> { let index = 0; while (index < count) { yield index; index = index + 1; } }",
      /error\[Z0206\]: a cold generator cannot retain borrowed parameter storage/],
    ["function doubled(count: i32): Generator<i32> { const stream = numbers(count); for (const number of stream) { yield number * 2; } }",
      customLoopYield],
    ["function doubled(): Generator<i32> { let countdown = Countdown({ current: 3 }); for (const value of inout countdown) { yield value * 2; } }",
      customLoopYield],
    // The `yield` may sit in a match arm of the loop's body.
    ["function found(): Generator<i32> { let countdown = Countdown({ current: 3 }); for (const value of inout countdown) { match (Option<i32>.some(value)) { some(kept) => yield kept; none => {} } } }",
      customLoopYield],
    // A `yield` resumes at a statement, not inside a match that gives a value.
    ["function picked(count: i32): Generator<i32> { const step = Option<i32>.some(count); const chosen = match (step) { some(value) => { yield value; select value + 1; } none => 0; }; yield chosen; }",
      /error\[Z1000\]: yield inside a value-producing match expression is deferred beyond the persistent match-statement tier/],
  ];
  const generatorReject = resolve(directory, "generator-reject.zs");
  for (const [declarations, message] of generatorRejects) {
    writeFileSync(generatorReject, generatorProgram(declarations));
    const result = spawnSync(driver, ["check", generatorReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${declarations}: ${result.stderr}`);
    assert.match(result.stderr, message, declarations);
    assert.match(result.stderr, /generator-reject\.zs:\d+:\d+:/, declarations);
    assert.doesNotMatch(result.stderr, /internal compiler error/, declarations);
  }
  // A local may not repeat a parameter or a local still in view, and one
  // function's parameters have distinct names (both as in Stage 0). A
  // closure starts its own names; a match payload may reuse a local's.
  const duplicateProgram = (declarations: string, body: string) => `
    struct Pair { left: i32; right: i32; }
    ${declarations}
    function run(items: Array<i32>, pairs: Array<Pair>, count: i32): i32 {
      ${body}
    }
    function main(): i32 { return 0; }
  `;
  const duplicateRejects: [string, string, RegExp][] = [
    ["", "const x = 1; const x = 2; return x;", /duplicate local "x"/],
    ["", "const count = 2; return count;", /duplicate local "count"/],
    ["", "const x = 1; if (x > 0) { const x = 2; return x; } return x;", /duplicate local "x"/],
    ["", "let x: i32; x = 1; let x: i32; x = 2; return x;", /duplicate local "x"/],
    ["", "const item = 7; let t = 0; for (const item of items) { t = t + item; } return t + item;", /duplicate local "item"/],
    ["", "let t = 0; for (const item of items) { for (const item of items) { t = t + item; } } return t;", /duplicate local "item"/],
    ["", "const left = 1; let t = 0; for (const { left, right } of pairs) { t = t + left + right; } return t + left;",
      /duplicate local "left"/],
    ["", "const left = 1; const { left, right } = Pair({ left: 2, right: 3 }); return left + right;", /duplicate local "left"/],
    ["", "const { left, right: left } = Pair({ left: 2, right: 3 }); return left;", /duplicate local "left"/],
    ["", "const first = 1; const values = [1, 2]; const [first, second] = values; return first + second;",
      /duplicate local "first"/],
    ["", "const found = Option<i32>.some(2); match (found) { some(inner) => { const count = inner; return count; } none => return 0; }",
      /duplicate local "count"/],
    ["", "const f = (n: i32): i32 => { const n = 2; return n; }; return f(count);", /duplicate local "n"/],
    ["function twice(value: i32, value: i32): i32 { return value; }", "return count;", /duplicate parameter "value"/],
    ["struct Box { size: i32; function add(amount: i32, amount: i32): i32 { return this.size + amount; } }", "return count;",
      /duplicate parameter "amount"/],
    ["class Cell { size: i32; constructor(amount: i32, amount: i32) { this.size = amount; } }", "return count;",
      /duplicate parameter "amount"/],
  ];
  const duplicateReject = resolve(directory, "duplicate-reject.zs");
  for (const [declarations, body, message] of duplicateRejects) {
    writeFileSync(duplicateReject, duplicateProgram(declarations, body));
    const result = spawnSync(driver, ["check", duplicateReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${declarations} ${body}: ${result.stderr}`);
    assert.match(result.stderr, message, `${declarations} ${body}`);
    assert.match(result.stderr, /duplicate-reject\.zs:\d+:\d+:/, body);
    assert.doesNotMatch(result.stderr, /internal compiler error/, body);
  }
  for (const body of [
    "let t = 0; for (const item of items) { t = t + item; } const item = t; return item;",
    "let t = 0; if (count > 0) { const x = 1; t = t + x; } if (count > 1) { const x = 2; t = t + x; } return t;",
    "const value = 1; const found = Option<i32>.some(2); match (found) { some(value) => return value; none => return value; }",
    "const value = 1; const twice = (value: i32): i32 => value * 2; return twice(value);",
    "const value = 1; const twice = (n: i32): i32 => { const value = n * 2; return value; }; return twice(value);",
  ]) {
    writeFileSync(duplicateReject, duplicateProgram("", body));
    const result = spawnSync(driver, ["check", duplicateReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 0, `${body}: ${result.stderr}`);
  }
  const viewReject = resolve(directory, "view-result-reject.zs");
  for (const [declarations, body, message] of viewRejects) {
    writeFileSync(viewReject, viewProgram(declarations, body));
    const result = spawnSync(driver, ["check", viewReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${declarations} ${body}: ${result.stderr}`);
    assert.match(result.stderr, message, `${declarations} ${body}`);
    assert.match(result.stderr, /view-result-reject\.zs:\d+:\d+:/, body);
    assert.doesNotMatch(result.stderr, /internal compiler error/, body);
  }
  // A `select` gives its value to the nearest value construct from anywhere
  // in that construct's own statements. Stage 0 rejects these or leaves an
  // outer loop instead, so the native output is recorded.
  const selectNearestRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-select-nearest.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(selectNearestRun.status, 0, selectNearestRun.stderr);
  assert.equal(selectNearestRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), [
    "released admin", "released active", "released active", "released active",
    "admin | owner of active | member | guest", "grade 3 2 1 0",
    "released pass 1", "released pass 3", "released pass 4", "weights 4",
    "released step 1", "released step 3", "released step 4", "released step 8", "sumUntil 401",
    "released cell 1", "released cell 2", "released row", "released cell 3", "released cell 4", "released row", "firstOk 4",
    "released spare", "firstOk -2",
    // Match arms.
    "released urgent", "released checking 95", "released job 95", "released checking 60", "released job 60",
    "released checking 5", "released job 5", "urgent | soon 60 | later | ready | waiting | idle", "released costing 95",
    "released job 95", "released costing 5", "released job 5", "cost 3 1 9 0 -1", "released first", "released second",
    "released untitled", "released untitled", "short | a long body | held first | held | none | nothing", "peek 100 2 7",
    "released scan 1", "released scan 3", "scan 3 20 3", "released weighing", "released weighing", "released weighing",
    "released weighing", "released weighing", "firstHeavy 30", "released turn", "released turn", "released turn",
    "released turn", "released turn", "released turn", "total 102", "twice 200 2 4", "released early 7", "released job 7",
    "released early 0", "released job 0", "early 1007", "early -5", "early 3", "early failed", "released doubling",
    "released doubling", "released doubling", "doubled 9", "doubled 1", "doubled failed", "nested 11 12 18",
    "either 1 first second",
    // Unsafe blocks.
    "released picking 5", "released picking 0", "released picking 2", "pick -1 101 19",
    "released middle", "released middle", "middle 7 0", "first 4 | large", "",
  ].join("\n"));
  // The Stage 0 parser stops at this form, so its rules are checked here,
  // through the driver, rather than through the Stage 0-hosted commands.
  const scopeValueProgram = (body: string, signature = "async function main(): i32") => `
    async function load(value: i32): i32 { return value; }
    function id(value: i32): i32 { return value; }
    enum Kind { one, two }
    enum Failure { broken }
    enum Other { odd }
    async function checked(value: i32): i32 throws Failure { return value; }
    async function odd(): i32 throws Other { return 9; }
    ${signature} {
      ${body}
      return 0;
    }
  `;
  const scopeValueRejects: [string, RegExp, string?][] = [
    ["const v = async scope { select 1; id(2); };", /nothing may follow `select` in its block: it leaves the scope/],
    ["const v = async scope { task load(1); };", /must `select` a value on every path/],
    ["const early = true; const v = async scope { task load(1); if (early) { select 1; } };",
      /must `select` a value on every path/],
    ["const early = true; const v = async scope { if (early) { select \"text\"; } select 1; };",
      /expected String, found i32/],
    ["const v: String = async scope { select 1; };", /expected String, found i32/],
    ["let round = 0; while (round < 2) { const v = async scope { if (round == 1) break; select 1; }; round = round + 1; }",
      /cannot be left with `break` or `continue`/],
    // Where the scope would run repeatedly, in a closure, or into a
    // positional pattern.
    ["const [first, second] = async scope { select Array<i32>(1, 2); };",
      /error\[Z1000\]: a value-producing async scope is not executable here in the native compiler yet/],
    ["while (async scope { select false; }) { }",
      /error\[Z1000\]: a value-producing async scope is not executable here in the native compiler yet/],
    ["const run = async (): i32 => async scope { select 1; };",
      /error\[Z1000\]: a value-producing async scope is not executable here in the native compiler yet/],
    // A `select` in a `match` arm gives the arm's value, not the scope's.
    ["const kind = Kind.two; const v = async scope { match (kind) { one => { select 1; } two => { select 2; } } };",
      /must `select` a value on every path/],
    ["const v = async scope { select 1; };", /error\[Z0703\]: async scope requires an enclosing async function/,
      "function main(): i32"],
    // A closure's body is its own function: the scope is not its target.
    ["const v = async scope { const pick = (value: i32): i32 => { select value; }; select pick(1); };",
      /scope-value-reject\.zs:\d+:\d+: error: select requires an enclosing value-producing block/],
    // An attempted scope: something in it must be able to fail, with one error type.
    ["const outcome = attempt async scope { select 1; };",
      /attempt requires a scope that can fail; nothing in this scope uses `try` or `throw`/],
    ["const outcome = attempt async scope { const a = try await checked(1); const b = try await odd(); select a + b; };",
      /cannot propagate Other from an attempted scope failing with Failure/],
    ["const outcome: Result<i32, Other> = attempt async scope { const a = try await checked(1); select a; };",
      /cannot propagate Failure from an attempted scope failing with Other/],
    ["const outcome = attempt async scope { const a = try await checked(1); if (a == 1) throw Other.odd; select a; };",
      /expected Failure, found Other/],
    // Without `attempt`, a `try` still needs a throwing function.
    ["const v = async scope { const a = try await checked(1); select a; };",
      /try requires an enclosing throwing function/],
    ["const updates = 1; const v = async scope updates { select 1; };", /duplicate local "updates"/],
    ["const v = async scope updates { select 1; }; const again = updates;", /unknown name updates/],
  ];
  const scopeValueReject = resolve(directory, "scope-value-reject.zs");
  for (const [body, message, signature] of scopeValueRejects) {
    writeFileSync(scopeValueReject, scopeValueProgram(body, signature));
    const result = spawnSync(driver, ["check", scopeValueReject], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(result.status, 1, `${body}: ${result.stderr}`);
    assert.match(result.stderr, message, body);
    assert.match(result.stderr, /scope-value-reject\.zs:\d+:\d+:/, body);
    assert.doesNotMatch(result.stderr, /internal compiler error/, body);
  }
  // Stage 0 stops at an async-frame tier limit here; native runs it.
  const importedAliasRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/self-host-imported-thread-main-alias/main.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(importedAliasRun.status, 0, importedAliasRun.stderr);
  // A worker reaches a mixed-affinity class's thread-safe members directly.
  const memberAffinityRun = spawnSync(driver, ["run", resolve(projectRoot, "examples/async/member-affinity.zs")], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(memberAffinityRun.status, 0, memberAffinityRun.stderr);
  // Native tier limits are located diagnostics, not lowering failures.
  const tierLimits: [string, RegExp][] = [
    // objc.bind checks natively; writing an Objective-C value is a separate tier.
    ["examples/interop/objc/protocol-conformance.zs",
      /33:15: error\[Z1000\]: console formatting of "objc\.Binding" is not executable in the native compiler yet/],
    ["tests/fixtures/objc-autorelease-pool-async.zs", /error\[Z1000\]: objc\.pool with an expression-bodied closure is not executable in the native compiler yet/],
    // A synchronous worker's context is C storage, which cannot hold a C++ value.
    ["examples/async/thread-native.zs", /error\[Z1000\]: ownership-bearing thread\.spawn capture "measurement" of type "native\.zcpp\.UniqueValue" is not executable in the native compiler yet/],
    // Namespaces and overloads check natively; aggregate interpolation is a separate tier.
    ["examples/interop/cpp/cpp-interop.zs", /12:121: error\[Z1000\]: template interpolation of "cpp\.zcpp\.Point" is not executable in the native compiler yet/],
  ];
  for (const [entry, message] of tierLimits) {
    const result = spawnSync(driver, ["check", resolve(projectRoot, entry)], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 1, `${entry}: ${result.stderr}`);
    assert.match(result.stderr, message, entry);
    assert.doesNotMatch(result.stderr, /internal compiler error/, entry);
  }
  // Emitted C is also valid C++20, so a C++ header import compiles the
  // program as C++ (this header is not valid C).
  const cppHeaderRun = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-cpp-header/main.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(cppHeaderRun.status, 0, cppHeaderRun.stderr);
  assert.equal(cppHeaderRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "total=42\n");
  // C++ namespaces and overloads follow Stage 0: qualified paths, unique leaf
  // aliases, selective namespace imports, and per-call overload choice.
  const cppNamespaces = resolve(projectRoot, "tests/fixtures/native-cpp-namespaces/main.zs");
  for (const [entry, expected] of [
    [cppNamespaces, "area=42 tag=40 narrow=42 wide=5\nsigned=4 unsigned=6 deep=203 local=6 span=21\n"],
    [resolve(projectRoot, "examples/interop/cpp/cpp-selective-interop.zs"), "selective cpp=42, adjusted=40\n"],
  ]) {
    const run = spawnSync(driver, ["run", entry], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(run.status, 0, `${entry}: ${run.stderr}`);
    assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected, entry);
  }
  const cppNamespaceSource = readFileSync(cppNamespaces, "utf8");
  copyFileSync(resolve(dirname(cppNamespaces), "shapes.hpp"), resolve(directory, "shapes.hpp"));
  const cppNamespaceVariant = resolve(directory, "cpp-namespace-variant.zs");
  for (const [from, to, message] of [
    ["shapes.geometry.pick(u64(5))", "shapes.geometry.pick(5)", '11:41: error[Z0803]: call to "geometry.pick" is ambiguous'],
    // One member wins an argument and loses two: neither beats the other.
    ["g.inner.depth(2)", "g.mix(1, 2, 3)", '12:51: error[Z0803]: call to "geometry.mix" is ambiguous'],
    ['g.widen(2.0)', 'g.widen("x")', '9:23: error[Z0803]: no overload of "geometry.widen" accepts (String)'],
    ["labels.Point({ id: 4 })", "shapes.Point({ id: 4 })", '7:24: error: native type "Point" is ambiguous across C++ namespaces'],
    ["labels.Point({ id: 4 })", 'labels.Point({ id: "x" })', "7:36: error: expected i32, found String"],
    ["const point: shapes.geometry.Point", "const point: shapes.labels.Point", "6:59: error: expected shapes.labels.Point, found shapes.geometry.Point"],
    ["shapes.geometry.inner.depth(1)", "shapes.geometry.missing(1)", '12:32: error: native contract for "shapes.hpp" has no checked function "geometry.missing"'],
    ["const point: shapes.geometry.Point", "const point: shapes.geometry.Missing", '6:16: error: native contract for "shapes.hpp" has no checked type "geometry.Missing"'],
    ["const point: shapes.geometry.Point", "const point: g.Missing", '6:16: error: native contract for "shapes.hpp" has no checked type "Missing"'],
    ["const point: shapes.geometry.Point", "const point: shapes.Point", '6:16: error: native type "Point" is ambiguous across C++ namespaces'],
  ]) {
    assert.ok(cppNamespaceSource.includes(from), from);
    writeFileSync(cppNamespaceVariant, cppNamespaceSource.replace(from, to));
    const rejection = spawnSync(driver, ["check", cppNamespaceVariant], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(rejection.status, 1, `${to}: ${rejection.stderr}`);
    assert.ok(rejection.stderr.includes(`${cppNamespaceVariant}:${message}`), `${to}: ${rejection.stderr}`);
  }
  // C++ value members follow Stage 0's overload choice, receiver access, and
  // messages; C++ values in union or heap storage are a later tier.
}, 600_000);

test("follows Stage 0 on C++ values through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const foreignValuesEntry = resolve(projectRoot, "examples/interop/cpp/foreign-values.zs");
  const foreignValuesSource = readFileSync(foreignValuesEntry, "utf8")
    .replace("../../../tests/fixtures/foreign-values.hpp", resolve(projectRoot, "tests/fixtures/foreign-values.hpp"));
  const foreignValuesVariant = resolve(directory, "foreign-values-variant.zs");
  for (const [from, to, expected] of [
    ["copied.value.value()", "copied.value.plus(0)", "answer=42, copies=2, drops=3, live=0\n"],
    ["copied.value.value()", "copied.value.plus(2.5) > 1.0 ? 1 : 0", "answer=1, copies=2, drops=3, live=0\n"],
    ["copied.value.value()", 'copied.value.plus("no")', '13:23: error[Z0803]: no overload of "zcpp.ManagedValue.plus" accepts (String)'],
    ["let copied = owner;", "const copied = owner;", '12:10: error: mutable native method "add" requires addressable let storage'],
    ["struct NativeOwner {", "class NativeOwner {", '10:9: error[Z1000]: C++ value "zcpp::ManagedValue" stored in a class, Option, Result, enum payload, or collection is not executable in the native compiler yet'],
  ]) {
    assert.ok(foreignValuesSource.includes(from), from);
    let variantSource = foreignValuesSource.replace(from, to);
    if (to.startsWith("class ")) variantSource = variantSource.replace("NativeOwner({", "new NativeOwner({");
    writeFileSync(foreignValuesVariant, variantSource);
    const run = spawnSync(driver, ["run", foreignValuesVariant], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    if (expected.endsWith("\n")) {
      assert.equal(run.status, 0, `${to}: ${run.stderr}`);
      assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected, to);
    } else {
      assert.notEqual(run.status, 0, `${to}: ${run.stdout}`);
      assert.ok(run.stderr.includes(`${foreignValuesVariant}:${expected}`), `${to}: ${run.stderr}`);
    }
  }
  // A conditional move of Z-cleanup + move-only C++ storage clears the Z
  // liveness flag and C++-moves the value (Stage 0 cannot compile this one).
  const mixedMove = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/native-cpp-move-mixed.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(mixedMove.status, 0, mixedMove.stderr);
  assert.equal(mixedMove.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "taken=53 kept=1 moves=1 live=0\n");
  // Arrays construct, relocate, and destroy C++ elements in place. Move counts
  // depend on the growth policy (Stage 0 starts at 4, native at 8), so the
  // count is matched as Stage 0's own test does. Stage 0's clear() leaks
  // copyable C++ elements, so the copyable fixture is native-only.
  for (const [entry, expected] of [
    ["examples/interop/cpp/cpp-move-only-array.zs", /^array answer=42, moves=[1-9][0-9]*, live=0\n$/],
    // C++-payload enums elide a staged replacement move Stage 0 performs.
    ["examples/interop/cpp/cpp-move-only-enum.zs", /^enum answer=42, moves=[1-9][0-9]*, live=0\n$/],
    ["tests/fixtures/native-cpp-array-values.zs", /^len=1 copies=3 drops=5 live=1\n$/],
    ["tests/fixtures/native-cpp-throws.zs", /^2 is fine\n2 is even\n3 is too much\n3 is odd\n$/],
    ["tests/fixtures/native-cpp-argument-order.zs", /^1\n2\n3\n4\n5\n6\n7\nlive=0 0\n$/],
    // C++ runs the overload Z chose, for each kind of call and integer width.
    ["tests/fixtures/native-cpp-exact-integers/main.zs", /^1 2\n3 4\n5 6\n7 8\n9 11\n20 21\n22 23\n24 25\n30 31\n$/],
    // `std::int8_t` and the rest are the C names, in members and functions.
    ["tests/fixtures/native-cpp-std-integers/main.zs", /^42 40 2 84\n$/],
    // C++ moves, C++-payload enums and trait checks only in class bodies.
    ["tests/fixtures/native-cpp-class-body-passes.zs", /^made 40 41 true false\ndeinit 50 51 false\nlive=0\n$/],
  ] as const) {
    const run = spawnSync(driver, ["run", resolve(projectRoot, entry)], {
      encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(run.status, 0, `${entry}: ${run.stderr}`);
    assert.match(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), expected, entry);
  }
  // Move-only native storage follows Stage 0's ownership rules (Z0240).
  const moveOnlyProbe = resolve(directory, "move-only-probe.zs");
  for (const [body, message] of [
    ["function main(): i32 {\n  const first = native.zcpp.UniqueValue(42);\n  const second = first;\n  return first.value();\n}\n", '5:10: error[Z0201]: use of moved value "first"'],
    ["class Session {\n  value: native.zcpp.UniqueValue;\n}\nfunction main(): i32 { return 0; }\n", "3:10: error[Z0240]: ARC class fields cannot store move-only native values in the first C++ ownership tier"],
    ["function main(): i32 {\n  let value: native.zcpp.UniqueValue;\n  return 0;\n}\n", "3:14: error[Z0240]: move-only native values must be initialized when their storage is declared"],
    ["function fill(out value: native.zcpp.UniqueValue): void {\n}\nfunction main(): i32 { return 0; }\n", '2:19: error[Z0240]: out parameter "value" cannot use move-only native storage in the first C++ ownership tier'],
  ]) {
    writeFileSync(moveOnlyProbe, `import native from ${JSON.stringify(resolve(projectRoot, "tests/fixtures/move-only.hpp"))};\n${body}`);
    const checked = spawnSync(driver, ["check", moveOnlyProbe], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(checked.status, 1, `${body}: ${checked.stderr}`);
    assert.ok(checked.stderr.includes(`${moveOnlyProbe}:${message}`), `${body}: ${checked.stderr}`);
  }
  // C++ value-type `.zd` facts (`copy;`, bare `deinit;`, `thread { }`) parse
  // with Stage 0's validation, code, and locations.
  copyFileSync(resolve(projectRoot, "tests/fixtures/move-only.hpp"), resolve(directory, "move-only.hpp"));
  const valueContractEntry = resolve(directory, "value-contract.zs");
  writeFileSync(valueContractEntry, 'import native from "move-only.hpp";\nfunction main(): i32 {\n  return 0;\n}\n');
  const valueContractPath = resolve(directory, "move-only.hpp.zd");
  for (const [facts, message] of [
    ["move;\n    deinit;\n    thread {\n      transfer;\n      deinit;\n    }", ""],
    ["copy;\n    copy;\n    deinit;", '4:5: error[Z0801]: foreign type "zcpp.UniqueValue" cannot declare copy more than once'],
    ["move;\n    deinit;\n  }\n  export type zcpp.UniqueValue {\n    move;\n    deinit;", '6:15: error[Z0801]: foreign type "zcpp.UniqueValue" is declared more than once'],
    ["move;", '2:10: error[Z0801]: foreign value type "zcpp.UniqueValue" must declare deterministic deinit'],
    ["deinit;", '2:10: error[Z0801]: foreign value type "zcpp.UniqueValue" must declare copy or move'],
    ["move;\n    deinit;\n    flip;", '5:5: error[Z0801]: expected "copy", "move", "deinit", "share", "claim", "thread", "project", "discriminant", "size", or "zero" in foreign type contract, found "flip"'],
    ["move;\n    deinit;\n    thread {\n      transfer;\n      share;\n    }", '7:7: error[Z0801]: foreign type "zcpp.UniqueValue" thread contract cannot declare both transfer and share; share already implies transfer'],
    ["move;\n    deinit;\n    thread {\n      deinit;\n    }", '5:5: error[Z0801]: foreign type "zcpp.UniqueValue" thread contract requires transfer or share'],
  ]) {
    writeFileSync(valueContractPath, `declare module "move-only.hpp" {\n  export type zcpp.UniqueValue {\n    ${facts}\n  }\n}\n`);
    const checked = spawnSync(driver, ["check", valueContractEntry], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    if (message.length === 0) {
      assert.equal(checked.status, 0, `${facts}: ${checked.stderr}`);
    } else {
      assert.equal(checked.status, 1, `${facts}: ${checked.stderr}`);
      assert.ok(checked.stderr.includes(`${valueContractPath}:${message}`), `${facts}: ${checked.stderr}`);
    }
  }
  for (const entry of [
    "compiler/driver/main.zs",
    "tests/fixtures/borrowed-aggregate-temporaries.zs",
    "tests/fixtures/native-ownership-lifetimes.zs",
    "tests/fixtures/self-host-channel-sync.zs",
    "tests/fixtures/async-linear-scope-join.zs",
    "examples/language/basics/closures.zs",
    "examples/language/basics/mutable-methods.zs",
    "examples/language/control-flow/result.zs",
  ]) {
    const emitted = spawnSync(driver, ["emit", resolve(projectRoot, entry)], {
      encoding: "utf8", maxBuffer: 64 * 1024 * 1024, timeout: 120_000, killSignal: "SIGKILL",
    });
    assert.equal(emitted.status, 0, `${entry}: ${emitted.stderr}`);
    for (const language of [["-x", "c", "-std=c11"], ["-x", "c++", "-std=c++20", "-Wc99-designator"]]) {
      const checked = spawnSync("clang", [
        ...language, "-Wall", "-Wextra", "-Werror", "-fsyntax-only",
        "-I", dirname(resolve(projectRoot, entry)), "-",
      ], { input: emitted.stdout, encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
      assert.equal(checked.status, 0, `${entry} as ${language[1]}: ${checked.stderr}`);
    }
  }

  const internalProject = resolve(directory, "internal-project");
  const internalFramework = resolve(internalProject, "framework");
  const internalApplication = resolve(internalProject, "application");
  mkdirSync(internalProject);
  mkdirSync(internalFramework);
  mkdirSync(resolve(internalFramework, "src"));
  mkdirSync(internalApplication);
  writeFileSync(resolve(internalFramework, "src/internals.zs"), [
    "internal const PACKAGE_BONUS: i32 = 0;",
    "internal struct PackageValue { value: i32; }",
    "internal function packageAnswer(): PackageValue {",
    "  return PackageValue({ value: 42 });",
    "}",
    "export struct PublicCounter {",
    "  function publicValue(): i32 { return 42; }",
    "  internal function secret(): i32 { return 1; }",
    "}",
    "",
  ].join("\n"));
  writeFileSync(resolve(internalFramework, "src/api.zs"), [
    'import internals from "./internals.zs";',
    "export function answer(): i32 {",
    "  const packaged = internals.packageAnswer();",
    "  return packaged.value + internals.PACKAGE_BONUS;",
    "}",
    "",
  ].join("\n"));
  writeFileSync(resolve(internalFramework, "z.json"), JSON.stringify({
    package: { name: "framework", version: "0.1.0" },
    library: {
      entry: "src/api.zs",
      exports: { "./internals": "src/internals.zs" },
    },
  }));
  writeFileSync(resolve(internalApplication, "main.zs"), [
    'import { answer } from "framework";',
    "function main(): i32 { return answer() - 42; }",
    "",
  ].join("\n"));
  writeFileSync(resolve(internalApplication, "z.json"), JSON.stringify({
    dependencies: { framework: { path: "../framework" } },
    target: { name: "internal-application", entry: "main.zs" },
  }));
  const internalRun = spawnSync(
    driver,
    ["run", internalApplication],
    { encoding: "utf8" },
  );
  assert.equal(internalRun.status, 0, internalRun.stderr);
  const internalMetadata = spawnSync(
    driver,
    ["metadata", internalApplication],
    { encoding: "utf8" },
  );
  assert.equal(internalMetadata.status, 0, internalMetadata.stderr);
  assert.match(internalMetadata.stdout, /publicValue/);
  assert.doesNotMatch(
    internalMetadata.stdout,
    /packageAnswer|PACKAGE_BONUS|PackageValue|secret/,
  );
  writeFileSync(resolve(internalApplication, "main.zs"), [
    'import { packageAnswer } from "framework/internals";',
    "function main(): i32 { return packageAnswer(); }",
    "",
  ].join("\n"));
  const externalInternalCheck = spawnSync(
    driver,
    ["check", internalApplication],
    { encoding: "utf8" },
  );
  assert.equal(externalInternalCheck.status, 1);
  assert.match(
    externalInternalCheck.stderr,
    /packageAnswer.*internal to its package/,
  );
  // Through a namespace, a call or a read says the same at the member.
  for (const [line, column, name] of [
    ["function main(): i32 { return internals.packageAnswer().value; }", 41, "packageAnswer"],
    ["function main(): i32 { return internals.PACKAGE_BONUS; }", 41, "PACKAGE_BONUS"],
  ] as const) {
    writeFileSync(resolve(internalApplication, "main.zs"), `import internals from "framework/internals";\n${line}\n`);
    const namespacedInternalCheck = spawnSync(driver, ["check", internalApplication], { encoding: "utf8" });
    assert.equal(namespacedInternalCheck.status, 1, namespacedInternalCheck.stderr);
    assert.ok(namespacedInternalCheck.stderr.includes(
      `main.zs:2:${column}: error: declaration ${name} is internal to its package`,
    ), namespacedInternalCheck.stderr);
  }
}, 300_000);

test("validates generated dispatch and foreign declaration streams through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const generatedProject = resolve(directory, "generated-project");
  const generatedFramework = resolve(generatedProject, "framework");
  const generatedApplication = resolve(generatedProject, "application");
  const generatedOutput = resolve(generatedProject, "generated");
  mkdirSync(generatedProject);
  mkdirSync(generatedFramework);
  mkdirSync(generatedApplication);
  mkdirSync(generatedOutput);
  writeFileSync(resolve(generatedFramework, "framework.zs"), [
    "export struct Builder {",
    "  result: i32;",
    "  function register(inout this, name: String, value: i32): void {}",
    "  internal function install(inout this, name: String, value: i32): void {",
    "    this.result = value;",
    "  }",
    "}",
    "",
  ].join("\n"));
  writeFileSync(resolve(generatedFramework, "z.json"), JSON.stringify({
    package: { name: "framework", version: "0.1.0" },
    library: { entry: "framework.zs" },
  }));
  writeFileSync(resolve(generatedOutput, "adapters.zs"), [
    "export function adapt(value: i32): i32 { return value + 1; }",
    "",
  ].join("\n"));
  const generatedSource = [
    'import { Builder } from "framework";',
    "function answer(): i32 { return 41; }",
    "function main(): i32 {",
    "  let builder = Builder({ result: 0 });",
    '  builder.register("answer", answer());',
    "  return builder.result - 42;",
    "}",
    "",
  ].join("\n");
  const generatedEntry = resolve(generatedApplication, "main.zs");
  writeFileSync(generatedEntry, generatedSource);
  writeFileSync(resolve(generatedApplication, "z.json"), JSON.stringify({
    dependencies: { framework: { path: "../framework" } },
    target: { name: "generated-application", entry: "main.zs" },
  }));
  const generatedCallOverlay = resolve(generatedOutput, "services.zbuild.json");
  const generatedCallOverlayValue = {
    schemaVersion: 1,
    modules: {
      "framework/generated/services": {
        source: "adapters.zs",
        package: "framework",
      },
    },
    callAdapters: [{
      source: "../application/main.zs",
      sourceHash: createHash("sha256").update(generatedSource).digest("hex"),
      offset: generatedSource.indexOf("(\"answer\""),
      target: "Builder.register",
      replacement: "Builder.install",
      argument: 1,
      adapter: {
        module: "framework/generated/services",
        export: "adapt",
      },
    }],
  };
  writeFileSync(generatedCallOverlay, JSON.stringify(generatedCallOverlayValue));
  const generatedRun = spawnSync(
    driver,
    ["run", generatedApplication, "--generated", generatedCallOverlay],
    { encoding: "utf8" },
  );
  assert.equal(generatedRun.status, 0, generatedRun.stderr);
  // Zapp relies on the final build validating generated dispatch instead of
  // paying for a separate graph-wide check. Exercise this after a cache hit.
  const generatedBuild = () => spawnSync(driver,
    ["build", generatedApplication, "--generated", generatedCallOverlay],
    { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  const firstGeneratedBuild = generatedBuild();
  assert.equal(firstGeneratedBuild.status, 0, firstGeneratedBuild.stderr);
  const reusedGeneratedBuild = generatedBuild();
  assert.equal(reusedGeneratedBuild.status, 0, reusedGeneratedBuild.stderr);
  assert.match(reusedGeneratedBuild.stdout, /cache hit/);
  writeFileSync(resolve(generatedOutput, "adapters.zs"),
    "export function adapt(value: i32): i32 { return true; }\n");
  const invalidGeneratedBuild = generatedBuild();
  assert.equal(invalidGeneratedBuild.status, 1);
  assert.match(invalidGeneratedBuild.stderr, /boolean/);
  assert.doesNotMatch(invalidGeneratedBuild.stdout, /cache hit/);
  writeFileSync(resolve(generatedOutput, "adapters.zs"),
    "export function adapt(value: i32): i32 { return value + 1; }\n");
  writeFileSync(generatedCallOverlay, JSON.stringify({
    ...generatedCallOverlayValue,
    modules: {
      "framework/generated/services": {
        source: "adapters.zs",
      },
    },
  }));
  const unownedGeneratedCheck = spawnSync(
    driver,
    ["check", generatedApplication, "--generated", generatedCallOverlay],
    { encoding: "utf8" },
  );
  assert.equal(unownedGeneratedCheck.status, 1);
  assert.match(
    unownedGeneratedCheck.stderr,
    /method "install" is internal to its package/,
  );
  writeFileSync(generatedCallOverlay, JSON.stringify({
    ...generatedCallOverlayValue,
    callAdapters: [{
      ...generatedCallOverlayValue.callAdapters[0],
      sourceHash: "0".repeat(64),
    }],
  }));
  const staleGeneratedCheck = spawnSync(
    driver,
    ["check", generatedApplication, "--generated", generatedCallOverlay],
    { encoding: "utf8" },
  );
  assert.equal(staleGeneratedCheck.status, 1);
  assert.match(staleGeneratedCheck.stderr, /source hash is stale/);
  const staleGeneratedBuild = generatedBuild();
  assert.equal(staleGeneratedBuild.status, 1);
  assert.match(staleGeneratedBuild.stderr, /source hash is stale/);
  assert.doesNotMatch(staleGeneratedBuild.stdout, /cache hit/);

  const foreignAdapterSource = resolve(directory, "foreign-adapter-input.zs");
  const foreignAdapterHeader = resolve(
    projectRoot,
    "tests/fixtures/foreign-functions-only.h",
  );
  const foreignAdapterStream = resolve(directory, "foreign-adapter.zfdcl");
  writeFileSync(
    foreignAdapterSource,
    `import native from ${JSON.stringify(foreignAdapterHeader)};\n`,
  );
  const foreignAdapter = spawnSync(
    process.execPath,
    [
      cli,
      "self-host-foreign",
      foreignAdapterSource,
      foreignAdapterHeader,
      foreignAdapterStream,
    ],
    { encoding: "utf8" },
  );
  assert.equal(foreignAdapter.status, 0, foreignAdapter.stderr);
  const foreignInspection = spawnSync(
    driver,
    ["foreign-inspect", foreignAdapterStream],
    { encoding: "utf8" },
  );
  assert.equal(foreignInspection.status, 0, foreignInspection.stderr);
  assert.match(
    foreignInspection.stdout,
    /decoded 6 foreign functions from clang/,
  );
  const invalidForeignAdapterStream = resolve(
    directory,
    "invalid-foreign-adapter.zfdcl",
  );
  writeFileSync(
    invalidForeignAdapterStream,
    readFileSync(foreignAdapterStream, "utf8").slice(0, -2),
  );
  const invalidForeignInspection = spawnSync(
    driver,
    ["foreign-inspect", invalidForeignAdapterStream],
    { encoding: "utf8" },
  );
  assert.equal(invalidForeignInspection.status, 1);
  assert.match(
    invalidForeignInspection.stderr,
    /foreign declaration stream ended/,
  );
  const foreignContractInspection = spawnSync(
    driver,
    [
      "foreign-contract-inspect",
      foreignAdapterStream,
      "foreign-functions-only.h",
      resolve(
        projectRoot,
        "tests/fixtures/foreign-functions-only.h.zd",
      ),
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    foreignContractInspection.status,
    0,
    foreignContractInspection.stderr,
  );
  assert.match(
    foreignContractInspection.stdout,
    /normalized 6 foreign function contracts for foreign-functions-only\.h/,
  );
  const mismatchedEnumContract = resolve(
    directory,
    "mismatched-enum-contract.zd",
  );
  writeFileSync(
    mismatchedEnumContract,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/foreign-functions-only.h.zd",
      ),
      "utf8",
    ).replace("Z_FOREIGN_ENUM_OK", "Z_FOREIGN_OK"),
  );
  const mismatchedEnumContractInspection = spawnSync(
    driver,
    [
      "foreign-contract-inspect",
      foreignAdapterStream,
      "foreign-functions-only.h",
      mismatchedEnumContract,
    ],
    { encoding: "utf8" },
  );
  assert.equal(mismatchedEnumContractInspection.status, 1);
  assert.match(
    mismatchedEnumContractInspection.stderr,
    /native success constant "Z_FOREIGN_OK" has type i32, expected enum ZForeignStatus/,
  );
  const unsupportedNativeContract = resolve(
    directory,
    "unsupported-native-contract.zd",
  );
  writeFileSync(
    unsupportedNativeContract,
    [
      'declare module "foreign-functions-only.h" {',
      "  export function z_foreign_add(left: _, right: _): _ { owned; }",
      "}",
      "",
    ].join("\n"),
  );
  const unsupportedNativeContractInspection = spawnSync(
    driver,
    [
      "foreign-contract-inspect",
      foreignAdapterStream,
      "foreign-functions-only.h",
      unsupportedNativeContract,
    ],
    { encoding: "utf8" },
  );
  assert.equal(unsupportedNativeContractInspection.status, 1);
  assert.match(
    unsupportedNativeContractInspection.stderr,
    /native function "z_foreign_add" declares owned but its result is not a classified C value resource/,
  );
  for (const [facts, message] of [
    ["", /native-status\.zd:2:\d+: error\[Z0801\]: a native status contract requires at least one success value/],
    [" success Z_FOREIGN_OK; success Z_FOREIGN_OK; ",
      /native-status\.zd:2:\d+: error\[Z0801\]: foreign function "z_foreign_status" cannot declare success status Z_FOREIGN_OK more than once/],
  ] as const) {
    const contract = resolve(directory, "native-status.zd");
    writeFileSync(
      contract,
      `declare module "foreign-functions-only.h" {\n  export function z_foreign_status(code: _): void throws _ {${facts}}\n}\n`,
    );
    const inspection = spawnSync(
      driver,
      ["foreign-contract-inspect", foreignAdapterStream, "foreign-functions-only.h", contract],
      { encoding: "utf8" },
    );
    assert.equal(inspection.status, 1, facts);
    assert.match(inspection.stderr, message);
  }
  // A contract being typed ends inside whichever block is open.
  for (const open of [
    "", "  export type A {", "  export type A { thread {", "  export function f(a: _ {",
    "  export function f(a: _): _ {", "  export function f(a: _): void throws _ {",
    "  export function f(a: _): _ { callback a {", "  export function f(a: _): _ { async a(b) {",
  ]) {
    const contract = resolve(directory, "unfinished.zd");
    writeFileSync(contract, `declare module "foreign-functions-only.h" {\n${open}\n`);
    const inspection = spawnSync(
      driver,
      ["foreign-contract-inspect", foreignAdapterStream, "foreign-functions-only.h", contract],
      { encoding: "utf8" },
    );
    assert.equal(inspection.status, 1, `${open}: ${inspection.signal}`);
    assert.match(inspection.stderr, /unfinished\.zd:3:1: error\[Z0801\]: /, open);
  }
}, 300_000);

test("lowers native callback contexts through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const nativeCallbackExample = resolve(
    projectRoot,
    "examples/applications/message-router/native-callback.zs",
  );
  const nativeCallbackRun = spawnSync(
    driver,
    ["run", nativeCallbackExample],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    nativeCallbackRun.status,
    0,
    nativeCallbackRun.stderr,
  );
  assert.match(nativeCallbackRun.stdout, /native callback routed=42\n$/);
  const nativeCallbackC = readFileSync(
    resolve(
      projectRoot,
      "examples/applications/message-router/.z-cache/run/program.c",
    ),
    "utf8",
  );
  assert.match(nativeCallbackC, /retainOperation\(z_stage1_c_callback_Z_/);
  assert.match(nativeCallbackC, /_c_escape_box\(/);
  assert.match(nativeCallbackC, /_c_escape_box_release/);

  const anyThreadCallbackExample = resolve(
    projectRoot,
    "tests/fixtures/callbacks-any-thread.zs",
  );
  const anyThreadCallbackRun = spawnSync(
    driver,
    ["run", anyThreadCallbackExample],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    anyThreadCallbackRun.status,
    0,
    anyThreadCallbackRun.stderr,
  );
  // `emit`, not the run cache: every fixture in tests/fixtures shares that
  // cache, and parallel test files run fixtures there too.
  const anyThreadCallbackC = spawnSync(driver, ["emit", anyThreadCallbackExample], {
    encoding: "utf8",
  }).stdout;
  assert.match(anyThreadCallbackC, /_c_escape_box_storage/);
  assert.match(anyThreadCallbackC, /z_foreign_thread_enter\(/);
  assert.match(anyThreadCallbackC, /runtime_retain/);
  assert.match(
    anyThreadCallbackC,
    /__atomic_add_fetch\(&environment->_z_refcount, 1, __ATOMIC_RELAXED\)/,
  );

  // A call-scoped callback context: C is lent a closure that captures by
  // borrow, at the address of its function value in the caller's frame, in a
  // record of the thread that lends it.
  const borrowedContextExample = resolve(
    projectRoot,
    "tests/fixtures/callbacks-borrowed-context.zs",
  );
  const borrowedContextRun = spawnSync(
    driver,
    ["run", borrowedContextExample],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedContextRun.status, 0, borrowedContextRun.stderr);
  assert.match(
    borrowedContextRun.stdout,
    /borrowed-context=5,17,76 total=13 calls=9 local=17\n$/,
  );
  const borrowedContextC = spawnSync(driver, ["emit", borrowedContextExample], {
    encoding: "utf8",
  }).stdout;
  assert.match(
    borrowedContextC,
    /z_apply_context_i32\(amount_, \(void \*\)Z_TEMPORARY_ADDRESS\(Z_ForeignCallback, z_foreign_callback\(\(void \*\)Z_TEMPORARY_ADDRESS\(Z_Function_[0-9a-f]+, [^;]*&\(\(\*counter_\)\)\)\), "z_apply_context_i32", "callback"\)\), z_stage1_c_callback_Z_Function_/,
  );
  assert.doesNotMatch(
    borrowedContextC,
    /z_apply_context(?:_twice)?_i32\([^;]*_c_escape_box\(/,
  );
  // A named function and a `move` closure are held for the call and lent too.
  const namedContextDirectory = resolve(directory, "named-context");
  mkdirSync(namedContextDirectory);
  for (const file of ["callbacks.h", "callbacks.h.zd"]) {
    copyFileSync(
      resolve(projectRoot, "tests/fixtures", file),
      resolve(namedContextDirectory, file),
    );
  }
  for (const [name, call] of [
    ["named", "callbacks.z_apply_context_i32(41, plus)"],
    ["moved", "callbacks.z_apply_context_i32(41, move (value) => value + offset)"],
  ]) {
    const lent = resolve(namedContextDirectory, `${name}.zs`);
    writeFileSync(lent, `import callbacks from "callbacks.h";
function plus(value: i32): i32 { return value + 1; }
function main(): i32 {
  const offset = 1;
  return ${call} == 42 ? 0 : 1;
}
`);
    const lentRun = spawnSync(
      driver,
      ["run", lent],
      {
        encoding: "utf8",
      },
    );
    assert.equal(lentRun.status, 0, `${name}: ${lentRun.stderr}`);
  }
}, 300_000);

test("rebuilds the standalone native driver with itself to the same C", () => {
  const { directory, driver, driverSource, driverEmission } = standaloneDriver();
  const recursiveDriver = resolve(directory, "z-native-generation-2");
  const recursiveCompilation = spawnSync(
    driver,
    ["build", driverSource, recursiveDriver],
    { encoding: "utf8" },
  );
  assert.equal(recursiveCompilation.status, 0, recursiveCompilation.stderr);
  assert.match(recursiveCompilation.stdout, /compiled \d+ Z modules/);
  assert.equal(
    readFileSync(`${recursiveDriver}.c`, "utf8"),
    driverEmission.stdout,
  );
  const nativeStandardOutputEmission = spawnSync(
    driver,
    ["emit", driverSource],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(
    nativeStandardOutputEmission.status,
    0,
    nativeStandardOutputEmission.stderr,
  );
  assert.equal(nativeStandardOutputEmission.stdout, driverEmission.stdout);
  const recursiveChecking = spawnSync(
    recursiveDriver,
    ["check", resolve(projectRoot, "tests/fixtures/self-host-emit-modules/main.zs")],
    { encoding: "utf8" },
  );
  assert.equal(recursiveChecking.status, 0, recursiveChecking.stderr);
  assert.match(recursiveChecking.stdout, /checked 2 Z modules/);
}, 300_000);

test("reports struct literal sites in native program metadata", () => {
  const { driver } = standaloneDriver();
  const fixture = resolve(projectRoot, "tests/fixtures/self-host-program-metadata-struct-literals");
  const main = resolve(fixture, "main.zs");
  const bridges = resolve(fixture, "bridges.zs");
  const metadata = spawnSync(driver, ["metadata", main], { encoding: "utf8" });
  assert.equal(metadata.status, 0, metadata.stderr);
  type Literal = {
    offset: number;
    end: number;
    line: number;
    column: number;
    target: { module: string; symbol: string; kind: string };
    typeArguments: string[];
    fields: unknown[];
  };
  type Call = { offset: number; end: number; target: { name: string }; arguments: unknown[] };
  const document = JSON.parse(metadata.stdout) as {
    modules: Array<{ path: string; calls: Call[]; structLiterals: Literal[] }>;
  };
  // Each literal as its source span, from the `(` of `Type({ ... })` or the
  // `{` of a contextual literal, its struct, and its written public fields.
  const sites = (path: string) => {
    const source = readFileSync(path, "utf8");
    const literals = document.modules.find((module) => module.path === path)!.structLiterals;
    for (const literal of literals) {
      assert.deepEqual(literal.target, { module: bridges, symbol: literal.target.symbol, kind: "struct" });
      const before = source.slice(0, literal.offset).split("\n");
      assert.deepEqual([literal.line, literal.column], [before.length, before.at(-1)!.length + 1]);
    }
    return literals.map((literal) => ({
      text: source.slice(literal.offset, literal.end),
      symbol: literal.target.symbol,
      typeArguments: literal.typeArguments,
      fields: literal.fields,
    }));
  };
  const mainSource = readFileSync(main, "utf8");
  assert.deepEqual(sites(main), [
    {
      text: `({
    name: "hybrid",
    signals: Array<Signal>(Signal.write("count", count)),
    commands: Array<Command>(Command({ name: "reset" })),
  })`,
      symbol: "Bridge",
      typeArguments: [],
      fields: [
        { name: "name", kind: "string", type: "String", value: "hybrid" },
        { name: "signals", kind: "other", type: "Array<Signal>" },
        { name: "commands", kind: "other", type: "Array<Command>" },
      ],
    },
    {
      text: '({ name: "reset" })',
      symbol: "Command",
      typeArguments: [],
      fields: [{ name: "name", kind: "string", type: "String", value: "reset" }],
    },
    {
      text: `({
    move ...hybrid,
    name: "plain",
    retries: 5,
  })`,
      symbol: "Bridge",
      typeArguments: [],
      fields: [
        {
          kind: "spread",
          type: "Bridge",
          mode: "move",
          source: { name: "hybrid", line: 5, column: 9, offset: mainSource.indexOf("hybrid = Bridge") },
          literal: { offset: mainSource.indexOf('({\n    name: "hybrid"') },
        },
        { name: "name", kind: "string", type: "String", value: "plain" },
        { name: "retries", kind: "number", type: "i32", value: "5" },
      ],
    },
    {
      text: "({ value: 4 })",
      symbol: "Box",
      typeArguments: ["i32"],
      fields: [{ name: "value", kind: "number", type: "i32", value: "4" }],
    },
    {
      text: "({ value: true })",
      symbol: "Box",
      typeArguments: ["boolean"],
      fields: [{ name: "value", kind: "boolean", type: "boolean", value: true }],
    },
    {
      text: `({
    name: "nested",
    signals: Array<Signal>(),
    commands: Array<Command>(),
    options: { retries: 3 },
  })`,
      symbol: "Bridge",
      typeArguments: [],
      fields: [
        { name: "name", kind: "string", type: "String", value: "nested" },
        { name: "signals", kind: "other", type: "Array<Signal>" },
        { name: "commands", kind: "other", type: "Array<Command>" },
        { name: "options", kind: "other", type: "Option<Options>" },
      ],
    },
    ...[
      ["{ retries: 3 }", "retries", "3"],
      ["{ retries: 1 }", "retries", "1"],
      ["{}"],
      ["{ retries: 2 }", "retries", "2"],
      ["{ verbose: true }", "verbose", true],
      ["{ retries: 5 }", "retries", "5"],
    ].map(([text, name, value]) => ({
      text,
      symbol: "Options",
      typeArguments: [],
      fields: name === undefined ? [] : [typeof value === "boolean"
        ? { name, kind: "boolean", type: "boolean", value }
        : { name, kind: "number", type: "i32", value }],
    })),
  ]);
  // A contextual literal sits inside the call or literal that holds it.
  const mainMetadata = document.modules.find((module) => module.path === main)!;
  const literalAt = (text: string) => mainMetadata.structLiterals.find((literal) => (
    mainSource.slice(literal.offset, literal.end) === text
  ))!;
  const configureCall = mainMetadata.calls.find((call) => call.target.name === "configure")!;
  assert.deepEqual(configureCall.arguments, [{ kind: "other", type: "Options" }]);
  const argument = literalAt("{ retries: 1 }");
  assert.ok(configureCall.offset < argument.offset && argument.end <= configureCall.end);
  const nestedBridge = mainMetadata.structLiterals.find((literal) => (
    mainSource.startsWith('({\n    name: "nested"', literal.offset)
  ))!;
  const nestedOptions = literalAt("{ retries: 3 }");
  assert.ok(nestedBridge.offset < nestedOptions.offset && nestedOptions.end <= nestedBridge.end);
  // Literals in the struct's own module count; its private field and the
  // unexported struct do not.
  assert.deepEqual(sites(bridges), [
    {
      text: "({ name })",
      symbol: "Signal",
      typeArguments: [],
      fields: [{ name: "name", kind: "other", type: "String" }],
    },
    {
      text: "{ verbose: false }",
      symbol: "Options",
      typeArguments: [],
      fields: [{ name: "verbose", kind: "boolean", type: "boolean", value: false }],
    },
    {
      text: `({
      name,
      signals: Array<Signal>(),
      commands: Array<Command>(),
      token: 7,
    })`,
      symbol: "Bridge",
      typeArguments: [],
      fields: [
        { name: "name", kind: "other", type: "String" },
        { name: "signals", kind: "other", type: "Array<Signal>" },
        { name: "commands", kind: "other", type: "Array<Command>" },
      ],
    },
  ]);
}, 300_000);

test("reports what a struct spread reads in native program metadata", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "metadata-spread-sources");
  mkdirSync(project, { recursive: true });
  writeFileSync(resolve(project, "config.zs"), [
    "export struct Config {",
    "  retries: i32 = 3;",
    "  verbose: boolean = false;",
    "  level: i32 = 0;",
    "}",
    "",
    "export struct Named {",
    "  name: String;",
    "  count: i32 = 0;",
    "}",
    "",
    "export function makeConfig(): Config {",
    "  return Config({ retries: 9 });",
    "}",
    "",
  ].join("\n"));
  const main = resolve(project, "main.zs");
  const source = [
    'import { Config, Named, makeConfig } from "./config.zs";',
    "",
    "function fromParameter(base: Config): Config {",
    "  return Config({ ...base, level: 1 });",
    "}",
    "",
    "function main(): i32 {",
    "  const first = Config({ retries: 1 });",
    "  const second = Config({ copy ...first, verbose: true });",
    "  const third = Config({ ...second, level: 2 });",
    '  const owned = Named({ name: "owned" });',
    "  const moved = Named({ move ...owned, count: 1 });",
    "  let changing = Config({ retries: 4 });",
    "  changing.level = 5;",
    "  const fromLet = Config({ copy ...changing, level: 3 });",
    "  const called = makeConfig();",
    "  const fromCall = Config({ ...called, level: 4 });",
    "  if (third.level == 2) {",
    "    const local = Config({ retries: 6 });",
    "    const inner = Config({ ...local });",
    "    if (inner.retries != 6) return 1;",
    "  }",
    "  const local = Config({ retries: 5 });",
    "  const outer = Config({ ...local });",
    "  const viaClosure = (first: Config): Config => {",
    "    return Config({ ...first, level: 8 });",
    "  };",
    "  const contextual: Config = { ...first, level: 7 };",
    "  return fromParameter(outer).level + fromLet.level + fromCall.level + contextual.level",
    "    + viaClosure(first).level + moved.count - 24;",
    "}",
    "",
  ].join("\n");
  writeFileSync(main, source);
  const metadata = spawnSync(driver, ["metadata", main], { encoding: "utf8" });
  assert.equal(metadata.status, 0, metadata.stderr);
  type Spread = {
    kind: string;
    mode: string;
    source?: { name: string; line: number; column: number; offset: number };
    literal?: { offset: number };
  };
  type Literal = { offset: number; end: number; fields: Spread[] };
  const document = JSON.parse(metadata.stdout) as { modules: Array<{ path: string; structLiterals: Literal[] }> };
  const literals = document.modules.find((module) => module.path === realpathSync(main))!.structLiterals;
  const entryAt = (offset: number) => literals.find((literal) => literal.offset === offset)!;
  const textAt = (offset: number) => source.slice(offset, entryAt(offset).end);
  // Each spread as its literal, its mode, the name it reads and the line
  // declaring that name, and the literal that initialized it.
  const spreads = literals.filter((literal) => literal.fields[0]?.kind === "spread").map((literal) => {
    const spread = literal.fields[0];
    const declared = spread.source!;
    const before = source.slice(0, declared.offset).split("\n");
    assert.deepEqual([declared.line, declared.column], [before.length, before.at(-1)!.length + 1]);
    assert.ok(source.startsWith(declared.name, declared.offset));
    return [textAt(literal.offset), spread.mode, declared.name, declared.line, spread.literal && textAt(spread.literal.offset)];
  });
  assert.deepEqual(spreads, [
    // A parameter, a `let`, a call result, and a closure parameter link no
    // literal.
    ["({ ...base, level: 1 })", "plain", "base", 3, undefined],
    ["({ copy ...first, verbose: true })", "copy", "first", 8, "({ retries: 1 })"],
    ["({ ...second, level: 2 })", "plain", "second", 9, "({ copy ...first, verbose: true })"],
    ["({ move ...owned, count: 1 })", "move", "owned", 11, '({ name: "owned" })'],
    ["({ copy ...changing, level: 3 })", "copy", "changing", 13, undefined],
    ["({ ...called, level: 4 })", "plain", "called", 16, undefined],
    // A name is the declaration in scope where the spread is: a block's own
    // local, the later one after the block, and a closure's parameter only
    // inside the closure.
    ["({ ...local })", "plain", "local", 19, "({ retries: 6 })"],
    ["({ ...local })", "plain", "local", 23, "({ retries: 5 })"],
    ["({ ...first, level: 8 })", "plain", "first", 25, undefined],
    ["{ ...first, level: 7 }", "plain", "first", 8, "({ retries: 1 })"],
  ]);
  // A chain is followed through each `literal.offset` to the literal that
  // starts it.
  const third = literals.find((literal) => textAt(literal.offset) === "({ ...second, level: 2 })")!;
  const second = entryAt(third.fields[0].literal!.offset);
  const first = entryAt(second.fields[0].literal!.offset);
  assert.equal(textAt(first.offset), "({ retries: 1 })");
  assert.notEqual(first.fields[0].kind, "spread");
}, 300_000);

test("reports struct literals in default arguments in native program metadata", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "metadata-default-arguments");
  mkdirSync(project, { recursive: true });
  writeFileSync(resolve(project, "z.json"), JSON.stringify({
    package: { name: "lib", version: "0.0.0" },
    library: { entry: "lib.zs" },
  }));
  const library = resolve(project, "lib.zs");
  const source = [
    "export struct Options {",
    "  flag: boolean = true;",
    "}",
    "",
    "export function make(options: Options = Options({})): boolean {",
    "  return options.flag;",
    "}",
    "",
    "export class App {",
    "  flag: boolean;",
    "  constructor(options: Options) {",
    "    this.flag = options.flag;",
    "  }",
    "  static function create(options: Options = Options({ flag: false })): App {",
    "    return new App(options);",
    "  }",
    "}",
    "",
  ].join("\n");
  writeFileSync(library, source);
  const checking = spawnSync(driver, ["check", library], { encoding: "utf8" });
  assert.equal(checking.status, 0, checking.stderr);
  const metadata = spawnSync(driver, ["metadata", project], { encoding: "utf8" });
  assert.equal(metadata.status, 0, metadata.stderr);
  const document = JSON.parse(metadata.stdout) as {
    modules: Array<{ path: string; structLiterals: Array<{ offset: number; end: number; target: { symbol: string } }> }>;
  };
  const literals = document.modules.find((module) => module.path === realpathSync(library))!.structLiterals;
  assert.deepEqual(
    literals.map((literal) => [literal.target.symbol, source.slice(literal.offset, literal.end)]),
    [["Options", "({})"], ["Options", "({ flag: false })"]],
  );
}, 300_000);

test("reports parameter names in native program metadata", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "metadata-parameter-names");
  mkdirSync(project, { recursive: true });
  const library = resolve(project, "lib.zs");
  writeFileSync(library, [
    "export function render(title: String, inout depth: i32): usize {",
    "  depth = depth + 1;",
    "  return title.byteLength;",
    "}",
    "",
    "export class Counter {",
    "  value: i32;",
    "  constructor(start: i32, step: i32) {",
    "    this.value = start + step;",
    "  }",
    "  function add(amount: i32, in label: String): usize {",
    "    return label.byteLength + usize(this.value + amount);",
    "  }",
    "}",
    "",
  ].join("\n"));
  type Signature = { parameterNames: string[] };
  type Symbol = {
    name: string;
    functionSignature: Signature | null;
    typeSignature: {
      methods: Array<{ name: string; signature: Signature }>;
      constructorSignature: Signature | null;
    } | null;
  };
  // Names come from declarations, so both modes report them.
  for (const mode of [[], ["--declarations"]]) {
    const metadata = spawnSync(driver, ["metadata", library, ...mode], { encoding: "utf8" });
    assert.equal(metadata.status, 0, metadata.stderr);
    const document = JSON.parse(metadata.stdout) as {
      modules: Array<{ symbols: Symbol[] }>;
      diagnostics: unknown[];
    };
    assert.deepEqual(document.diagnostics, []);
    const symbol = (name: string) => document.modules[0].symbols.find((candidate) => candidate.name === name)!;
    assert.deepEqual(symbol("render").functionSignature!.parameterNames, ["title", "depth"]);
    const counter = symbol("Counter").typeSignature!;
    assert.deepEqual(
      counter.methods.map((method) => [method.name, method.signature.parameterNames]),
      [["add", ["amount", "label"]]],
    );
    assert.deepEqual(counter.constructorSignature!.parameterNames, ["start", "step"]);
  }
}, 300_000);

test("names type aliases in native program metadata as declarations do", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "metadata-type-aliases");
  mkdirSync(project, { recursive: true });
  const library = resolve(project, "lib.zs");
  writeFileSync(library, [
    "struct Hidden { code: i32; }",
    "export type Secret = Option<Hidden>;",
    "export struct Holder { secret: Secret; }",
    "export function hide(code: i32): Secret { return Secret.some(Hidden({ code })); }",
    "export function hold(secret: Secret): Holder { return Holder({ secret }); }",
    "export function run(): Holder { return hold(hide(1)); }",
    "",
  ].join("\n"));
  type Signature = { parameterTypes: string[]; returnType: string };
  for (const mode of [[], ["--declarations"]]) {
    const metadata = spawnSync(driver, ["metadata", library, ...mode], { encoding: "utf8" });
    assert.equal(metadata.status, 0, metadata.stderr);
    const [module] = (JSON.parse(metadata.stdout) as {
      modules: Array<{
        symbols: Array<{
          name: string;
          functionSignature: Signature | null;
          typeSignature: { fields: Array<{ typeName: string }> } | null;
        }>;
        calls: Array<Signature & { target: { name: string } }>;
      }>;
    }).modules;
    const symbol = (name: string) => module.symbols.find((candidate) => candidate.name === name)!;
    assert.equal(symbol("Holder").typeSignature!.fields[0].typeName, "Secret");
    assert.equal(symbol("hide").functionSignature!.returnType, "Secret");
    assert.deepEqual(symbol("hold").functionSignature!.parameterTypes, ["Secret"]);
    // A call has its checked types.
    assert.deepEqual(
      module.calls.map((call) => [call.target.name, call.parameterTypes, call.returnType]).sort(),
      mode.length > 0 ? [] : [["hide", ["i32"], "Option<Hidden>"], ["hold", ["Option<Hidden>"], "Holder"]],
    );
  }
}, 300_000);

// A file the package's entry doesn't import was skipped without a word.
test("checks, tests, and lists every export of a named package natively", () => {
  const { directory, driver } = standaloneDriver();
  const root = resolve(directory, "package-exports");
  mkdirSync(resolve(root, "src"), { recursive: true });
  const write = (name: string, lines: string[]) => writeFileSync(resolve(root, name), `${lines.join("\n")}\n`);
  const manifest = {
    package: { name: "kit", version: "0.1.0" },
    // Two names for the entry's file, which is loaded once.
    library: { entry: "src/kit.zs", exports: { "./parts": "src/parts.zs", "./same": "src/kit.zs" } },
  };
  const parts = (body: string) => write("src/parts.zs", [
    'import { expect } from "std/test";',
    'import { base } from "./shared.zs";',
    `export function parts(): i32 { return ${body}; }`,
    'test "parts" { expect(parts()).toEqual(5); }',
    // Not the program's: only the entry's `main` is.
    "function main(): i32 { return 0; }",
  ]);
  write("z.json", [JSON.stringify(manifest)]);
  write("src/shared.zs", ["export function base(): i32 { return 4; }"]);
  write("src/kit.zs", [
    'import { expect } from "std/test";',
    'import { base } from "./shared.zs";',
    "export function kit(): i32 { return base(); }",
    'test "kit" { expect(kit()).toEqual(4); }',
  ]);
  parts("base() + 1");
  const entry = resolve(root, "src/kit.zs");
  const z = (...command: string[]) => spawnSync(driver, command, { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });

  for (const [input, modules] of [[root, 3], [resolve(root, "z.json"), 3], [entry, 2]] as const) {
    const checked = z("check", input);
    assert.equal(checked.status, 0, checked.stderr);
    assert.equal(checked.stdout, `checked ${modules} Z modules\n`);
  }
  const tested = z("test", root);
  assert.equal(tested.status, 0, tested.stderr);
  assert.match(tested.stdout, /kit/);
  assert.match(tested.stdout, /parts/);
  const entryTested = z("test", entry);
  assert.equal(entryTested.status, 0, entryTested.stderr);
  assert.doesNotMatch(entryTested.stdout, /parts/);

  // Each name a package offers, with the module it stands for.
  const offered = (...command: string[]) => {
    const listed = z("metadata", ...command);
    assert.equal(listed.status, 0, listed.stderr);
    const document = JSON.parse(listed.stdout) as {
      modules: Array<{ path: string }>;
      exports: Array<{ specifier: string; module: number }>;
      diagnostics: Array<{ path: string }>;
    };
    return {
      names: document.exports.map(({ specifier, module }) => [specifier, basename(document.modules[module].path)]),
      errors: document.diagnostics.map(({ path }) => basename(path)),
    };
  };
  const names = [["kit", "kit.zs"], ["kit/parts", "parts.zs"], ["kit/same", "kit.zs"]];
  assert.deepEqual(offered(root), { names, errors: [] });
  assert.deepEqual(offered(root, "--declarations"), { names, errors: [] });
  assert.deepEqual(offered(entry), { names: [names[0], names[2]], errors: [] });

  // An error in an export the entry doesn't reach.
  parts("missing()");
  for (const command of ["check", "test", "metadata"]) {
    const refused = z(command, root);
    assert.equal(refused.status, 1, `${command}: ${refused.stdout}`);
    assert.match(refused.stderr, /parts\.zs:3:39: error: unknown name missing/);
  }
  assert.equal(z("check", entry).status, 0);
  parts("(");
  assert.deepEqual(offered(root, "--declarations"), { names, errors: ["parts.zs"] });

  // A program in the same z.json is built from its own entry only.
  parts("missing()");
  write("z.json", [JSON.stringify({ ...manifest, target: { name: "kit-demo", entry: "main.zs" } })]);
  write("main.zs", ['import { kit } from "kit";', "function main(): i32 { return kit() - 4; }"]);
  const ran = z("run", root);
  assert.equal(ran.status, 0, ran.stderr);
  const refused = z("check", root);
  assert.equal(refused.status, 1, refused.stdout);
  assert.match(refused.stderr, /parts\.zs:3:39: error: unknown name missing/);
  parts("base() + 1");
  assert.equal(z("check", root).stdout, "checked 4 Z modules\n");
}, 300_000);

test("lists declarations without checking bodies under native metadata --declarations", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "metadata-declarations");
  mkdirSync(project, { recursive: true });
  const props = resolve(project, "props.zs");
  writeFileSync(props, "export struct Props {\n  title: String;\n  count: i32 = 0;\n}\n");
  const main = resolve(project, "main.zs");
  const canonicalProject = realpathSync(project);
  type Document = {
    modules: Array<{
      path: string;
      symbols: Array<{ name: string; functionSignature: { parameterTypes: string[] } | null }>;
      calls: unknown[];
      structLiterals: unknown[];
    }>;
    diagnostics: Array<{ path: string; line: number; column: number; code: string | null; message: string }>;
  };
  const metadata = (lines: string[], ...flags: string[]) => {
    writeFileSync(main, [...lines, ""].join("\n"));
    return spawnSync(driver, ["metadata", main, ...flags], { encoding: "utf8" });
  };

  // Body errors fail full metadata; declarations are still listed.
  const bodyError = [
    'import { Props } from "./props.zs";',
    "export function view(props: Props): i32 {",
    "  const made: Unmade = missing(props);",
    "  return made;",
    "}",
  ];
  assert.equal(metadata(bodyError).status, 1);
  const declared = metadata(bodyError, "--declarations");
  assert.equal(declared.status, 0, declared.stderr);
  const document = JSON.parse(declared.stdout) as Document;
  assert.deepEqual(document.diagnostics, []);
  assert.deepEqual(
    document.modules.map((module) => [
      module.path,
      module.symbols.map((symbol) => [symbol.name, symbol.functionSignature?.parameterTypes ?? null]),
      module.calls.length + module.structLiterals.length,
    ]),
    [
      [`${canonicalProject}/main.zs`, [["view", ["Props"]]], 0],
      [`${canonicalProject}/props.zs`, [["Props", null]], 0],
    ],
  );

  // Declaration errors are listed in order found: a duplicate export, an
  // import of a name that is not exported, and an unknown type in a
  // signature. The body error beside them is not checked.
  const declarationErrors = [
    'import { Props, Absent } from "./props.zs";',
    "export function view(props: Props, extra: Missing): i32 {",
    "  return missing(props);",
    "}",
    "export function view(): i32 {",
    "  return 0;",
    "}",
  ];
  const listed = metadata(declarationErrors, "--declarations");
  assert.equal(listed.status, 0, listed.stderr);
  const at = (line: number, text: string) => ({
    path: `${canonicalProject}/main.zs`,
    line,
    column: declarationErrors[line - 1].indexOf(text) + 1,
    code: null,
  });
  assert.deepEqual((JSON.parse(listed.stdout) as Document).diagnostics, [
    { ...at(5, "function"), code: "Z0603", message: "duplicate module binding view" },
    { ...at(1, "Absent"), message: "module ./props.zs has no export Absent" },
    { ...at(2, "Missing"), message: "unknown type Missing" },
  ]);

  // So are syntax errors, in a body or outside one, and imports that cannot be
  // loaded. What did not parse is in no other list.
  writeFileSync(resolve(project, "broken.h"), "int broken(int;\n");
  const unparsed = metadata([
    'import broken from "./broken.h";',
    'import { gone } from "./gone.zs";',
    "export function view(): i32 {",
    "  const a = ;",
    "  return a;",
    "}",
    "export function other(: i32 {",
    "}",
    "export function last(): i32 { return 0; }",
  ], "--declarations");
  assert.equal(unparsed.status, 0, unparsed.stderr);
  const partial = JSON.parse(unparsed.stdout) as Document;
  assert.deepEqual(
    partial.diagnostics.map(({ path, line, column, code }) => [path, line, column, code]),
    [[4, 13], [7, 23], [1, 1], [2, 1]].map(([line, column]) => [`${canonicalProject}/main.zs`, line, column, null]),
  );
  assert.deepEqual(partial.diagnostics.slice(0, 2).map(({ message }) => message), [
    "expected a variable initializer", "expected a parameter name, found :",
  ]);
  assert.match(partial.diagnostics[2].message, /^could not import header "\.\/broken\.h": [^\n]*expected '\)'$/);
  assert.equal(partial.diagnostics[3].message, "could not find Z module ./gone.zs");
  assert.deepEqual(partial.modules[0].symbols.map(({ name }) => name), ["view", "last"]);

  // Nothing is written when there is no program.
  const missing = spawnSync(driver, ["metadata", resolve(project, "missing.zs"), "--declarations"], { encoding: "utf8" });
  assert.equal(missing.status, 1);
  assert.equal(missing.stdout, "");
}, 300_000);

test("builds C export libraries through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const cExportProject = resolve(
    projectRoot,
    "examples/interop/c/z-export",
  );
  const nativeLibraryBuild = spawnSync(
    driver,
    ["build"],
    {
      cwd: cExportProject,
      encoding: "utf8",
    },
  );
  assert.equal(
    nativeLibraryBuild.status,
    0,
    nativeLibraryBuild.stderr,
  );
  assert.match(nativeLibraryBuild.stdout, /build\/libzmath\.a/);
  assert.match(nativeLibraryBuild.stdout, /build\/zmath\.h/);
  const alternateDriver = resolve(directory, "z-native-alternate");
  copyFileSync(driver, alternateDriver);
  chmodSync(alternateDriver, 0o755);
  const alternateCompilerBuild = spawnSync(
    alternateDriver,
    ["build"],
    {
      cwd: cExportProject,
      encoding: "utf8",
    },
  );
  assert.equal(
    alternateCompilerBuild.status,
    0,
    alternateCompilerBuild.stderr,
  );
  assert.doesNotMatch(alternateCompilerBuild.stdout, /cache hit:/);
  assert.match(alternateCompilerBuild.stdout, /build\/libzmath\.a/);
  const nativeExportSource = readFileSync(
    resolve(cExportProject, ".z-cache/build/zmath.c"),
    "utf8",
  );
  assert.match(
    nativeExportSource,
    /int32_t __z_c_impl_0_z_math_add\(int32_t left_, int32_t right_\)/,
  );
  assert.match(
    nativeExportSource,
    /Z_API int32_t z_math_add\(int32_t left_, int32_t right_\)/,
  );
  assert.match(
    nativeExportSource,
    /Z_API uintptr_t z_math_text_byte_length\(const char \* text_\)[\s\S]*__z_c_impl_0_z_math_text_byte_length\(z_stage1_string_from_cstring\(text_\)\)/,
  );
  assert.match(
    nativeExportSource,
    /typedef struct ZMathPoint \{\s+int32_t x_;\s+int32_t y_;\s+\} ZMathPoint;/,
  );
  const nativeConsumer = resolve(directory, "native-zmath-consumer");
  const nativeConsumerCompilation = spawnSync(
    "clang",
    [
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-I",
      resolve(cExportProject, "build"),
      resolve(cExportProject, "consumer.c"),
      resolve(cExportProject, "build/libzmath.a"),
      "-o",
      nativeConsumer,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    nativeConsumerCompilation.status,
    0,
    nativeConsumerCompilation.stderr,
  );
  const nativeConsumerRun = spawnSync(
    nativeConsumer,
    [],
    { encoding: "utf8" },
  );
  assert.equal(nativeConsumerRun.status, 0, nativeConsumerRun.stderr);
  assert.equal(
    nativeConsumerRun.stdout,
    "sum=42 answer=42 even=true text=6 point=(21,22) status=1\n",
  );

  const runtimeRootProject = resolve(directory, "runtime-root-project");
  mkdirSync(runtimeRootProject);
  writeFileSync(
    resolve(runtimeRootProject, "library.zs"),
    [
      'import { thread } from "std/thread";',
      "",
      "class RuntimeRoot {",
      "  readonly label: String;",
      "",
      "  @thread(main)",
      "  uiRevision: i32;",
      "}",
      "",
      "@thread(main)",
      "function initializeRuntime(): RuntimeRoot {",
      '  return new RuntimeRoot({ label: "native",',
      "    uiRevision: 1,",
      "  });",
      "}",
      "",
      "@abi(c)",
      "export function z_native_runtime_answer(): i32 { return 42; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(runtimeRootProject, "z.json"),
    JSON.stringify({
      target: {
        kind: "static-library",
        name: "native_runtime",
        entry: "library.zs",
        runtime: { initialize: "initializeRuntime" },
      },
    }),
  );
  const runtimeRootBuild = spawnSync(
    driver,
    ["build", runtimeRootProject],
    { encoding: "utf8" },
  );
  assert.equal(runtimeRootBuild.status, 0, runtimeRootBuild.stderr);
  const runtimeRootHeader = readFileSync(
    resolve(runtimeRootProject, "build/native_runtime.h"),
    "utf8",
  );
  assert.match(
    runtimeRootHeader,
    /#define NATIVE_RUNTIME_RUNTIME_REQUIRES_MAIN_THREAD 1/,
  );
  assert.match(
    runtimeRootHeader,
    /#define NATIVE_RUNTIME_RUNTIME_REQUIRES_ENQUEUE_RELEASE 1/,
  );
  const runtimeRootSource = readFileSync(
    resolve(runtimeRootProject, ".z-cache/build/native_runtime.c"),
    "utf8",
  );
  assert.match(runtimeRootSource, /z_embedded_runtime_native_runtime_destroy_root/);
  assert.match(runtimeRootSource, /initializeRuntime\(\)/);
  assert.match(runtimeRootSource, /Z_ForeignThreadEntry z_embedded_runtime_native_runtime_enter/);
  assert.match(runtimeRootSource, /return z_foreign_thread_enter/);
  assert.match(
    runtimeRootSource,
    /z_embedded_runtime_native_runtime_retain\(&z_embedded_runtime_native_runtime\)/,
  );
  assert.match(
    runtimeRootSource,
    /z_embedded_runtime_native_runtime_enqueue_release/,
  );
  assert.match(
    runtimeRootSource,
    /\? NULL\s+: z_embedded_runtime_native_runtime_enqueue_release/,
  );
  assert.match(
    runtimeRootSource,
    /static void Z_RuntimeRoot_finalize_executor_bound\(void \*opaque\)/,
  );
  assert.match(
    runtimeRootSource,
    /static[^]*void Z_RuntimeRoot_release\(Z_RuntimeRoot \*self\)[^]*if \(z_executor_bound_release_enqueue != NULL\) \{[^]*z_executor_bound_release_enqueue\([^]*z_executor_bound_release_context,[^]*self,[^]*Z_RuntimeRoot_finalize_executor_bound[^]*\);[^]*return;[^]*\}[^]*Z_RuntimeRoot_finalize_executor_bound\(self\);/,
  );
  assert.match(runtimeRootSource, /z_foreign_thread_leave\(entry\)/);
  assert.match(runtimeRootHeader, /NATIVE_RUNTIME_RUNTIME_DRAINING = 7/);
  const runtimeRootConsumerSource = resolve(
    runtimeRootProject,
    "consumer.c",
  );
  writeFileSync(runtimeRootConsumerSource, [
    '#include "native_runtime.h"',
    "#include <stddef.h>",
    "",
    "static bool host_is_main(void *context) {",
    "  (void)context;",
    "  return true;",
    "}",
    "",
    "static void host_enqueue_release(",
    "  void *context,",
    "  void *value,",
    "  void (*finalize)(void *value)",
    ") {",
    "  (void)context;",
    "  finalize(value);",
    "}",
    "",
    "int main(void) {",
    "  const native_runtime_runtime_config config = {",
    "    .context = NULL,",
    "    .enqueue_release = host_enqueue_release,",
    "    .is_main_thread = host_is_main,",
    "  };",
    "  if (native_runtime_runtime_initialize(&config) != NATIVE_RUNTIME_RUNTIME_OK) return 1;",
    "  if (z_native_runtime_answer() != 42) return 2;",
    "  return native_runtime_runtime_shutdown() == NATIVE_RUNTIME_RUNTIME_OK ? 0 : 3;",
    "}",
    "",
  ].join("\n"));
  const runtimeRootConsumer = resolve(runtimeRootProject, "consumer");
  const runtimeRootCompilation = spawnSync(
    "clang",
    [
      "-std=c11",
      "-Wall",
      "-Wextra",
      "-Werror",
      "-I",
      resolve(runtimeRootProject, "build"),
      runtimeRootConsumerSource,
      resolve(runtimeRootProject, "build/libnative_runtime.a"),
      "-o",
      runtimeRootConsumer,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    runtimeRootCompilation.status,
    0,
    runtimeRootCompilation.stderr,
  );
  const runtimeRootRun = spawnSync(
    runtimeRootConsumer,
    [],
    { encoding: "utf8" },
  );
  assert.equal(runtimeRootRun.status, 0, runtimeRootRun.stderr);
}, 300_000);

test("builds runtime exports and reports lowering boundaries through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const releaseOnlyRuntimeProject = resolve(
    directory,
    "release-only-runtime-project",
  );
  mkdirSync(releaseOnlyRuntimeProject);
  writeFileSync(
    resolve(releaseOnlyRuntimeProject, "library.zs"),
    [
      'import { thread } from "std/thread";',
      "",
      "@thread(main)",
      "class MainIdentity {",
      "  value: i32;",
      "}",
      "",
      "@abi(c)",
      "export function z_release_marker(): i32 { return 42; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(releaseOnlyRuntimeProject, "z.json"),
    JSON.stringify({
      target: {
        kind: "static-library",
        name: "release_only",
        entry: "library.zs",
      },
    }),
  );
  const releaseOnlyRuntimeBuild = spawnSync(
    driver,
    ["build", releaseOnlyRuntimeProject],
    { encoding: "utf8" },
  );
  assert.equal(
    releaseOnlyRuntimeBuild.status,
    0,
    releaseOnlyRuntimeBuild.stderr,
  );
  const releaseOnlyRuntimeHeader = readFileSync(
    resolve(releaseOnlyRuntimeProject, "build/release_only.h"),
    "utf8",
  );
  assert.match(
    releaseOnlyRuntimeHeader,
    /#define RELEASE_ONLY_RUNTIME_REQUIRES_ENQUEUE_RELEASE 1/,
  );
  assert.match(
    releaseOnlyRuntimeHeader,
    /#define RELEASE_ONLY_RUNTIME_REQUIRES_MAIN_THREAD 1/,
  );
  const releaseOnlyRuntimeSource = readFileSync(
    resolve(releaseOnlyRuntimeProject, ".z-cache/build/release_only.c"),
    "utf8",
  );
  assert.match(
    releaseOnlyRuntimeSource,
    /if \(config == NULL \|\| config->enqueue_release == NULL\)/,
  );
  assert.match(
    releaseOnlyRuntimeSource,
    /Z_MainIdentity_finalize_executor_bound/,
  );

  const synchronizedRuntimeProject = resolve(
    projectRoot,
    "examples/interop/c/z-runtime-export",
  );
  const synchronizedRuntimeCheck = spawnSync(
    driver,
    ["check", synchronizedRuntimeProject],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    synchronizedRuntimeCheck.status,
    0,
    synchronizedRuntimeCheck.stderr,
  );

  const byteProject = resolve(directory, "byte-library");
  mkdirSync(byteProject);
  const byteExample = resolve(projectRoot, "examples/interop/c/z-bytes-export");
  for (const name of ["library.zs", "z.json"]) {
    writeFileSync(resolve(byteProject, name), readFileSync(resolve(byteExample, name), "utf8"));
  }
  const byteBuild = spawnSync(driver, ["build", byteProject, "--release"], {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  assert.equal(byteBuild.status, 0, byteBuild.stderr);
  const byteHeader = readFileSync(resolve(byteProject, "build/zbytes.h"), "utf8");
  assert.match(byteHeader, /byteCount\(const uint8_t \*bytes_data, uintptr_t bytes_length\)/);
  assert.doesNotMatch(byteHeader, /Z___z_Slice|__z_slice/);
  for (const cpp of [false, true]) {
    const consumer = resolve(byteProject, cpp ? "consumer-cpp" : "consumer");
    const built = spawnSync(cpp ? "clang++" : "clang", [
      "-x", cpp ? "c++" : "c", cpp ? "-std=c++20" : "-std=c11",
      "-Wall", "-Wextra", "-Werror", "-I", resolve(byteProject, "build"),
      resolve(byteExample, "consumer.c"), "-x", "none",
      resolve(byteProject, "build/libzbytes.a"), "-o", consumer,
    ], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(built.status, 0, built.stderr);
    const result = spawnSync(consumer, [], {
      encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL",
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, "4 bytes, sum 386; empty input accepted\n");
  }

  const invalidNativeExport = resolve(
    directory,
    "invalid-native-export.zs",
  );
  writeFileSync(
    invalidNativeExport,
    [
      "@abi(c)",
      "export function z_invalid(): String {",
      '  return "unsupported";',
      "}",
      "",
    ].join("\n"),
  );
  const invalidNativeExportCheck = spawnSync(
    driver,
    ["check", invalidNativeExport],
    { encoding: "utf8" },
  );
  assert.equal(invalidNativeExportCheck.status, 1);
  assert.match(
    invalidNativeExportCheck.stderr,
    /C export return type "String" is unsupported/,
  );

  const nativeLoweringBoundaries = [
    {
      name: "async-scope",
      source: [
        "async function main(): i32 {",
        "  async scope {}",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      line: 2,
      column: 3,
      marker: "^^^^^",
      code: "Z0700",
      summary: "async scope is not executable in the native compiler yet",
    },
    {
      name: "loop-expression",
      source: [
        "function main(): i32 {",
        "  const values = Array<i32>(42);",
        "  return for (const value of values) { select value - 42; } else { select 0; };",
        "}",
        "",
      ].join("\n"),
      line: 3,
      column: 10,
      marker: "^^^",
      code: "Z1000",
      summary: "a value-producing for loop is not executable here in the native compiler yet; bind it with `const` or `let` first",
    },
    {
      name: "if-expression",
      source: [
        "function main(): i32 {",
        "  let selected = 0;",
        "  selected = if (true) { select 42; } else { select 0; };",
        "  return selected - 42;",
        "}",
        "",
      ].join("\n"),
      line: 3,
      column: 14,
      marker: "^^",
      code: "Z1000",
      summary: "a value-producing if is not executable here in the native compiler yet; bind it with `const` or `let` first",
    },
    {
      name: "template-scalar-representation",
      source: [
        'import { console } from "std";',
        "function main(): i32 {",
        "  const value: f32 = 42;",
        "  console.log(`value ${value}`);",
        "  return 0;",
        "}",
        "",
      ].join("\n"),
      line: 4,
      column: 24,
      marker: "^^^^^",
      code: "Z1000",
      summary: 'template interpolation of "f32" is not executable in the native compiler yet; supported native interpolation types are String (owned or viewed), cstring, boolean, all integer types, f64, and non-null NSString',
    },
  ] as const;
  for (const boundary of nativeLoweringBoundaries) {
    const input = resolve(directory, `native-lowering-${boundary.name}.zs`);
    writeFileSync(input, boundary.source);
    assert.doesNotThrow(
      () => check(boundary.source, input),
      `${boundary.name} must remain valid Z`,
    );
    const checking = spawnSync(driver, ["check", input], { encoding: "utf8" });
    assert.equal(checking.status, 1, `${boundary.name}\n${checking.stderr}`);
    assert.ok(
      checking.stderr.includes(
        `${input}:${boundary.line}:${boundary.column}: error[${boundary.code}]: ${boundary.summary}`,
      ),
      checking.stderr,
    );
    assert.ok(
      checking.stderr.includes(
        `${boundary.line} | ${boundary.source.split("\n")[boundary.line - 1]}`,
      ),
    );
    assert.ok(checking.stderr.includes(`${boundary.marker} ${boundary.summary}`));
    assert.doesNotMatch(checking.stderr, /against \d+ local aggregate/);

  }

  const nativeStructSpread = spawnSync(
    driver,
    [
      "check",
      resolve(projectRoot, "tests/fixtures/self-host-emit-struct-spread.zs"),
    ],
    { encoding: "utf8" },
  );
  assert.equal(nativeStructSpread.status, 0, nativeStructSpread.stderr);

  for (const positiveControl of [
    "tests/fixtures/self-host-emit-control-flow.zs",
    "tests/fixtures/self-host-emit-thread-main-if.zs",
    "tests/fixtures/self-host-emit-enum.zs",
    "tests/fixtures/self-host-emit-thread-task.zs",
    "tests/fixtures/self-host-emit-mutex-field.zs",
    "tests/fixtures/self-host-emit-mutex-owned-result.zs",
    "tests/fixtures/self-host-emit-mutex-owned-capture.zs",
  ]) {
    const positive = spawnSync(
      driver,
      ["check", resolve(projectRoot, positiveControl)],
      { encoding: "utf8" },
    );
    assert.equal(positive.status, 0, `${positiveControl}\n${positive.stderr}`);
  }

  for (const [name, body] of [
    ["borrow", "state.withLock((in value): String => move request);"],
    ["moved", "state.withLock(move (in value): String => move request); return i32(request.byteLength);"],
    ["twice", "state.withLock(move (in value): void => { consume(move request); consume(move request); });"],
  ]) {
    const file = resolve(directory, `mutex-capture-${name}.zs`);
    writeFileSync(file, `
      import { Mutex } from "std/sync";
      function consume(value: String): void {}
      function main(): i32 {
        const state = Mutex(0);
        const request: String = "owned";
        ${body}
        return 0;
      }
    `);
    const rejected = spawnSync(driver, ["check", file], {
      encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL",
    });
    assert.equal(rejected.status, 1, `${name}: ${rejected.stderr}`);
    assert.match(rejected.stderr, /borrowed|moved/);
  }

  const runtimeCollisionProject = resolve(directory, "runtime-collision");
  mkdirSync(runtimeCollisionProject);
  writeFileSync(
    resolve(runtimeCollisionProject, "library.zs"),
    "@abi(c)\nexport function runtime_collision_runtime_is_main_thread(): i32 { return 0; }\n",
  );
  writeFileSync(
    resolve(runtimeCollisionProject, "z.json"),
    JSON.stringify({
      target: {
        kind: "static-library",
        name: "runtime-collision",
        entry: "library.zs",
      },
    }),
  );
  const runtimeCollisionBuild = spawnSync(
    driver,
    ["build", runtimeCollisionProject],
    { encoding: "utf8" },
  );
  assert.equal(runtimeCollisionBuild.status, 1);
  assert.match(
    runtimeCollisionBuild.stderr,
    /collides with the generated runtime contract for target "runtime-collision"/,
  );

  const moduleOnlySource = resolve(
    projectRoot,
    "examples/language/modules/geometry.zs",
  );
  const moduleChecking = spawnSync(
    driver,
    ["check", moduleOnlySource],
    { encoding: "utf8" },
  );
  assert.equal(moduleChecking.status, 0, moduleChecking.stderr);
  const moduleEmission = spawnSync(
    driver,
    ["emit", moduleOnlySource, resolve(directory, "module.c")],
    { encoding: "utf8" },
  );
  assert.equal(moduleEmission.status, 1);
  assert.match(moduleEmission.stderr, /program must declare `function main\(\): i32`/);

  const invalidMain = resolve(directory, "invalid-main.zs");
  writeFileSync(invalidMain, "function main(value: i32): i32 { return value; }");
  const invalidMainCheck = spawnSync(
    driver,
    ["check", invalidMain],
    { encoding: "utf8" },
  );
  assert.equal(invalidMainCheck.status, 1);
  assert.match(invalidMainCheck.stderr, /`main` must have signature `function main\(\): i32`/);

  const invalidSyntax = resolve(directory, "invalid-syntax.zs");
  writeFileSync(
    invalidSyntax,
    "function main(): i32 {\n  const answer = ;\n  return answer;\n}\n",
  );
  const invalidSyntaxCheck = spawnSync(
    driver,
    ["check", invalidSyntax],
    { encoding: "utf8" },
  );
  assert.equal(invalidSyntaxCheck.status, 1);
  assert.match(
    invalidSyntaxCheck.stderr,
    /:2:18: error: expected a variable initializer\n2 \|   const answer = ;\n  \|                  \^/,
  );

  const invalidName = resolve(directory, "invalid-name.zs");
  writeFileSync(
    invalidName,
    "function main(): i32 {\n  return missing;\n}\n",
  );
  const invalidNameCheck = spawnSync(
    driver,
    ["check", invalidName],
    { encoding: "utf8" },
  );
  assert.equal(invalidNameCheck.status, 1);
  assert.match(
    invalidNameCheck.stderr,
    /:2:10: error: unknown name missing\n2 \|   return missing;\n  \|          \^/,
  );

  const foreignImport = resolve(directory, "foreign-import.zs");
  writeFileSync(
    foreignImport,
    'import native from "stdint.h";\nfunction main(): i32 { return 0; }\n',
  );
  const foreignImportCheck = spawnSync(
    driver,
    ["check", foreignImport],
    { encoding: "utf8" },
  );
  assert.equal(foreignImportCheck.status, 0, foreignImportCheck.stderr);
  assert.match(foreignImportCheck.stdout, /checked 1 Z modules/);

  const uncontractedHeader = resolve(directory, "uncontracted.h");
  writeFileSync(
    uncontractedHeader,
    [
      "int z_uncontracted_status(void);",
      "void *z_uncontracted_pointer(void);",
      "",
    ].join("\n"),
  );
  const uncontractedUse = resolve(directory, "uncontracted-use.zs");
  writeFileSync(
    uncontractedUse,
    [
      'import native from "./uncontracted.h";',
      "function main(): i32 {",
      "  return native.z_uncontracted_status();",
      "}",
      "",
    ].join("\n"),
  );
  const uncontractedUseCheck = spawnSync(
    driver,
    ["check", uncontractedUse],
    { encoding: "utf8" },
  );
  assert.equal(
    uncontractedUseCheck.status,
    0,
    uncontractedUseCheck.stderr,
  );

  const uncontractedPointerUse = resolve(
    directory,
    "uncontracted-pointer-use.zs",
  );
  writeFileSync(
    uncontractedPointerUse,
    [
      'import native from "./uncontracted.h";',
      "function main(): i32 {",
      "  const pointer = native.z_uncontracted_pointer();",
      "  return pointer == null ? 1 : 0;",
      "}",
      "",
    ].join("\n"),
  );
  const uncontractedPointerUseCheck = spawnSync(
    driver,
    ["check", uncontractedPointerUse],
    { encoding: "utf8" },
  );
  assert.equal(uncontractedPointerUseCheck.status, 1);
  assert.match(
    uncontractedPointerUseCheck.stderr,
    /native contract for "\.\/uncontracted\.h" has no checked function "z_uncontracted_pointer"/,
  );
}, 300_000);

test("builds and caches a foreign-header project through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const foreignProject = resolve(directory, "foreign-project");
  mkdirSync(foreignProject, { recursive: true });
  const foreignProjectSource = resolve(foreignProject, "main.zs");
  const foreignProjectHeader = resolve(
    foreignProject,
    "foreign-functions-only.h",
  );
  const foreignProjectContract = `${foreignProjectHeader}.zd`;
  const foreignProjectImplementation = resolve(
    foreignProject,
    "foreign-functions-only.c",
  );
  const foreignProjectDependency = resolve(
    foreignProject,
    "foreign-dependency.h",
  );
  writeFileSync(
    foreignProjectSource,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-call-input.zs",
      ),
      "utf8",
    ).replaceAll(
      '"foreign-functions-only.h"',
      '"./foreign-functions-only.h"',
    ),
  );
  writeFileSync(
    foreignProjectHeader,
    '#include "foreign-dependency.h"\n'
      + "typedef struct ZForeignUnusedRecord { Z_FOREIGN_INT value; } ZForeignUnusedRecord;\n"
      + readFileSync(
        resolve(projectRoot, "tests/fixtures/foreign-functions-only.h"),
        "utf8",
      ).replace(/\bint\b/g, "Z_FOREIGN_INT"),
  );
  writeFileSync(foreignProjectDependency, "#define Z_FOREIGN_INT int\n");
  writeFileSync(
    foreignProjectContract,
    readFileSync(
      resolve(projectRoot, "tests/fixtures/foreign-functions-only.h.zd"),
      "utf8",
    ),
  );
  writeFileSync(
    foreignProjectImplementation,
    readFileSync(
      resolve(projectRoot, "tests/fixtures/foreign-functions-only.c"),
      "utf8",
    ),
  );
  const foreignObject = resolve(foreignProject, "foreign-functions-only.o");
  const foreignArchive = resolve(foreignProject, "libzforeignfixture.a");
  const foreignObjectCompilation = spawnSync(
    "clang",
    ["-c", foreignProjectImplementation, "-o", foreignObject],
    { encoding: "utf8" },
  );
  assert.equal(
    foreignObjectCompilation.status,
    0,
    foreignObjectCompilation.stderr,
  );
  const foreignArchiving = spawnSync(
    "ar",
    ["rcs", foreignArchive, foreignObject],
    { encoding: "utf8" },
  );
  assert.equal(foreignArchiving.status, 0, foreignArchiving.stderr);
  writeFileSync(
    resolve(foreignProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-project",
        entry: "main.zs",
        includeDirectories: ["."],
        link: {
          directories: ["."],
          libraries: ["zforeignfixture"],
        },
      },
    }, null, 2)}\n`,
  );
  const foreignProjectCheck = spawnSync(
    driver,
    ["check", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(foreignProjectCheck.status, 0, foreignProjectCheck.stderr);
  assert.match(foreignProjectCheck.stdout, /checked 1 Z modules/);
  assert.equal(existsSync(`${foreignProjectContract}.zfdcl`), false);
  // A member of a header namespace that the header's contract does not have
  // (a float macro) is refused at check instead of being emitted as written.
  // An integer macro is a value. Its own directory: the cache checks below
  // count this project's contracts.
  const macroProject = resolve(directory, "foreign-macro-project");
  mkdirSync(macroProject);
  writeFileSync(
    resolve(macroProject, "macros.h"),
    "#include <math.h>\n#define Z_UNDEFINED NAN\n#define Z_LIMIT 7\nstatic inline float z_identity(float value) { return value; }\n",
  );
  const macroSource = resolve(macroProject, "macros.zs");
  writeFileSync(macroSource, [
    'import native from "macros.h";',
    "function main(): i32 {",
    "  const value = native.z_identity(native.Z_UNDEFINED);",
    "  if (value == value) return 1;",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const floatMacroCheck = spawnSync(driver, ["check", macroSource], { encoding: "utf8" });
  assert.equal(floatMacroCheck.status, 1, floatMacroCheck.stderr);
  assert.ok(floatMacroCheck.stderr.includes(
    `${macroSource}:3:42: error: native contract for "macros.h" has no checked value "Z_UNDEFINED"`,
  ), floatMacroCheck.stderr);
  writeFileSync(macroSource, [
    'import native from "macros.h";',
    "function main(): i32 {",
    "  return native.Z_LIMIT - 7;",
    "}",
    "",
  ].join("\n"));
  const integerMacroCheck = spawnSync(driver, ["check", macroSource], { encoding: "utf8" });
  assert.equal(integerMacroCheck.status, 0, integerMacroCheck.stderr);
  // A completion handler's `_Nullable_result` (WebKit's WK_NULLABLE_RESULT)
  // may be nil. It used to be imported as a non-null object.
  const nullableResultProject = resolve(directory, "foreign-nullable-result-project");
  mkdirSync(nullableResultProject);
  writeFileSync(
    resolve(nullableResultProject, "result.h"),
    "@interface ZResultOwner\n- (void)fetch:(void (^ _Nonnull)(id _Nullable_result value))completionHandler;\n@end\n",
  );
  const nullableResultSource = resolve(nullableResultProject, "main.zs");
  for (const [kept, message] of [
    ["objc.Object | null", ""],
    ["objc.Object", ":4:60: error: expected objc.Object, found objc.Object | null"],
  ] as const) {
    writeFileSync(nullableResultSource, [
      'import native from "result.h";',
      'import objc from "std/objc";',
      "function use(owner: native.ZResultOwner): void {",
      `  owner.fetch((value): void => { const kept: ${kept} = value; });`,
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const check = spawnSync(driver, ["check", nullableResultSource], { encoding: "utf8" });
    assert.equal(check.status, message === "" ? 0 : 1, `${kept}: ${check.stderr}`);
    assert.ok(check.stderr.includes(message === "" ? "" : `${nullableResultSource}${message}`), `${kept}: ${check.stderr}`);
  }

  const externalProject = resolve(directory, "external-foreign-project");
  const externalShared = resolve(directory, "external-foreign-shared");
  mkdirSync(externalProject);
  mkdirSync(externalShared);
  writeFileSync(
    resolve(externalProject, "main.zs"),
    [
      'import { externalAdd } from "../external-foreign-shared/helper.zs";',
      "function main(): i32 { return externalAdd(20, 22) - 42; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(externalShared, "helper.zs"),
    [
      'import native from "foreign-functions-only.h";',
      "export function externalAdd(left: i32, right: i32): i32 {",
      "  return native.z_foreign_add(left, right);",
      "}",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(externalProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "external-foreign-project",
        entry: "main.zs",
        includeDirectories: ["../foreign-project"],
      },
    }, null, 2)}\n`,
  );
  const externalForeignCheck = spawnSync(
    driver,
    ["check", externalProject],
    { encoding: "utf8" },
  );
  assert.equal(
    externalForeignCheck.status,
    0,
    externalForeignCheck.stderr,
  );
  assert.match(externalForeignCheck.stdout, /checked 2 Z modules/);

  const foreignCacheDirectory = resolve(
    foreignProject,
    ".z-cache/foreign",
  );
  const cachedForeignArtifacts = readdirSync(foreignCacheDirectory)
    .filter((entry) => entry.endsWith(".zfdcl"));
  assert.equal(cachedForeignArtifacts.length, 1);
  const cachedForeignArtifact = resolve(
    foreignCacheDirectory,
    cachedForeignArtifacts[0],
  );
  const cachedForeignMetadata = `${cachedForeignArtifact}.meta`;
  assert.equal(existsSync(cachedForeignMetadata), true);
  utimesSync(cachedForeignArtifact, 0, 0);
  utimesSync(cachedForeignMetadata, 0, 0);
  const cachedForeignCheck = spawnSync(
    driver,
    ["check", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(cachedForeignCheck.status, 0, cachedForeignCheck.stderr);
  assert.equal(statSync(cachedForeignArtifact).mtimeMs, 0);
  assert.equal(statSync(cachedForeignMetadata).mtimeMs, 0);

  writeFileSync(
    foreignProjectDependency,
    "#define Z_FOREIGN_INT signed int\n",
  );
  const invalidatedForeignCheck = spawnSync(
    driver,
    ["check", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    invalidatedForeignCheck.status,
    0,
    invalidatedForeignCheck.stderr,
  );
  assert.ok(statSync(cachedForeignArtifact).mtimeMs > 0);
  assert.ok(statSync(cachedForeignMetadata).mtimeMs > 0);

  const additionalIncludeDirectory = resolve(
    foreignProject,
    "additional-include",
  );
  mkdirSync(additionalIncludeDirectory);
  writeFileSync(
    resolve(foreignProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-project",
        entry: "main.zs",
        includeDirectories: [".", "additional-include"],
        link: {
          directories: ["."],
          libraries: ["zforeignfixture"],
        },
      },
    }, null, 2)}\n`,
  );
  const targetChangedForeignCheck = spawnSync(
    driver,
    ["check", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    targetChangedForeignCheck.status,
    0,
    targetChangedForeignCheck.stderr,
  );
  assert.equal(
    readdirSync(foreignCacheDirectory)
      .filter((entry) => entry.endsWith(".zfdcl"))
      .length,
    2,
  );
  const firstForeignRun = spawnSync(
    driver,
    ["run", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(firstForeignRun.status, 42, firstForeignRun.stderr);
  assert.match(firstForeignRun.stdout, /compiled 1 Z modules/);
  const cachedForeignApplication = resolve(
    foreignProject,
    ".z-cache/run/program",
  );
  utimesSync(cachedForeignApplication, 0, 0);
  const cachedForeignRun = spawnSync(
    driver,
    ["run", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(cachedForeignRun.status, 42, cachedForeignRun.stderr);
  assert.match(
    cachedForeignRun.stdout,
    /cache hit: reused .*\.z-cache\/run\/program/,
  );
  assert.equal(statSync(cachedForeignApplication).mtimeMs, 0);

  writeFileSync(
    foreignProjectImplementation,
    `${readFileSync(foreignProjectImplementation, "utf8")}\nint z_foreign_cache_marker(void) { return 1; }\n`,
  );
  const changedForeignObjectCompilation = spawnSync(
    "clang",
    ["-c", foreignProjectImplementation, "-o", foreignObject],
    { encoding: "utf8" },
  );
  assert.equal(
    changedForeignObjectCompilation.status,
    0,
    changedForeignObjectCompilation.stderr,
  );
  const changedForeignArchiving = spawnSync(
    "ar",
    ["rcs", foreignArchive, foreignObject],
    { encoding: "utf8" },
  );
  assert.equal(
    changedForeignArchiving.status,
    0,
    changedForeignArchiving.stderr,
  );
  const libraryInvalidatedForeignRun = spawnSync(
    driver,
    ["run", foreignProjectSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    libraryInvalidatedForeignRun.status,
    42,
    libraryInvalidatedForeignRun.stderr,
  );
  assert.match(
    libraryInvalidatedForeignRun.stdout,
    /compiled 1 Z modules/,
  );
  assert.ok(statSync(cachedForeignApplication).mtimeMs > 0);

  const firstForeignBuild = spawnSync(
    driver,
    ["build", foreignProject],
    { encoding: "utf8" },
  );
  assert.equal(firstForeignBuild.status, 0, firstForeignBuild.stderr);
  assert.match(firstForeignBuild.stdout, /build\/foreign-project/);
  const builtForeignApplication = resolve(
    foreignProject,
    "build/foreign-project",
  );
  utimesSync(builtForeignApplication, 0, 0);
  const cachedForeignBuild = spawnSync(
    driver,
    ["build", foreignProject],
    { encoding: "utf8" },
  );
  assert.equal(cachedForeignBuild.status, 0, cachedForeignBuild.stderr);
  assert.match(
    cachedForeignBuild.stdout,
    /cache hit: reused build\/foreign-project/,
  );
  assert.equal(statSync(builtForeignApplication).mtimeMs, 0);

  writeFileSync(
    foreignProjectDependency,
    `${readFileSync(foreignProjectDependency, "utf8")}\n`,
  );
  const headerInvalidatedForeignBuild = spawnSync(
    driver,
    ["build", foreignProject],
    { encoding: "utf8" },
  );
  assert.equal(
    headerInvalidatedForeignBuild.status,
    0,
    headerInvalidatedForeignBuild.stderr,
  );
  assert.doesNotMatch(headerInvalidatedForeignBuild.stdout, /cache hit:/);
  assert.ok(statSync(builtForeignApplication).mtimeMs > 0);

  const foreignApplication = resolve(directory, "foreign-application-native");
  const foreignBuild = spawnSync(
    driver,
    ["build", foreignProjectSource, foreignApplication],
    {
      encoding: "utf8",
    },
  );
  assert.equal(foreignBuild.status, 0, foreignBuild.stderr);
  assert.match(foreignBuild.stdout, /compiled 1 Z modules/);
  const foreignExecution = spawnSync(
    foreignApplication,
    [],
    { encoding: "utf8" },
  );
  assert.equal(foreignExecution.status, 42, foreignExecution.stderr);
}, 300_000);

// The TypeScript reader takes these for the first class they name: a pointer that
// a method fills, any other pointer to an object, a block that Z has no type
// for, one that a comma in `NSDictionary<K, V>` cuts in two, and a C type that
// is an object.
const notItsClass = new RegExp([
  "__z_objc:(?:error|filled):",
  "__bridge",
  "__(?:unsafe_unretained|strong) \\*(?: _Nullable| _Nonnull)?0{16}",
  "\\([*^].*\\)0{16}",
  "\\([*^].*<[^<>()]*,[^<>()]*>.*\\)[0-9a-f]{16}\\(argument1: ",
].join("|"));

// Checks that the compiler reads each header as the TypeScript reader does, and
// returns the path of the module in `project` that imports them.
function assertReadersAgree(driver: string, project: string, headers: readonly string[]): string {
  const source = resolve(project, "main.zs");
  const program = `${headers.map((header, index) => `import header${index} from "${header}";`).join("\n")}\nfunction main(): i32 { return 0; }\n`;
  writeFileSync(source, program);
  const result = spawnSync(driver, ["check", source], {
    encoding: "utf8",
    env: { ...process.env, Z_CACHE_DIR: "off" },
  });
  assert.equal(result.status, 0, result.stderr);
  const foreign = resolve(project, ".z-cache/foreign");
  // Windows spells a path either way, and only the length is recorded.
  // Only the native reader says that a function returns a named `void *`, and
  // keeps wide characters from looking like the numbers they are.
  // Only the native reader says that a field's pointer is never null: its type
  // follows two numbers and its name, each text after its length in 16 digits.
  const plainField = (line: string) => {
    const type = 49 + Number.parseInt(line.slice(33, 49), 16);
    const length = Number.parseInt(line.slice(type, type + 16), 16);
    const written = line.slice(type + 16, type + 16 + length);
    if (!written.endsWith(" _Nonnull")) return line;
    const plain = written.slice(0, -" _Nonnull".length);
    return `${line.slice(0, type)}${plain.length.toString(16).padStart(16, "0")}${plain}${line.slice(type + 16 + length)}`;
  };
  const spelled = (text: string) => text.replaceAll("\\", "/")
    .replace(/^D.*/gm, plainField)
    .replace(/^(O.*)1000000000000000(?:6void \*|cconst void \*)/gm, (_, line: string) => `${line}0`)
    .replace(/^(P.*)10{14}(?:0bconst int \*|16const unsigned short \*|0fconst wchar_t \*)$/gm, (_, line: string) => `${line}0`);
  const read = new Map(readdirSync(foreign).filter((name) => name.endsWith(".zfdcl")).map((name) => {
    // Only the native reader says which classes any thread may use.
    const text = spelled(readFileSync(resolve(foreign, name), "utf8"))
      .replace(/^(I.*)10{15}3any/gm, (_, line: string) => `${line}0`);
    return [/(header\d+)\./.exec(text)?.[1], text];
  }));
  assert.equal(read.size, headers.length);
  // A constant or a class: its number, and its name after the name's length,
  // both in 16 digits.
  const named = (line: string) => /^[CI]/.test(line)
    ? line[0] + line.slice(33, 33 + Number.parseInt(line.slice(17, 33), 16))
    : "";
  // Only the native reader has the structs that C names by their typedef alone.
  // Each line about a type starts with its number, and they move the later ones.
  const typedefStructs = new Set<string>();
  const typeName = (line: string) => {
    const name = 33 + Number.parseInt(line.slice(17, 33), 16);
    return line.slice(name + 16, name + 16 + Number.parseInt(line.slice(name, name + 16), 16));
  };
  const sharedTypes = (text: string, expected: string) => {
    const known = new Set(expected.split("\n").filter((line) => line.startsWith("T")).map(typeName));
    const numbers = new Map<string, string>();
    return text.split("\n").flatMap((line) => {
      if (!/^[TDXYU]/.test(line)) return [line];
      if (line.startsWith("T")) {
        if (known.has(typeName(line))) numbers.set(line.slice(1, 17), numbers.size.toString(16).padStart(16, "0"));
        else typedefStructs.add(typeName(line));
      }
      const number = numbers.get(line.slice(1, 17));
      return number === undefined ? [] : [`${line[0]}${number}${line.slice(17)}`];
    });
  };
  // Only the native reader sees which system an `API_AVAILABLE` on the line
  // before a declaration names. It must have the other's marks too. Each names
  // its owner, then its place among the marks. The owner's line ends in how
  // many it has, a method's in three flags more, and a class's in its marks.
  const textEnd = (line: string, at: number) => at + 16 + Number.parseInt(line.slice(at, at + 16), 16);
  const optionalEnd = (line: string, at: number) => line[at] === "1" ? textEnd(line, at + 1) : at + 1;
  const withoutMarks = (lines: readonly string[]) => {
    const marks = new Set<string>();
    const kept = lines.flatMap((line) => {
      if (/^[AUVW]/.test(line)) {
        const place = line[0] === "V" ? textEnd(line, 1) + 32 : 33;
        marks.add(`${line.slice(0, place)} ${line.slice(place + 16)}`);
        return [];
      }
      if (line[0] === "I") {
        const names = textEnd(line, textEnd(line, textEnd(line, 17)));
        const thread = optionalEnd(line, optionalEnd(line, names) + 1) + 48;
        return [line.slice(0, optionalEnd(line, thread) + 32)];
      }
      return [/^[ORX]/.test(line) ? line.slice(0, -16) : line[0] === "J" ? line.slice(0, -19) : line];
    });
    return { lines: kept, marks };
  };
  // Only the native reader has the constants that are C objects, such as
  // `kCFNull`, and the names of their types. They move the later numbers.
  const shared = (text: string, expected: string) => {
    const known = new Set(expected.split("\n").map(named));
    const count = new Map<string, number>();
    return sharedTypes(text, expected).filter((line) => known.has(named(line))).map((line) => {
      if (!named(line)) return line;
      const index = count.get(line[0]) ?? 0;
      count.set(line[0], index + 1);
      return `${line[0]}${index.toString(16).padStart(16, "0")}${line.slice(17)}`;
    });
  };
  for (const declaration of moduleImports(program, source)) {
    const stream = spelled(resolveForeignFunctionDeclarationStream(declaration, source));
    const { lines: expected, marks } = withoutMarks(stream.split("\n"));
    const { lines, marks: read_ } = withoutMarks(shared(read.get(declaration.moduleName) ?? "", stream));
    assert.deepEqual([...marks].filter((mark) => !read_.has(mark)).slice(0, 5), [], declaration.header);
    const line = expected.findIndex((text, index) => text !== lines[index] && !notItsClass.test(lines[index] ?? "")
      && ![...typedefStructs].some((name) => lines[index]?.includes(`.${name}`)));
    if (line < 0 && lines.length === expected.length) continue;
    assert.fail(`${declaration.header} line ${line + 1}: expected ${expected[line]}, read ${lines[line]}`);
  }
  assert.deepEqual(readdirSync(foreign).filter((name) => /^\.staged|\.errors$|\.make$/.test(name)), []);
  return source;
}

test("reads C headers as the TypeScript reader does", () => {
  const { directory, driver } = standaloneDriver();
  mkdirSync(resolve(directory, "c-reader-project"));
  // The driver records real paths, and the temporary directory is a link.
  const project = realpathSync(resolve(directory, "c-reader-project"));
  writeFileSync(resolve(project, "included.h"), "typedef unsigned int z_flags;\n#define Z_FROM_INCLUDE 9\n");
  writeFileSync(resolve(project, "forms.h"), `#include "included.h"
#include <stddef.h>
#include <stdint.h>
typedef struct ZOpaque ZOpaque;
typedef struct ZPoint { int32_t x, y; } ZPoint;
typedef struct { ZPoint origin; const char *title; double size[2]; } ZShape;
typedef union ZValue { int32_t number; float real; ZPoint point; } ZValue;
typedef enum ZColor { Z_RED = 3, Z_GREEN, Z_BLUE = -1 } ZColor;
enum ZNamed { Z_NAMED_ONE = 1, Z_NAMED_BIG = 0x7fffffff };
enum { Z_ANONYMOUS = 5 };
typedef int (*z_visit)(const ZPoint *point, void *context);
typedef void (*z_release)(void *context);
typedef z_flags z_more_flags;
extern int z_counter;
ZOpaque *z_open(const char *name, z_more_flags flags);
const ZOpaque *_Nullable z_find(ZOpaque *_Nonnull owner, size_t index);
typedef char z_text;
typedef struct ZLabel { const z_text *text; } ZLabel;
const z_text *z_name(ZOpaque *_Nullable value, const z_text *fallback);
void z_close(ZOpaque *value);
int z_each(ZOpaque *value, z_visit visit, void *context, z_release release);
void z_sort(void *items, size_t count, int (*compare)(const void *, const void *));
ZShape z_shape(ZPoint origin, ZColor color, enum ZNamed named);
int z_print(const char *format, ...);
unsigned long long z_wide(long value, unsigned char byte, int8_t small, uint64_t large, _Bool flag);
void z_out(int32_t *number, char buffer[16], const uint8_t *restrict bytes);
static inline int z_inline(int value) { return value + 1; }
#define API_AVAILABLE(...)
#define Z_MARKED(count)
int z_since(int value) API_AVAILABLE(macos(10.10), ios(8.0));
int z_since_marked(int value) API_AVAILABLE(macos(10.10), ios(8.0)) Z_MARKED(2);
#define Z_DECIMAL 42
#define Z_HEX 0xFFFFFFFF
#define Z_OCTAL 0755
#define Z_UNSIGNED 7u
#define Z_LONG 7L
#define Z_LONG_LONG 9223372036854775807LL
#define Z_LARGEST 18446744073709551615ULL
#define Z_TOO_LARGE 18446744073709551616
#define Z_NEGATIVE (-12)
#define Z_EXPRESSION ((1 << 4) | Z_DECIMAL % 5 ^ ~0 & 0xF0)
#define Z_SHIFTED (-9 >> 1)
#define Z_DIVIDED (-9 / 2 - -9 % 2)
#define Z_BY_ZERO (1 / 0)
#define Z_OVERFLOW (0xFFFFFFFFFFFFFFFF * 2)
#define Z_ITSELF (Z_ITSELF + 1)
#define Z_CAST ((z_flags)3)
#define Z_NOT_A_NUMBER "text"
#define Z_FLOAT 1.5
#define Z_CALL(value) ((value) + 1)
#define Z_SPLIT \\
  (Z_DECIMAL + \\
   1)
#define Z_AGAIN 1
#undef Z_AGAIN
#define Z_AGAIN 2
#define Z_RED_COPY Z_RED
`);
  // Not UTF-8: a Latin-1 copyright sign, and half a character.
  writeFileSync(resolve(project, "old.h"), Buffer.from(
    '#define Z_NOTICE "\xa9 1995"\n#define Z_HALF "\xe2\x82"\n#define Z_AFTER 4\ntypedef struct ZOld { int size; } ZOld;\n'
      + '/* \xa9 */ int z_after(int count) __attribute__((deprecated("\xa9")));\n',
    "latin1",
  ));
  writeFileSync(resolve(project, "accents.h"), `/* “quoted” */ int z_quoted(int naïf, const char *é);
int z_café(void) __attribute__((deprecated("usé")));
#define Z_EURO /* € */ 4
#define Z_EUROS (4 € 4)
typedef struct ZAccent { int size; /* é */ int width; } ZAccent;
`);
  const headers = [
    "./forms.h",
    "./old.h",
    "./accents.h",
    ...["foreign-functions-only.h", "native-callback-shared-handles.h", "native-typedef-handles.h", "native-union.h", "value-resource.h"].map(
      (name) => resolve(projectRoot, "tests/fixtures", name).replaceAll("\\", "/"),
    ),
    "stdio.h",
    "stdlib.h",
    "math.h",
    ...(process.platform === "win32" ? [] : ["sys/stat.h", "pthread.h"]),
  ];
  const source = assertReadersAgree(driver, project, headers);

  const accentedProject = resolve(directory, "c-reader-projet-é");
  mkdirSync(accentedProject);
  const accentedSource = resolve(accentedProject, "main.zs");
  writeFileSync(resolve(accentedProject, "café.h"), `typedef struct Naïve { int size; } Naïve;
typedef unsigned Größe;
enum Café { Z_UN = 1 };
#define Z_DEUX 2
int z_use(Naïve *value, Größe size, enum Café which, int (*visité)(Naïve *value, void *donnée), void *donnée);
`);
  writeFileSync(accentedSource, `import types from "./café.h";\nfunction main(): i32 { return types.Z_DEUX - types.Z_UN - 1; }\n`);
  const accented = spawnSync(driver, ["check", accentedSource], { encoding: "utf8" });
  assert.equal(accented.status, 0, accented.stderr);

  writeFileSync(source, 'import missing from "./missing.h";\nfunction main(): i32 { return 0; }\n');
  const missing = spawnSync(driver, ["check", source], { encoding: "utf8" });
  assert.equal(missing.status, 1);
  assert.match(missing.stderr, /main\.zs:1:1: error: could not import header "\.\/missing\.h": .*'\.\/missing\.h' file not found/);
  writeFileSync(resolve(project, "missing.h"), "int z_broken(;\n");
  const broken = spawnSync(driver, ["check", source], { encoding: "utf8" });
  assert.equal(broken.status, 1);
  assert.match(broken.stderr, /could not import header "\.\/missing\.h": .*missing\.h:1:14: error: expected parameter declarator/);
}, 300_000);

test("reads Objective-C headers as the TypeScript reader does", () => {
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  mkdirSync(resolve(directory, "objc-reader-project"));
  const project = realpathSync(resolve(directory, "objc-reader-project"));
  writeFileSync(resolve(project, "dock.h"), `#import <Foundation/Foundation.h>
/* “quoted”, before every offset that follows */
@class ZDock, ZElsewhere;
extern NSString * const ZDockName;
extern NSErrorDomain const ZDockDomain;
typedef void (^ZDockVisit)(ZDock *_Nonnull dock, NSInteger index);
typedef NS_ENUM(NSInteger, ZDockEdge) { ZDockEdgeLeft = 1, ZDockEdgeRight };
typedef struct ZDockSize { double width; id owner; } ZDockSize;

@protocol ZDockBase
- (void)base:(int)value;
@end
@protocol ZDockDelegate <NSObject, ZDockBase>
- (void)dock:(ZDock *_Nonnull)dock movedTo:(ZDockEdge)edge;
@property (nonatomic, readonly) int required;
@optional
- (BOOL)dockShouldMove:(ZDock *_Nonnull)dock API_AVAILABLE(macos(11.0));
@property (nonatomic) int optional;
@required
- (nullable id<NSCopying>)keyForDock:(nonnull ZDock *)dock;
@end

NS_ASSUME_NONNULL_BEGIN
API_AVAILABLE(macos(10.15), ios(13.0)) NS_SWIFT_UI_ACTOR
@interface ZDock<Item : id<NSCopying>> : NSObject <ZDockDelegate, NSCoding>
@property (nonatomic, weak, nullable) id<ZDockDelegate> delegate;
@property (nonatomic, copy, getter=isTitled, setter=changeTitle:) NSString *title;
@property (class, nonatomic, readonly, strong) ZDock *shared;
@property (nonatomic, assign) ZDockEdge edge API_DEPRECATED("use “side”", macos(10.15, 12.0));
@property (nonatomic, unsafe_unretained, nullable) Item item;
@property (null_resettable, copy) NSArray<NSString *> *names;
@property (nonatomic, copy, nullable) void (^changed)(int, NSString *_Nullable);
- (instancetype)initWithTitle:(NSString *)title edge:(ZDockEdge)edge NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
+ (nullable instancetype)dockNamed:(NSString *)name error:(NSError **)error;
- (void)visit:(void (NS_NOESCAPE ^)(ZDock *dock, BOOL last))block;
- (void)scan:(void (NS_NOESCAPE ^)(ZDock *dock, BOOL *stop))block;
- (void)visitAll:(ZDockVisit)visit then:(void (^_Nullable)(void))done;
- (void)load:(void (^)(NSDictionary<NSString *, id> *_Nullable values, NSError *_Nullable error))completion;
- (void)fetch:(void (^)(NSString *_Nullable value, NSError *_Nullable error))completion;
- (void)setTarget:(nullable id)target action:(nullable SEL)action;
- (void)take:(NS_RELEASES_ARGUMENT id)object;
- (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
- (void)close NS_REQUIRES_SUPER;
- (Class)itemClass;
- (ZDockSize)sizeFor:(const char *)name into:(ZDockSize *)size;
- (void)later:(int)value API_AVAILABLE(macos(11.0)) NS_SWIFT_NAME(later(_:));
@end
NS_ASSUME_NONNULL_END

@interface ZDock (Extra) <NSCopying>
- (void)extra;
@property (readonly) unsigned long long total;
@end
__attribute__((objc_subclassing_restricted))
@interface ZFinalDock : ZDock
- (void)fold __attribute__((objc_direct));
@end
`);
  assertReadersAgree(driver, project, [
    "./dock.h",
    ...["objc-blocks.h", "objc-selector.h", "objc-subclass.h", "executor-affinity.h"].map(
      (name) => resolve(projectRoot, "tests/fixtures", name),
    ),
    "Foundation/Foundation.h",
  ]);

  // A contract that disagrees with its class is reported where it's written.
  const contractSource = resolve(project, "contract.zs");
  writeFileSync(contractSource, 'import dock from "./dock.h";\nfunction main(): i32 { return 0; }\n');
  const once = "callback done { thread any; invoked once; }";
  for (const [contract, message] of [
    ["export function ZDock.visit(move block: _): _ { callback block { thread caller; invoked repeatedly; } }", null],
    ["export function ZDock.setTarget(in target: _, action: _): _;", null],
    ["@thread(main) export type ZDock;", null],
    ["export function ZDock.visit(move handler: _): _;",
      /dock\.h\.zd:2:17: error: declaration does not match an Objective-C method "ZDock\.visit" with parameters \(handler\)/],
    ["export function ZDock.visit(move block: _): _;", /2:34: error: Objective-C block parameter "block" requires a callback contract/],
    ["export function ZDock.visit(move block: _): _ { callback block { invoked repeatedly; } }",
      /2:58: error: Objective-C block "block" requires an explicit thread guarantee/],
    ["export function ZDock.visitAll(visit: _, done: _): _ { callback visit { thread any; invoked repeatedly; } }",
      /2:32: error: escaping Objective-C block "visit" requires move/],
    ["export function ZDock.fetch(move completion: _): _ { callback completion { thread any; invoked once; } async completion; }",
      /2:17: error: an async Objective-C projection currently supports zero or one callback value, found 2/],
    [`export function ZDock.later(value: _): _ { ${once} }`, /2:53: error: callback contract names unknown parameter "done" on "ZDock\.later"/],
    ["export function ZDock.later(move value: _): _;", /2:34: error: Objective-C parameter "value" cannot use move with native type "int"/],
    ["export function ZDock.sizeFor(in name: _, size: _): _ { project text: Slice<u8> { data name; length size; } }",
      /2:65: error: byte buffer "text" is on the Objective-C method "ZDock\.sizeFor"; only functions take byte buffers yet/],
    ["@thread(main) export type ZDocks;", /2:27: error: declaration names unknown foreign type "ZDocks"/],
  ] as const) {
    writeFileSync(resolve(project, "dock.h.zd"), `declare module "dock.h" {\n${contract}\n}\n`);
    const checked = spawnSync(driver, ["check", contractSource], { encoding: "utf8" });
    if (message === null) assert.equal(checked.status, 0, checked.stderr);
    else assert.match(checked.stderr, message);
  }
}, 300_000);

test("reads C++ headers as the TypeScript reader does", () => {
  const { directory, driver } = standaloneDriver();
  mkdirSync(resolve(directory, "cpp-reader-project"));
  const project = realpathSync(resolve(directory, "cpp-reader-project"));
  writeFileSync(resolve(project, "yard.hpp"), `#pragma once
#include <stddef.h>
#include <stdint.h>
typedef unsigned int yard_id;
typedef enum yard_color { YARD_RED, YARD_BLUE = 4 } yard_color;
typedef struct { float x, y; } yard_pair;
enum class Mode : uint8_t { fast, slow };
static const int yard_static = 5;
#define YARD_LIMIT 12
extern "C" int yard_c(int value);
struct Bare { int one; Bare *next; };
struct Empty {};
class Hidden { int secret; };

/* “quoted”, before every offset that follows */
namespace yard {
using Count = int;
typedef int Total;
struct Box { int width, height; };
struct Crate { Box box; Mode mode; Total total; yard_id id; Count count; };
struct Derived : Box { int depth; };
struct Outer { struct Inner { int deep; }; Inner inner; int top; };
class Session {
public:
  explicit Session(int id);
  Session(int id, const char *name);
  template <typename T> Session(T *value);
  Session(const Session &) = delete;
  Session &operator=(const Session &) = delete;
  Session(Session &&) noexcept;
  Session &operator=(Session &&) noexcept;
  ~Session();
  int id() const;
  int id();
  int lvalue() const &;
  int take() &&;
  int quick() const noexcept;
  void put(const Box &box);
  void put(Box box, int count = 4);
  void put(const int32_t value, size_t length);
  void format(const char *format, ...);
  void give(Session &&other);
  void look(const Session &other) const;
  void pointer(const Session *other);
  void array(int values[4]);
  Session &self();
  Box bounds() const;
  yard_color color() const;
  Mode mode() const;
  bool operator==(const Session &other) const;
  static int count();
  static Session open(int id);
  static int count(int);
  [[deprecated("use “open”")]] static Session make(int id);
  __attribute__((availability(macos, introduced = 12.0))) int modern() const;
  static const int limit = 3;
  struct Token { int value; };
  Token token() const;
  friend int peek(const Session &session);
protected:
  int guarded();
private:
  int secret();
public:
  int late();
};
class Copied {
public:
  Copied(int value);
  Copied(const Copied &);
  Copied &operator=(const Copied &);
  ~Copied();
  int value() const;
};
class Untold { public: Untold(); ~Untold(); };
int measure(const Box &box);
int measure(Box *box);
Box make(int width, int height);
void consume(Session &&session);
void each(void (*done)(int, Box), int value);
template <typename T> T identity(T value) { return value; }
inline double uses() { return identity(4.5) + identity(Total(2)); }
int variadic(const char *format, ...);
namespace deep {
struct Box { int only; };
int measure(Box box);
int measure(yard::Box box);
Count counted(Count count);
namespace { int anonymous(int a); }
}
inline namespace v2 { struct Versioned { int v; }; int version(Versioned value); }
}
namespace yard { int reopened(Box box); }
int yard_global(yard::Box box);
int yard_global(yard::deep::Box box);
`);
  const contract = (body: string) => `declare module "yard.hpp" {\n${body}\n}\n`;
  const session = "export type yard.Session {\n move;\n deinit;\n thread { transfer; deinit; }\n}";
  const copied = "@thread(main) export type yard.Copied {\n copy;\n deinit;\n}";
  writeFileSync(resolve(project, "yard.hpp.zd"), contract(`${session}\n${copied}`));
  // What Swift writes: a module's namespace, and helpers outside it. A static
  // method is a variable whose type has a call operator.
  writeFileSync(resolve(project, "ZShelf-Swift.hpp"), `namespace swift { class String; struct Helper { int no; }; int helper(int a); }
namespace ZShelf {
class Book;
namespace _impl { class _impl_Book { public: static int size(int a); }; }
class Book final {
public:
  ~Book();
  Book(const Book &);
  Book &operator=(const Book &);
  Book(Book &&) { }
  int pages() const;
  void turn(int by);
  static inline struct _impl_open { Book operator()(int pages) const; int value; } open;
private:
  Book();
};
struct Page { int number; };
int count(const Book &book);
}
`);
  const headers = [
    "./yard.hpp",
    "./ZShelf-Swift.hpp",
    ...["move-only.hpp", "document-lease.hpp"].map((name) => resolve(projectRoot, "tests/fixtures", name)),
  ];
  if (process.platform === "darwin") {
    writeFileSync(resolve(project, "mixed.hpp"), `#import <Foundation/Foundation.h>
namespace geo { struct Point { double x, y; }; typedef int Step; int measure(Point point); }
NS_ASSUME_NONNULL_BEGIN
@interface Pane : NSObject
@property (nonatomic) geo::Point origin;
- (instancetype)initWithPoint:(geo::Point)point NS_DESIGNATED_INITIALIZER;
- (void)move:(geo::Step)step to:(const geo::Point &)point;
- (void)take:(geo::Point &&)point;
- (void)run:(void (^)(geo::Point point))handler;
@end
NS_ASSUME_NONNULL_END
`);
    headers.push("./mixed.hpp");
  }
  assertReadersAgree(driver, project, headers);

  // A contract may only promise what the class can do.
  const contractSource = resolve(project, "contract.zs");
  writeFileSync(contractSource, 'import yard from "./yard.hpp";\nfunction main(): i32 { return 0; }\n');
  for (const [body, message] of [
    ["export type yard.Session { copy; deinit; }",
      /yard\.hpp\.zd:2:13: error: foreign type "yard\.Session" declares copy, but Clang cannot prove that capability\n2 \| export type yard\.Session/],
    [`${session}\nexport type yard.Copied { copy; move; deinit; }`, /yard\.hpp\.zd:7:13: error: foreign type "yard\.Copied" declares move/],
    ["export type yard.Untold { move; deinit; }", /2:13: error: foreign type "yard\.Untold" declares move/],
    ["export type yard.Nope { move; deinit; }", /2:13: error: declaration names unknown foreign value type "yard\.Nope"/],
  ] as const) {
    writeFileSync(resolve(project, "yard.hpp.zd"), contract(body));
    const checked = spawnSync(driver, ["check", contractSource], { encoding: "utf8" });
    assert.equal(checked.status, 1);
    assert.match(checked.stderr, message);
  }
}, 300_000);

// The next tests count how often a header is read, by putting a `clang` of
// their own on PATH. Only the first of the two runs that read a header has
// `-MF`: its file goes in `log`, and `before` is shell that then runs first.
function writeRecordingClang(path: string, log: string, before: string): void {
  const clang = spawnSync("which", ["clang"], { encoding: "utf8" }).stdout.trim();
  writeFileSync(
    path,
    `#!/bin/sh\nfor argument; do if [ "$previous" = -MF ]; then\nprintf '%s\\n' "$argument" >> ${JSON.stringify(log)}\n${before}\nfi; previous=$argument; done\n`
      + `exec ${JSON.stringify(clang)} "$@"\n`,
  );
  chmodSync(path, 0o755);
}

test("reuses a foreign-header contract across runs until a recorded input changes", () => {
  const { directory, driver } = standaloneDriver();
  // A driver of its own, which this test touches.
  const root = resolve(directory, "foreign-stamp");
  const bin = resolve(root, "bin");
  const pathTools = resolve(root, "path-tools");
  const clangTools = resolve(root, "clang-tools");
  const project = resolve(root, "project");
  const edited = resolve(root, "edited");
  for (const path of [bin, pathTools, clangTools, project, edited]) mkdirSync(path, { recursive: true });
  const localDriver = resolve(bin, "z");
  copyFileSync(driver, localDriver);
  chmodSync(localDriver, 0o755);
  cpSync(resolve(directory, "stdlib"), resolve(bin, "stdlib"), { recursive: true });
  const launchLog = resolve(root, "launches.log");
  // While this file exists, the next read edits the header it is about to read.
  const editFlag = resolve(root, "edit-during-run");
  writeRecordingClang(
    resolve(pathTools, "clang"),
    launchLog,
    `if [ -f ${JSON.stringify(editFlag)} ]; then rm ${JSON.stringify(editFlag)}; `
      + `printf 'int stamp_late(void);\\n' >> ${JSON.stringify(resolve(edited, "types.h"))}; fi`,
  );
  const launches = () => existsSync(launchLog) ? readFileSync(launchLog, "utf8").trim().split("\n") : [];
  // On a filesystem with coarse timestamps, an input written just before a
  // check could share the time the driver notes before reading the header,
  // which withholds the stamp.
  const past = new Date("2001-01-01T00:00:00Z");
  const settle = (...paths: string[]) => { for (const path of paths) utimesSync(path, past, past); };
  const writeSource = (projectDirectory: string, body: string) => writeFileSync(
    resolve(projectDirectory, "main.zs"),
    `import native from "./api.hpp";\nfunction main(): i32 { return ${body}; }\n`,
  );
  for (const projectDirectory of [project, edited]) {
    writeFileSync(resolve(projectDirectory, "types.h"), "#define STAMP_INT int\n");
    writeFileSync(resolve(projectDirectory, "api.hpp"), '#include "types.h"\nSTAMP_INT stamp_value(void);\n');
    writeSource(projectDirectory, "native.stamp_value()");
    writeFileSync(
      resolve(projectDirectory, "z.json"),
      `${JSON.stringify({ target: { name: "stamp", entry: "main.zs" } })}\n`,
    );
    settle(resolve(projectDirectory, "types.h"), resolve(projectDirectory, "api.hpp"));
  }
  settle(localDriver, resolve(pathTools, "clang"));
  const environment: Record<string, string | undefined> = {
    ...process.env,
    PATH: `${clangTools}${delimiter}${pathTools}${delimiter}${process.env.PATH ?? ""}`,
  };
  delete environment.SDKROOT;
  delete environment.DEVELOPER_DIR;
  const runCheck = (expectedLaunches: number, status = 0, projectDirectory = project) => {
    const result = spawnSync(
      localDriver,
      ["check", resolve(projectDirectory, "main.zs")],
      { encoding: "utf8", env: environment },
    );
    assert.equal(result.status, status, result.stderr);
    assert.equal(launches().length, expectedLaunches, launches().join(" "));
    return result;
  };
  const stampOf = (projectDirectory: string) => {
    const foreignDirectory = resolve(projectDirectory, ".z-cache/foreign");
    const artifacts = readdirSync(foreignDirectory).filter((entry) => entry.endsWith(".zfdcl"));
    assert.equal(artifacts.length, 1);
    assert.deepEqual(readdirSync(foreignDirectory).filter((entry) => entry.endsWith(".started")), []);
    return resolve(foreignDirectory, `${artifacts[0]}.stamp`);
  };

  runCheck(1);
  const stamp = stampOf(project);
  assert.ok(existsSync(stamp));
  // An unchanged project reuses the artifact without reading the header, even
  // when the module changes.
  runCheck(1);
  writeSource(project, "native.stamp_value() + native.stamp_extra()");
  assert.match(runCheck(1, 1).stderr, /stamp_extra/);

  // Only the included header changes; its new declaration is visible.
  writeFileSync(resolve(project, "types.h"), "#define STAMP_INT int\nint stamp_extra(void);\n");
  settle(resolve(project, "types.h"));
  runCheck(2);
  runCheck(2);

  // So does choosing another SDK, developer directory, or Clang.
  const darwin = process.platform === "darwin";
  environment.SDKROOT = darwin
    ? spawnSync("xcrun", ["--show-sdk-path"], { encoding: "utf8" }).stdout.trim()
    : "/";
  runCheck(3);
  runCheck(3);
  environment.DEVELOPER_DIR = darwin
    ? spawnSync("xcode-select", ["-p"], { encoding: "utf8" }).stdout.trim()
    : "/";
  runCheck(4);
  runCheck(4);
  const clangWrapper = resolve(clangTools, "clang");
  writeFileSync(clangWrapper, `#!/bin/sh\nexec ${JSON.stringify(resolve(pathTools, "clang"))} "$@"\n`);
  chmodSync(clangWrapper, 0o755);
  runCheck(5);
  runCheck(5);

  // And a touched compiler, which is what reads the header.
  const earlier = new Date("2000-01-01T00:00:00Z");
  utimesSync(localDriver, earlier, earlier);
  runCheck(6);
  runCheck(6);

  // A corrupt or missing stamp is a miss.
  writeFileSync(stamp, "corrupt\n");
  runCheck(7);
  assert.notEqual(readFileSync(stamp, "utf8"), "corrupt\n");
  rmSync(stamp);
  runCheck(8);
  assert.ok(existsSync(stamp));
  runCheck(8);

  // A header edited while it is read leaves no usable stamp, so the next run
  // reads it again.
  writeFileSync(editFlag, "");
  runCheck(9, 0, edited);
  assert.equal(existsSync(editFlag), false);
  assert.equal(readFileSync(stampOf(edited), "utf8"), "");
  runCheck(10, 0, edited);
  assert.notEqual(readFileSync(stampOf(edited), "utf8"), "");
  runCheck(10, 0, edited);
}, 300_000);

// A driver of its own, a `clang` that records each header read, a stand-in SDK
// outside every project, and projects that import from it.
function machineCacheFixture(name: string) {
  const { directory, driver } = standaloneDriver();
  const root = resolve(directory, name);
  const bin = resolve(root, "bin");
  const tools = resolve(root, "tools");
  const sdk = resolve(root, "sdk");
  const machine = resolve(root, "machine");
  for (const path of [bin, tools, sdk]) mkdirSync(path, { recursive: true });
  const localDriver = resolve(bin, "z");
  copyFileSync(driver, localDriver);
  chmodSync(localDriver, 0o755);
  cpSync(resolve(directory, "stdlib"), resolve(bin, "stdlib"), { recursive: true });
  const launchLog = resolve(root, "launches.log");
  // While `barrier` exists, each read waits there until two have started. The
  // next read moves a compiler left at `replacement` over the running one.
  const barrier = resolve(root, "barrier");
  const replacement = resolve(root, "replacement");
  writeRecordingClang(
    resolve(tools, "clang"),
    launchLog,
    `if [ -d ${JSON.stringify(barrier)} ]; then : > ${JSON.stringify(barrier)}/$$; n=0; `
      + `while [ "$(ls ${JSON.stringify(barrier)} | wc -l)" -lt 2 ] && [ $n -lt 200 ]; do sleep 0.05; n=$((n+1)); done; fi\n`
      + `if [ -f ${JSON.stringify(replacement)} ]; then mv ${JSON.stringify(replacement)} ${JSON.stringify(localDriver)}; fi`,
  );
  // The angle-bracket include is searched in the importing module's
  // directory before the SDK.
  writeFileSync(resolve(sdk, "machine.hpp"), "#include <machine-types.h>\nMACHINE_INT machine_value(void);\n");
  writeFileSync(resolve(sdk, "machine-types.h"), "#define MACHINE_INT int\n");
  writeFileSync(resolve(sdk, "other.hpp"), "int other_value(void);\n");
  // See the stamp test: inputs written just before a check would withhold its stamp.
  const past = new Date("2001-01-01T00:00:00Z");
  const settle = (...paths: string[]) => { for (const path of paths) utimesSync(path, past, past); };
  settle(localDriver, resolve(tools, "clang"), ...["machine.hpp", "machine-types.h", "other.hpp"].map((file) => resolve(sdk, file)));
  // Another build of the compiler: the same program with a `label` after it.
  const built = readFileSync(localDriver);
  const rebuild = (label = "", path = localDriver) => {
    rmSync(path, { force: true });
    writeFileSync(path, Buffer.concat([built, Buffer.from(label)]));
    chmodSync(path, 0o755);
    settle(path);
  };
  const project = (projectName: string, body = "native.machine_value()", header = "machine.hpp", headerText?: string) => {
    const projectDirectory = resolve(root, projectName);
    mkdirSync(projectDirectory, { recursive: true });
    if (headerText !== undefined) {
      writeFileSync(resolve(sdk, header), headerText);
      settle(resolve(sdk, header));
    }
    writeFileSync(
      resolve(projectDirectory, "main.zs"),
      `import native from "${header}";\nfunction main(): i32 { return ${body}; }\n`,
    );
    writeFileSync(
      resolve(projectDirectory, "z.json"),
      `${JSON.stringify({ target: { name: projectName, entry: "main.zs", includeDirectories: [sdk] } })}\n`,
    );
    return projectDirectory;
  };
  const environment: Record<string, string | undefined> = {
    ...process.env,
    PATH: `${tools}${delimiter}${process.env.PATH ?? ""}`,
    Z_CACHE_DIR: machine,
  };
  // Where each read listed the header's dependencies.
  const outputs = () => existsSync(launchLog) ? readFileSync(launchLog, "utf8").trim().split("\n") : [];
  const launches = () => outputs().length;
  const runCheck = (projectDirectory: string, expectedLaunches: number, env = environment) => {
    const result = spawnSync(localDriver, ["check", resolve(projectDirectory, "main.zs")], { encoding: "utf8", env });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(launches(), expectedLaunches);
  };
  // Every name in a cache directory but the eviction marker and the compilers'
  // hashes, so leftover staging directories show.
  const entries = (cache = machine) => {
    const foreign = resolve(cache, "foreign");
    return existsSync(foreign)
      ? readdirSync(foreign).filter((name) => name !== ".evicted" && !name.endsWith(".adapter")).sort()
      : [];
  };
  const entryFiles = (cache = machine) => {
    const names = entries(cache);
    assert.equal(names.length, 1, names.join(" "));
    return readdirSync(resolve(cache, "foreign", names[0]!)).sort();
  };
  const checkAsync = (source: string) => new Promise<{ status: number | null; stderr: string }>((done) => {
    const child = spawn(localDriver, ["check", source], { env: environment });
    let stderr = "";
    child.stderr.on("data", (chunk) => { stderr += chunk; });
    child.on("close", (status) => done({ status, stderr }));
  });
  return { root, sdk, machine, barrier, replacement, localDriver, rebuild, environment, project, settle, outputs, launches, runCheck, checkAsync, entries, entryFiles };
}

const machineEntryFiles = ["contract.zfdcl", "contract.zfdcl.deps", "contract.zfdcl.meta", "contract.zfdcl.stamp"];
// What a project that reads a machine-wide entry in place keeps, and one with
// an artifact of its own.
const recordSuffixes = [".deps", ".entry", ".stamp"];
const artifactSuffixes = ["", ".deps", ".meta", ".stamp"];
const projectArtifacts = (project: string) => {
  const names = readdirSync(resolve(project, ".z-cache/foreign")).filter((name) => name !== ".evicted" && name !== "shared");
  const identities = [...new Set(names.map((name) => name.slice(0, 22)))];
  return identities.map((identity) => ({
    path: resolve(project, ".z-cache/foreign", identity),
    suffixes: names.filter((name) => name.startsWith(identity)).map((name) => name.slice(22)).sort(),
  }));
};
const projectSuffixes = (project: string) => projectArtifacts(project).map(({ suffixes }) => suffixes);
// A file's stamp, as the driver takes it.
const fileStamp = (path: string) => {
  const info = statSync(path, { bigint: true });
  return `${info.mtimeNs} ${info.size} ${info.ino}`;
};

test("shares a foreign-header contract between projects through the machine-wide cache", () => {
  const f = machineCacheFixture("machine-cache");
  const { sdk, machine, environment, project, settle, runCheck, entries, entryFiles } = f;

  // A cold check publishes an entry; a project elsewhere then reads no header.
  // Both read the entry in place and keep no copy.
  const a = project("a");
  runCheck(a, 1);
  assert.deepEqual(entryFiles(), machineEntryFiles);
  const b = project("b");
  runCheck(b, 1);
  for (const reader of [a, b]) {
    runCheck(reader, 1);
    assert.deepEqual(projectSuffixes(reader), [recordSuffixes]);
  }

  // A header in the importing module's directory that the SDK's include
  // would find first is seen, and that import, having read the project,
  // publishes nothing.
  const shadowed = project("shadowed", "native.machine_shadow()");
  writeFileSync(resolve(shadowed, "machine-types.h"), "#define MACHINE_INT int\nint machine_shadow(void);\n");
  settle(resolve(shadowed, "machine-types.h"));
  runCheck(shadowed, 2);
  assert.deepEqual(projectSuffixes(shadowed), [artifactSuffixes]);
  runCheck(shadowed, 2);
  const local = project("local", "native.local_value()", "./local.hpp");
  writeFileSync(resolve(local, "local.hpp"), "int local_value(void);\n");
  settle(resolve(local, "local.hpp"));
  runCheck(local, 3);
  assert.equal(entries().length, 1);

  // A recorded input that changes makes the entry stale: the next cold
  // check replaces it, and projects that read it take the new one.
  writeFileSync(resolve(sdk, "machine-types.h"), "#define MACHINE_INT int\nint machine_extra(void);\n");
  settle(resolve(sdk, "machine-types.h"));
  runCheck(project("edited", "native.machine_extra()"), 4);
  assert.deepEqual(entryFiles(), machineEntryFiles);
  runCheck(project("after-edit", "native.machine_extra()"), 4);
  runCheck(b, 4);

  // `off` neither reads nor publishes.
  const off = { ...environment, Z_CACHE_DIR: "off" };
  runCheck(project("off-hit"), 5, off);
  runCheck(project("off-publish", "native.other_value()", "other.hpp"), 6, off);
  assert.equal(entries().length, 1);

  // Without Z_CACHE_DIR the cache lives under the home directory.
  const home = resolve(f.root, "home");
  const homeCache = process.platform === "darwin"
    ? resolve(home, "Library/Caches/z")
    : resolve(home, ".cache/z");
  const homeEnvironment: Record<string, string | undefined> = { ...environment, HOME: home };
  delete homeEnvironment.Z_CACHE_DIR;
  delete homeEnvironment.XDG_CACHE_HOME;
  runCheck(project("home-one"), 7, homeEnvironment);
  assert.deepEqual(entryFiles(homeCache), machineEntryFiles);
  runCheck(project("home-two"), 7, homeEnvironment);

  // The cache can be deleted at any time, at the cost of reading each entry's
  // header once more: other projects read the new one.
  rmSync(machine, { recursive: true });
  runCheck(b, 8);
  assert.deepEqual(entryFiles(), machineEntryFiles);
  runCheck(resolve(f.root, "after-edit"), 8);

  // `off` makes the project its own artifact, which serves it from then on.
  runCheck(b, 9, off);
  assert.deepEqual(projectSuffixes(b), [artifactSuffixes]);
  runCheck(b, 9);
}, 300_000);

test("loads a machine-wide entry again when another run replaced it", () => {
  const f = machineCacheFixture("machine-cache-replaced-entry");
  const header = resolve(f.sdk, "machine-types.h");
  const original = readFileSync(header, "utf8");
  const a = f.project("a");
  f.runCheck(a, 1);
  writeFileSync(header, "#define MACHINE_INT int\nint machine_extra(void);\n");
  f.settle(header);
  f.runCheck(f.project("edited", "native.machine_extra()"), 2);
  // The project's record is current again, but its entry holds the edit.
  writeFileSync(header, original);
  f.settle(header);
  f.runCheck(a, 3);
  f.runCheck(f.project("restored"), 3);
}, 300_000);

test("keeps what the machine-wide cache refused in the project", () => {
  const f = machineCacheFixture("machine-cache-refused");
  const project = f.project("refused", "other() + native.machine_shadow()");
  // The SDK's header includes this one.
  writeFileSync(resolve(project, "machine-types.h"), "#define MACHINE_INT int\nint machine_shadow(void);\n");
  f.settle(resolve(project, "machine-types.h"));
  const main = resolve(project, "main.zs");
  writeFileSync(main, `import { other } from "./other.zs";\n${readFileSync(main, "utf8")}`);
  writeFileSync(
    resolve(project, "other.zs"),
    'import native from "machine.hpp";\nexport function other(): i32 { return native.machine_value(); }\n',
  );
  f.runCheck(project, 2);
  assert.deepEqual(f.entries(), []);
  assert.deepEqual(projectSuffixes(project), [artifactSuffixes, artifactSuffixes]);
  // The second import goes straight to the project.
  assert.deepEqual(
    f.outputs().map((path) => path.startsWith(realpathSync(project))),
    [false, true],
  );
  f.runCheck(project, 2);
}, 300_000);

test("runs and builds a project whose foreign contract is read in place", () => {
  const f = machineCacheFixture("machine-cache-run");
  f.runCheck(f.project("publisher", "native.MACHINE_ANSWER", "answer.hpp", "#define MACHINE_ANSWER 7\n"), 1);
  const project = f.project("runner", "native.MACHINE_ANSWER", "answer.hpp");
  const run = () => {
    const result = spawnSync(f.localDriver, ["run", resolve(project, "main.zs")], { encoding: "utf8", env: f.environment });
    assert.equal(result.stderr, "");
    return result;
  };
  // The program cache reads the inputs the project records for the entry.
  const first = run();
  assert.equal(first.status, 7);
  assert.match(first.stdout, /compiled 1 Z modules/);
  assert.match(run().stdout, /cache hit/);
  assert.equal(f.launches(), 1);
  assert.deepEqual(projectSuffixes(project), [recordSuffixes]);
  writeFileSync(resolve(f.sdk, "answer.hpp"), "#define MACHINE_ANSWER 18\n");
  f.settle(resolve(f.sdk, "answer.hpp"));
  assert.equal(run().status, 18);
  assert.equal(f.launches(), 2);
}, 300_000);

test("reads a machine-wide entry by the compiler's contents, wherever it is", () => {
  const f = machineCacheFixture("machine-cache-compiler");
  const a = f.project("a");
  f.runCheck(a, 1);
  const [entry] = f.entries();
  const compilerRecords = () => readdirSync(resolve(f.machine, "foreign")).filter((name) => name.endsWith(".adapter")).sort();
  const [ownRecord] = compilerRecords();
  const removeMarkers = () => rmSync(resolve(f.machine, "foreign/.evicted"), { force: true });

  // A warm run does not read the compiler: it still works with one that
  // nobody may read.
  chmodSync(f.localDriver, 0o111);
  f.runCheck(a, 1);
  chmodSync(f.localDriver, 0o755);

  // The same bytes built again, or installed elsewhere.
  f.rebuild();
  f.runCheck(a, 1);
  f.runCheck(f.project("rebuilt"), 1);
  const otherBin = resolve(f.root, "other-bin");
  cpSync(resolve(f.root, "bin"), otherBin, { recursive: true });
  const otherDriver = resolve(otherBin, "z");
  f.settle(otherDriver);
  const otherCheck = (project: string, launches: number) => {
    const result = spawnSync(otherDriver, ["check", resolve(project, "main.zs")], { encoding: "utf8", env: f.environment });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(f.launches(), launches);
  };
  otherCheck(f.project("other-driver"), 1);
  otherCheck(a, 1);
  assert.deepEqual(f.entries(), [entry]);
  assert.equal(compilerRecords().length, 2);

  // Other bytes make another entry, and each installed compiler's stays.
  f.rebuild("another build", otherDriver);
  removeMarkers();
  otherCheck(a, 2);
  const [other] = f.entries().filter((name) => name !== entry);
  assert.deepEqual(f.entries(), [entry, other].sort());
  removeMarkers();
  f.runCheck(f.project("second-header", "native.other_value()", "other.hpp"), 3);
  assert.equal(f.entries().length, 3);
  f.runCheck(a, 3);

  // Once that one is gone, so are its entries and its hash.
  rmSync(otherBin, { recursive: true });
  removeMarkers();
  writeFileSync(resolve(f.sdk, "third.hpp"), "int third_value(void);\n");
  f.settle(resolve(f.sdk, "third.hpp"));
  f.runCheck(f.project("third-header", "native.third_value()", "third.hpp"), 4);
  assert.ok(f.entries().includes(entry!));
  assert.ok(!f.entries().includes(other!));
  assert.equal(f.entries().length, 3);
  assert.deepEqual(compilerRecords(), [ownRecord]);

  // A project whose entry was evicted publishes it again.
  f.rebuild("a newer build");
  removeMarkers();
  f.runCheck(f.project("newer"), 5);
  assert.equal(f.entries().length, 1);
  f.rebuild();
  f.runCheck(a, 6);
  f.runCheck(f.project("older"), 6);
}, 300_000);

test("publishes nothing from a compiler replaced while it runs", () => {
  const f = machineCacheFixture("machine-cache-replaced");
  f.rebuild("the next build", f.replacement);
  const project = f.project("replaced");
  f.runCheck(project, 1);
  assert.equal(existsSync(f.replacement), false);
  assert.deepEqual(f.entries(), []);
  f.runCheck(project, 2);
  assert.equal(f.entries().length, 1);
}, 300_000);

// Checks `project` while `directory`, which holds the `metadata` of the
// artifact it reads, goes between the check finding the artifact current and
// reading it: opening a named pipe waits until its other end is opened.
const checkWhileRemoved = async (
  f: ReturnType<typeof machineCacheFixture>,
  project: string,
  directory: string,
  metadata: string,
  env = f.environment,
) => {
  rmSync(resolve(directory, metadata));
  assert.equal(spawnSync("mkfifo", [resolve(directory, metadata)]).status, 0);
  const child = spawn(f.localDriver, ["check", resolve(project, "main.zs")], { env });
  let stderr = "";
  child.stderr.on("data", (chunk) => { stderr += chunk; });
  const closed = new Promise<number | null>((done) => child.on("close", done));
  await new Promise((done) => setTimeout(done, 1_500));
  assert.equal(child.exitCode, null, "the check never read the metadata");
  const aside = resolve(f.root, "aside");
  renameSync(directory, aside);
  // Fails, should the check not be waiting, instead of waiting itself.
  closeSync(openSync(resolve(aside, metadata), constants.O_WRONLY | constants.O_NONBLOCK));
  assert.equal(await closed, 0, stderr);
};

test("loads a machine-wide entry again when it goes before it is read", async () => {
  const f = machineCacheFixture("vanished-entry");
  const project = f.project("reader");
  f.runCheck(project, 1);
  await checkWhileRemoved(f, project, resolve(f.machine, "foreign", f.entries()[0]!), "contract.zfdcl.meta");
  assert.equal(f.launches(), 2);
  assert.deepEqual(f.entryFiles(), machineEntryFiles);
  f.runCheck(project, 2);
}, 300_000);

test("loads a project's own artifact again when it goes before it is read", async () => {
  const f = machineCacheFixture("vanished-artifact");
  const off = { ...f.environment, Z_CACHE_DIR: "off" };
  const project = f.project("own");
  f.runCheck(project, 1, off);
  const metadata = `${basename(projectArtifacts(project)[0]!.path)}.meta`;
  await checkWhileRemoved(f, project, resolve(project, ".z-cache/foreign"), metadata, off);
  assert.equal(f.launches(), 2);
  f.runCheck(project, 2, off);
}, 300_000);

test("shares a declared foreign-header contract between projects whose .zd text matches", () => {
  const f = machineCacheFixture("machine-cache-declared");
  const { machine, project, settle, runCheck, entries, entryFiles } = f;
  const declared = (projectName: string, contract: string) => {
    const projectDirectory = project(projectName);
    const contractPath = resolve(projectDirectory, "machine.hpp.zd");
    writeFileSync(contractPath, contract);
    settle(contractPath);
    return projectDirectory;
  };
  const contract = 'declare module "machine.hpp" {\n  export function machine_value(): _;\n}\n';
  const projectDependencies = (projectDirectory: string) => {
    const foreign = resolve(projectDirectory, ".z-cache/foreign");
    const deps = readdirSync(foreign).filter((name) => name.endsWith(".zfdcl.deps"));
    assert.equal(deps.length, 1, deps.join(" "));
    return readFileSync(resolve(foreign, deps[0]!), "utf8").split("\0");
  };

  // The entry leaves out the publisher's `.zd`; a project elsewhere with the
  // same text reads no header and records its own.
  const a = declared("declared-a", contract);
  runCheck(a, 1);
  assert.deepEqual(entryFiles(), machineEntryFiles);
  const entryDependencies = readFileSync(resolve(machine, "foreign", entries()[0]!, "contract.zfdcl.deps"), "utf8");
  assert.ok(!entryDependencies.includes(".zd"), entryDependencies);
  const b = declared("declared-b", contract);
  runCheck(b, 1);
  assert.ok(projectDependencies(b).includes(realpathSync(resolve(b, "machine.hpp.zd"))));
  runCheck(b, 1);

  // Other text is another entry, and editing a project's `.zd` leaves the one
  // it read.
  writeFileSync(resolve(b, "machine.hpp.zd"), `${contract}\n`);
  settle(resolve(b, "machine.hpp.zd"));
  runCheck(b, 2);
  assert.equal(entries().length, 2);
  runCheck(declared("declared-c", `${contract}\n`), 2);
  runCheck(declared("declared-d", contract), 2);
}, 300_000);

test("publishes one machine-wide entry when cold checks race", async () => {
  const f = machineCacheFixture("machine-cache-race");
  const { project, runCheck, checkAsync, entryFiles } = f;
  const checkBoth = async (first: string, second: string) => {
    mkdirSync(f.barrier);
    const results = await Promise.all([first, second].map((directory) => checkAsync(resolve(directory, "main.zs"))));
    for (const result of results) assert.equal(result.status, 0, result.stderr);
    rmSync(f.barrier, { recursive: true });
    assert.deepEqual(entryFiles(), machineEntryFiles);
  };
  // Both read the header at once, so both checks publish.
  await checkBoth(project("first"), project("second"));
  assert.equal(f.launches(), 2);
  runCheck(project("third"), 2);

  // As do two checks of one project, whose record they both write.
  rmSync(f.machine, { recursive: true });
  const shared = project("shared");
  await checkBoth(shared, shared);
  assert.equal(f.launches(), 4);
  assert.deepEqual(projectSuffixes(shared), [recordSuffixes]);
  runCheck(shared, 4);
}, 300_000);

const hexName = (label: string, digits: number) => createHash("sha256").update(label).digest("hex").slice(0, digits);

test("evicts machine-wide entries whose recorded inputs changed, at most once a day", async () => {
  const f = machineCacheFixture("machine-cache-eviction");
  const { sdk, machine, project, settle, runCheck, entries } = f;
  const foreign = resolve(machine, "foreign");
  const marker = resolve(foreign, ".evicted");
  for (const name of ["live", "late", "locked"]) {
    writeFileSync(resolve(sdk, `${name}.hpp`), `int ${name}_value(void);\n`);
    settle(resolve(sdk, `${name}.hpp`));
  }
  const stampPath = (entry: string) => resolve(foreign, entry, "contract.zfdcl.stamp");

  // Another build of the compiler leaves the first entry unmatchable.
  const a = project("a");
  runCheck(a, 1);
  const [rebuilt] = entries();
  const oldCompiler = fileStamp(f.localDriver);
  f.rebuild("another build");
  const other = project("other", "native.other_value()", "other.hpp");
  runCheck(other, 2);
  const [current] = entries().filter((name) => name !== rebuilt);
  const stamp = readFileSync(stampPath(current!), "utf8");
  const missing = stamp.replace(resolve(sdk, "other.hpp"), resolve(sdk, "gone.hpp"));
  assert.notEqual(missing, stamp);

  // Copies of the current entry, each with a stamp of its own.
  const plant = (name: string, text: string) => {
    cpSync(resolve(foreign, current!), resolve(foreign, name), { recursive: true });
    writeFileSync(stampPath(name), text);
    return name;
  };
  const temporary = (name: string, file: string, old = true, copy?: string) => {
    mkdirSync(resolve(foreign, name));
    writeFileSync(resolve(foreign, name, file), "");
    if (copy) {
      mkdirSync(resolve(foreign, name, "shared"));
      writeFileSync(resolve(foreign, name, copy), "");
    }
    if (old) settle(resolve(foreign, name));
    return name;
  };
  // The first format had the reader's file stamp in place of its hash.
  const firstFormat = (text: string, compilerStamp: string) => {
    const older = text.replace("zfdcl-stamp-v2 ", "zfdcl-stamp-v1 ")
      .replace(/\nadapter [0-9a-f]{64}\n/, `\n${compilerStamp} ${realpathSync(f.localDriver)}\n`);
    assert.ok(older.includes(compilerStamp));
    return older;
  };
  const evicted = [
    rebuilt!,
    plant(hexName("first format, other compiler", 64), firstFormat(stamp, oldCompiler)),
    plant(hexName("first format, missing header", 64), firstFormat(missing, fileStamp(f.localDriver))),
    plant(hexName("missing header", 64), missing),
    plant(hexName("other clang", 64), stamp.replace(/\tclang=\d+/, "\tclang=1")),
    temporary(".staged-abcDEF", "contract.zfdcl"),
    temporary(".stale-abc123", "contract.zfdcl.stamp"),
    temporary(".staged-killed", "contract.zfdcl.123.deps.make", true, `shared/${hexName("killed", 64)}.json`),
  ];
  const kept = [
    current!,
    plant(hexName("first format", 64), firstFormat(stamp, fileStamp(f.localDriver))),
    // The user can select that developer directory again.
    plant(hexName("other xcode-select", 64), stamp.replace(/\txcode-select=[^\n]*/, "\txcode-select=1 2 3")),
    // Stamps this compiler cannot parse.
    plant(hexName("later format", 64), missing.replace("zfdcl-stamp-v2 ", "zfdcl-stamp-v3 ")),
    plant(hexName("other line", 64), missing.replace(/\nadapter [0-9a-f]{64}\n/, "\nunknown\n")),
    plant(hexName("empty", 64), ""),
    // Names and contents the cache does not write.
    plant(hexName("short name", 63), missing),
    plant(`${hexName("suffixed name", 64)}.bak`, missing),
    plant(hexName("extra file", 64), missing),
    temporary(".staged-notes1", "notes.txt"),
    temporary(".staged-notes2", "contract.zfdcl", true, "shared/notes.txt"),
    temporary(".staged-abcdefg", "contract.zfdcl"),
    temporary(".staged-newest", "contract.zfdcl", false),
    "notes.txt",
  ];
  writeFileSync(resolve(foreign, hexName("extra file", 64), "notes.txt"), "");
  writeFileSync(resolve(foreign, "notes.txt"), "");
  const all = [...evicted, ...kept].sort();
  assert.deepEqual(entries(), all);

  // Within a day of the last eviction nothing is removed.
  runCheck(project("late", "native.late_value()", "late.hpp"), 3);
  const [late] = entries().filter((name) => !all.includes(name));
  kept.push(late!);
  assert.deepEqual(entries(), [...evicted, ...kept].sort());

  // Nor, once a day has passed, by a run that reads no header: one that is
  // warm, or one that takes a machine-wide entry.
  settle(marker);
  runCheck(other, 3);
  runCheck(project("other-again", "native.other_value()", "other.hpp"), 3);
  // Nor by z lsp, even when it reads one.
  const live = realpathSync(project("live", "native.live_value()", "live.hpp"));
  const uri = `file://${resolve(live, "main.zs")}`;
  const server = startLanguageServer(f.localDriver, f.environment as NodeJS.ProcessEnv);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    server.notify("textDocument/didOpen", {
      textDocument: { uri, languageId: "z", version: 1, text: readFileSync(resolve(live, "main.zs"), "utf8") },
    });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
  } finally {
    server.kill();
  }
  assert.equal(f.launches(), 4);
  kept.push(entries().find((name) => ![...evicted, ...kept].includes(name))!);
  assert.deepEqual(entries(), [...evicted, ...kept].sort());
  assert.equal(statSync(marker).mtimeMs, new Date("2001-01-01T00:00:00Z").getTime());

  // Failing to remove anything fails no command.
  chmodSync(foreign, 0o555);
  try {
    runCheck(project("locked", "native.locked_value()", "locked.hpp"), 5);
  } finally {
    chmodSync(foreign, 0o755);
  }
  assert.deepEqual(entries(), [...evicted, ...kept].sort());
  settle(marker);

  // The next run that reads a header evicts, a failed check included.
  const failing = project("failing", "native.locked_value() + missing", "locked.hpp");
  const failed = spawnSync(f.localDriver, ["check", resolve(failing, "main.zs")], { encoding: "utf8", env: f.environment });
  assert.equal(failed.status, 1, failed.stderr);
  assert.equal(f.launches(), 6);
  kept.push(entries().find((name) => ![...evicted, ...kept].includes(name))!);
  assert.deepEqual(entries(), kept.sort());
  assert.ok(Date.now() - statSync(marker).mtimeMs < 3_600_000);
}, 300_000);

test("evicts a project's stale artifacts and the copies no artifact names", () => {
  const f = machineCacheFixture("project-cache-eviction");
  const off = { ...f.environment, Z_CACHE_DIR: "off" };
  const project = f.project("evicting");
  f.runCheck(project, 1, off);
  const foreign = resolve(project, ".z-cache/foreign");
  // Earlier compilers kept copies of what they read here.
  const shared = resolve(foreign, "shared");
  mkdirSync(shared);
  const own = readdirSync(foreign).find((name) => name.endsWith(".zfdcl"))!;
  const stamp = readFileSync(resolve(foreign, `${own}.stamp`), "utf8");
  const missing = stamp.replace(resolve(f.sdk, "machine.hpp"), resolve(f.sdk, "gone.hpp"));
  assert.notEqual(missing, stamp);
  const siblings = ["", ".deps", ".meta"];
  // An artifact with a metadata key, and a copy, of its own.
  const plant = (label: string, text: string | undefined, files = siblings, old = true) => {
    const artifact = resolve(foreign, `${hexName(label, 16)}.zfdcl`);
    for (const suffix of files) copyFileSync(resolve(foreign, `${own}${suffix}`), `${artifact}${suffix}`);
    if (text !== undefined) writeFileSync(`${artifact}.stamp`, text);
    if (old) f.settle(`${artifact}.deps`);
    const copy = resolve(shared, `${hexName(label, 64)}.json`);
    if (files.includes(".meta")) writeFileSync(`${artifact}.meta`, `${hexName(label, 64)}\n`);
    writeFileSync(copy, "{}");
    return [...files.map((suffix) => `${artifact}${suffix}`), ...(text === undefined ? [] : [`${artifact}.stamp`]), copy];
  };
  // What an interrupted run was putting in place.
  const interrupted = (name: string, file: string, old = true) => {
    mkdirSync(resolve(foreign, name));
    writeFileSync(resolve(foreign, name, file), "");
    if (old) f.settle(resolve(foreign, name));
    return resolve(foreign, name);
  };
  const evicted = [
    ...plant("no stamp", undefined),
    ...plant("missing header", missing),
    ...plant("interrupted", undefined, [".deps"]),
    interrupted(".staged-abcDEF", "contract.zfdcl.entry"),
  ];
  const running = plant("being read", undefined);
  const started = running[0]! + ".started";
  writeFileSync(started, "started\n");
  const kept = [
    ...plant("current", stamp),
    // Another run may still be producing these.
    ...plant("just written", undefined, siblings, false),
    ...running,
    started,
    // Stamps this compiler cannot parse.
    ...plant("later format", missing.replace("zfdcl-stamp-v2 ", "zfdcl-stamp-v3 ")),
    ...plant("empty", ""),
    interrupted(".staged-newest", "contract.zfdcl.entry", false),
    interrupted(".staged-notes1", "notes.txt"),
  ];
  // Names the cache does not write.
  for (const path of [
    resolve(foreign, "notes.zfdcl"),
    resolve(foreign, "notes.zfdcl.deps"),
    resolve(foreign, `${hexName("no stamp", 16)}.zfdcl.bak`),
    resolve(shared, "notes.json"),
    resolve(shared, `${hexName("no stamp", 64)}.txt`),
  ]) {
    writeFileSync(path, "");
    f.settle(path);
    kept.push(path);
  }
  const present = (paths: string[]) => paths.filter((path) => existsSync(path));

  // Neither within a day of the last eviction nor on a warm run.
  rmSync(resolve(foreign, `${own}.stamp`));
  f.runCheck(project, 2, off);
  f.settle(resolve(foreign, ".evicted"));
  f.runCheck(project, 2, off);
  assert.deepEqual(present(evicted), evicted);

  rmSync(resolve(foreign, `${own}.stamp`));
  f.runCheck(project, 3, off);
  assert.deepEqual(present(evicted), []);
  assert.deepEqual(present(kept), kept);
  // This project's own artifact still serves it.
  f.runCheck(project, 3, off);
}, 300_000);

test("evicts a project's copies of machine-wide entries", () => {
  const f = machineCacheFixture("project-copy-eviction");
  const project = f.project("copies");
  const main = readFileSync(resolve(project, "main.zs"), "utf8");
  writeFileSync(resolve(project, "second.zs"), main);
  f.runCheck(project, 1);
  const [entry] = f.entries();
  const [record] = projectArtifacts(project);
  const foreign = resolve(project, ".z-cache/foreign");
  const contract = resolve(f.machine, "foreign", entry!, "contract.zfdcl");
  // A project's own artifact is stamped with the compiler's file stamp.
  const stamp = readFileSync(`${record!.path}.stamp`, "utf8")
    .replace(/\nadapter [0-9a-f]{64}\n/, `\n${fileStamp(f.localDriver)} ${realpathSync(f.localDriver)}\n`);
  assert.match(stamp, /^zfdcl-stamp-v2 /);
  mkdirSync(resolve(foreign, "shared"));
  const plant = (label: string, key: string, old = true, version = "v2") => {
    const artifact = resolve(foreign, `${hexName(label, 16)}.zfdcl`);
    copyFileSync(contract, artifact);
    copyFileSync(`${record!.path}.deps`, `${artifact}.deps`);
    writeFileSync(`${artifact}.meta`, `${key}\n`);
    writeFileSync(`${artifact}.stamp`, stamp.replace("zfdcl-stamp-v2 ", `zfdcl-stamp-${version} `));
    writeFileSync(resolve(foreign, "shared", `${key}.json`), "{}");
    if (old) f.settle(`${artifact}.deps`);
    return artifactSuffixes.map((suffix) => `${artifact}${suffix}`);
  };
  const key = readFileSync(`${contract}.meta`, "utf8").trim();
  const copied = [...plant("copy", key), ...plant("copy with the first stamp format", key, true, "v1")];
  const recent = plant("recent copy", hexName("recent", 64), false);
  // No entry holds this one, so it still saves reading its header.
  const other = plant("another contract", hexName("another", 64));
  const evict = (launches: number, source: string, header: string) => {
    f.settle(resolve(foreign, ".evicted"));
    writeFileSync(resolve(project, "main.zs"), `import native from "${header}";\nfunction main(): i32 { return ${source}; }\n`);
    f.runCheck(project, launches);
  };
  evict(2, "native.other_value()", "other.hpp");
  assert.deepEqual(copied.filter((path) => existsSync(path)), []);
  assert.equal(existsSync(resolve(foreign, "shared", `${key}.json`)), false);
  for (const path of [...recent, ...other]) assert.ok(existsSync(path), path);
  // The record of the entry stays, and still serves its module.
  writeFileSync(resolve(project, "main.zs"), main);
  f.runCheck(project, 2);
  assert.deepEqual(readdirSync(foreign).filter((name) => name.startsWith(basename(record!.path))).length, 3);
}, 300_000);

test("evicts from both header caches in runs that race", async () => {
  const f = machineCacheFixture("cache-eviction-race");
  const project = f.project("racing");
  const main = readFileSync(resolve(project, "main.zs"), "utf8");
  const sources = ["main.zs", "second.zs", "third.zs", "fourth.zs"].map((name) => resolve(project, name));
  for (const source of sources) writeFileSync(source, main);
  f.runCheck(project, 1);
  const machineForeign = resolve(f.machine, "foreign");
  const projectForeign = resolve(project, ".z-cache/foreign");
  const [current] = f.entries();
  for (let index = 0; index < 50; index += 1) {
    const entry = resolve(machineForeign, hexName(`${index}`, 64));
    cpSync(resolve(machineForeign, current!), entry, { recursive: true });
    const stamp = resolve(entry, "contract.zfdcl.stamp");
    writeFileSync(stamp, readFileSync(stamp, "utf8").replace(resolve(f.sdk, "machine.hpp"), resolve(f.sdk, "gone.hpp")));
    const artifact = resolve(projectForeign, `${hexName(`${index}`, 16)}.zfdcl`);
    for (const suffix of ["", ".deps", ".meta"]) copyFileSync(resolve(machineForeign, current!, `contract.zfdcl${suffix}`), `${artifact}${suffix}`);
    f.settle(`${artifact}.deps`);
  }
  // Makes every run read the header, then publish and evict at once.
  writeFileSync(resolve(f.sdk, "machine-types.h"), "#define MACHINE_INT int\nint machine_extra(void);\n");
  f.settle(resolve(f.sdk, "machine-types.h"), resolve(machineForeign, ".evicted"), resolve(projectForeign, ".evicted"));
  mkdirSync(f.barrier);
  const results = await Promise.all(sources.map(f.checkAsync));
  for (const result of results) assert.equal(result.status, 0, result.stderr);
  rmSync(f.barrier, { recursive: true });
  // One whole entry and each source's record of it are left, still current.
  assert.deepEqual(f.entryFiles(), machineEntryFiles);
  assert.deepEqual(projectSuffixes(project), sources.map(() => recordSuffixes));
  const launches = f.launches();
  assert.ok(launches >= 3, `${launches}`);
  f.runCheck(project, launches);
  f.runCheck(f.project("after", "native.machine_extra()"), launches);
}, 300_000);

// Members of C enums with no typedef, such as Carbon's key codes, are typed
// constants: each has the type Clang gives it.
test("imports members of enums without a typedef through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "foreign-anonymous-enum-project");
  mkdirSync(project);
  writeFileSync(resolve(project, "anon.h"), [
    "#include <stdint.h>",
    "enum { Z_ANSWER = 42, Z_NEXT = Z_ANSWER + 1 };",
    "enum : uint16_t { Z_SMALL = 7 };",
    "enum { Z_HIGH_BIT = 0x80000000 };",
    "enum ZTag { Z_TAGGED = 3 };",
    // The enum member wins over the macro, which would be u64.
    "enum { Z_PICK = 1 };",
    "#define Z_PICK 1ULL",
    "static inline int z_local(void) { enum { Z_LOCAL = 5 }; return Z_LOCAL; }",
    "",
  ].join("\n"));
  const source = resolve(project, "main.zs");
  writeFileSync(source, [
    'import native from "anon.h";',
    'import console from "std/console";',
    "function main(): i32 {",
    "  const answer: i32 = native.Z_ANSWER;",
    "  const next: i32 = native.Z_NEXT;",
    "  const small: u16 = native.Z_SMALL;",
    "  const high: u32 = native.Z_HIGH_BIT;",
    "  const tagged: i32 = native.Z_TAGGED;",
    "  const pick: i32 = native.Z_PICK;",
    "  const keyCode: u16 = 42;",
    "  console.log(`${answer} ${next} ${small} ${high} ${tagged} ${pick} ${u16(native.Z_ANSWER) == keyCode}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const run = spawnSync(driver, ["run", source], { encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "42 43 7 2147483648 3 1 true\n");
  const local = resolve(project, "local.zs");
  writeFileSync(local, 'import native from "anon.h";\nfunction main(): i32 { return native.Z_LOCAL; }\n');
  const localCheck = spawnSync(driver, ["check", local], { encoding: "utf8" });
  assert.equal(localCheck.status, 1, localCheck.stderr);
  assert.ok(localCheck.stderr.includes(
    `${local}:2:38: error: native contract for "anon.h" has no checked value "Z_LOCAL"`,
  ), localCheck.stderr);
}, 300_000);

test("checks header-only, scalar-pointer, and union headers through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const headerOnlyProject = resolve(directory, "header-only-project");
  const callableMethodContext = spawnSync(driver, [
    "run",
    resolve(projectRoot, "tests/fixtures/self-host-callable-method-context/main.zs"),
  ], { encoding: "utf8" });
  assert.equal(callableMethodContext.status, 0, callableMethodContext.stderr);
  assert.match(callableMethodContext.stdout, /compiled 2 Z modules/);
  const signatureOnly = spawnSync(driver, [
    "run",
    resolve(projectRoot, "tests/fixtures/self-host-signature-header/main.zs"),
  ], { encoding: "utf8" });
  assert.equal(signatureOnly.status, 0, signatureOnly.stderr);
  assert.match(signatureOnly.stdout, /compiled 2 Z modules/);
  mkdirSync(headerOnlyProject);
  const headerOnlyDependency = resolve(
    headerOnlyProject,
    "header-only-dependency.h",
  );
  const headerOnlyHeader = resolve(headerOnlyProject, "header-only.h");
  const headerOnlyContract = `${headerOnlyHeader}.zd`;
  const headerOnlySource = resolve(headerOnlyProject, "main.zs");
  writeFileSync(
    headerOnlyDependency,
    "#define HEADER_ONLY_CODE 0\n",
  );
  writeFileSync(
    headerOnlyHeader,
    '#include "header-only-dependency.h"\n'
      + "typedef enum {\n"
      + "  HEADER_ONLY_OK = HEADER_ONLY_CODE\n"
      + "} HeaderOnlyStatus;\n"
      + "static inline int header_only_status(void) {\n"
      + "  return HEADER_ONLY_CODE;\n"
      + "}\n",
  );
  writeFileSync(
    headerOnlyContract,
    'declare module "header-only.h" {\n'
      + "  export function header_only_status(): _;\n"
      + "}\n",
  );
  writeFileSync(
    headerOnlySource,
    'import native from "header-only.h";\n'
      + "function main(): i32 {\n"
      + "  return i32(native.header_only_status());\n"
      + "}\n",
  );
  writeFileSync(
    resolve(headerOnlyProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "header-only-project",
        entry: "main.zs",
        includeDirectories: ["."],
      },
    }, null, 2)}\n`,
  );
  const firstHeaderOnlyRun = spawnSync(
    driver,
    ["run", headerOnlySource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(firstHeaderOnlyRun.status, 0, firstHeaderOnlyRun.stderr);
  assert.match(
    firstHeaderOnlyRun.stdout,
    /compiled 1 Z modules/,
  );
  const cachedHeaderOnlyApplication = resolve(
    headerOnlyProject,
    ".z-cache/run/program",
  );
  utimesSync(cachedHeaderOnlyApplication, 0, 0);
  const cachedHeaderOnlyRun = spawnSync(
    driver,
    ["run", headerOnlySource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(cachedHeaderOnlyRun.status, 0, cachedHeaderOnlyRun.stderr);
  assert.match(
    cachedHeaderOnlyRun.stdout,
    /cache hit: reused .*\.z-cache\/run\/program/,
  );
  assert.equal(statSync(cachedHeaderOnlyApplication).mtimeMs, 0);

  writeFileSync(
    headerOnlyDependency,
    "#define HEADER_ONLY_CODE 1\n",
  );
  const headerInvalidatedRun = spawnSync(
    driver,
    ["run", headerOnlySource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    headerInvalidatedRun.status,
    1,
    headerInvalidatedRun.stderr,
  );
  assert.match(
    headerInvalidatedRun.stdout,
    /compiled 1 Z modules/,
  );
  assert.ok(statSync(cachedHeaderOnlyApplication).mtimeMs > 0);

  utimesSync(cachedHeaderOnlyApplication, 0, 0);
  const cacheIncludeDirectory = resolve(
    headerOnlyProject,
    "cache-include",
  );
  mkdirSync(cacheIncludeDirectory);
  writeFileSync(
    resolve(headerOnlyProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "header-only-project",
        entry: "main.zs",
        includeDirectories: [".", "cache-include"],
      },
    }, null, 2)}\n`,
  );
  const configInvalidatedRun = spawnSync(
    driver,
    ["run", headerOnlySource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(
    configInvalidatedRun.status,
    1,
    configInvalidatedRun.stderr,
  );
  assert.match(
    configInvalidatedRun.stdout,
    /compiled 1 Z modules/,
  );
  assert.ok(statSync(cachedHeaderOnlyApplication).mtimeMs > 0);

  const scalarPointerProject = resolve(
    directory,
    "foreign-scalar-pointer-project",
  );
  mkdirSync(scalarPointerProject);
  const scalarPointerSource = resolve(scalarPointerProject, "main.zs");
  for (const fixtureName of [
    "self-host-foreign-scalar-pointers-input.zs",
    "scalar-pointers.h",
    "scalar-pointers.h.zd",
  ]) {
    const targetName = fixtureName == "self-host-foreign-scalar-pointers-input.zs"
      ? "main.zs"
      : fixtureName;
    writeFileSync(
      resolve(scalarPointerProject, targetName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(scalarPointerProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-scalar-pointer-project",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const scalarPointerRun = spawnSync(
    driver,
    ["run", scalarPointerSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(scalarPointerRun.status, 0, scalarPointerRun.stderr);
  const emittedScalarPointerSource = readFileSync(
    resolve(scalarPointerProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(
    emittedScalarPointerSource,
    /z_mouse_state\(&\(x_\), &\(y_\)\)/,
  );
  assert.match(
    emittedScalarPointerSource,
    /z_mouse_state_checked\(parameter_0, parameter_1\)/,
  );
  assert.match(
    emittedScalarPointerSource,
    /z_increment_float\(&\(x_\)\)/,
  );
  assert.match(
    emittedScalarPointerSource,
    /z_read_float\(&\(x_\)\)/,
  );

  const scalarPointerContractPath = resolve(
    scalarPointerProject,
    "scalar-pointers.h.zd",
  );
  const scalarPointerContractSource = readFileSync(
    scalarPointerContractPath,
    "utf8",
  );
  writeFileSync(
    scalarPointerContractPath,
    scalarPointerContractSource.replace("in value: _", "out value: _"),
  );
  const constScalarOutput = spawnSync(
    driver,
    ["check", scalarPointerSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(constScalarOutput.status, 1);
  assert.match(
    constScalarOutput.stderr,
    /out scalar parameter "value" requires a mutable native pointer/,
  );
  writeFileSync(scalarPointerContractPath, scalarPointerContractSource);

  const scalarPointerProgramSource = readFileSync(scalarPointerSource, "utf8");
  writeFileSync(
    scalarPointerSource,
    scalarPointerProgramSource.replace("out x, out y", "inout x, out y"),
  );
  const scalarCapabilityMismatch = spawnSync(
    driver,
    ["check", scalarPointerSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(scalarCapabilityMismatch.status, 1);
  assert.match(
    scalarCapabilityMismatch.stderr,
    /requires out <mutable binding> for parameter 1/,
  );
  writeFileSync(scalarPointerSource, scalarPointerProgramSource);

  const unionProject = resolve(directory, "foreign-union-project");
  mkdirSync(unionProject);
  const unionSource = resolve(unionProject, "main.zs");
  for (const fixtureName of [
    "self-host-foreign-union-input.zs",
    "native-union.h",
    "native-union.h.zd",
  ]) {
    const targetName = fixtureName == "self-host-foreign-union-input.zs"
      ? "main.zs"
      : fixtureName;
    writeFileSync(
      resolve(unionProject, targetName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(unionProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-union-project",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const unionRun = spawnSync(
    driver,
    ["run", unionSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(unionRun.status, 0, unionRun.stderr);
  const emittedUnionSource = readFileSync(
    resolve(unionProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(emittedUnionSource, /ZNativeEvent event_;/);
  assert.match(emittedUnionSource, /z_native_poll\(&\(event_\)\)/);
  assert.match(emittedUnionSource, /switch \(_z_stage1_native_match_\d+->type\)/);
  assert.match(emittedUnionSource, /case Z_NATIVE_EVENT_VALUE:/);
  assert.match(emittedUnionSource, /case Z_NATIVE_EVENT_TEXT:/);
  assert.match(emittedUnionSource, /&\(_z_stage1_native_match_\d+->value\)/);
  assert.match(
    emittedUnionSource,
    /const ZNativeTextEvent \* const _z_stage1_match_payload_\d+_\d+ = &\(_z_stage1_native_match_\d+->text\)/,
  );
  assert.match(emittedUnionSource, /_z_stage1_match_payload_\d+_\d+->text/);
  assert.doesNotMatch(emittedUnionSource, /event_?\.payload/);

  const unionProgramSource = readFileSync(unionSource, "utf8");
  writeFileSync(
    unionSource,
    unionProgramSource.replace(
      "const eventType = match (in event) {",
      "const eventType = match (event) {",
    ),
  );
  const consumingUnionMatch = spawnSync(
    driver,
    ["check", unionSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(consumingUnionMatch.status, 1);
  assert.match(
    consumingUnionMatch.stderr,
    /discriminated native union match requires match \(in value\)/,
  );

  writeFileSync(
    unionSource,
    `import native from "native-union.h";

function main(): i32 {
  const event = native.ZNativeEvent({ type: 42 });
  return 0;
}
`,
  );
  const unionConstruction = spawnSync(
    driver,
    ["check", unionSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(unionConstruction.status, 1);
  assert.match(
    unionConstruction.stderr,
    /native union "native.ZNativeEvent" cannot be constructed as a Z struct/,
  );

  writeFileSync(
    unionSource,
    `import native from "native-union.h";

function main(): i32 {
  const input = native.ZNativeTextEvent({ type: 44, sequence: 7 });
  return input.sequence;
}
`,
  );
  const viewRecordConstruction = spawnSync(
    driver,
    ["check", unionSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(viewRecordConstruction.status, 1);
  assert.match(
    viewRecordConstruction.stderr,
    /native record "native.ZNativeTextEvent" is view-only and cannot be constructed as a Z value/,
  );

  writeFileSync(
    unionSource,
    `import native from "native-union.h";

function main(): i32 {
  let event;
  native.z_native_poll_text(out event);
  return match (in event) {
    idle => 0;
    value(value) => value.value;
    text(input) => {
      const text = input.text;
      native.z_native_pump();
      if (text == null) return 1;
      select input.sequence;
    }
    other(type) => type;
  };
}
`,
  );
  const invalidatedUnionView = spawnSync(
    driver,
    ["check", unionSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidatedUnionView.status, 1);
  assert.match(
    invalidatedUnionView.stderr,
    /invalidates native lifetime .*eventMemory.*view "text" is live/,
  );
  writeFileSync(unionSource, unionProgramSource);
}, 300_000);

test("passes foreign records and borrowed resources through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const recordProject = resolve(directory, "foreign-record-project");
  mkdirSync(recordProject);
  const recordSource = resolve(recordProject, "main.zs");
  writeFileSync(
    recordSource,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-record-input.zs",
      ),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(recordProject, "geometry.h"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/geometry.h"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(recordProject, "geometry.h.zd"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/geometry.h.zd"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(recordProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-record-project",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const recordRun = spawnSync(
    driver,
    ["run", recordSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(recordRun.status, 31, recordRun.stderr);
  assert.match(recordRun.stdout, /compiled 1 Z modules/);
  const emittedRecordSource = readFileSync(
    resolve(recordProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(emittedRecordSource, /ZPoint point_ = \(ZPoint\)/);
  assert.match(
    emittedRecordSource,
    /ZPoint translated_ = z_translate\(point_, ZForward, 3\)/,
  );
  assert.match(emittedRecordSource, /\.direction = ZForward/);
  assert.match(emittedRecordSource, /z_score\(translated_\)/);
  assert.match(emittedRecordSource, /ZSize\)\{\.width = 640, \.height = 480\}/);
  assert.match(emittedRecordSource, /ZRect rect_ = \(ZRect\)/);
  assert.match(emittedRecordSource, /z_rect_id\(rect_\)/);
  assert.match(emittedRecordSource, /z_offset\(&\(point_\), 3, 4\)/);
  assert.match(emittedRecordSource, /z_read\(&\(point_\)\)/);
  assert.match(emittedRecordSource, /z_reset\(&\(point_\)\)/);

  // Imported C fields keep their ABI spelling even when the name is a C++ keyword.
  const fieldHygieneSource = resolve(recordProject, "field-hygiene.zs");
  writeFileSync(fieldHygieneSource, readFileSync(
    resolve(projectRoot, "tests/fixtures/field-hygiene-foreign.zs"), "utf8",
  ));
  writeFileSync(resolve(recordProject, "field-hygiene.h"), readFileSync(
    resolve(projectRoot, "tests/fixtures/field-hygiene.h"), "utf8",
  ));
  const fieldHygieneRun = spawnSync(driver, ["run", fieldHygieneSource], {
    encoding: "utf8",
  });
  assert.equal(fieldHygieneRun.status, 0, fieldHygieneRun.stderr);
  const emittedFieldHygiene = readFileSync(
    resolve(recordProject, ".z-cache/run/program.c"), "utf8",
  );
  assert.match(emittedFieldHygiene, /\.template/);
  assert.doesNotMatch(emittedFieldHygiene, /\._z_field_template/);

  const resourceProject = resolve(directory, "foreign-resource-project");
  mkdirSync(resourceProject);
  const resourceSource = resolve(resourceProject, "main.zs");
  writeFileSync(
    resourceSource,
    readFileSync(
      resolve(
        projectRoot,
        "tests/fixtures/self-host-foreign-resource-input.zs",
      ),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(resourceProject, "value-resource.h"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/value-resource.h"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(resourceProject, "value-resource.h.zd"),
    readFileSync(
      resolve(projectRoot, "tests/fixtures/value-resource.h.zd"),
      "utf8",
    ),
  );
  writeFileSync(
    resolve(resourceProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-resource-project",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const resourceRun = spawnSync(
    driver,
    ["run", resourceSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(resourceRun.status, 124, resourceRun.stderr);
  const emittedResourceSource = readFileSync(
    resolve(resourceProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(
    emittedResourceSource,
    /void Z_ZImage_deinit\(ZImage const \*self\).*z_image_drop\(\*self\)/s,
  );
  assert.match(
    emittedResourceSource,
    /void Z_ZTexture2D_deinit\(ZTexture2D const \*self\).*z_texture_drop\(\*self\)/s,
  );
  assert.match(emittedResourceSource, /z_image_width\(image_\)/);
  assert.match(emittedResourceSource, /z_image_drop\(copied_\)/);
  assert.doesNotMatch(emittedResourceSource, /z_texture_drop\(systemTexture_?\)/);

  writeFileSync(
    resourceSource,
    `import native from "value-resource.h";

function leak(): native.ZTexture2D {
  const texture = native.z_texture_default();
  return texture;
}

function main(): i32 {
  return 0;
}
`,
  );
  const borrowedEscapeCheck = spawnSync(
    driver,
    ["check", resourceSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedEscapeCheck.status, 1);
  assert.match(
    borrowedEscapeCheck.stderr,
    /a borrowed native resource cannot be returned from Z code/,
  );

  writeFileSync(
    resourceSource,
    `import native from "value-resource.h";

struct Theme {
  texture: native.ZTexture2D;
}

function main(): i32 {
  const texture = native.z_texture_default();
  const theme = Theme({ texture });
  return native.z_texture_width(theme.texture);
}
`,
  );
  const borrowedStorageCheck = spawnSync(
    driver,
    ["check", resourceSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedStorageCheck.status, 1);
  assert.match(
    borrowedStorageCheck.stderr,
    /a borrowed native resource cannot escape into owned storage or an owned value result/,
  );

  writeFileSync(
    resourceSource,
    `import native from "value-resource.h";

function main(): i32 {
  const image = native.z_image_make(1);
  native.z_image_drop(move image);
  return native.z_image_width(image);
}
`,
  );
  const resourceUseAfterMove = spawnSync(
    driver,
    ["check", resourceSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(resourceUseAfterMove.status, 1);
  assert.match(resourceUseAfterMove.stderr, /use of moved value "image"/);

  writeFileSync(
    resolve(recordProject, "geometry.h"),
    `${readFileSync(resolve(projectRoot, "tests/fixtures/geometry.h"), "utf8")}
typedef union ZBits {
  int integer;
  float decimal;
} ZBits;

static inline int z_bits_integer(ZBits bits) {
  return bits.integer;
}
`,
  );
  writeFileSync(
    resolve(recordProject, "geometry.h.zd"),
    `declare module "geometry.h" {
  export function z_bits_integer(bits: _): _;
}
`,
  );
  writeFileSync(
    recordSource,
    `import geometry from "geometry.h";

function main(): i32 {
  return 0;
}
`,
  );
  const unsupportedUnionCheck = spawnSync(
    driver,
    ["check", recordSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(unsupportedUnionCheck.status, 1);
  assert.match(
    unsupportedUnionCheck.stderr,
    /record value ZBits requires a scalar-field struct layout/,
  );
}, 300_000);

test("enforces owned foreign handle contracts through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const handleProject = resolve(directory, "foreign-handle-project");
  mkdirSync(handleProject);
  const handleSource = resolve(handleProject, "main.zs");
  for (const fixtureName of [
    "self-host-foreign-handle-input.zs",
    "owned-handle-native.h",
    "owned-handle-native.h.zd",
  ]) {
    const targetName = fixtureName == "self-host-foreign-handle-input.zs"
      ? "main.zs"
      : fixtureName;
    writeFileSync(
      resolve(handleProject, targetName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(handleProject, "z.json"),
    `${JSON.stringify({
      target: {
        name: "foreign-handle-project",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const handleRun = spawnSync(
    driver,
    ["run", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(handleRun.status, 0, handleRun.stderr);
  const emittedHandleSource = readFileSync(
    resolve(handleProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(
    emittedHandleSource,
    /typedef ZOwnedHandle \* Z_Handle_ZOwnedHandle___z_owned_handle_close__;/,
  );
  assert.match(
    emittedHandleSource,
    /Z___z_Option_Z_Handle_ZOwnedHandle___z_owned_handle_close___from_nullable/,
  );
  assert.match(
    emittedHandleSource,
    /Z_Handle_ZOwnedHandle___z_owned_handle_close__ handle_ = NULL;/,
  );
  assert.match(
    emittedHandleSource,
    /z_owned_handle_create\(parameter_0, parameter_1\)/,
  );
  assert.match(
    emittedHandleSource,
    /z_owned_handle_read_with_policy\(owner_, Z_OWNED_HANDLE_POLICY\)/,
  );
  assert.match(
    emittedHandleSource,
    /z_owned_handle_apply_policy\(parameter_0, Z_OWNED_HANDLE_POLICY\)/,
  );
  assert.match(
    emittedHandleSource,
    /z_owned_handle_apply_callback_policy\(owner_, Z_OWNED_HANDLE_CALLBACK_POLICY\)/,
  );
  assert.match(
    emittedHandleSource,
    /z_owned_handle_has_null_tail\(owner_, NULL\)/,
  );
  assert.match(
    emittedHandleSource,
    /const char \* const label_ = \(\(const char \*\)\(z_owned_handle_unsigned_label\(owner_\)\)\)/,
  );
  assert.match(
    emittedHandleSource,
    /Z_String text_ = z_stage1_string_from_cstring\(label_\)/,
  );
  assert.match(
    emittedHandleSource,
    // A literal is already NUL-terminated static storage, passed as a C literal.
    /z_owned_handle_matches_label\(owner_, "value"\)/,
  );
  assert.match(
    emittedHandleSource,
    /if \(self == NULL \|\| \*self == NULL\) return;\s+z_owned_handle_close\(\*self\)/,
  );

  const handleContractPath = resolve(
    handleProject,
    "owned-handle-native.h.zd",
  );
  const handleContractSource = readFileSync(handleContractPath, "utf8");
  writeFileSync(
    handleContractPath,
    handleContractSource.replace(
      "fixed Z_OWNED_HANDLE_POLICY;",
      "fixed Z_OWNED_HANDLE_UNKNOWN;",
    ),
  );
  const unknownFixedParameter = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(unknownFixedParameter.status, 1);
  assert.match(
    unknownFixedParameter.stderr,
    /unknown foreign constant "Z_OWNED_HANDLE_UNKNOWN"/,
  );

  writeFileSync(
    handleContractPath,
    handleContractSource.replace(
      "fixed Z_OWNED_HANDLE_CALLBACK_POLICY;",
      "fixed Z_OWNED_HANDLE_WRONG_CALLBACK_POLICY;",
    ),
  );
  const mismatchedFixedCallbackParameter = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(mismatchedFixedCallbackParameter.status, 1);
  assert.match(
    mismatchedFixedCallbackParameter.stderr,
    /fixed foreign constant "Z_OWNED_HANDLE_WRONG_CALLBACK_POLICY" has type int \(\*\)\(void \*\), expected ZOwnedHandleCallbackPolicy/,
  );

  writeFileSync(
    handleContractPath,
    handleContractSource.replace(
      "policy: _ { fixed Z_OWNED_HANDLE_POLICY; }",
      "policy: null",
    ),
  );
  const scalarNullOnlyParameter = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(scalarNullOnlyParameter.status, 1);
  assert.match(
    scalarNullOnlyParameter.stderr,
    /null-only foreign parameter "policy" requires a C pointer parameter/,
  );
  writeFileSync(handleContractPath, handleContractSource);

  writeFileSync(
    handleContractPath,
    handleContractSource.replace(
      "export function z_owned_handle_read(in handle: _): _;",
      "export function z_owned_handle_read(in handle: _): view cstring;",
    ),
  );
  const mismatchedTextView = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(mismatchedTextView.status, 1);
  assert.match(
    mismatchedTextView.stderr,
    /native borrowed text producer "z_owned_handle_read" must return a character pointer/,
  );
  writeFileSync(handleContractPath, handleContractSource);

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const owner = native.z_owned_handle_open(42);
  if (owner == null) return 1;
  const child = Option.fromNullable(native.z_owned_handle_child(in owner));
  native.z_owned_handle_close(move owner);
  return match (in child) {
    some(value) => native.z_owned_child_read(in value);
    none => -1;
  };
}
`,
  );
  const ownerMoveWithLiveChild = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(ownerMoveWithLiveChild.status, 1);
  assert.match(
    ownerMoveWithLiveChild.stderr,
    /cannot move "owner" while view "child" is live/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const owner = native.z_owned_handle_open(42);
  if (owner == null) return 1;
  const child = Option.fromNullable(native.z_owned_handle_child(in owner));
  native.z_owned_handle_advance(in owner);
  return match (in child) {
    some(value) => native.z_owned_child_read(in value);
    none => -1;
  };
}
`,
  );
  const invalidationWithLiveChild = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidationWithLiveChild.status, 1);
  assert.match(
    invalidationWithLiveChild.stderr,
    /cannot call "z_owned_handle_advance" because it can invalidate views derived from "owner" while view "child" is live/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const owner = native.z_owned_handle_open(42);
  if (owner == null) return 1;
  {
    const child = native.z_owned_handle_child(in owner);
    if (child == null) return 2;
    if (native.z_owned_child_read(in child) != 43) return 3;
  }
  return native.z_owned_handle_advance(in owner) - 43;
}
`,
  );
  const invalidationAfterViewScope = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidationAfterViewScope.status, 0, invalidationAfterViewScope.stderr);

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const owner = native.z_owned_handle_open(42);
  if (owner == null) return 1;
  const label = native.z_owned_handle_label(in owner);
  native.z_owned_handle_advance(in owner);
  if (label == null) return 2;
  return native.z_owned_handle_read(in owner);
}
`,
  );
  const invalidationWithLiveText = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidationWithLiveText.status, 1);
  assert.match(
    invalidationWithLiveText.stderr,
    /cannot call "z_owned_handle_advance" because it can invalidate views derived from "owner" while view "label" is live/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const handle = native.z_owned_handle_open(42);
  if (handle == null) return 1;
  native.z_owned_handle_close(move handle);
  return native.z_owned_handle_read(in handle);
}
`,
  );
  const handleUseAfterMove = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(handleUseAfterMove.status, 1);
  assert.match(handleUseAfterMove.stderr, /use of moved value "handle"/);

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function exposeDefault(): native.ZOwnedHandle | null {
  return native.z_owned_handle_default();
}

function main(): i32 {
  return 0;
}
`,
  );
  const borrowedHandleReturn = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedHandleReturn.status, 1);
  assert.match(
    borrowedHandleReturn.stderr,
    /a borrowed native resource cannot be returned from Z code/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

struct StoredHandle {
  handle: native.ZOwnedHandle;
}

function main(): i32 {
  const handle = native.z_owned_handle_default();
  if (handle == null) return 1;
  const stored = StoredHandle({ handle });
  return native.z_owned_handle_read(in stored.handle);
}
`,
  );
  const borrowedHandleStorage = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedHandleStorage.status, 1);
  assert.match(
    borrowedHandleStorage.stderr,
    /a borrowed native resource cannot escape into owned storage or an owned value result/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const handle = native.z_owned_handle_default();
  if (handle == null) return 1;
  const inspect = (): i32 => native.z_owned_handle_read(in handle);
  return inspect();
}
`,
  );
  const borrowedHandleCapture = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedHandleCapture.status, 1);
  assert.match(
    borrowedHandleCapture.stderr,
    /borrowed native resource "handle" cannot escape into a closure/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const handle = native.z_owned_handle_default();
  if (handle == null) return 1;
  native.z_owned_handle_close(move handle);
  return 0;
}
`,
  );
  const borrowedHandleConsume = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedHandleConsume.status, 1);
  assert.match(
    borrowedHandleConsume.stderr,
    /cannot move a view because it does not own the referenced value/,
  );

  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const invalid = Option.fromNullable(native.z_owned_handle_default());
  return 0;
}
`,
  );
  const borrowedNullableLift = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedNullableLift.status, 1);
  assert.match(
    borrowedNullableLift.stderr,
    /Option\.fromNullable cannot lift a borrowed native resource into owned Option storage/,
  );

  writeFileSync(
    handleSource,
    `function main(): i32 {
  const invalid = Option.fromNullable(42);
  return 0;
}
`,
  );
  const invalidNullableLift = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidNullableLift.status, 1);
  assert.match(
    invalidNullableLift.stderr,
    /Option\.fromNullable expects T \| null, found i32/,
  );

  writeFileSync(
    resolve(handleProject, "owned-handle-native.h.zd"),
    `declare module "owned-handle-native.h" {
  export function z_owned_handle_default(): _ | null {
    borrowed;
  }
}
`,
  );
  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const handle = native.z_owned_handle_default();
  if (handle == null) return 1;
  return 0;
}
`,
  );
  const borrowedOnlyHandle = spawnSync(
    driver,
    ["run", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(borrowedOnlyHandle.status, 0, borrowedOnlyHandle.stderr);
  const borrowedOnlySource = readFileSync(
    resolve(handleProject, ".z-cache/run/program.c"),
    "utf8",
  );
  assert.match(
    borrowedOnlySource,
    /typedef ZOwnedHandle \* Z_Handle_ZOwnedHandle__;/,
  );
  assert.doesNotMatch(
    borrowedOnlySource,
    /Z_Z_Handle_ZOwnedHandle\w*_deinit/,
  );

  writeFileSync(
    resolve(handleProject, "owned-handle-native.h.zd"),
    `declare module "owned-handle-native.h" {
  export function z_owned_handle_open(value: _): _ | null {
    deinit z_owned_handle_read;
  }
}
`,
  );
  writeFileSync(
    handleSource,
    `import native from "owned-handle-native.h";

function main(): i32 {
  const handle = native.z_owned_handle_open(42);
  return 0;
}
`,
  );
  const invalidHandleRelease = spawnSync(
    driver,
    ["check", handleSource],
    {
      encoding: "utf8",
    },
  );
  assert.equal(invalidHandleRelease.status, 1);
  assert.match(
    invalidHandleRelease.stderr,
    /owned-handle-native\.h\.zd:2:19: error: "z_owned_handle_open" releases its result with "z_owned_handle_read", which must consume one ZOwnedHandle \*/,
  );
}, 300_000);

test("reads `@thread` attributes as executor affinity natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "thread-attribute-project");
  mkdirSync(project, { recursive: true });
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const place = (folder: string, fixture: string): string => {
    mkdirSync(resolve(project, folder), { recursive: true });
    const source = resolve(project, folder, "main.zs");
    writeFileSync(source, readFileSync(resolve(fixtures, fixture), "utf8"));
    return source;
  };
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });

  const attributes = place("attributes", "thread-attributes.zs");
  const run = native("run", attributes);
  assert.equal(run.status, 0, run.stderr);

  const file = place("file", "thread-attribute-file.zs");
  const fileRun = native("run", file);
  assert.equal(fileRun.status, 0, fileRun.stderr);
  const fileTest = native("test", file);
  assert.equal(fileTest.status, 0, fileTest.stderr);
  assert.match(fileTest.stdout, /1 passed; 0 failed/);
  // Without its opt-out, Size takes the file's main default, so the
  // any-thread function cannot read it.
  writeFileSync(file, readFileSync(file, "utf8").replace("@thread(any)\nstruct Size", "struct Size"));
  const unpinned = native("check", file);
  assert.equal(unpinned.status, 1, unpinned.stdout);
  assert.match(unpinned.stderr, /error\[Z0711\]: field "Size\.width" requires thread\.main executor context/);

  // Trait affinity exists only in the native compiler.
  const trait = resolve(project, "trait.zs");
  writeFileSync(trait, `@thread(main)
trait Screen {
  function draw(): i32;
}

@thread(main)
class Panel implements Screen {
  size: i32;

  function draw(): i32 {
    return this.size;
  }
}

@thread(main)
function main(): i32 {
  const panel = new Panel({ size: 0 });
  return panel.draw();
}
`);
  const traitRun = native("run", trait);
  assert.equal(traitRun.status, 0, traitRun.stderr);

  const misuse = resolve(project, "misuse.zs");
  for (const [source, expected] of attributeMisuse) {
    writeFileSync(misuse, source);
    const check = native("check", misuse);
    assert.equal(check.status, 1, source);
    assert.match(check.stderr, expected, source);
  }
}, 300_000);

test("runs `await f()` of a `@thread(main)` function on thread.main natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "awaited-hop-project");
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const place = (folder: string, fixture: string): string => {
    mkdirSync(resolve(project, folder), { recursive: true });
    const source = resolve(project, folder, "main.zs");
    writeFileSync(source, readFileSync(resolve(fixtures, fixture), "utf8"));
    return source;
  };

  // `await f()` hops only the call: the worker evaluates `publish(seed)`'s
  // argument and passes it into the function that runs the call on
  // thread.main.
  const hop = place("hop", "awaited-hop.zs");
  const emit = native("emit", hop);
  assert.equal(emit.status, 0, emit.stderr);
  assert.match(emit.stdout, /__z_hop_argument_0/);
  const run = native("run", hop);
  assert.equal(run.status, 0, run.stderr);

  // Member opt-out and closure attributes exist only in the native compiler.
  const optOut = place("opt-out", "thread-member-opt-out.zs");
  const optOutRun = native("run", optOut);
  assert.equal(optOutRun.status, 0, optOutRun.stderr);

  const misuse = resolve(project, "misuse.zs");
  const rejects = (source: string, expected: RegExp): void => {
    writeFileSync(misuse, source);
    const check = native("check", misuse);
    assert.equal(check.status, 1, source);
    assert.match(check.stderr, expected, source);
  };
  const publish = "@thread(main)\nfunction publish(value: i32): i32 {\n  return value + 1;\n}\n";
  rejects(
    `${publish}\n@thread(main)\nasync function main(): i32 {\n  return await publish(1);\n}\n`,
    /error\[Z0701\]: this call is already on thread\.main and cannot suspend; call it directly/,
  );
  rejects(
    `import { thread } from "std/thread";\n${publish}\n@thread(main)\nasync function main(): i32 {\n  const worker = thread.spawn((): i32 => publish(1));\n  return await worker;\n}\n`,
    /error\[Z0711\]: function "publish" requires thread\.main executor context/,
  );
  // A `@thread(main)` function value hops the same way.
  writeFileSync(
    misuse,
    `${publish}\nasync function run(operation: @thread(main) (value: i32) => i32): i32 {\n  return await operation(40);\n}\n\n@thread(main)\nasync function main(): i32 {\n  return (await run(publish)) - 41;\n}\n`,
  );
  const valueRun = native("run", misuse);
  assert.equal(valueRun.status, 0, valueRun.stderr);
  const window = readFileSync(resolve(fixtures, "thread-member-opt-out.zs"), "utf8");
  rejects(
    window.replace("    return this.id * 2;", "    return this.title.byteLength > 0 ? 1 : 0;"),
    /error\[Z0711\]: field "Window\.title" requires thread\.main executor context/,
  );
  rejects(
    window
      .replace("  function label(): i32 {\n    return this.id * 2;", "  function label(): Window {\n    return this;")
      .replace("window.label() + window.id", "window.id"),
    /`@thread\(any\)` method "Window\.label" may use `this` only to reach its type's `@thread\(any\)` members/,
  );
  rejects(
    window.replace("  readonly id: i32;", "  id: i32;"),
    /`@thread\(any\)` field "Window\.id" must be `readonly`: other threads read it while thread\.main runs/,
  );
  rejects(
    window.replace("@thread(main)\nclass Window", "class Window"),
    /`@thread\(any\)` on method "label" opts out of its type's `@thread\(main\)`, but its type is not marked `@thread\(main\)`/,
  );
  rejects(
    "type Callback = (value: i32) => i32;\n\n@thread(main)\nfunction main(): i32 {\n  const callback: Callback = @thread(main) (value: i32): i32 => value;\n  return callback(1);\n}\n",
    /closure is marked `@thread\(main\)`, but its expected function type names no thread/,
  );
  rejects(
    `${publish}\n@thread(main)\nfunction main(): i32 {\n  const anywhere = @thread(any) (value: i32): i32 => publish(value);\n  return anywhere(1);\n}\n`,
    /error\[Z0711\]: function "publish" requires thread\.main executor context/,
  );
  rejects(
    "@thread(main)\nfunction main(): i32 {\n  const value = @thread(main) 3;\n  return value;\n}\n",
    /`@thread` in an expression applies to a closure: `@thread\(main\) \(\) => \{ \.\.\. \}`/,
  );
}, 300_000);

test("keeps a shared value a worker captured alive after the worker natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "worker-shared-captures-project");
  mkdirSync(project, { recursive: true });
  const program = resolve(project, "main.zs");
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/native-worker-shared-captures.zs"), "utf8"));
  const binary = resolve(project, "main");
  const build = spawnSync(driver, ["build", program, binary], { encoding: "utf8" });
  assert.equal(build.status, 0, build.stderr);
  // Freed memory often still holds the value, so only the sanitizer is sure to see a use of it.
  const sanitized = `${binary}-sanitized`;
  const sanitizedBuild = spawnSync("clang", [
    "-x", "c", "-std=c11", "-O1", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", `${binary}.c`,
    "-o", sanitized, ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : ["-pthread"]),
  ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(sanitizedBuild.status, 0, sanitizedBuild.stderr);
  for (const executable of [binary, sanitized]) {
    const run = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr || String(run.signal));
    assert.equal(run.stdout, [
      "sync 10 11 21", "async 2 5 4", "accepted true", "cancelled true true false",
      "released 1", "worker 3", "released 2", "lock 7", "mutex true 117", "",
    ].join("\n"));
  }
}, 300_000);

test("hops from a worker spawned inside a closure scheduled on thread.main natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "scheduled-spawn-hop-project");
  mkdirSync(project, { recursive: true });
  const program = resolve(project, "main.zs");
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-scheduled-spawn-hop.zs"), "utf8"));
  const run = spawnSync(driver, ["run", program], { encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""), "persisted 17\n");

  // The executor is thread.main, through any name the import gives it; any
  // other argument, or a local that shadows the import, is reported where it
  // is written, as in Stage 0.
  const source = readFileSync(program, "utf8");
  const scheduled = "updates.schedule(thread.main, ";
  for (const [from, to, column] of [
    [scheduled, "updates.schedule(5, ", 36],
    [scheduled, 'updates.schedule("main", ', 36],
    [scheduled, "updates.schedule(presenter, ", 36],
    [scheduled, "updates.schedule(presenter.count, ", 46],
    [scheduled, "updates.schedule(thread.spawn, ", 43],
    ["  const control = ", "  const thread = 1; const control = ", 61],
  ] as const) {
    assert.ok(source.includes(from), from);
    writeFileSync(program, source.replace(from, to));
    const check = spawnSync(driver, ["check", program], { encoding: "utf8" });
    assert.equal(check.status, 1, `${to}: ${check.stderr}`);
    assert.ok(check.stderr.includes(`${program}:32:${column}: error[Z0710]: TaskScope.schedule currently requires thread.main`),
      `${to}: ${check.stderr}`);
  }
  writeFileSync(program, source.replace(`${scheduled}async move ()`, `${scheduled}async move (extra)`));
  const extra = spawnSync(driver, ["check", program], { encoding: "utf8" });
  assert.equal(extra.status, 1, extra.stderr);
  assert.ok(extra.stderr.includes("expected 0 closure parameter(s), found 1"), extra.stderr);
  writeFileSync(program, source.replace("import { thread }", "import { thread as threads }").replaceAll("thread.", "threads."));
  const aliased = spawnSync(driver, ["check", program], { encoding: "utf8" });
  assert.equal(aliased.status, 0, aliased.stderr);
}, 300_000);

test("runs work a worker's scope schedules on thread.main on main natively", () => {
  // The fixture reads pthread_main_np, which only Apple platforms provide.
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "scope-main-from-worker-project");
  mkdirSync(project, { recursive: true });
  const program = resolve(project, "main.zs");
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/native-taskscope-main-from-worker.zs"), "utf8"));
  const build = spawnSync(driver, ["build", program, resolve(project, "program")], { encoding: "utf8" });
  assert.equal(build.status, 0, build.stderr);

  // Each job runs on main, and close and cancel join it from the worker.
  // Repeated runs catch a lost cross-thread wake, which hangs.
  for (let attempt = 0; attempt < 10; attempt += 1) {
    const run = spawnSync(resolve(project, "program"), [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
    assert.equal(run.status, 0, run.stderr || String(run.signal));
    assert.equal(run.stdout, [
      "async job on main 1", "closed after the async job", "relay 1",
      "sync job on main 1", "sync 2",
      "async job on main 1", "closed after the async job", "nested 1",
      "pending job 1 started on main 1", "pending job released on main 1", "cancelled while pending", "cancelled 3", "",
    ].join("\n"));
  }
}, 300_000);

test("frees finished TaskScope operations and cancels them from other threads natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "scope-finished-jobs-project");
  mkdirSync(project, { recursive: true });
  const fixtures = [
    ["native-taskscope-finished-jobs", "accepted true\ncancel after the end false\nrequested false\n"],
    ["native-taskscope-cross-thread-cancel", "requested 50\nqueued 100, unwound 4\n"],
    ["native-taskscope-worker-scope", "requested 200, every started one unwound true\n"],
  ] as const;
  for (const [name, expected] of fixtures) {
    const program = resolve(project, `${name}.zs`);
    writeFileSync(program, readFileSync(resolve(projectRoot, `tests/fixtures/${name}.zs`), "utf8"));
    const binary = resolve(project, name);
    const build = spawnSync(driver, ["build", program, binary], { encoding: "utf8" });
    assert.equal(build.status, 0, build.stderr);
    // The address sanitizer reports a job touched after it was freed.
    const sanitized = `${binary}-sanitized`;
    const sanitizedBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-O1", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", `${binary}.c`,
      "-o", sanitized, ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : ["-pthread"]),
    ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(sanitizedBuild.status, 0, sanitizedBuild.stderr);
    // Repeated runs catch a lost cross-thread cancel, which hangs.
    for (let attempt = 0; attempt < 5; attempt += 1) {
      for (const executable of [binary, sanitized]) {
        const run = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
        assert.equal(run.status, 0, run.stderr || String(run.signal));
        assert.equal(run.stdout, expected);
      }
    }
  }
}, 300_000);

test("closes the TaskScopes a worker made when the worker ends natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "worker-ends-scopes-project");
  mkdirSync(project, { recursive: true });
  const fixtures = [
    ["native-taskscope-worker-ends", "helper: handed 1, ran 1, accepted after false\n"
      + "holder: handed 1, ran 2, accepted after false\nclass: handed 1, ran 3, accepted after false\n"
      + "cancelled: unwound 1, accepted after false\nfailed: code 7, unwound 2, accepted after false\n"
      + "returned: code 7, ran 4, accepted after false\n"],
    ["native-taskscope-worker-ends-race", "handed 1, every accepted operation ran or unwound true\n"],
  ] as const;
  for (const [name, expected] of fixtures) {
    const program = resolve(project, `${name}.zs`);
    writeFileSync(program, readFileSync(resolve(projectRoot, `tests/fixtures/${name}.zs`), "utf8"));
    const binary = resolve(project, name);
    const build = spawnSync(driver, ["build", program, binary], { encoding: "utf8" });
    assert.equal(build.status, 0, build.stderr);
    // The address sanitizer reports a scope or executor touched after it went.
    const sanitized = `${binary}-sanitized`;
    const sanitizedBuild = spawnSync("clang", [
      "-x", "c", "-std=c11", "-O1", "-fsanitize=address,undefined", "-fno-sanitize-recover=all", `${binary}.c`,
      "-o", sanitized, ...(process.platform === "darwin" ? ["-framework", "CoreFoundation"] : ["-pthread"]),
    ], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(sanitizedBuild.status, 0, sanitizedBuild.stderr);
    for (let attempt = 0; attempt < 5; attempt += 1) {
      for (const executable of [binary, sanitized]) {
        const run = spawnSync(executable, [], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
        assert.equal(run.status, 0, run.stderr || String(run.signal));
        assert.equal(run.stdout, expected);
      }
    }
  }
}, 300_000);

test("carries a main-isolated class through a worker opaquely natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-identity-crossing-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-identity-crossing.zs"), "utf8");
  const program = resolve(project, "main.zs");
  writeFileSync(program, source);

  // `await window.measure(...)` and a main function taking the window run on
  // thread.main. Each window is released once, on main, including the one
  // only an idle worker still holds.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(
    run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "total 27\nreleased idle\nidle 0\nreleased used\nused 7\nreleased main\n",
  );
  const emit = native("emit", program);
  assert.equal(emit.status, 0, emit.stderr);
  assert.match(emit.stdout, /_run_on_main\(storage, Z_Window_release_opaque, worker_context->window_\);\n  worker_context->window_ = NULL;/);

  const rejects = (from: string, to: string, expected: RegExp): void => {
    assert.ok(source.includes(from), from);
    writeFileSync(program, source.replace(from, to));
    const check = native("check", program);
    assert.equal(check.status, 1, to);
    assert.match(check.stderr, expected, to);
  };
  const opaque = /error\[Z0704\]: main-isolated capture "window" is only opaque while crossing a native thread boundary/;
  const placed = 'const placed = await window.measure("o");';
  rejects(placed, 'const placed = window.measure("o");',
    /error\[Z0711\]: method "Window\.measure" requires thread\.main executor context/);
  rejects(placed, "const kept = window;\n    const placed: usize = 5;", opaque);
  rejects(placed, "const kept = (): Window => window;\n    const placed: usize = 5;", opaque);
  // A nested closure can outlive the worker, so even a hop inside one is not placed.
  rejects(placed, 'const later = async (): usize => await window.measure("o");\n    const placed: usize = 5;', opaque);
  rejects("  const total = await worker;",
    "  const escaped = thread.spawn(async move (): Window => window);\n  const total = await worker;", opaque);
}, 300_000);

test("runs `@thread(main)` function values on thread.main and carries them through a worker natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-function-values-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-function-values.zs"), "utf8");
  const program = resolve(project, "main.zs");
  writeFileSync(program, source);

  // Plain, async, and throwing function values hop to thread.main from a
  // parameter. The worker's closure is released once, on main, when the
  // worker hands its last reference back, before main reads the result.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(
    run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "parameter 82\nreleased worker\nworker 10\n",
  );
  const emit = native("emit", program);
  assert.equal(emit.status, 0, emit.stderr);
  assert.match(emit.stdout, /if \(worker_context->measure_\.release != NULL\) Z_Task_usize_run_on_main\(storage, worker_context->measure_\.release, worker_context->measure_\.context\);\n  worker_context->measure_\.release = NULL;/);

  const rejects = (from: string, to: string, expected: RegExp): void => {
    assert.ok(source.includes(from), from);
    writeFileSync(program, source.replace(from, to));
    const check = native("check", program);
    assert.equal(check.status, 1, to);
    assert.match(check.stderr, expected, to);
  };
  const opaque = /error\[Z0704\]: main-isolated capture "measure" is only opaque while crossing a native thread boundary/;
  const call = "const measured = await measure(2);";
  rejects(call, "const measured = measure(2);", /error\[Z0711\]: function "measure" requires thread\.main executor context/);
  rejects(call, "const kept = measure;\n    const measured: usize = 8;", opaque);
  rejects(call, "const later = (): @thread(main) (extra: usize) => usize => measure;\n    const measured: usize = 8;",
    opaque);
  rejects("  return thread.spawn(async move (): usize => {",
    "  const escaped = thread.spawn(async move (): Publish => operation);\n  return thread.spawn(async move (): usize => {",
    /error\[Z0704\]: main-isolated capture "operation" is only opaque while crossing a native thread boundary/);
  rejects("@thread(main) move (extra", "@thread(main) (extra",
    /error\[Z0212\]: a borrowed capturing closure cannot become a function value; use move to own its environment/);
  rejects("  console.log(`parameter ${parameter}`);",
    "  console.log(`parameter ${parameter}`);\n  const operation: Publish = publish;\n  const direct = await operation(1);",
    /error\[Z0701\]: this call is already on thread\.main and cannot suspend; call it directly/);
  // A function value in a field would carry its whole holder across.
  const parameterHop = "// Not on thread.main, so each call through a function value hops there.";
  rejects(parameterHop,
    `struct Holder {\n  operation: Publish;\n}\n\nasync function runHeld(holder: Holder): i32 {\n  return await holder.operation(40);\n}\n\n${parameterHop}`,
    /error\[Z0700\]: a call through a function value held in a field or element cannot run on thread\.main from another thread yet/);
}, 300_000);

test("hops awaited main-only calls in assigned values and larger expressions natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-hop-shapes-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-hop-shapes.zs"), "utf8");
  const program = resolve(project, "main.zs");
  writeFileSync(program, source);

  // Assigned hops, two hops in one expression, and an expression-bodied
  // worker whose hop is one operand all run on thread.main.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(
    run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "run 236\nsettled 8\nsized 7\nvalued 7\nassigned 12\n",
  );

  // A worker's nested await whose result owns storage holds it until its
  // statement is done, as it does in a function.
  const method = "  function measure(suffix: String): usize {";
  const sized = '(await window.measure("ab")) + 1';
  assert.ok(source.includes(method) && source.includes(sized));
  writeFileSync(program, source
    .replace(method, `  function name(): String {\n    return copy this.title;\n  }\n\n${method}`)
    .replace(sized, "(await window.name()).byteLength"));
  const owned = native("run", program);
  assert.equal(owned.status, 0, owned.stderr);
  assert.match(owned.stdout, /^sized 4$/m);
}, 300_000);

test("hops an awaited `@thread(main)` call from a relay that a worker awaits natively", () => {
  // The fixture reads pthread_main_np, which only Apple platforms provide.
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-relay-hop-project");
  mkdirSync(project, { recursive: true });
  const program = resolve(project, "main.zs");
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-relay-hop.zs"), "utf8"));

  // The same output as Stage 0: every relay's callee runs on thread.main.
  const run = spawnSync(driver, ["run", program], { encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(
    run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "async 11\nsync 12\nnested 13\nmethod 14\nscope 15\ninner 16\nmain 17\n",
  );
}, 300_000);

test("evaluates an awaited hop's arguments on the calling thread natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-hop-arguments-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-hop-arguments.zs"), "utf8");
  const program = resolve(project, "main.zs");
  const output = (text: string): string => text.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  writeFileSync(program, source);

  // Arguments run on the worker in order: computed from values that never
  // cross, hopping on their own, and passed by `in`, `inout`, `out`, and `move`.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(output(run.stdout), "ordered 123\ndoubled 8\ncount 20\nfilled 3\ntotal 45\n");

  // A worker's own closure computes an argument there; only its result
  // crosses.
  const nested = "    const doubled = await double(await seed());";
  assert.ok(source.includes(nested));
  writeFileSync(program, source.replace(nested,
    "    const later = (): i32 => 4;\n    const doubled = await double(later());"));
  const closure = native("run", program);
  assert.equal(closure.status, 0, closure.stderr);
  assert.equal(output(closure.stdout), "ordered 123\ndoubled 8\ncount 20\nfilled 3\ntotal 45\n");

  // An argument that cannot cross threads cannot go to thread.main, even lent.
  const ticket = "@thread(main)\nfunction double(value: i32): i32 {";
  assert.ok(source.includes(ticket));
  for (const [parameter, argument] of [["ticket: Ticket", "ticket"], ["in ticket: Ticket", "ticket"]]) {
    writeFileSync(program, source
      .replace(ticket, `@thread(main)\nfunction keep(${parameter}): i32 {\n  return 4;\n}\n\n${ticket}`)
      .replace(nested, `    const doubled = await double(await keep(${argument}));`));
    const check = native("check", program);
    assert.equal(check.status, 1, parameter);
    assert.match(check.stderr, /error\[Z0704\]: an argument of type Ticket cannot cross to thread\.main/);
  }
}, 300_000);

test("hops awaited main-only calls from methods and the workers they spawn natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-method-hops-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const output = (text: string): string => text.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  const program = resolve(project, "main.zs");
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-method-hops.zs"), "utf8"));

  // Each worker a method spawns lifts as a frame and hops; so do the calls
  // of the method off thread.main. Methods on thread.main, by their own
  // `@thread(main)` or their type's, run theirs in place.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(output(run.stdout), "launcher launch 5\nlauncher sized 4\nlauncher settle 14\nlauncher placed 5\n"
    + "launcher onMain 3\nlauncher invoke 101\npanel launch 7\npanel settle 3\npanel placed 15\npanel direct 11\n");
  const emit = native("emit", program);
  assert.equal(emit.status, 0, emit.stderr);
  assert.equal(new Set(emit.stdout.match(/__z_worker_\d+/g)).size, 3);
  assert.equal(new Set(emit.stdout.match(/__z_executor_main_\d+/g)).size, 9);

  // A method returning its worker's Task, and a worker hopping through a
  // `@thread(main)` function value, which Stage 0 cannot run.
  writeFileSync(program, readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-method-hops-native.zs"), "utf8"));
  const nativeOnly = native("run", program);
  assert.equal(nativeOnly.status, 0, nativeOnly.stderr);
  assert.equal(output(nativeOnly.stdout),
    "launcher launch 5\nlauncher measured 7\npanel launch 7\npanel measured 7\n");
}, 300_000);

test("spawns workers from class constructors and deinit as from synchronous functions natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "constructor-workers-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  const output = (text: string): string => text.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  const program = resolve(project, "main.zs");
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/native-constructor-workers.zs"), "utf8");
  writeFileSync(program, source);

  // A dropped worker joins before the constructor returns, a block worker's
  // `return` is its own, an awaiting worker and a worker hopping back to
  // thread.main lift as frames, a Task held in a field joins when its object
  // is destroyed, and a deinit's dropped worker joins before the deinit ends.
  const run = native("run", program);
  assert.equal(run.signal, null, "the program hung");
  assert.equal(run.status, 0, run.stderr);
  assert.equal(output(run.stdout), "dropped worker 1\ndropped 1\nreturning worker 3\nreturning 2\n"
    + "awaiting worker 6\nawaiting 3\nholder made\nheld worker h\nholder gone\ncloser 5\nclosing worker 5\n"
    + "closer gone\npanel worker 5\npanel 4\n");
  const emit = native("emit", program);
  assert.equal(emit.status, 0, emit.stderr);
  assert.equal(new Set(emit.stdout.match(/__z_worker_\d+/g)).size, 3);

  // A `return` of the constructor's own still stops at the native boundary.
  const spawned = "    const worker = thread.spawn(move (): void => {\n      sleepMs(20);";
  assert.ok(source.includes(spawned));
  writeFileSync(program, source.replace(spawned, `    if (base > 0) return;\n${spawned}`));
  const direct = native("check", program);
  assert.equal(direct.status, 1);
  assert.match(direct.stderr,
    /error\[Z1000\]: explicit return from constructor for class "Dropped" is not executable in the first native constructor tier/);
}, 300_000);

test("reads crossed main-isolated members from another thread natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "main-member-access-project");
  mkdirSync(project, { recursive: true });
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const source = readFileSync(resolve(projectRoot, "tests/fixtures/thread-main-member-access.zs"), "utf8");
  const program = resolve(project, "main.zs");
  writeFileSync(program, source);

  // `@thread(any)` members are used in place; awaited field reads, field
  // paths, and calls hop to thread.main; owned nested await results live
  // until their statement is done.
  const run = native("run", program);
  assert.equal(run.status, 0, run.stderr);
  assert.equal(
    run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    "any 7 14 panel 5\nread 3 main 4 4 2\npath 7 inner 5\nnested 50 8\nmixed 5\nworker 14\nreport 7\nlengths 7\n",
  );

  // Each edit is a [from, to] replacement of the fixture.
  const rejects = (edits: Array<[string, string]>, expected: RegExp): void => {
    let edited = source;
    for (const [from, to] of edits) {
      assert.ok(edited.includes(from), from);
      edited = edited.replace(from, to);
    }
    writeFileSync(program, edited);
    const check = native("check", program);
    assert.equal(check.status, 1, edits.map(([, to]) => to).join("\n"));
    assert.match(check.stderr, expected);
  };
  const read = "    const count = await window.count;";
  const field = /error\[Z0711\]: field "Window\.count" requires thread\.main executor context/;
  const returned = (type: string): RegExp => new RegExp(
    `error\\[Z0712\\]: executor placement cannot return main-isolated type "${type}" to a non-main continuation`);
  // Without `await`, a read or a write stays on the worker.
  rejects([[read, "    const count = window.count;"]], field);
  rejects([[read, "    window.count = 4;\n    const count: i32 = 3;"]], field);
  rejects([[read, "    await window.count = 4;\n    const count: i32 = 3;"]],
    /error: an awaited value is never an assignment target; change state on thread\.main through an awaited method call/);
  const innerCount = "    const innerCount = await app.window.count;";
  rejects([[innerCount, "    const innerCount = app.window.count;"]],
    /error\[Z0711\]: field "Application\.window" requires thread\.main executor context/);
  // An ownership-bearing field is copied, as anywhere.
  rejects([["    const title = await copy window.title;", "    const title = await window.title;"]],
    /error\[Z0204\]: cannot move an ownership-bearing field or element out of its owner/);
  // A main-isolated value cannot come back to the worker.
  rejects([[innerCount, "    const inner = await app.window;\n    const innerCount: i32 = 5;"]], returned("Window"));
  rejects([
    ["  tags: Array<String>;\n", "  tags: Array<String>;\n  publish: @thread(main) (value: i32) => i32;\n"],
    ["    this.count = count;\n", "    this.count = count;\n    this.publish = (value: i32): i32 => value;\n"],
    [read, `${read}\n    const publish = await window.publish;`],
  ], returned("@thread\\(main\\) \\([^)]*: i32\\) => i32"));
  // A call in the receiver needs its own `await`, and its result is main's.
  const constructor = "  constructor(window: Window) {\n    this.window = window;\n  }\n";
  const currentWindow = [constructor,
    `${constructor}\n  function currentWindow(): Window {\n    return this.window;\n  }\n`] as [string, string];
  const measured = '    const measured = await app.window.measure("ab");';
  rejects([currentWindow, [measured, `${measured}\n    const unplaced = await app.currentWindow().measure("ab");`]],
    /error\[Z0711\]: method "Application\.currentWindow" requires thread\.main executor context/);
  rejects([currentWindow, [measured, `${measured}\n    const placed = await (await app.currentWindow()).measure("ab");`]],
    returned("Window"));
  // On thread.main the read is direct.
  rejects([["  const holder = new Holder(1);", "  const holder = new Holder(1);\n  const early = await window.count;"]],
    /error\[Z0701\]: this field read is already on thread\.main and cannot suspend; read it directly/);
  // `@thread(any)` members need no hop, and a nested closure can outlive the
  // worker, so it cannot reach them through the capture either.
  const id = "    const id = window.id;";
  rejects([[id, "    const id = await window.id;"]], /error: await requires an async call or Task value/);
  rejects([[id, "    const later = (): i32 => window.id;\n    const id = later();"]],
    /error\[Z0704\]: main-isolated capture "window" is only opaque while crossing a native thread boundary/);
}, 300_000);

test("keeps the main executor running while main waits for an async call natively", () => {
  const { directory, driver } = standaloneDriver();
  // Workers hop to thread.main while `main` waits for the async function and
  // method that spawned them; a wait that drove its own executor never ran
  // those hops and hung.
  const source = resolve(directory, "main-wait-runs-hops.zs");
  writeFileSync(source, readFileSync(resolve(projectRoot, "tests/fixtures/main-wait-runs-hops.zs"), "utf8"));
  const run = spawnSync(driver, ["run", source], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(run.signal, null, "the program hung");
  assert.equal(run.status, 0, run.stderr);
}, 300_000);

test("hops `await` of main-only Objective-C and C calls to thread.main natively", () => {
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });

  // Clang's `swift_attr("@UIActor")` and the `.zd` `@thread(main)` both mark
  // a C function or Objective-C method main-only; `await` runs it there.
  // executor-affinity.m answers -1000 from a main-only call reached off main.
  const emit = native("emit", resolve(fixtures, "foreign-awaited-hop.zs"));
  assert.equal(emit.status, 0, emit.stderr);
  const program = resolve(directory, "foreign-awaited-hop.m");
  writeFileSync(program, emit.stdout);
  const executable = resolve(directory, "foreign-awaited-hop");
  const build = spawnSync("xcrun", [
    "clang", "-fobjc-arc", "-x", "objective-c", program, resolve(fixtures, "executor-affinity.m"),
    "-I", fixtures, "-framework", "Foundation", "-framework", "CoreFoundation", "-o", executable,
  ], { encoding: "utf8" });
  assert.equal(build.status, 0, build.stderr);
  assert.equal(spawnSync(executable, { encoding: "utf8", timeout: 30_000 }).status, 0);

  const project = resolve(directory, "foreign-hop-misuse");
  mkdirSync(project, { recursive: true });
  for (const name of ["executor-affinity.h", "executor-affinity.h.zd"]) {
    writeFileSync(resolve(project, name), readFileSync(resolve(fixtures, name), "utf8"));
  }
  const misuse = resolve(project, "main.zs");
  const rejects = (body: string, expected: RegExp): void => {
    const source = `import native from "executor-affinity.h";\nimport { thread } from "std/thread";\n\n@thread(main)\nasync function main(): i32 {\n  const worker = thread.spawn(async (): isize => {\n    ${body}\n  });\n  return (await worker) > 0 ? 0 : 1;\n}\n`;
    writeFileSync(misuse, source);
    const check = native("check", misuse);
    assert.equal(check.status, 1, source);
    assert.match(check.stderr, expected, source);
  };
  // Without `await`, a worker cannot call a main-only C function.
  rejects("return native.z_annotated_main_only(1);", /error\[Z0711\]: function "z_annotated_main_only" requires thread\.main executor context/);
  rejects("return native.z_main_only(1);", /error\[Z0711\]: function "z_main_only" requires thread\.main executor context/);
  // A hop cannot hand main-isolated identity back to the worker.
  rejects(
    "const object = await native.ZAnnotatedMainObject.shared();\n    return 1;",
    /error\[Z0712\]: executor placement cannot return main-isolated type "native\.ZAnnotatedMainObject" to a non-main continuation/,
  );
}, 300_000);

test("reads `@abi(c)` and `@raw(c)` as the `c` modifier and a raw body natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "abi-raw-attribute-project");
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const native = (...args: string[]) => spawnSync(driver, args, { encoding: "utf8" });
  const emitted = ["abi-raw-attributes.zs", "abi-raw-attributes-old-spelling.zs"].map((fixture, index) => {
    mkdirSync(resolve(project, `${index}`), { recursive: true });
    const source = resolve(project, `${index}`, "main.zs");
    writeFileSync(source, readFileSync(resolve(fixtures, fixture), "utf8"));
    const emit = native("emit", source);
    assert.equal(emit.status, 0, emit.stderr);
    if (index == 0) {
      const run = native("run", source);
      assert.equal(run.status, 0, run.stderr);
      assert.match(run.stdout, /^5 3 true 3$/m);
    }
    // A raw body keeps its own source position: its `#line` directive and
    // column padding differ between the spellings.
    return emit.stdout.replace(/^#line .*$/gm, "").replace(/^[ \t]+$/gm, "");
  });
  assert.equal(emitted[0], emitted[1]);
}, 300_000);

test("keeps `@if` declarations and members only where their condition holds natively", () => {
  const { directory, driver } = standaloneDriver();
  const native = (...args: string[]) => spawnSync(driver, args, {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });
  const targetOs = process.platform === "darwin" ? "macos" : process.platform === "win32" ? "windows" : "linux";
  const targetArch = process.arch === "arm64" ? "arm64" : "x64";

  // Each `@if` keeps its re-export, import, constant, function, field, or
  // method only where its condition holds; the others are parsed and dropped,
  // so a missing file, header, type, or name in them is never resolved.
  const program = resolve(directory, "if-attribute");
  const build = native("build", resolve(projectRoot, "tests/fixtures/native-if-attribute/main.zs"), program);
  assert.equal(build.status, 0, build.stderr);
  assert.match(build.stdout, /compiled 3 Z modules/);
  const emitted = readFileSync(`${program}.c`, "utf8");
  for (const dead of ["MissingHandle", "MissingType", "neverDeclared", "absent"]) {
    assert.ok(!emitted.includes(dead), `@if emitted ${dead}`);
  }
  const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  const backend = { macos: "mac", linux: "linux", windows: "windows" }[targetOs];
  const unix = targetOs !== "windows";
  assert.equal(run.stdout, [
    `backend ${backend} family ${unix ? "unix" : "windows"} separator ${unix ? "/" : "\\"} line ${unix ? "lf" : "crlf"} arch ${targetArch}`,
    unix ? "main surface 7" : "main hwnd 7",
    "width 3",
    "",
  ].join("\n"));

  // A name no platform keeps is missing at the importer.
  const project = resolve(directory, "if-attribute-none");
  mkdirSync(project);
  writeFileSync(resolve(project, "lib.zs"),
    'import { target } from "std/target";\n@if(target.macos && target.linux)\nexport function only(): i32 { return 1; }\n');
  writeFileSync(resolve(project, "main.zs"),
    'import { only } from "./lib.zs";\nfunction main(): i32 { return only(); }\n');
  const none = native("check", resolve(project, "main.zs"));
  assert.equal(none.status, 1, none.stderr);
  assert.match(none.stderr, /module \.\/lib\.zs has no export only/);

  // The condition is decided when the module loads, and `@if` goes only on
  // declarations, fields, and methods.
  const header = 'import { target } from "std/target";\n';
  const main = "function main(): i32 { return 0; }";
  const errors: [string, string][] = [
    [`${header}import { build } from "std/build";\n@if(build.release)\nfunction f(): void {}\n${main}`,
      ":3:11: error[Z0620]: `@if` cannot read build facts"],
    [`${header}import { build } from "std/build";\nstruct P {\n  @if(build.release)\n  x: i32;\n}\n${main}`,
      ":4:13: error[Z0620]: `@if` cannot read build facts"],
    [`${header}@if(target.linxu)\nfunction f(): void {}\n${main}`,
      ':2:12: error[Z0501]: std/target has no fact "linxu"'],
    [`${header}function pick(): boolean { return true; }\n@if(pick())\nfunction f(): void {}\n${main}`,
      ":3:9: error[Z0620]: `@if` needs a condition known when the module loads"],
    [`@if(target.macos)\nfunction f(): void {}\n${main}`,
      ":1:5: error: unknown name target"],
    [`${header}@if(target.macos)\n@if(target.arm64)\nfunction f(): void {}\n${main}`,
      ":3:1: error: a declaration can have only one `@if` attribute; join the conditions with `&&`"],
    [`${header}@if(target.macos\nfunction f(): void {}\n${main}`,
      ":2:5: error: unterminated `@if` condition"],
    [`@if(true);\n${main}`,
      ":1:1: error: `@if` cannot modify a file; a file can only be marked `@thread(main);`"],
    [`${header}class A {\n  x: i32;\n  @if(target.macos)\n  constructor(x: i32) { this.x = x; }\n}\n${main}`,
      ":4:3: error: `@if` cannot modify a constructor; choose platform code inside it with `if comptime`"],
    [`${header}class A {\n  x: i32;\n  @if(target.macos)\n  deinit { }\n}\n${main}`,
      ":4:3: error: `@if` cannot modify a deinit block; choose platform code inside it with `if comptime`"],
    [`${header}trait T {\n  @if(target.macos)\n  function f(): void;\n}\n${main}`,
      ":3:3: error: `@if` cannot modify a trait requirement; every implementor must provide it"],
    [`${header}type F = @if(target.macos) () => void;\n${main}`,
      ":2:10: error: `@if` cannot modify a type"],
    [`${header}@if(target.windows || !target.windows)\nfunction f(): void {}\n@if(true)\nfunction f(): void {}\n${main}`,
      ":5:1: error[Z0603]: duplicate module binding f"],
    [`${header}struct P {\n  @if(true)\n  x: i32;\n  @if(!target.windows || target.windows)\n  x: i32;\n}\n${main}`,
      ':6:3: error: duplicate member "x" in struct "P"'],
    ["@thraed(main)\nfunction f(): void {}\n" + main,
      ":1:2: error: unknown attribute `@thraed`; the compiler attributes are `@thread`, `@if`, `@abi`, and `@raw`"],
  ];
  errors.forEach(([source, expected], position) => {
    const path = resolve(directory, `if-attribute-error-${position}.zs`);
    writeFileSync(path, `${source}\n`);
    const check = native("check", path);
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${path}${expected}`), `${expected}\n${check.stderr}`);
  });
}, 300_000);

test("names the C side of `@abi(c)` declarations and gives C-only functions an entry point natively", () => {
  const { directory, driver } = standaloneDriver();
  const native = (...args: string[]) => spawnSync(driver, args, {
    encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
  });

  // A library whose Z names differ from its C names, with C-only functions in
  // the entry module and in an imported one.
  const library = resolve(directory, "abi-names-library");
  mkdirSync(library);
  for (const file of ["library.zs", "helpers.zs", "z.json", "consumer.c"]) {
    copyFileSync(resolve(projectRoot, "tests/fixtures/abi-names-library", file), resolve(library, file));
  }
  const build = native("build", library);
  assert.equal(build.status, 0, build.stderr || String(build.error));
  const header = readFileSync(resolve(library, "build/zgeo.h"), "utf8");
  assert.match(header, /typedef struct ZGeoPoint \{\n  int32_t x;\n  int32_t y;\n\} ZGeoPoint;/);
  assert.match(header, /typedef int32_t ZGeoStatus;/);
  assert.match(header, /#define ZGeoStatus_negative \(\(ZGeoStatus\)0\)/);
  assert.match(header, /Z_API ZGeoPoint zgeo_translate\(ZGeoPoint point_, int32_t dx_, int32_t dy_\);/);
  assert.match(header, /Z_API ZGeoStatus zgeo_classify\(int32_t value_\);/);
  assert.match(header, /Z_API int32_t zgeo_private_sum\(int32_t left_, int32_t right_\);/);
  assert.match(header, /Z_API int32_t zgeo_helper_scale\(int32_t value_\);/);
  assert.doesNotMatch(header, /\b(?:add|answer|translate|classify)\(|\bPoint\b|\bStatus\b/);
  const consumer = resolve(library, "consumer");
  const compile = spawnSync("clang", [
    "-std=c11", "-Wall", "-Wextra", "-Werror", "-pthread",
    "-I", resolve(library, "build"), resolve(library, "consumer.c"),
    resolve(library, "build/libzgeo.a"), "-o", consumer,
  ], { encoding: "utf8", timeout: 30_000, killSignal: "SIGKILL" });
  assert.equal(compile.status, 0, compile.stderr);
  const consumed = spawnSync(consumer, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(consumed.status, 0, consumed.stderr || String(consumed.error));
  assert.equal(consumed.stdout, "add=5 answer=42 point=(11,22) negative=true private=6 helper=15\n");

  // Z callers keep the Z names, and a C-only function stays out of Z imports.
  const project = resolve(directory, "abi-names-run");
  mkdirSync(project);
  writeFileSync(resolve(project, "lib.zs"), [
    "@abi(c)",
    "function hidden_sum(left: i32, right: i32): i32 { return left + right; }",
    '@abi(c, name: "z_run_twice")',
    "export function twice(value: i32): i32 { return hidden_sum(value, value); }",
    "",
  ].join("\n"));
  writeFileSync(resolve(project, "main.zs"), [
    'import console from "std/console";',
    'import { twice } from "./lib.zs";',
    '@abi(c, name: "ZRunPair")',
    "struct Pair { left: i32; right: i32; }",
    '@abi(c, name: "z_run_local")',
    "export function local(pair: Pair): i32 { return pair.left * 10 + pair.right; }",
    "function main(): i32 {",
    "  console.log(`${twice(21)} ${local(Pair({ left: 4, right: 2 }))}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const run = native("run", resolve(project, "main.zs"));
  assert.equal(run.status, 0, run.stderr);
  assert.match(run.stdout, /^42 42$/m);
  writeFileSync(resolve(project, "importer.zs"),
    'import { hidden_sum } from "./lib.zs";\nfunction main(): i32 { return hidden_sum(1, 2); }\n');
  const importer = native("check", resolve(project, "importer.zs"));
  assert.equal(importer.status, 1);
  assert.match(importer.stderr, /module \.\/lib\.zs has no export hidden_sum/);

  const misuse = resolve(project, "misuse.zs");
  const main = "function main(): i32 { return 0; }\n";
  for (const [source, expected] of [
    ['@abi(c, name: "1bad")\nexport function f(): i32 { return 1; }\n', /`name:` in `@abi\(c, \.\.\.\)` must be a C identifier/],
    ['@abi(c, name: "int")\nexport function f(): i32 { return 1; }\n', /C export name "int" is not a valid public C identifier/],
    ['@abi(c, name: "g")\nexport function f(): i32 { return 1; }\n@abi(c)\nexport function g(): i32 { return 2; }\n', /duplicate C export symbol "g"/],
    ['@abi(c, name: "Shared")\nstruct A { x: i32; }\n@abi(c, name: "Shared")\nenum B: i32 { one, two }\n', /duplicate public C type name "Shared"/],
    ['@abi(c, name: "main")\nexport function start(): i32 { return 1; }\n', /`main` cannot also be published as a C export/],
    ['@abi(c, label: "x")\nexport function f(): i32 { return 1; }\n', /`@abi\(c, \.\.\.\)` takes only `name: "\.\.\."`/],
    ["@abi(c, name: f)\nexport function f(): i32 { return 1; }\n", /a C name string after `name:`/],
  ] as const) {
    writeFileSync(misuse, `${source}${main}`);
    const check = native("check", misuse);
    assert.equal(check.status, 1, source);
    assert.match(check.stderr, expected, source);
  }
}, 300_000);

test("shares reference-counted handles natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "shared-handle-project");
  mkdirSync(project);
  const source = resolve(project, "main.zs");
  for (const fixtureName of [
    "native-shared-handles.zs",
    "native-shared-handles.h",
    "native-shared-handles.h.zd",
  ]) {
    writeFileSync(
      resolve(project, fixtureName.endsWith(".zs") ? "main.zs" : fixtureName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(project, "z.json"),
    `${JSON.stringify({ target: { name: "shared-handle-project", entry: "main.zs" } })}\n`,
  );
  const run = spawnSync(driver, ["run", source], {
    encoding: "utf8",
  });
  assert.equal(run.status, 0, run.stderr);
  // Reference counts after a claimed result, an adopted full one, and a
  // borrowed one; then copies; then the container's release; then a borrowed
  // object no one has claimed. A handle read from a field or an array has one
  // more while the statement uses it. `live 0`: every reference Z took was released.
  assert.equal(
    run.stdout.split("\n").slice(-9).join("\n"),
    "1 1 2\n3 3 3\nmissing\nfound 3 4\n3 4 3\nheld 2\nleft 1\nlive 0\n",
  );

  const contractPath = resolve(project, "native-shared-handles.h.zd");
  const contractSource = readFileSync(contractPath, "utf8");
  for (const [contract, expected] of [
    [
      contractSource.replace(
        "  export function z_shared_new_floating(value: _): _ {\n    unclaimed;\n  }",
        "  export function z_shared_new_floating(value: _): _;",
      ),
      /native shared handle producer "z_shared_new_floating" must declare owned, borrowed, or unclaimed result ownership/,
    ],
    [
      contractSource.replace("    claim z_shared_ref_sink;\n", ""),
      /"z_shared_new_floating" returns an unclaimed ZSharedObject, but the type names no `claim` function/,
    ],
    [
      contractSource.replace("    owned;", "    deinit z_shared_unref;"),
      /foreign function "z_shared_new_full" returns shared ZSharedObject, which its type releases; replace `deinit z_shared_unref;` with `owned;`, `borrowed;`, or `unclaimed;`/,
    ],
    [
      contractSource.replace("    claim z_shared_ref_sink;", "    claim z_shared_ref_sink;\n    copy;"),
      /shared foreign type "ZSharedObject" copies by share and cannot also declare copy or move/,
    ],
    [
      contractSource.replace("    share z_shared_ref;", "    share z_shared_create;"),
      /native handle share "z_shared_create" must take one pointer value/,
    ],
  ] as const) {
    writeFileSync(contractPath, contract);
    const check = spawnSync(driver, ["check", source], {
      encoding: "utf8",
    });
    assert.equal(check.status, 1, check.stdout);
    assert.match(check.stderr, expected);
  }
}, 300_000);

test("lets a C handle type extend another, and asks the object on the way down natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "handle-extends-project");
  mkdirSync(project);
  const source = resolve(project, "main.zs");
  for (const fixtureName of [
    "native-handle-extends.zs",
    "native-handle-extends.h",
    "native-handle-extends.h.zd",
  ]) {
    writeFileSync(
      resolve(project, fixtureName.endsWith(".zs") ? "main.zs" : fixtureName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(project, "z.json"),
    `${JSON.stringify({ target: { name: "handle-extends-project", entry: "main.zs" } })}\n`,
  );
  const run = spawnSync(driver, ["run", source], { encoding: "utf8" });
  assert.equal(run.status, 0, run.stderr);
  // The last object alive is the one the container keeps.
  assert.deepEqual(run.stdout.split("\n").filter((line) => !line.startsWith("compiled ")), [
    "11 1", "button 1, toggle 1, label 30", "2 0", "3 3 3", "61 33 20 -10", "4 3 3",
    "kept a button 3", "not a button", "nothing", "5 2", "7 8", "visited 3", "1 live", "",
  ]);

  // The object is asked once for each result, each `instanceof`, and each
  // callback, and never on the way up.
  const main = (body: string): string =>
    `import console from "std/console";\nimport ui from "./native-handle-extends.h";\nfunction run(): void {\n${body}\n}\nfunction main(): i32 { run(); return 0; }\n`;
  const runs: Array<[string, number, RegExp]> = [
    ["  const button = ui.button_new(1);\n  ui.part_resize(button, 2);\n  const part: ui.Part = button;\n"
      + "  console.log(`${part instanceof ui.Button} ${ui.part_question_count()}`);", 0, /^true 2$/m],
    ["  const button = ui.button_impostor();\n  ui.button_press(button);", 134,
      /Z runtime error: button_impostor gave an object that is not a Button/],
    ["  const label = ui.label_new(1);\n  ui.part_visit(label, (visited): void => ui.button_press(visited));", 134,
      /Z runtime error: a C callback gave an object that is not a Button/],
  ];
  for (const [body, status, output] of runs) {
    writeFileSync(source, main(body));
    const result = spawnSync(driver, ["run", source], { encoding: "utf8" });
    if (status === 0) assert.equal(result.status, 0, result.stderr);
    else assert.notEqual(result.status, 0, result.stdout);
    assert.match(result.stdout + result.stderr, output);
  }

  const refused: Array<[string, RegExp]> = [
    ["  const label = ui.label_new(1);\n  ui.button_press(label);", /Label/],
    ["  const label = ui.label_new(1);\n  const button: ui.Button = label;\n  ui.button_press(button);", /Label/],
    ["  const label = ui.label_new(1);\n  if (label instanceof ui.Part) return;",
      /every ui\.Label is a ui\.Part; instanceof has nothing to check/],
    ["  const label = ui.label_new(1);\n  if (label instanceof ui.Button) return;",
      /instanceof expects a type that extends ui\.Label on the right/],
    ["  const part: ui.Part = ui.label_new(1);\n  if (part instanceof ui.Plain) return;",
      /nothing can ask an object whether it is a ui\.Plain: its declaration has no `when` test/],
  ];
  for (const [body, expected] of refused) {
    writeFileSync(source, main(body));
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${body}\n${check.stdout}`);
    assert.match(check.stderr, expected);
  }

  writeFileSync(source, main("  console.log(`${ui.part_live_count()}`);"));
  const contractPath = resolve(project, "native-handle-extends.h.zd");
  const contractSource = readFileSync(contractPath, "utf8");
  for (const [from, to, expected] of [
    ["extends Part {\n    when part_is_a(this, button_type());", "extends Panel {\n    when part_is_a(this, button_type());",
      /"Button" extends "Panel", which/],
    ["when part_is_a(this, button_type());", "when part_is_a(this, button_kind());", /button_kind/],
    ["when part_is_a(this, button_type());", "when part_is_a(this);", /part_is_a/],
    ["when part_kind(this) == PART_LABEL;", "when part_kind(this) == PART_WINDOW;", /PART_WINDOW/],
    ["when part_kind(this) == PART_LABEL;", "share part_ref;", /when/],
    ["export function button_new(width: _): Button", "export function button_new(width: _): Plain",
      /"button_new" returns a Part, and nothing can ask it whether it is a Plain: that type has no `when` test/],
    ["export function part_live_count(): _;", "export function part_live_count(): Button;",
      /"part_live_count" does not return an object, so not a Button/],
  ] as const) {
    assert.ok(contractSource.includes(from), from);
    writeFileSync(contractPath, contractSource.replace(from, to));
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${to}\n${check.stdout}`);
    assert.match(check.stderr, expected);
  }
}, 300_000);

test("calls COM objects from their C header alone natively", () => {
  const { directory, driver } = standaloneDriver();
  const lines = (output: string): string[] =>
    output.split("\n").filter((line) => line.length > 0 && !/^(compiled|cache hit) /.test(line));
  const run = (fixtureName: string): string[] => {
    const result = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures", fixtureName)], {
      encoding: "utf8", timeout: 120_000,
    });
    assert.equal(result.status, 0, result.stderr || `${result.signal}`);
    return lines(result.stdout);
  };
  // Every object and text that a call gave is let go, and every closure an
  // object kept: the last line counts them.
  for (const name of ["native-com-objects", "native-com-handlers", "native-com-corrections", "native-com-ids",
    "native-windows-strings"]) {
    const expected = readFileSync(resolve(projectRoot, `tests/fixtures/${name}.txt`), "utf8");
    assert.deepEqual(run(`${name}.zs`), lines(expected), name);
  }
  // A program that also names a file takes the text helpers once: Windows
  // compiled two copies of them.
  const emitted = spawnSync(driver, ["emit", resolve(projectRoot, "tests/fixtures/native-com-objects.zs")], {
    encoding: "utf8", timeout: 120_000, maxBuffer: 64 * 1024 * 1024,
  });
  assert.equal(emitted.status, 0, emitted.stderr);
  assert.equal(emitted.stdout.match(/wchar_t \*z_com_wide_counted\(const char \*text/g)?.length, 1);
  // A new object, then an old one, which doesn't have the newer interface.
  assert.deepEqual(run("native-com-queries.zs"), [
    "newer true false", "printed 2 7", "borrowed Quill false, early Quill!, kept Quill!",
    "condition true pair Quill!/Quill! closures true", "maybe Quill! none", "counted 2 searched 2",
    "chosen 5 1 replaced Quill! Quill!", "left 0 0",
    "newer false false", "printed 2 7", "borrowed old, early too old, kept nothing",
    "condition false pair not both closures false", "maybe none none", "counted 0 searched 0",
    "chosen 2 1 replaced kept", "left 0 0",
  ]);

  const project = resolve(directory, "com-project");
  mkdirSync(project);
  const source = resolve(project, "main.zs");
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-com-objects.h"), resolve(project, "page.h"));
  const main = (parameters: string, body: string): string =>
    `import com from "./page.h";\nfunction use(${parameters}): void throws com.HRESULT { ${body} }\nfunction main(): i32 { return 0; }\n`;
  const refused: Array<[string, string, RegExp]> = [
    ["in page: com.IPage", "page.Release();", /has no method Release/],
    ["in page: com.IPage", "page.get_Zoom();", /throwing call requires/],
    ["in page: com.IPage", "try page.put_Settings(page);", /expected com\.IPageSettings, found com\.IPage/],
    ["in settings: com.IPageSettings2", "const is = settings instanceof com.IPageSettings;",
      /every com\.IPageSettings2 is a com\.IPageSettings; instanceof has nothing to check/],
    ["in page: com.IPage", "const is = page instanceof com.IPageBuffers;",
      /nothing can ask an object whether it is a com\.IPageBuffers: the header has no IID for it/],
    ["in buffers: com.IPageBuffers", "try buffers.CopyTitle();", /has no method CopyTitle: Z leaves it out, as its argument "\w+" \(.*\) has no type in Z/],
    ["in buffers: com.IPageBuffers", "try buffers.CopyPixels(4);", /has no method CopyPixels: Z leaves it out, as its argument "\w+" \(.*\) has no type in Z/],
    ["in buffers: com.IPageBuffers", "try buffers.get_Name();",
      /has no method get_Name: Z leaves it out, as its BSTR is a String in Z, which needs SysAllocStringLen, SysStringLen, and SysFreeString, and the header does not declare them all/],
    ["in buffers: com.IPageBuffers", "try buffers.GetSize();", /has no method GetSize/],
    ["", "try com.CopyPageTitle();", /no checked function "CopyPageTitle"/],
  ];
  for (const [parameters, body, expected] of refused) {
    writeFileSync(source, main(parameters, body));
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${body}\n${check.stdout}`);
    assert.match(check.stderr, expected, body);
  }

  // The interface a call is asked for, and the ids it takes.
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-com-ids.h"), resolve(project, "page.h"));
  const asked: Array<[string, RegExp]> = [
    ["const shape = try com.FindShape(3);",
      /name the interface that "FindShape" should give, as a type argument or as the type of its result/],
    ["const shape = try com.FindShape<i32>(3);", /"FindShape" gives the COM interface that a call names, and i32 is not one/],
    ["const shape = try com.FindShape<com.GUID>(3);", /gives the COM interface that a call names, and com\.GUID is not one/],
    ["const secret = try com.FindShape<com.ISecret>(3);",
      /"FindShape" cannot ask for a com\.ISecret: the header has no IID for it/],
    ["const shape = try list.GetAt(0);", /name the interface that ".*GetAt" should give/],
    ["const shape: com.IShape = try list.GetAt<com.IUnknown>(0);", /expected com\.IShape, found com\.IUnknown/],
    ["const count = try list.Counts(4);", /expected com\.GUID, found i32/],
    ["const count = try list.CountsAny(com.CLSID_Square, 1);", /has no method CountsAny: Z leaves it out/],
    ["const shape = try list.Swap<com.IShape>(0);", /has no method Swap: Z leaves it out/],
  ];
  for (const [body, expected] of asked) {
    writeFileSync(source, main("in list: com.IShapeList", body));
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${body}\n${check.stdout}`);
    assert.match(check.stderr, expected, body);
  }
  writeFileSync(source, main("", ""));
  for (const [line, expected] of [
    ["export function FindShape(sides: _, riid: _, out ppv: _): void throws _;",
      /a line for "FindShape" leaves off its last two parameters: the interface that a call names stands for them/],
    ["export function IShapeList.GetAt(index: _): void throws _;", /"IShapeList\.GetAt" gives its output as the result/],
    ["export function IShapeList.Begin(): _;", /has 0 parameters but Clang reports 3/],
    ["export function IShapeList.Counts(kind: _ | null): _;", /parameter "kind" cannot be sometimes null/],
  ] as Array<[string, RegExp]>) {
    writeFileSync(resolve(project, "page.h.zd"), `declare module "page.h" {\n  ${line}\n}\n`);
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${line}\n${check.stdout}`);
    assert.match(check.stderr, expected, line);
  }
  rmSync(resolve(project, "page.h.zd"));

  copyFileSync(resolve(projectRoot, "tests/fixtures/native-com-handlers.h"), resolve(project, "page.h"));
  const misused: Array<[string, RegExp]> = [
    ["try view.add_Visiting((sender) => {});", /expected 2 closure parameter\(s\), found 1/],
    ["const name = `a ${1}`; try view.add_Visiting((sender, args) => { const seen = name.byteLength; });",
      /a borrowed capturing closure cannot become a function value; use move/],
    ["try view.add_Closed( (sender, args) => { const unknown = args.lpVtbl; });",
      /cannot access a member through nullable receiver/],
    ["try view.add_Visiting(view);", /expected \(.*\) => void throws com\.HRESULT, found com\.IView/],
  ];
  for (const [body, expected] of misused) {
    writeFileSync(source, main("in view: com.IView", body));
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${body}\n${check.stdout}`);
    assert.match(check.stderr, expected, body);
  }
  writeFileSync(source, `import com from "./page.h";
function use(): void throws com.HRESULT {
  const view = try com.CreateView();
  try view.add_Visiting((sender, args) => {});
  try com.VisitElsewhere(view);
}
function main(): i32 { match (attempt use()) { success => return 0; failure(status) => return 1; } }
`);
  const elsewhere = spawnSync(driver, ["run", source], { encoding: "utf8", timeout: 60_000 });
  assert.notEqual(elsewhere.status, 0);
  assert.match(elsewhere.stderr, /the closure given to com\.IView\.add_Visiting was called on another thread than the one that gave it/);

  // What a contract line can't say about a COM call, or says wrong.
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-com-corrections.h"), resolve(project, "page.h"));
  writeFileSync(source, main("", ""));
  const blocked = /a line for the COM call "INode\.get_Parent" has no block/;
  for (const [line, expected] of [
    ["export type INode extends IUnknown;", /"INode" is a COM interface; Z takes its rules from the header/],
    ["export function INode.Missing(): _;", /page\.h\.zd:2:\d+: .*the header has no COM method "INode\.Missing"/],
    ["export function INode.get_Parent(): _ { owned; }", blocked],
    ["export function INode.get_Parent(parent: _): _;", /"parent" is the output of "INode\.get_Parent"; name it with out, or leave it off/],
    ["export function INode.get_Parent(out parent: _): void throws _;",
      /output "parent" is missing when the call fails; write out parent: _ \| null/],
    ["export function INode.get_Parent(): HRESULT;", /"INode\.get_Parent" gives its output as the result, so its line ends with _/],
    ["export function INode.get_Name(): _ | null;", /the result of "INode\.get_Name" is a String, which cannot be null/],
    ["export function INode.GetHeader(index: _, out name: _): _;", /has 2 parameters but Clang reports 3/],
    // The names come from the header's text, past its comments.
    ["export function INode.put_Parent(in other: _): _;", /parameter "other" does not match Clang parameter "parent"/],
    ["export function INode.put_Icon(in icon: _, name: _): _;", /parameter "name" does not match Clang parameter "description"/],
    ["export function INode.put_Parent(parent: _): _;", /parameter "parent" requires the in capability/],
    ["export function INode.put_Name(name: _ | null): _;", /parameter "name" cannot be sometimes null; write name: null/],
    ["export function INode.Refresh(): void throws _ { success 0; }", /every code below zero fails a COM call/],
    ["export function INode.CountOwners(in other: _): HRESULT;", /"INode\.CountOwners" returns ULONG; write _ for its result/],
    ["export function node_is_icon(in icon: _): void throws _;", /requires at least one success value/],
    // A handler's arguments come from its caller.
    ["export function IPaintHandler.Invoke(node: null, in brush: _, in icon: _, note: _): _;",
      /argument "node" of a handler comes from its caller; write in node: _ \| null/],
    ["export function IPaintHandler.Invoke(in node: _, in brush: _, in icon: _, note: _ | null): _;",
      /argument "note" of a handler cannot be null in Z; write note: _/],
    ["export function IStartedHandler.Invoke(errorCode: _, in node: _): _;",
      /argument "node" is missing when the status is a failure; write in node: _ \| null/],
    // A struct that C reads through a pointer is lent, and never missing.
    ["export function INode2.Clip(area: _): _;",
      /argument "area" \(LPCNODEAREA\) may be one NodeArea or an array of them; a \.zd line with in area: _ says it is one/],
    ["export function INode2.SetArea(in area: _ | null): _;", /parameter "area" cannot be sometimes null/],
  ] as Array<[string, RegExp]>) {
    writeFileSync(resolve(project, "page.h.zd"), `declare module "page.h" {\n  ${line}\n}\n`);
    const check = spawnSync(driver, ["check", source], { encoding: "utf8" });
    assert.equal(check.status, 1, `${line}\n${check.stdout}`);
    assert.match(check.stderr, expected, line);
  }
  // Without a line it may be an array, so the method is left out.
  rmSync(resolve(project, "page.h.zd"));
  writeFileSync(source, main("in node: com.INode2", "node.SetArea(com.NodeArea({ left: 0.0, right: 1.0 }));"));
  const unsaid = spawnSync(driver, ["check", source], { encoding: "utf8" });
  assert.equal(unsaid.status, 1, unsaid.stdout);
  assert.match(unsaid.stderr, /has no method SetArea: Z leaves it out, as its argument "area" \(const NodeArea \*\) may be one NodeArea or an array of them/);
  // What a call fills in: Z drops a text and an object itself, and a handle only
  // when a line says how.
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-windows-strings.h"), resolve(project, "strings.h"));
  const strings = resolve(project, "strings.zs");
  writeFileSync(strings, 'import com from "./strings.h";\nfunction main(): i32 { return 0; }\n');
  for (const [line, expected] of [
    ["ILabel.Split(at: _, out head: _ | null { deinit WindowsDeleteString; }, out tail: _): void throws _;",
      /output "head" of "ILabel\.Split" is a String, which Z already drops; leave deinit off/],
    ["ILabel.MakePen(width: _, out pen: _ { deinit close_pen; }): void throws _;",
      /output "pen" is missing when the call fails; write out pen: _ \| null \{ deinit close_pen; \}/],
    ["ILabel.MakePen(width: _, out pen: _ | null { deinit Missing; }): void throws _;", /Missing/],
    ["ILabel.Draw(in pen: _ { deinit close_pen; }): _;", /output "pen" requires the out capability/],
    ["CreateLabel(text: _, out label: _ | null { deinit close_pen; }): void throws _;",
      /output "label" of "CreateLabel" is a COM object, which Z releases itself; leave deinit off/],
    ["WindowsDeleteString(text: _): void throws _;", /an HSTRING is a String in Z, which drops it; WindowsDeleteString cannot be called/],
  ] as Array<[string, RegExp]>) {
    writeFileSync(resolve(project, "strings.h.zd"), `declare module "strings.h" {\n  export function ${line}\n}\n`);
    const check = spawnSync(driver, ["check", strings], { encoding: "utf8" });
    assert.equal(check.status, 1, `${line}\n${check.stdout}`);
    assert.match(check.stderr, expected, line);
  }
  // One that its line says is never null stops the program when it is.
  writeFileSync(resolve(project, "page.h.zd"), 'declare module "page.h" {\n'
    + "  export function IPaintHandler.Invoke(in node: _ | null, in brush: _, in icon: _, note: _): _;\n}\n");
  writeFileSync(source, `import com from "./page.h";
function use(): void throws com.HRESULT {
  const root = try com.CreateNode("root");
  try com.PaintNode(root, true, (node, brush, icon, note) => {});
}
function main(): i32 { match (attempt use()) { success => return 0; failure(status) => return 1; } }
`);
  const forgotten = spawnSync(driver, ["run", source], { encoding: "utf8", timeout: 60_000 });
  assert.notEqual(forgotten.status, 0);
  assert.match(forgotten.stderr, /the closure given to PaintNode was called without its argument 2/);
}, 300_000);

test("asks a loop condition that can throw before every pass natively", () => {
  const { driver } = standaloneDriver();
  const run = spawnSync(driver, ["run", resolve(projectRoot, "tests/fixtures/throwing-loop-conditions.zs")], {
    encoding: "utf8", timeout: 60_000,
  });
  assert.equal(run.status, 0, run.stderr || `${run.signal}`);
  assert.deepEqual(run.stdout.split("\n").filter((line) => !line.startsWith("compiled ")), [
    "count 2", "count past the end", "found 103", "found past the end",
    // The condition's temporary is released before the pass it asked for.
    "released 1", "pass 1", "released 2", "pass 2", "released 3", "tagged 3",
    "released 4", "pass 4", "tagged past the end",
    // `continue`, `break`, and `select` release what their `if` asked about.
    "released 1", "released 2", "released 12", "released 3", "released 13", "released 23", "left 31",
    "nested 6", "",
  ]);
}, 120_000);

test("owns typedef handles with untyped releases and keyword-named native parameters natively", () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "typedef-handle-project");
  mkdirSync(project);
  const source = resolve(project, "main.zs");
  for (const fixtureName of [
    "native-typedef-handles.zs",
    "native-typedef-handles.h",
    "native-typedef-handles.h.zd",
  ]) {
    writeFileSync(
      resolve(project, fixtureName.endsWith(".zs") ? "main.zs" : fixtureName),
      readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"),
    );
  }
  writeFileSync(
    resolve(project, "z.json"),
    `${JSON.stringify({ target: { name: "typedef-handle-project", entry: "main.zs" } })}\n`,
  );
  const run = spawnSync(driver, ["run", source], {
    encoding: "utf8",
  });
  assert.equal(run.status, 0, run.stderr);
  // Every created handle is released: 3 texts through `const void *`, 2 buffers
  // through `void *`, 1 node through its typed release, and 1 object through a
  // `void *` typedef (GLib's gpointer).
  assert.equal(run.stdout.split("\n").at(-2), "4 234 5 7 9 6 8 1123");

  const contractPath = resolve(project, "native-typedef-handles.h.zd");
  const contractSource = readFileSync(contractPath, "utf8");
  for (const [contract, expected] of [
    [
      contractSource.replace(
        "  export function z_typedef_released_count(): _;",
        "  export function z_typedef_released_count(): _;\n  export function z_typedef_release(move value: _): _;",
      ),
      /native-typedef-handles\.h\.zd:\d+:\d+: error: native Z declaration move parameter "value" of "z_typedef_release" is an untyped C pointer; name a release like this with deinit and leave it undeclared/,
    ],
    [
      // `void *` would drop the handle's const.
      contractSource.replace("deinit z_typedef_release;", "deinit z_typedef_buffer_free;"),
      /native-typedef-handles\.h\.zd:\d+:\d+: error: native handle deinit "z_typedef_buffer_free" consumes void \*, expected ZTypedefTextRef/,
    ],
    [
      // A `void *` typedef drops it too.
      contractSource.replace("deinit z_typedef_release;", "deinit z_typedef_object_unref;"),
      /native-typedef-handles\.h\.zd:\d+:\d+: error: native handle deinit "z_typedef_object_unref" consumes ZTypedefPointer, expected ZTypedefTextRef/,
    ],
    [
      // A typed release must be declared `move`; the error shows the line.
      contractSource.replace("  export function z_typedef_node_free(move node: _): _;\n", ""),
      /native-typedef-handles\.h\.zd:\d+:\d+: error: "\w+" releases its result with "z_typedef_node_free", which must consume one ZTypedefNode \*; declare its parameter `move` to state that it does: export function z_typedef_node_free\(move node: _\): _;/,
    ],
  ] as const) {
    writeFileSync(contractPath, contract);
    const check = spawnSync(driver, ["check", source], {
      encoding: "utf8",
    });
    assert.equal(check.status, 1, check.stdout);
    assert.match(check.stderr, expected);
  }
}, 300_000);

test("resolves header imports from the importing module, not the working directory, natively", () => {
  const { directory, driver } = standaloneDriver();
  // Clang looks up `-include` in its working directory before any -I path, so
  // these same-named headers beside the compiler's cwd used to win.
  const workingDirectory = resolve(directory, "module-relative-headers");
  const project = resolve(workingDirectory, "project");
  mkdirSync(project, { recursive: true });
  writeFileSync(resolve(workingDirectory, "probe.h"), "int z_probe_from_working_directory(void);\n");
  writeFileSync(resolve(workingDirectory, "stdio.h"), "int z_probe_shadowed_stdio(void);\n");
  writeFileSync(resolve(project, "probe.h"), "static inline int z_probe_from_module(void) { return 7; }\n");
  writeFileSync(resolve(project, "main.zs"), [
    'import probe from "./probe.h";',
    'import stdio from "stdio.h";',
    "",
    "function main(): i32 {",
    '  stdio.printf("module %d\\n", probe.z_probe_from_module());',
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const run = spawnSync(driver, ["run", "project/main.zs"], {
    cwd: workingDirectory,
    encoding: "utf8",
  });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout.split("\n").at(-2), "module 7");
}, 300_000);

test("reads native handle addresses with usize.addressOf natively", () => {
  const { directory, driver } = standaloneDriver();
  const native = (command: string, file: string) => spawnSync(driver, [command, file], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  const printed = (stdout: string) => stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  // A borrowed C handle, owned `.zd` hotkey handles (directly, through an `in`
  // parameter, and in a class field), and a CF-style shared handle whose
  // reference count stays 1: each address is the one C sees, and only the
  // matching hotkey's event data names it. The same holds in an async frame
  // and on thread.main. Every hotkey is still released exactly once. An
  // Objective-C object's address is its NSObject hash, also across an await.
  const handles = native("run", resolve(projectRoot, "tests/fixtures/native-handle-address.zs"));
  assert.equal(handles.status, 0, handles.stderr);
  assert.equal(printed(handles.stdout), [
    "target true", "hotkeys true true true true false", "field true false", "unregistered inside 0",
    "unregistered 2", "shared true 1", "async true", "main true", "unregistered 2", "",
  ].join("\n"));
  if (process.platform === "darwin") {
    const objects = native("run", resolve(projectRoot, "tests/fixtures/native-handle-address-objc.zs"));
    assert.equal(objects.status, 0, objects.stderr);
    assert.equal(printed(objects.stdout), "objc true false\nasync true\nmain true\n");
  }
  // Z values, nullable handles, unbound temporaries, and writable capabilities
  // are rejected at the operand.
  const project = resolve(directory, "handle-address-project");
  mkdirSync(project, { recursive: true });
  for (const fixtureName of ["native-handle-address.h", "native-handle-address.h.zd"]) {
    writeFileSync(resolve(project, fixtureName), readFileSync(resolve(projectRoot, "tests/fixtures", fixtureName), "utf8"));
  }
  const source = resolve(project, "main.zs");
  for (const [statement, expected] of [
    ["const counter = new Counter({ n: 1 }); const address = usize.addressOf(in counter);",
      "4:77: error: usize.addressOf requires an imported native handle or Objective-C object; Counter is a Z value, and Z does not expose the address of its storage"],
    ["const count: usize = 5; const address = usize.addressOf(in count);",
      "4:62: error: usize.addressOf requires an imported native handle or Objective-C object; usize is a Z value, and Z does not expose the address of its storage"],
    ["let hotKey; try native.z_address_register(1, out hotKey); const address = usize.addressOf(in hotKey);",
      "4:96: error: usize.addressOf requires a non-null handle, found native.ZAddressHotKeyRef | null; narrow it first"],
    ["let hotKey; try native.z_address_register(1, out hotKey); const maybe = Option.fromNullable(hotKey); const address = usize.addressOf(in maybe);",
      "4:139: error: usize.addressOf requires a non-null handle, found Option<native.ZAddressHotKeyRef>; narrow it first"],
    ["const address = usize.addressOf(in native.z_address_application_target());",
      "4:73: error: usize.addressOf borrows a stored handle; pass a binding or field that holds it, as `in handle`"],
    ["let hotKey; try native.z_address_register(1, out hotKey); if (hotKey == null) throw -1; const address = usize.addressOf(inout hotKey);",
      "4:123: error: inout is not valid for an immutable borrow"],
  ] as const) {
    writeFileSync(source, [
      'import native from "native-handle-address.h";',
      "class Counter { n: i32; }",
      "function probe(): i32 throws i32 {",
      `  ${statement}`,
      "  return 0;",
      "}",
      "function main(): i32 { return 0; }",
      "",
    ].join("\n"));
    const check = native("check", source);
    assert.equal(check.status, 1, statement);
    assert.ok(check.stderr.includes(`${source}:${expected}`), check.stderr);
  }
}, 300_000);

test("runs only the requested tests when one project runs several at once natively", async () => {
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "parallel-tests");
  mkdirSync(project, { recursive: true });
  writeFileSync(resolve(project, "z.json"), JSON.stringify({ target: { name: "parallel-tests", entry: "one.test.zs" } }));
  for (const name of ["one", "two"]) {
    writeFileSync(
      resolve(project, `${name}.test.zs`),
      `import { expect } from "std/test";\n\ntest "${name}" {\n  expect(1 + 1).toEqual(2);\n}\n`,
    );
  }
  // Every run used to build .z-cache/test/tests, so one could start the
  // program another had just written and report its tests as passed.
  const runs = await Promise.all(["one", "two", "one", "two", "one", "two"].map((name) =>
    new Promise<{ name: string; status: number | null; output: string }>((done) => {
      const child = spawn(driver, ["test", `${name}.test.zs`], { cwd: project });
      let output = "";
      child.stdout.on("data", (chunk) => { output += chunk; });
      child.stderr.on("data", (chunk) => { output += chunk; });
      child.on("close", (status) => done({ name, status, output }));
    })));
  for (const { name, status, output } of runs) {
    assert.equal(status, 0, output);
    assert.match(output, new RegExp(`^test ${name} \\.\\.\\. ok$`, "m"));
    assert.ok(!output.includes(`test ${name === "one" ? "two" : "one"} `), output);
  }
  // Only the last run's program and C stay.
  assert.deepEqual(readdirSync(resolve(project, ".z-cache/test")).sort(), ["tests", "tests.c"]);
}, 300_000);

test("compiles a multi-module Z application through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const applicationSource = resolve(
    projectRoot,
    "tests/fixtures/self-host-emit-modules/main.zs",
  );
  const checking = spawnSync(
    driver,
    [
      "check",
      applicationSource.replace(
        "/self-host-emit-modules/",
        "/self-host-emit-modules/../self-host-emit-modules/",
      ),
    ],
    { encoding: "utf8" },
  );
  assert.equal(checking.status, 0, checking.stderr);
  assert.match(checking.stdout, /checked 2 Z modules/);

  const emittedSource = resolve(directory, "emitted.c");
  const emitting = spawnSync(
    driver,
    ["emit", applicationSource, emittedSource],
    { encoding: "utf8" },
  );
  assert.equal(emitting.status, 0, emitting.stderr);
  assert.match(emitting.stdout, /emitted 2 Z modules/);
  const emittedApplicationSource = readFileSync(emittedSource, "utf8");
  assert.match(emittedApplicationSource, /int32_t main\(void\)/);
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_usize_to_i32\(widened_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_i32_to_usize\(signed_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /const int64_t wideSigned_ = \(\(int64_t\)\(signed_\)\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_i64_to_i32\(wideSigned_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_i64_to_u64\(wideSigned_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_u64_to_i64\(unsignedWide_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /uint64_t z_stage1_checked_convert_i64_to_u64\(int64_t value\) \{\n  if \(value < 0\) abort\(\);/,
  );
  assert.match(
    emittedApplicationSource,
    /int64_t z_stage1_checked_convert_u64_to_i64\(uint64_t value\) \{\n  if \(value > \(uint64_t\)INT64_MAX\) abort\(\);/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_divide_i64\(z_stage1_checked_subtract_i64\(wideMaximum_,/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_add_i64\(z_stage1_checked_multiply_i64\(wideSigned_,/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_negate_i64\(wideMaximum_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_subtract_i64\(wideMinimum_,/,
  );
  assert.match(
    emittedApplicationSource,
    /const int32_t minimum_ = (?:INT32_MIN|-2147483648);/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_checked_convert_usize_to_u8\(native_\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_wrapping_add_u8\(maximum_, 1\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_wrapping_subtract_u8\(wrappedAdd_, 1\)/,
  );
  assert.match(
    emittedApplicationSource,
    /z_stage1_wrapping_multiply_u8\(maximum_, 2\)/,
  );

  const application = resolve(directory, "application");
  const compilation = spawnSync(
    driver,
    ["build", applicationSource, application],
    { encoding: "utf8" },
  );
  assert.equal(compilation.status, 0, compilation.stderr);
  assert.match(compilation.stdout, /compiled 2 Z modules/);
  assert.equal(existsSync(`${application}.c`), true);

  const execution = spawnSync(application, [], { encoding: "utf8" });
  assert.equal(execution.status, 42, execution.stderr);

  const narrowingSource = resolve(directory, "native-narrowing.zs");
  const narrowingApplication = resolve(directory, "native-narrowing");
  writeFileSync(
    narrowingSource,
    "function main(): i32 {\n"
      + "  const signed: i32 = -1;\n"
      + "  return i32(u8(signed));\n"
      + "}\n",
  );
  const narrowingCompilation = spawnSync(
    driver,
    ["build", narrowingSource, narrowingApplication],
    { encoding: "utf8" },
  );
  assert.equal(
    narrowingCompilation.status,
    0,
    narrowingCompilation.stderr,
  );
  const narrowingExecution = spawnSync(
    narrowingApplication,
    [],
    { encoding: "utf8" },
  );
  assert.notEqual(narrowingExecution.status, 0);

  const floatingConversionSource = resolve(
    directory,
    "native-floating-conversion.zs",
  );
  writeFileSync(
    floatingConversionSource,
    'import math from "std/math";\n'
      + "function main(): i32 {\n"
      + "  const width: u32 = 42;\n"
      + "  const native = f64(width);\n"
      + "  return i32(u32(math.trunc(native + 0.75)));\n"
      + "}\n",
  );
  const floatingConversionCheck = spawnSync(
    driver,
    ["check", floatingConversionSource],
    { encoding: "utf8" },
  );
  assert.equal(
    floatingConversionCheck.status,
    0,
    floatingConversionCheck.stderr,
  );
  const floatingConversionApplication = resolve(
    directory,
    "native-floating-conversion",
  );
  const floatingConversionBuild = spawnSync(
    driver,
    ["build", floatingConversionSource, floatingConversionApplication],
    { encoding: "utf8" },
  );
  assert.equal(floatingConversionBuild.status, 0, floatingConversionBuild.stderr);
  const floatingConversionExecution = spawnSync(
    floatingConversionApplication,
    [],
    { encoding: "utf8" },
  );
  assert.equal(floatingConversionExecution.status, 42, floatingConversionExecution.stderr);
}, 300_000);

test("builds manifest and package projects through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const applicationSource = resolve(projectRoot, "tests/fixtures/self-host-emit-modules/main.zs");
  const cExportProject = resolve(projectRoot, "examples/interop/c/z-export");
  const manifestProject = resolve(directory, "manifest-project");
  const manifestInclude = resolve(manifestProject, "include");
  const manifestLibrary = resolve(manifestProject, "lib");
  mkdirSync(manifestInclude, { recursive: true });
  mkdirSync(manifestLibrary, { recursive: true });
  writeFileSync(
    resolve(manifestProject, "main.zs"),
    [
      'import { answer } from "./value.zs";',
      "function main(): i32 { return answer(); }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(manifestProject, "value.zs"),
    "export function answer(): i32 { return 42; }\n",
  );
  const nativeLibrarySource = resolve(manifestProject, "native.c");
  const nativeLibraryObject = resolve(manifestLibrary, "native.o");
  const nativeLibraryArchive = resolve(manifestLibrary, "libzmanifest.a");
  writeFileSync(nativeLibrarySource, "int z_manifest_fixture(void) { return 1; }\n");
  const nativeLibraryCompilation = spawnSync(
    "clang",
    ["-c", nativeLibrarySource, "-o", nativeLibraryObject],
    { encoding: "utf8" },
  );
  assert.equal(nativeLibraryCompilation.status, 0, nativeLibraryCompilation.stderr);
  const nativeLibraryArchiving = spawnSync(
    "ar",
    ["rcs", nativeLibraryArchive, nativeLibraryObject],
    { encoding: "utf8" },
  );
  assert.equal(nativeLibraryArchiving.status, 0, nativeLibraryArchiving.stderr);
  const manifest = {
    target: {
      name: "manifest-application",
      entry: "main.zs",
      ...(process.platform === "darwin"
        ? { platform: "macos", minimumVersion: "14.0" }
        : {}),
      includeDirectories: ["include", "include"],
      link: {
        directories: ["lib", "lib"],
        libraries: ["zmanifest", "zmanifest"],
        ...(process.platform === "darwin"
          ? { frameworks: ["Foundation", "Foundation"] }
          : {}),
      },
    },
  };
  writeFileSync(
    resolve(manifestProject, "z.json"),
    `${JSON.stringify(manifest, null, 2)}\n`,
  );
  const manifestApplication = resolve(directory, "manifest-application");
  const manifestCompilation = spawnSync(
    driver,
    ["build", resolve(manifestProject, "main.zs"), manifestApplication],
    { encoding: "utf8" },
  );
  assert.equal(manifestCompilation.status, 0, manifestCompilation.stderr);
  const manifestExecution = spawnSync(manifestApplication, [], { encoding: "utf8" });
  assert.equal(manifestExecution.status, 42, manifestExecution.stderr);

  const manifestProjectCheck = spawnSync(
    driver,
    ["check", manifestProject],
    { encoding: "utf8" },
  );
  assert.equal(
    manifestProjectCheck.status,
    0,
    manifestProjectCheck.stderr,
  );
  const defaultManifestProjectCheck = spawnSync(
    driver,
    ["check"],
    { cwd: manifestProject, encoding: "utf8" },
  );
  assert.equal(
    defaultManifestProjectCheck.status,
    0,
    defaultManifestProjectCheck.stderr,
  );
  // A manifest path that names the project directory itself: "." from the
  // directory the compiler runs in used to normalize to an empty path.
  const selfIncludeProject = resolve(directory, "self-include-project");
  mkdirSync(selfIncludeProject);
  writeFileSync(resolve(selfIncludeProject, "main.zs"), "function main(): i32 { return 0; }\n");
  writeFileSync(
    resolve(selfIncludeProject, "z.json"),
    `${JSON.stringify({ target: { name: "self-include", entry: "main.zs", includeDirectories: ["."] } })}\n`,
  );
  const selfIncludeCheck = spawnSync(driver, ["check"], { cwd: selfIncludeProject, encoding: "utf8" });
  assert.equal(selfIncludeCheck.status, 0, selfIncludeCheck.stderr);
  const manifestFileCheck = spawnSync(
    driver,
    ["check", resolve(manifestProject, "value.zs")],
    { encoding: "utf8" },
  );
  assert.equal(manifestFileCheck.status, 0, manifestFileCheck.stderr);
  // Per-platform native requirements (native only): the entry for the platform
  // being built joins the common ones, in a dependency's library.native too,
  // and its include directories reach header import. The other platforms'
  // entries name directories and libraries that do not exist, so applying one
  // would fail the build.
  const platformsHost = process.platform === "darwin" ? "macos" : process.platform === "win32" ? "windows" : "linux";
  const platformsProject = resolve(directory, "platforms-project");
  const platformsDependency = resolve(platformsProject, "dep");
  mkdirSync(resolve(platformsProject, "lib"), { recursive: true });
  mkdirSync(resolve(platformsDependency, "lib"), { recursive: true });
  for (const [folder, name, value] of [[platformsProject, "zplatform", 40], [platformsDependency, "zplatformdep", 2]] as const) {
    const source = resolve(folder, `${name}.c`);
    const object = resolve(folder, `${name}.o`);
    writeFileSync(source, `int ${name}_value(void) { return ${value}; }\n`);
    const compiled = spawnSync("clang", ["-c", source, "-o", object], { encoding: "utf8" });
    assert.equal(compiled.status, 0, compiled.stderr);
    const archived = spawnSync("ar", ["rcs", resolve(folder, "lib", `lib${name}.a`), object], { encoding: "utf8" });
    assert.equal(archived.status, 0, archived.stderr);
    mkdirSync(resolve(folder, "include"));
    writeFileSync(resolve(folder, "include", `${name}.h`), `int ${name}_value(void);\n`);
  }
  const platformEntries = (real: object, missing: (platform: string) => object) =>
    Object.fromEntries(["macos", "linux", "windows"].map((platform) => [platform, platform === platformsHost ? real : missing(platform)]));
  writeFileSync(resolve(platformsDependency, "index.zs"), "import native from \"zplatformdep.h\";\nexport function answer(): i32 {\n  return native.zplatformdep_value();\n}\n");
  writeFileSync(resolve(platformsDependency, "z.json"), `${JSON.stringify({
    package: { name: "platformdep", version: "1.0.0" },
    library: { entry: "index.zs", native: { platforms: platformEntries(
      { includeDirectories: ["include"], link: { directories: ["lib"], libraries: ["zplatformdep"] } },
      (platform) => ({ includeDirectories: [`missing-${platform}`], link: { libraries: [`zplatformdep_${platform}_missing`] } }),
    ) } },
  })}\n`);
  writeFileSync(resolve(platformsProject, "main.zs"), "import native from \"zplatform.h\";\nimport { answer } from \"platformdep\";\nfunction main(): i32 {\n  return native.zplatform_value() + answer();\n}\n");
  writeFileSync(resolve(platformsProject, "z.json"), `${JSON.stringify({
    target: { name: "platforms-application", entry: "main.zs", platforms: platformEntries(
      { includeDirectories: ["include"], link: { directories: ["lib"], libraries: ["zplatform"], ...(platformsHost === "macos" ? { frameworks: ["Foundation"] } : {}) } },
      (platform) => ({ link: { directories: [`missing-${platform}`], libraries: [`zplatform_${platform}_missing`] } }),
    ) },
    dependencies: { platformdep: { path: "./dep" } },
  })}\n`);
  const platformsApplication = resolve(directory, "platforms-application");
  const platformsBuild = spawnSync(driver, ["build", resolve(platformsProject, "main.zs"), platformsApplication], { encoding: "utf8" });
  assert.equal(platformsBuild.status, 0, platformsBuild.stderr);
  const platformsRun = spawnSync(platformsApplication, [], { encoding: "utf8" });
  assert.equal(platformsRun.status, 42, platformsRun.stderr);
  // Frameworks are Apple's: one listed for another platform is an error on
  // every machine, and a common one is an error when building for another
  // platform (here a manifest's target.platform).
  const platformsBase = { name: "app", entry: "main.zs" };
  const platformsErrors: [string, string][] = [
    [JSON.stringify({ target: { ...platformsBase, platforms: { freebsd: {} } } }),
      ':1:66: error: z.json target.platforms contains unknown platform "freebsd"; use "macos", "linux", or "windows"'],
    ['{ "target": { "name": "app", "entry": "main.zs", "platforms": { "macos": {}, "macos": {} } } }',
      ':1:86: error: z.json target.platforms lists "macos" twice'],
    [JSON.stringify({ target: { ...platformsBase, platforms: { linux: { link: { flags: [] } } } } }),
      ':1:81: error: z.json target.platforms.linux.link contains unknown field "flags"'],
    [JSON.stringify({ target: { ...platformsBase, platforms: { linux: { link: { frameworks: ["AppKit"] } } } } }),
      ':1:1: error: z.json target.platforms.linux.link.frameworks lists "AppKit", but frameworks exist only on Apple platforms; list it under target.platforms.macos.link.frameworks'],
    [JSON.stringify({ target: { ...platformsBase, platform: "linux", minimumVersion: "6.0", link: { frameworks: ["AppKit"] } } }),
      ':1:1: error: z.json target.link.frameworks lists "AppKit", but frameworks exist only on Apple platforms and this build is for linux; list it under target.platforms.macos.link.frameworks'],
    [JSON.stringify({ package: { name: "p", version: "1.0.0" }, library: { entry: "main.zs", native: { platforms: { windows: { link: { frameworks: ["Cocoa"] } } } } } }),
      ':1:1: error: z.json library.native.platforms.windows.link.frameworks lists "Cocoa", but frameworks exist only on Apple platforms; list it under library.native.platforms.macos.link.frameworks'],
    [JSON.stringify({ target: { ...platformsBase, platforms: { [platformsHost]: { includeDirectories: ["nope"] } } } }),
      `:1:1: error: z.json target.platforms.${platformsHost}.includeDirectories directory `],
  ];
  platformsErrors.forEach(([manifestText, expected], position) => {
    const errorProject = resolve(directory, `platforms-error-${position}`);
    mkdirSync(errorProject);
    writeFileSync(resolve(errorProject, "main.zs"), "function main(): i32 { return 0; }\n");
    writeFileSync(resolve(errorProject, "z.json"), manifestText);
    const errorCheck = spawnSync(driver, ["check"], { cwd: errorProject, encoding: "utf8" });
    assert.equal(errorCheck.status, 1, errorCheck.stderr);
    assert.ok(errorCheck.stderr.includes(`z.json${expected}`), errorCheck.stderr);
  });
  // pkgConfig (native only): pkg-config's flags for a package map onto Z's
  // settings and reach header import, compilation and linking. A dependency's
  // library.native.pkgConfig supplies the include directory and define, and
  // the project's own platform entry supplies the library. A fake pkg-config
  // named by PKG_CONFIG stands in for the real one.
  const pkgVendor = resolve(directory, "pkg-config-vendor");
  mkdirSync(resolve(pkgVendor, "include"), { recursive: true });
  mkdirSync(resolve(pkgVendor, "lib"), { recursive: true });
  writeFileSync(resolve(pkgVendor, "include", "zpc.h"), "#ifndef ZPC_VALUE\n#error ZPC_VALUE is not defined\n#endif\nint zpc_value(void);\nstatic inline int zpc_define(void) { return ZPC_VALUE; }\n");
  writeFileSync(resolve(pkgVendor, "zpc.c"), "int zpc_value(void) { return 2; }\n");
  const pkgObjectBuild = spawnSync("clang", ["-c", resolve(pkgVendor, "zpc.c"), "-o", resolve(pkgVendor, "zpc.o")], { encoding: "utf8" });
  assert.equal(pkgObjectBuild.status, 0, pkgObjectBuild.stderr);
  const pkgArchive = spawnSync("ar", ["rcs", resolve(pkgVendor, "lib", "libzpc.a"), resolve(pkgVendor, "zpc.o")], { encoding: "utf8" });
  assert.equal(pkgArchive.status, 0, pkgArchive.stderr);
  // pkg-config treats a backslash as an escape, so the fake prints forward slashes.
  const pkgInclude = resolve(pkgVendor, "include").replaceAll("\\", "/");
  const pkgLib = resolve(pkgVendor, "lib").replaceAll("\\", "/");
  const fakePkgConfig = resolve(directory, process.platform === "win32" ? "fake-pkg-config.exe" : "fake-pkg-config");
  writeFileSync(resolve(directory, "fake-pkg-config.c"), [
    "#include <stdio.h>",
    "#include <string.h>",
    "int main(int argc, char **argv) {",
    "  if (argc != 3) return 2;",
    "  const int cflags = strcmp(argv[1], \"--cflags\") == 0;",
    `  if (strcmp(argv[2], "zpc") == 0) { puts(cflags ? ${JSON.stringify(`-I${pkgInclude} -DZPC_VALUE=40 -mfpmath=sse -Wno-unused`)} : ${JSON.stringify(`-L${pkgLib}`)}); return 0; }`,
    `  if (strcmp(argv[2], "zpclink") == 0) { puts(cflags ? "" : ${JSON.stringify(`-lzpc -pthread -Wl,-rpath,${pkgLib}`)}); return 0; }`,
    "  if (strcmp(argv[2], \"zpcbad\") == 0) { puts(cflags ? \"-include stdio.h\" : \"\"); return 0; }",
    "  return 1;",
    "}",
    "",
  ].join("\n"));
  const fakeBuild = spawnSync("clang", [resolve(directory, "fake-pkg-config.c"), "-o", fakePkgConfig], { encoding: "utf8" });
  assert.equal(fakeBuild.status, 0, fakeBuild.stderr);
  const pkgEnvironment = { ...process.env, PKG_CONFIG: fakePkgConfig };
  const pkgProject = resolve(directory, "pkg-config-project");
  const pkgDependency = resolve(pkgProject, "dep");
  mkdirSync(pkgDependency, { recursive: true });
  writeFileSync(resolve(pkgDependency, "index.zs"), "import zpc from \"zpc.h\";\nexport function answer(): i32 {\n  return zpc.zpc_define() + zpc.zpc_value();\n}\n");
  writeFileSync(resolve(pkgDependency, "z.json"), `${JSON.stringify({
    package: { name: "pcdep", version: "1.0.0" },
    library: { entry: "index.zs", native: { pkgConfig: ["zpc"] } },
  })}\n`);
  writeFileSync(resolve(pkgProject, "main.zs"), "import { answer } from \"pcdep\";\nfunction main(): i32 {\n  return answer();\n}\n");
  writeFileSync(resolve(pkgProject, "z.json"), `${JSON.stringify({
    target: { name: "pkg-config-application", entry: "main.zs", platforms: platformEntries(
      { pkgConfig: ["zpclink"] },
      (platform) => ({ pkgConfig: [`zpc_${platform}_missing`] }),
    ) },
    dependencies: { pcdep: { path: "./dep" } },
  })}\n`);
  const pkgApplication = resolve(directory, "pkg-config-application");
  const pkgBuild = spawnSync(driver, ["build", resolve(pkgProject, "main.zs"), pkgApplication], { encoding: "utf8", env: pkgEnvironment });
  assert.equal(pkgBuild.status, 0, pkgBuild.stderr);
  const pkgRun = spawnSync(pkgApplication, [], { encoding: "utf8" });
  assert.equal(pkgRun.status, 42, pkgRun.stderr);
  const pkgErrors: [object, string][] = [
    [{ target: { ...platformsBase, pkgConfig: ["zpcbad"] } },
      ':1:1: error: z.json target.pkgConfig lists "zpcbad", but pkg-config gives it the flag "-include", which Z does not accept'],
    [{ target: { ...platformsBase, platforms: { [platformsHost]: { pkgConfig: ["nope"] } } } },
      `:1:1: error: z.json target.platforms.${platformsHost}.pkgConfig lists "nope", but "pkg-config --cflags nope" exited with code 1`],
    [{ target: { ...platformsBase, pkgConfig: ["-x"] } },
      ':1:61: error: z.json target.pkgConfig must contain pkg-config package names such as "gtk4"'],
  ];
  pkgErrors.forEach(([manifest, expected], position) => {
    const errorProject = resolve(directory, `pkg-config-error-${position}`);
    mkdirSync(errorProject);
    writeFileSync(resolve(errorProject, "main.zs"), "function main(): i32 { return 0; }\n");
    writeFileSync(resolve(errorProject, "z.json"), JSON.stringify(manifest));
    const errorCheck = spawnSync(driver, ["check"], { cwd: errorProject, encoding: "utf8", env: pkgEnvironment });
    assert.equal(errorCheck.status, 1, errorCheck.stderr);
    assert.ok(errorCheck.stderr.includes(`z.json${expected}`), errorCheck.stderr);
  });
  // cmd.exe's exit code for a missing program varies with the path, so the
  // could-not-run error is checked where a shell reports 127.
  if (process.platform !== "win32") {
    const missingProgram = spawnSync(driver, ["check", resolve(pkgProject, "main.zs")], { encoding: "utf8", env: { ...process.env, PKG_CONFIG: resolve(directory, "no-pkg-config") } });
    assert.equal(missingProgram.status, 1, missingProgram.stderr);
    assert.ok(missingProgram.stderr.includes(`error: z.json target.platforms.${platformsHost}.pkgConfig lists "zpclink", but pkg-config could not be run; install it or set PKG_CONFIG to its path`), missingProgram.stderr);
  }

  const packageImportProject = resolve(directory, "package-import-project");
  const packageRoot = resolve(directory, "package-import-zapp");
  const packageUtility = resolve(directory, "package-import-utility");
  mkdirSync(packageImportProject, { recursive: true });
  mkdirSync(resolve(packageRoot, "src"), { recursive: true });
  mkdirSync(resolve(packageUtility, "src"), { recursive: true });
  mkdirSync(resolve(packageUtility, "include"), { recursive: true });
  writeFileSync(
    resolve(packageImportProject, "main.zs"),
    [
      'import { frameworkAnswer } from "zapp";',
      'import { windowAnswer } from "zapp/window";',
      "function main(): i32 { return frameworkAnswer() + windowAnswer() - 42; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(packageRoot, "src/zapp.zs"),
    [
      'import { baseAnswer } from "utility";',
      "internal function generatedBaseAnswer(): i32 { return 40; }",
      "export function frameworkAnswer(): i32 { return baseAnswer(); }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(packageRoot, "src/window.zs"),
    "export function windowAnswer(): i32 { return 2; }\n",
  );
  writeFileSync(
    resolve(packageUtility, "src/utility.zs"),
    "export function baseAnswer(): i32 { return 40; }\n",
  );
  writeFileSync(
    resolve(packageUtility, "z.json"),
    `${JSON.stringify({
      package: { name: "utility", version: "0.1.0" },
      library: {
        entry: "src/utility.zs",
        native: { includeDirectories: ["include"] },
      },
    }, null, 2)}\n`,
  );
  writeFileSync(
    resolve(packageRoot, "z.json"),
    `${JSON.stringify({
      package: { name: "zapp", version: "0.1.0-dev.1+local" },
      library: {
        entry: "src/zapp.zs",
        exports: { "./window": "src/window.zs" },
      },
      dependencies: { utility: { path: "../package-import-utility" } },
    }, null, 2)}\n`,
  );
  writeFileSync(
    resolve(packageImportProject, "z.json"),
    `${JSON.stringify({
      dependencies: { zapp: { path: "../package-import-zapp" } },
      target: {
        name: "package-import-application",
        entry: "main.zs",
      },
    }, null, 2)}\n`,
  );
  const packageImportCheck = spawnSync(
    driver,
    ["check", packageImportProject],
    { encoding: "utf8" },
  );
  assert.equal(packageImportCheck.status, 0, packageImportCheck.stderr);
  const generatedDirectory = resolve(directory, "package-generated");
  mkdirSync(generatedDirectory, { recursive: true });
  writeFileSync(
    resolve(generatedDirectory, "services.zs"),
    [
      'import { generatedBaseAnswer } from "zapp";',
      "export function generatedAnswer(): i32 { return generatedBaseAnswer() + 2; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(packageImportProject, "generated-main.zs"),
    [
      'import { generatedAnswer } from "zapp/generated/services";',
      "function main(): i32 { return generatedAnswer() - 42; }",
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(packageImportProject, "z.json"),
    `${JSON.stringify({
      dependencies: { zapp: { path: "../package-import-zapp" } },
      target: {
        name: "package-import-application",
        entry: "generated-main.zs",
      },
    }, null, 2)}\n`,
  );
  const generatedOverlay = resolve(generatedDirectory, "services.zbuild.json");
  writeFileSync(
    generatedOverlay,
    `${JSON.stringify({
      schemaVersion: 1,
      modules: {
        "zapp/generated/services": {
          source: "services.zs",
          package: "zapp",
        },
      },
      callAdapters: [],
    }, null, 2)}\n`,
  );
  const generatedPackageCheck = spawnSync(
    driver,
    ["check", packageImportProject, "--generated", generatedOverlay],
    { encoding: "utf8" },
  );
  assert.equal(
    generatedPackageCheck.status,
    0,
    generatedPackageCheck.stderr,
  );
  assert.match(generatedPackageCheck.stdout, /checked 4 Z modules/);
  const generatedMetadata = spawnSync(
    driver,
    ["metadata", "--generated", generatedOverlay, packageImportProject],
    { encoding: "utf8" },
  );
  assert.equal(generatedMetadata.status, 0, generatedMetadata.stderr);
  assert.match(generatedMetadata.stdout, /generatedAnswer/);
  const packageLibraryCheck = spawnSync(
    driver,
    ["check", packageRoot],
    { encoding: "utf8" },
  );
  assert.equal(packageLibraryCheck.status, 0, packageLibraryCheck.stderr);
  const privatePackageImport = resolve(packageImportProject, "private-import.zs");
  writeFileSync(
    privatePackageImport,
    [
      'import { privateValue } from "zapp/private";',
      "function main(): i32 { return privateValue(); }",
      "",
    ].join("\n"),
  );
  const privatePackageCheck = spawnSync(
    driver,
    ["check", privatePackageImport],
    { encoding: "utf8" },
  );
  assert.notEqual(privatePackageCheck.status, 0);
  assert.match(
    privatePackageCheck.stderr,
    /package "zapp" does not export subpath "\.\/private"/,
  );

  const manifestProjectEmit = spawnSync(
    driver,
    ["emit", manifestProject],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(
    manifestProjectEmit.status,
    0,
    manifestProjectEmit.stderr,
  );
  const manifestPathEmit = spawnSync(
    driver,
    ["emit", resolve(manifestProject, "z.json")],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(manifestPathEmit.status, 0, manifestPathEmit.stderr);
  const defaultManifestProjectEmit = spawnSync(
    driver,
    ["emit"],
    {
      cwd: manifestProject,
      encoding: "utf8",
      maxBuffer: 64 * 1024 * 1024,
    },
  );
  assert.equal(
    defaultManifestProjectEmit.status,
    0,
    defaultManifestProjectEmit.stderr,
  );
  assert.match(
    manifestProjectEmit.stdout,
    /int32_t main\(void\)/,
  );
  assert.equal(manifestPathEmit.stdout, manifestProjectEmit.stdout);
  assert.equal(defaultManifestProjectEmit.stdout, manifestProjectEmit.stdout);

  const manifestProjectBuild = spawnSync(
    driver,
    ["build", resolve(manifestProject, "z.json")],
    { encoding: "utf8" },
  );
  assert.equal(
    manifestProjectBuild.status,
    0,
    manifestProjectBuild.stderr,
  );
  assert.match(
    manifestProjectBuild.stdout,
    /build\/manifest-application/,
  );
  const builtManifestApplication = resolve(
    manifestProject,
    "build/manifest-application",
  );
  utimesSync(builtManifestApplication, 0, 0);
  const cachedManifestProjectBuild = spawnSync(
    driver,
    ["build", resolve(manifestProject, "z.json")],
    { encoding: "utf8" },
  );
  assert.equal(
    cachedManifestProjectBuild.status,
    0,
    cachedManifestProjectBuild.stderr,
  );
  assert.match(
    cachedManifestProjectBuild.stdout,
    /cache hit: reused build\/manifest-application/,
  );
  assert.equal(statSync(builtManifestApplication).mtimeMs, 0);
  const manifestValueSource = resolve(manifestProject, "value.zs");
  writeFileSync(
    manifestValueSource,
    `${readFileSync(manifestValueSource, "utf8")}\n`,
  );
  const invalidatedManifestProjectBuild = spawnSync(
    driver,
    ["build", resolve(manifestProject, "z.json")],
    { encoding: "utf8" },
  );
  assert.equal(
    invalidatedManifestProjectBuild.status,
    0,
    invalidatedManifestProjectBuild.stderr,
  );
  assert.doesNotMatch(invalidatedManifestProjectBuild.stdout, /cache hit:/);
  assert.ok(statSync(builtManifestApplication).mtimeMs > 0);
  const builtManifestExecution = spawnSync(
    builtManifestApplication,
    [],
    { encoding: "utf8" },
  );
  assert.equal(
    builtManifestExecution.status,
    42,
    builtManifestExecution.stderr,
  );
  const manifestProjectRun = spawnSync(
    driver,
    ["run", manifestProject],
    { encoding: "utf8" },
  );
  assert.equal(manifestProjectRun.status, 42, manifestProjectRun.stderr);
  const defaultManifestProjectRun = spawnSync(
    driver,
    ["run"],
    { cwd: manifestProject, encoding: "utf8" },
  );
  assert.equal(
    defaultManifestProjectRun.status,
    42,
    defaultManifestProjectRun.stderr,
  );

  // A file that `embed.bytes` reads, for a module constant or in a body, is as
  // much a part of the build as a module is.
  const embeddingProject = resolve(directory, "embedding-project");
  mkdirSync(embeddingProject);
  writeFileSync(resolve(embeddingProject, "main.zs"), `import console from "std/console";
import embed from "std/embed";
const PAGE: embed.StaticBytes = embed.bytes("./page.html");
function icon(): usize { return embed.bytes("./icon.svg").length; }
function main(): i32 { console.log(\`\${PAGE.length} \${icon()}\`); return 0; }
`);
  writeFileSync(resolve(embeddingProject, "z.json"),
    JSON.stringify({ target: { name: "embedding", entry: "main.zs" } }));
  writeFileSync(resolve(embeddingProject, "page.html"), "one");
  writeFileSync(resolve(embeddingProject, "icon.svg"), "two");
  const buildEmbedding = (): string => {
    const build = spawnSync(driver, ["build", embeddingProject], { encoding: "utf8" });
    assert.equal(build.status, 0, build.stderr);
    const run = spawnSync(resolve(embeddingProject, "build/embedding"), [], { encoding: "utf8" });
    return `${/cache hit:/.test(build.stdout) ? "reused" : "built"} ${run.stdout}`;
  };
  assert.equal(buildEmbedding(), "built 3 3\n");
  assert.equal(buildEmbedding(), "reused 3 3\n");
  writeFileSync(resolve(embeddingProject, "page.html"), "longer");
  assert.equal(buildEmbedding(), "built 6 3\n");
  writeFileSync(resolve(embeddingProject, "icon.svg"), "longer too");
  assert.equal(buildEmbedding(), "built 6 10\n");
  assert.equal(buildEmbedding(), "reused 6 10\n");
  // The assembler reads the file when the program is built here. The C that
  // `z emit` prints has the bytes in it and names no file. A file of the same
  // length with other bytes is built again, and so is one with an odd name.
  const oddName = 'odd "name" é.txt';
  writeFileSync(resolve(embeddingProject, oddName), "first");
  const embeddingEntry = resolve(embeddingProject, "odd.zs");
  writeFileSync(embeddingEntry, `import console from "std/console";
import embed from "std/embed";
import { expect } from "std/test";
function main(): i32 {
  const text = embed.bytes(${JSON.stringify(`./${oddName}`)});
  console.log(\`\${text.length} \${text[0]} \${text[4]}\`);
  return 0;
}
test "the file is in the test program" {
  const text = embed.bytes(${JSON.stringify(`./${oddName}`)});
  expect(text.length).toEqual(5);
  expect(text[0]).toEqual(116);
}
`);
  const runEmbedding = (): string => {
    const run = spawnSync(driver, ["run", embeddingEntry], { encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    return run.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, "");
  };
  assert.equal(runEmbedding(), "5 102 116\n");
  writeFileSync(resolve(embeddingProject, oddName), "third");
  assert.equal(runEmbedding(), "5 116 100\n");
  assert.match(readFileSync(resolve(embeddingProject, ".z-cache/run/program.c"), "utf8"), /\.incbin/);
  const testedEmbedding = spawnSync(driver, ["test", embeddingEntry], { encoding: "utf8" });
  assert.equal(testedEmbedding.status, 0, testedEmbedding.stdout + testedEmbedding.stderr);
  const emittedEmbedding = spawnSync(driver, ["emit", embeddingEntry], { encoding: "utf8" });
  assert.equal(emittedEmbedding.status, 0, emittedEmbedding.stderr);
  assert.doesNotMatch(emittedEmbedding.stdout, /\.incbin|odd/);
  assert.match(emittedEmbedding.stdout, /\[5\] = \{ 116, 104, 105, 114, 100 \};/);
  const embeddedFiles = resolve(projectRoot, "tests/fixtures/native-embedded-files");
  const embeddedFilesRun = spawnSync(driver, ["run", `${embeddedFiles}.zs`], { encoding: "utf8" });
  assert.equal(embeddedFilesRun.status, 0, embeddedFilesRun.stderr);
  assert.equal(embeddedFilesRun.stdout.replace(/^(compiled|cache hit)[^\n]*\n/gm, ""),
    readFileSync(`${embeddedFiles}.txt`, "utf8"));

  const projectWithoutMain = resolve(directory, "project-without-main");
  mkdirSync(projectWithoutMain);
  const projectWithoutMainEntry = resolve(projectWithoutMain, "tests.zs");
  writeFileSync(
    projectWithoutMainEntry,
    [
      "export function answer(): i32 { return 42; }",
      'test "project tests do not require main" {}',
      "",
    ].join("\n"),
  );
  writeFileSync(
    resolve(projectWithoutMain, "z.json"),
    JSON.stringify({
      target: {
        name: "project-without-main",
        entry: "tests.zs",
      },
    }),
  );
  const missingProjectMainCheck = spawnSync(
    driver,
    ["check", projectWithoutMain],
    { encoding: "utf8" },
  );
  assert.equal(missingProjectMainCheck.status, 1);
  assert.match(
    missingProjectMainCheck.stderr,
    /program must declare `function main\(\): i32`/,
  );
  const missingFileMainCheck = spawnSync(
    driver,
    ["check", projectWithoutMainEntry],
    { encoding: "utf8" },
  );
  assert.equal(
    missingFileMainCheck.status,
    0,
    missingFileMainCheck.stderr,
  );
  const projectTestWithoutMain = spawnSync(
    driver,
    ["test", projectWithoutMain],
    { encoding: "utf8" },
  );
  assert.equal(
    projectTestWithoutMain.status,
    0,
    projectTestWithoutMain.stderr,
  );
  const defaultProjectTestWithoutMain = spawnSync(
    driver,
    ["test"],
    { cwd: projectWithoutMain, encoding: "utf8" },
  );
  assert.equal(
    defaultProjectTestWithoutMain.status,
    0,
    defaultProjectTestWithoutMain.stderr,
  );

  const staticProjectCheck = spawnSync(
    driver,
    ["check", cExportProject],
    { encoding: "utf8" },
  );
  assert.equal(staticProjectCheck.status, 0, staticProjectCheck.stderr);
  const staticProjectRun = spawnSync(
    driver,
    ["run", cExportProject],
    { encoding: "utf8" },
  );
  assert.equal(staticProjectRun.status, 1);
  assert.match(
    staticProjectRun.stderr,
    /z run requires an executable project, but target.kind is "static-library"/,
  );

  const sharedProject = resolve(directory, "shared-project");
  mkdirSync(sharedProject);
  writeFileSync(
    resolve(sharedProject, "library.zs"),
    "@abi(c)\nexport function z_native_shared_answer(): i32 { return 42; }\n",
  );
  writeFileSync(
    resolve(sharedProject, "z.json"),
    JSON.stringify({
      target: {
        kind: "shared-library",
        name: "native_shared",
        entry: "library.zs",
      },
    }),
  );
  const sharedProjectCheck = spawnSync(
    driver,
    ["check", sharedProject],
    { encoding: "utf8" },
  );
  assert.equal(sharedProjectCheck.status, 0, sharedProjectCheck.stderr);
  const sharedProjectEmit = spawnSync(
    driver,
    ["emit", sharedProject],
    { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 },
  );
  assert.equal(sharedProjectEmit.status, 0, sharedProjectEmit.stderr);
  assert.match(sharedProjectEmit.stdout, /z_native_shared_answer/);
  const sharedProjectBuild = spawnSync(
    driver,
    ["build", sharedProject, "--release"],
    { encoding: "utf8" },
  );
  assert.equal(sharedProjectBuild.status, 0, sharedProjectBuild.stderr);
  assert.equal(
    existsSync(resolve(sharedProject, "build/libnative_shared.dylib")),
    true,
  );
  assert.equal(
    existsSync(resolve(sharedProject, "build/native_shared.h")),
    true,
  );
  const sharedProjectRun = spawnSync(
    driver,
    ["run", sharedProject],
    { encoding: "utf8" },
  );
  assert.equal(sharedProjectRun.status, 1);
  assert.match(
    sharedProjectRun.stderr,
    /z run requires an executable project, but target.kind is "shared-library"/,
  );

  const staticFileModeProject = resolve(directory, "static-file-mode");
  mkdirSync(staticFileModeProject);
  writeFileSync(
    resolve(staticFileModeProject, "library.zs"),
    "@abi(c)\nexport function z_static_answer(): i32 { return 42; }\n",
  );
  const staticFileModeMain = resolve(staticFileModeProject, "main.zs");
  writeFileSync(
    staticFileModeMain,
    "function main(): i32 { return 0; }\n",
  );
  writeFileSync(
    resolve(staticFileModeProject, "z.json"),
    JSON.stringify({
      target: {
        kind: "static-library",
        name: "static-file-mode",
        entry: "library.zs",
      },
    }),
  );
  const staticAdHocRun = spawnSync(
    driver,
    ["run", staticFileModeMain],
    { encoding: "utf8" },
  );
  assert.equal(staticAdHocRun.status, 0, staticAdHocRun.stderr);

  const invalidExecutableManifest = resolve(
    directory,
    "invalid-executable-manifest",
  );
  mkdirSync(invalidExecutableManifest);
  writeFileSync(
    resolve(invalidExecutableManifest, "main.zs"),
    "function main(): i32 { return 0; }\n",
  );
  writeFileSync(
    resolve(invalidExecutableManifest, "z.json"),
    JSON.stringify({ target: { entry: "main.zs" } }),
  );
  const missingTargetName = spawnSync(
    driver,
    ["check", invalidExecutableManifest],
    { encoding: "utf8" },
  );
  assert.equal(missingTargetName.status, 1);
  assert.match(
    missingTargetName.stderr,
    /executable target requires target.name/,
  );
  writeFileSync(
    resolve(invalidExecutableManifest, "z.json"),
    JSON.stringify({ target: { name: "missing-entry" } }),
  );
  const missingTargetEntry = spawnSync(
    driver,
    ["check", invalidExecutableManifest],
    { encoding: "utf8" },
  );
  assert.equal(missingTargetEntry.status, 1);
  assert.match(
    missingTargetEntry.stderr,
    /executable target requires target.entry/,
  );
  writeFileSync(
    resolve(invalidExecutableManifest, "z.json"),
    JSON.stringify({
      target: {
        name: "unknown-field",
        entry: "main.zs",
        artifact: "typo",
      },
    }),
  );
  const unknownTargetField = spawnSync(
    driver,
    ["check", invalidExecutableManifest],
    { encoding: "utf8" },
  );
  assert.equal(unknownTargetField.status, 1);
  assert.match(
    unknownTargetField.stderr,
    /target contains unknown field "artifact"/,
  );

  const strictCheckOptions = spawnSync(
    driver,
    ["check", resolve(manifestProject, "main.zs"), "--unexpected"],
    { encoding: "utf8" },
  );
  assert.equal(strictCheckOptions.status, 2);
  const strictRunArguments = spawnSync(
    driver,
    ["run", resolve(manifestProject, "main.zs"), "argument"],
    { encoding: "utf8" },
  );
  assert.equal(strictRunArguments.status, 2);
  assert.match(
    strictRunArguments.stderr,
    /pass program arguments after --/,
  );
  const projectEmit = spawnSync(
    driver,
    ["emit", manifestProject, resolve(directory, "project-output.c")],
    { encoding: "utf8" },
  );
  assert.equal(projectEmit.status, 1);
  assert.match(
    projectEmit.stderr,
    /z emit currently requires an explicit .zs source file/,
  );

  writeFileSync(
    resolve(manifestProject, "z.json"),
    JSON.stringify({
      target: {
        name: "manifest-application",
        entry: "main.zs",
        includeDirectories: ["missing"],
      },
    }),
  );
  const missingDirectoryCheck = spawnSync(
    driver,
    ["check", resolve(manifestProject, "main.zs")],
    { encoding: "utf8" },
  );
  assert.equal(missingDirectoryCheck.status, 1);
  assert.match(
    missingDirectoryCheck.stderr,
    /target\.includeDirectories directory .*missing.* does not exist/,
  );

  writeFileSync(resolve(manifestProject, "z.json"), '{"target": ');
  const malformedManifestCheck = spawnSync(
    driver,
    ["check", resolve(manifestProject, "main.zs")],
    { encoding: "utf8" },
  );
  assert.equal(malformedManifestCheck.status, 1);
  assert.match(
    malformedManifestCheck.stderr,
    /z\.json:1:12: error: expected an object for target/,
  );

  const releaseApplication = resolve(directory, "release-application");
  const releaseCompilation = spawnSync(
    driver,
    ["build", applicationSource, releaseApplication, "--release"],
    { encoding: "utf8" },
  );
  assert.equal(releaseCompilation.status, 0, releaseCompilation.stderr);
  const releaseExecution = spawnSync(releaseApplication, [], { encoding: "utf8" });
  assert.equal(releaseExecution.status, 42, releaseExecution.stderr);
}, 300_000);

test("passes arguments and reuses the run cache through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  const argumentApplicationSource = resolve(
    projectRoot,
    "tests/fixtures/self-host-native-driver.zs",
  );
  const argumentProject = resolve(directory, "argument-project");
  mkdirSync(argumentProject);
  const argumentApplicationSourceCopy = resolve(argumentProject, "main.zs");
  writeFileSync(
    argumentApplicationSourceCopy,
    readFileSync(argumentApplicationSource, "utf8"),
  );
  const running = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--release",
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(running.status, 0, running.stderr);
  assert.match(running.stdout, /compiled 1 Z modules/);
  assert.equal(
    existsSync(resolve(argumentProject, ".z-cache/run/program")),
    true,
  );
  assert.equal(
    existsSync(resolve(argumentProject, ".z-cache/run/program.c")),
    true,
  );
  assert.equal(
    existsSync(resolve(argumentProject, ".z-cache/run/program.meta")),
    true,
  );
  const cachedArgumentApplication = resolve(
    argumentProject,
    ".z-cache/run/program",
  );
  utimesSync(cachedArgumentApplication, 0, 0);
  const cachedRunning = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--release",
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(cachedRunning.status, 0, cachedRunning.stderr);
  assert.match(cachedRunning.stdout, /cache hit: reused .*\.z-cache\/run\/program/);
  assert.equal(statSync(cachedArgumentApplication).mtimeMs, 0);

  const stableApplication = readFileSync(cachedArgumentApplication);
  const argumentMetadata = resolve(
    argumentProject,
    ".z-cache/run/program.meta",
  );
  const failingManifest = resolve(argumentProject, "z.json");
  writeFileSync(
    failingManifest,
    JSON.stringify({
      target: {
        name: "argument-application",
        entry: "main.zs",
        link: {
          libraries: ["z_intentionally_missing_cache_publication"],
        },
      },
    }),
  );
  const failedPublication = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--release",
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.notEqual(failedPublication.status, 0);
  assert.deepEqual(
    readFileSync(cachedArgumentApplication),
    stableApplication,
    "a failed cache rebuild must not replace the stable executable",
  );
  assert.equal(
    readFileSync(argumentMetadata, "utf8"),
    "incomplete\n",
    "metadata must stay invalid until every cache artifact is published",
  );
  rmSync(failingManifest);

  const recoveredPublication = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--release",
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    recoveredPublication.status,
    0,
    recoveredPublication.stderr,
  );
  assert.match(recoveredPublication.stdout, /compiled 1 Z modules/);
  assert.notEqual(readFileSync(argumentMetadata, "utf8"), "incomplete\n");

  const debugRunning = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(debugRunning.status, 0, debugRunning.stderr);
  assert.match(debugRunning.stdout, /compiled 1 Z modules/);
  assert.ok(statSync(cachedArgumentApplication).mtimeMs > 0);

  utimesSync(cachedArgumentApplication, 0, 0);
  writeFileSync(
    argumentApplicationSourceCopy,
    readFileSync(argumentApplicationSourceCopy, "utf8").replace(
      "if (!fs.exists(arguments[0])) return 1;",
      "if (!fs.exists(arguments[0])) return 4;",
    ),
  );
  const changedSourceRunning = spawnSync(
    driver,
    [
      "run",
      argumentApplicationSourceCopy,
      "--",
      argumentApplicationSourceCopy,
    ],
    { encoding: "utf8" },
  );
  assert.equal(
    changedSourceRunning.status,
    0,
    changedSourceRunning.stderr,
  );
  assert.match(changedSourceRunning.stdout, /compiled 1 Z modules/);
  assert.ok(statSync(cachedArgumentApplication).mtimeMs > 0);
}, 300_000);

test("spells the awaited call in a main-only call's Z0711 error", () => {
  const { directory, driver } = standaloneDriver();
  const cases: [string, string][] = [
    ["@thread(main)\nfunction currentTitle(): i32 { return 1; }\nasync function show(value: i32): void {}\n"
      + "async function work(): void {\n  await show(currentTitle());\n}\nfunction main(): i32 { return 0; }",
      ':5:26: error[Z0711]: function "currentTitle" requires thread.main executor context; write `await currentTitle()`'],
    ["@thread(main)\nclass Window {\n  width: i32;\n  constructor(width: i32) { this.width = width; }\n"
      + "  function currentTitle(): i32 { return this.width; }\n}\n"
      + "async function work(window: Window): void {\n  const title = window.currentTitle();\n}\nfunction main(): i32 { return 0; }",
      ':8:36: error[Z0711]: method "Window.currentTitle" requires thread.main executor context; write `await window.currentTitle()`'],
    ['import { thread } from "std/thread";\n@thread(main)\nfunction measure(width: i32): i32 { return width; }\n'
      + "async function main(): i32 {\n  const worker = thread.spawn((): i32 => {\n    return measure(3);\n  });\n"
      + "  const value = await worker;\n  return 0;\n}",
      ':6:19: error[Z0711]: function "measure" requires thread.main executor context; make this closure `async` and write `await measure(...)`'],
    ["@thread(main)\nfunction measure(): i32 { return 1; }\nfunction helper(): i32 { return measure(); }\nfunction main(): i32 { return 0; }",
      ':3:40: error[Z0711]: function "measure" requires thread.main executor context\n'],
  ];
  cases.forEach(([source, expected], position) => {
    const input = resolve(directory, `main-only-hint-${position}.zs`);
    writeFileSync(input, `${source}\n`);
    const check = spawnSync(driver, ["check", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${input}${expected}`), check.stderr);
  });
}, 300_000);

test("shows a function type's thread in front of it in native type names", () => {
  const { directory, driver } = standaloneDriver();
  const main = "function main(): i32 { return 0; }";
  const cases: [string, string][] = [
    [`function take(callback: @thread(main) (value: i32) => void): i32 { return callback; }\n${main}`,
      ":1:75: error: expected i32, found @thread(main) (value: i32) => void"],
    [`function take(callbacks: Array<@thread(any) async () => void>): i32 { return callbacks; }\n${main}`,
      ":1:78: error: expected i32, found Array<@thread(any) async () => void>"],
  ];
  cases.forEach(([source, expected], position) => {
    const input = resolve(directory, `thread-type-name-${position}.zs`);
    writeFileSync(input, `${source}\n`);
    const check = spawnSync(driver, ["check", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${input}${expected}`), check.stderr);
  });
}, 300_000);

test("reads `@thread(main)` in declaration files in both compilers", () => {
  if (process.platform !== "darwin") return;
  const { driver } = standaloneDriver();
  const fixtures = resolve(projectRoot, "tests/fixtures");
  const directory = mkdtempSync("/tmp/z-declaration-thread-");
  try {
    for (const file of ["executor-affinity.h", "objc-selector.h"]) {
      copyFileSync(resolve(fixtures, file), resolve(directory, file));
    }
    const affinity = readFileSync(resolve(fixtures, "executor-affinity.h.zd"), "utf8");
    const selector = readFileSync(resolve(fixtures, "objc-selector.h.zd"), "utf8");
    const nativeCheck = (input: string) => spawnSync(driver, ["check", input], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    // The attribute marks a type, an Objective-C method, and a C function main-only.
    const offMain: [string, string][] = [
      ["return native.ZDeclaredMainObject.shared().value();", 'method "native.ZDeclaredMainObject.shared"'],
      ["const object = native.ZMethodMainObject.shared(); return object.refresh();", 'method "native.ZMethodMainObject.refresh"'],
      ["return native.z_main_only(42);", 'function "z_main_only"'],
    ];
    writeFileSync(resolve(directory, "executor-affinity.h.zd"), affinity);
    offMain.forEach(([body, subject], position) => {
      const input = resolve(directory, `off-main-${position}.zs`);
      const source = `import native from "executor-affinity.h";\nfunction background(): i32 { ${body} }\nfunction main(): i32 { return 0; }\n`;
      writeFileSync(input, source);
      const result = nativeCheck(input);
      assert.equal(result.status, 1, result.stderr);
      assert.match(result.stderr, new RegExp(`error\\[Z0711\\]: ${subject.replace(/[.]/g, "\\.")} requires thread\\.main executor context`));
      assert.equal(diagnostics(source, input)[0]?.code, "Z0711", source);
    });
    const input = resolve(directory, "off-main-0.zs");
    const source = readFileSync(input, "utf8");
    writeFileSync(resolve(directory, "executor-affinity.h.zd"),
      affinity.replace("@thread(main)\n  export type ZDeclaredMainObject;", "@thread(any)\n  export type ZDeclaredMainObject;"));
    const anyThread = nativeCheck(input);
    assert.equal(anyThread.status, 1, anyThread.stderr);
    assert.ok(anyThread.stderr.includes("error[Z0801]: a native declaration can only be marked `@thread(main)`"), anyThread.stderr);
    // Stage 0 still reads the `on thread.main` suffix.
    writeFileSync(resolve(directory, "executor-affinity.h.zd"),
      affinity.replace("@thread(main)\n  export type ZDeclaredMainObject;", "export type ZDeclaredMainObject on thread.main;"));
    assert.equal(diagnostics(source, input)[0]?.code, "Z0711");
    // A selector callback's function type takes the attribute in front.
    const callback = resolve(directory, "callback.zs");
    writeFileSync(callback, 'import native from "objc-selector.h";\nfunction main(): i32 { return 0; }\n');
    writeFileSync(resolve(directory, "objc-selector.h.zd"), selector);
    const accepted = nativeCheck(callback);
    assert.equal(accepted.status, 0, accepted.stderr);
    assert.deepEqual(diagnostics(selector, resolve(directory, "objc-selector.h.zd")), []);
    const suffixedCallback = selector.replace(
      "type @thread(main) (in link: ZSelectorLink) => void;", "type (in link: ZSelectorLink) => void on thread.main;");
    assert.notEqual(suffixedCallback, selector);
    assert.deepEqual(diagnostics(suffixedCallback, resolve(directory, "objc-selector.h.zd")), []);
    writeFileSync(resolve(directory, "objc-selector.h.zd"), selector.replace("type @thread(main) (", "type ("));
    const unmarked = nativeCheck(callback);
    assert.equal(unmarked.status, 1, unmarked.stderr);
    assert.ok(unmarked.stderr.includes(
      "objc-selector.h.zd:5:44: error[Z0801]: a selector callback runs on main: write `type @thread(main) (...) => void;`"),
      unmarked.stderr);
  } finally { rmSync(directory, { recursive: true, force: true }); }
}, 300_000);

// Overloaded module functions (native only; Stage 0 rejects the duplicate
// names): the fixture runs every ranking rule and tie-break, defaults,
// closures, effects, `@if`, a set imported directly and through a re-export,
// including a generic member instantiated from another module, and calls in
// generic code, whose member is chosen once for every instance.
test("checks and runs overloaded functions through the standalone native driver", async () => {
  const { directory, driver } = standaloneDriver();
  const program = resolve(directory, "overloading");
  const build = spawnSync(driver, ["build", resolve(projectRoot, "tests/fixtures/native-overloading/main.zs"), program], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(build.status, 0, build.stderr);
  const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, [
    "i64 f64 i32 u8 i32,i64",
    "plain generic Box<T> Array<T> T Pair<T, T> Pair<A, B>",
    "T: Shape T Shape & Named generic",
    "hi! yo!yo! code 7 one two String",
    "value value option compute",
    "46 bad input id 7 name z 3 2 int host text host",
    "int 3 text x float/2 float/4 array of 1 private",
    "5 7 value i32 value i32 shape 9 any",
    "value value/value value 3 100",
    "8 name value",
    "int 1 text assigned int 3 text returned int 2 text field text set int 4/8",
    "float/3 text x text fed int 7 int 7",
    "plain 1 plain 2 emit int 3 emit int 2 emit text r plain 4 emit int 5 emit text h emit int 6 emit text f",
    "6 14 private text d plain 6 local 7 local 8 9 3",
    "101",
    "",
  ].join("\n"));
  // A value read through a namespace calls an `@abi(c)` member's
  // implementation, which keeps its published C name.
  const mainEmit = spawnSync(driver, ["emit", resolve(projectRoot, "tests/fixtures/native-overloading/main.zs")], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(mainEmit.status, 0, mainEmit.stderr);
  assert.match(mainEmit.stdout, /Z_API int32_t kit_scale_by\(int32_t value_, int32_t by_\)/);
  assert.match(mainEmit.stdout, /return __z_c_impl_\d+_scale__O_[0-9a-f]+\(argument0_, argument1_\);/);

  // Members carry a suffix in emitted C; `@abi(c)` members keep their own C
  // names, and a lone exported member keeps the Z name. A value of one calls
  // the same function.
  const abiSource = resolve(directory, "overloading-abi.zs");
  writeFileSync(abiSource, [
    '@abi(c, name: "area_int")',
    "export overload function area(side: i32): i32 { return side * side; }",
    '@abi(c, name: "area_rect")',
    "export overload function area(width: i32, height: i32): i32 { return width * height; }",
    "overload function area(side: f64): f64 { return side * side; }",
    "@abi(c)",
    "export overload function volume(side: i32): i32 { return side * side * side; }",
    "overload function volume(side: f64): f64 { return side * side * side; }",
    "function plain(): i32 { return area(3) + area(2, 5) + volume(2); }",
    "function viaValue(): i32 { const f: (width: i32, height: i32) => i32 = area; return f(2, 3); }",
    "function main(): i32 { return plain() + viaValue() - 33; }",
    "",
  ].join("\n"));
  const abiEmit = spawnSync(driver, ["emit", abiSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(abiEmit.status, 0, abiEmit.stderr);
  assert.match(abiEmit.stdout, /Z_API int32_t area_int\(int32_t side_\)/);
  assert.match(abiEmit.stdout, /Z_API int32_t area_rect\(int32_t width_, int32_t height_\)/);
  assert.match(abiEmit.stdout, /Z_API int32_t volume\(int32_t side_\)/);
  assert.match(abiEmit.stdout, /_z_function_\d+_area__O_[0-9a-f]+\(double side_\)/);
  assert.doesNotMatch(abiEmit.stdout, /plain__O_/);
  const abiRun = spawnSync(driver, ["run", abiSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(abiRun.status, 0, abiRun.stderr);

  // Declaration errors, choice errors with a note per candidate, and the
  // uses this compiler does not support.
  writeFileSync(resolve(directory, "overloading-set.zs"), [
    "export overload function show(value: i32): String { return `int ${value}`; }",
    "export overload function show(value: String): String { return value; }",
    'overload function hidden(value: i32): String { return "hidden"; }',
    "function secret(value: i32): i32 { return value; }",
    "const quota: i32 = 3;",
    "@thread(main)",
    "export function onMain(value: i32): i32 { return value; }",
    "",
  ].join("\n"));
  const errors: [string, string[]][] = [
    ["function f(x: i32): i32 { return x; }\nfunction f(x: String): i32 { return 0; }\nfunction main(): i32 { return 0; }",
      [":2:1: error[Z0603]: duplicate module binding f", ":1:1: note: f is also declared here",
        "help: mark each declaration of f with `overload`"]],
    ["overload function f(x: i32): i32 { return x; }\nfunction f(x: String): i32 { return 0; }\nfunction main(): i32 { return 0; }",
      [":2:1: error[Z0603]: duplicate module binding f", ":1:10: note: f is also declared here"]],
    ["overload function f(x: i32): i32 { return x; }\noverload function f(in y: i32): i32 { return 0; }\nfunction main(): i32 { return 0; }",
      [":2:10: error[Z0603]: overloads of f can't be told apart: both take (i32)",
        ":1:10: note: the other overload, f(x: i32)",
        "help: overloads must differ in parameter count or in a parameter type; passing modes, return types, and effects do not count"]],
    ["overload function f(x: i32): i32 { return x; }\noverload function f(x: i32): String { return \"\"; }\nfunction main(): i32 { return 0; }",
      [":2:10: error[Z0603]: overloads of f can't be told apart: both take (i32)"]],
    ["overload function f(x: i32, y: i32 = 2): i32 { return x; }\noverload function f(z: i32): i32 { return 0; }\nfunction main(): i32 { return 0; }",
      [":2:10: error[Z0603]: overloads of f can't be told apart: both take (i32)",
        ":1:10: note: the other overload, f(x: i32, y: i32)"]],
    ["overload function f<T>(x: T): i32 { return 0; }\noverload function f<U>(y: U): i32 { return 1; }\nfunction main(): i32 { return 0; }",
      [":2:10: error[Z0603]: overloads of f can't be told apart: both take (U)"]],
    ["struct S { n: i32; }\noverload function f(x: i32): i32 { return x; }\nstruct f { n: i32; }\nfunction main(): i32 { return 0; }",
      [":3:1: error[Z0603]: duplicate module binding f"]],
    ["overload struct S { n: i32; }\nfunction main(): i32 { return 0; }",
      [":1:1: error: `overload` applies to a function declaration"]],
    ["@abi(c)\nexport overload function area(side: i32): i32 { return side; }\n@abi(c)\n"
      + "export overload function area(width: i32, height: i32): i32 { return width; }\nfunction main(): i32 { return 0; }",
      [":2:17: error[Z0603]: overloads of area published with @abi(c) each need their own C name",
        ":4:17: note: another overload of area is published with @abi(c) here",
        'help: give each one a distinct name, as in @abi(c, name: "area_1")']],
    ["overload function main(): i32 { return 0; }\noverload function main(x: i32): i32 { return 0; }",
      [":1:10: error[Z0603]: main names an overloaded function"]],
    ["overload function pick(a: i32, b: i64): i32 { return 1; }\noverload function pick(a: i64, b: i32): i32 { return 2; }\n"
      + "function main(): i32 {\n  return pick(1, 2);\n}",
      [':4:10: error[Z0803]: call to "pick" is ambiguous', ":1:10: note: pick(a: i32, b: i64)",
        ":2:10: note: pick(a: i64, b: i32)", "help: give argument 1 a type, for example i32(1)"]],
    ["overload function tiny(x: u8): i32 { return 1; }\noverload function tiny(x: u16): i32 { return 2; }\n"
      + "function main(): i32 {\n  return tiny(3);\n}",
      [':4:10: error[Z0803]: call to "tiny" is ambiguous', ":1:10: note: tiny(x: u8)", ":2:10: note: tiny(x: u16)",
        "help: give the argument a type, for example tiny(u8(3))"]],
    ["overload function tiny(x: u8): i32 { return 1; }\noverload function tiny(x: String, y: i32): i32 { return 2; }\n"
      + "function main(): i32 {\n  return tiny(true);\n}",
      [':4:10: error[Z0803]: no overload of "tiny" accepts (boolean)', ":1:10: note: tiny(x: u8): expected u8, found boolean",
        ":2:10: note: tiny(x: String, y: i32): tiny expects 2 argument(s), received 1"]],
    // The expected type only removes members.
    ["overload function make(x: i32): i32 { return x; }\noverload function make(x: String): String { return x; }\n"
      + "function main(): i32 {\n  const s: String = make(3);\n  return 0;\n}",
      [':4:21: error[Z0803]: no overload of "make" accepts (integer literal)',
        ":1:10: note: make(x: i32) returns i32, but String is expected here"]],
    // A bare Option.none gives no member a T.
    ["overload function make<T>(value: T): i32 { return 0; }\noverload function make<T>(compute: () => T): i32 { return 1; }\n"
      + "function main(): i32 {\n  return make(Option.none);\n}",
      [':4:10: error: cannot infer type parameter "T" for "make"; specify explicit type arguments']],
    ["overload function each(f: (x: i32) => i32): i32 { return 1; }\noverload function each(f: (x: String) => i32): i32 { return 2; }\n"
      + "function main(): i32 {\n  return each((x) => 1);\n}",
      [':4:10: error[Z0803]: call to "each" is ambiguous', "help: annotate the closure's parameter types"]],
    // In generic code an opaque T matches no concrete parameter type, and the
    // choice is checked with the body, instantiated or not.
    ["overload function size(x: i32): i32 { return x; }\noverload function size(x: String): i32 { return 0; }\n"
      + "function relay<T>(x: T): i32 { return size(x); }\nfunction main(): i32 { return relay(1); }",
      [':3:39: error[Z0803]: no overload of "size" accepts (T)', ":1:10: note: size(x: i32): expected i32, found T",
        ":2:10: note: size(x: String): expected String, found T"]],
    ["trait Red { function red(): i32; }\ntrait Round { function round(): i32; }\n"
      + "overload function pick<T: Red>(x: T): i32 { return 1; }\noverload function pick<T: Round>(x: T): i32 { return 2; }\n"
      + "function both<T: Red & Round>(x: T): i32 { return pick(x); }\nfunction main(): i32 { return 0; }",
      [':5:51: error[Z0803]: call to "pick" is ambiguous', ":3:10: note: pick<T: Red>(x: T)",
        ":4:10: note: pick<T: Round>(x: T)"]],
    ["overload function wrap(x: i32): i32 { return x + 1; }\noverload function wrap(x: String): i32 { return 100; }\n"
      + "struct Holder<T> {\n  value: T;\n  function poke(): i32 { return wrap(this.value); }\n}\nfunction main(): i32 { return 0; }",
      [':5:33: error[Z0803]: no overload of "wrap" accepts (T)']],
    // Read as a value, a set needs the function type of exactly one
    // non-generic member; nothing converts to it.
    ["overload function size(x: i32): i32 { return x; }\noverload function size(x: String): i32 { return 0; }\n"
      + "function main(): i32 {\n  const f = size;\n  return 0;\n}",
      [':4:13: error[Z0803]: "size" has 2 overloads; give the value a function type', ":1:10: note: size(x: i32): i32",
        ":2:10: note: size(x: String): i32", "help: a closure can call the overload you mean, as in (value) => size(value)"]],
    ["overload function size(x: i32): i32 { return x; }\noverload function size<T>(x: Array<T>): i32 { return 0; }\n"
      + "function main(): i32 {\n  const f: (x: Array<i32>) => i32 = size;\n  return 0;\n}",
      [':4:37: error[Z0803]: no overload of "size" has type (x: Array<i32>) => i32', ":1:10: note: size(x: i32): i32",
        ":2:10: note: size<T>(x: Array<T>): i32"]],
    ["overload function size(x: i32): i32 { return x; }\noverload function size(x: String): i32 { return 0; }\n"
      + "function main(): i32 {\n  const f: (x: i32) => i32 throws String = size;\n  return 0;\n}",
      [':4:44: error[Z0803]: no overload of "size" has type (x: i32) => i32 throws String']],
    ["overload function size(x: i32): i32 { return x; }\noverload function size(x: String): i32 { return 0; }\n"
      + "function relay<T>(x: T): i32 {\n  const f: (x: T) => i32 = size;\n  return 0;\n}\nfunction main(): i32 { return 0; }",
      [':4:28: error[Z0803]: no overload of "size" has type (x: T) => i32']],
    ["overload function size(x: i32): i32 { return x; }\noverload function size(x: String): i32 { return 0; }\n"
      + "overload function each(f: (x: i32) => i32): i32 { return 1; }\noverload function each(f: (x: String) => i32): i32 { return 2; }\n"
      + "function main(): i32 {\n  return each(size);\n}",
      [':6:10: error[Z0803]: call to "each" is ambiguous', ":3:10: note: each(f: (x: i32) => i32)",
        "help: give argument 1 a function type first, by storing it in a typed constant"]],
    // Through a namespace, a set's value is chosen as it is by name, and a
    // `@thread(main)` function is a value only on thread.main.
    ['import formats from "./overloading-set.zs";\nfunction main(): i32 {\n  const f = formats.show;\n  return 0;\n}',
      [':3:21: error[Z0803]: "formats.show" has 2 overloads; give the value a function type',
        "overloading-set.zs:1:17: note: show(value: i32): String", "overloading-set.zs:2:17: note: show(value: String): String",
        "help: a closure can call the overload you mean, as in (value) => formats.show(value)"]],
    ['import formats from "./overloading-set.zs";\nfunction main(): i32 {\n  const f: (x: f64) => String = formats.show;\n  return 0;\n}',
      [':3:41: error[Z0803]: no overload of "formats.show" has type (x: f64) => String']],
    ['import formats from "./overloading-set.zs";\n'
      + "overload function each(f: (x: i32) => String): i32 { return 1; }\noverload function each(f: (x: String) => String): i32 { return 2; }\n"
      + "function main(): i32 {\n  return each(formats.show);\n}",
      [':5:10: error[Z0803]: call to "each" is ambiguous',
        "help: give argument 1 a function type first, by storing it in a typed constant"]],
    ['import formats from "./overloading-set.zs";\nfunction helper(): i32 {\n  const f = formats.onMain;\n  return 0;\n}\n'
      + "function main(): i32 { return helper(); }",
      [':3:21: error[Z0711]: function value "formats.onMain" requires thread.main executor context']],
    // A member read or called through a namespace is one its module
    // exports; a local that shadows the namespace is used as itself.
    ...([
      ["  const f: (x: i32) => String = formats.nothing;", ':3:41: error[Z0602]: module "formats" has no export "nothing"'],
      ["  const f = formats.nothing;", ':3:21: error[Z0602]: module "formats" has no export "nothing"'],
      ["  const s = formats.nothing(1);", ':3:21: error[Z0602]: module "formats" has no export "nothing"'],
      ["  const f: (value: i32) => i32 = formats.secret;", ':3:42: error[Z0602]: module "formats" has no export "secret"'],
      ["  const f = formats.secret;", ':3:21: error[Z0602]: module "formats" has no export "secret"'],
      ["  const n = formats.quota;", ':3:21: error[Z0602]: module "formats" has no export "quota"'],
      ["  const n = formats.secret(1);", ':3:21: error[Z0602]: module "formats" has no export "secret"'],
      ["  const s = formats.hidden(1);", ':3:21: error[Z0602]: module "formats" has no export "hidden"'],
    ] as const).map(([line, error]): [string, string[]] =>
      [`import formats from "./overloading-set.zs";\nfunction main(): i32 {\n${line}\n  return 0;\n}`, [error]]),
    ['import formats from "./overloading-set.zs";\nstruct Box { n: i32; }\nfunction main(): i32 {\n'
      + "  const formats = Box({ n: 1 });\n  const s = formats.show(1);\n  return 0;\n}",
      [":5:21: error: type Box has no method show"]],
    // A call the compiler provides is not a function value.
    ...([
      ['import console from "std/console";', "const f: (message: String) => void = console.log;", ":3:48", "console.log",
        "help: call it in a closure, as in (message) => console.log(message)"],
      ['import console from "std/console";', "const f = console.log;", ":3:21", "console.log",
        "help: call it in a closure, as in (message) => console.log(message)"],
      ['import { console } from "std";', "const f = console.log;", ":3:21", "console.log",
        "help: call it in a closure, as in (message) => console.log(message)"],
      ['import fs from "std/fs";', "const f = fs.readText;", ":3:16", "fs.readText",
        "help: call it in a closure, as in (value) => try fs.readText(value)"],
      ['import process from "std/process";', "const f = process.args;", ":3:21", "process.args",
        "help: call it in a closure, as in () => process.args()"],
      ['import io from "std/io";', "const f = io.stdout.write;", ":3:23", "io.stdout.write",
        "help: call it in a closure, as in (value) => try io.stdout.write(value)"],
      ['import embed from "std/embed";', "const f = embed.bytes;", ":3:19", "embed.bytes", ""],
      ['import { thread } from "std/thread";', "const f = thread.spawn;", ":3:20", "thread.spawn", ""],
      ['import { sleep } from "std/time";', "const f = sleep;", ":3:13", "sleep",
        "help: call it in a closure, as in (milliseconds) => sleep(milliseconds)"],
      ['import { delay } from "std/time";', "const f = delay;", ":3:13", "delay", ""],
    ] as const).map(([header, line, position, spelled, help]): [string, string[]] =>
      [`${header}\nfunction main(): i32 {\n  ${line}\n  return 0;\n}`,
        [`${position}: error[Z0501]: ${spelled} is provided by the compiler and can't be used as a function value`,
          ...(help ? [help] : [])]]),
    // Only a function value can be called, and a loop needs a list that is
    // stored, not one a call has just made.
    ["function one(): i32 { return 1; }\nfunction main(): i32 {\n  return one()();\n}",
      [':3:15: error: a value of type "i32" is not callable']],
    ["function pair(): i32[2] { return [1, 2]; }\nfunction main(): i32 {\n  for (const n of pair()) { return n; }\n  return 0;\n}",
      [":3:23: error[Z0310]: for...of requires stored collection storage"]],
    // Another holder of a shelf can change it while a match on one of its
    // texts waits.
    [['import { Map } from "std/collections";', 'import { delay } from "std/time";',
      "class Shelf { titles: Map<i32, String>; }", "async function show(shelf: Shelf): usize {",
      "  match (shelf.titles.get(1)) {", "    some(title) => {", "      await delay(1);", "      return title.byteLength;",
      "    }", "    none => return 0;", "  }", "}", "function main(): i32 { return 0; }"].join("\n"),
      [':7:7: error[Z0704]: cannot await while view "title" is live; it was found through a class reference']],
    // A stored closure that reads what is around it, where its function waits.
    ...([
      ['import { delay } from "std/time";', "async function run(): i32 {", "await delay(1); return read();"],
      ['import { delay } from "std/time";\nasync function one(): i32 { return 1; }', "async function run(): i32 {",
        "const next = await one(); return read() + next;"],
      ['import { Generator } from "std/iteration";', "function run(): Generator<i32> {", "yield 1; yield read();"],
    ] as const).map(([header, signature, rest]): [string, string[]] =>
      [`${header}\n${signature}\n  let total: i32 = 1;\n  const read = (): i32 => total;\n  ${rest}\n}\nfunction main(): i32 { return 0; }`,
        ['error[Z0700]: closure "read" borrows what is around it, which an async function or a generator cannot keep while it waits; write it with `move`, or where it is passed']]),
    // An async closure is no different: it would keep what "total" was.
    [["async function main(): i32 {", "  let total: i32 = 1;", "  const read = async (): i32 => total;", "  total = 42;",
      "  return await read();", "}"].join("\n"),
      [':3:9: error[Z0700]: closure "read" borrows what is around it, which an async function or a generator cannot keep while it waits; write it with `move`, or where it is passed']],
    // What a waiting frame can't keep yet, and the generator it can't run.
    [['import Foundation from "Foundation/Foundation.h";', 'import { Generator } from "std/iteration";',
      "struct Row { list: Foundation.NSArray; }", "function find(): Option<Row> { return Option.none; }",
      "function each(): Generator<usize> {", "  match (find()) { some(row) => { yield 1; yield row.list.count; } none => {} }", "}",
      "function main(): i32 { return 0; }"].join("\n"),
      [':6:25: error[Z1000]: a match arm that waits cannot keep "row", a value with an Objective-C object in it, in the native compiler yet']],
    // A Result that holds a function value moves, however its type is written.
    ...["(value: i32) => i32", "Change"].map((change): [string, string[]] => [
      ["type Change = (value: i32) => i32;", "struct Bad { code: i32; }",
        `function use(result: Result<${change}, Bad>): i32 { return match (result) { success(f) => f(1); failure(bad) => bad.code; }; }`,
        "function main(): i32 {", "  const total: i32 = 5;",
        `  const result: Result<${change}, Bad> = Result.success(move (value: i32): i32 => value + total);`,
        "  return use(result) + use(result);", "}"].join("\n"),
      [':7:28: error[Z0201]: use of moved value "result"']]),
    // An alias hides nothing about the type it names, and names it in errors.
    ...([
      ['import { Arena } from "std/memory";\nstruct Cell { a: i32; }\ntype Edge = Option<view Cell>;',
        "function keep(): Edge { let scratch = Arena(); const cell = scratch.create(Cell({ a: 1 })); return Edge.some(cell); }",
        ":4:109: error[Z0206]: an optional view return must preserve direct owner provenance"],
      ['import { Map } from "std/collections";\ntype Found = Option<view String>;',
        "function find(): Found { let titles = Map<String, String>(); const found = titles.get(\"a\"); return found; }",
        ":3:18: error[Z0206]: the first parameter-view tier requires a concrete Z struct"],
      ["struct Cell { a: i32; }\ntype Edge = Option<view Cell>;", "class Holder { edge: Edge; }",
        ":3:22: error: ARC class fields cannot store owner-tied views"],
      ["type Nothing = void;", "struct Holder { nothing: Nothing; }", ":2:26: error: void is not a value type"],
      ["type Maybe = Option<i32>;", 'function find(): Maybe { return "none"; }', ":2:33: error: expected Option<i32>, found String"],
      ["type First = Second;\ntype Second = Array<First>;", "function find(): First { return First(); }",
        ":1:1: error: circular type alias: First -> Second -> First"],
    ] as const).map(([header, rest, error]): [string, string[]] =>
      [`${header}\n${rest}\nfunction main(): i32 { return 0; }`, [error]]),
    [['import { Generator } from "std/iteration";', "class Box {", "  count: i32;",
      "  function each(): Generator<i32> { yield this.count; }", "}", "function main(): i32 { return 0; }"].join("\n"),
      [':4:3: error[Z0700]: generator method "each" is not executable in the native compiler yet; write a generator function that takes the value as a parameter']],
    [['import { AsyncGenerator } from "std/iteration";', "class Box {", "  count: i32;",
      "  async function each(): AsyncGenerator<i32> { yield this.count; }", "}", "function main(): i32 { return 0; }"].join("\n"),
      [':4:9: error[Z0700]: generator method "each" is not executable in the native compiler yet; write a generator function that takes the value as a parameter']],
    // A worker that can't hand its main-only call to thread.main yet.
    ...([
      ["async function run<T>(value: T): i32 {", "return await thread.spawn(async (): i32 => await where());", "}",
        ":5:46: error[Z0700]: a thread.spawn closure in a generic function or type cannot reach thread.main in the native compiler yet; spawn the worker from a function that is not generic"],
      ["class Box<T> { value: T; constructor(value: T) { this.value = move value;",
        "const worker = thread.spawn(async (): i32 => await where());", "} }",
        ":5:48: error[Z0700]: a thread.spawn closure in a generic function or type cannot reach thread.main in the native compiler yet; spawn the worker from a function that is not generic"],
      ["readonly class Row { id: i32; async function run(): i32 {",
        "return await thread.spawn(async move (): i32 => (await where()) + this.id);", "} }",
        ":5:52: error[Z0700]: a thread.spawn closure that captures `this` cannot reach thread.main in the native compiler yet; spawn the worker from a function that takes the value as a parameter"],
    ] as const).map(([owner, worker, end, error]): [string, string[]] =>
      [['import { thread } from "std/thread";', "@thread(main)", "async function where(): i32 { return 1; }", owner,
        `  ${worker}`, end, "function main(): i32 { return 0; }"].join("\n"), [error]]),
    // A main-only call or read through a value that threads can't share.
    ...([
      ["async function run(): i32 { return await this.add(); }", "", ":5:44: error[Z0704]: `this` of type Counter cannot cross to thread.main"],
      ["async function run(): i32 { const started = task this.add(); return await started; }", "",
        ":5:52: error[Z0704]: `this` of type Counter cannot cross to thread.main"],
      ["async function run(): i32 { return await this.view.count; }", "",
        ":5:44: error[Z0704]: `this` of type Counter cannot cross to thread.main"],
      ["", "async function run(counter: Counter): i32 { return await counter.add(); }",
        ":7:58: error[Z0704]: `counter` of type Counter cannot cross to thread.main"],
    ] as const).map(([method, caller, error]): [string, string[]] =>
      [["@thread(main)", "class View { count: i32; }", "class Counter {", "  view: View; @thread(main) async function add(): i32 { return this.view.count; }",
        `  ${method}`, "}", caller, "function main(): i32 { return 0; }"].join("\n"), [error]]),
    [['import { Generator } from "std/iteration";', "function main(): i32 {",
      "  const each: () => Generator<i32> = move (): Generator<i32> => { yield 1; };", "  return 0;", "}"].join("\n"),
      ["error[Z0700]: a closure that yields is not executable in the native compiler yet; write a generator function"]],
    // `thread` and `scheduler` have only their own members, and no value
    // holds the executor `thread.main`.
    ...([
      ['import { thread } from "std/thread";', "const e = thread.main;",
        ":3:20: error[Z0501]: thread.main is an executor and can only be named where it places work, as in scope.schedule(thread.main, ...)"],
      ['import { thread } from "std/thread";', "const f = thread.nothing;", ':3:20: error: thread has no method "nothing"'],
      ['import { thread } from "std/thread";', "thread.nothing();", ':3:10: error: thread has no method "nothing"'],
      ['import { thread } from "std/thread";', "thread.main();", ':3:10: error: thread has no method "main"'],
      ['import { scheduler } from "std/async";', "const r = scheduler.run;", ':3:23: error: scheduler has no method "run"'],
      ['import { scheduler } from "std/async";', "scheduler.run();", ':3:13: error: scheduler has no method "run"'],
    ] as const).map(([header, line, error]): [string, string[]] =>
      [`${header}\nfunction main(): i32 {\n  ${line}\n  return 0;\n}`, [error]]),
    // A module cannot add a member to an imported set or see a private one.
    ['import { show } from "./overloading-set.zs";\nfunction show(x: f64): String { return "f"; }\nfunction main(): i32 { return 0; }',
      [":1:10: error[Z0603]: duplicate module binding show"]],
    ['import { hidden } from "./overloading-set.zs";\nfunction main(): i32 { return 0; }',
      [":1:10: error: module ./overloading-set.zs has no export hidden"]],
  ];
  errors.forEach(([source, expected], position) => {
    const path = resolve(directory, `overloading-error-${position}.zs`);
    writeFileSync(path, `${source}\n`);
    const check = spawnSync(driver, ["check", path], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    for (const line of expected) {
      const wanted = line.startsWith(":") ? `${path}${line}` : line;
      assert.ok(check.stderr.includes(wanted), `${wanted}\n${check.stderr}`);
    }
  });
  // An argument every member rejects the same way reports its own error.
  const moved = resolve(directory, "overloading-moved.zs");
  writeFileSync(moved, [
    "overload function take(x: Array<i32>): i32 { return 1; }",
    "overload function take(x: String): i32 { return 2; }",
    "function main(): i32 {",
    "  let numbers = Array<i32>();",
    "  const first = take(numbers);",
    "  return take(numbers);",
    "}",
    "",
  ].join("\n"));
  const movedCheck = spawnSync(driver, ["check", moved], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(movedCheck.status, 1, movedCheck.stderr);
  assert.match(movedCheck.stderr, /use of moved value "numbers"/);
  assert.doesNotMatch(movedCheck.stderr, /no overload/);

  // Metadata lists each member, and a call's target names the member it
  // reached by its declaration's offset.
  const metadataSource = resolve(directory, "overloading-metadata.zs");
  const metadataText = [
    "export overload function show(value: i32): String { return `int ${value}`; }",
    "export overload function show(value: String): String { return value; }",
    "export function plain(value: i32): i32 { return value; }",
    "export function run(): i32 {",
    "  const a = show(3);",
    '  const b = show("x");',
    "  const f: (value: String) => String = show;",
    "  return plain(1);",
    "}",
    "",
  ].join("\n");
  writeFileSync(metadataSource, metadataText);
  const listed = spawnSync(driver, ["metadata", metadataSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(listed.status, 0, listed.stderr);
  const document = JSON.parse(listed.stdout);
  const symbols = document.modules[0].symbols;
  const members = symbols.filter((symbol: any) => symbol.name === "show");
  assert.deepEqual(members.map((symbol: any) => [symbol.overloaded, symbol.functionSignature.parameterTypes]),
    [[true, ["i32"]], [true, ["String"]]]);
  assert.equal(symbols.find((symbol: any) => symbol.name === "plain").overloaded, undefined);
  const calls = document.modules[0].calls;
  assert.deepEqual(calls.map((call: any) => [call.target.name, call.target.offset]), [
    ["show", members[0].location.offset], ["show", members[1].location.offset], ["plain", undefined],
  ]);

  // Hover and definition follow the member a call reached, or a value chose.
  const server = startLanguageServer(driver);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    server.notify("initialized", {});
    const uri = `file://${realpathSync(metadataSource)}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: metadataText } });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    const hover = async (needle: string, occurrence: number) => (await server.request("textDocument/hover", {
      textDocument: { uri }, position: lspPosition(metadataText, needle, occurrence),
    })).result?.contents.value;
    assert.equal(await hover("show", 3), "```z\nexport overload function show(value: i32): String\n```");
    assert.equal(await hover("show", 4), "```z\nexport overload function show(value: String): String\n```");
    assert.equal(await hover("show", 1), "```z\nexport overload function show(value: i32): String\n```");
    const definition = await server.request("textDocument/definition", {
      textDocument: { uri }, position: lspPosition(metadataText, "show", 4),
    });
    assert.deepEqual(definition.result.range.start, lspPosition(metadataText, "show", 2));
    assert.equal(await hover("show", 5), "```z\nexport overload function show(value: String): String\n```");
    const valueDefinition = await server.request("textDocument/definition", {
      textDocument: { uri }, position: lspPosition(metadataText, "show", 5),
    });
    assert.deepEqual(valueDefinition.result.range.start, lspPosition(metadataText, "show", 2));

    // An imported name is the whole set until a call or a type chooses; a
    // renamed import, a namespace, and a C++ header keep the member's own text.
    const importer = resolve(directory, "overloading-importer.zs");
    const importerText = [
      'import { show, show as display } from "./overloading-metadata.zs";',
      'import metadata from "./overloading-metadata.zs";',
      'import shapes from "shapes.hpp";',
      "export function use(): f64 {",
      "  const a = display(3);",
      "  const f: (value: i32) => String = metadata.show;",
      "  return shapes.geometry.widen(2.0);",
      "}",
      "",
    ].join("\n");
    copyFileSync(resolve(projectRoot, "tests/fixtures/native-cpp-namespaces/shapes.hpp"), resolve(directory, "shapes.hpp"));
    writeFileSync(importer, importerText);
    const importerUri = `file://${realpathSync(importer)}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: importerUri, languageId: "z", version: 1, text: importerText } });
    assert.deepEqual(await server.diagnosticsFor(importerUri), []);
    const asked = async (method: string, needle: string, occurrence: number) => (await server.request(method, {
      textDocument: { uri: importerUri }, position: lspPosition(importerText, needle, occurrence),
    })).result;
    const both = "```z\nexport overload function show(value: i32): String\nexport overload function show(value: String): String\n```\n\n2 overloads";
    assert.equal((await asked("textDocument/hover", "show", 1)).contents.value, both);
    assert.equal((await asked("textDocument/hover", "display", 1)).contents.value, both);
    assert.deepEqual((await asked("textDocument/definition", "show", 1)).map((site: any) => [site.uri, site.range.start]),
      [[uri, lspPosition(metadataText, "show", 1)], [uri, lspPosition(metadataText, "show", 2)]]);
    for (const [needle, occurrence] of [["display", 2], ["show", 3]] as const) {
      assert.equal((await asked("textDocument/hover", needle, occurrence)).contents.value,
        "```z\nexport overload function show(value: i32): String\n```", needle);
      assert.deepEqual((await asked("textDocument/definition", needle, occurrence)).range.start,
        lspPosition(metadataText, "show", 1), needle);
    }
    assert.equal((await asked("textDocument/hover", "widen", 1)).contents.value, "```z\nfunction widen(value: f64): f64\n```");
    assert.equal((await server.request("shutdown", null)).result, null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

// Overloaded methods, static methods, and constructors (native only): the
// fixture runs choice by kind of member, `this`, imports and namespaces,
// optional receivers, defaults, generic owners and members, trait
// requirements, static methods as values, effects, thread attributes, and
// owned arguments.
test("checks and runs overloaded methods and constructors through the standalone native driver", async () => {
  const { directory, driver } = standaloneDriver();
  const program = resolve(directory, "overloading-methods");
  const fixture = resolve(projectRoot, "tests/fixtures/native-overloading-methods/main.zs");
  const build = spawnSync(driver, ["build", fixture, program], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(build.status, 0, build.stderr);
  const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, [
    "i32 1 3 | text a 3 | i32 50 50 | instance 4",
    "6 5 40",
    "1,2 xy | Q 0,0 q | R 7,8 none",
    "7 10 -1 1",
    "maybe 1,2 xy nothing",
    "6 6 12 3 9",
    "302 302 123",
    "3013 3013",
    "built",
    "left 4 9 3 4",
    "3 one one-x",
    "drop l0", "drop l1", "drop l0",
    "many limited full 2",
    "1 2 w",
    "drop in", "drop next",
    "3 s2",
    "drop last", "drop d", "drop c", "drop b", "drop a",
    "15 square 15 square 20 63",
    "1007 -5 10 11",
    "i32 f64 i32 f64",
    "9 9 9 5",
    "2 -1 101",
    "2 <hi> 42 8 6",
    "4 42 13",
    "11 3 got word 12 1",
    "8 bad 1 made 4 over 11",
    "4 9 20",
    "3 5 51 4 6 12",
    "",
  ].join("\n"));

  // Only a set's members carry a suffix in emitted C.
  const plain = resolve(directory, "overloading-plain-members.zs");
  writeFileSync(plain, [
    "class C {",
    "  n: i32;",
    "  overload constructor(n: i32) { this.n = n; }",
    "  overload constructor(s: String) { this.n = 0; }",
    "  function plain(): i32 { return this.n; }",
    "  static function nine(): i32 { return 9; }",
    "  overload function add(x: i32): i32 { return this.n + x; }",
    "  overload function add(x: String): i32 { return this.n; }",
    "}",
    "class D { n: i32; constructor(n: i32) { this.n = n; } }",
    "function main(): i32 {",
    "  const f = C.nine;",
    '  const c = new C("x");',
    '  return c.plain() + c.add(1) + c.add("a") + f() + C.nine() + new D(1).n - 20;',
    "}",
    "",
  ].join("\n"));
  const emitted = spawnSync(driver, ["emit", plain], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(emitted.status, 0, emitted.stderr);
  assert.match(emitted.stdout, /\bZ_C_new__O_28537472696e6729\(/);
  assert.match(emitted.stdout, /\bZ_C_add__O_2869333229\(/);
  assert.match(emitted.stdout, /\bZ_D_new\(/);
  assert.doesNotMatch(emitted.stdout, /plain__O_|nine__O_|Z_D_new__O_/);
  const plainRun = spawnSync(driver, ["run", plain], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(plainRun.status, 0, plainRun.stderr);

  const main = "\nfunction main(): i32 { return 0; }";
  const pair = "struct T {\n  n: i32;\n  overload function m(x: i32): i32 { return x; }\n  overload function m(x: String): i32 { return 1; }\n}\n";
  const statics = pair.replaceAll("overload function", "overload static function");
  const errors: [string, string[]][] = [
    // Declarations: every member of a set is marked, in one order.
    [`struct T {\n  n: i32;\n  function m(x: i32): i32 { return x; }\n  function m(x: String): i32 { return 1; }\n}${main}`,
      [':4:3: error: duplicate member "m" in struct "T"', "help: mark each with `overload` to declare several methods with one name"]],
    [`struct T {\n  n: i32;\n  overload function m(x: i32): i32 { return x; }\n  static function m(x: String): i32 { return 1; }\n}${main}`,
      [':4:10: error: duplicate member "m" in struct "T"', "help: mark each with `overload` to declare several methods with one name"]],
    [`struct T {\n  m: i32;\n  overload function m(x: i32): i32 { return x; }\n}${main}`,
      [':3:12: error: duplicate member "m" in struct "T"']],
    [`class P {\n  x: i32;\n  constructor(x: i32) { this.x = x; }\n  overload constructor(x: i64) { this.x = 1; }\n}${main}`,
      [":4:12: error: P cannot declare more than one constructor", "help: mark each with `overload` to declare several constructors"]],
    [`struct T {\n  n: i32;\n  overload private function m(x: i32): i32 { return x; }\n}${main}`,
      [":3:3: error: `overload` must come after `private`"]],
    [`struct T {\n  n: i32;\n  static overload function m(x: i32): i32 { return x; }\n}${main}`,
      [":3:10: error: `overload` must come before `static`"]],
    [`trait Shape {\n  overload function area(x: i32): i32;\n}${main}`,
      [":2:3: error: a trait requirement cannot be overloaded"]],
    [`class P {\n  x: i32;\n  overload constructor(x: i32 = 3) { this.x = x; }\n}${main}`,
      [':3:24: error: a constructor cannot declare a default value for parameter "x"']],
    // Members that differ only in what a call does not choose by.
    ...([
      ["overload function m(x: i32): i32 { return x; }", 'overload function m(in y: i32): String { return "a"; }', 12, 12],
      ["overload function m(x: i32): i32 { return x; }", "overload function m(inout this, x: i32): i32 { return 1; }", 12, 12],
      ["overload function m(x: i32): i32 { return x; }", "overload function m(move this, x: i32): i32 { return 1; }", 12, 12],
      ["overload static function m(x: i32): i32 { return x; }", "overload static async function m(x: i32): i32 { return 1; }", 19, 25],
      ["overload function m(x: i32): i32 { return x; }", "overload function m(x: i32): i32 throws String { return 1; }", 12, 12],
    ] as const).map(([first, second, noted, column]): [string, string[]] =>
      [`struct T {\n  n: i32;\n  ${first}\n  ${second}\n}${main}`,
        [`:4:${column}: error[Z0603]: overloads of T.m can't be told apart: both take (i32)`,
          `:3:${noted}: note: the other overload, T.m(x: i32)`,
          "help: overloads must differ in parameter count or in a parameter type; passing modes, return types, and effects do not count"]]),
    [`class P {\n  x: i32;\n  overload constructor(x: i32) { this.x = x; }\n  overload constructor(in y: i32) throws String { this.x = 1; }\n}${main}`,
      [":4:12: error[Z0603]: overloads of P.constructor can't be told apart: both take (i32)",
        ":3:12: note: the other overload, P.constructor(x: i32)"]],
    // Calls: a note at each candidate of the call's own kind.
    [`${pair}function main(): i32 {\n  const t = T({ n: 1 });\n  return t.m(true);\n}`,
      [':8:12: error[Z0803]: no overload of "T.m" accepts (boolean)', ":3:12: note: T.m(x: i32): expected i32, found boolean",
        ":4:12: note: T.m(x: String): expected String, found boolean"]],
    [`${statics}function main(): i32 {\n  return T.m(true);\n}`,
      [':7:12: error[Z0803]: no overload of "T.m" accepts (boolean)', ":3:19: note: T.m(x: i32): expected i32, found boolean"]],
    [`${pair}function main(): i32 {\n  return T.m(1);\n}`, [":7:12: error: type T has no static method m"]],
    [`struct T {\n  n: i32;\n  overload function m(x: i32, y: i64): i32 { return x; }\n  overload function m(x: i64, y: i32): i32 { return 1; }\n}\n`
      + "function main(): i32 {\n  const t = T({ n: 1 });\n  return t.m(1, 1);\n}",
      [':8:12: error[Z0803]: call to "T.m" is ambiguous', ":3:12: note: T.m(x: i32, y: i64)", ":4:12: note: T.m(x: i64, y: i32)",
        "help: give argument 1 a type, for example i32(1)"]],
    ["class P {\n  x: i32;\n  overload constructor(x: i32) { this.x = x; }\n  overload constructor(name: String) { this.x = 1; }\n}\n"
      + "function main(): i32 {\n  const p = new P(true);\n  return 0;\n}",
      [':7:13: error[Z0803]: no overload of "P.constructor" accepts (boolean)', ":3:12: note: P.constructor(x: i32): expected i32, found boolean",
        ":4:12: note: P.constructor(name: String): expected String, found boolean"]],
    ["class P {\n  x: i32;\n  overload constructor(x: u8) { this.x = 1; }\n  overload constructor(x: u16) { this.x = 1; }\n}\n"
      + "function main(): i32 {\n  const p = new P(3);\n  return 0;\n}",
      [':7:13: error[Z0803]: call to "P.constructor" is ambiguous', ":3:12: note: P.constructor(x: u8)", ":4:12: note: P.constructor(x: u16)"]],
    ["class P {\n  x: i32;\n  overload constructor(x: i32) throws String { this.x = x; }\n  overload constructor(name: String) { this.x = 1; }\n}\n"
      + 'function main(): i32 {\n  const q = new P("ok");\n  const p = new P(3);\n  return 0;\n}',
      [":8:13: error: throwing constructor requires `attempt` or `try`"]],
    // A type's own parameter can make two members one at an instance.
    ["struct Box<T> {\n  n: i32;\n  overload function m(x: T): i32 { return 1; }\n  overload function m(x: i32): i32 { return 2; }\n}\n"
      + "function main(): i32 {\n  const b = Box<i32>({ n: 1 });\n  return b.m(1);\n}",
      [':8:12: error[Z0803]: call to "Box.m" is ambiguous']],
    // Visibility is per member: one a call cannot see is not a candidate.
    ["struct T {\n  n: i32;\n  private overload function m(x: i32): i32 { return x; }\n  private overload function m(x: String): i32 { return 1; }\n}\n"
      + "function main(): i32 {\n  const t = T({ n: 1 });\n  return t.m(1);\n}",
      [':8:12: error: method "m" is private to type "T"']],
    ["class P {\n  x: i32;\n  private overload constructor(x: i32) { this.x = x; }\n  overload constructor(name: String) { this.x = 1; }\n}\n"
      + "function main(): i32 {\n  const p = new P(1);\n  return 0;\n}",
      [":7:19: error: expected String, found i32"]],
    // A set answers a trait's requirement by its exact signature.
    [`trait Shape { function m(x: boolean): i32; }\n${pair.replace("struct T", "struct T implements Shape")}${main}`,
      ["no overload of T.m matches trait requirement Shape.m"]],
    ["struct T {\n  n: i32;\n  overload inline function m(x: i32): i32 { return this.m(x); }\n  overload inline function m(x: String): i32 { return this.m(1); }\n}"
      + main, [':3:58: error: inline function "m" cannot call itself']],
    // Thread-bound members off the main thread.
    ['import { thread } from "std/thread";\nclass V {\n  n: i32;\n  constructor(n: i32) { this.n = n; }\n'
      + "  @thread(main) overload function go(x: i32): i32 { return x; }\n  overload function go(x: String): i32 { return 1; }\n}\n"
      + `function off(v: V): i32 { return v.go(1); }${main}`,
      [':8:36: error[Z0803]: no overload of "V.go" accepts (integer literal)',
        ':5:26: note: V.go(x: i32): function "V.go" requires thread.main executor context',
        ":6:12: note: V.go(x: String): expected String, found i32"]],
    // Values: a static method, chosen as a function of a set is.
    [`${statics}function main(): i32 {\n  const f = T.m;\n  return 0;\n}`,
      [':7:15: error[Z0803]: "T.m" has 2 overloads; give the value a function type', ":3:19: note: T.m(x: i32): i32",
        ":4:19: note: T.m(x: String): i32", "help: a closure can call the overload you mean, as in (value) => T.m(value)"]],
    [`${statics}function main(): i32 {\n  const f: (x: boolean) => i32 = T.m;\n  return 0;\n}`,
      [':7:36: error[Z0803]: no overload of "T.m" has type (x: boolean) => i32']],
    [`${pair}function main(): i32 {\n  const f: (x: i32) => i32 = T.m;\n  return 0;\n}`,
      [":7:32: error: type T has no static member m", "help: m is an instance method; a closure can call it on a value"]],
    [`${pair}function main(): i32 {\n  const t = T({ n: 1 });\n  const f: (x: i32) => i32 = t.m;\n  return 0;\n}`,
      [":8:32: error: type T has no field m"]],
    ["struct T {\n  n: i32;\n  static function m(x: i32): i32 { return 1; }\n}\nfunction main(): i32 {\n  const f: (x: String) => i32 = T.m;\n  return 0;\n}",
      [":6:35: error: expected (x: String) => i32, found (value0: i32) => i32"]],
    ["struct T {\n  n: i32;\n  private static function m(x: i32): i32 { return 1; }\n}\nfunction main(): i32 {\n  const f = T.m;\n  return 0;\n}",
      [':6:15: error: method "m" is private to type "T"']],
    ["struct T {\n  n: i32;\n  static function m<A>(x: A): i32 { return 1; }\n}\nfunction main(): i32 {\n  const f: (x: i32) => i32 = T.m;\n  return 0;\n}",
      [":6:32: error: a generic static method cannot be read as a function value", "help: a closure can call it, as in (value) => T.m(value)"]],
    ["struct G<A> {\n  n: i32;\n  static function id(x: i32): i32 { return x; }\n}\nfunction main(): i32 {\n  const f: (x: i32) => i32 = G.id;\n  return 0;\n}",
      [":6:32: error: a static method of a generic type cannot be read as a function value",
        "help: a closure can call it, as in (value) => G.id(value)"]],
  ];
  const checkRejected = (label: string, source: string, expected: string[]) => {
    const path = resolve(directory, `overloading-method-error-${label}.zs`);
    writeFileSync(path, `${source}\n`);
    const check = spawnSync(driver, ["check", path], {
      encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL",
    });
    assert.equal(check.status, 1, `${source}\n${check.stderr}`);
    for (const line of expected) {
      const wanted = line.startsWith(":") ? `${path}${line}` : line;
      assert.ok(check.stderr.includes(wanted), `${wanted}\n${check.stderr}`);
    }
  };
  errors.forEach(([source, expected], position) => checkRejected(`${position}`, source, expected));

  if (process.platform === "darwin") {
    // The initializer of an Objective-C class's subclass cannot have a set,
    // and Objective-C calls one member of a set only by its selector.
    for (const name of ["native-objc-inherited-protocol.h", "objc-subclass.h", "objc-subclass.h.zd"]) {
      copyFileSync(resolve(projectRoot, "tests/fixtures", name), resolve(directory, name));
    }
    const subclass = 'import native from "./objc-subclass.h";\nimport { thread } from "std/thread";\n@thread(main)\n'
      + "class Sub extends native.ZSubclassFixture {\n  overload constructor(value: i32) { super.initWithValue(value); }\n";
    checkRejected("objc-constructors", `${subclass}  overload constructor(name: String) { super.initWithValue(1); }\n}${main}`,
      [":6:12: error[Z0814]: a class that extends an Objective-C class declares one constructor; it cannot be overloaded"]);
    checkRejected("objc-value", `${subclass}  overload function twice(x: i32): i32 { return x * 2; }\n}\n`
      + "@thread(main)\nfunction main(): i32 { const f: (x: i32) => i32 = Sub.twice; return 0; }",
      [":9:55: error: type Sub has no static member twice", "help: twice is an instance method; a closure can call it on a value"]);
    checkRejected("objc-protocol", 'import native from "./native-objc-inherited-protocol.h";\nimport { thread } from "std/thread";\n@thread(main)\n'
      + "class Watcher implements native.ZInheritedChild {\n  n: i32;\n  overload function scaled(value: String): i32 { return 1; }\n"
      + `  overload function scaled(value: i32): i32 { return value; }\n}${main}`,
      ['error: Objective-C cannot tell which overload of Watcher.scaled answers "scaled:"; add `as "scaled:"` to the one that does']);
  }

  // Metadata marks each member of a set and says where it is declared, and a
  // call's target gives the member it reached; hover and definition follow it.
  const metadataSource = resolve(directory, "overloading-method-metadata.zs");
  const metadataText = [
    "export class C {",
    "  n: i32;",
    "  overload constructor(n: i32) { this.n = n; }",
    "  overload constructor(name: String) { this.n = 0; }",
    "  overload function add(x: i32): i32 { return x; }",
    "  overload function add(x: String): i32 { return 1; }",
    "  overload static function add(x: String): i32 { return 2; }",
    "  function plain(): i32 { return 3; }",
    "}",
    "export function run(): i32 {",
    '  const c = new C("a");',
    "  const f: (x: String) => i32 = C.add;",
    '  return c.add("b") + C.add("c") + c.plain() + c.add(1) + f("d");',
    "}",
    "",
  ].join("\n");
  writeFileSync(metadataSource, metadataText);
  const listed = spawnSync(driver, ["metadata", metadataSource], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(listed.status, 0, listed.stderr);
  const document = JSON.parse(listed.stdout);
  const owner = document.modules[0].symbols.find((symbol: any) => symbol.name === "C").typeSignature;
  assert.deepEqual(owner.methods.map((method: any) => [method.name, method.staticMethod, method.overloaded, method.location?.line]),
    [["add", false, true, 5], ["add", false, true, 6], ["add", true, true, 7], ["plain", false, undefined, undefined]]);
  assert.deepEqual(owner.constructors.map((member: any) => [member.overloaded, member.location.line, member.constructorSignature.parameterTypes]),
    [[true, 3, ["i32"]], [true, 4, ["String"]]]);
  assert.deepEqual(document.modules[0].calls.filter((call: any) => call.target.symbol === "C").map((call: any) => [call.target.name, call.target.offset]), [
    ["C.constructor", owner.constructors[1].location.offset],
    ["C.add", owner.methods[1].location.offset],
    ["C.add", owner.methods[2].location.offset],
    ["C.plain", undefined],
    ["C.add", owner.methods[0].location.offset],
  ]);
  const server = startLanguageServer(driver, process.env);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    server.notify("initialized", {});
    const uri = `file://${realpathSync(metadataSource)}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: metadataText } });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    // The value, then the calls with a String, on the type, and with a number.
    for (const [use, declared] of [[4, 3], [5, 2], [6, 3], [7, 1], [2, 2]] as const) {
      const definition = await server.request("textDocument/definition", {
        textDocument: { uri }, position: lspPosition(metadataText, "add", use),
      });
      assert.deepEqual(definition.result.range.start, lspPosition(metadataText, "add", declared), `use ${use}`);
    }
    const hovered = await server.request("textDocument/hover", {
      textDocument: { uri }, position: lspPosition(metadataText, "add", 5),
    });
    assert.equal(hovered.result.contents.value, "```z\noverload function add(x: String): i32\n```");
    // `new C(...)` answers with the constructor it runs.
    const built = { textDocument: { uri }, position: lspPosition(metadataText, 'C("a")') };
    assert.equal((await server.request("textDocument/hover", built)).result.contents.value,
      "```z\noverload constructor(name: String)\n```");
    assert.deepEqual((await server.request("textDocument/definition", built)).result.range.start,
      lspPosition(metadataText, "constructor", 2));
    assert.equal((await server.request("shutdown", null)).result, null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("types a bare Option.none from its expected Option through the standalone native driver", () => {
  const { directory, driver } = standaloneDriver();
  // Written, through an alias, or a type parameter bound to an Option, by a
  // type argument, the result, or a later argument.
  const fits = resolve(directory, "bare-option-none.zs");
  writeFileSync(fits, [
    'import console from "std/console";',
    "type MaybeText = Option<String>;",
    "struct Holder { value: Option<i32>; label: Option<String> = Option.none; }",
    "struct Box<T> { value: T; }",
    "function show(value: Option<i32>): String {",
    '  return match (value) { some(v) => `${v}`; none => "none"; };',
    "}",
    "function label(value: Option<String>): String {",
    '  return match (value) { some(t) => t; none => "none"; };',
    "}",
    "function wrap<T>(value: T): T { return value; }",
    "function pair<T>(first: T, second: T): T { return second; }",
    "function absent<T>(): Option<T> { return Option.none; }",
    "function absentText(): MaybeText { return Option.none; }",
    "function peek(in value: Option<i32>): i32 {",
    "  return match (in value) { some(v) => v; none => -1; };",
    "}",
    "function main(): i32 {",
    "  const local: Option<i32> = Option.none;",
    "  const aliased: MaybeText = Option.none;",
    "  const explicit = wrap<Option<i32>>(Option.none);",
    "  const inferred: Option<i32> = wrap(Option.none);",
    "  const later = pair(Option.none, Option.some(1));",
    "  const generic: Option<i32> = absent();",
    "  const nested: Option<Option<i32>> = Option.some(Option.none);",
    "  const holder = Holder({ value: Option.none });",
    "  const boxed = Box<Option<i32>>({ value: Option.none });",
    "  const make: () => Option<i32> = () => Option.none;",
    '  const inner = match (nested) { some(value) => show(value); none => "missing"; };',
    "  console.log(`${show(local)} ${label(aliased)} ${show(explicit)} ${show(inferred)} ${show(later)} ${show(generic)} "
      + "${inner} ${show(holder.value)} ${show(boxed.value)} ${show(make())} ${peek(Option.none)} ${label(absentText())}`);",
    "  return 0;",
    "}",
    "",
  ].join("\n"));
  const program = resolve(directory, "bare-option-none");
  const build = spawnSync(driver, ["build", fits, program], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(build.status, 0, build.stderr);
  const run = spawnSync(program, [], { encoding: "utf8", timeout: 10_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.equal(run.stdout, "none none none none 1 none none none none none -1 none\n");

  // Anywhere else it is a mismatch at the expression, as `Option<i32>.none`
  // is; with nothing to give it a type, a check error, not C that fails.
  const take = "function take(value: i32): i32 { return value; }";
  const errors: [string, string][] = [
    [`${take}\nfunction main(): i32 { return take(Option.none); }`, ":2:43: error: expected i32, found Option"],
    ["function main(): i32 {\n  const count: i32 = Option.none;\n  return count;\n}", ":2:29: error: expected i32, found Option"],
    ["function main(): i32 {\n  const compute: () => i32 = Option.none;\n  return compute();\n}",
      ":2:37: error: expected () => i32, found Option"],
    ["function give(): i32 { return Option.none; }\nfunction main(): i32 { return give(); }",
      ":1:38: error: expected i32, found Option"],
    ["struct Holder { compute: () => i32; }\nfunction main(): i32 {\n  const holder = Holder({ compute: Option.none });\n"
      + "  return holder.compute();\n}", ":3:43: error: expected () => i32, found Option"],
    ["function main(): i32 {\n  let count: i32 = 0;\n  count = Option.none;\n  return count;\n}",
      ":3:18: error: expected i32, found Option"],
    ["function main(): i32 {\n  let values = Array<i32>();\n  values.push(Option.none);\n  return 0;\n}",
      ":3:22: error: expected i32, found Option"],
    // In generic code a type parameter is opaque.
    ["function give<T>(): T { return Option.none; }\nfunction main(): i32 { return give<i32>(); }",
      ":1:39: error: expected T, found Option"],
    [`${take}\nfunction main(): i32 { return take(Result.success); }`, ":2:43: error: expected i32, found Result"],
    ["function main(): i32 {\n  const empty = Option.none;\n  return 0;\n}",
      ":2:24: error: Option.none requires a contextual Option<T> type; give the local a type or write Option<T>.none"],
    ["function keep<T>(value: T): i32 { return 0; }\nfunction main(): i32 { return keep(Option.none); }",
      ':2:31: error: cannot infer type parameter "T" for "keep"; specify explicit type arguments'],
  ];
  errors.forEach(([source, expected], position) => {
    const path = resolve(directory, `bare-option-none-error-${position}.zs`);
    writeFileSync(path, `${source}\n`);
    const check = spawnSync(driver, ["check", path], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, check.stderr);
    assert.ok(check.stderr.includes(`${path}${expected}`), `${path}${expected}\n${check.stderr}`);
  });
}, 300_000);

test("reads `on` as an ordinary name natively", () => {
  const { directory, driver } = standaloneDriver();
  const input = resolve(directory, "on-identifier.zs");
  writeFileSync(input, `struct Switch {
  on: boolean;
}

function on(): i32 {
  return 41;
}

function bump(on: i32): i32 {
  return on + 1;
}

function flipped(): boolean {
  const on = Switch({ on: true });
  return on.on;
}

function main(): i32 {
  return flipped() ? bump(on()) - 42 : 1;
}
`);
  const run = spawnSync(driver, ["run", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
}, 300_000);

test("asks a native subclass for `@thread(main)`, not an import, natively", () => {
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "unmarked-subclass");
  mkdirSync(project, { recursive: true });
  copyFileSync(resolve(projectRoot, "tests/fixtures/objc-subclass.h"), resolve(project, "objc-subclass.h"));
  const input = resolve(project, "main.zs");
  // No attribute and no std/thread import anywhere in the file.
  writeFileSync(input, `import native from "./objc-subclass.h";
class Counter extends native.ZSubclassFixture {
  constructor(value: i32) { super.initWithValue(value); }
}
function main(): i32 { return 0; }
`);
  const check = spawnSync(driver, ["check", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(check.status, 1, check.stderr);
  assert.ok(check.stderr.includes(`${input}:2:1: error[Z0814]: a native subclass must be marked \`@thread(main)\``), check.stderr);
}, 300_000);

test("reads class properties and asks for a class method's call natively", () => {
  if (process.platform !== "darwin") return;
  const { directory, driver } = standaloneDriver();
  const project = resolve(directory, "class-members");
  mkdirSync(project, { recursive: true });
  const properties = resolve(project, "properties.zs");
  copyFileSync(resolve(projectRoot, "tests/fixtures/native-objc-class-properties.zs"), properties);
  const run = spawnSync(driver, ["run", properties], { encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL" });
  assert.equal(run.status, 0, run.stderr);
  assert.ok(run.stdout.endsWith("true true\nfalse false false\n"), run.stdout);

  const refused: [string, string, string?][] = [
    ["show(AppKit.NSDate.date)", "8:22: error: AppKit.NSDate.date is a class method and has to be called",
      "call it: AppKit.NSDate.date()"],
    ["const now = AppKit.NSDate.date", "8:29: error: AppKit.NSDate.date is a class method and has to be called",
      "call it: AppKit.NSDate.date()"],
    ["show(AppKit.NSDate.dateWithTimeIntervalSinceNow)",
      "8:22: error: AppKit.NSDate.dateWithTimeIntervalSinceNow is a class method and has to be called",
      "call it: AppKit.NSDate.dateWithTimeIntervalSinceNow(...)"],
    ["show(AppKit.NSDate.dat)", "8:22: error: type AppKit.NSDate has no class property dat"],
    ["const text = Panel.description", "8:22: error: Panel.description is a class method and has to be called",
      "call it: Panel.description()"],
    ["const text = Panel.descriptoin", "8:22: error: type Panel has no class property descriptoin"],
  ];
  refused.forEach(([statement, message, help], index) => {
    const input = resolve(project, `refused-${index}.zs`);
    writeFileSync(input, `import AppKit from "AppKit/AppKit.h";
@thread(main)
class Panel extends AppKit.NSView {
  constructor() { super.initWithFrame(AppKit.NSMakeRect(0, 0, 10, 10)); }
}
function show(date: AppKit.NSDate): void {}
@thread(main) function main(): i32 {
  ${statement};
  return 0;
}
`);
    const check = spawnSync(driver, ["check", input], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
    assert.equal(check.status, 1, `${statement}: ${check.stderr}`);
    assert.ok(check.stderr.includes(`${input}:${message}`), `${statement}: ${check.stderr}`);
    if (help) assert.ok(check.stderr.includes(`help: ${help}\n`), `${statement}: ${check.stderr}`);
  });
}, 300_000);

// `z lsp` over stdio: requests resolve by id, notifications queue in order.
function startLanguageServer(driver: string, environment: NodeJS.ProcessEnv = process.env) {
  const server = spawn(driver, ["lsp"], { env: environment, stdio: ["pipe", "pipe", "pipe"] });
  let stderr = "";
  server.stderr!.on("data", (chunk: Buffer) => { stderr += chunk.toString(); });
  const responses = new Map<number, (message: any) => void>();
  const diagnostics: any[] = [];
  let diagnosticWaiter: (() => void) | undefined;
  let buffer = Buffer.alloc(0);
  server.stdout!.on("data", (chunk: Buffer) => {
    buffer = Buffer.concat([buffer, chunk]);
    while (true) {
      const headerEnd = buffer.indexOf("\r\n\r\n");
      if (headerEnd < 0) return;
      const length = Number(/Content-Length: (\d+)/.exec(buffer.subarray(0, headerEnd).toString())![1]);
      if (buffer.length < headerEnd + 4 + length) return;
      const message = JSON.parse(buffer.subarray(headerEnd + 4, headerEnd + 4 + length).toString("utf8"));
      buffer = buffer.subarray(headerEnd + 4 + length);
      if (message.id !== undefined) {
        responses.get(message.id)?.(message);
        responses.delete(message.id);
      } else if (message.method === "textDocument/publishDiagnostics") {
        diagnostics.push(message.params);
        diagnosticWaiter?.();
      }
    }
  });
  const exited = new Promise<number | null>((done) => server.on("exit", (code) => done(code)));
  let nextId = 1;
  const write = (message: unknown) => {
    const body = JSON.stringify(message);
    server.stdin!.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
  };
  return {
    stderr: () => stderr,
    exited,
    notify: (method: string, params: unknown) => write({ jsonrpc: "2.0", method, params }),
    request: (method: string, params: unknown): Promise<any> => {
      const id = nextId++;
      const answered = new Promise<any>((done) => responses.set(id, done));
      write({ jsonrpc: "2.0", id, method, params });
      return answered;
    },
    // The next diagnostics published for `uri`, skipping others.
    diagnosticsFor: async (uri: string): Promise<any[]> => {
      while (true) {
        const index = diagnostics.findIndex((params) => params.uri === uri);
        if (index >= 0) return diagnostics.splice(index, 1)[0].diagnostics;
        await new Promise<void>((done) => { diagnosticWaiter = done; });
      }
    },
    // Forgets diagnostics published so far.
    drain: () => { diagnostics.length = 0; },
    kill: () => server.kill("SIGKILL"),
  };
}

// The LSP position of the `occurrence`th `needle` in `text`, `offset` bytes in.
function lspPosition(text: string, needle: string, occurrence = 1, offset = 0) {
  let index = -1;
  for (let found = 0; found < occurrence; found += 1) {
    index = text.indexOf(needle, index + 1);
    assert.ok(index >= 0, `"${needle}" #${occurrence} not found`);
  }
  const before = text.slice(0, index + offset).split("\n");
  return { line: before.length - 1, character: before.at(-1)!.length };
}

test("answers z lsp hover, definition, and diagnostics from the native check", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server"), { recursive: true });
  // Canonical, as the server reports paths it was not given.
  const project = realpathSync(resolve(directory, "language-server"));
  const shapesPath = resolve(project, "shapes.zs");
  const shapes = [
    "// Something that draws on the main thread.",
    "@thread(main) export trait View {",
    "  function draw(): i32;",
    "}",
    "",
    "// Doubles a value.",
    "export function twice(value: i32): i32 {",
    "  return value * 2;",
    "}",
    "",
    "export struct Counter {",
    "  count: i32;",
    "}",
    "",
  ].join("\n");
  writeFileSync(shapesPath, shapes);
  writeFileSync(resolve(project, "index.zs"), 'export { twice, Counter, View } from "./shapes.zs";\n');
  writeFileSync(resolve(project, "ticks.h"), "int z_lsp_ticks(int base);\n");
  const contractPath = resolve(project, "ticks.h.zd");
  const contract = [
    'declare module "ticks.h" {',
    "  // Ticks since base.",
    "  export function z_lsp_ticks(base: _): _;",
    "}",
    "",
  ].join("\n");
  writeFileSync(contractPath, contract);
  const mainPath = resolve(project, "main.zs");
  const main = [
    'import console from "std/console";',
    'import native from "./ticks.h";',
    'import { twice, Counter } from "./index.zs";',
    "",
    "function main(): i32 {",
    "  const local = twice(21);",
    "  const counter = Counter({ count: local });",
    "  console.log(`${counter.count}`);",
    "  let seen = Array<i32>();",
    "  seen.push(counter.count);",
    "  const ticks = native.z_lsp_ticks(local);",
    "  return ticks - ticks;",
    "}",
    "",
  ].join("\n");
  writeFileSync(mainPath, main);
  // Stage 0 rejects the attribute on the trait; the native checker accepts it.
  const stage0 = spawnSync(process.execPath, [cli, "check", shapesPath], { encoding: "utf8", timeout: 60_000 });
  assert.notEqual(stage0.status, 0, stage0.stdout);
  const native = spawnSync(driver, ["check", mainPath], {
    encoding: "utf8", timeout: 120_000, killSignal: "SIGKILL",
  });
  assert.equal(native.status, 0, native.stderr);

  const server = startLanguageServer(driver);
  try {
    const initialized = await server.request("initialize", { processId: null, capabilities: {} });
    assert.equal(initialized.result.capabilities.hoverProvider, true);
    assert.equal(initialized.result.capabilities.definitionProvider, true);
    assert.deepEqual(initialized.result.capabilities.textDocumentSync, { openClose: true, change: 1, save: { includeText: true } });
    server.notify("initialized", {});
    const mainUri = `file://${mainPath}`;
    const shapesUri = `file://${shapesPath}`;
    const contractUri = `file://${contractPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: mainUri, languageId: "z", version: 1, text: main } });
    assert.deepEqual(await server.diagnosticsFor(mainUri), []);

    const hover = async (uri: string, text: string, needle: string, occurrence = 1, offset = 0) => {
      const answer = await server.request("textDocument/hover", {
        textDocument: { uri }, position: lspPosition(text, needle, occurrence, offset),
      });
      assert.equal(answer.error, undefined, JSON.stringify(answer.error));
      return answer.result?.contents.value;
    };
    const definition = async (uri: string, text: string, needle: string, occurrence = 1) => {
      const answer = await server.request("textDocument/definition", {
        textDocument: { uri }, position: lspPosition(text, needle, occurrence),
      });
      assert.equal(answer.error, undefined, JSON.stringify(answer.error));
      return answer.result;
    };

    // A local, a call through a re-export, an imported type, a std member,
    // and a header import's function.
    assert.equal(await hover(mainUri, main, "local", 2), "```z\nconst local: i32\n```");
    assert.equal(await hover(mainUri, main, "twice", 2), "```z\nexport function twice(value: i32): i32\n```\n\nDoubles a value.");
    assert.equal(await hover(mainUri, main, "Counter", 2), "```z\nexport struct Counter\n```");
    assert.equal(await hover(mainUri, main, ".count", 1, 1), "```z\ncount: i32\n```");
    assert.match(await hover(mainUri, main, "log"), /^```z\nfunction console\.log\(/);
    assert.match(await hover(mainUri, main, "push"), /^```z\nfunction Array<i32>\.push\(/);
    assert.equal(await hover(mainUri, main, "seen", 2), "```z\nlet seen: Array<i32>\n```");
    assert.equal(await hover(mainUri, main, "z_lsp_ticks"), "```z\nfunction z_lsp_ticks(base: i32): i32\n```");
    const hovered = await server.request("textDocument/hover", {
      textDocument: { uri: mainUri }, position: lspPosition(main, "twice", 2, 2),
    });
    assert.deepEqual(hovered.result.range, { start: lspPosition(main, "twice", 2), end: lspPosition(main, "twice", 2, 5) });
    assert.equal(await hover(mainUri, main, "return"), undefined);

    // Definitions across modules, past the re-export, and into the `.zd`.
    assert.deepEqual(await definition(mainUri, main, "twice", 2), {
      uri: shapesUri, range: { start: lspPosition(shapes, "twice"), end: lspPosition(shapes, "twice", 1, 5) },
    });
    assert.deepEqual(await definition(mainUri, main, "local", 2), {
      uri: mainUri, range: { start: lspPosition(main, "local"), end: lspPosition(main, "local", 1, 5) },
    });
    assert.deepEqual(await definition(mainUri, main, "z_lsp_ticks"), {
      uri: contractUri, range: { start: lspPosition(contract, "z_lsp_ticks"), end: lspPosition(contract, "z_lsp_ticks", 1, 11) },
    });

    // A module Stage 0 rejects hovers in its source spellings.
    server.notify("textDocument/didOpen", { textDocument: { uri: shapesUri, languageId: "z", version: 1, text: shapes } });
    assert.deepEqual(await server.diagnosticsFor(shapesUri), []);
    assert.equal(await hover(shapesUri, shapes, "View"), "```z\n@thread(main) export trait View\n```\n\nSomething that draws on the main thread.");
    assert.equal(await hover(shapesUri, shapes, "draw()"), "```z\nfunction draw(): i32\n```");

    // A `.zd` hovers with the signature the header gave its declaration, which
    // leads to the header.
    server.notify("textDocument/didOpen", { textDocument: { uri: contractUri, languageId: "z", version: 1, text: contract } });
    assert.equal(await hover(contractUri, contract, "z_lsp_ticks"),
      "```z\nfunction z_lsp_ticks(base: i32): i32\n```\n\nNative `int z_lsp_ticks(base: int)`");
    assert.equal(await hover(contractUri, contract, "base: _"), "```z\nbase: i32\n```\n\nNative `int`");
    assert.equal(await hover(contractUri, contract, "_;"), "```z\ni32\n```\n\nNative `int`");
    const header = readFileSync(resolve(project, "ticks.h"), "utf8");
    assert.deepEqual(await definition(contractUri, contract, "z_lsp_ticks"), {
      uri: `file://${resolve(project, "ticks.h")}`,
      range: { start: lspPosition(header, "z_lsp_ticks"), end: lspPosition(header, "z_lsp_ticks", 1, 11) },
    });

    // The types and constants of a header, named after its namespace or
    // imported by name, in a type and in an expression.
    writeFileSync(resolve(project, "gauge.h"), [
      "typedef struct ZGauge { int level; } ZGauge;",
      "typedef enum ZTone { ZToneLow = 1, ZToneHigh = 2 } ZTone;",
      "enum { ZGaugeLimit = 9 };",
      "",
    ].join("\n"));
    const gaugePath = resolve(project, "gauge.zs");
    const gaugeUri = `file://${gaugePath}`;
    const gauge = [
      'import native from "./gauge.h";',
      'import { ZGauge } from "./gauge.h";',
      "export struct Panel { left: native.ZGauge; right: ZGauge; tone: native.ZTone; }",
      "export function limit(): i32 { return native.ZGaugeLimit; }",
      "",
    ].join("\n");
    writeFileSync(gaugePath, gauge);
    server.notify("textDocument/didOpen", { textDocument: { uri: gaugeUri, languageId: "z", version: 1, text: gauge } });
    assert.deepEqual(await server.diagnosticsFor(gaugeUri), []);
    assert.equal(await hover(gaugeUri, gauge, "native.ZGauge", 1, 7), "```z\nstruct ZGauge\n```");
    assert.equal(await hover(gaugeUri, gauge, "ZGauge;", 2), "```z\nstruct ZGauge\n```");
    assert.equal(await hover(gaugeUri, gauge, "native.ZTone", 1, 7), "```z\nenum ZTone\n```");
    assert.match(await hover(gaugeUri, gauge, "ZGaugeLimit"), /^```z\nZGaugeLimit: /);

    // `Iterator` is declared in a module the compiler has built in: it hovers
    // as any trait, and there is no file to open.
    const stepsPath = resolve(project, "steps.zs");
    const stepsUri = `file://${stepsPath}`;
    const steps = [
      'import { Iterator } from "std/iteration";',
      "export struct Nothing implements Iterator<i32> {",
      "  count: i32;",
      "  function next(inout this): Option<i32> { return Option.none; }",
      "}",
      "",
    ].join("\n");
    writeFileSync(stepsPath, steps);
    server.notify("textDocument/didOpen", { textDocument: { uri: stepsUri, languageId: "z", version: 1, text: steps } });
    assert.deepEqual(await server.diagnosticsFor(stepsUri), []);
    assert.equal(await hover(stepsUri, steps, "Iterator", 2), "```z\nexport trait Iterator<T>\n```");
    assert.equal(await definition(stepsUri, steps, "Iterator", 2), null);

    // Unsaved text is what is checked, in the open file and in its imports.
    const edited = main.replace("const local", "let local");
    server.notify("textDocument/didChange", { textDocument: { uri: mainUri, version: 2 }, contentChanges: [{ text: edited }] });
    assert.equal(await hover(mainUri, edited, "local", 2), "```z\nlet local: i32\n```");
    const retitled = shapes.replace("Doubles a value.", "Twice the value.");
    server.notify("textDocument/didChange", { textDocument: { uri: shapesUri, version: 2 }, contentChanges: [{ text: retitled }] });
    assert.equal(await hover(mainUri, edited, "twice", 2), "```z\nexport function twice(value: i32): i32\n```\n\nTwice the value.");

    // An error in an imported module is reported on that module. A request
    // answers after the checks it waited on have published.
    server.drain();
    const broken = retitled.replace("return value * 2;", 'return "two";');
    server.notify("textDocument/didChange", { textDocument: { uri: shapesUri, version: 3 }, contentChanges: [{ text: broken }] });
    const errors = await server.diagnosticsFor(shapesUri);
    assert.equal(errors.length, 1, JSON.stringify(errors));
    assert.equal(errors[0].range.start.line, 7);
    assert.equal(errors[0].source, "z");
    assert.deepEqual(await server.diagnosticsFor(mainUri), []);
    server.notify("textDocument/didChange", { textDocument: { uri: shapesUri, version: 4 }, contentChanges: [{ text: retitled }] });
    // Each check that read the module publishes; the last clears it.
    while ((await server.diagnosticsFor(shapesUri)).length > 0) {}
    server.notify("textDocument/didClose", { textDocument: { uri: shapesUri } });

    assert.equal((await server.request("shutdown", null)).result, null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("answers in a file with errors through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-errors"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-errors"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-errors"));
  const shapesPath = resolve(project, "shapes.zs");
  const shapes = [
    "// Doubles a value.",
    "export function twice(value: i32): i32 { return value * 2; }",
    'export function wrong(): i32 { return "text"; }',
    "",
  ].join("\n");
  writeFileSync(shapesPath, shapes);
  const mainPath = resolve(project, "main.zs");
  const errors = Array.from({ length: 25 }, (_, index) => `  const v${index}: i32 = "x";`);
  const main = [
    'import { twice, wrong } from "./shapes.zs";',
    "function main(): i32 {",
    "  const local = twice(21);",
    "  const lost = missing(local);",
    "  const later = lost + 1;",
    '  const typed: i32 = "text";',
    ...errors,
    "  return local + typed;",
    "}",
    "",
  ].join("\n");
  writeFileSync(mainPath, main);
  const server = startLanguageServer(driver);
  try {
    const initialized = await server.request("initialize", { processId: null, capabilities: {} });
    const uri = `file://${mainPath}`;
    const shapesUri = `file://${shapesPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: main } });
    // All of them, past what a command prints, each file's on that file.
    const published = await server.diagnosticsFor(uri);
    assert.deepEqual(published.map((diagnostic) => [diagnostic.range.start.line, diagnostic.message]), [
      [3, "unknown name missing"],
      [5, "expected i32, found String"],
      ...errors.map((_, index) => [6 + index, "expected i32, found String"]),
    ]);
    const imported = await server.diagnosticsFor(shapesUri);
    assert.deepEqual(imported.map((diagnostic) => diagnostic.range.start), [lspPosition(shapes, '"text"')]);

    const ask = async (method: string, needle: string, occurrence = 1) => (await server.request(method, {
      textDocument: { uri }, position: lspPosition(main, needle, occurrence),
    })).result;
    const hover = async (needle: string, occurrence = 1) => (await ask("textDocument/hover", needle, occurrence))?.contents.value;
    assert.equal(await hover("local"), "```z\nconst local: i32\n```");
    assert.equal(await hover("local", 3), "```z\nconst local: i32\n```");
    assert.equal(await hover("typed", 2), "```z\nconst typed: i32\n```");
    assert.equal(await hover("twice", 2), "```z\nexport function twice(value: i32): i32\n```\n\nDoubles a value.");
    assert.equal((await ask("textDocument/definition", "twice", 2)).uri, shapesUri);
    assert.deepEqual((await ask("textDocument/definition", "local", 3)).range.start, lspPosition(main, "local"));
    // No type is known here, so none is shown.
    assert.equal(await hover("lost"), undefined);
    assert.equal(await hover("later"), undefined);

    const colors = async (text: string) => decodedTokens(text, (await server.request("textDocument/semanticTokens/full", {
      textDocument: { uri },
    })).result.data, initialized.result.capabilities.semanticTokensProvider.legend).map((token) => `${token.text} ${token.type}`);
    const colored = await colors(main);
    assert.ok(colored.includes("twice function") && colored.includes("typed variable"), colored.join(", "));

    // Fixing one error leaves the others; fixing the last clears the file.
    server.drain();
    const fewer = main.replace("missing(local)", "twice(local)");
    server.notify("textDocument/didChange", { textDocument: { uri, version: 2 }, contentChanges: [{ text: fewer }] });
    assert.equal((await server.diagnosticsFor(uri)).length, 26);
    const clean = fewer.replaceAll('"x"', "1").replace('"text"', "2");
    server.notify("textDocument/didChange", { textDocument: { uri, version: 3 }, contentChanges: [{ text: clean }] });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("notes where a used value moved through z check and z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "moved-note"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "moved-note"), { recursive: true });
  const project = realpathSync(resolve(directory, "moved-note"));
  const straight = resolve(project, "straight.zs");
  const straightText = [
    "struct Config {",
    "  name: String;",
    "}",
    "function start(config: Config): i32 { return 1; }",
    "function stop(config: Config): i32 { return 0; }",
    "function main(): i32 {",
    '  const config = Config({ name: "app" });',
    "  const started = start(config);",
    "  return started + stop(config);",
    "}",
    "",
  ].join("\n");
  writeFileSync(straight, straightText);
  const help = "copy it at the earlier use, or copy it into a const before both";
  const used = spawnSync(driver, ["check", straight], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(used.status, 1, used.stderr);
  assert.equal(used.stderr, [
    `${straight}:9:25: error[Z0201]: use of moved value "config"`,
    "9 |   return started + stop(config);",
    '  |                         ^^^^^^ use of moved value "config"',
    `${straight}:8:25: note: "config" was moved here`,
    "8 |   const started = start(config);",
    "  |                         ^^^^^^",
    `help: ${help}`,
    "",
  ].join("\n"));

  // A move on one branch is noted too. A value with a deinit has no `copy`,
  // so no help suggests one.
  const branch = resolve(project, "branch.zs");
  writeFileSync(branch, [
    "struct Resource {",
    "  id: i32;",
    "  deinit {}",
    "}",
    "function consume(resource: Resource): void {}",
    "function run(flag: boolean): i32 {",
    "  const resource = Resource({ id: 1 });",
    "  if (flag) {",
    "    consume(resource);",
    "  }",
    "  return resource.id;",
    "}",
    "function main(): i32 { return run(true); }",
    "",
  ].join("\n"));
  const maybe = spawnSync(driver, ["check", branch], { encoding: "utf8", timeout: 60_000, killSignal: "SIGKILL" });
  assert.equal(maybe.status, 1, maybe.stderr);
  assert.equal(maybe.stderr, [
    `${branch}:11:10: error[Z0202]: value "resource" may have been moved on another control-flow path`,
    "11 |   return resource.id;",
    '  |          ^^^^^^^^ value "resource" may have been moved on another control-flow path',
    `${branch}:9:13: note: "resource" was moved here`,
    "9 |     consume(resource);",
    "  |             ^^^^^^^^",
    "",
  ].join("\n"));

  // z lsp publishes the note as related information and the help after the
  // message, as Stage 0's server does.
  const server = startLanguageServer(driver, process.env);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    server.notify("initialized", {});
    const uri = `file://${straight}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: straightText } });
    assert.deepEqual(await server.diagnosticsFor(uri), [{
      range: { start: { line: 8, character: 24 }, end: { line: 8, character: 30 } },
      severity: 1,
      source: "z",
      code: "Z0201",
      message: `use of moved value "config"\nhelp: ${help}`,
      data: { helps: [help] },
      relatedInformation: [{
        location: { uri, range: { start: { line: 7, character: 24 }, end: { line: 7, character: 30 } } },
        message: '"config" was moved here',
      }],
    }]);
    assert.equal((await server.request("shutdown", null)).result, null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("checks a z.json package with native platforms through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-package"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-package/src"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-package"));
  writeFileSync(resolve(project, "z.json"), JSON.stringify({
    package: { name: "panel", version: "0.0.0" },
    library: {
      entry: "src/panel.zs",
      native: { platforms: { macos: { link: { frameworks: ["Foundation"] } } } },
    },
  }));
  const panelPath = resolve(project, "src/panel.zs");
  const panel = 'export { Width } from "./width.zs";\n';
  writeFileSync(panelPath, panel);
  const widthPath = resolve(project, "src/width.zs");
  const width = [
    'import clock from "./clock.h";',
    "",
    "// A panel's width in points.",
    "export const Width: i32 = 320;",
    "",
    "export function ticks(): i32 {",
    "  return clock.z_lsp_clock();",
    "}",
    "",
  ].join("\n");
  writeFileSync(widthPath, width);
  writeFileSync(resolve(project, "src/clock.h"), "int z_lsp_clock(void);\n");
  const contractPath = resolve(project, "src/clock.h.zd");
  const contract = 'declare module "clock.h" {\n  export function z_lsp_clock(): _;\n}\n';
  writeFileSync(contractPath, contract);
  const server = startLanguageServer(driver);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    // A `.zd` open alone, with no same-named module, is read by the package's check.
    const contractUri = `file://${contractPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: contractUri, languageId: "z", version: 1, text: contract } });
    const declared = await server.request("textDocument/hover", {
      textDocument: { uri: contractUri }, position: lspPosition(contract, "z_lsp_clock"),
    });
    assert.equal(declared.result?.contents.value, "```z\nfunction z_lsp_clock(): i32\n```\n\nNative `int z_lsp_clock()`");
    const panelUri = `file://${panelPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: panelUri, languageId: "z", version: 1, text: panel } });
    assert.deepEqual(await server.diagnosticsFor(panelUri), []);
    const answer = await server.request("textDocument/hover", {
      textDocument: { uri: panelUri }, position: lspPosition(panel, "Width"),
    });
    assert.equal(answer.result?.contents.value, "```z\nconst Width: i32\n```");
    const target = await server.request("textDocument/definition", {
      textDocument: { uri: panelUri }, position: lspPosition(panel, "Width"),
    });
    assert.equal(target.result?.uri, `file://${widthPath}`);
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("hovers and goes to annotated locals and parameters through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-locals"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-locals"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-locals"));
  const mainPath = resolve(project, "main.zs");
  const main = [
    "function main(): i32 {",
    "  let i: usize = 0;",
    "  const limit: usize = 3;",
    "  while (i < limit) {",
    "    i = i + 1;",
    "  }",
    "  return i32(i) - 3;",
    "}",
    "",
    "class Tally {",
    "  total: usize;",
    "",
    "  constructor(start: usize) {",
    "    this.total = start;",
    "  }",
    "}",
    "",
    "function shifted(): usize {",
    "  const shift = (by: usize): usize => by + 1;",
    "  let sum = shift(2);",
    '  const word = "é";',
    "  sum = sum + word.byteLength;",
    "  return sum;",
    "}",
    "",
  ].join("\n");
  writeFileSync(mainPath, main);
  const server = startLanguageServer(driver);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    const uri = `file://${mainPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: main } });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    const hoverAt = async (needle: string, occurrence: number) => (await server.request("textDocument/hover", {
      textDocument: { uri }, position: lspPosition(main, needle, occurrence),
    })).result?.contents.value;
    assert.equal(await hoverAt("i:", 1), "```z\nlet i: usize\n```");
    assert.equal(await hoverAt("limit", 1), "```z\nconst limit: usize\n```");
    assert.equal(await hoverAt("i <", 1), "```z\nlet i: usize\n```");
    assert.equal(await hoverAt("limit", 2), "```z\nconst limit: usize\n```");
    const target = await server.request("textDocument/definition", {
      textDocument: { uri }, position: lspPosition(main, "i + 1", 1),
    });
    assert.equal(target.result?.uri, uri);
    assert.deepEqual(target.result?.range.start, lspPosition(main, "i:", 1));
    // A constructor's and a closure's parameters resolve like a function's.
    assert.equal(await hoverAt("start", 1), "```z\nstart: usize\n```");
    assert.equal(await hoverAt("start", 2), "```z\nstart: usize\n```");
    assert.equal(await hoverAt("by +", 1), "```z\nby: usize\n```");
    // A character of several bytes just before the name.
    assert.equal(await hoverAt("sum =", 2), "```z\nlet sum: usize\n```");
    const definitionAt = async (needle: string) => (await server.request("textDocument/definition", {
      textDocument: { uri }, position: lspPosition(main, needle, 1),
    })).result?.range.start;
    assert.deepEqual(await definitionAt("start;"), lspPosition(main, "start", 1));
    assert.deepEqual(await definitionAt("by +"), lspPosition(main, "by:", 1));
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("hovers types from modules the file does not import by their declared names through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-hidden-types"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-hidden-types"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-hidden-types"));
  writeFileSync(resolve(project, "boxes.zs"), "export struct Box<T> {\n  value: T;\n}\n");
  writeFileSync(resolve(project, "lib.zs"), [
    'import { Box } from "./boxes.zs";',
    "",
    "export function box<T>(value: T): Box<T> {",
    "  return Box<T>({ value });",
    "}",
    "",
    "export function boxes(): Array<Box<boolean>> {",
    "  return Array<Box<boolean>>();",
    "}",
    "",
  ].join("\n"));
  const mainPath = resolve(project, "main.zs");
  const main = [
    'import { box, boxes } from "./lib.zs";',
    "",
    "function main(): i32 {",
    "  const made = box(true);",
    "  let list = boxes();",
    "  list.push(made);",
    "  return i32(list.length) - 1;",
    "}",
    "",
  ].join("\n");
  writeFileSync(mainPath, main);
  const server = startLanguageServer(driver);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    const uri = `file://${mainPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text: main } });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    const hoverAt = async (needle: string) => (await server.request("textDocument/hover", {
      textDocument: { uri }, position: lspPosition(main, needle),
    })).result?.contents.value;
    assert.equal(await hoverAt("made ="), "```z\nconst made: Box<boolean>\n```");
    assert.equal(await hoverAt("box(true"), "```z\nexport function box<T>(value: T): Box<T>\n```");
    assert.equal(await hoverAt("list ="), "```z\nlet list: Array<Box<boolean>>\n```");
    assert.equal(await hoverAt("push"), "```z\nfunction Array<Box<boolean>>.push(Box<boolean>): void\n```");
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

// Each token in LSP's relative encoding, with the text it covers.
function decodedTokens(text: string, data: number[], legend: { tokenTypes: string[] }) {
  const lines = text.split("\n");
  const tokens: { text: string; type: string; modifiers: number }[] = [];
  let line = 0;
  let character = 0;
  for (let index = 0; index < data.length; index += 5) {
    character = data[index] === 0 ? character + data[index + 1] : data[index + 1];
    line += data[index];
    tokens.push({
      text: lines[line]!.slice(character, character + data[index + 2]),
      type: legend.tokenTypes[data[index + 3]]!,
      modifiers: data[index + 4],
    });
  }
  return tokens;
}

test("colors names from the native check through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-tokens"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-tokens"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-tokens"));
  const shapesPath = resolve(project, "shapes.zs");
  const shapes = [
    "@thread(main) export trait View {",
    "  function draw(): i32;",
    "}",
    "",
    "export enum Mode {",
    "  idle,",
    "  busy,",
    "}",
    "",
    "export struct Counter {",
    "  count: i32;",
    "",
    "  function doubled(): i32 {",
    "    return this.count * 2;",
    "  }",
    "}",
    "",
    "export function twice(value: i32): i32 {",
    "  return value * 2;",
    "}",
    "",
  ].join("\n");
  writeFileSync(shapesPath, shapes);
  // Stage 0 rejects both the trait's attribute and this re-export.
  writeFileSync(resolve(project, "index.zs"), 'export { twice, Counter, Mode, View } from "./shapes.zs";\n');
  const mainPath = resolve(project, "main.zs");
  const main = [
    'import console from "std/console";',
    'import { twice, Counter, Mode } from "./index.zs";',
    "",
    "function pick(mode: Mode): i32 {",
    "  return match (mode) {",
    "    idle => 0;",
    "    busy => 1;",
    "  };",
    "}",
    "",
    "function main(): i32 {",
    "  const local = twice(21);",
    "  let counter = Counter({ count: local });",
    "  let seen = Array<i32>();",
    "  seen.push(counter.doubled());",
    "  console.log(`${counter.count}`);",
    "  return pick(Mode.idle) + local - 42;",
    "}",
    "",
    "function steps(): i32 {",
    "  let taken: i32 = 0;",
    "  const stride: i32 = 2;",
    "  taken = taken + stride;",
    "  return taken;",
    "}",
    "",
    "class Tally {",
    "  total: i32;",
    "",
    "  constructor(start: i32) {",
    "    this.total = start;",
    "  }",
    "}",
    "",
    "function scaled(): i32 {",
    "  const scale = (factor: i32): i32 => factor * 2;",
    "  return scale(21) - 42;",
    "}",
    "",
  ].join("\n");
  writeFileSync(mainPath, main);
  const stage0 = spawnSync(process.execPath, [cli, "check", mainPath], { encoding: "utf8", timeout: 60_000 });
  assert.notEqual(stage0.status, 0, stage0.stdout);
  const server = startLanguageServer(driver);
  try {
    const initialized = await server.request("initialize", { processId: null, capabilities: {} });
    const legend = initialized.result.capabilities.semanticTokensProvider.legend;
    // The editor registers one legend for either server.
    assert.deepEqual(legend.tokenTypes, [...semanticTokenTypes]);
    assert.deepEqual(legend.tokenModifiers, [...semanticTokenModifiers]);
    const tokensOf = async (uri: string, text: string) => {
      const response = await server.request("textDocument/semanticTokens/full", { textDocument: { uri } });
      return decodedTokens(text, response.result.data, legend);
    };
    // `type/modifiers` of the `occurrence`th token covering `name`.
    const classOf = (tokens: { text: string; type: string; modifiers: number }[], name: string, occurrence = 1) => {
      const found = tokens.filter((token) => token.text === name)[occurrence - 1];
      return found ? `${found.type}/${found.modifiers}` : "none";
    };
    const mainUri = `file://${mainPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: mainUri, languageId: "z", version: 1, text: main } });
    assert.deepEqual(await server.diagnosticsFor(mainUri), []);
    const colored = await tokensOf(mainUri, main);
    assert.equal(classOf(colored, "console"), "namespace/4");
    assert.equal(classOf(colored, "twice"), "function/0");
    assert.equal(classOf(colored, "Counter"), "type/0");
    assert.equal(classOf(colored, "Mode"), "enum/0");
    assert.equal(classOf(colored, "pick"), "function/1");
    assert.equal(classOf(colored, "mode"), "parameter/1");
    assert.equal(classOf(colored, "mode", 2), "parameter/0");
    assert.equal(classOf(colored, "i32"), "type/4");
    assert.equal(classOf(colored, "idle"), "enumMember/0");
    assert.equal(classOf(colored, "local"), "variable/3");
    assert.equal(classOf(colored, "twice", 2), "function/0");
    assert.equal(classOf(colored, "counter"), "variable/1");
    assert.equal(classOf(colored, "count"), "property/0");
    assert.equal(classOf(colored, "Array"), "type/4");
    assert.equal(classOf(colored, "push"), "method/4");
    assert.equal(classOf(colored, "doubled"), "method/0");
    assert.equal(classOf(colored, "count", 2), "property/0");
    assert.equal(classOf(colored, "idle", 2), "enumMember/0");
    assert.equal(classOf(colored, "local", 3), "variable/2");
    // Annotated locals color from their bindings, as inferred ones do.
    assert.equal(classOf(colored, "taken"), "variable/1");
    assert.equal(classOf(colored, "stride"), "variable/3");
    assert.equal(classOf(colored, "taken", 3), "variable/0");
    assert.equal(classOf(colored, "stride", 2), "variable/2");
    // So do a constructor's and a closure's parameters.
    assert.equal(classOf(colored, "start"), "parameter/1");
    assert.equal(classOf(colored, "start", 2), "parameter/0");
    assert.equal(classOf(colored, "factor"), "parameter/1");
    assert.equal(classOf(colored, "factor", 2), "parameter/0");
    assert.equal(classOf(colored, "return"), "keyword/0");
    // Declaration keywords keep their grammar scopes.
    assert.equal(classOf(colored, "function"), "none");

    const shapesUri = `file://${shapesPath}`;
    server.notify("textDocument/didOpen", { textDocument: { uri: shapesUri, languageId: "z", version: 1, text: shapes } });
    // Colors come from a finished check: the editor asks again once it publishes.
    assert.deepEqual(await server.diagnosticsFor(shapesUri), []);
    const declared = await tokensOf(shapesUri, shapes);
    assert.equal(classOf(declared, "@"), "modifier/0");
    assert.equal(classOf(declared, "thread"), "modifier/0");
    assert.equal(classOf(declared, "main"), "property/6");
    assert.equal(classOf(declared, "View"), "interface/1");
    assert.equal(classOf(declared, "draw"), "method/1");
    assert.equal(classOf(declared, "Mode"), "enum/1");
    assert.equal(classOf(declared, "busy"), "enumMember/1");
    assert.equal(classOf(declared, "Counter"), "type/1");
    assert.equal(classOf(declared, "count"), "property/1");
    assert.equal(classOf(declared, "doubled"), "method/1");
    assert.equal(classOf(declared, "this"), "keyword/0");
    assert.equal(classOf(declared, "count", 2), "property/0");
    assert.equal(classOf(declared, "value"), "parameter/1");
    assert.equal(classOf(declared, "value", 2), "parameter/0");

    // A statement that does not parse colors the name it declares.
    server.drain();
    const broken = main.replace("  return pick(", "  const fresh = oops\n  return pick(");
    server.notify("textDocument/didChange", {
      textDocument: { uri: mainUri, version: 2 }, contentChanges: [{ text: broken }],
    });
    assert.equal((await server.diagnosticsFor(mainUri)).length, 1);
    const partial = await tokensOf(mainUri, broken);
    assert.equal(classOf(partial, "fresh"), "variable/3");
    assert.equal(classOf(partial, "oops"), "none");
    assert.equal(classOf(partial, "pick", 2), "function/0");
    assert.equal(partial.length, colored.length + 2);

    // So does a declaration, whatever does not parse in it. Names in it that
    // no check reads now keep their last colors.
    let version = 2;
    const recolored = async (text: string, errors: number) => {
      server.drain();
      version += 1;
      server.notify("textDocument/didChange", {
        textDocument: { uri: mainUri, version }, contentChanges: [{ text }],
      });
      assert.equal((await server.diagnosticsFor(mainUri)).length, errors);
      return tokensOf(mainUri, text);
    };
    for (const declaration of ["const fresh: = oops;", 'const fresh = "oops;', "const fresh = `oops;"]) {
      assert.deepEqual(await recolored(main, 0), colored);
      const added = await recolored(`${main}${declaration}\n`, 1);
      assert.equal(classOf(added, "fresh"), "variable/3", declaration);
      assert.equal(classOf(added, "oops"), "none", declaration);
      assert.equal(classOf(added, "pick"), "function/1", declaration);
      assert.equal(classOf(added, "local", 3), "variable/2", declaration);
      assert.equal(added.length, colored.length + 2, declaration);
    }
    assert.deepEqual(await recolored(main, 0), colored);
    const kept = await recolored(main.replace("function pick(mode: Mode)", "function pick(mode: )"), 1);
    assert.equal(classOf(kept, "pick"), "function/1");
    assert.equal(classOf(kept, "pick", 2), "function/0");
    assert.equal(classOf(kept, "mode", 2), "parameter/0");
    assert.equal(classOf(kept, "local", 3), "variable/2");
    assert.equal(kept.length, colored.length - 1);
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("completes names, members, imports, and contracts through z lsp", async () => {
  const { directory, driver } = standaloneDriver();
  rmSync(resolve(directory, "language-server-completion"), { recursive: true, force: true });
  mkdirSync(resolve(directory, "language-server-completion"), { recursive: true });
  const project = realpathSync(resolve(directory, "language-server-completion"));
  for (const name of ["value-resource.h", "value-resource.h.zd"]) {
    copyFileSync(resolve(projectRoot, "tests/fixtures", name), resolve(project, name));
  }
  writeFileSync(resolve(project, "shapes.zs"), [
    "// A place.",
    "export struct Point { value: i32; other: i32; private hidden: i32 = 0; }",
    "export class Counter {",
    "  private count: i32;",
    "  constructor() { this.count = 0; }",
    "  static function shared(): Counter { return new Counter(); }",
    "  function add(inout this, amount: i32): void { this.count = this.count + amount; }",
    "}",
    "export enum Shape { empty, circle i32 }",
    "export trait Named { function name(): String; }",
    "function unexported(): void {}",
    "",
  ].join("\n"));
  const mainPath = resolve(project, "main.zs");
  const contractPath = resolve(project, "value-resource.h.zd");
  writeFileSync(mainPath, "function main(): i32 { return 0; }\n");
  const server = startLanguageServer(driver);
  // The items at `|` in `text`, which replaces the document.
  const complete = async (path: string, text: string): Promise<any[]> => {
    const at = text.indexOf("|");
    const source = text.slice(0, at) + text.slice(at + 1);
    const uri = `file://${path}`;
    server.notify("textDocument/didChange", { textDocument: { uri, version: 2 }, contentChanges: [{ text: source }] });
    const answer = await server.request("textDocument/completion", {
      textDocument: { uri }, position: lspPosition(text, "|"),
    });
    assert.equal(answer.result?.isIncomplete, true, JSON.stringify(answer));
    return answer.result.items;
  };
  const labels = async (text: string) => (await complete(mainPath, text)).map((item) => item.label);
  const contractLabels = async (text: string) => (await complete(contractPath, text)).map((item) => item.label);
  const inMain = (body: string, imports = 'import { Counter, Named, Point, Shape } from "./shapes.zs";') =>
    `${imports}\nfunction main(): i32 {\n  let point = Point({ value: 1, other: 2 });\n  let counter = new Counter();\n  ${body}\n  return 0;\n}\n`;
  try {
    const initialized = await server.request("initialize", { processId: null, capabilities: {} });
    assert.ok(initialized.result.capabilities.completionProvider.triggerCharacters.includes("."));
    for (const path of [mainPath, contractPath]) {
      server.notify("textDocument/didOpen", {
        textDocument: { uri: `file://${path}`, languageId: "z", version: 1, text: readFileSync(path, "utf8") },
      });
    }

    // Members, which leave out what this module cannot name.
    const members = await complete(mainPath, inMain("point.|"));
    assert.deepEqual(members.map((item) => [item.label, item.detail]), [["value", "value: i32"], ["other", "other: i32"]]);
    assert.deepEqual(await labels(inMain("point.| = 3;")), ["value", "other"]);
    assert.deepEqual(await labels(inMain("if (point.ot|) {")), ["other"]);
    assert.deepEqual(await labels(inMain("counter.|")), ["add"]);
    assert.deepEqual(await labels(inMain("Counter.|")), ["shared"]);
    assert.deepEqual(await labels(inMain("const shape = Shape.|;")), ["empty", "circle"]);
    const text = await labels(inMain('const text = "a"; text.|;'));
    assert.ok(text.includes("byteLength") && text.includes("startsWith"), text.join(", "));
    // An argument a method that Z provides can do without shows its default.
    assert.deepEqual((await complete(mainPath, inMain('const text = "a"; text.utf16|;'))).map((item) => item.detail),
      ["utf16ToByte(units: usize, start: usize = 0): Option<usize>", "utf16IndexOf(in String): Option<usize>"]);
    const bounded = 'import { Named } from "./shapes.zs";\nfunction show<T: Named>(in value: T): void { value.|; }\n';
    assert.deepEqual(await labels(bounded), ["name"]);
    // Nothing stands before the brace, and a string is no type's name.
    assert.ok(Array.isArray(await labels("{|")));
    assert.deepEqual(await labels('const size = "é".byteL.|;\n'), []);

    // A vector's type makes one; a vector has its methods, a comparison its own.
    const vectors = (body: string) => labels(inMain(`const v = Vector<f32, 4>.zero; ${body}`, 'import { Vector } from "std/simd";\nimport { Counter, Point } from "./shapes.zs";'));
    assert.deepEqual(await vectors("const w = Vector<f32, 4>.|;"), ["zero", "load", "fill"]);
    assert.deepEqual((await vectors("v.|;")).sort(), ["store", "sum"]);
    assert.deepEqual((await vectors("const m = v == v; m.|;")).sort(), ["all", "any", "select"]);

    // Names: what is in scope before the cursor, then imports and keywords.
    const names = await labels(inMain("const after = |; const later = 1;"));
    for (const name of ["point", "counter", "Point", "Shape", "main", "return"]) assert.ok(names.includes(name), name);
    assert.ok(!names.includes("later"), names.join(", "));
    assert.deepEqual((await labels(inMain("cou|"))).filter((name) => name.startsWith("cou")), ["counter"]);

    // Fields a literal or a pattern still needs, and argument labels.
    assert.deepEqual(await labels(inMain("point = Point({ value: 1, | });")), ["other"]);
    assert.deepEqual(await labels(inMain("const { other, | } = point;")), ["value"]);

    // Imports, from a project module and a standard one.
    assert.deepEqual((await labels('import { Point, | } from "./shapes.zs";\nfunction main(): i32 { return 0; }\n')).sort(),
      ["Counter", "Named", "Shape"]);
    assert.ok((await labels('import { | } from "std/collections";\nfunction main(): i32 { return 0; }\n')).includes("Map"));
    assert.ok((await labels("@th|\nfunction main(): i32 { return 0; }\n")).some((label) => label.startsWith("thread")));

    // Nothing is offered in text or in a comment.
    assert.deepEqual(await labels(inMain('const text = "point.|";')), []);
    assert.deepEqual(await labels(inMain("// point.|")), []);

    // A contract: the header's own names, and what each block takes.
    const contract = (body: string) => `declare module "value-resource.h" {\n${body}\n}\n`;
    assert.deepEqual(await contractLabels(contract("  export type ZImage;\n  export type Z|")), ["ZTexture", "ZTexture2D", "ZTextureCubemap"]);
    const functions = await contractLabels(contract("  export function z_image_drop(move image: _): _;\n  export function z_image_|"));
    assert.ok(functions.includes("z_image_make") && !functions.includes("z_image_drop"), functions.join(", "));
    const releases = await contractLabels(contract("  export type ZImage {\n    move;\n    deinit z_image_|\n  }"));
    assert.ok(releases.includes("z_image_drop"), releases.join(", "));
    assert.deepEqual(await contractLabels(contract("  export function z_image_width(in |: _): _;")), ["image"]);
    assert.deepEqual(await contractLabels(contract("  export function z_image_make(width: _): _ {\n    ow|\n  }")), ["owned"]);
    assert.deepEqual(await contractLabels(contract("  export type ZImage {\n    de|\n  }")), ["deinit"]);
    // A type that extends another: the word, the types, the test, and what it asks.
    assert.deepEqual(await contractLabels(contract("  export type ZTexture |")), ["extends"]);
    assert.deepEqual(await contractLabels(contract("  export type ZTexture extends ZIm|")), ["ZImage"]);
    const child = (test: string) => contractLabels(contract(`  export type ZTexture extends ZImage {\n    ${test}\n  }`));
    assert.deepEqual(await child("|"), ["when"]);
    assert.deepEqual(await child("when z_image_wid|"), ["z_image_width"]);
    assert.deepEqual(await child("when z_image_width(thi|"), ["this"]);
    assert.deepEqual(await contractLabels(contract("  export function z_image_width(in image: _): void throws _ {\n    call|\n  }")), ["callback"]);
    // A byte buffer: its line, its two facts, and the parameters they name.
    const buffer = (line: string, result = "_") => contractLabels(contract(
      `  export function z_image_width(in image: _, count: _): ${result} {\n    ${line}\n  }`));
    assert.deepEqual(await buffer("proj|"), ["project"]);
    assert.deepEqual(await buffer("proj|", "void throws _"), ["project"]);
    assert.deepEqual(await buffer("project input: Slice<u8> { | }"), ["data", "length"]);
    assert.deepEqual(await buffer("project input: Slice<u8> { data image; length | }", "void throws _"), ["image", "count"]);

    // A contract no module imports still says what its words mean.
    const opened = contract([
      "  export type ZImage {", "    move;", "    deinit z_image_drop;", "  }",
      "  export function z_image_make(width: _): _ {", "    owned;", "  }",
      "  export function z_image_drop(move image: _): _;",
    ].join("\n"));
    const contractUri = `file://${contractPath}`;
    server.notify("textDocument/didChange", { textDocument: { uri: contractUri, version: 3 }, contentChanges: [{ text: opened }] });
    const at = async (method: string, needle: string, occurrence = 1) => (await server.request(method, {
      textDocument: { uri: contractUri }, position: lspPosition(opened, needle, occurrence, 1),
    })).result;
    const hover = async (needle: string, occurrence = 1) => (await at("textDocument/hover", needle, occurrence)).contents.value;
    assert.equal(await hover("width"), "```z\nwidth: _\n```\n\nNative `int`");
    assert.equal(await hover("image: _"), "```z\nmove image: _\n```\n\nNative `ZImage`");
    assert.equal(await hover("owned"), "```z\nowned\n```\n\nthe caller owns the result");
    assert.equal(await hover("z_image_drop"),
      "```z\nexport function z_image_drop(move image: _): _\n```\n\nNative `void z_image_drop(image: ZImage)`");
    // What releases a value is declared here; a declaration leads to the header.
    const target = await at("textDocument/definition", "z_image_drop");
    assert.equal(target.uri, contractUri);
    assert.deepEqual(target.range.start, lspPosition(opened, "z_image_drop", 2));
    const native = await at("textDocument/definition", "z_image_drop", 2);
    assert.equal(native.uri, `file://${resolve(project, "value-resource.h")}`);
    assert.match(readFileSync(resolve(project, "value-resource.h"), "utf8").split("\n")[native.range.start.line]!, /void z_image_drop\(/);

    // A type is shown without the module name an `import { ... }` makes up.
    const made = await complete(mainPath, inMain("const made = z_image_make(3); mad|", 'import { Counter, Point } from "./shapes.zs";\nimport { z_image_make } from "./value-resource.h";'));
    assert.deepEqual(made.map((item) => [item.label, item.detail]), [["made", "const made: ZImage"]]);

    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

test("answers completion while a long check runs through z lsp", async () => {
  // The server on Windows cannot see input that arrives during a check.
  if (process.platform === "win32") return;
  const { directory, driver } = standaloneDriver();
  const path = resolve(realpathSync(directory), "language-server-long-check.zs");
  const steps = Array.from({ length: 7000 }, (_, index) =>
    `function step${index}(value: i32): i32 { const next = value + ${index}; const twice = next * 2; return twice - value; }`);
  const program = (line: string) => [...steps, "function main(): i32 {", "  const total = step0(1);", line, "  return total;", "}", ""].join("\n");
  const text = program("");
  writeFileSync(path, text);
  const uri = `file://${path}`;
  const server = startLanguageServer(driver);
  try {
    await server.request("initialize", { processId: null, capabilities: {} });
    server.notify("textDocument/didOpen", { textDocument: { uri, languageId: "z", version: 1, text } });
    assert.deepEqual(await server.diagnosticsFor(uri), []);
    const edited = program("  tot");
    server.notify("textDocument/didChange", { textDocument: { uri, version: 2 }, contentChanges: [{ text: edited }] });
    let checked = false;
    const diagnostics = server.diagnosticsFor(uri).then((published) => {
      checked = true;
      return published;
    });
    // The pause that starts the check, and the start of the check.
    await new Promise((done) => setTimeout(done, 400));
    const answer = await server.request("textDocument/completion", {
      textDocument: { uri }, position: lspPosition(edited, "  tot\n", 1, 5),
    });
    assert.equal(checked, false, "the check finished before the answer");
    assert.deepEqual(answer.result.items.map((item: any) => [item.label, item.detail]), [["total", "const total: i32"]]);
    // The stopped check starts over.
    assert.equal((await diagnostics)[0].message, "expected `;`, found return");
    await server.request("shutdown", null);
    server.notify("exit", null);
    assert.equal(await server.exited, 0, server.stderr());
  } finally {
    server.kill();
  }
}, 300_000);

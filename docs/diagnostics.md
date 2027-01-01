# Z diagnostics

Diagnostics are part of Z's language ergonomics. The compiler reports a stable
code, a primary error location, relevant secondary locations, explanatory
notes, and actionable help when the compiler can recommend a safe correction.

```text
example.zs:9:10: error[Z0201]: use of moved value "first"
9 |   return first.id + second.id;
  |          ^^^^^ use of moved value "first"
example.zs:8:18: note: "first" was moved here
8 |   const second = first;
  |                  ^^^^^
help: copy it at the earlier use, or copy it into a const before both
```

Each note after an error names another place the error involves, in the
error's `path:line:column` shape and with its source line when it is in the
error's file. At most one `help:` line follows, with no location. A use of a
moved value (`Z0201`), or of one that may have been moved on another
control-flow path (`Z0202`), notes where it moved; when a loop reaches its own
move again, the note says the move was in an earlier iteration. The help
suggests `copy` only when the value's type can be copied.

The native compiler goes on past an error, and reports each one it finds, by
module and then by place:

```text
counts.zs:4:22: error: expected i32, found String
4 |   const count: i32 = "three";
  |                      ^

counts.zs:5:17: error: unknown name missing
5 |   const total = missing(count);
  |                 ^
```

- A statement reports one error. An `if` or a loop reports one for its header,
  and its body is checked all the same.
- A statement or declaration that does not parse reports its syntax error, and
  the check goes on with the one after it. A string without an end stops with
  its line. A missing `}` is reported where the next declaration begins.
- A declaration reports one error, and so does an import whose module or header
  cannot be loaded. The rest is checked without it.
- What follows from an error already reported is not reported. A local whose
  declaration has an error has no known type, so a statement that uses it
  reports nothing. One declared with a type, as `count` above, keeps it.
- A statement that uses a function, type, or import with an error of its own
  reports nothing, in any module. A declaration that names such a type is not
  checked further, and what uses it is quiet too. Of the bodies in either, only
  unknown names are reported.
- A command prints the first 20 errors and how many are left. The language
  server publishes them all.

An error that only lowering finds is reported alone, once no other is left. An
entry module or a `z.json` that cannot be read stops the command.

The bootstrap reserves these code families:

| Range | Area |
|---|---|
| `Z01xx` | numeric safety and arithmetic |
| `Z02xx` | ownership, moves, borrows, and captures |
| `Z03xx` | initialization, parameter capabilities, and collection access |
| `Z04xx` | formatting, console, and string construction |
| `Z07xx` | async effects, task structure, and suspension safety |
| `Z08xx` | foreign declaration and API-contract normalization |
| `Z09xx` | tests and project-command validation |
| `Z10xx` | valid Z shapes outside the current native executable tier |

Currently structured codes include:

| Code | Meaning |
|---|---|
| `Z0101` | compile-time integer overflow |
| `Z0102` | compile-time integer division or remainder by zero |
| `Z0103` | compile-time shift count outside the integer width |
| `Z0104` | invalid explicit numeric construction or conversion |
| `Z0201` | use or capture after ownership transfer |
| `Z0202` | value may move on another control-flow path |
| `Z0203` | attempted ownership transfer through a borrow |
| `Z0204` | attempted extraction of a cleanup-bearing field or element from owning aggregate storage |
| `Z0205` | mutation or ownership transfer conflicts with a live owner-tied view |
| `Z0206` | owner-tied view escapes or uses an unsupported provenance/storage shape |
| `Z0207` | invalid type-position `readonly`, or a mutating method called through a readonly collection |
| `Z0210` | mutation through an immutable closure capture |
| `Z0211` | cleanup-bearing move capture needs an explicitly typed owned closure |
| `Z0212` | borrowed capturing closure cannot become a storable function value |
| `Z0213` | environment-carrying function value cannot cross a context-free C callback boundary |
| `Z0214` | an escaping C callback declaration is missing its explicit thread or release contract |
| `Z0215` | closure parameter type cannot be inferred without a contextual function type |
| `Z0216` | throwing closure cannot become a general stored function value |
| `Z0217` | explicit copy requested for a type without an independent-copy capability |
| `Z0218` | explicit move requested for a view, non-owning value, or type without move capability |
| `Z0220` | object binding pattern or partial aggregate extraction is invalid for the source type |
| `Z0230` | borrowed match requires named, stored enum storage |
| `Z0231` | ownership-bearing pattern field cannot be extracted from borrowed match storage |
| `Z0240` | native value storage is used in a context without a proven relocation/initialization contract |
| `Z0301` | invalid or missing `inout` capability |
| `Z0302` | invalid or missing `out` capability |
| `Z0303` | read before initialization |
| `Z0304` | value may be uninitialized on another path |
| `Z0305` | out parameter is not initialized on every success path |
| `Z0310` | value is not valid stored collection iteration input |
| `Z0311` | a loop cannot read this iterator or generator this way, or its collection changes while it reads |
| `Z0401` | console method or value has no supported formatter |
| `Z0402` | formatting a cleanup-bearing temporary requires stored ownership |
| `Z0403` | console is used without an explicit standard-module import |
| `Z0501` | invalid standard-module path, import shape, or export |
| `Z0601` | circular Z source-module import |
| `Z0602` | missing Z module or exported declaration |
| `Z0603` | duplicate source-module export or binding, or overloaded functions, methods, or constructors that can't be told apart |
| `Z0604` | invalid module-level constant declaration, type, or initializer |
| `Z0610` | public C ABI name collides with the generated target runtime contract |
| `Z0611` | configured C-ABI library runtime initializer has an invalid ownership or effect shape |
| `Z0620` | `if comptime` condition is not known at compile time |
| `Z0700` | async program is valid but uses a shape outside the current executable lowering tier |
| `Z0701` | invalid `await` context or operand |
| `Z0702` | async call is missing `await` or `task`, or a cancel, scope close, or async generator step is not directly under `await` |
| `Z0703` | `task` or `async scope` is outside its required structured context |
| `Z0704` | borrowed storage could remain live in a task or across suspension |
| `Z0710` | executor, task-scope, or channel operation outside its supported shape, such as a `TaskScope.schedule` executor other than `thread.main` or a unique `Receiver.receive` that is not awaited directly |
| `Z0711` | main-isolated function, method, field, or type used where code is not known to run on `thread.main`, or a hop to `thread.main` outside an async function |
| `Z0801` | malformed, unmatched, or conflicting foreign API contract metadata |
| `Z0802` | native declaration is unavailable for the explicit project deployment target |
| `Z0803` | no unique best overload exists for a call or construction, or no member of an overloaded function or static method read as a value has the function type it needs |
| `Z0804` | native declaration is deprecated for the explicit project deployment target |
| `Z0805` | a typed native status result is called without `try` or `attempt` |
| `Z0810` | Objective-C protocol adaptation or protocol-property binding is invalid |
| `Z0811` | a native callback connection is malformed or its ownership-bearing token is discarded |
| `Z0812` | an Objective-C retained protocol registration is malformed or its ownership-bearing token is discarded |
| `Z0814` | native Objective-C subclass construction, override, lifecycle, or composition exceeds the supported tier |
| `Z0820` | raw native source uses an unsupported declaration, context, or operand capability |
| `Z0821` | a value representation cannot cross the first raw native boundary |
| `Z0822` | an unsafe block is nested, asynchronous, suspending, or captures an escaping environment |
| `Z0823` | an unsupported native call needs unsafe, or an unsafe pointer assertion/pass-through is incompatible |
| `Z1000` | valid Z declaration, type, statement, or expression has no representation in the current native compiler tier |

CLI diagnostics render source context. Language-server diagnostics expose the
same code and message, each note as related information, and the help after the
message and as machine-readable `data.helps` for future editor quick fixes.

`Z1000` is a compiler-staging boundary, not a language rejection. The same
source remains valid Z and may compile through Stage 0; the fixed-point native
compiler reports the exact source construct that its current backend cannot yet
represent. Async staging continues to use the more specific `Z0700`.

A backend failure that escapes this catalog is rendered as `internal compiler
error: native lowering: ...` or `internal compiler error: C emission: ...`.
It has no stable language diagnostic code because it identifies a missing
compiler classification or broken backend invariant, not invalid user code.

Suggestions must describe functionality that exists. The compiler recommends
`move` only when the destination accepts an owned closure environment; when a
borrowed non-escaping closure is required, it recommends that shape and names
the capability mismatch. A diagnostic must never suggest syntax or ownership
behavior that the destination cannot execute.

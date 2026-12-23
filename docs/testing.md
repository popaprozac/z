# Testing Z

Z's bootstrap test suite is divided by architectural responsibility. This
keeps failures attributable, allows CI tiers to run in parallel, and prevents
Apple-toolchain integration tests from delaying unrelated language feedback.

Run the complete suite:

```sh
bun run test
```

Bare `bun test` uses the same 60-second default budget through the Bun test
preload configured in `bunfig.toml`. Focused tests may declare tighter budgets,
while the tier runner supplies its explicit 60- or 120-second default through
the environment. This keeps toolchain-heavy tests deterministic under
full-suite contention without changing the tier boundaries. The preload also
sets `Z_CACHE_DIR` to a temporary directory for the run, so drivers the tests
start never read or write the user's machine-wide header cache.

`bun run test` records each file's duration in `.z-cache/test-timings.json`.
With `--parallel=N`, the next run starts the slowest files first, so the
longest file does not begin after the others and run alone at the end.

Run one tier while developing:

| Command | Coverage |
|---|---|
| `bun run test:language` | Core syntax, semantics, ownership, collections, generators, errors, standard modules, documentation links, and editor smoke tests |
| `bun run test:native-interop` | C ABI export, C/C++ imports, `.zd`, callbacks, `unsafe`, and `raw` |
| `bun run test:objc-interop` | Objective-C imports, AppKit, application pressure tests, ARC, and callback, adapter, and string lifetimes |
| `bun run test:objc-subclasses` | Native Objective-C subclasses, optional overrides, selector contracts and execution, header composition, and Objective-C storage in async frames |
| `bun run test:swift-interop` | Generated Objective-C/C++ Swift interfaces, task projection, and current ABI boundaries |
| `bun run test:self-hosting` | Native lexer, parser, resolver, semantic evidence, emission, and fixed point |
| `bun run test:native-execution` | Standalone native driver and its Stage 0 parity runs, and programs built by the native emitter: async yield frames, channels, cleanup, and symbol hygiene |
| `bun run test:async` | Async expressions, tasks, cancellation, executor placement, native threads, and ownership across suspension |

The tier manifest lives in `scripts/test-tiers.ts`. Run `bun run test:tiers`
after adding or moving a top-level `tests/*.test.ts` file. The verifier fails
when a test is missing from the manifest, appears in multiple tiers, or a tier
still names a deleted file. CI runs this coverage check once before starting
the tier matrix.

Top-level `tests/fixtures/self-host-emit-*.zs` files have a separate fail-closed
catalog in `tests/support/self-host-fixtures.ts`. Each fixture is classified as
an executable Stage-0/native differential case, a focused positive or negative
case, or an intentional exclusion with a reason. The tier verifier and every
tier run reject new or stale fixtures until the catalog is updated; this keeps
the expensive differential corpus deliberate rather than making every emitter
probe a full runtime comparison.

`tests/documentation.test.ts` walks the maintained Markdown surface and rejects
broken repository-local links. It intentionally does not validate external URLs
or turn prose implementation claims into tests; executable claims should point
to a checked example or an owning regression test.

The shared utilities in `tests/support/bootstrap.ts` provide repository paths,
editor-token decoding, host-toolchain timeouts, and writable Clang/Swift module
caches. Tests launch native child processes with Bun's orphan cleanup enabled,
so a timeout does not leave Clang or Swift work running behind later tests.

`bun run bootstrap` records what `.z-cache/bootstrap/z` was built from in
`z.inputs`: a digest of `compiler/`, `stdlib/`, the bootstrap scripts, and the
Bun version. Tests that need a native driver built from the current sources
copy that `z` when the record matches the checkout, and build their own
otherwise, so running `bun run bootstrap` first saves those builds without
risking a stale driver.

## CI shape

CI first prepares and caches the content-addressed native frontend. Independent
macOS jobs then run the six tiers in parallel. Clang and Swift module caches are
keyed by the Apple toolchain and by tier. The Swift tier also caches generated
compatibility targets using a key derived from their source and project
configuration.

This separates two different performance concerns:

- fast semantic tests should remain sub-second whenever possible;
- native, Swift, application, and fixed-point tests receive explicit budgets
  because they intentionally execute external toolchains.

The complete `bun run test` suite remains the local pre-commit authority. The
tier split changes orchestration, not coverage: every top-level test file must
belong to exactly one manifest tier.

## Native semantic parity policy

The fixed-point native compiler has two different kinds of evidence:

- positive execution parity: Stage 0 and native C are strict-compiled and run
  with matching arguments, exit status, standard output, and standard error;
- negative semantic parity: source that violates ownership, capabilities,
  sendability, executor affinity, or another settled rule is rejected by both
  frontends for the same reason.

A lowering slice is not complete with only the first kind. Before native
execution expands, its owning tests must include a positive executable case,
the relevant negative rejection cases, and an update to
[`bootstrap-status.md`](bootstrap-status.md). This rule is especially important
for executor placement: successful main-thread handoff does not by itself prove
that an off-main access is rejected.

The current differential corpus has sixteen positive roots. Direct
`tests/fixtures/self-host-emit-*.zs` files also include negative and specialized
protocol/diagnostic fixtures, so raw filename count is not a coverage target.
The fixture catalog classifies each one and fails closed when a new or stale
fixture has no declared role.

## Native Z tests

The first native test-runner slice is implemented. Tests are top-level
declarations and may live beside the code they exercise:

```z
import { expect } from "std/test";

function add(left: i32, right: i32): i32 {
  return left + right;
}

test "add combines two values" {
  const answer = add(20, 22);
  expect(answer).toEqual(42);
}
```

Expectation helpers are ordinary imports rather than additional test-only
syntax:

```z
import { expect, fail } from "std/test";

test "an owned value can be checked without moving it" {
  const status = "ready";
  expect(in status).toEqual("ready");
}
```

`expect(actual).toEqual(expected)` uses the same `==` semantics as ordinary Z
code. It does not introduce deep structural comparison. Both operands are
borrowed for the expectation statement; the explicit `in` spelling is optional
and is equivalent to the inferred immutable borrow. `fail(message)` ends the
current test explicitly. Cleanup-bearing expression results must first be bound
to named storage so their lifetime remains visible. Tests do not acquire an
implicit user-facing `throws` channel; use `fail` for an unconditional failure.

Numeric literals receive the other operand's numeric type on either side of
the expectation: `expect(handle).toEqual(1)` and `expect(1).toEqual(handle)`
both work when `handle` is `u32`. The literal must fit that type. Already-typed
values are not implicitly converted; comparing `u32` and `i32` bindings still
requires an explicit numeric conversion. Failure messages preserve the full
signed or unsigned value, including 64-bit bounds.

A test that uses main-thread code says so with `@thread(main)`:

```z
import { expect } from "std/test";

@thread(main)
function greeting(): String {
  return "hello";
}

@thread(main)
test "the greeting" {
  const text = greeting();
  expect(text).toEqual("hello");
}
```

Its body is then main-thread code, like a `@thread(main)` function,
so it may construct main-thread classes and call main-thread functions and
callables. Without it, such a call is rejected (`Z0711`). The runner calls
every test on the process main thread. `main` is the only thread a test
accepts, and only the native compiler parses it; frozen Stage 0 does
not.

Expectation failures preserve deterministic cleanup, return an internal owned
`String` failure to the runner, and do not prevent later tests from running.
The first tier keeps `expect` and `fail` directly inside test declarations;
reusable assertion-helper functions require a future public test-context
mechanism.

Run a source module and tests in its project-owned import graph with:

```sh
bun run z test path/to/module.test.zs

# After `bun run bootstrap`:
.z-cache/bootstrap/z test path/to/module.test.zs
```

`*.test.zs` is an organizational convention, not a separate source mode.
Inline tests can use private declarations from their own module; dedicated
test modules exercise exported APIs through ordinary imports. Normal `build`,
`run`, and `emit` paths omit test bodies, names, and runner code.

Both Stage 0 and the fixed-point native `z` compile synchronous test bodies
into one native runner. The native command discovers tests in the entry
module's owned import graph, preserves source locations in expectation
failures, continues after failures, and exits nonzero when any test fails.
Filtering, project-wide discovery, reusable assertion helpers, and async tests
are the next testing layers. Their surface is not inferred from Bun's bootstrap
API.

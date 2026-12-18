import {
  assert,
  projectRoot,
  readFileSync,
  resolve,
  test,
} from "./support/bootstrap.ts";

test("the TextMate grammar distinguishes optional chaining from optional fields", () => {
  const grammar = JSON.parse(readFileSync(
    resolve(projectRoot, "editors/vscode/syntaxes/z.tmLanguage.json"),
    "utf8",
  ));
  const optionalChain = grammar.repository.operators.patterns.find(
    (pattern: { name?: string }) => pattern.name === "keyword.operator.optional-chaining.z",
  );
  assert.ok(optionalChain);

  const pattern = new RegExp(optionalChain.match);
  assert.match("session?.displayName", pattern);
  assert.match("session?.refresh()", pattern);
  assert.doesNotMatch("session?: Session", pattern);
});

test("the TextMate grammar marks the `??` fallback operator", () => {
  const grammar = JSON.parse(readFileSync(
    resolve(projectRoot, "editors/vscode/syntaxes/z.tmLanguage.json"),
    "utf8",
  ));
  const fallback = grammar.repository.operators.patterns.find(
    (pattern: { name?: string }) => pattern.name === "keyword.operator.nullish-fallback.z",
  );
  assert.ok(fallback);
  const pattern = new RegExp(fallback.match);
  assert.match("nick ?? \"anon\"", pattern);
  assert.doesNotMatch("session?.displayName", pattern);
  assert.doesNotMatch("ready ? 1 : 2", pattern);
});

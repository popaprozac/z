#!/usr/bin/env bun

import { execFile, type ChildProcess } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { basename, dirname, resolve } from "node:path";
import {
  completions,
  definition,
  diagnostics,
  hover,
  offsetAt,
  semanticTokens,
  semanticTokenModifiers,
  semanticTokenTypes,
  type Position,
} from "./language-service.ts";

type JsonRpcId = number | string;
type JsonRpcMessage = {
  readonly jsonrpc: "2.0";
  readonly id?: JsonRpcId;
  readonly method?: string;
  readonly params?: any;
  readonly error?: unknown;
};

type OpenDocument = {
  readonly uri: string;
  readonly languageId: string;
  version: number;
  text: string;
  // The file text the last finished native check read, and what it reported.
  checked?: { readonly text: string; readonly diagnostics: unknown[] };
};

type NativeCheck = {
  readonly child: ChildProcess;
  // The file text this check read, or undefined once a save elsewhere may have
  // changed a module it imports.
  text: string | undefined;
  readonly version: number;
  // A save changed the file while this check ran: check once more after it.
  rerun: boolean;
  readonly endProgress: () => void;
};

const documents = new Map<string, OpenDocument>();
const diagnosticTimers = new Map<string, ReturnType<typeof setTimeout>>();
// Stage 0 is frozen and rejects code the native compiler accepts, so a found
// native `z` reports diagnostics. Its `check` reads files from disk, so it runs
// on open and save rather than on each edit. A check can take many seconds, so
// a save never restarts one: each document runs at most one and queues one more.
const nativeCompiler = findNativeCompiler();
const nativeChecks = new Map<string, NativeCheck>();
const nativeCheckTimeout = 120_000;
const serverRequests = new Map<JsonRpcId, (response: JsonRpcMessage) => void>();
let nextServerRequestId = 0;
let clientShowsProgress = false;
let input = Buffer.alloc(0);
let shuttingDown = false;
// A client with a native `z lsp` asks for completion and tokens only
// (`initializationOptions.diagnostics: false`): no checks run here.
let reportsDiagnostics = true;

process.stdin.on("data", (chunk: Buffer) => {
  input = Buffer.concat([input, chunk]);
  readMessages();
});
process.stdin.resume();

function readMessages(): void {
  while (true) {
    const headerEnd = input.indexOf("\r\n\r\n");
    if (headerEnd < 0) return;
    const header = input.subarray(0, headerEnd).toString("ascii");
    const length = /(?:^|\r\n)Content-Length:\s*(\d+)/i.exec(header)?.[1];
    if (!length) {
      input = input.subarray(headerEnd + 4);
      continue;
    }
    const bodyLength = Number(length);
    const bodyStart = headerEnd + 4;
    if (input.length < bodyStart + bodyLength) return;
    const body = input.subarray(bodyStart, bodyStart + bodyLength).toString("utf8");
    input = input.subarray(bodyStart + bodyLength);
    void dispatch(JSON.parse(body) as JsonRpcMessage);
  }
}

async function dispatch(message: JsonRpcMessage): Promise<void> {
  try {
    if (!message.method) {
      // A client's response to one of this server's requests.
      if (message.id !== undefined) {
        serverRequests.get(message.id)?.(message);
        serverRequests.delete(message.id);
      }
      return;
    }
    switch (message.method) {
      case "initialize":
        reportsDiagnostics = message.params?.initializationOptions?.diagnostics !== false;
        clientShowsProgress = message.params?.capabilities?.window?.workDoneProgress === true;
        respond(message.id!, {
          capabilities: {
            textDocumentSync: { openClose: true, change: 1, save: { includeText: true } },
            completionProvider: { triggerCharacters: completionTriggerCharacters() },
            hoverProvider: true,
            definitionProvider: true,
            semanticTokensProvider: {
              legend: { tokenTypes: semanticTokenTypes, tokenModifiers: semanticTokenModifiers },
              full: true,
            },
          },
          serverInfo: { name: "z-language-server", version: "0.1.0" },
        });
        return;
      case "initialized":
        return;
      case "shutdown":
        shuttingDown = true;
        for (const uri of [...nativeChecks.keys()]) stopNativeCheck(uri);
        respond(message.id!, null);
        return;
      case "exit":
        for (const uri of [...nativeChecks.keys()]) stopNativeCheck(uri);
        process.exit(shuttingDown ? 0 : 1);
      case "textDocument/didOpen": {
        const document = message.params.textDocument as OpenDocument;
        documents.set(document.uri, { ...document });
        scheduleDiagnostics(document.uri, 0);
        return;
      }
      case "textDocument/didChange": {
        const document = documents.get(message.params.textDocument.uri);
        const change = message.params.contentChanges.at(-1);
        if (document && change) {
          document.text = change.text;
          document.version = message.params.textDocument.version;
          if (!checksNatively(document.uri)) scheduleDiagnostics(document.uri, 150);
        }
        return;
      }
      case "textDocument/didSave": {
        const uri = message.params.textDocument.uri;
        // The saved file may be a module another document imports, so their
        // checks no longer stand.
        for (const other of documents.values()) if (other.uri !== uri) other.checked = undefined;
        for (const [other, check] of nativeChecks) if (other !== uri) check.text = undefined;
        const document = documents.get(uri);
        if (document && typeof message.params.text === "string") document.text = message.params.text;
        if (document) scheduleDiagnostics(document.uri, 0);
        return;
      }
      case "textDocument/didClose":
        clearDiagnosticTimer(message.params.textDocument.uri);
        stopNativeCheck(message.params.textDocument.uri);
        documents.delete(message.params.textDocument.uri);
        notify("textDocument/publishDiagnostics", { uri: message.params.textDocument.uri, diagnostics: [] });
        return;
      case "textDocument/completion": {
        const document = documents.get(message.params.textDocument.uri);
        const items = document
          ? completions(document.text, fileName(document.uri), offsetAt(document.text, message.params.position as Position))
          : [];
        respond(message.id!, { isIncomplete: true, items });
        return;
      }
      case "textDocument/hover": {
        const document = documents.get(message.params.textDocument.uri);
        const result = document
          ? hover(document.text, fileName(document.uri), offsetAt(document.text, message.params.position as Position))
          : null;
        respond(message.id!, result);
        return;
      }
      case "textDocument/definition": {
        const document = documents.get(message.params.textDocument.uri);
        const result = document
          ? definition(document.text, document.uri, offsetAt(document.text, message.params.position as Position))
          : null;
        respond(message.id!, result);
        return;
      }
      case "textDocument/semanticTokens/full": {
        const document = documents.get(message.params.textDocument.uri);
        respond(message.id!, document ? semanticTokens(document.text, fileName(document.uri)) : { data: [] });
        return;
      }
      default:
        if (message.id !== undefined) respond(message.id, null);
    }
  } catch (error) {
    if (message.id !== undefined) {
      respondError(message.id, -32603, error instanceof Error ? error.message : String(error));
    } else {
      notify("window/logMessage", { type: 1, message: error instanceof Error ? error.message : String(error) });
    }
  }
}

function publishDiagnostics(uri: string): void {
  const document = documents.get(uri);
  if (!document || !reportsDiagnostics) return;
  if (checksNatively(uri)) {
    checkNatively(uri);
    return;
  }
  notify("textDocument/publishDiagnostics", {
    uri,
    version: document.version,
    diagnostics: diagnostics(document.text, fileName(uri)),
  });
}

function scheduleDiagnostics(uri: string, delay: number): void {
  clearDiagnosticTimer(uri);
  diagnosticTimers.set(uri, setTimeout(() => {
    diagnosticTimers.delete(uri);
    publishDiagnostics(uri);
  }, delay));
}

function clearDiagnosticTimer(uri: string): void {
  const timer = diagnosticTimers.get(uri);
  if (timer) clearTimeout(timer);
  diagnosticTimers.delete(uri);
}

// `Z_COMPILER_PATH` (the extension's `z.compilerPath`), then `z` on PATH, then
// this checkout's bootstrapped compiler. None found keeps Stage 0 diagnostics.
function findNativeCompiler(): string | undefined {
  if (process.env.Z_COMPILER_PATH) return process.env.Z_COMPILER_PATH;
  const onPath = Bun.which("z");
  if (onPath) return onPath;
  const bootstrap = resolve(import.meta.dir, "../../.z-cache/bootstrap/z");
  return existsSync(bootstrap) ? bootstrap : undefined;
}

// `z check` takes Z sources on disk; declaration contracts and untitled buffers
// stay on Stage 0.
function checksNatively(uri: string): boolean {
  return nativeCompiler !== undefined && uri.startsWith("file://") && uri.endsWith(".zs");
}

function checkNatively(uri: string): void {
  const document = documents.get(uri);
  if (!document) return;
  const file = fileName(uri);
  const text = fileText(file);
  const running = nativeChecks.get(uri);
  if (running) {
    running.rerun ||= text === undefined || text !== running.text;
    return;
  }
  if (text !== undefined && document.checked?.text === text) {
    notify("textDocument/publishDiagnostics", { uri, version: document.version, diagnostics: document.checked.diagnostics });
    return;
  }
  const check: NativeCheck = {
    text,
    version: document.version,
    rerun: false,
    endProgress: showProgress(`Checking ${basename(file)}`),
    child: execFile(
      nativeCompiler!,
      ["check", file],
      { cwd: dirname(file), timeout: nativeCheckTimeout, maxBuffer: 16 * 1024 * 1024 },
      (error, _stdout, stderr) => {
        // A close or shutdown stopped this check.
        if (nativeChecks.get(uri) !== check) return;
        nativeChecks.delete(uri);
        check.endProgress();
        const current = documents.get(uri);
        if (!current) return;
        const reported = error ? nativeDiagnostics(file, stderr, error) : [];
        if (check.text !== undefined) current.checked = { text: check.text, diagnostics: reported };
        // Published even when the file changed during the check, under the
        // version it checked: the queued check corrects them, and holding them
        // back would show nothing at all while saves keep arriving.
        notify("textDocument/publishDiagnostics", { uri, version: check.version, diagnostics: reported });
        if (check.rerun) checkNatively(uri);
      },
    ),
  };
  nativeChecks.set(uri, check);
}

function stopNativeCheck(uri: string): void {
  const check = nativeChecks.get(uri);
  nativeChecks.delete(uri);
  check?.endProgress();
  check?.child.kill();
}

function fileText(file: string): string | undefined {
  try {
    return readFileSync(file, "utf8");
  } catch {
    return undefined;
  }
}

// Shows work in the client's status bar when it supports server-created
// progress. Returns the call that ends it.
function showProgress(title: string): () => void {
  if (!clientShowsProgress) return () => {};
  const token = `z-progress-${++nextServerRequestId}`;
  let state: "creating" | "shown" | "ended" = "creating";
  void request("window/workDoneProgress/create", { token }).then((response) => {
    if (state !== "creating" || response.error) {
      state = "ended";
      return;
    }
    state = "shown";
    notify("$/progress", { token, value: { kind: "begin", title } });
  });
  return () => {
    if (state === "shown") notify("$/progress", { token, value: { kind: "end" } });
    state = "ended";
  };
}

// `z check` stops at its first error, printed as `path:line:column: error[code]:
// message`, then the source line and a run of carets under the span. Errors
// without a location (manifest, toolchain) land on the first character.
function nativeDiagnostics(file: string, stderr: string, error: Error & { killed?: boolean }): unknown[] {
  const lines = stderr.trimEnd().split("\n");
  const index = lines.findIndex((line) => nativeLocation.test(line));
  if (index < 0) {
    // Only the timeout kills a check whose result is still wanted.
    const message = error.killed
      ? `z check did not finish within ${nativeCheckTimeout / 1000} seconds`
      : stderr.trim() || `z check failed: ${error.message}`;
    return [{ range: firstCharacter, severity: 1, source: "z", message }];
  }
  const [, path, line, column, code, message] = nativeLocation.exec(lines[index]!)!;
  // Like Stage 0, an error in an imported module shows on the checked file.
  if (resolve(dirname(file), path!) !== resolve(file)) {
    return [{ range: firstCharacter, severity: 1, source: "z", code, message: `${path}: ${message}` }];
  }
  const length = /^\s*\|\s*(\^+)/.exec(lines[index + 2] ?? "")?.[1]!.length ?? 1;
  const start = { line: Number(line) - 1, character: Number(column) - 1 };
  return [{
    range: { start, end: { line: start.line, character: start.character + length } },
    severity: 1,
    source: "z",
    code,
    message,
  }];
}

const nativeLocation = /^(.+?):(\d+):(\d+): (?:error(?:\[(\w+)\])?: )?(.*)$/;
const firstCharacter = { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } };

function request(method: string, params: unknown): Promise<JsonRpcMessage> {
  const id = ++nextServerRequestId;
  write({ jsonrpc: "2.0", id, method, params });
  return new Promise((done) => serverRequests.set(id, done));
}

function respond(id: JsonRpcId, result: unknown): void {
  write({ jsonrpc: "2.0", id, result });
}

function respondError(id: JsonRpcId, code: number, message: string): void {
  write({ jsonrpc: "2.0", id, error: { code, message } });
}

function notify(method: string, params: unknown): void {
  write({ jsonrpc: "2.0", method, params });
}

function write(message: unknown): void {
  const body = JSON.stringify(message);
  process.stdout.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
}

function fileName(uri: string): string {
  return uri.startsWith("file://") ? fileURLToPath(uri) : uri;
}

function completionTriggerCharacters(): string[] {
  return [".", ",", "{", "_", ..."abcdefghijklmnopqrstuvwxyz", ..."ABCDEFGHIJKLMNOPQRSTUVWXYZ", "@"];
}

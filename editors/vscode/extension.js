const vscode = require("vscode");
const { spawn } = require("node:child_process");
const { existsSync, realpathSync } = require("node:fs");
const os = require("node:os");
const path = require("node:path");

// Stage 0's server (bun compiler/src/lsp.ts) completes; the native `z lsp`
// hovers, goes to definitions, reports diagnostics, and colors, when it offers
// semantic tokens. Without a native server, Stage 0 does all of it.
let client = null;
let nativeClient = null;
let nativeTokens = false;
let restartTimer = null;
let semanticTokensRegistration = null;
let semanticLegendKey = null;

async function activate(context) {
  const extensionPath = realpathSync(context.extensionPath);
  const projectRoot = path.resolve(extensionPath, "../..");
  const serverPath = path.join(projectRoot, "compiler/src/lsp.ts");
  const configuredBun = vscode.workspace.getConfiguration("z").get("bunPath", "bun");
  const userBun = path.join(os.homedir(), ".bun/bin/bun");
  const bunPath = configuredBun === "bun" && existsSync(userBun) ? userBun : configuredBun;
  const compilerPath = vscode.workspace.getConfiguration("z").get("compilerPath", "");
  const output = vscode.window.createOutputChannel("Z Language Server");
  const diagnostics = vscode.languages.createDiagnosticCollection("z");
  // A finished native check can change what a name is, so colors are asked again.
  const tokensChanged = new vscode.EventEmitter();
  context.subscriptions.push(output, diagnostics, tokensChanged);

  function publishDiagnostics(params) {
    const uri = vscode.Uri.parse(params.uri);
    const values = params.diagnostics.map((item) => {
      const diagnostic = new vscode.Diagnostic(toRange(item.range), item.message, vscode.DiagnosticSeverity.Error);
      diagnostic.source = item.source || "z";
      if (item.code) diagnostic.code = item.code;
      if (item.relatedInformation) {
        diagnostic.relatedInformation = item.relatedInformation.map((related) => new vscode.DiagnosticRelatedInformation(
          new vscode.Location(vscode.Uri.parse(related.location.uri), toRange(related.location.range)),
          related.message,
        ));
      }
      return diagnostic;
    });
    diagnostics.set(uri, values);
  }

  async function startLanguageServer() {
    const nextClient = new RpcClient(spawn(process.env.Z_BUN_PATH || bunPath, [serverPath], {
      cwd: projectRoot,
      env: compilerPath ? { ...process.env, Z_COMPILER_PATH: compilerPath } : process.env,
      stdio: ["pipe", "pipe", "pipe"],
    }), output, "Z language server");
    nextClient.onNotification("textDocument/publishDiagnostics", (params) => {
      if (client === nextClient && !nativeClient) publishDiagnostics(params);
    });
    nextClient.onNotification("window/logMessage", (params) => output.appendLine(params.message));
    nextClient.onRequest("window/workDoneProgress/create", () => null);
    nextClient.onNotification("$/progress", (params) => nextClient.showProgress(params));

    try {
      const initializeResult = await nextClient.request("initialize", {
        processId: process.pid,
        rootUri: vscode.workspace.workspaceFolders?.[0]?.uri.toString() || null,
        capabilities: { window: { workDoneProgress: true } },
        // `z lsp` reports diagnostics; Stage 0 then runs no checks of its own.
        initializationOptions: { diagnostics: !nativeClient },
      });
      const legend = initializeResult?.capabilities?.semanticTokensProvider?.legend;
      if (legend) registerSemanticTokensProvider(legend);
    } catch (error) {
      nextClient.dispose();
      throw error;
    }
    const previousClient = client;
    client = nextClient;
    nextClient.notify("initialized", {});
    for (const document of vscode.workspace.textDocuments) {
      if (document.languageId === "z") didOpen(document, nextClient);
    }
    previousClient?.dispose();
  }

  // `z.compilerPath`, else `z` on PATH, else this checkout's bootstrapped z.
  function nativeCompiler() {
    if (compilerPath) return compilerPath;
    for (const directory of (process.env.PATH || "").split(path.delimiter)) {
      const candidate = path.join(directory, process.platform === "win32" ? "z.exe" : "z");
      if (directory && existsSync(candidate)) return candidate;
    }
    const bootstrap = path.join(projectRoot, ".z-cache/bootstrap/z");
    return existsSync(bootstrap) ? bootstrap : null;
  }

  // Starts `z lsp`, or reports in one message why Stage 0 keeps every feature.
  async function startNativeLanguageServer() {
    const executable = nativeCompiler();
    if (!executable) {
      reportNativeFallback("no z executable was found (set z.compilerPath or put z on PATH)");
      return;
    }
    const child = spawn(executable, ["lsp"], {
      cwd: vscode.workspace.workspaceFolders?.[0]?.uri.fsPath || projectRoot,
      stdio: ["pipe", "pipe", "pipe"],
    });
    const nextClient = new RpcClient(child, output, "z lsp");
    nextClient.onNotification("textDocument/publishDiagnostics", (params) => {
      if (nativeClient !== nextClient) return;
      publishDiagnostics(params);
      if (nativeTokens) tokensChanged.fire();
    });
    let initializeResult;
    try {
      initializeResult = await Promise.race([
        nextClient.request("initialize", {
          processId: process.pid,
          rootUri: vscode.workspace.workspaceFolders?.[0]?.uri.toString() || null,
          capabilities: {},
        }),
        nextClient.exited.then((code) => { throw new Error(`it exited with code ${code}`); }),
        new Promise((_, reject) => setTimeout(() => reject(new Error("it did not answer initialize within 10 seconds")), 10_000)),
      ]);
    } catch (error) {
      nextClient.dispose();
      reportNativeFallback(`\`${executable} lsp\` did not start: ${error instanceof Error ? error.message : String(error)}`);
      return;
    }
    nativeClient = nextClient;
    const legend = initializeResult?.capabilities?.semanticTokensProvider?.legend;
    nativeTokens = Boolean(legend);
    if (legend) registerSemanticTokensProvider(legend);
    nextClient.notify("initialized", {});
    for (const document of vscode.workspace.textDocuments) {
      if (document.languageId === "z") didOpen(document, nextClient);
    }
    void nextClient.exited.then((code) => {
      if (nativeClient !== nextClient) return;
      nativeClient = null;
      nativeTokens = false;
      tokensChanged.fire();
      // Rejects requests still waiting on it.
      nextClient.dispose();
      diagnostics.clear();
      reportNativeFallback(`\`${executable} lsp\` exited with code ${code}`);
      // Stage 0 takes diagnostics back.
      void startLanguageServer().catch((error) => output.appendLine(`Failed to restart the Z language server: ${error.message}`));
    });
  }

  function reportNativeFallback(reason) {
    const message = `Z: ${reason}. Hover, definitions, diagnostics, and colors use the Stage 0 language server, which rejects some current Z syntax.`;
    output.appendLine(message);
    void vscode.window.showWarningMessage(message);
  }

  async function restartLanguageServer() {
    output.appendLine("Compiler sources changed; restarting the Z language server.");
    try {
      await startLanguageServer();
    } catch (error) {
      output.appendLine(`Failed to restart the Z language server: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

  await startNativeLanguageServer();
  await startLanguageServer();
  context.subscriptions.push({
    dispose: () => {
      if (restartTimer) clearTimeout(restartTimer);
      restartTimer = null;
      semanticTokensRegistration?.dispose();
      semanticTokensRegistration = null;
      semanticLegendKey = null;
      client?.dispose();
      client = null;
      nativeClient?.dispose();
      nativeClient = null;
    },
  });

  // Development installs are symlinked to the repository. Keep their long-lived
  // Bun process in sync as compiler syntax and language-service code evolves.
  if (existsSync(path.join(projectRoot, ".git"))) {
    const watcher = vscode.workspace.createFileSystemWatcher(
      new vscode.RelativePattern(path.join(projectRoot, "compiler/src"), "**/*.ts"),
    );
    const scheduleRestart = () => {
      if (restartTimer) clearTimeout(restartTimer);
      restartTimer = setTimeout(() => {
        restartTimer = null;
        void restartLanguageServer();
      }, 200);
    };
    watcher.onDidChange(scheduleRestart);
    watcher.onDidCreate(scheduleRestart);
    watcher.onDidDelete(scheduleRestart);
    context.subscriptions.push(watcher);
  }

  context.subscriptions.push(
    vscode.workspace.onDidOpenTextDocument((document) => {
      if (document.languageId !== "z") return;
      didOpen(document);
      if (nativeClient) didOpen(document, nativeClient);
    }),
    vscode.workspace.onDidChangeTextDocument((event) => {
      if (event.document.languageId !== "z") return;
      for (const target of [client, nativeClient]) {
        target?.notify("textDocument/didChange", {
          textDocument: { uri: event.document.uri.toString(), version: event.document.version },
          contentChanges: [{ text: event.document.getText() }],
        });
      }
    }),
    vscode.workspace.onDidSaveTextDocument((document) => {
      if (document.languageId !== "z") return;
      for (const target of [client, nativeClient]) {
        target?.notify("textDocument/didSave", {
          textDocument: { uri: document.uri.toString() },
          text: document.getText(),
        });
      }
    }),
    vscode.workspace.onDidCloseTextDocument((document) => {
      if (document.languageId !== "z") return;
      for (const target of [client, nativeClient]) {
        target?.notify("textDocument/didClose", { textDocument: { uri: document.uri.toString() } });
      }
      diagnostics.delete(document.uri);
    }),
  );

  const completionTriggers = [".", ",", "_", ..."abcdefghijklmnopqrstuvwxyz", ..."ABCDEFGHIJKLMNOPQRSTUVWXYZ", "@"];
  context.subscriptions.push(vscode.languages.registerCompletionItemProvider("z", {
    async provideCompletionItems(document, position) {
      const result = await client.request("textDocument/completion", textDocumentPosition(document, position));
      const items = (result?.items || []).map((item) => {
        const completion = new vscode.CompletionItem(item.label, completionKind(item.kind));
        completion.detail = item.detail;
        completion.sortText = item.sortText;
        completion.insertText = item.insertTextFormat === 2
          ? new vscode.SnippetString(item.insertText || item.label)
          : item.insertText || item.label;
        return completion;
      });
      return new vscode.CompletionList(items, Boolean(result?.isIncomplete));
    },
  }, ...completionTriggers));

  context.subscriptions.push(vscode.languages.registerHoverProvider("z", {
    async provideHover(document, position) {
      const result = await (nativeClient || client).request("textDocument/hover", textDocumentPosition(document, position));
      if (!result) return null;
      const contents = new vscode.MarkdownString(result.contents.value);
      return new vscode.Hover(contents, result.range ? toRange(result.range) : undefined);
    },
  }));

  context.subscriptions.push(vscode.languages.registerDefinitionProvider("z", {
    async provideDefinition(document, position) {
      const result = await (nativeClient || client).request("textDocument/definition", textDocumentPosition(document, position));
      return result ? new vscode.Location(vscode.Uri.parse(result.uri), toRange(result.range)) : null;
    },
  }));

  function didOpen(document, targetClient = client) {
    targetClient?.notify("textDocument/didOpen", {
      textDocument: {
        uri: document.uri.toString(),
        languageId: "z",
        version: document.version,
        text: document.getText(),
      },
    });
  }

  function registerSemanticTokensProvider(legend) {
    const key = JSON.stringify(legend);
    if (semanticTokensRegistration && semanticLegendKey === key) return;
    semanticTokensRegistration?.dispose();
    semanticLegendKey = key;
    semanticTokensRegistration = vscode.languages.registerDocumentSemanticTokensProvider("z", {
      onDidChangeSemanticTokens: tokensChanged.event,
      async provideDocumentSemanticTokens(document) {
        // Stage 0 is asked only while no `z lsp` colors.
        const target = nativeClient && nativeTokens ? nativeClient : client;
        const result = await target.request("textDocument/semanticTokens/full", {
          textDocument: { uri: document.uri.toString() },
        });
        return new vscode.SemanticTokens(new Uint32Array(result?.data || []));
      },
    }, new vscode.SemanticTokensLegend(legend.tokenTypes, legend.tokenModifiers));
  }
}

async function deactivate() {
  const running = [client, nativeClient].filter(Boolean);
  client = null;
  nativeClient = null;
  await Promise.all(running.map(async (target) => {
    try {
      await target.request("shutdown", null);
      target.notify("exit", null);
    } finally {
      target.dispose();
    }
  }));
}

class RpcClient {
  constructor(process, output, name) {
    this.process = process;
    this.output = output;
    this.buffer = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
    this.notifications = new Map();
    this.requests = new Map();
    this.progress = new Map();
    process.stdout.on("data", (chunk) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      this.readMessages();
    });
    process.stderr.on("data", (chunk) => output.append(chunk.toString()));
    // A server that could not start or has exited reports that through `exited`.
    process.stdin.on("error", () => {});
    // Settles when the process ends, or with -1 when it cannot start.
    this.exited = new Promise((resolve) => {
      process.on("error", (error) => {
        output.appendLine(`${name} failed: ${error.message}`);
        resolve(-1);
      });
      process.on("exit", (code) => {
        if (code && code !== 0) output.appendLine(`${name} exited with code ${code}`);
        resolve(code);
      });
    });
  }

  request(method, params) {
    const id = this.nextId++;
    this.write({ jsonrpc: "2.0", id, method, params });
    return new Promise((resolve, reject) => this.pending.set(id, { resolve, reject }));
  }

  notify(method, params) {
    this.write({ jsonrpc: "2.0", method, params });
  }

  onNotification(method, callback) {
    this.notifications.set(method, callback);
  }

  onRequest(method, callback) {
    this.requests.set(method, callback);
  }

  // Server-created work done progress shows in the status bar until it ends.
  showProgress({ token, value }) {
    if (value.kind === "begin") {
      let end;
      const ended = new Promise((resolve) => { end = resolve; });
      this.progress.set(token, end);
      void vscode.window.withProgress({ location: vscode.ProgressLocation.Window, title: value.title }, () => ended);
    } else if (value.kind === "end") {
      this.progress.get(token)?.();
      this.progress.delete(token);
    }
  }

  readMessages() {
    while (true) {
      const headerEnd = this.buffer.indexOf("\r\n\r\n");
      if (headerEnd < 0) return;
      const header = this.buffer.subarray(0, headerEnd).toString("ascii");
      const length = /(?:^|\r\n)Content-Length:\s*(\d+)/i.exec(header)?.[1];
      if (!length) {
        this.buffer = this.buffer.subarray(headerEnd + 4);
        continue;
      }
      const bodyLength = Number(length);
      const bodyStart = headerEnd + 4;
      if (this.buffer.length < bodyStart + bodyLength) return;
      const message = JSON.parse(this.buffer.subarray(bodyStart, bodyStart + bodyLength).toString("utf8"));
      this.buffer = this.buffer.subarray(bodyStart + bodyLength);
      if (message.id !== undefined && message.method) {
        const handler = this.requests.get(message.method);
        this.write(handler
          ? { jsonrpc: "2.0", id: message.id, result: handler(message.params) }
          : { jsonrpc: "2.0", id: message.id, error: { code: -32601, message: `Unhandled request ${message.method}` } });
      } else if (message.id !== undefined) {
        const pending = this.pending.get(message.id);
        this.pending.delete(message.id);
        if (message.error) pending?.reject(new Error(message.error.message));
        else pending?.resolve(message.result);
      } else if (message.method) {
        this.notifications.get(message.method)?.(message.params);
      }
    }
  }

  write(message) {
    const body = JSON.stringify(message);
    this.process.stdin.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
  }

  dispose() {
    if (!this.process.killed) this.process.kill();
    for (const pending of this.pending.values()) pending.reject(new Error("Z language server stopped"));
    this.pending.clear();
    for (const end of this.progress.values()) end();
    this.progress.clear();
  }
}

function textDocumentPosition(document, position) {
  return {
    textDocument: { uri: document.uri.toString() },
    position: { line: position.line, character: position.character },
  };
}

function toRange(range) {
  return new vscode.Range(range.start.line, range.start.character, range.end.line, range.end.character);
}

function completionKind(kind) {
  const values = {
    2: vscode.CompletionItemKind.Method,
    3: vscode.CompletionItemKind.Function,
    5: vscode.CompletionItemKind.Field,
    6: vscode.CompletionItemKind.Variable,
    7: vscode.CompletionItemKind.Class,
    8: vscode.CompletionItemKind.Interface,
    9: vscode.CompletionItemKind.Module,
    10: vscode.CompletionItemKind.Property,
    13: vscode.CompletionItemKind.Enum,
    14: vscode.CompletionItemKind.Keyword,
    20: vscode.CompletionItemKind.EnumMember,
    21: vscode.CompletionItemKind.Constant,
    22: vscode.CompletionItemKind.Struct,
  };
  return values[kind] || vscode.CompletionItemKind.Text;
}

module.exports = { activate, deactivate };

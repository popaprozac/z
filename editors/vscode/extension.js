const vscode = require("vscode");
const { spawn } = require("node:child_process");
const { existsSync, realpathSync } = require("node:fs");
const os = require("node:os");
const path = require("node:path");

let client = null;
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
  context.subscriptions.push(output, diagnostics);

  async function startLanguageServer() {
    const nextClient = new RpcClient(spawn(process.env.Z_BUN_PATH || bunPath, [serverPath], {
      cwd: projectRoot,
      env: compilerPath ? { ...process.env, Z_COMPILER_PATH: compilerPath } : process.env,
      stdio: ["pipe", "pipe", "pipe"],
    }), output);
    nextClient.onNotification("textDocument/publishDiagnostics", (params) => {
      if (client !== nextClient) return;
      const uri = vscode.Uri.parse(params.uri);
      const values = params.diagnostics.map((item) => {
        const diagnostic = new vscode.Diagnostic(toRange(item.range), item.message, vscode.DiagnosticSeverity.Error);
        diagnostic.source = item.source || "z";
        return diagnostic;
      });
      diagnostics.set(uri, values);
    });
    nextClient.onNotification("window/logMessage", (params) => output.appendLine(params.message));
    nextClient.onRequest("window/workDoneProgress/create", () => null);
    nextClient.onNotification("$/progress", (params) => nextClient.showProgress(params));

    try {
      const initializeResult = await nextClient.request("initialize", {
        processId: process.pid,
        rootUri: vscode.workspace.workspaceFolders?.[0]?.uri.toString() || null,
        capabilities: { window: { workDoneProgress: true } },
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

  async function restartLanguageServer() {
    output.appendLine("Compiler sources changed; restarting the Z language server.");
    try {
      await startLanguageServer();
    } catch (error) {
      output.appendLine(`Failed to restart the Z language server: ${error instanceof Error ? error.message : String(error)}`);
    }
  }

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
      if (document.languageId === "z") didOpen(document);
    }),
    vscode.workspace.onDidChangeTextDocument((event) => {
      if (event.document.languageId !== "z") return;
      client?.notify("textDocument/didChange", {
        textDocument: { uri: event.document.uri.toString(), version: event.document.version },
        contentChanges: [{ text: event.document.getText() }],
      });
    }),
    vscode.workspace.onDidSaveTextDocument((document) => {
      if (document.languageId !== "z") return;
      client?.notify("textDocument/didSave", {
        textDocument: { uri: document.uri.toString() },
        text: document.getText(),
      });
    }),
    vscode.workspace.onDidCloseTextDocument((document) => {
      if (document.languageId !== "z") return;
      client?.notify("textDocument/didClose", { textDocument: { uri: document.uri.toString() } });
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
      const result = await client.request("textDocument/hover", textDocumentPosition(document, position));
      if (!result) return null;
      const contents = new vscode.MarkdownString(result.contents.value);
      return new vscode.Hover(contents, result.range ? toRange(result.range) : undefined);
    },
  }));

  context.subscriptions.push(vscode.languages.registerDefinitionProvider("z", {
    async provideDefinition(document, position) {
      const result = await client.request("textDocument/definition", textDocumentPosition(document, position));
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
      async provideDocumentSemanticTokens(document) {
        const result = await client.request("textDocument/semanticTokens/full", {
          textDocument: { uri: document.uri.toString() },
        });
        return new vscode.SemanticTokens(new Uint32Array(result?.data || []));
      },
    }, new vscode.SemanticTokensLegend(legend.tokenTypes, legend.tokenModifiers));
  }
}

async function deactivate() {
  if (!client) return;
  try {
    await client.request("shutdown", null);
    client.notify("exit", null);
  } finally {
    client.dispose();
    client = null;
  }
}

class RpcClient {
  constructor(process, output) {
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
    process.on("error", (error) => vscode.window.showErrorMessage(`Z language server failed: ${error.message}`));
    process.on("exit", (code) => {
      if (code && code !== 0) output.appendLine(`Z language server exited with code ${code}`);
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

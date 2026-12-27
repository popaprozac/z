const vscode = require("vscode");
const { spawn } = require("node:child_process");
const { existsSync, realpathSync, unwatchFile, watchFile } = require("node:fs");
const path = require("node:path");

// `z lsp` answers everything here but the grammar and the z.json schema.
let client = null;

async function activate(context) {
  const projectRoot = path.resolve(realpathSync(context.extensionPath), "../..");
  const compilerPath = vscode.workspace.getConfiguration("z").get("compilerPath", "");
  const output = vscode.window.createOutputChannel("Z Language Server");
  const diagnostics = vscode.languages.createDiagnosticCollection("z");
  // A finished check can change what a name is, so colors are asked again.
  const tokensChanged = new vscode.EventEmitter();
  let semanticTokensRegistration = null;
  let semanticLegendKey = null;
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

  // `z.compilerPath`, else `z` on PATH, else this checkout's bootstrapped z.
  function findCompiler() {
    if (compilerPath) return compilerPath;
    for (const directory of (process.env.PATH || "").split(path.delimiter)) {
      const candidate = path.join(directory, process.platform === "win32" ? "z.exe" : "z");
      if (directory && existsSync(candidate)) return candidate;
    }
    const bootstrap = path.join(projectRoot, ".z-cache/bootstrap/z");
    return existsSync(bootstrap) ? bootstrap : null;
  }

  function report(reason) {
    const message = `Z: ${reason}.`;
    output.appendLine(message);
    void vscode.window.showErrorMessage(message);
  }

  const executable = findCompiler();
  // When `z lsp` last ended by itself.
  let exits = [];

  async function startLanguageServer() {
    const child = spawn(executable, ["lsp"], {
      cwd: vscode.workspace.workspaceFolders?.[0]?.uri.fsPath || projectRoot,
      stdio: ["pipe", "pipe", "pipe"],
    });
    const nextClient = new RpcClient(child, output);
    nextClient.onNotification("textDocument/publishDiagnostics", (params) => {
      if (client !== nextClient) return;
      publishDiagnostics(params);
      tokensChanged.fire();
    });
    let initializeResult;
    try {
      initializeResult = await Promise.race([
        nextClient.request("initialize", {
          processId: process.pid,
          rootUri: vscode.workspace.workspaceFolders?.[0]?.uri.toString() || null,
          capabilities: {},
        }),
        nextClient.exited.then((reason) => { throw new Error(reason); }),
        new Promise((_, reject) => setTimeout(() => reject(new Error("no answer within 10 seconds")), 10_000)),
      ]);
    } catch (error) {
      nextClient.dispose();
      report(`\`${executable} lsp\` did not start (${error.message})`);
      return;
    }
    const previousClient = client;
    client = nextClient;
    previousClient?.dispose();
    diagnostics.clear();
    const legend = initializeResult?.capabilities?.semanticTokensProvider?.legend;
    if (legend) registerSemanticTokensProvider(legend);
    nextClient.notify("initialized", {});
    for (const document of vscode.workspace.textDocuments) {
      if (document.languageId === "z") didOpen(document);
    }
    void nextClient.exited.then((reason) => {
      if (client !== nextClient) return;
      client = null;
      // Rejects requests still waiting on it.
      nextClient.dispose();
      diagnostics.clear();
      const now = Date.now();
      exits = [...exits.filter((at) => now - at < 180_000), now];
      output.appendLine(`\`z lsp\` ended with ${reason}.`);
      if (exits.length < 5) void start();
      else report(`\`${executable} lsp\` ended ${exits.length} times in 3 minutes, last with ${reason}. Reload the window to start it again`);
    });
  }

  // One start at a time, so that the last one asked for is the one kept.
  let starting = Promise.resolve();
  function start() {
    starting = starting.then(startLanguageServer);
    return starting;
  }

  if (executable) {
    await start();
    // A rebuilt or updated z answers at once, without a window reload.
    const onCompilerChange = (current) => {
      if (current.mtimeMs === 0) return;
      output.appendLine(`${executable} changed; restarting \`z lsp\`.`);
      exits = [];
      void start();
    };
    watchFile(executable, { interval: 1_000 }, onCompilerChange);
    context.subscriptions.push({ dispose: () => unwatchFile(executable, onCompilerChange) });
  } else {
    report("no z executable was found, so only syntax colors work. Set z.compilerPath or put z on PATH, then reload the window");
  }
  context.subscriptions.push({
    dispose: () => {
      semanticTokensRegistration?.dispose();
      client?.dispose();
      client = null;
    },
  });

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

  context.subscriptions.push(vscode.languages.registerCompletionItemProvider("z", {
    async provideCompletionItems(document, position) {
      const result = await client?.request("textDocument/completion", textDocumentPosition(document, position));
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
  }, ".", "@", ",", "{"));

  context.subscriptions.push(vscode.languages.registerHoverProvider("z", {
    async provideHover(document, position) {
      const result = await client?.request("textDocument/hover", textDocumentPosition(document, position));
      if (!result) return null;
      const contents = new vscode.MarkdownString(result.contents.value);
      return new vscode.Hover(contents, result.range ? toRange(result.range) : undefined);
    },
  }));

  context.subscriptions.push(vscode.languages.registerDefinitionProvider("z", {
    async provideDefinition(document, position) {
      const result = await client?.request("textDocument/definition", textDocumentPosition(document, position));
      return result ? new vscode.Location(vscode.Uri.parse(result.uri), toRange(result.range)) : null;
    },
  }));

  function didOpen(document) {
    client?.notify("textDocument/didOpen", {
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
    if (semanticLegendKey === key) return;
    semanticTokensRegistration?.dispose();
    semanticLegendKey = key;
    semanticTokensRegistration = vscode.languages.registerDocumentSemanticTokensProvider("z", {
      onDidChangeSemanticTokens: tokensChanged.event,
      async provideDocumentSemanticTokens(document) {
        const result = await client?.request("textDocument/semanticTokens/full", {
          textDocument: { uri: document.uri.toString() },
        });
        return new vscode.SemanticTokens(new Uint32Array(result?.data || []));
      },
    }, new vscode.SemanticTokensLegend(legend.tokenTypes, legend.tokenModifiers));
  }
}

async function deactivate() {
  const running = client;
  client = null;
  try {
    await running?.request("shutdown", null);
    running?.notify("exit", null);
  } finally {
    running?.dispose();
  }
}

class RpcClient {
  constructor(process, output) {
    this.process = process;
    this.buffer = Buffer.alloc(0);
    this.nextId = 1;
    this.pending = new Map();
    this.notifications = new Map();
    process.stdout.on("data", (chunk) => {
      this.buffer = Buffer.concat([this.buffer, chunk]);
      this.readMessages();
    });
    process.stderr.on("data", (chunk) => output.append(chunk.toString()));
    // A server that could not start or has exited reports that through `exited`.
    process.stdin.on("error", () => {});
    // Settles with the reason when the process ends or cannot start.
    this.exited = new Promise((resolve) => {
      process.on("error", (error) => resolve(error.message));
      process.on("exit", (code, signal) => resolve(signal || `code ${code}`));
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
        this.write({ jsonrpc: "2.0", id: message.id, error: { code: -32601, message: `Unhandled request ${message.method}` } });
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

import * as path from 'path';
import * as fs from 'fs';
import * as cp from 'child_process';
import { workspace, ExtensionContext, window, commands, OutputChannel } from 'vscode';
import {
  LanguageClient,
  LanguageClientOptions,
  ServerOptions,
  TransportKind
} from 'vscode-languageclient/node';

let client: LanguageClient | undefined;
let outputChannel: OutputChannel;

export function activate(context: ExtensionContext) {
  outputChannel = window.createOutputChannel('OntoLogic');
  context.subscriptions.push(outputChannel);

  startLanguageClient(context);

  // Command: Restart Language Server
  context.subscriptions.push(
    commands.registerCommand('ontologic.restartServer', async () => {
      outputChannel.appendLine('[Extension] Restarting OntoLogic Language Server...');
      if (client) {
        await client.stop();
        client = undefined;
      }
      startLanguageClient(context);
      window.showInformationMessage('OntoLogic Language Server restarted.');
    })
  );

  // Command: Check SMT Consistency
  context.subscriptions.push(
    commands.registerCommand('ontologic.checkConsistency', async () => {
      const editor = window.activeTextEditor;
      if (!editor || editor.document.languageId !== 'ontologic') {
        window.showWarningMessage('Please open an OntoLogic (.logic) file first.');
        return;
      }

      await editor.document.save();
      const filePath = editor.document.uri.fsPath;
      const config = workspace.getConfiguration('ontologic');
      const prover = config.get<string>('solver.prover', 'auto');

      outputChannel.appendLine(`[SMT Solver] Running consistency check on ${filePath} with prover=${prover}...`);
      outputChannel.show(true);

      const lspPath = resolveLspBinary();
      // Look for ontologic main CLI next to ontologic-lsp or on PATH
      const cliPath = lspPath.replace(/ontologic-lsp$/, 'ontologic');

      cp.exec(`"${cliPath}" -i "${filePath}" -t solve --prover=${prover}`, (err, stdout, stderr) => {
        if (err) {
          outputChannel.appendLine(`[SMT Solver Error] ${stderr || stdout || err.message}`);
          window.showErrorMessage(`SMT Check Failed: ${stdout || err.message}`);
        } else {
          outputChannel.appendLine(`[SMT Solver Output]\n${stdout}`);
          window.showInformationMessage('OntoLogic: SMT Model is Satisfiable & Consistent (SAT).');
        }
      });
    })
  );

  // Command: Check Concept Satisfiability
  context.subscriptions.push(
    commands.registerCommand('ontologic.findUnsat', async () => {
      const editor = window.activeTextEditor;
      if (!editor || editor.document.languageId !== 'ontologic') {
        window.showWarningMessage('Please open an OntoLogic (.logic) file first.');
        return;
      }

      await editor.document.save();
      const filePath = editor.document.uri.fsPath;

      outputChannel.appendLine(`[SMT Solver] Checking concept satisfiability for ${filePath}...`);
      outputChannel.show(true);

      const lspPath = resolveLspBinary();
      const cliPath = lspPath.replace(/ontologic-lsp$/, 'ontologic');

      cp.exec(`printf ":load ${filePath}\\n:unsat\\n:quit\\n" | "${cliPath}" --repl`, (err, stdout, _stderr) => {
        if (err) {
          outputChannel.appendLine(`[Solver Error] ${stdout || err.message}`);
          window.showErrorMessage('Failed to evaluate concept satisfiability.');
        } else {
          outputChannel.appendLine(`[REPL Output]\n${stdout}`);
          if (stdout.includes('0 empty concepts')) {
            window.showInformationMessage('OntoLogic: All concepts are logically satisfiable.');
          } else {
            window.showWarningMessage('OntoLogic: Unsatisfiable concept(s) detected. Check output channel.');
          }
        }
      });
    })
  );
}

function resolveLspBinary(): string {
  const config = workspace.getConfiguration('ontologic');
  const configuredPath = config.get<string>('lsp.path', 'ontologic-lsp');

  if (configuredPath && path.isAbsolute(configuredPath) && fs.existsSync(configuredPath)) {
    return configuredPath;
  }

  // Check workspace dist/bin or bin
  const workspaceFolders = workspace.workspaceFolders;
  if (workspaceFolders) {
    for (const folder of workspaceFolders) {
      const candidates = [
        path.join(folder.uri.fsPath, 'bin', 'ontologic-lsp'),
        path.join(folder.uri.fsPath, 'dist', 'ontologic-lsp'),
        path.join(folder.uri.fsPath, '.stack-work', 'install', 'x86_64-linux', 'bin', 'ontologic-lsp')
      ];
      for (const cand of candidates) {
        if (fs.existsSync(cand)) {
          return cand;
        }
      }
    }
  }

  // Check ~/.local/bin
  const home = process.env.HOME || process.env.USERPROFILE || '';
  const localBin = path.join(home, '.local', 'bin', 'ontologic-lsp');
  if (fs.existsSync(localBin)) {
    return localBin;
  }

  return configuredPath || 'ontologic-lsp';
}

function startLanguageClient(context: ExtensionContext) {
  const serverExecutable = resolveLspBinary();
  outputChannel.appendLine(`[Extension] Starting LSP server using: ${serverExecutable}`);

  const serverOptions: ServerOptions = {
    run: {
      command: serverExecutable,
      transport: TransportKind.stdio
    },
    debug: {
      command: serverExecutable,
      transport: TransportKind.stdio
    }
  };

  const clientOptions: LanguageClientOptions = {
    documentSelector: [{ scheme: 'file', language: 'ontologic' }],
    synchronize: {
      fileEvents: workspace.createFileSystemWatcher('**/*.logic')
    },
    outputChannel: outputChannel
  };

  client = new LanguageClient(
    'ontologicLanguageServer',
    'OntoLogic Language Server',
    serverOptions,
    clientOptions
  );

  client.start().catch(err => {
    outputChannel.appendLine(`[Extension Error] Failed to start LSP server: ${err}`);
  });
}

export function deactivate(): Thenable<void> | undefined {
  if (!client) {
    return undefined;
  }
  return client.stop();
}

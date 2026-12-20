// The app's dev server. Recompiles only what changed, each time a file in
// lib/ is saved; then refresh the page. Start it once and leave it running:
//   node tool/dev.mjs [port]
// shortcut: new packages or assets still need a restart of this script.
import { spawn } from 'node:child_process';
import { statSync, watch } from 'node:fs';
import { fileURLToPath } from 'node:url';

const mobile = fileURLToPath(new URL('..', import.meta.url));
const port = Number(process.argv[2] ?? 5173);
const flutter = spawn(`flutter run -d web-server --web-port=${port} --web-hostname=localhost`, {
  cwd: mobile,
  shell: true, // flutter is a .bat file on Windows
  stdio: ['pipe', 'pipe', 'inherit'],
});

let busy = true; // Flutter ignores the key while it is compiling
let changed = false;
let timer;
let started;

function compile() {
  if (busy || !changed) return;
  busy = true;
  changed = false;
  started = Date.now();
  flutter.stdin.write('R');
}

flutter.stdout.on('data', (chunk) => {
  process.stdout.write(chunk);
  if (!/is being served at|Recompile complete|Restarted application|Failed to recompile|Try again after fixing/.test(chunk)) return;
  if (started) console.log(`[dev] ${((Date.now() - started) / 1000).toFixed(1)}s - refresh the page`);
  busy = false;
  compile();
});

watch(`${mobile}/lib`, { recursive: true }, (_, file) => {
  if (!file?.endsWith('.dart')) return;
  // Windows also reports a file that was only read; restarting then would
  // throw whoever is using the page back to Home.
  const saved = statSync(`${mobile}/lib/${file}`, { throwIfNoEntry: false })?.mtimeMs;
  if (saved && Date.now() - saved > 5000) return;
  changed = true;
  clearTimeout(timer);
  timer = setTimeout(compile, 300); // an editor saves several files at once
});

flutter.on('exit', (code) => process.exit(code ?? 1));

// Tests the loading page of the web build (build/web) in invisible browsers: what goes wrong while loading must be tried
// again or shown, never leave the page standing for good. Three cases run at a time (80 s).
//   node tools/loading_test.mjs [case ...]     BROWSER=firefox (or webkit: WebKitGTK by Python) instead of chrome
//   WEB=<folder>: another build.  OLD=<folder>: the case "update" begins with that older build.
// It ends when the game begins to start; tools/together_web_test.mjs shows that the game runs.
import { spawn } from 'node:child_process';
import http from 'node:http';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const web = process.env.WEB || join(root, 'build/web');
const browser = process.env.BROWSER || 'chrome';
const LIB = readdirSync(web).find((name) => /^lib.*\.wasm$/.test(name));
const SIDE = 'index.side.wasm';
const failCompile = (error) => `{ const real = WebAssembly.instantiate; WebAssembly.instantiate = function (b, i) {
	return (b.byteLength || 0) > 3e7 ? Promise.reject(${error}) : real.call(this, b, i); }; }`;
const NO_SIMD = '{ const real = WebAssembly.validate; WebAssembly.validate = function (b) { return !new Uint8Array(b.buffer || b).includes(123) && real.call(this, b); }; }';
const AS_IPAD = "Object.defineProperty(navigator, 'platform', { value: 'MacIntel' }); Object.defineProperty(navigator, 'maxTouchPoints', { value: 5 });";
const STARTS = /Gleich geht|^running/;
// bad(name, n): what to do with the n-th request for a file: a status, 'cut' (breaks in the middle) or 'silent'.
const CASES = {
	// The second visit finds everything in the service worker's cache, the third one a new version online, the fourth that in the cache.
	update: { visits: 4, end: STARTS, limit: 110000 },
	normal: { end: STARTS },
	library_twice_unavailable: { bad: (f, n) => f === LIB && n <= 2 && 503, end: STARTS },
	library_unavailable: { bad: (f) => f === LIB && 503, end: /konnte nicht geladen.*Internetverbindung.*HTTP 503/s },
	engine_cut: { bad: (f, n) => f === SIDE && n === 1 && 'cut', end: STARTS },
	data_cut: { bad: (f, n) => f === 'index.pck' && n === 1 && 'cut', end: STARTS },
	data_silent: { bad: (f, n) => f === 'index.pck' && n === 1 && 'silent', end: STARTS },
	no_memory: { script: failCompile("new RangeError('WebAssembly.instantiate(): Out of memory')"), end: /konnte nicht geladen.*Arbeitsspeicher.*Out of memory/s },
	old_browser: { script: failCompile("new WebAssembly.CompileError('invalid opcode')"), end: /konnte nicht geladen.*zu alt.*invalid opcode/s },
	// Without SIMD the page says so at once, before it loads the big files.
	no_simd: { script: NO_SIMD, end: /Browser ist leider zu alt.*SIMD fehlt/s, never: [SIDE, 'index.pck'] },
	no_simd_ipad: { script: NO_SIMD + AS_IPAD, end: /iPadOS 16\.4.*Softwareupdate.*SIMD fehlt/s, never: [SIDE, 'index.pck'] },
	hangs: { script: failCompile('0').replace('Promise.reject(0)', 'new Promise(() => {})'), end: /ungewöhnlich lange.*Nochmal versuchen/s },
};
const TYPES = { html: 'text/html', js: 'text/javascript', wasm: 'application/wasm', json: 'application/json', webp: 'image/webp', png: 'image/png' };
// Reports what the page shows, and loads it again when told to.
const REPORT = `<script>{ let busy = false; setInterval(async () => { if (busy) return; busy = true;
	const status = document.getElementById('status');
	const text = status ? ['status-text', 'status-notice'].map((id) => { const e = document.getElementById(id);
		return e && getComputedStyle(e).display !== 'none' ? e.innerText : ''; }).join('|') : 'running';
	try { const r = await (await fetch('/report', { method: 'POST', body: text })).text(); if (r === 'again') location.reload(); } catch (e) { }
	busy = false; }, 100); }</script>`;
const WEBKIT = `import sys, gi
gi.require_version('Gtk', '3.0'); gi.require_version('WebKit2', '4.1')
from gi.repository import Gtk, WebKit2
w = Gtk.OffscreenWindow(); w.set_default_size(1000, 700); v = WebKit2.WebView(); w.add(v); w.show_all(); v.load_uri(sys.argv[1]); Gtk.main()`;

mkdirSync(join(root, 'build'), { recursive: true });
const profiles = mkdtempSync(join(root, 'build/loading_test_'));  // on a real disk: on tmpfs big files are not cached

// The most memory (MB) the page has needed so far; only for Chrome.
function peakMemory(profile) {
	let most = 0;
	for (const id of browser === 'chrome' ? readdirSync('/proc').filter((n) => /^\d+$/.test(n)) : []) {
		try {
			const command = readFileSync(`/proc/${id}/cmdline`, 'utf8');
			if (!command.includes('--type=renderer') || !command.includes(profile)) continue;
			most = Math.max(most, Number(readFileSync(`/proc/${id}/status`, 'utf8').match(/VmHWM:\s+(\d+)/)[1]) / 1024);
		} catch { /* gone */ }
	}
	return most ? ` [${Math.round(most)} MB]` : '';
}

function run(name) {
	const test = CASES[name];
	const old = name === 'update' && process.env.OLD;
	const count = {};
	let visit = 1;
	let last = '';
	let child;
	let folder = old || web;
	const begun = Date.now();
	const shown = [];
	return new Promise((done) => {
		const server = http.createServer((request, response) => {
			const file = new URL(request.url, 'http://x').pathname.slice(1) || 'index.html';
			if (file === 'report') {
				let text = '';
				request.on('data', (data) => { text += data; });
				request.on('end', () => {
					if (text !== last) shown.push(`${((Date.now() - begun) / 1000).toFixed(1)} s: ${text.replace(/\n/g, ' / ')}`);
					last = text;
					const over = test.end.test(text);
					if (over && visit < (test.visits || 1)) {
						visit++;
						if (visit === 3) folder = web;
						last = '';
						// The service worker needs the game to run, and time to store the files.
						setTimeout(() => response.end('again'), 6000);
						return;
					}
					response.end('');
					if (over) finish(!(test.never || []).some((f) => count[f]));
				});
				return;
			}
			const path = join(folder, file);
			if (!/^[\w.]+$/.test(file) || !existsSync(path)) { response.writeHead(404).end(); return; }
			count[file] = (count[file] || 0) + 1;
			let body = readFileSync(path);
			if (file === 'index.html') {
				body = Buffer.from(body.toString().replace('<head>', `<head>${test.script ? `<script>${test.script}</script>` : ''}${REPORT}`)
					.replace('SILENCE = 45000', 'SILENCE = 5000').replace('PATIENCE = 60', 'PATIENCE = 6'));
			}
			const bad = test.bad?.(file, count[file]);
			if (typeof bad === 'number') { response.writeHead(bad).end(); return; }
			response.writeHead(200, { 'Content-Type': TYPES[file.split('.').pop()] || 'application/octet-stream',
				'Content-Length': body.length, 'Cache-Control': 'no-cache' });
			if (!bad) { response.end(body); return; }
			response.write(body.subarray(0, body.length >> 1), () => { if (bad === 'cut') setTimeout(() => response.destroy(), 300); });
		});
		const limit = setTimeout(() => finish(false), test.limit || 60000);
		function finish(ok) {
			if (!child) return;
			clearTimeout(limit);
			const memory = peakMemory(join(profiles, name));
			// Gently first, or virtual screens leave lock files behind.
			const group = -child.pid;
			const kill = (signal) => { try { process.kill(group, signal); } catch { /* gone */ } };
			kill('SIGTERM');
			setTimeout(() => kill('SIGKILL'), 1000);
			child = null;
			server.closeAllConnections();
			server.close();
			console.log(`${ok ? 'ok     ' : 'FAILED '} ${name}${process.env.VERBOSE || !ok ? '\n    ' + shown.slice(-12).join('\n    ') : ': ' + shown.at(-1)}${memory}`);
			done(ok);
		}
		server.listen(0, '127.0.0.1', () => {
			const address = `http://127.0.0.1:${server.address().port}/index.html${name === 'update' ? '?sw=1' : ''}`;
			const profile = join(profiles, name);
			mkdirSync(profile);
			const [command, args] = {
				chrome: ['google-chrome', ['--headless=new', '--no-first-run', '--password-store=basic', '--enable-unsafe-swiftshader', `--user-data-dir=${profile}`, address]],
				firefox: ['firefox', ['--headless', '--no-remote', '--profile', profile, address]],
				webkit: ['xvfb-run', ['-a', 'python3', '-c', WEBKIT, address]],
			}[browser];
			// WebKitGTK would otherwise use the desktop's Wayland, where it crashed.
			const env = { ...process.env, ...(browser === 'webkit' ? { GDK_BACKEND: 'x11', NO_AT_BRIDGE: '1' } : {}) };
			child = spawn(command, args, { stdio: 'ignore', detached: true, env });
		});
	});
}

const wanted = process.argv.length > 2 ? process.argv.slice(2) : Object.keys(CASES);
const results = [];
// Three browsers at a time.
await Promise.all([0, 1, 2].map(async () => { while (wanted.length) results.push(await run(wanted.shift())); }));
await new Promise((done) => setTimeout(done, 1500));
rmSync(profiles, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 });
console.log(results.every(Boolean) ? 'PASS' : 'FAIL');
process.exit(results.every(Boolean) ? 0 : 1);

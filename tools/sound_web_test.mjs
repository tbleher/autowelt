// Tests that the web build is silent while its page is hidden, as when a tablet is locked, and sounds again
// afterwards (needs build/web; about 40 s). An invisible Chrome hides the page behind another tab.
//   node tools/sound_web_test.mjs        WEB=<folder> tests another build
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const folder = mkdtempSync(join(tmpdir(), 'sound_'));
const children = [];
const sleep = (s) => new Promise((done) => setTimeout(done, s * 1000));
let failed = false;
const check = (ok, what) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); failed ||= !ok; };
function start(command, args, pattern) {
	const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'], detached: true });
	children.push(child);
	return new Promise((done, fail) => {
		let text = '';
		const add = (data) => { text += data; const found = text.match(pattern); if (found) done(found); };
		child.stdout.on('data', add);
		child.stderr.on('data', add);
		setTimeout(() => fail(new Error('waited in vain for ' + pattern)), 20000).unref();
	});
}

try {
	const address = (await start('python3', [join(root, 'tools/server/dev_server.py'), process.env.WEB ?? join(root, 'build/web'), '0',
		join(folder, 'mbox')], /http:\/\/\S+/))[0].replace('127.0.0.1', 'localhost') + 'index.html';
	const port = (await start('google-chrome', ['--headless=new', '--no-first-run', '--password-store=basic', '--enable-unsafe-swiftshader',
		'--mute-audio', '--remote-debugging-port=0', `--user-data-dir=${join(folder, 'profile')}`, address], /ws:\/\/127\.0\.0\.1:(\d+)/))[1];
	const tabs = async () => (await fetch(`http://127.0.0.1:${port}/json`)).json();
	let tab;
	for (let i = 0; i < 40 && !tab; i++) { tab = (await tabs()).find((t) => t.url === address); await sleep(0.25); }
	const socket = new WebSocket(tab.webSocketDebuggerUrl);
	await new Promise((done) => socket.addEventListener('open', done));
	const waiting = new Map();
	let id = 0;
	socket.addEventListener('message', ({ data }) => { const m = JSON.parse(data); if (m.id) waiting.get(m.id)(m.result); });
	const send = (method, params = {}) => new Promise((done) => { waiting.set(++id, done); socket.send(JSON.stringify({ id, method, params })); });
	const run = async (expression) => (await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }))?.result?.value;
	// Whether the page is hidden, and how many seconds of sound come in one second.
	const listen = async () => {
		const time = "[document.hidden, godotAudioContexts[0]?.currentTime, godotAudioContexts.map((c) => c.state).join()]";
		const [, before] = await run(time);
		await sleep(1);
		const [hidden, after, state] = await run(time);
		return { hidden, state, sound: after - before };
	};
	let ready = false;
	for (let i = 0; i < 200 && !ready; i++) {
		ready = await run("(e => !e || e.classList.contains('done'))(document.getElementById('status')) && window.godotAudioContexts?.length > 0");
		await sleep(0.25);
	}
	check(ready, 'the game runs');
	await sleep(1);
	for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x: 300, y: 200, button: 'left', clickCount: 1 });
	await sleep(1);
	let now = await listen();
	check(!now.hidden && now.sound > 0.5, 'sound while playing ' + JSON.stringify(now));
	const other = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
	await fetch(`http://127.0.0.1:${port}/json/activate/${other.id}`);
	await sleep(1.5);
	now = await listen();
	check(now.hidden && now.sound === 0, 'silent while hidden ' + JSON.stringify(now));
	await run('godotAudioContexts[0].resume(); 1');
	await sleep(0.3);
	now = await listen();
	check(now.hidden && now.sound === 0, 'also when the game wants to go on ' + JSON.stringify(now));
	await fetch(`http://127.0.0.1:${port}/json/activate/${tab.id}`);
	await sleep(1.5);
	now = await listen();
	check(!now.hidden && now.sound > 0.5, 'sound again without a tap ' + JSON.stringify(now));
} catch (error) {
	check(false, error.stack);
} finally {
	for (const child of children) try { process.kill(-child.pid); } catch { /* Has ended. */ }
	await sleep(1);
	rmSync(folder, { recursive: true, force: true, maxRetries: 5 });
}
console.log(failed ? 'FAIL sound' : 'PASS sound');
process.exit(failed ? 1 : 0);

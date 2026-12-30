// Two invisible Chromes on this computer drive together in the web build (needs build/web; about 100 s).
//   node tools/together_web_test.mjs <folder for pictures>
//   ADDRESS=https://... tests the published game with its own meeting point instead.
//   LOCAL_FILES=1 then takes the big files from build/web, for a slow line (they must be the same).
//   PLAYERS=3: a third Chrome joins and must find both others.
//   NO_NAMES=1: as in networks where the hidden names (abc.local) of other devices cannot be looked up.
// The code is taken from what the meeting point answers.
// It clicks at fixed places of the menu: look at the pictures when that changes.
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const pictures = process.argv[2];
const folder = mkdtempSync(join(tmpdir(), 'together_'));
const children = [];
const sleep = (s) => new Promise((done) => setTimeout(done, s * 1000));
const start = (command, args, env = process.env) => {
	const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'], detached: true, env });
	children.push(child);
	return child;
};
const read = (child, pattern) => new Promise((done, fail) => {
	let text = '';
	const add = (data) => { text += data; const found = text.match(pattern); if (found) done(found); };
	child.stdout.on('data', add);
	child.stderr.on('data', add);
	setTimeout(() => fail(new Error('waited in vain for ' + pattern + ': ' + text.slice(-400))), 25000).unref();
});
let failed = false;
const check = (ok, what) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); failed ||= !ok; };

// Runs before the page: remembers connections and the answers of the meeting point.
const WATCH = `window.peers = []; { const Real = RTCPeerConnection;
	window.RTCPeerConnection = class extends Real { constructor(...a) { super(...a); peers.push(this); }
		setRemoteDescription(d) { return super.setRemoteDescription(${process.env.NO_NAMES ? "{ type: d.type, sdp: d.sdp.replace(/[\\w-]+\\.local/g, 'nobody.local') }" : 'd'}); } };
	const ask = window.fetch; window.fetch = async (...a) => { const r = await ask(...a);
		if (String(a[0]?.url ?? a[0]).includes('treffpunkt')) r.clone().json().then((j) => { if (j.code) window.meetCode = j.code; }, () => {});
		return r; }; }
	window.connection = async () => { const p = peers.at(-1); if (!p) return 'none';
		const all = [...(await p.getStats()).values()]; const pair = all.find((s) => s.type === 'candidate-pair' && s.nominated && s.state === 'succeeded');
		const kind = (id) => all.find((s) => s.id === id)?.candidateType;
		return JSON.stringify({ state: p.connectionState, got: all.filter((s) => s.type === 'data-channel').map((s) => s.messagesReceived),
			way: pair && kind(pair.localCandidateId) + '-' + kind(pair.remoteCandidateId) }); }`;

async function openGame(name, address) {
	const display = 'wl-' + name + process.pid;
	const env = { ...process.env, WAYLAND_DISPLAY: display };
	delete env.DISPLAY;
	start('dbus-run-session', ['--', 'gnome-shell', '--headless', '--wayland', '--no-x11', '--wayland-display=' + display,
		'--virtual-monitor', '1280x800'], { ...env, WAYLAND_DISPLAY: '' });
	for (let i = 0; i < 100 && !existsSync(join(process.env.XDG_RUNTIME_DIR, display)); i++) await sleep(0.2);
	await sleep(1);
	const chrome = start('google-chrome', ['--ozone-platform=wayland', '--no-first-run', '--password-store=basic', '--start-maximized',
		'--remote-debugging-port=0', `--user-data-dir=${join(folder, name)}`, 'about:blank'], env);
	const port = (await read(chrome, /ws:\/\/127\.0\.0\.1:(\d+)/))[1];
	const tab = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
	const socket = new WebSocket(tab.webSocketDebuggerUrl);
	await new Promise((done) => socket.addEventListener('open', done));
	const waiting = new Map();
	let id = 0;
	const send = (method, params = {}) => new Promise((done) => { waiting.set(++id, done); socket.send(JSON.stringify({ id, method, params })); });
	socket.addEventListener('message', ({ data }) => {
		const m = JSON.parse(data);
		if (m.id) waiting.get(m.id)(m.result);
		else if (m.method === 'Runtime.exceptionThrown') check(false, name + ' exception: ' + m.params.exceptionDetails.exception?.description);
		else if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') console.log(name + ':', m.params.args.map((a) => a.value).join(' ').slice(0, 300));
	});
	await send('Runtime.enable');
	await send('Page.enable');
	await send('Page.addScriptToEvaluateOnNewDocument', { source: WATCH });
	if (process.env.LOCAL_FILES) {
		socket.addEventListener('message', ({ data }) => {
			const m = JSON.parse(data);
			if (m.method !== 'Fetch.requestPaused') return;
			const file = new URL(m.params.request.url).pathname.split('/').at(-1);
			send('Fetch.fulfillRequest', { requestId: m.params.requestId, responseCode: 200, body: readFileSync(join(root, 'build/web', file)).toString('base64'),
				responseHeaders: [{ name: 'Content-Type', value: file.endsWith('.wasm') ? 'application/wasm' : file.endsWith('.js') ? 'text/javascript' : 'application/octet-stream' },
					{ name: 'Cross-Origin-Resource-Policy', value: 'same-origin' }] });
		});
		await send('Fetch.enable', { patterns: ['*.pck*', '*.wasm*', '*index.js*'].map((urlPattern) => ({ urlPattern })) });
	}
	await send('Page.navigate', { url: address });
	const run = async (expression) => (await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }))?.result?.value;
	const until = async (what, expression, seconds = 40) => {
		for (let i = 0; i < seconds * 4; i++) {
			const value = await run(expression);
			if (value) return value;
			await sleep(0.25);
		}
		check(false, `${name}: waited in vain: ${what}`);
	};
	const key = async (code, name_, down = true, up = true, text) => {
		const event = { code, key: name_, windowsVirtualKeyCode: name_.length === 1 ? name_.toUpperCase().charCodeAt(0) : name_ === 'Escape' ? 27 : 0 };
		if (down) await send('Input.dispatchKeyEvent', { type: 'keyDown', ...event, text });
		await sleep(0.1);
		if (up) await send('Input.dispatchKeyEvent', { type: 'keyUp', ...event });
	};
	const click = async (x, y) => {
		const [w, h] = await run('[innerWidth, innerHeight]');
		await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: x * w, y: y * h });
		for (const type of ['mousePressed', 'mouseReleased']) {
			await sleep(0.15);
			await send('Input.dispatchMouseEvent', { type, x: x * w, y: y * h, button: 'left', clickCount: 1 });
		}
		await sleep(0.8);
	};
	let shot = 0;
	const picture = async (title) => writeFileSync(join(pictures, `${name}_${++shot}_${title}.png`), Buffer.from((await send('Page.captureScreenshot')).data, 'base64'));
	await until('the game runs', "(e => !e || e.classList.contains('done'))(document.getElementById('status'))", address.includes('localhost') ? 60 : 180);
	await sleep(3);
	return { run, until, key, click, picture };
}

/** Places in the menu, in shares of the page. */
const TOGETHER = (process.env.TOGETHER ?? '0.54,0.155').split(',').map(Number);
const SHOW_CODE = [0.27, 0.3];
const TYPE_CODE = [0.73, 0.3];
const ONE_MORE = [0.73, 0.27];

try {
	let address = process.env.ADDRESS;
	if (!address) {
		const server = start('python3', [join(root, 'tools/server/dev_server.py'), join(root, 'build/web'), '0', join(folder, 'mbox')]);
		address = (await read(server, /http:\/\/\S+/))[0].replace('127.0.0.1', 'localhost') + 'index.html';
	}
	const names = ['host', 'guest', 'third'].slice(0, Number(process.env.PLAYERS ?? 2));
	const [host, guest, third] = await Promise.all(names.map((name) => openGame(name, address)));
	await host.key('Escape', 'Escape');
	await sleep(1);
	await host.picture('menu');
	await host.click(...TOGETHER);
	await host.picture('together');
	await host.click(...SHOW_CODE);
	const code = await host.until('a code', 'window.meetCode', 12);
	await sleep(1);
	await host.picture('code');
	check(/^\d{4}$/.test(code), 'a code: ' + code);
	await guest.key('Escape', 'Escape');
	await sleep(1);
	await guest.click(...TOGETHER);
	await guest.click(...TYPE_CODE);
	await guest.picture('typing');
	for (const digit of code ?? '') await guest.key('Digit' + digit, digit, true, true, digit);
	const connected = "connection().then((c) => c.includes('\"connected\"') && c)";
	check(await host.until('connected', connected, 20), 'the host is connected');
	await sleep(4);
	await host.picture('met');
	await guest.picture('met');
	if (third) {
		await host.key('Escape', 'Escape');
		await sleep(1);
		await host.click(...TOGETHER);
		await host.run('window.meetCode = null');
		await host.click(...ONE_MORE);
		const next = await host.until('a second code', 'window.meetCode', 12);
		await sleep(1);
		await host.picture('second_code');
		await third.key('Escape', 'Escape');
		await sleep(1);
		await third.click(...TOGETHER);
		await third.click(...TYPE_CODE);
		for (const digit of next ?? '') await third.key('Digit' + digit, digit, true, true, digit);
		const two = "peers.filter((p) => p.connectionState === 'connected').length === 2";
		for (const [name, game] of Object.entries({ host, guest, third })) check(await game.until('two others', two, 25), name + ' is connected to both others');
		await sleep(4);
		await host.picture('three');
		await guest.picture('three');
		await third.picture('three');
	}
	const before = JSON.parse(await host.run('connection()'));
	await guest.key('KeyW', 'w', true, false);
	await sleep(2.5);
	await host.picture('driving');
	await guest.picture('driving');
	await sleep(1.5);
	await guest.key('KeyW', 'w', false, true);
	const after = JSON.parse(await host.run('connection()'));
	const rate = (after.got[0] - before.got[0]) / 4.5;
	check(rate > 15, `the guest's car arrives ${rate.toFixed(0)} times a second, by ${after.way}`);
	await host.key('Escape', 'Escape');
	await sleep(1);
	await host.click(...TOGETHER);
	await host.picture('connected');
	await guest.key('Escape', 'Escape');
	await sleep(1);
	await guest.picture('menu');
} catch (error) {
	check(false, error.stack);
} finally {
	for (const child of children) try { process.kill(-child.pid); } catch { /* Has ended. */ }
	await sleep(1);
	rmSync(folder, { recursive: true, force: true, maxRetries: 5 });
}
console.log(failed ? 'FAIL together web' : 'PASS together web');
process.exit(failed ? 1 : 0);

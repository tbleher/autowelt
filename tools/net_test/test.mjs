// Tests the connection page with two invisible browsers on this computer: Chrome shows the code, and
// another Chrome and Firefox join, and once the names of the devices cannot be looked up. Takes 30 s.   node tools/net_test/test.mjs [folder for pictures]
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const pictures = process.argv[2];
const folder = mkdtempSync(join(tmpdir(), 'net_test_'));
const children = [];
const sleep = (seconds) => new Promise((done) => setTimeout(done, seconds * 1000));
const start = (command, args) => {
	const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'], detached: true });
	children.push(child);
	return child;
};
/** Waits for a line in what a program prints. */
const read = (child, pattern) => new Promise((done, fail) => {
	let text = '';
	const add = (data) => { text += data; const found = text.match(pattern); if (found) done(found); };
	child.stdout.on('data', add);
	child.stderr.on('data', add);
	child.on('error', fail);
	child.on('exit', () => fail(new Error(`${child.spawnfile} ended: ${text.slice(-500)}`)));
	setTimeout(() => fail(new Error(`${child.spawnfile}: waited in vain for ${pattern}: ${text.slice(-500)}`)), 20000).unref();
});
let failed = false;
const check = (ok, what) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); failed ||= !ok; };

async function openChrome(name, address) {
	const chrome = start('google-chrome', ['--headless=new', '--no-first-run', '--remote-debugging-port=0',
		`--user-data-dir=${join(folder, name)}`, '--window-size=420,900', 'about:blank']);
	const port = (await read(chrome, /ws:\/\/127\.0\.0\.1:(\d+)/))[1];
	const tab = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
	const socket = new WebSocket(tab.webSocketDebuggerUrl);
	await new Promise((done) => socket.addEventListener('open', done));
	const waiting = new Map();
	let id = 0;
	const send = (method, params = {}) => new Promise((done) => {
		waiting.set(++id, done);
		socket.send(JSON.stringify({ id, method, params }));
	});
	socket.addEventListener('message', ({ data }) => {
		const message = JSON.parse(data);
		if (message.id) waiting.get(message.id)(message.result);
		else if (message.method === 'Runtime.exceptionThrown') check(false, 'exception: ' + JSON.stringify(message.params.exceptionDetails));
	});
	await send('Runtime.enable');
	await send('Page.navigate', { url: address });
	const run = async (expression) => (await send('Runtime.evaluate', { expression, returnByValue: true })).result?.value;
	const until = async (expression, seconds) => {
		for (let i = 0; i < seconds * 5; i++) {
			const value = await run(expression);
			if (value) return value;
			await sleep(0.2);
		}
		return null;
	};
	const picture = async (title) => {
		if (pictures) writeFileSync(join(pictures, title + '.png'), Buffer.from((await send('Page.captureScreenshot')).data, 'base64'));
	};
	return { run, until, picture };
}

const text = (id) => `document.getElementById('${id}').textContent`;
const seen = (id) => `!!document.getElementById('${id}') && !document.getElementById('${id}').hidden`;

/** As in networks where the names (abc.local) of other devices cannot be looked up. */
const BREAK_NAMES = `{ const real = makeLetter; makeLetter = async (d) => (await real(d)).replace(/[\\w-]+\\.local/g, 'nobody.local'); } 0`;

/** One pair: Chrome shows the code, `join` opens the page with it in another browser. */
async function testPair(title, address, joinWith, prepare = '') {
	const host = await openChrome('host ' + title, address);
	await host.until(seen('start'), 10);
	await host.picture(title + '_start');
	await host.run(prepare);
	await host.run("document.getElementById('open').click()");
	const code = await host.until(`${seen('code')} && ${text('code')}`, 10);
	check(/^\d{4}$/.test(code), `${title}: code`);
	await host.picture(title + '_code');
	const guest = await joinWith(address + '?join=' + code);
	const met = await host.until(seen('play'), 28);
	check(met, `${title}: connected`);
	if (met && guest) {
		await guest.until(seen('play'), 5);
		await guest.run('own.x = 0.5, own.y = 0.25');
		check(await host.until('other.x === 0.5 && other.y === 0.25', 2), `${title}: the car moves on the other device`);
	}
	await host.until(`${text('report')}.includes('Anderes Gerät: verbunden')`, 30);
	const report = await host.run(text('report'));
	check((report.match(/Hin und zurück/g) ?? []).length === 2, `${title}: both have measured`);
	await host.picture(title + '_result');
	console.log(`--- ${title}\n${report}\n---`);
}

try {
	const server = start('python3', [join(here, '../server/dev_server.py'), here, '0', join(folder, 'mbox')]);
	const address = (await read(server, /http:\/\/\S+/))[0];
	const wrong = async () => {
		const page = await openChrome('wrong', address + '?join=nope');
		check((await page.until(`${text('status')}.includes('gibt es nicht') && ${seen('again')}`, 10)), 'a wrong code is explained');
	};
	await Promise.all([
		wrong(),
		testPair('chrome', address, (page) => openChrome('guest', page)),
		testPair('no names', address, async (page) => {
			const [plain, code] = page.split('?join=');
			const guest = await openChrome('guest no names', plain);
			await guest.until(seen('start'), 10);
			await guest.run(BREAK_NAMES);
			await guest.run(`void attempt(join('${code}'))`);
			return guest;
		}, BREAK_NAMES),
		testPair('firefox', address, async (page) => {
			start('firefox', ['--headless', '--no-remote', '--profile', mkdtempSync(join(folder, 'firefox_')), page]);
		}),
	]);
} catch (error) {
	check(false, error.stack);
} finally {
	for (const child of children) try { process.kill(-child.pid); } catch { /* Has ended. */ }
	await sleep(1);
	rmSync(folder, { recursive: true, force: true, maxRetries: 5 });
}
console.log(failed ? 'FAIL net' : 'PASS net');
process.exit(failed ? 1 : 0);

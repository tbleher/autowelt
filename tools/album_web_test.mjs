// Empties the album in the browser and loads the page again: is it still empty? Needs a build.
//   PICTURES=<folder> WEB=../car-3d-world/build/web SCRIPT=../../car-3d-world/tools/album_web_test.mjs \
//     ../underwater/tools/web_picture.sh none
// The photos are put into the browser's storage beforehand.
import { writeFileSync } from 'node:fs';
const { PORT, PICTURES } = process.env;
const sleep = (s) => new Promise((done) => setTimeout(done, s * 1000));
let tab;
for (let i = 0; i < 300 && !tab; i++) {
	try {
		const tabs = await (await fetch(`http://localhost:${+PORT + 1000}/json`)).json();
		tab = tabs.find((t) => t.type === 'page');
	} catch { await sleep(0.1); }
}
const socket = new WebSocket(tab.webSocketDebuggerUrl);
await new Promise((done) => socket.addEventListener('open', done));
let id = 0;
const waiting = new Map();
const send = (method, params = {}) => new Promise((done) => {
	waiting.set(++id, done);
	socket.send(JSON.stringify({ id, method, params }));
});
socket.addEventListener('message', ({ data }) => {
	const m = JSON.parse(data);
	if (m.id) waiting.get(m.id)(m.result);
	else if (m.method === 'Runtime.exceptionThrown') console.log('exception:', m.params.exceptionDetails.exception?.description);
});
await send('Runtime.enable');
await send('Page.enable');
let failed = 0;
const check = (ok, what) => { console.log((ok ? 'ok      ' : 'FAILED  ') + what); failed += !ok; };
const run = async (expression) => (await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }))?.result?.value;
const until = async (what, expression, seconds = 40) => {
	for (let i = 0; i < seconds * 4; i++) {
		if (await run(expression)) return;
		await sleep(0.25);
	}
	check(false, 'waited in vain: ' + what);
};
const running = () => until('the game runs', "(e => !e || e.classList.contains('done'))(document.getElementById('status'))");
const picture = async (name) => writeFileSync(`${PICTURES}/${name}.png`, Buffer.from((await send('Page.captureScreenshot')).data, 'base64'));
const click = async (x, y) => {
	const [w, h] = await run('[innerWidth, innerHeight]');
	await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: x * w, y: y * h });
	for (const type of ['mousePressed', 'mouseReleased']) {
		await sleep(0.15);
		await send('Input.dispatchMouseEvent', { type, x: x * w, y: y * h, button: 'left', clickCount: 1 });
	}
	await sleep(0.8);
};
const reload = async () => { await send('Page.reload'); await sleep(1); await running(); };

// Where the buttons are, in shares of the page (1280 x 800 with Chrome's own bars).
const LIGHTS_ON = [0.14, 0.83], ALBUM = [0.31, 0.155], EMPTY = [0.84, 0.85], YES = [0.6, 0.4];
// Godot keeps user:// in the IndexedDB database /userfs.
const inStore = (mode, work) => run(`new Promise((done, fail) => {
	const open = indexedDB.open('/userfs');
	open.onerror = () => fail(open.error);
	open.onsuccess = () => {
		const store = open.result.transaction('FILE_DATA', '${mode}').objectStore('FILE_DATA');
		(${work})(store, (value) => { open.result.close(); done(value); });
	};
})`);
const files = () => inStore('readonly', '(store, done) => { store.getAllKeys().onsuccess = (e) => done(e.target.result); }');
const photos = async () => (await files()).filter((f) => f.endsWith('.jpg'));

await running();
await sleep(3);
const openMenu = async () => {
	const key = { key: 'Escape', code: 'Escape', windowsVirtualKeyCode: 27 };
	await send('Input.dispatchKeyEvent', { type: 'keyDown', ...key });
	await sleep(0.2);
	await send('Input.dispatchKeyEvent', { type: 'keyUp', ...key });
	await sleep(1);
};
const showAlbum = async (name) => {
	await openMenu();
	await picture(name + '_menu');
	await click(...ALBUM);
	await sleep(1.5);
	await picture(name);
};
// The storage is empty until the game keeps a setting.
await openMenu();
await click(...LIGHTS_ON);
await sleep(2);
const folder = (await files()).find((f) => f.endsWith('/app_userdata/Autowelt'));
check(!!folder, 'the game stores its files in ' + folder);
// Must survive: best times and Bauwerke.
const others = ['laps', 'laps/test.txt', 'bauten', 'bauten/test.txt'].map((f) => `${folder}/${f}`);
await run(`(async () => {
	const canvas = Object.assign(document.createElement('canvas'), { width: 480, height: 300 });
	const pen = canvas.getContext('2d');
	pen.fillStyle = 'orange'; pen.fillRect(0, 0, 480, 300);
	const blob = await new Promise((d) => canvas.toBlob(d, 'image/webp'));
	const contents = new Uint8Array(await blob.arrayBuffer());
	const text = new TextEncoder().encode('kept');
	await new Promise((done) => {
		const open = indexedDB.open('/userfs');
		open.onsuccess = () => {
			const change = open.result.transaction('FILE_DATA', 'readwrite');
			const store = change.objectStore('FILE_DATA');
			const timestamp = new Date();
			store.put({ timestamp, mode: 16877 }, '${folder}/tieralbum');
			for (const kind of ['horse', 'cow', 'lion', 'unicorn'])
				store.put({ timestamp, mode: 33188, contents }, '${folder}/tieralbum/' + kind + '.jpg');
			for (const file of ${JSON.stringify(others)})
				store.put(file.endsWith('.txt') ? { timestamp, mode: 33188, contents: text } : { timestamp, mode: 16877 }, file);
			change.oncomplete = () => { open.result.close(); done(); };
		};
	});
})()`);
await reload();
await sleep(3);
check((await photos()).length === 4, 'four photos are there');
await showAlbum('album_1_full');
const [w, h] = await run('[innerWidth, innerHeight]');
await send('Input.dispatchMouseEvent', { type: 'mouseWheel', x: w / 2, y: h / 2, deltaX: 0, deltaY: 3000 });
await sleep(1);
await picture('album_2_button');
await click(...EMPTY);
await picture('album_3_question');
check((await photos()).length === 4, 'nothing is gone before the answer');
await click(...YES);
await sleep(2);
await picture('album_4_emptied');
check((await photos()).length === 0, 'no photo is stored any more');
await reload();
await sleep(3);
check((await photos()).length === 0, 'also after loading the page again');
const left = await files();
check(others.every((f) => left.includes(f)), 'best times and Bauwerke are still there');
await showAlbum('album_5_reloaded');
console.log(failed ? 'FAILED: ' + failed : 'All passed');
process.exit();

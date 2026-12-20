#!/usr/bin/env python3
"""Writes a Brotli copy (name.br) next to each big file of the web build.

tools/pwa/htaccess makes Apache send these to browsers that understand Brotli:
about 4 MB less than gzip on the fly. The best level takes minutes, so the
copies are kept in a cache by content: the engine files only change with Godot.

    tools/brotli_files.py build/web build/brotli-cache
"""
import hashlib
import shutil
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import brotli

SUFFIXES = {".wasm", ".pck", ".js"}
MIN_SIZE = 100_000  # smaller files are left to Apache's gzip


def compress(source: Path, target: Path) -> None:
	data = brotli.compress(source.read_bytes(), quality=11, lgwin=24)
	tmp = target.with_suffix(".tmp")
	tmp.write_bytes(data)
	tmp.replace(target)


def main() -> None:
	folder, cache = Path(sys.argv[1]), Path(sys.argv[2])
	cache.mkdir(parents=True, exist_ok=True)
	files = [f for f in sorted(folder.iterdir())
			if f.suffix in SUFFIXES and f.stat().st_size >= MIN_SIZE]
	digests = {f: hashlib.sha256(f.read_bytes()).hexdigest() for f in files}
	missing = [f for f in files if not (cache / (digests[f] + ".br")).exists()]
	with ProcessPoolExecutor() as pool:
		for f in missing:
			print("Compressing", f.name, flush=True)
		list(pool.map(compress, missing, [cache / (digests[f] + ".br") for f in missing]))
	used = set()
	for f in files:
		cached = cache / (digests[f] + ".br")
		shutil.copyfile(cached, f.with_name(f.name + ".br"))
		used.add(cached.name)
		print(f"{f.name}: {f.stat().st_size / 1e6:.1f} MB -> {cached.stat().st_size / 1e6:.1f} MB")
	for old in cache.glob("*.br"):  # keep only the current copies
		if old.name not in used:
			old.unlink()


if __name__ == "__main__":
	main()

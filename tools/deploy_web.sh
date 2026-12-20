#!/bin/sh
# Exports the web build and uploads it to the games site.
#   tools/deploy_web.sh          export and upload the game to /auto/
#   tools/deploy_web.sh landing  upload only the landing page (tools/web/)
#   tools/deploy_web.sh report   upload only the error report script (tools/server/)
set -eu
HOST=spiele-fam-bleher@spiele.fam-bleher.de
ROOT=/srv/www/spiele.fam-bleher.de
GODOT=${GODOT:-$HOME/.local/bin/Godot_v4.8-stable_linux.x86_64}
cd "$(dirname "$0")/.."

if [ "${1:-}" = landing ]; then
	# No --delete: the root also holds the games' folders.
	rsync -rtv --chmod=D755,F644 tools/web/ "$HOST:$ROOT/"
	exit 0
fi

if [ "${1:-}" = report ]; then
	# In the home folder, outside the pages; see tools/server/README.md.
	rsync -tv --chmod=F755 tools/server/report.py "$HOST:fehlerbericht/"
	exit 0
fi

rm -rf build/web && mkdir -p build/web
"$GODOT" --headless --path . --export-release Web build/web/index.html 2>&1 | grep -E "ERROR|DONE" | grep -v p_pass || true
test -s build/web/index.pck
# Brotli copies of the big files, sent by the .htaccess to browsers that take them.
python3 tools/brotli_files.py build/web build/brotli-cache
cp tools/pwa/htaccess build/web/.htaccess
# --delete only inside the game's own folder. Upload the page last, so nobody
# loads a new index.html with old data files.
rsync -rtv --delete --chmod=D755,F644 --exclude index.html build/web/ "$HOST:$ROOT/auto/"
rsync -rtv --chmod=F644 build/web/index.html "$HOST:$ROOT/auto/"

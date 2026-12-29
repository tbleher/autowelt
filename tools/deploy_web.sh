#!/bin/sh
# Exports the web build and uploads it to the games site.
#   tools/deploy_web.sh          export and upload the game to /auto/
#   tools/deploy_web.sh meet     upload only the meeting point for playing together (tools/server/)
#   tools/deploy_web.sh report   upload only the error report script (tools/server/)
set -eu
HOST=spiele-fam-bleher@spiele.fam-bleher.de
ROOT=/srv/www/spiele.fam-bleher.de
GODOT=${GODOT:-$HOME/.local/bin/Godot_v4.8-stable_linux.x86_64}
cd "$(dirname "$0")/.."

if [ "${1:-}" = report ]; then
	# In the home folder, outside the pages; see tools/server/README.md.
	rsync -tv --chmod=F755 tools/server/report.py "$HOST:fehlerbericht/"
	exit 0
fi

# The meeting point stands beside the game, as /auto/treffpunkt/meet.py; see tools/server/README.md.
upload_meet() {
	ssh "$HOST" "mkdir -p -m 700 treffpunkt && mkdir -p $ROOT/auto/treffpunkt"
	rsync -tv --chmod=F755 tools/server/meet.py tools/server/stun.py "$HOST:$ROOT/auto/treffpunkt/"
	rsync -tv --chmod=F644 tools/server/treffpunkt.htaccess "$HOST:$ROOT/auto/treffpunkt/.htaccess"
}
if [ "${1:-}" = meet ]; then
	upload_meet
	exit 0
fi

rm -rf build/web && mkdir -p build/web
"$GODOT" --headless --path . --export-release Web build/web/index.html 2>&1 | grep -E "ERROR|DONE" | grep -v p_pass || true
test -s build/web/index.pck
# Brotli copies of the big files, sent by the .htaccess to browsers that take them.
python3 tools/brotli_files.py build/web build/brotli-cache
cp tools/pwa/htaccess build/web/.htaccess
# --delete only inside the game's own folder. Upload the page last, so nobody
# loads a new index.html with old data files, and swap the files only once all have
# arrived: a slow or broken connection must not leave a mixture.
rsync -rtv --delay-updates --delete --chmod=D755,F644 --exclude index.html --exclude /treffpunkt build/web/ "$HOST:$ROOT/auto/"
upload_meet
rsync -rtv --chmod=F644 build/web/index.html "$HOST:$ROOT/auto/"

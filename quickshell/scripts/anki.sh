#!/bin/sh
# prints "YYYY-MM-DD|reviews" per day from Anki's review log (4am day rollover)
DB="$1"
if [ -z "$DB" ] || [ ! -f "$DB" ]; then
  DB=$(ls -t "$HOME"/.local/share/Anki2/*/collection.anki2 \
             "$HOME"/.var/app/net.ankiweb.Anki/data/Anki2/*/collection.anki2 \
             "$HOME"/Anki2/*/collection.anki2 2>/dev/null | head -n1)
fi
[ -n "$DB" ] && [ -f "$DB" ] || { echo "ERR nodb"; exit 0; }
command -v sqlite3 >/dev/null 2>&1 || { echo "ERR nosqlite"; exit 0; }
tmp=$(mktemp -d) || { echo "ERR tmp"; exit 0; }
cp "$DB" "$tmp/c.anki2"
[ -f "$DB-wal" ] && cp "$DB-wal" "$tmp/c.anki2-wal"
sqlite3 "$tmp/c.anki2" "select strftime('%Y-%m-%d', (id/1000) - 14400, 'unixepoch', 'localtime'), count(*) from revlog where ease > 0 group by 1 order by 1;" 2>/dev/null || echo "ERR sqlite"
rm -rf "$tmp"

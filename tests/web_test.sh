#!/usr/bin/env bash
# Conversion web sans réseau ni dépendance installée. Les URL de test ne sortent pas du processus.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/web-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/base/raw/originals" "$tmp/bin"
cp -R "$repo/scripts" "$tmp/base/"
cd "$tmp/base"
unset FORCE WEB_JS WEB_URLS KBIGNORE PURGE_MAX FAIL_WEB
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
cat > "$tmp/bin/uvx" <<'STUB'
#!/usr/bin/env bash
set -eu
while [[ $1 != python ]]; do shift; done
shift 2
exec python3 -I "$PWD/fixture.py" "$@"
STUB
chmod +x "$tmp/bin/uvx"
cat >fixture.py <<'PY'
import os, sys
from pathlib import Path
sys.path.insert(0, str(Path(sys.argv[1]).parent))
import web_sources as web
def markdown(html, url):
    return html.replace("<p>", "").replace("</p>", "").strip()
async def capture(url, js):
    with open(os.environ["TRACE"], "a") as log:
        print(url, file=log)
    if "broken" in url or os.getenv("FAIL_WEB"):
        raise ValueError(url)
    return url, "<p>Example</p>"
web.markdown, web.capture = markdown, capture
sys.exit(web.main(sys.argv[2:]))
PY
run() { bash scripts/convert.sh "$@" > "$tmp/out" 2>&1; }
# Une liste dans un export n'est pas une instruction réseau.
echo https://ignored.invalid >raw/originals/urls.txt
run
test -e raw/md/urls.md
test ! -e "$TRACE"
printf '# choix explicite\nhttps://example.org/a#one\nhttps://example.org/a#two\n' >raw/urls.txt
echo '<p>Offline</p>' >raw/originals/local.html
run
grep -q Offline raw/md/local.md
test "$(wc -l < "$TRACE")" -eq 1
page=$(find raw/md/web -name '*.md')
grep -q '^source: "https://example.org/a"$' "$page"
grep -q '^Example$' "$page"
cp "$page" "$tmp/old"
run
test "$(wc -l < "$TRACE")" -eq 1
if FAIL_WEB=1 FORCE=1 run; then exit 1; fi
cmp "$page" "$tmp/old"
grep -q 'attention : web' raw/md/inventaire.txt
printf 'https://broken.invalid/secret\nhttps://example.org/b\nfile:///secret\nhttps://user:password@example.org/\nhttp://127.0.0.1/\n' >>raw/urls.txt
if run; then exit 1; fi
if grep -E 'secret|password' "$tmp/out" raw/md/inventaire.txt; then exit 1; fi
test "$(find raw/md/web -name '*.md' | wc -l)" -eq 2
test "$(wc -l < "$TRACE")" -eq 4
echo 'https://example.org/b' >raw/urls.txt
run
grep -q 'purge suspendue' raw/md/inventaire.txt
test -f "$page"
PURGE_MAX=100 run
test ! -e "$page"
test -e raw/md/local.md
# Une destination liée ne doit pas recevoir de fichier.
mv raw/md/web "$tmp/saved"
ln -s "$tmp/saved" raw/md/web
if FORCE=1 run; then exit 1; fi
test "$(wc -l < "$TRACE")" -eq 4
# Un appel avec deux dossiers n'hérite pas de la liste de la base.
mkdir other
echo 'test' >other/doc.txt
run other dst
test ! -e dst/web
test "$(wc -l < "$TRACE")" -eq 4
# Base uniquement web, puis disparition de la liste.
mv raw raw-old
mkdir raw
echo https://example.org/c >raw/urls.txt
run
test ! -s raw/md/inventaire.txt
WEB_JS=1 run
run
grep -q '^rendered: true$' raw/md/web/*.md
test "$(wc -l < "$TRACE")" -eq 6
WEB_JS=0 run
grep -q '^rendered: false$' raw/md/web/*.md
test "$(wc -l < "$TRACE")" -eq 7
mkdir raw/originals
mv raw/urls.txt choices.txt
run
grep -q 'liste absente' raw/md/inventaire.txt
test "$(find raw/md/web -name '*.md' | wc -l)" -eq 1
echo "web : liste, cache, erreurs, retrait et isolation vérifiés"
if [[ ${REAL_WEB:-} == 1 ]]; then
  PATH=${PATH#*:} uvx --quiet --python 3.12 --from crawl4ai==0.9.7 --with 'aiohttp>=3.12' python -I "$repo/tests/web_local.py"
fi

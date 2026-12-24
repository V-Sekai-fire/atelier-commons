#!/usr/bin/env bash
# documentation_server.sh <bundle> <work directory>: the editor's server with the documents beside a stand-in
# for the editor's build, compared with the server as it was before its last change. No network beyond the
# loopback, no token.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
bundle="$(cd "$1" && pwd -P)"
work="$2"
# The commit that gave the server the documents' paths, not its last change: a later change to a comment
# would leave nothing to compare.
changed="$(git -C "$root" log --reverse --format=%H -S"const documents=[" -- editor/deploy/web.mjs | head -1)"
for side in before after; do
	rm -rf "$work/server-$side"
	mkdir -p "$work/server-$side/deploy" "$work/server-$side/output/web/assets" "$work/server-$side/output/web/companion"
	cp "$root"/editor/deploy/*.mjs "$work/server-$side/deploy/"
	web="$work/server-$side/output/web"
	echo "<!doctype html><title>editor</title>" >"$web/index.html"
	echo "<!doctype html><title>the editor page</title>" >"$web/editor.html"
	echo "console.log('app')" >"$web/assets/app.js"
	echo '{"files":[]}' >"$web/companion/manifest.json"
	cp -rL "$bundle"/. "$web/"
	chmod -R u+w "$web"
done
git -C "$root" show "$changed^:editor/deploy/web.mjs" >"$work/server-before/deploy/web.mjs"
node "$here/documentation_server.mjs" "$work/server-before" "$work/server-after"

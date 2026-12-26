#!/usr/bin/env bash
# documentation_bundle.sh <bundle> <work directory>: the dry check of what the one deploy adds to the web
# editor's site. No network and no token. The bundle is the documents only, under their own paths; the
# editor's server answers a path with the file of that name and nothing else, so every rule here is about
# files. The planted controls each change a copy of the bundle and must be caught.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
bundle="$(cd "$1" && pwd -P)"
work="$2"
check=(python3 "$here/documentation_check.py")

inspect() {
	local site="$1" failed=0
	export DOCUMENTATION_SITE_ROOT="$site"
	# Only the three paths of the documents, and none that the editor's server names.
	if [ "$(ls "$site" | tr '\n' ' ')" != "commons documents style-guide " ]; then
		echo "the bundle's top level is not commons, documents, style-guide: $(ls "$site" | tr '\n' ' ')"
		failed=1
	fi
	# The editor's server answers a directory only under the paths it lists; the list is these three.
	if ! grep -qF "const documents=['style-guide','commons','documents']" "$root/editor/deploy/web.mjs"; then
		echo "the editor's server does not list the three paths of the documents"
		failed=1
	fi
	# The server refuses a link and a name that starts with a dot.
	if [ -n "$(find "$site" -type l -o -name '.*' -not -name '.' | head -1)" ]; then
		echo "the bundle holds a link or a dot file: $(find "$site" -type l -o -name '.*' -not -name '.' | head -3)"
		failed=1
	fi
	# Every file is one the build listed, with the bytes it listed.
	if ! (cd "$site" && sha256sum --quiet -c documents/manifest.txt); then
		echo "a file of the bundle is not as the build made it"
		failed=1
	fi
	local extra
	extra="$(cd "$site" && find . -type f ! -path ./documents/manifest.txt | sort | comm -23 - <(sed 's/^[0-9a-f]*  //' documents/manifest.txt | sort))"
	if [ -n "$extra" ]; then
		echo "the bundle holds a file the build did not list: $extra"
		failed=1
	fi
	for licence in documents/licences/Apache-2.0.txt documents/licences/design-system-MIT.txt documents/licences/OFL-IBM-Plex.txt \
		documents/licences/OFL-JetBrains-Mono.txt documents/licences/icons-ISC.txt documents/licences/thorvg-MIT.txt documents/licences/mascot-MIT.txt documents/licences/index.html \
		documents/mascot/fox.json documents/mascot/fox.svg; do
		if [ ! -s "$site/$licence" ]; then
			echo "a licence file or the mascot is missing: $licence"
			failed=1
		fi
	done
	for page in style-guide/index.html commons/index.html documents/index.html documents/glossary/index.html; do
		if ! grep -q "Edition of [0-9-]*" "$site/$page"; then
			echo "no edition line in $page"
			failed=1
		fi
	done
	if [ -e "$site/gates" ] || find "$site" -name 'documentation_names.txt' -o -name 'documentation_public_repositories.txt' | grep -q .; then
		echo "the list of names is in the bundle"
		failed=1
	fi
	# Each document set keeps to its own path; the landing page may link across them.
	"${check[@]}" links "$site/style-guide" served || failed=1
	"${check[@]}" links "$site/commons" served || failed=1
	# The glossary is under documents/ and may link to a page of the contract, which is there to be found.
	"${check[@]}" links "$site/documents/glossary" served || failed=1
	"${check[@]}" links "$site" served || failed=1
	for page in documents/index.html style-guide/404.html commons/404.html documents/404.html; do
		if [ ! -s "$site/$page" ]; then
			echo "the bundle has no $page"
			failed=1
		fi
	done
	"${check[@]}" names "$site" "$here/documentation_names.txt" || failed=1
	return $failed
}

echo "== the bundle"
inspect "$bundle"
status=$?

. "$here/side_by_side.sh"
control() { beside controlled "$@"; }
controlled() {
	local name="$1" log="$OWN/log"
	shift
	cp -rL "$bundle" "$OWN/copy"
	chmod -R u+w "$OWN/copy"
	(cd "$OWN/copy" && "$@")
	if inspect "$OWN/copy" >"$log" 2>&1; then
		echo "NOT CAUGHT  $name"
		return 1
	fi
	echo "caught  $name: $(grep -v '^[a-z]*: [0-9]\|finding(s)\|^==' "$log" | head -1 | cut -c1-120)"
}
echo "== planted controls"
control "a file of the private tree added to the bundle" bash -c 'echo "int secret = 1;" > commons/NetphysCore.h'
control "an editor route shadowed by the documents" bash -c 'echo "<p>x</p>" > editor.html'
control "a link of the guide that leaves its path" bash -c 'sed -i "s#</body>#<a href=\"../editor.html\">out</a></body>#" style-guide/pages.html && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
control "a link to the front of the site from a page of a set" bash -c 'sed -i "s#</body>#<a href=\"/\">front</a></body>#" style-guide/pages.html && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
control "a repository in a page that is not on the list of public ones" bash -c 'sed -i "s#</body>#<p>See V-Sekai/planted_private_thing.</p></body>#" commons/world.html && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
control "a link to a directory, which the server does not answer" bash -c 'sed -i "s#</body>#<a href=\"../commons/\">dir</a></body>#" documents/index.html && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
control "a card of the glossary that links to a heading the contract does not have" bash -c 'page=$(grep -l "term-card" documents/glossary/*.html | head -1) && sed -i "0,/commons\/[a-z_]*\.html#[a-z0-9-]*/s//commons\/world.html#a-planted-heading/" "$page" && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
control "a licence file removed" bash -c 'rm documents/licences/OFL-IBM-Plex.txt && (find . -type f ! -path ./documents/manifest.txt | sort | xargs sha256sum > documents/manifest.txt)'
together || status=1
exit $status

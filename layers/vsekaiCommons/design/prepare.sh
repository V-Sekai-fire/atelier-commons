#!/usr/bin/env bash
# prepare.sh: makes the Quarto book of this directory from its Markdown pages, as they are. The pages stay
# Markdown in the repository; layers/documentation/standard/render.sh runs this in its scratch copy.
#
# The reading order is the order of the entry lists: the list under "## Pages" of CORE.md, and where that
# list names PROTOCOL.md, the list of PROTOCOL.md after it. A page that no list names is put at the end and
# named on standard error. Each page becomes a .qmd of the same name with its links to other pages
# following; CORE.md becomes index.qmd, the first page of the book. core.json is not published, so a link
# to it becomes its name.
set -euo pipefail

entries() {
	sed -n 's/^- \[[^]]*\](\([A-Za-z0-9_]*\.md\)).*/\1/p' "$1"
}
order="CORE.md"
for page in $(entries CORE.md); do
	order="$order $page"
	if [ "$page" = PROTOCOL.md ]; then order="$order $(entries PROTOCOL.md | tr '\n' ' ')"; fi
done
for page in *.md; do
	case " $order " in *" $page "*) ;; *)
		echo "prepare.sh: no entry list names $page; it is put at the end" >&2
		order="$order $page"
		;;
	esac
done

chapters=""
seen=" "
for page in $order; do
	case "$seen" in *" $page "*) continue ;; esac
	seen="$seen$page "
	if [ ! -f "$page" ]; then
		echo "prepare.sh: an entry list names $page, which is not here" >&2
		exit 1
	fi
	name="${page%.md}.qmd"
	if [ "$page" = CORE.md ]; then name=index.qmd; fi
	# A link to a file outside this directory cannot be followed from a published page: it becomes the
	# words of the link and the path of the file.
	sed -e 's/\[`core\.json`\](core\.json)/`core.json`/g' \
		-e 's/\[\([^]]*\)\](\.\.\/\.\.\/\.\.\/\([^)]*\))/\1 (`\2` in the repository)/g' \
		-e 's/](CORE\.md\([)#]\)/](index.qmd\1/g' \
		-e 's/](\([A-Za-z0-9_]*\)\.md\([)#]\)/](\1.qmd\2/g' "$page" >"$name"
	chapters="$chapters    - $name"$'\n'
done

cat >_quarto.yml <<YAML
project:
  type: book
  output-dir: _book

book:
  title: "V-Sekai Commons"
  subtitle: "The core contract of the V-Sekai layers"
  chapters:
${chapters}    - sources_and_licences.qmd

filters:
  - docs-standard

source-project: layers/vsekaiCommons/design

format:
  docs-standard-html: default
  docs-standard-epub: default
  docs-standard-typst: default
YAML

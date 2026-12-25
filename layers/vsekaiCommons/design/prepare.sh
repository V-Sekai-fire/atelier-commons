#!/usr/bin/env bash
# prepare.sh: makes the Quarto book of this directory from its Markdown pages, as they are. The pages stay
# Markdown in the repository; layers/vsekaiCommons/documentation/standard/render.sh runs this in its scratch copy.
#
# The reading order is the order of the entry lists: the list under "## Pages" of CORE.md, and where that
# list names PROTOCOL.md, the list of PROTOCOL.md after it. A page that neither names follows the page
# that brings it; one that nothing brings is put at the end and named on standard error. Each page becomes
# a .qmd of the same name with its links to other pages following; CORE.md becomes index.qmd, the first page
# of the book. core.json is not published, so a link to it becomes its name. A generated list page (a name with
# _list_) is whole on the website and in the EPUB; in the PDF it is its title and one line that says where it is.
set -euo pipefail

entries() {
	sed -n 's/^- \[[^]]*\](\([A-Za-z0-9_]*\.md\)).*/\1/p' "$1"
}
order="CORE.md"
for page in $(entries CORE.md); do
	order="$order $page"
	if [ "$page" = PROTOCOL.md ]; then order="$order $(entries PROTOCOL.md | tr '\n' ' ')"; fi
done
# A page that neither list names goes after the page that brings it, with that page's other such pages in the
# order it names them. A page brings the pages its entry list names, and the pages it links to anywhere whose
# names start with its own (inventory.md brings inventory_parts.md). A page that nothing brings is put at
# the end and named on standard error.
links() {
	grep -o '](\([A-Za-z0-9_]*\.md\)[)#]' "$1" | sed 's/^](//; s/[)#]$//' | awk '!seen[$0]++' | grep "^${1%.md}_" || true
}
for named in entries links; do
	placed=1
	while [ "$placed" = 1 ]; do
		placed=0
		for parent in $order; do
			after="$parent"
			for page in $($named "$parent"); do
				case "$page" in "${parent%.md}"_*) own=1 ;; *) own=0 ;; esac
				case " $order " in *" $page "*)
					if [ "$own" = 1 ]; then after="$page"; fi
					continue
					;;
				esac
				if [ -f "$page" ]; then
					order="$(echo " $order " | sed "s/ $after / $after $page /")"
					after="$page"
					placed=1
				fi
			done
		done
	done
done
for page in *.md; do
	case " $order " in *" $page "*) ;; *)
		echo "prepare.sh: no entry list names $page; it is put at the end" >&2
		order="$order $page"
		;;
	esac
done

# A page keeps its addresses together at its end. The book is one text, where a name can stand for one address
# only, so each link gets its address where it is written.
here_links() {
	awk '
		/^\[[^]]+\]: / {
			at = index($0, "]: ")
			if (NR == FNR) address[tolower(substr($0, 2, at - 2))] = substr($0, at + 3)
			next
		}
		NR == FNR { next }
		/^```/ { fenced = !fenced }
		fenced { print; next }
		{
			out = ""
			rest = $0
			while (match(rest, /\[[^][]+\](\[[^][]*\])?/)) {
				found = substr(rest, RSTART, RLENGTH)
				after = substr(rest, RSTART + RLENGTH, 1)
				out = out substr(rest, 1, RSTART - 1)
				rest = substr(rest, RSTART + RLENGTH)
				words = substr(found, 2, index(found, "]") - 2)
				name = substr(found, index(found, "]") + 1)
				name = (name == "" || name == "[]") ? words : substr(name, 2, length(name) - 2)
				if (after != "(" && tolower(name) in address) found = "[" words "](" address[tolower(name)] ")"
				out = out found
			}
			print out rest
		}' "$1" "$1"
}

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
	# The title gets an identifier, so that a link to the whole page works inside the EPUB and the PDF too.
	# A link to a file outside this directory cannot be followed from a published page: it becomes the
	# words of the link and the path of the file.
	convert() {
		here_links "$1" | sed -e "1s/^# .*/& {#page-${name%.qmd}}/" \
			-e 's/\[`core\.json`\](core\.json)/`core.json`/g' \
			-e 's/\[\([^]]*\)\](\.\.\/\.\.\/\.\.\/\([^)]*\))/\1 (`\2` in the repository)/g' \
			-e 's/](CORE\.md\([)#]\)/](index.qmd\1/g' \
			-e 's/](\([A-Za-z0-9_]*\)\.md\([)#]\)/](\1.qmd\2/g'
	}
	case "$page" in
	*_list_*.md)
		# A generated list of many hundred rows is for the website and the EPUB. The PDF keeps the page's
		# title and says where the list is.
		{
			convert "$page" | sed -n '1p'
			printf '\n::: {.content-visible when-format="typst"}\n'
			printf 'This list is not in the PDF. It is on the website of these documents, at `/commons/%s`, and in the EPUB.\n' "${name%.qmd}.html"
			printf ':::\n\n::: {.content-visible unless-format="typst"}\n'
			convert "$page" | sed '1d'
			printf '\n:::\n'
		} >"$name"
		;;
	CORE.md)
		# The front page of the website offers the book as one file. The render puts both files beside it. They hold
		# the whole book themselves, so the line isn't in them.
		{
			convert "$page" | sed -n '1p'
			printf '\n::: {.content-visible when-format="html:js"}\n'
			printf 'The whole book is also one file: [PDF](V-Sekai-Commons.pdf) or [EPUB](V-Sekai-Commons.epub).\n'
			printf ':::\n'
			convert "$page" | sed '1d'
		} >"$name"
		;;
	*) convert "$page" >"$name" ;;
	esac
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

# A heading below the third level has no number: a number of four parts reads as an address.
number-depth: 3

filters:
  - docs-standard

source-project: layers/vsekaiCommons/design

format:
  docs-standard-html: default
  docs-standard-epub: default
  docs-standard-typst: default
YAML

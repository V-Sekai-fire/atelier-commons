#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: Apache-2.0
#
# render.sh <repository root> <project path> <output directory> [quarto arguments]
#
# Builds one document set. It copies the project, the standard, the licence files and the files that the
# project's sources.json lists into a scratch tree with the same paths, puts the standard where Quarto
# looks for an extension, and renders there, so the repository itself is not written to. The figures the
# render drew are copied to <output directory>/figures-generated.checks, and the Typst source of the PDF to
# <output directory>/typst-source.checks, for the checks. With ASSEMBLE_ONLY=1 it
# stops after the copy and prints the scratch tree, for a caller that changes a file before rendering.
# quarto must be on PATH. The render reads no network.
set -euo pipefail
root="$(cd "$1" && pwd)"
project="$2"
output="$(mkdir -p "$3" && cd "$3" && pwd)"
shift 3
tree="${RENDER_TREE:-$(mktemp -d "${TMPDIR:-/tmp}/documentation.XXXXXX")}"

copy() {
	mkdir -p "$tree/$(dirname "$1")"
	cp -r "$root/$1" "$tree/$1"
}
if [ ! -d "$tree/$project" ]; then
	copy "$project"
	copy layers/vsekaiCommons/documentation/standard
	for licence in LICENSE layers/vsekaiCommons/documentation/LICENSE; do
		if [ -f "$root/$licence" ]; then copy "$licence"; fi
	done
	# This repository takes its root licence from the upstream tree; the caller names that file.
	if [ ! -f "$tree/LICENSE" ] && [ -n "${ROOT_LICENSE:-}" ]; then cp "$ROOT_LICENSE" "$tree/LICENSE"; fi
	# The values of sources.json, without a JSON tool: one "alias": "path" pair to a line.
	sed -n 's/^[[:space:]]*"[^"]*":[[:space:]]*"\([^"]*\)",\{0,1\}[[:space:]]*$/\1/p' "$root/$project/sources.json" |
		while read -r source; do
			if [ ! -e "$tree/$source" ]; then copy "$source"; fi
		done
	chmod -R u+w "$tree"
	rm -rf "$tree/$project/_extensions" "$tree/$project/.quarto" "$tree/$project/_book"
	mkdir -p "$tree/$project/_extensions"
	cp -r "$tree/layers/vsekaiCommons/documentation/standard" "$tree/$project/_extensions/docs-standard"
fi
if [ "${ASSEMBLE_ONLY:-0}" = 1 ]; then
	echo "$tree"
	exit 0
fi
cd "$tree/$project"
export HOME="${HOME:-$tree}"
# A project whose pages are plain Markdown makes its Quarto pages here, in the scratch tree.
if [ -f prepare.sh ]; then bash prepare.sh; fi
quarto render "$@" --output-dir "$output"
# Quarto links the title of a book to its directory. A server that answers a path only with the file of
# that name gives nothing for a directory, so the link names the first page.
find "$output" -name '*.html' -exec sed -i 's#href="\./"#href="./index.html"#g' {} +
# The source that Typst made the PDF from holds each name whole, where the PDF breaks it over lines.
if ls ./*.typ >/dev/null 2>&1; then
	rm -rf "$output/typst-source.checks"
	mkdir -p "$output/typst-source.checks"
	cp ./*.typ "$output/typst-source.checks/"
fi
if [ -d figures-generated ]; then
	rm -rf "$output/figures-generated.checks"
	cp -r figures-generated "$output/figures-generated.checks"
fi

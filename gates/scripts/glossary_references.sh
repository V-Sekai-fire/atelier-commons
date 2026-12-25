#!/usr/bin/env bash
# glossary_references.sh <work directory>: the references of the glossary against the record of what was
# checked, then the planted controls. Each control changes a copy of the glossary or of the record and must be
# caught. No network: glossary_references.py resolve is what reads it, before a deploy.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
glossary="$root/layers/vsekaiCommons/documentation/glossary"
work="$1"
python3 "$here/glossary_references.py" check "$glossary"
status=$?

# control <name> <words of the finding> <python that changes terms, the text of CITATION.cff and the record>
control() {
	local name="$1" words="$2" change="$3"
	rm -rf "$work/references-control"
	mkdir -p "$work/references-control"
	cp "$glossary"/terms.json "$glossary"/CITATION.cff "$glossary"/references.json "$work/references-control/"
	cp "$here/glossary_references.tsv" "$work/references-control/record.tsv"
	python3 - "$work/references-control" "$change" <<'PYTHON'
import json
import sys
from pathlib import Path

directory = Path(sys.argv[1])
terms = json.loads((directory / "terms.json").read_text(encoding="utf-8"))
citation = (directory / "CITATION.cff").read_text(encoding="utf-8")
record = (directory / "record.tsv").read_text(encoding="utf-8").splitlines(keepends=True)
scope = {"terms": terms, "citation": citation, "record": record}
exec(sys.argv[2], scope)
(directory / "terms.json").write_text(json.dumps(scope["terms"], indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
(directory / "CITATION.cff").write_text(scope["citation"], encoding="utf-8")
(directory / "record.tsv").write_text("".join(scope["record"]), encoding="utf-8")
PYTHON
	if GLOSSARY_REFERENCES="$work/references-control/record.tsv" python3 "$here/glossary_references.py" check "$work/references-control" >"$work/references-control.log" 2>&1; then
		echo "NOT CAUGHT  $name"
		status=1
	elif ! grep -q "$words" "$work/references-control.log"; then
		echo "NOT CAUGHT  $name: it failed for another reason: $(grep FAIL "$work/references-control.log" | head -1)"
		status=1
	else
		echo "caught  $name: $(grep "$words" "$work/references-control.log" | head -1 | cut -c7-140)"
	fi
}
echo "== planted controls"
control "a DOI that was never checked" "not checked, run resolve: doi:" \
	'record[:] = [line for line in record if not line.startswith("doi:10.17487/RFC9000")]'
control "a reference whose title was changed after it was checked" "the title changed after it was checked" \
	'citation = citation.replace("title: \"The WebSocket Protocol\"", "title: \"The WebSocket Protocol, a planted change\"")'
control "a card with no anchor" "has no anchor" \
	'del terms["terms"][0]["anchor"]'
control "a card whose anchor has no DOI" "has no DOI" \
	'terms["terms"][0]["anchor"] = "V-Sekai Commons"'
control "a card that names a reference the list does not have" "is not in the list" \
	'terms["terms"][0]["references"].append("A planted work that the list does not have")'
exit $status

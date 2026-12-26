#!/usr/bin/env python3
"""glossary_references.py -- the references of the glossary, and the record that each one was checked.

    glossary_references.py resolve [glossary directory]   reads the network, without a sign-in
    glossary_references.py check [glossary directory]     reads no network; the gate runs this
    glossary_references.py write [glossary directory]     writes references.json again from what is recorded

The references are the `references:` list of the glossary's CITATION.cff. A card of terms.json names a
reference by its title. A work is found by its DOI where it has one, and else by an address or an ISBN.

`resolve` asks doi.org for the record of each DOI and compares the title of the record with the title here;
it asks each address for an answer; it checks the check digit of each ISBN. It writes one line for each to
glossary_references.tsv (the record), and then references.json, which the pages read: the same entries in
the form a card shows, each with the date it was checked.

`check` fails when a reference has no line of the record, when its title is not the one that was checked,
when references.json is not what the two files give, when a card names a reference that is not in the list,
when a card has no anchor or its anchor has no DOI, and when a reference is on no card. The anchor of a card is
the one work with a DOI that holds the term to the published record.

The record is gates/scripts/glossary_references.tsv, or the file GLOSSARY_REFERENCES names.
"""

import datetime
import html
import json
import os
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
GLOSSARY = ROOT / "layers/vsekaiCommons/documentation/glossary"
RECORD = Path(os.environ.get("GLOSSARY_REFERENCES") or HERE / "glossary_references.tsv")
HEAD = (
    "# What glossary_references.py resolve found for each reference of the glossary's CITATION.cff: the identifier,\n"
    "# the date it was asked, the title here on that date, and what answered. Do not write a line by hand.\n"
)
AGENT = {"User-Agent": "reference-check"}


# ---- the citation file ---------------------------------------------------------------------------------


def scalar(text):
    text = text.strip()
    if text.startswith('"'):
        return json.loads(text)
    if re.fullmatch(r"-?\d+", text):
        return int(text)
    return text


def parse(lines, at, indent):
    """A mapping or a sequence of the part of YAML that the citation file is written in: two spaces a level,
    a string in double quotes, a whole number or a bare word. Returns the value and the next line."""
    if lines[at].lstrip().startswith("- "):
        out = []
        while at < len(lines) and lines[at].startswith(" " * indent + "- "):
            lines[at] = " " * (indent + 2) + lines[at][indent + 2 :]
            value, at = parse(lines, at, indent + 2)
            out.append(value)
        return out, at
    out = {}
    while (
        at < len(lines)
        and lines[at].startswith(" " * indent)
        and lines[at][indent] not in " -"
    ):
        key, _, rest = lines[at].strip().partition(":")
        if rest.strip():
            out[key] = scalar(rest)
            at += 1
        else:
            out[key], at = parse(lines, at + 1, indent + 2)
    return out, at


def references(glossary):
    text = (glossary / "CITATION.cff").read_text(encoding="utf-8")
    lines = [
        line
        for line in text.split("\n")
        if line.strip() and not line.lstrip().startswith("#")
    ]
    start = lines.index("references:")
    found, end = parse(lines, start + 1, 2)
    if end != len(lines):
        sys.exit(
            f"CITATION.cff: the line after the references is not read: {lines[end]!r}"
        )
    return found


def identifier(reference):
    """How a reference is found: its DOI, else its address, else its ISBN."""
    if reference.get("doi"):
        return "doi:" + reference["doi"]
    for key in ("url", "repository-code"):
        if reference.get(key):
            return "uri:" + reference[key]
    if reference.get("isbn"):
        return "isbn:" + reference["isbn"]
    return None


def people(reference):
    names = []
    for author in reference.get("authors", []):
        if author.get("name"):
            names.append(author["name"])
        else:
            names.append(
                (
                    author.get("given-names", "") + " " + author.get("family-names", "")
                ).strip()
            )
    if len(names) > 4:
        return names[0] + " and others"
    return ", ".join(names)


def container(reference):
    for key in ("conference", "publisher", "institution"):
        if reference.get(key):
            return reference[key]["name"]
    return reference.get("journal") or reference.get("number")


def record():
    rows = {}
    if RECORD.exists():
        for line in RECORD.read_text(encoding="utf-8").splitlines():
            if line and not line.startswith("#"):
                key, date, title, answer = (line.split("\t") + [""] * 4)[:4]
                rows[key] = {"date": date, "title": title, "answer": answer}
    return rows


def shown(glossary, rows):
    """references.json: each reference as a card shows it."""
    out = []
    for reference in references(glossary):
        key = identifier(reference)
        entry = {"title": reference["title"]}
        if people(reference):
            entry["authors"] = people(reference)
        if container(reference):
            entry["container"] = container(reference)
        if reference.get("year"):
            entry["year"] = reference["year"]
        kind, _, value = (key or ":").partition(":")
        if kind == "uri":
            entry["url"] = value
        elif kind:
            entry[kind] = value
        entry["checked"] = rows.get(key, {}).get("date", "")
        out.append(entry)
    return json.dumps(out, indent=2, ensure_ascii=False) + "\n"


# ---- asking ----------------------------------------------------------------------------------------------


def squeeze(text):
    return re.sub(r"[^a-z0-9]", "", text.lower())


def fetch(address, accept=None):
    headers = dict(AGENT, **({"Accept": accept} if accept else {}))
    request = urllib.request.Request(address, headers=headers)
    with urllib.request.urlopen(request, timeout=40) as answer:
        return answer.status, answer.read()


def isbn_holds(isbn):
    digits = [
        character for character in isbn if character.isdigit() or character in "xX"
    ]
    if len(digits) == 10:
        total = sum(
            (10 - index) * (10 if digit in "xX" else int(digit))
            for index, digit in enumerate(digits)
        )
        return total % 11 == 0
    if len(digits) == 13:
        return (
            sum(
                (1 if index % 2 == 0 else 3) * int(digit)
                for index, digit in enumerate(digits)
            )
            % 10
            == 0
        )
    return False


def ask(reference):
    """What answers for a reference, or raises with why nothing does."""
    key = identifier(reference)
    kind, _, value = key.partition(":")
    if kind == "doi":
        _, body = fetch(
            "https://doi.org/" + value, "application/vnd.citationstyles.csl+json"
        )
        title = json.loads(body).get("title") or ""
        title = title[0] if isinstance(title, list) else title
        title = re.sub(r"<[^>]+>", "", html.unescape(title))
        here, there = squeeze(reference["title"]), squeeze(title)
        # A record may hold the title without its part after the colon or the question mark.
        if not there or not (here.startswith(there) or there.startswith(here)):
            raise ValueError(f"the record of the DOI has another title: {title!r}")
        return "the record's title: " + title
    if kind == "uri":
        status, _ = fetch(value)
        if status != 200:
            raise ValueError(f"the address answered {status}")
        return "answered 200"
    if not isbn_holds(value):
        raise ValueError("the check digit of the ISBN is wrong")
    return "the check digit holds"


def resolve(glossary):
    today = datetime.date.today().isoformat()
    rows, old, failed = {}, record(), 0
    for reference in references(glossary):
        key = identifier(reference)
        if not key:
            print(f"NO IDENTIFIER  {reference['title']}")
            failed += 1
            continue
        try:
            answer = ask(reference)
        except (
            ValueError,
            OSError,
            urllib.error.URLError,
            json.JSONDecodeError,
        ) as error:
            print(f"NOT CHECKED  {key}: {error}")
            failed += 1
            continue
        before = old.get(key)
        # A line that still holds keeps its date, so a second run on another day changes nothing.
        same = (
            before
            and before["title"] == reference["title"]
            and before["answer"] == answer
        )
        rows[key] = {
            "date": before["date"] if same else today,
            "title": reference["title"],
            "answer": answer,
        }
        print(f"checked  {key}")
    body = "".join(
        f"{key}\t{row['date']}\t{row['title']}\t{row['answer']}\n"
        for key, row in sorted(rows.items())
    )
    RECORD.write_text(HEAD + body, encoding="utf-8", newline="\n")
    (glossary / "references.json").write_text(
        shown(glossary, rows), encoding="utf-8", newline="\n"
    )
    print(f"{len(rows)} references checked, {failed} not")
    return 1 if failed else 0


def check(glossary):
    findings, rows = [], record()
    listed = references(glossary)
    titles = [reference["title"] for reference in listed]
    for title in sorted({title for title in titles if titles.count(title) > 1}):
        findings.append(f"the title is in the list twice: {title}")
    for reference in listed:
        key = identifier(reference)
        if not key:
            findings.append(f"no DOI, no address and no ISBN: {reference['title']}")
        elif key not in rows:
            findings.append(f"not checked, run resolve: {key}")
        elif rows[key]["title"] != reference["title"]:
            findings.append(
                f"the title changed after it was checked: {key}: {reference['title']}"
            )
    kept = glossary / "references.json"
    if not kept.exists() or kept.read_text(encoding="utf-8") != shown(glossary, rows):
        findings.append(
            "references.json is not what CITATION.cff and the record give; run write"
        )
    used = set()
    for term in json.loads((glossary / "terms.json").read_text(encoding="utf-8"))[
        "terms"
    ]:
        names = list(term.get("references") or [])
        # The anchor of a card is the work that holds the term to the published record: it has a DOI.
        anchor = term.get("anchor")
        if not anchor:
            findings.append(f"the card {term['id']} has no anchor")
        else:
            names.append(anchor)
            if not any(
                reference["title"] == anchor and reference.get("doi")
                for reference in listed
            ):
                findings.append(
                    f"the anchor of the card {term['id']} has no DOI: {anchor}"
                )
        for name in names:
            used.add(name)
            if name not in titles:
                findings.append(
                    f"the card {term['id']} names a reference that is not in the list: {name}"
                )
    for title in titles:
        if title not in used:
            findings.append(f"on no card: {title}")
    kinds = [(identifier(reference) or ":").split(":")[0] for reference in listed]
    print(
        f"references: {len(listed)} ({kinds.count('doi')} by DOI, {kinds.count('uri')} by address, {kinds.count('isbn')} by ISBN)"
    )
    for finding in findings:
        print("FAIL  " + finding)
    return 1 if findings else 0


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in ("resolve", "check", "write"):
        sys.exit(__doc__)
    directory = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else GLOSSARY
    if sys.argv[1] == "write":
        (directory / "references.json").write_text(
            shown(directory, record()), encoding="utf-8", newline="\n"
        )
        sys.exit(0)
    sys.exit(resolve(directory) if sys.argv[1] == "resolve" else check(directory))

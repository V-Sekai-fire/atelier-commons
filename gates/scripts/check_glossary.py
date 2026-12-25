#!/usr/bin/env python3
"""check_glossary.py -- the terms of the glossary against the tree, and the planted controls of this check.

    check_glossary.py [glossary directory]

A card of the glossary says where its code is and which page of the contract has the full text. This check
reads the terms file and fails when a card says something the tree does not hold:

- a path of `where` that is not in the tree, a card of a built thing with no path, a card of a thing that is
  not here with a path;
- a page, or a heading of a page, that the contract does not have;
- a gate that `gates/` does not have, a card that is built and gated with no gate named;
- a related card that does not exist, a group that does not exist;
- a card with no code, with the code of another card, or with a code that is not under its cluster; a cluster
  that is not under its group, a group that is not under a realm, a level with no one-sentence summary, a
  cluster with no card. A code has four levels, each coarser than the next: realm, group, cluster, card;
- a card with no figure, with a figure of the wrong kind for its state, or with a label that is too long;
- a card with no one-sentence summary, no How or no Why, or with more sentences than a card has room for;
- a face that its state cannot have: foil and rare are for what is built with a gate or a recorded result,
  and a design without code or a thing that is not here is blank;
- a page of the contract's two lists of pages that no card points to, unless it is a record and not a subject.

Then it plants each fault in a copy of the terms and fails if a fault is not caught. It reads no network.
The references and the anchors are checked by glossary_references.py.
"""

import copy
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
GLOSSARY = ROOT / "layers/vsekaiCommons/documentation/glossary"
DESIGN = ROOT / "layers/vsekaiCommons/design"

STATES = {
    "built-and-gated",
    "built",
    "designed",
    "tried-once",
    "parked",
    "removed",
    "rejected",
    "missing",
}
ABSENT = {"parked", "removed", "rejected", "missing"}
FACES = {"foil", "rare", "common", "blank"}
# A face above common is a claim about quality, so it needs code that was run: a gate or a recorded result.
PROVED = {"built-and-gated", "tried-once"}
TEMPLATES = {
    "flow": (2, 4),
    "pair": (2, 2),
    "stack": (2, 4),
    "rings": (2, 4),
    "absent": (1, 2),
}
LABEL_CHARACTERS = 16
SUMMARY_WORDS = 30
# The pages of the contract's lists that are records, lists or front pages and not a subject a card explains.
RECORDS = re.compile(
    r"^(CORE|PROTOCOL|changelog|limits|design_notes|where_the_work_stands|innovations.*|prior_art.*)\.md$"
)


def headings(page):
    """The titles of a page's headings, and the title of the page itself."""
    found, title, fenced = set(), None, False
    for line in page.read_text(encoding="utf-8").splitlines():
        if line.startswith("```"):
            fenced = not fenced
        match = None if fenced else re.match(r"^(#{1,6})\s+(.*?)\s*$", line)
        if match:
            found.add(match.group(2))
            if len(match.group(1)) == 1 and title is None:
                title = match.group(2)
    return found, title


def sentences(text):
    """How many sentences a text has: an end mark, a space, then a capital letter or a digit starts the next."""
    return 1 + len(re.findall(r"[.!?][\"')]?\s+(?=[A-Z0-9\"(])", text.strip()))


def listed_pages():
    pages = set()
    for front in ("CORE.md", "PROTOCOL.md"):
        pages |= set(
            re.findall(
                r"^- \[[^\]]*\]\(([A-Za-z0-9_]+\.md)\)",
                (DESIGN / front).read_text(encoding="utf-8"),
                re.M,
            )
        )
    return pages


def place(findings, who, where, what):
    """A page of the contract and a heading of it, or nothing for the whole page."""
    if not isinstance(where, dict) or not where.get("file"):
        findings.append(f"{who}: no {what}")
        return
    page = DESIGN / where["file"]
    if not page.is_file():
        findings.append(f"{who}: the contract has no page {where['file']}")
        return
    found, title = headings(page)
    heading = where.get("heading")
    if heading is None:
        return
    if heading == title:
        findings.append(
            f"{who}: '{heading}' is the title of {where['file']}; a card that means the whole page gives no heading"
        )
    elif heading not in found:
        findings.append(f"{who}: {where['file']} has no heading '{heading}'")


def check(data):
    findings = []
    groups = {group["id"] for group in data["groups"]}
    identifiers = [term.get("id") for term in data["terms"]]
    for identifier in sorted(
        {i for i in identifiers if identifiers.count(i) > 1}, key=str
    ):
        findings.append(f"{identifier}: the identifier is on two cards")
    pointed = set()
    codes = [term.get("code") for term in data["terms"]]
    realms = {realm.get("code") for realm in data.get("realms", [])}
    group_codes = {group["id"]: str(group.get("code")) for group in data["groups"]}
    clusters = {cluster.get("code"): cluster for cluster in data.get("clusters", [])}
    for level, entries in (
        ("realm", data.get("realms", [])),
        ("group", data["groups"]),
        ("cluster", data.get("clusters", [])),
    ):
        for entry in entries:
            name = f"the {level} {entry.get('code')}"
            if (
                not entry.get("title")
                or not entry.get("summary")
                or sentences(entry.get("summary") or "") > 1
            ):
                findings.append(
                    f"{name}: a level has a title and a summary of one sentence"
                )
    for group in data["groups"]:
        if group_codes[group["id"]].rpartition(".")[0] not in realms:
            findings.append(
                f"the group {group['id']}: its code {group.get('code')} is under no realm"
            )
    for code, cluster in clusters.items():
        if str(code).rpartition(".")[0] != group_codes.get(cluster.get("group")):
            findings.append(
                f"the cluster {code}: its code is not under its group {cluster.get('group')}"
            )
        if not any(term.get("cluster") == code for term in data["terms"]):
            findings.append(f"the cluster {code}: no card")
    for term in data["terms"]:
        who = str(term.get("id"))
        # One card has one code: the number of its group, a full stop, and two digits.
        code = term.get("code")
        cluster = clusters.get(term.get("cluster"))
        if not isinstance(code, str) or not re.fullmatch(r"\d\.\d\.\d-\d\d", code):
            findings.append(
                f"{who}: no code; a code is realm, group and cluster with full stops between, a hyphen and two digits"
            )
        elif codes.count(code) > 1:
            findings.append(f"{who}: the code {code} is on two cards")
        elif not cluster or code.rpartition("-")[0] != term.get("cluster"):
            findings.append(
                f"{who}: the code {code} is not under its cluster {term.get('cluster')}"
            )
        elif cluster.get("group") != term.get("group"):
            findings.append(
                f"{who}: its cluster {term.get('cluster')} is of another group"
            )
        if not re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", who):
            findings.append(
                f"{who}: an identifier is lower-case words joined by hyphens"
            )
        if term.get("group") not in groups:
            findings.append(f"{who}: no such group: {term.get('group')}")
        state, face = term.get("state"), term.get("rarity")
        if state not in STATES:
            findings.append(f"{who}: no such state: {state}")
            continue
        if face not in FACES:
            findings.append(f"{who}: no such face: {face}")
        for field in ("title", "summary", "how", "why", "rarity_ground"):
            if not isinstance(term.get(field), str) or not term[field].strip():
                findings.append(f"{who}: no {field}")
        summary = term.get("summary") or ""
        if sentences(summary) > 1 or len(summary.split()) > SUMMARY_WORDS:
            findings.append(
                f"{who}: the summary is one sentence of at most {SUMMARY_WORDS} words"
            )
        for field in ("how", "why"):
            if sentences(term.get(field) or "") > 2:
                findings.append(f"{who}: '{field}' has more than two sentences")
        # Where the code is.
        paths = term.get("where")
        if not isinstance(paths, list):
            findings.append(f"{who}: 'where' is a list of paths")
            paths = []
        if state in ABSENT and paths:
            findings.append(
                f"{who}: a thing that is {state} has no code here, and the card names {paths[0]}"
            )
        if state not in ABSENT and not paths:
            findings.append(
                f"{who}: a card of a thing that is {state} names where it is"
            )
        for path in paths:
            if not (ROOT / path).exists():
                findings.append(f"{who}: the tree has no {path}")
        # The gate.
        gate = term.get("gate")
        if state == "built-and-gated" and not gate:
            findings.append(f"{who}: built and gated, and no gate is named")
        if gate and state != "built-and-gated":
            findings.append(f"{who}: a gate is named, and the state is {state}")
        if gate and not (ROOT / "gates" / f"{gate}.sh").is_file():
            findings.append(f"{who}: gates/ has no {gate}.sh")
        # The contract.
        place(findings, who, term.get("page"), "page of the contract")
        if isinstance(term.get("page"), dict):
            pointed.add(term["page"].get("file"))
        if state in ABSENT:
            if not term.get("reason"):
                findings.append(f"{who}: a thing that is {state} says why in 'reason'")
            recorded = term.get("recorded") or {}
            if recorded.get("file"):
                place(findings, who, recorded, "record")
            elif recorded.get("heading") != "this glossary only":
                findings.append(
                    f"{who}: 'recorded' names a page of the contract, or says 'this glossary only'"
                )
        for other in term.get("related") or []:
            if other not in identifiers:
                findings.append(
                    f"{who}: related to a card that does not exist: {other}"
                )
        # The figure. Every card has one.
        figure = term.get("figure")
        if not isinstance(figure, dict) or figure.get("template") not in TEMPLATES:
            findings.append(
                f"{who}: no figure; every card has one of: {', '.join(sorted(TEMPLATES))}"
            )
        else:
            least, most = TEMPLATES[figure["template"]]
            labels = figure.get("labels") or []
            if not least <= len(labels) <= most:
                findings.append(
                    f"{who}: a figure '{figure['template']}' takes {least} to {most} labels"
                )
            for label in labels + (
                [figure["between"]] if figure.get("between") else []
            ):
                if not label or len(label) > LABEL_CHARACTERS or label != label.upper():
                    findings.append(
                        f"{who}: a label is upper case and at most {LABEL_CHARACTERS} characters: {label!r}"
                    )
            if figure["template"] == "pair" and not figure.get("between"):
                findings.append(
                    f"{who}: a figure 'pair' says what passes between its two parties"
                )
            if (figure["template"] == "absent") != (state in ABSENT):
                findings.append(
                    f"{who}: the figure 'absent' is for a thing that is not here, and only for that"
                )
        # The face.
        if face in ("foil", "rare") and state not in PROVED:
            findings.append(
                f"{who}: {face} is for what is built with a gate or a recorded result, and the state is {state}"
            )
        if face != "blank" and (state in ABSENT or state == "designed"):
            findings.append(
                f"{who}: nothing is built to rate, so the face is blank, not {face}"
            )
        if face == "blank" and state not in ABSENT and state != "designed":
            findings.append(
                f"{who}: the state is {state}, so there is something to rate and the face is not blank"
            )
    for page in sorted(listed_pages() - pointed):
        if not RECORDS.match(page):
            findings.append(f"no card points to the contract's page {page}")
    return findings


def first(data, **wanted):
    """The first card with these values."""
    return next(
        term
        for term in data["terms"]
        if all(term.get(key) == value for key, value in wanted.items())
    )


def plant_path(data):
    first(data, state="built-and-gated")["where"].append(
        "fdbserver/netphys/PlantedNoSuchFile.h"
    )


def plant_heading(data):
    first(data, state="built-and-gated")["page"][
        "heading"
    ] = "A planted heading that no page has"


def plant_stub_with_code(data):
    first(data, state="rejected")["where"] = ["flake.nix"]


def plant_no_figure(data):
    del first(data, state="built")["figure"]


def plant_no_how(data):
    first(data, state="designed")["how"] = ""


def plant_long_why(data):
    first(data, state="built")[
        "why"
    ] = "One sentence. A second sentence. A third sentence."


def plant_foil_unproved(data):
    first(data, state="designed")["rarity"] = "foil"


def plant_related(data):
    first(data, state="built")["related"] = ["a-planted-card-that-does-not-exist"]


def plant_gate(data):
    first(data, state="built-and-gated")["gate"] = "a-planted-gate-that-does-not-exist"


def plant_code(data):
    data["terms"][1]["code"] = data["terms"][0]["code"]


def plant_cluster(data):
    data["terms"][0]["cluster"] = data["clusters"][-1]["code"]


def plant_level(data):
    data["clusters"][0]["summary"] = ""


def plant_long_label(data):
    first(data, state="built")["figure"]["labels"][
        0
    ] = "A PLANTED LABEL THAT IS FAR TOO LONG"


CONTROLS = [
    ("a path that is not in the tree", plant_path, "the tree has no"),
    ("a heading that is not on the page", plant_heading, "has no heading"),
    (
        "a thing that is not here and names code",
        plant_stub_with_code,
        "has no code here",
    ),
    ("a card with no figure", plant_no_figure, "no figure"),
    ("a card with no How", plant_no_how, "no how"),
    ("a Why of three sentences", plant_long_why, "more than two sentences"),
    (
        "a design without code with a foil face",
        plant_foil_unproved,
        "foil is for what is built",
    ),
    ("a related card that does not exist", plant_related, "does not exist"),
    ("a gate that gates/ does not have", plant_gate, "gates/ has no"),
    ("a label too long for a figure", plant_long_label, "a label is upper case"),
    ("two cards with one code", plant_code, "is on two cards"),
    (
        "a card whose code is not under its cluster",
        plant_cluster,
        "is not under its cluster",
    ),
    ("a cluster with no summary", plant_level, "a level has a title"),
]

if __name__ == "__main__":
    directory = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else GLOSSARY
    terms = json.loads((directory / "terms.json").read_text(encoding="utf-8"))
    found = check(terms)
    for finding in found:
        print("FAIL  " + finding)
    by_state = {}
    for card in terms["terms"]:
        by_state[card.get("state")] = by_state.get(card.get("state"), 0) + 1
    print(
        f"glossary: {len(terms['terms'])} cards in {len(terms['groups'])} groups: "
        + ", ".join(
            f"{count} {state}" for state, count in sorted(by_state.items(), key=str)
        )
    )
    missed = 0
    if not found:
        for name, plant, words in CONTROLS:
            planted = copy.deepcopy(terms)
            plant(planted)
            caught = [finding for finding in check(planted) if words in finding]
            if caught:
                print(f"caught  {name}: {caught[0]}")
            else:
                print(f"NOT CAUGHT  {name}")
                missed += 1
    sys.exit(1 if found or missed else 0)

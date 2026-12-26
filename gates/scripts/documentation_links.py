#!/usr/bin/env python3
"""documentation_links.py <command> [options]: the web links of the inventory and of the prior-art pages.

  resolve <clones directory>   reads the network. Finds where a reader can open each thing the pages name, writes
                               documentation_links.tsv beside this file, and marks up the pages from it
  refresh [design directory]   after a rebase or a change to a linked file. No network, some seconds. Marks a link
                               "same" or "earlier" again from the recorded blobs, looks a new file or folder up in
                               the recorded list of the public repository, documentation_links_continued.tsv, and
                               writes the record and the pages. Exits 1, and writes nothing, if a page names
                               something new that only resolve can look for
  check [design directory]     the gate. No network. A page must be what refresh makes of it, a link that says
                               "same" must have the blob of the file in this tree, and a line must hold its symbol
  verify <clones directory>    reads the network. Every recorded link must answer without a sign-in with the
                               recorded contents. Run it before a deploy

A page is written with the plain code text of a name; this program puts brackets round it and the address at the
end of the page, so the Markdown stays readable. This repository is not public, so a path of it is linked only
where the same file can be opened in a public one:

  same       byte for byte the file here, in the public repository that this tree continues
  earlier    there too, with other contents: the page says "earlier version" beside it
  carried    byte for byte in another public repository, named in the link's title
  absent     nowhere public: the path stays as code text

A link to a file or a folder names a full commit, never a branch, so it can't change under the text.
"""
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
DESIGN = ROOT / "layers/vsekaiCommons/design"
DATA = Path(os.environ.get("DOCUMENTATION_LINKS") or HERE / "documentation_links.tsv")
CONTINUED_FILES = HERE / "documentation_links_continued.tsv"
HOMES = HERE / "documentation_third_party_homes.tsv"
PUBLIC = HERE / "documentation_public_repositories.txt"
REFERENCES = Path(
    os.environ.get("GLOSSARY_REFERENCES") or HERE / "glossary_references.tsv"
)

HOST = "https://github.com/"
CONTINUED = "V-Sekai-fire/datasource-commons"
UPSTREAM = "apple/foundationdb"
# The repositories that files of this tree were carried from, as prior_art.md and the files' own notices say.
CARRIED_FROM = [
    "V-Sekai-fire/interactor-avbd-guest",
    "V-Sekai-fire/interactor-lean-guest",
    "V-Sekai-fire/hidama-cube-sandbox",
    "V-Sekai-fire/godot-vrm",
    "V-Sekai-fire/hidama-netphysd",
    "V-Sekai-fire/hidama-island",
    "V-Sekai-fire/hidama-logic-store",
    "V-Sekai-fire/hidama-flowrv",
    "V-Sekai-fire/hidama-wt",
    "V-Sekai-fire/contract-entity-packet",
    "V-Sekai-fire/contract-guest-common-guest",
    "V-Sekai-fire/hidama-logic-language",
    "V-Sekai-fire/anime-atelier",
]
READ_UNTIL = "2026-12-24T00:00:00Z"  # the prior-art pages were read on the day before
MARK = " (earlier version)"
REFRESH = "python3 gates/scripts/documentation_links.py refresh"
STATES = [
    "built and gated",
    "built and ungated",
    "model or proof only",
    "experiment with a recorded result",
    "parked",
    "removed",
    "decided not built",
]
PLACES = {
    "states": "innovations.md#how-to-read-an-entry",
    "gates": "innovations_tooling.md#every-gate",
    "plan": "CORE.md#countermeasures-and-plan",
}
COLUMNS = ["key", "kind", "url", "blob", "line"]


def lines_of(path):
    return [
        line
        for line in path.read_text().splitlines()
        if line.strip() and not line.startswith("#")
    ]


def git(*arguments, where=ROOT):
    return subprocess.run(
        ["git", "-c", "credential.helper=", *arguments],
        cwd=where,
        capture_output=True,
        text=True,
        check=False,
        env=dict(os.environ, GIT_TERMINAL_PROMPT="0"),
    )


def tree(where, commit="HEAD"):
    """path -> identifier of every file and folder of a commit."""
    entries = {}
    for line in git("ls-tree", "-r", "-t", commit, where=where).stdout.splitlines():
        meta, path = line.split("\t", 1)
        entries[path] = meta.split()[2]
    return entries


def blob_of(path):
    data = path.read_bytes()
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def address(repository, commit, path, folder):
    return f"{HOST}{repository}/{'tree' if folder else 'blob'}/{commit}/{quote(path)}"


def quote(path):
    return urllib.parse.quote(path, safe="/")


def definition_line(text, symbol):
    """The line that defines a symbol, or the only line of code that names it; 0 if neither."""
    name = re.escape(symbol.split("::")[-1].split(".")[-1])
    word = re.compile(r"(?<![\w])" + name + r"(?![\w])")
    rows = text.splitlines()
    hits = [number for number, row in enumerate(rows, 1) if word.search(row)]
    kinds = (
        r"^\s*(?:(?:private|protected|noncomputable|partial|@\[[^\]]*\])\s+)*(?:def|theorem|lemma|structure|inductive|abbrev|class|func|fn|function|instance)\s+(?:[\w.]+\.)?"
        + name
        + r"(?![\w])",
        r"^\s*(?:template\s*<.*>\s*)?(?:struct|class|enum(?:\s+class)?|union|namespace)\s+"
        + name
        + r"(?![\w])(?!.*;\s*$)",
        r"^\s*#\s*define\s+" + name + r"(?![\w])",
        r"^\s*(?!return\b|co_return\b|co_await\b|else\b|throw\b|//|\*)[\w:<>,&*\s\[\]]+[\s&*]"
        + name
        + r"\s*\([^;]*$",
        r"^\s*(?:static\s+|inline\s+|constexpr\s+|const\s+)+[\w:<>,&*\s]+\s"
        + name
        + r"\s*(?:=|\{|\[)",
        r"^\s*(?:export\s+)?(?:const|let|var|local)\s+" + name + r"\s*[=:]",
        r"^" + name + r"\s*(?:\(\)\s*\{|=|:)",
    )
    for kind in kinds:
        for number in hits:
            if re.search(kind, rows[number - 1]):
                return number
    # A comment that names a thing is not where the thing is.
    code = [
        number
        for number in hits
        if not re.match(r"\s*(?://|/\*|\*|#(?!\s*define)|--|/--)", rows[number - 1])
    ]
    return code[0] if len(hits) == 1 and code else 0


# ---- the recorded links ------------------------------------------------------------------------------------


class Links:
    """What the pages may link to, by key. With a network it finds a key that is asked for; without one it knows
    only what is recorded."""

    def __init__(self, clones=None):
        self.public = {line.lower(): line for line in lines_of(PUBLIC)}
        self.homes = {row.split("\t")[0]: row.split("\t")[1] for row in lines_of(HOMES)}
        self.rows, self.used, self.unknown = {}, set(), set()
        if DATA.exists() and not clones:
            for line in lines_of(DATA):
                row = dict(zip(COLUMNS, line.split("\t") + [""] * 5))
                self.rows[row["key"]] = row
        self.network = Network(Path(clones), self) if clones else None
        self.offline = None
        self.files = set(git("ls-files", "-z").stdout.split("\0")) - {""}
        self.folders = {
            str(parent) for path in self.files for parent in Path(path).parents
        } - {"."}

    def find(self, key, resolve):
        if key not in self.rows:
            found = (resolve(self.network) if self.network else None) or (
                self.offline and self.offline.find(key)
            )
            if not found:
                self.unknown.add(key)
                return None
            kind, url, blob, line = found
            self.rows[key] = {
                "key": key,
                "kind": kind,
                "url": url,
                "blob": blob,
                "line": line,
            }
        self.used.add(key)
        row = self.rows[key]
        return row if row["kind"] != "absent" else None

    def repository(self, name):
        full = self.public.get(name.lower())
        return {"kind": "repository", "url": HOST + full} if full else None

    def path(self, path):
        path = path.rstrip("/")
        if path not in self.files and path not in self.folders:
            return None
        return self.find("path " + path, lambda network: network.path(path))

    def symbol(self, path, symbol):
        return self.find(
            f"symbol {path.rstrip('/')} {symbol}",
            lambda network: network.symbol(path.rstrip("/"), symbol),
        )

    def commit(self, commit):
        return self.find(
            "commit " + commit, lambda network: network.commit(CONTINUED, commit)
        )

    def place(self, repository, name):
        full = self.public.get(repository.lower())
        return full and self.find(
            f"place {full} {name}", lambda network: network.place(full, name)
        )

    def write(self):
        head = [
            "# Where a reader can open what the inventory and the prior-art pages name. Written by",
            "# documentation_links.py resolve, which reads the network; gates/documentation.sh reads this file and",
            "# doesn't. Don't change a line by hand. The columns: key, kind, address, blob or tree identifier at that",
            "# address, and for a line of a file the text of that line.",
        ]
        rows = [
            "\t".join(self.rows[key][column] for column in COLUMNS).rstrip("\t")
            for key in sorted(self.used)
        ]
        DATA.write_text("\n".join(head + rows) + "\n")


class Offline:
    """The files of the public repository that this tree continues. It is archived, so the list doesn't change. A
    path that is not on it can still be in another public repository; resolve looks there."""

    def __init__(self, links):
        self.links = links
        head, *rows = CONTINUED_FILES.read_text().splitlines()
        self.commit = head.split()[-1]
        self.entries = dict(row.split("\t") for row in rows)

    def find(self, key):
        kind, path, *symbol = key.split(" ")
        if kind == "path":
            blob = self.entries.get(path)
            if not blob:
                return "absent", "", "", ""
            url = address(CONTINUED, self.commit, path, path in self.links.folders)
            return "same" if own_identifier(path) == blob else "earlier", url, blob, ""
        row = self.links.rows.get("path " + path)
        if kind == "symbol" and row and row["kind"] == "same" and symbol:
            return line_of_symbol(
                row, (ROOT / path).read_text(errors="replace"), symbol[0]
            )
        return None

    @staticmethod
    def write(commit, entries):
        rows = [f"{path}\t{blob}" for path, blob in sorted(entries.items())]
        head = f"# documentation_links.py resolve wrote this: the files and folders of {CONTINUED} at commit {commit}"
        CONTINUED_FILES.write_text("\n".join([head] + rows) + "\n")


def line_of_symbol(row, text, symbol):
    line = definition_line(text, symbol)
    if not line:
        return "absent", "", "", ""
    return (
        row["kind"],
        f"{row['url']}#L{line}",
        row["blob"],
        " ".join(text.splitlines()[line - 1].split())[:200],
    )


class Network:
    """Public repositories, read without a sign-in."""

    def __init__(self, clones, links):
        self.clones, self.links, self.known = clones, links, {}
        self.here = tree(ROOT)

    def clone(self, repository, commit=None):
        """The clone of a repository with no file contents, the commit to link, and that commit's tree."""
        if repository in self.known:
            return self.known[repository]
        where = self.clones / repository.replace("/", "__")
        if not where.exists():
            if commit:
                git("init", "-q", "--bare", str(where), where=self.clones)
                git("remote", "add", "origin", HOST + repository, where=where)
                answer = git(
                    "fetch",
                    "-q",
                    "--depth",
                    "1",
                    "--filter=blob:none",
                    "origin",
                    commit,
                    where=where,
                )
            else:
                shallow = ["--depth", "1"] if "godot-4-8" in repository else []
                answer = git(
                    "clone",
                    "-q",
                    "--bare",
                    "--filter=blob:none",
                    *shallow,
                    HOST + repository,
                    str(where),
                    where=self.clones,
                )
            if answer.returncode:
                print(
                    f"  can't read {repository}: {answer.stderr.strip()[:100]}",
                    file=sys.stderr,
                )
                self.known[repository] = (where, None, {})
                return self.known[repository]
        if not commit:
            until = [] if repository == CONTINUED else ["--until=" + READ_UNTIL]
            commit = (
                git(
                    "log", "-1", "--format=%H", *until, "HEAD", where=where
                ).stdout.strip()
                or git("rev-parse", "HEAD", where=where).stdout.strip()
            )
        self.known[repository] = (where, commit, tree(where, commit) if commit else {})
        return self.known[repository]

    def upstream(self):
        flake = (ROOT / "flake.nix").read_text()
        commit = re.search(
            r'apple/foundationdb\.git";\s*rev = "([0-9a-f]{40})"', flake
        ).group(1)
        return self.clone(UPSTREAM, commit)

    def path(self, path):
        own = self.here.get(path)
        folder = path in self.links.folders
        _, commit, files = self.clone(CONTINUED)
        if path in files:
            return (
                "same" if files[path] == own else "earlier",
                address(CONTINUED, commit, path, folder),
                files[path],
                "",
            )
        _, commit, files = self.upstream()
        if files.get(path) == own:
            return "carried", address(UPSTREAM, commit, path, folder), own, ""
        for repository in CARRIED_FROM:
            _, commit, files = self.clone(repository)
            matches = sorted(
                (there for there, blob in files.items() if blob == own),
                key=lambda there: (
                    Path(there).name != Path(path).name,
                    len(there),
                    there,
                ),
            )
            if matches and Path(matches[0]).name == Path(path).name:
                return (
                    "carried",
                    address(repository, commit, matches[0], folder),
                    own,
                    "",
                )
        return "absent", "", "", ""

    def text(self, url):
        return fetch(
            url.split("#")[0]
            .replace(HOST, "https://raw.githubusercontent.com/")
            .replace("/blob/", "/")
        ).decode(errors="replace")

    def symbol(self, path, symbol):
        row = self.links.rows["path " + path]
        if path in self.links.folders:
            return "absent", "", "", ""
        text = (
            (ROOT / path).read_text(errors="replace")
            if row["kind"] != "earlier"
            else self.text(row["url"])
        )
        return line_of_symbol(row, text, symbol)

    def commit(self, repository, commit):
        where, _, _ = self.clone(repository)
        full = git(
            "rev-parse", "-q", "--verify", commit + "^{commit}", where=where
        ).stdout.strip()
        # A commit is linked only if a branch or a tag of the public repository holds it.
        if (
            not full
            or not git(
                "for-each-ref", "--contains", full, "--count=1", where=where
            ).stdout.strip()
        ):
            return "absent", "", "", ""
        return "commit", f"{HOST}{repository}/commit/{full}", "", ""

    def references(self, repository):
        key = "references " + repository
        if key not in self.known:
            found = {}
            for line in git(
                "ls-remote", HOST + repository, where=self.clones
            ).stdout.splitlines():
                commit, name = line.split("\t")
                found[name] = commit
            self.known[key] = found
        return self.known[key]

    def place(self, repository, name):
        """A branch, a tag, a commit, a file or a folder of another repository."""
        references = self.references(repository)
        if "refs/tags/" + name in references:
            return "release", f"{HOST}{repository}/releases/tag/{quote(name)}", "", ""
        if "refs/heads/" + name in references:
            return (
                "branch",
                f"{HOST}{repository}/tree/{references['refs/heads/' + name]}",
                "",
                "",
            )
        if re.fullmatch(r"[0-9a-f]{7,40}", name):
            whole = [
                commit for commit in references.values() if commit.startswith(name)
            ]
            return (
                ("commit", f"{HOST}{repository}/commit/{whole[0]}", "", "")
                if whole
                else self.commit(repository, name)
            )
        _, commit, files = self.clone(repository)
        path = name.rstrip("/")
        if path in files:
            folder = any(other.startswith(path + "/") for other in files)
            return (
                "place",
                address(repository, commit, path, folder),
                files[path],
                "",
            )
        return "absent", "", "", ""


def fetch(url, tries=6):
    for attempt in range(tries):
        try:
            request = urllib.request.Request(
                url, headers={"User-Agent": "documentation-link-check"}
            )
            with urllib.request.urlopen(request, timeout=60) as answer:
                return answer.read()
        except urllib.error.HTTPError as error:
            if error.code not in (429, 502, 503) or attempt == tries - 1:
                raise
            time.sleep(int(error.headers.get("Retry-After") or 0) or 10 * (attempt + 1))
        except urllib.error.URLError:
            if attempt == tries - 1:
                raise
            time.sleep(5)


# ---- the markup --------------------------------------------------------------------------------------------

DEFINITION = re.compile(r"^\[[^\]]+\]: \S+(?: \"[^\"]*\")?$")
SPAN = re.compile(r"`([^`\n]+)`")
LINKED = re.compile(r"\[(`[^`\n]+`)\](?:\[[^\]\n]*\])?(?!\()")


def strip(text):
    """The page as its author writes it: no brackets round a name, no mark, no addresses at the end."""
    rows = text.rstrip("\n").split("\n")
    while rows and (DEFINITION.match(rows[-1]) or not rows[-1].strip()):
        rows.pop()
    text = "\n".join(rows) + "\n"
    text = re.sub(r"(?<=\])(?:\[\])?\n? *\(earlier version\)", "", text)
    text = LINKED.sub(r"\1", text)
    return re.sub(r"(\*\*State:\*\*\s+)\[([^\]]+)\]\[states\]", r"\1\2", text)


def cued(before, word):
    """Whether a list of names that ends here was opened by a word: gates `a`, `b` and `c`."""
    before = re.sub(r"\[?`[^`]*`\]?(?:\[[^\]]*\])?(?:\s*\([^()]*\))?", "\0", before)
    return bool(
        re.search(
            r"\b(?:" + word + r")\s+(?:\0(?:,\s+(?:and\s+)?|\s+and\s+|;\s+))*$",
            before,
            re.I,
        )
    )


class Page:
    def __init__(self, name, links, gates, tasks):
        self.name, self.links, self.gates, self.tasks = name, links, gates, tasks
        self.inventory = name.startswith("innovations")
        self.definitions, self.repositories, self.every_file, self.section = (
            {},
            [],
            [],
            "",
        )

    def label(self, span, url, title=""):
        """The brackets for a name, with the address kept for the end of the page."""
        target = url + (f' "{title}"' if title else "")
        label, number = f"`{span}`", 1
        while self.definitions.setdefault(label.lower(), (label, target))[1] != target:
            number += 1
            label = (
                f"{Path(url.split('#')[0]).name} {number}"
                if number > 2
                else Path(url.split("#")[0]).name
            )
        return "" if label == f"`{span}`" else f"[{label}]"

    def named(self, name):
        self.definitions.setdefault(name, (name, PLACES[name]))
        return f"[{name}]"

    def target(self, span, block, start, files):
        """What a code span of a block is linked to: a row, or the name of a fixed place."""
        links, before, after = self.links, block[:start], block[start + len(span) + 2 :]
        found = links.repository(span)
        if found:
            return found
        table_row = block.startswith("|")
        in_gate_table = (
            self.name == "innovations_tooling.md"
            and table_row
            and not before.strip("| ")
            and span in self.gates
        )
        if in_gate_table:
            return links.path(f"gates/{span}.sh")
        gate, task = span in self.gates, span in self.tasks
        if gate and (
            cued(before, "gates?")
            or (not task and re.search(r"[-_]", span) and self.inventory)
        ):
            return "gates"
        first_cell = re.match(
            r"\| ((?:\[?`[a-z_0-9]+`\]?(?:\[plan\])?(?:, | and )?)+) \|", block
        )
        if (
            first_cell
            and start < first_cell.end()
            and set(re.findall(r"`([^`]+)`", first_cell.group(1))) <= self.tasks
        ):
            return "plan"
        if task and (cued(before, "tasks?|rows?") or (not gate and "_" in span)):
            return "plan"
        if re.fullmatch(r"[0-9a-f]{7,40}", span) and re.search(r"\d", span):
            if self.inventory:
                return links.commit(span)
            return self.near(span, before, after)
        looks_like_file = bool(
            re.search(
                r"\.(?:h|cpp|c|lean|sh|toml|md|js|mjs|py|gd|json|nix|txt|tsv|cmake|inc|csv)$",
                span,
            )
        )
        looks_like_path = bool(
            re.search(r"/|\.[A-Za-z]\w{0,9}$", span)
        ) and not re.search(r"[\s<>*{}$=]|^/|^-|^\.#", span)
        this_tree = (
            self.inventory
            or self.section == "## Already in this repository"
            or re.search(
                r"in this (?:tree|repository)|Where it meets|[Bb]rought in|^\| .*\| `",
                block,
            )
        )
        if looks_like_path and this_tree:
            local = self.local(span, files)
            # A branch that isn't on main has a file of its own under the same path.
            other_branch = (
                self.inventory
                and re.search(r"\b[Bb]ranch(?:es)?\s+\[?`", before)
                and not re.search(r"`main`", before)
            )
            if local and not other_branch:
                row = links.path(local)
                files.append(local)
                return row
        if not self.inventory and (looks_like_path or re.match(r"v\d+\.\d", span)):
            return self.near(span, before, after)
        tool = f"fdbserver/netphys/tools/{span}.cpp"
        if (
            self.inventory
            and cued(before, "steps?")
            and "gates/netphys-tools.sh" in links.files
            and tool in links.files
        ):
            found = links.path("gates/netphys-tools.sh") and links.symbol(
                "gates/netphys-tools.sh", span
            )
            if found:
                return found
        if self.inventory and tool in links.files:
            return links.path(tool)
        if (
            self.inventory
            and re.fullmatch(r"[A-Za-z_][\w.]*(?:::\w+)*(?:\(\))?", span)
            and re.search(r"[a-z][A-Z]|[A-Z][a-z]|_|::", span)
            and not looks_like_file
        ):
            for path in self.every_file:
                row = links.path(path)
                if row and path not in links.folders and not path.endswith(".md"):
                    found = links.symbol(path, span.rstrip("()"))
                    if found:
                        return found
        return None

    @staticmethod
    def main_only(block):
        """Whether the paths of an entry line are those of this tree, and not of a branch."""
        return not re.search(r"\b[Bb]ranch(?:es)?\s+`", block) or "`main`" in block

    def local(self, span, files):
        links, path = self.links, span.rstrip("/")
        if path in links.files or path in links.folders:
            return path
        if "/" in path or not self.inventory:
            return None
        named = [other for other in links.files if other.rsplit("/", 1)[-1] == path]
        if len(named) == 1:
            return named[0]
        for other in reversed(files):
            folder = other if other in links.folders else str(Path(other).parent)
            if f"{folder}/{path}" in links.files:
                return f"{folder}/{path}"
        return None

    def near(self, span, before, after):
        """A branch, commit, release, file or folder of the repository that the text names for it."""
        owner = re.match(r"\s+of\s+\[?`([\w.-]+/[\w.-]+)`", after)
        candidates = [owner.group(1)] if owner else []
        candidates += [
            name
            for name in reversed(re.findall(r"`([\w.-]+/[\w.-]+)`", before))
            if self.links.repository(name)
        ]
        candidates += self.repositories
        if re.match(r"(?:dev|engine|pins|work)/", span):
            candidates.append("V-Sekai-fire/godot-4-8-stable")
        for repository in dict.fromkeys(candidates):
            if self.links.repository(repository):
                row = self.links.place(repository, span)
                if row:
                    return row
        return None

    def mark(self, block, heading=False):
        """One entry line, table row or paragraph with its names linked."""
        out, at, files = [], 0, []
        # The text of a link that is there already is left alone.
        taken = [
            found.span()
            for found in re.finditer(r"\[[^\[\]]*\](?:\([^)]*\)|\[[^\]]+\])", block)
        ]
        if heading:
            self.every_file = []
        if self.inventory and not heading and self.main_only(block):
            for found in SPAN.finditer(block):
                path = self.local(found.group(1), self.every_file)
                if (
                    path
                    and re.search(r"/|\.", found.group(1))
                    and path not in self.every_file
                ):
                    self.every_file.append(path)
        for found in SPAN.finditer(block):
            if any(low <= found.start() < high for low, high in taken):
                continue
            span = found.group(1)
            row = (
                self.links.repository(span)
                if heading
                else self.target(span, block, found.start(), files)
            )
            if not row:
                continue
            out.append(block[at : found.start()])
            at = found.end()
            if isinstance(row, str):
                out.append(f"[`{span}`]{self.named(row)}")
                continue
            title = ""
            if row["kind"] == "carried":
                title = "carried from " + "/".join(
                    row["url"][len(HOST) :].split("/")[:2]
                )
            label = self.label(span, row["url"], title)
            # A colon after a name at the start of a line would make it a definition.
            if not label and block[at : at + 1] in (":", "[", "("):
                label = "[]"
            out.append(f"[`{span}`]{label}")
            if row["kind"] == "earlier":
                out.append(MARK)
        text = "".join(out) + block[at:]
        if self.inventory:
            found = re.search(r"(\*\*State:\*\*\s+)(" + "|".join(STATES) + r")\b", text)
            if found:
                text = (
                    text[: found.start(2)]
                    + f"[{found.group(2)}]"
                    + self.named("states")
                    + text[found.end(2) :]
                )
        return text

    def apply(self, text):
        blocks, fenced, current = [], False, []

        def close():
            if current:
                blocks.append(("text", "\n".join(current)))
                current.clear()

        for line in strip(text).rstrip("\n").split("\n"):
            if line.startswith("```"):
                close()
                fenced = not fenced
                blocks.append(("raw", line))
            elif fenced or not line.strip():
                close()
                blocks.append(("raw", line))
            elif line.startswith("#"):
                close()
                blocks.append(("heading", line))
            elif line.startswith("|") or re.match(r"\s*(?:[-*]|\d+\.)\s", line):
                close()
                current.append(line)
                if line.startswith("|"):
                    close()
            else:
                current.append(line)
        close()
        out = []
        for kind, block in blocks:
            if kind == "heading":
                named = [
                    name for name in SPAN.findall(block) if self.links.repository(name)
                ]
                if named or block.startswith(("# ", "## ")):
                    self.repositories = named
                if block.startswith("## "):
                    self.section = block
            out.append(self.mark(block, kind == "heading") if kind != "raw" else block)
        body = "\n".join(out)
        for name, url in self.links.homes.items():
            if f"][{name}]" in body:
                self.definitions[name] = (name, url)
        ends = [
            f"[{label}]: {target}"
            for label, target in sorted(
                self.definitions.values(), key=lambda pair: pair[0].lower()
            )
        ]
        return body + "\n" + ("\n" + "\n".join(ends) + "\n" if ends else "")


def pages(design):
    return [
        page
        for pattern in ("innovations*.md", "prior_art*.md")
        for page in sorted(design.glob(pattern))
        if "_list_" not in page.name
    ]


def marked(design, links):
    gates = {path.stem for path in (ROOT / "gates").glob("*.sh")} - {"lib"}
    plan = (
        (design / "CORE.md")
        .read_text()
        .split("### Countermeasures and plan")[1]
        .split("\n### ")[0]
    )
    tasks = set(re.findall(r"^\| `([a-z_0-9]+)`", plan, re.M))
    for row in re.findall(r"^\| (`[^|]*`) \|", plan, re.M):
        tasks |= set(re.findall(r"`([a-z_0-9]+)`", row))
    return {
        page: Page(page.name, links, gates, tasks).apply(page.read_text())
        for page in pages(design)
    }


def counts(links):
    found = {}
    for key in links.used:
        kind = key.split()[0] + " " + links.rows[key]["kind"]
        found[kind] = found.get(kind, 0) + 1
    return ", ".join(f"{kind}: {number}" for kind, number in sorted(found.items()))


def own_identifier(path):
    """The blob of a file as it is here, or the tree of a folder as it was committed."""
    if (ROOT / path).is_file():
        return blob_of(ROOT / path)
    return git("rev-parse", "-q", "--verify", f"HEAD:{path}").stdout.strip()


def kind_now(key, row):
    """What a recorded link to a file or a folder is today: the place it leads to doesn't change, but the file
    here does. A copy in a repository that this tree does not continue is linked only while it is the same."""
    if row["kind"] not in ("same", "earlier", "carried"):
        return row["kind"]
    if own_identifier(key.split(" ")[1]) == row["blob"]:
        return "carried" if row["kind"] == "carried" else "same"
    return "absent" if row["kind"] == "carried" else "earlier"


def refresh(design):
    links, changed = Links(), []
    links.offline = Offline(links)
    for key, row in sorted(links.rows.items()):
        kind = kind_now(key, row)
        if kind != row["kind"]:
            changed.append(f"{key}: {row['kind']} -> {kind}")
            row["kind"] = kind
            if kind == "absent":
                row["url"] = row["blob"] = row["line"] = ""
    recorded = set(links.rows)
    texts = marked(design, links)
    changed += [
        f"{key}: new, {links.rows[key]['kind']}"
        for key in sorted(links.used - recorded)
    ]
    changed += [f"{key}: no page uses it" for key in sorted(recorded - links.used)]
    for line in changed:
        print("  " + line)
    if links.unknown:
        # Nothing is written: a page with half of its links would hide what is missing.
        for key in sorted(links.unknown):
            print(f"  new, and only resolve can look for it: {key}")
        print(
            "nothing written: run documentation_links.py resolve <a directory for clones>"
        )
        return 1
    written = [page.name for page, text in texts.items() if page.read_text() != text]
    for page, text in texts.items():
        if page.name in written:
            page.write_text(text)
    if changed:
        links.write()
    print(
        f"refresh: {len(changed)} recorded links changed, {len(written)} pages written"
    )
    return 0


def allowed_addresses():
    """The addresses that a published page may link to besides the front page of a public repository."""
    known = (
        {
            row.split("\t")[2]
            for row in lines_of(DATA)
            if len(row.split("\t")) > 2 and row.split("\t")[2]
        }
        if DATA.exists()
        else set()
    )
    return (
        known | {row.split("\t")[1] for row in lines_of(HOMES)} | reference_addresses()
    )


def reference_addresses():
    """The addresses of the glossary's references that glossary_references.py has on record as checked: a
    DOI as its address at doi.org, and an address as it is."""
    out = set()
    if REFERENCES.exists():
        for row in lines_of(REFERENCES):
            kind, _, value = row.split("\t")[0].partition(":")
            if kind == "doi":
                out.add("https://doi.org/" + value)
            elif kind == "uri":
                out.add(value)
    return out


def shape(url, public):
    """What is wrong with an address of the host, or nothing."""
    parts = url[len(HOST) :].split("#")[0].split("/")
    name = "/".join(parts[:2]).lower()
    if name not in public and name != UPSTREAM:
        return "a repository that is not on the list of public ones"
    if len(parts) > 2 and not (
        parts[2] in ("blob", "tree", "commit")
        and len(parts) > 3
        and re.fullmatch(r"[0-9a-f]{40}", parts[3])
        or parts[2:4] == ["releases", "tag"]
    ):
        return "a link to a file or a folder must name a full commit"
    return ""


def check(design):
    links, findings = Links(), []
    for page, text in marked(design, links).items():
        for number, (here, there) in enumerate(
            zip(page.read_text().split("\n") + [""], text.split("\n") + [""]), 1
        ):
            if here != there:
                findings.append(
                    f"{page.name}:{number}: not as documentation_links.py writes it (run {REFRESH}): '{here.strip()[:70]}' should be '{there.strip()[:70]}'"
                )
                break
    listed = sorted(design.glob("prior_art_list_*.md"))
    for page in listed:
        for number, line in enumerate(page.read_text().split("\n"), 1):
            for name in re.findall(r"^\| \[?`([\w.-]+/[\w.-]+)`", line):
                if f"[`{name}`]({HOST}{name})" not in line:
                    findings.append(
                        f"{page.name}:{number}: a public repository without its link: {name}"
                    )
    public = set(links.public)
    for key, row in sorted(links.rows.items()):
        if key not in links.used:
            findings.append(f"a recorded link that no page uses: {key}")
        if row["kind"] == "absent":
            continue
        wrong = shape(row["url"], public)
        if wrong:
            findings.append(f"{key}: {wrong}: {row['url'][:90]}")
        kind, _, rest = key.partition(" ")
        if kind in ("path", "symbol") and kind_now(key, row) != row["kind"]:
            now = "is the same" if row["kind"] == "earlier" else "is another one"
            findings.append(
                f"{key}: recorded as {row['kind']}, and the file here {now}: run {REFRESH}"
            )
        if kind == "symbol":
            path, symbol = rest.split(" ", 1)
            name = re.split(r"::|\.", symbol)[-1]
            line = row["line"]
            if row["kind"] in ("same", "carried") and (ROOT / path).is_file():
                number = int(row["url"].rsplit("#L", 1)[1])
                rows = (ROOT / path).read_text(errors="replace").splitlines()
                line = rows[number - 1] if number <= len(rows) else ""
            if not re.search(r"(?<!\w)" + re.escape(name) + r"(?!\w)", line):
                findings.append(f"{key}: the line it links to does not hold the name")
    for key in sorted(links.unknown):
        findings.append(
            f"nobody has looked for a public place of: {key}: run {REFRESH}, which says whether resolve is needed"
        )
    print(
        f"inventory links: {len(pages(design))} pages and {len(listed)} lists; {counts(links)}"
    )
    for finding in findings:
        print("  " + finding)
    print(f"{len(findings)} finding(s)")
    return 1 if findings else 0


def verify(clones):
    """Every recorded address, read from the host without a sign-in."""
    links, findings, seen = Links(), [], {}
    for page, text in marked(DESIGN, links).items():
        if page.read_text() != text:
            findings.append(f"{page.name} is not as documentation_links.py writes it")
    network = Network(Path(clones), links)
    listed = set()
    for organisation in sorted({name.split("/")[0] for name in links.public.values()}):
        number = 1
        while True:
            answer = json.loads(
                fetch(
                    f"https://api.github.com/orgs/{organisation}/repos?per_page=100&type=public&page={number}"
                )
            )
            listed |= {
                entry["full_name"].lower() for entry in answer if not entry["private"]
            }
            if len(answer) < 100:
                break
            number += 1
    named = set()
    for page in DESIGN.glob("*.md"):
        named |= {
            name.lower().rstrip(".")
            for name in re.findall(
                re.escape(HOST) + r"([\w.-]+/[\w.-]+)", page.read_text()
            )
        }
    for name in sorted(
        named
        - listed
        - {UPSTREAM}
        - {
            "/".join(url[len(HOST) :].split("/")[:2]).lower()
            for url in links.homes.values()
        }
    ):
        findings.append(f"the host does not list it as public: {name}")
    for key, row in sorted(links.rows.items()):
        url = row["url"].split("#")[0]
        if row["kind"] == "absent":
            continue
        try:
            if "/blob/" in url:
                if url not in seen:
                    seen[url] = fetch(
                        url.replace(HOST, "https://raw.githubusercontent.com/").replace(
                            "/blob/", "/"
                        )
                    )
                data = seen[url]
                if (
                    hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
                    != row["blob"]
                ):
                    findings.append(
                        f"{key}: the file at the address is not the recorded one"
                    )
                if key.startswith("symbol "):
                    there = data.decode(errors="replace").splitlines()[
                        int(row["url"].rsplit("#L", 1)[1]) - 1
                    ]
                    if " ".join(there.split())[:200] != row["line"]:
                        findings.append(
                            f"{key}: the line at the address is not the recorded one"
                        )
            elif url not in seen:
                fetch(url)
                seen[url] = b""
                time.sleep(0.7)
        except (urllib.error.URLError, IndexError) as error:
            findings.append(f"{key}: {url}: {error}")
    for name, url in links.homes.items():
        try:
            fetch(url)
        except urllib.error.URLError as error:
            findings.append(f"{name}: {url}: {error}")
    del network
    print(
        f"{len(named)} repositories named by the host as public, {len(seen)} other addresses read, {len(links.homes)} third-party homes"
    )
    for finding in findings:
        print("  " + finding)
    print(f"{len(findings)} finding(s)")
    return 1 if findings else 0


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "resolve" and len(sys.argv) == 3:
        links = Links(sys.argv[2])
        for page, text in marked(DESIGN, links).items():
            page.write_text(text)
        links.write()
        _, commit, entries = links.network.clone(CONTINUED)
        Offline.write(commit, entries)
        print(counts(links))
        return 0
    if command in ("check", "refresh"):
        design = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else DESIGN
        return check(design) if command == "check" else refresh(design)
    if command == "verify" and len(sys.argv) == 3:
        return verify(sys.argv[2])
    sys.exit(__doc__)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""documentation_controls.py <repository root> <project path> <work directory>

The planted controls of gates/documentation.sh. Each control makes one fault in a scratch copy of the sample
document set and must be caught: either the render stops and names the fault, or the render goes through and
one check of documentation_check.py fails on it. A control that is not caught fails the gate, because a
check whose control passes cannot see what it claims to check.

quarto, pdftotext, pdftohtml, the two ThorVG tools (SVG2PNG, LOTTIE2GIF) and DOCUMENTATION_BROWSER come from
the caller, as for documentation_check.py. ROOT_LICENSE names the licence file of the repository root.
"""
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT, PROJECT, WORK = (
    Path(sys.argv[1]).resolve(),
    sys.argv[2],
    Path(sys.argv[3]).resolve(),
)
STANDARD = ROOT / "layers/vsekaiCommons/documentation/standard"
CHECK = [sys.executable, str(ROOT / "gates/scripts/documentation_check.py")]
NAMES = str(ROOT / "gates/scripts/documentation_names.txt")
FORMATS = {
    "html": "docs-standard-html",
    "pdf": "docs-standard-typst",
    "epub": "docs-standard-epub",
}
results = []


def assemble(name):
    tree = WORK / name / "tree"
    shutil.rmtree(WORK / name, ignore_errors=True)
    tree.mkdir(parents=True)
    environment = dict(os.environ, ASSEMBLE_ONLY="1", RENDER_TREE=str(tree))
    subprocess.run(
        [
            "bash",
            str(STANDARD / "render.sh"),
            str(ROOT),
            PROJECT,
            str(WORK / name / "out"),
        ],
        check=True,
        env=environment,
        capture_output=True,
    )
    return tree


def render(name, tree, formats):
    output = WORK / name / "out"
    # Quarto takes one --to; all three formats are a render without it.
    passes = [[]] if len(formats) == 3 else [["--to", FORMATS[one]] for one in formats]
    environment = dict(os.environ, RENDER_TREE=str(tree))
    code, log = 0, ""
    for arguments in passes:
        answer = subprocess.run(
            ["bash", str(STANDARD / "render.sh"), str(ROOT), PROJECT, str(output)]
            + arguments,
            capture_output=True,
            text=True,
            check=False,
            env=environment,
        )
        code, log = code or answer.returncode, log + answer.stdout + answer.stderr
    return code, log, output


def edit(path, old, new):
    text = path.read_text()
    if old not in text:
        sys.exit(f"the control cannot find its place in {path.name}: {old[:40]}")
    path.write_text(text.replace(old, new, 1))


def append(path, text):
    path.write_text(path.read_text() + "\n" + text + "\n")


def record(name, caught, how):
    results.append((name, caught))
    verdict = "caught" if caught else "NOT CAUGHT"
    print(f"{verdict}  {name}: {how.strip()[:150]}", flush=True)


def stops_render(name, change, words, formats=("html",)):
    """The render must stop, and its message must say what is wrong."""
    tree = assemble(name)
    change(tree, tree / PROJECT)
    code, log, _ = render(name, tree, formats)
    line = next(
        (row for row in log.splitlines() if row.startswith("ERROR source:")),
        "no error line",
    )
    record(name, code != 0 and words in log, line)


def fails_check(name, change, check, words, formats, after=None):
    """The render must go through, and the named check must fail with the named finding."""
    tree = assemble(name)
    change(tree, tree / PROJECT)
    code, log, output = render(name, tree, formats)
    if code != 0:
        record(name, False, "the render stopped before the check: " + log[-200:])
        return
    if after:
        after(output)
    answer = subprocess.run(
        CHECK + check(output), capture_output=True, text=True, check=False
    )
    finding = next(
        (row for row in answer.stdout.splitlines() if words in row), "no such finding"
    )
    record(name, answer.returncode != 0 and words in answer.stdout, finding)


def values(project):
    return project / "values.qmd"


def figures(project):
    return project / "figures.qmd"


def pdf_check(output):
    return ["pdf", str(next(output.glob("*.pdf"))), str(STANDARD)]


# ---- the render stops ----------------------------------------------------------------------------------
stops_render(
    "a symbol that no file has",
    lambda tree, project: edit(
        values(project),
        "{{< src wire:ENTITY_PACKET_BYTES >}} bytes. Its",
        "{{< src wire:NO_SUCH_SYMBOL >}} bytes. Its",
    ),
    "no constant NO_SUCH_SYMBOL",
)
stops_render(
    "an anchor that no file has",
    lambda tree, project: edit(
        values(project), 'from="struct EntityPacket {"', 'from="struct NoSuchStruct {"'
    ),
    "no anchor",
)
stops_render(
    "a JSON path that no file has",
    lambda tree, project: edit(
        values(project),
        "{{< src settings:paper >}}",
        "{{< src settings:no.such.path >}}",
    ),
    "no JSON path",
)
stops_render(
    "a code block typed by hand",
    lambda tree, project: append(
        values(project), "```cpp\nint typed_by_hand = 1;\n```"
    ),
    "a code block is typed by hand",
)
stops_render(
    "a display equation typed by hand",
    lambda tree, project: append(values(project), "$$e = m c^2$$"),
    "a display equation is typed by hand",
)
stops_render(
    "an illustrative block without a reason",
    lambda tree, project: append(
        values(project), "::: {.illustrative}\n```text\nx\n```\n:::"
    ),
    "needs reason=",
)
stops_render(
    "a source that sources.json does not list",
    lambda tree, project: append(
        values(project), '{{< quote unlisted from="anything" >}}'
    ),
    "no source 'unlisted'",
)
stops_render(
    "a constant that disagrees with the value the source holds",
    lambda tree, project: edit(
        tree
        / "layers/vsekaiCommons/documentation/standard/vendor/design/dist/tokens.paper-and-ink.flat.json",
        '"drawing.line.narrow": "1px"',
        '"drawing.line.narrow": "3px"',
    ),
    "disagreement",
)


def no_licence(tree, project):
    for licence in tree.rglob("LICENSE"):
        if "vendor" not in licence.parts:
            licence.unlink()


stops_render(
    "a quoted file with no notice and no licence above it",
    no_licence,
    "no attribution for",
)
stops_render(
    "two labels of a figure on each other",
    lambda tree, project: edit(
        figures(project),
        '"TAKE THE PAYLOAD OFFSET|out|',
        '"TAKE THE PAYLOAD OFFSET AND RUN ON INTO THE NEXT PANEL OF THE ROW|out|',
    ),
    "overlap",
)

# ---- a changed constant changes the page -----------------------------------------------------------------
tree = assemble("a changed constant changes the page")
edit(
    tree / "fdbserver/netphys/NetphysWire.h",
    "ENTITY_PACKET_BYTES = 100;",
    "ENTITY_PACKET_BYTES = 101;",
)
code, log, output = render("a changed constant changes the page", tree, ("html",))
page = (output / "values.html").read_text() if code == 0 else ""
record(
    "a changed constant changes the page",
    code == 0 and ">101</span> bytes" in page and ">100</span> bytes" not in page,
    "the page shows 101 bytes"
    if ">101</span> bytes" in page
    else "the page does not show the new value",
)

# ---- a check fails ---------------------------------------------------------------------------------------
TOKEN = "x" * 300
fails_check(
    "a 300-character token in a code box of the PDF",
    lambda tree, project: append(
        values(project),
        '```{=typst}\n#block(width: 100%, inset: 7.5pt)[#text(font: "JetBrains Mono", size: 8.25pt)[#box['
        + TOKEN
        + "]]]\n```",
    ),
    pdf_check,
    "outside the text block, sideways",
    ("pdf",),
)
fails_check(
    "a long path in a table cell of the PDF that cannot break",
    lambda tree, project: append(
        values(project),
        '```{=typst}\n#table(columns: (1fr, 1fr, 1fr), [a], [b], text(font: "JetBrains Mono", "'
        + "layersdocumentation" * 12
        + '"))\n```',
    ),
    pdf_check,
    "outside the text block, sideways",
    ("pdf",),
)
fails_check(
    "a word of a table cell of the PDF drawn over the next cell",
    lambda tree, project: append(
        values(project),
        "```{=typst}\n#table(columns: (4%, 48%, 48%), [Class], [What it is], [What it gives], [Motion], [Poses and tracked parts], [Shown at once])\n```",
    ),
    pdf_check,
    "text on other text",
    ("pdf",),
)
fails_check(
    "a word of a table cell of the PDF that touches the next cell",
    lambda tree, project: append(
        values(project),
        "```{=typst}\n#table(columns: (29pt, 40%, 1fr), [Bad], [52], [a row whose word fits], [Typical], [17], [a row whose word runs up to the next column])\n```",
    ),
    pdf_check,
    "text runs into the next column",
    ("pdf",),
)
fails_check(
    "one line of a paragraph left at the bottom of a page",
    lambda tree, project: append(
        project / "sources.qmd",
        "```{=typst}\n#pagebreak()\n#v(1fr)\nThis paragraph starts at the bottom of a page and its sentence then goes on\n#pagebreak()\nover the page, which leaves one line behind and several lines ahead of it. "
        + "More words follow here. " * 30
        + "\n```",
    ),
    pdf_check,
    "orphan",
    ("pdf",),
)
fails_check(
    "a block of fixed width on the website",
    lambda tree, project: append(
        values(project),
        '```{=html}\n<div style="min-width: 2000px">a block that is given a width of two thousand pixels</div>\n```',
    ),
    lambda output: ["web", str(output)],
    "the page scrolls sideways",
    ("html",),
)
fails_check(
    "a table of the website with a column too narrow for its word",
    lambda tree, project: append(
        values(project),
        '```{=html}\n<table style="table-layout: fixed"><tr><td style="width: 2%; overflow-wrap: normal">Motion</td><td>Poses and tracked parts</td></tr></table>\n```',
    ),
    lambda output: ["web", str(output)],
    "text is wider than its td",
    ("html",),
)
fails_check(
    "a table of the website that breaks a short word",
    lambda tree, project: append(
        values(project),
        '```{=html}\n<table style="table-layout: fixed"><tr><td style="width: 4%; overflow-wrap: anywhere">Motion</td><td>Poses and tracked parts</td></tr></table>\n```',
    ),
    lambda output: ["web", str(output)],
    "a short word is broken in its td: Motion",
    ("html",),
)
fails_check(
    "a script of the site that names an address outside it",
    lambda tree, project: None,
    lambda output: ["links", str(output)],
    "a script names an address",
    ("html",),
    after=lambda output: (output / "planted.js").write_text(
        'fetch("https://example.invalid/collect");\n'
    ),
)
fails_check(
    "a link to a page that does not exist",
    lambda tree, project: append(
        values(project),
        '```{=html}\n<a href="no_such_page.html">a link to nothing</a>\n```',
    ),
    lambda output: ["links", str(output)],
    "a link to nothing",
    ("html",),
)
fails_check(
    "an address outside the site",
    lambda tree, project: append(
        values(project),
        '```{=html}\n<img src="https://example.invalid/picture.png" alt="an outside picture">\n```',
    ),
    lambda output: ["links", str(output)],
    "an outside address",
    ("html",),
)
COMMIT = "0123456789012345678901234567890123456789"
for name, address, words in (
    (
        "a text link to a site that is not listed",
        "https://example.invalid/page",
        "an outside address",
    ),
    (
        "a text link to a repository that is not on the list of public ones",
        "https://github.com/V-Sekai-fire/hidama-planted-thing",
        "not on the list of public ones",
    ),
    (
        "a text link to a file by the name of a branch",
        "https://github.com/V-Sekai-fire/datasource-commons/blob/main/flake.nix",
        "must name a full commit",
    ),
    (
        "a text link to a file that nobody recorded",
        f"https://github.com/V-Sekai-fire/datasource-commons/blob/{COMMIT}/flake.nix",
        "does not record",
    ),
):
    for formats in (("html",), ("pdf",), ("epub",)):
        if formats == ("html",) or "branch" in name:
            fails_check(
                f"{name} ({formats[0]})",
                lambda tree, project, address=address: append(
                    values(project), f"A planted line with [a link]({address})."
                ),
                lambda output: ["links", str(output)],
                words,
                formats,
            )
fails_check(
    "a wrapped code line on the website without its continuation mark",
    lambda tree, project: append(
        values(project),
        "```{=html}\n<style>main.content pre.docs-code .line::before { content: none; }</style>\n```",
    ),
    lambda output: ["web", str(output)],
    "no continuation mark",
    ("html",),
)


def strip_mark(output):
    book = next(output.glob("*.epub"))
    stripped = book.with_suffix(".stripped")
    with zipfile.ZipFile(book) as source, zipfile.ZipFile(stripped, "w") as target:
        for item in source.infolist():
            data = source.read(item.filename)
            if item.filename.endswith(".css"):
                data = data.replace(
                    b"pre.docs-code .line::before", b"pre.docs-code .line-off::before"
                )
            target.writestr(item, data)
    stripped.replace(book)


fails_check(
    "an EPUB whose stylesheet has lost the continuation mark",
    lambda tree, project: None,
    lambda output: ["epub", str(next(output.glob("*.epub")))],
    "no continuation mark",
    ("epub",),
    after=strip_mark,
)
fails_check(
    "a repository that is not on the list of public ones",
    lambda tree, project: append(
        values(project), "A planted line names V-Sekai-fire/hidama-planted-thing here."
    ),
    lambda output: ["names", str(output), NAMES],
    "is not on the list of public ones",
    ("html",),
)
fails_check(
    "a repository that is not public in a table cell of the PDF that breaks its name",
    lambda tree, project: append(
        values(project),
        "| What | Where | Why |\n|---|---|---|\n| A planted row | `V-Sekai-fire/hidama-planted-thing-with-a-name-long-enough-to-break` | "
        + "A cell with enough words in it to take two lines beside the name. " * 2
        + "|",
    ),
    lambda output: ["names", str(output), NAMES],
    "is not on the list of public ones",
    ("pdf",),
)
for name, words in (
    ("the name of a private repository on a page", "contract-design-chibifire"),
    ("the name of a machine reference on a page", "atelier-omb"),
    ("an e-mail address on a page", "someone@example.invalid"),
):
    fails_check(
        name,
        lambda tree, project, words=words: append(
            values(project), "A planted line names " + words + " here."
        ),
        lambda output: ["names", str(output), NAMES],
        "an e-mail address" if "@" in words else words,
        ("html", "pdf", "epub"),
    )


def break_epub(output):
    book = next(output.glob("*.epub"))
    broken = book.with_suffix(".broken")
    with zipfile.ZipFile(book) as source, zipfile.ZipFile(broken, "w") as target:
        for item in source.infolist():
            data = source.read(item.filename)
            if item.filename.endswith(".opf"):
                data = data.replace(b'properties="nav"', b"")
            target.writestr(item, data)
    broken.replace(book)


fails_check(
    "an EPUB without its navigation document",
    lambda tree, project: None,
    lambda output: ["epub", str(next(output.glob("*.epub")))],
    "no navigation document",
    ("epub",),
    after=break_epub,
)


def bad_figures(output):
    directory = output / "figures-generated.checks"
    (directory / "planted.light.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><filter id="f"/><text x="1" y="9">a</text></svg>'
    )
    (directory / "planted.light.json").write_text('{"v": "5.7.0", "layers": [')


def figure_check(output):
    return [
        "figures",
        str(output / "figures-generated.checks"),
        os.environ["SVG2PNG"],
        os.environ["LOTTIE2GIF"],
    ]


fails_check(
    "an SVG outside the subset ThorVG is asked to draw",
    lambda tree, project: None,
    figure_check,
    "<filter> is outside the subset",
    ("html",),
    after=bad_figures,
)
fails_check(
    "a malformed Lottie",
    lambda tree, project: None,
    figure_check,
    "planted.light.json: ThorVG did not play it",
    ("html",),
    after=bad_figures,
)


def drop_place(output):
    page = output / "values.html"
    planted = re.sub(
        r'(class="source-value"[^>]*title=")',
        r"\1planted/no_such_file.h, NO_SUCH, line 1; ",
        page.read_text(),
        count=1,
    )
    page.write_text(planted)


fails_check(
    "a value on the website that the PDF and the EPUB do not show",
    lambda tree, project: None,
    lambda output: ["same", str(output)],
    "does not show the source place",
    ("html", "pdf", "epub"),
    after=drop_place,
)

missed = [name for name, caught in results if not caught]
print(f"{len(results) - len(missed)} of {len(results)} planted controls caught")
sys.exit(1 if missed else 0)

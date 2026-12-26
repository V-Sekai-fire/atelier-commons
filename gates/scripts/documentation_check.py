#!/usr/bin/env python3
"""documentation_check.py <check> ...: the checks of gates/documentation.sh on a built document set.

  pdf <file.pdf> <standard directory>      text inside the text block, code inside its box, no text on other
                                           text, no orphan, no widow, no heading left at a page bottom
  web <site directory>                     no sideways scroll, no box wider than its column and no text
                                           wider than its cell or block at 320, 768 and 1280 pixels, and no
                                           short word of a cell broken at the last two (needs
                                           DOCUMENTATION_BROWSER)
  epub <file.epub> [epubcheck program]     a navigation document, a language, alternative text, a
                                           stylesheet that wraps and fixes no width; epubcheck if given
  figures <directory> <svg2png> <lottie2gif>   each SVG is in the subset ThorVG draws and ThorVG draws it;
                                           ThorVG plays each Lottie
  names <output directory> <list file>     no person, internal name, address or secret in any output
  same <output directory>                  every source place of the website is in the EPUB and the PDF
  anchors <directory of Markdown pages>    every link to a heading resolves as the book names the heading
                                           and as the hosting site does
  landings <document set> <directory of Markdown pages>   in the EPUB and the PDF, every link to a heading
                                           lands on the page its author named
  links <site directory>                   every local link and picture resolves inside the site, and the text
                                           links out only to a listed public repository, to a place that
                                           documentation_links.tsv records, or to a listed third-party home

Each check prints one line for each finding and exits 1 if there is any. pdftotext and pdftohtml (poppler)
must be on PATH for pdf, names and same.
"""
import html
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import xml.etree.ElementTree as ElementTree
import zipfile
from collections import Counter
from functools import lru_cache, partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from documentation_links import HOST, Links, allowed_addresses, shape

TOLERANCE = 1.5  # points; pdftohtml gives whole points
OVERLAP_WIDTH = (
    0.5  # points that two words may share sideways; a kerned pair shares less
)
OVERLAP_HEIGHT = 2.5  # points that the boxes of two lines may share: a box is taller than its letters
WIDTHS = [320, 768, 1280]
SVG_ELEMENTS = {"svg", "title", "desc", "rect", "path"}
SVG_ATTRIBUTES = {
    "xmlns",
    "viewBox",
    "width",
    "height",
    "role",
    "x",
    "y",
    "d",
    "fill",
    "stroke",
    "stroke-width",
    "stroke-linecap",
    "stroke-linejoin",
}
SENTENCE_END = tuple(".!?:;)\"'\u201d\u2019]")


def fail(findings):
    for finding in findings:
        print("  " + finding)
    print(f"{len(findings)} finding(s)")
    sys.exit(1 if findings else 0)


def run(arguments):
    return subprocess.run(arguments, capture_output=True, text=True, check=False)


# ---- pdf ---------------------------------------------------------------------------------------------


def pixels(tokens, name, settings):
    return float(tokens[name].replace("px", "")) * settings["css-pixel-pt"]


def pdf_texts(path):
    answer = run(
        ["pdftohtml", "-xml", "-i", "-stdout", "-zoom", "1", "-hidden", str(path)]
    )
    if answer.returncode != 0:
        sys.exit("pdftohtml failed: " + answer.stderr[:200])
    root = ElementTree.fromstring(re.sub(r"<!DOCTYPE[^>]*>", "", answer.stdout))
    pages = []
    fonts = {}
    for page in root.iter("page"):
        for font in page.iter("fontspec"):
            fonts[font.get("id")] = (font.get("family") or "", float(font.get("size")))
        texts = []
        for text in page.iter("text"):
            words = "".join(text.itertext())
            if not words.strip():
                continue
            family, size = fonts.get(text.get("font"), ("", 0.0))
            left, top = float(text.get("left")), float(text.get("top"))
            texts.append(
                {
                    "left": left,
                    "top": top,
                    "right": left + float(text.get("width")),
                    "bottom": top + float(text.get("height")),
                    "text": words,
                    "family": family,
                    "size": size,
                }
            )
        pages.append(
            {
                "number": int(page.get("number")),
                "width": float(page.get("width")),
                "height": float(page.get("height")),
                "texts": texts,
            }
        )
    return pages


def paragraphs(texts):
    """Body lines grouped into paragraphs by the gap between them."""
    lines = {}
    for text in texts:
        lines.setdefault(round(text["top"]), []).append(text)
    ordered = [sorted(lines[top], key=lambda t: t["left"]) for top in sorted(lines)]
    groups, previous = [], None
    for line in ordered:
        top = line[0]["top"]
        height = max(t["bottom"] - t["top"] for t in line)
        if previous is not None and top - previous < height * 1.75:
            groups[-1].append(line)
        else:
            groups.append([line])
        previous = top
    return groups


def pdf_words(path):
    """The words of each page with their boxes, in fractions of a point."""
    answer = run(["pdftotext", "-bbox", str(path), "-"])
    if answer.returncode != 0:
        sys.exit("pdftotext failed: " + answer.stderr[:200])
    pages = []
    for page in answer.stdout.split("<page ")[1:]:
        words = []
        for left, top, right, bottom, text in re.findall(
            r'<word xMin="([-\d.]+)" yMin="([-\d.]+)" xMax="([-\d.]+)" yMax="([-\d.]+)">(.*?)</word>',
            page,
        ):
            text = html.unescape(text).strip("\u200b")
            if text.strip():
                words.append(
                    {
                        "left": float(left),
                        "top": float(top),
                        "right": float(right),
                        "bottom": float(bottom),
                        "text": text,
                    }
                )
        pages.append(words)
    return pages


def overlaps(words, code_line, margin, padding, mark):
    """Pairs of words that are on each other, and text of a table that runs over the start of the next column.

    Two words that touch come out of poppler as one, so a pair of boxes does not show them. The other rows of
    the table do: a word that follows a gap as wide as the padding of two cells starts a column, and no text
    that starts in another column may run over that place. A line of prose starts at the margin and a cell
    starts a padding after it, so a line at the margin ends a table."""
    found = []
    words = sorted(words, key=lambda word: (word["top"], word["left"]))
    for index, one in enumerate(words):
        for other in words[index + 1 :]:
            if other["top"] > one["bottom"] - OVERLAP_HEIGHT:
                break
            across = min(one["right"], other["right"]) - max(one["left"], other["left"])
            if across <= OVERLAP_WIDTH:
                continue
            twice = (
                one["text"] == other["text"]
                and abs(one["left"] - other["left"]) < 1
                and abs(one["top"] - other["top"]) < 1
            )
            if not twice:
                found.append(
                    f"text on other text, by {across:.1f} pt: '{one['text'][:30]}' and '{other['text'][:30]}'"
                )
    lines = []
    # A footnote's mark stands above its line and is no part of the row.
    for word in sorted(
        (word for word in words if word["bottom"] - word["top"] > mark),
        key=lambda word: word["bottom"],
    ):
        if lines and word["bottom"] - lines[-1][0]["bottom"] < 2:
            lines[-1].append(word)
        else:
            lines.append([word])
    tables = [[]]
    for line in lines:
        line.sort(key=lambda word: word["left"])
        if line[0]["left"] < margin + padding - 0.1 or code_line(line):
            tables.append([])
        else:
            tables[-1].append(line)
    for table in tables:
        starts = {}
        for line in table:
            for before, word in zip(line, line[1:]):
                if word["left"] - before[
                    "right"
                ] >= 2 * padding - 0.1 and not re.fullmatch(r"[;,.:)]+", word["text"]):
                    starts.setdefault(round(word["left"], 1), word["text"])
        columns = [margin + padding] + list(starts)
        for line in table:
            begin = None
            for before, word in zip([None] + line, line):
                if before is None or word["left"] - before["right"] >= padding:
                    begin = word["left"]
                if not any(abs(begin - column) < 0.2 for column in columns):
                    continue
                for left, text in starts.items():
                    if word["left"] < left - 1 and word["right"] > left + 1:
                        found.append(
                            f"text runs into the next column: '{word['text'][:40]}' crosses the start of the column of '{text[:30]}'"
                        )
                        break
    return found


def check_pdf(path, standard):
    standard = Path(standard)
    tokens = json.loads(
        (standard / "vendor/design/dist/tokens.paper-and-ink.flat.json").read_text()
    )
    settings = json.loads((standard / "settings.json").read_text())
    margin = pixels(tokens, "drawing.frame.border", settings) + pixels(
        tokens, "space.page", settings
    )
    inset = pixels(tokens, "space.button-x", settings)
    pages = pdf_texts(path)
    findings = []
    sizes = {}
    for page in pages:
        for text in page["texts"]:
            if "Plex" in text["family"]:
                sizes[text["size"]] = sizes.get(text["size"], 0) + len(text["text"])
    body_size = max(sizes, key=sizes.get) if sizes else 0
    code_lines = 0
    for page in pages:
        width, height = page["width"], page["height"]
        for text in page["texts"]:
            where = f"page {page['number']}: '{text['text'].strip()[:50]}'"
            folio = text["top"] > height - margin and text["text"].strip().isdigit()
            # The box of a line is taller than its letters: it reaches above the capitals and below the
            # baseline by a share of the size.
            reach = text["size"] * 0.5 + TOLERANCE
            # The width of a run that ends in a space counts the space.
            trailing = len(text["text"]) - len(text["text"].rstrip(" \u200b\u00a0"))
            if trailing:
                text["right"] -= (
                    text["size"]
                    * (0.62 if "JetBrains" in text["family"] else 0.3)
                    * trailing
                )
            if (
                text["left"] < margin - TOLERANCE
                or text["right"] > width - margin + TOLERANCE
            ):
                findings.append(
                    f"outside the text block, sideways ({text['left']:.1f} to {text['right']:.1f} pt), {where}"
                )
            elif not folio and (
                text["top"] < margin - reach or text["bottom"] > height - margin + reach
            ):
                findings.append(f"outside the text block, up or down, {where}")
            # A line of a code box holds code only. Inline code shares its line with the text face.
            mono = "JetBrains" in text["family"] and not any(
                "JetBrains" not in other["family"]
                and abs(other["top"] - text["top"]) < text["size"] * 0.6
                and other["text"].strip()
                for other in page["texts"]
            )
            if mono and text["left"] >= margin + inset - TOLERANCE:
                code_lines += 1
                if text["right"] > width - margin - inset + TOLERANCE:
                    findings.append(
                        f"code crosses the padding of its box (ends at {text['right']:.1f} pt), {where}"
                    )
    # The box of the code face is 1.32 of its size and that of the text face 1.3, so the height tells them apart.
    code_height = pixels(tokens, "font.size.label", settings) * 1.32

    def code_line(line):
        return all(
            abs(word["bottom"] - word["top"] - code_height) < 0.05 for word in line
        )

    padding = pixels(tokens, "space.row", settings)
    mark = pixels(tokens, "font.size.label", settings) * 1.2
    for number, words in enumerate(pdf_words(path), 1):
        findings.extend(
            f"page {number}: {finding}"
            for finding in overlaps(words, code_line, margin, padding, mark)
        )
    for index in range(len(pages) - 1):

        def body(page):
            return [
                t
                for t in page["texts"]
                if "Plex" in t["family"]
                and t["size"] == body_size
                and t["top"] < page["height"] - margin
            ]

        last_groups, first_groups = paragraphs(body(pages[index])), paragraphs(
            body(pages[index + 1])
        )
        if not last_groups or not first_groups:
            continue
        last, first = last_groups[-1], first_groups[0]
        end = "".join(t["text"] for t in last[-1]).strip()
        start = "".join(t["text"] for t in first[0]).strip()
        number = pages[index]["number"]
        if re.match(r"^\d+(\.\d+)*\s+\S", end) and len(last) == 1:
            findings.append(
                f"a heading is left at the bottom of page {number}: '{end[:50]}'"
            )
            continue
        continues = bool(end) and not end.endswith(SENTENCE_END) and start[:1].islower()
        if continues and len(last) == 1:
            findings.append(
                f"orphan: one line of a paragraph ends page {number}: '{end[:50]}'"
            )
        if continues and len(first) == 1:
            findings.append(
                f"widow: one line of a paragraph starts page {number + 1}: '{start[:50]}'"
            )
    print(
        f"pdf: {len(pages)} pages, margin {margin:.2f} pt, {code_lines} lines of code in boxes"
    )
    fail(findings)


# ---- web ---------------------------------------------------------------------------------------------

HARNESS = """<!doctype html><meta charset="utf-8"><title>measure</title><pre id="result">pending</pre>
<script>
const pages = PAGES, widths = WIDTHS, findings = [];
async function measure(page, width) {
  const frame = document.createElement('iframe');
  frame.style.cssText = 'border:0;height:900px;width:' + width + 'px';
  document.body.appendChild(frame);
  await new Promise((done) => { frame.onload = done; frame.src = page; });
  await new Promise((done) => setTimeout(done, 150));
  const doc = frame.contentDocument, root = doc.documentElement;
  if (root.scrollWidth > root.clientWidth + 1 || doc.body.scrollWidth > root.clientWidth + 1)
    findings.push(page + ' at ' + width + ': the page scrolls sideways (' + Math.max(root.scrollWidth, doc.body.scrollWidth) + ' > ' + root.clientWidth + ')');
  const column = doc.querySelector('main.content') || doc.body;
  const edge = column.getBoundingClientRect().right + 1;
  doc.querySelectorAll('main pre, main table, main .source-figure, main .math.display').forEach((box) => {
    if (box.closest('.source-computed, .illustrative') && box.matches('.math.display')) return;
    const right = box.getBoundingClientRect().right;
    if (right > edge) findings.push(page + ' at ' + width + ': a ' + box.tagName.toLowerCase() + ' is wider than its column (' + Math.round(right) + ' > ' + Math.round(edge) + '): ' + box.textContent.trim().slice(0, 40));
  });
  // The text of a cell or a block stays inside it. The text is measured, not its box: a word that cannot
  // break leaves the box as it is and is drawn over what is beside it.
  doc.querySelectorAll('main td, main th, main p, main li, main h1, main h2, main h3, main h4, main h5, main h6').forEach((box) => {
    if (box.closest('.source-figure, .math')) return;
    const range = doc.createRange();
    range.selectNodeContents(box);
    const text = range.getBoundingClientRect(), own = box.getBoundingClientRect();
    if (text.width > 0 && (text.right > own.right + 1 || (text.left < own.left - 1 && !box.matches('li'))))
      findings.push(page + ' at ' + width + ': text is wider than its ' + box.tagName.toLowerCase() + ' (' + Math.round(text.left) + '-' + Math.round(text.right) + ' in ' + Math.round(own.left) + '-' + Math.round(own.right) + '): ' + box.textContent.trim().slice(0, 40));
  });
  // A short word of a cell is on one line where the page has room for columns. Only a narrow cell can break one.
  if (width >= 768) doc.querySelectorAll('main td, main th').forEach((box) => {
    if (box.getBoundingClientRect().width > 160) return;
    const walker = doc.createTreeWalker(box, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) for (const word of node.data.matchAll(/[A-Za-z0-9()]{2,12}/g)) {
      if (/[^\\s]/.test(node.data[word.index - 1] || ' ') || !/^[.,;:]?(\\s|$)/.test(node.data.slice(word.index + word[0].length))) continue;
      const range = doc.createRange();
      range.setStart(node, word.index);
      range.setEnd(node, word.index + word[0].length);
      if (range.getBoundingClientRect().height > parseFloat(frame.contentWindow.getComputedStyle(node.parentElement).fontSize) * 2)
        findings.push(page + ' at ' + width + ': a short word is broken in its ' + box.tagName.toLowerCase() + ': ' + word[0]);
    }
  });
  doc.querySelectorAll('main pre').forEach((box) => {
    const style = frame.contentWindow.getComputedStyle(box);
    if (parseFloat(style.paddingLeft) < 1 || parseFloat(style.paddingRight) < 1) findings.push(page + ' at ' + width + ': a code block has no padding');
    // A line that wraps hangs under its first row and each added row shows the continuation mark.
    const lines = box.querySelectorAll('.line');
    if (!lines.length) findings.push(page + ' at ' + width + ': a code block has no line elements: ' + box.textContent.trim().slice(0, 40));
    lines.forEach((line) => {
      const own = frame.contentWindow.getComputedStyle(line), mark = frame.contentWindow.getComputedStyle(line, '::before');
      const wrapped = line.getBoundingClientRect().height > parseFloat(own.lineHeight) * 1.5;
      if (wrapped && (mark.content.indexOf('\u00bb') < 0 || parseFloat(own.textIndent) >= 0 || parseFloat(mark.height) < 1))
        findings.push(page + ' at ' + width + ': a wrapped code line has no continuation mark or no hanging indent: ' + line.textContent.trim().slice(0, 40));
    });
  });
  frame.remove();
}
(async () => {
  for (const page of pages) for (const width of widths) await measure(page, width);
  document.getElementById('result').textContent = JSON.stringify({ measured: pages.length * widths.length, findings });
})();
</script>
"""


class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *arguments):
        pass


def browser_command():
    command = os.environ.get("DOCUMENTATION_BROWSER", "")
    if (
        "--password-store=basic" not in command
        or "--user-data-dir=" not in command
        or "--headless" not in command
    ):
        sys.exit(
            "DOCUMENTATION_BROWSER must be a headless browser with --password-store=basic and its own --user-data-dir"
        )
    return command.split()


def check_web(site):
    site = Path(site)
    pages = sorted(p.name for p in site.glob("*.html") if p.name != "measure.html")
    harness = HARNESS.replace("PAGES", json.dumps(pages)).replace(
        "WIDTHS", json.dumps(WIDTHS)
    )
    with tempfile.TemporaryDirectory() as scratch:
        run(["cp", "-r", str(site) + "/.", scratch])
        run(["chmod", "-R", "u+w", scratch])
        Path(scratch, "measure.html").write_text(harness)
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0), partial(QuietHandler, directory=scratch)
        )
        threading.Thread(target=server.serve_forever, daemon=True).start()
        address = f"http://127.0.0.1:{server.server_address[1]}/measure.html"
        environment = dict(os.environ, DBUS_SESSION_BUS_ADDRESS="/dev/null")
        answer = subprocess.run(
            browser_command() + ["--virtual-time-budget=60000", "--dump-dom", address],
            capture_output=True,
            text=True,
            check=False,
            env=environment,
        )
        server.shutdown()
    found = re.search(r'<pre id="result">(.*?)</pre>', answer.stdout, re.S)
    if not found or found.group(1) == "pending":
        sys.exit("the browser gave no measurement: " + answer.stderr[-300:])
    result = json.loads(html.unescape(found.group(1)))
    print(f"web: {len(pages)} pages at {WIDTHS}: {result['measured']} measurements")
    if not pages:
        result["findings"].append("the site has no page")
    fail(result["findings"])


# ---- epub --------------------------------------------------------------------------------------------


def check_epub(path, epubcheck=None):
    findings = []
    with zipfile.ZipFile(path) as book:
        names = book.namelist()
        package = next((n for n in names if n.endswith(".opf")), None)
        opf = book.read(package).decode() if package else ""
        if 'properties="nav"' not in opf:
            findings.append("no navigation document")
        if not re.search(r"<dc:language[^>]*>\s*\w", opf):
            findings.append("no language")
        if not any("title_page" in n or "title" in n for n in names):
            findings.append("no title page")
        css = "".join(book.read(n).decode() for n in names if n.endswith(".css"))
        if "pre-wrap" not in css:
            findings.append("the stylesheet does not wrap code")
        if (
            not re.search(
                r"pre\.docs-code \.line::before \{[^}]*content: \"\\00BB", css
            )
            or "text-indent: -" not in css
        ):
            findings.append(
                "the stylesheet gives a wrapped code line no continuation mark or no hanging indent"
            )
        for fixed in re.findall(r"(?<![-\w])width:\s*\d+(?:px|pt|cm|mm|in)", css):
            findings.append("the stylesheet fixes a width: " + fixed)
        for name in names:
            if name.endswith((".xhtml", ".html")):
                for image in re.findall(r"<img\b[^>]*>", book.read(name).decode()):
                    if not re.search(r'\balt="[^"]+"', image):
                        findings.append(f"a picture has no alternative text in {name}")
    if epubcheck:
        answer = run([epubcheck, str(path)])
        for line in (answer.stdout + answer.stderr).splitlines():
            if line.startswith(("ERROR", "FATAL")):
                print("  " + line[:220])
        summary = (answer.stdout + answer.stderr).strip().splitlines()[-1:]
        print("epubcheck: " + " ".join(summary))
        if answer.returncode != 0:
            findings.append(
                "epubcheck reports errors: "
                + " | ".join((answer.stdout + answer.stderr).strip().splitlines()[:4])
            )
    else:
        print("epubcheck: not run")
    fail(findings)


# ---- figures -----------------------------------------------------------------------------------------


# A card figure is a loop of two ranges, "idle" and "active". What a loop may do:
LOOP_RANGES = {"idle", "active"}
LOOP_DRIFT = (
    0.04  # the share of the figure's width that a part which is seen at rest may move
)
LOOP_GROWTH = 8  # the percent that a part may grow about its point
LOOP_TURN = 20  # the degrees that a part may turn about its point
LOOP_DIMMEST = 20  # the lowest opacity, in percent, of a part that is seen at rest


def loop_findings(name, data):
    """What is wrong with a card figure's loop, or nothing. Every part is at rest where a range starts and
    ends, so either range repeats with no jump; a part that is seen at rest moves only a little; and the loop
    uses shape layers alone, with no expression, image, text or precomposition."""
    findings = []
    ends = sorted(
        {0}
        | {marker["tm"] + marker["dr"] for marker in data["markers"]}
        | {marker["tm"] for marker in data["markers"]}
    )
    if data.get("assets"):
        findings.append(f"{name}: a loop carries no image and no precomposition")
    if '"x":"' in json.dumps(data, separators=(",", ":")):
        findings.append(f"{name}: a loop uses no expression")
    for layer in data["layers"]:
        who = f"{name}: the part '{layer.get('nm')}'"
        if layer.get("ty") != 4:
            findings.append(f"{who} is not a shape layer")
            continue
        animated = {
            key: value["k"] for key, value in layer["ks"].items() if value.get("a") == 1
        }
        rest_seen = True
        for key, keys in animated.items():
            at = {frame["t"]: frame["s"] for frame in keys}
            values = [at.get(end) for end in ends]
            if None in values:
                findings.append(f"{who} has no key where a range starts or ends")
                continue
            if any(value != values[0] for value in values):
                findings.append(
                    f"{who} is not at rest where a range starts and ends: the loop jumps"
                )
            if key == "o" and values[0] == [0]:
                rest_seen = False
        for key, keys in animated.items():
            rest = keys[0]["s"]
            far = max(
                max(abs(a - b) for a, b in zip(frame["s"], rest)) for frame in keys
            )
            if key == "p" and rest_seen and far > LOOP_DRIFT * data["w"]:
                findings.append(
                    f"{who} moves {far:g} units; a part that is seen at rest moves at most {LOOP_DRIFT * data['w']:g}"
                )
            if key == "r" and far > LOOP_TURN:
                findings.append(
                    f"{who} turns {far:g} degrees; a part turns at most {LOOP_TURN}"
                )
            if key == "s" and far > LOOP_GROWTH:
                findings.append(
                    f"{who} grows {far:g} percent; a part grows at most {LOOP_GROWTH}"
                )
            if (
                key == "o"
                and rest_seen
                and min(frame["s"][0] for frame in keys) < LOOP_DIMMEST
            ):
                findings.append(
                    f"{who} goes under {LOOP_DIMMEST} percent opacity: a part that is seen does not flash"
                )
    return findings


def check_figures(directory, svg2png, lottie2gif):
    directory = Path(directory)
    findings = []
    svgs, lotties = sorted(directory.glob("*.svg")), sorted(directory.glob("*.json"))
    with tempfile.TemporaryDirectory() as scratch:
        for svg in svgs:
            try:
                root = ElementTree.parse(svg).getroot()
            except ElementTree.ParseError as error:
                findings.append(f"{svg.name}: not XML: {error}")
                continue
            for element in root.iter():
                tag = element.tag.split("}")[-1]
                if tag not in SVG_ELEMENTS:
                    findings.append(
                        f"{svg.name}: <{tag}> is outside the subset ThorVG is asked to draw"
                    )
                for attribute in element.attrib:
                    if attribute.split("}")[-1] not in SVG_ATTRIBUTES:
                        findings.append(
                            f"{svg.name}: the attribute {attribute} is outside the subset"
                        )
            copy = Path(scratch, svg.name)
            copy.write_bytes(svg.read_bytes())
            run([svg2png, str(copy)])
            if not copy.with_suffix(".png").exists():
                findings.append(f"{svg.name}: ThorVG did not draw it")
        loops = 0
        for lottie in lotties:
            size = []
            try:
                data = json.loads(lottie.read_text())
                if not data.get("markers"):
                    findings.append(f"{lottie.name}: no marker for each step")
                elif {marker.get("cm") for marker in data["markers"]} == LOOP_RANGES:
                    loops += 1
                    findings += loop_findings(lottie.name, data)
                    # A loop is small and there are many: ThorVG plays each at half its size and at its own rate.
                    size = [
                        "-r",
                        f"{data['w'] // 2}x{data['h'] // 2}",
                        "-f",
                        str(data["fr"]),
                    ]
            except json.JSONDecodeError as error:
                findings.append(f"{lottie.name}: not JSON: {error}")
            copy = Path(scratch, lottie.name)
            copy.write_bytes(lottie.read_bytes())
            answer = subprocess.run(
                [lottie2gif, copy.name] + size,
                capture_output=True,
                text=True,
                check=False,
                cwd=scratch,
            )
            if (
                not copy.with_suffix(".gif").exists()
                or "Failed" in answer.stdout + answer.stderr
            ):
                findings.append(f"{lottie.name}: ThorVG did not play it")
    print(f"figures: {len(svgs)} SVG, {len(lotties)} Lottie, of which {loops} loops")
    if not svgs:
        findings.append("no figure to check")
    fail(findings)


# ---- names -------------------------------------------------------------------------------------------

GENERAL = {
    "an e-mail address": r"[\w.+-]+@[\w-]+\.[\w.-]+",
    "an IP address": r"\b(?:\d{1,3}\.){3}\d{1,3}\b",
    "a token": r"\b(?:gh[pousr]_\w{20,}|github_pat_\w{20,}|hvs\.\w{20,}|FlyV1 \S{20,})",
    "a private key": r"-----BEGIN [A-Z ]*PRIVATE KEY-----",
    "a tailnet name": r"\b[\w-]+\.ts\.net\b",
    "a path outside the repository": r"(?:/home/\w+|/mnt/[\w-]+|[A-Z]:\\Users\\)",
}


def output_texts(directory):
    """The text of every output, with the lines of its own licence files taken out."""
    directory = Path(directory)
    texts = {}
    for page in directory.rglob("*.html"):
        texts[str(page.relative_to(directory))] = html.unescape(
            re.sub(
                r"<script.*?</script>|<style.*?</style>|<[^>]+>",
                " ",
                page.read_text(errors="replace"),
                flags=re.S,
            )
        )
    for book in directory.rglob("*.epub"):
        with zipfile.ZipFile(book) as archive:
            texts[str(book.relative_to(directory))] = " ".join(
                html.unescape(
                    re.sub(r"<[^>]+>", " ", archive.read(n).decode(errors="replace"))
                )
                for n in archive.namelist()
                if n.endswith((".xhtml", ".html", ".opf", ".ncx"))
            )
    for document in directory.rglob("*.pdf"):
        texts[str(document.relative_to(directory))] = run(
            ["pdftotext", "-layout", str(document), "-"]
        ).stdout
    return texts


def pdf_source(document):
    """The Typst source of a PDF, without the marks Typst needs before a sign: beside the PDF as the renderer
    leaves it, or beside a PDF of the same bytes in a set that DOCUMENTATION_SETS names. None if there is none."""
    places = [document.parent] + [
        Path(place)
        for place in os.environ.get("DOCUMENTATION_SETS", "").split(":")
        if place
    ]
    for place in places:
        twin = place / document.name
        sources = sorted((place / "typst-source.checks").glob("*.typ"))
        if sources and twin.is_file() and twin.read_bytes() == document.read_bytes():
            text = "\n".join(source.read_text(errors="replace") for source in sources)
            return re.sub(r"\\([^\w\s]|_)", r"\1", text.replace("\u200b", ""))
    return None


def check_names(directory, list_file):
    names = [
        line.strip()
        for line in Path(list_file).read_text().splitlines()
        if line.strip() and not line.startswith("#")
    ]
    public_file = Path(list_file).with_name("documentation_public_repositories.txt")
    public = {
        line.strip().lower()
        for line in public_file.read_text().splitlines()
        if line.strip() and not line.startswith("#")
    }
    # The longest organisation first, so that one whose name starts another is not read for it.
    organisations = sorted(
        {entry.split("/")[0] for entry in public}, key=len, reverse=True
    )
    repository_pattern = (
        r"(?<![\w-])("
        + "|".join(re.escape(name) for name in organisations)
        + r")/\u200b?([\w.-]+)"
    )
    public_names = re.compile(
        r"(?<![\w-])(?:"
        + "|".join(
            re.escape(entry).replace("/", "/\u200b?")
            for entry in sorted(public, key=len, reverse=True)
        )
        + r")(?![\w-])",
        re.I,
    )
    allowed = []
    findings = []
    texts = output_texts(directory)
    for where, text in texts.items():
        # A name that the PDF breaks over two lines after a separator is read as one name.
        text = re.sub(r"([-/_])[ \t]*\n[ \t]*", r"\1", text.replace("\u200b", ""))
        for kind, pattern in GENERAL.items():
            for hit in sorted(set(re.findall(pattern, text))):
                findings.append(f"{where}: {kind}: {hit[:8]}...")
        # In a table of a PDF a name breaks where a line of its cell ends, and the text of the next column
        # follows it. So the names of a PDF are read in the source that Typst made it from, which holds each
        # name whole. The other patterns are read in the PDF's own text, above.
        if where.endswith(".pdf"):
            source = pdf_source(Path(directory) / where)
            if source is None:
                findings.append(f"{where}: no Typst source to read its names in")
                continue
            text = source
        for allowance in allowed:
            text = text.replace(allowance, " ")
        # The full name of a public repository may hold a listed word; alone, the word is still refused.
        unlisted = public_names.sub(" ", text)
        for name in names:
            if re.search(
                r"(?<![\w-])" + re.escape(name) + r"(?![\w-])", unlisted, re.I
            ):
                findings.append(f"{where}: the listed name '{name}'")
        # A repository of a known organisation may be named only if it is on the list of public ones.
        for organisation, repository in sorted(
            set(re.findall(repository_pattern, text, re.I))
        ):
            repository = repository.rstrip(".")
            if f"{organisation}/{repository}".lower() not in public:
                findings.append(
                    f"{where}: the repository '{organisation}/{repository}' is not on the list of public ones"
                )
    for shipped in Path(directory).rglob("*"):
        if shipped.name in (Path(list_file).name, public_file.name):
            findings.append(f"the list file itself is in the output: {shipped}")
    print(
        f"names: {len(texts)} outputs, {len(names)} listed names, {len(GENERAL)} general patterns"
    )
    fail(findings)


# ---- same --------------------------------------------------------------------------------------------


def check_same(directory, values="required"):
    texts = output_texts(directory)

    def squeeze(text):
        return re.sub(r"\s+|\u200b", "", text)

    places = set()
    for page in Path(directory).rglob("*.html"):
        for title in re.findall(
            r'class="source-value"[^>]*title="([^"]+)"',
            page.read_text(errors="replace"),
        ):
            for place in html.unescape(title).split(";"):
                if ", line " in place and "checks it against" not in place:
                    places.add(place.strip())
    findings = []
    others = {
        where: squeeze(text)
        for where, text in texts.items()
        if where.endswith((".epub", ".pdf"))
    }
    if len(others) < 2:
        findings.append("the EPUB or the PDF is missing")
    for place in sorted(places):
        for where, text in others.items():
            if squeeze(place) not in text:
                findings.append(f"{where} does not show the source place: {place}")
    print(
        f"same: {len(places)} source places of the website looked for in {sorted(others)}"
    )
    if not places and values == "required":
        findings.append("the website shows no source place")
    fail(findings)


# ---- anchors ----------------------------------------------------------------------------------------


def heading_identifiers(page):
    """The identifiers of the headings of a Markdown page, under the rule of the book (Pandoc) and under the
    rule of the hosting site. A heading that starts with a digit or holds a full stop gets two different ones."""
    book, site = set(), set()
    counts = {"book": {}, "site": {}}
    fenced = False
    for line in Path(page).read_text().splitlines():
        if line.startswith("```"):
            fenced = not fenced
        found = None if fenced else re.match(r"^#{1,6}\s+(.*?)\s*$", line)
        if not found:
            continue
        title = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", found.group(1))
        title = re.sub(r"\[(`[^`]*`)\](?:\[[^\]]*\])?", r"\1", title)
        plain = re.sub(r"[`*]", "", title).strip().lower()
        as_book = (
            re.sub(
                r"^[^a-z]+", "", re.sub(r"\s+", "-", re.sub(r"[^\w\s.\-]", "", plain))
            )
            or "section"
        )
        as_site = re.sub(r"[^\w _-]", "", title.strip().lower()).replace(" ", "-")
        for rule, identifier, known in (
            ("book", as_book, book),
            ("site", as_site, site),
        ):
            seen = counts[rule].get(identifier, 0)
            counts[rule][identifier] = seen + 1
            known.add(identifier if seen == 0 else f"{identifier}-{seen}")
    return book, site


def check_anchors(directory):
    directory = Path(directory)
    identifiers = {
        page.name: heading_identifiers(page) for page in directory.glob("*.md")
    }
    findings, count = [], 0
    for page in sorted(directory.glob("*.md")):
        text = re.sub(r"```.*?```", "", page.read_text(), flags=re.S)
        links = re.findall(r"\]\(([A-Za-z0-9_]+\.md)?#([^)\s]+)\)", text)
        links += re.findall(r"^\[[^\]]+\]: ([A-Za-z0-9_]+\.md)?#(\S+)$", text, re.M)
        for target, anchor in links:
            target = target or page.name
            if target not in identifiers:
                continue
            count += 1
            book, site = identifiers[target]
            if anchor not in book:
                findings.append(
                    f"{page.name}: #{anchor} is no heading of {target} in the book"
                )
            if anchor not in site:
                findings.append(
                    f"{page.name}: #{anchor} is no heading of {target} on the hosting site"
                )
    print(
        f"anchors: {count} links to headings in {len(identifiers)} pages, each under two rules"
    )
    fail(findings)


# ---- landings ----------------------------------------------------------------------------------------


def landings_of(parts, link, place):
    """How often each page links into each page. A part is a stretch of a bound document; a page starts at the
    identifier of its title."""
    page, where, found = "", {}, []
    for part in parts:
        for hit in re.finditer(place + "|" + link, part, re.M):
            name = hit.group("place")
            if name:
                if name.startswith("page-"):
                    page = name[len("page-") :]
                where.setdefault(name, page)
            elif not hit.group("link").startswith("page-"):
                found.append((page, hit.group("link")))
    return Counter((source, where.get(target, "nowhere")) for source, target in found)


def check_landings(directory, design):
    directory, findings = Path(directory), []
    wanted = Counter()
    for page in Path(design).glob("*.md"):
        if "_list_" in page.name:
            continue  # the PDF leaves the lists out
        text = re.sub(r"```.*?```", "", page.read_text(), flags=re.S)
        addresses = dict(re.findall(r"^\[([^\]]+)\]: (\S*#\S+)$", text, re.M))
        targets = re.findall(r"\]\(((?:[A-Za-z0-9_]+\.md)?#[^)\s]+)\)", text)
        for words, name in re.findall(r"\[([^\[\]]+)\]\[([^\[\]]*)\]", text):
            targets += (
                [addresses[name or words]] if (name or words) in addresses else []
            )
        for target in targets:
            if not target.startswith("http"):
                file = target.split("#")[0] or page.name
                names = [
                    "index" if name == "CORE.md" else name[: -len(".md")]
                    for name in (page.name, file)
                ]
                wanted[tuple(names)] += 1
    bound = {}
    for source in directory.glob("typst-source.checks/*.typ"):
        bound["PDF"] = landings_of(
            [source.read_text()], r"#link\(<(?P<link>[^>]+)>\)", r"^<(?P<place>[^>]+)>$"
        )
    for book in directory.glob("*.epub"):
        with zipfile.ZipFile(book) as archive:
            chapters = [
                archive.read(name).decode()
                for name in sorted(archive.namelist())
                if re.search(r"/ch\d+\.xhtml$", name)
            ]
        bound["EPUB"] = landings_of(
            chapters, r'href="[^"#:]*#(?P<link>[^"]+)"', r'\sid="(?P<place>[^"]+)"'
        )
    for name, found in bound.items():
        for pair in sorted((found - wanted) | (wanted - found)):
            if "_list_" not in pair[0]:
                findings.append(
                    f"{name}: {pair[0]} lands on {pair[1]} {found[pair]} times, and its page asks for it {wanted[pair]} times"
                )
    if not bound:
        findings.append("no EPUB and no PDF source to read")
    print(f"landings: {sum(wanted.values())} links to headings, in {', '.join(bound)}")
    fail(findings)


# ---- links -------------------------------------------------------------------------------------------


def refused_address(address, public, allowed):
    """Why the text of a page may not link to an address outside the site, or nothing."""
    if address in allowed:
        return ""
    if not address.startswith(HOST):
        return "an outside address"
    wrong = shape(address, public)
    if wrong:
        return wrong
    if len(address[len(HOST) :].split("/")) > 2:
        return "an address that documentation_links.tsv does not record"
    return ""


@lru_cache(maxsize=None)
def identifiers_of(page):
    """The identifiers of a built page. Thousands of links land on a few pages, so each page is read once."""
    return frozenset(re.findall(r'\bid="([^"]+)"', page.read_text(errors="replace")))


def check_links(site, mode="local"):
    """mode "served": the site is answered by a server that gives a file for a path and nothing for a
    directory, so a link to a directory is a link to nothing."""
    site = Path(site).resolve()
    findings, count, outside, siblings = [], 0, 0, 0
    public, allowed = set(Links().public), allowed_addresses()
    # The links of an EPUB, and those of a PDF, which are read in the source Typst made it from.
    bound = []
    for book in site.rglob("*.epub"):
        with zipfile.ZipFile(book) as archive:
            for name in archive.namelist():
                if name.endswith((".xhtml", ".html")):
                    page = archive.read(name).decode(errors="replace")
                    bound += [
                        (book.name, tag, html.unescape(address))
                        for tag, address in re.findall(
                            r'<([a-z]+)\b[^>]*?\s(?:href|src)="((?:https?:)?//[^"]+)"',
                            page,
                        )
                    ]
    for document in site.rglob("*.pdf"):
        bound += [
            (document.name, "a", address)
            for address in re.findall(
                r'#link\("(https?://[^"]+)"\)', pdf_source(document) or ""
            )
        ]
    for where, tag, address in bound:
        outside += 1
        wrong = (
            refused_address(address, public, allowed)
            if tag == "a"
            else "an outside address"
        )
        if wrong:
            findings.append(f"{where}: {wrong}: {address[:90]}")
    for page in site.rglob("*.html"):
        body = page.read_text(errors="replace")
        identifiers = set(re.findall(r'\bid="([^"]+)"', body))
        anchors = set(re.findall(r'<a\b[^>]*?\shref="([^"]+)"', body))
        # Anything but the link of a text would be asked for when the page opens.
        loaded = set(
            re.findall(r'<(?!a\b)[a-z]+\b[^>]*?\s(?:href|src)="([^"]+)"', body)
        )
        for target in re.findall(r'(?:href|src)="([^"]+)"', body):
            text_link = target in anchors and target not in loaded
            target = html.unescape(target)
            if re.match(r"^(?:[a-z]+:|//|#$)", target):
                if re.match(r"^(?:https?:)?//", target):
                    outside += 1
                    wrong = (
                        refused_address(target, public, allowed)
                        if text_link
                        else "an outside address"
                    )
                    if wrong:
                        findings.append(f"{page.name}: {wrong}: {target[:90]}")
                continue
            count += 1
            path, _, anchor = target.partition("#")
            served_root = os.environ.get("DOCUMENTATION_SITE_ROOT")
            if (
                target == "/"
                and served_root
                and page == Path(served_root).resolve() / "documents" / "index.html"
            ):
                # The landing page alone names the front page of the site, which the editor's build brings.
                continue
            if path.startswith("/") and served_root:
                # A path from the root of the served site, as a 404 page must write its links.
                resolved = (Path(served_root) / path.lstrip("/")).resolve()
                if not resolved.is_file():
                    findings.append(
                        f"{page.name}: a link to nothing from the root of the site: {target}"
                    )
                continue
            resolved = (page.parent / path).resolve() if path else page
            if site not in resolved.parents and resolved != site:
                # A set may link to a page of a set that is published beside it. Alone, the set cannot say
                # whether that page is there: the check of the bundle, which holds the sets together, does.
                parts = os.path.relpath(resolved, site).split(os.sep)
                steps = [part for part in parts if part != ".."]
                # The directory that would hold the sets together: as far above this set as the link climbs.
                home = site.parents[len(parts) - len(steps) - 1]
                if not steps or steps[0] not in SIBLING_SETS or not text_link:
                    findings.append(f"{page.name}: a link leaves the site: {target}")
                elif not (home / steps[0]).is_dir():
                    siblings += 1
                elif not resolved.is_file():
                    findings.append(
                        f"{page.name}: a link to nothing in the set beside this one: {target}"
                    )
                elif anchor and anchor not in identifiers_of(resolved):
                    findings.append(
                        f"{page.name}: a link to a missing place in the set beside this one: {target}"
                    )
                else:
                    siblings += 1
            elif not resolved.exists():
                findings.append(f"{page.name}: a link to nothing: {target}")
            elif mode == "served" and resolved.is_dir():
                findings.append(
                    f"{page.name}: a link to a directory, which the server does not answer: {target}"
                )
            elif anchor and resolved.suffix == ".html":
                known = identifiers if resolved == page else identifiers_of(resolved)
                if anchor not in known:
                    findings.append(f"{page.name}: a link to a missing place: {target}")
    # A bundled script may name an address only if it is on this list, each with why it is harmless.
    scripts = 0
    for script in site.rglob("*.js"):
        scripts += 1
        for address in sorted(
            set(
                re.findall(
                    r"""https?://[^"'`\\ )<>]+""", script.read_text(errors="replace")
                )
            )
        ):
            address = address.rstrip(",;.")
            if not any(address.startswith(allowed) for allowed in SCRIPT_ADDRESSES):
                findings.append(
                    f"{script.name}: a script names an address outside the site: {address[:70]}"
                )
    print(
        f"links: {count} local links, {siblings} links to a set beside this one, {outside} links out, {scripts} scripts, {len(SCRIPT_ADDRESSES)} allowed addresses in scripts"
    )
    fail(findings)


# The directories of the sets that are published together, each beside the others.
SIBLING_SETS = {"commons", "style-guide", "glossary", "documents"}

# The addresses that the scripts of a built site carry. None is asked for by a page of the standard.
SCRIPT_ADDRESSES = {
    # The vendored ThorVG web canvas: defaults it uses only when it is given no local file or is asked to
    # load a font by name. The player gives it the local file and draws no text.
    "https://unpkg.com/@thorvg/webcanvas@1.1.4/dist/thorvg.wasm": "default place of the renderer",
    "https://cdn.jsdelivr.net/fontsource/fonts/${d}@latest/${c.subset}-${c.weight}-${c.style}.ttf": "font by name",
    "https://fontsource.org/fonts/${d}": "font by name, in a message",
    # An XML namespace is a name, not a place that is asked for.
    "http://www.w3.org/2000/svg": "namespace",
    # Quarto's own page furniture: the home pages and licences its libraries name in comments and messages,
    # and the insights script of the search box, which is off.
    "https://popper.js.org": "comment",
    "https://www.bryanbraun.com/anchorjs/": "comment",
    "https://www.algolia.com/doc/ui-libraries/autocomplete/": "message",
    "https://github.com/twbs/bootstrap/": "comment",
    "https://github.com/algolia/autocomplete": "comment",
    "https://getbootstrap.com/": "comment",
    "https://clipboardjs.com/": "comment",
    "https://cdn.jsdelivr.net/npm/search-insights@": "search insights, off",
    "https://alg.li/insights-autocomplete": "message",
    "http://www.apache.org/licenses/LICENSE-2.0": "comment",
    "http://www.algolia.com/": "comment",
    "http://wicky.nillia.ms/headroom.js": "comment",
    "http://kiro.me": "comment",
    "http://fusejs.io": "comment",
}

# ---- cards -------------------------------------------------------------------------------------------


def dump(address, *flags):
    """The page as the gate's browser leaves it after its scripts have run."""
    environment = dict(os.environ, DBUS_SESSION_BUS_ADDRESS="/dev/null")
    answer = subprocess.run(
        browser_command()
        + list(flags)
        + ["--virtual-time-budget=60000", "--dump-dom", address],
        capture_output=True,
        text=True,
        check=False,
        env=environment,
    )
    return answer.stdout


def check_cards(site, terms):
    """The cards of a built index site against its terms file: one card for one term, each with its picture in
    both schemes, its loop, its How, its Why and its anchor by DOI; and, in the browser, a loop that ThorVG
    draws in both ranges, a card that its button turns, and no loop for a reader who asks for less motion."""
    site = Path(site)
    findings = []
    wanted = {
        term["id"]
        for term in json.loads(Path(terms).read_text(encoding="utf-8"))["terms"]
    }
    found, first = {}, None
    for page in sorted(site.glob("*.html")):
        body = page.read_text(errors="replace")
        for card in re.findall(
            r'<article class="[^"]*term-card[^"]*" id="term-([^"]+)".*?</article>',
            body,
            re.S,
        ):
            found[card] = found.get(card, 0) + 1
        for identifier, card in re.findall(
            r'<article class="[^"]*term-card[^"]*" id="term-([^"]+)"(.*?)</article>',
            body,
            re.S,
        ):
            first = first or page.name
            for needed, what in (
                ('class="figure-loop"', "no loop"),
                ("<dt>How</dt>", "no How"),
                ("<dt>Why</dt>", "no Why"),
                ("<dt>Anchor</dt>", "no anchor"),
                ('href="https://doi.org/', "no DOI"),
            ):
                if needed not in card:
                    findings.append(f"the card {identifier} has {what}")
    for identifier in sorted(wanted - set(found)):
        findings.append(f"the term {identifier} has no card")
    for identifier in sorted(set(found) - wanted):
        findings.append(f"the card {identifier} is of no term")
    for identifier, count in sorted(found.items()):
        if count > 1:
            findings.append(f"the term {identifier} has {count} cards")
    drawn = site / "figures-generated.checks"
    for identifier in sorted(wanted):
        for form in ("light.svg", "dark.svg", "light.json", "dark.json"):
            if not (drawn / f"card-{identifier}.{form}").is_file():
                findings.append(f"the card {identifier} has no figure file {form}")
    if first:
        server = ThreadingHTTPServer(
            ("127.0.0.1", 0), partial(QuietHandler, directory=str(site))
        )
        threading.Thread(target=server.serve_forever, daemon=True).start()
        address = f"http://127.0.0.1:{server.server_address[1]}/{first}"
        # A dense screen shows a loop that is drawn at the size of its pixels and not at that of its picture.
        moving = re.search(
            r'data-card-test="([^"]*)"',
            dump(address + "#card-test", "--force-device-scale-factor=2"),
        )
        still = re.search(
            r'data-card-test="([^"]*)"',
            dump(address + "#card-test-still", "--force-prefers-reduced-motion"),
        )
        server.shutdown()
        moving, still = (moving.group(1) if moving else "no answer"), (
            still.group(1) if still else "no answer"
        )
        print(f"cards: the browser on {first}: {moving} | {still}")
        if (
            not moving.startswith("whole; drawn idle and active")
            or "turned: true; pressed: true" not in moving
        ):
            findings.append(
                f"the first card's loop is not drawn in both ranges, or its button does not turn it: {moving}"
            )
        if not still.startswith("still: 0 loops; turned: true"):
            findings.append(
                f"with less motion asked for, a loop runs or the card does not turn: {still}"
            )
    else:
        findings.append("the site has no card")
    print(f"cards: {len(found)} cards for {len(wanted)} terms")
    fail(findings)


CHECKS = {
    "cards": check_cards,
    "pdf": check_pdf,
    "web": check_web,
    "epub": check_epub,
    "figures": check_figures,
    "names": check_names,
    "same": check_same,
    "links": check_links,
    "anchors": check_anchors,
    "landings": check_landings,
}

if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in CHECKS:
        sys.exit(__doc__)
    CHECKS[sys.argv[1]](*sys.argv[2:])

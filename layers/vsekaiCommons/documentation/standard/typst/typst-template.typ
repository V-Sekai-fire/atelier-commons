// SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
// SPDX-License-Identifier: Apache-2.0
//
// typst-template.typ
//
// The PDF form of the documentation standard. Every colour, size, radius and space is read from the
// design system's tokens (vendor/design/dist), so this file holds no colour and no size of its own.
// A token length is in CSS pixels; a CSS pixel is 0.75 pt.

#let standard-root = "/_extensions/docs-standard/"
#let tokens = json(standard-root + "vendor/design/dist/tokens.paper-and-ink.flat.json")
#let settings = json(standard-root + "settings.json")

#let px(name) = float(tokens.at(name).replace("px", "")) * settings.at("css-pixel-pt") * 1pt
#let number(name) = float(tokens.at(name))
#let colour(name) = rgb(tokens.at(name))
#let family(name) = tokens.at(name).split(",").first().trim().trim("'")

#let sans = family("font.family.sans")
#let mono = family("font.family.mono")

// The margin is the border of a drawing sheet plus the space between a window's edge and its content.
// The design system has no token for a page margin; these two are its nearest.
#let page-margin = px("drawing.frame.border") + px("space.page")

// The line that says where a value, a table or a listing came from.
#let docs-source(body) = block(above: px("space.row"), below: px("space.row"), {
  set text(font: mono, size: px("font.size.label"), fill: colour("color.mute"))
  set par(justify: false)
  body
})

// A callout: a word in the colour of its state, and an edge. The word says the state; colour alone never
// does, so the callout holds in greyscale.
#let docs-callout(kind, body) = {
  let states = (
    note: ("Note", "color.note"),
    warning: ("Warning", "color.warn"),
    important: ("Important", "color.bad"),
    tip: ("Tip", "color.good"),
    caution: ("Caution", "color.warn"),
  )
  let state = states.at(kind, default: states.note)
  block(
    width: 100%,
    breakable: false,
    inset: (left: px("space.card-x"), rest: px("space.row")),
    stroke: (left: px("drawing.line.wide") + colour(state.at(1))),
    {
      text(weight: int(number("font.weight.heading")), fill: colour(state.at(1)), state.at(0))
      parbreak()
      body
    },
  )
}

#let docs(
  title: none,
  subtitle: none,
  edition: none,
  lang: "en",
  section-numbering: none,
  doc,
) = {
  set document(title: title)
  set page(
    paper: settings.at("paper"),
    margin: page-margin,
    // A value is often a number, so its footnote is marked with a letter, and the letters start again on each page.
    header: counter(footnote).update(0),
    footer: context align(center, text(
      font: mono,
      size: px("drawing.frame.zone-mark"),
      fill: colour("color.mute"),
      counter(page).display(),
    )),
  )
  // Widows and orphans cost as much as Typst allows; the gate counts the ones that remain.
  set text(
    font: sans,
    size: px("font.size.card-heading"),
    fill: colour("color.ink"),
    lang: lang,
    costs: (orphan: 100%, widow: 100%),
    // A word is never broken with a hyphen: a symbol or a path must read as the source writes it.
    hyphenate: false,
  )
  set par(justify: false, leading: (number("font.leading.lede") - 0.7) * 1em, spacing: px("space.gap"))
  set heading(numbering: section-numbering)
  // A heading below the third level has no number: a number of four parts reads as an address.
  show heading.where(level: 4): set heading(numbering: none)
  show heading.where(level: 5): set heading(numbering: none)
  show heading.where(level: 6): set heading(numbering: none)
  show heading: set text(weight: int(number("font.weight.heading")), fill: colour("color.heading"))
  show heading: set block(above: px("space.gap") * 2, below: px("space.gap"))
  show heading.where(level: 1): it => {
    pagebreak(weak: true)
    set text(size: px("font.size.big"))
    it
  }
  show heading.where(level: 2): set text(size: px("font.size.panel-heading"))
  show heading.where(level: 3): set text(size: px("font.size.card-heading"))
  show link: set text(fill: colour("color.lit"))

  // Code. A block keeps its padding on every side and stays inside the text block. The Lua wraps the
  // lines of a block to the measure before Typst sees them, and gives inline code its places to break.
  // The lines are set here one by one, so no other rule puts a second box inside this one. Ligatures are
  // off: two hyphens stay two hyphens.
  show raw: set text(font: mono, size: px("font.size.label"), ligatures: false, features: (calt: 0, liga: 0))
  show raw.where(block: true): it => block(
    width: 100%,
    fill: colour("color.sunken"),
    radius: px("radius.control"),
    inset: px("space.button-x"),
    {
      set par(justify: false, leading: 0.6em, spacing: 0.6em)
      it.lines.join(linebreak())
    },
  )

  // Tables: a rule under each row, a muted head, numbers of the head repeated on each page.
  set table(
    stroke: (x, y) => (bottom: px("border.width") + colour("color.rule")),
    inset: (x: px("space.row"), y: px("space.row")),
  )
  // A row stays on one page: a cell divided between two pages leaves a line of it alone on one of them.
  set table.cell(breakable: false)
  show table.cell.where(y: 0): set text(size: px("font.size.label"), fill: colour("color.mute"))
  show table.cell: set par(justify: false, leading: (number("font.leading.text") - 0.7) * 1em)
  show figure: set block(breakable: true)
  show figure.caption: set text(size: px("font.size.label"), fill: colour("color.mute"))
  set footnote(numbering: "a")
  set footnote.entry(separator: line(length: 30%, stroke: px("border.width") + colour("color.rule")))
  show footnote.entry: set text(size: px("font.size.hint"), fill: colour("color.mute"))
  show image: set image(width: 100%)

  // The title page.
  if title != none {
    page(footer: none, {
      v(1fr)
      if subtitle != none {
        text(size: px("font.size.card-heading"), fill: colour("color.kicker"), subtitle)
        parbreak()
      }
      text(size: px("font.size.big"), weight: int(number("font.weight.heading")), fill: colour("color.heading"), title)
      v(2fr)
      if edition != none {
        text(font: mono, size: px("font.size.label"), fill: colour("color.mute"), edition)
      }
    })
  }
  outline(depth: 2)
  doc
}

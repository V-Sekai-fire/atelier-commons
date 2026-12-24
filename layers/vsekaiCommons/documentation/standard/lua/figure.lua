-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- figure.lua
--
-- The shortcodes that draw a figure from source data, in the visual language of figure_lib.lua. A figure
-- states no fact that is typed into a page: its labels, counts, sizes and order come from the file that
-- owns them, its caption names that file and its lines, and the table it was drawn from follows it.
--
--   {{< runner alias containing=MEMBER total="alias:SYMBOL" title="..." alt="..." >}}
--       the members of an enum of offsets as the parts of one runner
--   {{< steps "WORDS|out|alias:SYMBOL" ... title="..." alt="..." left="..." right="..." unit="..." >}}
--       numbered panels, each a move between two boxes with a number from a source
--   {{< pictograms alt="..." >}}
--       the legend of the pictograms

local function scriptDirectory()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return pandoc.path.directory(source)
end

local lib = dofile(pandoc.path.join({ scriptDirectory(), "source_lib.lua" }))
local present = dofile(pandoc.path.join({ scriptDirectory(), "source_present.lua" }))
local draw = dofile(pandoc.path.join({ scriptDirectory(), "figure_lib.lua" }))

local FIGURE_DIRECTORY = "figures-generated"
local FIGURE_WIDTH = 720

local function text(value)
	if value == nil then
		return nil
	end
	local result = pandoc.utils.stringify(value)
	if result == "" then
		return nil
	end
	return result
end

local function isWeb()
	return quarto.doc.is_format("html") and not quarto.doc.is_format("epub")
end

local function write(name, content)
	local directory = pandoc.path.join({ quarto.project.directory, FIGURE_DIRECTORY })
	pandoc.system.make_directory(directory, true)
	local handle = assert(io.open(pandoc.path.join({ directory, name }), "wb"))
	handle:write(content)
	handle:close()
	return FIGURE_DIRECTORY .. "/" .. name
end

local function cell(inlines)
	return { pandoc.Plain(inlines) }
end

local function plainTable(headers, rows)
	local headerCells, aligns, widths = {}, {}, {}
	for index, header in ipairs(headers) do
		headerCells[index] = cell({ pandoc.Str(header) })
		aligns[index] = pandoc.AlignDefault
		widths[index] = 0
	end
	return pandoc.utils.from_simple_table(pandoc.SimpleTable({}, aligns, widths, headerCells, rows))
end

-- The figure on the page: the picture with its alternative text, the caption with the source, and the
-- table the picture was drawn from, so nothing is told by the picture alone.
local function place(figure, name, alt, caption, tableBlock, lottie)
	figure:check()
	local light = write(name .. ".light.svg", figure:svg("light", alt, alt))
	local dark = write(name .. ".dark.svg", figure:svg("dark", alt, alt))
	local attributes = {}
	local embedded = {}
	if lottie then
		-- The Lottie is written beside the SVG for the checks, and placed in the page itself for the
		-- player, so the website fetches nothing to play it.
		attributes["data-lottie"] = "true"
		for _, scheme in ipairs({ "light", "dark" }) do
			local json = figure:lottie(scheme, name, lottie.names, lottie.description)
			write(name .. "." .. scheme .. ".json", json)
			embedded[#embedded + 1] = pandoc.RawBlock("html",
				'<script type="application/json" class="figure-lottie" data-scheme="' .. scheme .. '">' ..
				json:gsub("</", "<\\/") .. "</script>")
		end
	end
	local pictures
	if isWeb() then
		pictures = pandoc.Div({ pandoc.Plain({
			pandoc.Image({ pandoc.Str(alt) }, light, "", pandoc.Attr("", { "scheme-light" })),
			pandoc.Image({}, dark, "", pandoc.Attr("", { "scheme-dark" }, { ["aria-hidden"] = "true" })),
		}) }, pandoc.Attr("", { "figure-picture" }))
		if lottie then
			pictures.content:extend(embedded)
			quarto.doc.add_html_dependency({
				name = "docs-figure-player",
				version = "1.0.0",
				scripts = { { path = "../js/figure_player.js", afterBody = true } },
				resources = {
					{ name = "webcanvas.js", path = "../vendor/thorvg/webcanvas.js" },
					{ name = "thorvg.wasm", path = "../vendor/thorvg/thorvg.wasm" },
					{ name = "LICENSE-thorvg.txt", path = "../vendor/thorvg/LICENSE" },
				},
			})
		end
	else
		-- The EPUB and the PDF show the static picture; a Lottie plays only on the website.
		pictures = pandoc.Div({ pandoc.Plain({ pandoc.Image({ pandoc.Str(alt) }, light) }) }, pandoc.Attr("", { "figure-picture" }))
	end
	return present.finish(pandoc.Div({ pictures, lib.caption(caption), tableBlock }, pandoc.Attr(name, { "source-figure" }, attributes)))
end

local function sourceWords(repositoryPath, where)
	return pandoc.Str("Source: " .. repositoryPath .. ", " .. where .. ". " .. lib.attributionText(repositoryPath))
end

-- ---- the parts runner -----------------------------------------------------------------------------------

local function runner(args, kwargs, meta)
	lib.meta = meta
	local alias = text(args[1]) or lib.fail("runner needs a source")
	local repositoryPath = lib.path(alias)
	local containing = text(kwargs["containing"]) or lib.fail("runner needs containing=")
	local chosen = nil
	for _, candidate in ipairs(lib.enums(repositoryPath)) do
		for _, member in ipairs(candidate.members) do
			if member.name == containing then
				chosen = candidate
			end
		end
	end
	if not chosen then
		lib.fail("no enum containing " .. containing .. " in " .. repositoryPath)
	end
	local total, totalInputs = lib.compute(text(kwargs["total"]) or lib.fail("runner needs total="))
	local strip = text(kwargs["strip"]) or ""
	local letter = text(kwargs["letter"]) or "A"
	local title = text(kwargs["title"]) or lib.fail("runner needs title=")
	local alt = text(kwargs["alt"]) or lib.fail("runner needs alt=")

	local parts = {}
	for index, member in ipairs(chosen.members) do
		local nextOffset = chosen.members[index + 1] and chosen.members[index + 1].value or total
		local name = member.name
		if name:sub(1, #strip) == strip then
			name = name:sub(#strip + 1)
		end
		parts[#parts + 1] = { tag = letter .. index, name = name, offset = member.value, size = nextOffset - member.value, line = member.line }
	end

	-- Each part is as wide as its name needs, plus a share for its size. Parts flow into rows.
	local margin, pad, partHeight, sprue = draw.gap, draw.gap, 58, 22
	local inner = FIGURE_WIDTH - 2 * margin - 2 * pad
	local rows, row, used = {}, {}, 0
	for _, part in ipairs(parts) do
		local words = part.size .. " BYTES AT " .. part.offset
		part.words = words
		part.width = math.max(draw.textWidth(part.name, draw.textHeight), draw.textWidth(words, draw.textHeight - 1)) + 2 * pad + part.size * 1.5
		if used + part.width > inner and #row > 0 then
			rows[#rows + 1] = row
			row, used = {}, 0
		end
		row[#row + 1] = part
		used = used + part.width + pad
	end
	rows[#rows + 1] = row
	local top = margin + draw.headHeight + pad
	local height = top + #rows * (sprue + partHeight + pad) + pad + margin
	local figure = draw.new(FIGURE_WIDTH, height, lib.fail)
	figure:text(margin, margin + draw.headHeight, "RUNNER " .. letter .. "  " .. title .. "  " .. total .. " BYTES", draw.headHeight)
	figure:rect(margin, top, FIGURE_WIDTH - 2 * margin, height - top - margin, { stroke = "ink", width = "wide" })
	local y = top + pad
	for _, partsOfRow in ipairs(rows) do
		-- The sprue of the row, with two gates down to each part.
		figure:line(margin, y + sprue / 2, FIGURE_WIDTH - margin, y + sprue / 2, { stroke = "ink", width = "wide" })
		local x = margin + pad
		for _, part in ipairs(partsOfRow) do
			local boxTop = y + sprue
			figure:line(x + part.width * 0.25, y + sprue / 2, x + part.width * 0.25, boxTop, { stroke = "ink", width = "narrow" })
			figure:line(x + part.width * 0.75, y + sprue / 2, x + part.width * 0.75, boxTop, { stroke = "ink", width = "narrow" })
			figure:rect(x, boxTop, part.width, partHeight, { stroke = "ink", fill = "sunken", width = "wide" })
			local tagWidth = draw.textWidth(part.tag, draw.textHeight) + draw.row * 2
			figure:rect(x, boxTop, tagWidth, draw.textHeight + draw.row * 2, { stroke = "lit", fill = "card", width = "wide" })
			figure:text(x + draw.row, boxTop + draw.row + draw.textHeight, part.tag, draw.textHeight, { role = "lit" })
			figure:text(x + pad, boxTop + 36, part.name, draw.textHeight)
			figure:text(x + pad, boxTop + 50, part.words, draw.textHeight - 1, { role = "mute" })
			x = x + part.width + pad
		end
		y = y + sprue + partHeight + pad
	end

	local tableRows = {}
	for _, part in ipairs(parts) do
		tableRows[#tableRows + 1] = {
			cell({ pandoc.Str(part.tag) }), cell({ pandoc.Code(part.name) }), cell({ pandoc.Str(tostring(part.offset)) }),
			cell({ pandoc.Str(tostring(part.size)) }), cell({ pandoc.Str(tostring(part.line)) }),
		}
	end
	local caption = {
		pandoc.Str("Figure: " .. title:lower() .. " as the parts of one runner. "),
		sourceWords(repositoryPath, lib.lines(chosen.firstLine, chosen.lastLine)),
		pandoc.Str(" The total is " .. lib.where(totalInputs[1]) .. "."),
	}
	return place(figure, "runner-" .. alias .. "-" .. containing:lower(), alt, caption,
		plainTable({ "Part", "Field", "Offset", "Bytes", "Line" }, tableRows))
end

-- ---- numbered steps -------------------------------------------------------------------------------------

local function steps(args, kwargs, meta)
	lib.meta = meta
	local title = text(kwargs["title"]) or lib.fail("steps needs title=")
	local alt = text(kwargs["alt"]) or lib.fail("steps needs alt=")
	local left = text(kwargs["left"]) or lib.fail("steps needs left=")
	local right = text(kwargs["right"]) or lib.fail("steps needs right=")
	local unit = text(kwargs["unit"]) or ""
	local name = text(kwargs["name"]) or lib.fail("steps needs name=")
	local list = {}
	for _, argument in ipairs(args) do
		local words, direction, reference = text(argument):match("^([^|]+)|([^|]+)|([^|]+)$")
		if not words or (direction ~= "out" and direction ~= "in") then
			lib.fail("a step is WORDS|out|alias:SYMBOL or WORDS|in|alias:SYMBOL: " .. tostring(text(argument)))
		end
		local found = lib.reference(reference)
		list[#list + 1] = { words = words, direction = direction, found = found, value = lib.format(found.value) }
	end
	if #list == 0 then
		lib.fail("steps needs at least one step")
	end

	local margin, pad, columns = draw.gap, draw.gap, 3
	local panelWidth = (FIGURE_WIDTH - 2 * margin - (columns - 1) * pad) / columns
	local panelHeight = 160
	local rowCount = math.ceil(#list / columns)
	local top = margin + draw.headHeight + pad
	local height = top + rowCount * (panelHeight + pad) - pad + margin
	local figure = draw.new(FIGURE_WIDTH, height, lib.fail)
	figure:text(margin, margin + draw.headHeight, title, draw.headHeight)
	local names = {}
	for index, item in ipairs(list) do
		local column, rowIndex = (index - 1) % columns, (index - 1) // columns
		local x = margin + column * (panelWidth + pad)
		local y = top + rowIndex * (panelHeight + pad)
		figure:rect(x, y, panelWidth, panelHeight, { stroke = "ink", width = "wide", step = index })
		-- The number of the step, boxed in the corner.
		local number = tostring(index)
		local boxSize = draw.headHeight + draw.row * 2
		figure:rect(x, y, boxSize + draw.textWidth(number, draw.headHeight) - draw.headHeight * 0.6, boxSize, { stroke = "ink", fill = "sunken", width = "wide", step = index })
		figure:text(x + draw.row, y + draw.row + draw.headHeight, number, draw.headHeight, { step = index })
		figure:text(x + boxSize + pad, y + draw.row + draw.headHeight, item.words, draw.textHeight, { step = index })
		-- Two boxes, and the arrow of the move between them with its number above it.
		local boxWidth, boxHeight, depth = 58, 40, 14
		local leftX, rightX, boxY = x + pad, x + panelWidth - pad - boxWidth - depth, y + 76
		figure:box(leftX, boxY, boxWidth, boxHeight, depth, { step = index })
		figure:box(rightX, boxY, boxWidth, boxHeight, depth, { step = index })
		figure:textCentred(leftX + boxWidth / 2, boxY + boxHeight + 16, left, draw.textHeight - 1, { role = "mute", step = index })
		figure:textCentred(rightX + boxWidth / 2, boxY + boxHeight + 16, right, draw.textHeight - 1, { role = "mute", step = index })
		local from, to = leftX + boxWidth + depth + 6, rightX - 6
		local arrowY = boxY + boxHeight / 2
		if item.direction == "out" then
			figure:arrow(from, arrowY, to, arrowY, { step = index })
		else
			figure:arrow(to, arrowY, from, arrowY, { step = index })
		end
		-- The number of the move is above both boxes, where it lies on neither.
		figure:textCentred(x + panelWidth / 2, boxY - depth * 0.6 - draw.row * 2, (unit ~= "" and (unit .. " ") or "") .. item.value, draw.textHeight, { role = "lit", step = index })
		names[#names + 1] = item.words
	end

	local tableRows, sentences = {}, {}
	for index, item in ipairs(list) do
		local direction = item.direction == "out" and (left .. " to " .. right) or (right .. " to " .. left)
		tableRows[#tableRows + 1] = {
			cell({ pandoc.Str(tostring(index)) }), cell({ pandoc.Str(item.words) }), cell({ pandoc.Str(direction) }),
			cell({ pandoc.Str(item.value) }), cell({ pandoc.Str(lib.where(item.found)) }),
		}
		sentences[#sentences + 1] = "Step " .. index .. ": " .. item.words .. ", " .. direction .. ", " .. unit .. " " .. item.value .. "."
	end
	local caption = {
		pandoc.Str("Figure: " .. title:lower() .. ", in " .. #list .. " steps. The numbers come from the files in the table. "),
		pandoc.Str(lib.attributionText(list[1].found.path)),
	}
	return place(figure, name, alt, caption,
		plainTable({ "Step", "What", "Direction", unit ~= "" and unit or "Value", "Source" }, tableRows),
		{ names = names, description = table.concat(sentences, " ") })
end

-- ---- the pictogram legend -------------------------------------------------------------------------------

local function pictograms(args, kwargs, meta)
	lib.meta = meta
	local alt = text(kwargs["alt"]) or lib.fail("pictograms needs alt=")
	local margin, size, rowHeight = draw.gap, 28, 40
	local columns = 2
	local columnWidth = (FIGURE_WIDTH - 2 * margin) / columns
	local rowsNeeded = math.ceil(#draw.pictograms / columns)
	local figure = draw.new(FIGURE_WIDTH, margin * 2 + rowsNeeded * rowHeight - (rowHeight - size), lib.fail)
	local tableRows = {}
	for index, pictogram in ipairs(draw.pictograms) do
		local x = margin + ((index - 1) % columns) * columnWidth
		local y = margin + ((index - 1) // columns) * rowHeight
		pictogram.draw(figure, x, y, size, 0)
		figure:text(x + size + draw.gap, y + size * 0.5 + draw.textHeight * 0.5, pictogram.words, draw.textHeight)
		tableRows[#tableRows + 1] = { cell({ pandoc.Code(pictogram.name) }), cell({ pandoc.Str(pictogram.words:lower()) }) }
	end
	-- The legend states no fact of the repository; the arrows inside the pictograms are not leaders.
	figure.leaders = {}
	local caption = { pandoc.Str("Figure: the legend of the pictograms. Illustrative: the pictograms are drawn by the figure library and state no fact of the repository.") }
	return place(figure, "pictograms", alt, caption, plainTable({ "Pictogram", "Meaning" }, tableRows))
end

return {
	["runner"] = runner,
	["steps"] = steps,
	["pictograms"] = pictograms,
}

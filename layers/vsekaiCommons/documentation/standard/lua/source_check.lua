-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- source_check.lua
--
-- The filter that computes equations and refuses a page whose code or equations are typed by hand.
--
--   ::: {.source-equation expr="1000 / core:TICK_HZ" where="f=core:TICK_HZ" unit="ms" expect="..."}
--   $$T = \frac{1000}{f}$$
--   :::
--
-- computes expr from the named sources, shows the result beside the formula, and fails the render when
-- expect disagrees. A fenced code block must come from the quote shortcode, and its text is compared with
-- the file again here. A display equation must be in a .source-equation. Anything else needs
-- ::: {.illustrative reason="..."} around it, and the reason is printed under it.

local function scriptDirectory()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return pandoc.path.directory(source)
end

local lib = dofile(pandoc.path.join({ scriptDirectory(), "source_lib.lua" }))
local present = dofile(pandoc.path.join({ scriptDirectory(), "source_present.lua" }))

local function isWeb()
	return quarto.doc.is_format("html") and not quarto.doc.is_format("epub")
end

local function place(found)
	if isWeb() then
		return lib.placeLink(found.path, found.symbol .. ", line " .. found.line)
	end
	return pandoc.Str(lib.where(found))
end

local function listOfPlaces(inlines, inputs)
	for index, found in ipairs(inputs) do
		if index > 1 then
			inlines[#inlines + 1] = pandoc.Str("; ")
		end
		inlines[#inlines + 1] = place(found)
	end
end

local function equation(div)
	local expression = div.attributes["expr"] or lib.fail("a source-equation needs expr=")
	local formula = nil
	div:walk({
		Math = function(math)
			formula = formula or math.text
		end,
	})
	if not formula then
		lib.fail("the source-equation of " .. expression .. " has no formula")
	end
	local value, inputs = lib.compute(expression)
	if #inputs == 0 then
		lib.fail("the expression reads no source: " .. expression)
	end
	local result = lib.format(value, nil, div.attributes["digits"])
	if div.attributes["unit"] then
		result = result .. "\\ \\text{" .. div.attributes["unit"] .. "}"
	end
	local blocks = { pandoc.Para({ pandoc.Math("DisplayMath", formula .. " = " .. result) }) }

	local where = {}
	for symbol, reference in (div.attributes["where"] or ""):gmatch("([^=;%s]+)%s*=%s*([^;%s]+)") do
		local found = lib.reference(reference)
		if #where > 0 then
			where[#where + 1] = pandoc.Str(", ")
		else
			where[#where + 1] = pandoc.Str("where ")
		end
		where[#where + 1] = pandoc.Math("InlineMath", symbol .. " = " .. lib.format(found.value))
	end
	if #where > 0 then
		blocks[#blocks + 1] = pandoc.Para(where)
	end

	local caption = { pandoc.Str("Computed from ") }
	listOfPlaces(caption, inputs)
	if div.attributes["expect"] then
		local expectedInputs = lib.expect(value, expression, div.attributes["expect"])
		caption[#caption + 1] = pandoc.Str(". The render checks the result against ")
		listOfPlaces(caption, expectedInputs)
	end
	caption[#caption + 1] = pandoc.Str(".")
	blocks[#blocks + 1] = lib.caption(caption)
	return pandoc.Div(blocks, pandoc.Attr(div.identifier, { "source-computed" }))
end

local function illustrative(div)
	local reason = div.attributes["reason"]
	if reason == nil or not reason:match("%S") then
		lib.fail("an illustrative block needs reason=")
	end
	div.content:insert(lib.caption({ pandoc.Str("Illustrative: " .. reason) }))
	return div
end

-- adoption.json of a project says what happens to a block typed by hand on each page: "fail" stops the
-- render, "report" lists the block at the end of the page. A project without the file fails on every page.
-- A set of pages that were written as plain Markdown starts on "report" and moves page by page to "fail".
local function adoption()
	local handle = io.open(pandoc.path.join({ quarto.project.directory, "adoption.json" }), "rb")
	if not handle then
		return "fail"
	end
	local settings = quarto.json.decode(handle:read("a"))
	handle:close()
	local page = pandoc.path.filename(quarto.doc.input_file)
	return (settings.pages and settings.pages[page]) or settings.default or "fail"
end

local typed = {}

-- The listed source that holds the first line of a block typed by hand, if one does.
local function whereItCouldComeFrom(blockText)
	local first = nil
	for line in blockText:gmatch("[^\n]+") do
		local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
		if #trimmed >= 12 then
			first = trimmed
			break
		end
	end
	if first then
		local aliases = {}
		for alias in pairs(lib.sources()) do
			aliases[#aliases + 1] = alias
		end
		table.sort(aliases)
		for _, alias in ipairs(aliases) do
			local path = lib.sources()[alias]
			for number, line in ipairs(lib.file(path).lines) do
				if line:find(first, 1, true) then
					return path .. ", line " .. number
				end
			end
		end
	end
	return "no listed source holds it"
end

local function handTyped(kind, blockText, message)
	if adoption() ~= "report" then
		lib.fail(message .. blockText:sub(1, 60))
	end
	typed[#typed + 1] = { kind = kind, first = (blockText:match("[^\n]+") or ""):sub(1, 70), from = whereItCouldComeFrom(blockText) }
end

-- The table of the blocks typed by hand on a page in "report".
local function typedReport()
	if #typed == 0 then
		return nil
	end
	local function cell(inlines)
		return { pandoc.Plain(inlines) }
	end
	local rows = {}
	for _, one in ipairs(typed) do
		rows[#rows + 1] = { cell({ pandoc.Str(one.kind) }), cell({ pandoc.Code(one.first) }), cell({ pandoc.Str(one.from) }) }
	end
	local simple = pandoc.SimpleTable({}, { pandoc.AlignDefault, pandoc.AlignDefault, pandoc.AlignDefault }, { 0.2, 0.45, 0.35 },
		{ cell({ pandoc.Str("Block") }), cell({ pandoc.Str("Its first line") }), cell({ pandoc.Str("The source it should come from") }) }, rows)
	io.stderr:write(string.format("TYPED %s blocks=%d\n", pandoc.path.filename(quarto.doc.input_file), #typed))
	return pandoc.Div({
		pandoc.Para({ pandoc.Strong({ pandoc.Str("Typed by hand on this page.") }),
			pandoc.Str(" These blocks are not yet taken from a source file. A typed number is not found by this list.") }),
		pandoc.utils.from_simple_table(simple),
	}, pandoc.Attr("", { "typed-by-hand" }))
end

local function verifyQuote(block)
	if not block.classes:includes("source-quote") then
		handTyped("code", block.text, "a code block is typed by hand; quote it from its file or mark it illustrative: ")
		return
	end
	local path = block.attributes["path"]
	local first = tonumber(block.attributes["first"])
	local last = tonumber(block.attributes["last"])
	if not path or not first or not last or lib.text(path, first, last) ~= block.text then
		lib.fail("a quoted block is not the text of its file: " .. tostring(path))
	end
end

function Pandoc(doc)
	lib.meta = doc.meta
	doc.blocks = doc.blocks:walk({
		traverse = "topdown",
		Div = function(div)
			if div.classes:includes("source-equation") then
				return equation(div), false
			elseif div.classes:includes("illustrative") then
				return illustrative(div), false
			end
		end,
	})
	doc.blocks:walk({
		traverse = "topdown",
		Div = function(div)
			if div.classes:includes("illustrative") or div.classes:includes("source-computed") or
				div.classes:includes("source-figure") then
				return div, false
			end
		end,
		CodeBlock = verifyQuote,
		Math = function(math)
			if math.mathtype == "DisplayMath" then
				handTyped("equation", math.text,
					"a display equation is typed by hand; put it in a source-equation or mark it illustrative: ")
			end
		end,
	})
	local report = typedReport()
	if report then
		doc.blocks:insert(report)
	end
	return present.present(doc)
end

-- A callout in the PDF and the EPUB is the standard's own part, not Quarto's: a word and an edge.
local function callout(node)
	local kind = node.type or "note"
	local blocks = pandoc.Blocks({})
	if quarto.doc.is_format("typst") then
		blocks:insert(pandoc.RawBlock("typst", '#docs-callout("' .. kind .. '")['))
		blocks:extend(quarto.utils.as_blocks(node.content))
		blocks:insert(pandoc.RawBlock("typst", "]"))
		return pandoc.Div(blocks)
	elseif quarto.doc.is_format("epub") then
		local word = kind:sub(1, 1):upper() .. kind:sub(2)
		blocks:insert(pandoc.Para({ pandoc.Strong({ pandoc.Str(word) }) }))
		blocks:extend(quarto.utils.as_blocks(node.content))
		return pandoc.Div(blocks, pandoc.Attr("", { "docs-callout", "docs-callout-" .. kind }))
	end
end

return { { Callout = callout }, { Pandoc = Pandoc } }

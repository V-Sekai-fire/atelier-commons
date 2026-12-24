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

local function verifyQuote(block)
	if not block.classes:includes("source-quote") then
		lib.fail(
			"a code block is typed by hand; quote it from its file or mark it illustrative: " ..
				block.text:sub(1, 60)
		)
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
				lib.fail(
					"a display equation is typed by hand; put it in a source-equation or mark it illustrative: " ..
						math.text:sub(1, 60)
				)
			end
		end,
	})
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

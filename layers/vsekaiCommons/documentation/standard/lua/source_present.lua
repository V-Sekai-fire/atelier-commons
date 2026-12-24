-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- source_present.lua
--
-- What the PDF and the EPUB need that the website does not: a listing wrapped to the measure, a table whose
-- columns hold their words, a caption kept with what it describes, and a callout in the standard's own form. Loaded by source_check.lua and
-- run after the checks, so a listing is compared with its file before it is wrapped.

local P = {}

local function scriptDirectory()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return pandoc.path.directory(source)
end

local function readJson(relative)
	local handle = assert(io.open(pandoc.path.join({ scriptDirectory(), "..", relative }), "rb"))
	local data = quarto.json.decode(handle:read("a"))
	handle:close()
	return data
end

local settings = readJson("settings.json")
local tokens = readJson("vendor/design/dist/tokens.paper-and-ink.flat.json")

local function pixels(name)
	return tonumber((tokens[name]:gsub("px", ""))) * settings["css-pixel-pt"]
end

local fitTable

-- Give a table of the PDF columns that hold their longest words; nil when it is right as it is.
local function fitted(tab)
	if not fitTable then
		local fonts = pandoc.path.join({ scriptDirectory(), "..", "vendor", "design", "fonts" })
		local widths = dofile(pandoc.path.join({ scriptDirectory(), "table_widths.lua" }))
		fitTable = widths.new(
			{
				text = { font = pandoc.path.join({ fonts, "IBMPlexSans.ttf" }), size = pixels("font.size.card-heading") },
				code = { font = pandoc.path.join({ fonts, "JetBrainsMono-Regular.ttf" }), size = pixels("font.size.label") },
			},
			pixels("font.size.label"),
			pixels("space.row"),
			settings["paper-width-pt"] - 2 * (pixels("drawing.frame.border") + pixels("space.page"))
		)
	end
	return fitTable(tab)
end

-- The characters of code that fit one line of the text block: its width less the padding of the block,
-- over the advance of one character of the code face at the code size.
function P.measure()
	local margin = pixels("drawing.frame.border") + pixels("space.page")
	local inset = pixels("space.button-x")
	local advance = settings["mono-advance-em"] * pixels("font.size.label")
	return math.floor((settings["paper-width-pt"] - 2 * margin - 2 * inset) / advance)
end

local function cut(text, characters)
	local offset = utf8.offset(text, characters + 1)
	if not offset then
		return text, ""
	end
	return text:sub(1, offset - 1), text:sub(offset)
end

-- One line of code as the lines that fit. A break comes after a space or a comma; a token longer than the
-- line is cut at the measure. Each added line starts with the indent of the first, a hanging indent and
-- the continuation mark, so it is not taken for a line of the file.
function P.wrapLine(line, width)
	line = line:gsub("\t", "    ")
	if utf8.len(line) <= width then
		return { line }
	end
	local indent = line:match("^ *")
	local hang = indent .. string.rep(" ", settings["continuation-indent"]) .. settings["continuation-mark"] .. " "
	local out = {}
	local rest = line
	local room = width
	while utf8.len(rest) > room do
		local head = cut(rest, room)
		local at = nil
		for position = #head, 1, -1 do
			local character = head:sub(position, position)
			if (character == " " or character == ",") and position > #indent + room * 0.4 then
				at = position
				break
			end
		end
		local piece, tail
		if at then
			piece, tail = head:sub(1, at), rest:sub(at + 1)
		else
			piece, tail = cut(rest, room)
		end
		out[#out + 1] = (#out == 0) and piece or (hang .. piece)
		rest = tail:gsub("^ +", "")
		room = width - utf8.len(hang)
	end
	if rest ~= "" then
		out[#out + 1] = hang .. rest
	end
	return out
end

function P.wrap(block)
	local width = P.measure()
	local out, lines, longest, wrapped = {}, 0, 0, 0
	for line in (block.text .. "\n"):gmatch("([^\n]*)\n") do
		lines = lines + 1
		local length = utf8.len((line:gsub("\t", "    "))) or #line
		longest = math.max(longest, length)
		local pieces = P.wrapLine(line, width)
		if #pieces > 1 then
			wrapped = wrapped + 1
		end
		for _, piece in ipairs(pieces) do
			out[#out + 1] = piece
		end
	end
	io.stderr:write(string.format(
		"CODE %s %s:%s-%s lines=%d longest=%d measure=%d wrapped=%d\n",
		pandoc.path.filename(quarto.doc.input_file),
		block.attributes["path"] or "illustrative",
		block.attributes["first"] or "-",
		block.attributes["last"] or "-",
		lines, longest, width, wrapped
	))
	block.text = table.concat(out, "\n")
	return block, #out
end

local function typst(text)
	return pandoc.RawBlock("typst", text)
end

local CALLOUTS = { "note", "warning", "important", "tip", "caution" }
local CALLOUT_WORDS = { note = "Note", warning = "Warning", important = "Important", tip = "Tip", caution = "Caution" }

local function calloutKind(div)
	for _, kind in ipairs(CALLOUTS) do
		if div.classes:includes("callout-" .. kind) then
			return kind
		end
	end
	return nil
end

local function splice(out, blocks)
	for _, block in ipairs(blocks) do
		out[#out + 1] = block
	end
end

-- The PDF form of the standard's parts, found wherever they are in the page: a walk from the top, which
-- does not go into a part it has already set.
local pdfFilter

local function inner(blocks)
	return pandoc.Blocks(blocks):walk(pdfFilter)
end

local function wrapped(open, blocks)
	local out = pandoc.Blocks({ typst(open) })
	out:extend(inner(blocks))
	out:insert(typst("]"))
	return out
end

pdfFilter = {
	traverse = "topdown",
	CodeBlock = function(block)
		return (P.wrap(block)), false
	end,
	Table = fitted,
	Div = function(div)
		if div.classes:includes("source-caption") then
			return wrapped("#docs-source[", div.content), false
		elseif div.classes:includes("source-quoted") then
			-- The source line, then the listing. A short listing does not break over a page; a long one
			-- keeps its source line with its first lines.
			local caption, rest, lines = pandoc.Blocks({}), pandoc.Blocks({}), 0
			for _, block in ipairs(div.content) do
				if block.t == "Div" and block.classes:includes("source-caption") then
					caption:insert(block)
				else
					rest:insert(block)
				end
			end
			rest = inner(rest)
			rest:walk({ CodeBlock = function(block)
				local _, count = block.text:gsub("\n", "")
				lines = lines + count + 1
			end })
			local out = pandoc.Blocks({})
			if lines <= settings["unbreakable-code-lines"] then
				out:insert(typst("#block(breakable: false, width: 100%)["))
				out:extend(inner(caption))
				out:extend(rest)
				out:insert(typst("]"))
			else
				out:insert(typst("#block(sticky: true, width: 100%)["))
				out:extend(inner(caption))
				out:insert(typst("]"))
				out:extend(rest)
			end
			return out, false
		elseif div.classes:includes("source-table") or div.classes:includes("source-computed") or
			div.classes:includes("illustrative") then
			return wrapped("#block(breakable: false, width: 100%)[", div.content), false
		elseif div.classes:includes("source-figure") and #div.content >= 2 then
			-- The picture stays with its caption; the table it was drawn from may follow on the next page.
			local out = wrapped("#block(breakable: false, width: 100%)[", { div.content[1], div.content[2] })
			for index = 3, #div.content do
				out:extend(inner({ div.content[index] }))
			end
			return out, false
		elseif calloutKind(div) then
			return wrapped('#docs-callout("' .. calloutKind(div) .. '")[', div.content), false
		end
	end,
}

local function pdfBlocks(blocks)
	return pandoc.Blocks(blocks):walk(pdfFilter)
end

local function epubBlocks(blocks)
	local out = {}
	for _, block in ipairs(blocks) do
		if block.t == "Div" and calloutKind(block) then
			local kind = calloutKind(block)
			local content = pandoc.Blocks({ pandoc.Para({ pandoc.Strong({ pandoc.Str(CALLOUT_WORDS[kind]) }) }) })
			content:extend(epubBlocks(block.content))
			out[#out + 1] = pandoc.Div(content, pandoc.Attr("", { "docs-callout", "docs-callout-" .. kind }))
		elseif block.t == "Div" then
			block.content = pandoc.Blocks(epubBlocks(block.content))
			out[#out + 1] = block
		else
			out[#out + 1] = block
		end
	end
	return out
end

-- The EPUB and the PDF are one document, so a link to another page of the book becomes a link to that
-- page's first heading. A page whose heading has no identifier is named in plain text.
--
-- Two pages can have a heading of the same name. In the one document the second gets a number after its
-- identifier, so a link to it by the name its page gives it would land on the first. Where the title of a page
-- has the identifier "page-" and the name of its file, a link is looked up among the headings of that page.
local function headingsByPage(doc)
	local pages, current = {}, nil
	for _, block in ipairs(doc.blocks) do
		if block.t == "Header" then
			local name = block.identifier:match("^page%-(.+)$")
			if name then
				current = {}
				pages[name] = current
			elseif current then
				current[block.identifier] = block.identifier
				local base = block.identifier:match("^(.-)%-%d+$")
				if base and not current[base] then
					current[base] = block.identifier
				end
			end
		end
	end
	return pages
end

local function sectionLinks(doc)
	local pages, current = headingsByPage(doc), nil
	for index, block in ipairs(doc.blocks) do
		if block.t == "Header" then
			current = block.identifier:match("^page%-(.+)$") or current
		end
		doc.blocks[index] = block:walk({
			Link = function(link)
				local page, anchor = link.target:match("^([%w_%-%.]*)#(.+)$")
				local name = page and (page == "" and current or page:match("^(.*)%.qmd$"))
				local place = name and pages[name] and pages[name][anchor]
				if place then
					link.target = "#" .. place
					return link
				end
			end,
		})
	end
	return doc
end

local function pageLink(link)
	local page, anchor = link.target:match("^([%w_%-%.]+%.qmd)#?(.*)$")
	if not page then
		return nil
	end
	if anchor == "" then
		local handle = io.open(pandoc.path.join({ quarto.project.directory, page }), "rb")
		local body = handle and handle:read("a") or ""
		if handle then
			handle:close()
		end
		anchor = body:match("\n?#%s[^\n]-{#([%w_%-]+)") or ""
	end
	if anchor == "" then
		return link.content
	end
	link.target = "#" .. anchor
	return link
end

-- A code block of the website and the EPUB: one element for each line of the source, so the stylesheet
-- can hang the rows a narrow screen wraps a line into and mark each of them. The mark is drawn by the
-- stylesheet, not written in the page, so a copy of the block is the text of the source.
local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function lineCode(block)
	local lines = {}
	for line in (block.text .. "\n"):gmatch("([^\n]*)\n") do
		lines[#lines + 1] = '<span class="line">' .. escape(line) .. "</span>"
	end
	local language = block.classes[1] and (' data-language="' .. escape(block.classes[1]) .. '"') or ""
	return pandoc.RawBlock("html", '<pre class="docs-code"' .. language .. "><code>" .. table.concat(lines) .. "</code></pre>")
end

-- A short name in a table of the website is marked, and the stylesheet keeps it whole.
local function shortCode(tab)
	return tab:walk({
		Code = function(code)
			if utf8.len(code.text) <= settings["whole-code-characters"] then
				code.classes:insert("short-code")
				return code
			end
		end,
	})
end

-- What a shortcode gives the page. Quarto expands a shortcode that makes blocks after the filters of the
-- standard have run, so each shortcode sets its own part for the PDF here.
function P.finish(block)
	if quarto.doc.is_format("typst") then
		return pdfBlocks({ block })
	end
	return pandoc.Blocks({ block }):walk({ CodeBlock = lineCode, Table = shortCode })
end

function P.present(doc)
	if not (quarto.doc.is_format("html") and not quarto.doc.is_format("epub")) then
		doc = sectionLinks(doc):walk({ Link = pageLink })
	end
	-- The edition line: the build gives it from the commit of the source, so two builds of one commit
	-- carry the same line. The PDF shows it on its title page.
	if doc.meta.edition and not quarto.doc.is_format("typst") then
		doc.blocks:insert(pandoc.Div({ pandoc.Para({ pandoc.Str(pandoc.utils.stringify(doc.meta.edition)) }) }, pandoc.Attr("", { "edition" })))
	end
	if quarto.doc.is_format("typst") then
		-- Inline code may break after a separator: a zero-width space follows each one. Code in a block
		-- is not touched.
		doc = doc:walk({
			Code = function(code)
				code.text = code.text:gsub("([/_.:%-])", "%1\u{200B}")
				return code
			end,
		})
		doc.blocks = pandoc.Blocks(pdfBlocks(doc.blocks))
	elseif quarto.doc.is_format("epub") then
		doc.blocks = pandoc.Blocks(epubBlocks(doc.blocks)):walk({ CodeBlock = lineCode })
	else
		doc.blocks = doc.blocks:walk({ CodeBlock = lineCode, Table = shortCode })
	end
	return doc
end

return P

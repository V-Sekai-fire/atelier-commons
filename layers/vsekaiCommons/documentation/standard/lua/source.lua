-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- source.lua
--
-- The shortcodes that put a value, a result, a table or a quotation from a file of this repository on a
-- page, each with the path and the line it came from.
--
--   {{< src alias:SYMBOL >}}                         one constant or one JSON value
--   {{< calc "expression over alias:SYMBOL" >}}      a result; expect="..." checks it against the code
--   {{< quote alias from="text" to="text" >}}        the lines between two anchors the file already has
--   {{< enum alias containing=MEMBER >}}             the members of an enum, as a table
--   {{< matches alias pattern="..." headers="..." >}} one table row for each match of a Lua pattern

local function scriptDirectory()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return pandoc.path.directory(source)
end

local lib = dofile(pandoc.path.join({ scriptDirectory(), "source_lib.lua" }))
local present = dofile(pandoc.path.join({ scriptDirectory(), "source_present.lua" }))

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

-- A value on the page. On the website it links to the owning file and its title says where the value
-- is. In the EPUB and the PDF there is no file to open, so a footnote gives the same words.
local function shown(valueText, inputs, note)
	if isWeb() then
		return lib.valueLink(valueText, inputs, note)
	end
	local places = {}
	for _, found in ipairs(inputs) do
		places[#places + 1] = lib.where(found)
	end
	local words = table.concat(places, "; ") .. (note or "")
	return { pandoc.Str(valueText), pandoc.Note({ pandoc.Para({ pandoc.Str(words) }) }) }
end

local function place(repositoryPath, where)
	if isWeb() then
		return lib.placeLink(repositoryPath, where)
	end
	return pandoc.Str(repositoryPath .. ", " .. where)
end

local function src(args, kwargs, meta)
	lib.meta = meta
	local reference = text(args[1])
	if not reference then
		lib.fail("src needs alias:SYMBOL")
	end
	local found = lib.reference(reference)
	return shown(lib.format(found.value, text(kwargs["format"]), text(kwargs["digits"])), { found })
end

local function calc(args, kwargs, meta)
	lib.meta = meta
	local expression = text(args[1])
	if not expression then
		lib.fail("calc needs an expression")
	end
	local value, inputs = lib.compute(expression)
	if #inputs == 0 then
		lib.fail("the expression reads no source: " .. expression)
	end
	local note = nil
	local expected = text(kwargs["expect"])
	if expected then
		local expectedInputs = lib.expect(value, expression, expected)
		local places = {}
		for _, found in ipairs(expectedInputs) do
			places[#places + 1] = lib.where(found)
		end
		note = "; the render checks it against " .. table.concat(places, "; ")
	end
	return shown(lib.format(value, text(kwargs["format"]), text(kwargs["digits"])), inputs, note)
end

local function quote(args, kwargs, meta)
	lib.meta = meta
	local repositoryPath = lib.path(text(args[1]) or lib.fail("quote needs a source"))
	local from = text(kwargs["from"]) or lib.fail("quote needs from=")
	local first, last = lib.range(repositoryPath, from, text(kwargs["to"]), text(kwargs["until"]))
	local attributes = { { "path", repositoryPath }, { "first", tostring(first) }, { "last", tostring(last) } }
	local language = text(kwargs["lang"]) or "cpp"
	local block = pandoc.CodeBlock(
		lib.text(repositoryPath, first, last),
		pandoc.Attr("", { language, "source-quote" }, attributes)
	)
	-- The attribution of the file travels with the quotation, as the file or the tree states it.
	local caption = lib.caption({
		place(repositoryPath, lib.lines(first, last)),
		pandoc.Str(". " .. lib.attributionText(repositoryPath)),
	})
	return present.finish(pandoc.Div({ caption, block }, pandoc.Attr("", { "source-quoted" })))
end

local function cell(inlines)
	return { pandoc.Plain(inlines) }
end

-- The pages of the project that read a source, found by reading the pages.
local function usedOn(alias)
	local pages = {}
	local escaped = alias:gsub("%p", "%%%0")
	for _, page in ipairs(pandoc.system.list_directory(quarto.project.directory)) do
		if page:match("%.qmd$") then
			local handle = io.open(quarto.project.directory .. "/" .. page, "rb")
			local body = handle:read("a")
			handle:close()
			if body:find("%f[%w_]" .. escaped .. ":[%w_]") or body:find("{{< %a+ " .. escaped .. "[ >]") then
				pages[#pages + 1] = page
			end
		end
	end
	table.sort(pages)
	return table.concat(pages, ", ")
end

local function sortedAliases()
	local aliases = {}
	for alias in pairs(lib.sources()) do
		aliases[#aliases + 1] = alias
	end
	table.sort(aliases, function(left, right)
		return lib.sources()[left] < lib.sources()[right]
	end)
	return aliases
end

-- One row for each file of sources.json: its notice and its licence as found, and the pages that use it.
local function sources(args, kwargs, meta)
	lib.meta = meta
	local rows = {}
	for _, alias in ipairs(sortedAliases()) do
		local repositoryPath = lib.sources()[alias]
		local found = lib.attribution(repositoryPath)
		local notice = #found.notice > 0 and table.concat(found.notice, "; ") or "no copyright line in the file"
		rows[#rows + 1] = {
			cell({ pandoc.Code(repositoryPath) }),
			cell({ pandoc.Str(notice) }),
			cell({ pandoc.Str(found.licence), pandoc.Str(" ("), pandoc.Code(found.licenceFile), pandoc.Str(")") }),
			cell({ pandoc.Str(usedOn(alias)) }),
		}
	end
	local headers = { "File", "Notice, as found", "Licence, as found", "Used on" }
	local headerCells, aligns, widths = {}, {}, { 0.3, 0.25, 0.3, 0.15 }
	for index, header in ipairs(headers) do
		headerCells[index] = cell({ pandoc.Str(header) })
		aligns[index] = pandoc.AlignDefault
	end
	local simple = pandoc.SimpleTable({}, aligns, widths, headerCells, rows)
	return present.finish(pandoc.Div({ pandoc.utils.from_simple_table(simple) }, pandoc.Attr("", { "source-list" })))
end

-- The full text of each licence file that the sources name, quoted from the file.
local function licences(args, kwargs, meta)
	lib.meta = meta
	local blocks = pandoc.Blocks({})
	local seen = {}
	for _, alias in ipairs(sortedAliases()) do
		local licenceFile = lib.attribution(lib.sources()[alias]).licenceFile
		local isText = licenceFile:match("LICENSE") or licenceFile:match("COPYING") or licenceFile:match("NOTICE") or
			licenceFile:match("%.txt$")
		if isText and not seen[licenceFile] then
			seen[licenceFile] = true
			local last = #lib.file(licenceFile).lines
			local attributes = { { "path", licenceFile }, { "first", "1" }, { "last", tostring(last) } }
			blocks:extend(present.finish(pandoc.Div({
				lib.caption({ place(licenceFile, lib.lines(1, last)) }),
				pandoc.CodeBlock(lib.text(licenceFile, 1, last), pandoc.Attr("", { "text", "source-quote" }, attributes)),
			}, pandoc.Attr("", { "source-quoted", "licence-text" }))))
		end
	end
	return pandoc.Div(blocks)
end

local function sourceTable(headers, rows, repositoryPath, where)
	local headerCells = {}
	local aligns = {}
	local widths = {}
	for index, header in ipairs(headers) do
		headerCells[index] = cell({ pandoc.Str(header) })
		aligns[index] = pandoc.AlignDefault
		widths[index] = 0
	end
	local simple = pandoc.SimpleTable({}, aligns, widths, headerCells, rows)
	return present.finish(pandoc.Div(
		{
			pandoc.utils.from_simple_table(simple),
			lib.caption({ pandoc.Str("Source: "), place(repositoryPath, where) }),
		},
		pandoc.Attr("", { "source-table" })
	))
end

local function splitHeaders(value, fallback)
	local headers = {}
	for header in (value or fallback):gmatch("[^,]+") do
		headers[#headers + 1] = header
	end
	return headers
end

local function enum(args, kwargs, meta)
	lib.meta = meta
	local repositoryPath = lib.path(text(args[1]) or lib.fail("enum needs a source"))
	local containing = text(kwargs["containing"])
	local name = text(kwargs["name"])
	local chosen = nil
	for _, candidate in ipairs(lib.enums(repositoryPath)) do
		local matches = name ~= nil and candidate.name == name
		for _, member in ipairs(candidate.members) do
			matches = matches or (containing ~= nil and member.name == containing)
		end
		if matches then
			chosen = candidate
			break
		end
	end
	if not chosen then
		lib.fail("no enum " .. (name or ("containing " .. (containing or "?"))) .. " in " .. repositoryPath)
	end
	local strip = text(kwargs["strip"]) or ""
	local rows = {}
	for _, member in ipairs(chosen.members) do
		local shownName = member.name
		if shownName:sub(1, #strip) == strip then
			shownName = shownName:sub(#strip + 1)
		end
		rows[#rows + 1] = {
			cell({ pandoc.Code(shownName) }),
			cell({ pandoc.Str(lib.format(member.value)) }),
			cell({ pandoc.Str(tostring(member.line)) }),
		}
	end
	return sourceTable(
		splitHeaders(text(kwargs["headers"]), "Name,Value,Line"),
		rows,
		repositoryPath,
		lib.lines(chosen.firstLine, chosen.lastLine)
	)
end

local function matches(args, kwargs, meta)
	lib.meta = meta
	local repositoryPath = lib.path(text(args[1]) or lib.fail("matches needs a source"))
	local pattern = text(kwargs["pattern"]) or lib.fail("matches needs pattern=")
	local file = lib.file(repositoryPath)
	local rows = {}
	local firstLine, lastLine = nil, nil
	local position = 1
	while true do
		local start, finish, one, two = file.text:find(pattern, position)
		if not start then
			break
		end
		local _, before = file.text:sub(1, start - 1):gsub("\n", "")
		local line = before + 1
		firstLine = firstLine or line
		lastLine = line
		rows[#rows + 1] = {
			cell({ pandoc.Str(one or "") }),
			cell({ pandoc.Str((two or ""):gsub("%s+$", "")) }),
			cell({ pandoc.Str(tostring(line)) }),
		}
		position = finish + 1
	end
	if #rows == 0 then
		lib.fail("the pattern " .. pattern .. " matches nothing in " .. repositoryPath)
	end
	return sourceTable(
		splitHeaders(text(kwargs["headers"]), "First,Second,Line"),
		rows,
		repositoryPath,
		lib.lines(firstLine, lastLine)
	)
end

-- ---- contrast -------------------------------------------------------------------------------------------

local function luminance(hex)
	local function channel(two)
		local value = tonumber(two, 16) / 255
		return value <= 0.03928 and value / 12.92 or ((value + 0.055) / 1.055) ^ 2.4
	end
	local red, green, blue = hex:match("^#(%x%x)(%x%x)(%x%x)$")
	return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
end

-- The WCAG 2 contrast ratio of each pair "text on ground" in each scheme, from the token files. A pair
-- under the least ratio stops the render.
--   {{< contrast light-alias dark-alias "ink on card: body text" ... least=4.5 >}}
local function contrast(args, kwargs, meta)
	lib.meta = meta
	local least = tonumber(text(kwargs["least"]) or "4.5")
	local schemes = { { "Paper and ink", text(args[1]) }, { "Observatory", text(args[2]) } }
	local rows = {}
	for index = 3, #args do
		local front, ground, use = text(args[index]):match("^(%S+) on (%S+): (.+)$")
		if not front then
			lib.fail("a contrast pair is 'text on ground: what it is used for'")
		end
		local row = { cell({ pandoc.Str(use) }), cell({ pandoc.Code(front), pandoc.Str(" on "), pandoc.Code(ground) }) }
		for _, scheme in ipairs(schemes) do
			local one = lib.reference(scheme[2] .. ":color." .. front)
			local other = lib.reference(scheme[2] .. ":color." .. ground)
			local light, dark = luminance(one.value), luminance(other.value)
			local ratio = (math.max(light, dark) + 0.05) / (math.min(light, dark) + 0.05)
			if ratio < least then
				lib.fail(string.format("contrast of %s on %s in %s is %.2f, under %.1f", front, ground, scheme[1], ratio, least))
			end
			row[#row + 1] = cell({ pandoc.Str(string.format("%.2f", ratio)) })
		end
		rows[#rows + 1] = row
	end
	local first = lib.path(schemes[1][2])
	return present.finish(pandoc.Div({
		pandoc.utils.from_simple_table(pandoc.SimpleTable({}, { pandoc.AlignDefault, pandoc.AlignDefault, pandoc.AlignDefault, pandoc.AlignDefault },
			{ 0.4, 0.3, 0.15, 0.15 },
			{ cell({ pandoc.Str("Used for") }), cell({ pandoc.Str("Pair") }), cell({ pandoc.Str("Paper and ink") }), cell({ pandoc.Str("Observatory") }) }, rows)),
		lib.caption({ pandoc.Str("Source: " .. first .. " and " .. lib.path(schemes[2][2]) .. ", the color tokens. " ..
			lib.attributionText(first) .. " Every ratio is at least " .. least .. " to 1, or the render stops.") }),
	}, pandoc.Attr("", { "source-table" })))
end

-- ---- bundled assets -------------------------------------------------------------------------------------

-- Each asset the standard bundles that is not ours, with the licence file that came with it and the
-- copyright lines of that file, read from the file.
--   {{< assets layers/vsekaiCommons/documentation/standard >}}
local function assets(args, kwargs, meta)
	lib.meta = meta
	local standard = text(args[1]) or lib.fail("assets needs the path of the standard")
	local list = quarto.json.decode(lib.file(standard .. "/vendor/assets.json").text)
	local names = {}
	for name in pairs(list) do
		if name ~= "_comment" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	local rows = {}
	for _, name in ipairs(names) do
		local licenceFile = standard .. "/" .. list[name]
		local notices = {}
		local first = nil
		for _, line in ipairs(lib.file(licenceFile).lines) do
			first = first or (line:match("%S") and line:gsub("^%s+", "") or nil)
			if line:match("^%s*Copyright") and #notices < 4 then
				notices[#notices + 1] = (line:gsub("^%s+", ""))
			end
		end
		rows[#rows + 1] = {
			cell({ pandoc.Code(name) }), cell({ pandoc.Str(table.concat(notices, "; ")) }),
			cell({ pandoc.Str(first or ""), pandoc.Str(" ("), pandoc.Code(list[name]), pandoc.Str(")") }),
		}
	end
	return present.finish(pandoc.Div({
		pandoc.utils.from_simple_table(pandoc.SimpleTable({}, { pandoc.AlignDefault, pandoc.AlignDefault, pandoc.AlignDefault }, { 0.35, 0.35, 0.3 },
			{ cell({ pandoc.Str("Asset") }), cell({ pandoc.Str("Notice, as found") }), cell({ pandoc.Str("Licence, as found") }) }, rows)),
		lib.caption({ pandoc.Str("Source: " .. standard .. "/vendor/assets.json and the licence files it names.") }),
	}, pandoc.Attr("", { "source-table" })))
end

return {
	["contrast"] = contrast,
	["assets"] = assets,
	["src"] = src,
	["calc"] = calc,
	["quote"] = quote,
	["enum"] = enum,
	["matches"] = matches,
	["sources"] = sources,
	["licences"] = licences,
}

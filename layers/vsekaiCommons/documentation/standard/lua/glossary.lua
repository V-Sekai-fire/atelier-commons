-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- glossary.lua
--
-- The shortcodes of an index page: a deck of cards, one card for one term, drawn from a file of terms. A
-- card has a picture side and a word side. Nothing on a card is typed into a page: the words, the state,
-- the face, the figure's labels and the reference come from the terms file and the references file that
-- sources.json names "terms" and "references", and each card says the line it came from.
--
--   {{< groups >}}                 the deck from its coarsest level down: realms, groups, clusters, cards by name
--   {{< cards group=IDENTIFIER >}} the cards of one group
--   {{< term-list >}}              every term in the order of the alphabet, with its one sentence
--   {{< references >}}             every reference of the references file
--
-- On the website a card turns over and its figure moves. In the EPUB and the PDF both sides are printed,
-- the picture first, so nothing is reached only by turning a card.

local function scriptDirectory()
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	return pandoc.path.directory(source)
end

local lib = dofile(pandoc.path.join({ scriptDirectory(), "source_lib.lua" }))
local present = dofile(pandoc.path.join({ scriptDirectory(), "source_present.lua" }))
local draw = dofile(pandoc.path.join({ scriptDirectory(), "figure_lib.lua" }))

local FIGURE_DIRECTORY = "figures-generated"

-- The words of a state and of a face, and which states are of a thing that is not here.
local STATES = {
	["built-and-gated"] = "Built and gated",
	["built"] = "Built",
	["designed"] = "Designed",
	["tried-once"] = "Tried once",
	["parked"] = "Parked",
	["removed"] = "Removed",
	["rejected"] = "Rejected",
	["missing"] = "Missing",
}
local ABSENT = { parked = true, removed = true, rejected = true, missing = true }
local FACES = { foil = "Foil", rare = "Rare", common = "Common", blank = "Blank" }
local FACE_MEANS = {
	foil = "almost no game has this at this quality",
	rare = "few games have this at this quality",
	common = "many games have this at this quality",
	blank = "there is nothing built here to rate",
}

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

local function escape(value)
	return (tostring(value):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function write(name, content)
	local directory = pandoc.path.join({ quarto.project.directory, FIGURE_DIRECTORY })
	pandoc.system.make_directory(directory, true)
	local handle = assert(io.open(pandoc.path.join({ directory, name }), "wb"))
	handle:write(content)
	handle:close()
	return FIGURE_DIRECTORY .. "/" .. name
end

-- ---- the two files ----------------------------------------------------------------------------------

local loaded = nil

local function load(meta)
	lib.meta = meta
	if loaded then
		return loaded
	end
	local path = lib.path("terms")
	local file = lib.file(path)
	local data = quarto.json.decode(file.text)
	local terms, groups, clusters, references = {}, {}, {}, {}
	for _, group in ipairs(data.groups) do
		groups[group.id] = group
		group.terms, group.clusters = {}, {}
		group.page = group.id:gsub("%-", "_")
	end
	for _, cluster in ipairs(data.clusters) do
		clusters[cluster.code] = cluster
		cluster.terms = {}
		if not groups[cluster.group] then
			lib.fail("the cluster " .. cluster.code .. " is of a group the terms file does not have")
		end
		table.insert(groups[cluster.group].clusters, cluster)
	end
	for _, term in ipairs(data.terms) do
		local at = file.text:find('"id": "' .. term.id .. '"', 1, true)
		if not at then
			lib.fail("the terms file does not write the term " .. term.id .. ' as "id": "' .. term.id .. '"')
		end
		local _, newlines = file.text:sub(1, at):gsub("\n", "")
		term.line = newlines + 1
		term.place = lib.where({ path = path, symbol = term.id, line = term.line })
		if not groups[term.group] then
			lib.fail("the term " .. term.id .. " is of a group the terms file does not have: " .. tostring(term.group))
		end
		if type(term.code) ~= "string" then
			lib.fail("the term " .. term.id .. " has no code; one card has one code")
		end
		if not STATES[term.state] or not FACES[term.rarity] then
			lib.fail("the term " .. term.id .. " has no such state or face: " .. tostring(term.state) .. ", " .. tostring(term.rarity))
		end
		terms[term.id] = term
		if not clusters[term.cluster] then
			lib.fail("the term " .. term.id .. " is of a cluster the terms file does not have: " .. tostring(term.cluster))
		end
		table.insert(groups[term.group].terms, term)
		table.insert(clusters[term.cluster].terms, term)
	end
	local referencePath = lib.path("references")
	for _, reference in ipairs(quarto.json.decode(lib.file(referencePath).text)) do
		references[reference.title] = reference
	end
	loaded = { path = path, referencePath = referencePath, data = data, terms = terms, groups = groups, references = references, list = quarto.json.decode(lib.file(referencePath).text) }
	return loaded
end

-- The address of a term's card from the page being rendered. The EPUB and the PDF are one document.
local function cardTarget(set, term)
	if isWeb() then
		return set.groups[term.group].page .. ".html#term-" .. term.id
	end
	return "#term-" .. term.id
end

-- The identifier a book gives a heading, by Pandoc's rule.
local function headingIdentifier(heading)
	local plain = heading:gsub("[`*]", ""):lower()
	plain = plain:gsub("[^%w%s%._%-]", ""):gsub("%s+", "-"):gsub("^[^%a]+", "")
	return plain ~= "" and plain or "section"
end

-- Where a term's contract page is on the website of the contract, which is the set beside this one.
local function contractTarget(page)
	local name = page.file:gsub("%.md$", "")
	-- contract-site of _quarto.yml: where the website of the contract is from a page of this set.
	local site = lib.meta["contract-site"] and pandoc.utils.stringify(lib.meta["contract-site"]) or lib.fail("_quarto.yml has no contract-site")
	local address = site .. "/" .. (name == "CORE" and "index" or name) .. ".html"
	if page.heading then
		address = address .. "#" .. headingIdentifier(page.heading)
	end
	return address
end

local function contractWords(page)
	if page.heading then
		return page.file .. ", " .. page.heading
	end
	return page.file
end

-- ---- a reference, in one line --------------------------------------------------------------------------

-- The line of a reference: who, what, where and when, then how to find it. A DOI or an address is a link.
local function referenceInlines(set, title, termIdentifier)
	local reference = set.references[title]
	if not reference then
		lib.fail("the term " .. termIdentifier .. " names a reference the references file does not have: " .. title)
	end
	local words = {}
	if reference.authors then
		words[#words + 1] = reference.authors .. "."
	end
	words[#words + 1] = reference.title .. "."
	local when = {}
	if reference.container then
		when[#when + 1] = reference.container
	end
	if reference.year then
		when[#when + 1] = tostring(math.floor(reference.year))
	end
	if #when > 0 then
		words[#words + 1] = table.concat(when, ", ") .. "."
	end
	local inlines = pandoc.Inlines({ pandoc.Str(table.concat(words, " ") .. " ") })
	if reference.doi then
		inlines:insert(pandoc.Str("DOI, checked " .. reference.checked .. ": "))
		inlines:insert(pandoc.Link({ pandoc.Str(reference.doi) }, "https://doi.org/" .. reference.doi))
	elseif reference.url then
		inlines:insert(pandoc.Str("URI, checked " .. reference.checked .. ": "))
		inlines:insert(pandoc.Link({ pandoc.Str((reference.url:gsub("^https://", ""))) }, reference.url))
	elseif reference.isbn then
		inlines:insert(pandoc.Str("ISBN " .. reference.isbn .. "."))
	else
		lib.fail("the reference '" .. title .. "' has no DOI, no address and no ISBN")
	end
	return inlines
end

-- ---- the figure of a card ----------------------------------------------------------------------------

local function figureWords(term)
	local figure = term.figure
	local labels = table.concat(figure.labels, ", ")
	if figure.template == "flow" then
		return "A drawing for " .. term.title .. ": boxes joined by arrows, in this order: " .. labels .. "."
	elseif figure.template == "pair" then
		return "A drawing for " .. term.title .. ": two boxes, " .. labels .. ", and between them: " .. tostring(figure.between) .. "."
	elseif figure.template == "stack" then
		return "A drawing for " .. term.title .. ": layers, the top one first: " .. labels .. "."
	elseif figure.template == "rings" then
		return "A drawing for " .. term.title .. ": rings about one point, the nearest first: " .. labels .. "."
	end
	if #figure.labels == 2 then
		return "A drawing for " .. term.title .. ": a dashed box, " .. figure.labels[1] .. ", which is not here, and under it what stands in its place: " .. figure.labels[2] .. "."
	end
	return "A drawing for " .. term.title .. ": a dashed box, " .. figure.labels[1] .. ", which is not here."
end

-- Draws the figure of a term and writes it: the still picture in both schemes, and the loop in both for
-- the checks. A term without a figure stops the render: every card has one.
local function drawFigure(term)
	local figure = term.figure
	if type(figure) ~= "table" or type(figure.labels) ~= "table" then
		lib.fail("the term " .. term.id .. " has no figure; every card has one")
	end
	if ABSENT[term.state] and figure.template ~= "absent" then
		lib.fail("the term " .. term.id .. " is not here, so its figure is 'absent', not '" .. tostring(figure.template) .. "'")
	end
	local drawing = draw.card(figure.template, figure.labels, figure.between, function(message)
		lib.fail("the term " .. term.id .. ": " .. message)
	end)
	drawing:check()
	local name = "card-" .. term.id
	local words = figureWords(term)
	local made = {
		words = words,
		light = write(name .. ".light.svg", drawing:svg("light", words, words)),
		dark = write(name .. ".dark.svg", drawing:svg("dark", words, words)),
		loop = drawing:lottieLoop("light", name, words),
	}
	write(name .. ".light.json", made.loop)
	write(name .. ".dark.json", drawing:lottieLoop("dark", name, words))
	return made
end

-- ---- a card --------------------------------------------------------------------------------------------

local function raw(html)
	return pandoc.RawBlock("html", html)
end

local function inlineHtml(inlines)
	return pandoc.write(pandoc.Pandoc({ pandoc.Plain(inlines) }), "html")
end

local function codeList(paths)
	local inlines = pandoc.Inlines({})
	for index, path in ipairs(paths) do
		if index > 1 then
			inlines:insert(pandoc.Str(", "))
		end
		inlines:insert(pandoc.Code(path))
	end
	return inlines
end

local function relatedInlines(set, term)
	local inlines = pandoc.Inlines({})
	for index, identifier in ipairs(term.related) do
		local other = set.terms[identifier]
		if not other then
			lib.fail("the term " .. term.id .. " is related to a term the terms file does not have: " .. identifier)
		end
		if index > 1 then
			inlines:insert(pandoc.Str(", "))
		end
		inlines:insert(pandoc.Link({ pandoc.Str(other.title) }, cardTarget(set, other)))
	end
	return inlines
end

-- The rows of the word side, each a name and its inlines, in the order a card shows them.
local function rows(set, term)
	local out = {
		{ "How", pandoc.Inlines({ pandoc.Str(term.how) }) },
		{ "Why", pandoc.Inlines({ pandoc.Str(term.why) }) },
	}
	if #term.where > 0 then
		out[#out + 1] = { "Where", codeList(term.where) }
	end
	if term.gate then
		out[#out + 1] = { "Gate", pandoc.Inlines({ pandoc.Code(term.gate) }) }
	end
	if isWeb() then
		out[#out + 1] = { "Contract", pandoc.Inlines({ pandoc.Link({ pandoc.Str(contractWords(term.page)) }, contractTarget(term.page)) }) }
	else
		out[#out + 1] = { "Contract", pandoc.Inlines({ pandoc.Str(contractWords(term.page)) }) }
	end
	if term.recorded then
		local where = term.recorded.file and (term.recorded.file .. ", " .. term.recorded.heading) or term.recorded.heading
		out[#out + 1] = { "Recorded", pandoc.Inlines({ pandoc.Str(where) }) }
	end
	out[#out + 1] = { "Face", pandoc.Inlines({ pandoc.Str(FACES[term.rarity] .. ": " .. FACE_MEANS[term.rarity] .. ". " .. term.rarity_ground) }) }
	-- The anchor is the one published work, found by its DOI, that holds the term to the record: a related
	-- work, not a claim that this project came from it.
	if not term.anchor or not (set.references[term.anchor] and set.references[term.anchor].doi) then
		lib.fail("the term " .. term.id .. " has no anchor with a DOI; every card has one")
	end
	out[#out + 1] = { "Anchor", referenceInlines(set, term.anchor, term.id) }
	for _, title in ipairs(term.references) do
		out[#out + 1] = { "Reference", referenceInlines(set, title, term.id) }
	end
	if #term.related > 0 then
		out[#out + 1] = { "Related", relatedInlines(set, term) }
	end
	if term.note then
		out[#out + 1] = { "Note", pandoc.Inlines({ pandoc.Str(term.note) }) }
	end
	return out
end

local function marks(set, term)
	return "Card " .. term.code .. " · " .. STATES[term.state] .. " · " .. FACES[term.rarity] .. " · " .. set.groups[term.group].title
end

-- A card of the website: the picture side, the word side, and the button that turns it.
local function webCard(set, term)
	local made = drawFigure(term)
	local classes = "card term-card face-" .. term.rarity .. " state-" .. term.state .. (ABSENT[term.state] and " term-absent" or "")
	local picture = pandoc.Div({
		pandoc.Plain({
			pandoc.Image({ pandoc.Str(made.words) }, made.light, "", pandoc.Attr("", { "scheme-light" }, { { "loading", "lazy" }, { "width", "320" }, { "height", "200" } })),
			pandoc.Image({}, made.dark, "", pandoc.Attr("", { "scheme-dark" }, { { "aria-hidden", "true" }, { "loading", "lazy" }, { "width", "320" }, { "height", "200" } })),
		}),
		raw('<script type="application/json" class="figure-loop" data-light="' .. escape("[" .. table.concat(draw.palette("light"), ";") .. "]") ..
			'" data-dark="' .. escape("[" .. table.concat(draw.palette("dark"), ";") .. "]") .. '">' .. made.loop:gsub("</", "<\\/") .. "</script>"),
	}, pandoc.Attr("", { "figure-picture", "term-picture" }))
	local list = {}
	for _, row in ipairs(rows(set, term)) do
		list[#list + 1] = "<dt>" .. escape(row[1]) .. "</dt><dd>" .. inlineHtml(row[2]) .. "</dd>"
	end
	local title = '<span class="source-value" title="' .. escape(term.place) .. '" tabindex="0">' .. escape(term.title) .. "</span>"
	return pandoc.Blocks({
		raw('<article class="' .. classes .. '" id="term-' .. term.id .. '" data-term="' .. term.id .. '">\n<div class="term-sides">\n<div class="term-side term-front">'),
		picture,
		raw('<h3 class="term-title">' .. title .. "</h3>\n" ..
			'<p class="term-marks"><span class="chip term-code">' .. escape(term.code) .. '</span> <span class="chip term-state">' .. STATES[term.state] .. '</span> <span class="chip term-face">' ..
			FACES[term.rarity] .. '</span> <span class="lab">' .. escape(set.groups[term.group].title) .. "</span></p>\n" ..
			'<p class="term-summary">' .. escape(term.summary) .. "</p>\n</div>\n" ..
			'<div class="term-side term-back">\n<p class="term-title">' .. escape(term.title) .. ' <span class="lab">' .. escape(term.code) .. "</span></p>\n" ..
			'<dl class="term-rows">' .. table.concat(list, "\n") .. "</dl>\n</div>\n</div>\n" ..
			'<p class="term-turn"><button type="button" class="btn" aria-pressed="false">Turn over</button></p>\n</article>'),
	})
end

-- A card of the EPUB and the PDF: its title, its picture, then its words.
local function boundCard(set, term)
	local made = drawFigure(term)
	local content = pandoc.Blocks({
		pandoc.Header(3, { pandoc.Str(term.title) }, pandoc.Attr("term-" .. term.id, { "unnumbered", "unlisted" })),
		pandoc.Para({ pandoc.Emph({ pandoc.Str(marks(set, term)) }) }),
		pandoc.Para({ pandoc.Image({ pandoc.Str(made.words) }, made.light, "", pandoc.Attr("", {}, { { "width", "45%" } })) }),
		pandoc.Para({ pandoc.Str(term.summary) }),
	})
	for _, row in ipairs(rows(set, term)) do
		local inlines = pandoc.Inlines({ pandoc.Strong({ pandoc.Str(row[1] .. ".") }), pandoc.Space() })
		inlines:extend(row[2])
		content:insert(pandoc.Para(inlines))
	end
	content:insert(lib.caption({ pandoc.Str("Source: " .. term.place .. ".") }))
	if quarto.doc.is_format("typst") then
		-- A card does not break over two pages.
		local out = pandoc.Blocks({ pandoc.RawBlock("typst", "#block(breakable: false, width: 100%)[") })
		out:extend(present.finish(pandoc.Div(content)))
		out:insert(pandoc.RawBlock("typst", "]"))
		return out
	end
	return pandoc.Blocks({ pandoc.Div(content, pandoc.Attr("", { "term-entry" })) })
end

local function attribution(set)
	return present.finish(lib.caption({
		pandoc.Str("Source of the cards: " .. set.path .. ". " .. lib.attributionText(set.path) .. " Source of the references: " ..
			set.referencePath .. ". " .. lib.attributionText(set.referencePath)),
	}))
end

local function cards(args, kwargs, meta)
	local set = load(meta)
	local identifier = text(kwargs["group"]) or lib.fail("cards needs group=")
	local group = set.groups[identifier] or lib.fail("the terms file has no group " .. identifier)
	if #group.terms == 0 then
		lib.fail("the group " .. identifier .. " has no term")
	end
	local out = pandoc.Blocks({ pandoc.Para({ pandoc.Str("Group " .. group.code .. ". " .. group.summary) }) })
	if isWeb() then
		quarto.doc.add_html_dependency({
			name = "docs-card-player",
			version = "1.0.0",
			scripts = { { path = "../js/card_player.js", afterBody = true } },
			resources = {
				{ name = "webcanvas.js", path = "../vendor/thorvg/webcanvas.js" },
				{ name = "thorvg.wasm", path = "../vendor/thorvg/thorvg.wasm" },
				{ name = "LICENSE-thorvg.txt", path = "../vendor/thorvg/LICENSE" },
			},
		})
	end
	-- The clusters of the group in order: the name and the one sentence of each, then its cards.
	for _, cluster in ipairs(group.clusters) do
		out:insert(pandoc.Header(2, { pandoc.Str(cluster.code .. " " .. cluster.title) }, pandoc.Attr("cluster-" .. cluster.code:gsub("%.", "-"), { "unnumbered" })))
		out:insert(pandoc.Para({ pandoc.Str(cluster.summary) }))
		if isWeb() then
			out:insert(raw('<div class="term-deck" data-loop-rate="' .. draw.loop.rate .. '">'))
			for _, term in ipairs(cluster.terms) do
				out:extend(webCard(set, term))
			end
			out:insert(raw("</div>"))
		else
			for _, term in ipairs(cluster.terms) do
				out:extend(boundCard(set, term))
			end
		end
	end
	if isWeb() then
		out:insert(raw('<p class="term-said lab" aria-live="polite"></p>'))
	end
	out:extend(attribution(set))
	return out
end

-- ---- the lists -----------------------------------------------------------------------------------------

local function groupTarget(group)
	if isWeb() then
		return group.page .. ".html"
	end
	return "#page-" .. group.page
end

-- The deck from its coarsest level down: each realm, its groups, their clusters, and the cards by name.
local function groups(args, kwargs, meta)
	local set = load(meta)
	local out = pandoc.Blocks({})
	for _, realm in ipairs(set.data.realms) do
		out:insert(pandoc.Header(3, { pandoc.Str(realm.code .. " " .. realm.title) }, pandoc.Attr("realm-" .. realm.code, { "unnumbered" })))
		out:insert(pandoc.Para({ pandoc.Str(realm.summary) }))
		for _, group in ipairs(set.data.groups) do
			if group.code:match("^(%d+)%.") == realm.code then
				out:insert(pandoc.Para({
					pandoc.Strong({ pandoc.Link({ pandoc.Str(group.code .. " " .. group.question) }, groupTarget(group)) }),
					pandoc.Str(" " .. group.summary .. " " .. #group.terms .. " cards."),
				}))
				local items = {}
				for _, cluster in ipairs(group.clusters) do
					local names = pandoc.Inlines({ pandoc.Str(cluster.code .. " " .. cluster.title .. ": ") })
					for index, term in ipairs(cluster.terms) do
						if index > 1 then
							names:insert(pandoc.Str(", "))
						end
						names:insert(pandoc.Link({ pandoc.Str(term.title) }, cardTarget(set, term)))
					end
					names:insert(pandoc.Str("."))
					items[#items + 1] = { pandoc.Plain(names) }
				end
				out:insert(pandoc.BulletList(items))
			end
		end
	end
	out:extend(attribution(set))
	return out
end

local function termList(args, kwargs, meta)
	local set = load(meta)
	local sorted = {}
	for _, term in ipairs(set.data.terms) do
		sorted[#sorted + 1] = term
	end
	table.sort(sorted, function(left, right)
		return left.title:lower() < right.title:lower()
	end)
	local out = pandoc.Blocks({})
	for _, term in ipairs(sorted) do
		out:insert(pandoc.Para({
			pandoc.Strong({ pandoc.Link({ pandoc.Str(term.title) }, cardTarget(set, term)) }),
			pandoc.Str(" (card " .. term.code .. ", " .. STATES[term.state]:lower() .. ", " .. FACES[term.rarity]:lower() .. "). " .. term.summary),
		}))
	end
	out:extend(attribution(set))
	return out
end

local function references(args, kwargs, meta)
	local set = load(meta)
	local used = {}
	for _, term in ipairs(set.data.terms) do
		used[term.anchor] = (used[term.anchor] or 0) + 1
		for _, title in ipairs(term.references) do
			used[title] = (used[title] or 0) + 1
		end
	end
	local out = pandoc.Blocks({})
	for _, reference in ipairs(set.list) do
		local inlines = referenceInlines(set, reference.title, "of the list")
		inlines:insert(pandoc.Str(" Cards: " .. (used[reference.title] or 0) .. "."))
		out:insert(pandoc.Para(inlines))
	end
	out:extend(attribution(set))
	return out
end

-- How many terms the file has, by state or by face or in all, for a sentence of a page.
local function termCount(args, kwargs, meta)
	local set = load(meta)
	local level = text(kwargs["level"])
	if level then
		if type(set.data[level]) ~= "table" then
			lib.fail("the terms file has no level " .. level)
		end
		return pandoc.Str(tostring(#set.data[level]))
	end
	local by, value = text(kwargs["state"]) and "state" or (text(kwargs["face"]) and "rarity" or nil), text(kwargs["state"]) or text(kwargs["face"])
	local count = 0
	for _, term in ipairs(set.data.terms) do
		if not by or term[by] == value then
			count = count + 1
		end
	end
	return pandoc.Str(tostring(count))
end

return {
	["groups"] = groups,
	["cards"] = cards,
	["term-list"] = termList,
	["references"] = references,
	["term-count"] = termCount,
}

-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- figure_lib.lua
--
-- A small drawing library in the visual language of a plastic-model kit's assembly sheet: line drawings in
-- one ink with one accent, parts on a runner with a letter and a number, numbered steps in boxed panels,
-- arrows, and a few pictograms. A figure is a list of straight-line paths, so the same list is written as
-- SVG and as Lottie, and ThorVG draws both the same way. Lettering is drawn as strokes: a figure holds no
-- text element and needs no font. Colours and line widths are the design system's tokens.

local F = {}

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

local SCHEMES = {
	light = readJson("vendor/design/dist/tokens.paper-and-ink.flat.json"),
	dark = readJson("vendor/design/dist/tokens.observatory.flat.json"),
}

-- The roles a figure draws in. lit is the one accent.
local ROLES = { ink = "color.ink", mute = "color.mute", lit = "color.lit", card = "color.card", sunken = "color.sunken" }

-- The colours of a card figure are those of the project's fox mascot. A sticker looks the same on either
-- ground, so only the lettering, which lies on the ground itself, has a colour for each scheme. No two of the
-- colours that change are written alike in the light scheme, because the player exchanges them by value.
local MASCOT = readJson("vendor/mascot/mascot.character.json")
local STICKER = {
	line = { MASCOT["shadow"], MASCOT["shadow"] },
	hair = { MASCOT["hair-base"], MASCOT["hair-base"] },
	mist = { MASCOT["hair-mist"], MASCOT["hair-mist"] },
	skin = { MASCOT["skin"], MASCOT["skin"] },
	cloth = { MASCOT["garment-primary"], MASCOT["garment-primary"] },
	leaf = { MASCOT["accessory"], MASCOT["accessory"] },
	light = { "#fffdf6", "#fffdf6" },
	rim = { "#fdfbf8", "#fdfbf8" },
	faded = { "#8a8280", "#a39b99" },
	letter = { "#5f3533", MASCOT["hair-mist"] },
	fadedLetter = { "#6f6765", "#b9b1af" },
}

local function colour(scheme, role)
	if STICKER[role] then
		return STICKER[role][scheme == "dark" and 2 or 1]
	end
	return SCHEMES[scheme][ROLES[role]]
end

local function lineWidth(name)
	return tonumber((SCHEMES.light["drawing.line." .. name]:gsub("px", "")))
end

F.radius = tonumber((SCHEMES.light["radius.field"]:gsub("px", "")))
F.gap = tonumber((SCHEMES.light["space.gap"]:gsub("px", "")))
F.row = tonumber((SCHEMES.light["space.row"]:gsub("px", "")))
F.textHeight = tonumber((SCHEMES.light["font.size.label"]:gsub("px", ""))) - 3
F.headHeight = tonumber((SCHEMES.light["font.size.text"]:gsub("px", ""))) - 2

-- ---- lettering ------------------------------------------------------------------------------------------

-- Each glyph is strokes on a grid 4 wide and 6 high, y down, the baseline at 6. Original drawings.
local GLYPHS = {
	A = "0,6 0,2 2,0 4,2 4,6|0,4 4,4",
	B = "0,0 0,6 3,6 4,5 4,4 3,3 0,3|0,0 3,0 4,1 4,2 3,3",
	C = "4,1 3,0 1,0 0,1 0,5 1,6 3,6 4,5",
	D = "0,0 0,6 2,6 4,4 4,2 2,0 0,0",
	E = "4,0 0,0 0,6 4,6|0,3 3,3",
	F = "4,0 0,0 0,6|0,3 3,3",
	G = "4,1 3,0 1,0 0,1 0,5 1,6 3,6 4,5 4,3 2,3",
	H = "0,0 0,6|4,0 4,6|0,3 4,3",
	I = "1,0 3,0|2,0 2,6|1,6 3,6",
	J = "4,0 4,5 3,6 1,6 0,5",
	K = "0,0 0,6|4,0 0,3 4,6",
	L = "0,0 0,6 4,6",
	M = "0,6 0,0 2,3 4,0 4,6",
	N = "0,6 0,0 4,6 4,0",
	O = "1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0",
	P = "0,6 0,0 3,0 4,1 4,2 3,3 0,3",
	Q = "1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0|2,4 4,6",
	R = "0,6 0,0 3,0 4,1 4,2 3,3 0,3|2,3 4,6",
	S = "4,1 3,0 1,0 0,1 0,2 1,3 3,3 4,4 4,5 3,6 1,6 0,5",
	T = "0,0 4,0|2,0 2,6",
	U = "0,0 0,5 1,6 3,6 4,5 4,0",
	V = "0,0 2,6 4,0",
	W = "0,0 1,6 2,3 3,6 4,0",
	X = "0,0 4,6|4,0 0,6",
	Y = "0,0 2,3 4,0|2,3 2,6",
	Z = "0,0 4,0 0,6 4,6",
	["0"] = "1,0 3,0 4,1 4,5 3,6 1,6 0,5 0,1 1,0|0.8,5 3.2,1",
	["1"] = "1,1 2,0 2,6|1,6 3,6",
	["2"] = "0,1 1,0 3,0 4,1 4,2 0,6 4,6",
	["3"] = "0,0 4,0 2,2.5 3,2.5 4,3.5 4,5 3,6 1,6 0,5",
	["4"] = "3,6 3,0 0,4 4,4",
	["5"] = "4,0 0,0 0,2.5 3,2.5 4,3.5 4,5 3,6 1,6 0,5",
	["6"] = "3,0 1,0 0,1 0,5 1,6 3,6 4,5 4,4 3,3 0,3",
	["7"] = "0,0 4,0 1.5,6",
	["8"] = "1,3 0,2 0,1 1,0 3,0 4,1 4,2 3,3 1,3 0,4 0,5 1,6 3,6 4,5 4,4 3,3",
	["9"] = "1,6 3,6 4,5 4,1 3,0 1,0 0,1 0,2 1,3 4,3",
	["_"] = "0,6 4,6",
	["-"] = "0.5,3 3.5,3",
	["."] = "1.8,5.4 2.2,5.4 2.2,6 1.8,6 1.8,5.4",
	[":"] = "1.8,1.6 2.2,1.6 2.2,2.2 1.8,2.2 1.8,1.6|1.8,5.4 2.2,5.4 2.2,6 1.8,6 1.8,5.4",
	["/"] = "0,6 4,0",
	["+"] = "2,1 2,5|0,3 4,3",
	["("] = "3,0 2,1 2,5 3,6",
	[")"] = "1,0 2,1 2,5 1,6",
	[","] = "2,5.4 2,6 1.5,7",
	["="] = "0.5,2 3.5,2|0.5,4 3.5,4",
	["!"] = "2,0 2,4|2,5.4 2,6",
	["?"] = "0,1 1,0 3,0 4,1 4,2 2,3.5 2,4.2|2,5.4 2,6",
	[" "] = "",
}
local GLYPH_ADVANCE = 6

function F.textWidth(text, height)
	return (#text * GLYPH_ADVANCE - 2) * height / 6
end

-- ---- a figure -------------------------------------------------------------------------------------------

local Figure = {}
Figure.__index = Figure

function F.new(width, height, fail)
	return setmetatable({ width = width, height = height, items = {}, labels = {}, leaders = {}, solids = {}, fail = fail, motions = {} }, Figure)
end

-- A card figure moves, so its paths are kept in named parts. The paths drawn after this call are of the
-- part named; lettering is always of the part "letters", which never moves.
function Figure:part(name)
	self.current = name
end

-- How a part moves in the loop of a card figure. One of:
--   { kind = "drift", dx =, dy = }               the part goes that far and comes back
--   { kind = "breathe", x =, y =, percent = }    the part grows about a point and comes back
--   { kind = "twitch", x =, y =, degrees =, dy = } the part flicks about a point, and drifts by dy as its block does
--   { kind = "fade", low = }                     the part goes down to that opacity and comes back
--   { kind = "travel", dx =, dy =, from =, to = } a token crosses that far, between two shares of the loop
-- peak is the share of the loop at which a drift, a breath or a fade is furthest from rest.
function Figure:motion(name, motion)
	if name == "letters" or name == "ground" then
		self.fail("the " .. name .. " of a card figure do not move")
	end
	self.motions[name] = motion
end

-- options: stroke and fill are roles, width is "narrow" or "wide", step is the step the path appears at
-- (0: from the start), closed closes the path.
function Figure:path(points, options)
	options = options or {}
	self.items[#self.items + 1] = {
		points = points,
		closed = options.closed or false,
		stroke = options.stroke,
		fill = options.fill,
		width = lineWidth(options.width or "narrow"),
		step = options.step or 0,
		part = options.part or self.current or "ground",
	}
end

-- A path with curves. Each vertex is x, y, then the tangent that comes in and the one that goes out, both from
-- the vertex. units is the width of the line.
function Figure:curve(vertices, options)
	self:path(vertices, options)
	self.items[#self.items].width = options.units or 0
end

function Figure:rect(x, y, width, height, options)
	options = options or {}
	options.closed = true
	self:path({ { x, y }, { x + width, y }, { x + width, y + height }, { x, y + height } }, options)
end

function Figure:line(x1, y1, x2, y2, options)
	self:path({ { x1, y1 }, { x2, y2 } }, options)
end

function Figure:dashed(x1, y1, x2, y2, options)
	local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
	local dash, gap = 5, 3
	local at = 0
	while at < length do
		local from, to = at / length, math.min(at + dash, length) / length
		self:line(x1 + (x2 - x1) * from, y1 + (y2 - y1) * from, x1 + (x2 - x1) * to, y1 + (y2 - y1) * to, options)
		at = at + dash + gap
	end
end

function Figure:circle(x, y, radius, options)
	local points = {}
	for index = 0, 23 do
		local angle = index * math.pi / 12
		points[#points + 1] = { x + radius * math.cos(angle), y + radius * math.sin(angle) }
	end
	options = options or {}
	options.closed = true
	self:path(points, options)
end

-- Lettering in upper case, with its left edge at x and its baseline at y. The box of every label is kept,
-- so the figure can prove that no two labels overlap and that no leader line runs through a label.
function Figure:text(x, y, text, height, options)
	options = options or {}
	text = text:upper()
	local scale = height / 6
	local cursor = x
	for index = 1, #text do
		local character = text:sub(index, index)
		local glyph = GLYPHS[character]
		if glyph == nil then
			self.fail("a figure has no lettering for '" .. character .. "' in: " .. text)
		end
		for stroke in glyph:gmatch("[^|]+") do
			local points = {}
			for gx, gy in stroke:gmatch("([%d%.]+),([%d%.]+)") do
				points[#points + 1] = { cursor + tonumber(gx) * scale, y - height + tonumber(gy) * scale }
			end
			self:path(points, { stroke = options.role or "ink", width = "narrow", step = options.step, part = "letters" })
			if options.units then
				self.items[#self.items].width = options.units
			end
		end
		cursor = cursor + GLYPH_ADVANCE * scale
	end
	self.labels[#self.labels + 1] = {
		text = text, x1 = x - 1, y1 = y - height - 1, x2 = x + F.textWidth(text, height) + 1, y2 = y + height / 6 + 1,
	}
end

function Figure:textCentred(centre, y, text, height, options)
	self:text(centre - F.textWidth(text, height) / 2, y, text, height, options)
end

-- An arrow from one point to another, with a filled head. It is kept as a leader for the overlap check.
function Figure:arrow(x1, y1, x2, y2, options)
	options = options or {}
	local role = options.role or "lit"
	self:line(x1, y1, x2, y2, { stroke = role, width = "wide", step = options.step })
	local angle = math.atan(y2 - y1, x2 - x1)
	local size = 7
	self:path({
		{ x2, y2 },
		{ x2 - size * math.cos(angle - 0.45), y2 - size * math.sin(angle - 0.45) },
		{ x2 - size * math.cos(angle + 0.45), y2 - size * math.sin(angle + 0.45) },
	}, { closed = true, fill = role, stroke = role, width = "narrow", step = options.step })
	self.leaders[#self.leaders + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

-- A box in an oblique projection: its front, and its top and right side going back by depth.
function Figure:box(x, y, width, height, depth, options)
	options = options or {}
	local step = options.step
	local back = depth * 0.6
	self:path({ { x, y }, { x + depth, y - back }, { x + width + depth, y - back }, { x + width, y } },
		{ closed = true, stroke = "ink", fill = "sunken", width = "wide", step = step })
	self:path({ { x + width, y }, { x + width + depth, y - back }, { x + width + depth, y + height - back }, { x + width, y + height } },
		{ closed = true, stroke = "ink", fill = "sunken", width = "wide", step = step })
	self:rect(x, y, width, height, { stroke = "ink", fill = "card", width = "wide", step = step })
	-- A label may not lie on a box.
	self.solids[#self.solids + 1] = { x1 = x, y1 = y - back, x2 = x + width + depth, y2 = y + height }
end

local function overlap(a, b)
	return a.x1 < b.x2 and b.x1 < a.x2 and a.y1 < b.y2 and b.y1 < a.y2
end

local function crosses(leader, box)
	-- Sampled along the leader: a leader is short, and a sample every unit cannot step over a label.
	local length = math.max(1, math.sqrt((leader.x2 - leader.x1) ^ 2 + (leader.y2 - leader.y1) ^ 2))
	for at = 0, length do
		local x = leader.x1 + (leader.x2 - leader.x1) * at / length
		local y = leader.y1 + (leader.y2 - leader.y1) * at / length
		if x > box.x1 and x < box.x2 and y > box.y1 and y < box.y2 then
			return true
		end
	end
	return false
end

-- Fails the render when two labels overlap, a leader runs through a label, or a label leaves the figure.
function Figure:check()
	for index, label in ipairs(self.labels) do
		if label.x1 < 0 or label.y1 < 0 or label.x2 > self.width or label.y2 > self.height then
			self.fail("the label '" .. label.text .. "' leaves its figure")
		end
		for other = index + 1, #self.labels do
			if overlap(label, self.labels[other]) then
				self.fail("the labels '" .. label.text .. "' and '" .. self.labels[other].text .. "' overlap")
			end
		end
		for _, leader in ipairs(self.leaders) do
			if crosses(leader, label) then
				self.fail("a leader line runs through the label '" .. label.text .. "'")
			end
		end
		for _, solid in ipairs(self.solids) do
			if overlap(label, solid) then
				self.fail("the label '" .. label.text .. "' lies on a box")
			end
		end
	end
end

-- ---- SVG ------------------------------------------------------------------------------------------------

local function number(value)
	return (string.format("%.2f", value):gsub("0+$", ""):gsub("%.$", ""))
end

-- One step of a path, from one vertex to the next: a curve when either has a tangent, else a line.
local function segment(from, to)
	if not from then
		return "M" .. number(to[1]) .. " " .. number(to[2])
	end
	local ox, oy, ix, iy = from[5] or 0, from[6] or 0, to[3] or 0, to[4] or 0
	if ox == 0 and oy == 0 and ix == 0 and iy == 0 then
		return "L" .. number(to[1]) .. " " .. number(to[2])
	end
	return "C" .. number(from[1] + ox) .. " " .. number(from[2] + oy) .. " " .. number(to[1] + ix) .. " " .. number(to[2] + iy) ..
		" " .. number(to[1]) .. " " .. number(to[2])
end

-- The figure as SVG, in one scheme. Only svg, title, desc, rect and path are written, with presentation
-- attributes: the part of SVG that ThorVG draws.
function Figure:svg(scheme, title, description)
	local out = {
		string.format(
			'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %s %s" width="%s" height="%s" role="img">',
			number(self.width), number(self.height), number(self.width), number(self.height)
		),
		"<title>" .. title:gsub("&", "&amp;"):gsub("<", "&lt;") .. "</title>",
		"<desc>" .. description:gsub("&", "&amp;"):gsub("<", "&lt;") .. "</desc>",
		string.format('<rect x="0" y="0" width="%s" height="%s" fill="%s"/>', number(self.width), number(self.height), colour(scheme, "card")),
	}
	for _, item in ipairs(self.items) do
		-- A token that crosses a card figure is seen only while it moves: the still picture is the figure at rest.
		local motion = self.motions[item.part]
		if not (motion and motion.kind == "travel") then
			local d = {}
			for index, point in ipairs(item.points) do
				d[#d + 1] = segment(item.points[index - 1], point)
			end
			if item.closed then
				if #item.points[1] > 2 then
					d[#d + 1] = segment(item.points[#item.points], item.points[1])
				end
				d[#d + 1] = "Z"
			end
			out[#out + 1] = string.format(
				'<path d="%s" fill="%s" stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"/>',
				table.concat(d, " "),
				item.fill and colour(scheme, item.fill) or "none",
				item.stroke and colour(scheme, item.stroke) or "none",
				number(item.width)
			)
		end
	end
	out[#out + 1] = "</svg>"
	return table.concat(out, "\n") .. "\n"
end

-- ---- Lottie ---------------------------------------------------------------------------------------------

local FRAME_RATE = 30
local STEP_FRAMES = 30
local FADE_FRAMES = 8

local function rgb(scheme, role)
	local hex = colour(scheme, role)
	local red, green, blue = hex:match("#(%x%x)(%x%x)(%x%x)")
	return string.format("[%.4f,%.4f,%.4f,1]", tonumber(red, 16) / 255, tonumber(green, 16) / 255, tonumber(blue, 16) / 255)
end

local function fixed(value)
	return '{"a":0,"k":' .. value .. "}"
end

local function shape(item, scheme)
	local vertices, zeros = {}, {}
	for _, point in ipairs(item.points) do
		vertices[#vertices + 1] = "[" .. number(point[1]) .. "," .. number(point[2]) .. "]"
		zeros[#zeros + 1] = "[0,0]"
	end
	local parts = {
		'{"ty":"sh","ks":{"a":0,"k":{"i":[' .. table.concat(zeros, ",") .. '],"o":[' .. table.concat(zeros, ",") ..
			'],"v":[' .. table.concat(vertices, ",") .. '],"c":' .. tostring(item.closed) .. "}}}",
	}
	if item.stroke then
		parts[#parts + 1] = '{"ty":"st","c":' .. fixed(rgb(scheme, item.stroke)) .. ',"o":' .. fixed("100") ..
			',"w":' .. fixed(number(item.width)) .. ',"lc":2,"lj":2}'
	end
	if item.fill then
		parts[#parts + 1] = '{"ty":"fl","c":' .. fixed(rgb(scheme, item.fill)) .. ',"o":' .. fixed("100") .. ',"r":1}'
	end
	parts[#parts + 1] = '{"ty":"tr","p":' .. fixed("[0,0]") .. ',"a":' .. fixed("[0,0]") .. ',"s":' .. fixed("[100,100]") ..
		',"r":' .. fixed("0") .. ',"o":' .. fixed("100") .. "}"
	return '{"ty":"gr","it":[' .. table.concat(parts, ",") .. "]}"
end

local function quote(text)
	return '"' .. text:gsub('[\\"]', "\\%0"):gsub("\n", "\\n") .. '"'
end

-- The figure as Lottie, in one scheme: one shape layer for each step, which fades in at its step and
-- stays, and one marker for each step. It plays once: the last frame is the whole figure. No expression,
-- no image, no text layer and no precomposition is used.
function Figure:lottie(scheme, name, stepNames, description)
	local steps = #stepNames
	local total = (steps + 1) * STEP_FRAMES
	local layers = {}
	for step = steps, 0, -1 do
		local shapes = {}
		for index = #self.items, 1, -1 do
			if self.items[index].step == step then
				shapes[#shapes + 1] = shape(self.items[index], scheme)
			end
		end
		local start = step == 0 and 0 or (step - 1) * STEP_FRAMES
		local opacity = fixed("100")
		if step > 0 then
			opacity = string.format(
				'{"a":1,"k":[{"t":%d,"s":[0],"i":{"x":[0.5],"y":[1]},"o":{"x":[0.5],"y":[0]}},{"t":%d,"s":[100]}]}',
				start, start + FADE_FRAMES
			)
		end
		layers[#layers + 1] = string.format(
			'{"ddd":0,"ind":%d,"ty":4,"nm":%s,"sr":1,"ks":{"o":%s,"r":%s,"p":%s,"a":%s,"s":%s},"ao":0,"shapes":[%s],"ip":%d,"op":%d,"st":0,"bm":0}',
			steps - step + 1,
			quote(step == 0 and "ground" or ("step " .. step)),
			opacity, fixed("0"), fixed("[0,0,0]"), fixed("[0,0,0]"), fixed("[100,100,100]"),
			table.concat(shapes, ","), start, total
		)
	end
	-- The ground: the card colour under everything.
	layers[#layers + 1] = string.format(
		'{"ddd":0,"ind":%d,"ty":4,"nm":"card","sr":1,"ks":{"o":%s,"r":%s,"p":%s,"a":%s,"s":%s},"ao":0,"shapes":[%s],"ip":0,"op":%d,"st":0,"bm":0}',
		steps + 2, fixed("100"), fixed("0"), fixed("[0,0,0]"), fixed("[0,0,0]"), fixed("[100,100,100]"),
		shape({ points = { { 0, 0 }, { self.width, 0 }, { self.width, self.height }, { 0, self.height } }, closed = true, fill = "card", width = 1 }, scheme),
		total
	)
	local markers = {}
	for step, stepName in ipairs(stepNames) do
		markers[#markers + 1] = string.format('{"tm":%d,"cm":%s,"dr":%d}', (step - 1) * STEP_FRAMES, quote(stepName), STEP_FRAMES)
	end
	return string.format(
		'{"v":"5.7.0","fr":%d,"ip":0,"op":%d,"w":%s,"h":%s,"nm":%s,"ddd":0,"assets":[],"layers":[%s],"markers":[%s],"meta":{"g":"figure_lib.lua","d":%s}}\n',
		FRAME_RATE, total, number(self.width), number(self.height), quote(name),
		table.concat(layers, ","), table.concat(markers, ","), quote(description)
	)
end

-- ---- the loop of a card figure --------------------------------------------------------------------------

-- A card figure is a loop: every part is at rest at the first frame, at the end of the idle range and at
-- the last frame, so either range can repeat with no jump. The idle range is slow and small; the active
-- range, which a reader's pointer or focus asks for, is quicker and goes further.
F.loop = { rate = 12, idle = 72, active = 36, further = 1.7 }

local EASE_ONE = '"i":{"x":[0.5],"y":[1]},"o":{"x":[0.5],"y":[0]}'
local EASE_PLACE = '"i":{"x":0.5,"y":1},"o":{"x":0.5,"y":0}'
local EASE_SIZE = '"i":{"x":[0.5,0.5,0.5],"y":[1,1,1]},"o":{"x":[0.5,0.5,0.5],"y":[0,0,0]}'

local function keys(list, ease)
	local out = {}
	for index, key in ipairs(list) do
		if index < #list then
			out[#out + 1] = string.format('{"t":%s,"s":%s,%s}', number(key[1]), key[2], ease)
		else
			out[#out + 1] = string.format('{"t":%s,"s":%s}', number(key[1]), key[2])
		end
	end
	return '{"a":1,"k":[' .. table.concat(out, ",") .. "]}"
end

-- The times of one swing in each range: rest, furthest, rest, furthest, rest.
local function swing(peak)
	local idle, active = F.loop.idle, F.loop.active
	return { 0, idle * peak, idle, idle + active * peak, idle + active }
end

-- A list of keys with the times strictly rising: of two keys at one time, the first stands.
local function rising(list)
	local out = {}
	for _, key in ipairs(list) do
		if #out == 0 or key[1] > out[#out][1] then
			out[#out + 1] = key
		end
	end
	return out
end

local function transform(motion)
	local opacity, place, anchor, size, turn = fixed("100"), fixed("[0,0,0]"), fixed("[0,0,0]"), fixed("[100,100,100]"), fixed("0")
	if not motion then
		return opacity, place, anchor, size, turn
	end
	local at = swing(motion.peak or 0.5)
	local further = F.loop.further
	if motion.kind == "drift" then
		local function to(scale)
			return "[" .. number(motion.dx * scale) .. "," .. number(motion.dy * scale) .. ",0]"
		end
		place = keys({ { at[1], to(0) }, { at[2], to(1) }, { at[3], to(0) }, { at[4], to(further) }, { at[5], to(0) } }, EASE_PLACE)
	elseif motion.kind == "breathe" then
		local centre = "[" .. number(motion.x) .. "," .. number(motion.y) .. ",0]"
		anchor, place = fixed(centre), fixed(centre)
		local function to(scale)
			local value = number(100 + motion.percent * scale)
			return "[" .. value .. "," .. value .. ",100]"
		end
		size = keys({ { at[1], to(0) }, { at[2], to(1) }, { at[3], to(0) }, { at[4], to(further) }, { at[5], to(0) } }, EASE_SIZE)
	elseif motion.kind == "twitch" then
		-- An ear flicks once in each range, about its base, and goes with the block that wears it.
		anchor = fixed("[" .. number(motion.x) .. "," .. number(motion.y) .. ",0]")
		local function to(scale)
			return "[" .. number(motion.x) .. "," .. number(motion.y + motion.dy * scale) .. ",0]"
		end
		place = keys({ { at[1], to(0) }, { at[2], to(1) }, { at[3], to(0) }, { at[4], to(further) }, { at[5], to(0) } }, EASE_PLACE)
		local idle, active = F.loop.idle, F.loop.active
		local flick, more = "[" .. number(motion.degrees) .. "]", "[" .. number(motion.degrees * further) .. "]"
		turn = keys({ { 0, "[0]" }, { idle * 0.62, "[0]" }, { idle * 0.67, flick }, { idle * 0.74, "[0]" }, { idle, "[0]" },
			{ idle + active * 0.2, "[0]" }, { idle + active * 0.32, more }, { idle + active * 0.48, "[0]" }, { idle + active, "[0]" } }, EASE_ONE)
	elseif motion.kind == "fade" then
		local low = "[" .. number(motion.low) .. "]"
		local lower = "[" .. number(math.max(0, 100 - (100 - motion.low) * further)) .. "]"
		opacity = keys({ { at[1], "[100]" }, { at[2], low }, { at[3], "[100]" }, { at[4], lower }, { at[5], "[100]" } }, EASE_ONE)
	elseif motion.kind == "travel" then
		local idle, active = F.loop.idle, F.loop.active
		local far = "[" .. number(motion.dx) .. "," .. number(motion.dy) .. ",0]"
		-- The token is not seen at rest: at the first frame, between the ranges and at the last frame.
		local seen, places = { { 0, "[0]" } }, { { 0, "[0,0,0]" } }
		for _, range in ipairs({ { 0, idle }, { idle, active } }) do
			local first, last = range[1] + range[2] * motion.from, range[1] + range[2] * motion.to
			local edge = math.min(3, (last - first) / 3)
			places[#places + 1] = { first, "[0,0,0]" }
			places[#places + 1] = { last, far }
			seen[#seen + 1] = { first, "[0]" }
			seen[#seen + 1] = { first + edge, "[100]" }
			seen[#seen + 1] = { last - edge, "[100]" }
			seen[#seen + 1] = { last, "[0]" }
			seen[#seen + 1] = { range[1] + range[2], "[0]" }
			places[#places + 1] = { range[1] + range[2], "[0,0,0]" }
		end
		opacity, place = keys(rising(seen), EASE_ONE), keys(rising(places), EASE_PLACE)
	else
		error("no such motion: " .. tostring(motion.kind))
	end
	return opacity, place, anchor, size, turn
end

-- The paths of one part as Lottie groups. Strokes that follow each other in one ink and width share a
-- group, so the lettering of a label is one group and not one for each stroke. A filled path covers what
-- is under it, so it keeps a group of its own and its place in the order.
local function groups(items, scheme)
	local out, run = {}, nil
	local function close()
		if not run then
			return
		end
		local parts = run.shapes
		if run.stroke then
			parts[#parts + 1] = '{"ty":"st","c":' .. fixed(rgb(scheme, run.stroke)) .. ',"o":' .. fixed("100") ..
				',"w":' .. fixed(number(run.width)) .. ',"lc":2,"lj":2}'
		end
		if run.fill then
			parts[#parts + 1] = '{"ty":"fl","c":' .. fixed(rgb(scheme, run.fill)) .. ',"o":' .. fixed("100") .. ',"r":1}'
		end
		parts[#parts + 1] = '{"ty":"tr","p":' .. fixed("[0,0]") .. ',"a":' .. fixed("[0,0]") .. ',"s":' .. fixed("[100,100]") ..
			',"r":' .. fixed("0") .. ',"o":' .. fixed("100") .. "}"
		out[#out + 1] = '{"ty":"gr","it":[' .. table.concat(parts, ",") .. "]}"
		run = nil
	end
	for index = #items, 1, -1 do
		local item = items[index]
		if not run or item.fill or run.fill or run.stroke ~= item.stroke or run.width ~= item.width then
			close()
			run = { shapes = {}, stroke = item.stroke, fill = item.fill, width = item.width }
		end
		local vertices, into, out_of = {}, {}, {}
		for _, point in ipairs(item.points) do
			vertices[#vertices + 1] = "[" .. number(point[1]) .. "," .. number(point[2]) .. "]"
			into[#into + 1] = "[" .. number(point[3] or 0) .. "," .. number(point[4] or 0) .. "]"
			out_of[#out_of + 1] = "[" .. number(point[5] or 0) .. "," .. number(point[6] or 0) .. "]"
		end
		run.shapes[#run.shapes + 1] = '{"ty":"sh","ks":{"a":0,"k":{"i":[' .. table.concat(into, ",") .. '],"o":[' ..
			table.concat(out_of, ",") .. '],"v":[' .. table.concat(vertices, ",") .. '],"c":' .. tostring(item.closed) .. "}}}"
	end
	close()
	return table.concat(out, ",")
end

-- The figure as a Lottie loop, in one scheme: one shape layer for each part, the tokens on top, then the
-- lettering, then the other parts as drawn, then the card. Two markers name the ranges. No expression, no
-- image, no text layer and no precomposition is used.
function Figure:lottieLoop(scheme, name, description)
	local total = F.loop.idle + F.loop.active
	local order, byPart = {}, {}
	for _, item in ipairs(self.items) do
		if not byPart[item.part] then
			byPart[item.part] = {}
			order[#order + 1] = item.part
		end
		table.insert(byPart[item.part], item)
	end
	local sorted = {}
	local function take(want)
		for index = #order, 1, -1 do
			local motion = self.motions[order[index]]
			local kind = (motion and motion.kind == "travel") and "token" or (order[index] == "letters" and "letters" or "part")
			if kind == want then
				sorted[#sorted + 1] = order[index]
			end
		end
	end
	take("token")
	take("letters")
	take("part")
	local layers = {}
	for index, part in ipairs(sorted) do
		local opacity, place, anchor, size, turn = transform(self.motions[part])
		layers[#layers + 1] = string.format(
			'{"ddd":0,"ind":%d,"ty":4,"nm":%s,"sr":1,"ks":{"o":%s,"r":%s,"p":%s,"a":%s,"s":%s},"ao":0,"shapes":[%s],"ip":0,"op":%d,"st":0,"bm":0}',
			index, quote(part), opacity, turn, place, anchor, size, groups(byPart[part], scheme), total
		)
	end
	layers[#layers + 1] = string.format(
		'{"ddd":0,"ind":%d,"ty":4,"nm":"card","sr":1,"ks":{"o":%s,"r":%s,"p":%s,"a":%s,"s":%s},"ao":0,"shapes":[%s],"ip":0,"op":%d,"st":0,"bm":0}',
		#sorted + 1, fixed("100"), fixed("0"), fixed("[0,0,0]"), fixed("[0,0,0]"), fixed("[100,100,100]"),
		shape({ points = { { 0, 0 }, { self.width, 0 }, { self.width, self.height }, { 0, self.height } }, closed = true, fill = "card", width = 1 }, scheme),
		total
	)
	return string.format(
		'{"v":"5.7.0","fr":%d,"ip":0,"op":%d,"w":%s,"h":%s,"nm":%s,"ddd":0,"assets":[],"layers":[%s],"markers":[{"tm":0,"cm":"idle","dr":%d},{"tm":%d,"cm":"active","dr":%d}],"meta":{"g":"figure_lib.lua","d":%s}}\n',
		F.loop.rate, total, number(self.width), number(self.height), quote(name),
		table.concat(layers, ","), F.loop.idle, F.loop.idle, F.loop.active, quote(description)
	)
end

-- The colours of a scheme as Lottie writes them, in the order of F.roles, so the player can give a loop
-- written in the light scheme the colours of the dark one.
F.roles = { "ink", "mute", "lit", "card", "sunken", "letter", "faded", "fadedLetter" }

function F.palette(scheme)
	local out = {}
	for _, role in ipairs(F.roles) do
		out[#out + 1] = rgb(scheme, role)
	end
	return out
end

-- ---- card figures ---------------------------------------------------------------------------------------

-- A card figure is one of five small drawings, chosen by name, with the labels its card gives. Every one is
-- 320 by 200. A label that is too wide for its place is lettered smaller, down to a floor; under the floor
-- the render stops and names the label, and its owner shortens it. A card is never left without a figure.
local CARD_WIDTH, CARD_HEIGHT, LETTER, LETTER_FLOOR = 320, 200, 9.5, 6

-- They are drawn as stickers, in the manner of the project's fox mascot: flat fills, one thick warm outline
-- with round joins, and a light rim behind each silhouette, so that it has an edge on a dark ground too. The
-- block that leads a drawing wears her ears and her closed, smiling eyes, and what crosses a drawing is her
-- hidama, a ball of light. The outlines of the ear, the eye and the leaf are hers, from her favicon.
local OUTLINE, RIM = 3, 9

local function fitted(fail, text, room)
	local height = LETTER
	while F.textWidth(text, height) > room do
		height = height - 0.5
		if height < LETTER_FLOOR then
			fail("the label '" .. text .. "' is too long for its card figure: it has " .. #text .. " characters and " ..
				math.floor((room * 6 / LETTER_FLOOR + 2) / GLYPH_ADVANCE) .. " fit")
		end
	end
	return height
end

local function count(fail, template, labels, least, most)
	if #labels < least or #labels > most then
		fail("a card figure '" .. template .. "' takes " .. least .. " to " .. most .. " labels, not " .. #labels)
	end
end

-- Each vertex is x, y, then the tangent that comes in and the one that goes out, from the vertex.
local EAR = { { -5.5, 0.5, 0, 0, 0, 0 }, { -2.6, -10.2, -0.6, 1.4, 0.8, -0.4 }, { 3.5, -2.5, 0, 0, 0, 0 } }
local EAR_INNER = { { -3.6, -0.6, 0, 0, 0, 0 }, { -2.3, -7.4, -0.3, 1, 0.5, -0.2 }, { 1.6, -2.6, 0, 0, 0, 0 } }
local CLOSED_EYE = { { -2.1, 0.7, 0, 0, 0.9, -2.2 }, { 2.1, 0.7, -0.9, -2.2, 0, 0 } }
local LEAF_HALF = {
	{ 0, -3.05 }, { 0.42, -1.85 }, { 1.1, -2.2 }, { 0.8, -0.95 }, { 1.8, -1.8 }, { 1.85, -1.2 }, { 2.95, -1.45 },
	{ 2.3, -0.45 }, { 2.75, -0.1 }, { 1.2, 0.85 }, { 1.35, 1.45 }, { 0.28, 1.05 },
}

local function placed(vertices, x, y, scale, mirrored)
	local side, out = mirrored and -1 or 1, {}
	for index, v in ipairs(vertices) do
		out[index] = { x + side * v[1] * scale, y + v[2] * scale, side * (v[3] or 0) * scale, (v[4] or 0) * scale, side * (v[5] or 0) * scale, (v[6] or 0) * scale }
	end
	return out
end

local function roundedBox(x, y, width, height, radius)
	local r = math.min(radius, width / 2, height / 2)
	local k = r * 0.5523
	return {
		{ x + r, y, -k, 0, 0, 0 }, { x + width - r, y, 0, 0, k, 0 },
		{ x + width, y + r, 0, -k, 0, 0 }, { x + width, y + height - r, 0, 0, 0, k },
		{ x + width - r, y + height, k, 0, 0, 0 }, { x + r, y + height, 0, 0, -k, 0 },
		{ x, y + height - r, 0, k, 0, 0 }, { x, y + r, 0, 0, 0, -k },
	}
end

local function oval(x, y, across, down)
	local kx, ky = across * 0.5523, down * 0.5523
	return { { x, y - down, -kx, 0, kx, 0 }, { x + across, y, 0, -ky, 0, ky }, { x, y + down, kx, 0, -kx, 0 }, { x - across, y, 0, ky, 0, -ky } }
end

-- Blocks of a drawing. A block has x, y, width, height and fill; fox gives it the ears and the face, and dy is
-- how far it drifts. All the rims are drawn first, so no rim lies on another block.
local function stickers(figure, blocks)
	local function ears(block, draw)
		local scale = block.ear or 1.25
		for side, share in ipairs({ 0.24, 0.76 }) do
			draw(block, block.x + block.width * share, block.y + 2, scale, side == 2, side)
		end
	end
	local function move(name, block)
		if block.dy then
			figure:motion(name, { kind = "drift", dx = 0, dy = block.dy })
		end
	end
	local function twitch(name, block, x, y, mirrored)
		figure:motion(name, { kind = "twitch", x = x, y = y, degrees = mirrored and 9 or -9, dy = block.dy or 0 })
	end
	for index, block in ipairs(blocks) do
		figure:part("rim " .. index)
		figure:curve(roundedBox(block.x, block.y, block.width, block.height, block.radius or 9), { closed = true, fill = "rim", stroke = "rim", units = RIM })
		move("rim " .. index, block)
		if block.fox then
			ears(block, function(_, x, y, scale, mirrored, side)
				local name = "ear rim " .. index .. "." .. side
				figure:part(name)
				figure:curve(placed(EAR, x, y, scale, mirrored), { closed = true, fill = "rim", stroke = "rim", units = RIM })
				twitch(name, block, x, y, mirrored)
			end)
		end
	end
	for index, block in ipairs(blocks) do
		if block.fox then
			ears(block, function(_, x, y, scale, mirrored, side)
				local name = "ear " .. index .. "." .. side
				figure:part(name)
				figure:curve(placed(EAR, x, y, scale, mirrored), { closed = true, fill = "hair", stroke = "line", units = OUTLINE })
				figure:curve(placed(EAR_INNER, x, y, scale, mirrored), { closed = true, fill = "mist" })
				twitch(name, block, x, y, mirrored)
			end)
		end
		local x, y, width, height = block.x, block.y, block.width, block.height
		local name = "block " .. index
		figure:part(name)
		figure:curve(roundedBox(x, y, width, height, block.radius or 9), { closed = true, fill = block.fox and "hair" or block.fill, stroke = "line", units = OUTLINE })
		if block.fox then
			local top = y + height * 0.3
			figure:curve(roundedBox(x + 4, top, width - 8, y + height - 3.5 - top, height * 0.3), { closed = true, fill = "skin" })
			local middle, eye = top + (y + height - 3.5 - top) * 0.45, math.min(height / 26, 1.7)
			for _, side in ipairs({ -1, 1 }) do
				local across = math.min(width * 0.19, 15) * side
				figure:curve(placed(CLOSED_EYE, x + width / 2 + across, middle, eye, false), { stroke = "line", units = 2 * eye })
				figure:curve(oval(x + width / 2 + across * 1.45, middle + 3.6 * eye, 1.9 * eye, 1.1 * eye), { closed = true, fill = "hair" })
			end
		end
		if block.leaf then
			local leaf = {}
			for at = 1, #LEAF_HALF do leaf[#leaf + 1] = LEAF_HALF[at] end
			for at = #LEAF_HALF, 2, -1 do leaf[#leaf + 1] = { -LEAF_HALF[at][1], LEAF_HALF[at][2] } end
			local lx, ly = x + width * 0.82, y + height * 0.16
			figure:curve(placed({ { 0, 0.9 }, { 0.3, 2.7 } }, lx, ly, 3, false), { stroke = "line", units = 1.6 })
			figure:curve(placed(leaf, lx, ly, 3, false), { closed = true, fill = "leaf", stroke = "line", units = 1.4 })
		end
		move(name, block)
		-- A label may not lie on a block.
		figure.solids[#figure.solids + 1] = { x1 = x, y1 = y, x2 = x + width, y2 = y + height }
	end
end

-- Her ball of light. As a token it crosses an arrow; alone it floats and pulses.
local function hidama(figure, name, x, y, radius)
	figure:part(name)
	figure:curve(oval(x, y, radius, radius), { closed = true, fill = "rim", stroke = "rim", units = 6 })
	figure:curve(oval(x, y, radius, radius), { closed = true, fill = "light", stroke = "line", units = 2.2 })
end

local function floating(figure, x, y)
	hidama(figure, "hidama", x, y, 5)
	figure:motion("hidama", { kind = "drift", dx = 0, dy = 3 })
end

local function stickerArrow(figure, x1, y1, x2, y2, role)
	local angle, size = math.atan(y2 - y1, x2 - x1), 8
	local bx, by = x2 - size * 0.8 * math.cos(angle), y2 - size * 0.8 * math.sin(angle)
	local head = {
		{ x2, y2 },
		{ x2 - size * math.cos(angle - 0.55), y2 - size * math.sin(angle - 0.55) },
		{ x2 - size * math.cos(angle + 0.55), y2 - size * math.sin(angle + 0.55) },
	}
	-- The rim first, as for a block: a warm dark line alone is lost on a dark ground.
	if not role then
		figure:curve({ { x1, y1 }, { bx, by } }, { stroke = "rim", units = 7 })
		figure:curve(head, { closed = true, fill = "rim", stroke = "rim", units = 6 })
	end
	figure:curve({ { x1, y1 }, { bx, by } }, { stroke = role or "line", units = 3 })
	figure:curve(head, { closed = true, fill = role or "line", stroke = role or "line", units = 2 })
	figure.leaders[#figure.leaders + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

local FILLS = { "cloth", "mist", "leaf", "hair" }
local CARDS = {}

-- Blocks in order, top to bottom, joined by arrows. The ball of light goes down each arrow in turn.
function CARDS.flow(figure, labels)
	count(figure.fail, "flow", labels, 2, 4)
	local width, height, left = 56, 26, 30
	local pitch = math.min(56, 138 / (#labels - 1))
	local top = (CARD_HEIGHT - (#labels - 1) * pitch - height) / 2 + 5
	local centre, blocks = left + width / 2, {}
	for index = 1, #labels do
		blocks[index] = { x = left, y = top + (index - 1) * pitch, width = width, height = height, fox = index == 1, fill = FILLS[(index - 2) % #FILLS + 1] }
	end
	stickers(figure, blocks)
	floating(figure, left + width + 6, top - 5)
	for index, label in ipairs(labels) do
		local y = blocks[index].y
		local x = left + width + 20
		local letter = fitted(figure.fail, label, CARD_WIDTH - x - 10)
		figure:text(x, y + height / 2 + letter / 2, label, letter, { role = "letter", units = 1.7 })
		if index < #labels then
			local from, to = y + height + 5, y + pitch - 4
			figure:part("arrows")
			stickerArrow(figure, centre, from, centre, to)
			hidama(figure, "token " .. index, centre, from, 4)
			figure:motion("token " .. index, { kind = "travel", dx = 0, dy = to - from,
				from = 0.05 + 0.9 * (index - 1) / (#labels - 1), to = 0.05 + 0.9 * index / (#labels - 1) })
		end
	end
end

-- Two parties and what passes between them. The ball of light crosses; the parties bob a little, out of step.
function CARDS.pair(figure, labels, between)
	count(figure.fail, "pair", labels, 2, 2)
	if not between then
		figure.fail("a card figure 'pair' needs what passes between its two parties")
	end
	local width, height, y = 78, 58, 74
	local blocks = {
		{ x = 36, y = y, width = width, height = height, fox = true, leaf = true, ear = 2, radius = 18, dy = -1.5 },
		{ x = CARD_WIDTH - 36 - width, y = y, width = width, height = height, fill = "cloth", radius = 18, dy = 1.5 },
	}
	stickers(figure, blocks)
	for index, label in ipairs(labels) do
		local middle = blocks[index].x + width / 2
		local letter = fitted(figure.fail, label, 2 * math.min(middle, CARD_WIDTH - middle) - 12)
		figure:textCentred(middle, y + height + 22, label, letter, { role = "letter", units = 1.7 })
	end
	local from, to = blocks[1].x + width + 9, blocks[2].x - 7
	figure:part("arrows")
	stickerArrow(figure, from, y + height / 2, to, y + height / 2)
	hidama(figure, "token", from, y + height / 2, 5)
	figure:motion("token", { kind = "travel", dx = to - from, dy = 0, from = 0.1, to = 0.9 })
	local letter = fitted(figure.fail, between, CARD_WIDTH - 24)
	figure:textCentred(CARD_WIDTH / 2, 36, between, letter, { role = "letter", units = 1.7 })
end

-- Layers, the top one first. The layers move apart a little and come back.
function CARDS.stack(figure, labels)
	count(figure.fail, "stack", labels, 2, 4)
	local width, height, left = 112, 27, 26
	local pitch = #labels == 4 and 40 or 43
	local top = (CARD_HEIGHT - (#labels - 1) * pitch - height) / 2 + 5
	local blocks = {}
	for index = 1, #labels do
		blocks[index] = { x = left, y = top + (index - 1) * pitch, width = width, height = height, radius = 12, fox = index == 1,
			fill = FILLS[(index - 2) % #FILLS + 1], dy = (index - (#labels + 1) / 2) * 1.8 }
	end
	stickers(figure, blocks)
	floating(figure, left + width + 4, top - 7)
	for index, label in ipairs(labels) do
		local x = left + width + 18
		local letter = fitted(figure.fail, label, CARD_WIDTH - x - 8)
		figure:text(x, blocks[index].y + height / 2 + letter / 2, label, letter, { role = "letter", units = 1.7 })
	end
end

-- Bands of distance about one point, the nearest first. Each band breathes, one after the other.
function CARDS.rings(figure, labels)
	count(figure.fail, "rings", labels, 2, 4)
	local x, y, pitch, column = 96, CARD_HEIGHT / 2, 36, 200
	local last = #labels - 1
	local function radiusOf(index)
		return 34 + (index - 1) * 48 / last
	end
	figure:part("rim")
	figure:curve(oval(x, y, radiusOf(#labels), radiusOf(#labels)), { closed = true, fill = "rim", stroke = "rim", units = RIM })
	local fills = { "skin", "mist", "cloth", "hair" }
	for index = #labels, 1, -1 do
		local radius = radiusOf(index)
		figure:part("ring " .. index)
		figure:curve(oval(x, y, radius, radius), { closed = true, fill = fills[index], stroke = "line", units = OUTLINE })
		figure:motion("ring " .. index, { kind = "breathe", x = x, y = y, percent = 2, peak = 0.25 + 0.5 * (index - 1) / last })
	end
	for index, label in ipairs(labels) do
		local radius = radiusOf(index) - 4
		local line = y - (#labels - 1) * pitch / 2 + (index - 1) * pitch
		local rise = math.max(-radius * 0.8, math.min(radius * 0.8, line - y))
		local px = x + math.sqrt(radius * radius - rise * rise)
		figure:part("leaders")
		figure:curve({ { px, y + rise }, { column - 7, line } }, { stroke = "rim", units = 4.6 })
		figure:curve({ { px, y + rise }, { column - 7, line } }, { stroke = "line", units = 1.8 })
		figure:curve(oval(px, y + rise, 2.6, 2.6), { closed = true, fill = "light", stroke = "line", units = 1.6 })
		local letter = fitted(figure.fail, label, CARD_WIDTH - column - 6)
		figure:text(column, line + letter / 2, label, letter, { role = "letter", units = 1.7 })
	end
	stickers(figure, { { x = x - 18, y = y - 11, width = 36, height = 26, fox = true, ear = 1.05, radius = 11 } })
end

-- What is not here, dashed and grey with its ears down to an outline, and under it what stands in its place.
function CARDS.absent(figure, labels)
	count(figure.fail, "absent", labels, 1, 2)
	local width, height = 212, 40
	local left = (CARD_WIDTH - width) / 2
	local top = #labels == 2 and 38 or (CARD_HEIGHT - height) / 2
	figure:part("absent")
	-- The outline as short strokes: the corners are followed, so the dashes turn with them.
	local outline, r = {}, 16
	for _, corner in ipairs({ { left + width - r, top + r, -90 }, { left + width - r, top + height - r, 0 }, { left + r, top + height - r, 90 }, { left + r, top + r, 180 } }) do
		for step = 0, 6 do
			local angle = math.rad(corner[3] + step * 15)
			outline[#outline + 1] = { corner[1] + r * math.cos(angle), corner[2] + r * math.sin(angle) }
		end
	end
	outline[#outline + 1] = outline[1]
	local dash, gap, along, run = 8, 7, 0, {}
	for index = 1, #outline - 1 do
		local a, b = outline[index], outline[index + 1]
		local length = math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2)
		local at = 0
		while at < length do
			local phase = along % (dash + gap)
			local on = phase < dash
			local step = math.min(length - at, (on and dash or dash + gap) - phase + 1e-6)
			if on then
				local function point(d) return { a[1] + (b[1] - a[1]) * d / length, a[2] + (b[2] - a[2]) * d / length } end
				if #run == 0 then run[1] = point(at) end
				run[#run + 1] = point(at + step)
			elseif #run > 0 then
				figure:curve(run, { stroke = "faded", units = OUTLINE })
				run = {}
			end
			at, along = at + step, along + step
		end
	end
	if #run > 0 then figure:curve(run, { stroke = "faded", units = OUTLINE }) end
	for side, share in ipairs({ 0.12, 0.88 }) do
		figure:curve(placed(EAR, left + width * share, top - 3, 1.5, side == 2), { stroke = "faded", units = OUTLINE })
	end
	figure:motion("absent", { kind = "fade", low = 55 })
	local letter = fitted(figure.fail, labels[1], width - 24)
	figure:textCentred(CARD_WIDTH / 2, top + height / 2 + letter / 2, labels[1], letter, { role = "fadedLetter", units = 1.7 })
	if #labels == 2 then
		local under = CARD_HEIGHT - 30 - height
		figure:part("arrows")
		stickerArrow(figure, CARD_WIDTH / 2, top + height + 9, CARD_WIDTH / 2, under - 7, "faded")
		figure:part("stands")
		figure:curve(roundedBox(left, under, width, height, 16), { closed = true, fill = "rim", stroke = "rim", units = RIM })
		figure:curve(roundedBox(left, under, width, height, 16), { closed = true, fill = "mist", stroke = "line", units = OUTLINE })
		letter = fitted(figure.fail, labels[2], width - 24)
		figure:textCentred(CARD_WIDTH / 2, under + height / 2 + letter / 2, labels[2], letter, { role = "line", units = 1.7 })
	end
end

F.cardTemplates = { "flow", "pair", "stack", "rings", "absent" }

-- The figure of a card. template is one of F.cardTemplates.
function F.card(template, labels, between, fail)
	local drawCard = CARDS[template]
	if not drawCard then
		fail("no card figure '" .. tostring(template) .. "'; one of: " .. table.concat(F.cardTemplates, ", "))
	end
	local figure = F.new(CARD_WIDTH, CARD_HEIGHT, fail)
	drawCard(figure, labels, between)
	figure:part(nil)
	return figure
end

-- ---- pictograms -----------------------------------------------------------------------------------------

-- Each pictogram is drawn in a square of the given size with its top left corner at x, y.
F.pictograms = {
	{ name = "repeat", words = "REPEAT FOR EACH ONE", draw = function(figure, x, y, size, step)
		figure:path({ { x + size * 0.8, y + size * 0.35 }, { x + size * 0.8, y + size * 0.2 }, { x + size * 0.2, y + size * 0.2 }, { x + size * 0.2, y + size * 0.8 }, { x + size * 0.55, y + size * 0.8 } },
			{ stroke = "ink", width = "wide", step = step })
		figure:arrow(x + size * 0.55, y + size * 0.8, x + size * 0.85, y + size * 0.8, { role = "ink", step = step })
	end },
	{ name = "never", words = "DO NOT DO THIS", draw = function(figure, x, y, size, step)
		figure:circle(x + size / 2, y + size / 2, size * 0.4, { stroke = "ink", width = "wide", step = step })
		figure:line(x + size * 0.22, y + size * 0.22, x + size * 0.78, y + size * 0.78, { stroke = "ink", width = "wide", step = step })
	end },
	{ name = "orientation", words = "MIND THE ORDER OR THE DIRECTION", draw = function(figure, x, y, size, step)
		figure:arrow(x + size * 0.2, y + size * 0.8, x + size * 0.2, y + size * 0.15, { role = "ink", step = step })
		figure:arrow(x + size * 0.2, y + size * 0.8, x + size * 0.85, y + size * 0.8, { role = "ink", step = step })
	end },
	{ name = "optional", words = "AN OPTIONAL PART", draw = function(figure, x, y, size, step)
		local a, b = x + size * 0.15, y + size * 0.2
		local c, d = x + size * 0.85, y + size * 0.8
		figure:dashed(a, b, c, b, { stroke = "ink", width = "wide", step = step })
		figure:dashed(c, b, c, d, { stroke = "ink", width = "wide", step = step })
		figure:dashed(c, d, a, d, { stroke = "ink", width = "wide", step = step })
		figure:dashed(a, d, a, b, { stroke = "ink", width = "wide", step = step })
	end },
	{ name = "choose", words = "CHOOSE ONE", draw = function(figure, x, y, size, step)
		figure:rect(x + size * 0.05, y + size * 0.3, size * 0.32, size * 0.4, { stroke = "ink", width = "wide", step = step })
		figure:rect(x + size * 0.63, y + size * 0.3, size * 0.32, size * 0.4, { stroke = "ink", width = "wide", step = step })
		figure:line(x + size * 0.44, y + size * 0.75, x + size * 0.56, y + size * 0.25, { stroke = "ink", width = "wide", step = step })
	end },
	{ name = "attention", words = "ATTENTION", draw = function(figure, x, y, size, step)
		figure:path({ { x + size / 2, y + size * 0.1 }, { x + size * 0.92, y + size * 0.85 }, { x + size * 0.08, y + size * 0.85 } },
			{ closed = true, stroke = "lit", width = "wide", step = step })
		figure:line(x + size / 2, y + size * 0.35, x + size / 2, y + size * 0.6, { stroke = "lit", width = "wide", step = step })
		figure:line(x + size / 2, y + size * 0.7, x + size / 2, y + size * 0.72, { stroke = "lit", width = "wide", step = step })
	end },
}

function F.pictogram(name)
	for _, pictogram in ipairs(F.pictograms) do
		if pictogram.name == name then
			return pictogram
		end
	end
	return nil
end

return F

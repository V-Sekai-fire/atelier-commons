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

local function colour(scheme, role)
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
				d[#d + 1] = (index == 1 and "M" or "L") .. number(point[1]) .. " " .. number(point[2])
			end
			if item.closed then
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
	local opacity, place, anchor, size = fixed("100"), fixed("[0,0,0]"), fixed("[0,0,0]"), fixed("[100,100,100]")
	if not motion then
		return opacity, place, anchor, size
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
	return opacity, place, anchor, size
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
		local vertices, zeros = {}, {}
		for _, point in ipairs(item.points) do
			vertices[#vertices + 1] = "[" .. number(point[1]) .. "," .. number(point[2]) .. "]"
			zeros[#zeros + 1] = "[0,0]"
		end
		run.shapes[#run.shapes + 1] = '{"ty":"sh","ks":{"a":0,"k":{"i":[' .. table.concat(zeros, ",") .. '],"o":[' ..
			table.concat(zeros, ",") .. '],"v":[' .. table.concat(vertices, ",") .. '],"c":' .. tostring(item.closed) .. "}}}"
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
		local opacity, place, anchor, size = transform(self.motions[part])
		layers[#layers + 1] = string.format(
			'{"ddd":0,"ind":%d,"ty":4,"nm":%s,"sr":1,"ks":{"o":%s,"r":%s,"p":%s,"a":%s,"s":%s},"ao":0,"shapes":[%s],"ip":0,"op":%d,"st":0,"bm":0}',
			index, quote(part), opacity, fixed("0"), place, anchor, size, groups(byPart[part], scheme), total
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
F.roles = { "ink", "mute", "lit", "card", "sunken" }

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
local CARD_WIDTH, CARD_HEIGHT, LETTER, LETTER_FLOOR = 320, 200, 9, 6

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

-- A small filled diamond: the token that crosses an arrow.
local function token(figure, name, x, y)
	figure:path({ { x, y - 4 }, { x + 4, y }, { x, y + 4 }, { x - 4, y } }, { closed = true, fill = "lit", stroke = "lit", part = name })
end

local CARDS = {}

-- Boxes in order, top to bottom, joined by arrows. A token goes down each arrow in turn.
function CARDS.flow(figure, labels)
	count(figure.fail, "flow", labels, 2, 4)
	local width, height, depth = 46, 18, 10
	local pitch = math.min(52, (CARD_HEIGHT - 28 - height) / (#labels - 1))
	local left = 28
	local top = (CARD_HEIGHT - (#labels - 1) * pitch - height) / 2 + depth * 0.3
	local centre = left + width / 2
	for index, label in ipairs(labels) do
		local y = top + (index - 1) * pitch
		figure:part("box " .. index)
		figure:box(left, y, width, height, depth)
		local x = left + width + depth + 12
		local letter = fitted(figure.fail, label, CARD_WIDTH - x - 10)
		figure:text(x, y + height / 2 + letter / 2, label, letter)
		if index < #labels then
			local from, to = y + height + 4, y + pitch - depth * 0.6 - 4
			figure:part("arrows")
			figure:arrow(centre, from, centre, to)
			token(figure, "token " .. index, centre, from)
			figure:motion("token " .. index, { kind = "travel", dx = 0, dy = to - from - 6,
				from = 0.05 + 0.9 * (index - 1) / (#labels - 1), to = 0.05 + 0.9 * index / (#labels - 1) })
		end
	end
end

-- Two parties and what passes between them. The token crosses; the parties bob a little, out of step.
function CARDS.pair(figure, labels, between)
	count(figure.fail, "pair", labels, 2, 2)
	if not between then
		figure.fail("a card figure 'pair' needs what passes between its two parties")
	end
	local width, height, depth, y = 60, 44, 14, 80
	local lefts = { 44, CARD_WIDTH - 44 - width - depth }
	for index, label in ipairs(labels) do
		figure:part("party " .. index)
		figure:box(lefts[index], y, width, height, depth)
		figure:motion("party " .. index, { kind = "drift", dx = 0, dy = index == 1 and -1.5 or 1.5 })
		local middle = lefts[index] + width / 2
		local letter = fitted(figure.fail, label, 2 * math.min(middle, CARD_WIDTH - middle) - 14)
		figure:textCentred(middle, y + height + 20, label, letter, { role = "mute" })
	end
	local from, to = lefts[1] + width + depth + 8, lefts[2] - 8
	figure:part("arrows")
	figure:arrow(from, y + height / 2, to, y + height / 2)
	token(figure, "token", from, y + height / 2)
	figure:motion("token", { kind = "travel", dx = to - from - 8, dy = 0, from = 0.1, to = 0.9 })
	local letter = fitted(figure.fail, between, CARD_WIDTH - 24)
	figure:textCentred(CARD_WIDTH / 2, y - depth * 0.6 - 14, between, letter, { role = "lit" })
end

-- Layers, the top one first. The layers move apart a little and come back.
function CARDS.stack(figure, labels)
	count(figure.fail, "stack", labels, 2, 4)
	local width, height, depth = 110, 12, 24
	local pitch = math.min(46, (CARD_HEIGHT - 40) / #labels)
	local left = 24
	local top = (CARD_HEIGHT - (#labels - 1) * pitch - height) / 2 + depth * 0.3
	-- The lowest layer is drawn first, so each layer covers the one under it.
	for index = #labels, 1, -1 do
		local y = top + (index - 1) * pitch
		figure:part("layer " .. index)
		figure:box(left, y, width, height, depth)
		figure:motion("layer " .. index, { kind = "drift", dx = 0, dy = (index - (#labels + 1) / 2) * 1.8 })
		local x = left + width + depth + 14
		local letter = fitted(figure.fail, labels[index], CARD_WIDTH - x - 10)
		figure:text(x, y + height / 2 + letter / 2 - depth * 0.15, labels[index], letter)
	end
end

-- Bands of distance about one point, the nearest first. Each ring breathes, one after the other.
function CARDS.rings(figure, labels)
	count(figure.fail, "rings", labels, 2, 4)
	local x, y, pitch, column = 92, CARD_HEIGHT / 2, 34, 196
	local last = math.max(#labels - 1, 1)
	for index, label in ipairs(labels) do
		local radius = 24 + (index - 1) * 60 / last
		figure:part("ring " .. index)
		figure:circle(x, y, radius, { stroke = index == 1 and "lit" or "ink", width = index == 1 and "wide" or "narrow" })
		figure:motion("ring " .. index, { kind = "breathe", x = x, y = y, percent = 3, peak = 0.25 + 0.5 * (index - 1) / last })
		local line = y - (#labels - 1) * pitch / 2 + (index - 1) * pitch
		local rise = math.max(-radius * 0.85, math.min(radius * 0.85, line - y))
		figure:part("leaders")
		figure:line(x + math.sqrt(radius * radius - rise * rise), y + rise, column - 6, line, { stroke = "mute" })
		local letter = fitted(figure.fail, label, CARD_WIDTH - column - 8)
		figure:text(column, line + letter / 2, label, letter)
	end
	figure:part("centre")
	figure:circle(x, y, 3, { stroke = "lit", fill = "lit" })
end

-- What is not here, drawn dashed in the muted ink, and under it what stands in its place when something does.
function CARDS.absent(figure, labels)
	count(figure.fail, "absent", labels, 1, 2)
	local width, height = 220, 36
	local left = (CARD_WIDTH - width) / 2
	local top = #labels == 2 and 40 or (CARD_HEIGHT - height) / 2
	figure:part("absent")
	figure:dashed(left, top, left + width, top, { stroke = "mute", width = "wide" })
	figure:dashed(left + width, top, left + width, top + height, { stroke = "mute", width = "wide" })
	figure:dashed(left + width, top + height, left, top + height, { stroke = "mute", width = "wide" })
	figure:dashed(left, top + height, left, top, { stroke = "mute", width = "wide" })
	figure:motion("absent", { kind = "fade", low = 55 })
	local letter = fitted(figure.fail, labels[1], width - 20)
	figure:textCentred(CARD_WIDTH / 2, top + height / 2 + letter / 2, labels[1], letter, { role = "mute" })
	if #labels == 2 then
		local under = CARD_HEIGHT - 40 - height
		figure:part("arrows")
		figure:arrow(CARD_WIDTH / 2, top + height + 8, CARD_WIDTH / 2, under - 8, { role = "mute" })
		figure:part("stands")
		figure:rect(left, under, width, height, { stroke = "ink", fill = "sunken", width = "wide" })
		letter = fitted(figure.fail, labels[2], width - 20)
		figure:textCentred(CARD_WIDTH / 2, under + height / 2 + letter / 2, labels[2], letter)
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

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
	return setmetatable({ width = width, height = height, items = {}, labels = {}, leaders = {}, solids = {}, fail = fail }, Figure)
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
			self:path(points, { stroke = options.role or "ink", width = "narrow", step = options.step })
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

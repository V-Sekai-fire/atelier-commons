-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- table_widths.lua
--
-- The column widths of a table in the PDF. A page gives each column a share of the width, by the dashes of a
-- pipe table, and Typst takes the share as it is: a word wider than its column is drawn over the next one.
-- So each column gets at least the width of its longest piece that cannot break, and the columns that have
-- room to spare give it up in proportion. The widths of the letters are read from the font files of the
-- standard, which are the ones Typst sets the page with.

local W = {}

-- The advances of a TrueType font, in ems, by code point.
local function readFont(path)
	local handle = assert(io.open(path, "rb"))
	local data = handle:read("a")
	handle:close()
	local tables = {}
	for index = 0, string.unpack(">I2", data, 5) - 1 do
		local tag, _, offset = string.unpack(">c4I4I4", data, 13 + 16 * index)
		tables[tag] = offset + 1
	end
	local units = string.unpack(">I2", data, tables["head"] + 18)
	local metrics = string.unpack(">I2", data, tables["hhea"] + 34)
	local cmap = tables["cmap"]
	local segments
	for index = 0, string.unpack(">I2", data, cmap + 2) - 1 do
		local platform, encoding, offset = string.unpack(">I2I2I4", data, cmap + 4 + 8 * index)
		if platform == 3 and encoding == 1 and string.unpack(">I2", data, cmap + offset) == 4 then
			segments = cmap + offset
		end
	end
	assert(segments, "no character map of format 4 in " .. path)
	local double = string.unpack(">I2", data, segments + 6)
	local function glyph(code)
		for at = 0, double - 2, 2 do
			if code <= string.unpack(">I2", data, segments + 14 + at) then
				local first = string.unpack(">I2", data, segments + 16 + double + at)
				if code < first then
					return 0
				end
				local delta = string.unpack(">I2", data, segments + 16 + 2 * double + at)
				local place = segments + 16 + 3 * double + at
				local range = string.unpack(">I2", data, place)
				if range == 0 then
					return (code + delta) % 65536
				end
				local found = string.unpack(">I2", data, place + range + 2 * (code - first))
				return found == 0 and 0 or (found + delta) % 65536
			end
		end
		return 0
	end
	local known = {}
	return function(code)
		if not known[code] then
			local index = code < 65536 and glyph(code) or 0
			known[code] = string.unpack(">I2", data, tables["hmtx"] + 4 * math.min(index, metrics - 1)) / units
		end
		return known[code]
	end
end

-- After these a line may break without a space: a zero-width space, a hyphen and the dashes. It may break
-- after a slash too, unless a digit follows.
local BREAKS = { [0x200B] = true, [0x2D] = true, [0x2010] = true, [0x2013] = true, [0x2014] = true }
local SLASH = 0x2F
local SPACES = { [0x20] = true, [0x09] = true, [0x0A] = true }

-- faces: text and code, each { font = path, size = points }; head: the size of the text of the head row;
-- inset: the padding of a cell on one side; width: the width of the text block. All in points.
function W.new(faces, head, inset, width)
	local text, code = readFont(faces.text.font), readFont(faces.code.font)

	-- The width of the longest piece of a cell that cannot break.
	local function longest(blocks, size)
		local most, run, slash = 0, 0, false
		local function add(words, advance, points, heavier)
			for _, character in utf8.codes(words) do
				if slash and not (character >= 0x30 and character <= 0x39) then
					run = 0
				end
				slash = character == SLASH
				if SPACES[character] then
					run = 0
				else
					run = run + advance(character) * points * heavier
					most = math.max(most, run)
					if BREAKS[character] then
						run = 0
					end
				end
			end
		end
		local function inlines(list, heavier)
			for _, inline in ipairs(list) do
				if inline.t == "Str" then
					add(inline.text, text, size, heavier)
				elseif inline.t == "Code" then
					add(inline.text, code, faces.code.size, 1)
				elseif inline.t == "Space" or inline.t == "SoftBreak" or inline.t == "LineBreak" then
					run = 0
				elseif inline.t == "Strong" then
					inlines(inline.content, 1.08)
				elseif inline.t == "Quoted" then
					add("\u{201C}", text, size, heavier)
					inlines(inline.content, heavier)
					add("\u{201D}", text, size, heavier)
				elseif inline.t == "Math" then
					add(inline.text, text, size, heavier)
				elseif inline.t ~= "Note" and inline.content then
					inlines(inline.content, heavier)
				end
			end
		end
		pandoc.Blocks(blocks):walk({
			traverse = "topdown",
			Plain = function(block)
				run = 0
				inlines(block.content, 1)
			end,
			Para = function(block)
				run = 0
				inlines(block.content, 1)
			end,
		})
		return most
	end

	return function(tab)
		local shares, total = {}, 0
		for index, column in ipairs(tab.colspecs) do
			if type(column[2]) ~= "number" or column[2] <= 0 then
				-- Without a share Typst fits the column to its cells.
				return nil
			end
			shares[index] = column[2]
			total = total + column[2]
		end
		local needs = {}
		local function measure(rows, size)
			for _, row in ipairs(rows) do
				local at = 1
				for _, cell in ipairs(row.cells) do
					if cell.row_span ~= 1 then
						return false
					end
					if cell.col_span == 1 then
						-- One point over, for the rounding of a percentage.
						needs[at] = math.max(needs[at] or 0, longest(cell.contents, size) + 2 * inset + 1)
					end
					at = at + cell.col_span
				end
			end
			return true
		end
		local whole = measure(tab.head.rows, head)
		for _, body in ipairs(tab.bodies) do
			whole = whole and measure(body.head, faces.text.size) and measure(body.body, faces.text.size)
		end
		whole = whole and measure(tab.foot.rows, faces.text.size)
		if not whole then
			return nil
		end
		local room, least = width * math.min(total, 1), 0
		for index = 1, #shares do
			needs[index] = needs[index] or 0
			least = least + needs[index]
		end
		if least > room then
			room = width
		end
		if least > room then
			io.stderr:write(string.format("WARNING table: the longest words of its %d columns need %.0f pt of %.0f\n", #shares, least, room))
			return nil
		end
		-- A column that its share leaves too narrow is set to its need; the others share what is left.
		local fixed, left, rest = {}, room, total
		repeat
			local changed = false
			for index, share in ipairs(shares) do
				if not fixed[index] and share / rest * left < needs[index] then
					fixed[index] = true
					left, rest = left - needs[index], rest - share
					changed = true
					break
				end
			end
		until not changed
		if next(fixed) == nil then
			return nil
		end
		for index, share in ipairs(shares) do
			local points = fixed[index] and needs[index] or share / rest * left
			tab.colspecs[index] = { tab.colspecs[index][1], points / width }
		end
		return tab
	end
end

return W

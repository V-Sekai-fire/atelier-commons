-- SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
-- SPDX-License-Identifier: Apache-2.0
--
-- source_lib.lua
--
-- Reads values, constants and line ranges out of the files of this repository, so a page of the design
-- shows what the owning file holds and cannot drift from it. Every lookup that finds nothing raises an
-- error that names the page and the item, which fails the render.
--
-- Loaded with dofile by source.lua (the shortcodes) and source_check.lua (the filter).

local M = {}

M.meta = nil -- the document metadata; the caller sets it before any lookup

local function pageName()
	if quarto and quarto.doc and quarto.doc.input_file then
		return pandoc.path.filename(quarto.doc.input_file)
	end
	return "?"
end

function M.fail(message)
	-- Quarto logs an error raised inside a filter and goes on, so the render is stopped here.
	io.stderr:write("\nERROR source: " .. pageName() .. ": " .. message .. "\n")
	io.stderr:flush()
	os.exit(1)
end

-- A setting of _quarto.yml. source-project is the path of the Quarto project from the repository root.
local function setting(name)
	local value = M.meta and M.meta[name]
	if value == nil then
		M.fail("_quarto.yml has no " .. name)
	end
	return pandoc.utils.stringify(value)
end

local function projectPath()
	return setting("source-project") .. "/"
end

local function upToRoot()
	local _, depth = setting("source-project"):gsub("[^/]+", "")
	return string.rep("../", depth)
end

local function projectDirectory()
	if quarto and quarto.project and quarto.project.directory then
		return quarto.project.directory
	end
	return pandoc.path.directory(quarto.doc.input_file)
end

-- ---- files --------------------------------------------------------------------------------------------

local fileCache = {}

-- Comments become spaces, so a position in the stripped text is the same position in the file.
local function stripComments(text)
	text = text:gsub("/%*.-%*/", function(comment)
		return (comment:gsub("[^\n]", " "))
	end)
	text = text:gsub("//[^\n]*", function(comment)
		return string.rep(" ", #comment)
	end)
	return text
end

function M.file(repositoryPath)
	local cached = fileCache[repositoryPath]
	if cached then
		return cached
	end
	local handle = io.open(projectDirectory() .. "/" .. upToRoot() .. repositoryPath, "rb")
	if not handle then
		M.fail("no file " .. repositoryPath)
	end
	local text = handle:read("a"):gsub("\r\n", "\n")
	handle:close()
	local lines = {}
	for line in (text .. "\n"):gmatch("([^\n]*)\n") do
		lines[#lines + 1] = line
	end
	if text:sub(-1) == "\n" then
		lines[#lines] = nil
	end
	cached = { path = repositoryPath, text = text, lines = lines, stripped = stripComments(text) }
	fileCache[repositoryPath] = cached
	return cached
end

local function lineOf(text, position)
	local _, newlines = text:sub(1, position - 1):gsub("\n", "")
	return newlines + 1
end

-- sources.json of the project names every file a page may read, by the alias a page writes. The flake
-- builds the documents from exactly that list, so a file that is not on it cannot be read.
local sourceList = nil

function M.sources()
	if sourceList then
		return sourceList
	end
	local handle = io.open(projectDirectory() .. "/sources.json", "rb")
	if not handle then
		M.fail("the project has no sources.json")
	end
	sourceList = quarto.json.decode(handle:read("a"))
	handle:close()
	return sourceList
end

function M.path(alias)
	local repositoryPath = M.sources()[alias]
	if type(repositoryPath) ~= "string" then
		M.fail("no source '" .. alias .. "' in sources.json; a page reads only the files that sources.json lists")
	end
	return repositoryPath
end

-- The link from the page being rendered to a file of the repository.
function M.target(repositoryPath)
	local relative = pandoc.path.make_relative(quarto.doc.input_file, projectDirectory())
	local _, depth = relative:gsub("[/\\]", "")
	local up = string.rep("../", depth)
	local own = projectPath()
	if repositoryPath:sub(1, #own) == own then
		return up .. repositoryPath:sub(#own + 1)
	end
	return up .. upToRoot() .. repositoryPath
end

-- ---- expressions --------------------------------------------------------------------------------------

local TYPE_WORDS = {
	int = true, unsigned = true, long = true, short = true, char = true, double = true, float = true,
	size_t = true, signed = true,
}

local function isTypeWord(word)
	return TYPE_WORDS[word] or word:match("^u?int%d+_t$") ~= nil
end

-- allowReferences: a name may be written alias:SYMBOL or alias:json.path, as the pages write it.
local function tokenize(expression, allowReferences)
	local tokens = {}
	local index = 1
	while index <= #expression do
		local character = expression:sub(index, index)
		if character:match("%s") then
			index = index + 1
		elseif expression:match("^0[xX]%x+", index) then
			local digits = expression:match("^0[xX](%x+)", index)
			tokens[#tokens + 1] = { kind = "number", value = tonumber(digits, 16) }
			index = index + 2 + #digits
			index = index + #expression:match("^[uUlL]*", index)
		elseif expression:match("^%d", index) or expression:match("^%.%d", index) then
			local mantissa = expression:match("^%d*%.?%d*", index)
			index = index + #mantissa
			local exponent = expression:match("^[eE][%+%-]?%d+", index) or ""
			index = index + #exponent
			tokens[#tokens + 1] = { kind = "number", value = tonumber(mantissa .. exponent) }
			index = index + #expression:match("^[uUlLfF]*", index)
		elseif allowReferences and expression:match("^[%a_][%w_]*:[%w_%.%-]+", index) then
			-- A name may hold a hyphen, so a minus sign in an expression needs a space before it.
			local reference = expression:match("^[%a_][%w_]*:[%w_%.%-]+", index)
			tokens[#tokens + 1] = { kind = "name", value = reference }
			index = index + #reference
		elseif expression:match("^[%a_][%w_]*", index) then
			local name = expression:match("^[%a_][%w_]*", index)
			tokens[#tokens + 1] = { kind = "name", value = name }
			index = index + #name
		elseif expression:match("^<<", index) or expression:match("^>>", index) then
			tokens[#tokens + 1] = { kind = "operator", value = expression:sub(index, index + 1) }
			index = index + 2
		elseif character:match("[%+%-%*/%%|&%^~%(%)]") then
			tokens[#tokens + 1] = { kind = "operator", value = character }
			index = index + 1
		else
			M.fail("cannot read '" .. character .. "' in the expression: " .. expression)
		end
	end
	return tokens
end

local LEVELS = { { "|" }, { "^" }, { "&" }, { "<<", ">>" }, { "+", "-" }, { "*", "/", "%" } }

local function bothIntegers(left, right)
	return math.type(left) == "integer" and math.type(right) == "integer"
end

local function apply(operator, left, right, expression)
	if operator == "+" then
		return left + right
	elseif operator == "-" then
		return left - right
	elseif operator == "*" then
		return left * right
	elseif operator == "/" then
		if bothIntegers(left, right) then
			return left // right -- C integer division; the operands in these files are not negative
		end
		return left / right
	end
	if not bothIntegers(left, right) then
		M.fail("'" .. operator .. "' needs integers in the expression: " .. expression)
	end
	if operator == "%" then
		return left % right
	elseif operator == "|" then
		return left | right
	elseif operator == "&" then
		return left & right
	elseif operator == "^" then
		return left ~ right
	elseif operator == "<<" then
		return left << right
	end
	return left >> right
end

-- Evaluates a C constant expression. resolve(name) gives the value of a name.
local function evaluate(expression, allowReferences, resolve)
	local tokens = tokenize(expression, allowReferences)
	local position = 1

	local function peek(offset)
		return tokens[position + (offset or 0)]
	end
	local function isOperator(token, value)
		return token ~= nil and token.kind == "operator" and token.value == value
	end

	local parseLevel

	local function parseUnary()
		local token = peek()
		if token == nil then
			M.fail("the expression ends early: " .. expression)
		end
		if isOperator(token, "-") then
			position = position + 1
			return -parseUnary()
		elseif isOperator(token, "+") then
			position = position + 1
			return parseUnary()
		elseif isOperator(token, "~") then
			position = position + 1
			return ~parseUnary()
		elseif isOperator(token, "(") then
			-- A cast: one or more type words in brackets, then the operand.
			local ahead = 1
			local toFloat = false
			while peek(ahead) and peek(ahead).kind == "name" and isTypeWord(peek(ahead).value) do
				toFloat = toFloat or peek(ahead).value == "double" or peek(ahead).value == "float"
				ahead = ahead + 1
			end
			if ahead > 1 and isOperator(peek(ahead), ")") then
				position = position + ahead + 1
				local operand = parseUnary()
				return toFloat and (operand + 0.0) or operand
			end
			position = position + 1
			local inner = parseLevel(1)
			if not isOperator(peek(), ")") then
				M.fail("a bracket is not closed in the expression: " .. expression)
			end
			position = position + 1
			return inner
		elseif token.kind == "number" then
			position = position + 1
			return token.value
		elseif token.kind == "name" then
			position = position + 1
			if isTypeWord(token.value) and isOperator(peek(), "(") then
				return parseUnary() -- a cast written as a call: uint64_t(256)
			end
			return resolve(token.value)
		end
		M.fail("cannot read '" .. token.value .. "' in the expression: " .. expression)
	end

	parseLevel = function(level)
		if level > #LEVELS then
			return parseUnary()
		end
		local left = parseLevel(level + 1)
		while true do
			local token = peek()
			local matched = false
			if token ~= nil and token.kind == "operator" then
				for _, operator in ipairs(LEVELS[level]) do
					if token.value == operator then
						matched = true
					end
				end
			end
			if not matched then
				return left
			end
			position = position + 1
			left = apply(token.value, left, parseLevel(level + 1), expression)
		end
	end

	local value = parseLevel(1)
	if position <= #tokens then
		M.fail("cannot read past '" .. tokens[position].value .. "' in the expression: " .. expression)
	end
	return value
end

-- ---- C and C++ constants ------------------------------------------------------------------------------

local function escapePattern(text)
	return (text:gsub("%p", "%%%0"))
end

local resolving = {}

-- A .cpp may use a constant of the header of the same name.
local function siblingHeader(repositoryPath)
	local header = repositoryPath:match("^(.*)%.cpp$")
	return header and (header .. ".h") or nil
end

local function resolverFor(repositoryPath)
	return function(name)
		local found = M.findConstant(repositoryPath, name)
		if found == nil and siblingHeader(repositoryPath) then
			found = M.findConstant(siblingHeader(repositoryPath), name)
		end
		if found == nil then
			M.fail("no constant " .. name .. " in " .. repositoryPath .. " or its header")
		end
		return found.value
	end
end

-- Every enum of a file: its name, its lines, and its members with their values and lines.
function M.enums(repositoryPath)
	local file = M.file(repositoryPath)
	if file.enums then
		return file.enums
	end
	file.enums = {}
	for start, head, bodyStart, body, bodyEnd in file.stripped:gmatch("()enum([^{;]*){()([^}]*)()}") do
		local enum = {
			name = head:match("([%a_][%w_]*)%s*:") or head:match("([%a_][%w_]*)%s*$") or "",
			firstLine = lineOf(file.stripped, start),
			lastLine = lineOf(file.stripped, bodyEnd),
			members = {},
		}
		if enum.name == "class" or enum.name == "struct" then
			enum.name = ""
		end
		file.enums[#file.enums + 1] = enum
		local previous = -1
		for memberStart, member in (body .. ","):gmatch("()([^,]*),") do
			local name, expression = member:match("^%s*([%a_][%w_]*)%s*=?%s*(.-)%s*$")
			if name then
				local value
				if expression ~= "" then
					value = evaluate(expression, false, function(other)
						for _, earlier in ipairs(enum.members) do
							if earlier.name == other then
								return earlier.value
							end
						end
						return resolverFor(repositoryPath)(other)
					end)
				else
					value = previous + 1
				end
				previous = value
				local nameOffset = member:find(name, 1, true)
				enum.members[#enum.members + 1] = {
					name = name,
					value = value,
					line = lineOf(file.stripped, bodyStart + memberStart - 1 + nameOffset - 1),
				}
			end
		end
	end
	return file.enums
end

-- A #define, a const or constexpr variable, or an enum member. nil when the file has none of that name.
function M.findConstant(repositoryPath, name)
	local file = M.file(repositoryPath)
	file.constants = file.constants or {}
	if file.constants[name] then
		return file.constants[name]
	end
	local key = repositoryPath .. ":" .. name
	if resolving[key] then
		M.fail(name .. " in " .. repositoryPath .. " is defined by itself")
	end
	resolving[key] = true
	local escaped = escapePattern(name)
	local found = nil

	local definePosition, defineExpression = file.stripped:match("()#[ \t]*define[ \t]+" .. escaped .. "[ \t]+([^\n]+)")
	if definePosition then
		found = { expression = defineExpression, line = lineOf(file.stripped, definePosition) }
	end
	if not found then
		for statementStart, statement in file.stripped:gmatch("()([^;{}]+);") do
			if statement:match("%f[%w_]const") then
				local nameOffset, expression = statement:match("%f[%w_]()" .. escaped .. "%s*=%s*(.+)$")
				if nameOffset then
					found = { expression = expression, line = lineOf(file.stripped, statementStart + nameOffset - 1) }
					break
				end
			end
		end
	end
	if found then
		found.value = evaluate(found.expression, false, resolverFor(repositoryPath))
	else
		for _, enum in ipairs(M.enums(repositoryPath)) do
			for _, member in ipairs(enum.members) do
				if member.name == name then
					found = { value = member.value, line = member.line }
				end
			end
		end
	end
	resolving[key] = nil
	if found then
		found.path = repositoryPath
		found.symbol = name
		file.constants[name] = found
	end
	return found
end

-- ---- JSON ---------------------------------------------------------------------------------------------

-- The value at a dotted path of a JSON file, and the line of its key. The line finder reads a file with
-- one key to a line, which is how core.json is written.
function M.findJson(repositoryPath, dottedPath)
	local file = M.file(repositoryPath)
	file.json = file.json or quarto.json.decode(file.text)
	local keys = {}
	if type(file.json) == "table" and file.json[dottedPath] ~= nil then
		keys[1] = dottedPath -- a flat file, whose keys hold dots themselves
	else
		for key in dottedPath:gmatch("[^%.]+") do
			keys[#keys + 1] = key
		end
	end
	local value = file.json
	for _, key in ipairs(keys) do
		if type(value) ~= "table" or value[key] == nil then
			M.fail("no JSON path " .. dottedPath .. " in " .. repositoryPath)
		end
		value = value[key]
	end
	if type(value) == "table" then
		M.fail("the JSON path " .. dottedPath .. " in " .. repositoryPath .. " is not one value")
	end
	local stack = {}
	for number, line in ipairs(file.lines) do
		local key = line:match('^%s*"([^"]+)"%s*:')
		if key then
			local same = #stack + 1 == #keys and key == keys[#keys]
			for depth = 1, #stack do
				same = same and stack[depth] == keys[depth]
			end
			if same then
				return { value = value, line = number, path = repositoryPath, symbol = dottedPath }
			end
			if line:match(":%s*{%s*$") then
				stack[#stack + 1] = key
			end
		elseif line:match("^%s*}") and #stack > 0 then
			stack[#stack] = nil
		end
	end
	M.fail("cannot find the line of the JSON path " .. dottedPath .. " in " .. repositoryPath)
end

-- ---- references ---------------------------------------------------------------------------------------

-- "alias:SYMBOL" or "alias:json.path": the value, with its path, symbol and line.
function M.reference(text)
	local alias, symbol = text:match("^([%a_][%w_]*):([%w_%.%-]+)$")
	if not alias then
		M.fail("'" .. text .. "' is not alias:SYMBOL")
	end
	local repositoryPath = M.path(alias)
	if repositoryPath:match("%.json$") then
		return M.findJson(repositoryPath, symbol)
	end
	local found = M.findConstant(repositoryPath, symbol)
	if not found then
		M.fail("no constant " .. symbol .. " in " .. repositoryPath)
	end
	return found
end

-- An expression over references. Gives the value and the references it read, in order, without repeats.
function M.compute(expression)
	local inputs = {}
	local seen = {}
	local value = evaluate(expression, true, function(name)
		if not name:find(":", 1, true) then
			M.fail("'" .. name .. "' has no source; write alias:SYMBOL in the expression: " .. expression)
		end
		local found = M.reference(name)
		if type(found.value) == "string" and found.value:match("^%-?[%d%.]+px$") then
			-- A length of the design system, in CSS pixels.
			found = { value = tonumber((found.value:gsub("px$", ""))), line = found.line, path = found.path, symbol = found.symbol }
		end
		if type(found.value) ~= "number" then
			M.fail(name .. " is not a number in the expression: " .. expression)
		end
		if not seen[name] then
			seen[name] = true
			inputs[#inputs + 1] = found
		end
		return found.value
	end)
	return value, inputs
end

function M.sameValue(left, right)
	if bothIntegers(left, right) then
		return left == right
	end
	local scale = math.max(math.abs(left), math.abs(right), 1e-300)
	return math.abs(left - right) / scale < 1e-12
end

-- Checks a computed value against the value the code holds. A difference fails the render.
function M.expect(value, expression, expected)
	local expectedValue, expectedInputs = M.compute(expected)
	if not M.sameValue(value, expectedValue) then
		M.fail(
			"disagreement: " .. expression .. " is " .. M.format(value) .. " but " .. expected .. " is " ..
				M.format(expectedValue)
		)
	end
	return expectedInputs
end

function M.format(value, style, digits)
	if type(value) ~= "number" then
		return tostring(value)
	end
	if style and style:match("^hex%d+$") then
		return string.format("0x%0" .. style:match("%d+") .. "X", value)
	end
	if digits then
		return string.format("%." .. digits .. "f", value)
	end
	if math.type(value) == "float" and value == math.floor(value) and math.abs(value) < 2 ^ 53 then
		return string.format("%d", math.tointeger(value))
	end
	if math.type(value) == "integer" then
		return string.format("%d", value)
	end
	return string.format("%.14g", value)
end

-- ---- line ranges --------------------------------------------------------------------------------------

-- The lines from the one line that holds `from` to the next line that holds `to`. Without `to`, the range
-- ends where the first brace at or after the `from` line closes. The anchors are text the file already
-- has; an anchor that is missing, or `from` found more than once, is an error.
function M.range(repositoryPath, from, to, untilLine)
	local file = M.file(repositoryPath)
	local first = nil
	for number, line in ipairs(file.lines) do
		if line:find(from, 1, true) then
			if first then
				M.fail("the anchor '" .. from .. "' is on lines " .. first .. " and " .. number .. " of " .. repositoryPath)
			end
			first = number
		end
	end
	if not first then
		M.fail("no anchor '" .. from .. "' in " .. repositoryPath)
	end
	if untilLine then
		-- For a language without braces: the next line that is exactly this text, such as "end", with
		-- the indentation of the first line, so the end of an inner block is passed over.
		local indent = file.lines[first]:match("^%s*")
		for number = first + 1, #file.lines do
			if file.lines[number]:gsub("%s+$", "") == indent .. untilLine then
				return first, number
			end
		end
		M.fail("no line '" .. untilLine .. "' after line " .. first .. " of " .. repositoryPath)
	end
	if to then
		for number = first, #file.lines do
			if file.lines[number]:find(to, 1, true) then
				return first, number
			end
		end
		M.fail("no anchor '" .. to .. "' after line " .. first .. " of " .. repositoryPath)
	end
	local depth = 0
	local opened = false
	for number = first, #file.lines do
		for brace in file.lines[number]:gmatch("[{}]") do
			if brace == "{" then
				depth = depth + 1
				opened = true
			else
				depth = depth - 1
			end
		end
		if opened and depth <= 0 then
			return first, number
		end
	end
	M.fail("the brace after the anchor '" .. from .. "' in " .. repositoryPath .. " does not close")
end

-- The text of a line range, with the indentation its lines share removed.
function M.text(repositoryPath, first, last)
	local file = M.file(repositoryPath)
	if first < 1 or last > #file.lines or first > last then
		M.fail("no lines " .. first .. " to " .. last .. " in " .. repositoryPath)
	end
	local shared = nil
	for number = first, last do
		local line = file.lines[number]
		if line:match("%S") then
			local indent = line:match("^[ \t]*")
			if shared == nil or #indent < #shared then
				shared = indent
			end
		end
	end
	local out = {}
	for number = first, last do
		out[#out + 1] = file.lines[number]:sub(#(shared or "") + 1)
	end
	return table.concat(out, "\n")
end

-- ---- attribution ------------------------------------------------------------------------------------

local function readable(repositoryPath)
	local handle = io.open(projectDirectory() .. "/" .. upToRoot() .. repositoryPath, "rb")
	if handle then
		handle:close()
		return true
	end
	return false
end

-- A line of a header without its comment marks, otherwise as written.
local function bare(line)
	return (line:gsub("^%s*[/#%*%-;]+%s?", ""):gsub("%s*%*/%s*$", ""):gsub("%s+$", ""))
end

local GOVERNING = { "LICENSE", "LICENSE.txt", "LICENSE.md", "COPYING", "NOTICE", "CITATION.cff" }

local attributionCache = {}

-- The attribution a file carries, as the file or the tree states it. Nothing is typed here: the notice
-- is the file's own copyright lines, and the licence is the file's own statement or the nearest licence
-- file above it. A file with neither is an error.
function M.attribution(repositoryPath)
	if attributionCache[repositoryPath] then
		return attributionCache[repositoryPath]
	end
	local file = M.file(repositoryPath)
	local found = { path = repositoryPath, notice = {}, licence = nil, licenceFile = nil }
	for number = 1, math.min(#file.lines, 60) do
		local line = file.lines[number]
		if line:match("[Cc]opyright") and not line:match("%[yyyy%]") and not line:match("SPDX%-License") then
			found.notice[#found.notice + 1] = bare(line)
		end
		local identifier = line:match("SPDX%-License%-Identifier:%s*(%S.-)%s*%*?/?%s*$")
		if identifier then
			found.licence = identifier
			found.licenceFile = repositoryPath
		elseif not found.licence and line:match("Licensed under") then
			found.licence = bare(line)
			found.licenceFile = repositoryPath
		end
	end
	if not found.licence and readable(repositoryPath .. ".license") then
		local sidecar = M.file(repositoryPath .. ".license")
		for _, line in ipairs(sidecar.lines) do
			if line:match("[Cc]opyright") then
				found.notice[#found.notice + 1] = bare(line)
			end
			local identifier = line:match("SPDX%-License%-Identifier:%s*(%S.-)%s*$")
			if identifier then
				found.licence = identifier
				found.licenceFile = repositoryPath .. ".license"
			end
		end
	end
	local directory = repositoryPath:match("^(.*)/[^/]*$")
	while not found.licence do
		local prefix = directory and (directory .. "/") or ""
		for _, name in ipairs(GOVERNING) do
			if not found.licence and readable(prefix .. name) then
				local governing = M.file(prefix .. name)
				found.licenceFile = prefix .. name
				for _, line in ipairs(governing.lines) do
					local stated = line:match("^license:%s*(%S.-)%s*$")
					if stated then
						found.licence = stated
					end
				end
				for _, line in ipairs(governing.lines) do
					if not found.licence and line:match("%S") then
						found.licence = bare(line)
					end
					if name ~= "CITATION.cff" and line:match("^%s*Copyright") and not line:match("%[yyyy%]") and #found.notice < 8 then
						found.notice[#found.notice + 1] = bare(line)
					end
				end
			end
		end
		if not directory then
			break
		end
		directory = directory:match("^(.*)/[^/]*$")
	end
	if not found.licence then
		M.fail("no attribution for " .. repositoryPath .. ": no copyright line, no licence in the file, no licence file above it")
	end
	attributionCache[repositoryPath] = found
	return found
end

-- The attribution in one line, for a caption.
function M.attributionText(repositoryPath)
	local found = M.attribution(repositoryPath)
	local notice = #found.notice > 0 and table.concat(found.notice, "; ") or "no copyright line in the file"
	local licence = found.licence
	if found.licenceFile ~= repositoryPath then
		licence = licence .. " (" .. found.licenceFile .. ")"
	end
	return notice .. ". " .. licence
end

-- ---- what the page shows ------------------------------------------------------------------------------

function M.where(found)
	return found.path .. ", " .. found.symbol .. ", line " .. found.line
end

function M.lines(first, last)
	if first == last then
		return "line " .. first
	end
	return "lines " .. first .. " to " .. last
end

-- A value as the page shows it. Its title says where it is: the path from the repository root, the
-- symbol and the line. It is not a link, because a published site does not carry the files it quotes.
function M.valueLink(text, inputs, note)
	local places = {}
	for _, found in ipairs(inputs) do
		places[#places + 1] = M.where(found)
	end
	local title = table.concat(places, "; ") .. (note or "")
	-- The attributes are given in order: a Lua table would give them in a different order from one build
	-- to the next, and two builds of one commit must be the same bytes.
	return pandoc.Span({ pandoc.Str(text) }, pandoc.Attr("", { "source-value" }, { { "title", title }, { "tabindex", "0" } }))
end

-- The place itself as text, for captions and source lines.
function M.placeLink(repositoryPath, place)
	local text = repositoryPath .. ", " .. place
	return pandoc.Span({ pandoc.Str(text) }, pandoc.Attr("", { "source-place" }))
end

function M.caption(inlines)
	return pandoc.Div({ pandoc.Para(inlines) }, pandoc.Attr("", { "source-caption" }))
end

return M

-- Lua 5.4 implementations of the Lua 5.1 host functions used by PoB.
unpack = table.unpack
loadstring = load
math.pow = function(base, exponent) return base ^ exponent end
math.atan2 = math.atan

-- Item range formatting feeds back into the mod parser. LuaJIT renders
-- integral floats without the trailing ".0" used by Lua 5.4.
local tostring54 = tostring
function tostring(value)
	local text = tostring54(value)
	if type(value) == "number" then return (text:gsub("%.0$", "")) end
	return text
end

local running54 = coroutine.running
function coroutine.running()
	local thread, isMain = running54()
	if not isMain then return thread end
end

local function uint32(value)
	return (math.floor(value + 0.5) % 0x100000000) & 0xFFFFFFFF
end

local function signed(value)
	return (value & 0x7FFFFFFF) - (value & 0x80000000)
end

local function fold(operation, first, ...)
	local value = uint32(first)
	for index = 1, select("#", ...) do
		value = operation(value, uint32(select(index, ...)))
	end
	return signed(value)
end

bit = {
	tobit = function(value) return signed(uint32(value)) end,
	band = function(...) return fold(function(a, b) return a & b end, ...) end,
	bor = function(...) return fold(function(a, b) return a | b end, ...) end,
	bxor = function(...) return fold(function(a, b) return a ~ b end, ...) end,
	bnot = function(value) return signed(~uint32(value)) end,
	lshift = function(value, count) return signed(uint32(value) << (uint32(count) & 31)) end,
	rshift = function(value, count) return signed(uint32(value) >> (uint32(count) & 31)) end,
	rol = function(value, count)
		value, count = uint32(value), uint32(count) & 31
		return signed((value << count) | (value >> (32 - count)))
	end,
}
package.preload.bit = function() return bit end

-- Headless formatting uses ASCII patterns on text that may contain UTF-8.
package.preload["lua-utf8"] = function()
	return {
		find = string.find,
		match = string.match,
		gsub = string.gsub,
		sub = function(value, start, finish)
			local after = finish and utf8.offset(value, finish + 1) or #value + 1
			return value:sub(utf8.offset(value, start) or #value + 1, (after or #value + 1) - 1)
		end,
		reverse = function(value)
			local chars = {}
			for _, codepoint in utf8.codes(value) do
				chars[#chars + 1] = utf8.char(codepoint)
			end
			for i = 1, #chars // 2 do
				chars[i], chars[#chars - i + 1] = chars[#chars - i + 1], chars[i]
			end
			return table.concat(chars)
		end,
		next = function(value, position, step) return utf8.offset(value, step > 0 and 2 or -1, position) end,
	}
end

arg = {}
jit = { opt = { start = function() end }, off = function() end }
package.preload.jit = function() return jit end

-- LuaJIT accepts non-integral numbers in integer format specifiers.
local format54 = string.format
function string.format(template, ...)
	local values = table.pack(...)
	local index = 0
	for specifier in template:gmatch("%%[-+ #0]*%d*%.?%d*([%%cdiouxXaAeEfgGqs])") do
		if specifier ~= "%" then
			index = index + 1
			local value = values[index]
			if type(value) == "number" and specifier:match("[cdiouxX]") then
				local truncated = value < 0 and math.ceil(value) or math.floor(value)
				values[index] = math.tointeger(truncated) or math.mininteger
			end
		end
	end
	return format54(template, table.unpack(values, 1, values.n))
end

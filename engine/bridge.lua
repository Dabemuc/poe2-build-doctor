package.path = "./?.lua;./?/init.lua;./runtime/?.lua;./runtime/?/init.lua;" .. package.path
dofile("compat.lua")
dofile("HeadlessWrapper.lua")

assert(not __mainObject__.promptMsg, __mainObject__.promptMsg)
assert(build, "PoB failed to initialise")

-- Keep binary strings on the Lua side of Wasmoon's UTF-8 string boundary.
if doctorCompress then
	local base64 = require("base64")
	function Inflate(data)
		local result = doctorCompress(base64.encode(data), "inflate")
		return result and base64.decode(result) or nil
	end
	function Deflate(data, gzip)
		local result = doctorCompress(base64.encode(data), gzip and "gzip" or "deflate")
		return result and base64.decode(result) or nil
	end
end

function doctorLoadXml(xml, name)
	assert(xml:find("<PathOfBuilding", 1, true), "Invalid PoB build XML")
	loadBuildFromXML(xml, name)
	assert(build.calcsTab.mainOutput, "PoB could not calculate this build")
end

function doctorDps()
	runCallback("OnFrame")
	local output = assert(build.calcsTab.mainOutput, "PoB has no calculation output")
	return output.TotalDPS or 0
end

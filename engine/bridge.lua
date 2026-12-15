package.path = "./?.lua;./?/init.lua;./runtime/?.lua;./runtime/?/init.lua;" .. package.path
dofile("compat.lua")
-- Keep PoB's normal catalogue coroutine time-sliced in a headless host.
local originalDofile = dofile
function dofile(path)
	if path == "_SimpleGraphic.def.lua" then
		originalDofile(path)
		GetTime = doctorNow
		return
	end
	return originalDofile(path)
end
originalDofile("HeadlessWrapper.lua")
dofile = originalDofile

assert(not __mainObject__.promptMsg, __mainObject__.promptMsg)
assert(build, "PoB failed to initialise")

-- Keep binary strings on the Lua side of Wasmoon's UTF-8 string boundary.
if doctorCompress then
	local base64 = require("base64")
	function Inflate(data)
		local result = doctorCompress(base64.encode(data), "inflate")
		return result and result ~= "" and base64.decode(result) or nil
	end
	function Deflate(data, gzip)
		local result = doctorCompress(base64.encode(data), gzip and "gzip" or "deflate")
		return result and result ~= "" and base64.decode(result) or nil
	end
end

function doctorAdvanceCatalogue()
	local loadItems = main.onFrameFuncs.LoadItems
	if loadItems then loadItems() end
	return main.onFrameFuncs.LoadItems ~= nil
end

function doctorLoadXml(xml, name)
	local doc = require("xml").ParseXML(xml)
	assert(doc and doc[1] and doc[1].elem == "PathOfBuilding2", "Invalid PoB2 build XML")
	__mainObject__.promptMsg = nil
	wipeGlobalCache()
	loadBuildFromXML(xml, name)
	assert(not __mainObject__.promptMsg and build.calcsTab.mainOutput, "PoB could not calculate this build")
end

function doctorDps()
	runCallback("OnFrame")
	local output = assert(build.calcsTab.mainOutput, "PoB has no calculation output")
	return output.TotalDPS or 0
end

dofile("analysis.lua")

dofile("planner-import.lua")

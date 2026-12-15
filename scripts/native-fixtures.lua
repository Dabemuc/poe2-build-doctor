-- Run from the upstream src directory with its Lua modules on LUA_PATH.
local mode = assert(os.getenv("FIXTURE_MODE"))
local name = assert(os.getenv("FIXTURE_NAME"))
local xmlPath = assert(os.getenv("FIXTURE_XML"))
-- SimpleGraphic's launcher header is not a native LuaJIT shebang.
local nativeDofile = dofile
function dofile(path)
	if path ~= "HeadlessWrapper.lua" and path ~= "Launch.lua" then
		return nativeDofile(path)
	end
	local file = assert(io.open(path, "r"))
	local source = file:read("*a")
	file:close()
	return assert(loadstring(source:gsub("^#@[^\n]*", ""), "@" .. path))()
end
dofile("HeadlessWrapper.lua")
assert(build, __mainObject__.promptMsg)

if mode == "generate" then
	newBuild()
	build.characterLevel = 75
	build.characterLevelAutoMode = false
	build.configTab:UpdateLevel()
	if name == "Rolling Slam" or name == "Shockwave Totem" then
		build.itemsTab:CreateDisplayItemFromRaw("New Item\nCultist Greathammer")
		build.itemsTab:AddDisplayItem()
	elseif name == "Bonestorm" then
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: Unique\nLifesprig\nAttuned Wand\n+3 to Level of all Spell Skills\n10% increased Cast Speed")
		build.itemsTab:AddDisplayItem()
	elseif name == "Arc" then
		build.itemsTab:CreateDisplayItemFromRaw("Rarity: Rare\nNon-critical fixture\nRuby Ring\nNever deal Critical Hits")
		build.itemsTab:AddDisplayItem()
	end
	build.skillsTab:PasteSocketGroup(name .. " 12/0  1")
	if name == "Fireball" then
		build.skillsTab:PasteSocketGroup("Frostbolt 12/0  1")
	end
	build.mainSocketGroup = 1
	if name == "Shockwave Totem" then
		build.skillsTab.socketGroupList[1].mainActiveSkill = 2
	end
	runCallback("OnFrame")
	local file = assert(io.open(xmlPath, "w"))
	file:write(build:SaveDB("code"))
	file:close()
else
	local file = assert(io.open(xmlPath, "r"))
	loadBuildFromXML(file:read("*a"), name)
	file:close()
end

assert(not __mainObject__.promptMsg, __mainObject__.promptMsg)
local output = build.calcsTab.mainOutput
local dps = output.TotalDPS or 0
assert(dps > 0, "Fixture has no hit DPS: " .. name)
print(string.format("FIXTURE_DPS %.17g", dps))

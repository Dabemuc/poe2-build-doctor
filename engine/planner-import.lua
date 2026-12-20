local json = require("dkjson")
local xml = require("xml")

local function element(name, attributes)
	return { elem = name, attrib = attributes }
end

local function entry(value)
	if type(value) == "string" then return { id = value } end
	if type(value) == "table" then return value end
	return {}
end

local function array(value, label)
	if value == nil then return {} end
	assert(type(value) == "table" and getmetatable(value).__jsontype == "array", label .. " must be a list.")
	return value
end

local function interval(value)
	if type(value) == "number" then return value, value end
	if type(value) == "table" then
		return tonumber(value[1]) or 1, tonumber(value[2]) or 100
	end
	return 1, 100
end

local function applies(value, level)
	local minimum, maximum = interval(value)
	return minimum <= level and level <= maximum
end

local function findClass(tree, ascendancy, nodes, warnings)
	for _, class in pairsSortByKey(tree.classes) do
		for _, option in pairs(class.classes or {}) do
			if option.internalId and option.internalId == ascendancy then return class, option end
		end
	end
	if ascendancy then table.insert(warnings, "Unknown ascendancy: " .. ascendancy) end
	for _, class in pairsSortByKey(tree.classes) do
		local start = tree.nodes[class.startNodeId]
		if start then
			if nodes[start.id] then return class end
			for _, id in ipairs(start.linkedId) do
				if nodes[id] then return class end
			end
		end
	end
	local class = tree.classes[tree.constants.classes.DexClass]
	table.insert(warnings, "The file has no identifiable class. Used " .. class.name .. ".")
	return class
end

local function gemFor(id, support)
	local variants = type(id) == "string" and data.gemsByGameId[id]
	if variants then
		for _, gem in pairsSortByKey(variants) do
			if (gem.grantedEffect.support == true) == support then return gem end
		end
	end
end

local function skillGem(planned, level, support, warnings)
	local gem = gemFor(planned.id, support)
	if not gem then
		table.insert(warnings, "Unknown " .. (support and "support: " or "skill: ") .. tostring(planned.id or "(missing ID)"))
		return
	end

	local text = type(planned.additional_text) == "string" and planned.additional_text or ""
	local gemLevel = tonumber(text:match("^%s*Level%s+(%d+)"))
	local quality = tonumber(text:match("(%d+)%% Quality")) or 0
	if not gemLevel then
		gemLevel = 1
		if not support then
			-- Use an uncorrupted gem appropriate to the estimated character level.
			for i = 1, math.min(gem.naturalMaxLevel or 20, #gem.grantedEffect.levels) do
				local stats = gem.grantedEffect.levels[i]
				if (stats.levelRequirement or 0) <= level then gemLevel = i end
			end
		end
	end
	return element("Gem", {
		gemId = gem.gameId, variantId = gem.variantId, nameSpec = gem.name,
		level = tostring(math.max(1, math.min(40, gemLevel))), quality = tostring(math.min(100, quality)),
		enabled = "true", enableGlobal1 = "true", enableGlobal2 = "true", count = "1",
	}), gem
end

local function slotName(hint)
	-- Mobalytics exports charms in their own inventory row.
	local x = hint.slot_x or 0
	if hint.inventory_id == "Charm1" and (x == 0 or x == 1 or x == 2) then
		return "Charm " .. (x + 1)
	end
	for slot, mapping in pairs(data.buildFileInventorySlotMap) do
		if mapping.id == hint.inventory_id and (mapping.slot_x or 0) == x then return slot end
	end
end

local function modelUnique(name)
	for _, templates in pairs(data.uniques) do
		for _, raw in ipairs(templates) do
			if raw:match("^%s*([^\r\n]+)") == name then return "Rarity: UNIQUE\n" .. raw end
		end
	end
end

local function modelItem(text, unique, warnings)
	if unique then
		local raw = modelUnique(unique)
		if not raw then table.insert(warnings, "Unique gear unavailable in this PoB version: " .. unique) end
		return raw
	end
	-- Keep literal numbered modifiers so PoB can flag unsupported lines
	-- without discarding the base and the rest of the item.
	local lines = {}
	for line in text:gmatch("[^\r\n]+") do table.insert(lines, line:match("^%s*(.-)%s*$")) end
	local base = lines[1]
	if not base or not data.itemBasesByName[base] then return end
	local mods = {}
	for i = 2, #lines do
		local mod = lines[i]:match("^%d+%.%s+(.+)$")
		if not mod then return end
		table.insert(mods, mod)
	end
	local header = #mods > 0 and ("Rarity: RARE\nPlanned " .. base .. "\n") or "Rarity: NORMAL\n"
	return header .. base .. "\nImplicits: 0\n" .. table.concat(mods, "\n")
end

function doctorConvertPlanner(source, requestedLevel)
	local plan, nextPosition, err = json.decode(source, 1)
	assert(not err and not source:sub(nextPosition):match("%S")
		and type(plan) == "table" and type(plan.name) == "string" and plan.name:match("%S"),
		"A Build Planner file must be JSON with a build name.")
	local passives = array(plan.passives, "Passives")
	local skills = array(plan.skills, "Skills")
	local inventory = array(plan.inventory_slots, "Inventory slots")
	local level = requestedLevel
	if level == 0 then
		level = 1
		for _, list in ipairs({ passives, skills, inventory }) do
			for _, value in ipairs(list) do
				local minimum = interval(entry(value).level_interval)
				level = math.max(level, math.min(100, minimum))
			end
		end
		for _, value in ipairs(skills) do
			local gem = gemFor(entry(value).id, false)
			if gem and gem.grantedEffect.levels[1] then
				level = math.max(level, math.min(100, gem.grantedEffect.levels[1].levelRequirement or 1))
			end
		end
		level = math.floor(level)
	end

	local tree = main:LoadTree(latestTreeVersion)
	local byStringId, allocated, selected, sets = {}, {}, {}, { {}, {}, {} }
	local warnings = setmetatable({}, { __jsontype = "array" })
	for id, node in pairs(tree.nodes) do
		if node.stringId then byStringId[node.stringId] = id end
	end
	for _, value in ipairs(passives) do
		local passive = entry(value)
		if applies(passive.level_interval, level) then
			local id = byStringId[passive.id]
			if id and not allocated[id] then
				allocated[id] = true
				table.insert(selected, id)
				if sets[passive.weapon_set] then table.insert(sets[passive.weapon_set], id) end
			elseif not id then
				table.insert(warnings, "Unknown passive: " .. tostring(passive.id or "(missing ID)"))
			end
		end
	end
	local class, asc = findClass(tree, type(plan.ascendancy) == "string" and plan.ascendancy or nil, allocated, warnings)
	local spec = element("Spec", {
		treeVersion = latestTreeVersion, classInternalId = tostring(class.integerId),
		ascendancyInternalId = asc and asc.internalId or "", ascendClassId = "0", nodes = table.concat(selected, ","),
	})
	for set, ids in ipairs(sets) do
		if #ids > 0 then table.insert(spec, element("WeaponSet" .. set, { nodes = table.concat(ids, ",") })) end
	end
	local treeXml = element("Tree", { activeSpec = "1" })
	table.insert(treeXml, spec)

	local skillSet = element("SkillSet", { id = "1" })
	local mainGroup, firstHit
	for _, value in ipairs(skills) do
		local planned = entry(value)
		if applies(planned.level_interval, level) then
			local active, gem = skillGem(planned, level, false, warnings)
			if active then
				local group = element("Skill", { enabled = "true", mainActiveSkill = "1" })
				table.insert(group, active)
				for _, supported in ipairs(array(planned.support_skills, "Support skills")) do
					local support = entry(supported)
					if applies(support.level_interval, level) then
						local node = skillGem(support, level, true, warnings)
						if node then table.insert(group, node) end
					end
				end
				table.insert(skillSet, group)
				local types = gem.grantedEffect.skillTypes
				if types[SkillType.Hit] then
					firstHit = firstHit or #skillSet
					if types[SkillType.Attack] then mainGroup = mainGroup or #skillSet end
				end
			end
		end
	end
	local skillsXml = element("Skills", { activeSkillSet = "1" })
	table.insert(skillsXml, skillSet)

	local items = element("Items", { activeItemSet = "1" })
	local itemSet = element("ItemSet", { id = "1", weaponSet = "1" })
	local notes, equipped = setmetatable({}, { __jsontype = "array" }), {}
	for _, value in ipairs(inventory) do
		local hint = entry(value)
		if type(hint.inventory_id) == "string" and applies(hint.level_interval, level) then
			local slot = slotName(hint)
			local text = type(hint.additional_text) == "string" and hint.additional_text or ""
			local unique = type(hint.unique_name) == "string" and hint.unique_name
			local raw = slot and build.itemsTab.slots[slot] and not equipped[slot] and modelItem(text, unique, warnings)
			if raw then
				local item = element("Item", { id = tostring(#items + 1) })
				table.insert(item, raw)
				table.insert(items, item)
				table.insert(itemSet, element("Slot", { name = slot, itemId = tostring(#items) }))
				equipped[slot] = true
			end
			table.insert(notes, {
				slot = slot or hint.inventory_id, text = unique and (text == "" and unique or unique .. "\n" .. text) or text,
				modelled = raw and true or false,
			})
		end
	end
	table.insert(items, itemSet)

	local buildXml = element("Build", {
		targetVersion = "0_1", level = tostring(level), characterLevelAutoMode = "false",
		className = class.name, ascendClassName = asc and asc.name or "None", mainSocketGroup = tostring(mainGroup or firstHit or 1),
	})
	local result = assert(xml.ComposeXML({ elem = "PathOfBuilding2", buildXml, treeXml, skillsXml, items }))
	return json.encode({ xml = result, title = plan.name:match("^%s*(.-)%s*$"), inferredLevel = requestedLevel == 0, notes = notes, warnings = warnings },
		{ keyorder = { "xml", "title", "inferredLevel", "notes", "warnings", "slot", "text", "modelled" } })
end

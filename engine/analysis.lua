local json = require("dkjson")
local damageBreakdown = require("damage-breakdown")
local damageFlow = require("damage-flow")
local modifierLists = { "implicitModLines", "explicitModLines", "enchantModLines", "runeModLines", "classRequirementModLines" }
local itemModGroups = {
	{ "Effects", "buffModLines" },
	{ "Enchantments", "enchantModLines" },
	{ "Runes and socketed items", "runeModLines" },
	{ "Implicit modifiers", "implicitModLines" },
	{ "Explicit modifiers", "explicitModLines" },
	{ "Class requirements", "classRequirementModLines" },
}
local presets = { boss = "Boss", map = "None" }

-- Preserve the exact effective resistance and damage taken factors that PoB
-- already passes to its formatter, which normally rounds both for display.
local loadModule = LoadModule
function LoadModule(name, ...)
	local result = loadModule(name, ...)
	if name ~= "Modules/CalcBreakdown" then return result end
	return function(...)
		local breakdown = result(...)
		local effMult = breakdown.effMult
		function breakdown.effMult(damageType, resist, pen, taken, mult, takenMore, sourceRes, useRes, invertChance, minPen, effectiveResist, ...)
			local lines = effMult(damageType, resist, pen, taken, mult, takenMore, sourceRes, useRes, invertChance, minPen, effectiveResist, ...)
			lines.doctorTakenIncrease = taken
			lines.doctorTakenMore = takenMore
			lines.doctorMitigation = useRes and effectiveResist and 1 - effectiveResist / 100 or 1
			lines.doctorResistanceSteps = {}
			for _, line in ipairs(lines) do
				if line == "Effective DPS modifier:" then break end
				table.insert(lines.doctorResistanceSteps, line)
			end
			return lines
		end
		return breakdown
	end
end

local function array()
	return setmetatable({}, { __jsontype = "array" })
end

local function evaluate()
	local calcs = build.calcsTab.calcs
	local env = calcs.initEnv(build, "MAIN")
	calcs.perform(env)
	return env
end

local function skillFlags(skill)
	return skill.activeEffect.statSet.skillFlags
end

local function skillName(skill)
	return StripEscapes(skill.activeEffect.grantedEffect.name)
end

local function skillChoices(env)
	local groups = {}
	for _, skill in ipairs(env.player.activeSkillList) do
		if skill.socketGroup and not skillFlags(skill).disable then
			groups[skill.socketGroup] = groups[skill.socketGroup] or array()
			table.insert(groups[skill.socketGroup], skill)
		end
	end
	local choices = array()
	for groupIndex, group in ipairs(build.skillsTab.socketGroupList) do
		local skills = groups[group]
		if skills then
			local skill = skills[group.mainActiveSkill or 1] or skills[1]
			local name = skillName(skill)
			local label = group.label and StripEscapes(group.label):match("^%s*(.-)%s*$")
			table.insert(choices, { id = groupIndex, name = label and label ~= "" and label or name })
		end
	end
	return choices
end

local function itemProperties(item, slot)
	local properties = array()
	local function add(label, value, suffix)
		if value and value ~= 0 then
			table.insert(properties, { label = label, value = tostring(value) .. (suffix or "") })
		end
	end
	add("Quality", item.quality, "%")
	local weapon = item.weaponData and item.weaponData[slot.slotNum or 1]
	if weapon then
		for _, kind in ipairs(damageFlow.damageTypes) do
			local min, max = weapon[kind .. "Min"], weapon[kind .. "Max"]
			if min and max then add(kind .. " damage", min .. "–" .. max) end
		end
		add("Critical hit chance", weapon.CritChance, "%")
		add("Attacks per second", weapon.AttackRate)
		if weapon.TotalDPS then add("Weapon DPS", round(weapon.TotalDPS, 1)) end
	elseif item.armourData and item.base and item.base.armour then
		local level = build.characterLevel
		add("Armour", item:GetArmourDataValue("Armour", level))
		add("Evasion rating", item:GetArmourDataValue("Evasion", level))
		add("Energy shield", item:GetArmourDataValue("EnergyShield", level))
		add("Runic ward", item:GetArmourDataValue("Ward", level))
		add("Block chance", item.armourData.BlockChance, "%")
	elseif item.flaskData or item.charmData then
		local data = item.flaskData or item.charmData
		if data.lifeTotal then add("Life recovery", round(data.lifeTotal)) end
		if data.manaTotal then add("Mana recovery", round(data.manaTotal)) end
		add("Duration", data.duration, " s")
		if data.chargesUsed and data.chargesMax then
			add("Charges per use", data.chargesUsed .. " / " .. data.chargesMax)
		end
	end
	add("Spirit", item.spiritValue)
	add("Charm slots", item.charmLimit)
	add("Item level", item.itemLevel)
	return properties
end

local function itemDetails(item, slot)
	local requirements, modifiers, status = array(), array(), array()
	local req = item.requirements or {}
	if req.level and req.level > 0 then table.insert(requirements, "Level " .. req.level) end
	for _, entry in ipairs({
		{ "Str", req.strMod or req.str }, { "Dex", req.dexMod or req.dex }, { "Int", req.intMod or req.int },
	}) do
		if entry[2] and entry[2] > 0 then table.insert(requirements, entry[2] .. " " .. entry[1]) end
	end
	for _, group in ipairs(itemModGroups) do
		local lines = array()
		for _, line in ipairs(item[group[2]] or {}) do
			local count = item:GetModLineVariantCount(line)
			local text = count > 0 and itemLib.formatModLine(line, false, true)
			if text then
				for _ = 1, count do
					table.insert(lines, { text = StripEscapes(text), unsupported = line.extra and true or nil })
				end
			end
		end
		if #lines > 0 then table.insert(modifiers, { label = group[1], lines = lines }) end
	end
	if item.mirrored then table.insert(status, "Mirrored") end
	if item.sanctified then table.insert(status, "Sanctified") end
	if item.corrupted or item.doubleCorrupted then
		table.insert(status, item.doubleCorrupted and "Twice corrupted" or "Corrupted")
	end
	return {
		category = item.base and item.base.type or nil,
		properties = itemProperties(item, slot),
		requirements = requirements,
		modifiers = modifiers,
		status = status,
	}
end

local function characterOverview(env)
	local gear = array()
	local itemsTab = build.itemsTab
	for _, slot in ipairs(itemsTab.orderedSlots) do
		local item = itemsTab.items[slot.selItemId]
		if item and not slot.inactive and (not slot.nodeId or env.allocNodes[slot.nodeId])
			and (not slot.parentSlot or itemsTab.items[slot.parentSlot.selItemId]) then
			local name = StripEscapes(item.title or item.name)
			local base = item.baseName and StripEscapes(item.baseName)
			table.insert(gear, {
				slotId = slot.slotName,
				slot = StripEscapes(slot.label or slot.slotName),
				name = name,
				base = base ~= name and base or nil,
				rarity = item.rarity,
				weaponSet = slot.weaponSet,
				socket = (slot.nodeId or slot.parentSlot) and true or nil,
				details = itemDetails(item, slot),
			})
		end
	end
	local spec = env.spec
	return {
		className = spec.curClassName,
		level = build.characterLevel,
		ascendancy = spec.curAscendClassId ~= 0 and spec.curAscendClassName or nil,
		alternateAscendancy = spec.curSecondaryAscendClassName ~= "None" and spec.curSecondaryAscendClassName or nil,
		weaponSet = env.weaponSet,
		gear = gear,
	}
end

local function unparsedMods(env)
	local mods = array()
	for slot, item in pairs(env.player.itemList) do
		for _, list in ipairs(modifierLists) do
			for _, line in ipairs(item[list] or {}) do
				if line.extra and line.line and item:GetModLineVariantCount(line) > 0 then
					table.insert(mods, { source = slot .. " · " .. StripEscapes(item.name), text = StripEscapes(line.line) })
				end
			end
		end
	end
	for _, node in pairs(env.allocNodes) do
		for index, mod in ipairs(node.mods or {}) do
			local line = node.sd and node.sd[index]
			if line and line:match("%S") and not mod.isVariantName and (mod.extra or not mod.list) then
				table.insert(mods, { source = "Passive · " .. StripEscapes(node.dn), text = StripEscapes(line) })
			end
		end
	end
	table.sort(mods, function(a, b)
		if a.source ~= b.source then return a.source < b.source end
		return a.text < b.text
	end)
	return mods
end

local function mechanicEvidence(env)
	local results, seen = array(), {}
	local function add(kind, source, text, unsupported, nodeId)
		if not text or not source then return end
		local lower = text:lower()
		if not (lower:find("impal") or lower:find("break.-armour") or lower:find("broken armour")
			or lower:find("armour.-break") or lower:find("stun") or lower:find("poison")) then return end
		local key = table.concat({ kind, source, tostring(nodeId or ""), text }, "\n")
		if seen[key] then return end
		seen[key] = true
		table.insert(results, {
			kind = kind, source = StripEscapes(source), text = StripEscapes(text),
			nodeId = nodeId, unsupported = unsupported and true or nil,
		})
	end

	for id, node in pairs(env.allocNodes) do
		if env.spec.allocNodes[id] then
			for index, text in ipairs(node.sd or {}) do
				local mod = node.mods and node.mods[index]
				add("passive", node.dn, text, mod and not mod.isVariantName and (mod.extra or not mod.list), id)
			end
		end
	end
	for slot, item in pairs(env.player.itemList) do
		for _, list in ipairs(modifierLists) do
			for _, line in ipairs(item[list] or {}) do
				if line.line and not line.disabled and item:GetModLineVariantCount(line) > 0 then
					add("item", slot .. " · " .. item.name, line.line, line.extra)
				end
			end
		end
	end
	for _, skill in ipairs(env.player.activeSkillList) do
		if not skillFlags(skill).disable then
			local active = skillName(skill)
			for _, effect in ipairs(skill.effectList) do
				local gem = effect.grantedEffect
				if gem.support then
					add("support", active .. " · " .. gem.name, gem.description)
				else
					add("skill", active, gem.description)
				end
			end
		end
	end
	table.sort(results, function(a, b)
		if a.source ~= b.source then return a.source < b.source end
		if a.text ~= b.text then return a.text < b.text end
		return (a.nodeId or 0) < (b.nodeId or 0)
	end)
	return results
end

local function reportActor(env)
	local player = env.player
	if skillFlags(player.mainSkill).totem and (player.output.TotalDPS or 0) <= 0
		and env.minion and (env.minion.output.TotalDPS or 0) > 0 then
		return env.minion
	end
	return player
end

function doctorConfigure(preset, group)
	assert(presets[preset], "Unknown enemy preset")
	if group and group ~= 0 then
		assert(build.skillsTab.socketGroupList[group], "That skill group is no longer available")
		build.mainSocketGroup = group
	end
	local tab = build.configTab
	-- Start from PoB's default controls so imported custom modifiers and
	-- manual checkboxes cannot change the comparison between the presets.
	local config = tab:CreateConfigSet(tab.activeConfigSetId, "Build Doctor")
	config.input.enemyIsBoss = presets[preset]
	build.partyTab = new("PartyTab"):PartyTab(build)
	tab:SetActiveConfigSet(config.id, false, true)
end

function doctorReport()
	DoctorBreakdown = damageBreakdown
	local ok, env = pcall(evaluate)
	DoctorBreakdown = nil
	if not ok then error(env) end
	local actor = reportActor(env)
	local output, breakdown = actor.output, actor.breakdown
	local attack = skillFlags(actor.mainSkill).attack == true
	local passes = {}
	if breakdown.MainHand or breakdown.OffHand then
		if breakdown.MainHand then
			table.insert(passes, { label = "Main hand", output = output.MainHand, breakdown = breakdown.MainHand })
		end
		if breakdown.OffHand then
			table.insert(passes, { label = "Off hand", output = output.OffHand, breakdown = breakdown.OffHand })
		end
	else
		table.insert(passes, { output = output, breakdown = breakdown })
	end
	local damage = damageFlow.report(output, breakdown, passes)

	local penetrationType
	local dominantDamage = 0
	for _, kind in ipairs(damageFlow.damageTypes) do
		if (damage.resistible[kind] or 0) > dominantDamage then
			dominantDamage = damage.resistible[kind]
			penetrationType = kind
		end
	end

	local enemyDB = env.enemyDB
	return json.encode({
		dps = output.TotalDPS or 0,
		skill = skillName(env.player.mainSkill),
		character = characterOverview(env),
		selectedGroup = env.mainSocketGroup,
		choices = skillChoices(env),
		attack = attack,
		totem = skillFlags(env.player.mainSkill).totem == true,
		penetrationType = penetrationType,
		layers = {
			base = damage.stages.base.output,
			conversion = damage.stages.conversion.factor,
			increased = damage.stages.increased.factor,
			more = damage.stages.more.factor,
			speed = damage.rate,
			crit = damage.stages.crit.factor,
			accuracy = attack and damage.stages.accuracy.factor or nil,
			mitigation = damage.stages.mitigation.factor,
			taken = damage.stages.taken.factor,
		},
		damageStages = damage.stages,
		damageHandMode = #passes > 1 and (damage.divisor == 1 and "combined" or "average") or nil,
		layerBreakdowns = damageBreakdown.report(breakdown, passes, damage),
		assumptions = {
			enemyLevel = env.enemyLevel,
			armour = enemyDB:Override(nil, "Armour") or calcLib.val(enemyDB, "Armour"),
			evasion = calcLib.val(enemyDB, "Evasion"),
		},
		unsupported = unparsedMods(env),
		mechanicEvidence = mechanicEvidence(env),
	}, { keyorder = {} })
end

function doctorProbe(modifier)
	local mods, extra = modLib.parseMod(modifier)
	assert(mods and mods[1] and not extra, "PoB could not parse probe: " .. modifier)
	local config = build.configTab
	config.input.customMods = modifier
	local ok, result = pcall(function()
		config:BuildModList()
		return reportActor(evaluate()).output.TotalDPS or 0
	end)
	config.input.customMods = nil
	config:BuildModList()
	if not ok then error(result) end
	return result
end

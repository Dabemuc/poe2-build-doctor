local json = require("dkjson")
local damageBreakdown = require("damage-breakdown")
local damageTypes = { "Physical", "Fire", "Cold", "Lightning", "Chaos" }
local modifierLists = { "implicitModLines", "explicitModLines", "enchantModLines", "runeModLines", "classRequirementModLines" }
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
			lines.doctorDamageTaken = (1 + taken / 100) * takenMore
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
				slot = StripEscapes(slot.label or slot.slotName),
				name = name,
				base = base ~= name and base or nil,
				rarity = item.rarity,
				weaponSet = slot.weaponSet,
			})
		end
	end
	local spec = env.spec
	return {
		className = spec.curClassName,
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

local function reportActor(env)
	local player = env.player
	if skillFlags(player.mainSkill).totem and (player.output.TotalDPS or 0) <= 0
		and env.minion and (env.minion.output.TotalDPS or 0) > 0 then
		return env.minion
	end
	return player
end

local function ratio(numerator, denominator)
	if denominator > 0 then return numerator / denominator end
end

local function average(output, minimum, maximum)
	return ((output[minimum] or 0) + (output[maximum] or 0)) / 2
end

local function damageFactor(row, field)
	return tonumber(row and row[field] and row[field]:match("^x (.+)$")) or 1
end

local function addPass(totals, output, breakdown)
	totals.hands = totals.hands + 1
	for _, kind in ipairs(damageTypes) do
		local base = average(output, kind .. "MinBase", kind .. "MaxBase")
		local converted = average(output, kind .. "SummedMinBase", kind .. "SummedMaxBase")
		local rows = breakdown[kind] and breakdown[kind].damageTypes or {}
		local row = rows[1]
		local increased = converted * damageFactor(row, "inc")
		local more = increased * damageFactor(row, "more")
		local beforeEnemy = output[kind .. "StoredCombinedAvg"] or 0
		local critChance = (output.CritChance or 0) / 100
		local effective = (output[kind .. "HitAverage"] or 0) * (1 - critChance)
			+ (output[kind .. "CritAverage"] or 0) * critChance
		local effBreakdown = breakdown[kind .. "EffMult"]
		local taken = effBreakdown and effBreakdown.doctorDamageTaken or 1
		totals.base = totals.base + base
		totals.converted = totals.converted + converted
		totals.increased = totals.increased + increased
		totals.more = totals.more + more
		totals.beforeEnemy = totals.beforeEnemy + beforeEnemy
		totals.afterMitigation = totals.afterMitigation + (taken > 0 and effective / taken or 0)
		totals.afterTaken = totals.afterTaken + effective
		totals.crit = totals.crit + (output.CritEffect or 1) * more
		if kind ~= "Physical" then
			totals.resistible[kind] = (totals.resistible[kind] or 0) + beforeEnemy
		end
	end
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
	local totals = {
		hands = 0, base = 0, converted = 0, increased = 0, more = 0, crit = 0,
		beforeEnemy = 0, afterMitigation = 0, afterTaken = 0, resistible = {},
	}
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
	for _, pass in ipairs(passes) do
		addPass(totals, pass.output, pass.breakdown)
	end

	local penetrationType
	local dominantDamage = 0
	for _, kind in ipairs(damageTypes) do
		if (totals.resistible[kind] or 0) > dominantDamage then
			dominantDamage = totals.resistible[kind]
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
			base = totals.base / totals.hands,
			conversion = ratio(totals.converted, totals.base),
			increased = ratio(totals.increased, totals.converted),
			more = ratio(totals.more, totals.increased),
			speed = output.HitSpeed or output.Speed,
			crit = output.CritEffect or ratio(totals.crit, totals.more),
			accuracy = attack and output.HitChance and output.HitChance / 100 or nil,
			mitigation = ratio(totals.afterMitigation, totals.beforeEnemy),
			taken = ratio(totals.afterTaken, totals.afterMitigation),
		},
		layerBreakdowns = damageBreakdown.report(output, breakdown, passes, totals),
		assumptions = {
			enemyLevel = env.enemyLevel,
			armour = enemyDB:Override(nil, "Armour") or calcLib.val(enemyDB, "Armour"),
			evasion = calcLib.val(enemyDB, "Evasion"),
		},
		unsupported = unparsedMods(env),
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

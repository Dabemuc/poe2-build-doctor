local breakdown = {}
local flow = require("damage-flow")
local categories = {
	Item = "Equipment and jewels",
	Rune = "Equipment and jewels",
	Tree = "Passive tree",
	Skill = "Skills and supports",
	Config = "Combat configuration",
	Base = "Base stats",
}

local function array()
	return setmetatable({}, { __jsontype = "array" })
end

function breakdown.traceHit(target, mods, cfg, names, increased, more)
	target.doctorHit = {
		increased = increased,
		more = more,
		increasedMods = mods:Tabulate("INC", cfg, unpack(names)),
		moreMods = mods:Tabulate("MORE", cfg, unpack(names)),
	}
end

function breakdown.traceMoreResult(target, damage)
	if target.doctorHit then target.doctorHit.result = damage end
end

function breakdown.traceMitigation(target, kind, pass, damage)
	target.doctorMitigation = target.doctorMitigation or {}
	target.doctorMitigation[kind] = target.doctorMitigation[kind] or {}
	target.doctorMitigation[kind][pass] = damage
end

function breakdown.traceStat(target, key, mods, cfg, ...)
	target.doctorStats = target.doctorStats or {}
	target.doctorStats[key] = {
		base = mods:Tabulate("BASE", cfg, ...),
		increased = mods:Tabulate("INC", cfg, ...),
		more = mods:Tabulate("MORE", cfg, ...),
	}
end

function breakdown.traceBase(target, kind, source, mods, enemy, cfg, addedMultiplier, baseMultiplier)
	target.doctorBase = target.doctorBase or {}
	target.doctorBase[kind] = {
		source = source.type and "Weapon or unarmed base" or "Skill base",
		base = (flow.average(source, kind .. "Min", kind .. "Max")
			+ flow.average(source, kind .. "BonusMin", kind .. "BonusMax")) * baseMultiplier,
		addedScale = addedMultiplier * baseMultiplier / 2,
		added = mods:Tabulate("BASE", cfg, kind .. "Min", kind .. "Max"),
		enemyAdded = enemy:Tabulate("BASE", cfg, "Self" .. kind .. "Min", "Self" .. kind .. "Max"),
	}
end

function breakdown.traceConversion(target, kind, retained, converted, extra)
	target.doctorConversion = target.doctorConversion or {}
	target.doctorConversion[kind] = { retained = retained, converted = converted, extra = extra }
end

local function metric(list, label, value, unit)
	if type(value) == "number" and value == value and math.abs(value) < math.huge then
		table.insert(list, { label = label, value = value, unit = unit })
	end
end

local function section(title)
	return { title = title, metrics = array(), steps = array(), sources = array() }
end

local function addSteps(target, lines)
	for _, line in ipairs(lines or {}) do
		if type(line) == "string" then
			local text = StripEscapes(line):match("^%s*(.-)%s*$")
			if text ~= "" then table.insert(target.steps, text) end
		end
	end
end

local function sourceLabel(mod)
	local raw = mod.source or ""
	local prefix, detail = raw:match("^([^:]+):(.+)$")
	prefix = prefix or raw
	if prefix == "Item" then
		local item = build.itemsTab.items[tonumber(detail and detail:match("^%d+"))]
		return categories.Item, item and item.name or detail or "Equipped item"
	elseif prefix == "Tree" then
		local id = tonumber(detail)
		local node = build.spec.nodes[id] or (build.spec.switchableNodes or {})[id] or build.spec.tree.nodes[id]
		return categories.Tree, node and node.dn or detail or "Passive"
	elseif prefix == "Skill" then
		local skill = build.data.skills[detail]
		return categories.Skill, skill and skill.name or detail or "Skill effect"
	end
	return categories[prefix] or "Other sources", detail or (raw ~= "" and raw or "Unspecified source")
end

local function addSources(target, mods, scale, unit)
	for _, entry in ipairs(mods) do
		local category, source = sourceLabel(entry.mod)
		local value = entry.value * scale
		if value ~= 0 and value == value and math.abs(value) < math.huge then
			local label = StripEscapes(source)
			local stat = entry.mod.name:gsub("(%l)(%u)", "%1 %2")
			local group = target.sources[category]
			if not group then
				group = { label = category, unit = unit, entries = array(), bySource = {} }
				group.total = unit == "modifier" and 1 or 0
				target.sources[category] = group
			end
			if unit == "modifier" then
				group.total = group.total * (1 + value / 100)
			else
				group.total = group.total + value
			end
			local key = label .. "\n" .. stat
			local aggregate = unit == "points" and group.bySource[key]
			if aggregate then
				aggregate.value = aggregate.value + value
			else
				local row = { label = label, stat = stat, value = value }
				table.insert(group.entries, row)
				if unit == "points" then group.bySource[key] = row end
			end
		end
	end
end

local function finishSources(target)
	local groups = array()
	for _, group in pairs(target.sources) do
		group.bySource = nil
		table.sort(group.entries, function(a, b)
			if a.label ~= b.label then return a.label < b.label end
			if a.stat ~= b.stat then return a.stat < b.stat end
			return a.value > b.value
		end)
		table.insert(groups, group)
	end
	table.sort(groups, function(a, b) return a.label < b.label end)
	target.sources = groups
end

local function appendStat(target, stats, key, title, baseUnit)
	local trace = stats[key]
	if not trace then return end
	for _, step in ipairs({
		{ field = "base", label = "base modifiers", unit = baseUnit },
		{ field = "increased", label = "increases and reductions", unit = "points" },
		{ field = "more", label = "more and less modifiers", unit = "modifier" },
	}) do
		if step.unit and #trace[step.field] > 0 then
			local block = section(title .. " · " .. step.label)
			addSources(block, trace[step.field], 1, step.unit)
			finishSources(block)
			local total = step.unit == "modifier" and 1 or 0
			for _, group in ipairs(block.sources) do
				if step.unit == "modifier" then
					total = total * group.total
				else
					total = total + group.total
				end
			end
			block.contribution = { value = total, unit = step.unit == "modifier" and "factor" or step.unit }
			table.insert(target, block)
		end
	end
end

local function damageSection(pass, kind, input, output)
	local title = pass.label and pass.label .. " · " .. kind or kind
	local block = section(title)
	block.component = { hand = pass.label, type = kind }
	block.stage = flow.stage(input, output, "hit")
	return block
end

local function componentDetails(sections, pass, part, convertedTotal)
	local output, detail, kind = pass.output, pass.breakdown, part.kind
	local baseTrace = detail.doctorBase and detail.doctorBase[kind]
	local conversion = detail.doctorConversion and detail.doctorConversion[kind]
	local hit = detail[kind] and detail[kind].doctorHit
	local enemy = detail[kind .. "EffMult"]

	if baseTrace then
		local block = damageSection(pass, kind, nil, part.base)
		metric(block.metrics, baseTrace.source, baseTrace.base, "number")
		metric(block.metrics, "Added damage after scaling", part.base - baseTrace.base, "number")
		addSources(block, baseTrace.added, baseTrace.addedScale, "number")
		addSources(block, baseTrace.enemyAdded, baseTrace.addedScale, "number")
		finishSources(block)
		table.insert(sections.base, block)
	end
	if conversion then
		local block = damageSection(pass, kind, part.base, part.conversion)
		metric(block.metrics, "Retained in this type", conversion.retained, "number")
		metric(block.metrics, "Converted in", conversion.converted, "number")
		metric(block.metrics, "Gained as extra", conversion.extra, "number")
		table.insert(sections.conversion, block)
	end
	if part.conversion > 0 then
		local increased = damageSection(pass, kind, part.conversion, part.increased)
		metric(increased.metrics, "Share of post-conversion base", part.conversion / convertedTotal * 100, "percent")
		if hit then addSources(increased, hit.increasedMods, 1, "points") end
		finishSources(increased)
		table.insert(sections.increased, increased)

		local more = damageSection(pass, kind, part.increased, part.more)
		if hit then
			if math.abs((more.stage.factor or 0) - hit.more) > 1e-9 then
				metric(more.metrics, "PoB more factor before hit rounding and range modifiers", hit.more, "factor")
			end
			addSources(more, hit.moreMods, 1, "modifier")
		end
		finishSources(more)
		table.insert(sections.more, more)
	end
	if math.abs(part.more - part.hitEffects) > 1e-9 then
		local block = damageSection(pass, kind, part.more, part.hitEffects)
		if output.DoubleDamageChance and output.DoubleDamageChance > 0 then
			metric(block.metrics, "Chance to deal double damage", output.DoubleDamageChance, "percent")
		end
		if output.TripleDamageChance and output.TripleDamageChance > 0 then
			metric(block.metrics, "Chance to deal triple damage", output.TripleDamageChance, "percent")
		end
		table.insert(sections.hitEffects, block)
	end
	if part.crit > 0 then
		local mitigation = damageSection(pass, kind, part.crit, part.mitigation)
		metric(mitigation.metrics, "Mitigation multiplier on a non-critical hit", enemy and enemy.doctorMitigation or 1, "factor")
		addSteps(mitigation, enemy and enemy.doctorResistanceSteps)
		table.insert(sections.mitigation, mitigation)

		local taken = damageSection(pass, kind, part.mitigation, part.taken)
		metric(taken.metrics, "Increased or reduced damage taken on a non-critical hit", enemy and enemy.doctorTakenIncrease or 0, "modifier")
		metric(taken.metrics, "More or less damage taken multiplier on a non-critical hit", enemy and enemy.doctorTakenMore or 1, "factor")
		table.insert(sections.taken, taken)
	end
end

local function passDetails(sections, pass, totals, rate)
	local output, detail = pass.output, pass.breakdown
	local stats = detail.doctorStats or {}
	local prefix = pass.label and pass.label .. " · " or ""
	for _, part in ipairs(pass.components) do
		componentDetails(sections, pass, part, totals.conversion)
	end

	local speed = section(pass.label or "Skill")
	speed.stage = flow.stage(pass.totals.accuracy, pass.totals.accuracy * rate, "dps", rate, "attempt")
	metric(speed.metrics, "Attack or cast rate", output.Speed, "rate")
	addSteps(speed, detail.Speed)
	table.insert(sections.speed, speed)
	appendStat(sections.speed, stats, "Speed", prefix .. "Attack or cast speed")

	local crit = section(pass.label or "Skill")
	crit.stage = flow.stage(pass.totals.hitEffects, pass.totals.crit, "hit")
	metric(crit.metrics, "Effective crit chance", output.CritChance, "percent")
	metric(crit.metrics, "Critical hit multiplier", output.CritMultiplier, "factor")
	addSteps(crit, detail.CritChance)
	addSteps(crit, detail.CritMultiplier)
	addSteps(crit, detail.CritEffect)
	table.insert(sections.crit, crit)
	appendStat(sections.crit, stats, "CritChance", prefix .. "Critical hit chance", "points")
	appendStat(sections.crit, stats, "CritMultiplier", prefix .. "Critical damage bonus", "points")

	local accuracy = section(pass.label or "Skill")
	accuracy.stage = flow.stage(pass.totals.taken, pass.totals.accuracy, "attempt", nil, "hit")
	metric(accuracy.metrics, "Accuracy rating", output.Accuracy, "number")
	metric(accuracy.metrics, "Chance to hit", output.HitChance, "percent")
	addSteps(accuracy, detail.Accuracy)
	addSteps(accuracy, detail.HitChance or detail.AccuracyHitChance)
	table.insert(sections.accuracy, accuracy)
	appendStat(sections.accuracy, stats, "Accuracy", prefix .. "Accuracy", "number")
end

function breakdown.report(detail, passes, result)
	local layers = {
		base = array(), conversion = array(), increased = array(), more = array(),
		hitEffects = array(), crit = array(), mitigation = array(), taken = array(),
		accuracy = array(), speed = array(), dpsEffects = array(),
	}

	local overall = section("Weighted contribution by source")
	for _, pass in ipairs(passes) do
		passDetails(layers, pass, result.totals, result.rate)
		if result.totals.conversion > 0 then
			for _, part in ipairs(pass.components) do
				local data = pass.breakdown[part.kind]
				local hit = data and data.doctorHit
				if hit then
					local weight = part.conversion / (result.totals.conversion * result.divisor)
					addSources(overall, hit.increasedMods, weight, "points")
				end
			end
		end
	end
	finishSources(overall)
	if #overall.sources > 0 then
		overall.stage = result.stages.increased
		metric(overall.metrics, "Net increased or reduced damage", (overall.stage.factor - 1) * 100, "points")
		table.insert(layers.increased, 1, overall)
	end
	if result.stages.dpsEffects then
		local effects = section("PoB hit DPS calculation")
		effects.stage = result.stages.dpsEffects
		addSteps(effects, detail.TotalDPS)
		table.insert(layers.dpsEffects, effects)
	end

	return layers
end

return breakdown

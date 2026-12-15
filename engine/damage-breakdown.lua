local breakdown = {}
local damageTypes = { "Physical", "Fire", "Cold", "Lightning", "Chaos" }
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

local function average(output, minimum, maximum)
	return ((output[minimum] or 0) + (output[maximum] or 0)) / 2
end

function breakdown.traceHit(target, mods, cfg, names, increased, more)
	target.doctorHit = {
		increased = increased,
		more = more,
		increasedMods = mods:Tabulate("INC", cfg, unpack(names)),
		moreMods = mods:Tabulate("MORE", cfg, unpack(names)),
	}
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
		base = (average(source, kind .. "Min", kind .. "Max")
			+ average(source, kind .. "BonusMin", kind .. "BonusMax")) * baseMultiplier,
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
				if unit ~= "modifier" then group.total = 0 end
				target.sources[category] = group
			end
			if group.total ~= nil then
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
			table.insert(target, block)
		end
	end
end

local function passDetails(sections, pass, totals)
	local output, detail = pass.output, pass.breakdown
	local stats = detail.doctorStats or {}
	local prefix = pass.label and pass.label .. " · " or ""
	for _, kind in ipairs(damageTypes) do
		local name = prefix .. kind
		local base = average(output, kind .. "MinBase", kind .. "MaxBase")
		local converted = average(output, kind .. "SummedMinBase", kind .. "SummedMaxBase")
		local preEnemy = output[kind .. "StoredCombinedAvg"] or 0
		local baseTrace = detail.doctorBase and detail.doctorBase[kind]
		local conversion = detail.doctorConversion and detail.doctorConversion[kind]
		local hit = detail[kind] and detail[kind].doctorHit
		local enemy = detail[kind .. "EffMult"]

		if baseTrace then
			local block = section(name)
			metric(block.metrics, baseTrace.source, baseTrace.base, "number")
			metric(block.metrics, "Added damage after scaling", base - baseTrace.base, "number")
			metric(block.metrics, "Average base hit", base, "number")
			addSources(block, baseTrace.added, baseTrace.addedScale, "number")
			addSources(block, baseTrace.enemyAdded, baseTrace.addedScale, "number")
			finishSources(block)
			table.insert(sections.base, block)
		end
		if conversion then
			local block = section(name)
			metric(block.metrics, "Original base damage", base, "number")
			metric(block.metrics, "Retained in this type", conversion.retained, "number")
			metric(block.metrics, "Converted in", conversion.converted, "number")
			metric(block.metrics, "Gained as extra", conversion.extra, "number")
			metric(block.metrics, "Resulting base damage", converted, "number")
			table.insert(sections.conversion, block)
		end
		if hit then
			local increased = section(name)
			metric(increased.metrics, "Share of post-conversion base", converted / totals.converted * 100, "percent")
			metric(increased.metrics, "Applied increased damage factor", hit.increased, "factor")
			addSources(increased, hit.increasedMods, 1, "modifier")
			finishSources(increased)
			table.insert(sections.increased, increased)

			local more = section(name)
			metric(more.metrics, "Damage after increases", converted * hit.increased, "number")
			metric(more.metrics, "Applied more damage factor", hit.more, "factor")
			addSources(more, hit.moreMods, 1, "modifier")
			finishSources(more)
			table.insert(sections.more, more)
		end
		if preEnemy > 0 then
			local mitigation = section(name)
			metric(mitigation.metrics, "Average damage before enemy modifiers", preEnemy, "number")
			metric(mitigation.metrics, "Effective mitigation on a non-critical hit", enemy and enemy.doctorMitigation or 1, "factor")
			addSteps(mitigation, enemy and enemy.doctorResistanceSteps)
			table.insert(sections.mitigation, mitigation)

			local taken = section(name)
			metric(taken.metrics, "Increased or reduced damage taken", enemy and enemy.doctorTakenIncrease or 0, "modifier")
			metric(taken.metrics, "More or less damage taken", enemy and enemy.doctorTakenMore or 1, "factor")
			table.insert(sections.taken, taken)
		end
	end

	local speed = section(pass.label or "Skill")
	metric(speed.metrics, "Attack or cast rate", output.Speed, "rate")
	addSteps(speed, detail.Speed)
	if #speed.metrics > 0 or #speed.steps > 0 then table.insert(sections.speed, speed) end
	appendStat(sections.speed, stats, "Speed", prefix .. "Attack or cast speed")

	local crit = section(pass.label or "Skill")
	metric(crit.metrics, "Effective crit chance", output.CritChance, "percent")
	metric(crit.metrics, "Critical hit multiplier", output.CritMultiplier, "factor")
	metric(crit.metrics, "Average critical hit factor", output.CritEffect, "factor")
	addSteps(crit, detail.CritChance)
	addSteps(crit, detail.CritMultiplier)
	addSteps(crit, detail.CritEffect)
	if #crit.metrics > 0 then table.insert(sections.crit, crit) end
	appendStat(sections.crit, stats, "CritChance", prefix .. "Critical hit chance", "points")
	appendStat(sections.crit, stats, "CritMultiplier", prefix .. "Critical damage bonus", "points")

	local accuracy = section(pass.label or "Skill")
	metric(accuracy.metrics, "Accuracy rating", output.Accuracy, "number")
	metric(accuracy.metrics, "Chance to hit", output.HitChance, "percent")
	addSteps(accuracy, detail.Accuracy)
	addSteps(accuracy, detail.HitChance or detail.AccuracyHitChance)
	if #accuracy.metrics > 0 then table.insert(sections.accuracy, accuracy) end
	appendStat(sections.accuracy, stats, "Accuracy", prefix .. "Accuracy", "number")
end

function breakdown.report(output, detail, passes, totals)
	local layers = {
		base = array(), conversion = array(), increased = array(), more = array(),
		speed = array(), crit = array(), accuracy = array(), mitigation = array(), taken = array(),
	}

	local overall = section("Weighted contribution by source")
	for _, pass in ipairs(passes) do
		passDetails(layers, pass, totals)
		if totals.converted > 0 then
			for _, kind in ipairs(damageTypes) do
				local hit = pass.breakdown[kind] and pass.breakdown[kind].doctorHit
				if hit then
					local weight = average(pass.output, kind .. "SummedMinBase", kind .. "SummedMaxBase") / totals.converted
					addSources(overall, hit.increasedMods, weight, "points")
				end
			end
		end
	end
	finishSources(overall)
	if #overall.sources > 0 then
		metric(overall.metrics, "Net increased or reduced damage", (totals.increased / totals.converted - 1) * 100, "points")
		table.insert(layers.increased, 1, overall)
	end
	if totals.beforeEnemy > 0 then
		local mitigation = section("Weighted result")
		metric(mitigation.metrics, "Average damage before mitigation", totals.beforeEnemy / totals.hands, "number")
		metric(mitigation.metrics, "Average damage after mitigation", totals.afterMitigation / totals.hands, "number")
		table.insert(layers.mitigation, 1, mitigation)

		local taken = section("Weighted result")
		metric(taken.metrics, "Average damage before damage taken modifiers", totals.afterMitigation / totals.hands, "number")
		metric(taken.metrics, "Average damage after damage taken modifiers", totals.afterTaken / totals.hands, "number")
		table.insert(layers.taken, 1, taken)
	end

	if output.HitSpeed and output.HitSpeed ~= output.Speed then
		local speed = section("Effective hit rate")
		metric(speed.metrics, "Hits per second", output.HitSpeed, "rate")
		addSteps(speed, detail.HitSpeed)
		table.insert(layers.speed, 1, speed)
	end

	return layers
end

return breakdown

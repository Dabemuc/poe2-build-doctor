local flow = {}
flow.damageTypes = { "Physical", "Fire", "Cold", "Lightning", "Chaos" }

function flow.ratio(value, input)
	if input and input > 0 then return value / input end
end

function flow.average(output, minimum, maximum)
	return ((output[minimum] or 0) + (output[maximum] or 0)) / 2
end

function flow.stage(input, output, unit, factor, inputUnit)
	return { input = input, output = output, unit = unit, factor = factor or flow.ratio(output, input), inputUnit = inputUnit }
end

local function component(pass, kind)
	local output, detail = pass.output, pass.breakdown
	local hit = detail[kind] and detail[kind].doctorHit
	local base = flow.average(output, kind .. "MinBase", kind .. "MaxBase")
	local converted = flow.average(output, kind .. "SummedMinBase", kind .. "SummedMaxBase")
	local increased = converted * (hit and hit.increased or 1)
	local more = (hit and hit.result) or increased
	local normal = output[kind .. "StoredHitAvg"] or 0
	local critical = output[kind .. "StoredCritAvg"] or 0
	local critChance = (output.CritChance or 0) / 100
	local weight = 1 - critChance
	local mitigation = detail.doctorMitigation and detail.doctorMitigation[kind]
	local taken = (output[kind .. "HitAverage"] or 0) * weight + (output[kind .. "CritAverage"] or 0) * critChance

	return {
		kind = kind,
		base = base,
		conversion = converted,
		increased = increased,
		more = more,
		hitEffects = normal,
		crit = output[kind .. "StoredCombinedAvg"] or 0,
		mitigation = (mitigation and mitigation[2] or normal) * weight + (mitigation and mitigation[1] or critical) * critChance,
		taken = taken,
		accuracy = taken * (output.HitChance or 0) / 100,
	}
end

local hitStages = { "base", "conversion", "increased", "more", "hitEffects", "crit", "mitigation", "taken", "accuracy" }

local function differs(a, b)
	return math.abs(a - b) > math.max(1, math.abs(a), math.abs(b)) * 1e-9
end

function flow.report(output, detail, passes)
	local totals = {}
	for _, id in ipairs(hitStages) do totals[id] = 0 end
	local divisor = detail.doctorHitsTogether and 1 or #passes
	local showHitEffects = false
	local resistible = {}

	for _, pass in ipairs(passes) do
		pass.components = {}
		pass.totals = {}
		for _, id in ipairs(hitStages) do pass.totals[id] = 0 end

		for _, kind in ipairs(flow.damageTypes) do
			local part = component(pass, kind)
			if part.base > 0 or part.conversion > 0 or part.crit > 0 then
				table.insert(pass.components, part)
			end
			for _, id in ipairs(hitStages) do
				pass.totals[id] = pass.totals[id] + part[id]
			end
			if kind ~= "Physical" then
				resistible[kind] = (resistible[kind] or 0) + part.crit
			end
			if differs(part.more, part.hitEffects) then showHitEffects = true end
		end

		-- Respect PoB's final hit/accuracy rules, including overrides and fake hits.
		pass.totals.taken = pass.output.AverageHit or pass.totals.taken
		pass.totals.accuracy = pass.output.AverageDamage or pass.totals.accuracy
		for _, id in ipairs(hitStages) do
			totals[id] = totals[id] + pass.totals[id] / divisor
		end
	end

	local stages = {}
	local previous
	for _, id in ipairs(hitStages) do
		local unit = id == "accuracy" and "attempt" or "hit"
		if id ~= "hitEffects" or showHitEffects then
			stages[id] = flow.stage(previous, totals[id], unit, nil, id == "accuracy" and "hit" or nil)
		end
		previous = totals[id]
	end

	local rate = output.HitSpeed or output.Speed or 0
	local rateDps = totals.accuracy * rate
	local finalDps = output.TotalDPS or 0
	stages.speed = flow.stage(totals.accuracy, rateDps, "dps", rate, "attempt")
	if differs(rateDps, finalDps) then
		stages.dpsEffects = flow.stage(rateDps, finalDps, "dps")
	else
		stages.speed.output = finalDps
	end

	return { stages = stages, totals = totals, divisor = divisor, resistible = resistible, rate = rate }
end

return flow

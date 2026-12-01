--!strict
local types = require("../../../types")
local finite = require("../../../util/numeric")
local validate_range = require("../../../util/range")

export type Visit = (key: string, value: unknown) -> boolean
export type Scan = (options: types.RangeOptions, visit: Visit) -> ()

return function(scan: Scan, options: types.RangeOptions?): ({ string }, types.Scores)
	validate_range(options)

	local bounds: types.RangeOptions = options or {}
	local keys: { string } = {}
	local scores: types.Scores = {}

	local limit = bounds.limit
	if limit == 0 then
		return keys, scores
	end

	local cutoff: number?
	scan(bounds, function(key, raw)
		if raw == nil then
			return true
		end

		local score = finite(raw, "ordered score")
		if (bounds.min ~= nil and score < bounds.min) or (bounds.max ~= nil and score > bounds.max) then
			return true
		end
		-- finish the cutoff tie group before sorting by key and truncating
		if cutoff ~= nil and score ~= cutoff then
			return false
		end
		if scores[key] == nil then
			table.insert(keys, key)
		end
		scores[key] = score
		if limit ~= nil and #keys == limit then
			cutoff = score
		end
		return true
	end)

	table.sort(keys, function(a, b)
		if scores[a] == scores[b] then
			return a < b
		end
		return if bounds.descending then scores[a] > scores[b] else scores[a] < scores[b]
	end)

	if limit ~= nil then
		for index = #keys, limit + 1, -1 do
			scores[keys[index]] = nil
			keys[index] = nil
		end
	end

	return keys, scores
end

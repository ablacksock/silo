--!strict
local function copy_value(value: any, seen: { [any]: any }, frozen: boolean): any
	if type(value) ~= "table" then
		return value
	end

	if seen[value] then
		return seen[value]
	end

	local result = {}
	seen[value] = result
	for key, item in next, value do
		result[copy_value(key, seen, frozen)] = copy_value(item, seen, frozen)
	end
	if frozen then
		table.freeze(result)
	end
	return result
end

return {
	copy = function<T>(value: T): T
		return copy_value(value, {}, false)
	end,
	frozen = function<T>(value: T): T
		return copy_value(value, {}, true)
	end,
}

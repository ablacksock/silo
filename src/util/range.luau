--!strict
local finite = require("./numeric")
local types = require("../types")

return function(options: types.RangeOptions?)
	if options == nil then
		return
	end

	local min, max, limit = options.min, options.max, options.limit
	if min ~= nil then
		finite(min, "range min")
	end
	if max ~= nil then
		finite(max, "range max")
	end
	assert(min == nil or max == nil or min <= max, "range min must not exceed max")

	if limit ~= nil then
		finite(limit, "range limit")
		assert(limit >= 0 and limit % 1 == 0, "range limit must be a nonnegative integer")
	end
end

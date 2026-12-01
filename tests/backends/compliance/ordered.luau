--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.OrderedBackend)
	lest.describe("ordered backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("returns inclusive ranges with ascending keys on tied scores", function()
			-- only run this check if ranges are supported
			local handle = factory()
			local range = handle.range
			if handle.unsupported.range or range == nil then
				return
			end

			local input: { [string]: number } = { z = 1, b = 2, a = 2, high = 3 }
			for key, score in input do
				handle:update(key, function()
					return score
				end)
			end

			-- read the full range and then cap a descending range
			local ascending = range(handle)
			local keys, scores = range(handle, { min = 1, max = 2, limit = 2, descending = true })
			local empty, empty_scores = range(handle, { limit = 0 })

			-- check the order and that only ranked scores came back
			lest.expect(ascending).toEqual({ "z", "a", "b", "high" })
			lest.expect(keys).toEqual({ "a", "b" })
			lest.expect(scores).toEqual({ a = 2, b = 2 })
			lest.expect(empty).toEqual({})
			lest.expect(empty_scores).toEqual({})
		end)
	end)
end

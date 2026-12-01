--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.CounterBackend)
	lest.describe("counter backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("adds against the latest count and preserves it on overflow", function()
			-- start with a missing count
			local handle = factory()
			local missing = handle:get("count")

			-- build the count with signed deltas
			local first = handle:add("count", 1.5)
			local second = handle:add("count", -0.5)
			local zero_delta = handle:add("count", 0)
			handle:update("count", function()
				return 1e308
			end)

			-- check the committed counts and the failed add
			lest.expect(missing).toBe(nil)
			lest.expect(first).toBe(1.5)
			lest.expect(second).toBe(1)
			lest.expect(zero_delta).toBe(1)
			lest.expect(function()
				handle:add("count", 1e308)
			end).toThrow()
			lest.expect(handle:get("count")).toBe(1e308)
		end)
	end)
end

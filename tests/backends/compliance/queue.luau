--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.QueueBackend)
	lest.describe("queue backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("consumes values in order and copies nested items", function()
			-- start with an empty queue
			local handle = factory()
			local input = { job = { id = 1 } }
			local empty_peek = handle:peek("jobs")
			local empty_pop = handle:pop("jobs")

			-- push false and a table then change both copies we can reach
			handle:push("jobs", false)
			handle:push("jobs", input)
			input.job.id = 9
			local size = handle:size("jobs")
			local peeked = handle:peek("jobs")
			local first = handle:pop("jobs")
			local peeked_table = handle:peek("jobs") :: typeof(input)
			peeked_table.job.id = 10
			local second = handle:pop("jobs") :: typeof(input)
			local drained = handle:pop("jobs")

			-- check that peek did not consume or change either item
			lest.expect(empty_peek).toBe(nil)
			lest.expect(empty_pop).toBe(nil)
			lest.expect(size).toBe(2)
			lest.expect(peeked).toBe(false)
			lest.expect(first).toBe(false)
			lest.expect(second.job.id).toBe(1)
			lest.expect(drained).toBe(nil)
			lest.expect(handle:size("jobs")).toBe(0)
		end)
	end)
end

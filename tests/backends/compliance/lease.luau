--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: ({ clock: () -> number }) -> backend.LeaseBackend)
	lest.describe("lease backend compliance", function()
		contract.check(function()
			return factory({
				clock = function()
					return 0
				end,
			}) :: backend.Handle
		end)

		lest.it("expires at the deadline and fences off stale tokens", function()
			-- control time without waiting
			local now = 100
			local handle = factory({
				clock = function()
					return now
				end,
			})

			-- claim the same key twice then wait out the first owner
			local first = assert(handle:acquire("worker", 5))
			local contender = handle:acquire("worker", 5)
			now = 104
			local before_deadline = handle:valid("worker", first)
			now = 105
			local at_deadline = handle:valid("worker", first)
			local second = assert(handle:acquire("worker", 5))
			local stale_renew = handle:renew("worker", first, 10)
			local stale_release = handle:release("worker", first)

			-- check that the old owner cannot touch the new claim
			lest.expect(contender).toBe(nil)
			lest.expect(before_deadline).toBe(true)
			lest.expect(at_deadline).toBe(false)
			lest.expect(first == second).toBe(false)
			lest.expect(stale_renew).toBe(false)
			lest.expect(stale_release).toBe(false)
			lest.expect(handle:valid("worker", second)).toBe(true)
			lest.expect(handle:release("worker", second)).toBe(true)
			lest.expect(handle:valid("worker", second)).toBe(false)
			lest.expect(handle:release("worker", second)).toBe(false)
		end)

		lest.it("renews from the current time without shortening a claim", function()
			-- start with ten seconds
			local now = 0
			local handle = factory({
				clock = function()
					return now
				end,
			})
			local token = assert(handle:acquire("worker", 10))

			-- renew once past the old deadline and once with a shorter ttl
			now = 5
			local extended = handle:renew("worker", token, 10)
			now = 6
			local short = handle:renew("worker", token, 1)

			-- check that the deadline is still fifteen
			lest.expect(extended).toBe(true)
			lest.expect(short).toBe(true)
			now = 14
			lest.expect(handle:valid("worker", token)).toBe(true)
			now = 15
			lest.expect(handle:valid("worker", token)).toBe(false)
			lest.expect(handle:renew("worker", token, 10)).toBe(false)
		end)
	end)
end

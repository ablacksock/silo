--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("lease", function()
	lest.it("uses the acquisition duration after an explicit renewal", function()
		-- start at zero so all deadlines are exact
		local now = 0
		local leases = silo.lease(memory({
			clock = function()
				return now
			end,
		}))
		local first = assert(leases:acquire("worker", 10))

		-- change the duration once then renew with the default
		now = 5
		local explicit = first:renew(15)
		now = 15
		local default = first:renew()
		now = 24
		local still_held = first:valid()
		local contender = leases:acquire("worker", 1)
		now = 25
		local second = assert(leases:acquire("worker", 1))

		-- check that the old handle cannot touch the new lease
		lest.expect(explicit).toBe(true)
		lest.expect(default).toBe(true)
		lest.expect(still_held).toBe(true)
		lest.expect(contender).toBe(nil)
		lest.expect(first:valid()).toBe(false)
		lest.expect(first:renew()).toBe(false)
		lest.expect(first:release()).toBe(false)
		lest.expect(second:valid()).toBe(true)
		lest.expect(second:release()).toBe(true)
	end)

	lest.it("keeps leases separate from keyed data and rejects invalid ttl", function()
		-- use the same key for a lease and a map entry
		local handle = silo.backends.memory()
		local map = silo.map<<string>>(handle)
		local leases = silo.lease(handle)
		map:replace("worker", "data")
		local claim = assert(leases:acquire("worker", 30))

		-- check that an invalid renewal leaves the original lease intact
		lest.expect(function()
			claim:renew(0)
		end).toThrow("lease ttl must be positive")
		lest.expect(function()
			leases:acquire("other", math.huge)
		end).toThrow("lease ttl must be a finite number")
		lest.expect(claim:valid()).toBe(true)

		-- check that only the map entry is erased
		local erased = map:erase("worker")

		lest.expect(erased).toBe(true)
		lest.expect(map:size()).toBe(0)
		lest.expect(claim:valid()).toBe(true)
	end)
end)

return nil

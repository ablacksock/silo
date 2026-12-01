--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.ValueBackend)
	lest.describe("value backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("distinguishes false, a missing value, and a canceled update", function()
			-- start with a missing key
			local handle = factory()
			local missing = handle:get("value")
			local previous: unknown

			-- write false then cancel and erase
			local written = handle:update("value", function()
				return false
			end)
			local canceled = handle:update("value", function(value)
				previous = value
				return nil
			end)
			local persisted = handle:get("value")
			local erased = handle:erase("value")

			-- check false stayed distinct from missing
			lest.expect(missing).toBe(nil)
			lest.expect(written).toBe(false)
			lest.expect(previous).toBe(false)
			lest.expect(canceled).toBe(nil)
			lest.expect(persisted).toBe(false)
			lest.expect(erased).toBe(true)
			lest.expect(handle:get("value")).toBe(nil)
		end)
	end)
end

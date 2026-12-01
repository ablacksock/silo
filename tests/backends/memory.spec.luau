--!strict
local lest = require("@lest")
local silo = require("@silo")
local compliance = require("./compliance")

local memory = silo.backends.memory

compliance.record(memory)
compliance.value(memory)
compliance.map(memory)

lest.describe("memory backend", function()
	lest.it("isolates handles and rejects reentrant and yielding mutations", function()
		-- start with two separate handles
		local handle = memory()
		local other = memory()

		-- seed one handle
		handle:update("a", function()
			return 1
		end)

		-- check that the backend rejects nested writes and yields
		lest.expect(function()
			handle:update("a", function()
				handle:erase("a")
				return 2
			end)
		end).toThrow("reentrant memory backend mutation")

		lest.expect(function()
			handle:update("a", function()
				coroutine.yield()
				return 3
			end)
		end).toThrow("memory backend transforms must not yield")

		lest.expect(handle:get("a")).toBe(1)
		lest.expect(other:get("a")).toBe(nil)

		local updated = handle:update("a", function()
			return 4
		end)

		lest.expect(updated).toBe(4)
	end)
end)

return nil

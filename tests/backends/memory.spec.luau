--!strict
local lest = require("@lest")
local silo = require("@silo")
local compliance = require("./compliance")

local memory = silo.backends.memory

compliance.record(memory)

lest.describe("memory backend", function()
	lest.it("isolates handles and rejects reentrant and yielding mutations", function()
		local handle = memory()
		local other = memory()

		handle:update("a", function()
			return 1
		end)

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

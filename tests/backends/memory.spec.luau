--!strict
local lest = require("@lest")
local silo = require("@silo")
local memory_with_clock = require("@silo/backends/memory")
local compliance = require("./compliance")

local memory = silo.backends.memory

compliance.record(memory)
compliance.value(memory)
compliance.map(memory)
compliance.counter(memory)
compliance.set(memory)
compliance.ordered(memory)
compliance.queue(memory)
compliance.lease(memory_with_clock)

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

	lest.it("guards counter and set writes during a transform", function()
		-- leave both slots empty
		local handle = memory()

		-- try the native mutations from inside an update
		lest.expect(function()
			handle:update("other", function()
				handle:add("count", 1)
				return true
			end)
		end).toThrow("reentrant memory backend mutation")
		lest.expect(function()
			handle:update("other", function()
				handle:insert("set", "member")
				return true
			end)
		end).toThrow("reentrant memory backend mutation")

		-- check that none of those writes got through
		lest.expect(handle:get("count")).toBe(nil)
		lest.expect(handle:members("set")).toEqual({})
		lest.expect(handle:get("other")).toBe(nil)
	end)
end)

return nil

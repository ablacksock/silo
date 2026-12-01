--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("map", function()
	lest.it("distinguishes missing entries from false and enumerates committed values", function()
		-- start with an empty map
		local map = silo.map<<boolean>>(memory())
		local view = map:view("a")
		local missing = view:get()
		local before: unknown

		-- write false and cancel a new entry
		local created = map:update("a", function(value)
			before = value
			return false
		end)
		local replaced = map:replace("b", false)
		local canceled = map:update("c", function()
			return nil
		end)
		local keys = map:keys()
		table.sort(keys)

		-- check reads and enumeration
		lest.expect(missing).toBe(nil)
		lest.expect(before).toBe(nil)
		lest.expect(created).toBe(true)
		lest.expect(replaced).toBe(true)
		lest.expect(canceled).toBe(false)
		lest.expect(view:get()).toBe(false)
		lest.expect(map:has("a")).toBe(true)
		lest.expect(map:has("c")).toBe(false)
		lest.expect(map:size()).toBe(2)
		lest.expect(keys).toEqual({ "a", "b" })
		lest.expect(map:values()).toEqual({ false, false })
		lest.expect(map:entries()).toEqual({ a = false, b = false })
	end)

	lest.it("skips entries which disappear between enumeration and reading", function()
		-- start with a fresh backend
		local handle = memory()
		local map = silo.map(handle)

		-- make a key disappear before its value is read
		map:replace("kept", false)
		map:replace("gone", true)
		handle.keys = function()
			handle:erase("gone")
			return { "gone", "kept" }
		end

		-- check that the missing key is skipped
		lest.expect(map:entries()).toEqual({ kept = false })
		lest.expect(map:values()).toEqual({ false })
	end)

	lest.it("checks enumeration and size support independently when called", function()
		-- disable keys and size on the backend
		local handle = memory()
		handle.unsupported.keys = true
		handle.unsupported.size = true
		local map = silo.map(handle)

		-- write an entry with the basic methods
		map:replace("a", false)

		-- check that only the extra methods fail
		lest.expect(map:has("a")).toBe(true)
		lest.expect(function()
			map:keys()
		end).toThrow("unsupported map backend operation: keys")
		lest.expect(function()
			map:entries()
		end).toThrow("unsupported map backend operation: keys")
		lest.expect(function()
			map:values()
		end).toThrow("unsupported map backend operation: keys")
		lest.expect(function()
			map:size()
		end).toThrow("unsupported map backend operation: size")
	end)

	lest.it("publishes immutable snapshots to links and emits nil when erased", function()
		-- link the map to an event list
		local handle = memory()
		local map = silo.map(handle)
		local view = map:view("a")
		local input = { nested = { count = 1 } }
		local target: { string } = {}
		local disconnect = map:link(target, function(destination: { string }, value, key)
			local label = if value == nil then "erased" else tostring((value :: typeof(input)).nested.count)
			table.insert(destination, key .. "=" .. label)
		end)

		-- write mutate the input then erase
		map:replace("a", input)
		input.nested.count = 2
		local stored = view:get() :: typeof(input)
		local erased = map:erase("a")
		disconnect()
		map:replace("b", input)

		-- check the snapshot and link events
		lest.expect(stored.nested.count).toBe(1)
		lest.expect(table.isfrozen(stored.nested)).toBe(true)
		lest.expect(erased).toBe(true)
		lest.expect(map:has("a")).toBe(false)
		lest.expect(view:get()).toBe(nil)
		lest.expect(target).toEqual({ "a=1", "a=erased" })
	end)
end)

return nil

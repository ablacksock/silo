--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("value", function()
	lest.it("reads a false default without persisting it, then persists reset defaults", function()
		-- start with a missing value
		local handle = memory()
		local value = silo.value(false, handle)
		local view = value:view()
		local keys = assert(handle.keys)
		local initial = view:get()
		local initial_keys = keys(handle)

		-- update reset then erase
		local updated = value:update(function(current)
			return not current
		end)
		local enabled = view:get()
		local reset = value:reset()
		local after_reset = view:get()
		local reset_keys = keys(handle)

		local erased = value:erase()
		local after_erase = view:get()

		-- check what was actually saved
		lest.expect(initial).toBe(false)
		lest.expect(initial_keys).toEqual({})
		lest.expect(updated).toBe(true)
		lest.expect(enabled).toBe(true)
		lest.expect(reset).toBe(true)
		lest.expect(after_reset).toBe(false)
		lest.expect(#reset_keys).toBe(1)
		lest.expect(erased).toBe(true)
		lest.expect(after_erase).toBe(false)
		lest.expect(keys(handle)).toEqual({})
	end)

	lest.it("validates writes and reads against the default and isolates snapshots", function()
		-- start with a nested default
		local handle = memory()
		local value = silo.value({ nested = { count = 1 } }, handle)
		local view = value:view()
		local replacement = { nested = { count = 2 } }

		-- write a value then change the input
		value:replace(replacement)
		replacement.nested.count = 3
		local committed = view:get()

		-- check the snapshot and reject a bad write
		lest.expect(committed.nested.count).toBe(2)
		lest.expect(table.isfrozen(committed.nested)).toBe(true)
		lest.expect(function()
			value:update(function(data)
				(data :: any).nested.count = "bad"
				return data
			end)
		end).toThrow("invalid value at value.nested.count")

		local keys = assert(handle.keys)
		handle:update(keys(handle)[1], function()
			return false
		end)

		lest.expect(function()
			view:refresh()
		end).toThrow("invalid value at value")
		lest.expect(view:get()).toBe(committed)
	end)

	lest.it("notifies local links only on successful commits and supports disconnecting", function()
		-- link the value to an event list
		local value = silo.value(false, memory())
		local target: { string } = {}
		local disconnect = value:link(target, function(destination: { string }, data)
			table.insert(destination, tostring(data))
		end)

		-- read write cancel and erase
		value:view():get()
		value:replace(true)
		local canceled = value:update(function()
			return nil
		end)
		value:erase()
		disconnect()
		value:reset()

		-- check what the link saw
		lest.expect(canceled).toBe(false)
		lest.expect(target).toEqual({ "true", "nil" })
	end)
end)

return nil

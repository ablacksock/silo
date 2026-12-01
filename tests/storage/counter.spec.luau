--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("counter", function()
	lest.it("uses the latest persisted count even with two cached views", function()
		-- give two counters a view of the same slot
		local handle = memory()
		local left = silo.counter(handle)
		local right = silo.counter(handle)
		local left_view = left:view()
		local right_view = right:view()
		local initial_left = left_view:get()
		local initial_right = right_view:get()

		-- add from both counters before refreshing
		local first = left:add(5)
		local second = right:add(2.5)
		local third = left:subtract(1.5)
		right_view:refresh()

		-- check that the old cache did not overwrite a count
		lest.expect(initial_left).toBe(0)
		lest.expect(initial_right).toBe(0)
		lest.expect(first).toBe(5)
		lest.expect(second).toBe(7.5)
		lest.expect(third).toBe(6)
		lest.expect(right_view:get()).toBe(6)
	end)

	lest.it("publishes committed counts and distinguishes reset from erase", function()
		-- listen from a view and a linked target
		local counter = silo.counter(memory())
		local view = counter:view()
		local observed: { number } = {}
		local linked: { string } = {}
		counter:observe(function()
			table.insert(observed, view:get())
		end)
		local disconnect = counter:link(linked, function(target, value)
			table.insert(target, tostring(value))
		end)

		-- write reset erase and then disconnect
		counter:add(3)
		counter:reset()
		counter:erase()
		disconnect()
		counter:add(1)

		-- check the view and the erase payload
		lest.expect(observed).toEqual({ 3, 0, 0, 1 })
		lest.expect(linked).toEqual({ "3", "0", "nil" })
	end)

	lest.it("rejects nonfinite amounts and unsupported adds", function()
		-- start with a stored count
		local handle = memory()
		local counter = silo.counter(handle)
		counter:add(2)

		-- check that invalid input never changes the count
		lest.expect(function()
			counter:add(math.sqrt(-1))
		end).toThrow("counter amount must be a finite number")
		lest.expect(function()
			counter:subtract(math.huge)
		end).toThrow("counter amount must be a finite number")
		lest.expect(counter:view():get()).toBe(2)

		handle.unsupported.add = true

		-- check that the backend needs an atomic add
		lest.expect(function()
			silo.counter(handle)
		end).toThrow("unsupported counter backend operation: add")
	end)
end)

return nil

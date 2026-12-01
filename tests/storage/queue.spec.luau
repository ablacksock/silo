--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("queue", function()
	lest.it("erases every queued value and accepts new items after erase", function()
		-- fill a queue with two items
		local queue = silo.queue<<boolean>>(memory())
		queue:push(false)
		queue:push(true)

		-- erase the queue then reuse it
		local erased = queue:erase()
		local size = queue:size()
		local empty = queue:peek()
		local erased_again = queue:erase()
		queue:push(false)
		local next_item = queue:pop()

		-- check the empty queue and the new item
		lest.expect(erased).toBe(true)
		lest.expect(size).toBe(0)
		lest.expect(empty).toBe(nil)
		lest.expect(erased_again).toBe(false)
		lest.expect(next_item).toBe(false)
	end)

	lest.it("rejects nil and requires a backend that can pop", function()
		-- use a complete backend to test nil first
		local handle = memory()
		local queue = silo.queue(handle)

		-- check that nil cannot look like an empty queue item
		lest.expect(function()
			queue:push(nil)
		end).toThrow("queue value cannot be nil")
		lest.expect(queue:size()).toBe(0)

		handle.unsupported.pop = true

		-- check that a queue requires atomic consumption
		lest.expect(function()
			silo.queue(handle)
		end).toThrow("unsupported queue backend operation: pop")
	end)
end)

return nil

--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("ordered", function()
	lest.it("keeps views and range scores in sync after committed writes", function()
		-- make a view before the score exists
		local ordered = silo.ordered(memory())
		local view = ordered:view("a")
		local missing = view:get()

		-- write scores then change one and cancel another
		ordered:replace("b", 3)
		ordered:update("a", function(score)
			return (score or 0) + 4
		end)
		local canceled = ordered:update("a", function()
			return nil
		end)
		local keys, scores = ordered:range({ descending = true })

		-- check the view and both parts of the range
		lest.expect(missing).toBe(nil)
		lest.expect(canceled).toBe(false)
		lest.expect(view:get()).toBe(4)
		lest.expect(keys).toEqual({ "a", "b" })
		lest.expect(scores).toEqual({ a = 4, b = 3 })
		lest.expect(ordered:size()).toBe(2)

		ordered:erase("a")

		lest.expect(view:get()).toBe(nil)
		lest.expect(ordered:size()).toBe(1)
	end)

	lest.it("rejects nonfinite scores and invalid bounds", function()
		-- keep a valid score to check after a failed write
		local ordered = silo.ordered(memory())
		ordered:replace("a", 3)

		-- check that invalid scores and ranges fail
		lest.expect(function()
			ordered:replace("a", math.huge)
		end).toThrow("ordered score must be a finite number")
		lest.expect(function()
			ordered:range({ min = 5, max = 1 })
		end).toThrow("range min must not exceed max")
		lest.expect(function()
			ordered:range({ limit = 1.5 })
		end).toThrow("range limit must be a nonnegative integer")
		lest.expect(ordered:view("a"):get()).toBe(3)
	end)

	lest.it("checks range and size support only when called", function()
		-- make an ordered store without ranking or counting
		local handle = memory()
		handle.unsupported.range = true
		handle.unsupported.size = true
		local ordered = silo.ordered(handle)

		ordered:replace("a", 4)

		-- check that keyed operations still work
		lest.expect(ordered:view("a"):get()).toBe(4)
		lest.expect(function()
			ordered:range()
		end).toThrow("unsupported ordered backend operation: range")
		lest.expect(function()
			ordered:size()
		end).toThrow("unsupported ordered backend operation: size")
	end)
end)

return nil

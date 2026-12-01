--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("set", function()
	lest.it("isolates member lists and erases the whole set", function()
		-- start with one string and one number
		local set = silo.set(memory())
		set:add("1")
		set:add(1)

		-- change the list we got back then erase the set
		local listed = set:members()
		table.clear(listed)
		local size = set:size()
		local has_string = set:has("1")
		local has_number = set:has(1)
		local erased = set:erase()

		-- check that editing the list did not touch the set
		lest.expect(size).toBe(2)
		lest.expect(has_string).toBe(true)
		lest.expect(has_number).toBe(true)
		lest.expect(erased).toBe(true)
		lest.expect(set:members()).toEqual({})
		lest.expect(set:size()).toBe(0)
		lest.expect(set:erase()).toBe(false)
	end)

	lest.it("rejects invalid members and unsupported backends", function()
		-- use a backend with all set methods at first
		local handle = memory()
		local set = silo.set(handle)

		-- check that nan cannot become a member
		lest.expect(function()
			set:add(math.sqrt(-1))
		end).toThrow("set member must be a finite number")
		lest.expect(set:size()).toBe(0)

		handle.unsupported.insert = true

		-- check that the set needs an insert method
		lest.expect(function()
			silo.set(handle)
		end).toThrow("unsupported set backend operation: insert")
	end)
end)

return nil

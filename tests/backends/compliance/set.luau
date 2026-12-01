--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.SetBackend)
	lest.describe("set backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("tracks membership changes without mixing numbers and strings", function()
			-- start with an empty set
			local handle = factory()
			local initially_missing = handle:has("set", 1)
			local empty = handle:size("set")

			-- add both kinds of member then remove one
			local first = handle:insert("set", 1)
			local duplicate = handle:insert("set", 1)
			local string_member = handle:insert("set", "1")
			local count = handle:size("set")
			local removed = handle:remove("set", 1)
			local missing = handle:remove("set", 1)

			-- check what changed and what stayed
			lest.expect(initially_missing).toBe(false)
			lest.expect(empty).toBe(0)
			lest.expect(first).toBe(true)
			lest.expect(duplicate).toBe(false)
			lest.expect(string_member).toBe(true)
			lest.expect(count).toBe(2)
			lest.expect(removed).toBe(true)
			lest.expect(missing).toBe(false)
			lest.expect(handle:has("set", 1)).toBe(false)
			lest.expect(handle:members("set")).toEqual({ "1" })
			lest.expect(handle:erase("set")).toBe(true)
			lest.expect(handle:size("set")).toBe(0)
		end)
	end)
end

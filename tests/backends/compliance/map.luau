--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.MapBackend)
	lest.describe("map backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("enumerates committed keys without leaking backend state", function()
			-- only run this check if keys is supported
			local handle = factory()
			local keys = handle.keys
			if handle.unsupported.keys or keys == nil then
				return
			end

			-- write entries and change the returned key list
			handle:update("a", function()
				return false
			end)
			handle:update("b", function()
				return 1
			end)

			local listed = keys(handle)
			table.sort(listed)
			local expected = table.clone(listed)
			table.clear(listed)

			handle:erase("a")
			handle:update("c", function()
				return nil
			end)

			-- check that the backend still tracks its own keys
			lest.expect(expected).toEqual({ "a", "b" })
			lest.expect(keys(handle)).toEqual({ "b" })
		end)

		lest.it("counts entries rather than commits", function()
			-- only run this check if size is supported
			local handle = factory()
			local size = handle.size
			if handle.unsupported.size or size == nil then
				return
			end

			-- write cancel and erase entries
			local empty = size(handle)
			handle:update("a", function()
				return { nested = { count = 1 } }
			end)
			handle:update("a", function(previous)
				(previous :: any).nested.count = 9
				return nil
			end)
			handle:update("b", function()
				return false
			end)

			local written = size(handle)
			local a = handle:get("a") :: any
			handle:erase("b")

			-- check counts and the canceled mutation
			lest.expect(empty).toBe(0)
			lest.expect(written).toBe(2)
			lest.expect(a.nested.count).toBe(1)
			lest.expect(size(handle)).toBe(1)
		end)
	end)
end

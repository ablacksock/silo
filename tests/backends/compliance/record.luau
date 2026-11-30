--!strict
local lest = require("@lest")
local backend = require("@silo/backend")
local contract = require("./contract")

return function(factory: () -> backend.RecordBackend)
	lest.describe("record backend compliance", function()
		contract.check(function()
			return factory() :: backend.Handle
		end)

		lest.it("reads, updates, cancels and erases against the latest state", function()
			-- start with a fresh backend
			local handle = factory()

			-- write update cancel and erase one key
			local missing = handle:get("a")
			local before_create: unknown
			local before_update: unknown
			local created = handle:update("a", function(previous)
				before_create = previous
				return false
			end)
			local updated = handle:update("a", function(previous)
				before_update = previous
				return 1
			end)
			local canceled = handle:update("a", function()
				return nil
			end)
			local stored = handle:get("a")
			local erased = handle:erase("a")
			local erased_again = handle:erase("a")

			-- check what each operation saw
			lest.expect(missing).toBe(nil)
			lest.expect(before_create).toBe(nil)
			lest.expect(created).toBe(false)
			lest.expect(before_update).toBe(false)
			lest.expect(updated).toBe(1)
			lest.expect(canceled).toBe(nil)
			lest.expect(stored).toBe(1)
			lest.expect(erased).toBe(true)
			lest.expect(erased_again).toBe(false)
			lest.expect(handle:get("a")).toBe(nil)
		end)

		lest.it("isolates values before committing and after returning them", function()
			-- use a nested table to catch shallow copies
			local handle = factory()
			local input = { nested = { coins = 1 } }
			local before_cancel: number?

			-- change each table we can get hold of
			local result = handle:update("a", function()
				return input
			end) :: typeof(input)

			input.nested.coins = 2
			result.nested.coins = 3

			local read = handle:get("a") :: typeof(input)
			read.nested.coins = 4

			handle:update("a", function(previous)
				local value = previous :: typeof(input)
				before_cancel = value.nested.coins
				value.nested.coins = 5
				return nil
			end)

			-- check the stored value stayed put
			lest.expect(before_cancel).toBe(1)
			lest.expect((handle:get("a") :: typeof(input)).nested.coins).toBe(1)
		end)

		lest.it("commits all transaction keys or leaves them all unchanged", function()
			-- only run this check if transactions are supported
			local handle = factory()
			if handle.unsupported.tx then
				return
			end
			local tx = assert(handle.tx)
			local keys = { "b", "a" }
			local before_first: unknown
			local before_second: unknown

			-- seed one key then write both
			handle:update("a", function()
				return 10
			end)

			local committed = assert(tx(handle, keys, function(values)
				before_first = values[1]
				before_second = values[2]
				return { 15, 5 }
			end))
			local canceled = tx(handle, keys, function()
				return { 25 }
			end)

			-- check the commit and failed attempts
			lest.expect(before_first).toBe(nil)
			lest.expect(before_second).toBe(10)
			lest.expect(committed[1]).toBe(15)
			lest.expect(committed[2]).toBe(5)
			lest.expect(canceled).toBe(nil)
			lest.expect(function()
				tx(handle, keys, function()
					error("transaction failed")
				end)
			end).toThrow("transaction failed")

			lest.expect(handle:get("b")).toBe(15)
			lest.expect(handle:get("a")).toBe(5)
		end)
	end)
end

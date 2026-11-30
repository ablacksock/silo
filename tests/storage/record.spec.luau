--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory
local default = { coins = 0, stats = { level = 1 } }

lest.describe("record", function()
	lest.it("shares its constructor with store and migrates legacy data before validation", function()
		-- set up a migration for the old data
		local handle = memory()
		local schema = silo.schema(default):migration(function(old)
			return { coins = (old :: any).gold, stats = { level = 1 } }
		end)

		handle:update("player", function()
			return { gold = 25 }
		end)

		-- read the old value and write it back
		local record = silo.record(schema, handle)
		local other = silo.store(schema, handle)
		local migrated_coins = record:view("player"):get().coins
		local updated = record:update("player", function(value)
			value.coins += 1
			return value
		end)

		-- check the alias and saved version
		lest.expect(silo.store).toBe(silo.record)
		lest.expect(migrated_coins).toBe(25)
		lest.expect(updated).toBe(true)
		lest.expect(other:view("player"):get().coins).toBe(26)
		lest.expect((handle:get("player") :: any).version).toBe(1)
	end)

	lest.it("preserves extra fields by default and rejects them in strict shapes", function()
		-- use both schemas on the same backend
		local handle = memory()
		local permissive = silo.record(silo.schema(default), handle)
		local strict = silo.record(silo.schema(default, { strict = true }), handle)

		-- seed an extra nested field
		handle:update("player", function()
			return { coins = 4, stats = { level = 2, xp = 10 } }
		end)

		-- check what each schema accepts
		lest.expect((permissive:view("player"):get().stats :: any).xp).toBe(10)
		lest.expect(function()
			strict:view("player"):get()
		end).toThrow("unexpected record field at record.stats.xp")
	end)

	lest.it("keeps the previous view when reads or transform validation fail", function()
		-- cache a view before forcing any errors
		local handle = memory()
		local record = silo.record(silo.schema(default), handle)
		local view = record:view("player")
		local before = view:get()
		local original_get = handle.get

		-- make the backend read fail
		handle.get = function(_: silo.ValueBackend, _: string): unknown
			error("read unavailable")
		end

		-- check that the cached view survives
		lest.expect(function()
			view:refresh()
		end).toThrow("read unavailable")
		lest.expect(view:get()).toBe(before)

		handle.get = original_get

		lest.expect(function()
			record:update("player", function(value)
				(value :: any).stats.level = "bad"
				return value
			end)
		end).toThrow("invalid record at record.stats.level")

		lest.expect(handle:get("player")).toBe(nil)
		lest.expect(view:get()).toBe(before)
	end)

	lest.it("persists reset defaults, erases stored state, and notifies links after commit", function()
		-- link records on separate backends
		local handle = memory()
		local record = silo.record(silo.schema(default), handle)
		local target = silo.record(silo.schema(default), memory())
		local view = record:view("player")
		local events = {}

		local disconnect = record:link(target, function(destination: silo.Record<typeof(default)>, value, key)
			table.insert(events, if value then value.coins else "erase")

			if value then
				destination:update(key, function()
					return value
				end)
			else
				destination:erase(key)
			end
		end)
		local initial_events = #events

		-- update reset and erase the source
		local updated = record:update("player", function(value)
			value.coins = 10
			return value
		end)
		local linked_coins = target:view("player"):get().coins
		local reset = record:reset("player")
		local reset_value = handle:get("player") :: any
		local erased = record:erase("player")
		local erased_again = record:erase("player")

		-- check what got saved and what the link saw
		lest.expect(initial_events).toBe(0)
		lest.expect(updated).toBe(true)
		lest.expect(linked_coins).toBe(10)
		lest.expect(reset).toBe(true)
		lest.expect(reset_value.data.coins).toBe(0)
		lest.expect(erased).toBe(true)
		lest.expect(erased_again).toBe(false)
		lest.expect(handle:get("player")).toBe(nil)
		lest.expect(view:get().coins).toBe(0)
		lest.expect(events).toEqual({ 10, 0, "erase" })

		disconnect()
		disconnect()
		record:reset("player")

		lest.expect(#events).toBe(3)
	end)

	lest.it("publishes all transaction views before observers run and cancels atomically", function()
		-- watch both views from each callback
		local record = silo.record(silo.schema(default), memory())
		local left = record:view("left")
		local right = record:view("right")
		local keys = { "right", "left" }
		local seen = {}

		record:observe(function(_, key)
			table.insert(seen, { key, left:get().coins, right:get().coins })
		end)

		-- commit both keys then try to cancel
		local committed = record:tx(keys, function(first, second)
			first.coins = 5
			second.coins = 10
			return first, second
		end)
		local canceled = record:tx(keys, function(first)
			first.coins = 15
			return first, nil
		end)

		-- check commit order and rejected writes
		lest.expect(committed).toBe(true)
		lest.expect(canceled).toBe(false)
		lest.expect(function()
			record:tx(keys, function(first, second)
				first.coins = 20
				(second :: any).coins = "bad"
				return first, second
			end)
		end).toThrow("invalid record at record.coins")

		left:refresh()
		right:refresh()

		lest.expect(left:get().coins).toBe(10)
		lest.expect(right:get().coins).toBe(5)
		lest.expect(seen).toEqual({ { "right", 10, 5 }, { "left", 10, 5 } })
	end)

	lest.it("requires backend read, update, and erase support", function()
		-- try each required backend method
		for _, operation in { "get", "update", "erase" } do
			local handle = memory()
			-- disable one method
			handle.unsupported[operation] = true

			-- check that record creation fails
			lest.expect(function()
				silo.record(silo.schema(default), handle)
			end).toThrow(`unsupported record backend operation: {operation}`)
		end
	end)

	lest.it("rejects unsupported transactions and invalid key lists before invoking callbacks", function()
		-- count every call to the transform
		local handle = memory()
		local record = silo.record(silo.schema(default), handle)
		local calls = 0

		local function transform()
			calls += 1
			return nil
		end

		-- check that bad keys never reach the callback
		lest.expect(function()
			record:tx({}, transform)
		end).toThrow("transaction requires at least one key")
		lest.expect(function()
			record:tx({ "a", "a" }, transform)
		end).toThrow("duplicate transaction key")

		handle.unsupported.tx = true

		lest.expect(function()
			record:tx({ "a" }, transform)
		end).toThrow("unsupported record backend operation: tx")
		lest.expect(calls).toBe(0)
	end)
end)

return nil

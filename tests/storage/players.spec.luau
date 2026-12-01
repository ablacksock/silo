--!strict
local lest = require("@lest")
local silo = require("@silo")
local new_players = require("../../src/storage/players")
local serdes = require("../../src/backends/roblox/shared/serdes")

local function setup()
	local now = 0
	local next_token = 0
	local runtime = {
		now = function()
			return now
		end,
		token = function()
			next_token += 1
			return tostring(next_token)
		end,
	}

	local backend = silo.backends.memory()
	local schema = silo.schema({ coins = 0 })
	local first = new_players(schema, backend, runtime, { ttl = 10 })
	local second = new_players(schema, backend, runtime, { ttl = 10 })

	return first, second, backend, function(time: number)
		now = time
	end
end

lest.describe("players", function()
	lest.it("persists updates and fences expired sessions across handles", function()
		local first, second, _, set_time = setup()
		local session = assert(first:open(42))
		local blocked = second:open(42)
		local saved = session:update(function(data)
			data.coins += 5
			return data
		end)

		set_time(10)
		local takeover = assert(second:open(42))
		local called = false
		local stale_write = session:update(function(data)
			called = true
			return data
		end)
		local stale_close = session:close()
		local stale_renewal = session:renew()

		lest.expect(blocked).toBe(nil)
		lest.expect(saved).toBe(true)
		lest.expect(stale_write).toBe(false)
		lest.expect(stale_close).toBe(false)
		lest.expect(stale_renewal).toBe(false)
		lest.expect(called).toBe(false)
		lest.expect(session:get()).toBe(nil)
		lest.expect(assert(takeover:get()).coins).toBe(5)
	end)

	lest.it("renews idle sessions and reopens closed sessions without losing data", function()
		local first, second, handle, set_time = setup()
		local session = assert(first:open(-1))
		assert(session:update(function()
			return { coins = 12 }
		end))

		set_time(8)
		local renewed = session:renew()
		set_time(12)
		local blocked = second:open(-1)
		local closed = session:close()
		local reopened = assert(second:open(-1))

		-- the stored fields stay addressable in the datastore explorer
		local physical: any = serdes.pack(handle:get("-1"))

		lest.expect(renewed).toBe(true)
		lest.expect(blocked).toBe(nil)
		lest.expect(closed).toBe(true)
		lest.expect(session:get()).toBe(nil)
		lest.expect(assert(reopened:get()).coins).toBe(12)
		lest.expect(physical.value.data.coins).toBe(12)
	end)

	lest.it("validates before saving and preserves the last committed value", function()
		local first = setup()
		local session = assert(first:open(42))
		local canceled = session:update(function(data)
			data.coins = 10
			return nil
		end)

		lest.expect(function()
			session:update(function()
				return { coins = "invalid" :: any }
			end)
		end).toThrow()
		lest.expect(canceled).toBe(false)
		lest.expect(assert(session:get()).coins).toBe(0)
	end)
end)

return nil

--!strict
local lest = require("@lest")
local silo = require("@silo")

local memory = silo.backends.memory

lest.describe("local subscriptions", function()
	lest.it("delivers nested writes immediately and skips disconnected listeners", function()
		-- set up listeners that can change the list during delivery
		local map = silo.map<<boolean>>(memory())
		local seen: { string } = {}
		local disconnect = function()
		end

		map:observe(function(_, key)
			table.insert(seen, "first " .. key)
			if key == "outer" then
				disconnect()
				map:observe(function(_, nested_key)
					table.insert(seen, "late " .. nested_key)
				end)
				map:replace("inner", true)
			end
		end)
		disconnect = map:observe(function(_, key)
			table.insert(seen, "removed " .. key)
		end)
		map:observe(function(_, key)
			table.insert(seen, "last " .. key)
		end)

		-- let the outer write trigger the inner write
		local committed = map:replace("outer", true)

		-- check the nested order and when the new listener starts
		lest.expect(committed).toBe(true)
		lest.expect(seen).toEqual({ "first outer", "first inner", "last inner", "late inner", "last outer" })
	end)

	lest.it("isolates a failed link and still updates a leaderboard", function()
		-- link a player record to a target that fails and then to ordered storage
		local players = silo.record(silo.schema({ rating = 0 }), memory())
		local leaderboard = silo.ordered(memory())
		local failure = setmetatable({}, {
			__tostring = function()
				error("formatting the error also fails")
			end,
		})
		players:link({}, function()
			error(failure)
		end)
		players:link(leaderboard, function(target: silo.Ordered, source, key)
			if source == nil then
				target:erase(key)
			else
				target:replace(key, source.rating)
			end
		end)

		-- commit a rating and then erase the player
		local updated = players:update("player", function(source)
			source.rating = 500
			return source
		end)
		local keys, scores = leaderboard:range()
		local erased = players:erase("player")

		-- check the source results and the surviving link
		lest.expect(updated).toBe(true)
		lest.expect(keys).toEqual({ "player" })
		lest.expect(scores).toEqual({ player = 500 })
		lest.expect(erased).toBe(true)
		lest.expect(leaderboard:size()).toBe(0)
	end)
end)

return nil

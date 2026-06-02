--!strict

const silo = require("@silo")

-- transactions let you make atomic changes to stored data. there are two main forms:
-- 1) single-key atomic callback `store:update(key, (data) -> data?)`
-- 2) multi-key atomic transactions `store:tx({ key1, key2 }, (data1, data2) -> (data1?, data2?)`
-- both forms use the same commit semantics: return `nil` to abort, and return data to commit

-- best practices for both forms:
-- 1) keep it deterministic
-- 2) avoid side effects (network calls, expensive work) inside callbacks
-- 2) validate conditions early and return `nil` to avoid unnecessary work

const schema = silo.schema {
	coins = 60,
	gems = 0,
    is_premium = false,
}

type data = typeof(schema.default)

const store = silo.store(schema, silo.backends.temporary("player_data"))

-- single-key atomic update
-- use this when you only need to change one key
-- the callback receives the current value and returns the new value
-- follows commit semantics

store:update("player1", function(data: data)
	-- guard checks should return nil to abort safely
	if data.coins < 10 then
		return nil -- not enough coins; abort
	end

	data.coins -= 10
    data.is_premium = true
	return data -- commit change
end)

-- multi-key atomic transaction
-- use this to atomically update multiple keys
-- the callback receives each key's data in the same order as the keys array

store:tx({ "player1", "player2" }, function(player1: data, player2: data)
	-- transfer 50 coins from player2 to player1

    if not player2.is_premium then
        -- tax for non-premium players
        player2.coins -= 10
    end

	if player2.coins < 50 then
		return nil -- not enough funds; abort transaction
	end

	player2.coins -= 50
	player1.coins += 50
	return player1, player2
end)

-- how multi-key transactions work:
-- the system uses a write-ahead log to ensure either all keys commit or none do
-- if the WAL is committed but the data is not, whenever a reader requests the
-- data, the WAL will be resolved

-- failure modes and retries
-- conflict retry:
-- |  if a concurrent writer modifies the same keys, the backend may call your
-- |  callback again with the latest state
-- permanent failure:
-- |  if you depend on external systems (such as databases or web services), they may fail
-- |  and if they fail, return `nil` to abort the transaction to avoid partial updates


-- observers
-- they fire for keys changed locally (will not update for remote changes)
-- use them to update UI or local state
store:observe(function(key, data)
	print(`[observe] {key} -> coins={data.coins}, gems={data.gems}`)
end)

-- views
-- cached local access to a single key
local view = store:view("player1")
print(view:get()) -- returns cached value (will refresh if needed)
view:refresh() -- fetches from backend and updates cache

-- real world example
local function transfer_coins(from_key: string, to_key: string, amount: number)
	return store:tx({ from_key, to_key }, function(from: data, to: data)
		if from.coins < amount then
			return nil -- abort because of insufficient funds
		end

		from.coins -= amount
		to.coins += amount
		return from, to
	end)
end

local ok = transfer_coins("player1", "player2", 100)
if not ok then
    print("failed to transfer coins")
end

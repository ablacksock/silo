--!strict

local silo = require("@silo")

-- a `schema` defines the shape of stored data and any migrations needed to upgrade older versions to the current layout
-- Create a schema with `silo.schema(defaults)` where `defaults` is a value describing the initial layout

-- create a simple schema
const coins_schema = silo.schema(0)

-- define a player data schema
local player_data_schema = silo.schema {
    gems = 0,
    is_premium = false,
}

type data = typeof(player_data_schema.default)

-- migrations
-- use `schema:migration(function(data) ... end)` to register a migration
-- migrations run in the order they were added, and each migration receives the data as it was left by the previous migration
-- each migration MUST return the updated data.

-- migrations should be deterministic for safety
-- avoid side effects inside migrations
-- keep migrations small and reversible as much as possible

player_data_schema:migration(function(player_data: data)
    -- add a new field with a default value
    player_data.daily_bonus_claimed = false
    return player_data
end)

coins_schema:migration(function(coins)
    return coins + 100
end)

-- when data is read from the backend, `silo` will detect the stored migration
-- version and run missing migrations so the caller always sees the newest layout

-- example: renaming a field
player_data_schema:migration(function(data: data)
    data.super_coins = data.gems
    return data
end)

--!strict
local datastore = require("@self/datastore/adapter")
local ordered = require("@self/ordered")
local memorystore = require("@self/memorystore/adapter")

-- only the open functions touch roblox services so silo can still load in native luau
return {
	datastore = datastore.open,
	ordered = ordered.open,
	memorystore = memorystore.open,
}

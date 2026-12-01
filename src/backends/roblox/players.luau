--!strict
local types = require("../../types")
local players = require("../../storage/players")
local datastore = require("./datastore/adapter")
local native = require("./shared/native")

return function<T>(name: string, schema: types.Schema<T>, options: players.Options?): players.Players<T>
	return players(schema, datastore.open(name), native.environment(), options)
end

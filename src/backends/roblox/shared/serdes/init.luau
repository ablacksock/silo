--!strict
local codecs = require("@self/datatypes")

export type Payload = {
	value: unknown,
}

local tag = "__silo_type"

local function encode(value: any, active: { [any]: boolean }): unknown
	local kind = typeof(value)
	if kind == "nil" or kind == "number" or kind == "string" or kind == "boolean" then
		return value
	end

	assert(not active[value], "roblox storage requires acyclic values")
	active[value] = true

	local result: unknown
	if kind == "table" then
		assert(getmetatable(value) == nil, "roblox storage requires plain tables")

		local fields = {}
		for key, item in next, value do
			fields[key] = encode(item, active)
		end

		-- escape user tables with this key inside encoded values
		result = if fields[tag] ~= nil then { [tag] = "table", data = fields } else fields
	else
		-- live references and opaque engine state have no durable representation
		local codec = assert(codecs[kind], `silo cannot store roblox datatype {kind}`)
		result = { [tag] = kind, data = encode(codec.encode(value), active) }
	end

	active[value] = nil
	return result
end

local function decode(value: any): unknown
	if type(value) ~= "table" then
		return value
	end

	local kind = value[tag]
	if kind ~= nil and kind ~= "table" then
		local codec = assert(codecs[kind], `unknown stored roblox datatype {tostring(kind)}`)
		return codec.decode(decode(value.data))
	end

	local fields = {}
	local source = if kind == "table" then value.data else value
	for key, item in next, source do
		fields[key] = decode(item)
	end
	return fields
end

local function pack(value: unknown): Payload
	return { value = encode(value, {}) }
end

local function unpack_value(payload: Payload?): unknown
	return if payload == nil then nil else decode(payload.value)
end

return {
	pack = pack,
	unpack = unpack_value,
}

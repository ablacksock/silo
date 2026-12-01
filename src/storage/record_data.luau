--!strict
local schema_module = require("./schema")
local snapshot = require("../util/snapshot")

local function unpack_stored(raw: unknown, current_version: number): (unknown, number)
	if type(raw) ~= "table" then
		return raw, 0
	end

	local fields = raw :: { [string]: unknown }
	if rawget(fields, "__envelope") ~= true then
		return raw, 0
	end

	assert(rawget(fields, "lock") == nil, "record has a legacy transaction lock")

	local version = rawget(fields, "version")
	assert(
		type(version) == "number" and version >= 0 and math.isfinite(version) and version % 1 == 0,
		"invalid record schema version"
	)

	local data = rawget(fields, "data")
	assert(data ~= nil, "record envelope is missing data")
	assert(version <= current_version, "record data uses a newer schema version")
	return data, version
end

local function encode<T>(schema: schema_module.Schema<T>, value: T)
	return {
		__envelope = true,
		version = #schema.migrations,
		data = schema_module.validate(schema, value),
	}
end

local function decode<T>(schema: schema_module.Schema<T>, raw: unknown): T
	if raw == nil then
		return snapshot.copy(schema.default)
	end

	local stored, version = unpack_stored(raw, #schema.migrations)
	local value = snapshot.copy(stored) :: T

	for index = version + 1, #schema.migrations do
		value = schema.migrations[index](value)
		assert(value ~= nil, `migration {index} did not return a value`)
	end

	return schema_module.validate(schema, value)
end

return {
	unpack = unpack_stored,
	encode = encode,
	decode = decode,
}

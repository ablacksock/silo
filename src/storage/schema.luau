--!strict
local snapshot = require("../util/snapshot")
local types = require("../types")

export type Options = types.SchemaOptions
export type Migration<T> = types.Migration<T>
export type Schema<T> = types.Schema<T>

local function validate_shape(default: any, value: any, strict: boolean, path: string, active: { [any]: boolean })
	if typeof(default) ~= typeof(value) then
		local storage = string.match(path, "^[^.]+")
		error(`invalid {storage} at {path}: expected {typeof(default)}, got {typeof(value)}`)
	end

	if type(default) ~= "table" then
		return
	end

	assert(not active[default], `cyclic schema default at {path}`)
	active[default] = true

	for key, expected in default do
		validate_shape(expected, rawget(value, key), strict, `{path}.{key}`, active)
	end

	if strict and next(default) ~= nil then
		for key in next, value do
			assert(default[key] ~= nil, `unexpected record field at {path}.{key}`)
		end
	end

	active[default] = nil
end

local function freeze_default<T>(default: T, path: string): T
	assert(default ~= nil, `{path} default cannot be nil`)
	local frozen = snapshot.frozen(default :: T)
	validate_shape(frozen, frozen, false, path, {})
	return frozen
end

local function validate_value<T>(default: T, value: unknown): T
	validate_shape(default, value, false, "value", {})
	return value :: T
end

local function new<T>(default: T, options: Options?): Schema<T>
	assert(default ~= nil, "schema default cannot be nil")

	local migrations: { Migration<T> } = {}
	local schema: Schema<T> = {
		_strict = if options ~= nil then options.strict == true else false,

		default = freeze_default(default, "record"),
		migrations = migrations,
		migration = function(self, transform)
			assert(not table.isfrozen(migrations), "cannot modify schema after it is in use")
			table.insert(migrations, transform)
			return self
		end,
	}

	table.freeze(schema)
	return schema
end

return {
	new = new,
	freeze_default = freeze_default,
	validate_value = validate_value,
	validate = function<T>(schema: Schema<T>, value: unknown): T
		validate_shape(schema.default, value, schema._strict, "record", {})
		return value :: T
	end,
}

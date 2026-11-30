--!strict
local snapshot = require("../snapshot")

export type Options = { strict: boolean? }

export type Migration<T> = (data: T) -> T
export type Schema<T> = {
	read default: T,
	read _strict: boolean,
	read migrations: { Migration<T> },
	read migration: (self: Schema<T>, transform: Migration<T>) -> Schema<T>,
}

local function validate_shape(default: any, value: any, strict: boolean, path: string, active: { [any]: boolean })
	assert(
		typeof(default) == typeof(value),
		`invalid record at {path}: expected {typeof(default)}, got {typeof(value)}`
	)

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

local function new<T>(default: T, options: Options?): Schema<T>
	assert(default ~= nil, "schema default cannot be nil")

	local migrations: { Migration<T> } = {}
	local schema: Schema<T> = {
		_strict = if options ~= nil then options.strict == true else false,

		default = snapshot.frozen(default),
		migrations = migrations,
		migration = function(self, transform)
			assert(not table.isfrozen(migrations), "cannot modify schema after it is in use")
			table.insert(migrations, transform)
			return self
		end,
	}

	validate_shape(schema.default, schema.default, false, "record", {})

	table.freeze(schema)
	return schema
end

return {
	new = new,
	validate = function<T>(schema: Schema<T>, value: unknown): T
		validate_shape(schema.default, value, schema._strict, "record", {})
		return value :: T
	end,
}

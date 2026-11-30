--!strict
local operations = {
	get = true,
	update = true,
	erase = true,
	tx = true,
}

export type Operation = keyof<typeof(operations)>
export type Unsupported = { [string]: boolean? }
export type Handle = {
	unsupported: Unsupported,
	[string]: unknown,
}

export type Transform = (unknown) -> unknown
export type Transaction = ({ unknown }) -> { unknown }?

export type RecordBackend = {
	unsupported: Unsupported,

	get: (self: RecordBackend, key: string) -> unknown,
	update: (self: RecordBackend, key: string, transform: Transform) -> unknown,
	erase: (self: RecordBackend, key: string) -> boolean,
	tx: ((self: RecordBackend, keys: { string }, transform: Transaction) -> { unknown }?)?,
}

local function validate(handle: Handle)
	assert(type(handle) == "table", "expected a silo backend")
	assert(type(handle.unsupported) == "table", "expected an unsupported operation set")

	for operation, unavailable in handle.unsupported do
		assert(operations[operation] == true, `unknown backend operation: {operation}`)
		assert(unavailable == true, `unsupported operation must be set to true: {operation}`)
	end

	for operation in operations do
		assert(
			handle.unsupported[operation] or type(handle[operation]) == "function",
			`missing backend method: {operation}`
		)
	end
end

local function require_operation<T>(unsupported: Unsupported, operation: Operation, method: T?): T
	assert(
		not unsupported[operation] and type(method) == "function",
		`unsupported record backend operation: {operation}`
	)
	return method
end

local function validate_keys(keys: { string })
	assert(#keys > 0, "transaction requires at least one key")

	local seen: { [string]: boolean } = {}
	for index = 1, #keys do
		local key = keys[index]
		assert(type(key) == "string", "transaction keys must be a dense array of strings")
		assert(not seen[key], `duplicate transaction key: {key}`)
		seen[key] = true
	end

	for index in keys do
		assert(
			type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #keys,
			"invalid transaction key index"
		)
	end
end

return {
	operations = table.freeze(operations),
	validate = validate,
	require_operation = require_operation,
	validate_keys = validate_keys,
}

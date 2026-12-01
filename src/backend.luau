--!strict
local types = require("./types")

local operations: types.Operations & { [string]: boolean? } = {
	get = true,
	update = true,
	erase = true,
	tx = true,
	keys = true,
	size = true,

	add = true,
	insert = true,
	remove = true,
	has = true,
	members = true,
	range = true,

	push = true,
	pop = true,
	peek = true,

	acquire = true,
	renew = true,
	release = true,
	valid = true,
}

export type Operation = types.Operation
export type Unsupported = types.Unsupported
export type Handle = types.Handle

export type Transform = types.BackendTransform
export type Transaction = types.BackendTransaction

export type ValueBackend = types.ValueBackend
export type RecordBackend = types.RecordBackend
export type MapBackend = types.MapBackend
export type CounterBackend = types.CounterBackend
export type SetBackend = types.SetBackend
export type OrderedBackend = types.OrderedBackend
export type QueueBackend = types.QueueBackend
export type LeaseBackend = types.LeaseBackend

local function validate(handle: Handle)
	assert(type(handle) == "table", "expected a silo backend")
	assert(type(handle.unsupported) == "table", "expected an unsupported operation set")

	for operation, unavailable in handle.unsupported do
		assert(operations[operation] == true, `unknown backend operation: {operation}`)
		assert(unavailable == true, `unsupported operation must be set to true: {operation}`)
	end

	for operation in operations do
		local method = handle[operation]
		local core = operation == "get" or operation == "update" or operation == "erase"
		if core or method ~= nil then
			assert(handle.unsupported[operation] or type(method) == "function", `missing backend method: {operation}`)
		end
	end
end

local function require_operation<T>(unsupported: Unsupported, operation: Operation, method: T?, storage: string): T
	assert(
		not unsupported[operation] and type(method) == "function",
		`unsupported {storage} backend operation: {operation}`
	)
	return method
end

local function validate_keyed(handle: ValueBackend, storage: string)
	validate(handle :: Handle)
	require_operation(handle.unsupported, "get", handle.get, storage)
	require_operation(handle.unsupported, "update", handle.update, storage)
	require_operation(handle.unsupported, "erase", handle.erase, storage)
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
	validate_keyed = validate_keyed,
	require_operation = require_operation,
	validate_keys = validate_keys,
}

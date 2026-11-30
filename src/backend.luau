--!strict
-- stylua: ignore
local operations = {
	get = true, update = true, erase = true,
	keys = true, size = true,
	range = true,
	add = true,
	insert = true, remove = true, has = true, members = true,
	push = true, pop = true, peek = true,
	acquire = true, renew = true, release = true,
}

export type Operation = keyof<typeof(operations)>
export type Unsupported = { [string]: boolean? }
export type Handle = {
	unsupported: Unsupported,
	[string]: unknown,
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

return {
	operations = operations,
	validate = validate,
}

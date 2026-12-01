--!strict
export type Transform = (unknown) -> unknown
export type Visit = (string) -> boolean
export type Store = {
	read: (key: string) -> unknown,
	update: (key: string, transform: Transform) -> unknown,
	remove: (key: string) -> unknown,
}

export type KeyStore = Store & {
	scan: (prefix: string, visit: Visit) -> (),
	page: (prefix: string, cursor: string?, limit: number) -> ({ string }, string?),
}

export type ExpiringStore = {
	read: (key: string) -> unknown,
	update: (key: string, transform: Transform, ttl: number) -> unknown,
}

export type Environment = {
	now: () -> number,
	token: () -> string,
	encode: (value: unknown) -> string,
	wait: (seconds: number) -> (),
}

local function check_key(key: string)
	assert(type(key) == "string" and #key > 0 and #key <= 50 and utf8.len(key) ~= nil, "invalid roblox datastore key")
end

-- reject shapes that could change when roblox serializes them
local function serializable(value: unknown, active: { [any]: boolean })
	local kind = type(value)

	if kind == "nil" or kind == "boolean" then
		return
	elseif kind == "string" then
		assert(utf8.len(value :: string) ~= nil, "roblox storage strings must be utf8")
		return
	elseif kind == "number" then
		assert(math.isfinite(value :: number), "roblox storage numbers must be finite")
		return
	end

	assert(type(value) == "table", "unsupported roblox storage value")
	assert(not active[value] and getmetatable(value) == nil, "roblox storage requires plain acyclic tables")
	active[value] = true

	local count = 0
	local max = 0
	local dictionary = false

	for key, item in next, value :: { [any]: unknown } do
		if type(key) == "number" then
			assert(math.isfinite(key) and key >= 1 and key % 1 == 0, "invalid roblox storage array index")
			count += 1
			max = math.max(max, key)
		else
			assert(type(key) == "string" and utf8.len(key) ~= nil, "invalid roblox storage dictionary key")
			dictionary = true
		end

		serializable(item, active)
	end

	-- keep a table either a dense array or a string keyed dictionary so its shape survives serialization
	assert(
		max == count and (count == 0 or not dictionary),
		"roblox storage arrays must be dense and cannot have string keys"
	)

	active[value] = nil
end

local function check_size(env: Environment, value: unknown, limit: number)
	serializable(value, {})
	assert(#env.encode(value) <= limit, "roblox storage payload exceeds the adapter limit")
end

-- report a write that may have reached roblox and include the receipt id when available
local function unknown_outcome(id: string?, cause: unknown)
	error({
		kind = "unknown_outcome",
		id = id,
		message = if type(cause) == "string" then cause else "roblox did not confirm the write",
	}, 0)
end

return {
	check_key = check_key,
	check_size = check_size,
	unknown_outcome = unknown_outcome,
}

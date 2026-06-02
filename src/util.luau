--!strict

const types = require("./types")

export type Result<T> = { success: true, data: T } | { success: false, error: string }

const function safe_call<R, T...>(fn: (T...) -> R, ...: T...): Result<R>
	local success, result = pcall(fn :: any, ...)

	return if success
		then { success = true, data = result }
		else { success = false, error = result }
end

const function deep_copy<T>(source: T): T
	if type(source) ~= "table" then
		return source
	end

	local copy = {}

	-- TODO(fix): cant iterate generic T
	for key, value in source :: any do
		copy[key] = if type(value) == "table" then deep_copy(value) else value
	end

	return copy
end

const function deep_equal<T>(a: T, b: T): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end

	-- TODO(fix): cant iterate or index generic T
	for key, value in a :: any do
		local other = (b :: any)[key]
		
		if not deep_equal(value, other) then
			return false
		end
	end

	for key in b :: any do
		if (a :: any)[key] == nil then
			return false
		end
	end

	return true
end

const function deep_freeze<T>(source: T): T
	if type(source) ~= "table" or table.isfrozen(source :: any) then
		return source
	end

	-- TODO(fix): cant iterate generic T
	for _, value in source :: any do
		if type(value) == "table" then
			deep_freeze(value)
		end
	end

	table.freeze(source :: any)
	return source
end

const function frozen_clone<T>(source: T): T
	return deep_freeze(deep_copy(source))
end

const function reconcile<A, B>(stored: A, defaults: B): A & B
	if type(stored) ~= type(defaults) then
		return deep_copy(defaults) :: any
	end

	if type(stored) ~= "table" then
		return stored
	end
	
	local result = {}

	-- TODO(fix): cant iterate or index generic T
	for key, default_value in defaults :: any do
		local stored_value = (stored :: any)[key]
		result[key] = reconcile(stored_value, default_value)
	end
	
	-- TODO: do we need to preserve stored keys not in defaults?

	return result
end

const function unwrap<T>(raw: unknown): (T?, string?, number)
	-- TODO(fix): cant index unknown directly
	if type(raw) == "table" and raw.__envelope then
		local envelope = raw :: types.Envelope<T>
		return envelope.data, envelope.lock, envelope.version
	end

	return raw :: T?, nil, 0
end

const function wrap<T>(data: T, lock: string?, version: number): types.Envelope<T>
	return {
		__envelope = true,

		lock = lock,
		version = version,
		data = data,
	}
end

const function migrate<T>(self: types.Store<T>, raw: unknown): T
	local data, _, version = unwrap<<T>>(raw)
	local base: T = if data == nil
		then deep_copy(self._schema.default)
		else reconcile(data, self._schema.default)

	return deep_freeze(self._schema:migrate(base, version))
end

return {
	safe_call = safe_call,

	deep_copy = deep_copy,
	deep_equal = deep_equal,
	deep_freeze = deep_freeze,
	frozen_clone = frozen_clone,

	reconcile = reconcile,
	migrate = migrate,

	unwrap = unwrap,
	wrap = wrap,
}

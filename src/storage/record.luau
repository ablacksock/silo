--!strict
local backend = require("../backend")
local schema_module = require("./schema")
local snapshot = require("../snapshot")

export type Disconnect = () -> ()
export type View<T> = {
	get: (self: View<T>) -> T,
	refresh: (self: View<T>) -> (),
}

type Observer<T> = {
	callback: (T?, string) -> (),
	connected: boolean,
}

type State<T> = {
	_schema: schema_module.Schema<T>,
	_handle: backend.RecordBackend,
	_cache: { [string]: T },
	_observers: { Observer<T> },
}

export type Record<T> = State<T> & {
	view: (self: Record<T>, key: string) -> View<T>,
	update: (self: Record<T>, key: string, transform: (T) -> T?) -> boolean,
	reset: (self: Record<T>, key: string) -> boolean,
	erase: (self: Record<T>, key: string) -> boolean,
	observe: (self: Record<T>, callback: (T?, string) -> ()) -> Disconnect,
	link: <Target>(self: Record<T>, target: Target, callback: (Target, T?, string) -> ()) -> Disconnect,
	tx: (self: Record<T>, keys: { string }, transform: (...T) -> ...T?) -> boolean,
}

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

local function refresh<T>(self: State<T>, key: string)
	self._cache[key] = snapshot.frozen(decode(self._schema, self._handle:get(key)))
end

local function cached<T>(self: State<T>, key: string): T
	if self._cache[key] == nil then
		refresh(self, key)
	end
	return self._cache[key]
end

local function notify<T>(self: State<T>, value: T?, key: string)
	for _, observer in table.clone(self._observers) do
		if not observer.connected then
			continue
		end

		local ok, error = pcall(observer.callback, value, key)
		if not ok then
			print("silo observer failed: ", error)
		end
	end
end

local function publish<T>(self: State<T>, keys: { string }, committed: { unknown }?): boolean
	if committed == nil then
		return false
	end

	local values: { T } = {}
	for index, key in keys do
		local value = snapshot.frozen(decode(self._schema, committed[index]))
		values[index] = value
		self._cache[key] = value
	end

	for index, key in keys do
		notify(self, values[index], key)
	end
	return true
end

local methods = {}

function methods.view<T>(self: Record<T>, key: string): View<T>
	return {
		get = function()
			return cached(self, key)
		end,
		refresh = function()
			refresh(self, key)
		end,
	}
end

function methods.update<T>(self: Record<T>, key: string, transform: (T) -> T?): boolean
	local committed = self._handle:update(key, function(raw)
		local value = transform(decode(self._schema, raw))
		return if value == nil then nil else encode(self._schema, value)
	end)

	return publish(self, { key }, if committed == nil then nil else { committed })
end

function methods.reset<T>(self: Record<T>, key: string): boolean
	local committed = self._handle:update(key, function(raw)
		unpack_stored(raw, #self._schema.migrations)
		return encode(self._schema, snapshot.copy(self._schema.default))
	end)

	return publish(self, { key }, if committed == nil then nil else { committed })
end

function methods.erase<T>(self: Record<T>, key: string): boolean
	local erased = self._handle:erase(key)
	self._cache[key] = nil

	if erased then
		notify(self, nil, key)
	end

	return erased
end

function methods.observe<T>(self: Record<T>, callback: (T?, string) -> ()): Disconnect
	local observer: Observer<T> = { callback = callback, connected = true }
	table.insert(self._observers, observer)

	return function()
		if not observer.connected then
			return
		end

		local index = table.find(self._observers, observer)
		if index then
			table.remove(self._observers, index)
		end

		observer.connected = false
	end
end

function methods.link<T, Target>(self: Record<T>, target: Target, callback: (Target, T?, string) -> ()): Disconnect
	return methods.observe(self, function(value, key)
		callback(target, value, key)
	end)
end

function methods.tx<T>(self: Record<T>, keys: { string }, transform: (...T) -> ...T?): boolean
	local handle = self._handle
	local run = backend.require_operation(handle.unsupported, "tx", handle.tx)

	local ordered_keys = table.clone(keys)
	backend.validate_keys(ordered_keys)

	local committed = run(handle, ordered_keys, function(before)
		local values: { T } = {}
		for index in ordered_keys do
			values[index] = decode(self._schema, before[index])
		end

		local updates = table.pack(transform(table.unpack(values, 1, #ordered_keys)))
		if updates.n ~= #ordered_keys then
			return nil
		end
		for index in ordered_keys do
			if updates[index] == nil then
				return nil
			end
		end

		local staged: { unknown } = {}
		for index in ordered_keys do
			staged[index] = encode(self._schema, updates[index] :: T)
		end
		return staged
	end)

	return publish(self, ordered_keys, committed)
end

return function<T>(schema: schema_module.Schema<T>, handle: backend.RecordBackend): Record<T>
	backend.validate(handle :: backend.Handle)

	backend.require_operation(handle.unsupported, "get", handle.get)
	backend.require_operation(handle.unsupported, "update", handle.update)
	backend.require_operation(handle.unsupported, "erase", handle.erase)

	if not table.isfrozen(schema.migrations) then
		table.freeze(schema.migrations)
	end

	local self = {
		_schema = schema,
		_handle = handle,
		_cache = {} :: { [string]: T },
		_observers = {} :: { Observer<T> },
	}

	self.view = methods.view
	self.update = methods.update
	self.reset = methods.reset
	self.erase = methods.erase
	self.observe = methods.observe
	self.link = methods.link
	self.tx = methods.tx
	return self
end

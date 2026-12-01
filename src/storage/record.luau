--!strict
local backend = require("../backend")
local record_data = require("./record_data")
local schema_module = require("./schema")
local snapshot = require("../util/snapshot")
local subscriptions = require("../util/subscriptions")
local types = require("../types")

export type Record<T> = types.Record<T>
export type View<T> = types.View<T>
export type Disconnect = types.Disconnect

local unpack_stored = record_data.unpack
local encode = record_data.encode
local decode = record_data.decode

local function refresh<T>(self: types.RecordState<T>, key: string)
	self._cache[key] = snapshot.frozen(decode(self._schema, self._handle:get(key)))
end

local function cached<T>(self: types.RecordState<T>, key: string): T
	if self._cache[key] == nil then
		refresh(self, key)
	end
	return self._cache[key]
end

local function publish<T>(self: types.RecordState<T>, keys: { string }, committed: { unknown }?): boolean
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
		subscriptions.notify(self._observers, values[index], key)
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

function methods.update<T>(self: Record<T>, key: string, transform: types.Transform<T>): boolean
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
		subscriptions.notify(self._observers, nil, key)
	end

	return erased
end

function methods.observe<T>(self: Record<T>, callback: types.Callback<(T?, string)>): Disconnect
	return subscriptions.observe(self._observers, callback)
end

function methods.link<T, Target>(
	self: Record<T>,
	target: Target,
	callback: types.LinkCallback<Target, (T?, string)>
): Disconnect
	return methods.observe(self, function(value, key)
		callback(target, value, key)
	end)
end

function methods.tx<T>(self: Record<T>, keys: { string }, transform: (...T) -> ...T?): boolean
	local handle = self._handle
	local run = backend.require_operation(handle.unsupported, "tx", handle.tx, "record")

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
	backend.validate_keyed(handle, "record")

	if not table.isfrozen(schema.migrations) then
		table.freeze(schema.migrations)
	end

	local self = {
		_schema = schema,
		_handle = handle,
		_cache = {} :: { [string]: T },
		_observers = {} :: { types.Observer<T> },
	}

	self.update = methods.update
	self.tx = methods.tx

	self.reset = methods.reset
	self.erase = methods.erase

	self.link = methods.link
	self.observe = methods.observe
	self.view = methods.view

	return self
end

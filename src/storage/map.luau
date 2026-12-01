--!strict
local backend = require("../backend")
local snapshot = require("../util/snapshot")
local subscriptions = require("../util/subscriptions")
local types = require("../types")

export type Map<T = unknown> = types.Map<T>
export type View<T> = types.View<T?>

local function read<T>(self: Map<T>, key: string): T?
	return snapshot.frozen(self._handle:get(key)) :: T?
end

local function refresh<T>(self: Map<T>, key: string)
	self._cache[key] = read(self, key)
end

local methods = {}

function methods.view<T>(self: Map<T>, key: string): View<T>
	return {
		get = function()
			if self._cache[key] == nil then
				refresh(self, key)
			end
			return self._cache[key]
		end,
		refresh = function()
			refresh(self, key)
		end,
	}
end

function methods.update<T>(self: Map<T>, key: string, transform: types.Transform<T?>): boolean
	local committed = self._handle:update(key, function(raw)
		return transform(snapshot.copy(raw) :: T?)
	end)
	if committed == nil then
		return false
	end

	local value = snapshot.frozen(committed) :: T
	self._cache[key] = value
	subscriptions.notify(self._observers, value, key)
	return true
end

function methods.replace<T>(self: Map<T>, key: string, value: T): boolean
	assert(value ~= nil, "map replacement cannot be nil")
	return methods.update(self, key, function()
		return value
	end)
end

function methods.erase<T>(self: Map<T>, key: string): boolean
	local erased = self._handle:erase(key)
	self._cache[key] = nil

	if erased then
		subscriptions.notify(self._observers, nil, key)
	end
	return erased
end

function methods.has<T>(self: Map<T>, key: string): boolean
	return self._handle:get(key) ~= nil
end

function methods.keys<T>(self: Map<T>): { string }
	local handle = self._handle
	local keys = backend.require_operation(handle.unsupported, "keys", handle.keys, "map")

	return table.clone(keys(handle))
end

function methods.size<T>(self: Map<T>): number
	local handle = self._handle
	local size = backend.require_operation(handle.unsupported, "size", handle.size, "map")

	return size(handle)
end

function methods.entries<T>(self: Map<T>): { [string]: T }
	local entries: { [string]: T } = {}
	for _, key in methods.keys(self) do
		local value = read(self, key)

		if value ~= nil then
			entries[key] = value
		end
	end
	return entries
end

function methods.values<T>(self: Map<T>): { T }
	local values = {}
	for _, value in methods.entries(self) do
		table.insert(values, value)
	end
	return values
end

function methods.observe<T>(self: Map<T>, callback: types.Callback<(T?, string)>): types.Disconnect
	return subscriptions.observe(self._observers, callback)
end

function methods.link<T, Target>(
	self: Map<T>,
	target: Target,
	callback: types.LinkCallback<Target, (T?, string)>
): types.Disconnect
	return methods.observe(self, function(value, key)
		callback(target, value, key)
	end)
end

return function<T>(handle: backend.MapBackend): Map<T>
	backend.validate_keyed(handle, "map")

	local self = {
		_handle = handle,
		_cache = {} :: { [string]: T },
		_observers = {} :: { types.Observer<T> },
	}

	self.update = methods.update
	self.replace = methods.replace

	self.erase = methods.erase

	self.has = methods.has
	self.size = methods.size

	self.keys = methods.keys
	self.values = methods.values
	self.entries = methods.entries

	self.link = methods.link
	self.observe = methods.observe
	self.view = methods.view

	return self
end

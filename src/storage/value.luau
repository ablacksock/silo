--!strict
local backend = require("../backend")
local snapshot = require("../util/snapshot")
local schema = require("./schema")
local subscriptions = require("../util/subscriptions")
local types = require("../types")

local key = "__silo_value"

export type Value<T> = types.Value<T>
export type View<T> = types.View<T>

local function read<T>(self: Value<T>, raw: unknown): T
	if raw == nil then
		return self._default
	end
	return schema.validate_value(self._default, raw)
end

local function refresh<T>(self: Value<T>)
	self._cache = snapshot.frozen(read(self, self._handle:get(key)))
end

local function commit<T>(self: Value<T>, transform: backend.Transform): boolean
	local committed = self._handle:update(key, transform)
	if committed == nil then
		return false
	end

	local value = snapshot.frozen(read(self, committed))
	self._cache = value
	subscriptions.notify(self._observers, value, key)
	return true
end

local methods = {}

function methods.view<T>(self: Value<T>): View<T>
	return {
		get = function()
			if self._cache == nil then
				refresh(self)
			end
			return self._cache :: T
		end,
		refresh = function()
			refresh(self)
		end,
	}
end

function methods.update<T>(self: Value<T>, transform: types.Transform<T>): boolean
	return commit(self, function(raw)
		local value = transform(snapshot.copy(read(self, raw)))
		if value == nil then
			return nil
		end
		return schema.validate_value(self._default, value)
	end)
end

function methods.replace<T>(self: Value<T>, value: T): boolean
	return commit(self, function()
		return schema.validate_value(self._default, value)
	end)
end

function methods.reset<T>(self: Value<T>): boolean
	return methods.replace(self, snapshot.copy(self._default))
end

function methods.erase<T>(self: Value<T>): boolean
	local erased = self._handle:erase(key)
	self._cache = nil

	if erased then
		subscriptions.notify(self._observers, nil, key)
	end
	return erased
end

function methods.observe<T>(self: Value<T>, callback: types.Callback<(T?)>): types.Disconnect
	return subscriptions.observe(self._observers, function(value)
		callback(value)
	end)
end

function methods.link<T, Target>(
	self: Value<T>,
	target: Target,
	callback: types.LinkCallback<Target, (T?)>
): types.Disconnect
	return methods.observe(self, function(value)
		callback(target, value)
	end)
end

return function<T>(default: T, handle: backend.ValueBackend): Value<T>
	backend.validate_keyed(handle, "value")

	local self = {
		_handle = handle,
		_default = schema.freeze_default(default, "value"),
		_cache = nil :: T?,
		_observers = {} :: { types.Observer<T> },
	}

	self.update = methods.update
	self.replace = methods.replace

	self.reset = methods.reset
	self.erase = methods.erase

	self.link = methods.link
	self.observe = methods.observe
	self.view = methods.view

	return self
end

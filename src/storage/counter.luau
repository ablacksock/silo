--!strict
local backend = require("../backend")
local types = require("../types")
local finite = require("../util/numeric")
local subscriptions = require("../util/subscriptions")

local key = "__silo_counter"

local function refresh(self: types.Counter)
	local stored = self._handle:get(key)
	self._cache = if stored == nil then 0 else finite(stored, "stored count")
end

local function publish(self: types.Counter, count: number)
	self._cache = count
	subscriptions.notify(self._observers, count, key)
end

local methods = {}

function methods.add(self: types.Counter, amount: number): number
	local handle = self._handle
	local add = backend.require_operation(handle.unsupported, "add", handle.add, "counter")
	local count = finite(add(handle, key, finite(amount, "counter amount")), "counter result")
	publish(self, count)
	return count
end

function methods.subtract(self: types.Counter, amount: number): number
	return methods.add(self, -finite(amount, "counter amount"))
end

function methods.reset(self: types.Counter): boolean
	local committed = self._handle:update(key, function()
		return 0
	end)
	if committed == nil then
		return false
	end

	publish(self, finite(committed, "counter result"))
	return true
end

function methods.erase(self: types.Counter): boolean
	local erased = self._handle:erase(key)
	self._cache = nil

	if erased then
		subscriptions.notify(self._observers, nil, key)
	end
	return erased
end

function methods.link<Target>(
	self: types.Counter,
	target: Target,
	callback: types.LinkCallback<Target, (number?)>
): types.Disconnect
	return methods.observe(self, function(value)
		callback(target, value)
	end)
end

function methods.observe(self: types.Counter, callback: types.Callback<(number?)>): types.Disconnect
	return subscriptions.observe(self._observers, function(value)
		callback(value)
	end)
end

function methods.view(self: types.Counter): types.View<number>
	return {
		get = function()
			if self._cache == nil then
				refresh(self)
			end
			return self._cache :: number
		end,
		refresh = function()
			refresh(self)
		end,
	}
end

return function(handle: backend.CounterBackend): types.Counter
	backend.validate_keyed(handle, "counter")
	backend.require_operation(handle.unsupported, "add", handle.add, "counter")

	local self = {
		_handle = handle,
		_cache = nil :: number?,
		_observers = {} :: { types.Observer<number> },
	}

	self.add = methods.add
	self.subtract = methods.subtract

	self.reset = methods.reset
	self.erase = methods.erase

	self.link = methods.link
	self.observe = methods.observe
	self.view = methods.view

	return self
end

--!strict
local backend = require("../backend")
local types = require("../types")
local validate_member = require("../util/member")

local key = "__silo_set"
local methods = {}

function methods.add(self: types.Set, member: types.Member): boolean
	return self._handle:insert(key, validate_member(member))
end

function methods.remove(self: types.Set, member: types.Member): boolean
	return self._handle:remove(key, validate_member(member))
end

function methods.erase(self: types.Set): boolean
	return self._handle:erase(key)
end

function methods.has(self: types.Set, member: types.Member): boolean
	return self._handle:has(key, validate_member(member))
end

function methods.size(self: types.Set): number
	return self._handle:size(key)
end

function methods.members(self: types.Set): { types.Member }
	return table.clone(self._handle:members(key))
end

return function(handle: backend.SetBackend): types.Set
	backend.validate(handle :: backend.Handle)
	backend.require_operation(handle.unsupported, "insert", handle.insert, "set")
	backend.require_operation(handle.unsupported, "remove", handle.remove, "set")
	backend.require_operation(handle.unsupported, "erase", handle.erase, "set")
	backend.require_operation(handle.unsupported, "has", handle.has, "set")
	backend.require_operation(handle.unsupported, "size", handle.size, "set")
	backend.require_operation(handle.unsupported, "members", handle.members, "set")

	local self = {
		_handle = handle,
	}

	self.add = methods.add
	self.remove = methods.remove
	self.erase = methods.erase

	self.has = methods.has
	self.size = methods.size
	self.members = methods.members

	return self
end

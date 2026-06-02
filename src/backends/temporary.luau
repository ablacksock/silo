--!strict

const types = require("../types")

export type Temporary = types.Namespace<{
	_storage: { [string]: unknown },
}>

local namespace = {}

function namespace.read(self: Temporary, key: string): unknown
	return self._storage[key]
end

function namespace.update(
	self: Temporary,
	key: string,
	transform: (data: unknown) -> unknown
): unknown
	local working = self._storage[key]
	local next_value = transform(working)

	if next_value == nil then
		return nil
	end

	self._storage[key] = next_value
	return next_value
end

function namespace.delete(self: Temporary, key: string)
	self._storage[key] = nil
end

return function(name: string): Temporary
	local self = {
		name = name,
		_storage = {} :: { [string]: unknown },
	}
	
	self.read = namespace.read
	self.update = namespace.update
	self.delete = namespace.delete
	return self
end

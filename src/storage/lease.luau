--!strict
local backend = require("../backend")
local types = require("../types")
local validate_ttl = require("../util/ttl")

local methods = {}

function methods.acquire(self: types.LeaseStore, key: string, ttl: number): types.Lease?
	local handle = self._handle
	local duration = validate_ttl(ttl)
	local token = handle:acquire(key, duration)
	if token == nil then
		return nil
	end

	return {
		renew = function(_, extension)
			local next_duration = if extension == nil then duration else validate_ttl(extension)
			return handle:renew(key, token, next_duration)
		end,
		release = function()
			return handle:release(key, token)
		end,

		valid = function()
			return handle:valid(key, token)
		end,
	}
end

return function(handle: types.LeaseBackend): types.LeaseStore
	backend.validate(handle :: backend.Handle)
	backend.require_operation(handle.unsupported, "acquire", handle.acquire, "lease")
	backend.require_operation(handle.unsupported, "renew", handle.renew, "lease")
	backend.require_operation(handle.unsupported, "release", handle.release, "lease")
	backend.require_operation(handle.unsupported, "valid", handle.valid, "lease")

	local self = {
		_handle = handle,
	}

	self.acquire = methods.acquire

	return self
end

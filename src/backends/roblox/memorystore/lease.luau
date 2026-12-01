--!strict
local validate_ttl = require("../../../util/ttl")
local transport = require("../shared/transport")
local direct = require("../shared/direct")

type State = {
	_leases: transport.ExpiringStore,
	_env: transport.Environment,
}

type Claim = {
	token: string?,
	revision: string?,
	deadline: number?,
}

local max_expiration = 3888000

-- round up to a whole second without exceeding the memory store expiration limit
local function expiration(ttl: number): number
	local duration = math.ceil(validate_ttl(ttl))
	assert(duration <= max_expiration, "memory store ttl exceeds the service limit")
	return duration
end

-- decode a live claim and treat the release tombstone as vacant
local function claim(raw: unknown): Claim?
	if raw == nil then
		return nil
	end
	assert(type(raw) == "table", "invalid silo memory store lease")

	local entry = raw :: Claim
	if entry.token == nil then
		return nil
	end

	assert(
		type(entry.token) == "string" and type(entry.revision) == "string" and type(entry.deadline) == "number",
		"invalid silo memory store lease"
	)
	return entry
end

-- pass expiration separately from the hash map transform
-- roblox applies it only when the conditional write lands
local function write_claim(self: State, key: string, ttl: number, transform: transport.Transform): unknown
	return direct.update(function(item_key, apply)
		return self._leases.update(item_key, apply, ttl)
	end, key, transform)
end

local namespace = {}

-- the key names the lease and the token distinguishes successive owners of that name
function namespace.acquire(self: State, key: string, ttl: number): string?
	transport.check_key(key)

	local duration = expiration(ttl)
	local token = self._env.token()

	local raw = write_claim(self, key, duration, function(previous)
		-- the service removes an expired claim so any claim here still owns the key
		if claim(previous) ~= nil then
			return nil
		end
		return { token = token, revision = token, deadline = self._env.now() + duration }
	end)

	local result = claim(raw)
	return if result == nil then nil else result.token
end

function namespace.renew(self: State, key: string, token: string, ttl: number): boolean
	transport.check_key(key)

	local requested = expiration(ttl)
	for _ = 1, 3 do
		local observed = claim(self._leases.read(key))
		if observed == nil or observed.token ~= token then
			return false
		end

		local now = self._env.now()

		-- keep the existing deadline if the requested ttl would shorten the lease
		local duration = expiration(math.max(requested, assert(observed.deadline) - now))
		local revision = self._env.token()

		-- ttl is chosen before the callback so only renew the revision we read
		local raw = write_claim(self, key, duration, function(previous)
			local current = claim(previous)
			if current == nil or current.token ~= token or current.revision ~= observed.revision then
				return nil
			end
			return { token = token, revision = revision, deadline = self._env.now() + duration }
		end)

		if raw ~= nil then
			return true
		end
	end

	error("memory store renewal contention budget exhausted", 0)
end

function namespace.release(self: State, key: string, token: string): boolean
	transport.check_key(key)

	-- write a short lived tombstone so release cannot delete a newer claim
	return write_claim(self, key, 1, function(raw)
		local current = claim(raw)
		return if current ~= nil and current.token == token then {} else nil
	end) ~= nil
end

function namespace.valid(self: State, key: string, token: string): boolean
	transport.check_key(key)

	local current = claim(self._leases.read(key))
	return current ~= nil and current.token == token
end

return {
	acquire = namespace.acquire,
	renew = namespace.renew,
	release = namespace.release,
	valid = namespace.valid,

	expiration = expiration,
}

--!strict
local backend = require("../backend")
local record_data = require("./record_data")
local snapshot = require("../util/snapshot")
local types = require("../types")
local validate_ttl = require("../util/ttl")

export type Options = { read ttl: number? }

export type Session<T> = {
	get: (self: Session<T>) -> T?,
	update: (self: Session<T>, transform: types.Transform<T>) -> boolean,

	renew: (self: Session<T>) -> boolean,
	close: (self: Session<T>) -> boolean,
}

export type Players<T> = {
	open: (self: Players<T>, player: Player | number) -> Session<T>?,
}

type Runtime = {
	now: () -> number,
	token: () -> string,
}

type Claim = {
	token: string,
	deadline: number,
}

local function key_for(player: Player | number): string
	local id = if type(player) == "number" then player else player.UserId
	-- studio test players can have negative ids
	assert(math.abs(id) <= 2 ^ 53 - 1 and id % 1 == 0 and id ~= 0, "invalid player user id")
	return string.format("%.0f", id)
end

local function claim_at(raw: unknown): Claim?
	if type(raw) ~= "table" then
		return nil
	end

	local claim = rawget(raw :: { [string]: unknown }, "session")
	if claim == nil then
		return nil
	end

	assert(type(claim) == "table", "invalid player session")
	local fields = claim :: { [string]: unknown }
	local token, deadline = rawget(fields, "token"), rawget(fields, "deadline")
	assert(type(token) == "string" and type(deadline) == "number" and math.isfinite(deadline), "invalid player session")
	return { token = token, deadline = deadline }
end

local function new<T>(
	schema: types.Schema<T>,
	handle: types.RecordBackend,
	runtime: Runtime,
	options: Options?
): Players<T>
	backend.validate_keyed(handle, "players")
	if not table.isfrozen(schema.migrations) then
		table.freeze(schema.migrations)
	end

	local ttl = validate_ttl(if options ~= nil and options.ttl ~= nil then options.ttl else 120)
	local self = {} :: Players<T>

	self.open = function(_, player): Session<T>?
		local key = key_for(player)
		local token = runtime.token()

		local function owns(raw: unknown): boolean
			local claim = claim_at(raw)
			return claim ~= nil and claim.token == token and claim.deadline > runtime.now()
		end

		local function row(value: T, keep_claim: boolean)
			local encoded = record_data.encode(schema, value)
			return {
				__envelope = encoded.__envelope,
				version = encoded.version,
				data = encoded.data,
				session = if keep_claim then { token = token, deadline = runtime.now() + ttl } else nil,
			}
		end

		-- the claim lives beside the data so every save checks ownership in the same atomic update
		local acquired = handle:update(key, function(raw)
			local claim = claim_at(raw)
			if claim ~= nil and claim.deadline > runtime.now() then
				return nil
			end

			return row(record_data.decode(schema, raw), true)
		end)
		if acquired == nil then
			return nil
		end

		local function change(transform: types.BackendTransform): boolean
			return handle:update(key, function(raw)
				return if owns(raw) then transform(raw) else nil
			end) ~= nil
		end

		local session = {} :: Session<T>
		session.get = function()
			local raw = handle:get(key)
			return if owns(raw) then snapshot.frozen(record_data.decode(schema, raw)) else nil
		end

		session.update = function(_, transform)
			return change(function(raw)
				local changed = transform(record_data.decode(schema, raw))
				return if changed == nil then nil else row(changed, true)
			end)
		end

		session.renew = function()
			return change(function(raw)
				return row(record_data.decode(schema, raw), true)
			end)
		end

		session.close = function()
			return change(function(raw)
				return row(record_data.decode(schema, raw), false)
			end)
		end

		return session
	end

	return self
end

return new

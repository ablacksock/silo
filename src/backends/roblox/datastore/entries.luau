--!strict
local transport = require("../shared/transport")
local serdes = require("../shared/serdes")

export type Decision = "pending" | "committed" | "aborted" | "unknown"

export type Participant = {
	key: string,
	expected: string?,
}

export type Write = serdes.Payload

-- a missing value with a revision is a tombstone left by erase or recovery
export type Entry = Write & {
	revision: string,
	lock: string?,
}

export type Receipt = {
	state: "pending" | "committed" | "aborted",
	expires_at: number?,
	participants: { Participant }?,
	writes: { [string]: Write }?,
	finalized_at: number?,
}

local verification_attempts = 4

local function entry(raw: unknown): Entry?
	if raw == nil then
		return nil
	end
	assert(type(raw) == "table", "invalid datastore entry")

	local row = raw :: Entry
	assert(type(row.revision) == "string", "invalid datastore revision")
	assert(row.lock == nil or type(row.lock) == "string", "invalid datastore lock")
	return row
end

local function receipt(raw: unknown): Receipt?
	if raw == nil then
		return nil
	end
	assert(type(raw) == "table", "invalid datastore receipt")

	local row = raw :: Receipt
	assert(row.state == "pending" or row.state == "committed" or row.state == "aborted", "invalid datastore decision")

	if row.finalized_at ~= nil then
		assert(row.state ~= "pending" and row.participants == nil, "invalid compact datastore receipt")
	else
		assert(type(row.participants) == "table", "datastore receipt lost participants")

		if row.state == "pending" then
			assert(type(row.expires_at) == "number", "datastore receipt has no deadline")
		elseif row.state == "committed" then
			assert(type(row.writes) == "table", "committed datastore receipt has no writes")
		end
	end

	return row
end

-- identify a participant held by this specific attempt
local function lock_revision(id: string): string
	return `{id}:lock`
end

-- give cleanup a distinct revision that also fences delayed lock requests
local function final_revision(id: string): string
	return `{id}:final`
end

-- confirm a conditional write from its response or an uncached read
local function confirm(
	env: transport.Environment,
	store: transport.Store,
	key: string,
	change: transport.Transform,
	accept: (unknown) -> boolean
): (boolean, unknown)
	-- a failed response can still mean the write landed
	local cause: unknown = "write could not be confirmed"

	for attempt = 1, verification_attempts do
		local wrote, response = pcall(store.update, key, change)
		if wrote and response ~= nil and accept(response) then
			return true, response
		end

		-- the transport bypasses cache so a failed response can be checked safely
		local read, current = pcall(store.read, key)
		if read and accept(current) then
			return true, current
		end

		if not wrote then
			cause = response
		elseif not read then
			cause = current
		end

		-- both calls answered but the expected state is absent so let the caller handle it
		if wrote and read then
			return false, current
		end

		-- retry the same conditional change instead of guessing from the error text
		if attempt < verification_attempts then
			env.wait(0.05 * 2 ^ (attempt - 1))
		end
	end

	return false, cause
end

return {
	entry = entry,
	receipt = receipt,
	confirm = confirm,

	lock_revision = lock_revision,
	final_revision = final_revision,
}

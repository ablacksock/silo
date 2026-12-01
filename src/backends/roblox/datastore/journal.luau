--!strict
local backend = require("../../../backend")
local serdes = require("../shared/serdes")
local transport = require("../shared/transport")
local entries = require("./entries")
local make_recovery = require("./recovery")

export type Decision = entries.Decision
export type Write = entries.Write

local entry = entries.entry
local receipt = entries.receipt
local lock_revision = entries.lock_revision

type Entry = entries.Entry
type Participant = entries.Participant
type Receipt = entries.Receipt

type Transform = ({ unknown }) -> { Write }?

-- expiry lets another server try to abort a dead owner
-- the journal update decides which side wins if commit and abort race
local lease_seconds = 60

-- roblox counts the whole serialized row including the journal and entry metadata
local payload_limit = 3500000
local contention_attempts = 8

-- callbacks cannot start another write while the outer attempt owns locks
local running_transforms: { [thread]: boolean } = {}

-- roblox can replay an update async callback when a version changes
-- run user code outside that callback so a retry of one internal write cannot replay the transform
local function invoke(transform: Transform, values: { unknown }): { Write }?
	local thread = coroutine.create(transform)

	running_transforms[thread] = true
	local ok, result = coroutine.resume(thread, values)
	running_transforms[thread] = nil

	-- a yield could let the transform resume after another server recovers the locks
	if coroutine.status(thread) ~= "dead" then
		coroutine.close(thread)
		error("roblox datastore transforms must not yield", 0)
	end

	if not ok then
		error(result, 0)
	end

	return result
end

-- coordinate same datastore writes using a receipt in a separate scope
return function(data: transport.Store, journal: transport.KeyStore, env: transport.Environment)
	local recovery = make_recovery(data, journal, env)

	-- this first pass only picks the revisions to lock
	-- the transform reads its values later from confirmed locks
	local function prepare(keys: { string }): { Participant }?
		local participants: { Participant } = {}

		for _, key in keys do
			local current = entry(data.read(key))
			if current ~= nil and current.lock ~= nil then
				local locked = current
				local decision = recovery.read_receipt(locked.lock :: string)

				-- cleanup can finish between reading the key and finding its journal
				-- only retry if the key has moved on since we saw the lock
				if decision == nil or decision.finalized_at ~= nil then
					current = entry(data.read(key))
					assert(
						current ~= nil and current.revision ~= locked.revision,
						"locked datastore entry has no recoverable decision"
					)
					return nil
				end

				-- help if this owner is done or expired then start over with fresh revisions
				recovery.recover(locked.lock :: string, decision)
				return nil
			end

			table.insert(participants, { key = key, expected = if current == nil then nil else current.revision })
		end

		return participants
	end

	-- nil with retry means contention or a confirmed abort
	-- nil without retry means the caller canceled and we settled the attempt
	-- run one attempt from receipt creation through the durable commit decision
	local function attempt(
		id: string,
		participants: { Participant },
		keys: { string },
		transform: Transform
	): ({ Write }?, boolean)
		-- recovery needs the full participant list even if the owner dies before its first lock
		local pending: Receipt = {
			state = "pending",
			expires_at = env.now() + lease_seconds,
			participants = participants,
		}

		transport.check_size(env, pending, payload_limit)

		-- keep the same id through verification and do not recreate an expired pending receipt
		local prepared, prepare_error = entries.confirm(env, journal, id, function(raw)
			return if raw == nil and env.now() < assert(pending.expires_at) then pending else nil
		end, function(raw)
			local current = receipt(raw)
			return current ~= nil and current.state == "pending"
		end)

		if not prepared then
			transport.unknown_outcome(id, prepare_error)
		end

		-- after we send a commit decision an error can mean it landed but we lost the response
		local committing = false
		local finished, writes, retry = pcall(function(): ({ Write }?, boolean)
			local locked: { [string]: Entry } = {}

			-- lock every key the callback may read even if it returns the same value
			for _, participant in participants do
				if env.now() >= assert(pending.expires_at) then
					return nil, true
				end

				local confirmed_lock, row = entries.confirm(env, data, participant.key, function(raw)
					local current = entry(raw)
					if current ~= nil and current.lock ~= nil then
						return nil
					end

					-- a writer may have changed the key between prepare and this callback
					local revision = if current == nil then nil else current.revision
					if revision ~= participant.expected then
						return nil
					end

					-- readers still need the old value until the journal commits
					local next_entry = {
						revision = lock_revision(id),
						lock = id,
						value = if current == nil then nil else current.value,
					}

					transport.check_size(env, next_entry, payload_limit)
					return next_entry
				end, function(raw)
					local current = entry(raw)
					return current ~= nil and current.lock == id and current.revision == lock_revision(id)
				end)

				if not confirmed_lock then
					return nil, true
				end
				locked[participant.key] = assert(entry(row))
			end

			-- take the callback snapshot from confirmed locks in the original key order
			local before: { unknown } = {}
			for index, key in keys do
				before[index] = serdes.unpack(locked[key])
			end

			local result = invoke(transform, before)
			if result == nil then
				return nil, false
			end

			-- recovery looks up writes by key and the caller gets them in input order
			-- keep encoded values in the receipt and return decoded values to the caller
			local by_key: { [string]: Write } = {}
			local staged: { Write } = {}

			for index, key in keys do
				local write = assert(result[index], "missing transaction write")
				local packed = serdes.pack(write.value)

				transport.check_size(env, {
					revision = lock_revision(id),
					lock = id,
					value = packed.value,
				}, payload_limit)

				by_key[key] = packed
				staged[index] = { value = serdes.unpack(packed) }
			end

			-- validate the whole write set while the attempt can still be aborted
			local decision: Receipt = { state = "committed", participants = participants, writes = by_key }
			transport.check_size(env, decision, payload_limit)

			-- the journal decision commits every key even if finalization is interrupted
			committing = true

			local decided, raw = entries.confirm(env, journal, id, function(previous)
				local current = receipt(previous)

				-- a recovery worker may already have won the abort
				if current == nil or current.state ~= "pending" or env.now() >= assert(current.expires_at) then
					return nil
				end

				return decision
			end, function(value)
				local current = receipt(value)
				return current ~= nil and (current.state == "committed" or current.state == "aborted")
			end)

			if not decided then
				transport.unknown_outcome(id, raw)
			end

			-- verification can confirm either terminal decision
			local resolved = assert(receipt(raw))
			if resolved.state == "aborted" then
				return nil, true
			end

			-- the receipt is already committed so cleanup can be picked up by another server
			recovery.finish(id, resolved)
			return staged, false
		end)

		if finished and writes ~= nil then
			return writes, false
		end

		-- once the commit was attempted we need its receipt before deciding what happened
		if not finished and committing then
			transport.unknown_outcome(id, writes)
		end

		-- settle the canceled or failed attempt before returning its result or retrying it
		local aborted, decision = pcall(recovery.abort, id, true)
		if not aborted or decision == nil or decision.state ~= "aborted" then
			transport.unknown_outcome(id, decision)
		end

		recovery.finish(id, assert(decision))

		if not finished then
			error(writes, 0)
		end
		return nil, retry
	end

	-- retry contention with fresh revisions and a new transaction id each time
	local function mutate(keys: { string }, transform: Transform): { Write }?
		assert(not running_transforms[coroutine.running()], "reentrant datastore mutation from a transaction transform")
		backend.validate_keys(keys)

		local sorted = table.clone(keys)

		-- everybody takes locks in the same order
		table.sort(sorted)

		for _, key in sorted do
			transport.check_key(key)
		end

		for index = 1, contention_attempts do
			local participants = prepare(sorted)
			if participants ~= nil then
				-- a new attempt gets its own receipt so a delayed request cannot join it
				local result, retry = attempt(env.token(), participants, keys, transform)
				if not retry then
					return result
				end
			end

			if index < contention_attempts then
				env.wait(math.min(1, 0.05 * 2 ^ (index - 1)))
			end
		end

		error("datastore transaction contention budget exhausted", 0)
	end

	return {
		get = function(key: string): unknown
			return recovery.get(key, contention_attempts)
		end,

		mutate = mutate,
		resolve = recovery.resolve,
		sweep = recovery.sweep,
	}
end

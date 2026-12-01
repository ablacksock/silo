--!strict
local serdes = require("../shared/serdes")
local transport = require("../shared/transport")
local entries = require("./entries")

local entry = entries.entry
local receipt = entries.receipt

local lock_revision = entries.lock_revision
local final_revision = entries.final_revision

type Entry = entries.Entry
type Receipt = entries.Receipt
type Decision = entries.Decision

local receipt_seconds = 7 * 24 * 60 * 60

-- resolve visible values and finish journal work another server left behind
return function(data: transport.Store, journal: transport.KeyStore, env: transport.Environment)
	local function read_receipt(id: string): Receipt?
		return receipt(journal.read(id))
	end

	-- settle every participant before compacting the receipt to its decision
	local function finalize(id: string, decision: Receipt): boolean
		assert(decision.state ~= "pending", "cannot finalize an undecided transaction")

		local participants = decision.participants
		if participants == nil then
			return true
		end

		local lock = lock_revision(id)
		local revision = final_revision(id)

		for _, participant in participants do
			-- a newer revision means a worker already cleared or fenced the old lock
			-- do not touch that newer value
			local function settled(raw: unknown): boolean
				local current = entry(raw)
				return current ~= nil
					and current.revision ~= lock
					and current.revision ~= participant.expected
					and current.lock ~= id
			end

			local ok = entries.confirm(env, data, participant.key, function(raw)
				local current = entry(raw)
				local owns_lock = current ~= nil and current.lock == id and current.revision == lock

				if decision.state == "committed" then
					if not owns_lock then
						return nil
					end
					local write = assert((assert(decision.writes))[participant.key], "missing committed write")
					return { revision = revision, value = write.value }
				end

				-- fence the old revision even if the lock never landed
				-- a delayed request could still be trying to lock it
				local expected = if current == nil then
						participant.expected == nil
					else
						current.revision == participant.expected and current.lock == nil

				if owns_lock or expected then
					return {
						revision = revision,
						value = if current == nil then nil else current.value,
					}
				end
				return nil
			end, settled)

			if not ok then
				return false
			end
		end

		-- readers still need the payload until every participant has moved past the lock
		local compact: Receipt = { state = decision.state, finalized_at = env.now() }
		local done = entries.confirm(env, journal, id, function(raw)
			local current = receipt(raw)
			if current ~= nil and current.state == decision.state and current.finalized_at == nil then
				return compact
			end
			return nil
		end, function(raw)
			local current = receipt(raw)
			return current ~= nil and current.state == decision.state and current.finalized_at ~= nil
		end)

		return done
	end

	-- leave the durable receipt available for another server if cleanup fails
	local function finish_or_leave_receipt(id: string, decision: Receipt)
		local ok, finalized = pcall(finalize, id, decision)
		if not ok or not finalized then
			print(`silo datastore recovery pending {id}`)
		end
	end

	-- settle a pending receipt when the owner cancels or its deadline has passed
	local function abort(id: string, owner: boolean): Receipt?
		local ok, raw = entries.confirm(env, journal, id, function(previous)
			local current = receipt(previous)
			if current ~= nil and current.state == "pending" and (owner or env.now() >= assert(current.expires_at)) then
				current.state = "aborted"
				return current
			end
			return nil
		end, function(value)
			local current = receipt(value)
			return current ~= nil and current.state ~= "pending"
		end)

		return if ok then receipt(raw) else nil
	end

	-- leave a live attempt alone and help settle abandoned or decided work
	local function recover(id: string, current: Receipt): Receipt
		if current.state == "pending" then
			-- only the owner can abort an attempt that has not expired
			if env.now() < assert(current.expires_at) then
				return current
			end
			current = abort(id, false) or assert(read_receipt(id), "transaction journal disappeared during recovery")
		end

		if current.state ~= "pending" then
			finalize(id, current)
		end

		return current
	end

	-- resolve a physical row to the value visible under its journal decision
	local function logical(row: Entry?, key: string, retries: number): serdes.Payload?
		if row == nil or row.lock == nil then
			return row
		end

		local decision = read_receipt(row.lock)

		-- another worker may have cleared the lock and compacted the journal
		if decision == nil or decision.finalized_at ~= nil then
			local latest = entry(data.read(key))
			assert(
				latest ~= nil and latest.revision ~= row.revision,
				"locked datastore entry has no recoverable decision"
			)
			assert(retries > 0, "datastore read contention budget exhausted")
			return logical(latest, key, retries - 1)
		end

		-- all keys become visible from the same journal decision even while cleanup is running
		if decision.state == "committed" then
			local write = assert((assert(decision.writes))[key], "missing committed write")
			return write
		end

		return row
	end

	return {
		read_receipt = read_receipt,
		finish = finish_or_leave_receipt,
		abort = abort,
		recover = recover,

		get = function(key: string, retries: number): unknown
			transport.check_key(key)
			return serdes.unpack(logical(entry(data.read(key)), key, retries))
		end,

		resolve = function(id: string): Decision
			transport.check_key(id)

			local current = read_receipt(id)
			return if current == nil then "unknown" else recover(id, current).state
		end,

		-- recover unfinished receipts and remove old receipts after they have been compacted
		sweep = function(limit: number, prefix: string?, cursor: string?): (number, string?)
			assert(limit >= 1 and limit <= 100 and limit % 1 == 0, "invalid datastore sweep limit")

			local ids, next_cursor = journal.page(prefix or "", cursor, limit)
			for _, id in ids do
				local current = read_receipt(id)
				if current == nil then
					continue
				end

				if current.finalized_at ~= nil and env.now() - current.finalized_at >= receipt_seconds then
					journal.remove(id)
				elseif current.finalized_at == nil then
					recover(id, current)
				end
			end
			return #ids, next_cursor
		end,
	}
end

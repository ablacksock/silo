--!strict
local serdes = require("../shared/serdes")
local snapshot = require("../../../util/snapshot")
local types = require("../../../types")
local finite = require("../../../util/numeric")
local validate_member = require("../../../util/member")
local collections = require("../shared/collections")
local direct = require("../shared/direct")
local rank = require("../shared/ranking")
local transport = require("../shared/transport")
local native = require("../shared/native")
local lease = require("./lease")

export type Options = { ttl: number? }

export type Store = transport.ExpiringStore

export type Memory = types.RecordBackend
	& types.MapBackend
	& types.CounterBackend
	& types.SetBackend
	& types.OrderedBackend
	& types.QueueBackend
	& types.LeaseBackend

type State = Memory & {
	_data: Store,
	_leases: Store,
	_scan: rank.Scan,
	_env: transport.Environment,
	_ttl: number,
}

type Entry = serdes.Payload

-- leave room under the service item limit for the encoded entry
local payload_limit = 30000

-- read the envelope without decoding when only checking key presence or score
local function entry_at(raw: unknown): Entry?
	if raw == nil then
		return nil
	end

	assert(type(raw) == "table", "invalid silo memorystore entry")
	return raw :: Entry
end

-- send a conditional write with the configured item lifetime
-- a successful write starts that lifetime again
local function mutate(self: State, key: string, transform: transport.Transform): unknown
	transport.check_key(key)
	return direct.update(function(item_key, apply)
		return self._data.update(item_key, apply, self._ttl)
	end, key, transform)
end

local namespace = {}

function namespace.get(self: State, key: string): unknown
	transport.check_key(key)
	return serdes.unpack(entry_at(self._data.read(key)))
end

function namespace.update(self: State, key: string, transform: types.BackendTransform): unknown
	return serdes.unpack(entry_at(mutate(self, key, function(raw)
		local value = transform(serdes.unpack(entry_at(raw)))
		if value == nil then
			return nil
		end

		local entry = serdes.pack(value)
		transport.check_size(self._env, entry, payload_limit)
		return entry
	end)))
end

function namespace.erase(self: State, key: string): boolean
	-- returning nil from update would cancel so let a tombstone expire instead
	return mutate(self, key, function(raw)
		local entry = entry_at(raw)
		return if entry == nil or entry.value == nil then nil else {}
	end) ~= nil
end

function namespace.add(self: State, key: string, amount: number): number
	local delta = finite(amount, "counter amount")
	return finite(namespace.update(self, key, function(raw)
		return finite((if raw == nil then 0 else finite(raw, "stored count")) + delta, "counter result")
	end), "counter result")
end

function namespace.keys(self: State): { string }
	local keys = {}
	local seen: { [string]: boolean } = {}

	self._scan({}, function(key, raw)
		local entry = entry_at(raw)
		if not seen[key] and entry ~= nil and entry.value ~= nil then
			seen[key] = true
			table.insert(keys, key)
		end
		return true
	end)

	return keys
end

function namespace.size(self: State, key: string?): number
	if key == nil then
		return #namespace.keys(self)
	end

	local raw = namespace.get(self, key)
	if raw == nil then
		return 0
	end

	assert(type(raw) == "table", "invalid silo memory store collection")
	return rawlen(raw :: { unknown })
end

function namespace.range(self: State, options: types.RangeOptions?): ({ string }, types.Scores)
	return rank(function(bounds, visit)
		self._scan(bounds, function(key, raw)
			local entry = entry_at(raw)
			return visit(key, if entry == nil then nil else entry.value)
		end)
	end, options)
end

function namespace.insert(self: State, key: string, member: types.Member): boolean
	local candidate = validate_member(member)
	return namespace.update(self, key, function(raw)
		return collections.insert(raw, candidate)
	end) ~= nil
end

function namespace.remove(self: State, key: string, member: types.Member): boolean
	local candidate = validate_member(member)
	return namespace.update(self, key, function(raw)
		return collections.remove(raw, candidate)
	end) ~= nil
end

function namespace.has(self: State, key: string, member: types.Member): boolean
	return table.find(collections.members(namespace.get(self, key)), validate_member(member)) ~= nil
end

function namespace.members(self: State, key: string): { types.Member }
	return collections.members(namespace.get(self, key))
end

local function queue_at(raw: unknown): { unknown }
	if raw == nil then
		return {}
	end

	assert(type(raw) == "table", "invalid persisted queue")
	return table.clone(raw :: { unknown })
end

function namespace.push(self: State, key: string, value: unknown)
	assert(value ~= nil, "queue value cannot be nil")

	local input = snapshot.copy(value)
	namespace.update(self, key, function(raw)
		local queue = queue_at(raw)
		table.insert(queue, input)
		return queue
	end)
end

function namespace.pop(self: State, key: string): unknown
	-- one sorted map update consumes the item before returning it
	-- the native queue would need a separate acknowledgement

	local popped: unknown
	local committed = namespace.update(self, key, function(raw)
		local queue = queue_at(raw)
		popped = table.remove(queue, 1)
		return if popped == nil then nil else queue
	end)

	return if committed == nil then nil else popped
end

function namespace.peek(self: State, key: string): unknown
	-- a read leaves the existing expiration alone
	return queue_at(namespace.get(self, key))[1]
end

local function new(data: Store, leases: Store, scan: rank.Scan, env: transport.Environment, options: Options?): Memory
	local self = {
		unsupported = { tx = true },

		_data = data,
		_leases = leases,
		_scan = scan,
		_env = env,
		_ttl = lease.expiration((options and options.ttl) or 3600),
	}

	self.get = namespace.get
	self.update = namespace.update
	self.erase = namespace.erase
	self.add = namespace.add

	self.keys = namespace.keys
	self.size = namespace.size
	self.range = namespace.range

	self.insert = namespace.insert
	self.remove = namespace.remove
	self.has = namespace.has
	self.members = namespace.members

	self.push = namespace.push
	self.pop = namespace.pop
	self.peek = namespace.peek

	self.acquire = lease.acquire
	self.renew = lease.renew
	self.release = lease.release
	self.valid = lease.valid

	return self :: Memory
end

local function data_port(data: MemoryStoreSortedMap): Store
	return {
		-- sorted map reads also return a sort key which the payload reader does not need
		read = function(key)
			local raw = data:GetAsync(key)
			return raw
		end,
		-- roblox takes the sort key as the second callback result and the ttl as a call argument
		update = function(key, transform, ttl)
			local raw = data:UpdateAsync(key, function(before)
				local changed = transform(before)
				if changed == nil then
					return nil
				end
				local value = (changed :: { value: unknown }).value
				local sort_key = if type(value) == "number" then value else 0
				return changed, sort_key
			end, ttl)
			return raw
		end,
	}
end

local function claim_port(locks: MemoryStoreHashMap): Store
	return {
		read = function(key)
			return locks:GetAsync(key)
		end,
		update = function(key, transform, ttl)
			return locks:UpdateAsync(key, transform, ttl)
		end,
	}
end

local function scan_port(data: MemoryStoreSortedMap): rank.Scan
	-- resume each range request from the last row of the previous page
	-- roblox takes that exclusive cursor as the lower or upper bound depending on direction
	return function(bounds, visit)
		local ascending = not bounds.descending
		local direction = if ascending then Enum.SortDirection.Ascending else Enum.SortDirection.Descending
		local cursor: { key: string, sortKey: unknown }?
		for _ = 1, native.max_pages do
			local lower = if ascending then cursor else nil
			local upper = if ascending then nil else cursor
			local page = data:GetRangeAsync(direction, native.page_size, lower, upper)
			for _, item in page do
				if not visit(item.key, item.value) then
					return
				end
			end
			if #page < native.page_size then
				return
			end
			local last = page[#page]
			-- the key keeps the next page from skipping members with the same score
			cursor = { key = last.key, sortKey = last.sortKey }
		end
		error("roblox memory store pagination budget exhausted", 0)
	end
end

local function open(name: string, options: Options?): Memory
	transport.check_key(name)
	local service = native.memorystore()

	-- use a sorted map so one write updates the value and its sort key together
	local data = service:GetSortedMap(`silo_data:{name}`)
	local locks = service:GetHashMap(`silo_lease:{name}`)

	return new(data_port(data), claim_port(locks), scan_port(data), native.environment(), options)
end

return {
	new = new,
	open = open,
}

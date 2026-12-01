--!strict
local types = require("../../../types")
local finite = require("../../../util/numeric")
local validate_member = require("../../../util/member")
local collections = require("../shared/collections")
local make_journal = require("./journal")
local transport = require("../shared/transport")
local native = require("../shared/native")

export type Datastore = types.RecordBackend & types.MapBackend & types.CounterBackend & types.SetBackend & {
	resolve: (self: Datastore, id: string) -> make_journal.Decision,
	sweep: (self: Datastore, limit: number, prefix: string?, cursor: string?) -> (number, string?),
}

type State = Datastore & {
	_data: transport.KeyStore,
	_journal: typeof(make_journal(nil :: any, nil :: any, nil :: any)),
}

-- journal owns the transaction steps
-- recovery decides what readers see while a key is locked
-- shared native wraps the actual roblox calls and their request budgets
local namespace = {}

function namespace.get(self: State, key: string): unknown
	return self._journal.get(key)
end

function namespace.update(self: State, key: string, transform: types.BackendTransform): unknown
	-- send regular writes through the journal too so they cannot bypass another writers lock
	local result = self._journal.mutate({ key }, function(before)
		local next_value = transform(before[1])
		return if next_value == nil then nil else { { value = next_value } }
	end)

	return if result == nil then nil else result[1].value
end

function namespace.erase(self: State, key: string): boolean
	-- the journal clears the payload but keeps the revision so old writes stay fenced
	return self._journal.mutate({ key }, function(before)
		return if before[1] == nil then nil else { { value = nil } }
	end) ~= nil
end

function namespace.tx(self: State, keys: { string }, transform: types.BackendTransaction): { unknown }?
	-- journal locks in sorted order but the callback and results keep the caller order
	local ordered = table.clone(keys)

	local result = self._journal.mutate(ordered, function(before)
		local values = transform(before)
		if values == nil or rawlen(values) ~= #ordered then
			return nil
		end

		local writes: { make_journal.Write } = {}
		for index in ordered do
			local value = rawget(values, index)
			if value == nil then
				return nil
			end
			writes[index] = { value = value }
		end
		return writes
	end)

	if result == nil then
		return nil
	end

	local committed: { unknown } = {}
	for index, write in result do
		committed[index] = write.value
	end
	return committed
end

function namespace.keys(self: State): { string }
	local keys = {}

	-- list keys returns physical rows including tombstones and locked entries
	-- read through the journal to find out what is actually visible
	self._data.scan("", function(key)
		if self._journal.get(key) ~= nil then
			table.insert(keys, key)
		end
		return true
	end)

	return keys
end

function namespace.size(self: State, key: string?): number
	return if key == nil then #namespace.keys(self) else #collections.members(self._journal.get(key))
end

function namespace.add(self: State, key: string, amount: number): number
	local delta = finite(amount, "counter amount")

	local result = namespace.update(self, key, function(previous)
		local initial = if previous == nil then 0 else finite(previous, "stored count")
		return finite(initial + delta, "counter result")
	end)

	return finite(result, "counter result")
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
	return table.find(namespace.members(self, key), validate_member(member)) ~= nil
end

function namespace.members(self: State, key: string): { types.Member }
	return collections.members(self._journal.get(key))
end

-- pass the receipt id from an unknown outcome before deciding whether to retry
function namespace.resolve(self: State, id: string): make_journal.Decision
	return self._journal.resolve(id)
end

-- keep the same prefix when passing the returned cursor into the next sweep
function namespace.sweep(self: State, limit: number, prefix: string?, cursor: string?): (number, string?)
	return self._journal.sweep(limit, prefix, cursor)
end

local function new(data: transport.KeyStore, journal: transport.KeyStore, env: transport.Environment): Datastore
	local self = {
		unsupported = {
			range = true,

			push = true,
			pop = true,
			peek = true,

			acquire = true,
			renew = true,
			release = true,
			valid = true,
		},

		_data = data,
		_journal = make_journal(data, journal, env),
	}

	self.get = namespace.get
	self.update = namespace.update
	self.erase = namespace.erase
	self.tx = namespace.tx

	self.keys = namespace.keys
	self.size = namespace.size
	self.add = namespace.add

	self.insert = namespace.insert
	self.remove = namespace.remove
	self.has = namespace.has
	self.members = namespace.members

	self.resolve = namespace.resolve
	self.sweep = namespace.sweep

	return self :: Datastore
end

-- add physical key listing to the shared datastore entry transport
local function data_port(service: DataStoreService, store: DataStore): transport.KeyStore
	local port = native.entry_port(service, store, false)
	local function list_budget()
		native.wait_for_budget(service, { Enum.DataStoreRequestType.StandardList })
	end

	return {
		read = port.read,
		update = port.update,
		remove = port.remove,
		-- walk list keys pages with roblox deleted versions excluded
		-- silo tombstones still show up because roblox sees them as live values
		scan = function(prefix, visit)
			list_budget()
			native.walk(store:ListKeysAsync(prefix, native.page_size, "", true), function(row)
				return visit(row.KeyName)
			end, list_budget)
		end,
		-- reopen listing at the saved service cursor so a sweep can continue across calls
		page = function(prefix, cursor, limit)
			list_budget()
			local pages = store:ListKeysAsync(prefix, limit, cursor or "", true)
			local keys = {}
			for _, row in pages:GetCurrentPage() do
				table.insert(keys, row.KeyName)
			end
			return keys, if pages.IsFinished or pages.Cursor == "" then nil else pages.Cursor
		end,
	}
end

-- open separate roblox scopes for user entries and transaction receipts
local function open(name: string): Datastore
	transport.check_key(name)

	local service = native.datastore()
	local data = data_port(service, service:GetDataStore(name, "silo_data"))
	local journal = data_port(service, service:GetDataStore(name, "silo_journal"))

	return new(data, journal, native.environment())
end

return {
	new = new,
	open = open,
}

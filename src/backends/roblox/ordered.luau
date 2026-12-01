--!strict
local types = require("../../types")
local finite = require("../../util/numeric")
local direct = require("./shared/direct")
local rank = require("./shared/ranking")
local transport = require("./shared/transport")
local native = require("./shared/native")

export type Ordered = types.OrderedBackend & types.CounterBackend

type State = Ordered & {
	_store: transport.Store,
	_scan: rank.Scan,
}

-- roblox stores integer scores and luau cannot represent every integer above this
local max_integer = 2 ^ 53 - 1

local function integer(value: unknown): number
	local number = finite(value, "ordered datastore value")
	assert(number % 1 == 0 and math.abs(number) <= max_integer, "ordered datastore value must be a safe integer")
	return number
end

local namespace = {}

function namespace.get(self: State, key: string): unknown
	transport.check_key(key)
	local value = self._store.read(key)
	return if value == nil then nil else integer(value)
end

function namespace.update(self: State, key: string, transform: types.BackendTransform): unknown
	transport.check_key(key)
	return direct.update(self._store.update, key, function(raw)
		local previous = if raw == nil then nil else integer(raw)
		local next_value = transform(previous)
		return if next_value == nil then nil else integer(next_value)
	end)
end

function namespace.erase(self: State, key: string): boolean
	-- remove async returns the previous value so no separate read is needed
	transport.check_key(key)
	return direct.remove(self._store.remove, key)
end

function namespace.add(self: State, key: string, amount: number): number
	local delta = integer(amount)
	return integer(namespace.update(self, key, function(raw)
		return integer((if raw == nil then 0 else integer(raw)) + delta)
	end))
end

function namespace.range(self: State, options: types.RangeOptions?): ({ string }, types.Scores)
	return rank(self._scan, options)
end

function namespace.size(self: State): number
	-- there is no native count and keys can repeat if their scores change between pages
	local count = 0
	local seen: { [string]: boolean } = {}
	self._scan({}, function(key)
		if not seen[key] then
			seen[key] = true
			count += 1
		end
		return true
	end)
	return count
end

local function new(store: transport.Store, scan: rank.Scan): Ordered
	local self = {
		_store = store,
		_scan = scan,

		unsupported = {
			tx = true,
			keys = true,

			insert = true,
			remove = true,
			has = true,
			members = true,

			push = true,
			pop = true,
			peek = true,

			acquire = true,
			renew = true,
			release = true,
			valid = true,
		},
	}

	self.get = namespace.get
	self.update = namespace.update
	self.erase = namespace.erase
	self.add = namespace.add

	self.range = namespace.range
	self.size = namespace.size

	return self :: Ordered
end

local function scan_port(service: DataStoreService, store: OrderedDataStore): rank.Scan
	local function list_budget()
		native.wait_for_budget(service, { Enum.DataStoreRequestType.OrderedList })
	end

	return function(options, visit)
		-- move fractional bounds inwards since the service only accepts integer bounds
		local min = if options.min == nil then nil else math.max(-max_integer, math.ceil(options.min))
		local max = if options.max == nil then nil else math.min(max_integer, math.floor(options.max))
		if
			(min ~= nil and min > max_integer)
			or (max ~= nil and max < -max_integer)
			or (min ~= nil and max ~= nil and min > max)
		then
			return
		end

		list_budget()
		local pages = store:GetSortedAsync(not options.descending, native.page_size, min, max)
		native.walk(pages, function(row)
			return visit(row.key, row.value)
		end, list_budget)
	end
end

local function open(name: string): Ordered
	transport.check_key(name)
	local service = native.datastore()
	local store = service:GetOrderedDataStore(name, "silo_ordered")
	-- listing has its own request budget for the first page and each advance

	return new(native.entry_port(service, store, true), scan_port(service, store))
end

return {
	new = new,
	open = open,
}

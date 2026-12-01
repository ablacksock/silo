--!strict
local types = require("@self/types")
local schema = require("@self/storage/schema")
local players = require("@self/storage/players")
local record = require("@self/storage/record")
local value = require("@self/storage/value")
local map = require("@self/storage/map")
local counter = require("@self/storage/counter")
local set = require("@self/storage/set")
local ordered = require("@self/storage/ordered")
local queue = require("@self/storage/queue")
local lease = require("@self/storage/lease")
local memory = require("@self/backends/memory")
local roblox = require("@self/backends/roblox")

export type Backend = types.Handle
export type Operation = types.Operation
export type Unsupported = types.Unsupported
export type MemoryOptions = types.MemoryOptions

export type RecordBackend = types.RecordBackend
export type ValueBackend = types.ValueBackend
export type MapBackend = types.MapBackend
export type CounterBackend = types.CounterBackend
export type SetBackend = types.SetBackend
export type OrderedBackend = types.OrderedBackend
export type QueueBackend = types.QueueBackend
export type LeaseBackend = types.LeaseBackend

export type Schema<T> = types.Schema<T>
export type Record<T> = types.Record<T>
export type Players<T> = players.Players<T>
export type PlayerSession<T> = players.Session<T>
export type PlayerOptions = players.Options
export type Value<T> = types.Value<T>
export type Map<T = unknown> = types.Map<T>

export type Counter = types.Counter
export type Set = types.Set
export type Ordered = types.Ordered

export type Queue<T = unknown> = types.Queue<T>
export type LeaseStore = types.LeaseStore
export type Lease = types.Lease

export type Member = types.Member
export type RangeOptions = types.RangeOptions
export type Scores = types.Scores

export type View<T> = types.View<T>
export type ValueView<T> = types.View<T>
export type MapView<T> = types.View<T?>

return {
	schema = schema.new,
	record = record,
	value = value,
	map = map,

	counter = counter,
	set = set,
	ordered = ordered,

	queue = queue,
	lease = lease,

	roblox = roblox,

	backends = {
		memory = memory,
	},
}

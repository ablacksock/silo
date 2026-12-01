--!strict
local types = require("@self/types")
local schema = require("@self/storage/schema")
local record = require("@self/storage/record")
local value = require("@self/storage/value")
local map = require("@self/storage/map")
local memory = require("@self/backends/memory")

export type Backend = types.Handle
export type Operation = types.Operation
export type Unsupported = types.Unsupported

export type RecordBackend = types.RecordBackend
export type ValueBackend = types.ValueBackend
export type MapBackend = types.MapBackend

export type Schema<T> = types.Schema<T>
export type Record<T> = types.Record<T>
export type Value<T> = types.Value<T>
export type Map<T = unknown> = types.Map<T>

export type View<T> = types.View<T>
export type ValueView<T> = types.View<T>
export type MapView<T> = types.View<T?>

return {
	schema = schema.new,
	record = record,
	store = record,
	value = value,
	map = map,
	backends = {
		memory = memory,
	},
}

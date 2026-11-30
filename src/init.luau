--!strict
local backend = require("@self/backend")
local schema = require("@self/storage/schema")
local record = require("@self/storage/record")
local memory = require("@self/backends/memory")

export type Backend = backend.Handle
export type RecordBackend = backend.RecordBackend
export type Operation = backend.Operation
export type Unsupported = backend.Unsupported
export type Schema<T> = schema.Schema<T>
export type Record<T> = record.Record<T>
export type View<T> = record.View<T>

return {
	schema = schema.new,
	record = record,
	store = record,
	backends = {
		memory = memory,
	},
}

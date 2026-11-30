--!strict
local backend = require("@self/backend")

export type Backend = backend.Handle
export type Operation = backend.Operation
export type Unsupported = backend.Unsupported

local memory = require("@self/backends/memory")

return {
	backends = {
		memory = memory,
	},
}

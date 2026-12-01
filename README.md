# silo

Silo is an atomic storage library for Luau. Use the in-process backend for native
Luau tests and the Roblox backends for named storage in an experience.

```luau
local silo = require("@silo")
local schema = silo.schema({ coins = 10 })
local players = silo.record(schema, silo.backends.memory())

players:update("player", function(data)
	data.coins += 1
	return data
end)
```

## Repository

- [Storage frontends](src/storage) contain Record, Value, Map, Counter, Set,
  Ordered, Queue, and Lease.
- [Backends](src/backends) implement storage for native Luau and Roblox.
- [Roblox backends](src/backends/roblox) open named stores through
  `silo.roblox.datastore`, `silo.roblox.ordered`, and `silo.roblox.memorystore`.
- [Tests](tests) group native Luau frontend specs and backend compliance suites.
  Roblox service checks are run in Roblox.

## Development

```sh
rokit install
lest
instar check
instar lint
instar format --check
```

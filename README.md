# silo

install via wally:

```toml
silo = "ratplier/silo@2.0.0"
```

quickstart

```luau
local schema = silo.schema {
    coins = 10,
    is_premium = false,
}
local store = silo.record(schema, silo.backends.memory())

store:update("ratplier", function(data)
    if data.coins < 10 then
        return nil
    end

    data.coins -= 10
    data.is_premium = true
    return data
end)

local data = store:view("ratplier"):get()
```

for persistent data on roblox, use `silo.roblox.datastore("player_data")` as the backend.

> [!WARNING]
> silo was built with substantial AI assistance.

## "documentation"

- [backend](src/backend.luau) - the backend contract and unsupported operations
- [schema](src/storage/schema.luau) - defaults, validation, and migrations
- [transactions](src/backends/roblox/datastore/journal.luau) - how datastore commits and recovers multi-key writes

## api

```luau
silo.record(schema, backend)
```

- `:update(key, transform)` - atomically update a record
- `:tx(keys, transform)` - update multiple keys in one transaction on a supported backend
- `:view(key)` - get a view with `:get()` and `:refresh()`
- `:observe(callback)` - listen for local committed changes
- `:link(target, callback)` - run a callback against another frontend after a local commit
- `:reset(key)` - restore the schema default
- `:erase(key)` - remove the stored record

```luau
silo.schema(default)
```

- `:migration(transform)` - add a migration from the previous schema version

other storage types:

- [value](src/storage/value.luau) - a single value with a default
- [map](src/storage/map.luau) - keyed values
- [counter](src/storage/counter.luau) - atomic numeric increments
- [set](src/storage/set.luau) - unique string or number members
- [ordered](src/storage/ordered.luau) - keyed scores and ordered ranges
- [queue](src/storage/queue.luau) - first in, first out
- [lease](src/storage/lease.luau) - temporary exclusive ownership

## backends

- `silo.backends.memory()` - in-process storage for tests and development
- `silo.roblox.datastore(name)` - persistent storage with same-store transactions
- `silo.roblox.ordered(name)` - persistent integer scores and counters
- `silo.roblox.memorystore(name)` - temporary server-shared storage

datastore and memorystore automatically serialize supported roblox values. in
[DataScope](https://github.com/Pyseph/DataScope), use the named datastore's
`silo_data` scope. record fields live under `value.data`. inspect live data
there and reserve direct edits for offline maintenance after transactions settle.

## development

```sh
rokit install
lest
instar check
instar lint
instar format --check
```

## release

set the version in `wally.toml` and push a matching tag like `v1.0.0`.
CI checks and builds the release.

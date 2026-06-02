# silo

an atomic datastore library

install via wally:

```toml
silo = "ratplier/silo@1.0.0"
```

## documentation

- [backend](/docs/backend.luau) - guide to creating custom backends for `silo`
- [schema](/docs/schema.luau) - quick explaination on `schemas` and `migration`
- [transactions](/docs/transactions.luau) - the rundown on `update` and `tx`

## api

```luau
silo.store(schema, backend)
```

- `.update(key, transform)` - apply an atomic update to a record
- `.tx(callback)` - execute multiple updates in a transaction
- `.observe(callback)` - subscribe to key changes
- `.view(key)` - get a live view object for a key
- `.erase(key)` - delete a record

```luau
silo.schema(default)
```

- `.migration(transform)` - create a migration for the schema

```luau
silo.backends
```

- `temporary` - memory backend for testing
- `datastore` - Roblox Datastore backend

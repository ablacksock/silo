-- a backend exposes a small namespace API that `silo` expects:
-- |  `read(key)` -> returns the stored value or nil if not present
-- |  `update(key, transform)` -> atomically apply `transform(current)` and return new value
-- |  `delete(key)` -> remove the key

-- minimal in-memory template backend (see `src/backends/temporary.luau` for code)
-- this backend is useful for tests and as a reference
-- it implements the required API with a simple Luau table as storage

-- see `src/backends/datastore.luau` for a example that handles Roblox DataStore budgeting, throttling, and retries
-- a example json based filesystem backend in lute

--!strict

const fs = require("@std/fs")
const json = require("@std/json")

const types = require("@silo/types")

export type Json = types.Namespace<{
    _path: string
}>

local function read_storage(path: string): { [string]: unknown }
    local success, handle = pcall(function()
        return fs.open(path, "r")
    end)
    
    if not success or handle == nil then
        return {}
    end

    local contents = fs.read(handle)
    fs.close(handle)

    if contents == "" then
        return {}
    end

    local parsed = json.deserialize(contents)
    local object = json.asObject(parsed)
    if object == nil then
        return {}
    end

    return object :: { [string]: unknown }
end

local function write_storage(path: string, storage: { [string]: unknown })
    local handle = fs.open(path, "w+")
    fs.write(handle, json.serialize(json.object(storage :: { [string]: json.Value? }), true))
    fs.close(handle)
end

local namespace = {}

function namespace.read(self: Json, key: string): unknown
    local data = read_storage(self._path)
    return data[key]
end

function namespace.update(
	self: Json,
	key: string,
	transform: (data: unknown) -> unknown
): unknown
    local storage = read_storage(self._path)
    local working = storage[key]

    local next_value = transform(working)
    if next_value == nil then
        return nil
    end

    storage[key] = next_value
    write_storage(self._path, storage)
    return next_value
end

function namespace.delete(self: Json, key: string)
    local storage = read_storage(self._path)
    storage[key] = nil
    write_storage(self._path, storage)
end

return function(name: string, file_path: string): Json
	local self = {
		name = name,
		_path = file_path,
	}

    if not fs.exists(file_path) then
        write_storage(file_path, {})
    end
	
	self.read = namespace.read
	self.update = namespace.update
	self.delete = namespace.delete
	return self
end

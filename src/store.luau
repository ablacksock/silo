--!strict

const types = require("./types")
const util = require("./util")
const view = require("./view")

const uuid = require("./uuid")

type TransactionLog<T> = {
	status: "committed" | "pending" | "aborted",
	writes: { [string]: T },
}

const function wal_key_for(transaction_id: string)
	return `__tx_{transaction_id}`
end

const function fire_observers<T>(
	observers: { (key: string, data: T) -> () },
	key: string,
	data: T
)
	for _, observer in observers do
		task.spawn(observer, key, data)
	end
end

const function update_cache<T>(self: types.Store<T>, key: string, data: T)
	self._cache[key] = data
	fire_observers(self._observers, key, data)
end

const function wrap<T>(self: types.Store<T>, data: T, lock: string?): types.Envelope<T>
	return util.wrap(data, lock, #self._schema.migrations)
end

local store = {}

-- resolves a stale lock on `key` left by transaction `transaction_id`
function store._resolve_tx<T>(
	self: types.Store<T>,
	key: string,
	transaction_id: string
)
	local namespace = self._namespace

	local wal_key = wal_key_for(transaction_id)

	local wal_result = util.safe_call(namespace.read, namespace, wal_key)
	local transaction_data = if wal_result.success
		then wal_result.data :: TransactionLog<T>
		else nil

	-- transaction wrote the write ahead log but crashed before commiting
	-- abort it before anything else tries to commit to it
	-- if it fails, the next resolution will retry it
	if transaction_data ~= nil and transaction_data.status == "pending" then
		local abort_result = util.safe_call(namespace.update, namespace, wal_key, function(raw)
			local log = raw :: TransactionLog<T>?
			if log ~= nil and log.status == "pending" then
				log.status = "aborted"
			end
			return log
		end)
		
		if not abort_result.success then
			error(
				`transaction resolution failed: could not abort WAL {wal_key} ({abort_result.error})`,
				0
			)
		end
		
		transaction_data = abort_result.data :: TransactionLog<T>
	end
	
	-- apply or discard the write and clear the lock regardless
	-- failure here leaves the lock, the next resolution will try again
	local apply_result = util.safe_call(namespace.update, namespace, key, function(raw): types.Envelope<T>?
		local data, lock, _ = util.unwrap<<T>>(raw)
		
		-- another server resolved this lock
		if lock ~= transaction_id then
			return nil
		end
		
		-- transaction committed, apply the write
		if transaction_data ~= nil and transaction_data.status == "committed" then
			return wrap(self, transaction_data.writes[key], nil)
		end
		
		-- transaction is never committed, discard the write
		return wrap(self, data, nil)
	end)
	
	if not apply_result.success then
		error(
			`transaction resolution failed: could not apply update ({apply_result.error})`,
			0
		)
	end
end

-- single key atomic write
function store.update<T>(
	self: types.Store<T>,
	key: string,
	callback: (data: T) -> T?
): boolean
	local namespace = self._namespace
	
	if key:match("^__") then
		error(`cannot update key "{key}" because it is reserved`, 2)
	end

	local contending_transaction_id: string?
	local committed_data: T?

	local result = util.safe_call(namespace.update, namespace, key, function(raw): types.Envelope<T>?
		local _, lock, _ = util.unwrap<<T>>(raw)

		-- intercept lock and abort the update
		if lock ~= nil then
			contending_transaction_id = lock
			return nil
		end

		local before = util.migrate(self, raw)
		local after = util.deep_copy(before)

		local transform_result = util.safe_call(callback, after)
		local should_commit = transform_result.success and transform_result.data ~= nil

		if not transform_result.success then
			warn(`update callback errored for "{key}": {transform_result.error}`)
			return nil
		end

		if not should_commit or util.deep_equal(transform_result.data, before) then
			return nil
		end

		committed_data = util.deep_freeze(transform_result.data)
		return wrap(self, transform_result.data, nil)
	end)

	-- foreign lock intercepted, resolve the lock and retry
	if contending_transaction_id then
		self:_resolve_tx(key, contending_transaction_id)
		return self:update(key, callback)
	end

	if not result.success then
		warn(`update failed for "{key}": {result.error}`)
		return false
	end

	-- the user cancelled the update or data didnt change
	if result.data == nil or committed_data == nil then
		return false
	end
	
	update_cache(self, key, committed_data)
	return true
end

-- multi-key atomic transaction
function store.tx<T>(
	self: types.Store<T>,
	keys: { string },
	callback: (...T) -> (...T?)
): boolean
	local namespace = self._namespace
	
	-- snapshot the data for the transaction
	local originals = {}
	local working: { T } = {}

	for index, key in keys do
		local raw = namespace:read(key)
		local migrated = util.migrate(self, raw)
		
		originals[index] = migrated
		working[index] = util.deep_copy(migrated)
	end

	local callback_result = util.safe_call(function()
		return { callback(table.unpack(working)) }
	end)

	if not callback_result.success then
		local key_list = table.concat(keys, '", "')
		warn(`transaction callback errored for "{key_list}" {callback_result.error}`)		
		return false
	else
		for index, working_data in working do
			local data = callback_result.data[index]

			if data == nil then
				return false
			end

			working[index] = util.deep_freeze(data)
		end
	end

	-- create diff
	local changed_keys = {}
	local changed_data = {}
	
	for index, key in keys do
		if not util.deep_equal(originals[index], working[index]) then
			table.insert(changed_keys, key)
			changed_data[key] = working[index]
		end
	end

	if #changed_keys == 0 then
		return false
	end

	-- locking
	-- lock in canonical order to prevent deadlock
	local lock_order: { string } = table.clone(changed_keys)
	table.sort(lock_order)
	
	local transaction_id = uuid.v7()
	local locked_keys = {}
	
	local function release_locks()
		for _, locked_key in locked_keys do
			util.safe_call(
				namespace.update,
				namespace,
				locked_key,
				
				function(raw: unknown): types.Envelope<T>?
					local data, lock, _ = util.unwrap<<T>>(raw)
					if lock ~= transaction_id then
						return nil
					end
					return wrap(self, data, nil)
				end
			)
		end
	end
	
	for _, key in lock_order do
		local contending_transaction_id: string?
		
		local lock_result = util.safe_call(namespace.update, namespace, key, function(raw): types.Envelope<T>?
			local data, lock, _ = util.unwrap<<T>>(raw)
			
			if lock ~= nil then
				if lock ~= transaction_id then
					-- theres another transaction already in progress
					contending_transaction_id = lock
				end
				return nil
			end
			
			return wrap(self, data, transaction_id)
		end)
	
		if contending_transaction_id ~= nil then
			-- release every lock we have
			-- without this keys would be discarded instead of retried
			release_locks()
			
			-- retry
			self:_resolve_tx(key, contending_transaction_id)
			return self:tx(keys, callback)
		end
		
		if not lock_result.success then
			release_locks()
			warn(`transaction lock failed for "{key}" in transaction "{transaction_id}": {lock_result.error}`)
			return false
			
		end
		
		table.insert(locked_keys, key)
	end
	
	-- write the WAL
	-- once it lands as committed, the transaction is complete
	-- any process that finds it later will apply the WAL and be up to date
	
	local wal_key = wal_key_for(transaction_id)
	local wal = {
		status = "committed",
		writes = changed_data
	}
	
	local wal_result = util.safe_call(namespace.update, namespace, wal_key, function()
		return wal
	end)
	
	if not wal_result.success then
		-- WAL failed to write, release all locks
		-- no recovery, discard transaction
		release_locks()
		
		warn(`transaction WAL failed for "{transaction_id}": {wal_result.error}`)
		return false
	end
	
	-- any crash from now is safe. committed WAL means recovery
	-- will recover it properly if anything fails
	
	local applied_entries = 0
	
	for _, key in changed_keys do
		local apply_result = util.safe_call(
			namespace.update,
			namespace,
			key,
			
			function(raw: unknown): types.Envelope<T>?
				local _, lock, _ = util.unwrap<<T>>(raw)

				-- another recovery agent already applied this key
				if lock ~= transaction_id then
					return nil
				end

				return wrap(self, changed_data[key], nil)
			end
		)

		if not apply_result.success then
			-- leave the lock in place. The WAL guarantees recovery
			-- keys will be recovereed once accessed again
			
			warn(`transaction apply failed for "{key}" in transaction "{transaction_id}": {apply_result.error}`)
			continue
		end

		applied_entries += 1
	end

	-- clean
	-- a dangling WAL is harmless
	
	-- TODO: maybe have cleanup routine to remove dangling WALs
	-- but it might not not needed since new WALs overwrite them anyway
	
	if #changed_keys == applied_entries then
		-- its safe to delete the WAL, all keys were applied
		-- TODO(fix): remove cast to any, here because generics cant be void
		util.safe_call(namespace.delete :: any, namespace, wal_key)
	end

	for key, data in changed_data do
		update_cache(self, key, util.deep_freeze(data))
	end
	
	return true
end

function store.observe<T>(self: types.Store<T>, callback: (key: string, data: T) -> ())
	table.insert(self._observers, callback)

	return function()
		local index = table.find(self._observers, callback)
		if index then 
			table.remove(self._observers, index)
		end
	end
end

function store.view<T>(self: types.Store<T>, key: string): types.View<T>
	return view.new(self, key)
end

function store.erase<T>(self: types.Store<T>, key: string)
	self._cache[key] = nil
	self._namespace:delete(key)
end

return function<T>(
	schema: types.Schema<T>,
	backend: types.Namespace
): types.Store<T>
	table.freeze(schema.migrations)

	return {
		_namespace = backend,

		_schema = schema,
		_cache = {},
		_observers = {},
		
		_resolve_tx = store._resolve_tx<<T>>,

		observe = store.observe<<T>>,

		update = store.update<<T>>,
		tx = store.tx<<T>>,

		view = store.view<<T>>,
		erase = store.erase<<T>>,
	}
end

--!strict

const DataStoreService = game:GetService("DataStoreService")

const types = require("../types")
const util = require("../util")

export type DatastoreConfig = {
	budget_wait_timeout: number,

	max_retries: number,
	retry_base_delay: number,
}

export type Datastore = types.Namespace<{
	_datastore: DataStore,
	_config: DatastoreConfig,
}>

const READ_BUDGET_TYPE   = Enum.DataStoreRequestType.GetAsync
const WRITE_BUDGET_TYPE  = Enum.DataStoreRequestType.SetIncrementAsync
const DELETE_BUDGET_TYPE = Enum.DataStoreRequestType.SetIncrementAsync

-- https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits
-- throttle error codes emitted by DataStoreService when the request queue is full
-- distinct from network errors and require a wait, not just a retry
-- the budget refills on a per minute rolling window

const THROTTLE_ERROR_CODES = { 301, 302, 303, 304, 305, 306 }

-- non retryable error codes. retrying these wastes budget and wont help
-- 401/402: DataModel is shutting down
-- 103/104/105: malformed input data

const FATAL_ERROR_CODES = { 401, 402, 103, 104, 105 }

const function is_throttle_error(message: string): boolean
	for _, code in THROTTLE_ERROR_CODES do
		if message:find(tostring(code)) then
			return true
		end
	end
	return false
end

const function is_fatal_error(message: string): boolean
	for _, code in FATAL_ERROR_CODES do
		if message:find(tostring(code)) then
			return true
		end
	end
	return false
end

-- waits until budget is available for `request_type`, or until `timeout` seconds have passed
-- returns true if budget was acquired, false if timed out
-- roblox does not expose when the budget refills exactly, so we poll every second
const function wait_for_budget(
	request_type: Enum.DataStoreRequestType,
	timeout: number
): boolean
	if timeout <= 0 then
		return DataStoreService:GetRequestBudgetForRequestType(request_type) > 0
	end

	local elapsed = 0
	local POLL_INTERVAL = 1

	while elapsed < timeout do
		if DataStoreService:GetRequestBudgetForRequestType(request_type) > 0 then
			return true
		end
		
		task.wait(POLL_INTERVAL)
		elapsed += POLL_INTERVAL
	end

	return false
end

-- wraps a datastore operation with:
-- 1. budgeting for the operation type
-- 2. retry logic for transient errors
-- 3. failure for fatal errors
const function with_budget_and_retry<R>(
	config: DatastoreConfig,
	label: string,
	budget_type: Enum.DataStoreRequestType,
	operation: () -> R
): R
	-- wait for budget before even attempting the call
	-- prevent burning a retry attempt on a request that was going to be throttled
	local has_budget = wait_for_budget(budget_type, config.budget_wait_timeout)
	if not has_budget then
		error(
			`{label} aborted: DataStore budget exhausted (waited {config.budget_wait_timeout}s)`,
			0
		)
	end

	for attempt = 1, config.max_retries do
		local result = util.safe_call(operation)

		if result.success then
			return result.data
		end

		local error_message = tostring(result.error)

		-- surface fatal errors immediately
		if is_fatal_error(error_message) then
			error(`{label} fatally failed: {error_message}`, 3)
		end

		if attempt == config.max_retries then
			error(`{label} failed after {config.max_retries} attempts: {error_message}`, 3)
		end

		-- for throttle errors, wait for budget to refill before retrying
		if is_throttle_error(error_message) then
			warn(`{label} throttled (attempt {attempt}/{config.max_retries}), waiting for budget`)
			wait_for_budget(budget_type, config.budget_wait_timeout)
		else
			-- network error: exponential backoff.
			local delay = config.retry_base_delay * (2 ^ (attempt - 1))
			
			warn(`{label} failed (attempt {attempt}/{config.max_retries}), retry in {delay}s`)
			task.wait(delay)
		end
	end

	-- TODO: handle this more gracefully, maybe expose a option to stop the server
	-- goal is to avoid this happening at all and if it does, give a way to recover
	error(`{label} exceeded retry budget`, 2)
end

local namespace = {}

function namespace.update(
	self: Datastore,
	key: string,
	transform: (data: unknown) -> unknown
): unknown
	return with_budget_and_retry(self._config, `update({key})`, WRITE_BUDGET_TYPE, function()
		return self._datastore:UpdateAsync(key, transform)
	end)
end

function namespace.read(self: Datastore, key: string): unknown
	return with_budget_and_retry(self._config, `read({key})`, READ_BUDGET_TYPE, function()
		return self._datastore:GetAsync(key)
	end)
end

function namespace.delete(self: Datastore, key: string)
	with_budget_and_retry(self._config, `delete({key})`, DELETE_BUDGET_TYPE, function()
		return self._datastore:RemoveAsync(key)
	end)
end

return function(name: string, config: DatastoreConfig): Datastore
	local self = {
		name = name,
		
		_datastore = DataStoreService:GetDataStore(name),
		_config = config,
	}

	self.read   = namespace.read
	self.update = namespace.update
	self.delete = namespace.delete
	return self
end

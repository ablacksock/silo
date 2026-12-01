--!strict
local transport = require("./transport")

local page_size = 100
local max_pages = 100

local function server(): RunService
	assert(game ~= nil, "silo needs a roblox server")
	local run = game:GetService("RunService")
	assert(run:IsServer(), "silo needs a server script to open roblox storage")

	return run
end

local studio_datastore_ready = false

local function datastore(): DataStoreService
	local run = server()
	local service = game:GetService("DataStoreService")
	if not run:IsStudio() or studio_datastore_ready then
		return service
	end

	assert(game.GameId ~= 0, "publish the experience before opening a silo datastore in studio")

	-- studio can return a service handle even when writes are disabled
	-- use a dedicated key like profilestore and remember a successful check
	-- https://madstudioroblox.github.io/ProfileStore/datause/
	local ok, cause = pcall(function()
		service:GetDataStore("silo_internal", "access"):SetAsync("studio", true)
	end)
	if not ok then
		error(`silo could not write to roblox datastore from studio: {tostring(cause)}`, 0)
	end

	studio_datastore_ready = true
	return service
end

local function memorystore(): MemoryStoreService
	server()
	return game:GetService("MemoryStoreService")
end

-- build the runtime helpers when a backend opens so requiring silo stays portable
local function environment(): transport.Environment
	local http = game:GetService("HttpService")

	return {
		-- use wall time for deadlines another server may need to read
		now = function()
			return DateTime.now().UnixTimestampMillis / 1000
		end,
		token = function()
			return http:GenerateGUID(false)
		end,
		-- use roblox json encoding for the local byte limit check
		encode = function(value)
			return http:JSONEncode(value)
		end,
		-- add up to twenty percent jitter so contending servers do not retry together
		wait = function(seconds)
			task.wait(seconds * (1 + math.random() / 5))
		end,
	}
end

-- budgets are local snapshots so this does not reserve capacity
-- roblox can still drop a request with codes 301 through 306 when its queue is full
-- https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits#error-code-reference
local function wait_for_budget(service: DataStoreService, requests: { Enum.DataStoreRequestType })
	-- roblox exposes the budget but does not tell us when it will refill
	-- poll briefly before sending anything so this failure means no write was attempted
	local deadline = os.clock() + 2

	repeat
		local available = true
		for _, request in requests do
			if service:GetRequestBudgetForRequestType(request) < 1 then
				available = false
				break
			end
		end
		if available then
			return
		end
		task.wait(0.1)
	until os.clock() >= deadline

	-- direct writes use this kind to distinguish a local rejection from a lost write response
	local message = "roblox datastore request budget exhausted"
	if game:GetService("RunService"):IsStudio() then
		message ..= " in studio check that the experience is published and studio access to api services is enabled"
	end
	error({ kind = "not_attempted", message = message }, 0)
end

-- visit the current page before advancing since listing already fetched the first page
-- callers can stop early when they have enough rows
local function walk(pages: Pages, visit: (any) -> boolean, before_next: () -> ())
	-- the caller needs a complete result or an error so do not return a partial count
	for index = 1, max_pages do
		local page = pages:GetCurrentPage()
		for _, row in page do
			if not visit(row) then
				return
			end
		end

		if pages.IsFinished then
			return
		end

		if index < max_pages then
			before_next()
			pages:AdvanceToNextPageAsync()
		end
	end

	error("roblox storage pagination budget exhausted", 0)
end

-- adapt standard and ordered datastore calls to the same value only transport
local function entry_port(service: DataStoreService, store: GlobalDataStore, is_ordered: boolean): transport.Store
	local options = Instance.new("DataStoreGetOptions")

	-- confirmation reads need the service version even after a dropped write response
	-- the local get async cache could answer with the version from before the write
	options.UseCache = false

	local requests = Enum.DataStoreRequestType
	local read = if is_ordered then requests.OrderedRead else requests.StandardRead
	local write = if is_ordered then requests.OrderedWrite else requests.StandardWrite
	local remove = if is_ordered then requests.OrderedRemove else requests.StandardRemove

	return {
		-- keep only the payload from get async so key info stays at the service boundary
		read = function(key)
			wait_for_budget(service, { read })
			local raw = store:GetAsync(key, options)
			return raw
		end,
		update = function(key, transform)
			-- update async reads the current version before it writes so it needs both budgets
			wait_for_budget(service, { read, write })
			local raw = store:UpdateAsync(key, transform)
			return raw
		end,
		-- keep the previous payload from remove async so callers can report whether it existed
		remove = function(key)
			wait_for_budget(service, { remove })
			local raw = store:RemoveAsync(key)
			return raw
		end,
	}
end

return {
	page_size = page_size,
	max_pages = max_pages,

	environment = environment,
	datastore = datastore,
	memorystore = memorystore,
	wait_for_budget = wait_for_budget,
	walk = walk,
	entry_port = entry_port,
}

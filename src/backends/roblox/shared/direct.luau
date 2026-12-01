--!strict
local snapshot = require("../../../util/snapshot")
local transport = require("./transport")

export type Update = (key: string, transform: transport.Transform) -> unknown

-- direct writes have no journal to check if roblox loses the response
-- do not replay a mutation that might have already landed
local function fail_write(cause: unknown)
	if type(cause) == "table" and rawget(cause :: { [string]: unknown }, "kind") == "not_attempted" then
		error(cause, 0)
	end

	transport.unknown_outcome(nil, cause)
end

-- keep callback errors and cancelled transforms distinct from uncertain service responses
local function update(write: Update, key: string, transform: transport.Transform): unknown
	local attempted = false
	local cancelled = false
	local failed = false

	local transform_error: unknown

	-- roblox can run the transform again so track the outcome of the latest call
	local ok, result = pcall(write, key, function(raw)
		attempted = true

		local success, changed = pcall(transform, snapshot.copy(raw))

		failed = not success
		if not success then
			transform_error = changed
			error(changed, 0)
		end

		cancelled = changed == nil
		return changed
	end)

	if failed then
		error(transform_error, 0)
	end

	if not ok or not attempted then
		fail_write(result)
	end

	if cancelled then
		return nil
	end

	if result == nil then
		transport.unknown_outcome(nil, "roblox did not return the committed value")
	end

	return snapshot.copy(result)
end

-- report key presence from the previous value without a separate read
local function remove(write: (string) -> unknown, key: string): boolean
	local ok, value = pcall(write, key)
	if not ok then
		fail_write(value)
	end
	return value ~= nil
end

return {
	update = update,
	remove = remove,
}

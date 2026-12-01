--!strict
local types = require("../types")

export type Disconnect = types.Disconnect
export type Callback<T> = types.Callback<(T?, string)>
export type Observer<T> = types.Observer<T>

local function observe<T>(observers: { Observer<T> }, callback: Callback<T>): Disconnect
	local observer: Observer<T> = { callback = callback, connected = true }
	table.insert(observers, observer)

	return function()
		if not observer.connected then
			return
		end

		local index = table.find(observers, observer)
		if index then
			table.remove(observers, index)
		end
		observer.connected = false
	end
end

local function notify<T>(observers: { Observer<T> }, value: T?, key: string)
	for _, observer in table.clone(observers) do
		if not observer.connected then
			continue
		end

		local ok, message = pcall(observer.callback, value, key)
		if not ok then
			print("silo observer failed: ", if type(message) == "string" then message else "non-string error")
		end
	end
end

return {
	observe = observe,
	notify = notify,
}

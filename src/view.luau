--!strict

const types = require("./types")
const util = require("./util")

local view = {}

function view.get<T>(self: types.View<T>): T
	return self._store._cache[self._key]
end

function view.refresh<T>(self: types.View<T>)
	local store = self._store
	local raw = store._namespace:read(self._key)

	store._cache[self._key] = util.migrate(store, raw)
end

const function new<T>(store: types.Store<T>, key: string): types.View<T>
	local self = {
		_store = store,
		_key = key,
	}
	
	if store._cache[key] == nil then
		view.refresh<<T>>(self)
	end
	
	self.get = view.get
	self.refresh = view.refresh
	return self
end

return {
	new = new,
}

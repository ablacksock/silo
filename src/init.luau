--!strict

const types = require("@self/types")

const store = require("@self/store")
const schema = require("@self/schema")

export type Schema<T> = types.Schema<T>
export type Store<T> = types.Store<T>
export type View<T> = types.View<T>

const temporary = require("@self/backends/temporary")
const datastore = require("@self/backends/datastore")

return {
	store = store,
	schema = schema,
	
	backends = {
		temporary = temporary,
		datastore = datastore,
	},
}

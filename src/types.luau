--!strict

type Transform<T> = (data: T) -> T
type Disconnect = () -> ()

export type Envelope<T> = {
	__envelope: true,

	lock: string?,
	version: number,
	data: T,
}

export type Schema<T> = {
	default: T,
	migrations: { (data: T) -> T },

	migration: (self: Schema<T>, transform: (data: T) -> T) -> Schema<T>,
	migrate: (self: Schema<T>, data: T, from_version: number) -> T,
}

-- TODO(fix): explicit duck typing
export type Namespace<T = {}> = {
	name: string,
	
	read: (self: Namespace<T>, key: string) -> unknown,
	update: (self: Namespace<T>, key: string, transform: Transform<unknown>) -> unknown,
	delete: (self: Namespace<T>, key: string) -> (),
} & T

export type View<T> = {
	_store: Store<T>,
	_key: string,

	get: (self: View<T>) -> T,
	refresh: (self: View<T>) -> (),
}

export type Store<T> = {
	_namespace: Namespace,
	
	_schema: Schema<T>,
	_cache: { [string]: T },
	_observers: { (key: string, data: T) -> () },
	
	_resolve_tx: (self: Store<T>, key: string, transaction_id: string) -> (),

	observe: (self: Store<T>, callback: (key: string, data: T) -> ()) -> Disconnect,
	
	update: (self: Store<T>, key: string, callback: (data: T) -> boolean?) -> boolean,
	tx: (self: Store<T>, keys: { string }, callback: (...T) -> boolean?) -> boolean,
	
	view: (self: Store<T>, key: string) -> View<T>,
	erase: (self: Store<T>, key: string) -> (),
}

return nil

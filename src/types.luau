--!strict
export type Operations = {
	get: boolean,
	update: boolean,
	erase: boolean,

	tx: boolean,

	keys: boolean,
	size: boolean,

	add: boolean,
	insert: boolean,
	remove: boolean,
	has: boolean,
	members: boolean,
	range: boolean,

	push: boolean,
	pop: boolean,
	peek: boolean,

	acquire: boolean,
	renew: boolean,
	release: boolean,
	valid: boolean,
}

export type Operation = keyof<Operations>
export type Unsupported = { [string]: boolean? }

export type Handle = {
	unsupported: Unsupported,
	[string]: unknown,
}

export type BackendTransform = (unknown) -> unknown
export type BackendTransaction = ({ unknown }) -> { unknown }?

export type ValueBackend = {
	unsupported: Unsupported,

	get: (self: ValueBackend, key: string) -> unknown,
	update: (self: ValueBackend, key: string, transform: BackendTransform) -> unknown,
	erase: (self: ValueBackend, key: string) -> boolean,
}

export type RecordBackend = ValueBackend & {
	tx: ((self: RecordBackend, keys: { string }, transform: BackendTransaction) -> { unknown }?)?,
}

export type MapBackend = ValueBackend & {
	keys: ((self: MapBackend) -> { string })?,
	size: ((self: MapBackend) -> number)?,
}

export type CounterBackend = ValueBackend & {
	add: (self: CounterBackend, key: string, amount: number) -> number,
}

export type Member = string | number

export type SetBackend = {
	unsupported: Unsupported,

	insert: (self: SetBackend, key: string, member: Member) -> boolean,
	remove: (self: SetBackend, key: string, member: Member) -> boolean,
	erase: (self: SetBackend, key: string) -> boolean,

	has: (self: SetBackend, key: string, member: Member) -> boolean,
	size: (self: SetBackend, key: string) -> number,
	members: (self: SetBackend, key: string) -> { Member },
}

export type RangeOptions = {
	min: number?,
	max: number?,
	limit: number?,
	descending: boolean?,
}

export type Scores = { [string]: number }

export type OrderedBackend = ValueBackend & {
	range: ((self: OrderedBackend, options: RangeOptions?) -> ({ string }, Scores))?,
	size: ((self: OrderedBackend) -> number)?,
}

export type MemoryOptions = {
	read clock: (() -> number)?,
}

export type QueueBackend = {
	unsupported: Unsupported,

	push: (self: QueueBackend, key: string, value: unknown) -> (),
	pop: (self: QueueBackend, key: string) -> unknown,
	peek: (self: QueueBackend, key: string) -> unknown,

	size: (self: QueueBackend, key: string) -> number,
	erase: (self: QueueBackend, key: string) -> boolean,
}

export type LeaseBackend = {
	unsupported: Unsupported,

	acquire: (self: LeaseBackend, key: string, ttl: number) -> string?,
	renew: (self: LeaseBackend, key: string, token: string, ttl: number) -> boolean,
	release: (self: LeaseBackend, key: string, token: string) -> boolean,

	valid: (self: LeaseBackend, key: string, token: string) -> boolean,
}

export type Disconnect = () -> ()
export type Callback<Args...> = (Args...) -> ()
export type LinkCallback<Target, Args...> = (Target, Args...) -> ()

export type Observe<Self, Args...> = (self: Self, callback: Callback<Args...>) -> Disconnect
export type Link<Self, Args...> = <Target>(
	self: Self,
	target: Target,
	callback: LinkCallback<Target, Args...>
) -> Disconnect

export type Observer<T> = {
	callback: Callback<(T?, string)>,
	connected: boolean,
}

export type View<T> = {
	get: (self: View<T>) -> T,
	refresh: (self: View<T>) -> (),
}

export type Transform<T> = (T) -> T?
export type KeyedUpdate<Self, T> = (self: Self, key: string, transform: Transform<T>) -> boolean
export type KeyedErase<Self> = (self: Self, key: string) -> boolean

export type SchemaOptions = { strict: boolean? }
export type Migration<T> = (data: T) -> T

export type Schema<T> = {
	read default: T,
	read _strict: boolean,

	read migrations: { Migration<T> },
	read migration: (self: Schema<T>, transform: Migration<T>) -> Schema<T>,
}

export type RecordState<T> = {
	_schema: Schema<T>,
	_handle: RecordBackend,

	_cache: { [string]: T },
	_observers: { Observer<T> },
}

export type Record<T> = RecordState<T> & {
	update: KeyedUpdate<Record<T>, T>,
	tx: (self: Record<T>, keys: { string }, transform: (...T) -> ...T?) -> boolean,

	reset: (self: Record<T>, key: string) -> boolean,
	erase: KeyedErase<Record<T>>,

	link: Link<Record<T>, (T?, string)>,
	observe: Observe<Record<T>, (T?, string)>,
	view: (self: Record<T>, key: string) -> View<T>,
}

export type Value<T> = {
	_handle: ValueBackend,
	_default: T,

	_cache: T?,
	_observers: { Observer<T> },

	update: (self: Value<T>, transform: Transform<T>) -> boolean,
	replace: (self: Value<T>, value: T) -> boolean,

	reset: (self: Value<T>) -> boolean,
	erase: (self: Value<T>) -> boolean,

	link: Link<Value<T>, (T?)>,
	observe: Observe<Value<T>, (T?)>,
	view: (self: Value<T>) -> View<T>,
}

export type Map<T = unknown> = {
	_handle: MapBackend,

	_cache: { [string]: T },
	_observers: { Observer<T> },

	update: KeyedUpdate<Map<T>, T?>,
	replace: (self: Map<T>, key: string, value: T) -> boolean,

	erase: KeyedErase<Map<T>>,

	has: (self: Map<T>, key: string) -> boolean,
	size: (self: Map<T>) -> number,

	keys: (self: Map<T>) -> { string },
	values: (self: Map<T>) -> { T },
	entries: (self: Map<T>) -> { [string]: T },

	link: Link<Map<T>, (T?, string)>,
	observe: Observe<Map<T>, (T?, string)>,
	view: (self: Map<T>, key: string) -> View<T?>,
}

export type Counter = {
	_handle: CounterBackend,
	_cache: number?,
	_observers: { Observer<number> },

	add: (self: Counter, amount: number) -> number,
	subtract: (self: Counter, amount: number) -> number,

	reset: (self: Counter) -> boolean,
	erase: (self: Counter) -> boolean,

	link: Link<Counter, (number?)>,
	observe: Observe<Counter, (number?)>,
	view: (self: Counter) -> View<number>,
}

export type Set = {
	_handle: SetBackend,

	add: (self: Set, member: Member) -> boolean,
	remove: (self: Set, member: Member) -> boolean,
	erase: (self: Set) -> boolean,

	has: (self: Set, member: Member) -> boolean,
	size: (self: Set) -> number,
	members: (self: Set) -> { Member },
}

export type Ordered = {
	_handle: OrderedBackend,
	_cache: Scores,

	update: KeyedUpdate<Ordered, number?>,
	replace: (self: Ordered, key: string, value: number) -> boolean,
	erase: KeyedErase<Ordered>,

	range: (self: Ordered, options: RangeOptions?) -> ({ string }, Scores),
	size: (self: Ordered) -> number,

	view: (self: Ordered, key: string) -> View<number?>,
}

export type Queue<T = unknown> = {
	_handle: QueueBackend,

	push: (self: Queue<T>, value: T) -> (),
	pop: (self: Queue<T>) -> T?,
	peek: (self: Queue<T>) -> T?,

	size: (self: Queue<T>) -> number,
	erase: (self: Queue<T>) -> boolean,
}

export type Lease = {
	renew: (self: Lease, ttl: number?) -> boolean,
	release: (self: Lease) -> boolean,

	valid: (self: Lease) -> boolean,
}

export type LeaseStore = {
	_handle: LeaseBackend,

	acquire: (self: LeaseStore, key: string, ttl: number) -> Lease?,
}

return {}

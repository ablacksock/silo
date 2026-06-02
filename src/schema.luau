--!strict

const types = require("./types")
const util = require("./util")

const function is_open<T>(schema: types.Schema<T>): boolean
	return not table.isfrozen(schema.migrations)
end

local schema = {}

function schema.migration<T>(
	self: types.Schema<T>,
	transform: (data: T) -> T
): types.Schema<T>
	if not is_open(self) then
		error("cannot modify schema after it is in use", 2)
	end
	
	table.insert(self.migrations, transform)
	return self
end

function schema.migrate<T>(self: types.Schema<T>, data: T, from_version: number): T
	local target = #self.migrations
	
	if from_version > target then
		warn(`data has migration version {from_version} but schema only has version {target}`)
		return data
	end
	
	for index = from_version + 1, target do
		local next_data = self.migrations[index](data)
		if next_data == nil then
			error(`migration {index} did not return a value, did you forget to return?`)
		end
		data = next_data
	end

	return data
end

return function<T>(default: T): types.Schema<T>
	local self = {
		default = util.frozen_clone(default),
		migrations = {} :: { (data: T) -> T },
	}

	self.migration = schema.migration
	self.migrate = schema.migrate
	return self
end

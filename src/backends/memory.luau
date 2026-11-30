--!strict
local backend = require("../backend")

return function(): backend.Handle
	local unsupported: backend.Unsupported = {}
	for operation in backend.operations do
		unsupported[operation] = true
	end

	return {
		unsupported = unsupported,
	}
end

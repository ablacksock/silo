--!strict
local finite = require("./numeric")

return function(ttl: number): number
	assert(finite(ttl, "lease ttl") > 0, "lease ttl must be positive")
	return ttl
end

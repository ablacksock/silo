--!strict
local finite = require("./numeric")
local types = require("../types")

return function(value: unknown): types.Member
	if type(value) == "string" then
		return value
	end
	return finite(value, "set member")
end

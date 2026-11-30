--!strict
local lest = require("@lest")
local backend = require("@silo/backend")

export type Factory = () -> backend.Handle

local function check(factory: Factory)
	lest.it("declares unsupported operations and implements the remaining methods", function()
		backend.validate(factory())
	end)
end

return {
	check = check,
}

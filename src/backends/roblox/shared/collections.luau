--!strict
local types = require("../../../types")
local validate_member = require("../../../util/member")

-- read a detached member array so number and string members keep their own identity
local function members(raw: unknown): { types.Member }
	if raw == nil then
		return {}
	end
	assert(type(raw) == "table", "invalid persisted set")

	local list = raw :: { types.Member }
	for _, member in list do
		validate_member(member)
	end
	return table.clone(list)
end

-- return nil for an existing member so update async can cancel
local function insert(raw: unknown, member: types.Member): { types.Member }?
	local list = members(raw)
	if table.find(list, member) then
		return nil
	end

	table.insert(list, member)
	return list
end

-- return nil for a missing member so update async can cancel
local function remove(raw: unknown, member: types.Member): { types.Member }?
	local list = members(raw)
	local index = table.find(list, member)

	if index == nil then
		return nil
	end

	table.remove(list, index)
	return list
end

return {
	members = members,
	insert = insert,
	remove = remove,
}

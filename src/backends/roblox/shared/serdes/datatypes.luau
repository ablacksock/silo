--!strict
export type Codec = {
	encode: (any) -> any,
	decode: (any) -> any,
}

local function components(construct: (...any) -> any, ...: string): Codec
	local fields = { ... }
	return {
		encode = function(value)
			local data = {}
			for index, field in fields do
				data[index] = value[field]
			end
			return data
		end,
		decode = function(data)
			return construct(table.unpack(data, 1, #fields))
		end,
	}
end

local function properties(construct: () -> any, fields: { string }): Codec
	return {
		encode = function(value)
			local data = {}
			for _, field in fields do
				data[field] = value[field]
			end
			return data
		end,
		decode = function(data)
			local value = construct()
			for _, field in fields do
				if data[field] ~= nil then
					value[field] = data[field]
				end
			end
			return value
		end,
	}
end

local function flags<T>(items: () -> { T }, construct: (...any) -> any, enabled: (any, T) -> boolean): Codec
	return {
		encode = function(value)
			local selected = {}
			for _, item in items() do
				if enabled(value, item) then
					table.insert(selected, item)
				end
			end
			return selected
		end,
		decode = function(selected)
			return construct(table.unpack(selected))
		end,
	}
end

local function curve_key(construct: (...any) -> any): Codec
	return {
		encode = function(value)
			return {
				time = value.Time,
				value = value.Value,
				interpolation = value.Interpolation,
				left = value.LeftTangent,
				right = value.RightTangent,
			}
		end,
		decode = function(data)
			local key = construct(data.time, data.value, data.interpolation)
			if data.left ~= nil then
				key.LeftTangent = data.left
			end
			if data.right ~= nil then
				key.RightTangent = data.right
			end
			return key
		end,
	}
end

-- keep engine constructors inside callbacks so importing silo stays portable
-- https://create.roblox.com/docs/reference/engine/datatypes
local codecs: { [string]: Codec } = {
	Axes = flags(function()
		return Enum.Axis:GetEnumItems()
	end, function(...)
		return Axes.new(...)
	end, function(value, item)
		return value[item.Name]
	end),

	BrickColor = components(function(index: number)
		return BrickColor.new(index)
	end, "Number"),

	CFrame = {
		encode = function(value)
			return { value:GetComponents() }
		end,
		decode = function(parts)
			return CFrame.new(
				parts[1],
				parts[2],
				parts[3],
				parts[4],
				parts[5],
				parts[6],
				parts[7],
				parts[8],
				parts[9],
				parts[10],
				parts[11],
				parts[12]
			)
		end,
	},

	Color3 = components(function(r, g, b)
		return Color3.new(r, g, b)
	end, "R", "G", "B"),

	ColorSequence = components(function(keypoints: { ColorSequenceKeypoint })
		return ColorSequence.new(keypoints)
	end, "Keypoints"),

	ColorSequenceKeypoint = components(function(time, value)
		return ColorSequenceKeypoint.new(time, value)
	end, "Time", "Value"),

	Content = {
		encode = function(value)
			assert(
				value.SourceType == Enum.ContentSourceType.None or value.SourceType == Enum.ContentSourceType.Uri,
				"silo can only store empty or uri backed Content"
			)
			return value.Uri or ""
		end,
		decode = function(uri)
			return Content.fromUri(uri)
		end,
	},

	DateTime = components(function(milliseconds)
		return DateTime.fromUnixTimestampMillis(milliseconds)
	end, "UnixTimestampMillis"),

	Enum = {
		encode = tostring,
		decode = function(name)
			local enums: any = Enum
			return assert(enums[string.gsub(name, "^Enum%.", "")], `unknown roblox enum {name}`)
		end,
	},

	EnumItem = {
		encode = function(value)
			return { value.EnumType, value.Name }
		end,
		decode = function(data)
			return assert(data[1][data[2]], `unknown roblox enum item {data[2]}`)
		end,
	},

	Enums = {
		encode = function()
			return true
		end,
		decode = function()
			return Enum
		end,
	},

	Faces = flags(function()
		return Enum.NormalId:GetEnumItems()
	end, function(...)
		return Faces.new(...)
	end, function(value, item)
		return value[item.Name]
	end),

	FloatCurveKey = curve_key(function(time, value, interpolation)
		return FloatCurveKey.new(time, value, interpolation)
	end),

	Font = components(function(family, weight, style)
		return Font.new(family, weight, style)
	end, "Family", "Weight", "Style"),

	NumberRange = components(function(minimum, maximum)
		return NumberRange.new(minimum, maximum)
	end, "Min", "Max"),

	NumberSequence = components(function(keypoints: { NumberSequenceKeypoint })
		return NumberSequence.new(keypoints)
	end, "Keypoints"),

	NumberSequenceKeypoint = components(function(time, value, envelope)
		return NumberSequenceKeypoint.new(time, value, envelope)
	end, "Time", "Value", "Envelope"),

	Path2DControlPoint = components(function(position, left, right)
		return Path2DControlPoint.new(position, left, right)
	end, "Position", "LeftTangent", "RightTangent"),

	PathWaypoint = components(function(position, action, label)
		return PathWaypoint.new(position, action, label)
	end, "Position", "Action", "Label"),

	PhysicalProperties = components(
		function(density, friction, elasticity, friction_weight, elasticity_weight, absorption)
			return PhysicalProperties.new(density, friction, elasticity, friction_weight, elasticity_weight, absorption)
		end,
		"Density",
		"Friction",
		"Elasticity",
		"FrictionWeight",
		"ElasticityWeight",
		"AcousticAbsorption"
	),

	Ray = components(function(origin, direction)
		return Ray.new(origin, direction)
	end, "Origin", "Direction"),

	Rect = components(function(minimum, maximum)
		return Rect.new(minimum, maximum)
	end, "Min", "Max"),

	Region3 = {
		encode = function(value)
			local center, half = value.CFrame.Position, value.Size / 2
			return { center - half, center + half }
		end,
		decode = function(data)
			return Region3.new(data[1], data[2])
		end,
	},

	Region3int16 = components(function(minimum, maximum)
		return Region3int16.new(minimum, maximum)
	end, "Min", "Max"),

	RotationCurveKey = curve_key(function(time, value, interpolation)
		return RotationCurveKey.new(time, value, interpolation)
	end),

	SecurityCapabilities = flags(function()
		return Enum.SecurityCapability:GetEnumItems()
	end, function(...)
		return SecurityCapabilities.new(...)
	end, function(value, item)
		return value:Contains(item)
	end),

	SharedTable = {
		encode = function(value)
			local pairs = {}
			for key, item in value do
				table.insert(pairs, { key, item })
			end
			return { frozen = SharedTable.isFrozen(value), pairs = pairs }
		end,
		decode = function(data)
			local value = SharedTable.new()
			for _, pair in data.pairs do
				value[pair[1]] = pair[2]
			end
			return if data.frozen then SharedTable.cloneAndFreeze(value) else value
		end,
	},

	TweenInfo = components(function(time, style, direction, repeats, reverses, delay)
		return TweenInfo.new(time, style, direction, repeats, reverses, delay)
	end, "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime"),

	UDim = components(function(scale, offset)
		return UDim.new(scale, offset)
	end, "Scale", "Offset"),

	UDim2 = components(function(x: UDim, y: UDim)
		return UDim2.new(x.Scale, x.Offset, y.Scale, y.Offset)
	end, "X", "Y"),

	User = {
		encode = function(value)
			return value:ToString()
		end,
		decode = function(text)
			return User.fromString(text)
		end,
	},

	ValueCurveKey = curve_key(function(time, value, interpolation)
		return ValueCurveKey.new(time, value, interpolation)
	end),

	Vector2 = components(function(x, y)
		return Vector2.new(x, y)
	end, "X", "Y"),

	Vector2int16 = components(function(x, y)
		return Vector2int16.new(x, y)
	end, "X", "Y"),

	Vector3 = components(function(x, y, z)
		return Vector3.new(x, y, z)
	end, "X", "Y", "Z"),

	Vector3int16 = components(function(x, y, z)
		return Vector3int16.new(x, y, z)
	end, "X", "Y", "Z"),

	buffer = {
		encode = function(value)
			return (
				string.gsub(buffer.tostring(value), ".", function(byte)
					return string.format("%02x", string.byte(byte))
				end)
			)
		end,
		decode = function(text)
			assert(#text % 2 == 0 and not string.find(text, "[^0-9a-f]"), "invalid stored roblox buffer")
			return buffer.fromstring((
				string.gsub(text, "..", function(pair)
					return string.char(assert(tonumber(pair, 16)))
				end)
			))
		end,
	},

	CatalogSearchParams = properties(function()
		return CatalogSearchParams.new()
	end, {
		"SearchKeyword",
		"MinPrice",
		"MaxPrice",
		"SortType",
		"SortAggregation",
		"CategoryFilter",
		"SalesTypeFilter",
		"BundleTypes",
		"AssetTypes",
		"IncludeOffSale",
		"CreatorName",
		"CreatorType",
		"CreatorId",
		"Limit",
	}),

	OverlapParams = properties(function()
		return OverlapParams.new()
	end, {
		"FilterDescendantsInstances",
		"FilterType",
		"ExcludeInstances",
		"IncludeInstances",
		"CollisionGroup",
		"RespectCanCollide",
		"BruteForceAllSlow",
		"MaxParts",
		"Tolerance",
	}),

	RaycastParams = properties(function()
		return RaycastParams.new()
	end, {
		"FilterDescendantsInstances",
		"FilterType",
		"ExcludeInstances",
		"IncludeInstances",
		"CollisionGroup",
		"RespectCanCollide",
		"BruteForceAllSlow",
		"IgnoreWater",
	}),
}

return codecs

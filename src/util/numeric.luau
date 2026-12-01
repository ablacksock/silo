--!strict
return function(value: unknown, label: string): number
	assert(
		type(value) == "number" and not math.isnan(value) and not math.isinf(value),
		`{label} must be a finite number`
	)
	return value
end

--!strict

const START_CLOCK = os.clock()
const START_TIME = os.time()

-- simulate an absolute millisecond timestamp
const function unix_timestamp_ms(): number
	local elapsedSeconds = os.clock() - START_CLOCK
	return math.floor((START_TIME + elapsedSeconds) * 1000)
end

-- generates a time ordered UUID v7
const function v7(): string
	local timestamp = unix_timestamp_ms()
	local timestamp_hex = string.format("%012x", timestamp)

	local rand_a = math.random(0, 0xfff)
	local rand_b_variant = math.random(8, 11)
	local rand_b_rest = math.random(0, 0xfff)
	local rand_c1 = math.random(0, 0xffff)
	local rand_c2 = math.random(0, 0xffff)
	local rand_d = math.random(0, 0xffff)

	local segment_1 = string.sub(timestamp_hex, 1, 8)
	local segment_2 = string.sub(timestamp_hex, 9, 12)
	local segment_3 = string.format("7%03x", rand_a)
	local segment_4 = string.format("%x%03x", rand_b_variant, rand_b_rest)
	local segment_5 = string.format("%04x%04x%04x", rand_c1, rand_c2, rand_d)

	return `{segment_1}-{segment_2}-{segment_3}-{segment_4}-{segment_5}`
end

return {
	v7 = v7,
}

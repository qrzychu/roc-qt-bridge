## The part of roc-random 0.10.0 (https://github.com/kili-ilo/roc-random) that
## the simulation uses: xoshiro256++ with numbered streams. Copied, so that the
## app builds without downloading anything. Copyright 2022 Jan Van Bruggen and
## subsequent roc-random authors, UPL 1.0, see LICENSE-roc-random.txt. The same
## seed gives the same numbers as there.
Random := [].{
	State : { s0 : U64, s1 : U64, s2 : U64, s3 : U64 }

	Generator(value) : Random.State -> { value : value, state : Random.State }

	init : { seed : U64, stream : U64 } -> Random.State
	init = |{ seed, stream }| {
		start = if stream == 0 { seed } else { mix_seed_and_stream(seed, stream) }
		x0 = start.plus_wrap(gamma)
		x1 = x0.plus_wrap(gamma)
		x2 = x1.plus_wrap(gamma)
		x3 = x2.plus_wrap(gamma)
		{ s0: mix(x0), s1: mix(x1), s2: mix(x2), s3: mix(x3) }
	}

	## Draw a value, and the state for the next one.
	step : Random.State, Random.Generator(value) -> { value : value, state : Random.State }
	step = |state, generate| generate(state)

	## Draw after another draw.
	next : { value : _before, state : Random.State }, Random.Generator(value) -> { value : value, state : Random.State }
	next = |generation, generate| generate(generation.state)

	list : Random.Generator(a), U64 -> Random.Generator(List(a))
	list = |generate, length|
		|state|
			List.repeat({}, length).fold(
				{ value: [], state },
				|drawn, _| {
					item = generate(drawn.state)
					{ value: drawn.value.append(item.value), state: item.state }
				},
			)

	## From the lowest to the highest, both included.
	bounded_u64 : U64, U64 -> Random.Generator(U64)
	bounded_u64 = |lowest, highest|
		|state| {
			drawn = below(state, highest - lowest + 1)
			{ value: lowest + drawn.value, state: drawn.state }
		}

	bounded_i32 : I32, I32 -> Random.Generator(I32)
	bounded_i32 = |lowest, highest|
		|state| {
			drawn = below(state, I64.abs_diff(highest.to_i64(), lowest.to_i64()) + 1)
			{ value: (lowest.to_i64() + drawn.value.to_i64_wrap()).to_i32_wrap(), state: drawn.state }
		}
}

gamma : U64
gamma = 0x9e37_79b9_7f4a_7c15

mix : U64 -> U64
mix = |x| {
	z1 = x.bitwise_xor(x.shr_zf_wrap(30)).times_wrap(0xbf58_476d_1ce4_e5b9)
	z2 = z1.bitwise_xor(z1.shr_zf_wrap(27)).times_wrap(0x94d0_49bb_1331_11eb)
	z2.bitwise_xor(z2.shr_zf_wrap(31))
}

mix_seed_and_stream : U64, U64 -> U64
mix_seed_and_stream = |seed, stream| {
	seed_mixed = mix(seed.plus_wrap(gamma))
	stream_mixed = mix(stream.times_wrap(0xbf58_476d_1ce4_e5b9).plus_wrap(gamma))
	mixed = seed_mixed.bitwise_xor(stream_mixed)
	if mixed == seed { seed_mixed.bitwise_xor(mix(gamma)) } else { mixed }
}

rotl : U64, U8 -> U64
rotl = |x, k| x.shl_wrap(k).bitwise_or(x.shr_zf_wrap(64 - k))

draw : Random.State -> { value : U64, state : Random.State }
draw = |{ s0, s1, s2, s3 }| {
	n2 = s2.bitwise_xor(s0)
	n3 = s3.bitwise_xor(s1)
	{
		value: rotl(s0.plus_wrap(s3), 23).plus_wrap(s0),
		state: { s0: s0.bitwise_xor(n3), s1: s1.bitwise_xor(n2), s2: n2.bitwise_xor(s1.shl_wrap(17)), s3: rotl(n3, 45) },
	}
}

## Lemire's unbiased way to a number in [0, range).
below : Random.State, U64 -> { value : U64, state : Random.State }
below = |start, range| {
	threshold = range.bitwise_not().plus_wrap(1) % range
	try_draw = |state| {
		drawn = draw(state)
		product = drawn.value.to_u128() * range.to_u128()
		if product.to_u64_wrap() < threshold {
			try_draw(drawn.state)
		} else {
			{ value: product.shr_zf_wrap(64).to_u64_wrap(), state: drawn.state }
		}
	}
	try_draw(start)
}

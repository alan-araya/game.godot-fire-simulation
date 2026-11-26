class_name NoiseField
extends RefCounted
## Ruído 3D periódico (RGBA8, 64³) usado pelo solver, pelo raymarch e pelos materiais.
## As ondas são sorteadas aqui com o mesmo gerador do original (mulberry32, semente
## 1337); a soma por voxel roda num compute shader (noise_gen.comp).

const SIZE := 64


## Gerador determinístico de 32 bits (mesma sequência do JS).
class Mulberry32:
	var a: int

	func _init(seed_value: int) -> void:
		a = seed_value

	func next() -> float:
		a = (a + 0x6D2B79F5) & 0xFFFFFFFF
		var t := a
		t = ((t ^ (t >> 15)) * (t | 1)) & 0xFFFFFFFF
		t = (t ^ (t + (((t ^ (t >> 7)) * (t | 61)) & 0xFFFFFFFF))) & 0xFFFFFFFF
		return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0


static func _round_js(x: float) -> float:
	return floorf(x + 0.5)


## Devolve a textura RGBA8 (RID do RenderingDevice, dona: o kit).
static func create(kit: GpuKit) -> RID:
	var rng := Mulberry32.new(1337)
	var data := PackedFloat32Array()
	data.resize((64 + 64 + 40 + 40 + 1) * 4)
	data.fill(0.0)

	# espectro de Kolmogorov: redemoinhos grandes carregam a energia, os pequenos
	# só acrescentam dobras (amplitude ~ |k|^-5/6)
	var count := 0
	while count < 64:
		var k := Vector3(_round_js(rng.next() * 20.0 - 10.0), _round_js(rng.next() * 20.0 - 10.0), _round_js(rng.next() * 20.0 - 10.0))
		var length := k.length()
		if length < 2.0 or length > 10.0:
			continue
		var r := Vector3(rng.next() - 0.5, rng.next() - 0.5, rng.next() - 0.5)
		var amp := r.cross(k).normalized() * pow(length, -5.0 / 6.0)
		var phase := rng.next() * TAU
		var o := count * 4
		data[o] = k.x; data[o + 1] = k.y; data[o + 2] = k.z; data[o + 3] = phase
		o = (64 + count) * 4
		data[o] = amp.x; data[o + 1] = amp.y; data[o + 2] = amp.z
		count += 1

	# fbm periódico barato: ondas escalares de várias frequências
	for i in 40:
		var oct := 1 + int(floorf(rng.next() * 3.0))
		var f := pow(2.0, oct)
		var k := Vector3(_round_js((rng.next() * 2.0 - 1.0) * f), _round_js((rng.next() * 2.0 - 1.0) * f), _round_js((rng.next() * 2.0 - 1.0) * f))
		if k.length_squared() == 0.0:
			k = Vector3(1, 1, 2)
		var phase := rng.next() * TAU
		var o := (128 + i) * 4
		data[o] = k.x; data[o + 1] = k.y; data[o + 2] = k.z; data[o + 3] = phase
		data[(168 + i) * 4] = 1.0 / k.length()

	var norm_at := 208 * 4
	data[norm_at] = 1.0
	data[norm_at + 1] = 1.0

	var size := Vector3i(SIZE, SIZE, SIZE)
	var waves := kit.uniform_buffer(data.to_byte_array())
	var raw := kit.texture_3d(size, GpuKit.F_RGBA32F, "noiseRaw")
	var groups := GpuKit.groups_3d(size)
	kit.run(kit.make_pass("noise_gen", [GpuKit.ubo(waves), GpuKit.img(raw)], groups, {"PASS_RAW": 1}, "noiseRaw"))

	# máximos para normalizar (leitura síncrona: só acontece na partida)
	var values := kit.rd.texture_get_data(raw, 0).to_float32_array()
	var max_v := 1e-6
	var max_s := 1e-6
	var at := 0
	var total := values.size()
	while at < total:
		max_v = maxf(max_v, maxf(absf(values[at]), maxf(absf(values[at + 1]), absf(values[at + 2]))))
		max_s = maxf(max_s, absf(values[at + 3]))
		at += 4
	data[norm_at] = max_v
	data[norm_at + 1] = max_s
	kit.update_buffer(waves, data.to_byte_array())

	var out := kit.texture_3d(size, GpuKit.F_RGBA8, "noise3d")
	kit.run(kit.make_pass("noise_gen", [GpuKit.ubo(waves), GpuKit.tex(kit.nearest_clamp, raw), GpuKit.img(out)], groups, {"PASS_NORM": 1}, "noiseNorm"))
	kit.release(raw)
	return out

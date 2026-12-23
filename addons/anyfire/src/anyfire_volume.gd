class_name AnyFireVolume
extends RefCounted
## One simulated 3D box of fire on the GPU: textures, passes and the step itself.
## Internal. AnyFire owns one while it burns as a volume; AnyFireServer recycles them.
##
## Gas at full resolution, velocity and pressure at half (8x fewer cells), light at a quarter.
## Per step: forward advection → MacCormack + combustion → curl → confinement → velocity →
## divergence → pressure (red-black) → projection → light.

const PARAM_VEC4S := 28 + 8 * 5
const STATS_FLOATS := 32

var gpu: AnyFireGpu
var cells: Vector3i
var ready := false
var in_use := false

## What materials and particles read (the wrappers survive as long as the volume).
var gas := Texture3DRD.new()
var light := Texture3DRD.new()
var blocks := Texture3DRD.new()
var shade := Texture3DRD.new()
var velocity := Texture3DRD.new()

## Last statistics read back, 8 floats per slab (see light_stats.glsl).
var stats := PackedFloat32Array()
var stats_serial := 0
## Where the box was when they were measured.
var stats_frame := Transform3D.IDENTITY

var _tex: Array[RID] = []
var _params: RID
var _stats: RID
var _gas: RID
var _next: RID
var _fwd: RID
var _vel: RID
var _moved: RID
var _light: RID
var _passes := {}
var _src: RID
var _field: RID
var _empty_field: RID
var _pending := false
var _epoch := 0


func _init(p_gpu: AnyFireGpu, p_cells: Vector3i) -> void:
	gpu = p_gpu
	cells = p_cells
	stats.resize(STATS_FLOATS)


## Memory of the box in MB (for tools and the README table).
func megabytes() -> float:
	var n := float(cells.x * cells.y * cells.z)
	return (n * 8.0 * 3.0 + n / 8.0 * (8.0 * 4.0 + 4.0 + 4.0 + 2.0) + n / 64.0 * 24.0) / 1048576.0


func _t(size: Vector3i, format: RenderingDevice.DataFormat, tex_name: String) -> RID:
	var rid := gpu.texture(size, format, "anyfire_" + tex_name)
	_tex.append(rid)
	return rid


## Render thread.
func create() -> void:
	if ready or not gpu.ok:
		return
	@warning_ignore("integer_division")
	var half := cells / 2
	@warning_ignore("integer_division")
	var quarter := cells / 4
	@warning_ignore("integer_division")
	var sixteenth := (cells + Vector3i.ONE * 15) / 16
	_params = gpu.uniform_buffer(PARAM_VEC4S * 4)
	_stats = gpu.storage_buffer(STATS_FLOATS)
	_gas = _t(cells, AnyFireGpu.RGBA16F, "gas")
	_fwd = _t(cells, AnyFireGpu.RGBA16F, "gas_forward")
	_next = _t(cells, AnyFireGpu.RGBA16F, "gas_next")
	_vel = _t(half, AnyFireGpu.RGBA16F, "velocity")
	_moved = _t(half, AnyFireGpu.RGBA16F, "velocity_moved")
	var curl := _t(half, AnyFireGpu.RGBA16F, "curl")
	var vortex := _t(half, AnyFireGpu.RGBA16F, "vortex")
	var rhs := _t(half, AnyFireGpu.RG16F, "rhs")
	var prs := _t(half, AnyFireGpu.R32F, "pressure")
	var shade_t := _t(half, AnyFireGpu.R16F, "shade")
	var src := _t(quarter, AnyFireGpu.RGBA16F, "light_source")
	_light = _t(quarter, AnyFireGpu.RGBA16F, "light")
	var light_b := _t(quarter, AnyFireGpu.RGBA16F, "light_b")
	var blocks_t := _t(sixteenth, AnyFireGpu.R16F, "blocks")
	_empty_field = _t(Vector3i(4, 4, 4), AnyFireGpu.RGBA16F, "no_field")

	var u := AnyFireGpu.ubo(_params)
	var noise := gpu.noise
	var gf := AnyFireGpu.groups(cells)
	var gh := AnyFireGpu.groups(half)
	var gq := AnyFireGpu.groups(quarter)
	_passes = {
		"forward": gpu.make_pass("gas_forward", [u, gpu.tex(_gas), gpu.tex(_vel), gpu.tex_repeat(noise), gpu.tex(_light), AnyFireGpu.image(_fwd)], gf),
		"curl": gpu.make_pass("vel_curl", [AnyFireGpu.ubo(_params), gpu.tex(_vel), AnyFireGpu.image(curl)], gh),
		"vortex": gpu.make_pass("vel_vortex", [AnyFireGpu.ubo(_params), gpu.tex(curl), AnyFireGpu.image(vortex)], gh),
		"move": gpu.make_pass("vel_move", [AnyFireGpu.ubo(_params), gpu.tex(_vel), gpu.tex(_gas), gpu.tex_repeat(noise), gpu.tex(vortex), AnyFireGpu.image(_moved)], gh),
		"divergence": gpu.make_pass("vel_divergence", [AnyFireGpu.ubo(_params), gpu.tex(_moved), AnyFireGpu.image(rhs), AnyFireGpu.image(prs)], gh),
		"pressure": gpu.make_pass("vel_pressure", [AnyFireGpu.ubo(_params), gpu.tex(rhs), AnyFireGpu.image(prs)], Vector3i(ceili(gh.x * 0.5), gh.y, gh.z)),
		"project": gpu.make_pass("vel_project", [AnyFireGpu.ubo(_params), gpu.tex(prs), gpu.tex(rhs), gpu.tex(_moved), AnyFireGpu.image(_vel)], gh),
		"spread_a": gpu.make_pass("light_spread", [gpu.tex(src), gpu.tex(_light), AnyFireGpu.image(light_b)], gq),
		"spread_b": gpu.make_pass("light_spread", [gpu.tex(src), gpu.tex(light_b), AnyFireGpu.image(_light)], gq),
		"blocks": gpu.make_pass("light_blocks", [AnyFireGpu.ubo(_params), gpu.tex(_light), AnyFireGpu.image(blocks_t)], AnyFireGpu.groups(sixteenth)),
		"sun": gpu.make_pass("light_sun", [AnyFireGpu.ubo(_params), gpu.tex(_gas), AnyFireGpu.image(shade_t)], gh),
		"stats": gpu.make_pass("light_stats", [AnyFireGpu.ubo(_params), gpu.tex(src), AnyFireGpu.ssbo(_stats)], Vector3i(1, 1, 1)),
	}
	(_passes.spread_a as AnyFireGpu.Pass).push = PackedFloat32Array([0, 0, 0, 0]).to_byte_array()
	(_passes.spread_b as AnyFireGpu.Pass).push = PackedFloat32Array([1, 0, 0, 0]).to_byte_array()
	_src = src
	_bind_field(_empty_field)
	gas.texture_rd_rid = _gas
	light.texture_rd_rid = _light
	blocks.texture_rd_rid = blocks_t
	shade.texture_rd_rid = shade_t
	velocity.texture_rd_rid = _vel
	ready = true


## The two passes that read the burn field of an AnyFireBurnable are rebuilt when it changes.
func _bind_field(field: RID) -> void:
	if _field == field and _passes.has("react"):
		return
	_field = field
	gpu.free_pass(_passes.get("react"))
	gpu.free_pass(_passes.get("gather"))
	@warning_ignore("integer_division")
	var quarter := cells / 4
	_passes["react"] = gpu.make_pass("gas_react", [AnyFireGpu.ubo(_params), gpu.tex(_gas), gpu.tex(_vel), gpu.tex_repeat(gpu.noise), gpu.tex(_light),
		gpu.tex(_fwd), gpu.tex(field), AnyFireGpu.image(_next)], AnyFireGpu.groups(cells))
	_passes["gather"] = gpu.make_pass("light_gather", [AnyFireGpu.ubo(_params), gpu.tex(_gas), gpu.tex_repeat(gpu.noise), gpu.tex(field),
		AnyFireGpu.image(_src)], AnyFireGpu.groups(quarter))


## Render thread: one step. `params` mirrors vol_common.glslinc. `last`: the one that will be
## drawn this frame. `slabs` > 0 also reads the light statistics back.
func step(params: PackedByteArray, iterations: int, last: bool, sun: bool, slabs: int, field: RID, frame: Transform3D) -> void:
	if not ready:
		create()
		if not ready:
			return
	var rd := gpu.rd
	rd.capture_timestamp("anyfire:volume")
	_bind_field(field if field.is_valid() else _empty_field)
	rd.buffer_update(_params, 0, params.size(), params)
	# the light pass also builds the occupancy mask, so it runs first: a new emitter is seen
	# in the same step
	gpu.run(_passes.gather)
	gpu.run(_passes.spread_a)
	gpu.run(_passes.spread_b)
	gpu.run(_passes.forward)
	gpu.run(_passes.react)
	rd.texture_copy(_next, _gas, Vector3.ZERO, Vector3.ZERO, Vector3(cells), 0, 0, 0, 0)
	gpu.run(_passes.curl)
	gpu.run(_passes.vortex)
	gpu.run(_passes.move)
	gpu.run(_passes.divergence)
	gpu.run_pressure(_passes.pressure, iterations, 1.7)
	gpu.run(_passes.project)
	if last:
		gpu.run(_passes.blocks)
		if sun:
			gpu.run(_passes.sun)
	if slabs > 0 and not _pending:
		(_passes.stats as AnyFireGpu.Pass).groups = Vector3i(slabs, 1, 1)
		gpu.run(_passes.stats)
		_pending = true
		rd.buffer_get_data_async(_stats, _on_stats.bind(_epoch, frame))
	rd.capture_timestamp("anyfire:volume_end")


func _on_stats(bytes: PackedByteArray, epoch: int, frame: Transform3D) -> void:
	_pending = false
	if epoch != _epoch:
		return
	stats = bytes.to_float32_array()
	stats_frame = frame
	stats_serial += 1


## Render thread: empties the box so another fire can use it.
func reset() -> void:
	_epoch += 1
	_pending = false
	stats.fill(0.0)
	stats_serial = 0
	if ready:
		for t in _tex:
			gpu.clear(t)


func dispose() -> void:
	_epoch += 1
	for t: Texture3DRD in [gas, light, blocks, shade, velocity]:
		t.texture_rd_rid = RID()
	if not gpu.ok:
		return
	for k in _passes:
		gpu.free_pass(_passes[k])
	_passes.clear()
	for t in _tex:
		gpu.free_rid(t)
	_tex.clear()
	gpu.free_rid(_params)
	gpu.free_rid(_stats)
	ready = false

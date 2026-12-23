class_name AnyFireGpu
extends RefCounted
## Thin layer over the main RenderingDevice: loads the compute shaders (.glsl, imported by
## Godot, so they are exported with the game), creates textures and buffers and runs passes.
## Internal: games use AnyFire, AnyFireBurnable and AnyFireServer.

const DIR := "res://addons/anyfire/shaders/compute/"
const RGBA16F := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const RG16F := RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
const R16F := RenderingDevice.DATA_FORMAT_R16_SFLOAT
const R32F := RenderingDevice.DATA_FORMAT_R32_SFLOAT
const RGBA8 := RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
const USAGE := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT


## One dispatch: pipeline + uniform set + number of groups.
class Pass:
	var name: String
	var pipeline: RID
	var uniform_set: RID
	var groups: Vector3i
	## push constant, when the shader has one
	var push := PackedByteArray()


var rd: RenderingDevice
var ok := false
var linear_clamp: RID
var linear_repeat: RID
var nearest: RID
var noise: RID

## Resources of the AnyFireBurnable nodes: {name: RID or Pass}. Freed with this object.
var guests: Array[Dictionary] = []

var _shaders := {}
var _pipelines := {}
var _owned: Array[RID] = []


func _init() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		return
	linear_clamp = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	linear_repeat = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)
	nearest = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	noise = texture(Vector3i(64, 64, 64), RGBA8, "anyfire_noise")
	_owned.append(noise)
	ok = true
	var p := make_pass("noise", [image(noise)], Vector3i(16, 16, 16))
	run(p)
	free_pass(p)


func _sampler(filter: RenderingDevice.SamplerFilter, repeat: RenderingDevice.SamplerRepeatMode) -> RID:
	var s := RDSamplerState.new()
	s.min_filter = filter
	s.mag_filter = filter
	s.repeat_u = repeat
	s.repeat_v = repeat
	s.repeat_w = repeat
	var rid := rd.sampler_create(s)
	_owned.append(rid)
	return rid


# ---- resources -------------------------------------------------------------------------

## 3D texture, or a 2D array when `layers` > 0 (size.z is then ignored).
func texture(size: Vector3i, format: RenderingDevice.DataFormat, tex_name: String, layers := 0) -> RID:
	var f := RDTextureFormat.new()
	f.width = size.x
	f.height = size.y
	if layers > 0:
		f.texture_type = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
		f.array_layers = layers
	else:
		f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
		f.depth = size.z
	f.format = format
	f.usage_bits = USAGE
	var rid := rd.texture_create(f, RDTextureView.new(), [])
	rd.set_resource_name(rid, tex_name)
	rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, maxi(layers, 1))
	return rid


func clear(tex: RID, layer := 0, layers := 1) -> void:
	rd.texture_clear(tex, Color(0, 0, 0, 0), 0, 1, layer, layers)


func uniform_buffer(floats: int) -> RID:
	var z := PackedByteArray()
	z.resize(floats * 4)
	return rd.uniform_buffer_create(z.size(), z)


func storage_buffer(floats: int) -> RID:
	var z := PackedByteArray()
	z.resize(floats * 4)
	return rd.storage_buffer_create(z.size(), z)


func free_rid(rid: RID) -> void:
	if rid.is_valid():
		rd.free_rid(rid)


# ---- uniforms: the binding is the position in the list given to make_pass() ------------------

static func _uniform(type: RenderingDevice.UniformType, ids: Array) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = type
	for id: RID in ids:
		u.add_id(id)
	return u


static func ubo(buffer: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, [buffer])


static func ssbo(buffer: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffer])


static func image(tex: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_IMAGE, [tex])


## Linear, clamped to the edge.
func tex(t: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [linear_clamp, t])


func tex_repeat(t: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [linear_repeat, t])


func tex_nearest(t: RID) -> RDUniform:
	return _uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [nearest, t])


# ---- passes ------------------------------------------------------------------------------

func shader(shader_name: String) -> RID:
	if _shaders.has(shader_name):
		return _shaders[shader_name]
	var rid := RID()
	var file := load(DIR + shader_name + ".glsl") as RDShaderFile
	if file == null:
		push_error("AnyFire: missing compute shader " + shader_name)
	else:
		var spirv := file.get_spirv()
		if spirv == null or spirv.compile_error_compute != "":
			push_error("AnyFire: %s.glsl: %s %s" % [shader_name, file.base_error, spirv.compile_error_compute if spirv != null else ""])
		else:
			rid = rd.shader_create_from_spirv(spirv, "anyfire_" + shader_name)
			_pipelines[rid] = rd.compute_pipeline_create(rid)
	_shaders[shader_name] = rid
	return rid


func make_pass(shader_name: String, uniforms: Array, groups: Vector3i) -> Pass:
	var p := Pass.new()
	p.name = shader_name
	p.groups = groups
	var sh := shader(shader_name)
	if not sh.is_valid():
		return p
	p.pipeline = _pipelines[sh]
	var list: Array[RDUniform] = []
	for i in uniforms.size():
		var u: RDUniform = uniforms[i]
		u.binding = i
		list.append(u)
	p.uniform_set = rd.uniform_set_create(list, sh, 0)
	return p


func run(p: Pass) -> void:
	if not p.uniform_set.is_valid():
		return
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, p.pipeline)
	rd.compute_list_bind_uniform_set(cl, p.uniform_set, 0)
	if not p.push.is_empty():
		rd.compute_list_set_push_constant(cl, p.push, p.push.size())
	rd.compute_list_dispatch(cl, p.groups.x, p.groups.y, p.groups.z)
	rd.compute_list_end()


## Red-black relaxation: `iterations` pairs of dispatches in place, with a barrier in between.
func run_pressure(p: Pass, iterations: int, omega: float) -> void:
	if not p.uniform_set.is_valid():
		return
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, p.pipeline)
	rd.compute_list_bind_uniform_set(cl, p.uniform_set, 0)
	for i in iterations:
		# the last sweep does not over-relax: it leaves no checkerboard behind
		var w := omega if i < iterations - 1 else 1.0
		for colour in 2:
			var push := PackedFloat32Array([colour, w, 0.0, 0.0]).to_byte_array()
			rd.compute_list_set_push_constant(cl, push, 16)
			rd.compute_list_dispatch(cl, p.groups.x, p.groups.y, p.groups.z)
			rd.compute_list_add_barrier(cl)
	rd.compute_list_end()


func free_pass(p: Pass) -> void:
	if p != null and p.uniform_set.is_valid() and rd.uniform_set_is_valid(p.uniform_set):
		rd.free_rid(p.uniform_set)


static func groups(size: Vector3i, local := 4) -> Vector3i:
	@warning_ignore("integer_division")
	return Vector3i((size.x + local - 1) / local, (size.y + local - 1) / local, (size.z + local - 1) / local)


func free_guest(g: Dictionary) -> void:
	guests.erase(g)
	# the wrappers let go first: a material must never see a texture that is gone
	for k in g:
		if g[k] is Texture3DRD:
			(g[k] as Texture3DRD).texture_rd_rid = RID()
	for k in g:
		if g[k] is Pass:
			free_pass(g[k])
	for k in g:
		if g[k] is RID:
			free_rid(g[k])


func dispose() -> void:
	if rd == null:
		return
	for g: Dictionary in guests.duplicate():
		free_guest(g)
	for sh: RID in _pipelines:
		free_rid(_pipelines[sh])
		free_rid(sh)
	for i in range(_owned.size() - 1, -1, -1):
		free_rid(_owned[i])
	_owned.clear()
	_pipelines.clear()
	_shaders.clear()
	ok = false

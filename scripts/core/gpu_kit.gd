class_name GpuKit
extends RefCounted
## Camada fina sobre o RenderingDevice principal: compila os .comp (texto, com
## #include e #define), cria texturas/buffers e monta "passes" de compute.
##
## Convenções (ver CLAUDE.md):
##  - bindings de um passe = posição na lista passada a make_pass()
##  - um compute list por passe (run)
##  - tudo que é criado aqui é liberado em free_all(), na ordem inversa

const SHADER_DIR := "res://shaders/compute/"

const F_RGBA16F := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const F_RGBA32F := RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
const F_RGBA8 := RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
const F_R32F := RenderingDevice.DATA_FORMAT_R32_SFLOAT
const F_RG32F := RenderingDevice.DATA_FORMAT_R32G32_SFLOAT

## nome do formato no GLSL (qualificador de imagem) para cada formato usado
const GLSL_FORMAT: Dictionary = {
	F_RGBA16F: "rgba16f", F_RGBA32F: "rgba32f", F_RGBA8: "rgba8", F_R32F: "r32f", F_RG32F: "rg32f",
}

const USAGE_FIELD := RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT \
		| RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT


class Pass:
	var name: String
	var pipeline: RID
	var uniform_set: RID
	var groups: Vector3i


var rd: RenderingDevice
var linear_clamp: RID
var linear_repeat: RID
var nearest_clamp: RID
## repete em U (azimute) e trava em V: mapa de forma da pedra
var linear_wrap_u: RID

var _owned: Array[RID] = []
var _sets: Array[RID] = []
var _shaders: Dictionary = {}
var _pipelines: Dictionary = {}
var ok := true


func _init() -> void:
	rd = RenderingServer.get_rendering_device()
	if rd == null:
		ok = false
		push_error("GpuKit: sem RenderingDevice (use o renderizador Forward+ e rode com janela).")
		return
	linear_clamp = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	linear_repeat = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT)
	nearest_clamp = _sampler(RenderingDevice.SAMPLER_FILTER_NEAREST, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)
	linear_wrap_u = _sampler(RenderingDevice.SAMPLER_FILTER_LINEAR, RenderingDevice.SAMPLER_REPEAT_MODE_REPEAT, RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE)


func _sampler(filter: RenderingDevice.SamplerFilter, repeat_u: RenderingDevice.SamplerRepeatMode, repeat_vw: RenderingDevice.SamplerRepeatMode) -> RID:
	var s := RDSamplerState.new()
	s.min_filter = filter
	s.mag_filter = filter
	s.mip_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	s.repeat_u = repeat_u
	s.repeat_v = repeat_vw
	s.repeat_w = repeat_vw
	return own(rd.sampler_create(s))


func own(rid: RID) -> RID:
	_owned.append(rid)
	return rid


# ---- texturas e buffers ------------------------------------------------

func texture_3d(size: Vector3i, format: RenderingDevice.DataFormat, tex_name: String) -> RID:
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	f.width = size.x
	f.height = size.y
	f.depth = size.z
	f.format = format
	f.usage_bits = USAGE_FIELD
	var rid := own(rd.texture_create(f, RDTextureView.new(), []))
	rd.set_resource_name(rid, tex_name)
	return rid


func texture_2d(size: Vector2i, format: RenderingDevice.DataFormat, tex_name: String, data: PackedByteArray = PackedByteArray()) -> RID:
	var f := RDTextureFormat.new()
	f.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	f.width = size.x
	f.height = size.y
	f.format = format
	f.usage_bits = USAGE_FIELD
	var layers: Array[PackedByteArray] = []
	if not data.is_empty():
		layers.append(data)
	var rid := own(rd.texture_create(f, RDTextureView.new(), layers))
	rd.set_resource_name(rid, tex_name)
	return rid


func uniform_buffer(bytes: PackedByteArray) -> RID:
	return own(rd.uniform_buffer_create(bytes.size(), bytes))


func storage_buffer(bytes: PackedByteArray) -> RID:
	return own(rd.storage_buffer_create(bytes.size(), bytes))


func update_buffer(buffer: RID, bytes: PackedByteArray) -> void:
	rd.buffer_update(buffer, 0, bytes.size(), bytes)


## Texture3DRD / Texture2DRD para usar a textura do RD em materiais e partículas.
static func as_texture_3d(rid: RID) -> Texture3DRD:
	var t := Texture3DRD.new()
	t.texture_rd_rid = rid
	return t


static func as_texture_2d(rid: RID) -> Texture2DRD:
	var t := Texture2DRD.new()
	t.texture_rd_rid = rid
	return t


# ---- uniforms (o binding é atribuído em make_pass) ----------------------

static func ubo(buffer: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	u.add_id(buffer)
	return u


static func ssbo(buffer: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	u.add_id(buffer)
	return u


## textura amostrada (sampler + textura)
static func tex(sampler: RID, texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.add_id(sampler)
	u.add_id(texture)
	return u


## estrutura de aceleração de ray tracing (TLAS), para rayQueryEXT
static func accel(tlas: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE
	u.add_id(tlas)
	return u


## imagem de saída (imageStore)
static func img(texture: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.add_id(texture)
	return u


# ---- shaders -------------------------------------------------------------

static func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("GpuKit: não abriu " + path)
		return ""
	return f.get_as_text()


static func _expand(text: String, depth: int = 0) -> String:
	if depth > 6:
		return text
	var out := PackedStringArray()
	for line in text.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.begins_with("#include"):
			var a := trimmed.find("\"")
			var b := trimmed.rfind("\"")
			if a >= 0 and b > a:
				out.append(_expand(_read(SHADER_DIR + trimmed.substr(a + 1, b - a - 1)), depth + 1))
				continue
		out.append(line)
	return "\n".join(out)


## Compila shaders/compute/<name>.comp. `defines` vira linhas #define logo depois do #version.
func shader(shader_name: String, defines: Dictionary = {}) -> RID:
	var key := shader_name
	for d: String in defines:
		key += "|%s=%s" % [d, str(defines[d])]
	if _shaders.has(key):
		return _shaders[key]

	# 460 por causa do GL_EXT_ray_query (light_rt.comp); os demais kernels são GLSL 450 puro
	var header := "#version 460\n"
	for d: String in defines:
		header += "#define %s %s\n" % [d, str(defines[d])]
	var source := header + _expand(_read(SHADER_DIR + shader_name + ".comp"))

	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = source
	var spirv := rd.shader_compile_spirv_from_source(src, false)
	var rid := RID()
	if spirv.compile_error_compute != "":
		ok = false
		_dump_failed(key, source, spirv.compile_error_compute)
	else:
		rid = own(rd.shader_create_from_spirv(spirv, key))
		if not rid.is_valid():
			ok = false
			push_error("GpuKit: shader_create_from_spirv falhou em " + key)
	_shaders[key] = rid
	return rid


func _dump_failed(key: String, source: String, error: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://shader_debug")
	var path := "user://shader_debug/%s.txt" % key.validate_filename()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		var n := 1
		for line in source.split("\n"):
			f.store_line("%4d  %s" % [n, line])
			n += 1
	push_error("GpuKit: erro ao compilar %s\n%s\nfonte expandido: %s" % [key, error, ProjectSettings.globalize_path(path)])


## Passe de compute. `groups` = número de grupos de trabalho por eixo.
func make_pass(shader_name: String, uniforms: Array, groups: Vector3i, defines: Dictionary = {}, pass_name: String = "") -> Pass:
	var p := Pass.new()
	p.name = pass_name if pass_name != "" else shader_name
	p.groups = groups
	var sh := shader(shader_name, defines)
	if not sh.is_valid():
		return p
	if not _pipelines.has(sh):
		_pipelines[sh] = own(rd.compute_pipeline_create(sh))
	p.pipeline = _pipelines[sh]

	var list: Array[RDUniform] = []
	for i in uniforms.size():
		var u: RDUniform = uniforms[i]
		u.binding = i
		list.append(u)
	p.uniform_set = rd.uniform_set_create(list, sh, 0)
	_sets.append(p.uniform_set)
	if not p.uniform_set.is_valid():
		ok = false
		push_error("GpuKit: uniform set inválido no passe " + p.name)
	return p


func run(p: Pass) -> void:
	if not p.uniform_set.is_valid():
		return
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, p.pipeline)
	rd.compute_list_bind_uniform_set(cl, p.uniform_set, 0)
	rd.compute_list_dispatch(cl, p.groups.x, p.groups.y, p.groups.z)
	rd.compute_list_end()


func run_all(passes: Array[Pass]) -> void:
	for p in passes:
		run(p)


static func groups_3d(size: Vector3i, local: int = 4) -> Vector3i:
	return Vector3i(ceili(size.x / float(local)), ceili(size.y / float(local)), ceili(size.z / float(local)))


static func groups_2d(size: Vector2i, local: int = 8) -> Vector3i:
	return Vector3i(ceili(size.x / float(local)), ceili(size.y / float(local)), 1)


## Zera uma textura 3D (textura recém-criada tem lixo). `format` = o formato com que foi criada.
func clear_3d(texture: RID, size: Vector3i, format: RenderingDevice.DataFormat = F_RGBA16F) -> void:
	var p := make_pass("clear3d", [img(texture)], groups_3d(size), {"FMT": GLSL_FORMAT[format]}, "clear3d")
	run(p)
	release_pass(p)


func clear_2d(texture: RID, size: Vector2i, format: RenderingDevice.DataFormat = F_RGBA16F, value := Color(0, 0, 0, 0)) -> void:
	var defines := {"FMT": GLSL_FORMAT[format]}
	if value != Color(0, 0, 0, 0):
		defines["VALUE"] = "vec4(%f, %f, %f, %f)" % [value.r, value.g, value.b, value.a]
	var p := make_pass("clear2d", [img(texture)], groups_2d(size), defines, "clear2d")
	run(p)
	release_pass(p)


## Libera um recurso antes da hora (ex.: alvo do raymarch ao redimensionar a janela).
## Os uniform sets que dependem dele morrem junto (o RD cuida disso).
func release(rid: RID) -> void:
	var i := _owned.find(rid)
	if i >= 0:
		_owned.remove_at(i)
	if rid.is_valid():
		rd.free_rid(rid)


func release_pass(p: Pass) -> void:
	if p == null:
		return
	_sets.erase(p.uniform_set)
	if p.uniform_set.is_valid() and rd.uniform_set_is_valid(p.uniform_set):
		rd.free_rid(p.uniform_set)
	p.uniform_set = RID()


func free_all() -> void:
	if rd == null:
		return
	for s in _sets:
		if s.is_valid() and rd.uniform_set_is_valid(s):
			rd.free_rid(s)
	_sets.clear()
	for i in range(_owned.size() - 1, -1, -1):
		var rid := _owned[i]
		if rid.is_valid():
			rd.free_rid(rid)
	_owned.clear()
	_shaders.clear()
	_pipelines.clear()

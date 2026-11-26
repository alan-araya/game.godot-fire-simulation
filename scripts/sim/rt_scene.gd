class_name RtScene
extends RefCounted
## Cena de ray tracing por hardware: uma estrutura de aceleração (TLAS) com a
## geometria sólida que faz sombra na luz do fogo (dragão e pedra).
##
## Usa a API experimental de ray tracing do RenderingDevice (Godot 4.8):
##   - cada malha vira um BLAS; malhas que se deformam são refeitas quando mudam
##   - a TLAS é refeita todo frame com a transformação atual de cada nó
##   - os kernels consultam a TLAS com rayQueryEXT (GL_EXT_ray_query), em compute
##
## A TLAS exige que cada instância aponte para uma faixa da tabela de hit shaders,
## e essa tabela só existe a partir de um pipeline de ray tracing. Como aqui só há
## ray query, o pipeline é mínimo e nunca é disparado: existe para a tabela existir.
## (Conferido com tools/rt_probe.gd: sem a faixa, tlas_build falha.)

const _RAYGEN := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadEXT float payload;
void main() { payload = 0.0; }
"""
const _MISS := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT float payload;
void main() { payload = 0.0; }
"""
const _CLOSEST_HIT := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT float payload;
void main() { payload = 1.0; }
"""

const MAX_INSTANCES := 48
const BUFFER_BITS := RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT \
		| RenderingDevice.BUFFER_CREATION_AS_STORAGE_BIT | RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT


class Item:
	var blas: RID
	var vertex_buffer: RID
	var node: Node3D
	var enabled := true
	var dirty := false
	var sbt_range := 0


var kit: GpuKit
var rd: RenderingDevice
## falso se a GPU ou o driver não expõem ray query: nesse caso ninguém usa a TLAS
var supported := false
var tlas: RID
var items: Array[Item] = []

var _hit_sbt: RID


func _init(p_kit: GpuKit) -> void:
	kit = p_kit
	rd = kit.rd
	if rd == null or not rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY) \
			or not rd.has_feature(RenderingDevice.SUPPORTS_RAYTRACING_PIPELINE):
		return

	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_raygen = _RAYGEN
	src.source_miss = _MISS
	src.source_closest_hit = _CLOSEST_HIT
	var spirv := rd.shader_compile_spirv_from_source(src, false)
	for stage: RenderingDevice.ShaderStage in [RenderingDevice.SHADER_STAGE_RAYGEN, RenderingDevice.SHADER_STAGE_MISS, RenderingDevice.SHADER_STAGE_CLOSEST_HIT]:
		if spirv.get_stage_compile_error(stage) != "":
			push_warning("RtScene: shader do pipeline não compilou: " + spirv.get_stage_compile_error(stage))
			return
	var shader := kit.own(rd.shader_create_from_spirv(spirv, "rt_scene_pipeline"))
	if not shader.is_valid():
		return
	var stage_shader := RDPipelineShader.new()
	stage_shader.shader = shader
	var group := RDHitGroup.new()
	group.closest_hit_shader = stage_shader
	var pipeline := kit.own(rd.raytracing_pipeline_create([stage_shader], [stage_shader], [group], 1))
	if not pipeline.is_valid():
		return
	# (a tabela é liberada junto com o pipeline)
	_hit_sbt = rd.hit_sbt_create(pipeline, MAX_INSTANCES)
	tlas = kit.own(rd.tlas_create(MAX_INSTANCES, RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT))
	supported = _hit_sbt.is_valid() and tlas.is_valid()


## Malha rígida: os vértices não mudam, só a transformação do nó.
func add_mesh(positions: PackedVector3Array, indices: PackedInt32Array, node: Node3D) -> int:
	if not supported or positions.is_empty() or indices.is_empty():
		return -1
	var id := add_dynamic(positions.size(), 12, indices, node)
	if id >= 0:
		update_vertices(id, positions.to_byte_array())
	return id


## Malha que se deforma. `stride` = bytes por vértice (12 = vec3 float; 16 = vec4 de um
## buffer std430 escrito por compute). Quem escreve os vértices chama mark_dirty().
func add_dynamic(vertex_count: int, stride: int, indices: PackedInt32Array, node: Node3D) -> int:
	if not supported or items.size() >= MAX_INSTANCES:
		return -1
	var item := Item.new()
	item.node = node
	var zero := PackedByteArray()
	zero.resize(vertex_count * stride)
	item.vertex_buffer = kit.own(rd.vertex_buffer_create(zero.size(), zero, BUFFER_BITS))
	var index_bytes := indices.to_byte_array()
	var index_buffer := kit.own(rd.index_buffer_create(indices.size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, index_bytes, false, BUFFER_BITS))

	var geo := RDAccelerationStructureGeometry.new()
	geo.vertex_buffer = item.vertex_buffer
	geo.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	geo.vertex_stride = stride
	geo.vertex_count = vertex_count
	geo.index_buffer = index_buffer
	geo.index_count = indices.size()
	geo.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	item.blas = kit.own(rd.blas_create([geo], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT))
	item.sbt_range = rd.hit_sbt_range_alloc(_hit_sbt, 1)
	rd.hit_sbt_range_update(_hit_sbt, item.sbt_range, 0, PackedInt32Array([0]))
	item.dirty = true
	items.append(item)
	return items.size() - 1


func vertex_buffer(id: int) -> RID:
	return items[id].vertex_buffer if id >= 0 else RID()


## Vértices recalculados na CPU (corpo do dragão). Chamar na thread de render.
func update_vertices(id: int, bytes: PackedByteArray) -> void:
	if id < 0:
		return
	rd.buffer_update(items[id].vertex_buffer, 0, bytes.size(), bytes)
	items[id].dirty = true


func mark_dirty(id: int) -> void:
	if id >= 0:
		items[id].dirty = true


func set_enabled(id: int, on: bool) -> void:
	if id >= 0:
		items[id].enabled = on


## Transformações atuais dos nós (thread principal), para passar a build().
func capture_transforms() -> Array[Transform3D]:
	var out: Array[Transform3D] = []
	for item in items:
		out.append(item.node.global_transform if (item.node != null and item.node.is_inside_tree()) else Transform3D.IDENTITY)
	return out


## Refaz os BLAS que mudaram e a TLAS. Chamar na thread de render, antes dos kernels que a usam.
func build(transforms: Array[Transform3D]) -> void:
	if not supported:
		return
	var instances: Array[RDAccelerationStructureInstance] = []
	for i in items.size():
		var item := items[i]
		if item.dirty:
			rd.blas_build(item.blas)
			item.dirty = false
		if not item.enabled:
			continue
		var inst := RDAccelerationStructureInstance.new()
		inst.blas = item.blas
		inst.transform = transforms[i] if i < transforms.size() else Transform3D.IDENTITY
		inst.hit_sbt_range = item.sbt_range
		# sombra não tem lado: qualquer face bloqueia
		inst.flags = RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT
		instances.append(inst)
	rd.tlas_build(tlas, instances)

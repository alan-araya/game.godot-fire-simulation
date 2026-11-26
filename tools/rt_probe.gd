extends SceneTree
# Sonda de ray tracing por hardware no RenderingDevice:
#   1. a GPU expõe ray query?  2. um compute shader com rayQueryEXT compila e roda?
#   3. refazer o BLAS depois de mudar o buffer de vértices funciona?
# Uso: godot --path . --script tools/rt_probe.gd

const SHADER := """#version 460
#extension GL_EXT_ray_query : require
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform accelerationStructureEXT tlas;
layout(set = 0, binding = 1, rgba16f) uniform writeonly image2D dst;
void main() {
	ivec2 c = ivec2(gl_GlobalInvocationID.xy);
	vec2 uv = (vec2(c) + 0.5) / vec2(imageSize(dst));
	vec3 origin = vec3(uv * 2.0 - 1.0, 1.0);
	rayQueryEXT rq;
	rayQueryInitializeEXT(rq, tlas, gl_RayFlagsTerminateOnFirstHitEXT | gl_RayFlagsOpaqueEXT, 0xFF, origin, 0.001, vec3(0.0, 0.0, -1.0), 10.0);
	while (rayQueryProceedEXT(rq)) {}
	bool hit = rayQueryGetIntersectionTypeEXT(rq, true) != gl_RayQueryCommittedIntersectionNoneEXT;
	imageStore(dst, c, vec4(hit ? 1.0 : 0.0));
}
"""

const RAYGEN := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadEXT float payload;
layout(set = 0, binding = 0) uniform accelerationStructureEXT tlas;
layout(set = 0, binding = 1, rgba16f) uniform writeonly image2D dst;
void main() {
	vec2 uv = (vec2(gl_LaunchIDEXT.xy) + 0.5) / vec2(gl_LaunchSizeEXT.xy);
	payload = 1.0;
	traceRayEXT(tlas, gl_RayFlagsTerminateOnFirstHitEXT | gl_RayFlagsOpaqueEXT | gl_RayFlagsSkipClosestHitShaderEXT,
		0xFF, 0, 0, 0, vec3(uv * 2.0 - 1.0, 1.0), 0.001, vec3(0.0, 0.0, -1.0), 10.0, 0);
	imageStore(dst, ivec2(gl_LaunchIDEXT.xy), vec4(payload));
}
"""
const MISS := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT float payload;
void main() { payload = 0.0; }
"""
const CLOSEST_HIT := """#version 460
#extension GL_EXT_ray_tracing : require
layout(location = 0) rayPayloadInEXT float payload;
void main() { payload = 1.0; }
"""


func _initialize() -> void:
	var rd := RenderingServer.get_rendering_device()
	print("RT ray_query=%s pipeline=%s device_address=%s · %s" % [
		rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY), rd.has_feature(RenderingDevice.SUPPORTS_RAYTRACING_PIPELINE),
		rd.has_feature(RenderingDevice.SUPPORTS_BUFFER_DEVICE_ADDRESS), rd.get_device_name()])
	if not rd.has_feature(RenderingDevice.SUPPORTS_RAY_QUERY):
		quit()
		return

	var bits := RenderingDevice.BUFFER_CREATION_ACCELERATION_STRUCTURE_BUILD_INPUT_READ_ONLY_BIT | RenderingDevice.BUFFER_CREATION_AS_STORAGE_BIT | RenderingDevice.BUFFER_CREATION_DEVICE_ADDRESS_BIT
	# um triângulo que cobre metade do quadrado [-1,1]²
	var verts := PackedFloat32Array([-1, -1, 0, 1, -1, 0, -1, 1, 0]).to_byte_array()
	var indices := PackedInt32Array([0, 1, 2]).to_byte_array()
	var vb := rd.vertex_buffer_create(verts.size(), verts, bits)
	var ib := rd.index_buffer_create(3, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32, indices, false, bits)
	var geo := RDAccelerationStructureGeometry.new()
	geo.vertex_buffer = vb
	geo.vertex_format = RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT
	geo.vertex_stride = 12
	geo.vertex_count = 3
	geo.index_buffer = ib
	geo.index_count = 3
	geo.flags = RenderingDevice.ACCELERATION_STRUCTURE_GEOMETRY_OPAQUE_BIT
	var blas := rd.blas_create([geo], RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_BUILD_BIT)
	print("blas valid=%s build=%d" % [blas.is_valid(), rd.blas_build(blas)])
	# A TLAS exige que cada instância aponte para uma faixa válida da tabela de hit
	# shaders, e a tabela só existe a partir de um pipeline de ray tracing.
	var rt_src := RDShaderSource.new()
	rt_src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	rt_src.source_raygen = RAYGEN
	rt_src.source_miss = MISS
	rt_src.source_closest_hit = CLOSEST_HIT
	var rt_spirv := rd.shader_compile_spirv_from_source(rt_src, false)
	for stage in [RenderingDevice.SHADER_STAGE_RAYGEN, RenderingDevice.SHADER_STAGE_MISS, RenderingDevice.SHADER_STAGE_CLOSEST_HIT]:
		if rt_spirv.get_stage_compile_error(stage) != "":
			print("RT COMPILE ERROR estágio %d: %s" % [stage, rt_spirv.get_stage_compile_error(stage)])
	var rt_shader := rd.shader_create_from_spirv(rt_spirv, "rt_probe_pipeline")
	var stage_shader := RDPipelineShader.new()
	stage_shader.shader = rt_shader
	var group := RDHitGroup.new()
	group.closest_hit_shader = stage_shader
	var rt_pipeline := rd.raytracing_pipeline_create([stage_shader], [stage_shader], [group], 1)
	var sbt := rd.hit_sbt_create(rt_pipeline, 4)
	var sbt_range := rd.hit_sbt_range_alloc(sbt, 1)
	print("rt shader valid=%s pipeline valid=%s sbt valid=%s range=%d update=%d" % [
		rt_shader.is_valid(), rt_pipeline.is_valid(), sbt.is_valid(), sbt_range, rd.hit_sbt_range_update(sbt, sbt_range, 0, PackedInt32Array([0]))])

	var tlas := rd.tlas_create(4, RenderingDevice.ACCELERATION_STRUCTURE_PREFER_FAST_TRACE_BIT)
	var inst := RDAccelerationStructureInstance.new()
	inst.blas = blas
	inst.hit_sbt_range = sbt_range
	inst.flags = RenderingDevice.ACCELERATION_STRUCTURE_INSTANCE_TRIANGLE_FACING_CULL_DISABLE_BIT
	print("tlas valid=%s build=%d" % [tlas.is_valid(), rd.tlas_build(tlas, [inst])])

	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = SHADER
	var spirv := rd.shader_compile_spirv_from_source(src, false)
	if spirv.compile_error_compute != "":
		print("COMPILE ERROR: ", spirv.compile_error_compute)
		quit()
		return
	var shader := rd.shader_create_from_spirv(spirv, "rt_probe")
	var pipeline := rd.compute_pipeline_create(shader)
	var fmt := RDTextureFormat.new()
	fmt.width = 64
	fmt.height = 64
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	var tex := rd.texture_create(fmt, RDTextureView.new(), [])
	var u0 := RDUniform.new()
	u0.uniform_type = RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE
	u0.binding = 0
	u0.add_id(tlas)
	var u1 := RDUniform.new()
	u1.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u1.binding = 1
	u1.add_id(tex)
	var uset := rd.uniform_set_create([u0, u1], shader, 0)
	print("pipeline valid=%s uniform set valid=%s" % [pipeline.is_valid(), uset.is_valid()])

	print("acertos com o triângulo no lugar: %.3f (esperado ~0.5)" % _trace(rd, pipeline, uset, tex))

	# move o triângulo para longe e refaz BLAS e TLAS
	var away := PackedFloat32Array([50, 50, 0, 51, 50, 0, 50, 51, 0]).to_byte_array()
	rd.buffer_update(vb, 0, away.size(), away)
	print("rebuild blas=%d tlas=%d" % [rd.blas_build(blas), rd.tlas_build(tlas, [inst])])
	print("acertos depois de mover: %.3f (esperado 0)" % _trace(rd, pipeline, uset, tex))

	# instância com transformação: traz o triângulo de volta só pela TLAS
	inst.transform = Transform3D(Basis.IDENTITY, Vector3(-51, -51, 0))
	print("rebuild tlas=%d" % rd.tlas_build(tlas, [inst]))
	print("acertos com a instância transladada: %.3f (esperado ~0.125: sobra um oitavo do quadrado)" % _trace(rd, pipeline, uset, tex))

	# o mesmo teste pelo pipeline de ray tracing (raygen + miss)
	var r0 := RDUniform.new()
	r0.uniform_type = RenderingDevice.UNIFORM_TYPE_ACCELERATION_STRUCTURE
	r0.binding = 0
	r0.add_id(tlas)
	var r1 := RDUniform.new()
	r1.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	r1.binding = 1
	r1.add_id(tex)
	var rt_set := rd.uniform_set_create([r0, r1], rt_shader, 0)
	var list := rd.raytracing_list_begin()
	rd.raytracing_list_bind_raytracing_pipeline(list, rt_pipeline)
	rd.raytracing_list_bind_uniform_set(list, rt_set, 0)
	rd.raytracing_list_trace_rays(list, 0, sbt, 64, 64, 1)
	rd.raytracing_list_end()
	print("pipeline de ray tracing: acertos %.3f (esperado ~0.5)" % _count(rd, tex))
	quit()


func _trace(rd: RenderingDevice, pipeline: RID, uset: RID, tex: RID) -> float:
	var cl := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(cl, pipeline)
	rd.compute_list_bind_uniform_set(cl, uset, 0)
	rd.compute_list_dispatch(cl, 8, 8, 1)
	rd.compute_list_end()
	return _count(rd, tex)


func _count(rd: RenderingDevice, tex: RID) -> float:
	var data := rd.texture_get_data(tex, 0)
	var hits := 0
	for i in 64 * 64:
		if data.decode_half(i * 8) > 0.5:
			hits += 1
	return hits / 4096.0

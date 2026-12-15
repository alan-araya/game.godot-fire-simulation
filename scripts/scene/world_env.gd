class_name WorldEnv
extends RefCounted
## Céu, lua, chão, silhueta de montanhas e o pós-processamento (glow + ACES).
##
## Conversão das luzes do three.js: lá a intensidade entra dividida por π no
## difuso; no Godot não. Então energia do Godot = intensidade do three / π.

const SKY_SHADER := preload("res://shaders/sky/night_sky.gdshader")
const GROUND_SHADER := preload("res://shaders/spatial/ground.gdshader")
const GROUND_TEX := preload("res://assets/textures/ground.png")

## exposição e contraste da curva AgX (ajustáveis por --agx-exposure / --agx-contrast para testar)
var agx_exposure := 0.5
var agx_contrast := 1.45
## luminância média em torno da qual a exposição automática trabalha, e o ganho dela
const AUTO_EXPOSURE_MID := 0.25
const AUTO_EXPOSURE_SCALE := 0.22

var environment: Environment
## "aces" (o do original) ou "agx" (preserva o matiz do fogo quando ele estoura)
var tonemapper := "agx"
## 0 = exposição fixa · 1 = o olho se adapta por inteiro ao brilho da cena
var auto_exposure := 1.0
var camera_attributes: CameraAttributesPractical
var ground_material: ShaderMaterial
var scorch := 0.0


func build(root: Node3D, world_env: WorldEnvironment, moon: DirectionalLight3D, studio: DirectionalLight3D, quality: Dictionary) -> void:
	# ---- céu e pós --------------------------------------------------------
	var sky_material := ShaderMaterial.new()
	sky_material.shader = SKY_SHADER
	sky_material.set_shader_parameter("moon_dir", FireConfig.MOON_DIR)
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	# ambiente e reflexo vêm dos materiais (scene_ambient + fire_gi), não do céu
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	set_tonemapper(tonemapper)
	environment.glow_enabled = true
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.glow_intensity = 0.32
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.1
	environment.glow_hdr_scale = 1.0
	environment.glow_hdr_luminance_cap = 9.0
	# o bloom do three soma 5 níveis de desfoque com peso ~0.6 cada (raio 0.55)
	for i in 7:
		environment.set_glow_level(i, 0.6 if i < 5 else 0.0)
	world_env.environment = environment

	# ---- qualidade de imagem -------------------------------------------------
	# SMAA nas bordas da geometria (o volume de fogo já é filtrado no tempo), debanding
	# para os degradês escuros do céu não quebrarem em faixas, anisotrópico no máximo.
	var viewport := root.get_viewport()
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	viewport.use_debanding = true
	viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_16X

	# ---- luzes -------------------------------------------------------------
	var shadow_size: int = quality.shadow
	RenderingServer.directional_shadow_atlas_set_size(shadow_size, true)

	moon.light_color = Color("9db4ff")
	moon.light_energy = 2.2 / PI
	moon.look_at_from_position(FireConfig.MOON_DIR * 60.0, Vector3.ZERO)
	moon.shadow_enabled = true
	moon.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	moon.directional_shadow_max_distance = 70.0
	moon.shadow_bias = 0.05
	moon.shadow_normal_bias = 1.5
	moon.shadow_blur = 1.2

	# luz de estúdio (tecla L): para inspecionar o dragão e a pedra fora da noite
	studio.light_color = Color("fff4e6")
	studio.light_energy = 5.0 / PI
	studio.look_at_from_position(Vector3(6, 12, 14), Vector3.ZERO)
	studio.shadow_enabled = false
	studio.visible = false

	# ---- chão --------------------------------------------------------------
	ground_material = ShaderMaterial.new()
	ground_material.shader = GROUND_SHADER
	ground_material.set_shader_parameter("ground_tex", GROUND_TEX)
	ground_material.set_shader_parameter("rock_xz", Vector2(FireConfig.ROCK_CENTER.x, FireConfig.ROCK_CENTER.z))
	var plane := PlaneMesh.new()
	plane.size = Vector2(600, 600)
	var ground := MeshInstance3D.new()
	ground.name = "Ground"
	ground.mesh = plane
	ground.material_override = ground_material
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ground)

	root.add_child(_build_ridge())


## Corredor do castelo: sem céu, sem lua (moon pode ser nulo) e sem chão aberto; só a luz das tochas.
## Mesmo tone mapping, glow e qualidade de imagem da cena do dragão.
func build_indoor(root: Node3D, world_env: WorldEnvironment, moon: DirectionalLight3D, studio: DirectionalLight3D, quality: Dictionary) -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0, 0, 0)
	# um fio de luz ambiente: a luz das tochas que rebate nas pedras (sem GI calculada)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(1.0, 0.62, 0.38)
	environment.ambient_light_energy = 0.012
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	set_tonemapper(tonemapper)
	environment.glow_enabled = true
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	environment.glow_intensity = 0.32
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.0
	environment.glow_hdr_threshold = 1.1
	environment.glow_hdr_scale = 1.0
	environment.glow_hdr_luminance_cap = 9.0
	for i in 7:
		environment.set_glow_level(i, 0.6 if i < 5 else 0.0)
	# oclusão de ambiente e luz indireta em espaço de tela: cantos, juntas e pilastras
	environment.ssao_enabled = true
	environment.ssao_radius = 0.6
	environment.ssao_intensity = 1.6
	environment.ssil_enabled = true
	environment.ssil_radius = 2.5
	environment.ssil_intensity = 1.2
	world_env.environment = environment

	var viewport := root.get_viewport()
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
	viewport.use_debanding = true
	viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	# sombras das luzes pontuais (uma por tocha): atlas grande, um quadrante por tamanho
	var atlas: int = 8192 if int(quality.shadow) >= 4096 else 4096
	viewport.positional_shadow_atlas_size = atlas
	viewport.positional_shadow_atlas_16_bits = true

	if moon != null:
		moon.visible = false
		moon.shadow_enabled = false
	studio.light_color = Color("fff4e6")
	studio.light_energy = 2.0 / PI
	studio.look_at_from_position(Vector3(-2, 6, 3), Vector3(6, 0, 0))
	studio.shadow_enabled = false
	studio.visible = false
	# ground_material fica nulo: sem chão queimado
	ground_material = null


## Poeira e fumaça velha no ar do corredor: névoa volumétrica do Godot, que recebe a luz
## (e a sombra) das tochas. 0 desliga.
var indoor_fog := 0.025


func set_indoor_fog(density: float) -> void:
	indoor_fog = maxf(density, 0.0)
	environment.volumetric_fog_enabled = indoor_fog > 0.0
	environment.volumetric_fog_density = indoor_fog
	environment.volumetric_fog_albedo = Color(0.75, 0.7, 0.65)
	environment.volumetric_fog_length = 24.0
	environment.volumetric_fog_detail_spread = 2.0
	environment.volumetric_fog_gi_inject = 0.0
	environment.volumetric_fog_anisotropy = 0.35
	environment.volumetric_fog_temporal_reprojection_enabled = true
	environment.volumetric_fog_ambient_inject = 0.0


## Tone mapping. A exposição de cada curva foi acertada para o mesmo cinza médio.
func set_tonemapper(mapper: String) -> void:
	tonemapper = "aces" if mapper == "aces" else "agx"
	if tonemapper == "aces":
		environment.tonemap_mode = Environment.TONE_MAPPER_ACES
		# three: cor × exposição(0.9) / 0.6 antes da curva ACES; Godot: cor × exposição × 1.8.
		environment.tonemap_exposure = 0.9 / 0.6 / 1.8
		environment.tonemap_white = 16.0
	else:
		environment.tonemap_mode = Environment.TONE_MAPPER_AGX
		environment.tonemap_exposure = agx_exposure
		environment.tonemap_agx_white = 16.29
		environment.tonemap_agx_contrast = agx_contrast
	# o AgX leva o brilho forte para o branco; um toque de saturação devolve o laranja das bordas
	environment.adjustment_enabled = tonemapper == "agx"
	environment.adjustment_saturation = 1.1


## Adaptação do olho: a exposição cai quando o fogo toma a tela e sobe de volta no escuro.
func setup_camera(camera: Camera3D) -> void:
	camera_attributes = CameraAttributesPractical.new()
	camera.attributes = camera_attributes
	set_auto_exposure(auto_exposure)


func set_auto_exposure(amount: float) -> void:
	auto_exposure = clampf(amount, 0.0, 1.0)
	if camera_attributes == null:
		return
	camera_attributes.auto_exposure_enabled = auto_exposure > 0.01
	camera_attributes.auto_exposure_scale = AUTO_EXPOSURE_SCALE
	camera_attributes.auto_exposure_speed = 0.9
	# a luminância média é presa entre estes limites (ISO / 100) antes de virar exposição:
	# quanto mais perto um do outro, menos o olho se adapta
	var mid := AUTO_EXPOSURE_MID
	camera_attributes.auto_exposure_min_sensitivity = 100.0 * mid * pow(2.0, -0.7 * auto_exposure)
	camera_attributes.auto_exposure_max_sensitivity = 100.0 * mid * pow(2.0, 2.2 * auto_exposure)


func set_scorch(value: float) -> void:
	if ground_material != null and value > scorch:
		scorch = value
		ground_material.set_shader_parameter("scorch", scorch)


func reset_scorch() -> void:
	scorch = 0.0
	if ground_material != null:
		ground_material.set_shader_parameter("scorch", 0.0)


## Silhueta de montanhas / penhascos ao longe: dois anéis de altura aleatória.
func _build_ridge() -> MeshInstance3D:
	var rng := NoiseField.Mulberry32.new(77)
	var verts := PackedVector3Array()
	const SEG := 220
	for ring: Array in [[170.0, 3.0, 22.0], [260.0, 12.0, 52.0]]:
		var radius: float = ring[0]
		var h_min: float = ring[1]
		var h_max: float = ring[2]
		var h := h_min + rng.next() * (h_max - h_min)
		var hs := PackedFloat32Array()
		for i in SEG + 1:
			h += (rng.next() - 0.5) * (h_max - h_min) * 0.32
			h = clampf(h, h_min, h_max)
			hs.append(h)
		hs[SEG] = hs[0]
		for i in SEG:
			var a0 := float(i) / SEG * TAU
			var a1 := float(i + 1) / SEG * TAU
			var p0 := Vector3(cos(a0) * radius, -2.0, sin(a0) * radius)
			var p1 := Vector3(cos(a1) * radius, -2.0, sin(a1) * radius)
			var t0 := Vector3(p0.x, hs[i], p0.z)
			var t1 := Vector3(p1.x, hs[i + 1], p1.z)
			verts.append_array([p0, p1, t1, p0, t1, t0])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled;
varying float world_y;
void vertex() { world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y; }
void fragment() { ALBEDO = mix(vec3(0.022, 0.018, 0.022), vec3(0.006, 0.007, 0.011), smoothstep(0.0, 60.0, world_y)); }
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	var node := MeshInstance3D.new()
	node.name = "Ridge"
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 1000.0
	return node

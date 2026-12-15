class_name FireVolumeEffect
extends CompositorEffect
## Raymarch do gás + filtro temporal + composição, como efeito do Compositor.
##
## Roda depois dos transparentes e antes do glow e do tone mapping do Godot:
## o resultado entra no buffer de cor HDR e recebe o pós-processamento do
## Environment como qualquer outro pixel.
##
##   1. volume_march      raio por pixel numa textura reduzida (lê a profundidade deste frame)
##   2. volume_resolve    mistura com o histórico (ping-pong entre dois alvos)
##   3. volume_scene_copy cópia da cor da cena
##   4. volume_composite  miragem de calor, fundo × transmissão + luz do gás, vinheta, grão

## Ajustes expostos no painel (tecla G): [chave, rótulo, mínimo, máximo]
const TUNABLES: Array = [
	["emit_gain", "brilho da chama", 0.0, 10.0], ["flame_body", "corpo da chama", 0.0, 12.0], ["front_boost", "frente de chama", 0.0, 1.0],
	["thickness", "espessura da fumaça", 0.0, 4.0], ["edge", "borda da fumaça", 0.02, 2.0], ["smoke_albedo", "claridade da fumaça", 0.0, 1.0],
	["relief", "relevo das dobras", 0.0, 1.0], ["fire_on_smoke", "fogo na fumaça (perto)", 0.0, 6.0], ["far_on_smoke", "fogo na fumaça (longe)", 0.0, 6.0],
	["moon_on_smoke", "luar na fumaça", 0.0, 3.0], ["hold_hue", "teto de brilho", 0.0, 1.0], ["history", "filtro temporal", 0.0, 0.9],
]

var look: Dictionary = {
	"thickness": 0.9,
	"edge": 0.35,
	"flame_body": 4.5,
	"emit_gain": 2.2,
	"front_boost": 0.12,
	"smoke_albedo": 0.34,
	"relief": 0.7,
	"fire_on_smoke": 2.0,
	"far_on_smoke": 1.5,
	"moon_on_smoke": 0.5,
	"hold_hue": 0.2,
	"history": 0.55,
}
var post: Dictionary = {"haze": 0.012, "vignette": 0.55, "grain": 0.035}
## Modelo de lente e de fumaça que o original não tem (0 em tudo = imagem do original).
var lens: Dictionary = {
	"chroma": 0.008,      # aberração cromática nas bordas (fração da tela)
	"streak": 0.035,      # risco anamórfico do miolo do fogo
	"soot_tint": 1.0,     # quanto a fumaça esquenta a cor do que está atrás dela
	"phase_g": 0.35,      # anisotropia do espalhamento do luar na fumaça
}
const LENS_TUNABLES: Array = [
	["chroma", "aberração cromática", 0.0, 0.06], ["streak", "risco anamórfico", 0.0, 0.4],
	["soot_tint", "cor da fuligem no fundo", 0.0, 2.0], ["phase_g", "espalhamento da fumaça", 0.0, 0.8],
]
var post_time := 0.0
var cam_near := 0.1
var cam_far := 900.0

var sim: FireSim
var kit: GpuKit
var steps := 96
var render_scale := 0.6
var max_width := 1152

## tamanho atual do alvo do raymarch (para o HUD)
var volume_size := Vector2i.ZERO

## Onde a grade aparece no mundo (até 16). Cada instância: "xform" = Transform3D da
## simulação para o mundo (rígida, pode ser espelhada) e "tile" = índice do bloco da grade.
## Vazio = a caixa inteira no lugar dela (o dragão).
var instances: Array[Dictionary] = []
const MAX_INSTANCES := 16

var _instances_buf: RID

var _params: RID
var _full_size := Vector2i.ZERO
var _color: RID
var _depth: RID
var _raw: RID
var _history: Array[RID] = []
var _scene_copy: RID
var _streak: Array[RID] = []
var _lens_passes: Array[GpuKit.Pass] = []
var _march: GpuKit.Pass
var _resolve: Array[GpuKit.Pass] = []
var _copy: GpuKit.Pass
var _composite: Array[GpuKit.Pass] = []
var _frame := 0
var _streak_size := Vector2i(8, 8)
var _lens_bright: Array[GpuKit.Pass] = []
var _disposed := false


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT


func setup(p_sim: FireSim, quality: Dictionary) -> void:
	sim = p_sim
	kit = GpuKit.new()
	steps = quality.steps
	render_scale = quality.scale
	max_width = quality.max_width
	var zero := PackedFloat32Array()
	zero.resize(13 * 4)
	zero.fill(0.0)
	_params = kit.uniform_buffer(zero.to_byte_array())
	var zero_inst := PackedFloat32Array()
	zero_inst.resize((1 + MAX_INSTANCES * 4) * 4)
	zero_inst.fill(0.0)
	_instances_buf = kit.uniform_buffer(zero_inst.to_byte_array())


func dispose() -> void:
	if _disposed:
		return
	_disposed = true
	enabled = false
	sim = null
	if kit != null:
		kit.free_all()
		kit = null


func _render_callback(_effect_callback_type: int, render_data: RenderData) -> void:
	if _disposed or sim == null or kit == null or not sim.ready:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data := render_data.get_render_scene_data()
	if buffers == null or scene_data == null:
		return
	var full := buffers.get_internal_size()
	if full.x < 16 or full.y < 16:
		return
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	if not color.is_valid() or not depth.is_valid():
		return
	if full != _full_size or color != _color or depth != _depth:
		_rebuild(full, color, depth)
	if not kit.ok:
		return

	kit.update_buffer(_params, _pack_params(scene_data, full))
	kit.update_buffer(_instances_buf, _pack_instances().to_byte_array())

	var i := _frame & 1
	kit.rd.capture_timestamp("fire:raymarch")
	kit.run(_march)
	kit.rd.capture_timestamp("fire:resolve")
	kit.run(_resolve[i])
	kit.run(_copy)
	kit.run(_lens_bright[i])
	kit.run_all(_lens_passes)
	kit.run(_composite[i])
	kit.rd.capture_timestamp("fire:volume_end")
	_frame += 1


## O alvo do raymarch tem tamanho fixo: refaz quando a janela (ou os buffers da cena) muda.
func _rebuild(full: Vector2i, color: RID, depth: RID) -> void:
	kit.release_pass(_march)
	kit.release_pass(_copy)
	for p in _lens_passes:
		kit.release_pass(p)
	_lens_passes.clear()
	for p in _resolve:
		kit.release_pass(p)
	for p in _composite:
		kit.release_pass(p)
	for p in _lens_bright:
		kit.release_pass(p)
	_lens_bright.clear()
	_resolve.clear()
	_composite.clear()
	if full != _full_size:
		kit.release(_raw)
		kit.release(_scene_copy)
		for rid in _streak:
			kit.release(rid)
		for rid in _history:
			kit.release(rid)
		var s := minf(render_scale, float(max_width) / float(full.x))
		volume_size = Vector2i(ceili(full.x * s / 8.0) * 8, ceili(full.y * s / 8.0) * 8)
		_raw = kit.texture_2d(volume_size, GpuKit.F_RGBA16F, "volumeRaw")
		_history = [kit.texture_2d(volume_size, GpuKit.F_RGBA16F, "volumeA"), kit.texture_2d(volume_size, GpuKit.F_RGBA16F, "volumeB")]
		_scene_copy = kit.texture_2d(full, GpuKit.F_RGBA16F, "sceneCopy")
		_streak_size = Vector2i(maxi(8, ceili(full.x / 4.0)), maxi(8, ceili(full.y / 4.0)))
		_streak = [kit.texture_2d(_streak_size, GpuKit.F_RGBA16F, "streakA"), kit.texture_2d(_streak_size, GpuKit.F_RGBA16F, "streakB")]
		for rid in _history:
			kit.clear_2d(rid, volume_size)
	_full_size = full
	_color = color
	_depth = depth

	var lin := kit.linear_clamp
	var near := kit.nearest_clamp
	var vol_groups := GpuKit.groups_2d(volume_size)
	var full_groups := GpuKit.groups_2d(full)

	_march = kit.make_pass("volume_march", [
		GpuKit.ubo(_params), GpuKit.tex(lin, sim.gas[0]), GpuKit.tex(lin, sim.light[0]), GpuKit.tex(lin, sim.light_far[0]),
		GpuKit.tex(lin, sim.moon_tex), GpuKit.tex(lin, sim.lut_rd), GpuKit.tex(near, depth), GpuKit.tex(lin, sim.vis[0]), GpuKit.img(_raw),
		GpuKit.ubo(_instances_buf)], vol_groups)
	_copy = kit.make_pass("volume_scene_copy", [GpuKit.img(color), GpuKit.img(_scene_copy)], full_groups)
	# risco anamórfico: brilho forte em 1/4 da resolução, desfocado só na horizontal
	# (4 passes com passo crescente; começa e termina em _streak[0])
	var streak_groups := GpuKit.groups_2d(_streak_size)
	for i in 2:
		_lens_bright.append(kit.make_pass("lens_bright", [GpuKit.ubo(_params), GpuKit.tex(lin, _scene_copy), GpuKit.tex(lin, _history[i]), GpuKit.img(_streak[0])], streak_groups, {}, "lensBright%d" % i))
	var blur_step := 1
	for i in 4:
		_lens_passes.append(kit.make_pass("lens_blur", [GpuKit.tex(lin, _streak[i % 2]), GpuKit.img(_streak[(i + 1) % 2])], streak_groups, {"STEP": blur_step}, "lensBlur%d" % blur_step))
		blur_step *= 3

	for i in 2:
		# quadro par: grava em A lendo B; quadro ímpar: o contrário
		var out := _history[i]
		var prev := _history[1 - i]
		_resolve.append(kit.make_pass("volume_resolve", [GpuKit.ubo(_params), GpuKit.tex(near, _raw), GpuKit.tex(near, prev), GpuKit.img(out)], vol_groups))
		_composite.append(kit.make_pass("volume_composite", [
			GpuKit.ubo(_params), GpuKit.tex(lin, _scene_copy), GpuKit.tex(lin, out), GpuKit.tex(kit.linear_repeat, sim.noise_tex),
			GpuKit.tex(lin, _streak[0]), GpuKit.img(color)], full_groups))


## Espelho do bloco VolumeParams de inc/volume_common.glslinc (std140, só vec4).
func _pack_params(scene_data: RenderSceneData, full: Vector2i) -> PackedByteArray:
	var cam := scene_data.get_cam_transform()
	var proj := scene_data.get_cam_projection()
	var eye := cam.origin
	var right := cam.basis.x.normalized() / absf(proj.x.x)
	var up := cam.basis.y.normalized() / absf(proj.y.y)
	var fwd := -cam.basis.z.normalized()
	var moon := FireConfig.MOON_DIR
	var f := PackedFloat32Array([
		eye.x, eye.y, eye.z, cam_near,
		right.x, right.y, right.z, cam_far,
		up.x, up.y, up.z, float(_frame % 64),
		fwd.x, fwd.y, fwd.z, float(steps),
		sim.box_min.x, sim.box_min.y, sim.box_min.z, FireConfig.LUT_TMAX,
		sim.box_size.x, sim.box_size.y, sim.box_size.z, sim.rt_strength,
		look.thickness, look.edge, look.flame_body, look.emit_gain,
		look.front_boost, look.smoke_albedo, look.relief, look.fire_on_smoke,
		look.far_on_smoke, look.moon_on_smoke, look.hold_hue, look.history,
		moon.x, moon.y, moon.z, 0.0,
		post.haze, post.vignette, post.grain, post_time,
		float(volume_size.x), float(volume_size.y), float(full.x), float(full.y),
		lens.chroma, lens.streak, lens.soot_tint, lens.phase_g,
	])
	return f.to_byte_array()


## Espelho do bloco Instances de volume_march.comp (std140, só vec4).
func _pack_instances() -> PackedFloat32Array:
	var tile := Vector3(sim.box_size.x / maxi(sim.tiles, 1), sim.box_size.y, sim.box_size.z)
	var list := instances
	if list.is_empty():
		list = [{"xform": Transform3D.IDENTITY, "tile": 0}]
	var n := mini(list.size(), MAX_INSTANCES)
	var f := PackedFloat32Array()
	f.resize((1 + MAX_INSTANCES * 4) * 4)
	f.fill(0.0)
	f[0] = n
	f[1] = tile.x
	f[2] = tile.y
	f[3] = tile.z
	for k in n:
		var inv: Transform3D = (list[k].xform as Transform3D).affine_inverse()
		var corner := sim.box_min + Vector3(tile.x * int(list[k].tile), 0.0, 0.0)
		var o := 4 + k * 16
		for r in 3:
			# linha r da matriz mundo → simulação
			f[o + r * 4] = inv.basis[0][r]
			f[o + r * 4 + 1] = inv.basis[1][r]
			f[o + r * 4 + 2] = inv.basis[2][r]
			f[o + r * 4 + 3] = inv.origin[r]
		f[o + 12] = corner.x
		f[o + 13] = corner.y
		f[o + 14] = corner.z
	return f

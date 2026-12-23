class_name AnyFireCards
extends RefCounted
## All the 2D fires of the game in one simulation: each one is a layer of a texture array, so
## 30 torches cost one set of dispatches. Internal: AnyFire asks for a slot when it burns as a
## card. Fires that stand still with the same profile share slots (mirrored for variety).

const RES: Array[Vector2i] = [Vector2i(64, 96), Vector2i(96, 144), Vector2i(128, 192), Vector2i(192, 288)]
const CARD_FLOATS := 16 * 4
const START := 8
## Independent simulations per profile before still fires start sharing.
const VARIANTS := 4

## Most cards simulated at once. Beyond it, fires share a slot even if they move.
static var max_cards := 48


class Slot:
	var users: Array[AnyFire] = []
	var key := ""
	var shared := false
	var params := PackedFloat32Array()
	var emission := 0.0
	var centre := Vector2.ZERO
	var soot := 0.0
	## how far the card hangs from the fire (m), set by the owner
	var lag := Vector2.ZERO
	var fresh := true


var gpu: AnyFireGpu
var res: Vector2i
var gas := Texture2DArrayRD.new()

var _slots: Array[Slot] = []
var _capacity := 0
var _tex := {}
var _params: RID
var _stats: RID
var _passes := {}
var _pending := false
var _materials := {}
var _epoch := 0


func _init(p_gpu: AnyFireGpu) -> void:
	gpu = p_gpu
	res = RES[AnyFireServer.quality]


func used() -> int:
	var n := 0
	for s in _slots:
		if not s.users.is_empty():
			n += 1
	return n


func megabytes() -> float:
	return res.x * res.y * _capacity * (8.0 * 3.0 + 8.0 * 2.0 + 2.0 + 2.0 + 4.0) / 1048576.0


# ---- slots -------------------------------------------------------------------------------

func acquire(f: AnyFire, may_share: bool) -> int:
	var key := "%d|%.3f|%.2f" % [f.profile.get_instance_id(), f.world_size(), f.intensity]
	var free := -1
	var same: Array[int] = []
	for i in _slots.size():
		var s := _slots[i]
		if s.users.is_empty():
			if free < 0:
				free = i
		elif s.key == key and s.shared:
			same.append(i)
	var full := free < 0 and _slots.size() >= max_cards
	if (may_share and same.size() >= VARIANTS) or (full and not same.is_empty()):
		same.sort_custom(func(a: int, b: int) -> bool: return _slots[a].users.size() < _slots[b].users.size())
		_slots[same[0]].users.append(f)
		return same[0]
	if full:
		return -1
	if free < 0:
		free = _slots.size()
		_slots.append(Slot.new())
	var slot := _slots[free]
	slot.users = [f]
	slot.key = key
	slot.shared = may_share
	slot.fresh = true
	slot.emission = 0.0
	slot.params = PackedFloat32Array()
	return free


func release(i: int, f: AnyFire) -> void:
	if i >= 0 and i < _slots.size():
		_slots[i].users.erase(f)


## The first user of a slot feeds its parameters; the others only look at it.
func is_owner(i: int, f: AnyFire) -> bool:
	return not _slots[i].users.is_empty() and _slots[i].users[0] == f


func user_index(i: int, f: AnyFire) -> int:
	return _slots[i].users.find(f)


func slot(i: int) -> Slot:
	return _slots[i]


## One material per profile: identical fires are drawn in a single batch.
func material(p: AnyFireProfile) -> ShaderMaterial:
	if not _materials.has(p):
		var m := ShaderMaterial.new()
		m.shader = preload("res://addons/anyfire/shaders/anyfire_card.gdshader")
		m.set_shader_parameter("gas", gas)
		_materials[p] = m
	return _materials[p]


# ---- GPU ---------------------------------------------------------------------------------

## Main thread, once per frame: sends the parameters and runs the steps.
func flush(steps: int, dt: float, time: float) -> void:
	var top := 0
	for i in _slots.size():
		if not _slots[i].users.is_empty():
			top = i + 1
	if top == 0 or steps == 0:
		return
	var data := PackedFloat32Array()
	var fresh := PackedInt32Array()
	var idle := PackedFloat32Array()
	idle.resize(CARD_FLOATS)
	for i in top:
		var s := _slots[i]
		if s.users.is_empty() or s.params.size() != CARD_FLOATS:
			data.append_array(idle)
			continue
		if s.fresh:
			s.fresh = false
			fresh.append(i)
		data.append_array(s.params)
	RenderingServer.call_on_render_thread(_step.bind(data.to_byte_array(), top, steps, fresh, AnyFireServer.PRESSURE_SWEEPS[AnyFireServer.quality] + 2, _epoch))


func _create(capacity: int) -> void:
	var old := _tex
	var old_capacity := _capacity
	_free_passes()
	var size := Vector3i(res.x, res.y, 1)
	_tex = {}
	for d: Array in [["gas", AnyFireGpu.RGBA16F], ["fwd", AnyFireGpu.RGBA16F], ["next", AnyFireGpu.RGBA16F], ["vel", AnyFireGpu.RGBA16F], ["moved", AnyFireGpu.RGBA16F],
			["curl", AnyFireGpu.R16F], ["rhs", AnyFireGpu.R16F], ["prs", AnyFireGpu.R32F]]:
		_tex[d[0]] = gpu.texture(size, d[1], "anyfire_card_" + str(d[0]), capacity)
	# growing keeps the fires that are already burning
	if not old.is_empty():
		for k: String in ["gas", "vel", "prs"]:
			for l in old_capacity:
				gpu.rd.texture_copy(old[k], _tex[k], Vector3.ZERO, Vector3.ZERO, Vector3(size), 0, 0, l, l)
	gas.texture_rd_rid = _tex.gas
	for k: String in old:
		gpu.free_rid(old[k])
	gpu.free_rid(_params)
	gpu.free_rid(_stats)
	_params = gpu.storage_buffer(CARD_FLOATS * capacity)
	_stats = gpu.storage_buffer(4 * capacity)
	_capacity = capacity
	var g := Vector3i(ceili(res.x / 8.0), ceili(res.y / 8.0), 1)
	var noise := gpu.noise
	_passes = {
		"forward": gpu.make_pass("card_forward", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.gas), gpu.tex(_tex.vel), AnyFireGpu.image(_tex.fwd)], g),
		"react": gpu.make_pass("card_react", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.gas), gpu.tex(_tex.vel), gpu.tex_repeat(noise), gpu.tex(_tex.fwd), AnyFireGpu.image(_tex.next)], g),
		"curl": gpu.make_pass("card_curl", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.next), gpu.tex(_tex.vel), AnyFireGpu.image(_tex.gas), AnyFireGpu.image(_tex.curl)], g),
		"move": gpu.make_pass("card_move", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.vel), gpu.tex(_tex.gas), gpu.tex(_tex.curl), gpu.tex_repeat(noise), AnyFireGpu.image(_tex.moved)], g),
		"divergence": gpu.make_pass("card_divergence", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.moved), AnyFireGpu.image(_tex.rhs), AnyFireGpu.image(_tex.prs)], g),
		"pressure": gpu.make_pass("card_pressure", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.rhs), AnyFireGpu.image(_tex.prs)], Vector3i(ceili(res.x / 16.0), g.y, 1)),
		"project": gpu.make_pass("card_project", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.prs), gpu.tex(_tex.moved), AnyFireGpu.image(_tex.vel)], g),
		"stats": gpu.make_pass("card_stats", [AnyFireGpu.ssbo(_params), gpu.tex(_tex.gas), AnyFireGpu.ssbo(_stats)], Vector3i(1, 1, 1)),
	}


## Render thread.
func _step(data: PackedByteArray, layers: int, steps: int, fresh: PackedInt32Array, sweeps: int, epoch: int) -> void:
	if epoch != _epoch or not gpu.ok:
		return
	if layers > _capacity:
		_create(maxi(START, mini(maxi(_capacity * 2, layers), maxi(max_cards, layers))))
	var rd := gpu.rd
	rd.capture_timestamp("anyfire:cards")
	for l in fresh:
		for k: String in ["gas", "vel", "prs"]:
			gpu.clear(_tex[k], l)
	rd.buffer_update(_params, 0, data.size(), data)
	for k: String in _passes:
		var p: AnyFireGpu.Pass = _passes[k]
		if k == "stats":
			p.groups.x = layers
		else:
			p.groups.z = layers
	for i in steps:
		gpu.run(_passes.forward)
		gpu.run(_passes.react)
		gpu.run(_passes.curl)
		gpu.run(_passes.move)
		gpu.run(_passes.divergence)
		gpu.run_pressure(_passes.pressure, sweeps, 1.75)
		gpu.run(_passes.project)
	if not _pending:
		_pending = true
		gpu.run(_passes.stats)
		rd.buffer_get_data_async(_stats, _on_stats.bind(epoch))
	rd.capture_timestamp("anyfire:cards_end")


func _on_stats(bytes: PackedByteArray, epoch: int) -> void:
	_pending = false
	if epoch != _epoch:
		return
	var f := bytes.to_float32_array()
	@warning_ignore("integer_division")
	for i in mini(_slots.size(), f.size() / 4):
		var s := _slots[i]
		s.emission = f[i * 4]
		if s.emission > 1e-7:
			s.centre = Vector2(f[i * 4 + 1], f[i * 4 + 2]) / s.emission
		s.soot = f[i * 4 + 3]


func _free_passes() -> void:
	for k in _passes:
		gpu.free_pass(_passes[k])
	_passes.clear()


func dispose() -> void:
	_epoch += 1
	gas.texture_rd_rid = RID()
	_free_passes()
	for k: String in _tex:
		gpu.free_rid(_tex[k])
	_tex.clear()
	gpu.free_rid(_params)
	gpu.free_rid(_stats)
	_materials.clear()
	_capacity = 0

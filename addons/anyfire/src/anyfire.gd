@tool
@icon("res://addons/anyfire/icons/fire.svg")
class_name AnyFire
extends Node3D
## Simulated fire. Drop it in a scene, give it a profile, done: no camera, compositor or
## autoload to set up. Move the node and the flame trails behind it.
##
##     var f := AnyFire.new()
##     f.profile = preload("res://addons/anyfire/profiles/torch.tres")
##     add_child(f)
##
## Two ways of burning, same profile:
##   VOLUME   a real 3D fluid simulation, ray marched. Right from any angle, lights its smoke,
##            flows around AnyFireCollider nodes. For the fires the player looks at.
##   CARD     a real 2D fluid simulation on a quad that faces the camera. Dozens of them cost
##            less than one volume. For torches, candles and everything far away.
##   AUTO     volume when near, card when far, with a cross-fade (volume_distance and
##            AnyFireServer.max_volumes decide).
##
## The node runs along with AnyFireServer (created by itself). It is a @tool: the fire burns in
## the editor viewport too (preview_in_editor).

## The fire was lit (play(), or `emitting` turned on).
signal started
## The emitter stopped (stop(), or the end of the profile's `duration`). Gas may still be there.
signal stopped
## Nothing is left: no flame, no smoke.
signal finished

enum Mode { AUTO, VOLUME, CARD }

const Shape := AnyFireProfile.Shape
## A torch gives off about 0.004 units of emission: with this, its light has energy ~1.
const LIGHT_UNIT := 250.0
## A 2D flame mixes with less air than a 3D one, so it would come out taller: cool it faster.
const CARD_COOLING := 1.4
## The box moves this many seconds of wind downwind, so a leaning flame still fits in it.
const WIND_ROOM := 0.3
## Seconds between two moves of the light of a fire that stays put: one that casts shadows, and
## one seen as a card (moving a light makes the engine look again for everything around it).
const SHADOW_STEP := 0.05
const CARD_STEP := 0.12
## About how long a parcel of gas keeps burning (s at size 1).
const FLAME_LIFE := 0.3
## What a node that was given no profile burns as.
const DEFAULT_PROFILE := "res://addons/anyfire/profiles/campfire.tres"

## Which kind of fire this is. Ready-made ones live in addons/anyfire/profiles/ (left empty: a campfire).
@export var profile: AnyFireProfile:
	set(v):
		if profile != null and profile.changed.is_connected(_on_profile_changed):
			profile.changed.disconnect(_on_profile_changed)
		profile = v
		if profile != null:
			profile.changed.connect(_on_profile_changed)
		_dirty = true
## AUTO: 3D up close, 2D far away. VOLUME: always 3D. CARD: always 2D.
@export var mode: Mode = Mode.AUTO:
	set(v):
		mode = v
		wants_volume = v == Mode.VOLUME or (v == Mode.AUTO and wants_volume)
## Lit or not. Turning it off lets the flame die out by itself.
@export var emitting := true:
	set(v):
		if v == emitting:
			return
		emitting = v
		if v:
			_age = 0.0
			_done = false
			if is_inside_tree():
				started.emit()
		elif is_inside_tree():
			stopped.emit()
## Size of the whole fire (1 = the profile's own metres). Speeds and times follow, as in real
## fire: a big one is slower. The node's scale multiplies it.
@export_range(0.02, 50.0, 0.01, "or_greater") var size := 1.0:
	set(v):
		size = maxf(v, 0.001)
		_dirty = true
## Strength of the emitter, 0..1 (above 1: overfed).
@export_range(0.0, 2.0, 0.01) var intensity := 1.0
## Frees the node when the fire is over (explosions).
@export var free_when_finished := false
## Same seed, same fire. 0: random.
@export var seed := 0

@export_group("Surroundings")
## Solid floor below the fire. Off for torches and anything in mid-air.
@export var floor_enabled := false
## Height of the floor relative to the node (m).
@export_range(-50.0, 50.0, 0.01) var floor_offset := 0.0
## Lowers the box (m): a blast in mid-air needs room below it too.
@export_range(0.0, 50.0, 0.01) var room_below := 0.0
## Flows around AnyFireCollider nodes (volumes only).
@export var use_colliders := true
## How much of the wind it feels (AnyFireWind nodes and AnyFireServer.wind).
@export_range(0.0, 4.0, 0.01) var wind_scale := 1.0
## How quickly its flames light the AnyFireBurnable objects they touch. 0: they never do; a
## flamethrower, 4 or more.
@export_range(0.0, 20.0, 0.05) var ignites := 1.0
## JET profiles: physics layers that stop the stream (it also stops at AnyFireCollider nodes).
@export_flags_3d_physics var jet_mask := 1

@export_group("Parts")
## The light that follows the flame.
@export var light_enabled := true
## Multiplies the energy of that light.
@export_range(0.0, 20.0, 0.01) var light_scale := 1.0
## That light may cast shadows, when the profile has them and it is one of the nearest fires
## (AnyFireServer.max_shadows).
@export var shadow_enabled := true
## Sparks and embers in the air. The profile says how many.
@export var sparks_enabled := true
## Off: the fire makes no smoke.
@export var smoke_enabled := true

@export_group("Sound")
## Played while it burns, louder with the flame. Use a looping stream: addons/anyfire/sounds has a few.
@export var loop_sound: AudioStream
## Volume of loop_sound at full fire (dB).
@export_range(-60.0, 24.0, 0.1) var sound_db := 0.0
## Speed of loop_sound: above 1 it sounds like a smaller fire.
@export_range(0.2, 4.0, 0.01) var sound_pitch := 1.0
## Audio bus of loop_sound.
@export var sound_bus: StringName = &"Master"

@export_group("Performance")
## AUTO: distance (m, for size 1) up to which it burns as a volume.
@export_range(0.0, 500.0, 0.1) var volume_distance := 7.0
## Beyond it the simulation sleeps.
@export_range(1.0, 2000.0, 1.0) var sleep_distance := 120.0
## Multiplies the resolution of this fire.
@export_range(0.25, 3.0, 0.05) var detail_scale := 1.0:
	set(v):
		detail_scale = v
		_dirty = true
## Still fires with the same profile share a few 2D simulations.
@export var share_cards := true
## Burns in the editor viewport too.
@export var preview_in_editor := true

## Set by AnyFireServer for AUTO fires.
var wants_volume := false
## Set by AnyFireServer (see max_shadows).
var casts_shadow := false:
	set(v):
		if v != casts_shadow:
			casts_shadow = v
			_set_shadows()
## Burn field of the AnyFireBurnable that owns this fire (see set_burn_field).
var burn_field: Object = null

var _server: AnyFireServer
var _dirty := true
var _age := 0.0
var _strength := 0.0
var _done := false
var _was_emitting := false
var _quiet := 0.0
var _seed := 0.0

# volume
var _volume: AnyFireVolume
var _volume_alpha := 0.0
var _volume_age := 0.0
var _box: MeshInstance3D
var _box_material: ShaderMaterial
var _cells := Vector3i.ZERO
var _cell := 0.02
var _box_size := Vector3.ONE
var _full_cell := 0.02                     # the same two once the box is all open (start_size)
var _full_size := Vector3.ONE
var _before_cell := 0.02                   # size of the cells in the last step
var _box_clock := 0.0                      # seconds simulated in this box
var _fitted := 0.0                         # world size that everything was measured for
var _box_frame := Transform3D.IDENTITY     # corner and axes of the box, last step
var _box_ready := false
var _lag := Vector3.ZERO
var _stats_seen := 0

# card
var _card := -1
var _card_alpha := 0.0
var _card_age := 0.0
var _quad: MeshInstance3D
var _card_lag := Vector2.ZERO
var _card_walk := Vector2.ZERO             # metres walked by the emitter on the card's axes
var _card_soft := Vector2.ZERO
var _card_at := Vector2.ZERO
var _card_ready := false

# parts
var _lights: Array[OmniLight3D] = []
var _light_target: Array = []               # [position (world), energy] per light
var _light_wait := randf() * SHADOW_STEP     # seconds since the lights last moved
var _turn := randi() % 3                     # see _may_rest
var _rested := 0.0
var _shadow_light := 0                       # which one casts the shadows
var _sparks: GPUParticles3D
var _spark_material: ShaderMaterial
var _player: AudioStreamPlayer3D
var _loudness := 0.0
var _mean_emission := 0.0
var _fallback: AnyFireFallback
var _notifier: VisibleOnScreenNotifier3D
var _last_pos := Vector3.ZERO
var _velocity := Vector3.ZERO
var _drift := Vector3.ZERO                  # how the air moves past the fire (m/s, smoothed)
var _has_last := false
var _emission := 0.0
var _brightest := 0.0
var _owed := 0
var _soot := 0.0
var _jet := 0.0                             # length of the stream now (m)
var _free := 0.0                            # how much of what it throws reaches the far wall (0..1)


func _init() -> void:
	_seed = randf()


func _enter_tree() -> void:
	if profile == null:
		profile = load(DEFAULT_PROFILE)
	_server = AnyFireServer.get_instance(self)
	AnyFireServer.join(self)
	_has_last = false
	_box_ready = false
	_card_ready = false


func _exit_tree() -> void:
	AnyFireServer.leave(self)
	_release_volume()
	_release_card()


func _on_profile_changed() -> void:
	_dirty = true


# ---- what games use ------------------------------------------------------------------------

## Lights the fire again from the start: explosions, bursts, re-lighting a torch.
func play() -> void:
	_age = 0.0
	_quiet = 0.0
	_done = false
	if emitting:
		started.emit()
	else:
		emitting = true


## Stops feeding it. The flame and the smoke die out on their own; see `finished`.
func stop() -> void:
	emitting = false


## Puts it out at once, smoke included.
func extinguish() -> void:
	emitting = false
	_strength = 0.0
	_release_volume()
	_release_card()
	_finish()


## Throws the simulation away and starts over (also applies a new global quality).
func restart() -> void:
	_release_volume()
	_release_card()
	_dirty = true
	play()


func is_burning() -> bool:
	return emitting or _emission > 1e-6


## Total light given off right now (arbitrary unit, the same for every fire).
func emission() -> float:
	return _emission


## Distance at which a character starts to feel the heat, from the size of the flame (m).
func heat_radius() -> float:
	return sqrt(maxf(_emission, 0.0)) * 1.6


## Middle of the flame (world space).
func heat_centre() -> Vector3:
	return _light_target[0][0] if not _light_target.is_empty() else global_position


## The strongest of its lights right now (null: it has none).
func main_light() -> OmniLight3D:
	var best: OmniLight3D = null
	for l in _lights:
		if best == null or l.light_energy > best.light_energy:
			best = l
	return best


## Where the end of the jet is (world space); the same as heat_centre() for other flames.
func heat_end() -> Vector3:
	if profile == null or profile.shape != Shape.JET:
		return heat_centre()
	return global_position - global_basis.z.normalized() * _jet


## Where the flame starts (world space): the node, or the middle of what burns of an object.
func root_of_flame() -> Vector3:
	return burn_field.spark_frame().origin if burn_field != null else global_position


## The same, at the point of a wide emitter (a carpet of fire, a burning fence) closest to `point`.
func nearest_flame(point: Vector3) -> Vector3:
	if burn_field != null:
		return burn_field.nearest_flame(point)
	if profile == null or profile.shape == Shape.NONE or profile.shape == Shape.JET:
		return root_of_flame()
	var e := profile.emitter_size * size
	if profile.shape != Shape.BOX:
		e = Vector3(e.x, 0.0, e.x if profile.shape != Shape.ELLIPSOID else e.z)
	# (a flame is about as wide as a small emitter already)
	e = (e - Vector3.ONE * heat_radius() * 0.5).max(Vector3.ZERO)
	return global_transform * (global_transform.affine_inverse() * point).clamp(-e, e)


## Something hot is there right now (more than the last glow of a dying fire).
func is_hot() -> bool:
	return _emission > _brightest * 0.04 and _emission > 1e-7


## Box where the gas of a 3D fire may be, in world space (empty size: not a volume now).
func volume_aabb() -> AABB:
	if _volume == null or not _box_ready:
		return AABB()
	return Transform3D(_box_frame.basis.scaled_local(_box_size), _box_frame.origin) * AABB(Vector3.ZERO, Vector3.ONE)


## `size` times the scale of the node. (A mirrored node has a negative one: a torch turned over for
## the opposite wall burns like the others.)
func world_size() -> float:
	return size * (absf(global_basis.get_scale().x) if is_inside_tree() else 1.0)


func view_distance() -> float:
	var cam := _camera()
	return cam.global_position.distance_to(global_position) if cam != null else 0.0


## "volume", "card", "volume+card" while cross-fading, or "asleep".
func representation() -> String:
	if _volume != null and _card >= 0:
		return "volume+card"
	return "volume" if _volume != null else ("card" if _card >= 0 else "asleep")


## Cells and box of a profile at a size and quality: {cells, cell, size}.
static func cells_for(p: AnyFireProfile, scale_: float, quality: int, extra := 1.0) -> Dictionary:
	var box := p.volume_size * scale_
	var longest := maxf(box.x, maxf(box.y, box.z))
	var n := clampf(p.detail * AnyFireServer.DETAIL_SCALE[quality] * extra, 16.0, 320.0)
	var cell := longest / n
	# multiples of 8: velocity at half resolution, light at a quarter
	var c := Vector3i(maxi(ceili(box.x / cell / 8.0 - 0.01), 2), maxi(ceili(box.y / cell / 8.0 - 0.01), 2), maxi(ceili(box.z / cell / 8.0 - 0.01), 2)) * 8
	return {"cells": c, "cell": cell, "size": Vector3(c) * cell}


# ---- internals: the frame ------------------------------------------------------------------

func _camera() -> Camera3D:
	if Engine.is_editor_hint():
		var ei := Engine.get_singleton(&"EditorInterface")
		if ei != null:
			return ei.get_editor_viewport_3d(0).get_camera_3d()
	return get_viewport().get_camera_3d()


func _on_screen() -> bool:
	if _notifier == null:
		return true
	if not Engine.is_editor_hint():
		return _notifier.is_on_screen()
	# notifiers do nothing in the editor: test the box against the view
	var cam := _camera()
	if cam == null:
		return false
	var centre := _notifier.global_transform * _notifier.aabb.get_center()
	var radius := _notifier.aabb.size.length() * 0.5
	for plane in cam.get_frustum():
		if plane.distance_to(centre) > radius:
			return false
	return true


## A card that burns steadily far away, in its place, is looked after one frame in three. (Its
## picture comes from the shared simulation and keeps moving every frame.)
func _may_rest() -> bool:
	return (Engine.get_process_frames() + _turn) % 3 != 0 and _volume == null and _card >= 0 and emitting and _age > 1.0 \
		and not _dirty and not wants_volume and global_position.is_equal_approx(_last_pos) \
		and not _server.cards.is_owner(_card, self) and view_distance() > volume_distance * world_size() * 1.5


## Called by AnyFireServer once per frame with the number of fixed steps to simulate.
func _advance(steps: int, dt: float, delta: float) -> void:
	if profile == null or not is_inside_tree():
		return
	if _may_rest():
		_rested += delta
		return
	delta += _rested
	_rested = 0.0
	if Engine.is_editor_hint() and not preview_in_editor:
		_release_volume()
		_release_card()
		_show_parts(false)
		return
	if seed != 0:
		_seed = fposmod(seed * 0.6180339887, 1.0)

	# it may grow or shrink with what carries it, down to nothing (an object that pops up)
	var scale_ := world_size()
	if scale_ <= 0.0:
		_release_volume()
		_release_card()
		_show_parts(false)
		_has_last = false
		return
	if absf(scale_ - _fitted) > _fitted * 0.03:
		_dirty = true
	if _dirty:
		_dirty = false
		_refresh()

	# ---- envelope of the emitter
	var k := 1.0 / sqrt(scale_)             # small fires are quick, big ones slow
	if emitting:
		_age += steps * dt
		var up := 1.0 if profile.attack <= 0.0 else clampf(_age * k / profile.attack, 0.0, 1.0)
		_strength = up * intensity
		if profile.duration > 0.0 and _age * k >= profile.duration:
			emitting = false
	else:
		_strength = 0.0 if profile.release <= 0.0 else maxf(0.0, _strength - steps * dt * k / profile.release)
	if emitting != _was_emitting:
		_was_emitting = emitting

	# ---- movement of the node
	var pos := global_position
	if not _has_last or pos.distance_to(_last_pos) > maxf(profile.volume_size.x, profile.volume_size.z) * world_size() * 0.9:
		_last_pos = pos       # first frame, or a teleport: no trail across the map
		_velocity = Vector3.ZERO
		_has_last = true
		_box_ready = false
		_card_ready = false
	if steps > 0:
		_velocity = (pos - _last_pos) / (steps * dt)
	var past := _wind() - _velocity
	_drift = _drift.lerp(past, 1.0 - exp(-delta * (30.0 if past.length_squared() > _drift.length_squared() else 6.0)))

	if not emitting and _strength <= 0.0 and _age <= 0.0:
		_done = true          # not lit yet: nothing to simulate, and no end to announce
	if _done and not emitting and _strength <= 0.0:
		_last_pos = pos
		return

	# hidden by the game: no gas, no light, no sound, and it heats nothing
	if not is_visible_in_tree():
		_release_volume()
		_release_card()
		_show_parts(false)
		_emission = 0.0
		_last_pos = pos
		if not emitting and _strength <= 0.0:
			_finish()
		return

	if _server.fallback:
		_show_fallback(delta)
		if steps > 0:
			_last_pos = pos
		return

	# ---- which representation
	var awake := true
	if profile.duration <= 0.0 and burn_field == null:
		awake = view_distance() < sleep_distance and (_age < 0.5 or _on_screen())
	var has_card := profile.card_height > 0.0 and burn_field == null
	var volume := wants_volume or mode == Mode.VOLUME or not has_card
	if mode == Mode.CARD and has_card:
		volume = false
	if awake:
		_cross_fade(volume, steps, dt, delta)
		if _volume != null and steps > 0:
			_step_volume(steps, dt)
		if _card >= 0:
			_step_card(steps, dt)
	if _volume != null:
		_read_volume_stats()
	_draw(awake)
	_update_parts(delta)
	if steps > 0:
		_last_pos = pos

	# ---- is it over?
	if not emitting and _strength <= 0.0:
		var out := _emission < 1e-6 * pow(world_size(), 3) + 1e-9 and _soot < 2e-4 * pow(world_size(), 3)
		_quiet = _quiet + delta if out or not awake else 0.0
		# asleep its gas stands still and would never be gone: a few seconds, and nobody will miss it
		if _quiet > (0.4 if out else 3.0):
			_release_volume()
			_release_card()
			_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	_emission = 0.0
	_soot = 0.0
	_show_parts(false)
	finished.emit()
	if free_when_finished and not Engine.is_editor_hint():
		queue_free()


func _cross_fade(volume: bool, _steps: int, _dt: float, delta: float) -> void:
	if volume:
		if _volume == null:
			_volume = _server.acquire_volume(_cells)
			_volume_age = 0.0
			_volume_alpha = 1.0 if _card < 0 else 0.0
			_box_ready = false
			_box_clock = 0.0
			_stats_seen = 0
	elif _card < 0:
		_card = _server.cards.acquire(self, share_cards and profile.duration <= 0.0 and _velocity.length_squared() < 1e-6)
		_card_age = 0.0
		_card_alpha = 1.0 if _volume == null else 0.0
		_card_ready = false
	if _volume != null:
		_volume_age += delta
	if _card >= 0:
		_card_age += delta
	if _volume != null and _card >= 0:
		# the newcomer warms up unseen before the other one fades out; smoke alone takes longer to rise
		var warm := (_volume_age if volume else _card_age) > (0.7 if profile.fuel > 0.0 else 5.0) * maxf(sqrt(world_size()), 1.0)
		if warm:
			var d := delta / 0.45
			_volume_alpha = clampf(_volume_alpha + (d if volume else -d), 0.0, 1.0)
			_card_alpha = clampf(_card_alpha + (-d if volume else d), 0.0, 1.0)
			if volume and _card_alpha <= 0.0:
				_release_card()
			elif not volume and _volume_alpha <= 0.0:
				_release_volume()
	else:
		_volume_alpha = 1.0
		_card_alpha = 1.0


func _release_volume() -> void:
	if _volume != null:
		_volume.in_use = false
		_volume = null
		# the textures go back to the pool and may be freed: nothing here may keep them
		if _box_material != null:
			for k: String in ["gas", "light_field", "blocks", "shade"]:
				_box_material.set_shader_parameter(k, null)
		if _spark_material != null:
			_spark_material.set_shader_parameter("carry", 0.0)
			_spark_material.set_shader_parameter("velocity_field", null)
	if _box != null:
		_box.visible = false


func _release_card() -> void:
	if _card >= 0 and _server != null and _server.cards != null:
		_server.cards.release(_card, self)
	_card = -1
	if _quad != null:
		_quad.visible = false


# ---- internals: 3D ---------------------------------------------------------------------------

func _step_volume(steps: int, dt: float) -> void:
	# only smoke left: half the steps, twice as long
	if not emitting and _strength <= 0.0 and burn_field == null and _volume_age > 1.0 and _emission < _brightest * 0.01:
		_owed += steps
		if _owed < 2:
			return
		dt *= _owed
		steps = 1
		_owed = 0
	_brightest = maxf(_brightest, _emission)
	if profile.shape == Shape.JET:
		_reach_jet(steps * dt)
	var s := world_size()
	if _strength > 0.0:
		# (a stream that hits something splashes there)
		_free = clampf(_jet / (profile.jet_length * s) * 4.0 - 3.0, 0.0, 1.0) if profile.shape == Shape.JET else 1.0
	var turn := profile.turns_with_node
	var basis_ := global_basis.orthonormalized()
	var pos := global_position
	var sun := _server.sun_for(get_world_3d())
	var has_sun: bool = (sun[1] as Vector3).length_squared() > 1e-6
	var blow := _wind()
	for i in steps:
		var a := float(i + 1) / steps
		var at := _last_pos.lerp(pos, a)
		var before := _last_pos.lerp(pos, float(i) / steps)
		_box_clock += dt
		var share := profile.box_share(_box_clock * _k())
		var opening := share < 1.0 or _cell < _full_cell
		_cell = _full_cell * share
		_box_size = _full_size * share
		# the box hangs back, to keep the trail of a moving fire inside, and makes room downwind
		var want := Vector3.ZERO
		if not turn:
			want = (_velocity * -0.12 + blow * WIND_ROOM).clamp(_box_size * -0.32, _box_size * 0.32)
			if floor_enabled:
				want.y = 0.0
		_lag = _lag.lerp(want, 1.0 - exp(-6.0 * dt))
		var b := basis_ if turn else Basis.IDENTITY
		var corner := at + _lag - b * (profile.volume_anchor * _box_size) + Vector3.DOWN * room_below * share
		if floor_enabled and not turn:
			# the floor of the box is the floor of the scene
			corner.y = maxf(corner.y, pos.y + floor_offset)
		if not opening and (not _box_ready or b.is_equal_approx(_box_frame.basis)):
			# whole velocity cells: moving the box then costs no blur at all
			var q := _cell * 2.0
			corner = b * (((b.transposed() * corner) / q).round() * q)
			if floor_enabled and not turn:
				corner.y = maxf(corner.y, pos.y + floor_offset - q * 0.5)
		var now := Transform3D(b, corner)
		if not _box_ready:
			_box_frame = now
			_box_ready = true
			_before_cell = _cell
			_lag = want
		var params := _pack(now, _box_frame, at, before, basis_, s, dt, a, sun, _age - (steps - 1 - i) * dt)
		var last := i == steps - 1
		var slabs := profile.light_count if last and (light_enabled or not emitting) else (1 if last else 0)
		var field := RID()
		if burn_field != null:
			field = burn_field.field_rid()
		RenderingServer.call_on_render_thread(_volume.step.bind(params, AnyFireServer.PRESSURE_SWEEPS[AnyFireServer.quality], last, has_sun, slabs, field, now))
		_box_frame = now
		_before_cell = _cell


## The stream grows at the speed of its droplets, up to its reach or to what it hits.
func _reach_jet(dt: float) -> void:
	var s := world_size()
	var speed := maxf(profile.velocity.length() * sqrt(s), 0.1)
	var limit := profile.jet_length * s
	var from := global_position
	var dir := -global_basis.z.normalized()
	var fall := profile.jet_fall * 0.5 / (speed * speed)
	var space := get_world_3d().direct_space_state if jet_mask != 0 and not Engine.is_editor_hint() else null
	var near := _server.colliders_near(from + dir * limit * 0.5, limit * 0.5) if use_colliders else []
	# along the arc, in a few straight pieces
	var a := from
	var walked := 0.0
	const PIECES := 6
	for i in PIECES:
		var d := limit * (i + 1) / PIECES
		var b := from + dir * d + Vector3.DOWN * fall * d * d
		var stop := INF
		if space != null:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, jet_mask))
			if not hit.is_empty():
				stop = a.distance_to(hit.position)
		for c in near:
			stop = minf(stop, c.ray_distance(a, b))
		if stop < INF:
			limit = minf(limit, walked + stop + _cell * 2.0)
			break
		walked = d
		a = b
	_jet = minf(_jet + speed * dt, limit) if _strength > 0.0 else 0.0


## Mirrors the Params block of vol_common.glslinc.
func _pack(now: Transform3D, prev: Transform3D, at: Vector3, before: Vector3, node_basis: Basis, s: float, dt: float, when: float, sun: Array, lit: float) -> PackedByteArray:
	var p := profile
	var k := 1.0 / sqrt(s)
	var m := prev.affine_inverse() * now
	var b := now.basis
	var to_box := b.transposed()
	var up := to_box * Vector3.UP
	var ground := global_position.y + floor_offset - now.origin.y if floor_enabled else -1000.0
	if ground < _cell * -4.0:
		ground = -1000.0      # too far down to matter: the bottom of the box stays open
	var wind := to_box * _wind()
	var e := to_box * (at - now.origin)
	var er := node_basis.transposed() * b
	var vel := node_basis * p.velocity / k
	var ev := to_box * (vel + _velocity * p.inherit_velocity)
	# the emitter fills the path it travelled, or the distance its jet covers in one step
	var sweep := to_box * (before - at)
	if p.turns_with_node and p.push > 0.5 and p.shape != Shape.JET and (vel * dt).length() > sweep.length():
		sweep = to_box * vel * dt
	var es := p.emitter_size * s
	var swell := 0.0
	var lumps := p.noise_scale * s
	var soft := p.softness * s
	if p.shape == Shape.BLAST:
		var ball := p.swell(lit * k)
		es *= ball.x
		swell = ball.y * k if emitting else 0.0
		# it moves as a whole while it swells
		e += to_box * vel * minf(lit, p.duration / k)
		# (these two are relative to the ball)
		lumps = p.noise_scale / maxf(p.emitter_size.x, 0.001)
		soft = p.softness / maxf(p.emitter_size.x, 0.001)
	var on := 1.0 if burn_field != null else 0.0
	var f := Transform3D.IDENTITY
	var fg := Vector3.ZERO
	if burn_field != null:
		f = burn_field.world_to_field() * now
		fg = Vector3(p.fuel, p.temperature, p.soot)
	var sd: Vector3 = to_box * (sun[0] as Vector3)
	var data := PackedFloat32Array([
		_box_size.x, _box_size.y, _box_size.z, _cell,
		dt, _server.time + when * dt, _seed, _before_cell / _cell,
		m.basis.x.x, m.basis.y.x, m.basis.z.x, m.origin.x,
		m.basis.x.y, m.basis.y.y, m.basis.z.y, m.origin.y,
		m.basis.x.z, m.basis.y.z, m.basis.z.z, m.origin.z,
		up.x, up.y, up.z, ground,
		wind.x, wind.y, wind.z, p.drag * k,
		p.buoyancy, p.smoke_weight, p.turbulence, p.vorticity * k,
		p.sway, p.sway_speed * k, p.expansion, 0.0,
		p.eddy_size * s, p.eddy_speed * k, p.fine_swirl, p.border,
		p.burn_rate * k, p.heat, p.cooling * k, p.radiation * k,
		p.smoke_yield if smoke_enabled else 0.0, p.smoke_fade * k, AnyFireProfile.T_MAX, p.dirty_smoke if smoke_enabled else 0.0,
		float(p.shape), es.x, es.y, es.z,
		e.x, e.y, e.z, _strength if p.shape != Shape.NONE else 0.0,
		er.x.x, er.y.x, er.z.x, p.core_heat,
		er.x.y, er.y.y, er.z.y, 0.0,
		er.x.z, er.y.z, er.z.z, 0.0,
		ev.x, ev.y, ev.z, p.push,
		p.fuel, p.temperature, p.soot, p.radial_velocity / k,
		p.noise_amount, lumps, p.noise_speed / k, soft,
		sweep.x, sweep.y, sweep.z, swell,
		_jet, p.jet_opening, p.jet_fall * 0.5 / maxf(vel.length_squared(), 0.01), float(p.ports),
		f.basis.x.x, f.basis.y.x, f.basis.z.x, f.origin.x,
		f.basis.x.y, f.basis.y.y, f.basis.z.y, f.origin.y,
		f.basis.x.z, f.basis.y.z, f.basis.z.z, f.origin.z,
		on, fg.x, fg.y, fg.z,
		sd.x, sd.y, sd.z, p.smoke_density / s * 0.9,
	])
	var solids := PackedFloat32Array()
	var count := 0
	if use_colliders:
		var inv := now.affine_inverse()
		for c in _server.colliders_near(now * (_box_size * 0.5), _box_size.length() * 0.5):
			solids.append_array(c.pack(inv))
			count += 1
	data.append_array([float(count), float(p.light_count), 2.0 if _box_size.z > _box_size.x else 0.0, p.smoke_density / s])
	data.append_array(solids)
	data.resize(AnyFireVolume.PARAM_VEC4S * 4)
	return data.to_byte_array()


func _read_volume_stats() -> void:
	if _volume.stats_serial == _stats_seen:
		return
	_stats_seen = _volume.stats_serial
	var st := _volume.stats
	var total := 0.0
	var soot := 0.0
	_light_target.clear()
	for k in profile.light_count:
		var e := st[k * 8]
		total += e
		soot += st[k * 8 + 4]
		if e > 1e-7:
			_light_target.append([_volume.stats_frame * (Vector3(st[k * 8 + 1], st[k * 8 + 2], st[k * 8 + 3]) / e), e])
		else:
			_light_target.append([global_position, 0.0])
	_emission = total
	_soot = soot


# ---- internals: 2D ---------------------------------------------------------------------------

func _card_right() -> Vector3:
	var cam := _camera()
	if cam == null:
		return Vector3.RIGHT
	var r := Vector3.UP.cross(cam.global_position - global_position)
	return r.normalized() if r.length_squared() > 1e-6 else cam.global_basis.x


func _step_card(steps: int, dt: float) -> void:
	var cards := _server.cards
	var slot := cards.slot(_card)
	if cards.is_owner(_card, self) and steps > 0:
		slot.params = _pack_card(steps, dt)
		slot.lag = _card_lag
	_emission = slot.emission * profile.card_depth * world_size() * 0.5
	_soot = slot.soot * profile.card_depth * world_size()
	_light_target.clear()
	if slot.emission > 1e-7:
		var c := slot.centre + _card_offset()
		_light_target.append([global_position + _card_right() * c.x * _mirror() + Vector3.UP * c.y, _emission])
	else:
		_light_target.append([global_position, 0.0])


## Fires that share a card alternate its side, except in the wind: they all lean the same way.
func _mirror() -> float:
	if _server.windy:
		return 1.0
	return -1.0 if _card >= 0 and _server.cards.user_index(_card, self) % 2 == 1 else 1.0


func _card_size() -> Vector2:
	var h := profile.card_height * world_size()
	return Vector2(h * _server.cards.res.x / _server.cards.res.y, h)


## Bottom left corner of the card, relative to the node (card axes, m).
func _card_offset() -> Vector2:
	var c := _card_size()
	var lag := _card_lag
	if _card >= 0 and not _server.cards.is_owner(_card, self):
		lag = _server.cards.slot(_card).lag
	return Vector2(-c.x * 0.5, -c.y * profile.card_anchor) + lag


func _wind() -> Vector3:
	return _server.wind_at(global_position) * profile.wind_influence * wind_scale


## Mirrors struct Card of card_common.glslinc.
func _pack_card(steps: int, dt: float) -> PackedFloat32Array:
	var p := profile
	var s := world_size()
	var k := 1.0 / sqrt(s)
	var size_ := _card_size()
	var cell := size_.y / _server.cards.res.y
	var right := _card_right()
	var flat := func(v: Vector3) -> Vector2: return Vector2(v.dot(right), v.y)
	var moved: Vector2 = flat.call(global_position - _last_pos)
	var vel2: Vector2 = flat.call(_velocity)
	var wind: Vector2 = flat.call(_wind())
	# the card hangs back while the fire moves, and moves by whole cells (no blur)
	var want := (vel2 * -0.1 + wind * WIND_ROOM).clamp(size_ * -0.3, size_ * 0.3)
	_card_walk += moved
	_card_soft = _card_soft.lerp(want, 1.0 - exp(-6.0 * dt * steps))
	var snapped_ := ((_card_walk + _card_soft) / cell).round() * cell
	var shift := (snapped_ - _card_at) / steps
	if not _card_ready:
		_card_ready = true
		_card_soft = Vector2.ZERO
		_card_walk = Vector2.ZERO
		snapped_ = Vector2.ZERO
		shift = Vector2.ZERO
	_card_at = snapped_
	_card_lag = snapped_ - _card_walk
	var off := _card_offset()
	var ev: Vector2 = flat.call(global_basis.orthonormalized() * p.velocity / k + _velocity * p.inherit_velocity)
	var es := p.emitter_size * s
	var shape := 0.0
	var half := Vector2((es.x + es.z) * 0.5, es.y)
	if p.shape == Shape.BOX:
		shape = 1.0
	elif p.shape == Shape.CYLINDER:
		shape = 1.0
		half = Vector2(es.x, es.y)
	elif p.shape == Shape.RING:
		shape = 2.0
		half = Vector2(es.x, es.y)
	elif p.shape == Shape.PORTS:
		# seen from the side, the crown is a row of flames
		shape = 1.0
		half = Vector2(es.x, es.y)
	return PackedFloat32Array([
		size_.x, size_.y, cell, 1.0,
		dt, _server.time, _seed, _strength,
		shift.x, shift.y, wind.x, wind.y,
		p.buoyancy, p.smoke_weight, p.turbulence, p.vorticity * k,
		p.sway, p.sway_speed * k, p.expansion, p.drag * k,
		p.eddy_size * s, p.eddy_speed * k, p.fine_swirl, p.border,
		p.burn_rate * k, p.heat, p.cooling * k * CARD_COOLING, p.radiation * k,
		p.smoke_yield if smoke_enabled else 0.0, p.smoke_fade * k * CARD_COOLING, AnyFireProfile.T_MAX, p.dirty_smoke if smoke_enabled else 0.0,
		-off.x, -off.y, half.x, half.y,
		ev.x, ev.y, p.push, p.radial_velocity / k,
		p.fuel, p.temperature, p.soot, p.softness * s,
		p.noise_amount, p.noise_scale * s, p.noise_speed / k, shape,
		-moved.x / steps, -moved.y / steps, 0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
		0.0, 0.0, 0.0, 0.0,
	])


# ---- internals: drawing ----------------------------------------------------------------------

func _refresh() -> void:
	var c := cells_for(profile, world_size(), AnyFireServer.quality, detail_scale)
	if not _server.fallback:
		var fit := _server.detail_for(c.cells, _volume)
		if fit < 1.0:
			c = cells_for(profile, world_size(), AnyFireServer.quality, detail_scale * fit)
	if _volume != null and _cells != c.cells:
		_release_volume()
	_full_cell = c.cell
	_full_size = c.size
	var share := profile.box_share(_box_clock * _k())
	if _box_ready:
		# the gas inside grows with the box: keep it around the emitter, not around the corner
		_box_frame.origin -= _box_frame.basis * (profile.volume_anchor * (_full_size * share - _box_size))
	_fitted = world_size()
	_cells = c.cells
	_cell = _full_cell * share
	_box_size = _full_size * share
	_before_cell = _cell
	_make_parts()
	var m := _box_material
	var p := profile
	var s := world_size()
	m.set_shader_parameter("ramp", p.lut())
	m.set_shader_parameter("t_max", AnyFireProfile.T_MAX)
	_fit_material()
	m.set_shader_parameter("max_steps", AnyFireServer.VIEW_STEPS[AnyFireServer.quality])
	m.set_shader_parameter("brightness", p.brightness)
	m.set_shader_parameter("flame_density", p.flame_density / s)
	m.set_shader_parameter("smoke_density", p.smoke_density / s)
	m.set_shader_parameter("smoke_color", p.smoke_color)
	m.set_shader_parameter("smoke_glow", p.smoke_glow)
	m.set_shader_parameter("hold_hue", p.hold_hue)
	var blue := p.reaction_color.srgb_to_linear()
	m.set_shader_parameter("reaction", Vector3(blue.r, blue.g, blue.b) * p.reaction_light / s)
	if not _server.fallback and p.card_height > 0.0:
		var cm := _server.cards.material(p)
		cm.set_shader_parameter("ramp", p.lut())
		cm.set_shader_parameter("t_max", AnyFireProfile.T_MAX)
		cm.set_shader_parameter("brightness", p.brightness)
		cm.set_shader_parameter("flame_density", p.flame_density)
		cm.set_shader_parameter("smoke_density", p.smoke_density)
		cm.set_shader_parameter("smoke_color", p.smoke_color)
		cm.set_shader_parameter("smoke_glow", p.smoke_glow)
		cm.set_shader_parameter("hold_hue", p.hold_hue)
		cm.set_shader_parameter("reaction", Vector3(blue.r, blue.g, blue.b) * p.reaction_light)
		cm.set_shader_parameter("depth", p.card_depth)
	var reach := maxf(_full_size.length(), p.card_height * s)
	_quad.custom_aabb = AABB(Vector3.ONE * -reach, Vector3.ONE * reach * 2.0)
	_notifier.aabb = AABB(Vector3.ONE * -reach * 0.7, Vector3.ONE * reach * 1.4)
	for l in _lights:
		l.light_color = p.light_color
		l.omni_range = p.light_range * s
		l.omni_attenuation = p.light_falloff
		l.distance_fade_begin = p.light_range * s * 7.0
		l.distance_fade_shadow = p.light_range * s * 3.0
		l.distance_fade_length = p.light_range * s * 1.5
	_set_shadows()
	if _sparks != null:
		_sparks.amount = maxi(1, int(p.sparks * p.spark_life))
		_sparks.lifetime = p.spark_life
		_sparks.explosiveness = 0.9 if p.duration > 0.0 and p.duration < 0.5 else 0.0
		var sp := _spark_material
		sp.set_shader_parameter("speed", p.spark_speed / _k())
		sp.set_shader_parameter("gravity", p.spark_gravity)
		sp.set_shader_parameter("eddy", p.eddy_size * s)
		sp.set_shader_parameter("burst", p.velocity / _k() * 0.8 if p.turns_with_node else Vector3.ZERO)
		var blast := p.shape == Shape.BLAST
		sp.set_shader_parameter("ball", blast)
		sp.set_shader_parameter("floor_y", -1e6)
		sp.set_shader_parameter("radial", (p.emitter_size.x / maxf(p.duration, 0.05) if blast else p.radial_velocity) / _k() * 0.5)
		sp.set_shader_parameter("emitter_size", p.emitter_size * s)
		var d := (_sparks.draw_pass_1 as QuadMesh).material as ShaderMaterial
		d.set_shader_parameter("size", p.spark_size * s)
		d.set_shader_parameter("glow", p.spark_glow)
		d.set_shader_parameter("ramp", p.lut())
		var r := _full_size.length() * 0.7 + p.spark_speed * p.spark_life * 1.5 * s
		_sparks.visibility_aabb = AABB(Vector3.ONE * -r, Vector3.ONE * r * 2.0)


func _k() -> float:
	return 1.0 / sqrt(world_size())


## What the ray march has to know about the box (every frame, while it opens).
func _fit_material() -> void:
	_box_material.set_shader_parameter("box_size", _box_size)
	_box_material.set_shader_parameter("cell", _cell)
	_box_material.set_shader_parameter("near_fade", _box_size.length() * 0.06)


## The nodes that draw the fire: internal children, never saved in the scene.
func _make_parts() -> void:
	if _box == null:
		_box = MeshInstance3D.new()
		_box.mesh = BoxMesh.new()
		_box.top_level = true
		_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_box.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_box_material = ShaderMaterial.new()
		_box_material.shader = preload("res://addons/anyfire/shaders/anyfire_volume.gdshader")
		_box.material_override = _box_material
		_box.visible = false
		add_child(_box, false, Node.INTERNAL_MODE_BACK)
		_quad = MeshInstance3D.new()
		_quad.mesh = QuadMesh.new()
		_quad.top_level = true
		_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_quad.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_quad.visible = false
		add_child(_quad, false, Node.INTERNAL_MODE_BACK)
		_notifier = VisibleOnScreenNotifier3D.new()
		_notifier.top_level = true
		add_child(_notifier, false, Node.INTERNAL_MODE_BACK)
	var want := profile.light_count if light_enabled and profile.light_energy > 0.0 else 0
	while _lights.size() > want:
		(_lights.pop_back() as Node).queue_free()
	while _lights.size() < want:
		var l := OmniLight3D.new()
		l.top_level = true
		l.visible = false
		l.light_energy = 0.0
		l.light_specular = 0.6
		l.shadow_bias = 0.05
		l.shadow_normal_bias = 1.5
		l.distance_fade_enabled = true
		add_child(l, false, Node.INTERNAL_MODE_BACK)
		_lights.append(l)
	var sparks := sparks_enabled and profile.sparks > 0.0
	if not sparks and _sparks != null:
		_sparks.queue_free()
		_sparks = null
	elif sparks and _sparks == null:
		_sparks = GPUParticles3D.new()
		_sparks.top_level = true
		_sparks.local_coords = false
		_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sparks.emitting = false
		_spark_material = ShaderMaterial.new()
		_spark_material.shader = preload("res://addons/anyfire/shaders/anyfire_sparks.gdshader")
		_sparks.process_material = _spark_material
		var quad := QuadMesh.new()
		var dm := ShaderMaterial.new()
		dm.shader = preload("res://addons/anyfire/shaders/anyfire_spark_draw.gdshader")
		quad.material = dm
		_sparks.draw_pass_1 = quad
		add_child(_sparks, false, Node.INTERNAL_MODE_BACK)


func _draw(awake: bool) -> void:
	_notifier.global_position = global_position + Vector3.UP * _full_size.y * (0.5 - profile.volume_anchor.y)
	var tick := (Engine.get_process_frames() + get_instance_id()) % 8 == 0
	if _volume != null:
		_box.visible = _volume.ready
		_box.global_transform = Transform3D(_box_frame.basis.scaled_local(_box_size), _box_frame * (_box_size * 0.5))
		var m := _box_material
		if profile.start_size < 1.0:
			_fit_material()
		if m.get_shader_parameter("gas") != _volume.gas:
			m.set_shader_parameter("gas", _volume.gas)
			m.set_shader_parameter("light_field", _volume.light)
			m.set_shader_parameter("blocks", _volume.blocks)
			m.set_shader_parameter("shade", _volume.shade)
		m.set_shader_parameter("opacity", smoothstep(0.0, 1.0, _volume_alpha))
		m.set_shader_parameter("step_scale", _server.view_step)
		m.set_shader_parameter("dither", fposmod(Engine.get_process_frames() * 0.618034, 1.0))
		var way := _box_frame.basis.transposed() * _drift
		if profile.turns_with_node:
			way += profile.velocity * sqrt(world_size()) * _free      # a jet arrives there alight as well
		m.set_shader_parameter("trail", _trail(way, _box_size))
		if tick or _volume_age < 0.1:
			var sun := _server.sun_for(get_world_3d())
			m.set_shader_parameter("sun_direction", _box_frame.basis.transposed() * (sun[0] as Vector3))
			m.set_shader_parameter("sun_light", sun[1])
			m.set_shader_parameter("ambient", _server.ambient_for(self))
			m.set_shader_parameter("soften", clampf((_cell_pixels() - 2.0) / 2.5, 0.0, 1.0))
	if _card >= 0:
		var s := world_size()
		var slot := _server.cards.slot(_card)
		var size_ := _card_size()
		var off := _card_offset()
		var mir := _mirror()
		var ready_ := _server.cards.gas.texture_rd_rid.is_valid() and slot.params.size() > 0
		_quad.visible = ready_ and awake
		if ready_ and _quad.material_override != _server.cards.material(profile):
			_quad.material_override = _server.cards.material(profile)
		_quad.global_position = global_position
		_quad.set_instance_shader_parameter("card", Vector4(_card, mir, smoothstep(0.0, 1.0, _card_alpha), s))
		_quad.set_instance_shader_parameter("frame", Vector4(size_.x, size_.y, off.x, off.y))
		_quad.set_instance_shader_parameter("glow", Vector4(slot.centre.x, slot.centre.y, slot.emission / (s * s) * 12.0, 0.0))
		var way := _trail(Vector3(_drift.dot(_card_right()), _drift.y, 0.0), Vector3(size_.x, size_.y, 1.0))
		_quad.set_instance_shader_parameter("trail", Vector4(way.x, way.y, 0.0, 0.0))
		if tick or _card_age < 0.1:
			var cm := _server.cards.material(profile)
			cm.set_shader_parameter("sun_light", _server.sun_for(get_world_3d())[1])
			cm.set_shader_parameter("ambient", _server.ambient_for(self))
			cm.set_shader_parameter("reveal", 1.0 if AnyFireServer.show_cards else 0.0)


## Share of the way to the wall that the gas covers while it still burns, per axis of the box.
func _trail(way: Vector3, room: Vector3) -> Vector3:
	return (way * FLAME_LIFE * 2.0 * sqrt(world_size()) / room).limit_length(1.0)


## Samples the ray march of this fire would take with steps of one cell, counting empty space.
func view_work() -> float:
	if _volume == null or _box == null or not _box.visible or not _on_screen():
		return 0.0
	var px := _cell_pixels()
	var view := _view_pixels()
	var area := minf(maxi(_cells.x, _cells.z) * px, view.x) * minf(_cells.y * px, view.y)
	return area * (_cells.x + _cells.z) * 0.5


## Size of one gas cell on the screen (pixels).
func _cell_pixels() -> float:
	var cam := _camera()
	if cam == null:
		return 0.0
	var d := maxf(view_distance() - _box_size.length() * 0.25, cam.near)
	return _cell / d * _view_pixels().y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5))


## Resolution the 3D scene is drawn at: the 2D size times the stretch and the 3D scale.
func _view_pixels() -> Vector2:
	var vp := get_viewport()
	return vp.get_visible_rect().size * vp.get_stretch_transform().get_scale() * vp.scaling_3d_scale


## The loop follows the flame: it swells and sinks a little with the light the fire gives.
func _update_sound(delta: float) -> void:
	if loop_sound == null or Engine.is_editor_hint():
		return
	var loud := clampf(_strength if burn_field == null else burn_field.spark_strength(), 0.0, 1.0)
	_loudness = lerpf(_loudness, loud, 1.0 - exp(-delta * (9.0 if loud > _loudness else 5.0)))
	_mean_emission = lerpf(_mean_emission, _emission, 1.0 - exp(-delta * 0.7))
	if _loudness < 0.01 and loud < 0.01:
		if _player != null and _player.playing:
			_player.stop()
		return
	if _player == null:
		var room := profile.volume_size * world_size()
		var reach := maxf(room.x, maxf(room.y, room.z))
		_player = AudioStreamPlayer3D.new()
		_player.stream = loop_sound
		_player.bus = sound_bus
		# full level up to about one flame away, gone at some fifteen
		_player.unit_size = clampf(0.9 + reach * 0.8, 1.0, 14.0)
		_player.max_distance = _player.unit_size * 15.0
		_player.max_db = 0.0
		_player.attenuation_filter_cutoff_hz = 7000.0
		_player.attenuation_filter_db = -14.0
		# two equal fires side by side must not play in unison
		_player.pitch_scale = sound_pitch * randf_range(0.97, 1.03)
		add_child(_player, false, Node.INTERNAL_MODE_BACK)
	var swell := clampf(_emission / maxf(_mean_emission, 1e-9), 0.4, 2.0) if _mean_emission > 0.0 else 1.0
	_player.volume_db = sound_db + linear_to_db(maxf(_loudness, 0.0001)) + 6.0 * (sqrt(swell) - 1.0)
	if not _player.playing:
		_player.play(randf() * loop_sound.get_length())


## Of a fire with several lights only the strongest casts shadows: each one that does redraws
## the six sides of a cube map.
func _set_shadows() -> void:
	var on := casts_shadow and profile != null and profile.light_shadow
	_shadow_light = mini(_shadow_light, maxi(_lights.size() - 1, 0))
	if _light_target.size() == _lights.size():
		for i in _lights.size():
			if float(_light_target[i][1]) > float(_light_target[_shadow_light][1]) * 1.8:
				_shadow_light = i
	for i in _lights.size():
		var l := _lights[i]
		l.shadow_enabled = on and i == _shadow_light
		l.light_size = profile.light_radius * world_size() if l.shadow_enabled else 0.0


func _update_parts(delta: float) -> void:
	var s := world_size()
	_update_sound(delta)
	# a shadow map is redrawn whenever its light moves: the light of a fire that stays put moves
	# a few times a second (its brightness still flickers every frame)
	_light_wait += delta
	var pace := SHADOW_STEP if casts_shadow else (CARD_STEP if _volume == null else 0.0)
	var moves := _light_wait >= pace or not global_position.is_equal_approx(_last_pos)
	var blast := profile.shape == Shape.BLAST
	# where a mesh gets eight lights at most, none is spent on what nobody would see
	var least := 0.1 * s * s if blast and _server.few_lights else 0.001
	for i in _lights.size():
		var l := _lights[i]
		var energy := 0.0
		if i < _light_target.size():
			var t: Array = _light_target[i]
			energy = profile.light_energy * float(t[1]) * LIGHT_UNIT / s
			# soft ceiling, shared by the lights of a large fire
			var top := profile.light_max / _lights.size()
			energy = top * (1.0 - exp(-energy / top)) * light_scale
			var at: Vector3 = t[0]
			if _server.few_lights and not blast and _server.outshone(at, energy):
				energy = 0.0
				l.light_energy = 0.0
			if l.light_energy <= 0.001:
				l.global_position = at
			elif moves:
				l.global_position = l.global_position.lerp(at, 1.0 - exp(-14.0 * _light_wait)) + (global_position - _last_pos) * 0.6
		# fast up (a flash is a flash), a little softer down
		var rate := 60.0 if energy > l.light_energy else 22.0
		l.light_energy = lerpf(l.light_energy, energy, 1.0 - exp(-rate * delta))
		l.visible = l.light_energy > least
	if moves:
		_light_wait = 0.0
	if _sparks != null:
		var on := _strength
		if burn_field != null:
			on = burn_field.spark_strength()
		_sparks.emitting = on > 0.02
		_spark_material.set_shader_parameter("strength", clampf(on, 0.0, 1.0))
		var frame := Transform3D(global_basis.orthonormalized(), global_position)
		if burn_field != null:
			frame = burn_field.spark_frame()
			_spark_material.set_shader_parameter("emitter_size", burn_field.spark_extents())
		elif blast:
			# they come out of the ball as it swells, not from where it has yet to get
			frame.origin += frame.basis * profile.velocity / _k() * minf(_age, profile.duration / _k())
			_spark_material.set_shader_parameter("emitter_size", profile.emitter_size * s * profile.swell(_age * _k()).x)
			_spark_material.set_shader_parameter("floor_y", global_position.y + floor_offset if floor_enabled else -1e6)
		_sparks.global_transform = frame
		_spark_material.set_shader_parameter("wind", _server.wind_at(global_position))
		var carry := 1.0 if _volume != null and _volume.ready else 0.0
		_spark_material.set_shader_parameter("carry", carry)
		if carry > 0.0:
			_spark_material.set_shader_parameter("velocity_field", _volume.velocity)
			var to_uvw := Transform3D(_box_frame.basis.scaled_local(_box_size), _box_frame.origin).affine_inverse()
			_spark_material.set_shader_parameter("world_to_box", Projection(to_uvw))
			_spark_material.set_shader_parameter("box_to_world", _box_frame.basis)


func _show_parts(on: bool) -> void:
	for l in _lights:
		l.visible = on
		if not on:
			l.light_energy = 0.0
	if _sparks != null and not on:
		_sparks.emitting = false
	if _player != null and not on:
		_player.stop()
	if _fallback != null:
		_fallback.visible = on


## No compute shaders here: flames drawn from noise instead of simulated.
func _show_fallback(delta: float) -> void:
	if _box == null:
		_make_parts()
	if _fallback == null:
		_fallback = AnyFireFallback.new()
		add_child(_fallback, false, Node.INTERNAL_MODE_BACK)
	if profile.shape == Shape.JET:
		_reach_jet(delta)
	var alive := _fallback.follow(self, _age, _strength, _jet, _drift, _server.time, delta, _seed)
	_emission = _fallback.emission
	_light_target = [[_fallback.centre, _emission]]
	_update_parts(delta)
	if not alive:
		_finish()

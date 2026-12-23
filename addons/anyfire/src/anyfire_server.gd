@tool
class_name AnyFireServer
extends Node
## Runs every fire of the game: fixed time step, GPU resources, level of detail, wind, sun.
##
## You never have to add it: the first AnyFire creates it under the root of the tree. The
## static members are the global settings:
##
##     AnyFireServer.quality = AnyFireServer.Quality.MEDIUM
##     AnyFireServer.max_volumes = 4      # AUTO fires beyond the 4 nearest use the 2D version
##     AnyFireServer.wind = Vector3(2, 0, 0)

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const DT := 1.0 / 60.0
const DETAIL_SCALE: Array[float] = [0.5, 0.75, 1.0, 1.35]
const PRESSURE_SWEEPS: Array[int] = [6, 8, 10, 14]
const VIEW_STEPS: Array[int] = [48, 80, 128, 192]
## Ray march samples (millions, before skipping empty space) worth spending on a frame. With
## more fire than that on screen, every fire takes longer steps.
const VIEW_BUDGET: Array[float] = [60.0, 150.0, 300.0, 900.0]

## Cells of every simulation. Applies to fires lit from now on (restart() applies it to a
## fire that is already burning).
static var quality: Quality = Quality.HIGH
## How many AUTO fires may burn as 3D volumes at the same time (the nearest ones).
static var max_volumes := 6
## Budget of 3D cells for the whole game. Fires lit when it is nearly used up get a coarser
## grid, so a chain of explosions slows down gracefully instead of stalling.
static var max_cells := 9_000_000
## How many fires may cast real shadows at the same time (the nearest ones). Shadows of moving
## lights are the most expensive part of a scene full of torches.
static var max_shadows := 4
## Debug: draws the bare quads of the 2D fires.
static var show_cards := false
## Global wind (m/s), added to the AnyFireWind nodes.
static var wind := Vector3.ZERO
## Freezes every simulation.
static var paused := false
## Simulated seconds per real second (slow motion below 1).
static var time_scale := 1.0
## Colour of the ambient light on the smoke. Alpha 0: guessed from the Environment.
static var ambient_override := Color(0, 0, 0, 0)

static var _instance: AnyFireServer

var gpu: AnyFireGpu
var cards: AnyFireCards
## GPU not available (Compatibility renderer, headless): fires draw a procedural flame.
var fallback := false
## The renderer lights each mesh with eight point lights at most (Mobile, Compatibility).
var few_lights := false
var time := 0.0
## Some wind is blowing somewhere.
var windy := false
## CPU time of the last frame (ms).
var cpu_ms := 0.0
## Length of the ray march steps (cells), see VIEW_BUDGET.
var view_step := 1.0

var _fires: Array[AnyFire] = []
var _burnables: Array[Node] = []
var _colliders: Array[Node3D] = []
var _winds: Array[Node3D] = []
var _suns: Array[DirectionalLight3D] = []
var _suns_dirty := true
var _glares: Array[Array] = []          # the lights of the explosions: where, energy, range, falloff
var _pool: Array[AnyFireVolume] = []
var _acc := 0.0
var _lod_clock := 0.0
var _started := false


static func get_instance(from: Node) -> AnyFireServer:
	if not is_instance_valid(_instance):
		_instance = AnyFireServer.new()
		_instance.name = "AnyFireServer"
		_instance.process_priority = 1000
		_instance.process_mode = Node.PROCESS_MODE_PAUSABLE
		from.get_tree().root.add_child.call_deferred(_instance)
	return _instance


## Creates the GPU resources ahead of time (call it from a loading screen: `count` boxes of
## the size this profile needs), so the first explosion does not hitch. For an explosion it also
## prepares the particles, which takes a few frames and a 3D camera in use.
static func prewarm(from: Node, profile: AnyFireProfile, count := 1, size := 1.0) -> void:
	var s := get_instance(from)
	s._start()
	profile.lut()
	if profile.shape == AnyFireProfile.Shape.BLAST:
		AnyFireBlast.prewarm(s, from.get_tree(), profile.lut(), s.fallback)
	if s.fallback:
		return
	var cells: Vector3i = AnyFire.cells_for(profile, size, quality).cells
	var made: Array[AnyFireVolume] = []
	for i in count:
		made.append(s.acquire_volume(cells))
	for v in made:
		s.release_volume(v)


func _enter_tree() -> void:
	_start()
	get_tree().node_added.connect(_on_node_added)


func _exit_tree() -> void:
	get_tree().node_added.disconnect(_on_node_added)
	AnyFireProfile._ramps.clear()
	AnyFireBlast._meshes.clear()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_dispose()


func _start() -> void:
	if _started:
		return
	_started = true
	gpu = AnyFireGpu.new()
	fallback = not gpu.ok
	few_lights = RenderingServer.get_current_rendering_method() != "forward_plus"
	if not fallback:
		cards = AnyFireCards.new(gpu)


func _dispose() -> void:
	if gpu == null:
		return
	for v in _pool:
		v.dispose()
	_pool.clear()
	if cards != null:
		cards.dispose()
		cards = null
	gpu.dispose()
	gpu = null
	_started = false
	if _instance == self:
		_instance = null


func _on_node_added(node: Node) -> void:
	if node is DirectionalLight3D:
		_suns_dirty = true


# ---- registry ------------------------------------------------------------------------------

## Fires, burnables, colliders and winds call this when they enter the tree...
static func join(node: Node3D) -> void:
	var s := get_instance(node)
	s._start()
	if node is AnyFire:
		if not s._fires.has(node):
			s._fires.append(node)
	elif node is AnyFireCollider:
		s._colliders.append(node)
	elif node is AnyFireWind:
		s._winds.append(node)
	else:
		s._burnables.append(node)


## ... and this when they leave it.
static func leave(node: Node3D) -> void:
	if not is_instance_valid(_instance):
		return
	if node is AnyFire:
		_instance._fires.erase(node)
	elif node is AnyFireCollider:
		_instance._colliders.erase(node)
	elif node is AnyFireWind:
		_instance._winds.erase(node)
	else:
		_instance._burnables.erase(node)


func fires() -> Array[AnyFire]:
	return _fires


func burnables() -> Array[Node]:
	return _burnables


## Heat felt at a point, 0 (none) to 1 and beyond (inside the flames). For damage, fuses,
## characters that step back... Costs nothing on the GPU.
static func heat_at(pos: Vector3) -> float:
	var h := 0.0
	if is_instance_valid(_instance):
		for f in _instance._fires:
			var r := f.heat_radius()
			if r > 0.01:
				var d := f.heat_centre().distance_to(pos)
				h += maxf(0.0, 1.0 - d / (r * 2.0)) * 1.4
	return h


# ---- volumes: recycled, because creating textures in the middle of the game hitches ------------

func acquire_volume(cells: Vector3i) -> AnyFireVolume:
	for v in _pool:
		if not v.in_use and v.cells == cells:
			v.in_use = true
			RenderingServer.call_on_render_thread(v.reset)
			return v
	# do not hoard boxes of sizes nobody uses any more
	var idle := 0
	for i in range(_pool.size() - 1, -1, -1):
		if not _pool[i].in_use:
			idle += 1
			if idle > 6:
				RenderingServer.call_on_render_thread(_pool[i].dispose)
				_pool.remove_at(i)
	var n := AnyFireVolume.new(gpu, cells)
	n.in_use = true
	RenderingServer.call_on_render_thread(n.create)
	_pool.append(n)
	return n


## Resolution factor (1, 0.8, 0.65, 0.5) that fits a new box in max_cells.
func detail_for(cells: Vector3i, own: AnyFireVolume) -> float:
	var busy := 0
	for v in _pool:
		if v.in_use and v != own:
			busy += v.cells.x * v.cells.y * v.cells.z
	var want := cells.x * cells.y * cells.z
	for f: float in [1.0, 0.8, 0.65]:
		if busy + want * f * f * f <= max_cells:
			return f
	return 0.5


func release_volume(v: AnyFireVolume) -> void:
	v.in_use = false


## Numbers for a debug overlay.
func report() -> Dictionary:
	var volumes := 0
	var cells := 0
	var mb := 0.0
	for v in _pool:
		mb += v.megabytes()
		if v.in_use:
			volumes += 1
			cells += v.cells.x * v.cells.y * v.cells.z
	return {"fires": _fires.size(), "volumes": volumes, "cells": cells, "megabytes": mb + (cards.megabytes() if cards != null else 0.0),
		"cards": cards.used() if cards != null else 0}


# ---- the frame -------------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not _started or paused:
		return
	var began := Time.get_ticks_usec()
	_acc += minf(delta, 0.1) * time_scale
	# a GPU that cannot keep up slows the fire down instead of piling steps up (without compute
	# shaders a step costs next to nothing: there the fire always keeps up with the clock)
	var steps := mini(int(_acc / DT), 6 if fallback else 2)
	_acc = minf(_acc - steps * DT, DT * 2.0)

	_lod_clock -= delta
	if _lod_clock <= 0.0:
		_lod_clock = 0.2
		_pick_volumes()
	if _suns_dirty:
		_suns_dirty = false
		_suns.clear()
		for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
			_suns.append(n)

	windy = wind != Vector3.ZERO
	for n in _winds:
		windy = windy or n.is_visible_in_tree()

	if few_lights:
		_find_glares()
	for b in _burnables:
		b.advance(steps, DT, time)
	for f in _fires.duplicate():
		if is_instance_valid(f):
			f._advance(steps, DT, delta * time_scale)
	if cards != null:
		cards.flush(steps, DT, time)
	time += steps * DT

	var work := 0.0
	for f in _fires:
		work += f.view_work()
	view_step = lerpf(view_step, clampf(work / (VIEW_BUDGET[quality] * 1e6), 0.7, 2.0), 1.0 - exp(-8.0 * delta))
	cpu_ms = (Time.get_ticks_usec() - began) / 1000.0


func _find_glares() -> void:
	_glares.clear()
	for f in _fires:
		if f.profile != null and f.profile.shape == AnyFireProfile.Shape.BLAST:
			for l in f._lights:
				if l.visible:
					_glares.append([l.global_position, l.light_energy, l.omni_range, l.omni_attenuation])


## Next to an explosion nobody would notice this light. Mobile and Compatibility give each mesh the
## eight lights nearest to its middle, faint ones too: left on, a few embers take the place of the
## fireball, and the ground under it stays dark.
func outshone(at: Vector3, energy: float) -> bool:
	var sum := 0.0
	for g in _glares:
		var d := (g[0] as Vector3).distance_to(at)
		if d < g[2]:
			sum += g[1] * pow(1.0 - pow(d / g[2], 4.0), 2.0) * pow(maxf(d, 1.0), -g[3])
	return sum > energy * 6.0


func _pick_volumes() -> void:
	var autos: Array = []
	for f in _fires:
		if f.mode == AnyFire.Mode.AUTO:
			var d := f.view_distance()
			autos.append([d / maxf(f.volume_distance * f.world_size(), 0.01), f])
	autos.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var near: Array = []
	for f in _fires:
		if f.light_enabled and f.shadow_enabled and f.profile != null and f.profile.light_shadow and f.is_burning():
			near.append([f.view_distance() / maxf(f.world_size() * f.profile.light_range, 0.1), f])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var blasts := 0
	for i in near.size():
		var f := near[i][1] as AnyFire
		var casts := i < max_shadows
		if casts and fallback and f.profile.shape == AnyFireProfile.Shape.BLAST:
			# Compatibility adds up the lights with shadows after converting them to sRGB: with
			# several explosions the ground would turn white
			casts = blasts == 0
			blasts += 1
		f.casts_shadow = casts
		if f.casts_shadow:
			f._set_shadows()
	var budget := max_volumes
	for f in _fires:
		if f.mode == AnyFire.Mode.VOLUME:
			budget -= 1
	for a: Array in autos:
		var f: AnyFire = a[1]
		# hysteresis: a fire at the edge does not flip back and forth
		var limit := 1.12 if f.wants_volume else 0.95
		f.wants_volume = a[0] < limit and budget > 0
		if f.wants_volume:
			budget -= 1


# ---- surroundings ------------------------------------------------------------------------------

func wind_at(pos: Vector3) -> Vector3:
	var w := wind
	for n in _winds:
		w += n.wind_at(pos, time)
	return w


## Direction to the brightest directional light and its colour × energy.
func sun_for(world: World3D) -> Array:
	var best: DirectionalLight3D = null
	for l in _suns:
		if is_instance_valid(l) and l.is_visible_in_tree() and l.get_world_3d() == world:
			if best == null or l.light_energy > best.light_energy:
				best = l
	if best == null:
		return [Vector3.UP, Vector3.ZERO]
	var c := best.light_color.srgb_to_linear() * best.light_energy
	return [best.global_basis.z.normalized(), Vector3(c.r, c.g, c.b)]


func ambient_for(node: Node3D) -> Vector3:
	if ambient_override.a > 0.0:
		return Vector3(ambient_override.r, ambient_override.g, ambient_override.b)
	var env: Environment = null
	var cam := node.get_viewport().get_camera_3d()
	if cam != null and cam.environment != null:
		env = cam.environment
	elif node.get_world_3d() != null:
		env = node.get_world_3d().environment
	if env == null:
		return Vector3(0.02, 0.02, 0.025)
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_DISABLED:
		return Vector3.ZERO
	var c := env.ambient_light_color.srgb_to_linear() * env.ambient_light_energy
	if env.ambient_light_source != Environment.AMBIENT_SOURCE_COLOR and env.background_mode == Environment.BG_SKY:
		var sky := Color(0.35, 0.42, 0.55) * env.background_energy_multiplier
		c = c.lerp(sky, env.ambient_light_sky_contribution)
	return Vector3(c.r, c.g, c.b)


## Up to 8 colliders that touch a sphere around `centre`.
func colliders_near(centre: Vector3, radius: float) -> Array[Node3D]:
	var out: Array[Node3D] = []
	for c in _colliders:
		var reach: float = c.reach()
		if reach > 0.0 and c.is_visible_in_tree() and c.global_position.distance_to(centre) < radius + reach:
			out.append(c)
			if out.size() == 8:
				break
	return out

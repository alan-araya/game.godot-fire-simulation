@tool
class_name AnyFireBurnSpots
extends RefCounted
## Burning without compute shaders: a few dozen spots over the surface of an object catch from
## one another, burn for a while and go out. They stand in for the simulated burn field and fill
## a small 3D texture with the same meaning, so the same materials char and vanish.
## Internal: AnyFireBurnable creates it by itself.

const MAX_SPOTS := 40
const GOOD_SPOTS := 24
const GRID := 12            # texels along the longest side
const REFRESH := 0.2        # s between two updates of the texture
const SPREAD := 0.43        # matches the pace of the simulated field

var consumed := 0.0
var burning := 0.0
var centre := Vector3.ONE * 0.5               # middle of the flames, share of the box
var texture := ImageTexture3D.new()
var gap := 0.3                                # between spots (m)
var at := PackedVector3Array()                # m, from the corner of the box
var flame := PackedFloat32Array()             # 0..1, always MAX_SPOTS long

var _size := Vector3.ONE
var _heat := PackedFloat32Array()
var _fuel := PackedFloat32Array()
var _gain := PackedFloat32Array()             # heat arriving from the neighbours (1/s)
var _near: Array[PackedInt32Array] = []
var _res := Vector3i.ONE
var _ruler := PackedInt32Array()              # the spot each texel follows
var _wait := 0.0


## `surface`: amount of object per cell; `size`: of the box in metres.
func _init(surface: PackedByteArray, cells: Vector3i, size: Vector3) -> void:
	_size = size
	var cell := size / Vector3(cells)
	var skin := PackedInt32Array()
	for i in surface.size():
		if surface[i] >= 2:
			skin.append(i)
	var side := (cell.x + cell.y + cell.z) / 3.0
	gap = maxf(sqrt(skin.size() * side * side / MAX_SPOTS) * 0.95, side)
	# (a crown full of leaves has far more cells than its outline: with that gap it would end up
	# with a handful of huge flames, so look again with a smaller one)
	for look in 3:
		_scatter(skin, cells, cell)
		if at.size() >= GOOD_SPOTS or gap <= side:
			break
		gap = maxf(gap * pow(at.size() / 32.0, 0.4), side)
	for i in at.size():
		var list := PackedInt32Array()
		for j in at.size():
			if i != j and at[i].distance_to(at[j]) < gap * 2.1:
				list.append(j)
		_near.append(list)
	_res = Vector3i((size / size[size.max_axis_index()] * GRID).ceil()).max(Vector3i(2, 2, 2))
	for z in _res.z:
		for y in _res.y:
			for x in _res.x:
				var p := (Vector3(x, y, z) + Vector3.ONE * 0.5) / Vector3(_res) * size
				var best := 0
				var best_d := INF
				for i in at.size():
					var d := at[i].distance_squared_to(p)
					if d < best_d:
						best_d = d
						best = i
				_ruler.append(best)
	_fill()
	texture.create(Image.FORMAT_RGBA8, _res.x, _res.y, _res.z, false, _slices())


## Cells of the surface in a scattered order, keeping the ones far enough from those already chosen.
func _scatter(skin: PackedInt32Array, cells: Vector3i, cell: Vector3) -> void:
	at.clear()
	var stride := 7919 if skin.size() % 7919 != 0 else 7907      # both prime: every cell gets its turn
	for k in mini(skin.size(), 1200):
		var i := skin[(k * stride) % skin.size()]
		var p := (Vector3(i % cells.x, (i / cells.x) % cells.y, i / (cells.x * cells.y)) + Vector3.ONE * 0.5) * cell
		var free := true
		for q in at:
			if q.distance_squared_to(p) < gap * gap:
				free = false
				break
		if free:
			at.append(p)
			if at.size() == MAX_SPOTS:
				return


## Back to new.
func clear() -> void:
	_fill()
	texture.update(_slices())


func _fill() -> void:
	flame.resize(MAX_SPOTS)
	flame.fill(0.0)
	_heat.resize(at.size())
	_heat.fill(0.0)
	_gain.resize(at.size())
	_fuel.resize(at.size())
	_fuel.fill(1.0)
	consumed = 0.0
	burning = 0.0


## Heat (or water, `power` < 0) within `radius` metres of a point, or of the line from it to
## `point + way`; the nearest spot always feels it.
func touch(point: Vector3, radius: float, power: float, way := Vector3.ZERO) -> void:
	var nearest := -1
	var nearest_d := INF
	var far := PackedFloat32Array()
	for i in at.size():
		var d := at[i].distance_to(point if way == Vector3.ZERO else Geometry3D.get_closest_point_to_segment(at[i], point, point + way))
		far.append(d)
		if d < nearest_d:
			nearest_d = d
			nearest = i
	# the closest one feels it whole, the others less and less
	var base := nearest_d * nearest_d if power > 0.0 else 0.0
	for i in at.size():
		if far[i] < radius:
			_feel(i, power * (1.0 - (far[i] * far[i] - base) / (radius * radius)))
	if nearest >= 0 and nearest_d >= radius and nearest_d < radius + gap:
		_feel(nearest, power)


## Water leaves the spot soaked (heat below zero): it takes a while to dry before it can catch
## again. Otherwise the flames that are still dying next to it would light it right back.
func _feel(i: int, power: float) -> void:
	_heat[i] = minf(_heat[i] + power, 1.6) if power > 0.0 else minf(_heat[i], 1.0 + power * 3.0)


## True when the texture (and `consumed`, `burning`) were updated.
func step(dt: float, up: Vector3, spread: float, climb: float, burn_time: float, ember_time: float) -> bool:
	# a spot catches from the neighbour that heats it most (adding them all up would make a small
	# object flare up at once)
	_gain.fill(0.0)
	for i in at.size():
		if flame[i] > 0.1:
			for j in _near[i]:
				if _heat[j] < 1.0:
					var way := at[j] - at[i]
					var far := way.length()
					var rise := way.dot(up) / far
					_gain[j] = maxf(_gain[j], spread / far * flame[i] * (1.0 + climb * rise if rise > 0.0 else 1.0 + 0.65 * rise))
	for i in at.size():
		_heat[i] += dt * _gain[i] * SPREAD
		if _heat[i] >= 1.0 and _fuel[i] > 0.0:
			# grows in a second, sinks with the last third of its fuel
			flame[i] = move_toward(flame[i], minf(_fuel[i] * 3.0, 1.0), dt / 1.1)
			_fuel[i] -= dt / burn_time * flame[i]
			if _fuel[i] < 0.015:
				_fuel[i] = 0.0      # spent. (The flame shrinks with the fuel: alone, it would never end)
		else:
			flame[i] = move_toward(flame[i], 0.0, dt / 0.5)
			if _heat[i] < 0.0:
				_heat[i] *= 1.0 - 0.12 * dt      # it dries
			else:
				_heat[i] = maxf(_heat[i] - dt * (1.0 / ember_time if _fuel[i] <= 0.0 else 0.04), 0.0)
	_wait -= dt
	if _wait > 0.0:
		return false
	_wait = REFRESH
	var fires := 0.0
	var left := 0.0
	var sum := Vector3.ZERO
	for i in at.size():
		fires += flame[i]
		left += _fuel[i]
		sum += at[i] * flame[i]
	burning = fires / maxf(at.size(), 1.0)
	consumed = 1.0 - left / maxf(at.size(), 1.0)
	if fires > 0.01:
		centre = sum / fires / _size
	texture.update(_slices())
	return true


## r heat · g burning · b consumed, as in the simulated field.
func _slices() -> Array[Image]:
	var tones := PackedInt32Array()
	for i in at.size():
		tones.append(int(clampf(_heat[i], 0.0, 1.0) * 255.0) | int(flame[i] * 255.0) << 8 | int((1.0 - _fuel[i]) * 255.0) << 16)
	var data := PackedInt32Array()
	data.resize(_ruler.size())
	if not tones.is_empty():
		for i in _ruler.size():
			data[i] = tones[_ruler[i]]
	var bytes := data.to_byte_array()
	var out: Array[Image] = []
	var one := _res.x * _res.y * 4
	for z in _res.z:
		out.append(Image.create_from_data(_res.x, _res.y, false, Image.FORMAT_RGBA8, bytes.slice(z * one, (z + 1) * one)))
	return out

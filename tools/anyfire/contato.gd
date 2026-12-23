extends SceneTree
## Mede o alcance do fogo sobre os objetos: em quanto tempo acende uma caixa, conforme a distância. É por
## aqui que se confere se os fogos 3D, os 2D e o modo sem compute shader queimam as coisas no mesmo ritmo.
##
##   godot --path . --script tools/anyfire/contato.gd -- [perfil] [escala das distâncias]
##       "lado": distância do eixo da chama até a face da caixa · "cima": altura da face de baixo
##       torch 1 (padrão), campfire 2.2, brazier 2.2, candle 0.2, ground_fire 6
##   godot --path . --script tools/anyfire/contato.gd -- vizinhas
##       uma caixa (ou uma viga) em chamas e a caixa ao lado: distância entre as faces
##   (com --rendering-method gl_compatibility --disable-vsync, o modo sem compute shader)

const GAPS: Array[float] = [0.0, 0.03, 0.06, 0.09, 0.12, 0.16, 0.2]
const NEIGHBOURS: Array[float] = [0.02, 0.1, 0.2, 0.35, 0.5, 0.8]

var _world := Node3D.new()
var _server: AnyFireServer
var _cases: Array[Dictionary] = []


func _initialize() -> void:
	root.add_child(_world)
	var cam := Camera3D.new()
	_world.add_child(cam)
	cam.look_at_from_position(Vector3(0, 6, 24), Vector3.ZERO)
	_go.call_deferred()


func _go() -> void:
	_server = AnyFireServer.get_instance(_world)
	var args := OS.get_cmdline_user_args()
	var what := args[0] if args.size() > 0 else "torch"
	if what == "vizinhas":
		_neighbours()
		await _wait(45.0)
	else:
		_fires(what, float(args[1]) if args.size() > 1 else 1.0)
		await _wait(14.0)
	var rows := {}
	for c in _cases:
		var time := "%.1fs" % c.time if c.time > 0.0 else "não"
		rows[c.row] = rows.get(c.row, "") + "  %.2f→%s" % [c.gap, time]
	for r: String in rows:
		print("%-10s %-8s%s" % [what, r, rows[r]])
	quit()


func _wait(seconds: float) -> void:
	while _server.time < seconds:
		await process_frame


func _fires(profile: String, k: float) -> void:
	var side := 0.5 * maxf(k, 1.0)
	for mode in [AnyFire.Mode.VOLUME, AnyFire.Mode.CARD]:
		var x := -16.0
		for where in ["lado", "cima"]:
			for g in GAPS:
				var f := AnyFire.new()
				f.profile = load("res://addons/anyfire/profiles/%s.tres" % profile)
				f.mode = mode
				f.share_cards = false
				f.position = Vector3(x, 0, -4 if mode == AnyFire.Mode.VOLUME else 4)
				_world.add_child(f)
				var gap := g * k if where == "lado" else (0.1 + g * 2.5) * k
				var at := Vector3(side * 0.5 + gap, side * 0.5 - 0.02, 0) if where == "lado" else Vector3(0, side * 0.5 + gap, 0)
				var b := _crate(f.position + at, Vector3.ONE * side)
				_case("%s %s" % [where, "3D" if mode == AnyFire.Mode.VOLUME else "2D"], gap, b)
				# basta saber quando acendeu: sem ela, as chamas não chegam ao caso vizinho
				b.ignited.connect(b.get_parent().queue_free)
				x += 2.4


func _neighbours() -> void:
	var z := 0.0
	for gap in NEIGHBOURS:
		for where in ["lado", "cima", "viga"]:
			var size := Vector3(3.0, 0.4, 0.3) if where == "viga" else Vector3.ONE * 0.8
			var at := Vector3({"lado": -5.0, "cima": 0.0, "viga": 6.0}[where], 0.4, z)
			var lit := _crate(at, size)
			var way := Vector3.UP if where == "cima" else Vector3.RIGHT
			_case(where, gap, _crate(at + way * (size.dot(way) * 0.5 + gap + 0.4), Vector3.ONE * 0.8))
			if where == "viga":
				lit.ignite_all()
			else:
				lit.ignite(at + Vector3(0, -0.2, 0.5), 0.3)
		z -= 4.0


func _case(row: String, gap: float, b: AnyFireBurnable) -> void:
	var c := {"row": row, "gap": gap, "time": -1.0}
	b.ignited.connect(func() -> void: c.time = _server.time)
	_cases.append(c)


func _crate(at: Vector3, size: Vector3) -> AnyFireBurnable:
	var o := Node3D.new()
	o.position = at
	var m := MeshInstance3D.new()
	m.mesh = BoxMesh.new()
	(m.mesh as BoxMesh).size = size
	m.material_override = StandardMaterial3D.new()
	o.add_child(m)
	var b := AnyFireBurnable.new()
	o.add_child(b)
	_world.add_child(o)
	return b

extends SceneTree
## Teste da API pública do AnyFire: chama cada função na primeira linha de um _ready() e, quando faz
## sentido, antes de o nó entrar na árvore, que é como quem baixa o addon usa. Imprime OK ou FALHOU
## por item e sai com código 1 se algo falhou. Rode nos três renderizadores e confira também que o
## log não tem ERROR ("resources still in use at exit" são só os sons tocando na hora de fechar).
##
##   godot --path . --script tools/anyfire/api.gd
##   godot --path . --rendering-method mobile --script tools/anyfire/api.gd
##   godot --path . --rendering-method gl_compatibility --disable-vsync --script tools/anyfire/api.gd
##   (`-- --shot=<png>` grava a cena aos 2,5 s)


func _initialize() -> void:
	root.add_child(Teste.new())


class Teste:
	extends Node3D

	const PREFABS := "res://addons/anyfire/prefabs/"
	const PROFILES := "res://addons/anyfire/profiles/"

	var _t := 0.0
	var _step := 0
	var _failed := 0
	var _fires := {}
	var _burnables := {}
	var _exploded := false
	var _behind: AnyFireExplosion    # atrás da câmera: tem de acabar e sumir do mesmo jeito
	var _behind_over := 0
	var _hit := false
	var _burnt := false
	var _far: Node3D                 # alvo que não é o pai do nó
	var _kept: MeshInstance3D        # objeto que fica depois de o AnyFireBurnable ser liberado
	var _own := ShaderMaterial.new()
	var _was := 0.0                  # altura da caixa antes de crescer
	var _unlit: AnyFire              # nunca aceso: não pode avisar que acabou nem sumir
	var _ended := 0

	func _ready() -> void:
		_stage()
		AnyFireServer.prewarm(self, load(PROFILES + "torch.tres"), 2)
		var x := -6.0
		for what in ["play", "stop", "extinguish", "restart"]:
			for before in [true, false]:
				var n := _new("hand_torch")
				var f := _fire(n)
				n.position.x = x
				x += 1.4
				if before:
					f.call(what)
				add_child(n)
				if not before:
					f.call(what)
				_fires["%s %s" % [what, "antes de entrar" if before else "no _ready"]] = f
		var bare := AnyFire.new()
		bare.position = Vector3(6, 0, 2)
		add_child(bare)
		_fires["AnyFire.new() sem perfil"] = bare
		_scaled("espelhado (3D)", AnyFire.Mode.VOLUME, -4.0, Vector3(-1, 1, 1))
		_scaled("espelhado (2D)", AnyFire.Mode.CARD, -2.0, Vector3(-1, 1, 1))
		_scaled("nasce com escala zero (3D)", AnyFire.Mode.VOLUME, 0.0, Vector3.ZERO)
		_scaled("nasce com escala zero (2D)", AnyFire.Mode.CARD, 2.0, Vector3.ZERO)
		_scaled("cresce queimando", AnyFire.Mode.VOLUME, 4.0, Vector3.ONE)
		_unlit = AnyFire.new()
		_unlit.emitting = false
		_unlit.free_when_finished = true
		_unlit.position = Vector3(8, 0, 3)
		_unlit.finished.connect(func() -> void: _ended += 1)
		add_child(_unlit)
		_scaled("tocha 2D encostada", AnyFire.Mode.CARD, 29.6, Vector3.ONE, -3.0)
		_burnable("tocha 2D encostada", 30.13).flame_contact = 1.5
		var any: AnyFire = _fires["play no _ready"]
		for q in ["is_burning", "emission", "heat_radius", "heat_centre", "heat_end", "is_hot", "volume_aabb", "world_size", "representation"]:
			any.call(q)

		var b := _burnable("ignite", -3.0)
		_check("nearest_point no _ready mede o objeto", b.nearest_point(Vector3(-9, 0.5, -3)).x < -3.3)
		_check("nearest_surface no _ready mede o objeto", b.nearest_surface(Vector3(-9, 0.5, -3)).x < -3.3)
		b.extinguish(b.global_position)
		b.reset()
		b.ignite(b.global_position + Vector3.LEFT)
		_burnable("ignite_all", 0.0).ignite_all()
		_burnable("burning_at_start", 3.0, true, [], true)
		_burnable("sem malha", 6.0, false).ignite(Vector3(6, 0.5, -3))
		_burnable("tudo à prova de fogo", 9.0, true, ["Box"]).ignite_all()
		_burnable("ignite_all antes de entrar", 12.0, true, [], false, func(n: AnyFireBurnable) -> void: n.ignite_all())
		_burnable("nasce com escala zero", 15.0, true, [], false, func(n: AnyFireBurnable) -> void: n.get_parent().scale = Vector3.ZERO)
		_burnable("espelhado", 27.0, true, [], false, func(n: AnyFireBurnable) -> void: n.get_parent().scale = Vector3(-1, 1, 1)).ignite_all()
		_burnable("até o fim", 18.0, true, [], true, func(n: AnyFireBurnable) -> void:
			n.burn_time = 0.4
			n.ember_time = 0.3
			n.burnt_out.connect(func(how_much: float) -> void: _burnt = how_much > 0.9))
		_own.shader = Shader.new()
		_own.shader.code = "shader_type spatial; void fragment() { ALBEDO = vec3(0.0, 1.0, 0.0); }"
		_burnable("material próprio", 21.0, true, [], false, func(n: AnyFireBurnable) -> void:
			(n.get_parent().get_node("Box") as MeshInstance3D).material_override = _own)
		_far = Node3D.new()
		_far.position = Vector3(24, 0.5, -3)
		_far.add_child(MeshInstance3D.new())
		(_far.get_child(0) as MeshInstance3D).mesh = BoxMesh.new()
		add_child(_far)
		var away := AnyFireBurnable.new()
		away.target = _far
		add_child(away)
		away.ignite_all()
		_burnables["alvo em outro lugar"] = away

		var e := _new("explosion") as AnyFireExplosion
		e.exploded.connect(func() -> void: _exploded = true)
		add_child(e)
		e.global_position = Vector3(0, 0.5, 5)
		_behind = _new("explosion") as AnyFireExplosion
		_behind.size = 0.3
		_behind.ground_fire_life = 1.0
		_behind.scorch_life = 2.0
		_behind.finished.connect(func() -> void: _behind_over += 1)
		add_child(_behind)
		_behind.global_position = Vector3(0, 0.1, 40)
		var ball := _new("fireball") as AnyFireProjectile
		ball.hit.connect(func(_c: Dictionary) -> void: _hit = true)
		add_child(ball)
		ball.launch(Vector3(-6, 3, 6), Vector3(9, -3, 0))
		add_child(AnyFireWind.new())
		add_child(AnyFireCollider.new())
		AnyFireServer.wind = Vector3(0.5, 0, 0)

	func _process(delta: float) -> void:
		_t += delta
		if _t > 0.4 and _step == 0:
			_step = 1
			var late: AnyFireBurnable = _burnables["nasce com escala zero"]
			(late.get_parent() as Node3D).scale = Vector3.ONE
			late.ignite_all()
			for k in ["nasce com escala zero (3D)", "nasce com escala zero (2D)"]:
				((_fires[k] as AnyFire).get_parent() as Node3D).scale = Vector3.ONE
		elif _t > 2.5 and _step == 1:
			_step = 2
			_look()
			_disturb()
		elif _t > 4.5 and _step == 2:
			_step = 3
			_check("perfil trocado em plena chama", (_fires["play no _ready"] as AnyFire).is_burning())
			_check("cena tirada e posta de volta", (_fires["restart no _ready"] as AnyFire).is_burning())
			_check("objeto em chamas tirado e posto de volta", (_burnables["ignite_all antes de entrar"] as AnyFireBurnable).burning > 0.5)
			var again: AnyFireBurnable = _burnables["burning_at_start"]
			_check("build() de novo mede a malha que entrou", again.world_aabb().size.y > 3.5)
			_check("build() de novo volta a queimar", again.burning > 0.3)
			_check("alvo liberado: as chamas somem", (_burnables["alvo em outro lugar"] as AnyFireBurnable).fire == null)
			var hidden: AnyFire = _fires["espelhado (3D)"]
			_check("escondido: sem luz nem calor", hidden.emission() == 0.0 and not hidden.is_hot() and hidden.representation() == "asleep")
			_check("tocha 2D encostada acende o objeto", (_burnables["tocha 2D encostada"] as AnyFireBurnable).burning > 0.0)
			_check("nó liberado: o objeto fica como novo", (_kept.get_surface_override_material(0) as ShaderMaterial).get_shader_parameter("burnable") == false)
			var grown: AnyFire = _fires["cresce queimando"]
			_check("cresce queimando: continua aceso", grown.emission() > 0.0)
			if AnyFireServer.get_instance(self).fallback == false:
				_check("cresce queimando: a caixa acompanha", absf(grown.volume_aabb().size.y / _was - 2.0) < 0.15)
		elif _step == 3 and ((_burnt and not is_instance_valid(_behind)) or _t > 16.0):
			_step = 4
			_check("queima até o fim e avisa (burnt_out)", _burnt)
			_check("explosão atrás da câmera: avisa o fim uma vez e some", _behind_over == 1 and not is_instance_valid(_behind))
			print("(%.1f s)" % _t)
			print("API: %s" % ("tudo certo" if _failed == 0 else "%d falha(s)" % _failed))
			get_tree().quit(1 if _failed > 0 else 0)

	func _look() -> void:
		for k: String in _fires:
			var f: AnyFire = _fires[k]
			var on := not (k.begins_with("stop") or k.begins_with("extinguish"))
			# (com a luz medida: um NaN deixaria o fogo "aceso" sem nada na tela)
			_check(k + (" acende" if on else " apaga"), f.emitting == on and f.is_burning() == on and (f.emission() > 0.0 or not on))
		for k: String in _burnables:
			var b: AnyFireBurnable = _burnables[k]
			if k in ["até o fim", "tocha 2D encostada"]:
				pass             # cedo ou tarde demais para este instante: conferidos depois
			elif k == "material próprio":
				_check("o material próprio continua no objeto", (b.get_parent().get_node("Box") as MeshInstance3D).material_override == _own)
			elif k in ["sem malha", "tudo à prova de fogo"]:
				_check(k + ": não queima nem gera chama", b.burning == 0.0 and b.consumed == 0.0 and (b.fire == null or not b.fire.emitting))
			else:
				_check(k + (" no _ready" if k in ["ignite", "ignite_all"] else "") + " queima", b.burning > (0.0 if k == "ignite" else 0.5))
		_check("fogo nunca aceso continua lá, sem avisar o fim", is_instance_valid(_unlit) and _ended == 0)
		_check("a explosão avisa", _exploded)
		_check("a bola de fogo bate no chão", _hit)
		for a in OS.get_cmdline_user_args():
			if a.begins_with("--shot="):
				get_viewport().get_texture().get_image().save_png(a.trim_prefix("--shot="))

	## Trocas em plena chama: perfil, modo, malha nova, nó ou alvo liberado, nó que sai da árvore e volta.
	func _disturb() -> void:
		(_fires["play no _ready"] as AnyFire).profile = load(PROFILES + "campfire.tres")
		(_fires["play antes de entrar"] as AnyFire).mode = AnyFire.Mode.CARD
		(_fires["restart antes de entrar"] as AnyFire).owner.queue_free()
		(_burnables["ignite_all"] as AnyFireBurnable).get_parent().queue_free()
		var moved := (_fires["restart no _ready"] as AnyFire).owner
		remove_child(moved)
		add_child(moved)
		var crate := (_burnables["ignite_all antes de entrar"] as AnyFireBurnable).get_parent()
		remove_child(crate)
		add_child(crate)
		var again: AnyFireBurnable = _burnables["burning_at_start"]
		var top := MeshInstance3D.new()
		top.mesh = BoxMesh.new()
		top.position.y = 3.0
		again.get_parent().add_child(top)
		again.build()
		_far.free()
		var spent: AnyFireBurnable = _burnables["espelhado"]
		_kept = spent.get_parent().get_node("Box")
		spent.free()
		(_fires["espelhado (3D)"] as AnyFire).visible = false
		var grown: AnyFire = _fires["cresce queimando"]
		_was = grown.volume_aabb().size.y
		(grown.get_parent() as Node3D).scale = Vector3.ONE * 2.0

	func _check(what: String, ok: bool) -> void:
		print("%s  %s" % ["OK    " if ok else "FALHOU", what])
		if not ok:
			_failed += 1

	func _stage() -> void:
		var cam := Camera3D.new()
		cam.position = Vector3(0, 3, 12)
		add_child(cam)
		cam.look_at(Vector3(0, 1, 0))
		var ground := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = WorldBoundaryShape3D.new()
		ground.add_child(shape)
		add_child(ground)

	func _new(prefab: String) -> Node3D:
		return (load(PREFABS + prefab + ".tscn") as PackedScene).instantiate()

	func _fire(n: Node) -> AnyFire:
		return n.find_children("*", "AnyFire", true, false)[0]

	## Um fogo dentro de um nó com outra escala.
	func _scaled(label: String, mode: int, x: float, how: Vector3, z := 3.0) -> void:
		var o := Node3D.new()
		o.position = Vector3(x, 0, z)
		o.scale = how
		var f := AnyFire.new()
		f.profile = load(PROFILES + "torch.tres")
		f.mode = mode as AnyFire.Mode
		o.add_child(f)
		add_child(o)
		_fires[label] = f

	func _burnable(label: String, x: float, with_mesh := true, fireproof: Array[String] = [], lit := false, before := Callable()) -> AnyFireBurnable:
		var o := Node3D.new()
		o.name = label.validate_node_name()
		o.position = Vector3(x, 0.5, -3)
		if with_mesh:
			var m := MeshInstance3D.new()
			m.name = "Box"
			m.mesh = BoxMesh.new()
			m.material_override = StandardMaterial3D.new()
			o.add_child(m)
		var b := AnyFireBurnable.new()
		b.fireproof = PackedStringArray(fireproof)
		b.burning_at_start = lit
		o.add_child(b)
		if before.is_valid():
			before.call(b)
		add_child(o)
		_burnables[label] = b
		return b

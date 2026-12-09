extends Node3D
## Cena de demonstração da sombra por ray tracing (--rt-demo).
##
## Na cena normal quase nada fica entre o fogo e o resto: o dragão está atrás da
## própria boca e a pedra é o alvo. Por isso ligar e desligar a sombra (--rt=0)
## muda pouco na imagem. Aqui entram duas colunas de pedra ao lado do jato: elas
## entram na TLAS como qualquer malha sólida, e o chão atrás delas só fica escuro
## se a sombra por ray tracing estiver ligada. A luz pontual do jato não tem sombra,
## e a do impacto já fazia sombra antes; a diferença entre as duas imagens é só a
## luz do fogo difundida pela simulação (fire_gi), que sem a TLAS atravessa a pedra.
## Nada disso muda a simulação: as colunas não são obstáculo para o gás.

const STONE_SHADER := preload("res://shaders/spatial/demo_stone.gdshader")
const STONE_TEX := preload("res://assets/textures/rock.png")

## centro da base e tamanho de cada coluna (m). Ficam a ~1,5 m da borda do jato
## (raio de 0,4 m na boca a 1,05 m na pedra), na metade do caminho entre os dois.
const PILLARS: Array[Dictionary] = [
	{"base": Vector3(-1.0, 0.0, 1.9), "size": Vector3(0.7, 2.8, 0.7)},
	{"base": Vector3(-1.0, 0.0, -1.9), "size": Vector3(0.7, 2.8, 0.7)},
]


func setup(rt: RtScene) -> void:
	var material := ShaderMaterial.new()
	material.shader = STONE_SHADER
	material.set_shader_parameter("stone_tex", STONE_TEX)
	for p in PILLARS:
		var size: Vector3 = p["size"]
		var box := BoxMesh.new()
		box.size = size
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = material
		mi.position = (p["base"] as Vector3) + Vector3(0.0, size.y * 0.5, 0.0)
		add_child(mi)
		if rt != null and rt.supported:
			var arrays := box.get_mesh_arrays()
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			rt.add_mesh(verts, indices, mi)

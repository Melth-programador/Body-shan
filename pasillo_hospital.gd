# =============================================================================
# pasillo_hospital.gd - Laberinto grande de hospital / Backrooms con texturas
# =============================================================================
# Genera un mapa interior completamente cerrado de 72 m × 72 m (cuadrícula
# 9 × 9 celdas de 8 m × 8 m, altura libre 4.5 m) con espacios amplios, lobby,
# gran salón central con pilares, pabellón de hospital, pasillos laberínticos
# y cuarto secreto, reutilizando las texturas existentes del proyecto.
# =============================================================================

extends Node3D

const CELDA: float = 8.0
const ALTO: float = 4.5
const GRID: int = 9
const MITAD_MUNDO: float = (GRID * CELDA) * 0.5  # 36.0 m
const GROSOR_EXT: float = 0.5
const ZOCALO_ALTO: float = 1.1

# r=0 norte (z=-32) .. r=8 sur (z=+32), c=0 oeste (x=-32) .. c=8 este (x=+32)
# #: muro sólido | .: pasillo abierto | S: lobby entrada | P: gran salón central
# W: sala de hospital | D: sub-pasillo con tabique parcial | K: secreto | X: meta
const MAPA: Array[String] = [
	"#...X..##",
	"..#.#.WW.",
	".##...WW.",
	"...PPP#..",
	"K#DPPP..#",
	"...PPP#D.",
	".###.##..",
	".W.SSS.W.",
	"#..SSS.##",
]

const RUTAS_TEX := {
	"pared": "res://ropa a Rugada.jpg",
	"suelo": "res://piso ladrillado.jpg",
	"zocalo": "res://escalera(textura)1.jpg",
	"puerta": "res://arbol2_2.jpg",
	"metal": "res://textura de sapato.jpg",
}

var _luces_parpadeo: Array[Dictionary] = []
var _tiempo: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 4077

	var mat_pared := _mat_tex(RUTAS_TEX["pared"], Color(0.86, 0.80, 0.50), Vector3(0.35, 0.35, 0.35), 0.88)
	var mat_techo := _mat_tex(RUTAS_TEX["pared"], Color(0.80, 0.78, 0.66), Vector3(0.45, 0.45, 0.45), 0.92)
	var mat_suelo := _mat_tex(RUTAS_TEX["suelo"], Color(0.62, 0.64, 0.54), Vector3(0.45, 0.45, 0.45), 0.78)
	var mat_zocalo := _mat_tex(RUTAS_TEX["zocalo"], Color(0.44, 0.60, 0.50), Vector3(0.50, 0.50, 0.50), 0.72)
	var mat_puerta := _mat_tex(RUTAS_TEX["puerta"], Color(0.58, 0.46, 0.34), Vector3(0.60, 0.60, 0.60), 0.75)
	var mat_metal := _mat_tex(RUTAS_TEX["metal"], Color(0.42, 0.44, 0.46), Vector3(0.80, 0.80, 0.80), 0.60)
	var mat_colchon := _mat_tex(RUTAS_TEX["pared"], Color(0.76, 0.80, 0.76), Vector3(0.70, 0.70, 0.70), 0.80)

	var tam_total := GRID * CELDA  # 72.0 m

	# Suelo y techo únicos cerrando todo el mapa (sin exteriores).
	_caja(Vector3(0.0, -0.15, 0.0), Vector3(tam_total + 1.0, 0.3, tam_total + 1.0), mat_suelo)
	_caja(Vector3(0.0, ALTO + 0.15, 0.0), Vector3(tam_total + 1.0, 0.3, tam_total + 1.0), mat_techo)

	# Perímetro exterior completamente cerrado + zócalo interior.
	for lado in [-1.0, 1.0]:
		_caja(
			Vector3(lado * (MITAD_MUNDO + GROSOR_EXT * 0.5), ALTO * 0.5, 0.0),
			Vector3(GROSOR_EXT, ALTO, tam_total + GROSOR_EXT * 2.0),
			mat_pared)
		_caja(
			Vector3(lado * (MITAD_MUNDO - 0.02), ZOCALO_ALTO * 0.5, 0.0),
			Vector3(0.04, ZOCALO_ALTO, tam_total),
			mat_zocalo)

		_caja(
			Vector3(0.0, ALTO * 0.5, lado * (MITAD_MUNDO + GROSOR_EXT * 0.5)),
			Vector3(tam_total + GROSOR_EXT * 2.0, ALTO, GROSOR_EXT),
			mat_pared)
		_caja(
			Vector3(0.0, ZOCALO_ALTO * 0.5, lado * (MITAD_MUNDO - 0.02)),
			Vector3(tam_total, ZOCALO_ALTO, 0.04),
			mat_zocalo)

	# Construcción de muros, sub-pasillos y puertas decorativas desde MAPA.
	for r in range(GRID):
		for c in range(GRID):
			var ch := MAPA[r][c]
			var pos := _celda_a_mundo(c, r)

			if ch == "#":
				_caja(pos + Vector3(0.0, ALTO * 0.5, 0.0), Vector3(CELDA, ALTO, CELDA), mat_pared)
				_caja(pos + Vector3(0.0, ZOCALO_ALTO * 0.5, 0.0), Vector3(CELDA + 0.04, ZOCALO_ALTO, CELDA + 0.04), mat_zocalo)
				_colocar_puertas_adyacentes(c, r, pos, mat_puerta)
			elif ch == "D":
				# Tabique parcial desplazado a un borde dejando paso >= 4 m y centro libre.
				var dir_x := -2.1 if c < 4 else 2.1
				var dir_z := -3.4 if c < 4 else 3.4
				_caja(pos + Vector3(dir_x, ALTO * 0.5, dir_z), Vector3(3.5, ALTO, 0.4), mat_pared)
				_caja(pos + Vector3(dir_x, ZOCALO_ALTO * 0.5, dir_z), Vector3(3.54, ZOCALO_ALTO, 0.44), mat_zocalo)

	# 4 pilares anchos en el gran salón central (x=±6, z=±6), lejos del centro de las celdas.
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var pp := Vector3(sx * 6.0, 0.0, sz * 6.0)
			_caja(pp + Vector3(0.0, ALTO * 0.5, 0.0), Vector3(1.4, ALTO, 1.4), mat_zocalo)

	# Mostrador de recepción en esquina suroeste del lobby (sin tapar el spawn en (0, 25)).
	_caja(Vector3(-9.5, 0.55, 33.8), Vector3(4.2, 1.1, 1.1), mat_zocalo)
	_caja(Vector3(-9.5, 1.13, 33.8), Vector3(4.4, 0.08, 1.3), mat_metal)

	# Camillas en las salas W (pegadas a bordes para mantener paso amplio y spawns libres).
	_camilla(Vector3(-26.8, 0.0, 21.6), 0.10, mat_colchon, mat_metal)   # W (1,7)
	_camilla(Vector3(26.8, 0.0, 21.6), -0.14, mat_colchon, mat_metal)   # W (7,7)
	_camilla(Vector3(13.2, 0.0, -26.5), 0.08, mat_colchon, mat_metal)   # W (6,1)
	_camilla(Vector3(26.8, 0.0, -13.6), -0.18, mat_colchon, mat_metal)  # W (7,2)

	# Sillas de ruedas simples en lobby y pasillos.
	_silla(Vector3(9.6, 0.0, 32.5), mat_metal)
	_silla(Vector3(-20.8, 0.0, 1.8), mat_metal)
	_silla(Vector3(33.2, 0.0, 23.0), mat_metal)

	# Fluorescentes distribuidos en lobby, salón central, alas, zona norte y meta.
	# Formato: [col, fila, apagada, parpadea, sombras, es_meta]
	var luces := [
		[4, 8, false, false, true,  false],  # Lobby sur
		[4, 7, false, false, false, false],  # Lobby spawn
		[1, 7, false, true,  false, false],  # Sala hospital SO
		[7, 7, false, false, false, false],  # Sala hospital SE
		[4, 6, false, true,  false, false],  # Entrada al salón
		[3, 5, false, false, true,  false],  # Salón SO
		[5, 4, false, false, false, false],  # Salón E
		[4, 3, false, false, true,  false],  # Salón N
		[0, 5, false, false, false, false],  # Ala oeste sur
		[0, 4, false, true,  false, false],  # Cuarto secreto K
		[1, 3, true,  false, false, false],  # Ala oeste apagada
		[0, 1, false, false, false, false],  # Ala oeste norte
		[8, 3, true,  false, false, false],  # Ala este apagada
		[6, 1, false, false, true,  false],  # Pabellón NO
		[7, 2, false, true,  false, false],  # Pabellón SE
		[3, 1, false, false, false, false],  # Acceso norte
		[4, 0, false, false, false, true],   # Meta X (tinte verde)
	]

	for cfg in luces:
		var c: int = cfg[0]
		var r: int = cfg[1]
		var apagada: bool = cfg[2]
		var parpadea: bool = cfg[3]
		var sombras: bool = cfg[4]
		var es_meta: bool = cfg[5]
		var p := _celda_a_mundo(c, r)
		_crear_fluorescente(p, apagada, parpadea, sombras, es_meta)


func _celda_a_mundo(c: int, r: int) -> Vector3:
	return Vector3((c - 4) * CELDA, 0.0, (r - 4) * CELDA)


func _colocar_puertas_adyacentes(c: int, r: int, pos: Vector3, mat_puerta: Material) -> void:
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0),
		Vector2i(-1, 0),
		Vector2i(0, 1),
		Vector2i(0, -1),
	]
	for d: Vector2i in dirs:
		var nc: int = c + d.x
		var nr: int = r + d.y
		if nc < 0 or nc >= GRID or nr < 0 or nr >= GRID:
			continue
		var vecino: String = MAPA[nr][nc]
		var es_interesante: bool = (vecino == "W") or (vecino == "." and ((c + r + nc + nr) % 3 == 0))
		if not es_interesante:
			continue

		var tam := Vector3(1.4, 2.5, 0.12) if d.x == 0 else Vector3(0.12, 2.5, 1.4)
		var off := Vector3(d.x * (CELDA * 0.5 + 0.06), 1.25, d.y * (CELDA * 0.5 + 0.06))
		_caja(pos + off, tam, mat_puerta)


func _crear_fluorescente(pos: Vector3, apagada: bool, parpadea: bool, sombras: bool, es_meta: bool) -> void:
	var color_luz := Color(0.55, 1.0, 0.65) if es_meta else Color(0.95, 0.96, 0.78)
	var mat_tubo := StandardMaterial3D.new()
	mat_tubo.albedo_color = Color(0.28, 0.30, 0.26) if apagada else color_luz
	if not apagada:
		mat_tubo.emission_enabled = true
		mat_tubo.emission = color_luz
		mat_tubo.emission_energy_multiplier = 2.6 if es_meta else 2.0

	var panel := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.8, 0.06, 0.45)
	panel.mesh = box
	panel.material_override = mat_tubo
	panel.position = pos + Vector3(0.0, ALTO - 0.03, 0.0)
	add_child(panel)

	if apagada:
		return

	var luz := OmniLight3D.new()
	luz.position = pos + Vector3(0.0, ALTO - 0.4, 0.0)
	luz.omni_range = 15.0
	luz.light_energy = 1.9 if es_meta else 1.45
	luz.light_color = color_luz
	luz.shadow_enabled = sombras
	add_child(luz)

	if parpadea:
		_luces_parpadeo.append({
			"luz": luz,
			"mat": mat_tubo,
			"fase": _rng.randf_range(0.0, 10.0),
		})


func _process(delta: float) -> void:
	_tiempo += delta
	for item in _luces_parpadeo:
		var luz := item["luz"] as OmniLight3D
		var mat := item["mat"] as StandardMaterial3D
		var fase := float(item["fase"])
		var onda := sin(_tiempo * 17.0 + fase) * sin(_tiempo * 5.3 + fase * 1.7)
		var encendida := onda > -0.35
		if luz != null:
			luz.light_energy = 1.45 if encendida else 0.15
		if mat != null:
			mat.emission_enabled = encendida
			mat.emission_energy_multiplier = 2.0 if encendida else 0.0


func _mat_tex(ruta: String, color: Color, escala_uv: Vector3, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var tex := load(ruta) as Texture2D
	if tex != null:
		m.albedo_texture = tex
	m.albedo_color = color
	m.roughness = roughness
	m.uv1_triplanar = true
	m.uv1_scale = escala_uv
	return m


func _caja(pos: Vector3, tamano: Vector3, mat: Material, rot_y: float = 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.position = pos
	body.rotation.y = rot_y

	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = tamano
	mesh_inst.mesh = box
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = tamano
	col.shape = shape
	body.add_child(col)

	add_child(body)
	return body


func _camilla(base: Vector3, rot_y: float, mat_colchon: Material, mat_metal: Material) -> void:
	_caja(base + Vector3(0.0, 0.72, 0.0), Vector3(0.85, 0.2, 2.1), mat_colchon, rot_y)
	_caja(base + Vector3(0.0, 0.35, 0.0), Vector3(0.7, 0.56, 1.8), mat_metal, rot_y)


func _silla(base: Vector3, mat_metal: Material) -> void:
	_caja(base + Vector3(0.0, 0.48, 0.0), Vector3(0.65, 0.12, 0.65), mat_metal)
	_caja(base + Vector3(0.0, 0.85, -0.26), Vector3(0.65, 0.65, 0.12), mat_metal)
	_caja(base + Vector3(0.0, 0.24, 0.0), Vector3(0.7, 0.48, 0.66), mat_metal)

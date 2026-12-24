# =============================================================================
# graficos.gd - Perfiles gráficos, visualización de daño y gestión de texturas
# =============================================================================
# Guarda y lee la sección "graficos" en "user://ajustes.cfg" sin sobrescribir
# las demás secciones. Permite alternar entre PC, Móvil y Personalizada.
# =============================================================================

class_name Graficos
extends RefCounted

enum Perfil { PC, MOVIL, PERSONALIZADA }

const SECCION: String = "graficos"
const CLAVE_PERFIL: String = "perfil"
const CLAVE_MOSTRAR_DANO: String = "mostrar_dano"
const CLAVE_TEXTURAS_OFF: String = "texturas_off"

static var _cargado: bool = false
static var _perfil: int = Perfil.PC
static var _mostrar_dano: bool = true
static var _texturas_off: PackedStringArray = PackedStringArray()

## Mapa persistente material -> Texture2D original para poder restaurarla.
static var _originales: Dictionary = {}
## Color albedo original de cada material para poder restaurarlo.
static var _colores_originales: Dictionary = {}
## Caché de color medio por textura para evitar superficies blancas al desactivarlas.
static var _color_medio_cache: Dictionary = {}


static func cargar() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(AjustesJuego.RUTA_ARCHIVO) == OK:
		_perfil = clampi(int(cfg.get_value(SECCION, CLAVE_PERFIL, Perfil.PC)), 0, 2)
		_mostrar_dano = bool(cfg.get_value(SECCION, CLAVE_MOSTRAR_DANO, true))
		var off_val: Variant = cfg.get_value(SECCION, CLAVE_TEXTURAS_OFF, PackedStringArray())
		if off_val is PackedStringArray:
			_texturas_off = off_val
		elif off_val is Array:
			_texturas_off = PackedStringArray(off_val)
		else:
			_texturas_off = PackedStringArray()
	else:
		_perfil = Perfil.PC
		_mostrar_dano = true
		_texturas_off = PackedStringArray()
	_cargado = true


static func _guardar() -> void:
	var cfg := ConfigFile.new()
	# Cargamos antes para no borrar audio/controles de AjustesJuego.
	cfg.load(AjustesJuego.RUTA_ARCHIVO)
	cfg.set_value(SECCION, CLAVE_PERFIL, _perfil)
	cfg.set_value(SECCION, CLAVE_MOSTRAR_DANO, _mostrar_dano)
	cfg.set_value(SECCION, CLAVE_TEXTURAS_OFF, _texturas_off)
	var err := cfg.save(AjustesJuego.RUTA_ARCHIVO)
	if err != OK:
		push_warning("No se pudieron guardar los gráficos en %s (error %d)" % [AjustesJuego.RUTA_ARCHIVO, err])


static func obtener_perfil() -> int:
	if not _cargado:
		cargar()
	return _perfil


static func fijar_perfil(p: int) -> void:
	if not _cargado:
		cargar()
	_perfil = clampi(p, 0, 2)
	_guardar()


static func obtener_mostrar_dano() -> bool:
	if not _cargado:
		cargar()
	if _perfil != Perfil.PERSONALIZADA:
		return true
	return _mostrar_dano


static func obtener_mostrar_dano_guardado() -> bool:
	if not _cargado:
		cargar()
	return _mostrar_dano


static func fijar_mostrar_dano(activo: bool) -> void:
	if not _cargado:
		cargar()
	_mostrar_dano = activo
	_guardar()


static func textura_activa(ruta: String) -> bool:
	if not _cargado:
		cargar()
	if _perfil == Perfil.PC or _perfil == Perfil.MOVIL:
		return true
	return not _texturas_off.has(ruta)


static func textura_activa_personalizada(ruta: String) -> bool:
	if not _cargado:
		cargar()
	return not _texturas_off.has(ruta)


static func fijar_textura(ruta: String, activa: bool) -> void:
	if not _cargado:
		cargar()
	var idx := _texturas_off.find(ruta)
	if activa and idx >= 0:
		_texturas_off.remove_at(idx)
	elif not activa and idx < 0:
		_texturas_off.append(ruta)
	_guardar()


## Recorre recursivamente el árbol de escena y devuelve ruta -> Array[BaseMaterial3D].
static func escanear(raiz: Node) -> Dictionary:
	var mapa: Dictionary = {}
	if raiz == null:
		return mapa
	_escanear_nodo(raiz, mapa)
	return mapa


static func _escanear_nodo(nodo: Node, mapa: Dictionary) -> void:
	if nodo is MeshInstance3D:
		var mi := nodo as MeshInstance3D
		_registrar_material(mi.material_override, mapa)
		_registrar_material(mi.material_overlay, mapa)
		if mi.mesh != null:
			var count := mi.mesh.get_surface_count()
			for i in count:
				_registrar_material(mi.get_surface_override_material(i), mapa)
				_registrar_material(mi.mesh.surface_get_material(i), mapa)
	elif nodo is CSGShape3D:
		var csg := nodo as CSGShape3D
		_registrar_material(csg.material, mapa)
		_registrar_material(csg.material_overlay, mapa)
	elif nodo is GeometryInstance3D:
		var gi := nodo as GeometryInstance3D
		_registrar_material(gi.material_overlay, mapa)

	for hijo in nodo.get_children():
		_escanear_nodo(hijo, mapa)


static func _registrar_material(mat: Material, mapa: Dictionary) -> void:
	if not (mat is BaseMaterial3D):
		return
	var bmat := mat as BaseMaterial3D
	var tex: Texture2D = null
	if _originales.has(bmat):
		tex = _originales[bmat]
	elif bmat.albedo_texture != null:
		tex = bmat.albedo_texture
		_originales[bmat] = tex
		_colores_originales[bmat] = bmat.albedo_color
	else:
		return

	if tex == null:
		return

	var ruta := tex.resource_path
	if ruta.is_empty():
		ruta = "(interna) " + str(tex.get_instance_id())

	if not mapa.has(ruta):
		mapa[ruta] = []
	var lista: Array = mapa[ruta]
	if not lista.has(bmat):
		lista.append(bmat)


## Aplica el perfil actual (texturas y calidad básica) a la escena indicada.
static func aplicar(raiz: Node) -> void:
	if not _cargado:
		cargar()
	if raiz == null:
		return

	var mapa := escanear(raiz)
	for ruta_var in mapa.keys():
		var ruta := str(ruta_var)
		var activa := textura_activa(ruta)
		var lista: Array = mapa[ruta]
		for m in lista:
			var bmat := m as BaseMaterial3D
			if bmat == null or not is_instance_valid(bmat):
				continue
			var tex_orig: Texture2D = _originales[bmat]
			var col_orig: Color = _colores_originales.get(bmat, bmat.albedo_color)
			if activa:
				bmat.albedo_texture = tex_orig
				bmat.albedo_color = col_orig
			else:
				bmat.albedo_texture = null
				if col_orig.r > 0.97 and col_orig.g > 0.97 and col_orig.b > 0.97:
					var medio := _color_medio(tex_orig)
					bmat.albedo_color = Color(medio.r * col_orig.r, medio.g * col_orig.g, medio.b * col_orig.b, col_orig.a)
				else:
					bmat.albedo_color = col_orig

	# Calidad general según perfil.
	var vp := raiz.get_viewport()
	var es_movil := _perfil == Perfil.MOVIL
	if vp != null:
		vp.scaling_3d_scale = 0.75 if es_movil else 1.0

	_aplicar_luces_y_entorno(raiz, not es_movil)


static func _color_medio(tex: Texture2D) -> Color:
	if tex == null:
		return Color(0.6, 0.6, 0.6, 1.0)
	if _color_medio_cache.has(tex):
		return _color_medio_cache[tex]
	var img := tex.get_image()
	var color := Color(0.6, 0.6, 0.6, 1.0)
	if img != null:
		if img.is_compressed():
			img.decompress()
		img.resize(1, 1, Image.INTERPOLATE_BILINEAR)
		var px := img.get_pixel(0, 0)
		color = Color(px.r, px.g, px.b, 1.0)
	_color_medio_cache[tex] = color
	return color


static func _aplicar_luces_y_entorno(nodo: Node, alta_calidad: bool) -> void:
	if nodo is DirectionalLight3D:
		(nodo as DirectionalLight3D).shadow_enabled = alta_calidad
	elif nodo is WorldEnvironment:
		var env := (nodo as WorldEnvironment).environment
		if env != null:
			env.ssao_enabled = alta_calidad
	for hijo in nodo.get_children():
		_aplicar_luces_y_entorno(hijo, alta_calidad)

# =============================================================================
# dano_flotante.gd - Números flotantes 3D para mostrar el daño infligido
# =============================================================================

class_name DanoFlotante
extends RefCounted


static func mostrar(padre: Node, posicion: Vector3, cantidad: int, critico: bool) -> void:
	if padre == null or not padre.is_inside_tree():
		return

	var raiz := padre.get_tree().current_scene
	if raiz == null:
		return

	var etiqueta := Label3D.new()
	etiqueta.text = ("%d!" % cantidad) if critico else str(cantidad)
	etiqueta.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	etiqueta.no_depth_test = true
	etiqueta.font_size = 96 if critico else 64
	etiqueta.outline_size = 12
	etiqueta.modulate = Color(1.0, 0.35, 0.1, 1.0) if critico else Color(1.0, 1.0, 1.0, 1.0)
	etiqueta.outline_modulate = Color(0.15, 0.02, 0.02, 1.0)

	raiz.add_child(etiqueta)
	etiqueta.global_position = posicion

	var tween := etiqueta.create_tween()
	tween.set_parallel(true)
	tween.tween_property(etiqueta, "global_position:y", posicion.y + 1.0, 0.8)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(etiqueta, "modulate:a", 0.0, 0.8)\
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.set_parallel(false)
	tween.tween_callback(etiqueta.queue_free)

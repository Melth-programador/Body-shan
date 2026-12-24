# =============================================================================
# ragdoll_falso.gd - Desplome procedural tipo ragdoll para modelos sin Skeleton3D
# =============================================================================
# Guarda las transformaciones locales de la raíz visual y sus extremidades,
# detiene el AnimationPlayer y anima un desplome al suelo. Si "levantarse" es
# true, tras "duracion" segundos restaura las poses y reanuda la animación.
# =============================================================================

class_name RagdollFalso
extends RefCounted


static func activar(
	cuerpo: Node3D,
	raiz_visual: Node3D,
	anim: AnimationPlayer,
	duracion: float,
	levantarse: bool,
	caida_y: float = 0.9
) -> void:
	if cuerpo == null or raiz_visual == null or not cuerpo.is_inside_tree():
		return

	# Guardamos la animación activa antes de detenerla.
	var anim_previa: StringName = &""
	if anim != null:
		anim_previa = anim.current_animation
		anim.stop()

	# Guardamos las transformaciones locales originales para poder restaurarlas.
	var originales: Dictionary = {}
	_guardar_transforms(raiz_visual, originales)

	var rng := RandomNumberGenerator.new()
	rng.randomize()

	var tween := cuerpo.create_tween()
	tween.set_parallel(true)

	# Caída principal de la raíz visual (no se rota el CharacterBody3D).
	var rot_caida := raiz_visual.rotation
	rot_caida.x += deg_to_rad(-85.0)
	var pos_caida := raiz_visual.position
	pos_caida.y -= caida_y

	tween.tween_property(raiz_visual, "rotation", rot_caida, 0.35)\
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	tween.tween_property(raiz_visual, "position", pos_caida, 0.35)\
		.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

	# Rotación aleatoria en las extremidades hijas directas.
	for hijo in raiz_visual.get_children():
		if hijo is Node3D:
			var nodo := hijo as Node3D
			var rot_hijo := nodo.rotation
			rot_hijo.x += rng.randf_range(-0.6, 0.6)
			rot_hijo.z += rng.randf_range(-0.6, 0.6)
			tween.tween_property(nodo, "rotation", rot_hijo, 0.35)\
				.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)

	if levantarse:
		tween.set_parallel(false)
		tween.tween_interval(maxf(duracion - 0.35, 0.1))

		# Usamos un callback para restaurar con un tween paralelo limpio.
		tween.tween_callback(func() -> void:
			if not is_instance_valid(cuerpo) or not cuerpo.is_inside_tree():
				return
			var restaurar := cuerpo.create_tween()
			restaurar.set_parallel(true)
			for clave in originales.keys():
				var nodo_obj := clave as Node3D
				if is_instance_valid(nodo_obj):
					var tf: Transform3D = originales[clave]
					restaurar.tween_property(nodo_obj, "transform", tf, 0.3)\
						.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			if anim != null and is_instance_valid(anim) and anim_previa != &"":
				restaurar.set_parallel(false)
				restaurar.tween_callback(func() -> void:
					if is_instance_valid(anim) and anim.has_animation(anim_previa):
						anim.play(anim_previa)
				)
		)


static func _guardar_transforms(nodo: Node3D, tabla: Dictionary) -> void:
	tabla[nodo] = nodo.transform
	for hijo in nodo.get_children():
		if hijo is Node3D:
			_guardar_transforms(hijo as Node3D, tabla)

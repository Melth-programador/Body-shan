# =============================================================================
# enemigo.gd - Enemigo articulado con animaciones, críticos y ragdoll
# =============================================================================

extends CharacterBody3D


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Velocidad a la que persigue al jugador (m/s).
@export var speed: float = 2.4

## Distancia (m) a la que empieza a perseguir al jugador.
@export var detection_radius: float = 14.0

## Vida máxima del enemigo. Si se deja en 0, usa 150.
@export var max_health: int = 150

## Aceleración horizontal (m/s²).
@export var acceleration: float = 18.0

## Daño normal y crítico del enemigo.
@export var damage_min: int = 25
@export var damage_max: int = 39
@export var critical_damage: int = 40
@export var critical_chance: float = 0.15

## Parámetros del ataque cuerpo a cuerpo.
@export var attack_range: float = 1.7
@export var attack_cooldown: float = 1.3
@export var attack_hit_delay: float = 0.35

## Desfase angular (rad) para orientar el modelo hacia el jugador.
@export var model_yaw_offset: float = 0.0


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS
# -----------------------------------------------------------------------------

var _gravity: float = 9.8
var _player: Node3D = null
var _pecho: Node3D = null
var _escala_pecho: Vector3 = Vector3.ONE
var _anim: AnimationPlayer = null

var _health: int = 0
var _max_health: int = 150
var _muerto: bool = false

var _barra: Node3D = null
var _barra_relleno: MeshInstance3D = null
var _barra_material: StandardMaterial3D = null
var _collision: CollisionShape3D = null

var _aturdido_timer: float = 0.0
var _atacando: bool = false
var _golpe_pendiente: bool = false
var _ataque_hit_timer: float = 0.0
var _ataque_cd_timer: float = 0.0
var _ataque_timer: float = 0.0

const BARRA_ANCHO := 0.9


# -----------------------------------------------------------------------------
# CICLO DE VIDA
# -----------------------------------------------------------------------------

func _ready() -> void:
	add_to_group("enemigo")
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_player = get_tree().get_first_node_in_group("player") as Node3D

	_pecho = get_node_or_null("pecho") as Node3D
	if _pecho:
		_escala_pecho = _pecho.scale

	_anim = get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _anim:
		if _anim.has_animation("ataque1_3"):
			_anim.get_animation("ataque1_3").loop_mode = Animation.LOOP_NONE
		_anim.animation_finished.connect(_on_animation_finished)

	_collision = get_node_or_null("Colision") as CollisionShape3D

	_max_health = max_health if max_health > 0 else 150
	_health = _max_health

	_barra = get_node_or_null("BarraVida") as Node3D
	_barra_relleno = get_node_or_null("BarraVida/Relleno") as MeshInstance3D
	if _barra_relleno:
		_barra_material = StandardMaterial3D.new()
		_barra_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_barra_relleno.material_override = _barra_material

	_actualizar_barra()


func _physics_process(delta: float) -> void:
	if _muerto:
		return

	if not is_on_floor():
		velocity.y -= _gravity * delta

	_ataque_cd_timer = maxf(_ataque_cd_timer - delta, 0.0)

	# Si está aturdido por ragdoll crítico, solo cae y frena.
	if _aturdido_timer > 0.0:
		_aturdido_timer = maxf(_aturdido_timer - delta, 0.0)
		velocity.x = move_toward(velocity.x, 0.0, acceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, acceleration * delta)
		move_and_slide()
		_orientar_barra()
		return

	# Temporizador del impacto dentro de la animación de ataque.
	if _golpe_pendiente:
		_ataque_hit_timer -= delta
		if _ataque_hit_timer <= 0.0:
			_golpe_pendiente = false
			_aplicar_golpe_ataque()

	# Seguro por duración para salir del estado de ataque aunque no llegue animation_finished.
	if _atacando:
		_ataque_timer -= delta
		if _ataque_timer <= 0.0:
			_terminar_ataque()

	var target_velocity := Vector3.ZERO
	var dist := INF
	var hacia := Vector3.ZERO

	if _player:
		hacia = _player.global_position - global_position
		hacia.y = 0.0
		dist = hacia.length()

		if dist > 0.01 and dist <= detection_radius:
			var yaw_objetivo := atan2(hacia.x, hacia.z) + model_yaw_offset
			rotation.y = lerp_angle(rotation.y, yaw_objetivo, minf(8.0 * delta, 1.0))

		if _atacando:
			target_velocity = Vector3.ZERO
			if not _golpe_pendiente and dist > attack_range + 1.0:
				_terminar_ataque()
		elif dist <= attack_range:
			target_velocity = Vector3.ZERO
			if _ataque_cd_timer <= 0.0:
				_iniciar_ataque()
		elif dist <= detection_radius and dist > 0.01:
			target_velocity = hacia.normalized() * speed

	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()

	# Actualiza animaciones cuando no está atacando.
	if _anim and not _atacando:
		var vel_horiz := Vector2(velocity.x, velocity.z).length()
		if vel_horiz > 0.15:
			if _anim.current_animation != "caminar" and _anim.has_animation("caminar"):
				_anim.play("caminar")
		elif _anim.is_playing() and _anim.current_animation == "caminar":
			_anim.pause()

	_orientar_barra()


# -----------------------------------------------------------------------------
# COMBATE Y ANIMACIONES
# -----------------------------------------------------------------------------

func _iniciar_ataque() -> void:
	_atacando = true
	_golpe_pendiente = true
	_ataque_hit_timer = attack_hit_delay
	_ataque_cd_timer = attack_cooldown
	if _anim and _anim.has_animation("ataque1_3"):
		_ataque_timer = _anim.get_animation("ataque1_3").length + 0.05
		_anim.play("ataque1_3")
	else:
		_ataque_timer = 1.05


func _aplicar_golpe_ataque() -> void:
	if _player == null or _muerto:
		return
	var hacia := _player.global_position - global_position
	hacia.y = 0.0
	if hacia.length() <= attack_range + 0.6:
		var es_critico := randf() < critical_chance
		var dmg := critical_damage if es_critico else randi_range(damage_min, damage_max)
		if _player.has_method("take_damage"):
			_player.call("take_damage", dmg, global_position, es_critico)


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == &"ataque1_3":
		_terminar_ataque()


func _terminar_ataque() -> void:
	_atacando = false
	_golpe_pendiente = false
	_ataque_timer = 0.0
	if not _muerto and _aturdido_timer <= 0.0 and _anim and _anim.has_animation("caminar"):
		_anim.play("caminar")


# -----------------------------------------------------------------------------
# VIDA, DAÑO Y RAGDOLL
# -----------------------------------------------------------------------------

func take_damage(amount: int, critical: bool = false, hit_position: Vector3 = Vector3.INF) -> void:
	if amount <= 0 or _health <= 0 or _muerto:
		return

	_health = maxi(_health - amount, 0)
	_actualizar_barra()

	if Graficos.obtener_mostrar_dano():
		var pos_texto := hit_position if hit_position != Vector3.INF else (global_position + Vector3(0.0, 2.2, 0.0))
		DanoFlotante.mostrar(self, pos_texto, amount, critical)

	if _health <= 0:
		_morir(critical)
		return

	if critical:
		_atacando = false
		_golpe_pendiente = false
		_ataque_timer = 0.0
		_aturdido_timer = 1.5
		if _pecho:
			RagdollFalso.activar(self, _pecho, _anim, 1.5, true, 0.85)
	else:
		_parpadeo_golpe()


func _actualizar_barra() -> void:
	if _barra_relleno == null:
		return

	var proporcion := float(_health) / float(maxi(_max_health, 1))
	_barra_relleno.scale.x = proporcion
	_barra_relleno.position.x = -(1.0 - proporcion) * BARRA_ANCHO * 0.5

	if _barra_material:
		if proporcion > 0.6:
			_barra_material.albedo_color = Color(0.15, 0.9, 0.2)
		elif proporcion > 0.3:
			_barra_material.albedo_color = Color(0.95, 0.75, 0.1)
		else:
			_barra_material.albedo_color = Color(0.9, 0.12, 0.1)


func _orientar_barra() -> void:
	if _barra == null:
		return

	var camara := get_viewport().get_camera_3d()
	if camara == null:
		return

	var hacia := camara.global_position - _barra.global_position
	hacia.y = 0.0
	if hacia.length_squared() > 0.0001:
		_barra.rotation.y = atan2(hacia.x, hacia.z)


func _parpadeo_golpe() -> void:
	if _pecho == null or not is_inside_tree():
		return

	var tween := create_tween()
	tween.tween_property(_pecho, "scale", _escala_pecho * 1.15, 0.05)
	tween.tween_property(_pecho, "scale", _escala_pecho, 0.12)


func _morir(critico: bool) -> void:
	_muerto = true
	_atacando = false
	_golpe_pendiente = false
	_ataque_timer = 0.0
	if _collision:
		_collision.disabled = true
	set_physics_process(false)

	if _barra:
		_barra.visible = false

	if critico and _pecho:
		RagdollFalso.activar(self, _pecho, _anim, 0.0, false, 0.85)
		var tween := create_tween()
		tween.tween_interval(3.0)
		tween.tween_callback(queue_free)
		return

	# Muerte normal: encoge solo el modelo visual (no el CharacterBody3D).
	var tween := create_tween()
	if _pecho:
		tween.tween_property(_pecho, "scale", Vector3.ZERO, 0.18)
	tween.tween_callback(queue_free)

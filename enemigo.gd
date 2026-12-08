# =============================================================================
# enemigo.gd - Bola roja enemiga para body-shan
# =============================================================================
# Este script se adjunta al nodo raíz de "enemigo.tscn", un CharacterBody3D
# con forma de esfera roja.
#
# QUÉ HACE:
# - Permanece quieta hasta que el jugador entra en su radio de detección.
# - Cuando lo detecta, se desplaza por el suelo hacia él.
# - Si choca contra el jugador, le hace daño.
# - La gravedad la mantiene apoyada sobre el escenario.
# - Tiene una vida de 3 a 5 puntos y una barra sobre la cabeza.
# - Las balas le llaman a take_damage(); al quedarse sin vida desaparece.
#
# El jugador controla su propia vida en personaje.gd. Este enemigo solo llama
# a su método take_damage(); el jugador decide si el golpe cuenta o si está
# en un periodo de invulnerabilidad.
# =============================================================================

extends CharacterBody3D


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Velocidad a la que persigue al jugador, en metros por segundo.
@export var speed: float = 2.4

## Distancia (m) a la que empieza a perseguir al jugador.
@export var detection_radius: float = 14.0

## Puntos de vida que quita al tocar al jugador.
@export var damage: int = 1

## Vida máxima del enemigo. Si se deja en 0, se elige al azar entre 3 y 5.
@export var max_health: int = 0

## Aceleración (m/s²) con la que cambia de velocidad. Evita arranques y
## frenadas instantáneas.
@export var acceleration: float = 18.0


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS
# -----------------------------------------------------------------------------

## Gravedad leída de los ajustes del proyecto.
var _gravity: float = 9.8

## Referencia al jugador, buscada por el grupo "player".
var _player: Node3D = null

## Radio de la esfera, usado para hacer girar la malla al rodar.
var _radius: float = 0.55

## Malla de la bola, para darle un giro visual mientras se mueve.
var _mesh: MeshInstance3D = null

## Vida actual y vida máxima reales de esta instancia.
var _health: int = 0
var _max_health: int = 0

## Barra de vida 3D que flota sobre el enemigo.
var _barra: Node3D = null
var _barra_relleno: MeshInstance3D = null
var _barra_material: StandardMaterial3D = null

## Forma de colisión, para desactivarla cuando el enemigo muere.
var _collision: CollisionShape3D = null

## Ancho total de la barra, en metros. Debe coincidir con el QuadMesh.
const BARRA_ANCHO := 0.9


# -----------------------------------------------------------------------------
# CICLO DE VIDA
# -----------------------------------------------------------------------------

func _ready() -> void:
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))
	_player = get_tree().get_first_node_in_group("player") as Node3D
	_mesh = get_node_or_null("Malla") as MeshInstance3D

	_collision = get_node_or_null("Colision") as CollisionShape3D
	if _collision and _collision.shape is SphereShape3D:
		_radius = (_collision.shape as SphereShape3D).radius

	# Vida: entre 3 y 5 puntos si no se fijó una desde el Inspector.
	_max_health = max_health if max_health > 0 else randi_range(3, 5)
	_health = _max_health

	# Barra de vida. El relleno usa un material propio por instancia para poder
	# cambiar su color sin afectar a los demás enemigos.
	_barra = get_node_or_null("BarraVida") as Node3D
	_barra_relleno = get_node_or_null("BarraVida/Relleno") as MeshInstance3D
	if _barra_relleno:
		_barra_material = StandardMaterial3D.new()
		_barra_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_barra_relleno.material_override = _barra_material

	_actualizar_barra()


func _physics_process(delta: float) -> void:
	# Gravedad cuando está en el aire.
	if not is_on_floor():
		velocity.y -= _gravity * delta

	# Persecución horizontal. La componente Y se ignora para que la bola no
	# intente "volar" hacia la altura de la cabeza del jugador.
	var target_velocity := Vector3.ZERO
	if _player:
		var to_player := _player.global_position - global_position
		to_player.y = 0.0
		if to_player.length() <= detection_radius and to_player.length_squared() > 0.01:
			target_velocity = to_player.normalized() * speed

	velocity.x = move_toward(velocity.x, target_velocity.x, acceleration * delta)
	velocity.z = move_toward(velocity.z, target_velocity.z, acceleration * delta)

	move_and_slide()

	_rotate_mesh(delta)
	_damage_player_on_contact()
	_orientar_barra()


# -----------------------------------------------------------------------------
# VIDA Y BARRA
# -----------------------------------------------------------------------------

## Aplica daño al enemigo. La llaman las balas desde bala.gd.
func take_damage(amount: int) -> void:
	if amount <= 0 or _health <= 0:
		return

	_health = maxi(_health - amount, 0)
	_actualizar_barra()
	_parpadeo_golpe()

	if _health <= 0:
		_morir()


## Actualiza el ancho, la posición y el color del relleno de la barra.
func _actualizar_barra() -> void:
	if _barra_relleno == null:
		return

	var proporcion := float(_health) / float(maxi(_max_health, 1))
	_barra_relleno.scale.x = proporcion
	# El relleno se encoge desde la derecha para que su borde izquierdo no se
	# mueva. El QuadMesh mide BARRA_ANCHO y está centrado en su nodo.
	_barra_relleno.position.x = -(1.0 - proporcion) * BARRA_ANCHO * 0.5

	if _barra_material:
		# Verde con vida alta, naranja a media y rojo con poca.
		if proporcion > 0.6:
			_barra_material.albedo_color = Color(0.15, 0.9, 0.2)
		elif proporcion > 0.3:
			_barra_material.albedo_color = Color(0.95, 0.75, 0.1)
		else:
			_barra_material.albedo_color = Color(0.9, 0.12, 0.1)


## Mantiene la barra mirando a la cámara y siempre vertical. Se gira solo en
## el eje Y para que no se incline con la vista.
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


## Pequeño rebote visual al recibir un golpe.
func _parpadeo_golpe() -> void:
	if _mesh == null or not is_inside_tree():
		return

	var tween := create_tween()
	tween.tween_property(_mesh, "scale", Vector3.ONE * 1.18, 0.05)
	tween.tween_property(_mesh, "scale", Vector3.ONE, 0.12)


## Desactiva el enemigo y lo elimina con una pequeña animación de encogimiento.
func _morir() -> void:
	if _collision:
		_collision.disabled = true
	set_physics_process(false)

	# Se encogen solo las mallas visuales. Escalar el CharacterBody3D entero
	# dejaría una base de física inválida y Jolt mostraría errores.
	var tween := create_tween()
	if _mesh:
		tween.tween_property(_mesh, "scale", Vector3.ZERO, 0.18)
	if _barra:
		tween.parallel().tween_property(_barra, "scale", Vector3.ZERO, 0.18)
	tween.tween_callback(queue_free)


# -----------------------------------------------------------------------------
# DAÑO AL JUGADOR
# -----------------------------------------------------------------------------

## Recorre las colisiones del último move_and_slide() y, si alguna es el
## jugador, le pide que reciba daño. El jugador ignora el golpe si está en
## periodo de invulnerabilidad o si ya no le queda vida.
func _damage_player_on_contact() -> void:
	for i in get_slide_collision_count():
		var collider := get_slide_collision(i).get_collider()
		if collider is Node3D and collider.is_in_group("player"):
			if collider.has_method("take_damage"):
				collider.call("take_damage", damage, global_position)
			return


# -----------------------------------------------------------------------------
# EFECTO VISUAL
# -----------------------------------------------------------------------------

## Gira la esfera en la dirección en la que rueda. El eje de giro es
## perpendicular al movimiento y la cantidad girada depende de la distancia
## recorrida y del radio.
func _rotate_mesh(delta: float) -> void:
	if _mesh == null:
		return

	var flat_velocity := Vector3(velocity.x, 0.0, velocity.z)
	var horizontal_speed := flat_velocity.length()
	if horizontal_speed < 0.05:
		return

	var axis := Vector3(flat_velocity.z, 0.0, -flat_velocity.x).normalized()
	_mesh.rotate(axis, horizontal_speed * delta / _radius)

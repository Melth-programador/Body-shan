# =============================================================================
# bala.gd - Proyectil volador de body-shan
# =============================================================================
# Este script se adjunta al nodo raíz de "bala.tscn".
#
# QUÉ HACE:
# - Avanza en línea recta en la dirección con la que se configuró.
# - Detecta el impacto mediante un raycast entre su posición anterior y la
#   nueva. Así no atraviesa enemigos aunque vaya muy rápido.
# - Al tocar un enemigo le llama a take_damage() y desaparece.
# - Al chocar contra el escenario también desaparece.
# - Se elimina sola pasado un tiempo máximo de vida.
#
# El jugador la crea desde personaje.gd y le pasa el origen, la dirección y
# el cuerpo que disparó (para no chocar consigo mismo).
# =============================================================================

extends Node3D


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Velocidad de la bala, en metros por segundo.
@export var speed: float = 40.0

## Daño que quita al enemigo al impactar.
@export var damage: int = 30

## Indica si este disparo es un golpe crítico.
var critical: bool = false

## Tiempo máximo (s) que la bala puede estar volando antes de desaparecer.
@export var max_lifetime: float = 2.0

## Capas de colisión que puede golpear: 1 = escenario, 2 = enemigos.
## El jugador queda fuera gracias a la exclusión del tirador.
@export var collision_mask: int = 3


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS
# -----------------------------------------------------------------------------

## Dirección normalizada de avance.
var _direction: Vector3 = Vector3.FORWARD

## Cuerpo que disparó la bala. Se excluye del raycast.
var _shooter: CollisionObject3D = null

## Tiempo transcurrido desde que se creó.
var _life: float = 0.0


# -----------------------------------------------------------------------------
# CONFIGURACIÓN
# -----------------------------------------------------------------------------

## Prepara la bala con su origen, dirección y tirador. La llama personaje.gd
## justo después de instanciarla.
func configurar(origen: Vector3, direccion: Vector3, tirador: Node3D) -> void:
	global_position = origen
	_direction = direccion.normalized()
	if tirador is CollisionObject3D:
		_shooter = tirador as CollisionObject3D

	# look_at orienta el eje -Z hacia la dirección de avance. El modelo de la
	# bala se gira en la escena para que su punta coincida con ese eje.
	if _direction.length_squared() > 0.0001:
		look_at(global_position + _direction, Vector3.UP)


# -----------------------------------------------------------------------------
# MOVIMIENTO Y COLISIONES
# -----------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_life += delta
	if _life >= max_lifetime:
		queue_free()
		return

	var from := global_position
	var to := from + _direction * speed * delta

	# Raycast en el trayecto de este fotograma.
	var espacio := get_world_3d().direct_space_state
	var consulta := PhysicsRayQueryParameters3D.create(from, to, collision_mask)
	if _shooter:
		consulta.exclude = [_shooter.get_rid()]

	var impacto := espacio.intersect_ray(consulta)
	if not impacto.is_empty():
		var cuerpo: Object = impacto.get("collider")

		# Enemigo: recibe el daño (y estado crítico si aplica). Cualquier otra
		# cosa (pared, suelo) detiene la bala. Al jugador no se le puede dar
		# porque está excluido.
		if cuerpo and cuerpo.has_method("take_damage"):
			if cuerpo.is_in_group("enemigo"):
				cuerpo.call("take_damage", damage, critical, impacto.get("position"))
			else:
				cuerpo.call("take_damage", damage)

		_liberar_rastro()
		queue_free()
		return

	global_position = to


## Separa el rastro de partículas antes de eliminar la bala para que la estela
## se desvanezca suavemente en lugar de desaparecer de golpe al impactar.
func _liberar_rastro() -> void:
	var rastro := get_node_or_null("Rastro") as CPUParticles3D
	if rastro == null:
		return
	var padre := get_parent()
	if padre == null:
		return

	var pos_global := rastro.global_transform
	remove_child(rastro)
	padre.add_child(rastro)
	rastro.global_transform = pos_global
	rastro.emitting = false
	get_tree().create_timer(rastro.lifetime + 0.05).timeout.connect(rastro.queue_free)

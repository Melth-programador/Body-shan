# =============================================================================
# personaje.gd - Controlador del jugador (cápsula) para body-shan
# =============================================================================
# Este script se adjunta al nodo CharacterBody3D de "mapa.tscn".
#
# SOBRE LOS "IMPORTS":
# GDScript no usa importaciones. Las clases que aparecen en este archivo
# (CharacterBody3D, Input, Vector3, ProjectSettings, etc.) son clases
# integradas del motor y están disponibles globalmente. La única dependencia
# es "extends", que indica de qué clase del motor hereda este script.
#
# CONTROLES:
#   - WASD o flechas : desplazarse en relación a la cámara.
#   - Shift          : correr (multiplica la velocidad).
#   - Espacio        : saltar en suelo; contra una pared en el aire trepa si se
#                      puede subir encima o hace wall jump si no se puede.
#   - Ctrl           : agacharse (mantener pulsado).
#   - J              : Acción contextual (contra una pared trepa si se puede
#                      subir encima; si no se puede, hace wall jump).
#   - Clic izquierdo o F : disparar hacia donde mira la cámara (con arma).
#   - R              : recargar el cargador (con arma).
#   - Q o 1          : sacar / guardar el arma (sin arma corre más rápido;
#                      con arma se mueve un poco más lento).
#   - Joystick táctil: desplazarse en móvil.
#   - Botón SALTO    : saltar en suelo; en pared trepa o hace wall jump.
#   - Botón CORRER   : correr mientras se mantiene pulsado en móvil.
#   - Botón AGACHARSE: agacharse mientras se mantiene pulsado en móvil.
#   - Botón ACCIÓN   : trepar si se puede subir a la pared; si no, wall jump.
#   - Botón ARMA     : sacar o guardar el arma en móvil.
#   - Botón DISPARAR : disparar en móvil (visible solo con el arma equipada).
#
# El movimiento es horizontal, con aceleración y desaceleración, gravedad
# cuando el cuerpo está en el aire, deslizamiento por paredes, trepado (mantle)
# o wall jump según si la pared tiene espacio libre encima al pulsar Salto o
# Acción, coyote time y reaparición si el jugador cae del mapa.
#
# SISTEMA DE VIDA:
# El jugador tiene varios puntos de vida. Los enemigos le llaman a
# take_damage(); al recibir un golpe queda invulnerable unos instantes y
# retrocede. Si la vida llega a cero, reaparece en el punto inicial con la
# vida completa.
# =============================================================================

# Hereda de CharacterBody3D: un cuerpo cinemático que se mueve con
# move_and_slide() y que detecta suelo, paredes y techos.
extends CharacterBody3D

## Se emite cada vez que cambia la vida. La interfaz lo usa para actualizar
## el marcador. Los argumentos son (vida actual, vida máxima).
signal health_changed(current_health: int, max_health: int)

## Se emite cuando cambia la munición o empieza/termina una recarga.
## Argumentos: (balas en el cargador, tamaño del cargador, recargando).
signal ammo_changed(current_ammo: int, magazine_size: int, reloading: bool)

## Se emite cuando el jugador saca o guarda el arma.
signal weapon_equipped_changed(equipped: bool)

## Se emite cuando cambia el estado de interacción con paredes/bordes.
## Permite a la interfaz o animaciones reaccionar al colgarse o deslizarse.
signal wall_state_changed(new_state: int)

## Estados exclusivos de interacción con paredes:
##   - NONE       : sin interacción especial con pared.
##   - WALL_SLIDE : pegado/deslizándose en una pared en el aire (Salto o Acción
##                  trepan si hay borde libre encima, o hacen wall jump si no).
##   - MANTLING   : trepando suavemente encima de la plataforma.
enum WallState {
	NONE,
	WALL_SLIDE,
	MANTLING,
}


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------
# "@export" hace que la variable aparezca en el Inspector de Godot, de modo
# que se puede modificar sin tocar el código. El tipo (: float) y el valor
# inicial (5.0) se usan como valor por defecto.

## Velocidad base al caminar, en metros por segundo (m/s).
@export var speed: float = 5.0

## Multiplicador de velocidad mientras se mantiene pulsado Shift.
## 1.6 significa que al correr se alcanza el 160 % de la velocidad base.
@export var sprint_multiplier: float = 1.6

## Impulso vertical (m/s) que se aplica al empezar un salto.
@export var jump_velocity: float = 5.5

## Aceleración en el suelo, en metros por segundo al cuadrado (m/s²).
## Cuanto mayor sea, antes se alcanza la velocidad objetivo.
@export var acceleration: float = 25.0

## Aceleración en el aire (m/s²). Es menor para que el control aéreo
## no sea tan brusco como el del suelo.
@export var air_acceleration: float = 8.0

## Rapidez con la que el cuerpo gira hacia la dirección en la que camina.
## Un valor alto hace que gire casi de inmediato.
@export var turn_speed: float = 12.0

## Altura (coordenada Y) por debajo de la cual se considera que el jugador
## se cayó del mapa y debe reaparecer en su punto inicial.
@export var respawn_height: float = -12.0

## Velocidad horizontal (m/s) por debajo de la cual se considera que el
## jugador está quieto y la animación de caminar se detiene.
@export var animation_speed_threshold: float = 0.2

## Multiplicador de velocidad mientras el jugador está agachado.
## 0.45 significa que se mueve al 45 % de su velocidad normal.
@export_range(0.1, 1.0, 0.05) var crouch_speed_multiplier: float = 0.45

## Altura total (m) de la cápsula de colisión cuando el jugador se agacha.
## Al agacharse también se comprime el modelo para que se note visualmente.
@export var crouch_height: float = 1.5

## Impulso vertical (m/s) que se aplica al hacer un wall jump.
@export var wall_jump_velocity: float = 6.0

## Empuje horizontal (m/s) del wall jump. Aleja al jugador de la pared.
@export var wall_jump_push: float = 6.5

## Velocidad máxima de caída (m/s) al deslizarse pegado a una pared.
## Un valor bajo hace que la caída sea lenta, como si el personaje se agarrara.
@export var wall_slide_speed: float = 2.2

## Distancia extra (m) por delante de la cápsula para detectar paredes/bordes
## al intentar subir.
@export var ledge_probe_distance: float = 0.45

## Profundidad (m) hacia dentro de la plataforma para buscar la superficie
## superior del borde al trepar.
@export var ledge_surface_inset: float = 0.25

## Duración (s) de la transición suave al trepar encima de la plataforma.
@export var mantle_duration: float = 0.28

## Tiempo (s) tras perder contacto con una pared en el que Salto o Acción
## todavía permiten trepar o ejecutar un wall jump (perdona pulsaciones tardías).
@export var wall_coyote_time: float = 0.10

## Tiempo (s) después de salir de una plataforma en el que todavía se puede
## saltar. Se conoce como "coyote time" y perdona pulsaciones tardías.
@export var coyote_time: float = 0.12

## Tiempo (s) que se recuerda una pulsación de salto antes de aterrizar.
## Se conoce como "jump buffer" y perdona pulsaciones anticipadas.
@export var jump_buffer_time: float = 0.12

## Puntos de vida máximos del jugador.
@export var max_health: int = 200

## Duración (s) de la invulnerabilidad después de recibir un golpe.
@export var invulnerability_time: float = 1.2

## Fuerza con la que el jugador sale despedido al recibir daño.
@export var damage_knockback: float = 6.0

## Balas que caben en el cargador antes de tener que recargar (tipo metralleta).
@export var magazine_size: int = 40

## Tiempo mínimo (s) entre disparos seguidos (cadencia rápida de metralleta).
@export var fire_cooldown: float = 0.11

## Tiempo (s) que tarda en recargar el cargador.
@export var reload_time: float = 1.8

## Daño base de cada bala al impactar en un enemigo.
@export var bullet_damage: int = 30

## Probabilidad y rango de daño crítico de las armas de fuego (<= 170).
@export var critical_chance: float = 0.15
@export var critical_min: int = 130
@export var critical_max: int = 170

## Volumen base (dB) del sonido de disparo (se combina con el volumen de Ajustes).
@export var shoot_volume_db: float = -6.0

## Volumen base (dB) del sonido de recarga (se combina con el volumen de Ajustes).
@export var reload_volume_db: float = -4.0

## Si es true, el jugador empieza con el arma en la mano; si es false, empieza
## en modo sin arma (más rápido) hasta pulsar el botón o la tecla Q/1.
@export var start_with_weapon: bool = false

## Multiplicador de velocidad mientras NO tiene el arma equipada (> 1.0 = más rápido).
@export_range(1.0, 2.0, 0.05) var unarmed_speed_multiplier: float = 1.25

## Multiplicador de velocidad mientras TIENE el arma equipada (< 1.0 = más lento).
@export_range(0.4, 1.0, 0.05) var armed_speed_multiplier: float = 0.85


# -----------------------------------------------------------------------------
# CONSTANTES
# -----------------------------------------------------------------------------

## Nombre exacto de la animación de caminar del modelo (incluye el espacio
## final que tiene en el AnimationPlayer).
const WALK_ANIMATION := "caminar "

## Nombre exacto de la animación de correr del modelo (incluye entrada inicial
## de 0.0 a 0.24 s y zancada inclinada de 0.24 a 0.80 s).
const RUN_ANIMATION := "correr"

## Animación generada en memoria con solo la parte inclinada en bucle continuo
## (ping-pong 0.24–0.80 s) para evitar que el personaje se enderece en cada vuelta.
const RUN_LOOP_ANIMATION := "correr_ciclo"
const RUN_LOOP_START := 0.24
const RUN_LOOP_END := 0.80

## Nombre exacto de la animación de agacharse del modelo. En el AnimationPlayer
## la biblioteca la guarda con la clave "agacharse1".
const CROUCH_ANIMATION := "agacharse1"

## Nombre exacto de la animación de caminar agachado. Es un ciclo que se
## reproduce en bucle mientras el jugador se desplaza agachado.
const CROUCH_WALK_ANIMATION := "agacharse(caminar)"

## Nombre exacto de la pose sosteniendo el arma en el AnimationPlayer.
const HOLD_WEAPON_ANIMATION := "agarrando arma"

## Nombre exacto de la animación de recarga del arma MgF3.
const RELOAD_ANIMATION := "Recarga de MgF3"

## Nombre de la acción de entrada para sacar/guardar el arma.
const TOGGLE_WEAPON_ACTION := "toggle_weapon"

## Escena de la bala que se instancia al disparar.
const BULLET_SCENE := preload("res://bala.tscn")

## Textura usada para las partículas del rastro y destello al disparar.
const BULLET_TRAIL_TEXTURE := preload("res://bala de rastro(NEW).png")

## Rutas a los 3 sonidos CC0 individuales de disparo ("pan", "pan2", "pan3")
## y al sonido de recarga del arma MgF3.
const SHOOT_SOUND_PATHS: Array[String] = [
	"res://sonidos/disparo_pan1.wav",
	"res://sonidos/disparo_pan2.wav",
	"res://sonidos/disparo_pan3.wav",
]
const RELOAD_SOUND_PATH := "res://sonidos/recarga_mgf3.wav"


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS (no visibles en el Inspector)
# -----------------------------------------------------------------------------
# El prefijo "_" es una convención de GDScript para indicar que la variable
# es de uso interno del script.

## Gravedad que se leerá de los ajustes del proyecto en _ready().
var _gravity: float = 9.8

## Posición del mundo a la que el jugador vuelve si se cae del mapa.
var _spawn_position: Vector3 = Vector3.ZERO

## Salto solicitado por el botón táctil. El botón puede pulsarse en cualquier
## momento, así que la petición se guarda aquí y se consume en el siguiente
## paso de física, igual que "Input.is_action_just_pressed".
var _jump_requested: bool = false

## Indica si el botón táctil de correr está siendo pulsado. Equivale a
## mantener Shift en teclado.
var _touch_sprint: bool = false

## Indica si el botón táctil AGACHARSE está siendo pulsado.
var _touch_crouch: bool = false

## Petición de acción contextual (wall jump y acciones futuras) hecha con el
## botón táctil. Se consume en el siguiente paso de física, igual que
## _jump_requested.
var _action_requested: bool = false

## Estado actual de agachado.
var _is_crouching: bool = false

## Estado actual de interacción con paredes/bordes (ver enum WallState).
var _wall_state: WallState = WallState.NONE

## Normal horizontal de la última pared/borde válido (apunta hacia el jugador).
var _wall_normal: Vector3 = Vector3.ZERO

## Tiempo restante en el que Salto o Acción todavía permiten interactuar con la
## pared tras despegarse ligeramente de ella.
var _wall_coyote_timer: float = 0.0

## Buffer breve para recordar una pulsación de Acción justo antes de tocar pared.
var _action_buffer_timer: float = 0.0

## Posiciones y progreso para trepar encima de una plataforma.
var _mantle_start_pos: Vector3 = Vector3.ZERO
var _mantle_target_pos: Vector3 = Vector3.ZERO
var _mantle_progress: float = 0.0

## Tiempo restante de "coyote time" y de "jump buffer".
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0

## Vida actual y tiempo restante de invulnerabilidad.
## Tiempo restante (s) de ragdoll al recibir un golpe crítico.
var _ragdoll_timer: float = 0.0

var _health: int = 0
var _invulnerability_timer: float = 0.0

## Cápsula de colisión del jugador y nodo del modelo visual. Se guardan en
## _ready() para poder cambiar su altura al agacharse.
var _collision_shape: CollisionShape3D = null
var _capsule: CapsuleShape3D = null
var _model: Node3D = null

## Altura y posición originales de la cápsula, para restaurarlas al levantarse.
var _stand_height: float = 0.0
var _stand_shape_y: float = 0.0
var _crouch_shape_y: float = 0.0

## AnimationPlayer del modelo del personaje. Se busca en _ready() para no
## depender de la ruta exacta del nodo.
var _animation_player: AnimationPlayer = null

## Indica si el modelo trae la animación de agacharse. Si no la trae, se usa
## el aplastado vertical del modelo como respaldo.
var _has_crouch_animation: bool = false

## Indica si el modelo trae la animación de caminar agachado.
var _has_crouch_walk_animation: bool = false

## Indica si el modelo trae la animación dedicada de correr y su ciclo continuo.
var _has_run_animation: bool = false
var _has_run_loop_animation: bool = false

## Indica si el modelo trae la animación/pose sosteniendo el arma.
var _has_hold_weapon_animation: bool = false

## Indica si el modelo trae la animación de recarga del MgF3.
var _has_reload_animation: bool = false

## Estado actual del arma (false = modo sin arma, true = arma equipada).
var _weapon_equipped: bool = false

## Nodo visual del arma dentro del modelo del personaje (Mgf3), sus piezas
## móviles y el punto real de salida en la punta del cañón.
var _weapon_node: Node3D = null
var _weapon_mag_node: Node3D = null
var _weapon_bolt_node: Node3D = null
var _spare_mag_node: Node3D = null
var _muzzle_point: Node3D = null

## Transformaciones de reposo de las piezas del arma para restaurarlas siempre
## tras terminar o cancelar una recarga (evita que el cargador quede en el pie).
var _weapon_mag_rest_transform: Transform3D = Transform3D.IDENTITY
var _weapon_bolt_rest_transform: Transform3D = Transform3D.IDENTITY
var _spare_mag_rest_transform: Transform3D = Transform3D.IDENTITY

## Petición de sacar/guardar arma hecha desde los controles táctiles.
var _toggle_weapon_requested: bool = false

## True en móvil o con emulación táctil activa. Evita que tocar la pantalla
## dispare el arma por el clic izquierdo simulado.
var _is_touch_device: bool = false

## True mientras se mantiene pulsado el clic izquierdo del ratón en escritorio
## sobre el juego (no sobre la interfaz).
var _mouse_shoot_held: bool = false

## Munición del cargador y temporizadores de disparo/recarga.
var _current_ammo: int = 0
var _fire_timer: float = 0.0
var _reload_timer: float = 0.0
var _is_reloading: bool = false

## Indica si el botón táctil DISPARAR está siendo pulsado.
var _touch_shoot: bool = false

## Reproductores de audio para los 3 disparos distintos (con polifonía) y recarga.
var _shoot_audio_players: Array[AudioStreamPlayer] = []
var _last_shoot_sound_idx: int = -1
var _reload_audio_player: AudioStreamPlayer = null


# -----------------------------------------------------------------------------
# MÉTODOS DEL CICLO DE VIDA
# -----------------------------------------------------------------------------

## _ready() es un método virtual del motor: se ejecuta una sola vez, cuando
## el nodo y todos sus hijos ya han entrado en el árbol de escena y antes del
## primer fotograma. Se usa para inicializar valores que dependen del entorno.
func _ready() -> void:
	# ProjectSettings.get_setting() lee un ajuste del proyecto.
	# "physics/3d/default_gravity" es la gravedad global configurada en
	# Proyecto > Ajustes del proyecto > Física > 3D.
	# El segundo argumento (9.8) es el valor de reserva si el ajuste no existe.
	# float() convierte el valor devuelto (un Variant) a número decimal.
	_gravity = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8))

	# global_position es la posición del nodo en coordenadas del mundo.
	# Se guarda para poder volver aquí si el jugador se cae.
	_spawn_position = global_position

	# El AnimationPlayer vive dentro del modelo instanciado. find_child() lo
	# busca en todos los descendientes, así no importa cómo se llame el nodo
	# que contiene el modelo.
	_animation_player = find_child("AnimationPlayer", true, false) as AnimationPlayer

	# La animación de caminar debe repetirse mientras el jugador se mueve.
	# Se activa el bucle en tiempo de ejecución para no depender de que el
	# recurso ya venga configurado así.
	if _animation_player and _animation_player.has_animation(WALK_ANIMATION):
		var walk := _animation_player.get_animation(WALK_ANIMATION)
		if walk:
			walk.loop_mode = Animation.LOOP_LINEAR

	# La animación de agacharse es una transición: se reproduce una sola vez
	# y se queda en la última pose mientras se mantiene Ctrl o el botón.
	_has_crouch_animation = (
		_animation_player != null
		and _animation_player.has_animation(CROUCH_ANIMATION))
	if _has_crouch_animation:
		var crouch := _animation_player.get_animation(CROUCH_ANIMATION)
		if crouch:
			crouch.loop_mode = Animation.LOOP_NONE

	# La animación de caminar agachado es un ciclo continuo. Se reproduce en
	# bucle mientras el jugador se desplaza agachado.
	_has_crouch_walk_animation = (
		_animation_player != null
		and _animation_player.has_animation(CROUCH_WALK_ANIMATION))
	if _has_crouch_walk_animation:
		var crouch_walk := _animation_player.get_animation(CROUCH_WALK_ANIMATION)
		if crouch_walk:
			crouch_walk.loop_mode = Animation.LOOP_LINEAR

	# La animación "correr" tiene una inclinación inicial (0.0 -> 0.24 s) y
	# luego la zancada inclinada (0.24 -> 0.80 s). Se reproduce la entrada una
	# sola vez y se genera un ciclo continuo ping-pong (0.24 <-> 0.80 s) para
	# que no vuelva a enderezarse al repetir.
	_has_run_animation = (
		_animation_player != null
		and _animation_player.has_animation(RUN_ANIMATION))
	if _has_run_animation:
		var run_anim := _animation_player.get_animation(RUN_ANIMATION)
		if run_anim:
			run_anim.loop_mode = Animation.LOOP_NONE
			_has_run_loop_animation = _crear_ciclo_correr(run_anim)

	# La pose sosteniendo el arma se muestra cuando está quieto con el arma sacada.
	_has_hold_weapon_animation = (
		_animation_player != null
		and _animation_player.has_animation(HOLD_WEAPON_ANIMATION))
	if _has_hold_weapon_animation:
		var hold_weapon := _animation_player.get_animation(HOLD_WEAPON_ANIMATION)
		if hold_weapon:
			hold_weapon.loop_mode = Animation.LOOP_NONE

	# La animación de recarga del MgF3 se reproduce una vez por recarga.
	_has_reload_animation = (
		_animation_player != null
		and _animation_player.has_animation(RELOAD_ANIMATION))
	if _has_reload_animation:
		var reload_anim := _animation_player.get_animation(RELOAD_ANIMATION)
		if reload_anim:
			reload_anim.loop_mode = Animation.LOOP_NONE

	# Se buscan el arma (Mgf3), sus piezas y el punto exacto de la boca del cañón.
	_weapon_node = find_child("Mgf3", true, false) as Node3D
	if _weapon_node:
		_weapon_mag_node = _weapon_node.get_node_or_null("cargador") as Node3D
		if _weapon_mag_node:
			_weapon_mag_rest_transform = _weapon_mag_node.transform
		_weapon_bolt_node = _weapon_node.get_node_or_null("casquete") as Node3D
		if _weapon_bolt_node:
			_weapon_bolt_rest_transform = _weapon_bolt_node.transform

		# Crea un marcador en la punta real del cañón 3D para que balas y
		# partículas salgan siempre del arma (incluso agachado o en movimiento).
		var canon := _weapon_node.get_node_or_null("cañon de cilindro") as Node3D
		if canon:
			var punta_real := Marker3D.new()
			punta_real.name = "PuntaReal"
			# En cañon.tscn la malla del cañón está en y=0.492 y su extremo
			# delantero apunta hacia +Z local del nodo "cañon de cilindro".
			punta_real.position = Vector3(0.0, 0.492, 0.08)
			canon.add_child(punta_real)
			_muzzle_point = punta_real

	if _muzzle_point == null:
		_muzzle_point = get_node_or_null("ArmaMano/Punta") as Node3D

	_spare_mag_node = find_child("cargador escondido", true, false) as Node3D
	if _spare_mag_node:
		_spare_mag_rest_transform = _spare_mag_node.transform
		_spare_mag_node.visible = false

	# Detección de dispositivo táctil (igual que camara.gd) para evitar que los
	# toques de pantalla disparen mediante el clic izquierdo emulado.
	_is_touch_device = (
		OS.has_feature("mobile")
		or DisplayServer.is_touchscreen_available()
		or bool(ProjectSettings.get_setting(
			"input_devices/pointing/emulate_touch_from_mouse", false)))

	# Se asegura que exista la acción de teclado "toggle_weapon" (Q y 1 por defecto)
	# sin sobrescribir la configuración personalizada si ya existe en InputMap.
	_ensure_toggle_weapon_action()

	# Reproductores de audio del arma conectados al bus "Master" para respetar
	# en tiempo real el deslizador de volumen del panel de Configuración.
	# Se crea un reproductor por cada sonido individual para alternar entre
	# los 3 disparos ("pan", "pan2", "pan3") sin cortar la cola del anterior.
	for i in range(SHOOT_SOUND_PATHS.size()):
		var ruta := SHOOT_SOUND_PATHS[i]
		if not ResourceLoader.exists(ruta):
			continue
		var player := AudioStreamPlayer.new()
		player.name = "SonidoDisparo%d" % (i + 1)
		player.stream = load(ruta) as AudioStream
		player.bus = &"Master"
		player.max_polyphony = 4
		player.volume_db = shoot_volume_db
		add_child(player)
		_shoot_audio_players.append(player)

	_reload_audio_player = AudioStreamPlayer.new()
	_reload_audio_player.name = "SonidoRecarga"
	if ResourceLoader.exists(RELOAD_SOUND_PATH):
		_reload_audio_player.stream = load(RELOAD_SOUND_PATH) as AudioStream
	_reload_audio_player.bus = &"Master"
	_reload_audio_player.volume_db = reload_volume_db
	add_child(_reload_audio_player)

	# Se localizan la cápsula de colisión y el modelo visual para poder
	# agacharse sin depender de rutas profundas del árbol.
	_collision_shape = get_node_or_null("Colision") as CollisionShape3D
	if _collision_shape:
		_capsule = _collision_shape.shape as CapsuleShape3D
		if _capsule:
			_stand_height = _capsule.height
			_stand_shape_y = _collision_shape.position.y
			# El centro de la cápsula debe quedar a media altura para que
			# sus pies sigan apoyados en el origen del jugador.
			crouch_height = clampf(
				crouch_height, _capsule.radius * 2.0 + 0.01, _stand_height)
			_crouch_shape_y = crouch_height * 0.5

	_model = get_node_or_null("Personaje") as Node3D

	# La vida empieza al máximo. La interfaz se sincroniza después.
	_health = max_health
	health_changed.emit(_health, max_health)

	# El cargador empieza lleno.
	_current_ammo = magazine_size
	ammo_changed.emit(_current_ammo, magazine_size, false)

	# Estado inicial del arma (por defecto empieza en modo sin arma).
	_weapon_equipped = start_with_weapon
	_apply_weapon_state()


## Devuelve la vida actual. La usa la interfaz de escenario.gd.
func get_health() -> int:
	return _health


## Devuelve la vida máxima. La usa la interfaz de escenario.gd.
func get_max_health() -> int:
	return max_health


## Devuelve las balas que quedan en el cargador.
func get_ammo() -> int:
	return _current_ammo


## Devuelve el tamaño del cargador.
func get_magazine_size() -> int:
	return magazine_size


## Indica si hay una recarga en curso.
func is_reloading() -> bool:
	return _is_reloading


## Indica si el jugador tiene actualmente el arma sacada (equipada).
func is_weapon_equipped() -> bool:
	return _weapon_equipped


## Cambia explícitamente entre modo con arma (true) y modo sin arma (false).
func set_weapon_equipped(equipped: bool) -> void:
	if _weapon_equipped == equipped:
		return
	_weapon_equipped = equipped
	_apply_weapon_state()


## Alterna entre sacar y guardar el arma.
func toggle_weapon() -> void:
	set_weapon_equipped(not _weapon_equipped)


## Solicita sacar o guardar el arma desde los controles táctiles.
func request_toggle_weapon() -> void:
	_toggle_weapon_requested = true


## Devuelve el estado actual de interacción con paredes (enum WallState).
func get_wall_state() -> WallState:
	return _wall_state


## Indica si el jugador está trepando encima de una plataforma.
func is_mantling() -> bool:
	return _wall_state == WallState.MANTLING


## Indica si el jugador está pegado/deslizándose en una pared en el aire.
func is_wall_sliding() -> bool:
	return _wall_state == WallState.WALL_SLIDE


## Aplica daño al jugador. La llaman los enemigos al atacar.
## "from_position" es el punto del enemigo y sirve para calcular el empuje.
func take_damage(amount: int, from_position: Vector3 = Vector3.ZERO, critical: bool = false) -> void:
	# Durante la invulnerabilidad o con la vida ya a cero se ignora el golpe.
	if amount <= 0 or _invulnerability_timer > 0.0 or _health <= 0:
		return

	_health = maxi(_health - amount, 0)
	health_changed.emit(_health, max_health)

	if _health <= 0:
		_respawn()
		return

	_invulnerability_timer = maxf(invulnerability_time, 2.0) if critical else invulnerability_time
	_reset_wall_state()
	_apply_damage_knockback(from_position)

	if critical:
		_ragdoll_timer = 2.0
		var raiz_visual: Node3D = _model if _model != null else (get_node_or_null("Node3D") as Node3D)
		if raiz_visual == null and _animation_player != null:
			raiz_visual = _animation_player.get_parent() as Node3D
		if raiz_visual:
			RagdollFalso.activar(self, raiz_visual, _animation_player, 2.0, true, 0.85)


## Cura al jugador sin superar la vida máxima.
func heal(amount: int) -> void:
	if amount <= 0:
		return
	_health = mini(_health + amount, max_health)
	health_changed.emit(_health, max_health)


## Empuja al jugador en dirección contraria al enemigo y lo lanza un poco
## hacia arriba para que el golpe se sienta y pueda escapar.
func _apply_damage_knockback(from_position: Vector3) -> void:
	var push_direction := global_position - from_position
	push_direction.y = 0.0

	if push_direction.length_squared() < 0.001:
		push_direction = -global_transform.basis.z
	push_direction = push_direction.normalized()

	velocity.x = push_direction.x * damage_knockback
	velocity.z = push_direction.z * damage_knockback
	velocity.y = maxf(velocity.y, 3.0)


## Reaparece en el punto inicial con la vida completa y un breve margen de
## invulnerabilidad para no morir encadenado si hay enemigos cerca.
func _respawn() -> void:
	_reset_wall_state()
	global_position = _spawn_position
	velocity = Vector3.ZERO
	_health = max_health
	_invulnerability_timer = maxf(invulnerability_time, 1.0)
	health_changed.emit(_health, max_health)


## Solicita un salto (o trepar si está colgado de un borde) desde los controles
## táctiles. La llama mobile_controls.gd al pulsar el botón SALTO.
func request_jump() -> void:
	_jump_requested = true


## Activa o desactiva la carrera desde el botón táctil. La llama
## mobile_controls.gd al pulsar y soltar el botón CORRER.
func set_touch_sprint(pressed: bool) -> void:
	_touch_sprint = pressed


## Solicita el botón de Acción contextual desde los controles táctiles (wall
## jump desde pared alta o borde, e interacciones futuras).
func request_action() -> void:
	_action_requested = true


## Alias mantenido por compatibilidad con escenas o llamadas previas.
func request_wall_jump() -> void:
	request_action()


## Activa o desactiva el agachado desde el botón táctil. Se mantiene agachado
## mientras el botón esté pulsado, igual que mantener Ctrl en teclado.
func set_touch_crouch(pressed: bool) -> void:
	_touch_crouch = pressed


## Activa o desactiva el disparo desde el botón táctil. Se mantiene disparando
## al ritmo de la cadencia mientras el botón esté pulsado.
func set_touch_shoot(pressed: bool) -> void:
	_touch_shoot = pressed


## Pide un disparo puntual (por ejemplo desde un botón que no se mantiene).
func request_shoot() -> void:
	_touch_shoot = true


## Pide recargar el cargador. La llama el botón táctil o la tecla R.
func request_reload() -> void:
	_iniciar_recarga()


## Intenta disparar si tiene el arma equipada, el cargador tiene balas y la
## cadencia lo permite.
func _intentar_disparar() -> void:
	if not _weapon_equipped or _is_reloading or _fire_timer > 0.0:
		return

	if _current_ammo <= 0:
		# Sin balas: se recarga automáticamente.
		_iniciar_recarga()
		return

	var camara := get_viewport().get_camera_3d()
	if camara == null:
		return

	# Punto al que apunta la mira: rayo desde la cámara por el centro de la
	# pantalla. Si el impacto queda detrás del personaje (por ejemplo un muro
	# entre la cámara y el jugador), se usa un punto lejano al frente.
	var cam_forward := -camara.global_transform.basis.z
	var punto_mira: Vector3
	if camara.has_method("get_aim_point"):
		punto_mira = camara.call("get_aim_point")
	else:
		punto_mira = camara.global_position + cam_forward * 100.0

	var desde_pecho := global_position + Vector3(0.0, 1.35, 0.0)
	if (punto_mira - desde_pecho).dot(cam_forward) <= 0.5:
		punto_mira = camara.global_position + cam_forward * 100.0

	# Se gira primero el personaje hacia el punto de mira para que la boca del
	# cañón quede alineada ANTES de leer su posición global.
	var plana := punto_mira - global_position
	plana.y = 0.0
	if plana.length_squared() > 0.0001:
		plana = plana.normalized()
		rotation.y = atan2(-plana.x, -plana.z)

	# La bala y las partículas nacen en la punta real del cañón 3D.
	var origen := _obtener_punta_arma()
	var direccion := punto_mira - origen
	if direccion.length_squared() < 0.0001 or direccion.dot(cam_forward) <= 0.0:
		direccion = cam_forward
	direccion = direccion.normalized()

	var bala := BULLET_SCENE.instantiate()
	var raiz := get_tree().current_scene
	if raiz == null:
		raiz = get_parent()
	raiz.add_child(bala)
	var es_critico := randf() < critical_chance
	var dmg := randi_range(critical_min, mini(critical_max, 170)) if es_critico else randi_range(maxi(bullet_damage - 8, 1), bullet_damage + 4)
	if "damage" in bala:
		bala.set("damage", dmg)
	if "critical" in bala:
		bala.set("critical", es_critico)
	if bala.has_method("configurar"):
		bala.call("configurar", origen, direccion, self)
	_emitir_particulas_disparo(raiz, origen, direccion)
	_reproducir_sonido_disparo()

	_current_ammo -= 1
	_fire_timer = fire_cooldown
	ammo_changed.emit(_current_ammo, magazine_size, false)


## Reproduce uno de los 3 sonidos individuales de disparo sin repetir el mismo
## dos veces seguidas, con una ligera variación de tono para ráfagas naturales.
func _reproducir_sonido_disparo() -> void:
	var total := _shoot_audio_players.size()
	if total == 0:
		return

	var idx := randi() % total
	if total > 1 and idx == _last_shoot_sound_idx:
		idx = (idx + 1 + (randi() % (total - 1))) % total
	_last_shoot_sound_idx = idx

	var player := _shoot_audio_players[idx]
	player.volume_db = shoot_volume_db
	player.pitch_scale = randf_range(0.96, 1.05)
	player.play()


## Devuelve la posición global de la boca del cañón del arma 3D.
func _obtener_punta_arma() -> Vector3:
	if _muzzle_point and is_instance_valid(_muzzle_point):
		return _muzzle_point.global_position
	return global_position + Vector3(0.0, 1.35, 0.0) - global_transform.basis.z * 0.8


## Genera un breve destello/chispas en la boca del cañón al disparar.
func _emitir_particulas_disparo(raiz: Node, origen: Vector3, direccion: Vector3) -> void:
	var particulas := CPUParticles3D.new()
	particulas.one_shot = true
	particulas.explosiveness = 0.95
	particulas.amount = 7
	particulas.lifetime = 0.11
	particulas.direction = direccion
	particulas.spread = 22.0
	particulas.initial_velocity_min = 3.5
	particulas.initial_velocity_max = 8.5
	particulas.gravity = Vector3.ZERO
	particulas.scale_amount_min = 0.35
	particulas.scale_amount_max = 0.75

	var curva := Curve.new()
	curva.add_point(Vector2(0.0, 1.0))
	curva.add_point(Vector2(1.0, 0.0))
	particulas.scale_amount_curve = curva

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_texture = BULLET_TRAIL_TEXTURE
	mat.albedo_color = Color(1.0, 0.9, 0.45, 0.95)
	mat.vertex_color_use_as_albedo = true

	var malla := QuadMesh.new()
	malla.size = Vector2(0.14, 0.06)
	malla.material = mat
	particulas.mesh = malla

	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(1.0, 0.96, 0.65, 1.0),
		Color(1.0, 0.5, 0.1, 0.0),
	])
	particulas.color_ramp = grad

	raiz.add_child(particulas)
	particulas.global_position = origen
	particulas.emitting = true
	particulas.finished.connect(particulas.queue_free)


## Libera el disparo de ratón aunque se suelte encima de un botón de la interfaz.
func _input(event: InputEvent) -> void:
	if (
		event is InputEventMouseButton
		and event.button_index == MOUSE_BUTTON_LEFT
		and not event.pressed):
		_mouse_shoot_held = false


## Captura el clic izquierdo del ratón SOLO en escritorio (no en móvil ni en
## emulación táctil) y SOLO cuando ningún botón/panel de interfaz consumió el clic.
func _unhandled_input(event: InputEvent) -> void:
	if _is_touch_device:
		_mouse_shoot_held = false
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse_shoot_held = event.pressed


## Inicia una recarga si tiene el arma sacada, no hay una en curso y el
## cargador no está lleno.
func _iniciar_recarga() -> void:
	if not _weapon_equipped or _is_reloading or _current_ammo >= magazine_size:
		return

	_is_reloading = true
	_reload_timer = reload_time
	_restaurar_piezas_arma()
	if _spare_mag_node:
		_spare_mag_node.visible = true
	_play_reload_animation()
	if _reload_audio_player:
		_reload_audio_player.volume_db = reload_volume_db
		_reload_audio_player.play()
	ammo_changed.emit(_current_ammo, magazine_size, true)


## Avanza el temporizador de recarga y la completa al terminar.
func _actualizar_recarga(delta: float) -> void:
	if not _is_reloading:
		return

	_reload_timer = maxf(_reload_timer - delta, 0.0)
	if _reload_timer <= 0.0:
		_is_reloading = false
		_current_ammo = magazine_size
		if _animation_player and _animation_player.current_animation == RELOAD_ANIMATION:
			_restore_standing_pose()
		_restaurar_piezas_arma()
		ammo_changed.emit(_current_ammo, magazine_size, false)


## _physics_process() es un método virtual que el motor llama en cada paso de
## física (60 veces por segundo por defecto). Es el lugar correcto para mover
## cuerpos físicos, porque el movimiento queda sincronizado con las colisiones.
## "delta" son los segundos transcurridos desde el paso anterior; multiplicar
## por delta hace que el movimiento no dependa de los FPS.
func _physics_process(delta: float) -> void:
	# La invulnerabilidad y el margen de pared se agotan con el tiempo.
	_invulnerability_timer = maxf(_invulnerability_timer - delta, 0.0)
	_wall_coyote_timer = maxf(_wall_coyote_timer - delta, 0.0)

	# Temporizadores del arma: cadencia de disparo y recarga en curso.
	_fire_timer = maxf(_fire_timer - delta, 0.0)
	_actualizar_recarga(delta)

	# Mientras dura el ragdoll por golpe crítico no se puede mover ni disparar.
	if _ragdoll_timer > 0.0:
		_ragdoll_timer = maxf(_ragdoll_timer - delta, 0.0)
		_jump_requested = false
		_action_requested = false
		_toggle_weapon_requested = false
		if not is_on_floor():
			velocity.y -= _gravity * delta
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		move_and_slide()
		return

	# Sacar o guardar el arma (tecla Q / 1 en PC o botón táctil ARMA).
	var wants_toggle_weapon := (
		(InputMap.has_action(TOGGLE_WEAPON_ACTION)
			and Input.is_action_just_pressed(TOGGLE_WEAPON_ACTION))
		or _toggle_weapon_requested)
	_toggle_weapon_requested = false
	if wants_toggle_weapon:
		toggle_weapon()

	# La tecla R recarga manualmente. El botón táctil lo hace al quedarse sin
	# balas o con request_reload().
	if Input.is_action_just_pressed("reload"):
		_iniciar_recarga()

	# Lectura unificada de entradas de Salto, Acción contextual y Agacharse.
	# Las peticiones táctiles se consumen enseguida para no repetirse.
	var wants_jump := Input.is_action_just_pressed("jump") or _jump_requested
	var wants_action := (
		Input.is_action_just_pressed("wall_jump")
		or (InputMap.has_action("action") and Input.is_action_just_pressed("action"))
		or _action_requested)
	var wants_crouch := Input.is_action_pressed("crouch") or _touch_crouch
	_jump_requested = false
	_action_requested = false

	# =========================================================================
	# 0) TREPADO EN CURSO (MANTLING)
	# =========================================================================
	if _wall_state == WallState.MANTLING:
		_update_mantle(delta)
		_update_animation()
		return

	# =========================================================================
	# 1) AGACHARSE
	# =========================================================================
	# Se combinan el teclado (Ctrl) y el botón táctil. Mientras se mantiene
	# pulsado, el jugador se agacha; al soltarlo, se levanta si hay espacio.
	if wants_crouch and not _is_crouching:
		_set_crouching(true)
	elif not wants_crouch and _is_crouching and _can_stand():
		_set_crouching(false)

	# =========================================================================
	# 2) GRAVEDAD, SALTO, TREPAR Y WALL JUMP
	# =========================================================================
	# "Coyote time": al estar en el suelo se recarga el margen para saltar;
	# en el aire se va agotando. Permite saltar poco después de dejar el borde.
	if is_on_floor():
		_coyote_timer = coyote_time
		_wall_coyote_timer = 0.0
		_set_wall_state(WallState.NONE)
	else:
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)

	# "Jump buffer" y "Action buffer": recuerdan durante un instante la
	# pulsación por si el jugador toca suelo o pared justo en el siguiente paso.
	if wants_jump:
		_jump_buffer_timer = jump_buffer_time
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)

	if wants_action:
		_action_buffer_timer = jump_buffer_time
	else:
		_action_buffer_timer = maxf(_action_buffer_timer - delta, 0.0)

	var performed_wall_jump := false
	var on_wall_air := (
		not is_on_floor()
		and (_wall_state == WallState.WALL_SLIDE or is_on_wall() or _wall_coyote_timer > 0.0))

	if is_on_floor() and _action_buffer_timer > 0.0 and is_on_wall():
		# Desde el suelo pegado a una pared baja alcanzable, Acción intenta
		# subir directamente si hay espacio libre encima.
		var floor_wall_normal := _get_horizontal_wall_normal()
		if floor_wall_normal.length_squared() > 0.001 and _try_mantle_from_wall(floor_wall_normal):
			_action_buffer_timer = 0.0
			_update_mantle(delta)
			_update_animation()
			return

	if on_wall_air and (_action_buffer_timer > 0.0 or _jump_buffer_timer > 0.0):
		# En el aire contra una pared: SOLO al oprimir Acción o Salto intenta
		# subir si hay borde libre encima; si no puede subir, hace wall jump.
		var active_normal := _get_horizontal_wall_normal()
		if active_normal.length_squared() < 0.001:
			active_normal = _wall_normal

		if active_normal.length_squared() > 0.001 and _try_mantle_from_wall(active_normal):
			_action_buffer_timer = 0.0
			_jump_buffer_timer = 0.0
			_update_mantle(delta)
			_update_animation()
			return

		_perform_wall_jump(active_normal)
		_set_wall_state(WallState.NONE)
		_wall_coyote_timer = 0.0
		_action_buffer_timer = 0.0
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		performed_wall_jump = true
	elif is_on_floor():
		# Salto normal desde el suelo.
		if _jump_buffer_timer > 0.0:
			velocity.y = jump_velocity
			_jump_buffer_timer = 0.0
			_coyote_timer = 0.0
	elif _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		# Salto dentro del margen de coyote time tras dejar una plataforma.
		velocity.y = jump_velocity
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
	else:
		# Gravedad normal en el aire.
		velocity.y -= _gravity * delta

		# Deslizamiento por pared: frena ligeramente la caída mientras se toca
		# una pared sin colgarse automáticamente.
		if _wall_state == WallState.WALL_SLIDE and velocity.y < 0.0:
			velocity.y = maxf(velocity.y, -wall_slide_speed)

	# =========================================================================
	# 3) DIRECCIÓN DEL MOVIMIENTO
	# =========================================================================
	# Input.get_vector() combina cuatro acciones en un Vector2:
	#   x = move_right - move_left  (positivo a la derecha)
	#   y = move_back  - move_forward (positivo hacia atrás; adelante es -1)
	# El resultado ya viene normalizado (longitud máxima 1), así que las
	# diagonales no son más rápidas que las direcciones rectas.
	var input_direction := Input.get_vector(
		"move_left", "move_right", "move_forward", "move_back")

	# get_viewport().get_camera_3d() devuelve la Camera3D activa en el viewport,
	# es decir, la cámara desde la que el jugador está viendo la escena.
	var camera := get_viewport().get_camera_3d()

	# Vector de dirección en el mundo; empieza en cero.
	var direction := Vector3.ZERO

	if camera:
		# camera.global_transform.basis es la orientación de la cámara en el
		# mundo. Al multiplicarla por el Vector2 convertido a Vector3 se obtiene
		# una dirección relativa a lo que ve el jugador: W siempre va hacia
		# delante en la pantalla, aunque la cámara esté girada.
		direction = camera.global_transform.basis * Vector3(
			input_direction.x, 0.0, input_direction.y)
	else:
		# Respaldo por si todavía no hay ninguna cámara activa: se usa la
		# orientación del propio cuerpo.
		direction = global_transform.basis * Vector3(
			input_direction.x, 0.0, input_direction.y)

	# Se descarta la componente vertical para que mirar arriba o abajo con la
	# cámara no haga que el personaje se mueva hacia el cielo o el suelo.
	direction.y = 0.0

	# Si hay dirección de entrada (longitud mayor que 0) se normaliza para
	# obtener un vector de longitud exactamente 1.
	if direction.length_squared() > 0.0:
		direction = direction.normalized()

		# Giro del cuerpo hacia la dirección de avance.
		# En Godot el "frente" de un Node3D es el eje -Z. Por eso se usa
		# atan2(-x, -z): convierte el vector de dirección en un ángulo Y.
		var target_yaw := atan2(-direction.x, -direction.z)

		# lerp_angle() interpola entre el ángulo actual y el objetivo.
		# El peso (1 - exp(-turn_speed * delta)) produce un giro suave que no
		# depende de los FPS: con valores altos de turn_speed gira más rápido.
		rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-turn_speed * delta))

	# =========================================================================
	# 4) VELOCIDAD HORIZONTAL
	# =========================================================================
	# Velocidad base ajustada según el modo de arma: sin arma es más rápido
	# (unarmed_speed_multiplier) y con el arma sacada es un poco más lento
	# (armed_speed_multiplier).
	var weapon_speed_factor := (
		armed_speed_multiplier if _weapon_equipped else unarmed_speed_multiplier)
	var current_speed := speed * weapon_speed_factor

	# Agachado se reduce la velocidad y no se puede correr. Si no está
	# agachado, Shift o el botón CORRER multiplican la velocidad.
	if _is_crouching:
		current_speed *= crouch_speed_multiplier
	elif Input.is_action_pressed("sprint") or _touch_sprint:
		current_speed *= sprint_multiplier

	# Vector de velocidad al que se quiere llegar: dirección * velocidad.
	var target_velocity := direction * current_speed

	# En el suelo se usa la aceleración normal; en el aire, la reducida.
	# El operador ternario "a if condición else b" elige entre los dos valores.
	var current_acceleration := acceleration if is_on_floor() else air_acceleration

	# move_toward() acerca un valor a otro sin pasarse, como máximo la cantidad
	# indicada. Así la velocidad cambia de forma progresiva (aceleración) y
	# también se detiene suavemente al soltar las teclas (desaceleración).
	# Solo se modifican X y Z si no se acaba de disparar un wall jump en este
	# mismo paso de física (para no recortar el impulso inicial hacia fuera).
	if not performed_wall_jump:
		velocity.x = move_toward(velocity.x, target_velocity.x, current_acceleration * delta)
		velocity.z = move_toward(velocity.z, target_velocity.z, current_acceleration * delta)

	# move_and_slide() aplica "velocity" al cuerpo teniendo en cuenta las
	# colisiones del escenario y deslizando por las superficies. Además
	# actualiza internamente el estado de suelo (is_on_floor()) y pared (is_on_wall()).
	move_and_slide()

	# =========================================================================
	# 4.5) DETECCIÓN DE CONTACTO CON PARED EN EL AIRE
	# =========================================================================
	_update_wall_interaction_state()

	# =========================================================================
	# 5) REAPARICIÓN SI SE CAE DEL MAPA
	# =========================================================================
	# Si la coordenada Y del jugador está por debajo del límite, reaparece en
	# el punto inicial y recupera la vida.
	if global_position.y < respawn_height:
		_respawn()

	# =========================================================================
	# 6) DISPARO
	# =========================================================================
	# Solo se dispara con el arma equipada. En móvil/táctil únicamente dispara
	# el botón DISPARAR (_touch_shoot) o la tecla F, nunca al tocar la pantalla.
	var wants_shoot := (
		_touch_shoot
		or Input.is_physical_key_pressed(KEY_F)
		or (not _is_touch_device and _mouse_shoot_held))
	if _weapon_equipped and wants_shoot:
		_intentar_disparar()

	# =========================================================================
	# 7) ANIMACIÓN DEL MODELO
	# =========================================================================
	_update_animation()


## Cambia entre agachado y de pie. Ajusta la altura de la cápsula de colisión
## y reproduce la animación de agacharse si el modelo la trae. Si no existe,
## comprime verticalmente el modelo como respaldo.
func _set_crouching(crouching: bool) -> void:
	_is_crouching = crouching

	if _capsule and _collision_shape:
		_capsule.height = crouch_height if crouching else _stand_height
		_collision_shape.position.y = _crouch_shape_y if crouching else _stand_shape_y

	if _has_crouch_animation and _animation_player:
		if crouching:
			# La animación es de una sola vez: al terminar se queda en la
			# última pose, que es la de agachado.
			_animation_player.speed_scale = 1.0
			_animation_player.play(CROUCH_ANIMATION)
		else:
			# Al levantarse hay que restaurar primero la pose base. Algunas
			# pistas de la animación de agacharse (por ejemplo la rotación del
			# pecho) no existen en la de caminar, y sin este RESET se quedarían
			# con la pose agachada.
			if _animation_player.has_animation("RESET"):
				_animation_player.play("RESET")
				_animation_player.seek(0.0, true)

			# Después se coloca el primer fotograma de la animación de caminar,
			# que es la pose de pie. _update_animation() la reanudará si el
			# jugador está andando.
			if _animation_player.has_animation(WALK_ANIMATION):
				_animation_player.play(WALK_ANIMATION)
				_animation_player.seek(0.0, true)
				_animation_player.pause()
			else:
				_animation_player.stop()
	elif _model and _stand_height > 0.0:
		# Se usa la proporción entre la altura agachada y la altura de pie.
		# Así el modelo queda aplastado de forma coherente con la cápsula.
		_model.scale.y = crouch_height / _stand_height if crouching else 1.0


## Comprueba si hay sitio para levantarse. Lanza una forma con la cápsula de
## pie desde la posición actual; si no golpea nada, se puede dejar de agachar.
func _can_stand() -> bool:
	if _capsule == null:
		return true

	# Se deja un pequeño margen para no chocar con el propio suelo.
	var margin := 0.05
	var standing_capsule := CapsuleShape3D.new()
	standing_capsule.radius = _capsule.radius
	standing_capsule.height = maxf(_stand_height - margin, standing_capsule.radius * 2.0)

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = standing_capsule
	query.collision_mask = collision_mask
	var exclude: Array[RID] = [get_rid()]
	query.exclude = exclude
	query.transform = Transform3D(
		global_transform.basis,
		global_position + Vector3.UP * (_stand_shape_y + margin * 0.5))

	var hits := get_world_3d().direct_space_state.intersect_shape(query, 1)
	return hits.is_empty()


## Aplica el impulso del wall jump usando una normal horizontal de pared.
## Si no se pasa una normal válida, se usa get_wall_normal().
func _perform_wall_jump(preferred_normal: Vector3 = Vector3.ZERO) -> void:
	var wall_normal := preferred_normal
	wall_normal.y = 0.0

	if wall_normal.length_squared() < 0.001:
		wall_normal = get_wall_normal()
		wall_normal.y = 0.0

	# Respaldo por si la normal no es horizontal (esquinas o rampas).
	if wall_normal.length_squared() < 0.001:
		wall_normal = -global_transform.basis.z
	wall_normal = wall_normal.normalized()

	# Empuje horizontal hacia fuera de la pared + impulso vertical.
	velocity.x = wall_normal.x * wall_jump_push
	velocity.z = wall_normal.z * wall_jump_push
	velocity.y = wall_jump_velocity

	# El personaje mira en la dirección en la que sale despedido.
	rotation.y = atan2(-wall_normal.x, -wall_normal.z)


# -----------------------------------------------------------------------------
# DETECCIÓN DE PARED Y TREPADO (MANTLE) BAJO DEMANDA
# -----------------------------------------------------------------------------

## Actualiza el estado de pared y avisa mediante señal solo si cambió.
func _set_wall_state(new_state: WallState) -> void:
	if _wall_state == new_state:
		return
	_wall_state = new_state
	wall_state_changed.emit(int(new_state))


## Limpia el estado de pared/trepado (por ejemplo al recibir daño o reaparecer).
func _reset_wall_state() -> void:
	_set_wall_state(WallState.NONE)
	_wall_normal = Vector3.ZERO
	_wall_coyote_timer = 0.0
	_action_buffer_timer = 0.0
	_mantle_progress = 0.0


## Tras move_and_slide(), registra si el jugador está tocando una pared en el
## aire (WALL_SLIDE) sin colgarse automáticamente de ningún borde.
func _update_wall_interaction_state() -> void:
	if is_on_floor():
		_set_wall_state(WallState.NONE)
		_wall_coyote_timer = 0.0
		return

	var horizontal_normal := _get_horizontal_wall_normal()
	if horizontal_normal.length_squared() < 0.001:
		if _wall_state == WallState.WALL_SLIDE:
			_set_wall_state(WallState.NONE)
		return

	_wall_normal = horizontal_normal
	_wall_coyote_timer = wall_coyote_time
	_set_wall_state(WallState.WALL_SLIDE)


## Devuelve la normal horizontal de la pared actual (o Vector3.ZERO si no es
## una pared suficientemente vertical).
func _get_horizontal_wall_normal() -> Vector3:
	if not is_on_wall():
		return Vector3.ZERO
	var raw_normal := get_wall_normal()
	var horizontal_normal := Vector3(raw_normal.x, 0.0, raw_normal.z)
	if absf(raw_normal.y) > 0.35 or horizontal_normal.length_squared() < 0.001:
		return Vector3.ZERO
	return horizontal_normal.normalized()


## Evalúa si hay un borde trepable frente a la pared tocada. Devuelve un
## diccionario con "valid" = true, "normal" y "stand_pos".
func _detect_ledge(wall_normal: Vector3, min_height_ratio: float) -> Dictionary:
	var space_state := get_world_3d().direct_space_state
	var exclude: Array[RID] = [get_rid()]
	var into_wall := -wall_normal
	var radius := _capsule.radius if _capsule else 0.5
	var full_height := _stand_height if _stand_height > 0.0 else 2.2

	# 1) Rayo a altura del pecho/cintura: confirma la pared justo delante.
	var wall_ray_from := global_position + Vector3.UP * (full_height * 0.50)
	var wall_ray_to := wall_ray_from + into_wall * (radius + ledge_probe_distance)
	var wall_query := PhysicsRayQueryParameters3D.create(wall_ray_from, wall_ray_to, collision_mask)
	wall_query.exclude = exclude
	var wall_hit := space_state.intersect_ray(wall_query)
	if wall_hit.is_empty():
		return {"valid": false}

	var hit_normal: Vector3 = wall_hit["normal"]
	if absf(hit_normal.y) > 0.35:
		return {"valid": false}
	var clean_normal := Vector3(hit_normal.x, 0.0, hit_normal.z).normalized()
	if clean_normal.length_squared() < 0.001:
		clean_normal = wall_normal
	into_wall = -clean_normal

	# 2) Rayo por encima de la cabeza: si golpea algo, es una pared alta (NO borde).
	var head_y := global_position.y + full_height + 0.10
	var head_ray_from := Vector3(global_position.x, head_y, global_position.z)
	var head_ray_to := head_ray_from + into_wall * (radius + ledge_probe_distance + ledge_surface_inset)
	var head_query := PhysicsRayQueryParameters3D.create(head_ray_from, head_ray_to, collision_mask)
	head_query.exclude = exclude
	if not space_state.intersect_ray(head_query).is_empty():
		return {"valid": false}

	# 3) Rayo descendente sobre el borde para hallar la altura exacta de la plataforma.
	var wall_hit_pos: Vector3 = wall_hit["position"]
	var top_probe_xz := Vector3(wall_hit_pos.x, 0.0, wall_hit_pos.z) + into_wall * ledge_surface_inset
	var top_from := Vector3(top_probe_xz.x, head_y + 0.10, top_probe_xz.z)
	var top_to := Vector3(top_probe_xz.x, global_position.y + full_height * (min_height_ratio * 0.8), top_probe_xz.z)
	var top_query := PhysicsRayQueryParameters3D.create(top_from, top_to, collision_mask)
	top_query.exclude = exclude
	var top_hit := space_state.intersect_ray(top_query)
	if top_hit.is_empty():
		return {"valid": false}

	var top_normal: Vector3 = top_hit["normal"]
	if top_normal.y < 0.7:
		return {"valid": false}

	var ledge_top_y: float = (top_hit["position"] as Vector3).y
	var relative_top := ledge_top_y - global_position.y
	if relative_top < full_height * min_height_ratio or relative_top > full_height + 0.20:
		return {"valid": false}

	# 4) Comprueba que el jugador quepa de pie encima de la plataforma al trepar.
	var stand_pos := Vector3(
		wall_hit_pos.x + into_wall.x * (radius + 0.14),
		ledge_top_y + 0.02,
		wall_hit_pos.z + into_wall.z * (radius + 0.14))
	if not _has_standing_space_at(stand_pos):
		return {"valid": false}

	return {
		"valid": true,
		"normal": clean_normal,
		"stand_pos": stand_pos,
	}


## Intenta subir directamente a la pared actual cuando el jugador pulsa Salto
## o Acción. Devuelve true si había un borde alcanzable y empezó a trepar.
func _try_mantle_from_wall(wall_normal: Vector3) -> bool:
	var ledge := _detect_ledge(wall_normal, 0.25)
	if not bool(ledge.get("valid", false)):
		return false

	var clean_normal: Vector3 = ledge["normal"]
	var into_wall := -clean_normal
	_wall_normal = clean_normal
	rotation.y = atan2(-into_wall.x, -into_wall.z)
	_start_mantle(ledge["stand_pos"])
	return true


## Comprueba si la cápsula de pie cabe en una posición destino del mundo.
func _has_standing_space_at(foot_position: Vector3) -> bool:
	if _capsule == null:
		return true

	var margin := 0.08
	var test_capsule := CapsuleShape3D.new()
	test_capsule.radius = maxf(_capsule.radius * 0.9, 0.1)
	test_capsule.height = maxf(_stand_height - margin, test_capsule.radius * 2.0 + 0.01)

	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = test_capsule
	query.collision_mask = collision_mask
	var exclude: Array[RID] = [get_rid()]
	query.exclude = exclude
	query.transform = Transform3D(
		Basis.IDENTITY,
		foot_position + Vector3.UP * (_stand_shape_y + margin * 0.5))

	var hits := get_world_3d().direct_space_state.intersect_shape(query, 1)
	return hits.is_empty()


## Inicia el trepado (mantle) hacia la parte superior de la plataforma.
func _start_mantle(target_pos: Vector3) -> void:
	if _is_crouching:
		_set_crouching(false)

	_mantle_start_pos = global_position
	_mantle_target_pos = target_pos
	_mantle_progress = 0.0
	velocity = Vector3.ZERO
	_jump_buffer_timer = 0.0
	_action_buffer_timer = 0.0
	_coyote_timer = 0.0
	_wall_coyote_timer = 0.0
	_set_wall_state(WallState.MANTLING)


## Avanza el trepado en dos fases suaves: primero sube verticalmente para librar
## la arista y después avanza hacia encima de la plataforma (sin impulso atrás).
func _update_mantle(delta: float) -> void:
	_mantle_progress = minf(_mantle_progress + delta / maxf(mantle_duration, 0.01), 1.0)
	var mid_pos := Vector3(
		_mantle_start_pos.x,
		_mantle_target_pos.y + 0.05,
		_mantle_start_pos.z)

	const VERTICAL_PHASE := 0.55
	if _mantle_progress < VERTICAL_PHASE:
		var t := smoothstep(0.0, 1.0, _mantle_progress / VERTICAL_PHASE)
		global_position = _mantle_start_pos.lerp(mid_pos, t)
	else:
		var t := smoothstep(0.0, 1.0, (_mantle_progress - VERTICAL_PHASE) / (1.0 - VERTICAL_PHASE))
		global_position = mid_pos.lerp(_mantle_target_pos, t)

	velocity = Vector3.ZERO

	if _mantle_progress >= 1.0:
		global_position = _mantle_target_pos
		_set_wall_state(WallState.NONE)


## Reproduce la animación que corresponda: caminar agachado mientras el
## jugador se desplaza agachado, la pose de agachado cuando está quieto, o la
## de caminar normal cuando está de pie. Ajusta la velocidad de la animación
## al movimiento real del jugador.
func _update_animation() -> void:
	if _animation_player == null:
		return

	# Mientras está trepando se pausa la caminata.
	if _wall_state == WallState.MANTLING:
		if _animation_player.is_playing():
			_animation_player.pause()
		return

	# Mientras está recargando el arma, la animación de recarga tiene prioridad.
	if _is_reloading and _has_reload_animation:
		if _animation_player.current_animation != RELOAD_ANIMATION:
			_play_reload_animation()
		return

	# Velocidad horizontal real (sin contar la caída/salto).
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()

	# Mientras está agachado, la animación de agacharse tiene prioridad.
	if _is_crouching and _has_crouch_animation:
		var is_crouch_walking := (
			is_on_floor()
			and horizontal_speed > animation_speed_threshold
			and _has_crouch_walk_animation)

		if is_crouch_walking:
			# Ciclo de caminar agachado, en bucle mientras se desplaza.
			if _animation_player.current_animation != CROUCH_WALK_ANIMATION:
				_animation_player.play(CROUCH_WALK_ANIMATION)
			elif not _animation_player.is_playing():
				_animation_player.play()

			# La velocidad base agachado es speed * crouch_speed_multiplier.
			# Así el ciclo va acompasado con el movimiento real.
			var crouch_base_speed := maxf(speed * crouch_speed_multiplier, 0.01)
			_animation_player.speed_scale = clampf(
				horizontal_speed / crouch_base_speed, 0.5, 1.6)
			return

		# Si se detiene tras haber caminado agachado, se vuelve a la pose
		# agachada quieta (último fotograma de la animación de agacharse).
		if _animation_player.current_animation == CROUCH_WALK_ANIMATION:
			_show_crouch_pose()
		return

	var is_walking := is_on_floor() and horizontal_speed > animation_speed_threshold

	if is_walking:
		var is_sprinting := Input.is_action_pressed("sprint") or _touch_sprint
		if is_sprinting and _has_run_animation:
			# Al empezar a correr reproduce la entrada (0.0 -> 0.24 s) y al
			# llegar a la pose inclinada pasa al ciclo continuo sin enderezarse.
			if _has_run_loop_animation:
				if _animation_player.current_animation == RUN_LOOP_ANIMATION:
					if not _animation_player.is_playing():
						_animation_player.play()
				elif _animation_player.current_animation == RUN_ANIMATION:
					if _animation_player.current_animation_position >= RUN_LOOP_START:
						_animation_player.play(RUN_LOOP_ANIMATION)
						_animation_player.seek(0.0, true)
					elif not _animation_player.is_playing():
						_animation_player.play()
				else:
					_animation_player.play(RUN_ANIMATION)
					_animation_player.seek(0.0, true)
			else:
				if _animation_player.current_animation != RUN_ANIMATION:
					_animation_player.play(RUN_ANIMATION)
				elif not _animation_player.is_playing():
					_animation_player.play()

			var run_base_speed := maxf(speed * sprint_multiplier, 0.01)
			_animation_player.speed_scale = clampf(
				horizontal_speed / run_base_speed, 0.75, 1.6)
		else:
			# Si aún no es la animación actual, se inicia. Si estaba pausada,
			# play() sin argumentos la reanuda desde el fotograma donde quedó.
			if _animation_player.current_animation != WALK_ANIMATION:
				_animation_player.play(WALK_ANIMATION)
			elif not _animation_player.is_playing():
				_animation_player.play()

			# La animación se acelera con la velocidad real: sin arma es más
			# ágil; con arma se acompaña el paso más pausado.
			var max_walk_scale := maxf(unarmed_speed_multiplier, 1.0) * sprint_multiplier + 0.2
			_animation_player.speed_scale = clampf(
				horizontal_speed / speed, 0.5, max_walk_scale)
	elif _weapon_equipped and _has_hold_weapon_animation:
		# Quieto con el arma sacada: muestra la pose sosteniendo el arma.
		if _animation_player.current_animation != HOLD_WEAPON_ANIMATION:
			_show_hold_weapon_pose()
	else:
		# Quieto sin arma (o en el aire): si venía de sostener el arma o correr,
		# vuelve a la pose relajada de pie; si caminaba, simplemente pausa.
		if (
			_animation_player.current_animation == HOLD_WEAPON_ANIMATION
			or _animation_player.current_animation == RUN_ANIMATION
			or _animation_player.current_animation == RUN_LOOP_ANIMATION):
			_restore_standing_pose()
		elif _animation_player.is_playing():
			_animation_player.pause()


## Registra por defecto la acción "toggle_weapon" con las teclas Q y 1 si no
## está definida todavía en el InputMap del proyecto.
func _ensure_toggle_weapon_action() -> void:
	if InputMap.has_action(TOGGLE_WEAPON_ACTION):
		return

	InputMap.add_action(TOGGLE_WEAPON_ACTION)
	for physical_key in [KEY_Q, KEY_1]:
		var key_event := InputEventKey.new()
		key_event.physical_keycode = physical_key
		InputMap.action_add_event(TOGGLE_WEAPON_ACTION, key_event)


## Aplica el estado visual, de disparo/recarga y de pose al sacar o guardar el arma.
func _apply_weapon_state() -> void:
	if _weapon_node:
		_weapon_node.visible = _weapon_equipped

	if not _weapon_equipped:
		_touch_shoot = false
		_mouse_shoot_held = false
		if _is_reloading:
			_is_reloading = false
			_reload_timer = 0.0
			ammo_changed.emit(_current_ammo, magazine_size, false)
		if not _is_crouching:
			_restore_standing_pose()
	elif not _is_crouching and _has_hold_weapon_animation:
		var horizontal_speed := Vector2(velocity.x, velocity.z).length()
		if horizontal_speed <= animation_speed_threshold:
			_show_hold_weapon_pose()

	_restaurar_piezas_arma()
	weapon_equipped_changed.emit(_weapon_equipped)


## Restaura las piezas móviles del arma (cargador principal, casquete y
## cargador de repuesto) a su posición de reposo y visibilidad correcta.
func _restaurar_piezas_arma() -> void:
	if _weapon_mag_node:
		_weapon_mag_node.transform = _weapon_mag_rest_transform
		_weapon_mag_node.visible = _weapon_equipped
	if _weapon_bolt_node:
		_weapon_bolt_node.transform = _weapon_bolt_rest_transform
	if _spare_mag_node:
		_spare_mag_node.transform = _spare_mag_rest_transform
		_spare_mag_node.visible = false


## Construye una sub-animación en bucle ping-pong con el tramo inclinado de
## "correr" (RUN_LOOP_START..RUN_LOOP_END) para que no se enderece al repetir.
func _crear_ciclo_correr(run_anim: Animation) -> bool:
	if _animation_player == null or run_anim == null:
		return false
	if RUN_LOOP_END <= RUN_LOOP_START:
		return false

	var lib := _animation_player.get_animation_library("")
	if lib == null:
		return false
	if lib.has_animation(RUN_LOOP_ANIMATION):
		return true

	var loop_len := RUN_LOOP_END - RUN_LOOP_START
	var ciclo := Animation.new()
	ciclo.length = loop_len
	ciclo.loop_mode = Animation.LOOP_PINGPONG

	for i in range(run_anim.get_track_count()):
		if run_anim.track_get_type(i) != Animation.TYPE_VALUE:
			continue
		var dst := ciclo.add_track(Animation.TYPE_VALUE)
		ciclo.track_set_path(dst, run_anim.track_get_path(i))
		ciclo.track_set_interpolation_type(dst, run_anim.track_get_interpolation_type(i))
		ciclo.track_set_interpolation_loop_wrap(dst, true)
		ciclo.value_track_set_update_mode(dst, run_anim.value_track_get_update_mode(i))

		# Extremo inicial exacto (t = 0.0 corresponde a RUN_LOOP_START).
		ciclo.track_insert_key(dst, 0.0, run_anim.value_track_interpolate(i, RUN_LOOP_START))

		# Claves intermedias dentro del tramo inclinado.
		for k in range(run_anim.track_get_key_count(i)):
			var t := run_anim.track_get_key_time(i, k)
			if t > RUN_LOOP_START + 0.0005 and t < RUN_LOOP_END - 0.0005:
				ciclo.track_insert_key(dst, t - RUN_LOOP_START, run_anim.track_get_key_value(i, k))

		# Extremo final exacto (t = loop_len corresponde a RUN_LOOP_END).
		ciclo.track_insert_key(dst, loop_len, run_anim.value_track_interpolate(i, RUN_LOOP_END))

	return lib.add_animation(RUN_LOOP_ANIMATION, ciclo) == OK


## Reproduce la animación de recarga sincronizada con reload_time.
func _play_reload_animation() -> void:
	if _animation_player == null or not _has_reload_animation:
		return

	var reload_anim := _animation_player.get_animation(RELOAD_ANIMATION)
	if reload_anim and reload_anim.length > 0.0 and reload_time > 0.0:
		_animation_player.speed_scale = reload_anim.length / reload_time
	else:
		_animation_player.speed_scale = 1.0
	_animation_player.play(RELOAD_ANIMATION)
	_animation_player.seek(0.0, true)


## Restaura la pose base de pie (brazos relajados) antes de pasar al modo sin arma.
func _restore_standing_pose() -> void:
	if _animation_player == null:
		return

	if _animation_player.has_animation("RESET"):
		_animation_player.play("RESET")
		_animation_player.seek(0.0, true)

	if _animation_player.has_animation(WALK_ANIMATION):
		_animation_player.play(WALK_ANIMATION)
		_animation_player.seek(0.0, true)
		_animation_player.pause()
	else:
		_animation_player.stop()


## Coloca el modelo en la pose de sostener el arma equipada.
func _show_hold_weapon_pose() -> void:
	if _animation_player == null or not _has_hold_weapon_animation:
		return

	_animation_player.speed_scale = 1.0
	_animation_player.play(HOLD_WEAPON_ANIMATION)
	_animation_player.seek(0.0, true)
	_animation_player.pause()


## Coloca el modelo en la pose agachada quieta. Se usa al dejar de caminar
## agachado: lleva la animación de agacharse a su último fotograma y la pausa,
## en lugar de reproducirla otra vez desde el principio.
func _show_crouch_pose() -> void:
	if _animation_player == null or not _has_crouch_animation:
		return

	var crouch := _animation_player.get_animation(CROUCH_ANIMATION)
	if crouch == null:
		return

	_animation_player.speed_scale = 1.0
	_animation_player.play(CROUCH_ANIMATION)
	_animation_player.seek(crouch.length, true)
	_animation_player.pause()

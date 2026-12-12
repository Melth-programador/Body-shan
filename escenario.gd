# =============================================================================
# escenario.gd - Escenario principal de body-shan
# =============================================================================
# Este script se adjunta al nodo raíz de "escenario.tscn".
#
# QUÉ HACE:
# - Controla la meta del nivel: cuando el jugador llega a la torre del norte,
#   muestra el mensaje "¡META ALCANZADA!" con un fundido.
# - Muestra un objetivo breve al empezar y un aviso al encontrar el secreto
#   del laberinto.
# - Actualiza el marcador de vida y muestra un destello rojo al recibir daño.
# - Permite volver al menú de inicio con el botón MENÚ (o Escape).
#
# El resto del comportamiento (movimiento, cámara, salto, carrera, agacharse,
# wall jump, vida y enemigos) lo aportan personaje.gd, camara.gd,
# mobile_controls.gd y enemigo.gd, igual que en el mapa original.
# =============================================================================

extends Node3D


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Escena del menú de inicio a la que se vuelve con el botón MENÚ.
@export_file("*.tscn") var escena_menu: String = "res://menu_inicio.tscn"


# -----------------------------------------------------------------------------
# NODOS DE LA ESCENA
# -----------------------------------------------------------------------------

@onready var _mensaje: Control = $Interfaz/Mensaje
@onready var _meta: Area3D = $Meta
@onready var _boton_menu: Button = $Interfaz/BotonMenu
@onready var _objetivo: Label = $Interfaz/Objetivo
@onready var _aviso_secreto: Label = $Interfaz/AvisoSecreto
@onready var _secreto: Area3D = $Secreto
@onready var _vida: Label = $Interfaz/Vida
@onready var _dano_flash: ColorRect = $Interfaz/DanoFlash
@onready var _municion: Label = $Interfaz/Municion
@onready var _mira: Control = $Interfaz/Mira


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS
# -----------------------------------------------------------------------------

## Evita mostrar el mensaje más de una vez.
var _meta_alcanzada: bool = false

## Evita mostrar el aviso del secreto más de una vez.
var _secreto_encontrado: bool = false

## Evita pedir el cambio de escena más de una vez.
var _saliendo: bool = false

## Vida mostrada en el fotograma anterior, para detectar cuándo baja.
var _vida_anterior: int = -1

## Último estado conocido del arma y la munición para mantener el HUD al día.
var _arma_equipada: bool = false
var _balas_actuales: int = 0
var _balas_maximas: int = 0
var _recargando_arma: bool = false


# -----------------------------------------------------------------------------
# MÉTODOS DEL CICLO DE VIDA
# -----------------------------------------------------------------------------

func _ready() -> void:
	# El mensaje empieza oculto y transparente.
	_mensaje.visible = false
	_mensaje.modulate.a = 0.0

	# Area3D emite body_entered cuando un cuerpo físico entra en su volumen.
	_meta.body_entered.connect(_on_meta_body_entered)
	_secreto.body_entered.connect(_on_secreto_body_entered)

	# Botón para volver al menú de inicio.
	_boton_menu.pressed.connect(_volver_al_menu)

	# La interfaz de vida escucha al jugador. Se usa connect() por nombre de
	# señal para no acoplar este script al tipo concreto de personaje.
	var jugador := get_tree().get_first_node_in_group("player")
	if jugador:
		if jugador.has_signal("health_changed"):
			jugador.connect("health_changed", _actualizar_vida)
		_actualizar_vida(
			int(jugador.call("get_health")),
			int(jugador.call("get_max_health")))

		# Marcador de munición y estado del arma. Se conectan por señal para no
		# acoplar este script al tipo concreto del jugador.
		if jugador.has_signal("ammo_changed"):
			jugador.connect("ammo_changed", _actualizar_municion)
		if jugador.has_signal("weapon_equipped_changed"):
			jugador.connect("weapon_equipped_changed", _actualizar_modo_arma)

		if jugador.has_method("is_weapon_equipped"):
			_arma_equipada = bool(jugador.call("is_weapon_equipped"))
		else:
			_arma_equipada = true

		if jugador.has_method("get_ammo"):
			_balas_actuales = int(jugador.call("get_ammo"))
			_balas_maximas = int(jugador.call("get_magazine_size"))
			_recargando_arma = bool(jugador.call("is_reloading"))

		_actualizar_modo_arma(_arma_equipada)

	# El objetivo se muestra unos segundos y luego se desvanece solo.
	_objetivo.modulate.a = 1.0
	var tween_objetivo := create_tween()
	tween_objetivo.tween_interval(5.0)
	tween_objetivo.tween_property(_objetivo, "modulate:a", 0.0, 1.0)


# -----------------------------------------------------------------------------
# VIDA DEL JUGADOR
# -----------------------------------------------------------------------------

## Actualiza el marcador de vida. Se pone rojo intenso cuando queda poca.
func _actualizar_vida(actual: int, maxima: int) -> void:
	_vida.text = "VIDA  %d/%d" % [actual, maxima]

	if actual <= 1:
		_vida.modulate = Color(1.0, 0.35, 0.3, 1.0)
	else:
		_vida.modulate = Color(1.0, 1.0, 1.0, 1.0)

	# Si la vida ha bajado, se muestra un destello rojo en pantalla.
	if _vida_anterior >= 0 and actual < _vida_anterior:
		_mostrar_destello_dano()
	_vida_anterior = actual


## Actualiza el marcador de munición. Muestra el estado de recarga cuando toca.
func _actualizar_municion(actual: int, maxima: int, recargando: bool) -> void:
	_balas_actuales = actual
	_balas_maximas = maxima
	_recargando_arma = recargando

	if not _arma_equipada:
		_municion.text = "SIN ARMA  [Q]"
		_municion.modulate = Color(0.82, 0.92, 1.0, 0.9)
		return

	if recargando:
		_municion.text = "RECARGANDO..."
		_municion.modulate = Color(1.0, 0.75, 0.3, 1.0)
	else:
		_municion.text = "BALAS  %d/%d" % [actual, maxima]
		if actual <= 1:
			_municion.modulate = Color(1.0, 0.35, 0.3, 1.0)
		else:
			_municion.modulate = Color(1.0, 1.0, 1.0, 1.0)


## Muestra u oculta la mira y actualiza el indicador superior según si el
## jugador está en modo sin arma o con el arma equipada.
func _actualizar_modo_arma(equipada: bool) -> void:
	_arma_equipada = equipada
	if _mira:
		_mira.visible = equipada
	_actualizar_municion(_balas_actuales, _balas_maximas, _recargando_arma)


## Destello rojo breve para avisar de que el jugador ha recibido daño.
func _mostrar_destello_dano() -> void:
	_dano_flash.visible = true
	_dano_flash.color.a = 0.35

	var tween := create_tween()
	tween.tween_property(_dano_flash, "color:a", 0.0, 0.45)
	tween.tween_callback(func() -> void: _dano_flash.visible = false)


# -----------------------------------------------------------------------------
# OBJETIVO Y SECRETO
# -----------------------------------------------------------------------------

## Muestra un aviso breve al entrar en el nicho secreto del laberinto.
func _on_secreto_body_entered(cuerpo: Node3D) -> void:
	if _secreto_encontrado or not cuerpo.is_in_group("player"):
		return

	_secreto_encontrado = true
	_aviso_secreto.visible = true
	_aviso_secreto.modulate.a = 0.0

	# Fundido de entrada, pausa y fundido de salida del aviso.
	var tween := create_tween()
	tween.tween_property(_aviso_secreto, "modulate:a", 1.0, 0.35)
	tween.tween_interval(2.5)
	tween.tween_property(_aviso_secreto, "modulate:a", 0.0, 0.8)
	tween.tween_callback(_ocultar_aviso_secreto)


## Oculta el aviso cuando termina su fundido de salida.
func _ocultar_aviso_secreto() -> void:
	_aviso_secreto.visible = false


# -----------------------------------------------------------------------------
# META
# -----------------------------------------------------------------------------

## Se ejecuta al entrar un cuerpo en el área de la torre. Solo reacciona al
## jugador (grupo "player") y solo la primera vez.
func _on_meta_body_entered(cuerpo: Node3D) -> void:
	if _meta_alcanzada or not cuerpo.is_in_group("player"):
		return

	_meta_alcanzada = true
	_mensaje.visible = true
	_mensaje.modulate.a = 0.0

	# Fundido de entrada del mensaje.
	var tween := create_tween()
	tween.tween_property(_mensaje, "modulate:a", 1.0, 0.5)


## Escape permite volver al menú durante la partida.
func _unhandled_input(evento: InputEvent) -> void:
	if _saliendo:
		return

	if evento.is_action_pressed("ui_cancel"):
		# Se marca el evento como atendido ANTES de cambiar de escena: al
		# cambiar, este nodo sale del árbol y get_viewport() devolvería null.
		get_viewport().set_input_as_handled()
		_volver_al_menu()


# -----------------------------------------------------------------------------
# SALIDA AL MENÚ
# -----------------------------------------------------------------------------

## Vuelve al menú de inicio.
func _volver_al_menu() -> void:
	if _saliendo:
		return

	_saliendo = true
	var error := get_tree().change_scene_to_file(escena_menu)
	if error != OK:
		push_error("No se pudo volver al menú: %s" % escena_menu)
		_saliendo = false

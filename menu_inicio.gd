# =============================================================================
# menu_inicio.gd - Menú de inicio (pantalla de título) para body-shan
# =============================================================================
# Este script se adjunta al nodo raíz Control de "menu_inicio.tscn".
#
# QUÉ HACE:
# - Muestra el título del juego y cuatro botones:
#     INICIAR JUEGO -> carga la escena del escenario ("escenario.tscn").
#     CINEMÁTICA    -> reproduce el video de introducción.
#     CÓMIC         -> abre el cómic del juego.
#     BACKROOMS     -> carga el mapa interior del hospital ("hospital.tscn").
# - Cada botón necesita dos pulsaciones:
#     1ª: el botón se mueve al centro de la pantalla y empieza a temblar.
#     2ª: el botón se ejecuta y abre su escena.
# - Todos los cambios de escena usan un fundido a negro.
#
# El fundido se dibuja con el ColorRect "Fade", que cubre toda la pantalla.
# Al empezar la escena está negro y se aclara; al pulsar un botón se oscurece.
# =============================================================================

# Hereda de Control: nodo de interfaz que ocupa toda la pantalla.
extends Control


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Escena que se carga al pulsar INICIAR JUEGO.
@export_file("*.tscn") var escena_juego: String = "res://escenario.tscn"

## Escena que se carga al pulsar CINEMÁTICA.
@export_file("*.tscn") var escena_cinematica: String = "res://cinematica.tscn"

## Escena que se carga al pulsar CÓMIC.
@export_file("*.tscn") var escena_comic: String = "res://comic.tscn"

## Escena que se carga al pulsar BACKROOMS.
@export_file("*.tscn") var escena_backrooms: String = "res://hospital.tscn"

## Duración en segundos de los fundidos de entrada y de salida.
@export var duracion_fundido: float = 0.4

## Duración en segundos del movimiento del botón hacia el centro.
@export var duracion_centrado: float = 0.28

## Distancia en píxeles que se desplaza el botón al temblar.
@export var amplitud_temblor: float = 8.0

## Velocidad del temblor. Valores altos hacen el temblor más rápido.
@export var velocidad_temblor: float = 12.0

## Multiplicador de tamaño que alcanza el botón al centrarse.
@export var escala_centrado: float = 1.8


# -----------------------------------------------------------------------------
# NODOS DE LA ESCENA
# -----------------------------------------------------------------------------

@onready var _fade: ColorRect = $Fade
@onready var _boton_jugar: Button = $BotonJugar
@onready var _boton_cinematica: Button = $BotonCinematica
@onready var _boton_comic: Button = $BotonComic
@onready var _boton_backrooms: Button = get_node_or_null("BotonBackrooms") as Button
@onready var _pantalla_carga: Control = $PantallaCarga
@onready var _barra_carga: TextureProgressBar = $PantallaCarga/BarraCarga
@onready var _porcentaje_carga: Label = $PantallaCarga/PorcentajeCarga


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS
# -----------------------------------------------------------------------------

## Evita que se pida cambiar de escena dos veces si se pulsa dos botones.
var _cambiando: bool = false

## Lista de los tres botones, en el orden en que se conectan.
var _botones: Array[Button] = []

## Posición original de cada botón dentro del menú.
var _posiciones_originales: Dictionary = {}

## Escena que abre cada botón.
var _escenas: Dictionary = {}

## Botón que ya recibió su primera pulsación y está centrado.
var _boton_armado: Button = null

## Posición central a la que se mueve el botón armado.
var _centro_armado: Vector2 = Vector2.ZERO

## Tween que lleva el botón hasta el centro.
var _tween_centrado: Tween = null

## Indica si el botón armado ya llegó al centro y está temblando.
var _temblando: bool = false

## Tiempo acumulado para calcular el temblor.
var _tiempo_temblor: float = 0.0

## Estado de la pantalla de carga asíncrona.
var _cargando_escena: bool = false
var _ruta_carga: String = ""
var _progreso_visual: float = 0.0
var _tiempo_carga: float = 0.0
const DURACION_MINIMA_CARGA: float = 0.55


# -----------------------------------------------------------------------------
# MÉTODOS DEL CICLO DE VIDA
# -----------------------------------------------------------------------------

## _ready() se ejecuta una sola vez, cuando la escena ya está en el árbol.
func _ready() -> void:
	_botones = [_boton_jugar, _boton_cinematica, _boton_comic]
	_escenas = {
		_boton_jugar: escena_juego,
		_boton_cinematica: escena_cinematica,
		_boton_comic: escena_comic,
	}
	if _boton_backrooms:
		_botones.append(_boton_backrooms)
		_escenas[_boton_backrooms] = escena_backrooms

	# Cada botón avisa a _on_boton_presionado() cuando se pulsa. La primera
	# pulsación lo centra y lo hace temblar; la segunda lo ejecuta.
	for boton in _botones:
		_posiciones_originales[boton] = boton.position
		# El escalado debe crecer desde el centro del botón, no desde su
		# esquina superior izquierda.
		boton.pivot_offset = boton.size * 0.5
		boton.pressed.connect(_on_boton_presionado.bind(boton))

	# El temblor se calcula en _process() solo mientras hace falta.
	set_process(false)

	# En escritorio se selecciona INICIAR JUEGO para poder empezar con Enter
	# o Espacio. En pantallas táctiles no se pide foco para no dibujar el
	# recuadro de selección.
	if not DisplayServer.is_touchscreen_available():
		_boton_jugar.grab_focus()

	# Fundido de entrada: la pantalla empieza negra y se aclara.
	_fade.color = Color(0, 0, 0, 1)
	_fundir_fade(0.0)


## Calcula el temblor del botón armado o el progreso de la pantalla de carga.
func _process(delta: float) -> void:
	if _cargando_escena:
		_actualizar_carga(delta)
		return

	if not _temblando or _boton_armado == null:
		return

	_tiempo_temblor += delta
	var t := _tiempo_temblor * velocidad_temblor
	_boton_armado.position = _centro_armado + Vector2(
		sin(t) * amplitud_temblor,
		sin(t * 1.7 + 1.2) * amplitud_temblor * 0.55)


# -----------------------------------------------------------------------------
# SELECCIÓN EN DOS PASOS
# -----------------------------------------------------------------------------

## Se ejecuta con cada pulsación de un botón. La primera lo centra y la
## segunda abre la escena correspondiente.
func _on_boton_presionado(boton: Button) -> void:
	if _cambiando:
		return

	if _boton_armado == boton:
		_ejecutar_boton(boton)
	else:
		_armar_boton(boton)


## Primera pulsación: devuelve los demás botones a su sitio, lleva el botón
## pulsado al centro y comienza a hacerlo temblar.
func _armar_boton(boton: Button) -> void:
	_detener_animaciones()

	# Si había otro botón armado, vuelve de inmediato a su posición y tamaño
	# originales.
	for otro in _botones:
		if otro != boton:
			otro.position = _posiciones_originales[otro]
			otro.scale = Vector2.ONE

	_boton_armado = boton
	_centro_armado = _calcular_centro(boton)
	_temblando = false
	_tiempo_temblor = 0.0

	# El botón se mueve al centro mientras crece desde su propio centro.
	_tween_centrado = create_tween().set_parallel(true)
	_tween_centrado.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tween_centrado.tween_property(boton, "position", _centro_armado,
		duracion_centrado)
	_tween_centrado.tween_property(boton, "scale",
		Vector2.ONE * escala_centrado, duracion_centrado)
	_tween_centrado.finished.connect(_empezar_temblor)
	set_process(true)


## Segunda pulsación: deja el botón quieto en el centro y abre su escena.
func _ejecutar_boton(boton: Button) -> void:
	_detener_animaciones()
	boton.position = _centro_armado
	boton.scale = Vector2.ONE * escala_centrado
	_boton_armado = null

	var escena := str(_escenas.get(boton, ""))
	if escena.is_empty():
		_restaurar_posiciones()
		return

	_ir_a(escena)


## Al terminar el movimiento al centro empieza el temblor.
func _empezar_temblor() -> void:
	_temblando = true
	_tiempo_temblor = 0.0


## Detiene el tween de centrado y el temblor actual.
func _detener_animaciones() -> void:
	_temblando = false
	if _tween_centrado != null and _tween_centrado.is_valid():
		_tween_centrado.kill()
	_tween_centrado = null


## Devuelve todos los botones a su posición original.
func _restaurar_posiciones() -> void:
	_detener_animaciones()
	_boton_armado = null
	for boton in _botones:
		boton.position = _posiciones_originales[boton]
		boton.scale = Vector2.ONE


# -----------------------------------------------------------------------------
# CAMBIO DE ESCENA
# -----------------------------------------------------------------------------

## Abre la escena indicada con un fundido a negro. Se conecta a los botones.
func _ir_a(escena: String) -> void:
	if _cambiando:
		return

	_cambiando = true
	_bloquear_botones(true)
	_fundir_fade(1.0, _cambiar_escena.bind(escena))


## Inicia la pantalla de carga con barra de progreso tras el fundido a negro.
func _cambiar_escena(escena: String) -> void:
	var err := ResourceLoader.load_threaded_request(escena)
	if err != OK:
		# Respaldo directo si no se pudo iniciar la carga en segundo plano.
		var error := get_tree().change_scene_to_file(escena)
		if error != OK:
			push_error("No se pudo cargar la escena: %s" % escena)
			_recuperar_menu_tras_error()
		return

	_ruta_carga = escena
	_cargando_escena = true
	_progreso_visual = 0.0
	_tiempo_carga = 0.0
	_barra_carga.value = 0.0
	_porcentaje_carga.text = "0%"
	_pantalla_carga.visible = true
	_fade.color.a = 0.0
	set_process(true)


## Avanza suavemente la barra dorada de carga mientras se carga la escena.
func _actualizar_carga(delta: float) -> void:
	_tiempo_carga += delta
	var progreso := []
	var estado := ResourceLoader.load_threaded_get_status(_ruta_carga, progreso)

	var progreso_real := 0.0
	if progreso.size() > 0:
		progreso_real = clampf(float(progreso[0]), 0.0, 1.0)
	if estado == ResourceLoader.THREAD_LOAD_LOADED:
		progreso_real = 1.0

	var progreso_tiempo := clampf(_tiempo_carga / DURACION_MINIMA_CARGA, 0.0, 1.0)
	var objetivo := minf(progreso_real, progreso_tiempo) * 100.0
	_progreso_visual = move_toward(_progreso_visual, objetivo, 220.0 * delta)
	_barra_carga.value = _progreso_visual
	_porcentaje_carga.text = "%d%%" % roundi(_progreso_visual)

	if estado == ResourceLoader.THREAD_LOAD_FAILED or estado == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_error("No se pudo cargar la escena: %s" % _ruta_carga)
		_recuperar_menu_tras_error()
		return

	if estado == ResourceLoader.THREAD_LOAD_LOADED and _progreso_visual >= 99.5:
		_cargando_escena = false
		set_process(false)
		var empaquetada := ResourceLoader.load_threaded_get(_ruta_carga) as PackedScene
		if empaquetada == null or get_tree().change_scene_to_packed(empaquetada) != OK:
			push_error("No se pudo abrir la escena cargada: %s" % _ruta_carga)
			_recuperar_menu_tras_error()


## Restaura el menú si falla la carga de la escena destino.
func _recuperar_menu_tras_error() -> void:
	_cargando_escena = false
	_ruta_carga = ""
	_pantalla_carga.visible = false
	_cambiando = false
	_bloquear_botones(false)
	_restaurar_posiciones()
	set_process(false)
	_fundir_fade(0.0)


# -----------------------------------------------------------------------------
# FUNCIONES AUXILIARES
# -----------------------------------------------------------------------------

## Anima la transparencia del ColorRect "Fade" hasta el valor indicado.
## "al_terminar" es una función opcional que se llama al acabar el fundido.
func _fundir_fade(alpha_final: float, al_terminar: Callable = Callable()) -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_fade, "color:a", alpha_final, duracion_fundido)

	if al_terminar.is_valid():
		tween.finished.connect(al_terminar)


## Calcula la posición para que el botón quede centrado en la pantalla.
func _calcular_centro(boton: Button) -> Vector2:
	return (get_viewport_rect().size - boton.size) * 0.5


## Activa o desactiva los botones mientras se está cambiando de escena.
func _bloquear_botones(bloqueados: bool = true) -> void:
	for boton in _botones:
		boton.disabled = bloqueados

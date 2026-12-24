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
# - Gestiona el panel in-game de configuración (volumen maestro y sensibilidad
#   de cámara) con persistencia en "user://ajustes.cfg".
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

## Escena siguiente que se carga tras llegar a la Meta (vacío = no cambia).
@export_file("*.tscn") var escena_siguiente: String = ""


# -----------------------------------------------------------------------------
# NODOS DE LA ESCENA
# -----------------------------------------------------------------------------

@onready var _mensaje: Control = $Interfaz/Mensaje
@onready var _meta: Area3D = $Meta
@onready var _boton_menu: Button = $Interfaz/BotonMenu
@onready var _boton_ajustes: Button = $Interfaz/BotonAjustes
@onready var _objetivo: Label = $Interfaz/Objetivo
@onready var _aviso_secreto: Label = $Interfaz/AvisoSecreto
@onready var _secreto: Area3D = $Secreto
@onready var _vida: Label = $Interfaz/Vida
@onready var _barra_vida: TextureProgressBar = $Interfaz/BarraVida
@onready var _dano_flash: ColorRect = $Interfaz/DanoFlash
@onready var _icono_bala: TextureRect = $Interfaz/IconoBala
@onready var _municion: Label = $Interfaz/Municion
@onready var _mira: Control = $Interfaz/Mira
@onready var _camara: Camera3D = $Camara
@onready var _panel_ajustes: Control = $Interfaz/PanelAjustes
@onready var _slider_volumen: HSlider = $Interfaz/PanelAjustes/Contenedor/Contenido/SeccionVolumen/SliderVolumen
@onready var _valor_volumen: Label = $Interfaz/PanelAjustes/Contenedor/Contenido/SeccionVolumen/CabeceraVolumen/ValorVolumen
@onready var _slider_sensibilidad: HSlider = $Interfaz/PanelAjustes/Contenedor/Contenido/SeccionSensibilidad/SliderSensibilidad
@onready var _valor_sensibilidad: Label = $Interfaz/PanelAjustes/Contenedor/Contenido/SeccionSensibilidad/CabeceraSensibilidad/ValorSensibilidad
@onready var _boton_restablecer: Button = $Interfaz/PanelAjustes/Contenedor/Contenido/Botones/BotonRestablecer
@onready var _boton_cerrar_ajustes: Button = $Interfaz/PanelAjustes/Contenedor/Contenido/Botones/BotonCerrar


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

	# Botón para volver al menú de inicio y panel de configuración.
	_boton_menu.pressed.connect(_volver_al_menu)
	_inicializar_ajustes()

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

## Actualiza la barra y el marcador de vida. Se pone rojo intenso cuando queda poca.
func _actualizar_vida(actual: int, maxima: int) -> void:
	_vida.text = "%d / %d" % [actual, maxima]

	if _barra_vida:
		_barra_vida.max_value = maxf(float(maxima), 1.0)
		if _vida_anterior < 0:
			_barra_vida.value = float(actual)
		else:
			var tween_vida := create_tween()
			tween_vida.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tween_vida.tween_property(_barra_vida, "value", float(actual), 0.22)

	if actual <= int(maxima * 0.25):
		_vida.modulate = Color(1.0, 0.35, 0.3, 1.0)
	else:
		_vida.modulate = Color(1.0, 1.0, 1.0, 1.0)

	# Si la vida ha bajado, se muestra un destello rojo en pantalla.
	if _vida_anterior >= 0 and actual < _vida_anterior:
		_mostrar_destello_dano()
	_vida_anterior = actual


## Actualiza el marcador de munición y el ícono dibujado a mano de la bala.
func _actualizar_municion(actual: int, maxima: int, recargando: bool) -> void:
	_balas_actuales = actual
	_balas_maximas = maxima
	_recargando_arma = recargando

	if not _arma_equipada:
		if _icono_bala:
			_icono_bala.visible = false
		_municion.text = "SIN ARMA  [Q]"
		_municion.modulate = Color(0.82, 0.92, 1.0, 0.9)
		return

	if recargando:
		if _icono_bala:
			_icono_bala.visible = false
		_municion.text = "RECARGANDO..."
		_municion.modulate = Color(1.0, 0.75, 0.3, 1.0)
	else:
		if _icono_bala:
			_icono_bala.visible = true
			_icono_bala.modulate = Color(1.0, 0.45, 0.4, 1.0) if actual <= 1 else Color(1.0, 1.0, 1.0, 1.0)
		_municion.text = "%d / %d" % [actual, maxima]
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

	if not escena_siguiente.is_empty():
		tween.tween_interval(2.0)
		tween.tween_callback(func() -> void:
			if not _saliendo and is_inside_tree():
				_saliendo = true
				get_tree().change_scene_to_file(escena_siguiente)
		)


## En PC, Escape / O / P abren o cierran el panel de configuración y liberan
## o recapturan el ratón automáticamente (incluso si un deslizador tiene foco).
func _input(evento: InputEvent) -> void:
	if _saliendo or evento.is_echo():
		return

	var es_tecla_ajustes := evento.is_action_pressed("ui_cancel")
	if not es_tecla_ajustes and evento is InputEventKey and evento.pressed:
		var tecla := (evento as InputEventKey).physical_keycode
		if tecla == KEY_O or tecla == KEY_P:
			es_tecla_ajustes = true

	if es_tecla_ajustes:
		get_viewport().set_input_as_handled()
		_alternar_panel_ajustes()


# -----------------------------------------------------------------------------
# PANEL DE AJUSTES (CONFIGURACIÓN)
# -----------------------------------------------------------------------------

## Carga los ajustes guardados, los aplica y conecta los controles del panel.
func _inicializar_ajustes() -> void:
	AjustesJuego.cargar()
	Graficos.cargar()
	_panel_ajustes.visible = false

	if not (OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()):
		_boton_ajustes.text = "⚙ AJUSTES [Esc]"

	_construir_seccion_graficos()
	Graficos.aplicar(self)
	_sincronizar_ui_ajustes()
	_aplicar_sensibilidad_camara(AjustesJuego.obtener_sensibilidad())

	_boton_ajustes.pressed.connect(_alternar_panel_ajustes)
	_slider_volumen.value_changed.connect(_on_volumen_cambiado)
	_slider_sensibilidad.value_changed.connect(_on_sensibilidad_cambiada)
	_boton_restablecer.pressed.connect(_on_restablecer_ajustes)
	_boton_cerrar_ajustes.pressed.connect(_cerrar_panel_ajustes)

	var boton_volver_menu := get_node_or_null(
		"Interfaz/PanelAjustes/Contenedor/Contenido/Botones/BotonVolverMenu") as Button
	if boton_volver_menu:
		boton_volver_menu.pressed.connect(_volver_al_menu)


## Actualiza los deslizadores y etiquetas con los valores actuales en memoria.
func _sincronizar_ui_ajustes() -> void:
	var volumen := AjustesJuego.obtener_volumen()
	var sensibilidad := AjustesJuego.obtener_sensibilidad()

	_slider_volumen.set_value_no_signal(volumen)
	_actualizar_etiqueta_volumen(volumen)

	_slider_sensibilidad.set_value_no_signal(sensibilidad)
	_actualizar_etiqueta_sensibilidad(sensibilidad)


## Referencias creadas por código para el selector de gráficos y texturas.
var _option_perfil: OptionButton = null
var _seccion_personalizada: VBoxContainer = null
var _check_mostrar_dano: CheckButton = null


## Construye dinámicamente la sección de Gráficos / Texturas dentro del panel de ajustes.
func _construir_seccion_graficos() -> void:
	var contenido := get_node_or_null("Interfaz/PanelAjustes/Contenedor/Contenido") as VBoxContainer
	if contenido == null:
		return
	var espaciador := contenido.get_node_or_null("Espaciador")
	var idx_insercion := espaciador.get_index() if espaciador else contenido.get_child_count()

	var seccion := VBoxContainer.new()
	seccion.name = "SeccionGraficos"
	seccion.add_theme_constant_override("separation", 6)

	var etiqueta := Label.new()
	etiqueta.text = "GRÁFICOS / TEXTURAS"
	etiqueta.add_theme_color_override("font_color", Color(1.0, 0.92, 0.75, 1.0))
	seccion.add_child(etiqueta)

	_option_perfil = OptionButton.new()
	_option_perfil.add_item("PC", Graficos.Perfil.PC)
	_option_perfil.add_item("Móvil", Graficos.Perfil.MOVIL)
	_option_perfil.add_item("Personalizada", Graficos.Perfil.PERSONALIZADA)
	_option_perfil.select(Graficos.obtener_perfil())
	_option_perfil.item_selected.connect(_on_perfil_graficos_cambiado)
	seccion.add_child(_option_perfil)

	_seccion_personalizada = VBoxContainer.new()
	_seccion_personalizada.name = "SeccionPersonalizada"
	_seccion_personalizada.visible = Graficos.obtener_perfil() == Graficos.Perfil.PERSONALIZADA
	_seccion_personalizada.add_theme_constant_override("separation", 4)

	_check_mostrar_dano = CheckButton.new()
	_check_mostrar_dano.text = "Mostrar daño"
	_check_mostrar_dano.button_pressed = Graficos.obtener_mostrar_dano_guardado()
	_check_mostrar_dano.add_theme_color_override("font_color", Color(1.0, 0.94, 0.85, 1.0))
	_check_mostrar_dano.toggled.connect(func(activo: bool) -> void:
		Graficos.fijar_mostrar_dano(activo)
	)
	_seccion_personalizada.add_child(_check_mostrar_dano)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 160)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var lista_tex := VBoxContainer.new()
	lista_tex.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var mapa_tex := Graficos.escanear(self)
	var rutas: Array = mapa_tex.keys()
	rutas.sort()
	for ruta_var in rutas:
		var ruta := str(ruta_var)
		var cb := CheckBox.new()
		var nombre := ruta.get_file()
		cb.text = nombre if not nombre.is_empty() else ruta
		cb.button_pressed = Graficos.textura_activa_personalizada(ruta)
		cb.add_theme_color_override("font_color", Color(0.95, 0.9, 0.82, 1.0))
		cb.toggled.connect(func(activa: bool) -> void:
			Graficos.fijar_textura(ruta, activa)
			Graficos.aplicar(self)
		)
		lista_tex.add_child(cb)

	scroll.add_child(lista_tex)
	_seccion_personalizada.add_child(scroll)
	seccion.add_child(_seccion_personalizada)

	contenido.add_child(seccion)
	contenido.move_child(seccion, idx_insercion)


func _on_perfil_graficos_cambiado(index: int) -> void:
	Graficos.fijar_perfil(index)
	if _seccion_personalizada:
		_seccion_personalizada.visible = index == Graficos.Perfil.PERSONALIZADA
	Graficos.aplicar(self)


## Abre o cierra el panel de configuración al pulsar el botón AJUSTES.
func _alternar_panel_ajustes() -> void:
	if _panel_ajustes.visible:
		_cerrar_panel_ajustes()
	else:
		_abrir_panel_ajustes()


## Muestra el panel de configuración y bloquea el giro de la cámara.
func _abrir_panel_ajustes() -> void:
	_sincronizar_ui_ajustes()
	_panel_ajustes.visible = true
	if _camara and _camara.has_method("set_controls_blocked"):
		_camara.call("set_controls_blocked", true)


## Guarda los ajustes actuales, oculta el panel y devuelve el control a la cámara.
func _cerrar_panel_ajustes() -> void:
	AjustesJuego.guardar(_slider_volumen.value, _slider_sensibilidad.value)
	_panel_ajustes.visible = false
	if _camara and _camara.has_method("set_controls_blocked"):
		_camara.call("set_controls_blocked", false)


## Aplica y guarda el volumen maestro en tiempo real al mover el deslizador.
func _on_volumen_cambiado(valor: float) -> void:
	AjustesJuego.aplicar_volumen(valor)
	_actualizar_etiqueta_volumen(valor)
	AjustesJuego.guardar(valor, _slider_sensibilidad.value)


## Aplica y guarda la sensibilidad de cámara en tiempo real al mover el deslizador.
func _on_sensibilidad_cambiada(valor: float) -> void:
	_aplicar_sensibilidad_camara(valor)
	_actualizar_etiqueta_sensibilidad(valor)
	AjustesJuego.guardar(_slider_volumen.value, valor)


## Restablece los valores por defecto (100% y 1.00x) y actualiza todo al instante.
func _on_restablecer_ajustes() -> void:
	AjustesJuego.restablecer()
	_sincronizar_ui_ajustes()
	_aplicar_sensibilidad_camara(AjustesJuego.obtener_sensibilidad())


## Envía el multiplicador de sensibilidad actual al controlador de cámara.
func _aplicar_sensibilidad_camara(valor: float) -> void:
	if _camara and _camara.has_method("set_sensitivity_scale"):
		_camara.call("set_sensitivity_scale", valor)


## Actualiza el porcentaje de volumen y muestra aviso de silencio en 0%.
func _actualizar_etiqueta_volumen(valor: float) -> void:
	if valor <= 0.001:
		_valor_volumen.text = "0% (Silenciado)"
		_valor_volumen.add_theme_color_override(
			"font_color", Color(1.0, 0.5, 0.4, 1.0))
	else:
		_valor_volumen.text = "%d%%" % roundi(valor * 100.0)
		_valor_volumen.add_theme_color_override(
			"font_color", Color(1.0, 0.86, 0.5, 1.0))


## Actualiza la etiqueta con el multiplicador de sensibilidad formateado.
func _actualizar_etiqueta_sensibilidad(valor: float) -> void:
	_valor_sensibilidad.text = "%.2fx" % valor


# -----------------------------------------------------------------------------
# SALIDA AL MENÚ
# -----------------------------------------------------------------------------

## Vuelve al menú de inicio.
func _volver_al_menu() -> void:
	if _saliendo:
		return

	_saliendo = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var error := get_tree().change_scene_to_file(escena_menu)
	if error != OK:
		push_error("No se pudo volver al menú: %s" % escena_menu)
		_saliendo = false

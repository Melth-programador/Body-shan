# =============================================================================
# mobile_controls.gd - Botones táctiles de salto, carrera, agacharse, wall jump
# y disparo.
# =============================================================================
# Este script se adjunta al nodo Control "MobileControls" de "escenario.tscn".
#
# QUÉ HACE:
# - Detecta si el juego se está ejecutando en un dispositivo táctil (móvil).
# - Muestra u oculta los controles táctiles según esa detección, pudiendo
#   forzarlos visibles en escritorio con "force_show_on_desktop".
# - Conecta los botones "SALTO", "CORRER", "AGACHARSE", "ACCIÓN", "ARMA" y
#   "DISPARAR".
#
# CÓMO SE COMUNICA CON EL JUGADOR:
# El jugador (CharacterBody3D) pertenece al grupo "player". En lugar de
# acceder directamente a su script, se usa call_group(), que llama a un método
# por nombre en todos los nodos del grupo. Así los controles no necesitan
# conocer la ruta exacta del jugador.
#
# CONTROLES:
#   - Botón SALTO     : salta desde el suelo; en pared/borde trepa si se puede
#                       subir o hace wall jump si no (request_jump()).
#   - Botón CORRER    : mantiene la carrera mientras se mantiene pulsado
#                       (set_touch_sprint(true/false)).
#   - Botón AGACHARSE : mantiene el agachado mientras se mantiene pulsado
#                       (set_touch_crouch(true/false)).
#   - Botón ACCIÓN    : trepa si se puede subir a la pared; si no puede, hace
#                       wall jump (request_action()).
#   - Botón ARMA      : saca o guarda el arma (request_toggle_weapon()).
#   - Botón DISPARAR  : mantiene el disparo mientras se pulsa (visible solo
#                       con el arma equipada; set_touch_shoot(true/false)).
# =============================================================================

# Hereda de Control: nodo de interfaz que puede contener botones y recibir
# eventos de entrada. Con "visible = false" desaparece junto con sus hijos.
extends Control


# -----------------------------------------------------------------------------
# PARÁMETROS AJUSTABLES DESDE EL INSPECTOR
# -----------------------------------------------------------------------------

## Si es true, los controles táctiles (y el joystick) se muestran también en
## escritorio. Sirve para probar la interfaz móvil desde la vista de PC.
@export var force_show_on_desktop: bool = true


# -----------------------------------------------------------------------------
# VARIABLES INTERNAS (no visibles en el Inspector)
# -----------------------------------------------------------------------------

## True si la sesión actual usa pantalla táctil. En escritorio vale false y
## los controles permanecen ocultos, salvo que force_show_on_desktop sea true.
var _is_touch_device: bool = false

## Referencias a los botones dependientes del estado del arma.
var _shoot_button: Button = null
var _weapon_button: Button = null
var _reload_button: Button = null

## Iconos del botón para sacar y guardar el arma.
const ICONO_SACAR_ARMA := preload("res://sacar arma(1_2).png")
const ICONO_GUARDAR_ARMA := preload("res://guardar arma(2_2).png")

## Estado del joystick de apuntado integrado en el botón de disparo.
const STICK_RADIO: float = 90.0
const STICK_ZONA_MUERTA: float = 12.0
var _stick_origen: Vector2 = Vector2.ZERO
var _stick_indice: int = -1
var _stick_dir: Vector2 = Vector2.ZERO
var _stick_mouse_activo: bool = false


# -----------------------------------------------------------------------------
# MÉTODOS DEL CICLO DE VIDA
# -----------------------------------------------------------------------------

## _ready() se ejecuta una sola vez, cuando el nodo ya está en el árbol de
## escena. Aquí se detecta la plataforma, se ajusta la visibilidad y se
## conectan los botones con sus funciones.
func _ready() -> void:
	# OS.has_feature("mobile") es true en Android e iOS.
	# DisplayServer.is_touchscreen_available() cubre también equipos de
	# escritorio con pantalla táctil y las pruebas en el editor.
	_is_touch_device = OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()

	# Los controles se muestran en dispositivos táctiles o si se fuerza desde
	# el Inspector para probarlos en la vista de PC.
	var controls_visible := _is_touch_device or force_show_on_desktop

	# El nodo completo (y sus botones) se muestra u oculta según lo anterior.
	# Al ocultar el Control también se ocultan sus hijos.
	visible = controls_visible

	# Quita marcos/fondos amarillos y textos de los botones táctiles: solo PNG.
	var estilo_vacio := StyleBoxEmpty.new()
	for hijo in get_children():
		if hijo is Button:
			var boton := hijo as Button
			for estado in ["normal", "pressed", "hover", "focus", "disabled", "hover_pressed"]:
				boton.add_theme_stylebox_override(estado, estilo_vacio)
			boton.text = ""
			boton.expand_icon = true
			boton.focus_mode = Control.FOCUS_NONE
			boton.button_down.connect(func() -> void:
				boton.modulate = Color(0.75, 0.75, 0.75, 1.0)
			)
			boton.button_up.connect(func() -> void:
				boton.modulate = Color(1.0, 1.0, 1.0, 0.45 if boton.disabled else 1.0)
			)

	# El joystick es un nodo hermano: se oculta en escritorio para no estorbar
	# con el ratón y se deja visible en móvil (o si se fuerza en PC).
	var joystick := get_parent().get_node_or_null("VirtualJoystick")
	if joystick is CanvasItem:
		joystick.visible = controls_visible

	# "button_down" se emite al apoyar el dedo (o pulsar el botón) y
	# "button_up" al levantarlo. El salto se pide al bajar para que responda
	# de inmediato; la carrera se activa al bajar y se desactiva al subir.
	$JumpButton.button_down.connect(_on_jump_button_down)
	$SprintButton.button_down.connect(_on_sprint_button_down)
	$SprintButton.button_up.connect(_on_sprint_button_up)

	# Los botones nuevos se conectan solo si existen en la escena. Así este
	# script sigue funcionando en escenas antiguas que no los tengan.
	var crouch_button := get_node_or_null("CrouchButton") as Button
	if crouch_button:
		crouch_button.button_down.connect(_on_crouch_button_down)
		crouch_button.button_up.connect(_on_crouch_button_up)

	var wall_jump_button := get_node_or_null("WallJumpButton") as Button
	if wall_jump_button:
		wall_jump_button.button_down.connect(_on_wall_jump_button_down)

	# Botón de disparo: se mantiene disparando mientras esté pulsado, funciona
	# también como joystick de apuntado y solo se muestra con el arma equipada.
	_shoot_button = get_node_or_null("ShootButton") as Button
	if _shoot_button:
		_shoot_button.button_down.connect(_on_shoot_button_down)
		_shoot_button.button_up.connect(_on_shoot_button_up)
		_shoot_button.gui_input.connect(_on_shoot_gui_input)

	# Botón de sacar / guardar arma.
	_weapon_button = get_node_or_null("WeaponButton") as Button
	if _weapon_button:
		_weapon_button.button_down.connect(_on_weapon_button_down)

	# Botón de recarga manual (visible solo cuando el arma está equipada).
	_reload_button = get_node_or_null("ReloadButton") as Button
	if _reload_button:
		_reload_button.button_down.connect(_on_reload_button_down)

	# Sincroniza los botones con el estado inicial y futuro del arma del jugador.
	var jugador := get_tree().get_first_node_in_group("player")
	if jugador:
		if jugador.has_signal("weapon_equipped_changed"):
			jugador.connect("weapon_equipped_changed", _on_weapon_equipped_changed)
		if jugador.has_signal("ammo_changed"):
			jugador.connect("ammo_changed", _on_ammo_changed)
		var equipada := true
		if jugador.has_method("is_weapon_equipped"):
			equipada = bool(jugador.call("is_weapon_equipped"))
		_on_weapon_equipped_changed(equipada)
		if jugador.has_method("get_ammo"):
			_on_ammo_changed(
				int(jugador.call("get_ammo")),
				int(jugador.call("get_magazine_size")),
				bool(jugador.call("is_reloading")))


func _process(delta: float) -> void:
	if _stick_dir != Vector2.ZERO:
		var cam := get_viewport().get_camera_3d()
		if cam and cam.has_method("add_stick_aim"):
			cam.call("add_stick_aim", _stick_dir, delta)


## _exit_tree() se ejecuta al salir de la escena. Si el botón de correr seguía
## pulsado (por ejemplo, al cambiar de escena), se avisa al jugador para que
## no se quede corriendo indefinidamente.
func _exit_tree() -> void:
	if _is_touch_device or force_show_on_desktop:
		get_tree().call_group("player", "set_touch_sprint", false)
		get_tree().call_group("player", "set_touch_crouch", false)
		get_tree().call_group("player", "set_touch_shoot", false)


# -----------------------------------------------------------------------------
# CALLBACKS DE LOS BOTONES
# -----------------------------------------------------------------------------

## Pide un salto al jugador. request_jump() solo marca la petición; el salto
## real se aplica en el siguiente paso de física de personaje.gd.
func _on_jump_button_down() -> void:
	get_tree().call_group("player", "request_jump")


## Activa la carrera mientras el botón permanezca pulsado.
func _on_sprint_button_down() -> void:
	get_tree().call_group("player", "set_touch_sprint", true)


## Desactiva la carrera al soltar el botón.
func _on_sprint_button_up() -> void:
	get_tree().call_group("player", "set_touch_sprint", false)


## Mantiene el agachado mientras el botón esté pulsado.
func _on_crouch_button_down() -> void:
	get_tree().call_group("player", "set_touch_crouch", true)


## Deja de agacharse al soltar el botón. Si no hay espacio para levantarse,
## el jugador seguirá agachado hasta que pueda.
func _on_crouch_button_up() -> void:
	get_tree().call_group("player", "set_touch_crouch", false)


## Pide la acción contextual al jugador (wall jump en pared alta o desde un
## borde, e interacciones futuras).
func _on_wall_jump_button_down() -> void:
	get_tree().call_group("player", "request_action")


## Mantiene el disparo mientras el botón esté pulsado.
func _on_shoot_button_down() -> void:
	get_tree().call_group("player", "set_touch_shoot", true)


## Deja de disparar al soltar el botón.
func _on_shoot_button_up() -> void:
	_reset_stick_aim()
	get_tree().call_group("player", "set_touch_shoot", false)


## Convierte el arrastre sobre el botón de disparo en dirección de apuntado.
func _on_shoot_gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var toque := event as InputEventScreenTouch
		if toque.pressed:
			if _stick_indice == -1:
				_stick_indice = toque.index
				_stick_origen = toque.position
				_stick_dir = Vector2.ZERO
		elif toque.index == _stick_indice:
			_reset_stick_aim()
	elif event is InputEventScreenDrag:
		var arrastre := event as InputEventScreenDrag
		if arrastre.index == _stick_indice:
			_actualizar_stick_dir(arrastre.position)
	elif not _is_touch_device:
		if event is InputEventMouseButton:
			var boton := event as InputEventMouseButton
			if boton.button_index == MOUSE_BUTTON_LEFT:
				if boton.pressed:
					_stick_mouse_activo = true
					_stick_origen = boton.position
					_stick_dir = Vector2.ZERO
				else:
					_reset_stick_aim()
		elif event is InputEventMouseMotion and _stick_mouse_activo:
			var mov := event as InputEventMouseMotion
			if (mov.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
				_actualizar_stick_dir(mov.position)
			else:
				_reset_stick_aim()


func _actualizar_stick_dir(posicion: Vector2) -> void:
	var offset := posicion - _stick_origen
	if offset.length() < STICK_ZONA_MUERTA:
		_stick_dir = Vector2.ZERO
	else:
		_stick_dir = offset.limit_length(STICK_RADIO) / STICK_RADIO


func _reset_stick_aim() -> void:
	_stick_indice = -1
	_stick_mouse_activo = false
	_stick_dir = Vector2.ZERO


## Saca o guarda el arma al pulsar el botón táctil ARMA.
func _on_weapon_button_down() -> void:
	get_tree().call_group("player", "request_toggle_weapon")


## Solicita recargar el arma al pulsar el botón táctil RECARGAR.
func _on_reload_button_down() -> void:
	get_tree().call_group("player", "request_reload")


## Actualiza el icono del botón de arma y muestra/oculta disparo y recarga.
func _on_weapon_equipped_changed(equipped: bool) -> void:
	if _weapon_button:
		_weapon_button.icon = ICONO_GUARDAR_ARMA if equipped else ICONO_SACAR_ARMA
		_weapon_button.text = ""
	if _shoot_button:
		_shoot_button.visible = equipped
	if _reload_button:
		_reload_button.visible = equipped
	if not equipped:
		_reset_stick_aim()
		get_tree().call_group("player", "set_touch_shoot", false)


## Actualiza el estado visual del botón RECARGAR según la munición actual.
func _on_ammo_changed(current_ammo: int, magazine_size: int, reloading: bool) -> void:
	if _reload_button == null:
		return
	_reload_button.disabled = reloading or current_ammo >= magazine_size
	_reload_button.modulate.a = 0.45 if _reload_button.disabled else 1.0

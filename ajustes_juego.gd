# =============================================================================
# ajustes_juego.gd - Persistencia de ajustes de audio y cámara para body-shan
# =============================================================================
# Gestiona la carga, aplicación y guardado de la configuración del jugador en
# "user://ajustes.cfg" mediante ConfigFile, sin requerir un autoload global.
#
# AJUSTES SOPORTADOS:
#   - volumen_maestro     : float [0.0, 1.0] (por defecto 1.0), aplicado al bus
#                           "Master" de AudioServer.
#   - sensibilidad_camara : float [0.25, 2.5] (por defecto 1.0), multiplicador
#                           para la sensibilidad de ratón y pantalla táctil.
# =============================================================================

class_name AjustesJuego
extends RefCounted


# -----------------------------------------------------------------------------
# CONSTANTES DE CONFIGURACIÓN
# -----------------------------------------------------------------------------

const RUTA_ARCHIVO: String = "user://ajustes.cfg"

const SECCION_AUDIO: String = "audio"
const CLAVE_VOLUMEN_MAESTRO: String = "volumen_maestro"

const SECCION_CONTROLES: String = "controles"
const CLAVE_SENSIBILIDAD_CAMARA: String = "sensibilidad_camara"

const VOLUMEN_DEFECTO: float = 1.0
const VOLUMEN_MIN: float = 0.0
const VOLUMEN_MAX: float = 1.0

const SENSIBILIDAD_DEFECTO: float = 1.0
const SENSIBILIDAD_MIN: float = 0.25
const SENSIBILIDAD_MAX: float = 2.5


# -----------------------------------------------------------------------------
# ESTADO EN MEMORIA
# -----------------------------------------------------------------------------

static var _cargado: bool = false
static var _volumen_maestro: float = VOLUMEN_DEFECTO
static var _sensibilidad_camara: float = SENSIBILIDAD_DEFECTO


# -----------------------------------------------------------------------------
# API ESTÁTICA
# -----------------------------------------------------------------------------

## Carga los ajustes desde "user://ajustes.cfg" (o usa los valores por defecto
## si aún no existe el archivo) y aplica el volumen al bus "Master".
static func cargar() -> Dictionary:
	var configuracion := ConfigFile.new()
	var error := configuracion.load(RUTA_ARCHIVO)

	if error == OK:
		_volumen_maestro = clampf(
			float(configuracion.get_value(
				SECCION_AUDIO, CLAVE_VOLUMEN_MAESTRO, VOLUMEN_DEFECTO)),
			VOLUMEN_MIN,
			VOLUMEN_MAX)
		_sensibilidad_camara = clampf(
			float(configuracion.get_value(
				SECCION_CONTROLES, CLAVE_SENSIBILIDAD_CAMARA, SENSIBILIDAD_DEFECTO)),
			SENSIBILIDAD_MIN,
			SENSIBILIDAD_MAX)
	else:
		_volumen_maestro = VOLUMEN_DEFECTO
		_sensibilidad_camara = SENSIBILIDAD_DEFECTO

	_cargado = true
	aplicar_volumen(_volumen_maestro)

	return {
		CLAVE_VOLUMEN_MAESTRO: _volumen_maestro,
		CLAVE_SENSIBILIDAD_CAMARA: _sensibilidad_camara,
	}


## Guarda el volumen y la sensibilidad en "user://ajustes.cfg" y aplica el
## volumen inmediatamente al bus "Master".
static func guardar(volumen: float, sensibilidad: float) -> void:
	_volumen_maestro = clampf(volumen, VOLUMEN_MIN, VOLUMEN_MAX)
	_sensibilidad_camara = clampf(sensibilidad, SENSIBILIDAD_MIN, SENSIBILIDAD_MAX)
	_cargado = true

	aplicar_volumen(_volumen_maestro)

	var configuracion := ConfigFile.new()
	# Cargamos primero para conservar otras secciones (por ejemplo "graficos").
	configuracion.load(RUTA_ARCHIVO)
	configuracion.set_value(SECCION_AUDIO, CLAVE_VOLUMEN_MAESTRO, _volumen_maestro)
	configuracion.set_value(
		SECCION_CONTROLES, CLAVE_SENSIBILIDAD_CAMARA, _sensibilidad_camara)

	var error := configuracion.save(RUTA_ARCHIVO)
	if error != OK:
		push_warning(
			"No se pudieron guardar los ajustes en %s (error %d)" % [RUTA_ARCHIVO, error])


## Aplica un nivel lineal de volumen [0.0, 1.0] al bus "Master" de AudioServer.
static func aplicar_volumen(volumen: float) -> void:
	var valor := clampf(volumen, VOLUMEN_MIN, VOLUMEN_MAX)
	var bus_idx := AudioServer.get_bus_index("Master")
	if bus_idx < 0:
		return

	AudioServer.set_bus_mute(bus_idx, valor <= 0.001)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(valor, 0.001)))


## Devuelve el volumen maestro actual, cargándolo desde disco si hace falta.
static func obtener_volumen() -> float:
	if not _cargado:
		cargar()
	return _volumen_maestro


## Devuelve el multiplicador de sensibilidad actual, cargándolo si hace falta.
static func obtener_sensibilidad() -> float:
	if not _cargado:
		cargar()
	return _sensibilidad_camara


## Restablece todos los ajustes a sus valores por defecto y los guarda en disco.
static func restablecer() -> void:
	guardar(VOLUMEN_DEFECTO, SENSIBILIDAD_DEFECTO)

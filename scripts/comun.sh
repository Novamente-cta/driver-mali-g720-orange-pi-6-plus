# shellcheck shell=bash
# Constantes y funciones que comparten el comando y el servicio de arranque.
# shellcheck disable=SC2034 # las usan los scripts que lo incluyen

readonly NOMBRE="mali-g720"
readonly BIBLIOTECA="/usr/local/lib/${NOMBRE}"
readonly ESTADO="/var/lib/${NOMBRE}"
# Donde el paquete de APT deja los guiones, el código del módulo y las bibliotecas de Mesa.
readonly PAQUETE="/usr/lib/${NOMBRE}"
readonly MESA="${BIBLIOTECA}/mesa"
# Una Mesa nueva espera acá hasta el próximo arranque: cambiarla con programas abiertos mezclaría versiones.
readonly MESA_EN_ESPERA="${BIBLIOTECA}/mesa.en-espera"
readonly OPCIONES="${ESTADO}/opciones"
# Mínimo y máximo en Hz. Sólo se aplica en el arranque nuevo: el original queda con lo que tenga el sistema.
readonly FRECUENCIA="${ESTADO}/frecuencia"
# Existe si alguna vez terminó de arrancar bien con el driver nuevo.
readonly PROBADO="${ESTADO}/probado"
# Lo deja «probar --fijar»: si ese arranque sale bien, el driver nuevo queda como el de siempre.
readonly FIJAR_AL_CONFIRMAR="${ESTADO}/fijar-al-confirmar"
readonly ENTRADA_GRUB="/boot/grub/custom.cfg"
readonly MARCA_ARRANQUE="mali_g720=nuevo"
readonly GPU="/sys/devices/platform/soc@0/15000000.gpu"
readonly DEVFREQ="${GPU}/devfreq/15000000.gpu"
readonly SISTEMA="/usr/lib/aarch64-linux-gnu"
KERNEL=$(uname -r)
readonly KERNEL

# Bibliotecas de Mesa que se superponen a las del sistema sólo en el arranque nuevo.
readonly BIBLIOTECAS_MESA=(libEGL_mesa.so.0.0.0 libGLX_mesa.so.0.0.0 libgbm.so.1.0.0
	gbm/dri_gbm.so libvulkan_panfrost.so libRusticlOpenCL.so.1.0.0)

falla() { echo "ERROR: $*" >&2; exit 1; }
aviso() { echo "AVISO: $*" >&2; }

# El arranque actual, ¿es el del driver nuevo?
arranque_nuevo() { grep -qw "${MARCA_ARRANQUE}" /proc/cmdline; }

# Nodo DRM de la tarjeta que maneja Panthor; falla si la GPU no está.
nodo_gpu() {
	local tarjeta
	for tarjeta in "${GPU}"/drm/card*; do
		[[ -e /dev/dri/${tarjeta##*/} ]] || continue
		echo "/dev/dri/${tarjeta##*/}"
		return 0
	done
	return 1
}

# Qué arranca GRUB por su cuenta: «fijo» es el driver nuevo, «intento» es que arrancó y todavía
# no se confirmó, y sin valor es el original. Lo lee la entrada que escribe entrada_grub.py.
eleccion() { grub-editenv - list | sed -n 's/^mali_g720=//p'; }
elegir() {
	if [[ $1 == original ]]; then grub-editenv - unset mali_g720; else grub-editenv - set "mali_g720=$1"; fi
	sync /boot/grub/grubenv
}

# Aplica el rango elegido. Primero el mínimo más bajo: el kernel rechaza un mínimo mayor que el máximo.
aplicar_frecuencia() {
	local minimo maximo
	[[ -s ${FRECUENCIA} ]] || return 0
	read -r minimo maximo <"${FRECUENCIA}"
	echo 0 >"${DEVFREQ}/min_freq"
	echo "${maximo}" >"${DEVFREQ}/max_freq"
	echo "${minimo}" >"${DEVFREQ}/min_freq"
}

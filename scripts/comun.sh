# shellcheck shell=bash
# Constantes y funciones compartidas por los scripts del driver.
# shellcheck disable=SC2034 # las usan los scripts que lo incluyen

readonly PAQUETE="mali-g720-orange-pi-6-plus"
readonly ESTADO="/var/lib/${PAQUETE}"
readonly BIBLIOTECA="/usr/local/lib/${PAQUETE}"
readonly GPU="/sys/devices/platform/soc@0/15000000.gpu"
# Paquetes de Mesa que se cambian juntos: mezclar versiones rompe la carga de libgallium.
readonly PAQUETES_MESA=(libegl-mesa0 libgbm1 libgl1-mesa-dri libglx-mesa0
	mesa-libgallium mesa-vulkan-drivers mesa-opencl-icd)

falla() { echo "ERROR: $*" >&2; exit 1; }
aviso() { echo "AVISO: $*" >&2; }

exigir_root() {
	[[ ${EUID} -eq 0 ]] || falla "hay que correrlo con sudo"
}

exigir_placa() {
	[[ $(uname -m) == aarch64 ]] || falla "este driver es para ARM64"
	[[ -d ${GPU} ]] || falla "no se encontró la GPU del CIX Sky1 (15000000.gpu)"
}

version_modulo() {
	sed -n 's/^PACKAGE_VERSION="\(.*\)"$/\1/p' "$1/dkms.conf"
}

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

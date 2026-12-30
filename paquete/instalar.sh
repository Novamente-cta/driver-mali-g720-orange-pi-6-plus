#!/usr/bin/env bash
# Instala el driver en una Orange Pi 6 Plus con Ubuntu 26.04: agrega la llave y el repositorio de APT, retiene la
# Mesa del sistema, instala el paquete, compila el módulo y lo deja listo para el próximo arranque. No reinicia. Si
# ese arranque sale bien, el driver nuevo queda como el de siempre; si no, vuelve el original.
#
#   curl -fsSL https://novamente-cta.github.io/driver-mali-g720-orange-pi-6-plus/instalar.sh | sudo bash
#
# MALI_G720_REPOSITORIO y MALI_G720_SIN_PLACA existen para probarlo fuera de la placa: con la segunda se detiene
# después de agregar el repositorio.
set -euo pipefail

readonly REPOSITORIO=${MALI_G720_REPOSITORIO:-https://novamente-cta.github.io/driver-mali-g720-orange-pi-6-plus}
readonly LLAVE=/etc/apt/keyrings/mali-g720.asc
readonly LISTA=/etc/apt/sources.list.d/mali-g720.list
readonly ESTADO=/var/lib/mali-g720
readonly GPU=/sys/devices/platform/soc@0/15000000.gpu
readonly ENTRADA_GRUB=/boot/grub/custom.cfg
readonly COMANDO=/usr/lib/mali-g720/scripts/mali-g720
# Los dueños de los archivos que el driver reemplaza mientras está en uso.
readonly PAQUETES_MESA=(libegl-mesa0 libglx-mesa0 libgbm1 mesa-vulkan-drivers mesa-opencl-icd)

falla() { echo "ERROR: $*" >&2; exit 1; }
# Con «curl | sudo bash» la entrada es el propio guion: apt no la tiene que leer.
instalar_paquetes() { DEBIAN_FRONTEND=noninteractive apt-get install --yes "$@" </dev/null; }

# Todo dentro de una función: si la descarga del guion se corta, bash no ejecuta la mitad.
principal() {
	local sistema retenidos paquete llave
	[[ ${EUID} -eq 0 ]] || falla "hay que correrlo con sudo"
	[[ $(dpkg --print-architecture) == arm64 ]] || falla "el driver es para ARM64"
	# shellcheck source=/dev/null
	sistema=$(. /etc/os-release && echo "${VERSION_CODENAME}")
	[[ ${sistema} == resolute ]] || falla "el driver es para Ubuntu 26.04"
	if [[ -z ${MALI_G720_SIN_PLACA:-} ]]; then
		[[ -d ${GPU} ]] || falla "no se encontró la GPU de la Orange Pi 6 Plus"
		[[ $(uname -r) == 6.19.* ]] || falla "el módulo es para Linux 6.19, no para $(uname -r)"
	fi

	llave=$(mktemp)
	curl -fsSL "${REPOSITORIO}/mali-g720.asc" -o "${llave}"
	install -D -m 0644 "${llave}" "${LLAVE}"
	rm -f "${llave}"
	echo "deb [arch=arm64 signed-by=${LLAVE}] ${REPOSITORIO}/ ./" >"${LISTA}"
	apt-get update </dev/null

	# Primero instalar lo que falte y después retener: un paquete retenido sin instalar no se puede instalar.
	instalar_paquetes --no-upgrade "${PAQUETES_MESA[@]}"
	# Se anota lo que retiene este guion, para que «mali-g720 quitar» lo libere y no toque lo demás.
	install -d -m 0755 "${ESTADO}"
	for paquete in "${PAQUETES_MESA[@]}"; do
		retenidos=$(apt-mark showhold)
		! grep -qx "${paquete}" <<<"${retenidos}" || continue
		apt-mark hold "${paquete}" >/dev/null
		echo "${paquete}" >>"${ESTADO}/retenidos"
	done

	if [[ -n ${MALI_G720_SIN_PLACA:-} ]]; then
		echo "Repositorio agregado y Mesa del sistema retenida."
		return 0
	fi
	[[ -d /lib/modules/$(uname -r)/build ]] || instalar_paquetes "linux-headers-$(uname -r)"
	instalar_paquetes mali-g720
	# Volver a preparar uno ya preparado lo dejaría otra vez en el original: la actualización la hace el paquete.
	if grep -qs mali-g720 "${ENTRADA_GRUB}"; then
		echo "Ya estaba preparado. Las versiones nuevas llegan con «sudo apt upgrade»."
		return 0
	fi
	"${COMANDO}" preparar
	"${COMANDO}" probar --fijar
	echo
	echo "Listo. Reiniciá para usarlo: sudo reboot"
	echo "Para volver al original cuando quieras: sudo mali-g720 volver"
}

principal

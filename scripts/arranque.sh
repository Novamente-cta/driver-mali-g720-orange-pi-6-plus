#!/usr/bin/env bash
# Lo ejecuta systemd, sólo en el arranque con el driver nuevo.
#
#   activar      carga el módulo nuevo y superpone Mesa, sin escribir en el sistema
#   frecuencia   aplica el rango elegido, cuando udev ya terminó con la GPU
#   confirmar    espera al escritorio y anota que el arranque salió bien
#   apagar       lo anota también si se apaga antes, con la GPU sana
set -euo pipefail

# shellcheck source=scripts/comun.sh
source "$(dirname "${BASH_SOURCE[0]}")/comun.sh"

# Segundos para que la Mesa nueva abra la GPU. Menos que TimeoutStartSec del servicio.
readonly ESPERA_MESA=10
# Tiempo para que el escritorio se dibuje. Si la placa se congela antes, vuelve el original.
readonly ESPERA_CONFIRMAR=45

arranco_bien() { [[ -r /sys/module/panthor/version ]] && nodo_gpu >/dev/null; }

confirmar() {
	touch "${PROBADO}"
	[[ $(eleccion) != intento ]] || elegir fijo
}

cargar_modulo() {
	local modulo="${BIBLIOTECA}/modulo/${KERNEL}/panthor.ko"
	local dependencias opciones=()
	# insmod no lee /etc/modprobe.d, y así el módulo original tampoco recibe opciones ajenas.
	[[ ! -s ${OPCIONES} ]] || read -ra opciones <"${OPCIONES}"
	if [[ -f ${modulo} ]]; then
		IFS=, read -ra dependencias <<<"$(modinfo -F depends "${modulo}")"
		if modprobe -a "${dependencias[@]}" && insmod "${modulo}" "${opciones[@]}"; then
			return 0
		fi
	fi
	aviso "no se pudo cargar el módulo nuevo: se usa el original"
	modprobe panthor
	return 1
}

superponer_mesa() {
	local archivo
	if [[ -d ${MESA_EN_ESPERA} ]]; then
		rm -rf "${MESA}"
		mv "${MESA_EN_ESPERA}" "${MESA}"
	fi
	[[ -d ${MESA} ]] || return 0
	for archivo in "${BIBLIOTECAS_MESA[@]}"; do
		[[ -f ${MESA}/${archivo} && -f ${SISTEMA}/${archivo} ]] || {
			aviso "Mesa incompleta (${archivo}): se usa la del sistema"
			return 0
		}
	done
	for archivo in "${BIBLIOTECAS_MESA[@]}"; do
		mount --bind "${MESA}/${archivo}" "${SISTEMA}/${archivo}"
	done
	timeout --kill-after=1 "${ESPERA_MESA}" python3 -I "${BIBLIOTECA}/comprobar_mesa.py" "$(nodo_gpu)" || {
		aviso "la Mesa nueva no puede abrir la GPU: se usa la del sistema"
		for archivo in "${BIBLIOTECAS_MESA[@]}"; do umount "${SISTEMA}/${archivo}"; done
	}
}

case ${1:-} in
activar)
	# Sin el módulo nuevo tampoco se cambia Mesa: queda todo como estaba.
	! cargar_modulo || superponer_mesa
	;;
frecuencia)
	# Sin el módulo nuevo se respeta lo que haya puesto el sistema.
	[[ ! -r /sys/module/panthor/version ]] || aplicar_frecuencia
	;;
apagar)
	# Un apagado ordenado antes de confirmar no es una falla.
	! arranco_bien || confirmar
	;;
confirmar)
	sleep "${ESPERA_CONFIRMAR}"
	arranco_bien || falla "el driver nuevo no quedó funcionando: el próximo arranque es el original"
	confirmar
	# Sólo acá: un apagado antes de tiempo no alcanza para dejarlo fijo.
	if [[ -f ${FIJAR_AL_CONFIRMAR} ]]; then
		elegir fijo
		rm -f "${FIJAR_AL_CONFIRMAR}"
	fi
	;;
*) falla "uso: $0 activar|frecuencia|confirmar|apagar" ;;
esac

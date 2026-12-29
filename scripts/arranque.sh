#!/usr/bin/env bash
# Lo ejecuta systemd, sólo en el arranque con el driver nuevo.
#
#   activar      carga el módulo nuevo y superpone Mesa, sin escribir en el sistema
#   frecuencia   aplica el rango elegido, cuando udev ya terminó con la GPU
#   apagar       si la GPU terminó sana y se eligió mantener, arma el próximo arranque
set -euo pipefail

# shellcheck source=scripts/comun.sh
source "$(dirname "${BASH_SOURCE[0]}")/comun.sh"

# Segundos para que la Mesa nueva abra la GPU. Menos que TimeoutStartSec del servicio.
readonly ESPERA_MESA=10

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
	if [[ -f ${ESTADO}/mantener ]] && nodo_gpu >/dev/null; then
		grub-reboot "${NOMBRE}-nuevo"
		sync /boot/grub/grubenv
	fi
	;;
*) falla "uso: $0 activar|frecuencia|apagar" ;;
esac

#!/usr/bin/env bash
# Lo ejecuta systemd, sólo en el arranque con el driver nuevo.
#
#   activar   carga el módulo nuevo y superpone Mesa, sin escribir en el sistema
#   apagar    si la GPU terminó sana y se eligió mantener, arma el próximo arranque
set -euo pipefail

# shellcheck source=scripts/comun.sh
source "$(dirname "${BASH_SOURCE[0]}")/comun.sh"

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
	[[ -d ${BIBLIOTECA}/mesa ]] || return 0
	for archivo in "${BIBLIOTECAS_MESA[@]}"; do
		[[ -f ${BIBLIOTECA}/mesa/${archivo} && -f ${SISTEMA}/${archivo} ]] || {
			aviso "Mesa incompleta (${archivo}): se usa la del sistema"
			return 0
		}
	done
	for archivo in "${BIBLIOTECAS_MESA[@]}"; do
		mount --bind "${BIBLIOTECA}/mesa/${archivo}" "${SISTEMA}/${archivo}"
	done
}

case ${1:-} in
activar)
	# Sin el módulo nuevo tampoco se cambia Mesa: queda todo como estaba.
	! cargar_modulo || superponer_mesa
	;;
apagar)
	if [[ -f ${ESTADO}/mantener ]] && nodo_gpu >/dev/null; then
		grub-reboot "${NOMBRE}-nuevo"
		sync /boot/grub/grubenv
	fi
	;;
*) falla "uso: $0 activar|apagar" ;;
esac

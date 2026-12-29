#!/usr/bin/env bash
# Vuelta atrás automática si el módulo nuevo impide usar la placa.
#
#   iniciar     antes de cargar los drivers: cuenta el arranque y, si los
#               anteriores no se confirmaron, saca el módulo nuevo.
#   confirmar   con el sistema ya en marcha: la GPU responde, el módulo sirve.
set -euo pipefail

# shellcheck source=scripts/comun.sh
source "$(dirname "${BASH_SOURCE[0]}")/comun.sh"

readonly INTENTOS_MAXIMOS=2
KERNEL=$(uname -r)
readonly KERNEL

version_instalada() {
	dkms status "${PAQUETE}" -k "${KERNEL}" | sed -n "s|^${PAQUETE}/\([^,:]*\).*: installed.*|\1|p" | head -n 1
}

iniciar() {
	local intentos=0 version
	[[ ! -f ${ESTADO}/confirmado ]] || return 0

	[[ ! -s ${ESTADO}/intentos ]] || read -r intentos <"${ESTADO}/intentos"
	if ((intentos < INTENTOS_MAXIMOS)); then
		echo $((intentos + 1)) >"${ESTADO}/intentos"
		sync "${ESTADO}/intentos"
		return 0
	fi

	version=$(version_instalada)
	[[ -n ${version} ]] || return 0
	aviso "${intentos} arranques sin confirmar: se vuelve al driver original"
	dkms uninstall "${PAQUETE}/${version}" -k "${KERNEL}"
	date --iso-8601=seconds >"${ESTADO}/revertido"
	sync "${ESTADO}/revertido"
}

confirmar() {
	local version nodo
	[[ -r /sys/module/panthor/version ]] || falla "está cargado el driver original"
	version=$(</sys/module/panthor/version)
	nodo=$(nodo_gpu) || falla "la GPU no tiene nodo DRM"

	echo "${version}" >"${ESTADO}/confirmado"
	rm -f "${ESTADO}/intentos"
	echo "driver ${version} confirmado en ${nodo}"
}

case ${1:-} in
iniciar) iniciar ;;
confirmar) confirmar ;;
*) falla "uso: $0 iniciar|confirmar" ;;
esac

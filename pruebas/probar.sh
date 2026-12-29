#!/usr/bin/env bash
# Pruebas sobre la GPU real. Guardá tu trabajo antes: si el driver falla, la pantalla se congela.
#
#   sudo pruebas/probar.sh carga [segundos]     estabilidad y memoria, con más procesos que ranuras
#   sudo pruebas/probar.sh rendimiento          cuadros por segundo a la frecuencia más alta
#   sudo pruebas/probar.sh reset soft|hard      provoca un reinicio de la GPU y verifica que vuelva
set -euo pipefail

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/comun.sh
source "${RAIZ}/scripts/comun.sh"

# El firmware atiende 8 grupos a la vez: con más procesos hay que rotarlos.
readonly PROCESOS=12
readonly DESCANSO_MS=25
readonly FALLAS='panthor.*(timed ?out|timeout|Failed|unusable|fault|Soft reset)'

[[ ${EUID} -eq 0 ]] || falla "hay que correrlo con sudo"
[[ -d ${GPU} ]] || falla "estas pruebas son para la Orange Pi 6 Plus"
nodo_gpu >/dev/null || falla "la GPU no está disponible"

trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT
cc -std=c11 -O2 -Wall -Wextra -Werror -o "${trabajo}/carga_gl" "${RAIZ}/pruebas/carga_gl.c" -lEGL -lGLESv2
desde=$(date '+%Y-%m-%d %H:%M:%S')

registro() { journalctl --dmesg --since "${desde}" --no-pager; }

sin_fallas() {
	if registro | grep -iE "${FALLAS}"; then
		falla "el driver registró fallas"
	fi
	nodo_gpu >/dev/null || falla "la GPU desapareció"
}

case ${1:-} in
carga)
	"${trabajo}/carga_gl" "${PROCESOS}" "${2:-60}" "${DESCANSO_MS}"
	sin_fallas
	;;
rendimiento)
	"${trabajo}/carga_gl" 1 10
	echo "frecuencia real al terminar: $(python3 -I "${RAIZ}/pruebas/nivel_real.py")"
	sin_fallas
	;;
reset)
	[[ ${2:-} == soft || ${2:-} == hard ]] || falla "uso: $0 reset soft|hard"
	control=$(compgen -G '/sys/kernel/debug/dri/*/sky1_reset' | head -n 1) ||
		falla "el módulo cargado no es el de este repositorio"
	"${trabajo}/carga_gl" "${PROCESOS}" 8 "${DESCANSO_MS}" & carga=$!
	sleep 3
	echo "$2" >"${control}"
	resultado=0
	wait "${carga}" || resultado=$?
	[[ ${resultado} -eq 0 || ${resultado} -eq 3 ]] || falla "la carga terminó mal (${resultado})"
	registro | grep "GPU recovered after a $2 reset" || falla "la GPU no se recuperó"
	echo "después del reinicio:"
	"${trabajo}/carga_gl" "${PROCESOS}" 5 "${DESCANSO_MS}"
	;;
*)
	sed -n '2,6s/^# \{0,1\}//p' "${BASH_SOURCE[0]}" >&2
	exit 2
	;;
esac
echo "BIEN"

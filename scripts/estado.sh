#!/usr/bin/env bash
# Muestra qué driver está en uso, a qué frecuencia y si hubo caídas. No cambia nada.
set -euo pipefail

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/comun.sh
source "${RAIZ}/scripts/comun.sh"

exigir_placa
fila() { printf '%-26s %s\n' "$1" "$2"; }
mhz() { echo "$(($(<"$1") / 1000000)) MHz"; }

if [[ -r /sys/module/panthor/version ]]; then
	fila "Módulo" "propio, versión $(</sys/module/panthor/version)"
elif [[ -d /sys/module/panthor ]]; then
	fila "Módulo" "el original del kernel"
else
	falla "el módulo panthor no está cargado"
fi
nodo=$(nodo_gpu) || falla "la GPU no está disponible: el driver la retiró"
fila "Nodo" "${nodo}"
fila "Frecuencia pedida" "$(mhz "${GPU}"/devfreq/15000000.gpu/cur_freq)"
fila "Rango permitido" "$(mhz "${GPU}"/devfreq/15000000.gpu/min_freq) a $(mhz "${GPU}"/devfreq/15000000.gpu/max_freq)"

for parametro in sky1_pdc_latency sky1_l2_cache sky1_hard_reset; do
	[[ ! -r /sys/module/panthor/parameters/${parametro} ]] ||
		fila "${parametro}" "$(</sys/module/panthor/parameters/"${parametro}")"
done

fila "Mesa" "$(dpkg-query -W -f '${Version}' mesa-libgallium 2>/dev/null || echo 'no instalada')"

if [[ ${EUID} -eq 0 ]]; then
	registro=$(journalctl --dmesg --boot --no-pager)
	fila "Caídas en este arranque" "$(grep -cE 'panthor.*(request timedout|Soft reset timeout|Failed to boot MCU)' <<<"${registro}" || true)"
	fila "Recuperaciones" "$(grep -c 'GPU recovered after' <<<"${registro}" || true)"
	fila "Frecuencia real" "$(python3 -I "${RAIZ}/pruebas/nivel_real.py")"
else
	echo "(con sudo muestra también las caídas y la frecuencia real)"
fi

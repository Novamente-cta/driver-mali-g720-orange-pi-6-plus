#!/usr/bin/env bash
# Vuelve al módulo original del kernel y a la versión de Mesa que había.
set -euo pipefail

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/comun.sh
source "${RAIZ}/scripts/comun.sh"

exigir_root

while IFS= read -r version; do
	dkms remove "${PAQUETE}/${version}" --all
	rm -rf "/usr/src/${PAQUETE}-${version}"
done < <(dkms status "${PAQUETE}" | sed -n "s|^${PAQUETE}/\([^,:]*\).*|\1|p" | sort -u)

if [[ -s ${ESTADO}/mesa-anterior ]]; then
	mapfile -t anteriores <"${ESTADO}/mesa-anterior"
	apt-mark unhold "${anteriores[@]%%=*}"
	apt-get install --yes --allow-downgrades "${anteriores[@]}"
	if [[ -s ${ESTADO}/mesa-retenidos ]]; then
		mapfile -t retenidos <"${ESTADO}/mesa-retenidos"
		apt-mark hold "${retenidos[@]}"
	fi
fi

systemctl disable mali-g720-arranque.service mali-g720-confirmar.timer 2>/dev/null || true
rm -f /etc/systemd/system/mali-g720-{arranque,confirmar}.{service,timer}
systemctl daemon-reload
rm -rf "${ESTADO}" "${BIBLIOTECA}"

echo "Listo. El driver original vuelve al reiniciar."

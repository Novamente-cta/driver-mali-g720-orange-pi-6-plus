#!/usr/bin/env bash
# Instala desde el repositorio recién armado, con la firma exigida. Para un contenedor ubuntu:26.04 descartable.
#
#   paquete/probar_instalacion.sh <carpeta del repositorio de APT>
set -euo pipefail

sitio=$(realpath "${1:?falta la carpeta del repositorio de APT}")
export DEBIAN_FRONTEND=noninteractive
# apt baja como «_apt»: tiene que poder leer la carpeta.
chmod -R a+rX "${sitio}"
# El mismo camino que sigue una persona, con el repositorio local y sin la placa.
MALI_G720_REPOSITORIO="file://${sitio}" MALI_G720_SIN_PLACA=1 bash "${sitio}/instalar.sh"
apt-mark showhold | grep -qx mesa-opencl-icd
apt-get install --yes mali-g720
[[ $(readlink -f /usr/sbin/mali-g720) == /usr/lib/mali-g720/scripts/mali-g720 ]]
mali-g720 --help | grep -q preparar
(cd /usr/lib/mali-g720/bibliotecas && sha256sum --check --quiet SHA256SUMS)
faltan=$(find /usr/lib/mali-g720/bibliotecas -type f -name '*.so*' \
	-exec env LD_LIBRARY_PATH=/usr/lib/mali-g720/bibliotecas ldd {} + | grep 'not found' || true)
[[ -z ${faltan} ]] || { echo "ERROR: faltan dependencias:" >&2; echo "${faltan}" >&2; exit 1; }
# «quitar» sin haber preparado libera lo que retuvo «instalar.sh».
# En el contenedor no hay disco que arrancar y el grub-editenv real falla: el arranque se prueba en probar_proteccion.sh.
printf '#!/bin/sh\nexit 0\n' >/usr/local/bin/grub-editenv
chmod +x /usr/local/bin/grub-editenv
mkdir -p /boot/grub && touch /boot/grub/grubenv
mali-g720 quitar
[[ -z $(apt-mark showhold) ]] || { echo "ERROR: quedaron paquetes retenidos:" >&2; apt-mark showhold >&2; exit 1; }
apt-get remove --yes mali-g720
echo "BIEN: se instala y se quita desde el repositorio firmado"

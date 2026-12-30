#!/usr/bin/env bash
# Arma el .deb con el comando, el código del módulo y las bibliotecas de Mesa ya compiladas.
# Corre en un Ubuntu 26.04 ARM64 con dpkg-dev y git.
#
#   paquete/armar.sh <carpeta con las bibliotecas> <carpeta de salida>
set -euo pipefail

repositorio=$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")
bibliotecas=$(realpath "${1:?falta la carpeta de bibliotecas}")
salida=$(realpath -m "${2:?falta la carpeta de salida}")
[[ -f ${bibliotecas}/SHA256SUMS ]] || { echo "ERROR: falta SHA256SUMS en ${bibliotecas}" >&2; exit 1; }

# La versión sube sola con cada cambio: la del módulo más la fecha del commit.
modulo=$(sed -n 's/^#define PANTHOR_SKY1_VERSION[[:space:]]*"\(.*\)"/\1/p' "${repositorio}/kernel/panthor_sky1.h")
[[ -n ${modulo} ]] || { echo "ERROR: no se encontró la versión del módulo" >&2; exit 1; }
momento=$(git -c safe.directory="${repositorio}" -C "${repositorio}" log -1 --format=%ct)
version="${modulo}+$(date -u -d "@${momento}" +%Y%m%d%H%M%S)"

trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT
raiz="${trabajo}/raiz"
propio="${raiz}/usr/lib/mali-g720"
install -d -m 0755 "${raiz}/DEBIAN" "${raiz}/usr/sbin" "${raiz}/usr/share/doc/mali-g720" \
	"${propio}/scripts/systemd" "${propio}/kernel" "${propio}/bibliotecas" "${salida}"
install -m 0755 "${repositorio}"/scripts/{mali-g720,arranque.sh} "${propio}/scripts/"
install -m 0644 "${repositorio}"/scripts/{comun.sh,entrada_grub.py,comprobar_mesa.py} "${propio}/scripts/"
install -m 0644 "${repositorio}"/scripts/systemd/*.service "${propio}/scripts/systemd/"
install -m 0644 "${repositorio}"/kernel/{*.c,*.h,Kbuild,Makefile} "${propio}/kernel/"
cp -r --no-preserve=ownership "${bibliotecas}/." "${propio}/bibliotecas/"
ln -s ../lib/mali-g720/scripts/mali-g720 "${raiz}/usr/sbin/mali-g720"
install -m 0644 "${repositorio}/LICENSE" "${raiz}/usr/share/doc/mali-g720/copyright"
install -m 0755 "${repositorio}"/paquete/{postinst,prerm} "${raiz}/DEBIAN/"

# Las bibliotecas del sistema que enlazan las nuestras, más los paquetes cuyos archivos se superponen.
install -d "${trabajo}/debian"
printf 'Source: mali-g720\n\nPackage: mali-g720\nArchitecture: arm64\n' >"${trabajo}/debian/control"
mapfile -t elf < <(find "${propio}/bibliotecas" -type f -name '*.so*' | sort)
enlazadas=$(cd "${trabajo}" && dpkg-shlibdeps -O --ignore-missing-info -l"${propio}/bibliotecas" "${elf[@]}")
enlazadas=${enlazadas#shlibs:Depends=}
[[ -n ${enlazadas} ]] || { echo "ERROR: dpkg-shlibdeps no encontró dependencias" >&2; exit 1; }

cat >"${raiz}/DEBIAN/control" <<CONTROL
Package: mali-g720
Version: ${version}
Architecture: arm64
Maintainer: Novamente <novamente-cta@users.noreply.github.com>
Section: admin
Priority: optional
Homepage: https://github.com/Novamente-cta/driver-mali-g720-orange-pi-6-plus
Depends: ${enlazadas}, make, gcc, python3, grub2-common, libegl-mesa0, libglx-mesa0, libgbm1, mesa-vulkan-drivers, mesa-opencl-icd
Description: Driver de la GPU Mali-G720 para Orange Pi 6 Plus
 Módulo Panthor y Mesa con OpenGL, Vulkan y OpenCL, instalados al lado del
 driver original. Se activa con «mali-g720 preparar» y vuelve solo al original
 si un arranque no termina bien.
CONTROL
dpkg-deb --root-owner-group --build "${raiz}" "${salida}/mali-g720_${version}_arm64.deb"

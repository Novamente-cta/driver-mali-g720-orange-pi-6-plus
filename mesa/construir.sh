#!/usr/bin/env bash
# Arma los paquetes de Mesa para Ubuntu 26.04 ARM64 a partir de la versión oficial
# y del empaquetado de Ubuntu. Pensado para un contenedor ubuntu:26.04 descartable.
#
#   mesa/construir.sh <carpeta de salida>
set -euo pipefail

readonly MESA=26.3.3
readonly MESA_SHA256=36d5dd6f96244ceb3ab27e93cd20da63c8c57800151d032955d4d7adc81df025
readonly EMPAQUETADO=26.3.2-2ubuntu1
readonly EMPAQUETADO_SHA256=2a6d5d9f45a66773b981ac1e5b3aa5cc767a9773db04edcf11ce6cd450a42410
readonly VERSION="${MESA}-1orangepi6plus1~26.04.1"

salida=$(realpath -m "${1:?falta la carpeta de salida}")
[[ $(dpkg --print-architecture) == arm64 ]] || { echo "ERROR: hay que armarlo en ARM64" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive DEBFULLNAME="Novamente" DEBEMAIL="noreply@github.com"

trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT
cd "${trabajo}"

apt-get update
apt-get install --yes --no-install-recommends ca-certificates curl devscripts equivs xz-utils

curl -fsSLo mesa.tar.xz "https://archive.mesa3d.org/mesa-${MESA}.tar.xz"
curl -fsSLo debian.tar.xz "https://archive.ubuntu.com/ubuntu/pool/main/m/mesa/mesa_${EMPAQUETADO}.debian.tar.xz"
sha256sum --check --strict <<<"${MESA_SHA256}  mesa.tar.xz
${EMPAQUETADO_SHA256}  debian.tar.xz"

mkdir mesa
tar -xf mesa.tar.xz -C mesa --strip-components=1
tar -xf debian.tar.xz -C mesa
cd mesa

# OpenCL queda activo para esta GPU sin tener que exportar RUSTICL_ENABLE.
sed -i 's/-Dgallium-rusticl=true/& -Dgallium-rusticl-enable-drivers=panfrost/' debian/rules
grep -q 'rusticl-enable-drivers=panfrost' debian/rules

# Venus es el driver de Vulkan para máquinas virtuales. Pide venus-protocol-dev, que
# Ubuntu 26.04 no tiene, y en la placa no se usa.
sed -i 's/lavapipe venus/lavapipe/; s/amd swrast virtio/amd swrast/' debian/rules
sed -i '/^ venus-protocol-dev/d' debian/control debian/control.in
if grep -E 'lavapipe venus|swrast virtio' debian/rules || grep venus-protocol debian/control; then
	echo "ERROR: el empaquetado cambió y no se pudo sacar Venus" >&2
	exit 1
fi

# Mesa pide wayland-protocols 1.49 y Ubuntu 26.04 trae 1.47. Son definiciones que se usan
# sólo al compilar: se baja la versión que fija Mesa, con su suma, y no se empaqueta.
apt-get install --yes --no-install-recommends meson
meson subprojects download wayland-protocols
cat >>debian/not-installed <<'FIN'
usr/include/wayland-protocols/*
usr/share/pkgconfig/wayland-protocols.pc
usr/share/wayland-protocols/*
FIN

dch --force-bad-version --distribution resolute --force-distribution --newversion "${VERSION}" \
	"Mesa ${MESA} para la Mali-G720 de la Orange Pi 6 Plus."
mk-build-deps --install --remove --tool 'apt-get --yes --no-install-recommends' debian/control
DEB_BUILD_OPTIONS="nocheck noautodbgsym parallel=$(nproc)" dpkg-buildpackage -b -uc -us

install -d "${salida}"
cp ../*.deb "${salida}/"
cd "${salida}"
sha256sum -- *.deb >SHA256SUMS

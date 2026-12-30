#!/usr/bin/env bash
# Convierte una carpeta con el .deb en un repositorio de APT plano y firmado. La llave privada tiene que estar
# importada en el GNUPGHOME en uso.
#
#   paquete/indexar.sh <carpeta>
set -euo pipefail

repositorio=$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")
cd "${1:?falta la carpeta}"
apt-ftparchive packages . >Packages
gzip -9 -n -k -f Packages
publicacion=$(mktemp)
trap 'rm -f "${publicacion}"' EXIT
apt-ftparchive -o APT::FTPArchive::Release::Origin=Novamente -o APT::FTPArchive::Release::Label=mali-g720 \
	-o APT::FTPArchive::Release::Architectures=arm64 release . >"${publicacion}"
install -m 0644 "${publicacion}" Release
gpg --batch --yes --clearsign -o InRelease Release
gpg --batch --yes --armor --detach-sign -o Release.gpg Release
install -m 0644 "${repositorio}"/paquete/{mali-g720.asc,instalar.sh} .

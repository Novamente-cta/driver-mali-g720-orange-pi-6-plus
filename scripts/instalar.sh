#!/usr/bin/env bash
# Instala el módulo del kernel (DKMS) y, si se le pasan paquetes, Mesa.
#
#   sudo scripts/instalar.sh                    sólo el módulo
#   sudo scripts/instalar.sh --mesa <carpeta>   también los .deb de Mesa de esa carpeta
set -euo pipefail

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/comun.sh
source "${RAIZ}/scripts/comun.sh"

uso() { sed -n '2,5s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; }

carpeta_mesa=""
while (($#)); do
	case $1 in
	--mesa) carpeta_mesa=${2:?falta la carpeta de los paquetes}; shift 2 ;;
	-h | --help) uso; exit 0 ;;
	*) uso >&2; falla "opción desconocida: $1" ;;
	esac
done

exigir_root
exigir_placa
command -v dkms >/dev/null || falla "falta DKMS: apt install dkms"
[[ -d /lib/modules/$(uname -r)/build ]] || falla "faltan los encabezados del kernel $(uname -r)"

instalar_modulo() {
	local version anterior destino
	version=$(version_modulo "${RAIZ}/kernel")
	destino="/usr/src/${PAQUETE}-${version}"

	# Las otras versiones se sacan recién cuando esta compiló.
	if dkms status "${PAQUETE}/${version}" | grep -q .; then
		dkms remove "${PAQUETE}/${version}" --all
	fi
	rm -rf "${destino}"
	install -d "${destino}"
	install -m 0644 "${RAIZ}"/kernel/{*.c,*.h,Kbuild,Makefile,dkms.conf} "${destino}/"
	dkms add "${PAQUETE}/${version}"
	dkms build "${PAQUETE}/${version}" -k "$(uname -r)"

	while IFS= read -r anterior; do
		[[ -n ${anterior} && ${anterior} != "${version}" ]] || continue
		dkms remove "${PAQUETE}/${anterior}" --all
		rm -rf "/usr/src/${PAQUETE}-${anterior}"
	done < <(dkms status "${PAQUETE}" | sed -n "s|^${PAQUETE}/\([^,:]*\).*|\1|p" | sort -u)

	dkms install "${PAQUETE}/${version}" -k "$(uname -r)"
}

instalar_arranque_seguro() {
	install -d -m 0755 "${ESTADO}" "${BIBLIOTECA}"
	install -m 0644 "${RAIZ}/scripts/comun.sh" "${BIBLIOTECA}/"
	install -m 0755 "${RAIZ}/scripts/arranque-seguro.sh" "${BIBLIOTECA}/"
	install -m 0644 "${RAIZ}"/scripts/mali-g720-*.{service,timer} /etc/systemd/system/
	rm -f "${ESTADO}/intentos" "${ESTADO}/confirmado" "${ESTADO}/revertido"
	systemctl daemon-reload
	systemctl enable mali-g720-arranque.service mali-g720-confirmar.timer
}

instalado() {
	[[ $(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null) == installed ]]
}

instalar_mesa() {
	local paquete deb nombres=() debs=()
	[[ -f ${carpeta_mesa}/SHA256SUMS ]] || falla "falta SHA256SUMS en ${carpeta_mesa}"
	(cd "${carpeta_mesa}" && sha256sum --check --quiet SHA256SUMS) ||
		falla "los paquetes de Mesa no coinciden con SHA256SUMS"

	# Los obligatorios y los de desarrollo que ya estén: exigen la misma versión exacta.
	for deb in "${carpeta_mesa}"/*.deb; do
		paquete=$(dpkg-deb -f "${deb}" Package)
		if [[ " ${PAQUETES_MESA[*]} " == *" ${paquete} "* ]] || instalado "${paquete}"; then
			nombres+=("${paquete}")
			debs+=("$(realpath "${deb}")")
		fi
	done
	for paquete in "${PAQUETES_MESA[@]}"; do
		[[ " ${nombres[*]} " == *" ${paquete} "* ]] ||
			falla "falta el paquete ${paquete} en ${carpeta_mesa}"
	done

	# Versiones de partida, para que desinstalar.sh pueda volver a ellas.
	if [[ ! -f ${ESTADO}/mesa-anterior ]]; then
		for paquete in "${nombres[@]}"; do
			! instalado "${paquete}" || dpkg-query -W -f '${Package}=${Version}\n' "${paquete}"
		done >"${ESTADO}/mesa-anterior"
		apt-mark showhold | grep -Fxf <(printf '%s\n' "${nombres[@]}") \
			>"${ESTADO}/mesa-retenidos" || true
	fi
	apt-get install --yes --allow-downgrades --allow-change-held-packages "${debs[@]}"
	# Sin retenerlos, la próxima actualización del sistema volvería a la versión vieja.
	apt-mark hold "${nombres[@]}"
}

instalar_modulo
instalar_arranque_seguro
[[ -z ${carpeta_mesa} ]] || instalar_mesa

echo
echo "Listo. El driver nuevo se activa al reiniciar."
echo "Si dos arranques seguidos no llegan a confirmarse, el tercero vuelve solo al driver original."

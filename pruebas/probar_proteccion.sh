#!/usr/bin/env bash
# Prueba el ciclo completo de la protección en un sistema simulado. No necesita la placa
# instala nada: usa un espacio de nombres propio y archivos descartables.
# shellcheck disable=SC2016 # los programas simulados se escriben sin expandir
set -euo pipefail

if [[ ${1:-} != dentro ]]; then
	espacio=(--mount --propagation private)
	((EUID == 0)) || espacio+=(--user --map-root-user)
	exec unshare "${espacio[@]}" "$(readlink -f "$0")" dentro
fi

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
T=$(mktemp -d)
mount -t tmpfs prueba "${T}"
trap 'umount -R "${T}" 2>/dev/null; rm -rf --one-file-system "${T}"' EXIT
exigir() { "${@:2}" || { echo "FALLÓ: $1" >&2; exit 1; }; echo "bien: $1"; }
exigir_falla() { ! "${@:2}" >/dev/null 2>&1 || { echo "FALLÓ: $1" >&2; exit 1; }; echo "bien: $1"; }

# Raíz simulada: los programas del sistema, más copias de lo que el comando toca.
R=${T}/raiz
mkdir -p "${R}"/{proc,sys,dev/dri,tmp,run,boot/grub,etc/{default,systemd/system},var/lib,repo,falsos} \
	"${R}"/usr/{local/{lib,sbin},lib/aarch64-linux-gnu/gbm} "${R}"/estado
for d in bin sbin lib lib64; do [[ ! -L /$d ]] || cp -P "/$d" "${R}/"; done
for d in /usr/*/; do
	d=${d%/}
	case $d in /usr/local | /usr/lib) continue ;; esac
	mkdir -p "${R}${d}" && mount --rbind "${d}" "${R}${d}"
done
for d in /usr/lib/*; do
	[[ $d != /usr/lib/aarch64-linux-gnu && $d != /usr/lib/modules ]] || continue
	if [[ -d $d && ! -L $d ]]; then mkdir -p "${R}${d}" && mount --rbind "$d" "${R}${d}"
	else cp -P "$d" "${R}${d}"; fi
done
# umount consulta /proc/self/mountinfo; el resto de /proc es simulado.
mkdir "${R}/proc-real" && mount --rbind /proc "${R}/proc-real"
ln -s /proc-real/self "${R}/proc/self"
mount --rbind /dev/null "$(touch "${R}/dev/null" && echo "${R}/dev/null")"
cp -r "${RAIZ}"/{scripts,kernel} "${R}/repo/"

readonly K=6.19.0-simulado
readonly M="${R}/usr/lib/modules/${K}"
readonly L="${R}/usr/lib/aarch64-linux-gnu"
mkdir -p "${M}"/{build,kernel} "${R}/sys/module/panthor" \
	"${R}/sys/devices/platform/soc@0/15000000.gpu/drm/card9" "${R}/mesa/gbm"
readonly D="${R}/sys/devices/platform/soc@0/15000000.gpu/devfreq/15000000.gpu"
mkdir -p "${D}"
echo "350000000 600000000 800000000 1000000000" >"${D}/available_frequencies"
touch "${R}/dev/dri/card9" "${R}/etc/default/grub" "${R}/boot/grub/grubenv"
for a in kernel/panthor.ko modules.dep modules.alias; do echo "original $a" >"${M}/${a}"; done
bibliotecas=(libEGL_mesa.so.0.0.0 libGLX_mesa.so.0.0.0 libgbm.so.1.0.0 gbm/dri_gbm.so
	libvulkan_panfrost.so libRusticlOpenCL.so.1.0.0)
for a in "${bibliotecas[@]}"; do echo "original $a" >"${L}/${a}"; echo "nueva $a" >"${R}/mesa/${a}"; done
echo original >"${L}/libgallium-1.so"
(cd "${R}/mesa" && sha256sum "${bibliotecas[@]}") >"${T}/sumas"
mv "${T}/sumas" "${R}/mesa/SHA256SUMS"
printf 'menuentry "otra" {\n\tlinux /otro x\n}\nmenuentry "la de siempre" --id siempre {\n\tlinux\t/boot/k root=a quiet \n}\n' \
	>"${R}/boot/grub/grub.cfg"

falso() { printf '#!/bin/bash\n%s\n' "$2" >"${R}/falsos/$1"; chmod +x "${R}/falsos/$1"; }
falso uname "case \$1 in -m) echo aarch64;; *) echo ${K};; esac"
falso modinfo "case \"\$*\" in *depends*) echo gpu-sched,drm_exec;; *) echo /usr/lib/modules/${K}/kernel/panthor.ko;; esac"
falso make 'while [[ $1 != -C ]]; do shift; done; echo nuevo >"$2/panthor.ko"'
falso systemctl ':'
falso grub-script-check 'cat >/dev/null'
falso grub-reboot 'echo "$1" >/estado/proximo'
falso grub-editenv 'case "$*" in *unset*) rm -f /estado/proximo;; *) echo "next_entry=$(cat /estado/proximo 2>/dev/null)";; esac'
falso python3 'case "$*" in *comprobar_mesa*) [[ ! -e /estado/mesa_falla ]];; *) exec /usr/bin/python3 "$@";; esac'
falso modprobe 'echo "modprobe $*" >>/estado/modulos'
falso insmod '[[ ! -e /estado/insmod_falla ]] && echo "insmod $*" >>/estado/modulos'

linea() { echo "$1" >"${T}/cmdline"; }
dentro() { chroot "${R}" env PATH=/falsos:/usr/sbin:/usr/bin "$@"; }
mali() { dentro /repo/scripts/mali-g720 "$@"; }
arranque() { dentro /usr/local/lib/mali-g720/arranque.sh "$@"; }
proximo() { [[ $(cat "${R}/estado/proximo" 2>/dev/null || echo original) == "$1" ]]; }
suma() { (cd "${R}" && cat boot/grub/grub.cfg "${M}"/modules.* "${M}/kernel/panthor.ko" "${L}"/lib* "${L}/gbm/dri_gbm.so" | sha256sum); }
# GRUB consume la elección de una sola vez al arrancar.
reiniciar() {
	if [[ -e ${R}/estado/proximo ]]; then linea "BOOT_IMAGE=/boot/k root=a quiet mali_g720=nuevo modprobe.blacklist=panthor"
	else linea "BOOT_IMAGE=/boot/k root=a quiet"; fi
	rm -f "${R}/estado/proximo"
	for a in "${bibliotecas[@]}"; do umount "${L}/${a}" 2>/dev/null || true; done
}

reiniciar
touch "${R}/proc/cmdline" && mount --bind "${T}/cmdline" "${R}/proc/cmdline"
antes=$(suma)

exigir "preparar deja todo listo" mali preparar --mesa /mesa
exigir "preparar no activa nada" proximo original
exigir "preparar no cambia lo original" test "$(suma)" == "${antes}"
exigir_falla "mantener se rechaza sin haber probado" mali mantener

echo "sky1_l2_cache=0" >"${R}/var/lib/mali-g720/opciones"
exigir "probar arma un solo arranque" mali probar
exigir "el próximo es el nuevo" proximo mali-g720-nuevo
reiniciar
exigir "el arranque nuevo se activa" arranque activar
exigir "carga el módulo nuevo con sus opciones" grep -qx "insmod /usr/local/lib/mali-g720/modulo/${K}/panthor.ko sky1_l2_cache=0" "${R}/estado/modulos"
exigir "usa la Mesa nueva" grep -q nueva "${L}/libvulkan_panfrost.so"
exigir "lo original sigue intacto por debajo" mali verificar
exigir "sin mantener, apagar bien vuelve al original" arranque apagar
exigir "el próximo es el original" proximo original

echo 1.0.0 >"${R}/sys/module/panthor/version"
exigir "mantener se acepta con el driver nuevo" mali mantener
exigir_falla "frecuencia rechaza un nivel que no existe" mali frecuencia 600 999
exigir "frecuencia acepta un rango válido" mali frecuencia 600 1000
exigir "y lo aplica" test "$(cat "${D}/min_freq" "${D}/max_freq" | xargs)" == "600000000 1000000000"
echo 600000000 >"${D}/max_freq"
exigir "se vuelve a aplicar al arrancar" arranque frecuencia
exigir "con el máximo elegido" grep -qx 1000000000 "${D}/max_freq"
exigir "apagado ordenado" arranque apagar
exigir "mantener rearma el nuevo" proximo mali-g720-nuevo
reiniciar
exigir "segundo arranque nuevo" arranque activar
reiniciar
exigir "tras un cuelgue, sin apagado ordenado, vuelve el original" grep -vq mali_g720 "${T}/cmdline"
exigir "y lo original no cambió" test "$(suma)" == "${antes}"

mali probar >/dev/null; reiniciar
rm "${R}/dev/dri/card9"
exigir "apagar con la GPU caída" arranque apagar
exigir "no rearma si la GPU se perdió" proximo original
touch "${R}/dev/dri/card9" "${R}/estado/insmod_falla"; : >"${R}/estado/modulos"
exigir "si el módulo nuevo no carga, sigue" arranque activar
exigir "usa el módulo original" grep -qx "modprobe panthor" "${R}/estado/modulos"
exigir "y la Mesa original" grep -q original "${L}/libvulkan_panfrost.so"

rm "${R}/estado/insmod_falla"
exigir "actualizar deja la Mesa en espera" mali actualizar /mesa
exigir "sin tocar la que está en uso" test -d "${R}/usr/local/lib/mali-g720/mesa.en-espera"
mali probar >/dev/null; reiniciar; touch "${R}/estado/mesa_falla"
exigir "si la Mesa nueva no abre la GPU, sigue" arranque activar
exigir "vuelve a la Mesa original" grep -q original "${L}/libvulkan_panfrost.so"
rm "${R}/estado/mesa_falla"
mali probar >/dev/null; reiniciar
exigir "el arranque siguiente la usa" arranque activar
exigir "la Mesa actualizada queda activa" grep -q nueva "${L}/libvulkan_panfrost.so"
exigir "y no queda nada en espera" test ! -e "${R}/usr/local/lib/mali-g720/mesa.en-espera"

reiniciar
echo cambiado >>"${L}/libgbm.so.1.0.0"
exigir_falla "verificar detecta un cambio en lo original" mali verificar
echo "original libgbm.so.1.0.0" >"${L}/libgbm.so.1.0.0"
exigir "quitar" mali quitar
exigir "no queda nada" test -z "$(find "${R}"/{usr/local/lib,usr/local/sbin,var/lib,etc/systemd/system} -mindepth 1)"
exigir "ni la entrada de GRUB" test ! -e "${R}/boot/grub/custom.cfg"
exigir "lo original quedó igual que al principio" test "$(suma)" == "${antes}"
echo "BIEN"

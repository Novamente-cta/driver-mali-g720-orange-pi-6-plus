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
cp -r "${RAIZ}"/{scripts,kernel,paquete} "${R}/repo/"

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
falso make '[[ ! -e /estado/make_falla ]] || exit 1
while [[ $1 != -C ]]; do shift; done; echo nuevo >"$2/panthor.ko"'
falso systemctl ':'
falso grub-script-check 'cat >/dev/null'
falso grub-reboot 'grub-editenv - set "next_entry=$1"'
falso grub-editenv 'E=/boot/grub/grubenv; case $2 in
list) cat "$E" ;;
set) grep -v "^${3%%=*}=" "$E" >"$E.n"; echo "$3" >>"$E.n"; cat "$E.n" >"$E" ;;
unset) grep -v "^$3=" "$E" >"$E.n"; cat "$E.n" >"$E" ;;
*) exit 1 ;; esac; rm -f "$E.n"'
falso sleep ':'
falso python3 'case "$*" in *comprobar_mesa*) [[ ! -e /estado/mesa_falla ]];; *) exec /usr/bin/python3 "$@";; esac'
falso modprobe 'echo "modprobe $*" >>/estado/modulos'
falso insmod '[[ ! -e /estado/insmod_falla ]] && echo "insmod $*" >>/estado/modulos'
falso dpkg-query 'case $2 in
*libRusticl*) echo "mesa-opencl-icd: $2" ;;
*libvulkan*) echo "mesa-vulkan-drivers:arm64: $2" ;;
*) echo "libgbm1:arm64: $2" ;; esac'
falso apt-mark 'H=/estado/retenidos; orden=$1; shift
case $orden in
showhold) cat "$H" ;;
hold) printf "%s\n" "$@" >>"$H" ;;
unhold) for p; do sed -i "/^$p\$/d" "$H"; done ;;
*) exit 1 ;; esac'
# Una retención que ya estaba antes de instalar.
echo libgbm1 >"${R}/estado/retenidos"
retenidos() { sort "${R}/estado/retenidos" | xargs; }

linea() { echo "$1" >"${T}/cmdline"; }
dentro() { chroot "${R}" env PATH=/falsos:/usr/sbin:/usr/bin "$@"; }
mali() { dentro /repo/scripts/mali-g720 "$@"; }
arranque() { dentro /usr/local/lib/mali-g720/arranque.sh "$@"; }
variable() { sed -n "s/^$1=//p" "${R}/boot/grub/grubenv"; }
# Lo mismo que decide la entrada de GRUB: primero la elección de una vez y después la fija.
proximo() {
	local elegido=original
	if [[ -n $(variable next_entry) ]]; then elegido=$(variable next_entry)
	elif [[ $(variable mali_g720) == fijo ]]; then elegido=mali-g720-nuevo; fi
	[[ ${elegido} == "$1" ]]
}
suma() { (cd "${R}" && cat boot/grub/grub.cfg "${M}"/modules.* "${M}/kernel/panthor.ko" "${L}"/lib* "${L}/gbm/dri_gbm.so" | sha256sum); }
# GRUB consume la elección de una sola vez, y anota el intento si el driver nuevo está fijo.
reiniciar() {
	if proximo mali-g720-nuevo; then linea "BOOT_IMAGE=/boot/k root=a quiet mali_g720=nuevo modprobe.blacklist=panthor"
	else linea "BOOT_IMAGE=/boot/k root=a quiet"; fi
	if [[ -n $(variable next_entry) ]]; then dentro grub-editenv - unset next_entry
	elif [[ $(variable mali_g720) == fijo ]]; then dentro grub-editenv - set mali_g720=intento; fi
	for a in "${bibliotecas[@]}"; do umount "${L}/${a}" 2>/dev/null || true; done
}

reiniciar
touch "${R}/proc/cmdline" && mount --bind "${T}/cmdline" "${R}/proc/cmdline"
antes=$(suma)

exigir "preparar deja todo listo" mali preparar --mesa /mesa
exigir "preparar no activa nada" proximo original
exigir "preparar no cambia lo original" test "$(suma)" == "${antes}"
exigir "retiene los paquetes que reemplaza, una sola vez" test "$(retenidos)" == "libgbm1 mesa-opencl-icd mesa-vulkan-drivers"
exigir_falla "fijar se rechaza sin haber probado" mali fijar
exigir "la entrada de GRUB elige sola el driver fijo" grep -q "set default=mali-g720-nuevo" "${R}/boot/grub/custom.cfg"

echo "sky1_l2_cache=0" >"${R}/var/lib/mali-g720/opciones"
exigir "probar arma un solo arranque" mali probar
exigir "el próximo es el nuevo" proximo mali-g720-nuevo
reiniciar
exigir "el arranque nuevo se activa" arranque activar
exigir "carga el módulo nuevo con sus opciones" grep -qx "insmod /usr/local/lib/mali-g720/modulo/${K}/panthor.ko sky1_l2_cache=0" "${R}/estado/modulos"
exigir "usa la Mesa nueva" grep -q nueva "${L}/libvulkan_panfrost.so"
exigir "lo original sigue intacto por debajo" mali verificar
exigir "sin fijarlo, apagar bien vuelve al original" arranque apagar
exigir "el próximo es el original" proximo original
exigir_falla "sin el módulo nuevo no se confirma" arranque confirmar

echo 1.0.0 >"${R}/sys/module/panthor/version"
exigir "el arranque nuevo se confirma" arranque confirmar
exigir "fijar se acepta después de probarlo" mali fijar
exigir_falla "frecuencia rechaza un nivel que no existe" mali frecuencia 600 999
exigir "frecuencia acepta un rango válido" mali frecuencia 600 1000
exigir "y lo aplica" test "$(cat "${D}/min_freq" "${D}/max_freq" | xargs)" == "600000000 1000000000"
echo 600000000 >"${D}/max_freq"
exigir "se vuelve a aplicar al arrancar" arranque frecuencia
exigir "con el máximo elegido" grep -qx 1000000000 "${D}/max_freq"
exigir "queda para el próximo arranque" proximo mali-g720-nuevo
reiniciar
exigir "segundo arranque nuevo" arranque activar
exigir "confirmado" arranque confirmar
reiniciar
exigir "tras un cuelgue trabajando, sigue el nuevo" grep -q mali_g720 "${T}/cmdline"
exigir "actualizar desde el driver nuevo no duplica la entrada" mali actualizar /mesa
exigir "hay una sola" test "$(grep -c "mali_g720=nuevo" "${R}/boot/grub/custom.cfg")" == 1
exigir "actualizar no repite las retenciones" test "$(retenidos)" == "libgbm1 mesa-opencl-icd mesa-vulkan-drivers"
rm -r "${R}/usr/local/lib/mali-g720/mesa.en-espera"
reiniciar
exigir "si se cuelga antes de confirmar, vuelve el original" grep -vq mali_g720 "${T}/cmdline"
exigir "y lo original no cambió" test "$(suma)" == "${antes}"
reiniciar
exigir "sigue el original hasta que se elija otra cosa" grep -vq mali_g720 "${T}/cmdline"
exigir "fijar se acepta desde el original" mali fijar
reiniciar
exigir "vuelve el nuevo" grep -q mali_g720 "${T}/cmdline"
exigir "apagar enseguida, en orden, también confirma" arranque apagar
exigir "el próximo es el nuevo" proximo mali-g720-nuevo
exigir "volver deja el original" mali volver
exigir "el próximo es el original" proximo original

mali fijar >/dev/null; reiniciar
rm "${R}/dev/dri/card9"
exigir "apagar con la GPU caída" arranque apagar
exigir "no confirma si la GPU se perdió" proximo original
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

mali volver >/dev/null; reiniciar
exigir "probar --fijar arma un arranque" mali probar --fijar
reiniciar; arranque activar >/dev/null
exigir "apagar antes de tiempo" arranque apagar
exigir "no alcanza para dejarlo fijo" proximo original
mali probar --fijar >/dev/null; reiniciar; arranque activar >/dev/null
exigir "confirmado el arranque" arranque confirmar
exigir "queda fijo" proximo mali-g720-nuevo
exigir "sin pedido pendiente" test ! -e "${R}/var/lib/mali-g720/fijar-al-confirmar"
mali volver >/dev/null

# El paquete de APT trae los guiones, el módulo y Mesa juntos, y al actualizarse renueva lo instalado.
P="${R}/usr/lib/mali-g720"
I="${R}/usr/local/lib/mali-g720"
mkdir -p "${P}"
cp -r "${R}/repo/scripts" "${R}/repo/kernel" "${P}/"
cp -r "${R}/mesa" "${P}/bibliotecas"
paquete() { dentro /usr/lib/mali-g720/scripts/mali-g720 "$@"; }
mali fijar >/dev/null; reiniciar; arranque activar >/dev/null
exigir "renovar con la misma Mesa" paquete renovar
exigir "no deja nada en espera" test ! -e "${I}/mesa.en-espera"
echo "del paquete" >"${P}/bibliotecas/libvulkan_panfrost.so"
(cd "${P}/bibliotecas" && sha256sum "${bibliotecas[@]}" >SHA256SUMS)
exigir "renovar desde el driver nuevo" paquete renovar
exigir "la Mesa del paquete queda en espera" grep -qx "del paquete" "${I}/mesa.en-espera/libvulkan_panfrost.so"
exigir "sin cambiar la que está en uso" grep -q nueva "${L}/libvulkan_panfrost.so"
exigir "respeta lo elegido" test "$(variable mali_g720)" == intento
exigir "no toca las retenciones" test "$(retenidos)" == "libgbm1 mesa-opencl-icd mesa-vulkan-drivers"
arranque confirmar >/dev/null; reiniciar; arranque activar >/dev/null
exigir "el arranque siguiente usa la del paquete" grep -qx "del paquete" "${L}/libvulkan_panfrost.so"
echo anterior >"${I}/modulo/${K}/panthor.ko"
cp "${R}/boot/grub/custom.cfg" "${T}/entrada"
touch "${R}/estado/make_falla"
exigir "si el módulo no compila, la actualización sigue" paquete renovar
exigir "queda el módulo anterior" grep -qx anterior "${I}/modulo/${K}/panthor.ko"
rm "${R}/estado/make_falla"
cp "${R}/boot/grub/grub.cfg" "${T}/grub.cfg"
echo 'menuentry "otra" {' >"${R}/boot/grub/grub.cfg"
exigir "si no encuentra la entrada de arranque, sigue" paquete renovar
exigir "y conserva la que había" cmp -s "${T}/entrada" "${R}/boot/grub/custom.cfg"
cp "${T}/grub.cfg" "${R}/boot/grub/grub.cfg"
exigir_falla "con el driver preparado, el paquete no se deja quitar" dentro sh /repo/paquete/prerm remove
exigir "pero sí actualizar" dentro sh /repo/paquete/prerm upgrade

reiniciar
echo cambiado >>"${L}/libgbm.so.1.0.0"
exigir_falla "verificar detecta un cambio en lo original" mali verificar
echo "original libgbm.so.1.0.0" >"${L}/libgbm.so.1.0.0"
exigir "quitar" mali quitar
exigir "no queda nada" test -z "$(find "${R}"/{usr/local/lib,usr/local/sbin,var/lib,etc/systemd/system} -mindepth 1)"
exigir "libera lo que retuvo y respeta lo que ya estaba" test "$(retenidos)" == "libgbm1"
exigir "ni la entrada de GRUB" test ! -e "${R}/boot/grub/custom.cfg"
exigir "lo original quedó igual que al principio" test "$(suma)" == "${antes}"
exigir "sin preparar, el paquete se deja quitar" dentro sh /repo/paquete/prerm remove
exigir "renovar sin preparar no instala nada" paquete renovar
exigir "en efecto, nada" test ! -e "${I}"
reiniciar
exigir "preparar desde el paquete" paquete preparar
exigir "usa la Mesa que trae" grep -qx "del paquete" "${I}/mesa/libvulkan_panfrost.so"
exigir "la copia instalada delega en el paquete" dentro /usr/local/lib/mali-g720/mali-g720 preparar
exigir "quitar" paquete quitar
exigir "y lo original sigue igual" test "$(suma)" == "${antes}"

# instalar.sh, lo que corre una persona con «curl ... | sudo bash».
echo VERSION_CODENAME=resolute >"${R}/etc/os-release"
mkdir -p "${R}/etc/apt/sources.list.d"
falso dpkg 'echo arm64'
falso curl 'while [[ $1 != -o ]]; do shift; done; echo llave >"$2"'
falso apt-get 'echo "apt-get $*" >>/estado/apt'
instalar() { dentro bash <"${R}/repo/paquete/instalar.sh"; }
reiniciar
exigir "instalar.sh corre por la entrada estándar" instalar
exigir "agrega el repositorio" grep -q "signed-by=/etc/apt/keyrings/mali-g720.asc" "${R}/etc/apt/sources.list.d/mali-g720.list"
exigir "instala el paquete" grep -qx "apt-get install --yes mali-g720" "${R}/estado/apt"
exigir "retiene la Mesa y lo anota" grep -qx mesa-vulkan-drivers "${R}/var/lib/mali-g720/retenidos"
exigir "deja armado el próximo arranque" proximo mali-g720-nuevo
reiniciar; arranque activar >/dev/null; arranque confirmar >/dev/null
exigir "si sale bien, queda como el de siempre" proximo mali-g720-nuevo
reiniciar; arranque activar >/dev/null
exigir "correrlo de nuevo no falla" instalar
arranque confirmar >/dev/null
exigir "ni deshace lo elegido" proximo mali-g720-nuevo
mali volver >/dev/null; reiniciar
exigir "quitar libera lo que retuvo instalar.sh" paquete quitar
exigir "y queda lo que ya estaba" test "$(retenidos)" == "libgbm1"
echo "BIEN"

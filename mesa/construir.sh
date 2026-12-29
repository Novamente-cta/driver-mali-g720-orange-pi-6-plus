#!/usr/bin/env bash
# Arma las bibliotecas de Mesa para Ubuntu 26.04 ARM64: la versión de desarrollo fijada
# abajo más los parches de mesa/parches. Pensado para un contenedor ubuntu:26.04 descartable.
#
#   mesa/construir.sh <carpeta de salida>
#
# La salida no se instala: scripts/mali-g720 la copia a su propia carpeta y la superpone
# a la del sistema sólo en el arranque de prueba.
set -euo pipefail

readonly BASE=44a9ebbe9aaeace0453740a28a2db275d8d0604d
readonly ORIGEN=https://gitlab.freedesktop.org/mesa/mesa.git
readonly DESTINO=/usr/local/lib/mali-g720/mesa
readonly LLVM=21

repositorio=$(realpath "$(dirname "${BASH_SOURCE[0]}")/..")
salida=$(realpath -m "${1:?falta la carpeta de salida}")
[[ $(dpkg --print-architecture) == arm64 ]] || { echo "ERROR: hay que armarlo en ARM64" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive

trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT

apt-get update
apt-get install --yes --no-install-recommends \
	bindgen binutils bison build-essential ca-certificates ccache cmake flex git glslang-tools \
	"libclang-${LLVM}-dev" "libclang-cpp${LLVM}-dev" "libclc-${LLVM}-dev" "llvm-${LLVM}-dev" \
	"libllvmspirvlib-${LLVM}-dev" libdisplay-info-dev libdrm-dev libelf-dev libexpat1-dev \
	libglvnd-core-dev libudev-dev libwayland-dev libwayland-egl-backend-dev libx11-xcb-dev \
	libxcb-dri3-dev libxcb-glx0-dev libxcb-keysyms1-dev libxcb-present-dev libxcb-randr0-dev \
	libxcb-shm0-dev libxcb-sync-dev libxcb-xfixes0-dev libxext-dev libxfixes-dev libxrandr-dev \
	libxshmfence-dev libxxf86vm-dev libzstd-dev meson ninja-build pkgconf python3-mako \
	python3-packaging python3-yaml rustc rustfmt spirv-tools-dev zlib1g-dev

git init --quiet "${trabajo}/mesa"
cd "${trabajo}/mesa"
git fetch --quiet --depth 1 "${ORIGEN}" "${BASE}"
git checkout --quiet FETCH_HEAD
git -c user.name=mali-g720 -c user.email=noreply@github.com am --quiet "${repositorio}"/mesa/parches/*.patch

# Las bibliotecas se buscan entre ellas en la carpeta del driver, nunca en la del sistema.
export LDFLAGS="-Wl,-rpath,${DESTINO}" PATH="/usr/lib/llvm-${LLVM}/bin:/usr/lib/ccache:${PATH}"
opciones=(
	--buildtype=release -Db_ndebug=true --prefix=/usr --libdir=lib
	'-Dplatforms=x11,wayland' -Dglvnd=enabled -Dglx=dri -Degl=enabled -Dgbm=enabled
	# Sin esto libgbm busca en /usr/lib/gbm, que en Ubuntu no existe, y el escritorio queda en la CPU.
	"-Dgbm-backends-path=${DESTINO}/gbm"
	# Lee su propia configuración (drirc.d). La del sistema es de la Mesa original, y no se toca.
	"-Ddatadir=${DESTINO}"
	# llvmpipe es el respaldo por CPU de las ventanas, como en la Mesa del sistema.
	'-Dgallium-drivers=panfrost,zink,llvmpipe' -Dvulkan-drivers=panfrost
	-Dgallium-rusticl=true -Dgallium-rusticl-enable-drivers=panfrost
	-Dllvm=enabled -Dshared-llvm=enabled -Dvideo-codecs= -Dbuild-tests=false
)
meson setup armado "${opciones[@]}"
ninja -C armado
DESTDIR="${trabajo}/raiz" meson install -C armado --no-rebuild

raiz="${trabajo}/raiz/usr/lib"
rm -rf "${salida}"
install -d "${salida}/gbm" "${salida}/vulkan" "${salida}/drirc.d"
cp "${raiz}"/libgallium-*.so "${raiz}/libvulkan_panfrost.so" "${salida}/"
cp -P "${raiz}"/libEGL_mesa.so.0* "${raiz}"/libGLX_mesa.so.0* "${raiz}"/libgbm.so.1* \
	"${raiz}"/libRusticlOpenCL.so.1* "${salida}/"
cp "${raiz}/gbm/dri_gbm.so" "${salida}/gbm/"
cp "${trabajo}/raiz${DESTINO}"/drirc.d/*.conf "${repositorio}"/mesa/drirc/*.conf "${salida}/drirc.d/"
find "${salida}" -type f -name '*.so*' -exec strip --strip-unneeded {} +

# Todo lo que necesitan tiene que resolverse en un Ubuntu 26.04 con sus bibliotecas.
faltan=$(find "${salida}" -type f -name '*.so*' -exec env LD_LIBRARY_PATH="${salida}" ldd {} + | grep 'not found' || true)
[[ -z ${faltan} ]] || { echo "ERROR: dependencias sin resolver:" >&2; echo "${faltan}" >&2; exit 1; }

grep -qF "${DESTINO}/gbm" "${salida}/libgbm.so.1" || { echo "ERROR: libgbm no busca en ${DESTINO}/gbm" >&2; exit 1; }
for biblioteca in "${salida}"/libgallium-*.so "${salida}/libvulkan_panfrost.so"; do
	grep -qF "${DESTINO}/drirc.d" "${biblioteca}" || {
		echo "ERROR: ${biblioteca##*/} no lee ${DESTINO}/drirc.d" >&2
		exit 1
	}
done

cd "${salida}"
echo "Mesa ${BASE} con $(find "${repositorio}/mesa/parches" -name '*.patch' | wc -l) parches" >VERSION
find . -type f -print0 | sort -z | xargs -0 sha256sum >"${trabajo}/SHA256SUMS"
cp "${trabajo}/SHA256SUMS" .

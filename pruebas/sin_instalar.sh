#!/usr/bin/env bash
# Corre un programa con la Mesa nueva sin instalarla: sólo cambia variables de ese proceso.
#
#   pruebas/sin_instalar.sh <carpeta de Mesa> <programa> [argumentos]
#
# Con GL=panfrost usa el driver nativo de OpenGL en lugar de Zink. Usa el módulo del kernel que
# esté cargado: con el original, una carga exigente puede colgar la GPU igual que hoy.
set -euo pipefail

mesa=$(realpath "${1:?falta la carpeta de Mesa}")
shift
[[ $# -gt 0 ]] || { echo "ERROR: falta el programa" >&2; exit 1; }
(cd "${mesa}" && sha256sum --check --quiet SHA256SUMS)

trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT
cat >"${trabajo}/panfrost.json" <<FIN
{"file_format_version": "1.0.1", "ICD": {"library_path": "${mesa}/libvulkan_panfrost.so", "api_version": "1.4.0"}}
FIN
cat >"${trabajo}/egl.json" <<FIN
{"file_format_version": "1.0.0", "ICD": {"library_path": "${mesa}/libEGL_mesa.so.0"}}
FIN
echo "${mesa}/libRusticlOpenCL.so.1" >"${trabajo}/rusticl.icd"

export LD_LIBRARY_PATH="${mesa}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
# llvmpipe es la referencia de pruebas/vulkan
export VK_DRIVER_FILES="${trabajo}/panfrost.json:/usr/share/vulkan/icd.d/lvp_icd.json"
export __EGL_VENDOR_LIBRARY_FILENAMES="${trabajo}/egl.json" GBM_BACKENDS_PATH="${mesa}/gbm"
export OCL_ICD_VENDORS="${trabajo}" DRIRC_CONFIGDIR="${mesa}/drirc.d"
export MESA_LOADER_DRIVER_OVERRIDE="${GL:-zink}" panvk_enable_gs_xfb=true
export MESA_SHADER_CACHE_DIR="${trabajo}/cache"
"$@"

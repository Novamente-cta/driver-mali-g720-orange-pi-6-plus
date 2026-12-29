#!/usr/bin/env bash
# Compila la comparación de Vulkan. Necesita gcc, glslangValidator y libvulkan-dev.
#
#   pruebas/vulkan/armar.sh <programa de salida>
set -euo pipefail

salida=$(realpath -m "${1:?falta el nombre del programa}")
cd "$(dirname "${BASH_SOURCE[0]}")"
trabajo=$(mktemp -d)
trap 'rm -rf "${trabajo}"' EXIT

lista="${trabajo}/lista.inc"
while read -r nombre archivo opciones; do
	# shellcheck disable=SC2086 # son varias macros
	glslangValidator --quiet --target-env vulkan1.3 -I. ${opciones} --vn "codigo_${nombre}" \
		-o "${trabajo}/${nombre}.h" "${archivo}"
	echo "#include \"${nombre}.h\"" >>"${trabajo}/codigo.inc"
	echo "{\"${nombre}\", codigo_${nombre}, sizeof(codigo_${nombre})}," >>"${lista}"
done <variantes.txt

gcc -std=c17 -O2 -Wall -Wextra -Wno-missing-field-initializers -Werror -I"${trabajo}" -o "${salida}" comparar.c -lvulkan -lm

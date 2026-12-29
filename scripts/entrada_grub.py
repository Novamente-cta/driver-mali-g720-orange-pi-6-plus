"""Copia la entrada de GRUB con la que arrancó el equipo y le agrega el driver nuevo.

Recibe grub.cfg y la línea de arranque del kernel, y escribe por la salida estándar la
entrada nueva y cuándo se elige sola. No modifica nada.
"""
import re
import sys

IDENTIFICADOR = "mali-g720-nuevo"
ARGUMENTOS = "mali_g720=nuevo modprobe.blacklist=panthor"

# GRUB anota que intentó arrancar con el driver nuevo, y el servicio lo confirma cuando el
# escritorio está andando. Un arranque sin confirmar hace que el siguiente sea el original.
ELECCION = f"""if [ "${{mali_g720}}" = fijo -a -z "${{boot_once}}" ]; then
	set default={IDENTIFICADOR}
	set mali_g720=intento
	if [ "${{env_block}}" ]; then
		save_env -f "${{env_block}}" mali_g720
	else
		save_env mali_g720
	fi
fi"""


def entradas(configuracion: str) -> list[list[str]]:
    """Cuerpo de cada menuentry, sin la línea que la abre ni la que la cierra."""
    encontradas, actual, profundidad = [], None, 0
    for linea in configuracion.splitlines():
        if actual is None:
            if re.match(r"\s*menuentry\s", linea) and linea.rstrip().endswith("{"):
                actual, profundidad = [], 1
            continue
        profundidad += linea.rstrip().endswith("{") - (linea.strip() == "}")
        if profundidad == 0:
            encontradas.append(actual)
            actual = None
        else:
            actual.append(linea)
    return encontradas


def argumentos_kernel(cuerpo: list[str]) -> list[str]:
    for linea in cuerpo:
        partes = linea.split()
        if partes and partes[0] == "linux":
            return partes[1:]
    return []


def main() -> int:
    ruta = sys.argv[1]
    # También se puede generar desde el arranque nuevo, que ya trae los argumentos propios.
    arranque = [a for a in sys.argv[2].split() if a not in ARGUMENTOS.split()]
    kernel = arranque[0].removeprefix("BOOT_IMAGE=")
    with open(ruta, encoding="utf-8") as archivo:
        for cuerpo in entradas(archivo.read()):
            if argumentos_kernel(cuerpo) != [kernel, *arranque[1:]]:
                continue
            print("# Generado por mali-g720. Se saca con «mali-g720 quitar».")
            print(f'menuentry "Driver nuevo de la Mali-G720" --id {IDENTIFICADOR} {{')
            for linea in cuerpo:
                es_kernel = linea.split()[:1] == ["linux"]
                print(f"{linea.rstrip()} {ARGUMENTOS}" if es_kernel else linea)
            print("}")
            print(ELECCION)
            return 0
    print("ninguna entrada de GRUB coincide con el arranque actual", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())

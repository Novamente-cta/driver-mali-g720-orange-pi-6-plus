"""Frecuencia de la GPU según el firmware de energía del CIX Sky1.

Sólo lectura. El driver puede creer que fijó una frecuencia que el firmware
nunca aplicó; este valor es el que el firmware publica en la memoria que
comparte con el sistema, el mismo que consulta el driver del fabricante.
"""
import mmap
import os
import struct

PAGINA_COMPARTIDA = 0x065A0000
NIVEL_GPU = 0x8C


def nivel_mhz() -> int:
    descriptor = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
    try:
        with mmap.mmap(descriptor, mmap.PAGESIZE, mmap.MAP_SHARED, mmap.PROT_READ,
                       offset=PAGINA_COMPARTIDA) as pagina:
            return memoryview(pagina).cast("I")[NIVEL_GPU // struct.calcsize("I")]
    finally:
        os.close(descriptor)


if __name__ == "__main__":
    print(f"{nivel_mhz()} MHz")

#!/usr/bin/env python3
"""Comprueba que la Mesa superpuesta pueda abrir la GPU, antes de que arranque el escritorio.

    comprobar_mesa.py <nodo de la GPU>

Crea un dispositivo GBM, que es lo primero que pide un compositor. Si falla, el escritorio dibujaría
todo con la CPU y las ventanas se quedarían sin OpenGL. Sale con 0 si se pudo y con 1 si no.
"""
import ctypes
import os
import sys


def main():
    gbm = ctypes.CDLL("libgbm.so.1")
    gbm.gbm_create_device.restype = ctypes.c_void_p
    gbm.gbm_device_get_backend_name.restype = ctypes.c_char_p
    nodo = os.open(sys.argv[1], os.O_RDWR | os.O_CLOEXEC)
    dispositivo = gbm.gbm_create_device(nodo)
    if not dispositivo:
        sys.exit(f"ERROR: libgbm no pudo abrir {sys.argv[1]}")
    print("GBM:", gbm.gbm_device_get_backend_name(ctypes.c_void_p(dispositivo)).decode())


if __name__ == "__main__":
    main()

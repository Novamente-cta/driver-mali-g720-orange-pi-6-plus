#!/usr/bin/env python3
"""Comprueba que OpenCL calcula bien en la GPU. No compila nada en la placa: usa ctypes.

    RUSTICL_ENABLE=panfrost python3 -I pruebas/opencl.py

Cada elemento hace una cuenta entera y suma uno a un contador compartido. El resultado se compara
con la misma cuenta hecha por la CPU. Devuelve 0 si coincide y 1 si no.
"""
import ctypes as c
import sys

ELEMENTOS = 65536
VUELTAS = 64
MASCARA = 0xFFFFFFFF
MULTIPLICADOR, INCREMENTO = 1664525, 1013904223

CL_DEVICE_TYPE_GPU = 1 << 2
CL_DEVICE_NAME, CL_DEVICE_VERSION = 0x102B, 0x102F
CL_PROGRAM_BUILD_LOG = 0x1183
CL_MEM_READ_WRITE, CL_MEM_COPY_HOST_PTR = 1 << 0, 1 << 5
CL_TRUE = 1

NUCLEO = f"""
kernel void cuenta(global uint *salida, volatile global int *contador) {{
    uint x = get_global_id(0);
    for (int i = 0; i < {VUELTAS}; i++)
        x = x * {MULTIPLICADOR}u + {INCREMENTO}u;
    salida[get_global_id(0)] = x;
    atomic_inc(contador);
}}
""".encode()

cl = c.CDLL("libOpenCL.so.1")
for nombre in ("clCreateContext", "clCreateCommandQueueWithProperties", "clCreateProgramWithSource",
               "clCreateKernel", "clCreateBuffer"):
    getattr(cl, nombre).restype = c.c_void_p


def controlar(rc, paso):
    if rc != 0:
        sys.exit(f"ERROR: {paso} devolvió {rc}")


def crear(nombre, *argumentos):
    rc = c.c_int()
    objeto = getattr(cl, nombre)(*argumentos, c.byref(rc))
    controlar(rc.value, nombre)
    return c.c_void_p(objeto)


def texto(dispositivo, dato):
    valor = c.create_string_buffer(256)
    controlar(cl.clGetDeviceInfo(dispositivo, dato, c.c_size_t(len(valor)), valor, None), "clGetDeviceInfo")
    return valor.value.decode().strip()


def esperado(x):
    for _ in range(VUELTAS):
        x = (x * MULTIPLICADOR + INCREMENTO) & MASCARA
    return x


def main():
    plataforma, dispositivo = c.c_void_p(), c.c_void_p()
    controlar(cl.clGetPlatformIDs(1, c.byref(plataforma), None), "clGetPlatformIDs")
    controlar(cl.clGetDeviceIDs(plataforma, c.c_uint64(CL_DEVICE_TYPE_GPU), 1, c.byref(dispositivo), None),
              "clGetDeviceIDs (¿falta RUSTICL_ENABLE=panfrost?)")
    print(texto(dispositivo, CL_DEVICE_NAME), "|", texto(dispositivo, CL_DEVICE_VERSION))

    contexto = crear("clCreateContext", None, 1, c.byref(dispositivo), None, None)
    cola = crear("clCreateCommandQueueWithProperties", contexto, dispositivo, None)
    fuente = c.c_char_p(NUCLEO)
    programa = crear("clCreateProgramWithSource", contexto, 1, c.byref(fuente), None)
    if cl.clBuildProgram(programa, 1, c.byref(dispositivo), None, None, None) != 0:
        registro = c.create_string_buffer(8192)
        cl.clGetProgramBuildInfo(programa, dispositivo, CL_PROGRAM_BUILD_LOG, c.c_size_t(len(registro)), registro, None)
        sys.exit("ERROR: el núcleo no compiló\n" + registro.value.decode(errors="replace"))
    nucleo = crear("clCreateKernel", programa, b"cuenta")

    salida, contador = (c.c_uint32 * ELEMENTOS)(), c.c_int32(0)
    memorias = [crear("clCreateBuffer", contexto, c.c_uint64(CL_MEM_READ_WRITE | CL_MEM_COPY_HOST_PTR),
                      c.c_size_t(c.sizeof(dato)), c.byref(dato)) for dato in (salida, contador)]
    for i, memoria in enumerate(memorias):
        controlar(cl.clSetKernelArg(nucleo, i, c.c_size_t(c.sizeof(memoria)), c.byref(memoria)), "clSetKernelArg")
    total = c.c_size_t(ELEMENTOS)
    controlar(cl.clEnqueueNDRangeKernel(cola, nucleo, 1, None, c.byref(total), None, 0, None, None),
              "clEnqueueNDRangeKernel")
    for memoria, dato in zip(memorias, (salida, contador)):
        controlar(cl.clEnqueueReadBuffer(cola, memoria, CL_TRUE, c.c_size_t(0), c.c_size_t(c.sizeof(dato)),
                                         c.byref(dato), 0, None, None), "clEnqueueReadBuffer")

    distintos = sum(salida[i] != esperado(i) for i in range(ELEMENTOS))
    print(f"cuentas distintas: {distintos} de {ELEMENTOS}")
    print(f"contador: {contador.value} de {ELEMENTOS}")
    bien = distintos == 0 and contador.value == ELEMENTOS
    print("BIEN" if bien else "MAL")
    return 0 if bien else 1


if __name__ == "__main__":
    sys.exit(main())

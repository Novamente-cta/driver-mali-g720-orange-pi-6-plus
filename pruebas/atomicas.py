"""Comprueba que las operaciones atómicas de la GPU cuenten bien.

    python3 -I pruebas/atomicas.py

Usa el OpenGL ES del sistema, sin ventana y sin instalar nada. Sale con 0 si la cuenta da bien y con 1 si no.
Con el módulo Panthor original de la placa da todo cero: ver docs/diagnostico.md.
"""

import ctypes as C
import sys

INVOCACIONES = 1024
POR_GRUPO = 16
ENTEROS_ANTES = 16  # suma, máximo y relleno hasta la siguiente línea de caché
# Distingue «la atómica devolvió cero» de «el sombreador no corrió»
MARCA = 1000

EGL_PLATFORM_SURFACELESS_MESA = 0x31DD
EGL_OPENGL_ES_API = 0x30A0
EGL_CONTEXT_MAJOR_VERSION, EGL_CONTEXT_MINOR_VERSION, EGL_NONE = 0x3098, 0x30FB, 0x3038
GL_RENDERER, GL_VERSION = 0x1F01, 0x1F02
GL_COMPUTE_SHADER, GL_LINK_STATUS = 0x91B9, 0x8B82
GL_SHADER_STORAGE_BUFFER, GL_DYNAMIC_READ = 0x90D2, 0x88E9
GL_ALL_BARRIER_BITS, GL_MAP_READ_BIT = 0xFFFFFFFF, 1

FUENTE = f"""#version 310 es
layout(local_size_x = {POR_GRUPO}) in;
layout(std430, binding = 0) buffer B {{
   uint suma, maximo, relleno[{ENTEROS_ANTES - 2}], previo[{INVOCACIONES}];
}};
void main() {{
   uint i = gl_GlobalInvocationID.x;
   previo[i] = atomicAdd(suma, 1u) + {MARCA}u;
   atomicMax(maximo, i);
}}""".encode()


def exigir(condicion, que):
    if not condicion:
        sys.exit(f"ERROR: {que}")


def abrir_contexto():
    egl = C.CDLL("libEGL.so.1")
    egl.eglGetPlatformDisplay.restype = egl.eglCreateContext.restype = C.c_void_p
    pantalla = C.c_void_p(egl.eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, None, None))
    exigir(egl.eglInitialize(pantalla, None, None), "EGL no arrancó")
    exigir(egl.eglBindAPI(EGL_OPENGL_ES_API), "no hay OpenGL ES")
    version = (C.c_int * 5)(EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 1, EGL_NONE)
    contexto = C.c_void_p(egl.eglCreateContext(pantalla, None, None, version))
    exigir(contexto.value and egl.eglMakeCurrent(pantalla, None, None, contexto), "no hay contexto de OpenGL ES 3.1")


def main():
    abrir_contexto()
    gl = C.CDLL("libGLESv2.so.2")
    gl.glGetString.restype = C.c_char_p
    gl.glMapBufferRange.restype = C.c_void_p
    print(gl.glGetString(GL_RENDERER).decode(), "|", gl.glGetString(GL_VERSION).decode())

    sombreador = gl.glCreateShader(GL_COMPUTE_SHADER)
    gl.glShaderSource(sombreador, 1, C.byref(C.c_char_p(FUENTE)), None)
    gl.glCompileShader(sombreador)
    programa = gl.glCreateProgram()
    gl.glAttachShader(programa, sombreador)
    gl.glLinkProgram(programa)
    enlazado = C.c_int()
    gl.glGetProgramiv(programa, GL_LINK_STATUS, C.byref(enlazado))
    exigir(enlazado.value, "el sombreador no compiló")

    enteros = C.c_uint * (ENTEROS_ANTES + INVOCACIONES)
    bufer = C.c_uint()
    gl.glGenBuffers(1, C.byref(bufer))
    gl.glBindBufferBase(GL_SHADER_STORAGE_BUFFER, 0, bufer)
    gl.glBufferData(GL_SHADER_STORAGE_BUFFER, C.c_ssize_t(C.sizeof(enteros)), enteros(), GL_DYNAMIC_READ)
    gl.glUseProgram(programa)
    gl.glDispatchCompute(INVOCACIONES // POR_GRUPO, 1, 1)
    gl.glMemoryBarrier(GL_ALL_BARRIER_BITS)
    gl.glFinish()

    lectura = gl.glMapBufferRange(
        GL_SHADER_STORAGE_BUFFER, C.c_ssize_t(0), C.c_ssize_t(C.sizeof(enteros)), GL_MAP_READ_BIT)
    exigir(lectura, "no se pudo leer el resultado")
    exigir(gl.glGetError() == 0, "OpenGL informó un error")
    datos = enteros.from_address(lectura)
    previos = datos[ENTEROS_ANTES:]
    exigir(min(previos) >= MARCA, "el sombreador no corrió")

    print(f"suma: {datos[0]} de {INVOCACIONES}")
    print(f"máximo: {datos[1]} de {INVOCACIONES - 1}")
    print(f"valores previos distintos: {len(set(previos))} de {INVOCACIONES}")
    bien = datos[0] == INVOCACIONES and datos[1] == INVOCACIONES - 1 and len(set(previos)) == INVOCACIONES
    print("BIEN" if bien else "MAL: las operaciones atómicas no funcionan")
    return 0 if bien else 1


if __name__ == "__main__":
    sys.exit(main())

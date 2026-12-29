// SPDX-License-Identifier: MIT
/*
 * Limita la memoria de geometría de un programa, para obligar a la GPU a dibujar por partes.
 *
 *   cc -shared -fPIC -O2 -o poca_memoria.so pruebas/poca_memoria.c $(pkg-config --cflags libdrm)
 *   TROZOS=6 LD_PRELOAD=./poca_memoria.so ./geometria_gl 1500 24 4 0
 *
 * CUIDADO: provoca una falla conocida que cuelga la GPU por segundos. Cerrá todo antes de usarlo, y no
 * le des a la prueba más prioridad que al escritorio: así se cayó la sesión gráfica (docs/resultados.md).
 *
 * TROZOS es la cantidad máxima de trozos de 2 MiB que el driver le puede pedir al kernel.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdarg.h>
#include <stdlib.h>
#include <drm/drm.h>
#include <drm/panthor_drm.h>

int ioctl(int archivo, unsigned long pedido, ...)
{
	static int (*original)(int, unsigned long, ...);
	const char *trozos = getenv("TROZOS");
	va_list lista;
	void *dato;

	va_start(lista, pedido);
	dato = va_arg(lista, void *);
	va_end(lista);
	if (!original)
		*(void **)&original = dlsym(RTLD_NEXT, "ioctl");
	if (trozos && pedido == DRM_IOCTL_PANTHOR_TILER_HEAP_CREATE) {
		struct drm_panthor_tiler_heap_create *memoria = dato;

		memoria->max_chunks = (unsigned int)atoi(trozos);
		if (memoria->initial_chunk_count > memoria->max_chunks)
			memoria->initial_chunk_count = memoria->max_chunks;
	}
	return original(archivo, pedido, dato);
}

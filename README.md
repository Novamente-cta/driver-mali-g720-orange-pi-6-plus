# Driver Mali-G720 para Orange Pi 6 Plus

Driver de la GPU Mali-G720 (Immortalis MC10) de la **Orange Pi 6 Plus** (CIX Sky1, CD8180) para Linux.
Reemplaza al módulo Panthor que trae el kernel, que en esta placa se cuelga y obliga a reiniciar, y actualiza Mesa.

> **Estado: en prueba.** El módulo compila sin advertencias. Todavía no tiene horas de uso acumuladas en la placa.
> Los resultados medidos se publican en [docs/resultados.md](docs/resultados.md).

## Qué incluye

| Parte | Versión | Qué da |
| --- | --- | --- |
| Módulo del kernel `panthor` | 1.0.0, para Linux 6.19 | Estabilidad, recuperación sin reiniciar, frecuencia real |
| Mesa | 26.3.3 | OpenGL, Vulkan y OpenCL |

| API | Versión | Driver |
| --- | --- | --- |
| Vulkan | 1.4 | PanVK |
| OpenGL ES | 3.1 | Panfrost |
| OpenGL | 3.1 | Panfrost |
| OpenCL | 3.0 | Rusticl |

**OpenGL 4.x no está disponible para esta GPU.** Panfrost no implementa sombreadores de geometría ni teselación, y es
el único driver libre de OpenGL para ella. Lo que necesite más que OpenGL 3.1 tiene que usar Vulkan.

## Qué corrige

1. **La GPU corría siempre a 1000 MHz.** El driver original cambiaba el reloj del bus y nunca le pedía el nivel al
   firmware de energía. `cur_freq` mostraba 600 MHz mientras el firmware informaba 1000.
2. **La latencia de encendido de los núcleos quedaba en cero.** El driver del fabricante la programa antes de cada
   reinicio de la GPU; Panthor no lo hacía.
3. **Una falla del firmware dejaba la placa sin GPU.** Ahora, si el reinicio normal no alcanza, se usa la línea de
   reset del chip y la sesión sigue.
4. **La caché L2 de la GPU estaba anulada.** Se activa, y se evita la caché del sistema, que las pantallas no ven.
5. **Dos niveles de frecuencia no eran frecuencias.** 72 y 216 MHz codifican cuántos núcleos encender. Se descartan.
6. **Faltaban 30 correcciones** de Panthor ya aceptadas en el kernel oficial.

El detalle y la evidencia están en [docs/diagnostico.md](docs/diagnostico.md).

## Requisitos

- Orange Pi 6 Plus con un kernel **6.19** para Sky1 y sus encabezados. Probado con `6.19.4-sky1-latest.r2`.
- `dkms` y un compilador de C.
- Para los paquetes de Mesa, **Ubuntu 26.04** (o Armbian con esa base) ARM64.

## Instalar

```bash
git clone https://github.com/Novamente-cta/driver-mali-g720-orange-pi-6-plus.git
cd driver-mali-g720-orange-pi-6-plus
sudo scripts/instalar.sh
sudo reboot
```

Para instalar también Mesa, bajá los paquetes de la [última versión](../../releases/latest) a una carpeta y pasala:

```bash
sudo scripts/instalar.sh --mesa ./paquetes
```

El módulo original no se borra. Si dos arranques seguidos no llegan a confirmarse, el tercero vuelve solo al original.

> No suspendas el equipo con este driver: ese camino todavía no está probado.

## Usar

```bash
sudo scripts/estado.sh                      # driver en uso, frecuencia pedida y real, caídas
sudo pruebas/probar.sh carga 60             # estabilidad y memoria
sudo pruebas/probar.sh rendimiento
sudo pruebas/probar.sh reset hard           # provoca un reinicio de la GPU y verifica que vuelva
sudo scripts/desinstalar.sh                 # vuelve al driver y a la versión de Mesa de antes
```

### Opciones del módulo

Se ponen en `/etc/modprobe.d/panthor.conf`, por ejemplo `options panthor sky1_l2_cache=0`.

| Opción | Valor inicial | Para qué |
| --- | --- | --- |
| `sky1_pdc_latency` | `0xffffff` | Latencia de encendido de los núcleos. `0` es lo que hacía el driver original |
| `sky1_l2_cache` | `1` | Caché L2 de la GPU |
| `sky1_hard_reset` | `1` | Recuperación por la línea de reset |

## Origen y licencia

El módulo deriva de **Panthor**, de Collabora, Arm, Linaro y sus colaboradores, con la integración de Sky1 de CIX y del
proyecto [Sky1-Linux](https://github.com/Sky1-Linux). Cada archivo conserva su encabezado: GPL-2.0 o MIT.
Los scripts y las pruebas de este repositorio son MIT. El origen de cada cambio está en [docs/origen.md](docs/origen.md).

Este proyecto no pertenece a Orange Pi, CIX ni Arm.

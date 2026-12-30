# Driver Mali-G720 para Orange Pi 6 Plus

Driver de la GPU Mali-G720 (Immortalis MC10) de la **Orange Pi 6 Plus** (CIX Sky1, CD8180) para Linux.
Se usa en lugar del módulo Panthor que trae el kernel, que en esta placa se cuelga y obliga a reiniciar, y actualiza Mesa.

> **Estado: en prueba.** Arranca y pasa las pruebas en la placa. Todavía no tiene horas de uso acumuladas.
> Los resultados medidos se publican en [docs/resultados.md](docs/resultados.md).

## Qué incluye

| Parte | Versión | Qué da |
| --- | --- | --- |
| Módulo del kernel `panthor` | 1.0.0, para Linux 6.19 | Estabilidad, recuperación sin reiniciar, frecuencia real |
| Mesa | Desarrollo de la 27.0, con [25 parches](mesa/parches) | OpenGL, Vulkan y OpenCL |

| API | Arm declara para esta GPU | Mesa 26.2 de Ubuntu | Este driver |
| --- | --- | --- | --- |
| Vulkan | 1.3 | 1.4, sin geometría ni teselación | 1.4, con las dos |
| OpenGL ES | 3.2 | 3.1 | 3.2 |
| OpenGL | No lo ofrece | 3.1 | 4.6 |
| OpenCL | 3.0 | 3.0 | 3.0 |

En la GPU real, **los 60 dibujos de prueba de Vulkan coinciden con la CPU**, y OpenCL calcula bien.

Con el driver nuevo, **todos los programas reciben OpenGL 4.6 y OpenCL sin configurar nada**. OpenGL va por Zink, que lo
traduce a Vulkan; por eso alcanza con completar el driver de Vulkan. Los servidores gráficos (labwc, Xwayland y Xorg) siguen
con Panfrost. La elección está en [mesa/drirc/50-mali-g720.conf](mesa/drirc/50-mali-g720.conf), y un programa vuelve a
Panfrost con `MESA_LOADER_DRIVER_OVERRIDE=panfrost` delante.

La Mali-G720 no tiene hardware para geometría, teselación, planos de recorte, más de una vista por dibujo ni polígonos
en líneas. El driver los resuelve con sombreadores de cómputo y de fragmentos. Los dibujos que no los usan siguen el
camino directo de siempre.

## Qué corrige

1. **La GPU corría siempre a 1000 MHz.** El driver original cambiaba el reloj del bus y nunca le pedía el nivel al
   firmware de energía. `cur_freq` mostraba 600 MHz mientras el firmware informaba 1000.
2. **La latencia de encendido de los núcleos quedaba en cero.** El driver del fabricante la programa antes de cada
   reinicio de la GPU; Panthor no lo hacía.
3. **Una falla del firmware dejaba la placa sin GPU.** Ahora, si el reinicio normal no alcanza, se usa la línea de
   reset del chip y la sesión sigue.
4. **La caché L2 de la GPU estaba anulada.** Se activa, y se evita la caché del sistema, que las pantallas no ven.
   Con ella anulada, las operaciones atómicas de la GPU no funcionan y la prueba de carga corre a menos de la mitad de velocidad.
5. **Dos niveles de frecuencia no eran frecuencias.** 72 y 216 MHz codifican cuántos núcleos encender. Se descartan.
6. **Faltaban 31 correcciones** de Panthor ya aceptadas en el kernel oficial.

El detalle y la evidencia están en [docs/diagnostico.md](docs/diagnostico.md).

## Requisitos

- Orange Pi 6 Plus con un kernel **6.19** para Sky1 y sus encabezados. Probado con `6.19.4-sky1-latest.r2`.
- Un compilador de C y `make`.
- Para Mesa, **Ubuntu 26.04** (o Armbian con esa base) ARM64.

## Instalar con APT

Para la Orange Pi 6 Plus con Ubuntu 26.04 y kernel 6.19. Un solo comando y un reinicio:

```bash
curl -fsSL https://novamente-cta.github.io/driver-mali-g720-orange-pi-6-plus/instalar.sh | sudo bash
```

```bash
sudo reboot
```

El guion agrega la llave y el repositorio de APT, retiene la Mesa del sistema, instala los encabezados del kernel si
faltan, instala el paquete y compila el módulo del kernel. **No reemplaza el kernel:** el módulo nuevo vive aparte y se
carga solo en el arranque nuevo. Si ese primer arranque sale bien, queda como el driver de siempre; si no termina de
arrancar, vuelve el original.

Si arranca pero no ves el escritorio, corré `sudo mali-g720 volver` por SSH o desde una consola y reiniciá.

Antes de correrlo con `sudo` podés leerlo: es [paquete/instalar.sh](paquete/instalar.sh). Desde ahí, las versiones nuevas
llegan con `sudo apt update && sudo apt upgrade`.

- Una versión nueva se empieza a usar al reiniciar y respeta lo elegido. Si ese arranque no termina bien, el siguiente es el
  original.
- Para desinstalar: `sudo mali-g720 quitar` y después `sudo apt remove mali-g720`.
- La huella de la llave es `5FE7 5484 CB27 67B4 AA11 08BD 5657 3679 C1CC B607`.

## Usar

Sin APT, desde el código:

El driver nuevo vive al lado del original y **no reemplaza ningún archivo del sistema**. Se elige en cada arranque.

```bash
git clone https://github.com/Novamente-cta/driver-mali-g720-orange-pi-6-plus.git
cd driver-mali-g720-orange-pi-6-plus
sudo scripts/mali-g720 preparar    # compila y deja todo listo, sin activarlo
sudo mali-g720 probar              # lo usa sólo en el próximo arranque
```

Reiniciá. Si te convence, dejalo como el driver de siempre:

```bash
sudo mali-g720 fijar
```

Para volver al original, `sudo mali-g720 volver` y reiniciar. Con `fijar` se vuelve al nuevo cuando quieras.

| Orden | Qué hace |
| --- | --- |
| `sudo mali-g720 estado` | Driver en uso, frecuencia pedida y real, caídas |
| `sudo mali-g720 probar --fijar` | Lo usa en el próximo arranque y, si sale bien, queda |
| `sudo mali-g720 fijar` | Usa siempre el driver nuevo, desde el próximo arranque |
| `sudo mali-g720 volver` | Usa siempre el original, desde el próximo arranque |
| `sudo scripts/mali-g720 actualizar <carpeta>` | Cambia la Mesa a partir del próximo arranque con el driver nuevo |
| `sudo mali-g720 frecuencia 600 1000` | Rango en MHz con el driver nuevo. Sin números, el del sistema. El arranque original no cambia |
| `sudo mali-g720 verificar` | Comprueba con SHA-256 que los archivos originales no cambiaron |
| `sudo mali-g720 quitar` | Borra el driver nuevo por completo |

### Si algo sale mal

**Si la pantalla no aparece, reiniciá con el botón: vuelve el driver original.** Cada arranque con el driver nuevo tiene que
confirmarse, y eso pasa 45 segundos después de iniciar el escritorio o al apagar en orden. Si no llega, el siguiente es el
original y queda así hasta que corras `sudo mali-g720 fijar`. Por eso también sirve para volver a propósito: cortá la energía
antes de esos 45 segundos.

Un cuelgue o un corte de luz más tarde no cambia la elección: el equipo vuelve con el driver nuevo. Si el módulo nuevo no
carga, o la Mesa nueva no puede abrir la GPU, ese mismo arranque sigue con lo original.

La entrada de arranque es para el kernel con el que se preparó. Si cambiás de kernel, corré `volver`, reiniciá y repetí
`preparar`.

El ciclo completo se prueba en un sistema simulado con `sudo pruebas/probar_proteccion.sh`.

> No suspendas el equipo con este driver: ese camino todavía no está probado.

### La Mesa del sistema queda retenida

El driver trae su propia Mesa, así que **no necesita la de Ubuntu al día**. En cambio, sí conviene que `apt` no la
toque: con el driver nuevo en uso hay archivos montados encima de los originales, y una actualización que quiera
reemplazarlos falla a mitad de camino.

`preparar` y `actualizar` ya retienen esos paquetes. Para hacerlo a mano:

```bash
sudo apt-mark hold libegl-mesa0 libglx-mesa0 libgbm1 mesa-vulkan-drivers mesa-opencl-icd
```

- Es normal que `apt upgrade` los muestre en «No actualizando» o entre los retenidos: está bien contestar que sí al resto.
- `apt-mark showhold` muestra lo que está retenido.
- Mientras sigan retenidos no reciben actualizaciones, tampoco de seguridad.
- `quitar` libera solo lo que retuvo el driver. Lo que retuviste a mano se libera con `sudo apt-mark unhold` y los mismos
  nombres, ya desinstalado el driver.

Las mejoras de Mesa para este driver se publican en su repositorio de APT y llegan con `apt upgrade`.

### Falla conocida

Un dibujo que llena 1 GiB de geometría obliga a la GPU a dibujar por partes, y eso a veces falla: el programa pierde su
contexto gráfico. Con los 128 MiB que trae Mesa pasaba en páginas web con mucho 3D. La medida está en
[docs/resultados.md](docs/resultados.md). La causa exacta sigue abierta: sólo se vio cuando otro programa usa la GPU a la vez.

### Probar Mesa sin instalarla

Cambia variables de un solo programa. El sistema queda igual y no hace falta reiniciar.

```bash
pruebas/sin_instalar.sh <carpeta de Mesa> vulkaninfo --summary
pruebas/sin_instalar.sh <carpeta de Mesa> ./comparar    # 60 dibujos, contra el Vulkan por CPU
```

`comparar` se compila con `pruebas/vulkan/armar.sh comparar`. Usa el módulo del kernel que esté cargado: con el
original, una prueba puede colgar la GPU igual que hoy.

### Probar la GPU

```bash
sudo pruebas/probar.sh carga 60             # estabilidad y memoria
sudo pruebas/probar.sh rendimiento
python3 -I pruebas/atomicas.py              # las cuentas compartidas de la GPU
python3 -I pruebas/opencl.py
cc -O2 -o geometria_gl pruebas/geometria_gl.c -lEGL -lGLESv2 -lm && ./geometria_gl 4000 24 2 4
sudo pruebas/probar.sh reset hard           # provoca un reinicio de la GPU y verifica que vuelva
```

### Opciones del módulo

Se escriben en una línea en `/var/lib/mali-g720/opciones`, por ejemplo `sky1_l2_cache=0`.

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

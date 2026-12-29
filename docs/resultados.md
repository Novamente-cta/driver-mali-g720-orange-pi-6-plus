# Resultados medidos

## Dibujar por partes: cuándo falla (29/12/2026)

Módulo 1.0.0. `pruebas/poca_memoria.c` baja el límite a 12 MiB y `geometria_gl 1500 24 4 0` se mide con prioridades distintas.

| Prioridad de la prueba | Qué más usaba la GPU | Corridas con falla |
| --- | --- | --- |
| Normal | El escritorio, casi quieto | 5 de 6 |
| Alta o máxima | El escritorio, casi quieto | **0 de 36** |
| Alta las dos | Otra prueba igual, a la vez | 5 de 6 |
| Una alta y otra máxima | Una a la otra | 0 de 6 |
| Alta | Seis programas con prioridad normal | 2 de 8 |
| Alta, 20 cuadros | Dos programas con prioridad normal | 2 de 5 |
| Alta, 20 cuadros | Un programa con prioridad alta | 3 de 5 |
| Alta, 20 cuadros | Un programa con prioridad máxima | 1 de 5 |
| Baja | El escritorio, casi quieto | 6 de 6 |

Depende de lo que pase en la GPU mientras se dibuja por partes. El turno que el planificador reparte entre programas de
igual prioridad es la pista más fuerte, pero no explica las fallas con prioridad alta y otros programas de prioridad normal o máxima: **la causa sigue abierta**.

**Subir la prioridad no es un arreglo.** Una prueba con prioridad alta que se cuelga deja esperando a los demás: el kernel
canceló trabajos del compositor y de otra aplicación, y se cerró la sesión gráfica. La placa siguió encendida y, al volver a
entrar, la GPU no registró más fallas. Con el límite de 1 GiB esto no apareció en el uso normal.

El driver nuevo quedó fijo con `fijar`. La entrada de GRUB es válida y los 12 archivos originales no cambiaron. El primer
arranque elegido solo todavía no se hizo.

## Tercer arranque: OpenGL 4.6 sin variables y 600 a 1000 MHz (29/12/2026)

Módulo 1.0.0 y Mesa con 27 parches, ya instalados. Lo que antes se había simulado quedó igual en un arranque real. Son
minutos de prueba, sin fallas en el kernel.

| Qué | Resultado |
| --- | --- |
| Programas en Wayland, X11, GBM, GLX y sin ventana | OpenGL 4.6 y OpenGL ES 3.2, sin definir variables |
| `pruebas/opencl.py`, sin `RUSTICL_ENABLE` | OpenCL 3.0, 65536 de 65536 |
| Dibujos de Vulkan contra la CPU | **60 de 60** |
| `pruebas/atomicas.py` | 1024 de 1024 |
| `pruebas/probar.sh carga 30`, 12 procesos | Ninguno falló ni perdió la GPU |
| Blender 5.0.1 con EEVEE, sin variables | OpenGL 4.6, 7,0 s, imagen idéntica a la del primer arranque |
| Frecuencia | Rango de 600 a 1000 MHz aplicado al arrancar; llega a 1000 con carga y vuelve a 600. 60 °C al terminar |

## OpenGL 4.6 para todos, 1000 MHz y mucha geometría (29/12/2026)

Módulo 1.0.0. Las medidas de «Mesa nueva» se hicieron en un espacio de montajes aparte, como queda después de reiniciar.

**Zink no es más lento que Panfrost** en lo que se midió. Una corrida por casilla, salvo la primera fila a 600 MHz:

| Cuadros por segundo | Panfrost, 600 MHz | Zink, 600 MHz | Panfrost, 600 a 1000 | Zink, 600 a 1000 |
| --- | --- | --- | --- | --- |
| `carga_gl`, un proceso | 29 y 29 | 29 y 27 | 43 | 41 |
| Chrome, WebGL con 1500 objetos | 23,6 | 33,2 | 30,6 | 39,7 |

A 1000 MHz el firmware confirmó la frecuencia. Doce procesos durante 25 segundos, los 60 dibujos, las atómicas y Blender
con EEVEE terminaron bien y sin avisos del kernel, con 62 °C de máxima al terminar. Son minutos de prueba, no horas.

### Falla encontrada: dibujar por partes

La misma escena de Chrome perdía el contexto con los dos drivers. `pruebas/geometria_gl.c` lo reproduce sin Chrome: cuando la
geometría llena la memoria reservada, la GPU dibuja lo que juntó y sigue, y ese paso falla de forma intermitente.

| Límite | Escena | Resultado |
| --- | --- | --- |
| 128 MiB, el de Mesa | 5 millones de vértices con 4 muestras, 14 y 31 millones | Contexto perdido en todas las corridas con Panfrost |
| 12 MiB, para provocarlo | 2,8 millones de vértices | 5 fallas en 10 corridas, con la caché L2 y sin ella |
| 1 GiB, parche 0026 | Las del primer renglón, con Panfrost y con Zink | Bien, sin un punto distinto |

El kernel registra una lectura en una dirección que no es válida, `0x0000424242424200`. En una de las fallas la GPU tardó en
soltar el trabajo y el módulo la recuperó con un reinicio, sin cerrar el escritorio.
**El parche 0026 aleja el límite; no corrige la causa**, que sigue sin encontrarse. Limpiar la caché antes o después de cada
parte, y cambiar el orden en que se devuelve la memoria, no la evitó.

## Segundo arranque: escritorio con la GPU y 60 de 60 dibujos (29/12/2026)

Módulo 1.0.0 y Mesa con 25 parches, 600 MHz. Sin fallas en el kernel durante las pruebas.

| Qué | Resultado |
| --- | --- |
| Compositor y ventanas, Wayland y X11 | Mali-G720 con Panfrost, OpenGL 3.1. Con las variables de Zink, 4.6 |
| Dibujos de Vulkan contra la CPU | **60 de 60**, con dos casos nuevos de líneas recortadas |
| `pruebas/atomicas.py` | 1024 de 1024 |

`lineas-recorte` pasó de 418 a 734 píxeles dibujados, contra 733 de la CPU, con ninguno distinto (parche 0025).

## Módulo y Mesa nuevos, primer arranque (29/12/2026)

Módulo 1.0.0 y Mesa con 24 parches, GPU fija en 600 MHz. El kernel no registró fallas de la GPU, salvo la que provoca a propósito
la columna sin caché.

**En este arranque el escritorio dibujó con la CPU**, por un error de esta Mesa: libgbm buscaba en una carpeta que no
existe. El módulo no tuvo que ver, y las medidas de abajo no pasan por el escritorio. Corregido en el
segundo arranque.

| Qué | Con la caché L2 | Con `sky1_l2_cache=0`, como el módulo original |
| --- | --- | --- |
| `pruebas/atomicas.py` | **1024 de 1024** | 0 de 1024, con `GPU_CACHEABILITY_FAULT` |
| `carga_gl`, un proceso, cuadros por segundo | **26 y 30** (31 en otra corrida) | 12 y 12 |

La única diferencia entre las columnas es esa opción, cambiada en el mismo arranque y alternando corridas de 8 segundos.
La caché es lo que arregla las atómicas, y en esta carga más que duplica el rendimiento. **No es una comparación contra
el módulo original**, que además corría a 1000 MHz.

| Qué | Resultado |
| --- | --- |
| Dibujos de Vulkan contra la CPU | 57 de 58, el mismo pendiente que antes (`lineas-recorte`) |
| `pruebas/opencl.py`, con `RUSTICL_ENABLE=panfrost` | OpenCL 3.0; 65536 cuentas y un contador atómico, todo igual que la CPU |
| `pruebas/probar.sh carga 60`, 12 procesos a la vez | Ninguno falló ni perdió la GPU |
| Frecuencia real, leída del firmware | 600 MHz, la pedida |

### Blender 5.0.1 con OpenGL 4.6

Blender exige OpenGL 4.3, así que con el 3.1 de Panfrost no abre. Con Zink informa «4.6 (Core Profile)» sobre la Mali-G720.
Se probó en un compositor aparte e invisible, con la ruta de GBM corregida a mano:

- **Escena con EEVEE**, 960 × 540 y 16 muestras: 6,9 s la primera vez, porque compila los sombreadores, y 2,3 s la segunda.
  Las dos imágenes son idénticas. Contra la misma escena hecha por la CPU con Cycles, formas, luces y sombras coinciden a
  simple vista; los reflejos de la esfera no, porque EEVEE no los traza en esa configuración.
- **La ventana completa**, con la vista 3D en modo de dibujo final: sin defectos visibles y sin avisos del kernel.

**Falta medir:** horas de uso. Un minuto de carga no prueba que se terminaron los cuelgues, que con el original aparecían
cada varios días. Tampoco se probó la recuperación (`probar.sh reset`), más de 600 MHz ni suspender.

## Mesa nueva sobre el módulo original, en la GPU real (29/12/2026)

Los casos de `pruebas/vulkan`, de a uno, sin instalar nada (`pruebas/sin_instalar.sh`). La sesión gráfica siguió
funcionando y no hubo que reiniciar.

| Mesa | Coinciden con la CPU | Qué fallaba |
| --- | --- | --- |
| Con 22 parches | 34 de 55; tres sin correr | Teselación (14), geometría con reinicio o indirecta (4), condición verdadera, captura, `lineas-recorte` |
| Con 24 parches | **57 de 58** | `lineas-recorte`: faltan las aristas nuevas que crea el recorte. Es una limitación conocida |

La segunda corrida terminó sin avisos del kernel. Lo que cambió:

- **Teselación y memoria de geometría** (parche 0023): ya no usan operaciones atómicas, que con este módulo no funcionan.
- **Captura de vértices** (parche 0024): el hardware sombrea vértices de más, y esos escribían sobre los de otras
  primitivas. No tenía que ver con las atómicas.
- **`multivista-recorte`**: la GPU dibujaba bien y la referencia no. llvmpipe pone las dos vistas en la primera capa.
- **Tolerancia de las líneas**: 1 % de los píxeles dibujados, porque Vulkan deja elegir por cuáles pasa. `lineas-teselado`
  difiere en 34 de 6336, con 35 niveles de color como mucho.

OpenGL por Zink sobre esta GPU, según `eglinfo`: **4.6 core y compatible, y ES 3.2**. Es lo que anuncia; los 58 casos son
de Vulkan, y OpenGL 4.6 se probó sólo con Blender.

### Las operaciones atómicas no funcionan con el módulo original

`pruebas/atomicas.py` suma uno desde 1024 invocaciones con el OpenGL ES del sistema, **sin nada de este driver**:

| Dónde | Suma | Máximo | Valores previos distintos |
| --- | --- | --- | --- |
| GPU, módulo y Mesa originales | **0** de 1024 | **0** de 1023 | 1 de 1024 |
| CPU (llvmpipe) | 1024 | 1023 | 1024 |

Este driver ya no las necesita, pero **los programas que las usen siguen recibiendo datos equivocados** con el módulo
original. El módulo nuevo lo arregla.

## En simulador (29/12/2026)

El simulador de Mesa (`drm-shim`) hace de GPU para el driver, pero no ejecuta los sombreadores. Prueba que todo compila,
se graba y se envía sin errores; no prueba que dibuje bien.

| Qué | Resultado |
| --- | --- |
| OpenGL que anuncia Zink sobre el driver nuevo | 4.6, perfiles core y compatible |
| OpenGL ES | 3.2 |
| OpenGL que anuncia el driver nativo, Panfrost | 3.1, y ES 3.1 |
| Vulkan: 60 combinaciones de sombreadores y formas de dibujar, con aserciones activas | 60 de 60 |
| Los 58 casos de `pruebas/vulkan` | Compilan y se envían todos |

## Validez de la comparación (29/12/2026)

`pruebas/vulkan` dibuja en la GPU y en llvmpipe, y compara píxeles y memoria. Contra sí mismo, llvmpipe da 57 de 57:
`multivista-recorte` se saltea ahí, por su defecto.
Con los primeros 49, comparar cada caso con el siguiente dio 47 diferencias; los dos pares que coinciden son dibujos
iguales a propósito.

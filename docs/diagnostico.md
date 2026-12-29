# Diagnóstico: por qué se colgaba la GPU

Placa: Orange Pi 6 Plus, CIX Sky1, Mali-G720 r0p0 (`GPU_ID` 0xc870), 10 núcleos.
Sistema: `6.19.4-sky1-latest.r2`, Panthor 1.5.0, firmware CSF de linux-firmware con interfaz 3.13.0.

## La falla

Cinco caídas entre el 20 y el 28/12/2026, siempre con la misma secuencia en el registro del kernel:

1. Los 8 grupos de la GPU dejan de contestar a la vez: `CSG N update request timedout`.
2. El reinicio normal no alcanza: `Failed to stop MCU`, `Soft reset timeout` o `Failed to boot MCU (status=fatal)`.
3. Panthor se rinde: `Failed to boot MCU after reset, making device unusable`. Retira la GPU, la pantalla se congela y
   hay que reiniciar la placa.

El firmware instalado es idéntico al oficial, así que no está dañado.

## Lo que se midió

Cada punto se comprobó en la placa, con el driver original cargado y sin modificar nada.

### La frecuencia nunca se aplicaba

| Fuente | Valor |
| --- | --- |
| `cur_freq` de devfreq, con mínimo y máximo fijados | 600 MHz |
| Nivel que informa el firmware de energía | **1000 MHz** |
| Pedido registrado en el dominio de energía (`perf_state`) | 0, ninguno |

Panthor copia las frecuencias del firmware al dispositivo principal, pero pierde el número de nivel. Al cambiar de
frecuencia sólo se movía `gpu_top`, el reloj del bus. Los núcleos quedaban en el nivel con el que arrancó la placa.
Por eso **limitar la frecuencia con `max_freq` no servía de nada**: la quinta caída ocurrió con el límite puesto.

### La latencia de encendido en cero

`PWR_OVERRIDE1` lleva los tiempos que la GPU les pasa a los controladores que prenden y apagan cada núcleo. En la placa
valía `0x00000000`. El driver del fabricante escribe `0xFFFFFF` antes de cada reinicio y lo comenta como la forma más
segura de encender. Los núcleos se apagan y prenden todo el tiempo, también con poca carga.

**Es la explicación más probable del cuelgue, y es una hipótesis**: coincide con el síntoma, pero la falla aparece cada
uno a tres días y sólo se confirma con días de uso.

### La caché L2 anulada

El driver original marcaba toda la memoria como no cacheable para la GPU, porque las pantallas no ven la caché del
sistema (SLC). CIX lo resolvió en el kernel oficial de otra manera: la L2 se usa y lo que se evita es la SLC.

**Consecuencia medida el 29/12/2026: las operaciones atómicas de la GPU no hacen nada.** Devuelven cero y no escriben,
también con la Mesa original (`pruebas/atomicas.py`). El kernel lo informó una vez, como `GPU_CACHEABILITY_FAULT`, al
correr geometría. Cualquier programa que cuente o reserve memoria con atómicas en la GPU recibe datos equivocados.

El módulo nuevo marca la memoria como cacheable (`sky1_l2_cache`, activo por defecto). Que con eso funcionen es la
hipótesis; se confirma corriendo la misma prueba con el módulo cargado.

### La errata TITANHW-2922

En la revisión r0p0 hay que apagar la L2 antes de detener el firmware, y Panthor lo hace al revés al suspender. Mientras
eso no se corrija, el módulo mantiene la GPU encendida.

## Lo que se descartó

- **Bajar la frecuencia** como solución: nunca se había aplicado de verdad, así que no se había probado.
- **Zink** para tener OpenGL 4.x: sobre PanVK, en esta GPU, da OpenGL 2.1, menos que Panfrost.
- **El driver cerrado de Arm**: ata a un kernel y a un entorno gráfico viejos.
- **Cambiar el firmware** por el de CIX (interfaz 3.6.0): queda como segunda opción si el cuelgue persiste.

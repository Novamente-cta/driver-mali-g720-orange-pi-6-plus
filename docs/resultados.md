# Resultados medidos

**El módulo nuevo todavía no se cargó nunca.** Lo medido en la placa es con la Mesa nueva sobre el módulo original.

## Mesa nueva sobre el módulo original, en la GPU real (29/12/2026)

Los casos de `pruebas/vulkan`, de a uno, sin instalar nada (`pruebas/sin_instalar.sh`). La sesión gráfica siguió
funcionando y no hubo que reiniciar.

| Resultado | Casos | Cuáles |
| --- | --- | --- |
| Dibuja igual que la CPU | 33 | Triángulos, geometría directa, recorte, 16 vistas, líneas, puntos, multivista, escrituras |
| Dibuja bien y la referencia estaba mal | 1 | `multivista-recorte`: llvmpipe ponía las dos vistas en la primera capa |
| Falla, y usa operaciones atómicas | 20 | Toda la teselación (14), geometría con reinicio o indirecta (4), captura, condición verdadera |
| Falla por una limitación de este driver | 1 | `lineas-recorte`: faltan las aristas nuevas que crea el recorte |
| Sin correr | 3 | `recorte-teselado`, `lineas-teselado` y `escribe-teselado`, por la falla de abajo |

`teselado-geometria` terminó en `Unhandled Page fault` y `CS_FATAL`. Perdió su propio dispositivo, sin afectar a los
demás programas.

### Las operaciones atómicas no funcionan con el módulo original

`pruebas/atomicas.py` suma uno desde 1024 invocaciones con el OpenGL ES del sistema, **sin nada de este driver**:

| Dónde | Suma | Máximo | Valores previos distintos |
| --- | --- | --- | --- |
| GPU, módulo y Mesa originales | **0** de 1024 | **0** de 1023 | 1 de 1024 |
| CPU (llvmpipe) | 1024 | 1023 | 1024 |

Los 20 casos reservan memoria o cuentan con atómicas, así que con este módulo no pueden dar bien. Que el módulo nuevo lo
arregle es lo esperable (ver [diagnóstico](diagnostico.md)), y **falta medirlo**.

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

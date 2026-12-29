# Resultados medidos

**En la placa: todavía nada.** Ni el módulo ni la Mesa nueva corrieron sobre la GPU real.

## En simulador (29/12/2026)

El simulador de Mesa (`drm-shim`) hace de GPU para el driver, pero no ejecuta los sombreadores. Prueba que todo compila,
se graba y se envía sin errores; no prueba que dibuje bien.

| Qué | Resultado |
| --- | --- |
| OpenGL que anuncia Zink sobre el driver nuevo | 4.6, perfiles core y compatible |
| OpenGL ES | 3.2 |
| OpenGL que anuncia el driver nativo, Panfrost | 3.1, y ES 3.1 |
| Vulkan: 46 combinaciones de sombreadores y formas de dibujar, con aserciones activas | 46 de 46 |
| Los 49 casos de `pruebas/vulkan` | Compilan y se envían todos |

## Validez de la comparación (29/12/2026)

`pruebas/vulkan` dibuja en la GPU y en llvmpipe, y compara píxeles y memoria. Contra sí mismo, llvmpipe da 49 de 49.
Comparando cada caso con el siguiente da 47 diferencias; los dos pares que coinciden son dibujos iguales a propósito.

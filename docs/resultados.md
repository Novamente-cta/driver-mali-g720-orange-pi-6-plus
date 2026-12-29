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
| Vulkan: 60 combinaciones de sombreadores y formas de dibujar, con aserciones activas | 60 de 60 |
| Los 58 casos de `pruebas/vulkan` | Compilan y se envían todos |

## Validez de la comparación (29/12/2026)

`pruebas/vulkan` dibuja en la GPU y en llvmpipe, y compara píxeles y memoria. Contra sí mismo, llvmpipe da 58 de 58.
Con los primeros 49, comparar cada caso con el siguiente dio 47 diferencias; los dos pares que coinciden son dibujos
iguales a propósito.

# Resultados medidos

**El módulo nuevo todavía no se cargó nunca.** Lo medido en la placa es con la Mesa nueva sobre el módulo original.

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
de Vulkan, y OpenGL 4.6 todavía no tiene pruebas propias en la placa.

### Las operaciones atómicas no funcionan con el módulo original

`pruebas/atomicas.py` suma uno desde 1024 invocaciones con el OpenGL ES del sistema, **sin nada de este driver**:

| Dónde | Suma | Máximo | Valores previos distintos |
| --- | --- | --- | --- |
| GPU, módulo y Mesa originales | **0** de 1024 | **0** de 1023 | 1 de 1024 |
| CPU (llvmpipe) | 1024 | 1023 | 1024 |

Este driver ya no las necesita, pero **los programas que las usen siguen recibiendo datos equivocados** con el módulo
original. Que el módulo nuevo lo arregle es lo esperable (ver [diagnóstico](diagnostico.md)), y **falta medirlo**.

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

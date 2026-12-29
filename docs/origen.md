# Origen de cada cambio

El módulo parte de Panthor tal como lo trae el kernel `6.19.4-sky1-latest.r2` de
[Sky1-Linux](https://github.com/Sky1-Linux) (fuente en el commit `33f1050097`). Sobre esa base hay dos grupos de cambios.

## Correcciones del kernel oficial

Portadas a 6.19 desde el árbol principal de Linux, en este orden:

| Commit | Autor | Título |
| --- | --- | --- |
| `d2c6fde56d4` | Boris Brezillon | Always wait after sending a command to an AS |
| `151df689fb7` | Boris Brezillon | Kill lock_region() |
| `6e2d3b3e858` | Boris Brezillon | Add support for atomic page table updates |
| `19e8bc94560` | Boris Brezillon | Make panthor_vm_[un]map_pages() more robust |
| `ddf2cb3c9e6` | Boris Brezillon | Relax a check in panthor_sched_pre_reset() |
| `851f58d02f0` | Boris Brezillon | Simplify group idleness tracking |
| `5232e849271` | Boris Brezillon | Don't try to enable extract events |
| `657803cbcaf` | Boris Brezillon | Drop a WARN_ON() in group_free_queue() |
| `32e593d74c3` | Boris Brezillon | Make sure caches are flushed/invalidated when an AS is recycled |
| `276e411604b` | Boris Brezillon | Unlock the locked region before disabling an AS |
| `efe24898485` | Chia-I Wu | fix for dma-fence safe access rules |
| `dfda8e9a282` | Boris Brezillon | Fix the "done_fence is initialized" detection logic |
| `2d354adc5bb` | Nicolas Frattaroli | Take reqs_lock in soft_reset for clearing pending_reqs |
| `778c57d6249` | Boris Brezillon | Always use the IRQ-safe variant when acquiring the fence lock |
| `6fec8b47349` | Boris Brezillon | Don't overrule pending immediate ticks in sched_resume_tick() |
| `b39436d0ba1` | Boris Brezillon | Fix potential invalid pointer deref in group_process_tiler_oom() |
| `6efeb9ddb4f` | Boris Brezillon | Fix a leak when a group is evicted before the tiler OOM is serviced |
| `1f27cef1f41` | Boris Brezillon | Interrupt group start/resumption if group_bind_locked() fails |
| `1b8d771fb21` | Boris Brezillon | Keep the reset work disabled until everything is initialized |
| `7764289d76a` | Osama Abdelkader | Fix TOCTOU race between GROUP_REGISTERED check and erase |
| `b1bbfb6c024` | Boris Brezillon | Don't invalidate OTHER caches |
| `9a96e169c92` | Boris Brezillon | Move cache-flush after UPDATE(UNMAPPED) |
| `5813be3db7b` | Osama Abdelkader | Fix race when retrieving the new chunk in panthor_heap_grow() |
| `9f333c38eac` | Tuo Li | Fix NULL pointer dereference in sync signal cleanup |
| `a4aab694283` | Haoming Gao | Fix overflow in fdinfo engine time conversion |
| `6a47f9fd2d9` | Osama Abdelkader | fix firmware control interface bounds checks |
| `4a2c8cbe9bc` | Osama Abdelkader | return error on truncated firmware |
| `a431d4ec5d9` | Boris Brezillon | Fully disable the AS even if it's going to be |
| `ec86c43dcff` | Osama Abdelkader | validate userspace queue count against initialized firmware slot count |
| `8e7460eac78` | Adrián Larumbe | Support partial unmaps of huge pages |
| `8867262d993` | Adrián Larumbe | Extend VM locked region for remap case to be a superset |

La detección de páginas grandes de `8e7460eac78` sigue los segmentos de memoria, como `b90f0094937`, para todos los búferes.

## Integración de Sky1

Está reunida en [`panthor_sky1.c`](../kernel/panthor_sky1.c), con enganches mínimos en el resto.

| Cambio | De dónde sale |
| --- | --- |
| Latencia de encendido (`PWR_OVERRIDE1`) | Driver Mali de Arm y CIX (GPL-2.0), `platform/sky1/mali_kbase_runtime_pm.c` |
| Frecuencia por el nivel del firmware y significado de 72 y 216 MHz | El mismo driver, `mali_kbase_devfreq.c` y `mali_kbase_config_sky1.c` |
| No usar la caché del sistema (`SYSC_ALLOC`) y mantener la L2 | `a42a627bf651`, de Cunyuan Liu (CIX), en drm-misc-next |
| Recuperación por la línea de reset | Idea del parche 0049 de kennytech73 en [OPI6PLUS-UBUNTU](https://github.com/lpennisi73-tech/OPI6PLUS-UBUNTU) (GPL-2.0). Reescrita: bloquea además los registros que leen las aplicaciones, la consulta de tiempo y los avisos al firmware |
| Encendido por SMC, reloj y núcleos disponibles | Sky1-Linux, sin cambios |

## Mesa

Rama de desarrollo de [Mesa](https://mesa3d.org) en el commit `44a9ebbe9aa` (MIT), con los parches de
[`mesa/parches`](../mesa/parches). Se arma con [`mesa/construir.sh`](../mesa/construir.sh).

| Parches | De dónde salen |
| --- | --- |
| 0001 a 0013: geometría y captura de vértices | Olivia Lee (Collabora), propuestos a Mesa y todavía sin integrar |
| 0014 a 0016: teselación, y geometría en dibujos indirectos | Propios, sobre libpoly, la biblioteca de Mesa que nació para las GPU de Apple |
| 0017: recorte y 16 vistas | Propio |
| 0018: tamaños en 64 bits y dibujos que no entran | Propio |
| 0019: modos de polígono, escrituras desde vértices y alfa a uno | Propio |
| 0020 a 0022: correcciones de la segunda revisión, casi todas de multivista | Propios |
| 0023 y 0024: teselación sin operaciones atómicas, y captura de vértices de más | Propios |
| 0025: aristas que agrega el recorte en los modos de líneas y puntos | Propio |

Tres comportamientos del hardware que usan los parches propios los midió [zenithblue-oss](https://github.com/zenithblue-oss/panvk-kbase-android) en
una Mali-G615: un varying que nadie escribe se lee como cero, la capa y la vista comparten byte, y el umbral de descarte.

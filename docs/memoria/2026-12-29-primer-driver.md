# Primer driver: qué se probó, qué se descartó y qué queda abierto (29/12/2026)

Commits: desde el inicio del repositorio.

## Lo que no es evidente en el código

- **`cur_freq` no prueba la frecuencia.** Con el Panthor original es la tasa de `gpu_top`, el reloj del bus. El nivel
  real lo publica el firmware en la memoria compartida (`pruebas/nivel_real.py`). El driver del fabricante lee ahí mismo.
- **El dispositivo principal no sirve para pedir frecuencia.** Sus niveles copiados tienen `level = 0`. Hay que pedir el
  nivel sobre el dispositivo virtual del dominio `perf`.
- **La base ya traía parte de mainline.** De la lista de correcciones oficiales revisadas, las que no figuran en
  `docs/origen.md` ya estaban en el kernel 6.19.4 o no aplican a esta GPU.
- **`dma_fence_was_initialized()` no existe en 6.19.** Al adaptar esa corrección hay que conservar la guarda de `NULL`:
  sin ella, un envío rechazado tira el kernel. Lo encontró la revisión independiente antes de instalar.
- **Páginas grandes sin pedirlas.** Panthor arma entradas de 2 MB cuando las páginas quedan contiguas por casualidad, así
  que mirar el tamaño del `folio`, como hace mainline, no alcanza. Se siguen los segmentos de memoria.
- **Mesa 26.3 sobre Ubuntu 26.04** no arma tal cual: faltan `venus-protocol-dev` y `wayland-protocols` 1.49.

## Lo que se eligió

- **Módulo aparte y no un kernel propio**: el original queda en su lugar.
- **Arranque de un solo uso y no DKMS** (la primera versión usaba DKMS y paquetes `.deb`): DKMS y `apt` cambian el
  sistema, y volver exige que algo funcione después de la falla. Con `next_entry` de GRUB volver es lo que pasa si nadie
  hace nada, también tras un corte de luz.
- **GPU siempre encendida**: evita la errata TITANHW-2922 al suspender. Cuesta algo de consumo en reposo.
- **La línea de reset es el segundo intento**, no el primero: el reinicio normal conserva más estado y es más rápido.

## Abierto

- Medir en la placa: `docs/resultados.md` está vacío.
- Confirmar o descartar que la latencia de encendido es la causa. Se necesitan días de uso; el valor anterior se puede
  volver a poner con `sky1_pdc_latency=0`.
- Suspender el equipo entero (no sólo la GPU) sigue el orden que la errata desaconseja. Sin probar.
- Si el cuelgue vuelve con todo esto puesto, el paso siguiente es ensayar el firmware de CIX (interfaz 3.6.0).

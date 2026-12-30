# Repositorio de APT

Desde `8dec2ca`. El `.deb` se arma, se firma, se instala de prueba y se publica en GitHub Pages (`paquete.yml`).

## Decisiones y lo que se descartó

- **Sin DKMS:** instala el módulo en `/lib/modules/*/updates`, que le gana al original también en el arranque original. El
  paquete trae el código y lo compila a la carpeta propia.
- **Las retenciones no se ponen desde el paquete:** `apt-mark` no puede correr dentro de `dpkg`. Las pone `preparar`, y
  `renovar` (la actualización) no las toca. Por lo mismo, `prerm` pide correr `quitar` antes de desinstalar.
- **El `.deb` se arma en el trabajo que compila Mesa:** en un contenedor limpio `dpkg-shlibdeps` no encuentra las
  bibliotecas. La instalación de prueba sí va en un contenedor limpio.
- **Las bibliotecas se copian a `/usr/local/lib/mali-g720`:** Mesa se compila con esa ruta adentro.

## Llave de firma

Ed25519 sin frase de paso ni vencimiento, huella `5FE75484CB2767B4AA1108BD56573679C1CCB607`. La privada está en el secreto
`APT_LLAVE` del repo y en `~/.local/share/mali-g720-llave` de la placa de origen. Si se pierde o se filtra, hay que crear otra y cada
usuario tiene que volver a bajar la pública.

## Sin probar

Actualizar con `apt upgrade` en la placa real y reiniciar con la versión nueva.

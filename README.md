# JoiPlay para iOS

Versión para iPhone y iPad de JoiPlay, con más atención a los juegos de Ren'Py. Necesita **iOS 27**.

## Instalar

1. En GitHub, abre **Actions → Compilar**, entra en la última ejecución correcta y descarga el artefacto `JoiPlay-ipa`.
2. Descomprímelo e instala el `.ipa` con AltStore, SideStore o Sideloadly. No está firmado: la firma la ponen ellos.

## Qué funciona

| Juegos | Estado |
|---|---|
| Ren'Py 7 y 8 | Motores incluidos: 7.8.7, 8.3.7, 8.4.1, 8.5.3 y 8.6.2. JoiPlay elige el más parecido a la versión del juego. También se ven los modelos Live2D. |
| RPG Maker XP, VX y VX Ace | Con mkxp-z, y Ruby 1.8, 1.9 o 3.1 según el juego. Si el juego necesita el RTP, hay que ponerlo: mira más abajo. |
| Godot 3 y 4 | Motores 3.6.3, 4.4.1 y 4.8, con un `.pck` o un ejecutable que lo lleve dentro. No se pueden abrir los juegos en C#, los cifrados ni los que usan extensiones nativas. |
| Flash | Con Ruffle, a partir del `.swf`. |
| HTML, RPG Maker MV/MZ, TyranoBuilder, Twine | Se abren en WebKit. Faltan `nwjsapi.js` y los parches de Android, así que los juegos que usan funciones de NW.js pueden fallar. |
| Construct, Electron | Todavía no. |

Para Ren'Py están los mismos ajustes que en Android (trucos, autoguardado, interfaz de móvil, sincronización vertical, menos memoria, redibujar menos, renderizador antiguo, recompilar y cerrar por inactividad), la vibración, los enlaces a páginas web, los parches de compatibilidad de `patches.json`, y las herramientas para desempaquetar `.rpa` y descompilar `.rpyc`.

Además, en iOS:

- Panel dentro del juego: teclado, mando en pantalla, ratón, variables, galería, menú de trucos, consola, registros y gestos.
- Partidas: abrir el juego en una partida, importar, exportar y copias automáticas.
- Accesos directos a un juego con la app Atajos.
- Biblioteca con búsqueda y orden por título, fecha o veces jugado.
- Abrir la carpeta de un juego en la app Archivos.
- Exportar un juego con sus partidas a un `.jgp`, el mismo formato que usa JoiPlay en Android.
- Importar ZIP, 7z, RAR, APK, JGP y carpetas, también con contraseña.
- Añadir parches, traducciones o mods encima de un juego sin perder el resto de sus archivos.

Diferencias con Android:

- **Al salir de un juego de Ren'Py, RPG Maker o Godot, JoiPlay se cierra.** El motor no se puede descargar de la memoria, así que cada sesión admite un solo juego.
- El ajuste de vídeo por hardware no aparece: en iOS no cambia nada.
- El renderizador antiguo solo existe hasta Ren'Py 8.3.
- Los modelos Live2D se leen con PurismCore, que es libre, y no con la biblioteca de Live2D.
- En RPG Maker no están los ajustes de tipo de letra de Android. Las fuentes que falten se copian en `JoiPlay/RTP/Fonts`.
- Los juegos no tienen conexión a internet salvo que se active en sus ajustes.
- En el iPad, el ajuste de orientación no gira la pantalla, porque iPadOS no lo permite. El juego se ve entero, con bandas negras hasta que giras el iPad.

### RTP de RPG Maker

Muchos juegos de RPG Maker usan imágenes y sonidos comunes (RTP) que no llevan dentro. Descárgalos de la web de RPG Maker, instálalos en un ordenador y copia la carpeta con la app Archivos en `JoiPlay/RTP`, con el nombre `RPGXP`, `RPGVX` o `RPGVXACE`. Si falta el de un juego, JoiPlay lo dice junto al error.

## Compilar

Hace falta un Mac con Apple Silicon, Xcode 27 y [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
scripts/build_ipa.sh      # dist/JoiPlay-<versión>.ipa, sin firmar
scripts/run_tests.sh      # pruebas en el simulador; capturas en dist/capturas
```

Los dos descargan antes los motores con `scripts/fetch_engines.sh`, comprueban su SHA-256 con `engines.lock` y montan con `scripts/build_engines.sh` los que no se publican como framework (RPG Maker, Godot y Live2D). Admiten una lista de versiones, o `all` para incluir todas. Para trabajar en Xcode: `scripts/fetch_engines.sh`, `xcodegen generate` y abre `JoiPlayiOS.xcodeproj`.

## Carpetas

| Carpeta | Contenido |
|---|---|
| `JoiPlayiOS/Core` | Modelos, ajustes y detección del motor. Mismo formato JSON que Android. |
| `JoiPlayiOS/Runtimes/RenPy` | Lanzador, opciones, herramientas y panel del juego. |
| `JoiPlayiOS/Runtimes/RPGMaker`, `Godot`, `Ruffle` | Los demás motores: configuración y lanzador de cada uno. |
| `JoiPlayiOS/Runtimes/Shared` | Lo común: carga de motores, pantalla de carga, mando y menú del juego. |
| `JoiPlayiOS/Runtimes/Web` | Juegos web. |
| `Native` | Código propio o de terceros que se compila con los motores: enlace con Godot y PurismCore. |
| `JoiPlayiOS/Resources/RenPy` | Scripts que se copian en el motor: arranque, ajustes, parches y descompilador. |
| `JoiPlayiOS/UI`, `App`, `Import`, `Gamepad` | Interfaz, importador y mando en pantalla. |
| `Packages/RenPlayKit` | Código de RenPlay. Ver `VENDORED.md`. |
| `Tests`, `UITests` | Pruebas unitarias y pruebas que juegan con cada motor. |

## Licencia

GPL 3.0 o posterior. Ver `LICENSE` y `THIRD-PARTY-NOTICES.md`.

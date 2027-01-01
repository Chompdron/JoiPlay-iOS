# RenPlayKit

Copia de una parte de [RenPlay](https://github.com/Cat-Ling/RenPlay) (GPL-3.0-or-later), tomada del commit `003f683` de un fork. Incluye los módulos `RenPlayCore`, `CRenPlayBridge`, `CZlib` y `CSMB2` y sus pruebas; la app de RenPlay no está.

Cambios respecto al original:

- `Package.swift`: solo declara las dos bibliotecas que usa JoiPlay. La app enlaza e incrusta MetalANGLE, no el paquete.
- `RenPlayBridge.h` y `RenPlayBridge.m`: función nueva `renplay_send_key_event`, que pulsa o suelta una tecla por separado para poder mantenerla desde el mando en pantalla. `renplay_send_key_press` ahora la usa.
- `RenPlayBridge.m`: sustituye `-[UIApplication statusBarOrientation]`, que en iOS 27 ya no responde y hacía que los motores con SDL 2 dibujaran los juegos horizontales en una vista vertical. Además, ajusta la ventana de SDL al tamaño de la app, que en un iPad puede ser menor que la pantalla, y traduce el botón «Close» del teclado.
- `RPAArchive.swift`: lee también los índices creados con Python 3 y protocolo 2 (rpatool y otras herramientas de mods).
- `carchive.c`, `CZlib.h` y `ArchiveExtractor.swift`: descomprimen con el idioma en UTF-8, porque con el de serie se saltaban sin avisar los archivos con tildes u otros alfabetos en el nombre. Los nombres que no son UTF-8 se leen con la codificación de MS-DOS, como en Android.
- `ZipWriter.swift`: archivo nuevo, para exportar juegos de varios gigas sin cargarlos en memoria.
- Finales de línea LF en todos los archivos.

Fuera del paquete también vienen de RenPlay, adaptados, `RenPyLauncher.swift`, `GameOverlayHUD.swift`, `engine_main.py` y `99renplay_overrides.rpy`.

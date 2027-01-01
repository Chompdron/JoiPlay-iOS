# Componentes de terceros

JoiPlay iOS se distribuye con la licencia **GNU GPL 3.0** (o posterior), porque incluye código de RenPlay. Cada componente conserva además su propia licencia.

- **RenPlay** ([Cat-Ling/RenPlay](https://github.com/Cat-Ling/RenPlay)), GPL-3.0-or-later. De ahí salen el puente nativo, el lanzador y el panel de Ren'Py, el importador de archivos y los frameworks de los motores. Los cambios están en `Packages/RenPlayKit/VENDORED.md` y en la cabecera de cada archivo.
- **Ren'Py** ([renpy.org](https://www.renpy.org)), MIT, con componentes LGPL y otros (Python, SDL, FFmpeg, FreeType y HarfBuzz, entre otros): [lista completa](https://www.renpy.org/doc/html/license.html). Los motores son los binarios que publica RenPlay, con su SHA-256 fijado en `engines.lock`.
- **Scripts de compatibilidad de JoiPlay para Ren'Py** (`patches.json`, `xun1.rpy`, `xun2.rpy` y la idea de `xde.rpy`), del plugin de Ren'Py de JoiPlay para Android.
- **unrpyc 2.0.4** ([CensoredUsername/unrpyc](https://github.com/CensoredUsername/unrpyc)), MIT. Texto en `RenPy/unrpyc/LICENSE`, dentro de la app. `xun1.rpy` y `xun2.rpy` llevan versiones anteriores del mismo proyecto.
- **MetalANGLE** ([kakashidinho/metalangle](https://github.com/kakashidinho/metalangle)), BSD-3-Clause.
- **libsmb2** ([sahlberg/libsmb2](https://github.com/sahlberg/libsmb2)), LGPL-2.1-or-later. Viene con RenPlay; JoiPlay no la usa.
- **Zstandard** ([facebook/zstd](https://github.com/facebook/zstd)), BSD-3-Clause.

Los juegos que importa cada persona siguen teniendo su propia licencia.

# Componentes de terceros

JoiPlay iOS se distribuye con la licencia **GNU GPL 3.0** (o posterior), porque incluye código de RenPlay. Cada componente conserva además su propia licencia.

- **RenPlay** ([Cat-Ling/RenPlay](https://github.com/Cat-Ling/RenPlay)), GPL-3.0-or-later. De ahí salen el puente nativo, el lanzador y el panel de Ren'Py, el importador de archivos y los frameworks de los motores. Los cambios están en `Packages/RenPlayKit/VENDORED.md` y en la cabecera de cada archivo.
- **Ren'Py** ([renpy.org](https://www.renpy.org)), MIT, con componentes LGPL y otros (Python, SDL, FFmpeg, FreeType y HarfBuzz, entre otros): [lista completa](https://www.renpy.org/doc/html/license.html). Los motores son los binarios que publica RenPlay, con su SHA-256 fijado en `engines.lock`.
- **Scripts de compatibilidad de JoiPlay para Ren'Py** (`patches.json`, `xun1.rpy`, `xun2.rpy` y la idea de `xde.rpy`), del plugin de Ren'Py de JoiPlay para Android.
- **unrpyc 2.0.4** ([CensoredUsername/unrpyc](https://github.com/CensoredUsername/unrpyc)), MIT. Texto en `RenPy/unrpyc/LICENSE`, dentro de la app. `xun1.rpy` y `xun2.rpy` llevan versiones anteriores del mismo proyecto.
- **MetalANGLE** ([kakashidinho/metalangle](https://github.com/kakashidinho/metalangle)), BSD-3-Clause.
- **libsmb2** ([sahlberg/libsmb2](https://github.com/sahlberg/libsmb2)), LGPL-2.1-or-later. Viene con RenPlay; JoiPlay no la usa.
- **Zstandard** ([facebook/zstd](https://github.com/facebook/zstd)), BSD-3-Clause.

- **mkxp-z-apple-mobile**, Copyright (C) 2026 Mateo M., <https://github.com/mateo-m/mkxp-z-apple-mobile>, GPL-3.0 con [términos adicionales](https://github.com/mateo-m/mkxp-z-apple-mobile/blob/main/ADDITIONAL-TERMS.md). Es el motor de RPG Maker XP, VX y VX Ace: JoiPlay usa sin cambios los binarios de la versión v45. Se basa en [mkxp-z](https://github.com/mkxp-z/mkxp-z) (GPL-2.0-or-later) y lleva Ruby, SDL 2, OpenAL Soft, FluidSynth, OpenSSL y otros componentes. En la app, Ajustes → Componentes de terceros enseña el texto de todos.
- **ANGLE** ([google/angle](https://github.com/google/angle)), BSD-3-Clause, con el que dibuja el motor de RPG Maker.
- **Godot Engine** 3.6.3, 4.4.1 y 4.8 ([godotengine/godot](https://github.com/godotengine/godot)), MIT. Son las bibliotecas de las plantillas oficiales de exportación, con MoltenVK (Apache-2.0), AccessKit (MIT o Apache-2.0) y los demás componentes de su `COPYRIGHT.txt`, que va dentro de cada framework.
- **Ruffle** ([ruffle-rs/ruffle](https://github.com/ruffle-rs/ruffle)), MIT o Apache-2.0. Es el motor de Flash.
- **PurismCore** 1.1.0 ([SakuraMotion/PurismCore](https://github.com/SakuraMotion/PurismCore)), MIT. Lee los modelos Live2D de Ren'Py. No tiene relación con Live2D Inc.
- Solo para las pruebas: un modelo Live2D de [archlive2d](https://github.com/RavioliMavioli/archlive2d), CC0, en `scripts/prueba.moc3`. No va en la app.

Los juegos que importa cada persona siguen teniendo su propia licencia.

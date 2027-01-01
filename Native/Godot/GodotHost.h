// Lo que JoiPlay usa de cada motor de Godot. Los tres marcos exportan estas mismas funciones y se
// abren con dlopen. Todas se llaman desde el hilo principal.

#pragma once

#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Arranca el motor y lee los ajustes del juego. Devuelve 0 si puede empezar.
/// - executable: ejecutable que el motor cree ser. Abre el paquete `.pck` que se llame igual y el
///   `override.cfg` de su carpeta. No hace falta que exista.
/// - gameDir: la carpeta del juego, que pasa a ser la de trabajo.
/// - userDir: carpeta de `user://`, donde los juegos guardan las partidas.
/// - quit: se llama una sola vez, cuando el juego pide cerrarse.
int joi_godot_setup(const char *executable, const char *gameDir, const char *userDir, const char *cacheDir,
		void (*quit)(void));

/// El UIViewController que enseña el juego. Empieza a cargar cuando se activa.
void *joi_godot_view_controller(void);

void joi_godot_set_active(bool active);
void joi_godot_set_background(bool background);

/// `special`: teclas que no escriben nada (flechas, Intro, Esc…), que Godot numera aparte.
void joi_godot_key(int code, bool special, bool pressed);

/// Cierra el juego como al cerrar su ventana en un ordenador. Después hay que terminar el proceso.
void joi_godot_finish(void);

#ifdef __cplusplus
}
#endif

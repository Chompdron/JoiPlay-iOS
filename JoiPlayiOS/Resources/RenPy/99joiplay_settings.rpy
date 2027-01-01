# SPDX-License-Identifier: GPL-3.0-or-later
#
# Ajustes de Ren'Py de JoiPlay (mapa "renpy" de settings.json). En Android los aplica el motor
# modificado de JoiPlay después del código init del juego; aquí se hace lo mismo sin recompilarlo.
# Tiene que funcionar con Python 2.7 (Ren'Py 7) y Python 3 (Ren'Py 8).

# Algunos juegos añaden imágenes o fuentes a su propia carpeta renpy/common. El motor usa la suya,
# así que esa queda como último sitio donde buscar archivos. Android los copia a "extras".
init -1800 python hide:
    import os as _jp_os

    _jp_common = _jp_os.path.join(_jp_os.path.dirname(config.gamedir), "renpy", "common")
    if _jp_os.path.isdir(_jp_common) and _jp_common not in config.searchpath:
        config.searchpath.append(_jp_common)

    # Al girar el móvil, Ren'Py 8.4 borra las texturas pero sigue usando las imágenes que tenía en
    # memoria, que se ven negras. Ren'Py 8.5 ya las vuelve a cargar todas.
    if tuple(renpy.version_tuple[:2]) == (8, 4):
        renpy.display.im.Cache.clear_variable_size = renpy.display.im.Cache.clear

# Lo que hace z_joi_patch.rpy en Android: hay juegos que consultan quick_menu sin definirla.
init -1 python:
    quick_menu = True

init 999 python hide:
    import os as _jp_os

    if "JOIPLAY_AUTOSAVE" in _jp_os.environ:
        config.autosave_on_choice = _jp_os.environ["JOIPLAY_AUTOSAVE"] == "1"

    # Ren'Py 8.4 quitó el renderizador antiguo: allí este ajuste no tiene efecto.
    if _jp_os.environ.get("RENPY_DONT_USE_GL2") == "1" and tuple(renpy.version_tuple[:2]) < (8, 4):
        config.gl2 = False

    # Trucos: la tecla Inicio abre el menú de desarrollador aunque el juego no lo permita, sin
    # activar config.developer, que cambia el comportamiento de algunos juegos.
    if _jp_os.environ.get("JOIPLAY_CHEATS") == "1":
        def _jp_developer_menu():
            renpy.show_screen("_developer")
            renpy.restart_interaction()

        config.keymap["joiplay_developer"] = ["K_HOME"]
        config.underlay.append(renpy.Keymap(joiplay_developer=_jp_developer_menu))

    # En iOS el motor no sabe hacer vibrar el móvil ni abrir enlaces. Se lo pide al panel del juego.
    try:
        import ctypes as _jp_ctypes
        import json as _jp_json

        _jp_post = _jp_ctypes.CDLL(None).renplay_bridge_post_rpc_reply
        _jp_post.argtypes = [_jp_ctypes.c_char_p]
        _jp_post.restype = None

        def _jp_ask(**request):
            _jp_post(_jp_json.dumps(request).encode("utf-8"))

        def _jp_vibrate(duration):
            _jp_ask(op="vibrate", duration=float(duration))

        renpy.vibrate = _jp_vibrate

        # renpy.open_url y muchos juegos usan este módulo de Python.
        try:
            import webbrowser as _jp_webbrowser
        except ImportError:
            import sys as _jp_sys

            # En Ren'Py 7 str es unicode y los módulos necesitan el str de Python 2.
            _jp_webbrowser = type(_jp_sys)(type(_jp_sys.__name__)("webbrowser"))
            _jp_sys.modules["webbrowser"] = _jp_webbrowser

        def _jp_open_url(url, *args, **kwargs):
            _jp_ask(op="open_url", url=url)
            return True

        for _jp_name in ("open", "open_new", "open_new_tab"):
            setattr(_jp_webbrowser, _jp_name, _jp_open_url)
        _jp_webbrowser.get = lambda using=None: _jp_webbrowser
    except Exception as e:
        print("JoiPlay: sin vibración o enlaces: %r" % (e,))

    print("JoiPlay: autosave_on_choice=%r gl2=%r" % (config.autosave_on_choice, getattr(config, "gl2", None)))

init 1701 python hide:
    import os as _jp_os

    # Ren'Py solo carga estas pantallas en modo desarrollador. El Ren'Py de JoiPlay, siempre.
    if _jp_os.environ.get("JOIPLAY_CHEATS") == "1" and not config.developer:
        renpy.load_module("_developer/developer")
        renpy.load_module("_developer/inspector")

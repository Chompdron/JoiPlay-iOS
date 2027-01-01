# "Desempaquetar archivos" de JoiPlay. Se copia a game/xde.rpy y el motor extrae todos los .rpa,
# así que también funciona con los formatos propios que registra el juego.
#
# Cambios sobre el xde.rpy original, que borraba cualquier archivo con "rpa" en el nombre aunque
# la extracción hubiera fallado:
#   - solo borra los .rpa si se pide (JOIPLAY_UNPACK_DELETE=1) y todos los archivos se extrajeron;
#   - escribe primero en un temporal, para no dejar archivos a medias;
#   - no escribe fuera de la carpeta game.
init -999 python hide:
    import os
    from shutil import copyfileobj

    gamedir = os.path.abspath(config.gamedir)
    for helper in ("xde.rpy", "xde.rpyc"):
        if os.path.exists(os.path.join(gamedir, helper)):
            os.remove(os.path.join(gamedir, helper))

    done = 0
    failed = 0
    for path in renpy.list_files(False):
        target = os.path.abspath(os.path.join(gamedir, path))
        if os.path.exists(target) or path in ("xde.rpy", "xde.rpyc"):
            continue
        try:
            if not target.startswith(gamedir + os.sep):
                raise ValueError("outside the game folder")
            if not os.path.isdir(os.path.dirname(target)):
                os.makedirs(os.path.dirname(target))
            source = renpy.file(path)
            try:
                with open(target + ".part", "wb") as new:
                    copyfileobj(source, new)
            finally:
                source.close()
            os.rename(target + ".part", target)
            done += 1
        except Exception as exc:
            failed += 1
            if os.path.exists(target + ".part"):
                os.remove(target + ".part")
            print("JoiPlay: could not unpack %s: %r" % (path, exc))

    print("JoiPlay: unpacked %d files, %d failed" % (done, failed))
    if failed == 0 and os.environ.get("JOIPLAY_UNPACK_DELETE") == "1":
        for name in os.listdir(gamedir):
            if name.lower().endswith(".rpa"):
                os.remove(os.path.join(gamedir, name))

    renpy.quit()

# "Descompilar scripts" para Ren'Py 8.4 o posterior, cuyo formato .rpyc no entienden los
# xun1/xun2 de JoiPlay. Usa unrpyc 2.0.4 (licencia MIT, ver unrpyc/LICENSE) desde la carpeta que
# indica JOIPLAY_UNRPYC_PATH. Se copia a game/xun.rpy.
python early hide:
    import os
    import pathlib
    import sys
    import traceback

    gamedir = pathlib.Path(config.gamedir)
    for helper in ("xun.rpy", "xun.rpyc"):
        (gamedir / helper).unlink(missing_ok=True)

    sources = []
    known = set(renpy.loader.listdirfiles(False))
    for dir, fn in known:
        if not fn.endswith((".rpyc", ".rpymc")) or fn == "xun.rpyc":
            continue
        if (dir and dir.endswith("common")) or (dir, fn[:-1]) in known:
            continue
        with renpy.loader.load(fn) as file:
            sources.append((pathlib.Path(dir or gamedir) / fn, renpy.game.script.read_rpyc_data(file, 1)))

    # unrpyc sustituye el paquete renpy por clases falsas mientras trabaja.
    saved_modules = sys.modules.copy()
    saved_meta_path = sys.meta_path[:]
    for name in saved_modules:
        if name.split(".")[0] == "renpy" and name != "renpy.execution":
            sys.modules.pop(name)
    sys.meta_path[:] = [i for i in sys.meta_path if "renpy" not in type(i).__module__]
    sys.path.insert(0, os.environ["JOIPLAY_UNRPYC_PATH"])

    done = 0
    failed = 0
    with open(gamedir / "unrpyc.log.txt", "w", encoding="utf-8") as log:
        try:
            import decompiler
            from decompiler.renpycompat import pickle_safe_loads

            for path, data in sources:
                target = path.with_suffix(".rpy" if path.suffix == ".rpyc" else ".rpym")
                partial = target.with_name(target.name + ".part")
                try:
                    _, statements = pickle_safe_loads(data)
                    target.parent.mkdir(parents=True, exist_ok=True)
                    options = decompiler.Options(init_offset=True)
                    with open(partial, "w", encoding="utf-8") as out:
                        decompiler.pprint(out, statements, options)
                    partial.replace(target)
                    done += 1
                    log.write("OK %s\n" % path)
                    for line in options.log:
                        log.write("   %s\n" % line)
                except Exception:
                    failed += 1
                    partial.unlink(missing_ok=True)
                    log.write("ERROR %s\n%s\n" % (path, traceback.format_exc()))
        except Exception:
            log.write("ERROR unrpyc\n%s\n" % traceback.format_exc())
        finally:
            sys.path.pop(0)
            sys.modules.clear()
            sys.modules.update(saved_modules)
            sys.meta_path[:] = saved_meta_path

    print("JoiPlay: decompiled %d files, %d failed" % (done, failed))

init python:
    renpy.quit()

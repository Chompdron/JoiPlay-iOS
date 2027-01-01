"""Deja en la app, dentro del simulador, una copia de «The Question» por cada motor de Ren'Py.

Uso: python3 scripts/make_demo_games.py <datos de la app> <TheQuestionDemo.zip> <motor.zip>...
"""
import json
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

import make_engine_games

# Apunta en el registro por dónde va el juego, para que la prueba sepa si responde a los toques, y si
# encuentra una imagen con tilde y lee un texto con tildes, y si empieza sin pedir las voces del sistema.
# Abre un enlace en la séptima frase.
PROBE = '''
init 1000 python:
    _joiplay_phrases = []

    def _joiplay_label(name, abnormal):
        print("PRUEBA etiqueta " + name)

    def _joiplay_say(event, interact=True, **kwargs):
        if event == "show" and interact:
            if not hasattr(renpy.display.tts.platform_tts, "voices"):
                print("PRUEBA sin voces")
            print("PRUEBA frase")
            _joiplay_phrases.append(1)
            if len(_joiplay_phrases) == 7:
                renpy.open_url("https://example.com/")

    if (renpy.has_image("año", exact=True) and renpy.file("images/año.png").read()
            and len(open(config.gamedir + "/tildes.txt").read().strip()) == 3):
        print("PRUEBA tilde")

    config.label_callback = _joiplay_label
    config.all_character_callbacks.append(_joiplay_say)

# Sin menú principal: el juego empieza directamente.
label main_menu:
    return
'''


def text(value):
    return {"int": None, "string": value, "boolean": None}


data, demo, engines = Path(sys.argv[1]), sys.argv[2], sys.argv[3:]
games = {}
with tempfile.TemporaryDirectory() as temporary:
    with zipfile.ZipFile(demo) as archive:
        archive.extractall(temporary)
    source = next(Path(temporary).glob("*/game")).parent
    # Lo compilado es de la versión más nueva: cada motor tiene que compilarlo otra vez.
    shutil.rmtree(source / "game/cache", ignore_errors=True)
    for compiled in source.rglob("*.rpyc"):
        if compiled.with_suffix(".rpy").exists():
            compiled.unlink()
    (source / "game/testcases.rpy").unlink(missing_ok=True)
    (source / "game/zz_prueba.rpy").write_text(PROBE, encoding="utf-8")
    shutil.copy(Path(__file__).with_name("prueba.webm"), source / "game")
    # Con la tilde aparte de la letra, como la guarda muchas veces iOS.
    shutil.copy(source / "ios-icon.png", source / "game/images/an\u0303o.png")
    (source / "game/tildes.txt").write_text("año", encoding="utf-8")
    for engine in engines:
        version = Path(engine).stem
        game = "demo-" + version
        folder = data / "Documents/JoiPlay/games" / game
        shutil.rmtree(folder, ignore_errors=True)
        shutil.copytree(source, folder)
        (folder / "settings.json").write_text(json.dumps({"renpy": {"renpy_engine": text(version)}}))
        # Con la ruta de otra instalación, para comprobar que JoiPlay encuentra la carpeta.
        games[game] = {
            "title": "Demo " + version,
            "id": game,
            "folder": "/antes/Documents/JoiPlay/games/" + game,
            "icon": "ios-icon.png",
            "type": "renpy",
        }

# Uno de Live2D con cada versión de su interfaz, que cambió en Ren'Py 8.5.
versions = sorted(Path(engine).stem for engine in engines)
new = [version for version in versions if [int(part) for part in version.split(".")] >= [8, 5]]
old = [version for version in versions if version not in new]
for game, kind in make_engine_games.make(data / "Documents/JoiPlay/games", old[:1] + new[-1:]).items():
    games[game] = {"title": "Prueba " + game, "id": game, "folder": "/antes/Documents/JoiPlay/games/" + game, "type": kind}

configuration = data / "Library/Application Support/configuration"
configuration.mkdir(parents=True, exist_ok=True)
(configuration / "games.json").write_text(json.dumps({"map": games}))
print("Juegos de prueba:", ", ".join(games))

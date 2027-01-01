"""Juegos mínimos para probar los motores de RPG Maker, Godot, Flash y Live2D en el simulador.

Empiezan en verde, se ponen en azul al pulsar una tecla y después piden que se escriba algo. Lo usa
make_demo_games.py.
"""
import json
import struct
import zlib
from pathlib import Path

GREEN, BLUE, RED = (0, 255, 0), (0, 0, 255), (255, 0, 0)


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data.encode("utf-8") if isinstance(data, str) else data)


# RPG Maker: los scripts van comprimidos dentro de una lista guardada con Marshal, el formato de Ruby.

def marshal_number(n):
    if n == 0:
        return b"\0"
    if n < 123:
        return bytes([n + 5])
    size = (n.bit_length() + 7) // 8
    return bytes([size]) + n.to_bytes(size, "little")


def marshal(value):
    if isinstance(value, int):
        return b"i" + marshal_number(value)
    if isinstance(value, bytes):
        return b'"' + marshal_number(len(value)) + value
    return b"[" + marshal_number(len(value)) + b"".join(map(marshal, value))


RPG_SCRIPT = """
def prueba(texto)
  $stdout.puts("PRUEBA " + texto)
  $stdout.flush
end

fondo = Sprite.new
fondo.bitmap = Bitmap.new(Graphics.width, Graphics.height)
fondo.bitmap.fill_rect(0, 0, fondo.bitmap.width, fondo.bitmap.height, Color.new(0, 255, 0))
Graphics.update
prueba("listo " + RUBY_VERSION)
loop do
  Graphics.update
  Input.update
  if Input.trigger?(Input::C)
    fondo.bitmap.fill_rect(0, 0, fondo.bitmap.width, fondo.bitmap.height, Color.new(0, 0, 255))
    prueba("tecla")
    break
  end
end
Input.text_input = true
texto = ""
loop do
  Graphics.update
  Input.update
  texto += Input.gets
  break if texto.length >= 3
end
Input.text_input = false
prueba("nombre " + texto)
loop do
  Graphics.update
  Input.update
end
"""


def rpg_maker(folder, library, scripts, source=RPG_SCRIPT, rtp=""):
    write(folder / "Game.ini", "[Game]\r\nLibrary=%s\r\nScripts=Data\\%s\r\nTitle=%s\r\nRTP1=%s\r\n" % (
        library, scripts, folder.name, rtp))
    write(folder / "Data" / scripts, b"\x04\x08" + marshal([[1, b"Main", zlib.compress(source.encode("utf-8"))]]))


# Godot: un paquete con el proyecto en texto y una textura en el formato de los juegos para ordenador,
# que los iPhone no tienen.

DXT1_GREEN = struct.pack("<HHI", 0x07E0, 0x07E0, 0) * 256  # 64 x 64

GODOT_SCRIPT = """extends TextureRect

var campo

func _ready():
\tprint("PRUEBA listo ", Engine.get_version_info()["string"])
%s

func _input(event):
\tif campo == null and event is InputEventKey and event.pressed:
\t\tprint("PRUEBA tecla")
\t\tvar azul = ColorRect.new()
\t\tazul.color = Color(0, 0, 1)
\t\tazul.anchor_right = 1
\t\tazul.anchor_bottom = 1
\t\tadd_child(azul)
\t\tcampo = LineEdit.new()
\t\tadd_child(campo)
\t\tcampo.%s
\t\tcampo.call_deferred("%s")

func _escrito(texto):
\tprint("PRUEBA nombre ", texto)
\tget_tree().quit()
"""

GODOT3 = {
    "project.godot": """config_version=4

[application]

config/name="Prueba de Godot 3"
run/main_scene="res://main.tscn"

[display]

window/size/width=320
window/size/height=480
window/stretch/mode="2d"
window/stretch/aspect="expand"
window/handheld/orientation="portrait"

[rendering]

quality/driver/driver_name="GLES2"
""",
    "main.tscn": """[gd_scene load_steps=3 format=2]

[ext_resource path="res://textura.png" type="Texture" id=1]
[ext_resource path="res://main.gd" type="Script" id=2]

[node name="Main" type="TextureRect"]
anchor_right = 1.0
anchor_bottom = 1.0
texture = ExtResource( 1 )
expand = true
script = ExtResource( 2 )
""",
    "main.gd": GODOT_SCRIPT % ("""\tvar partida = File.new()
\tpartida.open("user://partida.txt", File.WRITE)
\tpartida.store_string("guardado")
\tpartida.close()""", 'connect("text_entered", self, "_escrito")', "grab_focus"),
    "textura.png.import": """[remap]

importer="texture"
type="StreamTexture"
path.s3tc="res://.import/textura.s3tc.stex"
metadata={
"imported_formats": [ "s3tc" ],
"vram_texture": true
}
""",
    # Ancho, alto, indicadores y formato de la imagen: 17 es DXT1.
    ".import/textura.s3tc.stex": b"GDST" + struct.pack("<HHHHII", 64, 0, 64, 0, 0, 17) + DXT1_GREEN,
}

GODOT4 = {
    "project.godot": """config_version=5

[application]

config/name="Prueba de Godot 4"
run/main_scene="res://main.tscn"

[display]

window/size/viewport_width=320
window/size/viewport_height=480
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"
window/handheld/orientation=1
""",
    "main.tscn": """[gd_scene load_steps=3 format=3]

[ext_resource type="Texture2D" path="res://textura.png" id="1"]
[ext_resource type="Script" path="res://main.gd" id="2"]

[node name="Main" type="TextureRect"]
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
texture = ExtResource("1")
expand_mode = 1
script = ExtResource("2")
""",
    "main.gd": GODOT_SCRIPT % ("""\tvar partida = FileAccess.open("user://partida.txt", FileAccess.WRITE)
\tpartida.store_string("guardado")
\tpartida.close()""", "text_submitted.connect(_escrito)", "edit"),
    "textura.png.import": """[remap]

importer="texture"
type="CompressedTexture2D"
path.s3tc="res://.godot/imported/textura.s3tc.ctex"
metadata={
"imported_formats": ["s3tc_bptc"],
"vram_texture": true
}
""",
    ".godot/imported/textura.s3tc.ctex": b"GST2" + struct.pack("<8I", 1, 64, 64, 0, 0, 0, 0, 0)
    + struct.pack("<IHHII", 0, 64, 64, 0, 17) + DXT1_GREEN,
}


def godot_pack(files, major, minor):
    """Paquete del formato 1 (Godot 3) o 2 (Godot 4), con las posiciones relativas a su comienzo."""
    new = major >= 4
    files = {"res://" + name: data.encode("utf-8") if isinstance(data, str) else data for name, data in files.items()}
    names = {name: name.encode("utf-8") + b"\0" * (-len(name.encode("utf-8")) % 4) for name in files}
    header = b"GDPC" + struct.pack("<4I", 2 if new else 1, major, minor, 0)
    size = len(header) + (12 if new else 0) + 64 + 4 + sum(len(n) + (40 if new else 36) for n in names.values())
    directory, body = b"", b""
    for name, data in files.items():
        offset = len(body) if new else size + len(body)
        directory += struct.pack("<I", len(names[name])) + names[name] + struct.pack("<QQ", offset, len(data)) + b"\0" * 16
        if new:
            directory += struct.pack("<I", 0)
        body += data + b"\0" * (-len(data) % 16)
    if new:
        header += struct.pack("<IQ", 2, size)
    return header + b"\0" * 64 + struct.pack("<I", len(files)) + directory + body


def program_with_pack(pack):
    return b"MZ" + b"\0" * 1022 + pack + struct.pack("<Q", len(pack)) + b"GDPC"


# Flash: un rectángulo de cada color y un script que mira el teclado en cada vuelta de la animación.

def swf_bits(*fields):
    text = "".join(format(value & ((1 << size) - 1), "0%db" % size) for value, size in fields)
    text += "0" * (-len(text) % 8)
    return bytes(int(text[i:i + 8], 2) for i in range(0, len(text), 8))


def swf_rect(width, height):
    return swf_bits((15, 5), (0, 15), (width, 15), (0, 15), (height, 15))


def swf_tag(code, data=b""):
    return struct.pack("<HI", code << 6 | 63, len(data)) + data


def swf_rectangle(number, color, width, height):
    """Forma con un relleno liso y cuatro lados."""
    styles = bytes([1, 0, *color, 0, 0x10])
    # Empieza en el origen y deja el relleno a la derecha de cada lado.
    bits = [(0, 1), (0b00101, 5), (1, 5), (0, 1), (0, 1), (1, 1)]
    for dx, dy in [(width, 0), (0, height), (-width, 0), (0, -height)]:
        bits += [(1, 1), (1, 1), (13, 4), (1, 1), (dx, 15), (dy, 15)]
    return swf_tag(2, struct.pack("<H", number) + swf_rect(width, height) + styles + swf_bits(*bits, (0, 6)))


def swf(width=6400, height=9600):
    def push(*values):
        data = b"".join(b"\0" + v.encode() + b"\0" if isinstance(v, str) else b"\7" + struct.pack("<i", v) for v in values)
        return b"\x96" + struct.pack("<H", len(data)) + data

    def go(frame):
        return b"\x81" + struct.pack("<HH", 2, frame)

    def frame(shape, *actions):
        """Cambia el rectángulo que se ve, si se pide otro, y ejecuta las acciones."""
        place = swf_tag(5, struct.pack("<HH", shape - 1, 1)) if shape and shape > 1 else b""
        place += swf_tag(4, struct.pack("<HH", shape, 1) + b"\0") if shape else b""
        return place + swf_tag(12, b"".join(actions) + b"\0") + swf_tag(1)

    def wait_for(key, target):
        """if (Key.isDown(key)) gotoAndPlay(target)"""
        jump = go(target) + play
        down = push(key, 1, "Key") + b"\x1c" + push("isDown") + b"\x52"
        return down + b"\x12\x9d" + struct.pack("<Hh", 2, len(jump)) + jump

    play, stop = b"\x06", b"\x07"
    frames = [
        frame(1, wait_for(13, 2)), frame(None, go(0), play),  # verde hasta que se pulsa Intro
        frame(2, wait_for(65, 4)), frame(None, go(2), play),  # azul hasta que se escribe una A
        frame(3, stop),  # rojo
    ]
    body = swf_rect(width, height) + struct.pack("<HH", 30 << 8, len(frames)) + swf_tag(9, bytes(GREEN))
    body += b"".join(swf_rectangle(number, color, width, height) for number, color in enumerate([GREEN, BLUE, RED], 1))
    body += b"".join(frames) + swf_tag(0)
    return b"FWS\x08" + struct.pack("<I", 8 + len(body)) + body


def live2d(folder, model, engine):
    write(folder / "game/modelo/modelo.moc3", model.read_bytes())
    write(folder / "game/modelo/modelo.model3.json", json.dumps({
        "Version": 3, "FileReferences": {"Moc": "modelo.moc3", "Textures": ["textura.png"]}}))
    write(folder / "game/modelo/textura.png", png(GREEN))
    write(folder / "game/options.rpy", 'define config.name = "Live2D"\ndefine config.gl2 = True\n')
    write(folder / "game/gui.rpy", "init python:\n    gui.init(1280, 720)\n")
    write(folder / "game/script.rpy", """
image modelo = Live2D("modelo")

screen say(who, what):
    text what id "what"

label main_menu:
    return

label start:
    show modelo:
        align (0.5, 0.5)
    with None
    $ renpy.pause(1.0, hard=True)
    $ print("PRUEBA frase")
    $ renpy.pause()
""")
    text = {"int": None, "string": engine, "boolean": None}
    write(folder / "settings.json", json.dumps({"renpy": {"renpy_engine": text}}))


def png(color, size=64):
    def chunk(name, data):
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))

    rows = (b"\0" + bytes([*color, 255]) * size) * size
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))


def make(games, engines):
    """Crea los juegos en la carpeta de JoiPlay y devuelve el tipo de cada uno."""
    rpg_maker(games / "rpg-xp", "RGSS104E.dll", "Scripts.rxdata")
    rpg_maker(games / "rpg-ace", "System\\RGSS301.dll", "Scripts.rvdata2")
    rpg_maker(games / "rpg-mkxp", "RGSS104E.dll", "Scripts.rxdata")
    write(games / "rpg-mkxp/mkxp.json", '{ // como los de verdad\n  "rgssVersion": 1,\n}')
    write(games / "rpg-mkxp/x64-msvcrt-ruby310.dll", b"MZ")
    rpg_maker(games / "rpg-error", "RGSS104E.dll", "Scripts.rxdata", 'raise "PRUEBA de error"', rtp="Standard")
    write(games / "godot-36/juego.pck", godot_pack(GODOT3, 3, 5))
    write(games / "godot-44/Juego.exe", program_with_pack(godot_pack(GODOT4, 4, 2)))
    write(games / "godot-48/juego.pck", godot_pack(GODOT4, 4, 6))
    write(games / "flash/juego.swf", swf())
    types = {"rpg-xp": "rpgmxp", "rpg-ace": "rpgmvxace", "rpg-mkxp": "mkxp-z", "rpg-error": "rpgmxp",
             "godot-36": "godot3", "godot-44": "godot4", "godot-48": "godot4", "flash": "flash"}
    for version in engines:
        name = "live2d-" + version
        live2d(games / name, Path(__file__).with_name("prueba.moc3"), version)
        types[name] = "renpy"
    return types

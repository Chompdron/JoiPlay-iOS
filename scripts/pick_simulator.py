"""Escribe el identificador de un iPhone o iPad simulado que esta versión de Xcode pueda usar.

Uso: pick_simulator.py [texto]   (prefiere los modelos cuyo nombre lo contiene; si no, un iPhone Pro)
"""
import json
import re
import subprocess
import sys


def output(*command):
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def version(text):
    return tuple(int(n) for n in re.findall(r"\d+", text)[:2])


wanted = " ".join(sys.argv[1:]).strip().lower()
family = "iPad" if "ipad" in wanted else "iPhone"


def preferred(name):
    if wanted:
        return wanted in name.lower()
    return re.fullmatch(r"iPhone \d+ Pro", name) is not None


sdk = version(output("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"))
runtimes = json.loads(output("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
candidates = []
for name, devices in runtimes.items():
    runtime = name.rsplit(".", 1)[-1]  # iOS-27-0
    if not runtime.startswith("iOS-"):
        continue
    for device in devices:
        if device["name"].startswith(family):
            # La versión mayor de iOS que no pase de la del SDK; dentro de ella manda el modelo.
            number = version(runtime)
            candidates.append((number <= sdk, number[0], preferred(device["name"]), number,
                               device["name"], device["udid"]))
if not candidates:
    raise SystemExit(f"No hay ningún {family} en el simulador: instala uno desde Xcode.")
best = max(candidates)
print(f"Simulador: {best[4]}, iOS {'.'.join(map(str, best[3]))}. "
      f"Hay: {', '.join(sorted({c[4] + ' (' + '.'.join(map(str, c[3])) + ')' for c in candidates}))}", file=sys.stderr)
print(best[-1])

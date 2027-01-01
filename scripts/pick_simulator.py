"""Escribe el identificador de un iPhone simulado que esta versión de Xcode pueda usar.

Uso: pick_simulator.py [texto]   (prefiere los modelos cuyo nombre lo contiene; si no, un Pro)
"""
import json
import re
import subprocess
import sys


def output(*command):
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def version(text):
    return tuple(int(n) for n in re.findall(r"\d+", text)[:2])


def preferred(name):
    if len(sys.argv) > 1:
        return sys.argv[1].lower() in name.lower()
    return re.fullmatch(r"iPhone \d+ Pro", name) is not None


sdk = version(output("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"))
runtimes = json.loads(output("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
candidates = []
for name, devices in runtimes.items():
    runtime = name.rsplit(".", 1)[-1]  # iOS-27-0
    if not runtime.startswith("iOS-"):
        continue
    for device in devices:
        if device["name"].startswith("iPhone"):
            # Mejor la más nueva que no pase de la del SDK.
            candidates.append((version(runtime) <= sdk, version(runtime), preferred(device["name"]),
                               device["name"], device["udid"]))
if not candidates:
    raise SystemExit("No hay ningún iPhone en el simulador: instala uno desde Xcode.")
best = max(candidates)
print(f"Simulador: {best[3]}, iOS {'.'.join(map(str, best[1]))}. "
      f"Hay: {', '.join(sorted({c[3] for c in candidates}))}", file=sys.stderr)
print(best[-1])

"""Escribe el identificador de un iPhone simulado que esta versión de Xcode pueda usar."""
import json
import re
import subprocess


def output(*command):
    return subprocess.run(command, check=True, capture_output=True, text=True).stdout


def version(text):
    return tuple(int(n) for n in re.findall(r"\d+", text)[:2])


sdk = version(output("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"))
runtimes = json.loads(output("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
candidates = []
for name, devices in runtimes.items():
    runtime = name.rsplit(".", 1)[-1]  # iOS-27-0
    iphones = [d["udid"] for d in devices if d["name"].startswith("iPhone")]
    if runtime.startswith("iOS-") and iphones:
        # Mejor la más nueva que no pase de la del SDK.
        candidates.append((version(runtime) <= sdk, version(runtime), iphones[0]))
if not candidates:
    raise SystemExit("No hay ningún iPhone en el simulador: instala uno desde Xcode.")
print(max(candidates)[-1])

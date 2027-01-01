"""Saca un archivo de un .zip remoto sin descargarlo entero, con peticiones Range.

Las plantillas de Godot para exportar ocupan más de 1 GB y solo hace falta la de iOS.
Uso: remote_zip.py URL archivo destino
"""
import io
import shutil
import sys
import urllib.request
import zipfile


class RemoteFile(io.RawIOBase):
    def __init__(self, url):
        with urllib.request.urlopen(urllib.request.Request(url, method="HEAD")) as response:
            self.url = response.url
            self.size = int(response.headers["Content-Length"])
        self.position = 0

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.position

    def seek(self, offset, whence=io.SEEK_SET):
        self.position = {io.SEEK_SET: 0, io.SEEK_CUR: self.position, io.SEEK_END: self.size}[whence] + offset
        return self.position

    def readinto(self, buffer):
        if self.position >= self.size:
            return 0
        last = min(self.position + len(buffer), self.size) - 1
        request = urllib.request.Request(self.url, headers={"Range": f"bytes={self.position}-{last}"})
        with urllib.request.urlopen(request) as response:
            data = response.read()
        buffer[:len(data)] = data
        self.position += len(data)
        return len(data)


url, name, target = sys.argv[1:]
with zipfile.ZipFile(io.BufferedReader(RemoteFile(url), 8 << 20)) as archive:
    with archive.open(name) as source, open(target, "wb") as output:
        shutil.copyfileobj(source, output, 8 << 20)

# SPDX-FileCopyrightText: 2026 RenPlay Contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Launch entrypoint for embedded Ren'Py 7.x (Python 2.7) and 8.x (Python 3.x)
# runtimes inside RenPlay on iOS.

from __future__ import print_function, absolute_import

import os
import socket
import sys
import warnings

os.system = lambda cmd: 0

_ALLOW_NETWORK = os.environ.get("RENPY_ALLOW_NETWORK", "0") == "1"
if not _ALLOW_NETWORK:
    import errno
    _orig_connect = socket.socket.connect
    _orig_connect_ex = socket.socket.connect_ex

    def _is_loopback_address(address):
        host = address[0] if isinstance(address, tuple) and len(address) > 0 else ""
        return host in ("127.0.0.1", "::1", "localhost")

    def _blocked_connect(self, address, *args, **kwargs):
        if _is_loopback_address(address):
            return _orig_connect(self, address, *args, **kwargs)
        raise socket.error("Network access disabled by RenPlay")

    def _blocked_connect_ex(self, address, *args, **kwargs):
        if _is_loopback_address(address):
            return _orig_connect_ex(self, address, *args, **kwargs)
        return getattr(errno, "EACCES", 13)

    socket.socket.connect = _blocked_connect
    socket.socket.connect_ex = _blocked_connect_ex

_GAME_ROOT = os.environ.get("RENPY_GAME_DIRECTORY", "")
if _GAME_ROOT and os.path.isdir(_GAME_ROOT):
    os.chdir(_GAME_ROOT)

_orig_expanduser = os.path.expanduser


def _ios_expanduser(path):
    if path.startswith("~"):
        base = _GAME_ROOT if _GAME_ROOT else os.getcwd()
        rest = path[1:].lstrip("/\\")
        return os.path.join(base, rest) if rest else base
    return _orig_expanduser(path)


os.path.expanduser = _ios_expanduser


def path_to_gamedir(basedir, name):
    if _GAME_ROOT:
        candidate = os.path.join(_GAME_ROOT, "game")
        if os.path.isdir(candidate):
            return candidate
        if os.path.isdir(_GAME_ROOT):
            return _GAME_ROOT

    for sub in (name, "game", "data", "launcher/game"):
        if sub == "renpy":
            continue
        candidate = os.path.join(basedir, sub)
        if os.path.isdir(candidate):
            return candidate

    return basedir


def path_to_common(renpy_base):
    common = os.path.join(renpy_base, "renpy", "common")
    if os.path.isdir(common):
        return common
    return None


def path_to_saves(gamedir, save_directory=None):
    override = os.environ.get("RENPY_SAVE_DIRECTORY", "")
    if override:
        if save_directory in ("tokens", "backups"):
            target = os.path.join(os.path.dirname(override), "_" + save_directory)
        else:
            target = override
        if not os.path.isdir(target):
            try:
                os.makedirs(target)
            except OSError:
                pass
        return target

    fallback = os.path.join(gamedir, "saves")
    if not os.path.isdir(fallback):
        try:
            os.makedirs(fallback)
        except OSError:
            pass
    return fallback


def path_to_logdir(basedir):
    override = os.environ.get("RENPY_LOG_DIRECTORY", "")
    if override:
        if not os.path.isdir(override):
            try:
                os.makedirs(override)
            except OSError:
                pass
        return override
    return basedir


_MP_DIR = os.environ.get("RENPY_MULTIPERSISTENT", "")
if _MP_DIR and not os.path.isdir(_MP_DIR):
    try:
        os.makedirs(_MP_DIR)
    except OSError:
        pass


_SMB_HOOK_INSTALLED = False


def _install_renplay_smb_loader(renpy_mod):
    global _SMB_HOOK_INSTALLED
    if _SMB_HOOK_INSTALLED:
        return
    _SMB_HOOK_INSTALLED = True

    candidates = []
    if _GAME_ROOT:
        candidates.append(os.path.join(_GAME_ROOT, ".renplay_smb_index.tsv"))
    gamedir = getattr(renpy_mod.config, "gamedir", "")
    if gamedir:
        candidates.append(os.path.join(gamedir, ".renplay_smb_index.tsv"))
        candidates.append(os.path.join(os.path.dirname(gamedir), ".renplay_smb_index.tsv"))

    manifest_path = None
    for cand in candidates:
        if cand and os.path.isfile(cand):
            manifest_path = cand
            break
    if manifest_path is None:
        return

    import ctypes
    import io
    import unicodedata

    ssize_t = getattr(ctypes, "c_ssize_t", ctypes.c_long)
    pread_fn = None
    try:
        proc = ctypes.CDLL(None)
        fn = getattr(proc, "renplay_smb_pread", None)
        if fn is not None:
            fn.argtypes = [ctypes.c_char_p, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_size_t]
            fn.restype = ssize_t
            pread_fn = fn
    except Exception:
        pread_fn = None

    if pread_fn is None:
        try:
            import pyobjus
            bridge = pyobjus.autoclass("RenPlayRuntimeBridge")
            addr = int(bridge.smbPreadSymbolAddress())
            if addr:
                cft = ctypes.CFUNCTYPE(
                    ssize_t,
                    ctypes.c_char_p,
                    ctypes.c_uint64,
                    ctypes.c_void_p,
                    ctypes.c_size_t,
                )
                pread_fn = cft(addr)
        except Exception:
            pread_fn = None

    if pread_fn is None:
        print("RenPlay SMB loader warning: renplay_smb_pread symbol unavailable")
        return

    entries = {}
    entries_lower = {}
    logical_list = []

    try:
        with io.open(manifest_path, "r", encoding="utf-8") as fp:
            for raw_line in fp:
                line = raw_line.rstrip("\r\n")
                if not line or line.startswith("#"):
                    continue
                cols = line.split("\t")
                if len(cols) < 4:
                    continue
                kind, logical, smb_rel, spec = cols[0], cols[1], cols[2], cols[3]
                smb_rel_bytes = smb_rel.encode("utf-8") if not isinstance(smb_rel, bytes) else smb_rel
                if kind == "L":
                    size = int(spec)
                    record = [(smb_rel_bytes, 0, size, b"")]
                    total_size = size
                elif kind == "R":
                    segs = []
                    total_size = 0
                    for part in spec.split(";"):
                        if not part:
                            continue
                        pfields = part.split(":")
                        if len(pfields) < 2:
                            continue
                        off = int(pfields[0])
                        body_len = int(pfields[1])
                        hex_prefix = pfields[2] if len(pfields) >= 3 else ""
                        if hex_prefix:
                            if hasattr(bytes, "fromhex"):
                                prefix = bytes.fromhex(hex_prefix)
                            else:
                                prefix = hex_prefix.decode("hex")
                        else:
                            prefix = b""
                        segs.append((smb_rel_bytes, off, body_len, prefix))
                        total_size += len(prefix) + body_len
                    if not segs:
                        continue
                    record = segs
                else:
                    continue

                if logical not in entries:
                    logical_list.append(logical)
                entries[logical] = (record, total_size)
                entries_lower[unicodedata.normalize("NFC", logical.lower())] = logical
    except Exception as exc:
        print("RenPlay SMB manifest parse error:", exc)
        return

    loader = renpy_mod.loader
    buffer_factory = getattr(loader, "RWopsIO", None)
    io_buffer_cls = None
    if buffer_factory is None:
        try:
            from renpy.pygame.iostream import IOBuffer as _IOBuffer
            io_buffer_cls = _IOBuffer
        except Exception:
            io_buffer_cls = None

    _smb_error_state = {"count": 0}

    def _smb_pread_exact(rel_bytes, offset, length):
        if length <= 0:
            return b""
        buf = ctypes.create_string_buffer(length)
        got_total = 0
        base_ptr = ctypes.addressof(buf)
        while got_total < length:
            n = pread_fn(rel_bytes, offset + got_total, base_ptr + got_total, length - got_total)
            if n < 0:
                if _smb_error_state["count"] < 10:
                    _smb_error_state["count"] += 1
                    try:
                        rel_str = rel_bytes.decode("utf-8", "replace") if isinstance(rel_bytes, bytes) else str(rel_bytes)
                        sys.stderr.write("[RenPlay] SMB read failed for %s at %d (err=%d)\n" % (rel_str, offset + got_total, int(n)))
                        sys.stderr.flush()
                    except Exception:
                        pass
                break
            if n == 0:
                break
            got_total += int(n)
        if got_total == length:
            return buf.raw
        return buf.raw[:got_total]

    def _wrap_memory_stream(data, name):
        if buffer_factory is not None:
            return io.BufferedReader(buffer_factory.from_buffer(data, name=name))
        if io_buffer_cls is not None:
            return io.BufferedReader(io_buffer_cls(data, name=name))
        return io.BytesIO(data)

    class _RenPlaySMBRawIO(io.RawIOBase):
        _SMALL_BUF_SIZE = 65536

        def __init__(self, name, segments, total_size):
            # Keep name private so Python 2.7 to_rwops() does not pass a virtual path to SDL_RWFromFile.
            self._name = name
            self._segments = segments
            self._total_size = total_size
            self._pos = 0
            self._closed = False
            self._buf = b""
            self._buf_start = 0

        def readable(self):
            return True

        def seekable(self):
            return True

        def writable(self):
            return False

        def tell(self):
            return self._pos

        def seek(self, offset, whence=0):
            if whence == 0:
                new_pos = offset
            elif whence == 1:
                new_pos = self._pos + offset
            elif whence == 2:
                new_pos = self._total_size + offset
            else:
                raise ValueError("Invalid whence")
            if new_pos < 0:
                new_pos = 0
            elif new_pos > self._total_size:
                new_pos = self._total_size
            self._pos = new_pos
            return self._pos

        def _read_raw_at(self, target_start, want):
            if want <= 0 or target_start >= self._total_size:
                return b""

            if len(self._segments) == 1:
                rel_bytes, smb_off, body_len, prefix = self._segments[0]
                if not prefix:
                    read_len = min(want, max(0, body_len - target_start))
                    if read_len <= 0:
                        return b""
                    return _smb_pread_exact(rel_bytes, smb_off + target_start, read_len)

            chunks = []
            cur_voff = 0
            target_end = target_start + want

            for rel_bytes, smb_off, body_len, prefix in self._segments:
                plen = len(prefix)
                if plen > 0:
                    p_start = cur_voff
                    p_end = p_start + plen
                    ov_start = max(p_start, target_start)
                    ov_end = min(p_end, target_end)
                    if ov_end > ov_start:
                        chunks.append(prefix[ov_start - p_start : ov_end - p_start])
                    cur_voff = p_end

                if body_len > 0:
                    b_start = cur_voff
                    b_end = b_start + body_len
                    ov_start = max(b_start, target_start)
                    ov_end = min(b_end, target_end)
                    if ov_end > ov_start:
                        read_off = smb_off + (ov_start - b_start)
                        chunks.append(_smb_pread_exact(rel_bytes, read_off, ov_end - ov_start))
                    cur_voff = b_end

                if cur_voff >= target_end:
                    break

            return b"".join(chunks)

        def read(self, size=-1):
            if self._closed or self._pos >= self._total_size:
                return b""
            if size is None or size < 0:
                want = self._total_size - self._pos
            else:
                want = min(size, self._total_size - self._pos)
            if want <= 0:
                return b""

            if want < self._SMALL_BUF_SIZE:
                if self._buf and self._buf_start <= self._pos and (self._pos + want) <= (self._buf_start + len(self._buf)):
                    off = self._pos - self._buf_start
                    data = self._buf[off : off + want]
                    self._pos += len(data)
                    return data

                fill_len = min(self._SMALL_BUF_SIZE, self._total_size - self._pos)
                buf_data = self._read_raw_at(self._pos, fill_len)
                self._buf_start = self._pos
                self._buf = buf_data
                data = buf_data[:want]
                self._pos += len(data)
                return data

            data = self._read_raw_at(self._pos, want)
            self._pos += len(data)
            return data

        def read1(self, size=-1):
            return self.read(size)

        def readinto(self, b):
            base_view = memoryview(b)
            view = base_view
            try:
                if hasattr(base_view, "cast") and getattr(base_view, "format", "B") != "B":
                    view = base_view.cast("B")
                data = self.read(len(view))
                n = len(data)
                if n > 0:
                    try:
                        view[:n] = data
                    except (TypeError, ValueError):
                        b[:n] = data
                return n
            finally:
                if view is not base_view and hasattr(view, "release"):
                    view.release()
                if hasattr(base_view, "release"):
                    base_view.release()

        def close(self):
            self._buf = b""
            self._closed = True
            super(_RenPlaySMBRawIO, self).close()

    def _renplay_scandirfiles_smb(add, seen):
        files = loader.game_files
        lower_map = loader.lower_map
        for logical in logical_list:
            add(None, logical, files, seen)
            norm_key = unicodedata.normalize("NFC", logical.lower())
            if norm_key not in lower_map:
                lower_map[norm_key] = logical

    def _renplay_load_from_smb(name):
        item = entries.get(name)
        canonical = name
        if item is None:
            mapped = entries_lower.get(unicodedata.normalize("NFC", name.lower()))
            if mapped is not None:
                canonical = mapped
                item = entries.get(mapped)
        if item is None:
            return None

        segments, total_size = item
        if total_size <= 4 * 1024 * 1024:
            parts = []
            for rel_bytes, smb_off, body_len, prefix in segments:
                if prefix:
                    parts.append(prefix)
                if body_len > 0:
                    parts.append(_smb_pread_exact(rel_bytes, smb_off, body_len))
            return _wrap_memory_stream(b"".join(parts), canonical)

        return _RenPlaySMBRawIO(canonical, segments, total_size)

    _orig_loadable_core = getattr(loader, "loadable_core", None)
    if _orig_loadable_core is not None:
        def _renplay_loadable_core(name):
            norm = unicodedata.normalize("NFC", name.lower())
            if name in entries or norm in entries_lower:
                return True
            return _orig_loadable_core(name)
        loader.loadable_core = _renplay_loadable_core

    loader.scandirfiles_callbacks.append(_renplay_scandirfiles_smb)
    loader.file_open_callbacks.append(_renplay_load_from_smb)


def _install_renplay_savetoken_hooks(renpy_mod):
    try:
        import renpy.savetoken as _st
    except Exception:
        return
    if getattr(_st, "_renplay_savetoken_hooked", False):
        return

    def _trust_signature_keys(signatures):
        if not signatures:
            return
        try:
            get_keys = getattr(_st, "get_keys_from_signatures", None)
            vkeys = getattr(_st, "verifying_keys", None)
            if get_keys is None or vkeys is None:
                return
            added = []
            for k in get_keys(signatures):
                if k and k not in vkeys:
                    vkeys.append(k)
                    added.append(k)
            token_dir = getattr(_st, "token_dir", None)
            encode_line = getattr(_st, "encode_line", None)
            if added and token_dir and encode_line is not None:
                try:
                    if not os.path.isdir(token_dir):
                        os.makedirs(token_dir)
                    keys_fn = os.path.join(token_dir, "security_keys.txt")
                    with open(keys_fn, "a") as fp:
                        for k in added:
                            fp.write(encode_line("verifying-key", k))
                except Exception:
                    pass
        except Exception:
            pass

    _orig_check_load = getattr(_st, "check_load", None)
    _verify_data = getattr(_st, "verify_data", None)
    if _orig_check_load is not None and _verify_data is not None:
        def _renplay_check_load(log, signatures):
            if _verify_data(log, signatures):
                return True
            if not signatures:
                return True
            if _verify_data(log, signatures, False):
                _trust_signature_keys(signatures)
                return True
            return _orig_check_load(log, signatures)

        _st.check_load = _renplay_check_load

    _orig_check_persistent = getattr(_st, "check_persistent", None)
    if _orig_check_persistent is not None and _verify_data is not None:
        def _renplay_check_persistent(data, signatures):
            if _orig_check_persistent(data, signatures):
                return True
            if not signatures:
                return True
            if _verify_data(data, signatures, False):
                _trust_signature_keys(signatures)
                return True
            return False

        _st.check_persistent = _renplay_check_persistent

    _st._renplay_savetoken_hooked = True


# Compatibility patches ported from JoiPlay's Ren'Py fork (https://github.com/joiplay/renpy).
# JoiPlay edits the engine sources; wrapping the same functions here covers every bundled
# engine without rebuilding it. The store-level ones are in 99renplay_overrides.rpy.
_FALLBACK_FONT = "DejaVuSans.ttf"


def _compat_wrap(owner, name, make_wrapper):
    original = getattr(owner, name)
    if not getattr(original, "_renplay_compat", False):
        wrapper = make_wrapper(original)
        wrapper._renplay_compat = True
        setattr(owner, name, wrapper)


def _read_text(path):
    import io
    # No utf-8-sig here: the Python 2.7 runtime is trimmed and doesn't have that codec.
    with io.open(path, "r", encoding="utf-8", errors="replace") as fp:
        return fp.read().lstrip(u"\ufeff")


def _load_script_patches():
    """
    Reads JoiPlay's patches.json, {"renpy": [{"key": old, "value": new}, ...]}, from the
    game folder and from RENPY_PATCHPATH (JoiPlay's shared patches). Each entry is a text
    replacement made in .rpy files before parsing them.
    """
    import json

    patches = []
    for path in (os.path.join(_GAME_ROOT, "patches.json"), os.environ.get("RENPY_PATCHPATH", "")):
        if not path or not os.path.isfile(path):
            continue
        try:
            entries = json.loads(_read_text(path))["renpy"]
            found = [(entry["key"], entry["value"]) for entry in entries if entry["key"]]
        except Exception as exc:
            print("JoiPlay: ignored %s: %r" % (path, exc))
            continue
        print("JoiPlay: loaded %d script patches from %s" % (len(found), os.path.basename(path)))
        patches.extend(patch for patch in found if patch not in patches)
    return patches


def _speak_on_demand(engine_voice):
    """
    Ren'Py 8.6 lists all the voices of the system before the game starts, even if it never speaks. iOS needs
    more than a second for that, and minutes when it is busy.
    """
    class AppleTTS(object):
        voice = None

        def wake(self):
            if self.voice is None:
                self.voice = engine_voice()
            return self.voice

        def speak(self, text):
            self.wake().speak(text)

        def get_tts_voices(self):
            return self.wake().get_tts_voices()

        def is_speaking(self):
            return self.voice is not None and self.voice.is_speaking()

        def stop(self):
            if self.voice is not None:
                self.voice.stop()

    return AppleTTS


def _install_joiplay_settings(renpy_mod):
    """Settings that the engine reads before running any script; see 99joiplay_settings.rpy."""
    if os.environ.get("RENPY_RECOMPILE") == "1":
        # main() copies this flag to renpy.game.args.compile before loading the scripts.
        renpy_mod.session["compile"] = True

    # iOS often stores the accents of a file name apart from their letters, and scripts do not write them
    # that way. Ren'Py names images and languages after the files without noticing.
    from unicodedata import normalize

    def join_accents(original):
        def walkdir(path, *args):
            return [normalize("NFC", name) for name in original(path, *args)]
        return walkdir

    _compat_wrap(renpy_mod.loader, "walkdir", join_accents)

    tts = renpy_mod.display.tts
    if hasattr(getattr(tts, "AppleTTS", None), "get_tts_voices"):
        _compat_wrap(tts, "AppleTTS", _speak_on_demand)

    # Ren'Py looks for the Live2D functions inside the executable of the app, and here they are in a
    # framework of their own.
    live2d = os.environ.get("JOIPLAY_LIVE2D")
    if live2d:
        def load_from_app(original):
            def load(filename):
                return original(live2d.encode("utf-8"))
            return load

        try:
            from renpy.gl2 import live2dmodel
            _compat_wrap(live2dmodel, "load", load_from_app)
        except Exception as exc:
            print("JoiPlay: Live2D unavailable: %r" % (exc,))


def _install_renplay_compat_patches(renpy_mod):
    if os.environ.get("RENPY_COMPAT_PATCHES") != "1" or os.environ.get("RENPY_SAFE_MODE") == "1":
        return

    font = renpy_mod.text.font
    lexer = renpy_mod.lexer
    loadsave = renpy_mod.loadsave
    parser = renpy_mod.parser

    # Names that loadsave had in older engines, and that some games and mods still use.
    if not hasattr(loadsave, "pickle"):
        import pickle
        loadsave.pickle = pickle
    if not hasattr(loadsave, "dumps"):
        loadsave.dumps = renpy_mod.compat.pickle.dumps

    def ignore_infinite_loop(original):
        def check_infinite_loop():
            try:
                original()
            except Exception as exc:
                # The engine moves its deadline before raising, so this is at most once a minute.
                print("RenPlay: ignored %r" % (exc,))
        return check_infinite_loop

    def ignore_tooltip_errors(original):
        def get_tooltip(action):
            try:
                return original(action)
            except Exception:
                return None
        return get_tooltip

    def replace_missing_font(original):
        def load_face(fn, shaper):
            try:
                return original(fn, shaper)
            except Exception:
                name = fn.split("@", 1)[-1]
                if name == _FALLBACK_FONT or renpy_mod.loader.loadable(name, directory="fonts"):
                    raise
            print("RenPlay: font %r not found, using %s" % (fn, _FALLBACK_FONT))
            face = font.face_cache[fn, shaper] = original(_FALLBACK_FONT, shaper)
            return face
        return load_face

    def allow_indented_start(original):
        def group_logical_lines(lines):
            if lines and lines[0][2].startswith(" "):
                indent = min(len(text) - len(text.lstrip(" ")) for _, _, text in lines)
                lines = [(filename, number, text[indent:]) for filename, number, text in lines]
            return original(lines)
        return group_logical_lines

    _compat_wrap(renpy_mod.execution, "check_infinite_loop", ignore_infinite_loop)
    _compat_wrap(renpy_mod.display.behavior, "get_tooltip", ignore_tooltip_errors)
    _compat_wrap(font, "load_face", replace_missing_font)
    # parser imports the lexer functions by name, so both modules need the wrapper.
    _compat_wrap(lexer, "group_logical_lines", allow_indented_start)
    _compat_wrap(parser, "group_logical_lines", allow_indented_start)

    patches = _load_script_patches()
    if not patches:
        return

    def patch_text(text):
        for key, value in patches:
            text = text.replace(key, value)
        return text

    def patch_source(original):
        def list_logical_lines(filename, filedata=None, *args, **kwargs):
            text = _read_text(filename) if filedata is None else filedata
            patched = patch_text(text)
            return original(filename, filedata if patched == text else patched, *args, **kwargs)
        return list_logical_lines

    def recompile_patched(original):
        def load_appropriate_file(self, compiled, source_extensions, dir, fn, *args):
            def is_patched(path):
                text = _read_text(path) if os.path.isfile(path) else ""
                return patch_text(text) != text

            if dir is None or not any(is_patched(dir + "/" + fn + ext) for ext in source_extensions):
                return original(self, compiled, source_extensions, dir, fn, *args)

            launch_args = renpy_mod.game.args
            saved_compile = launch_args.compile
            launch_args.compile = True
            try:
                return original(self, compiled, source_extensions, dir, fn, *args)
            finally:
                launch_args.compile = saved_compile
                # The .rpyc now holds patched code. Clearing the source digest at its end makes
                # the engine rebuild it from the .rpy once patches.json changes or is deleted.
                try:
                    with open(dir + "/" + fn + compiled, "r+b") as rpyc:
                        rpyc.seek(-16, 2)
                        rpyc.write(b"\0" * 16)
                except (IOError, OSError):
                    pass
        return load_appropriate_file

    _compat_wrap(lexer, "list_logical_lines", patch_source)
    _compat_wrap(parser, "list_logical_lines", patch_source)
    _compat_wrap(renpy_mod.script.Script, "load_appropriate_file", recompile_patched)


def predefined_searchpath(commondir):
    import renpy

    _install_renplay_smb_loader(renpy)
    _install_renplay_savetoken_hooks(renpy)
    _install_joiplay_settings(renpy)
    try:
        _install_renplay_compat_patches(renpy)
    except Exception as exc:
        print("RenPlay: compatibility patches unavailable: %r" % (exc,))

    searchpath = [renpy.config.gamedir]
    if "RENPY_SEARCHPATH" in os.environ:
        searchpath.extend(os.environ["RENPY_SEARCHPATH"].split("::"))
    if commondir and os.path.isdir(commondir):
        searchpath.append(commondir)
    return searchpath


android = False
renpy_base = os.path.dirname(os.path.abspath(__file__))
if renpy_base not in sys.path:
    sys.path.append(renpy_base)

warnings.simplefilter("ignore", DeprecationWarning)

if os.environ.get("RENPY_COMPAT_PATCHES") == "1" and os.environ.get("RENPY_SAFE_MODE") != "1":
    if not hasattr(os, "startfile"):
        os.startfile = lambda *args, **kwargs: None
    try:
        import ctypes as _compat_ctypes
        if not hasattr(_compat_ctypes, "windll"):
            class _DummyWinFunc(object):
                def __init__(self, dll_name, fn_name):
                    self._dll_name = dll_name
                    self._fn_name = fn_name
                def __call__(self, *args, **kwargs):
                    if self._dll_name == "user32" and self._fn_name == "GetSystemMetrics":
                        idx = args[0] if args else 0
                        return 1920 if idx == 0 else (1080 if idx == 1 else 0)
                    return 0
            class _DummyWinLib(object):
                def __init__(self, dll_name):
                    self._dll_name = dll_name
                def __getattr__(self, fn_name):
                    return _DummyWinFunc(self._dll_name, fn_name)
            class _DummyWinDLL(object):
                def __getattr__(self, dll_name):
                    return _DummyWinLib(dll_name.lower())
            _compat_ctypes.windll = _DummyWinDLL()
    except Exception:
        pass

import renpy.bootstrap

renpy.__main__ = sys.modules[__name__]


if __name__ == "__main__":
    try:
        renpy.bootstrap.bootstrap(renpy_base)
    except SystemExit as exc:
        print("RenPlay engine exited with status:", exc.code)

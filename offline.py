"""Offline voices with Piper (github.com/rhasspy/piper, MIT), used when there is no internet.

Piper is a separate program, downloaded once into the user's data folder (not bundled in the
app). Voices come from huggingface.co/rhasspy/piper-voices (one ~20-65 MB file per voice);
ui/piper_voices.json says which voice each voice language uses.
"""
import hashlib, io, json, os, re, shutil, subprocess, sys, tarfile, tempfile, threading
import urllib.parse, urllib.request, wave, zipfile

ENGINE_VERSION = "2023.11.14-2"
ENGINE_URL = "https://github.com/rhasspy/piper/releases/download/" + ENGINE_VERSION + "/"
ENGINE_FILES = {("win32", "x64"): "piper_windows_amd64.zip",
                ("darwin", "x64"): "piper_macos_x64.tar.gz",
                ("darwin", "arm64"): "piper_macos_aarch64.tar.gz",
                ("linux", "x64"): "piper_linux_x86_64.tar.gz",
                ("linux", "arm64"): "piper_linux_aarch64.tar.gz"}
VOICES_URL = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/"
NO_WINDOW = 0x08000000 if sys.platform == "win32" else 0

_lock = threading.Lock()


def data_folder():
    if sys.platform == "win32":
        base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        return os.path.join(base, "Audio", "offline")
    if sys.platform == "darwin":
        return os.path.expanduser("~/Library/Application Support/audio/offline")
    return os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"),
                        "audio", "offline")


def _engine_exe():
    return os.path.join(data_folder(), "piper", "piper.exe" if sys.platform == "win32" else "piper")


def _platform():
    import platform
    machine = platform.machine().lower()
    arch = "arm64" if machine in ("arm64", "aarch64") else "x64"
    return (sys.platform if sys.platform in ("win32", "darwin") else "linux", arch)


_table = None


def voice_table(resources):
    global _table
    if _table is None:
        try:
            with open(os.path.join(resources, "ui", "piper_voices.json"), encoding="utf-8") as f:
                _table = json.load(f)
        except Exception:
            _table = {}
    return _table


def voice_for(resources, edge_voice, gender):
    """'fr-BE-CharlineNeural' + 'female' -> the Piper voice entry, or None."""
    code = "-".join(edge_voice.split("-")[:-1])          # fr-BE, zh-CN-liaoning
    entry = voice_table(resources).get(code) or voice_table(resources).get("-".join(code.split("-")[:2]))
    return entry.get(gender) or entry.get("female") if entry else None


def _voice_path(v):
    return os.path.join(data_folder(), "voices", v["key"] + ".onnx")


def ready(resources, edge_voice, gender):
    v = voice_for(resources, edge_voice, gender)
    return bool(v) and os.path.exists(_engine_exe()) and os.path.exists(_voice_path(v)) \
        and os.path.exists(_voice_path(v) + ".json")


def _download(url, target, md5=None):
    tmp = target + ".part"
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with urllib.request.urlopen(url, timeout=30) as r, open(tmp, "wb") as f:
        shutil.copyfileobj(r, f, 1 << 20)
    if md5:
        h = hashlib.md5()
        with open(tmp, "rb") as f:
            for block in iter(lambda: f.read(1 << 20), b""):
                h.update(block)
        if h.hexdigest() != md5:
            os.remove(tmp)
            raise IOError("offline voice download corrupted")
    os.replace(tmp, target)


def _install_engine():
    if os.path.exists(_engine_exe()):
        return
    name = ENGINE_FILES.get(_platform())
    if not name:
        raise RuntimeError("no offline engine for this system")
    with urllib.request.urlopen(ENGINE_URL + name, timeout=30) as r:
        data = r.read()
    folder = data_folder()
    os.makedirs(folder, exist_ok=True)
    if name.endswith(".zip"):
        zipfile.ZipFile(io.BytesIO(data)).extractall(folder)
    else:
        with tarfile.open(fileobj=io.BytesIO(data)) as t:
            t.extractall(folder, filter="data") if hasattr(tarfile, "data_filter") else t.extractall(folder)
        os.chmod(_engine_exe(), 0o755)


def prepare(resources, edge_voice, gender):
    """Downloads the engine and the voice if they are missing (needs internet). True if ready."""
    v = voice_for(resources, edge_voice, gender)
    if not v:
        return False
    with _lock:
        _install_engine()
        base = VOICES_URL + urllib.parse.quote(v["path"])
        if not os.path.exists(_voice_path(v) + ".json"):
            _download(base + ".onnx.json", _voice_path(v) + ".json")
        if not os.path.exists(_voice_path(v)):
            _download(base + ".onnx", _voice_path(v), v.get("md5"))
    return True


def prepare_in_background(resources, edge_voice, gender):
    def work():
        try:
            prepare(resources, edge_voice, gender)
        except Exception:
            pass                                   # no internet now: we will try again next time
    if voice_for(resources, edge_voice, gender) and not ready(resources, edge_voice, gender):
        threading.Thread(target=work, daemon=True).start()


def _sentences(text):
    parts = re.findall(r"[^.!?。！？\n]+[.!?。！？]*[\"»”’)]*\s*|\n+", text)
    return [p.strip() for p in parts if p.strip()] or [text.strip()]


def _mp3(pcm, rate):
    import lameenc
    enc = lameenc.Encoder()
    enc.set_bit_rate(64)
    enc.set_in_sample_rate(rate)
    enc.set_channels(1)
    enc.set_quality(2)
    return bytes(enc.encode(pcm) + enc.flush())


def synthesize(resources, text, edge_voice, gender, speed=0, with_words=False):
    """Same result as moteur.generer: (mp3 bytes, [(start s, duration s, word)], duration s).
    Word timings are spread over each sentence in proportion to the word lengths."""
    v = voice_for(resources, edge_voice, gender)
    if not v or not ready(resources, edge_voice, gender):
        raise OfflineMissing("no offline voice for this language yet")
    sentences = _sentences(text)
    pause = 0.25
    with tempfile.TemporaryDirectory() as tmp:
        lines = [json.dumps({"text": s, "output_file": os.path.join(tmp, f"{i:04}.wav")}, ensure_ascii=False)
                 for i, s in enumerate(sentences)]
        r = subprocess.run([_engine_exe(), "--model", _voice_path(v), "--json-input", "--quiet",
                            "--length_scale", f"{1 / max(0.3, 1 + speed / 100):.3f}",
                            "--sentence_silence", "0"],
                           input=("\n".join(lines) + "\n").encode("utf-8"), capture_output=True,
                           cwd=os.path.dirname(_engine_exe()), creationflags=NO_WINDOW, timeout=600)
        pcm, words, start, rate = bytearray(), [], 0.0, 22050
        for i, s in enumerate(sentences):
            path = os.path.join(tmp, f"{i:04}.wav")
            if not os.path.exists(path):
                raise RuntimeError("offline voice failed: " + r.stderr.decode("utf-8", "replace")[-300:])
            with wave.open(path) as w:
                rate = w.getframerate()
                frames = w.readframes(w.getnframes())
            length = len(frames) / 2 / rate
            if with_words:
                tokens = s.split()
                total = sum(len(t) + 1 for t in tokens) or 1
                t0 = start
                for t in tokens:
                    d = length * (len(t) + 1) / total
                    if re.search(r"\w", t):            # a lone "!" or "—" is not a word
                        words.append((t0, d, re.sub(r"^\W+|\W+$", "", t)))
                    t0 += d
            pcm += frames + b"\0\0" * int(rate * pause)
            start += length + pause
    return _mp3(bytes(pcm), rate), words, start


class OfflineMissing(RuntimeError):
    """No internet and no offline voice downloaded for this language."""


def internet(timeout=2.5):
    """Quick check that the online voice service can be reached."""
    import socket
    try:
        socket.create_connection(("speech.platform.bing.com", 443), timeout=timeout).close()
        return True
    except OSError:
        return False

"""audio: pick a language, write a text, get an MP3 or an MP4 where the text follows the voice.

HTML interface (ui/index.html) in a desktop window (pywebview / WebView2 on Windows).
"""

import base64
import ctypes
import glob
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading

import webview

import video          # light; "moteur" (edge-tts, ~2 s to load) is loaded once the window is open
import offline        # Piper voices, used when there is no internet

# bundled files (ui/): next to the script, or inside the executable once built
RESOURCES = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
# application folder (next to the executable or the script)
APP = os.path.dirname(sys.executable if getattr(sys, "frozen", False) else os.path.abspath(__file__))
USER_FOLDER = os.path.join(os.path.expanduser("~"), "Music", "Audio")
SETTINGS = os.path.join(USER_FOLDER, "settings.json")
OLD_SETTINGS = os.path.join(USER_FOLDER, "reglages.json")     # before version 1.1, read once
DEFAULT_UI_LANGUAGE = "en"
# order of the interface languages in the switcher; any other file in ui/i18n comes after
UI_LANGUAGE_ORDER = ("en", "fr", "nl", "de", "es", "it", "pt", "pl", "uk", "nb")


def fonts_folder():
    return os.path.join(RESOURCES, "ui", "polices")


def file_name(text, extension):
    words = re.sub(r"[^\w\s-]", "", text, flags=re.UNICODE).split()[:6]
    return ("_".join(words) or "audio")[:60] + extension


# --- settings kept from one session to the next -------------------------------------------------
# ~/Music/Audio/settings.json, a JSON object shared with the installer (which writes "ui_language").
# Keys written by the app: ui_language, voice_language, voice_gender (female / male), speed.
# Any other key is kept as it is.

def _read_json(path):
    """The JSON object in `path` (UTF-8, BOM tolerated), {} if missing or not an object."""
    try:
        with open(path, encoding="utf-8-sig") as f:
            data = json.load(f)
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def _from_old_keys(data):
    """Keys of the old reglages.json (code / genre / vitesse) -> the new English keys."""
    new = {}
    if isinstance(data.get("code"), str):
        new["voice_language"] = data["code"]
    if data.get("genre") in ("femme", "homme"):
        new["voice_gender"] = "female" if data["genre"] == "femme" else "male"
    if isinstance(data.get("vitesse"), (int, float)):
        new["speed"] = data["vitesse"]
    return new


def _write_settings(data):
    os.makedirs(USER_FOLDER, exist_ok=True)
    if os.path.isfile(SETTINGS):
        try:
            with open(SETTINGS, encoding="utf-8-sig") as f:
                valid = isinstance(json.load(f), dict)
        except Exception:
            valid = False
        if not valid:                          # not a JSON object: keep a copy before replacing it
            shutil.copyfile(SETTINGS, SETTINGS + ".bak")
    temporary = SETTINGS + ".tmp"
    with open(temporary, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(temporary, SETTINGS)


def load_settings():
    """The settings, migrated from the old file names and keys if needed."""
    data = _read_json(SETTINGS)
    voice_keys = ("voice_language", "voice_gender", "speed")
    if not any(k in data for k in voice_keys):
        # the installer may have copied the old keys into settings.json, or only reglages.json exists
        old = _from_old_keys(data) or _from_old_keys(_read_json(OLD_SETTINGS))
        if old:
            for k in ("code", "genre", "vitesse"):
                data.pop(k, None)
            data.update(old)
            try:
                _write_settings(data)
            except Exception:
                pass
    return data


def ui_languages():
    """{code: translations} for every ui/i18n/<code>.json, in switcher order."""
    found = {}
    for path in glob.glob(os.path.join(RESOURCES, "ui", "i18n", "*.json")):
        code = os.path.splitext(os.path.basename(path))[0]
        strings = _read_json(path)
        if strings:
            found[code] = strings
    order = [c for c in UI_LANGUAGE_ORDER if c in found] + sorted(c for c in found if c not in UI_LANGUAGE_ORDER)
    return {c: found[c] for c in order}


def _script_json(value):
    """JSON that can sit inside a <script> element."""
    return json.dumps(value, ensure_ascii=False).replace("</", "<\\/")


def load_page():
    with open(os.path.join(RESOURCES, "ui", "index.html"), encoding="utf-8") as f:
        page = f.read()

    def font(name):
        with open(os.path.join(fonts_folder(), name), "rb") as f:
            return "data:font/woff2;base64," + base64.b64encode(f.read()).decode()

    with open(os.path.join(RESOURCES, "ui", "langues.json"), encoding="utf-8") as f:
        voices = f.read()
    i18n = ui_languages()
    settings = load_settings()
    if settings.get("ui_language") not in i18n:
        settings["ui_language"] = DEFAULT_UI_LANGUAGE
    values = {
        "__JACQUARD__": font("jacquard-24-latin-400-normal.woff2"),
        "__ARCHIVO_EXT__": font("archivo-latin-ext-wdth-normal.woff2"),
        "__ARCHIVO__": font("archivo-latin-wdth-normal.woff2"),
        "__LANGUES__": voices,
        "__I18N__": _script_json(i18n),
        "__SETTINGS__": _script_json(settings),
    }
    # one pass, so that a value never gets its own content replaced
    return re.sub("|".join(re.escape(k) for k in values), lambda m: values[m.group(0)], page)


# kept for the old name, used by earlier tests and scripts
charger_page = load_page


def ffmpeg_install_command():
    if sys.platform == "win32":
        return "winget install ffmpeg"
    if sys.platform == "darwin":
        return "brew install ffmpeg"
    return "sudo apt install ffmpeg"


class Api:
    """Every public attribute of this class is walked through and exposed to the page by pywebview:
    the window is stored as "_window" (with a leading _), otherwise pywebview digs through all of
    WinForms and the window freezes ("Not responding").

    User-visible text is never built here: errors are returned as codes that the page translates."""

    def __init__(self):
        self._window = None

    # --- settings ---
    def read_settings(self):
        return load_settings()

    def save_settings(self, changes):
        """Merges `changes` into settings.json; the other keys are kept."""
        try:
            data = load_settings()
            for k in ("code", "genre", "vitesse"):
                data.pop(k, None)
            if isinstance(changes, dict):
                data.update(changes)
            _write_settings(data)
            return True
        except Exception:
            return False

    def ffmpeg_available(self):
        return bool(video.trouver_ffmpeg(APP))

    # --- creation ---
    def _progress(self, step, part):
        try:
            self._window.evaluate_js(f"onProgress({json.dumps(step)}, {part:.3f})")
        except Exception:
            pass

    def create(self, text, voice, speed, format_, title, file_label=""):
        """`title`: language name shown in the video; `file_label`: file type in the save dialog."""
        mp4 = format_ == "mp4"
        ffmpeg = video.trouver_ffmpeg(APP) if mp4 else None
        if mp4 and not ffmpeg:
            return {"ok": False, "error": "ffmpeg_missing", "detail": ffmpeg_install_command()}
        extension = ".mp4" if mp4 else ".mp3"
        folder = os.path.join(USER_FOLDER, "MP4" if mp4 else "MP3")
        os.makedirs(folder, exist_ok=True)
        # pywebview only accepts letters, digits and spaces before "(*.ext)"
        label = re.sub(r"[^\w ]+", " ", str(file_label or "")).strip() or extension[1:].upper()
        choice = self._window.create_file_dialog(
            webview.FileDialog.SAVE, directory=folder,
            save_filename=file_name(text, extension),
            file_types=(f"{label} (*{extension})",))
        if not choice:
            return {"cancelled": True}
        path = choice if isinstance(choice, str) else choice[0]
        if not path.lower().endswith(extension):
            path += extension

        try:
            self._progress("voice", 0)
            sound, words, duration, engine = speak(text, voice, speed, mp4)
            if mp4:
                temporary = os.path.join(tempfile.gettempdir(), "audio_son.mp3")
                with open(temporary, "wb") as f:
                    f.write(sound)
                video.faire_mp4(ffmpeg, temporary, text, words, duration, title, path, fonts_folder(),
                                lambda p: self._progress("video", p))
                os.remove(temporary)
            else:
                with open(path, "wb") as f:
                    f.write(sound)
        except Exception as e:
            return {"ok": False, **error_code(e)}

        return {"ok": True, "path": path, "name": os.path.basename(path), "video": mp4, "engine": engine,
                "audio": base64.b64encode(sound).decode()}

    def open_file(self, path):
        if sys.platform == "win32":
            os.startfile(path)
        else:
            subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", path])

    def show_in_folder(self, path):
        if sys.platform == "win32":
            subprocess.Popen(["explorer", "/select,", os.path.normpath(path)])
        elif sys.platform == "darwin":
            subprocess.Popen(["open", "-R", path])
        else:
            subprocess.Popen(["xdg-open", os.path.dirname(path)])


def gender_of(voice):
    """'female' or 'male', from ui/langues.json (each language has one female and one male voice)."""
    try:
        with open(os.path.join(RESOURCES, "ui", "langues.json"), encoding="utf-8") as f:
            for entry in json.load(f):
                if entry.get("homme") == voice:
                    return "male"
    except Exception:
        pass
    return "female"


def speak(text, voice, speed, with_words):
    """Online voices first; without internet, the offline Piper voice of the language.
    -> (mp3 bytes, words, duration, "online" | "offline")"""
    gender = gender_of(voice)
    if offline.internet():
        try:
            import moteur
            sound, words, duration = moteur.generer(text, voice, speed, avec_mots=with_words)
            offline.prepare_in_background(RESOURCES, voice, gender)   # ready for next time offline
            return sound, words, duration, "online"
        except Exception as e:
            if error_code(e)["error"] != "voice_service" or not offline.ready(RESOURCES, voice, gender):
                raise
    sound, words, duration = offline.synthesize(RESOURCES, text, voice, gender, speed, with_words)
    return sound, words, duration, "offline"


def error_code(e):
    """An exception -> {"error": code, "detail": text}; the page turns the code into a sentence."""
    message = str(e) or type(e).__name__
    if isinstance(e, offline.OfflineMissing):
        return {"error": "offline_missing", "detail": ""}
    if type(e).__name__ == "NoAudioError":
        return {"error": "voice_empty", "detail": ""}
    if isinstance(e, video.FfmpegError):
        return {"error": "video_failed", "detail": message}
    if "connect" in message.lower() or "closed" in message.lower():
        return {"error": "voice_service", "detail": ""}
    return {"error": "generic", "detail": message}


def dark_title_bar(window):
    """Black title bar on Windows 11, like the rest of the application."""
    if sys.platform != "win32":
        return
    try:
        # The window is searched among the windows of THIS process: an "Audio" folder open in the
        # file explorer has the same title. (Do not touch window.native here: we are not on the
        # UI thread, and WinForms / WebView2 refuse it.)
        from ctypes import wintypes
        u32, found = ctypes.windll.user32, []

        @ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
        def each(hwnd, _):
            pid = wintypes.DWORD()
            u32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            if pid.value == os.getpid() and u32.IsWindowVisible(hwnd) and u32.GetWindowTextLengthW(hwnd):
                found.append(hwnd)
            return True

        u32.EnumWindows(each, 0)
        dwm = ctypes.windll.dwmapi
        for hwnd in found:
            for attribute, value in ((20, 1), (35, 0x00050505), (36, 0x00D3E0E8)):
                v = ctypes.c_int(value)
                dwm.DwmSetWindowAttribute(wintypes.HWND(hwnd), attribute, ctypes.byref(v), ctypes.sizeof(v))
    except Exception:
        pass


def main():
    api = Api()
    window = webview.create_window(
        "audio", html=load_page(), js_api=api,
        width=880, height=720, min_size=(360, 460), background_color="#050505")
    api._window = window
    window.events.shown += lambda: dark_title_bar(window)
    # the speech engine loads while the person is typing: the window opens faster
    window.events.shown += lambda: threading.Thread(target=lambda: __import__("moteur"), daemon=True).start()
    webview.start()


def prepare_offline_cli(args):
    """audio --prepare-offline <voice> [female|male]: downloads the offline voice, then exits."""
    voice = args[0] if args else "en-US-AvaNeural"
    gender = args[1] if len(args) > 1 else gender_of(voice)
    try:
        ok = offline.prepare(RESOURCES, voice, gender)
    except Exception:
        ok = False
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    if "--prepare-offline" in sys.argv:
        prepare_offline_cli(sys.argv[sys.argv.index("--prepare-offline") + 1:])
    main()

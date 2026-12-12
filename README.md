# audio

**Type some text, pick a language: audio turns it into an MP3, or into an MP4 video where each word lights up as it is spoken.**

A desktop app for Windows (and macOS / Linux from source). 142 languages and variants, female or male voice, and a spectrum that shows the sound. The interface itself is available in 10 languages.

> **An educational project.** audio was made for learning purposes: to practise a language by hearing how a text is pronounced and following it word by word.

![The audio app](docs/screenshot-main.png)

## What it does

- **Text → MP3** in 142 languages and variants: English, French, Dutch, Norwegian, Arabic, Chinese, Ukrainian, and many more.
- **Text → MP4 "follow the text"**: the text is shown on screen, the spoken word lights up and a spectrum moves with the voice. Handy for following along, learning a language or posting a video.
- **Type to find a language**: type "nor", "belg" or "nb" and the list filters itself. Language names work in any language, and accents and capitals are ignored.
- **Female / male voice** and **speed** from −50 % to +50 % (double-click to reset).
- **Built-in player** with a spectrum: listen to the result without leaving the app.
- **Works offline too**: without internet, the app switches on its own to offline voices (Piper) for 95 of the 142 voice languages. See [Offline voices](#offline-voices).
- **Fast**: long texts are split into chunks generated in parallel, about 4 to 5 times faster than in one go.
- **Interface in 10 languages**: English (default), Français, Nederlands, Deutsch, Español, Italiano, Português, Polski, Українська, Norsk. Switch at any time from the header.
- Your last settings (language, voice, speed, interface language) are remembered for next time.

![A frame from the MP4 video](docs/screenshot-video.png)

## Install

### One click (Windows, macOS, Linux)

1. Download the project: green **Code → Download ZIP** button, then unzip it.
2. Run the installer:
   - **Windows**: double-click **`installer.cmd`**;
   - **macOS / Linux**: open a terminal in the folder and type `sh installer.cmd`.
3. Answer the questions (Enter = default):
   - **`Language of the app? [en]`**: the interface language. Type one of the codes below (or the language's name), or press Enter for the default: English, or the language already chosen if you run the installer again.
   - **`Install everything (recommended)?`**: installs ffmpeg (for MP4 videos), the offline voices for the interface language and a Desktop shortcut in one go. Answer no to choose each one separately.

| Code | Language |
| --- | --- |
| `en` | English (default) |
| `fr` | Français |
| `nl` | Nederlands |
| `de` | Deutsch |
| `es` | Español |
| `it` | Italiano |
| `pt` | Português |
| `pl` | Polski |
| `uk` | Українська |
| `nb` | Norsk |

The installer checks every tool, **installs only what is missing** and leaves everything else alone. It is safe to run again, for example to update.

| It checks | What for | If missing |
| --- | --- | --- |
| Microsoft Edge WebView2 (Windows) | the app window | installed automatically |
| Python 3.10+ (macOS, Linux; Windows when no prebuilt app is available) | running or building the app | installed automatically |
| GTK + WebKit (Linux) | the app window | installed automatically |
| ffmpeg | MP4 video only | **offered**: your choice |
| Offline voices (Piper engine + the voice of the interface language, ~85 MB) | creating without internet | **offered**: your choice. Otherwise the app downloads them on its own, see [Offline voices](#offline-voices) |
| Homebrew (macOS) | installing the tools above | installed automatically if a tool is missing |

Where the app goes:

| System | App | Shortcuts |
| --- | --- | --- |
| Windows | `%LOCALAPPDATA%\Programs\Audio` | Start menu + Desktop (optional) |
| macOS | `~/Applications/audio.app` | Launchpad + Desktop (optional) |
| Linux | `~/.local/share/audio` | applications menu + Desktop (optional) |

The chosen interface language is saved in `~/Music/Audio/settings.json` (`%USERPROFILE%\Music\Audio\settings.json` on Windows), under the key `ui_language`. You can change it later from the app header.

No administrator rights are needed on Windows, unless a missing tool asks for them. On Linux, installing system packages asks for your password (`sudo`).

Installer options:

| Windows | macOS / Linux | Effect |
| --- | --- | --- |
| `installer.cmd -All` | `sh installer.cmd --all` | install every optional component without asking (the language is still asked, unless given with `-Language` / `--language`) |
| `installer.cmd -Yes` | `sh installer.cmd --yes` | no questions at all: take every default answer |
| `installer.cmd -Language fr` | `sh installer.cmd --language fr` | set the interface language |
| `installer.cmd -Folder <path>` | `AUDIO_FOLDER=<path> sh installer.cmd` | install somewhere else |
| `installer.cmd -Desktop <path>` | `AUDIO_DESKTOP=<path> sh installer.cmd` | put the Desktop shortcut somewhere else |
| `installer.cmd -Menu <path>` | | put the Start menu shortcut somewhere else |
| `installer.cmd -Uninstall` | `sh installer.cmd --uninstall` | uninstall |

**Uninstall** removes the app and its shortcuts, and asks whether to remove the [offline voices](#offline-voices) too (default: yes). The files you created and your settings are kept.

### Just the app (Windows)

Download **`Audio-windows.zip`** from the [Releases](../../releases) page, unzip it and run `Audio\Audio.exe`. No installation needed. For MP4 videos, install ffmpeg once: `winget install ffmpeg`.

> Windows may show "Windows protected your PC" because the app is not signed: click **More info → Run anyway**.

### Requirements, if you prefer to install everything yourself

- **Internet**: the voices come from an online service. Without internet, only the [offline voices](#offline-voices) already downloaded can be used.
- **Windows 10 or 11** with WebView2 (already there on Windows 11), or **macOS 11+**, or **Linux** with GTK 3 and WebKit2GTK (`python3-gi`, `gir1.2-webkit2-4.1` on Debian/Ubuntu).
- **Python 3.10 or later** to run from source (see below).
- **ffmpeg**, only for MP4 video.

## Usage

1. Pick the **language**: type a few letters, then press **Enter**.
2. Pick the **voice** and the **speed**.
3. Type or paste your **text**.
4. Click **create mp3** or **mp4 · follow the text**, then choose where to save.

| Shortcut | Action |
| --- | --- |
| `Ctrl + Enter` | create the MP3 |
| `Ctrl + Shift + Enter` | create the MP4 |
| `↑` `↓` then `Enter` | pick a language from the list |
| `Esc` | close the language list |

To change the **interface language**, use the language switcher in the header. The change applies right away and is remembered.

By default, files go to `Music/Audio/MP3` and `Music/Audio/MP4` in your home folder.

## Offline voices

Without internet, audio switches on its own to **offline voices** made with [Piper](https://github.com/rhasspy/piper). Nothing to choose: when the internet is back, the online voices are used again.

- **Languages**: 95 of the 142 voice languages and variants, among them English, French, Dutch, German, Spanish, Italian, Portuguese, Polish, Ukrainian, Norwegian, Swedish, Danish, Finnish, Czech, Russian, Greek, Turkish, Arabic, Persian, Hindi, Chinese (Mandarin), Vietnamese and Swahili. A variant without a voice of its own uses the main one of its language (Belgian French uses the French voice, for example). Not available offline: Japanese, Korean, Thai, Hebrew, Indonesian and some others.
- **Female / male**: when a language has only one offline voice, it is used for both.
- **Size**: the Piper engine (~20 MB) is downloaded once, then one file per voice, usually about 60 MB (20 to 115 MB). Only the voices you use are downloaded.
- **Download**: after each creation **with** internet, the app downloads the offline voice of that language in the background, so it is ready next time. The installer can also prepare the voice of the interface language (component "Offline voices"). From a terminal: `Audio.exe --prepare-offline <voice> <female|male>` (or `python audio.py --prepare-offline en-US-AvaNeural female` from source); the exit code is 0 when the voice is ready, 1 when it failed.
- **Without internet and without a downloaded voice** for the chosen language, the app says so: create something with internet once, or prepare the voice in advance.

Where they are kept (app data, not your files):

| System | Folder |
| --- | --- |
| Windows | `%LOCALAPPDATA%\Audio\offline` |
| macOS | `~/Library/Application Support/audio/offline` |
| Linux | `~/.local/share/audio/offline` (`$XDG_DATA_HOME/audio/offline` when set) |

To remove them, delete that folder (the app downloads a voice again the next time it is needed online), or uninstall: the installer asks whether to remove them.

## Run from source

With Python 3.10 or later (3.12 recommended):

```bash
pip install -r requirements.txt
python audio.py
```

### Rebuild the app

```bat
pip install pyinstaller
tools\build.cmd
```

The app is built in `dist\Audio\` (with `Audio.exe`), and `dist\Audio-windows.zip` is ready to upload to a Release. A folder rather than a single exe: the app starts in about 5 s instead of 10 to 18 s.

### Update the voice-language list

```bash
python tools/make_languages.py
```

The script asks the service for its list of voices and rewrites `ui/langues.json`.

### Update the offline voice list

```bash
python tools/make_offline_voices.py
```

The script reads the Piper voice catalog (`rhasspy/piper-voices` v1.0.0 on Hugging Face) and `ui/langues.json`, picks a female and a male voice for each voice language when they exist, and rewrites `ui/piper_voices.json`. Run it again after updating the voice-language list.

### Add an interface translation

1. Copy `ui/i18n/en.json` to `ui/i18n/<code>.json` (for example `ui/i18n/sv.json`).
2. Translate the values and keep the keys as they are. `en.json` is the reference.
3. The app picks up the new file on its own. To show the language's own name and put it in the right place in the switcher, add it to `UI_NAMES` (and `DEFAULT_VOICE`) in `ui/index.html` and to `UI_LANGUAGE_ORDER` in `audio.py`.
4. So that the installer can offer it, add it to `$LANGUAGES` in `tools/installer.ps1` and to `LANG_CODES` / `LANG_NAMES` in `tools/install.sh`.

## How it works

| File | Role |
| --- | --- |
| `audio.py` | the window (pywebview) and the bridge between the interface and the engines |
| `ui/index.html` | the whole interface: language search, player, spectrum, animated wave, interface-language switcher |
| `ui/i18n/` | interface translations, one JSON file per language (`en.json` is the reference) |
| `moteur.py` | the voice: splits the text at sentence ends, generates chunks in parallel, joins them back |
| `video.py` | the video: text and spectrum drawn as ASS subtitles, assembled by ffmpeg |
| `offline.py` | the offline voices: downloads Piper and the voices, reads the text sentence by sentence, encodes the MP3 (lameenc) |
| `ui/langues.json` | the 142 voice languages and their voices |
| `ui/piper_voices.json` | the offline (Piper) voice of each voice language |
| `installer.cmd` | the installer, the same file for Windows, macOS and Linux |
| `tools/` | installers (`installer.ps1`, `install.sh`), building the exe (`build.cmd`), regenerating the language list (`make_languages.py`) and the offline voice list (`make_offline_voices.py`) |

A few details:

- The service returns a constant-bitrate MP3 (48 kbit/s). Chunks can therefore be joined end to end, and the length of each one follows from its size: this is how word timings are realigned in the video.
- The video spectrum is computed in Python (numpy) frame by frame, with the same look as in the app: bars from bass to treble, glowing bar tops.
- Right-to-left scripts (Arabic, Hebrew, Persian, Urdu) and scripts without spaces (Chinese, Japanese, Thai) are handled in the video.
- Offline, Piper reads the text sentence by sentence; the sound is encoded to MP3 with lameenc. Piper gives no word timings, so the video spreads each sentence's duration over its words in proportion to their length.

## Limits

- The voices come from the Microsoft Edge online text-to-speech service, through the [edge-tts](https://github.com/rany2/edge-tts) library. It is **not an official API**: Microsoft can change it or shut it down at any time.
- After many requests in a short time, the service may slow down for a while. The app retries on its own.
- Internet is still needed for the online voices and to download an offline voice the first time. After that, the languages whose offline voice is downloaded work without internet.
- Offline voices sound less natural than the online ones, and some languages have none (see [Offline voices](#offline-voices)).
- Offline, the word timing in the MP4 video is approximate: words light up close to, not exactly when, they are spoken.

## Credits

- [edge-tts](https://github.com/rany2/edge-tts): text-to-speech (LGPL-3.0)
- [pywebview](https://github.com/r0x0r/pywebview): the desktop window (BSD-3-Clause)
- [numpy](https://numpy.org): spectrum computation (BSD-3-Clause)
- [FFmpeg](https://ffmpeg.org): video assembly (installed separately, not bundled)
- [Piper](https://github.com/rhasspy/piper): offline voices engine (MIT), a separate program downloaded by the app, not bundled. It contains [espeak-ng](https://github.com/espeak-ng/espeak-ng) (GPL-3.0)
- [Piper voices](https://huggingface.co/rhasspy/piper-voices): downloaded by the app, each voice under its own license (see the model card, `MODEL_CARD`, next to each voice)
- [lameenc](https://github.com/chrisstaite/lameenc): MP3 encoding of the offline voices (LGPL-3.0)
- Fonts **Jacquard 24** (The Soft Type Project) and **Archivo** (Omnibus-Type), under the SIL Open Font License 1.1: licenses in [`ui/polices/`](ui/polices/)

## License

The **audio** code is licensed under **[Creative Commons BY-ND 4.0](https://creativecommons.org/licenses/by-nd/4.0/)** by CapoDev96:

- ✅ you may download, use and share the tool **as is**, even commercially, as long as you credit the author;
- ❌ you may not distribute a **modified version**.

The libraries, programs, voices and fonts above keep their own licenses. See [LICENSE](LICENSE).

## Feedback

This repository does not accept code contributions. To report a problem or suggest an idea, open an [issue](../../issues/new/choose). Security problems: see [SECURITY.md](SECURITY.md). Version history: [CHANGELOG.md](CHANGELOG.md).

# Changelog

All notable changes to this project are documented here.
Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versioning follows [SemVer](https://semver.org/).

## [Unreleased]

### Added
- Offline voices with Piper: without internet, the app switches on its own to offline voices for 95 of the 142 voice languages. The Piper engine and the voices are downloaded into the user's data folder (not bundled); after each creation with internet, the voice of that language is downloaded in the background so it is ready next time.
- `--prepare-offline <voice> <female|male>` command-line option to download an offline voice in advance (exit code 0 = ready, 1 = failed).
- Installer: optional "Offline voices (Piper)" component (~85 MB) for the interface language; uninstall asks whether to remove the offline voices too.
- `tools/make_offline_voices.py` builds `ui/piper_voices.json` from the Piper voice catalog.

### Changed
- New dependency: lameenc (MP3 encoding of the offline voices).

## [1.0.0] - 2026-12-12

### Added
- Text to MP3 in 142 voice languages and variants, female or male voice, adjustable speed.
- MP4 "follow the text" video: each spoken word lights up, with a sound spectrum.
- Find a voice language by typing its name in any language (e.g. "norsk", "norwegian").
- Interface in 10 languages (English by default) with a switcher in the header.
- Built-in player with a live spectrum.
- One-click installer for Windows, macOS and Linux: app language, "install everything" option, desktop shortcut, uninstall.

[Unreleased]: https://github.com/CapoDev96/Audio/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/CapoDev96/Audio/releases/tag/v1.0.0

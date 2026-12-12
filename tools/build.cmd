@echo off
rem Builds audio into dist\Audio\ (Audio.exe + _internal\) and dist\Audio-windows.zip
rem Folder format (--onedir): starts in ~5 s, against 10 to 18 s for a single file
rem (a --onefile exe unpacks itself at every launch). Requires: pip install pyinstaller
setlocal
set ROOT=%~dp0..
for %%I in ("%ROOT%") do set ROOT=%%~fI
python -m PyInstaller --noconfirm --onedir --windowed --name Audio --log-level WARN ^
  --icon "%ROOT%\ui\icone.ico" --add-data "%ROOT%\ui;ui" ^
  --distpath "%ROOT%\dist" --workpath "%TEMP%\audio_build" --specpath "%TEMP%\audio_build" ^
  "%ROOT%\audio.py"
if errorlevel 1 (echo. & echo The build failed. & exit /b 1)
if exist "%ROOT%\dist\Audio-windows.zip" del "%ROOT%\dist\Audio-windows.zip"
rem Windows' own tar (the one from Git cannot make zip files)
"%SystemRoot%\System32\tar.exe" -a -cf "%ROOT%\dist\Audio-windows.zip" -C "%ROOT%\dist" Audio
if errorlevel 1 (echo. & echo The zip could not be created. & exit /b 1)
echo. & echo Ready: %ROOT%\dist\Audio\Audio.exe  (and dist\Audio-windows.zip for the Releases)

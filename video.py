"""Karaoke MP4: the text on screen, the spoken word lights up.

The text is drawn by ffmpeg's ASS subtitles (libass): every script is handled
(Arabic, Chinese, Cyrillic...), falling back on the system fonts.
"""

import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile

LARGEUR, HAUTEUR, IPS = 1280, 720, 24
PAGE_CARACTERES = 190        # text visible at once (about 5 lines)
LIGNE_SANS_ESPACES = 22      # Chinese, Japanese, Thai...: forced line break

# spectrum at the bottom of the picture: bars from low (left) to high (right) frequencies
BARRES, SPECTRE_X0, SPECTRE_X1 = 64, 64, LARGEUR - 64
SPECTRE_BAS, SPECTRE_HAUT = HAUTEUR - 34, 118      # baseline and maximum height (px)
FREQ_BASSE, FREQ_HAUTE = 110, 7500                  # where the voice lives

# ASS colours: &HBBGGRR
ECRU, LU, A_VENIR, BRAISE = "&HD3E0E8&", "&HA3AEB5&", "&H5E625F&", "&H1C16C4&"

PAS_DE_FENETRE = 0x08000000 if sys.platform == "win32" else 0


class FfmpegError(RuntimeError):
    """ffmpeg stopped with an error while making the video."""


def trouver_ffmpeg(dossier_app):
    candidats = [os.path.join(dossier_app, "ffmpeg.exe"), shutil.which("ffmpeg"),
                 os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\WinGet\Links\ffmpeg.exe")]
    candidats += glob.glob(os.path.expandvars(
        r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\*FFmpeg*\**\bin\ffmpeg.exe"), recursive=True)
    candidats += [r"C:\ffmpeg\bin\ffmpeg.exe", r"C:\Program Files\ffmpeg\bin\ffmpeg.exe"]
    for c in candidats:
        if c and os.path.isfile(c):
            return c
    return None


def _temps(s):
    s = max(0.0, s)
    h, s = divmod(s, 3600)
    m, s = divmod(s, 60)
    return f"{int(h)}:{int(m):02d}:{s:05.2f}"


def _propre(t):
    return t.replace("\\", "/").replace("{", "(").replace("}", ")")


def _placer_mots(texte, mots):
    """Finds each spoken word in the original text: (start s, i, j)."""
    places, curseur, bas = [], 0, texte.lower()
    for debut, _duree, mot in mots:
        i = bas.find(mot.lower(), curseur)
        if i < 0 or i - curseur > 80:          # word not found (a number read out in words...)
            continue
        places.append((debut, i, i + len(mot)))
        curseur = i + len(mot)
    return places


def _pages(texte, places):
    pages, page = [], []
    for p in places:
        if page:
            debut_page = page[0][1]
            trop_long = p[2] - debut_page > PAGE_CARACTERES
            paragraphe = "\n" in texte[page[-1][2]:p[1]] and p[1] - debut_page > PAGE_CARACTERES * .55
            if trop_long or paragraphe:
                pages.append(page)
                page = []
        page.append(p)
    if page:
        pages.append(page)
    return pages


def _segment(t, sans_espaces, compteur):
    """Text between two tags: ASS line breaks, and a forced break if the script has no spaces."""
    sortie = []
    for c in _propre(t):
        if c == "\n":
            if compteur[0]:
                sortie.append(r"\N")
            compteur[0] = 0
            continue
        sortie.append(c)
        compteur[0] += 1
        if sans_espaces and compteur[0] >= LIGNE_SANS_ESPACES:
            sortie.append(r"\N")
            compteur[0] = 0
    return "".join(sortie)


def calculer_spectre(ffmpeg, mp3, duree):
    """Height (0 to 1) of each bar, frame by frame, like the spectrum of the application."""
    import numpy as np

    taux = 16000
    brut = subprocess.run([ffmpeg, "-v", "error", "-i", mp3, "-f", "s16le", "-ac", "1", "-ar", str(taux), "-"],
                          capture_output=True, creationflags=PAS_DE_FENETRE).stdout
    son = np.frombuffer(brut, dtype=np.int16).astype(np.float32) / 32768
    n_images = int(duree * IPS) + 1
    fenetre = 2048                                   # fine enough to separate the low frequencies
    son = np.pad(son, (fenetre, fenetre))
    centres = (np.arange(n_images) / IPS * taux).astype(int) + fenetre
    tranches = np.stack([son[c - fenetre // 2:c + fenetre // 2] for c in centres]) * np.hanning(fenetre)
    spectre = np.abs(np.fft.rfft(tranches, axis=1))
    freqs = np.fft.rfftfreq(fenetre, 1 / taux)

    bornes = FREQ_BASSE * (FREQ_HAUTE / FREQ_BASSE) ** (np.arange(BARRES + 1) / BARRES)
    bandes = np.zeros((n_images, BARRES), dtype=np.float32)
    for b in range(BARRES):
        dedans = (freqs >= bornes[b]) & (freqs < max(bornes[b + 1], bornes[b] + taux / fenetre))
        if not dedans.any():
            dedans = np.argmin(np.abs(freqs - bornes[b])) == np.arange(len(freqs))
        bandes[:, b] = spectre[:, dedans].max(axis=1)

    db = 20 * np.log10(bandes + 1e-7) + np.linspace(0, 9, BARRES)   # lift the high frequencies a little
    reference = np.percentile(db, 99.5)
    v = np.clip((db - (reference - 46)) / 46, 0, 1) ** 1.5
    for i in range(1, n_images):                    # rises fast, falls slowly
        v[i] = np.maximum(v[i], v[i - 1] * 0.8)
    return v


def _evenements_spectre(hauteurs):
    """Two layers per frame: the ecru bars and their ember tops, as ASS drawings."""
    pas = (SPECTRE_X1 - SPECTRE_X0) / BARRES
    largeur = pas * 0.62
    lignes, precedent, debut = [], None, 0
    images = [tuple(int(round(h * SPECTRE_HAUT)) for h in rangee) for rangee in hauteurs]
    images.append(None)
    for i, img in enumerate(images):
        if img == precedent:
            continue
        if precedent is not None:                   # identical frames are merged
            t0, t1 = _temps(debut / IPS), _temps(i / IPS)
            barres, tetes = [], []
            for b, h in enumerate(precedent):
                x0 = SPECTRE_X0 + b * pas
                x1 = x0 + largeur
                y0 = SPECTRE_BAS - max(h, 1)
                barres.append(f"m {x0:.0f} {SPECTRE_BAS} l {x1:.0f} {SPECTRE_BAS} {x1:.0f} {y0} {x0:.0f} {y0}")
                if h > 4:
                    tetes.append(f"m {x0:.0f} {y0} l {x1:.0f} {y0} {x1:.0f} {y0 - 3} {x0:.0f} {y0 - 3}")
            lignes.append(f"Dialogue: 0,{t0},{t1},Dessin,,0,0,0,,{{\\an7\\pos(0,0)\\c{ECRU}\\alpha&H70&\\p1}}" + " ".join(barres))
            if tetes:
                lignes.append(f"Dialogue: 0,{t0},{t1},Dessin,,0,0,0,,{{\\an7\\pos(0,0)\\c{BRAISE}\\3c{BRAISE}\\bord1\\blur4\\p1}}" + " ".join(tetes))
        precedent, debut = img, i
    return lignes


def ecrire_ass(chemin, texte, mots, duree, titre, spectre=None):
    places = _placer_mots(texte, mots)
    espaces = texte.count(" ") / max(len(texte), 1)
    sans_espaces = espaces < 0.04 and len(texte) > LIGNE_SANS_ESPACES
    lettres = [c for c in texte if c.isalpha()]
    droite_a_gauche = sum(1 for c in lettres if "\u0590" <= c <= "\u08ff" or "\ufb1d" <= c <= "\ufeff") > len(lettres) / 2
    latin = sum(1 for c in lettres if c < "\u0250") > len(lettres) * .8
    # right-to-left script: right aligned, direction taken from the text (encoding -1)
    alignement, encodage = (6, -1) if droite_a_gauche else (4, 1)
    espacement = 0.5 if latin else 0   # letter spacing breaks joined letters (Arabic, Indic...)

    lignes = [
        "[Script Info]", "ScriptType: v4.00+", f"PlayResX: {LARGEUR}", f"PlayResY: {HAUTEUR}",
        "WrapStyle: 0", "ScaledBorderAndShadow: yes", "",
        "[V4+ Styles]",
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, "
        "Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, "
        "Shadow, Alignment, MarginL, MarginR, MarginV, Encoding",
        "Style: Texte,Archivo SemiBold,46,&H00D3E0E8,&H00D3E0E8,&H001C16C4,&H00000000,"
        f"0,0,0,0,100,100,{espacement},0,1,0,0,{alignement},120,120,0,{encodage}",
        "Style: Logo,Jacquard 24,78,&H00D3E0E8,&H00D3E0E8,&H001C16C4,&H00000000,"
        "0,0,0,0,100,100,0,0,1,0,0,7,64,64,40,1",
        "Style: Info,Archivo SemiBold,19,&H007B848A,&H007B848A,&H00000000,&H00000000,"
        "0,0,0,0,100,100,3,0,1,0,0,9,64,64,52,1",
        "Style: Dessin,Arial,20,&H00D3E0E8,&H00D3E0E8,&H001C16C4,&H00000000,"
        "0,0,0,0,100,100,0,0,1,0,0,7,0,0,0,1",
        "", "[Events]",
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text",
        f"Dialogue: 0,{_temps(0)},{_temps(duree)},Logo,,0,0,0,,{{\\3c{BRAISE}\\bord0\\blur0}}audio",
        f"Dialogue: 0,{_temps(0)},{_temps(duree)},Info,,0,0,0,,{_propre(titre.lower())}",
    ]

    if not places:  # no word found: the text stays on screen as it is
        lignes.append(f"Dialogue: 1,{_temps(0)},{_temps(duree)},Texte,,0,0,0,,"
                      f"{_segment(texte[:PAGE_CARACTERES * 2].strip(), sans_espaces, [0])}")
    pages = _pages(texte, places)
    for n, page in enumerate(pages):
        debut_page, fin_page = page[0][1], page[-1][2]
        # keep the punctuation that follows the last word
        suite = pages[n + 1][0][1] if n + 1 < len(pages) else len(texte)
        queue = re.match(r"[^\w\n]*", texte[fin_page:suite]).group(0).rstrip()
        for k, (t0, i, j) in enumerate(page):
            debut = 0.0 if (n == 0 and k == 0) else t0
            if k + 1 < len(page):
                fin = page[k + 1][0]
            elif n + 1 < len(pages):
                fin = pages[n + 1][0][0]
            else:
                fin = duree
            compteur = [0]
            morceaux = [f"{{\\c{LU}}}", _segment(texte[debut_page:i].lstrip(), sans_espaces, compteur),
                        f"{{\\c{ECRU}\\3c{BRAISE}\\bord1.6\\blur9}}",
                        _segment(texte[i:j], sans_espaces, compteur),
                        f"{{\\bord0\\blur0\\c{A_VENIR}}}",
                        _segment(texte[j:fin_page] + queue, sans_espaces, compteur)]
            lignes.append(f"Dialogue: 1,{_temps(debut)},{_temps(fin)},Texte,,0,0,0,,{''.join(morceaux)}")

    if spectre is not None:
        lignes += _evenements_spectre(spectre)

    with open(chemin, "w", encoding="utf-8-sig") as f:
        f.write("\n".join(lignes) + "\n")


def faire_mp4(ffmpeg, mp3, texte, mots, duree, titre, sortie, polices, progression=None):
    dossier = tempfile.mkdtemp(prefix="audio_mp4_")
    try:
        os.makedirs(os.path.join(dossier, "polices"))
        for nom in ("Archivo.ttf", "Jacquard24.ttf"):
            shutil.copy(os.path.join(polices, nom), os.path.join(dossier, "polices", nom))
        shutil.copy(mp3, os.path.join(dossier, "son.mp3"))
        try:
            spectre = calculer_spectre(ffmpeg, os.path.join(dossier, "son.mp3"), duree)
        except Exception:
            spectre = None                       # the video is still made, without a spectrum
        ecrire_ass(os.path.join(dossier, "texte.ass"), texte, mots, duree, titre, spectre)

        # the background (vignette + grain) is computed on 6 frames only, then looped: twice as fast
        filtre = (
            f"color=c=0x050505:s={LARGEUR}x{HAUTEUR}:r={IPS}:d=0.25,vignette=angle=PI/4.5,"
            f"noise=alls=7:allf=t+u,loop=loop=-1:size=6,trim=duration={duree + 0.3:.3f}[fond];"
            f"[fond][0]overlay=x='-W+W*t/{duree:.3f}':y=H-3[a];"
            "[a]ass=texte.ass:fontsdir=polices,format=yuv420p[v]"
        )
        cmd = [ffmpeg, "-hide_banner", "-loglevel", "error", "-y",
               "-f", "lavfi", "-i", f"color=c=0xC4161C:s={LARGEUR}x3:r={IPS}",
               "-i", "son.mp3",
               "-filter_complex", filtre, "-map", "[v]", "-map", "1:a",
               "-c:v", "libx264", "-preset", "veryfast", "-crf", "24",
               "-c:a", "aac", "-b:a", "128k", "-shortest", "-t", f"{duree + 0.1:.3f}", "-movflags", "+faststart",
               "-progress", "pipe:1", "-nostats", "video.mp4"]
        proc = subprocess.Popen(cmd, cwd=dossier, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                text=True, encoding="utf-8", errors="replace",
                                creationflags=PAS_DE_FENETRE)
        for ligne in proc.stdout:
            if ligne.startswith("out_time_us=") and progression and duree:
                try:
                    progression(min(1.0, int(ligne.split("=")[1]) / 1e6 / duree))
                except ValueError:
                    pass
        erreur = proc.stderr.read()
        if proc.wait() != 0:
            raise FfmpegError(erreur.strip()[-400:] or f"exit code {proc.returncode}")
        shutil.move(os.path.join(dossier, "video.mp4"), sortie)
    finally:
        shutil.rmtree(dossier, ignore_errors=True)

"""Fast speech synthesis: the text is split into chunks that are generated at the same time.

The service returns a constant bit rate MP3 (48 kbit/s, 24 kHz mono): the chunks can be
joined end to end, and the duration of a chunk follows from its size.
"""

import asyncio
import re

import edge_tts

BYTES_PER_SECOND = 48000 / 8          # 48 kbit/s
CHUNK_SIZE = 450                       # characters; smaller = more parallelism
AT_THE_SAME_TIME = 6


class NoAudioError(RuntimeError):
    """The voice service answered without any sound."""


def decouper(texte, taille=CHUNK_SIZE):
    """Splits at sentence (or line) ends, without going over `taille` characters if possible."""
    phrases = re.findall(r"[^.!?。！？\n]+[.!?。！？]*[\"»”’)]*\s*|\n+", texte)
    morceaux, courant = [], ""
    for p in phrases:
        if len(courant) + len(p) > taille and courant.strip():
            morceaux.append(courant)
            courant = ""
        # a huge sentence is split at spaces
        while len(p) > taille * 2:
            coupe = p.rfind(" ", 0, taille * 2)
            coupe = coupe if coupe > 0 else taille * 2
            morceaux.append(p[:coupe])
            p = p[coupe:]
        courant += p
    if courant.strip():
        morceaux.append(courant)
    return [m for m in morceaux if m.strip()] or [texte]


async def _morceau(texte, voix, vitesse, avec_mots, verrou, essais=4):
    """One chunk; the service sometimes refuses a request for a moment: try again."""
    for n in range(essais):
        try:
            return await _morceau_une_fois(texte, voix, vitesse, avec_mots, verrou)
        except Exception:
            if n == essais - 1:
                raise
            await asyncio.sleep(1.2 * (n + 1))


async def _morceau_une_fois(texte, voix, vitesse, avec_mots, verrou):
    async with verrou:
        com = edge_tts.Communicate(texte, voix, rate=vitesse,
                                   boundary="WordBoundary" if avec_mots else "SentenceBoundary",
                                   connect_timeout=8, receive_timeout=25, max_retries=0)
        audio, mots = bytearray(), []
        async for bout in com.stream():
            if bout["type"] == "audio":
                audio += bout["data"]
            elif bout["type"] == "WordBoundary":
                mots.append((bout["offset"] / 1e7, bout["duration"] / 1e7, bout["text"]))
        if not audio:
            raise NoAudioError("the voice service returned no sound")
        return bytes(audio), mots


async def _generer(texte, voix, vitesse, avec_mots):
    verrou = asyncio.Semaphore(AT_THE_SAME_TIME)
    resultats = await asyncio.gather(*[
        _morceau(m, voix, vitesse, avec_mots, verrou) for m in decouper(texte)])
    audio, mots, debut = bytearray(), [], 0.0
    for son, ses_mots in resultats:
        mots += [(debut + o, d, t) for o, d, t in ses_mots]
        audio += son
        debut += len(son) / BYTES_PER_SECOND
    return bytes(audio), mots, debut


def generer(texte, voix, vitesse=0, avec_mots=False):
    """Returns (mp3 bytes, [(start s, duration s, word)], total duration s)."""
    return asyncio.run(_generer(texte, voix, f"{int(vitesse):+d}%", avec_mots))

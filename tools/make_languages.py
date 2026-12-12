"""Builds ui/langues.json: every language of the voice service, named in French.

Run it again only to refresh the list: python tools/make_languages.py
"""

import asyncio
import json
import os
import unicodedata

import edge_tts

LANGUAGES = {
    "af": "afrikaans", "am": "amharique", "ar": "arabe", "az": "azerbaïdjanais",
    "bg": "bulgare", "bn": "bengali", "bs": "bosnien", "ca": "catalan", "cs": "tchèque",
    "cy": "gallois", "da": "danois", "de": "allemand", "el": "grec", "en": "anglais",
    "es": "espagnol", "et": "estonien", "fa": "persan", "fi": "finnois", "fil": "filipino",
    "fr": "français", "ga": "irlandais", "gl": "galicien", "gu": "gujarati", "he": "hébreu",
    "hi": "hindi", "hr": "croate", "hu": "hongrois", "id": "indonésien", "is": "islandais",
    "it": "italien", "iu": "inuktitut", "ja": "japonais", "jv": "javanais", "ka": "géorgien",
    "kk": "kazakh", "km": "khmer", "kn": "kannada", "ko": "coréen", "lo": "lao",
    "lt": "lituanien", "lv": "letton", "mk": "macédonien", "ml": "malayalam", "mn": "mongol",
    "mr": "marathi", "ms": "malais", "mt": "maltais", "my": "birman", "nb": "norvégien",
    "ne": "népalais", "nl": "néerlandais", "pl": "polonais", "ps": "pachto", "pt": "portugais",
    "ro": "roumain", "ru": "russe", "si": "cingalais", "sk": "slovaque", "sl": "slovène",
    "so": "somali", "sq": "albanais", "sr": "serbe", "su": "soundanais", "sv": "suédois",
    "sw": "swahili", "ta": "tamoul", "te": "télougou", "th": "thaï", "tr": "turc",
    "uk": "ukrainien", "ur": "ourdou", "uz": "ouzbek", "vi": "vietnamien", "zh": "chinois",
    "zu": "zoulou",
}

COUNTRIES = {
    "ZA": "afrique du sud", "ET": "éthiopie", "AE": "émirats arabes unis", "BH": "bahreïn",
    "DZ": "algérie", "EG": "égypte", "IQ": "irak", "JO": "jordanie", "KW": "koweït",
    "LB": "liban", "LY": "libye", "MA": "maroc", "OM": "oman", "QA": "qatar",
    "SA": "arabie saoudite", "SY": "syrie", "TN": "tunisie", "YE": "yémen",
    "BD": "bangladesh", "PK": "pakistan", "IN": "inde", "ES": "espagne", "GB": "royaume-uni", "AT": "autriche",
    "CH": "suisse", "DE": "allemagne", "AU": "australie", "CA": "canada", "HK": "hong kong",
    "IE": "irlande", "KE": "kenya", "NG": "nigeria", "NZ": "nouvelle-zélande",
    "PH": "philippines", "SG": "singapour", "TZ": "tanzanie", "US": "états-unis",
    "AR": "argentine", "BO": "bolivie", "CL": "chili", "CO": "colombie", "CR": "costa rica",
    "CU": "cuba", "DO": "république dominicaine", "EC": "équateur", "GQ": "guinée équatoriale",
    "GT": "guatemala", "HN": "honduras", "MX": "mexique", "NI": "nicaragua", "PA": "panama",
    "PE": "pérou", "PR": "porto rico", "PY": "paraguay", "SV": "salvador", "UY": "uruguay",
    "VE": "venezuela", "BE": "belgique", "FR": "france", "LK": "sri lanka", "MY": "malaisie",
    "BR": "brésil", "PT": "portugal", "TW": "taïwan", "NL": "pays-bas", "CN": "chine",
}

# variants that the country alone does not describe
SPECIAL = {
    "iu-Cans-CA": "inuktitut (syllabaire)",
    "iu-Latn-CA": "inuktitut (alphabet latin)",
    "zh-CN-liaoning": "chinois (dialecte du liaoning)",
    "zh-CN-shaanxi": "chinois (dialecte du shaanxi)",
    "zh-HK": "chinois cantonais (hong kong)",
    "zh-TW": "chinois (taïwan)",
}


def search_key(s):
    return "".join(c for c in unicodedata.normalize("NFD", s.lower())
                   if unicodedata.category(c) != "Mn")


def main():
    voices = asyncio.run(edge_tts.list_voices())
    by_locale = {}
    for v in voices:
        by_locale.setdefault(v["Locale"], []).append(v)

    count = {}
    for loc in by_locale:
        count[loc.split("-")[0]] = count.get(loc.split("-")[0], 0) + 1

    output = []
    for loc, voice_list in by_locale.items():
        code = loc.split("-")[0]
        if loc in SPECIAL:
            name = SPECIAL[loc]
        elif count[code] == 1:
            name = LANGUAGES[code]
        else:
            name = f"{LANGUAGES[code]} ({COUNTRIES[loc.split('-')[-1]]})"

        def pick(gender):
            matching = [v for v in voice_list if v["Gender"] == gender]
            # a voice specific to the language is preferred over a "multilingual" one
            matching.sort(key=lambda v: "Multilingual" in v["ShortName"])
            return matching[0]["ShortName"] if matching else None

        english = voice_list[0]["FriendlyName"].split(" - ", 1)[-1]
        # the keys below are read by ui/index.html: keep them as they are
        output.append({
            "nom": name,
            "code": loc,
            "femme": pick("Female"),
            "homme": pick("Male"),
            "cherche": search_key(f"{name} {loc} {english}"),
        })

    output.sort(key=lambda l: search_key(l["nom"]))
    path = os.path.join(os.path.dirname(__file__), "..", "ui", "langues.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(output, f, ensure_ascii=False, indent=0)
    print(len(output), "languages written")


if __name__ == "__main__":
    main()

"""Builds ui/piper_voices.json: for each voice language of the app, the Piper voice used
offline (one female, one male when they exist).

    python tools/make_offline_voices.py

Reads the Piper voice catalog (huggingface.co/rhasspy/piper-voices, v1.0.0) and ui/langues.json.
Only single-speaker voices are kept. Genders below are known from the voice names and model
cards; a voice of unknown gender is used for both when it is the only one.
"""
import json, os, urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/voices.json"

FEMALE = {"siwis", "amy", "lessac", "kristin", "kathleen", "alba", "jenny_dioco", "cori",
          "southern_english_female", "hfc_female", "ljspeech", "eva_k", "kerstin", "ramona",
          "nathalie", "paola", "gosia", "irina", "lada", "lisa", "anna", "berta", "daniela",
          "priyamvada", "meera", "natia", "ugla", "salka", "lili", "marylux", "upc_ona",
          "rapunzelina", "huayan", "mc_speech"}
MALE = {"tom", "gilles", "ryan", "joe", "john", "bryce", "danny", "norman", "alan",
        "northern_english_male", "hfc_male", "thorsten", "karlsson", "pavoque", "rdh", "pim",
        "ronnie", "riccardo", "darkman", "denis", "dmitri", "ruslan", "davefx", "carlfm", "faber",
        "cadu", "jeff", "edresson", "mihai", "harri", "kareem", "jirka", "imre", "artur", "amir",
        "steinn", "bui", "aivars", "arjun", "pratham", "fahrettin", "fettah", "upc_pau", "claude",
        "ald", "dfki", "gwryw_gogleddol", "tugão"}
QUALITY = {"medium": 0, "low": 1, "high": 2, "x_low": 3}

# Piper locale to use when the exact one does not exist (language -> locale)
FAMILY = {"en": "en_US", "es": "es_MX", "fr": "fr_FR", "de": "de_DE", "nl": "nl_NL",
          "pt": "pt_BR", "ar": "ar_JO", "nb": "no_NO", "sw": "sw_CD"}
BRITISH = {"en-GB", "en-IE", "en-AU", "en-NZ", "en-ZA"}
SKIP = {"zh-HK"}            # Cantonese: no Piper voice (zh_CN is Mandarin)


def gender(name):
    return "female" if name in FEMALE else "male" if name in MALE else None


def main():
    with urllib.request.urlopen(CATALOG, timeout=60) as r:
        catalog = json.load(r)
    languages = json.load(open(os.path.join(ROOT, "ui", "langues.json"), encoding="utf-8"))

    by_locale = {}
    for key, v in catalog.items():
        if v.get("num_speakers", 1) != 1:
            continue
        onnx = next(p for p in v["files"] if p.endswith(".onnx"))
        by_locale.setdefault(v["language"]["code"], []).append({
            "key": key, "name": v["name"], "q": QUALITY.get(v["quality"], 9),
            "path": onnx[:-len(".onnx")],
            "size": sum(f["size_bytes"] for p, f in v["files"].items() if p.endswith((".onnx", ".onnx.json"))),
            "md5": v["files"][onnx]["md5_digest"],
        })

    table = {}
    for entry in languages:
        code = entry["code"]
        if code in SKIP:
            continue
        lang, region = code.split("-")[0], code.split("-")[1]
        locale = f"{'no' if lang == 'nb' else lang}_{region}"
        if locale not in by_locale:
            locale = "en_GB" if code in BRITISH else FAMILY.get(lang, "")
            if locale not in by_locale:
                locale = next((l for l in sorted(by_locale) if l.split("_")[0] == lang), None)
        if not locale:
            continue
        voices = by_locale[locale]
        pick = {}
        for g in ("female", "male"):
            same = sorted((v for v in voices if gender(v["name"]) == g), key=lambda v: v["q"])
            unknown = sorted((v for v in voices if gender(v["name"]) is None), key=lambda v: v["q"])
            other = sorted(voices, key=lambda v: v["q"])
            v = (same or unknown or other)[0]
            pick[g] = {k: v[k] for k in ("key", "path", "size", "md5")}
        table[code] = pick

    out = os.path.join(ROOT, "ui", "piper_voices.json")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        json.dump(table, f, ensure_ascii=False, indent=1, sort_keys=True)
    print(f"{len(table)} voice languages have an offline voice -> {out}")


if __name__ == "__main__":
    main()

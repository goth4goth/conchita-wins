#!/usr/bin/env python3
"""
Conchita WINS - générateur de sons pour Alexa.

1. Synthèse vocale gratuite (Microsoft edge-tts ; repli hors ligne : espeak-ng)
2. Effet "annonceur de tournoi" : voix plus grave, coup de basse, écho de salle
3. Export au format exigé par Alexa : MP3 mono, 24000 Hz, 48 kbit/s, < 240 s

Usage :
    python generer_sons.py                 # génère les sons nouveaux ou modifiés
    python generer_sons.py --tout          # régénère tous les sons
    python generer_sons.py --seulement fatality
    python generer_sons.py --hors-ligne    # sans internet (voix robotique espeak-ng)

Un son n'est régénéré que si son MP3 manque ou si un de ses réglages (texte,
voix, effet, vitesse, hauteur) a changé : les sons déjà validés ne bougent pas.
Les empreintes sont gardées dans outils/empreintes_sons.json.
"""
from __future__ import annotations

import argparse
import asyncio
import hashlib
import html
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import yaml

RACINE = Path(__file__).resolve().parent.parent
CONFIG = Path(__file__).resolve().parent / "sons.yaml"
SORTIE = RACINE / "docs" / "sons"
EMPREINTES = Path(__file__).resolve().parent / "empreintes_sons.json"
VITESSE_DEFAUT = "-12%"
HAUTEUR_DEFAUT = "-8Hz"

# Format Alexa (SSML <audio>) : MP3, 48 kbit/s, 16000/22050/24000 Hz
ALEXA_HZ = 24000
ALEXA_KBPS = "48k"
ALEXA_DUREE_MAX = 240.0


def trouver_ffmpeg() -> str:
    try:
        import imageio_ffmpeg  # ffmpeg embarqué : rien à installer sous Windows

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        exe = shutil.which("ffmpeg")
        if exe:
            return exe
    sys.exit("ERREUR : ffmpeg introuvable. Lance 1_generer_sons.bat qui installe tout.")


def lancer(cmd: list[str]) -> None:
    res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        print("\n--- Commande en échec ---\n" + " ".join(cmd))
        print(res.stderr[-3000:])
        raise RuntimeError("ffmpeg/espeak a échoué (détails ci-dessus)")


def empreinte(s: dict, voix: str, moteur: str) -> str:
    """Empreinte des réglages d'un son : change => le son est régénéré."""
    cle = {
        "texte": s["texte"], "voix": voix, "effet": s.get("effet", "annonceur"),
        "vitesse": s.get("vitesse", VITESSE_DEFAUT), "hauteur": s.get("hauteur", HAUTEUR_DEFAUT),
        "moteur": moteur,
    }
    return hashlib.sha1(json.dumps(cle, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()[:16]


async def tts_edge(texte: str, voix: str, chemin: Path,
                   vitesse: str = VITESSE_DEFAUT, hauteur: str = HAUTEUR_DEFAUT) -> None:
    import edge_tts

    com = edge_tts.Communicate(texte, voix, rate=vitesse, pitch=hauteur)
    await com.save(str(chemin))


def tts_espeak(texte: str, voix: str, chemin: Path) -> None:
    exe = shutil.which("espeak-ng") or shutil.which("espeak")
    if not exe:
        raise RuntimeError("espeak-ng non installé (mode hors ligne impossible)")
    langue = "fr" if voix.lower().startswith("fr") else "en-us"
    lancer([exe, "-v", langue, "-s", "135", "-p", "25", "-w", str(chemin), texte])


def appliquer_effet(ffmpeg: str, voix_brute: Path, sortie: Path, effet: str) -> None:
    if effet == "aucun":
        chaine_voix = "[0:a]aresample=44100,aformat=channel_layouts=mono[v]"
        filtre = chaine_voix + ";[v]loudnorm=I=-14:TP=-1.5:LRA=11[out]"
        entrees = ["-i", str(voix_brute)]
    elif effet == "creole":  # voix chaude, petite pièce, pas de coup de basse
        filtre = (
            "[0:a]aresample=44100,aformat=channel_layouts=mono,"
            "equalizer=f=220:t=q:w=1:g=3,equalizer=f=4000:t=q:w=1.5:g=2,"
            "acompressor=threshold=-20dB:ratio=3:attack=5:release=120,"
            "aecho=0.8:0.4:35|70:0.18|0.1,"
            "adelay=250|250,apad=pad_dur=0.4,"
            "loudnorm=I=-14:TP=-1.5:LRA=11[out]"
        )
        entrees = ["-i", str(voix_brute)]
    elif effet == "aigu":  # petite voix haut perchée, très courte
        filtre = (
            "[0:a]aresample=44100,aformat=channel_layouts=mono,"
            "asetrate=44100*1.45,aresample=44100,atempo=0.95,"
            "highpass=f=250,aecho=0.8:0.3:40:0.15,"
            "adelay=200|200,apad=pad_dur=0.3,"
            "loudnorm=I=-14:TP=-1.5:LRA=11[out]"
        )
        entrees = ["-i", str(voix_brute)]
    else:  # annonceur
        chaine_voix = (
            "[0:a]aresample=44100,aformat=channel_layouts=mono,"
            "asetrate=44100*0.84,aresample=44100,atempo=1.04,"          # voix plus grave
            "equalizer=f=110:t=q:w=1:g=5,equalizer=f=3000:t=q:w=1.5:g=2,"  # basses + présence
            "acompressor=threshold=-20dB:ratio=4:attack=5:release=150,"
            "aecho=0.8:0.55:90|210|400:0.35|0.22|0.12,"                  # écho d'arène
            "adelay=380|380,apad=pad_dur=0.6[v]"
        )
        boom = (
            "aevalsrc='0.95*sin(2*PI*(42+70*exp(-9*t))*t)*exp(-3.2*t)':"
            "s=44100:d=1.4,lowpass=f=900[b]"
        )
        filtre = (
            f"{chaine_voix};{boom};"
            "[b][v]amix=inputs=2:duration=longest:normalize=0,"
            "loudnorm=I=-14:TP=-1.5:LRA=11[out]"
        )
        entrees = ["-i", str(voix_brute)]

    lancer(
        [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", *entrees,
         "-filter_complex", filtre, "-map", "[out]",
         "-ac", "1", "-ar", str(ALEXA_HZ), "-c:a", "libmp3lame", "-b:a", ALEXA_KBPS,
         "-map_metadata", "-1", "-id3v2_version", "0", "-write_xing", "0",
         str(sortie)]
    )


def duree(ffmpeg: str, fichier: Path) -> float:
    res = subprocess.run([ffmpeg, "-hide_banner", "-i", str(fichier)],
                         capture_output=True, text=True, encoding="utf-8", errors="replace")
    for ligne in res.stderr.splitlines():
        if "Duration:" in ligne:
            h, m, s = ligne.split("Duration:")[1].split(",")[0].strip().split(":")
            return int(h) * 3600 + int(m) * 60 + float(s)
    return -1.0


def ecrire_index(conf: dict) -> None:
    """Petite page GitHub Pages pour écouter et vérifier les sons."""
    lignes = []
    for s in sorted(conf["sons"], key=lambda x: x.get("theme", "classique") != "classique"):
        lignes.append(
            f"<tr><td>{html.escape(s.get('theme', 'classique'))}</td>"
            f"<td><code>{html.escape(s['id'])}</code></td>"
            f"<td>{html.escape(s.get('quand', ''))}</td>"
            f"<td><audio controls preload='none' src='sons/{html.escape(s['id'])}.mp3'></audio></td></tr>"
        )
    page = f"""<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8"><title>Conchita WINS - sons</title>
<style>body{{font-family:system-ui,sans-serif;max-width:820px;margin:2rem auto;padding:0 1rem;background:#111;color:#eee}}
h1{{color:#f5c400;letter-spacing:.05em}}table{{width:100%;border-collapse:collapse}}td{{padding:.5rem;border-bottom:1px solid #333}}
code{{color:#f5c400}}</style></head><body>
<h1>CONCHITA WINS</h1><p>Sons hébergés pour les annonces Alexa.</p>
<table>{''.join(lignes)}</table></body></html>
"""
    (RACINE / "docs" / "index.html").write_text(page, encoding="utf-8")
    (RACINE / "docs" / ".nojekyll").write_text("", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="Génère les sons Conchita pour Alexa")
    ap.add_argument("--seulement", nargs="*", help="ids des sons à (re)générer")
    ap.add_argument("--hors-ligne", action="store_true", help="voix espeak-ng (sans internet)")
    ap.add_argument("--tout", action="store_true", help="régénère tous les sons, même inchangés")
    args = ap.parse_args()

    conf = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    ffmpeg = trouver_ffmpeg()
    SORTIE.mkdir(parents=True, exist_ok=True)
    voix_defaut = conf.get("voix_defaut", "en-US-ChristopherNeural")

    try:
        empreintes = json.loads(EMPREINTES.read_text(encoding="utf-8"))
    except Exception:
        empreintes = {}

    erreurs = 0
    inchanges = 0
    with tempfile.TemporaryDirectory() as tmp:
        for s in conf["sons"]:
            if args.seulement and s["id"] not in args.seulement:
                continue
            voix = s.get("voix", voix_defaut)
            vitesse = s.get("vitesse", VITESSE_DEFAUT)
            hauteur = s.get("hauteur", HAUTEUR_DEFAUT)
            final = SORTIE / f"{s['id']}.mp3"
            moteur_voulu = "espeak-ng" if args.hors_ligne else "edge-tts"
            if (not args.tout and not args.seulement and final.exists()
                    and empreintes.get(s["id"]) == empreinte(s, voix, moteur_voulu)):
                inchanges += 1
                continue
            brut = Path(tmp) / f"{s['id']}_brut.{'wav' if args.hors_ligne else 'mp3'}"
            print(f"- {s['id']:<18} « {s['texte']} » ({'espeak-ng' if args.hors_ligne else voix}) ... ", end="", flush=True)
            try:
                moteur = moteur_voulu
                if args.hors_ligne:
                    tts_espeak(s["texte"], voix, brut)
                else:
                    try:
                        asyncio.run(tts_edge(s["texte"], voix, brut, vitesse, hauteur))
                    except Exception as e:  # pas d'internet / service indisponible
                        print(f"\n  edge-tts indisponible ({e.__class__.__name__}: {e}) -> repli espeak-ng ... ", end="")
                        brut = brut.with_suffix(".wav")
                        tts_espeak(s["texte"], voix, brut)
                        moteur = "espeak-ng"
                appliquer_effet(ffmpeg, brut, final, s.get("effet", "annonceur"))
                d = duree(ffmpeg, final)
                if d > ALEXA_DUREE_MAX:
                    raise RuntimeError(f"trop long pour Alexa ({d:.1f}s > {ALEXA_DUREE_MAX}s)")
                empreintes[s["id"]] = empreinte(s, voix, moteur)
                print(f"OK ({d:.1f}s, {final.stat().st_size // 1024} Ko)")
            except Exception as e:
                erreurs += 1
                print(f"ÉCHEC : {e}")

    EMPREINTES.write_text(json.dumps(empreintes, indent=1, sort_keys=True, ensure_ascii=False) + "\n", encoding="utf-8")
    if inchanges:
        print(f"{inchanges} son(s) inchangé(s) conservé(s) tel(s) quel(s) (--tout pour tout refaire).")

    ecrire_index(conf)
    print(f"\nSons écrits dans : {SORTIE}")
    print("Écoute-les, puis publie le dossier sur GitHub (voir GUIDE.md, étape 2).")
    return 1 if erreurs else 0


if __name__ == "__main__":
    sys.exit(main())

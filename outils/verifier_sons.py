#!/usr/bin/env python3
"""
Conchita WINS - vérification complète des sons (local + en ligne).

Vérifie pour chaque son de sons.yaml TOUT ce qu'Alexa exige :
  - le fichier local existe
  - l'URL publique répond en HTTPS (code 200) avec un certificat valide
  - type de contenu audio/mpeg
  - MP3 mono, 16000/22050/24000 Hz, 48 kbit/s, durée < 240 s
  - le fichier en ligne est identique au fichier local (sinon : pas encore publié)

Usage :
    python verifier_sons.py            # local + en ligne
    python verifier_sons.py --local    # seulement les fichiers locaux
Le rapport complet est aussi écrit dans outils/rapport_verification.txt
(c'est ce fichier qu'il faut m'envoyer en cas de problème).
"""
from __future__ import annotations

import argparse
import hashlib
import io
import platform
import ssl
import sys
import urllib.error
import urllib.request
from datetime import datetime
from pathlib import Path

import yaml
from mutagen.mp3 import MP3

RACINE = Path(__file__).resolve().parent.parent
CONFIG = Path(__file__).resolve().parent / "sons.yaml"
DOSSIER = RACINE / "docs" / "sons"
RAPPORT = Path(__file__).resolve().parent / "rapport_verification.txt"

HZ_OK = {16000, 22050, 24000}
KBPS_OK = 48
DUREE_MAX = 240.0

lignes: list[str] = []


def log(msg: str = "") -> None:
    print(msg)
    lignes.append(msg)


def analyser_mp3(donnees: bytes) -> list[str]:
    """Retourne la liste des problèmes (vide = conforme)."""
    pb = []
    try:
        info = MP3(io.BytesIO(donnees)).info
    except Exception as e:
        return [f"pas un MP3 lisible ({e})"]
    if info.sample_rate not in HZ_OK:
        pb.append(f"fréquence {info.sample_rate} Hz (attendu {sorted(HZ_OK)})")
    if round(info.bitrate / 1000) != KBPS_OK:
        pb.append(f"débit {info.bitrate // 1000} kbit/s (attendu {KBPS_OK})")
    if info.channels != 1:
        pb.append(f"{info.channels} canaux (attendu mono)")
    if info.length > DUREE_MAX:
        pb.append(f"durée {info.length:.1f}s > {DUREE_MAX}s")
    log(f"      format : {info.sample_rate} Hz, {info.bitrate // 1000} kbit/s, "
        f"{'mono' if info.channels == 1 else 'stéréo'}, {info.length:.1f}s")
    return pb


def telecharger(url: str) -> tuple[int, str, bytes]:
    req = urllib.request.Request(url, headers={"User-Agent": "conchita-verif/1.0"})
    ctx = ssl.create_default_context()
    with urllib.request.urlopen(req, timeout=20, context=ctx) as r:
        return r.status, r.headers.get("Content-Type", ""), r.read()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--local", action="store_true", help="ne pas tester les URLs")
    args = ap.parse_args()

    conf = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    base = str(conf.get("url_publique", "")).rstrip("/")

    log(f"=== Vérification Conchita WINS - {datetime.now():%Y-%m-%d %H:%M:%S} ===")
    log(f"Système : {platform.platform()} / Python {platform.python_version()}")
    log(f"URL publique : {base or '(vide)'}")
    if "TON-PSEUDO" in base and not args.local:
        log("!! url_publique contient encore TON-PSEUDO : modifie outils/sons.yaml (GUIDE étape 2).")
        args.local = True

    total_pb = 0
    for s in conf["sons"]:
        sid = s["id"]
        log(f"\n[{sid}]")
        local = DOSSIER / f"{sid}.mp3"
        pb: list[str] = []
        empreinte_locale = None
        if local.exists():
            donnees = local.read_bytes()
            empreinte_locale = hashlib.md5(donnees).hexdigest()
            log(f"  local  : {local.name} ({len(donnees)} octets, md5 {empreinte_locale[:8]})")
            pb += [f"local : {p}" for p in analyser_mp3(donnees)]
        else:
            pb.append("local : fichier absent (lance 1_generer_sons.bat)")

        if not args.local:
            url = f"{base}/{sid}.mp3"
            log(f"  ligne  : {url}")
            if not url.startswith("https://"):
                pb.append("en ligne : l'URL doit commencer par https://")
            try:
                code, ctype, donnees_web = telecharger(url)
                log(f"      HTTP {code}, type « {ctype} », {len(donnees_web)} octets")
                if code != 200:
                    pb.append(f"en ligne : code HTTP {code}")
                if "audio/mpeg" not in ctype and "audio/mp3" not in ctype:
                    pb.append(f"en ligne : type « {ctype} » au lieu de audio/mpeg")
                pb += [f"en ligne : {p}" for p in analyser_mp3(donnees_web)]
                if empreinte_locale and hashlib.md5(donnees_web).hexdigest() != empreinte_locale:
                    pb.append("en ligne : différent du fichier local (publie la dernière version : GUIDE étape 2)")
            except urllib.error.HTTPError as e:
                pb.append(f"en ligne : HTTP {e.code} (pas encore publié ? GitHub Pages activé ?)")
            except ssl.SSLError as e:
                pb.append(f"en ligne : certificat HTTPS refusé ({e})")
            except Exception as e:
                pb.append(f"en ligne : injoignable ({e.__class__.__name__}: {e})")

        if pb:
            total_pb += len(pb)
            for p in pb:
                log(f"  KO  {p}")
        else:
            log("  OK  conforme Alexa")

    log("\n" + ("=== TOUT EST OK ===" if total_pb == 0 else f"=== {total_pb} problème(s) ==="))
    RAPPORT.write_text("\n".join(lignes) + "\n", encoding="utf-8")
    print(f"\nRapport écrit dans : {RAPPORT}")
    return 1 if total_pb else 0


if __name__ == "__main__":
    sys.exit(main())

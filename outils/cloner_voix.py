#!/usr/bin/env python3
"""
Conchita WINS - clonage de voix LOCAL (gratuit, sur ton PC) pour les accents.

Tu fournis un extrait de ta voix (ou d'une personne D'ACCORD) avec l'accent :
    enregistrements/modele_creole.m4a   (15 à 30 s, au calme, n'importe quel texte)
    enregistrements/modele_baraki.m4a
Le script génère avec cette voix toutes les phrases du thème qui n'ont pas
de vrai enregistrement, dans enregistrements/clones/<id>.wav.
Ensuite 1_generer_sons.bat les convertit au format Alexa.
Priorité : vrai enregistrement > voix clonée > voix générée (edge-tts).

Modèle : XTTS v2 (Coqui, licence non commerciale : usage privé OK).
Tout est tracé dans outils/clonage.log (à m'envoyer en cas de souci).

Usage :
    python cloner_voix.py                    # tous les thèmes qui ont un modèle
    python cloner_voix.py --theme creole
    python cloner_voix.py --seulement creole_madonne creole_dos
    python cloner_voix.py --tout             # refait aussi les clones déjà faits
"""
from __future__ import annotations

import argparse
import hashlib
import json
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
import traceback
from datetime import datetime
from pathlib import Path

import yaml

RACINE = Path(__file__).resolve().parent.parent
CONFIG = Path(__file__).resolve().parent / "sons.yaml"
ENREGISTREMENTS = RACINE / "enregistrements"
CLONES = ENREGISTREMENTS / "clones"
EMPREINTES = CLONES / "empreintes_clones.json"
JOURNAL = Path(__file__).resolve().parent / "clonage.log"
JOURNAL_PLANTAGE = Path(__file__).resolve().parent / "clonage_plantage.log"
MODELES = Path(__file__).resolve().parent / "modeles_voix"   # modèle XTTS téléchargé ici (visible, hors Git)
EXTENSIONS_AUDIO = (".m4a", ".mp3", ".wav", ".ogg", ".opus", ".aac", ".webm", ".flac", ".mp4", ".3gp", ".amr", ".wma")
MODELE_XTTS = "tts_models/multilingual/multi-dataset/xtts_v2"

_lignes: list[str] = []
_etape = {"texte": "démarrage", "depuis": time.time()}


def taille_mo(dossier: Path) -> int:
    if not dossier.exists():
        return 0
    return sum(f.stat().st_size for f in dossier.rglob("*") if f.is_file()) // (1024 * 1024)


def taille_modele() -> int:
    """Mo du modèle XTTS : dossier du projet + cache Hugging Face (où coqui-tts 0.29 le range)."""
    import os

    hf = Path(os.environ.get("HF_HOME", Path.home() / ".cache" / "huggingface")) / "hub"
    return taille_mo(MODELES) + sum(taille_mo(d) for d in hf.glob("models--coqui--XTTS*")) if hf.exists() else taille_mo(MODELES)


# Réglages essayés dans l'ordre si torch plante (« access violation ») sur ce PC.
# ATEN_CPU_CAPABILITY limite les instructions processeur utilisées par torch ;
# les variables OMP/MKL écartent un conflit de bibliothèques de calcul parallèle.
# CONCHITA_SANS_INIT=1 : pas de remplissage aléatoire des poids à la construction du modèle
# (ils sont de toute façon remplacés par ceux du fichier téléchargé) ; c'est là que torch plantait.
CONFIGS_TORCH = [
    {},
    {"CONCHITA_SANS_INIT": "1"},
    {"CONCHITA_SANS_INIT": "1", "ATEN_CPU_CAPABILITY": "default", "OMP_NUM_THREADS": "1", "MKL_NUM_THREADS": "1", "KMP_DUPLICATE_LIB_OK": "TRUE"},
]
TORCH_REPLI = "2.6.0"   # version plus ancienne, installée automatiquement si tout plante avec la version actuelle

def etape(texte: str) -> None:
    _etape["texte"] = texte
    _etape["depuis"] = time.time()


def veilleur() -> None:
    """Toutes les 30 s, note où on en est : un arrêt brutal ou un blocage se voit dans le journal."""
    import threading

    def boucle() -> None:
        while True:
            time.sleep(30)
            log(f"  ... toujours en cours : {_etape['texte']} depuis {time.time() - _etape['depuis']:.0f} s"
                f" | modèle sur le disque : {taille_modele()} Mo (complet ≈ 1 800 Mo)")

    threading.Thread(target=boucle, daemon=True).start()


def log(msg: str = "") -> None:
    ligne = f"{datetime.now():%H:%M:%S} {msg}" if msg else ""
    print(msg)
    _lignes.append(ligne)
    JOURNAL.write_text("\n".join(_lignes) + "\n", encoding="utf-8")


def trouver_ffmpeg() -> str:
    try:
        import imageio_ffmpeg

        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        exe = shutil.which("ffmpeg")
        if exe:
            return exe
    raise RuntimeError("ffmpeg introuvable (module imageio-ffmpeg manquant)")


def trouver_audio(dossier: Path, nom: str) -> Path | None:
    if not dossier.is_dir():
        return None
    for f in sorted(dossier.iterdir()):
        if f.is_file() and f.stem.lower() == nom.lower() and f.suffix.lower() in EXTENSIONS_AUDIO:
            return f
    return None


def texte_pour_clone(s: dict) -> str:
    """Le clone lit mal les lettres étirées (« terrrrrible ») : on les ramène à une.
    L'accent et l'intonation viennent de l'extrait de voix, pas de l'orthographe."""
    if s.get("texte_clone"):
        return str(s["texte_clone"])
    voyelles = "aeiouyàâäéèêëîïôöùûüÿœæAEIOUYÀÂÄÉÈÊËÎÏÔÖÙÛÜŸ"
    t = re.sub(rf"([{voyelles}])\1{{2,}}", r"\1", s["texte"])   # « laaaa » -> « la »
    t = re.sub(r"(\w)\1{2,}", r"\1\1", t)                       # « terrrrrible » -> « terrible »
    return re.sub(r"\.{2,}", ",", t)


def md5(f: Path) -> str:
    return hashlib.md5(f.read_bytes()).hexdigest()


def empreinte(texte: str, modele_md5: str) -> str:
    return hashlib.sha1(json.dumps([texte, modele_md5, MODELE_XTTS]).encode("utf-8")).hexdigest()[:16]


def preparer_modele(ffmpeg: str, source: Path, sortie: Path) -> float:
    """Extrait de référence : mono 22050 Hz, silences coupés, 30 s max."""
    coupe = "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.1"
    res = subprocess.run(
        [ffmpeg, "-y", "-hide_banner", "-loglevel", "error", "-i", str(source), "-vn", "-t", "60",
         "-af", f"aresample=22050,aformat=channel_layouts=mono,highpass=f=70,{coupe},areverse,{coupe},areverse,atrim=0:30,loudnorm=I=-18",
         str(sortie)],
        capture_output=True, text=True, encoding="utf-8", errors="replace")
    if res.returncode != 0:
        raise RuntimeError(f"conversion de l'extrait impossible : {res.stderr[-800:]}")
    import wave

    with wave.open(str(sortie)) as w:
        return w.getnframes() / w.getframerate()


def neutraliser_init(torch) -> None:
    """Remplace les fonctions d'initialisation aléatoire des poids par « ne rien faire ».
    Sans risque ici : tous les poids sont ensuite chargés depuis le modèle téléchargé."""
    noms = [n for n in dir(torch.nn.init) if n.endswith("_") and not n.startswith("_")]
    for n in noms:
        setattr(torch.nn.init, n, lambda t, *a, **k: t)
    log(f"Initialisation aléatoire des poids neutralisée ({len(noms)} fonctions)")


def autotest_torch() -> None:
    """Petits tests de torch dans un processus à part : dit précisément ce qui plante sur ce PC."""
    script = (
        "import sys, torch\n"
        "etapes = [\n"
        " ('petite couche', lambda: torch.nn.Linear(64, 64)),\n"
        " ('gros tenseur vide 200 Mo', lambda: torch.empty(50000, 1024)),\n"
        " ('remplissage aléatoire normal 200 Mo', lambda: torch.empty(50000, 1024).normal_(0, 0.02)),\n"
        " ('remplissage aléatoire uniforme 200 Mo', lambda: torch.empty(50000, 1024).uniform_(-1, 1)),\n"
        " ('calcul matriciel', lambda: torch.ones(1024, 1024) @ torch.ones(1024, 1024)),\n"
        " ('import coqui-tts', lambda: __import__('TTS.api')),\n"
        " ('remplissage aléatoire après import coqui', lambda: torch.empty(50000, 1024).normal_(0, 0.02)),\n"
        "]\n"
        "for nom, f in etapes:\n"
        "    print('TEST', nom, '...', flush=True); f(); print('TEST', nom, 'OK', flush=True)\n"
    )
    try:
        r = subprocess.run([sys.executable, "-c", script], capture_output=True, text=True,
                           encoding="utf-8", errors="replace", timeout=600)
        lignes = [x for x in (r.stdout + r.stderr).splitlines() if x.startswith("TEST")]
        ok = [x[5:-3] for x in lignes if x.endswith(" OK")]
        plante = [x[5:-4] for x in lignes if x.endswith(" ...") and x[5:-4] not in ok]
        if r.returncode != 0 and not lignes:
            plante = ["import de torch"]
        log(f"Autotest torch : réussi = {ok or 'rien'} | plante sur = {plante or 'rien'} (code {r.returncode & 0xFFFFFFFF:#x})")
    except Exception as e:
        log(f"Autotest torch impossible : {e}")


def version_torch() -> str:
    r = subprocess.run([sys.executable, "-c", "import torch; print(torch.__version__)"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    return (r.stdout.strip() or "?").split("+")[0]


def charger_xtts():
    import os

    os.environ.setdefault("COQUI_TOS_AGREED", "1")  # licence non commerciale acceptée dans le .bat
    MODELES.mkdir(parents=True, exist_ok=True)
    os.environ["TTS_HOME"] = str(MODELES)
    log(f"Réglage torch : {os.environ.get('CONCHITA_CONFIG_TORCH', '(normal)')}")
    etape("import de torch et coqui-tts")
    import torch
    from TTS.api import TTS
    import TTS as _tts_pkg

    if os.environ.get("CONCHITA_SANS_INIT") == "1":
        neutraliser_init(torch)

    log(f"torch {torch.__version__} | coqui-tts {getattr(_tts_pkg, '__version__', '?')} | threads {torch.get_num_threads()} | GPU {torch.cuda.is_available()}")
    log(f"Modèle déjà présent : {taille_modele()} Mo"
        + (" (premier téléchargement ≈ 1,8 Go : plusieurs minutes, NE FERME PAS la fenêtre)" if taille_modele() < 1700 else ""))
    etape("téléchargement / chargement du modèle XTTS")
    t0 = time.time()
    tts = TTS(MODELE_XTTS).to("cpu")
    log(f"modèle XTTS chargé en {time.time() - t0:.0f} s ({taille_modele()} Mo sur le disque)")
    return tts


def memoire_windows() -> str:
    try:
        import ctypes

        class MEM(ctypes.Structure):
            _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                        ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                        ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                        ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                        ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
        m = MEM(); m.dwLength = ctypes.sizeof(MEM)
        ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m))
        return f"RAM {m.ullTotalPhys / 2**30:.1f} Go dont {m.ullAvailPhys / 2**30:.1f} Go libres"
    except Exception:
        return "RAM inconnue"


def orchestrer() -> int:
    """Lance le clonage dans un processus séparé. S'il plante (access violation de torch),
    on réessaie avec le réglage suivant de CONFIGS_TORCH ; le travail déjà fait est gardé."""
    import os

    log(f"=== Clonage de voix Conchita - {datetime.now():%Y-%m-%d %H:%M:%S} ===")
    log(f"Système : {platform.platform()} / Python {platform.python_version()} / {platform.machine()}"
        f" / {platform.processor()} / {memoire_windows()}")
    args = [a for a in sys.argv[1:]]
    for tour in (1, 2):
        etape("autotest torch")
        log(f"torch installé : {version_torch()}")
        autotest_torch()
        for i, cfg in enumerate(CONFIGS_TORCH, 1):
            env = dict(os.environ, **cfg, CONCHITA_CONFIG_TORCH=str(cfg or "(normal)"))
            log(f"--- essai {i}/{len(CONFIGS_TORCH)} avec le réglage torch {cfg or '(normal)'} ---")
            etape(f"essai {i}")
            r = subprocess.run([sys.executable, str(Path(__file__).resolve()), "--travailleur", *args], env=env)
            _relire_journal()
            code = r.returncode & 0xFFFFFFFF
            if r.returncode == 0:
                log(f"--- essai {i} terminé normalement ---")
                return 0
            if r.returncode == 1:
                log(f"--- essai {i} : erreur Python (détails ci-dessus), pas de nouvel essai ---")
                return 1
            log(f"--- essai {i} : le moteur a planté (code {code:#x}, {'access violation' if code == 0xC0000005 else 'arrêt brutal'})"
                " : on réessaie avec un autre réglage ---")
        if tour == 1 and version_torch() != TORCH_REPLI:
            etape(f"installation de torch {TORCH_REPLI}")
            log(f"--- tout plante avec torch {version_torch()} : installation automatique de torch {TORCH_REPLI} (≈ 200 Mo), puis nouveaux essais ---")
            r = subprocess.run([sys.executable, "-m", "pip", "install", "--disable-pip-version-check",
                                f"torch=={TORCH_REPLI}", f"torchaudio=={TORCH_REPLI}",
                                "--index-url", "https://download.pytorch.org/whl/cpu"],
                               capture_output=True, text=True, encoding="utf-8", errors="replace")
            log(f"    pip : code {r.returncode} | " + " | ".join((r.stdout + r.stderr).strip().splitlines()[-3:]))
            if r.returncode != 0:
                break
            continue
        break
    log("=== torch plante sur ce PC avec tous les réglages et versions essayés : envoie outils/clonage.log et outils/clonage_plantage.log à Claude ===")
    return 1


def _relire_journal() -> None:
    """Le processus de travail a écrit dans le même journal : on le recharge pour ne rien écraser."""
    try:
        _lignes[:] = JOURNAL.read_text(encoding="utf-8").rstrip("\n").split("\n")
    except Exception:
        pass


def main() -> int:
    ap = argparse.ArgumentParser(description="Clonage de voix local (accents) pour Conchita")
    ap.add_argument("--theme", nargs="*", help="thèmes à traiter (défaut : tous ceux qui ont un modèle)")
    ap.add_argument("--seulement", nargs="*", help="ids des sons à cloner")
    ap.add_argument("--tout", action="store_true", help="refait aussi les clones inchangés")
    ap.add_argument("--simulation", action="store_true", help="n'appelle pas le modèle (test)")
    ap.add_argument("--travailleur", action="store_true", help=argparse.SUPPRESS)
    args = ap.parse_args()
    if not args.travailleur:
        return orchestrer()
    _relire_journal()  # on continue le journal de l'orchestrateur

    veilleur()
    conf = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    CLONES.mkdir(parents=True, exist_ok=True)
    ffmpeg = trouver_ffmpeg()
    try:
        empreintes = json.loads(EMPREINTES.read_text(encoding="utf-8"))
    except Exception:
        empreintes = {}

    themes = sorted({s.get("theme", "classique") for s in conf["sons"]})
    a_faire: list[tuple[dict, Path]] = []
    for theme in themes:
        if args.theme and theme not in args.theme:
            continue
        modele = trouver_audio(ENREGISTREMENTS, f"modele_{theme}")
        if not modele:
            log(f"[{theme}] pas de modèle (enregistrements/modele_{theme}.m4a) : ignoré")
            continue
        log(f"[{theme}] modèle : {modele.name} ({modele.stat().st_size // 1024} Ko, md5 {md5(modele)[:8]})")
        for s in conf["sons"]:
            if s.get("theme", "classique") != theme:
                continue
            if args.seulement and s["id"] not in args.seulement:
                continue
            vrai = trouver_audio(ENREGISTREMENTS, s["id"])
            if vrai:
                log(f"  {s['id']:<20} vrai enregistrement {vrai.name} : prioritaire, pas de clone")
                continue
            a_faire.append((s, modele))

    if not a_faire:
        log("Rien à cloner. Dépose enregistrements/modele_creole.m4a (ou modele_baraki.m4a) puis relance.")
        return 0

    tts = None
    erreurs = faits = inchanges = 0
    with tempfile.TemporaryDirectory() as tmp:
        refs: dict[Path, Path] = {}
        for s, modele in a_faire:
            texte = texte_pour_clone(s)
            sortie = CLONES / f"{s['id']}.wav"
            emp = empreinte(texte, md5(modele))
            if not args.tout and sortie.exists() and empreintes.get(s["id"]) == emp:
                inchanges += 1
                continue
            try:
                if modele not in refs:
                    ref = Path(tmp) / f"ref_{len(refs)}.wav"
                    duree = preparer_modele(ffmpeg, modele, ref)
                    log(f"  extrait {modele.name} préparé : {duree:.1f} s utiles")
                    if duree < 6:
                        log(f"  !! extrait trop court ({duree:.1f} s) : vise 15 à 30 s de parole pour un bon accent")
                    refs[modele] = ref
                log(f"  {s['id']:<20} « {texte} » ... ")
                t0 = time.time()
                if args.simulation:
                    shutil.copy(refs[modele], sortie)
                else:
                    if tts is None:
                        tts = charger_xtts()
                    etape(f"génération de {s['id']}")
                    tts.tts_to_file(text=texte, speaker_wav=str(refs[modele]), language="fr", file_path=str(sortie))
                empreintes[s["id"]] = emp
                faits += 1
                log(f"  {s['id']:<20} OK en {time.time() - t0:.0f} s -> clones/{sortie.name}")
            except Exception as e:
                erreurs += 1
                log(f"  {s['id']:<20} ÉCHEC : {e.__class__.__name__}: {e}")
                log(traceback.format_exc())
            EMPREINTES.write_text(json.dumps(empreintes, indent=1, sort_keys=True, ensure_ascii=False) + "\n", encoding="utf-8")

    log(f"=== {faits} clone(s) fait(s), {inchanges} inchangé(s), {erreurs} échec(s) ===")
    if faits:
        log("Étape suivante : 1_generer_sons.bat (convertit les clones au format Alexa), écoute, puis publie.")
    return 1 if erreurs else 0


if __name__ == "__main__":
    import faulthandler

    _plantage = open(JOURNAL_PLANTAGE, "a" if "--travailleur" in sys.argv else "w", encoding="utf-8")
    faulthandler.enable(file=_plantage)  # plantage natif (mémoire, DLL) : la pile est écrite ici
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        log(f"ARRÊT : fenêtre fermée ou Ctrl+C pendant « {_etape['texte']} ». Relance 6_cloner_voix.bat : le travail fait est gardé.")
        sys.exit(1)
    except Exception as e:
        log(f"ERREUR FATALE pendant « {_etape['texte']} » : {e.__class__.__name__}: {e}")
        log(traceback.format_exc())
        sys.exit(1)

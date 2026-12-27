"""Banc de test : simule les fonctions de template Home Assistant et vérifie
les calculs du package (cibles, silence de nuit, SSML, sons de fin).
Usage : python tests/test_templates.py"""
import ast, datetime as dt, re, sys
from pathlib import Path
import yaml, jinja2

PKG = yaml.safe_load((Path(__file__).parent.parent / "homeassistant/packages/conchita.yaml").read_text(encoding="utf-8"))

def ha_parse(txt):  # imitation du typage natif HA
    t = txt.strip()
    try: return ast.literal_eval(t)
    except Exception: return t

def faire_env(etats, maintenant, attrs=None):
    attrs = attrs or {}
    env = jinja2.Environment(extensions=["jinja2.ext.loopcontrols"])
    env.globals.update(
        states=lambda e: etats.get(e, "unknown"),
        is_state=lambda e, v: etats.get(e) == v,
        state_attr=lambda e, a: attrs.get(e, {}).get(a),
        now=lambda: maintenant,
        integration_entities=lambda i: [e for e in etats if e.startswith(("media_player.", )) and i == "alexa_media"],
        namespace=jinja2.utils.Namespace,
    )
    env.filters["regex_replace"] = lambda s, f, r="": re.sub(f, r, s)
    env.tests["is_state"] = lambda e, v: etats.get(e) == v
    env.tests["list"] = lambda x: isinstance(x, list)  # test fourni par HA
    env.filters["bool"] = lambda x, d=None: x if isinstance(x, bool) else (str(x).strip().lower() in ("true", "on", "yes", "1") if str(x).strip().lower() in ("true", "on", "yes", "1", "false", "off", "no", "0") else d)
    return env

def calc_vars(env, ctx, script="conchita_annonce"):
    out = dict(ctx)
    for k, tpl in PKG["script"][script]["variables"].items():
        out[k] = ha_parse(env.from_string(tpl).render(**out)) if isinstance(tpl, str) else tpl
    return out

base_etats = {
    "input_text.conchita_url_sons": "https://moi.github.io/conchita-wins/sons/",
    "input_text.conchita_echos_exclus": "chambre",
    "input_boolean.conchita_sons": "on",
    "input_boolean.conchita_silence_nuit": "on",
    "input_datetime.conchita_silence_debut": "22:00:00",
    "input_datetime.conchita_silence_fin": "08:00:00",
    "media_player.echo_show_salon": "idle",
    "media_player.echo_dot_chambre": "idle",
    "media_player.echo_dot_cuisine": "standby",
    "media_player.echo_dot_garage": "unavailable",
}
attrs = {"media_player.echo_show_salon": {"friendly_name": "Echo Show Salon"}}
ko = 0
def verif(nom, obtenu, attendu):
    global ko
    ok = obtenu == attendu
    ko += not ok
    print(f"{'OK ' if ok else 'KO '} {nom}: {obtenu!r}" + ("" if ok else f"  (attendu {attendu!r})"))

jour = dt.datetime(2026, 12, 20, 15, 0); nuit = dt.datetime(2026, 12, 20, 23, 30); matin = dt.datetime(2026, 12, 21, 7, 59)
v = calc_vars(faire_env(base_etats, jour, attrs), {"sons": ["conchita_wins", "flawless_victory"], "texte": "42 mètres carrés <b> & co"})
verif("cibles (exclut chambre + indisponible)", v["cibles"], ["media_player.echo_show_salon", "media_player.echo_dot_cuisine"])
verif("silence le jour", v["silence_actif"], False)
verif("autorisé le jour", v["autorise"], True)
verif("ssml", v["ssml"], "<audio src='https://moi.github.io/conchita-wins/sons/conchita_wins.mp3'/><audio src='https://moi.github.io/conchita-wins/sons/flawless_victory.mp3'/> 42 mètres carrés  b   et  co")
verif("silence 23h30", calc_vars(faire_env(base_etats, nuit), {"sons": ["x"]})["silence_actif"], True)
verif("silence 07h59", calc_vars(faire_env(base_etats, matin), {"sons": ["x"]})["silence_actif"], True)
verif("nuit + forcer -> autorisé", calc_vars(faire_env(base_etats, nuit), {"sons": ["x"], "forcer": True})["autorise"], True)
verif("nuit sans forcer -> refusé", calc_vars(faire_env(base_etats, nuit), {"sons": ["x"]})["autorise"], False)
e2 = dict(base_etats, **{"input_datetime.conchita_silence_debut": "00:00:00", "input_datetime.conchita_silence_fin": "00:00:00"})
verif("horaires non réglés -> pas de silence", calc_vars(faire_env(e2, nuit), {"sons": ["x"]})["silence_actif"], False)
e3 = dict(base_etats, **{"input_boolean.conchita_silence_nuit": "off"})
verif("silence désactivé", calc_vars(faire_env(e3, nuit), {"sons": ["x"]})["silence_actif"], False)
e4 = dict(base_etats, **{"input_text.conchita_echos_exclus": ""})
verif("aucune exclusion", len(calc_vars(faire_env(e4, jour), {"sons": ["x"]})["cibles"]), 3)
verif("son unique en texte", calc_vars(faire_env(base_etats, jour), {"sons": "fatality"})["liste_sons"], ["fatality"])
verif("sons absents", calc_vars(faire_env(base_etats, jour), {})["liste_sons"], [])

e5 = dict(base_etats, **{"input_boolean.conchita_mode_secours": "on", "input_text.conchita_url_sons": ""})
v5 = calc_vars(faire_env(e5, jour), {"sons": ["conchita_wins", "flawless_victory"], "texte": "42 mètres carrés."})
verif("mode secours : phrases Alexa", v5["ssml"], "Conchita wins! Flawless victory!  42 mètres carrés.")
verif("mode normal : pas de secours", calc_vars(faire_env(base_etats, jour), {"sons": ["x"]})["secours"], False)

# Automation de fin : liste des sons selon erreur pendant le cycle (thème classique = comme avant 1.4.0)
fin = next(a for a in PKG["automation"] if a["id"] == "conchita_fin")
_fa = next(a for a in fin["actions"] if a.get("action") == "script.conchita_theme_son")
tpl_parfait = _fa["data"]["parfait"]; tpl_txt = _fa["data"]["texte"]
verif("fin appelle le script de thème", (_fa["action"], _fa["data"]["moment"]), ("script.conchita_theme_son", "fin"))
for err, att in (("off", ["conchita_wins", "flawless_victory"]), ("on", ["conchita_wins"])):
    et = dict(base_etats, **{"input_boolean.conchita_erreur_cycle": err, "input_boolean.conchita_annoncer_bilan": "on",
                             "input_select.conchita_theme": "classique", "input_text.conchita_theme_en_cours": "classique"})
    env = faire_env(et, jour)
    parfait = ha_parse(env.from_string(tpl_parfait).render())
    verif(f"fin avec erreur={err}", calc_vars(env, {"moment": "fin", "parfait": parfait}, "conchita_theme_son")["sons"], att)
env = faire_env(dict(base_etats, **{"input_boolean.conchita_annoncer_bilan": "on"}), jour)
verif("bilan", " ".join(env.from_string(tpl_txt).render(surface=42, duree=35).split()), "42 mètres carrés en 35 minutes.")
verif("bilan sans données", env.from_string(tpl_txt).render(surface=None, duree=None).strip(), "")

# ---------------- Thèmes (1.4.0) ----------------
import random as _r
SONS_YAML = yaml.safe_load((Path(__file__).parent.parent / "outils/sons.yaml").read_text(encoding="utf-8"))
ids_yaml = {x["id"] for x in SONS_YAML["sons"]}
TS = PKG["script"]["conchita_theme_son"]["variables"]
banque = TS["banque"]; secours = PKG["script"]["conchita_annonce"]["variables"]["phrases_secours"]
tous = {x for t in banque.values() for l in t.values() for x in l}
verif("banque : tous les sons existent dans sons.yaml", sorted(tous - ids_yaml), [])
verif("1.6.0 : thème livi complet (5 moments)", sorted(banque["livi"].keys()), ["depart", "fin", "fin_parfaite", "pendant", "vidage"])
_LIVI_MD5 = {"livi_bonsoir": "1ea7f2804d2a"}
import hashlib as _h
verif("1.7.1 : extrait Livi historique non modifié", {k: _h.md5((Path(__file__).parent.parent / "docs/sons" / f"{k}.mp3").read_bytes()).hexdigest()[:12] for k in _LIVI_MD5}, _LIVI_MD5)
_steps = [st for st in PKG["script"]["conchita_theme_son"]["sequence"] if isinstance(st, dict) and "then" in st for st in st["then"]]
_mem = next(st["data"]["value"] for st in _steps if st.get("target", {}).get("entity_id") == "input_text.conchita_sons_joues" and "value" in st.get("data", {}) and "deja" in st["data"]["value"])
_jm = lambda d, s_: jinja2.Environment().from_string(_mem).render(deja=d, son=s_)
_tous_ids = sorted(ids_yaml, key=len, reverse=True)
verif("1.7.3 : mémoire des phrases = 12 dernières", _jm([f"s{i}" for i in range(20)], "x").split(","), [f"s{i}" for i in range(9, 20)] + ["x"])
verif("1.7.3 : mémoire jamais au-delà de 255 caractères", len(_jm(_tous_ids[:20], _tous_ids[0])) <= 255, True)
verif("1.7.3 : mémoire >= nombre de phrases pendant de chaque thème", [t for t, b in banque.items() if len(b.get("pendant", [])) > 12], [])
_pl = banque["livi"]["pendant"]
_mx = max(len(",".join(sorted(_pl, key=len, reverse=True)[:k])) for k in range(1, len(_pl) + 1))
verif("1.7.3 : toutes les phrases Livi tiennent dans la mémoire (pas de répétition avant la fin du tour)", _mx <= 255, True)
verif("1.6.0 : extraits Livi publiés", [i for x in banque["livi"].values() for i in x if not (Path(__file__).parent.parent / "docs/sons" / f"{i}.mp3").exists()], [])
verif("1.6.0 : livi dans le réglage du thème", "livi" in PKG["input_select"]["conchita_theme"]["options"], True)
verif("banque : tous les sons ont une phrase de secours", sorted(tous - set(secours)), [])
verif("sons.yaml : tous les sons ont une phrase de secours", sorted(ids_yaml - set(secours)), [])
pause = TS["themes_en_pause"]
verif("thèmes aléatoires = thèmes de la banque (hors classique et thèmes en pause)", sorted(TS["themes_aleatoires"]), sorted(k for k in banque if k != "classique" and k not in pause))
verif("1.7.0 : créole et baraki en pause, banques gardées", (sorted(pause), "creole" in banque, "baraki" in banque), (["baraki", "creole"], True, True))
verif("classique identique à la 1.3.2", banque["classique"], {"depart": ["round_fight"], "pendant": [], "fin": ["conchita_wins"], "fin_parfaite": ["flawless_victory"], "vidage": ["fatality"]})
opts = PKG["input_select"]["conchita_theme"]["options"]
verif("réglage : classique en premier (valeur à la création = comme avant)", opts[0], "classique")
verif("réglage : chaque option est un thème ou aleatoire", sorted(set(opts) - set(banque)), ["aleatoire"])
ec = PKG["script"]["conchita_ecouter_theme"]["fields"]["theme"]["selector"]["select"]["options"]
verif("écoute : tous les thèmes actifs proposés", sorted(ec), sorted(k for k in banque if k not in pause))
verif("réglage : aucun thème en pause proposé", sorted(set(opts) & set(pause)), [])
NOUVEAUX = ["foot", "avion", "nasa", "documentaire", "agent_secret", "gps", "quiz"]
verif("1.7.0 : 7 nouveaux thèmes dans réglage, tirage et écoute", [t for t in NOUVEAUX if not (t in opts and t in TS["themes_aleatoires"] and t in ec)], [])
verif("1.7.0 : chaque nouveau thème a les 5 moments remplis", [t for t in NOUVEAUX if any(not banque[t].get(m) for m in ("depart", "pendant", "fin", "fin_parfaite", "vidage"))], [])
verif("1.7.0 : au moins 3 phrases pendant le ménage par thème", [t for t in NOUVEAUX if len(banque[t]["pendant"]) < 3], [])
verif("1.7.0 : thème des sons cohérent avec sons.yaml", [i for t in NOUVEAUX for l in banque[t].values() for i in l if next(x for x in SONS_YAML["sons"] if x["id"] == i).get("theme") != t], [])
verif("1.7.1 : livi inchangé + nouveaux extraits au tirage pendant", banque["livi"], {"depart": ["livi_bonsoir"], "pendant": ["livi_franchement", "livi_pa_pa_pa", "livi_partage_passion", "livi_compte", "livi_ancienne_strat", "livi_blagounette", "livi_au_naturel", "livi_presque_excellent", "livi_power_ranking", "livi_chanteur", "livi_casse_gueule"], "fin": ["livi_merci"], "fin_parfaite": ["livi_merci_beaucoup"], "vidage": ["livi_tres_touchant"]})
verif("1.7.0 : mortal kombat inchangé (sons d'origine gardés, en tête)", banque["mortal_kombat"]["pendant"][:7], ["mk_toasty", "mk_excellent", "mk_combo", "mk_get_over_here", "mk_brutality", "mk_outstanding", "mk_finish_it"])
# ---------------- Sons fun en plus (1.11.0) ----------------
_FUN = {"mortal_kombat": ["mk_crumb_kombo", "mk_sock_alert", "mk_dust_bunny", "mk_cable_fight", "mk_dust_destruction"],
        "foot": ["foot_penalty", "foot_remplacement", "foot_ambiance", "foot_poteau", "foot_prolongation"],
        "avion": ["avion_ceinture", "avion_duty_free", "avion_hublot", "avion_retard", "avion_masque"],
        "nasa": ["nasa_vie", "nasa_gravite", "nasa_meteorites", "nasa_carburant", "nasa_aucune_chance"],
        "documentaire": ["doc_migration", "doc_camouflage", "doc_parade", "doc_territoire", "doc_chat"],
        "agent_secret": ["agent_laser", "agent_autodestruction", "agent_gadget", "agent_taupe", "agent_nom_de_code"],
        "gps": ["gps_pas_comme_ca", "gps_radar", "gps_rond_point", "gps_encore_cuisine", "gps_sous_le_lit"],
        "quiz": ["quiz_cent_mille", "quiz_public", "quiz_buzzer", "quiz_suspense", "quiz_championne"]}
verif("1.11.0 : 5 sons fun en plus par thème, à la fin des phrases pendant", [t for t, l in _FUN.items() if banque[t]["pendant"][-5:] != l], [])
verif("1.11.0 : sons fun publiés (MP3 présents)", [i for l in _FUN.values() for i in l if not (Path(__file__).parent.parent / "docs/sons" / f"{i}.mp3").exists()], [])
verif("1.11.0 : thème des sons fun cohérent avec sons.yaml", [i for t, l in _FUN.items() for i in l if next(x for x in SONS_YAML["sons"] if x["id"] == i).get("theme") != t], [])
verif("1.11.0 : Livi, classique et thèmes en pause non touchés", [i for l in _FUN.values() for i in l if i in str(banque["livi"]) + str(banque["classique"]) + str(banque["creole"]) + str(banque["baraki"])], [])
verif("1.11.0 : au plus 12 phrases pendant par thème (mémoire anti-répétition)", [t for t, b in banque.items() if len(b["pendant"]) > 12], [])

def th(etats_sup, ctx):
    et = dict(base_etats, **etats_sup)
    return calc_vars(faire_env(et, jour), ctx, "conchita_theme_son")

for m, att in (("depart", ["round_fight"]), ("vidage", ["fatality"]), ("pendant", [])):
    verif(f"classique {m}", th({"input_select.conchita_theme": "classique"} if m == "depart" else {"input_text.conchita_theme_en_cours": "classique"}, {"moment": m})["sons"], att)
verif("thème en cours inconnu -> classique", th({"input_text.conchita_theme_en_cours": "unknown"}, {"moment": "vidage"})["theme"], "classique")
verif("réglage absent au départ -> classique", th({}, {"moment": "depart"})["theme"], "classique")
_r.seed(1); vus = {th({"input_select.conchita_theme": "aleatoire"}, {"moment": "depart"})["theme"] for _ in range(60)}
_r.seed(2); vus |= {th({"input_select.conchita_theme": "aleatoire"}, {"moment": "depart"})["theme"] for _ in range(200)}
verif("aléatoire : tire parmi tous les thèmes actifs", sorted(vus), sorted(TS["themes_aleatoires"]))
v = th({"input_select.conchita_theme": "foot"}, {"moment": "depart"})
_tt = lambda t: {x for l in banque[t].values() for x in l}
verif("départ foot (1.9.0 : un son au hasard dans tout le thème)", (v["theme"], len(v["sons"]), v["sons"][0] in _tt("foot"), v["deja"]), ("foot", 1, True, []))
verif("1.7.0 : réglage resté sur un thème en pause -> classique", th({"input_select.conchita_theme": "creole"}, {"moment": "depart"})["theme"], "classique")
verif("le départ ignore le thème en cours précédent", th({"input_select.conchita_theme": "gps", "input_text.conchita_theme_en_cours": "creole"}, {"moment": "depart"})["theme"], "gps")
verif("écoute forcée d'un thème en pause encore possible", th({}, {"moment": "tout", "theme_force": "creole"})["theme"], "creole")
pend = banque["creole"]["pendant"]
v = th({"input_text.conchita_theme_en_cours": "creole", "input_text.conchita_sons_joues": ",".join(pend[:-1])}, {"moment": "pendant"})
verif("pendant : pas de répétition", v["sons"], [pend[-1]])
v = th({"input_text.conchita_theme_en_cours": "creole", "input_text.conchita_sons_joues": ",".join(pend)}, {"moment": "pendant"})
verif("pendant : tout dit -> on recommence", v["sons"][0] in pend, True)
v = th({"input_text.conchita_theme_en_cours": "mortal_kombat"}, {"moment": "fin", "parfait": True})
verif("1.9.0 : fin MK = un son au hasard dans tout le thème", (len(v["sons"]), v["sons"][0] in _tt("mortal_kombat")), (1, True))
verif("1.9.0 : fin baraki = un son du thème", th({"input_text.conchita_theme_en_cours": "baraki"}, {"moment": "fin", "parfait": False})["sons"][0] in _tt("baraki"), True)
v = th({"input_text.conchita_theme_en_cours": "classique"}, {"moment": "tout", "theme_force": "baraki", "cible": "media_player.x"})
verif("écoute baraki : tous les sons, sans doublon", (sorted(v["sons"]), len(v["sons"]) == len(set(v["sons"]))), (sorted({x for l in banque["baraki"].values() for x in l}), True))
verif("écoute : cible transmise", v["la_cible"], "media_player.x")
verif("moment inconnu -> rien", th({"input_text.conchita_theme_en_cours": "creole"}, {"moment": "nimporte"})["sons"], [])
verif("annonce : cible forcée ignore les exclusions", calc_vars(faire_env(base_etats, jour), {"sons": ["x"], "cible": "media_player.echo_dot_chambre"})["cibles"], ["media_player.echo_dot_chambre"])
verif("annonce : cible vide -> Echo normaux", calc_vars(faire_env(base_etats, jour), {"sons": ["x"], "cible": ""})["cibles"], ["media_player.echo_show_salon", "media_player.echo_dot_cuisine"])
verif("annonce : max 5 sons par annonce respecté (fin = 2)", len(th({"input_text.conchita_theme_en_cours": "creole"}, {"moment": "fin", "parfait": True})["sons"]) <= 5, True)
dep = next(a for a in PKG["automation"] if a["id"] == "conchita_depart")
verif("départ : erreur remise à zéro puis thème (+ trace 1.9.0)", [a["action"] for a in dep["actions"]], ["input_boolean.turn_off", "script.conchita_theme_son", "system_log.write"])
fat = next(a for a in PKG["automation"] if a["id"] == "conchita_fatality")
verif("vidage : déclencheur inchangé", (fat["triggers"][0]["entity_id"], fat["triggers"][0]["from"], fat["triggers"][0]["to"]), ("sensor.conchita_auto_empty_status", "active", "idle"))
err = next(a for a in PKG["automation"] if a["id"] == "conchita_erreur")
verif("erreur : inchangée (conchita_aide)", err["actions"][1]["data"]["sons"], ["conchita_aide"])

# ---------------- Enregistrements maison (1.4.1) ----------------
import importlib.util, tempfile
spec = importlib.util.spec_from_file_location("gen", Path(__file__).parent.parent / "outils/generer_sons.py")
gen = importlib.util.module_from_spec(spec); spec.loader.exec_module(gen)
with tempfile.TemporaryDirectory() as d:
    gen.ENREGISTREMENTS = Path(d)
    verif("pas d'enregistrement -> voix générée", gen.trouver_enregistrement("creole_madonne"), None)
    (Path(d) / "Creole_Madonne.M4A").write_bytes(b"x"); (Path(d) / "creole_dos.txt").write_bytes(b"x")
    verif("enregistrement trouvé (majuscules tolérées)", gen.trouver_enregistrement("creole_madonne").name, "Creole_Madonne.M4A")
    verif("fichier non audio ignoré", gen.trouver_enregistrement("creole_dos"), None)
s0 = {"texte": "a", "effet": "annonceur"}
import json as _j
_emp = _j.loads((Path(__file__).parent.parent / "outils/empreintes_sons.json").read_text(encoding="utf-8"))
_hist = {x["id"]: x for x in SONS_YAML["sons"] if x["id"] in ("round_fight", "conchita_wins", "flawless_victory", "fatality", "conchita_aide", "test")}
verif("empreintes : les 6 sons historiques ne seront pas refaits", [i for i, x in _hist.items() if _emp.get(i) != gen.empreinte(x, x.get("voix", SONS_YAML["voix_defaut"]), "edge-tts")], [])
verif("empreinte : enregistrement != voix générée", gen.empreinte(s0, "v", "edge-tts") != gen.empreinte(s0, "v", "enregistrement:abc"), True)


# ---------------- Clonage local retiré (1.5.4), priorité des fichiers gardée ----------------
RACINE = Path(__file__).parent.parent
verif("1.5.4 : clonage XTTS local retiré (plantait le PC)", [f for f in ("6_cloner_voix.bat", "outils/cloner_voix.py") if (RACINE / f).exists()], [])
_bat = (RACINE / "nettoyer_clonage.bat").read_text(encoding="ascii")
_cibles = sorted(set(re.findall(r'call :supprimer "([^"]+)"', _bat)))
verif("nettoyage : ne supprime que les restes du clonage", _cibles, sorted([
    "outils\\.venv_clone", "outils\\modeles_voix",
    "%LOCALAPPDATA%\\tts\\tts_models--multilingual--multi-dataset--xtts_v2",
    "%USERPROFILE%\\.cache\\huggingface\\hub\\models--coqui--XTTS-v2"]))
verif("nettoyage : rmdir seulement sur les cibles prévues ou le cache pip", sorted(set(re.findall(r'rmdir /s /q "([^"]+)"', _bat))), sorted(['%LOCALAPPDATA%\\pip\\cache', '%~1']))
verif("nettoyage : Python 3.12 désinstallé seulement après question", _bat.index("choice /C ON") < _bat.index("py uninstall 3.12"), True)
verif("nettoyage : fichier en CRLF", b"\r\n" in (RACINE / "nettoyer_clonage.bat").read_bytes(), True)
verif("générateur : plus aucune mention de 6_cloner_voix", "6_cloner_voix" in (RACINE / "outils/generer_sons.py").read_text(encoding="utf-8"), False)
with tempfile.TemporaryDirectory() as d:
    gen.ENREGISTREMENTS = Path(d); (Path(d) / "clones").mkdir()
    (Path(d) / "clones" / "creole_dos.wav").write_bytes(b"x")
    verif("priorité : clone si pas de vrai enregistrement", gen.trouver_enregistrement("creole_dos").parent.name, "clones")
    (Path(d) / "creole_dos.m4a").write_bytes(b"x")
    verif("priorité : vrai enregistrement avant le clone", gen.trouver_enregistrement("creole_dos").name, "creole_dos.m4a")
    (Path(d) / "modele_creole.m4a").write_bytes(b"x")
    verif("le modèle n'est pas pris pour un son", gen.trouver_enregistrement("modele_creole") is None or "modele_creole" not in ids_yaml, True)


# ---------------- Un son au hasard à chaque événement (1.9.0) ----------------
_ts = lambda sec: (jour - dt.timedelta(seconds=sec)).timestamp()
def th2(etats_sup, ctx, at=None):
    return calc_vars(faire_env(dict(base_etats, **etats_sup), jour, at or {}), ctx, "conchita_theme_son")
_mal = []
for t in TS["themes_aleatoires"]:
    _r.seed(3); vus = set()
    for m in ("depart", "lavage", "fin", "vidage"):
        for _ in range(150):
            vus |= set(th2({"input_select.conchita_theme": t, "input_text.conchita_theme_en_cours": t}, {"moment": m, "parfait": True})["sons"])
    if vus != _tt(t): _mal.append(t)
verif("1.9.0 : chaque thème actif (hors classique) tire dans tout le thème aux 4 événements", _mal, [])
for m, att in (("depart", ["round_fight"]), ("fin", ["conchita_wins", "flawless_victory"]), ("vidage", ["fatality"]), ("lavage", [])):
    verif(f"1.9.0 : classique inchangé ({m})", th2({"input_select.conchita_theme": "classique", "input_text.conchita_theme_en_cours": "classique", "input_boolean.conchita_erreur_cycle": "off"}, {"moment": m, "parfait": True})["sons"], att)
_dj = ["livi_bonsoir", "livi_merci", "livi_merci_beaucoup", "livi_tres_touchant"] + banque["livi"]["pendant"][:-1]
v = th2({"input_text.conchita_theme_en_cours": "livi", "input_text.conchita_sons_joues": ",".join(_dj)}, {"moment": "vidage"})
verif("1.9.0 : événement : pas de répétition (mémoire commune avec les phrases)", v["sons"], [banque["livi"]["pendant"][-1]])
verif("1.9.0 : livi : les 15 extraits possibles aux événements", len(_tt("livi")), 15)
v = th2({"input_select.conchita_theme": "aleatoire", "input_text.conchita_theme_en_cours": "gps", "input_text.conchita_sons_joues": "gps_table"}, {"moment": "depart", "suite": True})
verif("1.9.0 : départ « suite » (pièce suivante) : même thème, mémoire gardée", (v["theme"], v["deja"], v["nouveau_menage"]), ("gps", ["gps_table"], False))
v = th2({"input_select.conchita_theme": "gps", "input_text.conchita_theme_en_cours": "foot", "input_text.conchita_sons_joues": "foot_var"}, {"moment": "depart"})
verif("1.9.0 : vrai départ : nouveau tirage, mémoire vidée", (v["theme"], v["deja"]), ("gps", []))
_at = lambda sec: {"input_datetime.conchita_dernier_evenement": {"timestamp": _ts(sec)}}
_lv = {"input_text.conchita_theme_en_cours": "livi"}
verif("1.9.0 : lavage 14 s après un départ -> rien (pas de sons collés)", th2(_lv, {"moment": "lavage", "si_calme": True}, _at(14))["sons"], [])
verif("1.9.0 : lavage en plein ménage -> un son", len(th2(_lv, {"moment": "lavage", "si_calme": True}, _at(600))["sons"]), 1)
verif("1.9.0 : lavage sans aucun événement connu -> un son", len(th2(_lv, {"moment": "lavage", "si_calme": True})["sons"]), 1)
verif("1.9.0 : sans si_calme, jamais ignoré (fin, vidage)", len(th2(_lv, {"moment": "vidage"}, _at(5))["sons"]), 1)
verif("1.9.0 : classique : départ collé au Fatality ignoré", th2({"input_text.conchita_theme_en_cours": "classique"}, {"moment": "depart", "suite": "True", "si_calme": "True"}, _at(1))["sons"], [])
_dp = next(a for a in PKG["automation"] if a["id"] == "conchita_depart")
_dv = _dp["variables"]
def _suite(sec):
    env = faire_env(base_etats, jour, {} if sec is None else {"input_datetime.conchita_derniere_fin": {"timestamp": _ts(sec)}})
    f = ha_parse(env.from_string(_dv["fin_il_y_a"]).render()); return ha_parse(env.from_string(_dv["suite"]).render(fin_il_y_a=f))
verif("1.9.0 : départ 18 s après une fin = suite", _suite(18), True)
verif("1.9.0 : départ 17 min après une fin = nouveau ménage", _suite(17 * 60), False)
verif("1.9.0 : aucune fin connue = nouveau ménage", _suite(None), False)
_dpt = next(a for a in _dp["actions"] if a.get("action") == "script.conchita_theme_son")["data"]
verif("1.9.0 : départ transmet suite et si_calme", (_dpt.get("suite"), _dpt.get("si_calme")), ("{{ suite }}", "{{ suite }}"))
verif("1.9.0 : la fin retient son heure en premier", (fin["actions"][0]["action"], fin["actions"][0]["target"]["entity_id"]), ("input_datetime.set_datetime", "input_datetime.conchita_derniere_fin"))
_lav = next(a for a in PKG["automation"] if a["id"] == "conchita_lavage")
verif("1.9.0 : lavage : début de lavage seulement (pas l'ajout d'eau)", (_lav["triggers"][0]["entity_id"], sorted(_lav["triggers"][0]["from"]), _lav["triggers"][0]["to"]), ("sensor.conchita_self_wash_base_status", ["idle", "returning"], "washing"))
verif("1.9.0 : lavage tracé + si_calme", ("LAVAGE" in str(_lav["actions"]), _lav["actions"][-1]["data"]), (True, {"moment": "lavage", "si_calme": True}))
_seq = str(PKG["script"]["conchita_theme_son"]["sequence"])
verif("1.9.0 : heure du son d'événement retenue", "input_datetime.conchita_dernier_evenement" in _seq, True)
verif("1.9.0 : erreur toujours reconnaissable (pas au hasard)", "erreur" in TS["evenements"], False)

# ---------------- Fréquence des petites phrases (1.8.0) ----------------
_pa = next(a for a in PKG["automation"] if a["id"] == "conchita_pendant")
verif("1.8.0 : vérifié chaque minute", _pa["triggers"][0].get("minutes"), "/1")
verif("1.8.0 : dès 1 min de nettoyage", next(c["for"] for c in _pa["conditions"] if c.get("entity_id") == "vacuum.conchita"), "00:01:00")
verif("1.8.0 : plus de tirage à pile ou face (phrase garantie)", "random" in str(_pa), False)
_iv = PKG["input_select"]["conchita_intervalle_phrases"]["options"]
verif("1.8.0 : intervalle par défaut = 3 min (1re option)", _iv[0], "3")
_ct = next(c["value_template"] for c in _pa["conditions"] if c.get("condition") == "template")
class _This:
    def __init__(self, d): self.attributes = {"last_triggered": d}
def _pret(minutes_depuis, intervalle="3"):
    env = faire_env({"input_select.conchita_intervalle_phrases": intervalle}, jour)
    d = None if minutes_depuis is None else jour - dt.timedelta(minutes=minutes_depuis)
    return env.from_string(_ct).render(this=_This(d)).strip()
verif("1.8.0 : 1re phrase du ménage tout de suite", _pret(None), "True")
verif("1.8.0 : pas de phrase 2 min après la précédente (réglage 3)", _pret(2), "False")
verif("1.8.0 : phrase 3 min après la précédente (réglage 3)", _pret(3), "True")
verif("1.8.0 : réglage 10 min respecté", (_pret(9, "10"), _pret(10, "10")), ("False", "True"))
verif("1.8.0 : réglage illisible -> 3 min", _pret(3, "unknown"), "True")
_du = PKG["script"]["conchita_annonce"]["variables"]["durees_sons"]
_reel = {f.stem: f.stat().st_size * 8 / 48000 for f in (Path(__file__).parent.parent / "docs/sons").glob("*.mp3")}
verif("1.8.0 : durée connue pour chaque son de la banque", sorted(tous - set(_du)), [])
verif("1.8.0 : durées cohérentes avec les MP3 (±1,5 s)", sorted(k for k, v in _du.items() if k in _reel and abs(v - _reel[k]) > 1.5), [])
verif("1.8.0 : son le plus long plus court que l'intervalle mini (1 min) + marge", max(_du[x] for t in banque.values() for x in t.get("pendant", [])) <= 60, True)
_an = PKG["script"]["conchita_annonce"]
verif("1.8.1 : l'annonce attend la fin des sons (file d'attente)", (_an["mode"], "duree_estimee | int" in str(_an["sequence"])), ("queued", True))
_v = calc_vars(faire_env(base_etats, jour, attrs), {"sons": ["livi_merci", "livi_tres_touchant"], "texte": ""})
verif("1.8.1 : durée estimée = somme des sons + 2 s", _v["duree_estimee"], _du["livi_merci"] + _du["livi_tres_touchant"] + 2)
_v = calc_vars(faire_env(base_etats, jour, attrs), {"sons": ["son_inconnu"], "texte": "Étape 1, tous les Echo."})
verif("1.8.1 : son sans durée connue -> 6 s, texte compté", _v["duree_estimee"], 6 + 2 + 2)
verif("1.8.1 : attente désactivable (tests)", "sans_attente" in _an["fields"] and "not (sans_attente | default(false))" in str(_an["sequence"]), True)
verif("1.8.1 : écoute d'un thème : petite pause seulement (l'annonce attend déjà)", "seconds: 2" in Path(__file__).parent.parent.joinpath("homeassistant/packages/conchita.yaml").read_text(encoding="utf-8"), True)
_td = PKG["script"]["conchita_test_diffusion"]
_txt = str(_td["sequence"])
verif("1.8.1 : test de diffusion en 4 étapes tracées", [f"étape {i}" in _txt for i in (1, 2, 3, 4)], [True] * 4)
verif("1.8.1 : son testé par défaut = Livi « ça me fait plaisir »", "livi_tres_touchant" in _td["variables"]["le_son"] and "livi_tres_touchant" in ids_yaml, True)
verif("1.8.1 : étape 3 sans attente, étape 4 avec", _txt.count("'sans_attente': True"), 1)

# Tous les templates du fichier compilent
n = 0
def parcourir(o):
    global n
    if isinstance(o, dict): [parcourir(x) for x in o.values()]
    elif isinstance(o, list): [parcourir(x) for x in o]
    elif isinstance(o, str) and ("{{" in o or "{%" in o):
        jinja2.Environment(extensions=["jinja2.ext.loopcontrols"]).parse(o); n += 1
parcourir(PKG); print(f"OK  {n} templates compilent sans erreur")
print("\n" + ("TOUS LES TESTS PASSENT" if not ko else f"{ko} TEST(S) EN ÉCHEC")); sys.exit(1 if ko else 0)

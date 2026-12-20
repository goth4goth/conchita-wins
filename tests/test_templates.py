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
    return env

def calc_vars(env, ctx):
    out = dict(ctx)
    for k, tpl in PKG["script"]["conchita_annonce"]["variables"].items():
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

# Automation de fin : liste des sons selon erreur pendant le cycle
fin = next(a for a in PKG["automation"] if a["id"] == "conchita_fin")
tpl_sons = fin["actions"][0]["data"]["sons"]; tpl_txt = fin["actions"][0]["data"]["texte"]
for err, att in (("off", ["conchita_wins", "flawless_victory"]), ("on", ["conchita_wins"])):
    env = faire_env(dict(base_etats, **{"input_boolean.conchita_erreur_cycle": err, "input_boolean.conchita_annoncer_bilan": "on"}), jour)
    verif(f"fin avec erreur={err}", ha_parse(env.from_string(tpl_sons).render()), att)
env = faire_env(dict(base_etats, **{"input_boolean.conchita_annoncer_bilan": "on"}), jour)
verif("bilan", " ".join(env.from_string(tpl_txt).render(surface=42, duree=35).split()), "42 mètres carrés en 35 minutes.")
verif("bilan sans données", env.from_string(tpl_txt).render(surface=None, duree=None).strip(), "")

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

# CONCHITA WINS 🏆

Ton robot aspirateur Dreame X40 **Conchita** se fait annoncer sur tous tes Echo, façon tournoi de combat :

| Moment | Annonce |
|---|---|
| Début du nettoyage | « Round one… **Fight!** » |
| Fin du nettoyage | « **CONCHITA… WINS!** » (+ « Flawless victory! » si le cycle s'est passé sans souci) |
| Vidage du bac par la base | « **Fatality!** » |
| Robot bloqué / erreur | « Conchita a besoin d'aide ! » + la raison |

**Thèmes (option)** : à chaque ménage, un thème au hasard ou choisi (Mortal Kombat, créole, baraki de Charleroi) avec ses propres sons, et des petites phrases pendant le nettoyage.

**Garanties :**
- **Aucune modification du robot** : pas de root, pas de firmware, la garantie est intacte. Home Assistant lit seulement l'état de Conchita depuis ton compte Dreamehome.
- **Aucune régression** : l'appli Dreamehome et toutes les fonctions du X40 restent identiques.
- **100 % gratuit** : Home Assistant tourne sur ton PC, les sons sont hébergés sur GitHub Pages.
- **Réversible** : tu éteins Home Assistant, et tout redevient comme avant.

👉 **Installation : voir [GUIDE.md](GUIDE.md)**

## Contenu

```
1_generer_sons.bat           crée les sons (voix d'annonceur, format Alexa)
2_verifier_sons.bat          vérifie les sons en local et en ligne (rapport complet)
3_installer_home_assistant.bat  installe Home Assistant dans Hyper-V (démarre ensuite tout seul avec Windows)
4_diagnostic_home_assistant.bat diagnostic complet de la VM et du réseau (lecture seule)
nettoyer_clonage.bat         libère l'espace laissé par l'ancien clonage de voix (1.5.x), une seule fois
5_accelerer_reseau_vm.bat    accélère les téléchargements de la VM (réversible : « annuler »)
6_ethernet_et_home_assistant.bat  rend le câble Ethernet au PC, garde Home Assistant à côté, puis affiche un bilan
demarrer_home_assistant.bat  uniquement pour une installation VirtualBox (option)
outils/sons.yaml             phrases, voix et adresse publique des sons  ← à personnaliser
outils/generer_sons.py       générateur (edge-tts gratuit + ffmpeg intégré)
outils/verifier_sons.py      vérificateur (HTTPS, format MP3, cohérence local/en ligne)
docs/                        publié par GitHub Pages (sons + page d'écoute)
homeassistant/packages/conchita.yaml   automatisations, réglages, diagnostic, mouchard
tests/test_templates.py      tests automatiques des calculs du package
```

## Réglages dans Home Assistant (Paramètres → Entrées → « Conchita »)

Thème du ménage · petites phrases pendant le ménage · sons on/off · silence de nuit avec horaires · annonce de la surface et de la durée · Echo à exclure · mouchard (traces détaillées) · mode secours (voix Alexa si les MP3 sont bloqués).

## Diagnostic

- `script.conchita_diagnostic` : écrit tout l'état utile dans le journal, puis fait parler chaque Echo un par un.
- Le **mouchard** trace chaque événement et chaque changement d'état de Conchita (journal, `conchita.trace`).
- `2_verifier_sons.bat` : contrôle complet des MP3 et écrit `outils/rapport_verification.txt`.
- `4_diagnostic_home_assistant.bat` : état complet de la machine Home Assistant et du réseau, écrit `outils/diagnostic_ha.log`.

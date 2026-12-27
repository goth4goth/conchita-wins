# Projet Conchita WINS : règles pour Claude Code

## Contexte
- Robot : Dreame X40 nommé **Conchita**, appli **Dreamehome**, **encore sous garantie**.
- Maison : Alexa (Echo Show + plusieurs Echo Dot). PC Windows ; Home Assistant OS tourne dans Hyper-V (VM « Home Assistant », créée par `outils/installer_home_assistant.ps1`).
- Chaîne : intégration `dreame_vacuum` (installée par le **Marketplace** natif : HACS n'existe plus depuis HA 2026.11) (Tasshack, cloud, lecture seule) → package `homeassistant/packages/conchita.yaml` → `notify.alexa_media` (Alexa Media Player, via Marketplace) avec SSML `<audio src>` → MP3 sur GitHub Pages (`docs/sons/`).

## Règles absolues
1. **Ne jamais toucher au robot** : pas de root, pas de Valetudo, pas de firmware, pas de commande non officielle (ex. `vacuum_install_voice_pack`), pas de modification de réglages du robot depuis Home Assistant. Lecture seule.
2. **Aucune régression** : toute fonctionnalité existante doit continuer de marcher. Avant de livrer une modification :
   - `python tests/test_templates.py` → « TOUS LES TESTS PASSENT » (ajouter un test pour chaque nouveau comportement) ;
   - valider le YAML avec `hass --script check_config` (venv `pip install homeassistant`, packages copiés dans une config de test) ;
   - `python outils/generer_sons.py --hors-ligne` puis `python outils/verifier_sons.py --local` → « TOUT EST OK ».
3. Rester **gratuit** (pas de Nabu Casa, pas de service payant).
4. Garder les **ids d'entités et de sons** stables (`input_*.conchita_*`, `script.conchita_annonce`, `script.conchita_diagnostic`, ids de `sons.yaml`). Si un renommage est inévitable, migration + note dans le CHANGELOG.
5. Toute modification : incrémenter la version (en-tête de `conchita.yaml` + message `DIAGNOSTIC vX`) et ajouter une entrée au `CHANGELOG.md`.
6. Traces : tout nouveau comportement écrit dans `system_log` avec `logger: conchita.trace`, pour que le journal complet suffise au diagnostic (l'utilisateur ne doit pas avoir à refaire des allers-retours).

## Faits techniques vérifiés (code de dreame_vacuum)
- Événements : `dreame_vacuum_task_status` (`completed: true` = vraie fin de cycle, avec `cleaned_area` en m² et `cleaning_time` en min ; `completed: false` = départ), `dreame_vacuum_error` (`error`, `code`), `dreame_vacuum_warning`, `dreame_vacuum_information`, `dreame_vacuum_consumable`, `dreame_vacuum_low_water`, `dreame_vacuum_drainage_status`. Tous portent `entity_id`.
- `sensor.<nom>_auto_empty_status` : `idle` / `active` / `not_performed` / `returning`.
- Le retour à la base pour laver les serpillières en cours de cycle ne déclenche PAS `completed: true` : ne pas se baser sur l'état `docked`.
- Réseau de la VM : **toujours** le Default Switch (NAT) + redirection `portproxy` du port 8123 du PC pour le téléphone. **Jamais** de commutateur externe : ni sur le Wi-Fi (ralentissait tout le PC, régression 1.1.2), ni sur le câble (`HA Câble`, 1.3.0 à 1.9.0, privait Windows de l'Ethernet, dont l'utilisateur a besoin pour Valorant). La tâche planifiée (démarrage puis toutes les 5 min) ne doit toucher à aucune carte du PC. Débit vers la VM mesuré à 0,5 Mbit/s le 20/12 (PC en Wi-Fi) : suffisant hors mises à jour. Test : `pwsh -File tests/test_reseau.ps1`.
- Home Assistant ≥ 2026.8 en installation neuve : interface sur le **port 80** (`http://homeassistant.local`), 8123 seulement pendant la préparation. Toujours tester 80 et 8123.
- Format MP3 Alexa : mono, 24000 Hz, 48 kbit/s, < 240 s, URL publique HTTPS, max 5 `<audio>` par annonce.

## Ajouter un son
1. Ajouter une entrée dans `outils/sons.yaml` (id, texte, effet).
2. Ajouter sa phrase dans `phrases_secours` de `conchita.yaml`.
3. L'utiliser via `script.conchita_annonce` (`sons: ["mon_id"]`), ou l'ajouter dans la `banque` de `script.conchita_theme_son` (seule liste des sons par thème et par moment), régénérer, publier, vérifier.
5. Audio maison : `enregistrements/<id>.*` (vrai) > `enregistrements/clones/<id>.*` (voix clonée ailleurs ; le XTTS local a été retiré en 1.5.4 : access violation systématique sur ce PC, ne pas le remettre) > edge-tts. Les bruts ne sont jamais publiés (.gitignore).
4. Le thème `classique` doit rester identique aux annonces d'avant la 1.4.0 (testé). `1_generer_sons.bat` ne refait que les sons nouveaux ou modifiés (`outils/empreintes_sons.json`).

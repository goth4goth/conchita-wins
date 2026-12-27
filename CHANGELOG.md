# Historique des versions

## 1.11.0 (2026-12-27)
- **40 sons fun en plus**, 5 par thème : mortal_kombat (« Crumb combo! Twelve hits! », « Sock alert! »…), foot (penalty de la chaussette, poteau du pied de chaise…), avion (« attachez vos chaussons »…), nasa (« contact établi avec une forme de vie : c'est un vieux bonbon »…), documentaire (la migration des miettes…), agent_secret (« ce message s'autodétruira… comme la poussière »…), gps (« radar à chaussettes »…), quiz (« le chat a voté : il s'en fiche »…). Ils passent dans les petites phrases toutes les 3 min et, depuis la 1.9.0, au hasard à chaque événement.
- Les sons existants ne changent pas. Livi, classique et les thèmes en pause (créole, baraki) ne sont pas touchés (testé). Au plus 12 phrases par thème, pour que la mémoire anti-répétition fasse passer toutes les phrases avant d'en répéter une.
- Voix gratuites edge-tts, même voix et même effet que les autres sons du thème, diction vérifiée par transcription automatique.

## 1.10.0 (2026-12-27)
- **L'Ethernet reste au PC, Home Assistant marche à côté.** Le commutateur `HA Câble` (1.3.0 à 1.9.0) réservait la carte Ethernet à Home Assistant, et la tâche planifiée le recréait toutes les 2 min : Windows affichait « Ethernet limité ». Il est retiré et n'est plus jamais créé. Home Assistant passe par le Default Switch (NAT), donc par la connexion du PC.
- Nouveau **`6_ethernet_et_home_assistant.bat`** : retire `HA Câble`, rend la carte à Windows, vérifie Home Assistant, puis affiche un bilan complet (route Internet, plantages de la carte Ethernet, Valorant, accès téléphone) dans `outils/ethernet_et_ha.log`. Valorant ouvert : bilan seulement, rien n'est modifié.
- **Accès depuis le téléphone** : `http://<adresse du PC>:8123` (redirection, réseau local seulement). Change par rapport à `http://homeassistant.local`, qui ne marchait qu'avec le câble réservé.
- Tâche « Conchita - réseau Home Assistant » : toutes les 5 min au lieu de 2, suit seulement l'adresse de la VM, ne touche plus jamais à une carte du PC.
- Limite : les téléchargements **de Home Assistant** (mises à jour) peuvent être plus lents qu'avec le câble réservé. Les annonces ne sont pas concernées.
- Nouveau test `tests/test_reseau.ps1` (faux Windows/Hyper-V).
- Package : seulement le numéro de version, inutile de le recoller dans Home Assistant.

## 1.9.0 (2026-12-23)
- **Un son au hasard à chaque événement**, pour tous les thèmes sauf `classique` : au départ, à la fin, au vidage du bac et au nouveau moment **lavage des serpillières**, le son est tiré dans **tout le thème** (avant : un son attitré par moment). La mémoire anti-répétition est commune avec les petites phrases. Une seule victoire par fin (plus de son « fin parfaite » ajouté hors classique).
- **Nouveau : lavage des serpillières** (automation « Conchita - lavage des serpillières ») : début d'un lavage à la base (`sensor.conchita_self_wash_base_status` idle/returning → washing, vu dans le journal du 23/12, 2 fois par pièce). Rien en classique.
- **Entre deux pièces** (fin, vidage du bac, puis départ automatique moins de 3 min après) : c'est une **suite**, le thème n'est plus retiré (en `aleatoire`, il changeait en plein ménage) et la mémoire est gardée. Le départ et le lavage se taisent si un son d'événement est parti il y a moins de 60 s (lavage du tout début, lavage final, départ collé au vidage), y compris en classique, où ce départ coupait le « Fatality! ».
- L'annonce d'erreur (« Conchita a besoin d'aide ! ») ne change pas.
- Nouvelles entrées automatiques : `input_datetime.conchita_derniere_fin`, `input_datetime.conchita_dernier_evenement`.
- Traces : `LAVAGE début`, `DEPART suite/nouveau ménage | derniere_fin_il_y_a`, `THEME … | au_hasard | suite | dernier_evenement_il_y_a | IGNORE`, et ces heures dans le DIAGNOSTIC.

## 1.8.1 (2026-12-23)
- Correctif probable « certains sons ne sortent que sur l'Echo piscine » (ex. Livi « ça me fait plaisir », joué au vidage juste après l'annonce de fin) : les fichiers sont au même format que les autres (vérifié), mais deux annonces envoyées coup sur coup pouvaient se couper sur certains Echo. **Chaque annonce attend maintenant la fin de ses sons** (durée connue de chaque MP3, `durees_sons`) avant que la suivante parte (script en file d'attente).
- Nouveau script **« Conchita - test de diffusion sur les Echo »** : 4 étapes annoncées à voix haute (tous les Echo, chaque Echo un par un, deux annonces collées comme avant, deux annonces avec attente). Le journal note l'état de chaque Echo à chaque envoi.
- Traces : `ANNONCE envoyée … | attente=… | etats=…` (état et dernier appel de chaque Echo), `ANNONCE terminée`, `DIFFUSION …`.
- « Écouter un thème » : l'annonce attend déjà la fin du son, petite pause de 2 s entre deux sons.

## 1.8.0 (2026-12-23)
- **Petites phrases plus fréquentes** : une phrase **garantie toutes les 3 minutes** pendant le ménage (avant : vérification toutes les 5 min avec une chance sur deux, soit une phrase toutes les 10 min en moyenne). Démarrage dès 1 min de nettoyage (avant 3 min, remis à zéro à chaque lavage des serpillières).
- Nouveau réglage **« Conchita - minutes entre deux petites phrases »** (Entrées) : 1, 2, 3 (défaut), 4, 5, 10 ou 15 min, modifiable sans recoller le package.
- « Écouter un thème » attend la fin de chaque son (+ 4 s) au lieu de 7 s fixes : les longs extraits Livi ne se coupent plus. Durées dans `durees_sons` (testées par rapport aux MP3).
- Traces : `PENDANT intervalle=… | precedente=…`, et l'intervalle dans le DIAGNOSTIC.

## 1.7.4 (2026-12-23)
- Thème **Livi** : extrait `livi_casse_gueule` (« y a rien de compliqué… », 60 s, contient des jurons : ajouté à la demande de l'utilisateur) au tirage **pendant le ménage** (11 phrases). Les extraits existants ne changent pas (testé).

## 1.7.3 (2026-12-23)
- Thème **Livi** : 4 nouveaux extraits joués tels quels au tirage **pendant le ménage** : `livi_au_naturel`, `livi_presque_excellent`, `livi_power_ranking`, `livi_chanteur` (10 phrases possibles au total). Les extraits existants ne changent pas (testé).
- Petites phrases : la mémoire anti-répétition passe des 8 aux **12 dernières** phrases, en restant sous la limite de 255 caractères du champ : toutes les phrases d'un thème passent avant qu'une revienne.

## 1.7.2 (2026-12-23)
- Thème **Livi** : troisième nouvel extrait `livi_blagounette` (la p'tite blagounette de la veste), joué tel quel, ajouté au tirage au hasard **pendant le ménage**. Les autres extraits ne changent pas (testé).

## 1.7.1 (2026-12-23)
- Thème **Livi** : deux nouveaux extraits, `livi_compte` (« … 9, 10, 11, 12, 13, 14 ! ») et `livi_ancienne_strat` (« C'était l'ancienne strat… heuu »), joués tels quels, ajoutés au tirage au hasard **pendant le ménage**. Les 7 extraits existants ne changent pas (testé). Couvert par l'accord de Livi du 21/12/2026.

## 1.7.0 (2026-12-21)
- **7 nouveaux thèmes**, voix gratuites générées (edge-tts), chacun avec départ, petites phrases pendant le ménage, fin, fin parfaite et vidage : **foot** (commentateur), **avion** (commandant de bord), **nasa** (mission spatiale), **documentaire** (animalier), **agent_secret**, **gps** (GPS perdu), **quiz** (présentateur télé). Dans le réglage « thème du ménage », le tirage aléatoire et « écouter un thème » (test d'écoute par thème).
- Nouvel effet de voix `radio` (talkie, cabine, radio de mission) pour avion, nasa et agent_secret.
- **Créole et baraki mis en pause** (accents pas satisfaisants) : retirés du réglage, du tirage et de l'écoute, mais leurs sons et banques sont gardés (`themes_en_pause`) pour les réactiver plus tard. Si le réglage était resté sur l'un d'eux, le ménage part en classique et le journal l'indique (`REGLAGE EN PAUSE -> classique`).
- Inchangés : classique, Mortal Kombat et **Livi** (testés).

## 1.6.0 (2026-12-21)
- **Thème Livi** : extraits audio de Livi (Bonsoir, Franchement, Pa pa paaa, Partage de la passion, Merciiii, Merci beaucoup, Très touchant), joués **tels quels** (aucune voix clonée). Ajouté au réglage « thème du ménage », au tirage aléatoire et à « écouter un thème ». **Accord de Livi** donné par écrit sur Discord le 21/12/2026 pour l'utilisation de ses voix et clips (à l'exception de tout clip de son ex : aucun ici).
- **Thème baraki avec un vrai accent** : les 11 phrases sont maintenant dites avec la voix de la femme de l'utilisateur (enregistrée par elle pour ce projet, avec son accord), clonée hors du PC (XTTS v2, licence non commerciale = usage privé). Fichiers dans `enregistrements/clones/` (non publiés), MP3 au format Alexa dans `docs/sons/`. Chaque phrase a été vérifiée par transcription automatique.
- Ids de sons inchangés ; les thèmes classique, Mortal Kombat et créole ne changent pas.

## 1.5.4 (2026-12-21)
- **Clonage de voix local retiré** : sur ce PC, le moteur XTTS plantait systématiquement (access violation) et a fini par geler le PC. `6_cloner_voix.bat` et `outils/cloner_voix.py` sont supprimés pour qu'il ne soit plus relancé par erreur.
- Nouveau **`nettoyer_clonage.bat`** (à lancer une fois) : supprime uniquement ce que le clonage avait installé (`outils/.venv_clone` ≈ 2,4 Go, modèle de voix s'il existe, cache de téléchargement pip), propose de désinstaller Python 3.12 (question, réponse N par défaut si tu t'en sers ailleurs). Journal dans `outils/nettoyage.log`. Fichiers verrouillés par Windows : redémarrer puis relancer.
- Inchangé : vrais enregistrements prioritaires, puis voix clonée déposée dans `enregistrements/clones/` (clonage fait ailleurs), puis voix générée.
- Package : seulement le numéro de version.

## 1.5.3 (2026-12-21)
- Correctif clonage : le journal de la 1.5.2 montre que torch plante (access violation) toujours au même moment, en **remplissant au hasard les poids** du modèle pendant sa construction (Ryzen, 32 Go, quel que soit le réglage processeur). Nouveau réglage essayé : ce remplissage est neutralisé (sans effet sur le résultat : les poids sont ensuite chargés depuis le modèle téléchargé).
- Si tout plante encore, **torch 2.6.0 est installé automatiquement** (≈ 200 Mo) et les essais sont refaits.
- Autotest torch au début (petite couche, gros tenseurs, remplissage aléatoire, calcul, import coqui) : le journal dit précisément ce qui plante sur le PC.
- Package : seulement le numéro de version.

## 1.5.2 (2026-12-21)
- Correctif clonage : sur ce PC, torch plantait (« Windows fatal exception: access violation ») en construisant le modèle XTTS, juste après le téléchargement (pile complète dans `outils/clonage_plantage.log` grâce à la 1.5.1). Le clonage tourne maintenant dans un processus séparé : s'il plante, il est relancé automatiquement avec un autre réglage de torch (instructions processeur AVX2, puis de base, puis calcul sur un seul cœur), et le travail déjà fait est gardé.
- Journal : processeur et mémoire libre du PC, réglage torch de chaque essai, code de plantage ; taille du modèle comptée aussi dans le cache Hugging Face (où coqui-tts le range réellement).
- `6_cloner_voix.bat` signale aussi un arrêt par plantage (le code d'erreur négatif n'était pas détecté).
- Package : seulement le numéro de version.

## 1.5.1 (2026-12-21)
- Correctif de diagnostic du clonage : au premier essai, `clonage.log` s'arrêtait au chargement du modèle sans dire pourquoi (téléchargement de 1,8 Go interrompu ou fenêtre fermée), et `1_generer_sons.bat` gardait la voix robotique sans prévenir.
  - le modèle est maintenant téléchargé dans `outils/modeles_voix/` (visible, hors Git) ;
  - toutes les 30 s, le journal note l'étape en cours et la taille déjà téléchargée ;
  - fenêtre fermée, Ctrl+C ou plantage natif : étape notée dans `clonage.log`, pile dans `outils/clonage_plantage.log` ;
  - `6_cloner_voix.bat` signale un clonage non terminé ;
  - `1_generer_sons.bat` prévient quand un `modele_<theme>` est présent mais qu'aucune voix clonée n'existe, et compte les phrases clonées par thème.
- Package : seulement le numéro de version.

## 1.5.0 (2026-12-21)
- **Clonage de voix local, gratuit** : nouveau `6_cloner_voix.bat`. Dépose un extrait de 15 à 30 s de ta voix (ou d'une personne d'accord) avec l'accent, `enregistrements/modele_creole.m4a` et/ou `enregistrements/modele_baraki.m4a` : toutes les phrases du thème sont générées avec cette voix (modèle XTTS v2, sur le processeur du PC, licence non commerciale = usage privé) dans `enregistrements/clones/`. Puis `1_generer_sons.bat` les convertit au format Alexa.
- Priorité : **vrai enregistrement > voix clonée > voix générée**. Supprimer un clone ou un enregistrement fait revenir le niveau suivant.
- Le clonage utilise son propre Python 3.12 (`outils/.venv_clone`, installé une fois, environ 2 Go) : le Python du PC et `1_generer_sons.bat` ne changent pas. torch 2.8 CPU (pas besoin de carte graphique ni de FFmpeg séparé).
- Lettres étirées (« terrrrrible ») ramenées à une pour le clone (l'accent vient de l'extrait). Champ optionnel `texte_clone` dans `sons.yaml` pour forcer un texte.
- Traces : tout dans `outils/clonage.log` (versions, extrait, chaque phrase, durée, erreurs complètes). `A_ENREGISTRER.txt` indique ENREGISTRÉ / CLONÉ / voix générée.
- Package : seulement le numéro de version.

## 1.4.1 (2026-12-21)
- **Vrais accents : enregistrements maison.** Un fichier audio déposé dans le nouveau dossier `enregistrements/`, nommé comme l'id du son (ex. `creole_madonne.m4a`, mémo vocal du téléphone, WhatsApp…), remplace la voix générée : silences coupés, volume réglé, format Alexa. Supprimer le fichier fait revenir la voix générée. Les sons sans enregistrement ne bougent pas.
- `1_generer_sons.bat` écrit `enregistrements/A_ENREGISTRER.txt` : toutes les phrases par thème, avec « ENREGISTRÉ » ou « voix générée ».
- Les enregistrements bruts restent sur le PC (`.gitignore`) : seuls les MP3 finaux sont publiés.
- Package : seulement le numéro de version (aucun changement de comportement).

## 1.4.0 (2026-12-21)
- **Thèmes de ménage** : nouvelle entrée « Conchita - thème du ménage » : `classique` (par défaut, annonces **identiques** à la 1.3.2), `aleatoire` (un thème tiré au hasard à chaque départ), `mortal_kombat`, `creole`, `baraki` (Charleroi). Le thème tiré au départ sert pour tout le ménage : départ, petites phrases, fin, vidage. L'annonce d'erreur reste « Conchita a besoin d'aide ! » quel que soit le thème.
- **Petites phrases pendant le ménage** (entrée « Conchita - petites phrases pendant le ménage », éteinte par défaut) : toutes les 5 min de nettoyage (après 3 min), une chance sur deux, jamais deux fois la même dans un ménage. Rien en thème classique.
- **35 nouveaux sons** : 10 Mortal Kombat (Conchita combattante, « Toasty! »…), 14 créoles (« Madonnnne… que c'est sale ici ! »…), 11 baraki (« Han ouais ! »…). Voix générées (edge-tts), aucun extrait de jeu.
- **Écouter un thème** : `script.conchita_ecouter_theme` joue tous les sons d'un thème, un par un, chacun suivi de son nom, sur un Echo au choix (ou tous).
- `script.conchita_annonce` accepte un champ optionnel `cible` (un Echo précis). Sans ce champ, rien ne change.
- Générateur de sons : ne régénère plus que les sons **nouveaux ou modifiés** (empreintes dans `outils/empreintes_sons.json`) : les sons déjà validés ne bougent pas. `--tout` pour tout refaire. Nouveaux réglages par son : `vitesse`, `hauteur`, `theme`, et effets `creole` et `aigu`.
- Traces `conchita.trace` : `THEME …` (thème, candidats, sons choisis), `PENDANT tirage=…`, `ECOUTE …`, `cible_forcee` dans `ANNONCE`, et le diagnostic écrit thème, thème en cours, phrases déjà dites et état de `vacuum.conchita`.

## 1.3.2 (2026-12-20)
- Correctif : depuis Home Assistant 2026.8, une installation neuve écoute sur le **port 80** (`http://homeassistant.local`) et plus sur 8123. L'installeur testait seulement 8123 et croyait Home Assistant éteint. Il teste maintenant 80 puis 8123, vérifie que c'est bien Home Assistant qui répond, et enregistre de préférence un nom stable (`homeassistant.mshome.net` ou `homeassistant.local`) plutôt qu'une IP.
- Diagnostic : test des ports 80, 8123 et 4357 (page de surveillance).
- Guide : HACS ne fonctionne plus depuis Home Assistant 2026.11 (« Get HACS » s'arrête en erreur). Étapes 4 et 5 réécrites avec le **Marketplace** intégré ; la règle est notée dans `CLAUDE.md`.

## 1.3.1 (2026-12-20)
- **Correctif de régression (1.3.0)** : câble débranché pendant que le PC tourne, Home Assistant restait sur le câble sans réseau jusqu'au prochain démarrage. La tâche « Conchita - réseau Home Assistant » vérifie maintenant aussi **toutes les 2 minutes** : câble débranché => repli sur le Default Switch (Wi-Fi du PC), câble rebranché => retour sur le câble. Effet maximal : 2 min sans réseau pour Home Assistant.
- La vérification est silencieuse : `outils/reseau_auto.log` n'est écrit que lors d'un changement ou d'une erreur.

## 1.3.0 (2026-12-20)
- **Réseau par câble** : si un câble Ethernet avec Internet est branché ET que le PC a une autre connexion (Wi-Fi), l'installeur crée le commutateur `HA Câble` **réservé à Home Assistant** (`AllowManagementOS = $false` : le PC n'utilise pas ce câble et garde son Wi-Fi intact). Pleine vitesse (le Default Switch plafonnait à 0,5 Mbit/s mesuré), et Home Assistant devient joignable depuis le téléphone.
- Sinon (pas de câble, ou câble = seule connexion du PC) : Default Switch comme en 1.2.0. **Jamais** de commutateur externe sur le Wi-Fi.
- Nouvelle tâche planifiée « Conchita - réseau Home Assistant » (SYSTEM, au démarrage de Windows + 2 min) : refait le choix, repli automatique sur le Default Switch si le câble est débranché, retour sur le câble quand il est rebranché. Journal `outils/reseau_auto.log`.
- Le repli « commutateur externe » quand le Default Switch est absent est supprimé (il pouvait viser le Wi-Fi) : arrêt propre avec message.
- Traces : type de chaque carte (câble / Wi-Fi) dans la liste des cartes.

## 1.2.3 (2026-12-20)
- `5_accelerer_reseau_vm.bat` : la mesure a montré 0,5 Mbit/s vers la VM et que le Software RSC était déjà désactivé (et non modifiable sur le Default Switch). L'outil désactive maintenant le **LSO** sur la seule carte virtuelle `vEthernet (Default Switch)` (pas le Wi-Fi ni le câble), mesure avant/après, et s'annule avec « annuler ».
- Correctif de trace : une erreur n'est plus suivie d'un faux « OK Réglage appliqué ».

## 1.2.2 (2026-12-20)
- Correctif `5_accelerer_reseau_vm.bat` : lancé par double-clic (sans argument), la demande des droits administrateur échouait en silence (argument vide refusé par PowerShell) et rien ne se passait. Les deux cas (normal et « annuler ») ont maintenant leur propre chemin.

## 1.2.1 (2026-12-20)
- Nouveau `5_accelerer_reseau_vm.bat` : désactive le « Software RSC » du commutateur de la VM (cause connue de téléchargements lents dans Hyper-V), sans toucher aux cartes du PC ni couper le réseau. Mesure le débit vers la VM avant/après dans `outils/reglage_reseau.log`. Réversible : `5_accelerer_reseau_vm.bat annuler`.
- Trace corrigée dans l'installeur : « VM branchée sur 'Default Switch' (au lieu de '…') » affiche maintenant le bon ancien commutateur.
- Guide : « Modules complémentaires » s'appelle « Applications » depuis Home Assistant 2026.2.

## 1.2.0 (2026-12-20)
- **Correctif de régression (1.1.2)** : le commutateur externe `HA Externe` posé sur la carte Wi-Fi USB ralentissait fortement la connexion du PC. Home Assistant utilise maintenant le **Default Switch** d'Hyper-V (NAT) : aucune carte du PC n'est touchée. Il n'a besoin que de sortir sur Internet (Dreame, Alexa, HACS et les sons passent par le cloud).
- Relancer `3_installer_home_assistant.bat` migre tout seul : VM rebranchée sur le Default Switch, ancien commutateur `HA Externe` retiré (seulement s'il ne sert à aucune autre VM), connexion du PC rendue. La VM n'est ni recréée ni redémarrée.
- Adresse stable `http://homeassistant.mshome.net:8123` (nom fourni par le Default Switch), avec repli sur l'IP. Le commutateur externe reste un repli si le Default Switch n'existe pas.
- Limite connue : Home Assistant n'est joignable que depuis ce PC (pas depuis le téléphone sur le Wi-Fi). Les annonces ne sont pas concernées.

## 1.1.2 (2026-12-20)
- Correctif réseau de `3_installer_home_assistant.bat` : le commutateur virtuel était créé sur la carte qui avait la plus petite métrique (ex. « Ethernet 2 ») même si le PC passe par le Wi-Fi, et la VM n'obtenait jamais d'adresse. Le script choisit maintenant la carte qui a réellement Internet (Wi-Fi compris) et **répare** le commutateur `HA Externe` existant s'il est sur la mauvaise carte (sans recréer la VM), puis débranche/rebranche le câble virtuel pour que la VM redemande une adresse.
- Détection de Home Assistant plus fiable : en plus de l'IP vue par Hyper-V et de `homeassistant.local`, recherche de l'IP de la VM par son adresse MAC (table ARP).
- Traces complètes dans `outils/installation_ha.log` : toutes les cartes réseau (état, IP, accès Internet, métrique), commutateurs, MAC de la VM, et à chaque attente l'état de la VM, son battement de cœur, l'IP Hyper-V et l'IP ARP.
- Démarrage transparent avec Windows vérifié à chaque lancement : service Hyper-V en automatique, VM en démarrage automatique (réactivé si besoin). Rien à relancer à la main.
- Nouveau `4_diagnostic_home_assistant.bat` (lecture seule) : état complet de la VM, réseau, disques, services d'intégration, événements Hyper-V et test du port 8123, dans `outils/diagnostic_ha.log`.

## 1.1.1 (2026-12-20)
- Correctif `3_installer_home_assistant.bat` : erreur « Image Hyper-V introuvable dans la version 18.5 ». Certaines versions de Home Assistant OS (ex. 18.5) ne visent que quelques cartes (Raspberry Pi, Yellow) et ne publient pas d'image Hyper-V. Le script choisit maintenant la plus récente version stable qui en contient une (ex. 18.4) et trace dans `outils/installation_ha.log` chaque version écartée avec ses fichiers.

## 1.1.0 (2026-12-20)
- Installation de Home Assistant OS automatisée dans **Hyper-V** (`3_installer_home_assistant.bat`) : téléchargement officiel, VM, démarrage automatique avec Windows, journal `outils/installation_ha.log`. Script relançable sans rien recréer.
- Le guide n'exige plus VirtualBox (gardé en option).

## 1.0.0 (2026-12-20)
Première version.
- Annonces : départ (Round one, Fight!), fin (Conchita wins! + Flawless victory! si cycle sans souci), vidage du bac (Fatality!), erreur (Conchita a besoin d'aide + raison).
- Fin de cycle détectée par l'événement officiel `completed: true` (pas de faux « wins » pendant les lavages de serpillières).
- Réglages : sons on/off, silence de nuit avec horaires, annonce surface/durée, exclusion d'Echo, mode secours (voix Alexa sans MP3).
- Diagnostic complet (`script.conchita_diagnostic`), mouchard des événements et états, vérificateur de sons avec rapport.
- Générateur de sons gratuit (edge-tts + ffmpeg intégré) au format Alexa ; hébergement GitHub Pages.
- Tests : 19 vérifications de comportement + compilation des 34 templates + validation `check_config` Home Assistant 2026.2.

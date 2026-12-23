# Guide d'installation : CONCHITA WINS

Durée totale : environ 1 h 30, la première fois. Tout est **gratuit**.
**Rien n'est modifié sur Conchita** : Home Assistant lit simplement ce que l'appli Dreamehome voit déjà.

```
Conchita (d'origine)  →  cloud Dreame  →  Home Assistant (sur ton PC)  →  tes Echo
                                                     ↑
                              sons MP3 hébergés gratuitement sur GitHub Pages
                         (Home Assistant tourne dans Hyper-V, inclus dans Windows)
```

---

## Étape 0 : vérifier ton PC (5 min)

1. **La virtualisation doit être activée** : Gestionnaire des tâches → Performances → Processeur → « Virtualisation : Activé ».
   Si elle est désactivée, il faut l'activer dans le BIOS (dis-le-moi, je t'explique pour ton modèle).
2. **Le PC doit rester allumé** quand tu veux les annonces : Paramètres Windows → Système → Alimentation → Mise en veille : **Jamais** (sur secteur).
   *L'écran peut s'éteindre, ça ne gêne pas.*

## Étape 1 : générer les sons (10 min)

1. Python est déjà installé sur ton PC (sinon : https://www.python.org/downloads/ en cochant **« Add python.exe to PATH »**).
2. Dézippe le projet, par exemple dans `C:\Users\<toi>\conchita-wins`.
3. Double-clique sur **`1_generer_sons.bat`**. La première fois, il installe tout ce qu'il faut (environ 1 min).
4. Le dossier `docs\sons` s'ouvre : **écoute les sons**. Tu veux changer une phrase ou une voix ? Modifie `outils\sons.yaml`, puis relance le `.bat`.

> Le projet contient déjà des sons de démonstration avec une voix robotique. Le `.bat` les remplace par la vraie voix d'annonceur.

## Étape 2 : publier les sons sur GitHub Pages (10 min)

1. Crée un compte sur https://github.com, s'il te manque.
2. Crée un dépôt **public** nommé **`conchita-wins`** (bouton « New repository »).
3. Envoie **tout le contenu du dossier du projet** dans ce dépôt, au choix :
   - avec **GitHub Desktop** (le plus simple pour les mises à jour) : « Add existing repository », puis « Publish » ;
   - ou sur le site : « uploading an existing file », puis glisser-déposer les fichiers.
   *Le fichier `.gitignore` empêche l'envoi des fichiers inutiles. Aucun mot de passe n'est stocké dans le projet.*
4. Sur le dépôt, va dans **Settings → Pages → Source : « Deploy from a branch » → Branch : `main`, dossier `/docs` → Save**.
5. Attends 1 à 2 minutes, puis ouvre `https://TON-PSEUDO.github.io/conchita-wins/` : la page jaune et noire doit s'afficher avec les sons.
6. Dans `outils\sons.yaml`, remplace **`TON-PSEUDO`** par ton pseudo GitHub, enregistre, puis double-clique sur **`2_verifier_sons.bat`**.
   ✅ Il doit afficher **`=== TOUT EST OK ===`**. Sinon, envoie-moi `outils\rapport_verification.txt`.

## Étape 3 : installer Home Assistant sur le PC (5 min + 20 min d'attente)

Ton PC a **Hyper-V** (inclus dans Windows) : pas besoin de VirtualBox.

1. Double-clique sur **`3_installer_home_assistant.bat`** et accepte la fenêtre « Autoriser cette application à apporter des modifications ? ».
2. Le script fait tout seul :
   - il télécharge l'image officielle de Home Assistant OS (environ 400 Mo) ;
   - il crée la machine virtuelle « Home Assistant » (2 Go, 2 processeurs) ;
   - il la règle pour **démarrer automatiquement avec Windows** ;
   - il choisit le réseau tout seul : si un **câble Ethernet** est branché (et que ton PC a aussi le Wi-Fi), le câble est réservé à Home Assistant (plus rapide, joignable depuis ton téléphone) ; sinon il utilise le **Default Switch** d'Hyper-V. Dans les deux cas, ta connexion Wi-Fi n'est pas touchée.
   - une tâche refait ce choix au démarrage de Windows puis toutes les 2 minutes : câble débranché, Home Assistant repasse tout seul par le Wi-Fi du PC (et revient sur le câble quand tu le rebranches).
3. Il attend que Home Assistant réponde, puis affiche son adresse, en général `http://homeassistant.local` (sans `:8123` depuis Home Assistant 2026.8) (elle est aussi enregistrée dans `outils\home_assistant_adresse.txt`).
4. Ouvre cette adresse, puis crée ton compte Home Assistant : pays Belgique, langue français. **Le mot de passe, c'est toi qui le choisis et le tapes.**

> Sans câble, Home Assistant n'est joignable que **depuis ce PC** (pas depuis ton téléphone). Les annonces sur les Echo fonctionnent quand même, elles passent par Internet.
> **Ensuite, tout est automatique** : à chaque démarrage du PC, Windows relance Home Assistant tout seul, en arrière-plan, même sans ouvrir de session. Tu n'as rien à relancer à la main.
> Tu peux relancer le script quand tu veux : si la machine existe déjà, rien n'est recréé ; il vérifie le réseau et le démarrage automatique, répare si besoin, puis attend Home Assistant.
> Pas de réponse après 25 min ? Lance **`4_diagnostic_home_assistant.bat`** (il ne modifie rien) : `outils\installation_ha.log` et `outils\diagnostic_ha.log` contiennent alors tout ce qu'il faut.
> `demarrer_home_assistant.bat` ne sert que pour une installation VirtualBox : tu peux l'ignorer.

## Étape 4 : ouvrir le Marketplace, le « magasin » d'extensions (5 min)

> Depuis Home Assistant 2026.11, **HACS n'existe plus** : il est remplacé par le **Marketplace** intégré ([doc officielle](https://www.home-assistant.io/integrations/marketplace)). Rien à installer.

1. Dans Home Assistant : clique sur ton profil (en bas à gauche) → active **« Mode avancé »**.
2. Paramètres → **Marketplace** → accepte l'avertissement affiché la première fois.
3. Paramètres → **Applications** → Boutique → installe **« File editor »**, démarre-le et active « Afficher dans la barre latérale ».

## Étape 5 : connecter Conchita et Alexa (15 min)

1. **Marketplace** → chercher **« Dreame Vacuum »** (auteur Tasshack) → **Installer** → **Installer**.
   *Introuvable ?* Marketplace → **Ajouter depuis un lien** (en haut à droite) → `Tasshack/dreame-vacuum` → Ajouter, puis Installer. (Il faut alors connecter GitHub : Paramètres → Appareils et services → Marketplace → ⋮ → Reconfigurer.)
2. **Marketplace** → chercher **« Alexa Media Player »** → **Installer** → **Installer**.
3. **Redémarre Home Assistant** (Paramètres → ⋮ → Redémarrer).
4. Paramètres → Appareils et services → **Ajouter une intégration → Dreame Vacuum** :
   - type de compte : **Dreamehome**
   - e-mail et mot de passe **de l'appli Dreamehome** (tu les tapes toi-même dans Home Assistant)
   - région : **Europe (eu)**, puis choisis **Conchita**
5. Vérifie : Paramètres → Entités → chercher `conchita` → tu dois voir **`vacuum.conchita`** et **`sensor.conchita_auto_empty_status`**.
   *Si les noms sont différents, envoie-moi une capture : c'est la seule chose à adapter.*
6. **Ajouter une intégration → Alexa Media Player** :
   - Amazon : le domaine de ton compte Alexa (en général **amazon.fr**)
   - connecte-toi à Amazon dans la fenêtre qui s'ouvre (double authentification possible)
   - tes Echo apparaissent comme `media_player.echo_show_...`, `media_player.echo_dot_...`

## Étape 6 : installer les automatisations Conchita (10 min)

1. Ouvre **File editor** → ouvre `configuration.yaml` et ajoute **tout en haut** :
   ```yaml
   homeassistant:
     packages: !include_dir_named packages
   ```
   *Une ligne `homeassistant:` existe déjà ? Ajoute seulement la ligne `packages:` en dessous, avec 2 espaces devant.*
2. Dans File editor : 📁 **nouveau dossier `packages`** → nouveau fichier **`conchita.yaml`** → colles-y tout le contenu de `homeassistant\packages\conchita.yaml` du projet → enregistre.
3. Outils de développement → **YAML → Vérifier la configuration** (ça doit être vert), puis **Redémarrer**.
4. Paramètres → Appareils et services → **Entrées** → cherche « Conchita » et règle :
   | Entrée | Valeur |
   |---|---|
   | adresse des sons | `https://TON-PSEUDO.github.io/conchita-wins/sons` |
   | sons activés | ✅ |
   | silence la nuit | ✅ (début `22:00`, fin `08:00`) |
   | annoncer surface et durée | au choix |
   | mouchard | ✅ pendant les premières semaines |
   | Echo à exclure | ex. `chambre` (ou vide = tous les Echo) |

## Étape 7 : tester (5 min)

1. Outils de développement → **Actions** → `script.conchita_diagnostic` → **Exécuter**.
2. Chaque Echo, l'un après l'autre, doit dire **« Test. Conchita is ready. »** suivi de son nom.
3. Lance un nettoyage depuis l'appli Dreamehome, comme d'habitude :
   - au départ : **« Round one… Fight! »**
   - à la fin : **« CONCHITA… WINS! »**, plus **« Flawless victory! »** si aucun souci pendant le cycle
   - au vidage du bac : **« Fatality! »**
   - en cas de blocage : **« Conchita a besoin d'aide ! »** avec la raison

## Étape 8 (option) : thèmes et petites phrases

1. Paramètres → Appareils et services → **Entrées** :
   - **« Conchita - thème du ménage »** : `classique` (comme avant), `aleatoire` (un thème au hasard à chaque ménage), ou un thème fixe : `mortal_kombat`, `livi` (extraits de Livi), `foot`, `avion`, `nasa`, `documentaire`, `agent_secret`, `gps`, `quiz` (créole et baraki sont en pause) ;
   - **« Conchita - petites phrases pendant le ménage »** : ✅ pour qu'elle parle pendant le nettoyage (une phrase toutes les 3 min, réglable dans **« Conchita - minutes entre deux petites phrases »**, jamais deux fois la même phrase).
   - Avec un autre thème que `classique` (1.9.0) : au départ, au **lavage des serpillières** en plein ménage, au vidage du bac et à la fin, un son est **tiré au hasard dans tout le thème**. Entre deux pièces (fin, vidage puis reprise), le thème ne change pas et un seul son est joué, jamais deux collés. `classique` reste comme avant, et l'erreur dit toujours « Conchita a besoin d'aide ! ».
2. **Écouter un thème** avant de l'activer : Outils de développement → **Actions** → « Conchita - écouter un thème » → choisis le thème (et un Echo, sinon tous) → **Exécuter**. Chaque son est suivi de son nom.
3. **Vrais accents** (créole, baraki…) : enregistre les phrases avec ton téléphone, nomme chaque fichier comme son id (liste dans `enregistrements\A_ENREGISTRER.txt`, ex. `creole_madonne.m4a`), dépose-les dans le dossier `enregistrements`, relance `1_generer_sons.bat`, écoute, puis publie.
4. **Voix clonée** : le clonage sur le PC a été retiré (il plantait sur ce PC). Si tu clones ta voix ailleurs (ta voix ou celle d'une personne d'accord), dépose les fichiers nommés comme l'id dans `enregistrements\clones`, puis relance `1_generer_sons.bat`. Une phrase que tu enregistres toi-même reste prioritaire. Pour récupérer l'espace disque de l'ancien clonage : double-clique une fois sur **`nettoyer_clonage.bat`**.
5. Changer une phrase : modifie-la dans `outils\sons.yaml`, relance `1_generer_sons.bat` (seuls les sons modifiés sont refaits), écoute, puis publie.

## En cas de problème : un seul envoi suffit

Envoie-moi **ces 2 fichiers**, ils contiennent tout ce qu'il me faut :
1. **Paramètres → Système → Journaux → ⋮ → Télécharger le journal complet**. Le mouchard et le diagnostic y écrivent tout, avec la mention `conchita.trace`.
2. `outils\rapport_verification.txt` (après avoir lancé `2_verifier_sons.bat`).

**Plus aucun son sur les Echo ?** (Amazon change parfois ses règles.) Active l'entrée **« mode secours »** : Alexa dit alors les phrases avec sa propre voix, le temps qu'on corrige.

## Revenir en arrière

Tout est réversible et **sans aucun effet sur Conchita** : il suffit d'éteindre la machine virtuelle, ou de désinstaller VirtualBox. Le robot et l'appli Dreamehome continuent de fonctionner exactement comme avant.

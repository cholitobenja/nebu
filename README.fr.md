# Nebu — un agent personnel IA pour macOS avec sa propre pièce en pixel-art

[English](README.md) | [Español](README.es.md) | **Français** | [Italiano](README.it.md) | [Português](README.pt.md)

Nebu est un agent personnel local pour macOS : vous lui parlez ou écrivez depuis un panneau flottant (avec reconnaissance vocale locale Whisper), il contrôle votre Mac grâce à ses propres outils (fenêtres, fichiers, terminal, AppleScript, navigateur), mémorise vos préférences stables et vit dans une pièce en pixel-art (« su lugarcito ») où il se repose, regarde la télé, joue, code, mange et dort.

> **Statut :** projet personnel en première version publique (macOS Apple Silicon, bêta). Il est conçu pour tourner **sur votre Mac**, avec vos autorisations et vos clés. Ce n’est pas un service cloud ni un chatbot web.

![Animations de Nebu dans sa pièce](docs/pieza-animaciones.png)

## Ce qu’est Nebu (et ce qu’il n’est pas)

**Nebu est un compagnon de bureau local et un agent personnel IA pour macOS.** C’est un alien pixel-art qui vit dans sa petite pièce sur votre écran et aussi un assistant qui parle au modèle d’IA que vous choisissez et agit sur votre Mac avec les autorisations que vous lui donnez.

- **C’est :** open source (MIT), local-first, mono-utilisateur, installé depuis le Terminal, propulsé par votre propre clé API ou un modèle local.
- **Ce n’est pas :** un service cloud, un chatbot web, un compte à créer ni un bot qui écoute depuis Internet. Il n’y a ni serveur Nebu ni télémétrie.

## Ce qu’il sait faire

- **Panneau flottant + voix locale :** pastille compacte et panneau étendu ; dictée Whisper locale (⌥T), mains libres et geste du trackpad ; réponses complètes dans une carte flottante sans texte coupé.
- **Sa pièce :** coin en pixel-art avec météo réelle de Rancagua (Chili, Open-Meteo), télé animée, ordinateur portable, lampe avec pénombre et 15 animations maison (repos, repas, jeu, sommeil, code, télé, musique, goûter, fête, salut, lumière…). Zoom ×2, sauvegarde et restauration.
- **Un agent avec des mains :** écran et OCR, souris/clavier réels avec curseur propre, AppleScript, fichiers, presse-papiers, navigateur headless (Playwright), recherche/lecture web, rapports, routines enregistrées et rappels programmés.
- **Mémoire et conversations :** souvenirs locaux dédupliqués, résumés, historique des conversations et du presse-papiers.
- **Pont OpenCode :** transforme ce que vous dictez en prompt détaillé et l’envoie à OpenCode (ou parle directement à une API).
- **Local par conception :** tout l’état (mémoire, sessions, captures) reste dans votre dossier Nebu (`~/nebu` par défaut, modifiable avec `NEBU_HOME`) ; le panneau et le backend n’écoutent que sur `127.0.0.1`.

## À quoi il peut se connecter

- **Fournisseurs d’IA (au choix) :** API OpenCode (offre Go ou paiement à l’usage), toute API compatible OpenAI (OpenAI, OpenRouter, Groq, DeepSeek, Mistral, endpoint compatible Gemini ou serveur local), ou sans clé avec le modèle gratuit OpenCode headless. Hors ligne, il peut basculer sur Ollama si vous l’avez installé.
- **Votre Mac :** Terminal/zsh, fichiers et dossiers, AppleScript, fenêtres et menus, souris/clavier réels, capture d’écran et OCR, presse-papiers, microphone/dictée locale Whisper et raccourcis Musique/volume/Calendrier/Rappels.
- **Obsidian :** lit, recherche, crée, ajoute et modifie des notes Markdown dans votre coffre (un coffre Obsidian est un dossier local de fichiers `.md` ; indiquez-lui le chemin ou demandez-lui de le trouver). Les modifications demandent confirmation par défaut. La skill incluse `notas-obsidian` documente le flux.
- **Navigateur et web :** navigateur local automatisable via `playwright-core`, recherche web et récupération de pages (les requêtes vont à Bing/DuckDuckGo et les pages sont téléchargées directement).
- **Extras facultatifs :** Telegram (si vous configurez un token/chat de bot) et `Nebu MCP`, un serveur MCP local stdio qui donne aux autres applis IA les yeux et les mains de Nebu.

## Comment l’utiliser

1. Installez-le et lancez-le depuis le Terminal (voir *Installer et lancer depuis le Terminal* ci-dessous).
2. Ouvrez le panneau (cliquez sur la pastille ou la mascotte) et ouvrez le **Centre de contrôle (⚙️)** pour coller votre clé API et choisir langue, modèle et offre.
3. Tapez une demande, ou maintenez **⌥T** (ou cliquez sur le micro) pour dicter avec Whisper local.
4. Si une action dangereuse demande confirmation, Nebu affiche une pastille : **Tab/Entrée/clic = approuver**, **Échap = annuler**. Le mode lecture seule et la confirmation sont dans le Centre de contrôle.
5. Demandez naturellement, par exemple : « résume ce qui est à l’écran », « range mon dossier Téléchargements », « fais un rapport sur X dans mon Bureau », « souviens-toi que je préfère l’heure sur 24 h ».

## Commandes et raccourcis

### Raccourcis du panneau
- **⌥T** maintenir pour parler (push-to-talk) ; cliquer sur le micro pour lancer/arrêter la dictée.
- **⌥S** regarder mon écran (question en lecture seule) ; **⌥W** parler de la fenêtre active (lecture seule).
- **⌥N** afficher/masquer Nebu ; **⌥P** mettre en pause/reprendre la tâche ; **double Échap** arrêter.
- Cliquer sur la mascotte pour changer sa forme d’effort ; triple-clic pour le mode fête ; faites-la glisser vers un bord pour l’ancrer. Vous pouvez joindre fichiers/images en les déposant sur le panneau.

### Commandes du chat (à taper dans le panneau)
- Parlez naturellement en anglais ou dans votre langue ; il répond dans la langue définie par `language` (anglais dans l’exemple).
- Commandes locales amusantes sans appeler le modèle : `nebu baila`, `nebu corre`, `nebu vuela`, `nebu rey`.
- `modo turbo` (rapide, sans outils) et `modo trabajar` / `modo normal` (tous les outils).
- Raccourcis rapides intégrés en espagnol : `¿qué hora es?`, `silencio`, `volumen 40`, `pon música`, `pausa`, `¿qué tengo en el calendario hoy?`, `mis recordatorios`, `resume el portapapeles`, `abre el portapapeles`. Les demandes libres fonctionnent dans toute langue prise en charge par l’agent.

### Commandes Terminal (depuis le dossier cloné, souvent `~/nebu`)
- `./scripts/instalar.sh` — vérifie les prérequis, installe la dépendance, compile l’assistant + l’app et démarre le panneau. Ajoutez `--login` pour créer le raccourci `/Applications` et lancer à l’ouverture de session.
- `./scripts/start-panel.sh` / `./scripts/stop-panel.sh` — démarrer ou arrêter le panneau.
- `./scripts/self-test.sh` — auto-test du backend (développement ; lancer avec `NEBU_DEBUG=1`).
- `./scripts/nebu-backup.sh backup` — sauvegarde locale chiffrée ; aussi `verify` et `restore`.

## Langues

- **Réponses de l’agent :** **anglais par défaut** ; il répond aussi en espagnol, français, italien, portugais, allemand ou **espagnol du Chili (`es-CL`, optionnel)** selon `language` dans `config.json` (et s’adapte à la langue dans laquelle vous écrivez). La transcription Whisper suit le même réglage.
- **Ce README :** English (défaut), Español, Français, Italiano, Português.
- **Interface du panneau :** encore en espagnol ; la localisation complète de l’interface est prévue.

## Est-ce que Nebu vole mes données ? (confidentialité en clair)

**Aucune télémétrie, aucune analytique, aucun serveur du mainteneur.** Nebu n’envoie pas vos informations à l’auteur du projet et n’a aucun code de suivi. Tout ce qu’il enregistre reste sur votre Mac, sauf lorsque vous ou le modèle configuré demandez d’aller en ligne.

- **Où vivent vos données :** mémoire, conversations, captures, pièces jointes, historique du presse-papiers, journaux et sauvegardes chiffrées restent dans votre dossier Nebu (`~/nebu` par défaut, ou `NEBU_HOME`) avec des permissions propriétaire uniquement (600/700). Votre clé API est dans le trousseau macOS, pas dans `config.json`.
- **Exposition réseau :** le panneau (`127.0.0.1:47820`) et le backend (`127.0.0.1:47821`) n’écoutent qu’en loopback, ne sont pas accessibles depuis Internet/LAN et rejettent les requêtes d’origine navigateur (protection CSRF/DNS-rebinding). Les points de test/debug n’existent qu’avec `NEBU_DEBUG=1`.
- **Ce qui quitte votre Mac, et seulement si nécessaire :**
  - Le texte saisi/dicté et les captures/fichiers/presse-papiers que vous demandez à Nebu d’examiner sont envoyés au **fournisseur d’IA que vous configurez** (OpenCode par défaut, ou votre endpoint compatible OpenAI ; avec Ollama local ils restent locaux). La politique de ce fournisseur s’applique.
  - Les recherches web passent par Bing/DuckDuckGo et les pages demandées sont téléchargées directement.
  - Si vous activez Telegram, ces messages passent par l’API Telegram.
  - Le widget météo de la pièce interroge Open-Meteo pour Rancagua.
- **Contrôles de sécurité :** confirmation avant les actions dangereuses par défaut (`confirm_dangerous: true` : `shell`, `write_file`, `move_file`, `trash`, `opencode_send`, `applescript`, routines), mode lecture seule, défenses contre l’injection de prompt qui bloquent les outils dangereux jusqu’à confirmation, clés/tokens exclus de l’historique du presse-papiers et sauvegardes chiffrées (**conservez `~/.nebu-backup.key` hors du Mac** ; sans elle les sauvegardes sont irrécupérables).
- **Limites honnêtes :** Nebu est puissant par conception — il peut exécuter des commandes et contrôler votre Mac avec vos permissions. Traitez-le comme du code que vous choisissez d’exécuter : gardez des sauvegardes, utilisez le mode lecture seule en cas de doute et n’installez pas de skills tierces non fiables. Aucun logiciel n’est sûr à 100 %. Voir [`SECURITY.md`](SECURITY.md) pour le modèle de menaces.

## Prérequis

- macOS 14+ sur Apple Silicon (testé sur macOS 27, M1, 1280×800).
- Node.js ≥ 20 (seule dépendance : `playwright-core`, épinglée dans `package-lock.json`).
- Outils en ligne de commande Xcode (`swiftc`) pour compiler le panneau et l’assistant natif.
- Autorisations macOS à la demande : Accessibilité, Enregistrement de l’écran, Microphone, Surveillance des entrées, Automatisation.
- Un fournisseur d’IA : clé API OpenCode (forfait Go ou paiement à l’usage), **ou toute API compatible OpenAI**, **ou** OpenCode headless sans clé, **ou** Ollama en local hors ligne.

## Clé API : quels fournisseurs fonctionnent ?

1. **API OpenCode (par défaut) :** créez une clé dans OpenCode Console → API keys et collez-la dans le Centre de contrôle (⚙️) du panneau. Elle est stockée dans le trousseau macOS. Choisissez « Go » ou « Paiement à l’usage ».
2. **Tout fournisseur compatible OpenAI :** définissez `api_base` et `model` dans `config.json` (ou `POST /config`) et enregistrez la clé via le Centre de contrôle. Exemples : OpenAI (`https://api.openai.com/v1`), OpenRouter, Groq, DeepSeek, Mistral, point de terminaison compatible Gemini ou serveur local. L’API native d’Anthropic n’est pas compatible OpenAI ; utilisez une passerelle/proxy ou OpenCode.
3. **Sans clé :** Nebu utilise le modèle gratuit d’OpenCode headless (`opencode/muse-ember-1.1-free`) via le CLI local `opencode` ; hors ligne, il bascule sur Ollama s’il est installé.

```json
{ "language": "fr", "api_base": "https://api.openai.com/v1", "model": "gpt-4.1-mini", "plan": "payg", "confirm_dangerous": true }
```

## Installer et lancer depuis le Terminal (recommandé)

Aucun DMG ni compte Apple Developer n’est nécessaire : Nebu tourne localement depuis le dossier cloné.

```bash
git clone https://github.com/cholitobenja/nebu.git ~/nebu
cd ~/nebu
./scripts/instalar.sh
```

`instalar.sh` vérifie Node 20+ et Swift, lance `npm ci` si nécessaire, crée `config.json` (600) depuis `config.example.json`, compile l’assistant et `Nebu.app`, puis démarre le panneau. Utilisez `./scripts/instalar.sh --login` pour aussi ajouter le raccourci `/Applications` et lancer Nebu à l’ouverture de session.

- Configurez votre clé API (et modèle/offre) dans le **Centre de contrôle (⚙️)** du panneau ; la clé est stockée dans le trousseau macOS.
- `config.example.json` active `"confirm_dangerous": true` et définit `"language": "en"`.
- Pour lancer les tests en développement : `NEBU_DEBUG=1 ./scripts/start-panel.sh` (le backend hérite du mode debug ; sinon les points de test répondent 404).

Étapes manuelles (équivalentes) : `npm ci && cp config.example.json config.json && chmod 600 config.json && ./scripts/build-helper.sh && ./scripts/build-panel.sh && ./scripts/start-panel.sh`.

## Structure

```
panel/  application macOS (Swift/AppKit) : panneau, voix, pièce pixel-art, HTTP local
agent/  backend Node (server.mjs) : boucle de l’agent, outils, mémoire, sécurité
helper/ assistant natif (AX, clavier, fenêtres, captures)
mcp/    serveur MCP stdio (Nebu MCP)
nebu/   ressources et animations pixel-art
scripts/ compilation, installation, tests, sauvegardes et export public
```

## Tests

Démarrez Nebu avec `NEBU_DEBUG=1 ./scripts/start-panel.sh` d’abord.

```bash
./scripts/self-test.sh
./scripts/ui-test.sh
python3 scripts/lugarcito-test.py
python3 scripts/seguridad-test.py
./scripts/smoke.sh
```

## Limites connues

- macOS Apple Silicon uniquement.
- Un seul utilisateur local, sans connexion, comptes ni synchronisation. Tout processus de votre utilisateur peut lire vos fichiers (d’où les permissions 600/700).
- L’agent dispose d’outils puissants (`shell`, `write_file`, `opencode_send`, clics réels). Traitez-le comme du code exécuté avec vos droits : le mode lecture seule, les confirmations et les filtres réduisent le risque sans l’éliminer.
- L’interface du panneau reste en espagnol ; les réponses de l’agent et la documentation sont multilingues (anglais par défaut).
- Sauvegardes locales chiffrées ; conservez `~/.nebu-backup.key` en lieu sûr (gestionnaire de mots de passe ou autre appareil).
- **Licence :** MIT (voir [`LICENSE`](LICENSE)) ; toutes les ressources visuelles sont originales (voir [`ASSETS.md`](ASSETS.md)). Les dépendances logicielles tierces gardent leurs licences.

## Signaler un problème de sécurité

Lisez [`SECURITY.md`](SECURITY.md). N’ouvrez pas d’issue publique avec des détails d’exploitation ; utilisez le canal privé GitHub ou contactez le mainteneur en privé.

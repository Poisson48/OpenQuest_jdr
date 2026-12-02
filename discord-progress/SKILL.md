---
name: discord-progress
description: Tient l'utilisateur au courant de l'avancement d'une tâche longue via un bot Discord : envoi de messages structurés et d'images, lecture de ses réponses pour continuer à coder même quand il n'est pas devant l'écran. À charger dès qu'une tâche doit rendre des comptes sur Discord ou être pilotée depuis le téléphone.
whenToUse: À utiliser quand l'utilisateur demande de suivre l'avancement depuis son téléphone via Discord, de recevoir des messages structurés et des images d'étape, ou de répondre sur Discord pour orienter la suite du travail pendant son absence. Charge aussi ce skill si une session doit continuer à travailler de façon autonome en rendant compte régulièrement sur Discord.
user-invocable: true
---

# Discord progress — suivi d'avancement par bot

Ce skill rend une session DeepSeek Harness capable de **rendre compte** et **être pilotée** par Discord, sans aucune dépendance supplémentaire : un helper Node (utilise uniquement `fetch`/`FormData`/`Blob`, Node 18+) fait l'envoi et la lecture, et l'agent orchestre.

Deux modes cohabitent selon ce qui est configuré :

- **Mode webhook** (envoi seul) : un `webhookUrl` suffit pour poster des messages et des images. On ne peut pas lire les réponses.
- **Mode bot** (aller-retour complet) : `botToken` + `channelId` (+ `ownerUserId`) permettent d'envoyer **et** de lire les réponses de l'utilisateur pour continuer le travail. C'est le mode requis pour « réponds-moi sur Discord pendant que je ne suis pas là ».

## Répertoire de base

Le helper vit dans ce skill, à `scripts/discord.mjs`. Résous toujours ce chemin **relativement au répertoire de base** du skill. Sous Windows, appelle-le avec Node :

```powershell
node "<base>/scripts/discord.mjs" <commande> ...
```

Si `node` n'est pas sur le PATH, utilise le Node de DSH (`$env:DSH_NODE_EXECUTABLE`) avec `ELECTRON_RUN_AS_NODE=1`, ou `load_workspace_dependencies` pour obtenir le chemin Node groupé.

## Configuration (une fois par installation)

Le helper lit la configuration dans cet ordre :

1. `--config <fichier.json>` passé en argument,
2. `$env:DISCORD_CONFIG`,
3. `$DSH_HOME/discord-progress.json` (Windows : `C:\Users\<toi>\.dsh\discord-progress.json`),
4. `~/.dsh/discord-progress.json`,
5. `<espace-de-travail>/.dsh/discord-progress.json`.

Les variables d'environnement `DISCORD_BOT_TOKEN`, `DISCORD_CHANNEL_ID`, `DISCORD_WEBHOOK_URL`, `DISCORD_OWNER_USER_ID` écrasent le fichier. Le fichier `discord-progress.json` attendu :

```json
{
  "botToken": "TON_TOKEN_BOT",
  "channelId": "ID_DU_CANAL",
  "ownerUserId": "TON_ID_DISCORD",
  "webhookUrl": "https://discord.com/api/webhooks/..."
}
```

- `botToken` + `channelId` : mode bot (aller-retour). Obligatoires pour lire les réponses.
- `ownerUserId` : l'id Discord de l'humain. Permet de ne considérer que **ses** messages en lecture. Recommandé en mode bot.
- `webhookUrl` : suffit pour le mode envoi seul ; ignoré si `botToken`+`channelId` sont présents.

**Vérifie toujours la config avant le premier envoi** : `node .../discord.mjs check`. Si un token est manquant ou invalide, **demande-le à l'utilisateur** (il le crée sur <https://discord.com/developers/applications>) au lieu d'inventer des valeurs. Ne logge jamais le token en clair ; ne l'écris pas dans des fichiers livrables.

## Commandes du helper

### `send` — message structuré (embed)

```powershell
node "<base>/scripts/discord.mjs" send `
  --title "Refonte du JDR — étape 3" `
  --status in_progress `
  --summary "Moteur de combat implémenté, tests en cours." `
  --field "Fait|Le calculateur de dégâts est écrit" `
  --field "En cours|Correction des tests de bouclier" `
  --field "Bloqué par|Rien" `
  --field "Prochaine étape|Intégrer les dés d'action"
```

- `--status` accepte : `started`, `in_progress`, `done`, `blocked`, `waiting`, `error`. Chacun colore l'embed et préfixe une étiquette claire.
- `--field "Label|Valeur"` est répétable. Garde les valeurs courtes (Discord limite un embed à ~6000 caractères au total).
- `--content "texte"` ajoute un message texte au-dessus de l'embed (mention `@` ou appel à l'action).
- `--image chemin.png` joint un fichier image **en même temps** que le message.

### `image` — envoyer une image seule

```powershell
node "<base>/scripts/discord.mjs" image --file capture.png --caption "Résultat du rendu"
```

Limites Discord : ≤ 25 Mo par fichier, formats PNG/JPG/GIF/WebP/SVG/MP4/PDF. Si une image dépasse la taille, la redimensionner/convertir d'abord (ImageMagick, Pillow, `office_render`…).

### `read` — lire les réponses de l'utilisateur

```powershell
node "<base>/scripts/discord.mjs" read          # nouveaux messages depuis le dernier curseur
node "<base>/scripts/discord.mjs" read --all    # tous les messages récents, sans filtre propriétaire
node "<base>/scripts/discord.mjs" read --limit 50 --json
node "<base>/scripts/discord.mjs" read --reset  # repart de zéro
```

- Le helper mémorise le dernier id de message lu dans `discord-progress.state.json` à côté de la config : les appels successifs ne relisent que le **nouveau**.
- Sans `ownerUserId`, le filtre se rabat sur « messages non-bot ». Avec `ownerUserId`, seuls les messages de l'humain remontent.
- Les pièces jointes reçues sont listées avec leur URL ; télécharge-les via `web_fetch`/`Invoke-WebRequest` si l'utilisateur envoie une image ou un fichier à prendre en compte.

### `check`

```powershell
node "<base>/scripts/discord.mjs" check
```

Valide token/webhook, affiche l'identité du bot, signale les champs manquants. À exécuter avant la première vraie utilisation et après tout changement de config.

## Format du message structuré (contrat de rendu-compte)

Chaque rapport envoyé doit être **lisible d'un coup d'œil sur téléphone**. Utilise systématiquement `send` avec ce squelette de champs (adapte les libellés à la langue de l'utilisateur) :

| Champ | Contenu |
|---|---|
| `--title` | Nom de la tâche + numéro d'étape, ex. « OpenQuest — étape 2/5 » |
| `--status` | État global (`started`/`in_progress`/`done`/`blocked`/`waiting`/`error`) |
| `--summary` | 1 à 3 phrases : où on en est, ce qui a changé |
| `--field Fait\|…` | Liste concise des réalisations depuis le dernier rapport |
| `--field En cours\|…` | Ce qui est en train d'être fait |
| `--field Bloqué par\|…` | Ce qui bloque, ou « Rien » |
| `--field Prochaine étape\|…` | La suite prévue |
| `--image …` | Une capture d'écran / visuel quand il aide à constater l'avancée |

Règle : **un rapport par jalon** (début, fin de grande étape, décision importante, erreur, ou quand l'utilisateur le demande). Ne pas spammer — grouper les petites avancées.

## Protocole de travail autonome (le cœur du skill)

Quand l'utilisateur demande un suivi Discord **pendant son absence**, suis cette boucle :

1. **Cadrer la tâche** : clarifier l'objectif, le découper en jalons, et créer un goal (`create_goal`) pour que la session continue toute seule entre les rounds. Si l'utilisateur est absent, ne pas s'arrêter sur des questions triviales : trancher, documenter le choix, et continuer.
2. **Annoncer le départ** : `send --status started` avec le plan et les jalons.
3. **Travailler** par jalon. Après chaque jalon : `send --status in_progress|done` (+ `--image` si un visuel rend compte de l'avancée).
4. **Vérifier les réponses** à chaque jalon et au début de chaque nouveau round : `read`. Deux cas :
   - **Aucun nouveau message** : continuer le travail prévu (l'utilisateur suit passivement).
   - **Nouveau message de l'utilisateur** : le traiter comme une **instruction**. S'il change la direction, ajuster le goal (`update_goal`), accuser réception par `send`, puis exécuter. C'est ce qui permet de « donner la suite depuis le téléphone ».
5. **Signaler un blocage réel** : si une décision dépasse l'autonomie (secret, choix produit irréversible, risque), `send --status blocked` avec la question précise, puis `read` régulièrement pour attendre la réponse. Tant que la réponse n'arrive pas, continuer ce qui est possible **sans** bloquer tout le reste, et le signaler.
6. **Clôturer** : `send --status done` avec le bilan (livrables, ce qui reste, comment relancer).

Ne jamais prétendre avoir envoyé un message sans exécuter réellement `send` et vérifier son succès (le helper lève une erreur en cas d'échec HTTP — la relayer, ne pas l'ignorer). Ne jamais remplacer l'envoi réel par « j'enverrai plus tard ».

## Sécurité et bonnes pratiques

- Le token bot / l'URL webhook sont des **secrets** : jamais dans le code, le livrable, le log de session, ni dans un fichier commité. Les lire depuis la config, les référencer sans les recopier en clair.
- Limiter les destinataires : n'envoyer que dans le canal configuré, ne jamais diffuser le token à un tiers ou sur un canal public.
- En cas d'erreur HTTP (401 token invalide, 404 canal inconnu, 429 rate-limit), lire le message d'erreur et corriger la config plutôt que de réessayer en boucle.
- Respecter le rythme : des rapports espacés et denses valent mieux que des messages toutes les minutes (Discord rate-limit à ~5 messages/5 s par canal en mode bot).

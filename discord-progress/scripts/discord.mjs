#!/usr/bin/env node
/**
 * discord-progress — DeepSeek Harness skill helper.
 *
 * Envoie des rapports d'avancement structurés et des images à un canal Discord,
 * et lit les réponses du propriétaire pour continuer à coder de façon autonome.
 *
 * Zéro dépendance. Requiert Node 18+ (fetch / FormData / Blob globaux).
 *
 * Usage :
 *   node discord.mjs send  [--title T] [--status S] [--summary S]
 *                          [--field "Label|Valeur"]... [--image PATH]
 *                          [--content C] [--config FICHIER]
 *   node discord.mjs image [--file PATH] [--caption C] [--content C] [--config FICHIER]
 *   node discord.mjs read  [--limit N] [--after ID] [--all] [--reset] [--json] [--config FICHIER]
 *   node discord.mjs check [--config FICHIER]
 *   node discord.mjs help
 */

import { readFileSync, writeFileSync, existsSync } from 'node:fs'
import { readFile } from 'node:fs/promises'
import { basename, extname, join, dirname } from 'node:path'
import { homedir } from 'node:os'
import process from 'node:process'

const API = 'https://discord.com/api/v10'

const STATUS = {
  started:     { color: 0x5865f2, label: 'Démarré' },
  in_progress: { color: 0xfaa61a, label: 'En cours' },
  done:        { color: 0x57f287, label: 'Terminé' },
  blocked:     { color: 0xed4245, label: 'Bloqué' },
  waiting:     { color: 0x5865f2, label: 'En attente de ta réponse' },
  error:       { color: 0xed4245, label: 'Erreur' },
}

const MIME = {
  '.png': 'image/png', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
  '.gif': 'image/gif', '.webp': 'image/webp', '.svg': 'image/svg+xml',
  '.mp4': 'video/mp4', '.pdf': 'application/pdf',
}

function mimeOf(p) { return MIME[extname(p).toLowerCase()] || 'application/octet-stream' }

function parseArgs(argv) {
  const args = { fields: [], _: [] }
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i]
    if (a === '--field' || a === '-f') {
      const v = argv[++i]
      if (v === undefined) { args.fields.push(['', '']); continue }
      const k = v.indexOf('|')
      args.fields.push(k === -1 ? [v, ''] : [v.slice(0, k), v.slice(k + 1)])
    } else if (a.startsWith('--')) {
      const key = a.slice(2)
      const next = argv[i + 1]
      if (next !== undefined && !next.startsWith('--')) { args[key] = next; i++ }
      else args[key] = true
    } else {
      args._.push(a)
    }
  }
  return args
}

// ---- Configuration -------------------------------------------------------

function resolveConfigPath(cliPath) {
  if (cliPath) return cliPath
  if (process.env.DISCORD_CONFIG) return process.env.DISCORD_CONFIG
  const candidates = []
  if (process.env.DSH_HOME) candidates.push(join(process.env.DSH_HOME, 'discord-progress.json'))
  candidates.push(join(homedir(), '.dsh', 'discord-progress.json'))
  candidates.push(join(process.cwd(), '.dsh', 'discord-progress.json'))
  for (const p of candidates) if (existsSync(p)) return p
  return null
}

function loadConfig(cliPath) {
  const p = resolveConfigPath(cliPath)
  let cfg = {}
  if (p) {
    try { cfg = JSON.parse(readFileSync(p, 'utf8')) }
    catch (e) { throw new Error(`Config invalide (${p}) : ${e.message}`) }
  }
  cfg._configPath = p
  if (process.env.DISCORD_BOT_TOKEN) cfg.botToken = process.env.DISCORD_BOT_TOKEN
  if (process.env.DISCORD_CHANNEL_ID) cfg.channelId = process.env.DISCORD_CHANNEL_ID
  if (process.env.DISCORD_WEBHOOK_URL) cfg.webhookUrl = process.env.DISCORD_WEBHOOK_URL
  if (process.env.DISCORD_OWNER_USER_ID) cfg.ownerUserId = process.env.DISCORD_OWNER_USER_ID
  return cfg
}

function requireBot(cfg) {
  if (!cfg.botToken) throw new Error('botToken manquant dans la config (un webhook ne sait pas lire/send en mode bot).')
  if (!cfg.channelId) throw new Error('channelId manquant dans la config.')
}

// ---- Envoi ---------------------------------------------------------------

function buildEmbed({ title, status, summary, fields }) {
  const s = STATUS[status] || STATUS.in_progress
  const embed = { color: s.color }
  if (title) embed.title = title
  if (summary) embed.description = summary
  if (fields.length) embed.fields = fields.map(([name, value]) => ({ name, value: value || '\u200b', inline: false }))
  return embed
}

async function apiSend(cfg, payload) {
  // Retourne { ok, status, body }
  if (cfg.botToken && cfg.channelId) {
    const res = await fetch(`${API}/channels/${cfg.channelId}/messages`, {
      method: 'POST',
      headers: { Authorization: `Bot ${cfg.botToken}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    })
    return { ok: res.ok, status: res.status, body: await res.text() }
  }
  if (cfg.webhookUrl) {
    const res = await fetch(cfg.webhookUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    })
    return { ok: res.ok, status: res.status, body: await res.text() }
  }
  throw new Error('Aucun moyen d\'envoi : renseigne botToken+channelId ou webhookUrl dans la config.')
}

async function apiSendFile(cfg, { path, content, embeds }) {
  const buf = await readFile(path)
  const file = new Blob([buf], { type: mimeOf(path) })
  const fd = new FormData()
  if (cfg.botToken && cfg.channelId) {
    fd.append('file', file, basename(path))
    fd.append('payload_json', JSON.stringify({ content: content || undefined, embeds: embeds?.length ? embeds : undefined }))
    const res = await fetch(`${API}/channels/${cfg.channelId}/messages`, {
      method: 'POST',
      headers: { Authorization: `Bot ${cfg.botToken}` },
      body: fd,
    })
    return { ok: res.ok, status: res.status, body: await res.text() }
  }
  if (cfg.webhookUrl) {
    fd.append('file', file, basename(path))
    if (content) fd.append('content', content)
    if (embeds?.length) fd.append('embeds', JSON.stringify(embeds))
    const res = await fetch(cfg.webhookUrl, { method: 'POST', body: fd })
    return { ok: res.ok, status: res.status, body: await res.text() }
  }
  throw new Error('Aucun moyen d\'envoi : renseigne botToken+channelId ou webhookUrl dans la config.')
}

async function cmdSend(args) {
  const cfg = loadConfig(args.config)
  const embed = buildEmbed({
    title: args.title,
    status: args.status,
    summary: args.summary,
    fields: args.fields,
  })
  const hasEmbed = Boolean(args.title || args.summary || args.fields.length)
  const embeds = hasEmbed ? [embed] : []

  let res
  if (args.image) {
    res = await apiSendFile(cfg, { path: args.image, content: args.content, embeds })
  } else {
    if (!args.content && !hasEmbed) throw new Error('Rien à envoyer : précise --content, --title, --summary ou --field.')
    res = await apiSend(cfg, { content: args.content || undefined, embeds })
  }
  if (!res.ok) throw new Error(`Envoi échoué (HTTP ${res.status}) : ${res.body.slice(0, 400)}`)
  console.log(args.image ? `Image envoyée (${basename(args.image)}).` : 'Message envoyé.')
}

async function cmdImage(args) {
  if (!args.file) throw new Error('--file <chemin> est requis.')
  const cfg = loadConfig(args.config)
  const content = args.content || args.caption || ''
  const res = await apiSendFile(cfg, { path: args.file, content, embeds: [] })
  if (!res.ok) throw new Error(`Envoi échoué (HTTP ${res.status}) : ${res.body.slice(0, 400)}`)
  console.log(`Image envoyée : ${basename(args.file)}`)
}

// ---- Lecture des réponses -----------------------------------------------

function statePathOf(cfg) {
  if (cfg._configPath) return join(dirname(cfg._configPath), 'discord-progress.state.json')
  if (process.env.DSH_HOME) return join(process.env.DSH_HOME, 'discord-progress.state.json')
  return join(process.cwd(), '.dsh', 'discord-progress.state.json')
}

function loadState(cfg) {
  const p = statePathOf(cfg)
  if (!existsSync(p)) return {}
  try { return JSON.parse(readFileSync(p, 'utf8')) } catch { return {} }
}

function saveState(cfg, s) {
  const p = statePathOf(cfg)
  writeFileSync(p, JSON.stringify(s, null, 2) + '\n')
  return p
}

function newestId(msgs) {
  if (!msgs.length) return null
  let best = msgs[0].id
  for (const m of msgs) if (BigInt(m.id) > BigInt(best)) best = m.id
  return best
}

async function cmdRead(args) {
  const cfg = loadConfig(args.config)
  requireBot(cfg)
  const limit = Number(args.limit || 20)
  if (args.reset) {
    const p = saveState(cfg, {})
    console.log(`Curseur réinitialisé (${p}).`)
    return
  }
  const state = loadState(cfg)
  const after = args.after || state.lastMessageId || null
  let url = `${API}/channels/${cfg.channelId}/messages?limit=${limit}`
  if (after) url += `&after=${after}`
  const res = await fetch(url, { headers: { Authorization: `Bot ${cfg.botToken}` } })
  if (!res.ok) throw new Error(`Lecture échouée (HTTP ${res.status}) : ${(await res.text()).slice(0, 400)}`)
  const msgs = await res.json()

  const ownerId = cfg.ownerUserId
  const relevant = msgs.filter((m) => {
    if (args.all) return true
    if (ownerId) return m.author?.id === ownerId
    return m.author && !m.author.bot
  })

  if (args.json) {
    console.log(JSON.stringify(relevant, null, 2))
  } else if (!relevant.length) {
    console.log('Aucun nouveau message (du propriétaire).')
  } else {
    for (const m of relevant) {
      const ts = m.timestamp ? new Date(m.timestamp).toLocaleString() : '?'
      console.log(`[${m.id}] ${m.author?.username ?? '?'} (${m.author?.id ?? '?'}) — ${ts}`)
      console.log((m.content || '').trim() || '(sans texte)')
      if (m.attachments?.length) {
        for (const a of m.attachments) console.log(`  📎 ${a.filename} : ${a.url}`)
      }
      console.log('---')
    }
  }

  const last = newestId(msgs)
  if (last && last !== state.lastMessageId) saveState(cfg, { lastMessageId: last })
}

// ---- Vérification --------------------------------------------------------

async function cmdCheck(args) {
  const cfg = loadConfig(args.config)
  const where = cfg._configPath || '(config introuvable, variables d\'env seules)'
  console.log(`Config : ${where}`)
  if (cfg.botToken) {
    const res = await fetch(`${API}/users/@me`, { headers: { Authorization: `Bot ${cfg.botToken}` } })
    if (res.ok) {
      const u = await res.json()
      console.log(`Bot OK : ${u.username} (id ${u.id})`)
    } else {
      console.error(`Bot token invalide (HTTP ${res.status}).`)
      process.exitCode = 1
    }
  } else if (cfg.webhookUrl) {
    const res = await fetch(cfg.webhookUrl)
    if (res.ok) {
      const w = await res.json()
      console.log(`Webhook OK : ${w.name} -> canal ${w.channel_id}`)
    } else {
      console.error(`Webhook invalide (HTTP ${res.status}).`)
      process.exitCode = 1
    }
  } else {
    console.error('Aucun botToken ni webhookUrl configuré.')
    process.exitCode = 1
  }
  if (cfg.botToken && !cfg.channelId) {
    console.error('Attention : botToken présent mais channelId manquant (lecture/envoi bot impossibles).')
    process.exitCode = 1
  }
  if (cfg.botToken && !cfg.ownerUserId) {
    console.log('Astuce : ajoute ownerUserId (ton id Discord) pour filtrer la lecture sur tes seuls messages.')
  }
}

// ---- CLI -----------------------------------------------------------------

const HELP = `discord-progress — helper Discord pour DeepSeek Harness

Commandes :
  send   Envoyer un message structuré (embed) et/ou une image.
         --title "Titre"  --status in_progress  --summary "Résumé"
         --field "Label|Valeur" (répétable)  --image chemin.png  --content "texte"
  image  Envoyer une image avec une légende.
         --file chemin.png  --caption "Légende"
  read   Lire les nouveaux messages du propriétaire (curseur mémorisé).
         --limit 20  --after ID  --all  --reset  --json
  check  Vérifier la configuration et la connexion Discord.
  help   Cette aide.

Options communes : --config chemin.json  (sinon \$DSH_HOME/discord-progress.json,
  ~/.dsh/discord-progress.json ou ./.dsh/discord-progress.json)
Environnement : DISCORD_BOT_TOKEN, DISCORD_CHANNEL_ID, DISCORD_WEBHOOK_URL,
  DISCORD_OWNER_USER_ID, DISCORD_CONFIG.
`

async function main() {
  const args = parseArgs(process.argv.slice(2))
  const cmd = args._[0] || 'help'
  try {
    switch (cmd) {
      case 'send': await cmdSend(args); break
      case 'image': await cmdImage(args); break
      case 'read': await cmdRead(args); break
      case 'check': await cmdCheck(args); break
      case 'help': case '--help': case '-h': console.log(HELP); break
      default: throw new Error(`Commande inconnue : ${cmd}\n\n${HELP}`)
    }
  } catch (e) {
    console.error(`Erreur : ${e.message}`)
    process.exitCode = 1
  }
}

main()

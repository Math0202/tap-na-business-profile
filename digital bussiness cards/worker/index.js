/**
 * tap-na Worker — API + SPA on tapnam.com
 * Legacy hosts (www / cards.* / redirct.link) redirect to https://tapnam.com
 * Database: Supabase Postgres (PostgREST via service_role)
 */

import {
  runContactEnrichment,
  serializeContactRow,
  downloadToMedia,
  probeWebSearch,
  maybeFinalizeStaleEnrichment,
  enrichOwnerProfile
} from './contact_enrichment.js'
import { parseCardImage } from './card_scan.js'
import {
  importBrandKit,
  serializeBrandKit,
  effectiveTheme
} from './brand_kit.js'
import {
  migrateCompaniesFromContacts,
  upsertCompany,
  cacheCompanyLogoFromApi,
  normalizeDomain,
  displayLogoUrl
} from './companies.js'
import { handleEventApi, ensureAppShareSlug } from './event_hub.js'
import { handleLeadChatApi } from './lead_chat.js'

const SLUG_ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'
const TABLE_ORIGIN = 'https://tapnam.com'
const PERSONAL_ORIGIN = 'https://tapnam.com'
const CANONICAL_ORIGIN = 'https://tapnam.com'
const APP_PUBLIC_ORIGIN = 'https://app.tapnam.com'
const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization'
}

function brandOriginsFromRequestOrigin(_requestOrigin = TABLE_ORIGIN) {
  return { table: TABLE_ORIGIN, personal: PERSONAL_ORIGIN }
}

function publicOriginForKind(_kind, _requestOrigin = TABLE_ORIGIN) {
  return CANONICAL_ORIGIN
}

function cardPageUrl(slug, kind, requestOrigin) {
  const origin = publicOriginForKind(kind, requestOrigin)
  return `${origin}/c/${encodeURIComponent(slug)}`
}

function json(data, status = 200, extra = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS, ...extra }
  })
}

function whatsappFromPhone(phone) {
  const digits = String(phone || '').replace(/[^\d]/g, '')
  return digits ? `https://wa.me/${digits}` : ''
}

function bad(message, status = 400) {
  return json({ ok: false, error: message }, status)
}

function uid(prefix = 'id') {
  return `${prefix}_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`
}

function randomSlug(len = 6) {
  const bytes = crypto.getRandomValues(new Uint8Array(len))
  let out = ''
  for (let i = 0; i < len; i++) out += SLUG_ALPHABET[bytes[i] % SLUG_ALPHABET.length]
  return out
}


function requestGeo(request) {
  const cf = request.cf || {}
  return {
    country: String(cf.country || '').trim(),
    city: String(cf.city || '').trim(),
    region: String(cf.region || cf.regionCode || '').trim()
  }
}

async function recordCardActivity(
  env,
  request,
  { slug, channel = 'nfc', action = 'open', dwellMs = null, sessionKey = '' } = {}
) {
  const code = String(slug || '').trim()
  if (!code) return null
  const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(code)}&deleted=eq.false&select=id,profile_id`)
  const card = cards?.[0]
  if (!card) return null
  const ua = request.headers.get('User-Agent') || ''
  const { device, browser } = parseUa(ua)
  const geo = requestGeo(request)
  const ch = channel === 'qr' ? 'qr' : channel === 'other' ? 'other' : 'nfc'
  const act = String(action || 'open').trim().slice(0, 64) || 'open'
  const openId = uid('open')
  const body = {
    id: openId,
    card_id: card.id,
    slug: code,
    channel: ch,
    action: act,
    user_agent: ua.slice(0, 400),
    device_type: device,
    browser,
    ip_country: geo.country,
    ip_city: geo.city,
    ip_region: geo.region,
    session_key: String(sessionKey || '').trim().slice(0, 80)
  }
  if (dwellMs != null && Number.isFinite(Number(dwellMs))) {
    body.dwell_ms = Math.max(0, Math.min(Math.round(Number(dwellMs)), 24 * 60 * 60 * 1000))
  }
  await sb(env, 'card_opens', {
    method: 'POST',
    body,
    prefer: 'return=minimal'
  })
  return {
    openId,
    channel: ch,
    action: act,
    device,
    browser,
    ...geo,
    profileId: card.profile_id || '',
    dwellMs: body.dwell_ms ?? null,
    sessionKey: body.session_key || ''
  }
}

function parseUa(ua = '') {
  const s = String(ua)
  let device = 'desktop'
  if (/iPad|Tablet/i.test(s)) device = 'tablet'
  else if (/Mobi|Android|iPhone/i.test(s)) device = 'phone'
  let browser = 'other'
  if (/Edg\//i.test(s)) browser = 'edge'
  else if (/Chrome\//i.test(s) && !/Edg\//i.test(s)) browser = 'chrome'
  else if (/Safari\//i.test(s) && !/Chrome\//i.test(s)) browser = 'safari'
  else if (/Firefox\//i.test(s)) browser = 'firefox'
  return { device, browser }
}

async function readJson(request) {
  try { return await request.json() } catch { return null }
}

function sbHeaders(env, extra = {}) {
  const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
  return {
    apikey: key,
    Authorization: `Bearer ${key}`,
    'Content-Type': 'application/json',
    ...extra
  }
}

function sbUrl(env, path) {
  return `${env.SUPABASE_URL}/rest/v1/${path}`
}

function sanitizeErrorContext(value, depth = 0) {
  if (value == null) return value
  if (depth > 4) return '[truncated]'
  if (typeof value === 'string') return value.length > 2000 ? value.slice(0, 2000) + '…' : value
  if (typeof value !== 'object') return value
  if (Array.isArray(value)) return value.slice(0, 40).map((item) => sanitizeErrorContext(item, depth + 1))
  const out = {}
  const secretRe = /pass(word)?|secret|token|authorization|apikey|api_key|service_role|refresh/i
  for (const [key, val] of Object.entries(value)) {
    if (secretRe.test(String(key))) {
      out[key] = '[redacted]'
      continue
    }
    out[key] = sanitizeErrorContext(val, depth + 1)
  }
  return out
}

async function logAppError(env, {
  source = 'worker',
  message = '',
  stack = '',
  path = '',
  method = '',
  status = null,
  context = null,
  actor = null
} = {}) {
  const safeMessage = String(message || 'Unknown error').slice(0, 4000)
  const safeStack = String(stack || '').slice(0, 8000)
  console.log('app error', source, safeMessage)
  try {
    if (!env?.SUPABASE_URL || !env?.SUPABASE_SERVICE_ROLE_KEY) return
    const headers = sbHeaders(env)
    headers.Prefer = 'return=minimal'
    const body = {
      id: uid('err'),
      occurred_at: new Date().toISOString(),
      source: String(source || 'worker').slice(0, 80),
      message: safeMessage,
      stack: safeStack,
      request_path: String(path || '').slice(0, 500),
      request_method: String(method || '').slice(0, 16),
      http_status: status == null || status === '' ? null : Number(status) || null,
      context: context && typeof context === 'object' ? sanitizeErrorContext(context) : {},
      actor_user_id: String(actor?.id || ''),
      actor_email: String(actor?.email || ''),
      actor_role: String(actor?.role || '')
    }
    const res = await fetch(sbUrl(env, 'app_error_log'), {
      method: 'POST',
      headers,
      body: JSON.stringify(body)
    })
    if (!res.ok) {
      const t = await res.text().catch(() => '')
      console.log('app error log persist failed', res.status, String(t || '').slice(0, 200))
    }
  } catch (err) {
    console.log('app error log persist failed', err?.message || err)
  }
}

function mapErrorLogRow(row = {}) {
  return {
    id: row.id,
    occurredAt: row.occurred_at || '',
    source: row.source || '',
    message: row.message || '',
    stack: row.stack || '',
    requestPath: row.request_path || '',
    requestMethod: row.request_method || '',
    httpStatus: row.http_status == null ? null : Number(row.http_status),
    context: row.context && typeof row.context === 'object' ? row.context : {},
    actorUserId: row.actor_user_id || '',
    actorEmail: row.actor_email || '',
    actorRole: row.actor_role || ''
  }
}

async function sb(env, path, { method = 'GET', body, prefer, skipErrorLog = false } = {}) {
  const headers = sbHeaders(env)
  if (prefer) headers.Prefer = prefer
  const res = await fetch(sbUrl(env, path), {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined
  })
  const text = await res.text()
  let data = null
  try { data = text ? JSON.parse(text) : null } catch { data = text }
  if (!res.ok) {
    const msg = data?.message || data?.error_description || data?.hint || text || `HTTP ${res.status}`
    const err = new Error(msg)
    err.status = res.status
    err.supabasePath = String(path || '').split('?')[0]
    if (!skipErrorLog) {
      await logAppError(env, {
        source: 'supabase',
        message: msg,
        stack: err.stack || '',
        path: err.supabasePath,
        method,
        status: res.status,
        context: {
          query: path.includes('?') ? String(path).slice(String(path).indexOf('?') + 1, String(path).indexOf('?') + 501) : '',
          details: data?.details || data?.code || null
        }
      })
      err._logged = true
    }
    throw err
  }
  return data
}


/** PostgREST/Supabase caps rows per request (~1000). Page with limit+offset. */
async function sbPaged(env, basePath, { pageSize = 1000, maxRows = 20000, skipErrorLog = false } = {}) {
  const size = Math.min(1000, Math.max(1, Number(pageSize) || 1000))
  const cap = Math.max(size, Number(maxRows) || 20000)
  const out = []
  let offset = 0
  while (offset < cap) {
    const sep = String(basePath).includes('?') ? '&' : '?'
    const path = String(basePath) + sep + 'limit=' + size + '&offset=' + offset
    const rows = await sb(env, path, { skipErrorLog })
    const batch = Array.isArray(rows) ? rows : []
    out.push(...batch)
    if (batch.length < size) break
    offset += size
  }
  return out
}

function parseAnalyticsDays(request, fallback = 30) {
  try {
    const url = new URL(request.url)
    const raw = Number(url.searchParams.get('days') || fallback)
    if (!Number.isFinite(raw)) return fallback
    return Math.min(90, Math.max(7, Math.round(raw)))
  } catch {
    return fallback
  }
}

function analyticsSinceIso(days) {
  const d = new Date()
  d.setUTCHours(0, 0, 0, 0)
  d.setUTCDate(d.getUTCDate() - (Number(days) || 30) + 1)
  return d.toISOString()
}

/** Flexible analytics window: presets (days), all-time, or custom from/to. */
function parseAnalyticsRange(request, fallbackDays = 30) {
  try {
    const url = new URL(request.url)
    const range = String(url.searchParams.get('range') || '').trim().toLowerCase()
    const fromRaw = String(url.searchParams.get('from') || '').trim()
    const toRaw = String(url.searchParams.get('to') || '').trim()
    const granRaw = String(url.searchParams.get('granularity') || 'day')
      .trim()
      .toLowerCase()
    const granularity = ['year', 'month', 'week', 'day'].includes(granRaw) ? granRaw : 'day'

    if (range === 'all') {
      return { mode: 'all', days: null, since: null, until: null, granularity }
    }

    if (fromRaw || toRaw || range === 'custom') {
      let since = null
      let until = null
      if (fromRaw) {
        const d = new Date(fromRaw.includes('T') ? fromRaw : `${fromRaw}T00:00:00.000Z`)
        if (!Number.isNaN(d.getTime())) since = d.toISOString()
      }
      if (toRaw) {
        const d = new Date(toRaw.includes('T') ? toRaw : `${toRaw}T23:59:59.999Z`)
        if (!Number.isNaN(d.getTime())) until = d.toISOString()
      }
      return { mode: 'custom', days: null, since, until, granularity }
    }

    const days = parseAnalyticsDays(request, fallbackDays)
    return {
      mode: 'days',
      days,
      since: analyticsSinceIso(days),
      until: null,
      granularity
    }
  } catch {
    return {
      mode: 'days',
      days: fallbackDays,
      since: analyticsSinceIso(fallbackDays),
      until: null,
      granularity: 'day'
    }
  }
}

function timeRangeQuery(field, since, until) {
  const parts = []
  if (since) parts.push(`${field}=gte.${encodeURIComponent(since)}`)
  if (until) parts.push(`${field}=lte.${encodeURIComponent(until)}`)
  return parts.join('&')
}

function dayKeyUtc(iso) {
  try {
    return new Date(iso).toISOString().slice(0, 10)
  } catch {
    return ''
  }
}

function countMapEntries(map, { limit = 12, labelUnknown = 'Unknown' } = {}) {
  return Object.entries(map)
    .map(([name, count]) => ({
      name: !name || name === 'unknown' ? labelUnknown : name,
      count
    }))
    .sort((a, b) => b.count - a.count)
    .slice(0, limit)
}

/** Demo profile used for product walkthroughs — omit from aggregate dashboards only. */
const ANALYTICS_EXCLUDED_PROFILE_IDS = ['prof_8f38952cf8e54ef9']

const USAGE_TIME_ZONE = 'Africa/Windhoek'
const USAGE_WEEKDAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']

function zonedWeekdayHour(iso) {
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return null
  try {
    const parts = new Intl.DateTimeFormat('en-US', {
      timeZone: USAGE_TIME_ZONE,
      weekday: 'long',
      hour: '2-digit',
      hourCycle: 'h23'
    }).formatToParts(d)
    const weekday = parts.find((p) => p.type === 'weekday')?.value || ''
    const hour = Number(parts.find((p) => p.type === 'hour')?.value)
    if (!weekday || !Number.isFinite(hour) || hour < 0 || hour > 23) return null
    return { weekday, hour }
  } catch {
    return null
  }
}

function peakCountEntry(rows) {
  let best = null
  for (const row of rows || []) {
    const count = Number(row?.count) || 0
    if (!best || count > best.count) best = { ...row, count }
  }
  return best && best.count > 0 ? best : null
}

async function loadAnalyticsExclusion(env) {
  const ids = new Set(ANALYTICS_EXCLUDED_PROFILE_IDS)
  const slugs = new Set()
  if (!ids.size) return { ids, slugs }
  try {
    const filter = [...ids].map((id) => `profile_id.eq.${encodeURIComponent(id)}`).join(',')
    const cards = await sb(env, `cards?or=(${filter})&select=slug,profile_id`, { skipErrorLog: true })
    for (const card of cards || []) {
      if (card?.slug) slugs.add(card.slug)
    }
  } catch {
    /* exclusion still drops the profile id even if slug lookup fails */
  }
  return { ids, slugs }
}

function parseAdminSource(request) {
  try {
    const raw = String(new URL(request.url).searchParams.get('source') || 'all')
      .trim()
      .toLowerCase()
    if (raw === 'web' || raw === 'app') return raw
    return 'all'
  } catch {
    return 'all'
  }
}

function countByProfile(rows) {
  const map = {}
  for (const row of rows || []) {
    const id = String(row?.profile_id || '').trim()
    if (!id) continue
    map[id] = (map[id] || 0) + 1
  }
  return map
}

function normalizeSignupSource(value, profileId = '') {
  const raw = String(value || '').trim().toLowerCase()
  if (raw === 'web' || raw === 'app' || raw === 'event') return raw
  return String(profileId || '').startsWith('prf_') ? 'app' : 'web'
}

function classifyProfileSources({
  hasCard = false,
  signupSource = '',
  profileId = '',
  contactCount = 0,
  noteCount = 0,
  activityCount = 0,
  attendeeCount = 0
} = {}) {
  const origin = normalizeSignupSource(signupSource, profileId)
  const usesApp = !!(
    origin === 'app' ||
    origin === 'event' ||
    Number(contactCount) ||
    Number(noteCount) ||
    Number(activityCount) ||
    Number(attendeeCount)
  )
  return {
    web: origin === 'web' || !!hasCard,
    app: usesApp,
    signupSource: origin,
    hasCard: !!hasCard,
    usesApp
  }
}

function matchesAdminSource(sources, source) {
  if (source === 'web') return !!sources?.web
  if (source === 'app') return !!sources?.app
  return true
}

function sourcesForProfile(profile, cardsByProfile, appIndex) {
  const id = profile?.id
  return classifyProfileSources({
    hasCard: !!(cardsByProfile?.[id] || []).length,
    signupSource: profile?.signup_source,
    profileId: id,
    contactCount: appIndex?.createdContactCounts?.[id] || 0,
    noteCount: appIndex?.noteCounts?.[id] || 0,
    activityCount: appIndex?.activityCounts?.[id] || 0,
    attendeeCount: appIndex?.attendeeCounts?.[id] || 0
  })
}

async function logMobileActivity(env, profileId, action, detail = '', extra = {}) {
  try {
    await sb(env, 'app_activity', {
      method: 'POST',
      prefer: 'return=minimal',
      body: {
        id: uid('aact'),
        profile_id: profileId || null,
        action,
        detail: String(detail || '').slice(0, 500),
        channel: String(extra.channel || '').slice(0, 32),
        slug: String(extra.slug || '').slice(0, 80)
      }
    })
  } catch {
    /* non-fatal */
  }
}

async function resolveExchangeOwner(env, slug) {
  const code = String(slug || '').trim()
  if (!code) return { error: 'Card or profile ID is required', status: 400 }
  if (code.length === 6) {
    const cards = await sb(
      env,
      `cards?slug=eq.${encodeURIComponent(code)}&deleted=eq.false&select=*&limit=1`
    )
    const card = cards?.[0]
    const claimUrl = `${CANONICAL_ORIGIN}/c/${encodeURIComponent(code)}`
    if (!card) return { error: 'Card not found', status: 404 }
    const status = String(card.status || '').toLowerCase()
    if (status !== 'linked' || !card.profile_id) {
      return { handoff: 'claim', url: claimUrl }
    }
    const profiles = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(card.profile_id)}&deleted=eq.false&select=*&limit=1`
    )
    const profile = profiles?.[0]
    if (!profile || profile.disabled || profile.is_claimed === false) {
      return { handoff: status === 'disabled' || profile?.disabled ? 'disabled' : 'claim', url: claimUrl }
    }
    return { profile, channelHint: 'nfc' }
  }
  const profiles = await sb(
    env,
    `profiles?app_share_slug=eq.${encodeURIComponent(code)}&deleted=eq.false&select=*&limit=1`
  )
  const profile = profiles?.[0]
  if (!profile || profile.disabled) return { error: 'Profile not found', status: 404 }
  return { profile, channelHint: 'qr' }
}

async function upsertExchangeLead(env, ownerId, peer, leadSource) {
  const existing = await sb(
    env,
    `app_contacts?profile_id=eq.${encodeURIComponent(ownerId)}&peer_profile_id=eq.${encodeURIComponent(peer.id)}&select=*,companies(*)&limit=1`
  )
  if (existing?.[0]) return serializeContactRow(existing[0], env)
  const id = uid('lead')
  const name = String(peer.name || peer.company || 'Lead').trim() || 'Lead'
  const company = String(peer.company || '').trim()
  await sb(env, 'app_contacts', {
    method: 'POST',
    prefer: 'return=minimal',
    body: {
      id,
      profile_id: ownerId,
      peer_profile_id: peer.id,
      lead_source: leadSource,
      name,
      phone: String(peer.phone || '').trim(),
      email: String(peer.email || '').trim(),
      company,
      title: String(peer.title || '').trim(),
      about: String(peer.bio || '').trim(),
      location: String(peer.address || '').trim(),
      website: String(peer.website || '').trim(),
      country: 'NA',
      photo_url: String(peer.avatar || '').trim(),
      logo_url: String(peer.logo || '').trim(),
      status: 'confirmed',
      enrichment_stage: '',
      enrichment: {},
      error: '',
      updated_at: new Date().toISOString()
    }
  })
  const rows = await sb(
    env,
    `app_contacts?id=eq.${encodeURIComponent(id)}&select=*,companies(*)&limit=1`
  )
  return serializeContactRow(rows?.[0] || { id, profile_id: ownerId, name, company }, env)
}

async function logMobileLogin(env, profileId) {
  const id = String(profileId || '').trim()
  if (!id) return
  try {
    const since = new Date(Date.now() - 30 * 60 * 1000).toISOString()
    const recent = await sb(
      env,
      `app_activity?profile_id=eq.${encodeURIComponent(id)}&action=eq.login&created_at=gte.${encodeURIComponent(since)}&select=id&limit=1`,
      { skipErrorLog: true }
    )
    if (recent?.length) return
  } catch {
    /* still record login */
  }
  await logMobileActivity(env, id, 'login', 'app')
}

async function loadAppAdminIndex(env) {
  const empty = {
    contacts: [],
    notes: [],
    activity: [],
    attendees: [],
    contactCounts: {},
    createdContactCounts: {},
    noteCounts: {},
    activityCounts: {},
    attendeeCounts: {}
  }
  try {
    const [contacts, notes, activity, attendees] = await Promise.all([
      sbPaged(env, 'app_contacts?select=id,profile_id,name,title,status,lead_source,peer_profile_id,created_at,updated_at&order=updated_at.desc', {
        skipErrorLog: true
      }),
      sbPaged(env, 'app_voice_notes?select=id,profile_id,title,status,created_at,updated_at&order=created_at.desc', {
        skipErrorLog: true
      }),
      sbPaged(env, 'app_activity?select=id,profile_id,action,detail,channel,slug,created_at&order=created_at.desc', {
        skipErrorLog: true
      }),
      sbPaged(env, 'event_attendees?select=id,profile_id&profile_id=not.is.null', {
        skipErrorLog: true
      })
    ])
    const createdContacts = (contacts || []).filter(
      (row) => String(row.lead_source || 'manual') !== 'inbound_exchange'
    )
    const ownActivity = (activity || []).filter((row) => {
      const action = String(row.action || '')
      return action !== 'open' && action !== 'exchange_in'
    })
    return {
      contacts: contacts || [],
      notes: notes || [],
      activity: activity || [],
      attendees: attendees || [],
      contactCounts: countByProfile(contacts),
      createdContactCounts: countByProfile(createdContacts),
      noteCounts: countByProfile(notes),
      activityCounts: countByProfile(ownActivity),
      attendeeCounts: countByProfile(attendees)
    }
  } catch {
    return empty
  }
}

function mapAppActivityRows(rows, slugByProfile = {}) {
  return (rows || []).map((row) => ({
    id: row.id,
    slug: row.slug || slugByProfile[row.profile_id] || '',
    channel: row.channel || 'app',
    action: row.action || 'app',
    device: '',
    browser: '',
    country: '',
    city: '',
    region: '',
    userAgent: '',
    dwellMs: null,
    sessionKey: '',
    at: row.created_at,
    source: 'app',
    profileId: row.profile_id || '',
    detail: row.detail || ''
  }))
}

function laterIso(a, b) {
  if (!a) return b || null
  if (!b) return a
  return String(b) > String(a) ? b : a
}

function buildActivityAnalytics(rows = []) {
  const byChannelAll = {}
  const byChannelOpens = {}
  const byDevice = {}
  const byBrowser = {}
  const byCountry = {}
  const byCity = {}
  const byAction = {}
  const bySlug = {}
  const byDay = {}
  const byHour = Array.from({ length: 24 }, () => 0)

  let opens = 0
  let clicks = 0
  let shares = 0

  for (const raw of rows) {
    const action = String(raw.action || 'open')
    const channel = String(raw.channel || 'other')
    const device = String(raw.device || raw.device_type || 'unknown') || 'unknown'
    const browser = String(raw.browser || 'unknown') || 'unknown'
    const country = String(raw.country || raw.ip_country || 'unknown') || 'unknown'
    const city = String(raw.city || raw.ip_city || 'unknown') || 'unknown'
    const slug = String(raw.slug || 'unknown') || 'unknown'
    const at = raw.at || raw.opened_at

    const isOpen = action === 'open'
    const isShare = action.startsWith('share')
    const isClick = action.startsWith('click')

    if (isOpen) opens += 1
    else if (isShare) shares += 1
    else if (isClick) clicks += 1

    byChannelAll[channel] = (byChannelAll[channel] || 0) + 1
    if (isOpen) byChannelOpens[channel] = (byChannelOpens[channel] || 0) + 1
    byDevice[device] = (byDevice[device] || 0) + 1
    byBrowser[browser] = (byBrowser[browser] || 0) + 1
    byCountry[country] = (byCountry[country] || 0) + 1
    byCity[city] = (byCity[city] || 0) + 1
    byAction[action] = (byAction[action] || 0) + 1
    bySlug[slug] = (bySlug[slug] || 0) + 1

    const dk = dayKeyUtc(at)
    if (dk) {
      if (!byDay[dk]) byDay[dk] = { date: dk, opens: 0, clicks: 0, shares: 0, total: 0 }
      byDay[dk].total += 1
      if (isOpen) byDay[dk].opens += 1
      else if (isClick) byDay[dk].clicks += 1
      else if (isShare) byDay[dk].shares += 1
    }

    try {
      const zoned = zonedWeekdayHour(at)
      if (zoned && isOpen) byHour[zoned.hour] += 1
    } catch {
      /* ignore */
    }
  }

  const total = rows.length
  const seriesByDay = Object.values(byDay).sort((a, b) => a.date.localeCompare(b.date))
  const byHourRows = byHour.map((count, hour) => ({ hour, count }))

  return {
    totals: { total, opens, clicks, shares },
    funnel: {
      opens,
      clicks,
      shares,
      clickRate: opens ? Math.round((clicks / opens) * 1000) / 10 : 0,
      shareRate: opens ? Math.round((shares / opens) * 1000) / 10 : 0
    },
    series: {
      byDay: seriesByDay,
      byHour: byHourRows,
      peakHour: peakCountEntry(byHourRows)
    },
    byChannel: countMapEntries(byChannelAll),
    byChannelOpens: countMapEntries(byChannelOpens),
    byDevice: countMapEntries(byDevice),
    byBrowser: countMapEntries(byBrowser),
    byCountry: countMapEntries(byCountry),
    byCity: countMapEntries(byCity),
    byAction: countMapEntries(byAction, { limit: 20 }),
    bySlug: countMapEntries(bySlug, { limit: 20 }),
    byKind: [
      { name: 'Opens', count: opens },
      { name: 'Clicks', count: clicks },
      { name: 'Shares', count: shares }
    ].filter((r) => r.count > 0)
  }
}

function mapOpenRows(opens) {
  return (opens || []).map((o) => ({
    id: o.id,
    slug: o.slug || '',
    channel: o.channel || 'other',
    action: o.action || 'open',
    device: o.device_type || '',
    browser: o.browser || '',
    country: o.ip_country || '',
    city: o.ip_city || '',
    region: o.ip_region || '',
    userAgent: o.user_agent || '',
    dwellMs: o.dwell_ms == null ? null : Number(o.dwell_ms),
    sessionKey: o.session_key || '',
    at: o.opened_at
  }))
}

function percentile(sorted, p) {
  if (!sorted.length) return 0
  const idx = Math.min(sorted.length - 1, Math.max(0, Math.ceil((p / 100) * sorted.length) - 1))
  return sorted[idx]
}

const USAGE_BUTTON_LABELS = {
  phone: 'Number',
  work_cell: 'Work cell',
  email: 'Email',
  whatsapp: 'WhatsApp',
  linkedin: 'LinkedIn',
  youtube: 'YouTube',
  x: 'X',
  facebook: 'Facebook',
  instagram: 'Instagram',
  tiktok: 'TikTok',
  website: 'Website',
  menu: 'Menu',
  review: 'Google review',
  checkin: 'Events check-in',
  feedback: 'Feedback',
  download_qr: 'Download QR',
  share_open: 'Share / QR button',
  save_contact: 'Save contact',
  play_video: 'Play video',
  copy_link: 'Copy link',
  book_meeting: 'Book a meeting',
  connect: 'Connect',
  catalog: 'Catalog',
  finance: 'Vehicle finance',
  finance_calculate: 'Finance calculate',
  insurance: 'Insurance',
  insurance_quote: 'Insurance quote',
  save_profile_app: 'Save profile app'
}

const INSURANCE_QUOTE_EMAIL = 'auckmund@gmail.com'
const INSURANCE_PROFILE_IDS = new Set(['prof_8f38952cf8e54ef9'])
const INSURANCE_ASSET_BASE = 'https://tapnam.com'
const MSTI_SITE = 'https://momentumshortterminsurance.com.na'
const INSURANCE_CATEGORY_LABELS = {
  personal: 'Personal',
  business: 'Business',
  specialised: 'Specialised',
  agriculture: 'Agriculture',
  smart: 'smART'
}
const INSURANCE_PRODUCTS = {
  five_star_plus: {
    label: 'Momentum Five Star Plus',
    category: 'personal',
    logo: '/msti/Five-Star-Plus-Primary.png',
    url: `${MSTI_SITE}/five-star-plus/`
  },
  woman: {
    label: 'Woman',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Hand-Bag.png',
    url: `${MSTI_SITE}/five-star-plus-variations/#women`
  },
  fifty_five_plus: {
    label: '55 Plus',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Elderly.png',
    url: `${MSTI_SITE}/five-star-plus-variations/#55plus`
  },
  professional: {
    label: 'Professional',
    category: 'personal',
    logo: '/msti/MSTI-Icon-User.png',
    url: `${MSTI_SITE}/five-star-plus-variations/#professional`
  },
  petmed: {
    label: 'PetMed',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Pet.png',
    url: `${MSTI_SITE}/five-star-plus-add-on/#petmed`
  },
  deposit_assist: {
    label: 'Deposit Assist',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Deposit-Assist.png',
    url: `${MSTI_SITE}/five-star-plus-add-on/#deposit-assist`
  },
  mechanical_breakdown: {
    label: 'Mechanical Breakdown',
    category: 'personal',
    logo: '/msti/MSTI-Icon-Car.png',
    url: `${MSTI_SITE}/five-star-plus-add-on/#mechanical-breakdown`
  },
  optimum: {
    label: 'Momentum Optimum',
    category: 'personal',
    logo: '/msti/Optimum.png',
    url: `${MSTI_SITE}/momentum-optimum/`
  },
  multitrade: {
    label: 'Momentum MultiTrade',
    category: 'business',
    logo: '/msti/multi-trade.png',
    url: `${MSTI_SITE}/business/#multitrade`
  },
  accicare: {
    label: 'Momentum AcciCare',
    category: 'specialised',
    logo: '/msti/accicare-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/accicare/`
  },
  asset_all_risk: {
    label: 'Momentum Asset All Risk',
    category: 'specialised',
    logo: '/msti/assets-all-risk-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/specialised/`
  },
  engineering: {
    label: 'Momentum Engineering',
    category: 'specialised',
    logo: '/msti/engineering-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/specialised/`
  },
  guarantees: {
    label: 'Momentum Guarantees',
    category: 'specialised',
    logo: '/msti/guarantees-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/specialised/`
  },
  marine: {
    label: 'Momentum Marine',
    category: 'specialised',
    logo: '/msti/marine-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/marine/`
  },
  specialist_liabilities: {
    label: 'Momentum Specialist Liabilities',
    category: 'specialised',
    logo: '/msti/specialist-liabilities-white.png',
    logoOnDark: true,
    url: `${MSTI_SITE}/specialist-liabilities/`
  },
  multifarm: {
    label: 'Momentum MultiFarm',
    category: 'agriculture',
    logo: '/msti/multi-farm.png',
    url: `${MSTI_SITE}/agriculture/#multifarm`
  },
  smart: {
    label: 'Momentum smART',
    category: 'smart',
    logo: '/msti/MSTI-smART-Slogan-Colour.png',
    url: `${MSTI_SITE}/smart/`
  }
}

function insuranceQuoteAllowed(profileId) {
  return INSURANCE_PROFILE_IDS.has(String(profileId || '').trim())
}

function usageButtonKeyFromAction(action) {
  const a = String(action || '').trim().toLowerCase()
  if (!a || a === 'open' || a === 'dwell') return ''
  if (a === 'share:open') return 'share_open'
  if (a.startsWith('share:')) return `share_${a.slice(6).replace(/[^a-z0-9_-]/g, '_') || 'channel'}`
  if (a.startsWith('click:')) return a.slice(6).replace(/[^a-z0-9_-]/g, '_') || 'link'
  if (a.startsWith('open:')) return a.slice(5).replace(/[^a-z0-9_-]/g, '_') || 'page'
  return ''
}

function usageButtonLabel(key) {
  if (USAGE_BUTTON_LABELS[key]) return USAGE_BUTTON_LABELS[key]
  if (String(key).startsWith('share_')) {
    const ch = String(key).slice(6).replace(/_/g, ' ')
    return ch ? `Share · ${ch}` : 'Share channel'
  }
  return String(key || 'Button').replace(/_/g, ' ')
}

function profileHasFilled(value) {
  return String(value || '').trim().length > 0
}

function presentButtonsForProfile(row) {
  const cardType = row.card_type === 'table' ? 'table' : 'personal'
  const keys = new Set(['save_contact', 'share_open', 'copy_link', 'download_qr'])
  if (profileHasFilled(row.phone)) keys.add('phone')
  if (profileHasFilled(row.work_cell)) keys.add('work_cell')
  if (profileHasFilled(row.email)) keys.add('email')
  if (profileHasFilled(row.whatsapp) || profileHasFilled(row.phone)) keys.add('whatsapp')
  if (profileHasFilled(row.linkedin)) keys.add('linkedin')
  if (profileHasFilled(row.youtube)) keys.add('youtube')
  if (profileHasFilled(row.x)) keys.add('x')
  if (profileHasFilled(row.facebook)) keys.add('facebook')
  if (profileHasFilled(row.instagram)) keys.add('instagram')
  if (profileHasFilled(row.tiktok)) keys.add('tiktok')
  if (profileHasFilled(row.website)) keys.add('website')
  if (profileHasFilled(row.video)) keys.add('play_video')
  if (row.show_booking !== false) keys.add('book_meeting')
  if (cardType === 'personal' && profileHasFilled(row.phone)) keys.add('connect')
  if (cardType === 'table') {
    if (
      profileHasFilled(row.menu_url) ||
      profileHasFilled(row.menu_pdf) ||
      (Array.isArray(row.menu_images) && row.menu_images.length)
    ) {
      keys.add('menu')
    }
    if (profileHasFilled(row.google_review)) keys.add('review')
    if (row.show_checkin) keys.add('checkin')
    if (row.show_feedback) keys.add('feedback')
  }
  const catalog = normalizeCatalogItems(row.catalog_items).filter((x) => x.active !== false)
  if (catalog.length) keys.add('catalog')
  const finance = normalizeVehicleFinance(row.vehicle_finance)
  if (finance.enabled) {
    keys.add('finance')
    keys.add('finance_calculate')
  }
  if (insuranceQuoteAllowed(row.id)) {
    keys.add('insurance')
    keys.add('insurance_quote')
  }
  return [...keys]
}

function buildAdminUsagePayload({
  profiles = [],
  cards = [],
  activities = [],
  meetings = [],
  carts = []
} = {}) {
  const slugToProfile = {}
  for (const c of cards || []) {
    if (!c?.slug || !c.profile_id || c.deleted === true) continue
    slugToProfile[c.slug] = c.profile_id
  }

  const clickMapByProfile = {}
  const visitsByProfile = {}
  const globalClicks = {}
  let totalButtonClicks = 0
  const weekdayCounts = {
    Monday: 0,
    Tuesday: 0,
    Wednesday: 0,
    Thursday: 0,
    Friday: 0,
    Saturday: 0,
    Sunday: 0
  }
  const hourCounts = Array.from({ length: 24 }, () => 0)

  for (const a of activities || []) {
    const pid = slugToProfile[a.slug]
    if (!pid) continue
    const zoned = zonedWeekdayHour(a.at)
    if (zoned) {
      if (weekdayCounts[zoned.weekday] != null) weekdayCounts[zoned.weekday] += 1
      hourCounts[zoned.hour] += 1
    }
    if (a.action === 'open') {
      visitsByProfile[pid] = (visitsByProfile[pid] || 0) + 1
      continue
    }
    const key = usageButtonKeyFromAction(a.action)
    if (!key) continue
    if (!clickMapByProfile[pid]) clickMapByProfile[pid] = {}
    clickMapByProfile[pid][key] = (clickMapByProfile[pid][key] || 0) + 1
    globalClicks[key] = (globalClicks[key] || 0) + 1
    totalButtonClicks += 1
  }

  const meetingsByProfile = {}
  for (const m of meetings || []) {
    const pid = m.profile_id
    if (!pid) continue
    meetingsByProfile[pid] = (meetingsByProfile[pid] || 0) + 1
  }

  const cartsByProfile = {}
  for (const c of carts || []) {
    const pid = c.profile_id
    if (!pid || c.deleted === true) continue
    cartsByProfile[pid] = (cartsByProfile[pid] || 0) + 1
  }

  let withCatalog = 0
  let withoutCatalog = 0
  let financeEnabled = 0
  let catalogVisits = 0
  let financeVisits = 0
  let financeCalculates = 0
  const profileRows = []

  for (const p of profiles || []) {
    const present = presentButtonsForProfile(p)
    const clicks = clickMapByProfile[p.id] || {}
    for (const key of Object.keys(clicks)) {
      if (!present.includes(key)) present.push(key)
    }
    const buttons = present
      .map((key) => ({
        key,
        label: usageButtonLabel(key),
        clicks: clicks[key] || 0
      }))
      .sort((a, b) => b.clicks - a.clicks || a.label.localeCompare(b.label))

    const catalogItems = normalizeCatalogItems(p.catalog_items).filter((x) => x.active !== false)
    const hasCatalog = catalogItems.length > 0
    if (hasCatalog) withCatalog += 1
    else withoutCatalog += 1

    const finance = normalizeVehicleFinance(p.vehicle_finance)
    const financeOn = finance.enabled === true
    if (financeOn) financeEnabled += 1

    const catVisits = clicks.catalog || 0
    const finVisits = clicks.finance || 0
    const finCalc = clicks.finance_calculate || 0
    catalogVisits += catVisits
    financeVisits += finVisits
    financeCalculates += finCalc

    profileRows.push({
      id: p.id,
      name: p.name || p.company || 'Untitled',
      cardType: p.card_type === 'table' ? 'table' : 'personal',
      visits: visitsByProfile[p.id] || 0,
      hasCatalog,
      catalogItemCount: catalogItems.length,
      catalogVisits: catVisits,
      catalogCarts: cartsByProfile[p.id] || 0,
      meetingsBooked: meetingsByProfile[p.id] || 0,
      financeEnabled: financeOn,
      financeVisits: finVisits,
      financeCalculates: finCalc,
      buttons,
      unusedCount: buttons.filter((b) => b.clicks === 0).length,
      clickedCount: buttons.filter((b) => b.clicks > 0).length
    })
  }

  profileRows.sort((a, b) => b.visits - a.visits || a.name.localeCompare(b.name))

  const buttonTotals = Object.entries(globalClicks)
    .map(([key, clicks]) => ({ key, label: usageButtonLabel(key), clicks }))
    .sort((a, b) => b.clicks - a.clicks || a.label.localeCompare(b.label))

  const meetingsBooked = (meetings || []).length
  const profilesWithMeetings = Object.keys(meetingsByProfile).length
  const totalProfiles = profileRows.length
  const catalogRatio =
    totalProfiles > 0 ? Math.round((withCatalog / totalProfiles) * 1000) / 10 : 0
  const byWeekday = USAGE_WEEKDAYS.map((name) => ({ name, count: weekdayCounts[name] || 0 }))
  const byHour = hourCounts.map((count, hour) => ({ hour, count }))

  return {
    kpis: {
      totalButtonClicks,
      withCatalog,
      withoutCatalog,
      catalogRatio,
      catalogVisits,
      catalogCarts: (carts || []).filter((c) => c.deleted !== true).length,
      meetingsBooked,
      profilesWithMeetings,
      financeEnabled,
      financeVisits,
      financeCalculates
    },
    buttonTotals,
    byWeekday,
    byHour,
    peakWeekday: peakCountEntry(byWeekday),
    peakHour: peakCountEntry(byHour),
    catalog: {
      withCatalog,
      withoutCatalog,
      ratio: catalogRatio,
      visits: catalogVisits,
      carts: (carts || []).filter((c) => c.deleted !== true).length
    },
    meetings: {
      booked: meetingsBooked,
      profilesWithBookings: profilesWithMeetings
    },
    finance: {
      enabledProfiles: financeEnabled,
      visits: financeVisits,
      calculates: financeCalculates
    },
    profiles: profileRows
  }
}

function buildJourneyAnalytics(activities = [], { logins = 0, errors = 0 } = {}) {
  const opens = activities.filter((r) => r.action === 'open')
  const opensNfc = opens.filter((r) => r.channel === 'nfc').length
  const opensQr = opens.filter((r) => r.channel === 'qr').length
  const opensWeb = opens.filter((r) => r.channel !== 'nfc' && r.channel !== 'qr').length

  const saveContacts = activities.filter((r) => r.action === 'click:save_contact').length
  const saveContactFails = activities.filter((r) => r.action === 'friction:save_contact').length
  const shareOpens = activities.filter((r) => r.action === 'share:open').length
  const shareChannels = activities.filter(
    (r) => r.action.startsWith('share:') && r.action !== 'share:open'
  ).length
  const engages = activities.filter(
    (r) =>
      r.action.startsWith('click:') ||
      r.action.startsWith('share:') ||
      r.action === 'dwell'
  ).length
  const engageUniqueSessions = new Set(
    activities
      .filter(
        (r) =>
          r.sessionKey &&
          (r.action.startsWith('click:') ||
            r.action.startsWith('share:') ||
            (r.action === 'dwell' && Number(r.dwellMs || 0) >= 3000))
      )
      .map((r) => r.sessionKey)
  ).size

  const dwells = activities
    .filter((r) => r.action === 'dwell' && Number.isFinite(Number(r.dwellMs)))
    .map((r) => Number(r.dwellMs))
    .sort((a, b) => a - b)
  const bounceDwells = dwells.filter((ms) => ms < 3000).length
  const avgDwell = dwells.length
    ? Math.round(dwells.reduce((a, b) => a + b, 0) / dwells.length)
    : 0
  const p50Dwell = percentile(dwells, 50)
  const p95Dwell = percentile(dwells, 95)

  const friction = activities.filter((r) => r.action.startsWith('friction:')).length
  const openCount = opens.length

  function funnel(steps) {
    return steps.map((step, i) => {
      const prev = i === 0 ? step.count : steps[i - 1].count
      const rate = prev ? Math.round((step.count / prev) * 1000) / 10 : 0
      const dropOff = prev ? Math.round(((prev - step.count) / prev) * 1000) / 10 : 0
      return { ...step, rateFromPrev: rate, dropOffPct: Math.max(0, dropOff) }
    })
  }

  const engageAfterOpen = Math.max(engageUniqueSessions, Math.min(engages, openCount))

  return {
    dwell: {
      samples: dwells.length,
      avgMs: avgDwell,
      p50Ms: p50Dwell,
      p95Ms: p95Dwell,
      bounceCount: bounceDwells,
      bounceRate: dwells.length ? Math.round((bounceDwells / dwells.length) * 1000) / 10 : 0
    },
    journeys: [
      {
        id: 'nfc_engage',
        title: 'NFC open → engage',
        channel: 'nfc',
        steps: funnel([
          { id: 'open', label: 'NFC open', count: opensNfc },
          {
            id: 'engage',
            label: 'Engage',
            count: opensNfc ? Math.min(engageAfterOpen, opensNfc) : 0
          }
        ])
      },
      {
        id: 'qr_engage',
        title: 'QR open → engage',
        channel: 'qr',
        steps: funnel([
          { id: 'open', label: 'QR open', count: opensQr },
          {
            id: 'engage',
            label: 'Engage',
            count: opensQr ? Math.min(engageAfterOpen, opensQr) : 0
          }
        ])
      },
      {
        id: 'web_engage',
        title: 'Web open → engage',
        channel: 'other',
        steps: funnel([
          { id: 'open', label: 'Web open', count: opensWeb },
          {
            id: 'engage',
            label: 'Engage',
            count: opensWeb ? Math.min(engageAfterOpen, opensWeb) : 0
          }
        ])
      },
      {
        id: 'save_contact',
        title: 'Save Contact',
        steps: funnel([
          { id: 'open', label: 'Open', count: openCount },
          { id: 'save', label: 'Save Contact', count: saveContacts },
          {
            id: 'ok',
            label: 'No friction',
            count: Math.max(0, saveContacts - saveContactFails)
          }
        ])
      },
      {
        id: 'share',
        title: 'Share path',
        steps: funnel([
          { id: 'open', label: 'Open', count: openCount },
          { id: 'share_open', label: 'Share open', count: shareOpens },
          { id: 'share_channel', label: 'Shared', count: shareChannels }
        ])
      },
      {
        id: 'login',
        title: 'Owner login',
        steps: funnel([
          { id: 'attempt', label: 'Login activity', count: Math.max(logins, errors) },
          { id: 'session', label: 'Session created', count: logins }
        ])
      },
      {
        id: 'friction',
        title: 'Friction / hangups',
        steps: funnel([
          { id: 'open', label: 'Opens', count: openCount },
          { id: 'errors', label: 'Errors + friction', count: errors + friction }
        ])
      }
    ]
  }
}

async function uniqueSlug(env) {
  for (let i = 0; i < 12; i++) {
    const slug = randomSlug(6)
    const rows = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=id`)
    if (!rows?.length) return slug
  }
  throw new Error('Could not allocate slug')
}

async function ensureProfileStub(env, profileId, venueName = '') {
  await sb(env, 'profiles', {
    method: 'POST',
    body: {
      id: profileId,
      card_type: 'table',
      name: venueName || 'Venue',
      company: venueName || '',
      signup_source: 'web'
    },
    prefer: 'resolution=ignore-duplicates,return=minimal'
  })
}

function isRealtimeKitAppUuid(value) {
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(String(value || '').trim())
}

function realtimeKitErrorMessage(data, text, status) {
  const details = data?.error?.details
  const detailText = Array.isArray(details)
    ? details
        .map((item) => item?.message || item?.field)
        .filter(Boolean)
        .join('; ')
    : ''
  const msg =
    data?.error?.message ||
    data?.errors?.[0]?.message ||
    detailText ||
    (typeof data?.error === 'string' ? data.error : '') ||
    (typeof data?.raw === 'string' ? data.raw : '')
  const trimmed = String(msg || '').trim()
  if (trimmed && trimmed !== String(status)) return trimmed
  if (text && !String(text).startsWith('{') && String(text).trim() !== String(status)) return String(text).trim()
  return `RealtimeKit request failed (${status})`
}

function realtimeKitPayload(data) {
  if (data == null) return data
  if (Array.isArray(data)) return data
  return data.result || data.data || data.app || data
}

async function realtimeKitAccountFetch(env, method, path, body) {
  const account = String(env.CLOUDFLARE_ACCOUNT_ID || '').trim()
  const token = String(env.CLOUDFLARE_API_TOKEN || env.REALTIMEKIT_API_TOKEN || '').trim()
  if (!account || !token) {
    const missing = [!account ? 'CLOUDFLARE_ACCOUNT_ID' : '', !token ? 'REALTIMEKIT_API_TOKEN' : '']
      .filter(Boolean)
      .join(', ')
    const err = new Error(`RealtimeKit is not configured (missing ${missing})`)
    err.status = 503
    throw err
  }
  const url = `https://api.cloudflare.com/client/v4/accounts/${account}/realtime/kit${path}`
  const headers = { Authorization: `Bearer ${token}` }
  const payload = body === undefined ? undefined : JSON.stringify(body)
  if (payload !== undefined) headers['Content-Type'] = 'application/json'
  const res = await fetch(url, { method, headers, body: payload })
  const text = await res.text()
  let data = null
  try {
    data = text ? JSON.parse(text) : null
  } catch {
    data = { raw: text }
  }
  if (!res.ok || data?.success === false) {
    const err = new Error(realtimeKitErrorMessage(data, text, res.status))
    err.status = res.status || 400
    throw err
  }
  return realtimeKitPayload(data)
}

async function resolveRealtimeKitAppId(env) {
  if (env.__realtimeKitAppId) return env.__realtimeKitAppId
  const configured = String(env.REALTIMEKIT_APP_ID || '').trim()
  if (isRealtimeKitAppUuid(configured)) {
    env.__realtimeKitAppId = configured
    return configured
  }
  const listed = await realtimeKitAccountFetch(env, 'GET', '/apps')
  const apps = Array.isArray(listed) ? listed : listed?.data || []
  const match = apps.find(
    (app) => String(app?.id || '') === configured || String(app?.name || '') === configured
  )
  const picked = String((match || apps[0])?.id || '').trim()
  if (isRealtimeKitAppUuid(picked)) {
    env.__realtimeKitAppId = picked
    return picked
  }
  const created = await realtimeKitAccountFetch(env, 'POST', '/apps', { name: 'tap-na-notes' })
  const createdId = String(created?.id || created?.app?.id || '').trim()
  if (!isRealtimeKitAppUuid(createdId)) {
    const err = new Error(
      'REALTIMEKIT_APP_ID must be the RealtimeKit app UUID from Cloudflare Realtime, not an organization number.'
    )
    err.status = 400
    throw err
  }
  env.__realtimeKitAppId = createdId
  return createdId
}

async function resolveRealtimeKitPreset(env, appId) {
  const wanted = String(env.REALTIMEKIT_PRESET_NAME || 'group_call_host').trim() || 'group_call_host'
  try {
    const listed = await realtimeKitAccountFetch(env, 'GET', `/${appId}/presets`)
    const presets = Array.isArray(listed) ? listed : listed?.data || []
    const names = presets.map((item) => item?.name || item?.preset_name).filter(Boolean)
    if (names.includes(wanted)) return wanted
    if (names.includes('group_call_host')) return 'group_call_host'
    if (names[0]) return names[0]
  } catch (_) {}
  return wanted
}

async function realtimeKitRequest(env, method, path, body) {
  const appId = await resolveRealtimeKitAppId(env)
  return realtimeKitAccountFetch(env, method, `/${appId}${path}`, body)
}

function bytesToBase64(bytes) {
  let binary = ''
  const size = 0x8000
  for (let i = 0; i < bytes.length; i += size) {
    binary += String.fromCharCode(...bytes.subarray(i, i + size))
  }
  return btoa(binary)
}

async function transcribeStoredAudio(env, bytes) {
  if (!env.AI?.run) {
    const err = new Error('Transcription is not configured')
    err.status = 503
    throw err
  }
  const turbo = await env.AI.run('@cf/openai/whisper-large-v3-turbo', {
    audio: bytesToBase64(bytes)
  })
  const text = String(turbo?.text || '').trim()
  if (text) return text
  const err = new Error('No speech was detected in this recording')
  err.status = 422
  throw err
}

function noteContactNames(value) {
  if (Array.isArray(value)) {
    return value
      .map((item) => String(item || '').trim())
      .filter(Boolean)
      .slice(0, 12)
  }
  const raw = String(value || '').trim()
  if (!raw) return []
  try {
    const parsed = JSON.parse(raw)
    if (Array.isArray(parsed)) return noteContactNames(parsed)
  } catch (_) {}
  return raw
    .split(/[,|\n]/)
    .map((item) => item.trim())
    .filter(Boolean)
    .slice(0, 12)
}

function parseNoteDraft(raw, fallbackTitle, sourceTranscript) {
  const text = String(raw || '').replace(/\r/g, '').trim()
  const titleLine = text.match(/^Title:\s*(.+)$/im)
  let title = String(titleLine?.[1] || '')
    .split('\n')[0]
    .trim()
    .replace(/^["']|["']$/g, '')
  const summaryBlock = text.match(/Summary:\s*([\s\S]*?)(?=\n\s*Insights:|\n\s*Transcript:|$)/i)
  let summary = String(summaryBlock?.[1] || '').trim()
  const insightBlock = text.match(/Insights:\s*([\s\S]*?)(?=\n\s*Transcript:|$)/i)
  let insights = insightBlock ? insightsFromSummary(insightBlock[1]) : []
  const transcriptBlock = text.match(/Transcript:\s*([\s\S]*)$/i)
  let transcript = String(transcriptBlock?.[1] || '').trim()
  if (!summary) {
    summary = text
      .replace(/^Title:.*$/gim, '')
      .replace(/\n\s*Insights:[\s\S]*$/i, '')
      .replace(/\n\s*Transcript:[\s\S]*$/i, '')
      .replace(/^Summary:\s*/i, '')
      .trim()
  }
  if (!usableNoteTitle(title)) title = titleFromSummary(summary || sourceTranscript, fallbackTitle)
  if (!summary) summary = sourceTranscript.length > 600 ? `${sourceTranscript.slice(0, 600).trim()}…` : sourceTranscript
  if (!insights.length) insights = insightsFromSummary(summary)
  if (!transcript) transcript = sourceTranscript
  return { title: title.slice(0, 80), summary, insights, transcript }
}

const NOTE_TEXT_MODEL = '@cf/meta/llama-4-scout-17b-16e-instruct'

function aiMessageText(result) {
  if (!result) return ''
  if (typeof result === 'string') return result.trim()
  const direct = result.response || result.result?.response
  if (typeof direct === 'string' && direct.trim()) return direct.trim()
  const content = result.choices?.[0]?.message?.content || result.result?.choices?.[0]?.message?.content
  if (typeof content === 'string') return content.trim()
  if (Array.isArray(content)) {
    return content
      .map((part) => (typeof part === 'string' ? part : part?.text || ''))
      .join('')
      .trim()
  }
  return ''
}

async function runNoteTextModel(env, messages, maxTokens) {
  const result = await env.AI.run(NOTE_TEXT_MODEL, {
    messages,
    max_tokens: maxTokens
  })
  return aiMessageText(result)
}

function usableNoteTitle(title) {
  const value = String(title || '')
    .replace(/\s+/g, ' ')
    .trim()
  if (!value) return false
  const lower = value.toLowerCase().replace(/[:.]+$/, '')
  if (lower === 'new note' || lower === 'summary' || lower === 'title' || lower === 'voice note') return false
  if (/^(here is|here's|here’s) a summary\b/.test(lower)) return false
  if (/^(i cannot|i can't|i can’t|unfortunately)\b/.test(lower)) return false
  if (/^no (information|input|speech|voice note)\b/.test(lower)) return false
  if (value.split(' ').length > 8) return false
  return true
}

function weakNoteSummary(summary, transcript) {
  const text = String(summary || '').trim()
  const spoken = String(transcript || '').trim()
  if (!text) return true
  if (spoken && text === spoken) return true
  if (/^(here is|here's|here’s) a summary\b/i.test(text)) return true
  if (/^(i cannot|i can't|i can’t|unfortunately)\b/i.test(text)) return true
  return false
}

async function labelSpeakers(env, transcript, contacts) {
  const source = String(transcript || '').trim()
  if (!source) return ''
  const names = noteContactNames(contacts)
  const people = names.length ? names.join(', ') : 'none'
  try {
    const labeled = await runNoteTextModel(
      env,
      [
        {
          role: 'system',
          content:
            'Rewrite the voice note as speaker lines only. Each line is "Name: sentence". Use a name from the people list when the words identify that person. Label every other speaker Person 1, Person 2, and so on, in the order they start speaking. Do not add a title or summary.'
        },
        { role: 'user', content: `People: ${people}\n\n${source.slice(0, 8000)}` }
      ],
      900
    )
    if (labeled) return labeled
  } catch (_) {}
  return source
}

async function summarizeStoredTranscript(env, transcript, fallbackTitle, contacts = []) {
  const text = String(transcript || '').trim()
  if (!text) {
    return {
      title: fallbackTitle,
      summary: 'No speech was detected in this recording.',
      insights: [],
      transcript: ''
    }
  }
  const names = noteContactNames(contacts)
  const people = names.length ? names.join(', ') : 'none'
  let drafted = ''
  try {
    drafted = await runNoteTextModel(
      env,
      [
        {
          role: 'system',
          content:
            'Reply in exactly this shape:\nTitle: <3 to 6 words>\nSummary:\n<plain text under 120 words>\nInsights:\n- <short line>\nTranscript:\n<one speaker per line as Name: sentence>\nUse a name from the people list when the words identify that person. Label every other speaker Person 1, Person 2, and so on. The title must describe the topic. Never use New note, Summary, or a sentence copied from these instructions.'
        },
        { role: 'user', content: `People: ${people}\n\n${text.slice(0, 8000)}` }
      ],
      900
    )
  } catch (_) {
    drafted = ''
  }
  const parsed = parseNoteDraft(drafted, fallbackTitle, text)
  if (!/^[^:\n]{1,40}:\s+\S/m.test(parsed.transcript)) {
    parsed.transcript = await labelSpeakers(env, parsed.transcript, names)
  }
  return parsed
}

async function finishStoredVoiceNote(env, { profileId, noteId, title, bytes, contacts = [] }) {
  const patch = async (body) => {
    await sb(env, `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}`, {
      method: 'PATCH',
      body: { ...body, updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
  }
  try {
    await patch({ status: 'transcribing' })
    const transcript = await transcribeStoredAudio(env, bytes)
    await patch({ status: 'summarizing' })
    const summary = await summarizeStoredTranscript(env, transcript, title, contacts)
    const ready = {
      status: 'ready',
      title: summary.title || title,
      transcript: summary.transcript || transcript,
      summary: summary.summary,
      insights: summary.insights,
      error: ''
    }
    if (!usableNoteTitle(ready.title)) {
      ready.title = titleFromSummary(ready.summary || ready.transcript, title)
    }
    await patch(ready)
    return ready
  } catch (err) {
    const failed = {
      status: 'error',
      title,
      transcript: '',
      summary: '',
      insights: [],
      error: String(err?.message || 'Could not transcribe this recording').slice(0, 500)
    }
    try {
      await patch(failed)
    } catch (_) {}
    return failed
  }
}

function insightsFromSummary(summary) {
  const text = String(summary || '').trim()
  if (!text) return []
  return text
    .split(/\n+|•|\u2022|(?<=[.!?])\s+/)
    .map((line) => line.replace(/^[-*]\s+/, '').trim())
    .filter((line) => line.length > 12)
    .slice(0, 6)
}

function serializeVoiceNote(row) {
  const storedTitle = String(row?.title || '').trim()
  const summary = String(row?.summary || '').trim()
  const transcript = String(row?.transcript || '').trim()
  const title = usableNoteTitle(storedTitle)
    ? storedTitle
    : titleFromSummary(summary || transcript, storedTitle || 'New note')
  return {
    noteId: row.id,
    id: row.id,
    status: row.status,
    title,
    transcript: row.transcript || '',
    summary,
    insights: Array.isArray(row.insights) ? row.insights : [],
    error: row.error || (row.status === 'error' ? row.summary : ''),
    meetingId: row.meeting_id || '',
    createdAt: row.created_at || '',
    updatedAt: row.updated_at || '',
    hasAudio: Boolean(String(row.audio_path || '').trim())
  }
}

function titleFromSummary(summary, fallback = 'New note') {
  const first = String(summary || '')
    .replace(/\s+/g, ' ')
    .trim()
    .split(' ')
    .filter(Boolean)
    .slice(0, 6)
    .join(' ')
    .replace(/[.,;:!?]+$/, '')
  if (usableNoteTitle(first)) return first
  return usableNoteTitle(fallback) ? fallback : 'New note'
}

function noteAgeMs(row) {
  const stamp = Date.parse(row?.updated_at || row?.created_at || '') || 0
  return stamp ? Date.now() - stamp : Number.POSITIVE_INFINITY
}

function noteRepairKind(row) {
  const status = String(row?.status || '')
  const age = noteAgeMs(row)
  if (['processing', 'transcribing', 'summarizing'].includes(status) && age > 3 * 60 * 1000) {
    return 'audio'
  }
  if (status !== 'ready' || age < 30 * 1000) return ''
  const transcript = String(row?.transcript || '').trim()
  if (!transcript) return ''
  if (!usableNoteTitle(row?.title) || weakNoteSummary(row?.summary, transcript)) return 'summary'
  return ''
}

async function downloadVoiceNoteAudio(env, audioPath) {
  const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
    .trim()
    .replace(/^["']|["']$/g, '')
  if (!serviceKey.startsWith('eyJ') || !audioPath) return null
  const audioRes = await fetch(`${env.SUPABASE_URL}/storage/v1/object/voice-notes/${audioPath}`, {
    headers: {
      apikey: serviceKey,
      Authorization: `Bearer ${serviceKey}`
    }
  })
  if (!audioRes.ok) return null
  return new Uint8Array(await audioRes.arrayBuffer())
}

async function repairVoiceNote(env, profileId, row) {
  const kind = noteRepairKind(row)
  if (!kind || !row?.id) return row
  const noteId = String(row.id)
  const claimed = await sb(
    env,
    `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}&select=*`,
    {
      method: 'PATCH',
      body: {
        status: kind === 'audio' ? 'transcribing' : row.status,
        updated_at: new Date().toISOString()
      },
      prefer: 'return=representation'
    }
  )
  const current = claimed?.[0] || row
  try {
    if (kind === 'summary') {
      const drafted = await summarizeStoredTranscript(env, current.transcript || '', current.title || 'New note')
      const title = usableNoteTitle(drafted.title)
        ? drafted.title
        : titleFromSummary(drafted.summary || current.transcript, current.title || 'New note')
      await sb(
        env,
        `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}`,
        {
          method: 'PATCH',
          body: {
            status: 'ready',
            title,
            summary: drafted.summary || current.summary || '',
            insights: drafted.insights || current.insights || [],
            transcript: drafted.transcript || current.transcript || '',
            error: '',
            updated_at: new Date().toISOString()
          },
          prefer: 'return=minimal'
        }
      )
    } else {
      const bytes = await downloadVoiceNoteAudio(env, String(current.audio_path || '').trim())
      if (!bytes?.length) {
        await sb(
          env,
          `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}`,
          {
            method: 'PATCH',
            body: {
              status: 'error',
              error: 'Recording audio is missing, so this note could not be transcribed.',
              updated_at: new Date().toISOString()
            },
            prefer: 'return=minimal'
          }
        )
      } else {
        await finishStoredVoiceNote(env, {
          profileId,
          noteId,
          title: current.title || 'New note',
          bytes
        })
      }
    }
  } catch (err) {
    try {
      await sb(
        env,
        `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}`,
        {
          method: 'PATCH',
          body: {
            status: kind === 'audio' ? 'error' : 'ready',
            error: kind === 'audio' ? String(err?.message || 'Could not transcribe this recording').slice(0, 500) : '',
            updated_at: new Date().toISOString()
          },
          prefer: 'return=minimal'
        }
      )
    } catch (_) {}
  }
  const next = await sb(
    env,
    `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profileId)}&select=*`
  )
  return next?.[0] || current
}

async function settleStaleVoiceNotes(env, profileId, rows) {
  const list = Array.isArray(rows) ? rows : []
  const next = []
  for (const row of list) {
    const status = String(row?.status || '')
    const stale = ['processing', 'transcribing', 'summarizing'].includes(status) && noteAgeMs(row) > 3 * 60 * 1000
    if (!stale || !row?.id) {
      next.push(row)
      continue
    }
    const transcript = String(row.transcript || '').trim()
    const patch = transcript
      ? { status: 'ready', error: '', updated_at: new Date().toISOString() }
      : {
          status: 'error',
          error: 'Transcription did not finish for this recording.',
          updated_at: new Date().toISOString()
        }
    try {
      await sb(
        env,
        `app_voice_notes?id=eq.${encodeURIComponent(row.id)}&profile_id=eq.${encodeURIComponent(profileId)}`,
        { method: 'PATCH', body: patch, prefer: 'return=minimal' }
      )
      next.push({ ...row, ...patch })
    } catch (_) {
      next.push(row)
    }
  }
  return next
}

async function ownedVoiceNoteOrMissing(env, profileId, noteId) {
  const rows = await sb(
    env,
    `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&select=id,profile_id`
  )
  const row = rows?.[0]
  if (row && row.profile_id !== profileId) return false
  return true
}

function transcriptTextFromPayload(payload) {
  if (!payload) return ''
  if (typeof payload === 'string') return payload
  if (Array.isArray(payload)) {
    return payload
      .map((row) => {
        const who = row?.peerData?.displayName || row?.name || ''
        const sentence = row?.sentence || row?.transcript || row?.text || ''
        return who ? `${who}: ${sentence}` : sentence
      })
      .filter(Boolean)
      .join('\n')
  }
  if (Array.isArray(payload.transcript)) return transcriptTextFromPayload(payload.transcript)
  return String(payload.transcript || payload.text || '')
}

async function deleteOwnAccount(env, profile) {
  const id = String(profile?.id || '').trim()
  if (!id) return
  const now = new Date().toISOString()
  const wipe = {
    name: 'Deleted account',
    title: '',
    company: '',
    phone: '',
    email: '',
    whatsapp: '',
    linkedin: '',
    youtube: '',
    x: '',
    instagram: '',
    tiktok: '',
    facebook: '',
    website: '',
    address: '',
    bio: '',
    avatar: '',
    logo: '',
    banner: '',
    video: '',
    login_email: null,
    login_phone: null,
    password_hash: null,
    work_cell: '',
    assistant_email: '',
    disabled: true,
    deleted: true,
    deleted_at: now,
    deleted_by: 'self',
    uses_crm: false,
    crm_provider: '',
    crm_other: '',
    updated_at: now
  }
  await sb(env, `profiles?id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: wipe,
    prefer: 'return=minimal'
  })
  await sb(env, `cards?profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false`, {
    method: 'PATCH',
    body: {
      contact_name: '',
      contact_company: '',
      contact_phone: '',
      contact_email: '',
      contact_title: '',
      contact_work_cell: ''
    },
    prefer: 'return=minimal'
  })
  await sb(env, `sessions?profile_id=eq.${encodeURIComponent(id)}`, {
    method: 'DELETE',
    prefer: 'return=minimal'
  })
  await sb(env, `app_contacts?profile_id=eq.${encodeURIComponent(id)}`, {
    method: 'DELETE',
    prefer: 'return=minimal'
  })
  await sb(env, `app_voice_notes?profile_id=eq.${encodeURIComponent(id)}`, {
    method: 'DELETE',
    prefer: 'return=minimal'
  })
  await sb(env, `meetings?profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false`, {
    method: 'PATCH',
    body: { deleted: true, deleted_at: now, deleted_by: 'self' },
    prefer: 'return=minimal'
  })
  await sb(env, `profile_connections?profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false`, {
    method: 'PATCH',
    body: { deleted: true, deleted_at: now, deleted_by: 'self' },
    prefer: 'return=minimal'
  })
}

function legalPageHtml(kind) {
  const pages = {
    privacy: {
      title: 'Privacy policy',
      body: `
        <p>Tap Na stores the account and card details you choose to share, including name, title, company, phone, email, photo, and links. The Android app also keeps a local copy of your profile, saved contacts, and voice notes so the card still works offline.</p>
        <p>We use this data to show your digital business card, exchange leads when a card is tapped or scanned, sync contacts and notes, and provide support. We do not sell personal data.</p>
        <p>Camera, microphone, contacts, NFC, and notifications are used only for scanning cards, recording notes, saving contacts, sharing by NFC, and showing your lock-screen QR.</p>
        <p>You can delete your account in the Tap Na app under Menu, then Delete account. You can also request deletion at <a href="/delete-account">tapnam.com/delete-account</a> or by emailing <a href="mailto:welcome@tapnam.com">welcome@tapnam.com</a>.</p>
        <p>Questions: <a href="mailto:welcome@tapnam.com">welcome@tapnam.com</a>.</p>`
    },
    terms: {
      title: 'Terms of use',
      body: `
        <p>Tap Na provides NFC and QR digital business cards. You are responsible for the contact details you publish and for using the service lawfully.</p>
        <p>Do not use Tap Na to collect other people’s data without a lawful reason. We may disable accounts that abuse the service.</p>
        <p>Contact <a href="mailto:welcome@tapnam.com">welcome@tapnam.com</a> for support.</p>`
    },
    delete: {
      title: 'Delete your Tap Na account',
      body: `
        <p>To delete your account and the personal data stored with it:</p>
        <ol>
          <li>Open the Tap Na Android app and sign in.</li>
          <li>Open the menu, tap Delete account, and confirm with biometrics or your device lock.</li>
        </ol>
        <p>If you cannot open the app, email <a href="mailto:welcome@tapnam.com?subject=Delete%20my%20Tap%20Na%20account">welcome@tapnam.com</a> from the address on the account and ask us to delete it. We will remove the profile, saved contacts, and notes tied to that account.</p>`
    }
  }
  const page = pages[kind] || pages.privacy
  return `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${page.title} · Tap Na</title>
  <style>
    body { font-family: Arial, sans-serif; background: #121212; color: #f4f1ea; margin: 0; }
    main { max-width: 720px; margin: 0 auto; padding: 32px 20px 48px; line-height: 1.55; }
    a { color: #5fdfc2; }
    h1 { font-size: 28px; }
  </style>
</head>
<body>
  <main>
    <p><a href="/">Tap Na</a></p>
    <h1>${page.title}</h1>
    ${page.body}
  </main>
</body>
</html>`
}

async function getSessionProfile(env, request) {
  const auth = request.headers.get('Authorization') || ''
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : ''
  if (!token) return null
  const sessions = await sb(
    env,
    `sessions?token=eq.${encodeURIComponent(token)}&expires_at=gt.${encodeURIComponent(new Date().toISOString())}&select=profile_id`
  )
  if (!sessions?.length) return null
  const profiles = await sb(
    env,
    `profiles?id=eq.${encodeURIComponent(sessions[0].profile_id)}&deleted=eq.false&select=*`
  )
  return profiles?.[0] || null
}

/* ——— Staff auth (Supabase Auth: admin + sales) ——— */

const DEFAULT_STAFF_ADMIN_EMAIL = 'admin@01'
const DEFAULT_STAFF_ADMIN_PASSWORD = 'Math@@0202'

function bearerToken(request) {
  const auth = request.headers.get('Authorization') || ''
  return auth.startsWith('Bearer ') ? auth.slice(7).trim() : ''
}

function normalizeStaffRole(role) {
  const r = String(role || '').trim().toLowerCase()
  if (r === 'admin' || r === 'manager' || r === 'sales') return r
  return ''
}

/** Admin + manager can see/manage all sales data (not agent-scoped). */
function isSalesElevated(staff) {
  return staff?.role === 'admin' || staff?.role === 'manager'
}

/** Agent row marked manager keeps full sales access even if the login was saved as sales. */
async function elevateSalesManager(env, claims) {
  if (!claims || claims.role === 'admin' || claims.role === 'manager') return claims
  try {
    const agentId = String(claims.agentId || '').trim()
    const userId = String(claims.id || '').trim()
    let row = null
    if (agentId) {
      const rows = await sb(
        env,
        'sales_agents?id=eq.' + encodeURIComponent(agentId) + '&select=id,access_role,deleted&limit=1'
      )
      row = rows?.[0] || null
    }
    if ((!row || row.deleted === true) && userId) {
      const rows = await sb(
        env,
        'sales_agents?auth_user_id=eq.' +
          encodeURIComponent(userId) +
          '&deleted=eq.false&select=id,access_role&limit=1'
      )
      row = rows?.[0] || null
    }
    if (row && row.deleted !== true && row.access_role === 'manager') {
      return { ...claims, role: 'manager', agentId: claims.agentId || row.id || '' }
    }
  } catch {
    /* keep the stored login role */
  }
  return claims
}

function staffClaimsFromUser(user) {
  const meta = user?.app_metadata || {}
  const role = normalizeStaffRole(meta.role)
  return {
    id: user?.id || '',
    email: user?.email || '',
    role,
    agentId: String(meta.agent_id || meta.agentId || ''),
    name: user?.user_metadata?.name || meta.name || ''
  }
}

async function authAdminFetch(env, path, { method = 'GET', body } = {}) {
  const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
  const res = await fetch(`${env.SUPABASE_URL}/auth/v1${path}`, {
    method,
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      'Content-Type': 'application/json'
    },
    body: body !== undefined ? JSON.stringify(body) : undefined
  })
  const text = await res.text()
  let data = null
  try {
    data = text ? JSON.parse(text) : null
  } catch {
    data = { message: text }
  }
  if (!res.ok) {
    const msg =
      data?.msg ||
      data?.error_description ||
      data?.message ||
      data?.error ||
      text ||
      `HTTP ${res.status}`
    const err = new Error(msg)
    err.status = res.status
    err.data = data
    await logAppError(env, {
      source: 'auth_admin',
      message: msg,
      stack: err.stack || '',
      path: String(path || '').split('?')[0],
      method,
      status: res.status,
      context: { kind: 'supabase_auth_admin' }
    })
    err._logged = true
    throw err
  }
  return data
}

async function ensureDefaultStaffAdmin(env) {
  const email = DEFAULT_STAFF_ADMIN_EMAIL
  let existing = null
  try {
    const listed = await authAdminFetch(env, '/admin/users?page=1&per_page=200')
    existing = (listed?.users || []).find(
      (u) => String(u.email || '').toLowerCase() === email.toLowerCase()
    )
  } catch {
    existing = null
  }

  if (existing?.id) {
    // Never reset an existing admin password on login. Rotation must stick.
    return existing
  }

  return authAdminFetch(env, '/admin/users', {
    method: 'POST',
    body: {
      email,
      password: DEFAULT_STAFF_ADMIN_PASSWORD,
      email_confirm: true,
      app_metadata: { role: 'admin' },
      user_metadata: { name: 'System Admin' }
    }
  })
}

async function getStaffFromRequest(env, request) {
  const token = bearerToken(request)
  if (!token) return null
  try {
    const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
    const res = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, {
      headers: {
        apikey: key,
        Authorization: `Bearer ${token}`
      }
    })
    if (!res.ok) return null
    const user = await res.json()
    const claims = await elevateSalesManager(env, staffClaimsFromUser(user))
    if (!claims.role) return null
    return { ...claims, accessToken: token, user }
  } catch {
    return null
  }
}

async function requireStaff(env, request, { roles = ['admin', 'manager', 'sales'] } = {}) {
  const staff = await getStaffFromRequest(env, request)
  if (!staff) return { error: bad('Staff login required', 401) }
  if (!roles.includes(staff.role)) return { error: bad('Forbidden', 403) }
  return { staff }
}

function staffSessionPayload(tokenData, user) {
  const claims = staffClaimsFromUser(user || tokenData?.user)
  return {
    ok: true,
    accessToken: tokenData.access_token,
    refreshToken: tokenData.refresh_token,
    expiresIn: tokenData.expires_in,
    expiresAt: tokenData.expires_at || null,
    tokenType: tokenData.token_type || 'bearer',
    user: claims
  }
}

const TWO_TIER_SHOP_PRODUCTS = {
  'black-card': {
    name: 'Business Tier',
    shop_label: 'Business Tier',
    default_price: 360,
    active: true,
    description:
      'Business Tier NFC card with an external NFC sticker tag. Mix with Executive (min 2 cards). Catalogue, CRM, calendar, and B&W logo.'
  },
  'black-card-front': {
    name: 'Executive Tier',
    shop_label: 'Executive Tier',
    default_price: 510,
    active: true,
    description:
      'Executive Tier NFC card with internal NFC. Mix with Business (min 2 cards). Team manager, personal assistant, and stand-in.'
  }
}

let shopTiersEnsured = false

async function ensureTwoTierShopCatalog(env) {
  if (shopTiersEnsured) return
  try {
    for (const [id, target] of Object.entries(TWO_TIER_SHOP_PRODUCTS)) {
      const rows = await sb(
        env,
        `sales_products?id=eq.${encodeURIComponent(id)}&select=id,name,default_price,active,shop_label,description`,
        { skipErrorLog: true }
      )
      const row = rows?.[0]
      if (!row) continue
      const price = Number(row.default_price) || 0
      const needs =
        row.name !== target.name ||
        price !== target.default_price ||
        row.active !== target.active ||
        String(row.shop_label || '') !== target.shop_label ||
        String(row.description || '') !== target.description
      if (!needs) continue
      await sb(env, `sales_products?id=eq.${encodeURIComponent(id)}`, {
        method: 'PATCH',
        body: {
          ...target,
          updated_at: new Date().toISOString()
        },
        prefer: 'return=minimal',
        skipErrorLog: true
      })
    }
    const blue = await sb(
      env,
      'sales_products?id=eq.blue-card&select=id,active',
      { skipErrorLog: true }
    )
    if (blue?.[0] && blue[0].active !== false) {
      await sb(env, 'sales_products?id=eq.blue-card', {
        method: 'PATCH',
        body: { active: false, updated_at: new Date().toISOString() },
        prefer: 'return=minimal',
        skipErrorLog: true
      })
    }
    shopTiersEnsured = true
  } catch {
    /* catalog still served from current rows */
  }
}

function mapSalesProductRow(row) {
  const images = Array.isArray(row?.images)
    ? row.images.filter((src) => typeof src === 'string' && src.trim())
    : []
  return withDeletedFields(
    {
      id: row.id,
      name: row.name || '',
      defaultPrice: Number(row.default_price) || 0,
      category: row.category === 'table' || row.category === 'personal' ? row.category : 'other',
      active: row.active !== false,
      description: row.description || '',
      images,
      video: row.video || '',
      label: row.shop_label || row.label || '',
      badge: row.shop_badge || row.badge || '',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function mapSalesProductPublic(row) {
  const mapped = mapSalesProductRow(row)
  const section = mapped.category === 'table' ? 'table-brochure' : 'business-cards'
  return {
    id: mapped.id,
    name: mapped.name,
    price: mapped.defaultPrice,
    desc: mapped.description,
    image: mapped.images[0] || '',
    images: mapped.images,
    video: mapped.video,
    alt: mapped.name,
    section,
    badge: mapped.badge || '',
    label: mapped.label || '',
    active: mapped.active,
    category: mapped.category
  }
}

function salesProductToDb(body, { isNew = false } = {}) {
  const categoryRaw = String(body?.category || '').trim()
  const category =
    categoryRaw === 'table' || categoryRaw === 'personal' || categoryRaw === 'other'
      ? categoryRaw
      : body?.section === 'table-brochure'
        ? 'table'
        : 'personal'
  const images = Array.isArray(body?.images)
    ? body.images.filter((src) => typeof src === 'string' && src.trim()).map((src) => src.trim())
    : body?.image
      ? [String(body.image).trim()]
      : []
  return {
    id: String(body?.id || '').trim() || uid('prod'),
    name: String(body?.name || '').trim(),
    default_price: Math.max(0, Number(body?.defaultPrice ?? body?.price) || 0),
    category,
    active: body?.active !== false,
    description: String(body?.description || body?.desc || '').trim(),
    images,
    video: String(body?.video || '').trim(),
    shop_label: String(body?.label || body?.shop_label || '').trim().slice(0, 80),
    shop_badge: String(body?.badge || body?.shop_badge || '').trim().slice(0, 40),
    ...(isNew ? { created_at: new Date().toISOString() } : {}),
    updated_at: new Date().toISOString()
  }
}

function mapSalesAgentRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      name: row.name || '',
      email: row.email || '',
      phone: row.phone || '',
      region: row.region || '',
      commissionRate: Number(row.commission_rate) || 0,
      active: row.active !== false,
      notes: row.notes || '',
      loginEmail: row.login_email || '',
      authUserId: row.auth_user_id || '',
      accessRole: row.access_role === 'manager' ? 'manager' : 'sales',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesAgentToDb(body, { isNew = false } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('agent') : '')
  return {
    id,
    name: String(body?.name || '').trim(),
    email: String(body?.email || '').trim().toLowerCase(),
    phone: String(body?.phone || '').trim(),
    region: String(body?.region || '').trim(),
    commission_rate: Math.max(0, Number(body?.commissionRate) || 0),
    active: body?.active !== false,
    notes: String(body?.notes || '').trim(),
    login_email: String(body?.loginEmail || body?.email || '').trim().toLowerCase(),
    auth_user_id: String(body?.authUserId || '').trim(),
    access_role: String(body?.accessRole || body?.access_role || 'sales').toLowerCase() === 'manager' ? 'manager' : 'sales',
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesOrderRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      agentId: row.agent_id || '',
      clientId: row.client_id || '',
      customerName: row.customer_name || '',
      customerPhone: row.customer_phone || '',
      customerEmail: row.customer_email || '',
      customerAddress: row.customer_address || '',
      productId: row.product_id || '',
      productName: row.product_name || '',
      quantity: Number(row.quantity) || 1,
      unitPrice: Number(row.unit_price) || 0,
      amount: Number(row.amount) || 0,
      discount: Number(row.discount) || 0,
      extraAmount: Number(row.extra_amount) || 0,
      extraDescription: row.extra_description || '',
      commission: Number(row.commission) || 0,
      commissionRate: Number(row.commission_rate) || 0,
      status: row.status || 'pending',
      paymentMethod: row.payment_method || 'eft',
      soldAt: row.sold_at || '',
      notes: row.notes || '',
      quoteId: row.quote_id || '',
      invoiceId: row.invoice_id || '',
      lines: Array.isArray(row.lines) ? row.lines : [],
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesOrderToDb(body, { isNew = false } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('sale') : '')
  const agentId = String(body?.agentId || '').trim() || null
  const productId = String(body?.productId || '').trim() || null
  const clientId = String(body?.clientId || '').trim() || null
  return {
    id,
    agent_id: agentId,
    client_id: clientId,
    customer_name: String(body?.customerName || '').trim(),
    customer_phone: String(body?.customerPhone || '').trim(),
    customer_email: String(body?.customerEmail || '').trim(),
    customer_address: String(body?.customerAddress || '').trim(),
    product_id: productId,
    product_name: String(body?.productName || '').trim(),
    quantity: Math.max(1, Number(body?.quantity) || 1),
    unit_price: Math.max(0, Number(body?.unitPrice) || 0),
    amount: Math.max(0, Number(body?.amount) || 0),
    discount: Math.max(0, Number(body?.discount) || 0),
    extra_amount: Math.max(0, Number(body?.extraAmount) || 0),
    extra_description: String(body?.extraDescription || '').trim().slice(0, 240),
    commission: Math.max(0, Number(body?.commission) || 0),
    commission_rate: Math.max(0, Number(body?.commissionRate) || 0),
    status: String(body?.status || 'pending'),
    payment_method: String(body?.paymentMethod || 'eft'),
    sold_at: body?.soldAt || new Date().toISOString(),
    notes: String(body?.notes || '').trim(),
    quote_id: String(body?.quoteId || '').trim(),
    invoice_id: String(body?.invoiceId || '').trim(),
    lines: Array.isArray(body?.lines) ? body.lines : [],
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesQuoteRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      quoteNumber: row.quote_number || '',
      agentId: row.agent_id || '',
      clientId: row.client_id || '',
      customerName: row.customer_name || '',
      customerPhone: row.customer_phone || '',
      customerEmail: row.customer_email || '',
      customerAddress: row.customer_address || '',
      productId: row.product_id || '',
      productName: row.product_name || '',
      quantity: Number(row.quantity) || 1,
      unitPrice: Number(row.unit_price) || 0,
      amount: Number(row.amount) || 0,
      discount: Number(row.discount) || 0,
      extraAmount: Number(row.extra_amount) || 0,
      extraDescription: row.extra_description || '',
      status: row.status || 'draft',
      validUntil: row.valid_until || '',
      notes: row.notes || '',
      saleId: row.sale_id || '',
      emailStatus: row.email_status || '',
      emailedAt: row.emailed_at || '',
      lines: Array.isArray(row.lines) ? row.lines : [],
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesQuoteToDb(body, { isNew = false } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('quote') : '')
  const agentId = String(body?.agentId || '').trim() || null
  const productId = String(body?.productId || '').trim() || null
  const clientId = String(body?.clientId || '').trim() || null
  return {
    id,
    quote_number: String(body?.quoteNumber || id).trim(),
    agent_id: agentId,
    client_id: clientId,
    customer_name: String(body?.customerName || '').trim(),
    customer_phone: String(body?.customerPhone || '').trim(),
    customer_email: String(body?.customerEmail || '').trim(),
    customer_address: String(body?.customerAddress || '').trim(),
    product_id: productId,
    product_name: String(body?.productName || '').trim(),
    quantity: Math.max(1, Number(body?.quantity) || 1),
    unit_price: Math.max(0, Number(body?.unitPrice) || 0),
    amount: Math.max(0, Number(body?.amount) || 0),
    discount: Math.max(0, Number(body?.discount) || 0),
    extra_amount: Math.max(0, Number(body?.extraAmount) || 0),
    extra_description: String(body?.extraDescription || '').trim().slice(0, 240),
    status: String(body?.status || 'draft'),
    valid_until: body?.validUntil || null,
    notes: String(body?.notes || '').trim(),
    sale_id: String(body?.saleId || '').trim(),
    email_status: String(body?.emailStatus || '').trim(),
    emailed_at: body?.emailedAt || null,
    lines: Array.isArray(body?.lines) ? body.lines : [],
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesInvoiceRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      invoiceNumber: row.invoice_number || '',
      saleId: row.sale_id || '',
      quoteId: row.quote_id || '',
      agentId: row.agent_id || '',
      clientId: row.client_id || '',
      customerName: row.customer_name || '',
      customerPhone: row.customer_phone || '',
      customerEmail: row.customer_email || '',
      customerAddress: row.customer_address || '',
      productId: row.product_id || '',
      productName: row.product_name || '',
      quantity: Number(row.quantity) || 1,
      unitPrice: Number(row.unit_price) || 0,
      amount: Number(row.amount) || 0,
      discount: Number(row.discount) || 0,
      extraAmount: Number(row.extra_amount) || 0,
      extraDescription: row.extra_description || '',
      paidAmount: Number(row.paid_amount) || 0,
      status: row.status || 'draft',
      paymentMethod: row.payment_method || 'eft',
      issuedAt: row.issued_at || '',
      sentAt: row.sent_at || '',
      emailStatus: row.email_status || '',
      emailId: row.email_id || '',
      notes: row.notes || '',
      lines: Array.isArray(row.lines) ? row.lines : [],
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesInvoiceToDb(body, { isNew = false } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('inv') : '')
  const agentId = String(body?.agentId || '').trim() || null
  const saleId = String(body?.saleId || '').trim() || null
  const productId = String(body?.productId || '').trim() || null
  const clientId = String(body?.clientId || '').trim() || null
  const amount = Math.max(0, Number(body?.amount) || 0)
  const status = String(body?.status || 'draft')
  let paidAmount = Math.max(0, Number(body?.paidAmount) || 0)
  if (status === 'paid' && paidAmount <= 0) paidAmount = amount
  if (paidAmount > amount) paidAmount = amount
  return {
    id,
    invoice_number: String(body?.invoiceNumber || id).trim(),
    sale_id: saleId,
    quote_id: String(body?.quoteId || '').trim(),
    agent_id: agentId,
    client_id: clientId,
    customer_name: String(body?.customerName || '').trim(),
    customer_phone: String(body?.customerPhone || '').trim(),
    customer_email: String(body?.customerEmail || '').trim(),
    customer_address: String(body?.customerAddress || '').trim(),
    product_id: productId,
    product_name: String(body?.productName || '').trim(),
    quantity: Math.max(1, Number(body?.quantity) || 1),
    unit_price: Math.max(0, Number(body?.unitPrice) || 0),
    amount,
    discount: Math.max(0, Number(body?.discount) || 0),
    extra_amount: Math.max(0, Number(body?.extraAmount) || 0),
    extra_description: String(body?.extraDescription || '').trim().slice(0, 240),
    paid_amount: paidAmount,
    status,
    payment_method: String(body?.paymentMethod || 'eft'),
    issued_at: body?.issuedAt || new Date().toISOString(),
    sent_at: body?.sentAt || null,
    email_status: String(body?.emailStatus || 'pending'),
    email_id: String(body?.emailId || '').trim(),
    notes: String(body?.notes || '').trim(),
    lines: Array.isArray(body?.lines) ? body.lines : [],
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function normalizeSampleCardStatus(raw) {
  const v = String(raw || '').trim().toLowerCase().replace(/[\s-]+/g, '_')
  if (v === 'accepted') return 'accepted'
  if (v === 'printed') return 'printed'
  return 'none'
}

function normalizePipelineStatus(raw) {
  const v = String(raw || '').trim().toLowerCase().replace(/[\s-]+/g, '_')
  if (v === 'closed_sold' || v === 'closed' || v === 'sold') return 'closed_sold'
  if (v === 'not_interested' || v === 'notinterested') return 'not_interested'
  return 'pending'
}

function normalizeSaleStage(raw) {
  const v = String(raw || '').trim().toLowerCase().replace(/[\s-]+/g, '_')
  if (v === 'quote') return 'quote'
  if (v === 'invoice') return 'invoice'
  return 'no_sale'
}

function mapSalesClientRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      name: row.name || '',
      company: row.company || '',
      email: row.email || '',
      phone: row.phone || '',
      location: row.location || '',
      sampleCardStatus: normalizeSampleCardStatus(row.sample_card_status),
      pipelineStatus: normalizePipelineStatus(row.pipeline_status),
      saleStage: normalizeSaleStage(row.sale_stage),
      visited: row.visited === true,
      ownerAgentId: row.owner_agent_id || '',
      createdByAgentId: row.created_by_agent_id || '',
      createdByUserId: row.created_by_user_id || '',
      createdByName: row.created_by_name || '',
      createdByEmail: row.created_by_email || '',
      isReferral: row.is_referral === true,
      referredByClientId: row.referred_by_client_id || '',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesClientToDb(body, { isNew = false, staff = null } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('scli') : '')
  const ownerAgentId = String(body?.ownerAgentId || '').trim() || null
  const createdByAgentId =
    String(body?.createdByAgentId || '').trim() ||
    (isNew ? String(staff?.agentId || '').trim() || null : null)
  const referredBy = String(body?.referredByClientId || '').trim() || null
  return {
    id,
    name: String(body?.name || '').trim().slice(0, 160),
    company: String(body?.company || '').trim().slice(0, 160),
    email: String(body?.email || '').trim().toLowerCase().slice(0, 160),
    phone: String(body?.phone || '').trim().slice(0, 40),
    location: String(body?.location || '').trim().slice(0, 200),
    sample_card_status: normalizeSampleCardStatus(body?.sampleCardStatus),
    pipeline_status: normalizePipelineStatus(body?.pipelineStatus),
    sale_stage: normalizeSaleStage(body?.saleStage),
    visited: body?.visited === true,
    owner_agent_id: ownerAgentId,
    created_by_agent_id: createdByAgentId,
    created_by_user_id: isNew
      ? String(staff?.id || body?.createdByUserId || '').trim()
      : String(body?.createdByUserId || '').trim(),
    created_by_name: isNew
      ? String(staff?.name || body?.createdByName || '').trim()
      : String(body?.createdByName || '').trim(),
    created_by_email: isNew
      ? String(staff?.email || body?.createdByEmail || '').trim().toLowerCase()
      : String(body?.createdByEmail || '').trim().toLowerCase(),
    is_referral: body?.isReferral === true || !!referredBy,
    referred_by_client_id: referredBy,
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesClientMeetingRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      clientId: row.client_id || '',
      meetingAt: row.meeting_at || '',
      title: row.title || '',
      summary: row.summary || '',
      createdByAgentId: row.created_by_agent_id || '',
      createdByUserId: row.created_by_user_id || '',
      createdByName: row.created_by_name || '',
      createdByEmail: row.created_by_email || '',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesClientMeetingToDb(body, { isNew = false, staff = null } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('scmt') : '')
  const clientId = String(body?.clientId || '').trim()
  return {
    id,
    client_id: clientId,
    meeting_at: body?.meetingAt || new Date().toISOString(),
    title: String(body?.title || '').trim().slice(0, 160),
    summary: String(body?.summary || '').trim().slice(0, 4000),
    created_by_agent_id:
      String(body?.createdByAgentId || '').trim() ||
      (isNew ? String(staff?.agentId || '').trim() || null : null),
    created_by_user_id: isNew
      ? String(staff?.id || body?.createdByUserId || '').trim()
      : String(body?.createdByUserId || '').trim(),
    created_by_name: isNew
      ? String(staff?.name || body?.createdByName || '').trim()
      : String(body?.createdByName || '').trim(),
    created_by_email: isNew
      ? String(staff?.email || body?.createdByEmail || '').trim().toLowerCase()
      : String(body?.createdByEmail || '').trim().toLowerCase(),
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesClientTodoRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      clientId: row.client_id || '',
      ownerAgentId: row.owner_agent_id || '',
      title: row.title || '',
      dueAt: row.due_at || '',
      status: row.status === 'done' ? 'done' : 'open',
      kind: row.kind || 'manual',
      doneAt: row.done_at || '',
      createdByAgentId: row.created_by_agent_id || '',
      createdByUserId: row.created_by_user_id || '',
      createdByName: row.created_by_name || '',
      createdByEmail: row.created_by_email || '',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesClientTodoToDb(body, { isNew = false, staff = null } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('sctd') : '')
  const clientId = String(body?.clientId || '').trim()
  const status = body?.status === 'done' ? 'done' : 'open'
  const kind = ['visit_1', 'visit_2', 'quote', 'manual'].includes(body?.kind) ? body.kind : 'manual'
  return {
    id,
    client_id: clientId,
    owner_agent_id: String(body?.ownerAgentId || '').trim() || null,
    title: String(body?.title || '').trim().slice(0, 160),
    due_at: body?.dueAt || new Date().toISOString(),
    status,
    kind,
    done_at: status === 'done' ? body?.doneAt || new Date().toISOString() : null,
    created_by_agent_id:
      String(body?.createdByAgentId || '').trim() ||
      (isNew ? String(staff?.agentId || '').trim() || null : null),
    created_by_user_id: isNew
      ? String(staff?.id || body?.createdByUserId || '').trim()
      : String(body?.createdByUserId || '').trim(),
    created_by_name: isNew
      ? String(staff?.name || body?.createdByName || '').trim()
      : String(body?.createdByName || '').trim(),
    created_by_email: isNew
      ? String(staff?.email || body?.createdByEmail || '').trim().toLowerCase()
      : String(body?.createdByEmail || '').trim().toLowerCase(),
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesClientNoteRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      clientId: row.client_id || '',
      meetingId: row.meeting_id || '',
      body: row.body || '',
      createdByAgentId: row.created_by_agent_id || '',
      createdByUserId: row.created_by_user_id || '',
      createdByName: row.created_by_name || '',
      createdByEmail: row.created_by_email || '',
      createdAt: row.created_at || '',
      updatedAt: row.updated_at || ''
    },
    row
  )
}

function salesClientNoteToDb(body, { isNew = false, staff = null } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('scnt') : '')
  const clientId = String(body?.clientId || '').trim()
  const meetingId = String(body?.meetingId || '').trim() || null
  return {
    id,
    client_id: clientId,
    meeting_id: meetingId,
    body: String(body?.body || '').trim().slice(0, 8000),
    created_by_agent_id:
      String(body?.createdByAgentId || '').trim() ||
      (isNew ? String(staff?.agentId || '').trim() || null : null),
    created_by_user_id: isNew
      ? String(staff?.id || body?.createdByUserId || '').trim()
      : String(body?.createdByUserId || '').trim(),
    created_by_name: isNew
      ? String(staff?.name || body?.createdByName || '').trim()
      : String(body?.createdByName || '').trim(),
    created_by_email: isNew
      ? String(staff?.email || body?.createdByEmail || '').trim().toLowerCase()
      : String(body?.createdByEmail || '').trim().toLowerCase(),
    updated_at: new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

function mapSalesCashRow(row) {
  return withDeletedFields(
    {
      id: row.id,
      type: row.type || 'in',
      category: row.category || 'other',
      amount: Number(row.amount) || 0,
      method: row.method || 'other',
      description: row.description || '',
      saleId: row.sale_id || '',
      agentId: row.agent_id || '',
      at: row.occurred_at || row.created_at || ''
    },
    row
  )
}

function salesCashToDb(body, { isNew = false } = {}) {
  const id = String(body?.id || '').trim() || (isNew ? uid('cash') : '')
  const agentId = String(body?.agentId || '').trim() || null
  const saleId = String(body?.saleId || '').trim() || null
  const allowedCategories = [
    'sale',
    'investment',
    'tech_services',
    'transport',
    'commission',
    'refund',
    'expense',
    'stock',
    'salary',
    'other'
  ]
  const allowedMethods = ['cash', 'eft', 'card', 'mobile', 'other']
  const category = String(body?.category || 'other')
  const method = String(body?.method || 'other')
  return {
    id,
    type: body?.type === 'out' ? 'out' : 'in',
    category: allowedCategories.includes(category) ? category : 'other',
    amount: Math.max(0, Number(body?.amount) || 0),
    method: allowedMethods.includes(method) ? method : 'other',
    description: String(body?.description || '').trim(),
    sale_id: saleId,
    agent_id: agentId,
    occurred_at: body?.at || new Date().toISOString(),
    ...(isNew ? { created_at: body?.createdAt || new Date().toISOString() } : {})
  }
}

async function upsertSalesRow(env, table, row) {
  await sb(env, `${table}?on_conflict=id`, {
    method: 'POST',
    body: row,
    prefer: 'resolution=merge-duplicates,return=minimal'
  })
}

async function ensureSalesAgentExists(env, agentId, staff = null) {
  const id = String(agentId || '').trim()
  if (!id) return null
  const hit = await sb(env, 'sales_agents?id=eq.' + encodeURIComponent(id) + '&select=id&limit=1')
  if (hit?.[0]) return id
  await upsertSalesRow(env, 'sales_agents', {
    id,
    name: String(staff?.name || staff?.email || 'Sales agent').trim() || 'Sales agent',
    email: String(staff?.email || '').trim().toLowerCase(),
    login_email: String(staff?.email || '').trim().toLowerCase(),
    auth_user_id: String(staff?.id || '').trim(),
    active: true,
    commission_rate: 0,
    phone: '',
    region: '',
    notes: 'Auto-created from finance sync',
    created_at: new Date().toISOString(),
    updated_at: new Date().toISOString()
  })
  return id
}

async function ensureSalesProductOrNull(env, productId) {
  const id = String(productId || '').trim()
  if (!id) return null
  const hit = await sb(env, 'sales_products?id=eq.' + encodeURIComponent(id) + '&select=id&limit=1')
  return hit?.[0] ? id : null
}

/** Match catalog product by name (shop cart labels like "Professional"). */
async function findSalesProductIdByName(env, name) {
  const n = String(name || '').trim()
  if (!n) return null
  const exact = await sb(
    env,
    'sales_products?name=eq.' + encodeURIComponent(n) + '&select=id&limit=1'
  )
  if (exact?.[0]?.id) return exact[0].id
  const fuzzy = await sb(
    env,
    'sales_products?name=ilike.' + encodeURIComponent(n) + '&select=id&limit=1'
  )
  return fuzzy?.[0]?.id || null
}

async function resolveShopLineProductId(env, line) {
  const byId = await ensureSalesProductOrNull(env, line?.id || line?.productId)
  if (byId) return byId
  return findSalesProductIdByName(env, line?.name || line?.productName)
}

function assertAgentAccess(staff, agentId) {
  if (isSalesElevated(staff)) return null
  if (!staff.agentId) return bad('Sales account is not linked to an agent', 403)
  if (agentId && agentId !== staff.agentId) return bad('Forbidden: other agent data', 403)
  return null
}

/** Reject sales sessions linked to a missing/deleted agent (avoids empty CRM). */
async function assertStaffAgentActive(env, staff) {
  if (isSalesElevated(staff)) return null
  const agentId = String(staff.agentId || '').trim()
  if (!agentId) return bad('Sales account is not linked to an agent', 403)
  const rows = await sb(
    env,
    'sales_agents?id=eq.' + encodeURIComponent(agentId) + '&select=id,deleted&limit=1'
  )
  const row = rows?.[0]
  if (!row || row.deleted === true) {
    return bad('Sales agent is deactivated. Ask an admin to relink your login.', 403)
  }
  return null
}

/** CRM client belongs to this sales agent (owner, or creator when unassigned). */
function clientBelongsToAgent(clientRow, agentId) {
  const aid = String(agentId || '').trim()
  if (!aid || !clientRow) return false
  const owner = String(clientRow.owner_agent_id || clientRow.ownerAgentId || '').trim()
  if (owner) return owner === aid
  const created = String(clientRow.created_by_agent_id || clientRow.createdByAgentId || '').trim()
  return created === aid
}

/** Any sales staff may read CRM clients (shared contact book). */
function assertClientRead(staff, clientRow) {
  if (isSalesElevated(staff)) return null
  if (!staff.agentId) return bad('Sales account is not linked to an agent', 403)
  if (!clientRow) return bad('Client not found', 404)
  return null
}

/** Write/delete client record: own contacts only (admins/managers unrestricted). */
function assertClientAccess(staff, clientRow) {
  if (isSalesElevated(staff)) return null
  if (!staff.agentId) return bad('Sales account is not linked to an agent', 403)
  if (!clientBelongsToAgent(clientRow, staff.agentId)) {
    return bad('Forbidden: other agent client', 403)
  }
  return null
}

function filterFinanceDocsForAgent(rows, agentId) {
  const aid = String(agentId || '').trim()
  if (!aid) return []
  return (rows || []).filter((r) => String(r.agent_id || '').trim() === aid)
}

/** Keep issuance visible; hide money fields on other agents' docs. */
function redactFinanceMappedForViewer(mapped, staff) {
  if (!mapped) return mapped
  if (isSalesElevated(staff)) return { ...mapped, amountRedacted: false }
  const aid = String(staff.agentId || '').trim()
  if (aid && String(mapped.agentId || '').trim() === aid) {
    return { ...mapped, amountRedacted: false }
  }
  return {
    ...mapped,
    amount: null,
    unitPrice: null,
    quantity: mapped.quantity ?? null,
    commission: null,
    commissionRate: null,
    paidAmount: null,
    lines: [],
    amountRedacted: true
  }
}

function withDeletedFields(mapped, row) {
  return {
    ...mapped,
    deleted: row.deleted === true,
    deletedAt: row.deleted_at || '',
    deletedBy: row.deleted_by || ''
  }
}

async function writeSalesChangeLog(env, {
  staff,
  action,
  entityType,
  entityId,
  entityLabel = '',
  summary = '',
  before = null,
  after = null
}) {
  try {
    await sb(env, 'sales_change_log', {
      method: 'POST',
      body: {
        id: uid('log'),
        occurred_at: new Date().toISOString(),
        actor_user_id: String(staff?.id || ''),
        actor_email: String(staff?.email || ''),
        actor_name: String(staff?.name || ''),
        actor_role: String(staff?.role || ''),
        action: String(action || 'update'),
        entity_type: String(entityType || ''),
        entity_id: String(entityId || ''),
        entity_label: String(entityLabel || entityId || ''),
        summary: String(summary || `${action} ${entityType}`),
        before_data: before && typeof before === 'object' ? before : {},
        after_data: after && typeof after === 'object' ? after : {}
      },
      prefer: 'return=minimal'
    })
  } catch (err) {
    await logAppError(env, {
      source: 'sales_change_log',
      message: err?.message || String(err),
      stack: err?.stack || '',
      context: { note: 'Failed to persist sales change log' }
    })
  }
}

async function softDeleteSalesEntity(env, {
  table,
  id,
  staff,
  entityType,
  label,
  beforeRow
}) {
  const patch = {
    deleted: true,
    deleted_at: new Date().toISOString(),
    deleted_by: String(staff?.email || staff?.id || '')
  }
  // sales_cashflow historically had no updated_at; only set when the table supports it
  if (table !== 'sales_cashflow') {
    patch.updated_at = new Date().toISOString()
  }
  await sb(env, `${table}?id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: patch,
    prefer: 'return=minimal'
  })
  await writeSalesChangeLog(env, {
    staff,
    action: 'delete',
    entityType,
    entityId: id,
    entityLabel: label || id,
    summary: `Marked ${entityType} as deleted: ${label || id}`,
    before: beforeRow || { id },
    after: { ...(beforeRow || { id }), ...patch }
  })
  return json({ ok: true, id, deleted: true })
}

async function restoreSalesEntity(env, {
  table,
  id,
  staff,
  entityType,
  label,
  beforeRow
}) {
  const patch = {
    deleted: false,
    deleted_at: null,
    deleted_by: ''
  }
  if (table !== 'sales_cashflow') {
    patch.updated_at = new Date().toISOString()
  }
  await sb(env, `${table}?id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: patch,
    prefer: 'return=minimal'
  })
  await writeSalesChangeLog(env, {
    staff,
    action: 'restore',
    entityType,
    entityId: id,
    entityLabel: label || id,
    summary: `Restored ${entityType}: ${label || id}`,
    before: beforeRow || { id },
    after: { ...(beforeRow || { id }), deleted: false }
  })
  return json({ ok: true, id, deleted: false })
}

const DELETED_SALES_TABLES = [
  ['sales_cashflow', 'cash'],
  ['sales_invoices', 'invoice'],
  ['sales_quotes', 'quote'],
  ['sales_orders', 'order'],
  ['sales_products', 'product'],
  ['sales_agents', 'agent']
]

async function purgeDeletedSalesRows(env, table) {
  const rows = await sb(env, `${table}?deleted=eq.true`, {
    method: 'DELETE',
    prefer: 'return=representation'
  })
  return Array.isArray(rows) ? rows.length : 0
}

/** Soft-delete live finance rows for agents about to be hard-purged (FK would otherwise SET NULL). */
async function softDeleteFinanceForDoomedAgents(env) {
  const doomed = await sb(env, 'sales_agents?deleted=eq.true&select=id')
  const ids = (doomed || []).map((r) => String(r.id || '').trim()).filter(Boolean)
  if (!ids.length) return
  const now = new Date().toISOString()
  const patch = {
    deleted: true,
    deleted_at: now,
    deleted_by: 'purge:agent-cascade'
  }
  for (const agentId of ids) {
    for (const table of ['sales_orders', 'sales_quotes', 'sales_invoices', 'sales_cashflow']) {
      const body = table === 'sales_cashflow'
        ? { deleted: true, deleted_at: now, deleted_by: 'purge:agent-cascade' }
        : { ...patch, updated_at: now }
      await sb(env, `${table}?agent_id=eq.${encodeURIComponent(agentId)}&deleted=eq.false`, {
        method: 'PATCH',
        body,
        prefer: 'return=minimal'
      })
    }
  }
}


async function softDeleteRow(env, {
  table,
  id,
  idField = 'id',
  staff = null,
  actor = '',
  extra = {}
} = {}) {
  const patch = {
    deleted: true,
    deleted_at: new Date().toISOString(),
    deleted_by: String(actor || staff?.email || staff?.id || 'system'),
    ...extra
  }
  if (table !== 'sales_cashflow' && table !== 'card_opens' && table !== 'sessions') {
    // many tables have updated_at; ignore if missing via prefer
    if (extra.updated_at === undefined && table !== 'cards') {
      // cards may not have updated_at
    }
  }
  await sb(env, `${table}?${idField}=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: patch,
    prefer: 'return=minimal'
  })
  return patch
}

async function restoreRow(env, {
  table,
  id,
  idField = 'id',
  extra = {}
} = {}) {
  const patch = {
    deleted: false,
    deleted_at: null,
    deleted_by: '',
    ...extra
  }
  await sb(env, `${table}?${idField}=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: patch,
    prefer: 'return=minimal'
  })
  return patch
}

/** Permanently remove a profile and related data. NFC cards are unlinked, not deleted. */
async function hardDeleteProfile(env, profileId, staff) {
  const id = String(profileId || '').trim()
  if (!id) throw new Error('Profile id required')

  const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(id)}&select=*`)
  const profile = profiles?.[0]
  if (!profile) return null

  const cards = await sb(
    env,
    `cards?profile_id=eq.${encodeURIComponent(id)}&select=id,slug`
  )
  const slugs = (cards || []).map((c) => c.slug).filter(Boolean)

  await sb(env, `cards?profile_id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: { profile_id: null, status: 'unlinked', linked_at: null },
    prefer: 'return=minimal'
  })

  await sb(env, `sessions?profile_id=eq.${encodeURIComponent(id)}`, { method: 'DELETE' })
  await sb(env, `checkins?profile_id=eq.${encodeURIComponent(id)}`, { method: 'DELETE' })
  await sb(env, `feedback?profile_id=eq.${encodeURIComponent(id)}`, { method: 'DELETE' })

  // meetings, followups, profile_catalog_carts, and owned teams cascade on profile delete.
  await sb(env, `profiles?id=eq.${encodeURIComponent(id)}`, { method: 'DELETE' })

  await writeSalesChangeLog(env, {
    staff,
    action: 'delete',
    entityType: 'profile',
    entityId: id,
    entityLabel: profile.name || profile.company || id,
    summary: `Permanently deleted profile: ${profile.name || profile.company || id}`,
    before: {
      id,
      name: profile.name || '',
      company: profile.company || '',
      cardType: profile.card_type || '',
      slugs
    },
    after: {}
  })

  return { id, unlinkedSlugs: slugs }
}

function mapChangeLogRow(row) {
  return {
    id: row.id,
    at: row.occurred_at || '',
    actorUserId: row.actor_user_id || '',
    actorEmail: row.actor_email || '',
    actorName: row.actor_name || '',
    actorRole: row.actor_role || '',
    action: row.action || '',
    entityType: row.entity_type || '',
    entityId: row.entity_id || '',
    entityLabel: row.entity_label || '',
    summary: row.summary || '',
    before: row.before_data || {},
    after: row.after_data || {}
  }
}


async function preferredShareSlug(env, profileId, cardType = 'personal') {
  if (!profileId) return ''
  const cards = await sb(
    env,
    `cards?profile_id=eq.${encodeURIComponent(profileId)}&status=eq.linked&deleted=eq.false&select=slug,kind`
  )
  if (!cards?.length) return ''
  const want = cardType === 'table' ? 'table' : 'personal'
  const hit = cards.find((c) => {
    const k = c.kind === 'personal' ? 'personal' : 'table'
    return k === want
  })
  if (hit?.slug) return hit.slug
  return cards[0].slug || ''
}

function mapPublicCardRow(c) {
  const kind = c?.kind === 'personal' ? 'personal' : 'table'
  return {
    slug: c.slug || '',
    kind,
    industry: normalizeIndustry(c.industry),
    personalType: kind === 'personal' ? normalizePersonalType(c.personal_type || 'business') : '',
    productId: c.product_id || '',
    status: c.status || ''
  }
}

async function publicProfile(env, row, { includeCards = false, includePrivate = false } = {}) {
  if (!row) return null
  row = await clearExpiredStandin(env, row)
  const cardRows =
    (await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(row.id)}&deleted=eq.false&select=slug,kind,industry,personal_type,product_id,status,linked_at&order=linked_at.desc.nullslast`
    )) || []
  const mapped = cardRows.map(mapPublicCardRow)
  const linked = mapped.filter((c) => !c.status || c.status === 'linked')
  const want = row.card_type === 'table' ? 'table' : 'personal'
  const shareHit = linked.find((c) => c.kind === want) || linked[0]
  const personalHit = linked.find((c) => c.kind === 'personal') || mapped.find((c) => c.kind === 'personal')
  const personalType = row.card_type === 'table' ? '' : personalHit?.personalType || 'business'
  let banner = row.banner || ''
  let bio = row.bio || ''
  let website = row.website || ''
  let whatsapp = row.whatsapp || ''
  let linkedin = row.linkedin || ''
  let youtube = row.youtube || ''
  let x = row.x || ''
  let facebook = row.facebook || ''
  let instagram = row.instagram || ''
  let tiktok = row.tiktok || ''
  try {
    const sharedAssets = await resolveSharedTeamAssetsForProfile(env, row.id)
    if (sharedAssets) {
      if (sharedAssets.shareBanner && sharedAssets.banner) {
        banner = sharedAssets.banner
      }
      if (sharedAssets.shareBio && sharedAssets.bio) {
        bio = sharedAssets.bio
      }
      if (sharedAssets.shareWebsite && sharedAssets.website) {
        website = sharedAssets.website
      }
      if (sharedAssets.shareSocialLinks && sharedAssets.socialLinks) {
        const sl = sharedAssets.socialLinks
        if (sl.linkedin) linkedin = sl.linkedin
        if (sl.youtube) youtube = sl.youtube
        if (sl.x) x = sl.x
        if (sl.facebook) facebook = sl.facebook
        if (sl.instagram) instagram = sl.instagram
        if (sl.tiktok) tiktok = sl.tiktok
      }
    }
  } catch {}

  if (!String(whatsapp || '').trim()) {
    whatsapp = whatsappFromPhone(row.phone)
  }

  const standinActive = isStandinCoverActive(row)
  let standinCover = null
  const bookingProfileId = row.id
  if (standinActive && row.standin_profile_id) {
    const standinRows = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(row.standin_profile_id)}&deleted=eq.false&select=id,disabled`
    )
    const standin = standinRows?.[0]
    if (standin && !standin.disabled) {
      const standinCards = await sb(
        env,
        `cards?profile_id=eq.${encodeURIComponent(standin.id)}&kind=eq.personal&deleted=eq.false&status=eq.linked&select=slug&order=linked_at.desc.nullslast&limit=1`
      )
      const shareSlug = String(standinCards?.[0]?.slug || '').trim()
      if (shareSlug) standinCover = { shareSlug }
    }
  }

  let assistantName = ''
  if (row.assistant_profile_id) {
    const asst = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(row.assistant_profile_id)}&select=id,name,company&limit=1`
    )
    assistantName = String(asst?.[0]?.name || asst?.[0]?.company || '').trim()
  }
  const assistantEmail = String(row.assistant_email || '').trim()
  if (includePrivate && !assistantName && assistantEmail) assistantName = assistantEmail

  let appShareSlug = String(row.app_share_slug || '').trim()
  let publicProfileUrl = ''
  if (shareHit?.slug) {
    publicProfileUrl = `${CANONICAL_ORIGIN}/c/${encodeURIComponent(shareHit.slug)}`
  } else if (appShareSlug) {
    publicProfileUrl = `${APP_PUBLIC_ORIGIN}/p/${encodeURIComponent(appShareSlug)}`
  }

  return {
    id: row.id,
    cardType: row.card_type === 'table' ? 'table' : 'personal',
    personalType,
    industry: normalizeIndustry(shareHit?.industry),
    vehicleFinance: normalizeVehicleFinance(row.vehicle_finance),
    name: row.name,
    title: row.title,
    company: row.company,
    phone: row.phone,
    workCell: row.work_cell || '',
    email: row.email,
    whatsapp,
    linkedin,
    youtube,
    x,
    facebook,
    instagram,
    tiktok,
    website,
    address: row.address,
    menuUrl: row.menu_url,
    menuPdf: row.menu_pdf || '',
    menuImages: Array.isArray(row.menu_images) ? row.menu_images : [],
    googleReview: row.google_review,
    checkInUrl: row.check_in_url,
    feedbackUrl: row.feedback_url,
    linkOrder: Array.isArray(row.link_order) ? row.link_order : [],
    showPhone: !!row.show_phone,
    showEmail: !!row.show_email,
    showCheckin: !!row.show_checkin,
    showFeedback: !!row.show_feedback,
    showBooking: row.show_booking !== false,
    checkinForm:
      row.checkin_form && typeof row.checkin_form === 'object'
        ? Object.fromEntries(Object.entries(row.checkin_form).filter(([k]) => k !== '_tap_is_claimed'))
        : {},
    feedbackForm: row.feedback_form && typeof row.feedback_form === 'object' ? row.feedback_form : {},
    catalogItems: normalizeCatalogItems(row.catalog_items),
    avatar: row.avatar,
    logo: row.logo,
    banner,
    bio,
    video: row.video,
    disabled: !!row.disabled,
    shareSlug: shareHit?.slug || '',
    appShareSlug,
    publicProfileUrl,
    assistantProfileId: row.assistant_profile_id || '',
    assistantName,
    ...(includePrivate ? { assistantEmail } : {}),
    standinProfileId: row.standin_profile_id || '',
    standinActive,
    standinNote: row.standin_note || '',
    standinUntil: row.standin_until || '',
    standinCover,
    bookingProfileId,
    isClaimed: isProfileClaimed(row),
    brandDomain: row.brand_domain || '',
    brandTheme: effectiveTheme(row),
    brandKit: row.brand_kit && typeof row.brand_kit === 'object' ? row.brand_kit : null,
    brandAccentOverride: row.brand_accent_override || null,
    ...(includeCards ? { cards: mapped } : {})
  }
}

function isHttpUrl(value) {
  try {
    const u = new URL(String(value || '').trim())
    return u.protocol === 'http:' || u.protocol === 'https:'
  } catch {
    return false
  }
}

function normalizeCatalogAttachments(item) {
  const images = (Array.isArray(item?.images) ? item.images : [])
    .map((u) => String(u || '').trim())
    .filter(isHttpUrl)
    .slice(0, 8)

  const pdfs = (Array.isArray(item?.pdfs) ? item.pdfs : [])
    .map((row) => {
      const url = String(row?.url || row || '').trim()
      if (!isHttpUrl(url)) return null
      const name = String(row?.name || 'Document').trim().slice(0, 120) || 'Document'
      return { name, url }
    })
    .filter(Boolean)
    .slice(0, 5)

  const links = (Array.isArray(item?.links) ? item.links : [])
    .map((row) => {
      const url = String(row?.url || '').trim()
      if (!isHttpUrl(url)) return null
      const label = String(row?.label || row?.name || url).trim().slice(0, 120) || url
      return { label, url }
    })
    .filter(Boolean)
    .slice(0, 10)

  return { images, pdfs, links }
}

function normalizeCatalogItems(raw) {
  if (!Array.isArray(raw)) return []
  return raw
    .slice(0, 40)
    .map((item, i) => {
      const name = String(item?.name || '').trim().slice(0, 120)
      if (!name) return null
      const priceRaw = item?.price
      let price = null
      if (priceRaw !== null && priceRaw !== undefined && priceRaw !== '') {
        const n = Number(priceRaw)
        if (Number.isFinite(n) && n >= 0) price = Math.round(n * 100) / 100
      }
      const attachments = normalizeCatalogAttachments(item)
      return {
        id: String(item?.id || `cat_${i + 1}`).trim().slice(0, 64) || `cat_${i + 1}`,
        name,
        description: String(item?.description || '').trim().slice(0, 400),
        price,
        active: item?.active !== false,
        images: attachments.images,
        pdfs: attachments.pdfs,
        links: attachments.links
      }
    })
    .filter(Boolean)
}

function normalizeCatalogCartItems(raw) {
  if (!Array.isArray(raw)) return []
  return raw
    .slice(0, 40)
    .map((item) => {
      const id = String(item?.id || '').trim().slice(0, 64)
      const name = String(item?.name || 'Item').trim().slice(0, 160) || 'Item'
      const qty = Math.max(1, Math.min(99, Math.floor(Number(item?.qty) || 1)))
      let price = null
      if (item?.price !== null && item?.price !== undefined && item?.price !== '') {
        const n = Number(item.price)
        if (Number.isFinite(n) && n >= 0) price = Math.round(n * 100) / 100
      }
      return { id: id || `item_${qty}`, name, qty, price }
    })
    .filter((x) => x.name)
}

function mapCatalogCartRow(row) {
  return {
    id: row.id,
    profileId: row.profile_id,
    visitorName: row.visitor_name || '',
    visitorEmail: row.visitor_email || '',
    visitorPhone: row.visitor_phone || '',
    items: Array.isArray(row.items) ? row.items : [],
    note: row.note || '',
    status: row.status || 'open',
    source: row.source || 'catalog',
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    deleted: !!row.deleted
  }
}

const PERSONAL_TYPE_RANKS = {
  executive_exclusive: 3,
  business: 2,
  professional: 1
}

function normalizePersonalType(raw, fallback = 'business') {
  const key = String(raw || '')
    .trim()
    .toLowerCase()
    .replace(/[\s-]+/g, '_')
  if (key === 'executive' || key === 'exclusive' || key === 'exec') return 'executive_exclusive'
  if (PERSONAL_TYPE_RANKS[key]) return key
  return fallback || ''
}

const DEFAULT_VEHICLE_FINANCE_REQUIREMENTS = [
  'Valid Namibian ID or foreign passport with work permit',
  'Valid driver’s license',
  'Proof of residence (utility bill or lease agreement not older than 3 months)',
  'Latest payslip (or 3–6 months of payslips if earning commission/overtime)',
  '3–6 months of bank statements',
  'Marriage certificate and antenuptial contract (if applicable)',
  'Comprehensive vehicle insurance confirmation'
]

function normalizeIndustry(raw) {
  const key = String(raw || '')
    .trim()
    .toLowerCase()
    .replace(/[\s-]+/g, '_')
  if (key === 'auto_dealer' || key === 'autodealer' || key === 'auto') return 'auto_dealer'
  return ''
}

function normalizeVehicleFinance(raw) {
  const src = raw && typeof raw === 'object' && !Array.isArray(raw) ? raw : {}
  const rate = Number(src.annualRatePercent ?? src.annual_rate_percent)
  const term = Number(src.termMonths ?? src.term_months)
  const listed = Array.isArray(src.requirements) ? src.requirements : null
  let requirements = (listed || [])
    .map((line) => String(line || '').trim())
    .filter(Boolean)
    .slice(0, 24)
  if (!requirements.length) requirements = [...DEFAULT_VEHICLE_FINANCE_REQUIREMENTS]
  const allowRaw = src.allowBalloon !== undefined ? src.allowBalloon : src.allow_balloon
  return {
    enabled: src.enabled === true,
    annualRatePercent: Number.isFinite(rate) ? Math.min(100, Math.max(0, rate)) : 12,
    termMonths: Number.isFinite(term) ? Math.min(360, Math.max(1, Math.round(term))) : 60,
    allowBalloon: allowRaw !== false,
    requirements
  }
}

function personalTypeRank(role) {
  return PERSONAL_TYPE_RANKS[normalizePersonalType(role)] || 2
}

function canManageTeamRole(actorRole, targetRole) {
  return personalTypeRank(actorRole) >= personalTypeRank(targetRole)
}

/** Roles allowed under a package ceiling (highest seat on the team). */
function assignableTeamRoles(packageCeiling) {
  const rank = personalTypeRank(packageCeiling)
  return Object.keys(PERSONAL_TYPE_RANKS).filter((id) => personalTypeRank(id) <= rank)
}

function packageCeilingFromRoles(roles) {
  let best = 'professional'
  for (const role of roles || []) {
    const id = normalizePersonalType(role, '')
    if (!id) continue
    if (personalTypeRank(id) > personalTypeRank(best)) best = id
  }
  return best
}

/** Effective package ceiling: stored value, raised by any higher seat role. */
function resolveTeamPackageCeiling(team, memberRows = []) {
  const stored = normalizePersonalType(team?.package_ceiling || '', '')
  const fromSeats = packageCeilingFromRoles((memberRows || []).map((m) => m.role))
  if (!stored) return fromSeats || 'business'
  return personalTypeRank(fromSeats) > personalTypeRank(stored) ? fromSeats : stored
}

function canAccessTeamFeatures(personalType, { hasTeam = false } = {}) {
  if (hasTeam) return true
  return personalTypeRank(personalType) >= personalTypeRank('business')
}

/** Team manager tools require an Executive Exclusive owner (one lead at a time). */
function canActAsTeamManager(personalType, isOwner = false) {
  return !!isOwner && normalizePersonalType(personalType, '') === 'executive_exclusive'
}

/** Ownership / lead seat may only transfer to Executive Exclusive. */
function canReceiveTeamLeadership(personalType) {
  return normalizePersonalType(personalType, '') === 'executive_exclusive'
}

function canUseExecutiveAssistFeatures(personalType) {
  return normalizePersonalType(personalType, '') === 'executive_exclusive'
}

/** Auto-clear expired stand-in; return whether cover is currently active. */
function isStandinCoverActive(row) {
  if (!row || row.standin_active !== true || !row.standin_profile_id) return false
  if (row.standin_until) {
    const until = new Date(row.standin_until).getTime()
    if (!Number.isNaN(until) && until < Date.now()) return false
  }
  return true
}

async function clearExpiredStandin(env, row) {
  if (!row?.id) return row
  if (row.standin_active !== true || !row.standin_until) return row
  const until = new Date(row.standin_until).getTime()
  if (Number.isNaN(until) || until >= Date.now()) return row
  await sb(env, `profiles?id=eq.${encodeURIComponent(row.id)}`, {
    method: 'PATCH',
    body: { standin_active: false, updated_at: new Date().toISOString() },
    prefer: 'return=minimal'
  })
  return { ...row, standin_active: false }
}

async function profilesShareActiveTeam(env, executiveId, otherId) {
  if (!executiveId || !otherId || executiveId === otherId) return false
  const execMemberships = await sb(
    env,
    `team_members?profile_id=eq.${encodeURIComponent(executiveId)}&deleted=eq.false&status=eq.active&select=team_id`
  )
  const teamIds = [...new Set((execMemberships || []).map((m) => m.team_id).filter(Boolean))]
  if (!teamIds.length) return false
  const other = await sb(
    env,
    `team_members?profile_id=eq.${encodeURIComponent(otherId)}&deleted=eq.false&status=eq.active&team_id=in.(${teamIds.map(encodeURIComponent).join(',')})&select=id&limit=1`
  )
  return !!(other && other.length)
}

async function clearAssistantStandinRefsToProfile(env, profileId) {
  if (!profileId) return
  const now = new Date().toISOString()
  await sb(env, `profiles?assistant_profile_id=eq.${encodeURIComponent(profileId)}`, {
    method: 'PATCH',
    body: { assistant_profile_id: null, updated_at: now },
    prefer: 'return=minimal'
  })
  await sb(env, `profiles?standin_profile_id=eq.${encodeURIComponent(profileId)}`, {
    method: 'PATCH',
    body: {
      standin_profile_id: null,
      standin_active: false,
      standin_note: '',
      standin_until: null,
      updated_at: now
    },
    prefer: 'return=minimal'
  })
}

const SHOP_TEAM_PRODUCT_ROLES = {
  'black-card': 'business',
  'black-card-front': 'executive_exclusive'
}

async function getProfilePersonalType(env, profileId) {
  if (!profileId) return 'business'
  const cards = await sb(
    env,
    `cards?profile_id=eq.${encodeURIComponent(profileId)}&kind=eq.personal&deleted=eq.false&select=personal_type,status&order=linked_at.desc.nullslast&limit=1`
  )
  const card = cards?.[0]
  if (card) return normalizePersonalType(card.personal_type || 'business')
  return 'business'
}

/** Keep team_members.role aligned with cards.personal_type for a profile or card. */
async function syncPersonalTypeAcrossDb(env, { profileId = '', cardId = '', personalType = '' } = {}) {
  const role = normalizePersonalType(personalType)
  if (!role) return

  if (cardId) {
    await sb(env, `cards?id=eq.${encodeURIComponent(cardId)}&kind=eq.personal&deleted=eq.false`, {
      method: 'PATCH',
      body: { personal_type: role },
      prefer: 'return=minimal'
    })
  }

  if (profileId) {
    await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(profileId)}&kind=eq.personal&deleted=eq.false`,
      {
        method: 'PATCH',
        body: { personal_type: role },
        prefer: 'return=minimal'
      }
    )
    await sb(
      env,
      `team_members?profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&status=eq.active`,
      {
        method: 'PATCH',
        body: { role, updated_at: new Date().toISOString() },
        prefer: 'return=minimal'
      }
    )
  }
}

function teamIntegrationsFromRow(row) {
  if (!row) {
    return { meetingTool: '', usesCrm: false, crmProvider: '', crmOther: '' }
  }
  return {
    meetingTool: String(row.meeting_tool || '').trim().toLowerCase(),
    usesCrm: row.uses_crm === true,
    crmProvider: String(row.crm_provider || '').trim().toLowerCase(),
    crmOther: String(row.crm_other || '').trim()
  }
}

function mapTeamRow(row) {
  return {
    id: row.id,
    name: row.name || '',
    ownerProfileId: row.owner_profile_id || '',
    ownerCardId: row.owner_card_id || '',
    ownerEmail: row.owner_email || '',
    packageCeiling: normalizePersonalType(row.package_ceiling || 'business'),
    shopQuoteRef: row.shop_quote_ref || '',
    shareCatalog: row.share_catalog === true,
    shareBio: row.share_bio === true,
    shareBanner: row.share_banner === true,
    shareWebsite: row.share_website === true,
    shareSocialLinks: row.share_social_links === true,
    shareContacts: row.share_contacts === true,
    shareCalendarCrm: row.share_calendar_crm === true,
    meetingTool: String(row.meeting_tool || '').trim().toLowerCase(),
    usesCrm: row.uses_crm === true,
    crmProvider: String(row.crm_provider || '').trim().toLowerCase(),
    crmOther: String(row.crm_other || '').trim(),
    createdAt: row.created_at,
    updatedAt: row.updated_at
  }
}

function mapTeamMemberRow(row) {
  return {
    id: row.id,
    teamId: row.team_id,
    profileId: row.profile_id || '',
    cardId: row.card_id || '',
    slug: row.slug || '',
    role: normalizePersonalType(row.role),
    status: row.status || 'pending_claim',
    cardStatus: row.card_status || 'linked',
    shareCatalog: row.share_catalog === true,
    shareBio: row.share_bio === true,
    shareBanner: row.share_banner === true,
    shareWebsite: row.share_website === true,
    shareSocialLinks: row.share_social_links === true,
    shareContacts: row.share_contacts === true,
    shareCalendarCrm: row.share_calendar_crm === true,
    inviteEmail: row.invite_email || '',
    invitedByProfileId: row.invited_by_profile_id || '',
    joinedAt: row.joined_at || null,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
    memberName: row.member_name || '',
    memberEmail: row.member_email || '',
    virtualLead: row.virtual_lead === true,
    deleted: row.deleted === true,
    deletedAt: row.deleted_at || '',
    deletedBy: row.deleted_by || ''
  }
}

async function getOrCreateOwnedTeam(env, profile) {
  const existing = await sb(
    env,
    `teams?owner_profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=*&order=created_at.asc&limit=1`
  )
  const ownerRole = await getProfilePersonalType(env, profile.id)
  if (existing?.[0]) {
    // Keep owner membership role aligned with their card type
    await sb(
      env,
      `team_members?team_id=eq.${encodeURIComponent(existing[0].id)}&profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&status=eq.active`,
      {
        method: 'PATCH',
        body: { role: ownerRole, updated_at: new Date().toISOString() },
        prefer: 'return=minimal'
      }
    )
    return existing[0]
  }
  const id = uid('team')
  const now = new Date().toISOString()
  const name =
    String(profile.company || profile.name || 'My team').trim().slice(0, 120) || 'My team'
  const packageCeiling =
    personalTypeRank(ownerRole) >= personalTypeRank('business') ? ownerRole : 'business'
  const ownerEmail = String(profile.login_email || profile.email || '')
    .trim()
    .toLowerCase()
  await sb(env, 'teams', {
    method: 'POST',
    body: {
      id,
      name,
      owner_profile_id: profile.id,
      owner_email: ownerEmail,
      package_ceiling: packageCeiling,
      created_at: now,
      updated_at: now
    },
    prefer: 'return=minimal'
  })
  // Owner role follows their personal card type (default business)
  await sb(env, 'team_members', {
    method: 'POST',
    body: {
      id: uid('tmem'),
      team_id: id,
      profile_id: profile.id,
      card_id: null,
      slug: '',
      role: ownerRole,
      status: 'active',
      invite_email: ownerEmail,
      invited_by_profile_id: profile.id,
      invite_token: '',
      joined_at: now,
      created_at: now,
      updated_at: now
    },
    prefer: 'return=minimal'
  })
  const rows = await sb(env, `teams?id=eq.${encodeURIComponent(id)}&select=*`)
  return rows?.[0]
}

/** Active/invited membership on a non-deleted team. Prefers a team this profile owns. */
async function resolveExistingTeamForProfile(env, profileId) {
  const memberships = await sb(
    env,
    `team_members?profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&status=in.(active,invited,pending_claim)&select=team_id`
  )
  const teamIds = [...new Set((memberships || []).map((m) => m.team_id).filter(Boolean))]
  if (!teamIds.length) return null
  const teams = await sb(
    env,
    `teams?id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=*`
  )
  return (teams || []).find((t) => t.owner_profile_id === profileId) || teams?.[0] || null
}

async function getTeamForProfile(env, profile, { createIfMissing = false } = {}) {
  const existing = await resolveExistingTeamForProfile(env, profile.id)
  if (existing) return existing
  if (!createIfMissing) return null
  return getOrCreateOwnedTeam(env, profile)
}

/** Link provisional shop teams (owner_email set, no owner yet) to this profile. */
async function claimProvisionalTeamsForProfile(env, profile) {
  const email = String(profile?.login_email || profile?.email || '')
    .trim()
    .toLowerCase()
  if (!email || !email.includes('@')) return []
  const rows = await sb(
    env,
    `teams?owner_email=ilike.${encodeURIComponent(email)}&owner_profile_id=is.null&deleted=eq.false&select=*`
  )
  if (!rows?.length) return []
  const now = new Date().toISOString()
  const claimed = []
  for (const team of rows) {
    await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
      method: 'PATCH',
      body: {
        owner_profile_id: profile.id,
        updated_at: now
      },
      prefer: 'return=minimal'
    })
    const role = normalizePersonalType(team.package_ceiling || 'business')
    const existingMem = await sb(
      env,
      `team_members?team_id=eq.${encodeURIComponent(team.id)}&profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id&limit=1`
    )
    if (!existingMem?.length) {
      await sb(env, 'team_members', {
        method: 'POST',
        body: {
          id: uid('tmem'),
          team_id: team.id,
          profile_id: profile.id,
          card_id: null,
          slug: '',
          role,
          status: 'active',
          invite_email: email,
          invited_by_profile_id: profile.id,
          invite_token: '',
          joined_at: now,
          created_at: now,
          updated_at: now
        },
        prefer: 'return=minimal'
      })
    }
    claimed.push({ ...team, owner_profile_id: profile.id })
  }
  return claimed
}

async function provisionTeamFromShopQuote(env, {
  name = '',
  company = '',
  email = '',
  quoteRef = '',
  lines = []
} = {}) {
  let businessQty = 0
  let executiveQty = 0
  for (const line of lines || []) {
    const role = SHOP_TEAM_PRODUCT_ROLES[String(line?.id || '')]
    if (!role) continue
    const qty = Math.max(0, Math.floor(Number(line?.qty) || 0))
    if (role === 'executive_exclusive') executiveQty += qty
    else if (role === 'business') businessQty += qty
  }
  const totalSeats = businessQty + executiveQty
  if (totalSeats <= 0) return null

  const ownerEmail = String(email || '')
    .trim()
    .toLowerCase()
  const packageCeiling = executiveQty > 0 ? 'executive_exclusive' : 'business'
  const teamName =
    String(company || name || 'Team')
      .trim()
      .slice(0, 120) || 'Team'
  const id = uid('team')
  const now = new Date().toISOString()

  // Prefer attaching to an existing profile with this email
  let ownerProfileId = null
  if (ownerEmail) {
    const profiles = await sb(
      env,
      `profiles?or=(login_email.ilike.${encodeURIComponent(ownerEmail)},email.ilike.${encodeURIComponent(ownerEmail)})&deleted=eq.false&select=id,card_type&limit=1`
    )
    const p = profiles?.[0]
    if (p && p.card_type !== 'table') ownerProfileId = p.id
  }

  await sb(env, 'teams', {
    method: 'POST',
    body: {
      id,
      name: teamName,
      owner_profile_id: ownerProfileId,
      owner_email: ownerEmail,
      package_ceiling: packageCeiling,
      shop_quote_ref: String(quoteRef || '').slice(0, 64),
      created_at: now,
      updated_at: now
    },
    prefer: 'return=minimal'
  })

  const seatRoles = [
    ...Array.from({ length: businessQty }, () => 'business'),
    ...Array.from({ length: executiveQty }, () => 'executive_exclusive')
  ]
  for (const role of seatRoles) {
    await sb(env, 'team_members', {
      method: 'POST',
      body: {
        id: uid('tmem'),
        team_id: id,
        profile_id: null,
        card_id: null,
        slug: '',
        role,
        status: 'pending_claim',
        invite_email: '',
        invited_by_profile_id: ownerProfileId || '',
        invite_token: uid('tinv'),
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })
  }

  if (ownerProfileId) {
    await sb(env, 'team_members', {
      method: 'POST',
      body: {
        id: uid('tmem'),
        team_id: id,
        profile_id: ownerProfileId,
        card_id: null,
        slug: '',
        role: packageCeiling,
        status: 'active',
        invite_email: ownerEmail,
        invited_by_profile_id: ownerProfileId,
        invite_token: '',
        joined_at: now,
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })
  }

  return {
    teamId: id,
    packageCeiling,
    businessQty,
    executiveQty,
    ownerProfileId: ownerProfileId || '',
    ownerEmail
  }
}

async function getActorTeamMembership(env, profileId, teamId) {
  const rows = await sb(
    env,
    `team_members?team_id=eq.${encodeURIComponent(teamId)}&profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&status=eq.active&select=*`
  )
  return rows?.[0] || null
}

async function enrichTeamMembers(env, members) {
  const profileIds = [...new Set(members.map((m) => m.profile_id).filter(Boolean))]
  const cardIds = [...new Set(members.map((m) => m.card_id).filter(Boolean))]
  const slugs = [...new Set(members.map((m) => m.slug).filter(Boolean))]
  const profilesById = {}
  if (profileIds.length) {
    const rows = await sb(
      env,
      `profiles?id=in.(${profileIds.map(encodeURIComponent).join(',')})&select=id,name,company,login_email,email,disabled`
    )
    for (const p of rows || []) profilesById[p.id] = p
  }
  const cardsByIdOrSlug = {}
  if (cardIds.length || slugs.length) {
    let cardQuery = 'cards?deleted=eq.false&select=id,slug,status,kind,personal_type,contact_name,contact_company,contact_email'
    if (cardIds.length && slugs.length) {
      cardQuery += `&or=(id.in.(${cardIds.map(encodeURIComponent).join(',')}),slug.in.(${slugs.map(encodeURIComponent).join(',')}))`
    } else if (cardIds.length) {
      cardQuery += `&id=in.(${cardIds.map(encodeURIComponent).join(',')})`
    } else {
      cardQuery += `&slug=in.(${slugs.map(encodeURIComponent).join(',')})`
    }
    const cardRows = await sb(env, cardQuery)
    for (const c of cardRows || []) {
      if (c.id) cardsByIdOrSlug[c.id] = c
      if (c.slug) cardsByIdOrSlug[c.slug] = c
    }
  }
  return (members || []).map((m) => {
    const p = profilesById[m.profile_id]
    const c = (m.card_id && cardsByIdOrSlug[m.card_id]) || (m.slug && cardsByIdOrSlug[m.slug]) || null
    const cardStatus = c?.status || (p?.disabled ? 'disabled' : 'linked')
    return mapTeamMemberRow({
      ...m,
      card_status: cardStatus,
      member_name: p
        ? String(p.name || p.company || '').trim()
        : String(c?.contact_name || c?.contact_company || '').trim(),
      member_email: p
        ? String(p.login_email || p.email || m.invite_email || '').trim()
        : String(m.invite_email || '')
    })
  })
}

/** Show an unclaimed designated lead in the group list without a join-invite membership. */
async function unclaimedLeadMember(env, team, members) {
  const cardId = String(team?.owner_card_id || '').trim()
  if (!cardId || team?.owner_profile_id) return null
  const present = (members || []).some((m) => !m.deleted && String(m.cardId || '') === cardId)
  if (present) return null
  const cards = await sb(
    env,
    `cards?id=eq.${encodeURIComponent(cardId)}&deleted=eq.false&select=id,slug,status,contact_name,contact_company,contact_email,personal_type`
  )
  const card = cards?.[0]
  if (!card) return null
  const name = String(card.contact_name || card.contact_company || '').trim()
  const email = String(card.contact_email || team.owner_email || '').trim()
  return mapTeamMemberRow({
    id: `lead_${team.id}`,
    team_id: team.id,
    profile_id: '',
    card_id: card.id,
    slug: card.slug || '',
    role: normalizePersonalType(team.package_ceiling || card.personal_type || 'executive_exclusive'),
    status: 'pending_claim',
    card_status: card.status === 'disabled' ? 'disabled' : 'linked',
    invite_email: email,
    member_name: name,
    member_email: email,
    virtual_lead: true,
    deleted: false
  })
}

function teamWithLeadDisplay(team, lead) {
  const mapped = mapTeamRow(team)
  if (!lead) return mapped
  return {
    ...mapped,
    ownerName: lead.memberName || '',
    ownerEmail: lead.memberEmail || lead.inviteEmail || '',
    ownerSlug: lead.slug || ''
  }
}

/**
 * If profileId is an active member of a team, return the shared team assets (catalog, bio, banner, contacts)
 * Owners always use their own assets.
 */
async function resolveSharedTeamAssetsForProfile(env, profileId) {
  const id = String(profileId || '').trim()
  if (!id) return null
  const memberships = await sb(
    env,
    `team_members?profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false&status=eq.active&select=team_id,share_catalog,share_bio,share_banner,share_website,share_social_links,share_contacts,share_calendar_crm&limit=20`
  )
  const teamIds = [...new Set((memberships || []).map((m) => m.team_id).filter(Boolean))]
  if (!teamIds.length) return null
  const teams = await sb(
    env,
    `teams?id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=*`
  )
  const team = (teams || []).find((t) => t.owner_profile_id && t.owner_profile_id !== id) || null
  if (!team) return null
  const membership = (memberships || []).find((m) => m.team_id === team.id)
  const owners = await sb(
    env,
    `profiles?id=eq.${encodeURIComponent(team.owner_profile_id)}&select=id,name,company,catalog_items,bio,banner,disabled,website,whatsapp,linkedin,youtube,x,facebook,instagram,tiktok`
  )
  const owner = owners?.[0]
  if (!owner || owner.disabled) return null

  const canShareCatalog = membership?.share_catalog === true
  const canShareBio = membership?.share_bio === true
  const canShareBanner = membership?.share_banner === true
  const canShareWebsite = membership?.share_website === true
  const canShareSocialLinks = membership?.share_social_links === true
  const canShareContacts = membership?.share_contacts === true
  const canShareCalendarCrm = membership?.share_calendar_crm === true

  const items = canShareCatalog
    ? normalizeCatalogItems(owner.catalog_items).filter((x) => x.active !== false)
    : null
  return {
    teamId: team.id,
    teamName: team.name || 'Team',
    ownerId: owner.id,
    ownerName: String(owner.name || owner.company || 'Team owner').trim() || 'Team owner',
    shareCatalog: canShareCatalog,
    shareBio: canShareBio,
    shareBanner: canShareBanner,
    shareWebsite: canShareWebsite,
    shareSocialLinks: canShareSocialLinks,
    shareContacts: canShareContacts,
    shareCalendarCrm: canShareCalendarCrm,
    catalogItems: items,
    bio: canShareBio ? (owner.bio || '') : null,
    banner: canShareBanner ? (owner.banner || '') : null,
    website: canShareWebsite ? (owner.website || '') : null,
    socialLinks: canShareSocialLinks
      ? {
          linkedin: owner.linkedin || '',
          youtube: owner.youtube || '',
          x: owner.x || '',
          facebook: owner.facebook || '',
          instagram: owner.instagram || '',
          tiktok: owner.tiktok || ''
        }
      : null
  }
}

/**
 * If profileId is an active member of a team with share_catalog, return the owner's catalog.
 * Owners always use their own catalog (not "shared").
 */
async function resolveSharedCatalogForProfile(env, profileId) {
  const shared = await resolveSharedTeamAssetsForProfile(env, profileId)
  if (!shared || !shared.shareCatalog) return null
  return {
    teamId: shared.teamId,
    teamName: shared.teamName,
    catalogOwnerId: shared.ownerId,
    sharedFromName: shared.ownerName,
    catalogItems: shared.catalogItems || []
  }
}

function cardRedirectSlug(card, fromSlug = '') {
  const target = String(card?.redirect_slug || '').trim()
  if (!target) return ''
  const current = String(fromSlug || card?.slug || '').trim()
  if (!current || target.toLowerCase() === current.toLowerCase()) return ''
  return target
}

function isProfileClaimed(profile) {
  if (!profile) return true
  if (profile.is_claimed === false || profile.isClaimed === false) return false
  const form = profile.checkin_form
  if (form && typeof form === 'object' && form._tap_is_claimed === false) return false
  return true
}

function cardContactPreset(card, profile = null) {
  if (!card || card.status === 'linked' || card.status === 'disabled') return null
  const fromProfile = !!(profile && card.status === 'unlinked')
  const preset = {
    name: String((fromProfile && profile.name) || card.contact_name || '').trim(),
    company: String((fromProfile && profile.company) || card.contact_company || '').trim(),
    phone: String((fromProfile && profile.phone) || card.contact_phone || '').trim(),
    workCell: String((fromProfile && profile.work_cell) || card.contact_work_cell || '').trim(),
    email: String((fromProfile && profile.email) || card.contact_email || '').trim(),
    title: String((fromProfile && profile.title) || card.contact_title || '').trim()
  }
  if (!preset.name && !preset.company && !preset.phone && !preset.workCell && !preset.email && !preset.title) {
    return null
  }
  return preset
}

function claimProfileFields(body, claimCard) {
  const contact = claimCard || {}
  const pick = (bodyVal, contactVal, max) => {
    if (bodyVal !== undefined && bodyVal !== null) return String(bodyVal).trim().slice(0, max)
    return String(contactVal || '').trim().slice(0, max)
  }
  const nameFromBody = String(body?.name || '').trim().slice(0, 160)
  return {
    name: nameFromBody || String(contact.contact_name || '').trim().slice(0, 160),
    company: pick(body?.company, contact.contact_company, 160),
    phone: pick(body?.phone, contact.contact_phone, 40),
    work_cell: pick(body?.workCell ?? body?.work_cell, contact.contact_work_cell, 80),
    title: pick(body?.title, contact.contact_title, 160)
  }
}

async function findTeamByOwnerCard(env, cardId) {
  const id = String(cardId || '').trim()
  if (!id) return null
  const rows = await sb(
    env,
    `teams?owner_card_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&limit=1`
  )
  return rows?.[0] || null
}

/** When the designated lead claims, attach them to the existing team instead of creating another. */
async function assignDesignatedLead(env, team, profile, card) {
  if (!team?.id || !profile?.id) return false
  if (team.owner_profile_id && team.owner_profile_id !== profile.id) return false
  const now = new Date().toISOString()
  const email = String(profile.login_email || profile.email || '').trim().toLowerCase()
  const role = normalizePersonalType(team.package_ceiling || 'executive_exclusive')
  if (!team.owner_profile_id) {
    const patched = await sb(
      env,
      `teams?id=eq.${encodeURIComponent(team.id)}&owner_profile_id=is.null`,
      {
        method: 'PATCH',
        body: {
          owner_profile_id: profile.id,
          owner_email: email,
          updated_at: now
        },
        prefer: 'return=representation'
      }
    )
    if (!patched?.length) return false
  }
  const existingMem = await sb(
    env,
    `team_members?team_id=eq.${encodeURIComponent(team.id)}&profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id&limit=1`
  )
  if (!existingMem?.length) {
    await sb(env, 'team_members', {
      method: 'POST',
      body: {
        id: uid('tmem'),
        team_id: team.id,
        profile_id: profile.id,
        card_id: card?.id || null,
        slug: card?.slug || '',
        role,
        status: 'active',
        invite_email: email,
        invited_by_profile_id: profile.id,
        invite_token: '',
        joined_at: now,
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })
  }
  return true
}

async function teamOwnerDisplayName(env, team) {
  if (team?.owner_profile_id) {
    const owners = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(team.owner_profile_id)}&select=name,company`
    )
    const fromProfile = String(owners?.[0]?.name || owners?.[0]?.company || '').trim()
    if (fromProfile) return fromProfile
  }
  if (team?.owner_card_id) {
    const leadCards = await sb(
      env,
      `cards?id=eq.${encodeURIComponent(team.owner_card_id)}&select=contact_name,contact_company`
    )
    const fromCard = String(leadCards?.[0]?.contact_name || leadCards?.[0]?.contact_company || '').trim()
    if (fromCard) return fromCard
  }
  return 'Team owner'
}

async function findPendingTeamInviteForCard(env, cardId, profileId = '') {
  let q =
    `team_members?deleted=eq.false&status=in.(pending_claim,invited)&select=*&order=created_at.desc&limit=5`
  if (cardId) q += `&card_id=eq.${encodeURIComponent(cardId)}`
  else if (profileId) q += `&profile_id=eq.${encodeURIComponent(profileId)}`
  else return null
  const rows = await sb(env, q)
  const row = rows?.[0]
  if (!row) return null
  const teams = await sb(
    env,
    `teams?id=eq.${encodeURIComponent(row.team_id)}&deleted=eq.false&select=*`
  )
  const team = teams?.[0]
  if (!team) return null
  const ownerName = await teamOwnerDisplayName(env, team)
  return {
    memberId: row.id,
    teamId: team.id,
    teamName: team.name || 'Team',
    ownerName,
    role: normalizePersonalType(row.role),
    status: row.status,
    ...teamIntegrationsFromRow(team)
  }
}

async function sendTeamInviteEmail(env, {
  to,
  inviteeName = '',
  teamName,
  ownerName,
  role,
  slug,
  pendingClaim = false
}) {
  if (!to || !String(to).includes('@')) return
  const roleLabel =
    role === 'executive_exclusive'
      ? 'Executive Exclusive'
      : role === 'business'
        ? 'Business'
        : 'Professional'
  const subject = pendingClaim
    ? `You've been invited to join ${teamName} on tap-na`
    : `${ownerName} invited you to ${teamName} on tap-na`
  const bodyHtml = pendingClaim
    ? `<p style="margin:0 0 8px;">When you claim card <strong>${escapeHtml(slug)}</strong>, you'll be asked to join <strong>${escapeHtml(teamName)}</strong> as <strong>${escapeHtml(roleLabel)}</strong>.</p>
       <p style="margin:12px 0 0;">Open your card link and complete signup to accept or decline.</p>`
    : `<p style="margin:0 0 8px;"><strong>${escapeHtml(ownerName)}</strong> invited you to join <strong>${escapeHtml(teamName)}</strong> as <strong>${escapeHtml(roleLabel)}</strong>.</p>
       <p style="margin:12px 0 0;"><a href="https://tapnam.com/team">Open Team</a> to accept or decline.</p>`
  await sendCloudflareEmail(env, {
    to,
    subject,
    html: transactionalShell({
      title: pendingClaim ? 'Team invite waiting' : 'Team invitation',
      intro: `Hi ${inviteeName || 'there'},`,
      bodyHtml,
      footerNote: 'Sent via tap-na teams.'
    }),
    text: [
      subject,
      pendingClaim
        ? `Claim card ${slug} to join ${teamName} as ${roleLabel}.`
        : `Open https://tapnam.com/team to respond.`
    ].join('\n')
  })
}

function isCrawler(ua = '') {
  return /bot|crawler|spider|slurp|facebookexternalhit|Facebot|WhatsApp|Twitterbot|LinkedInBot|Slackbot|Discordbot|TelegramBot|SkypeUriPreview|Applebot|Google-InspectionTool|preview/i.test(
    String(ua)
  )
}

function escapeHtml(s) {
  return String(s || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
}

/** Known bouncing / undeliverable mailboxes — never send transactional mail here. */
const BLOCKED_EMAILS = new Set(['admin@01'])

/** Real mailbox only — rejects placeholders and known bounce addresses. */
function isDeliverableEmail(value) {
  const email = String(value || '').trim().toLowerCase()
  if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return false
  if (BLOCKED_EMAILS.has(email)) return false
  // Internal / non-mailbox staff logins
  if (email.endsWith('@01') || email.endsWith('.local')) return false
  return true
}

/** Domains that look like a typo of a real inbox and bounce. */
const TYPO_EMAIL_DOMAINS = new Set([
  'gmal.com',
  'gmial.com',
  'gamil.com',
  'gnail.com',
  'gmaill.com',
  'gmai.com',
  'gmail.co',
  'gmail.con',
  'gmail.cm',
  'hotmal.com',
  'hotmial.com',
  'hotmil.com',
  'hotmail.co',
  'hotmail.con',
  'yahooo.com',
  'yaho.com',
  'yahoo.co',
  'yahoo.con',
  'outloo.com',
  'outlok.com',
  'outlook.co',
  'outlook.con',
  'icloud.co',
  'icloud.con',
  'live.co',
  'live.con'
])

/** Throwaway inboxes. Mail to these is not a real recipient. */
const DISPOSABLE_EMAIL_DOMAINS = new Set([
  'mailinator.com',
  'guerrillamail.com',
  'guerrillamail.net',
  'guerrillamail.org',
  'guerrillamail.biz',
  '10minutemail.com',
  '10minutemail.net',
  'tempmail.com',
  'temp-mail.org',
  'tempmailo.com',
  'yopmail.com',
  'yopmail.fr',
  'trashmail.com',
  'trashmail.de',
  'trash-mail.com',
  'getnada.com',
  'dispostable.com',
  'sharklasers.com',
  'grr.la',
  'maildrop.cc',
  'fakeinbox.com',
  'fakemail.net',
  'throwaway.email',
  'throwawaymail.com',
  'mailnesia.com',
  'tempail.com',
  'discard.email',
  'moakt.com',
  'emailondeck.com',
  'mintemail.com',
  'mytemp.email',
  'tmpmail.org',
  'tmpmail.net',
  'mailcatch.com',
  'spamgourmet.com',
  'spam4.me',
  'getairmail.com',
  'inboxkitten.com',
  'burnermail.io',
  'mailpoof.com',
  'mailnull.com',
  'tempinbox.com'
])

function emailDomain(email) {
  const at = String(email || '').lastIndexOf('@')
  return at >= 0 ? String(email).slice(at + 1).toLowerCase() : ''
}

function domainInList(domain, list) {
  const d = String(domain || '').toLowerCase()
  if (!d || !list) return false
  if (list.has(d)) return true
  const parts = d.split('.')
  if (parts.length > 2 && list.has(parts.slice(-2).join('.'))) return true
  return false
}

function undeliverableEmailError(blocked = []) {
  const err = new Error('This address cannot receive email')
  err.code = 'undeliverable'
  err.status = 400
  err.blocked = blocked
  return err
}

async function rememberEmailRecipient(env, email, status, reason, extra = {}) {
  const addr = String(email || '').trim().toLowerCase()
  if (!addr || !addr.includes('@')) return
  const now = new Date().toISOString()
  const body = {
    email: addr,
    status,
    reason: String(reason || '').slice(0, 300),
    checked_at: extra.checkedAt || now
  }
  if (extra.lastSentAt) body.last_sent_at = extra.lastSentAt
  try {
    await sb(env, 'email_recipients?on_conflict=email', {
      method: 'POST',
      body,
      prefer: 'resolution=merge-duplicates,return=minimal',
      skipErrorLog: true
    })
  } catch {
    /* delivery memory is best-effort */
  }
}

async function loadEmailRecipient(env, email) {
  const addr = String(email || '').trim().toLowerCase()
  if (!addr) return null
  try {
    const rows = await sb(
      env,
      `email_recipients?email=eq.${encodeURIComponent(addr)}&select=email,status,reason&limit=1`,
      { skipErrorLog: true }
    )
    return rows?.[0] || null
  } catch {
    return null
  }
}

/** True when the domain publishes a real MX. Null MX (".") does not count. */
async function domainHasMx(domain) {
  const url = `https://cloudflare-dns.com/dns-query?name=${encodeURIComponent(domain)}&type=MX`
  const res = await fetch(url, {
    headers: { Accept: 'application/dns-json' },
    signal: AbortSignal.timeout(4000)
  })
  if (!res.ok) {
    const err = new Error('mx_lookup_failed')
    err.transient = true
    throw err
  }
  const data = await res.json().catch(() => null)
  if (Number(data?.Status) === 3) return false
  const answers = Array.isArray(data?.Answer) ? data.Answer : []
  const mx = answers.filter((row) => Number(row.type) === 15)
  if (!mx.length) return false
  return mx.some((row) => {
    const host = String(row.data || '')
      .trim()
      .replace(/^\d+\s+/, '')
      .replace(/\.$/, '')
      .trim()
    return Boolean(host && host !== '.')
  })
}

/**
 * First send to an address checks syntax, typo domains, disposable inboxes, and MX.
 * A stored deliverable / undeliverable / bounced row is reused with no new lookup.
 * A failed DNS lookup stays unknown so a blip does not permanently block the address.
 */
async function screenEmailAddress(env, value) {
  const email = String(value || '').trim().toLowerCase()
  if (!email) return { email, status: 'undeliverable', reason: 'invalid_syntax' }
  if (!isDeliverableEmail(email)) {
    await rememberEmailRecipient(env, email, 'undeliverable', 'invalid_syntax')
    return { email, status: 'undeliverable', reason: 'invalid_syntax' }
  }
  const domain = emailDomain(email)
  if (domainInList(domain, TYPO_EMAIL_DOMAINS)) {
    await rememberEmailRecipient(env, email, 'undeliverable', 'typo_domain')
    return { email, status: 'undeliverable', reason: 'typo_domain' }
  }
  if (domainInList(domain, DISPOSABLE_EMAIL_DOMAINS)) {
    await rememberEmailRecipient(env, email, 'undeliverable', 'disposable_domain')
    return { email, status: 'undeliverable', reason: 'disposable_domain' }
  }
  const known = await loadEmailRecipient(env, email)
  if (
    known &&
    (known.status === 'deliverable' || known.status === 'undeliverable' || known.status === 'bounced')
  ) {
    return { email, status: known.status, reason: known.reason || '', known: true }
  }
  try {
    const ok = await domainHasMx(domain)
    if (!ok) {
      await rememberEmailRecipient(env, email, 'undeliverable', 'no_mx')
      return { email, status: 'undeliverable', reason: 'no_mx' }
    }
  } catch {
    return { email, status: 'unknown', reason: 'mx_lookup_failed' }
  }
  await rememberEmailRecipient(env, email, 'deliverable', 'mx_ok')
  return { email, status: 'deliverable', reason: 'mx_ok' }
}

async function rejectUndeliverableEmail(env, email) {
  const verdict = await screenEmailAddress(env, email)
  if (verdict.status === 'undeliverable' || verdict.status === 'bounced') {
    return bad('This address cannot receive email', 400)
  }
  return null
}

async function partitionEmailRecipients(env, rawTo) {
  const seen = new Set()
  const toList = []
  const blocked = []
  for (const item of rawTo) {
    const email = String(item || '').trim().toLowerCase()
    if (!email || seen.has(email)) continue
    seen.add(email)
    const verdict = await screenEmailAddress(env, email)
    if (verdict.status === 'undeliverable' || verdict.status === 'bounced') blocked.push(email)
    else toList.push(email)
  }
  return { toList, blocked }
}

async function finalizeEmailDelivery(env, toList, permanentBounces) {
  const bounced = new Map()
  for (const item of Array.isArray(permanentBounces) ? permanentBounces : []) {
    if (typeof item === 'string') {
      const email = item.trim().toLowerCase()
      if (email) bounced.set(email, 'permanent_bounce')
      continue
    }
    const email = String(item?.email || item?.address || '')
      .trim()
      .toLowerCase()
    if (!email) continue
    bounced.set(email, String(item?.reason || item?.message || 'permanent_bounce').slice(0, 300))
  }
  const now = new Date().toISOString()
  for (const email of toList) {
    if (bounced.has(email)) {
      await rememberEmailRecipient(env, email, 'bounced', bounced.get(email), { checkedAt: now })
    } else {
      await rememberEmailRecipient(env, email, 'deliverable', 'accepted', {
        checkedAt: now,
        lastSentAt: now
      })
    }
  }
  return [...bounced.keys()]
}

function defaultEmailFrom(env) {
  return String(env.EMAIL_FROM || env.RESEND_FROM || 'tap-na <welcome@tapnam.com>').trim()
}

/** Alerts only (sign-in notices) — keep transactional mail on tapnam.com */
function alertEmailFrom(env) {
  return String(env.EMAIL_ALERT_FROM || 'tap-na <welcome@mail.tapnam.com>').trim()
}

function defaultEmailReplyTo(env) {
  return String(env.EMAIL_REPLY_TO || 'welcome@tapnam.com').trim()
}

/** Parse "Name <addr@domain>" or plain address into CF Email Sending shapes. */
function parseEmailFrom(raw) {
  const s = String(raw || '').trim()
  const m = s.match(/^(.*)<([^>]+)>$/)
  if (m) {
    const name = m[1].trim().replace(/^"|"$/g, '')
    const address = m[2].trim()
    return {
      string: name ? `${name} <${address}>` : address,
      binding: name ? { email: address, name } : { email: address },
      rest: name ? { address, name } : { address }
    }
  }
  return {
    string: s,
    binding: { email: s },
    rest: { address: s }
  }
}

function guessMimeType(filename = '') {
  const lower = String(filename).toLowerCase()
  if (lower.endsWith('.pdf')) return 'application/pdf'
  if (lower.endsWith('.png')) return 'image/png'
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg'
  if (lower.endsWith('.gif')) return 'image/gif'
  if (lower.endsWith('.webp')) return 'image/webp'
  if (lower.endsWith('.csv')) return 'text/csv'
  if (lower.endsWith('.txt')) return 'text/plain'
  if (lower.endsWith('.ics')) return 'text/calendar'
  return 'application/octet-stream'
}

function utf8ToBase64(str) {
  const bytes = new TextEncoder().encode(String(str || ''))
  let binary = ''
  for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i])
  return btoa(binary)
}

function pdfEscapeText(value) {
  return String(value || '')
    .replace(/\\/g, '\\\\')
    .replace(/\(/g, '\\(')
    .replace(/\)/g, '\\)')
}

/** Minimal single-page PDF (Helvetica) for shop quotes without browser deps. */
function buildSimplePdfBase64(title, lines = []) {
  const allLines = [String(title || 'Document').slice(0, 80), '', ...(Array.isArray(lines) ? lines : [])]
    .map((l) => pdfEscapeText(l).slice(0, 95))
    .slice(0, 45)
  const ops = ['BT', '/F1 11 Tf', '50 750 Td']
  allLines.forEach((line, i) => {
    if (i === 0) {
      ops.push('/F1 16 Tf', `(${line}) Tj`, '/F1 10 Tf')
    } else if (i === 1 && line === '') {
      ops.push('0 -18 Td')
    } else {
      ops.push(`0 -14 Td (${line}) Tj`)
    }
  })
  ops.push('ET')
  const stream = ops.join('\n')
  const objs = []
  objs.push('1 0 obj<< /Type /Catalog /Pages 2 0 R >>endobj\n')
  objs.push('2 0 obj<< /Type /Pages /Kids [3 0 R] /Count 1 >>endobj\n')
  objs.push(
    '3 0 obj<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>endobj\n'
  )
  objs.push('4 0 obj<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>endobj\n')
  objs.push(`5 0 obj<< /Length ${stream.length} >>stream\n${stream}\nendstream\nendobj\n`)
  let pdf = '%PDF-1.4\n'
  const offsets = [0]
  for (const o of objs) {
    offsets.push(pdf.length)
    pdf += o
  }
  const xrefStart = pdf.length
  pdf += `xref\n0 ${objs.length + 1}\n`
  pdf += '0000000000 65535 f \n'
  for (let i = 1; i < offsets.length; i++) {
    pdf += String(offsets[i]).padStart(10, '0') + ' 00000 n \n'
  }
  pdf += `trailer<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n${xrefStart}\n%%EOF`
  return utf8ToBase64(pdf)
}

function icsEscape(value) {
  return String(value || '')
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\r?\n/g, '\\n')
}

function formatIcsUtc(date) {
  const d = date instanceof Date ? date : new Date(date)
  const pad = (n) => String(n).padStart(2, '0')
  return (
    d.getUTCFullYear() +
    pad(d.getUTCMonth() + 1) +
    pad(d.getUTCDate()) +
    'T' +
    pad(d.getUTCHours()) +
    pad(d.getUTCMinutes()) +
    pad(d.getUTCSeconds()) +
    'Z'
  )
}

/** Build a METHOD:REQUEST calendar invite (.ics) for both parties. */
function buildMeetingIcs({
  uid,
  title,
  description,
  startIso,
  durationMinutes = 30,
  organizerName,
  organizerEmail,
  attendeeName,
  attendeeEmail,
  location = ''
}) {
  const start = new Date(startIso)
  if (Number.isNaN(start.getTime())) throw new Error('Invalid meeting start time')
  const end = new Date(start.getTime() + Math.max(15, Number(durationMinutes) || 30) * 60 * 1000)
  const stamp = formatIcsUtc(new Date())
  const dtStart = formatIcsUtc(start)
  const dtEnd = formatIcsUtc(end)
  const orgMail = String(organizerEmail || '').trim().toLowerCase()
  const attMail = String(attendeeEmail || '').trim().toLowerCase()
  const lines = [
    'BEGIN:VCALENDAR',
    'PRODID:-//tap-na//Meetings//EN',
    'VERSION:2.0',
    'CALSCALE:GREGORIAN',
    'METHOD:REQUEST',
    'BEGIN:VEVENT',
    `UID:${icsEscape(uid)}@tapnam.com`,
    `DTSTAMP:${stamp}`,
    `DTSTART:${dtStart}`,
    `DTEND:${dtEnd}`,
    `SUMMARY:${icsEscape(title)}`,
    `DESCRIPTION:${icsEscape(description)}`,
    location ? `LOCATION:${icsEscape(location)}` : '',
    orgMail
      ? `ORGANIZER;CN=${icsEscape(organizerName || orgMail)}:mailto:${orgMail}`
      : '',
    orgMail
      ? `ATTENDEE;CN=${icsEscape(organizerName || orgMail)};ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED;RSVP=FALSE:mailto:${orgMail}`
      : '',
    attMail
      ? `ATTENDEE;CN=${icsEscape(attendeeName || attMail)};ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:${attMail}`
      : '',
    'STATUS:CONFIRMED',
    'SEQUENCE:0',
    'TRANSP:OPAQUE',
    'END:VEVENT',
    'END:VCALENDAR'
  ].filter(Boolean)
  return lines.join('\r\n') + '\r\n'
}

function meetingInviteAttachment(icsText) {
  return {
    filename: 'meeting-invite.ics',
    content: utf8ToBase64(icsText),
    type: 'text/calendar; method=REQUEST',
    contentType: 'text/calendar; method=REQUEST'
  }
}

function meetingWindow(startIso, durationMinutes = 30) {
  const start = new Date(startIso)
  if (Number.isNaN(start.getTime())) throw new Error('Invalid meeting start time')
  const minutes = Math.max(15, Number(durationMinutes) || 30)
  const end = new Date(start.getTime() + minutes * 60 * 1000)
  return { start, end, minutes }
}

function googleCalendarUrl({ title, details, location, startIso, durationMinutes = 30 }) {
  const { start, end } = meetingWindow(startIso, durationMinutes)
  const params = new URLSearchParams({
    action: 'TEMPLATE',
    text: String(title || 'Meeting'),
    dates: `${formatIcsUtc(start)}/${formatIcsUtc(end)}`,
    details: String(details || ''),
    location: String(location || '')
  })
  return `https://calendar.google.com/calendar/render?${params.toString()}`
}

const OUTLOOK_CALENDAR_URL =
  'https://outlook.cloud.microsoft/calendar/view/workweek?deeplink=mail%2F'

function outlookCalendarUrl() {
  return OUTLOOK_CALENDAR_URL
}

async function meetingInviteToken(env, meetingId) {
  const secret = String(env.SUPABASE_SERVICE_ROLE_KEY || env.EMAIL_API_TOKEN || 'tap-na-meeting-ics').slice(0, 80)
  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  )
  const sig = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`meeting-ics:${meetingId}`))
  return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, '0')).join('').slice(0, 20)
}

function tokensMatch(a, b) {
  const left = String(a || '')
  const right = String(b || '')
  if (!left || left.length !== right.length) return false
  let diff = 0
  for (let i = 0; i < left.length; i++) diff |= left.charCodeAt(i) ^ right.charCodeAt(i)
  return diff === 0
}

function meetingInviteIcsUrl(meetingId, token) {
  return `${CANONICAL_ORIGIN}/api/meetings/${encodeURIComponent(meetingId)}/invite.ics?t=${encodeURIComponent(token)}`
}

function uniqueEmails(...values) {
  const out = []
  for (const value of values) {
    const email = String(value || '').trim().toLowerCase()
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) continue
    if (!out.includes(email)) out.push(email)
  }
  return out
}

function ownerNotifyEmails(owner) {
  return uniqueEmails(owner?.email, owner?.login_email)
}

const CRM_APP_URLS = {
  salesforce: 'https://login.salesforce.com',
  zoho: 'https://crm.zoho.com',
  hubspot: 'https://app.hubspot.com/contacts',
  odoo: 'https://www.odoo.com/app/crm',
  sage: 'https://www.sage.com'
}

const CRM_LOGOS = {
  salesforce: `${CANONICAL_ORIGIN}/images/email/crm-salesforce.png`,
  zoho: `${CANONICAL_ORIGIN}/images/email/crm-zoho.png`,
  hubspot: `${CANONICAL_ORIGIN}/images/email/crm-hubspot.png`,
  odoo: `${CANONICAL_ORIGIN}/images/email/crm-odoo.png`,
  sage: `${CANONICAL_ORIGIN}/images/email/crm-sage.png`,
  other: `${CANONICAL_ORIGIN}/images/email/crm-other.png`
}

const CRM_LABELS = {
  salesforce: 'Salesforce',
  zoho: 'Zoho',
  hubspot: 'HubSpot',
  odoo: 'Odoo',
  sage: 'Sage',
  other: 'Others'
}

function parseTeamIntegrationsFromBody(body) {
  const meetingTool = String(body?.meetingTool || body?.meeting_tool || '')
    .trim()
    .toLowerCase()
  const usesCrm = !!(body?.usesCrm ?? body?.uses_crm)
  const crmProvider = String(body?.crmProvider || body?.crm_provider || '')
    .trim()
    .toLowerCase()
  const crmOther = String(body?.crmOther || body?.crm_other || '').trim().slice(0, 80)
  const meetingOk = meetingTool === 'google' || meetingTool === 'microsoft' || meetingTool === 'apple'
  const crmOk = !usesCrm || ['salesforce', 'zoho', 'hubspot', 'odoo', 'sage', 'other'].includes(crmProvider)
  return {
    meetingTool: meetingOk ? meetingTool : '',
    usesCrm,
    crmProvider: usesCrm && crmOk ? crmProvider : '',
    crmOther: usesCrm && crmProvider === 'other' ? crmOther : '',
    meetingOk,
    crmOk
  }
}

async function applyTeamIntegrations(env, teamId, integrations) {
  if (!teamId) return
  await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}`, {
    method: 'PATCH',
    body: {
      meeting_tool: integrations.meetingTool || '',
      uses_crm: !!integrations.usesCrm,
      crm_provider: integrations.crmProvider || '',
      crm_other: integrations.crmOther || '',
      updated_at: new Date().toISOString()
    },
    prefer: 'return=minimal'
  })
}

async function teamIntegrationsForProfile(env, profileId) {
  const id = String(profileId || '').trim()
  if (!id) return null
  const mems = await sb(
    env,
    `team_members?profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false&status=eq.active&select=team_id,share_calendar_crm&limit=10`
  )
  const teamIds = [...new Set((mems || []).map((m) => m.team_id).filter(Boolean))]
  if (!teamIds.length) {
    const owned = await sb(
      env,
      `teams?owner_profile_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&limit=1`
    )
    return owned?.[0] ? mapTeamRow(owned[0]) : null
  }
  const teams = await sb(
    env,
    `teams?id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=*`
  )
  const ownedTeam = (teams || []).find((t) => t.owner_profile_id === id)
  if (ownedTeam) return mapTeamRow(ownedTeam)

  const activeMem = (mems || []).find((m) => m.share_calendar_crm === true)
  if (!activeMem) return null

  const memberTeam = (teams || []).find((t) => t.id === activeMem.team_id)
  if (!memberTeam) return null
  return mapTeamRow(memberTeam)
}

function calendarButtonRow(href, logoSrc, label) {
  const img = logoSrc
    ? `<img src="${escapeHtml(logoSrc)}" width="22" height="22" alt="" style="display:inline-block;width:22px;height:22px;vertical-align:middle;margin-right:10px;border:0;" />`
    : ''
  return `<p style="margin:0 0 10px;"><a href="${escapeHtml(href)}" style="display:inline-block;padding:10px 14px;border:1px solid #ddd;border-radius:10px;color:#111;text-decoration:none;font-size:14px;font-weight:700;line-height:22px;">${img}<span style="vertical-align:middle;">${escapeHtml(label)}</span></a></p>`
}

function calendarAddLinksHtml({ googleUrl, outlookUrl, icsUrl, meetingTool = '', isTeam = false }) {
  const gmailLogo = `${CANONICAL_ORIGIN}/images/email/gmail.png`
  const outlookLogo = `${CANONICAL_ORIGIN}/images/email/outlook.png`
  const rows = []
  if (isTeam && meetingTool === 'microsoft') {
    rows.push(calendarButtonRow(outlookUrl, outlookLogo, 'Outlook'))
  } else if (isTeam && meetingTool === 'google') {
    rows.push(calendarButtonRow(googleUrl, gmailLogo, 'Google Calendar'))
  } else if (isTeam && meetingTool === 'apple') {
    rows.push(calendarButtonRow(icsUrl, '', 'Apple Calendar'))
  } else if (isTeam) {
    rows.push(calendarButtonRow(googleUrl, gmailLogo, 'Google Calendar'))
    rows.push(calendarButtonRow(outlookUrl, outlookLogo, 'Outlook'))
  }
  rows.push(calendarButtonRow(icsUrl, '', 'Add to calendar'))
  return `
  <p style="margin:16px 0 10px;font-weight:700;">Add to your calendar</p>
  ${rows.join('')}`
}

function calendarAddLinksText({ googleUrl, outlookUrl, icsUrl, meetingTool = '', isTeam = false }) {
  const lines = ['Add to your calendar']
  if (isTeam && meetingTool === 'microsoft') lines.push(`Outlook: ${outlookUrl}`)
  else if (isTeam && meetingTool === 'google') lines.push(`Google Calendar: ${googleUrl}`)
  else if (isTeam && meetingTool === 'apple') lines.push(`Apple Calendar: ${icsUrl}`)
  else if (isTeam) {
    lines.push(`Google Calendar: ${googleUrl}`)
    lines.push(`Outlook: ${outlookUrl}`)
  }
  lines.push(`Add to calendar: ${icsUrl}`)
  return lines.join('\n')
}

function crmAddLinksHtml({ usesCrm, crmProvider, crmOther, vcfUrl }) {
  if (!usesCrm || !crmProvider) return ''
  const label =
    crmProvider === 'other'
      ? String(crmOther || 'Others').trim() || 'Others'
      : CRM_LABELS[crmProvider] || 'CRM'
  const href = CRM_APP_URLS[crmProvider] || vcfUrl
  if (!href) return ''
  const logo = CRM_LOGOS[crmProvider] || CRM_LOGOS.other
  return `
  <p style="margin:16px 0 10px;font-weight:700;">Add to your CRM</p>
  ${calendarButtonRow(href, logo, label)}`
}

function crmAddLinksText({ usesCrm, crmProvider, crmOther, vcfUrl }) {
  if (!usesCrm || !crmProvider) return ''
  const label =
    crmProvider === 'other'
      ? String(crmOther || 'Others').trim() || 'Others'
      : CRM_LABELS[crmProvider] || 'CRM'
  const href = CRM_APP_URLS[crmProvider] || vcfUrl
  if (!href) return ''
  return ['Add to your CRM', `${label}: ${href}`].join('\n')
}

function contactAddLinkHtml(vcfUrl) {
  if (!vcfUrl) return ''
  return `
  <p style="margin:16px 0 10px;font-weight:700;">Guest contact</p>
  ${calendarButtonRow(vcfUrl, '', 'Add contact')}`
}

function contactAddLinkText(vcfUrl) {
  if (!vcfUrl) return ''
  return ['Guest contact', `Add contact: ${vcfUrl}`].join('\n')
}

function buildGuestVcard({ name, email, phone, note }) {
  const esc = (v) => String(v || '').replace(/\\/g, '\\\\').replace(/,/g, '\\,').replace(/;/g, '\\;').replace(/\n/g, '\\n')
  return [
    'BEGIN:VCARD',
    'VERSION:3.0',
    `FN:${esc(name)}`,
    name ? `N:${esc(name)};;;;` : '',
    email ? `EMAIL;TYPE=INTERNET:${esc(email)}` : '',
    phone ? `TEL;TYPE=CELL:${esc(phone)}` : '',
    note ? `NOTE:${esc(note)}` : '',
    'END:VCARD'
  ]
    .filter(Boolean)
    .join('\r\n') + '\r\n'
}

function meetingContactVcfUrl(meetingId, token) {
  return `${CANONICAL_ORIGIN}/api/meetings/${encodeURIComponent(meetingId)}/contact.vcf?t=${encodeURIComponent(token)}`
}

function meetingInvitePayload({
  id,
  owner,
  guestName,
  guestEmail,
  guestPhone,
  message,
  preferredAt
}) {
  const ownerName = String(owner?.name || owner?.company || 'tap-na host').trim() || 'tap-na host'
  const ownerEmails = ownerNotifyEmails(owner)
  const ownerEmail = ownerEmails[0] || ''
  const location = String(owner?.address || '').trim() || 'To be confirmed'
  const title = `Meeting with ${ownerName}`
  const description = [
    message ? `Message: ${message}` : '',
    guestPhone ? `Guest phone: ${guestPhone}` : '',
    guestName ? `Guest: ${guestName}` : '',
    guestEmail ? `Guest email: ${guestEmail}` : '',
    `Booked via tap-na · ${CANONICAL_ORIGIN}/meetings`
  ]
    .filter(Boolean)
    .join('\n')
  return {
    ownerName,
    ownerEmail,
    ownerEmails,
    location,
    title,
    description,
    ics: buildMeetingIcs({
      uid: id,
      title,
      description,
      startIso: preferredAt,
      durationMinutes: 30,
      organizerName: ownerName,
      organizerEmail: ownerEmail || 'welcome@tapnam.com',
      attendeeName: guestName,
      attendeeEmail: guestEmail,
      location
    })
  }
}


function base64ToArrayBuffer(b64) {
  const cleaned = String(b64 || '').replace(/\s+/g, '')
  const bin = atob(cleaned)
  const bytes = new Uint8Array(bin.length)
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i)
  return bytes.buffer
}

function normalizeAttachmentList(rawAttachments) {
  const out = []
  for (const item of (Array.isArray(rawAttachments) ? rawAttachments : []).slice(0, 5)) {
    const filename = String(item?.filename || '').trim().slice(0, 120)
    const content = String(item?.content || '').replace(/\s+/g, '')
    if (!filename || !content) continue
    if (content.length > 6_000_000) {
      throw new Error(`Attachment too large: ${filename}`)
    }
    const type = String(item?.type || item?.contentType || guessMimeType(filename))
    const disposition = item?.content_id || item?.contentId ? 'inline' : 'attachment'
    const contentId = String(item?.content_id || item?.contentId || '').slice(0, 80)
    out.push({ filename, content, type, disposition, contentId })
  }
  return out
}

/**
 * Send transactional email via Cloudflare Email Sending.
 * Prefers Workers EMAIL binding; falls back to REST API with CLOUDFLARE_API_TOKEN.
 */
async function sendCloudflareEmail(env, opts = {}) {
  const rawTo = Array.isArray(opts.to)
    ? opts.to.map((x) => String(x || '').trim()).filter(Boolean)
    : String(opts.to || '')
        .split(',')
        .map((x) => x.trim())
        .filter(Boolean)
  const { toList, blocked } = await partitionEmailRecipients(env, rawTo)
  const subject = String(opts.subject || '').trim()
  const html = opts.html != null ? String(opts.html) : ''
  const text = opts.text != null ? String(opts.text) : ''
  if (!toList.length) {
    if (blocked.length) {
      if (opts.silentSkip) {
        return {
          ok: true,
          skipped: true,
          reason: 'undeliverable',
          blocked,
          message: 'This address cannot receive email'
        }
      }
      throw undeliverableEmailError(blocked)
    }
    throw new Error('to is required')
  }
  if (!subject) throw new Error('subject is required')
  if (!html && !text) throw new Error('html or text is required')

  const fromParsed = parseEmailFrom(opts.from || defaultEmailFrom(env))
  const replyToRaw = opts.replyTo || opts.reply_to || defaultEmailReplyTo(env)
  const attachments = normalizeAttachmentList(opts.attachments)

  // 1) Workers binding
  if (env.EMAIL && typeof env.EMAIL.send === 'function') {
    const payload = {
      to: toList.length === 1 ? toList[0] : toList,
      from: fromParsed.binding,
      subject,
      ...(html ? { html } : {}),
      ...(text ? { text } : {})
    }
    if (replyToRaw) {
      const rt = parseEmailFrom(replyToRaw)
      payload.replyTo = rt.binding.email
    }
    if (attachments.length) {
      payload.attachments = attachments.map((a) => ({
        filename: a.filename,
        content: base64ToArrayBuffer(a.content),
        type: a.type,
        disposition: a.disposition,
        ...(a.contentId ? { contentId: a.contentId } : {})
      }))
    }
    const result = await env.EMAIL.send(payload)
    const bounced = await finalizeEmailDelivery(
      env,
      toList,
      result?.permanent_bounces || result?.permanentBounces
    )
    if (bounced.length >= toList.length) {
      if (opts.silentSkip) {
        return {
          ok: true,
          skipped: true,
          reason: 'bounced',
          blocked: bounced,
          provider: 'cloudflare-binding',
          message: 'This address cannot receive email'
        }
      }
      throw undeliverableEmailError(bounced)
    }
    return {
      ok: true,
      id: result?.messageId || result?.id || '',
      provider: 'cloudflare-binding',
      raw: result,
      ...(blocked.length ? { blocked } : {})
    }
  }

  // 2) REST API fallback
  const token = String(env.EMAIL_API_TOKEN || env.CLOUDFLARE_API_TOKEN || '').trim()
  const accountId = String(env.CLOUDFLARE_ACCOUNT_ID || '90cfcc1f7ec6362997f8b063c094c308').trim()
  if (!token) throw new Error('Email is not configured (missing EMAIL binding and EMAIL_API_TOKEN)')

  const body = {
    to: toList.length === 1 ? toList[0] : toList,
    from: fromParsed.rest,
    subject,
    ...(html ? { html } : {}),
    ...(text ? { text } : {})
  }
  if (replyToRaw) {
    const rt = parseEmailFrom(replyToRaw)
    body.reply_to = rt.rest.address
  }
  if (attachments.length) {
    body.attachments = attachments.map((a) => ({
      filename: a.filename,
      content: a.content,
      type: a.type,
      disposition: a.disposition,
      ...(a.contentId ? { content_id: a.contentId } : {})
    }))
  }

  const res = await fetch(
    `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(accountId)}/email/sending/send`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify(body)
    }
  )
  const data = await res.json().catch(() => ({}))
  if (!res.ok || data?.success === false) {
    const err =
      data?.errors?.[0]?.message ||
      data?.messages?.[0]?.message ||
      data?.error ||
      `Cloudflare Email HTTP ${res.status}`
    const e = new Error(String(err))
    e.status = res.status
    e.data = data
    throw e
  }
  const bounced = await finalizeEmailDelivery(env, toList, data?.result?.permanent_bounces)
  if (bounced.length >= toList.length) {
    if (opts.silentSkip) {
      return {
        ok: true,
        skipped: true,
        reason: 'bounced',
        blocked: bounced,
        provider: 'cloudflare-rest',
        message: 'This address cannot receive email'
      }
    }
    throw undeliverableEmailError(bounced)
  }
  return {
    ok: true,
    id: data?.result?.message_id || data?.result?.id || '',
    provider: 'cloudflare-rest',
    delivered: data?.result?.delivered || [],
    queued: data?.result?.queued || [],
    permanent_bounces: data?.result?.permanent_bounces || [],
    raw: data,
    ...(blocked.length ? { blocked } : {})
  }
}

function transactionalShell({ title, intro, bodyHtml, footerNote }) {
  return `
<!DOCTYPE html>
<html>
<body style="font-family:Arial,sans-serif;color:#111;line-height:1.5;max-width:560px;margin:0 auto;padding:24px;">
  <h1 style="font-size:20px;margin:0 0 4px;">tap-na</h1>
  <p style="margin:0 0 20px;color:#555;font-size:13px;">Powered by tapnam.com</p>
  <h2 style="font-size:18px;margin:0 0 8px;">${escapeHtml(title)}</h2>
  ${intro ? `<p style="margin:0 0 16px;color:#555;font-size:14px;">${escapeHtml(intro)}</p>` : ''}
  ${bodyHtml || ''}
  ${footerNote ? `<p style="font-size:12px;color:#777;margin:24px 0 0;">${escapeHtml(footerNote)}</p>` : ''}
</body>
</html>`.trim()
}

function insuranceAssetUrl(path) {
  const raw = String(path || '').trim()
  if (!raw) return `${INSURANCE_ASSET_BASE}/msti/MSTI-Logo-Primary.png`
  if (/^https?:\/\//i.test(raw)) return raw
  return `${INSURANCE_ASSET_BASE}${raw.startsWith('/') ? raw : `/${raw}`}`
}

function insuranceQuoteEmailHtml({ title, intro, product, categoryLabel, details, ctaUrl, footerNote }) {
  const onDark = product?.logoOnDark === true
  const productLogo = insuranceAssetUrl(product?.logo)
  const stripBg = onDark ? '#c8102e' : '#ffffff'
  const nameColor = onDark ? '#ffffff' : '#111111'
  const catColor = onDark ? '#f7c9d0' : '#666666'
  const rows = (Array.isArray(details) ? details : []).filter((row) => row && row.label)
  const rowsHtml = rows
    .map((row, i) => {
      const bg = i % 2 === 0 ? '#f7f7f7' : '#ffffff'
      return `<tr>
        <td style="padding:10px 12px;font-size:12px;color:#666;width:38%;border-bottom:1px solid #eee;background:${bg};">${escapeHtml(row.label)}</td>
        <td style="padding:10px 12px;font-size:14px;color:#111;border-bottom:1px solid #eee;background:${bg};">${row.html ? row.html : escapeHtml(row.value || '—')}</td>
      </tr>`
    })
    .join('')
  const cta = ctaUrl
    ? `<tr><td style="padding:16px 24px 8px;">
        <a href="${escapeHtml(ctaUrl)}" style="display:inline-block;background:#c8102e;color:#ffffff;text-decoration:none;font-size:13px;font-weight:bold;padding:12px 20px;border-radius:999px;">View product</a>
      </td></tr>`
    : ''
  return `
<!DOCTYPE html>
<html>
<body style="margin:0;padding:0;background:#ececec;font-family:Arial,Helvetica,sans-serif;">
  <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#ececec;padding:24px 12px;">
    <tr>
      <td align="center">
        <table role="presentation" width="560" cellspacing="0" cellpadding="0" style="max-width:560px;width:100%;background:#ffffff;border-radius:12px;overflow:hidden;">
          <tr>
            <td style="background:#c8102e;padding:20px 24px;text-align:center;">
              <img src="${insuranceAssetUrl('/msti/MSTI-Logo-White.png')}" alt="Momentum Short-Term Insurance" width="180" style="display:inline-block;max-width:180px;height:auto;border:0;">
            </td>
          </tr>
          <tr>
            <td style="padding:24px 24px 8px;">
              <h1 style="margin:0 0 8px;font-size:20px;line-height:1.3;color:#111;">${escapeHtml(title)}</h1>
              ${intro ? `<p style="margin:0;font-size:14px;line-height:1.5;color:#555;">${escapeHtml(intro)}</p>` : ''}
            </td>
          </tr>
          <tr>
            <td style="padding:16px 24px;">
              <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:${stripBg};border:1px solid ${onDark ? '#c8102e' : '#e5e5e5'};border-radius:10px;">
                <tr>
                  <td style="padding:18px 16px;text-align:center;">
                    <img src="${productLogo}" alt="${escapeHtml(product?.label || 'Product')}" width="200" style="display:inline-block;max-width:200px;max-height:72px;height:auto;border:0;">
                    <p style="margin:12px 0 0;font-size:16px;font-weight:bold;color:${nameColor};">${escapeHtml(product?.label || '')}</p>
                    ${categoryLabel ? `<p style="margin:4px 0 0;font-size:12px;letter-spacing:0.04em;text-transform:uppercase;color:${catColor};">${escapeHtml(categoryLabel)}</p>` : ''}
                  </td>
                </tr>
              </table>
            </td>
          </tr>
          ${rowsHtml ? `<tr><td style="padding:0 24px 8px;">
            <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="border:1px solid #eee;border-radius:10px;overflow:hidden;">${rowsHtml}</table>
          </td></tr>` : ''}
          ${cta}
          <tr>
            <td style="padding:20px 24px 8px;text-align:center;">
              <img src="${insuranceAssetUrl('/msti/MSTI-Logo-Primary.png')}" alt="Momentum Short-Term Insurance" width="120" style="display:inline-block;max-width:120px;height:auto;border:0;">
            </td>
          </tr>
          <tr>
            <td style="padding:8px 24px 24px;text-align:center;">
              <p style="margin:0;font-size:11px;color:#888;">${escapeHtml(footerNote || 'Sent via tap-na · tapnam.com')}</p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`.trim()
}

async function sendWelcomeEmail(env, { email, name, cardType }) {
  const display = String(name || '').trim() || 'there'
  const kind = cardType === 'table' ? 'business' : 'personal'
  const html = transactionalShell({
    title: 'Welcome to tap-na',
    intro: `Hi ${display}, your ${kind} account is ready.`,
    bodyHtml: `
      <p style="margin:0 0 12px;">You can log in anytime at <a href="https://tapnam.com/login">tapnam.com/login</a>.</p>
      <p style="margin:0;">Edit your profile, share your NFC link, and start connecting.</p>`,
    footerNote: 'If you did not create this account, you can ignore this email.'
  })
  const text = [
    `Welcome to tap-na`,
    ``,
    `Hi ${display}, your ${kind} account is ready.`,
    `Log in: https://tapnam.com/login`,
    ``,
    `If you did not create this account, ignore this email.`
  ].join('\n')
  return sendCloudflareEmail(env, {
    to: email,
    subject: 'Welcome to tap-na',
    html,
    text,
    silentSkip: true
  })
}

async function sendLoginAlertEmail(env, { email, name }) {
  const to = String(email || '').trim().toLowerCase()
  if (!isDeliverableEmail(to)) {
    return { skipped: true, reason: 'undeliverable_email' }
  }
  const display = String(name || '').trim() || 'there'
  const when = new Date().toUTCString()
  const html = transactionalShell({
    title: 'New sign-in',
    intro: `Hi ${display}, someone just signed in to your tap-na account.`,
    bodyHtml: `<p style="margin:0;">Time (UTC): <strong>${escapeHtml(when)}</strong></p>`,
    footerNote: 'If this was not you, change your password from Profile after logging in.'
  })
  const text = `New sign-in to tap-na\n\nHi ${display},\nSomeone signed in at ${when} UTC.\nIf this was not you, change your password.`
  return sendCloudflareEmail(env, {
    to,
    from: alertEmailFrom(env),
    replyTo: defaultEmailReplyTo(env) || 'welcome@tapnam.com',
    subject: 'tap-na sign-in alert',
    html,
    text,
    silentSkip: true
  })
}

/** Must match web app/src/lib/profileStore.js hashPassword */
function hashPassword(password) {
  let str = 'tapna|' + String(password || '')
  let hash = 2166136261
  for (let i = 0; i < str.length; i++) {
    hash ^= str.charCodeAt(i)
    hash = Math.imul(hash, 16777619)
  }
  return ('00000000' + (hash >>> 0).toString(16)).slice(-8)
}

function generateTempPassword(length = 10) {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
  const bytes = new Uint8Array(length)
  crypto.getRandomValues(bytes)
  let out = ''
  for (let i = 0; i < length; i++) out += alphabet[bytes[i] % alphabet.length]
  return out
}

async function sendPasswordResetEmail(env, { email, name, password }) {
  const display = String(name || '').trim() || 'there'
  const loginEmail = String(email || '').trim().toLowerCase()
  const loginUrl = `https://tapnam.com/login?email=${encodeURIComponent(loginEmail)}`
  const html = transactionalShell({
    title: 'Password reset',
    intro: `Hi ${display}, use this temporary password to sign in, then change it in Edit profile.`,
    bodyHtml: `
      <p style="margin:0 0 12px;">Your previous password cannot be emailed (it is not stored in plain text). A temporary password is set for your account:</p>
      <p style="margin:0 0 8px;"><strong>Login email:</strong> ${escapeHtml(loginEmail)}</p>
      <p style="margin:0 0 16px;"><strong>Temporary password:</strong> ${escapeHtml(String(password || ''))}</p>
      <p style="margin:0 0 12px;"><strong>Login:</strong> <a href="${loginUrl}">${escapeHtml(loginUrl)}</a></p>
      <p style="margin:0;">After you log in, open <strong>Edit profile</strong> → <strong>Change password</strong> to set a new password.</p>`,
    footerNote: 'If you did not request this, sign in with the temporary password and change it immediately.'
  })
  const text = [
    'tap-na password reset',
    '',
    `Hi ${display},`,
    'Your previous password cannot be emailed. A temporary password is set for your account:',
    '',
    `Login email: ${loginEmail}`,
    `Temporary password: ${password || ''}`,
    '',
    `Login: ${loginUrl}`,
    '',
    'After you log in, open Edit profile → Change password to set a new password.'
  ].join('\n')
  return sendCloudflareEmail(env, {
    to: loginEmail,
    subject: 'tap-na password reset',
    html,
    text
  })
}

async function sendSalesAgentCredentialsEmail(env, { email, name, password }) {
  const display = String(name || '').trim() || 'there'
  const loginEmail = String(email || '').trim().toLowerCase()
  const loginUrl = 'https://admin.tapnam.com/login?next=/admin/sales'
  const salesUrl = 'https://admin.tapnam.com/admin/sales'
  const html = transactionalShell({
    title: 'Your sales agent login',
    intro: `Hi ${display}, your tap-na sales account is ready.`,
    bodyHtml: `
      <p style="margin:0 0 12px;">Use these details to sign in:</p>
      <p style="margin:0 0 8px;"><strong>Login email:</strong> ${escapeHtml(loginEmail)}</p>
      <p style="margin:0 0 16px;"><strong>Password:</strong> ${escapeHtml(String(password || ''))}</p>
      <p style="margin:0 0 8px;"><strong>Login:</strong> <a href="${loginUrl}">${escapeHtml(loginUrl)}</a></p>
      <p style="margin:0 0 16px;"><strong>Sales module:</strong> <a href="${salesUrl}">${escapeHtml(salesUrl)}</a></p>
      <p style="margin:0;">After logging in you will open the Sales workspace for your agent records.</p>`,
    footerNote: 'Keep this email private. Change your password after first login if needed.'
  })
  const text = [
    'Your tap-na sales agent login',
    '',
    `Hi ${display}, your sales account is ready.`,
    '',
    `Login email: ${loginEmail}`,
    `Password: ${password || ''}`,
    '',
    `Login: ${loginUrl}`,
    `Sales module: ${salesUrl}`,
    '',
    'Keep this email private.'
  ].join('\n')
  return sendCloudflareEmail(env, {
    to: loginEmail,
    subject: 'Your tap-na sales login',
    html,
    text
  })
}

function ogHtml({
  title,
  description,
  url,
  image,
  site = 'tap-na',
  type = 'website',
  imageAlt = '',
  imageWidth = '1200',
  imageHeight = '1200'
}) {
  const t = escapeHtml(title)
  const d = escapeHtml(description)
  const u = escapeHtml(url)
  const img = escapeHtml(image)
  const alt = escapeHtml(imageAlt || title)
  return `<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <title>${t}</title>
  <meta name="description" content="${d}">
  <link rel="canonical" href="${u}">
  <meta property="og:type" content="${escapeHtml(type)}">
  <meta property="og:site_name" content="${escapeHtml(site)}">
  <meta property="og:title" content="${t}">
  <meta property="og:description" content="${d}">
  <meta property="og:url" content="${u}">
  <meta property="og:image" content="${img}">
  <meta property="og:image:secure_url" content="${img}">
  <meta property="og:image:width" content="${escapeHtml(String(imageWidth))}">
  <meta property="og:image:height" content="${escapeHtml(String(imageHeight))}">
  <meta property="og:image:alt" content="${alt}">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="twitter:title" content="${t}">
  <meta name="twitter:description" content="${d}">
  <meta name="twitter:image" content="${img}">
  <meta http-equiv="refresh" content="0;url=${u}">
</head>
<body>
  <p><a href="${u}">${t}</a></p>
  <img src="${img}" alt="${alt}" width="600" style="max-width:100%;height:auto;">
</body>
</html>`
}

function absolutePublicUrl(origin, src) {
  const raw = String(src || '').trim()
  if (!raw) return ''
  if (/^https?:\/\//i.test(raw)) return raw
  if (raw.startsWith('//')) return `https:${raw}`
  const base = String(origin || 'https://tapnam.com').replace(/\/$/, '')
  return raw.startsWith('/') ? `${base}${raw}` : `${base}/${raw}`
}

function shopProductFallbackImage(productId, origin) {
  const id = String(productId || '').trim()
  const map = {
    'black-card': '/images/business_charcoal.png',
    'blue-card': '/images/professional_cobalt_blue.png',
    'black-card-front': '/images/executive_black.png',
    'table-info': '/images/table/NFC%20business%20info%20card.png',
    'table-menu': '/images/table/NFC%20-%20Menu.png',
    'table-review': '/images/table/NFC%20business%20review%20card.png',
    'table-wifi': '/images/table/NFC%20wifi%20and%20conact%20card.png',
    'table-custom': '/images/table/NFC%20custom%20menu%20card.png'
  }
  return absolutePublicUrl(origin, map[id] || '/images/tap-na_logo.png')
}

async function loadShopProductOg(env, productId) {
  const id = String(productId || '').trim()
  if (!id) return null
  const rows = await sb(
    env,
    `sales_products?id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=id,name,default_price,category,active,description,images,shop_label,shop_badge&limit=1`
  )
  const row = rows?.[0]
  if (!row || row.active === false) return null
  return mapSalesProductPublic(row)
}

async function serveOgImage(env, origin, slug) {
  const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
  const card = cards?.[0]
  if (!card?.profile_id) {
    return Response.redirect(`${origin}/images/personal.png`, 302)
  }
  const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(card.profile_id)}&select=*`)
  const profile = profiles?.[0]
  if (!profile) return Response.redirect(`${origin}/images/personal.png`, 302)

  const raw =
    (profile.card_type === 'table' ? profile.logo || profile.avatar : profile.avatar || profile.logo) ||
    ''

  if (/^https?:\/\//i.test(raw)) {
    try {
      const upstream = await fetch(raw, {
        headers: { Accept: 'image/avif,image/webp,image/png,image/jpeg,image/*' }
      })
      if (upstream.ok && upstream.body) {
        const headers = new Headers()
        headers.set('Content-Type', upstream.headers.get('Content-Type') || 'image/jpeg')
        headers.set('Cache-Control', 'public, max-age=3600, s-maxage=86400')
        headers.set('Content-Disposition', `inline; filename="${escapeHtml(slug)}-profile-image"`)
        headers.set('X-Content-Type-Options', 'nosniff')
        return new Response(upstream.body, { status: 200, headers })
      }
    } catch {
      /* fall through to the default profile image */
    }
  }
  if (raw.startsWith('data:image/')) {
    const m = raw.match(/^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$/)
    if (m) {
      const bytes = Uint8Array.from(atob(m[2]), (c) => c.charCodeAt(0))
      return new Response(bytes, {
        headers: {
          'Content-Type': m[1],
          'Cache-Control': 'public, max-age=3600'
        }
      })
    }
  }
  const path = raw.startsWith('/') ? raw : '/images/personal.png'
  return Response.redirect(`${origin}${path}`, 302)
}

function destinationFor(card, profile) {
  if (!profile || String(card?.status || '') !== 'linked' || !isProfileClaimed(profile)) return null
  if (profile.disabled) {
    return {
      path: profile.card_type === 'table' ? '/business' : (card.slug ? `/c/${encodeURIComponent(card.slug)}` : '/me'),
      blocked: true
    }
  }
  // Personal cards stay on the slug URL; table cards use /business
  if (profile.card_type === 'personal' || card.kind === 'personal') {
    const slug = String(card.slug || '').trim()
    return { path: slug ? `/c/${encodeURIComponent(slug)}` : '/me', blocked: false }
  }
  return { path: '/business', blocked: false }
}

async function handleApi(request, env, url, ctx) {
  if (!env.SUPABASE_URL || !env.SUPABASE_SERVICE_ROLE_KEY) {
    return bad('Supabase is not configured on this Worker', 500)
  }

  const { pathname } = url
  const method = request.method

  if (method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: CORS_HEADERS })
  }

  if (pathname === '/api/health') {
    return json({ ok: true, service: 'tap-na', domain: 'tapnam.com', db: 'supabase' })
  }

  {
    const eventRes = await handleEventApi(request, env, url, {
      json,
      bad,
      readJson,
      sb,
      uid,
      getSessionProfile,
      requireStaff,
      sendCloudflareEmail,
      publicProfile
    })
    if (eventRes) return eventRes
  }

  {
    const leadChatRes = await handleLeadChatApi(request, env, url, {
      json,
      bad,
      readJson,
      sb,
      uid,
      getSessionProfile,
      sendCloudflareEmail
    })
    if (leadChatRes) return leadChatRes
  }

  if (pathname === '/api/staff/login' && method === 'POST') {
    const body = await readJson(request)
    const email = String(body?.email || '').trim().toLowerCase()
    const password = String(body?.password || '')
    if (!email || !password) return bad('Email and password required')
    try {
      await ensureDefaultStaffAdmin(env)
    } catch (err) {
      if (!err?._logged) {
        await logAppError(env, {
          source: 'staff',
          message: err?.message || 'Could not ensure admin account',
          stack: err?.stack || '',
          path: '/api/staff/login',
          method: 'POST',
          status: 500,
          context: { kind: 'ensure_default_admin' }
        })
      }
      return bad(err.message || 'Could not ensure admin account', 500)
    }
    const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
    const res = await fetch(`${env.SUPABASE_URL}/auth/v1/token?grant_type=password`, {
      method: 'POST',
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ email, password })
    })
    const data = await res.json().catch(() => null)
    if (!res.ok) {
      return bad(data?.error_description || data?.msg || data?.error || 'Invalid login', 401)
    }
    const claims = await elevateSalesManager(env, staffClaimsFromUser(data.user))
    if (!claims.role) return bad('This account is not staff', 403)
    if (isDeliverableEmail(email)) {
      sendLoginAlertEmail(env, {
        email,
        name: claims.name || data.user?.user_metadata?.full_name || ''
      }).catch((err) => logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: '/api/staff/login',
        method: 'POST',
        context: { kind: 'staff_login_alert' }
      }))
    }
    return json({ ...staffSessionPayload(data, data.user), user: claims })
  }

  if (pathname === '/api/staff/refresh' && method === 'POST') {
    const body = await readJson(request)
    const refreshToken = String(body?.refreshToken || '').trim()
    if (!refreshToken) return bad('refreshToken required')
    const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
    const res = await fetch(`${env.SUPABASE_URL}/auth/v1/token?grant_type=refresh_token`, {
      method: 'POST',
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        'Content-Type': 'application/json'
      },
      body: JSON.stringify({ refresh_token: refreshToken })
    })
    const data = await res.json().catch(() => null)
    if (!res.ok) {
      return bad(data?.error_description || data?.msg || data?.error || 'Session expired', 401)
    }
    const claims = await elevateSalesManager(env, staffClaimsFromUser(data.user))
    if (!claims.role) return bad('This account is not staff', 403)
    return json({ ...staffSessionPayload(data, data.user), user: claims })
  }

  if (pathname === '/api/staff/me' && method === 'GET') {
    const gate = await requireStaff(env, request)
    if (gate.error) return gate.error
    return json({ ok: true, user: gate.staff })
  }

  if (pathname === '/api/staff/logout' && method === 'POST') {
    const token = bearerToken(request)
    if (token) {
      try {
        const key = String(env.SUPABASE_SERVICE_ROLE_KEY || '').trim()
        await fetch(`${env.SUPABASE_URL}/auth/v1/logout`, {
          method: 'POST',
          headers: {
            apikey: key,
            Authorization: `Bearer ${token}`,
            'Content-Type': 'application/json'
          }
        })
      } catch {
        /* ignore */
      }
    }
    return json({ ok: true })
  }

  if (pathname === '/api/staff/users' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const email = String(body?.email || '').trim().toLowerCase()
    const password = String(body?.password || '')
    const agentId = String(body?.agentId || '').trim()
    const name = String(body?.name || '').trim()
    let role = normalizeStaffRole(body?.role) || 'sales'
    if (role === 'admin' && !isSalesElevated(gate.staff)) {
      return bad('Only admins can create admin users', 403)
    }
    if (role === 'manager' && !isSalesElevated(gate.staff)) {
      return bad('Only admins can create managers', 403)
    }
    const sendCredentialsEmail = body?.sendCredentialsEmail !== false
    if (!email) return bad('Email required')
    if ((role === 'sales' || role === 'manager') && !agentId) return bad('agentId required for sales/manager users')
    if (!password && !body?.authUserId) return bad('Password required for new login')

    try {
      let userId = String(body?.authUserId || '').trim()
      let wasCreated = false
      let claims = null

      if (userId) {
        const patch = {
          email,
          email_confirm: true,
          app_metadata: {
            role,
            agent_id: role === 'sales' || role === 'manager' ? agentId : ''
          },
          user_metadata: { name: name || email }
        }
        if (password) patch.password = password
        const updated = await authAdminFetch(env, `/admin/users/${userId}`, {
          method: 'PUT',
          body: patch
        })
        claims = staffClaimsFromUser(updated?.user || updated)
      } else {
        // Find existing by email first
        const listed = await authAdminFetch(env, '/admin/users?page=1&per_page=200')
        const existing = (listed?.users || []).find(
          (u) => String(u.email || '').toLowerCase() === email
        )
        if (existing?.id) {
          const patch = {
            email,
            email_confirm: true,
            app_metadata: {
              ...(existing.app_metadata || {}),
              role,
              agent_id: role === 'sales' || role === 'manager' ? agentId : ''
            },
            user_metadata: {
              ...(existing.user_metadata || {}),
              name: name || existing.user_metadata?.name || email
            }
          }
          if (password) patch.password = password
          const updated = await authAdminFetch(env, `/admin/users/${existing.id}`, {
            method: 'PUT',
            body: patch
          })
          claims = staffClaimsFromUser(
            updated?.user || { ...existing, ...patch, id: existing.id, email }
          )
        } else {
          if (!password) return bad('Password required for new login')
          const created = await authAdminFetch(env, '/admin/users', {
            method: 'POST',
            body: {
              email,
              password,
              email_confirm: true,
              app_metadata: {
                role,
                agent_id: role === 'sales' || role === 'manager' ? agentId : ''
              },
              user_metadata: { name: name || email }
            }
          })
          wasCreated = true
          claims = staffClaimsFromUser(created?.user || created)
        }
      }

      if ((role === 'sales' || role === 'manager') && agentId && claims?.id) {
        try {
          await upsertSalesRow(env, 'sales_agents', {
            id: agentId,
            login_email: email,
            auth_user_id: claims.id,
            access_role: role === 'manager' ? 'manager' : 'sales',
            updated_at: new Date().toISOString()
          })
        } catch {
          /* agent row may be updated by client; login still works via app_metadata */
        }
      }

      let emailSent = false
      let emailError = ''
      if ((role === 'sales' || role === 'manager') && sendCredentialsEmail && password) {
        try {
          const sent = await sendSalesAgentCredentialsEmail(env, {
            email,
            name: name || email,
            password
          })
          emailSent = Boolean(sent?.ok)
          if (!emailSent) emailError = sent?.error || 'Email send failed'
        } catch (err) {
          emailError = err?.message || 'Email send failed'
          await logAppError(env, {
            source: 'email',
            message: emailError,
            stack: err?.stack || '',
            path: pathname,
            method,
            context: { kind: 'sales_agent_credentials' },
            actor: gate.staff
          })
        }
      }

      return json({
        ok: true,
        user: claims,
        created: wasCreated,
        emailSent,
        emailError: emailError || undefined
      })
    } catch (err) {
      if (!err?._logged) {
        await logAppError(env, {
          source: 'staff',
          message: err?.message || 'Could not create staff user',
          stack: err?.stack || '',
          path: pathname,
          method,
          status: err?.status || 500,
          context: { kind: 'create_staff_user' }
        })
      }
      return bad(err.message || 'Could not create staff user', err.status || 500)
    }
  }

  if (pathname === '/api/cards/provision' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const count = Math.min(500, Math.max(1, Number(body?.count) || 1))
    const kind = body?.kind === 'personal' ? 'personal' : 'table'
    const personalType =
      kind === 'personal'
        ? normalizePersonalType(body?.personalType || body?.personal_type || 'business')
        : ''
    const batchName = String(body?.name || body?.batchName || '').trim().slice(0, 80)
    const existingBatchId = String(body?.batchId || body?.batch_id || '').trim()
    const includeVcard = body?.includeVcard === true || body?.include_vcard === true
    const industry = normalizeIndustry(body?.industry)
    const rawContacts = Array.isArray(body?.contacts) ? body.contacts : []
    const normalizeContact = (raw) => {
      const c = raw && typeof raw === 'object' ? raw : {}
      return {
        name: String(c.name || c.contactName || c.contact_name || '').trim().slice(0, 160),
        company: String(c.company || c.contactCompany || c.contact_company || '').trim().slice(0, 160),
        phone: String(c.phone || c.contactPhone || c.contact_phone || '').trim().slice(0, 80),
        workCell: String(
          c.workCell || c.contactWorkCell || c.contact_work_cell || c.work_cell || ''
        )
          .trim()
          .slice(0, 80),
        email: String(c.email || c.contactEmail || c.contact_email || '').trim().toLowerCase().slice(0, 160),
        title: String(c.title || c.contactTitle || c.contact_title || '').trim().slice(0, 120)
      }
    }
    if (includeVcard) {
      if (rawContacts.length !== count) {
        return bad(`When including contact details, provide exactly ${count} contact row(s)`)
      }
      for (let i = 0; i < rawContacts.length; i++) {
        const c = normalizeContact(rawContacts[i])
        if (!c.name) return bad(`Contact name is required for card ${i + 1}`)
      }
    }
    let batch = null
    if (existingBatchId) {
      const rows = await sb(
        env,
        `card_batches?id=eq.${encodeURIComponent(existingBatchId)}&select=id,name,kind,personal_type,created_by,created_at`
      )
      const row = rows?.[0]
      if (!row) return bad('Folder not found', 404)
      batch = {
        id: row.id,
        name: row.name || '',
        kind: row.kind === 'personal' ? 'personal' : 'table',
        personalType:
          row.kind === 'personal' ? normalizePersonalType(row.personal_type || '') : '',
        createdBy: row.created_by || '',
        createdAt: row.created_at || ''
      }
    } else if (batchName) {
      const batchId = uid('batch')
      const createdAt = new Date().toISOString()
      await sb(env, 'card_batches', {
        method: 'POST',
        body: {
          id: batchId,
          name: batchName,
          kind,
          personal_type: personalType,
          created_by: gate.staff?.email || gate.staff?.id || '',
          created_at: createdAt
        },
        prefer: 'return=minimal'
      })
      batch = {
        id: batchId,
        name: batchName,
        kind,
        personalType,
        createdBy: gate.staff?.email || '',
        createdAt
      }
    }
    const created = []
    for (let i = 0; i < count; i++) {
      const id = uid('card')
      const slug = await uniqueSlug(env)
      const contact = includeVcard ? normalizeContact(rawContacts[i]) : normalizeContact({})
      const cardBody = {
        id,
        slug,
        kind,
        industry,
        personal_type: personalType,
        product_id: body?.productId || '',
        status: 'unlinked',
        contact_name: contact.name,
        contact_company: contact.company,
        contact_phone: contact.phone,
        contact_work_cell: contact.workCell,
        contact_email: contact.email,
        contact_title: contact.title
      }
      if (batch?.id) cardBody.batch_id = batch.id
      await sb(env, 'cards', {
        method: 'POST',
        body: cardBody,
        prefer: 'return=minimal'
      })
      created.push({
        id,
        slug,
        kind,
        industry,
        personalType,
        batchId: batch?.id || '',
        batchName: batch?.name || '',
        contactName: contact.name,
        contactCompany: contact.company,
        contactPhone: contact.phone,
        contactWorkCell: contact.workCell,
        contactEmail: contact.email,
        contactTitle: contact.title,
        nfcUrl: cardPageUrl(slug, kind, url.origin),
        qrUrl: `${cardPageUrl(slug, kind, url.origin)}?via=qr`
      })
    }
    return json({ ok: true, batch, cards: created, includeVcard: !!includeVcard })
  }

  const cardMatch = pathname.match(/^\/api\/cards\/([^/]+)$/)
  if (cardMatch && method === 'GET') {
    const slug = decodeURIComponent(cardMatch[1])
    const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    const redirectSlug = cardRedirectSlug(card, slug)
    let profile = null
    if (card.profile_id) {
      const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(card.profile_id)}&select=*`)
      profile = profiles?.[0] || null
    }
    const pendingTeamInvite =
      !redirectSlug && card.status === 'unlinked'
        ? await findPendingTeamInviteForCard(env, card.id)
        : null
    const ownerTeam =
      !redirectSlug && card.status === 'unlinked'
        ? await findTeamByOwnerCard(env, card.id)
        : null
    const teamIntegrations = ownerTeam
      ? teamIntegrationsFromRow(ownerTeam)
      : pendingTeamInvite
        ? {
            meetingTool: pendingTeamInvite.meetingTool || '',
            usesCrm: pendingTeamInvite.usesCrm === true,
            crmProvider: pendingTeamInvite.crmProvider || '',
            crmOther: pendingTeamInvite.crmOther || ''
          }
        : teamIntegrationsFromRow(null)
    return json({
      ok: true,
      card: {
        id: card.id,
        slug: card.slug,
        kind: card.kind,
        industry: normalizeIndustry(card.industry),
        personalType: card.kind === 'personal' ? normalizePersonalType(card.personal_type || 'business') : '',
        status: card.status,
        profileId: card.profile_id
      },
      profile: await publicProfile(env, profile),
      destination: destinationFor(card, profile),
      redirectSlug,
      preset: cardContactPreset(card, profile),
      pendingTeamInvite,
      isDesignatedLead: !!ownerTeam,
      teamIntegrations
    })
  }

  const ogMatch = pathname.match(/^\/api\/og\/([^/.]+)(?:\.(?:jpg|jpeg|png|webp))?$/i)
  if (ogMatch && method === 'GET') {
    const slug = decodeURIComponent(ogMatch[1])
    return serveOgImage(env, url.origin, slug)
  }

  const openMatch = pathname.match(/^\/api\/cards\/([^/]+)\/open$/)
  if (openMatch && method === 'POST') {
    const slug = decodeURIComponent(openMatch[1])
    const body = await readJson(request)
    const via = String(body?.via || url.searchParams.get('via') || '').toLowerCase()
    const channel = via === 'qr' ? 'qr' : 'nfc'
    const recorded = await recordCardActivity(env, request, { slug, channel, action: 'open' })
    if (!recorded) return bad('Card not found', 404)
    return json({ ok: true, ...recorded })
  }

  const eventMatch = pathname.match(/^\/api\/cards\/([^/]+)\/event$/)
  if (eventMatch && method === 'POST') {
    const slug = decodeURIComponent(eventMatch[1])
    const body = await readJson(request)
    const actionRaw = String(body?.action || body?.type || 'click').trim().toLowerCase()
    const action = actionRaw.replace(/[^a-z0-9_.:-]/g, '_').slice(0, 64) || 'click'
    const via = String(body?.via || url.searchParams.get('via') || '').toLowerCase()
    let channel = 'other'
    if (via === 'qr') channel = 'qr'
    else if (via === 'nfc') channel = 'nfc'
    else if (action.startsWith('share')) channel = 'other'
    const dwellMs =
      body?.dwellMs != null && Number.isFinite(Number(body.dwellMs))
        ? Number(body.dwellMs)
        : null
    const sessionKey = String(body?.sessionKey || body?.session_key || '').trim()
    const recorded = await recordCardActivity(env, request, {
      slug,
      channel,
      action,
      dwellMs,
      sessionKey
    })
    if (!recorded) return bad('Card not found', 404)
    return json({ ok: true, ...recorded })
  }

  const claimMatch = pathname.match(/^\/api\/cards\/([^/]+)\/claim$/)
  if (claimMatch && method === 'POST') {
    const slug = decodeURIComponent(claimMatch[1])
    const body = await readJson(request)
    const sessionProfile = await getSessionProfile(env, request)
    const profileId = body?.profileId || sessionProfile?.id
    if (!profileId) return bad('Login or provide profileId', 401)

    const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    if (card.profile_id && card.profile_id !== profileId) {
      return bad('Card already linked to another profile', 409)
    }

    let profile = sessionProfile
    if (!profile || profile.id !== profileId) {
      const rows = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
      profile = rows?.[0] || null
    }
    await ensureProfileStub(env, profileId, body?.profileName || '')
    if (!profile) {
      const rows = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
      profile = rows?.[0] || null
    }

    // Every profile may only link one card slug
    const linked = await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(profileId)}&status=eq.linked&deleted=eq.false&select=slug,kind`
    )
    const other = (linked || []).find((c) => c.slug !== slug)
    if (other) {
      return bad(
        `This profile already uses Card ID ${other.slug}. Each profile can only link one card.`,
        409
      )
    }

    const patch = {
      profile_id: profileId,
      status: 'linked',
      linked_at: new Date().toISOString()
    }
    if (body?.kind) patch.kind = body.kind === 'personal' ? 'personal' : 'table'

    await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })

    return json({ ok: true, slug, profileId })
  }

  const unlinkMatch = pathname.match(/^\/api\/cards\/([^/]+)\/unlink$/)
  if (unlinkMatch && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const slug = decodeURIComponent(unlinkMatch[1])
    const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&select=id`)
    if (!cards?.length) return bad('Card not found', 404)
    await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}`, {
      method: 'PATCH',
      body: { profile_id: null, status: 'unlinked', linked_at: null },
      prefer: 'return=minimal'
    })
    return json({ ok: true, slug })
  }

  const kindMatch = pathname.match(/^\/api\/cards\/([^/]+)$/)
  if (kindMatch && method === 'PATCH') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const slug = decodeURIComponent(kindMatch[1])
    const body = await readJson(request)
    const cards = await sb(
      env,
      `cards?slug=eq.${encodeURIComponent(slug)}&select=id,kind,industry,personal_type,profile_id,contact_name,contact_company,contact_phone,contact_work_cell,contact_email,contact_title`
    )
    if (!cards?.length) return bad('Card not found', 404)
    const cardRow = cards[0]
    const patch = {}

    if (body?.industry !== undefined) {
      patch.industry = normalizeIndustry(body.industry)
    }

    if (body?.kind !== undefined) {
      const kind = body.kind === 'personal' ? 'personal' : 'table'
      patch.kind = kind
      if (kind === 'personal') {
        patch.personal_type = normalizePersonalType(
          body?.personalType || body?.personal_type || cardRow.personal_type || 'business'
        )
      } else {
        patch.personal_type = ''
      }
    }

    const contactKeys = [
      ['contactName', 'contact_name', 'name'],
      ['contactCompany', 'contact_company', 'company'],
      ['contactPhone', 'contact_phone', 'phone'],
      ['contactWorkCell', 'contact_work_cell', 'workCell'],
      ['contactEmail', 'contact_email', 'email'],
      ['contactTitle', 'contact_title', 'title']
    ]
    let touchingContact = false
    for (const [camel, snake, short] of contactKeys) {
      if (body?.[camel] !== undefined || body?.[snake] !== undefined || body?.[short] !== undefined) {
        touchingContact = true
        break
      }
    }
    if (touchingContact) {
      const pick = (camel, snake, short, max) => {
        const raw =
          body?.[camel] !== undefined
            ? body[camel]
            : body?.[snake] !== undefined
              ? body[snake]
              : body?.[short]
        return String(raw ?? '').trim().slice(0, max)
      }
      patch.contact_name = pick('contactName', 'contact_name', 'name', 160)
      patch.contact_company = pick('contactCompany', 'contact_company', 'company', 160)
      patch.contact_phone = pick('contactPhone', 'contact_phone', 'phone', 80)
      patch.contact_work_cell = pick('contactWorkCell', 'contact_work_cell', 'workCell', 80)
      patch.contact_email = pick('contactEmail', 'contact_email', 'email', 160).toLowerCase()
      patch.contact_title = pick('contactTitle', 'contact_title', 'title', 120)
    }

    if (!Object.keys(patch).length) return bad('Nothing to update')

    await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    if (patch.kind === 'personal' && patch.personal_type) {
      await syncPersonalTypeAcrossDb(env, {
        profileId: cardRow.profile_id || '',
        cardId: cardRow.id,
        personalType: patch.personal_type
      })
    }
    const kindOut =
      patch.kind || (cardRow.kind === 'personal' ? 'personal' : 'table')
    const personalOut =
      patch.personal_type !== undefined
        ? patch.personal_type
        : cardRow.kind === 'personal'
          ? normalizePersonalType(cardRow.personal_type || 'business')
          : ''
    return json({
      ok: true,
      slug,
      kind: kindOut,
      industry: patch.industry !== undefined ? patch.industry : normalizeIndustry(cardRow.industry),
      personalType: personalOut || '',
      contactName: patch.contact_name !== undefined ? patch.contact_name : cardRow.contact_name || '',
      contactCompany:
        patch.contact_company !== undefined ? patch.contact_company : cardRow.contact_company || '',
      contactPhone:
        patch.contact_phone !== undefined ? patch.contact_phone : cardRow.contact_phone || '',
      contactWorkCell:
        patch.contact_work_cell !== undefined
          ? patch.contact_work_cell
          : cardRow.contact_work_cell || '',
      contactEmail:
        patch.contact_email !== undefined ? patch.contact_email : cardRow.contact_email || '',
      contactTitle:
        patch.contact_title !== undefined ? patch.contact_title : cardRow.contact_title || ''
    })
  }

  if (pathname === '/api/cards/bulk-delete' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const raw = Array.isArray(body?.slugs) ? body.slugs : []
    const slugs = [...new Set(raw.map((s) => String(s || '').trim()).filter(Boolean))].slice(0, 500)
    if (!slugs.length) return bad('slugs required')

    const deleted = []
    const failed = []
    for (const slug of slugs) {
      try {
        const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=id,slug`)
        const card = cards?.[0]
        if (!card) {
          failed.push({ slug, error: 'not found' })
          continue
        }
        await softDeleteRow(env, {
          table: 'cards',
          id: card.id,
          staff: gate.staff,
          extra: { status: 'disabled' }
        })
        deleted.push(slug)
      } catch (err) {
        failed.push({ slug, error: err?.message || 'delete failed' })
        if (!err?._logged) {
          await logAppError(env, {
            source: 'api',
            message: err?.message || 'bulk card soft-delete failed',
            stack: err?.stack || '',
            path: pathname,
            method,
            context: { slug }
          })
        }
      }
    }
    return json({ ok: true, deleted, failed, deletedCount: deleted.length, failedCount: failed.length })
  }

  const deleteMatch = pathname.match(/^\/api\/cards\/([^/]+)$/)
  if (deleteMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const slug = decodeURIComponent(deleteMatch[1])
    const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=id,slug`)
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    await softDeleteRow(env, {
      table: 'cards',
      id: card.id,
      staff: gate.staff,
      extra: { status: 'disabled' }
    })
    return json({ ok: true, slug, deleted: true })
  }

  const cardRestoreMatch = pathname.match(/^\/api\/cards\/([^/]+)\/restore$/)
  if (cardRestoreMatch && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const slug = decodeURIComponent(cardRestoreMatch[1])
    const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&select=id,status,profile_id`)
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    const status = card.profile_id ? 'linked' : 'unlinked'
    await restoreRow(env, {
      table: 'cards',
      id: card.id,
      extra: { status }
    })
    return json({ ok: true, slug, deleted: false, status })
  }

  // ---- Personal card teams ----
  if (pathname === '/api/me/team' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    if (profile.card_type === 'table') return bad('Teams are for personal cards only', 403)

    const myCardType = await getProfilePersonalType(env, profile.id)
    await claimProvisionalTeamsForProfile(env, profile)

    const memberships = await sb(
      env,
      `team_members?profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&status=in.(active,invited,pending_claim)&select=*`
    )
    const teamIds = [...new Set((memberships || []).map((m) => m.team_id).filter(Boolean))]
    let team = null
    if (teamIds.length) {
      const teams = await sb(
        env,
        `teams?id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=*`
      )
      team = (teams || []).find((t) => t.owner_profile_id === profile.id) || teams?.[0] || null
    }

    const hasTeam = !!team
    const canUseTeam = canAccessTeamFeatures(myCardType, { hasTeam })
    if (!canUseTeam) {
      return json({
        ok: true,
        team: null,
        members: [],
        myRole: myCardType,
        ownerRole: '',
        packageCeiling: '',
        allowedRoles: [],
        isOwner: false,
        canManage: false,
        canUseTeam: false,
        pendingInvites: []
      })
    }

    // Team-capable card holders without a team yet get a workspace (Business / Executive).
    if (!team) {
      team = await getOrCreateOwnedTeam(env, profile)
    }

    const includeDeleted = url.searchParams.get('deleted') === '1'
    const memberQ = includeDeleted
      ? `team_members?team_id=eq.${encodeURIComponent(team.id)}&select=*&order=created_at.asc`
      : `team_members?team_id=eq.${encodeURIComponent(team.id)}&deleted=eq.false&select=*&order=created_at.asc`
    const memberRows = await sb(env, memberQ)
    const packageCeiling = resolveTeamPackageCeiling(team, memberRows || [])
    if (normalizePersonalType(team.package_ceiling || '') !== packageCeiling) {
      await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
        method: 'PATCH',
        body: { package_ceiling: packageCeiling, updated_at: new Date().toISOString() },
        prefer: 'return=minimal'
      })
      team = { ...team, package_ceiling: packageCeiling }
    }
    const members = await enrichTeamMembers(env, memberRows || [])
    const myMembership =
      members.find((m) => m.profileId === profile.id && !m.deleted && m.status === 'active') ||
      members.find((m) => m.profileId === profile.id && !m.deleted) ||
      null
    const isOwner = team.owner_profile_id === profile.id
    const myRole = normalizePersonalType(myMembership?.role || myCardType || 'business')
    const canManage = canActAsTeamManager(myRole, isOwner)

    const pendingInvites = (memberships || [])
      .filter((m) => m.status === 'invited' || m.status === 'pending_claim')
      .map((m) => mapTeamMemberRow(m))

    return json({
      ok: true,
      team: mapTeamRow(team),
      members,
      myRole,
      ownerRole: myRole,
      packageCeiling,
      allowedRoles: assignableTeamRoles(packageCeiling),
      isOwner,
      canManage,
      canUseExecutiveAssist: canUseExecutiveAssistFeatures(myRole),
      canUseTeam: true,
      pendingInvites
    })
  }

  if (pathname === '/api/me/team' && method === 'PUT') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    if (profile.card_type === 'table') return bad('Teams are for personal cards only', 403)
    const body = await readJson(request)
    const team = await getTeamForProfile(env, profile, { createIfMissing: true })
    if (team.owner_profile_id !== profile.id) return bad('Only the team owner can update the team', 403)
    const ownerType = await getProfilePersonalType(env, profile.id)
    if (!canActAsTeamManager(ownerType, true)) {
      return bad('Team manager tools require an Executive Exclusive lead', 403)
    }

    const patch = { updated_at: new Date().toISOString() }
    if (body?.name !== undefined) {
      const name = String(body.name || '').trim().slice(0, 120)
      if (!name) return bad('Team name is required')
      patch.name = name
    }
    if (body?.shareCatalog !== undefined || body?.share_catalog !== undefined) {
      patch.share_catalog = !!(body.shareCatalog ?? body.share_catalog)
    }
    if (body?.shareBio !== undefined || body?.share_bio !== undefined) {
      patch.share_bio = !!(body.shareBio ?? body.share_bio)
    }
    if (body?.shareBanner !== undefined || body?.share_banner !== undefined) {
      patch.share_banner = !!(body.shareBanner ?? body.share_banner)
    }
    if (body?.shareContacts !== undefined || body?.share_contacts !== undefined) {
      patch.share_contacts = !!(body.shareContacts ?? body.share_contacts)
    }
    if (body?.shareCalendarCrm !== undefined || body?.share_calendar_crm !== undefined) {
      patch.share_calendar_crm = !!(body.shareCalendarCrm ?? body.share_calendar_crm)
    }
    if (
      body?.meetingTool !== undefined ||
      body?.meeting_tool !== undefined ||
      body?.usesCrm !== undefined ||
      body?.uses_crm !== undefined ||
      body?.crmProvider !== undefined ||
      body?.crm_provider !== undefined ||
      body?.crmOther !== undefined ||
      body?.crm_other !== undefined
    ) {
      const integ = parseTeamIntegrationsFromBody(body)
      const meetingSpecified = body?.meetingTool !== undefined || body?.meeting_tool !== undefined
      const crmSpecified =
        body?.usesCrm !== undefined ||
        body?.uses_crm !== undefined ||
        body?.crmProvider !== undefined ||
        body?.crm_provider !== undefined ||
        body?.crmOther !== undefined ||
        body?.crm_other !== undefined
      if (meetingSpecified) {
        if (!integ.meetingOk) return bad('Choose Google Meet or Microsoft')
        patch.meeting_tool = integ.meetingTool
      }
      if (crmSpecified) {
        if (integ.usesCrm && !integ.crmOk) return bad('Choose the CRM you use')
        patch.uses_crm = integ.usesCrm
        patch.crm_provider = integ.usesCrm ? integ.crmProvider : ''
        patch.crm_other = integ.usesCrm ? integ.crmOther : ''
      }
    }
    if (Object.keys(patch).length <= 1) return bad('No changes provided')

    await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    const rows = await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}&select=*`)
    return json({ ok: true, team: mapTeamRow(rows?.[0] || { ...team, ...patch }) })
  }

  if (pathname === '/api/me/team/members' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    if (profile.card_type === 'table') return bad('Teams are for personal cards only', 403)
    const body = await readJson(request)
    const slug = String(body?.slug || '').trim()
    if (!slug) return bad('Card slug is required')

    const team = await getTeamForProfile(env, profile, { createIfMissing: true })
    const isOwner = team.owner_profile_id === profile.id
    const actorMembership = await getActorTeamMembership(env, profile.id, team.id)
    const memberRows = await sb(
      env,
      `team_members?team_id=eq.${encodeURIComponent(team.id)}&deleted=eq.false&select=role`
    )
    const packageCeiling = resolveTeamPackageCeiling(team, memberRows || [])
    const actorRole = isOwner
      ? normalizePersonalType(actorMembership?.role || packageCeiling)
      : normalizePersonalType(actorMembership?.role || '')
    if (!isOwner && !actorMembership) return bad('You are not an active team member', 403)
    if (!canActAsTeamManager(actorRole, isOwner)) {
      return bad('Team manager tools require an Executive Exclusive lead', 403)
    }

    const cards = await sb(
      env,
      `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`
    )
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    if (card.kind !== 'personal') return bad('Only personal cards can join a team', 400)

    const existing = await sb(
      env,
      `team_members?team_id=eq.${encodeURIComponent(team.id)}&slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&status=neq.rejected&select=id&limit=1`
    )
    if (existing?.length) return bad('This card is already on the team', 409)

    const defaultRole = normalizePersonalType(
      body?.role || card.personal_type || 'business'
    )
    // Cap by mix-package ceiling (highest seat), not current owner's card
    if (!assignableTeamRoles(packageCeiling).includes(defaultRole)) {
      return bad(
        `This team package only includes ${assignableTeamRoles(packageCeiling).join(', ')} roles`,
        403
      )
    }
    if (!isOwner && !canManageTeamRole(actorRole, defaultRole)) {
      return bad('You cannot assign or add this role', 403)
    }

    let inviteEmail = String(body?.email || body?.inviteEmail || '').trim().toLowerCase()
    let memberProfileId = card.profile_id || null
    let status = 'pending_claim'
    if (memberProfileId) {
      const profiles = await sb(
        env,
        `profiles?id=eq.${encodeURIComponent(memberProfileId)}&select=id,login_email,email,name,card_type`
      )
      const memberProfile = profiles?.[0]
      if (!memberProfile || memberProfile.card_type === 'table') {
        return bad('Linked profile is not a personal card account', 400)
      }
      inviteEmail =
        inviteEmail ||
        String(memberProfile.login_email || memberProfile.email || '')
          .trim()
          .toLowerCase()
      status = 'invited'
    } else if (!inviteEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(inviteEmail)) {
      return bad('Email is required when the card is not claimed yet')
    }
    if (inviteEmail) {
      const undeliverable = await rejectUndeliverableEmail(env, inviteEmail)
      if (undeliverable) return undeliverable
    }

    // Sync card personal type to assigned role
    await sb(env, `cards?id=eq.${encodeURIComponent(card.id)}`, {
      method: 'PATCH',
      body: { personal_type: defaultRole },
      prefer: 'return=minimal'
    })

    const memberId = uid('tmem')
    const now = new Date().toISOString()
    await sb(env, 'team_members', {
      method: 'POST',
      body: {
        id: memberId,
        team_id: team.id,
        profile_id: memberProfileId,
        card_id: card.id,
        slug,
        role: defaultRole,
        status,
        share_catalog: body?.shareCatalog !== undefined ? !!body.shareCatalog : (team.share_catalog === true),
        share_bio: body?.shareBio !== undefined ? !!body.shareBio : (team.share_bio === true),
        share_banner: body?.shareBanner !== undefined ? !!body.shareBanner : (team.share_banner === true),
        share_website: body?.shareWebsite !== undefined ? !!body.shareWebsite : (team.share_website === true),
        share_social_links: body?.shareSocialLinks !== undefined ? !!body.shareSocialLinks : (team.share_social_links === true),
        share_contacts: body?.shareContacts !== undefined ? !!body.shareContacts : (team.share_contacts === true),
        share_calendar_crm: body?.shareCalendarCrm !== undefined ? !!body.shareCalendarCrm : (team.share_calendar_crm === true),
        invite_email: inviteEmail,
        invited_by_profile_id: profile.id,
        invite_token: uid('tinv'),
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })

    const ownerName = String(profile.name || profile.company || 'Team owner').trim()
    try {
      await sendTeamInviteEmail(env, {
        to: inviteEmail,
        inviteeName: '',
        teamName: team.name || 'Team',
        ownerName,
        role: defaultRole,
        slug,
        pendingClaim: status === 'pending_claim'
      })
    } catch (err) {
      await logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'team_invite_email', memberId }
      })
      if (err?.code === 'undeliverable') return bad('This address cannot receive email', 400)
    }

    return json({
      ok: true,
      member: mapTeamMemberRow({
        id: memberId,
        team_id: team.id,
        profile_id: memberProfileId,
        card_id: card.id,
        slug,
        role: defaultRole,
        status,
        invite_email: inviteEmail,
        invited_by_profile_id: profile.id,
        created_at: now,
        updated_at: now
      })
    })
  }

  const teamMemberPatchMatch = pathname.match(/^\/api\/me\/team\/members\/([^/]+)$/)
  if (teamMemberPatchMatch && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const memberId = decodeURIComponent(teamMemberPatchMatch[1])
    const body = await readJson(request)
    const restoring = body?.deleted === false || body?.action === 'restore'
    const rows = await sb(
      env,
      restoring
        ? `team_members?id=eq.${encodeURIComponent(memberId)}&select=*`
        : `team_members?id=eq.${encodeURIComponent(memberId)}&deleted=eq.false&select=*`
    )
    const member = rows?.[0]
    if (!member) return bad('Member not found', 404)

    const teams = await sb(
      env,
      `teams?id=eq.${encodeURIComponent(member.team_id)}&deleted=eq.false&select=*`
    )
    const team = teams?.[0]
    if (!team) return bad('Team not found', 404)

    const isOwner = team.owner_profile_id === profile.id
    const isSelf = member.profile_id === profile.id
    const actorMembership = await getActorTeamMembership(env, profile.id, team.id)
    const allMemberRows = await sb(
      env,
      `team_members?team_id=eq.${encodeURIComponent(team.id)}&deleted=eq.false&select=role,status,profile_id`
    )
    const packageCeiling = resolveTeamPackageCeiling(team, allMemberRows || [])
    const actorRole = isOwner
      ? normalizePersonalType(actorMembership?.role || packageCeiling)
      : normalizePersonalType(actorMembership?.role || '')

    // Accept / reject invite (self only)
    if (body?.action === 'accept' || body?.action === 'reject') {
      if (!isSelf) return bad('Only the invited person can respond', 403)
      if (!['invited', 'pending_claim'].includes(member.status)) {
        return bad('This invite is no longer pending', 409)
      }
      if (body.action === 'reject') {
        await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
          method: 'PATCH',
          body: {
            status: 'rejected',
            updated_at: new Date().toISOString()
          },
          prefer: 'return=minimal'
        })
        return json({ ok: true, id: memberId, status: 'rejected' })
      }
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: {
          status: 'active',
          joined_at: new Date().toISOString(),
          updated_at: new Date().toISOString(),
          profile_id: profile.id
        },
        prefer: 'return=minimal'
      })
      return json({ ok: true, id: memberId, status: 'active' })
    }

    // Transfer ownership to another active member (current Executive lead only)
    if (body?.action === 'transfer_ownership' || body?.action === 'make_owner') {
      if (!isOwner) return bad('Only the current team owner can transfer ownership', 403)
      const ownerType = await getProfilePersonalType(env, profile.id)
      if (!canActAsTeamManager(ownerType, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      if (member.deleted) return bad('Cannot transfer ownership to a removed member', 400)
      if (member.status !== 'active' || !member.profile_id) {
        return bad('New owner must be an active claimed team member', 400)
      }
      if (member.profile_id === profile.id) {
        return bad('You are already the team owner', 400)
      }
      const targetType = normalizePersonalType(member.role || '')
      if (!canReceiveTeamLeadership(targetType)) {
        return bad('Team leadership can only transfer to an Executive Exclusive member', 403)
      }
      const now = new Date().toISOString()
      const newOwnerEmail = String(member.invite_email || '').trim().toLowerCase()
      await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
        method: 'PATCH',
        body: {
          owner_profile_id: member.profile_id,
          owner_email: newOwnerEmail || team.owner_email || '',
          updated_at: now
        },
        prefer: 'return=minimal'
      })
      return json({
        ok: true,
        teamId: team.id,
        ownerProfileId: member.profile_id,
        previousOwnerProfileId: profile.id
      })
    }

    // Toggle card activation status (Executive team lead only)
    if (body?.action === 'toggle_card_status' || body?.action === 'set_card_status' || body?.cardStatus !== undefined) {
      if (!isOwner) return bad('Only the team owner can activate or deactivate team cards', 403)
      const ownerType = await getProfilePersonalType(env, profile.id)
      if (!canActAsTeamManager(ownerType, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      if (member.profile_id === team.owner_profile_id) {
        return bad('Cannot deactivate the team owner card', 400)
      }
      const targetStatus =
        body.cardStatus === 'disabled' || body.action === 'deactivate_card'
          ? 'disabled'
          : 'linked'
      const now = new Date().toISOString()

      if (member.card_id) {
        await sb(env, `cards?id=eq.${encodeURIComponent(member.card_id)}`, {
          method: 'PATCH',
          body: { status: targetStatus },
          prefer: 'return=minimal'
        })
      }
      if (member.slug) {
        await sb(env, `cards?slug=eq.${encodeURIComponent(member.slug)}`, {
          method: 'PATCH',
          body: { status: targetStatus },
          prefer: 'return=minimal'
        })
      }
      if (member.profile_id) {
        await sb(
          env,
          `cards?profile_id=eq.${encodeURIComponent(member.profile_id)}&kind=eq.personal`,
          {
            method: 'PATCH',
            body: { status: targetStatus },
            prefer: 'return=minimal'
          }
        )
      }
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: { updated_at: now },
        prefer: 'return=minimal'
      })
      if (targetStatus === 'disabled' && member.profile_id) {
        await clearAssistantStandinRefsToProfile(env, member.profile_id)
      }
      return json({ ok: true, id: memberId, cardStatus: targetStatus })
    }

    // Apply member sharing settings to all other active team members (Executive lead only)
    if (body?.action === 'apply_to_all' || body?.action === 'apply_sharing_to_all') {
      if (!isOwner) return bad('Only the team owner can manage member sharing', 403)
      const ownerType = await getProfilePersonalType(env, profile.id)
      if (!canActAsTeamManager(ownerType, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      const now = new Date().toISOString()
      const patch = {
        share_catalog: member.share_catalog === true,
        share_bio: member.share_bio === true,
        share_banner: member.share_banner === true,
        share_website: member.share_website === true,
        share_social_links: member.share_social_links === true,
        share_contacts: member.share_contacts === true,
        share_calendar_crm: member.share_calendar_crm === true,
        updated_at: now
      }
      if (body?.shareCatalog !== undefined) patch.share_catalog = !!body.shareCatalog
      if (body?.shareBio !== undefined) patch.share_bio = !!body.shareBio
      if (body?.shareBanner !== undefined) patch.share_banner = !!body.shareBanner
      if (body?.shareWebsite !== undefined) patch.share_website = !!body.shareWebsite
      if (body?.shareSocialLinks !== undefined) patch.share_social_links = !!body.shareSocialLinks
      if (body?.shareContacts !== undefined) patch.share_contacts = !!body.shareContacts
      if (body?.shareCalendarCrm !== undefined) patch.share_calendar_crm = !!body.shareCalendarCrm

      await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(team.id)}&profile_id=neq.${encodeURIComponent(team.owner_profile_id)}&deleted=eq.false`,
        {
          method: 'PATCH',
          body: patch,
          prefer: 'return=minimal'
        }
      )
      return json({ ok: true, id: memberId, applied: true })
    }

    // Update individual member sharing settings (team owner only)
    if (
      body?.shareCatalog !== undefined || body?.share_catalog !== undefined ||
      body?.shareBio !== undefined || body?.share_bio !== undefined ||
      body?.shareBanner !== undefined || body?.share_banner !== undefined ||
      body?.shareWebsite !== undefined || body?.share_website !== undefined ||
      body?.shareSocialLinks !== undefined || body?.share_social_links !== undefined ||
      body?.shareContacts !== undefined || body?.share_contacts !== undefined ||
      body?.shareCalendarCrm !== undefined || body?.share_calendar_crm !== undefined
    ) {
      if (!isOwner) return bad('Only the team owner can manage member sharing', 403)
      const ownerType = await getProfilePersonalType(env, profile.id)
      if (!canActAsTeamManager(ownerType, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      const patch = { updated_at: new Date().toISOString() }
      if (body?.shareCatalog !== undefined || body?.share_catalog !== undefined) {
        patch.share_catalog = !!(body.shareCatalog ?? body.share_catalog)
      }
      if (body?.shareBio !== undefined || body?.share_bio !== undefined) {
        patch.share_bio = !!(body.shareBio ?? body.share_bio)
      }
      if (body?.shareBanner !== undefined || body?.share_banner !== undefined) {
        patch.share_banner = !!(body.shareBanner ?? body.share_banner)
      }
      if (body?.shareWebsite !== undefined || body?.share_website !== undefined) {
        patch.share_website = !!(body.shareWebsite ?? body.share_website)
      }
      if (body?.shareSocialLinks !== undefined || body?.share_social_links !== undefined) {
        patch.share_social_links = !!(body.shareSocialLinks ?? body.share_social_links)
      }
      if (body?.shareContacts !== undefined || body?.share_contacts !== undefined) {
        patch.share_contacts = !!(body.shareContacts ?? body.share_contacts)
      }
      if (body?.shareCalendarCrm !== undefined || body?.share_calendar_crm !== undefined) {
        patch.share_calendar_crm = !!(body.shareCalendarCrm ?? body.share_calendar_crm)
      }
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: patch,
        prefer: 'return=minimal'
      })
      const updatedMem = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&select=*`)
      return json({ ok: true, id: memberId, member: mapTeamMemberRow(updatedMem?.[0] || { ...member, ...patch }) })
    }

    // Members cannot leave after accepting
    if (body?.action === 'leave') {
      return bad('Team members cannot leave after accepting an invite', 403)
    }

    // Soft-remove member (Executive lead only)
    if (body?.deleted === true || body?.action === 'remove') {
      if (member.profile_id === team.owner_profile_id) {
        return bad('Cannot remove the team owner. Transfer ownership first.', 403)
      }
      if (!isOwner || !canActAsTeamManager(actorRole, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      await softDeleteRow(env, {
        table: 'team_members',
        id: memberId,
        actor: profile.login_email || profile.id,
        extra: { updated_at: new Date().toISOString() }
      })
      if (member.profile_id) {
        await clearAssistantStandinRefsToProfile(env, member.profile_id)
      }
      return json({ ok: true, id: memberId, deleted: true })
    }

    // Restore soft-removed member
    if (body?.deleted === false || body?.action === 'restore') {
      if (!isOwner || !canActAsTeamManager(actorRole, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      await restoreRow(env, {
        table: 'team_members',
        id: memberId,
        extra: { updated_at: new Date().toISOString() }
      })
      return json({ ok: true, id: memberId, deleted: false })
    }

    // Assign role
    if (body?.role !== undefined) {
      const nextRole = normalizePersonalType(body.role)
      if (!assignableTeamRoles(packageCeiling).includes(nextRole)) {
        return bad(
          `This team package only includes ${assignableTeamRoles(packageCeiling).join(', ')} roles`,
          403
        )
      }
      if (!isOwner || !canActAsTeamManager(actorRole, true)) {
        return bad('Team manager tools require an Executive Exclusive lead', 403)
      }
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: { role: nextRole, updated_at: new Date().toISOString() },
        prefer: 'return=minimal'
      })
      await syncPersonalTypeAcrossDb(env, {
        profileId: member.profile_id || '',
        cardId: member.card_id || '',
        personalType: nextRole
      })
      const refreshed = await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(team.id)}&deleted=eq.false&select=role`
      )
      const ceiling = resolveTeamPackageCeiling(team, refreshed || [])
      if (ceiling !== normalizePersonalType(team.package_ceiling || '')) {
        await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
          method: 'PATCH',
          body: { package_ceiling: ceiling, updated_at: new Date().toISOString() },
          prefer: 'return=minimal'
        })
      }
      return json({ ok: true, id: memberId, role: nextRole, packageCeiling: ceiling })
    }

    return bad('No changes provided')
  }

  if (pathname === '/api/auth/signup' && method === 'POST') {
    const body = await readJson(request)
    const email = String(body?.loginEmail || body?.email || '').trim().toLowerCase()
    const passwordHash = String(body?.passwordHash || '').trim()
    const slug = String(body?.slug || '').trim()

    if (!email) return bad('Email is required')
    if (!passwordHash) return bad('Password is required')

    let claimCard = null
    let unclaimedProfile = null
    if (slug) {
      const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
      claimCard = cards?.[0]
      if (!claimCard) return bad('Card not found', 404)
      if (claimCard.status === 'linked') {
        return bad('Card already linked to another profile', 409)
      }
      if (claimCard.profile_id) {
        const rows = await sb(
          env,
          `profiles?id=eq.${encodeURIComponent(claimCard.profile_id)}&deleted=eq.false&select=*`
        )
        unclaimedProfile = rows?.[0] || null
        if (!unclaimedProfile) {
          return bad('Card already linked to another profile', 409)
        }
      }
    }

    const existing = await sb(
      env,
      `profiles?or=(login_email.ilike.${encodeURIComponent(email)},email.ilike.${encodeURIComponent(email)})&select=id&limit=5`
    )
    const otherAccount = (existing || []).find(
      (row) => !unclaimedProfile || row.id !== unclaimedProfile.id
    )
    if (otherAccount) return bad('An account with this email already exists', 409)

    const pendingTeamInviteForClaim = claimCard
      ? await findPendingTeamInviteForCard(env, claimCard.id)
      : null
    const provisionalLeadTeam = claimCard
      ? await findTeamByOwnerCard(env, claimCard.id)
      : null
    const isDesignatedLead = !!(provisionalLeadTeam && !provisionalLeadTeam.owner_profile_id)
    const claimPersonalType =
      claimCard?.kind === 'personal'
        ? normalizePersonalType(claimCard.personal_type || 'business')
        : ''
    const isTeamOwnerClaim =
      isDesignatedLead ||
      (!pendingTeamInviteForClaim &&
        (claimPersonalType === 'business' || claimPersonalType === 'executive_exclusive'))
    let ownerIntegrations = null
    if (isTeamOwnerClaim) {
      ownerIntegrations = parseTeamIntegrationsFromBody(body || {})
      const existing = teamIntegrationsFromRow(provisionalLeadTeam)
      const existingMeetingOk =
        existing.meetingTool === 'google' ||
        existing.meetingTool === 'microsoft' ||
        existing.meetingTool === 'apple'
      if (!ownerIntegrations.meetingOk && existingMeetingOk) {
        ownerIntegrations = {
          ...ownerIntegrations,
          meetingTool: existing.meetingTool,
          meetingOk: true
        }
      }
      if (
        body?.usesCrm === undefined &&
        body?.uses_crm === undefined &&
        existing.usesCrm
      ) {
        ownerIntegrations = {
          ...ownerIntegrations,
          usesCrm: true,
          crmProvider: existing.crmProvider,
          crmOther: existing.crmOther,
          crmOk:
            !existing.usesCrm ||
            ['salesforce', 'zoho', 'hubspot', 'odoo', 'sage', 'other'].includes(existing.crmProvider)
        }
      }
      if (!ownerIntegrations.meetingOk) return bad('Choose Google Meet or Microsoft')
      if (ownerIntegrations.usesCrm && !ownerIntegrations.crmOk) return bad('Choose the CRM you use')
    }

    const cardType = claimCard
      ? (claimCard.kind === 'personal' ? 'personal' : 'table')
      : (body.cardType === 'table' ? 'table' : 'personal')
    const seeded = claimProfileFields(body, claimCard)
    const id = unclaimedProfile?.id || uid('prof')
    if (unclaimedProfile) {
      await sb(env, `profiles?id=eq.${encodeURIComponent(id)}`, {
        method: 'PATCH',
        body: {
          card_type: cardType,
          name: seeded.name || unclaimedProfile.name || '',
          title: seeded.title || unclaimedProfile.title || '',
          company: seeded.company || unclaimedProfile.company || '',
          email,
          phone: seeded.phone || unclaimedProfile.phone || '',
          login_email: email,
          login_phone: body.loginPhone || seeded.phone || unclaimedProfile.login_phone || '',
          password_hash: passwordHash,
          is_claimed: true,
          signup_source: unclaimedProfile.signup_source || 'web',
          checkin_form:
            unclaimedProfile.checkin_form && typeof unclaimedProfile.checkin_form === 'object'
              ? Object.fromEntries(
                  Object.entries(unclaimedProfile.checkin_form).filter(([k]) => k !== '_tap_is_claimed')
                )
              : {},
          updated_at: new Date().toISOString()
        },
        prefer: 'return=minimal'
      })
    } else {
      await sb(env, 'profiles', {
        method: 'POST',
        body: {
          id,
          card_type: cardType,
          name: seeded.name,
          title: seeded.title,
          company: seeded.company,
          email,
          phone: seeded.phone,
          login_email: email,
          login_phone: body.loginPhone || seeded.phone || '',
          password_hash: passwordHash,
          is_claimed: true,
          signup_source: 'web'
        },
        prefer: 'return=minimal'
      })
    }

    if (claimCard) {
      const claimed = await sb(
        env,
        `cards?slug=eq.${encodeURIComponent(slug)}&status=eq.unlinked`,
        {
          method: 'PATCH',
          body: {
            profile_id: id,
            status: 'linked',
            linked_at: new Date().toISOString()
          },
          prefer: 'return=representation'
        }
      )
      if (!claimed?.length) {
        await softDeleteRow(env, {
          table: 'profiles',
          id,
          actor: 'signup_claim_conflict',
          extra: { updated_at: new Date().toISOString() }
        })
        return bad('Card was claimed by another profile', 409)
      }
      // Attach any pending team invites for this card to the new profile
      await sb(
        env,
        `team_members?card_id=eq.${encodeURIComponent(claimCard.id)}&deleted=eq.false&status=eq.pending_claim`,
        {
          method: 'PATCH',
          body: {
            profile_id: id,
            updated_at: new Date().toISOString()
          },
          prefer: 'return=minimal'
        }
      )
    }

    const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(id)}&select=*`)
    const newProfile = profiles?.[0]
    if (newProfile) {
      try {
        await claimProvisionalTeamsForProfile(env, newProfile)
      } catch (_) {
        /* non-fatal */
      }
    }

    const pendingTeamInvite = isDesignatedLead
      ? null
      : claimCard
        ? await findPendingTeamInviteForCard(env, claimCard.id, id)
        : pendingTeamInviteForClaim
    let leadAssigned = false
    if (isDesignatedLead && provisionalLeadTeam && newProfile && claimCard) {
      try {
        leadAssigned = await assignDesignatedLead(env, provisionalLeadTeam, newProfile, claimCard)
        if (leadAssigned && ownerIntegrations) {
          await applyTeamIntegrations(env, provisionalLeadTeam.id, ownerIntegrations)
        }
      } catch (err) {
        await logAppError(env, {
          source: 'team_integrations',
          message: err?.message || String(err),
          stack: err?.stack || '',
          path: pathname,
          method,
          context: { kind: 'signup_designated_lead' }
        })
      }
    }
    if (!leadAssigned && ownerIntegrations && newProfile) {
      try {
        const team = await getOrCreateOwnedTeam(env, newProfile)
        if (team?.id) await applyTeamIntegrations(env, team.id, ownerIntegrations)
      } catch (err) {
        await logAppError(env, {
          source: 'team_integrations',
          message: err?.message || String(err),
          stack: err?.stack || '',
          path: pathname,
          method,
          context: { kind: 'signup_team_integrations' }
        })
      }
    }

    const token = uid('tok')
    const expires = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
    await sb(env, 'sessions', {
      method: 'POST',
      body: { id: uid('sess'), profile_id: id, token, expires_at: expires },
      prefer: 'return=minimal'
    })

    const pub = await publicProfile(env, newProfile || profiles?.[0], { includeCards: true, includePrivate: true })
    // Fire-and-forget welcome email
    sendWelcomeEmail(env, {
      email,
      name: pub?.name || body.name || '',
      cardType: pub?.cardType || cardType
    }).catch((err) => logAppError(env, {
      source: 'email',
      message: err?.message || String(err),
      stack: err?.stack || '',
      path: pathname,
      method,
      context: { kind: 'welcome_email' }
    }))
    return json({ ok: true, token, profile: pub, pendingTeamInvite })
  }

  if (pathname === '/api/auth/login' && method === 'POST') {
    const body = await readJson(request)
    const id = String(body?.identifier || '').trim().toLowerCase()
    if (!id) return bad('Identifier required')
    let profiles = await sb(
      env,
      `profiles?or=(login_email.ilike.${encodeURIComponent(id)},email.ilike.${encodeURIComponent(id)},login_phone.eq.${encodeURIComponent(body.identifier.trim())},phone.eq.${encodeURIComponent(body.identifier.trim())})&select=*&limit=1`
    )
    const profile = profiles?.[0]
    if (!profile) return bad('Account not found', 404)
    if (profile.password_hash && body.passwordHash && profile.password_hash !== body.passwordHash) {
      return bad('Invalid password', 401)
    }
    const token = uid('tok')
    const expires = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
    await sb(env, 'sessions', {
      method: 'POST',
      body: { id: uid('sess'), profile_id: profile.id, token, expires_at: expires },
      prefer: 'return=minimal'
    })
    const loginEmail = String(profile.login_email || profile.email || '').trim().toLowerCase()
    try {
      await claimProvisionalTeamsForProfile(env, profile)
    } catch (_) {
      /* non-fatal */
    }
    if (isDeliverableEmail(loginEmail)) {
      sendLoginAlertEmail(env, {
        email: loginEmail,
        name: profile.name || ''
      }).catch((err) => logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'login_alert_email' }
      }))
    }
    return json({ ok: true, token, profile: await publicProfile(env, profile, { includeCards: true, includePrivate: true }) })
  }

  if (pathname === '/api/me/password' && method === 'PUT') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const currentHash = String(body?.currentPasswordHash || '').trim().toLowerCase()
    const nextHash = String(body?.newPasswordHash || '').trim().toLowerCase()
    if (!/^[0-9a-f]{8}$/.test(nextHash)) return bad('Invalid new password')
    const stored = String(profile.password_hash || '').trim().toLowerCase()
    if (stored && stored !== currentHash) return bad('Current password is incorrect.', 401)
    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: { password_hash: nextHash, updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
    return json({ ok: true })
  }

  if (pathname === '/api/auth/forgot-password' && method === 'POST') {
    const body = await readJson(request)
    const id = String(body?.identifier || body?.email || '').trim()
    const idLower = id.toLowerCase()
    // Always return the same message to avoid account enumeration.
    const okMsg =
      'If an account exists for that email, we sent a temporary password. Log in, then change your password from Edit profile.'
    if (!id || !id.includes('@')) {
      return json({ ok: true, message: okMsg })
    }
    let profiles = await sb(
      env,
      `profiles?or=(login_email.ilike.${encodeURIComponent(idLower)},email.ilike.${encodeURIComponent(idLower)})&select=*&limit=1`
    )
    const profile = profiles?.[0]
    const loginEmail = String(profile?.login_email || profile?.email || '').trim().toLowerCase()
    if (profile && loginEmail.includes('@')) {
      const undeliverable = await rejectUndeliverableEmail(env, loginEmail)
      if (undeliverable) return undeliverable
      const tempPassword = generateTempPassword()
      const passwordHash = hashPassword(tempPassword)
      await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
        method: 'PATCH',
        body: { password_hash: passwordHash },
        prefer: 'return=minimal'
      })
      try {
        const sent = await sendPasswordResetEmail(env, {
          email: loginEmail,
          name: profile.name || '',
          password: tempPassword
        })
        if (sent?.skipped) return bad('This address cannot receive email', 400)
      } catch (err) {
        if (err?.code === 'undeliverable') return bad('This address cannot receive email', 400)
        logAppError(env, {
          source: 'email',
          message: err?.message || String(err),
          stack: err?.stack || '',
          path: pathname,
          method,
          context: { kind: 'password_reset_email' }
        })
      }
    }
    return json({ ok: true, message: okMsg })
  }

  if (pathname === '/api/shop/products' && method === 'GET') {
    await ensureTwoTierShopCatalog(env)
    const rows = await sb(
      env,
      'sales_products?active=eq.true&deleted=eq.false&select=id,name,default_price,category,active,description,images,video,shop_label,shop_badge,created_at,updated_at&order=name.asc'
    )
    return json({
      ok: true,
      products: (rows || []).map((row) => mapSalesProductPublic(row))
    })
  }

  if (pathname === '/api/sales/products' && method === 'GET') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const includeInactive = url.searchParams.get('includeInactive') !== '0'
  const includeDeleted = isSalesElevated(gate.staff) && url.searchParams.get('includeDeleted') === '1'
  const filters = []
  if (includeInactive) {
    // no active filter
  } else {
    filters.push('active=eq.true')
  }
  if (!includeDeleted) {
    filters.push('deleted=eq.false')
  }
  const filter = filters.length ? filters.join('&') + '&' : ''
  const rows = await sb(
    env,
    `sales_products?${filter}select=*&order=name.asc`
  )
  return json({
    ok: true,
    products: (rows || []).map((row) => mapSalesProductRow(row))
  })
  }

  if (pathname === '/api/sales/products' && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const row = salesProductToDb(body, { isNew: true })
  if (!row.name) return bad('Product name is required')
  await upsertSalesRow(env, 'sales_products', row)
  const saved = await sb(
    env,
    `sales_products?id=eq.${encodeURIComponent(row.id)}&select=*`
  )
  const savedRow = saved?.[0] || row
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: 'create',
    entityType: 'product',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.name || row.name,
    summary: `Created product: ${savedRow.name || row.name || row.id}`,
    before: null,
    after: savedRow
  })
  return json({ ok: true, product: mapSalesProductRow(savedRow) })
  }

  const salesProductMatch = pathname.match(/^\/api\/sales\/products\/([^/]+)$/)
  if (salesProductMatch && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesProductMatch[1])
  const body = await readJson(request)
  const existing = await sb(env, `sales_products?id=eq.${encodeURIComponent(id)}&select=*`)
  const beforeRow = existing?.[0] || null
  const row = salesProductToDb({ ...body, id }, { isNew: false })
  if (!row.name) return bad('Product name is required')
  await sb(env, `sales_products?id=eq.${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: {
      name: row.name,
      default_price: row.default_price,
      category: row.category,
      active: row.active,
      description: row.description,
      images: row.images,
      video: row.video,
      shop_label: row.shop_label,
      shop_badge: row.shop_badge,
      updated_at: new Date().toISOString()
    },
    prefer: 'return=minimal'
  })
  const saved = await sb(
    env,
    `sales_products?id=eq.${encodeURIComponent(id)}&select=*`
  )
  const savedRow = saved?.[0]
  if (!savedRow) return bad('Product not found', 404)
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'product',
    entityId: savedRow.id || id,
    entityLabel: savedRow.name || row.name,
    summary: `${beforeRow ? 'Updated' : 'Created'} product: ${savedRow.name || row.name || id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, product: mapSalesProductRow(savedRow) })
  }

  if (salesProductMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesProductMatch[1])
  const existing = await sb(env, `sales_products?id=eq.${encodeURIComponent(id)}&select=*`)
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Product not found', 404)
  return await softDeleteSalesEntity(env, {
    table: 'sales_products',
    id,
    staff: gate.staff,
    entityType: 'product',
    label: beforeRow.name || id,
    beforeRow
  })
  }

  const salesProductRestoreMatch = pathname.match(/^\/api\/sales\/products\/([^/]+)\/restore$/)
  if (salesProductRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesProductRestoreMatch[1])
  const existing = await sb(env, `sales_products?id=eq.${encodeURIComponent(id)}&select=*`)
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Product not found', 404)
  return await restoreSalesEntity(env, {
    table: 'sales_products',
    id,
    staff: gate.staff,
    entityType: 'product',
    label: beforeRow.name || id,
    beforeRow
  })
  }

  if (pathname === '/api/sales/finance' && method === 'GET') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const staff = gate.staff
  const isElevated = isSalesElevated(staff)
  const agentId = String(staff.agentId || '').trim()
  if (!isElevated && !agentId) return bad('Sales account is not linked to an agent', 403)
  const agentActiveErr = await assertStaffAgentActive(env, staff)
  if (agentActiveErr) return agentActiveErr

  // Agents see all teammates for CRM owner labels; finance rows stay scoped below
  const agentQ = isElevated
    ? 'sales_agents?select=*&order=name.asc&limit=1000'
    : 'sales_agents?deleted=eq.false&select=*&order=name.asc&limit=1000'
  const scope = isElevated
    ? ''
    : 'deleted=eq.false&agent_id=eq.' + encodeURIComponent(agentId) + '&'
  // CRM contacts are shared across sales agents; finance docs remain agent-scoped
  const clientsQ = 'sales_clients?deleted=eq.false&select=*&order=updated_at.desc&limit=3000'
  const [agents, orders, quotes, invoices, cash, clientsRaw, meetingsRaw, notesRaw, todosRaw, issuanceQuotes, issuanceInvoices] =
    await Promise.all([
      sb(env, agentQ),
      sb(env, 'sales_orders?' + scope + 'select=*&order=sold_at.desc&limit=2000'),
      sb(env, 'sales_quotes?' + scope + 'select=*&order=created_at.desc&limit=2000'),
      sb(env, 'sales_invoices?' + scope + 'select=*&order=issued_at.desc&limit=2000'),
      sb(env, 'sales_cashflow?' + scope + 'select=*&order=occurred_at.desc&limit=2000'),
      sb(env, clientsQ),
      sb(env, 'sales_client_meetings?deleted=eq.false&select=*&order=meeting_at.desc&limit=5000'),
      sb(env, 'sales_client_notes?deleted=eq.false&select=*&order=created_at.desc&limit=8000'),
      sb(env, 'sales_client_todos?select=*&order=due_at.asc&limit=8000'),
      // Lightweight issuance (no amounts) so CRM stage badges reflect any agent’s docs
      sb(env, 'sales_quotes?deleted=eq.false&select=client_id&limit=5000'),
      sb(env, 'sales_invoices?deleted=eq.false&select=client_id&limit=5000')
    ])
  let clients = clientsRaw || []
  const clientsWithQuote = new Set(
    (issuanceQuotes || []).map((r) => r.client_id).filter(Boolean)
  )
  const clientsWithInvoice = new Set(
    (issuanceInvoices || []).map((r) => r.client_id).filter(Boolean)
  )
  let meetings = meetingsRaw || []
  let notes = notesRaw || []
  let todos = todosRaw || []
  if (!isElevated) {
    const ownIds = new Set(
      (clients || []).filter((c) => clientBelongsToAgent(c, agentId)).map((c) => c.id)
    )
    todos = todos.filter((t) => ownIds.has(t.client_id))
  }
  let cashflow = (cash || []).map(mapSalesCashRow)
  if (!isElevated) {
    const orderIds = new Set((orders || []).map((o) => o.id))
    cashflow = cashflow.filter((c) => c.saleId && orderIds.has(c.saleId))
  }
  const mappedClients = clients.map((row) => {
    const mapped = mapSalesClientRow(row)
    const cid = mapped.id
    let saleStage = mapped.saleStage || 'no_sale'
    if (clientsWithInvoice.has(cid)) saleStage = 'invoice'
    else if (clientsWithQuote.has(cid)) saleStage = 'quote'
    return {
      ...mapped,
      saleStage,
      hasIssuedQuote: clientsWithQuote.has(cid),
      hasIssuedInvoice: clientsWithInvoice.has(cid)
    }
  })
  return json({
    ok: true,
    scope: isElevated ? 'all' : 'agent',
    agents: (agents || []).map(mapSalesAgentRow),
    orders: (orders || []).map(mapSalesOrderRow),
    quotes: (quotes || []).map(mapSalesQuoteRow),
    invoices: (invoices || []).map(mapSalesInvoiceRow),
    cashflow,
    clients: mappedClients,
    clientMeetings: meetings.map(mapSalesClientMeetingRow),
    clientNotes: notes.map(mapSalesClientNoteRow),
    clientTodos: todos.map(mapSalesClientTodoRow)
  })
  }

  if (pathname === '/api/sales/changelog' && method === 'GET') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const limit = Math.min(1000, Math.max(1, Number(url.searchParams.get('limit') || 200) || 200))
  const rows = await sb(
    env,
    'sales_change_log?select=*&order=occurred_at.desc&limit=' + limit
  )
  return json({
    ok: true,
    changes: (rows || []).map(mapChangeLogRow)
  })
  }

  if (pathname === '/api/admin/errors' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const limit = Math.min(1000, Math.max(1, Number(url.searchParams.get('limit') || 200) || 200))
    const source = String(url.searchParams.get('source') || '').trim()
    let q = 'app_error_log?select=*&order=occurred_at.desc&limit=' + limit
    if (source) q += '&source=eq.' + encodeURIComponent(source)
    const rows = await sb(env, q)
    return json({
      ok: true,
      errors: (rows || []).map(mapErrorLogRow)
    })
  }

  if (pathname === '/api/admin/errors' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    await logAppError(env, {
      source: String(body?.source || 'client').slice(0, 80),
      message: String(body?.message || 'Client error'),
      stack: String(body?.stack || ''),
      path: String(body?.path || ''),
      method: String(body?.method || ''),
      status: body?.status == null ? null : Number(body.status) || null,
      context: body?.context && typeof body.context === 'object' ? body.context : {},
      actor: gate.staff
    })
    return json({ ok: true })
  }

  // Public client error sink (no auth) so every frontend failure can be logged.
  if (pathname === '/api/client-errors' && method === 'POST') {
    const body = await readJson(request)
    await logAppError(env, {
      source: 'client',
      message: String(body?.message || 'Client error').slice(0, 4000),
      stack: String(body?.stack || '').slice(0, 8000),
      path: String(body?.path || '').slice(0, 500),
      method: String(body?.method || '').slice(0, 16),
      status: body?.status == null ? null : Number(body.status) || null,
      context: body?.context && typeof body.context === 'object' ? body.context : {}
    })
    return json({ ok: true })
  }

  if (pathname === '/api/sales/agents' && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const existingId = String(body?.id || '').trim()
  const existing = existingId
    ? await sb(env, 'sales_agents?id=eq.' + encodeURIComponent(existingId) + '&select=*')
    : []
  const beforeRow = existing?.[0] || null
  const row = salesAgentToDb(body, { isNew: !beforeRow })
  if (!row.id) return bad('Agent id required')
  if (!row.name) return bad('Agent name is required')
  const payload = {
    ...row,
    created_at: beforeRow?.created_at || body?.createdAt || row.created_at || new Date().toISOString()
  }
  await upsertSalesRow(env, 'sales_agents', payload)
  const saved = await sb(env, 'sales_agents?id=eq.' + encodeURIComponent(row.id) + '&select=*')
  const savedRow = saved?.[0] || payload
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'agent',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.name || row.name,
    summary: `${beforeRow ? 'Updated' : 'Created'} agent: ${savedRow.name || row.name || row.id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, agent: mapSalesAgentRow(savedRow) })
  }

  const salesAgentMatch = pathname.match(/^\/api\/sales\/agents\/([^/]+)$/)
  if (salesAgentMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesAgentMatch[1])
  const existing = await sb(env, 'sales_agents?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Agent not found', 404)
  // Keep Overview in sync: soft-delete this agent's sales/quotes/invoices/cash with them
  const now = new Date().toISOString()
  for (const table of ['sales_orders', 'sales_quotes', 'sales_invoices', 'sales_cashflow']) {
    const body =
      table === 'sales_cashflow'
        ? { deleted: true, deleted_at: now, deleted_by: gate.staff?.email || gate.staff?.id || 'agent-delete' }
        : {
            deleted: true,
            deleted_at: now,
            deleted_by: gate.staff?.email || gate.staff?.id || 'agent-delete',
            updated_at: now
          }
    await sb(env, `${table}?agent_id=eq.${encodeURIComponent(id)}&deleted=eq.false`, {
      method: 'PATCH',
      body,
      prefer: 'return=minimal'
    })
  }
  return await softDeleteSalesEntity(env, {
    table: 'sales_agents',
    id,
    staff: gate.staff,
    entityType: 'agent',
    label: beforeRow.name || id,
    beforeRow
  })
  }

  const salesAgentRestoreMatch = pathname.match(/^\/api\/sales\/agents\/([^/]+)\/restore$/)
  if (salesAgentRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesAgentRestoreMatch[1])
  const existing = await sb(env, 'sales_agents?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Agent not found', 404)
  return await restoreSalesEntity(env, {
    table: 'sales_agents',
    id,
    staff: gate.staff,
    entityType: 'agent',
    label: beforeRow.name || id,
    beforeRow
  })
  }

  if (pathname === '/api/sales/orders' && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const existingId = String(body?.id || '').trim()
  const existing = existingId
    ? await sb(env, 'sales_orders?id=eq.' + encodeURIComponent(existingId) + '&select=*')
    : []
  const beforeRow = existing?.[0] || null
  if (beforeRow && beforeRow.deleted === true && !isSalesElevated(gate.staff)) {
    return bad('Cannot update deleted order', 403)
  }
  const row = salesOrderToDb(body, { isNew: !beforeRow })
  const effectiveAgentId = beforeRow?.agent_id || row.agent_id || ''
  const denied = assertAgentAccess(gate.staff, effectiveAgentId)
  if (denied) return denied
  if (gate.staff.role === 'sales') row.agent_id = gate.staff.agentId
  if (row.agent_id) await ensureSalesAgentExists(env, row.agent_id, gate.staff)
  row.product_id = await ensureSalesProductOrNull(env, row.product_id)
  const payload = {
    ...row,
    created_at: beforeRow?.created_at || body?.createdAt || row.created_at || new Date().toISOString()
  }
  await upsertSalesRow(env, 'sales_orders', payload)
  const saved = await sb(env, 'sales_orders?id=eq.' + encodeURIComponent(row.id) + '&select=*')
  const savedRow = saved?.[0] || payload
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'order',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.customer_name || row.customer_name || row.id,
    summary: `${beforeRow ? 'Updated' : 'Created'} order: ${savedRow.customer_name || row.customer_name || row.id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, order: mapSalesOrderRow(savedRow) })
  }

  const salesOrderMatch = pathname.match(/^\/api\/sales\/orders\/([^/]+)$/)
  if (salesOrderMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesOrderMatch[1])
  const existing = await sb(env, 'sales_orders?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Order not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await softDeleteSalesEntity(env, {
    table: 'sales_orders',
    id,
    staff: gate.staff,
    entityType: 'order',
    label: beforeRow.customer_name || id,
    beforeRow
  })
  }

  const salesOrderRestoreMatch = pathname.match(/^\/api\/sales\/orders\/([^/]+)\/restore$/)
  if (salesOrderRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesOrderRestoreMatch[1])
  const existing = await sb(env, 'sales_orders?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Order not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await restoreSalesEntity(env, {
    table: 'sales_orders',
    id,
    staff: gate.staff,
    entityType: 'order',
    label: beforeRow.customer_name || id,
    beforeRow
  })
  }

  if (pathname === '/api/sales/quotes' && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const existingId = String(body?.id || '').trim()
  const existing = existingId
    ? await sb(env, 'sales_quotes?id=eq.' + encodeURIComponent(existingId) + '&select=*')
    : []
  const beforeRow = existing?.[0] || null
  if (beforeRow && beforeRow.deleted === true && !isSalesElevated(gate.staff)) {
    return bad('Cannot update deleted quote', 403)
  }
  const row = salesQuoteToDb(body, { isNew: !beforeRow })
  const effectiveAgentId = beforeRow?.agent_id || row.agent_id || ''
  const denied = assertAgentAccess(gate.staff, effectiveAgentId)
  if (denied) return denied
  if (gate.staff.role === 'sales') row.agent_id = gate.staff.agentId
  if (row.agent_id) await ensureSalesAgentExists(env, row.agent_id, gate.staff)
  row.product_id = await ensureSalesProductOrNull(env, row.product_id)
  const payload = {
    ...row,
    created_at: beforeRow?.created_at || body?.createdAt || row.created_at || new Date().toISOString()
  }
  await upsertSalesRow(env, 'sales_quotes', payload)
  const saved = await sb(env, 'sales_quotes?id=eq.' + encodeURIComponent(row.id) + '&select=*')
  const savedRow = saved?.[0] || payload
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'quote',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.quote_number || row.quote_number || savedRow.customer_name || row.customer_name || row.id,
    summary: `${beforeRow ? 'Updated' : 'Created'} quote: ${savedRow.quote_number || row.quote_number || savedRow.customer_name || row.customer_name || row.id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, quote: mapSalesQuoteRow(savedRow) })
  }

  const salesQuoteMatch = pathname.match(/^\/api\/sales\/quotes\/([^/]+)$/)
  if (salesQuoteMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesQuoteMatch[1])
  const existing = await sb(env, 'sales_quotes?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Quote not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await softDeleteSalesEntity(env, {
    table: 'sales_quotes',
    id,
    staff: gate.staff,
    entityType: 'quote',
    label: beforeRow.quote_number || beforeRow.customer_name || id,
    beforeRow
  })
  }

  const salesQuoteRestoreMatch = pathname.match(/^\/api\/sales\/quotes\/([^/]+)\/restore$/)
  if (salesQuoteRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesQuoteRestoreMatch[1])
  const existing = await sb(env, 'sales_quotes?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Quote not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await restoreSalesEntity(env, {
    table: 'sales_quotes',
    id,
    staff: gate.staff,
    entityType: 'quote',
    label: beforeRow.quote_number || beforeRow.customer_name || id,
    beforeRow
  })
  }

  if (pathname === '/api/sales/invoices' && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const existingId = String(body?.id || '').trim()
  const existing = existingId
    ? await sb(env, 'sales_invoices?id=eq.' + encodeURIComponent(existingId) + '&select=*')
    : []
  const beforeRow = existing?.[0] || null
  if (beforeRow && beforeRow.deleted === true && !isSalesElevated(gate.staff)) {
    return bad('Cannot update deleted invoice', 403)
  }
  const row = salesInvoiceToDb(body, { isNew: !beforeRow })
  const effectiveAgentId = beforeRow?.agent_id || row.agent_id || ''
  const denied = assertAgentAccess(gate.staff, effectiveAgentId)
  if (denied) return denied
  if (gate.staff.role === 'sales') row.agent_id = gate.staff.agentId
  if (row.agent_id) await ensureSalesAgentExists(env, row.agent_id, gate.staff)
  row.product_id = await ensureSalesProductOrNull(env, row.product_id)
  const payload = {
    ...row,
    created_at: beforeRow?.created_at || body?.createdAt || row.created_at || new Date().toISOString()
  }
  await upsertSalesRow(env, 'sales_invoices', payload)
  const saved = await sb(env, 'sales_invoices?id=eq.' + encodeURIComponent(row.id) + '&select=*')
  const savedRow = saved?.[0] || payload
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'invoice',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.invoice_number || row.invoice_number || savedRow.customer_name || row.customer_name || row.id,
    summary: `${beforeRow ? 'Updated' : 'Created'} invoice: ${savedRow.invoice_number || row.invoice_number || savedRow.customer_name || row.customer_name || row.id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, invoice: mapSalesInvoiceRow(savedRow) })
  }

  const salesInvoiceMatch = pathname.match(/^\/api\/sales\/invoices\/([^/]+)$/)
  if (salesInvoiceMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesInvoiceMatch[1])
  const existing = await sb(env, 'sales_invoices?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Invoice not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await softDeleteSalesEntity(env, {
    table: 'sales_invoices',
    id,
    staff: gate.staff,
    entityType: 'invoice',
    label: beforeRow.invoice_number || beforeRow.customer_name || id,
    beforeRow
  })
  }

  const salesInvoiceRestoreMatch = pathname.match(/^\/api\/sales\/invoices\/([^/]+)\/restore$/)
  if (salesInvoiceRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesInvoiceRestoreMatch[1])
  const existing = await sb(env, 'sales_invoices?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Invoice not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await restoreSalesEntity(env, {
    table: 'sales_invoices',
    id,
    staff: gate.staff,
    entityType: 'invoice',
    label: beforeRow.invoice_number || beforeRow.customer_name || id,
    beforeRow
  })
  }

  if (pathname === '/api/sales/cashflow' && method === 'PUT') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const body = await readJson(request)
  const existingId = String(body?.id || '').trim()
  const existing = existingId
    ? await sb(
        env,
        'sales_cashflow?id=eq.' + encodeURIComponent(existingId) + '&select=*'
      )
    : []
  const beforeRow = existing?.[0] || null
  if (beforeRow && beforeRow.deleted === true && !isSalesElevated(gate.staff)) {
    return bad('Cannot update deleted cash entry', 403)
  }
  const createdAt = beforeRow?.created_at || body?.createdAt || new Date().toISOString()
  const row = salesCashToDb(body, { isNew: !beforeRow })
  const effectiveAgentId = beforeRow?.agent_id || row.agent_id || ''
  const denied = assertAgentAccess(gate.staff, effectiveAgentId)
  if (denied) return denied
  if (gate.staff.role === 'sales') {
    row.agent_id = gate.staff.agentId || row.agent_id
    if (!row.agent_id) return bad('Sales account is not linked to an agent', 403)
  }
  if (!row.description) return bad('Description required')
  if (!(row.amount > 0)) return bad('Amount must be greater than 0')

  if (row.agent_id) {
    await ensureSalesAgentExists(env, row.agent_id, gate.staff)
  }

  if (row.sale_id) {
    const saleHit = await sb(
      env,
      'sales_orders?id=eq.' + encodeURIComponent(row.sale_id) + '&select=id&limit=1'
    )
    if (!saleHit?.[0]) row.sale_id = null
  }

  const payload = {
    ...row,
    created_at: createdAt
  }
  await upsertSalesRow(env, 'sales_cashflow', payload)
  const saved = await sb(env, 'sales_cashflow?id=eq.' + encodeURIComponent(row.id) + '&select=*')
  const savedRow = saved?.[0] || payload
  await writeSalesChangeLog(env, {
    staff: gate.staff,
    action: beforeRow ? 'update' : 'create',
    entityType: 'cashflow',
    entityId: savedRow.id || row.id,
    entityLabel: savedRow.description || row.description || row.id,
    summary: `${beforeRow ? 'Updated' : 'Created'} cashflow entry: ${savedRow.description || row.description || row.id}`,
    before: beforeRow,
    after: savedRow
  })
  return json({ ok: true, entry: mapSalesCashRow(savedRow) })
  }

  const salesCashMatch = pathname.match(/^\/api\/sales\/cashflow\/([^/]+)$/)
  if (salesCashMatch && method === 'DELETE') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesCashMatch[1])
  const existing = await sb(env, 'sales_cashflow?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Cash entry not found', 404)
  const denied = assertAgentAccess(gate.staff, beforeRow.agent_id || '')
  if (denied) return denied
  return await softDeleteSalesEntity(env, {
    table: 'sales_cashflow',
    id,
    staff: gate.staff,
    entityType: 'cashflow',
    label: beforeRow.description || id,
    beforeRow
  })
  }

  const salesCashRestoreMatch = pathname.match(/^\/api\/sales\/cashflow\/([^/]+)\/restore$/)
  if (salesCashRestoreMatch && method === 'POST') {
  const gate = await requireStaff(env, request, { roles: ['admin', 'manager'] })
  if (gate.error) return gate.error
  const id = decodeURIComponent(salesCashRestoreMatch[1])
  const existing = await sb(env, 'sales_cashflow?id=eq.' + encodeURIComponent(id) + '&select=*')
  const beforeRow = existing?.[0]
  if (!beforeRow) return bad('Cash entry not found', 404)
  return await restoreSalesEntity(env, {
    table: 'sales_cashflow',
    id,
    staff: gate.staff,
    entityType: 'cashflow',
    label: beforeRow.description || id,
    beforeRow
  })
  }

  // ---- Sales CRM (shared contacts; finance stays private on other endpoints) ----
  if (pathname === '/api/sales/clients' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const includeDeleted = url.searchParams.get('includeDeleted') === '1'
    const elevated = isSalesElevated(gate.staff)
    const agentId = String(gate.staff.agentId || '').trim()
    if (!elevated && !agentId) return bad('Sales account is not linked to an agent', 403)
    const q = includeDeleted
      ? 'sales_clients?select=*&order=updated_at.desc&limit=3000'
      : 'sales_clients?deleted=eq.false&select=*&order=updated_at.desc&limit=3000'
    const [clientsRaw, meetingsRaw, notesRaw, todosRaw] = await Promise.all([
      sb(env, q),
      sb(env, 'sales_client_meetings?deleted=eq.false&select=*&order=meeting_at.desc&limit=5000'),
      sb(env, 'sales_client_notes?deleted=eq.false&select=*&order=created_at.desc&limit=8000'),
      sb(env, 'sales_client_todos?select=*&order=due_at.asc&limit=8000')
    ])
    const clients = clientsRaw || []
    const meetings = meetingsRaw || []
    const notes = notesRaw || []
    let todos = todosRaw || []
    if (!elevated) {
      const ownIds = new Set(
        clients.filter((c) => clientBelongsToAgent(c, agentId)).map((c) => c.id)
      )
      todos = todos.filter((t) => ownIds.has(t.client_id))
    }
    return json({
      ok: true,
      clients: clients.map(mapSalesClientRow),
      meetings: meetings.map(mapSalesClientMeetingRow),
      notes: notes.map(mapSalesClientNoteRow),
      todos: todos.map(mapSalesClientTodoRow)
    })
  }

  if (pathname === '/api/sales/clients' && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const existingId = String(body?.id || '').trim()
    const existing = existingId
      ? await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(existingId) + '&select=*')
      : []
    const beforeRow = existing?.[0] || null
    if (beforeRow && beforeRow.deleted === true && !isSalesElevated(gate.staff)) {
      return bad('Cannot update a deleted client', 403)
    }
    if (beforeRow) {
      const denied = assertClientAccess(gate.staff, beforeRow)
      if (denied) return denied
    }
    const row = salesClientToDb(body, { isNew: !beforeRow, staff: gate.staff })
    if (!row.id) return bad('Client id required')
    if (!row.name) return bad('Prospect name is required')
    // Preserve creator fields on update; sales agents cannot reassign ownership
    const payload = {
      ...row,
      created_at: beforeRow?.created_at || row.created_at || new Date().toISOString(),
      created_by_agent_id: beforeRow?.created_by_agent_id || row.created_by_agent_id,
      created_by_user_id: beforeRow?.created_by_user_id || row.created_by_user_id,
      created_by_name: beforeRow?.created_by_name || row.created_by_name,
      created_by_email: beforeRow?.created_by_email || row.created_by_email
    }
    if (!isSalesElevated(gate.staff) && gate.staff.agentId) {
      payload.owner_agent_id = beforeRow?.owner_agent_id || gate.staff.agentId
    } else if (!payload.owner_agent_id && gate.staff.agentId) {
      payload.owner_agent_id = gate.staff.agentId
    }
    await upsertSalesRow(env, 'sales_clients', payload)
    const saved = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(row.id) + '&select=*')
    const savedRow = saved?.[0] || payload
    await writeSalesChangeLog(env, {
      staff: gate.staff,
      action: beforeRow ? 'update' : 'create',
      entityType: 'client',
      entityId: row.id,
      entityLabel: savedRow.name || row.id,
      summary: `${beforeRow ? 'Updated' : 'Created'} CRM client: ${savedRow.name || row.id}`,
      before: beforeRow,
      after: savedRow
    })
    return json({ ok: true, client: mapSalesClientRow(savedRow) })
  }

  const salesClientMatch = pathname.match(/^\/api\/sales\/clients\/([^/]+)$/)
  if (salesClientMatch && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesClientMatch[1])
    const clients = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(id) + '&select=*')
    const client = clients?.[0]
    if (!client || client.deleted === true) return bad('Client not found', 404)
    const denied = assertClientRead(gate.staff, client)
    if (denied) return denied
    const email = String(client.email || '').trim().toLowerCase()
    const phone = String(client.phone || '').trim()
    const [meetings, notes, todosRaw, quotesById, invoicesById, ordersById] = await Promise.all([
      sb(env, `sales_client_meetings?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=meeting_at.desc&limit=500`),
      sb(env, `sales_client_notes?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=created_at.desc&limit=800`),
      sb(env, `sales_client_todos?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=due_at.asc&limit=500`),
      sb(env, `sales_quotes?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=created_at.desc&limit=200`),
      sb(env, `sales_invoices?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=issued_at.desc&limit=200`),
      sb(env, `sales_orders?client_id=eq.${encodeURIComponent(id)}&deleted=eq.false&select=*&order=sold_at.desc&limit=200`)
    ])
    let quotes = quotesById || []
    let invoices = invoicesById || []
    let orders = ordersById || []
    // Also match by email/phone for docs not yet linked
    if (email) {
      const [q2, i2, o2] = await Promise.all([
        sb(env, `sales_quotes?customer_email=eq.${encodeURIComponent(email)}&deleted=eq.false&select=*&order=created_at.desc&limit=200`),
        sb(env, `sales_invoices?customer_email=eq.${encodeURIComponent(email)}&deleted=eq.false&select=*&order=issued_at.desc&limit=200`),
        sb(env, `sales_orders?customer_email=eq.${encodeURIComponent(email)}&deleted=eq.false&select=*&order=sold_at.desc&limit=200`)
      ])
      const mergeUnique = (a, b) => {
        const map = new Map()
        for (const r of [...(a || []), ...(b || [])]) if (r?.id) map.set(r.id, r)
        return [...map.values()]
      }
      quotes = mergeUnique(quotes, q2)
      invoices = mergeUnique(invoices, i2)
      orders = mergeUnique(orders, o2)
    } else if (phone) {
      const [q2, i2, o2] = await Promise.all([
        sb(env, `sales_quotes?customer_phone=eq.${encodeURIComponent(phone)}&deleted=eq.false&select=*&order=created_at.desc&limit=200`),
        sb(env, `sales_invoices?customer_phone=eq.${encodeURIComponent(phone)}&deleted=eq.false&select=*&order=issued_at.desc&limit=200`),
        sb(env, `sales_orders?customer_phone=eq.${encodeURIComponent(phone)}&deleted=eq.false&select=*&order=sold_at.desc&limit=200`)
      ])
      const mergeUnique = (a, b) => {
        const map = new Map()
        for (const r of [...(a || []), ...(b || [])]) if (r?.id) map.set(r.id, r)
        return [...map.values()]
      }
      quotes = mergeUnique(quotes, q2)
      invoices = mergeUnique(invoices, i2)
      orders = mergeUnique(orders, o2)
    }
    // Shared issuance: all agents see docs exist; amounts redacted for other agents' docs
    return json({
      ok: true,
      client: mapSalesClientRow(client),
      meetings: (meetings || []).map(mapSalesClientMeetingRow),
      notes: (notes || []).map(mapSalesClientNoteRow),
      todos: (isSalesElevated(gate.staff) || clientBelongsToAgent(client, gate.staff.agentId)
        ? todosRaw || []
        : []
      ).map(mapSalesClientTodoRow),
      quotes: quotes.map((r) => redactFinanceMappedForViewer(mapSalesQuoteRow(r), gate.staff)),
      invoices: invoices.map((r) => redactFinanceMappedForViewer(mapSalesInvoiceRow(r), gate.staff)),
      orders: orders.map((r) => redactFinanceMappedForViewer(mapSalesOrderRow(r), gate.staff))
    })
  }

  if (salesClientMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesClientMatch[1])
    const existing = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(id) + '&select=*')
    const beforeRow = existing?.[0]
    if (!beforeRow) return bad('Client not found', 404)
    const denied = assertClientAccess(gate.staff, beforeRow)
    if (denied) return denied
    await softDeleteRow(env, {
      table: 'sales_clients',
      id,
      actor: gate.staff.email || gate.staff.id || 'staff',
      extra: { updated_at: new Date().toISOString() }
    })
    await writeSalesChangeLog(env, {
      staff: gate.staff,
      action: 'delete',
      entityType: 'client',
      entityId: id,
      entityLabel: beforeRow.name || id,
      summary: `Deleted CRM client: ${beforeRow.name || id}`,
      before: beforeRow,
      after: { ...beforeRow, deleted: true }
    })
    return json({ ok: true, id, deleted: true })
  }

  const salesClientRestoreMatch = pathname.match(/^\/api\/sales\/clients\/([^/]+)\/restore$/)
  if (salesClientRestoreMatch && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesClientRestoreMatch[1])
    const existing = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(id) + '&select=*')
    const beforeRow = existing?.[0]
    if (!beforeRow) return bad('Client not found', 404)
    return await restoreSalesEntity(env, {
      table: 'sales_clients',
      id,
      staff: gate.staff,
      entityType: 'client',
      label: beforeRow.name || id,
      beforeRow
    })
  }

  if (pathname === '/api/sales/client-meetings' && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const existingId = String(body?.id || '').trim()
    const existing = existingId
      ? await sb(env, 'sales_client_meetings?id=eq.' + encodeURIComponent(existingId) + '&select=*')
      : []
    const beforeRow = existing?.[0] || null
    const row = salesClientMeetingToDb(body, { isNew: !beforeRow, staff: gate.staff })
    if (!row.id) return bad('Meeting id required')
    if (!row.client_id) return bad('Client is required')
    const clients = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(row.client_id) + '&select=*')
    const clientRow = clients?.[0]
    if (!clientRow || clientRow.deleted === true) return bad('Client not found', 404)
    const denied = assertClientRead(gate.staff, clientRow)
    if (denied) return denied
    const payload = {
      ...row,
      created_at: beforeRow?.created_at || row.created_at || new Date().toISOString(),
      created_by_agent_id: beforeRow?.created_by_agent_id || row.created_by_agent_id,
      created_by_user_id: beforeRow?.created_by_user_id || row.created_by_user_id,
      created_by_name: beforeRow?.created_by_name || row.created_by_name,
      created_by_email: beforeRow?.created_by_email || row.created_by_email
    }
    await upsertSalesRow(env, 'sales_client_meetings', payload)
    const saved = await sb(env, 'sales_client_meetings?id=eq.' + encodeURIComponent(row.id) + '&select=*')
    await sb(env, `sales_clients?id=eq.${encodeURIComponent(row.client_id)}`, {
      method: 'PATCH',
      body: { updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
    return json({ ok: true, meeting: mapSalesClientMeetingRow(saved?.[0] || payload) })
  }

  const salesMeetingMatch = pathname.match(/^\/api\/sales\/client-meetings\/([^/]+)$/)
  if (salesMeetingMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesMeetingMatch[1])
    const existing = await sb(env, 'sales_client_meetings?id=eq.' + encodeURIComponent(id) + '&select=*')
    if (!existing?.[0]) return bad('Meeting not found', 404)
    const clients = await sb(
      env,
      'sales_clients?id=eq.' + encodeURIComponent(existing[0].client_id || '') + '&select=*'
    )
    const denied = assertClientRead(gate.staff, clients?.[0])
    if (denied) return denied
    await softDeleteRow(env, {
      table: 'sales_client_meetings',
      id,
      actor: gate.staff.email || gate.staff.id || 'staff',
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id, deleted: true })
  }

  if (pathname === '/api/sales/client-todos' && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const existingId = String(body?.id || '').trim()
    const existing = existingId
      ? await sb(env, 'sales_client_todos?id=eq.' + encodeURIComponent(existingId) + '&select=*')
      : []
    const beforeRow = existing?.[0] || null
    const row = salesClientTodoToDb(body, { isNew: !beforeRow, staff: gate.staff })
    if (!row.id) return bad('Todo id required')
    if (!row.client_id) return bad('Client is required')
    if (!row.title) return bad('Todo title is required')
    const clients = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(row.client_id) + '&select=*')
    const clientRow = clients?.[0]
    if (!clientRow || clientRow.deleted === true) return bad('Client not found', 404)
    const denied = assertClientAccess(gate.staff, clientRow)
    if (denied) return denied
    const payload = {
      ...row,
      created_at: beforeRow?.created_at || row.created_at || new Date().toISOString(),
      created_by_agent_id: beforeRow?.created_by_agent_id || row.created_by_agent_id,
      created_by_user_id: beforeRow?.created_by_user_id || row.created_by_user_id,
      created_by_name: beforeRow?.created_by_name || row.created_by_name,
      created_by_email: beforeRow?.created_by_email || row.created_by_email,
      kind: beforeRow?.kind || row.kind,
      owner_agent_id:
        beforeRow?.owner_agent_id ||
        row.owner_agent_id ||
        clientRow.owner_agent_id ||
        clientRow.created_by_agent_id ||
        null
    }
    await upsertSalesRow(env, 'sales_client_todos', payload)
    const saved = await sb(env, 'sales_client_todos?id=eq.' + encodeURIComponent(row.id) + '&select=*')
    return json({ ok: true, todo: mapSalesClientTodoRow(saved?.[0] || payload) })
  }

  const salesTodoMatch = pathname.match(/^\/api\/sales\/client-todos\/([^/]+)$/)
  if (salesTodoMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesTodoMatch[1])
    const existing = await sb(env, 'sales_client_todos?id=eq.' + encodeURIComponent(id) + '&select=*')
    if (!existing?.[0]) return bad('Todo not found', 404)
    const clients = await sb(
      env,
      'sales_clients?id=eq.' + encodeURIComponent(existing[0].client_id || '') + '&select=*'
    )
    const denied = assertClientAccess(gate.staff, clients?.[0])
    if (denied) return denied
    await softDeleteRow(env, {
      table: 'sales_client_todos',
      id,
      actor: gate.staff.email || gate.staff.id || 'staff',
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id, deleted: true })
  }

  if (pathname === '/api/sales/client-notes' && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const existingId = String(body?.id || '').trim()
    const existing = existingId
      ? await sb(env, 'sales_client_notes?id=eq.' + encodeURIComponent(existingId) + '&select=*')
      : []
    const beforeRow = existing?.[0] || null
    const row = salesClientNoteToDb(body, { isNew: !beforeRow, staff: gate.staff })
    if (!row.id) return bad('Note id required')
    if (!row.client_id) return bad('Client is required')
    if (!row.body) return bad('Note text is required')
    const clients = await sb(env, 'sales_clients?id=eq.' + encodeURIComponent(row.client_id) + '&select=*')
    const clientRow = clients?.[0]
    if (!clientRow || clientRow.deleted === true) return bad('Client not found', 404)
    const denied = assertClientRead(gate.staff, clientRow)
    if (denied) return denied
    const payload = {
      ...row,
      created_at: beforeRow?.created_at || row.created_at || new Date().toISOString(),
      created_by_agent_id: beforeRow?.created_by_agent_id || row.created_by_agent_id,
      created_by_user_id: beforeRow?.created_by_user_id || row.created_by_user_id,
      created_by_name: beforeRow?.created_by_name || row.created_by_name,
      created_by_email: beforeRow?.created_by_email || row.created_by_email
    }
    await upsertSalesRow(env, 'sales_client_notes', payload)
    const saved = await sb(env, 'sales_client_notes?id=eq.' + encodeURIComponent(row.id) + '&select=*')
    await sb(env, `sales_clients?id=eq.${encodeURIComponent(row.client_id)}`, {
      method: 'PATCH',
      body: { updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
    return json({ ok: true, note: mapSalesClientNoteRow(saved?.[0] || payload) })
  }

  const salesNoteMatch = pathname.match(/^\/api\/sales\/client-notes\/([^/]+)$/)
  if (salesNoteMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const id = decodeURIComponent(salesNoteMatch[1])
    const existing = await sb(env, 'sales_client_notes?id=eq.' + encodeURIComponent(id) + '&select=*')
    if (!existing?.[0]) return bad('Note not found', 404)
    const clients = await sb(
      env,
      'sales_clients?id=eq.' + encodeURIComponent(existing[0].client_id || '') + '&select=*'
    )
    const denied = assertClientRead(gate.staff, clients?.[0])
    if (denied) return denied
    await softDeleteRow(env, {
      table: 'sales_client_notes',
      id,
      actor: gate.staff.email || gate.staff.id || 'staff',
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id, deleted: true })
  }

  if (pathname === '/api/admin/card-batches' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const name = String(body?.name || '').trim().slice(0, 80)
    if (!name) return bad('Folder name is required')
    const kind = body?.kind === 'personal' ? 'personal' : 'table'
    const personalType =
      kind === 'personal'
        ? normalizePersonalType(body?.personalType || body?.personal_type || 'business')
        : ''
    const batchId = uid('batch')
    const createdAt = new Date().toISOString()
    await sb(env, 'card_batches', {
      method: 'POST',
      body: {
        id: batchId,
        name,
        kind,
        personal_type: personalType,
        created_by: gate.staff?.email || gate.staff?.id || '',
        created_at: createdAt
      },
      prefer: 'return=minimal'
    })
    return json({
      ok: true,
      batch: {
        id: batchId,
        name,
        kind,
        personalType,
        createdBy: gate.staff?.email || gate.staff?.id || '',
        createdAt
      }
    })
  }

  if (pathname === '/api/admin/cards/move-batch' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const slugs = Array.isArray(body?.slugs)
      ? [...new Set(body.slugs.map((s) => String(s || '').trim()).filter(Boolean))]
      : []
    if (!slugs.length) return bad('Select at least one card ID')
    if (slugs.length > 500) return bad('Too many card IDs (max 500)')
    const rawBatchId = body?.batchId === null || body?.batchId === ''
      ? ''
      : String(body?.batchId || body?.batch_id || '').trim()
    let batch = null
    if (rawBatchId) {
      const rows = await sb(
        env,
        `card_batches?id=eq.${encodeURIComponent(rawBatchId)}&select=id,name,kind,personal_type,created_by,created_at`
      )
      const row = rows?.[0]
      if (!row) return bad('Folder not found', 404)
      batch = {
        id: row.id,
        name: row.name || '',
        kind: row.kind === 'personal' ? 'personal' : 'table',
        personalType:
          row.kind === 'personal' ? normalizePersonalType(row.personal_type || '') : '',
        createdBy: row.created_by || '',
        createdAt: row.created_at || ''
      }
    }
    let moved = 0
    const failed = []
    for (const slug of slugs) {
      try {
        const updated = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}`, {
          method: 'PATCH',
          body: { batch_id: batch?.id || null },
          prefer: 'return=representation'
        })
        if (updated?.length) moved += 1
        else failed.push(slug)
      } catch {
        failed.push(slug)
      }
    }
    return json({
      ok: true,
      batch,
      moved,
      failedCount: failed.length,
      failed
    })
  }

  const precreateProfileMatch = pathname.match(/^\/api\/admin\/cards\/([^/]+)\/precreate-profile$/)
  if (precreateProfileMatch && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const slug = decodeURIComponent(precreateProfileMatch[1] || '').trim()
    if (!slug) return bad('Card ID is required')
    const cards = await sb(
      env,
      `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`
    )
    const card = cards?.[0]
    if (!card) return bad('Card not found', 404)
    const existingId = String(card.profile_id || '').trim()
    if (existingId) {
      return json({ ok: true, profileId: existingId, slug: card.slug, created: false })
    }
    const profileId = uid('prof')
    const cardType = card.kind === 'personal' ? 'personal' : 'table'
    await sb(env, 'profiles', {
      method: 'POST',
      body: {
        id: profileId,
        card_type: cardType,
        name: String(card.contact_name || '').trim(),
        title: String(card.contact_title || '').trim(),
        company: String(card.contact_company || '').trim(),
        email: String(card.contact_email || '').trim(),
        phone: String(card.contact_phone || '').trim(),
        is_claimed: false,
        signup_source: 'web',
        checkin_form: { _tap_is_claimed: false }
      },
      prefer: 'return=minimal'
    })
    await sb(env, `cards?slug=eq.${encodeURIComponent(card.slug)}`, {
      method: 'PATCH',
      body: { profile_id: profileId },
      prefer: 'return=minimal'
    })
    return json({ ok: true, profileId, slug: card.slug, created: true })
  }

  const batchRenameMatch = pathname.match(/^\/api\/admin\/card-batches\/([^/]+)$/)
  if (batchRenameMatch && method === 'PATCH') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error
    const batchId = decodeURIComponent(batchRenameMatch[1])
    const body = await readJson(request)
    const name = String(body?.name || '').trim().slice(0, 80)
    if (!name) return bad('Batch name is required')
    const rows = await sb(env, `card_batches?id=eq.${encodeURIComponent(batchId)}&select=id`)
    if (!rows?.length) return bad('Batch not found', 404)
    const updated = await sb(env, `card_batches?id=eq.${encodeURIComponent(batchId)}`, {
      method: 'PATCH',
      body: { name },
      prefer: 'return=representation'
    })
    const row = updated?.[0] || { id: batchId, name }
    return json({
      ok: true,
      batch: {
        id: row.id,
        name: row.name || name,
        kind: row.kind === 'personal' ? 'personal' : 'table',
        personalType:
          row.kind === 'personal' ? normalizePersonalType(row.personal_type || '') : '',
        createdBy: row.created_by || '',
        createdAt: row.created_at || ''
      }
    })
  }

  if (pathname === '/api/admin/deleted/purge' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    // Before hard-deleting agents, soft-delete any live sales still linked to them so
    // ON DELETE SET NULL cannot leave paid orphan sales inflating Overview revenue.
    await softDeleteFinanceForDoomedAgents(env)
    const counts = {}
    let total = 0
    for (const [table, key] of DELETED_SALES_TABLES) {
      const n = await purgeDeletedSalesRows(env, table)
      counts[key] = n
      total += n
    }
    await writeSalesChangeLog(env, {
      staff: gate.staff,
      action: 'delete',
      entityType: 'deleted_records',
      entityId: 'purge',
      entityLabel: 'Deleted records',
      summary: `Permanently cleared ${total} deleted sales record(s)`,
      before: counts,
      after: { purged: total }
    })
    return json({ ok: true, purged: total, counts })
  }

  if (pathname === '/api/admin/overview' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const source = parseAdminSource(request)
    const [profiles, cards, batches, appIndex] = await Promise.all([
      sb(env, 'profiles?deleted=eq.false&select=id,card_type,name,title,company,email,phone,address,avatar,logo,disabled,created_at,updated_at,app_share_slug,signup_source&order=created_at.desc&limit=500'),
      sb(env, 'cards?select=slug,kind,industry,personal_type,product_id,status,profile_id,linked_at,created_at,deleted,deleted_at,deleted_by,batch_id,contact_name,contact_company,contact_phone,contact_work_cell,contact_email,contact_title&order=created_at.desc&limit=2000'),
      sb(env, 'card_batches?select=id,name,kind,personal_type,created_by,created_at&order=created_at.desc&limit=500'),
      loadAppAdminIndex(env)
    ])
    const cardsByProfile = {}
    const slugToProfile = {}
    for (const c of cards || []) {
      if (!c.profile_id || c.deleted === true) continue
      if (!cardsByProfile[c.profile_id]) cardsByProfile[c.profile_id] = []
      cardsByProfile[c.profile_id].push(c)
      if (c.slug) slugToProfile[c.slug] = c.profile_id
    }
    const nameByProfile = {}
    const statsByProfile = {}
    for (const p of profiles || []) {
      nameByProfile[p.id] = p.name || p.company || ''
      statsByProfile[p.id] = { logins: 0, visits: 0, saveContacts: 0, lastActivityAt: null }
    }
    if (source !== 'app') {
      try {
        const opens = await sbPaged(env, 'card_opens?select=slug,action,opened_at')
        for (const o of opens || []) {
          const pid = slugToProfile[o.slug]
          if (!pid || !statsByProfile[pid]) continue
          const action = String(o.action || 'open')
          if (action === 'open') statsByProfile[pid].visits += 1
          else if (action === 'click:save_contact') statsByProfile[pid].saveContacts += 1
          const at = o.opened_at || ''
          if (at && (!statsByProfile[pid].lastActivityAt || at > statsByProfile[pid].lastActivityAt)) {
            statsByProfile[pid].lastActivityAt = at
          }
        }
      } catch {
        /* activity stats optional */
      }
      try {
        const sessions = await sbPaged(env, 'sessions?select=profile_id')
        for (const s of sessions || []) {
          const pid = s.profile_id
          if (pid && statsByProfile[pid]) statsByProfile[pid].logins += 1
        }
      } catch {
        /* login stats optional */
      }
    }
    if (source !== 'web') {
      for (const row of appIndex.activity || []) {
        const pid = row.profile_id
        if (!pid || !statsByProfile[pid]) continue
        const action = String(row.action || '')
        if (source === 'app') {
          if (action === 'login') statsByProfile[pid].logins += 1
          if (action === 'open') statsByProfile[pid].visits += 1
          if (action === 'exchange') statsByProfile[pid].saveContacts += 1
        }
        statsByProfile[pid].lastActivityAt = laterIso(statsByProfile[pid].lastActivityAt, row.created_at)
      }
    }
    const mappedBatches = (batches || []).map((b) => ({
      id: b.id,
      name: b.name || '',
      kind: b.kind === 'personal' ? 'personal' : 'table',
      personalType:
        b.kind === 'personal' ? normalizePersonalType(b.personal_type || '') : '',
      createdBy: b.created_by || '',
      createdAt: b.created_at || ''
    }))
    const batchNameById = Object.fromEntries(mappedBatches.map((b) => [b.id, b.name]))
    const mappedProfiles = (profiles || []).map((p) => {
      const st = statsByProfile[p.id] || {
        logins: 0,
        visits: 0,
        saveContacts: 0,
        lastActivityAt: null
      }
      const appSlug = String(p.app_share_slug || '').trim()
      const appContacts = appIndex.contactCounts[p.id] || 0
      const appNotes = appIndex.noteCounts[p.id] || 0
      const appActions = appIndex.activityCounts[p.id] || 0
      const sources = sourcesForProfile(p, cardsByProfile, appIndex)
      return {
        id: p.id,
        cardType: p.card_type === 'table' ? 'table' : 'personal',
        name: p.name || '',
        title: p.title || '',
        company: p.company || '',
        email: p.email || '',
        phone: p.phone || '',
        address: p.address || '',
        avatar: p.avatar || '',
        logo: p.logo || '',
        disabled: !!p.disabled,
        createdAt: p.created_at,
        updatedAt: p.updated_at,
        logins: st.logins,
        visits: st.visits,
        saveContacts: st.saveContacts,
        lastActivityAt: st.lastActivityAt,
        appSlug,
        signupSource: sources.signupSource,
        hasCard: sources.hasCard,
        usesApp: sources.usesApp,
        sources,
        appContacts,
        appNotes,
        appActions,
        slugs: (cardsByProfile[p.id] || []).map((c) => ({
          slug: c.slug,
          kind: c.kind === 'personal' ? 'personal' : 'table',
          industry: normalizeIndustry(c.industry),
          personalType:
            c.kind === 'personal'
              ? normalizePersonalType(c.personal_type || 'business')
              : '',
          productId: c.product_id || '',
          status: c.status
        }))
      }
    })
    const visibleProfiles = mappedProfiles.filter((p) => matchesAdminSource(p.sources, source))
    const appAccounts = mappedProfiles.filter((p) => p.sources.app).length
    return json({
      ok: true,
      source,
      batches: mappedBatches,
      appTotals: {
        accounts: appAccounts,
        contacts: (appIndex.contacts || []).length,
        notes: (appIndex.notes || []).length,
        actions: (appIndex.activity || []).length
      },
      profiles: visibleProfiles,
      cards: (cards || []).map((c) => ({
        slug: c.slug,
        kind: c.kind === 'personal' ? 'personal' : 'table',
        industry: normalizeIndustry(c.industry),
        personalType:
          c.kind === 'personal'
            ? normalizePersonalType(c.personal_type || 'business')
            : '',
        productId: c.product_id || '',
        status: c.status,
        profileId: c.profile_id || '',
        profileName: c.profile_id ? nameByProfile[c.profile_id] || '' : '',
        linkedAt: c.linked_at,
        createdAt: c.created_at,
        deleted: c.deleted === true,
        deletedAt: c.deleted_at || '',
        deletedBy: c.deleted_by || '',
        batchId: c.batch_id || '',
        batchName: c.batch_id ? batchNameById[c.batch_id] || '' : '',
        contactName: c.contact_name || '',
        contactCompany: c.contact_company || '',
        contactPhone: c.contact_phone || '',
        contactWorkCell: c.contact_work_cell || '',
        contactEmail: c.contact_email || '',
        contactTitle: c.contact_title || ''
      }))
    })
  }


  if (pathname === '/api/admin/analytics' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const range = parseAnalyticsRange(request, 30)
    const { since, until, days, mode, granularity } = range
    const source = parseAdminSource(request)
    const openFilter = timeRangeQuery('opened_at', since, until)
    const sessionFilter = timeRangeQuery('created_at', since, until)
    const connFilter = timeRangeQuery('created_at', since, until)

    let opens = []
    try {
      const openPath = openFilter
        ? `card_opens?${openFilter}&select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,opened_at&order=opened_at.desc`
        : `card_opens?select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,opened_at&order=opened_at.desc`
      opens = await sbPaged(env, openPath)
    } catch {
      opens = []
    }
    const exclusion = await loadAnalyticsExclusion(env)
    const [sourceProfiles, sourceCards, appIndex] = await Promise.all([
      sbPaged(env, 'profiles?deleted=eq.false&select=id,app_share_slug,signup_source'),
      sbPaged(env, 'cards?deleted=eq.false&select=slug,profile_id'),
      loadAppAdminIndex(env)
    ])
    const cardsByProfile = {}
    const profileIdBySlug = {}
    const appSlugByProfile = {}
    for (const p of sourceProfiles || []) {
      appSlugByProfile[p.id] = String(p.app_share_slug || '').trim()
    }
    for (const c of sourceCards || []) {
      if (!c.profile_id || !c.slug) continue
      if (!cardsByProfile[c.profile_id]) cardsByProfile[c.profile_id] = []
      cardsByProfile[c.profile_id].push(c)
      profileIdBySlug[c.slug] = c.profile_id
    }
    const sourcesByProfile = {}
    for (const p of sourceProfiles || []) {
      sourcesByProfile[p.id] = sourcesForProfile(p, cardsByProfile, appIndex)
    }
    const allowedProfile = (pid) =>
      pid && !exclusion.ids.has(pid) && matchesAdminSource(sourcesByProfile[pid] || {}, source)

    const webActivities =
      source === 'app'
        ? []
        : mapOpenRows(opens)
            .filter((row) => !exclusion.slugs.has(row.slug))
            .filter((row) => {
              const pid = profileIdBySlug[row.slug]
              if (!pid) return source !== 'web'
              return allowedProfile(pid)
            })
            .map((row) => ({ ...row, source: 'web' }))
    const appRows = (appIndex.activity || []).filter((row) => {
      if (source === 'web') return false
      if (!allowedProfile(row.profile_id)) return false
      const at = String(row.created_at || '')
      if (since && at < since) return false
      if (until && at > until) return false
      return true
    })
    const activities = [...webActivities, ...mapAppActivityRows(appRows, appSlugByProfile)].sort((a, b) =>
      String(b.at || '').localeCompare(String(a.at || ''))
    )
    const analytics = buildActivityAnalytics(activities)

    const ownerIds = new Set()
    const memberIds = new Set()
    try {
      const [teamsRows, memberRows] = await Promise.all([
        sbPaged(env, 'teams?deleted=eq.false&select=id,owner_profile_id'),
        sbPaged(env, 'team_members?deleted=eq.false&select=team_id,profile_id,status')
      ])
      for (const t of teamsRows || []) {
        if (t.owner_profile_id) ownerIds.add(t.owner_profile_id)
      }
      for (const m of memberRows || []) {
        if (!m.profile_id) continue
        if (m.status && m.status !== 'active' && m.status !== 'invited' && m.status !== 'pending_claim') {
          continue
        }
        memberIds.add(m.profile_id)
      }
    } catch {
      /* team role optional */
    }

    let logins = 0
    let loginsOwners = 0
    let loginsStaff = 0
    let loginsByDay = []
    let loginsByBucket = []
    try {
      const sessionPath = sessionFilter
        ? `sessions?${sessionFilter}&select=id,profile_id,created_at&order=created_at.desc`
        : `sessions?select=id,profile_id,created_at&order=created_at.desc`
      const sessions =
        source === 'app'
          ? (appIndex.activity || [])
              .filter((row) => String(row.action || '') === 'login')
              .filter((row) => allowedProfile(row.profile_id))
              .filter((row) => {
                const at = String(row.created_at || '')
                if (since && at < since) return false
                if (until && at > until) return false
                return true
              })
              .map((row) => ({ id: row.id, profile_id: row.profile_id, created_at: row.created_at }))
          : ((await sbPaged(env, sessionPath)) || []).filter(
              (s) => !exclusion.ids.has(s.profile_id) && (source === 'all' || allowedProfile(s.profile_id))
            )
      logins = sessions.length
      const map = {}
      const splitMap = {}
      for (const s of sessions || []) {
        const dk = dayKeyUtc(s.created_at)
        if (!dk) continue
        map[dk] = (map[dk] || 0) + 1
        if (!splitMap[dk]) splitMap[dk] = { date: dk, owners: 0, staff: 0, count: 0 }
        const pid = s.profile_id || ''
        const isStaff = pid && memberIds.has(pid) && !ownerIds.has(pid)
        if (isStaff) {
          splitMap[dk].staff += 1
          loginsStaff += 1
        } else {
          splitMap[dk].owners += 1
          loginsOwners += 1
        }
        splitMap[dk].count += 1
      }
      loginsByDay = Object.entries(map)
        .map(([date, count]) => ({ date, count }))
        .sort((a, b) => a.date.localeCompare(b.date))
      loginsByBucket = Object.values(splitMap).sort((a, b) => a.date.localeCompare(b.date))
    } catch {
      /* sessions optional */
    }

    let connections = 0
    try {
      const connPath = connFilter
        ? `profile_connections?deleted=eq.false&${connFilter}&select=id,profile_id`
        : `profile_connections?deleted=eq.false&select=id,profile_id`
      const rows =
        source === 'app'
          ? []
          : ((await sbPaged(env, connPath)) || []).filter(
              (row) => !exclusion.ids.has(row.profile_id) && (source === 'all' || allowedProfile(row.profile_id))
            )
      connections = rows.length
    } catch {
      connections = 0
    }

    const topProfiles = []
    try {
      const profiles = await sbPaged(
        env,
        'profiles?deleted=eq.false&select=id,name,company,card_type'
      )
      const nameById = {}
      for (const p of profiles || []) {
        nameById[p.id] =
          p.card_type === 'table'
            ? p.company || p.name || p.id
            : p.name || p.company || p.id
      }
      const byProfile = {}
      for (const row of activities) {
        const pid = row.profileId || profileIdBySlug[row.slug]
        if (!pid || !allowedProfile(pid)) continue
        byProfile[pid] = (byProfile[pid] || 0) + 1
      }
      topProfiles.push(
        ...Object.entries(byProfile)
          .map(([id, count]) => ({
            id,
            name: nameById[id] || id,
            count
          }))
          .sort((a, b) => b.count - a.count)
      )
    } catch {
      /* ignore */
    }

    return json({
      ok: true,
      days,
      mode,
      since,
      until,
      granularity,
      source,
      sampleSize: activities.length,
      analytics,
      logins,
      loginsOwners,
      loginsStaff,
      loginsByDay,
      loginsByBucket,
      connections,
      topProfiles
    })
  }

  if (pathname === '/api/admin/events' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const range = parseAnalyticsRange(request, 30)
    const { since, until, days, mode } = range
    const openFilter = timeRangeQuery('opened_at', since, until)
    const sessionFilter = timeRangeQuery('created_at', since, until)
    const errorFilter = timeRangeQuery('created_at', since, until)
    const urlObj = new URL(request.url)
    const feedLimit = Math.min(200, Math.max(20, Number(urlObj.searchParams.get('limit') || 80) || 80))

    let opens = []
    try {
      const openPath = openFilter
        ? `card_opens?${openFilter}&select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,dwell_ms,session_key,opened_at&order=opened_at.desc`
        : `card_opens?select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,dwell_ms,session_key,opened_at&order=opened_at.desc`
      opens = await sbPaged(env, openPath)
    } catch {
      // Older DBs without dwell columns — fall back
      try {
        const openPath = openFilter
          ? `card_opens?${openFilter}&select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,opened_at&order=opened_at.desc`
          : `card_opens?select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,opened_at&order=opened_at.desc`
        opens = await sbPaged(env, openPath)
      } catch {
        opens = []
      }
    }
    const activities = mapOpenRows(opens)
    const analytics = buildActivityAnalytics(activities)

    let logins = 0
    let recentLogins = []
    try {
      const sessionPath = sessionFilter
        ? `sessions?${sessionFilter}&select=id,profile_id,created_at&order=created_at.desc`
        : `sessions?select=id,profile_id,created_at&order=created_at.desc`
      const sessions = await sbPaged(env, sessionPath)
      logins = (sessions || []).length
      recentLogins = (sessions || []).slice(0, 30).map((s) => ({
        id: s.id,
        type: 'login',
        profileId: s.profile_id || '',
        at: s.created_at,
        label: 'Owner login'
      }))
    } catch {
      logins = 0
    }

    let errors = []
    try {
      const errPath = errorFilter
        ? `app_error_log?${errorFilter}&select=id,source,message,path,created_at&order=created_at.desc&limit=80`
        : `app_error_log?select=id,source,message,path,created_at&order=created_at.desc&limit=80`
      errors = (await sb(env, errPath)) || []
    } catch {
      errors = []
    }

    const uniqueSlugs = new Set(activities.map((a) => a.slug).filter(Boolean)).size
    const saveContacts = activities.filter((a) => a.action === 'click:save_contact').length
    const shares = analytics.totals?.shares || 0
    const journeys = buildJourneyAnalytics(activities, {
      logins,
      errors: (errors || []).length
    })

    const feed = [
      ...activities.slice(0, feedLimit).map((a) => ({
        id: a.id,
        type: a.action === 'open' ? 'open' : a.action.startsWith('share') ? 'share' : a.action.startsWith('friction') ? 'friction' : 'event',
        action: a.action,
        channel: a.channel,
        slug: a.slug,
        device: a.device,
        country: a.country,
        city: a.city,
        dwellMs: a.dwellMs,
        at: a.at,
        source: a.source === 'app' ? 'app' : 'web',
        label: a.action
      })),
      ...recentLogins,
      ...(errors || []).slice(0, 40).map((e) => ({
        id: e.id,
        type: 'error',
        action: 'error',
        source: e.source || '',
        path: e.path || '',
        message: e.message || '',
        at: e.created_at,
        label: e.message || 'Error'
      }))
    ]
      .sort((a, b) => String(b.at || '').localeCompare(String(a.at || '')))
      .slice(0, feedLimit)

    return json({
      ok: true,
      days,
      mode,
      since,
      until,
      kpis: {
        opens: analytics.totals?.opens || 0,
        uniqueCards: uniqueSlugs,
        logins,
        saveContacts,
        shares,
        errors: (errors || []).length,
        events: activities.length
      },
      dwell: journeys.dwell,
      journeys: journeys.journeys,
      analytics,
      feed,
      hangups: (errors || []).slice(0, 40).map((e) => ({
        id: e.id,
        source: e.source || '',
        message: e.message || '',
        path: e.path || '',
        at: e.created_at
      }))
    })
  }

  if (pathname === '/api/admin/usage' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const range = parseAnalyticsRange(request, 30)
    const { since, until, days, mode } = range
    const source = parseAdminSource(request)
    const openFilter = timeRangeQuery('opened_at', since, until)
    const meetingFilter = timeRangeQuery('created_at', since, until)
    const cartFilter = timeRangeQuery('created_at', since, until)

    const exclusion = await loadAnalyticsExclusion(env)
    const appIndex = await loadAppAdminIndex(env)
    const allProfiles = (
      await sb(
        env,
        'profiles?deleted=eq.false&select=id,card_type,name,company,phone,work_cell,email,whatsapp,linkedin,youtube,x,facebook,instagram,tiktok,website,video,show_booking,show_checkin,show_feedback,menu_url,menu_pdf,menu_images,google_review,catalog_items,vehicle_finance,disabled,app_share_slug,signup_source&order=created_at.desc&limit=500'
      )
    )?.filter((row) => !exclusion.ids.has(row.id))
    const cards = await sb(
      env,
      'cards?select=slug,profile_id,deleted&order=created_at.desc&limit=2000'
    )
    const cardsByProfile = {}
    for (const c of cards || []) {
      if (!c.profile_id || c.deleted === true) continue
      if (!cardsByProfile[c.profile_id]) cardsByProfile[c.profile_id] = []
      cardsByProfile[c.profile_id].push(c)
    }
    const profiles = (allProfiles || []).filter((p) => {
      return matchesAdminSource(sourcesForProfile(p, cardsByProfile, appIndex), source)
    })
    const allowedIds = new Set(profiles.map((p) => p.id))

    let opens = []
    try {
      const openPath = openFilter
        ? `card_opens?${openFilter}&select=id,slug,channel,action,opened_at&order=opened_at.desc`
        : `card_opens?select=id,slug,channel,action,opened_at&order=opened_at.desc`
      opens = await sbPaged(env, openPath)
    } catch {
      opens = []
    }
    const slugToProfile = {}
    for (const c of cards || []) {
      if (c?.slug && c.profile_id) slugToProfile[c.slug] = c.profile_id
    }
    const activities =
      source === 'app'
        ? []
        : mapOpenRows(opens).filter((row) => {
            if (exclusion.slugs.has(row.slug)) return false
            const pid = slugToProfile[row.slug]
            return !pid || allowedIds.has(pid)
          })
    let meetings = []
    try {
      const meetingPath = meetingFilter
        ? `meetings?${meetingFilter}&select=id,profile_id,created_at,status`
        : `meetings?select=id,profile_id,created_at,status`
      meetings = (await sbPaged(env, meetingPath)) || []
      meetings = meetings.filter(
        (m) =>
          String(m.status || '') !== 'cancelled' &&
          !exclusion.ids.has(m.profile_id) &&
          allowedIds.has(m.profile_id)
      )
    } catch {
      meetings = []
    }

    let carts = []
    try {
      const cartPath = cartFilter
        ? `profile_catalog_carts?${cartFilter}&select=id,profile_id,created_at,deleted`
        : `profile_catalog_carts?select=id,profile_id,created_at,deleted`
      carts = (await sbPaged(env, cartPath)) || []
      carts = carts.filter((c) => !exclusion.ids.has(c.profile_id) && allowedIds.has(c.profile_id))
    } catch {
      carts = []
    }
    if (source === 'app') {
      meetings = []
      carts = []
    }

    const usage = buildAdminUsagePayload({
      profiles: profiles || [],
      cards: (cards || []).filter((c) => !exclusion.ids.has(c.profile_id) && allowedIds.has(c.profile_id)),
      activities,
      meetings,
      carts
    })
    const appProfiles = (profiles || []).map((p) => ({
      id: p.id,
      appContacts: appIndex.contactCounts[p.id] || 0,
      appNotes: appIndex.noteCounts[p.id] || 0,
      appActions: appIndex.activityCounts[p.id] || 0
    }))
    const appTotals = {
      accounts: (profiles || []).filter((p) =>
        sourcesForProfile(p, cardsByProfile, appIndex).app
      ).length,
      contacts: appProfiles.reduce((n, p) => n + p.appContacts, 0),
      notes: appProfiles.reduce((n, p) => n + p.appNotes, 0),
      actions: appProfiles.reduce((n, p) => n + p.appActions, 0)
    }
    usage.profiles = (usage.profiles || []).map((row) => {
      const extra = appProfiles.find((p) => p.id === row.id) || {}
      return {
        ...row,
        appContacts: extra.appContacts || 0,
        appNotes: extra.appNotes || 0,
        appActions: extra.appActions || 0
      }
    })

    return json({
      ok: true,
      days,
      mode,
      since,
      until,
      source,
      appTotals,
      ...usage
    })
  }

  const adminActivitiesMatch = pathname.match(/^\/api\/admin\/profiles\/([^/]+)\/activities$/)
  if (adminActivitiesMatch && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const profileId = decodeURIComponent(adminActivitiesMatch[1])
    const days = parseAnalyticsDays(request, 30)
    const since = analyticsSinceIso(days)
    const source = parseAdminSource(request)
    const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
    const profile = profiles?.[0]
    if (!profile) return bad('Profile not found', 404)
    const cards = await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(profileId)}&select=id,slug,kind,personal_type,product_id,status`
    )
    const slugs = (cards || []).map((c) => c.slug).filter(Boolean)
    let opens = []
    if (source !== 'app' && slugs.length) {
      const orFilter = slugs.map((s) => `slug.eq.${encodeURIComponent(s)}`).join(',')
      opens = await sbPaged(
        env,
        `card_opens?or=(${orFilter})&opened_at=gte.${encodeURIComponent(since)}&select=id,slug,channel,action,user_agent,device_type,browser,ip_country,ip_city,ip_region,opened_at&order=opened_at.desc`
      )
    }
    const appSlug = String(profile.app_share_slug || '').trim()
    let appContacts = []
    let appNotes = []
    let appRows = []
    try {
      appContacts = (await sb(
        env,
        `app_contacts?profile_id=eq.${encodeURIComponent(profileId)}&select=id,name,title,status,lead_source,created_at,updated_at&order=updated_at.desc&limit=50`
      )) || []
    } catch {
      appContacts = []
    }
    try {
      appNotes = (await sb(
        env,
        `app_voice_notes?profile_id=eq.${encodeURIComponent(profileId)}&select=id,title,status,created_at,updated_at&order=created_at.desc&limit=50`
      )) || []
    } catch {
      appNotes = []
    }
    try {
      appRows = (await sbPaged(
        env,
        `app_activity?profile_id=eq.${encodeURIComponent(profileId)}&created_at=gte.${encodeURIComponent(since)}&select=id,profile_id,action,detail,channel,slug,created_at&order=created_at.desc`
      )) || []
    } catch {
      appRows = []
    }
    const visibleAppRows = source === 'web' ? [] : appRows
    const visibleContacts = source === 'web' ? [] : appContacts
    const visibleNotes = source === 'web' ? [] : appNotes
    const activities = [
      ...(source === 'app' ? [] : mapOpenRows(opens).map((row) => ({ ...row, source: 'web' }))),
      ...mapAppActivityRows(visibleAppRows, { [profileId]: appSlug })
    ].sort((a, b) => String(b.at || '').localeCompare(String(a.at || '')))
    const analytics = buildActivityAnalytics(activities)
    const createdContacts = appContacts.filter(
      (row) => String(row.lead_source || 'manual') !== 'inbound_exchange'
    )
    let attendeeCount = 0
    try {
      const attendees = await sb(
        env,
        `event_attendees?profile_id=eq.${encodeURIComponent(profileId)}&select=id&limit=20`
      )
      attendeeCount = (attendees || []).length
    } catch {
      attendeeCount = 0
    }
    const sources = classifyProfileSources({
      hasCard: slugs.length > 0,
      signupSource: profile.signup_source,
      profileId,
      contactCount: createdContacts.length,
      noteCount: appNotes.length,
      activityCount: appRows.filter((row) => {
        const action = String(row.action || '')
        return action !== 'open' && action !== 'exchange_in'
      }).length,
      attendeeCount
    })

    let connections = 0
    try {
      const rows = await sbPaged(
        env,
        `profile_connections?profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&created_at=gte.${encodeURIComponent(since)}&select=id`
      )
      connections = (rows || []).length
    } catch {
      connections = 0
    }

    return json({
      ok: true,
      days,
      since,
      sampleSize: activities.length,
      profile: {
        id: profile.id,
        cardType: profile.card_type === 'table' ? 'table' : 'personal',
        name: profile.name || '',
        company: profile.company || '',
        email: profile.email || '',
        avatar: profile.avatar || '',
        logo: profile.logo || '',
        appSlug,
        signupSource: sources.signupSource,
        hasCard: sources.hasCard,
        usesApp: sources.usesApp,
        sources,
        appContacts: visibleContacts.length,
        appNotes: visibleNotes.length,
        appActions: visibleAppRows.length,
        slugs: (cards || []).map((c) => ({
          slug: c.slug,
          kind: c.kind === 'personal' ? 'personal' : 'table',
          industry: normalizeIndustry(c.industry),
          personalType:
            c.kind === 'personal'
              ? normalizePersonalType(c.personal_type || 'business')
              : '',
          productId: c.product_id || '',
          status: c.status
        }))
      },
      contacts: visibleContacts.map((c) => ({
        id: c.id,
        name: c.name || '',
        title: c.title || '',
        status: c.status || '',
        updatedAt: c.updated_at || c.created_at || ''
      })),
      notes: visibleNotes.map((n) => ({
        id: n.id,
        title: n.title || '',
        status: n.status || '',
        createdAt: n.created_at || ''
      })),
      stats: {
        total: analytics.totals.total,
        opens: analytics.totals.opens,
        shares: analytics.totals.shares,
        clicks: analytics.totals.clicks,
        byChannel: analytics.byChannel,
        byDevice: analytics.byDevice,
        byBrowser: analytics.byBrowser,
        byCountry: analytics.byCountry,
        byAction: analytics.byAction,
        byCity: analytics.byCity,
        bySlug: analytics.bySlug,
        byKind: analytics.byKind,
        funnel: analytics.funnel,
        series: analytics.series,
        byChannelOpens: analytics.byChannelOpens
      },
      analytics,
      connections,
      activities
    })
  }

  const adminProfileMatch = pathname.match(/^\/api\/admin\/profiles\/([^/]+)$/)
  if (adminProfileMatch && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const profileId = decodeURIComponent(adminProfileMatch[1])
    const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
    const profile = profiles?.[0]
    if (!profile) return bad('Profile not found', 404)
    const cards = await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(profileId)}&select=slug,kind,industry,personal_type,product_id,status,linked_at&order=slug.asc`
    )
    const pub = await publicProfile(env, profile)
    let appContacts = []
    let appNotes = []
    let appActions = 0
    try {
      appContacts = (await sb(
        env,
        `app_contacts?profile_id=eq.${encodeURIComponent(profileId)}&select=id,name,title,status,lead_source,created_at,updated_at&order=updated_at.desc&limit=50`
      )) || []
    } catch {
      appContacts = []
    }
    try {
      appNotes = (await sb(
        env,
        `app_voice_notes?profile_id=eq.${encodeURIComponent(profileId)}&select=id,title,status,created_at,updated_at&order=created_at.desc&limit=50`
      )) || []
    } catch {
      appNotes = []
    }
    try {
      const rows = await sb(
        env,
        `app_activity?profile_id=eq.${encodeURIComponent(profileId)}&select=id,action&limit=1000`
      )
      appActions = (rows || []).filter((row) => {
        const action = String(row.action || '')
        return action !== 'open' && action !== 'exchange_in'
      }).length
    } catch {
      appActions = 0
    }
    const appSlug = String(profile.app_share_slug || pub.appShareSlug || '').trim()
    const createdContacts = appContacts.filter(
      (row) => String(row.lead_source || 'manual') !== 'inbound_exchange'
    )
    let attendeeCount = 0
    try {
      const attendees = await sb(
        env,
        `event_attendees?profile_id=eq.${encodeURIComponent(profileId)}&select=id&limit=20`
      )
      attendeeCount = (attendees || []).length
    } catch {
      attendeeCount = 0
    }
    const sources = classifyProfileSources({
      hasCard: (cards || []).some((c) => c.slug),
      signupSource: profile.signup_source,
      profileId,
      contactCount: createdContacts.length,
      noteCount: appNotes.length,
      activityCount: appActions,
      attendeeCount
    })
    return json({
      ok: true,
      profile: {
        ...pub,
        createdAt: profile.created_at,
        updatedAt: profile.updated_at,
        loginEmail: profile.login_email || '',
        loginPhone: profile.login_phone || '',
        appSlug,
        signupSource: sources.signupSource,
        hasCard: sources.hasCard,
        usesApp: sources.usesApp,
        sources,
        appContacts: appContacts.length,
        appNotes: appNotes.length,
        appActions,
        slugs: (cards || []).map((c) => ({
          slug: c.slug,
          kind: c.kind === 'personal' ? 'personal' : 'table',
          industry: normalizeIndustry(c.industry),
          personalType:
            c.kind === 'personal'
              ? normalizePersonalType(c.personal_type || 'business')
              : '',
          productId: c.product_id || '',
          status: c.status,
          linkedAt: c.linked_at || null
        }))
      },
      contacts: appContacts.map((c) => ({
        id: c.id,
        name: c.name || '',
        title: c.title || '',
        status: c.status || '',
        updatedAt: c.updated_at || c.created_at || ''
      })),
      notes: appNotes.map((n) => ({
        id: n.id,
        title: n.title || '',
        status: n.status || '',
        createdAt: n.created_at || ''
      }))
    })
  }

  if (adminProfileMatch && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const profileId = decodeURIComponent(adminProfileMatch[1])
    const profiles = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
    const profile = profiles?.[0]
    if (!profile) return bad('Profile not found', 404)
    const body = await readJson(request)

    // Card type is fixed at claim/generation — never change via admin edit
    const patch = {
      name: body.name !== undefined ? String(body.name || '').trim() : profile.name,
      title: body.title !== undefined ? String(body.title || '').trim() : profile.title,
      company: body.company !== undefined ? String(body.company || '').trim() : profile.company,
      phone: body.phone !== undefined ? String(body.phone || '').trim() : profile.phone,
      work_cell:
        body.workCell !== undefined
          ? String(body.workCell || '').trim().slice(0, 80)
          : profile.work_cell || '',
      email: body.email !== undefined ? String(body.email || '').trim().toLowerCase() : profile.email,
      whatsapp: body.whatsapp !== undefined ? String(body.whatsapp || '').trim() : profile.whatsapp,
      linkedin: body.linkedin !== undefined ? String(body.linkedin || '').trim() : profile.linkedin,
      youtube: body.youtube !== undefined ? String(body.youtube || '').trim() : profile.youtube,
      x: body.x !== undefined ? String(body.x || '').trim() : profile.x,
      facebook: body.facebook !== undefined ? String(body.facebook || '').trim() : (profile.facebook || ''),
      instagram: body.instagram !== undefined ? String(body.instagram || '').trim() : profile.instagram,
      tiktok: body.tiktok !== undefined ? String(body.tiktok || '').trim() : profile.tiktok,
      website: body.website !== undefined ? String(body.website || '').trim() : profile.website,
      address:
        body.address !== undefined
          ? String(body.address || '').trim().slice(0, 300)
          : profile.address || '',
      menu_url: body.menuUrl !== undefined ? String(body.menuUrl || '').trim() : profile.menu_url,
      google_review:
        body.googleReview !== undefined ? String(body.googleReview || '').trim() : profile.google_review,
      check_in_url:
        body.checkInUrl !== undefined ? String(body.checkInUrl || '').trim() : profile.check_in_url,
      feedback_url:
        body.feedbackUrl !== undefined ? String(body.feedbackUrl || '').trim() : profile.feedback_url,
      avatar: body.avatar !== undefined ? String(body.avatar || '').trim() : profile.avatar,
      logo: body.logo !== undefined ? String(body.logo || '').trim() : profile.logo,
      banner: body.banner !== undefined ? String(body.banner || '').trim() : (profile.banner || ''),
      bio: body.bio !== undefined ? String(body.bio || '').trim().slice(0, 500) : (profile.bio || ''),
      video: body.video !== undefined ? String(body.video || '').trim() : profile.video,
      disabled: body.disabled !== undefined ? !!body.disabled : !!profile.disabled,
      updated_at: new Date().toISOString()
    }
    if (Array.isArray(body.linkOrder)) {
      patch.link_order = body.linkOrder.map((k) => String(k || '').trim()).filter(Boolean).slice(0, 32)
    }
    if (body.menuPdf !== undefined) patch.menu_pdf = String(body.menuPdf || '').trim()
    if (Array.isArray(body.menuImages)) {
      patch.menu_images = body.menuImages.map((u) => String(u || '').trim()).filter(Boolean).slice(0, 20)
    }
    if (body.showPhone !== undefined) patch.show_phone = !!body.showPhone
    if (body.showEmail !== undefined) patch.show_email = !!body.showEmail
    if (body.showCheckin !== undefined) patch.show_checkin = !!body.showCheckin
    if (body.showFeedback !== undefined) patch.show_feedback = !!body.showFeedback
    if (body.showBooking !== undefined) patch.show_booking = !!body.showBooking
    if (body.checkinForm !== undefined && body.checkinForm && typeof body.checkinForm === 'object') {
      patch.checkin_form = body.checkinForm
    }
    if (body.feedbackForm !== undefined && body.feedbackForm && typeof body.feedbackForm === 'object') {
      patch.feedback_form = body.feedbackForm
    }
    if (Array.isArray(body.catalogItems)) {
      patch.catalog_items = normalizeCatalogItems(body.catalogItems)
    }

    await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    const nextRows = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=*`)
    const next = nextRows?.[0]
    const cards = await sb(
      env,
      `cards?profile_id=eq.${encodeURIComponent(profileId)}&select=slug,kind,industry,personal_type,product_id,status,linked_at&order=slug.asc`
    )
    const pub = await publicProfile(env, next)
    return json({
      ok: true,
      profile: {
        ...pub,
        createdAt: next.created_at,
        updatedAt: next.updated_at,
        loginEmail: next.login_email || '',
        loginPhone: next.login_phone || '',
        slugs: (cards || []).map((c) => ({
          slug: c.slug,
          kind: c.kind === 'personal' ? 'personal' : 'table',
          industry: normalizeIndustry(c.industry),
          personalType:
            c.kind === 'personal'
              ? normalizePersonalType(c.personal_type || 'business')
              : '',
          productId: c.product_id || '',
          status: c.status,
          linkedAt: c.linked_at || null
        }))
      }
    })
  }

  if (adminProfileMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const profileId = decodeURIComponent(adminProfileMatch[1])
    try {
      const result = await hardDeleteProfile(env, profileId, gate.staff)
      if (!result) return bad('Profile not found', 404)
      return json({ ok: true, id: result.id, unlinkedSlugs: result.unlinkedSlugs || [] })
    } catch (err) {
      await logAppError(env, {
        source: 'api',
        message: err?.message || 'profile hard-delete failed',
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { profileId }
      })
      return bad(err?.message || 'Could not delete profile', 500)
    }
  }

  // ---- Admin Teams Management ----
  if (pathname === '/api/admin/teams' && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teams = await sb(env, 'teams?deleted=eq.false&order=created_at.desc&limit=500')
    const ownerIds = [...new Set((teams || []).map((t) => t.owner_profile_id).filter(Boolean))]
    const teamIds = (teams || []).map((t) => t.id)
    const ownersById = {}
    if (ownerIds.length) {
      const ownerRows = await sb(
        env,
        `profiles?id=in.(${ownerIds.map(encodeURIComponent).join(',')})&select=id,name,company,login_email,email,card_type`
      )
      for (const o of ownerRows || []) ownersById[o.id] = o
    }
    const memberCountsByTeam = {}
    if (teamIds.length) {
      const memberRows = await sb(
        env,
        `team_members?team_id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=team_id,id`
      )
      for (const m of memberRows || []) {
        memberCountsByTeam[m.team_id] = (memberCountsByTeam[m.team_id] || 0) + 1
      }
    }
    const leadCardIds = [...new Set((teams || []).map((t) => t.owner_card_id).filter(Boolean))]
    const leadCardsById = {}
    if (leadCardIds.length) {
      const leadRows = await sb(
        env,
        `cards?id=in.(${leadCardIds.map(encodeURIComponent).join(',')})&select=id,slug,contact_name,contact_company,contact_email`
      )
      for (const c of leadRows || []) leadCardsById[c.id] = c
    }
    const list = (teams || []).map((t) => {
      const owner = t.owner_profile_id ? ownersById[t.owner_profile_id] : null
      const leadCard = !owner && t.owner_card_id ? leadCardsById[t.owner_card_id] : null
      const leadName = leadCard
        ? String(leadCard.contact_name || leadCard.contact_company || '').trim()
        : ''
      return {
        ...mapTeamRow(t),
        ownerName: owner ? String(owner.name || owner.company || '').trim() : leadName,
        ownerEmail: owner
          ? String(owner.login_email || owner.email || t.owner_email || '').trim()
          : String(leadCard?.contact_email || t.owner_email || '').trim(),
        ownerSlug: leadCard?.slug || '',
        memberCount: memberCountsByTeam[t.id] || 0
      }
    })
    return json({ ok: true, teams: list })
  }

  if (pathname === '/api/admin/teams' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const body = await readJson(request)
    const name = String(body?.name || '').trim().slice(0, 120)
    if (!name) return bad('Team name is required')
    const ownerProfileId = String(body?.ownerProfileId || body?.owner_profile_id || '').trim()
    const ownerSlug = String(body?.ownerSlug || body?.owner_slug || '').trim()
    if (!ownerProfileId && !ownerSlug) return bad('Team leader/owner profile or card is required')

    let ownerProfile = null
    let ownerCard = null
    if (ownerProfileId) {
      const ownerRows = await sb(
        env,
        `profiles?id=eq.${encodeURIComponent(ownerProfileId)}&deleted=eq.false&select=id,name,company,login_email,email,card_type`
      )
      ownerProfile = ownerRows?.[0]
      if (!ownerProfile) return bad('Selected profile not found', 404)
      if (ownerProfile.card_type === 'table') {
        return bad('Only personal card holders can be team owners', 400)
      }
    }
    if (ownerSlug) {
      const cards = await sb(
        env,
        `cards?slug=eq.${encodeURIComponent(ownerSlug)}&deleted=eq.false&select=*`
      )
      ownerCard = cards?.[0]
      if (!ownerCard) return bad('Lead card not found', 404)
      if (ownerCard.kind !== 'personal') return bad('Only personal cards can be team owners', 400)
      if (!ownerProfile && ownerCard.profile_id) {
        const linked = await sb(
          env,
          `profiles?id=eq.${encodeURIComponent(ownerCard.profile_id)}&deleted=eq.false&select=id,name,company,login_email,email,card_type`
        )
        ownerProfile = linked?.[0] || null
        if (ownerProfile?.card_type === 'table') {
          return bad('Only personal card holders can be team owners', 400)
        }
      }
    }

    const ownerEmail = String(
      ownerProfile?.login_email || ownerProfile?.email || ownerCard?.contact_email || ''
    )
      .trim()
      .toLowerCase()
    const ceiling = normalizePersonalType(body?.packageCeiling || ownerCard?.personal_type || 'business')
    const teamId = uid('team')
    const now = new Date().toISOString()
    const shareFlags = {
      share_catalog: !!body?.shareCatalog,
      share_bio: !!body?.shareBio,
      share_banner: !!body?.shareBanner,
      share_website: !!body?.shareWebsite,
      share_social_links: !!body?.shareSocialLinks,
      share_contacts: !!body?.shareContacts,
      share_calendar_crm: !!(body?.shareCalendarCrm ?? body?.share_calendar_crm)
    }
    await sb(env, 'teams', {
      method: 'POST',
      body: {
        id: teamId,
        name,
        owner_profile_id: ownerProfile?.id || null,
        owner_card_id: ownerCard?.id || null,
        owner_email: ownerEmail,
        package_ceiling: ceiling,
        ...shareFlags,
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })
    if (ownerProfile) {
      await sb(env, 'team_members', {
        method: 'POST',
        body: {
          id: uid('tmem'),
          team_id: teamId,
          profile_id: ownerProfile.id,
          card_id: ownerCard?.id || null,
          slug: ownerCard?.slug || '',
          role: ceiling,
          status: 'active',
          ...shareFlags,
          invite_email: ownerEmail,
          invited_by_profile_id: ownerProfile.id,
          invite_token: '',
          joined_at: now,
          created_at: now,
          updated_at: now
        },
        prefer: 'return=minimal'
      })
    }
    const created = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&select=*`)
    return json({ ok: true, team: mapTeamRow(created?.[0]) })
  }

  const adminTeamMatch = pathname.match(/^\/api\/admin\/teams\/([^/]+)$/)
  if (adminTeamMatch && method === 'PUT') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMatch[1])
    const body = await readJson(request)
    const existingTeams = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*`)
    const team = existingTeams?.[0]
    if (!team) return bad('Team not found', 404)

    const patch = { updated_at: new Date().toISOString() }
    if (body?.name !== undefined) {
      const name = String(body.name || '').trim().slice(0, 120)
      if (!name) return bad('Team name cannot be empty')
      patch.name = name
    }
    if (body?.packageCeiling !== undefined) {
      patch.package_ceiling = normalizePersonalType(body.packageCeiling)
    }
    if (body?.shareCatalog !== undefined) patch.share_catalog = !!body.shareCatalog
    if (body?.shareBio !== undefined) patch.share_bio = !!body.shareBio
    if (body?.shareBanner !== undefined) patch.share_banner = !!body.shareBanner
    if (body?.shareWebsite !== undefined) patch.share_website = !!body.shareWebsite
    if (body?.shareSocialLinks !== undefined) patch.share_social_links = !!body.shareSocialLinks
    if (body?.shareContacts !== undefined) patch.share_contacts = !!body.shareContacts
    if (body?.shareCalendarCrm !== undefined) patch.share_calendar_crm = !!body.shareCalendarCrm
    if (body?.meetingTool !== undefined || body?.meeting_tool !== undefined) {
      const integ = parseTeamIntegrationsFromBody({
        meetingTool: body.meetingTool ?? body.meeting_tool,
        usesCrm: body.usesCrm ?? body.uses_crm,
        crmProvider: body.crmProvider ?? body.crm_provider,
        crmOther: body.crmOther ?? body.crm_other
      })
      if (!integ.meetingOk) return bad('Choose Google Meet or Microsoft')
      patch.meeting_tool = integ.meetingTool
      if (body?.usesCrm !== undefined || body?.uses_crm !== undefined) {
        if (integ.usesCrm && !integ.crmOk) return bad('Choose the CRM you use')
        patch.uses_crm = integ.usesCrm
        patch.crm_provider = integ.crmProvider
        patch.crm_other = integ.crmOther
      }
    }

    if (body?.ownerProfileId !== undefined && body.ownerProfileId !== team.owner_profile_id) {
      const newOwnerId = String(body.ownerProfileId || '').trim()
      const ownerRows = await sb(
        env,
        `profiles?id=eq.${encodeURIComponent(newOwnerId)}&deleted=eq.false&select=id,name,company,login_email,email,card_type`
      )
      const newOwner = ownerRows?.[0]
      if (!newOwner) return bad('New owner profile not found', 404)
      if (newOwner.card_type === 'table') return bad('New owner must have a personal card', 400)
      const newOwnerEmail = String(newOwner.login_email || newOwner.email || '').trim().toLowerCase()
      patch.owner_profile_id = newOwner.id
      patch.owner_email = newOwnerEmail

      // Ensure new owner is active in team_members
      const existingMem = await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(team.id)}&profile_id=eq.${encodeURIComponent(newOwner.id)}&deleted=eq.false&select=id&limit=1`
      )
      if (existingMem?.[0]) {
        await sb(env, `team_members?id=eq.${encodeURIComponent(existingMem[0].id)}`, {
          method: 'PATCH',
          body: { status: 'active', role: team.package_ceiling || 'business', updated_at: new Date().toISOString() },
          prefer: 'return=minimal'
        })
      } else {
        await sb(env, 'team_members', {
          method: 'POST',
          body: {
            id: uid('tmem'),
            team_id: team.id,
            profile_id: newOwner.id,
            card_id: null,
            slug: '',
            role: team.package_ceiling || 'business',
            status: 'active',
            invite_email: newOwnerEmail,
            invited_by_profile_id: newOwner.id,
            joined_at: new Date().toISOString(),
            created_at: new Date().toISOString(),
            updated_at: new Date().toISOString()
          },
          prefer: 'return=minimal'
        })
      }
    }

    await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    const updated = await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}&select=*`)
    return json({ ok: true, team: mapTeamRow(updated?.[0]) })
  }

  if (adminTeamMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMatch[1])
    await softDeleteRow(env, {
      table: 'teams',
      id: teamId,
      actor: 'admin',
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id: teamId, deleted: true })
  }

  // ---- Admin Group / Team Members Management ----
  const adminTeamMembersMatch = pathname.match(/^\/api\/admin\/teams\/([^/]+)\/members$/)
  if (adminTeamMembersMatch && method === 'GET') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMembersMatch[1])
    const teams = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*`)
    const team = teams?.[0]
    if (!team) return bad('Team/Group not found', 404)

    const url = new URL(request.url)
    const includeDeleted = url.searchParams.get('includeDeleted') === 'true'
    const memberQ = includeDeleted
      ? `team_members?team_id=eq.${encodeURIComponent(teamId)}&select=*&order=created_at.asc`
      : `team_members?team_id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*&order=created_at.asc`
    const memberRows = await sb(env, memberQ)
    const members = await enrichTeamMembers(env, memberRows || [])
    const lead = await unclaimedLeadMember(env, team, members)
    return json({
      ok: true,
      team: teamWithLeadDisplay(team, lead),
      members: lead ? [lead, ...members] : members
    })
  }

  if (adminTeamMembersMatch && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMembersMatch[1])
    const teams = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*`)
    const team = teams?.[0]
    if (!team) return bad('Team/Group not found', 404)

    const body = await readJson(request)
    let slug = String(body?.slug || '').trim()
    let memberProfileId = String(body?.profileId || body?.profile_id || '').trim()
    let inviteEmail = String(body?.email || body?.inviteEmail || '').trim().toLowerCase()
    let card = null

    if (slug) {
      const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
      card = cards?.[0]
      if (!card) return bad('Card not found', 404)
      if (card.kind !== 'personal') return bad('Only personal cards can join a team/group', 400)
      if (!memberProfileId && card.profile_id) {
        memberProfileId = card.profile_id
      }
    } else if (memberProfileId) {
      const personalCards = await sb(
        env,
        `cards?profile_id=eq.${encodeURIComponent(memberProfileId)}&kind=eq.personal&deleted=eq.false&order=linked_at.desc.nullslast&limit=1`
      )
      card = personalCards?.[0]
      if (card?.slug) slug = card.slug
    }

    let memberProfile = null
    if (memberProfileId) {
      const profiles = await sb(
        env,
        `profiles?id=eq.${encodeURIComponent(memberProfileId)}&deleted=eq.false&select=id,name,company,login_email,email,card_type`
      )
      memberProfile = profiles?.[0]
      if (!memberProfile || memberProfile.card_type === 'table') {
        return bad('Selected profile is not a personal card account', 400)
      }
      inviteEmail = inviteEmail || String(memberProfile.login_email || memberProfile.email || '').trim().toLowerCase()
    }

    if (!slug && !memberProfileId) {
      return bad('Either a Card ID (slug) or profile ID is required')
    }

    // Check if card or profile already exists in team
    let existingQuery = `team_members?team_id=eq.${encodeURIComponent(teamId)}&deleted=eq.false`
    if (slug && memberProfileId) {
      existingQuery += `&or=(slug.eq.${encodeURIComponent(slug)},profile_id.eq.${encodeURIComponent(memberProfileId)})`
    } else if (slug) {
      existingQuery += `&slug=eq.${encodeURIComponent(slug)}`
    } else {
      existingQuery += `&profile_id=eq.${encodeURIComponent(memberProfileId)}`
    }
    const existing = await sb(env, existingQuery)
    if (existing?.length) {
      return bad('This member or card is already part of this team/group', 409)
    }

    const defaultRole = normalizePersonalType(body?.role || card?.personal_type || 'business')
    const status = body?.status || (memberProfileId ? 'active' : 'pending_claim')
    const memberId = uid('tmem')
    const now = new Date().toISOString()

    const newMemberRow = {
      id: memberId,
      team_id: team.id,
      profile_id: memberProfileId || null,
      card_id: card?.id || null,
      slug: slug || '',
      role: defaultRole,
      status,
      share_catalog: body?.shareCatalog !== undefined ? !!body.shareCatalog : (team.share_catalog === true),
      share_bio: body?.shareBio !== undefined ? !!body.shareBio : (team.share_bio === true),
      share_banner: body?.shareBanner !== undefined ? !!body.shareBanner : (team.share_banner === true),
      share_website: body?.shareWebsite !== undefined ? !!body.shareWebsite : (team.share_website === true),
      share_social_links: body?.shareSocialLinks !== undefined ? !!body.shareSocialLinks : (team.share_social_links === true),
      share_contacts: body?.shareContacts !== undefined ? !!body.shareContacts : (team.share_contacts === true),
      share_calendar_crm: body?.shareCalendarCrm !== undefined ? !!body.shareCalendarCrm : (team.share_calendar_crm === true),
      invite_email: inviteEmail || '',
      invited_by_profile_id: team.owner_profile_id || '',
      invite_token: uid('tinv'),
      joined_at: status === 'active' ? now : null,
      created_at: now,
      updated_at: now
    }

    await sb(env, 'team_members', {
      method: 'POST',
      body: newMemberRow,
      prefer: 'return=minimal'
    })

    if (card?.id) {
      await sb(env, `cards?id=eq.${encodeURIComponent(card.id)}`, {
        method: 'PATCH',
        body: { personal_type: defaultRole },
        prefer: 'return=minimal'
      })
    }

    const enriched = await enrichTeamMembers(env, [newMemberRow])
    return json({ ok: true, member: enriched[0] || mapTeamMemberRow(newMemberRow) })
  }

  const adminTeamMemberDetailMatch = pathname.match(/^\/api\/admin\/teams\/([^/]+)\/members\/([^/]+)$/)
  if (adminTeamMemberDetailMatch && (method === 'PATCH' || method === 'PUT')) {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMemberDetailMatch[1])
    const memberId = decodeURIComponent(adminTeamMemberDetailMatch[2])

    const teams = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*`)
    const team = teams?.[0]
    if (!team) return bad('Team/Group not found', 404)

    const members = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&team_id=eq.${encodeURIComponent(teamId)}&select=*`)
    const member = members?.[0]
    if (!member) return bad('Member not found on this team/group', 404)

    const body = await readJson(request)
    const now = new Date().toISOString()

    // Restore member
    if (body?.action === 'restore' || body?.deleted === false) {
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: { deleted: false, deleted_at: null, deleted_by: null, updated_at: now },
        prefer: 'return=minimal'
      })
      const res = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&select=*`)
      const enriched = await enrichTeamMembers(env, res || [])
      return json({ ok: true, member: enriched[0] })
    }

    // Transfer team leadership
    if (body?.action === 'transfer_ownership') {
      if (!member.profile_id) return bad('Member must have a linked profile to become leader', 400)
      const newOwnerEmail = String(member.invite_email || '').trim().toLowerCase()
      await sb(env, `teams?id=eq.${encodeURIComponent(team.id)}`, {
        method: 'PATCH',
        body: {
          owner_profile_id: member.profile_id,
          owner_email: newOwnerEmail || team.owner_email || '',
          updated_at: now
        },
        prefer: 'return=minimal'
      })
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: { status: 'active', updated_at: now },
        prefer: 'return=minimal'
      })
      return json({ ok: true, teamId: team.id, ownerProfileId: member.profile_id })
    }

    // Toggle card status (linked vs disabled)
    if (body?.action === 'toggle_card_status' || body?.cardStatus !== undefined) {
      const targetStatus = body.cardStatus === 'disabled' || body.action === 'deactivate_card' ? 'disabled' : 'linked'
      if (member.card_id) {
        await sb(env, `cards?id=eq.${encodeURIComponent(member.card_id)}`, {
          method: 'PATCH',
          body: { status: targetStatus },
          prefer: 'return=minimal'
        })
      }
      if (member.slug) {
        await sb(env, `cards?slug=eq.${encodeURIComponent(member.slug)}`, {
          method: 'PATCH',
          body: { status: targetStatus },
          prefer: 'return=minimal'
        })
      }
      if (member.profile_id) {
        await sb(env, `cards?profile_id=eq.${encodeURIComponent(member.profile_id)}&kind=eq.personal`, {
          method: 'PATCH',
          body: { status: targetStatus },
          prefer: 'return=minimal'
        })
      }
      await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
        method: 'PATCH',
        body: { updated_at: now },
        prefer: 'return=minimal'
      })
      const res = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&select=*`)
      const enriched = await enrichTeamMembers(env, res || [])
      return json({ ok: true, member: enriched[0] })
    }

    // Apply member sharing to all other active members in the team
    if (body?.action === 'apply_to_all') {
      const patch = {
        share_catalog: member.share_catalog === true,
        share_bio: member.share_bio === true,
        share_banner: member.share_banner === true,
        share_website: member.share_website === true,
        share_social_links: member.share_social_links === true,
        share_contacts: member.share_contacts === true,
        share_calendar_crm: member.share_calendar_crm === true,
        updated_at: now
      }
      if (body?.shareCatalog !== undefined) patch.share_catalog = !!body.shareCatalog
      if (body?.shareBio !== undefined) patch.share_bio = !!body.shareBio
      if (body?.shareBanner !== undefined) patch.share_banner = !!body.shareBanner
      if (body?.shareWebsite !== undefined) patch.share_website = !!body.shareWebsite
      if (body?.shareSocialLinks !== undefined) patch.share_social_links = !!body.shareSocialLinks
      if (body?.shareContacts !== undefined) patch.share_contacts = !!body.shareContacts
      if (body?.shareCalendarCrm !== undefined) patch.share_calendar_crm = !!body.shareCalendarCrm

      await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(team.id)}&profile_id=neq.${encodeURIComponent(team.owner_profile_id)}&deleted=eq.false`,
        {
          method: 'PATCH',
          body: patch,
          prefer: 'return=minimal'
        }
      )
      return json({ ok: true, applied: true })
    }

    // Update role, status, and/or sharing flags
    const patch = { updated_at: now }
    if (body?.role !== undefined) patch.role = normalizePersonalType(body.role)
    if (body?.status !== undefined) patch.status = String(body.status)
    if (body?.shareCatalog !== undefined) patch.share_catalog = !!body.shareCatalog
    if (body?.shareBio !== undefined) patch.share_bio = !!body.shareBio
    if (body?.shareBanner !== undefined) patch.share_banner = !!body.shareBanner
    if (body?.shareWebsite !== undefined) patch.share_website = !!body.shareWebsite
    if (body?.shareSocialLinks !== undefined) patch.share_social_links = !!body.shareSocialLinks
    if (body?.shareContacts !== undefined) patch.share_contacts = !!body.shareContacts
    if (body?.shareCalendarCrm !== undefined) patch.share_calendar_crm = !!body.shareCalendarCrm

    await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })

    if (body?.role !== undefined && (member.card_id || member.slug)) {
      const cardKey = member.card_id ? `id=eq.${encodeURIComponent(member.card_id)}` : `slug=eq.${encodeURIComponent(member.slug)}`
      await sb(env, `cards?${cardKey}`, {
        method: 'PATCH',
        body: { personal_type: patch.role },
        prefer: 'return=minimal'
      })
    }

    const res = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&select=*`)
    const enriched = await enrichTeamMembers(env, res || [])
    return json({ ok: true, member: enriched[0] })
  }

  if (adminTeamMemberDetailMatch && method === 'DELETE') {
    const gate = await requireStaff(env, request, { roles: ['admin'] })
    if (gate.error) return gate.error
    const teamId = decodeURIComponent(adminTeamMemberDetailMatch[1])
    const memberId = decodeURIComponent(adminTeamMemberDetailMatch[2])

    const teams = await sb(env, `teams?id=eq.${encodeURIComponent(teamId)}&deleted=eq.false&select=*`)
    const team = teams?.[0]
    if (!team) return bad('Team/Group not found', 404)

    const members = await sb(env, `team_members?id=eq.${encodeURIComponent(memberId)}&team_id=eq.${encodeURIComponent(teamId)}&select=*`)
    const member = members?.[0]
    if (!member) return bad('Member not found on this team/group', 404)

    if (member.profile_id && member.profile_id === team.owner_profile_id) {
      return bad('Cannot remove the team leader / owner. Transfer leadership first.', 400)
    }

    await softDeleteRow(env, {
      table: 'team_members',
      id: memberId,
      actor: 'admin',
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id: memberId, deleted: true })
  }

  if (pathname === '/api/upload' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    const staff = profile ? null : await getStaffFromRequest(env, request)
    if (!profile && !staff) return bad('Unauthorized', 401)

    const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
      .trim()
      .replace(/^["']|["']$/g, '')
    if (!serviceKey) return bad('Storage is not configured', 500)
    if (!serviceKey.startsWith('eyJ')) {
      return bad('Storage key is invalid (expected legacy service_role JWT)', 500)
    }

    const form = await request.formData()
    const file = form.get('file')
    if (!file || typeof file === 'string') return bad('file is required')

    const kindRaw = String(form.get('kind') || 'avatar').toLowerCase()
    const kind = ['avatar', 'logo', 'video', 'product', 'menu', 'catalog', 'banner'].includes(kindRaw)
      ? kindRaw
      : 'avatar'
    const requestedProfileId = String(form.get('profileId') || '').trim()
    const staffProfileKinds = ['avatar', 'logo', 'banner', 'catalog']
    let targetProfileId = profile?.id || ''
    if (staff && !profile) {
      if (kind === 'product') {
        targetProfileId = ''
      } else if (staffProfileKinds.includes(kind) && requestedProfileId) {
        const rows = await sb(
          env,
          `profiles?id=eq.${encodeURIComponent(requestedProfileId)}&deleted=eq.false&select=id&limit=1`
        )
        if (!rows?.[0]) return bad('Profile not found', 404)
        targetProfileId = rows[0].id
      } else {
        return bad('Staff uploads are limited to product media', 403)
      }
    }
    const contentType = file.type || 'application/octet-stream'
    if (kind === 'menu' || kind === 'catalog') {
      const okType =
        contentType === 'application/pdf' ||
        contentType.startsWith('image/') ||
        /\.pdf$/i.test(String(file.name || ''))
      if (!okType) {
        return bad(
          kind === 'catalog' ? 'Catalog uploads must be a PDF or image' : 'Menu uploads must be a PDF or image',
          400
        )
      }
    }
    const maxBytes =
      kind === 'product'
        ? 20 * 1024 * 1024
        : kind === 'menu' || kind === 'catalog'
          ? 15 * 1024 * 1024
          : kind === 'video'
            ? 8 * 1024 * 1024
            : kind === 'avatar' || kind === 'banner'
              ? 0
              : 3 * 1024 * 1024
    if (maxBytes > 0 && file.size > maxBytes) {
      const limitLabel =
        kind === 'product'
          ? '20 MB'
          : kind === 'menu' || kind === 'catalog'
            ? '15 MB'
            : kind === 'video'
              ? '8 MB'
              : '3 MB'
      const label =
        kind === 'video'
          ? 'Video'
          : kind === 'menu'
            ? 'Menu file'
            : kind === 'catalog'
              ? 'Catalog file'
              : 'Image'
      return bad(`${label} must be under ${limitLabel}`, 413)
    }

    const extFromName = String(file.name || '').split('.').pop() || ''
    const extFromType = contentType.includes('/') ? contentType.split('/')[1].split(';')[0] : ''
    const ext = (extFromName || extFromType || 'bin').replace(/[^a-zA-Z0-9]/g, '').slice(0, 8) || 'bin'
    const ownerId = targetProfileId || staff?.id || 'staff'
    const path = `profiles/${ownerId}/${kind}-${Date.now()}.${ext}`
    const bucket = 'assets bucket'
    const bytes = new Uint8Array(await file.arrayBuffer())

    const uploadRes = await fetch(
      `${env.SUPABASE_URL}/storage/v1/object/${encodeURIComponent(bucket)}/${path}`,
      {
        method: 'POST',
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
          'Content-Type': contentType,
          'x-upsert': 'true'
        },
        body: bytes
      }
    )
    if (!uploadRes.ok) {
      const errText = await uploadRes.text()
      let detail = errText || 'Upload failed'
      try {
        const parsed = JSON.parse(errText)
        detail = parsed.message || parsed.error || detail
      } catch {
        /* keep raw */
      }
      return bad(detail, uploadRes.status || 500)
    }

    const publicUrl = `${env.SUPABASE_URL}/storage/v1/object/public/${encodeURIComponent(bucket)}/${path}`
    return json({ ok: true, url: publicUrl, path, kind })
  }

  if (pathname === '/api/me' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    return json({ ok: true, profile: await publicProfile(env, profile, { includeCards: true, includePrivate: true }) })
  }

  if (pathname === '/api/app/me' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    try {
      await ensureAppShareSlug(env, sb, profile)
    } catch {
      /* slug can be assigned on the next app profile fetch */
    }
    await logMobileLogin(env, profile.id)
    const fresh = (await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}&select=*`))?.[0] || profile
    const pub = await publicProfile(env, fresh, { includeCards: true, includePrivate: true })
    const shareSlug = String(pub?.shareSlug || '').trim()
    const appSlug = String(pub?.appShareSlug || fresh.app_share_slug || '').trim()
    const appQrUrl = appSlug ? `${APP_PUBLIC_ORIGIN}/p/${encodeURIComponent(appSlug)}?via=qr` : ''
    const publicProfileUrl =
      String(pub?.publicProfileUrl || '').trim() ||
      (shareSlug ? `${CANONICAL_ORIGIN}/c/${encodeURIComponent(shareSlug)}` : '') ||
      appQrUrl
    return json({
      ok: true,
      profile: { ...pub, appShareSlug: appSlug, appQrUrl },
      shareSlug,
      publicProfileUrl,
      appQrUrl
    })
  }

  if (pathname === '/api/app/crm' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    return json({
      ok: true,
      usesCrm: profile.uses_crm === true,
      crmProvider: String(profile.crm_provider || '').trim().toLowerCase(),
      crmOther: String(profile.crm_other || '').trim()
    })
  }

  if (pathname === '/api/app/crm' && method === 'PUT') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const integ = parseTeamIntegrationsFromBody({
      usesCrm: true,
      crmProvider: body?.crmProvider || body?.crm_provider,
      crmOther: body?.crmOther || body?.crm_other
    })
    if (!integ.crmProvider) return bad('Choose a CRM')
    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: {
        uses_crm: true,
        crm_provider: integ.crmProvider,
        crm_other: integ.crmOther,
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    return json({
      ok: true,
      usesCrm: true,
      crmProvider: integ.crmProvider,
      crmOther: integ.crmOther
    })
  }

  if (pathname === '/api/app/crm-request' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const crmName = String(body?.crmName || body?.crm_name || '').trim().slice(0, 80)
    const notes = String(body?.notes || '').trim().slice(0, 1000)
    if (crmName.length < 2) return bad('Enter the CRM name')
    const id = uid('crm')
    await sb(env, 'crm_connection_requests', {
      method: 'POST',
      body: {
        id,
        profile_id: profile.id,
        crm_name: crmName,
        notes,
        requester_email: String(profile.login_email || profile.email || '').trim()
      },
      prefer: 'return=minimal'
    })
    try {
      await sendCloudflareEmail(env, {
        to: 'welcome@tapnam.com',
        subject: `CRM request: ${crmName}`,
        text: [
          `Profile: ${profile.name || profile.id}`,
          `Email: ${profile.login_email || profile.email || ''}`,
          `CRM: ${crmName}`,
          notes ? `Notes: ${notes}` : ''
        ]
          .filter(Boolean)
          .join('\n')
      })
    } catch {
      /* the request is stored even if mail is delayed */
    }
    return json({ ok: true, id })
  }

  if (pathname === '/api/app/account' && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    await deleteOwnAccount(env, profile)
    return json({ ok: true, deleted: true })
  }

  if (pathname === '/api/app/qr-open' && method === 'POST') {
    const body = await readJson(request)
    const slug = String(body?.slug || '').trim()
    if (!slug || slug.length < 12) return bad('Profile not found', 404)
    const rows = await sb(
      env,
      `profiles?app_share_slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=id,disabled&limit=1`
    )
    const owner = rows?.[0]
    if (!owner || owner.disabled) return bad('Profile not found', 404)
    const via = String(body?.via || '').trim().toLowerCase()
    await logMobileActivity(env, owner.id, 'open', slug, {
      channel: via === 'qr' ? 'qr' : 'other',
      slug
    })
    return json({ ok: true })
  }

  if (pathname === '/api/app/exchange' && method === 'POST') {
    const viewer = await getSessionProfile(env, request)
    if (!viewer) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const slug = String(body?.slug || '').trim()
    if (!slug) return bad('Card or profile ID is required')
    const resolved = await resolveExchangeOwner(env, slug)
    if (resolved.error) return bad(resolved.error, resolved.status || 404)
    if (resolved.handoff) {
      return json({ ok: true, handoff: resolved.handoff, url: resolved.url })
    }
    const owner = resolved.profile
    if (!owner?.id) return bad('Profile not found', 404)
    const tappedUrl =
      slug.length === 6
        ? `${CANONICAL_ORIGIN}/c/${encodeURIComponent(slug)}`
        : `${APP_PUBLIC_ORIGIN}/p/${encodeURIComponent(slug)}`
    if (owner.id === viewer.id) {
      return json({ ok: true, handoff: 'self', url: tappedUrl })
    }
    const myLead = await upsertExchangeLead(env, viewer.id, owner, 'exchange')
    const theirLead = await upsertExchangeLead(env, owner.id, viewer, 'inbound_exchange')
    await logMobileActivity(env, viewer.id, 'exchange', owner.id, {
      channel: String(body?.channel || 'qr').slice(0, 32) || 'qr',
      slug
    })
    await logMobileActivity(env, owner.id, 'exchange_in', viewer.id, {
      channel: String(body?.channel || 'qr').slice(0, 32) || 'qr',
      slug
    })
    const preview = await publicProfile(env, owner, { includeCards: true })
    return json({
      ok: true,
      contact: myLead,
      peerContactId: theirLead?.id || '',
      url: tappedUrl,
      profile: preview,
      owner: {
        id: owner.id,
        name: owner.name || '',
        company: owner.company || ''
      }
    })
  }

  if (pathname === '/api/app/profile/enrich' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const needPhoto = body?.needPhoto !== false && !String(profile.avatar || '').trim()
    const needBanner = body?.needBanner !== false && !String(profile.banner || '').trim()
    if (!needPhoto && !needBanner) {
      return json({ ok: true, photo: '', logo: '', banner: '', website: profile.website || '' })
    }
    try {
      const result = await enrichOwnerProfile(env, sb, {
        name: profile.name || String(body?.name || '').trim(),
        company: profile.company || String(body?.company || '').trim(),
        website: profile.website || String(body?.website || '').trim(),
        country: String(body?.country || 'NA').trim() || 'NA',
        needPhoto,
        needBanner
      })
      return json({ ok: true, ...result })
    } catch {
      return json({ ok: true, photo: '', logo: '', banner: '', website: profile.website || '' })
    }
  }

  if (pathname === '/api/brand-kit' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    return json({ ok: true, ...serializeBrandKit(profile) })
  }

  if (pathname === '/api/brand-kit/import' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const domain = String(body?.domain || '').trim()
    const result = await importBrandKit(env, profile, domain)
    if (result.status === 'pending') {
      return json({ status: 'pending', retryAfter: result.retryAfter, expiresIn: result.expiresIn, domain: result.domain }, 202)
    }
    if (result.status === 'not_found') {
      return json({ status: 'not_found', domain: result.domain, cdnLogo: result.cdnLogo || '' })
    }
    if (result.status !== 'ready') {
      return json({
        status: 'error',
        error: result.error || 'Import failed',
        domain: result.domain,
        cdnLogo: result.cdnLogo || ''
      }, 502)
    }
    const patch = {
      brand_domain: result.domain,
      brand_kit: result.kit,
      updated_at: new Date().toISOString()
    }
    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    try {
      await upsertCompany(sb, env, {
        name: result.kit?.name || result.domain,
        domain: result.domain,
        source: 'logo.dev.brand',
        cachedUrl: result.kit?.logo?.url || ''
      })
    } catch {
      /* company cache is best-effort */
    }
    const next = { ...profile, ...patch }
    return json({ status: 'ready', kit: result.kit, theme: effectiveTheme(next), domain: result.domain })
  }

  if (pathname === '/api/brand-kit/apply' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const kit = profile.brand_kit && typeof profile.brand_kit === 'object' ? profile.brand_kit : null
    if (!kit) return bad('No brand kit to apply')
    const body = await readJson(request)
    const overwriteBio = body?.overwriteBio === true
    const patch = {
      updated_at: new Date().toISOString()
    }
    if (kit.logo?.url) patch.logo = kit.logo.url
    if (kit.banners?.[0]?.url) patch.banner = kit.banners[0].url
    if (kit.about && (overwriteBio || !String(profile.bio || '').trim())) {
      patch.bio = kit.about
    }
    if (kit.socials?.linkedin && !String(profile.linkedin || '').trim()) {
      patch.linkedin = kit.socials.linkedin
    }
    if (kit.socials?.instagram && !String(profile.instagram || '').trim()) {
      patch.instagram = kit.socials.instagram
    }
    if (kit.domain && !String(profile.website || '').trim()) {
      patch.website = `https://${kit.domain}`
    }
    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    return json({ ok: true, applied: patch, theme: effectiveTheme({ ...profile, ...patch }) })
  }

  if (pathname === '/api/brand-kit/theme' && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const accent = body?.accent === null || body?.accent === ''
      ? null
      : String(body?.accent || '').trim()
    if (accent && !/^#[0-9a-fA-F]{6}$/.test(accent)) return bad('accent must be #RRGGBB')
    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: {
        brand_accent_override: accent,
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    const next = { ...profile, brand_accent_override: accent }
    return json({ ok: true, theme: effectiveTheme(next), accentOverride: accent })
  }

  if (pathname === '/api/app/contacts' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const rows = await sb(
      env,
      `app_contacts?profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)&order=updated_at.desc`
    )
    return json({
      ok: true,
      contacts: (rows || []).map((row) => serializeContactRow(row, env))
    })
  }

  if (pathname === '/api/app/contacts/migrate-companies' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const migrated = await migrateCompaniesFromContacts(env, sb)
    return json({ ok: true, migrated })
  }

  if (pathname === '/api/app/contacts/websearch-test' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const q = String(url.searchParams.get('q') || '').trim()
    if (!q) {
      return bad('q query param required', 400)
    }
    const limit = Math.min(10, Math.max(1, Number(url.searchParams.get('limit')) || 5))
    const result = await probeWebSearch(env, q, limit)
    return json(result)
  }

  if (pathname === '/api/app/contacts/scan-card' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const imageBase64 = String(body?.imageBase64 || body?.image || '').trim()
    const mimeType = String(body?.mimeType || 'image/jpeg').trim() || 'image/jpeg'
    const kind =
      String(body?.kind || '').trim() === 'event_badge' ? 'event_badge' : 'business_card'
    if (!imageBase64) return bad('imageBase64 is required')
    try {
      const result = await parseCardImage(env, { imageBase64, mimeType, kind })
      await logMobileActivity(env, profile.id, 'scan_card', kind)
      return json({
        ok: true,
        fields: result.fields,
        warning: result.warning || '',
        raw: result.raw,
        ambiguousNotes: result.ambiguousNotes || ''
      })
    } catch (err) {
      return bad(err?.message || 'Could not read this photo', err?.status || 500)
    }
  }

  if (pathname === '/api/app/contacts/enrich' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const contactId = String(body?.id || body?.contactId || '').trim()
    const name = String(body?.name || '').trim()
    const company = String(body?.company || '').trim()
    const phone = String(body?.phone || '').trim()
    const email = String(body?.email || '').trim()
    const country = String(body?.country || 'NA').trim() || 'NA'
    const title = String(body?.title || '').trim()
    const about = String(body?.about || '').trim()
    const location = String(body?.location || '').trim()
    const website = String(body?.website || '').trim()
    const ocrRaw = String(body?.ocrRaw || body?.ocr_raw || '').trim().slice(0, 8000)
    const force = body?.force === true
    if (!contactId) return bad('id is required')
    if (!name) return bad('name is required')
    if (!company) return bad('company is required')

    // Skip restart when finished, or when enriching is still fresh (<2 min).
    try {
      const existingRows = await sb(
        env,
        `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)`
      )
      const existing = existingRows?.[0]
      const existingStatus = String(existing?.status || '').trim()
      const updatedAtMs = Date.parse(String(existing?.updated_at || '')) || 0
      const enrichingFresh =
        existingStatus === 'enriching' &&
        updatedAtMs > 0 &&
        Date.now() - updatedAtMs < 45 * 1000
      if (
        !force &&
        existing &&
        (existingStatus === 'ready' ||
          existingStatus === 'confirmed' ||
          existingStatus === 'failed' ||
          enrichingFresh)
      ) {
        return json({
          ok: true,
          ...serializeContactRow(existing, env),
          status: existingStatus || 'enriching',
          skipped: true
        })
      }
    } catch {
      /* fall through and start enrichment */
    }

    try {
      await sb(env, 'app_contacts', {
        method: 'POST',
        body: {
          id: contactId,
          profile_id: profile.id,
          name,
          phone,
          email,
          company,
          title,
          about,
          location,
          website,
          country,
          status: 'enriching',
          enrichment_stage: 'Starting…',
          enrichment: {
            stage: 'Starting…',
            ...(ocrRaw ? { ocrRaw } : {})
          },
          error: '',
          updated_at: new Date().toISOString()
        },
        prefer: 'resolution=merge-duplicates,return=minimal'
      })
    } catch (err) {
      return bad(err?.message || 'Could not save contact', err?.status || 500)
    }
    const job = runContactEnrichment(env, sb, {
      profileId: profile.id,
      contactId,
      name,
      company,
      email,
      phone,
      country,
      title,
      about,
      location,
      website,
      ocrRaw
    })
    if (ctx?.waitUntil) ctx.waitUntil(job)
    else await job
    await logMobileActivity(env, profile.id, 'contact', contactId)
    const rows = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)`
    )
    return json({
      ok: true,
      contact: serializeContactRow(
        rows?.[0] || { id: contactId, profile_id: profile.id, status: 'enriching' },
        env
      )
    })
  }

  const contactItemMatch = pathname.match(/^\/api\/app\/contacts\/([^/]+)$/)
  if (contactItemMatch && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const contactId = decodeURIComponent(contactItemMatch[1])
    if (!contactId || contactId.includes('/')) return bad('Contact not found', 404)
    const body = await readJson(request)
    const clip = (value, max) => String(value ?? '').trim().slice(0, max)
    const name = clip(body?.name, 160)
    if (!name) return bad('Name is required')
    const patch = {
      name,
      phone: clip(body?.phone, 40),
      email: clip(body?.email, 160),
      company: clip(body?.company, 160),
      title: clip(body?.title, 160),
      about: clip(body?.about, 2000),
      location: clip(body?.location, 240),
      website: clip(body?.website, 300),
      linkedin_url: clip(body?.linkedinUrl ?? body?.linkedin_url, 300),
      country: clip(body?.country, 8) || 'NA',
      updated_at: new Date().toISOString()
    }
    const existingRows = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)&limit=1`
    )
    const existing = existingRows?.[0]
    if (existing) {
      if (patch.company !== String(existing.company || '').trim()) patch.company_id = null
      await sb(
        env,
        `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}`,
        { method: 'PATCH', body: patch, prefer: 'return=minimal' }
      )
    } else {
      await sb(env, 'app_contacts', {
        method: 'POST',
        prefer: 'return=minimal',
        body: {
          id: contactId,
          profile_id: profile.id,
          ...patch,
          status: 'confirmed',
          enrichment_stage: '',
          enrichment: {},
          lead_source: 'manual'
        }
      })
    }
    const next = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)&limit=1`
    )
    if (!next?.[0]) return bad('Could not save contact', 500)
    return json({ ok: true, contact: serializeContactRow(next[0], env) })
  }

  if (contactItemMatch && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const contactId = decodeURIComponent(contactItemMatch[1])
    await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}`,
      { method: 'DELETE', prefer: 'return=minimal' }
    )
    return json({ ok: true })
  }

  const contactEnrichMatch = pathname.match(/^\/api\/app\/contacts\/([^/]+)\/enrichment$/)
  if (contactEnrichMatch && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const contactId = decodeURIComponent(contactEnrichMatch[1])
    const rows = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)`
    )
    const row = rows?.[0]
    if (!row) return bad('Contact not found', 404)
    const fresh = await maybeFinalizeStaleEnrichment(env, sb, row)
    return json({ ok: true, contact: serializeContactRow(fresh, env) })
  }

  const contactConfirmMatch = pathname.match(/^\/api\/app\/contacts\/([^/]+)\/confirm$/)
  if (contactConfirmMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const contactId = decodeURIComponent(contactConfirmMatch[1])
    const body = await readJson(request)
    const rows = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)`
    )
    const row = rows?.[0]
    if (!row) return bad('Contact not found', 404)
    const enrichment = { ...(row.enrichment || {}) }
    const applyField = (key) => {
      const choice = body?.[key]
      if (!choice || typeof choice !== 'object') return
      const value = String(choice.value || '').trim()
      const accepted = choice.accepted === true
      if (enrichment[key] && typeof enrichment[key] === 'object') {
        enrichment[key] = { ...enrichment[key], value, accepted }
      } else if (value) {
        enrichment[key] = { value, confidence: 1, source: 'user', accepted }
      }
    }
    applyField('linkedin')
    applyField('website')
    applyField('photo')
    applyField('logo')
    applyField('banner')
    applyField('title')
    applyField('about')
    applyField('location')
    enrichment.stage = ''
    delete enrichment.ocrRaw

    let photoUrl = row.photo_url || ''
    if (body?.photo?.accepted) {
      const raw = String(body.photo.value || '').trim()
      if (raw) {
        const alreadyStored =
          /contact-media\//i.test(raw) || raw.startsWith('r2://')
        if (alreadyStored) {
          photoUrl = raw
        } else {
          const stored = await downloadToMedia(
            env,
            profile.id,
            contactId,
            'photo',
            raw
          )
          photoUrl = stored || raw
        }
        if (enrichment.photo && typeof enrichment.photo === 'object') {
          enrichment.photo = { ...enrichment.photo, value: photoUrl, accepted: true }
        }
      }
    }

    let logoUrl = row.logo_url || ''
    if (body?.logo?.accepted) {
      const raw = String(body.logo.value || '').trim()
      if (raw) {
        const company = row.companies || null
        const domain =
          normalizeDomain(company?.domain) ||
          normalizeDomain(raw.includes('img.logo.dev/') ? raw.split('img.logo.dev/')[1]?.split('?')[0] : '')
        if (domain && /img\.logo\.dev|logo\.dev/i.test(raw)) {
          const cached = await cacheCompanyLogoFromApi(env, domain)
          logoUrl = cached.url || displayLogoUrl(company, env) || raw
        } else if (/contact-media\/|company-logos\//i.test(raw) || raw.startsWith('r2://')) {
          logoUrl = raw
        } else {
          const stored = await downloadToMedia(
            env,
            profile.id,
            contactId,
            'logo',
            raw
          )
          logoUrl = stored || raw
        }
        if (enrichment.logo && typeof enrichment.logo === 'object') {
          enrichment.logo = { ...enrichment.logo, value: logoUrl, accepted: true }
        }
      }
    }

    const patch = {
      enrichment,
      enrichment_stage: '',
      status: 'confirmed',
      website: body?.website?.accepted ? String(body.website.value || '').trim() : row.website || '',
      linkedin_url: body?.linkedin?.accepted ? String(body.linkedin.value || '').trim() : row.linkedin_url || '',
      photo_url: body?.photo?.accepted ? photoUrl : row.photo_url || '',
      logo_url: body?.logo?.accepted ? logoUrl : row.logo_url || '',
      banner_url: body?.banner?.accepted ? String(body.banner.value || '').trim() : row.banner_url || '',
      title: body?.title?.accepted ? String(body.title.value || '').trim() : row.title || '',
      about: body?.about?.accepted ? String(body.about.value || '').trim() : row.about || '',
      location: body?.location?.accepted ? String(body.location.value || '').trim() : row.location || '',
      company: body?.suggestedCompany?.accepted
        ? String(body.suggestedCompany.value || row.company || '').trim()
        : row.company || '',
      updated_at: new Date().toISOString()
    }
    await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}`,
      { method: 'PATCH', body: patch, prefer: 'return=minimal' }
    )
    const next = await sb(
      env,
      `app_contacts?id=eq.${encodeURIComponent(contactId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*,companies(*)`
    )
    return json({ ok: true, contact: serializeContactRow(next?.[0] || row, env) })
  }

  if (pathname === '/api/app/notes' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const rows = await sb(
      env,
      `app_voice_notes?profile_id=eq.${encodeURIComponent(profile.id)}&select=*&order=created_at.desc`
    )
    const settled = await settleStaleVoiceNotes(env, profile.id, rows || [])
    return json({
      ok: true,
      notes: settled.map((row) => serializeVoiceNote(row))
    })
  }

  if (pathname === '/api/app/notes/process' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
      .trim()
      .replace(/^["']|["']$/g, '')
    if (!serviceKey.startsWith('eyJ')) return bad('Storage is not configured', 500)
    const form = await request.formData()
    const file = form.get('file')
    if (!file || typeof file === 'string') return bad('file is required')
    const noteId = String(form.get('noteId') || uid('note')).trim()
    if (!(await ownedVoiceNoteOrMissing(env, profile.id, noteId))) return bad('Note not found', 404)
    const title = String(form.get('title') || 'New note').trim() || 'New note'
    const contentType = file.type || 'audio/mp4'
    const allowed =
      contentType.startsWith('audio/') ||
      contentType === 'application/octet-stream' ||
      contentType === 'video/mp4'
    if (!allowed) return bad('Upload an audio recording', 400)
    if (file.size > 25 * 1024 * 1024) return bad('Recording must be under 25 MB', 413)
    const bytes = new Uint8Array(await file.arrayBuffer())
    const path = `${encodeURIComponent(profile.id)}/${encodeURIComponent(noteId)}.m4a`
    const uploadRes = await fetch(`${env.SUPABASE_URL}/storage/v1/object/voice-notes/${path}`, {
      method: 'POST',
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`,
        'Content-Type': contentType.startsWith('audio/') ? contentType : 'audio/mp4',
        'x-upsert': 'true'
      },
      body: bytes
    })
    if (!uploadRes.ok) {
      const errText = await uploadRes.text()
      let detail = 'Could not store the recording'
      try {
        const parsed = JSON.parse(errText)
        detail = parsed.message || parsed.error || detail
      } catch {
        if (errText) detail = errText.slice(0, 300)
      }
      return bad(detail, uploadRes.status || 500)
    }
    try {
      await sb(env, 'app_voice_notes', {
        method: 'POST',
        body: {
          id: noteId,
          profile_id: profile.id,
          meeting_id: '',
          session_id: '',
          status: 'processing',
          title,
          transcript: '',
          summary: '',
          insights: [],
          audio_path: path,
          error: '',
          updated_at: new Date().toISOString()
        },
        prefer: 'resolution=merge-duplicates,return=minimal'
      })
      const contacts = noteContactNames(form.get('contacts'))
      const finished = await finishStoredVoiceNote(env, {
        profileId: profile.id,
        noteId,
        title,
        bytes,
        contacts
      })
      return json({ ok: true, noteId, stored: true, ...finished })
    } catch (err) {
      return bad(err?.message || 'Could not store the recording', err?.status || 500)
    }
  }

  const noteSpeakersMatch = pathname.match(/^\/api\/app\/notes\/([^/]+)\/speakers$/)
  if (noteSpeakersMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const noteId = decodeURIComponent(noteSpeakersMatch[1])
    const body = await readJson(request)
    const contacts = noteContactNames(body?.contacts)
    const rows = await sb(
      env,
      `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*`
    )
    const row = rows?.[0]
    if (!row) return bad('Note not found', 404)
    const transcript = await labelSpeakers(env, row.transcript || '', contacts)
    await sb(env, `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: { transcript, updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
    return json({ ok: true, noteId, transcript })
  }

  if (pathname === '/api/app/notes/start' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const noteId = String(body?.noteId || uid('note')).trim()
    if (!(await ownedVoiceNoteOrMissing(env, profile.id, noteId))) return bad('Note not found', 404)
    const title = String(body?.title || 'New note').trim() || 'New note'
    try {
      const appId = await resolveRealtimeKitAppId(env)
      const preset = await resolveRealtimeKitPreset(env, appId)
      let meeting
      const meetingBody = {
        title: title.slice(0, 80),
        transcribe_on_end: true,
        summarize_on_end: true,
        ai_config: {
          transcription: { language: 'en-US' },
          summarization: { summary_type: 'one_on_one_meeting', text_format: 'plain_text', word_limit: 250 }
        }
      }
      try {
        meeting = await realtimeKitRequest(env, 'POST', '/meetings', meetingBody)
      } catch (err) {
        if ((err.status || 0) !== 400) throw err
        meeting = await realtimeKitRequest(env, 'POST', '/meetings', {
          title: title.slice(0, 80),
          transcribe_on_end: true,
          summarize_on_end: true
        })
      }
      const meetingId = String(meeting?.id || meeting?.data?.id || meeting?.meeting?.id || '').trim()
      if (!meetingId) return bad('Could not create a transcription meeting', 502)
      const participant = await realtimeKitRequest(env, 'POST', `/meetings/${meetingId}/participants`, {
        name: String(profile.name || profile.company || 'Tap Na').trim() || 'Tap Na',
        preset_name: preset,
        custom_participant_id: String(profile.id)
      })
      const authToken = String(
        participant?.token || participant?.authToken || participant?.auth_token || participant?.data?.token || ''
      ).trim()
      await sb(env, 'app_voice_notes', {
        method: 'POST',
        body: {
          id: noteId,
          profile_id: profile.id,
          meeting_id: meetingId,
          session_id: '',
          status: 'processing',
          title,
          transcript: '',
          summary: '',
          insights: []
        },
        prefer: 'resolution=merge-duplicates,return=minimal'
      })
      await logMobileActivity(env, profile.id, 'note', noteId)
      return json({ ok: true, noteId, meetingId, authToken, joinUrl: `${CANONICAL_ORIGIN}/notes-join.html?authToken=${encodeURIComponent(authToken)}` })
    } catch (err) {
      return bad(err.message || 'RealtimeKit is not configured', err.status || 503)
    }
  }

  const noteEndMatch = pathname.match(/^\/api\/app\/notes\/([^/]+)\/end$/)
  if (noteEndMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const noteId = decodeURIComponent(noteEndMatch[1])
    const rows = await sb(
      env,
      `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*`
    )
    const row = rows?.[0]
    if (!row) return bad('Note not found', 404)
    const meetingId = String(row.meeting_id || '').trim()
    if (meetingId) {
      try {
        await realtimeKitRequest(env, 'POST', `/meetings/${meetingId}/active-session/end`, {})
      } catch (_) {
        try {
          await realtimeKitRequest(env, 'PATCH', `/meetings/${meetingId}`, { status: 'INACTIVE' })
        } catch (_) {}
      }
    }
    return json({ ok: true, noteId, meetingId })
  }

  const noteGetMatch = pathname.match(/^\/api\/app\/notes\/([^/]+)$/)
  if (noteGetMatch && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const noteId = decodeURIComponent(noteGetMatch[1])
    const rows = await sb(
      env,
      `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=*`
    )
    const row = rows?.[0]
    if (!row) return bad('Note not found', 404)
    const settled = (await settleStaleVoiceNotes(env, profile.id, [row]))[0] || row
    return json({ ok: true, ...serializeVoiceNote(settled) })
  }

  const noteAudioMatch = pathname.match(/^\/api\/app\/notes\/([^/]+)\/audio$/)
  if (noteAudioMatch && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const noteId = decodeURIComponent(noteAudioMatch[1])
    const rows = await sb(
      env,
      `app_voice_notes?id=eq.${encodeURIComponent(noteId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=id,audio_path`
    )
    const row = rows?.[0]
    const audioPath = String(row?.audio_path || '').trim()
    if (!row || !audioPath) return bad('Note audio not found', 404)
    const serviceKey = String(env.SUPABASE_SERVICE_ROLE_KEY || '')
      .trim()
      .replace(/^["']|["']$/g, '')
    if (!serviceKey.startsWith('eyJ')) return bad('Storage is not configured', 500)
    const audioRes = await fetch(`${env.SUPABASE_URL}/storage/v1/object/voice-notes/${audioPath}`, {
      headers: {
        apikey: serviceKey,
        Authorization: `Bearer ${serviceKey}`
      }
    })
    if (!audioRes.ok) return bad('Note audio not found', 404)
    return new Response(audioRes.body, {
      status: 200,
      headers: {
        ...CORS_HEADERS,
        'Content-Type': audioRes.headers.get('Content-Type') || 'audio/mp4',
        'Cache-Control': 'private, max-age=60'
      }
    })
  }

  if (pathname === '/api/realtimekit/webhook' && method === 'POST') {
    const body = await readJson(request)
    const event = String(body?.event || body?.type || '').trim()
    const meetingId = String(body?.meeting?.id || body?.meetingId || '').trim()
    const sessionId = String(body?.meeting?.sessionId || body?.sessionId || '').trim()
    if (!meetingId) return json({ ok: true, ignored: true })
    const rows = await sb(env, `app_voice_notes?meeting_id=eq.${encodeURIComponent(meetingId)}&select=*`)
    const row = rows?.[0]
    if (!row) return json({ ok: true, ignored: true })

    let transcript = row.transcript || ''
    let summary = row.summary || ''
    if (event.includes('transcript') || body?.transcriptDownloadUrl) {
      const url = String(body.transcriptDownloadUrl || '').trim()
      if (url) {
        try {
          const fileRes = await fetch(url)
          const raw = await fileRes.text()
          let parsed = raw
          try {
            parsed = JSON.parse(raw)
          } catch {
            parsed = raw
          }
          transcript = transcriptTextFromPayload(parsed) || raw
        } catch (_) {}
      }
      if (sessionId) {
        try {
          const sessionTranscript = await realtimeKitRequest(
            env,
            'GET',
            `/sessions/${sessionId}/transcript`
          )
          const next = transcriptTextFromPayload(sessionTranscript)
          if (next) transcript = next
        } catch (_) {}
      }
    }
    if (event.includes('summary') || body?.summary) {
      summary = String(body.summary?.text || body.summary || summary || '').trim()
    }
    const insights = insightsFromSummary(summary || transcript)
    const title = titleFromSummary(summary || transcript, row.title || 'New note')
    const ready = !!(transcript || summary)
    await sb(env, `app_voice_notes?id=eq.${encodeURIComponent(row.id)}`, {
      method: 'PATCH',
      body: {
        session_id: sessionId || row.session_id || '',
        status: ready ? 'ready' : row.status,
        title,
        transcript,
        summary,
        insights,
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    return json({ ok: true })
  }

  if (pathname === '/api/me' && method === 'PUT') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const myCardType = await getProfilePersonalType(env, profile.id)

    let assistantProfileId = profile.assistant_profile_id || null
    let assistantEmail = String(profile.assistant_email || '').trim()
    let standinProfileId = profile.standin_profile_id || null
    let standinActive = profile.standin_active === true
    let standinNote = profile.standin_note || ''
    let standinUntil = profile.standin_until || null

    const assistFieldsTouched =
      body?.assistantProfileId !== undefined ||
      body?.assistant_profile_id !== undefined ||
      body?.assistantEmail !== undefined ||
      body?.assistant_email !== undefined ||
      body?.standinProfileId !== undefined ||
      body?.standin_profile_id !== undefined ||
      body?.standinActive !== undefined ||
      body?.standin_active !== undefined ||
      body?.standinNote !== undefined ||
      body?.standin_note !== undefined ||
      body?.standinUntil !== undefined ||
      body?.standin_until !== undefined

    if (assistFieldsTouched) {
      if (!canUseExecutiveAssistFeatures(myCardType)) {
        return bad('Personal assistant and stand-in require an Executive Exclusive card', 403)
      }
      if (body?.assistantEmail !== undefined || body?.assistant_email !== undefined) {
        const nextEmail = String(body.assistantEmail ?? body.assistant_email ?? '').trim().toLowerCase()
        if (nextEmail && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(nextEmail)) {
          return bad('Enter a valid personal assistant email', 400)
        }
        assistantEmail = nextEmail
        assistantProfileId = null
        if (nextEmail) {
          const matches = await sb(
            env,
            `profiles?or=(login_email.ilike.${encodeURIComponent(nextEmail)},email.ilike.${encodeURIComponent(nextEmail)})&deleted=eq.false&select=id,disabled&limit=5`
          )
          const match = (matches || []).find((row) => row?.id && row.id !== profile.id && !row.disabled)
          if (match) {
            const teammate = await profilesShareActiveTeam(env, profile.id, match.id)
            if (teammate) assistantProfileId = match.id
          }
        }
      } else if (body?.assistantProfileId !== undefined || body?.assistant_profile_id !== undefined) {
        const nextAssistant = String(body.assistantProfileId ?? body.assistant_profile_id ?? '').trim() || null
        if (nextAssistant) {
          if (nextAssistant === profile.id) return bad('You cannot assign yourself as personal assistant', 400)
          const ok = await profilesShareActiveTeam(env, profile.id, nextAssistant)
          if (!ok) return bad('Personal assistant must be an active teammate', 400)
          const asstRows = await sb(
            env,
            `profiles?id=eq.${encodeURIComponent(nextAssistant)}&select=id,email,login_email&limit=1`
          )
          assistantEmail = String(asstRows?.[0]?.login_email || asstRows?.[0]?.email || '').trim().toLowerCase()
        } else {
          assistantEmail = ''
        }
        assistantProfileId = nextAssistant
      }
      if (body?.standinProfileId !== undefined || body?.standin_profile_id !== undefined) {
        const nextStandin = String(body.standinProfileId ?? body.standin_profile_id ?? '').trim() || null
        if (nextStandin) {
          if (nextStandin === profile.id) return bad('You cannot assign yourself as stand-in', 400)
          const ok = await profilesShareActiveTeam(env, profile.id, nextStandin)
          if (!ok) return bad('Stand-in must be an active teammate', 400)
        }
        standinProfileId = nextStandin
      }
      if (body?.standinActive !== undefined || body?.standin_active !== undefined) {
        standinActive = !!(body.standinActive ?? body.standin_active)
      }
      if (body?.standinNote !== undefined || body?.standin_note !== undefined) {
        standinNote = String(body.standinNote ?? body.standin_note ?? '').trim().slice(0, 280)
      }
      if (body?.standinUntil !== undefined || body?.standin_until !== undefined) {
        const raw = body.standinUntil ?? body.standin_until
        if (!raw) {
          standinUntil = null
        } else {
          const d = new Date(raw)
          if (Number.isNaN(d.getTime())) return bad('Invalid stand-in until date')
          standinUntil = d.toISOString()
        }
      }
      if (standinActive && !standinProfileId) {
        return bad('Choose a stand-in teammate before turning cover on', 400)
      }
      if (!standinProfileId) {
        standinActive = false
        standinNote = ''
        standinUntil = null
      }
    }

    await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}`, {
      method: 'PATCH',
      body: {
        card_type:
          body.cardType !== undefined
            ? body.cardType === 'table'
              ? 'table'
              : 'personal'
            : profile.card_type,
        name: body.name ?? profile.name,
        title: body.title ?? profile.title,
        company: body.company ?? profile.company,
        phone: body.phone ?? profile.phone,
        work_cell:
          body.workCell !== undefined
            ? String(body.workCell || '').trim().slice(0, 80)
            : profile.work_cell || '',
        email: body.email ?? profile.email,
        whatsapp: body.whatsapp ?? profile.whatsapp,
        linkedin: body.linkedin ?? profile.linkedin,
        youtube: body.youtube ?? profile.youtube,
        x: body.x ?? profile.x,
        facebook: body.facebook ?? profile.facebook ?? '',
        instagram: body.instagram ?? profile.instagram,
        tiktok: body.tiktok ?? profile.tiktok,
        website: body.website ?? profile.website,
        address:
          body.address !== undefined
            ? String(body.address || '').trim().slice(0, 300)
            : profile.address || '',
        menu_url: body.menuUrl ?? profile.menu_url,
        menu_pdf: body.menuPdf !== undefined ? String(body.menuPdf || '').trim() : (profile.menu_pdf || ''),
        menu_images: Array.isArray(body.menuImages)
          ? body.menuImages.map((u) => String(u || '').trim()).filter(Boolean).slice(0, 20)
          : (Array.isArray(profile.menu_images) ? profile.menu_images : []),
        google_review: body.googleReview ?? profile.google_review,
        check_in_url: body.checkInUrl ?? profile.check_in_url,
        feedback_url: body.feedbackUrl ?? profile.feedback_url,
        link_order: Array.isArray(body.linkOrder)
          ? body.linkOrder.map((k) => String(k || '').trim()).filter(Boolean).slice(0, 32)
          : profile.link_order || [],
        show_phone: body.showPhone !== undefined ? !!body.showPhone : !!profile.show_phone,
        show_email: body.showEmail !== undefined ? !!body.showEmail : !!profile.show_email,
        show_checkin: body.showCheckin !== undefined ? !!body.showCheckin : !!profile.show_checkin,
        show_feedback: body.showFeedback !== undefined ? !!body.showFeedback : !!profile.show_feedback,
        show_booking: body.showBooking !== undefined ? !!body.showBooking : profile.show_booking !== false,
        checkin_form:
          body.checkinForm !== undefined && body.checkinForm && typeof body.checkinForm === 'object'
            ? body.checkinForm
            : profile.checkin_form || {},
        feedback_form:
          body.feedbackForm !== undefined && body.feedbackForm && typeof body.feedbackForm === 'object'
            ? body.feedbackForm
            : profile.feedback_form || {},
        catalog_items: Array.isArray(body.catalogItems)
          ? normalizeCatalogItems(body.catalogItems)
          : Array.isArray(profile.catalog_items)
            ? profile.catalog_items
            : [],
        vehicle_finance:
          body.vehicleFinance !== undefined
            ? normalizeVehicleFinance(body.vehicleFinance)
            : profile.vehicle_finance || {},
        avatar: body.avatar ?? profile.avatar,
        logo: body.logo ?? profile.logo,
        banner: body.banner !== undefined ? String(body.banner || '').trim() : (profile.banner || ''),
        bio: body.bio !== undefined ? String(body.bio || '').trim().slice(0, 500) : (profile.bio || ''),
        video: body.video ?? profile.video,
        disabled: body.disabled !== undefined ? !!body.disabled : !!profile.disabled,
        assistant_profile_id: assistFieldsTouched ? assistantProfileId : (profile.assistant_profile_id || null),
        assistant_email: assistFieldsTouched ? assistantEmail : (profile.assistant_email || ''),
        standin_profile_id: assistFieldsTouched ? standinProfileId : (profile.standin_profile_id || null),
        standin_active: assistFieldsTouched ? standinActive : profile.standin_active === true,
        standin_note: assistFieldsTouched ? standinNote : (profile.standin_note || ''),
        standin_until: assistFieldsTouched ? standinUntil : (profile.standin_until || null),
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    const next = await sb(env, `profiles?id=eq.${encodeURIComponent(profile.id)}&select=*`)
    return json({ ok: true, profile: await publicProfile(env, next?.[0], { includeCards: true, includePrivate: true }) })
  }

  if (pathname === '/api/venue/checkins' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const includeDeleted = url.searchParams.get('deleted') === '1'
    let q =
      `checkins?profile_id=eq.${encodeURIComponent(profile.id)}` +
      `&select=*&order=created_at.desc&limit=500`
    if (!includeDeleted) q += '&deleted=eq.false'
    const rows = await sb(env, q)
    return json({
      ok: true,
      checkins: (rows || []).map((c) => ({
        ...c,
        deleted: c.deleted === true,
        deletedAt: c.deleted_at || '',
        deletedBy: c.deleted_by || ''
      }))
    })
  }

  if (pathname === '/api/venue/checkins' && method === 'POST') {
    const body = await readJson(request)
    const profileId = body?.profileId
    if (!profileId) return bad('profileId required')
    await ensureProfileStub(env, profileId, body?.venue)
    const id = uid('checkin')
    const answers =
      body.answers && typeof body.answers === 'object' && !Array.isArray(body.answers)
        ? body.answers
        : {}
    const phone = String(body.phone || '').trim()
    const email = String(body.email || '').trim()
    const contact =
      String(body.contact || '').trim() ||
      [phone, email].filter(Boolean).join(' · ')
    await sb(env, 'checkins', {
      method: 'POST',
      body: {
        id,
        profile_id: profileId,
        venue: body.venue || '',
        name: body.name || '',
        contact,
        phone,
        email,
        event: body.event || 'General visit',
        guests: Math.max(1, Number(body.guests) || 1),
        answers
      },
      prefer: 'return=minimal'
    })
    return json({ ok: true, id })
  }

  const venueCheckinMatch = pathname.match(/^\/api\/venue\/checkins\/([^/]+)$/)
  if (venueCheckinMatch && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const id = decodeURIComponent(venueCheckinMatch[1])
    const rows = await sb(
      env,
      `checkins?id=eq.${encodeURIComponent(id)}&profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id`
    )
    if (!rows?.[0]) return bad('Check-in not found', 404)
    await softDeleteRow(env, {
      table: 'checkins',
      id,
      actor: profile.email || profile.id
    })
    return json({ ok: true, id, deleted: true })
  }

  const venueCheckinRestoreMatch = pathname.match(/^\/api\/venue\/checkins\/([^/]+)\/restore$/)
  if (venueCheckinRestoreMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const id = decodeURIComponent(venueCheckinRestoreMatch[1])
    const rows = await sb(
      env,
      `checkins?id=eq.${encodeURIComponent(id)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=id`
    )
    if (!rows?.[0]) return bad('Check-in not found', 404)
    await restoreRow(env, { table: 'checkins', id })
    return json({ ok: true, id, deleted: false })
  }

  if (pathname === '/api/venue/feedback' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const includeDeleted = url.searchParams.get('deleted') === '1'
    let q =
      `feedback?profile_id=eq.${encodeURIComponent(profile.id)}` +
      `&select=*&order=created_at.desc&limit=500`
    if (!includeDeleted) q += '&deleted=eq.false'
    const rows = await sb(env, q)
    return json({
      ok: true,
      feedback: (rows || []).map((f) => ({
        ...f,
        deleted: f.deleted === true,
        deletedAt: f.deleted_at || '',
        deletedBy: f.deleted_by || ''
      }))
    })
  }

  if (pathname === '/api/venue/feedback' && method === 'POST') {
    const body = await readJson(request)
    const profileId = body?.profileId
    if (!profileId) return bad('profileId required')
    await ensureProfileStub(env, profileId, body?.venue)
    const id = uid('feedback')
    const answers =
      body.answers && typeof body.answers === 'object' && !Array.isArray(body.answers)
        ? body.answers
        : {}
    const phone = String(body.phone || '').trim()
    const email = String(body.email || '').trim()
    const contact =
      String(body.contact || '').trim() ||
      [phone, email].filter(Boolean).join(' · ')
    await sb(env, 'feedback', {
      method: 'POST',
      body: {
        id,
        profile_id: profileId,
        venue: body.venue || '',
        name: body.name || 'Anonymous',
        contact,
        phone,
        email,
        rating: Math.min(5, Math.max(0, Number(body.rating) || 0)),
        message: body.message || '',
        answers
      },
      prefer: 'return=minimal'
    })
    return json({ ok: true, id })
  }

  const venueFeedbackMatch = pathname.match(/^\/api\/venue\/feedback\/([^/]+)$/)
  if (venueFeedbackMatch && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const id = decodeURIComponent(venueFeedbackMatch[1])
    const rows = await sb(
      env,
      `feedback?id=eq.${encodeURIComponent(id)}&profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id`
    )
    if (!rows?.[0]) return bad('Feedback not found', 404)
    await softDeleteRow(env, {
      table: 'feedback',
      id,
      actor: profile.email || profile.id
    })
    return json({ ok: true, id, deleted: true })
  }

  const venueFeedbackRestoreMatch = pathname.match(/^\/api\/venue\/feedback\/([^/]+)\/restore$/)
  if (venueFeedbackRestoreMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const id = decodeURIComponent(venueFeedbackRestoreMatch[1])
    const rows = await sb(
      env,
      `feedback?id=eq.${encodeURIComponent(id)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=id`
    )
    if (!rows?.[0]) return bad('Feedback not found', 404)
    await restoreRow(env, { table: 'feedback', id })
    return json({ ok: true, id, deleted: false })
  }

  if (pathname === '/api/venue/stats' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const checkins = await sb(
      env,
      `checkins?profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=guests`
    )
    const fb = await sb(
      env,
      `feedback?profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=rating`
    )
    const guests = (checkins || []).reduce((s, r) => s + (Number(r.guests) || 0), 0)
    const ratings = (fb || []).map((r) => Number(r.rating) || 0)
    const avg = ratings.length ? ratings.reduce((a, b) => a + b, 0) / ratings.length : 0
    return json({
      ok: true,
      stats: {
        checkins: checkins?.length || 0,
        guests,
        feedback: fb?.length || 0,
        avgRating: Math.round(avg * 10) / 10
      }
    })
  }


  // ---- Public profile catalog & meeting availability ----
  const publicCatalogMatch = pathname.match(/^\/api\/profiles\/([^/]+)\/catalog$/)
  if (publicCatalogMatch && method === 'GET') {
    const profileId = decodeURIComponent(publicCatalogMatch[1])
    const rows = await sb(env, `profiles?id=eq.${encodeURIComponent(profileId)}&select=id,name,company,catalog_items,disabled`)
    const row = rows?.[0]
    if (!row) return bad('Profile not found', 404)
    if (row.disabled) return bad('This profile is disabled', 403)
    const pageName = String(row.name || row.company || '').trim() || 'This person'
    const shared = await resolveSharedCatalogForProfile(env, profileId)
    if (shared) {
      return json({
        ok: true,
        profileId: row.id,
        catalogOwnerId: shared.catalogOwnerId,
        shared: true,
        sharedFromName: shared.sharedFromName,
        teamName: shared.teamName,
        ownerName: pageName,
        catalogItems: shared.catalogItems
      })
    }
    const items = normalizeCatalogItems(row.catalog_items).filter((x) => x.active !== false)
    return json({
      ok: true,
      profileId: row.id,
      catalogOwnerId: row.id,
      shared: false,
      ownerName: pageName,
      catalogItems: items
    })
  }

  const insuranceQuoteMatch = pathname.match(/^\/api\/profiles\/([^/]+)\/insurance-quote$/)
  if (insuranceQuoteMatch && method === 'POST') {
    const pageProfileId = decodeURIComponent(insuranceQuoteMatch[1])
    if (!insuranceQuoteAllowed(pageProfileId)) return bad('Insurance quotes are not available on this card', 404)

    const pageRows = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(pageProfileId)}&select=id,name,company,email,login_email,disabled`
    )
    const recipient = pageRows?.[0]
    if (!recipient) return bad('Profile not found', 404)
    if (recipient.disabled) return bad('This profile is disabled', 403)

    const body = await readJson(request)
    const productId = String(body?.productId || '').trim()
    const category = String(body?.category || '').trim()
    const catalog = INSURANCE_PRODUCTS[productId]
    if (!catalog || catalog.category !== category) return bad('Select a valid insurance product')

    const firstName = String(body?.firstName || '').trim().slice(0, 80)
    const surname = String(body?.surname || '').trim().slice(0, 80)
    const email = String(body?.email || '').trim().toLowerCase().slice(0, 200)
    const phone = String(body?.phone || '').trim().slice(0, 40)
    const idNumber = String(body?.idNumber || '').trim().slice(0, 40)
    const employer = String(body?.employer || '').trim().slice(0, 120)
    const occupation = String(body?.occupation || '').trim().slice(0, 120)
    const message = String(body?.message || '').trim().slice(0, 2000)
    const productLabel = catalog.label
    const fullName = `${firstName} ${surname}`.trim()

    if (!firstName) return bad('First name is required')
    if (!surname) return bad('Surname is required')
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return bad('Valid email is required')
    const undeliverableGuest = await rejectUndeliverableEmail(env, email)
    if (undeliverableGuest) return undeliverableGuest
    if (!phone) return bad('Phone number is required')
    if (!message) return bad('Please write a message')

    const hostName = String(recipient.name || recipient.company || 'tap-na host').trim() || 'tap-na host'
    const subject = `Insurance quote — ${fullName} — ${productLabel}`
    const categoryLabel = INSURANCE_CATEGORY_LABELS[category] || category
    const messageHtml = escapeHtml(message).replace(/\n/g, '<br>')
    const detailsText = [
      `Product: ${productLabel}`,
      `Category: ${categoryLabel}`,
      `Name: ${fullName}`,
      `Email: ${email}`,
      `Phone: ${phone}`,
      `ID number: ${idNumber || '—'}`,
      `Employer: ${employer || '—'}`,
      `Occupation: ${occupation || '—'}`,
      `Message: ${message}`
    ].join('\n')
    const quoteEmailOpts = {
      product: catalog,
      categoryLabel,
      ctaUrl: catalog.url || ''
    }

    try {
      const sends = [
        sendCloudflareEmail(env, {
          to: INSURANCE_QUOTE_EMAIL,
          replyTo: email,
          subject,
          html: insuranceQuoteEmailHtml({
            ...quoteEmailOpts,
            title: 'New quote request',
            intro: `${fullName} requested a Momentum Short-Term Insurance quote via ${hostName}.`,
            details: [
              { label: 'Name', value: fullName },
              { label: 'Email', value: email },
              { label: 'Phone', value: phone },
              { label: 'ID number', value: idNumber || '—' },
              { label: 'Employer', value: employer || '—' },
              { label: 'Occupation', value: occupation || '—' },
              { label: 'Message', html: messageHtml }
            ],
            footerNote: 'Reply to this email to contact the guest. Sent via tap-na · tapnam.com'
          }),
          text: [subject, detailsText].join('\n\n')
        }),
        sendCloudflareEmail(env, {
          to: email,
          replyTo: INSURANCE_QUOTE_EMAIL,
          subject: `Your insurance quote request — ${productLabel}`,
          html: insuranceQuoteEmailHtml({
            ...quoteEmailOpts,
            title: 'We received your quote request',
            intro: `Hi ${firstName}, we received your Momentum Short-Term Insurance quote request. A consultant will follow up by email or phone.`,
            details: [
              { label: 'Product', value: productLabel },
              ...(message ? [{ label: 'Your message', html: messageHtml }] : [])
            ],
            footerNote: 'Sent via tap-na insurance quotes · tapnam.com'
          }),
          text: [
            `Hi ${firstName}, we received your quote request for ${productLabel}.`,
            message ? `Your message: ${message}` : '',
            'A consultant will follow up by email or phone.'
          ]
            .filter(Boolean)
            .join('\n')
        })
      ]
      await Promise.all(
        sends.map((p) =>
          p.catch((err) =>
            logAppError(env, {
              source: 'email',
              message: err?.message || String(err),
              stack: err?.stack || '',
              path: pathname,
              method,
              context: { kind: 'insurance_quote_email', profileId: pageProfileId }
            })
          )
        )
      )
    } catch (err) {
      await logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'insurance_quote_email_build', profileId: pageProfileId }
      })
    }

    return json({ ok: true })
  }

  const catalogCartSubmitMatch = pathname.match(/^\/api\/profiles\/([^/]+)\/catalog-cart$/)
  if (catalogCartSubmitMatch && method === 'POST') {
    const pageProfileId = decodeURIComponent(catalogCartSubmitMatch[1])
    const body = await readJson(request)
    const shared = await resolveSharedCatalogForProfile(env, pageProfileId)

    // Quotes always go to the scanned card's profile (team member), not the catalog owner.
    const pageRows = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(pageProfileId)}&select=id,name,company,email,login_email,disabled,catalog_items`
    )
    const recipient = pageRows?.[0]
    if (!recipient) return bad('Profile not found', 404)
    if (recipient.disabled) return bad('This profile is disabled', 403)

    const catalogItems = shared
      ? shared.catalogItems
      : normalizeCatalogItems(recipient.catalog_items).filter((x) => x.active !== false)

    const name = String(body?.name || '').trim().slice(0, 120)
    const email = String(body?.email || '').trim().toLowerCase().slice(0, 200)
    const phone = String(body?.phone || '').trim().slice(0, 40)
    const note = String(body?.note || '').trim().slice(0, 2000)
    const action = String(body?.action || 'quote').trim().toLowerCase()
    const status =
      action === 'meeting' ? 'meeting_booked' : action === 'interest' ? 'open' : 'quote_requested'
    const cartItems = normalizeCatalogCartItems(body?.items)

    if (!name) return bad('Name is required')
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return bad('Valid email is required')
    const undeliverableGuest = await rejectUndeliverableEmail(env, email)
    if (undeliverableGuest) return undeliverableGuest
    if (!cartItems.length) return bad('Cart is empty')

    const allowedIds = new Set(catalogItems.map((x) => x.id).filter(Boolean))
    if (allowedIds.size && cartItems.some((l) => l.id && !String(l.id).startsWith('item_') && !allowedIds.has(l.id))) {
      return bad('One or more cart items are not available', 400)
    }

    const id = uid('pcart')
    const now = new Date().toISOString()
    await sb(env, 'profile_catalog_carts', {
      method: 'POST',
      body: {
        id,
        profile_id: pageProfileId,
        visitor_name: name,
        visitor_email: email,
        visitor_phone: phone,
        items: cartItems,
        note,
        status,
        source: shared ? 'team_shared_catalog' : 'catalog',
        created_at: now,
        updated_at: now
      },
      prefer: 'return=minimal'
    })

    const recipientName =
      String(recipient.name || recipient.company || 'tap-na host').trim() || 'tap-na host'
    const recipientEmail = String(recipient.login_email || recipient.email || '')
      .trim()
      .toLowerCase()
    const money = (n) =>
      n === null || n === undefined
        ? 'Quote'
        : 'N$ ' + Number(n || 0).toLocaleString(undefined, { minimumFractionDigits: 0, maximumFractionDigits: 2 })
    const subtotal = Math.round(
      cartItems.reduce((s, l) => s + (Number(l.price) || 0) * l.qty, 0) * 100
    ) / 100
    const linesHtml = cartItems
      .map(
        (l) =>
          `<tr style="border-bottom:1px solid #eee;"><td style="padding:8px 0;">${escapeHtml(l.name)}</td><td style="padding:8px 0;">${l.qty}</td><td style="padding:8px 0;text-align:right;">${escapeHtml(money(l.price))}</td></tr>`
      )
      .join('')
    const linesText = cartItems
      .map((l) => `${l.name} × ${l.qty}${l.price != null ? ` @ ${money(l.price)}` : ''}`)
      .join('\n')

    const quoteRef = id.replace('pcart_', 'CQ-').toUpperCase()
    const subject =
      status === 'meeting_booked'
        ? `Catalog meeting interest ${quoteRef} — ${name}`
        : `Catalog quote ${quoteRef} — ${name}`

    try {
      const sends = []
      sends.push(
        sendCloudflareEmail(env, {
          to: email,
          replyTo: recipientEmail.includes('@') ? recipientEmail : undefined,
          subject:
            status === 'meeting_booked'
              ? `Your interest with ${recipientName}`
              : `Your quote request for ${recipientName}`,
          html: transactionalShell({
            title: status === 'meeting_booked' ? 'Interest received' : 'Quote request sent',
            intro: `Hi ${name}, ${recipientName} has received your catalog request.`,
            bodyHtml: `
              <table style="width:100%;border-collapse:collapse;font-size:14px;margin:0 0 12px;">${linesHtml}</table>
              <p style="margin:0 0 8px;"><strong>Estimated total:</strong> ${escapeHtml(money(subtotal || null))}</p>
              ${note ? `<p style="margin:0 0 8px;"><strong>Your note:</strong> ${escapeHtml(note)}</p>` : ''}
              <p style="margin:12px 0 0;">They will follow up by email${phone ? ' or phone' : ''}.</p>`,
            footerNote: 'Sent via tap-na catalog.'
          }),
          text: [
            `Request for ${recipientName}`,
            linesText,
            `Estimated total: ${money(subtotal || null)}`,
            note ? `Note: ${note}` : ''
          ]
            .filter(Boolean)
            .join('\n')
        })
      )
      if (recipientEmail.includes('@')) {
        sends.push(
          sendCloudflareEmail(env, {
            to: recipientEmail,
            replyTo: email,
            subject,
            html: transactionalShell({
              title: status === 'meeting_booked' ? 'Catalog meeting interest' : 'New catalog quote request',
              intro: `${name} submitted items from your card catalog${shared ? ` (team catalog from ${shared.sharedFromName})` : ''}.`,
              bodyHtml: `
                <p style="margin:0 0 8px;"><strong>Guest:</strong> ${escapeHtml(name)}</p>
                <p style="margin:0 0 8px;"><strong>Email:</strong> ${escapeHtml(email)}</p>
                <p style="margin:0 0 8px;"><strong>Phone:</strong> ${escapeHtml(phone || '—')}</p>
                <table style="width:100%;border-collapse:collapse;font-size:14px;margin:12px 0;">${linesHtml}</table>
                <p style="margin:0 0 8px;"><strong>Estimated total:</strong> ${escapeHtml(money(subtotal || null))}</p>
                ${note ? `<p style="margin:0 0 8px;"><strong>Note:</strong> ${escapeHtml(note)}</p>` : ''}
                <p style="margin:12px 0 0;"><a href="https://tapnam.com/catalog-cart">Open catalog cart inbox</a></p>`,
              footerNote: 'Reply to this email to contact the guest.'
            }),
            text: [
              subject,
              `Guest: ${name}`,
              `Email: ${email}`,
              `Phone: ${phone || '—'}`,
              linesText,
              note ? `Note: ${note}` : '',
              'Open: https://tapnam.com/catalog-cart'
            ]
              .filter(Boolean)
              .join('\n')
          })
        )
      }
      await Promise.all(
        sends.map((p) =>
          p.catch((err) =>
            logAppError(env, {
              source: 'email',
              message: err?.message || String(err),
              stack: err?.stack || '',
              path: pathname,
              method,
              context: { kind: 'catalog_cart_email', cartId: id }
            })
          )
        )
      )
    } catch (err) {
      await logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'catalog_cart_email_build', cartId: id }
      })
    }

    return json({ ok: true, id, status, quoteRef })
  }

  if (pathname === '/api/me/catalog-carts' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const includeDeleted = url.searchParams.get('deleted') === '1'
    let q =
      `profile_catalog_carts?profile_id=eq.${encodeURIComponent(profile.id)}` +
      `&select=*&order=created_at.desc&limit=200`
    if (!includeDeleted) q += '&deleted=eq.false'
    const rows = await sb(env, q)
    return json({ ok: true, carts: (rows || []).map(mapCatalogCartRow) })
  }

  const catalogCartPatchMatch = pathname.match(/^\/api\/me\/catalog-carts\/([^/]+)$/)
  if (catalogCartPatchMatch && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const cartId = decodeURIComponent(catalogCartPatchMatch[1])
    const body = await readJson(request)
    const existing = await sb(
      env,
      `profile_catalog_carts?id=eq.${encodeURIComponent(cartId)}&profile_id=eq.${encodeURIComponent(profile.id)}&select=id,status,deleted`
    )
    if (!existing?.[0]) return bad('Not found', 404)
    const patch = { updated_at: new Date().toISOString() }
    if (body?.status !== undefined) {
      const st = String(body.status || '').trim().toLowerCase()
      if (!['open', 'quote_requested', 'meeting_booked', 'closed'].includes(st)) {
        return bad('Invalid status')
      }
      patch.status = st
    }
    if (body?.deleted === true) {
      patch.deleted = true
      patch.deleted_at = new Date().toISOString()
      patch.deleted_by = profile.email || profile.id || ''
    }
    if (body?.deleted === false) {
      patch.deleted = false
      patch.deleted_at = null
      patch.deleted_by = ''
    }
    await sb(env, `profile_catalog_carts?id=eq.${encodeURIComponent(cartId)}`, {
      method: 'PATCH',
      body: patch,
      prefer: 'return=minimal'
    })
    return json({ ok: true, id: cartId })
  }

  const availabilityMatch = pathname.match(/^\/api\/profiles\/([^/]+)\/availability$/)
  if (availabilityMatch && method === 'GET') {
    const profileId = decodeURIComponent(availabilityMatch[1])
    const rows = await sb(
      env,
      `profiles?id=eq.${encodeURIComponent(profileId)}&select=id,name,company,disabled,show_booking,assistant_profile_id,standin_active,standin_profile_id,standin_until,standin_note`
    )
    let row = rows?.[0]
    if (!row) return bad('Profile not found', 404)
    if (row.disabled) return bad('This profile is disabled', 403)
    row = await clearExpiredStandin(env, row)

    const fromParam = String(url.searchParams.get('from') || '').trim()
    const toParam = String(url.searchParams.get('to') || '').trim()
    const fromDate = fromParam ? new Date(fromParam) : new Date()
    const toDate = toParam ? new Date(toParam) : new Date(Date.now() + 60 * 24 * 60 * 60 * 1000)
    if (Number.isNaN(fromDate.getTime()) || Number.isNaN(toDate.getTime())) {
      return bad('Invalid from/to dates')
    }
    const fromIso = fromDate.toISOString()
    const toIso = toDate.toISOString()

    const meetings = await sb(
      env,
      'meetings?profile_id=eq.' +
        encodeURIComponent(profileId) +
        '&preferred_at=gte.' +
        encodeURIComponent(fromIso) +
        '&preferred_at=lte.' +
        encodeURIComponent(toIso) +
        '&status=neq.cancelled&select=id,name,email,phone,preferred_at,message,status,created_at&order=preferred_at.asc&limit=500'
    )

    const session = await getSessionProfile(env, request)
    const isOwner = !!(session && session.id === profileId)
    const isAssistant = !!(
      session &&
      row.assistant_profile_id &&
      session.id === row.assistant_profile_id
    )
    const canManageMeetings = isOwner || isAssistant
    const taken = (meetings || [])
      .map((m) => m.preferred_at)
      .filter(Boolean)

    const payload = {
      ok: true,
      profileId: row.id,
      ownerName: String(row.name || row.company || '').trim() || 'This person',
      showBooking: row.show_booking !== false,
      slotMinutes: 30,
      dayStartHour: 9,
      dayEndHour: 17,
      taken,
      isOwner: canManageMeetings,
      isAssistant,
      standinActive: isStandinCoverActive(row),
      standinNote: row.standin_note || ''
    }
    if (canManageMeetings) {
      payload.meetings = (meetings || []).map((m) => ({
        id: m.id,
        name: m.name || '',
        email: m.email || '',
        phone: m.phone || '',
        preferredAt: m.preferred_at || null,
        message: m.message || '',
        status: m.status || 'new',
        createdAt: m.created_at || null
      }))
    }
    return json(payload)
  }

  // ---- Personal card meetings & follow-ups ----
  if (pathname === '/api/connections' && method === 'POST') {
    const body = await readJson(request)
    const profileId = String(body?.profileId || body?.profile_id || '').trim()
    if (!profileId) return bad('profileId required')
    const connectionId = String(body?.connectionId || body?.connection_id || '').trim()
    const channelRaw = String(body?.shareChannel || body?.share_channel || '').trim().toLowerCase()
    const shareChannel = channelRaw === 'whatsapp' || channelRaw === 'sms' ? channelRaw : ''

    if (connectionId) {
      if (!shareChannel) return bad('shareChannel required')
      const rows = await sb(
        env,
        `profile_connections?id=eq.${encodeURIComponent(connectionId)}&profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&select=id,share_channel&limit=1`
      )
      if (!rows?.[0]) return bad('Connection not found', 404)
      await sb(env, `profile_connections?id=eq.${encodeURIComponent(connectionId)}`, {
        method: 'PATCH',
        body: { share_channel: shareChannel },
        prefer: 'return=minimal'
      })
      return json({ ok: true, connection: { id: connectionId, shareChannel } })
    }

    const guestName = String(body?.name || '').trim().slice(0, 160)
    if (!guestName) return bad('Name is required')
    const guestPhone = String(body?.phone || '').trim().slice(0, 80)
    const guestEmail = String(body?.email || '').trim().toLowerCase().slice(0, 160)
    const guestCompany = String(body?.company || '').trim().slice(0, 160)
    await ensureProfileStub(env, profileId, guestName)
    const id = uid('conn')
    const now = new Date().toISOString()
    await sb(env, 'profile_connections', {
      method: 'POST',
      body: {
        id,
        profile_id: profileId,
        name: guestName,
        phone: guestPhone,
        email: guestEmail,
        company: guestCompany,
        share_channel: shareChannel,
        created_at: now,
        deleted: false
      },
      prefer: 'return=minimal'
    })
    return json({
      ok: true,
      connection: {
        id,
        profileId,
        name: guestName,
        phone: guestPhone,
        email: guestEmail,
        company: guestCompany,
        shareChannel,
        createdAt: now
      }
    })
  }

  if (pathname === '/api/connections' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)

    // Check if user is a team owner
    const ownedTeams = await sb(
      env,
      `teams?owner_profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=*&limit=1`
    )
    const ownedTeam = ownedTeams?.[0] || null

    if (ownedTeam) {
      // Team owner sees all contacts across all team members and themselves
      const memRows = await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(ownedTeam.id)}&deleted=eq.false&status=eq.active&select=profile_id`
      )
      const allProfileIds = [...new Set([profile.id, ...(memRows || []).map((m) => m.profile_id)].filter(Boolean))]

      const memberProfiles = await sb(
        env,
        `profiles?id=in.(${allProfileIds.map(encodeURIComponent).join(',')})&select=id,name,company,email,login_email`
      )
      const profilesMap = Object.fromEntries((memberProfiles || []).map((p) => [p.id, p]))

      const rows = await sb(
        env,
        `profile_connections?profile_id=in.(${allProfileIds.map(encodeURIComponent).join(',')})&deleted=eq.false&order=created_at.desc&limit=1000`
      )
      const connections = (rows || []).map((row) => {
        const p = profilesMap[row.profile_id]
        return {
          id: row.id,
          profileId: row.profile_id,
          name: row.name || '',
          phone: row.phone || '',
          email: row.email || '',
          company: row.company || '',
          shareChannel: row.share_channel || '',
          createdAt: row.created_at || '',
          isMine: row.profile_id === profile.id,
          collectedByName: p ? String(p.name || p.company || '').trim() : '',
          collectedByEmail: p ? String(p.login_email || p.email || '').trim() : ''
        }
      })
      return json({
        ok: true,
        connections,
        isTeamOwner: true,
        shareContacts: ownedTeam.share_contacts === true,
        teamId: ownedTeam.id,
        teamName: ownedTeam.name || 'Team'
      })
    }

    // Check if user is an active team member of any team with share_contacts enabled
    const mems = await sb(
      env,
      `team_members?profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&status=eq.active&select=team_id,share_contacts&limit=5`
    )
    const activeSharedMem = (mems || []).find((m) => m.share_contacts === true)
    let memberTeam = null
    if (activeSharedMem?.team_id) {
      const teams = await sb(
        env,
        `teams?id=eq.${encodeURIComponent(activeSharedMem.team_id)}&deleted=eq.false&select=*&limit=1`
      )
      memberTeam = teams?.[0] || null
    }

    if (memberTeam) {
      // Team owner made contacts public to this team member
      const memRows = await sb(
        env,
        `team_members?team_id=eq.${encodeURIComponent(memberTeam.id)}&deleted=eq.false&status=eq.active&select=profile_id`
      )
      const allProfileIds = [...new Set([memberTeam.owner_profile_id, ...(memRows || []).map((m) => m.profile_id)].filter(Boolean))]

      const memberProfiles = await sb(
        env,
        `profiles?id=in.(${allProfileIds.map(encodeURIComponent).join(',')})&select=id,name,company,email,login_email`
      )
      const profilesMap = Object.fromEntries((memberProfiles || []).map((p) => [p.id, p]))

      const rows = await sb(
        env,
        `profile_connections?profile_id=in.(${allProfileIds.map(encodeURIComponent).join(',')})&deleted=eq.false&order=created_at.desc&limit=1000`
      )
      const connections = (rows || []).map((row) => {
        const p = profilesMap[row.profile_id]
        return {
          id: row.id,
          profileId: row.profile_id,
          name: row.name || '',
          phone: row.phone || '',
          email: row.email || '',
          company: row.company || '',
          shareChannel: row.share_channel || '',
          createdAt: row.created_at || '',
          isMine: row.profile_id === profile.id,
          collectedByName: p ? String(p.name || p.company || '').trim() : '',
          collectedByEmail: p ? String(p.login_email || p.email || '').trim() : ''
        }
      })
      return json({
        ok: true,
        connections,
        isTeamOwner: false,
        shareContacts: true,
        teamId: memberTeam.id,
        teamName: memberTeam.name || 'Team'
      })
    }

    // Default: member only sees their own contacts
    const rows = await sb(
      env,
      'profile_connections?profile_id=eq.' +
        encodeURIComponent(profile.id) +
        '&deleted=eq.false&order=created_at.desc&limit=500'
    )
    const connections = (rows || []).map((row) => ({
      id: row.id,
      profileId: row.profile_id,
      name: row.name || '',
      phone: row.phone || '',
      email: row.email || '',
      company: row.company || '',
      shareChannel: row.share_channel || '',
      createdAt: row.created_at || '',
      isMine: true
    }))
    return json({
      ok: true,
      connections,
      isTeamOwner: false,
      shareContacts: false,
      teamId: memberTeam?.id || null,
      teamName: memberTeam?.name || ''
    })
  }

  const connectionDeleteMatch = pathname.match(/^\/api\/connections\/([^/]+)$/)
  if (connectionDeleteMatch && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const connectionId = decodeURIComponent(connectionDeleteMatch[1])
    const rows = await sb(
      env,
      `profile_connections?id=eq.${encodeURIComponent(connectionId)}&deleted=eq.false&select=id,profile_id&limit=1`
    )
    const conn = rows?.[0]
    if (!conn) return bad('Contact not found', 404)

    let canDelete = conn.profile_id === profile.id
    if (!canDelete) {
      const teams = await sb(
        env,
        `teams?owner_profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id`
      )
      const ownedTeamIds = (teams || []).map((t) => t.id)
      if (ownedTeamIds.length) {
        const mems = await sb(
          env,
          `team_members?team_id=in.(${ownedTeamIds.map(encodeURIComponent).join(',')})&profile_id=eq.${encodeURIComponent(conn.profile_id)}&deleted=eq.false&select=id&limit=1`
        )
        if (mems?.length) canDelete = true
      }
    }
    if (!canDelete) return bad('You do not have permission to delete this contact', 403)

    await softDeleteRow(env, {
      table: 'profile_connections',
      id: connectionId,
      actor: profile.login_email || profile.email || profile.id,
      extra: { deleted_at: new Date().toISOString() }
    })
    return json({ ok: true, id: connectionId, deleted: true })
  }

  if (pathname === '/api/meetings' && method === 'POST') {
    const body = await readJson(request)
    const profileId = String(body?.profileId || '').trim()
    if (!profileId) return bad('profileId required')
    const name = String(body?.name || '').trim()
    const email = String(body?.email || '').trim().toLowerCase()
    const phone = String(body?.phone || '').trim()
    const message = String(body?.message || '').trim().slice(0, 2000)
    if (!name) return bad('Name is required')
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return bad('A valid email is required for the calendar invite')
    }
    const undeliverableGuest = await rejectUndeliverableEmail(env, email)
    if (undeliverableGuest) return undeliverableGuest
    await ensureProfileStub(env, profileId, name)
    const preferredRaw = body?.preferredAt || body?.preferred_at || null
    let preferredAt = null
    if (preferredRaw) {
      const d = new Date(preferredRaw)
      if (!Number.isNaN(d.getTime())) preferredAt = d.toISOString()
    }
    if (!preferredAt) return bad('Preferred date and time is required for the calendar invite')

    // Block double-booking the same 30-minute window
    const slotMs = 30 * 60 * 1000
    const start = new Date(preferredAt).getTime()
    const windowFrom = new Date(start - slotMs + 1).toISOString()
    const windowTo = new Date(start + slotMs - 1).toISOString()
    const conflicts = await sb(
      env,
      'meetings?profile_id=eq.' +
        encodeURIComponent(profileId) +
        '&preferred_at=gte.' +
        encodeURIComponent(windowFrom) +
        '&preferred_at=lte.' +
        encodeURIComponent(windowTo) +
        '&status=neq.cancelled&select=id&limit=1'
    )
    if (conflicts?.length) return bad('That time slot is already taken', 409)

    const id = uid('meet')
    await sb(env, 'meetings', {
      method: 'POST',
      body: {
        id,
        profile_id: profileId,
        name,
        email,
        phone,
        preferred_at: preferredAt,
        message,
        status: 'new',
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })

    try {
      const owners = await sb(env, 'profiles?id=eq.' + encodeURIComponent(profileId) + '&select=*')
      const owner = owners?.[0]
      const invite = meetingInvitePayload({
        id,
        owner,
        guestName: name,
        guestEmail: email,
        guestPhone: phone,
        message,
        preferredAt
      })
      const { ownerName, ownerEmail, ownerEmails, location, title, description } = invite
      const icsAttachment = meetingInviteAttachment(invite.ics)
      const whenLabel = new Date(preferredAt).toUTCString()
      const whenHtml = escapeHtml(whenLabel)
      const token = await meetingInviteToken(env, id)
      const teamInteg = await teamIntegrationsForProfile(env, profileId)
      const isTeam = !!teamInteg?.id
      const meetingTool = String(teamInteg?.meetingTool || '').trim().toLowerCase()
      const calendarLinks = {
        googleUrl: googleCalendarUrl({
          title,
          details: description,
          location,
          startIso: preferredAt
        }),
        outlookUrl: outlookCalendarUrl(),
        icsUrl: meetingInviteIcsUrl(id, token),
        isTeam,
        meetingTool
      }
      const calendarHtml = calendarAddLinksHtml(calendarLinks)
      const calendarText = calendarAddLinksText(calendarLinks)
      const vcfUrl = isTeam ? meetingContactVcfUrl(id, token) : ''
      const crmHtml = crmAddLinksHtml({
        usesCrm: !!teamInteg?.usesCrm,
        crmProvider: teamInteg?.crmProvider || '',
        crmOther: teamInteg?.crmOther || '',
        vcfUrl
      })
      const crmText = crmAddLinksText({
        usesCrm: !!teamInteg?.usesCrm,
        crmProvider: teamInteg?.crmProvider || '',
        crmOther: teamInteg?.crmOther || '',
        vcfUrl
      })
      const contactHtml = contactAddLinkHtml(vcfUrl)
      const contactText = contactAddLinkText(vcfUrl)

      let hostEmails = [...ownerEmails]
      if (!hostEmails.length) {
        const mems = await sb(
          env,
          `team_members?profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&select=invite_email&limit=1`
        )
        const invEmail = mems?.[0]?.invite_email
        if (invEmail) hostEmails = uniqueEmails(invEmail)
      }

      // If booked profile is a team member, explicitly ensure team owner does NOT get notified
      const teamMems = await sb(
        env,
        `team_members?profile_id=eq.${encodeURIComponent(profileId)}&deleted=eq.false&status=eq.active&select=team_id&limit=5`
      )
      const teamIds = (teamMems || []).map((m) => m.team_id).filter(Boolean)
      if (teamIds.length) {
        const teams = await sb(
          env,
          `teams?id=in.(${teamIds.map(encodeURIComponent).join(',')})&deleted=eq.false&select=owner_profile_id,owner_email`
        )
        const excludedOwnerEmails = new Set()
        for (const t of teams || []) {
          if (t.owner_profile_id && t.owner_profile_id !== profileId) {
            if (t.owner_email) excludedOwnerEmails.add(t.owner_email.toLowerCase())
            const teamOwners = await sb(
              env,
              `profiles?id=eq.${encodeURIComponent(t.owner_profile_id)}&select=email,login_email`
            )
            for (const to of teamOwners || []) {
              if (to.email) excludedOwnerEmails.add(to.email.toLowerCase())
              if (to.login_email) excludedOwnerEmails.add(to.login_email.toLowerCase())
            }
          }
        }
        hostEmails = hostEmails.filter((em) => !excludedOwnerEmails.has(em.toLowerCase()))
      }

      if (owner?.assistant_profile_id) {
        const assistants = await sb(
          env,
          `profiles?id=eq.${encodeURIComponent(owner.assistant_profile_id)}&deleted=eq.false&select=id,email,login_email,disabled&limit=1`
        )
        const assistant = assistants?.[0]
        if (assistant && !assistant.disabled) {
          hostEmails = uniqueEmails(...hostEmails, ...ownerNotifyEmails(assistant))
        }
      }
      if (owner?.assistant_email) {
        hostEmails = uniqueEmails(...hostEmails, owner.assistant_email)
      }

      const guestReplyTo = hostEmails[0] || ownerEmail || 'welcome@tapnam.com'
      const sends = []

      // Guest confirmation + calendar invite
      sends.push(
        sendCloudflareEmail(env, {
          to: email,
          from: 'tap-na <no-reply@tapnam.com>',
          replyTo: guestReplyTo,
          subject: `Meeting request with ${ownerName}`,
          html: transactionalShell({
            title: 'Meeting request sent',
            intro: `Hi ${name}, your meeting request with ${ownerName} is in.`,
            bodyHtml: `
              <p style="margin:0 0 8px;"><strong>When (UTC):</strong> ${whenHtml}</p>
              <p style="margin:0 0 8px;"><strong>Host:</strong> ${escapeHtml(ownerName)}</p>
              ${message ? `<p style="margin:0 0 8px;"><strong>Your note:</strong> ${escapeHtml(message)}</p>` : ''}
              ${calendarHtml}`,
            footerNote: 'If the time does not work, reply to this email to reschedule.'
          }),
          text: [
            `Meeting request with ${ownerName}`,
            `When (UTC): ${whenLabel}`,
            message ? `Note: ${message}` : '',
            '',
            calendarText
          ]
            .filter((line, i, arr) => line !== '' || arr[i - 1] !== '')
            .join('\n'),
          attachments: [icsAttachment]
        })
      )

      // Host notification + calendar invite ONLY if host has an email address
      if (hostEmails.length > 0) {
        sends.push(
          sendCloudflareEmail(env, {
            to: hostEmails,
            from: 'tap-na <no-reply@tapnam.com>',
            replyTo: email,
            subject: `New meeting request from ${name}`,
            html: transactionalShell({
              title: 'New meeting request',
              intro: `${name} booked a meeting via your tap-na card.`,
              bodyHtml: `
                <p style="margin:0 0 8px;"><strong>When (UTC):</strong> ${whenHtml}</p>
                <p style="margin:0 0 8px;"><strong>Guest:</strong> ${escapeHtml(name)}</p>
                <p style="margin:0 0 8px;"><strong>Email:</strong> ${escapeHtml(email)}</p>
                <p style="margin:0 0 8px;"><strong>Phone:</strong> ${escapeHtml(phone || '—')}</p>
                ${message ? `<p style="margin:0 0 8px;"><strong>Message:</strong> ${escapeHtml(message)}</p>` : ''}
                ${calendarHtml}
                ${crmHtml}
                ${contactHtml}
                <p style="margin:12px 0 0;"><a href="${CANONICAL_ORIGIN}/meetings">Open Meetings</a></p>`,
              footerNote: 'Confirm or follow up from your Meetings tab.'
            }),
            text: [
              `New meeting request from ${name}`,
              `When (UTC): ${whenLabel}`,
              `Email: ${email}`,
              `Phone: ${phone || '—'}`,
              message ? `Message: ${message}` : '',
              '',
              calendarText,
              crmText ? `\n${crmText}` : '',
              contactText ? `\n${contactText}` : '',
              '',
              `Open: ${CANONICAL_ORIGIN}/meetings`
            ]
              .filter((line, i, arr) => line !== '' || arr[i - 1] !== '')
              .join('\n'),
            attachments: [icsAttachment]
          })
        )
      }

      await Promise.all(
        sends.map((p) => p.catch((err) => logAppError(env, {
          source: 'email',
          message: err?.message || String(err),
          stack: err?.stack || '',
          path: pathname,
          method,
          context: { kind: 'meeting_invite_email' }
        })))
      )
    } catch (err) {
      await logAppError(env, {
        source: 'email',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'meeting_invite_build' }
      })
    }
    return json({ ok: true, id })
  }

  const meetingInviteMatch = pathname.match(/^\/api\/meetings\/([^/]+)\/invite\.ics$/)
  if (meetingInviteMatch && method === 'GET') {
    const meetingId = decodeURIComponent(meetingInviteMatch[1])
    const token = String(url.searchParams.get('t') || '').trim()
    const expected = await meetingInviteToken(env, meetingId)
    if (!tokensMatch(token, expected)) return bad('Invite not found', 404)

    const rows = await sb(env, 'meetings?id=eq.' + encodeURIComponent(meetingId) + '&select=*')
    const meeting = rows?.[0]
    if (!meeting || meeting.deleted === true) return bad('Invite not found', 404)
    if (String(meeting.status || '').toLowerCase() === 'cancelled') {
      return bad('This meeting was cancelled', 410)
    }
    if (!meeting.preferred_at) return bad('Invite not found', 404)

    const owners = await sb(
      env,
      'profiles?id=eq.' + encodeURIComponent(meeting.profile_id) + '&select=*'
    )
    const invite = meetingInvitePayload({
      id: meeting.id,
      owner: owners?.[0],
      guestName: meeting.name || '',
      guestEmail: meeting.email || '',
      guestPhone: meeting.phone || '',
      message: meeting.message || '',
      preferredAt: meeting.preferred_at
    })
    return new Response(invite.ics, {
      status: 200,
      headers: {
        'Content-Type': 'text/calendar; charset=utf-8',
        'Content-Disposition': 'attachment; filename="meeting-invite.ics"',
        'Cache-Control': 'private, max-age=300',
        ...CORS_HEADERS
      }
    })
  }

  const meetingVcfMatch = pathname.match(/^\/api\/meetings\/([^/]+)\/contact\.vcf$/)
  if (meetingVcfMatch && method === 'GET') {
    const meetingId = decodeURIComponent(meetingVcfMatch[1])
    const token = String(url.searchParams.get('t') || '').trim()
    const expected = await meetingInviteToken(env, meetingId)
    if (!tokensMatch(token, expected)) return bad('Contact not found', 404)

    const rows = await sb(env, 'meetings?id=eq.' + encodeURIComponent(meetingId) + '&select=*')
    const meeting = rows?.[0]
    if (!meeting || meeting.deleted === true) return bad('Contact not found', 404)

    const vcf = buildGuestVcard({
      name: meeting.name || '',
      email: meeting.email || '',
      phone: meeting.phone || '',
      note: meeting.preferred_at
        ? `Meeting via tap-na · ${meeting.preferred_at}`
        : 'Meeting via tap-na'
    })
    return new Response(vcf, {
      status: 200,
      headers: {
        'Content-Type': 'text/vcard; charset=utf-8',
        'Content-Disposition': 'attachment; filename="contact.vcf"',
        'Cache-Control': 'private, max-age=300',
        ...CORS_HEADERS
      }
    })
  }

  if (pathname === '/api/meetings' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const rows = await sb(
      env,
      'meetings?profile_id=eq.' + encodeURIComponent(profile.id) + '&deleted=eq.false&order=created_at.desc&limit=500'
    )
    const assistedExecs = await sb(
      env,
      `profiles?assistant_profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id,name,company`
    )
    const assisting = []
    for (const exec of assistedExecs || []) {
      const execMeetings = await sb(
        env,
        'meetings?profile_id=eq.' +
          encodeURIComponent(exec.id) +
          '&deleted=eq.false&order=created_at.desc&limit=500'
      )
      assisting.push({
        executiveId: exec.id,
        executiveName: String(exec.name || exec.company || 'Executive').trim() || 'Executive',
        meetings: execMeetings || []
      })
    }
    return json({ ok: true, meetings: rows || [], assisting })
  }

  if (pathname === '/api/meetings/stats' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const meetings = await sb(
      env,
      'meetings?profile_id=eq.' + encodeURIComponent(profile.id) + '&deleted=eq.false&status=eq.new&select=id'
    )
    const assistedExecs = await sb(
      env,
      `profiles?assistant_profile_id=eq.${encodeURIComponent(profile.id)}&deleted=eq.false&select=id`
    )
    let assistedNew = 0
    for (const exec of assistedExecs || []) {
      const more = await sb(
        env,
        'meetings?profile_id=eq.' +
          encodeURIComponent(exec.id) +
          '&deleted=eq.false&status=eq.new&select=id'
      )
      assistedNew += more?.length || 0
    }
    const followups = await sb(
      env,
      'followups?profile_id=eq.' + encodeURIComponent(profile.id) + '&deleted=eq.false&status=eq.open&select=id,due_at'
    )
    const now = Date.now()
    const overdueFollowups = (followups || []).filter((f) => {
      if (!f.due_at) return false
      const t = new Date(f.due_at).getTime()
      return !Number.isNaN(t) && t < now
    }).length
    return json({
      ok: true,
      stats: {
        newMeetings: (meetings?.length || 0) + assistedNew,
        openFollowups: followups?.length || 0,
        overdueFollowups
      }
    })
  }

  const meetingPatchMatch = pathname.match(/^\/api\/meetings\/([^/]+)$/)
  if (meetingPatchMatch && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const meetingId = decodeURIComponent(meetingPatchMatch[1])
    const body = await readJson(request)
    const status = String(body?.status || '').trim().toLowerCase()
    const allowed = ['new', 'confirmed', 'done', 'cancelled']
    if (!allowed.includes(status)) return bad('Invalid status')
    const existing = await sb(
      env,
      'meetings?id=eq.' + encodeURIComponent(meetingId) + '&select=id,profile_id'
    )
    const meeting = existing?.[0]
    if (!meeting) return bad('Meeting not found', 404)
    const ownerId = meeting.profile_id
    let allowedActor = ownerId === profile.id
    if (!allowedActor) {
      const owners = await sb(
        env,
        `profiles?id=eq.${encodeURIComponent(ownerId)}&assistant_profile_id=eq.${encodeURIComponent(profile.id)}&select=id&limit=1`
      )
      allowedActor = !!(owners && owners.length)
    }
    if (!allowedActor) return bad('Meeting not found', 404)
    await sb(env, 'meetings?id=eq.' + encodeURIComponent(meetingId), {
      method: 'PATCH',
      body: { status, updated_at: new Date().toISOString() },
      prefer: 'return=minimal'
    })
    return json({ ok: true, id: meetingId, status })
  }

  if (pathname === '/api/followups' && method === 'GET') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const rows = await sb(
      env,
      'followups?profile_id=eq.' + encodeURIComponent(profile.id) + '&deleted=eq.false&order=due_at.asc.nullslast&limit=500'
    )
    return json({ ok: true, followups: rows || [] })
  }

  if (pathname === '/api/followups' && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const body = await readJson(request)
    const id = uid('fup')
    const dueRaw = body?.dueAt || body?.due_at || null
    let dueAt = null
    if (dueRaw) {
      const d = new Date(dueRaw)
      if (!Number.isNaN(d.getTime())) dueAt = d.toISOString()
    }
    await sb(env, 'followups', {
      method: 'POST',
      body: {
        id,
        profile_id: profile.id,
        meeting_id: String(body?.meetingId || body?.meeting_id || '').trim(),
        contact_name: String(body?.contactName || body?.contact_name || '').trim().slice(0, 160),
        contact_email: String(body?.contactEmail || body?.contact_email || '').trim().toLowerCase().slice(0, 160),
        contact_phone: String(body?.contactPhone || body?.contact_phone || '').trim().slice(0, 80),
        note: String(body?.note || '').trim().slice(0, 4000),
        due_at: dueAt,
        status: body?.status === 'done' ? 'done' : 'open',
        created_at: new Date().toISOString(),
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    return json({ ok: true, id })
  }

  const followupMatch = pathname.match(/^\/api\/followups\/([^/]+)$/)
  if (followupMatch && method === 'PATCH') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const followupId = decodeURIComponent(followupMatch[1])
    const body = await readJson(request)
    const existing = await sb(
      env,
      'followups?id=eq.' + encodeURIComponent(followupId) + '&profile_id=eq.' + encodeURIComponent(profile.id) + '&select=*'
    )
    if (!existing?.length) return bad('Follow-up not found', 404)
    const cur = existing[0]
    const dueRaw = body?.dueAt !== undefined ? body.dueAt : body?.due_at !== undefined ? body.due_at : cur.due_at
    let dueAt = cur.due_at
    if (dueRaw === null || dueRaw === '') dueAt = null
    else if (dueRaw) {
      const d = new Date(dueRaw)
      if (!Number.isNaN(d.getTime())) dueAt = d.toISOString()
    }
    const status =
      body?.status !== undefined
        ? body.status === 'done'
          ? 'done'
          : 'open'
        : cur.status
    await sb(env, 'followups?id=eq.' + encodeURIComponent(followupId), {
      method: 'PATCH',
      body: {
        meeting_id:
          body?.meetingId !== undefined || body?.meeting_id !== undefined
            ? String(body.meetingId || body.meeting_id || '').trim()
            : cur.meeting_id,
        contact_name:
          body?.contactName !== undefined || body?.contact_name !== undefined
            ? String(body.contactName || body.contact_name || '').trim().slice(0, 160)
            : cur.contact_name,
        contact_email:
          body?.contactEmail !== undefined || body?.contact_email !== undefined
            ? String(body.contactEmail || body.contact_email || '').trim().toLowerCase().slice(0, 160)
            : cur.contact_email,
        contact_phone:
          body?.contactPhone !== undefined || body?.contact_phone !== undefined
            ? String(body.contactPhone || body.contact_phone || '').trim().slice(0, 80)
            : cur.contact_phone,
        note: body?.note !== undefined ? String(body.note || '').trim().slice(0, 4000) : cur.note,
        due_at: dueAt,
        status,
        updated_at: new Date().toISOString()
      },
      prefer: 'return=minimal'
    })
    return json({ ok: true, id: followupId })
  }

  if (followupMatch && method === 'DELETE') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const followupId = decodeURIComponent(followupMatch[1])
    const existing = await sb(
      env,
      'followups?id=eq.' + encodeURIComponent(followupId) + '&profile_id=eq.' + encodeURIComponent(profile.id) + '&deleted=eq.false&select=id'
    )
    if (!existing?.length) return bad('Follow-up not found', 404)
    await softDeleteRow(env, {
      table: 'followups',
      id: followupId,
      actor: profile.email || profile.id,
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id: followupId, deleted: true })
  }

  const followupRestoreMatch = pathname.match(/^\/api\/followups\/([^/]+)\/restore$/)
  if (followupRestoreMatch && method === 'POST') {
    const profile = await getSessionProfile(env, request)
    if (!profile) return bad('Unauthorized', 401)
    const followupId = decodeURIComponent(followupRestoreMatch[1])
    const existing = await sb(
      env,
      'followups?id=eq.' +
        encodeURIComponent(followupId) +
        '&profile_id=eq.' +
        encodeURIComponent(profile.id) +
        '&select=id'
    )
    if (!existing?.length) return bad('Follow-up not found', 404)
    await restoreRow(env, {
      table: 'followups',
      id: followupId,
      extra: { updated_at: new Date().toISOString() }
    })
    return json({ ok: true, id: followupId, deleted: false })
  }

  if (pathname === '/api/shop/order-quote' && method === 'POST') {
    const body = await readJson(request)
    const name = String(body?.name || '').trim()
    const company = String(body?.company || '').trim().slice(0, 160)
    const email = String(body?.email || '').trim().toLowerCase()
    const phone = String(body?.phone || '').trim()
    const town = String(body?.town || '').trim().slice(0, 120)
    const note = String(body?.note || body?.notes || '').trim()
    const items = Array.isArray(body?.items) ? body.items : []

    if (!name) return bad('Name is required')
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return bad('Valid email is required')
    const undeliverableBuyer = await rejectUndeliverableEmail(env, email)
    if (undeliverableBuyer) return undeliverableBuyer
    if (!phone || phone.replace(/\D/g, '').length < 7) return bad('Valid phone is required')
    if (!town) return bad('Town is required')
    if (!items.length) return bad('Cart is empty')

    const lines = items.slice(0, 50).map((item) => {
      const qty = Math.max(1, Math.min(99, Math.floor(Number(item?.qty) || 1)))
      const unit = Math.max(0, Number(item?.price) || 0)
      const lineTotal = Math.round(qty * unit * 100) / 100
      return {
        id: String(item?.id || '').slice(0, 80),
        name: String(item?.name || 'Product').trim().slice(0, 160) || 'Product',
        qty,
        price: unit,
        lineTotal
      }
    })
    const subtotal = Math.round(lines.reduce((s, l) => s + l.lineTotal, 0) * 100) / 100
    const money = (n) =>
      'N$ ' + Number(n || 0).toLocaleString(undefined, { minimumFractionDigits: 0, maximumFractionDigits: 2 })

    const quoteRefRaw = String(body?.quoteRef || '').trim()
    const quoteRef = /^SQ-[A-Z0-9]+$/i.test(quoteRefRaw)
      ? quoteRefRaw.toUpperCase()
      : `SQ-${Date.now().toString(36).toUpperCase()}`
    const salesCopyTo = 'sales@tapnam.com'
    const from = defaultEmailFrom(env)
    const subject = `Quote ${quoteRef} — ${name}`
    const issued = new Date().toLocaleDateString('en-GB', {
      year: 'numeric',
      month: 'long',
      day: 'numeric'
    })
    let validUntilLabel = ''
    const validUntilRaw = body?.validUntil || body?.valid_until
    if (validUntilRaw) {
      const d = new Date(validUntilRaw)
      if (!Number.isNaN(d.getTime())) {
        validUntilLabel = d.toLocaleDateString('en-GB', {
          year: 'numeric',
          month: 'long',
          day: 'numeric'
        })
      }
    }
    if (!validUntilLabel) {
      validUntilLabel = new Date(Date.now() + 14 * 24 * 60 * 60 * 1000).toLocaleDateString('en-GB', {
        year: 'numeric',
        month: 'long',
        day: 'numeric'
      })
    }
    const origin = 'https://tapnam.com'
    const logoUrl = `${origin}/images/tap-na_logo.png`
    const banking = {
      bankName: 'First National Bank FNB',
      accountHolder: 'AUCKMUND INVESTMENT CC',
      accountType: 'GOLD BUSINESS ACCOUNT',
      accountNumber: '64292796992',
      branchCode: '282273',
      swiftCode: 'FIRNNANX'
    }

    const uniqueIds = []
    for (const l of lines) {
      if (l.id && !uniqueIds.includes(l.id)) uniqueIds.push(l.id)
    }
    const imageUrls = []
    for (const id of uniqueIds.slice(0, 6)) {
      let src = ''
      try {
        const product = await loadShopProductOg(env, id)
        const first = Array.isArray(product?.images) ? product.images.find(Boolean) : ''
        src = absolutePublicUrl(origin, first || '') || shopProductFallbackImage(id, origin)
      } catch {
        src = shopProductFallbackImage(id, origin)
      }
      if (src) imageUrls.push(src)
    }
    const imagesHtml = imageUrls.length
      ? `<div style="margin:0 0 16px;line-height:0;">${imageUrls
          .map(
            (src) =>
              `<img src="${escapeHtml(src)}" alt="" width="72" height="72" style="display:inline-block;width:72px;height:72px;object-fit:cover;margin:0 8px 0 0;border:1px solid #eee;vertical-align:top;" />`
          )
          .join('')}</div>`
      : ''

    const rowsHtml = lines
      .map(
        (l) => `
      <tr style="border-bottom:1px solid #eee;">
        <td style="padding:10px 0;">${escapeHtml(l.name)}</td>
        <td style="padding:10px 0;">${l.qty}</td>
        <td style="padding:10px 0;">${escapeHtml(money(l.price))}</td>
        <td style="padding:10px 0;text-align:right;">${escapeHtml(money(l.lineTotal))}</td>
      </tr>`
      )
      .join('')

    const billToAddress = [company, town].filter(Boolean).join(', ') || town
    const buddyAmt = (Math.round(subtotal * 100) / 100).toFixed(2)
    const buddyPayUrl =
      subtotal > 0
        ? `https://payment.buddy.na?business=3227&amount=${encodeURIComponent(buddyAmt)}&reference=${encodeURIComponent(quoteRef)}`
        : ''
    const buddyHtml = buddyPayUrl
      ? `<p style="margin:16px 0 0;font-size:14px;"><a href="${escapeHtml(buddyPayUrl)}" style="color:#0a7;font-weight:700;">Pay with Buddy</a></p>
  <p style="margin:4px 0 0;font-size:12px;color:#666;word-break:break-all;">${escapeHtml(buddyPayUrl)}</p>`
      : ''

    const bankingHtml = `
  <div style="margin:16px 0 0;font-size:13px;line-height:1.6;">
    <div><span style="color:#777;">Bank Name</span> ${escapeHtml(banking.bankName)}</div>
    <div><span style="color:#777;">Account Name</span> ${escapeHtml(banking.accountHolder)}</div>
    <div><span style="color:#777;">Account Type</span> ${escapeHtml(banking.accountType)}</div>
    <div><span style="color:#777;">Account Number</span> ${escapeHtml(banking.accountNumber)}</div>
    <div><span style="color:#777;">Branch Code</span> ${escapeHtml(banking.branchCode)}</div>
    <div><span style="color:#777;">Swift Code</span> ${escapeHtml(banking.swiftCode)}</div>
  </div>`.trim()

    const html = `
<!DOCTYPE html>
<html>
<body style="font-family:Arial,sans-serif;color:#111;line-height:1.5;max-width:560px;margin:0 auto;padding:24px;">
  <div style="text-align:right;margin:0 0 28px;">
    <img src="${escapeHtml(logoUrl)}" alt="tap-na" width="96" style="display:inline-block;max-width:96px;height:auto;margin:0 0 8px;" />
    <div style="font-size:13px;color:#555;line-height:1.45;">
      Auckmund Investment CC<br>
      Erf: 62, Hosea Kutako Drive, Windhoek North<br>
      +264 81 803 1157 | welcome@tapnam.com
    </div>
  </div>
  <h2 style="font-size:18px;margin:0 0 4px;font-weight:700;">Quote ${escapeHtml(quoteRef)}</h2>
  <p style="margin:0 0 4px;color:#555;font-size:13px;">Issued ${escapeHtml(issued)}</p>
  <p style="margin:0 0 16px;color:#555;font-size:13px;">Valid until ${escapeHtml(validUntilLabel)}</p>
  <p style="margin:0 0 4px;"><strong>Bill to</strong></p>
  <p style="margin:0 0 16px;">
    ${escapeHtml(name)}<br>
    ${escapeHtml(email)}<br>
    ${phone ? `${escapeHtml(phone)}<br>` : ''}
    ${escapeHtml(billToAddress)}
  </p>
  ${imagesHtml}
  <table style="width:100%;border-collapse:collapse;margin:0 0 16px;font-size:14px;">
    <thead>
      <tr style="border-bottom:1px solid #ddd;text-align:left;">
        <th style="padding:8px 0;">Item</th>
        <th style="padding:8px 0;">Qty</th>
        <th style="padding:8px 0;">Unit</th>
        <th style="padding:8px 0;text-align:right;">Total</th>
      </tr>
    </thead>
    <tbody>${rowsHtml}</tbody>
  </table>
  <p style="font-size:15px;font-weight:700;margin:0 0 6px;">Quoted total: ${escapeHtml(money(subtotal))}</p>
  <p style="font-size:13px;margin:0 0 16px;">Payment method: eft</p>
  ${bankingHtml}
  ${buddyHtml}
</body>
</html>`.trim()

    const text = [
      'tap-na',
      'Auckmund Investment CC',
      'Erf: 62, Hosea Kutako Drive, Windhoek North',
      '+264 81 803 1157 | welcome@tapnam.com',
      '',
      `Quote ${quoteRef}`,
      `Issued ${issued}`,
      `Valid until ${validUntilLabel}`,
      '',
      'Bill to',
      name,
      email,
      phone,
      billToAddress,
      '',
      ...lines.map((l) => `${l.name} × ${l.qty} @ ${money(l.price)} = ${money(l.lineTotal)}`),
      '',
      `Quoted total: ${money(subtotal)}`,
      'Payment method: eft',
      '',
      `Bank Name ${banking.bankName}`,
      `Account Name ${banking.accountHolder}`,
      `Account Type ${banking.accountType}`,
      `Account Number ${banking.accountNumber}`,
      `Branch Code ${banking.branchCode}`,
      `Swift Code ${banking.swiftCode}`,
      ...(buddyPayUrl ? ['', `Pay with Buddy: ${buddyPayUrl}`] : [])
    ]
      .filter((line, i, arr) => line !== '' || arr[i - 1] !== '')
      .join('\n')

    const pdfLines = [
      'Auckmund Investment CC',
      'Erf: 62, Hosea Kutako Drive, Windhoek North',
      '+264 81 803 1157 | welcome@tapnam.com',
      '',
      `Quote ${quoteRef}`,
      `Issued ${issued}`,
      `Valid until ${validUntilLabel}`,
      '',
      'Bill to',
      name,
      email,
      phone,
      billToAddress,
      '',
      'Item / Qty / Unit / Total',
      ...lines.map((l) => `${l.name}  ${l.qty}  ${money(l.price)}  ${money(l.lineTotal)}`),
      '',
      `Quoted total: ${money(subtotal)}`,
      'Payment method: eft',
      '',
      `Bank Name ${banking.bankName}`,
      `Account Name ${banking.accountHolder}`,
      `Account Type ${banking.accountType}`,
      `Account Number ${banking.accountNumber}`,
      `Branch Code ${banking.branchCode}`,
      `Swift Code ${banking.swiftCode}`,
      ...(buddyPayUrl ? ['', `Pay with Buddy: ${buddyPayUrl}`] : [])
    ].filter(Boolean)
    const clientPdf = body?.pdf || body?.pdfAttachment || null
    const clientPdfContent = String(clientPdf?.content || '').replace(/\s+/g, '')
    const clientPdfName = String(clientPdf?.filename || `${quoteRef}.pdf`)
      .trim()
      .slice(0, 120)
      .replace(/[^\w.\-]+/g, '_')
    const pdfAttachment =
      clientPdfContent.length > 100
        ? {
            filename: clientPdfName.endsWith('.pdf') ? clientPdfName : `${quoteRef}.pdf`,
            content: clientPdfContent,
            type: 'application/pdf',
            contentType: 'application/pdf'
          }
        : {
            filename: `${quoteRef}.pdf`,
            content: buildSimplePdfBase64(`Quote ${quoteRef}`, pdfLines),
            type: 'application/pdf',
            contentType: 'application/pdf'
          }

    const recipients = [email, salesCopyTo].filter((v, i, arr) => arr.indexOf(v) === i)

    // Persist into sales_quotes with the same shape as Sales quotes (product ids, lines, etc.)
    const salesLines = []
    for (const l of lines) {
      const productId = (await resolveShopLineProductId(env, l)) || ''
      salesLines.push({
        productId,
        productName: l.name,
        quantity: l.qty,
        unitPrice: l.price,
        amount: l.lineTotal
      })
    }
    const primary = salesLines[0] || {
      productId: '',
      productName: 'Shop order',
      quantity: 1,
      unitPrice: subtotal,
      amount: subtotal
    }
    const productNameSummary =
      salesLines.length === 1
        ? primary.productName
        : salesLines.map((l) => `${l.productName} × ${l.quantity}`).join(', ')
    const qtySummary = salesLines.reduce((s, l) => s + (Number(l.quantity) || 0), 0) || 1
    let validUntilIso = null
    if (validUntilRaw) {
      const d = new Date(validUntilRaw)
      if (!Number.isNaN(d.getTime())) validUntilIso = d.toISOString()
    }
    if (!validUntilIso) {
      // Match Sales quote form default (~30 days)
      validUntilIso = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString()
    }
    const noteParts = [
      '[Shop checkout]',
      company ? `Company: ${company}` : '',
      town ? `Town: ${town}` : '',
      phone ? `Phone: ${phone}` : '',
      note || ''
    ].filter(Boolean)
    const quoteId = `quote-shop-${quoteRef}`
    const existingShopQuotes = await sb(
      env,
      'sales_quotes?quote_number=eq.' +
        encodeURIComponent(quoteRef) +
        '&select=id,created_at,agent_id,status,sale_id&limit=1'
    )
    const existingShop = existingShopQuotes?.[0] || null
    const headerProductId = salesLines.find((l) => l.productId)?.productId || null
    const salesQuoteRow = {
      id: existingShop?.id || quoteId,
      quote_number: quoteRef,
      agent_id: existingShop?.agent_id || null,
      customer_name: name,
      customer_phone: phone,
      customer_email: email,
      customer_address: [company, town].filter(Boolean).join(', ') || town,
      product_id: headerProductId,
      product_name: productNameSummary.slice(0, 500),
      quantity: Math.max(1, qtySummary),
      unit_price: salesLines.length === 1 ? primary.unitPrice : 0,
      amount: subtotal,
      status: existingShop?.status === 'converted' ? 'converted' : 'sent',
      valid_until: validUntilIso,
      notes: noteParts.join('\n').slice(0, 4000),
      sale_id: existingShop?.sale_id || '',
      email_status: 'pending',
      emailed_at: null,
      lines: salesLines,
      updated_at: new Date().toISOString(),
      created_at: existingShop?.created_at || new Date().toISOString()
    }
    try {
      await upsertSalesRow(env, 'sales_quotes', salesQuoteRow)
      await writeSalesChangeLog(env, {
        staff: { id: 'shop', name: 'Shop checkout', email: email, role: 'system' },
        action: existingShop ? 'update' : 'create',
        entityType: 'quote',
        entityId: salesQuoteRow.id,
        entityLabel: quoteRef,
        summary: `${existingShop ? 'Updated' : 'Created'} shop quote: ${quoteRef} — ${name}`,
        before: existingShop,
        after: salesQuoteRow
      })
    } catch (err) {
      await logAppError(env, {
        source: 'shop_quote_persist',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'sales_quotes', quoteRef }
      })
    }

    let provisionedTeam = null
    try {
      provisionedTeam = await provisionTeamFromShopQuote(env, {
        name,
        company,
        email,
        quoteRef,
        lines
      })
    } catch (err) {
      await logAppError(env, {
        source: 'shop_team_provision',
        message: err?.message || String(err),
        stack: err?.stack || '',
        path: pathname,
        method,
        context: { kind: 'team_from_quote', quoteRef }
      })
    }
    try {
      const sent = await sendCloudflareEmail(env, {
        from,
        to: recipients,
        replyTo: email,
        subject,
        html,
        text,
        attachments: [pdfAttachment]
      })
      try {
        await upsertSalesRow(env, 'sales_quotes', {
          ...salesQuoteRow,
          email_status: 'sent',
          emailed_at: new Date().toISOString(),
          updated_at: new Date().toISOString()
        })
      } catch {
        /* best-effort email status */
      }
      return json({
        ok: true,
        id: sent.id || '',
        quoteRef,
        quoteId: salesQuoteRow.id,
        // Client-facing only — sales@ is also notified but not shown in the UI
        to: [email],
        email,
        provider: sent.provider,
        pdfAttached: true,
        team: provisionedTeam
          ? {
              id: provisionedTeam.teamId,
              packageCeiling: provisionedTeam.packageCeiling,
              businessQty: provisionedTeam.businessQty,
              executiveQty: provisionedTeam.executiveQty
            }
          : null
      })
    } catch (err) {
      if (!err?._logged) {
        await logAppError(env, {
          source: 'email',
          message: err?.message || 'Email send failed',
          stack: err?.stack || '',
          path: pathname,
          method,
          status: err?.status || 502,
          context: { kind: 'quote_email' },
          actor: null
        })
      }
      return bad(err?.message || 'Email send failed', err?.status || 502)
    }
  }

  if (pathname === '/api/shop/support' && method === 'POST') {
    const body = await readJson(request)
    const name = String(body?.name || '').trim().slice(0, 120)
    const email = String(body?.email || '').trim().toLowerCase().slice(0, 160)
    const phone = String(body?.phone || '').trim().slice(0, 40)
    const subjectIn = String(body?.subject || '').trim().slice(0, 160)
    const message = String(body?.message || '').trim().slice(0, 4000)

    if (!name) return bad('Name is required')
    if (!email || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return bad('Valid email is required')
    if (message.length < 10) return bad('Message is required')

    const companyTo = 'welcome@tapnam.com'
    const from = defaultEmailFrom(env)
    const subject = subjectIn
      ? `Support: ${subjectIn} — ${name}`
      : `Support message from ${name}`

    const html = `
<!DOCTYPE html>
<html>
<body style="font-family:Arial,sans-serif;color:#111;line-height:1.5;max-width:560px;margin:0 auto;padding:24px;">
  <h1 style="font-size:20px;margin:0 0 4px;">tap-na support</h1>
  <p style="margin:0 0 20px;color:#555;font-size:13px;">Submitted from the online shop support form</p>
  <p style="margin:0 0 4px;"><strong>From</strong></p>
  <p style="margin:0 0 16px;">
    ${escapeHtml(name)}<br>
    ${escapeHtml(email)}
    ${phone ? `<br>${escapeHtml(phone)}` : ''}
  </p>
  ${subjectIn ? `<p style="margin:0 0 8px;"><strong>Subject:</strong> ${escapeHtml(subjectIn)}</p>` : ''}
  <p style="margin:0 0 4px;"><strong>Message</strong></p>
  <p style="margin:0;white-space:pre-wrap;">${escapeHtml(message)}</p>
</body>
</html>`.trim()

    const text = [
      'tap-na support form',
      '',
      `Name: ${name}`,
      `Email: ${email}`,
      phone ? `Phone: ${phone}` : '',
      subjectIn ? `Subject: ${subjectIn}` : '',
      '',
      message
    ]
      .filter(Boolean)
      .join('\n')

    try {
      const sent = await sendCloudflareEmail(env, {
        from,
        to: [companyTo],
        replyTo: email,
        subject,
        html,
        text
      })
      return json({
        ok: true,
        id: sent.id || '',
        provider: sent.provider
      })
    } catch (err) {
      if (!err?._logged) {
        await logAppError(env, {
          source: 'email',
          message: err?.message || 'Support email send failed',
          stack: err?.stack || '',
          path: pathname,
          method,
          status: err?.status || 502,
          context: { kind: 'support_email' },
          actor: null
        })
      }
      return bad(err?.message || 'Email send failed', err?.status || 502)
    }
  }

  if (pathname === '/api/email/send' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    if (gate.error) return gate.error

    const body = await request.json().catch(() => null)
    const toRaw = body?.to
    const toList = Array.isArray(toRaw)
      ? toRaw.map((x) => String(x || '').trim()).filter(Boolean)
      : String(toRaw || '')
          .split(',')
          .map((x) => x.trim())
          .filter(Boolean)
    const subject = String(body?.subject || '').trim()
    const html = String(body?.html || '')
    const text = String(body?.text || '')
    const fromDefault = defaultEmailFrom(env)
    let from = String(body?.from || fromDefault).trim() || fromDefault
    // Invoices/quotes/staff mail always use apex; mail.tapnam.com is alerts-only
    if (/@mail\.tapnam\.com\b/i.test(from)) from = fromDefault
    const replyTo =
      String(body?.replyTo || body?.reply_to || '').trim() || defaultEmailReplyTo(env)

    if (!toList.length) return bad('to is required')
    if (!subject) return bad('subject is required')
    if (!html && !text) return bad('html or text is required')

    try {
      const sent = await sendCloudflareEmail(env, {
        from,
        to: toList,
        subject,
        html,
        text,
        replyTo,
        attachments: Array.isArray(body?.attachments) ? body.attachments : []
      })
      return json({
        ok: true,
        id: sent.id || '',
        emailId: sent.id || '',
        to: toList,
        provider: sent.provider,
        delivered: sent.delivered || [],
        queued: sent.queued || []
      })
    } catch (err) {
      if (!err?._logged) {
        await logAppError(env, {
          source: 'email',
          message: err?.message || 'Email send failed',
          stack: err?.stack || '',
          path: pathname,
          method,
          status: err?.status || 502,
          context: { kind: 'email_send' },
          actor: typeof gate !== 'undefined' ? gate.staff : null
        })
      }
      return bad(err?.message || 'Email send failed', err?.status || 502)
    }
  }

  if (pathname === '/api/email/test' && method === 'POST') {
    const gate = await requireStaff(env, request, { roles: ['admin', 'manager', 'sales'] })
    // Allow unauthenticated test only when explicitly enabled via secret flag — skip; staff preferred
    // For deploy verification, also allow with matching internal test key
    const body = await readJson(request)
    const testKey = String(body?.testKey || '').trim()
    const expectedKey = String(env.EMAIL_TEST_KEY || '').trim()
    const allowed = !gate.error || (testKey && expectedKey && testKey === expectedKey)
    if (!allowed) return gate.error || bad('Unauthorized', 401)

    const to = String(body?.to || 'welcome@tapnam.com').trim().toLowerCase()
    const kind = String(body?.kind || 'ping').trim().toLowerCase()
    try {
      let sent
      if (kind === 'welcome') {
        sent = await sendWelcomeEmail(env, { email: to, name: 'Auckmund', cardType: 'personal' })
      } else if (kind === 'login') {
        sent = await sendLoginAlertEmail(env, { email: to, name: 'Auckmund' })
      } else {
        sent = await sendCloudflareEmail(env, {
          to,
          subject: 'tap-na Cloudflare email test',
          html: transactionalShell({
            title: 'Email test OK',
            intro: 'Cloudflare Email Sending is working for tapnam.com.',
            bodyHtml: '<p style="margin:0;">Sent from the tap-na Worker.</p>',
            footerNote: new Date().toISOString()
          }),
          text: `tap-na Cloudflare email test\n\nCloudflare Email Sending is working.\n${new Date().toISOString()}`
        })
      }
      return json({ ok: true, to, kind, id: sent.id || '', provider: sent.provider, raw: sent.raw || null })
    } catch (err) {
      return bad(err?.message || 'Email test failed', err?.status || 502)
    }
  }

  return bad('Not found', 404)
}

async function serveStatic(request, env) {
  const url = new URL(request.url)
  const path = url.pathname

  // Look up assets without cache-bust query params
  const assetUrl = new URL(request.url)
  assetUrl.search = ''
  const assetRequest =
    assetUrl.href === request.url ? request : new Request(assetUrl.toString(), request)
  const res = await env.ASSETS.fetch(assetRequest)
  const contentType = res.headers.get('Content-Type') || ''
  const isHtml = contentType.includes('text/html')

  // Vite hashed bundles must never fall back to index.html — that breaks dynamic imports
  // after deploys when an old tab requests a removed chunk.
  if (path.startsWith('/assets/')) {
    if (!res.ok || isHtml) {
      return new Response('Not found', {
        status: 404,
        headers: {
          'Content-Type': 'text/plain; charset=utf-8',
          'Cache-Control': 'no-store',
          'CDN-Cache-Control': 'no-store'
        }
      })
    }
    const headers = new Headers(res.headers)
    headers.set('Cache-Control', 'public, max-age=31536000, immutable')
    headers.set('CDN-Cache-Control', 'public, max-age=31536000, immutable')
    return new Response(res.body, { status: res.status, statusText: res.statusText, headers })
  }

  // Keep the HTML shell fresh so clients pick up new chunk hashes after deploy
  if (isHtml || path === '/' || path === '/index.html') {
    const headers = new Headers(res.headers)
    headers.set('Cache-Control', 'public, max-age=0, must-revalidate')
    headers.set('CDN-Cache-Control', 'no-store')
    return new Response(res.body, { status: res.status, statusText: res.statusText, headers })
  }

  return res
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url)

    // Canonicalize www / legacy hosts → tapnam.com
    const host = url.hostname.toLowerCase()
    if (host === 'www.tapnam.com' || host === 'www.redirct.link' || host === 'redirct.link') {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'tapnam.com'
      return Response.redirect(next.toString(), 301)
    }

    // Staff app UI lives on admin.tapnam.com — but /admin/login stays on apex so
    // card owners can use the same login form; only confirmed staff are sent to admin.
    const path = url.pathname
    if (path === '/admin/login') {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'tapnam.com'
      next.pathname = '/login'
      if (!next.searchParams.get('next')) next.searchParams.set('next', '/admin')
      return Response.redirect(next.toString(), 302)
    }
    if (path === '/admin' || path.startsWith('/admin/')) {
      const next = new URL(request.url)
      next.protocol = 'https:'
      next.hostname = 'admin.tapnam.com'
      return Response.redirect(next.toString(), 302)
    }

    if (path === '/.well-known/assetlinks.json') {
      return Response.json([
        {
          relation: ['delegate_permission/common.handle_all_urls'],
          target: {
            namespace: 'android_app',
            package_name: 'com.tapna.app',
            sha256_cert_fingerprints: [
              '8D:6C:90:C1:21:C0:3B:74:D9:EB:11:F0:50:67:65:04:27:F2:47:1E:E6:4E:07:8B:95:DB:5A:99:D0:B5:6B:0E'
            ]
          }
        }
      ])
    }
    if (path === '/.well-known/apple-app-site-association') {
      return Response.json({
        applinks: {
          apps: [],
          details: [
            {
              appID: 'TEAMID.com.tapna.app',
              paths: ['/c/*']
            }
          ]
        }
      })
    }

    if (path === '/privacy' || path === '/terms' || path === '/delete-account') {
      const kind = path === '/terms' ? 'terms' : path === '/delete-account' ? 'delete' : 'privacy'
      return new Response(legalPageHtml(kind), {
        status: 200,
        headers: {
          'Content-Type': 'text/html; charset=utf-8',
          'Cache-Control': 'public, max-age=300'
        }
      })
    }

    if (url.pathname.startsWith('/api/')) {
      try {
        return await handleApi(request, env, url, ctx)
      } catch (err) {
        if (!err?._logged) {
          await logAppError(env, {
            source: 'api',
            message: err?.message || 'Server error',
            stack: err?.stack || '',
            path: url.pathname,
            method: request.method,
            status: 500,
            context: { supabasePath: err?.supabasePath || '' }
          })
        }
        return json({ ok: false, error: err.message || 'Server error' }, 500)
      }
    }

    const profileManifestMatch = url.pathname.match(/^\/c\/([^/]+)\/manifest\.webmanifest$/)
    if (
      profileManifestMatch &&
      request.method === 'GET' &&
      env.SUPABASE_URL &&
      env.SUPABASE_SERVICE_ROLE_KEY
    ) {
      const slug = decodeURIComponent(profileManifestMatch[1])
      try {
        const cards = await sb(
          env,
          `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=profile_id,kind,status`
        )
        const card = cards?.[0]
        if (!card?.profile_id || String(card.status || '').toLowerCase() === 'disabled') {
          return new Response('Not found', { status: 404 })
        }
        const profiles = await sb(
          env,
          `profiles?id=eq.${encodeURIComponent(card.profile_id)}&select=name,title,company,avatar,disabled,card_type`
        )
        const profile = profiles?.[0]
        if (!profile || profile.disabled || profile.card_type === 'table') {
          return new Response('Not found', { status: 404 })
        }
        const companyName = String(profile.company || '').trim()
        const personName = String(profile.name || '').trim()
        const displayName = companyName || personName || 'Contact'
        const shortName = (companyName || personName || 'Contact').slice(0, 16)
        const startUrl = `/c/${encodeURIComponent(slug)}`
        let iconUrl = absolutePublicUrl(url.origin, profile.avatar)
        if (!iconUrl || iconUrl.startsWith('data:')) {
          iconUrl = absolutePublicUrl(url.origin, '/personal.jpeg')
        }
        const iconType = /\.jpe?g(\?|$)/i.test(iconUrl)
          ? 'image/jpeg'
          : /\.webp(\?|$)/i.test(iconUrl)
            ? 'image/webp'
            : /\.svg(\?|$)/i.test(iconUrl)
              ? 'image/svg+xml'
              : 'image/png'
        const manifest = {
          id: startUrl,
          name: displayName,
          short_name: shortName,
          description:
            [profile.title, profile.company].filter(Boolean).join(' · ') ||
            `${displayName} on tap-na`,
          start_url: startUrl,
          scope: startUrl,
          display: 'standalone',
          background_color: '#121212',
          theme_color: effectiveTheme(profile).accent || '#121212',
          icons: [
            { src: iconUrl, sizes: '192x192', type: iconType, purpose: 'any' },
            { src: iconUrl, sizes: '512x512', type: iconType, purpose: 'any' }
          ]
        }
        return new Response(JSON.stringify(manifest), {
          status: 200,
          headers: {
            'Content-Type': 'application/manifest+json; charset=utf-8',
            'Cache-Control': 'public, max-age=300',
            ...CORS_HEADERS
          }
        })
      } catch {
        return new Response('Not found', { status: 404 })
      }
    }

    const productTap = url.pathname.match(/^\/product\/([^/]+)\/?$/)
    if (
      productTap &&
      request.method === 'GET' &&
      isCrawler(request.headers.get('User-Agent') || '') &&
      env.SUPABASE_URL &&
      env.SUPABASE_SERVICE_ROLE_KEY
    ) {
      const productId = decodeURIComponent(productTap[1])
      try {
        const product = await loadShopProductOg(env, productId)
        const shareUrl = `${url.origin}/product/${encodeURIComponent(productId)}`
        const title = product?.name
          ? `${product.name} — tap-na`
          : 'tap-na NFC card'
        const price =
          product && Number(product.price) > 0
            ? `N$ ${Number(product.price).toLocaleString(undefined, {
                maximumFractionDigits: 2
              })}`
            : ''
        const descBits = [
          product?.label || '',
          price,
          String(product?.desc || '')
            .replace(/\s+/g, ' ')
            .trim()
            .slice(0, 140)
        ].filter(Boolean)
        const description =
          descBits.join(' · ') ||
          'NFC Connect business card on tap-na. Once-off purchase. Free delivery in Windhoek.'
        const image =
          absolutePublicUrl(url.origin, product?.image || product?.images?.[0] || '') ||
          shopProductFallbackImage(productId, url.origin)

        return new Response(
          ogHtml({
            title,
            description,
            url: shareUrl,
            image,
            type: 'product',
            imageAlt: product?.name || 'tap-na NFC card',
            imageWidth: '1200',
            imageHeight: '1600'
          }),
          {
            status: 200,
            headers: {
              'Content-Type': 'text/html; charset=utf-8',
              'Cache-Control': 'public, max-age=300'
            }
          }
        )
      } catch (err) {
        if (!err?._logged) {
          await logAppError(env, {
            source: 'og',
            message: err?.message || String(err),
            stack: err?.stack || '',
            path: url.pathname,
            method: 'GET',
            context: { kind: 'product_crawler_og', productId }
          })
        }
        /* fall through to SPA */
      }
    }

    const tap = url.pathname.match(/^\/c\/([^/]+)\/?$/)
    if (tap && request.method === 'GET' && env.SUPABASE_URL && env.SUPABASE_SERVICE_ROLE_KEY) {
      const slug = decodeURIComponent(tap[1])
      const ua = request.headers.get('User-Agent') || ''
      try {
        const aliasRows = await sb(
          env,
          `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=slug,redirect_slug`
        )
        const redirectSlug = cardRedirectSlug(aliasRows?.[0], slug)
        if (redirectSlug) {
          const next = new URL(request.url)
          next.hostname = 'tapnam.com'
          next.protocol = 'https:'
          next.pathname = `/c/${encodeURIComponent(redirectSlug)}`
          return Response.redirect(next.toString(), 302)
        }
      } catch {
        /* fall through */
      }

      // Social crawlers get Open Graph HTML with the profile photo (WhatsApp, etc.)
      if (isCrawler(ua)) {
        try {
          const cards = await sb(env, `cards?slug=eq.${encodeURIComponent(slug)}&deleted=eq.false&select=*`)
          const card = cards?.[0]
          let profile = null
          if (card?.profile_id) {
            const profiles = await sb(
              env,
              `profiles?id=eq.${encodeURIComponent(card.profile_id)}&select=*`
            )
            profile = profiles?.[0] || null
          }
          const shareUrl = cardPageUrl(slug, card?.kind || profile?.card_type, url.origin)
          const title = profile
            ? profile.card_type === 'table'
              ? profile.company || profile.name || 'tap-na venue'
              : profile.name || 'Digital business card'
            : 'tap-na card'
          const description = profile
            ? [profile.title, profile.company, profile.card_type === 'table' ? 'Venue on tap-na' : 'Digital business card on tap-na']
                .filter(Boolean)
                .join(' · ')
            : 'Open this NFC / QR card on tap-na'
          const imageVersion = profile?.updated_at
            ? `?v=${encodeURIComponent(profile.updated_at)}`
            : ''
          const image = `${url.origin}/api/og/${encodeURIComponent(slug)}.jpg${imageVersion}`
          return new Response(
            ogHtml({
              title,
              description,
              url: shareUrl,
              image,
              type: 'profile',
              imageAlt: `${title} profile picture`,
              imageWidth: '400',
              imageHeight: '400'
            }),
            {
              status: 200,
              headers: {
                'Content-Type': 'text/html; charset=utf-8',
                'Cache-Control': 'public, max-age=300'
              }
            }
          )
        } catch (err) {
          if (!err?._logged) {
            await logAppError(env, {
              source: 'og',
              message: err?.message || String(err),
              stack: err?.stack || '',
              path: url.pathname,
              method: 'GET',
              context: { kind: 'crawler_og' }
            })
          }
          /* fall through to SPA */
        }
      }

      try {
        const via = String(url.searchParams.get('via') || '').toLowerCase()
        const channel = via === 'qr' ? 'qr' : 'nfc'
        await recordCardActivity(env, request, { slug, channel, action: 'open' })
      } catch (err) {
        if (!err?._logged) {
          await logAppError(env, {
            source: 'card_open',
            message: err?.message || String(err),
            stack: err?.stack || '',
            path: url.pathname,
            method: 'GET',
            context: { kind: 'record_card_activity', slug }
          })
        }
      }
    }

    if (env.ASSETS) return serveStatic(request, env)
    return new Response('tap-na worker online', { status: 200 })
  }
}
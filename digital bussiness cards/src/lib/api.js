/**
 * tap-na API client — talks to the Worker backend on tapnam.com.
 * Same-origin in production; falls back to https://tapnam.com in local dev.
 * All calls fail soft so the app keeps working offline (localStorage fallback).
 */

import { getStaffAccessToken } from './staffAuth'
import { apiBaseUrl } from './hosts'

const TOKEN_KEY = 'tapna.apiToken'

export const API_BASE = apiBaseUrl()

export function getApiToken() {
  try {
    return localStorage.getItem(TOKEN_KEY) || ''
  } catch {
    return ''
  }
}

export function setApiToken(token) {
  try {
    if (token) localStorage.setItem(TOKEN_KEY, token)
    else localStorage.removeItem(TOKEN_KEY)
  } catch {
    /* ignore */
  }
}

function authTokenFor(path) {
  const staffPaths =
    path.startsWith('/api/staff') ||
    path.startsWith('/api/admin') ||
    path.startsWith('/api/sales/') ||
    path === '/api/cards/provision' ||
    path === '/api/cards/bulk-delete' ||
    path === '/api/email/send' ||
    /\/api\/cards\/[^/]+\/unlink$/.test(path) ||
    (path.startsWith('/api/cards/') && !path.includes('/open') && !path.includes('/event') && !path.includes('/claim'))
  if (staffPaths) {
    const staff = getStaffAccessToken()
    if (staff) return staff
  }
  return getApiToken()
}

function shouldReportClientError(path) {
  // Log every API failure path except error sinks (avoid recursion).
  if (!path) return false
  if (path.startsWith('/api/admin/errors') || path.startsWith('/api/client-errors')) return false
  return path.startsWith('/api/')
}

function fireClientErrorReport({ path, method, status, message, stack, context }) {
  try {
    const headers = { 'Content-Type': 'application/json' }
    // Profile tokens are not staff sessions. Sending one to /api/admin/errors
    // returns 401 and hides the original failure. The public sink accepts both.
    fetch(`${API_BASE}/api/client-errors`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        source: 'client',
        message: String(message || 'Client request failed').slice(0, 4000),
        stack: String(stack || '').slice(0, 8000),
        path: String(path || ''),
        method: String(method || ''),
        status: status == null ? null : Number(status) || null,
        context: context && typeof context === 'object' ? context : {}
      })
    }).catch(() => {})
  } catch {
    /* ignore */
  }
}

async function request(path, { method = 'GET', body, timeoutMs = 8000 } = {}) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), timeoutMs)
  try {
    const headers = { 'Content-Type': 'application/json' }
    const token = authTokenFor(path)
    if (token) headers.Authorization = `Bearer ${token}`
    const res = await fetch(`${API_BASE}${path}`, {
      method,
      headers,
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal: controller.signal
    })
    const data = await res.json().catch(() => null)
    if (!res.ok) {
      const skipExpected =
        (res.status === 401 || res.status === 403 || res.status === 404) &&
        (path.startsWith('/api/staff/login') ||
          path.startsWith('/api/auth/login') ||
          path.startsWith('/api/cards/') && path.includes('/claim'))
      if (shouldReportClientError(path) && !skipExpected && res.status >= 400) {
        fireClientErrorReport({
          path,
          method,
          status: res.status,
          message: data?.error || `HTTP ${res.status}`,
          context: { kind: 'api_http_error' }
        })
      }
      return { ok: false, status: res.status, error: data?.error || `HTTP ${res.status}`, data }
    }
    return { ok: true, status: res.status, data }
  } catch (err) {
    if (shouldReportClientError(path)) {
      fireClientErrorReport({
        path,
        method,
        status: 0,
        message: err?.message || 'Network error',
        stack: err?.stack || '',
        context: { kind: 'api_network_error' }
      })
    }
    return { ok: false, status: 0, error: err?.message || 'Network error' }
  } finally {
    clearTimeout(timer)
  }
}

// ---- Cards ----

/** Resolve a card slug: returns { card, profile, destination } or null */
export async function apiResolveCard(slug) {
  const res = await request(`/api/cards/${encodeURIComponent(slug)}`)
  return res.ok ? res.data : null
}

/** Resolve an app share slug to the same card/profile shape used by /c/:serial. */
export async function apiResolveAppProfile(slug) {
  const res = await request(`/api/app/profiles/${encodeURIComponent(slug)}`)
  return res.ok ? res.data : null
}

/** Log an open (tap/scan) for analytics */
export function apiLogCardOpen(slug, via = '') {
  return request(`/api/cards/${encodeURIComponent(slug)}/open`, {
    method: 'POST',
    body: { via }
  })
}

/** Log a click / share / other profile event */
export function apiLogCardEvent(slug, action, via = '', extra = {}) {
  const body = { action, via }
  if (extra.sessionKey) body.sessionKey = String(extra.sessionKey)
  if (extra.dwellMs != null && Number.isFinite(Number(extra.dwellMs))) {
    body.dwellMs = Math.max(0, Math.round(Number(extra.dwellMs)))
  }
  if (extra.reason) body.reason = String(extra.reason).slice(0, 200)
  return request(`/api/cards/${encodeURIComponent(slug)}/event`, {
    method: 'POST',
    body
  })
}

/** Cross-profile events feed + journeys for admin Events panel */
export function apiAdminEvents({
  days = 30,
  range = '',
  from = '',
  to = '',
  limit = 80
} = {}) {
  const q = new URLSearchParams()
  if (range === 'all' || range === 'custom') q.set('range', range)
  else if (days) q.set('days', String(days))
  if (from) q.set('from', String(from))
  if (to) q.set('to', String(to))
  if (limit) q.set('limit', String(limit))
  const qs = q.toString()
  return request(`/api/admin/events${qs ? `?${qs}` : ''}`, { timeoutMs: 45000 })
}

/** Product usage: button clicks, catalogs, meetings, vehicle finance */
export function apiAdminUsage({
  days = 30,
  range = '',
  from = '',
  to = ''
} = {}) {
  const q = new URLSearchParams()
  if (range === 'all' || range === 'custom') q.set('range', range)
  else if (days) q.set('days', String(days))
  if (from) q.set('from', String(from))
  if (to) q.set('to', String(to))
  const qs = q.toString()
  return request(`/api/admin/usage${qs ? `?${qs}` : ''}`, { timeoutMs: 45000 })
}

/** Link a card to a profile */
export function apiClaimCard(slug, { profileId, kind } = {}) {
  return request(`/api/cards/${encodeURIComponent(slug)}/claim`, {
    method: 'POST',
    body: { profileId, kind }
  })
}

/** Unlink a card from its profile (admin) */
export function apiUnlinkCard(slug) {
  return request(`/api/cards/${encodeURIComponent(slug)}/unlink`, { method: 'POST' })
}

/** Soft-delete a card (admin) */
export function apiDeleteCard(slug) {
  return request(`/api/cards/${encodeURIComponent(slug)}`, { method: 'DELETE' })
}

/** Restore a soft-deleted card (admin) */
export function apiRestoreCard(slug) {
  return request(`/api/cards/${encodeURIComponent(slug)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

/** Bulk-delete cards by slug (admin) */
export function apiBulkDeleteCards(slugs = []) {
  return request('/api/cards/bulk-delete', {
    method: 'POST',
    body: { slugs: Array.isArray(slugs) ? slugs : [] },
    timeoutMs: 120000
  })
}

/** Change a card's kind (admin) */
export function apiUpdateCardKind(slug, kind, { personalType, industry } = {}) {
  const body = { kind }
  if (personalType) body.personalType = personalType
  if (industry !== undefined) body.industry = industry
  return request(`/api/cards/${encodeURIComponent(slug)}`, {
    method: 'PATCH',
    body
  })
}

export function apiUpdateCardIndustry(slug, industry) {
  return request(`/api/cards/${encodeURIComponent(slug)}`, {
    method: 'PATCH',
    body: { industry: industry || '' }
  })
}

/** Update provisional contact details encoded in the CardTap QR vCard */
export function apiUpdateCardContact(slug, contact = {}) {
  return request(`/api/cards/${encodeURIComponent(slug)}`, {
    method: 'PATCH',
    body: {
      contactName: String(contact.name ?? contact.contactName ?? '').trim(),
      contactCompany: String(contact.company ?? contact.contactCompany ?? '').trim(),
      contactPhone: String(contact.phone ?? contact.contactPhone ?? '').trim(),
      contactWorkCell: String(contact.workCell ?? contact.contactWorkCell ?? '').trim(),
      contactEmail: String(contact.email ?? contact.contactEmail ?? '').trim(),
      contactTitle: String(contact.title ?? contact.contactTitle ?? '').trim()
    }
  })
}

/** Provision a batch of blank cards (admin). Optional `name` or `batchId` places them in a folder.
 * When `includeVcard` is true, `contacts` must have exactly `count` rows (name required each).
 */
export function apiProvisionCards({
  count = 1,
  kind = 'table',
  productId = '',
  personalType = '',
  industry = '',
  name = '',
  batchId = '',
  includeVcard = false,
  contacts = null
} = {}) {
  const body = { count, kind, productId, personalType, industry }
  const existingBatchId = String(batchId || '').trim()
  const batchName = String(name || '').trim()
  if (existingBatchId) body.batchId = existingBatchId
  else if (batchName) body.name = batchName
  if (includeVcard) {
    body.includeVcard = true
    body.contacts = Array.isArray(contacts) ? contacts : []
  }
  return request('/api/cards/provision', {
    method: 'POST',
    body
  })
}

/** Create an empty named slug folder / batch */
export function apiCreateCardBatch({ name = '', kind = 'table', personalType = '' } = {}) {
  return request('/api/admin/card-batches', {
    method: 'POST',
    body: {
      name: String(name || '').trim(),
      kind,
      personalType
    }
  })
}

/** Move card IDs into a folder (`batchId`) or ungroup (`batchId: null` / `''`) */
export function apiMoveCardsToBatch(slugs, batchId = null) {
  return request('/api/admin/cards/move-batch', {
    method: 'POST',
    body: {
      slugs: Array.isArray(slugs) ? slugs : [],
      batchId: batchId == null || batchId === '' ? null : String(batchId)
    }
  })
}

/** Rename a named slug batch / folder */
export function apiRenameCardBatch(id, name) {
  return request(`/api/admin/card-batches/${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: { name: String(name || '').trim() }
  })
}

// ---- Auth / profile ----

export async function apiSignup(payload) {
  const res = await request('/api/auth/signup', { method: 'POST', body: payload })
  if (res.ok && res.data?.token) setApiToken(res.data.token)
  return res
}

export async function apiLogin(payload) {
  const res = await request('/api/auth/login', { method: 'POST', body: payload })
  if (res.ok && res.data?.token) setApiToken(res.data.token)
  return res
}

export function apiForgotPassword(payload) {
  return request('/api/auth/forgot-password', { method: 'POST', body: payload })
}

export function apiGetMe() {
  return request('/api/me')
}

/**
 * Ensure we have a live API session token. If the token is missing/stale but the
 * user has stored login credentials (email/phone + passwordHash), silently
 * re-authenticate so authenticated calls (uploads, profile save) keep working.
 * Pass `{ force: true }` after a 401 to clear a stale token and re-login.
 * Returns true when a usable token is available afterwards.
 */
export async function ensureApiSession({ force = false } = {}) {
  if (force) setApiToken('')
  if (!force && getApiToken()) return true
  let profile
  try {
    const mod = await import('./profileStore')
    profile = mod.loadProfile()
  } catch {
    return false
  }
  const identifier = profile?.loginEmail || profile?.email || profile?.loginPhone || profile?.phone
  const passwordHash = profile?.passwordHash
  if (!identifier || !passwordHash) return false
  const res = await apiLogin({ identifier, passwordHash })
  return !!(res.ok && getApiToken())
}

// ---- Shop / sales products (Supabase via Worker) ----

/** Public shop catalog from sales_products */
export function apiShopProducts() {
  return request('/api/shop/products', { timeoutMs: 10000 })
}

/** Staff catalog (includes inactive when requested) */
export function apiSalesProducts({ includeInactive = true, includeDeleted = false } = {}) {
  const params = new URLSearchParams()
  if (!includeInactive) params.set('includeInactive', '0')
  if (includeDeleted) params.set('includeDeleted', '1')
  const q = params.toString() ? `?${params}` : ''
  return request(`/api/sales/products${q}`, { timeoutMs: 12000 })
}

export function apiSaveSalesProduct(product) {
  const id = String(product?.id || '').trim()
  if (id) {
    return request(`/api/sales/products/${encodeURIComponent(id)}`, {
      method: 'PUT',
      body: product,
      timeoutMs: 20000
    })
  }
  return request('/api/sales/products', {
    method: 'POST',
    body: product,
    timeoutMs: 20000
  })
}

export function apiDeleteSalesProduct(id) {
  return request(`/api/sales/products/${encodeURIComponent(id)}`, {
    method: 'DELETE',
    timeoutMs: 12000
  })
}

export function apiRestoreSalesProduct(id) {
  return request(`/api/sales/products/${encodeURIComponent(id)}/restore`, {
    method: 'POST',
    timeoutMs: 12000
  })
}

/** Full finance bundle — admin sees all agents; sales sees own agent only */
export function apiSalesFinance() {
  return request('/api/sales/finance', { timeoutMs: 20000 })
}

export function apiSalesChangelog({ limit = 150 } = {}) {
  return request(`/api/sales/changelog?limit=${encodeURIComponent(limit)}`, { timeoutMs: 15000 })
}

export function apiAdminErrors({ limit = 200, source = '' } = {}) {
  const q = new URLSearchParams({ limit: String(limit) })
  if (source) q.set('source', source)
  return request(`/api/admin/errors?${q.toString()}`, { timeoutMs: 15000 })
}

export function apiReportClientError(payload = {}) {
  const body = {
    source: payload.source || 'client',
    message: payload.message || 'Client error',
    stack: payload.stack || '',
    path: payload.path || (typeof window !== 'undefined' ? window.location.pathname : ''),
    method: payload.method || '',
    status: payload.status ?? null,
    context: payload.context && typeof payload.context === 'object' ? payload.context : {}
  }
  // Profile tokens are not accepted by the staff error endpoint.
  return request('/api/client-errors', {
    method: 'POST',
    body,
    timeoutMs: 8000
  })
}


export function apiUpsertSalesAgent(agent) {
  return request('/api/sales/agents', { method: 'PUT', body: agent, timeoutMs: 12000 })
}

export function apiDeleteSalesAgent(id) {
  return request(`/api/sales/agents/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesAgent(id) {
  return request(`/api/sales/agents/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

export function apiUpsertSalesOrder(order) {
  return request('/api/sales/orders', { method: 'PUT', body: order, timeoutMs: 12000 })
}

export function apiDeleteSalesOrder(id) {
  return request(`/api/sales/orders/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesOrder(id) {
  return request(`/api/sales/orders/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

export function apiUpsertSalesQuote(quote) {
  return request('/api/sales/quotes', { method: 'PUT', body: quote, timeoutMs: 12000 })
}

export function apiDeleteSalesQuote(id) {
  return request(`/api/sales/quotes/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesQuote(id) {
  return request(`/api/sales/quotes/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

export function apiUpsertSalesInvoice(invoice) {
  return request('/api/sales/invoices', { method: 'PUT', body: invoice, timeoutMs: 12000 })
}

export function apiDeleteSalesInvoice(id) {
  return request(`/api/sales/invoices/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesInvoice(id) {
  return request(`/api/sales/invoices/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

export function apiUpsertSalesCash(entry) {
  return request('/api/sales/cashflow', { method: 'PUT', body: entry, timeoutMs: 12000 })
}

export function apiDeleteSalesCash(id) {
  return request(`/api/sales/cashflow/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesCash(id) {
  return request(`/api/sales/cashflow/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

/** Sales CRM — shared clients for admin and sales agents */
export function apiSalesClients({ includeDeleted = false } = {}) {
  const q = includeDeleted ? '?includeDeleted=1' : ''
  return request(`/api/sales/clients${q}`, { timeoutMs: 20000 })
}

export function apiSalesClientDetail(id) {
  return request(`/api/sales/clients/${encodeURIComponent(id)}`, { timeoutMs: 20000 })
}

export function apiUpsertSalesClient(client) {
  return request('/api/sales/clients', { method: 'PUT', body: client, timeoutMs: 15000 })
}

export function apiDeleteSalesClient(id) {
  return request(`/api/sales/clients/${encodeURIComponent(id)}`, { method: 'DELETE', timeoutMs: 12000 })
}

export function apiRestoreSalesClient(id) {
  return request(`/api/sales/clients/${encodeURIComponent(id)}/restore`, { method: 'POST', timeoutMs: 12000 })
}

export function apiUpsertSalesClientMeeting(meeting) {
  return request('/api/sales/client-meetings', { method: 'PUT', body: meeting, timeoutMs: 12000 })
}

export function apiDeleteSalesClientMeeting(id) {
  return request(`/api/sales/client-meetings/${encodeURIComponent(id)}`, {
    method: 'DELETE',
    timeoutMs: 12000
  })
}

export function apiUpsertSalesClientTodo(todo) {
  return request('/api/sales/client-todos', { method: 'PUT', body: todo, timeoutMs: 12000 })
}

export function apiDeleteSalesClientTodo(id) {
  return request(`/api/sales/client-todos/${encodeURIComponent(id)}`, {
    method: 'DELETE',
    timeoutMs: 12000
  })
}

export function apiUpsertSalesClientNote(note) {
  return request('/api/sales/client-notes', { method: 'PUT', body: note, timeoutMs: 12000 })
}

export function apiDeleteSalesClientNote(id) {
  return request(`/api/sales/client-notes/${encodeURIComponent(id)}`, {
    method: 'DELETE',
    timeoutMs: 12000
  })
}

// ---- Admin ----

/** All profiles + all cards (slugs) straight from the backend */
export function apiAdminOverview() {
  return request('/api/admin/overview', { timeoutMs: 45000 })
}

/** Live activity feed for one profile (opens, clicks, shares, device, location) */
export function apiAdminProfileActivities(profileId, { days = 30 } = {}) {
  const q = new URLSearchParams()
  if (days) q.set('days', String(days))
  const qs = q.toString()
  return request(
    `/api/admin/profiles/${encodeURIComponent(profileId)}/activities${qs ? `?${qs}` : ''}`,
    { timeoutMs: 20000 }
  )
}

/** Cross-profile activity analytics (charts) for admin dashboard */
export function apiAdminAnalytics({
  days = 30,
  range = '',
  from = '',
  to = '',
  granularity = 'day'
} = {}) {
  const q = new URLSearchParams()
  if (range === 'all' || range === 'custom') q.set('range', range)
  else if (days) q.set('days', String(days))
  if (from) q.set('from', String(from))
  if (to) q.set('to', String(to))
  if (granularity) q.set('granularity', String(granularity))
  const qs = q.toString()
  return request(`/api/admin/analytics${qs ? `?${qs}` : ''}`, { timeoutMs: 45000 })
}

/** Full profile for admin edit */
export function apiAdminGetProfile(profileId) {
  return request(`/api/admin/profiles/${encodeURIComponent(profileId)}`, {
    timeoutMs: 12000
  })
}

/** Admin update any profile fields (card type stays fixed) */
export function apiAdminUpdateProfile(profileId, payload) {
  return request(`/api/admin/profiles/${encodeURIComponent(profileId)}`, {
    method: 'PUT',
    body: payload,
    timeoutMs: 20000
  })
}

/** Permanently delete a profile (admin only; cannot be restored) */
export function apiAdminDeleteProfile(profileId) {
  return request(`/api/admin/profiles/${encodeURIComponent(profileId)}`, {
    method: 'DELETE',
    timeoutMs: 20000
  })
}

/** Permanently remove all soft-deleted sales records (admin only) */
export function apiAdminPurgeDeleted() {
  return request('/api/admin/deleted/purge', { method: 'POST', timeoutMs: 30000 })
}

/** Admin teams management */
export function apiAdminListTeams() {
  return request('/api/admin/teams')
}

export function apiAdminCreateTeam(payload) {
  return request('/api/admin/teams', { method: 'POST', body: payload })
}

export function apiAdminUpdateTeam(id, payload) {
  return request(`/api/admin/teams/${encodeURIComponent(id)}`, { method: 'PUT', body: payload })
}

export function apiAdminDeleteTeam(id) {
  return request(`/api/admin/teams/${encodeURIComponent(id)}`, { method: 'DELETE' })
}

export function apiAdminListTeamMembers(teamId, { includeDeleted = true } = {}) {
  const q = includeDeleted ? '?includeDeleted=true' : ''
  return request(`/api/admin/teams/${encodeURIComponent(teamId)}/members${q}`)
}

export function apiAdminAddTeamMember(teamId, payload) {
  return request(`/api/admin/teams/${encodeURIComponent(teamId)}/members`, {
    method: 'POST',
    body: payload
  })
}

export function apiAdminUpdateTeamMember(teamId, memberId, payload) {
  return request(
    `/api/admin/teams/${encodeURIComponent(teamId)}/members/${encodeURIComponent(memberId)}`,
    {
      method: 'PATCH',
      body: payload
    }
  )
}

export function apiAdminDeleteTeamMember(teamId, memberId) {
  return request(
    `/api/admin/teams/${encodeURIComponent(teamId)}/members/${encodeURIComponent(memberId)}`,
    {
      method: 'DELETE'
    }
  )
}


/** Upload an image/video to the Supabase "assets bucket" via the Worker */
export async function apiUploadAsset(file, { kind = "avatar", profileId = "" } = {}) {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(), 30000)
  try {
    const form = new FormData()
    form.append("file", file)
    form.append("kind", kind)
    if (profileId) form.append("profileId", profileId)
    const headers = {}
    // Owner uploads must use the profile session. A leftover staff token is not
    // in the sessions table, so preferring it makes banner and avatar uploads 401.
    const profileToken = getApiToken()
    const staffToken = getStaffAccessToken()
    const token = profileId ? staffToken || profileToken : profileToken || staffToken
    if (token) headers.Authorization = `Bearer ${token}`
    const res = await fetch(`${API_BASE}/api/upload`, {
      method: "POST",
      headers,
      body: form,
      signal: controller.signal
    })
    const data = await res.json().catch(() => null)
    if (!res.ok) {
      return { ok: false, status: res.status, error: data?.error || `HTTP ${res.status}`, data }
    }
    return { ok: true, status: res.status, data }
  } catch (err) {
    return { ok: false, status: 0, error: err?.message || "Network error" }
  } finally {
    clearTimeout(timer)
  }
}

export function apiUpdateMe(profile) {
  return request('/api/me', { method: 'PUT', body: profile })
}

export function apiChangePassword(payload) {
  return request('/api/me/password', { method: 'PUT', body: payload })
}

// ---- Venue customer data ----

export function apiSubmitCheckin(payload) {
  return request('/api/venue/checkins', { method: 'POST', body: payload })
}

export function apiSubmitFeedback(payload) {
  return request('/api/venue/feedback', { method: 'POST', body: payload })
}

export function apiListCheckins({ includeDeleted = false } = {}) {
  const q = includeDeleted ? '?deleted=1' : ''
  return request(`/api/venue/checkins${q}`)
}

export function apiListFeedback({ includeDeleted = false } = {}) {
  const q = includeDeleted ? '?deleted=1' : ''
  return request(`/api/venue/feedback${q}`)
}

export function apiDeleteCheckin(id) {
  return request(`/api/venue/checkins/${encodeURIComponent(id)}`, { method: 'DELETE' })
}

export function apiRestoreCheckin(id) {
  return request(`/api/venue/checkins/${encodeURIComponent(id)}/restore`, { method: 'POST' })
}

export function apiDeleteFeedback(id) {
  return request(`/api/venue/feedback/${encodeURIComponent(id)}`, { method: 'DELETE' })
}

export function apiRestoreFeedback(id) {
  return request(`/api/venue/feedback/${encodeURIComponent(id)}/restore`, { method: 'POST' })
}

export function apiVenueStats() {
  return request('/api/venue/stats')
}

// ---- Personal card meetings & follow-ups ----

export function apiSubmitMeeting(payload) {
  return request('/api/meetings', { method: 'POST', body: payload })
}

export function apiListMeetings() {
  return request('/api/meetings')
}

export function apiUpdateMeeting(id, payload) {
  return request(`/api/meetings/${encodeURIComponent(id)}`, { method: 'PATCH', body: payload })
}

export function apiMeetingStats() {
  return request('/api/meetings/stats')
}

export function apiSubmitConnection(payload) {
  return request('/api/connections', { method: 'POST', body: payload })
}

export function apiListConnections() {
  return request('/api/connections')
}

export function apiDeleteConnection(id) {
  return request(`/api/connections/${encodeURIComponent(id)}`, { method: 'DELETE' })
}

/** Public catalog for a profile (active items only) */
export function apiPublicCatalog(profileId) {
  return request(`/api/profiles/${encodeURIComponent(profileId)}/catalog`, { timeoutMs: 10000 })
}

/** Personal card team — owner/member management */
export function apiGetMyTeam({ includeDeleted = false } = {}) {
  const q = includeDeleted ? '?deleted=1' : ''
  return request(`/api/me/team${q}`, { timeoutMs: 15000 })
}

export function apiUpdateMyTeam(payload) {
  return request('/api/me/team', { method: 'PUT', body: payload })
}

export function apiAddTeamMember(payload) {
  return request('/api/me/team/members', { method: 'POST', body: payload, timeoutMs: 30000 })
}

export function apiUpdateTeamMember(id, payload) {
  return request(`/api/me/team/members/${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: payload
  })
}

export function apiTransferTeamOwnership(memberId) {
  return apiUpdateTeamMember(memberId, { action: 'transfer_ownership' })
}

/** Guest submits a Momentum short-term insurance quote request */
export function apiSubmitInsuranceQuote(profileId, payload) {
  return request(`/api/profiles/${encodeURIComponent(profileId)}/insurance-quote`, {
    method: 'POST',
    body: payload,
    timeoutMs: 60000
  })
}

/** Guest submits catalog cart quote / interest (emails owner + guest, stores for owner inbox) */
export function apiSubmitCatalogCart(profileId, payload) {
  return request(`/api/profiles/${encodeURIComponent(profileId)}/catalog-cart`, {
    method: 'POST',
    body: payload,
    timeoutMs: 60000
  })
}

/** Owner inbox of visitor catalog carts */
export function apiListCatalogCarts({ includeDeleted = false } = {}) {
  const q = includeDeleted ? '?deleted=1' : ''
  return request(`/api/me/catalog-carts${q}`, { timeoutMs: 15000 })
}

export function apiUpdateCatalogCart(id, payload) {
  return request(`/api/me/catalog-carts/${encodeURIComponent(id)}`, {
    method: 'PATCH',
    body: payload
  })
}

/** Public availability calendar — taken slots; owner also gets meeting details */
export function apiProfileAvailability(profileId, { from, to } = {}) {
  const q = new URLSearchParams()
  if (from) q.set('from', from)
  if (to) q.set('to', to)
  const suffix = q.toString() ? `?${q}` : ''
  return request(`/api/profiles/${encodeURIComponent(profileId)}/availability${suffix}`, {
    timeoutMs: 12000
  })
}

export function apiListFollowups() {
  return request('/api/followups')
}

export function apiCreateFollowup(payload) {
  return request('/api/followups', { method: 'POST', body: payload })
}

export function apiUpdateFollowup(id, payload) {
  return request(`/api/followups/${encodeURIComponent(id)}`, { method: 'PATCH', body: payload })
}

export function apiDeleteFollowup(id) {
  return request(`/api/followups/${encodeURIComponent(id)}`, { method: 'DELETE' })
}

export function apiRestoreFollowup(id) {
  return request(`/api/followups/${encodeURIComponent(id)}/restore`, { method: 'POST' })
}

/** Public shop checkout — emails order quote via Cloudflare Email Sending */
export function apiShopOrderQuote(payload) {
  return request('/api/shop/order-quote', {
    method: 'POST',
    body: payload,
    timeoutMs: 60000
  })
}

/** Public shop support form — emails welcome@tapnam.com */
export function apiShopSupport(payload) {
  return request('/api/shop/support', {
    method: 'POST',
    body: payload,
    timeoutMs: 60000
  })
}

/** Send transactional email via Worker → Cloudflare Email Sending (staff only) */
export function apiSendEmail({ from, to, subject, html, text, attachments }) {
  return request('/api/email/send', {
    method: 'POST',
    body: { from, to, subject, html, text, attachments },
    timeoutMs: 60000
  })
}

export function apiGetBrandKit() {
  return request('/api/brand-kit', { timeoutMs: 20000 })
}

export function apiImportBrandKit(domain) {
  return request('/api/brand-kit/import', {
    method: 'POST',
    body: { domain },
    timeoutMs: 60000
  })
}

export function apiApplyBrandKit({ overwriteBio = false } = {}) {
  return request('/api/brand-kit/apply', {
    method: 'POST',
    body: { overwriteBio },
    timeoutMs: 30000
  })
}

export function apiPatchBrandTheme(accent) {
  return request('/api/brand-kit/theme', {
    method: 'PATCH',
    body: { accent },
    timeoutMs: 20000
  })
}
